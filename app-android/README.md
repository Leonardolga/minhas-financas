# Minhas Finanças para Android

O mesmo app do computador, feito em Flutter para Android. Os dados ficam só no celular, num banco
criptografado (SQLCipher) cuja chave fica no cofre do Android. O app abre com PIN ou digital.

Etapa 1 (esta): lançamentos com categoria automática, resumo do mês com rosca, categorias e regras.
Próximas: importar extratos, orçamento, metas, calculadora e cópia criptografada no Google Drive da pessoa.

O GitHub gera o APK assinado a cada versão nova (`version:` no `pubspec.yaml`), na release `android-vX.Y.Z`.

Testes: `flutter test test/formato_regras_test.dart test/banco_test.dart`.
Fotos das telas com dados inventados: `flutter test --update-goldens test/fotos_test.dart` (ficam em `test/fotos/`).
