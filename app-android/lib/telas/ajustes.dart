import 'package:material_ui/material_ui.dart';

import '../bloqueio.dart';

const versaoApp = '0.2.0';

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
      final d = await Seguranca.digitalLigada();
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
        titulo: 'Novo PIN',
        texto: 'Digite o novo PIN (4 a 6 números)',
        confirmar: true,
        aoTerminar: (pin) async {
          await Seguranca.definirPin(pin);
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
                await Seguranca.ligarDigital(v);
                setState(() => _digital = v);
              }
            : null,
      ),
      const Divider(),
      const ListTile(
        leading: Icon(Icons.info_outline),
        title: Text('Minhas Finanças para Android'),
        subtitle: Text('Versão $versaoApp. Seus dados ficam só neste celular, criptografados. '
            'Para guardar uma cópia no seu Google Drive, use Mais › Cópia de segurança.'),
      ),
    ]);
  }
}
