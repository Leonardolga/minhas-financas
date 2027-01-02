"""A atualização automática só aceita arquivos assinados por quem publica o programa."""
import json

import pytest
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

import assinatura
import atualizar as A


@pytest.fixture
def chave(monkeypatch):
    k = Ed25519PrivateKey.generate()
    monkeypatch.setattr(assinatura, "CHAVE_PUBLICA", assinatura.publica_em_texto(k))
    return k


def _remoto(monkeypatch, arquivos):
    def pedir(url, token, accept):
        if "/contents/VERSAO" in url:
            return arquivos["VERSAO"]
        if "/commits/" in url:
            return b'{"sha": "c1"}'
        if "/git/trees/c1" in url:
            return json.dumps({"tree": [{"path": n, "type": "blob", "sha": A._sha_git(c)}
                                        for n, c in arquivos.items()]}).encode()
        if "/zipball/" in url:
            raise OSError("sem pacote")
        return arquivos[url.split("/c1/", 1)[1]]

    monkeypatch.setattr(A, "_pedir", pedir)


def _app(tmp_path, monkeypatch):
    (tmp_path / "VERSAO").write_bytes(b"1.0.0")
    (tmp_path / "app.py").write_bytes(b"velho")
    monkeypatch.setattr(A, "PASTA_APP", tmp_path)
    monkeypatch.setattr(A, "ARQ_VERSAO", tmp_path / "VERSAO")
    monkeypatch.setattr(A, "ARQ_CONFIG", tmp_path / "config.json")
    monkeypatch.setattr(A, "ARQ_LOG", tmp_path / "atualizacao.log")
    monkeypatch.setattr(A, "PASTA_VERSOES", tmp_path / ".versoes")


def test_versao_assinada_e_instalada(tmp_path, monkeypatch, chave):
    _app(tmp_path, monkeypatch)
    arquivos = {"app.py": b"novo", "VERSAO": b"1.1.0"}
    arquivos["ASSINATURA.json"] = assinatura.assinar(chave, "1.1.0", arquivos)
    _remoto(monkeypatch, arquivos)
    assert A.atualizar(forcar=True)[0] == "atualizado"
    assert (tmp_path / "app.py").read_bytes() == b"novo"


@pytest.mark.parametrize("ataque", ["sem_assinatura", "arquivo_trocado", "arquivo_a_mais", "outra_chave",
                                    "assinatura_antiga"])
def test_versao_mexida_e_recusada(tmp_path, monkeypatch, chave, ataque):
    _app(tmp_path, monkeypatch)
    arquivos = {"app.py": b"novo", "VERSAO": b"1.1.0"}
    quem = Ed25519PrivateKey.generate() if ataque == "outra_chave" else chave
    assinado = "1.0.0" if ataque == "assinatura_antiga" else "1.1.0"
    if ataque != "sem_assinatura":
        arquivos["ASSINATURA.json"] = assinatura.assinar(quem, assinado, arquivos)
    if ataque == "arquivo_trocado":
        arquivos["app.py"] = b"ATAQUE"
    if ataque == "arquivo_a_mais":
        arquivos["extra.py"] = b"ATAQUE"
    _remoto(monkeypatch, arquivos)
    situacao, _ = A.atualizar(forcar=True)
    assert situacao == "erro"
    assert (tmp_path / "app.py").read_bytes() == b"velho"
    assert not (tmp_path / "extra.py").exists()


def test_token_antigo_e_apagado(tmp_path, monkeypatch):
    import json
    arq = tmp_path / "config.json"
    arq.write_text(json.dumps({"github_token": "github_pat_exemplo", "manter": 3}))
    monkeypatch.setattr(A, "ARQ_CONFIG", arq)
    A.apagar_token()
    assert json.loads(arq.read_text()) == {"manter": 3}
