// Versão de teste para Windows: o banco abre, grava e fica criptografado no disco.
// Precisa do SQLite3 Multiple Ciphers (o workflow do Windows liga antes de rodar).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
}
