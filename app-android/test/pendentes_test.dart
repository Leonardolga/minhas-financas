import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('agrupa, categoriza, aprende e desfaz', () async {
    sqfliteFfiInit();
    final b = await Banco.paraTeste(await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false)));
    final cats = {for (final c in await b.categorias('saida')) c.nome: c.id};
    for (final (dia, desc) in [(1, 'QUIOSQUE INVENTADO'), (2, 'QUIOSQUE INVENTADO'), (3, 'ATELIER DE MENTIRA')]) {
      await b.salvarLancamento(Lancamento(
          data: DateTime(2026, 5, dia), descricao: desc, valor: 10, tipo: 'saida', categoriaId: cats['Outras despesas']!));
    }
    final g = await b.pendentes();
    expect(g.map((x) => x.vezes).toList(), [2, 1]);
    final feito = await b.categorizarPendente(g.first, cats['Lazer']!);
    expect((await b.pendentes()).length, 1);
    expect(await b.categoriaPara('QUIOSQUE INVENTADO', 'saida'), cats['Lazer']);
    await b.desfazerPendente(feito);
    expect((await b.pendentes()).map((x) => x.vezes).toList(), [2, 1]);

    // a frequência escolhida vai para os lançamentos e o desfazer volta
    Future<List<Object?>> marcas() async => [for (final r in await b.db.query('lancamentos', orderBy: 'id')) r['fixa']];
    final marcado = await b.categorizarPendente((await b.pendentes()).first, cats['Lazer']!, fixa: 0);
    expect(await marcas(), [0, 0, null]);
    await b.desfazerPendente(marcado);
    expect(await marcas(), [null, null, null]);

    // num grupo, só a compra escolhida ganha a marca
    final grupo = (await b.pendentes()).first;
    final compras = await b.comprasDoGrupo(grupo);
    await b.categorizarPendente(grupo, cats['Lazer']!, porId: {compras.first.$1: 2});
    expect(await marcas(), [null, 2, null]);
  });
}
