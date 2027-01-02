import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import perfis as P  # noqa: E402


def test_criar_listar(tmp_path):
    raiz = tmp_path / "perfis"
    assert P.listar(raiz) == []
    p = P.criar("  Vó ", raiz)
    assert p.nome == "Vó" and p.extratos.is_dir() and (p.pasta / "dados").is_dir()
    with pytest.raises(ValueError):
        P.criar("vó", raiz)
    with pytest.raises(ValueError):
        P.criar("a/b", raiz)
    assert P.listar(raiz) == ["Vó"]


def test_migrar_legado(tmp_path):
    (tmp_path / "dados").mkdir()
    (tmp_path / "dados" / "financas.db").write_bytes(b"x")
    (tmp_path / "extratos" / "2026").mkdir(parents=True)
    raiz = tmp_path / "perfis"
    assert P.migrar_legado(tmp_path, raiz) is True
    assert (raiz / "Leo" / "dados" / "financas.db").read_bytes() == b"x"
    assert (raiz / "Leo" / "extratos" / "2026").is_dir()
    assert not (tmp_path / "dados").exists()
    assert P.migrar_legado(tmp_path, raiz) is False


def test_senha_por_perfil(tmp_path):
    import pytest as _pt
    P.criar("Ana", tmp_path)
    assert not P.tem_senha("Ana", tmp_path)
    assert P.conferir_senha("Ana", "", tmp_path)
    with _pt.raises(ValueError):
        P.definir_senha("Ana", "12", tmp_path)
    P.definir_senha("Ana", "123456", tmp_path)
    assert P.tem_senha("Ana", tmp_path)
    assert "123456" not in (tmp_path / "Ana" / "senha.json").read_text()
    assert P.conferir_senha("Ana", "123456", tmp_path)
    assert not P.conferir_senha("Ana", "654321", tmp_path)
    P.definir_senha("Ana", None, tmp_path)
    assert not P.tem_senha("Ana", tmp_path)
