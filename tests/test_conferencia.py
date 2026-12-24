import json
from datetime import date

import conferencia
import db


def _l(dia, valor, tipo="saida", conta=1, desc="LOJA INVENTADA"):
    return {"data": date(2026, 3, dia), "valor": valor, "tipo": tipo, "conta_id": conta, "descricao": desc}


def test_confere_quando_os_lancamentos_fecham():
    g = conferencia.guardar(conferencia.guardar(None, "2026-03-01", 1000), "2026-03-10", 850)
    r = conferencia.conferir(g, [_l(3, 200), _l(5, 50, "entrada"), _l(7, 999, conta=2)], 1)
    assert r["diferenca"] == 0 and r["esperado"] == 850
    assert conferencia.conferir(json.dumps([["2026-03-01", 1]]), [], 1) is None


def test_aponta_repetido_e_sem_conta():
    g = json.dumps([["2026-03-01", 1000], ["2026-03-10", 900]])
    r = conferencia.conferir(g, [_l(3, 100), _l(3, 100)], 1)
    assert r["diferenca"] == 100 and r["suspeitos"][0][0] == "pode estar repetido"
    r = conferencia.conferir(g, [_l(3, 60), _l(4, 40, conta=None)], 1)
    assert r["diferenca"] == -40 and "sem conta" in r["suspeitos"][0][0]


def test_banco_guarda_os_saldos_da_conta(tmp_path):
    b = db.Banco(tmp_path / "x.db")
    c = b.criar_conta("Banco Inventado")
    b.definir_saldo_conta(c, 500, "2026-03-01")
    assert b.conferir_saldo(c) is None
    b.preparar_conta(c, "", 500, "2026-03-09")
    assert b.conferir_saldo(c)["diferenca"] == 0
