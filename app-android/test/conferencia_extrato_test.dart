// O app contra o arquivo do extrato (dados inventados): sobras, faltas, leitura do PDF e sincronização.
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/conferencia.dart';
import 'package:minhas_financas/importador.dart';
import 'package:minhas_financas/repetidos.dart' as rp;
import 'package:minhas_financas/sincronia.dart';

import 'sincronia_test.dart' show novo, senha;

Transacao mov(int dia, String desc, double valor) => Transacao(DateTime(2026, 11, dia), desc, valor);

void main() {
  test('na mesma conta vale dia e valor, mesmo com nome todo diferente', () {
    final existentes = [(DateTime(2026, 11, 9), 'MARIA S', -20.0), (DateTime(2026, 11, 9), 'PADARIA SOL', -8.0)];
    final novos = [
      (DateTime(2026, 11, 9), 'PIX QR 000123', -20.0),
      (DateTime(2026, 11, 9), 'FARMACIA', -20.0),
      (DateTime(2026, 11, 9), 'PADARIA SOL', -8.0)
    ];
    expect(rp.jaNoApp(novos, existentes, {2}, soPeloNome: false), {0});
    expect(rp.jaNoApp(novos, existentes, {2}), isEmpty);
  });

  test('confere o extrato: sobra, falta, à mão, conta reconhecida e apagar', () async {
    final b = await novo();
    final cat = (await b.categorias('saida')).firstWhere((c) => c.nome == 'Outras despesas').id;
    final conta = await b.salvarConta(const Conta(nome: 'Banco Teste'));
    final ts = [mov(3, 'LOJA A', -20), mov(4, 'LOJA B', -8), mov(5, 'LOJA C', -7), mov(9, 'LOJA D', -1)];
    await b.importar([(ts[0], 'k1', cat), (ts[1], 'k2', cat), (mov(3, 'COMPRA DEBITO LOJA 1111', -20), 'k3', cat)],
        'Teste', contaId: conta);
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 11, 4), descricao: 'Feira', valor: 5, tipo: 'saida', categoriaId: cat, contaId: conta));
    var r = (await b.conferirExtrato([ts], conta))!;
    expect([for (final l in r.sobram) l.descricao], ['COMPRA DEBITO LOJA 1111']);
    expect([for (final t in r.faltam) t.descricao], ['LOJA C', 'LOJA D']);
    expect([for (final l in r.aMao) l.descricao], ['Feira']);
    expect(r.bate, isFalse);
    await b.excluirLancamentos([for (final l in r.sobram) l.id!]);
    await b.importar([(ts[2], 'k4', cat), (ts[3], 'k5', cat)], 'Teste', contaId: conta);
    r = (await b.conferirExtrato([ts, ts], conta))!;
    expect(r.bate, isTrue);
    expect(r.noArquivo, 4);
    expect(await b.contaComOsMesmos(ts), conta);
    expect(await b.contaComOsMesmos([mov(20, 'NOVA', -1), ts[0]]), isNull);
    expect(await b.conferirExtrato([ts], null), isNull);
  });

  test('a leitura do PDF fecha com o saldo de cada dia', () {
    final saldos = {DateTime(2026, 11, 2): 100.0, DateTime(2026, 11, 5): 70.0, DateTime(2026, 11, 9): 80.0};
    final boas = [mov(1, 'ANTES', -999), mov(3, 'A', -10), mov(5, 'B', -20), mov(9, 'C', 10)];
    expect(leituraNaoFecha(saldos, boas), isEmpty);
    expect(leituraNaoFecha(saldos, [boas[0], boas[1], boas[3]]), [(DateTime(2026, 11, 5), 90.0, 70.0)]);
  });

  test('sincronizar: a mesma compra escrita de dois jeitos não vira duas', () async {
    final pc = await novo(), cel = await novo();
    Future<void> entra(Banco b, String desc, String chave) async {
      final cat = (await b.categorias('saida')).firstWhere((c) => c.nome == 'Lazer').id;
      await b.importar([(mov(9, desc, -20), chave, cat)], 'Teste');
    }

    await entra(pc, 'COMPRA DEBITO ELCSS GARAGE PARK 0911', 'a');
    await entra(pc, 'PADARIA SOL', 'b');
    await entra(pc, 'PADARIA SOL', 'c');
    await entra(cel, 'GARAGE PARK', 'd');
    await entra(cel, 'COMPRA DEBITO PADARIA SOL 09/11', 'e');
    await entra(cel, 'FARMACIA LUA', 'f');
    Future<int> quantos(Banco b) async => (await b.lancamentos(2026, 11)).length;
    var (arq, _) = await sincronizar(pc.db, null, senha);
    (arq, _) = await sincronizar(cel.db, arq, senha);
    (arq, _) = await sincronizar(pc.db, arq, senha);
    expect(await quantos(cel), 4);
    expect(await quantos(pc), 4);
  });
}
