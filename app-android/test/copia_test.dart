import 'dart:io';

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

  // do_computador.mfbk: arquivo "Levar para o celular" gerado pelo app do PC (perfil inventado Bia).
  test('restaura o arquivo vindo do computador', () async {
    final b = await novo();
    final dados = await decifrar(File('test/amostras/do_computador.mfbk').readAsBytesSync(), 'senha-teste');
    await restaurar(b.db, dados);
    final ls = await b.lancamentos(2026, 1, anoTodo: true);
    expect(ls, isNotEmpty);
    expect(ls.every((l) => l.categoria.isNotEmpty), isTrue);
    expect((await b.faturas()).length, 16);
    expect((await b.metas()).length, 2);
    expect((await b.categorias()).where((c) => c.interna).length, 4);
    expect((await b.contas()).length, 1);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
