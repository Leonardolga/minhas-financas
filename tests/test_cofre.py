import sys
from datetime import date
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import cofre  # noqa: E402
import importador  # noqa: E402
from db import Banco  # noqa: E402


def _cat(b, nome):
    return next(c["id"] for c in b.listar_categorias() if c["nome"] == nome)


def test_cofre_senha_e_recuperacao(tmp_path):
    chave, codigo = cofre.criar_cofre(tmp_path, "minhasenha")
    assert cofre.abrir_com_senha(tmp_path, "minhasenha") == chave
    with pytest.raises(cofre.SenhaIncorreta):
        cofre.abrir_com_senha(tmp_path, "errada")
    assert cofre.abrir_com_recuperacao(tmp_path, codigo.lower()) == chave
    cofre.trocar_senha(tmp_path, chave, "outra")
    assert cofre.abrir_com_senha(tmp_path, "outra") == chave
    assert "minhasenha" not in (tmp_path / "cofre.json").read_text()


def test_perfil_cifrado_ida_e_volta(tmp_path):
    banco = tmp_path / "dados" / "financas.db"
    b = Banco(banco)
    b.criar_lancamento(date(2026, 1, 5), "MERCADO", 50, "saida", _cat(b, "Mercado"))
    extratos = tmp_path / "extratos"
    pdf = importador.arquivar("x.pdf", b"%PDF conteudo secreto", "Itau", 2026, 1, extratos)
    chave, _ = cofre.criar_cofre(tmp_path, "1234")
    cofre.cifrar_perfil(tmp_path, banco, chave)

    assert not banco.exists() and not pdf.exists()
    cifrado = cofre.caminho_banco_cifrado(banco)
    assert b"MERCADO" not in cifrado.read_bytes()
    [arq] = cofre.listar(extratos)
    assert arq.name.endswith(".cripto") and b"secreto" not in arq.read_bytes()
    assert cofre.ler(arq, chave) == b"%PDF conteudo secreto"

    # banco cifrado: lê, grava e continua cifrado
    bc = Banco(banco, chave)
    assert [l["descricao"] for l in bc.listar_lancamentos()] == ["MERCADO"]
    bc.criar_lancamento(date(2026, 1, 6), "PADARIA", 10, "saida", _cat(bc, "Alimentação"))
    assert not banco.exists()
    assert len(Banco(banco, chave).listar_lancamentos()) == 2
    with pytest.raises(cofre.SenhaIncorreta):
        Banco(banco, b"x" * 32)
    with pytest.raises(PermissionError):  # banco sem chave não abre um perfil cifrado
        Banco(banco).listar_lancamentos()
    # arquivar com chave não duplica o mesmo arquivo
    assert importador.arquivar("x.pdf", b"%PDF conteudo secreto", "Itau", 2026, 1, extratos, chave) == arq

    cofre.decifrar_perfil(tmp_path, banco, chave)
    assert banco.exists() and not cifrado.exists() and not cofre.tem_cofre(tmp_path)
    assert len(Banco(banco).listar_lancamentos()) == 2
    assert pdf.read_bytes() == b"%PDF conteudo secreto"
