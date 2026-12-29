import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'copia.dart';
import 'plataforma.dart';
import 'estado.dart';
import 'google_login.dart';
import 'perfis.dart';
import 'sincronia.dart';

/// Sincronizar sozinho pelo Google Drive da pessoa (mesma lógica do google_drive.py do computador).
/// O app só enxerga os arquivos que ele mesmo criou (drive.file) e o arquivo vai trancado com a senha.

const _canal = MethodChannel('minhasfinancas/google');
const _pasta = 'Minhas Finanças';
const prefixoArquivo = 'Sincronizacao Minhas Financas';
const _api = 'https://www.googleapis.com/drive/v3/files';
const _envio = 'https://www.googleapis.com/upload/drive/v3/files';

String nomeDoArquivo(String perfil) => '$prefixoArquivo - $perfil.mfsync';

/// Mensagem que pode ser mostrada à pessoa.
class FalhaSinc implements Exception {
  const FalhaSinc(this.texto);
  final String texto;
  @override
  String toString() => texto;
}

typedef Achado = ({String id, String nome, String versao});

abstract class Nuvem {
  /// Arquivos do app com este nome exato; sem nome, todos os de sincronização.
  Future<List<Achado>> listar([String? nome]);
  Future<Uint8List> baixar(String id);
  Future<void> criar(String nome, Uint8List conteudo);
  Future<void> atualizar(String id, Uint8List conteudo);
}

const _cofre = FlutterSecureStorage();

/// No computador o acesso de cada perfil fica no cofre do Windows: não vai no banco, nem na cópia, nem no arquivo.
String get _chaveGoogle => 'google_${perfilAtual.value.arquivo}';

Future<void> esquecerGoogle() => _cofre.delete(key: _chaveGoogle);

Future<Nuvem> _abrirNoComputador(bool interativo, Future<void>? cancelar) async {
  final chave = _chaveGoogle;
  try {
    var refresh = await _cofre.read(key: chave);
    if (interativo) {
      refresh = await entrarComGoogle(cancelar: cancelar);
      await _cofre.write(key: chave, value: refresh);
    }
    if (refresh == null) throw const FalhaSinc('O acesso ao Google não foi autorizado. Entre de novo.');
    final r = await pedirToken({'refresh_token': refresh, 'grant_type': 'refresh_token'});
    return Drive(r['access_token'] as String);
  } on FalhaLogin catch (x) {
    throw FalhaSinc(x.texto);
  }
}

/// Pede ao Android o acesso ao Drive. Com [interativo], abre a tela do Google se ainda não foi autorizado.
/// No computador, [interativo] abre o navegador; [cancelar] desiste da espera.
Future<Nuvem> abrirDrive({bool interativo = false, Future<void>? cancelar}) async {
  String? token;
  if (noComputador) return _abrirNoComputador(interativo, cancelar);
  try {
    token = await _canal.invokeMethod<String>('token', {'interativo': interativo});
  } on PlatformException catch (x) {
    throw FalhaSinc('Não consegui falar com o Google. Confira a internet. (${x.message})');
  }
  if (token == null) throw const FalhaSinc('O acesso ao Google não foi autorizado. Entre de novo.');
  return Drive(token);
}

class Drive implements Nuvem {
  Drive(this._token);
  final String _token;

  Future<Uint8List> _pedir(String metodo, Uri url, {List<int>? corpo, String? tipo}) async {
    final cliente = HttpClient()..connectionTimeout = const Duration(seconds: 30);
    try {
      final pedido = await cliente.openUrl(metodo, url);
      pedido.headers.set('Authorization', 'Bearer $_token');
      if (corpo != null) {
        pedido.headers.set('Content-Type', tipo!);
        pedido.contentLength = corpo.length;
        pedido.add(corpo);
      }
      final resposta = await pedido.close().timeout(const Duration(seconds: 60));
      final bytes = await resposta.fold(BytesBuilder(), (b, p) => b..add(p)).timeout(const Duration(seconds: 60));
      if (resposta.statusCode == 401) throw const FalhaSinc('O acesso ao Google venceu. Entre de novo.');
      if (resposta.statusCode >= 300) {
        throw FalhaSinc('O Google respondeu ${resposta.statusCode}. Tente de novo daqui a pouco.');
      }
      return bytes.takeBytes();
    } on IOException {
      throw const FalhaSinc('Sem internet: não consegui falar com o Google.');
    } on TimeoutException {
      throw const FalhaSinc('O Google demorou demais. Tente de novo daqui a pouco.');
    } finally {
      cliente.close();
    }
  }

  Future<Map<String, dynamic>> _json(String metodo, Uri url, {Object? corpo}) async => jsonDecode(utf8.decode(
      await _pedir(metodo, url,
          corpo: corpo == null ? null : utf8.encode(jsonEncode(corpo)),
          tipo: 'application/json'))) as Map<String, dynamic>;

  @override
  Future<List<Achado>> listar([String? nome]) async {
    final filtro = nome == null
        ? "name contains '$prefixoArquivo'"
        : "name = '${nome.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";
    final r = await _json('GET', Uri.parse(_api).replace(queryParameters: {
      'q': '$filtro and trashed = false',
      'fields': 'files(id,name,version)',
      'orderBy': 'createdTime',
    }));
    return [
      for (final f in r['files'] as List)
        (id: f['id'] as String, nome: f['name'] as String, versao: '${f['version']}')
    ];
  }

  @override
  Future<Uint8List> baixar(String id) => _pedir('GET', Uri.parse('$_api/$id?alt=media'));

  Future<String> _idDaPasta() async {
    final achada = await listar(_pasta);
    if (achada.isNotEmpty) return achada.first.id;
    final r = await _json('POST', Uri.parse(_api),
        corpo: {'name': _pasta, 'mimeType': 'application/vnd.google-apps.folder'});
    return r['id'] as String;
  }

  @override
  Future<void> criar(String nome, Uint8List conteudo) async {
    final meta = jsonEncode({'name': nome, 'parents': [await _idDaPasta()]});
    final sep = List.generate(24, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
    final corpo = [
      ...utf8.encode('--$sep\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta'
          '\r\n--$sep\r\nContent-Type: application/octet-stream\r\n\r\n'),
      ...conteudo,
      ...utf8.encode('\r\n--$sep--'),
    ];
    await _pedir('POST', Uri.parse('$_envio?uploadType=multipart'),
        corpo: corpo, tipo: 'multipart/related; boundary=$sep');
  }

  @override
  Future<void> atualizar(String id, Uint8List conteudo) => _pedir(
      'PATCH', Uri.parse('$_envio/$id?uploadType=media'), corpo: conteudo, tipo: 'application/octet-stream');
}

/// Sincroniza o perfil aberto sozinho: ao abrir, ao voltar ao app, depois de cada mudança e de tempos em tempos.
class SincroniaAutomatica extends ChangeNotifier {
  SincroniaAutomatica(this.estado, {Future<Nuvem> Function()? nuvem}) : _nuvem = nuvem ?? abrirDrive;
  final Estado estado;
  final Future<Nuvem> Function() _nuvem;

  String erro = '';
  DateTime? quando;
  bool ocupada = false;
  Timer? _relogio;
  DateTime _tentou = DateTime(2000);
  bool _parada = false;

  Future<bool> ligada() async =>
      (await estado.banco.config('sinc_google')) == '1' && (await estado.banco.config('sinc_senha') ?? '') != '';

  /// Começa a vigiar as mudanças (só se a pessoa já entrou com o Google).
  Future<void> iniciar() async {
    _parada = false;
    if (!await ligada() || _parada) return;
    _relogio ??= Timer.periodic(const Duration(seconds: 8), (_) => _olhar());
    await agora();
  }

  void parar() {
    _parada = true;
    _relogio?.cancel();
    _relogio = null;
  }

  Future<void> _olhar() async {
    if (ocupada) return;
    try {
      final passou = DateTime.now().difference(_tentou) >= const Duration(minutes: 5);
      // depois de um erro, espera o intervalo inteiro para não insistir sem parar
      if (passou || (erro.isEmpty && await pendente(estado.banco.db))) await agora();
    } catch (_) {
      // o banco pode ter sido fechado (troca de perfil): tenta na próxima
    }
  }

  File get _copiaDeAntes => File('${estado.banco.db.path}.antes-sinc');

  /// De quando é a cópia de antes da última sincronização que trouxe mudanças (null se não há).
  Future<DateTime?> quandoDesfazer() async =>
      await _copiaDeAntes.exists() ? await _copiaDeAntes.lastModified() : null;

  /// Volta a como estava antes e desliga a sincronização (senão as mudanças voltariam em seguida).
  Future<void> desfazer() async {
    if (ocupada) throw const FalhaSinc('Espere a sincronização terminar.');
    final b = estado.banco;
    final senha = (await b.config('sinc_senha')) ?? '';
    parar();
    final dados = await decifrar(await _copiaDeAntes.readAsBytes(), senha);
    await restaurar(b.db, dados);
    await b.definirConfig('sinc_google', '');
    await _copiaDeAntes.delete();
    await b.carregarIcones();
    estado.mudou();
    notifyListeners();
  }

  /// Uma rodada. Erros ficam em [erro]: sem internet não pode travar o app.
  Future<void> agora() async {
    if (ocupada || !await ligada()) return;
    ocupada = true;
    _tentou = DateTime.now();
    notifyListeners();
    try {
      final recebido = await _rodada();
      erro = '';
      quando = DateTime.now();
      if (recebido) {
        await estado.banco.carregarIcones();
        estado.mudou();
      }
    } on FalhaSinc catch (x) {
      erro = x.texto;
    } on SenhaErrada {
      erro = 'Senha errada: use a mesma senha do computador.';
    } on FormatException catch (x) {
      erro = x.message;
    } catch (x) {
      erro = 'Não deu para sincronizar: $x';
    } finally {
      ocupada = false;
      notifyListeners();
    }
  }

  /// Baixa, junta e envia. Se o arquivo mudar no meio (o outro aparelho gravou), junta de novo.
  Future<bool> _rodada() async {
    final b = estado.banco;
    final senha = (await b.config('sinc_senha'))!;
    final nome = (await b.config('sinc_arquivo'))!;
    final drive = await _nuvem();
    var recebeu = false;
    Map<String, dynamic>? antes; // como estava, para poder desfazer
    for (var i = 0; i < 3; i++) {
      final meta = (await drive.listar(nome)).firstOrNull;
      final antigo = meta == null ? null : await drive.baixar(meta.id);
      if (antigo != null) antes ??= await exportar(b.db);
      final (novo, r) = await sincronizar(b.db, antigo, senha);
      final c = r.recebido;
      // rodada que não trouxe nada não apaga a cópia anterior
      if (antes != null && !recebeu && c.texto != 'nada') {
        await _copiaDeAntes.writeAsBytes(await cifrar(antes, senha), flush: true);
      }
      recebeu = recebeu || r.recebido.novos + r.recebido.mudados + r.recebido.apagados > 0;
      final depois = (await drive.listar(nome)).firstOrNull;
      if (depois?.versao != meta?.versao) continue;
      try {
        meta == null ? await drive.criar(nome, novo) : await drive.atualizar(meta.id, novo);
      } catch (_) {
        // não foi: continua pendente para a próxima vez
        await b.db.execute("INSERT OR REPLACE INTO alteracoes VALUES ('!envio', 0, datetime('now'))");
        rethrow;
      }
      return recebeu;
    }
    throw const FalhaSinc('O outro aparelho está sincronizando agora. Tento de novo daqui a pouco.');
  }
}
