import pytest

import gerar_paridade as P


def test_a_amostra_do_app_novo_esta_em_dia():
    if not P.DESTINO.exists():
        pytest.skip("o app novo não está nesta cópia")
    assert P.DESTINO.read_text(encoding="utf-8") == P.texto(), "rode: python3 tests/gerar_paridade.py"
