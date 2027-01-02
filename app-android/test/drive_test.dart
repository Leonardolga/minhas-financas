import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/drive.dart';
import 'package:minhas_financas/estado.dart';
import 'package:minhas_financas/sincronia.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class DriveDeMentira implements Nuvem {
  final arquivos = <String, (int, Uint8List)>{};
  bool falhar = false;

  @override
  Future<List<Achado>> listar([String? nome]) async => [
        for (final a in arquivos.entries)
          if (nome == null || a.key == nome) (id: a.key, nome: a.key, versao: '${a.value.$1}')
      ];
  @override
  Future<Uint8List> baixar(String id) async => arquivos[id]!.$2;
  @override
  Future<void> criar(String nome, Uint8List c) async {
    if (falhar) throw const FalhaSinc('sem internet');
    arquivos[nome] = (1, c);
  }

  @override
  Future<void> atualizar(String id, Uint8List c) async {
    if (falhar) throw const FalhaSinc('sem internet');
    arquivos[id] = (arquivos[id]!.$1 + 1, c);
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('o automático envia o que mudou e não perde nada quando o envio falha', () async {
    final drive = DriveDeMentira();
    // o banco em memória não tem pasta: a cópia de antes de sincronizar cairia na pasta do projeto
    addTearDown(() {
      final copia = File(':memory:.antes-sinc');
      if (copia.existsSync()) copia.deleteSync();
    });
    Future<SincroniaAutomatica> aparelho() async {
      final b = await Banco.paraTeste(await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false)));
      await b.definirConfig('sinc_google', '1');
      await b.definirConfig('sinc_senha', 'senha-teste');
      await b.definirConfig('sinc_arquivo', nomeDoArquivo('Bia'));
      return SincroniaAutomatica(Estado(b), nuvem: () async => drive);
    }

    final a = await aparelho(), c = await aparelho();
    Future<int> quantos(SincroniaAutomatica s) async => (await s.estado.banco.db.query('metas')).length;
    await a.estado.banco.db.insert('metas', emCentavos('metas', {'nome': 'Viagem inventada', 'alvo': 100}));
    drive.falhar = true;
    await a.agora();
    expect(a.erro, 'sem internet');
    expect(await pendente(a.estado.banco.db), true);
    drive.falhar = false;
    await a.agora();
    expect(a.erro, '');
    expect(await pendente(a.estado.banco.db), false);
    await c.agora();
    expect(c.erro, '');
    expect(await quantos(c), 1);
    await c.estado.banco.db.delete('metas');
    expect(await pendente(c.estado.banco.db), true);
    await c.agora();
    await a.agora();
    expect(await quantos(a), 0);
    // rodada sem novidade não apaga a cópia; desfazer traz de volta e desliga
    await a.agora();
    expect(await a.quandoDesfazer(), isNotNull);
    await a.desfazer();
    expect(await quantos(a), 1);
    expect(await a.ligada(), false);
    expect(await a.quandoDesfazer(), isNull);
  });
}
