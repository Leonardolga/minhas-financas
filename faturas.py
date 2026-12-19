"""Leitura de faturas de cartão de crédito (PDF do Itaú, uma por mês)."""
import io
import re
from dataclasses import dataclass, field
from datetime import date, datetime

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


@dataclass
class Fatura:
    banco: str
    cartao: str  # final do cartão, ex.: "1234"
    vencimento: date
    emissao: date
    total_fatura: float  # valor do boleto
    total_lancamentos: float  # soma do que foi gasto no período
    itens: list = field(default_factory=list)

    @property
    def soma_itens(self):
        return round(sum(i.valor for i in self.itens), 2)

    @property
    def confere(self):
        return abs(self.soma_itens - self.total_lancamentos) < 0.01


def e_fatura(texto):
    t = texto.replace(" ", "")
    return "Totaldestafatura" in t and "Lançamentos:compras" in t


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
    for linha in colunas.splitlines():
        linha = linha.strip()
        sem_espaco = linha.replace(" ", "")
        if sem_espaco.startswith("Lançamentos:compras"):
            secao = "nacional"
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
                or sem_espaco.startswith("Lançamentosnocartão") or sem_espaco.startswith("Totaldoslançamentos")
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
        fatura.itens.append(ItemFatura(_data_compra(ddmm, emissao), desc, v, parcela, secao == "internacional"))
    return fatura
