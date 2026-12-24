// Gera fotos das telas (flutter test --update-goldens test/fotos_test.dart) com dados inventados.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/cores.dart';
import 'package:minhas_financas/bloqueio.dart';
import 'package:minhas_financas/telas/boas_vindas.dart';
import 'package:minhas_financas/estado.dart';
import 'package:minhas_financas/telas/categorias.dart';
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/importador.dart';
import 'package:minhas_financas/main.dart';
import 'package:minhas_financas/telas/ajuda.dart';
import 'package:minhas_financas/telas/analises.dart';
import 'package:minhas_financas/telas/contas.dart';
import 'package:minhas_financas/telas/graficos.dart';
import 'package:minhas_financas/telas/perfis.dart';
import 'package:minhas_financas/telas/pix.dart';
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
const grande = bool.fromEnvironment('GRANDE');
// TABLET=true: tablet em pé (800 x 1280 dp); com DEITADO=true, deitado (1280 x 800 dp)
const tablet = bool.fromEnvironment('TABLET');
const deitado = bool.fromEnvironment('DEITADO');
String pastaFotos() => tablet
    ? (deitado ? 'fotos-tablet-deitado' : 'fotos-tablet')
    : grande ? 'fotos-grande' : escuro ? 'fotos-escuro' : 'fotos';

final _listaRolavel = find.byWidgetPredicate((w) =>
    w is Scrollable && w.axisDirection == AxisDirection.down && w.physics is! NeverScrollableScrollPhysics).last;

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
      await l(9, 'LOJA ZYX COMERCIO', 74.90, 'Outras despesas');
      await l(17, 'PAG*QWERTY LTDA', 32.00, 'Outras despesas');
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
      await banco.salvarMeta(Meta(nome: 'Viagem de férias', alvo: 5000, guardado: 1850, prazo: DateTime(h.year + 1, 7, 1),
          usarPoupanca: true, parte: 60, criada: DateTime(h.year, h.month, 1)));
      await banco.salvarMeta(Meta(nome: 'Reserva de emergência', alvo: 12000, guardado: 4300, usarPoupanca: true,
          parte: 40, criada: DateTime(h.year, h.month, 1)));
      await banco.salvarLancamento(Lancamento(data: DateTime(h.year, h.month, 6), descricao: 'Transferência para a poupança',
          valor: 400, tipo: 'saida', categoriaId: s['Poupança']!));
      await banco.salvarItemCalculadora(const ItemCalculadora(tipo: 'saldo', nome: 'Salário', valor: 4200));
      await banco.salvarItemCalculadora(const ItemCalculadora(tipo: 'conta', nome: 'Aluguel', valor: 1350));
      await banco.salvarItemCalculadora(const ItemCalculadora(tipo: 'conta', nome: 'Fatura do cartão', valor: 498.30));
      await banco.salvarItemCalculadora(const ItemCalculadora(tipo: 'conta', nome: 'Internet e celular', valor: 159.99));
      await banco.salvarItemCalculadora(const ItemCalculadora(tipo: 'extra', nome: 'Guardar para a viagem', valor: 600));
      // meses anteriores (gráficos), contas e PIX
      for (var i = 1; i <= 13; i++) {
        final d = DateTime(h.year, h.month - i, 1);
        Future<void> a(int dia, String desc, double v, String cat, [String tipo = 'saida']) => banco.salvarLancamento(
            Lancamento(data: DateTime(d.year, d.month, dia), descricao: desc, valor: v, tipo: tipo,
                categoriaId: (tipo == 'saida' ? s : e)[cat]!));
        await a(5, 'Salário', 4200, 'Salário', 'entrada');
        await a(5, 'Aluguel', 1350, 'Moradia');
        await a(10, 'Netflix', 44.90, 'Assinaturas');
        await a(15, 'Vivo', 59.99, 'Internet/Celular');
        await a(7, 'Supermercado Bom Preço', 520 + (i * 37 % 140), 'Mercado');
        await a(12, 'Posto Avenida', 150 + (i * 53 % 90), 'Transporte');
        await a(16, 'Restaurante Sabor', 80 + (i * 71 % 160), 'Alimentação');
        await a(20, 'Cinema', i.isEven ? 60 : 25, 'Lazer');
      }
      final itau = await banco.salvarConta(Conta(nome: 'Itaú', banco: 'Itaú', saldo: 2350, saldoData: DateTime.now()));
      final nu = await banco.salvarConta(const Conta(nome: 'Nubank', banco: 'Nubank'));
      Future<void> imp(int dia, String desc, double v, int conta, String chave) async {
        final t = Transacao(DateTime(h.year, h.month, dia), desc, v);
        await banco.importar([(t, chave, await banco.categoriaPara(desc, t.tipo))], 'teste', contaId: conta);
      }
      await imp(21, 'PIX ENVIADO MARIA SOUZA', -80, itau, 'p1');
      await imp(22, 'PIX ENVIADO MARIA SOUZA', -45, itau, 'p2');
      await imp(23, 'PIX RECEBIDO JOAO LIMA', 120, itau, 'p3');
      await imp(24, 'PIX ENVIADO ANA COSTA', -60, nu, 'p4');
      await imp(25, 'PIX ENVIADO BIA S TESTE', -500, itau, 't1');
      await imp(25, 'PIX RECEBIDO BIA S TESTE', 500, nu, 't2');
      await banco.adicionarNomeInterno('Bia Teste');
      await banco.definirConfig('tour_visto', '1');
    });
  }

  Future<void> foto(WidgetTester t, String nome) async {
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 300));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('${pastaFotos()}/$nome.png'));
  }

  testWidgets('fotos das telas', (t) async {
    // GRANDE: celular pequeno (320 dp, "tamanho da exibição" aumentado) com letra grande no Android
    t.view.physicalSize = tablet
        ? (deitado ? const Size(2560, 1600) : const Size(1600, 2560))
        : grande ? const Size(720, 1560) : const Size(1080, 2340);
    t.view.devicePixelRatio = tablet ? 2.0 : grande ? 2.25 : 2.75;
    if (grande) t.platformDispatcher.textScaleFactorTestValue = 1.5;
    await preparar(t);
    ThemeData tema() => temaDoApp(escuro ? Brightness.dark : Brightness.light,
        fonte: 'Roboto', reserva: const ['NotoColorEmoji']);
    final estado = Estado(banco);
    await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(), home: Casa(estado: estado)));
    await foto(t, '1-resumo');
    await t.tap(find.text('Lançamentos').last);
    await foto(t, '2-lancamentos');
    await t.tap(find.byTooltip('Adicionar').evaluate().isNotEmpty ? find.byTooltip('Adicionar') : find.text('Adicionar'));
    await foto(t, '3-adicionar');
    await t.tap(find.text('Novo lançamento'));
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
    await t.tap(find.text('Calendário'));
    await foto(t, '7a-calendario');
    await t.scrollUntilVisible(find.textContaining('Adicionar entrada ou saída'), 300,
        scrollable: _listaRolavel);
    await t.tap(find.textContaining('Adicionar entrada ou saída'));
    await t.pumpAndSettle();
    await foto(t, '7c-calendario-adicionar');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.textContaining('Projeção de'), -300,
        scrollable: _listaRolavel);
    await t.tap(find.textContaining('Projeção de'));
    await foto(t, '7b-projecao');
    final dia10 = find.descendant(of: find.byType(GridView), matching: find.text('10'));
    await t.ensureVisible(dia10);
    await t.pumpAndSettle();
    await t.tap(dia10);
    await t.pump();
    await t.scrollUntilVisible(find.textContaining('Adicionar entrada ou saída'), 300,
        scrollable: _listaRolavel);
    await t.tap(find.textContaining('Adicionar entrada ou saída'));
    await t.pumpAndSettle();
    await foto(t, '7d-projecao-previsto');
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Calculadora'));
    await foto(t, '7-calculadora');
    await t.tap(find.text('Fechamento'));
    await foto(t, '7e-fechamento');
    await t.tap(find.text('Ajustes').last);
    await foto(t, '8-mais');
    await t.tap(find.text('Categorizar pendentes'));
    await foto(t, '8p-pendentes');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Sincronizar com o computador'));
    await foto(t, '8s-sincronizar');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Gráficos').last);
    await foto(t, '8z-graficos');
    await t.ensureVisible(find.text('Contas bancárias'));
    await t.pumpAndSettle();
    await t.tap(find.text('Contas bancárias'));
    await foto(t, '8a-contas-bancarias');
    await t.tap(find.widgetWithText(ChoiceChip, 'Itaú'));
    await foto(t, '8b-conta-itau');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Ajustes').last);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Importar extrato ou fatura'), -200, scrollable: _listaRolavel);
    await t.tap(find.text('Importar extrato ou fatura'));
    await foto(t, '9-importar');
    // conferência de um extrato inventado
    final h = DateTime.now();
    final ext = Extrato('Bradesco', [
      Transacao(DateTime(h.year, h.month, 21), 'PIX ENVIADO MARIA SOUZA', -80),
      Transacao(DateTime(h.year, h.month, 21), 'UBER *TRIP', -18.40),
      Transacao(DateTime(h.year, h.month, 22), 'CASA DAS TINTAS LTDA', -145.00),
      Transacao(DateTime(h.year, h.month, 22), 'Supermercado Bom Preço', -230.15),
      Transacao(DateTime(h.year, h.month, 23), 'UBER *TRIP', -22.90),
      Transacao(DateTime(h.year, h.month, 23), 'PIX RECEBIDO JOAO LIMA', 120),
    ]);
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: TelaConferirExtrato(banco: banco, extrato: ext)));
    await foto(t, '10-conferir-extrato');
    await t.ensureVisible(find.text('Por descrição'));
    await t.pumpAndSettle();
    await t.tap(find.text('Por descrição'));
    await foto(t, '10a-conferir-agrupado');
    late Fatura fat;
    await t.runAsync(() async => fat = await lerFatura(File('test/amostras/caixa-1col.pdf').readAsBytesSync()));
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: TelaConferirFatura(banco: banco, fatura: dividirPorCartao(fat).first, parte: 'Cartão 1 de 3')));
    await foto(t, '11-conferir-fatura');
    final est = Estado(banco);
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: EstadoScope(estado: est, child: const TelaAnalises())));
    await foto(t, '12-analises');
    final estCat = Estado(banco);
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: EstadoScope(estado: estCat, child: const Scaffold(body: TelaCategorias()))));
    await foto(t, '29-categorias');
    await t.tap(find.text('Nova').first);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Viagens');
    await t.tap(find.text('Trocar'));
    await t.pumpAndSettle();
    await foto(t, '30-escolher-emoji');
    await t.tap(find.text('🍕'));
    await t.pumpAndSettle();
    await foto(t, '31-nova-categoria');
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: EstadoScope(estado: est, child: const TelaAnalises())));
    await foto(t, '12-analises');
    await t.drag(find.byType(ListView).first, const Offset(0, -1400));
    await foto(t, '12b-analises-contas');
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: EstadoScope(estado: est, child: const TelaCopia())));
    await foto(t, '13-copia');
    Future<void> tela(Widget w, String nome) async {
      await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
          home: EstadoScope(estado: est, child: w)));
      await foto(t, nome);
    }

    await tela(const TelaGraficos(), '14-graficos');
    await t.drag(find.byType(ListView).first, const Offset(0, -1500));
    await foto(t, '15-graficos-mapa');
    await tela(const TelaContas(), '16-contas');
    await tela(const TelaPix(), '17-pix');
    await tela(const TelaAjuda(), '18-ajuda');
    await tela(const TelaPerfis(), '19-perfis');
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: Casa(estado: est)));
    await t.tap(find.text('Lançamentos').last);
    await foto(t, '20-lancamentos-filtros');
    await t.longPress(find.text('Ana Costa'));
    await t.tap(find.text('Joao Lima'));
    await foto(t, '21-lancamentos-marcados');
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: Builder(builder: (c) => Scaffold(body: Center(
            child: FilledButton(onPressed: () => mostrarTour(c), child: const Text('tour')))))));
    await t.tap(find.text('tour'));
    await foto(t, '22-tour');
    est.aba.value = 0;
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: Casa(estado: est)));
    await t.pumpAndSettle();
    await foto(t, '23-resumo-sem-categoria');
    await t.tap(find.textContaining('sem categoria').first);
    await foto(t, '24-lancamentos-sem-categoria');
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: TelaBoasVindas(aoTerminar: (_) {})));
    await t.enterText(find.byType(TextField), 'Bia');
    await foto(t, '25-boas-vindas');
    await t.tap(find.text('Continuar'));
    await foto(t, '26-boas-vindas-onde-guardar');
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: TelaEscolherPerfil(aoEscolher: () {})));
    await foto(t, '27-quem-esta-usando');
    await t.pumpWidget(MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, builder: limitarLetra, theme: tema(),
        home: TelaPin(titulo: 'Bia', texto: 'Digite o PIN deste perfil', mostrarDigital: true,
            aoTrocarPerfil: () {}, aoTerminar: (_) async => null)));
    await foto(t, '28-pin-do-perfil');
  });
}
