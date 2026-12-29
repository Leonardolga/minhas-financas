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

  test('cartão junto: uma fatia e o que há dentro, como no programa', () {
    final porCat = {'Saúde': 2400.0, 'Mercado': 1040.0, 'Jogos': 340.0, 'Cartão de crédito': 100.0};
    final (junto, dentro) = cartaoJunto(porCat, [('Mercado', 500.0), ('Mercado', 120.0), ('Jogos', 340.0)]);
    expect(junto, [('Saúde', 2400.0), ('Cartão de crédito', 1060.0), ('Mercado', 420.0)]);
    expect(dentro, [('Mercado', 620.0), ('Jogos', 340.0), (semFatura, 100.0)]);
  });

  test('cartão junto: sem fatura no mês não muda nada', () {
    final (junto, dentro) = cartaoJunto({'Cartão de crédito': 50.0, 'Casa': 80.0}, const []);
    expect(junto, [('Casa', 80.0), ('Cartão de crédito', 50.0)]);
    expect(dentro, isEmpty);
  });

  test('na rosca o cartão não some dentro de Demais', () {
    final itens = [for (var i = 0; i < 9; i++) ('C$i', 100.0 - i), ('Cartão de crédito', 1.0)];
    final f = fatiasDaRosca(itens, 'Cartão de crédito');
    expect(f.length, 8);
    expect(f[6], ('Cartão de crédito', 1.0));
    expect(f.last.$1, 'Demais');
    expect(f.fold<double>(0, (a, e) => a + e.$2), itens.fold<double>(0, (a, e) => a + e.$2));
  });
}
