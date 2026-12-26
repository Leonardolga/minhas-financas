// Versão de teste para Windows: o banco abre, grava e fica criptografado no disco.
// Precisa do SQLite3 Multiple Ciphers (o workflow do Windows liga antes de rodar).
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> _reabrir(String arquivo) {
  Banco.esquecer(arquivo);
  return Banco.abrir(arquivo);
}

void main() {
  test('banco do computador é criptografado e reabre com a chave', () async {
    sqfliteFfiInit();
    final pasta = Directory.systemTemp.createTempSync('financas');
    final caminho = '${pasta.path}${Platform.pathSeparator}teste.db';
    Future<Database> abrir(String chave) => databaseFactoryFfi.openDatabase(caminho,
        options: OpenDatabaseOptions(
            version: 1,
            singleInstance: false,
            onConfigure: (db) => Banco.trancar(db, chave),
            onCreate: (db, _) => db.execute('CREATE TABLE t (nome TEXT)')));

    var db = await abrir('chave-um');
    await db.insert('t', {'nome': 'mercado inventado'});
    await db.close();

    final bytes = File(caminho).readAsBytesSync();
    expect(String.fromCharCodes(bytes.take(15)), isNot('SQLite format 3'));
    expect(String.fromCharCodes(bytes).contains('mercado inventado'), isFalse);

    db = await abrir('chave-um');
    expect((await db.query('t')).single['nome'], 'mercado inventado');
    await db.close();
    await expectLater(abrir('chave-errada').then((d) => d.query('t')), throwsA(anything));
  });

  test('backup de um dia: guarda, lista e volta os dados', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues({});
    sqfliteFfiInit();
    final pasta = Directory.systemTemp.createTempSync('financas-bkp');
    Banco.fabrica = databaseFactoryFfi;
    Banco.pasta = pasta.path;
    Banco.pastaBackups = '${pasta.path}${Platform.pathSeparator}backups';

    final b = await Banco.abrir('bkp.db');
    final cat = (await b.categorias('saida')).first.id;
    Future<void> lancar(String d) =>
        b.salvarLancamento(Lancamento(data: DateTime(2026, 3, 5), descricao: d, valor: 10, tipo: 'saida', categoriaId: cat));
    await lancar('antes da copia');
    await b.db.close();
    // "no dia seguinte": o app abre, copia o que havia e a pessoa muda os dados
    final outro = await _reabrir('bkp.db');
    final copias = Banco.backups('bkp.db');
    expect(copias, hasLength(1));
    await outro.salvarLancamento(
        Lancamento(data: DateTime(2026, 3, 6), descricao: 'depois', valor: 5, tipo: 'saida', categoriaId: cat));
    await outro.voltarBackup(copias.single.$2);
    expect([for (final l in await outro.lancamentos(2026, 3)) l.descricao], ['antes da copia']);
  });
}
