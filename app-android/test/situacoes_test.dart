// Situações de erro que o programa precisa perceber (dados inventados), como tests/test_situacoes.py.
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/importador.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

Future<int> cat(Banco b, String nome, [String tipo = 'saida']) async =>
    (await b.categorias(tipo)).firstWhere((c) => c.nome == nome).id;

void main() {
  test('categoria usada nas contas não muda', () async {
    final b = await novoBanco();
    for (final n in ['Cartão de crédito', 'Transferência entre contas', 'PIX', 'Outras despesas']) {
      final id = await cat(b, n);
      await expectLater(b.renomearCategoria(id, 'Outra coisa'), throwsArgumentError);
      await expectLater(b.excluirCategoria(id), throwsArgumentError);
      expect(await cat(b, n), id);
    }
    await b.renomearCategoria(await cat(b, 'Lazer'), 'Diversão');
    await b.excluirCategoria(await cat(b, 'Diversão'));
  });

  test('o mesmo nome com outra grafia não cria outra categoria', () async {
    final b = await novoBanco();
    await b.criarCategoria('Bicho', 'saida');
    await expectLater(b.criarCategoria('BICHO', 'saida'), throwsArgumentError);
    await expectLater(b.criarCategoria('bícho', 'saida'), throwsArgumentError);
    await b.criarCategoria('Bicho', 'entrada');
    await expectLater(b.renomearCategoria(await cat(b, 'Lazer'), 'bicho'), throwsArgumentError);
    await b.renomearCategoria(await cat(b, 'Bicho'), 'BICHO');
  });

  test('planilha conta o que não deu para ler', () {
    final e = lerPlanilha('a.csv', 'Data;Descrição;Valor\n01/12/2026;a;10\n31/02/2026;fantasma;99\n'
        '03/12/2026;c;abc\n04/12/2026;d;5\nSaldo final;;\n;Gerado pelo banco;\n05/12/2026;zero;0,00\n');
    expect(e.transacoes.length, 2);
    expect(e.ignoradas, ['31/02/2026 fantasma 99', '03/12/2026 c abc']);
  });

  Future<(Banco, Lancamento)> pagaEmDinheiro() async {
    final b = await novoBanco();
    await cp.salvar(b, 'Luz', 100, DateTime(2026, 12, 10));
    final conta = (await cp.listar(b)).first;
    await cp.pagar(b, conta.id, '2026-12', DateTime(2026, 12, 27), 100, 'dinheiro');
    return (b, (await b.lancamentosEntre(DateTime(2026), DateTime(2027))).first);
  }

  test('apagar o gasto volta a conta para não paga', () async {
    final (b, l) = await pagaEmDinheiro();
    await b.excluirLancamento(l.id!);
    expect((await cp.doMes(b, 2026, 12, DateTime(2026, 12, 27))).first.paga, isNull);
  });

  test('apagar uma cópia não desmarca', () async {
    final (b, l) = await pagaEmDinheiro();
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 12, 27), descricao: 'Luz', valor: 100, tipo: 'saida', categoriaId: l.categoriaId));
    await b.excluirLancamentos([l.id!]);
    expect((await cp.doMes(b, 2026, 12, DateTime(2026, 12, 27))).first.paga, isNotNull);
  });

  test('fatura que não fecha é apontada', () async {
    final b = await novoBanco();
    final c = await cat(b, 'Compras');
    final itens = [ItemFatura(DateTime(2026, 11, 10), 'loja', 10), ItemFatura(DateTime(2026, 11, 10), 'loja', 10)];
    for (final (cartao, total) in [('1111', 10.0), ('2222', 20.0)]) {
      await b.salvarFatura(
          Fatura('Banco Exemplo', cartao, DateTime(2026, 12, 1), DateTime(2026, 11, 25), total, total, itens: itens),
          [c, c]);
    }
    expect([for (final f in await b.faturasQueNaoFecham()) (f.cartao, f.total, f.soma)], [('1111', 10.0, 20.0)]);
  });

  test('valor impossível é recusado', () async {
    final b = await novoBanco();
    final c = await cat(b, 'Lazer');
    for (final v in [0.001, double.nan, double.infinity]) {
      await expectLater(
          b.salvarLancamento(
              Lancamento(data: DateTime(2026, 12, 1), descricao: 'x', valor: v, tipo: 'saida', categoriaId: c)),
          throwsArgumentError);
    }
  });
}
