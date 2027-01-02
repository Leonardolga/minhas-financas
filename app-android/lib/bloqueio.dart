// Proteção do app: PIN (obrigatório) + digital/rosto (opcional). Pede de novo ao voltar depois de 1 minuto fora.
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart' show Pbkdf2, Hmac, SecretKey;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'telas/comum.dart';

import 'perfis.dart';
import 'plataforma.dart';
import 'telas/boas_vindas.dart';

/// PIN e digital de cada perfil (chaves com o arquivo do perfil no nome). Até a 0.3.7 havia um PIN só para
/// o app: na primeira abertura ele vira o PIN de cada perfil que já existia.
class Seguranca {
  static const _cofre = FlutterSecureStorage();
  static final _auth = LocalAuthentication();

  static String _hash(String pin, String sal) => sha256.convert(utf8.encode('$sal:$pin')).toString();
  static String _k(String base, String arquivo) => '${base}_$arquivo';

  /// Guarda lenta, para que descobrir um PIN curto custe tempo. [_hash] é a forma antiga, trocada ao entrar.
  static Future<String> _lento(String pin, String sal) async {
    final chave = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 50000, bits: 256)
        .deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: utf8.encode(sal));
    return 'p1:${base64Url.encode(await chave.extractBytes())}';
  }

  /// Segundos que faltam para poder tentar o PIN de novo.
  static Future<int> espera(String arquivo, {DateTime? agora}) async {
    final ate = int.tryParse(await _cofre.read(key: _k('pin_ate', arquivo)) ?? '') ?? 0;
    final falta = ate - (agora ?? DateTime.now()).millisecondsSinceEpoch;
    return falta <= 0 ? 0 : (falta / 1000).ceil();
  }

  /// Fica guardado no aparelho: fechar o app não zera a contagem.
  static Future<void> anotarTentativa(String arquivo, bool acertou, {DateTime? agora}) async {
    if (acertou) {
      await _cofre.delete(key: _k('pin_erros', arquivo));
      await _cofre.delete(key: _k('pin_ate', arquivo));
      return;
    }
    final erros = (int.tryParse(await _cofre.read(key: _k('pin_erros', arquivo)) ?? '') ?? 0) + 1;
    await _cofre.write(key: _k('pin_erros', arquivo), value: '$erros');
    if (erros >= 5) {
      final ate = (agora ?? DateTime.now()).add(Duration(seconds: 30 * (erros - 4)));
      await _cofre.write(key: _k('pin_ate', arquivo), value: '${ate.millisecondsSinceEpoch}');
    }
  }

  /// PIN antigo (um só para o app) → PIN de cada perfil que já existia.
  static Future<void> migrar(List<String> arquivos) async {
    final h = await _cofre.read(key: 'pin_hash');
    final sal = await _cofre.read(key: 'pin_sal');
    if (h == null || sal == null) return;
    final dig = await _cofre.read(key: 'digital');
    for (final a in arquivos) {
      if (await _cofre.read(key: _k('pin_hash', a)) != null) continue;
      await _cofre.write(key: _k('pin_sal', a), value: sal);
      await _cofre.write(key: _k('pin_hash', a), value: h);
      if (dig != null) await _cofre.write(key: _k('digital', a), value: dig);
    }
    await _cofre.delete(key: 'pin_hash');
    await _cofre.delete(key: 'pin_sal');
    await _cofre.delete(key: 'digital');
  }

  static Future<bool> temPin(String arquivo) async => (await _cofre.read(key: _k('pin_hash', arquivo))) != null;

  static Future<void> definirPin(String pin, String arquivo) async {
    final r = Random.secure();
    final sal = base64Url.encode(List<int>.generate(16, (_) => r.nextInt(256)));
    await _cofre.write(key: _k('pin_sal', arquivo), value: sal);
    await _cofre.write(key: _k('pin_hash', arquivo), value: await _lento(pin, sal));
  }

  static Future<bool> confere(String pin, String arquivo) async {
    final sal = await _cofre.read(key: _k('pin_sal', arquivo));
    final h = await _cofre.read(key: _k('pin_hash', arquivo));
    if (sal == null || h == null) return false;
    if (h.startsWith('p1:')) return await _lento(pin, sal) == h;
    if (_hash(pin, sal) != h) return false;
    await _cofre.write(key: _k('pin_hash', arquivo), value: await _lento(pin, sal));
    return true;
  }

  /// Apaga o PIN e a digital de um perfil que foi excluído.
  static Future<void> apagar(String arquivo) async {
    for (final b in ['pin_sal', 'pin_hash', 'digital', 'pin_erros', 'pin_ate']) {
      await _cofre.delete(key: _k(b, arquivo));
    }
  }

  static Future<bool> digitalLigada(String arquivo) async {
    try {
      return (await _cofre.read(key: _k('digital', arquivo))) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> ligarDigital(bool v, String arquivo) => _cofre.write(key: _k('digital', arquivo), value: v ? '1' : '0');

  static Future<bool> aparelhoTemDigital() async {
    if (noComputador) return false; // na versão para Windows, só o PIN
    try {
      return await _auth.canCheckBiometrics && (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> pedirDigital() async {
    try {
      return await _auth.authenticate(localizedReason: 'Desbloquear o Minhas Finanças', biometricOnly: true);
    } catch (_) {
      return false;
    }
  }
}

/// Mostra [filho] só depois de desbloquear. Ordem ao abrir: (1ª vez: boas-vindas) → "Quem está usando?"
/// → PIN daquele perfil (ou criar o PIN, se o perfil é novo). Pede o PIN de novo depois de 1 minuto fora.
class PortaoBloqueio extends StatefulWidget {
  const PortaoBloqueio({super.key, required this.filho});
  final Widget filho;
  @override
  State<PortaoBloqueio> createState() => _PortaoBloqueioState();
}

class _PortaoBloqueioState extends State<PortaoBloqueio> with WidgetsBindingObserver {
  bool _carregado = false;
  bool _primeiraVez = false; // nenhum perfil tem PIN ainda: mostra as boas-vindas
  bool _escolheu = false; // já passou pelo "Quem está usando?"
  bool? _temPinAtual; // o perfil escolhido já tem PIN?
  String? _liberadoPara; // arquivo do perfil desbloqueado
  DateTime? _saiuEm;

  String get _atual => perfilAtual.value.arquivo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    perfilAtual.addListener(_mudouPerfil);
    () async {
      final arquivos = [for (final p in perfis) p.arquivo];
      var algum = false;
      try {
        await Seguranca.migrar(arquivos);
        for (final a in arquivos) {
          if (await Seguranca.temPin(a)) algum = true;
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _carregado = true;
        _primeiraVez = !algum;
      });
    }();
  }

  @override
  void dispose() {
    perfilAtual.removeListener(_mudouPerfil);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Trocou de perfil (na tela de escolha ou em Ajustes › Perfis): pede o PIN do perfil novo.
  void _mudouPerfil() {
    if (_liberadoPara == _atual) return;
    setState(() {
      _liberadoPara = null;
      _temPinAtual = null;
    });
    if (_escolheu) _conferirPin();
  }

  Future<void> _conferirPin() async {
    final arq = _atual;
    final tem = await Seguranca.temPin(arq);
    if (!mounted || arq != _atual) return;
    setState(() => _temPinAtual = tem);
    if (tem) _tentarDigital();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Só conta o tempo em que o app ficou de fato em segundo plano. Tirar print ou puxar a barra de
    // notificações deixa o app "inativo" por um instante e não deve pedir o PIN de novo.
    if (s == AppLifecycleState.paused) _saiuEm ??= DateTime.now();
    if (s != AppLifecycleState.resumed) return;
    final saiu = _saiuEm;
    _saiuEm = null;
    if (saiu != null && DateTime.now().difference(saiu) > const Duration(minutes: 1) && _liberadoPara != null) {
      setState(() => _liberadoPara = null);
      _tentarDigital();
    }
  }

  Future<void> _tentarDigital() async {
    final arq = _atual;
    if (await Seguranca.digitalLigada(arq) && await Seguranca.pedirDigital() && mounted && arq == _atual) {
      setState(() => _liberadoPara = arq);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_carregado) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_liberadoPara == _atual) return widget.filho;
    if (_primeiraVez) {
      return TelaBoasVindas(aoTerminar: (escolha) async {
        await guardarEscolhaInicial(escolha);
        setState(() {
          _primeiraVez = false;
          _escolheu = true; // o perfil acabou de ser criado: vai direto criar o PIN
        });
        _conferirPin();
      });
    }
    if (!_escolheu) {
      return TelaEscolherPerfil(aoEscolher: () {
        setState(() {
          _escolheu = true;
          _temPinAtual = null;
        });
        _conferirPin();
      });
    }
    if (_temPinAtual == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final perfil = perfilAtual.value;
    void voltar() => setState(() => _escolheu = false);
    if (_temPinAtual == false) {
      return TelaPin(
        key: ValueKey('criar-${perfil.arquivo}'),
        titulo: 'Crie o PIN de ${perfil.nome}',
        texto: 'Cada perfil tem o seu PIN (4 a 6 números). Os dados ficam criptografados no $aparelho.',
        confirmar: true,
        aoTrocarPerfil: perfis.length > 1 ? voltar : null,
        aoTerminar: (pin) async {
          final arq = perfil.arquivo;
          await Seguranca.definirPin(pin, arq);
          if (await Seguranca.aparelhoTemDigital() && context.mounted) {
            final usar = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(scrollable: true,
                      title: const Text('Usar a digital?'),
                      content: Text('Dá para abrir o perfil ${perfil.nome} com a digital (ou o rosto). '
                          'O PIN continua valendo.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Agora não')),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Usar')),
                      ],
                    ));
            await Seguranca.ligarDigital(usar == true, arq);
          }
          setState(() {
            _temPinAtual = true;
            _liberadoPara = arq;
          });
          return null;
        },
      );
    }
    return TelaPin(
      key: ValueKey('entrar-${perfil.arquivo}'),
      titulo: perfil.nome,
      texto: 'Digite o PIN deste perfil',
      mostrarDigital: true,
      aoDigital: _tentarDigital,
      aoTrocarPerfil: voltar,
      aoTerminar: (pin) async {
        final falta = await Seguranca.espera(perfil.arquivo);
        if (falta > 0) return 'Muitos PINs errados. Espere $falta segundos.';
        final certo = await Seguranca.confere(pin, perfil.arquivo);
        await Seguranca.anotarTentativa(perfil.arquivo, certo);
        if (certo) {
          setState(() => _liberadoPara = perfil.arquivo);
          return null;
        }
        return 'PIN errado';
      },
    );
  }
}

/// Teclado numérico de PIN. aoTerminar devolve uma mensagem de erro (ou null se deu certo).
class TelaPin extends StatefulWidget {
  const TelaPin({super.key, required this.titulo, required this.texto, required this.aoTerminar,
      this.confirmar = false, this.mostrarDigital = false, this.aoDigital, this.aoTrocarPerfil});
  final String titulo, texto;
  final VoidCallback? aoTrocarPerfil; // "Trocar de perfil" embaixo do teclado
  final Future<String?> Function(String pin) aoTerminar;
  final bool confirmar, mostrarDigital;
  final VoidCallback? aoDigital;
  @override
  State<TelaPin> createState() => _TelaPinState();
}

class _TelaPinState extends State<TelaPin> {
  String _pin = '';
  String? _primeiro;
  String? _erro;
  Future<void> _ok() async {
    if (_pin.length < 4) return;
    if (widget.confirmar && _primeiro == null) {
      setState(() {
        _primeiro = _pin;
        _pin = '';
        _erro = null;
      });
      return;
    }
    if (widget.confirmar && _primeiro != _pin) {
      setState(() {
        _primeiro = null;
        _pin = '';
        _erro = 'Os PINs não são iguais. Comece de novo.';
      });
      return;
    }
    final erro = await widget.aoTerminar(_pin);
    if (!mounted) return;
    if (erro != null) {
      HapticFeedback.heavyImpact();
    }
    setState(() {
      _erro = erro;
      _pin = '';
    });
  }

  void _tecla(String t) {
    setState(() {
      _erro = null;
      if (t == '⌫') {
        if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
      } else if (_pin.length < 6) {
        _pin += t;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final texto = widget.confirmar && _primeiro != null ? 'Digite o PIN de novo para confirmar' : widget.texto;
    Widget botao(String t, {VoidCallback? acao, Widget? icone}) => SizedBox(
          width: 76,
          height: 76,
          child: TextButton(
            style: TextButton.styleFrom(shape: const CircleBorder()),
            onPressed: acao ?? () => _tecla(t),
            child: icone ?? Text(t, style: const TextStyle(fontSize: 28)),
          ),
        );
    // no computador dá para digitar o PIN no teclado
    return CallbackShortcuts(
      bindings: {
        for (var i = 0; i <= 9; i++) ...{
          CharacterActivator('$i'): () => _tecla('$i'),
        },
        const SingleActivator(LogicalKeyboardKey.backspace): () => _tecla('⌫'),
        const SingleActivator(LogicalKeyboardKey.enter): _ok,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _ok,
      },
      child: Focus(autofocus: true, child: Scaffold(
      body: Legivel(child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('💰', style: TextStyle(fontSize: 48)),
              const SizedBox(height: 8),
              Text(widget.titulo, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(texto, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < 6; i++)
                  Container(
                    margin: const EdgeInsets.all(6),
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length ? cores.primary : cores.outlineVariant,
                    ),
                  ),
              ]),
              SizedBox(height: 24, child: Text(_erro ?? '', style: TextStyle(color: cores.error))),
              for (final linha in [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final t in linha) botao(t)]),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                widget.mostrarDigital
                    ? botao('', acao: widget.aoDigital, icone: const Icon(Icons.fingerprint, size: 30))
                    : const SizedBox(width: 76),
                botao('0'),
                botao('⌫', icone: const Icon(Icons.backspace_outlined)),
              ]),
              const SizedBox(height: 12),
              FilledButton(onPressed: _pin.length >= 4 ? _ok : null, child: const Text('Entrar')),
              if (widget.aoTrocarPerfil != null)
                TextButton.icon(
                  onPressed: widget.aoTrocarPerfil,
                  icon: const Icon(Icons.people_outline),
                  label: const Text('Trocar de perfil'),
                ),
            ]),
          ),
        ),
      )),
    )));
  }
}
