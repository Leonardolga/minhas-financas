// A chave de cada lançamento na sincronização é a mesma do programa do PC (sem os números da descrição).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/copia.dart' show decifrar;
import 'package:minhas_financas/sincronia.dart';

import 'banco_test.dart' show novoBanco;

void main() {
  test('descrição com números: chave igual à do PC', () async {
    final b = await novoBanco();
    await b.salvarLancamento(Lancamento(
        data: DateTime(2027, 1, 3), descricao: 'PIX 12/05 FULANO 345', valor: 10, tipo: 'saida',
        categoriaId: (await b.categorias('saida')).first.id));
    final (arquivo, _) = await sincronizar(b.db, null, 'senha-teste');
    final chaves = ((await decifrar(arquivo, 'senha-teste'))['dados']['lancamentos'] as Map).keys.join();
    expect(chaves, contains('"PIX / FULANO"'));
  });
}
