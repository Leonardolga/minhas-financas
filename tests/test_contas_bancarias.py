from datetime import date

import contas_bancarias as cb


def L(d, valor, tipo, conta, categoria="Mercado", interna=False):
    return {"data": date.fromisoformat(d), "valor": valor, "tipo": tipo, "conta_id": conta,
            "categoria": categoria, "interna": interna, "descricao": "X"}


CONTAS = [{"id": 1, "nome": "Banco A", "banco": "Banco A", "saldo": 1000.0, "saldo_data": "2026-03-20"},
          {"id": 2, "nome": "Banco B", "banco": "Banco B", "saldo": None, "saldo_data": None}]

LANCS = [
    L("2026-02-10", 500, "entrada", 1, "Salário"),
    L("2026-02-11", 100, "saida", 1),
    L("2026-03-05", 2000, "entrada", 1, "Salário"),
    L("2026-03-06", 300, "saida", 1, "Mercado"),
    L("2026-03-07", 100, "saida", 1, "Lazer"),
    L("2026-03-08", 400, "saida", 1, "Transferência entre contas", interna=True),
    L("2026-03-08", 400, "entrada", 2, "Transferência entre contas", interna=True),
    L("2026-03-09", 50, "saida", 2, "Lazer"),
    L("2026-03-25", 80, "saida", 1, "Mercado"),
    L("2026-03-12", 30, "saida", None, "Lazer"),
]


def test_resumo_por_conta_separa_e_tira_transferencias():
    r = cb.resumo_contas(CONTAS, LANCS, 2026, 3, hoje=date(2026, 4, 2))
    a, b, sem = r
    assert (a["entradas"], a["saidas"], a["sobra"]) == (2000, 480, 1520)
    assert a["enviado"] == 400 and a["recebido"] == 0
    assert (b["entradas"], b["saidas"], b["recebido"]) == (0, 50, 400)
    assert a["anterior"]["entradas"] == 500 and a["anterior"]["saidas"] == 100
    # mês acabou: saldo no fim de março = 1000 (em 20/03) - 80 depois
    assert a["saldo"] == 920 and a["saldo_dia"] == date(2026, 3, 31)
    assert b["saldo"] is None
    assert sem["id"] == cb.SEM_CONTA and sem["saidas"] == 30


def test_saldo_do_mes_corrente_e_o_de_hoje():
    r = cb.resumo_contas(CONTAS, LANCS, 2026, 3, hoje=date(2026, 3, 22))
    assert r[0]["saldo"] == 1000 and r[0]["saldo_dia"] == date(2026, 3, 22)


def test_categorias_e_mes_a_mes_da_conta():
    cat = cb.categorias_da_conta(LANCS, 1, 2026, 3)
    assert list(cat["categoria"]) == ["Mercado", "Lazer"]
    assert list(cat["atual"]) == [380, 100]
    mm = cb.mes_a_mes(LANCS, 1, 2026)
    assert mm.loc[mm["mes"] == 3, "entradas"].item() == 2000
    assert mm.loc[mm["mes"] == 2, "saidas"].item() == 100
    assert cb.categorias_da_conta(LANCS, 2, 2026, 1).empty
