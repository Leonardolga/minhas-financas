import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import '../plataforma.dart';
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../bloqueio.dart';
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
    await Seguranca.apagar(p.arquivo);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final atual = perfilAtual.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Perfis')),
      floatingActionButton:
          FloatingActionButton.extended(onPressed: _novo, icon: const Icon(Icons.person_add_alt), label: const Text('Perfil')),
      body: Legivel(child: ListView(children: [
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Cada perfil tem os próprios lançamentos, contas, orçamento e metas, e o seu próprio PIN. '
              'Ao abrir o app, escolha o perfil e digite o PIN dele.'),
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
      ])),
    );
  }
}

/// Lê um arquivo de regras (de outra pessoa, do computador ou preparado para este perfil) e aplica.
Future<void> trazerRegras(BuildContext context) async {
  final e = EstadoScope.of(context);
  final r = await FilePicker.pickFiles(type: FileType.any);
  if (r.isEmpty || !context.mounted) return;
  Map<String, dynamic> dados;
  try {
    dados = jsonDecode(utf8.decode(await r.single.xFile.readAsBytes())) as Map<String, dynamic>;
  } catch (_) {
    if (context.mounted) avisar(context, 'Este arquivo não é um arquivo de regras do app.');
    return;
  }
  final regras = [
    for (final x in (dados['regras'] as List? ?? const []))
      if (x is Map && x['padrao'] != null && x['categoria'] != null) x
  ];
  final nomes = [for (final n in (dados['nomes_internos'] as List? ?? const [])) if (n is String) n];
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: true,
      title: Text('Usar ${qtd(regras.length, 'regra')}?'),
      content: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        for (final x in regras)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('${x['padrao']} → ${x['categoria']}'),
          ),
        if (nomes.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Não contam como gasto nem entrada: ${nomes.join(', ')}'),
        ],
        const SizedBox(height: 8),
        const Text('O que estiver em "Outras" ou "PIX" e combinar com estas regras muda de categoria.'),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Usar')),
      ],
    ),
  );
  if (ok != true) return;
  final (n, nn, mudou) = await e.banco.importarRegras(dados);
  e.mudou();
  if (context.mounted) {
    avisar(context, '${qtd(n, 'regra')} e ${qtd(nn, 'nome')} gravados; ${qtd(mudou, 'lançamento')} mudou de categoria.');
  }
}

/// O conteúdo do arquivo "exportar categorias": só loja e categoria.
String conteudoRegras(List<Map<String, String>> escolhidas) => const JsonEncoder.withIndent(' ').convert({
      'app': 'Minhas Finanças',
      'arquivo': 'regras-compartilhadas',
      'versao': noComputador ? 'windows' : 'android',
      'gerado_em': DateTime.now().toIso8601String().substring(0, 10),
      'regras': escolhidas,
    });

Future<void> salvarRegras(BuildContext context, List<Map<String, String>> escolhidas) async {
  final hoje = DateTime.now().toIso8601String().substring(0, 10);
  final uri = await salvarArquivo(context,
      nome: 'regras-compartilhadas-$hoje.json',
      bytes: utf8.encode(conteudoRegras(escolhidas)),
      tipo: 'application/json',
      titulo: 'Onde salvar o arquivo de regras');
  if (uri != null && context.mounted) avisar(context, 'Arquivo salvo com ${qtd(escolhidas.length, 'regra')}.');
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

  @override
  Widget build(BuildContext context) {
    final r = _regras;
    return Scaffold(
      appBar: AppBar(title: const FittedBox(fit: BoxFit.scaleDown, child: Text('Exportar / importar categorias'))),
      floatingActionButton: r == null || r.length == _fora.length
          ? null
          : FloatingActionButton.extended(
              onPressed: () => salvarRegras(context,
                  [for (var i = 0; i < r.length; i++) if (!_fora.contains(i)) r[i]]),
              icon: const Icon(Icons.save_alt),
              label: Text('Exportar ${qtd(r.length - _fora.length, 'regra')}')),
      body: Legivel(child: r == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.only(bottom: 96), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: OutlinedButton.icon(
                  onPressed: () => trazerRegras(context),
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('Importar categorias de um arquivo'),
                ),
              ),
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
            ])),
    );
  }
}
