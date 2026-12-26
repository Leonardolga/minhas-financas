import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/formato.dart';

void main() {
  test('o valor digitado vale inteiro, com ponto de milhar ou com vírgula', () {
    expect(lerValor('2500'), 2500);
    expect(lerValor('2.500'), 2500);
    expect(lerValor('1.234.567'), 1234567);
    expect(lerValor('2.500,50'), 2500.5);
    expect(lerValor('12.50'), 12.5);
    expect(lerValor('0.500'), 0.5);
    expect(lerValor('R\$ 12'), 12);
  });
}
