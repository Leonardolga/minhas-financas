"""Calendário do mês e projeção do mês seguinte (dados inventados)."""
from datetime import date

import calendario
import importador


def L(d, desc, valor, tipo="saida", cat="Outras despesas", conta=1, pessoa="", interna=0):
    return {"data": d, "descricao": desc, "valor": valor, "tipo": tipo, "categoria": cat, "conta_id": conta,
            "pessoa": pessoa, "interna": interna}


def test_saldo_dia_a_dia_a_partir_do_saldo_da_conta():
    contas = [{"id": 1, "nome": "Banco Teste", "saldo": 1000.0, "saldo_data": "2026-03-31"}]
    ls = [L(date(2026, 3, 5), "SALARIO EMPRESA X", 3000, "entrada", "Salário"),
          L(date(2026, 3, 10), "ALUGUEL", 1500, cat="Moradia"),
          L(date(2026, 3, 20), "MERCADO BOM", 2600, cat="Mercado")]
    r = calendario.dias_do_mes(ls, 2026, 3, contas)
    assert r["modo"] == "conta"
    # 1000 no fim do mês = início + 3000 − 1500 − 2600 → início 2100
    assert r["saldo_inicio"] == 2100
    dias = {x["dia"].day: x for x in r["dias"]}
    assert dias[5]["entradas"] == 3000 and dias[5]["saldo"] == 5100
    assert dias[10]["saldo"] == 3600
    assert dias[31]["saldo"] == 1000 == r["saldo_fim"]
    assert r["menor"] == (date(2026, 3, 20), 1000)


def test_saldo_negativo_e_sem_saldo_vira_sobra_do_mes():
    ls = [L(date(2026, 3, 2), "LOJA", 500), L(date(2026, 3, 5), "SALARIO", 800, "entrada", "Salário")]
    r = calendario.dias_do_mes(ls, 2026, 3, contas=[])
    assert r["modo"] == "sobra" and r["saldo_inicio"] == 0
    assert r["dias"][1]["saldo"] == -500  # dia 2 fica vermelho
    assert r["dias"][4]["saldo"] == 300


def test_dias_futuros_sem_saldo_e_entre_contas_nao_conta_como_gasto():
    ls = [L(date(2026, 3, 2), "TRANSF ENTRE CONTAS", 200, cat="Transferência entre contas", interna=1)]
    r = calendario.dias_do_mes(ls, 2026, 3, contas=[], hoje=date(2026, 3, 15))
    assert r["dias"][1]["saidas"] == 0 and r["dias"][1]["itens"][0]["interna"]
    assert r["dias"][14]["saldo"] == 0 and r["dias"][15]["saldo"] == 0 and r["dias"][15]["projetado"] and not r["dias"][14]["projetado"]


def test_meses_base_pula_o_mes_de_hoje():
    assert calendario.meses_base(2027, 1, date(2026, 12, 23)) == [(2026, m) for m in range(6, 12)]
    assert calendario.meses_base(2026, 12, date(2027, 2, 1)) == [(2026, m) for m in range(6, 12)]


def _tres_meses():
    ls = []
    for m, luz, cartao in ((1, 180, 900), (2, 190, 1400), (3, 185, 600)):
        ls += [L(date(2026, m, 5), "SALARIO EMPRESA X", 4000, "entrada", "Salário"),
               L(date(2026, m, 10), "ALUGUEL APTO", 1500, cat="Moradia"),
               L(date(2026, m, 12), "CIA LUZ TESTE", luz, cat="Contas e serviços"),
               L(date(2026, m, 15), "PAGTO CARTAO", cartao, cat="Cartão de crédito"),
               L(date(2026, m, 20), "TRANSF POUPANCA", 300, cat="Poupança"),
               L(date(2026, m, 3), "MERCADO A", 200, cat="Mercado"),
               L(date(2026, m, 17), "MERCADO B", 100, cat="Mercado"),
               L(date(2026, m, 8), "PIX ENVIADO", 120, cat="PIX", pessoa="Fulana Inventada")]
    ls.append(L(date(2026, 2, 25), "VENDA AVULSA", 600, "entrada", "Outras receitas"))
    return ls


def test_projecao_coloca_cada_conta_no_dia_e_separa_fixa_de_variavel():
    p = calendario.projecao(_tres_meses(), 2026, 4, date(2026, 4, 2), saldo_inicio=1000)
    assert p["base"] == [(2026, 1), (2026, 2), (2026, 3)]
    rec = {r["nome"]: r for r in p["recorrentes"]}
    assert rec["Aluguel Apto"]["grupo"] == "fixa" and rec["Aluguel Apto"]["dia"] == 10
    assert rec["Cia Luz Teste"]["grupo"] == "fixa" and rec["Cia Luz Teste"]["valor"] == 185
    assert rec["Pagto Cartao"]["grupo"] == "variavel" and rec["Pagto Cartao"]["valor"] == 900
    assert rec["Transf Poupanca"]["grupo"] == "poupanca"
    assert rec["PIX para Fulana Inventada"]["grupo"] == "fixa"  # mesmo valor todo mês
    assert rec["Empresa X"]["grupo"] == "entrada" and rec["Empresa X"]["dia"] == 5
    # mercado aparece 2x por mês com nomes diferentes: dia a dia, espalhado
    assert p["dia_a_dia"] == 295  # completa o total do mês do meio (3.300)
    assert p["entradas"] == 4000 and p["outras_entradas_media"] == 200  # venda avulsa não entra
    gastos = 3300
    assert abs(p["saldo_fim"] - (1000 + 4000 - gastos)) < 0.01
    dia10 = p["dias"][9]
    assert round(dia10["saidas"]) == 1510 and dia10["itens"][0]["nome"] == "Aluguel Apto"


def test_projecao_avisa_quando_o_saldo_fica_negativo():
    p = calendario.projecao(_tres_meses(), 2026, 4, date(2026, 4, 2), saldo_inicio=0)
    # dias 1-4 só gastos do dia a dia (10/dia) → negativo já no dia 1
    assert p["negativo_em"] == date(2026, 4, 1)
    assert p["menor"][1] < 0


def test_projecao_sem_dados_e_com_um_mes_so():
    assert calendario.projecao([], 2026, 4, date(2026, 4, 2)) is None
    ls = [L(date(2026, 3, 10), "ALUGUEL APTO", 1500, cat="Moradia")]
    p = calendario.projecao(ls, 2026, 4, date(2026, 4, 2))
    # um mês só não mostra o que se repete: vai tudo pela média
    assert p["recorrentes"] == [] and p["dia_a_dia"] == 1500


def test_entrada_que_vem_duas_vezes_por_mes_vira_duas_contas():
    ls = []
    for m in (1, 2, 3):
        ls += [L(date(2026, m, 15), "SALARIO EMPRESA X", 1600, "entrada", "Salário"),
               L(date(2026, m, 30 if m != 2 else 27), "SALARIO EMPRESA X", 2400, "entrada", "Salário"),
               L(date(2026, m, 4), "MERCADO BOM", 150, cat="Mercado"),
               L(date(2026, m, 18), "MERCADO BOM", 150, cat="Mercado")]
    p = calendario.projecao(ls, 2026, 4, date(2026, 4, 2))
    entradas = [(r["dia"], r["valor"]) for r in p["recorrentes"] if r["tipo"] == "entrada"]
    assert entradas == [(15, 1600), (30, 2400)]
    assert p["entradas"] == 4000
    assert p["dia_a_dia"] == 300  # mercado 2x por mês continua no dia a dia


def test_sem_saldo_do_banco_comeca_com_o_saldo_final_do_mes_anterior():
    ls = [L(date(2026, 2, 5), "SALARIO", 3000, "entrada", "Salário"), L(date(2026, 2, 10), "LOJA", 1000),
          L(date(2026, 2, 11), "ENTRE CONTAS", 500, interna=1),
          L(date(2026, 3, 2), "LOJA", 500)]
    fev = calendario.dias_do_mes(ls, 2026, 2, contas=[])
    mar = calendario.dias_do_mes(ls, 2026, 3, contas=[])
    assert fev["saldo_fim"] == 2000
    assert mar["saldo_inicio"] == 2000 and mar["dias"][0]["saldo"] == 2000 and mar["dias"][1]["saldo"] == 1500


def test_previstos_entram_nos_dias_que_ainda_nao_chegaram():
    ls = [L(date(2026, 3, 5), "SALARIO", 1000, "entrada", "Salário")]
    prev = [{"id": 1, "data": date(2026, 3, 20), "descricao": "Conserto do carro", "valor": 300, "tipo": "saida",
             "categoria": "Carro"},
            {"id": 2, "data": date(2026, 3, 2), "descricao": "Já passou", "valor": 50, "tipo": "saida"},
            {"id": 3, "data": date(2026, 4, 10), "descricao": "Presente", "valor": 80, "tipo": "saida"}]
    r = calendario.dias_do_mes(ls, 2026, 3, contas=[], hoje=date(2026, 3, 15), previstos=prev)
    assert r["saldo_fim"] == 1000 and r["saidas"] == 0  # o que é de verdade não muda
    assert r["dias"][1]["saidas"] == 0  # previsto de dia que já passou não conta
    assert r["dias"][15]["saldo"] == 1000 and r["dias"][15]["projetado"]
    assert r["dias"][19]["saldo"] == 700 and r["dias"][19]["itens"][0]["previsto"]
    assert r["saldo_previsto_fim"] == 700
    sem = calendario.dias_do_mes(ls, 2026, 3, contas=[], hoje=date(2026, 3, 15))
    assert sem["dias"][19]["saldo"] == 1000 and sem["dias"][19]["projetado"]
    p = calendario.projecao(_tres_meses(), 2026, 4, date(2026, 4, 2), saldo_inicio=1000, previstos=prev)
    assert [x["nome"] for x in p["previstos"]] == ["Presente"]
    base = calendario.projecao(_tres_meses(), 2026, 4, date(2026, 4, 2), saldo_inicio=1000)
    assert abs(p["saldo_fim"] - (base["saldo_fim"] - 80)) < 0.01
    assert p["dias"][9]["saidas"] == base["dias"][9]["saidas"] + 80


def test_valor_pequeno_mostra_centavos():
    assert calendario._curto(0.03) == "0,03"
    assert calendario._curto(-2.5) == "−2,50"
    assert calendario._curto(85.4) == "85"
    assert calendario._curto(1234) == "1,2 mil"


def test_itau_pdf_le_o_saldo_do_dia_mais_recente():
    texto = ("Data Lançamentos Descrição Valor (R$) Saldo (R$)\n"
             "05/03/2026 1.200,00\n"
             "05/03/2026 PIX ENVIADO FULANO -50,00\n"
             "04/03/2026 1.250,00\n"
             "04/03/2026 SALARIO EMPRESA X 1.000,00\n"
             "03/03/2026 250,00\n")
    ex = importador.ler_itau_pdf(texto)
    assert len(ex.transacoes) == 2
    assert ex.saldo == 1200 and ex.saldo_data == date(2026, 3, 5)


def test_esperados_do_mes_traz_o_que_se_repete_e_ainda_nao_veio():
    ls = []
    for m in (9, 10, 11):
        ls.append(L(date(2026, m, 5), "SALARIO EMPRESA X", 3000, "entrada", cat="Salário"))
        ls.append(L(date(2026, m, 27), "PIX ENVIADO FULANO", 100, "saida", cat="PIX", pessoa="Fulano"))
        ls.append(L(date(2026, m, 10), "LUZ", 150, "saida", cat="Contas e serviços"))
    ls.append(L(date(2026, 12, 5), "SALARIO EMPRESA X", 3000, "entrada", cat="Salário"))
    hoje = date(2026, 12, 23)
    es = calendario.esperados_do_mes(ls, 2026, 12, hoje)
    assert [(e["data"].day, e["descricao"]) for e in es] == [(27, "PIX para Fulano")]
    r = calendario.dias_do_mes(ls, 2026, 12, hoje=hoje, esperados=es)
    assert r["dias"][26]["itens"][0]["esperado"] and r["dias"][26]["saidas"] == 100
    assert r["saidas"] == 0  # o esperado não entra nos totais do mês
    assert r["saldo_previsto_fim"] == r["saldo_fim"] - 100
    # já veio: não aparece de novo
    ls.append(L(date(2026, 12, 20), "PIX ENVIADO FULANO", 100, "saida", cat="PIX", pessoa="Fulano"))
    assert calendario.esperados_do_mes(ls, 2026, 12, hoje) == []
    assert calendario.esperados_do_mes(ls, 2026, 11, hoje) == []  # só no mês de hoje


def test_dia_do_mes_projetado_nao_tem_lancamento_para_editar():
    import calendario
    lancs = [{"data": date(2026, m, 2), "descricao": "ALUGUEL", "valor": 900.0, "tipo": "saida",
              "categoria": "Moradia", "id": m} for m in (9, 10, 11)]
    previstos = [{"data": date(2027, 1, 2), "descricao": "Presente", "valor": 50.0, "tipo": "saida",
                  "categoria": "", "id": 7}]
    p = calendario.projecao(lancs, 2027, 1, date(2026, 12, 23), previstos=previstos)
    reais, meus, repetem = calendario.separar_itens(p["dias"][1]["itens"])
    assert reais == []
    assert [i["nome"] for i in meus] == ["Presente"]
    assert len(repetem) == 1 and "id" not in repetem[0]


def test_salario_em_duas_partes_com_nome_que_muda():
    import calendario

    def sal(mes, dia, valor, nome):
        return {"data": date(2026, mes, dia), "descricao": f"SALÁRIO ACME {nome}", "valor": valor,
                "tipo": "entrada", "categoria": "Salário"}

    lancs = [sal(9, 4, 2500.0, "BR TECNOLOGIA DIGITAL"), sal(9, 18, 1900.0, "BR TECNOLOGIA DIGITAL"),
             sal(10, 6, 2500.0, "BR TECNOLOGIA DIGITAL"), sal(10, 20, 1900.0, "BRASIL TECNOLOGIA DIGI"),
             sal(11, 6, 2500.0, "BRASIL TECNOLOGIA DIGI"), sal(11, 19, 1900.0, "BRASIL TECNOLOGIA DIGI")]
    p = calendario.projecao(lancs, 2027, 1, date(2026, 12, 23))
    assert [(r["dia"], r["valor"]) for r in p["recorrentes"]] == [(6, 2500.0), (20, 1900.0)]
    # o 13º (uma vez só, em dezembro) não vira padrão
    lancs += [sal(12, 4, 2500.0, "BRASIL"), sal(12, 18, 1949.0, "BRASIL"), sal(12, 18, 1900.0, "BRASIL")]
    p = calendario.projecao(lancs, 2027, 1, date(2027, 1, 2))
    assert [r["valor"] for r in p["recorrentes"]] == [2500.0, 1900.0]


def test_compra_grande_que_nao_se_repete_fica_fora_do_dia_a_dia():
    import calendario
    lancs = [{"data": date(2026, m, 8), "descricao": nome, "valor": v, "tipo": "saida", "categoria": "Outras despesas"}
             for m, nome, v in ((9, "PADARIA", 40.0), (10, "LANCHE", 60.0), (11, "CONSERTO", 2500.0))]
    p = calendario.projecao(lancs, 2027, 1, date(2026, 12, 23))
    assert [g["valor"] for g in p["grandes"]] == [2500.0]
    assert p["dia_a_dia"] == 60  # o mês do meio, não a média com o conserto


def test_compra_do_mes_separada_do_pedido_extra(tmp_path):
    import calendario
    import db
    import insights

    def compra(mes, dia, valor, marca=None):
        return {"data": date(2026, mes, dia), "descricao": "MERCADO BOM", "valor": valor, "tipo": "saida",
                "categoria": "Alimentação", "fixa": marca, "pessoa": "", "interna": 0}

    lancs = [compra(9, 5, 600.0), compra(9, 17, 45.0), compra(10, 6, 620.0), compra(10, 25, 80.0),
             compra(11, 5, 610.0)]
    p = calendario.projecao(lancs, 2027, 1, date(2026, 12, 23))
    assert [(r["dia"], r["valor"], r["grupo"]) for r in p["recorrentes"]] == [(5, 610.0, "fixa")]
    g = insights.marcar_fixas(insights.gastos_detalhados(lancs, [], []), 2026, 11)
    assert list(g["grupo"]) == ["fixa", "variavel", "fixa", "variavel", "fixa"]
    # compras parecidas várias vezes no mês não viram conta do mês
    soltas = [compra(m, d, 100.0) for m in (9, 10, 11) for d in (3, 5, 7)]
    assert insights.separar_rotina([("M", l["data"], l["valor"], None) for l in soltas]) == [None] * 9
    # a escolha da pessoa vale, também para os de valor parecido
    assert insights.separar_rotina([("M", date(2026, 9, 1), 45.0, 1), ("M", date(2026, 10, 1), 50.0, None),
                                    ("M", date(2026, 10, 2), 600.0, None)]) == [True, True, None]
    b = db.Banco(tmp_path / "f.db")
    cat = b.listar_categorias("saida")[0]["id"]
    i = b.criar_lancamento(data_=date(2026, 12, 1), descricao="X", valor=10.0, tipo="saida", categoria_id=cat, fixa=1)
    assert b.listar_lancamentos()[0]["fixa"] == 1
    b.atualizar_lancamento(i, date(2026, 12, 1), "X", 10.0, "saida", cat, fixa=None)
    assert b.listar_lancamentos()[0]["fixa"] is None


def test_salario_com_nome_diferente_nao_conta_em_dobro():
    ls = [L(date(2026, m, 5), "SALARIO REMUNERACAO" if m < 8 else "SALARIO EMPRESA X", 4000, "entrada", "Salário")
          for m in range(6, 12)]
    ls += [L(date(2026, m, 9), "PIX RECEBIDO", 700, "entrada", "PIX", pessoa="Beltrano Inventado") for m in (6, 8)]
    p = calendario.projecao(ls, 2027, 1, date(2026, 12, 23))
    assert [r["valor"] for r in p["recorrentes"]] == [4000]  # PIX 2 vezes em 6 meses não é certo


def test_falta_pagar_lista_o_que_falta_e_respeita_os_ajustes():
    ls = []
    for m in range(6, 12):
        ls += [L(date(2026, m, 10), "ALUGUEL APTO", 1500, cat="Moradia"),
               L(date(2026, m, 27), "PIX ENVIADO", 100, cat="PIX", pessoa="Beltrano Inventado"),
               L(date(2026, m, 8), "PIX ENVIADO", 300, cat="Saúde", pessoa="Sicrana Inventada"),
               L(date(2026, m, 22), "PIX ENVIADO", 300, cat="Saúde", pessoa="Sicrana Inventada")]
    ls += [L(date(2026, 12, 10), "ALUGUEL APTO", 1500, cat="Moradia"),
           L(date(2026, 12, 15), "PIX ENVIADO", 300, cat="Saúde", pessoa="Sicrana Inventada")]
    for i, l in enumerate(ls):
        l["id"] = i
    anotado = [{"id": 1, "data": date(2026, 12, 31), "descricao": "Presente", "valor": 80.0, "tipo": "saida"}]
    f = calendario.falta_pagar(ls, 2026, 12, date(2026, 12, 18), previstos=anotado)
    nomes = [i["nome"] for i in f["itens"]]
    assert "Aluguel Apto" not in nomes  # já pago
    assert {"PIX para Beltrano Inventado", "PIX para Sicrana Inventada", "Presente"} <= set(nomes)
    assert f["total"] == 180  # duas vezes no mês: "pode acontecer", só soma se a pessoa marcar
    sicrana = next(i for i in f["itens"] if "Sicrana" in i["nome"])
    assert sicrana["grupo"] == "pode" and sicrana["valor"] == 300
    chave = next(i["chave"] for i in f["itens"] if i["nome"] == "Presente")
    outra = next(i["chave"] for i in f["itens"] if "Beltrano" in i["nome"])
    f = calendario.falta_pagar(ls, 2026, 12, date(2026, 12, 18), previstos=anotado,
                               ajustes={"tirados": [chave], "valores": {outra: 150}})
    assert f["total"] == 150
    assert calendario.falta_pagar(ls, 2026, 11, date(2026, 12, 18)) is None


def test_despesa_que_nao_veio_nos_dois_ultimos_meses_vira_sugestao():
    def saida(mes, dia, desc, valor):
        return {"data": date(2026, mes, dia), "descricao": desc, "valor": valor, "tipo": "saida",
                "categoria": "Lazer", "interna": 0}
    ls = [saida(m, 5, "CLUBE INVENTADO", 90.0) for m in (1, 2, 3)]
    ls += [saida(m, 8, "ACADEMIA INVENTADA", 100.0) for m in (1, 2, 3, 4)]
    ls += [saida(m, 9, "CURSO INVENTADO", 50.0) for m in (1, 2, 4)]  # só um dos 2 últimos
    p = calendario.projecao(ls, 2026, 5, date(2026, 5, 2), so_recentes=True)
    assert [r["nome"].upper() for r in p["recorrentes"]] == ["ACADEMIA INVENTADA"]
    assert sorted(r["valor"] for r in p["sugestoes"]) == [50.0, 90.0]
    sem = calendario.projecao(ls, 2026, 5, date(2026, 5, 2))
    assert len(sem["recorrentes"]) == 3 and not sem["sugestoes"]
    saidas = lambda x: sum(d["saidas"] for d in x["dias"])
    assert saidas(p) <= saidas(sem) - 139
    # anotada pela pessoa: deixa de ser sugestão e passa a contar
    anotada = [{"data": date(2026, 5, 5), "descricao": p["sugestoes"][0]["nome"], "valor": 90.0, "tipo": "saida"}]
    q = calendario.projecao(ls, 2026, 5, date(2026, 5, 2), so_recentes=True, previstos=anotada)
    assert [r["valor"] for r in q["sugestoes"]] == [50.0]


def test_contas_conhecidas_para_repetir():
    ls = [{"data": date(2026, m, d), "descricao": desc, "valor": v, "tipo": "saida", "categoria": "Lazer",
           "interna": 0} for m, d, desc, v in [(1, 20, "CLUBE INVENTADO", 80.0), (3, 22, "CLUBE INVENTADO", 90.0),
                                               (2, 3, "CURSO INVENTADO", 50.0)]]
    c = calendario.contas_conhecidas(ls)
    assert [(x["valor"], x["dia"]) for x in c] == [(90.0, 21), (50.0, 3)]
    assert calendario.dia_para_incluir(21, 2026, 4, date(2026, 4, 2)) == 21
    assert calendario.dia_para_incluir(3, 2026, 4, date(2026, 4, 2)) == 30


def test_fechamento_compara_o_previsto_e_excecao_sai_da_projecao():
    def saida(i, mes, dia, desc, valor, fixa=None):
        return {"id": i, "data": date(2026, mes, dia), "descricao": desc, "valor": valor, "tipo": "saida",
                "categoria": "Lazer", "interna": 0, "fixa": fixa}
    ls = [saida(m, m, 8, "ACADEMIA INVENTADA", 100.0) for m in (1, 2, 3)]
    ls += [saida(10 + m, m, 12, "CLUBE INVENTADO", 50.0) for m in (1, 2, 3)]
    ls += [saida(4, 4, 8, "ACADEMIA INVENTADA", 130.0), saida(99, 4, 20, "CONSERTO INVENTADO", 700.0)]
    r = calendario.fechamento(ls, 2026, 4, date(2026, 5, 3))
    assert {x["nome"].upper(): x["situacao"] for x in r["linhas"]} == {
        "ACADEMIA INVENTADA": "veio maior", "CLUBE INVENTADO": "não veio"}
    assert [l["id"] for l in r["fora"]] == [99] and r["real"] == 830.0
    marcados = [dict(l, fixa=2) if l["id"] >= 10 else l for l in ls]
    p = calendario.projecao(marcados, 2026, 5, date(2026, 5, 3))
    assert [x["nome"].upper() for x in p["recorrentes"]] == ["ACADEMIA INVENTADA"]


def test_frequencia_vale_tambem_para_entradas():
    def entrada(mes, dia, valor, fixa=None, nome="PIX RECEBIDO PESSOA INVENTADA"):
        return {"data": date(2026, mes, dia), "descricao": nome, "valor": valor, "tipo": "entrada",
                "categoria": "PIX", "pessoa": "Pessoa Inventada", "fixa": fixa}

    def previstas(lancs):
        p = calendario.projecao(lancs, 2027, 1, date(2026, 12, 20))
        return [r["valor"] for r in p["recorrentes"] if r["tipo"] == "entrada"]

    base = [entrada(m, 9, 140) for m in range(6, 12)]
    assert previstas(base) == [140]
    assert previstas([*base[:-1], entrada(11, 9, 140, fixa=0)]) == []  # dia a dia: não conta com ela
    uma = [entrada(11, 5, 90, nome="PIX RECEBIDO OUTRA ORIGEM")]
    assert previstas(uma) == []
    assert previstas([entrada(11, 5, 90, fixa=1)]) == [90]  # a pessoa disse que é de todo mês
    assert previstas([*base, entrada(12, 9, 300, fixa=1, nome="ALUGUEL RECEBIDO INVENTADO") | {"pessoa": ""}]) \
        == [300, 140]  # marcada no mês corrente já vale para o próximo (ordenadas pelo dia e valor)


def test_mes_futuro_mostra_salario_contas_fixas_boletos_e_fatura():
    hoje = date(2026, 12, 26)
    ls = []
    for m in (9, 10, 11):
        ls += [L(date(2026, m, 5), "SALARIO EMPRESA X", 2500, "entrada", "Salário"),
               L(date(2026, m, 10), "ALUGUEL", 900, cat="Moradia"),
               L(date(2026, m, 15), "FATURA PAGA", 1000 + m, cat="Cartão de crédito"),
               L(date(2026, m, 20), {9: "LOJA AZUL", 10: "PADARIA SOL", 11: "FARMACIA LUA"}[m], 70)]
    boleto = {"data": date(2027, 2, 8), "descricao": "Carro", "valor": 500.0, "tipo": "saida", "categoria": "Carro",
              "conta_pagar": True, "id": "pagar:1:2027-02"}
    r = calendario.mes_futuro(ls, 2027, 2, hoje, previstos=[boleto])
    assert [x["valor"] for x in r["entradas"]] == [2500.0]
    assert r["total_entradas"] == 2500
    nomes = {x["origem"]: x["valor"] for x in r["contas"]}
    assert nomes["boleto"] == 500 and len(r["contas"]) == 3
    assert r["total_contas"] == 500 + 900 + 1010
    assert r["sobra"] == 2500 - r["total_contas"]
    # com a fatura do mês já importada, ela vale no lugar do pagamento de costume
    r = calendario.mes_futuro(ls, 2027, 2, hoje, previstos=[boleto],
                              faturas=[{"nome": "Fatura Itaú", "vencimento": date(2027, 2, 1), "valor": 333.0}])
    assert r["total_contas"] == 500 + 900 + 333
    assert [x["origem"] for x in r["contas"]][0] == "fatura"
    assert calendario.mes_futuro([], 2027, 2, hoje) is None
    so_boleto = calendario.mes_futuro([], 2027, 2, hoje, previstos=[boleto])
    assert so_boleto["total_contas"] == 500 and so_boleto["entradas"] == []


def test_mes_futuro_o_que_ja_esta_lancado_nao_conta_em_dobro():
    ls = [L(date(2026, m, 10), "ALUGUEL", 900, cat="Moradia") for m in (9, 10, 11)]
    ls.append(L(date(2027, 1, 9), "ALUGUEL", 950, cat="Moradia"))
    r = calendario.mes_futuro(ls, 2027, 1, date(2026, 12, 26))
    assert [(x["origem"], x["valor"]) for x in r["contas"]] == [("lançado", 950.0)]


def test_pagamento_de_fatura_sem_nome_de_banco_entra_na_previsao():
    ls = [L(date(2026, mes, 10), "PAGAMENTO DE FATURA", 500, cat="Cartão de crédito") for mes in (3, 4, 5)]
    r = calendario.projecao(ls, 2026, 7, date(2026, 6, 1))
    assert [(x["valor"], x["dia"]) for x in r["recorrentes"]] == [(500, 10)]


def test_empate_de_categoria_na_previsao_nao_e_sorteado():
    """Com duas categorias empatadas, vale sempre a primeira (antes dependia da ordem interna do Python)."""
    cats = ["Lazer", "Compras", "Pet", "Saúde"]
    for n in range(len(cats)):
        ordem = cats[n:] + cats[:n]
        ls = [L(date(2026, mes, 10), "ACADEMIA CENTRAL", 100, cat=cat) for mes, cat in zip((2, 3, 4, 5), ordem)]
        r = calendario.projecao(ls, 2026, 7, date(2026, 6, 1))
        assert [x["categoria"] for x in r["recorrentes"]] == [ordem[0]]
