import sys
from datetime import date
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import analise as A  # noqa: E402


def L(d, v, tipo, cat):
    return {"data": d, "descricao": "x", "valor": v, "tipo": tipo, "categoria": cat}


DF = A.para_dataframe([
    L(date(2025, 12, 5), 100, "saida", "Mercado"),
    L(date(2026, 11, 5), 200, "saida", "Mercado"),
    L(date(2026, 11, 6), 1000, "entrada", "Salário"),
    L(date(2026, 12, 5), 150, "saida", "Mercado"),
    L(date(2026, 12, 6), 50, "saida", "Lazer"),
    L(date(2026, 12, 7), 1000, "entrada", "Salário"),
])


def test_variacao():
    assert A.variacao(150, 200) == -25
    assert A.variacao(10, 0) is None


def test_totais_e_mes_anterior():
    assert A.mes_anterior(2026, 1) == (2025, 12)
    t = A.totais(DF, 2026, 12)
    assert (t["entradas"], t["saidas"], t["saldo"]) == (1000, 200, 800)


def test_categorias():
    c = A.despesas_por_categoria(DF, 2026, 12).set_index("categoria")
    assert c.loc["Mercado", "var_mes"] == -25
    assert c.loc["Mercado", "var_ano"] == 50
    assert c.loc["Lazer", "var_mes"] is None or c.loc["Lazer", "var_mes"] != c.loc["Lazer", "var_mes"]
    assert c["participacao"].sum() == pytest.approx(100)


def test_series():
    m = A.serie_mensal(DF, 2026, 12)
    assert list(m["rotulo"])[0] == "jan/26" or m["tem_dados"].iloc[0]
    assert m["var_saidas"].iloc[-1] == 0  # 200 -> 200
    a = A.serie_anual(DF)
    assert list(a["ano"]) == [2025, 2026]
    assert a["media_saidas"].iloc[1] == 200
    assert a["var_media_saidas"].iloc[1] == 100


def test_com_faturas_troca_pagamento_pelas_compras():
    import analise
    lancs = [{"data": "2026-12-10", "descricao": "PAGTO FATURA", "valor": 300.0, "tipo": "saida",
              "categoria": "Cartão de crédito", "forma": "", "pessoa": "", "interna": 0},
             {"data": "2026-12-05", "descricao": "SALARIO", "valor": 1000.0, "tipo": "entrada",
              "categoria": "Salário", "forma": "", "pessoa": "", "interna": 0},
             {"data": "2026-11-10", "descricao": "PAGTO FATURA", "valor": 250.0, "tipo": "saida",
              "categoria": "Cartão de crédito", "forma": "", "pessoa": "", "interna": 0}]
    fats = [{"id": 1, "vencimento": "2026-12-10"}]
    itens = [{"vencimento": "2026-12-10", "descricao": "FARMACIA", "valor": 120.0, "categoria": "Farmácia"},
             {"vencimento": "2026-12-10", "descricao": "MERCADO", "valor": 180.0, "categoria": "Mercado"}]
    df = analise.para_dataframe(analise.com_faturas(lancs, fats, itens))
    dez = analise.totais(df, 2026, 12)
    assert dez["saidas"] == 300.0 and dez["entradas"] == 1000.0
    cats = analise.despesas_por_categoria(df, 2026, 12)
    assert set(cats[cats["atual"] > 0]["categoria"]) == {"Farmácia", "Mercado"}
    assert analise.totais(df, 2026, 11)["saidas"] == 250.0  # mês sem fatura: fica o pagamento
