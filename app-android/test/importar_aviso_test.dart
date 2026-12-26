// No computador a tela fica ao lado do menu, num Navigator próprio. O aviso "Lendo o extrato…" abre no
// Navigator de fora: tem de fechar lá, senão fica na frente para sempre.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/estado.dart';
import 'package:minhas_financas/telas/importar.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('o aviso de leitura fecha quando a tela está num Navigator interno', (t) async {
    t.view.physicalSize = const Size(1366, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late Banco banco;
    await t.runAsync(() async {
      sqfliteFfiInit();
      final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false));
      banco = await Banco.paraTeste(db);
    });
    final estado = Estado(banco);
    late BuildContext dentro;
    await t.pumpWidget(MaterialApp(
        home: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute(
                builder: (c) {
                  dentro = c;
                  return const Scaffold(body: Text('pagina'));
                }))));
    const csv = 'data;descricao;valor\n05/12/2026;Padaria Exemplo;-12,50\n06/12/2026;Mercado Exemplo;-80,00\n';
    Future<void> passar() async {
      for (var i = 0; i < 30; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    bool? importou;
    abrirExtrato(dentro, estado, 'extrato.csv', utf8.encode(csv)).then((v) => importou = v);
    await passar();
    expect(find.text('Lendo o extrato…'), findsNothing);
    expect(find.byType(TelaConferirExtrato), findsOneWidget);

    await t.tap(find.text('Importar 2 lançamento(s)'));
    await passar();
    expect(find.text('Importando o extrato…'), findsNothing);
    expect(find.byType(TelaConferirExtrato), findsNothing);
    expect(find.text('pagina'), findsOneWidget);
    expect(importou, isTrue);
  });
}
