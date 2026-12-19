import sys
from datetime import date
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import importador as I  # noqa: E402
from db import Banco  # noqa: E402

ITAU = """Extrato conta corrente
Período de visualização: 01/12/2026 até 18/12/2026 Emitido em: 18/12/2026 19:29:39
Lançamentos
Data Lançamentos Descrição Valor (R$) Saldo (R$)
18/12/2026 PIX ENVIADO FULANO DA -70,00
SILVA
18/12/2026 SALÁRIO EMPRESA X 1.948,13
17/12/2026 3.752,38
17/12/2026 COMPRA DÉBITO ELCSS GARAGE PARK 1712 -20,00
Data Lançamentos Descrição Valor (R$) Saldo (R$)
17/12/2026 COMPRA DÉBITO ELCSS GARAGE PARK 1712 -20,00
30/11/2026 3.058,94
Posição consolidada
saldo R$ 7.380,22
"""

OFX = """OFXHEADER:100
<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><BANKACCTFROM><BANKID>0260</BANKID></BANKACCTFROM>
<BANKTRANLIST><DTSTART>20261101<DTEND>20261130
<STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261105000000[-3:BRT]<TRNAMT>-45.90<MEMO>Ifood</STMTTRN>
<STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20261110<TRNAMT>1000.00<MEMO>Transferência recebida</STMTTRN>
</BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>"""


def test_itau_pdf_texto():
    e = I.ler_itau_pdf(ITAU)
    assert e.periodo_fim == date(2026, 12, 18)
    assert [(t.descricao, t.valor) for t in e.transacoes] == [
        ("PIX ENVIADO FULANO DA SILVA", -70.0),
        ("SALÁRIO EMPRESA X", 1948.13),
        ("COMPRA DÉBITO ELCSS GARAGE PARK 1712", -20.0),
        ("COMPRA DÉBITO ELCSS GARAGE PARK 1712", -20.0),
    ]
    ch = I.chave_importacao(e.transacoes)
    assert len(set(ch)) == 4  # duas compras iguais no mesmo dia continuam distintas


def test_ofx_nubank():
    e = I.ler_ofx(OFX)
    assert e.banco == "Nubank" and e.mes_referencia() == (2026, 11)
    assert [(t.data, t.valor) for t in e.transacoes] == [(date(2026, 11, 5), -45.9), (date(2026, 11, 10), 1000.0)]


def test_nubank_csv_conta_e_cartao():
    conta = "Data,Valor,Identificador,Descrição\n05/11/2026,-45.90,abc,Compra no débito - Mercado\n06/11/2026,100.00,def,Pix recebido\n"
    e = I.ler_nubank_csv(conta)
    assert [(t.data, t.valor) for t in e.transacoes] == [(date(2026, 11, 5), -45.9), (date(2026, 11, 6), 100.0)]
    cartao = "date,title,amount\n2026-11-03,Uber,23.50\n"
    assert I.ler_nubank_csv(cartao).transacoes[0].valor == -23.5


def test_arquivar(tmp_path):
    d1 = I.arquivar("x.pdf", b"a", "Itaú", 2026, 12, tmp_path)
    assert d1 == tmp_path / "2026" / "12 - Dezembro" / "Itaú - 2026-12.pdf"
    assert I.arquivar("y.pdf", b"a", "Itaú", 2026, 12, tmp_path) == d1  # mesmo conteúdo
    d2 = I.arquivar("y.pdf", b"b", "Itaú", 2026, 12, tmp_path)
    assert d2.name == "Itaú - 2026-12 (2).pdf"


def test_importar_sem_duplicar_e_aprender(tmp_path):
    b = Banco(tmp_path / "t.db")
    e = I.ler_itau_pdf(ITAU)
    sal = next(t for t in e.transacoes if t.valor > 0)
    assert b.sugerir_categoria(sal.descricao, "entrada") == next(
        c["id"] for c in b.listar_categorias() if c["nome"] == "Salário")
    lazer = next(c["id"] for c in b.listar_categorias() if c["nome"] == "Lazer")
    ch = I.chave_importacao(e.transacoes)
    itens = [{"data_": t.data, "descricao": t.descricao, "valor": abs(t.valor), "tipo": t.tipo,
              "categoria_id": b.sugerir_categoria(t.descricao, t.tipo) if t.valor > 0 else lazer,
              "chave": c} for t, c in zip(e.transacoes, ch)]
    assert b.importar(itens, "Itaú") == 4
    assert b.importar(itens, "Itaú") == 0
    assert b.chaves_existentes(ch) == set(ch)
    # aprendeu: mesma compra em outro mês vai para Lazer
    assert b.sugerir_categoria("PIX ENVIADO FULANO DA SILVA", "saida") == lazer
    assert b.sugerir_categoria("COMPRA DÉBITO ELCSS GARAGE PARK 0301", "saida") == lazer


def test_migracao_banco_antigo(tmp_path):
    import sqlite3
    p = tmp_path / "old.db"
    con = sqlite3.connect(p)
    con.executescript("""CREATE TABLE categorias (id INTEGER PRIMARY KEY, nome TEXT NOT NULL, tipo TEXT NOT NULL, UNIQUE(nome,tipo));
    INSERT INTO categorias (nome,tipo) VALUES ('Salário','entrada'),('Mercado','saida');
    CREATE TABLE lancamentos (id INTEGER PRIMARY KEY, data TEXT NOT NULL, descricao TEXT NOT NULL, valor REAL NOT NULL,
      tipo TEXT NOT NULL, categoria_id INTEGER NOT NULL, origem TEXT NOT NULL DEFAULT 'manual', criado_em TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP);
    INSERT INTO lancamentos (data,descricao,valor,tipo,categoria_id) VALUES ('2026-12-01','x',10,'saida',2);""")
    con.commit(); con.close()
    b = Banco(p)
    assert len(b.listar_lancamentos()) == 1
    assert any(c["nome"] == "Rendimentos" for c in b.listar_categorias())


def test_itau_ignora_lancamentos_futuros():
    texto = """Período de visualização: 01/01/2026 até 18/12/2026 Emitido em: 18/12/2026
Lançamentos futuros
Saídas futuras
Data Lançamentos Descrição Valor (R$) Saldo (R$)
28/12/2026 DÉBITO AUTOMÁTICO FATURA -2.311,51
PLATINUM
11/01/2027 TRANSFERÊNCIA INT 1234 -200,00
AGENDADA
Lançamentos
Data Lançamentos Descrição Valor (R$) Saldo (R$)
18/12/2026 PIX RECEBIDO FULANA 378,00
SANTANA
Posição consolidada
"""
    e = I.ler_itau_pdf(texto)
    assert [(t.data, t.descricao, t.valor) for t in e.transacoes] == [
        (date(2026, 12, 18), "PIX RECEBIDO FULANA SANTANA", 378.0)]


def test_regras_do_leo_e_pessoa_do_pix(tmp_path):
    from db import regra_casa
    assert regra_casa("VETERINARI*", "CLINICA VETERINARIA BITAPET")
    assert regra_casa("*PET", "CLINICA BITAPET") and regra_casa("PET", "KAHU PET")
    assert not regra_casa("PET", "POSTO PETROBRAS")
    b = Banco(tmp_path / "t.db")
    nome = {c["id"]: c["nome"] for c in b.listar_categorias()}
    casos = {
        "COMPRA DÉBITO MC DONALDS": "Alimentação",
        "PAGAMENTO DE PIX QR ANIMAL LOG COMERCIO DE CODE RACOES E MEDICAMENTOS VETERINARIOS LTDA": "Pet",
        "PAGAMENTO DE BOLETO PORTOSEG SA C FINANC E INVEST": "Cartão de crédito",
        "DÉBITO AUTOMÁTICO ITAU MC 4004-9573": "Cartão de crédito",
        "COMPRA DÉBITO COBASI SANTOS LL": "Pet",
        "DÉBITO AUTOMÁTICO DA VIVO-SP 00000000000": "Internet/Celular",
        "IPVA PARCELA 1 DE 5 DETRAN": "Carro",
        "COMPRA DÉBITO DROGARIA SAO PAULO 228": "Farmácia",
    }
    for desc, cat in casos.items():
        assert nome[b.sugerir_categoria(desc, "saida")] == cat, desc
    assert nome[b.sugerir_categoria("ENTRADA PGTO INSS 00000000000", "entrada")] == "Salário"
    assert nome[b.sugerir_categoria("RENDIMENTOS REND PAGO APLIC AUT MAIS", "entrada")] == "Rendimentos"
    assert I.classificar_forma("PIX ENVIADO MARIA DE SOUZA DOS SANTOS") == ("PIX", "Maria de Souza dos Santos")
    assert I.classificar_forma("PIX RECEBIDO PIX RECEBIDO") == ("PIX", "Desconhecido")
    assert I.classificar_forma("PAGAMENTO DE BOLETO EMPRESA EXEMPLO S A") == ("Boleto", None)


def test_categoria_pix(tmp_path):
    b = Banco(tmp_path / "t.db")
    nome = {c["id"]: c["nome"] for c in b.listar_categorias()}
    assert nome[b.sugerir_categoria("PIX ENVIADO MARIA DE SOUZA DOS SANTOS", "saida")] == "PIX"
    assert nome[b.sugerir_categoria("PIX RECEBIDO JOSE CLAUDIO", "entrada")] == "PIX"
    assert nome[b.sugerir_categoria("PIX ENVIADO CLINICA VETERINARIA BITAPET", "saida")] == "Pet"
    assert nome[b.sugerir_categoria("COMPRA DÉBITO SANTOS", "saida")] == "Outras despesas"


def test_transferencias_internas(tmp_path):
    b = Banco(tmp_path / "t.db")
    e = I.ler_itau_pdf("FULANA DE TAL\nCPF: 000 agência: 1\n" + ITAU)
    assert e.titular == "Fulana de Tal"
    outras = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "PIX")
    b.importar([{"data_": date(2026, 1, 5), "descricao": "TRANSFERÊNCIA ENVIADA FULANA DE TAL",
                 "valor": 500, "tipo": "saida", "categoria_id": outras, "chave": "k1"},
                {"data_": date(2026, 1, 6), "descricao": "PIX ENVIADO JOAO", "valor": 100,
                 "tipo": "saida", "categoria_id": outras, "chave": "k2"}], "Itaú")
    assert b.resumo(2026, 1)["saidas"] == 600
    assert b.adicionar_nome_interno(e.titular) == 1
    assert b.resumo(2026, 1)["saidas"] == 100
    assert b.sugerir_categoria("PIX ENVIADO FULANA DE TAL", "saida") == next(
        c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Transferência entre contas")
    assert b.remover_nome_interno(e.titular) == 1
    assert b.resumo(2026, 1)["saidas"] == 600


def test_regras_da_fatura(tmp_path):
    b = Banco(tmp_path / "t.db")
    nome = {c["id"]: c["nome"] for c in b.listar_categorias()}
    casos = {"EBN*SONYPLAYSTATN": "Jogos", "EBN*SONYPLAYS": "Jogos", "Steam": "Jogos",
             "AmazonPrimeBR": "Assinaturas",
             "DISCORD* NITROMONTHLY": "Assinaturas", "IFD*RESTAURANTE EXEMPLO": "Alimentação",
             "MERCADOLIVRE*EBAZA04/10": "Mercado Livre"}
    for d, c in casos.items():
        assert nome[b.sugerir_categoria(d, "saida")] == c, d


def test_poupanca_conta_500():
    from importador import POUPANCA, Extrato, Transacao, classificar_forma
    assert classificar_forma("TRANSFERÊNCIA INT 1234.56789-0/500") == ("Transferência", POUPANCA)
    ext = Extrato("Itaú", [], valores_poupanca={200.0})
    assert ext.eh_poupanca(Transacao(date(2026, 3, 10), "TRANSFERÊNCIA ENVIADA TRANSFERÊNCIA ENVIADA", -200.0))
    assert not ext.eh_poupanca(Transacao(date(2026, 3, 10), "TRANSFERÊNCIA ENVIADA TRANSFERÊNCIA ENVIADA", -150.0))
    assert not ext.eh_poupanca(Transacao(date(2026, 3, 10), "TRANSFERÊNCIA ENVIADA MARIA SILVA", -200.0))
