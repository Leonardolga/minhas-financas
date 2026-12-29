// O saldo que passa de um mês para o outro e o total guardado e investido (dados inventados).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';

Lancamento l(DateTime d, double v, {String tipo = 'saida', String cat = 'Outras despesas', bool interna = false, int? conta = 1}) =>
    Lancamento(data: d, descricao: cat, valor: v, tipo: tipo, categoriaId: 1, categoria: cat, interna: interna, contaId: conta);

void main() {
  test('o que sobrou em novembro e dezembro aparece em janeiro', () {
    final ls = [
      for (final m in [11, 12]) ...[
        l(DateTime(2026, m, 5), 3000, tipo: 'entrada', cat: 'Salário'),
        l(DateTime(2026, m, 9), 2000)
      ]
    ];
    final r = saldoDoMes(ls, 2027, 1);
    expect((r.veio, r.entrou, r.saiu, r.saldo, r.daConta), (2000, 0, 0, 2000, false));
  });

  test('aplicar e resgatar aparecem separados', () {
    for (final interna in [false, true]) {
      final r = saldoDoMes([
        l(DateTime(2026, 12, 1), 5000, tipo: 'entrada', cat: 'Salário'),
        l(DateTime(2026, 12, 2), 1000, cat: 'Aplicação', interna: interna),
        l(DateTime(2026, 12, 3), 200, tipo: 'entrada', cat: 'Resgate', interna: interna),
        l(DateTime(2026, 12, 4), 70, cat: 'Transferência entre contas', interna: true),
      ], 2026, 12);
      expect((r.entrou, r.saiu, r.aplicado, r.resgatado, r.saldo, r.outros), (5000, 0, 1000, 200, 4200, 0));
    }
  });

  test('com o saldo do banco a conta fecha; total soma todos os meses', () {
    final contas = [Conta(id: 1, nome: 'Banco Teste', saldo: 500, saldoData: DateTime(2026, 12, 20))];
    final r = saldoDoMes([
      l(DateTime(2026, 12, 5), 3000, tipo: 'entrada', cat: 'Salário'),
      l(DateTime(2026, 12, 9), 2600),
      l(DateTime(2026, 12, 21), 100, conta: null),
    ], 2026, 12, contas);
    expect((r.daConta, r.veio, r.saldo, r.outros), (true, 100, 500, 100));
    final g = guardado([
      l(DateTime(2026, 11, 2), 1000, cat: 'Aplicação'), l(DateTime(2026, 12, 2), 1000, cat: 'Aplicação'),
      l(DateTime(2026, 12, 9), 300, tipo: 'entrada', cat: 'Resgate'), l(DateTime(2026, 12, 10), 400, cat: 'Poupança'),
      l(DateTime(2026, 12, 11), 50, cat: 'Provável poupança'), l(DateTime(2027, 2, 1), 999, cat: 'Aplicação'),
    ], 2027, 1);
    expect((g.investido, g.poupanca, g.total), (1700, 450, 2150));
  });
}
