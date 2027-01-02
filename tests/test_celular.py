import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import pytest  # noqa: E402

import celular  # noqa: E402


def test_codigo_token_e_bloqueio():
    cfg = {}
    with pytest.raises(ValueError):
        celular.definir_codigo(cfg, "123")
    celular.definir_codigo(cfg, "segredo1")
    assert "segredo1" not in str(cfg)  # só o hash fica guardado
    assert celular.confere_codigo(cfg, "segredo1", "ip1")
    assert not celular.confere_codigo(cfg, "errado", "ip1")
    t = celular.novo_token(cfg)
    assert celular.token_valido(cfg, t) and not celular.token_valido(cfg, "outro") and not celular.token_valido(cfg, None)
    celular.desconectar_todos(cfg)
    assert not celular.token_valido(cfg, t)
    for _ in range(celular.TENTATIVAS):
        celular.confere_codigo(cfg, "x", "ip2", agora=1000)
    assert celular.bloqueado("ip2", agora=1010) > 0
    assert not celular.confere_codigo(cfg, "segredo1", "ip2", agora=1010)  # bloqueado mesmo com o certo
    assert celular.bloqueado("ip2", agora=1000 + celular.BLOQUEIO_S + 1) == 0
    assert celular.confere_codigo(cfg, "segredo1", "ip2", agora=1000 + celular.BLOQUEIO_S + 1)


def test_trocar_codigo_desconecta_celulares():
    cfg = celular.definir_codigo({}, "segredo1")
    t = celular.novo_token(cfg)
    celular.definir_codigo(cfg, "segredo2")
    assert not celular.token_valido(cfg, t)


def test_qr_e_endereco():
    assert celular.qr_svg("https://192.168.0.10:8502").startswith("<?xml") or "<svg" in celular.qr_svg("x")
    assert celular.endereco("192.168.0.10") == "https://192.168.0.10:8502"
