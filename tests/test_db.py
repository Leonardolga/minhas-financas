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


def test_regras_gerais_e_pix_com_cartao(b):
    nome = {c["id"]: c["nome"] for c in b.listar_categorias()}

    def c(desc, tipo="saida"):
        return nome[b.sugerir_categoria(desc, tipo)]
    assert c("DÉBITO AUTOMÁTICO CREDICARD MC 1111-2222") == "Cartão de crédito"
    assert c("DÉBITO AUTOMÁTICO ITAU VISA 3333-4444") == "Cartão de crédito"
    assert c("PAGAMENTO DE BOLETO CPFL CIA FORCA LUZ") == "Contas e serviços"
    assert c("DÉBITO AUTOMÁTICO SISDEB SEGURO AUTO") == "Seguro"
    assert c("PAGAMENTO DE PIX QR RECEITA FEDERAL CODE") == "Impostos"
    assert c("SAQUE SAQUE BANCO24H 123456789") == "Saque em dinheiro"
    assert c("PAGAMENTO DE CAP PIC 3/60 CAPITALIZAÇÃO") == "Poupança"
    assert c("COMPRA DÉBITO ELCSS MERCADAO 0101") == "Mercado"
    assert c("PIX ENVIADO COM CARTÃO FULANO DE TAL") == "Transferência entre contas"
    assert c("CRÉDITO LIBERADO PARA CREDICARD AU 5555 PIX", "entrada") == "Transferência entre contas"


def test_importar_regras_de_arquivo(b):
    from datetime import date as d
    pix = next(c["id"] for c in b.listar_categorias("entrada") if c["nome"] == "PIX")
    b.criar_lancamento(d(2026, 3, 5), "PIX RECEBIDO FULANO INQUILINO TESTE", 900, "entrada", pix)
    b.criar_lancamento(d(2026, 3, 6), "PIX RECEBIDO CICLANA PARENTE TESTE", 500, "entrada", pix)
    n, nn, mudou = b.importar_regras({
        "regras": [{"padrao": "FULANO INQUILINO TESTE", "categoria": "aluguel recebido", "tipo": "entrada"}],
        "nomes_internos": ["Ciclana Parente Teste"]})
    assert (n, nn) == (1, 1) and mudou == 2
    cats = {c["id"]: c["nome"] for c in b.listar_categorias()}
    por_desc = {l["descricao"]: l["categoria"] for l in b.listar_lancamentos()}
    assert por_desc["PIX RECEBIDO FULANO INQUILINO TESTE"] == "Aluguel recebido"
    assert por_desc["PIX RECEBIDO CICLANA PARENTE TESTE"] == "Transferência entre contas"
    assert "Aluguel recebido" in cats.values()


# ---------------- Contas ----------------
import importador as I  # noqa: E402


def _importar(b, conta_id, transacoes, banco="Banco X"):
    chaves = I.chave_importacao(transacoes, conta_id)
    itens = [{"data_": t.data, "descricao": t.descricao, "valor": abs(t.valor), "tipo": t.tipo,
              "categoria_id": cat(b, "Outras despesas" if t.valor < 0 else "Outras receitas"), "chave": ch}
             for t, ch in zip(transacoes, chaves)]
    return b.importar(itens, origem=banco, conta_id=conta_id)


def test_migracao_cria_conta_para_extratos_antigos(tmp_path):
    import sqlite3
    b = Banco(tmp_path / "t.db")
    t = [I.Transacao(date(2026, 11, 3), "TARIFA", -30.0)]
    itens = [{"data_": t[0].data, "descricao": "TARIFA", "valor": 30.0, "tipo": "saida",
              "categoria_id": cat(b, "Outras despesas"), "chave": I.chave_importacao(t)[0]}]
    b.importar(itens, origem="Itaú")
    con = sqlite3.connect(tmp_path / "t.db")  # simula banco anterior às contas
    con.execute("UPDATE lancamentos SET conta_id = NULL")
    con.execute("DELETE FROM contas")
    con.execute("PRAGMA user_version = 12")
    con.commit()
    con.close()
    b = Banco(tmp_path / "t.db")
    contas = b.listar_contas()
    assert [c["nome"] for c in contas] == ["Itaú"] and contas[0]["lancamentos"] == 1
    cid = b.conta_do_extrato("Itaú", "0001/12345")  # conta antiga sem número é reaproveitada
    assert cid == contas[0]["id"]
    # o mesmo extrato de antes, agora com chave por conta, é reconhecido como já importado
    novas = I.chave_importacao(t, cid)
    assert b.ja_importadas(novas, I.chave_importacao(t), cid) == set(novas)


def test_mesma_transacao_em_dois_bancos_nao_some(b):
    t = [I.Transacao(date(2026, 11, 3), "TARIFA PACOTE", -30.0)]
    a, c = b.criar_conta("Itaú", "Itaú"), b.criar_conta("Bradesco", "Bradesco")
    assert _importar(b, a, t) == 1
    assert _importar(b, c, t) == 1
    assert _importar(b, c, t) == 0
    assert len(b.listar_lancamentos(conta_id=c)) == 1 and len(b.listar_lancamentos()) == 2


def test_transferencia_entre_contas(b):
    a, c = b.criar_conta("Itaú"), b.criar_conta("Nubank")
    _importar(b, a, [I.Transacao(date(2026, 11, 3), "PIX ENVIADO LEO", -500.0),
                     I.Transacao(date(2026, 11, 3), "MERCADO", -500.0)])
    _importar(b, c, [I.Transacao(date(2026, 11, 4), "Transferência recebida pelo Pix - LEO", 500.0)])
    pares = b.transferencias_entre_contas()
    assert len(pares) == 1
    s, e = pares[0]
    assert s["descricao"] == "PIX ENVIADO LEO" and e["conta"] == "Nubank"
    b.confirmar_transferencia(s["id"], e["id"])
    assert b.transferencias_entre_contas() == []
    assert b.resumo(2026, 11)["entradas"] == 0  # não conta mais
    b.aplicar_transferencias_internas()  # não desfaz o par confirmado
    assert b.resumo(2026, 11)["entradas"] == 0
    b.desfazer_transferencia(e["id"])
    assert b.resumo(2026, 11)["entradas"] == 500
    pares = b.transferencias_entre_contas()
    b.descartar_transferencia(pares[0][0]["id"], pares[0][1]["id"])
    assert b.transferencias_entre_contas() == []


def test_conta_renomear_e_excluir(b):
    a = b.criar_conta("Itaú")
    with pytest.raises(ValueError):
        b.criar_conta("Itaú")
    b.renomear_conta(a, "Itaú salário")
    b.criar_lancamento(date(2026, 11, 5), "Feira", 50, "saida", cat(b, "Mercado"), conta_id=a)
    assert b.listar_lancamentos()[0]["conta"] == "Itaú salário"
    b.excluir_conta(a)
    assert b.listar_lancamentos()[0]["conta"] is None and b.listar_contas() == []


def test_metas_e_categorias_fixas(b):
    with pytest.raises(ValueError):
        b.salvar_meta("", 100)
    mid = b.salvar_meta("Viagem", 5000, date(2027, 6, 30), inicial=800)
    b.salvar_meta("Viagem para a praia", 6000, date(2027, 6, 30), inicial=800, meta_id=mid)
    m = b.listar_metas()[0]
    assert (m["nome"], m["alvo"], m["prazo"], m["usar_poupanca"]) == ("Viagem para a praia", 6000, "2027-06-30", 1)
    assert m["parte"] == 100
    b.salvar_meta("Viagem para a praia", 6000, None, inicial=800, meta_id=mid, parte=60)
    assert b.listar_metas()[0]["parte"] == 60
    b.excluir_meta(mid)
    assert b.listar_metas() == []
    assert "Moradia" in b.categorias_fixas()
    b.definir_categorias_fixas(["Moradia", "Lazer"])
    assert b.categorias_fixas() == ("Lazer", "Moradia")


def test_calculadora_cadastra_edita_e_exclui(b):
    s = b.salvar_item_calculadora("saldo", "Salário", 3000)
    c = b.salvar_item_calculadora("conta", "Aluguel", 1200, dia=10)
    b.salvar_item_calculadora("conta", "Luz", 150.5)
    with pytest.raises(ValueError):
        b.salvar_item_calculadora("conta", "", 10)
    with pytest.raises(ValueError):
        b.salvar_item_calculadora("conta", "Água", 0)
    b.salvar_item_calculadora("conta", "Aluguel novo", 1300, dia=5, item_id=c)
    itens = b.listar_calculadora()
    assert [(i["nome"], i["valor"], i["dia"]) for i in itens if i["tipo"] == "conta"] == \
        [("Aluguel novo", 1300, 5), ("Luz", 150.5, None)]
    b.excluir_item_calculadora(s)
    assert [i["tipo"] for i in b.listar_calculadora()] == ["conta", "conta"]


def test_calculadora_destinos_da_sobra(b):
    r = b.salvar_item_calculadora("destino", "Reserva de emergência", 500)
    g = b.salvar_item_calculadora("destino", "Presente", 150, grupo="Gasto extra")
    b.salvar_item_calculadora("conta", "Luz", 100, grupo="Gasto extra")  # grupo só vale para destino
    itens = {i["nome"]: i for i in b.listar_calculadora()}
    assert itens["Reserva de emergência"]["grupo"] == "Reserva"
    assert itens["Presente"]["grupo"] == "Gasto extra"
    assert itens["Luz"]["grupo"] is None
    b.salvar_item_calculadora("destino", "Presente da mãe", 200, item_id=g, grupo="Reserva")
    assert {i["nome"]: i["grupo"] for i in b.listar_calculadora()}["Presente da mãe"] == "Reserva"
    b.excluir_item_calculadora(r)
    assert "Reserva de emergência" not in {i["nome"] for i in b.listar_calculadora()}


def test_mudar_categoria_de_varios(b):
    a = b.criar_lancamento(date(2026, 12, 5), "PG *99 RIDE", 20, "saida", cat(b, "Outras despesas"))
    c = b.criar_lancamento(date(2026, 12, 6), "PG *99 RIDE", 25, "saida", cat(b, "Outras despesas"))
    e = b.criar_lancamento(date(2026, 12, 6), "Reembolso", 30, "entrada", cat(b, "Outras receitas"))
    assert b.mudar_categoria_lancamentos([a, c, e], cat(b, "Transporte")) == 2  # a entrada não muda
    por_id = {l["id"]: l["categoria"] for l in b.listar_lancamentos()}
    assert por_id[a] == por_id[c] == "Transporte" and por_id[e] == "Outras receitas"
    b.excluir_lancamentos([a, c])
    assert [l["id"] for l in b.listar_lancamentos()] == [e]


def test_categoria_comeca_com_maiuscula(tmp_path):
    import sqlite3
    caminho = tmp_path / "f.db"
    b = Banco(caminho)
    cid = b.criar_categoria("cabeleireiro", "saida")
    assert {c["id"]: c["nome"] for c in b.listar_categorias()}[cid] == "Cabeleireiro"
    b.renomear_categoria(cid, "salão")
    assert {c["id"]: c["nome"] for c in b.listar_categorias()}[cid] == "Salão"
    # banco antigo com nome minúsculo e na lista de fixas: a migração corrige os dois
    b.definir_categorias_fixas(["Salão"])
    con = sqlite3.connect(caminho)
    con.execute("UPDATE categorias SET nome = 'barbearia' WHERE id = ?", (cid,))
    con.execute("UPDATE config SET valor = '[\"barbearia\"]' WHERE chave = 'categorias_fixas'")
    con.execute("PRAGMA user_version = 16")
    con.commit(); con.close()
    b2 = Banco(caminho)
    assert {c["id"]: c["nome"] for c in b2.listar_categorias()}[cid] == "Barbearia"
    assert b2.categorias_fixas() == ["Barbearia"] or "Barbearia" in b2.categorias_fixas()


def test_emoji_escolhido_para_a_categoria(tmp_path):
    import visual
    from db import Banco
    b = Banco(tmp_path / "f.db")
    cid = b.criar_categoria("viagens da família", "saida", "🧳")
    assert b.icones_categorias() == {"Viagens da família": "🧳"}
    b.renomear_categoria(cid, "Passeios")
    assert b.icones_categorias() == {"Passeios": "🧳"}
    visual.definir_escolhidos(b.icones_categorias())
    assert visual.icone("Passeios") == "🧳" and visual.icone("Mercado") == "🛒"
    b.definir_icone_categoria(cid, None)
    assert b.icones_categorias() == {}
    mercado = next(c for c in b.listar_categorias("saida") if c["nome"] == "Mercado")
    b.definir_icone_categoria(mercado["id"], "🍎")
    visual.definir_escolhidos(b.icones_categorias())
    assert visual.icone("Mercado") == "🍎"
    visual.definir_escolhidos({})
    assert len(visual.todos_emojis()) >= 150
