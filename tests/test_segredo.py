"""Senha e acesso do Drive não ficam legíveis no Windows. O DPAPI de verdade é conferido no teste-windows.yml."""
import base64

import segredo
from db import Banco


def test_segredos_sao_gravados_trancados(tmp_path, monkeypatch):
    b = Banco(tmp_path / "f.db")
    b.definir_config("sinc_senha", "antiga123")  # gravada por uma versão sem proteção
    monkeypatch.setattr(segredo, "disponivel", lambda: True)
    monkeypatch.setattr(segredo, "_dpapi", lambda dados, trancar: dados[::-1])
    b = Banco(tmp_path / "f.db")  # ao abrir, tranca o que estava legível
    b.definir_config("sinc_google", "token-inventado")
    with b._conexao() as con:
        gravado = dict(con.execute("SELECT chave, valor FROM config WHERE chave LIKE 'sinc!_%' ESCAPE '!'").fetchall())
    assert all(v.startswith(segredo.PREFIXO) for v in gravado.values()) and len(gravado) == 2
    assert b.obter_config("sinc_senha") == "antiga123"
    assert b.obter_config("sinc_google") == "token-inventado"
    b.definir_config("sinc_google", "")
    assert b.obter_config("sinc_google") == ""


def test_de_outro_computador_volta_vazio(monkeypatch):
    def falha(dados, trancar):
        raise OSError("outro usuário")

    monkeypatch.setattr(segredo, "_dpapi", falha)
    assert segredo.abrir(segredo.PREFIXO + base64.b64encode(b"x").decode()) == ""
