// Calendário do mês e projeção do mês seguinte (dados inventados; mesmas contas do test_calendario.py).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/nomes.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';

Lancamento L(DateTime d, String desc, double valor,
        {String tipo = 'saida', String cat = 'Outras despesas', int conta = 1, String? pessoa, bool interna = false}) =>
    Lancamento(data: d, descricao: desc, valor: valor, tipo: tipo, categoriaId: 1, categoria: cat, contaId: conta,
        pessoa: pessoa, interna: interna);

List<Lancamento> tresMeses() {
  final ls = <Lancamento>[];
  for (final (m, luz, cartao) in [(1, 180.0, 900.0), (2, 190.0, 1400.0), (3, 185.0, 600.0)]) {
    ls.addAll([
      L(DateTime(2026, m, 5), 'SALARIO EMPRESA X', 4000, tipo: 'entrada', cat: 'Salário'),
      L(DateTime(2026, m, 10), 'ALUGUEL APTO', 1500, cat: 'Moradia'),
      L(DateTime(2026, m, 12), 'CIA LUZ TESTE', luz, cat: 'Contas e serviços'),
      L(DateTime(2026, m, 15), 'PAGTO CARTAO', cartao, cat: 'Cartão de crédito'),
      L(DateTime(2026, m, 20), 'TRANSF POUPANCA', 300, cat: 'Poupança'),
      L(DateTime(2026, m, 3), 'MERCADO A', 200, cat: 'Mercado'),
      L(DateTime(2026, m, 17), 'MERCADO B', 100, cat: 'Mercado'),
      L(DateTime(2026, m, 8), 'PIX ENVIADO', 120, cat: 'PIX', pessoa: 'Fulana Inventada'),
    ]);
  }
  ls.add(L(DateTime(2026, 2, 25), 'VENDA AVULSA', 600, tipo: 'entrada', cat: 'Outras receitas'));
  return ls;
}

void main() {
  test('fechamento compara o previsto e exceção sai da projeção', () {
    Lancamento s(int mes, int dia, String desc, double valor, {int? fixa}) => Lancamento(
        id: mes * 100 + dia, data: DateTime(2026, mes, dia), descricao: desc, valor: valor, tipo: 'saida',
        categoriaId: 1, categoria: 'Lazer', contaId: 1, fixa: fixa);
    List<Lancamento> ls({int? clube}) => [
          for (final m in [1, 2, 3]) s(m, 8, 'ACADEMIA INVENTADA', 100),
          for (final m in [1, 2, 3]) s(m, 12, 'CLUBE INVENTADO', 50, fixa: clube),
          s(4, 8, 'ACADEMIA INVENTADA', 130),
          s(4, 20, 'CONSERTO INVENTADO', 700),
        ];
    final r = fechamento(ls(), 2026, 4, DateTime(2026, 5, 3))!;
    expect(r.linhas.map((x) => x.situacao).toList(), ['veio maior', 'não veio']);
    expect(r.fora.single.valor, 700);
    expect(r.real, 830);
    expect(projecao(ls(clube: 2), 2026, 5, DateTime(2026, 5, 3))!.recorrentes.length, 1);
  });

  test('despesa que não veio nos 2 últimos meses vira sugestão', () {
    final ls = [
      for (final m in [1, 2, 3]) L(DateTime(2026, m, 5), 'CLUBE INVENTADO', 90, cat: 'Lazer'),
      for (final m in [1, 2, 3, 4]) L(DateTime(2026, m, 8), 'ACADEMIA INVENTADA', 100, cat: 'Lazer'),
      for (final m in [1, 2, 4]) L(DateTime(2026, m, 9), 'CURSO INVENTADO', 50, cat: 'Lazer'),
    ];
    final p = projecao(ls, 2026, 5, DateTime(2026, 5, 2), soRecentes: true)!;
    expect(p.recorrentes.length, 1);
    expect(p.sugestoes.map((r) => r.valor).toList()..sort(), [50.0, 90.0]);
    final sem = projecao(ls, 2026, 5, DateTime(2026, 5, 2))!;
    expect(sem.recorrentes.length, 3);
    expect(sem.sugestoes, isEmpty);
  });

  test('saldo dia a dia a partir do saldo da conta', () {
    final contas = [Conta(id: 1, nome: 'Banco Teste', saldo: 1000, saldoData: DateTime(2026, 3, 31))];
    final ls = [
      L(DateTime(2026, 3, 5), 'SALARIO EMPRESA X', 3000, tipo: 'entrada', cat: 'Salário'),
      L(DateTime(2026, 3, 10), 'ALUGUEL', 1500, cat: 'Moradia'),
      L(DateTime(2026, 3, 20), 'MERCADO BOM', 2600, cat: 'Mercado'),
    ];
    final r = diasDoMes(ls, 2026, 3, contas);
    expect(r.saldoDaConta, isTrue);
    expect(r.saldoInicio, 2100);
    expect(r.dias[4].entradas, 3000);
    expect(r.dias[4].saldo, 5100);
    expect(r.dias[9].saldo, 3600);
    expect(r.dias[30].saldo, 1000);
    expect(r.saldoFim, 1000);
    expect(r.menor, (DateTime(2026, 3, 20), 1000.0));
  });

  test('sem saldo vira sobra do mês e pode ficar negativa; dias futuros sem saldo', () {
    final ls = [
      L(DateTime(2026, 3, 2), 'LOJA', 500),
      L(DateTime(2026, 3, 5), 'SALARIO', 800, tipo: 'entrada', cat: 'Salário'),
      L(DateTime(2026, 3, 6), 'TRANSF ENTRE CONTAS', 200, cat: 'Transferência entre contas', interna: true),
    ];
    final r = diasDoMes(ls, 2026, 3, const [], hoje: DateTime(2026, 3, 15));
    expect(r.saldoDaConta, isFalse);
    expect(r.dias[1].saldo, -500);
    expect(r.dias[4].saldo, 300);
    expect(r.dias[5].saidas, 0); // entre as próprias contas não é gasto
    expect(r.dias[14].saldo, 300);
    expect(r.dias[15].saldo, 300);
    expect(r.dias[15].projetado, isTrue);
    expect(r.dias[14].projetado, isFalse);
  });

  test('meses de base pulam o mês de hoje', () {
    expect(mesesBase(2027, 1, DateTime(2026, 12, 23)), [for (var m = 6; m < 12; m++) (2026, m)]);
    expect(mesesBase(2026, 12, DateTime(2027, 2, 1)), [for (var m = 6; m < 12; m++) (2026, m)]);
  });

  test('projeção põe cada conta no dia e separa fixa de variável', () {
    final p = projecao(tresMeses(), 2026, 4, DateTime(2026, 4, 2), saldoInicio: 1000)!;
    expect(p.base, [(2026, 1), (2026, 2), (2026, 3)]);
    final rec = {for (final r in p.recorrentes) r.nome: r};
    expect(rec['ALUGUEL APTO']?.grupo ?? rec['Aluguel Apto']?.grupo, 'fixa');
    final porCat = {for (final r in p.recorrentes) r.categoria: r};
    expect(porCat['Moradia']!.dia, 10);
    expect(porCat['Contas e serviços']!.grupo, 'fixa');
    expect(porCat['Contas e serviços']!.valor, 185);
    expect(porCat['Cartão de crédito']!.grupo, 'variavel');
    expect(porCat['Cartão de crédito']!.valor, 900);
    expect(porCat['Poupança']!.grupo, 'poupanca');
    expect(rec['PIX para Fulana Inventada']!.grupo, 'fixa');
    expect(porCat['Salário']!.grupo, 'entrada');
    expect(porCat['Salário']!.dia, 5);
    expect(p.diaADia, 295); // completa o total do mês do meio (3.300)
    expect(p.entradas, 4000);
    expect(p.outrasEntradasMedia, 200);
    const gastos = 3300;
    expect(p.saldoFim, closeTo(1000 + 4000 - gastos, 0.01));
    expect(p.dias[9].saidas.round(), 1510);
  });

  test('projeção avisa quando o saldo fica negativo; sem dados não projeta', () {
    final p = projecao(tresMeses(), 2026, 4, DateTime(2026, 4, 2))!;
    expect(p.negativoEm, DateTime(2026, 4, 1));
    expect(projecao(const [], 2026, 4, DateTime(2026, 4, 2)), isNull);
    final um = projecao([L(DateTime(2026, 3, 10), 'ALUGUEL APTO', 1500, cat: 'Moradia')], 2026, 4, DateTime(2026, 4, 2))!;
    expect(um.recorrentes, isEmpty);
    expect(um.diaADia, 1500);
  });

  test('entrada que vem duas vezes por mês vira duas contas', () {
    final ls = <Lancamento>[];
    for (final m in [1, 2, 3]) {
      ls.addAll([
        L(DateTime(2026, m, 15), 'SALARIO EMPRESA X', 1600, tipo: 'entrada', cat: 'Salário'),
        L(DateTime(2026, m, m == 2 ? 27 : 30), 'SALARIO EMPRESA X', 2400, tipo: 'entrada', cat: 'Salário'),
        L(DateTime(2026, m, 4), 'MERCADO BOM', 150, cat: 'Mercado'),
        L(DateTime(2026, m, 18), 'MERCADO BOM', 150, cat: 'Mercado'),
      ]);
    }
    final p = projecao(ls, 2026, 4, DateTime(2026, 4, 2))!;
    expect([for (final r in p.recorrentes.where((r) => r.tipo == 'entrada')) (r.dia, r.valor)], [(15, 1600.0), (30, 2400.0)]);
    expect(p.entradas, 4000);
    expect(p.diaADia, 300);
  });

  test('sem saldo do banco, o mês começa com o saldo final do mês anterior', () {
    final ls = [
      L(DateTime(2026, 2, 5), 'SALARIO', 3000, tipo: 'entrada', cat: 'Salário'),
      L(DateTime(2026, 2, 10), 'LOJA', 1000),
      L(DateTime(2026, 2, 11), 'ENTRE CONTAS', 500, interna: true),
      L(DateTime(2026, 3, 2), 'LOJA', 500),
    ];
    expect(diasDoMes(ls, 2026, 2, const []).saldoFim, 2000);
    final mar = diasDoMes(ls, 2026, 3, const []);
    expect(mar.saldoInicio, 2000);
    expect(mar.dias[0].saldo, 2000);
    expect(mar.dias[1].saldo, 1500);
  });

  test('previstos entram nos dias que ainda não chegaram e na projeção', () {
    final ls = [L(DateTime(2026, 3, 5), 'SALARIO', 1000, tipo: 'entrada', cat: 'Salário')];
    final prev = [
      Previsto(id: 1, data: DateTime(2026, 3, 20), descricao: 'Conserto do carro', valor: 300, tipo: 'saida'),
      Previsto(id: 2, data: DateTime(2026, 3, 2), descricao: 'Já passou', valor: 50, tipo: 'saida'),
      Previsto(id: 3, data: DateTime(2026, 4, 10), descricao: 'Presente', valor: 80, tipo: 'saida'),
    ];
    final r = diasDoMes(ls, 2026, 3, const [], hoje: DateTime(2026, 3, 15), previstos: prev);
    expect(r.saldoFim, 1000);
    expect(r.saidas, 0);
    expect(r.dias[1].saidas, 0);
    expect(r.dias[15].saldo, 1000);
    expect(r.dias[15].projetado, isTrue);
    expect(r.dias[19].saldo, 700);
    expect(r.dias[19].postos.single.descricao, 'Conserto do carro');
    expect(r.saldoPrevistoFim, 700);
    expect(diasDoMes(ls, 2026, 3, const [], hoje: DateTime(2026, 3, 15)).dias[19].saldo, 1000); // sem previsto: o saldo de hoje segue
    final base = projecao(tresMeses(), 2026, 4, DateTime(2026, 4, 2), saldoInicio: 1000)!;
    final p = projecao(tresMeses(), 2026, 4, DateTime(2026, 4, 2), saldoInicio: 1000, previstos: prev)!;
    expect(p.postos.map((x) => x.descricao), ['Presente']);
    expect(p.saldoFim, closeTo(base.saldoFim - 80, 0.01));
    expect(p.dias[9].saidas, closeTo(base.dias[9].saidas + 80, 0.01));
  });

  test('esperados do mês: o que se repete e ainda não veio (igual ao PC)', () {
    final ls = <Lancamento>[
      for (final m in [9, 10, 11]) ...[
        L(DateTime(2026, m, 5), 'SALARIO EMPRESA X', 3000, tipo: 'entrada', cat: 'Salário'),
        L(DateTime(2026, m, 27), 'PIX ENVIADO FULANO', 100, cat: 'PIX', pessoa: 'Fulano'),
        L(DateTime(2026, m, 10), 'LUZ', 150, cat: 'Contas e serviços'),
      ],
      L(DateTime(2026, 12, 5), 'SALARIO EMPRESA X', 3000, tipo: 'entrada', cat: 'Salário'),
    ];
    final hoje = DateTime(2026, 12, 23);
    final es = esperadosDoMes(ls, 2026, 12, hoje);
    expect(es.map((e) => (e.data.day, e.descricao)), [(27, 'PIX para Fulano')]);
    expect(es.single.esperado, isTrue);
    final r = diasDoMes(ls, 2026, 12, const [], hoje: hoje, previstos: es);
    expect(r.dias[26].saidas, 100);
    expect(r.saidas, 0);
    expect(r.saldoPrevistoFim, r.saldoFim - 100);
    ls.add(L(DateTime(2026, 12, 20), 'PIX ENVIADO FULANO', 100, cat: 'PIX', pessoa: 'Fulano'));
    expect(esperadosDoMes(ls, 2026, 12, hoje), isEmpty);
    expect(esperadosDoMes(ls, 2026, 11, hoje), isEmpty);
  });

  test('salário em duas partes com nome que muda; compra grande fica fora do dia a dia', () {
    Lancamento sal(int m, int d, double v, String nome) =>
        L(DateTime(2026, m, d), 'SALÁRIO ACME $nome', v, tipo: 'entrada', cat: 'Salário');
    final ls = [
      sal(9, 4, 2500, 'BR TECNOLOGIA'), sal(9, 18, 1900, 'BR TECNOLOGIA'),
      sal(10, 6, 2500, 'BR TECNOLOGIA'), sal(10, 20, 1900, 'BRASIL TECNOLOGIA'),
      sal(11, 6, 2500, 'BRASIL TECNOLOGIA'), sal(11, 19, 1900, 'BRASIL TECNOLOGIA'),
      L(DateTime(2026, 9, 8), 'PADARIA', 40), L(DateTime(2026, 10, 8), 'LANCHE', 60),
      L(DateTime(2026, 11, 30), 'CONSERTO', 2500),
    ];
    final p = projecao(ls, 2027, 1, DateTime(2026, 12, 23))!;
    expect([for (final r in p.recorrentes) (r.dia, r.valor)], [(6, 2500.0), (20, 1900.0)]);
    expect([for (final l in p.grandes) l.valor], [2500.0]);
  });

  test('salário com nome diferente não conta em dobro; PIX 2 vezes em 6 meses não é certo', () {
    final ls = [
      for (var m = 6; m < 12; m++)
        L(DateTime(2026, m, 5), m < 8 ? 'SALARIO REMUNERACAO' : 'SALARIO EMPRESA X', 4000, tipo: 'entrada', cat: 'Salário'),
      for (final m in [6, 8])
        L(DateTime(2026, m, 9), 'PIX RECEBIDO', 700, tipo: 'entrada', cat: 'PIX', pessoa: 'Beltrano Inventado'),
    ];
    final p = projecao(ls, 2027, 1, DateTime(2026, 12, 23))!;
    expect([for (final r in p.recorrentes) r.valor], [4000.0]);
  });

  test('falta pagar lista o que falta e respeita os ajustes (igual ao PC)', () {
    final ls = [
      for (var m = 6; m < 12; m++) ...[
        L(DateTime(2026, m, 10), 'ALUGUEL APTO', 1500, cat: 'Moradia'),
        L(DateTime(2026, m, 27), 'PIX ENVIADO', 100, cat: 'PIX', pessoa: 'Beltrano Inventado'),
        L(DateTime(2026, m, 8), 'PIX ENVIADO', 300, cat: 'Saúde', pessoa: 'Sicrana Inventada'),
        L(DateTime(2026, m, 22), 'PIX ENVIADO', 300, cat: 'Saúde', pessoa: 'Sicrana Inventada'),
      ],
      L(DateTime(2026, 12, 10), 'ALUGUEL APTO', 1500, cat: 'Moradia'),
      L(DateTime(2026, 12, 15), 'PIX ENVIADO', 300, cat: 'Saúde', pessoa: 'Sicrana Inventada'),
    ];
    final anotado = [Previsto(id: 1, data: DateTime(2026, 12, 31), descricao: 'Presente', valor: 80, tipo: 'saida')];
    var f = faltaPagar(ls, 2026, 12, DateTime(2026, 12, 18), previstos: anotado)!;
    expect(f.itens.map((i) => i.nome), containsAll(['PIX para Beltrano Inventado', 'PIX para Sicrana Inventada', 'Presente']));
    expect(f.total, 480);
    final presente = f.itens.firstWhere((i) => i.nome == 'Presente').chave;
    final outro = f.itens.firstWhere((i) => i.nome.contains('Beltrano')).chave;
    f = faltaPagar(ls, 2026, 12, DateTime(2026, 12, 18),
        previstos: anotado, tirados: {presente}, valores: {outro: 150})!;
    expect(f.total, 450);
    expect(faltaPagar(ls, 2026, 11, DateTime(2026, 12, 18)), isNull);
  });

  test('compra do mês separada do pedido extra (igual ao PC)', () {
    final ls = [
      L(DateTime(2026, 9, 5), 'MERCADO BOM', 600), L(DateTime(2026, 9, 17), 'MERCADO BOM', 45),
      L(DateTime(2026, 10, 6), 'MERCADO BOM', 620), L(DateTime(2026, 10, 25), 'MERCADO BOM', 80),
      L(DateTime(2026, 11, 5), 'MERCADO BOM', 610),
    ];
    final p = projecao(ls, 2027, 1, DateTime(2026, 12, 23))!;
    expect([for (final r in p.recorrentes) (r.dia, r.valor, r.grupo)], [(5, 610.0, 'fixa')]);
  });

  test('a frequência vale também para as entradas', () {
    Lancamento entrada(int m, double v, {int? fixa, String nome = 'PIX RECEBIDO PESSOA INVENTADA', int dia = 9}) =>
        Lancamento(
            data: DateTime(2026, m, dia), descricao: nome, valor: v, tipo: 'entrada', categoriaId: 1,
            categoria: 'PIX', fixa: fixa, pessoa: nome.startsWith('PIX') ? 'Pessoa Inventada' : null);
    List<double> previstas(List<Lancamento> l) => [
          for (final r in projecao(l, 2027, 1, DateTime(2026, 12, 20))!.recorrentes)
            if (r.tipo == 'entrada') r.valor
        ];
    final base = [for (var m = 6; m <= 11; m++) entrada(m, 140)];
    expect(previstas(base), [140]);
    expect(previstas([...base.take(5), entrada(11, 140, fixa: 0)]), isEmpty);
    expect(previstas([entrada(11, 90, fixa: 1, dia: 5)]), [90]);
    expect(previstas([...base, entrada(12, 300, fixa: 1, nome: 'ALUGUEL RECEBIDO INVENTADO')]), [300, 140]);
  });

  test('o que entra em "outros" pode ser listado', () {
    Lancamento l(int dia, String d, double v, String tipo, {bool interna = false}) => Lancamento(
        data: DateTime(2026, 6, dia), descricao: d, valor: v, tipo: tipo, categoriaId: 1, interna: interna);
    final s = saldoDoMes([l(3, 'PADARIA', 20, 'saida'), l(4, 'PARA MINHA CONTA', 100, 'saida', interna: true)], 2026, 6);
    expect([for (final x in s.internos) x.descricao], ['PARA MINHA CONTA']);
  });

  test('pagamento de fatura sem nome de banco entra na previsão, como no computador', () {
    final ls = [for (final m in [3, 4, 5]) L(DateTime(2026, m, 10), 'PAGAMENTO DE FATURA', 500, cat: 'Cartão de crédito')];
    final p = projecao(ls, 2026, 7, DateTime(2026, 6, 1))!;
    expect([for (final r in p.recorrentes) (r.valor, r.dia)], [(500, 10)]);
    expect(chaveNome('PAGAMENTO DE FATURA'), 'PAGAMENTO DE FATURA');
  });
}
