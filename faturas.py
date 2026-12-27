"""Leitura de faturas de cartão de crédito em PDF.

O Itaú tem leitor próprio (conferido com faturas reais). Para os outros bancos há um
leitor genérico, que procura linhas com data + descrição + valor; como não foi conferido
com faturas reais desses bancos, a tela de importação pede para a pessoa revisar.
"""
import io
import re
import unicodedata
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta

from importador import valor_br

# A fatura do Itaú tem duas colunas. Tudo que começa à direita desta posição (em pontos)
# é a coluna direita: resumo, parcelas das próximas faturas, limites etc.
DIVISA_COLUNAS = 345

RE_ITEM = re.compile(r"^(\d{2}/\d{2})\s*(.+?)\s+(-\s?)?(\d{1,3}(?:\.\d{3})*,\d{2})$")
RE_PARCELA = re.compile(r"\s*(\d{2})/(\d{2})$")
RE_VALOR = r"(-?\s?\d{1,3}(?:\.\d{3})*,\d{2})"


@dataclass
class ItemFatura:
    data: date
    descricao: str
    valor: float  # positivo = gasto; negativo = estorno/crédito
    parcela: str = ""  # "03/10" quando parcelado
    internacional: bool = False
    cartao: str = ""  # final do cartão do bloco (faturas com titular + adicionais); vazio = o da fatura


@dataclass
class Fatura:
    banco: str
    cartao: str  # final do cartão, ex.: "1234"
    vencimento: date
    emissao: date
    total_fatura: float  # valor do boleto
    total_lancamentos: float  # soma do que foi gasto no período
    itens: list = field(default_factory=list)
    generica: bool = False  # lida pelo leitor genérico: precisa de revisão
    avisos: list = field(default_factory=list)  # recados para a pessoa (soma não bate, total não achado)
    estranhas: list = field(default_factory=list)  # linhas com data e valor que não deu para ler
    subtotais: dict = field(default_factory=dict)  # final do cartão → "total do cartão" achado no PDF

    @property
    def cartoes(self):
        """Finais dos cartões que aparecem nos itens, na ordem em que aparecem."""
        vistos = []
        for i in self.itens:
            c = i.cartao or self.cartao
            if c not in vistos:
                vistos.append(c)
        return vistos

    @property
    def soma_itens(self):
        return round(sum(i.valor for i in self.itens), 2)

    @property
    def confere(self):
        return abs(self.soma_itens - self.total_lancamentos) < 0.01


def e_fatura(texto):
    t = texto.replace(" ", "")
    return "Totaldestafatura" in t and "Lançamentos:compras" in t


class EhExtrato(ValueError):
    """Mandaram o extrato da conta no lugar da fatura do cartão."""

    def __init__(self):
        super().__init__("Este arquivo é o extrato da conta, não a fatura do cartão. Envie na aba Extrato.")


def _sem_espacos(texto):
    t = unicodedata.normalize("NFKD", texto).encode("ascii", "ignore").decode()
    return re.sub(r"\s+", "", t.lower())


def parece_fatura(texto):
    t = _sem_espacos(texto)
    return any(m in t for m in ("totaldafatura", "totaldestafatura", "pagamentominimo"))


def parece_extrato(texto):
    """Extrato de conta (de qualquer banco), para o leitor de fatura não tentar adivinhar em cima dele."""
    if parece_fatura(texto):
        return False
    t = _sem_espacos(texto)
    if "itau" in t and "datalancamentos" in t:
        return True
    if re.search(r"extrato(de|da)?(conta|mensal|consolidado)", t[:800]):
        return True
    return "saldododia" in t or ("totaldeentradas" in t and "totaldesaidas" in t)


def _texto_colunas(pdf):
    """Texto da coluna esquerda e da direita de cada página, nessa ordem."""
    partes = []
    for p in pdf.pages:
        for caixa in ((0, 0, DIVISA_COLUNAS, p.height), (DIVISA_COLUNAS, 0, p.width, p.height)):
            partes.append(p.crop(caixa).extract_text() or "")
    return "\n".join(partes)


def _data_compra(ddmm, emissao):
    dia, mes = int(ddmm[:2]), int(ddmm[3:])
    ano = emissao.year if mes <= emissao.month else emissao.year - 1
    try:
        return date(ano, mes, dia)
    except ValueError:  # 29/02 em ano não bissexto
        return date(ano, mes, 28)


def _achar(padrao, texto, obrigatorio=True):
    m = re.search(padrao, texto)
    if not m:
        if obrigatorio:
            raise ValueError("Não reconheci esta fatura (faltou: " + padrao + ").")
        return None
    return m.group(1)


def ler_fatura_itau(conteudo: bytes):
    import pdfplumber

    with pdfplumber.open(io.BytesIO(conteudo)) as pdf:
        inteiro = "\n".join(p.extract_text() or "" for p in pdf.pages)
        colunas = _texto_colunas(pdf)
    compacto = inteiro.replace(" ", "")
    if not e_fatura(inteiro):
        raise ValueError("Este PDF não parece uma fatura de cartão do Itaú.")

    vencimento = datetime.strptime(_achar(r"Vencimento:(\d{2}/\d{2}/\d{4})", compacto), "%d/%m/%Y").date()
    emissao = datetime.strptime(_achar(r"Emissão:(\d{2}/\d{2}/\d{4})", compacto), "%d/%m/%Y").date()
    total_fatura = valor_br(_achar(r"=Totaldestafatura(\d{1,3}(?:\.\d{3})*,\d{2})", compacto))
    total_lanc = valor_br(_achar(r"Totaldoslançamentosatuais(\d{1,3}(?:\.\d{3})*,\d{2})", compacto))
    cartao = _achar(r"\d{4}\.XXXX\.XXXX\.(\d{4})", compacto, False) or _achar(r"final(\d{4})", compacto, False) or ""

    fatura = Fatura("Itaú", cartao, vencimento, emissao, total_fatura, total_lanc)
    secao = None  # None, "nacional" ou "internacional"
    vistos_iof = False
    atual = ""  # final do cartão do bloco (titular e adicionais: "NOME (final 1234)")
    for linha in colunas.splitlines():
        linha = linha.strip()
        sem_espaco = linha.replace(" ", "")
        if sem_espaco.startswith("Lançamentos:compras") or sem_espaco.startswith("Lançamentos:produtos"):
            secao = "nacional"
            if sem_espaco.startswith("Lançamentos:produtos"):  # anuidade, seguro: do cartão da fatura
                atual = fatura.cartao
            continue
        m_sub = re.match(r"Lançamentosnocartão\(final(\d{4})\)" + RE_VALOR, sem_espaco)
        if m_sub:  # subtotal do cartão: o bloco do próximo cartão continua na mesma seção
            fatura.subtotais[m_sub.group(1)] = round(fatura.subtotais.get(m_sub.group(1), 0)
                                                     + valor_br(m_sub.group(2)), 2)
            continue
        m_dono = re.match(r"^(\D.*?)\(final(\d{4})\)$", sem_espaco)
        if m_dono and secao:
            atual = m_dono.group(2)
            if not fatura.cartao:
                fatura.cartao = atual
            continue
        if sem_espaco.startswith("Lançamentosinternacionais") or sem_espaco.startswith("Lançamentosinternaci"):
            secao = "internacional"
            continue
        m_iof = re.match(r"RepassedeIOFemR\$" + RE_VALOR, sem_espaco)
        if m_iof and not vistos_iof:
            valor = valor_br(m_iof.group(1).replace(" ", ""))
            if valor:
                fatura.itens.append(ItemFatura(emissao, "IOF de compra internacional", valor, "", True))
            vistos_iof = True
            continue
        if (sem_espaco.startswith("Compraspar")
                or sem_espaco.startswith("Totaldoslançamentos")
                or sem_espaco.startswith("Totaltransações") or sem_espaco.startswith("Totallançamentos")
                or sem_espaco.startswith("Pagamentosefetuados") or sem_espaco.startswith("Limitesdecrédito")
                or sem_espaco.startswith("Encargos")):
            secao = None
            continue
        if not secao:
            continue
        m = RE_ITEM.match(linha)
        if not m:
            continue
        ddmm, desc, negativo, valor = m.groups()
        if re.match(r"(?i)pagamento", desc.replace(" ", "")):
            continue
        parcela = ""
        mp = RE_PARCELA.search(desc)
        if mp and int(mp.group(1)) <= int(mp.group(2)):
            parcela = f"{mp.group(1)}/{mp.group(2)}"
            desc = desc[: mp.start()]
        desc = re.sub(r"\s+", " ", desc).strip(" -")
        v = valor_br(valor) * (-1 if negativo else 1)
        fatura.itens.append(ItemFatura(_data_compra(ddmm, emissao), desc, v, parcela, secao == "internacional",
                                       cartao="" if atual == fatura.cartao else atual))
    return fatura


# ----------------------------------------------------------------- leitor genérico

MESES_ABREV = {"jan": 1, "fev": 2, "mar": 3, "abr": 4, "mai": 5, "jun": 6,
               "jul": 7, "ago": 8, "set": 9, "out": 10, "nov": 11, "dez": 12}
_MES = r"(?:jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)[a-zç]*\.?"

# Ordem importa: nomes mais específicos antes ("banco do brasil" antes de "brasil").
BANCOS_FATURA = [
    (r"nubank|nu pagamentos", "Nubank"),
    (r"ita[uú]", "Itaú"),
    (r"santander", "Santander"),
    (r"bradesco|bradescard", "Bradesco"),
    (r"banco do brasil|ourocard", "Banco do Brasil"),
    (r"caixa econ[oô]mica|cart[aã]o caixa|\bcaixa\b", "Caixa"),
    (r"banco inter\b|\binter\b", "Inter"),
    (r"\bc6\b|c6 bank", "C6 Bank"),
    (r"\bbtg\b", "BTG"),
    (r"\bxp\b", "XP"),
    (r"sicoob", "Sicoob"),
    (r"sicredi", "Sicredi"),
    (r"mercado pago", "Mercado Pago"),
    (r"picpay", "PicPay"),
    (r"porto seguro|porto bank", "Porto"),
    (r"\bneon\b", "Neon"),
    (r"\bpan\b|banco pan", "Pan"),
    (r"will bank", "Will Bank"),
]

# Data no começo da linha: 05/11, 05/11/2026, 05/11/26, 05 NOV, 05 de nov
_RE_DATA = re.compile(r"^(\d{1,2})[/.](\d{1,2})(?:[/.](\d{2,4}))?\s+|^(\d{1,2})\s*(?:de\s+)?(" + _MES + r")(?:\s*(\d{4}))?\s+", re.I)
# Valor no fim da linha: 1.234,56 | R$ 1.234,56 | -1.234,56 | 1.234,56- | − R$ 23,50 | 23,50 C (crédito) | US$ ... R$
# Valor: 1.234,56 | R$ 1.234,56 | -1.234,56 | 1.234,56- | − R$ 23,50 | 23,50 C (crédito). Pode haver texto
# depois (outra coluna da página); só o primeiro valor depois da descrição conta.
_RE_VALOR_G = re.compile(r"\s+([-−–+]?)\s*(?:R\$\s*)?([-−–]?)\s*(\d{1,3}(?:\.\d{3})+,\d{2}|\d+,\d{2})"
                         r"(?:\s*([-−–]|CR|C|D)(?=\s|$))?(?=\s|$)", re.I)
_RE_MOEDA_FORA = re.compile(r"(US\$|USD|U\$|EUR|€|GBP)\s*$", re.I)
_RE_PARCELA_G = re.compile(r"\s*(?:-\s*)?(?:parcela\s*)?(?<!\d)(\d{1,2})\s*(?:/|de)\s*(\d{1,2})\b\s*$", re.I)

# Linhas que têm data e valor mas não são compras
_IGNORAR = re.compile(
    r"pagamento|pgto|saldo anterior|saldo em aberto|\btotal\b|subtotal|\blimite|vencimento|"
    r"valor m[ií]nimo|pagto|fatura anterior|cr[eé]dito rotativo|juros do rotativo previsto|"
    r"melhor dia|fechamento|per[ií]odo|cet\b|custo efetivo", re.I)


def detectar_banco(texto):
    baixo = texto.lower()
    for padrao, nome in BANCOS_FATURA:
        if re.search(padrao, baixo):
            return nome
    return "Cartão"


def _final_cartao(texto):
    for padrao in (r"(?:final|terminado em|t[eé]rmino)\s*:?\s*(\d{4})\b",
                   r"(?:\d{4}|[X*•.]{4})[\s.]*[X*•]{4}[\s.]*[X*•]{4}[\s.]*(\d{4})\b",
                   r"[X*•]{2,}\s*(\d{4})\b"):
        m = re.search(padrao, texto, re.I)
        if m:
            return m.group(1)
    return ""


def _data_texto(txt):
    """'05/11/2026', '05/11/26' ou '05 NOV 2026' → date (ou None)."""
    txt = txt.strip()
    m = re.match(r"(\d{1,2})[/.](\d{1,2})[/.](\d{2,4})", txt)
    try:
        if m:
            ano = int(m.group(3))
            return date(ano + 2000 if ano < 100 else ano, int(m.group(2)), int(m.group(1)))
        m = re.match(r"(\d{1,2})\s*(?:de\s+)?(" + _MES + r")\s*(?:de\s+)?(\d{4})", txt, re.I)
        if m:
            return date(int(m.group(3)), MESES_ABREV[m.group(2)[:3].lower()], int(m.group(1)))
    except ValueError:
        return None
    return None


_DATA_COMPLETA = r"(\d{1,2}[/.]\d{1,2}[/.]\d{2,4}|\d{1,2}\s*(?:de\s+)?" + _MES + r"\s*(?:de\s+)?\d{4})"


def _data_rotulo(rotulos, texto):
    for rotulo in rotulos:
        m = re.search(rotulo + r"[^\n\d]{0,40}?" + _DATA_COMPLETA, texto, re.I)
        if m:
            d = _data_texto(m.group(1))
            if d:
                return d
    return None


def _total_rotulo(texto):
    # Alguns PDFs saem sem espaços ("Totaldestafatura"), por isso \s*.
    for rotulo in (r"total\s*desta\s*fatura", r"valor\s*total\s*desta\s*fatura", r"total\s*da\s*fatura(?!\s*anterior)",
                   r"valor\s*total\s*da\s*fatura(?!\s*anterior)", r"total\s*da\s*sua\s*fatura",
                   r"valor\s*da\s*fatura(?!\s*anterior)", r"total\s*a\s*pagar", r"valor\s*(?:total\s*)?a\s*pagar"):
        for m in re.finditer(rotulo + r"[^\n\d]{0,30}?(\d{1,3}(?:\.\d{3})*,\d{2})", texto, re.I):
            if valor_br(m.group(1)):
                return valor_br(m.group(1))
    return None


def _ler_linha(linha, emissao):
    """Tenta ler uma linha como lançamento. Devolve ItemFatura, 'ignorar' ou None."""
    m = _RE_DATA.match(linha)
    if not m:
        return None
    valores = list(_RE_VALOR_G.finditer(linha, m.end() - 1))
    if not valores:
        return None
    mv = valores[0]
    desc = linha[m.end():mv.start()].strip()
    internacional = False
    if _RE_MOEDA_FORA.search(desc) and len(valores) > 1:
        # "STEAM US$ 10,00 R$ 52,30": o valor em reais é o seguinte
        internacional = True
        desc = _RE_MOEDA_FORA.sub("", desc).strip()
        mv = valores[1]
    if not desc or not re.search(r"[A-Za-zÀ-ú]", desc):
        return None
    if _IGNORAR.search(desc):
        return "ignorar"
    sinal_antes, sinal_meio, numero, sufixo = mv.groups()
    negativo = bool((sinal_antes and sinal_antes != "+") or sinal_meio
                    or (sufixo and sufixo.upper() in ("-", "−", "–", "C", "CR")))
    if re.search(r"estorno|cr[eé]dito|reembolso|devolu", desc, re.I):
        negativo = True
    if m.group(1):
        dia, mes, ano = int(m.group(1)), int(m.group(2)), m.group(3)
    else:
        dia, mes, ano = int(m.group(4)), MESES_ABREV[m.group(5)[:3].lower()], m.group(6)
    if not (1 <= mes <= 12 and 1 <= dia <= 31):
        return None
    if ano:
        a = int(ano)
        try:
            quando = date(a + 2000 if a < 100 else a, mes, dia)
        except ValueError:
            return None
    else:
        quando = _data_compra(f"{dia:02d}/{mes:02d}", emissao)
    parcela = ""
    mp = _RE_PARCELA_G.search(desc)
    if mp and 1 <= int(mp.group(1)) <= int(mp.group(2)) and int(mp.group(2)) > 1:
        parcela = f"{int(mp.group(1)):02d}/{int(mp.group(2)):02d}"
        desc = desc[:mp.start()]
    desc = re.sub(r"\s+", " ", desc).strip(" -–·•")
    if not desc:
        return None
    internacional = internacional or bool(re.search(r"US\$|USD|EUR|€|internacional", desc, re.I))
    valor = valor_br(numero) * (-1 if negativo else 1)
    return ItemFatura(quando, desc, valor, parcela, internacional)


def _reais(v):
    return "R$ " + f"{v:,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")


def _contar_itens(txt):
    hoje = date.today()
    return sum(1 for l in txt.splitlines() if isinstance(_ler_linha(l.strip(), hoje), ItemFatura))


def _divisa_colunas(pagina):
    """Posição x da separação entre duas colunas de lançamentos, ou None se a página tem uma coluna só.
    Procura uma faixa vertical no meio da página que quase nenhuma palavra atravessa. Só aceita se, lendo
    as duas metades separadas, aparecem MAIS lançamentos do que lendo a página inteira (assim o espaço
    entre as colunas de uma tabela comum não é confundido com duas colunas)."""
    todas = pagina.extract_words()
    if len(todas) < 20:
        return None
    w = float(pagina.width)
    # só as linhas (mesma altura) que têm data ou valor: cabeçalho e textos longos não contam
    por_linha = {}
    for p in todas:
        por_linha.setdefault(round(p["top"] / 3), []).append(p)
    palavras = [p for ps in por_linha.values()
                if any(re.fullmatch(r"\d{1,2}/\d{1,2}|[-−]?\d{1,3}(?:\.\d{3})*,\d{2}", q["text"]) for q in ps)
                for p in ps]
    if len(palavras) < 10:
        return None
    linhas = {round(p["top"] / 3) for p in palavras}
    limite = 0.15 * len(linhas)
    # faixas verticais (contínuas) que quase nenhuma palavra atravessa; cada uma é uma candidata
    livres = [x for x in range(int(w * 0.25), int(w * 0.75), 2)
              if sum(1 for p in palavras if p["x0"] < x < p["x1"]) <= limite]
    candidatas, faixa = [], []
    for x in livres + [None]:
        if faixa and (x is None or x - faixa[-1] > 2):
            candidatas.append(faixa[len(faixa) // 2])
            faixa = []
        if x is not None:
            faixa.append(x)
    inteira = _contar_itens(pagina.extract_text() or "")
    melhor, x_melhor = inteira, None
    for x in candidatas:
        esquerda = _contar_itens(pagina.crop((0, 0, x, pagina.height)).extract_text() or "")
        direita = _contar_itens(pagina.crop((x, 0, w, pagina.height)).extract_text() or "")
        if esquerda >= 1 and direita >= 1 and esquerda + direita > melhor:
            melhor, x_melhor = esquerda + direita, x
    return x_melhor


def _texto_lancamentos(pdf):
    """Texto para procurar lançamentos: página em duas colunas vira coluna esquerda + direita."""
    partes = []
    for p in pdf.pages:
        x = _divisa_colunas(p)
        if x is None:
            partes.append(p.extract_text() or "")
        else:
            partes.append(p.crop((0, 0, x, p.height)).extract_text() or "")
            partes.append(p.crop((x, 0, p.width, p.height)).extract_text() or "")
    return "\n\f\n".join(partes)  # \f marca a troca de coluna/página


def ler_fatura_generica(conteudo: bytes):
    import pdfplumber

    with pdfplumber.open(io.BytesIO(conteudo)) as pdf:
        texto = "\n".join(p.extract_text() or "" for p in pdf.pages)
        if not texto.strip():
            raise ValueError("Não encontrei texto neste PDF (pode ser uma imagem escaneada).")
        lancamentos = _texto_lancamentos(pdf)
    return ler_fatura_texto(texto, lancamentos)


# Seções que listam parcelas das PRÓXIMAS faturas: não são gastos desta fatura.
_RE_FUTURAS = re.compile(r"pr[oó]ximas\s*faturas|lan[cç]amentos\s*futuros|parcelas?\s*(?:a\s*vencer|futuras)", re.I)


def _titulo_futuras(linha):
    """Título curto de seção de parcelas futuras (não frase explicativa, não linha de total com valor)."""
    inicio = re.sub(r"(?i)^compras\s*parceladas\s*[-–:]?\s*", "", linha)
    return (len(linha) <= 60 and _RE_FUTURAS.match(inicio) is not None
            and not re.search(r"\d,\d{2}\s*$", linha))


def ler_fatura_texto(texto, lancamentos=None):
    """Lê o texto de uma fatura de qualquer banco. Separado do PDF para facilitar testes.
    lancamentos: texto já separado por colunas (se a página tiver duas); senão usa o texto inteiro."""
    vencimento = _data_rotulo([r"vencimento", r"vence\s*em", r"pagar\s*at[eé]"], texto)
    emissao = _data_rotulo([r"emiss[aã]o", r"fechamento", r"data\s*de\s*corte", r"fechou\s*em"], texto)
    if not vencimento and emissao:
        vencimento = emissao + timedelta(days=7)
    if not vencimento:
        vencimento = date.today()  # a pessoa corrige na revisão
    if not emissao or emissao > vencimento:
        emissao = vencimento - timedelta(days=7)

    fatura = Fatura(detectar_banco(texto), _final_cartao(texto), vencimento, emissao, 0.0, 0.0, generica=True)
    cartao_atual, futuras = "", False
    for bruta in (lancamentos or texto).splitlines():
        linha = bruta.strip(" \t\r\n")
        if not linha:
            continue
        item = _ler_linha(linha, emissao)
        if isinstance(item, ItemFatura):
            if not futuras:
                item.cartao = cartao_atual
                fatura.itens.append(item)
            continue
        final = _final_cartao(linha)
        if final and re.search(r"\btotal\b", linha, re.I):
            m = re.search(r"(\d{1,3}(?:\.\d{3})*,\d{2})\s*$", linha)
            if m:
                fatura.subtotais[final] = valor_br(m.group(1))
            continue
        if final and item is None:
            cartao_atual, futuras = final, False  # começa o bloco de outro cartão
            continue
        if linha == "\f":
            futuras = False  # outra coluna ou página
            continue
        if _titulo_futuras(linha):
            futuras = True
            continue
        if item is None and _RE_DATA.match(linha) and re.search(r"\d,\d{2}", linha) and not futuras:
            fatura.estranhas.append(linha)  # tinha data e valor, mas não deu para ler

    if not fatura.itens:
        raise ValueError("Não encontrei lançamentos (data, descrição e valor) neste PDF.")
    if fatura.itens[0].cartao:
        fatura.cartao = fatura.itens[0].cartao
    for i in fatura.itens:
        i.cartao = i.cartao or fatura.cartao
    total = _total_rotulo(texto)
    fatura.total_fatura = total if total is not None else fatura.soma_itens
    fatura.total_lancamentos = fatura.soma_itens
    if total is None:
        fatura.avisos.insert(0, "Não achei o total da fatura no PDF para conferir a soma. Confira os itens com a fatura.")
    elif abs(total - fatura.soma_itens) >= 0.01:
        fatura.avisos.insert(0, f"A soma dos itens ({_reais(fatura.soma_itens)}) é diferente do total da fatura "
                                f"({_reais(total)}). Pode ter faltado ou sobrado alguma linha, ou a diferença é "
                                "saldo anterior, juros ou pagamento.")
    for final, sub in fatura.subtotais.items():
        soma = round(sum(i.valor for i in fatura.itens if i.cartao == final), 2)
        if abs(soma - sub) >= 0.01:
            fatura.avisos.append(f"Cartão final {final}: a soma dos itens ({_reais(soma)}) é diferente do total "
                                 f"desse cartão no PDF ({_reais(sub)}).")
    return fatura


# ---------------- Nubank (fatura do cartão em PDF) ----------------
# Linha de compra: "15 ABR •••• 1234 Loja X - Parcela 2/10 R$ 120,00" ou "12 ABR Desconto ... −R$ 3,10"
_RE_ITEM_NU = re.compile(r"^(\d{1,2})\s+(" + _MES + r")\s+(?:[•*.]{4}\s*(\d{4})\s+)?(.+?)\s+([-−–])?\s*R\$\s*"
                         r"(\d{1,3}(?:\.\d{3})*,\d{2})$", re.I)
# Título de bloco: "Fulano F Silva R$ 1.234,56" (titular), "Compras de Fulana R$ 10,00" (adicional), "Pagamentos -R$ ..."
_RE_BLOCO_NU = re.compile(r"^([^\d•].*?)\s+[-−–]?\s*R\$\s*\d{1,3}(?:\.\d{3})*,\d{2}$")
_RE_DATA_NU = r"(\d{1,2}\s+" + _MES + r"\s+\d{4})"


def e_fatura_nubank(texto):
    return bool(re.search(r"nu pagamentos", texto, re.I)) and bool(re.search(r"TRANSA[ÇC][ÕO]ES\s+DE", texto))


def _valor_rotulo_nu(rotulo, texto):
    m = re.search(rotulo + r"[^\n]*?([-−–])?\s*R\$\s*(\d{1,3}(?:\.\d{3})*,\d{2})", texto, re.I)
    if not m:
        return None
    return valor_br(m.group(2)) * (-1 if m.group(1) else 1)


def ler_fatura_nubank_texto(texto):
    """Fatura do cartão Nubank (PDF baixado do app). Conferida com uma fatura real: a soma das compras
    bate com "Total de compras" + "Outros lançamentos" do resumo."""
    vencimento = _data_rotulo([r"data\s*de\s*vencimento"], texto) or _data_rotulo([r"vencimento"], texto)
    emissao = _data_rotulo([r"emiss[aã]o\s*e\s*envio", r"emiss[aã]o"], texto)
    if not vencimento:
        raise ValueError("Não achei a data de vencimento desta fatura do Nubank.")
    if not emissao or emissao > vencimento:
        emissao = vencimento - timedelta(days=7)
    fatura = Fatura("Nubank", "", vencimento, emissao, 0.0, 0.0)
    dentro, pagamentos, cartao_bloco = False, False, ""
    for bruta in texto.splitlines():
        linha = re.sub(r"\s+", " ", bruta).strip()
        if re.match(r"TRANSA[ÇC][ÕO]ES\s+DE", linha):
            dentro = True
            continue
        if not dentro or not linha:
            continue
        m = _RE_ITEM_NU.match(linha)
        if not m:
            mb = _RE_BLOCO_NU.match(linha)
            if mb and not re.match(r"(fatura|total|saldo|limite)\b", mb.group(1), re.I):
                pagamentos = bool(re.match(r"pagamentos?$", mb.group(1).strip(), re.I))
                cartao_bloco = ""
            continue
        dia, mes, final, desc, sinal, numero = m.groups()
        if pagamentos or re.match(r"pagamento\s+em\b", desc, re.I):
            continue
        final = final or ""
        if final and not cartao_bloco:
            cartao_bloco = final  # cada bloco (titular, adicional) é um cartão; cartões virtuais ficam juntos
        quando = _data_compra(f"{int(dia):02d}/{MESES_ABREV[mes[:3].lower()]:02d}", emissao)
        parcela = ""
        mp = re.search(r"\s*-\s*parcela\s+(\d{1,2})\s*/\s*(\d{1,2})\s*$", desc, re.I)
        if mp:
            parcela = f"{int(mp.group(1)):02d}/{int(mp.group(2)):02d}"
            desc = desc[:mp.start()]
        valor = valor_br(numero) * (-1 if sinal else 1)
        internacional = bool(re.search(r"US\$|USD|EUR|€|internacional", desc, re.I))
        fatura.itens.append(ItemFatura(quando, desc.strip(" -"), valor, parcela, internacional, cartao_bloco))
    if not fatura.itens:
        raise ValueError("Não encontrei as compras desta fatura do Nubank.")
    fatura.cartao = next((i.cartao for i in fatura.itens if i.cartao), "")
    for i in fatura.itens:
        i.cartao = i.cartao or fatura.cartao
    compras = _valor_rotulo_nu(r"total\s*de\s*compras", texto)
    outros = _valor_rotulo_nu(r"outros\s*lan[cç]amentos", texto) or 0.0
    total = _valor_rotulo_nu(r"total\s*a\s*pagar", texto)
    fatura.total_fatura = total if total is not None else fatura.soma_itens
    fatura.total_lancamentos = round(compras + outros, 2) if compras is not None else fatura.soma_itens
    if not fatura.confere:
        # algo diferente do que já vimos: a pessoa confere antes de importar
        fatura.generica = True
        fatura.avisos.append(f"A soma das compras ({_reais(fatura.soma_itens)}) é diferente do resumo da fatura "
                             f"({_reais(fatura.total_lancamentos)}). Confira os itens com a fatura.")
    return fatura


def dividir_por_cartao(fatura):
    """Fatura com vários cartões (titular + adicionais) vira uma fatura por cartão, para o filtro de cartão
    do Painel. Cada parte fica com o boleto = soma dos seus itens; a diferença (saldo anterior, juros...)
    fica no primeiro cartão, para a soma das partes continuar igual ao boleto."""
    cartoes = fatura.cartoes
    if len(cartoes) <= 1:
        return [fatura]
    partes = []
    for n, c in enumerate(cartoes):
        itens = [i for i in fatura.itens if (i.cartao or fatura.cartao) == c]
        soma = round(sum(i.valor for i in itens), 2)
        partes.append(Fatura(fatura.banco, c, fatura.vencimento, fatura.emissao, soma, soma, itens,
                             generica=fatura.generica))
    partes[0].total_fatura = round(fatura.total_fatura - sum(p.total_fatura for p in partes[1:]), 2)
    return partes


_MESES_NOME = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]


def vencimento_do_nome(nome, ultima_compra):
    """Data de vencimento que muitos bancos põem no nome do arquivo (Nubank_2026-12-01.csv,
    fatura-12-2026.csv, fatura dezembro 2026.csv). Só vale se combinar com as compras. None se não der."""
    n = unicodedata.normalize("NFKD", nome.lower()).encode("ascii", "ignore").decode()
    dia = None
    if m := re.search(r"(?<!\d)(20\d\d)[-_. ]?(0[1-9]|1[0-2])[-_. ]?(0[1-9]|[12]\d|3[01])(?!\d)", n):
        ano, mes, dia = int(m[1]), int(m[2]), int(m[3])
    elif m := re.search(r"(?<!\d)(0[1-9]|[12]\d|3[01])[-_. ](0[1-9]|1[0-2])[-_. ](20\d\d)(?!\d)", n):
        dia, mes, ano = int(m[1]), int(m[2]), int(m[3])
    elif m := re.search(r"(?<!\d)(20\d\d)[-_. ](0[1-9]|1[0-2])(?!\d)", n):
        ano, mes = int(m[1]), int(m[2])
    elif m := re.search(r"(?<!\d)(0[1-9]|1[0-2])[-_. ](20\d\d)(?!\d)", n):
        mes, ano = int(m[1]), int(m[2])
    elif m := re.search(r"(?<![a-z])(" + "|".join(_MESES_NOME) + r")[a-z]*[-_. ]*(?:de[-_. ]+)?(20\d\d)", n):
        mes, ano = _MESES_NOME.index(m[1]) + 1, int(m[2])
    else:
        return None
    # sem o dia no nome: o mesmo dia do palpite (uma semana depois da última compra)
    dia = dia or (ultima_compra + timedelta(days=7)).day
    for d in range(dia, 27, -1) if dia > 28 else [dia]:
        try:
            venc = date(ano, mes, d)
            break
        except ValueError:
            continue
    else:
        return None
    return venc if -5 <= (venc - ultima_compra).days <= 50 else None


def ler_fatura(conteudo: bytes, nome=""):
    from importador import ESTRAGADO, arquivo_estragado
    try:
        return _ler_fatura(conteudo, nome)
    except (ValueError, EhExtrato):
        raise
    except Exception as e:
        if arquivo_estragado(e):
            raise ValueError(ESTRAGADO) from e
        raise


def _ler_fatura(conteudo: bytes, nome=""):
    """Usa o leitor do Itaú quando é fatura do Itaú; senão, o genérico. CSV: Nubank, Inter, C6 e XP."""
    import pdfplumber

    if nome.lower().endswith(".pdf") and not conteudo.lstrip()[:5].startswith(b"%PDF"):
        from importador import ESTRAGADO
        raise ValueError(ESTRAGADO)

    if nome.lower().endswith((".csv", ".txt")) or not conteudo.lstrip()[:5].startswith(b"%PDF"):
        try:
            return ler_fatura_csv(conteudo, nome=nome)
        except ValueError as erro:
            from importador import ler_extrato
            try:  # não é fatura que eu conheça: se abre como extrato, avisa
                extrato = ler_extrato(nome or "arquivo.csv", conteudo)
            except Exception:
                raise erro
            if extrato.transacoes:
                raise EhExtrato() from erro
            raise

    with pdfplumber.open(io.BytesIO(conteudo)) as pdf:
        texto = "\n".join(p.extract_text() or "" for p in pdf.pages)
    if e_fatura(texto):
        return ler_fatura_itau(conteudo)
    if e_fatura_nubank(texto):
        return ler_fatura_nubank_texto(texto)
    if parece_extrato(texto):
        raise EhExtrato()
    return ler_fatura_generica(conteudo)


# ---------------- Faturas em CSV (Nubank, Inter, C6, XP) ----------------
# Formatos tirados de projetos abertos que leem esses arquivos; testados só com arquivos inventados.
# Em todos, a compra vem POSITIVA e o pagamento/estorno negativo (igual ao ItemFatura).
CABECALHOS_FATURA_CSV = {
    "Nubank": (",", ["date", "title", "amount"]),
    "Inter": (";", ["Data", "Lançamento", "Categoria", "Tipo", "Valor"]),
    "C6 Bank": (";", ["Data de Compra", "Final do Cartão", "Descrição", "Parcela", "Valor (em R$)"]),
    "XP": (";", ["Data", "Estabelecimento", "Portador", "Valor", "Parcela"]),
}
RE_PAGAMENTO = re.compile(r"PAGAMENTO|PAGTO|INCLUSAO DE PAGAMENTO", re.I)


def banco_fatura_csv(texto):
    """Qual dos formatos conhecidos de fatura em CSV é este texto (ou None)."""
    from importador import _achar_cabecalho, _linhas_csv
    for banco, (sep, nomes) in CABECALHOS_FATURA_CSV.items():
        i, col = _achar_cabecalho(_linhas_csv(texto[:20000], sep), nomes)
        if i is not None and not (banco == "Inter" and "SALDO" in col):  # não confundir com o extrato
            return banco
    return None


def _parcela_csv(txt):
    """'6/12', '1 de 2', 'Única' -> '06/12' ou ''."""
    m = re.search(r"(\d{1,2})\s*(?:/|de)\s*(\d{1,2})", txt or "", re.I)
    if not m or m.group(2) in ("1", "01"):
        return ""
    return f"{int(m.group(1)):02d}/{int(m.group(2)):02d}"


def ler_fatura_csv(conteudo: bytes, hoje=None, nome=""):
    """Fatura de cartão em CSV. O vencimento vem do nome do arquivo quando dá; senão a tela pede para a pessoa conferir."""
    from importador import VALOR_MAXIMO, _achar_cabecalho, _ignorada, data_possivel, _ilegivel, _linhas_csv, data_flex, decodificar, normalizar_texto, valor_flex
    texto = decodificar(conteudo)
    banco = banco_fatura_csv(texto)
    if not banco:
        raise ValueError("Não reconheci esta fatura em CSV (leio as do Nubank, Inter, C6 e XP).")
    sep, nomes = CABECALHOS_FATURA_CSV[banco]
    linhas = _linhas_csv(texto, sep)
    i, col = _achar_cabecalho(linhas, nomes)
    c = lambda nome: col[normalizar_texto(nome)]  # noqa: E731
    itens, finais, fora = [], [], []
    for l in linhas[i + 1:]:
        if len(l) <= max(col.values()):
            if any(re.search(r"\d", x) for x in l):
                fora.append(_ignorada(*l))
            continue
        cartao, parcela = "", ""
        if banco == "Nubank":
            d, desc, v = data_flex(l[c("date")]), l[c("title")], valor_flex(l[c("amount")])
        elif banco == "Inter":
            d, desc, v = data_flex(l[c("Data")]), l[c("Lançamento")], valor_flex(l[c("Valor")])
            parcela = _parcela_csv(l[c("Tipo")])
        elif banco == "C6 Bank":
            d, desc, v = data_flex(l[c("Data de Compra")]), l[c("Descrição")], valor_flex(l[c("Valor (em R$)")])
            cartao, parcela = re.sub(r"\D", "", l[c("Final do Cartão")])[-4:], _parcela_csv(l[c("Parcela")])
        else:  # XP
            d, desc, v = data_flex(l[c("Data")]), l[c("Estabelecimento")], valor_flex(l[c("Valor")])
            parcela = _parcela_csv(l[c("Parcela")])
        desc = re.sub(r"\s+", " ", desc or "").strip()
        dt_col, v_col = {"Nubank": ("date", "amount"), "Inter": ("Data", "Valor"),
                         "C6 Bank": ("Data de Compra", "Valor (em R$)")}.get(banco, ("Data", "Valor"))
        if _ilegivel(l[c(dt_col)], d, [l[c(v_col)]]):
            fora.append(_ignorada(*l))
        if not d or not v or not desc:
            continue
        if v < 0 and RE_PAGAMENTO.search(normalizar_texto(desc)):
            continue  # pagamento da fatura anterior: não é gasto
        if not data_possivel(d) or abs(v) >= VALOR_MAXIMO:
            fora.append(_ignorada(f"{d:%d/%m/%Y}", desc, f"{v:.2f}"))
            continue
        itens.append(ItemFatura(d, desc, round(v, 2), parcela, cartao=cartao))
        if cartao and cartao not in finais:
            finais.append(cartao)
    if not itens:
        raise ValueError("A fatura em CSV não tem nenhuma compra.")
    ultima = max(i.data for i in itens)
    emissao = ultima
    do_nome = vencimento_do_nome(nome, ultima)
    vencimento = do_nome or emissao + timedelta(days=7)
    if do_nome:
        emissao = min(ultima, do_nome - timedelta(days=1))
    soma = round(sum(i.valor for i in itens), 2)
    f = Fatura(banco, finais[0] if finais else "", vencimento, emissao, soma, soma, itens, generica=True,
               avisos=[f"Vencimento {vencimento:%d/%m/%Y}, tirado do nome do arquivo: confira antes de importar."
                       if do_nome else "O arquivo CSV não traz o vencimento: confira a data de vencimento antes "
                       "de importar (sem o pagamento no extrato, a fatura entra no mês do vencimento)."])
    if fora:
        n = len(fora)
        f.avisos.insert(0, f"{n} {'linha ficou' if n == 1 else 'linhas ficaram'} de fora porque não deu para ler a "
                           f"data ou o valor: {'; '.join(fora[:5])}")
    for it in itens:  # só o primeiro cartão fica vazio (é o da fatura)
        if it.cartao == f.cartao:
            it.cartao = ""
    return f
