// PIN do perfil (dados inventados): bloqueio que não zera ao reabrir e guarda lenta.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/bloqueio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cinco PINs errados bloqueiam, e reabrir o app não zera', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final t = DateTime(2027, 1, 2, 10);
    for (var i = 0; i < 4; i++) {
      await Seguranca.anotarTentativa('a', false, agora: t);
    }
    expect(await Seguranca.espera('a', agora: t), 0);
    await Seguranca.anotarTentativa('a', false, agora: t);
    expect(await Seguranca.espera('a', agora: t), 30);
    expect(await Seguranca.espera('a', agora: t.add(const Duration(seconds: 31))), 0);
    await Seguranca.anotarTentativa('a', true, agora: t);
    await Seguranca.anotarTentativa('a', false, agora: t);
    expect(await Seguranca.espera('a', agora: t), 0);
  });

  test('o PIN antigo continua entrando e passa a ser guardado do jeito novo', () async {
    final antigo = sha256.convert(utf8.encode('sal:1234')).toString();
    FlutterSecureStorage.setMockInitialValues({'pin_sal_a': 'sal', 'pin_hash_a': antigo});
    expect(await Seguranca.confere('0000', 'a'), isFalse);
    expect(await Seguranca.confere('1234', 'a'), isTrue);
    expect(await const FlutterSecureStorage().read(key: 'pin_hash_a'), isNot(antigo));
    expect(await Seguranca.confere('1234', 'a'), isTrue);
    expect(await Seguranca.confere('1235', 'a'), isFalse);
  });
}
