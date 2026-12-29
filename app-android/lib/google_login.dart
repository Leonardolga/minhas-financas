// Entrar com o Google no computador: o navegador abre, a pessoa autoriza uma vez e o Google devolve o
// acesso para um endereço deste próprio computador. Mesmo caminho do google_drive.py do programa.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

// identificam o app (não a conta de ninguém); vêm do google_drive.py na hora de compilar
const clienteGoogle = String.fromEnvironment('GOOGLE_CLIENTE');
const segredoGoogle = String.fromEnvironment('GOOGLE_SEGREDO');
const escopoDrive = 'https://www.googleapis.com/auth/drive.file';

class FalhaLogin implements Exception {
  const FalhaLogin(this.texto, {this.venceu = false});
  final String texto;
  final bool venceu;
  @override
  String toString() => texto;
}

typedef Trocar = Future<Map<String, dynamic>> Function(Map<String, String> campos);

/// Pede um token ao Google.
Future<Map<String, dynamic>> pedirToken(Map<String, String> campos) async {
  if (clienteGoogle.isEmpty) throw const FalhaLogin('Esta cópia do app foi montada sem o acesso ao Google.');
  final cliente = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    final pedido = await cliente.postUrl(Uri.parse('https://oauth2.googleapis.com/token'));
    pedido.headers.contentType = ContentType('application', 'x-www-form-urlencoded');
    pedido.write(Uri(queryParameters: {...campos, 'client_id': clienteGoogle, 'client_secret': segredoGoogle}).query);
    final resposta = await pedido.close().timeout(const Duration(seconds: 60));
    final corpo = await utf8.decodeStream(resposta).timeout(const Duration(seconds: 60));
    if (resposta.statusCode == 401 || corpo.contains('invalid_grant')) {
      throw const FalhaLogin('O acesso ao Google venceu. Entre de novo.', venceu: true);
    }
    if (resposta.statusCode >= 300) {
      throw FalhaLogin('O Google respondeu ${resposta.statusCode}. Tente de novo daqui a pouco.');
    }
    return jsonDecode(corpo) as Map<String, dynamic>;
  } on IOException {
    throw const FalhaLogin('Sem internet: não consegui falar com o Google.');
  } on TimeoutException {
    throw const FalhaLogin('O Google demorou demais. Tente de novo daqui a pouco.');
  } finally {
    cliente.close();
  }
}

Future<void> abrirNoNavegador(Uri url) async {
  if (Platform.isWindows) {
    await Process.start('rundll32', ['url.dll,FileProtocolHandler', '$url']);
  } else {
    await Process.start(Platform.isMacOS ? 'open' : 'xdg-open', ['$url']);
  }
}

String _aleatorio(int bytes) {
  final r = Random.secure();
  return base64Url.encode(List.generate(bytes, (_) => r.nextInt(256))).replaceAll('=', '');
}

/// Abre o Google no navegador e espera a volta. Devolve o "refresh token", que vale para as próximas vezes.
Future<String> entrarComGoogle({
  Future<void> Function(Uri) abrir = abrirNoNavegador,
  Trocar trocar = pedirToken,
  Future<void>? cancelar,
  Duration espera = const Duration(minutes: 3),
}) async {
  final verificador = _aleatorio(64), estado = _aleatorio(16);
  final desafio = base64Url.encode(sha256.convert(utf8.encode(verificador)).bytes).replaceAll('=', '');
  final servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final volta = Completer<Map<String, String>?>();
  servidor.listen((pedido) async {
    final q = pedido.uri.queryParameters;
    if (q['state'] != estado) {
      pedido.response.statusCode = 404; // o navegador também pede o ícone da página
      await pedido.response.close();
      return;
    }
    pedido.response.headers.contentType = ContentType.html;
    pedido.response.write(_paginaDeVolta(q.containsKey('code')));
    await pedido.response.close();
    if (!volta.isCompleted) volta.complete(q);
  });
  unawaited(cancelar?.then((_) {
    if (!volta.isCompleted) volta.complete(null);
  }));
  final redireciona = 'http://127.0.0.1:${servidor.port}';
  Map<String, String>? resposta;
  try {
    await abrir(Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': clienteGoogle,
      'redirect_uri': redireciona,
      'response_type': 'code',
      'scope': escopoDrive,
      'access_type': 'offline',
      'prompt': 'consent',
      'state': estado,
      'code_challenge': desafio,
      'code_challenge_method': 'S256',
    }));
    resposta = await volta.future.timeout(espera, onTimeout: () => null);
  } finally {
    await servidor.close();
  }
  final codigo = resposta?['code'];
  if (codigo == null) throw const FalhaLogin('O login não foi concluído. Tente de novo.');
  final r = await trocar({
    'code': codigo,
    'code_verifier': verificador,
    'grant_type': 'authorization_code',
    'redirect_uri': redireciona,
  });
  final refresh = r['refresh_token'] as String?;
  if (refresh == null || !'${r['scope']}'.contains(escopoDrive)) {
    throw const FalhaLogin('Faltou permitir o acesso ao Drive. Entre de novo e marque a permissão.');
  }
  return refresh;
}

String _paginaDeVolta(bool deuCerto) {
  final titulo = deuCerto ? 'Conta Google conectada' : 'O login não foi concluído';
  final texto = deuCerto
      ? 'Pode fechar esta aba e voltar para o Minhas Finanças. A sincronização continua lá.'
      : 'Feche esta aba, volte para o Minhas Finanças e clique em "Entrar com o Google" de novo.';
  final cor = deuCerto ? '#1a9d5c' : '#d64545';
  final sinal = deuCerto ? '&#10003;' : '!';
  return '''<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Minhas Finanças</title><style>
:root{color-scheme:light dark;--fundo:#f4f6fa;--cartao:#fff;--texto:#1c2533;--fraco:#5b6576}
@media (prefers-color-scheme:dark){:root{--fundo:#0e1117;--cartao:#1a1f2b;--texto:#f0f2f6;--fraco:#a9b1c0}}
body{margin:0;min-height:100vh;display:grid;place-items:center;background:var(--fundo);color:var(--texto);
font-family:"Segoe UI",system-ui,sans-serif}
main{background:var(--cartao);border-radius:16px;padding:40px 32px;max-width:420px;text-align:center;
border-top:6px solid #257de0}
div{width:72px;height:72px;margin:0 auto 20px;border-radius:50%;background:$cor;color:#fff;font-size:40px;
line-height:72px}
h1{font-size:22px;margin:0 0 12px}p{margin:0;color:var(--fraco);line-height:1.5}</style></head>
<body><main><div>$sinal</div><h1>$titulo</h1><p>$texto</p></main></body></html>''';
}
