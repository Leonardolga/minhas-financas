"""Erros graves achados na auditoria de 01/2027 (só dados inventados)."""
import os
import zipfile
from datetime import date, timedelta
from pathlib import Path

import pytest

import backup
import calendario
import cofre
import faturas
import simulador
import sincronia
from db import Banco
from insights import somar_meses

HOJE = date(2027, 1, 10)


def _cat(b, nome, tipo="saida"):
    return b.achar_categoria(nome, tipo)


# ---------- lançamentos que sumiam ao reabrir ----------
def _importado(b, dia, criado, desc="COMPRA INVENTADA"):
    lid = b.criar_lancamento(dia, desc, 80, "saida", _cat(b, "Lazer"), origem="Itaú")
    with b._conexao() as con:
        con.execute("UPDATE lancamentos SET chave_importacao = ?, criado_em = ? WHERE descricao = ?",
                    (f"k-{desc}", f"{criado} 15:00:00", desc))
    return lid


def _nomes(b):
    return [l["descricao"] for l in b.listar_lancamentos()]


def test_reabrir_nao_apaga_importado_com_data_depois_de_criado(tmp_path):
    arq = tmp_path / "f.db"
    hoje = date.today()
    _importado(Banco(arq), hoje, hoje - timedelta(days=3))
    assert _nomes(Banco(arq)) == ["COMPRA INVENTADA"]


def test_mudar_a_data_para_frente_sobrevive_a_reabrir(tmp_path):
    arq = tmp_path / "f.db"
    b = Banco(arq)
    hoje = date.today()
    _importado(b, hoje, hoje)
    l = b.listar_lancamentos()[0]
    b.atualizar_lancamento(l["id"], hoje + timedelta(days=2), l["descricao"], l["valor"], l["tipo"], l["categoria_id"])
    assert _nomes(Banco(arq)) == ["COMPRA INVENTADA"]


def test_reabrir_e_sincronizar_nao_apaga_no_outro_aparelho(tmp_path):
    def sinc(b, arq):
        with b._conexao() as con:
            return sincronia.sincronizar(con, arq, "senha-teste")[0]

    pc, cel = Banco(tmp_path / "pc.db"), Banco(tmp_path / "cel.db")
    _importado(pc, date.today(), date.today() - timedelta(days=3))
    arq = sinc(cel, sinc(pc, None))
    pc = Banco(tmp_path / "pc.db")
    sinc(cel, sinc(pc, arq))
    assert _nomes(pc) == _nomes(cel) == ["COMPRA INVENTADA"]


def test_banco_da_primeira_versao_ainda_perde_os_agendados(tmp_path):
    arq = tmp_path / "f.db"
    b = Banco(arq)
    _importado(b, date.today() + timedelta(days=9), date.today(), "AGENDADO INVENTADO")
    with b._conexao() as con:
        con.execute("PRAGMA user_version = 1")
    assert _nomes(Banco(arq)) == []


# ---------- senha: Excel e cópias ----------
def _perfil(tmp_path):
    pasta = tmp_path / "perfis" / "Bia"
    banco = pasta / "dados" / "financas.db"
    b = Banco(banco)
    b.criar_lancamento(date(2026, 1, 5), "MERCADO SECRETO", 50, "saida", _cat(b, "Mercado"))
    mes = pasta / "extratos" / "2026" / "01 - Janeiro"
    mes.mkdir(parents=True)
    for nome in ("a.pdf", "a.ofx", "a.csv", "a.xlsx"):
        (mes / nome).write_bytes(f"MERCADO SECRETO {nome}".encode())
    (banco.parent / "antes-de-sincronizar-financas.db").write_bytes(banco.read_bytes())
    return pasta, banco


def _legiveis(pasta):
    return [a.name for a in Path(pasta).rglob("*") if a.is_file() and b"MERCADO SECRETO" in a.read_bytes()]


def test_criar_senha_nao_deixa_nada_legivel_e_remover_devolve_tudo(tmp_path):
    pasta, banco = _perfil(tmp_path)
    antes = {a.relative_to(pasta): a.read_bytes() for a in pasta.rglob("*") if a.is_file()}
    chave, _ = cofre.criar_cofre(pasta, "1234")
    cofre.cifrar_perfil(pasta, banco, chave)
    assert _legiveis(pasta) == []
    assert sincronia.pode_desfazer(Banco(banco, chave))  # a cópia de antes de sincronizar continua valendo
    cofre.decifrar_perfil(pasta, banco, chave)
    assert {a.relative_to(pasta): a.read_bytes() for a in pasta.rglob("*") if a.is_file()} == antes


def test_remover_senha_abre_excel_importado_com_a_senha_ligada(tmp_path):
    pasta, banco = _perfil(tmp_path)
    chave, _ = cofre.criar_cofre(pasta, "1234")
    cofre.cifrar_perfil(pasta, banco, chave)
    cofre.gravar(pasta / "extratos" / "novo.xlsx", b"planilha", chave)
    cofre.decifrar_perfil(pasta, banco, chave)
    assert (pasta / "extratos" / "novo.xlsx").read_bytes() == b"planilha"
    assert not list(pasta.rglob("*.cripto"))


def test_arquivo_de_outra_chave_fica_como_esta_e_e_avisado(tmp_path):
    pasta, banco = _perfil(tmp_path)
    chave, _ = cofre.criar_cofre(pasta, "1234")
    cofre.cifrar_perfil(pasta, banco, chave)
    ruim = pasta / "extratos" / "ruim.pdf.cripto"
    ruim.write_bytes(cofre.cifrar(b"x", os.urandom(32)))
    antes = ruim.read_bytes()
    assert cofre.decifrar_perfil(pasta, banco, chave) == [ruim]
    assert ruim.read_bytes() == antes and len(_legiveis(pasta)) == 6


def test_perfil_que_ja_tinha_senha_tranca_o_que_sobrou(tmp_path):
    pasta, banco = _perfil(tmp_path)
    chave, _ = cofre.criar_cofre(pasta, "1234")
    cofre.cifrar_perfil(pasta, banco, chave)
    (pasta / "extratos" / "velho.xlsx").write_bytes(b"MERCADO SECRETO")
    (banco.parent / "antes-da-correcao-financas.db").write_bytes(b"MERCADO SECRETO")
    assert cofre.trancar_sobras(pasta, banco, chave) == 2
    assert _legiveis(pasta) == [] and cofre.trancar_sobras(pasta, banco, chave) == 0
    assert cofre.ler(pasta / "extratos" / "velho.xlsx.cripto", chave) == b"MERCADO SECRETO"


def test_sobra_com_mesmo_nome_de_um_trancado_nao_perde_nenhum(tmp_path):
    pasta, banco = _perfil(tmp_path)
    chave, _ = cofre.criar_cofre(pasta, "1234")
    cofre.cifrar_perfil(pasta, banco, chave)
    mes = pasta / "extratos" / "2026" / "01 - Janeiro"
    (mes / "a.xlsx").write_bytes(b"outra planilha")
    cofre.trancar_sobras(pasta, banco, chave)
    assert {cofre.ler(a, chave) for a in mes.glob("*.xlsx.cripto")} == {b"MERCADO SECRETO a.xlsx", b"outra planilha"}


def test_backups_antigos_sao_trancados_sem_perder_nada(tmp_path):
    pasta, banco = _perfil(tmp_path)
    perfis = pasta.parent
    outro = Banco(perfis / "Ana" / "dados" / "financas.db")
    outro.criar_lancamento(date(2026, 2, 5), "LIVRO DA ANA", 30, "saida", _cat(outro, "Lazer"))
    zips = tmp_path / "backups"
    z = backup.fazer_backup(perfis, zips)
    guardada = tmp_path / "perfis-antes-da-restauracao-2026-12-01_100000"
    (guardada / "Bia" / "dados").mkdir(parents=True)
    (guardada / "Bia" / "dados" / "financas.db").write_bytes(banco.read_bytes())
    chave, _ = cofre.criar_cofre(pasta, "1234")
    cofre.cifrar_perfil(pasta, banco, chave)

    assert sorted(a.name for a in backup.copias_legiveis(perfis, zips, "Bia")) == sorted([z.name, guardada.name])
    assert backup.trancar_copias(perfis, zips, "Bia", chave) == 2
    assert backup.copias_legiveis(perfis, zips, "Bia") == [] and _legiveis(guardada) == []
    with zipfile.ZipFile(z) as arq:
        assert not any(b"MERCADO SECRETO" in arq.read(n) for n in arq.namelist())
    backup.restaurar(z, perfis)
    assert cofre.abrir_com_senha(pasta, "1234") == chave
    assert _nomes(Banco(banco, chave)) == ["MERCADO SECRETO"]
    assert cofre.ler(pasta / "extratos" / "2026" / "01 - Janeiro" / "a.xlsx.cripto", chave).startswith(b"MERCADO")
    assert _nomes(Banco(perfis / "Ana" / "dados" / "financas.db")) == ["LIVRO DA ANA"]


# ---------- previsão: fatura e pagamento esperado ----------
def _fatura(b, a, m, valor, banco="Banco Teste", cartao="0000", dia=15):
    x = somar_meses(a, m, -1)
    b.salvar_fatura(faturas.Fatura(banco, cartao, date(a, m, dia), date(a, m, 5), valor, valor,
                                   [faturas.ItemFatura(date(*x, 20), "LOJA INVENTADA", valor, "", False, "")]))


def _mes_a_mes(b, linhas, meses=6):
    for k in range(1, meses + 1):
        a, m = somar_meses(2027, 1, -k)
        for dia, desc, valor, tipo, cat in linhas:
            b.criar_lancamento(date(a, m, dia), desc, valor, tipo, _cat(b, cat, tipo), origem="Itaú")


def _contado(b, hoje=HOJE):
    lancs = b.listar_lancamentos()
    falta = calendario.falta_pagar(lancs, hoje.year, hoje.month, hoje, b.categorias_fixas())
    return calendario.cartao_ja_contado(falta["itens"], b.listar_faturas(), lancs, hoje.year, hoje.month)


CARTAO = "Cartão de crédito"


@pytest.fixture
def b(tmp_path):
    return Banco(tmp_path / "f.db")


def test_fatura_em_aberto_nao_soma_com_o_pagamento_esperado(b):
    _mes_a_mes(b, [(15, "PAGAMENTO FATURA CARTAO", 620, "saida", CARTAO)])
    assert _contado(b) == 0
    _fatura(b, 2027, 1, 620)
    assert _contado(b) == 620


def test_fatura_bem_diferente_do_costume_tambem_vale_no_lugar(b):
    _mes_a_mes(b, [(15, "PAGAMENTO FATURA CARTAO", 620, "saida", CARTAO)])
    _fatura(b, 2027, 1, 1900)
    assert _contado(b) == 620


def test_dois_cartoes_so_desconta_o_da_fatura_importada(b):
    _mes_a_mes(b, [(15, "PAG FATURA NUBANK", 300, "saida", CARTAO), (16, "PAG FATURA SANTANDER", 800, "saida", CARTAO)])
    _fatura(b, 2027, 1, 900, banco="Nubank")
    assert _contado(b) == 300


def test_dois_cartoes_sem_banco_no_nome_usa_o_que_pagou_as_faturas_anteriores(b):
    _mes_a_mes(b, [(15, "DEBITO AUT ALFA", 300, "saida", CARTAO), (16, "DEBITO AUT BETA", 800, "saida", CARTAO)])
    for k in range(1, 4):
        _fatura(b, *somar_meses(2027, 1, -k), 300)
    _fatura(b, 2027, 1, 820)
    assert _contado(b) == 300


def test_fatura_paga_neste_mes_nao_desconta_outro_cartao(b):
    _mes_a_mes(b, [(8, "PAG FATURA NUBANK", 300, "saida", CARTAO), (16, "PAG FATURA SANTANDER", 800, "saida", CARTAO)])
    _fatura(b, 2027, 1, 300, banco="Nubank", dia=10)
    b.criar_lancamento(date(2027, 1, 8), "PAG FATURA NUBANK", 300, "saida", _cat(b, CARTAO), origem="Itaú")
    assert _contado(b) == 0


def test_fatura_do_mes_que_vem_nao_desconta_neste(b):
    _mes_a_mes(b, [(15, "PAGAMENTO FATURA CARTAO", 620, "saida", CARTAO)])
    _fatura(b, 2027, 2, 620)
    assert _contado(b) == 0


# ---------- "Posso comprar?" ----------
def _com_saldo(b, saldo=1600.0):
    conta = b.criar_conta("Itaú", "Itaú")
    _mes_a_mes(b, [(25, "SALARIO EMPRESA TESTE", 3000, "entrada", "Salário"),
                   (5, "ALUGUEL CASA TESTE", 1500, "saida", "Moradia"),
                   (12, "MERCADO INVENTADO", 800, "saida", "Mercado")])
    with b._conexao() as con:
        con.execute("UPDATE lancamentos SET conta_id = ?", (conta,))
        con.execute("UPDATE contas SET saldo_centavos = CAST(ROUND(? * 100) AS INTEGER), saldo_data = '2027-01-10' WHERE id = ?", (saldo, conta))


def _simular(b, valor, parcelas, primeira, hoje=HOJE):
    return simulador.simular(simulador.base(b, hoje), valor, parcelas, primeira, (hoje.year, hoje.month))


def test_avisa_quando_fica_negativo_no_meio_do_mes(b):
    _com_saldo(b)  # janeiro fecha em 3.800; em 12/02 sobra 1.500 antes do salário
    r = _simular(b, 2000, 1, (2027, 2))
    assert r["primeiro_negativo"] == (2027, 2)
    assert r["pior"]["menor"] == -500.0 and r["pior"]["dia"] == date(2027, 2, 12)
    assert r["meses"][0]["com"] == 2500.0  # o fim do mês continua como antes
    assert _simular(b, 1400, 1, (2027, 2))["primeiro_negativo"] is None


def test_avisa_quando_o_negativo_e_no_mes_de_hoje(b):
    _com_saldo(b)  # em 12/01, antes do salário, sobram 800
    r = _simular(b, 1000, 1, (2027, 1))
    assert r["primeiro_negativo"] == (2027, 1) and r["pior"]["menor"] == -200.0
    assert r["meses"][0]["mes"] == (2027, 1)
    assert _simular(b, 1000, 1, (2027, 2))["meses"][0]["mes"] == (2027, 2)


def test_saldo_digitado_desloca_o_mes_inteiro(b):
    _com_saldo(b)
    base = simulador.base(b, HOJE)
    r = simulador.simular(base, 1000, 1, (2027, 1), (2027, 1), saldo=base["saldo"] + 500)
    assert r["primeiro_negativo"] is None and r["pior"]["menor"] == 300.0


def test_diz_se_ja_ficaria_negativo_sem_a_compra(b):
    _com_saldo(b, saldo=-900.0)
    r = _simular(b, 10, 1, (2027, 1))
    assert r["sem_negativo"] == (2027, 1)


def test_fatura_importada_do_mes_que_vem_entra_na_conta(b):
    _com_saldo(b)
    antes = simulador.base(b, HOJE)["liquidos"]
    _fatura(b, 2027, 2, 4000)
    depois = simulador.base(b, HOJE)["liquidos"]
    assert depois[0][1] == antes[0][1] - 4000 and depois[1:] == antes[1:]


def test_fatura_importada_vale_no_lugar_do_pagamento_de_costume(b):
    _com_saldo(b)
    _mes_a_mes(b, [(15, "PAGAMENTO FATURA CARTAO", 500, "saida", CARTAO)])
    antes = simulador.base(b, HOJE)["liquidos"]
    _fatura(b, 2027, 2, 900)
    depois = simulador.base(b, HOJE)["liquidos"]
    assert round(antes[0][1] - depois[0][1], 2) == 400 and depois[1:] == antes[1:]


def test_fatura_em_aberto_deste_mes_sai_do_saldo(b):
    _com_saldo(b)
    antes = simulador.base(b, HOJE)["saldo"]
    _fatura(b, 2027, 1, 500)
    assert simulador.base(b, HOJE)["saldo"] == antes - 500


def test_projecao_mostra_a_fatura_no_dia_do_vencimento(b):
    _com_saldo(b)
    fat = [{"nome": "Fatura Banco Teste", "vencimento": date(2027, 2, 15), "valor": 900.0}]
    p = calendario.projecao(b.listar_lancamentos(), 2027, 2, HOJE, b.categorias_fixas(), so_recentes=True, faturas=fat)
    assert [(i["nome"], i["valor"]) for i in p["dias"][14]["itens"]] == [("Fatura Banco Teste", 900.0)]
    assert p["previstos_saidas"] == 900.0
