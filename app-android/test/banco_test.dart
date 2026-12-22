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
  test('categorias e regras iniciais', () async {
    final b = await novoBanco();
    expect((await b.categorias('saida')).length, greaterThan(10));
    expect((await b.regras()).length, greaterThan(30));
  });

  test('sugere categoria pela descrição e aprende com "Lembrar"', () async {
    final b = await novoBanco();
    final cats = {for (final c in await b.categorias('saida')) c.nome: c.id};
    expect(await b.sugerirCategoria('Uber *viagem', 'saida'), cats['Transporte']);
    expect(await b.sugerirCategoria('Salão da Ana', 'saida'), isNull);
    final cab = await b.criarCategoria('cabeleireiro', 'saida');
    expect((await b.categorias('saida')).firstWhere((c) => c.id == cab).nome, 'Cabeleireiro');
    await b.aprenderRegra('Salão da Ana', cab);
    expect(await b.sugerirCategoria('salao da ana', 'saida'), cab);
    // lembrar de novo com outra categoria troca a regra
    await b.aprenderRegra('Salão da Ana', cats['Lazer']!);
    expect(await b.sugerirCategoria('Salão da Ana', 'saida'), cats['Lazer']);
  });

  test('lançamentos, busca e resumo do mês', () async {
    final b = await novoBanco();
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    final e = {for (final c in await b.categorias('entrada')) c.nome: c.id};
    Future<void> lanc(int dia, String d, double v, String tipo, int cat) => b.salvarLancamento(Lancamento(
        data: DateTime(2026, 12, dia), descricao: d, valor: v, tipo: tipo, categoriaId: cat));
    await lanc(5, 'Salário', 3000, 'entrada', e['Salário']!);
    await lanc(6, 'Mercado', 400.333, 'saida', s['Mercado']!);
    await lanc(7, 'Uber', 30, 'saida', s['Transporte']!);
    await lanc(8, 'Mercado 2', 100, 'saida', s['Mercado']!);
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 11, 30), descricao: 'Outro mês', valor: 50, tipo: 'saida', categoriaId: s['Lazer']!));

    final r = await b.resumo(2026, 12);
    expect(r.entradas, 3000);
    expect(r.saidas, closeTo(530.33, 0.001));
    expect(r.saidasPorCategoria.keys.first, 'Mercado');
    expect(r.quantidade, 4);
    expect((await b.lancamentos(2026, 12, busca: 'mercado')).length, 2);
    expect((await b.lancamentos(2026, 12, busca: 'transp')).length, 1); // busca também na categoria
    expect(await b.ultimoMesComDados(), (2026, 12));

    expect(() => b.excluirCategoria(s['Mercado']!), throwsArgumentError);
    expect(() => lanc(1, '', 10, 'saida', s['Mercado']!), throwsArgumentError);
    expect(() => lanc(1, 'x', 0, 'saida', s['Mercado']!), throwsArgumentError);
  });

  test('categoria repetida dá erro amigável', () async {
    final b = await novoBanco();
    expect(() => b.criarCategoria('mercado', 'saida'), throwsArgumentError);
    await b.criarCategoria('Mercado', 'entrada'); // mesmo nome em outro tipo pode
  });
}
