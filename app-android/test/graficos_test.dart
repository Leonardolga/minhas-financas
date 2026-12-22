import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/insights.dart';
import 'package:minhas_financas/perfis.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

void main() {
  test('cobranças para conferir: dobro, acima do normal e assinatura nova', () async {
    final b = await novoBanco();
    final c = {for (final x in await b.categorias('saida')) x.nome: x.id};
    Future<void> l(int m, int d, String desc, double v, String cat) => b.salvarLancamento(
        Lancamento(data: DateTime(2026, m, d), descricao: desc, valor: v, tipo: 'saida', categoriaId: c[cat]!));
    for (var m = 6; m <= 11; m++) {
      await l(m, 10, 'CONTA DE LUZ ENEL', 150, 'Moradia');
    }
    await l(12, 10, 'CONTA DE LUZ ENEL', 260, 'Moradia');
    await l(12, 3, 'LOJA X', 89.9, 'Compras');
    await l(12, 4, 'LOJA X', 89.9, 'Compras');
    await l(12, 5, 'NETFLIX', 55.9, 'Assinaturas');
    final cob = await cobrancasParaConferir(b, 2026, 12);
    expect(cob.map((x) => x.tipo), ['dobro', 'acima', 'nova']);
    expect(cob[1].texto, contains('73%'));
  });

  test('meses, variação, mapa de calor e ritmo', () async {
    final b = await novoBanco();
    final c = {for (final x in await b.categorias('saida')) x.nome: x.id};
    for (var m = 1; m <= 12; m++) {
      await b.salvarLancamento(Lancamento(
          data: DateTime(2026, m, 5), descricao: 'Aluguel', valor: 1000, tipo: 'saida', categoriaId: c['Moradia']!));
      await b.salvarLancamento(Lancamento(
          data: DateTime(2026, m, 6), descricao: 'Mercado', valor: m == 12 ? 600 : 300, tipo: 'saida',
          categoriaId: c['Mercado']!));
    }
    final ms = await mesesAte(b, 2026, 12, 3);
    expect(ms.last.saidas, 1600);
    expect(ms.last.fixas, 1000);
    expect(ms.last.diaADia, 600);
    expect(variacao(1600, 1300), closeTo(.2308, .001));
    expect(variacao(10, 0), isNull);
    final mapa = await mapaDeCalor(b, 2026, 12);
    expect(mapa.categorias.first, 'Moradia');
    expect(mapa.faixa('Mercado', 5), 2); // dezembro bem acima da média do mercado
    expect(mapa.faixa('Moradia', 5), 0);
    final (atual, media) = await ritmoDoMes(b, 2026, 12);
    expect(atual.length, 31);
    expect(atual.last, 1600);
    expect(media[30], 1300);
  });

  test('regras para compartilhar não levam PIX nem as do app', () async {
    final b = await novoBanco();
    final c = {for (final x in await b.categorias('saida')) x.nome: x.id};
    await b.aprenderRegra('PADARIA DO ZE 123', c['Alimentação'] ?? c.values.first);
    await b.aprenderRegra('PIX ENVIADO MARIA', c['Lazer']!);
    final r = await b.regrasParaCompartilhar();
    expect(r.map((x) => x['padrao']), ['PADARIA DO ZE']);
  });

  test('perfis sem cofre: padrão e nomes únicos', () async {
    expect(perfis.single.arquivo, 'financas.db');
  });
}
