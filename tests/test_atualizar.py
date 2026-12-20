import io
import zipfile

import atualizar as A


def _zip(arquivos):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        for nome, conteudo in arquivos.items():
            z.writestr("dono-repo-abc123/" + nome, conteudo)
    return buf.getvalue()


def test_compara_versoes():
    assert A.mais_nova("1.0.10", "1.0.9")
    assert A.mais_nova("1.1", "1.0.5")
    assert not A.mais_nova("1.0.0", "1.0.0")
    assert not A.mais_nova("0.9", "1.0")


def test_aplica_zip_sem_tocar_nos_dados(tmp_path):
    app = tmp_path / "app"
    (app / "perfis" / "Ana" / "dados").mkdir(parents=True)
    (app / "perfis" / "Ana" / "dados" / "financas.db").write_text("dados")
    (app / "config.json").write_text("{}")
    (app / "regras_pessoais.json").write_text("[]")
    (app / "app.py").write_text("velho")
    (app / "db.py").write_text("igual")
    z = _zip({"app.py": "novo", "db.py": "igual", "tests/test_x.py": "t",
              "perfis/Ana/dados/financas.db": "ATAQUE", "config.json": "x", "regras_pessoais.json": "x",
              "../fora.txt": "x", ".gitignore": "x", ".streamlit/config.toml": "tema"})
    n = A.aplicar_zip(z, app, app / ".versoes" / "1.0.0")
    assert n == 3
    assert (app / ".streamlit" / "config.toml").read_text() == "tema"
    assert (app / "app.py").read_text() == "novo"
    assert (app / "tests" / "test_x.py").read_text() == "t"
    assert (app / "perfis" / "Ana" / "dados" / "financas.db").read_text() == "dados"
    assert (app / "config.json").read_text() == "{}"
    assert (app / "regras_pessoais.json").read_text() == "[]"
    assert (app / ".versoes" / "1.0.0" / "app.py").read_text() == "velho"
    assert not (tmp_path / "fora.txt").exists()


def test_zip_sem_app_e_recusado(tmp_path):
    import pytest
    with pytest.raises(ValueError):
        A.aplicar_zip(_zip({"leia.txt": "x"}), tmp_path, tmp_path / ".versoes")
