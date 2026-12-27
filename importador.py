"""Leitura de extratos bancários (Itaú PDF, OFX de qualquer banco, CSV) e arquivamento por ano/mês."""
import csv
import hashlib
import io
import os
import re
from functools import lru_cache
import unicodedata
from dataclasses import dataclass, field
from datetime import date, datetime
from pathlib import Path

PASTA_EXTRATOS = Path(__file__).parent / "extratos"

MESES = ["Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho",
         "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro"]

RE_DATA = re.compile(r"^(\d{2}/\d{2}/\d{4})\s*(.*)$")
RE_VALOR_FINAL = re.compile(r"\s(-?\d{1,3}(?:\.\d{3})*,\d{2})$")
RE_SO_VALOR = re.compile(r"^-?\d{1,3}(?:\.\d{3})*,\d{2}$")
RE_CONTA_POUPANCA = re.compile(r"\d{4}\.?\d{5}-\d\s*/\s*500\b")
RE_PERIODO = re.compile(r"(\d{2}/\d{2}/\d{4})\s+at[ée]\s+(\d{2}/\d{2}/\d{4})", re.I)


@dataclass
class Transacao:
    data: date
    descricao: str
    valor: float  # positivo = entrada, negativo = saída

    @property
    def tipo(self):
        return "entrada" if self.valor > 0 else "saida"


@dataclass
class Extrato:
    banco: str
    transacoes: list
    periodo_fim: date | None = None
    titular: str | None = None  # nome do dono da conta, quando o extrato informa
    # valores das transferências agendadas para a poupança (conta/500), vistas em "Lançamentos futuros"
    valores_poupanca: set = field(default_factory=set)
    numero: str = ""  # agência/conta, quando o arquivo informa (OFX)
    saldo: float | None = None  # saldo informado no fim do extrato
    saldo_data: date | None = None
    saldos: dict = field(default_factory=dict)  # dia -> saldo no fim do dia, para conferir a leitura
    ignoradas: list = field(default_factory=list)  # linhas da planilha que não deu para ler

    def eh_poupanca(self, t):
        """Transferência enviada sem nome com o mesmo valor da transferência agendada para a poupança."""
        return (t.valor < 0 and round(-t.valor, 2) in self.valores_poupanca
                and classificar_forma(t.descricao)[1] == PROVAVEL_POUPANCA)

    def mes_referencia(self):
        """(ano, mês) usado para arquivar o extrato."""
        ref = self.periodo_fim or max((t.data for t in self.transacoes), default=date.today())
        return ref.year, ref.month


def valor_br(txt):
    return float(txt.replace(".", "").replace(",", "."))


@lru_cache(maxsize=50000)
def normalizar(txt):
    """Maiúsculas, sem acentos e sem números: base para as regras de categoria."""
    txt = unicodedata.normalize("NFKD", txt).encode("ascii", "ignore").decode()
    txt = re.sub(r"\d+", " ", txt.upper())
    return re.sub(r"\s+", " ", txt).strip()


# ---------------- Itaú (PDF de conta corrente) ----------------
def ler_itau_pdf(texto):
    linhas = texto.splitlines()
    transacoes, atual, dentro = [], None, False
    saldos = {}  # dia -> saldo no fim do dia (linha só com data e valor, coluna "Saldo (R$)")
    periodo_fim = None
    m = RE_PERIODO.search(texto)
    if m:
        periodo_fim = datetime.strptime(m.group(2), "%d/%m/%Y").date()

    def fechar():
        if atual:
            transacoes.append(Transacao(atual[0], " ".join(atual[1]).strip(), atual[2]))

    futuros = False  # seção "Lançamentos futuros" (agendados): não entra
    valores_poupanca = set()
    for linha in linhas:
        linha = linha.strip()
        if RE_CONTA_POUPANCA.search(linha):  # agendada para a poupança: guarda o valor como pista
            mv = RE_VALOR_FINAL.search(" " + linha)
            if mv and mv.group(1).startswith("-"):
                valores_poupanca.add(round(-valor_br(mv.group(1)), 2))
        if linha in ("Lançamentos futuros", "Saídas futuras", "Entradas futuras"):
            fechar()
            atual, futuros, dentro = None, True, False
            continue
        if linha == "Lançamentos":
            fechar()
            atual, futuros, dentro = None, False, False
            continue
        if linha.startswith("Data Lançamentos"):
            dentro = not futuros
            continue
        if not dentro or not linha:
            continue
        if linha.startswith("Posição consolidada"):
            break
        md = RE_DATA.match(linha)
        if md:
            fechar()
            atual = None
            resto = md.group(2).strip()
            if not resto or RE_SO_VALOR.match(resto):
                if resto:  # linha de saldo do dia
                    saldos[datetime.strptime(md.group(1), "%d/%m/%Y").date()] = valor_br(resto)
                continue
            mv = RE_VALOR_FINAL.search(" " + resto)
            if not mv:
                continue
            desc = resto[: len(resto) - len(mv.group(1))].strip()
            if "SALDO" in desc.upper() and len(desc.split()) <= 3:
                continue
            d = datetime.strptime(md.group(1), "%d/%m/%Y").date()
            atual = (d, [desc], valor_br(mv.group(1)))
        elif atual:
            atual[1].append(linha)  # continuação da descrição
    fechar()
    if periodo_fim:  # segurança: nada depois do fim do período do extrato
        transacoes = [t for t in transacoes if t.data <= periodo_fim]
    ex = Extrato("Itaú", transacoes, periodo_fim, titular_itau(texto), valores_poupanca)
    if saldos:  # o saldo do dia mais recente vira o saldo da conta (o calendário anda a partir dele)
        ex.saldo_data = max(saldos)
        ex.saldo = saldos[ex.saldo_data]
        ex.saldos = saldos
    return ex


# ---------------- Banco do Brasil (PDF de conta corrente) ----------------
# Cada lançamento tem o histórico numa linha ("Pix - Enviado"), a linha com data/lote/documento/valor e,
# depois, o detalhe (de quem/para quem). O detalhe às vezes vem na própria linha da data e continua na seguinte.
_RE_LINHA_BB = re.compile(r"^(\d{2}/\d{2}/\d{4})\s+(.*?)\s*(\d{1,3}(?:\.\d{3})*,\d{2})\s*\(([+-])\)\s*$")
_RE_SALDO_BB = re.compile(r"saldo\s+(anterior|do\s+dia)|^s\s*a\s*l\s*d\s*o$", re.I)


def e_extrato_bb(texto):
    return "Extrato de Conta Corrente" in texto and re.search(r"Dia\s+Lote\s+Documento\s+Hist[óo]rico", texto)


def _limpar_detalhe_bb(txt):
    txt = re.sub(r"\b\d{2}/\d{2}\s+\d{2}:\d{2}\b", " ", txt)  # data e hora do Pix
    txt = re.sub(r"\b\d{5,}\b", " ", txt)  # CPF/CNPJ, lote, documento
    txt = re.sub(r"PROCESSADO\s*COM\s*SUCESSO", " ", txt, flags=re.I)
    txt = re.sub(r"\s+", " ", txt).strip()
    if all(p.upper().strip(".") in _SIGLAS for p in txt.split()):
        return ""  # sobrou só "LTDA": o nome não veio no extrato
    return txt


def _nome_titular_bb(nome, titular):
    """O BB corta o nome no Pix ("Fulano de Tal Sil"): se é o começo do nome do titular, usa o nome inteiro,
    para o app reconhecer como transferência entre as próprias contas."""
    if not nome or not titular:
        return nome
    sem = {"DE", "DA", "DO", "DAS", "DOS", "E"}
    a = [p for p in normalizar_texto(nome).split() if p not in sem]
    b = [p for p in normalizar_texto(titular).split() if p not in sem]
    if len(a) < 2 or len(a) > len(b):
        return nome
    if all(x == y for x, y in zip(a[:-1], b)) and b[len(a) - 1].startswith(a[-1]):
        return titular
    return nome


def ler_bb_pdf(texto):
    linhas = [re.sub(r"\s+", " ", l).strip() for l in texto.splitlines()]
    m = re.search(r"Cliente:\s*([^\n*]+)", texto)
    titular = _formatar_pessoa(m.group(1).strip()) if m else None
    def eh_saldo(l):
        m = _RE_LINHA_BB.match(l)
        return bool(m) and bool(_RE_SALDO_BB.search(re.sub(r"^\d+\s*", "", m.group(2))) or _RE_SALDO_BB.search(m.group(2)))

    eh_data = [bool(_RE_LINHA_BB.match(l)) for l in linhas]
    transacoes, atual, saldo, saldo_data, dentro = [], None, None, None, False
    historico = ""

    def fechar():
        if atual:
            d, hist, detalhes, valor = atual
            detalhe = _limpar_detalhe_bb(" ".join(detalhes))
            if hist.lower().startswith("pix") and detalhe:
                detalhe = _nome_titular_bb(detalhe, titular)
            desc = f"{hist} {detalhe}".strip() if hist else detalhe
            transacoes.append(Transacao(d, desc or "Lançamento", valor))

    for i, l in enumerate(linhas):
        if l.startswith("Dia Lote Documento"):
            dentro = True
            continue
        if not dentro or not l or l.startswith(("Extrato de Conta Corrente", "Cliente:", "Período:", "Lançamentos")):
            continue
        mm = _RE_LINHA_BB.match(l)
        if mm:
            fechar()
            atual = None
            try:
                d = datetime.strptime(mm.group(1), "%d/%m/%Y").date()
            except ValueError:  # "00/00/0000 Saldo Anterior"
                historico = ""
                continue
            valor = valor_br(mm.group(3)) * (1 if mm.group(4) == "+" else -1)
            meio = mm.group(2)
            if eh_saldo(l):
                saldo, saldo_data = valor, d
                historico = ""
                continue
            meio = re.sub(r"^\d+\s+\d+\s*", "", meio)  # lote e documento
            atual = (d, historico, [meio] if meio else [], valor)
            historico = ""
            continue
        # linha sem data: histórico do próximo lançamento (se a seguinte é a linha da data) ou detalhe do atual
        if i + 1 < len(linhas) and eh_data[i + 1] and not eh_saldo(linhas[i + 1]):
            historico = l
        elif atual:
            atual[2].append(l)
    fechar()
    ex = Extrato("Banco do Brasil", transacoes, None, titular)
    ex.saldo, ex.saldo_data = saldo, saldo_data
    m = re.search(r"Ag[êe]ncia:\s*([\d-]+)\s+Conta:\s*([\d-]+)", texto)
    if m:
        ex.numero = f"{m.group(1)}/{m.group(2)}"
    return ex


def titular_itau(texto):
    """No Itaú o nome do titular vem na linha logo antes de "CPF: ..."."""
    linhas = [l.strip() for l in texto.splitlines()]
    for i, l in enumerate(linhas[:15]):
        if l.startswith("CPF:") and i > 0 and linhas[i - 1]:
            return _formatar_pessoa(linhas[i - 1])
    return None


# ---------------- OFX (qualquer banco) ----------------
# código de compensação (BANKID no OFX) → nome do banco
BANCOS = {
    "001": "Banco do Brasil", "033": "Santander", "104": "Caixa", "237": "Bradesco",
    "341": "Itaú", "260": "Nubank", "077": "Inter", "336": "C6 Bank", "212": "Banco Original",
    "756": "Sicoob", "748": "Sicredi", "290": "PagBank", "323": "Mercado Pago", "380": "PicPay",
    "041": "Banrisul", "070": "BRB", "422": "Safra", "208": "BTG Pactual", "655": "Neon",
}
# nome do banco no campo <ORG> ou no texto, para quando o BANKID não vem
_NOMES_BANCO = [
    (r"nu\s?pagamentos|nubank", "Nubank"), (r"ita[uú]", "Itaú"), (r"santander", "Santander"),
    (r"bradesco", "Bradesco"), (r"banco do brasil|\bbb\b", "Banco do Brasil"),
    (r"caixa econ[oô]mica|\bcaixa\b|\bcef\b", "Caixa"),
]
# tipos de transação do OFX que são sempre saída (alguns bancos mandam o valor sem o sinal de menos)
_TIPOS_SAIDA = {"DEBIT", "PAYMENT", "CHECK", "FEE", "SRVCHG", "ATM", "POS", "CASH", "DIRECTDEBIT"}


# linha de saldo ou de total do extrato: só a expressão inteira, para não engolir loja ("TOTALPASS", "SALDO LIVRE")
_RE_RESUMO = re.compile(r"^(S A L D O|SALDO|TOTAL)"
                        r"( (ANTERIOR|ATUAL|FINAL|INICIAL|DISPONIVEL|BLOQUEADO|PARCIAL|TOTAL|GERAL|EM CONTA( CORRENTE)?|"
                        r"DA CONTA|NA DATA|NO DIA|DO DIA|DO PERIODO|DO MES|DE ENTRADAS|DE SAIDAS|DE CREDITOS|DE DEBITOS|"
                        r"ENTRADAS|SAIDAS|CREDITOS|DEBITOS|EM \d.*))*[ :\d/.,R$()-]*$")


def linha_de_resumo(descricao):
    return bool(_RE_RESUMO.match(" ".join(normalizar_texto(descricao).split())))


def decodificar(conteudo: bytes):
    """Texto do arquivo. Bancos brasileiros costumam gravar OFX e CSV em Windows-1252 (latin-1)."""
    try:
        return conteudo.decode("utf-8-sig")
    except UnicodeDecodeError:
        return conteudo.decode("cp1252", errors="replace")


def banco_do_ofx(texto, padrao="OFX"):
    m = re.search(r"<BANKID>\s*0*(\d{1,3})\b", texto, re.I)
    if m and m.group(1).zfill(3) in BANCOS:
        return BANCOS[m.group(1).zfill(3)]
    org = re.search(r"<ORG>([^<\r\n]*)", texto, re.I)
    for alvo in ([org.group(1)] if org else []) + [texto[:3000]]:
        for padrao_re, nome in _NOMES_BANCO:
            if re.search(padrao_re, alvo, re.I):
                return nome
    return padrao


def ler_ofx(texto, banco="OFX"):
    banco = banco_do_ofx(texto, banco)
    transacoes, ignoradas = [], []
    for bloco in re.findall(r"<STMTTRN>(.*?)(?:</STMTTRN>|(?=<STMTTRN>)|</BANKTRANLIST>)", texto, re.S | re.I):
        def campo(nome):
            m = re.search(rf"<{nome}>([^<\r\n]*)", bloco, re.I)
            return re.sub(r"\s+", " ", m.group(1)).strip() if m else ""
        dt, val = campo("DTPOSTED")[:8], campo("TRNAMT")
        dia, valor = None, valor_flex(val)
        try:
            dia = datetime.strptime(dt, "%Y%m%d").date()
        except ValueError:
            pass
        if not dia or valor is None:
            if dt or val:
                ignoradas.append(_ignorada(dt, campo("MEMO") or campo("NAME"), val))
            continue
        if valor > 0 and campo("TRNTYPE").upper() in _TIPOS_SAIDA:
            valor = -valor
        memo, nome = campo("MEMO"), campo("NAME")
        if banco in ("Itaú", "Nubank") or not nome or not memo:
            desc = memo or nome  # Itaú e Nubank: igual às versões anteriores (não duplica o que já foi importado)
        elif normalizar_texto(nome) in normalizar_texto(memo):
            desc = memo
        elif normalizar_texto(memo) in normalizar_texto(nome):
            desc = nome
        else:  # alguns bancos põem o tipo num campo e o favorecido no outro
            desc = f"{memo} {nome}"
        if valor:
            transacoes.append(Transacao(dia, desc or "Sem descrição", valor))
    fim = re.search(r"<DTEND>(\d{8})", texto, re.I)
    periodo_fim = data_flex(f"{fim.group(1)[:4]}-{fim.group(1)[4:6]}-{fim.group(1)[6:]}") if fim else None
    conta = re.search(r"<ACCTID>\s*([^<\r\n]+)", texto, re.I)
    agencia = re.search(r"<BRANCHID>\s*([^<\r\n]+)", texto, re.I)
    numero = "/".join(x.group(1).strip() for x in (agencia, conta) if x and x.group(1).strip())
    saldo, saldo_data = None, None
    bal = re.search(r"<LEDGERBAL>(.*?)(?:</LEDGERBAL>|<AVAILBAL>|</STMTRS>|$)", texto, re.S | re.I)
    if bal:
        v = re.search(r"<BALAMT>\s*([-\d.,]+)", bal.group(1), re.I)
        d = re.search(r"<DTASOF>\s*(\d{8})", bal.group(1), re.I)
        if v:
            saldo = valor_flex(v.group(1))
            dia = d and data_flex(f"{d.group(1)[:4]}-{d.group(1)[4:6]}-{d.group(1)[6:]}")
            saldo_data = dia or periodo_fim
    return Extrato(banco, transacoes, periodo_fim, numero=numero, saldo=saldo, saldo_data=saldo_data,
                   ignoradas=ignoradas)


# ---------------- Nubank (CSV da conta e do cartão) ----------------
def ler_nubank_csv(texto):
    leitor = csv.DictReader(io.StringIO(texto.lstrip("\ufeff")))
    campos = [c.strip().lower() for c in (leitor.fieldnames or [])]
    conta = "descrição" in campos or "descricao" in campos  # conta: Data,Valor,Identificador,Descrição
    transacoes, ignoradas = [], []
    for linha in leitor:
        l = {k.strip().lower(): (v or "").strip() for k, v in linha.items() if k}
        dt, val = (l.get("data", ""), l.get("valor", "")) if conta else (l.get("date", ""), l.get("amount", ""))
        d, v = data_flex(dt), valor_flex(val)
        if _ilegivel(dt, d, [val]):
            ignoradas.append(_ignorada(*l.values()))
            continue
        if not d or not v:
            continue
        if conta:
            desc = l.get("descrição") or l.get("descricao") or "Sem descrição"
        else:  # cartão: date,title,amount (valor positivo = compra)
            desc, v = l.get("title") or "Sem descrição", -v
        transacoes.append(Transacao(d, desc, v))
    if not transacoes and ignoradas:
        raise ValueError("Não deu para ler nenhuma linha deste arquivo. Baixe de novo no app do banco.")
    return Extrato("Nubank", transacoes, ignoradas=ignoradas)


# ---------------- CSV com formato conhecido de outros bancos ----------------
# Formatos tirados de projetos abertos que leem esses arquivos; testados só com arquivos inventados.
def _linhas_csv(texto, sep):
    return [[c.strip() for c in l] for l in csv.reader(io.StringIO(texto.lstrip("\ufeff")), delimiter=sep)]


def _achar_cabecalho(linhas, nomes):
    """Índice da linha cujo começo bate com `nomes` (normalizados) e o mapa nome -> coluna."""
    alvo = [normalizar_texto(n) for n in nomes]
    for i, l in enumerate(linhas[:40]):
        cols = [normalizar_texto(c) for c in l]
        if all(a in cols for a in alvo):
            return i, {a: cols.index(a) for a in alvo}
    return None, None


def _saldo_mais_recente(linhas_com_saldo):
    """[(data, saldo)] na ordem do arquivo -> (saldo, data) do dia mais recente. Se o arquivo vem do mais
    novo para o mais antigo, o saldo do fim do dia é o da primeira linha daquele dia; senão, o da última."""
    if not linhas_com_saldo:
        return None, None
    datas = [d for d, _ in linhas_com_saldo]
    ultimo = max(datas)
    do_dia = [s for d, s in linhas_com_saldo if d == ultimo]
    decrescente = datas[0] > datas[-1]
    return (do_dia[0] if decrescente else do_dia[-1]), ultimo


CABECALHOS_CSV = {
    # banco: (separador, colunas que identificam o arquivo)
    "Inter": (";", ["Data Lançamento", "Histórico", "Descrição", "Valor", "Saldo"]),
    "C6 Bank": (",", ["Data Lançamento", "Data Contábil", "Título", "Entrada(R$)", "Saída(R$)"]),
    "Mercado Pago": (";", ["RELEASE_DATE", "TRANSACTION_TYPE", "TRANSACTION_NET_AMOUNT", "PARTIAL_BALANCE"]),
    "PicPay": (",", ["Data", "Hora", "Tipo", "Origem / Destino", "Valor"]),
}


def banco_do_csv(texto):
    """Qual dos formatos conhecidos é este CSV (ou None)."""
    for banco, (sep, nomes) in CABECALHOS_CSV.items():
        i, _ = _achar_cabecalho(_linhas_csv(texto[:20000], sep), nomes)
        if i is not None:
            return banco
    return None


def ler_csv_conhecido(texto, banco):
    sep, nomes = CABECALHOS_CSV[banco]
    linhas = _linhas_csv(texto, sep)
    i, col = _achar_cabecalho(linhas, nomes)
    c = lambda nome: col[normalizar_texto(nome)]  # noqa: E731
    transacoes, saldos, ignoradas = [], [], []
    for l in linhas[i + 1:]:
        if len(l) <= max(col.values()):
            if any(re.search(r"\d", x) for x in l):
                ignoradas.append(_ignorada(*l))
            continue
        dt_col, v_cols = {"Inter": ("Data Lançamento", ["Valor"]), "C6 Bank": ("Data Lançamento", ["Entrada(R$)", "Saída(R$)"]),
                          "Mercado Pago": ("RELEASE_DATE", ["TRANSACTION_NET_AMOUNT"])}.get(banco, ("Data", ["Valor"]))
        if _ilegivel(l[c(dt_col)], data_flex(l[c(dt_col)]), [l[c(x)] for x in v_cols]):
            ignoradas.append(_ignorada(*l))
            continue
        if banco == "Inter":
            d, v = data_flex(l[c("Data Lançamento")]), valor_flex(l[c("Valor")])
            hist, det = l[c("Histórico")], l[c("Descrição")]
            desc = f"{hist} {det}".strip() if det and normalizar_texto(det) not in normalizar_texto(hist) else hist
            s = valor_flex(l[c("Saldo")])
        elif banco == "C6 Bank":
            d = data_flex(l[c("Data Lançamento")])
            v = (valor_flex(l[c("Entrada(R$)")]) or 0) - (valor_flex(l[c("Saída(R$)")]) or 0)
            desc, s = l[c("Título")], None
        elif banco == "Mercado Pago":
            d, v = data_flex(l[c("RELEASE_DATE")]), valor_flex(l[c("TRANSACTION_NET_AMOUNT")])
            desc, s = l[c("TRANSACTION_TYPE")], valor_flex(l[c("PARTIAL_BALANCE")])
        else:  # PicPay
            d, v = data_flex(l[c("Data")]), valor_flex(l[c("Valor")])
            desc = f"{l[c('Tipo')]} {l[c('Origem / Destino')]}".strip()
            s = None
        desc = re.sub(r"\s+", " ", desc or "").strip()
        if not d or not v or not desc or linha_de_resumo(desc):
            continue
        transacoes.append(Transacao(d, desc, round(v, 2)))
        if s is not None:
            saldos.append((d, s))
    ex = Extrato(banco, transacoes, ignoradas=ignoradas)
    ex.saldo, ex.saldo_data = _saldo_mais_recente(saldos)
    return ex


# ---------------- CSV e Excel de qualquer banco ----------------
class PrecisaColunas(ValueError):
    """O app não reconheceu sozinho as colunas da planilha: a pessoa indica uma vez e o formato fica salvo."""

    def __init__(self, colunas, amostra, assinatura, palpite):
        super().__init__("Não reconheci as colunas desta planilha.")
        self.colunas, self.amostra, self.assinatura, self.palpite = colunas, amostra, assinatura, palpite


_NOMES_COLUNA = {
    "data": ["DATA LANCAMENTO", "DATA DO LANCAMENTO", "DATA MOVIMENTO", "DATA", "DT LANCAMENTO", "DT", "DATE"],
    "descricao": ["DESCRICAO", "HISTORICO", "LANCAMENTO", "DETALHAMENTO", "DETALHES", "DESCRICAO DO LANCAMENTO",
                  "ESTABELECIMENTO", "FAVORECIDO", "TITLE", "MEMO"],
    "valor": ["VALOR (R$)", "VALOR R$", "VALOR", "MONTANTE", "AMOUNT", "QUANTIA"],
    "credito": ["CREDITO (R$)", "CREDITO", "ENTRADA", "ENTRADAS", "CREDITOS"],
    "debito": ["DEBITO (R$)", "DEBITO", "SAIDA", "SAIDAS", "DEBITOS"],
    "dc": ["D/C", "C/D", "TIPO", "NATUREZA"],
}


def _celula(v):
    if v is None:
        return ""
    if isinstance(v, datetime):
        return v.strftime("%d/%m/%Y")
    if isinstance(v, date):
        return v.strftime("%d/%m/%Y")
    if isinstance(v, float):
        return f"{v:.2f}"  # dinheiro: 2 casas (senão 12.345 pareceria milhar)
    return str(v).strip()


def ler_tabela(nome_arquivo, conteudo: bytes):
    """(colunas, linhas) de um CSV ou Excel (.xlsx), pulando o cabeçalho do banco até a linha dos títulos."""
    ext = Path(nome_arquivo).suffix.lower()
    if ext == ".xlsx":
        import openpyxl
        wb = openpyxl.load_workbook(io.BytesIO(conteudo), read_only=True, data_only=True)
        linhas = [[_celula(v) for v in linha] for linha in wb.worksheets[0].iter_rows(values_only=True)]
    elif ext == ".xls":
        raise ValueError("Arquivo .xls (Excel antigo). Abra no Excel e use Salvar como › .xlsx ou CSV, "
                         "ou baixe o extrato em OFX.")
    else:
        texto = decodificar(conteudo)
        amostra = texto[:5000]
        sep = max(";,\t|", key=amostra.count)
        linhas = [[c.strip() for c in l] for l in csv.reader(io.StringIO(texto), delimiter=sep)]
    linhas = [l for l in linhas if any(c for c in l)]
    inicio = 0
    for i, l in enumerate(linhas[:40]):
        norm = [normalizar_texto(c) for c in l if c]
        if len(norm) >= 2 and any(n.startswith(("DATA", "DT", "DATE")) for n in norm):
            inicio = i
            break
    if not linhas:
        raise ValueError("A planilha está vazia.")
    colunas = [c or f"Coluna {j + 1}" for j, c in enumerate(linhas[inicio])]
    corpo = [l + [""] * (len(colunas) - len(l)) for l in linhas[inicio + 1:]]
    return colunas, corpo


def assinatura_colunas(colunas):
    return hashlib.sha1("|".join(normalizar_texto(c) for c in colunas).encode()).hexdigest()[:12]


def adivinhar_colunas(colunas):
    """Palpite de quais colunas são data, descrição e valor, pelos títulos."""
    norm = [normalizar_texto(c) for c in colunas]
    mapa = {}
    for papel, nomes in _NOMES_COLUNA.items():
        for nome in nomes:  # nomes mais específicos primeiro
            achou = next((colunas[i] for i, n in enumerate(norm) if n == nome and colunas[i] not in mapa.values()),
                         None) or next((colunas[i] for i, n in enumerate(norm)
                                        if n.startswith(nome) and colunas[i] not in mapa.values()), None)
            if achou:
                mapa[papel] = achou
                break
    if "valor" in mapa:
        mapa.pop("credito", None), mapa.pop("debito", None)
    return mapa


def mapa_completo(mapa):
    return bool(mapa.get("data") and mapa.get("descricao") and (mapa.get("valor") or
                                                               (mapa.get("credito") and mapa.get("debito"))))


def valor_flex(txt):
    """Valor em qualquer formato comum: 1.234,56 · -1234.56 · R$ 1.234,56 D · (12,30) · 12,30-"""
    t = (txt or "").strip().upper().replace("R$", "").replace(" ", "").replace("\xa0", "")
    if not t:
        return None
    t = t.replace("\u2212", "-").replace("\u2013", "-")  # sinal de menos "bonito" de alguns bancos
    negativo = t.startswith("-") or t.endswith("-") or t.endswith("D") or (t.startswith("(") and t.endswith(")"))
    # só moeda, sinal, parênteses e D/C em volta: letra ou aspas no meio não viram outro número
    t = re.sub(r"^(\+|-|\()?(BRL|US\$|\$)?", r"\1", t)
    t = re.sub(r"(BRL)$", "", t)
    if not re.fullmatch(r"[+\-(]{0,2}[\d.,]+[)\-]?[CD]?-?\)?", t):
        return None
    t = re.sub(r"[^\d.,]", "", t)
    if not re.search(r"\d", t):
        return None
    if "," in t and "." in t:
        t = t.replace(".", "").replace(",", ".") if t.rfind(",") > t.rfind(".") else t.replace(",", "")
    elif "," in t:
        t = t.replace(".", "").replace(",", ".")
    elif re.fullmatch(r"[1-9]\d{0,2}(\.\d{3})+", t):  # 1.500 = mil e quinhentos
        t = t.replace(".", "")
    try:
        v = float(t)
    except ValueError:
        return None
    return -v if negativo else v


def data_flex(txt):
    t = (txt or "").strip()[:19]
    t = re.sub(r"^(\d{4}-\d{2}-\d{2})T", r"\1 ", t)
    for fmt in ("%d/%m/%Y", "%d/%m/%y", "%Y-%m-%d", "%d-%m-%Y", "%d.%m.%Y", "%Y-%m-%d %H:%M:%S",
                "%d/%m/%Y %H:%M", "%d/%m/%Y %H:%M:%S"):
        try:
            return datetime.strptime(t if " " in fmt else t.split(" ")[0], fmt).date()
        except ValueError:
            pass
    return None


def _ignorada(*partes):
    """Como a linha que ficou de fora aparece no aviso."""
    return " ".join(str(p).strip() for p in partes if str(p or "").strip())[:80]


def data_possivel(d, hoje=None):
    return 2000 <= d.year <= (hoje or date.today()).year + 6  # parcela e boleto podem estar alguns anos à frente


VALOR_MAXIMO = 1e8  # acima disso é leitura errada (dois campos grudados), não um lançamento de casa


def _ilegivel(data_txt, data_, valores):
    """Linha com cara de lançamento (tem número onde vai o valor, ou data com valor escrito) que não deu para ler."""
    valores = [v.strip() for v in valores if (v or "").strip()]
    if any(re.search(r"\d", v) for v in valores):
        return not data_ or all(valor_flex(v) is None for v in valores)
    return bool(data_ and valores)


def ler_planilha(nome_arquivo, conteudo: bytes, formatos=None):
    """Extrato em CSV/Excel de qualquer banco. `formatos` = {assinatura: mapa} salvos pela pessoa."""
    colunas, corpo = ler_tabela(nome_arquivo, conteudo)
    assinatura = assinatura_colunas(colunas)
    mapa = (formatos or {}).get(assinatura) or adivinhar_colunas(colunas)
    if not mapa_completo(mapa):
        raise PrecisaColunas(colunas, corpo[:5], assinatura, mapa)
    idx = {papel: colunas.index(c) for papel, c in mapa.items() if c in colunas}
    transacoes, ignoradas = [], []
    for l in corpo:
        d = data_flex(l[idx["data"]])
        desc = re.sub(r"\s+", " ", l[idx["descricao"]]).strip()
        if linha_de_resumo(desc):
            continue
        valores = [l[idx[p]].strip() for p in ("valor", "credito", "debito") if p in idx and l[idx[p]].strip()]
        if _ilegivel(l[idx["data"]], d, valores) or (d and not desc and any(valor_flex(v) for v in valores)):
            ignoradas.append(_ignorada(l[idx["data"]], desc, *valores))
        if not d or not desc:
            continue
        if "valor" in idx:
            v = valor_flex(l[idx["valor"]])
            if v is not None and "dc" in idx and normalizar_texto(l[idx["dc"]]).startswith("D"):
                v = -abs(v)
        else:
            cred, deb = valor_flex(l[idx["credito"]]), valor_flex(l[idx["debito"]])
            v = (abs(cred) if cred else 0) - (abs(deb) if deb else 0)
        if v:
            transacoes.append(Transacao(d, desc, round(v, 2)))
    if not transacoes:
        raise PrecisaColunas(colunas, corpo[:5], assinatura, mapa)
    texto_busca = nome_arquivo + " " + " ".join(" ".join(l) for l in corpo[:3])
    banco = next((nome for padrao, nome in _NOMES_BANCO if re.search(padrao, texto_busca, re.I)), "Planilha")
    return Extrato(banco, transacoes, ignoradas=ignoradas)


def e_fatura_csv(texto):
    """CSV de fatura de cartão de um formato conhecido (Nubank, Inter, C6, XP)."""
    from faturas import banco_fatura_csv
    return banco_fatura_csv(texto) is not None


ESTRAGADO = ("Este arquivo está estragado ou não é do tipo que o nome diz. "
             "Baixe de novo no site ou app do banco e tente outra vez.")


def ler_extrato(nome_arquivo, conteudo: bytes, formatos=None):
    try:
        ext = _ler_extrato(nome_arquivo, conteudo, formatos)
    except ValueError:
        raise
    except Exception as e:
        if arquivo_estragado(e):
            raise ValueError(ESTRAGADO) from e
        raise
    ruins = [t for t in ext.transacoes if not data_possivel(t.data) or abs(t.valor) >= VALOR_MAXIMO]
    if ruins:
        ext.transacoes = [t for t in ext.transacoes if t not in ruins]
        ext.ignoradas = ext.ignoradas + [_ignorada(f"{t.data:%d/%m/%Y}", t.descricao, f"{t.valor:.2f}") for t in ruins]
    return ext


def arquivo_estragado(erro):
    """O erro veio das bibliotecas que abrem o arquivo (PDF, Excel, CSV), e não do programa."""
    origem = type(erro).__module__.split(".")[0]
    bibliotecas = ("pdfplumber", "pdfminer", "openpyxl", "zipfile")
    tb = erro.__traceback__
    while tb and not any(f"{os.sep}{b}" in tb.tb_frame.f_code.co_filename for b in bibliotecas):
        tb = tb.tb_next
    return bool(tb) or origem in ("pdfplumber", "pdfminer", "zipfile", "openpyxl", "_csv", "csv", "xml") or (
        isinstance(erro, KeyError) and "archive" in str(erro))


def _ler_extrato(nome_arquivo, conteudo: bytes, formatos=None):
    """Lê o extrato. `formatos`: colunas de planilhas já ensinadas pela pessoa ({assinatura: mapa})."""
    ext = Path(nome_arquivo).suffix.lower()
    if ext == ".pdf":
        import pdfplumber
        with pdfplumber.open(io.BytesIO(conteudo)) as pdf:
            texto = "\n".join(p.extract_text() or "" for p in pdf.pages)
        from faturas import e_fatura, e_fatura_nubank, parece_fatura
        if e_fatura(texto) or e_fatura_nubank(texto) or parece_fatura(texto):
            raise ValueError("Este arquivo é a fatura do cartão, não o extrato da conta. Importe em "
                             "**Importar › 💳 Fatura do cartão**.")
        if re.search(r"ita[uú]", texto, re.I) and "Data Lançamentos" in texto:
            return ler_itau_pdf(texto)
        if e_extrato_bb(texto):
            return ler_bb_pdf(texto)
        raise ValueError("Ainda não sei ler o PDF deste banco (leio o do Itaú e o do Banco do Brasil). Baixe o extrato em OFX (todos os bancos "
                         "grandes oferecem) ou em CSV/Excel, que funcionam com qualquer banco.")
    if ext in (".xlsx", ".xls"):
        return ler_planilha(nome_arquivo, conteudo, formatos)
    texto = decodificar(conteudo)
    if ext == ".ofx" or "<OFX>" in texto.upper():
        return ler_ofx(texto)
    if ext in (".csv", ".txt"):
        cabeca = normalizar_texto(texto[:200])
        if cabeca.startswith("DATA,VALOR,IDENTIFICADOR"):
            return ler_nubank_csv(texto)
        if e_fatura_csv(texto):
            raise ValueError("Este arquivo é a fatura do cartão, não o extrato da conta. Importe em "
                             "**Importar › 💳 Fatura do cartão**: assim as compras não contam em dobro com o "
                             "pagamento da fatura.")
        banco = banco_do_csv(texto)
        if banco:
            return ler_csv_conhecido(texto, banco)
        return ler_planilha(nome_arquivo, conteudo, formatos)
    raise ValueError("Formato não suportado. Use OFX, CSV, Excel (.xlsx) ou PDF do Itaú ou do Banco do Brasil.")


APLICACAO, RESGATE = "Aplicação", "Resgate"  # categorias de investimento (CDB e afins)


def categoria_investimento(descricao, tipo):
    """"Aplicação" (dinheiro que sai para um CDB), "Resgate" (que volta) ou None. O rendimento (juros) não
    entra aqui: continua sendo renda."""
    n = normalizar(descricao)
    if re.search(r"RENDIMENTO|\bREND\b|\bJUROS\b", n):
        return None
    if tipo == "saida":
        return APLICACAO if re.search(r"\bCDB\b|\bRDB\b|\bAPLIC(ACAO)?\b", n) else None
    if re.search(r"\bRESG(ATE)?\b", n) and re.search(r"CDB|RDB|\bAPLIC|INVEST|\bLC[IA]\b", n):
        return RESGATE
    return None


DEPOSITO = "Depósito"  # existe como entrada e como saída


def categoria_pelo_texto(descricao, tipo):
    """Categoria que o próprio texto do extrato já diz: Aplicação, Resgate, Depósito ou None."""
    investimento = categoria_investimento(descricao, tipo)
    if investimento:
        return investimento
    return DEPOSITO if re.search(r"\bDEPOSITO\b", normalizar(descricao)) else None


def chave_importacao(transacoes, conta_id=None):
    """Identificador estável de cada transação para não importar duas vezes. Com conta_id, a mesma
    transação em contas diferentes (ex.: a mesma tarifa em dois bancos) gera chaves diferentes."""
    vistos, chaves = {}, []
    prefixo = f"conta{conta_id}|" if conta_id else ""
    for t in transacoes:
        base = f"{prefixo}{t.data.isoformat()}|{normalizar(t.descricao)}|{t.valor:.2f}"
        n = vistos.get(base, 0)
        vistos[base] = n + 1
        chaves.append(hashlib.sha1(f"{base}|{n}".encode()).hexdigest())
    return chaves


def arquivar(nome_arquivo, conteudo: bytes, banco, ano, mes, pasta=PASTA_EXTRATOS, chave=None):
    """Guarda uma cópia em extratos/AAAA/MM - Mês/Banco - AAAA-MM.ext (cifrada se houver chave).
    Retorna o caminho gravado."""
    import cofre
    destino_dir = Path(pasta) / f"{ano:04d}" / f"{mes:02d} - {MESES[mes - 1]}"
    destino_dir.mkdir(parents=True, exist_ok=True)
    ext = Path(nome_arquivo).suffix.lower()
    base = f"{banco} - {ano:04d}-{mes:02d}"
    destino = destino_dir / f"{base}{ext}"
    n = 2
    while cofre.existe(destino):
        for atual in (destino, destino.with_name(destino.name + cofre.SUFIXO)):
            if atual.exists():
                try:
                    if cofre.ler(atual, chave) == conteudo:
                        return atual  # mesmo arquivo já arquivado
                except Exception:
                    pass
        destino = destino_dir / f"{base} ({n}){ext}"
        n += 1
    return cofre.gravar(destino, conteudo, chave)


def organizar_soltos(pasta_app=Path(__file__).parent, pasta=PASTA_EXTRATOS, chave=None):
    """Move extratos soltos na pasta do app para extratos/AAAA/MM. Retorna lista de (origem, destino)."""
    movidos = []
    for arq in Path(pasta_app).iterdir():
        if arq.suffix.lower() not in (".pdf", ".ofx", ".csv", ".xlsx") or not arq.is_file():
            continue
        conteudo = arq.read_bytes()
        try:
            ext = ler_extrato(arq.name, conteudo)
        except Exception:
            continue
        ano, mes = ext.mes_referencia()
        destino = arquivar(arq.name, conteudo, ext.banco, ano, mes, pasta, chave)
        arq.unlink()
        movidos.append((arq.name, destino))
    return movidos


# ---------------- Tipo de transação e pessoa do PIX ----------------
DESCONHECIDO = "Desconhecido"  # PIX/transferência em que o extrato não traz o nome
PROVAVEL_POUPANCA = "Provável poupança"  # transferência enviada sem nome ou para conta própria (nº)
POUPANCA = "Poupança"  # no Itaú, a poupança é a própria conta com "/500" no final (ex.: 1234.56789-0/500)

# (prefixo da descrição normalizada, tipo exibido, tem pessoa?)
FORMAS = [
    ("PAGAMENTO DE PIX QR", "PIX", True),
    ("PIX ENVIADO", "PIX", True),
    ("PIX RECEBIDO", "PIX", True),
    ("TRANSFERENCIA ENVIADA", "Transferência", True),
    ("TRANSFERENCIA RECEBIDA", "Transferência", True),
    ("TRANSFERENCIA INT", "Transferência", "poupanca"),
    ("TED", "Transferência", True),
    ("COMPRA DEBITO", "Cartão de débito", False),
    ("PAGAMENTO DE BOLETO", "Boleto", False),
    ("PAGAMENTO DE FATURA", "Fatura", False),
    ("DEBITO AUTOMATICO", "Débito automático", False),
    ("PAGAMENTO DE TARIFA", "Tarifa", False),
    ("PAGAMENTO DE SEGURO", "Seguro", False),
    ("PAGAMENTO DE IMPOSTO", "Imposto", False),
    ("IPVA", "Imposto", False),
    ("LICENCIAMENTO", "Imposto", False),
    ("SAIDA PAGAMENTOCONTA", "Pagamento de conta", False),
    ("RENDIMENTOS", "Rendimento", False),
    ("DEPOSITO", "Depósito", False),
    ("SALARIO", "Salário", False),
    ("ENTRADA PGTO", "Benefício", False),
]


def classificar_forma(descricao):
    """Retorna (tipo da transação, pessoa) a partir da descrição do extrato.
    A pessoa só é preenchida em PIX e transferências (de quem recebeu / para quem enviou)."""
    norm = normalizar_texto(descricao)
    if RE_CONTA_POUPANCA.search(descricao):
        return "Transferência", POUPANCA
    # Nubank: "Transferência enviada pelo Pix - NOME - CPF - BANCO"
    if " PELO PIX" in norm:
        partes = [p.strip() for p in descricao.split(" - ")]
        pessoa = partes[1] if len(partes) > 1 else None
        return "PIX", _formatar_pessoa(pessoa) or DESCONHECIDO
    for prefixo, forma, tem_pessoa in FORMAS:
        if norm.startswith(prefixo):
            if tem_pessoa == "poupanca":
                return forma, PROVAVEL_POUPANCA
            if not tem_pessoa:
                return forma, None
            palavras = descricao.split()
            resto = " ".join(palavras[len(prefixo.split()):])
            if prefixo == "PAGAMENTO DE PIX QR":  # a palavra CODE vem da coluna "PIX QR CODE"
                resto = re.sub(r"\bCODE\b", " ", resto, count=1)
            resto = re.sub(r"\s+", " ", resto).strip()
            if not resto or normalizar_texto(resto) in (prefixo, "PIX ENVIADO", "PIX RECEBIDO",
                                                        "TRANSFERENCIA ENVIADA", "TRANSFERENCIA RECEBIDA"):
                if prefixo == "TRANSFERENCIA ENVIADA":
                    return forma, PROVAVEL_POUPANCA
                return forma, DESCONHECIDO
            return forma, _formatar_pessoa(resto)
    return _forma_generica(descricao, norm)


# Outros bancos (Santander, Bradesco, Banco do Brasil, Caixa...): cada um escreve de um jeito
# ("Pix - Enviado", "TRANSF PIX DES:", "ENVIO PIX", "PIX EMIT"), então procura palavras-chave em qualquer posição.
_GENERICAS = [
    (r"\bPIX\b", "PIX", True),
    (r"\b(TED|DOC|TEV|TRANSF\w*|TRANSFERENCIA)\b", "Transferência", True),
    (r"\b(BOLETO|COBRANCA|TITULO|PAGTO? CONTA|CONVENIO)\b", "Boleto", False),
    (r"\b(FATURA|CARTAO DE CREDITO|CART CRED)\b", "Fatura", False),
    (r"\b(COMPRA|VISA ELECTRON|MAESTRO|ELO DEBITO|DEB(ITO)? (EM )?CARTAO|CARTAO DEBITO|COMPRA CARTAO)\b",
     "Cartão de débito", False),
    (r"\b(DEB(ITO)?\.? AUT(OMATICO)?|DEBITO AUTOM)\b", "Débito automático", False),
    (r"\b(TARIFA|TAR\b|CESTA|PACOTE SERV|MENSALIDADE PACOTE)", "Tarifa", False),
    (r"\b(SAQUE|SAQ)\b", "Saque", False),
    (r"\b(IOF|IMPOSTO|IPVA|DARF|GPS|DAS)\b", "Imposto", False),
    (r"\b(RENDIMENTO|REND\b|JUROS POUP|REMUNERACAO)", "Rendimento", False),
    (r"\b(DEPOSITO|DEP\b)", "Depósito", False),
    (r"\b(SALARIO|PROVENTOS|FOLHA)\b", "Salário", False),
    (r"\b(INSS|BENEFICIO)\b", "Benefício", False),
]
# palavras que acompanham PIX/transferência e não fazem parte do nome da pessoa
_SEM_NOME = re.compile(
    r"\b(PIX|TED|DOC|TEV|TRANSF\w*|TRANSFERENCIA|ENVIAD[OA]|RECEBID[OA]|EMIT(IDO)?|RECEB|ENVIO|"
    r"ENV|REC|DES|REM|PARA|DE|QR ?CODE|QRCODE|AGENDAD[OA]|CHAVE|CONTA|CORRENTE|POUPANCA|"
    r"MESMA TITULARIDADE|OUTRA TITULARIDADE|INTERNET|BANKING|MOBILE|APP|CEL|ON ?LINE|SAIDA|ENTRADA|"
    r"CREDITO|DEBITO|CR|DB|C|D|OUTRA IF|IF|PAGAMENTO|PAGTO|PGTO|COMPRA)\b|[-–:/*.]|\d+", re.I)


def _forma_generica(descricao, norm=None):
    norm = norm or normalizar_texto(descricao)
    for padrao, forma, tem_pessoa in _GENERICAS:
        if re.search(padrao, norm):
            if not tem_pessoa:
                return forma, None
            sem_acento = unicodedata.normalize("NFKD", descricao).encode("ascii", "ignore").decode()
            resto = re.sub(r"\s+", " ", _SEM_NOME.sub(" ", sem_acento)).strip()
            return forma, (_formatar_pessoa(resto) if len(resto) >= 3 else DESCONHECIDO)
    return "Outros", None


@lru_cache(maxsize=50000)
def normalizar_texto(txt):
    """Como normalizar(), mas mantém os números."""
    txt = unicodedata.normalize("NFKD", txt).encode("ascii", "ignore").decode()
    return re.sub(r"\s+", " ", txt.upper()).strip()


_MINUSCULAS = {"de", "da", "do", "das", "dos", "e"}
_SIGLAS = {"LTDA", "S/A", "SA", "ME", "EPP", "EIRELI"}


def _formatar_pessoa(nome):
    if not nome:
        return None
    nome = re.sub(r"\s*-\s*$", "", nome.strip())
    nome = re.sub(r"^(REM|DES|DE|PARA)\s*:\s*", "", nome, flags=re.I)  # Bradesco: "REM: FULANO", "DES: FULANO"
    nome = re.sub(r"\s+\d{2}/\d{2}(/\d{2,4})?$", "", nome)
    palavras = []
    for i, p in enumerate(nome.split()):
        if p.upper() in _SIGLAS:
            palavras.append(p.upper())
        elif i and p.lower() in _MINUSCULAS:
            palavras.append(p.lower())
        else:
            palavras.append(p.capitalize())
    return " ".join(palavras)
