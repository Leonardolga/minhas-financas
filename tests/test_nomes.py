from datetime import date

import db
import insights
import nomes


def test_certo_duvida_e_diferente():
    assert nomes.parecidos("PADARIAZINHA CENTRAL", "PADARIAZINHACENTRAL") == "certo"
    assert nomes.parecidos("CONSTRUTORA AZU", "CONSTRUTORA AZULAO") == "certo"  # cortado no meio da palavra
    assert nomes.parecidos("OFICINA ZEZE LTDA", "OFICINA ZEZE") == "certo"
    assert nomes.parecidos("SUPERMERCADO BOA", "SUPERMERCADO BELA") is None
    assert nomes.parecidos("SUPERMERCADO", "SUPERMERCADO BELA") is None
    assert nomes.parecidos("ZANZIBAR ROSA", "ZANZIBAR LIRIO") == "duvida"
    assert nomes.parecidos("PESSOA ANA SILVA SOUZA", "PESSOA ANA SILVA SOUSA") == "duvida"
    assert nomes.parecidos("PESSOA ANA SILVA", "ANA SILVA") is None
    assert nomes.parecidos("NETFLIX", "NETFLIX COM") == "certo"
    assert nomes.parecidos("ACADEMIA SMART", "ACADEMIA TESTE") is None


def test_grupos_respostas_e_categoria(tmp_path):
    b = db.Banco(tmp_path / "f.db")
    cats = {c["nome"]: c["id"] for c in b.listar_categorias("saida")}

    def novo(desc, cat="Outras despesas", mes=10):
        return b.criar_lancamento(data_=date(2026, mes, 5), descricao=desc, valor=10.0, tipo="saida",
                                  categoria_id=cats[cat])

    novo("CONSTRUTORA AZULAO")
    novo("CONSTRUTORA AZU", mes=11)
    novo("ZANZIBAR ROSA", "Lazer")
    novo("ZANZIBAR LIRIO")
    grupos, perguntas = b.grupos_de_nomes()
    assert len(grupos) == 1 and len(grupos[0]["variantes"]) == 2
    assert len(perguntas) == 1
    insights.definir_apelidos(b.nomes_parecidos()[0])
    assert insights._chave_recorrente("CONSTRUTORA AZU") == insights._chave_recorrente("CONSTRUTORA AZULAO")
    insights.definir_apelidos({})

    # trocar a categoria de um muda o outro nome do grupo
    b.mudar_iguais("CONSTRUTORA AZULAO", "saida", cats["Outras despesas"], cats["Moradia"])
    por_desc = {l["descricao"]: l["categoria"] for l in b.listar_lancamentos()}
    assert por_desc["CONSTRUTORA AZU"] == "Moradia"

    p = perguntas[0]
    b.juntar_nomes(p["a"], p["b"])
    grupos, perguntas = b.grupos_de_nomes()
    assert len(grupos) == 2 and not perguntas
    g = next(g for g in grupos if "ZANZIBAR" in g["chave"])
    b.mudar_categoria_grupo(g["chave"], "saida", cats["Compras"])
    assert {l["categoria"] for l in b.listar_lancamentos() if "ZANZI" in l["descricao"]} == {"Compras"}
    b.separar_nome(g["variantes"][0]["chave"])
    assert len(b.grupos_de_nomes()[0]) == 1
    # nome cortado de outro jeito já nasce na categoria do grupo
    assert b.sugerir_categoria("CONSTRUTORA AZUL", "saida") == cats["Moradia"]
