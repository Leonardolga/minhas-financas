// Editar o mês que ainda não chegou, ligado ao calendário e às Contas a pagar (dados inventados).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;

import 'banco_test.dart' show novoBanco;

final hoje = DateTime(2027, 1, 5);

Lancamento l(DateTime d, String desc, double v, {String tipo = 'saida', String cat = 'Moradia'}) =>
    Lancamento(data: d, descricao: desc, valor: v, tipo: tipo, categoriaId: 1, categoria: cat);

final historico = [
  for (final m in [9, 10, 11, 12]) ...[
    l(DateTime(2026, m, 5), 'Salario Modelo', 4200, tipo: 'entrada', cat: 'Salário'),
    l(DateTime(2026, m, 10), 'Aluguel Exemplo', 1200),
  ]
];

Future<MesFuturo> futuro(Banco b, [int mes = 2]) async => mesFuturo(historico, 2027, mes, hoje,
    previstos: [...await cp.previstos(b, 2027, mes, hoje), ...await b.previstos()], mudancas: await cp.mudancas(b))!;

List<(String, double, String)> linhas(MesFuturo r) =>
    [for (final x in [...r.entradas, ...r.contas]) (x.nome, x.valor, x.origem)];

void main() {
  test('mudar uma conta de costume só neste mês leva para Contas a pagar', () async {
    final b = await novoBanco();
    await cp.mudarItem(b, (await futuro(b)).contas.first, 2027, 2, 'Aluguel Exemplo', 1300, 10, todoMes: false);
    expect(linhas(await futuro(b)).skip(1), [('Aluguel Exemplo', 1300.0, 'boleto')]);
    expect([for (final o in await cp.doMes(b, 2027, 2, hoje)) o.conta.valor], [1300.0]);
    expect(linhas(await futuro(b, 3)).skip(1), [('Aluguel Exemplo', 1200.0, 'todo mês')]);
    expect(await cp.doMes(b, 2027, 3, hoje), isEmpty);
  });

  test('mudar de vez vale dali para frente; tirar não volta pelo dia a dia', () async {
    final b = await novoBanco();
    await cp.mudarItem(b, (await futuro(b, 3)).contas.first, 2027, 3, 'Aluguel Exemplo', 1350, 12, todoMes: true);
    expect(linhas(await futuro(b)).skip(1), [('Aluguel Exemplo', 1200.0, 'todo mês')]);
    for (final mes in [3, 4]) {
      expect(linhas(await futuro(b, mes)).skip(1), [('Aluguel Exemplo', 1350.0, 'boleto')]);
    }
    expect((await cp.doMes(b, 2027, 4, hoje)).single.vencimento, DateTime(2027, 4, 12));
    await cp.tirarItem(b, (await futuro(b)).contas.first, 2027, 2, todoMes: false);
    final r = await futuro(b);
    expect((r.contas.length, r.sobra, r.diaADia), (0, 4200.0, 0.0));
  });

  test('mudar a entrada de costume e adicionar', () async {
    final b = await novoBanco();
    await cp.mudarItem(b, (await futuro(b)).entradas.first, 2027, 2, 'Salário com aumento', 4500, 6, todoMes: true);
    expect(linhas(await futuro(b, 3)).first, ('Salário com aumento', 4500.0, 'todo mês'));
    await cp.mudarItem(b, (await futuro(b, 3)).entradas.first, 2027, 3, 'Salário com aumento', 5000, 6, todoMes: false);
    expect((await futuro(b, 3)).totalEntradas, 5000);
    expect((await futuro(b, 4)).totalEntradas, 4500);
    await cp.adicionarItem(b, 'saida', 2027, 2, 'Seguro Teste', 300, 20, repete: true);
    await cp.adicionarItem(b, 'entrada', 2027, 2, 'Freela', 500, 15, repete: false);
    await cp.adicionarItem(b, 'entrada', 2027, 2, 'Aluguel recebido', 900, 8, repete: true);
    expect([for (final o in await cp.doMes(b, 2027, 3, hoje)) o.conta.nome], ['Seguro Teste']);
    expect((await futuro(b)).totalEntradas, 5900);
    expect((await futuro(b, 4)).totalEntradas, 5400);
  });

  test('mudar e tirar boleto e anotado', () async {
    final b = await novoBanco();
    await cp.salvar(b, 'Parcela do carro', 850, DateTime(2027, 1, 15));
    boleto(MesFuturo r) => r.contas.firstWhere((x) => x.origem == 'boleto');
    await cp.mudarItem(b, boleto(await futuro(b)), 2027, 2, 'Parcela do carro', 900, 18, todoMes: false);
    expect((await cp.doMes(b, 2027, 2, hoje)).single.conta.valor, 900);
    expect((await cp.doMes(b, 2027, 3, hoje)).single.conta.valor, 850);
    await cp.tirarItem(b, boleto(await futuro(b, 3)), 2027, 3, todoMes: true);
    expect(await cp.doMes(b, 2027, 4, hoje), isEmpty);
    await b.salvarPrevisto(Previsto(data: DateTime(2027, 2, 3), descricao: 'Presente', valor: 100, tipo: 'saida'));
    anotado(MesFuturo r) => r.contas.firstWhere((x) => x.origem == 'anotado');
    await cp.mudarItem(b, anotado(await futuro(b)), 2027, 2, 'Presente maior', 150, 4, todoMes: false);
    expect((await b.previstos()).single.valor, 150);
    await cp.tirarItem(b, anotado(await futuro(b)), 2027, 2, todoMes: false);
    expect(await b.previstos(), isEmpty);
  });

  test('mudar só este mês e depois dali em diante não duplica a conta', () async {
    final b = await novoBanco();
    await cp.mudarItem(b, (await futuro(b)).contas.first, 2027, 2, 'Aluguel Exemplo', 1300, 10, todoMes: false);
    await cp.mudarItem(b, (await futuro(b)).contas.first, 2027, 2, 'Aluguel Exemplo', 1400, 10, todoMes: true);
    for (final mes in [2, 3, 4]) {
      expect(linhas(await futuro(b, mes)).skip(1), [('Aluguel Exemplo', 1400.0, 'boleto')]);
    }
    final c = (await cp.listar(b)).single;
    await cp.salvar(b, c.nome, c.valor, c.vencimento, vezes: c.vezes, id: c.id);
    expect((await cp.listar(b)).single.substitui, isTrue);
  });
}
