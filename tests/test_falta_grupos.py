"""Falta pagar em três grupos: contas certas (somam), pode acontecer (a pessoa marca) e parou de vir."""
from datetime import date

import calendario
import db

HOJE = date(2027, 1, 1)
MESES = [(2026, m) for m in range(7, 13)]


def L(m, dia, nome, valor, cat="PIX", pessoa=""):
    return {"data": date(2026, m, dia), "descricao": f"PIX ENVIADO {nome}", "valor": valor, "tipo": "saida",
            "categoria": cat, "pessoa": pessoa or nome, "interna": 0}


def historico():
    ls = []
    for _, m in MESES:
        ls.append(L(m, 26, "Carlos Inventado", 100.0))                      # todo mês, mesmo valor
        ls.append(L(m, 25, "Cartao Inventado", 1000.0 + m * 50, cat="Cartão de crédito"))  # cartão varia
        ls += [L(m, 10, "Consultorio Lua", 300.0), L(m, 24, "Consultorio Lua", 300.0)]    # várias no mês
    ls += [L(m, 8, "Ana Inventada", 250.0) for m in (7, 8, 9, 11)]          # não é todo mês
    ls += [L(m, 20, "Escritorio Velho", 1600.0) for m in (7, 8, 9, 10)]     # parou em novembro
    for i, l in enumerate(ls):
        l["id"] = i
    return ls


def lista(ajustes=None, ls=None):
    f = calendario.falta_pagar(ls or historico(), 2027, 1, HOJE, ajustes=ajustes)
    return f, {i["nome"].split("PIX para ")[-1]: i for i in f["itens"]}


def test_separa_em_tres_grupos_e_so_as_certas_somam():
    f, n = lista()
    assert {k: v["grupo"] for k, v in n.items()} == {
        "Carlos Inventado": "certa", "Cartao Inventado": "certa", "Consultorio Lua": "pode",
        "Ana Inventada": "pode", "Escritorio Velho": "parou"}
    assert f["total"] == 100 + 1475
    assert [i["nome"] for i in f["itens"]].count("PIX para Consultorio Lua") == 1
    assert n["Consultorio Lua"]["valor"] == 600 and not n["Consultorio Lua"]["marcado"]
    assert "várias vezes por mês" in n["Consultorio Lua"]["detalhe"]
    assert "não é todo mês" in n["Ana Inventada"]["detalhe"]
    assert "outubro" in n["Escritorio Velho"]["detalhe"]


def test_marcar_soma_e_e_lembrado_no_mes_seguinte():
    _, n = lista()
    ana, carlos = n["Ana Inventada"], n["Carlos Inventado"]
    f, n = lista({"marcados": [ana["chave"]], "tirados": [carlos["chave"]]})
    assert n["Ana Inventada"]["marcado"] and not n["Carlos Inventado"]["marcado"]
    assert f["total"] == 1475 + 250
    f, n = lista({"lembra": {ana["conta"]: True, carlos["conta"]: False}})
    assert n["Ana Inventada"]["grupo"] == "certa" and n["Ana Inventada"]["marcado"]
    assert n["Carlos Inventado"]["grupo"] == "pode" and not n["Carlos Inventado"]["marcado"]


def test_calendario_so_mostra_o_que_conta():
    ls = historico()
    f, n = lista(ls=ls)
    esperados = calendario.esperados_do_mes(ls, 2027, 1, HOJE)
    nomes = lambda es: sorted(e["descricao"].split("PIX para ")[-1] for e in es)
    assert nomes(calendario.ajustar_esperados(esperados, {}, f)) == ["Carlos Inventado", "Cartao Inventado"]
    ajustes = {"marcados": [n["Consultorio Lua"]["chave"]]}
    f, _ = lista(ajustes, ls)
    es = calendario.ajustar_esperados(esperados, ajustes, f)
    assert [e["valor"] for e in es if "Lua" in e["descricao"]] == [600]


def test_banco_guarda_o_que_a_pessoa_marcou(tmp_path):
    b = db.Banco(tmp_path / "f.db")
    item = {"chave": "x|g", "conta": "x", "marcado": False}
    b.marcar_falta(2027, 1, item, True)
    a = b.ajustes_falta(2027, 1)
    assert a["marcados"] == ["x|g"] and a["lembra"] == {"x": True}
    assert b.ajustes_falta(2027, 2)["lembra"] == {"x": True}
    b.marcar_falta(2027, 1, item, False)
    a = b.ajustes_falta(2027, 1)
    assert a["marcados"] == [] and a["tirados"] == ["x|g"] and a["lembra"] == {"x": False}
