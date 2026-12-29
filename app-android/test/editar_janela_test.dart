// No computador, editar um lançamento abre uma janela como a do programa: data digitada, salvar e fechar.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/estado.dart';
import 'package:minhas_financas/telas/editar.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('a janela edita a data e salva', (t) async {
    t.view.physicalSize = const Size(1366, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late Banco banco;
    late Lancamento l;
    await t.runAsync(() async {
      sqfliteFfiInit();
      final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false));
      banco = await Banco.paraTeste(db);
      final cat = (await banco.categorias('saida')).first;
      await banco.salvarLancamento(Lancamento(
          data: DateTime(2026, 12, 18), descricao: 'Padaria Exemplo', valor: 12.5, tipo: 'saida', categoriaId: cat.id));
      l = (await banco.lancamentos(2026, 12)).single;
    });
    final estado = Estado(banco);
    late BuildContext dentro;
    await t.pumpWidget(MaterialApp(
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: Builder(builder: (c) {
          dentro = c;
          return const SizedBox();
        }))));
    Future<void> passar() async {
      for (var i = 0; i < 15; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    abrirEditor(dentro, estado, l);
    await passar();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('➕ Criar categoria nova'), findsOneWidget);
    await t.tap(find.byTooltip('Abrir o calendário'));
    await passar();
    expect(find.text('Cancelar'), findsOneWidget); // calendário em português
    await t.tap(find.text('Cancelar'));
    await passar();
    await t.enterText(find.widgetWithText(TextField, '18/12/2026'), '19/12/2026');
    await t.tap(find.text('Salvar'));
    await passar();
    expect(find.byType(Dialog), findsNothing);
    await t.runAsync(() async => expect((await banco.lancamentos(2026, 12)).single.data, DateTime(2026, 12, 19)));
  });
}
