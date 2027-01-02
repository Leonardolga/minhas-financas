"""Reavaliação de 31/12: baixa sozinha só quando não há dúvida, orçamento de categoria excluída não volta,
e o mês sem lançamentos não mostra quedas de 100%."""
from datetime import date

import pytest

import contas_pagar as cp
import orcamento
from db import Banco


def _marcou(tmp_path, conta, gasto, valor=310.0):
    b = Banco(tmp_path / "f.db")
    cp.salvar(b, conta, 400, date(2027, 1, 10))
    b.criar_lancamento(date(2027, 1, 9), gasto, valor, "saida", b.achar_categoria("Compras", "saida"), origem="Itaú")
    return b, cp.marcar_pelo_extrato(b, date(2027, 1, 11))


@pytest.mark.parametrize("conta, gasto", [("Aluguel da casa", "CASA DAS TINTAS"),
                                          ("Escola Santa Maria", "FARMACIA SANTA MARIA")])
def test_uma_palavra_em_comum_com_valor_diferente_so_pergunta(tmp_path, conta, gasto):
    b, feitas = _marcou(tmp_path, conta, gasto)
    assert feitas == []
    assert [s["conta"]["nome"] for s in cp.sugestoes(b, date(2027, 1, 11))] == [conta]


@pytest.mark.parametrize("conta, gasto, valor", [("Internet Fibra Sol", "INTERNET FIBRA SOL LTDA", 470.0),
                                                 ("Aluguel da casa", "PIX ALUGUEL IMOVEL", 400.0)])
def test_nome_inteiro_ou_valor_certo_marca_sozinho(tmp_path, conta, gasto, valor):
    assert [f["nome"] for f in _marcou(tmp_path, conta, gasto, valor)[1]] == [conta]


def test_categoria_excluida_nao_devolve_o_orcamento_ao_recriar(tmp_path):
    b = Banco(tmp_path / "f.db")
    cid = b.criar_categoria("Viagem", "saida")
    outra = b.achar_categoria("Lazer", "saida")
    for c in (cid, outra):
        orcamento.definir(b, c, 100, "2027-01")
        orcamento.definir(b, c, 150, "2027-02")
    b.excluir_categoria(cid)
    nova = b.criar_categoria("Viagem", "saida")
    assert nova not in orcamento.do_mes(b, "2027-02")
    assert orcamento.do_mes(b, "2027-02")[outra] == 150


def test_mes_novo_abre_no_mes_atual_sem_quedas_de_100(tmp_path, monkeypatch):
    from pathlib import Path

    from streamlit.testing.v1 import AppTest

    import perfis
    monkeypatch.setattr(perfis.Perfil.__init__, "__defaults__", (tmp_path,))  # nada vai para a pasta do app
    b = Banco(perfis.criar("Teste", tmp_path).banco)
    hoje = date.today()
    for atras in (1, 2):  # dois meses de histórico
        ano, mes = divmod(hoje.year * 12 + hoje.month - 1 - atras, 12)
        b.criar_lancamento(date(ano, mes + 1, 8), "ALUGUEL INVENTADO", 900, "saida",
                           b.achar_categoria("Moradia", "saida"), origem="Itaú")
    cp.salvar(b, "Internet de casa", 99, date(hoje.year, hoje.month, 28))
    for chave in ("tour_visto", "guia_dispensado"):
        b.definir_config(chave, "999")
    tela = AppTest.from_file(str(Path(__file__).parent.parent / "app.py"), default_timeout=60)
    tela.session_state["perfil"] = "Teste"
    tela.session_state["celular_ok"] = True
    tela.run()
    assert not tela.exception
    assert tela.session_state["periodo_Teste"] == (hoje.year, hoje.month)
    assert [m.label for m in tela.metric if "100" in (m.delta or "")] == []
    assert any("Falta pagar neste mês" in e.label for e in tela.expander)
    linhas = {m.label: list(m.proto.chart_data) for m in tela.metric}
    assert linhas["Saídas"][-1] == 900  # a linha para no último mês com lançamentos, sem despencar
    assert linhas["Previsão de gastos"] == []


def test_excluir_categoria_de_conta_a_pagar_pede_para_trocar_antes(tmp_path):
    b = Banco(tmp_path / "f.db")
    cid = b.criar_categoria("Bicho", "saida")
    cp.salvar(b, "Ração inventada", 80, date(2027, 1, 3), None, categoria="Bicho")
    with pytest.raises(ValueError, match="Ração inventada"):
        b.excluir_categoria(cid)
    assert b.achar_categoria("Bicho", "saida") == cid


def test_excluir_categoria_limpa_conta_encerrada_anotado_e_marca_de_fixa(tmp_path):
    b = Banco(tmp_path / "f.db")
    cid = b.criar_categoria("Bicho", "saida")
    conta = cp.salvar(b, "Vacina inventada", 80, date(2027, 1, 3), 1, categoria="Bicho")
    cp.pagar(b, conta, "2027-01", date(2027, 1, 3), 80, "banco")
    b.salvar_previsto(date(2027, 2, 3), "Banho", 50, "saida", "Bicho")
    b.definir_categorias_fixas(list(b.categorias_fixas()) + ["Bicho"])
    b.excluir_categoria(cid)
    assert cp.listar(b)[0]["categoria"] == ""
    assert "Bicho" not in b.categorias_fixas()
    with b._conexao() as con:
        assert [r[0] for r in con.execute("SELECT categoria FROM previstos")] == [""]
