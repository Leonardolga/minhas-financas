import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import '../perfis.dart';
import 'comum.dart';

/// Perfis da casa: cada um com os próprios lançamentos, contas e orçamento.
class TelaPerfis extends StatefulWidget {
  const TelaPerfis({super.key});
  @override
  State<TelaPerfis> createState() => _TelaPerfisState();
}

class _TelaPerfisState extends State<TelaPerfis> {
  Future<String?> _pedirNome(String titulo, [String inicial = '']) {
    final t = TextEditingController(text: inicial);
    return showDialog<String>(
        context: context,
        builder: (d) => AlertDialog(scrollable: true, 
              title: Text(titulo),
              content: TextField(
                  controller: t,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(hintText: 'Ex.: Leo, Vó, Casa')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(d, t.text), child: const Text('Salvar')),
              ],
            ));
  }

  Future<void> _novo() async {
    final nome = await _pedirNome('Novo perfil');
    if (nome == null) return;
    try {
      final p = await criarPerfil(nome);
      setState(() {});
      if (!mounted) return;
      final abrir = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(scrollable: true, 
                title: Text('Perfil ${p.nome} criado'),
                content: const Text('Ele começa vazio, com as categorias e regras do app.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Depois')),
                  FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Abrir agora')),
                ],
              ));
      if (abrir == true) await _abrir(p);
    } on ArgumentError catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<void> _abrir(Perfil p) async {
    Navigator.of(context).popUntil((r) => r.isFirst);
    await trocarPerfil(p);
  }

  Future<void> _excluir(Perfil p) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(scrollable: true, 
              title: Text('Apagar o perfil ${p.nome}?'),
              content: const Text('Todos os lançamentos, contas, faturas e metas dele são apagados deste celular. '
                  'Se quiser guardar, faça antes uma cópia de segurança abrindo o perfil.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
                FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Theme.of(d).colorScheme.error),
                    onPressed: () => Navigator.pop(d, true),
                    child: const Text('Apagar')),
              ],
            ));
    if (ok != true) return;
    await tirarPerfil(p);
    await Banco.apagar(p.arquivo);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final atual = perfilAtual.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Perfis')),
      floatingActionButton:
          FloatingActionButton.extended(onPressed: _novo, icon: const Icon(Icons.person_add_alt), label: const Text('Perfil')),
      body: ListView(children: [
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Cada perfil tem os próprios lançamentos, contas, orçamento e metas, separados. '
              'O PIN e a digital valem para o app todo.'),
        ),
        for (final p in perfis)
          ListTile(
            leading: CircleAvatar(child: Text(p.nome.isEmpty ? '?' : p.nome[0].toUpperCase())),
            title: Text(p.nome),
            subtitle: p.arquivo == atual.arquivo ? const Text('Aberto agora') : null,
            selected: p.arquivo == atual.arquivo,
            onTap: p.arquivo == atual.arquivo ? null : () => _abrir(p),
            trailing: PopupMenuButton<String>(
              onSelected: (o) async {
                if (o == 'renomear') {
                  final nome = await _pedirNome('Renomear perfil', p.nome);
                  if (nome == null) return;
                  try {
                    await renomearPerfil(p, nome);
                    setState(() {});
                  } on ArgumentError catch (e) {
                    if (context.mounted) avisar(context, e);
                  }
                } else if (o == 'apagar') {
                  await _excluir(p);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'renomear', child: Text('Renomear')),
                if (p.arquivo != atual.arquivo && perfis.length > 1)
                  const PopupMenuItem(value: 'apagar', child: Text('Apagar')),
              ],
            ),
          ),
      ]),
    );
  }
}

/// Gera o arquivo com as regras loja → categoria que a pessoa ensinou, para mandar a quem cuida
/// do app (vira regra para todo mundo na versão seguinte). Sem valores, datas nem nomes de pessoas.
class TelaCompartilharRegras extends StatefulWidget {
  const TelaCompartilharRegras({super.key});
  @override
  State<TelaCompartilharRegras> createState() => _TelaCompartilharRegrasState();
}

class _TelaCompartilharRegrasState extends State<TelaCompartilharRegras> {
  List<Map<String, String>>? _regras;
  final _fora = <int>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_regras == null) {
      EstadoScope.of(context).banco.regrasParaCompartilhar().then((r) => setState(() => _regras = r));
    }
  }

  Future<void> _salvar() async {
    final escolhidas = [for (var i = 0; i < _regras!.length; i++) if (!_fora.contains(i)) _regras![i]];
    final hoje = DateTime.now().toIso8601String().substring(0, 10);
    final conteudo = const JsonEncoder.withIndent(' ').convert({
      'app': 'Minhas Finanças',
      'arquivo': 'regras-compartilhadas',
      'versao': 'android',
      'gerado_em': hoje,
      'regras': escolhidas,
    });
    final uri = await FilePicker.saveFile(
        fileName: 'regras-compartilhadas-$hoje.json',
        bytes: utf8.encode(conteudo),
        mimeType: 'application/json',
        dialogTitle: 'Onde salvar o arquivo de regras');
    if (uri != null && mounted) avisar(context, 'Arquivo salvo com ${qtd(escolhidas.length, 'regra')}.');
  }

  @override
  Widget build(BuildContext context) {
    final r = _regras;
    return Scaffold(
      appBar: AppBar(title: const Text('Compartilhar minhas regras')),
      floatingActionButton: r == null || r.length == _fora.length
          ? null
          : FloatingActionButton.extended(
              onPressed: _salvar,
              icon: const Icon(Icons.save_alt),
              label: Text('Salvar ${qtd(r.length - _fora.length, 'regra')}')),
      body: r == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.only(bottom: 96), children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('As lojas que você ensinou o app a reconhecer podem ajudar outras pessoas. O arquivo '
                    'leva só "loja → categoria": nada de valores, datas, PIX ou nomes de pessoas. Desmarque o que '
                    'não quiser mandar e envie o arquivo para quem cuida do app.'),
              ),
              if (r.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Ainda não há regras suas para compartilhar. Elas aparecem quando você troca a '
                      'categoria de algo com "Lembrar" ligado.'),
                ),
              for (var i = 0; i < r.length; i++)
                CheckboxListTile(
                  value: !_fora.contains(i),
                  onChanged: (v) => setState(() => v == true ? _fora.remove(i) : _fora.add(i)),
                  title: Text(r[i]['padrao']!),
                  subtitle: Text(r[i]['categoria']!),
                ),
            ]),
    );
  }
}
