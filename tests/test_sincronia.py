import json
from datetime import date

import levar_celular
import sincronia
from db import Banco


def _cat(b, nome, tipo="saida"):
    with b._conexao() as con:
        return con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = ?", (nome, tipo)).fetchone()[0]


def _sql(b, sql, *args):
    with b._conexao() as con:
        return [tuple(r) for r in con.execute(sql, args).fetchall()]


def _sinc(b, arquivo):
    with b._conexao() as con:
        return sincronia.sincronizar(con, arquivo, "senha-teste")


def _lanc(b, dia, desc, valor):
    _sql(b, "INSERT INTO lancamentos (data, descricao, valor_centavos, tipo, categoria_id) VALUES (?, ?, CAST(ROUND(? * 100) AS INTEGER), 'saida', ?)",
         f"2026-05-{dia:02d}", desc, valor, _cat(b, "Lazer"))


def _tudo(b):
    return _sql(b, "SELECT l.descricao, l.valor, c.nome FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id"
                   " ORDER BY l.descricao, l.valor")


def test_sincroniza_novidades_mudancas_e_exclusoes(tmp_path):
    pc, cel = Banco(tmp_path / "pc.db"), Banco(tmp_path / "cel.db")
    _lanc(pc, 1, "CINEMA INVENTADO", 40)
    _lanc(pc, 2, "PADARIA INVENTADA", 12)
    _lanc(pc, 2, "PADARIA INVENTADA", 12)  # duas iguais continuam duas
    arq, r = _sinc(pc, None)
    assert r["enviado"]["novos"] == 3
    _lanc(cel, 3, "LIVRO INVENTADO", 30)
    arq, r = _sinc(cel, arq)
    assert r["recebido"]["novos"] == 3 and r["enviado"]["novos"] == 1
    arq, r = _sinc(pc, arq)
    assert _tudo(pc) == _tudo(cel) and len(_tudo(pc)) == 4

    # apaga no PC, muda a categoria no celular: os dois refletem
    _sql(pc, "DELETE FROM lancamentos WHERE descricao = 'CINEMA INVENTADO'")
    _sql(cel, "UPDATE lancamentos SET categoria_id = ? WHERE descricao = 'LIVRO INVENTADO'", _cat(cel, "Outras despesas"))
    arq, _ = _sinc(pc, arq)
    arq, r = _sinc(cel, arq)
    assert r["recebido"]["apagados"] == 1
    arq, r = _sinc(pc, arq)
    assert r["recebido"]["mudados"] == 1
    assert _tudo(pc) == _tudo(cel) == [("LIVRO INVENTADO", 30.0, "Outras despesas"),
                                       ("PADARIA INVENTADA", 12.0, "Lazer"), ("PADARIA INVENTADA", 12.0, "Lazer")]


def test_conflito_vale_o_mais_recente_e_senha_errada_nao_mexe(tmp_path):
    pc, cel = Banco(tmp_path / "pc.db"), Banco(tmp_path / "cel.db")
    _lanc(pc, 1, "CINEMA INVENTADO", 40)
    arq, _ = _sinc(pc, None)
    arq, _ = _sinc(cel, arq)
    _sql(cel, "UPDATE lancamentos SET categoria_id = ?", _cat(cel, "Outras despesas"))
    _sql(cel, "UPDATE alteracoes SET quando = '2030-01-01 00:00:00'")  # o celular mudou depois
    _sql(pc, "UPDATE lancamentos SET categoria_id = ?", _cat(pc, "Alimentação"))
    arq, _ = _sinc(cel, arq)
    arq, _ = _sinc(pc, arq)
    assert _tudo(pc)[0][2] == "Outras despesas"
    try:
        with pc._conexao() as con:
            sincronia.sincronizar(con, arq, "outra-senha")
    except ValueError:
        pass
    else:
        raise AssertionError("aceitou senha errada")
    assert len(_tudo(pc)) == 1


def test_arquivo_novo_nunca_apaga(tmp_path):
    pc = Banco(tmp_path / "pc.db")
    _lanc(pc, 1, "CINEMA INVENTADO", 40)
    _sinc(pc, None)
    outro = Banco(tmp_path / "outro.db")
    arq_outro, _ = _sinc(outro, None)
    _sinc(pc, arq_outro)  # arquivo diferente do da base
    assert len(_tudo(pc)) == 1


def test_arquivo_na_pasta_com_copia_e_desfazer(tmp_path):
    pc, arq = Banco(tmp_path / "pc.db"), tmp_path / sincronia.nome_arquivo("Bia")
    _lanc(pc, 1, "CINEMA INVENTADO", 40)
    sincronia.no_computador(pc, arq, "senha-teste")
    cel = Banco(tmp_path / "cel.db")
    with cel._conexao() as con:
        novo, _ = sincronia.sincronizar(con, arq.read_bytes(), "senha-teste")
    _lanc(cel, 3, "LIVRO INVENTADO", 30)
    arq.write_bytes(_sinc(cel, novo)[0])
    antes = arq.read_bytes()
    assert sincronia.no_computador(pc, arq, "senha-teste")["recebido"]["novos"] == 1
    assert sincronia.pode_desfazer(pc)
    sincronia.desfazer(pc, arq)
    assert len(_tudo(pc)) == 1 and arq.read_bytes() == antes


def test_envio_que_falhou_ou_foi_sobrescrito_nao_apaga_nada(tmp_path):
    pc, cel = Banco(tmp_path / "pc.db"), Banco(tmp_path / "cel.db")
    _lanc(pc, 1, "CINEMA INVENTADO", 40)
    arq, _ = _sinc(pc, None)
    arq, _ = _sinc(cel, arq)
    _lanc(pc, 2, "PADARIA INVENTADA", 12)
    _sinc(pc, arq)  # o envio falhou: o arquivo continua o antigo
    arq2, _ = _sinc(pc, arq)
    assert len(_tudo(pc)) == 2
    _lanc(cel, 3, "LIVRO INVENTADO", 30)
    arq3, _ = _sinc(cel, arq)  # o celular gravou por cima do que o PC enviou
    arq4, _ = _sinc(pc, arq3)
    assert len(_tudo(pc)) == 3
    _sinc(cel, arq4)
    assert _tudo(cel) == _tudo(pc)
    # e apagar continua passando para o outro
    _sql(pc, "DELETE FROM lancamentos WHERE descricao = 'LIVRO INVENTADO'")
    arq5, _ = _sinc(pc, arq4)
    _sinc(cel, arq5)
    assert len(_tudo(cel)) == 2


class DriveDeMentira:
    def __init__(self):
        self.arquivos = {}

    def achar(self, nome):
        a = self.arquivos.get(nome)
        return {"id": nome, "version": a[0]} if a else None

    def baixar(self, ident):
        return self.arquivos[ident][1]

    def criar(self, nome, conteudo):
        self.arquivos[nome] = (1, conteudo)

    def atualizar(self, ident, conteudo):
        self.arquivos[ident] = (self.arquivos[ident][0] + 1, conteudo)


def test_automatico_sincroniza_o_que_esta_pendente(tmp_path, monkeypatch):
    import google_drive
    drive = DriveDeMentira()
    monkeypatch.setattr(google_drive, "Drive", lambda token: drive)
    autos = []
    for nome in ("pc", "cel"):
        b = Banco(tmp_path / f"{nome}.db")
        b.definir_config("sinc_senha", "senha-teste")
        b.definir_config("sinc_google", "token-inventado")
        autos.append(google_drive.Automatico(b, "Bia"))
    pc, cel = autos
    _lanc(pc.banco, 1, "CINEMA INVENTADO", 40)
    pc.agora()
    cel.agora()
    assert not pc.erro and not cel.erro and cel.novidade and len(_tudo(cel.banco)) == 1
    assert not cel._pendente()
    _sql(cel.banco, "DELETE FROM lancamentos")
    assert cel._pendente()  # apagar também conta
    cel.agora()
    pc.agora()
    assert _tudo(pc.banco) == []


def test_login_mostra_a_pagina_de_volta(monkeypatch):
    import threading
    import urllib.parse
    import urllib.request
    import google_drive
    monkeypatch.setattr(google_drive, "_token",
                        lambda **k: {"refresh_token": "inventado", "scope": google_drive.ESCOPO})
    paginas, fios = [], []

    def navegador(url):
        q = dict(urllib.parse.parse_qsl(urllib.parse.urlparse(url).query))
        volta = f"{q['redirect_uri']}/?code=x&state={q['state']}"
        fios.append(threading.Thread(target=lambda: paginas.append(urllib.request.urlopen(volta).read().decode())))
        fios[0].start()

    assert google_drive.entrar(abrir=navegador, espera=10) == "inventado"
    fios[0].join(5)
    assert "Conta Google conectada" in paginas[0]


def test_gravar_de_novo_depois_de_sincronizar_nao_falha(tmp_path):
    import sincronia
    b = Banco(tmp_path / "f.db")
    with b._conexao() as con:
        sincronia.preparar(con)
    lazer = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Lazer")
    for _ in range(2):  # a regra e a configuração são gravadas com "ON CONFLICT DO UPDATE"
        b.aprender_regra("COMPRA INVENTADA", lazer)
        b.definir_config("tour_visto", "1")
    # banco que ficou com o gatilho antigo é consertado ao abrir
    with b._conexao() as con:
        for t in con.execute("SELECT name FROM sqlite_master WHERE type = 'trigger'").fetchall():
            con.execute(f"DROP TRIGGER {t[0]}")
        con.execute("CREATE TRIGGER s2_config_upd AFTER UPDATE ON config BEGIN INSERT OR REPLACE INTO alteracoes"
                    " VALUES ('config', NEW.rowid, datetime('now')); END")
    b = Banco(tmp_path / "f.db")
    for valor in "234":
        b.definir_config("tour_visto", valor)


def test_restaurar_backup_nao_e_desfeito_pela_sincronizacao(tmp_path):
    import backup

    perfis = tmp_path / "perfis"
    (perfis / "Ana" / "dados").mkdir(parents=True)
    caminho = perfis / "Ana" / "dados" / "financas.db"
    nuvem = tmp_path / "nuvem.mfsync"
    b = Banco(caminho)
    with b._conexao() as con:
        cat = con.execute("SELECT id FROM categorias WHERE tipo = 'saida' LIMIT 1").fetchone()[0]
    lid = b.criar_lancamento(date(2026, 12, 1), "Mercado Teste", 50, "saida", cat)
    sincronia.no_computador(b, nuvem, "senha123")
    copia = backup.fazer_backup(perfis, tmp_path / "bk")
    b.excluir_lancamento(lid)
    sincronia.no_computador(b, nuvem, "senha123")

    backup.restaurar(copia, perfis)
    b = Banco(caminho)
    sincronia.no_computador(b, nuvem, "senha123")
    assert [l["descricao"] for l in b.listar_lancamentos()] == ["Mercado Teste"]
    assert not (caminho.parent / sincronia.MARCA_RESTAURADO).exists()


def test_mesma_conta_com_nomes_diferentes_nao_duplica(tmp_path):
    def aparelho(pasta, conta, banco, numero=None):
        b = Banco(tmp_path / pasta / "f.db")
        with b._conexao() as con:
            cid = con.execute("INSERT INTO contas (nome, banco, numero) VALUES (?, ?, ?)",
                              (conta, banco, numero or "")).lastrowid
            cat = con.execute("SELECT id FROM categorias WHERE tipo = 'saida' LIMIT 1").fetchone()[0]
        b.criar_lancamento(date(2026, 12, 1), "Mercado Teste", 50, "saida", cat, origem="ofx", conta_id=cid)
        return b

    pc, celular = aparelho("pc", "Itaú Ana", "Itaú", "111"), aparelho("cel", "Itau", "Itaú")
    nuvem = tmp_path / "n.mfsync"
    for b in (pc, celular, pc):
        sincronia.no_computador(b, nuvem, "senha123")
    for b in (pc, celular):
        assert len(b.listar_lancamentos()) == 1
        assert [c["nome"] for c in b.listar_contas()] == ["Itaú Ana"]

    # números diferentes são contas diferentes, mesmo com um lançamento igual
    um, outro = aparelho("um", "Conta A", "Itaú", "1"), aparelho("outro", "Conta B", "Itaú", "2")
    nuvem2 = tmp_path / "n2.mfsync"
    for b in (um, outro, um):
        sincronia.no_computador(b, nuvem2, "senha123")
    assert len(um.listar_lancamentos()) == 2


def test_rodada_sem_novidade_nao_apaga_a_copia_de_desfazer(tmp_path):
    pc, outro = Banco(tmp_path / "pc" / "f.db"), Banco(tmp_path / "cel" / "f.db")
    nuvem = tmp_path / "n.mfsync"
    sincronia.no_computador(pc, nuvem, "senha123")
    sincronia.no_computador(outro, nuvem, "senha123")
    cat = outro.listar_categorias("saida")[0]["id"]
    outro.criar_lancamento(date(2026, 12, 1), "Do celular", 5, "saida", cat)
    sincronia.no_computador(outro, nuvem, "senha123")
    for _ in range(2):  # a segunda não traz nada
        sincronia.no_computador(pc, nuvem, "senha123")
    sincronia.desfazer(pc)
    assert Banco(tmp_path / "pc" / "f.db").listar_lancamentos() == []


def test_a_mesma_compra_escrita_de_dois_jeitos_nao_vira_duas(tmp_path):
    pc, cel = Banco(tmp_path / "pc.db"), Banco(tmp_path / "cel.db")

    def importado(b, desc, chave, dia=9, valor=20):
        _sql(b, "INSERT INTO lancamentos (data, descricao, valor_centavos, tipo, categoria_id, origem, chave_importacao)"
                " VALUES (?, ?, CAST(ROUND(? * 100) AS INTEGER), 'saida', ?, 'Itaú', ?)", f"2026-05-{dia:02d}", desc, valor, _cat(b, "Lazer"), chave)

    importado(pc, "COMPRA DEBITO ELCSS GARAGE PARK 0905", "a")
    importado(pc, "PADARIA SOL", "b")
    importado(pc, "PADARIA SOL", "c")  # duas compras de verdade continuam duas
    importado(cel, "GARAGE PARK", "d")
    importado(cel, "COMPRA DEBITO PADARIA SOL 09/05", "e")
    importado(cel, "FARMACIA LUA", "f")
    arq, _ = _sinc(pc, None)
    arq, _ = _sinc(cel, arq)
    arq, _ = _sinc(pc, arq)
    esperado = 4  # garage 1, padaria 2, farmácia 1
    assert len(_tudo(cel)) == esperado and len(_tudo(pc)) == esperado
    arq, r = _sinc(cel, arq)
    assert len(_tudo(cel)) == esperado and r["recebido"]["novos"] == 0


def test_dia_e_grupo_da_calculadora_vao_junto(tmp_path):
    pc, app = Banco(tmp_path / "pc.db"), Banco(tmp_path / "app.db")
    pc.salvar_item_calculadora("conta", "Aluguel", 900, dia=5)
    pc.salvar_item_calculadora("destino", "Reserva", 100, grupo=pc.GRUPOS_DESTINO[1])
    arq, _ = _sinc(pc, None)
    arq, _ = _sinc(app, arq)
    campos = "SELECT nome, dia, grupo FROM calculadora ORDER BY nome"
    assert _sql(app, campos) == [("Aluguel", 5, None), ("Reserva", None, pc.GRUPOS_DESTINO[1])]
    # mudar ou apagar o dia num aparelho chega no outro
    _sql(app, "UPDATE calculadora SET dia = NULL WHERE nome = 'Aluguel'")
    arq, _ = _sinc(app, arq)
    arq, _ = _sinc(pc, arq)
    assert _sql(pc, campos) == _sql(app, campos) == [("Aluguel", None, None), ("Reserva", None, pc.GRUPOS_DESTINO[1])]
