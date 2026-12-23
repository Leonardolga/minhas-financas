"""Fatura Nubank e extrato do Banco do Brasil em PDF: textos inventados no mesmo formato dos PDFs reais."""
from datetime import date

import faturas
import importador

FATURA_NU = """Olá, Fulano.
Esta é a sua fatura de
maio, no valor de
R$ 450,00
Data de vencimento: 22 MAI 2026
Período vigente: 15 ABR a 15 MAI
FULANO DE TAL TESTE
FATURA 22 MAI 2026 EMISSÃO E ENVIO 15 MAI 2026
RESUMO DA FATURA ATUAL
Fatura anterior R$ 1.000,00
Pagamento recebido −R$ 1.000,00
Total de compras de todos os cartões, 15 ABR a 15 MAI R$ 453,00
Outros lançamentos −R$ 3,00
Total a pagar R$ 450,00
PRÓXIMAS FATURAS
Saldo em aberto da próxima fatura R$ 900,00
Nu Pagamentos S.A.
FULANO DE TAL TESTE
FATURA 22 MAI 2026 EMISSÃO E ENVIO 15 MAI 2026
TRANSAÇÕES DE 15 ABR A 15 MAI
Fulano T Teste R$ 433,00
16 ABR •••• 1111 Loja Inventada - Parcela 2/10 R$ 120,00
18 ABR •••• 1111 Pizzaria Exemplo R$ 45,90
20 ABR Desconto Antecipação Farmácia Teste −R$ 3,00
20 ABR •••• 2222 Antecipada - Farmácia Teste - Parcela 3/3 R$ 30,00
02 MAI •••• 1111 Ifd*Restaurante Ficticio R$ 237,10
Compras de Beltrana Teste R$ 20,00
25 ABR •••• 3333 Apple.Com/Bill R$ 20,00
Pagamentos -R$ 1.000,00
20 ABR Pagamento em 20 ABR −R$ 1.000,00
"""


def test_fatura_nubank_confere_com_o_resumo():
    texto = FATURA_NU
    assert faturas.e_fatura_nubank(texto)
    f = faturas.ler_fatura_nubank_texto(texto)
    assert f.banco == "Nubank" and not f.generica and f.confere
    assert f.vencimento == date(2026, 5, 22) and f.emissao == date(2026, 5, 15)
    assert f.total_fatura == 450.00 and f.total_lancamentos == 450.00
    assert len(f.itens) == 6  # pagamento fica de fora
    assert f.itens[0].parcela == "02/10" and f.itens[0].descricao == "Loja Inventada"
    assert f.itens[0].data == date(2026, 4, 16)
    assert f.itens[2].valor == -3.00
    # cartão virtual (2222) fica no cartão do titular; o adicional vira outro cartão
    assert [i.cartao for i in f.itens] == ["1111"] * 5 + ["3333"]
    assert [p.cartao for p in faturas.dividir_por_cartao(f)] == ["1111", "3333"]


def test_fatura_nubank_que_nao_confere_pede_revisao():
    f = faturas.ler_fatura_nubank_texto(FATURA_NU.replace("R$ 237,10", "R$ 200,00"))
    assert f.generica and f.avisos


EXTRATO_BB = """Extrato de Conta Corrente
Cliente: FULANO DE TAL TESTE*
Período: 01 a 31/12/2026 Agência: 1234-5 Conta: 67890-1
Lançamentos
Dia Lote Documento Histórico Valor
00/00/0000 Saldo Anterior 1.000,00 (+)
Pagamento de Boleto
02/12/2026 13105 111111 150,00 (-)
SEGURADORA EXEMPLO SA
Pagamento de Impostos
02/12/2026 13105 222222 80,00 (-)
DAS - SIMPLES NACIONAL
02/12/2026 13105 Saldo do dia 770,00 (+)
Pix - Recebido
03/12/2026 14397 11122233344455 500,00 (+)
03/12 10:15 11122233344455 CLIENTE INVENT
Pix - Enviado
03/12/2026 14397 333333 200,00 (-)
03/12 11:20 Fulano de Tal Tes
Pix - Enviado
04/12/2026 14397 444444 04/12 09:00 PROCESSADOCOMSUCESSO 60,00 (-)
LTDA
INTERNET EXEMPLO
04/12/2026 13105 55555 99,90 (-)
TV EXEMPLO SERVIçOS
04/12/2026 13105 Saldo do dia 910,10 (+)
00/00/0000 0,00 (+)
31/12/2026 S A L D O 910,10 (+)
"""


def test_extrato_banco_do_brasil():
    assert importador.e_extrato_bb(EXTRATO_BB)
    ex = importador.ler_bb_pdf(EXTRATO_BB)
    assert ex.banco == "Banco do Brasil" and ex.titular == "Fulano de Tal Teste"
    assert ex.numero == "1234-5/67890-1" and ex.saldo == 910.10
    ds = [(t.data.day, t.descricao, t.valor) for t in ex.transacoes]
    assert ds == [
        (2, "Pagamento de Boleto SEGURADORA EXEMPLO SA", -150.00),
        (2, "Pagamento de Impostos DAS - SIMPLES NACIONAL", -80.00),
        (3, "Pix - Recebido CLIENTE INVENT", 500.00),
        (3, "Pix - Enviado Fulano de Tal Teste", -200.00),  # nome cortado do titular vira o nome inteiro
        (4, "Pix - Enviado", -60.00),
        (4, "INTERNET EXEMPLO TV EXEMPLO SERVIçOS", -99.90),
    ]
    assert round(1000 + sum(t.valor for t in ex.transacoes), 2) == ex.saldo
    assert importador.classificar_forma(ex.transacoes[2].descricao) == ("PIX", "Cliente Invent")
    pessoa = importador.classificar_forma(ex.transacoes[3].descricao)[1]
    from db import Banco
    assert Banco._eh_interno(None, pessoa, {importador.normalizar_texto(ex.titular)})
