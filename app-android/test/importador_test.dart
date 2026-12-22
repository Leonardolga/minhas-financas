import 'dart:io';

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
}
