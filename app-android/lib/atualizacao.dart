// Atualização sozinha do app de computador: ao abrir, vê se o GitHub tem versão mais nova, baixa o
// instalador, confere o arquivo e instala por cima. Os dados ficam em outra pasta e não são tocados.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Número da versão montada no GitHub (0 = cópia feita à mão: não se atualiza).
const versaoWindows = int.fromEnvironment('VERSAO_WINDOWS');

const enderecoVersao =
    'https://github.com/Leonardolga/minhas-financas/releases/download/windows-teste/versao-windows.json';

class VersaoNova {
  const VersaoNova(this.numero, this.endereco, this.sha256);
  final int numero;
  final Uri endereco;
  final String sha256;
}

class FalhaAtualizacao implements Exception {
  const FalhaAtualizacao(this.texto);
  final String texto;
  @override
  String toString() => texto;
}

/// Só o programa instalado se troca sozinho (o .zip solto não tem desinstalador ao lado).
bool get instalado =>
    Platform.isWindows && File('${File(Platform.resolvedExecutable).parent.path}\\unins000.exe').existsSync();

Future<List<int>> _baixar(Uri url, Duration espera) async {
  final cliente = HttpClient()..connectionTimeout = espera;
  try {
    final resposta = await (await cliente.getUrl(url)).close().timeout(espera);
    if (resposta.statusCode != 200) throw FalhaAtualizacao('O GitHub respondeu ${resposta.statusCode}.');
    final partes = BytesBuilder(copy: false);
    await for (final p in resposta.timeout(espera)) {
      partes.add(p);
    }
    return partes.takeBytes();
  } on IOException {
    throw const FalhaAtualizacao('Sem internet: não consegui procurar a atualização.');
  } on TimeoutException {
    throw const FalhaAtualizacao('O GitHub demorou demais. Tente de novo daqui a pouco.');
  } finally {
    cliente.close(force: true);
  }
}

/// A versão mais nova que esta, ou null se já está em dia.
Future<VersaoNova?> procurarAtualizacao(
    {int atual = versaoWindows, String endereco = enderecoVersao, Duration espera = const Duration(seconds: 5)}) async {
  final bytes = await _baixar(Uri.parse(endereco), espera);
  try {
    final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final numero = j['versao'] as int;
    if (numero <= atual) return null;
    return VersaoNova(numero, Uri.parse(endereco).resolve(j['arquivo'] as String), (j['sha256'] as String).toLowerCase());
  } catch (_) {
    throw const FalhaAtualizacao('Não entendi a resposta sobre a versão nova.');
  }
}

/// Baixa o instalador e só devolve o arquivo se ele for exatamente o publicado.
Future<File> baixarInstalador(VersaoNova nova, {Directory? pasta}) async {
  final bytes = await _baixar(nova.endereco, const Duration(seconds: 90));
  if (sha256.convert(bytes).toString() != nova.sha256) {
    throw const FalhaAtualizacao('O arquivo baixado veio incompleto. Tente de novo mais tarde.');
  }
  final destino = File('${(pasta ?? Directory.systemTemp).path}${Platform.pathSeparator}atualizar-minhas-financas.exe');
  await destino.writeAsBytes(bytes, flush: true);
  return destino;
}

/// Instala sem perguntar e fecha o app; o instalador abre a versão nova no fim.
Future<Never> instalar(File instalador) async {
  await Process.start(
      instalador.path, const ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-', '/CLOSEAPPLICATIONS'],
      mode: ProcessStartMode.detached);
  exit(0);
}
