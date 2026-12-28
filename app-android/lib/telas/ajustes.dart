import 'package:material_ui/material_ui.dart';

import '../cores.dart';
import '../plataforma.dart';

import '../bloqueio.dart';
import '../perfis.dart';

const versaoApp = '0.3.57';

class TelaAjustes extends StatefulWidget {
  const TelaAjustes({super.key});
  @override
  State<TelaAjustes> createState() => _TelaAjustesState();
}

class _TelaAjustesState extends State<TelaAjustes> {
  bool? _digital;
  bool _temDigital = false;

  @override
  void initState() {
    super.initState();
    () async {
      final t = await Seguranca.aparelhoTemDigital();
      final d = await Seguranca.digitalLigada(perfilAtual.value.arquivo);
      if (!mounted) return;
      setState(() {
        _temDigital = t;
        _digital = d;
      });
    }();
  }

  Future<void> _trocarPin() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (c) => TelaPin(
        titulo: 'Novo PIN de ${perfilAtual.value.nome}',
        texto: 'Digite o novo PIN (4 a 6 números)',
        confirmar: true,
        aoTerminar: (pin) async {
          await Seguranca.definirPin(pin, perfilAtual.value.arquivo);
          if (c.mounted) Navigator.pop(c, true);
          return null;
        },
      ),
    ));
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PIN trocado.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListView(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: Text('Aparência', style: t.titleMedium)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: temaApp,
          builder: (_, modo, _) => SegmentedButton<ThemeMode>(
            direction: noComputador ? Axis.horizontal : Axis.vertical, // no celular não cabem lado a lado
            segments: [
              ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(noComputador ? 'Igual ao computador' : 'Igual ao celular'),
                  icon: Icon(noComputador ? Icons.computer : Icons.phone_android)),
              const ButtonSegment(value: ThemeMode.light, label: Text('Claro'), icon: Icon(Icons.light_mode_outlined)),
              const ButtonSegment(value: ThemeMode.dark, label: Text('Escuro'), icon: Icon(Icons.dark_mode_outlined)),
            ],
            selected: {modo},
            showSelectedIcon: false,
            onSelectionChanged: (s) => definirTema(s.first),
          ),
        ),
      ),
      const Divider(height: 32),
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: Text('Segurança', style: t.titleMedium)),
      ListTile(leading: const Icon(Icons.pin_outlined), title: const Text('Trocar o PIN'), onTap: _trocarPin),
      SwitchListTile(
        secondary: const Icon(Icons.fingerprint),
        title: const Text('Abrir com a digital'),
        subtitle: Text(_temDigital ? 'O PIN continua valendo' : 'Este celular não tem digital cadastrada'),
        value: _digital ?? false,
        onChanged: _temDigital
            ? (v) async {
                if (v && !await Seguranca.pedirDigital()) return;
                await Seguranca.ligarDigital(v, perfilAtual.value.arquivo);
                setState(() => _digital = v);
              }
            : null,
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.info_outline),
        title: Text('Minhas Finanças para ${noComputador ? 'Windows' : 'Android'}'),
        subtitle: Text('Versão $versaoApp. Seus dados ficam só neste $aparelho, criptografados. '
            'Para guardar uma cópia no seu Google Drive, use Ajustes › Cópia de segurança.'),
      ),
    ]);
  }
}
