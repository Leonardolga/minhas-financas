import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/insights.dart';
import 'package:minhas_financas/painel_dados.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

void main() {
  test('cobrança que se repete todo mês é conta fixa, como no computador', () async {
    final b = await novoBanco();
    final c = {for (final x in await b.categorias('saida')) x.nome: x.id};
    for (var m = 7; m <= 12; m++) {
      await b.salvarLancamento(Lancamento(
          data: DateTime(2026, m, 8), descricao: 'ACADEMIA EXEMPLO', valor: 90, tipo: 'saida', categoriaId: c['Lazer']!));
    }
    expect((await fixasDoMes(b, 2026, 12)).fixas, 90);
    expect((await mesesAte(b, 2026, 12, 3)).last.fixas, 90);
  });

  test('estorno repetido não é cobrança em dobro', () async {
    final b = await novoBanco();
    final s = {for (final x in await b.categorias('saida')) x.nome: x.id};
    final f = Fatura('Banco Exemplo', '1234', DateTime(2026, 12, 10), DateTime(2026, 12, 3), 30, 30, itens: [
      ItemFatura(DateTime(2026, 11, 12), 'Loja Exemplo', 100),
      ItemFatura(DateTime(2026, 11, 20), 'ESTORNO LOJA', -35),
      ItemFatura(DateTime(2026, 11, 20), 'ESTORNO LOJA', -35),
    ]);
    await b.salvarFatura(f, [s['Compras']!, s['Compras']!, s['Compras']!]);
    expect((await cobrancasParaConferir(b, 2026, 12)).where((x) => x.tipo == 'dobro'), isEmpty);
  });

  test('a comparação do Faltou segue o rótulo', () {
    expect(deltaSaldoTexto(-1291.68, -4730), '↓ -72,7%'); // faltou menos
    expect(deltaSaldoTexto(1200, 1000), '↑ +20,0%');
    expect(deltaSaldoTexto(-80, 1000), startsWith('↓ -R\$')); // virou falta: em reais
    expect(deltaSaldoTexto(10, 0), isNull);
  });
}
