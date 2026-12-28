"""Conta atrasada no calendário e pagamento reconhecido pelo extrato (dados inventados)."""
from datetime import date

import calendario
import contas_pagar as cp
from test_fluxo_contas import _cat, _do_extrato, _novo, _paga, _previsto, _saidas

HOJE = date(2026, 12, 27)


def _cal(b, hoje=HOJE):
    return calendario.dias_do_mes(b.listar_lancamentos(), 2026, 12, b.listar_contas(), hoje=hoje,
                                  previstos=cp.previstos(b, 2026, 12, hoje))


def _marcas(b, campo, hoje=HOJE):
    return {x["dia"].day: [(m["nome"], m["valor"]) for m in x[campo]] for x in _cal(b, hoje)["dias"] if x[campo]}


def test_atrasada_aparece_hoje_e_some_quando_paga(tmp_path):
    b = _novo(tmp_path)
    i = cp.salvar(b, "Internet", 100, date(2026, 12, 20), 1)
    assert _marcas(b, "atrasadas") == {27: [("Internet", 100)]}
    dia = _cal(b)["dias"][26]
    assert dia["atrasadas"][0]["desde"] == date(2026, 12, 20)
    assert _previsto(b) == 2900  # continua saindo do saldo previsto
    cp.pagar(b, i, "2026-12", date(2026, 12, 26), 105, "banco")
    assert _marcas(b, "atrasadas") == {}
    assert _marcas(b, "pagas") == {26: [("Internet", 105)]}
    assert _previsto(b) == 2895
    dias = _cal(b)["dias"]  # o gasto passa para o dia em que foi pago
    assert (dias[25]["saidas"], dias[27]["saidas"]) == (105, 0)


def test_vence_hoje_nao_e_atrasada_e_mes_anterior_e(tmp_path):
    b = _novo(tmp_path)
    cp.salvar(b, "Água", 80, date(2026, 12, 27), 1)
    cp.salvar(b, "Gás", 60, date(2026, 11, 10), 1)
    assert _marcas(b, "atrasadas") == {27: [("Gás", 60)]}


def test_extrato_com_o_mesmo_nome_marca_sozinho_e_avisa(tmp_path):
    b = _novo(tmp_path)
    cp.salvar(b, "Luz Enel", 200, date(2026, 12, 20), 1)
    _do_extrato(b, date(2026, 12, 22), "Pix Enel Distribuicao", 204)
    feitas = cp.marcar_pelo_extrato(b, HOJE)
    assert [(x["nome"], x["data"], x["valor"], x["antes"]) for x in feitas] == [("Luz Enel", "2026-12-22", 204, None)]
    assert (_paga(b)[0]["forma"], _paga(b)[0]["data"]) == ("banco", "2026-12-22")
    assert [x["nome"] for x in cp.novidades(b)] == ["Luz Enel"]
    cp.visto(b, cp.novidades(b)[0])
    assert cp.novidades(b) == [] and cp.marcar_pelo_extrato(b, HOJE) == []


def test_nao_e_essa_desfaz_e_nao_volta_a_marcar(tmp_path):
    b = _novo(tmp_path)
    cp.salvar(b, "Luz Enel", 200, date(2026, 12, 20), 1)
    _do_extrato(b, date(2026, 12, 22), "Pix Enel", 200)
    cp.marcar_pelo_extrato(b, HOJE)
    cp.desfazer_automatico(b, cp.novidades(b)[0])
    assert _paga(b) == [None] and cp.marcar_pelo_extrato(b, HOJE) == [] and cp.sugestoes(b, HOJE) == []
    assert len(_saidas(b)) == 1  # o lançamento do extrato continua


def test_so_o_valor_ou_palavra_generica_nao_marca_sozinho(tmp_path):
    b = _novo(tmp_path)
    cp.salvar(b, "Conta de luz", 200, date(2026, 12, 20), 1)
    _do_extrato(b, date(2026, 12, 22), "Pix Maria Conta", 200)
    assert cp.marcar_pelo_extrato(b, HOJE) == []
    assert len(cp.sugestoes(b, HOJE)) == 1


def test_duas_parcelas_um_pagamento_pergunta_pela_mais_antiga_e_deixa_trocar(tmp_path):
    b = _novo(tmp_path)
    cp.salvar(b, "Escola Saber", 300, date(2026, 11, 28))
    _do_extrato(b, date(2026, 12, 20), "Boleto Escola Saber", 300)
    hoje = date(2026, 12, 29)
    assert cp.marcar_pelo_extrato(b, hoje) == []
    s = cp.sugestoes(b, hoje)[0]
    assert s["mes"] == "2026-11" and [o["mes"] for o in s["opcoes"]] == ["2026-11", "2026-12"]


def test_dois_pagamentos_para_uma_conta_nao_marca_sozinho(tmp_path):
    b = _novo(tmp_path)
    cp.salvar(b, "Luz Enel", 200, date(2026, 12, 20), 1)
    _do_extrato(b, date(2026, 12, 18), "Pix Enel", 200)
    _do_extrato(b, date(2026, 12, 21), "Enel boleto", 200)
    assert cp.marcar_pelo_extrato(b, HOJE) == []


def test_marcada_antes_segue_o_extrato_e_so_avisa_se_o_dia_mudou(tmp_path):
    b = _novo(tmp_path)
    i = cp.salvar(b, "Luz Enel", 200, date(2026, 12, 20), 1)
    j = cp.salvar(b, "Internet Vivo", 100, date(2026, 12, 20), 1)
    cp.pagar(b, i, "2026-12", date(2026, 12, 20), 200, "banco")
    cp.pagar(b, j, "2026-12", date(2026, 12, 20), 100, "banco")
    _do_extrato(b, date(2026, 12, 22), "Pix Enel", 203)
    _do_extrato(b, date(2026, 12, 20), "Vivo Internet", 100)
    cp.marcar_pelo_extrato(b, HOJE)
    avisos = cp.novidades(b)
    assert [(x["nome"], x["antes"]["data"], x["data"], x["valor"]) for x in avisos] == \
        [("Luz Enel", "2026-12-20", "2026-12-22", 203)]
    cp.desfazer_automatico(b, avisos[0])
    paga = {o["id"]: o["paga"] for o in cp.do_mes(b, 2026, 12, HOJE)}
    assert (paga[i]["data"], paga[i]["valor"], paga[i]["lanc"]) == ("2026-12-20", 200, None)
    assert paga[j]["lanc"]


def test_dinheiro_que_veio_no_extrato_continua_perguntando(tmp_path):
    b = _novo(tmp_path)
    i = cp.salvar(b, "Luz Enel", 200, date(2026, 12, 20), 1)
    cp.pagar(b, i, "2026-12", date(2026, 12, 20), 200, "dinheiro")
    _do_extrato(b, date(2026, 12, 20), "Pix Enel", 200)
    assert cp.marcar_pelo_extrato(b, HOJE) == []
    assert cp.sugestoes(b, HOJE)[0]["tipo"] == "mesmo"


def test_marcada_como_paga_e_o_extrato_nao_mostra(tmp_path):
    b = _novo(tmp_path)
    i = cp.salvar(b, "Luz Enel", 200, date(2026, 12, 10), 1)
    cp.pagar(b, i, "2026-12", date(2026, 12, 10), 200, "banco")
    _do_extrato(b, date(2026, 12, 11), "Mercado", 50)
    assert cp.sem_extrato(b) == []  # o extrato ainda pode trazer
    _do_extrato(b, date(2026, 12, 20), "Padaria", 20)
    assert [(x["nome"], x["data"]) for x in cp.sem_extrato(b)] == [("Luz Enel", "2026-12-10")]
    cp.paguei_por_fora(b, cp.sem_extrato(b)[0])
    assert cp.sem_extrato(b) == [] and _paga(b)[0]["forma"] == "banco"
