"""Orçamento por mês e o que a tela da categoria mostra."""
from datetime import date

import orcamento as O
from db import Banco


def _banco(tmp_path):
    return Banco(tmp_path / "f.db")


def _cat(b, nome):
    return b.achar_categoria(nome, "saida")


def test_de_um_mes_em_diante_deixa_os_anteriores(tmp_path):
    b = _banco(tmp_path)
    ali = _cat(b, "Alimentação")
    b.salvar_orcamento({ali: 400})
    O.definir(b, ali, 500, "2026-12")
    assert O.do_mes(b, "2026-11")[ali] == 400
    assert O.do_mes(b, "2026-12")[ali] == 500
    assert O.do_mes(b, "2027-03")[ali] == 500


def test_so_um_mes_e_retirar(tmp_path):
    b = _banco(tmp_path)
    ali = _cat(b, "Alimentação")
    b.salvar_orcamento({ali: 400})
    O.definir(b, ali, 900, "2026-12", so_este=True)
    assert [O.do_mes(b, m)[ali] for m in ("2026-11", "2026-12", "2027-01")] == [400, 900, 400]
    O.definir(b, ali, 0, "2027-01")
    assert O.do_mes(b, "2026-12")[ali] == 900 and ali not in O.do_mes(b, "2027-02")


def test_em_diante_vale_sobre_mudancas_posteriores(tmp_path):
    b = _banco(tmp_path)
    ali = _cat(b, "Alimentação")
    b.salvar_orcamento({ali: 400})
    O.definir(b, ali, 800, "2027-02")
    O.definir(b, ali, 600, "2026-12")
    assert O.do_mes(b, "2027-02")[ali] == 600


def test_primeiro_valor_vale_para_todos_os_meses(tmp_path):
    b = _banco(tmp_path)
    ali = _cat(b, "Alimentação")
    O.definir(b, ali, 500, "2026-12")
    assert O.do_mes(b, "2026-01")[ali] == 500


def test_renomear_categoria_leva_o_valor_do_mes(tmp_path):
    b = _banco(tmp_path)
    cid = b.criar_categoria("Viagens", "saida")
    b.salvar_orcamento({cid: 100})
    O.definir(b, cid, 200, "2026-12")
    b.renomear_categoria(cid, "Passeios")
    assert O.do_mes(b, "2026-12")[cid] == 200


def test_itens_da_categoria_junta_extrato_mao_e_cartao_sem_o_pagamento(tmp_path):
    b = _banco(tmp_path)
    ali = _cat(b, "Alimentação")
    b.criar_lancamento(date(2026, 12, 3), "Padaria Teste", 18.5, "saida", ali, origem="Itaú")
    b.criar_lancamento(date(2026, 12, 12), "Feira", 45, "saida", ali)
    b.criar_lancamento(date(2026, 11, 30), "Mês passado", 9, "saida", ali)
    itens = O.itens(b, ali, 2026, 12)
    assert [(i["descricao"], i["rotulo"], i["pode_apagar"]) for i in itens] == [
        ("Padaria Teste", "Extrato", False), ("Feira", "À mão", True)]
    assert [i["data"] for i in itens] == ["2026-12-03", "2026-12-12"]  # texto, venha do extrato ou da fatura


def test_contar_iguais_sem_mudar_nada(tmp_path):
    b = _banco(tmp_path)
    ali, mer = _cat(b, "Alimentação"), _cat(b, "Mercado")
    for m in (10, 11, 12):
        b.criar_lancamento(date(2026, m, 3), "Padaria Teste", 10, "saida", ali)
    feito = b.mudar_iguais("Padaria Teste", "saida", ali, mer, simular=True)
    assert len(feito["lancamentos"]) == 3
    assert len(O.itens(b, ali, 2026, 12)) == 1
