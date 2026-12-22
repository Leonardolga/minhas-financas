import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/copia.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novo() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

void main() {
  test('cópia cifrada volta igual e senha errada não abre', () async {
    final a = await novo();
    final s = {for (final c in await a.categorias('saida')) c.nome: c.id};
    await a.salvarLancamento(Lancamento(
        data: DateTime(2026, 12, 1), descricao: 'Mercado', valor: 99.9, tipo: 'saida', categoriaId: s['Mercado']!));
    await a.salvarMeta(const Meta(nome: 'Viagem', alvo: 1000));
    final arquivo = await cifrar(await exportar(a.db), 'minha senha boa');
    expect(String.fromCharCodes(arquivo).contains('Mercado'), isFalse); // nada legível no arquivo
    await expectLater(decifrar(arquivo, 'outra'), throwsA(isA<SenhaErrada>()));

    final b = await novo();
    await restaurar(b.db, await decifrar(arquivo, 'minha senha boa'));
    expect((await b.lancamentos(2026, 12)).single.descricao, 'Mercado');
    expect((await b.metas()).single.nome, 'Viagem');
    expect((await b.regras()).length, (await a.regras()).length);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
