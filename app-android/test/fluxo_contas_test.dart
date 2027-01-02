// Pagar, desfazer, editar e apagar: o resto do app tem que acompanhar (como tests/test_fluxo_contas.py).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final hoje = DateTime(2026, 12, 27);

Future<int> cat(Banco b, String nome, [String tipo = 'saida']) async =>
    (await b.categorias(tipo)).firstWhere((c) => c.nome == nome).id;

Future<Banco> novo() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  final b = await Banco.paraTeste(db);
  await b.salvarLancamento(Lancamento(
      data: DateTime(2026, 12, 1), descricao: 'Salário', valor: 3000, tipo: 'entrada',
      categoriaId: await cat(b, 'Salário', 'entrada')));
  return b;
}

Future<List<Lancamento>> todos(Banco b) => b.lancamentosEntre(DateTime(2026), DateTime(2027, 12));
Future<List<Lancamento>> saidas(Banco b) async => [for (final l in await todos(b)) if (l.tipo == 'saida') l];
Future<cp.Pagamento?> paga(Banco b) async => (await cp.doMes(b, 2026, 12, hoje)).first.paga;

Future<Lancamento> doExtrato(Banco b, DateTime dia, String nome, double valor) async {
  await b.db.insert('lancamentos', emCentavos('lancamentos', {
    'data': dia.toIso8601String().substring(0, 10), 'descricao': nome, 'valor': valor, 'tipo': 'saida',
    'categoria_id': await cat(b, 'Outras despesas'), 'origem': 'extrato'
  }));
  return (await saidas(b)).firstWhere((l) => l.descricao == nome);
}

Lancamento mudado(Lancamento l, {DateTime? data, String? nome, double? valor, String? tipo, int? categoria}) =>
    Lancamento(
        id: l.id, data: data ?? l.data, descricao: nome ?? l.descricao, valor: valor ?? l.valor,
        tipo: tipo ?? l.tipo, categoriaId: categoria ?? l.categoriaId);

Future<double> previsto(Banco b) async => diasDoMes(await todos(b), 2026, 12, await b.contas(),
        hoje: hoje, previstos: await cp.previstos(b, 2026, 12, hoje))
    .saldoPrevistoFim;

void main() {
  test('editar o gasto em dinheiro acompanha a conta', () async {
    final b = await novo();
    final i = await cp.salvar(b, 'Internet', 100, DateTime(2026, 12, 28));
    await cp.pagar(b, i, '2026-12', hoje, 100, 'dinheiro');
    await b.salvarLancamento(
        mudado((await saidas(b)).single, data: DateTime(2026, 12, 26), nome: 'Internet casa', valor: 120));
    expect([(await paga(b))!.valor, (await paga(b))!.data], [120, DateTime(2026, 12, 26)]);
    await cp.desmarcar(b, i, '2026-12');
    expect(await saidas(b), isEmpty);
    expect(await paga(b), isNull);
  });

  test('gasto que virou entrada solta a conta', () async {
    final b = await novo();
    final i = await cp.salvar(b, 'Internet', 100, DateTime(2026, 12, 28));
    await cp.pagar(b, i, '2026-12', hoje, 100, 'dinheiro');
    await b.salvarLancamento(
        mudado((await saidas(b)).single, tipo: 'entrada', categoria: await cat(b, 'Salário', 'entrada')));
    expect(await paga(b), isNull);
  });

  test('lançamento do extrato: editar mantém paga, apagar solta', () async {
    final b = await novo();
    await cp.salvar(b, 'Água', 80, DateTime(2026, 12, 20));
    final l = await doExtrato(b, DateTime(2026, 12, 20), 'Sabesp Agua', 80);
    await cp.confirmar(b, (await cp.sugestoes(b, hoje)).first);
    await b.salvarLancamento(mudado(l, nome: 'Água de casa'));
    expect((await paga(b))!.forma, 'banco');
    expect(await cp.sugestoes(b, hoje), isEmpty);
    await b.excluirLancamento(l.id!);
    expect(await paga(b), isNull);
  });

  test('paga no banco continua no saldo previsto até o extrato chegar', () async {
    final b = await novo();
    final i = await cp.salvar(b, 'Luz', 200, DateTime(2026, 12, 28));
    expect(await previsto(b), 2800);
    await cp.pagar(b, i, '2026-12', hoje, 190, 'banco');
    expect(await previsto(b), 2810);
    final p = (await cp.previstos(b, 2026, 12, hoje)).single;
    expect([p.paga, p.valor, p.descricao.contains('falta no extrato')], [false, 190, true]);
    await doExtrato(b, hoje, 'Conta de luz', 190);
    await cp.confirmar(b, (await cp.sugestoes(b, hoje)).first);
    expect(await previsto(b), 2810);
    expect((await cp.previstos(b, 2026, 12, hoje)).single.paga, isTrue);
  });

  test('extrato que já passou do pagamento não conta de novo', () async {
    final b = await novo();
    final i = await cp.salvar(b, 'Luz', 200, DateTime(2026, 12, 28));
    await cp.pagar(b, i, '2026-12', DateTime(2026, 12, 10), 200, 'banco');
    await doExtrato(b, DateTime(2026, 12, 15), 'Mercado', 50);
    expect(await previsto(b), 2950);
  });
}
