"""Dinheiro guardado em centavos inteiros (dados inventados)."""
import sqlite3
from datetime import date
from pathlib import Path

import pytest

import cofre
import orcamento
from db import Banco

ESQUEMA = (Path(__file__).parent / "esquema_v22.sql").read_text(encoding="utf-8")
COLUNAS = {"lancamentos": ["valor"], "faturas": ["total_fatura", "total_lancamentos"], "fatura_itens": ["valor"],
           "previstos": ["valor"], "calculadora": ["valor"], "metas": ["alvo", "inicial"], "contas": ["saldo"],
           "orcamento": ["valor"], "orcamento_historico": ["valor_anterior", "valor_novo"]}


@pytest.fixture
def b(tmp_path):
    return Banco(tmp_path / "financas.db")


def _um(b, sql):
    with b._conexao() as con:
        return tuple(con.execute(sql).fetchone())


def _cid(b, nome="Lazer"):
    return next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == nome)


def _antigo(caminho):
    """Um banco da versão anterior, com valores em REAL."""
    con = sqlite3.connect(caminho)
    con.executescript(ESQUEMA)
    con.execute("INSERT INTO categorias (id, nome, tipo) VALUES (1, 'Lazer', 'saida')")
    con.execute("INSERT INTO contas (id, nome, saldo, saldo_data) VALUES (1, 'Banco Inventado', 1234.56, '2026-05-31')")
    for i, v in enumerate((0.1, 0.2, 19.99, 1000000.01, 0.30000000000000004), 1):
        con.execute("INSERT INTO lancamentos (id, data, descricao, valor, tipo, categoria_id, conta_id)"
                    " VALUES (?, '2026-05-02', 'LOJA INVENTADA', ?, 'saida', 1, 1)", (i, v))
    con.execute("INSERT INTO faturas (id, banco, cartao, vencimento, emissao, total_fatura, total_lancamentos)"
                " VALUES (1, 'Inventado', '0000', '2026-05-10', '2026-05-03', 0, 50.5)")
    con.execute("INSERT INTO fatura_itens (fatura_id, data, descricao, valor, categoria_id)"
                " VALUES (1, '2026-04-20', 'LOJA', -50.5, 1)")
    con.execute("INSERT INTO previstos (data, descricao, valor, tipo) VALUES ('2026-06-02', 'Presente', 40.4, 'saida')")
    con.execute("INSERT INTO calculadora (tipo, nome, valor, criado) VALUES ('conta', 'Aluguel', 900.9, '2026-05-01')")
    con.execute("INSERT INTO metas (nome, alvo, inicial, criada) VALUES ('Viagem', 1000.1, 50.05, '2026-05-01')")
    con.execute("INSERT INTO orcamento (categoria_id, valor) VALUES (1, 300.3)")
    con.execute("INSERT INTO orcamento_historico (categoria_id, valor_anterior, valor_novo) VALUES (1, NULL, 300.3)")
    con.execute("UPDATE alteracoes SET quando = '2026-05-01 10:00:00'")
    con.commit()
    antes = {t: [tuple(r) for r in con.execute(f"SELECT {', '.join(c)} FROM {t} ORDER BY rowid")]
             for t, c in COLUNAS.items()}
    marcas = sorted(con.execute("SELECT tabela, linha, quando FROM alteracoes").fetchall())
    con.close()
    return antes, marcas


def _conferir(b, antes):
    with b._conexao() as con:
        for t, colunas in COLUNAS.items():
            depois = [tuple(r) for r in con.execute(f"SELECT {', '.join(colunas)} FROM {t} ORDER BY rowid")]
            assert depois == [tuple(None if v is None else round(v, 2) for v in r) for r in antes[t]], t
            for c in colunas:
                tipos = {r[0] for r in con.execute(f"SELECT typeof({c}_centavos) FROM {t}")}
                assert tipos <= {"integer", "null"}, (t, c, tipos)


def test_banco_antigo_passa_para_centavos_sem_mudar_valor_nem_a_marca_de_alteracao(tmp_path):
    antes, marcas = _antigo(tmp_path / "financas.db")
    b = Banco(tmp_path / "financas.db")
    _conferir(b, antes)
    with b._conexao() as con:
        agora = sorted(tuple(r) for r in con.execute("SELECT tabela, linha, quando FROM alteracoes"))
        assert set(marcas) - set(agora) == set(), "mudanças antigas perderam a hora"
        assert [m for m in agora if m not in marcas and m[0] in COLUNAS] == []
        assert con.execute("PRAGMA foreign_key_check").fetchall() == []
    copia = sqlite3.connect(tmp_path / "financas-antes-dos-centavos.db")
    assert copia.execute("PRAGMA user_version").fetchone()[0] == 22
    assert copia.execute("SELECT valor FROM lancamentos WHERE id = 3").fetchone()[0] == 19.99
    copia.close()
    _conferir(Banco(tmp_path / "financas.db"), antes)  # abrir de novo não muda nada


def test_banco_protegido_por_senha_tambem_passa_e_a_copia_fica_cifrada(tmp_path):
    antes, _ = _antigo(tmp_path / "financas.db")
    chave = bytes(range(32))
    plano = tmp_path / "financas.db"
    cofre.gravar(plano, plano.read_bytes(), chave)
    plano.unlink()
    _conferir(Banco(plano, chave=chave), antes)
    copia = tmp_path / "financas-antes-dos-centavos.db"
    assert not copia.exists()
    cifrada = cofre.caminho_banco_cifrado(copia)
    assert cofre.decifrar(cifrada.read_bytes(), chave)[:15] == b"SQLite format 3"
    assert not plano.exists()


def test_banco_novo_e_vazio_nao_faz_copia(b):
    assert not b.caminho.with_name("financas-antes-dos-centavos.db").exists()


def test_tudo_que_se_grava_entra_em_centavos(b):
    cid = _cid(b)
    b.criar_lancamento(date(2026, 5, 2), "Loja", 0.1 + 0.2, "saida", cid)
    assert _um(b, "SELECT valor_centavos, typeof(valor_centavos), valor FROM lancamentos") == (30, "integer", 0.3)
    b.atualizar_lancamento(b.listar_lancamentos()[0]["id"], date(2026, 5, 2), "Loja", 19.99, "saida", cid)
    assert _um(b, "SELECT valor_centavos FROM lancamentos") == (1999,)
    b.salvar_previsto(date(2026, 6, 2), "Presente", 40.4, "saida")
    assert _um(b, "SELECT valor_centavos FROM previstos") == (4040,)
    b.salvar_meta("Viagem", 1000.1, inicial=50.05)
    assert _um(b, "SELECT alvo_centavos, inicial_centavos FROM metas") == (100010, 5005)
    b.salvar_item_calculadora("conta", "Aluguel", 900.9)
    assert _um(b, "SELECT valor_centavos FROM calculadora") == (90090,)
    b.salvar_orcamento({cid: 300.3})
    assert _um(b, "SELECT valor_centavos FROM orcamento") == (30030,)
    assert _um(b, "SELECT valor_anterior_centavos, valor_novo_centavos FROM orcamento_historico") == (None, 30030)
    orcamento.definir(b, cid, 410.1, "2026-05", so_este=False)
    assert all(v is None or isinstance(v, int) for v in
               _um(b, "SELECT valor_anterior_centavos, valor_novo_centavos FROM orcamento_historico ORDER BY id DESC"))
    conta = b.criar_conta("Banco Inventado")
    b.definir_saldo_conta(conta, 1234.56, date(2026, 5, 31))
    assert _um(b, "SELECT saldo_centavos FROM contas") == (123456,)


def test_transacoes_importadas_entram_em_centavos(b):
    b.importar([{"data_": date(2026, 5, 2), "descricao": "LOJA", "valor": 2.51, "tipo": "saida",
                 "categoria_id": _cid(b), "chave": "k1"}], "Inventado")
    assert _um(b, "SELECT valor_centavos FROM lancamentos") == (251,)


def test_valor_zero_ou_que_arredonda_para_zero_continua_recusado(b):
    with pytest.raises((ValueError, sqlite3.IntegrityError)):
        b.criar_lancamento(date(2026, 5, 2), "Loja", 0.001, "saida", _cid(b))
    assert b.listar_lancamentos() == []
