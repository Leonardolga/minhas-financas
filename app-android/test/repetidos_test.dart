// A mesma compra escrita de jeitos diferentes (dados inventados).
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/importador.dart';
import 'package:minhas_financas/pdf_texto.dart';
import 'package:minhas_financas/repetidos.dart' as rp;

import 'banco_test.dart' show novoBanco;

final dia = DateTime(2026, 12, 9);

void main() {
  test('o hífen que o leitor de PDF devolve como caractere de controle vira hífen', () {
    final letras = [Letra('A', 0, 5, 0, 8), Letra('\u0002', 5, 8, 0, 8), Letra('B', 8, 13, 0, 8)];
    expect(montarTexto(letras), 'A-B');
  });

  test('mesma compra escrita de dois jeitos', () {
    expect(rp.mesmoNome('COMPRA DÉBITO ELCSS GARAGE PARK 0912', 'GARAGE PARK'), isTrue);
    expect(rp.mesmoNome('PIX ENVIADO MARIA SOUZA', 'PIX TRANSF MARIA SOUZA 09/12'), isTrue);
    expect(rp.mesmoNome('PIX ENVIADO MARIA SOUZA', 'PIX ENVIADO JOAO LIMA'), isFalse);
    expect(rp.mesmoNome('COMPRA DÉBITO 1234', 'PAGAMENTO 99'), isFalse);
  });

  test('importar reconhece o que já entrou com outro nome, uma vez cada', () {
    final existentes = [(dia, 'GARAGE PARK', -20.0)];
    const longo = 'COMPRA DÉBITO ELCSS GARAGE PARK 0912';
    expect(rp.jaNoApp([(dia, longo, -20.0), (dia, longo, -20.0)], existentes, {}), {0});
    expect(rp.jaNoApp([(dia, 'GARAGE PARK', -20.0), (dia, longo, -20.0)], existentes, {0}), isEmpty);
  });

  test('banco: não entra de novo, acha, apaga a cópia e lembra o "são duas"', () async {
    final b = await novoBanco();
    final cat = (await b.categorias('saida')).firstWhere((c) => c.nome == 'Outras despesas').id;
    final conta = await b.salvarConta(const Conta(nome: 'Banco Teste'));
    final curta = Transacao(dia, 'GARAGE PARK', -20);
    final longa = Transacao(dia, 'COMPRA DÉBITO ELCSS GARAGE PARK 0912', -20);
    await b.importar([(curta, 'k1', cat)], 'Teste', contaId: conta);
    expect(await rp.jaComOutroNome(b, [longa], conta, {}), {0});
    await b.importar([(longa, 'k2', cat)], 'Teste', contaId: conta);
    var grupos = await rp.repetidos(b);
    expect(grupos.single.length, 2);
    await rp.apagarCopias(b, grupos.single);
    expect(await rp.repetidos(b), isEmpty);
    await b.importar([(longa, 'k3', cat)], 'Teste', contaId: conta);
    grupos = await rp.repetidos(b);
    await rp.naoSaoRepetidos(b, [for (final l in grupos.single) l.id!]);
    expect(await rp.repetidos(b), isEmpty);
  });
}
