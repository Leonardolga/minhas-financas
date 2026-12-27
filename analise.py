"""Cálculos do painel: totais por mês/ano/categoria e variações percentuais."""
import re
import unicodedata
from datetime import date

import pandas as pd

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


def _emissores_citados(descricao):
    desc = "".join(c for c in unicodedata.normalize("NFD", descricao or "") if not unicodedata.combining(c)).upper()
    return {nome for nome, padrao in EMISSORES.items() if re.search(padrao, desc)}


def _valor_igual(valor, faturas):
    return any(abs(float(valor) - float(f.get(t) or 0)) < 0.01
               for f in faturas for t in ("total_fatura", "total_lancamentos"))


def _alvo(f):
    """Quanto se espera pagar: o boleto, ou o gasto quando o boleto veio menor (pago antes de fechar)."""
    return max(float(f.get("total_fatura") or 0), float(f.get("total_lancamentos") or 0))


def pagamento_coberto(descricao, valor, faturas):
    """Este pagamento, sozinho, pode ser de uma das `faturas`? Sim com o valor da fatura ou citando o emissor dela.
    Sem dizer de que cartão é, só se for pelo menos metade da fatura: menos que isso é de outro cartão."""
    if _valor_igual(valor, faturas):
        return True
    citados = _emissores_citados(descricao)
    if citados:
        return any(f.get("banco") in citados for f in faturas)
    return any(float(valor) >= _alvo(f) / 2 - 0.01 for f in faturas)


def pagamentos_cobertos(pagamentos, faturas):
    """pagamentos: [(valor, descrição)] de cartão no mês. Devolve as posições dos que são das `faturas` importadas
    (esses saem da conta, para não somar em dobro). O pagamento de OUTRO cartão continua valendo, mesmo quando o
    extrato não diz o banco: depois que a fatura já está paga, o que vier a mais sem nome não é dela."""
    total = sum(_alvo(f) for f in faturas)
    cobertos, pago = set(), 0.0

    def cobrir(n):
        nonlocal pago
        cobertos.add(n)
        pago += float(pagamentos[n][0])

    sem_nome = []
    for n, (valor, descricao) in enumerate(pagamentos):
        citados = _emissores_citados(descricao)
        if _valor_igual(valor, faturas) or any(f.get("banco") in citados for f in faturas):
            cobrir(n)
        elif not citados:
            sem_nome.append(n)
    for n in sorted(sem_nome, key=lambda n: -float(pagamentos[n][0])):
        valor, falta = float(pagamentos[n][0]), total - pago
        if total <= 0 or falta > 0.01 and valor <= falta * 1.1 and (valor >= total / 2 - 0.01 or pago > 0):
            cobrir(n)
    return cobertos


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


def datas_de_pagamento(faturas, lancamentos, folga=20):
    """{id da fatura: dia do pagamento}. Procura no extrato o pagamento de cartão daquela fatura, até `folga` dias
    antes ou depois do vencimento: primeiro o de mesmo valor, depois o mais perto do vencimento. Cada pagamento
    vale para uma fatura só."""
    pagos = [(date.fromisoformat(str(l["data"])[:10]), float(l["valor"]), l["descricao"], n)
             for n, l in enumerate(lancamentos) if l["tipo"] == "saida" and l["categoria"] == CARTAO]
    candidatos = []
    for f in faturas:
        venc = date.fromisoformat(str(f["vencimento"])[:10])
        for dia, valor, desc, n in pagos:
            if abs((dia - venc).days) <= folga and pagamento_coberto(desc, valor, [f]):
                igual = any(abs(valor - float(f.get(t) or 0)) < 0.01 for t in ("total_fatura", "total_lancamentos"))
                candidatos.append((not igual, abs((dia - venc).days), f["id"], n, dia))
    datas, usados = {}, set()
    for _, _, fid, n, dia in sorted(candidatos):
        if fid not in datas and n not in usados:
            datas[fid] = dia.isoformat()
            usados.add(n)
    return datas


def posicoes_cobertas(lancamentos, faturas_do_mes):
    """Quais lançamentos são pagamento de fatura importada. faturas_do_mes: {(ano, mês): [faturas pagas nele]}."""
    por_mes = {}
    for n, l in enumerate(lancamentos):
        if l["tipo"] == "saida" and l["categoria"] == CARTAO and not l.get("interna"):
            d = str(l["data"])[:10]
            por_mes.setdefault((int(d[:4]), int(d[5:7])), []).append(n)
    fora = set()
    for mes, posicoes in por_mes.items():
        if mes in faturas_do_mes:
            achados = pagamentos_cobertos([(lancamentos[n]["valor"], lancamentos[n]["descricao"]) for n in posicoes],
                                          faturas_do_mes[mes])
            fora |= {posicoes[i] for i in achados}
    return fora


def com_faturas(lancamentos, faturas, itens_fatura):
    """Lançamentos do jeito que o app inteiro conta os gastos: o pagamento do cartão ("Cartão de crédito") sai e
    entram as compras de dentro da fatura, cada uma na sua categoria, no mês em que a fatura vence (ou no do pagamento, se paga antes: conta_em). Assim Resumo,
    Painel, Orçamento, Insights e relatório mostram os mesmos números."""
    meses = {}
    for f in faturas:
        meses.setdefault(mes_do_pagamento(f), []).append(f)
    fora = posicoes_cobertas(lancamentos, meses)
    saida = [l for n, l in enumerate(lancamentos) if n not in fora]
    for i in itens_fatura:
        saida.append({"data": conta_em(i), "descricao": i["descricao"], "valor": float(i["valor"]),
                      "tipo": "saida", "categoria": i["categoria"], "forma": "Cartão", "pessoa": "",
                      "interna": 0, "origem": "cartão"})
    return saida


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
