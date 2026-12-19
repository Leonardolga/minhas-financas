import sys
from datetime import date
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from db import Banco  # noqa: E402
from faturas import Fatura, ItemFatura, e_fatura  # noqa: E402


@pytest.fixture
def b(tmp_path):
    return Banco(tmp_path / "t.db")


def _fatura(venc=date(2026, 3, 1)):
    f = Fatura("Itaú", "1234", venc, date(2026, 2, 22), 100.0, 130.0)
    f.itens = [
        ItemFatura(date(2026, 2, 8), "Steam", 50.0),
        ItemFatura(date(2026, 2, 4), "AMAZON BR DIGITAL", 29.9, "01/12"),
        ItemFatura(date(2026, 2, 20), "DISCORD* NITROMONTHLY", 50.1, internacional=True),
    ]
    return f


def test_salvar_e_ler_fatura(b):
    fid, substituiu = b.salvar_fatura(_fatura())
    assert not substituiu
    assert [f["vencimento"] for f in b.listar_faturas(2026, 3)] == ["2026-03-01"]
    assert b.listar_faturas(2026, 4) == []
    itens = b.itens_fatura([fid])
    assert {i["descricao"]: i["categoria"] for i in itens} == {
        "Steam": "Jogos", "AMAZON BR DIGITAL": "Compras", "DISCORD* NITROMONTHLY": "Assinaturas"}
    assert 2026 in b.anos_disponiveis()


def test_reimportar_substitui_e_mantem_categoria_editada(b):
    fid, _ = b.salvar_fatura(_fatura())
    lazer = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Lazer")
    amazon = next(i for i in b.itens_fatura([fid]) if i["descricao"] == "AMAZON BR DIGITAL")
    b.mudar_categoria_item_fatura(amazon["id"], lazer)
    fid2, substituiu = b.salvar_fatura(_fatura())
    assert substituiu and len(b.listar_faturas()) == 1
    itens = b.itens_fatura([fid2])
    assert len(itens) == 3
    assert next(i for i in itens if i["descricao"] == "AMAZON BR DIGITAL")["categoria"] == "Lazer"


def test_categoria_usada_em_fatura_nao_exclui(b):
    b.salvar_fatura(_fatura())
    jogos = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Jogos")
    with pytest.raises(ValueError):
        b.excluir_categoria(jogos)


def test_reconhece_texto_de_fatura():
    assert e_fatura("Total desta fatura 10,00\nLançamentos: compras e saques")
    assert e_fatura("Totaldestafatura 10,00\nLançamentos:compras esaques")
    assert not e_fatura("Data Lançamentos Razão Social")
