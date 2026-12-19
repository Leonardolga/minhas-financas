"""Leitura de extratos bancários (Itaú PDF, OFX, Nubank CSV) e arquivamento por ano/mês."""
import csv
import hashlib
import io
import re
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


def normalizar(txt):
    """Maiúsculas, sem acentos e sem números: base para as regras de categoria."""
    txt = unicodedata.normalize("NFKD", txt).encode("ascii", "ignore").decode()
    txt = re.sub(r"\d+", " ", txt.upper())
    return re.sub(r"\s+", " ", txt).strip()


# ---------------- Itaú (PDF de conta corrente) ----------------
def ler_itau_pdf(texto):
    linhas = texto.splitlines()
    transacoes, atual, dentro = [], None, False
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
                continue  # linha de saldo do dia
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
    return Extrato("Itaú", transacoes, periodo_fim, titular_itau(texto), valores_poupanca)


def titular_itau(texto):
    """No Itaú o nome do titular vem na linha logo antes de "CPF: ..."."""
    linhas = [l.strip() for l in texto.splitlines()]
    for i, l in enumerate(linhas[:15]):
        if l.startswith("CPF:") and i > 0 and linhas[i - 1]:
            return _formatar_pessoa(linhas[i - 1])
    return None


# ---------------- OFX (Itaú, Nubank e outros bancos) ----------------
def ler_ofx(texto, banco="OFX"):
    transacoes = []
    for bloco in re.findall(r"<STMTTRN>(.*?)(?:</STMTTRN>|(?=<STMTTRN>)|</BANKTRANLIST>)", texto, re.S | re.I):
        def campo(nome):
            m = re.search(rf"<{nome}>([^<\r\n]*)", bloco, re.I)
            return m.group(1).strip() if m else ""
        dt, val = campo("DTPOSTED")[:8], campo("TRNAMT")
        if not dt or not val:
            continue
        desc = campo("MEMO") or campo("NAME") or "Sem descrição"
        transacoes.append(Transacao(datetime.strptime(dt, "%Y%m%d").date(), desc,
                                    float(val.replace(",", "."))))
    fim = re.search(r"<DTEND>(\d{8})", texto, re.I)
    periodo_fim = datetime.strptime(fim.group(1), "%Y%m%d").date() if fim else None
    if re.search(r"nu\s?pagamentos|nubank|<BANKID>0*260\b", texto, re.I):
        banco = "Nubank"
    elif re.search(r"ita[uú]|<BANKID>0*341\b", texto, re.I):
        banco = "Itaú"
    return Extrato(banco, transacoes, periodo_fim)


# ---------------- Nubank (CSV da conta e do cartão) ----------------
def ler_nubank_csv(texto):
    leitor = csv.DictReader(io.StringIO(texto.lstrip("\ufeff")))
    campos = [c.strip().lower() for c in (leitor.fieldnames or [])]
    transacoes = []
    for linha in leitor:
        l = {k.strip().lower(): (v or "").strip() for k, v in linha.items() if k}
        if "descrição" in campos or "descricao" in campos:  # conta: Data,Valor,Identificador,Descrição
            d = datetime.strptime(l["data"], "%d/%m/%Y").date()
            v = float(l["valor"])
            desc = l.get("descrição") or l.get("descricao")
        else:  # cartão: date,title,amount (valor positivo = compra)
            d = datetime.strptime(l["date"], "%Y-%m-%d").date()
            v = -float(l["amount"])
            desc = l["title"]
        if v:
            transacoes.append(Transacao(d, desc, v))
    return Extrato("Nubank", transacoes)


def ler_extrato(nome_arquivo, conteudo: bytes):
    ext = Path(nome_arquivo).suffix.lower()
    if ext == ".pdf":
        import pdfplumber
        with pdfplumber.open(io.BytesIO(conteudo)) as pdf:
            texto = "\n".join(p.extract_text() or "" for p in pdf.pages)
        if re.search(r"ita[uú]", texto, re.I) and "Data Lançamentos" in texto:
            return ler_itau_pdf(texto)
        raise ValueError("Ainda não sei ler este modelo de PDF. Por enquanto: PDF do Itaú, "
                         "OFX de qualquer banco e CSV do Nubank.")
    texto = conteudo.decode("utf-8", errors="ignore")
    if ext == ".ofx" or "<OFX>" in texto.upper():
        return ler_ofx(texto)
    if ext == ".csv":
        return ler_nubank_csv(texto)
    raise ValueError("Formato não suportado. Use PDF (Itaú), OFX ou CSV (Nubank).")


def chave_importacao(transacoes):
    """Identificador estável de cada transação para não importar duas vezes."""
    vistos, chaves = {}, []
    for t in transacoes:
        base = f"{t.data.isoformat()}|{normalizar(t.descricao)}|{t.valor:.2f}"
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
        if arq.suffix.lower() not in (".pdf", ".ofx", ".csv") or not arq.is_file():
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
    return "Outros", None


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
    palavras = []
    for i, p in enumerate(nome.split()):
        if p.upper() in _SIGLAS:
            palavras.append(p.upper())
        elif i and p.lower() in _MINUSCULAS:
            palavras.append(p.lower())
        else:
            palavras.append(p.capitalize())
    return " ".join(palavras)
