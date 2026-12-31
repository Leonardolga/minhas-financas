// As telas novas do celular abrem em 320 dp com letra grande sem estourar, e os botões respondem.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:minhas_financas/cores.dart';
import 'package:minhas_financas/estado.dart';
import 'package:minhas_financas/main.dart';
import 'package:minhas_financas/telas/resumo.dart';
import 'package:minhas_financas/telas/planejar.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets('telas novas do celular', (t) async {
    t.view.physicalSize = const Size(720, 1560);
    t.view.devicePixelRatio = 2.25;
    t.platformDispatcher.textScaleFactorTestValue = 1.5; // celular estreito com letra grande
    late Banco b;
    late Estado estado;
    final h = DateTime.now();
    await t.runAsync(() async {
      final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false));
      b = await Banco.paraTeste(db);
      Future<int> cat(String tipo, String n) async => (await b.categorias(tipo)).firstWhere((c) => c.nome == n).id;
      final sal = await cat('entrada', 'Salário'), sau = await cat('saida', 'Saúde');
      for (var i = 6; i >= 0; i--) {
        await b.salvarLancamento(Lancamento(
            data: DateTime(h.year, h.month - i, 5), descricao: 'Salario Empresa Exemplo', valor: 3200, tipo: 'entrada', categoriaId: sal));
        if (i > 0) {
          await b.salvarLancamento(Lancamento(
              data: DateTime(h.year, h.month - i, 29), descricao: 'Pix Professor Exemplo', valor: 750, tipo: 'saida', categoriaId: sau));
        }
      }
      await cp.salvar(b, 'Internet', 99.9, DateTime(h.year, h.month, 20), vezes: null);
      await cp.salvar(b, 'Aluguel', 900, DateTime(h.year, h.month, 30), vezes: null);
      await cp.salvar(b, 'Financiamento do carro', 1234.56, DateTime(h.year, h.month, 15), vezes: 25);
      estado = Estado(b);
    });
    Future<void> espera() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> foto(String n) async {
      await espera();
      expect(t.takeException(), isNull, reason: n); // nada pode estourar a tela
    }

    Future<void> abrir(Widget tela) async {
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: temaDoApp(Brightness.light),
          builder: (c, f) => limitarLetra(c, EstadoScope(estado: estado, child: f!)),
          home: Scaffold(body: SafeArea(child: tela))));
      await espera();
    }

    Future<void> descer(double d) async {
      await t.drag(find.byType(ListView).first, Offset(0, -d));
      await espera();
    }

    await abrir(const TelaResumo());
    await foto('inicio1');
    await descer(520);
    await foto('inicio2');
    await t.tap(find.widgetWithText(Tab, 'Contas'));
    await foto('inicio-contas');
    expect(find.textContaining('💰 Saldo'), findsOneWidget);
    await t.tap(find.widgetWithText(Tab, 'Gastos'));
    await foto('inicio-gastos');
    expect(find.textContaining('Do que entrou'), findsOneWidget);
    await abrir(const TelaPlanejar());
    await foto('cal1');
    await descer(560);
    // a conta do dia 20 não foi paga: antes dele está no dia 20; depois, aparece atrasada no dia de hoje.
    // Assim há o que mudar em qualquer data que o teste rode.
    await t.tap(find.text('${h.day > 20 ? h.day : 20}').first);
    await espera();
    await descer(260);
    await foto('cal2');
    await t.tap(find.text('✏️').first);
    await foto('cal3');
    expect(find.text('Mudar o valor'), findsOneWidget);
    await abrir(const TelaPlanejar());
    await t.ensureVisible(find.text('Contas a pagar'));
    await espera();
    await t.tap(find.text('Contas a pagar'));
    await foto('pagar');
    expect(find.textContaining('Financiamento do carro'), findsOneWidget);
    await t.ensureVisible(find.text('Paguei').first);
    await espera();
    await t.tap(find.text('Paguei').first);
    await foto('paguei');
    await t.tap(find.text('Cancelar'));
    await espera();
    await t.drag(find.byType(ListView).first, const Offset(0, 2000));
    await espera();
    await t.tap(find.text('Nova conta a pagar'));
    await foto('nova');
    await t.tap(find.text('Cancelar'));
    await espera();
    estado.mudarMes(1);
    await abrir(const TelaResumo());
    await foto('futuro');
  });
}
