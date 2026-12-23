"""Formatos de outros bancos (Inter, C6, Mercado Pago, PicPay e faturas em CSV). Arquivos inventados,
montados pelo formato descrito em projetos abertos que leem esses arquivos."""
from datetime import date

import faturas
import importador

INTER_CONTA = """Extrato Conta Corrente
Conta ;12345678
Período ;01/03/2026 a 31/03/2026
Saldo ;5.000,00

Data Lançamento;Histórico;Descrição;Valor;Saldo
05/03/2026;Pix enviado ;Fulano de Tal;-1.234,56;3.765,44
03/03/2026;Compra no débito;Padaria Exemplo;-25,50;5.000,00
02/03/2026;Pix recebido ;Ciclano;1.025,50;5.025,50
"""

C6_CONTA = """\ufeffExtrato personalizado
Nome: PESSOA EXEMPLO
Agência: 1,Conta: 2

Data Lançamento,Data Contábil,Título,Descrição,Entrada(R$),Saída(R$)
13/10/2026,14/10/2026,Pix enviado para Fulano,TRANSF ENVIADA PIX,0.00,87.35
15/10/2026,15/10/2026,Pix recebido de Ciclano,TRANSF RECEBIDA PIX,200.00,0.00
"""

MERCADO_PAGO = """INITIAL_BALANCE;CREDITS;DEBITS;FINAL_BALANCE
2.923,66;201,42;-50,00;3.075,08

RELEASE_DATE;TRANSACTION_TYPE;REFERENCE_ID;TRANSACTION_NET_AMOUNT;PARTIAL_BALANCE
01-09-2026;Rendimentos ;1749247481588;1,42;2.925,08
02-09-2026;Transferência Pix enviada Fulano;1749247481599;-50,00;2.875,08
03-09-2026;Transferência Pix recebida Ciclano;1749247481600;200,00;3.075,08
"""

PICPAY = """Data,Hora,Tipo,Origem / Destino,Valor,Forma de pagamento
2026-11-03,10:15:00,Pix enviado,Fulano de Tal,"-35,00",Saldo
2026-11-04,18:02:11,Pix recebido,Ciclano,"120,00",Saldo
"""


def test_inter_conta():
    ex = importador.ler_extrato("extrato.csv", INTER_CONTA.encode("utf-8"))
    assert ex.banco == "Inter"
    assert [(t.data.day, t.valor) for t in ex.transacoes] == [(5, -1234.56), (3, -25.5), (2, 1025.5)]
    assert ex.transacoes[0].descricao == "Pix enviado Fulano de Tal"
    assert ex.saldo == 3765.44 and ex.saldo_data == date(2026, 3, 5)


def test_c6_conta():
    ex = importador.ler_extrato("c6.csv", C6_CONTA.encode("utf-8"))
    assert ex.banco == "C6 Bank"
    assert [(t.descricao, t.valor) for t in ex.transacoes] == [("Pix enviado para Fulano", -87.35),
                                                                ("Pix recebido de Ciclano", 200.0)]
    assert ex.transacoes[0].data == date(2026, 10, 13)  # data do lançamento, não a contábil


def test_mercado_pago():
    ex = importador.ler_extrato("mp.csv", MERCADO_PAGO.encode("utf-8"))
    assert ex.banco == "Mercado Pago"
    assert [t.valor for t in ex.transacoes] == [1.42, -50.0, 200.0]
    assert ex.saldo == 3075.08 and ex.saldo_data == date(2026, 9, 3)


def test_picpay():
    ex = importador.ler_extrato("picpay.csv", PICPAY.encode("utf-8"))
    assert ex.banco == "PicPay"
    assert [(t.data, t.descricao, t.valor) for t in ex.transacoes] == [
        (date(2026, 11, 3), "Pix enviado Fulano de Tal", -35.0), (date(2026, 11, 4), "Pix recebido Ciclano", 120.0)]


FAT_NUBANK = """date,title,amount
2026-03-02,Mercado Bom,123.45
2026-03-05,Loja Exemplo - Parcela 2/3,50.00
2026-03-10,Pagamento recebido,-500.00
2026-03-11,Estorno Loja Exemplo,-10.00
"""
FAT_INTER = """Data;Lançamento;Categoria;Tipo;Valor
05/03/2026;PADARIA BRASIL;RESTAURANTES;Compra à vista;R$ 32,90
06/03/2026;LOJA EXEMPLO;VESTUARIO;Parcela 2 de 4;R$ 100,00
08/03/2026;PAGAMENTO ON LINE;OUTROS;Pagamento;-R$ 900,00
"""
FAT_C6 = """Data de Compra;Nome no Cartão;Final do Cartão;Categoria;Descrição;Parcela;Valor (em US$);Cotação (em R$);Valor (em R$)
26/05/2026;PESSOA EXEMPLO;1111;Servicos;MP *LOJA;6/12;0;0;50.82
02/06/2026;PESSOA EXEMPLO;2222;Supermercados;MERCADO EXEMPLO;Única;0;0;210.10
05/06/2026;PESSOA EXEMPLO;1111;-;Inclusao de Pagamento;Única;0;0;-800.00
"""
FAT_XP = """Data;Estabelecimento;Portador;Valor;Parcela
24/08/2026;LOJA EXEMPLO;PESSOA EXEMPLO;R$ 1.023,18;1 de 2
25/08/2026;Pagamento de fatura;PESSOA EXEMPLO;-R$ 2.000,00;-
"""


def test_faturas_csv():
    nu = faturas.ler_fatura(FAT_NUBANK.encode(), "Nubank_2026-03.csv")
    assert nu.banco == "Nubank" and nu.generica and nu.avisos
    assert [(i.descricao, i.valor) for i in nu.itens] == [("Mercado Bom", 123.45),
                                                          ("Loja Exemplo - Parcela 2/3", 50.0),
                                                          ("Estorno Loja Exemplo", -10.0)]
    assert nu.total_fatura == 163.45 and nu.vencimento == date(2026, 3, 18)
    inter = faturas.ler_fatura(FAT_INTER.encode(), "fatura.csv")
    assert inter.banco == "Inter" and [i.parcela for i in inter.itens] == ["", "02/04"]
    c6 = faturas.ler_fatura(FAT_C6.encode(), "fatura.csv")
    assert c6.banco == "C6 Bank" and c6.cartao == "1111" and len(c6.itens) == 2
    assert c6.itens[0].parcela == "06/12" and c6.cartoes == ["1111", "2222"]
    assert len(faturas.dividir_por_cartao(c6)) == 2
    xp = faturas.ler_fatura(FAT_XP.encode(), "fatura.csv")
    assert xp.banco == "XP" and [(i.valor, i.parcela) for i in xp.itens] == [(1023.18, "01/02")]


def test_fatura_csv_no_extrato_avisa():
    import pytest
    with pytest.raises(ValueError, match="fatura do cartão"):
        importador.ler_extrato("nubank.csv", FAT_NUBANK.encode())
