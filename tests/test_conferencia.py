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


# ---------- o app contra o arquivo do extrato ----------
def _mov(dia, desc, valor, mes=11):
    from importador import Transacao
    return Transacao(date(2026, mes, dia), desc, valor)


def _app(i, dia, desc, valor, conta=1, importado=True, mes=11, categoria="Lazer"):
    return {"id": i, "data": date(2026, mes, dia).isoformat(), "descricao": desc, "valor": abs(valor),
            "tipo": "entrada" if valor > 0 else "saida", "conta_id": conta, "importado": importado,
            "categoria": categoria}


def test_extrato_bate_mesmo_com_nomes_diferentes():
    r = conferencia.extrato([[_mov(3, "COMPRA DEBITO LOJA A", -20), _mov(9, "PIX RECEBIDO B", 50)]],
                            [_app(1, 3, "qualquer outro nome", -20), _app(2, 9, "B", 50)], 1)
    assert r["sobram"] == [] and r["faltam"] == [] and r["bate"]


def test_extrato_acha_o_que_sobra_e_o_que_falta_e_respeita_duas_compras_iguais():
    arquivo = [_mov(3, "LOJA A", -20), _mov(3, "LOJA A", -20), _mov(5, "LOJA C", -7), _mov(9, "LOJA D", -1)]
    app = [_app(1, 3, "LOJA A", -20), _app(2, 3, "LOJA A", -20), _app(3, 3, "A", -20), _app(4, 9, "LOJA D", -1),
           _app(5, 4, "FEIRA", -30, importado=False),  # dinheiro, lançado à mão
           _app(6, 4, "OUTRO BANCO", -99, conta=2), _app(7, 4, "SEM CONTA", -88, conta=None),
           _app(8, 1, "ANTES DO PERIODO", -5), _app(9, 20, "DEPOIS DO PERIODO", -5)]
    r = conferencia.extrato([arquivo], app, 1)
    assert [x["id"] for x in r["sobram"]] == [3]  # fica quem tem o nome igual ao do arquivo
    assert [t.descricao for t in r["faltam"]] == ["LOJA C"]
    assert [x["id"] for x in r["a_mao"]] == [5]
    assert (r["de"], r["ate"]) == (date(2026, 11, 3), date(2026, 11, 9)) and not r["bate"]


def test_extrato_dois_arquivos_nao_contam_em_dobro_nem_o_vao_entre_eles():
    nov = [_mov(3, "LOJA A", -20), _mov(9, "LOJA B", -8)]
    repetido = [_mov(3, "LOJA A OUTRO NOME", -20), _mov(9, "LOJA B", -8)]
    jan = [_mov(5, "LOJA C", -7, mes=12)]
    app = [_app(1, 3, "LOJA A", -20), _app(2, 3, "LOJA A", -20), _app(3, 9, "LOJA B", -8),
           _app(4, 20, "NO VAO", -50), _app(5, 5, "LOJA C", -7, mes=12)]
    r = conferencia.extrato([nov, repetido, jan], app, 1)
    assert [x["id"] for x in r["sobram"]] == [2] and r["faltam"] == []
    assert conferencia.extrato([[]], app, 1) is None


def test_leitura_do_pdf_fecha_com_o_saldo_de_cada_dia():
    saldos = {date(2026, 11, 2): 100.0, date(2026, 11, 5): 70.0, date(2026, 11, 9): 80.0}
    boas = [_mov(1, "ANTES", -999), _mov(3, "A", -10), _mov(5, "B", -20), _mov(9, "C", 10)]
    assert conferencia.leitura(saldos, boas) == []
    assert conferencia.leitura(saldos, boas[:2] + boas[3:]) == [(date(2026, 11, 5), 90.0, 70.0)]
    assert conferencia.leitura({}, boas) == []
