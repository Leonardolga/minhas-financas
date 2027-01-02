// Falta pagar em três grupos (o mesmo que tests/test_falta_grupos.py no computador).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/estado.dart';
import 'package:minhas_financas/telas/analises.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final hoje = DateTime(2027, 1, 1);
var _id = 0;

Lancamento l(int mes, int dia, String nome, double valor, [String categoria = 'PIX']) => Lancamento(
    id: _id++, data: DateTime(2026, mes, dia), descricao: 'PIX ENVIADO $nome', valor: valor, tipo: 'saida',
    categoria: categoria, categoriaId: 1, pessoa: nome);

List<Lancamento> historico() => [
      for (var m = 7; m <= 12; m++) ...[
        l(m, 26, 'Carlos Inventado', 100),
        l(m, 25, 'Cartao Inventado', 1000.0 + m * 50, 'Cartão de crédito'),
        l(m, 10, 'Consultorio Lua', 300),
        l(m, 24, 'Consultorio Lua', 300),
      ],
      for (final m in [7, 8, 9, 11]) l(m, 8, 'Ana Inventada', 250),
      for (final m in [7, 8, 9, 10]) l(m, 20, 'Escritorio Velho', 1600),
    ];

ItemFalta item(Falta f, String nome) => f.itens.singleWhere((i) => i.nome.contains(nome));

void main() {
  final ls = historico();

  test('três grupos; só as certas somam', () {
    final f = faltaPagar(ls, 2027, 1, hoje)!;
    expect({for (final i in f.itens) i.nome.replaceFirst('PIX para ', ''): i.grupo}, {
      'Carlos Inventado': 'certa',
      'Cartao Inventado': 'certa',
      'Consultorio Lua': 'pode',
      'Ana Inventada': 'pode',
      'Escritorio Velho': 'parou'
    });
    expect(f.total, 1575);
    expect(item(f, 'Lua').valor, 600);
    expect(item(f, 'Lua').marcado, false);
    expect(item(f, 'Velho').detalhe, contains('outubro'));
  });

  test('marcar soma e é lembrado', () {
    final antes = faltaPagar(ls, 2027, 1, hoje)!;
    final ana = item(antes, 'Ana'), carlos = item(antes, 'Carlos');
    final f = faltaPagar(ls, 2027, 1, hoje, marcados: {ana.chave}, tirados: {carlos.chave})!;
    expect(f.total, 1725);
    final depois = faltaPagar(ls, 2027, 1, hoje, lembra: {ana.conta!: true, carlos.conta!: false})!;
    expect(item(depois, 'Ana').grupo, 'certa');
    expect(item(depois, 'Ana').marcado, true);
    expect(item(depois, 'Carlos').grupo, 'pode');
    expect(item(depois, 'Carlos').marcado, false);
  });

  test('o calendário só mostra o que conta', () {
    final f = faltaPagar(ls, 2027, 1, hoje)!;
    final esperados = esperadosDoMes(ls, 2027, 1, hoje);
    expect(ajustarEsperados(esperados, {}, {}, f).length, 2);
    final lua = item(f, 'Lua');
    final g = faltaPagar(ls, 2027, 1, hoje, marcados: {lua.chave})!;
    final es = ajustarEsperados(esperados, {}, {}, g);
    expect([for (final e in es) if (e.descricao.contains('Lua')) e.valor], [600]);
  });

  testWidgets('a lista mostra os grupos e marcar fica guardado (celular de 320)', (t) async {
    t.view.physicalSize = const Size(320, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final b = (await t.runAsync(() async {
      sqfliteFfiInit();
      return Banco.paraTeste(await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false)));
    }))!;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: ListaFalta(Estado(b), faltaPagar(ls, 2027, 1, hoje)!)))));
    expect(find.text('✅ Contas certas'), findsOneWidget);
    expect(find.text('❔ Pode acontecer'), findsOneWidget);
    expect(find.textContaining('Escritorio'), findsNothing);
    await t.tap(find.text('Parou de vir (1)'));
    await t.pump();
    expect(find.textContaining('Escritorio'), findsOneWidget);
    await t.tap(find.byType(Checkbox).at(2)); // a primeira do "pode acontecer"
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
    final (marcados, lembra) = (await t.runAsync(() => b.marcasFalta(DateTime.now().year, DateTime.now().month)))!;
    expect(marcados.length, 1);
    expect(lembra.values.toList(), [true]);
    expect(t.takeException(), isNull);
  });
}
