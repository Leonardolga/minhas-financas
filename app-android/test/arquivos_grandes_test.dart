// Arquivos do tamanho dos de verdade (inventados, gerados por tests/arquivos_grandes.py do computador):
// um ano de extrato em cada formato (~1.700 lançamentos) e faturas de 4 cartões em várias páginas.
// Os mesmos arquivos e o mesmo esperado.json do computador: celular e PC têm de ler igual.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/importador.dart';

double r2(double v) => (v * 100).roundToDouble() / 100;
String ymd(DateTime d) => d.toIso8601String().substring(0, 10);

void main() {
  const pasta = 'test/amostras/grandes';
  final esperado = jsonDecode(File('$pasta/esperado.json').readAsStringSync()) as Map<String, dynamic>;
  for (final MapEntry(key: nome, value: e) in esperado.entries) {
    final bytes = File('$pasta/$nome').readAsBytesSync();
    if (e['tipo'] == 'extrato') {
      test('extrato grande $nome', () async {
        final relogio = Stopwatch()..start();
        final ex = await lerExtrato(nome, bytes);
        expect(relogio.elapsed.inSeconds, lessThan(30));
        expect(ex.banco, e['banco']);
        expect(ex.transacoes.length, e['n']);
        expect(r2(ex.transacoes.where((t) => t.valor > 0).fold(0.0, (a, t) => a + t.valor)), e['entradas']);
        expect(r2(ex.transacoes.where((t) => t.valor < 0).fold(0.0, (a, t) => a + t.valor)), e['saidas']);
        expect(ex.saldo, e['saldo']);
        expect(ymd(ex.transacoes.map((t) => t.data).reduce((a, b) => a.isAfter(b) ? a : b)), e['ultimo']);
        expect(chavesImportacao(ex.transacoes).toSet().length, e['n']);
      });
    } else {
      test('fatura longa $nome', () async {
        final relogio = Stopwatch()..start();
        final f = await lerFatura(bytes, nome);
        expect(relogio.elapsed.inSeconds, lessThan(30));
        expect(f.banco, e['banco']);
        expect(f.itens.length, e['n']);
        expect(f.somaItens, e['total']);
        expect(f.estranhas, isEmpty);
        if (e['por_cartao'] == true) {
          final partes = dividirPorCartao(f);
          expect({
            for (final p in partes) p.cartao: {'n': p.itens.length, 'total': r2(p.itens.fold(0.0, (a, i) => a + i.valor))}
          }, e['cartoes']);
          expect(r2(partes.fold(0.0, (a, p) => a + p.totalFatura)), f.totalFatura);
        }
      });
    }
  }

  test('extrato enviado como fatura avisa, e o contrário também', () async {
    expect(pareceExtrato('Extrato de conta\nSaldo do dia 10,00'), isTrue);
    expect(pareceFatura('Total da fatura R\$ 10,00'), isTrue);
    expect(pareceExtrato('Total da fatura\nSaldo do dia'), isFalse);
    for (final nome in ['inter.csv', 'c6.csv', 'nubank.csv', 'picpay.csv']) {
      await expectLater(lerFatura(File('$pasta/$nome').readAsBytesSync(), nome),
          throwsA(isA<FormatException>().having((e) => e.message, 'texto', avisoEhExtrato)));
    }
  });
}
