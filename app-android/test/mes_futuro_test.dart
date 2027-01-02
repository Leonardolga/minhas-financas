// O que se espera de um mês que ainda não chegou (dados inventados).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';

Lancamento l(DateTime d, String desc, double v, {String tipo = 'saida', String cat = 'Outras despesas'}) =>
    Lancamento(data: d, descricao: desc, valor: v, tipo: tipo, categoriaId: 1, categoria: cat);

void main() {
  final hoje = DateTime(2026, 12, 26);
  final ls = [
    for (final (m, loja) in [(9, 'LOJA AZUL'), (10, 'PADARIA SOL'), (11, 'FARMACIA LUA')]) ...[
      l(DateTime(2026, m, 5), 'SALARIO EMPRESA X', 2500, tipo: 'entrada', cat: 'Salário'),
      l(DateTime(2026, m, 10), 'ALUGUEL', 900, cat: 'Moradia'),
      l(DateTime(2026, m, 15), 'FATURA PAGA', 1000.0 + m, cat: 'Cartão de crédito'),
      l(DateTime(2026, m, 20), loja, 70),
    ]
  ];
  final boleto = Previsto(
      data: DateTime(2027, 2, 8), descricao: 'Carro', valor: 500, tipo: 'saida', categoria: 'Carro', contaPagar: true);

  test('salário, contas fixas, boleto e fatura', () {
    var r = mesFuturo(ls, 2027, 2, hoje, previstos: [boleto])!;
    expect([for (final x in r.entradas) x.valor], [2500]);
    expect(r.contas.map((x) => x.origem), contains('boleto'));
    expect(r.totalContas, 500 + 900 + 1010);
    expect(r.sobra, 2500 - r.totalContas);
    r = mesFuturo(ls, 2027, 2, hoje,
        previstos: [boleto], faturas: [FaturaPrevista('Fatura Itaú', DateTime(2027, 2, 1), 333)])!;
    expect(r.totalContas, 500 + 900 + 333);
    expect(r.contas.first.origem, 'fatura');
    expect(mesFuturo(const [], 2027, 2, hoje), isNull);
    expect(mesFuturo(const [], 2027, 2, hoje, previstos: [boleto])!.totalContas, 500);
  });

  test('o que já está lançado no mês não conta em dobro', () {
    final r = mesFuturo(
        [...ls.where((x) => x.descricao == 'ALUGUEL'), l(DateTime(2027, 1, 9), 'ALUGUEL', 950, cat: 'Moradia')],
        2027, 1, hoje)!;
    expect([for (final x in r.contas) (x.origem, x.valor)], [('lançado', 950.0)]);
  });
}
