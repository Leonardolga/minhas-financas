import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/insights.dart';

import 'banco_test.dart' show novoBanco;

void main() {
  test('pagamento de outro cartão continua nos gastos', () {
    final itau = [FaturaSalva(1, 'Itaú', '1111', DateTime(2026, 12, 1), 300)];
    bool coberto(String d, double v) => pagamentosCobertos([(v, d)], itau).isNotEmpty;
    expect(coberto('PAGAMENTO DE FATURA FATURA PAGA ITAU MULTIPL', 300), isTrue);
    expect(coberto('PAGAMENTO DE BOLETO PORTOSEG SA', 40), isFalse);
    expect(coberto('PAGTO FATURA', 40), isFalse); // sem banco e muito menor: é outro cartão
    expect(coberto('PAGTO FATURA', 280), isTrue);
  });

  test('em duas vezes virando o mês, dois cartões e nome do banco: cada um na sua fatura', () {
    FaturaSalva f(int i, String banco, DateTime venc, double v) => FaturaSalva(i, banco, '1111', venc, v, gasto: v);
    expect(casarPagamentos([f(1, 'Itaú', DateTime(2026, 12, 1), 1000)], [
      (DateTime(2026, 11, 28), 700, 'PAGTO FATURA'),
      (DateTime(2026, 12, 1), 300, 'PAGTO FATURA'),
    ]), {0: 1, 1: 1});
    expect(casarPagamentos([f(1, 'Itaú', DateTime(2026, 12, 28), 1560), f(2, 'Nubank', DateTime(2026, 12, 20), 3680)], [
      (DateTime(2026, 12, 22), 3766, 'PAGTO FATURA'),
      (DateTime(2026, 12, 28), 1639, 'PAGTO FATURA'),
    ]), {0: 2, 1: 1});
    expect(casarPagamentos([f(1, 'Itaú', DateTime(2026, 11, 1), 1562), f(2, 'Nubank', DateTime(2026, 11, 3), 3155)], [
      (DateTime(2026, 10, 31), 2200, 'PAGTO FATURA'),
      (DateTime(2026, 11, 3), 955, 'PAGTO FATURA'),
      (DateTime(2026, 11, 3), 1582, 'FATURA PAGA ITAU'),
    ]), {0: 2, 1: 2, 2: 1});
  });

  test('pagamento de outro cartão sem nome de banco não some', () {
    final fat = [FaturaSalva(1, 'Itaú', '1111', DateTime(2026, 12, 1), 1900, gasto: 1900)];
    expect(pagamentosCobertos([(1900, 'PAGAMENTO DE FATURA'), (430, 'PAGAMENTO DE FATURA')], fat), {0});
    expect(pagamentosCobertos([(430, 'PAGAMENTO DE FATURA')], fat), isEmpty);
  });

  test('fatura paga em duas vezes ou com boleto zerado não dobra', () {
    final fat = [FaturaSalva(1, 'Itaú', '1111', DateTime(2026, 12, 1), 1900, gasto: 1900)];
    final zerado = [FaturaSalva(1, 'Itaú', '1111', DateTime(2026, 12, 1), 0, gasto: 1900)];
    expect(pagamentosCobertos([(900, 'PAGTO FATURA'), (1000, 'PAGTO FATURA')], fat), {0, 1});
    expect(pagamentosCobertos([(1900, 'PAGTO FATURA')], zerado), {0});
    expect(pagamentosCobertos([(80, 'FATURA PAGA ITAU')], fat), {0});
    expect(pagamentosCobertos([(80, 'BOLETO PORTOSEG')], fat), isEmpty);
  });

  test('sem mês anterior não há previsão', () async {
    final b = await novoBanco();
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    await b.salvarLancamento(Lancamento(data: DateTime(2026, 6, 3), descricao: 'PLANO', valor: 6000, tipo: 'saida',
        categoriaId: s['Saúde']!));
    final p = (await calcularInsights(b, 2026, 6, hoje: DateTime(2026, 6, 4))).previsao!;
    expect((p.semHistorico, p.previsto), (true, 6000.0));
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
    expect((await b.faturasPrevistas(2026, 12)).single.valor, 0);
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

  test('quadro do Início: mostra o que foi gasto na fatura, mesmo com boleto zerado ou paga adiantada', () async {
    final b = await novoBanco();
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    Fatura f(DateTime venc, double boleto, DateTime compra, double v) => Fatura('Itaú', '1111', venc,
        venc, boleto, v, itens: [ItemFatura(compra, 'MERCADO', v)]);
    await b.salvarFatura(f(DateTime(2026, 11, 1), 0, DateTime(2026, 10, 10), 80), [s['Mercado']!]);
    await b.salvarFatura(f(DateTime(2026, 12, 1), 150, DateTime(2026, 11, 15), 150), [s['Mercado']!]);
    await b.salvarLancamento(Lancamento(data: DateTime(2026, 11, 25), descricao: 'FATURA PAGA ITAU', valor: 150,
        tipo: 'saida', categoriaId: s['Cartão de crédito']!));
    final nov = await b.quadroDaFatura(2026, 11);
    expect([for (final (fat, gasto, situacao, aqui) in nov) (fat.vencimento, gasto, situacao, aqui)], [
      (DateTime(2026, 11, 1), 80.0, 'Sem pagamento no extrato · conta neste mês', true),
      (DateTime(2026, 12, 1), 150.0, '✓ Paga em 25/11 · conta neste mês', true),
    ]);
    final dez = await b.quadroDaFatura(2026, 12);
    expect([for (final (_, gasto, situacao, aqui) in dez) (gasto, situacao, aqui)],
        [(150.0, '✓ Paga em 25/11 · contou em novembro', false)]);
  });

  test('o recado da aba do cartão diz em que mês contou', () {
    expect(
        notaDoCartao(1, {1: DateTime(2026, 11, 25)}),
        'Paga em 25/11, antes do mês do vencimento: estes gastos contaram em novembro, não neste mês. '
        'Aqui você vê o que tem dentro da fatura.');
    expect(notaDoCartao(1, const {}),
        'Estes gastos já entram no total do mês, cada um na sua categoria. Aqui você vê o que tem dentro da fatura.');
  });
}
