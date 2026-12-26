import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/insights.dart';
import 'package:minhas_financas/painel_dados.dart';

void main() {
  Gasto g(int mes, String d, double v, String c) => Gasto(DateTime(2026, mes, 5), d, v, c);
  final h = Historico(const {}, const {}, {
    for (var m = 1; m <= 6; m++)
      (2026, m): [
        g(m, 'NETFLIX', 45, 'Assinaturas'),
        g(m, 'LOJA QUALQUER', m == 6 ? 500 : 100, 'Compras'),
      ]
  }, const {});

  test('gasto que se repete com valor parecido aparece uma vez', () {
    final f = gastosFixos(h, 2026, 6);
    expect(f.map((x) => x.chave), contains('NETFLIX'));
    expect(f.firstWhere((x) => x.chave == 'NETFLIX').valorMes, 45);
  });

  test('categoria bem acima da média dos 3 meses anteriores vira aviso', () {
    final a = foraDoNormal(h, 2026, 6);
    expect(a.single.categoria, 'Compras');
    expect(a.single.media, 100);
    expect(a.single.mesesBase, 3);
  });

  test('variação escrita como no programa', () {
    expect(variacaoTexto(150, 100), '▲ 50,0% · pior');
    expect(variacaoTexto(50, 0), 'novo');
    expect(deltaTexto(50, 0), isNull);
  });
}
