// Prever, lançar e tirar despesas (como tests/test_previsao_cenarios.py).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final hoje = DateTime(2026, 12, 10);

Future<int> cat(Banco b, String nome, [String tipo = 'saida']) async =>
    (await b.categorias(tipo)).firstWhere((c) => c.nome == nome).id;

Future<void> lanc(Banco b, DateTime d, String desc, double valor, String categoria, [String tipo = 'saida']) async =>
    b.salvarLancamento(Lancamento(
        data: d, descricao: desc, valor: valor, tipo: tipo, categoriaId: await cat(b, categoria, tipo)));

Future<Banco> novo() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  final b = await Banco.paraTeste(db);
  for (var m = 6; m < 12; m++) {
    await lanc(b, DateTime(2026, m, 5), 'Salario Empresa', 4000, 'Salário', 'entrada');
    await lanc(b, DateTime(2026, m, 9), 'Mercado Bom', 500, 'Mercado');
    await lanc(b, DateTime(2026, m, 15), 'Internet Fibra', 100, 'Internet/Celular');
  }
  return b;
}

Future<List<Lancamento>> todos(Banco b) => b.lancamentosEntre(DateTime(2026), DateTime(2027, 12));

Future<double> fim(Banco b) async {
  final l = await todos(b);
  return diasDoMes(l, 2026, 12, await b.contas(), hoje: hoje, previstos: [
    ...await b.previstos(),
    ...await cp.previstos(b, 2026, 12, hoje),
    ...esperadosDoMes(l, 2026, 12, hoje)
  ]).saldoPrevistoFim;
}

Future<void> anotar(Banco b, String nome, double valor, String categoria, [String tipo = 'saida']) =>
    b.salvarPrevisto(
        Previsto(data: DateTime(2026, 12, 11), descricao: nome, valor: valor, tipo: tipo, categoria: categoria));

Future<double> janeiro(Banco b) async =>
    mesFuturo(await todos(b), 2027, 1, hoje, previstos: await cp.previstos(b, 2027, 1, hoje))!.totalContas;

void main() {
  for (final (tipo, categoria) in [('saida', 'Compras'), ('entrada', 'Salário')]) {
    test('previsto de $tipo lançado antes do dia não conta duas vezes', () async {
      final b = await novo();
      await anotar(b, 'Presente', 150, categoria, tipo);
      final antes = await fim(b);
      await lanc(b, hoje, 'Loja exemplo', 150, categoria, tipo);
      expect(await fim(b), antes);
    });
  }

  test('dois previstos iguais e um lançamento: sobra um', () async {
    final b = await novo();
    await anotar(b, 'Presente', 150, 'Compras');
    await anotar(b, 'Presente', 150, 'Compras');
    final antes = await fim(b);
    await lanc(b, hoje, 'Loja exemplo', 150, 'Compras');
    expect(await fim(b), antes);
  });

  for (final (nome, valor, dia, categoria) in [
    ('Academia', 100.0, 3, 'Saúde'),
    ('IPTU', 500.0, 25, 'Impostos'),
    ('Celular', 90.0, 28, 'Internet/Celular')
  ]) {
    test('conta nova ($nome) não esconde outra que se repete', () async {
      final b = await novo();
      final antes = await janeiro(b);
      await cp.adicionarItem(b, 'saida', 2027, 1, nome, valor, dia, repete: false, categoria: categoria);
      expect(await janeiro(b), antes + valor);
    });
  }

  for (final (nome, valor, dia) in [('Provedor', 100.0, 16), ('Internet de casa', 110.0, 1)]) {
    test('a mesma conta cadastrada ($nome) continua contando uma vez', () async {
      final b = await novo();
      final antes = await janeiro(b);
      await cp.adicionarItem(b, 'saida', 2027, 1, nome, valor, dia, repete: false, categoria: 'Outras despesas');
      expect(await janeiro(b), antes - 100 + valor);
    });
  }
}
