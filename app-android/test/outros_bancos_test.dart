// Formatos de outros bancos (arquivos inventados, montados pelo formato descrito em projetos abertos).
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/importador.dart';

const interConta = '''Extrato Conta Corrente
Conta ;12345678
Período ;01/03/2026 a 31/03/2026
Saldo ;5.000,00

Data Lançamento;Histórico;Descrição;Valor;Saldo
05/03/2026;Pix enviado ;Fulano de Tal;-1.234,56;3.765,44
03/03/2026;Compra no débito;Padaria Exemplo;-25,50;5.000,00
02/03/2026;Pix recebido ;Ciclano;1.025,50;5.025,50
''';
const c6Conta = '''﻿Extrato personalizado
Nome: PESSOA EXEMPLO
Agência: 1,Conta: 2

Data Lançamento,Data Contábil,Título,Descrição,Entrada(R\$),Saída(R\$)
13/10/2026,14/10/2026,Pix enviado para Fulano,TRANSF ENVIADA PIX,0.00,87.35
15/10/2026,15/10/2026,Pix recebido de Ciclano,TRANSF RECEBIDA PIX,200.00,0.00
''';
const mercadoPago = '''INITIAL_BALANCE;CREDITS;DEBITS;FINAL_BALANCE
2.923,66;201,42;-50,00;3.075,08

RELEASE_DATE;TRANSACTION_TYPE;REFERENCE_ID;TRANSACTION_NET_AMOUNT;PARTIAL_BALANCE
01-09-2026;Rendimentos ;1749247481588;1,42;2.925,08
02-09-2026;Transferência Pix enviada Fulano;1749247481599;-50,00;2.875,08
03-09-2026;Transferência Pix recebida Ciclano;1749247481600;200,00;3.075,08
''';
const picpay = '''Data,Hora,Tipo,Origem / Destino,Valor,Forma de pagamento
2026-11-03,10:15:00,Pix enviado,Fulano de Tal,"-35,00",Saldo
2026-11-04,18:02:11,Pix recebido,Ciclano,"120,00",Saldo
''';
const fatNubank = '''date,title,amount
2026-03-02,Mercado Bom,123.45
2026-03-05,Loja Exemplo - Parcela 2/3,50.00
2026-03-10,Pagamento recebido,-500.00
2026-03-11,Estorno Loja Exemplo,-10.00
''';
const fatInter = '''Data;Lançamento;Categoria;Tipo;Valor
05/03/2026;PADARIA BRASIL;RESTAURANTES;Compra à vista;R\$ 32,90
06/03/2026;LOJA EXEMPLO;VESTUARIO;Parcela 2 de 4;R\$ 100,00
08/03/2026;PAGAMENTO ON LINE;OUTROS;Pagamento;-R\$ 900,00
''';
const fatC6 = '''Data de Compra;Nome no Cartão;Final do Cartão;Categoria;Descrição;Parcela;Valor (em US\$);Cotação (em R\$);Valor (em R\$)
26/05/2026;PESSOA EXEMPLO;1111;Servicos;MP *LOJA;6/12;0;0;50.82
02/06/2026;PESSOA EXEMPLO;2222;Supermercados;MERCADO EXEMPLO;Única;0;0;210.10
05/06/2026;PESSOA EXEMPLO;1111;-;Inclusao de Pagamento;Única;0;0;-800.00
''';
const fatXp = '''Data;Estabelecimento;Portador;Valor;Parcela
24/08/2026;LOJA EXEMPLO;PESSOA EXEMPLO;R\$ 1.023,18;1 de 2
25/08/2026;Pagamento de fatura;PESSOA EXEMPLO;-R\$ 2.000,00;-
''';

Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));
List<(int, double)> dv(Extrato e) => [for (final t in e.transacoes) (t.data.day, t.valor)];

void main() {
  test('Inter conta', () async {
    final ex = await lerExtrato('extrato.csv', b(interConta));
    expect(ex.banco, 'Inter');
    expect(dv(ex), [(5, -1234.56), (3, -25.5), (2, 1025.5)]);
    expect(ex.transacoes.first.descricao, 'Pix enviado Fulano de Tal');
    expect(ex.saldo, 3765.44);
    expect(ex.saldoData, DateTime(2026, 3, 5));
  });
  test('C6 conta', () async {
    final ex = await lerExtrato('c6.csv', b(c6Conta));
    expect(ex.banco, 'C6 Bank');
    expect([for (final t in ex.transacoes) (t.descricao, t.valor)],
        [('Pix enviado para Fulano', -87.35), ('Pix recebido de Ciclano', 200.0)]);
    expect(ex.transacoes.first.data, DateTime(2026, 10, 13));
  });
  test('Mercado Pago', () async {
    final ex = await lerExtrato('mp.csv', b(mercadoPago));
    expect(ex.banco, 'Mercado Pago');
    expect([for (final t in ex.transacoes) t.valor], [1.42, -50.0, 200.0]);
    expect(ex.saldo, 3075.08);
    expect(ex.saldoData, DateTime(2026, 9, 3));
  });
  test('PicPay', () async {
    final ex = await lerExtrato('picpay.csv', b(picpay));
    expect(ex.banco, 'PicPay');
    expect([for (final t in ex.transacoes) (t.data, t.descricao, t.valor)], [
      (DateTime(2026, 11, 3), 'Pix enviado Fulano de Tal', -35.0),
      (DateTime(2026, 11, 4), 'Pix recebido Ciclano', 120.0)
    ]);
  });
  test('faturas em CSV', () async {
    final nu = await lerFatura(b(fatNubank), 'Nubank_2026-03.csv');
    expect(nu.banco, 'Nubank');
    expect(nu.generica, isTrue);
    expect(nu.avisos, isNotEmpty);
    expect([for (final i in nu.itens) (i.descricao, i.valor)],
        [('Mercado Bom', 123.45), ('Loja Exemplo - Parcela 2/3', 50.0), ('Estorno Loja Exemplo', -10.0)]);
    expect(nu.totalFatura, 163.45);
    expect(nu.vencimento, DateTime(2026, 3, 18));
    final inter = await lerFatura(b(fatInter), 'fatura.csv');
    expect(inter.banco, 'Inter');
    expect([for (final i in inter.itens) i.parcela], ['', '02/04']);
    final c6 = await lerFatura(b(fatC6), 'fatura.csv');
    expect(c6.banco, 'C6 Bank');
    expect(c6.cartao, '1111');
    expect(c6.itens.length, 2);
    expect(c6.itens.first.parcela, '06/12');
    expect(c6.cartoes, ['1111', '2222']);
    expect(dividirPorCartao(c6).length, 2);
    final xp = await lerFatura(b(fatXp), 'fatura.csv');
    expect(xp.banco, 'XP');
    expect([for (final i in xp.itens) (i.valor, i.parcela)], [(1023.18, '01/02')]);
  });
  test('fatura em CSV no extrato avisa', () async {
    expect(() => lerExtrato('nubank.csv', b(fatNubank)),
        throwsA(isA<FormatException>().having((e) => e.message, 'msg', contains('fatura do cartão'))));
  });

  test('loja que começa com "Total" ou "Saldo" não some do extrato; OFX com milhar', () {
    const csv = 'Data;Histórico;Valor (R\$)\n01/06/2026;SALDO ANTERIOR;100,00\n02/06/2026;TOTALPASS;-99,90\n'
        '03/06/2026;SALDO LIVRE LOJA;-10,00\n04/06/2026;SALDO DO DIA;90,00\n05/06/2026;TOTAL DE SAIDAS;-109,90\n'
        '05/06/2026;S A L D O;90,00\n05/06/2026;TOTAL;90,00\n06/06/2026;TOTAL FIT ACADEMIA;-80,00\n';
    expect([for (final t in lerPlanilha('x.csv', csv).transacoes) t.descricao],
        ['TOTALPASS', 'SALDO LIVRE LOJA', 'TOTAL FIT ACADEMIA']);
    const ofx = '<OFX><STMTTRN><DTPOSTED>20260601<TRNAMT>-1.234,56<MEMO>ALUGUEL</STMTTRN></OFX>';
    expect(lerOfx(ofx).transacoes.single.valor, -1234.56);
  });
}
