import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/importador.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

void main() {
  test('PIX para o próprio titular sai dos totais; PIX por pessoa', () async {
    final b = await novoBanco();
    Future<void> imp(String desc, double v, int? conta) async {
      final t = Transacao(DateTime(2026, 12, 10), desc, v);
      final cat = await b.categoriaPara(desc, t.tipo);
      await b.importar([(t, '$desc$v$conta', cat)], 'Itaú', contaId: conta);
    }

    await imp('PIX ENVIADO MARIA SOUZA', -100, null);
    await imp('PIX ENVIADO JOAO PEREIRA', -50, null);
    await imp('PIX RECEBIDO MARIA SOUZA', 30, null);
    await imp('PIX ENVIADO BIA TESTE', -500, null);
    expect((await b.resumo(2026, 12)).saidas, 650);
    expect(await b.adicionarNomeInterno('Bia Teste'), isTrue);
    expect((await b.resumo(2026, 12)).saidas, 150); // o PIX para ela mesma saiu dos totais
    final pix = await b.pixPorPessoa(2026, 12);
    expect(pix.first, ('Maria Souza', 30.0, 100.0));
    expect(pix.map((p) => p.$1), isNot(contains('Bia Teste')));
    await b.removerNomeInterno('Bia Teste');
    expect((await b.resumo(2026, 12)).saidas, 650);
    final l = (await b.lancamentos(2026, 12, busca: 'joao')).single;
    expect((l.forma, l.pessoa), ('PIX', 'Joao Pereira'));
  });

  test('contas, filtro por conta e transferência entre contas', () async {
    final b = await novoBanco();
    final itau = await b.salvarConta(const Conta(nome: 'Itaú', banco: 'Itaú', numero: '1234/56789'));
    final nu = await b.salvarConta(const Conta(nome: 'Nubank', banco: 'Nubank'));
    expect(await b.contaSugerida('Itaú', '1234/56789'), itau);
    expect(await b.contaSugerida('Nubank', ''), nu);
    expect(() => b.salvarConta(const Conta(nome: 'Itaú')), throwsArgumentError);
    final s = await b.categoriaPara('TED ENVIADA', 'saida');
    final e = await b.categoriaPara('TED RECEBIDA', 'entrada');
    await b.importar([(Transacao(DateTime(2026, 12, 3), 'TED ENVIADA', -800), 'a', s)], 'Itaú', contaId: itau);
    await b.importar([(Transacao(DateTime(2026, 12, 4), 'TED RECEBIDA', 800), 'b', e)], 'Nubank', contaId: nu);
    await b.importar([(Transacao(DateTime(2026, 12, 5), 'Mercado', -90), 'c', s)], 'Nubank', contaId: nu);
    expect((await b.resumo(2026, 12, contaId: nu)).saidas, 90);
    expect((await b.porConta(2026, 12))['Itaú'], (0.0, 800.0));
    final pares = await b.transferenciasEntreContas();
    expect(pares.length, 1);
    await b.confirmarTransferencia(pares.single);
    final r = await b.resumo(2026, 12);
    expect((r.entradas, r.saidas), (0.0, 90.0));
    expect(await b.transferenciasEntreContas(), isEmpty);
    await b.desfazerTransferencia(pares.single.saida.id!);
    expect((await b.resumo(2026, 12)).saidas, 890);
    expect(await b.transferenciasEntreContas(), isEmpty); // desfeito não volta a ser sugerido
    await b.excluirConta(nu);
    expect((await b.lancamentos(2026, 12)).where((l) => l.contaId == nu), isEmpty);
  });

  test('vários de uma vez, filtro por categoria e ano todo', () async {
    final b = await novoBanco();
    final cats = {for (final c in await b.categorias('saida')) c.nome: c.id};
    for (var m = 1; m <= 3; m++) {
      await b.salvarLancamento(Lancamento(
          data: DateTime(2026, m, 2), descricao: 'Loja $m', valor: 10, tipo: 'saida', categoriaId: cats['Lazer']!));
    }
    final ano = await b.lancamentos(2026, 1, anoTodo: true);
    expect(ano.length, 3);
    await b.mudarCategoria([ano[0].id!, ano[1].id!], cats['Mercado']!);
    expect((await b.lancamentos(2026, 1, anoTodo: true, categoriaId: cats['Mercado'])).length, 2);
    await b.excluirLancamentos([ano[2].id!]);
    expect((await b.lancamentos(2026, 1, anoTodo: true)).length, 2);
  });
}
