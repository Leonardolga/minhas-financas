import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/formato.dart';
import 'package:minhas_financas/regras.dart';

void main() {
  test('brl formata no jeito brasileiro', () {
    expect(brl(1234.5), 'R\$\u00A01.234,50');
    expect(brl(0), 'R\$\u00A00,00');
    expect(brl(-12.345), '-R\$\u00A012,35');
    expect(brl(1000000), 'R\$\u00A01.000.000,00');
  });

  test('lerValor aceita vírgula, ponto e R\$', () {
    expect(lerValor('25,90'), 25.90);
    expect(lerValor('1.234,56'), 1234.56);
    expect(lerValor('R\$ 12'), 12);
    expect(lerValor('12.5'), 12.5);
    expect(lerValor(''), isNull);
    expect(lerValor('abc'), isNull);
  });

  test('normalizar tira acento e espaços repetidos', () {
    expect(normalizar('  Padaria   São João '), 'PADARIA SAO JOAO');
  });

  test('regras respeitam palavra inteira e *', () {
    expect(regraCasa('TIM', normalizar('Tim celular')), isTrue);
    expect(regraCasa('TIM', normalizar('Otimo mercado')), isFalse);
    expect(regraCasa('DROGARIA*', normalizar('DROGARIASAOPAULO')), isTrue);
    expect(regraCasa('*PARK', normalizar('SHOPPINGPARK')), isTrue);
  });

  test('a regra mais longa ganha', () {
    final regras = [for (final r in regrasIniciais) (r[0], r[1])];
    String? cat(String d) => melhorRegra(d, regras, (r) => r.$1)?.$2;
    expect(cat('Amazon Prime Video'), 'Assinaturas');
    expect(cat('AMAZON MARKETPLACE'), 'Compras');
    expect(cat('Uber *trip'), 'Transporte');
    expect(cat('Loja qualquer'), isNull);
  });

  test('toda regra inicial aponta para uma categoria que existe', () {
    final nomes = {for (final c in categoriasIniciais) c.nome};
    for (final r in regrasIniciais) {
      expect(nomes.contains(r[1]), isTrue, reason: r.join(' → '));
    }
  });

  test('ícones por nome e maiúscula', () {
    expect(iconeCategoria('Cabeleireiro'), isNot('🏷️'));
    expect(iconeCategoria('Coisa inventada xyz'), '🏷️');
    expect(maiuscula('cabeleireiro'), 'Cabeleireiro');
  });

  test('nomeCurto deixa o texto do banco legível', () {
    expect(nomeCurto('DÉBITO AUTOMÁTICO SISDEB PORTO SEGURO'), 'Porto Seguro');
    expect(nomeCurto('DÉBITO AUTOMÁTICO FATURA UNICLASS SIGNATURE'), 'Fatura Uniclass Signature');
    expect(nomeCurto('PAGAMENTO DE CAP PIC 25/60 CAPITALIZAÇÃO'), 'Cap Pic 25/60 Capitalização');
    expect(nomeCurto('PAGAMENTO DE SEGURO SEGURO CARTAO'), 'Seguro Cartao');
    expect(nomeCurto('DÉBITO AUTOMÁTICO CREDICARD MC 1111-2222'), 'Credicard Mc');
    expect(nomeCurto('PAGAMENTO DE PIX QR RECEITA FEDERAL CODE'), 'Receita Federal');
    expect(nomeCurto('Netflix'), 'Netflix');
    expect(nomeCurto('PIX ENVIADO'), 'Pix Enviado');
  });
}
