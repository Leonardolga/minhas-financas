// Entrada da versão de teste para Windows: o mesmo app do celular, com o banco aberto por
// sqflite_common_ffi (SQLite3 Multiple Ciphers) numa pasta própria, separada do programa atual.
// Montado pelo .github/workflows/teste-app-windows.yml.
import 'dart:io';

import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/main.dart' as app;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  final pasta = Directory('${Platform.environment['LOCALAPPDATA'] ?? '.'}\\Minhas Financas Teste')
    ..createSync(recursive: true);
  Banco.fabrica = databaseFactoryFfi;
  Banco.pasta = pasta.path;
  Banco.pastaBackups = '${Platform.environment['USERPROFILE'] ?? '.'}\\Documents\\Minhas Financas Backups (teste)';
  app.main();
}
