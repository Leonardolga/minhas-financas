"""Cálculos do painel: totais por mês/ano/categoria e variações percentuais."""
import re
import unicodedata
from datetime import date

import pandas as pd

from importador import normalizar

MESES_CURTOS = ["jan", "fev", "mar", "abr", "mai", "jun",
                "jul", "ago", "set", "out", "nov", "dez"]


CARTAO = "Cartão de crédito"


# como cada emissor de cartão aparece na descrição do pagamento, no extrato
EMISSORES = {
    "Itaú": r"\bITAU|CREDICARD", "Nubank": r"NUBANK|\bNU PAG", "Porto": r"PORTOSEG|PORTO SEG|PORTO BANK",
    "Santander": r"SANTANDER", "Bradesco": r"BRADESC", "Caixa": r"\bCAIXA\b", "Banco do Brasil": r"OUROCARD|BANCO DO BRASIL",
    "Inter": r"BANCO INTER\b", "C6 Bank": r"\bC6\b", "XP": r"\bXP\b", "BTG": r"\bBTG\b", "Sicoob": r"SICOOB",
    "Sicredi": r"SICREDI", "Mercado Pago": r"MERCADO ?PAGO", "PicPay": r"PICPAY", "Neon": r"\bNEON\b", "Pan": r"BANCO PAN\b",
}


def emissores_citados(descricao):
    desc = "".join(c for c in unicodedata.normalize("NFD", descricao or "") if not unicodedata.combining(c)).upper()
    return {nome for nome, padrao in EMISSORES.items() if re.search(padrao, desc)}


def _valor_igual(valor, faturas):
    return any(abs(float(valor) - float(f.get(t) or 0)) < 0.01
               for f in faturas for t in ("total_fatura", "total_lancamentos"))


def _alvo(f):
    """Quanto se espera pagar: o boleto, ou o gasto quando o boleto veio menor (pago antes de fechar)."""
    return max(float(f.get("total_fatura") or 0), float(f.get("total_lancamentos") or 0))


def casar(faturas, pagamentos, folga=20):
    """{posição do pagamento: id da fatura que ele paga}. pagamentos: [(dia, valor, descrição)] de cartão no extrato;
    dia None = sem conferir a data. Vale o pagamento a até `folga` dias do vencimento ou no mesmo mês dele. Na ordem:
    1º o de mesmo valor; 2º o que diz o banco da fatura; 3º o que não diz banco nenhum, se couber no que ainda falta
    e for pelo menos metade (ou completar outro). O que sobrar é de OUTRO cartão e continua nos gastos."""
    venc = {f["id"]: date.fromisoformat(str(f["vencimento"])[:10]) if f.get("vencimento") else None for f in faturas}
    pago = {f["id"]: 0.0 for f in faturas}
    feito = {}

    def dist(f, n):
        dia = pagamentos[n][0]
        return abs((dia - venc[f["id"]]).days) if dia and venc[f["id"]] else 0

    def perto(f, n):
        dia, v = pagamentos[n][0], venc[f["id"]]
        return dist(f, n) <= folga or (dia.year, dia.month) == (v.year, v.month)

    def dar(n, f):
        feito[n] = f["id"]
        pago[f["id"]] += float(pagamentos[n][1])

    citados = [emissores_citados(desc) for _, _, desc in pagamentos]
    iguais = sorted((bool(citados[n]) and f.get("banco") not in citados[n], dist(f, n), f["id"], n, i)
                    for i, f in enumerate(faturas) for n, (_, valor, _d) in enumerate(pagamentos)
                    if _valor_igual(valor, [f]) and perto(f, n))
    for *_, fid, n, i in iguais:
        if n not in feito and pago[fid] == 0:
            dar(n, faturas[i])

    def falta(f):
        return _alvo(f) - pago[f["id"]]

    def cabe(n, f):
        valor = float(pagamentos[n][1])
        if citados[n]:
            return f.get("banco") in citados[n]
        return _alvo(f) <= 0 or falta(f) > 0.01 and valor <= falta(f) * 1.1 and (
            valor >= _alvo(f) / 2 - 0.01 or pago[f["id"]] > 0)

    def ordem(par):  # quem diz o banco; depois o valor que fecha a fatura, o dia mais perto e o maior pagamento
        n, f = par
        valor = float(pagamentos[n][1])
        sobra = abs(valor - falta(f))
        return (not citados[n], sobra > 0.1 * max(falta(f), 0), dist(f, n), sobra, -valor, n, f["id"])

    while True:  # um de cada vez: o que falta em cada fatura muda a cada pagamento
        pares = [(n, f) for n in range(len(pagamentos)) if n not in feito
                 for f in faturas if perto(f, n) and cabe(n, f)]
        if not pares:
            return feito
        dar(*min(pares, key=ordem))


def pagamentos_cobertos(pagamentos, faturas):
    """pagamentos: [(valor, descrição)]. Posições dos que são das `faturas` (sem conferir datas)."""
    return set(casar(faturas, [(None, v, d) for v, d in pagamentos]))


def conta_em(f):
    """Dia em que as compras da fatura entram nas contas: o do vencimento, como no app do banco. Paga num mês
    anterior ao do vencimento, o dia do pagamento: o dinheiro já saiu lá."""
    venc = str(f["vencimento"])[:10]
    pago = str(f.get("pago_em") or "")[:10]
    return pago if pago and pago[:7] < venc[:7] else venc


def mes_do_pagamento(f):
    """(ano, mês) em que o pagamento desta fatura está no extrato (sem pagamento ainda, o do vencimento):
    é de lá que o lançamento "Cartão de crédito" sai, para não contar em dobro com as compras."""
    d = str(f.get("pago_em") or f["vencimento"])
    return int(d[:4]), int(d[5:7])


def casar_extrato(faturas, lancamentos, folga=20):
    """{posição em `lancamentos`: id da fatura que aquele pagamento de cartão paga}."""
    posicoes = [n for n, l in enumerate(lancamentos)
                if l["tipo"] == "saida" and l["categoria"] == CARTAO and not l.get("interna")]
    feito = casar(faturas, [(date.fromisoformat(str(lancamentos[n]["data"])[:10]), float(lancamentos[n]["valor"]),
                             lancamentos[n]["descricao"]) for n in posicoes], folga)
    return {posicoes[i]: fid for i, fid in feito.items()}


def datas_de_pagamento(faturas, lancamentos, folga=20):
    """{id da fatura: dia do pagamento}; paga em partes, o dia da maior."""
    maiores = {}
    for n, fid in casar_extrato(faturas, lancamentos, folga).items():
        l = lancamentos[n]
        if fid not in maiores or float(l["valor"]) > maiores[fid][0]:
            maiores[fid] = (float(l["valor"]), str(l["data"])[:10])
    return {fid: dia for fid, (_, dia) in maiores.items()}


def posicoes_cobertas(lancamentos, faturas):
    """Quais lançamentos são pagamento de fatura importada. Quem já casou com o extrato inteiro (db.listar_faturas)
    manda os ids em "pagamentos": assim olhar um mês só não muda a resposta."""
    if faturas and all("pagamentos" in f for f in faturas):
        ids = {i for f in faturas for i in f["pagamentos"]}
        return {n for n, l in enumerate(lancamentos) if l.get("id") in ids}
    return set(casar_extrato(faturas, lancamentos))


_RE_ESTORNO = re.compile(r"ESTORN|REEMBOLS|DEVOLU|DEVOLVID", re.I)
# palavras que não dizem de quem foi a compra
_GENERICAS = {"PIX", "COMPRA", "ENVIADO", "RECEBIDO", "TRANSFERENCIA", "DEBITO", "CARTAO", "PAGAMENTO", "PARA"}


def _quem(descricao):
    return {p for p in normalizar(descricao).split()
            if len(p) >= 4 and p not in _GENERICAS and not _RE_ESTORNO.search(p)}


def abater_estornos(lancamentos):
    """O dinheiro que voltou de uma compra do mesmo mês abate a compra, em vez de contar como entrada (e a compra
    continuar inteira como saída). Sem uma compra que combine, fica como veio. Não muda a lista recebida."""
    novos = {}  # posição -> valor que sobrou (0 = sai da lista)
    for n, e in enumerate(lancamentos):
        if e["tipo"] != "entrada" or e.get("interna") or not _RE_ESTORNO.search(normalizar(e["descricao"])):
            continue
        valor, mes, quem = float(e["valor"]), str(e["data"])[:7], _quem(e["descricao"])
        candidatas = [(m, c) for m, c in enumerate(lancamentos)
                      if c["tipo"] == "saida" and not c.get("interna") and str(c["data"])[:7] == mes
                      and novos.get(m, float(c["valor"])) >= valor - 0.005 and quem & _quem(c["descricao"])]
        if not candidatas:
            continue
        m, c = max(candidatas, key=lambda x: (abs(float(x[1]["valor"]) - valor) < 0.005, str(x[1]["data"])))
        novos[m] = round(novos.get(m, float(c["valor"])) - valor, 2)
        novos[n] = 0
    return [{**l, "valor": novos[n]} if n in novos else l
            for n, l in enumerate(lancamentos) if novos.get(n) != 0]


def com_faturas(lancamentos, faturas, itens_fatura):
    """Lançamentos do jeito que o app inteiro conta os gastos: o pagamento do cartão ("Cartão de crédito") sai e
    entram as compras de dentro da fatura, cada uma na sua categoria, no mês em que a fatura vence (ou no do pagamento, se paga antes: conta_em). Assim Resumo,
    Painel, Orçamento, Insights e relatório mostram os mesmos números."""
    fora = posicoes_cobertas(lancamentos, faturas)
    saida = [l for n, l in enumerate(lancamentos) if n not in fora]
    for i in itens_fatura:
        saida.append({"data": conta_em(i), "descricao": i["descricao"], "valor": float(i["valor"]),
                      "tipo": "saida", "categoria": i["categoria"], "forma": "Cartão", "pessoa": "",
                      "interna": 0, "origem": "cartão"})
    return abater_estornos(saida)


SEM_FATURA = "Pagamento sem fatura importada"


def cartao_junto(por_categoria, itens):
    """A visão "cartão junto" do gráfico do mês. por_categoria: {categoria: gasto}, já com as compras do cartão em cada
    categoria; itens: [(categoria, valor)] das compras de fatura do mês. Devolve (junto, dentro), do maior para o menor:
    junto tem o cartão numa fatia só; dentro é o que há nela (vazio quando o mês não tem fatura)."""
    no_cartao = {}
    for categoria, valor in itens:
        no_cartao[categoria] = no_cartao.get(categoria, 0.0) + float(valor)

    def ordenar(valores):
        return sorted(((c, round(float(v), 2)) for c, v in valores.items() if v > 0.005), key=lambda x: -x[1])

    if not no_cartao:
        return ordenar(por_categoria), []
    junto = {c: float(v) - no_cartao.get(c, 0.0) for c, v in por_categoria.items() if c != CARTAO}
    avulso = float(por_categoria.get(CARTAO, 0.0)) - no_cartao.get(CARTAO, 0.0)  # pagamento de outro cartão
    junto[CARTAO] = sum(no_cartao.values()) + avulso
    dentro = dict(no_cartao)
    if avulso > 0.005:
        dentro[SEM_FATURA] = avulso
    return ordenar(junto), ordenar(dentro)


def pagas_adiantadas(faturas, ano, mes):
    """Faturas que vencem depois, mas foram pagas neste mês e por isso contaram nele."""
    chave = f"{ano:04d}-{mes:02d}"
    return [f for f in faturas if str(f["conta_em"])[:7] == chave and str(f["vencimento"])[:7] != chave]


def situacao_fatura(f, ano, mes):
    """(texto, conta neste mês?) de uma fatura no quadro do Início."""
    conta = str(f["conta_em"])[:7]
    aqui = conta == f"{ano:04d}-{mes:02d}"
    pago = str(f.get("pago_em") or "")[:10]
    antes = f"✓ Paga em {pago[8:10]}/{pago[5:7]}" if pago else "Sem pagamento no extrato"
    nomes = "janeiro fevereiro março abril maio junho julho agosto setembro outubro novembro dezembro".split()
    return f"{antes} · " + ("conta neste mês" if aqui else f"contou em {nomes[int(conta[5:7]) - 1]}"), aqui


def nota_do_cartao(faturas):
    """O recado da aba do cartão: em que mês os gastos destas faturas entraram."""
    antes = [f for f in faturas if str(f["conta_em"])[:7] != str(f["vencimento"])[:7]]
    meses = ("janeiro fevereiro março abril maio junho julho agosto setembro outubro novembro dezembro").split()
    if not antes:
        return ("Estes gastos já entram no total do mês, cada um na sua categoria. "
                "Aqui você vê o que tem dentro da fatura.")
    dia = str(antes[0]["pago_em"])[:10]
    quais = "estes gastos" if len(antes) == len(faturas) else "parte destes gastos"
    contaram = "contaram" if len(antes) == len(faturas) else "contou"
    return (f"Paga em {dia[8:10]}/{dia[5:7]}, antes do mês do vencimento: {quais} {contaram} em "
            f"{meses[int(dia[5:7]) - 1]}, não neste mês. Aqui você vê o que tem dentro da fatura.")


def para_dataframe(lancamentos):
    lancamentos = [l for l in lancamentos if not l.get("interna")]  # transferências entre contas próprias
    df = pd.DataFrame(lancamentos, columns=["data", "descricao", "valor", "tipo", "categoria", "forma", "pessoa"])
    if df.empty:
        return df.assign(ano=pd.Series(dtype=int), mes=pd.Series(dtype=int))
    df["data"] = pd.to_datetime(df["data"])
    df["ano"] = df["data"].dt.year
    df["mes"] = df["data"].dt.month
    return df


def resumo_investimentos(lancamentos, ano, mes):
    """Aplicado e resgatado no mês e no total importado (categorias Aplicação e Resgate). None se nunca houve."""
    nomes = {"Aplicação": "aplicado", "Resgate": "resgatado"}
    r = {"aplicado": 0.0, "resgatado": 0.0, "aplicado_total": 0.0, "resgatado_total": 0.0}
    achou = False
    for l in lancamentos:
        chave = nomes.get(l["categoria"])
        if not chave:
            continue
        achou = True
        d = str(l["data"])[:10]
        r[chave + "_total"] += float(l["valor"])
        if (int(d[:4]), int(d[5:7])) == (ano, mes):
            r[chave] += float(l["valor"])
    return {k: round(v, 2) for k, v in r.items()} if achou else None


def variacao(atual, anterior):
    """Variação % de anterior para atual. None quando não há base de comparação."""
    if anterior is None or anterior == 0:
        return None
    return (atual - anterior) / abs(anterior) * 100


def comparacao_saldo(atual, anterior):
    """(valor, base, inverter) para comparar o saldo com o rótulo certo: com falta nos dois meses,
    compara o que faltou (cair é bom); nos outros casos compara o próprio saldo."""
    if atual < 0 and anterior < 0:
        return round(-atual, 2), round(-anterior, 2), True
    return atual, anterior, False


def mes_anterior(ano, mes):
    return (ano - 1, 12) if mes == 1 else (ano, mes - 1)


_MESES_NOMES = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho",
                "agosto", "setembro", "outubro", "novembro", "dezembro"]


def referente_a(f):
    """A fatura que vence num mês traz as compras do mês anterior."""
    venc = str(f["vencimento"])
    return "referente a " + _MESES_NOMES[mes_anterior(int(venc[:4]), int(venc[5:7]))[1] - 1]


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
