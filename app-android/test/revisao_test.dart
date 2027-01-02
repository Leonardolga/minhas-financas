// Falhas apontadas na revisão de janeiro de 2027 (dados inventados), como tests/test_revisao.py.
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:minhas_financas/formato.dart';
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

  test('ensinar a entrada não apaga a regra da compra', () async {
    final b = await novoBanco();
    Future<int> cat(String n, String t) async => (await b.categorias(t)).firstWhere((c) => c.nome == n).id;
    final compra = await cat('Lazer', 'saida'), estorno = await cat('Outras receitas', 'entrada');
    await b.aprenderRegra('LOJA TESTE', compra);
    await b.aprenderRegra('LOJA TESTE', estorno);
    expect(await b.sugerirCategoria('LOJA TESTE', 'saida'), compra);
    expect(await b.sugerirCategoria('LOJA TESTE', 'entrada'), estorno);
    final regras = [for (final r in await b.regras()) if (r.automatica == 1 && r.padrao.contains('LOJA')) r.padrao];
    expect(regras, ['LOJA TESTE', 'LOJA TESTE']);
    expect({for (final r in await b.db.query('regras', where: "padrao LIKE '%LOJA TESTE'")) r['padrao']},
        {'LOJA TESTE', 'entrada|LOJA TESTE'}); // a mesma forma do computador, para sincronizar
  });

  test('estorno abate a compra; resgate sem aplicação sai da poupança', () async {
    final b = await novoBanco();
    Future<int> cat(String n, [String t = 'saida']) async => (await b.categorias(t)).firstWhere((c) => c.nome == n).id;
    Future<void> por(int dia, String desc, double v, int c, [String tipo = 'saida']) =>
        b.salvarLancamento(Lancamento(data: DateTime(2027, 1, dia), descricao: desc, valor: v, tipo: tipo, categoriaId: c));
    final compras = await cat('Compras'), receita = await cat('Outras receitas', 'entrada');
    await por(3, 'LOJA TESTE', 200, compras);
    await por(5, 'ESTORNO LOJA TESTE', 200, receita, 'entrada');
    await por(6, 'MERCADO EXEMPLO', 90, compras);
    await por(9, 'REEMBOLSO MERCADO EXEMPLO', 40, receita, 'entrada');
    await por(10, 'ESTORNO SEM COMPRA', 15, receita, 'entrada');
    final r = await b.resumo(2027, 1);
    expect((r.entradas, r.saidas), (15, 50));

    await por(2, 'GUARDAR', 1000, await cat('Poupança'));
    await por(9, 'RESGATE', 900, await cat('Resgate', 'entrada'), 'entrada');
    final g = guardado(await b.lancamentosEntre(DateTime(2027), DateTime(2027, 2)), 2027, 1);
    expect((g.investido, g.poupanca, g.total), (0, 100, 100));
    await b.db.insert('metas', emCentavos('metas', {'nome': 'Viagem', 'alvo': 2000, 'guardado': 0, 'usar_poupanca': 1, 'parte': 100,
        'criada': '2027-01-01'}));
    expect((await b.metas()).single.daPoupanca, 100);
  });

  test('o que costuma acontecer fica à parte do que há para pagar', () {
    cp.AVir v(String nome, String categoria, String origem) => (
          item: (dia: 5, nome: nome, valor: 10.0, categoria: categoria, origem: origem, tipo: 'saida', ref: null),
          vencimento: DateTime(2027, 1, 5)
        );
    final (contas, costume) = cp.separarCostume([
      v('Internet', 'Internet/Celular', 'todo mês'),
      v('Fatura', 'Cartão de crédito', 'todo mês'),
      v('Padaria', 'Alimentação', 'todo mês'),
      v('Presente', 'Alimentação', 'anotado'),
    ], {'Internet/Celular'});
    expect([for (final x in contas) x.item.nome], ['Internet', 'Fatura', 'Presente']);
    expect([for (final x in costume) x.item.nome], ['Padaria']);
  });

  test('valor ou data estranhos pedem confirmação', () {
    final hoje = DateTime(2027, 1, 2);
    expect(valorEstranho(150, DateTime(2027, 1, 5), hoje), isNull);
    expect(valorEstranho(1000000, hoje, hoje), contains('valor'));
    expect(valorEstranho(10, DateTime(2099), hoje), contains('data'));
  });

  test('avisa quando o previsto fica negativo', () {
    DiaCalendario dia(int n, double saldo, bool projetado) =>
        DiaCalendario(DateTime(2027, 1, n), 0, 0, saldo, projetado: projetado);
    MesCalendario mes(bool daConta, List<DiaCalendario> d) => MesCalendario(d, daConta, 0, 0, 0, 0, null, 0);
    final dias = [dia(1, -5, false), dia(10, -20, true), dia(15, -80, true), dia(20, 500, true)];
    expect(vaiFaltar(mes(true, dias)), (DateTime(2027, 1, 10), DateTime(2027, 1, 15), -80.0));
    expect(vaiFaltar(mes(false, dias)), isNull);
  });
}
