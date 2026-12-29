// O mesmo que tests/test_orcamento_mes.py: valor por mês, gastos da categoria, renomear.
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

void main() {
  late Banco b;
  late Map<String, int> cats;
  setUp(() async {
    b = await novoBanco();
    cats = {for (final c in await b.categorias('saida')) c.nome: c.id};
  });
  Future<double?> valor(int mes, [String nome = 'Lazer']) async =>
      (await b.valoresDoOrcamento('2026-${'$mes'.padLeft(2, '0')}'))[cats[nome]];
  Future<void> definir(double v, int mes, {bool soEste = false}) =>
      b.definirOrcamento(cats['Lazer']!, v, ano: 2026, mes: mes, soEste: soEste);

  test('o primeiro valor vale para todos os meses; a mudança vale do mês em diante', () async {
    await definir(100, 10);
    expect(await valor(1), 100);
    await definir(200, 11);
    expect([await valor(10), await valor(11), await valor(12)], [100, 200, 200]);
    await definir(50, 12, soEste: true);
    expect([await valor(11), await valor(12)], [200, 50]);
    expect((await b.valoresDoOrcamento('2027-01'))[cats['Lazer']], 200);
    await definir(0, 11);
    expect([await valor(10), await valor(11), await valor(12)], [100, null, 50]);
    final linha = (await b.orcamento(2026, 10)).firstWhere((l) => l.categoria.nome == 'Lazer');
    expect(linha.orcado, 100);
  });

  test('renomear a categoria leva os valores de cada mês', () async {
    await definir(100, 10);
    await definir(200, 11);
    await b.renomearCategoria(cats['Lazer']!, 'Passeios');
    expect((await b.valoresDoOrcamento('2026-12'))[cats['Lazer']], 200);
  });

  test('gastos do mês: diz a origem, só o anotado à mão pode apagar, e simular não muda nada', () async {
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 11, 5), descricao: 'CINEMA LUA', valor: 30, tipo: 'saida', categoriaId: cats['Lazer']!));
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 10, 5), descricao: 'CINEMA LUA', valor: 30, tipo: 'saida', categoriaId: cats['Lazer']!));
    final g = (await b.gastosDoMes(2026, 11)).single;
    expect((g.origem, g.podeApagar, g.doCartao), ('À mão', true, false));
    expect(await b.mudarIguais('CINEMA LUA', 'saida', cats['Lazer']!, cats['Alimentação']!, simular: true), 2);
    expect((await b.gastosDoMes(2026, 10)).single.categoriaId, cats['Lazer']);
  });
}
