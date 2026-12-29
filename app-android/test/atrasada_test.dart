// Conta atrasada no calendário e pagamento reconhecido pelo extrato (como tests/test_atrasada.py).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final hoje = DateTime(2026, 12, 27);

Future<Banco> novo() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

Future<void> extrato(Banco b, DateTime d, String nome, double valor) async {
  final cat = (await b.categorias('saida')).firstWhere((c) => c.nome == 'Outras despesas').id;
  await b.salvarLancamento(Lancamento(data: d, descricao: nome, valor: valor, tipo: 'saida', categoriaId: cat));
  await b.db.update('lancamentos', {'origem': 'extrato'}, where: 'descricao = ?', whereArgs: [nome]);
}

Future<MesCalendario> cal(Banco b) async => diasDoMes(
    await b.lancamentosEntre(DateTime(2026), DateTime(2027, 12)), 2026, 12, await b.contas(),
    hoje: hoje, previstos: await cp.previstos(b, 2026, 12, hoje));

Future<List<cp.Ocorrencia>> doMes(Banco b) => cp.doMes(b, 2026, 12, hoje);

void main() {
  test('atrasada aparece hoje e, paga, o gasto vai para o dia do pagamento', () async {
    final b = await novo();
    final i = await cp.salvar(b, 'Internet', 100, DateTime(2026, 12, 20), vezes: 1);
    var c = await cal(b);
    expect(c.dias[26].atrasadas.single.atrasadaDesde, DateTime(2026, 12, 20));
    final antes = c.saldoPrevistoFim;
    await cp.pagar(b, i, '2026-12', DateTime(2026, 12, 26), 105, 'banco');
    c = await cal(b);
    expect(c.dias[26].atrasadas, isEmpty);
    expect([for (final p in c.dias[25].pagas) p.valor], [105]);
    expect((c.dias[25].saidas, c.dias[27].saidas), (105, 0));
    expect(c.saldoPrevistoFim, antes - 5);
  });

  test('extrato com o mesmo nome marca sozinho; "Não é essa" desfaz e não volta', () async {
    final b = await novo();
    await cp.salvar(b, 'Luz Enel', 200, DateTime(2026, 12, 20), vezes: 1);
    await extrato(b, DateTime(2026, 12, 22), 'Pix Enel Distribuicao', 204);
    final feitas = await cp.marcarPeloExtrato(b, hoje);
    expect([for (final x in feitas) (x.nome, x.valor, x.antes)], [('Luz Enel', 204, null)]);
    expect((await doMes(b)).single.paga!.data, DateTime(2026, 12, 22));
    await cp.desfazerAutomatico(b, (await cp.novidades(b)).single);
    expect((await doMes(b)).single.paga, isNull);
    expect(await cp.marcarPeloExtrato(b, hoje), isEmpty);
    expect(await cp.sugestoes(b, hoje), isEmpty);
  });

  test('palavra genérica ou dois pagamentos: pergunta em vez de marcar', () async {
    final b = await novo();
    await cp.salvar(b, 'Conta de luz', 200, DateTime(2026, 12, 20), vezes: 1);
    await extrato(b, DateTime(2026, 12, 22), 'Pix Maria Conta', 200);
    await cp.salvar(b, 'Luz Enel', 90, DateTime(2026, 12, 10), vezes: 1);
    await extrato(b, DateTime(2026, 12, 9), 'Pix Enel', 90);
    await extrato(b, DateTime(2026, 12, 11), 'Enel boleto', 90);
    expect(await cp.marcarPeloExtrato(b, hoje), isEmpty);
    expect(await cp.sugestoes(b, hoje), hasLength(2));
  });

  test('duas parcelas e um pagamento: a mais antiga, com a outra como opção', () async {
    final b = await novo();
    await cp.salvar(b, 'Escola Saber', 300, DateTime(2026, 11, 28));
    await extrato(b, DateTime(2026, 12, 20), 'Boleto Escola Saber', 300);
    final h = DateTime(2026, 12, 29);
    expect(await cp.marcarPeloExtrato(b, h), isEmpty);
    final s = (await cp.sugestoes(b, h)).single;
    expect(s.conta.mes, '2026-11');
    expect([for (final o in s.opcoes) o.mes], ['2026-11', '2026-12']);
  });

  test('marcada antes segue o extrato; sem aparecer nele, avisa', () async {
    final b = await novo();
    final i = await cp.salvar(b, 'Luz Enel', 200, DateTime(2026, 12, 20), vezes: 1);
    final j = await cp.salvar(b, 'Curso Ingles', 80, DateTime(2026, 12, 10), vezes: 1);
    await cp.pagar(b, i, '2026-12', DateTime(2026, 12, 20), 200, 'banco');
    await cp.pagar(b, j, '2026-12', DateTime(2026, 12, 10), 80, 'banco');
    await extrato(b, DateTime(2026, 12, 22), 'Pix Enel', 203);
    await cp.marcarPeloExtrato(b, hoje);
    final aviso = (await cp.novidades(b)).single;
    expect((aviso.antes!['data'], aviso.valor), ('2026-12-20', 203));
    await cp.visto(b, aviso);
    expect(await cp.novidades(b), isEmpty);
    final falta = (await cp.semExtrato(b, hoje)).single;
    expect(falta.nome, 'Curso Ingles');
    await cp.pagueiPorFora(b, falta);
    expect(await cp.semExtrato(b, hoje), isEmpty);
  });
}
