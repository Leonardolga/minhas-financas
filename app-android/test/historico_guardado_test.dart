import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/painel_dados.dart';

import 'banco_test.dart' show novoBanco;

void main() {
  test('o histórico só é recalculado quando algo muda', () async {
    final b = await novoBanco();
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    Future<void> anotar(double v) => b.salvarLancamento(Lancamento(data: DateTime(2026, 6, 3), descricao: 'PADARIA',
        valor: v, tipo: 'saida', categoriaId: s['Mercado']!));
    await anotar(10);
    final primeiro = await lerHistorico(b);
    expect(identical(await lerHistorico(b), primeiro), isTrue);
    await anotar(5);
    final depois = await lerHistorico(b);
    expect(depois.total((2026, 6)).saidas, 15);
    await b.db.delete('lancamentos');
    expect((await lerHistorico(b)).total((2026, 6)).saidas, 0);
  });
}
