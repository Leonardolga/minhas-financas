// O mesmo que tests/test_auditoria.py: fatura importada x pagamento de costume e o pior dia do "Posso comprar?".
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/insights.dart';
import 'package:minhas_financas/simulador.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final hoje = DateTime(2027, 1, 10);
const cartao = 'Cartão de crédito';
typedef Linha = (int, String, double, String, String);

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  return Banco.paraTeste(await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false)));
}

Future<int> cat(Banco b, String nome, [String tipo = 'saida']) async =>
    (await b.categorias(tipo)).firstWhere((c) => c.nome == nome).id;

Future<void> mesAMes(Banco b, List<Linha> linhas, {int? conta}) async {
  for (var k = 1; k <= 6; k++) {
    for (final (dia, desc, valor, tipo, c) in linhas) {
      await b.salvarLancamento(Lancamento(
          data: DateTime(2027, 1 - k, dia), descricao: desc, valor: valor, tipo: tipo,
          categoriaId: await cat(b, c, tipo), contaId: conta));
    }
  }
}

Future<void> fatura(Banco b, int a, int m, double valor, {String banco = 'Banco Teste', int dia = 15}) async =>
    b.salvarFatura(
        Fatura(banco, '0000', DateTime(a, m, dia), DateTime(a, m, 5), valor, valor,
            itens: [ItemFatura(DateTime(a, m - 1, 20), 'LOJA INVENTADA', valor)]),
        [await cat(b, 'Lazer')]);

Future<double> contado(Banco b) async {
  final ls = await b.lancamentosEntre(DateTime(1900), DateTime(2200));
  final falta = faltaPagar(ls, 2027, 1, hoje, categoriasFixas: await b.categoriasFixas())!;
  return cartaoJaContado(falta.itens, await b.faturasPrevistas(), 2027, 1);
}

Future<Banco> comSaldo([double saldo = 1600]) async {
  final b = await novoBanco();
  final id = await b.salvarConta(Conta(nome: 'Itaú', banco: 'Itaú', saldo: saldo, saldoData: hoje));
  await mesAMes(b, [
    (25, 'SALARIO EMPRESA TESTE', 3000, 'entrada', 'Salário'),
    (5, 'ALUGUEL CASA TESTE', 1500, 'saida', 'Moradia'),
    (12, 'MERCADO INVENTADO', 800, 'saida', 'Mercado'),
  ], conta: id);
  return b;
}

Future<Simulacao> simular(Banco b, double valor, (int, int) primeira, {double? mais}) async {
  final base = (await baseDaSimulacao(b, hoje))!;
  return simularCompra(base, valor, 1, primeira, (2027, 1), saldo: mais == null ? null : base.saldo + mais);
}

void main() {
  const pagamento = (15, 'PAGAMENTO FATURA CARTAO', 620.0, 'saida', cartao);

  test('fatura em aberto não soma com o pagamento esperado', () async {
    for (final valor in [620.0, 1900.0]) {
      final b = await novoBanco();
      await mesAMes(b, [pagamento]);
      expect(await contado(b), 0);
      await fatura(b, 2027, 1, valor);
      expect(await contado(b), 620);
      final p = (await calcularInsights(b, 2027, 1, hoje: hoje)).previsao!;
      expect((p.jaGasto, p.previsto, p.naFatura), (valor, valor, 620.0));
    }
  });

  test('dois cartões: só desconta o da fatura importada', () async {
    final b = await novoBanco();
    await mesAMes(b, [(15, 'PAG FATURA NUBANK', 300, 'saida', cartao), (16, 'PAG FATURA SANTANDER', 800, 'saida', cartao)]);
    await fatura(b, 2027, 1, 900, banco: 'Nubank');
    expect(await contado(b), 300);
  });

  test('sem banco no nome, vale o que pagou as faturas anteriores', () async {
    final b = await novoBanco();
    await mesAMes(b, [(15, 'DEBITO AUT ALFA', 300, 'saida', cartao), (16, 'DEBITO AUT BETA', 800, 'saida', cartao)]);
    for (final m in [10, 11, 12]) {
      await fatura(b, 2026, m, 300);
    }
    await fatura(b, 2027, 1, 820);
    expect(await contado(b), 300);
  });

  test('fatura já paga e fatura do mês que vem não descontam nada neste', () async {
    final b = await novoBanco();
    await mesAMes(b, [(8, 'PAG FATURA NUBANK', 300, 'saida', cartao), (16, 'PAG FATURA SANTANDER', 800, 'saida', cartao)]);
    await fatura(b, 2027, 1, 300, banco: 'Nubank', dia: 10);
    await fatura(b, 2027, 2, 800, banco: 'Santander');
    await b.salvarLancamento(Lancamento(data: DateTime(2027, 1, 8), descricao: 'PAG FATURA NUBANK', valor: 300,
        tipo: 'saida', categoriaId: await cat(b, cartao)));
    expect(await contado(b), 0);
  });

  test('avisa quando fica negativo no meio do mês', () async {
    final b = await comSaldo(); // em 12/02 sobram 1.500, antes do salário
    final r = await simular(b, 2000, (2027, 2));
    expect(r.primeiroNegativo, (2027, 2));
    expect((r.pior.menor, r.pior.dia, r.meses.first.com), (-500.0, DateTime(2027, 2, 12), 2500.0));
    expect((await simular(b, 1400, (2027, 2))).primeiroNegativo, isNull);
  });

  test('avisa quando o negativo é no mês de hoje', () async {
    final b = await comSaldo(); // em 12/01 sobram 800
    final r = await simular(b, 1000, (2027, 1));
    expect((r.primeiroNegativo, r.pior.menor, r.meses.first.mes), ((2027, 1), -200.0, (2027, 1)));
    expect((await simular(b, 1000, (2027, 2))).meses.first.mes, (2027, 2));
    final mais = await simular(b, 1000, (2027, 1), mais: 500); // o saldo digitado desloca o mês inteiro
    expect((mais.primeiroNegativo, mais.pior.menor), (null, 300.0));
  });

  test('diz se já ficaria negativo sem a compra', () async {
    expect((await simular(await comSaldo(-900), 10, (2027, 1))).semNegativo, (2027, 1));
  });

  test('a fatura importada entra na conta, no lugar do pagamento de costume', () async {
    final b = await comSaldo();
    var antes = (await baseDaSimulacao(b, hoje))!;
    await fatura(b, 2027, 1, 500);
    expect((await baseDaSimulacao(b, hoje))!.saldo, antes.saldo - 500); // em aberto neste mês
    await mesAMes(b, [(15, 'PAGAMENTO FATURA CARTAO', 500, 'saida', cartao)]);
    antes = (await baseDaSimulacao(b, hoje))!;
    await fatura(b, 2027, 2, 900);
    final depois = (await baseDaSimulacao(b, hoje))!;
    expect(antes.liquidos.first.$2 - depois.liquidos.first.$2, closeTo(400, 0.001));
    expect(depois.liquidos.skip(1), antes.liquidos.skip(1));
  });

  test('a projeção mostra a fatura no dia do vencimento', () async {
    final b = await comSaldo();
    final p = projecao(await b.lancamentosEntre(DateTime(1900), DateTime(2200)), 2027, 2, hoje,
        soRecentes: true, faturas: [FaturaPrevista('Fatura Teste', DateTime(2027, 2, 15), 900)])!;
    final x = p.dias[14].postos.single;
    expect((x.descricao, x.valor, x.fatura, p.previstosSaidas), ('Fatura Teste', 900.0, true, 900.0));
  });
}
