# Minhas Finanças para Android

Antes de compilar ou testar, copie a base de empresas (ela fica uma vez só no repositório, na raiz):

```
mkdir -p assets && cp ../empresas.bin assets/
flutter pub get
flutter test test/empresas_test.dart
```
