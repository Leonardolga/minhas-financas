import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('trocar a categoria leva os iguais, menos as exceções', () async {
    sqfliteFfiInit();
    final b = await Banco.paraTeste(await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false)));
    final c = {for (final x in await b.categorias('saida')) x.nome: x.id};
    Future<void> novo(String d, String cat, int mes) => b.salvarLancamento(
        Lancamento(data: DateTime(2026, mes, 5), descricao: d, valor: 10, tipo: 'saida', categoriaId: c[cat]!));
    await novo('LOJA EXEMPLO 01/10', 'Compras', 9);
    await novo('LOJA EXEMPLO 02/10', 'Outras despesas', 10);
    await novo('LOJA EXEMPLO 03/10', 'Lazer', 11);
    Future<List<String>> cats() async => [
          for (var m = 9; m <= 11; m++) (await b.lancamentos(2026, m)).single.categoria
        ];

    await b.mudarIguais('LOJA EXEMPLO 04/10', 'saida', c['Compras']!, c['Mercado']!);
    expect(await cats(), ['Mercado', 'Mercado', 'Lazer']);
    await b.desfazerIguais(List.of(b.iguaisFeitos));
    expect(await cats(), ['Compras', 'Outras despesas', 'Lazer']);
  });
}
