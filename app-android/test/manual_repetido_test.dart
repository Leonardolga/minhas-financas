import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/importador.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('lançado à mão é juntado ao do extrato, sem repetir', () async {
    sqfliteFfiInit();
    final b = await Banco.paraTeste(await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false)));
    final cat = (await b.categorias('saida')).first.id;
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 12, 9), descricao: 'feira', valor: 50, tipo: 'saida', categoriaId: cat));
    final t = Transacao(DateTime(2026, 12, 10), 'PIX FEIRA TESTE', -50);
    final achados = await b.parecidosManuais([(0, t)], null);
    expect(achados.keys, [0]);
    await b.juntarManual(achados[0]!.id, t, 'abc', 'Itaú', null);
    final l = (await b.lancamentos(2026, 12)).single;
    expect(l.descricao, 'PIX FEIRA TESTE');
    expect(await b.parecidosManuais([(0, t)], null), isEmpty);
  });
}
