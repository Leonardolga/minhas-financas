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
    _sql(b, "INSERT INTO lancamentos (data, descricao, valor, tipo, categoria_id) VALUES (?, ?, ?, 'saida', ?)",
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
