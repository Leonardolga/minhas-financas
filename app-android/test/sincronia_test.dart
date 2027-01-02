import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/copia.dart';
import 'package:minhas_financas/sincronia.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novo() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

const senha = 'senha-teste';

Future<List<String>> tudo(Banco b) async =>
    [for (final l in await b.lancamentos(2026, 5)) '${l.descricao} ${l.valor} ${l.categoria}']..sort();

void main() {
  test('celular restaurado do computador não vê diferença no arquivo do computador', () async {
    final b = await novo();
    await restaurar(b.db, await decifrar(File('test/amostras/sinc_levar.mfbk').readAsBytesSync(), senha));
    final antes = await tudo(b);
    final (_, r) = await sincronizar(b.db, File('test/amostras/sinc_pc.mfsync').readAsBytesSync(), senha);
    expect(r.recebido.texto, 'nada');
    expect(r.enviado.texto, 'nada');
    expect(await tudo(b), antes);
  });

  test('celular vazio recebe o que o computador mandou', () async {
    final b = await novo();
    final (_, r) = await sincronizar(b.db, File('test/amostras/sinc_pc.mfsync').readAsBytesSync(), senha);
    expect(r.recebido.novos, 5);
    expect((await tudo(b)).length, 4);
    expect((await b.metas()).single.nome, 'Viagem inventada');
  });

  test('restaurar uma cópia não é desfeito pela sincronização', () async {
    final b = await novo();
    final cat = (await b.categorias('saida')).first.id;
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 5, 2), descricao: 'CINEMA', valor: 10, tipo: 'saida', categoriaId: cat));
    var (arq, _) = await sincronizar(b.db, null, senha);
    final copia = await exportar(b.db);
    await b.db.delete('lancamentos');
    (arq, _) = await sincronizar(b.db, arq, senha);
    await restaurar(b.db, copia);
    (arq, _) = await sincronizar(b.db, arq, senha);
    expect((await tudo(b)).length, 1);
  });

  test('nomes juntos à mão vão junto na sincronização, como no computador', () async {
    final a = await novo(), b = await novo();
    await a.juntarNomes('ALFA', 'ALFA LTDA');
    final (arq, _) = await sincronizar(a.db, null, senha);
    await sincronizar(b.db, arq, senha);
    expect(await b.config('nomes_juntos'), await a.config('nomes_juntos'));
  });

  test('orçamento de cada mês vai junto na sincronização', () async {
    final a = await novo(), b = await novo();
    final cat = (await a.categorias('saida')).first.id;
    await a.definirOrcamento(cat, 100, ano: 2026, mes: 10);
    await a.definirOrcamento(cat, 200, ano: 2026, mes: 11);
    var (arq, _) = await sincronizar(a.db, null, senha);
    (arq, _) = await sincronizar(b.db, arq, senha);
    expect((await b.valoresDoOrcamento('2026-10'))[cat], 100);
    expect((await b.valoresDoOrcamento('2026-12'))[cat], 200);
  });

  test('dia e grupo da calculadora vão junto, como no computador', () async {
    final a = await novo(), b = await novo();
    await a.db.insert('calculadora', emCentavos('calculadora', {'tipo': 'conta', 'nome': 'Aluguel', 'valor': 900, 'dia': 5}));
    await a.db.insert('calculadora', emCentavos('calculadora', {'tipo': 'extra', 'nome': 'Reserva', 'valor': 100, 'grupo': 'Gasto extra'}));
    var (arq, _) = await sincronizar(a.db, null, senha);
    (arq, _) = await sincronizar(b.db, arq, senha);
    Future<List<String>> calc(Banco x) async =>
        [for (final r in await x.db.query('calculadora', orderBy: 'nome')) '${r['nome']} ${r['dia']} ${r['grupo']}'];
    expect(await calc(b), ['Aluguel 5 null', 'Reserva null Gasto extra']);
    await b.db.update('calculadora', {'dia': null}, where: "nome = 'Aluguel'");
    (arq, _) = await sincronizar(b.db, arq, senha);
    await sincronizar(a.db, arq, senha);
    expect(await calc(a), ['Aluguel null null', 'Reserva null Gasto extra']);
  });

  test('a mesma conta com nomes diferentes não duplica', () async {
    Future<Banco> aparelho(String conta, String? numero) async {
      final b = await novo();
      final id = await b.salvarConta(Conta(nome: conta, banco: 'Itaú', numero: numero ?? ''));
      await b.salvarLancamento(Lancamento(
          data: DateTime(2026, 5, 2),
          descricao: 'CINEMA',
          valor: 10,
          tipo: 'saida',
          contaId: id,
          categoriaId: (await b.categorias('saida')).first.id));
      return b;
    }

    final a = await aparelho('Itaú Ana', '111'), b = await aparelho('Itau', null);
    var (arq, _) = await sincronizar(a.db, null, senha);
    (arq, _) = await sincronizar(b.db, arq, senha);
    (arq, _) = await sincronizar(a.db, arq, senha);
    for (final x in [a, b]) {
      expect((await tudo(x)).length, 1);
      expect([for (final c in await x.contas()) c.nome], ['Itaú Ana']);
    }
  });

  test('novidades, mudanças e exclusões passam de um para o outro', () async {
    final a = await novo(), b = await novo();
    Future<void> lancar(Banco x, String desc) async => x.salvarLancamento(Lancamento(
        data: DateTime(2026, 5, 2),
        descricao: desc,
        valor: 10,
        tipo: 'saida',
        categoriaId: (await x.categorias('saida')).first.id));
    await lancar(a, 'CINEMA');
    var (arq, _) = await sincronizar(a.db, null, senha);
    await lancar(b, 'LIVRO');
    (arq, _) = await sincronizar(b.db, arq, senha);
    (arq, _) = await sincronizar(a.db, arq, senha);
    expect(await tudo(a), await tudo(b));
    expect((await tudo(a)).length, 2);
    await a.db.delete('lancamentos', where: "descricao = 'CINEMA'");
    (arq, _) = await sincronizar(a.db, arq, senha);
    final (_, r) = await sincronizar(b.db, arq, senha);
    expect(r.recebido.apagados, 1);
    expect(await tudo(a), await tudo(b));
    await expectLater(sincronizar(b.db, arq, 'outra-senha'), throwsA(isA<SenhaErrada>()));
  });
}
