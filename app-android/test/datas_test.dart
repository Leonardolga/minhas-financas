import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/datas.dart';

void main() {
  DateTime d(int m, int dia) => DateTime(2026, m, dia);
  test('dia fixo, dia útil e dia da semana (igual ao computador)', () {
    expect(diaCostume([for (final m in [7, 8, 9, 10]) d(m, 6)], 2027, 1), (6, 'todo dia 6'));
    expect(diaCostume([d(8, 20), d(9, 18), d(10, 20), d(11, 19)], 2026, 12), (18, 'dia 20, ou o dia útil antes'));
    expect(diaCostume([d(6, 2), d(7, 2), d(8, 4), d(9, 2), d(11, 4)], 2027, 1), (5, '2º dia útil'));
    expect(diaCostume([d(7, 14), d(8, 11), d(9, 8), d(10, 13)], 2027, 1), (12, '2ª terça do mês'));
    expect(diaCostume([d(7, 3), d(8, 17), d(9, 25)], 2027, 1), (17, ''));
    expect(diaCostume([d(7, 10), d(8, 12)], 2027, 1), (11, ''));
  });
}
