import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/faturas.dart';

import 'banco_test.dart' show novoBanco;

/// Mesmos dados (inventados) que o programa do computador somou em tests/gerar_paridade.py.
void main() {
  test('o app mostra os mesmos totais do programa', () async {
    final dados = jsonDecode(File('test/amostras/paridade.json').readAsStringSync()) as Map<String, dynamic>;
    final b = await novoBanco();
    final ids = {for (final c in await b.categorias()) (c.nome, c.tipo): c.id};
    for (final [data, desc, valor, tipo, cat] in (dados['lancamentos'] as List).cast<List>()) {
      await b.salvarLancamento(Lancamento(data: DateTime.parse(data), descricao: desc,
          valor: (valor as num).toDouble(), tipo: tipo, categoriaId: ids[(cat, tipo)]!));
    }
    for (final [venc, boleto, itens] in (dados['faturas'] as List).cast<List>()) {
      final compras = (itens as List).cast<List>();
      final v = DateTime.parse(venc);
      final gasto = compras.fold<double>(0, (a, i) => a + (i[2] as num));
      await b.salvarFatura(
          Fatura('Itaú', '1111', v, v, (boleto as num).toDouble(), gasto, itens: [
            for (final i in compras) ItemFatura(DateTime.parse(i[0]), i[1], (i[2] as num).toDouble())
          ]),
          [for (final i in compras) ids[(i[3], 'saida')]!]);
    }
    for (final MapEntry(key: mes, value: e) in (dados['esperado'] as Map<String, dynamic>).entries) {
      final r = await b.resumo(int.parse(mes.substring(0, 4)), int.parse(mes.substring(5)));
      double c(num v) => (v * 100).round() / 100;
      expect((mes, c(r.entradas), c(r.saidas)), (mes, c(e['entradas']), c(e['saidas'])));
      expect({for (final x in r.saidasPorCategoria.entries) x.key: c(x.value)},
          {for (final x in (e['categorias'] as Map<String, dynamic>).entries) x.key: c(x.value)}, reason: mes);
    }
  });
}
