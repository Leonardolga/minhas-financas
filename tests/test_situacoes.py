"""Situações de erro que o programa precisa perceber (dados inventados)."""
from datetime import date

import pytest

import contas_pagar
import db
import faturas
import importador
import sincronia

HOJE = date(2026, 12, 27)


@pytest.fixture
def b(tmp_path):
    return db.Banco(tmp_path / "f.db")


def _cat(b, nome, tipo="saida"):
    return next(c["id"] for c in b.listar_categorias(tipo) if c["nome"] == nome)


@pytest.mark.parametrize("nome", ["Cartão de crédito", "Transferência entre contas", "PIX", "Outras despesas"])
def test_categoria_usada_nas_contas_nao_muda(b, nome):
    with pytest.raises(ValueError, match="usa"):
        b.renomear_categoria(_cat(b, nome), "Outra coisa")
    with pytest.raises(ValueError, match="usa"):
        b.excluir_categoria(_cat(b, nome))
    assert _cat(b, nome)


def test_categoria_comum_ainda_muda(b):
    b.renomear_categoria(_cat(b, "Lazer"), "Diversão")
    b.excluir_categoria(_cat(b, "Diversão"))


def test_mesmo_nome_com_outra_grafia_nao_cria_outra(b):
    b.criar_categoria("Bicho", "saida")
    for nome in ("BICHO", "bícho"):
        with pytest.raises(ValueError, match="já existe"):
            b.criar_categoria(nome, "saida")
    b.criar_categoria("Bicho", "entrada")  # em outro tipo pode
    with pytest.raises(ValueError, match="já existe"):
        b.renomear_categoria(_cat(b, "Lazer"), "bicho")
    b.renomear_categoria(_cat(b, "Bicho"), "BICHO")  # ela mesma pode mudar a grafia


def test_planilha_conta_o_que_nao_deu_para_ler():
    texto = ("Data;Descrição;Valor\n01/12/2026;a;10\n31/02/2026;fantasma;99\n03/12/2026;c;abc\n"
             "04/12/2026;d;5\nSaldo final;;\n;Gerado pelo banco;\n05/12/2026;zero;0,00\n")
    e = importador.ler_extrato("a.csv", texto.encode())
    assert len(e.transacoes) == 2
    assert e.ignoradas == ["31/02/2026 fantasma 99", "03/12/2026 c abc"]


def _paga_em_dinheiro(b):
    contas_pagar.salvar(b, "Luz", 100, date(2026, 12, 10))
    conta = contas_pagar.listar(b)[0]
    contas_pagar.pagar(b, conta["id"], "2026-12", HOJE, 100, "dinheiro")
    return b.listar_lancamentos()[0]


def test_apagar_o_gasto_volta_a_conta_para_nao_paga(b):
    b.excluir_lancamento(_paga_em_dinheiro(b)["id"])
    assert not contas_pagar.do_mes(b, 2026, 12, HOJE)[0]["paga"]


def test_apagar_uma_copia_nao_desmarca(b):
    l = _paga_em_dinheiro(b)
    b.criar_lancamento(HOJE, "Luz", 100, "saida", l["categoria_id"])
    b.excluir_lancamento(l["id"])
    assert contas_pagar.do_mes(b, 2026, 12, HOJE)[0]["paga"]


def test_fatura_que_nao_fecha_e_apontada(b):
    itens = [faturas.ItemFatura(date(2026, 11, 10), "loja", 10.0)] * 2
    b.salvar_fatura(faturas.Fatura("Itaú", "1111", date(2026, 12, 1), date(2026, 11, 25), 10, 10, itens))
    b.salvar_fatura(faturas.Fatura("Itaú", "2222", date(2026, 12, 1), date(2026, 11, 25), 20, 20, itens))
    assert [(f["cartao"], f["total"], f["soma"]) for f in b.faturas_que_nao_fecham()] == [("1111", 10, 20)]


@pytest.mark.parametrize("valor", [0.001, float("nan"), float("inf")])
def test_valor_impossivel_e_recusado_com_recado(b, valor):
    with pytest.raises(ValueError, match="valor"):
        b.criar_lancamento(HOJE, "x", valor, "saida", _cat(b, "Lazer"))


def test_fatura_que_veio_pela_sincronizacao_guarda_o_gasto_e_nao_o_boleto(tmp_path):
    a, outro = db.Banco(tmp_path / "a.db"), db.Banco(tmp_path / "b.db")
    itens = [faturas.ItemFatura(date(2026, 11, 10), "loja", 10.0)] * 2
    a.salvar_fatura(faturas.Fatura("Itaú", "1111", date(2026, 12, 1), date(2026, 11, 25), 0, 20, itens))
    arquivo = tmp_path / "d.mfsync"
    sincronia.no_computador(a, arquivo, "senha123")
    sincronia.no_computador(outro, arquivo, "senha123")
    f = outro.listar_faturas()[0]
    assert (f["total_fatura"], f["total_lancamentos"]) == (0, 20)
    assert outro.faturas_que_nao_fecham() == []


def test_regras_trazidas_usam_a_categoria_que_so_muda_na_grafia(b):
    b.criar_categoria("Padaria do bairro", "saida")
    b.importar_regras({"regras": [{"padrao": "PAO EXEMPLO", "categoria": "PADARIA DO BAÍRRO", "tipo": "saida"}]})
    assert [c["nome"] for c in b.listar_categorias("saida") if "adaria" in c["nome"].lower()] == ["Padaria do bairro"]
