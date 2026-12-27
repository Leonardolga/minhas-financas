// Avisar antes de contar em dobro (dados inventados), igual ao tests/test_dobro.py do computador.
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/faturas.dart';

import 'banco_test.dart' show novoBanco;

const compras = [(5, 'MERCADO MODELO', 100.0), (20, 'LOJA MODELO', 50.0)];

Fatura fatura(DateTime venc, String cartao, [List<ItemFatura>? itens]) {
  final lista = itens ?? [for (final (d, n, v) in compras) ItemFatura(DateTime(2026, 11, d), n, v)];
  final total = lista.fold<double>(0, (a, i) => a + i.valor);
  return Fatura('Nubank', cartao, venc, venc, total, total, itens: lista);
}

Future<Map<String, int>> cats(Banco b) async => {for (final c in await b.categorias('saida')) c.nome: c.id};

Future<void> aluguel(Banco b, int dia, List<int> mesesDe) async {
  final s = await cats(b);
  for (final m in mesesDe) {
    await b.salvarLancamento(Lancamento(data: DateTime(2026, m, dia), descricao: 'PIX TRANSF JOAO MODELO',
        valor: 800, tipo: 'saida', categoriaId: s['Outras despesas']!));
  }
}

void main() {
  test('mesma fatura em outro formato é percebida e pode substituir', () async {
    final b = await novoBanco();
    final s = await cats(b);
    await b.salvarFatura(fatura(DateTime(2026, 12, 1), '1111'), [s['Mercado']!, s['Mercado']!]);
    final csv = fatura(DateTime(2026, 11, 27), '');
    final ja = await b.faturasParecidas(csv);
    expect(ja.single.cartao, '1111');
    await b.salvarFatura(csv, [s['Mercado']!, s['Mercado']!], substituir: [ja.single.id]);
    expect((await b.faturas()).single.vencimento, DateTime(2026, 11, 27));
  });

  test('a fatura do mês seguinte e a de mesma chave não são avisadas', () async {
    final b = await novoBanco();
    final s = await cats(b);
    final antes = [ItemFatura(DateTime(2026, 10, 5), 'GELADEIRA', 200, parcela: '02/10'),
        ItemFatura(DateTime(2026, 11, 5), 'STREAMING', 30)];
    await b.salvarFatura(fatura(DateTime(2026, 12, 1), '1111', antes), [s['Casa'] ?? s['Mercado']!, s['Mercado']!]);
    final seguinte = fatura(DateTime(2027, 1, 1), '1111', [
      ItemFatura(DateTime(2026, 10, 5), 'GELADEIRA', 200, parcela: '03/10'),
      ItemFatura(DateTime(2026, 12, 5), 'STREAMING', 30)
    ]);
    expect(await b.faturasParecidas(seguinte), isEmpty);
    expect(await b.faturasParecidas(fatura(DateTime(2026, 12, 1), '1111', antes)), isEmpty);
  });

  test('faturas guardadas quase iguais aparecem para conferir', () async {
    final b = await novoBanco();
    final s = await cats(b);
    await b.salvarFatura(fatura(DateTime(2026, 12, 1), '1111'), [s['Mercado']!, s['Mercado']!]);
    await b.salvarFatura(fatura(DateTime(2026, 11, 27), ''), [s['Mercado']!, s['Mercado']!]);
    final par = (await b.faturasRepetidas()).single;
    await b.naoSaoFaturasRepetidas([par.$1.id, par.$2.id]);
    expect(await b.faturasRepetidas(), isEmpty);
  });

  test('compra anotada à mão é achada, e anotar o que já veio é avisado', () async {
    final b = await novoBanco();
    final s = await cats(b);
    await b.salvarLancamento(Lancamento(data: DateTime(2026, 11, 6), descricao: 'Feira', valor: 100,
        tipo: 'saida', categoriaId: s['Mercado']!));
    final f = fatura(DateTime(2026, 12, 1), '1111');
    final achados = await b.anotadosNaFatura(f.itens);
    expect(achados.keys, [0]);
    expect(achados[0]!.categoriaId, s['Mercado']);
    await b.salvarFatura(f, [s['Mercado']!, s['Mercado']!]);
    final ja = await b.jaLancado(DateTime(2026, 11, 7), 100, 'saida');
    expect([for (final x in ja) x.onde], ['fatura']);
    expect(await b.jaLancado(DateTime(2026, 11, 30), 100, 'saida'), isEmpty);
    expect(await b.jaLancado(DateTime(2026, 11, 5), 100, 'entrada'), isEmpty);
  });

  test('mês futuro: o anotado com outro nome conta uma vez, e dá para separar', () async {
    final b = await novoBanco();
    await aluguel(b, 5, [9, 10, 11, 12]);
    await b.salvarPrevisto(Previsto(data: DateTime(2027, 1, 6), descricao: 'Aluguel casa', valor: 800, tipo: 'saida'));
    Future<MesFuturo> futuro() async => mesFuturo(await b.lancamentosEntre(DateTime(1900), DateTime(2200)), 2027, 1,
        DateTime(2026, 12, 27), categoriasFixas: await b.categoriasFixas(), previstos: await b.previstos())!;
    var r = await futuro();
    expect([for (final x in r.contas) (x.nome, x.valor)], [('Aluguel casa', 800.0)]);
    expect(r.juntadas.single.nome, 'Aluguel casa');
    await b.separarPrevisto(r.juntadas.single.id!);
    r = await futuro();
    expect([for (final x in r.contas) x.valor], [800.0, 800.0]);
  });

  test('falta pagar: o anotado com outro nome conta uma vez', () async {
    final b = await novoBanco();
    await aluguel(b, 20, [8, 9, 10, 11]);
    await b.salvarPrevisto(Previsto(data: DateTime(2026, 12, 21), descricao: 'Aluguel casa', valor: 800, tipo: 'saida'));
    final r = faltaPagar(await b.lancamentosEntre(DateTime(1900), DateTime(2200)), 2026, 12, DateTime(2026, 12, 2),
        categoriasFixas: await b.categoriasFixas(), previstos: await b.previstos())!;
    expect([for (final i in r.itens) i.nome], ['Aluguel casa']);
    expect(r.juntadas.single.nome, 'Aluguel casa');
  });
}
