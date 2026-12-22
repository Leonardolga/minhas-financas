// Proteção do app: PIN (obrigatório) + digital/rosto (opcional). Pede de novo ao voltar depois de 1 minuto fora.
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'perfis.dart';
import 'telas/boas_vindas.dart';

class Seguranca {
  static const _cofre = FlutterSecureStorage();
  static final _auth = LocalAuthentication();

  static String _hash(String pin, String sal) => sha256.convert(utf8.encode('$sal:$pin')).toString();

  static Future<bool> temPin() async => (await _cofre.read(key: 'pin_hash')) != null;

  static Future<void> definirPin(String pin) async {
    final r = Random.secure();
    final sal = base64Url.encode(List<int>.generate(16, (_) => r.nextInt(256)));
    await _cofre.write(key: 'pin_sal', value: sal);
    await _cofre.write(key: 'pin_hash', value: _hash(pin, sal));
  }

  static Future<bool> confere(String pin) async {
    final sal = await _cofre.read(key: 'pin_sal');
    final h = await _cofre.read(key: 'pin_hash');
    return sal != null && h != null && _hash(pin, sal) == h;
  }

  static Future<bool> digitalLigada() async {
    try {
      return (await _cofre.read(key: 'digital')) == '1';
    } catch (_) {
      return false;
    }
  }
  static Future<void> ligarDigital(bool v) => _cofre.write(key: 'digital', value: v ? '1' : '0');

  static Future<bool> aparelhoTemDigital() async {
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

/// Mostra [filho] só depois de desbloquear. Na primeira vez, pede para criar o PIN.
class PortaoBloqueio extends StatefulWidget {
  const PortaoBloqueio({super.key, required this.filho});
  final Widget filho;
  @override
  State<PortaoBloqueio> createState() => _PortaoBloqueioState();
}

class _PortaoBloqueioState extends State<PortaoBloqueio> with WidgetsBindingObserver {
  bool? _temPin;
  bool _liberado = false;
  DateTime? _saiuEm;
  bool _boasVindasFeitas = false; // primeira vez: nome do perfil e onde guardar, antes do PIN
  bool _perfilEscolhido = false; // com 2+ perfis, pergunta quem está usando ao abrir

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Seguranca.temPin().then((v) {
      setState(() => _temPin = v);
      if (v) _tentarDigital();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Só conta o tempo em que o app ficou de fato em segundo plano. Tirar print ou puxar a barra de
    // notificações deixa o app "inativo" por um instante e não deve pedir o PIN de novo.
    if (s == AppLifecycleState.paused) _saiuEm ??= DateTime.now();
    if (s != AppLifecycleState.resumed) return;
    final saiu = _saiuEm;
    _saiuEm = null;
    if (saiu != null && DateTime.now().difference(saiu) > const Duration(minutes: 1) && _liberado) {
      setState(() => _liberado = false);
      _tentarDigital();
    }
  }

  Future<void> _tentarDigital() async {
    if (await Seguranca.digitalLigada() && await Seguranca.pedirDigital() && mounted) {
      setState(() => _liberado = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_temPin == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_liberado) {
      if (perfis.length > 1 && !_perfilEscolhido) {
        return TelaEscolherPerfil(aoEscolher: () => setState(() => _perfilEscolhido = true));
      }
      return widget.filho;
    }
    if (_temPin == false && !_boasVindasFeitas) {
      return TelaBoasVindas(aoTerminar: (escolha) async {
        await guardarEscolhaInicial(escolha);
        setState(() => _boasVindasFeitas = true);
      });
    }
    if (_temPin == false) {
      return TelaPin(
        titulo: 'Crie um PIN',
        texto: 'O PIN (4 a 6 números) protege o app. Os dados ficam criptografados no celular.',
        confirmar: true,
        aoTerminar: (pin) async {
          await Seguranca.definirPin(pin);
          if (await Seguranca.aparelhoTemDigital() && context.mounted) {
            final usar = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(scrollable: true, 
                      title: const Text('Usar a digital?'),
                      content: const Text('Dá para abrir o app com a digital (ou o rosto). O PIN continua valendo.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Agora não')),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Usar')),
                      ],
                    ));
            await Seguranca.ligarDigital(usar == true);
          }
          setState(() {
            _temPin = true;
            _liberado = true;
            _perfilEscolhido = true;
          });
          return null;
        },
      );
    }
    return TelaPin(
      titulo: 'Minhas Finanças',
      texto: 'Digite seu PIN',
      mostrarDigital: true,
      aoDigital: _tentarDigital,
      aoTerminar: (pin) async {
        if (await Seguranca.confere(pin)) {
          setState(() => _liberado = true);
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
      this.confirmar = false, this.mostrarDigital = false, this.aoDigital});
  final String titulo, texto;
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
  int _erros = 0;
  DateTime? _bloqueadoAte;

  Future<void> _ok() async {
    if (_pin.length < 4) return;
    if (_bloqueadoAte != null && DateTime.now().isBefore(_bloqueadoAte!)) {
      setState(() => _erro = 'Espere alguns segundos');
      return;
    }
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
      _erros++;
      if (_erros >= 5) _bloqueadoAte = DateTime.now().add(Duration(seconds: 30 * (_erros - 4)));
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
    return Scaffold(
      body: SafeArea(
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
            ]),
          ),
        ),
      ),
    );
  }
}
