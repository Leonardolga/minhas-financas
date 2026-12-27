"""Contas a pagar: parcelas, pago/não pago e confirmação pelo extrato (dados inventados)."""
from datetime import date

import pytest

import calendario
import contas_pagar as cp
import sincronia
from db import Banco

HOJE = date(2027, 1, 5)


@pytest.fixture
def b(tmp_path):
    return Banco(tmp_path / "financas.db")


def cat(b, nome, tipo="saida"):
    return next(c["id"] for c in b.listar_categorias(tipo) if c["nome"] == nome)


def do_extrato(b, data, desc, valor):
    """Lançamento como o que vem de um extrato importado."""
    lid = b.criar_lancamento(data, desc, valor, "saida", cat(b, "Outras despesas"), origem="Banco Teste")
    lid = lid or b.listar_lancamentos()[0]["id"]
    with b._conexao() as con:
        con.execute("UPDATE lancamentos SET chave_importacao = ? WHERE id = ?", (f"k{lid}", lid))


def nomes(lista):
    return [x["nome"] for x in lista]


def test_parcelas_param_na_ultima(b):
    cp.salvar(b, "Loja Exemplo", 350, date(2027, 1, 20), vezes=2, primeira=5)
    jan = cp.do_mes(b, 2027, 1, HOJE)
    assert jan[0]["parcela"] == "5 de 6" and jan[0]["situacao"] == "a_vencer"
    assert cp.do_mes(b, 2027, 2, HOJE)[0]["parcela"] == "6 de 6"
    assert cp.do_mes(b, 2027, 3, HOJE) == []
    assert cp.do_mes(b, 2026, 12, HOJE) == []


def test_todo_mes_uma_vez_e_dia_31(b):
    cp.salvar(b, "Internet", 120, date(2027, 1, 31))
    cp.salvar(b, "Matrícula", 90, date(2027, 1, 15), vezes=1)
    assert [(x["vencimento"], x["parcela"]) for x in cp.do_mes(b, 2027, 2, HOJE)
            if x["mes"] == "2027-02"] == [(date(2027, 2, 28), "todo mês")]
    assert "Matrícula" not in nomes(cp.do_mes(b, 2027, 2, HOJE))


def test_nao_aceita_sem_nome_valor_ou_parcelas(b):
    for args in (("", 10, None), ("X", 0, None), ("X", 10, 0)):
        with pytest.raises(ValueError):
            cp.salvar(b, args[0], args[1], date(2027, 1, 1), vezes=args[2])


def test_situacao_e_atrasada_de_mes_anterior_continua_aparecendo(b):
    cp.salvar(b, "Água", 95, date(2026, 12, 2))
    agora = cp.do_mes(b, 2027, 1, HOJE)
    assert [(x["mes"], x["situacao"], x["dias"]) for x in agora] == \
        [("2026-12", "atrasada", 34), ("2027-01", "atrasada", 3)]
    assert cp.do_mes(b, 2027, 1, date(2027, 1, 1))[-1]["situacao"] == "vence"
    assert [x["mes"] for x in cp.avisos(b, HOJE)] == ["2026-12", "2027-01"]


def test_pagar_em_dinheiro_lanca_o_gasto_e_desmarcar_tira(b):
    i = cp.salvar(b, "Curso", 215, date(2027, 1, 5), categoria="Educação")
    cp.pagar(b, i, "2027-01", date(2027, 1, 4), 215, "dinheiro")
    l = b.listar_lancamentos()
    assert [(x["descricao"], x["valor"], x["tipo"]) for x in l] == [("Curso", 215, "saida")]
    assert cp.do_mes(b, 2027, 1, HOJE)[0]["situacao"] == "paga"
    cp.desmarcar(b, i, "2027-01")
    assert b.listar_lancamentos() == [] and cp.do_mes(b, 2027, 1, HOJE)[0]["situacao"] == "vence"


def test_pagar_pelo_banco_so_marca(b):
    i = cp.salvar(b, "Internet", 120, date(2027, 1, 8))
    cp.pagar(b, i, "2027-01", date(2027, 1, 5), 120, "banco")
    assert b.listar_lancamentos() == []


def test_extrato_sugere_e_confirmar_marca_como_paga(b):
    cp.salvar(b, "Água", 95, date(2027, 1, 2))
    do_extrato(b, date(2027, 1, 3), "PAGAMENTO BOLETO SANEAMENTO", 96.90)
    do_extrato(b, date(2027, 1, 3), "PADARIA", 12)
    s = cp.sugestoes(b, HOJE)
    assert [(x["conta"]["nome"], x["tipo"], x["lanc"]["valor"]) for x in s] == [("Água", "essa", 96.90)]
    cp.confirmar(b, s[0])
    assert cp.do_mes(b, 2027, 1, HOJE)[0]["situacao"] == "paga"
    assert cp.sugestoes(b, HOJE) == [] and len(b.listar_lancamentos()) == 2


def test_recusar_nao_pergunta_de_novo(b):
    cp.salvar(b, "Água", 95, date(2027, 1, 2))
    do_extrato(b, date(2027, 1, 3), "OUTRA COISA", 95)
    cp.recusar(b, cp.sugestoes(b, HOJE)[0])
    assert cp.sugestoes(b, HOJE) == []
    assert cp.do_mes(b, 2027, 1, HOJE)[0]["situacao"] == "atrasada"


def test_dinheiro_que_tambem_veio_no_extrato_nao_fica_duplicado(b):
    i = cp.salvar(b, "Curso", 215, date(2027, 1, 5))
    cp.pagar(b, i, "2027-01", date(2027, 1, 4), 215, "dinheiro")
    do_extrato(b, date(2027, 1, 4), "PIX ESCOLA EXEMPLO", 215)
    s = cp.sugestoes(b, HOJE)
    assert [x["tipo"] for x in s] == ["mesmo"]
    cp.confirmar(b, s[0])
    assert [x["descricao"] for x in b.listar_lancamentos()] == ["PIX ESCOLA EXEMPLO"]
    assert cp.do_mes(b, 2027, 1, HOJE)[0]["situacao"] == "paga"


def test_um_pagamento_do_extrato_serve_para_uma_conta_so(b):
    cp.salvar(b, "Aula A", 100, date(2027, 1, 3))
    cp.salvar(b, "Aula B", 100, date(2027, 1, 4))
    do_extrato(b, date(2027, 1, 3), "PIX", 100)
    assert len(cp.sugestoes(b, HOJE)) == 1


def test_excluir_apaga_os_pagamentos_mas_nao_os_gastos(b):
    i = cp.salvar(b, "Curso", 215, date(2027, 1, 5))
    cp.pagar(b, i, "2027-01", date(2027, 1, 4), 215, "dinheiro")
    cp.excluir(b, i)
    assert cp.listar(b) == [] and len(b.listar_lancamentos()) == 1
    with b._conexao() as con:
        assert not con.execute("SELECT 1 FROM config WHERE chave GLOB 'pag*'").fetchall()


def L(d, desc, valor, tipo="saida", c="Contas e serviços"):
    return {"data": d, "descricao": desc, "valor": valor, "tipo": tipo, "categoria": c, "conta_id": 1,
            "pessoa": "", "interna": 0}


def test_projecao_nao_conta_duas_vezes_e_para_na_ultima_parcela(b):
    ls = [L(date(2026, m, 12), "CIA LUZ TESTE", 180) for m in (10, 11, 12)]
    cp.salvar(b, "Luz", 182, date(2027, 1, 12), vezes=1, categoria="Contas e serviços")
    cp.salvar(b, "Carro", 1250, date(2027, 1, 10), vezes=2)
    p = calendario.projecao(ls, 2027, 1, date(2027, 1, 1), previstos=cp.previstos(b, 2027, 1, HOJE))
    assert sorted(i["nome"] for d in p["dias"] for i in d["itens"]) == ["Carro", "Luz"]
    p = calendario.projecao(ls, 2027, 3, date(2027, 1, 1), previstos=cp.previstos(b, 2027, 3, HOJE))
    assert [i["valor"] for d in p["dias"] for i in d["itens"]] == [180]  # só a luz de sempre: o carro acabou


def test_falta_pagar_inclui_contas_nao_pagas_uma_vez(b):
    ls = [L(date(2026, m, 12), "CIA LUZ TESTE", 180) for m in (10, 11, 12)]
    ls.append(L(date(2027, 1, 2), "MERCADO", 50, c="Mercado"))
    cp.salvar(b, "Luz", 180, date(2027, 1, 12), categoria="Contas e serviços")
    i = cp.salvar(b, "Curso", 215, date(2027, 1, 4))
    agua = cp.salvar(b, "Água", 95, date(2027, 1, 2))
    cp.pagar(b, agua, "2027-01", date(2027, 1, 2), 95, "banco")
    f = calendario.falta_pagar(ls, 2027, 1, HOJE, previstos=cp.previstos(b, 2027, 1, HOJE))
    # a Água foi marcada como paga no banco e o extrato ainda não trouxe: continua somando, com o aviso
    assert sorted(x["nome"] for x in f["itens"]) == ["Curso", "Luz", "Água (paga, falta no extrato)"]
    assert f["total"] == 490


def test_calendario_mostra_so_o_que_falta_e_atrasada_no_dia_seguinte(b):
    cp.salvar(b, "Água", 95, date(2027, 1, 2))
    r = calendario.dias_do_mes([], 2027, 1, hoje=HOJE, previstos=cp.previstos(b, 2027, 1, HOJE))
    itens = [(d["dia"].day, i["nome"]) for d in r["dias"] for i in d["itens"]]
    assert itens == [(6, "Água")]
    reais, previstos, outros = calendario.separar_itens(r["dias"][5]["itens"])
    assert not previstos and not reais and len(outros) == 1  # não se edita pelo calendário


def test_sincroniza_entre_dois_aparelhos_e_versao_antiga_nao_apaga(b, tmp_path):
    outro = Banco(tmp_path / "outro" / "financas.db")
    i = cp.salvar(b, "Internet", 120, date(2027, 1, 8))
    cp.pagar(b, i, "2027-01", date(2027, 1, 5), 120, "banco")
    with b._conexao() as con:
        arquivo, _ = sincronia.sincronizar(con, None, "senha-teste")
    with outro._conexao() as con:
        arquivo, _ = sincronia.sincronizar(con, arquivo, "senha-teste")
    assert cp.do_mes(outro, 2027, 1, HOJE)[0]["situacao"] == "paga"
    # um aparelho com versão antiga regrava o arquivo sem saber de contas a pagar
    import levar_celular
    doc = levar_celular.decifrar(arquivo, "senha-teste")
    doc.pop("contas_a_pagar")
    doc["dados"]["config"] = {k: v for k, v in doc["dados"]["config"].items() if "pag" not in v["chave"]}
    with b._conexao() as con:
        sincronia.sincronizar(con, levar_celular.cifrar(doc, "senha-teste"), "senha-teste")
    assert nomes(cp.listar(b)) == ["Internet"]


def test_renomear_a_categoria_leva_junto_as_contas_a_pagar_e_o_que_foi_anotado(tmp_path):
    b = Banco(tmp_path / "f.db")
    b.criar_categoria("Minha Cat", "saida")
    cid = next(c["id"] for c in b.listar_categorias() if c["nome"] == "Minha Cat")
    conta = cp.salvar(b, "Internet", 100, date(2026, 6, 10), categoria="Minha Cat")
    b.salvar_previsto(date(2026, 7, 5), "Conserto", 50, "saida", "Minha Cat")
    b.renomear_categoria(cid, "Casa Nova")
    cp.pagar(b, conta, "2026-06", date(2026, 6, 10), 100, "dinheiro")
    assert [l["categoria"] for l in b.listar_lancamentos()] == ["Casa Nova"]
    assert [p["categoria"] for p in b.listar_previstos()] == ["Casa Nova"]
