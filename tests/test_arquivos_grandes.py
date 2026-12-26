"""Arquivos do tamanho dos de verdade (inventados): um ano de extrato em cada formato (~1.700 lançamentos) e
faturas de 4 cartões (titular + 3 adicionais, 165 compras) em PDF de várias páginas e em CSV."""
import sys
import time
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import arquivos_grandes as G  # noqa: E402
import conferencia  # noqa: E402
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


def test_extrato_na_aba_da_fatura_avisa_e_vice_versa():
    import pytest
    import faturas
    import importador
    pasta = Path(__file__).resolve().parent.parent / "app-android" / "test" / "amostras" / "grandes"
    pdfs = sorted(pasta.glob("*.pdf"))
    assert pdfs
    for f in pdfs:
        dados = f.read_bytes()
        if "fatura" in f.name.lower():
            assert faturas.ler_fatura(dados, f.name).itens
            with pytest.raises(ValueError, match="fatura do cartão"):
                importador.ler_extrato(f.name, dados)
        else:
            with pytest.raises(faturas.EhExtrato):
                faturas.ler_fatura(dados, f.name)
            assert importador.ler_extrato(f.name, dados).transacoes
    for f in sorted(pasta.glob("*.csv")):
        if "fatura" not in f.name.lower():
            with pytest.raises(faturas.EhExtrato):
                faturas.ler_fatura(f.read_bytes(), f.name)
    assert faturas.parece_extrato("Extrato de conta\nSaldo do dia 10,00")
    assert not faturas.parece_extrato("Total da fatura R$ 10,00\nPagamento mínimo\nSaldo do dia")


def test_um_ano_o_app_bate_com_o_extrato_em_qualquer_formato(tmp_path):
    """Importa o ano por um arquivo e reabre o mesmo ano em outro formato (nomes escritos de outro jeito):
    nada entra de novo, nada sobra e nada falta, em todos os meses."""
    from db import Banco

    b = Banco(tmp_path / "t.db")
    cat = {c["tipo"]: c["id"] for c in b.listar_categorias() if c["nome"].startswith("Outr")}
    conta = b.criar_conta("Conta", "Banco")
    primeiro = importador.ler_extrato("extrato.ofx", ARQUIVOS["extrato.ofx"]).transacoes
    b.importar([{"data_": t.data, "descricao": t.descricao, "valor": abs(t.valor), "tipo": t.tipo,
                 "categoria_id": cat[t.tipo], "chave": ch}
                for t, ch in zip(primeiro, importador.chave_importacao(primeiro, conta))], "Banco", conta_id=conta)
    for nome, e in ESPERADO.items():
        if e["tipo"] != "extrato":
            continue
        outro = importador.ler_extrato(nome, ARQUIVOS[nome])
        chaves = importador.chave_importacao(outro.transacoes, conta)
        ja = b.ja_importadas(chaves, importador.chave_importacao(outro.transacoes), conta)
        exatas = {i for i, ch in enumerate(chaves) if ch in ja}
        novas = set(range(len(chaves))) - exatas - b.ja_com_outro_nome(outro.transacoes, conta, exatas)
        r = b.conferir_extrato([outro.transacoes], conta)
        assert (nome, len(novas), len(r["sobram"]), len(r["faltam"])) == (nome, 0, 0, 0)
        assert conferencia.leitura(outro.saldos, outro.transacoes) == []
