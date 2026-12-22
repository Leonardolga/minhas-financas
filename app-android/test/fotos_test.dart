// Gera fotos das telas (flutter test --update-goldens test/fotos_test.dart) com dados inventados.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/estado.dart';
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/importador.dart';
import 'package:minhas_financas/main.dart';
import 'package:minhas_financas/telas/analises.dart';
import 'package:minhas_financas/telas/copia.dart';
import 'package:minhas_financas/telas/importar.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> fonte(String familia, List<String> arquivos) async {
  final l = FontLoader(familia);
  for (final a in arquivos) {
    l.addFont(File(a).readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await l.load();
}

// flutter test --update-goldens --dart-define=ESCURO=true test/fotos_test.dart → fotos do tema escuro
const escuro = bool.fromEnvironment('ESCURO');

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
      await l(10, 'Pagamento fatura cartão', 498.30, 'Cartão de crédito');
      final f = Fatura('Nubank', '4321', DateTime(h.year, h.month, 10), DateTime(h.year, h.month, 3), 498.30, 498.30,
          itens: [
            ItemFatura(DateTime(h.year, h.month - 1, 12), 'iFood', 64.90),
            ItemFatura(DateTime(h.year, h.month - 1, 15), 'Loja de roupas', 189.90, parcela: '02/05'),
            ItemFatura(DateTime(h.year, h.month - 1, 18), 'Spotify', 21.90),
            ItemFatura(DateTime(h.year, h.month - 1, 22), 'Supermercado Bom Preço', 221.60),
          ]);
      await banco.salvarFatura(f, [s['Alimentação']!, s['Compras']!, s['Assinaturas']!, s['Mercado']!]);
      await banco.definirOrcamento(s['Mercado']!, 800);
      await banco.definirOrcamento(s['Alimentação']!, 150);
      await banco.definirOrcamento(s['Transporte']!, 300);
      await banco.salvarMeta(Meta(nome: 'Viagem de férias', alvo: 5000, guardado: 1850, prazo: DateTime(h.year + 1, 7, 1)));
      await banco.salvarMeta(const Meta(nome: 'Reserva de emergência', alvo: 12000, guardado: 4300));
      await banco.salvarItemCalculadora(const ItemCalculadora(tipo: 'saldo', nome: 'Salário', valor: 4200));
      await banco.salvarItemCalculadora(const ItemCalculadora(tipo: 'conta', nome: 'Aluguel', valor: 1350));
      await banco.salvarItemCalculadora(const ItemCalculadora(tipo: 'conta', nome: 'Fatura do cartão', valor: 498.30));
      await banco.salvarItemCalculadora(const ItemCalculadora(tipo: 'conta', nome: 'Internet e celular', valor: 159.99));
      await banco.salvarItemCalculadora(const ItemCalculadora(tipo: 'extra', nome: 'Guardar para a viagem', valor: 600));
    });
  }

  Future<void> foto(WidgetTester t, String nome) async {
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 300));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(escuro ? 'fotos-escuro/$nome.png' : 'fotos/$nome.png'));
  }

  testWidgets('fotos das telas', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.75;
    await preparar(t);
    ThemeData tema() => ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: corPrincipal, brightness: escuro ? Brightness.dark : Brightness.light),
        fontFamily: 'Roboto',
        fontFamilyFallback: const ['NotoColorEmoji']);
    final estado = Estado(banco);
    await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: tema(), home: Casa(estado: estado)));
    await foto(t, '1-resumo');
    await t.tap(find.text('Lançamentos').last);
    await foto(t, '2-lancamentos');
    await t.tap(find.text('Lançamento').last);
    await foto(t, '3-novo');
    await t.enterText(find.byType(TextField).first, '35,00');
    await t.enterText(find.byType(TextField).at(1), 'Uber para o trabalho');
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
    await foto(t, '4-novo-sugerido');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Planejar').last);
    await foto(t, '5-orcamento');
    await t.tap(find.text('Metas'));
    await foto(t, '6-metas');
    await t.tap(find.text('Calculadora'));
    await foto(t, '7-calculadora');
    await t.tap(find.text('Mais').last);
    await foto(t, '8-mais');
    await t.tap(find.text('Importar extrato ou fatura'));
    await foto(t, '9-importar');
    // conferência de um extrato inventado
    final h = DateTime.now();
    final ext = Extrato('Bradesco', [
      Transacao(DateTime(h.year, h.month, 21), 'PIX ENVIADO MARIA SOUZA', -80),
      Transacao(DateTime(h.year, h.month, 21), 'UBER *TRIP', -18.40),
      Transacao(DateTime(h.year, h.month, 22), 'CASA DAS TINTAS LTDA', -145.00),
      Transacao(DateTime(h.year, h.month, 22), 'Supermercado Bom Preço', -230.15),
      Transacao(DateTime(h.year, h.month, 23), 'PIX RECEBIDO JOAO LIMA', 120),
    ]);
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, theme: tema(),
        home: TelaConferirExtrato(banco: banco, extrato: ext)));
    await foto(t, '10-conferir-extrato');
    late Fatura fat;
    await t.runAsync(() async => fat = await lerFatura(File('test/amostras/caixa-1col.pdf').readAsBytesSync()));
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, theme: tema(),
        home: TelaConferirFatura(banco: banco, fatura: dividirPorCartao(fat).first, parte: 'Cartão 1 de 3')));
    await foto(t, '11-conferir-fatura');
    final est = Estado(banco);
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, theme: tema(),
        home: EstadoScope(estado: est, child: const TelaAnalises())));
    await foto(t, '12-analises');
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, theme: tema(),
        home: EstadoScope(estado: est, child: const TelaCopia())));
    await foto(t, '13-copia');
  });
}
