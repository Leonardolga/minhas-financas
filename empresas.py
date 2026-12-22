"""Base de empresas: do nome (ou CNPJ) que aparece no extrato para a categoria do gasto.

Os dados são os públicos de CNPJ da Receita Federal, resumidos em empresas.bin por scripts/montar_empresas.py.
A consulta é toda no próprio computador: nada do extrato sai daqui.

Os extratos cortam os nomes ("CHURRASCARI", "KOPENHAG") e grudam as palavras ("AUTOPOSTOEXEMPLO"), então a
comparação é feita sem espaços e pelo começo do nome. O resultado é "claro" quando várias empresas com aquele nome
são do mesmo setor; com poucas, vira só palpite para a pessoa confirmar.

Formato de empresas.bin (o app do celular lê o mesmo arquivo, em app-android/lib/empresas.dart):
    "MFEMP1\\n\\0" · tamanho do cabeçalho (uint32 LE) · cabeçalho (JSON em zlib) · blocos (zlib)
    cabeçalho: mes, categorias, pessoas {primeiros, sobrenomes}, nomes e raizes = [primeira chave, itens, início, tamanho]
    bloco de nomes (n itens em ordem): n bytes de letras iguais às do nome anterior · n bytes categoria | quantas<<4
        (quantas empresas, até 5) · n bytes de letras mínimas (0 = começo de nome que vale sozinho) · restos com \\n
    bloco de raízes de CNPJ: n bytes de categoria · n varints com a diferença para a raiz anterior
"""
import json
import re
import struct
import unicodedata
import zlib
from bisect import bisect_right
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

ARQUIVO = Path(__file__).parent / "empresas.bin"
LETRAS = 20
BASTANTE = 5  # empresas com o mesmo nome e setor para confiar sem perguntar
NOME_LONGO = 15  # nome inteiro com tantas letras dificilmente é de outra empresa

_FORMAS = re.compile(
    r"^(COMPRA (NO |COM |CARTAO )?(DE )?DEBITO|COMPRA NO DEBITO|PAGAMENTO DE BOLETO( PAG BOLETO)?|PAGAMENTO DE PIX QR( CODE)?|"
    r"PAGAMENTO DE BOLETO EFETUADO|PIX ENVIADO|TRANSFERENCIA ENVIADA( PELO PIX)?|DEBITO AUTOMATICO( DA)?|"
    r"COMPRA CARTAO|SAIDA PAGAMENTOCONTA)\b[ :-]*")
# maquininhas e intermediários que vêm na frente do nome da loja
_INTERMEDIARIO = re.compile(r"^(ELCSS[ -]+|MP +(?=\w{3})|[A-Z0-9.]{2,10} ?\* ?)")
_SUFIXO = re.compile(r"( (LTDA|ME|EPP|EIRELI|S A|SA|MEI|CIA|LIMITADA|UNIPESSOAL))+$")
_CNPJ = re.compile(r"(?<!\d)(\d{2}\.?\d{3}\.?\d{3})/?\d{4}-?\d{2}(?!\d)")
_MEI = re.compile(r"^(\d{2}\.?\d{3}\.?\d{3}) ?[A-Z]{3}")  # "12.345.678 FULANO": nome de MEI começa com a raiz


@dataclass(frozen=True)
class Empresa:
    categoria: str
    claro: bool  # False: só palpite
    motivo: str


def _sem_acento(txt):
    return unicodedata.normalize("NFKD", txt).encode("ascii", "ignore").decode().upper()


def nucleo(nome):
    """Só letras e números, sem acento e sem LTDA/ME/S.A. no final."""
    return _SUFIXO.sub("", re.sub(r"[^A-Z0-9]+", " ", _sem_acento(nome)).strip())


def loja(descricao):
    """O nome da empresa dentro da descrição do extrato (sem "COMPRA DÉBITO", maquininha, data e cidade)."""
    d = re.sub(r"\s+", " ", _sem_acento(descricao)).strip()
    d = _FORMAS.sub("", d)
    if " - " in d:  # Nubank: "NOME - CNPJ - BANCO"
        d = d.split(" - ")[0]
    d = re.sub(r"\bCODE\b", " ", d)  # sobra de "PIX QR CODE"
    d = _INTERMEDIARIO.sub("", d.strip())
    d = re.sub(r"\s*-\s?CT?\b.*$", "", d)  # faturas do Itaú: "LOJA -CT CIDADE"
    d = re.sub(r"[ -]*(0[1-9]|[12]\d|3[01])/?(0[1-9]|1[0-2])$", "", d)  # data colada no fim
    return nucleo(d)


class Base:
    def __init__(self, arquivo=ARQUIVO):
        self._dados = Path(arquivo).read_bytes()
        if self._dados[:8] != b"MFEMP1\n\0":
            raise ValueError("arquivo de empresas inválido")
        n = struct.unpack_from("<I", self._dados, 8)[0]
        c = json.loads(zlib.decompress(self._dados[12:12 + n]))
        self._corpo = 12 + n
        self.mes, self.categorias = c["mes"], c["categorias"]
        self._nomes, self._raizes = c["nomes"], c["raizes"]
        self._ini_nomes = [b[0].encode() for b in self._nomes]
        self._ini_raizes = [b[0] for b in self._raizes]
        self._primeiros = set(c["pessoas"]["primeiros"])
        self._gente = self._primeiros | set(c["pessoas"]["sobrenomes"])
        self._bloco_nomes = lru_cache(32)(self._ler_nomes)
        self._bloco_raizes = lru_cache(8)(self._ler_raizes)
        self.consultar = lru_cache(4096)(self._consultar)

    def _bloco(self, b):
        ini = self._corpo + b[2]
        return zlib.decompress(self._dados[ini:ini + b[3]])

    def _ler_nomes(self, i):
        b = self._nomes[i]
        d, n = self._bloco(b), b[1]
        chaves, ant = [], b""
        for iguais, resto in zip(d[:n], d[3 * n:].split(b"\n")):
            ant = ant[:iguais] + resto
            chaves.append(ant)
        return chaves, d[n:2 * n], d[2 * n:3 * n]

    def _ler_raizes(self, i):
        b = self._raizes[i]
        d, n = self._bloco(b), b[1]
        r, valor, soma, desloca = {}, b[0], 0, 0
        for x in d[n:]:
            soma |= (x & 127) << desloca
            desloca += 7
            if x < 128:
                valor += soma
                r[valor] = d[len(r)]
                soma = desloca = 0
        return r

    def _a_partir(self, chave):
        """Itens (nome, categoria, quantas, letras mínimas) em ordem, começando em `chave`."""
        i = max(bisect_right(self._ini_nomes, chave) - 1, 0)
        while i < len(self._nomes):
            chaves, cq, minimo = self._bloco_nomes(i)
            for j in range(bisect_right(chaves, chave) - (chave in chaves), len(chaves)):
                yield chaves[j], cq[j] & 15, cq[j] >> 4, minimo[j]
            i += 1

    def por_cnpj(self, raiz):
        """Categoria pela raiz (8 números) do CNPJ, só de empresários individuais/MEI."""
        i = bisect_right(self._ini_raizes, raiz) - 1
        c = self._bloco_raizes(i).get(raiz) if i >= 0 else None
        return None if c is None else self.categorias[c]

    def parece_pessoa(self, nome):
        """'JOANA DA SILVA' sim, 'JOANA MODAS' não. A última palavra pode estar cortada."""
        p = nome.split()
        return (len(p) >= 2 and p[0] in self._primeiros
                and all(x in self._gente or len(x) <= 2 for x in p[1:-1])
                and (p[-1] in self._gente or len(p[-1]) <= 2 or any(g.startswith(p[-1]) for g in self._gente)))

    def _consultar(self, descricao):
        """Empresa(categoria, claro, motivo) ou None."""
        texto = _sem_acento(descricao)
        m = _CNPJ.search(texto) or _MEI.match(_INTERMEDIARIO.sub("", _FORMAS.sub("", re.sub(r"\s+", " ", texto))))
        if m:
            cat = self.por_cnpj(int(m[1].replace(".", "")))
            if cat:
                return Empresa(cat, True, "o CNPJ é de empresa deste setor")
        nome = loja(descricao)
        inteiro = nome.replace(" ", "")
        if len(inteiro) < 5 or inteiro.isdigit() or self.parece_pessoa(nome):
            return None
        chave = inteiro[:LETRAS].encode()
        quantas = cat = 0
        for k, c, q, minimo in self._a_partir(chave):
            if k == chave:
                return self._resposta(c, minimo == 0 or q >= BASTANTE or len(inteiro) >= NOME_LONGO)
            # nome cortado no extrato: serve se, com estas letras, todas as empresas já são do mesmo setor
            if not k.startswith(chave) or not 0 < minimo <= len(chave):
                break
            cat, quantas = c, quantas + q
            if quantas >= BASTANTE:
                break
        if quantas:
            return self._resposta(cat, quantas >= BASTANTE)
        for n in range(min(LETRAS, len(chave)) - 1, 5, -1):  # começo de nome que diz o setor ("DROGARIA...")
            k, c, q, minimo = next(self._a_partir(chave[:n]), (b"", 0, 0, 1))
            if k == chave[:n] and minimo == 0:
                return self._resposta(c, True)
        palavras = nome.split()
        for n in range(len(palavras) - 1, 0, -1):  # "COBASI CAMPINAS": tira a cidade/filial do fim
            curto = "".join(palavras[:n]).encode()
            if 6 <= len(curto) <= LETRAS:
                k, c, q, _ = next(self._a_partir(curto), (b"", 0, 0, 1))
                if k == curto and q >= BASTANTE:
                    return self._resposta(c, False)
        return None

    def _resposta(self, c, claro):
        return Empresa(self.categorias[c], claro, "na Receita Federal, empresas com este nome são deste setor" if claro
                       else "há empresa com nome parecido neste setor, na Receita Federal")


@lru_cache(1)
def _base():
    try:
        return Base()
    except (OSError, ValueError, KeyError, zlib.error):
        return None  # sem o arquivo, o app segue só com as regras


def consultar(descricao):
    b = _base()
    return b.consultar(descricao) if b else None
