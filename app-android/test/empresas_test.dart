import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/empresas.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Só nomes de redes conhecidas e nomes inventados. As respostas são as mesmas de tests/test_empresas.py.
void main() {
  final base = BaseEmpresas(File('assets/empresas.bin').readAsBytesSync());
  (String, bool)? cat(String d) {
    final e = base.consultar(d);
    return e == null ? null : (e.categoria, e.claro);
  }

  test('acha o nome da loja na descrição', () {
    expect(lojaDaDescricao('COMPRA DÉBITO ELCSS CACAU SHOW 2706'), 'CACAU SHOW');
    expect(lojaDaDescricao('PAGAMENTO DE PIX QR PADARIA CODE EXEMPLO S/A'), 'PADARIA EXEMPLO');
    expect(lojaDaDescricao('MC DONALDS -CT CAMPINAS'), 'MC DONALDS');
  });

  test('redes, nomes cortados, pessoas', () {
    expect(cat('COMPRA DÉBITO CACAU SHOW'), ('Alimentação', true));
    expect(cat('COMPRA DÉBITO ELCSS CHURRASCARI1407'), ('Alimentação', true));
    expect(cat('DROGARIA QUE NAO EXISTE XYZ'), ('Farmácia', true));
    expect(cat('AUTOPOSTOEXEMPLO'), ('Transporte', true));
    expect(cat('PIX ENVIADO JOANA DA SILVA PEREIRA'), isNull);
    expect(cat('COMPRA DÉBITO SILVA'), isNull);
    expect(cat('COMPRA DÉBITO XQZWK'), isNull);
  });

  test('igual ao programa do computador', () {
    final linhas = File('test/amostras/empresas.tsv').readAsLinesSync().where((l) => l.isNotEmpty);
    for (final l in linhas) {
      final [desc, categoria, claro] = l.split('\t');
      expect(cat(desc), categoria.isEmpty ? isNull : (categoria, claro == '1'), reason: desc);
    }
  });

  test('regra da pessoa vale antes; o antigo só muda com confirmação', () async {
    sqfliteFfiInit();
    final b = await Banco.paraTeste(await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false)));
    b.empresas = () async => base;
    final s = {for (final c in await b.categorias('saida')) c.nome: c.id};
    const d = 'COMPRA DÉBITO CACAU SHOW';
    expect(await b.categoriaPara(d, 'saida'), s['Alimentação']);
    await b.salvarLancamento(Lancamento(
        data: DateTime(2026, 1, 5), descricao: d, valor: 10, tipo: 'saida', categoriaId: s['Outras despesas']!));
    final achados = await b.reconhecerEmpresas();
    expect([for (final (l, c) in achados) (l.descricao, c.nome)], [(d, 'Alimentação')]);
    expect((await b.lancamentos(2026, 1)).single.categoria, 'Outras despesas');
    await b.aplicarEmpresas(achados);
    expect((await b.lancamentos(2026, 1)).single.categoria, 'Alimentação');
    await b.aprenderRegra(d, s['Lazer']!);
    expect(await b.categoriaPara(d, 'saida'), s['Lazer']);
  });
}
