// Contas a pagar mostra também as que se repetem e as anotadas (dados inventados).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;

import 'banco_test.dart' show novoBanco;

final hoje = DateTime(2026, 12, 26);

Lancamento l(DateTime d, String desc, double v) =>
    Lancamento(data: d, descricao: desc, valor: v, tipo: 'saida', categoriaId: 1, categoria: 'Moradia');

List<Lancamento> historico([int dia = 10]) => [for (final m in [8, 9, 10, 11]) l(DateTime(2026, m, dia), 'Aluguel Exemplo', 1200)];

Future<List<cp.AVir>> aVir(Banco b, int ano, int mes,
        {List<Lancamento>? lancs, List<(String, DateTime, double)> faturas = const []}) =>
    cp.aVir(b, ano, mes, hoje, lancs ?? historico(), faturas: faturas);

void main() {
  test('mês que vem: repetidas, anotadas e fatura, sem repetir as cadastradas', () async {
    final b = await novoBanco();
    await cp.salvar(b, 'Internet', 120, DateTime(2027, 1, 12));
    await b.salvarPrevisto(Previsto(data: DateTime(2027, 1, 3), descricao: 'Presente', valor: 100, tipo: 'saida'));
    final r = await aVir(b, 2027, 1, faturas: [('Fatura Teste', DateTime(2027, 1, 5), 300.0)]);
    expect([for (final x in r) (x.item.nome, x.item.valor, x.item.origem)],
        [('Presente', 100.0, 'anotado'), ('Fatura Teste', 300.0, 'fatura'), ('Aluguel Exemplo', 1200.0, 'todo mês')]);
  });

  test('mês de hoje mostra o que ainda falta; mês passado, nada', () async {
    final b = await novoBanco();
    final r = await aVir(b, 2026, 12, lancs: historico(28));
    expect([for (final x in r) (x.item.nome, x.vencimento)], [('Aluguel Exemplo', DateTime(2026, 12, 28))]);
    expect(await aVir(b, 2026, 12, lancs: [...historico(28), l(DateTime(2026, 12, 24), 'Aluguel Exemplo', 1200)]), isEmpty);
    expect(await aVir(b, 2026, 11), isEmpty);
  });

  test('assumir vira conta sem duplicar', () async {
    final b = await novoBanco();
    final id = await cp.assumir(b, (await aVir(b, 2027, 1)).first);
    expect([for (final o in await cp.doMes(b, 2027, 1, hoje)) o.conta.id], [id]);
    expect(await aVir(b, 2027, 1), isEmpty);
    expect(await aVir(b, 2027, 2), isEmpty);
    await b.salvarPrevisto(Previsto(data: DateTime(2027, 3, 3), descricao: 'Presente', valor: 100, tipo: 'saida'));
    await cp.assumir(b, (await aVir(b, 2027, 3, lancs: [])).single);
    expect(await b.previstos(), isEmpty);
    expect((await cp.doMes(b, 2027, 4, hoje)).length, 1);
  });
}
