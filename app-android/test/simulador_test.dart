// O mesmo que tests/test_simulador.py: 13º, parcelas do cartão que terminam e a conta da compra.
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/estado.dart';
import 'package:minhas_financas/simulador.dart';
import 'package:minhas_financas/telas/simulador.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

final hoje = DateTime(2027, 1, 1);
Lancamento l(DateTime d, String desc, double valor, [String tipo = 'saida', String categoria = 'Moradia']) =>
    Lancamento(data: d, descricao: desc, valor: valor, tipo: tipo, categoriaId: 1, categoria: categoria);
const base = [(2026, 7), (2026, 8), (2026, 9), (2026, 10), (2026, 11), (2026, 12)];

Future<Banco> comHistorico() async {
  final b = await novoBanco();
  final sal = (await b.categorias('entrada')).firstWhere((c) => c.nome == 'Salário').id;
  final mor = (await b.categorias('saida')).firstWhere((c) => c.nome == 'Moradia').id;
  for (final (a, m) in base) {
    await b.salvarLancamento(Lancamento(
        data: DateTime(a, m, 5), descricao: 'SALARIO EMPRESA TESTE', valor: 3000, tipo: 'entrada', categoriaId: sal));
    await b.salvarLancamento(Lancamento(
        data: DateTime(a, m, 8), descricao: 'ALUGUEL INVENTADO', valor: 900, tipo: 'saida', categoriaId: mor));
  }
  return b;
}

void main() {
  test('13º separado ou junto não infla os outros meses; aumento continua', () {
    final um = [for (final (a, m) in base) l(DateTime(a, m, 5), 'SALARIO EMPRESA TESTE', 3000, 'entrada', 'Salário')];
    final sep = [
      ...um,
      for (final m in [11, 12]) l(DateTime(2026, m, 20), 'SALARIO 13 EMPRESA TESTE', 1500, 'entrada', 'Salário')
    ];
    expect(projecao(sep, 2027, 2, hoje, soRecentes: true)!.entradas, 3000);
    final junto = [
      for (final (a, m) in base) ...[
        l(DateTime(a, m, 5), 'SALARIO EMPRESA TESTE', 2500, 'entrada', 'Salário'),
        l(DateTime(a, m, 19), 'SALARIO EMPRESA TESTE', 1900, 'entrada', 'Salário'),
      ],
      for (final m in [11, 12]) l(DateTime(2026, m, 19), 'SALARIO EMPRESA TESTE', 1500, 'entrada', 'Salário'),
    ];
    expect(projecao(junto, 2027, 2, hoje, soRecentes: true)!.entradas, 4400);
    final aumento = [
      for (final (a, m) in base) l(DateTime(a, m, 5), 'SALARIO EMPRESA TESTE', m < 11 ? 3000 : 3300, 'entrada', 'Salário')
    ];
    expect(projecao(aumento, 2027, 2, hoje, soRecentes: true)!.entradas, 3300);
  });

  test('parcelas do cartão terminam', () {
    final ls = [for (final (a, m) in base) l(DateTime(a, m, 10), 'PAGAMENTO CARTAO', 650, 'saida', 'Cartão de crédito')];
    expect(projecao(ls, 2027, 4, hoje, soRecentes: true, parcelas: (250, 0))!.saldoFim, -400);
  });

  test('a conta da compra', () {
    final liquidos = <Liquido>[for (var m = 2; m <= 13; m++) (somarMeses(2027, 1, m - 1), 100)];
    final r = aplicarCompra(liquidos, 50, 1000, 3, (2027, 2), (2027, 1));
    expect([for (final x in r.meses.take(4)) x.com], [-183.33, -416.66, -650.0, -550.0]);
    expect((r.parcela, r.primeiroNegativo, r.pior.mes), (333.33, (2027, 2), (2027, 4)));
    expect(aplicarCompra(liquidos, 500, 200, 2, (2027, 1), (2027, 1)).meses.first.com, 400);
  });

  test('a base não grava nada', () async {
    final b = await comHistorico();
    final antes = await b.db.query('config');
    final r = (await baseDaSimulacao(b, hoje))!;
    expect([for (final x in r.liquidos.take(2)) x.$2], [2100.0, 2100.0]);
    expect((r.liquidos.length, r.liquidos.first.$1), (12, (2027, 2)));
    expect((await b.db.query('config')).length, antes.length);
    expect((await b.db.query('previstos')), isEmpty);
  });

  for (final largura in [320.0, 1400.0]) {
    testWidgets('a tela simula sem estourar em $largura de largura', (t) async {
      t.view.physicalSize = Size(largura, 2000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final b = (await t.runAsync(comHistorico))!;
      await t.pumpWidget(EstadoScope(
          estado: Estado(b), child: MaterialApp(home: Scaffold(body: TelaSimulador(hoje: hoje)))));
      Future<void> esperar() async {
        for (var i = 0; i < 60; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await t.pump();
        }
      }

      await esperar();
      await t.enterText(find.byType(TextField).at(0), '300000');
      await t.enterText(find.byType(TextField).at(1), '24');
      await esperar();
      expect(find.textContaining('negativo em'), findsWidgets);
      expect(t.takeException(), isNull);
    });
  }
}
