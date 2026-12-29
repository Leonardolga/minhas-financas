import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/google_login.dart';

/// Faz de navegador: visita o endereço de volta como o Google faria.
Future<void> Function(Uri) navegador(Map<String, String> Function(Uri) resposta, List<int> situacoes) => (url) async {
      final volta = Uri.parse(url.queryParameters['redirect_uri']!);
      Future<void> visitar(Uri u) async {
        final c = HttpClient();
        final r = await (await c.getUrl(u)).close();
        situacoes.add(r.statusCode);
        await r.drain<void>();
        c.close();
      }

      await visitar(volta.replace(path: '/favicon.ico'));
      await visitar(volta.replace(queryParameters: resposta(url)));
    };

void main() {
  test('login no computador: a volta do navegador vira o acesso guardado', () async {
    final situacoes = <int>[];
    Map<String, String>? pedido;
    final refresh = await entrarComGoogle(
      abrir: navegador((u) => {'code': 'abc', 'state': u.queryParameters['state']!}, situacoes),
      trocar: (campos) async {
        pedido = campos;
        return {'refresh_token': 'r1', 'scope': escopoDrive};
      },
    );
    expect(refresh, 'r1');
    expect(situacoes, [404, 200]);
    expect(pedido!['code'], 'abc');
    expect(pedido!['code_verifier']!.length, greaterThan(40));
  });

  test('login recusado ou sem a permissão do Drive avisa', () async {
    await expectLater(
        entrarComGoogle(abrir: navegador((u) => {'error': 'access_denied', 'state': u.queryParameters['state']!}, [])),
        throwsA(isA<FalhaLogin>()));
    await expectLater(
        entrarComGoogle(
            abrir: navegador((u) => {'code': 'abc', 'state': u.queryParameters['state']!}, []),
            trocar: (_) async => {'refresh_token': 'r1', 'scope': 'email'}),
        throwsA(isA<FalhaLogin>()));
    await expectLater(entrarComGoogle(abrir: (_) async {}, cancelar: Future.value()), throwsA(isA<FalhaLogin>()));
  });
}
