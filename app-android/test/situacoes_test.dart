// Situações de erro que o programa precisa perceber (dados inventados), como tests/test_situacoes.py.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:minhas_financas/faturas.dart';
import 'package:minhas_financas/importador.dart';
import 'package:minhas_financas/sincronia.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

Future<int> cat(Banco b, String nome, [String tipo = 'saida']) async =>
    (await b.categorias(tipo)).firstWhere((c) => c.nome == nome).id;

void main() {
  test('categoria usada nas contas não muda', () async {
    final b = await novoBanco();
    for (final n in ['Cartão de crédito', 'Transferência entre contas', 'PIX', 'Outras despesas']) {
      final id = await cat(b, n);
      await expectLater(b.renomearCategoria(id, 'Outra coisa'), throwsArgumentError);
      await expectLater(b.excluirCategoria(id), throwsArgumentError);
      expect(await cat(b, n), id);
    }
    await b.renomearCategoria(await cat(b, 'Lazer'), 'Diversão');
    await b.excluirCategoria(await cat(b, 'Diversão'));
  });

  test('o mesmo nome com outra grafia não cria outra categoria', () async {
    final b = await novoBanco();
    await b.criarCategoria('Bicho', 'saida');
    await expectLater(b.criarCategoria('BICHO', 'saida'), throwsArgumentError);
    await expectLater(b.criarCategoria('bícho', 'saida'), throwsArgumentError);
    await b.criarCategoria('Bicho', 'entrada');
    await expectLater(b.renomearCategoria(await cat(b, 'Lazer'), 'bicho'), throwsArgumentError);
    await b.renomearCategoria(await cat(b, 'Bicho'), 'BICHO');
  });

  test('planilha conta o que não deu para ler', () {
    final e = lerPlanilha('a.csv', 'Data;Descrição;Valor\n01/12/2026;a;10\n31/02/2026;fantasma;99\n'
        '03/12/2026;c;abc\n04/12/2026;d;5\nSaldo final;;\n;Gerado pelo banco;\n05/12/2026;zero;0,00\n');
    expect(e.transacoes.length, 2);
    expect(e.ignoradas, ['31/02/2026 fantasma 99', '03/12/2026 c abc']);
  });

  Future<(Banco, Lancamento)> pagaEmDinheiro() async {
    final b = await novoBanco();
    await cp.salvar(b, 'Luz', 100, DateTime(2026, 12, 10));
    final conta = (await cp.listar(b)).first;
    await cp.pagar(b, conta.id, '2026-12', DateTime(2026, 12, 27), 100, 'dinheiro');
    return (b, (await b.lancamentosEntre(DateTime(2026), DateTime(2027))).first);
  }

  test('apagar o gasto volta a conta para não paga', () async {
    final (b, l) = await pagaEmDinheiro();
    await b.excluirLancamento(l.id!);
    expect((await cp.doMes(b, 2026, 12, DateTime(2026, 12, 27))).first.paga, isNull);
  });

  test('apagar uma cópia não desmarca', () async {
    final (b, l) = await pagaEmDinheiro();
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 12, 27), descricao: 'Luz', valor: 100, tipo: 'saida', categoriaId: l.categoriaId));
    await b.excluirLancamentos([l.id!]);
    expect((await cp.doMes(b, 2026, 12, DateTime(2026, 12, 27))).first.paga, isNotNull);
  });

  test('fatura que não fecha é apontada', () async {
    final b = await novoBanco();
    final c = await cat(b, 'Compras');
    final itens = [ItemFatura(DateTime(2026, 11, 10), 'loja', 10), ItemFatura(DateTime(2026, 11, 10), 'loja', 10)];
    for (final (cartao, total) in [('1111', 10.0), ('2222', 20.0)]) {
      await b.salvarFatura(
          Fatura('Banco Exemplo', cartao, DateTime(2026, 12, 1), DateTime(2026, 11, 25), total, total, itens: itens),
          [c, c]);
    }
    expect([for (final f in await b.faturasQueNaoFecham()) (f.cartao, f.total, f.soma)], [('1111', 10.0, 20.0)]);
  });

  test('valor impossível é recusado', () async {
    final b = await novoBanco();
    final c = await cat(b, 'Lazer');
    for (final v in [0.001, double.nan, double.infinity]) {
      await expectLater(
          b.salvarLancamento(
              Lancamento(data: DateTime(2026, 12, 1), descricao: 'x', valor: v, tipo: 'saida', categoriaId: c)),
          throwsArgumentError);
    }
  });

  // ---- arquivos fora do comum (como tests/test_situacoes_arquivos.py)
  Uint8List bytes(String t) => Uint8List.fromList(utf8.encode(t));

  test('lixo no meio do valor não vira outro número', () {
    for (final t in ['12a34', '1"0,00', '10,00x', 'R\$ 1O,00', '12/11', '1,00 2,00']) {
      expect(valorFlex(t), isNull, reason: t);
    }
    for (final (t, v) in [
      ('1.234,56', 1234.56), ('-1234.56', -1234.56), ('R\$ 1.234,56 D', -1234.56), ('(12,30)', -12.3),
      ('12,30-', -12.3), ('+5,00', 5.0), ('-R\$ 5,00', -5.0), ('R\$ -5,00', -5.0), ('1.500', 1500.0), ('5,00 C', 5.0),
      ('BRL 10,00', 10.0), ('US\$ 3.50', 3.5), ('10,00 BRL', 10.0)
    ]) {
      expect(valorFlex(t), v, reason: t);
    }
  });

  test('OFX com bloco estragado avisa e lê o resto', () {
    String bloco(String d, String v) => '<STMTTRN><DTPOSTED>$d<TRNAMT>$v<MEMO>LOJA</STMTTRN>';
    final e = lerOfx('<OFX>${bloco('20261110', '-10.00')}${bloco('20261399', '-1.00')}${bloco('20261111', 'abc')}'
        '<DTEND>99999999<LEDGERBAL><BALAMT>x<DTASOF>20261399</LEDGERBAL>');
    expect(e.transacoes.length, 1);
    expect(e.ignoradas.length, 2);
  });

  test('CSV do Nubank e do PicPay com linhas ruins', () async {
    final n = await lerExtrato('a.csv', bytes('Data,Valor,Identificador,Descrição\n10/11/2026,-5.00,1,Padaria\n'
        '99/11/2026,-6.00,2,Ruim\n11/11/2026,abc7,3,Ruim\n12/11/2026\n'));
    expect(n.transacoes.length, 1);
    expect(n.ignoradas.length, 2);
    await expectLater(lerExtrato('a.csv', bytes('Data,Valor,Identificador,Descrição\nxx/11/2026,-5.00,1,A\n')),
        throwsFormatException);
    final p = lerCsvConhecido('Data,Hora,Tipo,Origem / Destino,Valor\n10/11/2026,1,Pix,Fulano,-5.00\n'
        '11/11/2026,1,Pix,Fulano,1O.00\n12/11/2026,Pix 3\n', 'PicPay');
    expect(p.transacoes.length, 1);
    expect(p.ignoradas.length, 2);
  });

  test('fatura CSV avisa as linhas que ficaram de fora', () {
    final f = lerFaturaCsv('date,title,amount\n2026-11-10,Loja,10.00\n2026-11-11,Loja,1x0\n2026-11-12,Loja 9\n');
    expect(f.itens.length, 1);
    expect(f.avisos.first, startsWith('2 linhas ficaram de fora'));
  });

  test('data ou valor impossível fica de fora', () async {
    final e = await lerExtrato('a.csv',
        bytes('data;descricao;valor\n10/11/2026;ok;-1,00\n10/11/9999;longe;-1,00\n10/11/2026;grudado;-999999999,00\n'));
    expect(e.transacoes.length, 1);
    expect(e.ignoradas.length, 2);
    expect(dataFlex('2026-02-30'), isNull);
  });

  test('meta com o mesmo nome é recusada', () async {
    final b = await novoBanco();
    await b.salvarMeta(Meta(nome: 'Viagem', alvo: 100, guardado: 0));
    await expectLater(b.salvarMeta(Meta(nome: 'viagem ', alvo: 50, guardado: 0)), throwsArgumentError);
    final m = (await b.metas()).single;
    await b.salvarMeta(Meta(id: m.id, nome: 'Viagem', alvo: 200, guardado: 0));
    // duas com o mesmo nome criadas antes desta regra continuam podendo ser mexidas
    await b.db.insert('metas', emCentavos('metas', {'nome': 'Viagem', 'alvo': 10, 'guardado': 0, 'criada': '2026-12-01'}));
    await b.salvarMeta(Meta(id: m.id, nome: 'Viagem', alvo: 300, guardado: 0));
  });

  test('veio do extrato em um aparelho continua sendo do extrato', () {
    Map<String, Object?> l(int i) => {'descricao': 'x', 'importado': i};
    final (doc, _) = juntar({'lancamentos': {'c': l(0)}}, {'lancamentos': {'c': l(0)}}, {'lancamentos': {'c': l(1)}},
        {}, {});
    final (volta, _) = juntar({'lancamentos': {'c': l(0)}}, {'lancamentos': {'c': l(1)}}, {'lancamentos': {'c': l(0)}},
        {}, {});
    expect([doc['lancamentos']!['c']!['importado'], volta['lancamentos']!['c']!['importado']], [1, 1]);
  });
}
