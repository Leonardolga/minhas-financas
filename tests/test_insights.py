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


# ---------------- v1.11: fixas, previsão, cobranças estranhas, metas ----------------
def _historico():
    lancs = []
    for m in range(1, 6):
        lancs += [_l(date(2026, m, 5), "ALUGUEL APTO", 1500, "Moradia"),
                  _l(date(2026, m, 8), "ENEL ENERGIA", 150, "Contas e serviços"),
                  _l(date(2026, m, 10), "ACADEMIA SMART", 99.9, "Lazer"),
                  _l(date(2026, m, 12), "MERCADO DIA", 400, "Mercado"),
                  _l(date(2026, m, 20), "TRANSFERENCIA POUPANCA", 300, "Poupança")]
    return lancs


def test_fixas_variaveis():
    g = I.gastos_detalhados(_historico(), [], [])
    r = I.fixas_variaveis(g, 2026, 5, entradas=5000)
    # aluguel e luz por categoria, academia por repetir todo mês; mercado varia; poupança à parte
    assert r["fixas"] == 1500 + 150 + 99.9
    assert r["variaveis"] == 400 and r["poupanca"] == 300
    assert r["sobra_depois_fixas"] == 5000 - 1749.9
    assert {i["nome"] for i in r["itens_fixos"]} >= {"Aluguel Apto", "Academia Smart"}


def test_previsao_mes_e_orcamento_em_risco():
    lancs = _historico() + [_l(date(2026, 6, 5), "ALUGUEL APTO", 1500, "Moradia"),
                            _l(date(2026, 6, 9), "MERCADO DIA", 300, "Mercado")]
    g = I.gastos_detalhados(lancs, [], [])
    p = I.previsao_mes(g, 2026, 6, date(2026, 6, 10))
    assert p["ate_agora"] == 1800
    faltam = {f["nome"] for f in p["fixas_faltando"]}
    assert "Enel Energia" in faltam and "Academia Smart" in faltam and "Aluguel Apto" not in faltam
    # mercado: 300 em 10 dias; nos 20 que faltam, ritmo que mistura o do mês (30/dia) e a média (400/30 por dia),
    # pesando mais a média no começo do mês
    peso = (10 / 30) ** 3
    mercado = 300 + 20 * (peso * 30 + (1 - peso) * 400 / 30)
    assert round(p["por_categoria"]["Mercado"]) == round(mercado)
    assert round(p["previsto"]) == round(1500 + mercado + 150 + 99.9)  # poupança não entra na previsão
    risco = I.orcamento_em_risco(p, {"Mercado": 500, "Moradia": 2000}, {"Mercado": 300, "Moradia": 1500})
    assert [r["categoria"] for r in risco] == ["Mercado"]
    assert I.previsao_mes(g, 2026, 5, date(2026, 6, 10)) is None  # só o mês corrente


def test_cobrancas_estranhas():
    lancs = _historico() + [
        _l(date(2026, 6, 8), "ENEL ENERGIA", 260, "Contas e serviços"),       # acima do normal
        _l(date(2026, 6, 14), "NETFLIX.COM", 55.9, "Assinaturas"),             # nova
        _l(date(2026, 6, 15), "LOJA XPTO", 89.9, "Compras"),                   # em dobro
        _l(date(2026, 6, 16), "LOJA XPTO", 89.9, "Compras"),
        _l(date(2026, 6, 12), "MERCADO DIA", 410, "Mercado"),                 # normal
        _l(date(2026, 6, 18), "PIX ENVIADO ANA", 50, "PIX", pessoa="Ana"),
        _l(date(2026, 6, 18), "PIX ENVIADO ANA", 50, "PIX", pessoa="Ana"),     # pessoa: não é aviso
    ]
    g = I.gastos_detalhados(lancs, [], [])
    avisos = I.cobrancas_estranhas(g, 2026, 6)
    assert [(a["tipo"], a["nome"]) for a in avisos] == [("dobro", "Loja Xpto"), ("acima", "Enel Energia"),
                                                        ("nova", "Netflix")]


def test_progresso_meta():
    lancs = _historico()
    meta = {"alvo": 3000, "inicial": 500, "usar_poupanca": 1, "criada": "2026-03-01", "prazo": "2026-12-31"}
    p = I.progresso_meta(meta, lancs, date(2026, 6, 1))
    assert p["juntado"] == 500 + 3 * 300  # março, abril e maio
    assert p["falta"] == 1600 and p["meses"] == 6 and round(p["por_mes"], 2) == 266.67
    assert not p["concluida"] and not p["atrasada"]
    # duas metas dividindo a poupança: 60% e 40%
    viagem = dict(meta, parte=60, id=1)
    reserva = dict(meta, parte=40, id=2, inicial=0)
    assert I.progresso_meta(viagem, lancs, date(2026, 6, 1))["juntado"] == 500 + 0.6 * 900
    assert I.progresso_meta(reserva, lancs, date(2026, 6, 1))["juntado"] == 0.4 * 900
    assert I.partes_poupanca([viagem, reserva]) == 100
    assert I.partes_poupanca([viagem, reserva], sem_id=1) == 40
    assert I.partes_poupanca([meta, dict(meta, usar_poupanca=0)]) == 100  # sem "parte" = 100%


def test_compras_soltas_nao_viram_acima_do_normal():
    lancs = []
    for m in range(1, 7):
        lancs.append(_l(date(2026, m, 3), "PADARIA PAO", 30, "Outras despesas"))
        if m == 6:  # várias idas no mês: não é "conta acima do normal"
            lancs += [_l(date(2026, 6, d), "PADARIA PAO", 30, "Outras despesas") for d in (10, 17, 24)]
    avisos = I.cobrancas_estranhas(I.gastos_detalhados(lancs, [], []), 2026, 6)
    assert [a for a in avisos if a["tipo"] == "acima"] == []


def test_previsao_compra_grande_nao_puxa_o_ritmo():
    lancs = _historico() + [_l(date(2026, 6, 5), "ALUGUEL APTO", 1500, "Moradia"),
                            _l(date(2026, 6, 3), "LOJA DE MOVEIS", 3000, "Compras")]
    g = I.gastos_detalhados(lancs, [], [])
    p = I.previsao_mes(g, 2026, 6, date(2026, 6, 6))
    # a compra de 3.000 conta uma vez; o resto do mês segue a média (mercado 400)
    assert p["compras_grandes"] == 3000
    assert p["previsto"] < 1500 + 3000 + 400 + 150 + 99.9 + 50


def test_erro_da_previsao_usa_meses_passados():
    lancs = []
    for m in range(1, 8):
        lancs += [_l(date(2026, m, 5), "ALUGUEL APTO", 1500, "Moradia"),
                  _l(date(2026, m, 8), "ENEL ENERGIA", 150, "Contas e serviços"),
                  _l(date(2026, m, 12), "MERCADO DIA", 200, "Mercado"),
                  _l(date(2026, m, 25), "MERCADO DIA", 200, "Mercado")]
    g = I.gastos_detalhados(lancs, [], [])
    erro = I.erro_da_previsao(g, 2026, 7, 15)
    assert erro is not None and erro < 5  # meses iguais: a previsão quase não erra
    assert I.erro_da_previsao(g, 2026, 3, 15) is None  # pouco histórico


def test_previsao_com_extrato_atrasado_conta_ate_o_ultimo_gasto():
    lancs = _historico() + [_l(date(2026, 6, 9), "MERCADO DIA", 300, "Mercado")]
    g = I.gastos_detalhados(lancs, [], [])
    atrasado = I.previsao_mes(g, 2026, 6, date(2026, 6, 25))
    assert atrasado["dia"] == 9
    assert atrasado["previsto"] == I.previsao_mes(g, 2026, 6, date(2026, 6, 9))["previsto"]
    assert I.previsao_mes(g, 2026, 6, date(2026, 6, 11))["dia"] == 11


def test_sem_mes_anterior_nao_ha_previsao():
    lancs = [_l(date(2026, 6, 3), "PLANO DE SAUDE", 6000, "Saúde")]
    g = I.gastos_detalhados(lancs, [], [])
    p = I.previsao_mes(g, 2026, 6, date(2026, 6, 4))
    assert p["sem_historico"] and p["previsto"] == 6000  # só o que já foi, nada esticado


def test_estorno_repetido_nao_e_cobranca_em_dobro():
    lancs = _historico() + [_l(date(2026, 6, 20), "ESTORNO LOJA", -35, "Compras"),
                            _l(date(2026, 6, 20), "ESTORNO LOJA", -35, "Compras")]
    avisos = I.cobrancas_estranhas(I.gastos_detalhados(lancs, [], []), 2026, 6)
    assert [a for a in avisos if a["tipo"] == "dobro"] == []
