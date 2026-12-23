"""Arquivos do tamanho dos de verdade (inventados): um ano de extrato em cada formato (~1.700 lançamentos) e
faturas de 4 cartões (titular + 3 adicionais, 165 compras) em PDF de várias páginas e em CSV."""
import sys
import time
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import arquivos_grandes as G  # noqa: E402
import faturas  # noqa: E402
import importador  # noqa: E402

ARQUIVOS, ESPERADO = G.gerar()


@pytest.mark.parametrize("nome", [n for n, e in ESPERADO.items() if e["tipo"] == "extrato"])
def test_extrato_grande(nome):
    e = ESPERADO[nome]
    t0 = time.time()
    ex = importador.ler_extrato(nome, ARQUIVOS[nome])
    assert time.time() - t0 < 30
    assert ex.banco == e["banco"]
    assert len(ex.transacoes) == e["n"]
    assert round(sum(t.valor for t in ex.transacoes if t.valor > 0), 2) == e["entradas"]
    assert round(sum(t.valor for t in ex.transacoes if t.valor < 0), 2) == e["saidas"]
    assert ex.saldo == e["saldo"]
    assert str(max(t.data for t in ex.transacoes)) == e["ultimo"]
    # nada importado duas vezes nem perdido: cada lançamento tem a sua chave
    assert len(set(importador.chave_importacao(ex.transacoes))) == e["n"]


@pytest.mark.parametrize("nome", [n for n, e in ESPERADO.items() if e["tipo"] == "fatura"])
def test_fatura_longa_com_varios_cartoes(nome):
    e = ESPERADO[nome]
    t0 = time.time()
    f = faturas.ler_fatura(ARQUIVOS[nome], nome)
    assert time.time() - t0 < 30
    assert f.banco == e["banco"]
    assert len(f.itens) == e["n"]
    assert round(sum(i.valor for i in f.itens), 2) == e["total"]
    assert not f.estranhas
    if e["por_cartao"]:
        partes = faturas.dividir_por_cartao(f)
        assert {p.cartao: {"n": len(p.itens), "total": round(sum(i.valor for i in p.itens), 2)} for p in partes} \
            == e["cartoes"]
        assert round(sum(p.total_fatura for p in partes), 2) == f.total_fatura


def test_itau_com_adicionais_confere_subtotais():
    f = faturas.ler_fatura(ARQUIVOS["fatura-itau.pdf"])
    assert f.confere and not f.generica
    for final, c in ESPERADO["fatura-itau.pdf"]["cartoes"].items():
        if final != f.cartao:  # o do titular tem também o seguro, fora do subtotal do cartão
            assert f.subtotais[final] == c["total"]
