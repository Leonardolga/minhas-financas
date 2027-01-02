"""O programa se atualiza com ele aberto: as telas novas não podem rodar com as partes antigas na memória."""
import shutil
import sys
import types
from pathlib import Path

from streamlit.testing.v1 import AppTest

import atualizar as A

APP = Path(__file__).parent.parent


def test_partes_antigas_na_memoria_pedem_para_fechar_e_abrir(monkeypatch):
    velho = types.ModuleType("db")  # como o db.py de uma versão antiga, sem as funções novas
    velho.Banco = object
    velho.maiuscula = str
    monkeypatch.setitem(sys.modules, "db", velho)
    tela = AppTest.from_file(str(APP / "app.py"), default_timeout=60).run()
    assert not tela.exception
    assert "foi atualizado" in tela.warning[0].value
    assert [b.label for b in tela.button] == ["⏻ Fechar o app"]


def test_versao_e_gravada_por_ultimo(tmp_path, monkeypatch):
    (tmp_path / "VERSAO").write_text("1.0.0")
    escrever = Path.write_bytes

    def falha_no_db(self, dados):
        if self.name == "db.py":
            raise PermissionError("arquivo preso pelo OneDrive")
        return escrever(self, dados)

    monkeypatch.setattr(Path, "write_bytes", falha_no_db)
    try:
        A._gravar({Path("VERSAO"): b"1.1.0", Path("db.py"): b"x"}, tmp_path, tmp_path / "guarda")
    except PermissionError:
        pass
    assert (tmp_path / "VERSAO").read_text() == "1.0.0"  # tenta de novo na próxima abertura


def test_banco_guardado_de_antes_da_atualizacao_pede_para_reabrir(tmp_path, monkeypatch):
    """O Streamlit relê o db.py, mas o banco já aberto continua sendo o antigo (o erro que o usuário viu)."""
    import db
    import perfis
    monkeypatch.setattr(perfis.Perfil.__init__, "__defaults__", (tmp_path,))  # nada vai para a pasta do app
    perfis.criar("Teste", tmp_path)
    tela = AppTest.from_file(str(APP / "app.py"), default_timeout=60)
    tela.session_state["perfil"] = "Teste"
    tela.session_state["celular_ok"] = True  # o teste não tem endereço: entra como o próprio PC
    assert not tela.run().exception

    class BancoNovo(db.Banco):  # o db.py relido define outra classe Banco
        pass

    monkeypatch.setattr(db, "Banco", BancoNovo)
    tela.run()
    assert not tela.exception
    assert "foi atualizado" in tela.warning[0].value
