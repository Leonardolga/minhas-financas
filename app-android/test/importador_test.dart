import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/importador.dart';

Future<Extrato> ler(String nome) => lerExtrato(nome, File('test/amostras/$nome').readAsBytesSync());
double soma(Extrato e) => double.parse(e.transacoes.fold<double>(0, (a, t) => a + t.valor).toStringAsFixed(2));

void main() {
  // Arquivos inventados; os números são os que o app do computador dá para os mesmos arquivos.
  test('OFX de vários bancos', () async {
    final b = await ler('bradesco.ofx');
    expect((b.banco, b.transacoes.length, soma(b)), ('Bradesco', 3, 380.1));
    expect(b.transacoes.first.descricao, 'PIX RECEBIDO REM: CAIO TESTE');
    final c = await ler('caixa.ofx');
    expect((c.banco, c.transacoes.length, soma(c)), ('Caixa', 57, 11605.0));
    final s = await ler('santander.ofx');
    expect((s.banco, s.transacoes.length, soma(s)), ('Santander', 4, 2849.5));
    final a = await ler('teste_ano.ofx');
    expect((a.transacoes.length, soma(a)), (225, 13675.4));
  });

  test('CSV do Bradesco (Windows-1252, crédito e débito separados)', () async {
    final e = await ler('Bradesco.csv');
    expect((e.banco, e.transacoes.length, soma(e)), ('Bradesco', 3, 1264.1));
    expect(e.transacoes.first.descricao, 'PIX RECEBIDO REM: ANA LIMA');
  });

  test('CSV com colunas desconhecidas pede para a pessoa indicar, e depois lembra', () async {
    PrecisaColunas? p;
    try {
      await ler('outro_banco.csv');
    } on PrecisaColunas catch (e) {
      p = e;
    }
    expect(p!.colunas, ['Quando', 'O que', 'Quanto']);
    final formatos = {p.assinatura: {'data': 'Quando', 'descricao': 'O que', 'valor': 'Quanto'}};
    final e = await lerExtrato('outro_banco.csv', File('test/amostras/outro_banco.csv').readAsBytesSync(), formatos);
    expect(e.transacoes.first.valor, -80.0);
  });

  test('Nubank CSV da conta e do cartão', () {
    final conta = lerNubankCsv('Data,Valor,Identificador,Descrição\n01/12/2026,-25.50,abc,Transferência enviada pelo Pix - FULANO\n');
    expect(conta.transacoes.single.valor, -25.5);
    final cartao = lerNubankCsv('date,title,amount\n2026-12-03,Padaria,12.90\n');
    expect(cartao.transacoes.single.valor, -12.9);
  });

  test('extrato do Itaú (texto do PDF) ignora saldos e lançamentos futuros', () {
    const texto = '''Itaú
Lançamentos
Data Lançamentos Valor (R\$) Saldo (R\$)
01/12/2026 SALDO ANTERIOR 1.000,00
02/12/2026 PIX ENVIADO FULANO -50,00
continuação da descrição
03/12/2026 PIX RECEBIDO BELTRANO 200,00
03/12/2026 1.150,00
Lançamentos futuros
Data Lançamentos Valor (R\$)
10/12/2026 TRANSFERENCIA 1234.56789-0/500 -300,00''';
    final e = lerItauPdf(texto);
    expect(e.transacoes.length, 2);
    expect(e.saldo, 1150); // saldo do dia mais recente
    expect(e.saldoData, DateTime(2026, 12, 3));
    expect(e.transacoes.first.descricao, 'PIX ENVIADO FULANO continuação da descrição');
    expect(e.valoresPoupanca, {300.0});
  });

  test('chaves de importação: iguais para a mesma transação, diferentes para repetidas', () {
    final t = Transacao(DateTime(2026, 12, 1), 'Uber 123', -10);
    final k = chavesImportacao([t, t]);
    expect(k[0] == k[1], isFalse);
    expect(chavesImportacao([t]).first, k[0]);
  });

  test('valores e datas em vários formatos', () {
    expect(valorFlex('R\$ 1.234,56 D'), -1234.56);
    expect(valorFlex('(12,30)'), -12.3);
    expect(valorFlex('-1234.56'), -1234.56);
    expect(dataFlex('05/11/26'), DateTime(2026, 11, 5));
    expect(dataFlex('2026-11-05'), DateTime(2026, 11, 5));
  });

  test('ponto de milhar sem centavos e sinal de menos tipográfico, como no computador', () {
    expect(valorFlex('1.500'), 1500);
    expect(valorFlex('R\$ 1.234.567'), 1234567);
    expect(valorFlex('-2.000'), -2000);
    expect(valorFlex('1500.5'), 1500.5);
    expect(valorFlex('\u221212,50'), -12.5);
  });

  test('arquivo estragado avisa em português, como no computador', () async {
    final lixo = Uint8List.fromList(utf8.encode('isto nao e um pdf'));
    for (final nome in ['a.pdf', 'a.xlsx']) {
      await expectLater(() => lerExtrato(nome, lixo), throwsA(isA<FormatException>().having((e) => e.message, 'mensagem', contains('estragado'))), reason: nome);
    }
  });

  // Extrato do Banco do Brasil em PDF (texto inventado, na ordem em que o pdfium lê o PDF real)
  test('extrato do Banco do Brasil', () {
    const texto = '''Extrato de Conta Corrente
Cliente: FULANO DE TAL TESTE*
Período: 01 a 31/12/2026 Agência: 1234-5 Conta: 67890-1
Lançamentos
Dia Lote Documento Histórico Valor
00/00/0000 Saldo Anterior 1.000,00 (+)
02/12/2026 13105 111111 150,00 (-) Pagamento de Boleto
SEGURADORA EXEMPLO SA
02/12/2026 13105 222222 80,00 (-) Pagamento de Impostos
DAS - SIMPLES NACIONAL
02/12/2026 13105 Saldo do dia 770,00 (+)
03/12/2026 14397 11122233344455 500,00 (+) Pix - Recebido
03/12 10:15 11122233344455 CLIENTE INVENT
03/12/2026 14397 333333 200,00 (-) Pix - Enviado
03/12 11:20 Fulano de Tal Tes
04/12/2026 14397 444444 60,00 (-)
Pix - Enviado
04/12 09:00 PROCESSADOCOMSUCESSO
LTDA
04/12/2026 13105 55555 99,90 (-) INTERNET EXEMPLO
TV EXEMPLO SERVIçOS
04/12/2026 13105 Saldo do dia 910,10 (+)
31/12/2026 S A L D O 910,10 (+)
00/00/0000 0,00 (+)''';
    expect(eExtratoBB(texto), isTrue);
    final e = lerBbPdf(texto);
    expect(e.banco, 'Banco do Brasil');
    expect(e.titular, 'Fulano de Tal Teste');
    expect(e.numero, '1234-5/67890-1');
    expect(e.saldo, 910.10);
    expect(e.transacoes.map((t) => '${t.data.day} ${t.descricao} ${t.valor}').toList(), [
      '2 Pagamento de Boleto SEGURADORA EXEMPLO SA -150.0',
      '2 Pagamento de Impostos DAS - SIMPLES NACIONAL -80.0',
      '3 Pix - Recebido CLIENTE INVENT 500.0',
      '3 Pix - Enviado Fulano de Tal Teste -200.0',
      '4 Pix - Enviado -60.0',
      '4 INTERNET EXEMPLO TV EXEMPLO SERVIçOS -99.9',
    ]);
    expect(double.parse((1000 + soma(e)).toStringAsFixed(2)), e.saldo);
  });
}

