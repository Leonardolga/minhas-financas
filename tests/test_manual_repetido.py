"""Lançado à mão e depois importado do extrato não pode ficar em dobro."""
from datetime import date
from types import SimpleNamespace as T

from db import Banco


def test_lancamento_a_mao_e_juntado_ao_do_extrato(tmp_path):
    b = Banco(tmp_path / "f.db")
    cat = b.listar_categorias("saida")[0]["id"]
    mao = b.criar_lancamento(date(2026, 12, 9), "feira", 50, "saida", cat, fixa=1)
    do_banco = [(0, T(data=date(2026, 12, 10), descricao="PIX FEIRA TESTE", valor=-50.0)),
                (1, T(data=date(2026, 12, 10), descricao="OUTRA LOJA", valor=-51.0)),
                (2, T(data=date(2026, 12, 20), descricao="LONGE DEMAIS", valor=-50.0))]
    achados = b.parecidos_manuais(do_banco)
    assert list(achados) == [0] and achados[0]["id"] == mao

    b.juntar_manual(mao, date(2026, 12, 10), "PIX FEIRA TESTE", "abc", "Itaú")
    (l,) = b.listar_lancamentos()
    assert (l["descricao"], l["data"], l["categoria_id"], l["fixa"]) == ("PIX FEIRA TESTE", date(2026, 12, 10), cat, 1)
    assert b.ja_importadas(["abc"], [], None) == {"abc"}
    assert b.parecidos_manuais(do_banco) == {}


def test_um_a_mao_casa_com_uma_transacao_so(tmp_path):
    b = Banco(tmp_path / "f.db")
    cat = b.listar_categorias("saida")[0]["id"]
    b.criar_lancamento(date(2026, 12, 10), "café", 8, "saida", cat)
    duas = [(i, T(data=date(2026, 12, 10), descricao="CAFE", valor=-8.0)) for i in (0, 1)]
    assert list(b.parecidos_manuais(duas)) == [0]
