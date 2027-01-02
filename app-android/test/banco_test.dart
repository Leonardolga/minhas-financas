import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/importador.dart';
import 'package:minhas_financas/insights.dart';
import 'package:minhas_financas/regras.dart';
import 'package:minhas_financas/relatorio.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

void main() {
  test('nomes parecidos: junta, pergunta e troca a categoria do grupo', () async {
    final b = await novoBanco();
    final cats = {for (final c in await b.categorias('saida')) c.nome: c.id};
    Future<void> lanc(String d, String cat, int mes) => b.salvarLancamento(Lancamento(
        data: DateTime(2026, mes, 5), descricao: d, valor: 10, tipo: 'saida', categoriaId: cats[cat]!));
    await lanc('CONSTRUTORA AZULAO', 'Outras despesas', 10);
    await lanc('CONSTRUTORA AZU', 'Outras despesas', 11);
    await lanc('ZANZIBAR ROSA', 'Lazer', 10);
    await lanc('ZANZIBAR LIRIO', 'Outras despesas', 10);
    var (grupos, perguntas) = await b.gruposDeNomes();
    expect(grupos.length, 1);
    expect(perguntas.length, 1);

    Future<Map<String, String>> porNome() async =>
        {for (final l in await b.lancamentos(2026, 1, anoTodo: true)) l.descricao: l.categoria};
    await b.mudarIguais('CONSTRUTORA AZULAO', 'saida', cats['Outras despesas']!, cats['Moradia']!);
    expect((await porNome())['CONSTRUTORA AZU'], 'Moradia');

    await b.juntarNomes(perguntas.first.a, perguntas.first.b);
    (grupos, perguntas) = await b.gruposDeNomes();
    expect(grupos.length, 2);
    expect(perguntas, isEmpty);
    final g = grupos.firstWhere((g) => g.chave.startsWith('ZANZIBAR'));
    await b.mudarCategoriaGrupo(g.chave, 'saida', cats['Compras']!);
    expect((await porNome())['ZANZIBAR LIRIO'], 'Compras');
    expect((await porNome())['ZANZIBAR ROSA'], 'Compras');
    await b.separarNome(g.variantes.first.$1);
    expect((await b.gruposDeNomes()).$1.length, 1);
    expect(await b.categoriaPara('CONSTRUTORA AZUL', 'saida'), cats['Moradia']);
  });

  test('aplicação e resgate de CDB ficam fora dos totais', () async {
    final b = await novoBanco();
    Future<void> lanc(int dia, String d, double v, String tipo) async => b.salvarLancamento(Lancamento(
        data: DateTime(2026, 12, dia), descricao: d, valor: v, tipo: tipo, categoriaId: await b.categoriaPara(d, tipo)));
    await lanc(1, 'SALARIO', 1000, 'entrada');
    await lanc(2, 'SAIDA APLICACAO CDB', 400, 'saida');
    await lanc(3, 'RESGATE CDB', 100, 'entrada');
    var r = await b.resumo(2026, 12);
    expect((r.entradas, r.saidas), (1000.0, 0.0));
    expect(await b.resumoInvestimentos(2026, 12), (400.0, 100.0, 300.0));
    for (final tipo in ['entrada', 'saida']) {
      final id = await b.categoriaPara('DEPÓSITO EM DINHEIRO', tipo);
      expect((await b.categorias()).firstWhere((c) => c.id == id).nome, 'Depósito');
    }
    await b.definirInvestimentosNosTotais(true);
    r = await b.resumo(2026, 12);
    expect((r.entradas, r.saidas), (1100.0, 400.0));
  });

  test('categorias e regras iniciais', () async {
    final b = await novoBanco();
    expect((await b.categorias('saida')).length, greaterThan(10));
    expect((await b.regras()).length, greaterThan(30));
  });

  test('sugere categoria pela descrição e aprende com "Lembrar"', () async {
    final b = await novoBanco();
    final cats = {for (final c in await b.categorias('saida')) c.nome: c.id};
    expect(await b.sugerirCategoria('Uber *viagem', 'saida'), cats['Transporte']);
    expect(await b.sugerirCategoria('Salão da Ana', 'saida'), isNull);
    final cab = await b.criarCategoria('cabeleireiro', 'saida');
    expect((await b.categorias('saida')).firstWhere((c) => c.id == cab).nome, 'Cabeleireiro');
    await b.aprenderRegra('Salão da Ana', cab);
    expect(await b.sugerirCategoria('salao da ana', 'saida'), cab);
    // lembrar de novo com outra categoria troca a regra
    await b.aprenderRegra('Salão da Ana', cats['Lazer']!);
    expect(await b.sugerirCategoria('Salão da Ana', 'saida'), cats['Lazer']);
  });

  test('lançamentos, busca e resumo do mês', () async {
    final b = await novoBanco();
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    final e = {for (final c in await b.categorias('entrada')) c.nome: c.id};
    Future<void> lanc(int dia, String d, double v, String tipo, int cat) => b.salvarLancamento(Lancamento(
        data: DateTime(2026, 12, dia), descricao: d, valor: v, tipo: tipo, categoriaId: cat));
    await lanc(5, 'Salário', 3000, 'entrada', e['Salário']!);
    await lanc(6, 'Mercado', 400.333, 'saida', s['Mercado']!);
    await lanc(7, 'Uber', 30, 'saida', s['Transporte']!);
    await lanc(8, 'Mercado 2', 100, 'saida', s['Mercado']!);
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 11, 30), descricao: 'Outro mês', valor: 50, tipo: 'saida', categoriaId: s['Lazer']!));

    final r = await b.resumo(2026, 12);
    expect(r.entradas, 3000);
    expect(r.saidas, closeTo(530.33, 0.001));
    expect(r.saidasPorCategoria.keys.first, 'Mercado');
    expect(r.quantidade, 4);
    expect((await b.lancamentos(2026, 12, busca: 'mercado')).length, 2);
    expect((await b.lancamentos(2026, 12, busca: 'transp')).length, 1); // busca também na categoria
    expect(await b.ultimoMesComDados(), (2026, 12));

    expect(() => b.excluirCategoria(s['Mercado']!), throwsArgumentError);
    expect(() => lanc(1, '', 10, 'saida', s['Mercado']!), throwsArgumentError);
    expect(() => lanc(1, 'x', 0, 'saida', s['Mercado']!), throwsArgumentError);
  });

  test('emoji escolhido para a categoria', () async {
    final b = await novoBanco();
    final id = await b.criarCategoria('viagens da família', 'saida', icone: '🧳');
    expect(iconeCategoria('Viagens da família'), '🧳');
    await b.renomearCategoria(id, 'Passeios');
    expect(iconeCategoria('Passeios'), '🧳');
    final mercado = (await b.categorias('saida')).firstWhere((c) => c.nome == 'Mercado');
    expect(mercado.icone, '🛒');
    await b.definirIconeCategoria(mercado.id, '🍎');
    expect(iconeCategoria('Mercado'), '🍎');
    await b.definirIconeCategoria(mercado.id, '');
    expect(iconeCategoria('Mercado'), '🛒');
    await b.definirIconeCategoria(id, null);
    expect(iconesEscolhidos, isEmpty);
  });

  test('previstos do calendário: salvar, mudar e excluir', () async {
    final b = await novoBanco();
    final id = await b.salvarPrevisto(Previsto(data: DateTime(2027, 1, 10), descricao: 'Presente', valor: 80, tipo: 'saida'));
    expect((await b.previstos()).single.valor, 80);
    await b.salvarPrevisto(Previsto(id: id, data: DateTime(2027, 1, 12), descricao: 'Presente', valor: 95, tipo: 'saida'));
    final p = (await b.previstos()).single;
    expect((p.data.day, p.valor), (12, 95.0));
    expect(() => b.salvarPrevisto(Previsto(data: DateTime(2027, 1, 1), descricao: ' ', valor: 1, tipo: 'saida')),
        throwsArgumentError);
    await b.excluirPrevisto(id);
    expect(await b.previstos(), isEmpty);
  });

  test('categoria repetida dá erro amigável', () async {
    final b = await novoBanco();
    expect(() => b.criarCategoria('mercado', 'saida'), throwsArgumentError);
    await b.criarCategoria('Mercado', 'entrada'); // mesmo nome em outro tipo pode
  });

  test('importar extrato: categoria pelas regras, PIX, poupança e sem repetir', () async {
    final b = await novoBanco();
    final ts = [
      Transacao(DateTime(2026, 12, 2), 'UBER *TRIP', -20),
      Transacao(DateTime(2026, 12, 3), 'PIX ENVIADO FULANO', -50),
      Transacao(DateTime(2026, 12, 4), 'TRANSFERENCIA 1234.56789-0/500', -300),
      Transacao(DateTime(2026, 12, 5), 'Loja desconhecida', -10),
      Transacao(DateTime(2026, 12, 5), 'SALARIO EMPRESA', 3000),
    ];
    final chaves = chavesImportacao(ts);
    Future<String> nome(int id) async => (await b.categorias()).firstWhere((c) => c.id == id).nome;
    final cats = [for (final t in ts) await b.categoriaPara(t.descricao, t.tipo)];
    expect([for (final c in cats) await nome(c)],
        ['Transporte', 'PIX', 'Poupança', 'Outras despesas', 'Salário']);
    final itens = [for (var i = 0; i < ts.length; i++) (ts[i], chaves[i], cats[i])];
    expect(await b.importar(itens, 'Teste'), 5);
    expect(await b.importar(itens, 'Teste'), 0); // de novo: nada entra
    expect((await b.chavesExistentes(chaves)).length, 5);
    final r = await b.resumo(2026, 12);
    expect(r.entradas, 3000);
    expect(r.saidas, 380);
  });

  test('fatura do cartão entra no resumo no lugar do pagamento', () async {
    final b = await novoBanco();
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    await b.salvarLancamento(Lancamento(
        data: DateTime(2027, 1, 10), descricao: 'Pagamento fatura', valor: 150, tipo: 'saida',
        categoriaId: s['Cartão de crédito']!));
    final f = Fatura('Caixa', '1111', DateTime(2027, 1, 10), DateTime(2027, 1, 2), 150, 150, itens: [
      ItemFatura(DateTime(2026, 12, 15), 'MERCADO', 100),
      ItemFatura(DateTime(2026, 12, 16), 'NETFLIX', 50),
    ]);
    expect(await b.faturaExiste(f), isFalse);
    await b.salvarFatura(f, [s['Mercado']!, s['Assinaturas']!]);
    await b.salvarFatura(f, [s['Mercado']!, s['Assinaturas']!]); // reimportar substitui
    expect((await b.faturas()).length, 1);
    final r = await b.resumo(2027, 1);
    expect(r.saidas, 150);
    expect(r.cartao, 150);
    expect(r.saidasPorCategoria, {'Mercado': 100.0, 'Assinaturas': 50.0});
  });

  test('orçamento com histórico, metas e calculadora', () async {
    final b = await novoBanco();
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    await b.definirOrcamento(s['Mercado']!, 500);
    await b.definirOrcamento(s['Mercado']!, 600);
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 12, 3), descricao: 'Mercado', valor: 700, tipo: 'saida', categoriaId: s['Mercado']!));
    final linha = (await b.orcamento(2026, 12)).firstWhere((l) => l.categoria.nome == 'Mercado');
    expect((linha.orcado, linha.gasto), (600.0, 700.0));
    expect((await b.historicoOrcamento(s['Mercado']!)).map((h) => h.$2).toList(), [600.0, 500.0]);

    await b.salvarMeta(const Meta(nome: 'Viagem', alvo: 3000, guardado: 750));
    final m = (await b.metas()).single;
    expect((m.falta, m.progresso), (2250.0, .25));
    expect(() => b.salvarMeta(const Meta(nome: '', alvo: 10)), throwsArgumentError);
    // metas que somam a poupança, dividida 60% / 40% (a Viagem acima não soma: ficou como estava)
    final poup = s['Poupança']!;
    await b.salvarMeta(Meta(nome: 'Carro', alvo: 10000, usarPoupanca: true, parte: 60, criada: DateTime(2026, 11, 1)));
    await b.salvarMeta(Meta(nome: 'Reserva', alvo: 5000, guardado: 100, usarPoupanca: true, parte: 40,
        criada: DateTime(2026, 11, 1)));
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 10, 5), descricao: 'Antes da meta', valor: 999, tipo: 'saida', categoriaId: poup));
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 11, 5), descricao: 'Para a poupança', valor: 500, tipo: 'saida', categoriaId: poup));
    final ms = {for (final x in await b.metas()) x.nome: x};
    expect(ms['Viagem']!.juntado, 750.0);
    expect(ms['Carro']!.juntado, 300.0);
    expect(ms['Reserva']!.juntado, 300.0);
    expect(partesPoupanca(ms.values.toList()), 100.0);

    await b.salvarItemCalculadora(const ItemCalculadora(tipo: 'saldo', nome: 'Salário', valor: 3000));
    await b.salvarItemCalculadora(const ItemCalculadora(tipo: 'conta', nome: 'Aluguel', valor: 1200));
    expect((await b.calculadora()).length, 2);
  });

  test('contas que se repetem nos últimos meses', () async {
    final b = await novoBanco();
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    for (final m in [9, 10, 11]) {
      await b.salvarLancamento(Lancamento(
          data: DateTime(2026, m, 10), descricao: 'VIVO $m', valor: 60.0 + m, tipo: 'saida', categoriaId: s['Internet/Celular']!));
    }
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 11, 12), descricao: 'Cinema', valor: 40, tipo: 'saida', categoriaId: s['Lazer']!));
    final r = await b.contasQueSeRepetem(2026, 12);
    expect(r.length, 1);
    expect(r.single.$2, 70.0);
  });

  test('análises: fora do normal, previsão e relatório PDF', () async {
    final b = await novoBanco();
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    Future<void> l(int m, int d, String desc, double v, String cat) => b.salvarLancamento(
        Lancamento(data: DateTime(2026, m, d), descricao: desc, valor: v, tipo: 'saida', categoriaId: s[cat]!));
    for (final m in [9, 10, 11]) {
      await l(m, 5, 'Restaurante', 200, 'Alimentação');
      await l(m, 6, 'Netflix', 40, 'Assinaturas');
    }
    await l(12, 5, 'Restaurante', 450, 'Alimentação');
    await l(12, 6, 'Netflix', 40, 'Assinaturas');
    final i = await calcularInsights(b, 2026, 12, hoje: DateTime(2026, 12, 15));
    expect(i.foraDoNormal.single.categoria, 'Alimentação');
    expect(i.previsao!.jaGasto, 490);
    expect(i.previsao!.previsto, 490); // o que se repete já foi pago: nada falta
    expect(i.dicas.map((d) => d.titulo), contains('Assinaturas'));
    final pdf = await relatorioDoMes(b, 2026, 12);
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
  });

  test('regras novas (cartões, luz, seguro, impostos, saque) e PIX pago com cartão', () async {
    final b = await novoBanco();
    final cats = {for (final c in await b.categorias('saida')) c.nome: c.id};
    for (final n in ['Seguro', 'Impostos', 'Saque em dinheiro', 'Poupança']) {
      expect(cats, contains(n));
    }
    Future<String> cat(String d, [String tipo = 'saida']) async {
      final id = await b.categoriaPara(d, tipo);
      return (await b.categorias()).firstWhere((c) => c.id == id).nome;
    }
    expect(await cat('DÉBITO AUTOMÁTICO CREDICARD MC 1111-2222'), 'Cartão de crédito');
    expect(await cat('DÉBITO AUTOMÁTICO ITAU VISA 3333-4444'), 'Cartão de crédito');
    expect(await cat('PAGAMENTO DE BOLETO CPFL CIA FORCA LUZ'), 'Contas e serviços');
    expect(await cat('DÉBITO AUTOMÁTICO SISDEB SEGURO AUTO'), 'Seguro');
    expect(await cat('PAGAMENTO DE PIX QR RECEITA FEDERAL CODE'), 'Impostos');
    expect(await cat('SAQUE SAQUE BANCO24H 123456789'), 'Saque em dinheiro');
    expect(await cat('PAGAMENTO DE CAP PIC 3/60 CAPITALIZAÇÃO'), 'Poupança');
    expect(await cat('COMPRA DÉBITO ELCSS MERCADAO 0101'), 'Mercado');
    expect(await cat('PIX ENVIADO COM CARTÃO FULANO DE TAL'), 'Transferência entre contas');
    expect(await cat('CRÉDITO LIBERADO PARA CREDICARD AU 5555 PIX', 'entrada'), 'Transferência entre contas');
    // a regra só entra uma vez: se a pessoa apagar, não volta
    final seguro = (await b.regras()).firstWhere((r) => r.padrao == 'SEGURO');
    await b.excluirRegra(seguro.id);
    expect((await b.regras()).where((r) => r.padrao == 'SEGURO'), isEmpty);
  });

  test('importar de novo conserta o texto colado dos lançamentos antigos', () async {
    final b = await novoBanco();
    final cola = Transacao(DateTime(2026, 11, 13), 'DÉBITOAUTOMÁTICO SISDEB SEGUROAUTO', -85.96);
    final certo = Transacao(DateTime(2026, 11, 13), 'DÉBITO AUTOMÁTICO SISDEB SEGURO AUTO', -85.96);
    final outras = (await b.categorias('saida')).firstWhere((c) => c.nome == 'Outras despesas').id;
    await b.importar([(cola, chavesImportacao([cola]).first, outras)], 'Itaú');
    final chaves = chavesImportacao([certo]);
    expect(await b.consertarColados([certo], chaves), 1);
    expect(await b.chavesExistentes(chaves), chaves.toSet());
    final l = (await b.lancamentos(2026, 11)).single;
    expect(l.descricao, certo.descricao);
    expect(l.categoria, 'Seguro');
    expect(await b.consertarColados([certo], chaves), 0);
  });

  test('trazer regras de um arquivo (com nomes internos) recategoriza o que estava em PIX', () async {
    final b = await novoBanco();
    final pix = (await b.categorias('entrada')).firstWhere((c) => c.nome == 'PIX').id;
    final ts = [
      Transacao(DateTime(2026, 3, 5), 'PIX RECEBIDO FULANO INQUILINO TESTE', 900),
      Transacao(DateTime(2026, 3, 6), 'PIX RECEBIDO CICLANA PARENTE TESTE', 500),
    ];
    final ch = chavesImportacao(ts);
    await b.importar([(ts[0], ch[0], pix), (ts[1], ch[1], pix)], 'Itaú');
    final r = await b.importarRegras({
      'regras': [
        {'padrao': 'FULANO INQUILINO TESTE', 'categoria': 'aluguel recebido', 'tipo': 'entrada'}
      ],
      'nomes_internos': ['Ciclana Parente Teste'],
    });
    expect(r, (1, 1, 2));
    final ls = {for (final l in await b.lancamentos(2026, 3)) l.descricao: l.categoria};
    expect(ls['PIX RECEBIDO FULANO INQUILINO TESTE'], 'Aluguel recebido');
    expect(ls['PIX RECEBIDO CICLANA PARENTE TESTE'], 'Transferência entre contas');
  });

  test('regra nova troca a antiga e recategoriza o que veio de extrato', () async {
    final b = await novoBanco();
    final cats = {for (final c in await b.categorias('saida')) c.nome: c.id};
    for (final origem in ['Banco X', null]) {
      await b.db.insert('lancamentos', emCentavos('lancamentos', {
        'data': '2026-10-05', 'descricao': 'LOJA ZEBRA 123', 'valor': 10, 'tipo': 'saida',
        'categoria_id': cats['Outras despesas'], 'origem': origem,
      }));
    }
    await b.criarRegra('zebra 9', cats['Lazer']!);
    await b.criarRegra('ZEBRA', cats['Compras']!);
    expect([for (final r in await b.regras()) if (r.padrao == 'ZEBRA') r.categoria], ['Compras']);
    expect(await b.aplicarRegrasFixas(), 1); // o anotado à mão fica
  });

  test('nome do titular sem "de/da/do" (Banco do Brasil tira no Pix)', () {
    expect(nomeComparavel('Fulano Tal Teste'), nomeComparavel('Fulano de Tal Teste'));
    expect(nomeComparavel('Fulano Tal Teste') == nomeComparavel('Fulano Tal'), isFalse);
  });

  test('renomear a categoria leva junto as contas fixas, as contas a pagar e o anotado, como no computador', () async {
    final b = await novoBanco();
    final id = await b.criarCategoria('Minha Cat', 'saida');
    await b.definirCategoriasFixas({'Minha Cat', 'Moradia'});
    await cp.salvar(b, 'Internet', 100, DateTime(2026, 6, 10), categoria: 'Minha Cat');
    await b.salvarPrevisto(Previsto(data: DateTime(2026, 7, 5), descricao: 'Conserto', valor: 50, tipo: 'saida', categoria: 'Minha Cat'));
    await b.renomearCategoria(id, 'Casa Nova');
    expect(await b.categoriasFixas(), {'Casa Nova', 'Moradia'});
    expect([for (final c in await cp.listar(b)) c.categoria], ['Casa Nova']);
    expect([for (final p in await b.previstos()) p.categoria], ['Casa Nova']);
  });

  test('a fatura guardada traz o dia do fechamento e marca as compras do exterior', () async {
    final b = await novoBanco();
    final cat = (await b.categorias('saida')).first.id;
    await b.salvarFatura(
        Fatura('Banco', '1111', DateTime(2027, 1, 10), DateTime(2027, 1, 2), 30, 30, itens: [
          ItemFatura(DateTime(2026, 12, 15), 'LOJA NACIONAL', 10),
          ItemFatura(DateTime(2026, 12, 16), 'LOJA DE FORA', 20, internacional: true),
        ]),
        [cat, cat]);
    final f = (await b.faturas()).single;
    expect(f.emissao, DateTime(2027, 1, 2));
    expect([for (final i in await b.itensFatura(f.id)) i.exterior], [false, true]);
  });
}
