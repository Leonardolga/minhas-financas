// Entrada da versão de teste para Windows: o mesmo app do celular, com o banco aberto por
// sqflite_common_ffi (SQLite3 Multiple Ciphers) numa pasta própria, separada do programa atual.
// Montado pelo .github/workflows/teste-app-windows.yml.
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:minhas_financas/atualizacao.dart';
import 'package:minhas_financas/banco.dart';
import 'package:minhas_financas/main.dart' as app;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Antes de abrir os dados: se há versão nova, instala. Qualquer problema, o app abre como está.
Future<void> atualizarAoAbrir(Directory pasta) async {
  if (versaoWindows == 0 || !instalado) return;
  try {
    final nova = await procurarAtualizacao(espera: const Duration(seconds: 4));
    if (nova == null) return;
    // uma tentativa por versão: se a instalação falhar, o app não fica preso tentando
    final tentada = File('${pasta.path}\\atualizacao.txt');
    if (tentada.existsSync() && tentada.readAsStringSync() == '${nova.numero}') return;
    runApp(const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
            body: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Atualizando o Minhas Finanças... ele fecha e abre de novo sozinho.'),
        ])))));
    final arquivo = await baixarInstalador(nova);
    tentada.writeAsStringSync('${nova.numero}');
    await instalar(arquivo);
  } catch (_) {
    // sem internet ou arquivo com problema: segue com a versão instalada
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final pasta = Directory('${Platform.environment['LOCALAPPDATA'] ?? '.'}\\Minhas Financas Teste')
    ..createSync(recursive: true);
  Banco.fabrica = databaseFactoryFfi;
  Banco.pasta = pasta.path;
  Banco.pastaBackups = '${Platform.environment['USERPROFILE'] ?? '.'}\\Documents\\Minhas Financas Backups (teste)';
  await atualizarAoAbrir(pasta);
  app.main();
}
