"""Cálculos do painel: totais por mês/ano/categoria e variações percentuais."""
import pandas as pd

MESES_CURTOS = ["jan", "fev", "mar", "abr", "mai", "jun",
                "jul", "ago", "set", "out", "nov", "dez"]


CARTAO = "Cartão de crédito"


def com_faturas(lancamentos, faturas, itens_fatura):
    """Lançamentos do jeito que o app inteiro conta os gastos: no mês em que há fatura importada, o pagamento
    do cartão ("Cartão de crédito") sai e entram as compras de dentro da fatura, cada uma na sua categoria,
    no dia do vencimento. Assim Resumo, Painel, Orçamento, Insights e relatório mostram os mesmos números."""
    meses = {(int(f["vencimento"][:4]), int(f["vencimento"][5:7])) for f in faturas}
    saida = []
    for l in lancamentos:
        d = str(l["data"])[:10]
        if l["tipo"] == "saida" and l["categoria"] == CARTAO and (int(d[:4]), int(d[5:7])) in meses:
            continue
        saida.append(l)
    for i in itens_fatura:
        saida.append({"data": str(i["vencimento"])[:10], "descricao": i["descricao"], "valor": float(i["valor"]),
                      "tipo": "saida", "categoria": i["categoria"], "forma": "Cartão", "pessoa": "",
                      "interna": 0, "origem": "cartão"})
    return saida


def para_dataframe(lancamentos):
    lancamentos = [l for l in lancamentos if not l.get("interna")]  # transferências entre contas próprias
    df = pd.DataFrame(lancamentos, columns=["data", "descricao", "valor", "tipo", "categoria", "forma", "pessoa"])
    if df.empty:
        return df.assign(ano=pd.Series(dtype=int), mes=pd.Series(dtype=int))
    df["data"] = pd.to_datetime(df["data"])
    df["ano"] = df["data"].dt.year
    df["mes"] = df["data"].dt.month
    return df


def variacao(atual, anterior):
    """Variação % de anterior para atual. None quando não há base de comparação."""
    if anterior is None or anterior == 0:
        return None
    return (atual - anterior) / abs(anterior) * 100


def mes_anterior(ano, mes):
    return (ano - 1, 12) if mes == 1 else (ano, mes - 1)


def totais(df, ano, mes=None):
    sel = df[df["ano"] == ano]
    if mes:
        sel = sel[sel["mes"] == mes]
    entradas = sel.loc[sel["tipo"] == "entrada", "valor"].sum()
    saidas = sel.loc[sel["tipo"] == "saida", "valor"].sum()
    return {"entradas": float(entradas), "saidas": float(saidas),
            "saldo": float(entradas - saidas), "tem_dados": not sel.empty}


def serie_mensal(df, ano_fim, mes_fim, meses=12):
    """Entradas, saídas e saldo dos últimos `meses` meses até (ano_fim, mes_fim)."""
    linhas = []
    a, m = ano_fim, mes_fim
    for _ in range(meses):
        t = totais(df, a, m)
        linhas.append({"ano": a, "mes": m, "rotulo": f"{MESES_CURTOS[m - 1]}/{str(a)[2:]}",
                       "inicio": pd.Timestamp(a, m, 1), **t})
        a, m = mes_anterior(a, m)
    s = pd.DataFrame(linhas[::-1])
    # corta meses vazios do começo para o gráfico não ficar cheio de zeros
    primeiro = s.index[s["tem_dados"]].min() if s["tem_dados"].any() else len(s) - 1
    s = s.loc[primeiro:].reset_index(drop=True)
    s["var_saidas"] = [None] + [variacao(s["saidas"][i], s["saidas"][i - 1]) if s["tem_dados"][i - 1] else None
                                for i in range(1, len(s))]
    return s


def serie_anual(df):
    anos = sorted(df["ano"].unique()) if not df.empty else []
    linhas = []
    for a in anos:
        t = totais(df, int(a))
        meses_com_dados = df[df["ano"] == a]["mes"].nunique()
        linhas.append({"ano": int(a), "meses": meses_com_dados, **t,
                       "media_saidas": t["saidas"] / meses_com_dados if meses_com_dados else 0})
    s = pd.DataFrame(linhas, columns=["ano", "meses", "entradas", "saidas", "saldo", "tem_dados", "media_saidas"])
    s["var_saidas"] = [None] + [variacao(s["saidas"][i], s["saidas"][i - 1]) for i in range(1, len(s))]
    s["var_media_saidas"] = [None] + [variacao(s["media_saidas"][i], s["media_saidas"][i - 1])
                                      for i in range(1, len(s))]
    return s


def despesas_por_categoria(df, ano, mes):
    """Despesas por categoria no mês, com o mês anterior e o mesmo mês do ano anterior."""
    def soma(a, m):
        sel = df[(df["ano"] == a) & (df["mes"] == m) & (df["tipo"] == "saida")]
        return sel.groupby("categoria")["valor"].sum()

    atual = soma(ano, mes)
    ant = soma(*mes_anterior(ano, mes))
    ano_ant = soma(ano - 1, mes)
    cats = sorted(set(atual.index) | set(ant.index))
    linhas = []
    for c in cats:
        v, va, vy = float(atual.get(c, 0)), float(ant.get(c, 0)), float(ano_ant.get(c, 0))
        linhas.append({"categoria": c, "atual": v, "mes_anterior": va, "ano_anterior": vy,
                       "var_mes": variacao(v, va) if va else None,
                       "var_ano": variacao(v, vy) if vy else None})
    out = pd.DataFrame(linhas, columns=["categoria", "atual", "mes_anterior", "ano_anterior", "var_mes", "var_ano"])
    total = out["atual"].sum()
    out["participacao"] = out["atual"] / total * 100 if total else 0
    return out.sort_values("atual", ascending=False).reset_index(drop=True)
