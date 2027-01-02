"""Falhas apontadas na revisão de janeiro de 2027 (dados inventados)."""
from datetime import date

import pytest

import calendario
import contas_pagar as cp
import insights
from db import Banco


@pytest.fixture
def b(tmp_path):
    return Banco(tmp_path / "financas.db")


@pytest.mark.parametrize("forma", ["dinheiro", "banco"])
def test_conta_ja_paga_no_mes_nao_paga_de_novo(b, forma):
    i = cp.salvar(b, "Curso", 215, date(2027, 1, 5))
    cp.pagar(b, i, "2027-01", date(2027, 1, 4), 215, "dinheiro")
    with pytest.raises(ValueError, match="já está marcada como paga"):
        cp.pagar(b, i, "2027-01", date(2027, 1, 4), 215, forma)
    assert len(b.listar_lancamentos()) == 1
    cp.desmarcar(b, i, "2027-01")
    assert b.listar_lancamentos() == []


def test_se_o_gasto_nao_entra_a_conta_nao_fica_paga(b, monkeypatch):
    i = cp.salvar(b, "Curso", 215, date(2027, 1, 5))

    def falha(*a, **k):
        raise RuntimeError("disco cheio")

    monkeypatch.setattr(b, "criar_lancamento", falha)
    with pytest.raises(RuntimeError):
        cp.pagar(b, i, "2027-01", date(2027, 1, 4), 215, "dinheiro")
    assert cp.do_mes(b, 2027, 1, date(2027, 1, 4))[0]["situacao"] != "paga"


def _fatura(parcela):
    f = [{"id": 1, "banco": "Banco Teste", "cartao": "0000", "vencimento": "2027-01-10"}]
    i = [{"fatura_id": 1, "parcela": parcela, "valor": 100.0, "descricao": "LOJA", "categoria": "Compras",
          "vencimento": "2027-01-10"}]
    return f, i


@pytest.mark.parametrize("texto", ["03/10", "3 de 10", "03-10", "Parcela 3/10", " 3 / 10 "])
def test_parcela_em_qualquer_formato(texto):
    assert calendario.parcelas_do_mes(*_fatura(texto), 2027, 2) == (0.0, 100.0)
    compras, por_mes = insights.parcelas_futuras(*_fatura(texto))
    assert compras[0]["faltam"] == 7 and len(por_mes) == 7


@pytest.mark.parametrize("texto", ["única", "10", "12/10", "0/10", "3/10/2027", None])
def test_parcela_que_nao_se_entende_fica_de_fora(texto):
    assert calendario.parcelas_do_mes(*_fatura(texto), 2027, 2) is None
    assert insights.parcelas_futuras(*_fatura(texto)) == ([], {})


def test_cinco_senhas_erradas_bloqueiam_por_um_tempo(tmp_path):
    import perfis
    raiz = tmp_path / "perfis"
    (raiz / "Bia").mkdir(parents=True)
    for _ in range(4):
        perfis.anotar_tentativa("Bia", False, raiz, agora=1000)
    assert perfis.espera_senha("Bia", raiz, agora=1000) == 0
    perfis.anotar_tentativa("Bia", False, raiz, agora=1000)
    assert perfis.espera_senha("Bia", raiz, agora=1000) == 30
    assert perfis.espera_senha("Bia", raiz, agora=1031) == 0  # o bloqueio passa sozinho
    perfis.anotar_tentativa("Bia", False, raiz, agora=1031)
    assert perfis.espera_senha("Bia", raiz, agora=1031) == 60
    perfis.anotar_tentativa("Bia", True, raiz, agora=1100)
    perfis.anotar_tentativa("Bia", False, raiz, agora=1100)
    assert perfis.espera_senha("Bia", raiz, agora=1100) == 0  # acertar zera a contagem


def test_senha_nova_tem_6_caracteres_e_a_antiga_curta_continua_entrando(tmp_path):
    import json

    import perfis
    raiz = tmp_path / "perfis"
    (raiz / "Bia").mkdir(parents=True)
    with pytest.raises(ValueError, match="6"):
        perfis.definir_senha("Bia", "12345", raiz)
    sal = b"0" * 16
    perfis._arquivo_senha("Bia", raiz).write_text(json.dumps(
        {"sal": sal.hex(), "iteracoes": perfis.ITERACOES, "resumo": perfis._resumo("1234", sal)}))
    assert perfis.conferir_senha("Bia", "1234", raiz)


def _cat(b, nome, tipo="saida"):
    return next(c["id"] for c in b.listar_categorias(tipo) if c["nome"] == nome)


def test_ensinar_a_entrada_nao_apaga_a_regra_da_compra(b):
    compra, estorno = _cat(b, "Lazer"), _cat(b, "Outras receitas", "entrada")
    b.aprender_regra("LOJA TESTE", compra)
    b.aprender_regra("LOJA TESTE", estorno)
    assert b.sugerir_categoria("LOJA TESTE", "saida") == compra
    assert b.sugerir_categoria("LOJA TESTE", "entrada") == estorno
    assert {r["padrao"] for r in b.listar_regras(automaticas=True)} == {"LOJA TESTE"}
    outra = _cat(b, "Pet")
    b.aprender_regra("LOJA TESTE", outra)
    assert b.sugerir_categoria("LOJA TESTE", "saida") == outra
    assert b.sugerir_categoria("LOJA TESTE", "entrada") == estorno


def _l(dia, desc, valor, tipo="saida", categoria="Compras"):
    return {"id": None, "data": dia, "descricao": desc, "valor": valor, "tipo": tipo, "categoria": categoria,
            "interna": 0}


def test_estorno_abate_a_compra_em_vez_de_virar_entrada():
    import analise
    lancs = [_l("2027-01-03", "LOJA TESTE", 200), _l("2027-01-05", "ESTORNO LOJA TESTE", 200, "entrada", "Outras receitas"),
             _l("2027-01-06", "MERCADO EXEMPLO", 90), _l("2027-01-09", "REEMBOLSO MERCADO EXEMPLO", 40, "entrada"),
             _l("2027-01-10", "ESTORNO SEM COMPRA", 15, "entrada"), _l("2027-01-11", "PIX RECEBIDO", 50, "entrada")]
    r = analise.com_faturas(lancs, [], [])
    assert [(l["descricao"], l["valor"]) for l in r] == [
        ("MERCADO EXEMPLO", 50), ("ESTORNO SEM COMPRA", 15), ("PIX RECEBIDO", 50)]
    assert lancs[2]["valor"] == 90  # o lançamento guardado não muda


def test_estorno_de_outro_mes_nao_mexe_no_mes_passado():
    import analise
    lancs = [_l("2026-12-28", "LOJA TESTE", 200), _l("2027-01-05", "ESTORNO LOJA TESTE", 200, "entrada")]
    assert len(analise.com_faturas(lancs, [], [])) == 2


def test_resgate_sem_aplicacao_sai_da_poupanca():
    ls = [_l(date(2027, 1, 2), "GUARDAR", 1000, categoria="Poupança"),
          _l(date(2027, 1, 9), "RESGATE", 900, "entrada", "Resgate")]
    assert calendario.guardado(ls, 2027, 1) == {"investido": 0, "poupanca": 100, "total": 100}
    meta = {"nome": "Viagem", "alvo": 2000, "inicial": 0, "usar_poupanca": 1, "parte": 100, "criada": "2027-01-01"}
    assert insights.progresso_meta(meta, ls, date(2027, 1, 10))["juntado"] == 100


def test_fechamento_conta_as_contas_cadastradas_e_diz_o_que_ainda_pode_sair(b):
    outros = _cat(b, "Outras despesas")
    for m in (10, 11, 12):
        b.criar_lancamento(date(2026, m, 10), "ALUGUEL TESTE", 1000, "saida", outros)
    cp.salvar(b, "Aluguel teste", 1000, date(2027, 1, 10))  # já prevista pelo extrato: não conta duas vezes
    cp.salvar(b, "Seguro do carro", 300, date(2027, 1, 20), vezes=1)
    sem = calendario.fechamento(b.listar_lancamentos(), 2027, 1, date(2027, 1, 2))
    r = calendario.fechamento(b.listar_lancamentos(), 2027, 1, date(2027, 1, 2),
                              contas=cp.do_fechamento(b, 2027, 1))
    assert r["previsto"] == sem["previsto"] + 300
    assert r["falta"] >= 1300


def test_valor_ou_data_estranhos_pedem_confirmacao():
    from datetime import date

    import db
    hoje = date(2027, 1, 2)
    assert db.valor_estranho(150.0, date(2027, 1, 5), hoje) is None
    assert db.valor_estranho(999_999.99, date(2029, 1, 1), hoje) is None
    assert "valor" in db.valor_estranho(1_000_000.0, hoje, hoje)
    assert "data" in db.valor_estranho(10.0, date(2199, 1, 1), hoje)
    assert "data" in db.valor_estranho(10.0, date(1900, 1, 1), hoje)


def test_avisa_quando_o_previsto_fica_negativo():
    from datetime import date

    import calendario
    dia = lambda n, saldo, projetado: {"dia": date(2027, 1, n), "saldo": saldo, "projetado": projetado}
    cal = {"modo": "conta", "dias": [dia(1, -5, False), dia(2, 100, False), dia(10, -20, True), dia(15, -80, True),
                                     dia(20, 500, True)]}
    assert calendario.vai_faltar(cal) == (date(2027, 1, 10), date(2027, 1, 15), -80)
    assert calendario.vai_faltar({**cal, "modo": "sobra"}) is None  # sem o saldo do banco não dá para afirmar
    assert calendario.vai_faltar({"modo": "conta", "dias": [dia(3, 10, True)]}) is None


def test_exporta_lancamentos_para_excel():
    import io
    from datetime import date

    import openpyxl

    import relatorio
    dados = relatorio.planilha([
        {"data": date(2027, 1, 5), "descricao": "=1+1", "categoria": "Mercado", "tipo": "saida", "valor": 12.5},
        {"data": "2027-01-06", "descricao": "Salário", "categoria": "Salário", "tipo": "entrada", "valor": 100}])
    linhas = [[c.value for c in l] for l in openpyxl.load_workbook(io.BytesIO(dados)).active.iter_rows()]
    assert linhas[0] == ["Data", "Descrição", "Categoria", "Tipo", "Valor"]
    assert linhas[1][1:] == ["=1+1", "Mercado", "Saída", -12.5]
    assert linhas[2][4] == 100


def test_so_o_proprio_computador_entra_sem_codigo():
    import celular
    assert celular.e_local(None, {"Host": "localhost:8501"})
    assert celular.e_local(None, {"Host": "127.0.0.1:8501"})
    assert celular.e_local(None, {})
    assert not celular.e_local("192.168.0.9", {"Host": "192.168.0.2:8501"})
    # o Tailscale repassa por 127.0.0.1, mas diz quem é
    assert not celular.e_local(None, {"Host": "pc.tail1234.ts.net", "X-Forwarded-For": "100.64.0.1"})
    assert not celular.e_local(None, {"Host": "pc.tail1234.ts.net"})
