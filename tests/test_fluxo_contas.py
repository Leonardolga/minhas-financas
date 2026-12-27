"""Pagar, desfazer, editar e apagar: o resto do app tem que acompanhar (dados inventados)."""
from datetime import date

import calendario
import contas_pagar as cp
import db

HOJE = date(2026, 12, 27)


def _novo(tmp_path):
    b = db.Banco(tmp_path / "f.db")
    for mes in (9, 10, 11):  # histórico: sem ele não há "Falta pagar neste mês"
        b.criar_lancamento(date(2026, mes, 1), "Salário", 10, "entrada", _cat(b, "Salário", "entrada"))
        b.criar_lancamento(date(2026, mes, 2), "Feira", 10, "saida", _cat(b, "Outras despesas"))
    b.criar_lancamento(date(2026, 12, 1), "Salário", 3000, "entrada", _cat(b, "Salário", "entrada"))
    return b


def _cat(b, nome, tipo="saida"):
    return next(c["id"] for c in b.listar_categorias(tipo) if c["nome"] == nome)


def _saidas(b):
    return [l for l in b.listar_lancamentos(2026, 12) if l["tipo"] == "saida"]


def _paga(b):
    return [o["paga"] for o in cp.do_mes(b, 2026, 12, HOJE)]


def _do_extrato(b, dia, nome, valor):
    b.criar_lancamento(dia, nome, valor, "saida", _cat(b, "Outras despesas"))
    with b._conexao() as con:
        con.execute("UPDATE lancamentos SET origem='extrato' WHERE descricao=?", (nome,))
    return next(l for l in _saidas(b) if l["descricao"] == nome)


def _previsto(b):
    return calendario.dias_do_mes(b.listar_lancamentos(), 2026, 12, b.listar_contas(), hoje=HOJE,
                                  previstos=cp.previstos(b, 2026, 12, HOJE))["saldo_previsto_fim"]


def _falta(b):
    f = calendario.falta_pagar(b.listar_lancamentos(), 2026, 12, HOJE, previstos=cp.previstos(b, 2026, 12, HOJE))
    return (f or {}).get("itens", [])


def test_editar_o_gasto_em_dinheiro_acompanha_a_conta(tmp_path):
    b = _novo(tmp_path)
    i = cp.salvar(b, "Internet", 100, date(2026, 12, 28))
    cp.pagar(b, i, "2026-12", HOJE, 100, "dinheiro")
    l = _saidas(b)[0]
    b.atualizar_lancamento(l["id"], date(2026, 12, 26), "Internet casa", 120, "saida", l["categoria_id"])
    assert (_paga(b)[0]["valor"], _paga(b)[0]["data"]) == (120, "2026-12-26")
    cp.desmarcar(b, i, "2026-12")
    assert _saidas(b) == [] and _paga(b) == [None]


def test_gasto_que_virou_entrada_solta_a_conta(tmp_path):
    b = _novo(tmp_path)
    i = cp.salvar(b, "Internet", 100, date(2026, 12, 28))
    cp.pagar(b, i, "2026-12", HOJE, 100, "dinheiro")
    b.atualizar_lancamento(_saidas(b)[0]["id"], HOJE, "Internet", 100, "entrada", _cat(b, "Salário", "entrada"))
    assert _paga(b) == [None]


def test_apagar_o_lancamento_do_extrato_volta_a_conta_para_nao_paga(tmp_path):
    b = _novo(tmp_path)
    cp.salvar(b, "Água", 80, date(2026, 12, 20))
    l = _do_extrato(b, date(2026, 12, 20), "Sabesp Agua", 80)
    cp.confirmar(b, cp.sugestoes(b, HOJE)[0])
    b.excluir_lancamento(l["id"])
    assert _paga(b) == [None]


def test_editar_o_lancamento_do_extrato_mantem_paga(tmp_path):
    b = _novo(tmp_path)
    cp.salvar(b, "Água", 80, date(2026, 12, 20))
    l = _do_extrato(b, date(2026, 12, 20), "Sabesp Agua", 80)
    cp.confirmar(b, cp.sugestoes(b, HOJE)[0])
    b.atualizar_lancamento(l["id"], l["data"], "Água de casa", 80, "saida", l["categoria_id"])
    assert _paga(b)[0]["forma"] == "banco" and cp.sugestoes(b, HOJE) == []
    b.excluir_lancamento(l["id"])
    assert _paga(b) == [None]


def test_paga_no_banco_continua_saindo_do_saldo_previsto_ate_o_extrato_chegar(tmp_path):
    b = _novo(tmp_path)
    i = cp.salvar(b, "Luz", 200, date(2026, 12, 28))
    assert _previsto(b) == 2800
    cp.pagar(b, i, "2026-12", HOJE, 190, "banco")
    assert _previsto(b) == 2810
    assert [(x["valor"], "falta no extrato" in x["nome"]) for x in _falta(b)] == [(190, True)]
    _do_extrato(b, HOJE, "Conta de luz", 190)
    cp.confirmar(b, cp.sugestoes(b, HOJE)[0])
    assert _previsto(b) == 2810 and _falta(b) == []  # agora quem conta é o extrato


def test_extrato_ja_passou_do_pagamento_nao_conta_de_novo(tmp_path):
    b = _novo(tmp_path)
    i = cp.salvar(b, "Luz", 200, date(2026, 12, 28))
    cp.pagar(b, i, "2026-12", date(2026, 12, 10), 200, "banco")
    _do_extrato(b, date(2026, 12, 15), "Mercado", 50)
    assert _previsto(b) == 2950
