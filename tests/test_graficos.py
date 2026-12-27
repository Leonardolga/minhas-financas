import sys
from datetime import date
from pathlib import Path

import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import graficos as G  # noqa: E402
import insights as I  # noqa: E402


def _l(d, desc, valor, cat, tipo="saida", pessoa=None, conta_id=None):
    return {"data": d, "descricao": desc, "valor": valor, "tipo": tipo, "categoria": cat, "pessoa": pessoa,
            "interna": 0, "conta_id": conta_id}


def test_ritmo_media_e_previsao():
    lancs = [_l(date(2026, m, d), "MERCADO", 100, "Mercado") for m in (4, 5, 6) for d in (5, 20)]
    g = I.gastos_detalhados(lancs, [], [])
    d, n = G.dados_ritmo(g, 2026, 6, {"dia": 10, "ate_agora": 100, "previsto": 200})
    assert n == 2
    media = d[d["serie"] == "Média dos meses anteriores"]
    assert media[media["dia"] == 30]["valor"].iloc[0] == 200
    assert d[d["serie"] == "Previsão"].empty  # previsão só no mês corrente


def test_mapa_compara_com_a_media_da_categoria():
    df = pd.DataFrame([{"ano": 2026, "mes": m, "tipo": "saida", "categoria": "Lazer", "valor": v}
                       for m, v in ((1, 100), (2, 100), (3, 400))])
    d, ordem = G.dados_mapa(df, [(2026, 1, "jan"), (2026, 2, "fev"), (2026, 3, "mar")])
    assert ordem == ["Lazer"]
    assert round(d[d["mes"] == "mar"]["dif"].iloc[0], 2) == 1.0  # 400 contra média 200 → +100%
    assert round(d[d["mes"] == "jan"]["dif"].iloc[0], 2) == -0.5


def test_saldo_das_contas_para_tras():
    conta = {"id": 1, "nome": "Caixa", "saldo": 1000.0, "saldo_data": "2026-03-31"}
    lancs = [_l(date(2026, 2, 10), "SALARIO", 500, "Salário", tipo="entrada", conta_id=1),
             _l(date(2026, 3, 10), "MERCADO", 200, "Mercado", conta_id=1)]
    d = G.saldo_das_contas([conta], lancs, [(2026, 1), (2026, 2), (2026, 3)])
    assert list(d["saldo"]) == [1200.0, 1200.0, 1000.0][-len(d):]
    assert list(d["rotulo"]) == ["fev/26", "mar/26"]  # janeiro é antes do primeiro lançamento


def test_pix_recebido_positivo_enviado_negativo():
    df = pd.DataFrame([{"pessoa": "Ana", "tipo": "entrada", "valor": 50.0},
                       {"pessoa": "Ana", "tipo": "saida", "valor": 20.0},
                       {"pessoa": "Rui", "tipo": "saida", "valor": 10.0}])
    d = G.dados_pix(df)
    assert set(zip(d["pessoa"], d["valor"])) == {("Ana", 50.0), ("Ana", -20.0), ("Rui", -10.0)}


def test_meta_no_tempo():
    meta = {"alvo": 1000, "inicial": 100, "usar_poupanca": 1, "criada": "2026-01-01", "prazo": "2026-12-31"}
    lancs = [_l(date(2026, 1, 15), "POUPANCA", 50, "Poupança"), _l(date(2026, 2, 15), "POUPANCA", 50, "Poupança")]
    d = G.dados_meta(meta, lancs, date(2026, 2, 20))
    assert list(d[d["serie"] == "Juntado"]["valor"]) == [150, 200]
    assert list(d[d["serie"] == "Caminho até a meta"]["valor"]) == [100, 1000]


def test_calculadora_sobra_e_falta():
    itens = [{"tipo": "saldo", "nome": "Salário", "valor": 3000},
             {"tipo": "conta", "nome": "Aluguel", "valor": 1200}, {"tipo": "conta", "nome": "Luz", "valor": 300}]
    r = G.resumo_calculadora(itens)
    assert r["sobra"] == 1500
    d = G.dados_calculadora(itens)
    assert list(d["fatia"]) == ["Aluguel", "Luz", "Sobra"] and d["valor"].sum() == 3000
    assert list(d["pct_txt"]) == ["40%", "10%", "50%"]
    G.grafico_calculadora(d, "#fff", "#000").to_dict()
    itens.append({"tipo": "conta", "nome": "Cartão", "valor": 2000})
    d = G.dados_calculadora(itens)
    assert list(d["fatia"]) == ["Saldo cobre", "Falta"] and list(d["valor"]) == [3000, 500]
    assert G.dados_calculadora([]).empty


def test_destinos_da_sobra():
    itens = [{"tipo": "saldo", "nome": "Salário", "valor": 3000}, {"tipo": "conta", "nome": "Aluguel", "valor": 2000},
             {"tipo": "destino", "nome": "Presente", "valor": 200, "grupo": "Gasto extra"},
             {"tipo": "destino", "nome": "Reserva", "valor": 500, "grupo": "Reserva"}]
    r = G.resumo_calculadora(itens)
    assert (r["sobra"], r["destinos"], r["livre"]) == (1000, 700, 300)
    d = G.dados_destinos(itens)
    assert list(d["fatia"]) == ["Reserva", "Presente", "Ainda livre"] and d["valor"].sum() == 1000
    G.grafico_destinos(d, "#fff", "#000").to_dict()
    itens.append({"tipo": "destino", "nome": "Viagem", "valor": 600, "grupo": "Reserva"})
    d = G.dados_destinos(itens)
    assert G.resumo_calculadora(itens)["livre"] == -300
    assert d["fatia"].iloc[-1] == "Passou da sobra" and d["valor"].iloc[-1] == 300
    G.grafico_destinos(d, "#fff", "#000").to_dict()


def test_grafico_fixas_por_mes_monta():
    # pegou um nome repetido de constante (CORES_DESTINO) que quebrou a aba Evolução na 1.16
    d = pd.DataFrame([{"rotulo": "dez/26", "parte": p, "valor": v, "ordem": i}
                      for i, (p, v) in enumerate(zip(G.ORDEM_DESTINO, (1000, 800, 200)))])
    ent = pd.DataFrame([{"rotulo": "dez/26", "entradas": 2500}])
    G.grafico_fixas_por_mes(d, ent, "#fff", "#000").to_dict()


def test_todos_os_graficos_tem_nomes_de_constantes_unicos():
    import ast
    from pathlib import Path
    arvore = ast.parse((Path(G.__file__)).read_text(encoding="utf-8"))
    nomes = [t.id for n in arvore.body if isinstance(n, ast.Assign) for t in n.targets if isinstance(t, ast.Name)]
    repetidos = {n for n in nomes if nomes.count(n) > 1}
    assert not repetidos, repetidos


def test_icone_de_categoria_criada_pela_pessoa():
    import visual
    assert visual.icone("Cabeleireiro") == "💈"
    assert visual.icone("cabeleireiro") == "💈"
    assert visual.icone("Academia") == "🏋️"
    assert visual.icone("mercado") == visual.icone("Mercado")
    assert visual.icone("Coisa nova qualquer") == "🏷️"


def test_meta_batida_nao_desenha_caminho_descendo():
    from datetime import date
    import graficos as g
    meta = {"alvo": 100, "inicial": 500, "usar_poupanca": 0, "criada": "2026-01-01", "prazo": "2026-12-31"}
    assert set(g.dados_meta(meta, [], date(2026, 6, 1))["serie"]) == {"Juntado"}
