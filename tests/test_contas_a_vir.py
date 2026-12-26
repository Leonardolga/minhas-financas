"""Contas a pagar mostra também as que se repetem e as anotadas (dados inventados)."""
from datetime import date

import pytest

import contas_pagar as cp
from db import Banco

HOJE = date(2026, 12, 26)


@pytest.fixture
def b(tmp_path):
    return Banco(tmp_path / "financas.db")


def lanc(data, desc, valor, tipo="saida", categoria="Moradia"):
    return {"data": data, "descricao": desc, "valor": valor, "tipo": tipo, "categoria": categoria}


def historico(dia=10):
    return [lanc(date(2026, m, dia), "Aluguel Exemplo", 1200.0) for m in (8, 9, 10, 11)]


def a_vir(b, ano, mes, lancs=None, faturas=()):
    return cp.a_vir(b, ano, mes, HOJE, historico() if lancs is None else lancs, faturas=faturas)


def test_mes_que_vem_mostra_repetidas_anotadas_e_fatura_sem_repetir_as_cadastradas(b):
    cp.salvar(b, "Internet", 120.0, date(2027, 1, 12))
    b.salvar_previsto(date(2027, 1, 3), "Presente", 100.0, "saida", "Outras despesas")
    r = a_vir(b, 2027, 1, faturas=[{"nome": "Fatura Teste", "vencimento": date(2027, 1, 5), "valor": 300.0}])
    assert [(x["nome"], x["valor"], x["origem"]) for x in r] == [
        ("Presente", 100.0, "anotado"), ("Fatura Teste", 300.0, "fatura"), ("Aluguel Exemplo", 1200.0, "todo mês")]


def test_mes_de_hoje_mostra_o_que_ainda_falta(b):
    r = a_vir(b, 2026, 12, lancs=historico(28))
    assert [(x["nome"], x["vencimento"]) for x in r] == [("Aluguel Exemplo", date(2026, 12, 28))]
    pago = historico(28) + [lanc(date(2026, 12, 24), "Aluguel Exemplo", 1200.0)]
    assert a_vir(b, 2026, 12, lancs=pago) == []
    assert a_vir(b, 2026, 11) == []


def test_assumir_uma_repetida_vira_conta_sem_duplicar(b):
    item = a_vir(b, 2027, 1)[0]
    cid = cp.assumir(b, item, 2027, 1)
    assert [o["id"] for o in cp.do_mes(b, 2027, 1, HOJE)] == [cid]
    assert a_vir(b, 2027, 1) == [] and a_vir(b, 2027, 2) == []
    assert cp.do_mes(b, 2027, 2, HOJE)[0]["nome"] == "Aluguel Exemplo"


def test_assumir_uma_anotada_vale_so_uma_vez(b):
    b.salvar_previsto(date(2027, 1, 3), "Presente", 100.0, "saida", "Outras despesas")
    cp.assumir(b, a_vir(b, 2027, 1, lancs=[])[0], 2027, 1)
    assert b.listar_previstos() == [] and len(cp.do_mes(b, 2027, 1, HOJE)) == 1
    assert cp.do_mes(b, 2027, 2, HOJE) == []
