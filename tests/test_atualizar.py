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


def test_baixa_so_o_que_mudou(tmp_path, monkeypatch):
    import json
    (tmp_path / "app.py").write_bytes(b"velho")
    (tmp_path / "empresas.bin").write_bytes(b"base")
    remoto = {"app.py": b"novo", "empresas.bin": b"base", "sub/x.py": b"x", "perfis/Ana/f.db": b"ATAQUE", "../fora": b"x"}
    pedidos = []

    def pedir(url, token, accept):
        if "/commits/" in url:
            return b'{"sha": "c1"}'
        if "/git/trees/c1" in url:
            return json.dumps({"tree": [{"path": n, "type": "blob", "sha": A._sha_git(c)}
                                        for n, c in remoto.items()]}).encode()
        nome = url.split("/c1/", 1)[1]
        pedidos.append(nome)
        return remoto[nome]

    monkeypatch.setattr(A, "_pedir", pedir)
    novos = A.baixar_mudados({"repo": "a/b", "token": ""}, tmp_path)
    assert sorted(pedidos) == ["app.py", "sub/x.py"]
    assert A._gravar(novos, tmp_path, tmp_path / ".versoes" / "1") == 2
    assert (tmp_path / "app.py").read_bytes() == b"novo"
    assert (tmp_path / ".versoes" / "1" / "app.py").read_bytes() == b"velho"
    assert not (tmp_path / "perfis").exists()

    monkeypatch.setitem(remoto, "app.py", b"novissimo")
    monkeypatch.setattr(A, "_sha_git", lambda c, real=A._sha_git: "x" if c == b"novissimo" else real(c))
    remoto_quebrado = lambda url, t, a: pedir(url, t, a)[:-1] if url.endswith("app.py") else pedir(url, t, a)  # noqa: E731
    monkeypatch.setattr(A, "_pedir", remoto_quebrado)
    import pytest
    with pytest.raises(ValueError):
        A.baixar_mudados({"repo": "a/b", "token": ""}, tmp_path)
