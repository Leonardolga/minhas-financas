import sys
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import insights as I  # noqa: E402


def _l(d, desc, valor, cat, tipo="saida", pessoa=None):
    return {"data": d, "descricao": desc, "valor": valor, "tipo": tipo, "categoria": cat, "pessoa": pessoa,
            "interna": 0}


def test_fatura_substitui_pagamento_do_cartao():
    lancs = [_l(date(2026, 3, 1), "ITAU MC", 500, "Cartão de crédito"), _l(date(2026, 4, 1), "ITAU MC", 300, "Cartão de crédito")]
    fats = [{"id": 1, "banco": "Itaú", "cartao": "1", "vencimento": "2026-03-01"}]
    itens = [{"fatura_id": 1, "vencimento": "2026-03-01", "descricao": "Steam", "valor": 500.0, "parcela": "",
              "categoria": "Jogos"}]
    g = I.gastos_detalhados(lancs, fats, itens)
    assert set(zip(g["mes"], g["categoria"])) == {(3, "Jogos"), (4, "Cartão de crédito")}


def test_fora_do_normal_e_fixos():
    lancs = []
    for m in range(1, 7):
        lancs.append(_l(date(2026, m, 5), "NETFLIX", 39.9, "Assinaturas"))
        lancs.append(_l(date(2026, m, 6), "IFOOD", 100 if m < 6 else 400, "Alimentação"))
    g = I.gastos_detalhados(lancs, [], [])
    alertas = I.fora_do_normal(g, 2026, 6)
    assert [a["categoria"] for a in alertas] == ["Alimentação"]
    nomes = [f["nome"] for f in I.gastos_fixos(g, 2026, 6)]
    assert "Netflix" in nomes


def test_parcelas_e_poupanca():
    fats = [{"id": 1, "banco": "Itaú", "cartao": "1", "vencimento": "2026-12-01"}]
    itens = [{"fatura_id": 1, "vencimento": "2026-12-01", "descricao": "DELL", "valor": 100.0, "parcela": "10/12",
              "categoria": "Eletrônicos"}]
    compras, por_mes = I.parcelas_futuras(fats, itens)
    assert compras[0]["restante"] == 200 and list(por_mes) == [(2027, 1), (2027, 2)]
    lancs = [_l(date(2026, 1, 5), "SALARIO", 1000, "Salário", "entrada"),
             _l(date(2026, 1, 10), "TRANSF", 100, "Poupança")]
    p = I.poupanca_do_ano(lancs, 2026)
    assert p["guardado"] == 100 and round(p["pct"]) == 10


def test_sugestoes_economia():
    lancs = []
    for m in range(1, 13):
        lancs.append(_l(date(2026, m, 5), "NETFLIX", 39.9, "Assinaturas"))
        lancs.append(_l(date(2026, m, 6), "STEAM", 100 if m < 10 else 300, "Jogos"))
        lancs.append(_l(date(2026, m, 7), "IFD*BR", 60, "Alimentação"))
        lancs.append(_l(date(2026, m, 8), "PAGAMENTO DE TARIFA PACOTE", 10, "Contas e serviços"))
    g = I.gastos_detalhados(lancs, [], [])
    sugestoes, meta = I.sugestoes_economia(g, 2026, 12)
    titulos = [s["titulo"] for s in sugestoes]
    assert titulos[0] == "Jogos aumentou" and round(sugestoes[0]["economia_ano"]) == 2400
    assert {"Assinaturas", "Pedidos de delivery", "Estacionamento e tarifas"} <= set(titulos)
    assert meta and meta["economia_ano"] > 0
