// O mesmo que tests/test_virada_do_mes.py: baixa sozinha só sem dúvida e orçamento de categoria excluída.
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/contas_pagar.dart' as cp;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Banco> novoBanco() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false));
  return Banco.paraTeste(db);
}

void main() {
  Future<(int, int)> marcou(String conta, String gasto, double valor) async {
    final b = await novoBanco();
    final cat = (await b.categorias('saida')).firstWhere((c) => c.nome == 'Compras').id;
    await cp.salvar(b, conta, 400, DateTime(2027, 1, 10));
    await b.salvarLancamento(
        Lancamento(data: DateTime(2027, 1, 9), descricao: gasto, valor: valor, tipo: 'saida', categoriaId: cat));
    await b.db.update('lancamentos', {'origem': 'Itaú'});
    final feitas = await cp.marcarPeloExtrato(b, DateTime(2027, 1, 11));
    return (feitas.length, (await cp.sugestoes(b, DateTime(2027, 1, 11))).length);
  }

  test('uma palavra em comum com valor diferente só pergunta', () async {
    expect(await marcou('Aluguel da casa', 'CASA DAS TINTAS', 310), (0, 1));
    expect(await marcou('Escola Santa Maria', 'FARMACIA SANTA MARIA', 310), (0, 1));
    expect((await marcou('Internet Fibra Sol', 'INTERNET FIBRA SOL LTDA', 470)).$1, 1);
    expect((await marcou('Aluguel da casa', 'PIX ALUGUEL IMOVEL', 400)).$1, 1);
  });

  test('categoria excluída não devolve o orçamento ao recriar', () async {
    final b = await novoBanco();
    final id = await b.criarCategoria('Viagem', 'saida');
    await b.definirOrcamento(id, 100, ano: 2027, mes: 1);
    await b.definirOrcamento(id, 150, ano: 2027, mes: 2);
    await b.excluirCategoria(id);
    final nova = await b.criarCategoria('Viagem', 'saida');
    expect((await b.valoresDoOrcamento('2027-02'))[nova], null);
  });

  test('categoria usada numa conta a pagar: pede para trocar antes de excluir', () async {
    final b = await novoBanco();
    final id = await b.criarCategoria('Bicho', 'saida');
    await cp.salvar(b, 'Ração inventada', 80, DateTime(2027, 1, 3), categoria: 'Bicho');
    await expectLater(b.excluirCategoria(id), throwsA(predicate((x) => '$x'.contains('Ração inventada'))));
    expect((await b.categorias('saida')).any((c) => c.id == id), true);
  });

  test('excluir categoria limpa conta encerrada, anotado e marca de fixa', () async {
    final b = await novoBanco();
    final id = await b.criarCategoria('Bicho', 'saida');
    final conta = await cp.salvar(b, 'Vacina inventada', 80, DateTime(2027, 1, 3), vezes: 1, categoria: 'Bicho');
    await cp.pagar(b, conta, '2027-01', DateTime(2027, 1, 3), 80, 'banco');
    await b.db.insert('previstos',
        emCentavos('previstos', {'data': '2027-02-03', 'descricao': 'Banho', 'valor': 50, 'tipo': 'saida', 'categoria': 'Bicho'}));
    await b.definirCategoriasFixas({'Bicho', 'Moradia'});
    await b.excluirCategoria(id);
    expect((await cp.listar(b)).single.categoria, '');
    expect((await b.categoriasFixas()).contains('Bicho'), false);
    expect((await b.db.query('previstos')).single['categoria'], '');
  });
}
