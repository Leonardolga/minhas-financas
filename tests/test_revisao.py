"""Falhas apontadas na revisão de janeiro de 2027 (dados inventados)."""
from datetime import date

import pytest

import calendario
import contas_pagar as cp
import insights
from db import Banco


@pytest.fixture
def b(tmp_path):
    return Banco(tmp_path / "financas.db")


@pytest.mark.parametrize("forma", ["dinheiro", "banco"])
def test_conta_ja_paga_no_mes_nao_paga_de_novo(b, forma):
    i = cp.salvar(b, "Curso", 215, date(2027, 1, 5))
    cp.pagar(b, i, "2027-01", date(2027, 1, 4), 215, "dinheiro")
    with pytest.raises(ValueError, match="já está marcada como paga"):
        cp.pagar(b, i, "2027-01", date(2027, 1, 4), 215, forma)
    assert len(b.listar_lancamentos()) == 1
    cp.desmarcar(b, i, "2027-01")
    assert b.listar_lancamentos() == []


def test_se_o_gasto_nao_entra_a_conta_nao_fica_paga(b, monkeypatch):
    i = cp.salvar(b, "Curso", 215, date(2027, 1, 5))

    def falha(*a, **k):
        raise RuntimeError("disco cheio")

    monkeypatch.setattr(b, "criar_lancamento", falha)
    with pytest.raises(RuntimeError):
        cp.pagar(b, i, "2027-01", date(2027, 1, 4), 215, "dinheiro")
    assert cp.do_mes(b, 2027, 1, date(2027, 1, 4))[0]["situacao"] != "paga"


def _fatura(parcela):
    f = [{"id": 1, "banco": "Banco Teste", "cartao": "0000", "vencimento": "2027-01-10"}]
    i = [{"fatura_id": 1, "parcela": parcela, "valor": 100.0, "descricao": "LOJA", "categoria": "Compras",
          "vencimento": "2027-01-10"}]
    return f, i


@pytest.mark.parametrize("texto", ["03/10", "3 de 10", "03-10", "Parcela 3/10", " 3 / 10 "])
def test_parcela_em_qualquer_formato(texto):
    assert calendario.parcelas_do_mes(*_fatura(texto), 2027, 2) == (0.0, 100.0)
    compras, por_mes = insights.parcelas_futuras(*_fatura(texto))
    assert compras[0]["faltam"] == 7 and len(por_mes) == 7


@pytest.mark.parametrize("texto", ["única", "10", "12/10", "0/10", "3/10/2027", None])
def test_parcela_que_nao_se_entende_fica_de_fora(texto):
    assert calendario.parcelas_do_mes(*_fatura(texto), 2027, 2) is None
    assert insights.parcelas_futuras(*_fatura(texto)) == ([], {})
