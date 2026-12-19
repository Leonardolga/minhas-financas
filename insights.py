"""Cálculos da página Insights (funções puras, testáveis sem Streamlit)."""
import re
from datetime import date

import pandas as pd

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

    No mês em que há fatura importada, o lançamento "Cartão de crédito" do extrato sai e entram
    os itens da fatura (que vence naquele mês). Assim nada conta em dobro."""
    meses_com_fatura = {(int(f["vencimento"][:4]), int(f["vencimento"][5:7])) for f in faturas}
    linhas = []
    for l in lancamentos:
        if l["tipo"] != "saida" or l.get("interna"):
            continue
        d = l["data"] if isinstance(l["data"], date) else date.fromisoformat(str(l["data"]))
        if l["categoria"] == CARTAO and (d.year, d.month) in meses_com_fatura:
            continue
        linhas.append({"ano": d.year, "mes": d.month, "categoria": l["categoria"],
                       "descricao": l["descricao"], "valor": float(l["valor"]), "parcela": "",
                       "origem": "extrato", "pessoa": l.get("pessoa") or ""})
    for i in itens_fatura:
        venc = i["vencimento"]
        linhas.append({"ano": int(venc[:4]), "mes": int(venc[5:7]), "categoria": i["categoria"],
                       "descricao": i["descricao"], "valor": float(i["valor"]), "parcela": i["parcela"] or "",
                       "origem": "cartão", "pessoa": ""})
    return pd.DataFrame(linhas, columns=["ano", "mes", "categoria", "descricao", "valor", "parcela", "origem",
                                         "pessoa"])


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


def _chave_recorrente(descricao, pessoa=""):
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
            n = n[len(prefixo):]
            break
    n = re.sub(r"[^A-Z ]", " ", n)
    palavras = [p for p in n.split() if len(p) > 1]
    return " ".join(palavras[:3])


NOMES_CONHECIDOS = [("AMAZONPRIME", "Amazon Prime"), ("AMAZON PRIME", "Amazon Prime"), ("DISCORD", "Discord Nitro"),
                    ("NETFLIX", "Netflix"), ("SPOTIFY", "Spotify"), ("IFD", "iFood"), ("IFOOD", "iFood"),
                    ("STEAM", "Steam"), ("PLAYSTATI", "PlayStation"), ("SONYPLAYSTAT", "PlayStation"),
                    ("AETHON", "Aethon Webcomics"), ("BATTLENET", "Battle.net")]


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


def gastos_fixos(gastos, ano, mes, janela=6, minimo_meses=3, variacao_max=0.15, valor_minimo=5):
    """Cobranças que se repetem (mesmo nome, valor parecido) em pelo menos `minimo_meses`
    dos últimos `janela` meses até (ano, mes). Parcelas não entram (já aparecem em Parcelas)."""
    if gastos.empty:
        return []
    meses = [(ano, mes)] + _meses_antes(ano, mes, janela - 1)
    g = gastos[[(a, m) in meses for a, m in zip(gastos["ano"], gastos["mes"])]]
    g = g[(g["parcela"] == "") & (g["valor"] >= valor_minimo) & ~g["categoria"].isin(NAO_E_GASTO_FIXO)]
    if g.empty:
        return []
    g = g.assign(chave=[_chave_recorrente(d, p) for d, p in zip(g["descricao"], g["pessoa"])])
    fixos = []
    for chave, grupo in g.groupby("chave"):
        if not chave:
            continue
        mensal = grupo.groupby(["ano", "mes"])["valor"].sum()
        if len(mensal) < minimo_meses:
            continue
        mediana = float(mensal.median())
        if (abs(mensal - mediana) <= mediana * variacao_max).sum() < minimo_meses:
            continue
        pessoa = grupo["pessoa"].iloc[-1]
        fixos.append({"nome": f"PIX para {pessoa}" if pessoa else nome_exibicao(grupo["descricao"].iloc[-1]), "categoria": grupo["categoria"].mode().iloc[0],
                      "valor_mes": mediana, "meses": len(mensal), "por_ano": mediana * 12})
    return sorted(fixos, key=lambda f: f["valor_mes"], reverse=True)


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
        if i["fatura_id"] not in ids or not i["parcela"]:
            continue
        n, total = (int(x) for x in i["parcela"].split("/"))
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
