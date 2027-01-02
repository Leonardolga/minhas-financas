"""Arquivos com pedaços estragados e sincronização com marcas diferentes (dados inventados)."""
from datetime import date

import pytest

import db
import faturas
import graficos
import importador
import sincronia


def _ex(nome, texto):
    return importador.ler_extrato(nome, texto.encode())


@pytest.mark.parametrize("txt", ["10abc5", "-465;91", '-260"92', "12x", "abc"])
def test_valor_com_lixo_no_meio_nao_vira_outro_numero(txt):
    assert importador.valor_flex(txt) is None


@pytest.mark.parametrize("txt,v", [("R$ 1.234,56 D", -1234.56), ("(12,30)", -12.3), ("12,30-", -12.3),
                                   ("BRL 10,00", 10), ("+5,00", 5), ("10,00 C", 10), ("R$ -10,00", -10)])
def test_formatos_de_valor_continuam(txt, v):
    assert importador.valor_flex(txt) == v


def test_ofx_com_um_bloco_estragado_le_o_resto_e_avisa():
    bom = "<STMTTRN><DTPOSTED>2026120{}<TRNAMT>{}<MEMO>{}</STMTTRN>"
    e = _ex("a.ofx", "OFXHEADER:100\n<OFX><BANKTRANLIST>" + bom.format(1, "10.00", "a") + bom.format(2, "1abc", "b")
            + "<STMTTRN><DTPOSTED>2026ab03<TRNAMT>5.00<MEMO>c</STMTTRN><STMTTRN><TRNAMT>7.00<MEMO>d</STMTTRN>"
            + "</BANKTRANLIST></OFX>")
    assert [t.valor for t in e.transacoes] == [10.0]
    assert len(e.ignoradas) == 3


def test_csv_do_nubank_com_linha_estragada():
    e = _ex("a.csv", "Data,Valor,Identificador,Descrição\n01/12/2026,-10.00,i,a\nxx/12/2026,-5.00,j,b\n"
                     "02/12/2026,5abc,k,c\n")
    assert len(e.transacoes) == 1 and len(e.ignoradas) == 2


def test_csv_de_banco_conhecido_com_linha_estragada():
    e = _ex("a.csv", "Data,Hora,Tipo,Origem / Destino,Valor\n01/12/2026,10:00,Pix,Fulano,-10.00\n"
                     "31/02/2026,10:00,Pix,Beltrano,-5.00\n02/12/2026,10:00,Pix,Sicrano,abc\n")
    assert e.banco == "PicPay" and len(e.transacoes) == 1 and len(e.ignoradas) == 2


def test_fatura_csv_avisa_o_que_ficou_de_fora():
    f = faturas.ler_fatura("date,title,amount\n2026-11-01,Loja,10.00\n2026-11-0x,Outra,5.00\n2026-11-03,Mais,1abc\n"
                           .encode(), "Nubank_2026-12-10.csv")
    assert len(f.itens) == 1
    assert any("2 linhas" in a for a in f.avisos)


def test_grafico_da_meta_criada_depois_de_hoje_nao_quebra():
    meta = {"criada": "2027-01-05", "prazo": None, "inicial": 0, "alvo": 100, "usar_poupanca": 0}
    assert graficos.dados_meta(meta, [], date(2026, 12, 27)).empty


def test_metas_com_o_mesmo_nome_nao_entram(tmp_path):
    b = db.Banco(tmp_path / "f.db")
    i = b.salvar_meta("Viagem", 100)
    for nome in ("Viagem", "VIAGEM ", "viágem"):
        with pytest.raises(ValueError, match="já existe"):
            b.salvar_meta(nome, 200)
    b.salvar_meta("viagem", 300, meta_id=i)


def test_importado_so_de_um_lado_nao_fica_indo_e_voltando(tmp_path):
    a, b = db.Banco(tmp_path / "a.db"), db.Banco(tmp_path / "b.db")
    cat = next(c["id"] for c in a.listar_categorias("saida") if c["nome"] == "Lazer")
    a.importar([dict(data_=date(2026, 12, 2), descricao="CINEMA", valor=7.0, tipo="saida", categoria_id=cat,
                     chave="x")], "extrato")
    b.criar_lancamento(date(2026, 12, 2), "CINEMA", 7.0, "saida", cat)
    arq = tmp_path / "d"
    for x in (a, b, a, b):
        sincronia.no_computador(x, arq, "senha123")
    for x in (a, b):
        r = sincronia.no_computador(x, arq, "senha123")
        assert not any(r["recebido"].values()) and not any(r["enviado"].values())
    with b._conexao() as con:
        assert con.execute("SELECT chave_importacao FROM lancamentos").fetchone()[0]


def test_csv_com_linha_curta_nao_derruba_o_arquivo():
    e = _ex("a.csv", "Data,Hora,Tipo,Origem / Destino,Extra,Valor\n01/12/2026,10:00,Pix,Fulano,x,-10.00\n"
                     "02/12/2026,10:00,Pix,Beltrano,-5.00\n")
    assert len(e.transacoes) == 1 and len(e.ignoradas) == 1


def test_ano_e_valor_impossiveis_ficam_de_fora():
    e = _ex("a.csv", "Data;Descrição;Valor\n01/12/2026;a;10\n01/12/9026;b;10\n01/12/2026;c;999999999999\n")
    assert [t.descricao for t in e.transacoes] == ["a"] and len(e.ignoradas) == 2
    f = faturas.ler_fatura("date,title,amount\n2026-11-01,Loja,10.00\n2126-11-02,Outra,5.00\n".encode(),
                           "Nubank_2026-12-10.csv")
    assert [i.descricao for i in f.itens] == ["Loja"] and f.total_lancamentos == 10


def test_metas_repetidas_de_antes_continuam_editaveis(tmp_path):
    b = db.Banco(tmp_path / "m.db")
    b.salvar_meta("Viagem", 100)
    with b._conexao() as con:
        con.execute("INSERT INTO metas (nome, alvo_centavos, inicial_centavos, criada) VALUES ('Viagem', 1000, 0, '2026-12-01')")
    b.salvar_meta("Viagem", 300, meta_id=b.listar_metas()[0]["id"])
