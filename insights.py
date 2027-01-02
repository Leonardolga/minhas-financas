"""Cálculos da página Insights (funções puras, testáveis sem Streamlit)."""
from bisect import bisect_left, bisect_right
import re
import threading
from datetime import date
from functools import lru_cache

import pandas as pd

from analise import conta_em, posicoes_cobertas

from importador import normalizar

CARTAO = "Cartão de crédito"
CATEGORIAS_POUPANCA = ("Poupança", "Provável poupança")
NAO_E_GASTO_FIXO = CATEGORIAS_POUPANCA + (CARTAO,)


def _meses_antes(ano, mes, n):
    """Os n meses anteriores a (ano, mes), do mais recente ao mais antigo."""
    out = []
    for _ in range(n):
        ano, mes = (ano - 1, 12) if mes == 1 else (ano, mes - 1)
        out.append((ano, mes))
    return out


def somar_meses(ano, mes, n):
    total = ano * 12 + (mes - 1) + n
    return total // 12, total % 12 + 1


def gastos_detalhados(lancamentos, faturas, itens_fatura):
    """Saídas mês a mês, trocando o pagamento do cartão pelas compras de dentro da fatura.

    O pagamento ("Cartão de crédito") de uma fatura importada sai do extrato e os itens dela entram no
    mês do vencimento. Assim nada conta em dobro."""
    linhas = []
    fora = posicoes_cobertas(lancamentos, faturas)
    for n, l in enumerate(lancamentos):
        if l["tipo"] != "saida" or l.get("interna") or n in fora:
            continue
        d = l["data"] if isinstance(l["data"], date) else date.fromisoformat(str(l["data"]))
        linhas.append({"ano": d.year, "mes": d.month, "categoria": l["categoria"],
                       "descricao": l["descricao"], "valor": float(l["valor"]), "parcela": "",
                       "origem": "extrato", "pessoa": l.get("pessoa") or "", "data": d, "marca": l.get("fixa")})
    for i in itens_fatura:
        venc = conta_em(i)
        linhas.append({"ano": int(venc[:4]), "mes": int(venc[5:7]), "categoria": i["categoria"],
                       "descricao": i["descricao"], "valor": float(i["valor"]), "parcela": i["parcela"] or "",
                       "origem": "cartão", "pessoa": "", "data": _data(i.get("data")) or date(int(venc[:4]), int(venc[5:7]), 1), "marca": None})
    df = pd.DataFrame(linhas, columns=["ano", "mes", "categoria", "descricao", "valor", "parcela", "origem",
                                       "pessoa", "data", "marca"])
    # texto como objeto comum: filtrar texto "arrow" do pandas custa várias vezes mais com anos de extratos
    return df.astype({c: object for c in ("categoria", "descricao", "parcela", "origem", "pessoa")})


def _data(v):
    if isinstance(v, date):
        return v
    try:
        return date.fromisoformat(str(v)[:10]) if v else None
    except ValueError:
        return None


def fora_do_normal(gastos, ano, mes, meses_base=3, limite_pct=30, minimo_reais=50):
    """Categorias que, no mês, ficaram bem acima da média dos meses anteriores que têm dados."""
    if gastos.empty:
        return []
    por_mes = gastos.groupby(["ano", "mes", "categoria"])["valor"].sum()
    meses_dados = set(zip(gastos["ano"], gastos["mes"]))
    base = [m for m in _meses_antes(ano, mes, 12) if m in meses_dados][:meses_base]
    if not base or (ano, mes) not in meses_dados:
        return []
    atual = gastos[(gastos["ano"] == ano) & (gastos["mes"] == mes)].groupby("categoria")["valor"].sum()
    alertas = []
    for cat in set(atual.index) | {c for (a, m, c) in por_mes.index if (a, m) in base}:
        if cat in CATEGORIAS_POUPANCA:
            continue
        valor = float(atual.get(cat, 0.0))
        media = sum(float(por_mes.get((a, m, cat), 0.0)) for a, m in base) / len(base)
        if valor - media >= minimo_reais and (media == 0 or (valor - media) / media * 100 >= limite_pct):
            alertas.append({"categoria": cat, "atual": valor, "media": media,
                            "pct": None if media == 0 else (valor - media) / media * 100,
                            "meses_base": len(base)})
    return sorted(alertas, key=lambda a: a["atual"] - a["media"], reverse=True)


_APELIDOS = threading.local()  # {chave do nome: chave principal do grupo}, do perfil aberto


def definir_apelidos(mapa):
    _APELIDOS.mapa = dict(mapa or {})


def _chave_recorrente(descricao, pessoa=""):
    """chave_nome já juntando os nomes parecidos da mesma empresa (nomes.py)."""
    chave = chave_nome(descricao, pessoa)
    return getattr(_APELIDOS, "mapa", {}).get(chave, chave)


@lru_cache(maxsize=50000)
def chave_nome(descricao, pessoa=""):
    """Nome "limpo" para reconhecer a mesma cobrança em meses diferentes.
    Em PIX e transferências vale a pessoa; sem nome conhecido, não dá para saber se é a mesma."""
    from importador import DESCONHECIDO, FORMAS, POUPANCA, PROVAVEL_POUPANCA
    if pessoa:
        return "" if pessoa in (DESCONHECIDO, POUPANCA, PROVAVEL_POUPANCA) else "PESSOA " + normalizar(pessoa)
    n = normalizar(descricao)
    for prefixo, _, tem_pessoa in FORMAS:
        if n.startswith(prefixo):
            if tem_pessoa:
                return ""  # PIX/transferência sem pessoa identificada
            # "Pagamento de fatura" sem mais nada (Nubank): o nome é esse mesmo, senão a conta some da previsão
            if prefixo != "PAGAMENTO DE FATURA" or re.search("[A-Z]{2}", n[len(prefixo):]):
                n = n[len(prefixo):]
            break
    n = re.sub(r"[^A-Z ]", " ", n)
    palavras = [p for p in n.split() if len(p) > 1]
    return " ".join(palavras[:3])


NOMES_CONHECIDOS = [("AMAZONPRIME", "Amazon Prime"), ("AMAZON PRIME", "Amazon Prime"), ("DISCORD", "Discord Nitro"),
                    ("NETFLIX", "Netflix"), ("SPOTIFY", "Spotify"), ("IFD", "iFood"), ("IFOOD", "iFood"),
                    ("STEAM", "Steam"), ("PLAYSTATI", "PlayStation"), ("SONYPLAYSTAT", "PlayStation"),
                    ("AETHON", "Aethon Webcomics"), ("BATTLENET", "Battle.net")]


@lru_cache(maxsize=50000)
def nome_exibicao(descricao):
    """Descrição mais legível: sem o tipo da transação, códigos e números soltos."""
    from importador import FORMAS, normalizar_texto
    norm = normalizar(descricao).replace(" ", "")
    for chave, nome in NOMES_CONHECIDOS:
        if chave.replace(" ", "") in norm:
            return nome
    texto = descricao
    norm = normalizar_texto(descricao)
    for prefixo, _, _ in FORMAS:
        if norm.startswith(prefixo):
            texto = " ".join(descricao.split()[len(prefixo.split()):])
            break
    texto = re.sub(r"\bELCSS\b|\b\d+(/\d+)?\b|\*", " ", texto)
    texto = re.sub(r"\s+", " ", texto).strip(" -/")
    return texto.title() if texto.isupper() else (texto or descricao)


FOLGA_VALOR, FOLGA_DIA = 0.3, 6  # "parecido": até 30% no valor e 6 dias no dia do mês


def _marca(v):
    return None if v is None or v != v or v == 2 else bool(v)  # 2 = exceção: sem opinião


def separar_rotina(itens):
    """Na mesma loja ou pessoa, separa a compra de todo mês dos pedidos extras.
    itens: [(chave, data, valor, marca)], marca = escolha da pessoa (1 fixa, 0 dia a dia, None automático).
    Devolve, na mesma ordem: True (é a conta do mês), False (é extra) ou None (sem opinião: vale a regra de sempre).
    Automático: só quando há mais de uma compra num mês e uma delas, de valor e dia parecidos, se repete
    em pelo menos 3 meses. O que a pessoa marcou vale para ela e para as de valor parecido."""
    saida = [None] * len(itens)
    grupos = {}
    for n, (chave, data, _, _) in enumerate(itens):
        if chave and data:
            grupos.setdefault(chave, []).append(n)
    for ns in grupos.values():
        meses = {}
        for n in ns:
            d = itens[n][1]
            meses.setdefault((d.year, d.month), []).append(n)
        if len(ns) > len(meses):
            melhor, picks = _conta_do_mes(itens, list(meses.values()))
            # se o resto também se repete todo mês, são várias compras de rotina: fica a regra de sempre
            resto = [[n for n in do_mes if n not in picks] for do_mes in meses.values()]
            if melhor and not _conta_do_mes(itens, resto)[0]:
                _, va, dia = melhor
                for do_mes in meses.values():
                    perto = [n for n in do_mes if abs(itens[n][2] - va) <= va * FOLGA_VALOR
                             and abs(itens[n][1].day - dia) <= FOLGA_DIA]
                    escolhido = min(perto, key=lambda n: abs(itens[n][2] - va)) if perto else None
                    for n in do_mes:
                        saida[n] = n == escolhido
        marcados = [(itens[n][2], _marca(itens[n][3])) for n in ns if _marca(itens[n][3]) is not None]
        if marcados:
            for n in ns:
                marca = _marca(itens[n][3])
                if marca is None:
                    valor = itens[n][2]
                    v, m = min(marcados, key=lambda x: abs(x[0] - valor))
                    if abs(valor - v) <= v * FOLGA_VALOR:
                        marca = m
                if marca is not None:
                    saida[n] = marca
    return saida


def _conta_do_mes(itens, meses):
    """A compra que se repete (um valor e um dia parecidos em pelo menos 3 meses). meses: índices por mês.
    Devolve ((quantos meses, valor, dia), índices achados) ou (None, set())."""
    melhor, picks = None, set()
    if len(meses) < 3:
        return melhor, picks
    # cada mês ordenado por valor: só olha os de valor parecido, em vez do mês inteiro a cada compra
    ordenados = [sorted((itens[n][2], n) for n in do_mes) for do_mes in meses]
    valores = [[v for v, _ in do_mes] for do_mes in ordenados]
    for a in (n for do_mes in meses for n in do_mes):
        _, da, va, _ = itens[a]
        if va < 50:
            continue
        achou, confusos = [], 0
        folga = va * FOLGA_VALOR
        for do_mes, vs in zip(ordenados, valores):
            faixa = do_mes[bisect_left(vs, va - folga - 0.01):bisect_right(vs, va + folga + 0.01)]
            iguais = [n for v, n in faixa if abs(v - va) <= folga]
            if len(iguais) > 1:
                confusos += 1  # várias compras parecidas no mês: é compra frequente, não conta do mês
            elif iguais and abs(itens[iguais[0]][1].day - da.day) <= FOLGA_DIA:
                achou.append(iguais[0])
        if len(achou) >= 3 and confusos < len(achou) and (melhor is None or (len(achou), va) > melhor[:2]):
            dias = sorted(itens[n][1].day for n in achou)
            melhor, picks = (len(achou), va, dias[len(dias) // 2]), set(achou)
    return melhor, picks


def _rotina(gastos):
    """separar_rotina para a tabela de gastos (parcelas ficam de fora)."""
    marcas = gastos["marca"] if "marca" in gastos.columns else [None] * len(gastos)
    return _separar_guardado(tuple((None if parc else _chave_recorrente(desc, pessoa), data, float(valor), _marca(marca))
                           for desc, pessoa, data, valor, marca, parc in zip(
                               gastos["descricao"], gastos["pessoa"], gastos["data"], gastos["valor"], marcas,
                               gastos["parcela"])))


@lru_cache(maxsize=16)
def _separar_guardado(itens):
    """A mesma tabela é separada várias vezes por tela: guarda o resultado."""
    return separar_rotina(itens)


def _nos_meses(gastos, meses):
    """Marca as linhas que caem em um dos (ano, mes) dados (rápido mesmo com milhares de linhas)."""
    return (gastos["ano"] * 12 + gastos["mes"]).isin([a * 12 + m for a, m in meses])


def gastos_fixos(gastos, ano, mes, janela=6, minimo_meses=3, variacao_max=0.15, valor_minimo=5):
    """Cobranças que se repetem (mesmo nome, valor parecido) em pelo menos `minimo_meses`
    dos últimos `janela` meses até (ano, mes). Parcelas não entram (já aparecem em Parcelas)."""
    if gastos.empty:
        return []
    meses = [(ano, mes)] + _meses_antes(ano, mes, janela - 1)
    g = gastos[_nos_meses(gastos, meses)]
    g = g[(g["parcela"] == "") & (g["valor"] >= valor_minimo) & ~g["categoria"].isin(NAO_E_GASTO_FIXO)]
    if g.empty:
        return []
    g = g[[r is not False for r in _rotina(g)]]  # pedido extra na mesma loja não entra na conta do mês
    if g.empty:
        return []
    g = g.assign(chave=[_chave_recorrente(d, p) for d, p in zip(g["descricao"], g["pessoa"])])
    # contas de uma vez (um groupby por nome era lento com anos de extratos)
    g = g[g["chave"] != ""]
    if g.empty:
        return []
    mensal = g.groupby(["chave", "ano", "mes"])["valor"].sum()
    mediana = mensal.groupby(level=0).median()
    nomes = mensal.index.get_level_values(0)
    parecidos = pd.Series((mensal - mediana.reindex(nomes).to_numpy()).abs().to_numpy()
                          <= mediana.reindex(nomes).to_numpy() * variacao_max, index=nomes).groupby(level=0).sum()
    meses_n = mensal.groupby(level=0).size()
    certas = meses_n.index[(meses_n >= minimo_meses) & (parecidos >= minimo_meses)]
    if not len(certas):
        return []
    g = g[g["chave"].isin(certas)]
    ultimo = g.drop_duplicates("chave", keep="last").set_index("chave")
    vezes = g.groupby(["chave", "categoria"]).size().reset_index(name="n")
    categoria = (vezes.sort_values(["chave", "n", "categoria"], ascending=[True, False, True])
                 .drop_duplicates("chave").set_index("chave")["categoria"].to_dict())
    pessoas, descricoes = ultimo["pessoa"].to_dict(), ultimo["descricao"].to_dict()
    fixos = []
    for chave in certas:
        pessoa, valor = pessoas[chave], float(mediana[chave])
        fixos.append({"nome": f"PIX para {pessoa}" if pessoa else nome_exibicao(descricoes[chave]),
                      "categoria": categoria[chave], "valor_mes": valor, "meses": int(meses_n[chave]),
                      "por_ano": valor * 12, "chave": chave})
    return sorted(fixos, key=lambda f: f["valor_mes"], reverse=True)


_PARCELA = re.compile(r"\s*(?:parcela\s*)?(\d{1,2})\s*(?:/|-|de)\s*(\d{1,2})\s*", re.I)


def ler_parcela(texto):
    """"03/10", "3 de 10" -> (3, 10). None se não for uma parcela que faça sentido."""
    m = _PARCELA.fullmatch(texto or "")
    if not m:
        return None
    n, total = int(m.group(1)), int(m.group(2))
    return (n, total) if 1 <= n <= total else None


def parcelas_futuras(faturas, itens_fatura):
    """Parcelas que ainda vão cair, a partir da fatura mais recente de cada cartão."""
    ultimas = {}
    for f in faturas:
        chave = (f["banco"], f["cartao"])
        if chave not in ultimas or f["vencimento"] > ultimas[chave]["vencimento"]:
            ultimas[chave] = f
    ids = {f["id"] for f in ultimas.values()}
    compras, por_mes = [], {}
    for i in itens_fatura:
        lida = ler_parcela(i["parcela"])
        if i["fatura_id"] not in ids or not lida:
            continue
        n, total = lida
        faltam = total - n
        if faltam <= 0:
            continue
        va, vm = int(i["vencimento"][:4]), int(i["vencimento"][5:7])
        for k in range(1, faltam + 1):
            chave = somar_meses(va, vm, k)
            por_mes[chave] = por_mes.get(chave, 0.0) + float(i["valor"])
        compras.append({"descricao": i["descricao"], "categoria": i["categoria"], "valor": float(i["valor"]),
                        "faltam": faltam, "restante": faltam * float(i["valor"]),
                        "ultima": somar_meses(va, vm, faltam)})
    compras.sort(key=lambda c: c["restante"], reverse=True)
    return compras, dict(sorted(por_mes.items()))


def poupanca_do_ano(lancamentos, ano):
    """Quanto foi para a poupança no ano e que parte das entradas isso representa."""
    guardado, entradas, por_mes = 0.0, 0.0, {}
    for l in lancamentos:
        d = l["data"] if isinstance(l["data"], date) else date.fromisoformat(str(l["data"]))
        if d.year != ano or l.get("interna"):
            continue
        if l["tipo"] == "entrada":
            entradas += float(l["valor"])
        elif l["categoria"] in CATEGORIAS_POUPANCA:
            guardado += float(l["valor"])
            por_mes[d.month] = por_mes.get(d.month, 0.0) + float(l["valor"])
    return {"guardado": guardado, "entradas": entradas,
            "pct": guardado / entradas * 100 if entradas else None,
            "por_mes": por_mes, "meses": len(por_mes)}


# ---------------- Sugestões de economia ----------------
# categorias difíceis de cortar no curto prazo: não entram como "cresceu, dá para voltar à média"
ESSENCIAIS = {"Saúde", "Moradia", "Farmácia", "Internet/Celular", "Contas e serviços", "Educação",
              CARTAO, "Transferência entre contas", "PIX"} | set(CATEGORIAS_POUPANCA)


def _janela(gastos, ano, mes, n):
    """Linhas dos n meses até (ano, mes) e a lista desses meses que têm dados."""
    meses = [(ano, mes)] + _meses_antes(ano, mes, n - 1)
    com_dados = set(zip(gastos["ano"], gastos["mes"]))
    meses = [m for m in meses if m in com_dados]
    sel = gastos[[(a, m) in meses for a, m in zip(gastos["ano"], gastos["mes"])]]
    return sel, meses


def _contem(serie, *palavras):
    norm = serie.map(normalizar)
    return norm.str.contains("|".join(palavras), regex=True)


def sugestoes_economia(gastos, ano, mes):
    """Lista de sugestões {titulo, texto, economia_ano}, maiores primeiro, e a meta de 10%."""
    if gastos.empty:
        return [], None
    sugestoes = []
    recentes, m3 = _janela(gastos, ano, mes, 3)
    ano_todo, m12 = _janela(gastos, ano, mes, 12)
    if not m3:
        return [], None

    # 1. categorias que cresceram: últimos 3 meses x os 9 anteriores
    anteriores = ano_todo[[(a, m) not in m3 for a, m in zip(ano_todo["ano"], ano_todo["mes"])]]
    m_ant = len(m12) - len(m3)
    if m_ant >= 2:
        # parcelas ficam de fora: já estão compradas, não dá para economizar nelas agora
        rec = recentes[recentes["parcela"] == ""].groupby("categoria")["valor"].sum() / len(m3)
        ant = anteriores[anteriores["parcela"] == ""].groupby("categoria")["valor"].sum() / m_ant
        for cat, v in rec.items():
            if cat in ESSENCIAIS or cat == "Assinaturas":  # assinaturas têm sugestão própria
                continue
            base = float(ant.get(cat, 0.0))
            if base > 0 and v - base >= 50 and (v - base) / base >= 0.2:
                sugestoes.append({
                    "titulo": f"{cat} aumentou",
                    "texto": f"Nos últimos {len(m3)} meses você gastou em média R$ {_br(v)} por mês com {cat}, "
                             f"contra R$ {_br(base)} antes. Voltando ao que era, sobra esse tanto no ano.",
                    "economia_ano": (v - base) * 12})

    # 2. assinaturas que se repetem
    fixos = gastos_fixos(gastos, ano, mes)
    assin = [f for f in fixos if f["categoria"] == "Assinaturas"]
    if assin:
        total = sum(f["valor_mes"] for f in assin)
        nomes = ", ".join(f["nome"] for f in assin[:4])
        sugestoes.append({
            "titulo": "Assinaturas",
            "texto": f"Você paga R$ {_br(total)} por mês em assinaturas ({nomes}). Vale rever se ainda usa todas; "
                     "o valor ao lado é o que custam no ano.",
            "economia_ano": total * 12})

    # 3. pedidos de delivery (iFood)
    delivery = recentes[_contem(recentes["descricao"], r"\bIFD\b", "IFOOD", "RAPPI", r"\bZE DELIVERY")]
    if len(delivery) >= 2:
        por_mes = delivery["valor"].sum() / len(m3)
        qtd = len(delivery) / len(m3)
        ticket = delivery["valor"].mean()
        sugestoes.append({
            "titulo": "Pedidos de delivery",
            "texto": f"Em média {qtd:.0f} pedido{'s' if round(qtd) != 1 else ''} de delivery por mês, "
                     f"de R$ {_br(ticket)} cada "
                     f"(R$ {_br(por_mes)} por mês). Cortando metade, você economiza o valor ao lado.",
            "economia_ano": por_mes / 2 * 12})

    # 4. estacionamento e tarifas do banco
    estac = recentes[_contem(recentes["descricao"], "PARK", "ESTACION")]["valor"].sum() / len(m3)
    tarifa = recentes[_contem(recentes["descricao"], "TARIFA", r"\bTAR\b", "PACOTE")]["valor"].sum() / len(m3)
    if estac >= 20 or tarifa > 0:
        partes = []
        if estac >= 20:
            partes.append(f"R$ {_br(estac)} por mês em estacionamento (um mensalista ou outro trajeto pode "
                          "sair mais barato)")
        if tarifa > 0:
            partes.append(f"R$ {_br(tarifa)} por mês de tarifa do banco (dá para pedir um pacote gratuito)")
        sugestoes.append({
            "titulo": "Estacionamento e tarifas",
            "texto": "Você gasta " + " e ".join(partes) + ". A economia ao lado considera zerar a tarifa e "
                     "reduzir o estacionamento em 30%.",
            "economia_ano": (estac * 0.3 + tarifa) * 12})

    # 5. IOF de compras no exterior
    iof = ano_todo[_contem(ano_todo["descricao"], r"\bIOF\b")]["valor"].sum()
    if iof > 0:
        sugestoes.append({
            "titulo": "IOF de compras no exterior",
            "texto": f"Nos últimos {len(m12)} meses você pagou R$ {_br(iof)} de IOF. Pagando essas compras em "
                     "reais (quando o serviço oferece) o imposto some.",
            "economia_ano": iof / len(m12) * 12})

    sugestoes = [s for s in sugestoes if s["economia_ano"] >= 10]
    sugestoes.sort(key=lambda s: s["economia_ano"], reverse=True)

    # 6. meta: 10% dos gastos variáveis (tira gastos fixos, parcelas, poupança e cartão)
    fixos_mes = sum(f["valor_mes"] for f in fixos)
    variaveis = recentes[(recentes["parcela"] == "") & ~recentes["categoria"].isin(NAO_E_GASTO_FIXO)]
    var_mes = max(variaveis["valor"].sum() / len(m3) - fixos_mes, 0.0)
    meta = {"variaveis_mes": var_mes, "economia_mes": var_mes * 0.10, "economia_ano": var_mes * 0.10 * 12} \
        if var_mes > 0 else None
    return sugestoes, meta


def _br(v):
    return f"{v:,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")


# ---------------- Contas fixas x variáveis ----------------
# categorias que, por padrão, são contas fixas (a pessoa pode mudar a lista em Categorias)
FIXAS_PADRAO = ("Moradia", "Internet/Celular", "Assinaturas", "Educação", "Contas e serviços", "Seguro",
                "Aluguel", "Condomínio", "Plano de saúde")


# gastos do dia a dia que podem até se repetir com valor parecido, mas dá para controlar
VARIAVEIS_SEMPRE = {"Mercado", "Alimentação", "Transporte", "Compras", "Farmácia", "Lazer e restaurantes",
                    "Restaurante", "Combustível", "Mercado Livre"}


def _mes(gastos, ano, mes):
    return gastos[(gastos["ano"] == ano) & (gastos["mes"] == mes)]


def marcar_fixas(gastos, ano, mes, categorias_fixas=FIXAS_PADRAO):
    """Coluna `grupo` em cada gasto: "fixa" (categoria fixa, parcela ou cobrança que se repete todo mês),
    "poupanca" (dinheiro guardado) ou "variavel" (o resto: o que dá para controlar no dia a dia)."""
    if gastos.empty:
        return gastos.assign(grupo=pd.Series(dtype=str))
    recorrentes = {f["chave"] for f in gastos_fixos(gastos, ano, mes)}
    # conta fixa aparece uma vez por mês; o que aparece várias vezes no mês (mercado, posto) é variável
    janela = gastos[_nos_meses(gastos, [(ano, mes)] + _meses_antes(ano, mes, 5))]
    if not janela.empty:
        chaves_j = [_chave_recorrente(d, p) for d, p in zip(janela["descricao"], janela["pessoa"])]
        vezes = janela.assign(chave=chaves_j).groupby(["chave", "ano", "mes"]).size().groupby("chave").median()
        recorrentes = {c for c in recorrentes if vezes.get(c, 1) <= 1.5}
    grupos = []
    for cat, desc, pessoa, parcela, rotina in zip(gastos["categoria"], gastos["descricao"], gastos["pessoa"],
                                                  gastos["parcela"], _rotina(gastos)):
        if cat in CATEGORIAS_POUPANCA:
            grupos.append("poupanca")
        elif rotina is not None and not parcela:
            grupos.append("fixa" if rotina else "variavel")
        elif cat in categorias_fixas or parcela or (cat not in VARIAVEIS_SEMPRE and cat != CARTAO
                                                    and _chave_recorrente(desc, pessoa) in recorrentes):
            grupos.append("fixa")
        else:
            grupos.append("variavel")
    return gastos.assign(grupo=grupos)


def fixas_variaveis(gastos, ano, mes, entradas, categorias_fixas=FIXAS_PADRAO):
    """Totais do mês: fixas, variáveis, poupança e quanto sobra das entradas depois das fixas."""
    # a recorrência olha os meses anteriores, então marca com a base toda e depois separa o mês
    g = _mes(marcar_fixas(gastos, ano, mes, categorias_fixas), ano, mes) if not gastos.empty else gastos
    tot = g.groupby("grupo")["valor"].sum() if not g.empty else {}
    fixas, variaveis, poup = (float(tot.get(k, 0.0)) for k in ("fixa", "variavel", "poupanca"))
    itens = (g[g["grupo"] == "fixa"].assign(nome=lambda d: d["descricao"].map(nome_exibicao))
             .groupby(["nome", "categoria"])["valor"].sum().sort_values(ascending=False)) if not g.empty else []
    return {"fixas": fixas, "variaveis": variaveis, "poupanca": poup,
            "sobra_depois_fixas": entradas - fixas,
            "itens_fixos": [{"nome": n, "categoria": c, "valor": float(v)} for (n, c), v in
                            (itens.items() if len(itens) else [])]}


# ---------------- Previsão do mês ----------------
def previsao_mes(gastos, ano, mes, hoje, categorias_fixas=FIXAS_PADRAO, janela=6):
    """Quanto o mês deve fechar em gastos (sem poupança). Só vale para o mês corrente (None nos outros).

    - Fixas: o que já foi pago + o que costuma vir todo mês e ainda não veio. Usa o maior entre a soma das
      contas que se repetem e ainda não apareceram e a média das fixas dos meses anteriores menos o já pago
      (assim entram também parcelas e contas que mudam de nome).
    - Dia a dia: o já gasto + os dias que faltam num ritmo que mistura o deste mês e a média dos meses
      anteriores. No começo do mês pesa mais a média; perto do fim, o ritmo do mês. Compras isoladas bem
      maiores que o normal contam uma vez só e não puxam o ritmo para cima.
    "dia" é até onde vão os gastos conhecidos do mês (o extrato pode estar atrasado em relação a hoje).
    Calibrado com os meses passados (ver erro_da_previsao)."""
    import calendar
    if (ano, mes) != (hoje.year, hoje.month) or gastos.empty:
        return None
    dias = calendar.monthrange(ano, mes)[1]
    dia = min(hoje.day, dias)
    marcados = marcar_fixas(gastos, ano, mes, categorias_fixas)
    atual = _mes(marcados, ano, mes)
    # o extrato costuma estar dias atrás: a conta vai até o último gasto que o app conhece, não até hoje
    ultimo = max((d.day for d in atual["data"] if d is not None and d.day <= dia), default=dia)
    if dia - ultimo > 3:  # poucos dias sem gasto é normal; mais que isso, falta importar
        dia = ultimo
    atual = atual[atual["grupo"] != "poupanca"]
    ate_agora = float(atual["valor"].sum())
    vistos = {_chave_recorrente(d, p) for d, p in zip(atual["descricao"], atual["pessoa"])}
    faltando = [f for f in gastos_fixos(gastos, *_meses_antes(ano, mes, 1)[0])
                if f["chave"] not in vistos and f["categoria"] != CARTAO
                and f["categoria"] not in VARIAVEIS_SEMPRE]  # variáveis já entram pelo ritmo
    com_dados = set(zip(gastos["ano"], gastos["mes"]))
    anteriores = [m for m in _meses_antes(ano, mes, janela) if m in com_dados]

    somas = marcados.groupby(["ano", "mes", "grupo"])["valor"].sum().to_dict()

    def total(a, m, grupo):
        return float(somas.get((a, m, grupo), 0.0))

    # ---- dia a dia ----
    var = atual[atual["grupo"] == "variavel"]
    var_hist = [total(a, m, "variavel") for a, m in anteriores]
    media_var = sum(var_hist) / len(var_hist) if var_hist else None
    hist_itens = marcados[_nos_meses(marcados, anteriores)]
    hist_itens = hist_itens[hist_itens["grupo"] == "variavel"]["valor"]
    corte = max(300.0, 4 * float(hist_itens.median())) if len(hist_itens) else float("inf")
    grandes = float(var[var["valor"] > corte]["valor"].sum())
    normais = float(var["valor"].sum()) - grandes
    if media_var is not None:
        peso = (dia / dias) ** 3  # confiança no ritmo do mês cresce com os dias
        ritmo = peso * normais / dia + (1 - peso) * media_var / dias
    else:
        ritmo = 0.0  # sem mês para comparar, esticar os primeiros dias seria chute (e dos grandes)
    proj_var = normais + grandes + ritmo * (dias - dia)

    # ---- fixas ----
    fixa_agora = float(atual[atual["grupo"] == "fixa"]["valor"].sum())
    fixa_hist = [total(a, m, "fixa") for a, m in anteriores]
    media_fixa = sum(fixa_hist) / len(fixa_hist) if fixa_hist else 0.0
    soma_faltando = sum(f["valor_mes"] for f in faltando)
    falta_fixas = max(soma_faltando, media_fixa - fixa_agora, 0.0)
    outras_fixas = falta_fixas - soma_faltando  # parcelas e contas sem nome fixo, pela média

    previsto = ate_agora - float(var["valor"].sum()) + proj_var + falta_fixas
    # por categoria (para o orçamento): fixas pagas + fixas que faltam + variáveis no ritmo
    por_cat = {}
    fator = proj_var / float(var["valor"].sum()) if float(var["valor"].sum()) else 1.0
    for cat, grupo, valor in zip(atual["categoria"], atual["grupo"], atual["valor"]):
        por_cat[cat] = por_cat.get(cat, 0.0) + (valor * fator if grupo == "variavel" else valor)
    for f in faltando:
        por_cat[f["categoria"]] = por_cat.get(f["categoria"], 0.0) + f["valor_mes"]
    return {"ate_agora": ate_agora, "previsto": previsto, "dia": dia, "dias": dias,
            "fixas_faltando": faltando, "outras_fixas": outras_fixas, "compras_grandes": grandes,
            "por_categoria": por_cat, "media_variaveis": media_var, "sem_historico": not anteriores}


def erro_da_previsao(gastos, ano, mes, dia, categorias_fixas=FIXAS_PADRAO, meses=6):
    """Quanto a previsão teria errado (média, em %) nos meses anteriores, se feita no mesmo dia do mês.
    None se não há pelo menos 3 meses para testar."""
    import calendar
    com_dados = set(zip(gastos["ano"], gastos["mes"]))
    erros = []
    for a, m in _meses_antes(ano, mes, meses):
        if (a, m) not in com_dados or len([x for x in _meses_antes(a, m, 6) if x in com_dados]) < 3:
            continue
        ate_mes = gastos[gastos["ano"] * 12 + gastos["mes"] <= a * 12 + m]
        fim = calendar.monthrange(a, m)[1]
        real = previsao_mes(ate_mes, a, m, date(a, m, fim), categorias_fixas)
        d = min(dia, fim)
        parcial = ate_mes[[(x, y) < (a, m) or (dt is not None and dt.day <= d)
                           for x, y, dt in zip(ate_mes["ano"], ate_mes["mes"], ate_mes["data"])]]
        p = previsao_mes(parcial, a, m, date(a, m, d), categorias_fixas)
        if real and p and real["ate_agora"] > 0:
            erros.append(abs(p["previsto"] - real["ate_agora"]) / real["ate_agora"])
    return sum(erros) / len(erros) * 100 if len(erros) >= 3 else None


def orcamento_em_risco(previsao, orcamento_por_nome, gasto_por_nome):
    """Categorias que ainda não passaram do limite, mas devem passar até o fim do mês."""
    if not previsao:
        return []
    risco = []
    for cat, limite in orcamento_por_nome.items():
        prev = previsao["por_categoria"].get(cat, 0.0)
        if limite > 0 and gasto_por_nome.get(cat, 0.0) <= limite < prev:
            risco.append({"categoria": cat, "previsto": prev, "limite": limite})
    return sorted(risco, key=lambda r: r["previsto"] - r["limite"], reverse=True)


# ---------------- Cobranças estranhas ----------------
def cobrancas_estranhas(gastos, ano, mes, janela=6):
    """Avisos do mês: cobrança em dobro (mesmo nome e valor em até 3 dias), conta bem acima do normal
    (mesmo nome, ≥30% e ≥R$20 acima da mediana dos meses anteriores) e assinatura nova."""
    if gastos.empty:
        return []
    atual = _mes(gastos, ano, mes)
    if atual.empty:
        return []
    avisos = []
    # 1. em dobro (PIX para pessoa fica de fora: pagar duas vezes a mesma pessoa é comum)
    # estorno/devolução (valor negativo) não é cobrança
    sem_pessoa = atual[(atual["pessoa"] == "") & (atual["parcela"] == "") & (atual["valor"] > 0)
                       & ~atual["categoria"].isin(CATEGORIAS_POUPANCA)]
    vistos = set()
    for (desc, valor), grupo in sem_pessoa.groupby([sem_pessoa["descricao"].map(normalizar), "valor"]):
        if len(grupo) < 2 or not desc:
            continue
        datas = sorted(d for d in grupo["data"] if d)
        if any((b - a).days <= 3 for a, b in zip(datas, datas[1:])) and (desc, valor) not in vistos:
            vistos.add((desc, valor))
            avisos.append({"tipo": "dobro", "nome": nome_exibicao(grupo["descricao"].iloc[0]),
                           "valor": float(valor), "vezes": len(grupo), "categoria": grupo["categoria"].iloc[0],
                           "texto": f"apareceu {len(grupo)} vezes com o mesmo valor em poucos dias"})
    # histórico por nome (meses anteriores)
    antes = _meses_antes(ano, mes, janela)
    hist = gastos[_nos_meses(gastos, antes)]
    meses_com_dados = len(set(zip(hist["ano"], hist["mes"])))
    hist = hist.assign(chave=[_chave_recorrente(d, p) for d, p in zip(hist["descricao"], hist["pessoa"])])
    atual = atual.assign(chave=[_chave_recorrente(d, p) for d, p in zip(atual["descricao"], atual["pessoa"])])
    por_mes_hist = hist[hist["parcela"] == ""].groupby(["chave", "ano", "mes"])["valor"].sum()
    vezes_hist = hist[hist["parcela"] == ""].groupby(["chave", "ano", "mes"]).size()
    for chave, grupo in atual[(atual["parcela"] == "") & ~atual["categoria"].isin(
            CATEGORIAS_POUPANCA + (CARTAO,))].groupby("chave"):
        if not chave:
            continue
        valor = float(grupo["valor"].sum())
        nome = nome_exibicao(grupo["descricao"].iloc[-1])
        if chave.startswith("PESSOA "):
            nome = f"PIX para {grupo['pessoa'].iloc[-1]}"
        if chave in por_mes_hist.index.get_level_values(0):
            serie = por_mes_hist.loc[chave]
            # só contas de uma cobrança por mês (luz, plano...); compras soltas variam por natureza
            uma_por_mes = len(grupo) == 1 and float(vezes_hist.loc[chave].median()) <= 1
            if len(serie) >= 2 and uma_por_mes and grupo["categoria"].iloc[0] not in VARIAVEIS_SEMPRE:
                mediana = float(serie.median())
                if valor - mediana >= 20 and valor >= mediana * 1.3:
                    avisos.append({"tipo": "acima", "nome": nome, "valor": valor, "normal": mediana,
                                   "categoria": grupo["categoria"].iloc[0],
                                   "texto": f"veio {(valor / mediana - 1) * 100:.0f}% acima do normal "
                                            f"(costuma ser R$ {_br(mediana)})"})
        elif meses_com_dados >= 2 and (grupo["categoria"].iloc[0] == "Assinaturas" or any(
                c.replace(" ", "") in normalizar(grupo["descricao"].iloc[0]).replace(" ", "")
                for c, _ in NOMES_CONHECIDOS if c not in ("IFD", "IFOOD"))):
            avisos.append({"tipo": "nova", "nome": nome, "valor": valor, "categoria": grupo["categoria"].iloc[0],
                           "texto": "assinatura nova: não aparecia nos meses anteriores"})
    ordem = {"dobro": 0, "acima": 1, "nova": 2}
    return sorted(avisos, key=lambda a: (ordem[a["tipo"]], -a["valor"]))


# ---------------- Metas ----------------
def parte_meta(meta):
    """Fração (0 a 1) de cada transferência para a poupança que conta para a meta."""
    p = meta.get("parte")
    return 1.0 if p is None else max(0.0, min(float(p), 100.0)) / 100


def partes_poupanca(metas, sem_id=None):
    """Soma das partes (%) da poupança já usadas pelas metas (menos a sem_id)."""
    return round(sum(float(m.get("parte", 100) if m.get("parte") is not None else 100)
                     for m in metas if m.get("usar_poupanca") and (sem_id is None or m.get("id") != sem_id)), 1)


def poupado(lancamentos, desde, ate=None):
    """Quanto foi para a poupança entre `desde` e `ate`, menos o que foi resgatado além do que se aplicou."""
    poupanca = resgatado = 0.0
    for l in lancamentos:
        d = _data(l["data"])
        if not d or d < desde or (ate and d > ate):
            continue
        if l["categoria"] in ("Aplicação", "Resgate"):
            resgatado += float(l["valor"]) * (1 if l["tipo"] == "entrada" else -1)
        elif l["tipo"] == "saida" and l["categoria"] in CATEGORIAS_POUPANCA:
            poupanca += float(l["valor"])
    return round(max(0.0, poupanca - max(0.0, resgatado)), 2)


def progresso_meta(meta, lancamentos, hoje):
    """Quanto já foi juntado, quanto falta e quanto guardar por mês até o prazo."""
    juntado = float(meta.get("inicial") or 0)
    criada = _data(meta.get("criada")) or hoje
    if meta.get("usar_poupanca"):
        juntado += poupado(lancamentos, criada) * parte_meta(meta)
    alvo = float(meta["alvo"])
    falta = max(alvo - juntado, 0.0)
    prazo = _data(meta.get("prazo"))
    meses = None
    por_mes = None
    if prazo:
        meses = max((prazo.year - hoje.year) * 12 + prazo.month - hoje.month, 0)
        por_mes = falta / meses if meses else falta
    return {"juntado": juntado, "falta": falta, "pct": min(juntado / alvo, 1.0) if alvo else 0.0,
            "meses": meses, "por_mes": por_mes, "concluida": falta <= 0,
            "atrasada": bool(prazo and prazo < hoje and falta > 0)}
