"""Mudar o valor (ou tirar) uma conta em projeção direto pelo calendário (dados inventados)."""
from datetime import date

import calendario
import contas_pagar as cp
import db
from test_fluxo_contas import _cat

HOJE = date(2026, 12, 20)


def _novo(tmp_path):
    b = db.Banco(tmp_path / "f.db")
    for mes in (6, 7, 8, 9, 10, 11):
        b.criar_lancamento(date(2026, mes, 5), "Salario Empresa", 4000, "entrada", _cat(b, "Salário", "entrada"))
        b.criar_lancamento(date(2026, mes, 29), "Pix Tarcisio", 750, "saida", _cat(b, "Saúde"))
    return b


def _mes(b, ano=2026, mes=12):
    l = b.listar_lancamentos()
    prev = cp.previstos(b, ano, mes, HOJE)
    if (ano, mes) == (HOJE.year, HOJE.month):
        esp = calendario.ajustar_esperados(
            calendario.esperados_do_mes(l, ano, mes, HOJE, b.categorias_fixas(), mudancas=cp.mudancas(b)),
            b.ajustes_falta(ano, mes))
        return calendario.dias_do_mes(l, ano, mes, hoje=HOJE, previstos=prev, esperados=esp)["dias"]
    return calendario.projecao(l, ano, mes, HOJE, b.categorias_fixas(), previstos=prev, so_recentes=True,
                               mudancas=cp.mudancas(b))["dias"]


def _itens(b, ano=2026, mes=12):
    return [(x["dia"].day, i["valor"], bool(i.get("conta_pagar"))) for x in _mes(b, ano, mes)
            for i in x["itens"] if i["tipo"] == "saida"]


def _item(b, ano=2026, mes=12):
    return next(i for x in _mes(b, ano, mes) for i in x["itens"] if i["tipo"] == "saida")


def test_so_este_mes_muda_a_estimativa_e_o_mes_que_vem_volta(tmp_path):
    b = _novo(tmp_path)
    assert _itens(b) == [(29, 750, False)]
    cp.mudar_no_calendario(b, _item(b), 2026, 12, HOJE, 600, False)
    assert _itens(b) == [(29, 600, False)] and cp.listar(b) == []
    assert _itens(b, 2027, 1) == [(29, 750, False)]


def test_daqui_para_frente_vira_conta_a_pagar(tmp_path):
    b = _novo(tmp_path)
    cp.mudar_no_calendario(b, _item(b), 2026, 12, HOJE, 800, True)
    assert _itens(b) == [(29, 800, True)] and _itens(b, 2027, 1) == [(29, 800, True)]
    cp.mudar_no_calendario(b, _item(b), 2026, 12, HOJE, 820, False)
    assert _itens(b) == [(29, 820, True)] and _itens(b, 2027, 1) == [(29, 800, True)]


def test_nao_vai_ter(tmp_path):
    b = _novo(tmp_path)
    cp.tirar_do_calendario(b, _item(b), 2026, 12, HOJE, False)
    assert _itens(b) == [] and _itens(b, 2027, 1) == [(29, 750, False)]
    cp.tirar_do_calendario(b, _item(b, 2027, 1), 2027, 1, HOJE, True)
    assert _itens(b, 2027, 1) == [] and _itens(b, 2027, 2) == []


def test_na_projecao_so_este_mes(tmp_path):
    b = _novo(tmp_path)
    cp.mudar_no_calendario(b, _item(b, 2027, 1), 2027, 1, HOJE, 900, False)
    assert _itens(b, 2027, 1) == [(29, 900, True)] and _itens(b) == [(29, 750, False)]


def test_valor_tem_que_ser_maior_que_zero(tmp_path):
    b = _novo(tmp_path)
    try:
        cp.mudar_no_calendario(b, _item(b), 2026, 12, HOJE, 0, False)
    except ValueError:
        return
    raise AssertionError("aceitou zero")
