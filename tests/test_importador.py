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


# ---------------- OFX de outros bancos ----------------
def _ofx(bankid, trns, org=""):
    corpo = "".join(f"<STMTTRN><TRNTYPE>{t}<DTPOSTED>{d}120000[-3:BRT]<TRNAMT>{v}<FITID>{i}"
                    f"{'<NAME>' + n if n else ''}{'<MEMO>' + m if m else ''}</STMTTRN>"
                    for i, (t, d, v, n, m) in enumerate(trns))
    fi = f"<FI><ORG>{org}</FI>" if org else ""
    return (f"OFXHEADER:100\nCHARSET:1252\n<OFX><SIGNONMSGSRSV1><SONRS>{fi}</SONRS></SIGNONMSGSRSV1>"
            f"<BANKACCTFROM><BANKID>{bankid}<ACCTID>12345</BANKACCTFROM><BANKTRANLIST>"
            f"<DTSTART>20261101<DTEND>20261130{corpo}</BANKTRANLIST></OFX>")


@pytest.mark.parametrize("bankid,nome", [("0033", "Santander"), ("237", "Bradesco"), ("001", "Banco do Brasil"),
                                         ("104", "Caixa"), ("341", "Itaú"), ("0260", "Nubank")])
def test_ofx_reconhece_banco_pelo_codigo(bankid, nome):
    ext = I.ler_ofx(_ofx(bankid, [("DEBIT", "20261105", "-10.00", "", "COMPRA")]))
    assert ext.banco == nome


def test_ofx_reconhece_banco_pelo_org_quando_sem_codigo():
    ext = I.ler_ofx(_ofx("999", [("DEBIT", "20261105", "-10.00", "", "X")], org="Banco Bradesco S.A."))
    assert ext.banco == "Bradesco"


def test_ofx_em_windows_1252_mantem_acentos():
    conteudo = _ofx("104", [("DEBIT", "20261105", "-25,50", "", "PAGAMENTO CONTA ÁGUA")]).encode("cp1252")
    ext = I.ler_extrato("extrato.ofx", conteudo)
    t = ext.transacoes[0]
    assert ext.banco == "Caixa" and t.descricao == "PAGAMENTO CONTA ÁGUA" and t.valor == -25.5
    assert ext.periodo_fim == date(2026, 11, 30)


def test_ofx_debito_sem_sinal_vira_saida():
    ext = I.ler_ofx(_ofx("033", [("DEBIT", "20261105", "80.00", "", "TARIFA"),
                                          ("CREDIT", "20261106", "100.00", "", "PIX RECEBIDO")]))
    assert [t.valor for t in ext.transacoes] == [-80.0, 100.0]


def test_ofx_junta_nome_e_memo_diferentes():
    ext = I.ler_ofx(_ofx("001", [("DEBIT", "20261105", "-50.00", "MARIA SILVA", "Pix - Enviado"),
                                          ("DEBIT", "20261106", "-9.90", "NETFLIX", "NETFLIX.COM")]))
    assert [t.descricao for t in ext.transacoes] == ["Pix - Enviado MARIA SILVA", "NETFLIX.COM"]


def test_ofx_itau_continua_usando_so_o_memo():
    ext = I.ler_ofx(_ofx("341", [("DEBIT", "20261105", "-50.00", "OUTRO", "PIX ENVIADO JOAO")]))
    assert ext.transacoes[0].descricao == "PIX ENVIADO JOAO"


@pytest.mark.parametrize("desc,forma,pessoa", [
    ("Pix - Enviado 05/11 10:22 MARIA DA SILVA", "PIX", "Maria da Silva"),
    ("TRANSF PIX DES: JOAO SOUZA 12/11", "PIX", "Joao Souza"),
    ("ENVIO PIX JOSE ALVES", "PIX", "Jose Alves"),
    ("PIX EMIT OUTRA IF ANA PAULA", "PIX", "Ana Paula"),
    ("PIX RECEB QR CODE", "PIX", "Desconhecido"),
    ("Pagamento Pix - Supermercado Bom Preço Ltda", "PIX", "Supermercado Bom Preco LTDA"),
    ("Pagto cobrança BANCO X", "Boleto", None),
    ("COMPRA CARTAO DEB MC PADARIA", "Cartão de débito", None),
    ("TARIFA BANCARIA CESTA", "Tarifa", None),
    ("SAQUE 24H", "Saque", None),
])
def test_forma_em_outros_bancos(desc, forma, pessoa):
    assert I.classificar_forma(desc) == (forma, pessoa)


# ---------------- CSV e Excel de qualquer banco ----------------
def test_csv_bradesco_com_credito_e_debito_separados():
    csv_txt = ("Extrato de: Agência: 1234 Conta: 56789-0\n\n"
               "Data;Histórico;Docto.;Crédito (R$);Débito (R$);Saldo (R$)\n"
               "01/11/2026;SALDO ANTERIOR;;;;1.000,00\n"
               "03/11/2026;PIX RECEBIDO REM: ANA LIMA;123;1.500,00;;2.500,00\n"
               "05/11/2026;COMPRA CARTAO DEB MC PADARIA;456;;35,90;2.464,10\n").encode("cp1252")
    ext = I.ler_extrato("Bradesco_extrato.csv", csv_txt)
    assert ext.banco == "Bradesco"
    assert [(t.data, t.valor) for t in ext.transacoes] == [(date(2026, 11, 3), 1500.0), (date(2026, 11, 5), -35.9)]
    assert ext.transacoes[0].descricao == "PIX RECEBIDO REM: ANA LIMA"


def test_csv_com_coluna_valor_e_sinal():
    csv_txt = "Data Lançamento,Descrição,Valor\n2026-11-02,Pix - Enviado JOAO,-50.00\n2026-11-03,Salario,3000.00\n"
    ext = I.ler_extrato("extrato.csv", csv_txt.encode())
    assert [t.valor for t in ext.transacoes] == [-50.0, 3000.0]


def test_csv_desconhecido_pede_colunas_e_depois_usa_o_formato_salvo():
    csv_txt = "Quando;O que;Quanto\n02/11/2026;Mercado;-80,00\n".encode()
    with pytest.raises(I.PrecisaColunas) as erro:
        I.ler_extrato("banco.csv", csv_txt)
    e = erro.value
    assert e.colunas == ["Quando", "O que", "Quanto"]
    formatos = {e.assinatura: {"data": "Quando", "descricao": "O que", "valor": "Quanto"}}
    ext = I.ler_extrato("banco.csv", csv_txt, formatos)
    assert ext.transacoes[0].valor == -80.0 and ext.transacoes[0].descricao == "Mercado"


def test_xlsx(tmp_path):
    import openpyxl
    from datetime import datetime as dt
    wb = openpyxl.Workbook()
    ws = wb.active
    ws.append(["Banco do Brasil - Extrato"])
    ws.append(["Data", "Lançamento", "Valor", "D/C"])
    ws.append([dt(2026, 11, 4), "Pix - Enviado MARIA", 120.5, "D"])
    ws.append([dt(2026, 11, 6), "Pix - Recebido JOSE", 200, "C"])
    arq = tmp_path / "bb.xlsx"
    wb.save(arq)
    ext = I.ler_extrato("bb.xlsx", arq.read_bytes())
    assert ext.banco == "Banco do Brasil"
    assert [(t.data, t.valor) for t in ext.transacoes] == [(date(2026, 11, 4), -120.5), (date(2026, 11, 6), 200.0)]


@pytest.mark.parametrize("txt,valor", [("1.234,56", 1234.56), ("-1234.56", -1234.56), ("R$ 1.234,56 D", -1234.56),
                                       ("(12,30)", -12.3), ("12,30-", -12.3), ("", None), ("abc", None)])
def test_valor_flex(txt, valor):
    assert I.valor_flex(txt) == valor


def test_pix_bradesco_sem_rem_des_no_nome():
    assert I.classificar_forma("PIX RECEBIDO REM: ANA LIMA") == ("PIX", "Ana Lima")


def test_ofx_numero_e_saldo():
    txt = _ofx("237", [("DEBIT", "20261105", "-10.00", "", "X")]).replace(
        "<BANKID>237", "<BANKID>237<BRANCHID>1234").replace("</BANKTRANLIST>",
        "</BANKTRANLIST><LEDGERBAL><BALAMT>1520.33<DTASOF>20261130</LEDGERBAL>")
    ext = I.ler_ofx(txt)
    assert ext.numero == "1234/12345" and ext.saldo == 1520.33 and ext.saldo_data == date(2026, 11, 30)


def test_loja_que_comeca_com_total_ou_saldo_nao_some():
    import importador as I
    csv = ("Data;Histórico;Valor (R$)\n01/06/2026;SALDO ANTERIOR;100,00\n02/06/2026;TOTALPASS;-99,90\n"
           "03/06/2026;SALDO LIVRE LOJA;-10,00\n04/06/2026;SALDO DO DIA;90,00\n05/06/2026;TOTAL DE SAIDAS;-109,90\n"
           "05/06/2026;S A L D O;90,00\n05/06/2026;SALDO;90,00\n05/06/2026;TOTAL;90,00\n06/06/2026;TOTAL FIT ACADEMIA;-80,00\n")
    nomes = [t.descricao for t in I.ler_extrato("x.csv", csv.encode()).transacoes]
    assert nomes == ["TOTALPASS", "SALDO LIVRE LOJA", "TOTAL FIT ACADEMIA"]


def test_ofx_com_milhar_e_virgula():
    import importador as I
    ofx = "<OFX><STMTTRN><DTPOSTED>20260601<TRNAMT>-1.234,56<MEMO>ALUGUEL</STMTTRN></OFX>"
    assert I.ler_ofx(ofx).transacoes[0].valor == -1234.56


def test_valor_com_ponto_de_milhar_sem_centavos_e_sinal_de_menos_tipografico():
    from importador import valor_flex
    assert valor_flex("1.500") == 1500
    assert valor_flex("R$ 1.234.567") == 1234567
    assert valor_flex("-2.000") == -2000
    assert valor_flex("1500.5") == 1500.5 and valor_flex("12.50") == 12.5
    assert valor_flex("\u221212,50") == -12.5 and valor_flex("\u201312,50") == -12.5


def test_data_com_hora_no_formato_internacional():
    from importador import data_flex
    assert data_flex("2026-01-05T10:00:00") == date(2026, 1, 5)


def test_numero_do_excel_com_tres_casas_nao_vira_milhar():
    from importador import _celula, valor_flex
    assert valor_flex(_celula(12.345)) == 12.35 or valor_flex(_celula(12.345)) == 12.34
    assert valor_flex(_celula(1500.0)) == 1500


def test_arquivo_estragado_avisa_em_portugues():
    import importador
    import io
    import zipfile

    import faturas
    oco = io.BytesIO()
    with zipfile.ZipFile(oco, "w") as z:
        z.writestr("nada.txt", "x")
    casos = [("a.pdf", b"isto nao e um pdf"), ("a.xlsx", b"isto nao e uma planilha"), ("a.xlsx", oco.getvalue()),
             ("a.csv", b"Data;Valor\n\x00\x00\x00")]
    for nome, conteudo in casos:
        try:
            importador.ler_extrato(nome, conteudo)
        except importador.PrecisaColunas:
            pass
        except ValueError as e:
            assert "estragado" in str(e), (nome, e)
        else:
            raise AssertionError(f"{nome} passou sem aviso")
    with pytest.raises(ValueError, match="estragado"):
        faturas.ler_fatura(b"isto nao e um pdf", "a.pdf")
