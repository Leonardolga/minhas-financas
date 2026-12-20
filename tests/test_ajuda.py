import re
from pathlib import Path

import sys

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import ajuda  # noqa: E402


def test_busca_ignora_acento_e_maiuscula():
    achadas = ajuda.buscar("SENHA")
    assert achadas and all("senha" in (p + r).lower() for _, p, r in achadas)
    assert ajuda.buscar("orcamento") == ajuda.buscar("orçamento")


def test_busca_vazia_mostra_tudo_e_sem_resultado_vazio():
    assert ajuda.buscar("  ") == ajuda.FAQ
    assert ajuda.buscar("xyzqwe") == []


def test_toda_pagina_do_app_tem_explicacao():
    codigo = (Path(__file__).resolve().parent.parent / "app.py").read_text(encoding="utf-8")
    usadas = set(re.findall(r'cabecalho\("(\w+)"', codigo))
    assert usadas and usadas <= set(ajuda.PAGINAS)
    assert set(ajuda.PAGINAS) - usadas == set()  # nenhuma explicação sobrando


def test_tour_tem_passos_curtos():
    assert 3 <= len(ajuda.TOUR) <= 7
    assert all(len(texto) < 700 for _, _, texto in ajuda.TOUR)
