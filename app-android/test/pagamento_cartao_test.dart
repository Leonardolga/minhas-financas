import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';

void main() {
  test('pagamento de outro cartão continua nos gastos', () {
    final itau = [FaturaSalva(1, 'Itaú', '1111', DateTime(2026, 12, 1), 300)];
    expect(pagamentoCoberto('PAGAMENTO DE FATURA FATURA PAGA ITAU MULTIPL', 300, itau), isTrue);
    expect(pagamentoCoberto('PAGAMENTO DE BOLETO PORTOSEG SA', 40, itau), isFalse);
    expect(pagamentoCoberto('PAGTO FATURA', 40, itau), isTrue);
  });
}
