import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/contas_bancarias.dart';

Lancamento l(String d, double v, String tipo, int? conta, [String cat = 'Mercado', bool interna = false]) =>
    Lancamento(data: DateTime.parse(d), descricao: 'X', valor: v, tipo: tipo, categoriaId: 1, categoria: cat,
        contaId: conta, interna: interna);

final contas = [
  Conta(id: 1, nome: 'Banco A', banco: 'Banco A', saldo: 1000, saldoData: DateTime(2026, 3, 20)),
  const Conta(id: 2, nome: 'Banco B', banco: 'Banco B'),
];

final lancs = [
  l('2026-02-10', 500, 'entrada', 1, 'Salário'),
  l('2026-02-11', 100, 'saida', 1),
  l('2026-03-05', 2000, 'entrada', 1, 'Salário'),
  l('2026-03-06', 300, 'saida', 1, 'Mercado'),
  l('2026-03-07', 100, 'saida', 1, 'Lazer'),
  l('2026-03-08', 400, 'saida', 1, 'Transferência entre contas', true),
  l('2026-03-08', 400, 'entrada', 2, 'Transferência entre contas', true),
  l('2026-03-09', 50, 'saida', 2, 'Lazer'),
  l('2026-03-25', 80, 'saida', 1, 'Mercado'),
  l('2026-03-12', 30, 'saida', null, 'Lazer'),
];

void main() {
  test('resumo por conta separa e tira as transferências (igual ao PC)', () {
    final r = resumoContas(contas, lancs, 2026, 3, DateTime(2026, 4, 2));
    expect(r.length, 3);
    final a = r[0], b = r[1], sem = r[2];
    expect([a.mes.entradas, a.mes.saidas, a.mes.sobra], [2000, 480, 1520]);
    expect([a.mes.enviado, a.mes.recebido], [400, 0]);
    expect([b.mes.entradas, b.mes.saidas, b.mes.recebido], [0, 50, 400]);
    expect([a.anterior.entradas, a.anterior.saidas], [500, 100]);
    expect(a.saldo, 920);
    expect(a.saldoDia, DateTime(2026, 3, 31));
    expect(b.saldo, isNull);
    expect(sem.id, semConta);
    expect(sem.mes.saidas, 30);
  });

  test('no mês corrente o saldo é o de hoje', () {
    final r = resumoContas(contas, lancs, 2026, 3, DateTime(2026, 3, 22, 15));
    expect(r[0].saldo, 1000);
    expect(r[0].saldoDia, DateTime(2026, 3, 22));
  });

  test('categorias e mês a mês da conta', () {
    final cats = categoriasDaConta(lancs, 1, 2026, 3);
    expect(cats.map((c) => c.key), ['Mercado', 'Lazer']);
    expect(cats.map((c) => c.value), [380, 100]);
    final mm = mesAMes(lancs, 1, 2026);
    expect(mm[2].entradas, 2000);
    expect(mm[1].saidas, 100);
    expect(categoriasDaConta(lancs, 2, 2026, 1), isEmpty);
  });
}
