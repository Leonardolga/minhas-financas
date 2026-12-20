import sys
from datetime import date
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from db import Banco  # noqa: E402


@pytest.fixture
def b(tmp_path):
    return Banco(tmp_path / "t.db")


def cat(b, nome):
    return next(c["id"] for c in b.listar_categorias() if c["nome"] == nome)


def test_categorias_iniciais(b):
    nomes = {c["nome"] for c in b.listar_categorias()}
    assert {"Salário", "Mercado", "Lazer"} <= nomes


def test_criar_e_resumir(b):
    b.criar_lancamento(date(2026, 12, 5), "Salário", 5000, "entrada", cat(b, "Salário"))
    b.criar_lancamento(date(2026, 12, 6), "Feira", 250.456, "saida", cat(b, "Mercado"))
    b.criar_lancamento(date(2026, 11, 6), "Feira", 100, "saida", cat(b, "Mercado"))
    r = b.resumo(2026, 12)
    assert r == {"entradas": 5000, "saidas": 250.46, "saldo": pytest.approx(4749.54)}
    assert len(b.listar_lancamentos(2026)) == 3


def test_validacoes(b):
    with pytest.raises(ValueError):
        b.criar_lancamento(date.today(), "x", 0, "saida", cat(b, "Mercado"))
    with pytest.raises(ValueError):
        b.criar_lancamento(date.today(), " ", 10, "saida", cat(b, "Mercado"))
    with pytest.raises(ValueError, match="tipo"):
        b.criar_lancamento(date.today(), "x", 10, "entrada", cat(b, "Mercado"))


def test_editar_excluir(b):
    i = b.criar_lancamento(date(2026, 1, 1), "A", 10, "saida", cat(b, "Lazer"))
    b.atualizar_lancamento(i, date(2026, 1, 2), "B", 20, "saida", cat(b, "Compras"))
    l = b.listar_lancamentos()[0]
    assert (l["descricao"], l["valor"], l["categoria"]) == ("B", 20, "Compras")
    b.excluir_lancamento(i)
    assert b.listar_lancamentos() == []


def test_categoria_em_uso_nao_exclui(b):
    b.criar_lancamento(date(2026, 1, 1), "A", 10, "saida", cat(b, "Lazer"))
    with pytest.raises(ValueError):
        b.excluir_categoria(cat(b, "Lazer"))
    nova = b.criar_categoria("Viagens", "saida")
    b.renomear_categoria(nova, "Viagem")
    b.excluir_categoria(nova)
    with pytest.raises(ValueError):
        b.criar_categoria("Lazer", "saida")


def test_orcamento_e_historico(b):
    assert not b.orcamento_visto()
    m = cat(b, "Mercado")
    assert b.salvar_orcamento({m: 800, cat(b, "Lazer"): None}) == 1
    assert b.obter_orcamento() == {m: 800}
    assert b.orcamento_visto()
    assert b.salvar_orcamento({m: 800}) == 0
    b.salvar_orcamento({m: 650})
    b.salvar_orcamento({m: None})
    h = b.historico_orcamento()
    assert [(x["valor_anterior"], x["valor_novo"]) for x in h] == [(650, None), (800, 650), (None, 800)]
    assert b.obter_orcamento() == {}


def test_provavel_poupanca(b):
    pp = cat(b, "Provável poupança")
    assert b.sugerir_categoria("TRANSFERÊNCIA ENVIADA TRANSFERÊNCIA ENVIADA", "saida") == pp
    i = b.criar_lancamento(date(2026, 1, 10), "TRANSFERÊNCIA ENVIADA TRANSFERÊNCIA ENVIADA", 200, "saida", pp)
    assert b.resumo(2026, 1)["saidas"] == 200  # continua nos totais
    assert b.listar_lancamentos()[0]["pessoa"] == "Provável poupança"


def test_regras_faturas_2026(b):
    nomes = {c["id"]: c["nome"] for c in b.listar_categorias()}
    casos = {
        "DELL": "Eletrônicos", "Panini Brasil LtdaBarue": "Mangás", "AETHONWEBCOMICSAETHONB": "Assinaturas",
        "SALGADOEAN-CTCORES": "Alimentação", "EBN *BATTLENETCURIT": "Jogos", "EBN*PLAYSTATICURITIBABR": "Jogos",
        "AutoPostoMar-CT": "Transporte", "NEXT ESTACIO-CT NTO": "Transporte", "AmazonPrimeBRSAOPAULOB": "Assinaturas",
        "AMAZON MARKETPLACESAO P": "Compras",
    }
    for desc, esperado in casos.items():
        assert nomes[b.sugerir_categoria(desc, "saida")] == esperado, desc


def test_aprender_regra_da_resposta(tmp_path):
    b = Banco(tmp_path / "t.db")
    nome = {c["id"]: c["nome"] for c in b.listar_categorias()}
    compras = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Compras")
    assert nome[b.sugerir_categoria("LOJA ZETA ARTIGOS", "saida")] == "Outras despesas"
    b.aprender_regra("LOJA ZETA ARTIGOS", compras)
    assert b.sugerir_categoria("LOJA ZETA ARTIGOS", "saida") == compras


def test_regras_para_compartilhar_sem_dados_pessoais(tmp_path):
    from datetime import date as d
    b = Banco(tmp_path / "t.db")
    cat = {(c["nome"], c["tipo"]): c["id"] for c in b.listar_categorias()}
    b.adicionar_nome_interno("Fulana de Tal")
    b.importar([
        {"data_": d(2026, 1, 5), "descricao": "LOJA ZETA ARTIGOS", "valor": 50, "tipo": "saida",
         "categoria_id": cat[("Compras", "saida")], "chave": "a"},
        {"data_": d(2026, 1, 6), "descricao": "PIX ENVIADO MARIA DE SOUZA", "valor": 80, "tipo": "saida",
         "categoria_id": cat[("Lazer", "saida")], "chave": "b"},
        {"data_": d(2026, 1, 7), "descricao": "SALARIO EMPRESA SECRETA", "valor": 5000, "tipo": "entrada",
         "categoria_id": cat[("Outras receitas", "entrada")], "chave": "c"},
    ], "Itaú")
    padroes = {r["padrao"] for r in b.regras_para_compartilhar()}
    assert "LOJA ZETA ARTIGOS" in padroes
    assert not any("MARIA" in p or "EMPRESA SECRETA" in p for p in padroes)


def test_regras_da_comunidade(tmp_path, monkeypatch):
    import json
    import db
    arq = tmp_path / "comunidade.json"
    arq.write_text(json.dumps({"regras": [
        {"padrao": "EMPRESA OMEGA", "categoria": "Saúde", "tipo": "saida"},
        {"padrao": "LOJA ZETA ARTIGOS", "categoria": "Pet", "tipo": "saida"},
        {"padrao": "ESTUDIO YOGA", "categoria": "Bem-estar", "tipo": "saida"}]}), encoding="utf-8")
    b = Banco(tmp_path / "t.db")
    compras = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Compras")
    b.aprender_regra("LOJA ZETA ARTIGOS", compras)  # escolha da pessoa antes da versão nova
    monkeypatch.setattr(db, "ARQ_COMUNIDADE", arq)
    b = Banco(tmp_path / "t.db")  # abrir de novo = versão nova chegando
    nome = {c["id"]: c["nome"] for c in b.listar_categorias()}
    assert nome[b.sugerir_categoria("PAGAMENTO DE BOLETO EMPRESA OMEGA S A", "saida")] == "Saúde"
    assert nome[b.sugerir_categoria("LOJA ZETA ARTIGOS", "saida")] == "Compras"  # a pessoa manda
    assert nome[b.sugerir_categoria("ESTUDIO YOGA CENTRO", "saida")] == "Bem-estar"  # categoria nova
    regra = next(r for r in b.listar_regras() if r["padrao"] == "EMPRESA OMEGA")
    b.excluir_regra(regra["id"])
    b = Banco(tmp_path / "t.db")
    assert nome[b.sugerir_categoria("EMPRESA OMEGA", "saida")] == "Outras despesas"  # apagada não volta
