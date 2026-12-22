import sys
from datetime import date
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import levar_celular  # noqa: E402
from db import Banco  # noqa: E402


def test_arquivo_para_celular(tmp_path):
    b = Banco(tmp_path / "f.db")
    cats = {c["nome"]: c["id"] for c in b.listar_categorias("saida")}
    b.criar_lancamento(date(2026, 12, 1), "PIX ENVIADO MARIA", 50, "saida", cats["Mercado"])
    with b._conexao() as con:
        con.execute("INSERT INTO metas (nome, alvo, inicial, usar_poupanca, criada) VALUES ('Viagem', 1000, 100, 0, '2026-01-01')")
        con.execute("INSERT INTO calculadora (tipo, nome, valor, criado) VALUES ('destino', 'Reserva', 200, '2026-12-01')")
        arq = levar_celular.gerar(con, "segredo1")
    assert arq[:5] == b"MFBK1"
    d = levar_celular.decifrar(arq, "segredo1")
    assert d["versao"] == 3
    assert d["lancamentos"][0]["descricao"] == "PIX ENVIADO MARIA"
    assert {"chave", "forma", "pessoa", "conta_id"} <= set(d["lancamentos"][0])
    assert d["metas"][0]["guardado"] == 100
    assert d["calculadora"][0]["tipo"] == "extra"
    assert any(c["interna"] for c in d["categorias"])
    with pytest.raises(Exception):
        levar_celular.decifrar(arq, "errada")
    with pytest.raises(ValueError):
        levar_celular.gerar(None, "123")
