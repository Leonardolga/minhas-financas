import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/faturas.dart';

void main() {
  // PDFs inventados (fatura de 3 cartões numa e em duas colunas), os mesmos dos testes do computador.
  for (final nome in ['caixa-1col.pdf', 'caixa-2col.pdf']) {
    test('fatura com 3 cartões: $nome', () async {
      final f = await lerFatura(File('test/amostras/$nome').readAsBytesSync());
      expect(f.banco, 'Caixa');
      expect(f.vencimento, DateTime(2027, 1, 10));
      expect(f.somaItens, 868.15);
      expect(f.totalFatura, 868.15);
      expect(f.avisos, isEmpty);
      expect(f.cartoes, ['1111', '2222', '3333']);
      expect(f.itens.where((i) => i.parcela == '03/10').single.descricao, 'LOJA INVENTADA');
      final partes = dividirPorCartao(f);
      expect(partes.map((p) => p.totalFatura).toList(), [510.8, 130.2, 227.15]);
    });
  }

  test('leitor genérico pelo texto: US\$, estorno, parcela e total diferente', () {
    const texto = '''Nubank
Vencimento 15/01/2027
Fechamento 08/01/2027
Total da fatura R\$ 100,00
05 DEZ Padaria Boa R\$ 20,00
06 DEZ Steam US\$ 10,00 52,30
07 DEZ Estorno Loja 5,00
08 DEZ Loja Parcelada - Parcela 2/5 30,00
Pagamento recebido 10/12 500,00''';
    final f = lerFaturaTexto(texto);
    expect(f.banco, 'Nubank');
    expect(f.itens.length, 4);
    expect(f.itens[1].valor, 52.3);
    expect(f.itens[1].internacional, isTrue);
    expect(f.itens[2].valor, -5.0);
    expect(f.itens[3].parcela, '02/05');
    expect(f.avisos.single, contains('diferente do total'));
  });

  test('linha da fatura do Itaú', () {
    final f = lerFaturaItau(
        'Vencimento: 10/01/2027\nEmissão: 02/01/2027\n= Total desta fatura 150,00\nTotal dos lançamentos atuais 150,00\nLançamentos: compras e saques',
        'Lançamentos: compras e saques\n15/12 LOJA X 02/03 100,00\n16/12 PAGAMENTO EFETUADO 500,00\n17/12 MERCADO 50,00\nTotal dos lançamentos atuais 150,00');
    expect(f.itens.length, 2);
    expect(f.itens.first.parcela, '02/03');
    expect(f.confere, isTrue);
  });
}
