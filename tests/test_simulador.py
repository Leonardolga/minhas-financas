"""Simulador de compra: o 13º não se repete todo mês, parcelas do cartão terminam e nada é gravado."""
from datetime import date

import calendario
import simulador
from db import Banco

HOJE = date(2027, 1, 1)


def _l(d, desc, valor, tipo="saida", categoria="Moradia"):
    return {"data": d, "descricao": desc, "valor": valor, "tipo": tipo, "categoria": categoria}


def _meses():
    return [(2026, m) for m in range(7, 13)]


def test_13_separado_nao_entra_nos_outros_meses():
    ls = [_l(date(a, m, 5), "SALARIO EMPRESA TESTE", 3000, "entrada", "Salário") for a, m in _meses()]
    ls += [_l(date(2026, m, 20), "SALARIO 13 EMPRESA TESTE", 1500, "entrada", "Salário") for m in (11, 12)]
    assert calendario.projecao(ls, 2027, 2, HOJE, so_recentes=True)["entradas"] == 3000


def test_13_pago_junto_da_parcela_do_dia_19_nao_infla():
    ls = [_l(date(a, m, 5), "SALARIO EMPRESA TESTE", 2500, "entrada", "Salário") for a, m in _meses()]
    ls += [_l(date(a, m, 19), "SALARIO EMPRESA TESTE", 1900, "entrada", "Salário") for a, m in _meses()]
    ls += [_l(date(2026, m, 19), "SALARIO EMPRESA TESTE", 1500, "entrada", "Salário") for m in (11, 12)]
    assert calendario.projecao(ls, 2027, 2, HOJE, so_recentes=True)["entradas"] == 4400


def test_aumento_em_novembro_continua_valendo():
    ls = [_l(date(2026, m, 5), "SALARIO EMPRESA TESTE", 3000 if m < 11 else 3300, "entrada", "Salário")
          for m in range(7, 13)]
    assert calendario.projecao(ls, 2027, 2, HOJE, so_recentes=True)["entradas"] == 3300


def _fatura():
    fats = [{"id": 1, "banco": "Itaú", "cartao": "0000", "vencimento": "2027-01-10"}]
    itens = [{"fatura_id": 1, "parcela": "2/4", "valor": 200.0}, {"fatura_id": 1, "parcela": "3/3", "valor": 50.0},
             {"fatura_id": 1, "parcela": "", "valor": 400.0}]
    return fats, itens


def test_parcelas_do_cartao_terminam():
    fats, itens = _fatura()
    assert calendario.parcelas_do_mes(fats, itens, 2027, 2) == (50.0, 200.0)
    assert calendario.parcelas_do_mes(fats, itens, 2027, 4) == (250.0, 0.0)
    ls = [_l(date(a, m, 10), "PAGAMENTO CARTAO", 650, categoria="Cartão de crédito") for a, m in _meses()]
    p = calendario.projecao(ls, 2027, 4, HOJE, so_recentes=True,
                            parcelas=calendario.parcelas_do_mes(fats, itens, 2027, 4))
    assert p["saldo_fim"] == -400


def test_simular_compra_parcelada():
    liquidos = [((2027, m), 100.0) for m in range(2, 14 - 1)] + [((2028, 1), 100.0)]
    r = simulador.aplicar(liquidos, 50.0, 1000.0, 3, (2027, 2), (2027, 1))
    assert [x["com"] for x in r["meses"][:4]] == [-183.33, -416.66, -650.0, -550.0]
    assert [x["sem"] for x in r["meses"][:3]] == [150.0, 250.0, 350.0]
    assert r["primeiro_negativo"] == (2027, 2) and r["pior"]["mes"] == (2027, 4) and r["parcela"] == 333.33
    # parcela já no mês de hoje sai do saldo de partida
    r = simulador.aplicar(liquidos, 500.0, 200.0, 2, (2027, 1), (2027, 1))
    assert r["meses"][0]["com"] == 400.0


def test_base_nao_grava_nada(tmp_path):
    b = Banco(tmp_path / "f.db")
    for a, m in _meses():
        b.criar_lancamento(date(a, m, 5), "SALARIO EMPRESA TESTE", 3000, "entrada",
                           b.achar_categoria("Salário", "entrada"), origem="Itaú")
        b.criar_lancamento(date(a, m, 8), "ALUGUEL INVENTADO", 900, "saida",
                           b.achar_categoria("Moradia", "saida"), origem="Itaú")
    with b._conexao() as con:
        antes = list(con.iterdump())
    r = simulador.base(b, HOJE, 12)
    assert [l for _, l in r["liquidos"]][:2] == [2100.0, 2100.0] and len(r["liquidos"]) == 12
    assert r["liquidos"][0][0] == (2027, 2)
    with b._conexao() as con:
        assert list(con.iterdump()) == antes

