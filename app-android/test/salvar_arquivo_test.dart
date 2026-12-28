// Salvar um arquivo que está aberto em outro programa (no Windows o PDF aberto fica travado) tem que avisar.
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:minhas_financas/telas/comum.dart';

class _Travado extends FilePickerPlatform {
  @override
  Future<Uri?> saveFile(
          {required String fileName, required Uint8List bytes, required String mimeType, String? dialogTitle,
          String? initialDirectory, List<String>? allowedExtensions, Function(FilePickerStatus)? onFileSaving,
          DarwinOptions darwinOptions = const DarwinOptions(), WindowsOptions windowsOptions = const WindowsOptions(),
          LinuxOptions linuxOptions = const LinuxOptions(), WebOptions webOptions = const WebOptions()}) async =>
      throw const FileSystemException('arquivo em uso');
}

void main() {
  testWidgets('arquivo travado avisa e não dá erro', (t) async {
    FilePickerPlatform.instance = _Travado();
    late BuildContext dentro;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (c) {
      dentro = c;
      return const SizedBox();
    }))));
    final uri = await salvarArquivo(dentro, nome: 'relatorio.pdf', bytes: Uint8List(1), titulo: 'Salvar');
    await t.pump();
    expect(uri, isNull);
    expect(find.textContaining('Não deu para salvar'), findsOneWidget);
  });
}
