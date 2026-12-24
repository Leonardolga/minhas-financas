// Conferência do saldo (dados inventados; mesmos casos do test_conferencia.py).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/conferencia.dart';

Lancamento _l(int dia, double valor, {String tipo = 'saida', int? conta = 1}) => Lancamento(
    data: DateTime(2026, 3, dia), descricao: 'LOJA INVENTADA', valor: valor, tipo: tipo, categoriaId: 1,
    categoria: 'Lazer', contaId: conta);

void main() {
  test('confere quando fecha e aponta o que sobra', () {
    final g = guardarSaldo(guardarSaldo(null, DateTime(2026, 3, 1), 1000), DateTime(2026, 3, 10), 900);
    expect(conferir(guardarSaldo(null, DateTime(2026, 3, 1), 1), const [], 1), isNull);
    expect(conferir(g, [_l(3, 150), _l(5, 50, tipo: 'entrada')], 1)!.confere, isTrue);
    final r = conferir(g, [_l(3, 100), _l(3, 100)], 1)!;
    expect(r.diferenca, 100);
    expect(r.suspeitos.first.$1, 'pode estar repetido');
    expect(conferir(g, [_l(3, 60), _l(4, 40, conta: null)], 1)!.suspeitos.first.$1, contains('sem conta'));
  });
}
