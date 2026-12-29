// Importar planilha do Excel (arquivo inventado).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/importador.dart';

void main() {
  test('lê datas, valores e textos da planilha, pulando o que não tem valor', () async {
    final e = await lerExtrato('planilha.xlsx', File('test/amostras/planilha.xlsx').readAsBytesSync());
    expect([for (final t in e.transacoes) (t.data, t.descricao, t.valor)], [
      (DateTime(2026, 3, 5), 'SALARIO EMPRESA FICTICIA', 4200.0),
      (DateTime(2026, 3, 6), 'MERCADO INVENTADO', -154.37),
      (DateTime(2026, 3, 11), 'FARMACIA DE TESTE', -12.5),
    ]);
  });

  test('arquivo que não é planilha avisa com clareza', () async {
    await expectLater(lerExtrato('x.xlsx', File('pubspec.yaml').readAsBytesSync()), throwsFormatException);
  });
}
