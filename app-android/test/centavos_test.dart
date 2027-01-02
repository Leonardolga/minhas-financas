// Dinheiro guardado em centavos inteiros (dados inventados), como tests/test_centavos.py.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/copia.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'esquema_v8.dart';
import 'revisao_test.dart' show novoBanco;

const dinheiro = {
  'lancamentos': ['valor'], 'faturas': ['total'], 'fatura_itens': ['valor'], 'previstos': ['valor'],
  'calculadora': ['valor'], 'metas': ['alvo', 'guardado'], 'contas': ['saldo'], 'orcamento': ['valor'],
  'orcamento_historico': ['valor'],
};

/// Um banco da versão anterior, com valores em REAL.
Future<Database> antigo(String caminho) async {
  final db = await databaseFactoryFfiNoIsolate.openDatabase(caminho, options: OpenDatabaseOptions(singleInstance: false));
  for (final s in esquemaV8) {
    await db.execute(s);
  }
  await db.insert('categorias', {'id': 1, 'nome': 'Lazer', 'tipo': 'saida'});
  await db.insert('contas', {'id': 1, 'nome': 'Banco Inventado', 'saldo': 1234.56, 'saldo_data': '2026-05-31'});
  var i = 0;
  for (final v in [0.1, 0.2, 19.99, 1000000.01, 0.30000000000000004]) {
    await db.insert('lancamentos',
        {'id': ++i, 'data': '2026-05-02', 'descricao': 'LOJA', 'valor': v, 'tipo': 'saida', 'categoria_id': 1});
  }
  await db.insert('faturas',
      {'id': 1, 'banco': 'Inventado', 'cartao': '0000', 'vencimento': '2026-05-10', 'emissao': '2026-05-03', 'total': 0});
  await db.insert('fatura_itens',
      {'fatura_id': 1, 'data': '2026-04-20', 'descricao': 'LOJA', 'valor': -50.5, 'categoria_id': 1});
  await db.insert('previstos', {'data': '2026-06-02', 'descricao': 'Presente', 'valor': 40.4, 'tipo': 'saida'});
  await db.insert('calculadora', {'tipo': 'conta', 'nome': 'Aluguel', 'valor': 900.9});
  await db.insert('metas', {'nome': 'Viagem', 'alvo': 1000.1, 'guardado': 50.05});
  await db.insert('orcamento', {'categoria_id': 1, 'valor': 300.3});
  await db.insert('orcamento_historico', {'categoria_id': 1, 'valor': 300.3});
  await db.execute("UPDATE alteracoes SET quando = '2026-05-01 10:00:00'");
  await db.setVersion(8);
  return db;
}

Future<Map<String, List<List<Object?>>>> valores(Database db) async => {
      for (final e in dinheiro.entries)
        e.key: [for (final l in await db.query(e.key, columns: e.value, orderBy: 'rowid')) [for (final c in e.value) l[c]]]
    };

Future<List<String>> marcas(Database db) async => [
      for (final l in await db.query('alteracoes')) '${l['tabela']} ${l['linha']} ${l['quando']}'
    ]..sort();

List<List<Object?>> arredondado(List<List<Object?>> l) => [
      for (final r in l) [for (final v in r) v == null ? null : ((v as num) * 100).round() / 100]
    ];

void main() {
  sqfliteFfiInit();

  test('banco antigo passa para centavos sem mudar valor nem a hora das alterações', () async {
    final pasta = Directory.systemTemp.createTempSync('centavos');
    final db = await antigo('${pasta.path}/financas.db');
    final antes = await valores(db), horas = await marcas(db);
    await paraCentavos(db);
    await paraCentavos(db); // repetir não muda nada
    final depois = await valores(db);
    for (final t in dinheiro.keys) {
      expect(depois[t], arredondado(antes[t]!), reason: t);
      for (final c in dinheiro[t]!) {
        final tipos = await db.rawQuery('SELECT DISTINCT typeof(${c}_centavos) AS t FROM $t');
        expect({for (final l in tipos) l['t']}.difference({'integer', 'null'}), isEmpty, reason: '$t.$c');
      }
    }
    expect(await marcas(db), horas);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    await db.close();
    pasta.deleteSync(recursive: true);
  });

  test('antes de mudar o formato fica uma cópia do banco, uma vez só e só para banco antigo', () async {
    final pasta = Directory.systemTemp.createTempSync('centavos');
    final caminho = '${pasta.path}/financas.db';
    Future<Database> abrir() =>
        databaseFactoryFfiNoIsolate.openDatabase(caminho, options: OpenDatabaseOptions(singleInstance: false));
    final copia = File('$caminho.antes-dos-centavos');
    await Banco.copiarAntesDosCentavos(caminho, abrir);
    expect(copia.existsSync(), isFalse, reason: 'instalação nova não tem o que copiar');
    await (await antigo(caminho)).close();
    await Banco.copiarAntesDosCentavos(caminho, abrir);
    final original = File(caminho).readAsBytesSync();
    expect(copia.readAsBytesSync(), original);
    final db = await abrir();
    await paraCentavos(db);
    await db.setVersion(9);
    await db.close();
    await Banco.copiarAntesDosCentavos(caminho, abrir);
    expect(copia.readAsBytesSync(), original, reason: 'a cópia de antes não é trocada depois');
    pasta.deleteSync(recursive: true);
  });

  test('tudo que se grava entra em centavos e a cópia continua em reais', () async {
    final b = await novoBanco();
    final cid = (await b.categorias('saida')).first.id;
    await b.salvarLancamento(
        Lancamento(data: DateTime(2026, 5, 2), descricao: 'Loja', valor: 0.1 + 0.2, tipo: 'saida', categoriaId: cid));
    var l = (await b.db.query('lancamentos')).single;
    expect((l['valor_centavos'], l['valor']), (30, 0.3));
    await b.definirOrcamento(cid, 300.3);
    expect((await b.db.query('orcamento')).single['valor_centavos'], 30030);
    expect((await b.db.query('orcamento_historico')).single['valor_centavos'], 30030);

    final copia = await exportar(b.db);
    expect((copia['lancamentos'] as List).single['valor'], 0.3);
    expect((copia['lancamentos'] as List).single.containsKey('valor_centavos'), isFalse);
    final outro = await novoBanco();
    await restaurar(outro.db, copia);
    expect((await outro.db.query('lancamentos')).single['valor_centavos'], 30);
    expect((await outro.db.query('orcamento')).single['valor_centavos'], 30030);
  });
}
