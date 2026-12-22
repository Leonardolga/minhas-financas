import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/formas.dart';

void main() {
  // formas.json: descrições inventadas e o que o app do computador responde para cada uma.
  test('tipo da transação e pessoa iguais aos do computador', () {
    final casos = jsonDecode(File('test/amostras/formas.json').readAsStringSync()) as List;
    for (final c in casos) {
      final (forma, pessoa) = classificarForma(c[0] as String);
      expect([forma, pessoa], [c[1], c[2]], reason: c[0] as String);
    }
  });
}
