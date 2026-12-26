"""Editar o mês que ainda não chegou, ligado ao calendário e às Contas a pagar (dados inventados)."""
from datetime import date

import pytest

import calendario
import contas_pagar as cp
from db import Banco

HOJE = date(2027, 1, 5)


@pytest.fixture
def b(tmp_path):
    return Banco(tmp_path / "financas.db")


def lanc(data, desc, valor, tipo="saida", categoria="Moradia"):
    return {"data": data, "descricao": desc, "valor": valor, "tipo": tipo, "categoria": categoria}


def historico():
    meses = [date(2026, m, 1) for m in (9, 10, 11, 12)]
    return [x for d in meses for x in (lanc(d.replace(day=5), "Salario Modelo", 4200.0, "entrada", "Salário"),
                                       lanc(d.replace(day=10), "Aluguel Exemplo", 1200.0))]


def futuro(b, mes=2):
    return calendario.mes_futuro(historico(), 2027, mes, HOJE, previstos=cp.previstos(b, 2027, mes, HOJE)
                                 + b.listar_previstos(), mudancas=cp.mudancas(b))


def linhas(r):
    return [(x["nome"], x["valor"], x["origem"]) for x in r["entradas"] + r["contas"]]


def test_mudar_uma_conta_de_costume_so_neste_mes_leva_para_contas_a_pagar(b):
    aluguel = futuro(b)["contas"][0]
    cp.mudar_item(b, aluguel, 2027, 2, "Aluguel Exemplo", 1300.0, 10, todo_mes=False)
    assert linhas(futuro(b))[1:] == [("Aluguel Exemplo", 1300.0, "boleto")]
    assert [o["valor"] for o in cp.do_mes(b, 2027, 2, HOJE)] == [1300.0]
    assert linhas(futuro(b, 3))[1:] == [("Aluguel Exemplo", 1200.0, "todo mês")]
    assert cp.do_mes(b, 2027, 3, HOJE) == []


def test_mudar_de_vez_vale_dali_para_frente(b):
    cp.mudar_item(b, futuro(b, 3)["contas"][0], 2027, 3, "Aluguel Exemplo", 1350.0, 12, todo_mes=True)
    assert linhas(futuro(b, 2))[1:] == [("Aluguel Exemplo", 1200.0, "todo mês")]
    for mes in (3, 4):
        assert linhas(futuro(b, mes))[1:] == [("Aluguel Exemplo", 1350.0, "boleto")]
    assert cp.do_mes(b, 2027, 4, HOJE)[0]["vencimento"] == date(2027, 4, 12)


def test_tirar_uma_conta_de_costume(b):
    cp.tirar_item(b, futuro(b)["contas"][0], 2027, 2, todo_mes=False)
    r = futuro(b)
    assert r["contas"] == [] and r["sobra"] == 4200.0 and r["dia_a_dia"] == 0
    assert futuro(b, 3)["total_contas"] == 1200.0
    cp.tirar_item(b, futuro(b, 3)["contas"][0], 2027, 3, todo_mes=True)
    assert futuro(b, 4)["contas"] == []


def test_mudar_a_entrada_de_costume(b):
    cp.mudar_item(b, futuro(b)["entradas"][0], 2027, 2, "Salário com aumento", 4500.0, 6, todo_mes=True)
    assert linhas(futuro(b, 3))[0] == ("Salário com aumento", 4500.0, "todo mês")
    cp.mudar_item(b, futuro(b, 3)["entradas"][0], 2027, 3, "Salário com aumento", 5000.0, 6, todo_mes=False)
    assert linhas(futuro(b, 3))[0][1] == 5000.0
    assert linhas(futuro(b, 4))[0][1] == 4500.0


def test_adicionar_conta_e_entrada(b):
    cp.adicionar_item(b, "saida", 2027, 2, "Seguro Teste", 300.0, 20, repete=True)
    cp.adicionar_item(b, "entrada", 2027, 2, "Freela", 500.0, 15, repete=False)
    cp.adicionar_item(b, "entrada", 2027, 2, "Aluguel recebido", 900.0, 8, repete=True)
    assert [o["nome"] for o in cp.do_mes(b, 2027, 3, HOJE)] == ["Seguro Teste"]
    assert futuro(b)["total_entradas"] == 5600.0 and futuro(b, 3)["total_entradas"] == 5100.0


def test_mudar_e_tirar_boleto_so_de_um_mes(b):
    cp.salvar(b, "Parcela do carro", 850.0, date(2027, 1, 15), vezes=None)
    boleto = next(x for x in futuro(b)["contas"] if x["origem"] == "boleto")
    cp.mudar_item(b, boleto, 2027, 2, "Parcela do carro", 900.0, 18, todo_mes=False)
    assert cp.do_mes(b, 2027, 2, HOJE)[0]["valor"] == 900.0
    assert cp.do_mes(b, 2027, 3, HOJE)[0]["valor"] == 850.0
    boleto = next(x for x in futuro(b)["contas"] if x["origem"] == "boleto")
    cp.tirar_item(b, boleto, 2027, 2, todo_mes=False)
    assert cp.do_mes(b, 2027, 2, HOJE) == [] and len(cp.do_mes(b, 2027, 3, HOJE)) == 1
    boleto = next(x for x in futuro(b, 3)["contas"] if x["origem"] == "boleto")
    cp.tirar_item(b, boleto, 2027, 3, todo_mes=True)
    assert cp.do_mes(b, 2027, 4, HOJE) == []


def test_mudar_e_tirar_o_que_foi_anotado(b):
    b.salvar_previsto(date(2027, 2, 3), "Presente", 100.0, "saida", "Outras despesas")
    x = next(x for x in futuro(b)["contas"] if x["origem"] == "anotado")
    cp.mudar_item(b, x, 2027, 2, "Presente maior", 150.0, 4, todo_mes=False)
    assert b.listar_previstos()[0]["valor"] == 150.0 and b.listar_previstos()[0]["data"] == date(2027, 2, 4)
    cp.tirar_item(b, next(x for x in futuro(b)["contas"] if x["origem"] == "anotado"), 2027, 2, todo_mes=False)
    assert b.listar_previstos() == []


def test_quando_o_mes_chega_o_que_foi_tirado_nao_volta(b):
    cp.tirar_item(b, futuro(b)["contas"][0], 2027, 2, todo_mes=True)
    lancs = historico() + [lanc(date(2027, 1, 10), "Aluguel Exemplo", 1200.0)]
    chegou = date(2027, 2, 1)
    nomes = [e["descricao"] for e in calendario.esperados_do_mes(lancs, 2027, 2, chegou, mudancas=cp.mudancas(b))]
    assert "Aluguel Exemplo" not in nomes
    falta = calendario.falta_pagar(lancs, 2027, 2, chegou, mudancas=cp.mudancas(b))
    assert falta is None or "Aluguel Exemplo" not in str(falta)


def test_mudar_so_este_mes_e_depois_dali_em_diante_nao_duplica(b):
    cp.mudar_item(b, futuro(b)["contas"][0], 2027, 2, "Aluguel Exemplo", 1300.0, 10, todo_mes=False)
    cp.mudar_item(b, futuro(b)["contas"][0], 2027, 2, "Aluguel Exemplo", 1400.0, 10, todo_mes=True)
    for mes in (2, 3, 4):
        assert linhas(futuro(b, mes))[1:] == [("Aluguel Exemplo", 1400.0, "boleto")]
    c = cp.listar(b)[0]
    cp.salvar(b, c["nome"], c["valor"], c["vencimento"], c["vezes"], conta_id=c["id"])
    assert cp.listar(b)[0]["substitui"]
