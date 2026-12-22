// Gera fotos das telas (flutter test --update-goldens test/fotos_test.dart) com dados inventados.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/estado.dart';
import 'package:minhas_financas/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> fonte(String familia, List<String> arquivos) async {
  final l = FontLoader(familia);
  for (final a in arquivos) {
    l.addFont(File(a).readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await l.load();
}

void main() {
  const f = '/opt/flutter/bin/cache/artifacts/material_fonts';
  late Banco banco;

  setUpAll(() async {
    await fonte('Roboto', ['$f/Roboto-Regular.ttf', '$f/Roboto-Medium.ttf', '$f/Roboto-Bold.ttf']);
    await fonte('MaterialIcons', ['$f/MaterialIcons-Regular.otf']);
    if (File('/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf').existsSync()) {
      await fonte('NotoColorEmoji', ['/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf']);
    }
  });

  Future<void> preparar(WidgetTester t) async {
    await t.runAsync(() async {
      sqfliteFfiInit();
      final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false));
      banco = await Banco.paraTeste(db);
      final s = {for (final c in await banco.categorias('saida')) c.nome: c.id};
      final e = {for (final c in await banco.categorias('entrada')) c.nome: c.id};
      final h = DateTime.now();
      Future<void> l(int dia, String d, double v, String cat, [String tipo = 'saida']) => banco.salvarLancamento(
          Lancamento(data: DateTime(h.year, h.month, dia), descricao: d, valor: v, tipo: tipo,
              categoriaId: (tipo == 'saida' ? s : e)[cat]!));
      await l(5, 'Salário', 4200, 'Salário', 'entrada');
      await l(5, 'Aluguel', 1350, 'Moradia');
      await l(6, 'Supermercado Bom Preço', 412.80, 'Mercado');
      await l(8, 'Uber', 23.50, 'Transporte');
      await l(9, 'Padaria Central', 18.90, 'Alimentação');
      await l(10, 'Netflix', 44.90, 'Assinaturas');
      await l(12, 'Drogaria Saúde', 67.30, 'Farmácia');
      await l(14, 'Posto Avenida', 180, 'Transporte');
      await l(15, 'Vivo', 59.99, 'Internet/Celular');
      await l(16, 'Restaurante Sabor', 96.40, 'Alimentação');
      await l(18, 'Cinema', 52, 'Lazer');
      await l(19, 'Supermercado Bom Preço', 230.15, 'Mercado');
      await l(20, 'Rendimento poupança', 31.20, 'Rendimentos', 'entrada');
    });
  }

  Future<void> foto(WidgetTester t, String nome) async {
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 300));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('fotos/$nome.png'));
  }

  testWidgets('fotos das telas', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.75;
    await preparar(t);
    ThemeData tema() => ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: corPrincipal),
        fontFamily: 'Roboto',
        fontFamilyFallback: const ['NotoColorEmoji']);
    final estado = Estado(banco);
    await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: tema(), home: Casa(estado: estado)));
    await foto(t, '1-resumo');
    await t.tap(find.text('Lançamentos').last);
    await foto(t, '2-lancamentos');
    await t.tap(find.byType(FloatingActionButton));
    await foto(t, '3-novo');
    await t.enterText(find.byType(TextField).first, '35,00');
    await t.enterText(find.byType(TextField).at(1), 'Uber para o trabalho');
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
    await foto(t, '4-novo-sugerido');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Categorias').last);
    await foto(t, '5-categorias');
    await t.tap(find.text('Ajustes').last);
    await foto(t, '6-ajustes');
  });
}
