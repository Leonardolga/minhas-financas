"""Reconhecer a mesma empresa escrita de jeitos diferentes (o banco corta, abrevia ou gruda o nome).

Trabalha sobre a "chave" do nome (insights.chave_nome: sem números, tipo da transação etc.):
- certo: só muda espaço, sufixo (LTDA, SA) ou o banco cortou o nome no meio de uma palavra → junta sozinho;
- dúvida: parecido, mas pode ser outra empresa → pergunta à pessoa;
e guarda o que a pessoa respondeu."""
from difflib import SequenceMatcher
from functools import lru_cache

# palavras de ramo: começar igual por elas não quer dizer que é a mesma empresa
GENERICOS = {"SUPERMERCADO", "SUPERMERCADOS", "MERCADO", "MERCADINHO", "DROGARIA", "DROGARIAS", "FARMACIA",
             "RESTAURANTE", "LANCHONETE", "PADARIA", "PANIFICADORA", "POSTO", "AUTOPOSTO", "LOJA", "LOJAS",
             "COMERCIAL", "COMERCIO", "CLINICA", "INSTITUTO", "CONSULTORIO", "ASSOCIACAO", "SERVICOS", "CONDOMINIO",
             "PAGAMENTO", "PAGAMENTOS", "BANCO", "IGREJA", "ESCOLA", "ACADEMIA", "FLORICULTURA", "OTICA", "LIVRARIA", "ACOUGUE", "CANTINA", "PIZZARIA",
             "HAMBURGUERIA", "SORVETERIA", "BARBEARIA", "OFICINA", "ESTACIONAMENTO", "DISTRIBUIDORA", "COLEGIO", "HOTEL", "BAR", "CASA", "CENTRO"}
SUFIXOS = {"LTDA", "SA", "ME", "EIRELI", "EPP", "MEI", "CIA", "COM"}
CORTE_MINIMO = 9  # letras para aceitar um nome cortado sem perguntar


@lru_cache(maxsize=50000)
def _partes(chave):
    pessoa = chave.startswith("PESSOA ")
    palavras = (chave[7:] if pessoa else chave).split()
    palavras = tuple("BR" if p == "BRASIL" else p for p in palavras if p not in SUFIXOS)
    return pessoa, palavras, "".join(palavras)


def parecidos(a, b):
    """"certo", "duvida" ou None."""
    pa, ta, ca = _partes(a)
    pb, tb, cb = _partes(b)
    if pa != pb or len(ca) < 4 or len(cb) < 4:
        return None
    if ca == cb:
        return "certo"
    (curto, tc), (longo, tl) = sorted([(ca, ta), (cb, tb)], key=lambda x: len(x[0]))
    so_ramo = all(p in GENERICOS for p in tc)
    if longo.startswith(curto):
        fim, fins = 0, set()
        for p in tl:
            fim += len(p)
            fins.add(fim)
        if len(curto) >= CORTE_MINIMO and len(curto) not in fins and not so_ramo:
            return "certo"  # cortado no meio de uma palavra
        return "duvida" if len(curto) >= 7 and not so_ramo else None
    if tc[0] in GENERICOS or tl[0] in GENERICOS:
        return None
    if ta[0] == tb[0] and len(ta[0]) >= 6 and not pa:
        return "duvida"
    if ca[:4] == cb[:4] and SequenceMatcher(None, ca, cb).ratio() >= (0.92 if pa else 0.84):
        return "duvida"
    return None


def agrupar(contagens, juntos=(), diferentes=(), sozinhos=()):
    """contagens: {chave: quantas vezes aparece}. juntos/diferentes: pares confirmados pela pessoa;
    sozinhos: chaves que ela separou do grupo (não se juntam sozinhas).
    Devolve (mapa {chave: chave principal do grupo}, [pares em dúvida])."""
    contagens = dict(contagens)
    nao = {frozenset(p) for p in diferentes}
    sozinhos = set(sozinhos)
    pai = {c: c for c in contagens}
    membros = {c: {c} for c in contagens}

    def raiz(c):
        while pai[c] != c:
            pai[c] = pai[pai[c]]
            c = pai[c]
        return c

    def unir(a, b):
        ra, rb = raiz(a), raiz(b)
        if ra == rb or any(frozenset((x, y)) in nao for x in membros[ra] for y in membros[rb]):
            return
        pai[rb] = ra
        membros[ra] |= membros.pop(rb)

    for a, b in juntos:
        if a in pai and b in pai:
            unir(a, b)
    baldes = {}  # só compara nomes que começam igual
    for c in sorted(contagens):
        baldes.setdefault((_partes(c)[0], _partes(c)[2][:4]), []).append(c)
    duvidas = []
    for balde in baldes.values():
        for i, a in enumerate(balde):
            for b in balde[i + 1:]:
                tipo = parecidos(a, b)
                if not tipo or a in sozinhos or b in sozinhos or frozenset((a, b)) in nao:
                    continue
                if tipo == "certo":
                    unir(a, b)
                else:
                    duvidas.append((a, b))
    mapa, vistas, restam = {}, set(), []
    for r, grupo in membros.items():
        principal = max(grupo, key=lambda c: (contagens[c], len(c), c))
        for c in grupo:
            mapa[c] = principal
    for a, b in duvidas:  # uma pergunta por par de grupos
        par = frozenset((mapa[a], mapa[b]))
        if len(par) == 2 and par not in vistas and par not in nao:
            vistas.add(par)
            restam.append((a, b))
    return mapa, restam
