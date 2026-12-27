import sys
from datetime import date
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import analise as A  # noqa: E402


def L(d, v, tipo, cat):
    return {"data": d, "descricao": "x", "valor": v, "tipo": tipo, "categoria": cat}


DF = A.para_dataframe([
    L(date(2025, 12, 5), 100, "saida", "Mercado"),
    L(date(2026, 11, 5), 200, "saida", "Mercado"),
    L(date(2026, 11, 6), 1000, "entrada", "Salário"),
    L(date(2026, 12, 5), 150, "saida", "Mercado"),
    L(date(2026, 12, 6), 50, "saida", "Lazer"),
    L(date(2026, 12, 7), 1000, "entrada", "Salário"),
])


def test_variacao():
    assert A.variacao(150, 200) == -25
    assert A.variacao(10, 0) is None


def test_totais_e_mes_anterior():
    assert A.mes_anterior(2026, 1) == (2025, 12)
    t = A.totais(DF, 2026, 12)
    assert (t["entradas"], t["saidas"], t["saldo"]) == (1000, 200, 800)


def test_categorias():
    c = A.despesas_por_categoria(DF, 2026, 12).set_index("categoria")
    assert c.loc["Mercado", "var_mes"] == -25
    assert c.loc["Mercado", "var_ano"] == 50
    assert c.loc["Lazer", "var_mes"] is None or c.loc["Lazer", "var_mes"] != c.loc["Lazer", "var_mes"]
    assert c["participacao"].sum() == pytest.approx(100)


def test_series():
    m = A.serie_mensal(DF, 2026, 12)
    assert list(m["rotulo"])[0] == "jan/26" or m["tem_dados"].iloc[0]
    assert m["var_saidas"].iloc[-1] == 0  # 200 -> 200
    a = A.serie_anual(DF)
    assert list(a["ano"]) == [2025, 2026]
    assert a["media_saidas"].iloc[1] == 200
    assert a["var_media_saidas"].iloc[1] == 100


def test_com_faturas_troca_pagamento_pelas_compras():
    import analise
    lancs = [{"data": "2026-12-10", "descricao": "PAGTO FATURA", "valor": 300.0, "tipo": "saida",
              "categoria": "Cartão de crédito", "forma": "", "pessoa": "", "interna": 0},
             {"data": "2026-12-05", "descricao": "SALARIO", "valor": 1000.0, "tipo": "entrada",
              "categoria": "Salário", "forma": "", "pessoa": "", "interna": 0},
             {"data": "2026-11-10", "descricao": "PAGTO FATURA", "valor": 250.0, "tipo": "saida",
              "categoria": "Cartão de crédito", "forma": "", "pessoa": "", "interna": 0}]
    fats = [{"id": 1, "vencimento": "2026-12-10"}]
    itens = [{"vencimento": "2026-12-10", "descricao": "FARMACIA", "valor": 120.0, "categoria": "Farmácia"},
             {"vencimento": "2026-12-10", "descricao": "MERCADO", "valor": 180.0, "categoria": "Mercado"}]
    df = analise.para_dataframe(analise.com_faturas(lancs, fats, itens))
    dez = analise.totais(df, 2026, 12)
    assert dez["saidas"] == 300.0 and dez["entradas"] == 1000.0
    cats = analise.despesas_por_categoria(df, 2026, 12)
    assert set(cats[cats["atual"] > 0]["categoria"]) == {"Farmácia", "Mercado"}
    assert analise.totais(df, 2026, 11)["saidas"] == 250.0  # mês sem fatura: fica o pagamento


def test_pagamento_de_outro_cartao_continua_nos_gastos():
    import analise
    import insights
    lanc = lambda desc, v: {"data": "2026-12-03", "descricao": desc, "valor": v, "tipo": "saida",  # noqa: E731
                            "categoria": "Cartão de crédito", "forma": "", "pessoa": "", "interna": 0}
    lancs = [lanc("PAGAMENTO DE BOLETO PORTOSEG SA", 40.0), lanc("PAGAMENTO DE FATURA FATURA PAGA ITAU MULTIPL", 300.0)]
    fats = [{"id": 1, "banco": "Itaú", "vencimento": "2026-12-01", "total_fatura": 300.0, "total_lancamentos": 300.0}]
    itens = [{"vencimento": "2026-12-01", "descricao": "MERCADO", "valor": 300.0, "categoria": "Mercado",
              "parcela": "", "data": "2026-11-10"}]
    df = analise.para_dataframe(analise.com_faturas(lancs, fats, itens))
    assert analise.totais(df, 2026, 12)["saidas"] == 340.0
    assert insights.gastos_detalhados(lancs, fats, itens)["valor"].sum() == 340.0


def test_fatura_paga_no_mes_anterior_conta_no_mes_do_pagamento():
    import analise
    lanc = lambda d, desc, v: {"data": d, "descricao": desc, "valor": v, "tipo": "saida",  # noqa: E731
                               "categoria": "Cartão de crédito", "forma": "", "pessoa": "", "interna": 0}
    lancs = [lanc("2026-11-25", "FATURA PAGA ITAU", 300.0), lanc("2026-12-03", "BOLETO PORTOSEG", 40.0)]
    fats = [{"id": 1, "banco": "Itaú", "vencimento": "2026-12-01", "total_fatura": 300.0, "total_lancamentos": 300.0},
            {"id": 2, "banco": "Itaú", "vencimento": "2027-01-01", "total_fatura": 90.0, "total_lancamentos": 90.0}]
    datas = analise.datas_de_pagamento(fats, lancs)
    assert datas == {1: "2026-11-25"}  # a de janeiro ainda não foi paga; o boleto da Porto não é dela
    fats[0]["pago_em"] = datas[1]
    itens = [{"vencimento": "2026-12-01", "descricao": "MERCADO", "valor": 300.0,
              "categoria": "Mercado", "pago_em": datas[1]}]
    df = analise.para_dataframe(analise.com_faturas(lancs, fats[:1], itens))
    assert analise.totais(df, 2026, 11)["saidas"] == 300.0  # paga em novembro: as compras contam em novembro
    assert analise.totais(df, 2026, 12)["saidas"] == 40.0  # e não contam de novo no mês do vencimento
    import insights
    g = insights.gastos_detalhados(lancs, fats[:1], [{**itens[0], "parcela": "", "data": "2026-11-10"}])
    assert sorted(zip(g["mes"], g["valor"])) == [(11, 300.0), (12, 40.0)]


def test_fatura_paga_depois_ou_em_aberto_conta_no_vencimento():
    import analise
    assert analise.conta_em({"vencimento": "2026-12-01"}) == "2026-12-01"
    assert analise.conta_em({"vencimento": "2026-12-10", "pago_em": "2026-12-03"}) == "2026-12-10"
    assert analise.conta_em({"vencimento": "2026-12-28", "pago_em": "2027-01-04"}) == "2026-12-28"
    assert analise.conta_em({"vencimento": "2027-01-01", "pago_em": "2026-12-30"}) == "2026-12-30"


def test_vencimento_pelo_nome_do_arquivo():
    from datetime import date

    import faturas
    ultima = date(2026, 11, 24)
    assert faturas.vencimento_do_nome("Nubank_2026-12-01.csv", ultima) == date(2026, 12, 1)
    assert faturas.vencimento_do_nome("fatura-12-2026.csv", ultima) == date(2026, 12, 1)
    assert faturas.vencimento_do_nome("Fatura Dezembro 2026.csv", ultima) == date(2026, 12, 1)
    assert faturas.vencimento_do_nome("fatura.csv", ultima) is None
    assert faturas.vencimento_do_nome("baixado-2025-01-03.csv", ultima) is None  # não combina com as compras
    csv = "date,title,amount\n2026-11-20,Loja Exemplo,10.00\n2026-11-24,Outra Loja,5.00\n".encode()
    assert faturas.ler_fatura(csv, "Nubank_2026-12-01.csv").vencimento == date(2026, 12, 1)


def test_trocar_categoria_leva_os_iguais_mas_nao_as_excecoes(tmp_path):
    import db
    from datetime import date

    b = db.Banco(tmp_path / "f.db")
    c = {x["nome"]: x["id"] for x in b.listar_categorias("saida")}

    def novo(desc, cat, mes):
        b.criar_lancamento(data_=date(2026, mes, 5), descricao=desc, valor=10.0, tipo="saida", categoria_id=c[cat])

    novo("LOJA EXEMPLO 01/10", "Compras", 9)
    novo("LOJA EXEMPLO 02/10", "Outras despesas", 10)
    novo("LOJA EXEMPLO 03/10", "Lazer", 11)  # exceção feita à mão
    novo("OUTRA LOJA", "Compras", 11)
    cats = lambda: {l["descricao"]: l["categoria"] for l in b.listar_lancamentos()}  # noqa: E731
    antes = cats()
    feito = b.mudar_iguais("LOJA EXEMPLO 04/10", "saida", c["Compras"], c["Mercado"])
    assert cats() == {**antes, "LOJA EXEMPLO 01/10": "Mercado", "LOJA EXEMPLO 02/10": "Mercado"}
    assert b.sugerir_categoria("LOJA EXEMPLO 05/10", "saida") == c["Mercado"]
    b.desfazer_iguais(feito)
    assert cats() == antes
    assert b.sugerir_categoria("LOJA EXEMPLO 05/10", "saida") != c["Mercado"]


def test_aplicacao_e_resgate_ficam_fora_dos_totais_mas_mexem_no_saldo(tmp_path):
    import analise
    import calendario
    import db
    from datetime import date
    from importador import categoria_investimento

    assert categoria_investimento("SAIDA APLICACAO CDB 0012", "saida") == "Aplicação"
    assert categoria_investimento("RESGATE CDB DI", "entrada") == "Resgate"
    assert categoria_investimento("RENDIMENTO APLIC AUT", "entrada") is None
    assert categoria_investimento("APLICATIVO DE MUSICA", "saida") is None
    assert categoria_investimento("RESGATE DE PONTOS", "entrada") is None
    for tipo in ("entrada", "saida"):
        b0 = db.Banco(tmp_path / "d.db")
        nomes = {c["id"]: c["nome"] for c in b0.listar_categorias(tipo)}
        assert nomes[b0.sugerir_categoria("DEPÓSITO EM DINHEIRO", tipo)] == "Depósito"

    b = db.Banco(tmp_path / "f.db")

    def novo(desc, valor, tipo, dia):
        b.criar_lancamento(data_=date(2026, 12, dia), descricao=desc, valor=valor, tipo=tipo,
                           categoria_id=b.sugerir_categoria(desc, tipo))

    novo("SALARIO", 1000.0, "entrada", 1)
    novo("APLICACAO CDB", 400.0, "saida", 2)
    novo("RESGATE CDB", 100.0, "entrada", 3)

    def totais():
        t = analise.totais(analise.para_dataframe(b.listar_lancamentos()), 2026, 12)
        return t["entradas"], t["saidas"]

    assert totais() == (1000.0, 0)
    assert calendario.dias_do_mes(b.listar_lancamentos(), 2026, 12)["saldo_fim"] == 700.0
    inv = analise.resumo_investimentos(b.listar_lancamentos(), 2026, 12)
    assert (inv["aplicado"], inv["resgatado"]) == (400.0, 100.0)
    b.definir_investimentos_nos_totais(True)
    assert totais() == (1100.0, 400.0)
    assert b.sugerir_categoria("PIX COM CARTAO", "saida") != b.sugerir_categoria("APLICACAO CDB", "saida")


def test_fatura_e_referente_ao_mes_anterior_ao_vencimento():
    assert A.referente_a({"vencimento": "2027-01-10"}) == "referente a dezembro"
    assert A.referente_a({"vencimento": "2026-12-05"}) == "referente a novembro"


def test_banco_conta_a_fatura_paga_antes_no_mes_do_pagamento(tmp_path):
    import faturas
    from db import Banco
    b = Banco(str(tmp_path / "f.db"))
    ids = {c["nome"]: c["id"] for c in b.listar_categorias("saida")}
    f = faturas.Fatura("Itaú", "1111", date(2027, 1, 1), date(2026, 12, 24), 100.0, 100.0,
                       itens=[faturas.ItemFatura(date(2026, 12, 15), "MERCADO", 100.0)])
    b.salvar_fatura(f, categorias=[ids["Mercado"]])
    b.criar_lancamento(date(2026, 12, 28), "FATURA PAGA ITAU", 100.0, "saida", ids["Cartão de crédito"])
    total = lambda a, m: sum(l["valor"] for l in b.lancamentos_com_faturas(a, m))  # noqa: E731
    assert (total(2026, 12), total(2027, 1)) == (100.0, 0)
    salvas = b.listar_faturas(2027, 1)  # a aba do cartão continua pelo vencimento
    assert [(x["conta_em"], x["pago_em"]) for x in salvas] == [("2026-12-28", "2026-12-28")]
    previstas = __import__("calendario").mes_futuro([], 2027, 1, date(2026, 12, 29), faturas=[
        {"nome": "Fatura Itaú", "vencimento": date(2027, 1, 1), "valor": 0.0}])
    assert not previstas or not previstas["contas"]


def test_cartao_junto_uma_fatia_e_o_que_tem_dentro():
    por_cat = {"Saúde": 2400.0, "Mercado": 1040.0, "Jogos": 340.0, "Cartão de crédito": 100.0}
    itens = [("Mercado", 500.0), ("Mercado", 120.0), ("Jogos", 340.0)]
    junto, dentro = A.cartao_junto(por_cat, itens)
    assert junto == [("Saúde", 2400.0), ("Cartão de crédito", 1060.0), ("Mercado", 420.0)]
    assert dentro == [("Mercado", 620.0), ("Jogos", 340.0), (A.SEM_FATURA, 100.0)]
    assert sum(v for _, v in junto) == sum(por_cat.values())


def test_cartao_junto_sem_fatura_no_mes_nao_muda_nada():
    junto, dentro = A.cartao_junto({"Cartão de crédito": 50.0, "Casa": 80.0}, [])
    assert junto == [("Casa", 80.0), ("Cartão de crédito", 50.0)] and dentro == []


def test_fatura_paga_adiantada_aparece_no_mes_em_que_contou():
    fats = [{"id": 1, "vencimento": "2026-11-01", "conta_em": "2026-10-24", "pago_em": "2026-10-24"},
            {"id": 2, "vencimento": "2026-12-01", "conta_em": "2026-11-25", "pago_em": "2026-11-25"},
            {"id": 3, "vencimento": "2026-11-10", "conta_em": "2026-11-10", "pago_em": None}]
    assert [f["id"] for f in A.pagas_adiantadas(fats, 2026, 11)] == [2]
    assert A.pagas_adiantadas(fats, 2026, 12) == []


def test_nota_da_aba_do_cartao_diz_em_que_mes_contou():
    paga = {"vencimento": "2026-12-01", "conta_em": "2026-11-25", "pago_em": "2026-11-25"}
    assert A.nota_do_cartao([paga]) == ("Paga em 25/11, antes do mês do vencimento: estes gastos contaram em "
                                        "novembro, não neste mês. Aqui você vê o que tem dentro da fatura.")
    normal = {"vencimento": "2026-12-01", "conta_em": "2026-12-01", "pago_em": None}
    assert A.nota_do_cartao([normal]) == ("Estes gastos já entram no total do mês, cada um na sua categoria. "
                                          "Aqui você vê o que tem dentro da fatura.")


def test_situacao_da_fatura_no_quadro_do_inicio():
    paga = {"vencimento": "2026-12-01", "conta_em": "2026-11-25", "pago_em": "2026-11-25"}
    assert A.situacao_fatura(paga, 2026, 11) == ("✓ Paga em 25/11 · conta neste mês", True)
    assert A.situacao_fatura(paga, 2026, 12) == ("✓ Paga em 25/11 · contou em novembro", False)
    aberta = {"vencimento": "2026-12-10", "conta_em": "2026-12-10", "pago_em": None}
    assert A.situacao_fatura(aberta, 2026, 12) == ("Sem pagamento no extrato · conta neste mês", True)


def _fat(total=1900.0, gasto=1900.0, banco="Itaú"):
    return {"id": 1, "banco": banco, "vencimento": "2026-12-01", "total_fatura": total, "total_lancamentos": gasto}


def test_pagamento_de_outro_cartao_sem_nome_do_banco_nao_some():
    pagos = [(1900.0, "PAGAMENTO DE FATURA"), (430.0, "PAGAMENTO DE FATURA")]
    assert A.pagamentos_cobertos(pagos, [_fat()]) == {0}
    assert A.pagamentos_cobertos([(430.0, "PAGAMENTO DE FATURA")], [_fat()]) == set()


def test_fatura_paga_em_duas_vezes_ou_com_boleto_zerado_nao_dobra():
    pagos = [(900.0, "PAGTO FATURA"), (1000.0, "PAGTO FATURA")]
    assert A.pagamentos_cobertos(pagos, [_fat()]) == {0, 1}
    assert A.pagamentos_cobertos([(1900.0, "PAGTO FATURA")], [_fat(total=0.0)]) == {0}
    assert A.pagamentos_cobertos([(80.0, "FATURA PAGA ITAU")], [_fat()]) == {0}
    assert A.pagamentos_cobertos([(80.0, "BOLETO PORTOSEG")], [_fat()]) == set()


def test_outro_cartao_sem_nome_nao_muda_o_mes_da_fatura():
    l = [{"data": "2026-11-25", "valor": 430.0, "tipo": "saida", "categoria": A.CARTAO, "descricao": "PAGTO FATURA"}]
    assert A.datas_de_pagamento([_fat()], l) == {}


def _f(i, banco, venc, valor):
    return {"id": i, "banco": banco, "vencimento": venc, "total_fatura": valor, "total_lancamentos": valor}


def _p(d, valor, desc="PAGAMENTO DE FATURA"):
    return {"data": d, "valor": valor, "tipo": "saida", "categoria": A.CARTAO, "descricao": desc}


def _fora(fats, pagos):
    return sorted(n for n in range(len(pagos)) if n not in {pagos.index(x) for x in A.com_faturas(pagos, fats, [])
                                                              if x in pagos})


def test_fatura_paga_em_duas_vezes_virando_o_mes_nao_dobra():
    fats = [_f(1, "Itaú", "2026-12-01", 1000.0)]
    assert _fora(fats, [_p("2026-11-28", 700.0), _p("2026-12-01", 300.0)]) == [0, 1]


def test_dois_cartoes_no_mes_cada_pagamento_vai_para_a_sua_fatura():
    fats = [_f(1, "Itaú", "2026-12-28", 1560.0), _f(2, "Nubank", "2026-12-20", 3680.0)]
    assert _fora(fats, [_p("2026-12-22", 3766.0), _p("2026-12-28", 1639.0)]) == [0, 1]


def test_pagamento_sem_nome_nao_tira_a_data_de_quem_diz_o_banco():
    fats = [_f(1, "Itaú", "2026-11-01", 1562.0), _f(2, "Nubank", "2026-11-03", 3155.0)]
    pagos = [_p("2026-10-31", 2200.0), _p("2026-11-03", 955.0), _p("2026-11-03", 1582.0, "FATURA PAGA ITAU")]
    assert _fora(fats, pagos) == [0, 1, 2]
    assert A.datas_de_pagamento(fats, pagos) == {1: "2026-11-03", 2: "2026-10-31"}


def test_comparacao_do_saldo_segue_o_rotulo_sobrou_ou_faltou():
    from analise import comparacao_saldo as c
    assert c(1200, 1000) == (1200, 1000, False)    # sobrou mais
    assert c(-1291.68, -4730) == (1291.68, 4730, True)  # faltou menos: cai, e cair é bom
    assert c(-80, 1000) == (-80, 1000, False)      # virou falta: mostra a piora do saldo
    assert c(500, -1000) == (500, -1000, False)
