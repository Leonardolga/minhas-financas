"""Prever, lançar e tirar despesas: o Início, o Calendário e as Contas a pagar têm que dizer a mesma coisa."""
from datetime import date

import pytest

import calendario
import contas_pagar
import db

HOJE = date(2026, 12, 10)


@pytest.fixture
def b(tmp_path):
    b = db.Banco(tmp_path / "f.db")

    def lanc(d, desc, valor, cat, tipo="saida"):
        b.criar_lancamento(d, desc, valor, tipo, b.achar_categoria(cat, tipo))

    b.lanc = lanc
    for m in range(6, 12):
        lanc(date(2026, m, 5), "Salario Empresa", 4000, "Salário", "entrada")
        lanc(date(2026, m, 9), "Mercado Bom", 500, "Mercado")
        lanc(date(2026, m, 15), "Internet Fibra", 100, "Internet/Celular")
    return b


def calendario_do_mes(b):
    previstos = b.listar_previstos() + contas_pagar.previstos(b, 2026, 12, HOJE)
    lancs = b.listar_lancamentos()
    esperados = calendario.esperados_do_mes(lancs, 2026, 12, HOJE, b.categorias_fixas())
    return calendario.dias_do_mes(lancs, 2026, 12, hoje=HOJE, previstos=previstos, esperados=esperados)


def falta(b):
    previstos = b.listar_previstos() + contas_pagar.previstos(b, 2026, 12, HOJE)
    return calendario.falta_pagar(b.listar_lancamentos(), 2026, 12, HOJE, b.categorias_fixas(), previstos)


@pytest.mark.parametrize("tipo, categoria, sinal", [("saida", "Compras", -1), ("entrada", "Salário", 1)])
def test_previsto_lancado_antes_do_dia_nao_conta_duas_vezes(b, tipo, categoria, sinal):
    b.salvar_previsto(date(2026, 12, 11), "Presente", 150, tipo, categoria)
    antes = calendario_do_mes(b)["saldo_previsto_fim"]
    b.lanc(HOJE, "Loja exemplo", 150, categoria, tipo)
    assert calendario_do_mes(b)["saldo_previsto_fim"] == antes


def test_dois_previstos_iguais_e_um_lancamento_sobra_um(b):
    for _ in range(2):
        b.salvar_previsto(date(2026, 12, 11), "Presente", 150, "saida", "Compras")
    antes = calendario_do_mes(b)["saldo_previsto_fim"]
    b.lanc(HOJE, "Loja exemplo", 150, "Compras")
    assert calendario_do_mes(b)["saldo_previsto_fim"] == antes


@pytest.mark.parametrize("nome, valor, dia, categoria", [
    ("Academia", 100, 3, "Saúde"),          # mesmo valor da internet, outro dia
    ("IPTU", 500, 25, "Impostos"),          # mesmo valor do mercado, outro dia
    ("Celular", 90, 28, "Internet/Celular")])  # mesma categoria, outro nome e outro dia
def test_conta_nova_nao_esconde_outra_que_se_repete(b, nome, valor, dia, categoria):
    antes = calendario.mes_futuro(b.listar_lancamentos(), 2027, 1, HOJE, b.categorias_fixas())["total_contas"]
    contas_pagar.adicionar_item(b, "saida", 2027, 1, nome, valor, dia, False, categoria)
    r = calendario.mes_futuro(b.listar_lancamentos(), 2027, 1, HOJE, b.categorias_fixas(),
                              contas_pagar.previstos(b, 2027, 1, HOJE))
    assert r["total_contas"] == antes + valor


@pytest.mark.parametrize("nome, valor, dia, categoria", [
    ("Provedor", 100, 16, "Outras despesas"),   # mesmo valor, dias próximos: é a internet
    ("Internet de casa", 110, 1, "Outras despesas")])  # mesmo nome, valor parecido
def test_a_mesma_conta_cadastrada_continua_contando_uma_vez(b, nome, valor, dia, categoria):
    antes = calendario.mes_futuro(b.listar_lancamentos(), 2027, 1, HOJE, b.categorias_fixas())["total_contas"]
    contas_pagar.adicionar_item(b, "saida", 2027, 1, nome, valor, dia, False, categoria)
    r = calendario.mes_futuro(b.listar_lancamentos(), 2027, 1, HOJE, b.categorias_fixas(),
                              contas_pagar.previstos(b, 2027, 1, HOJE))
    assert r["total_contas"] == antes - 100 + valor


def test_falta_e_calendario_somam_o_mesmo(b):
    b.lanc(date(2026, 12, 9), "Mercado Bom", 500, "Mercado")
    contas_pagar.adicionar_item(b, "saida", 2026, 12, "Academia", 100, 20, False, "Saúde")
    b.salvar_previsto(date(2026, 12, 22), "Conserto", 300, "saida", "Carro")
    futuras = sum(d["saidas"] for d in calendario_do_mes(b)["dias"] if d["dia"] > HOJE)
    assert round(futuras, 2) == falta(b)["total"] == 500
