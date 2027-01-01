"""Gráficos do Painel e das Metas (Altair). Funções puras: recebem os dados e as cores do tema e
devolvem o gráfico; quem desenha na tela é o app.py.

Regras visuais (as mesmas do resto do app): azul = entradas/este mês, laranja = saídas,
verde/vermelho só para sobrou/faltou, linhas finas (2px), cantos de 4px, um eixo só por gráfico.
"""
import calendar
from datetime import date

import altair as alt
import pandas as pd

import insights

AZUL = "#257de0"
LARANJA = "#f47230"
VERDE = "#00b894"
VERMELHO = "#ec4647"
CINZA = "#9aa5b4"
MESES_CURTOS = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]
MES_PT = ("['jan','fev','mar','abr','mai','jun','jul','ago','set','out','nov','dez'][month(datum.value)]"
          " + '/' + timeFormat(datum.value, '%y')")
EIXO_REAIS = alt.Axis(labelExpr="replace(format(datum.value, ',.0f'), ',', '.')", grid=True)


def brl(v):
    s = f"{abs(v):,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")
    return f"-R$ {s}" if v < 0 else f"R$ {s}"


def curto(v):
    """1234 -> '1,2 mil'; 850 -> '850'."""
    sinal = "-" if v < 0 else ""
    v = abs(v)
    return f"{sinal}{v / 1000:.1f} mil".replace(".", ",") if v >= 1000 else f"{sinal}{v:.0f}"


def rotulo_mes(a, m):
    return f"{MESES_CURTOS[m - 1]}/{str(a)[2:]}"


# ---------------- 1. Ritmo do mês ----------------
def dados_ritmo(gastos, ano, mes, previsao=None, meses_media=6):
    """Gasto somado dia a dia (sem poupança): este mês, a média dos meses anteriores e a previsão."""
    sem_poup = gastos[~gastos["categoria"].isin(insights.CATEGORIAS_POUPANCA)]
    dias = calendar.monthrange(ano, mes)[1]

    def acumulado(a, m, ate=None):
        g = sem_poup[(sem_poup["ano"] == a) & (sem_poup["mes"] == m)]
        por_dia = {}
        for d, v in zip(g["data"], g["valor"]):
            if d is not None:
                por_dia[d.day] = por_dia.get(d.day, 0.0) + float(v)
        n = calendar.monthrange(a, m)[1]
        total, out = 0.0, []
        for dia in range(1, (ate or n) + 1):
            total += por_dia.get(dia, 0.0)
            out.append(total)
        return out

    com_dados = set(zip(gastos["ano"], gastos["mes"]))
    linhas = []
    hoje = date.today()
    ate = hoje.day if (ano, mes) == (hoje.year, hoje.month) else None
    for dia, v in enumerate(acumulado(ano, mes, ate), start=1):
        linhas.append({"dia": dia, "valor": v, "serie": "Este mês"})
    anteriores = [m for m in insights._meses_antes(ano, mes, meses_media) if m in com_dados]
    if anteriores:
        curvas = [acumulado(a, m) for a, m in anteriores]
        for dia in range(1, dias + 1):
            vals = [c[min(dia, len(c)) - 1] for c in curvas]
            linhas.append({"dia": dia, "valor": sum(vals) / len(vals), "serie": "Média dos meses anteriores"})
    if previsao and ate and not previsao.get("sem_historico"):
        linhas.append({"dia": previsao["dia"], "valor": previsao["ate_agora"], "serie": "Previsão"})
        linhas.append({"dia": dias, "valor": previsao["previsto"], "serie": "Previsão"})
    d = pd.DataFrame(linhas)
    if not d.empty:
        d["valor_txt"] = d["valor"].map(brl)
    return d, len(anteriores)


def grafico_ritmo(d, cor_texto, cor_fundo):
    series = ["Este mês", "Média dos meses anteriores", "Previsão"]
    cores = [AZUL, CINZA, LARANJA]  # previsão em laranja e tracejada, para não confundir com o gasto real
    presentes = [s for s in series if s in set(d["serie"])]
    escala = alt.Scale(domain=presentes, range=[cores[series.index(s)] for s in presentes])
    tracejado = alt.condition("datum.serie == 'Este mês'", alt.value([1, 0]), alt.value([5, 4]))
    base = alt.Chart(d).encode(
        x=alt.X("dia:Q", title="Dia do mês", scale=alt.Scale(domain=[1, int(d["dia"].max())], nice=False),
                axis=alt.Axis(tickMinStep=1, format="d", grid=False)),
        y=alt.Y("valor:Q", title=None, axis=EIXO_REAIS),
        color=alt.Color("serie:N", scale=escala, legend=alt.Legend(title=None, orient="top", labelLimit=0)),
    )
    linhas = base.mark_line(strokeWidth=2, interpolate="monotone").encode(strokeDash=tracejado)
    # dica ao passar o mouse: linha vertical no dia mais próximo + valores de cada série
    perto = alt.selection_point(nearest=True, on="pointerover", fields=["dia"], empty=False)
    pontos = base.mark_point(size=60, filled=True, stroke=cor_fundo, strokeWidth=2).encode(
        opacity=alt.condition(perto, alt.value(1), alt.value(0)),
        tooltip=[alt.Tooltip("dia:Q", title="Dia"), alt.Tooltip("serie:N", title=" "),
                 alt.Tooltip("valor_txt:N", title="Gasto até o dia")]).add_params(perto)
    regra = alt.Chart(d).mark_rule(color=CINZA, strokeWidth=1).encode(x="dia:Q").transform_filter(perto)
    fim = d[d["serie"] == "Previsão"].tail(1)
    camadas = [linhas, pontos, regra]
    if not fim.empty:
        camadas.append(alt.Chart(fim).mark_text(align="right", dx=-4, dy=-10, color=cor_texto, fontSize=12).encode(
            x="dia:Q", y="valor:Q", text=alt.value(f"previsão {curto(float(fim['valor'].iloc[0]))}")))
    return alt.layer(*camadas).properties(height=260)


# ---------------- 2. Mapa de calor (cada categoria contra a própria média) ----------------
def dados_mapa(df, meses_mapa, max_linhas=10):
    """meses_mapa: [(ano, mes, rótulo)]. Valor e diferença para a média da própria categoria."""
    sai = df[df["tipo"] == "saida"]
    linhas = []
    for a, m, rot in meses_mapa:
        g = sai[(sai["ano"] == a) & (sai["mes"] == m)].groupby("categoria")["valor"].sum()
        for c, v in g.items():
            linhas.append({"categoria": c, "mes": rot, "valor": float(v)})
    d = pd.DataFrame(linhas, columns=["categoria", "mes", "valor"])
    if d.empty:
        return d, []
    tot = d.groupby("categoria")["valor"].sum().sort_values(ascending=False)
    if len(tot) > max_linhas:
        manter = set(tot.index[:max_linhas - 1])
        d["categoria"] = d["categoria"].where(d["categoria"].isin(manter), "Demais")
        d = d.groupby(["categoria", "mes"], as_index=False)["valor"].sum()
        ordem = list(tot.index[:max_linhas - 1]) + ["Demais"]
    else:
        ordem = list(tot.index)
    n_meses = len(meses_mapa)
    media = d.groupby("categoria")["valor"].sum() / n_meses  # mês sem gasto conta como zero
    d["media"] = d["categoria"].map(media)
    d["dif"] = (d["valor"] / d["media"] - 1).clip(-1, 1)
    return d, ordem


def grafico_mapa(d, ordem_cat, ordem_mes, rotulo, escuro, cor_fundo):
    d = d.copy()
    d["categoria"] = d["categoria"].map(rotulo)
    ordem_cat = [rotulo(c) for c in ordem_cat]
    d["valor_txt"] = d["valor"].map(brl)
    d["media_txt"] = d["media"].map(brl)
    d["dif_txt"] = d["dif"].map(lambda x: "na média" if abs(x) < 0.05 else f"{x * 100:+.0f}% da média")
    d["curto"] = d["valor"].map(curto)
    d["forte"] = d["dif"].abs() >= 0.3
    # 5 faixas fixas (sem cores intermediárias misturadas): bem abaixo, abaixo, na média, acima, bem acima
    faixas = (["#2f7fd6", "#24466e", "#2a3543", "#6b3a1f", "#e8590c"] if escuro
              else ["#2f7fd6", "#cfe2fa", "#e6ebf1", "#fbd7c2", "#e8590c"])
    base = alt.Chart(d).encode(
        x=alt.X("mes:N", sort=ordem_mes, title=None, axis=alt.Axis(labelAngle=0, orient="top")),
        y=alt.Y("categoria:N", sort=ordem_cat, title=None, axis=alt.Axis(labelLimit=160)),
    )
    celulas = base.mark_rect(cornerRadius=4, stroke=cor_fundo, strokeWidth=2).encode(
        color=alt.Color("dif:Q", legend=None,
                        scale=alt.Scale(type="threshold", domain=[-0.3, -0.1, 0.1, 0.3], range=faixas)),
        tooltip=[alt.Tooltip("categoria:N", title="Categoria"), alt.Tooltip("mes:N", title="Mês"),
                 alt.Tooltip("valor_txt:N", title="Gasto"), alt.Tooltip("media_txt:N", title="Média da categoria"),
                 alt.Tooltip("dif_txt:N", title="Comparado à média")])
    texto_normal = "#e8edf3" if escuro else "#1d2633"
    textos = base.mark_text(fontSize=11).encode(
        text="curto:N", color=alt.condition("datum.forte", alt.value("white"), alt.value(texto_normal)))
    return (celulas + textos).properties(height=34 * len(ordem_cat) + 30)


# ---------------- 3. Sobrou ou faltou ----------------
def grafico_sobra(serie, cor_texto):
    d = serie[["rotulo", "saldo"]].copy()
    d["situacao"] = ["Sobrou" if v >= 0 else "Faltou" for v in d["saldo"]]
    d["valor_txt"] = d["saldo"].map(brl)
    d["curto"] = d["saldo"].map(curto)
    ordem = list(d["rotulo"])
    media = float(d["saldo"].mean())
    base = alt.Chart(d).encode(x=alt.X("rotulo:N", sort=ordem, title=None, axis=alt.Axis(labelAngle=0)))
    barras = base.mark_bar(cornerRadius=4, size=26).encode(
        y=alt.Y("saldo:Q", title=None, axis=EIXO_REAIS),
        color=alt.Color("situacao:N", scale=alt.Scale(domain=["Sobrou", "Faltou"], range=[VERDE, VERMELHO]),
                        legend=alt.Legend(title=None, orient="top")),
        tooltip=[alt.Tooltip("rotulo:N", title="Mês"), alt.Tooltip("situacao:N", title=" "),
                 alt.Tooltip("valor_txt:N", title="Valor")])
    texto = base.mark_text(dy=alt.expr("datum.saldo >= 0 ? -8 : 12"), color=cor_texto, fontSize=11).encode(
        y="saldo:Q", text="curto:N")
    zero = alt.Chart(pd.DataFrame({"y": [0]})).mark_rule(color=CINZA, strokeWidth=1).encode(y="y:Q")
    linha_media = alt.Chart(pd.DataFrame({"y": [media], "t": [f"média {curto(media)}"]})).encode(y="y:Q")
    camadas = [zero, barras, texto, linha_media.mark_rule(color=cor_texto, strokeDash=[4, 4], strokeWidth=1,
                                                          opacity=0.6)]
    return alt.layer(*camadas).properties(height=240)


# ---------------- 4. Fixas x dia a dia por mês ----------------
ORDEM_DESTINO = ["Contas fixas", "Dia a dia", "Guardado"]
CORES_DESTINO = [AZUL, LARANJA, VERDE]


def dados_fixas_por_mes(gastos, meses, entradas_por_mes, categorias_fixas):
    linhas, entradas = [], []
    for a, m in meses:
        fv = insights.fixas_variaveis(gastos, a, m, entradas_por_mes.get((a, m), 0.0), categorias_fixas)
        rot = rotulo_mes(a, m)
        for i, (nome, chave) in enumerate(zip(ORDEM_DESTINO, ("fixas", "variaveis", "poupanca"))):
            linhas.append({"rotulo": rot, "parte": nome, "valor": fv[chave], "ordem": i})
        entradas.append({"rotulo": rot, "entradas": entradas_por_mes.get((a, m), 0.0)})
    return pd.DataFrame(linhas), pd.DataFrame(entradas)


def grafico_fixas_por_mes(d, ent, cor_texto, cor_fundo):
    d = d.copy()
    d["valor_txt"] = d["valor"].map(brl)
    ent = ent.copy()
    ent["entradas_txt"] = ent["entradas"].map(brl)
    ordem = list(ent["rotulo"])
    x = alt.X("rotulo:N", sort=ordem, title=None, axis=alt.Axis(labelAngle=0))
    barras = alt.Chart(d).mark_bar(size=26, stroke=cor_fundo, strokeWidth=1).encode(
        x=x, y=alt.Y("sum(valor):Q", stack="zero", title=None, axis=EIXO_REAIS),
        color=alt.Color("parte:N", sort=ORDEM_DESTINO, scale=alt.Scale(domain=ORDEM_DESTINO, range=CORES_DESTINO),
                        legend=alt.Legend(title=None, orient="top")),
        order=alt.Order("ordem:Q"),
        tooltip=[alt.Tooltip("rotulo:N", title="Mês"), alt.Tooltip("parte:N", title=" "),
                 alt.Tooltip("valor_txt:N", title="Valor")])
    marca = alt.Chart(ent).mark_tick(color=cor_texto, thickness=2, size=34).encode(
        x=x, y="entradas:Q", tooltip=[alt.Tooltip("rotulo:N", title="Mês"),
                                      alt.Tooltip("entradas_txt:N", title="Entradas")])
    return (barras + marca).properties(height=260)


# ---------------- 5. Saldo das contas ao longo do tempo ----------------
def saldo_das_contas(contas, lancamentos, meses):
    """Saldo no fim de cada mês, por conta, calculado para trás a partir do saldo do último extrato.
    Só para contas com saldo informado; meses antes do primeiro lançamento da conta ficam de fora."""
    linhas = []
    for c in contas:
        if c.get("saldo") is None or not c.get("saldo_data"):
            continue
        ref = date.fromisoformat(c["saldo_data"])
        dela = [l for l in lancamentos if l.get("conta_id") == c["id"]]
        if not dela:
            continue
        primeiro = min(l["data"] for l in dela)
        for a, m in meses:
            fim = date(a, m, calendar.monthrange(a, m)[1])
            if fim < date(primeiro.year, primeiro.month, 1):
                continue
            # saldo(fim) = saldo(ref) - movimentos depois de fim até ref (+ movimentos entre ref e fim se fim > ref)
            if fim >= ref:
                mov = sum(_sinal(l) for l in dela if ref < l["data"] <= fim)
                saldo = c["saldo"] + mov
            else:
                mov = sum(_sinal(l) for l in dela if fim < l["data"] <= ref)
                saldo = c["saldo"] - mov
            linhas.append({"rotulo": rotulo_mes(a, m), "conta": c["nome"], "saldo": round(saldo, 2)})
    return pd.DataFrame(linhas, columns=["rotulo", "conta", "saldo"])


def _sinal(l):
    return float(l["valor"]) if l["tipo"] == "entrada" else -float(l["valor"])


def grafico_saldos(d, ordem, cores, cor_fundo):
    d = d.copy()
    d["saldo_txt"] = d["saldo"].map(brl)
    nomes = list(dict.fromkeys(d["conta"]))
    base = alt.Chart(d).encode(
        x=alt.X("rotulo:N", sort=ordem, title=None, axis=alt.Axis(labelAngle=0)),
        y=alt.Y("saldo:Q", title=None, axis=EIXO_REAIS),
        color=alt.Color("conta:N", scale=alt.Scale(domain=nomes, range=cores[:len(nomes)]),
                        legend=alt.Legend(title=None, orient="top")),
        tooltip=[alt.Tooltip("rotulo:N", title="Fim de"), alt.Tooltip("conta:N", title="Conta"),
                 alt.Tooltip("saldo_txt:N", title="Saldo")])
    return (base.mark_line(strokeWidth=2) + base.mark_point(size=70, filled=True, stroke=cor_fundo, strokeWidth=2)
            ).properties(height=240)


# ---------------- 6. PIX e pessoas ----------------
def dados_pix(df_pessoas, limite=8):
    """df com colunas pessoa, tipo, valor. Recebido à direita (+), enviado à esquerda (-)."""
    if df_pessoas.empty:
        return pd.DataFrame(columns=["pessoa", "lado", "valor", "total"])
    g = df_pessoas.assign(rec=df_pessoas["valor"].where(df_pessoas["tipo"] == "entrada", 0.0),
                          env=df_pessoas["valor"].where(df_pessoas["tipo"] == "saida", 0.0)) \
        .groupby("pessoa").agg(rec=("rec", "sum"), env=("env", "sum"), n=("valor", "size"))
    g["total"] = g["rec"] + g["env"]
    g = g.sort_values("total", ascending=False).head(limite)
    linhas = []
    for p, r in g.iterrows():
        if r["rec"]:
            linhas.append({"pessoa": p, "lado": "Recebido", "valor": float(r["rec"]), "total": r["total"], "n": r["n"]})
        if r["env"]:
            linhas.append({"pessoa": p, "lado": "Enviado", "valor": -float(r["env"]), "total": r["total"], "n": r["n"]})
    return pd.DataFrame(linhas)


def grafico_pix(d, cor_texto):
    d = d.copy()
    d["valor_txt"] = d["valor"].abs().map(brl)
    d["curto"] = d["valor"].abs().map(curto)
    ordem = list(dict.fromkeys(d.sort_values("total", ascending=False)["pessoa"]))
    base = alt.Chart(d).encode(y=alt.Y("pessoa:N", sort=ordem, title=None, axis=alt.Axis(labelLimit=180)))
    barras = base.mark_bar(cornerRadius=4, height=18).encode(
        x=alt.X("valor:Q", title=None, axis=alt.Axis(labelExpr="replace(format(abs(datum.value), ',.0f'), ',', '.')")),
        color=alt.Color("lado:N", scale=alt.Scale(domain=["Recebido", "Enviado"], range=[AZUL, LARANJA]),
                        legend=alt.Legend(title=None, orient="top")),
        tooltip=[alt.Tooltip("pessoa:N", title="Pessoa"), alt.Tooltip("lado:N", title=" "),
                 alt.Tooltip("valor_txt:N", title="Valor")])
    texto = base.mark_text(color=cor_texto, fontSize=11, dx=alt.expr("datum.valor >= 0 ? 6 : -6"),
                           align=alt.expr("datum.valor >= 0 ? 'left' : 'right'")).encode(x="valor:Q", text="curto:N")
    zero = alt.Chart(pd.DataFrame({"x": [0]})).mark_rule(color=CINZA).encode(x="x:Q")
    return alt.layer(zero, barras, texto).properties(height=alt.Step(36))


# ---------------- 7. Metas no tempo ----------------
def dados_meta(meta, lancamentos, hoje):
    """Juntado no fim de cada mês (desde a criação) e o caminho até o alvo no prazo."""
    criada = insights._data(meta.get("criada")) or hoje
    prazo = insights._data(meta.get("prazo"))
    inicial = float(meta.get("inicial") or 0)
    alvo = float(meta["alvo"])
    pontos = []
    a, m = criada.year, criada.month
    while (a, m) <= (hoje.year, hoje.month):
        fim = date(a, m, calendar.monthrange(a, m)[1])
        juntado = inicial
        if meta.get("usar_poupanca"):
            juntado += insights.parte_meta(meta) * sum(float(l["valor"]) for l in lancamentos
                           if l["tipo"] == "saida" and l["categoria"] in insights.CATEGORIAS_POUPANCA
                           and criada <= insights._data(l["data"]) <= min(fim, hoje))
        pontos.append({"data": pd.Timestamp(min(fim, hoje)), "valor": juntado, "serie": "Juntado"})
        a, m = (a + 1, 1) if m == 12 else (a, m + 1)
    if prazo and prazo > criada and inicial < alvo:
        pontos.append({"data": pd.Timestamp(criada), "valor": inicial, "serie": "Caminho até a meta"})
        pontos.append({"data": pd.Timestamp(prazo), "valor": alvo, "serie": "Caminho até a meta"})
    d = pd.DataFrame(pontos, columns=["data", "valor", "serie"])
    d["valor_txt"] = d["valor"].map(brl)
    return d


def grafico_meta(d, alvo, cor_texto, cor_fundo):
    series = ["Juntado", "Caminho até a meta"]
    base = alt.Chart(d).encode(
        x=alt.X("data:T", title=None, axis=alt.Axis(labelExpr=MES_PT, labelAngle=0, grid=False, tickCount="month")),
        y=alt.Y("valor:Q", title=None, axis=EIXO_REAIS, scale=alt.Scale(domainMax=alvo, clamp=True)),
        color=alt.Color("serie:N", scale=alt.Scale(domain=series, range=[VERDE, CINZA]),
                        legend=alt.Legend(title=None, orient="top")),
        strokeDash=alt.condition("datum.serie == 'Juntado'", alt.value([1, 0]), alt.value([5, 4])),
        tooltip=[alt.Tooltip("data:T", title="Data", format="%d/%m/%Y"), alt.Tooltip("serie:N", title=" "),
                 alt.Tooltip("valor_txt:N", title="Valor")])
    linha = base.mark_line(strokeWidth=2)
    pontos = alt.Chart(d[d["serie"] == "Juntado"]).mark_point(size=60, filled=True, color=VERDE, stroke=cor_fundo,
                                                              strokeWidth=2).encode(
        x="data:T", y="valor:Q", tooltip=[alt.Tooltip("data:T", title="Fim de", format="%m/%Y"),
                                          alt.Tooltip("valor_txt:N", title="Juntado")])
    meta = alt.Chart(pd.DataFrame({"y": [alvo], "t": [f"meta {curto(alvo)}"]})).encode(y="y:Q")
    return alt.layer(linha, pontos, meta.mark_rule(color=cor_texto, strokeDash=[2, 3], strokeWidth=1),
                     meta.mark_text(align="left", x=4, dy=-6, color=cor_texto, fontSize=11).encode(text="t:N")
                     ).properties(height=200)


# ---------- Calculadora: saldo x contas do mês ----------
def resumo_calculadora(itens):
    """Soma o saldo e as contas cadastrados. Sobra > 0 = sobrou; < 0 = faltou."""
    saldo = round(sum(i["valor"] for i in itens if i["tipo"] == "saldo"), 2)
    contas = round(sum(i["valor"] for i in itens if i["tipo"] == "conta"), 2)
    destinos = round(sum(i["valor"] for i in itens if i["tipo"] == "destino"), 2)
    sobra = round(saldo - contas, 2)
    return {"saldo": saldo, "contas": contas, "sobra": sobra,
            "pct_contas": contas / saldo if saldo else None,
            "destinos": destinos, "livre": round(max(sobra, 0) - destinos, 2)}


def dados_calculadora(itens):
    """Fatias da pizza. Se sobrou: uma fatia por conta (laranja) + a sobra (verde).
    Se faltou: a parte que o saldo cobre (azul) + o que falta (vermelho)."""
    r = resumo_calculadora(itens)
    if r["saldo"] <= 0 and r["contas"] <= 0:
        return pd.DataFrame(columns=["fatia", "grupo", "valor", "valor_txt", "pct_txt", "ordem"])
    linhas = []
    if r["sobra"] >= 0:
        base = r["saldo"]
        for i in sorted((i for i in itens if i["tipo"] == "conta"), key=lambda i: -i["valor"]):
            linhas.append((i["nome"], "Contas do mês", i["valor"]))
        if r["sobra"] > 0:
            linhas.append(("Sobra", "Sobra", r["sobra"]))
    else:
        base = r["contas"]
        if r["saldo"] > 0:
            linhas.append(("Saldo cobre", "Saldo cobre", r["saldo"]))
        linhas.append(("Falta", "Falta", -r["sobra"]))
    d = pd.DataFrame(linhas, columns=["fatia", "grupo", "valor"])
    d["valor_txt"] = d["valor"].map(brl)
    d["pct_txt"] = (d["valor"] / base * 100).map(lambda v: "<1%" if v < 1 else f"{v:.0f}%")
    d["ordem"] = range(len(d))
    return d


CORES_CALC = {"Contas do mês": LARANJA, "Sobra": VERDE, "Saldo cobre": AZUL, "Falta": VERMELHO}


def grafico_calculadora(d, cor_texto, cor_fundo):
    grupos = [g for g in CORES_CALC if g in set(d["grupo"])]
    legenda = {g: f"{g} · {brl(d.loc[d['grupo'] == g, 'valor'].sum())}" for g in grupos}
    d = d.assign(legenda=d["grupo"].map(legenda))
    rotulos = [legenda[g] for g in grupos]
    pizza = alt.Chart(d).mark_arc(outerRadius=130, stroke=cor_fundo, strokeWidth=2).encode(
        theta=alt.Theta("valor:Q", stack=True),
        order=alt.Order("ordem:Q"),
        color=alt.Color("legenda:N", sort=rotulos, scale=alt.Scale(domain=rotulos, range=[CORES_CALC[g] for g in grupos]),
                        legend=alt.Legend(title=None, orient="bottom", direction="vertical", labelFontSize=13,
                                          symbolType="circle", symbolSize=160, labelLimit=0, labelColor=cor_texto)),
        tooltip=[alt.Tooltip("fatia:N", title="Item"), alt.Tooltip("valor_txt:N", title="Valor"),
                 alt.Tooltip("pct_txt:N", title="Do total")],
    )
    return pizza.properties(height=2 * 130 + 40 + 26 * len(grupos), padding={"top": 8, "bottom": 8})


CORES_SOBRA = {"Reserva": VERDE, "Gasto extra": LARANJA, "Ainda livre": CINZA, "Passou da sobra": VERMELHO}


def dados_destinos(itens):
    """Como a sobra está sendo dividida: uma fatia por destino (reserva = verde, gasto extra = laranja)
    + o que ainda está livre (cinza). Se os destinos passam da sobra, a parte que passou fica vermelha."""
    r = resumo_calculadora(itens)
    destinos = sorted((i for i in itens if i["tipo"] == "destino"),
                      key=lambda i: (i.get("grupo") != "Reserva", -i["valor"]))
    if not destinos and r["sobra"] <= 0:
        return pd.DataFrame(columns=["fatia", "grupo", "valor", "valor_txt", "pct_txt", "ordem"])
    linhas = [(i["nome"], i.get("grupo") or "Reserva", i["valor"]) for i in destinos]
    if r["livre"] > 0:
        linhas.append(("Ainda livre", "Ainda livre", r["livre"]))
    elif r["livre"] < 0:
        linhas.append(("Passou da sobra", "Passou da sobra", -r["livre"]))
    d = pd.DataFrame(linhas, columns=["fatia", "grupo", "valor"])
    base = max(r["sobra"], r["destinos"]) or 1
    d["valor_txt"] = d["valor"].map(brl)
    d["pct_txt"] = (d["valor"] / base * 100).map(lambda v: "<1%" if v < 1 else f"{v:.0f}%")
    d["ordem"] = range(len(d))
    return d


def grafico_destinos(d, cor_texto, cor_fundo):
    """Pizza da sobra. 'Passou da sobra' não vira fatia: o app avisa em texto."""
    fatias = d[d["grupo"] != "Passou da sobra"]
    grupos = [g for g in CORES_SOBRA if g in set(fatias["grupo"])]
    legenda = {g: f"{g} · {brl(d.loc[d['grupo'] == g, 'valor'].sum())}" for g in grupos}
    rotulos = [legenda[g] for g in grupos]
    fatias = fatias.assign(legenda=fatias["grupo"].map(legenda))
    pizza = alt.Chart(fatias).mark_arc(outerRadius=130, stroke=cor_fundo, strokeWidth=2).encode(
        theta=alt.Theta("valor:Q", stack=True),
        order=alt.Order("ordem:Q"),
        color=alt.Color("legenda:N", sort=rotulos,
                        scale=alt.Scale(domain=rotulos, range=[CORES_SOBRA[g] for g in grupos]),
                        legend=alt.Legend(title=None, orient="bottom", direction="vertical", labelFontSize=13,
                                          symbolType="circle", symbolSize=160, labelLimit=0, labelColor=cor_texto)),
        tooltip=[alt.Tooltip("fatia:N", title="Destino"), alt.Tooltip("valor_txt:N", title="Valor"),
                 alt.Tooltip("pct_txt:N", title="Da sobra")],
    )
    return pizza.properties(height=2 * 130 + 40 + 26 * len(grupos), padding={"top": 8, "bottom": 8})


def inteiro(v):
    """1234,5 -> "1.235", sem centavos, com o sinal de menos de verdade."""
    return ("−" if round(v) < 0 else "") + f"{abs(round(v)):,}".replace(",", ".")


def grafico_simulador(meses, sem, com, escuro=False):
    """Saldo no fim de cada mês, sem a compra (tracejado cinza) e com ela (azul)."""
    d = pd.DataFrame([{"mes": m, "Saldo": v, "linha": nome}
                      for nome, valores in (("sem a compra", sem), ("com a compra", com))
                      for m, v in zip(meses, valores)])
    nomes = ["sem a compra", "com a compra"]
    base = alt.Chart(d).encode(
        x=alt.X("mes:N", sort=meses, title=None, axis=alt.Axis(labelAngle=0)),
        y=alt.Y("Saldo:Q", title=None, axis=alt.Axis(format=",.0f")),
        color=alt.Color("linha:N", title=None, scale=alt.Scale(domain=nomes, range=[CINZA, "#257de0"]),
                        legend=alt.Legend(orient="top")),
        tooltip=["mes:N", "linha:N", alt.Tooltip("Saldo:Q", format=",.2f")])
    linhas = base.mark_line(strokeWidth=3, point=True).encode(
        strokeDash=alt.StrokeDash("linha:N", legend=None, scale=alt.Scale(domain=nomes, range=[[7, 5], [1, 0]])))
    zero = alt.Chart(pd.DataFrame({"y": [0]})).mark_rule(color="#e5534b" if escuro else "#c0392b").encode(y="y:Q")
    return (zero + linhas).properties(height=260)
