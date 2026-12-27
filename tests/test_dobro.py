"""Avisar antes de contar em dobro (dados inventados)."""
import sys
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import calendario  # noqa: E402
import faturas  # noqa: E402
from db import Banco  # noqa: E402


def novo(tmp_path):
    return Banco(str(tmp_path / "f.db"))


def cat(b, nome):
    return {c["nome"]: c["id"] for c in b.listar_categorias("saida")}[nome]


def itens(*linhas):
    return [faturas.ItemFatura(date(*d), n, v, p) for d, n, v, p in linhas]


COMPRAS = (((2026, 11, 5), "MERCADO MODELO", 100.0, ""), ((2026, 11, 20), "LOJA MODELO", 50.0, ""))


def fatura(venc, final, lista, banco="Nubank"):
    total = sum(i.valor for i in lista)
    return faturas.Fatura(banco, final, venc, venc, total, total, lista)


def test_mesma_fatura_em_outro_formato_e_percebida_e_pode_substituir(tmp_path):
    b = novo(tmp_path)
    fid, _ = b.salvar_fatura(fatura(date(2026, 12, 1), "1111", itens(*COMPRAS)), categorias=[cat(b, "Mercado")] * 2)
    csv = fatura(date(2026, 11, 27), "", itens(*COMPRAS))
    assert [f["id"] for f in b.faturas_parecidas(csv)] == [fid]
    b.salvar_fatura(csv, substituir=[fid])
    salvas = b.listar_faturas()
    assert [f["vencimento"] for f in salvas] == ["2026-11-27"]
    assert {i["categoria"] for i in b.itens_fatura([salvas[0]["id"]])} == {"Mercado"}  # categorias ficam


def test_fatura_do_mes_seguinte_nao_e_tida_como_repetida(tmp_path):
    b = novo(tmp_path)
    b.salvar_fatura(fatura(date(2026, 12, 1), "1111", itens(
        ((2026, 10, 5), "GELADEIRA", 200.0, "02/10"), ((2026, 11, 5), "STREAMING", 30.0, ""))))
    seguinte = fatura(date(2027, 1, 1), "1111", itens(
        ((2026, 10, 5), "GELADEIRA", 200.0, "03/10"), ((2026, 12, 5), "STREAMING", 30.0, "")))
    assert b.faturas_parecidas(seguinte) == []


def test_fatura_de_mesmo_banco_cartao_e_vencimento_ja_substitui_sem_perguntar(tmp_path):
    b = novo(tmp_path)
    b.salvar_fatura(fatura(date(2026, 12, 1), "1111", itens(*COMPRAS)))
    assert b.faturas_parecidas(fatura(date(2026, 12, 1), "1111", itens(*COMPRAS))) == []


def test_faturas_ja_guardadas_quase_iguais_aparecem_para_conferir(tmp_path):
    b = novo(tmp_path)
    a, _ = b.salvar_fatura(fatura(date(2026, 12, 1), "1111", itens(*COMPRAS)))
    c, _ = b.salvar_fatura(fatura(date(2026, 11, 27), "", itens(*COMPRAS)))
    assert [sorted(f["id"] for f in par) for par in b.faturas_repetidas()] == [sorted([a, c])]


def test_compra_anotada_a_mao_e_achada_na_fatura(tmp_path):
    b = novo(tmp_path)
    mao = b.criar_lancamento(date(2026, 11, 6), "Feira", 100.0, "saida", cat(b, "Mercado"))
    achados = b.anotados_na_fatura(itens(*COMPRAS))
    assert list(achados) == [0] and achados[0]["id"] == mao and achados[0]["categoria"] == "Mercado"


def test_lancamento_a_mao_percebe_o_que_ja_veio_do_extrato_ou_da_fatura(tmp_path):
    b = novo(tmp_path)
    b.importar([{"data_": date(2026, 12, 10), "descricao": "PIX ENVIADO PADARIA", "valor": 30.0, "tipo": "saida",
                 "categoria_id": cat(b, "Alimentação"), "chave": "k1"}], "Itaú")
    b.salvar_fatura(fatura(date(2026, 12, 1), "1111", itens(*COMPRAS)))
    assert [x["onde"] for x in b.ja_lancado(date(2026, 12, 12), 30.0, "saida")] == ["extrato"]
    assert [x["onde"] for x in b.ja_lancado(date(2026, 11, 5), 100.0, "saida")] == ["fatura"]
    assert b.ja_lancado(date(2026, 12, 20), 30.0, "saida") == []
    assert b.ja_lancado(date(2026, 12, 10), 30.0, "entrada") == []


def aluguel(b):
    b.importar([{"data_": date(2026, m, 5), "descricao": "PIX TRANSF JOAO MODELO", "valor": 800.0, "tipo": "saida",
                 "categoria_id": cat(b, "Outras despesas"), "chave": f"a{m}"} for m in (9, 10, 11, 12)], "Itaú")


def futuro(b, hoje=date(2026, 12, 27)):
    return calendario.mes_futuro(b.listar_lancamentos(), 2027, 1, hoje, b.categorias_fixas(), b.listar_previstos())


def test_mes_futuro_conta_uma_vez_o_anotado_com_outro_nome(tmp_path):
    b = novo(tmp_path)
    aluguel(b)
    b.salvar_previsto(date(2027, 1, 6), "Aluguel casa", 800.0, "saida")
    r = futuro(b)
    assert [(x["nome"], x["valor"]) for x in r["contas"]] == [("Aluguel casa", 800.0)]
    assert [(j["nome"], j["com"]) for j in r["juntadas"]] == [("Aluguel casa", "PIX para Joao Modelo")]
    b.separar_previsto(r["juntadas"][0]["id"])
    assert sorted(x["valor"] for x in futuro(b)["contas"]) == [800.0, 800.0]


def test_falta_pagar_conta_uma_vez_o_anotado_com_outro_nome(tmp_path):
    b = novo(tmp_path)
    b.importar([{"data_": date(2026, m, 20), "descricao": "PIX TRANSF JOAO MODELO", "valor": 800.0, "tipo": "saida",
                 "categoria_id": cat(b, "Outras despesas"), "chave": f"a{m}"} for m in (8, 9, 10, 11)], "Itaú")
    b.salvar_previsto(date(2026, 12, 21), "Aluguel casa", 800.0, "saida")
    r = calendario.falta_pagar(b.listar_lancamentos(), 2026, 12, date(2026, 12, 2), b.categorias_fixas(),
                               b.listar_previstos())
    assert [(i["nome"], i["valor"]) for i in r["itens"]] == [("Aluguel casa", 800.0)]
    assert [j["nome"] for j in r["juntadas"]] == ["Aluguel casa"]
