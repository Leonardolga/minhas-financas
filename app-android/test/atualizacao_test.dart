import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/atualizacao.dart';

void main() {
  test('só baixa versão mais nova, e só aceita o arquivo publicado', () async {
    final programa = utf8.encode('instalador inventado');
    var soma = sha256.convert(programa).toString();
    final servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    servidor.listen((p) async {
      if (p.uri.path.endsWith('.json')) {
        p.response.write(jsonEncode({'versao': 7, 'arquivo': 'novo.exe', 'sha256': soma.toUpperCase()}));
      } else {
        p.response.add(programa);
      }
      await p.response.close();
    });
    final endereco = 'http://127.0.0.1:${servidor.port}/x/versao-windows.json';
    final pasta = Directory.systemTemp.createTempSync('atualiza');

    expect(await procurarAtualizacao(atual: 7, endereco: endereco), isNull);
    final nova = (await procurarAtualizacao(atual: 6, endereco: endereco))!;
    expect(nova.endereco.path, '/x/novo.exe');
    expect((await baixarInstalador(nova, pasta: pasta)).readAsBytesSync(), programa);

    soma = 'errada';
    final ruim = (await procurarAtualizacao(atual: 6, endereco: endereco))!;
    await expectLater(baixarInstalador(ruim, pasta: pasta), throwsA(isA<FalhaAtualizacao>()));
    await servidor.close(force: true);
    await expectLater(procurarAtualizacao(atual: 6, endereco: endereco), throwsA(isA<FalhaAtualizacao>()));
    pasta.deleteSync(recursive: true);
  });
}
