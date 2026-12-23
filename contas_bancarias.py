"""Visão por conta bancária: o que entrou, saiu e sobrou em cada conta, o saldo e no que foi gasto
(funções puras, testáveis sem Streamlit)."""
import calendar
from datetime import date

import pandas as pd

from calendario import _data, saldo_no_dia

SEM_CONTA = 0  # lançamentos digitados sem conta


def _da_conta(lancamentos, conta_id):
    if conta_id == SEM_CONTA:
        return [l for l in lancamentos if not l.get("conta_id")]
    return [l for l in lancamentos if l.get("conta_id") == conta_id]


def _no_mes(lancamentos, ano, mes):
    return [l for l in lancamentos if (_data(l).year, _data(l).month) == (ano, mes)]


def _mes_anterior(ano, mes):
    return (ano - 1, 12) if mes == 1 else (ano, mes - 1)


def _totais(lancs):
    normais = [l for l in lancs if not l.get("interna")]
    internas = [l for l in lancs if l.get("interna") and l.get("categoria") not in ("Aplicação", "Resgate")]
    ent = sum(float(l["valor"]) for l in normais if l["tipo"] == "entrada")
    sai = sum(float(l["valor"]) for l in normais if l["tipo"] == "saida")
    return {
        "entradas": round(ent, 2), "saidas": round(sai, 2), "sobra": round(ent - sai, 2),
        "enviado": round(sum(float(l["valor"]) for l in internas if l["tipo"] == "saida"), 2),
        "recebido": round(sum(float(l["valor"]) for l in internas if l["tipo"] == "entrada"), 2),
        "quantos": len(lancs),
    }


def resumo_contas(contas, lancamentos, ano, mes, hoje=None):
    """Uma linha por conta com entradas, saídas e sobra do mês (sem transferências entre as próprias
    contas), o mesmo do mês anterior, o que foi transferido entre contas e o saldo.
    Saldo: no fim do mês escolhido (ou hoje, se o mês ainda não acabou), calculado a partir do saldo do
    último extrato; None para conta sem saldo informado. Lançamentos sem conta viram a linha SEM_CONTA
    quando existem no mês."""
    hoje = hoje or date.today()
    fim = date(ano, mes, calendar.monthrange(ano, mes)[1])
    dia_saldo = min(fim, hoje) if (ano, mes) >= (hoje.year, hoje.month) else fim
    a_ant, m_ant = _mes_anterior(ano, mes)
    linhas = []
    for c in contas:
        dela = _da_conta(lancamentos, c["id"])
        saldo, _ = saldo_no_dia([c], dela, dia_saldo)
        linhas.append({"id": c["id"], "nome": c["nome"], "banco": c.get("banco") or "",
                       **_totais(_no_mes(dela, ano, mes)),
                       "anterior": _totais(_no_mes(dela, a_ant, m_ant)),
                       "saldo": saldo, "saldo_dia": dia_saldo if saldo is not None else None})
    sem = _da_conta(lancamentos, SEM_CONTA)
    if _no_mes(sem, ano, mes):
        linhas.append({"id": SEM_CONTA, "nome": "Sem conta (à mão)", "banco": "", **_totais(_no_mes(sem, ano, mes)),
                       "anterior": _totais(_no_mes(sem, a_ant, m_ant)), "saldo": None, "saldo_dia": None})
    return linhas


def categorias_da_conta(lancamentos, conta_id, ano, mes):
    """Saídas do mês da conta por categoria (sem transferências entre contas próprias), maior primeiro."""
    saidas = [l for l in _no_mes(_da_conta(lancamentos, conta_id), ano, mes)
              if l["tipo"] == "saida" and not l.get("interna")]
    if not saidas:
        return pd.DataFrame(columns=["categoria", "atual", "participacao"])
    df = pd.DataFrame({"categoria": [l.get("categoria") or "Outras despesas" for l in saidas],
                       "atual": [float(l["valor"]) for l in saidas]})
    cat = df.groupby("categoria")["atual"].sum().sort_values(ascending=False).reset_index()
    cat["participacao"] = cat["atual"] / cat["atual"].sum() * 100
    return cat


def mes_a_mes(lancamentos, conta_id, ano):
    """Entradas e saídas de cada mês do ano na conta (sem transferências entre contas próprias)."""
    dela = _da_conta(lancamentos, conta_id)
    linhas = []
    for m in range(1, 13):
        t = _totais(_no_mes(dela, ano, m))
        linhas.append({"mes": m, "entradas": t["entradas"], "saidas": t["saidas"]})
    return pd.DataFrame(linhas)
