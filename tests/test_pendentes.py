from db import Banco


def _lanc(b, dia, desc, valor, cat="Outras despesas"):
    with b._conexao() as con:
        cid = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = 'saida'", (cat,)).fetchone()[0]
        con.execute("INSERT INTO lancamentos (data, descricao, valor_centavos, tipo, categoria_id) VALUES (?, ?, CAST(ROUND(? * 100) AS INTEGER), 'saida', ?)",
                    (f"2026-05-{dia:02d}", desc, valor, cid))


def test_pendentes_agrupa_categoriza_aprende_e_desfaz(tmp_path):
    b = Banco(tmp_path / "f.db")
    for dia in (1, 2, 3):
        _lanc(b, dia, "COMPRA DEBITO QUIOSQUE INVENTADO", 10)
    _lanc(b, 4, "ATELIER DE MENTIRA", 500)
    grupos = b.pendentes()
    assert [g["vezes"] for g in grupos] == [3, 1] and grupos[0]["total"] == 30
    lazer = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Lazer")
    feito = b.categorizar_pendente(grupos[0], lazer)
    assert len(b.pendentes()) == 1
    assert b.sugerir_categorias([("COMPRA DEBITO QUIOSQUE INVENTADO", "saida")]) == [lazer]
    b.desfazer_pendente(feito)
    assert [g["vezes"] for g in b.pendentes()] == [3, 1]
    assert b.sugerir_categorias([("COMPRA DEBITO QUIOSQUE INVENTADO", "saida")]) != [lazer]


def test_pendentes_guarda_a_frequencia_e_desfaz(tmp_path):
    b = Banco(tmp_path / "f.db")
    for dia in (1, 2):
        _lanc(b, dia, "COMPRA DEBITO QUIOSQUE INVENTADO", 10)
    lazer = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Lazer")
    marcas = lambda: [l["fixa"] for l in b.listar_lancamentos()]
    feito = b.categorizar_pendente(b.pendentes()[0], lazer, 0)
    assert marcas() == [0, 0]
    b.desfazer_pendente(feito)
    assert marcas() == [None, None]
    b.categorizar_pendente(b.pendentes()[0], lazer)
    assert marcas() == [None, None]


def test_pendentes_marca_so_a_compra_escolhida(tmp_path):
    b = Banco(tmp_path / "f.db")
    for dia in (1, 2, 3):
        _lanc(b, dia, "COMPRA DEBITO QUIOSQUE INVENTADO", 10)
    lazer = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Lazer")
    grupo = b.pendentes()[0]
    um = grupo["linhas"][0][1]
    b.categorizar_pendente(grupo, lazer, {um: 2})
    assert {l["id"]: l["fixa"] for l in b.listar_lancamentos()} == {i: (2 if i == um else None) for _, i in grupo["linhas"]}
