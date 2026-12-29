// Contas a pagar: parcelas, pago/não pago e confirmação pelo extrato (dados inventados).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/calendario.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:minhas_financas/copia.dart' show cifrar, decifrar;
import 'package:minhas_financas/sincronia.dart' as sinc;

import 'banco_test.dart' show novoBanco;

final hoje = DateTime(2027, 1, 5);

Future<void> doExtrato(Banco b, DateTime data, String desc, double valor) async {
  final cat = (await b.categorias('saida')).firstWhere((c) => c.nome == 'Outras despesas');
  await b.salvarLancamento(Lancamento(data: data, descricao: desc, valor: valor, tipo: 'saida', categoriaId: cat.id));
  await b.db.rawUpdate("UPDATE lancamentos SET origem = 'Banco Teste' WHERE descricao = ?", [desc]);
}

Lancamento luz(int ano, int mes, int dia) => Lancamento(
    data: DateTime(ano, mes, dia), descricao: 'CIA LUZ TESTE', valor: 180, tipo: 'saida', categoriaId: 1,
    categoria: 'Contas e serviços', contaId: 1);

void main() {
  test('parcelas param na última; todo mês cai no fim dos meses curtos', () async {
    final b = await novoBanco();
    await cp.salvar(b, 'Loja Exemplo', 350, DateTime(2027, 1, 20), vezes: 2, primeira: 5);
    expect((await cp.doMes(b, 2027, 1, hoje)).single.parcela, '5 de 6');
    expect((await cp.doMes(b, 2027, 2, hoje)).single.parcela, '6 de 6');
    expect(await cp.doMes(b, 2027, 3, hoje), isEmpty);
    await cp.salvar(b, 'Internet', 120, DateTime(2027, 1, 31));
    final fev = (await cp.doMes(b, 2027, 2, hoje)).where((o) => o.conta.nome == 'Internet').single;
    expect((fev.vencimento, fev.parcela), (DateTime(2027, 2, 28), 'todo mês'));
    for (final (nome, valor, vezes) in [('', 10.0, null), ('X', 0.0, null), ('X', 10.0, 0)]) {
      expect(() => cp.salvar(b, nome, valor, hoje, vezes: vezes), throwsArgumentError);
    }
  });

  test('atrasada de mês anterior continua; avisos', () async {
    final b = await novoBanco();
    await cp.salvar(b, 'Água', 95, DateTime(2026, 12, 2));
    expect([for (final o in await cp.doMes(b, 2027, 1, hoje)) (o.mes, o.situacao, o.dias)],
        [('2026-12', 'atrasada', 34), ('2027-01', 'atrasada', 3)]);
    expect([for (final o in await cp.avisos(b, hoje)) o.mes], ['2026-12', '2027-01']);
  });

  test('em dinheiro lança o gasto e desmarcar tira; no banco só marca', () async {
    final b = await novoBanco();
    final i = await cp.salvar(b, 'Curso', 215, DateTime(2027, 1, 5), categoria: 'Educação');
    await cp.pagar(b, i, '2027-01', DateTime(2027, 1, 4), 215, 'dinheiro');
    final l = await b.lancamentos(2027, 1, anoTodo: true);
    expect((l.single.descricao, l.single.valor, l.single.categoria), ('Curso', 215, 'Educação'));
    expect((await cp.doMes(b, 2027, 1, hoje)).single.situacao, 'paga');
    await cp.desmarcar(b, i, '2027-01');
    expect(await b.lancamentos(2027, 1, anoTodo: true), isEmpty);
    await cp.pagar(b, i, '2027-01', DateTime(2027, 1, 4), 215, 'banco');
    expect(await b.lancamentos(2027, 1, anoTodo: true), isEmpty);
  });

  test('extrato sugere, confirmar marca, recusar não pergunta de novo', () async {
    final b = await novoBanco();
    await cp.salvar(b, 'Água', 95, DateTime(2027, 1, 2));
    await cp.salvar(b, 'Aluguel', 900, DateTime(2027, 1, 3));
    await doExtrato(b, DateTime(2027, 1, 3), 'PAGAMENTO BOLETO SANEAMENTO', 96.90);
    await doExtrato(b, DateTime(2027, 1, 3), 'PADARIA', 12);
    await doExtrato(b, DateTime(2027, 1, 3), 'OUTRA COISA', 900);
    final s = await cp.sugestoes(b, hoje);
    expect([for (final x in s) (x.conta.conta.nome, x.tipo, x.lanc.valor)],
        [('Água', 'essa', 96.90), ('Aluguel', 'essa', 900)]);
    await cp.confirmar(b, s.first);
    await cp.recusar(b, s.last);
    expect(await cp.sugestoes(b, hoje), isEmpty);
    expect([for (final o in await cp.doMes(b, 2027, 1, hoje)) o.situacao], ['paga', 'atrasada']);
  });

  test('pago em dinheiro que também veio no extrato não fica duplicado', () async {
    final b = await novoBanco();
    final i = await cp.salvar(b, 'Curso', 215, DateTime(2027, 1, 5));
    await cp.pagar(b, i, '2027-01', DateTime(2027, 1, 4), 215, 'dinheiro');
    await doExtrato(b, DateTime(2027, 1, 4), 'PIX ESCOLA EXEMPLO', 215);
    final s = await cp.sugestoes(b, hoje);
    expect([for (final x in s) x.tipo], ['mesmo']);
    await cp.confirmar(b, s.single);
    expect([for (final l in await b.lancamentos(2027, 1, anoTodo: true)) l.descricao], ['PIX ESCOLA EXEMPLO']);
    await cp.excluir(b, i);
    expect(await cp.listar(b), isEmpty);
    expect(await b.db.query('config', where: "chave GLOB 'pag*'"), isEmpty);
  });

  test('calendário, projeção e falta pagar não contam duas vezes', () async {
    final b = await novoBanco();
    final ls = [for (final m in [10, 11, 12]) luz(2026, m, 12)];
    await cp.salvar(b, 'Luz', 182, DateTime(2027, 1, 12), vezes: 1, categoria: 'Contas e serviços');
    await cp.salvar(b, 'Carro', 1250, DateTime(2027, 1, 10), vezes: 2);
    final p = projecao(ls, 2027, 1, DateTime(2027, 1, 1), previstos: await cp.previstos(b, 2027, 1, hoje))!;
    expect([for (final d in p.dias) ...d.previstas], isEmpty);
    expect([for (final d in p.dias) ...d.postos.map((x) => x.descricao)], ['Carro', 'Luz']);
    final f = faltaPagar([...ls, Lancamento(data: DateTime(2027, 1, 2), descricao: 'MERCADO', valor: 50, tipo: 'saida', categoriaId: 1, categoria: 'Mercado')], 2027, 1, hoje,
        previstos: await cp.previstos(b, 2027, 1, hoje))!;
    expect([for (final i in f.itens) i.nome]..sort(), ['Carro', 'Luz']);
    expect(f.total, 1432);
    final cal = diasDoMes(const [], 2027, 1, const [], hoje: hoje, previstos: await cp.previstos(b, 2027, 1, hoje));
    expect([for (final d in cal.dias) ...d.postos.map((x) => (d.dia.day, x.descricao, x.esperado))],
        [(10, 'Carro', true), (12, 'Luz', true)]);
  });

  test('sincroniza, e um aparelho antigo não apaga', () async {
    final b = await novoBanco(), outro = await novoBanco();
    final i = await cp.salvar(b, 'Internet', 120, DateTime(2027, 1, 8));
    await cp.pagar(b, i, '2027-01', DateTime(2027, 1, 5), 120, 'banco');
    var (arquivo, _) = await sinc.sincronizar(b.db, null, 'senha-teste');
    (arquivo, _) = await sinc.sincronizar(outro.db, arquivo, 'senha-teste');
    expect((await cp.doMes(outro, 2027, 1, hoje)).single.situacao, 'paga');
    final doc = await decifrar(arquivo, 'senha-teste');
    doc.remove('contas_a_pagar');
    (doc['dados'] as Map)['config'] = <String, dynamic>{};
    await sinc.sincronizar(b.db, await cifrar(doc, 'senha-teste'), 'senha-teste');
    expect([for (final c in await cp.listar(b)) c.nome], ['Internet']);
  });
}
