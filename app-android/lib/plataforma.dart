// Diferenças entre o celular e a versão de teste para Windows (o mesmo app nos dois).
import 'dart:io';

/// Rodando como programa de computador (versão de teste para Windows).
bool get noComputador => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

/// Como chamar o aparelho nos textos.
String get aparelho => noComputador ? 'computador' : 'celular';
