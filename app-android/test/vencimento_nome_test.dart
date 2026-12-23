import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/faturas.dart';

void main() {
  test('vencimento pelo nome do arquivo', () {
    final ultima = DateTime(2026, 11, 24);
    expect(vencimentoDoNome('Nubank_2026-12-01.csv', ultima), DateTime(2026, 12, 1));
    expect(vencimentoDoNome('fatura-12-2026.csv', ultima), DateTime(2026, 12, 1));
    expect(vencimentoDoNome('Fatura Dezembro 2026.csv', ultima), DateTime(2026, 12, 1));
    expect(vencimentoDoNome('fatura.csv', ultima), isNull);
    expect(vencimentoDoNome('baixado-2025-01-03.csv', ultima), isNull);
  });
}
