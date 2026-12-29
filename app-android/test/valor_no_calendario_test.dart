// Mudar o valor (ou tirar) uma conta em projeção pelo calendário (como tests/test_valor_no_calendario.py).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final hoje = DateTime(2026, 12, 20);

Future<Banco> novo() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  final b = await Banco.paraTeste(db);
  Future<int> cat(String tipo, String nome) async => (await b.categorias(tipo)).firstWhere((c) => c.nome == nome).id;
  final salario = await cat('entrada', 'Salário'), saude = await cat('saida', 'Saúde');
  for (var m = 6; m <= 11; m++) {
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, m, 5), descricao: 'Salario Empresa', valor: 4000, tipo: 'entrada', categoriaId: salario));
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, m, 29), descricao: 'Pix Tarcisio', valor: 750, tipo: 'saida', categoriaId: saude));
  }
  return b;
}

/// Os dias como a tela monta: mês de hoje ou a projeção.
Future<List<DiaCalendario>> dias(Banco b, int ano, int mes) async {
  final l = await b.lancamentosEntre(DateTime(2026), DateTime(2027, 12));
  final prev = [...await b.previstos(), ...await cp.previstos(b, ano, mes, hoje)];
  final fixas = await b.categoriasFixas(), mud = await cp.mudancas(b);
  if (ano == hoje.year && mes == hoje.month) {
    final (tirados, valores) = await b.ajustesFalta(ano, mes);
    final esp = ajustarEsperados(
        esperadosDoMes(l, ano, mes, hoje, categoriasFixas: fixas, mudancas: mud), tirados, valores);
    return diasDoMes(l, ano, mes, await b.contas(), hoje: hoje, previstos: [...prev, ...esp]).dias;
  }
  return projecao(l, ano, mes, hoje, categoriasFixas: fixas, previstos: prev, soRecentes: true, mudancas: mud)!.dias;
}

/// (dia, valor, é conta a pagar) de cada saída em projeção.
Future<List<(int, double, bool)>> itens(Banco b, [int ano = 2026, int mes = 12]) async => [
      for (final d in await dias(b, ano, mes)) ...[
        for (final p in d.postos)
          if (p.tipo == 'saida') (d.dia.day, p.valor, p.contaPagar),
        for (final r in d.previstas)
          if (r.tipo == 'saida') (d.dia.day, r.valor, false),
      ]
    ];

Future<Object> item(Banco b, [int ano = 2026, int mes = 12]) async => [
      for (final d in await dias(b, ano, mes)) ...[
        ...d.postos.where((p) => p.tipo == 'saida'),
        ...d.previstas.where((r) => r.tipo == 'saida'),
      ]
    ].first;

Future<void> mudar(Banco b, double v, bool todoMes, [int ano = 2026, int mes = 12]) async =>
    cp.mudarNoCalendario(b, await item(b, ano, mes), ano, mes, v, todoMes: todoMes);

Future<void> tirar(Banco b, bool todoMes, [int ano = 2026, int mes = 12]) async =>
    cp.tirarDoCalendario(b, await item(b, ano, mes), ano, mes, todoMes: todoMes);

void main() {
  test('só este mês muda a estimativa e o mês que vem volta', () async {
    final b = await novo();
    expect(await itens(b), [(29, 750.0, false)]);
    await mudar(b, 600, false);
    expect(await itens(b), [(29, 600.0, false)]);
    expect(await cp.listar(b), isEmpty);
    expect(await itens(b, 2027, 1), [(29, 750.0, false)]);
  });

  test('daqui para frente vira conta a pagar', () async {
    final b = await novo();
    await mudar(b, 800, true);
    expect(await itens(b), [(29, 800.0, true)]);
    expect(await itens(b, 2027, 1), [(29, 800.0, true)]);
    await mudar(b, 820, false);
    expect(await itens(b), [(29, 820.0, true)]);
    expect(await itens(b, 2027, 1), [(29, 800.0, true)]);
  });

  test('não vai ter', () async {
    final b = await novo();
    await tirar(b, false);
    expect(await itens(b), isEmpty);
    expect(await itens(b, 2027, 1), [(29, 750.0, false)]);
    await tirar(b, true, 2027, 1);
    expect(await itens(b, 2027, 1), isEmpty);
    expect(await itens(b, 2027, 2), isEmpty);
  });

  test('na projeção, só este mês', () async {
    final b = await novo();
    await mudar(b, 900, false, 2027, 1);
    expect(await itens(b, 2027, 1), [(29, 900.0, true)]);
    expect(await itens(b), [(29, 750.0, false)]);
  });

  test('valor tem que ser maior que zero', () async {
    final b = await novo();
    await expectLater(mudar(b, 0, false), throwsArgumentError);
  });
}
