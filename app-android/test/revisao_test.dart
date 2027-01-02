// Falhas apontadas na revisão de janeiro de 2027 (dados inventados), como tests/test_revisao.py.
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

void main() {
  test('conta já paga no mês não paga de novo', () async {
    final b = await novoBanco();
    final i = await cp.salvar(b, 'Curso', 215, DateTime(2027, 1, 5));
    await cp.pagar(b, i, '2027-01', DateTime(2027, 1, 4), 215, 'dinheiro');
    for (final forma in ['dinheiro', 'banco']) {
      await expectLater(cp.pagar(b, i, '2027-01', DateTime(2027, 1, 4), 215, forma), throwsStateError);
    }
    expect(await b.lancamentos(2027, 1, anoTodo: true), hasLength(1));
    await cp.desmarcar(b, i, '2027-01');
    expect(await b.lancamentos(2027, 1, anoTodo: true), isEmpty);
  });

  test('parcela em qualquer formato', () {
    for (final t in ['03/10', '3 de 10', '03-10', 'Parcela 3/10', ' 3 / 10 ']) {
      expect(lerParcela(t), (3, 10), reason: t);
    }
    for (final t in ['única', '10', '12/10', '0/10', '3/10/2027', '']) {
      expect(lerParcela(t), isNull, reason: t);
    }
  });
}
