from datetime import date

import repetidos


def l(i, desc, valor, dia=9, tipo="saida", conta=1, chave="x"):
    return {"id": i, "data": date(2026, 12, dia).isoformat(), "descricao": desc, "valor": valor, "tipo": tipo,
            "conta_id": conta, "chave_importacao": chave, "categoria": "Outras despesas"}


def ids(grupos):
    return [[x["id"] for x in g] for g in grupos]


def test_mesma_compra_escrita_de_dois_jeitos():
    assert repetidos.mesmo_nome("COMPRA DÉBITO ELCSS GARAGE PARK 0912", "GARAGE PARK")
    assert repetidos.mesmo_nome("COMPRA DÉBITO ELCSS CONCESSOFERN1012", "DA ELCSS CONCESSOFERN")
    assert repetidos.mesmo_nome("PIX ENVIADO MARIA SOUZA", "PIX TRANSF MARIA SOUZA 09/12")
    assert not repetidos.mesmo_nome("PIX ENVIADO MARIA SOUZA", "PIX ENVIADO JOAO LIMA")
    assert not repetidos.mesmo_nome("COMPRA DÉBITO 1234", "PAGAMENTO 99")  # sem nome não dá para saber


def test_acha_os_grupos_e_respeita_o_que_a_pessoa_disse():
    lancs = [l(1, "COMPRA DÉBITO ELCSS GARAGE PARK 0912", 20), l(2, "GARAGE PARK", 20),
             l(3, "GARAGE PARK", 20, dia=10),  # outro dia
             l(4, "GARAGE PARK", 20, conta=2),  # outra conta
             l(5, "MERCADO BOM", 20), l(6, "GARAGE PARK", 20, tipo="entrada")]
    assert ids(repetidos.achar(lancs)) == [[1, 2]]
    assert repetidos.achar(lancs, descartados={1, 2}) == []


def test_importar_reconhece_o_que_ja_entrou_com_outro_nome():
    existentes = [l(1, "GARAGE PARK", 20), l(2, "PADARIA SOL", 8)]
    novos = [(date(2026, 12, 9), "COMPRA DÉBITO ELCSS GARAGE PARK 0912", -20.0),
             (date(2026, 12, 9), "COMPRA DÉBITO ELCSS GARAGE PARK 0912", -20.0),  # a 2ª compra é nova
             (date(2026, 12, 9), "COMPRA DÉBITO ELCSS OUTRA LOJA 0912", -20.0)]
    assert repetidos.ja_no_app(novos, existentes, exatas=set()) == {0}


def test_importar_nao_usa_duas_vezes_o_que_ja_casou_pela_chave():
    existentes = [l(1, "GARAGE PARK", 20)]
    novos = [(date(2026, 12, 9), "GARAGE PARK", -20.0),  # casou pela chave
             (date(2026, 12, 9), "COMPRA DÉBITO ELCSS GARAGE PARK 0912", -20.0)]
    assert repetidos.ja_no_app(novos, existentes, exatas={0}) == set()


def test_banco_acha_apaga_a_copia_e_lembra_o_nao(tmp_path):
    from db import Banco
    from importador import Transacao
    b = Banco(tmp_path / "t.db")
    cat = next(c["id"] for c in b.listar_categorias() if c["tipo"] == "saida")
    conta = b.criar_conta("Banco", "Itaú")
    def item(t, chave):
        return {"data_": t.data, "descricao": t.descricao, "valor": abs(t.valor), "tipo": "saida",
                "categoria_id": cat, "chave": chave}

    ts = [Transacao(date(2026, 12, 9), "GARAGE PARK", -20.0)]
    b.importar([item(ts[0], "k1")], "Itaú", conta_id=conta)
    novas = [Transacao(date(2026, 12, 9), "COMPRA DÉBITO ELCSS GARAGE PARK 0912", -20.0)]
    assert b.ja_com_outro_nome(novas, conta, exatas=set()) == {0}
    b.importar([item(novas[0], "k2")], "Itaú", conta_id=conta)
    grupo, = b.repetidos()
    assert len(grupo) == 2
    b.nao_sao_repetidos([x["id"] for x in grupo])
    assert b.repetidos() == []
