// Primeira vez que o app abre: nome do perfil e onde guardar os dados, antes de criar o PIN.
// Nas outras vezes, com mais de um perfil, pergunta quem está usando logo depois do PIN.
import '../plataforma.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'comum.dart';

import '../banco.dart';
import '../perfis.dart';

const _cofre = FlutterSecureStorage();

/// O que a pessoa escolheu nas boas-vindas e ainda vai para o banco do perfil quando ele abrir.
class EscolhaInicial {
  final String nome;
  final String modo; // 'local' ou 'drive'
  final bool restaurar; // já usa no computador ou noutro celular
  const EscolhaInicial(this.nome, this.modo, this.restaurar);
}

/// Grava as escolhas das boas-vindas para aplicar quando o banco abrir (depois do PIN).
Future<void> guardarEscolhaInicial(EscolhaInicial e) async {
  if (e.nome.trim().isNotEmpty) await renomearPerfil(perfis.first, e.nome);
  await _cofre.write(key: 'inicio_modo', value: e.modo);
  if (e.restaurar) await _cofre.write(key: 'inicio_restaurar', value: '1');
}

/// Aplica no banco o "onde guardar" escolhido nas boas-vindas. Devolve true se a pessoa disse que
/// quer trazer os dados de uma cópia (aí o app abre a tela de restaurar).
Future<bool> aplicarEscolhaInicial(Banco b) async {
  try {
    final modo = await _cofre.read(key: 'inicio_modo');
    if (modo != null) {
      await b.definirConfig('copia_modo', modo);
      await _cofre.delete(key: 'inicio_modo');
    }
    final restaurar = await _cofre.read(key: 'inicio_restaurar') == '1';
    if (restaurar) await _cofre.delete(key: 'inicio_restaurar');
    return restaurar;
  } catch (_) {
    return false; // sem cofre (testes)
  }
}

class TelaBoasVindas extends StatefulWidget {
  const TelaBoasVindas({super.key, required this.aoTerminar});
  final ValueChanged<EscolhaInicial> aoTerminar;
  @override
  State<TelaBoasVindas> createState() => _TelaBoasVindasState();
}

class _TelaBoasVindasState extends State<TelaBoasVindas> {
  int _passo = 0;
  final _nome = TextEditingController();
  String _modo = 'local';
  bool _restaurar = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final passos = [
      // 1. quem é
      [
        const Center(child: Text('👋', style: TextStyle(fontSize: 56))),
        const SizedBox(height: 12),
        Text('Bem-vindo ao Minhas Finanças', style: t.headlineSmall, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        const Text('Aqui você anota o que entra e o que sai e vê para onde vai o dinheiro.',
            textAlign: TextAlign.center),
        const SizedBox(height: 24),
        Text('De quem são estes dados?', style: t.titleMedium),
        const SizedBox(height: 8),
        TextField(
          controller: _nome,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
              labelText: 'Nome do perfil', hintText: 'Ex.: Leo, Casa, Mãe', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 6),
        Text('Cada perfil tem os próprios lançamentos. Dá para criar outros depois em Ajustes › Perfis.',
            style: t.bodySmall),
      ],
      // 2. onde guardar
      [
        Text('Onde guardar os seus dados?', style: t.headlineSmall),
        const SizedBox(height: 12),
        RadioGroup<String>(
          groupValue: _modo,
          onChanged: (v) => setState(() => _modo = v!),
          child: Column(children: [
            RadioListTile<String>(
              value: 'local',
              contentPadding: EdgeInsets.zero,
              title: Text('Só neste $aparelho'),
              subtitle: Text('Criptografado. Nada sai do $aparelho. Se perder ou trocar de $aparelho, os dados vão junto.'),
            ),
            if (!noComputador) const RadioListTile<String>(
              value: 'drive',
              contentPadding: EdgeInsets.zero,
              title: Text('Celular + cópia no meu Google Drive'),
              subtitle: Text('Uma vez por semana o app lembra de guardar uma cópia, trancada com uma senha sua, '
                  'na pasta do Drive que você escolher.'),
            ),
          ]),
        ),
        const Divider(height: 32),
        CheckboxListTile(
          value: _restaurar,
          contentPadding: EdgeInsets.zero,
          onChanged: (v) => setState(() => _restaurar = v ?? false),
          title: Text(noComputador
              ? 'Já uso o app e quero trazer meus dados'
              : 'Já uso o app no computador ou em outro celular'),
          subtitle: const Text('Depois do PIN, o app abre a tela para trazer os dados de uma cópia (.mfbk).'),
        ),
        Text('Dá para mudar isso depois em Ajustes › Cópia de segurança.', style: t.bodySmall),
      ],
    ];
    final ultimo = _passo == passos.length - 1;
    return Scaffold(
      body: Legivel(child: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(24, 32, 24, 16), children: passos[_passo]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Row(children: [
              if (_passo > 0)
                TextButton(onPressed: () => setState(() => _passo--), child: const Text('Voltar')),
              const Spacer(),
              Text('${_passo + 1} de ${passos.length + 1}', style: t.bodySmall),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: () {
                  if (!ultimo) return setState(() => _passo++);
                  widget.aoTerminar(EscolhaInicial(_nome.text, _modo, _restaurar));
                },
                child: Text(ultimo ? 'Criar o PIN' : 'Continuar'),
              ),
            ]),
          ),
        ]),
      )),
    );
  }
}

/// "Quem está usando?" ao abrir o app quando há mais de um perfil.
class TelaEscolherPerfil extends StatelessWidget {
  const TelaEscolherPerfil({super.key, required this.aoEscolher});
  final VoidCallback aoEscolher;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: Legivel(child: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 40, 16, 16), children: [
          Text('Quem está usando?', style: t.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          for (final p in perfis)
            Card(
              child: ListTile(
                leading: CircleAvatar(child: Text(p.nome.characters.first.toUpperCase())),
                title: Text(p.nome),
                subtitle: p.arquivo == perfilAtual.value.arquivo ? const Text('Usado da última vez') : null,
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await trocarPerfil(p);
                  aoEscolher();
                },
              ),
            ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () async {
              final c = TextEditingController();
              final nome = await showDialog<String>(
                context: context,
                builder: (d) => AlertDialog(
                  scrollable: true,
                  title: const Text('Novo perfil'),
                  content: TextField(
                      controller: c,
                      autofocus: true,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Nome')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
                    FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Criar')),
                  ],
                ),
              );
              if (nome == null || nome.trim().isEmpty) return;
              try {
                await trocarPerfil(await criarPerfil(nome));
                aoEscolher();
              } on ArgumentError catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${e.message}')));
                }
              }
            },
            icon: const Icon(Icons.person_add_alt),
            label: const Text('Novo perfil'),
          ),
        ]),
      )),
    );
  }
}
