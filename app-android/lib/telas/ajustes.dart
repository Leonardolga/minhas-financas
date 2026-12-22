import 'package:material_ui/material_ui.dart';

import '../bloqueio.dart';

const versaoApp = '0.1.0';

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
      Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('Onde salvar meus dados', style: t.titleMedium)),
      RadioGroup<String>(
        groupValue: 'local',
        onChanged: (_) {},
        child: const Column(children: [
          RadioListTile<String>(
            value: 'local',
            title: Text('Só neste celular'),
            subtitle: Text('Criptografado. Ninguém mais tem acesso, nem eu.'),
          ),
          RadioListTile<String>(
            value: 'drive',
            enabled: false,
            title: Text('Neste celular + cópia no meu Google Drive (em breve)'),
            subtitle: Text('Uma cópia criptografada numa pasta escondida do seu próprio Drive, '
                'para não perder nada se trocar de celular.'),
          ),
        ]),
      ),
      const Divider(),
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
        subtitle: Text('Versão $versaoApp · primeira etapa: lançamentos, resumo e categorias. '
            'Importar extratos, orçamento, metas e calculadora chegam nas próximas versões.'),
      ),
    ]);
  }
}
