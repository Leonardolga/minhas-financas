import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/insights.dart';

import 'banco_test.dart' show novoBanco;

void main() {
  test('pagamento de outro cartão continua nos gastos', () {
    final itau = [FaturaSalva(1, 'Itaú', '1111', DateTime(2026, 12, 1), 300)];
    expect(pagamentoCoberto('PAGAMENTO DE FATURA FATURA PAGA ITAU MULTIPL', 300, itau), isTrue);
    expect(pagamentoCoberto('PAGAMENTO DE BOLETO PORTOSEG SA', 40, itau), isFalse);
    expect(pagamentoCoberto('PAGTO FATURA', 40, itau), isTrue);
  });

  test('paga no mês anterior: conta no mês do pagamento, sem dobrar', () async {
    final b = await novoBanco();
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    final f = Fatura('Itaú', '1111', DateTime(2026, 12, 1), DateTime(2026, 11, 24), 150, 150, itens: [
      ItemFatura(DateTime(2026, 11, 15), 'MERCADO', 100),
      ItemFatura(DateTime(2026, 11, 16), 'NETFLIX', 50),
    ]);
    await b.salvarFatura(f, [s['Mercado']!, s['Assinaturas']!]);
    await b.salvarLancamento(Lancamento(data: DateTime(2026, 11, 25), descricao: 'FATURA PAGA ITAU', valor: 150,
        tipo: 'saida', categoriaId: s['Cartão de crédito']!));
    expect((await b.resumo(2026, 11)).saidas, 150);
    expect((await b.resumo(2026, 12)).saidas, 0);
    expect((await gastosDoMes(b, 2026, 11)).length, 2);
    expect(await gastosDoMes(b, 2026, 12), isEmpty);
    expect((await b.faturas(ano: 2026, mes: 12)).length, 1); // a aba do cartão continua pelo vencimento
    expect(await b.pagasAntes(2026, 12), {1: DateTime(2026, 11, 25)});
    expect((await b.faturasPrevistas(2026, 12)).single.$3, 0);
  });

  test('paga no mês do vencimento ou depois: conta no vencimento', () {
    expect(contaEm(DateTime(2026, 12, 10), DateTime(2026, 12, 3)), DateTime(2026, 12, 10));
    expect(contaEm(DateTime(2026, 12, 28), DateTime(2027, 1, 4)), DateTime(2026, 12, 28));
    expect(contaEm(DateTime(2026, 12, 1), null), DateTime(2026, 12, 1));
    expect(contaEm(DateTime(2027, 1, 1), DateTime(2026, 12, 30)), DateTime(2026, 12, 30));
  });

  test('o pagamento é reconhecido pelo dia', () {
    final fats = [
      FaturaSalva(1, 'Itaú', '1111', DateTime(2026, 12, 1), 300),
      FaturaSalva(2, 'Itaú', '1111', DateTime(2027, 1, 1), 90),
    ];
    final datas = datasDePagamento(fats, [
      (DateTime(2026, 11, 25), 300, 'FATURA PAGA ITAU'),
      (DateTime(2026, 12, 3), 40, 'BOLETO PORTOSEG'),
    ]);
    expect(datas, {1: DateTime(2026, 11, 25)});
  });
}
