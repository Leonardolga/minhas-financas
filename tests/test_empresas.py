"""Base de empresas. Só nomes de redes conhecidas e nomes inventados."""
from datetime import date

import dicas
import empresas
from db import Banco


def cat(desc):
    e = empresas.consultar(desc)
    return (e.categoria, e.claro) if e else None


def test_nome_da_loja_dentro_da_descricao():
    assert empresas.loja("COMPRA DÉBITO ELCSS CACAU SHOW 2706") == "CACAU SHOW"
    assert empresas.loja("PAGAMENTO DE BOLETO PADARIA EXEMPLO LTDA ME") == "PADARIA EXEMPLO"
    assert empresas.loja("PAGAMENTO DE PIX QR PADARIA CODE EXEMPLO S/A") == "PADARIA EXEMPLO"
    assert empresas.loja("Transferência enviada pelo Pix - PADARIA EXEMPLO - 00.000.000/0001-91 - BANCO X") == "PADARIA EXEMPLO"
    assert empresas.loja("MC DONALDS -CT CAMPINAS") == "MC DONALDS"


def test_redes_e_nomes_cortados():
    assert cat("COMPRA DÉBITO CACAU SHOW") == ("Alimentação", True)
    assert cat("COMPRA DÉBITO ELCSS CHURRASCARI1407") == ("Alimentação", True)
    assert cat("DROGARIA QUE NAO EXISTE XYZ") == ("Farmácia", True)
    assert cat("AUTOPOSTOEXEMPLO") == ("Transporte", True)


def test_pessoa_e_nome_vago_ficam_sem_palpite():
    assert cat("PIX ENVIADO JOANA DA SILVA PEREIRA") is None
    assert cat("PIX ENVIADO MARIA DE SOUZA") is None
    assert cat("COMPRA DÉBITO SILVA") is None
    assert cat("COMPRA DÉBITO XQZWK") is None


def test_regra_da_pessoa_vale_antes_e_so_muda_o_antigo_com_permissao(tmp_path, monkeypatch):
    b = Banco(tmp_path / "f.db")
    nomes = {c["id"]: c["nome"] for c in b.listar_categorias()}
    assert nomes[b.sugerir_categoria("COMPRA DÉBITO CACAU SHOW", "saida")] == "Alimentação"
    ids = {(c["nome"], c["tipo"]): c["id"] for c in b.listar_categorias()}
    outras, lazer = ids["Outras despesas", "saida"], ids["Lazer", "saida"]
    b.criar_lancamento(date(2026, 1, 5), "COMPRA DÉBITO CACAU SHOW", 10, "saida", outras)
    b.criar_lancamento(date(2026, 1, 6), "PIX ENVIADO JOANA DA SILVA PEREIRA", 10, "saida", ids["PIX", "saida"])
    achados = b.reconhecer_empresas()
    assert [(a["descricao"], a["categoria"]) for a in achados] == [("COMPRA DÉBITO CACAU SHOW", "Alimentação")]
    assert b.listar_lancamentos()[-1]["categoria"] == "Outras despesas"
    assert b.aplicar_empresas(achados) == 1
    assert b.reconhecer_empresas() == []
    b.aprender_regra("COMPRA DÉBITO CACAU SHOW", lazer)
    assert b.sugerir_categoria("COMPRA DÉBITO CACAU SHOW", "saida") == lazer


def test_sem_o_arquivo_o_app_continua(monkeypatch):
    monkeypatch.setattr(empresas, "_base", lambda: None)
    assert empresas.consultar("CACAU SHOW") is None


def test_palpite_so_com_categoria_que_existe():
    assert dicas.pistas("COMPRA DÉBITO CACAU SHOW", 10, None, {"Alimentação"})[0] == "Alimentação"
    assert dicas.pistas("COMPRA DÉBITO KOPENHAGEN", 10, None, {"Lazer"})[0] is None
