import 'package:material_ui/material_ui.dart';
import 'comum.dart';

import '../banco.dart';
import '../estado.dart';
import '../regras.dart';
import 'escolher_emoji.dart';
import 'nomes.dart';

class TelaCategorias extends StatelessWidget {
  const TelaCategorias({super.key});
  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 4,
      child: Column(children: [
        TabBar(isScrollable: true, tabAlignment: TabAlignment.center, tabs: [
          Tab(text: 'Categorias'), Tab(text: 'Regras'), Tab(text: 'Nomes'), Tab(text: 'Contas fixas'),
        ]),
        Expanded(child: TabBarView(children: [_Categorias(), _Regras(), NomesParecidos(), _Fixas()])),
      ]),
    );
  }
}

Future<String?> _pedirTexto(BuildContext context, String titulo, {String inicial = '', String? dica}) {
  final ctl = TextEditingController(text: inicial);
  return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(scrollable: true, 
            title: Text(titulo),
            content: TextField(
              controller: ctl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: dica),
              onSubmitted: (t) => Navigator.pop(c, t),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Salvar')),
            ],
          ));
}

/// Nome e emoji de uma categoria nova. Devolve (nome, emoji escolhido ou null = automático).
Future<(String, String?)?> pedirCategoria(BuildContext context, String titulo) {
  final ctl = TextEditingController();
  String? emoji;
  return showDialog<(String, String?)>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final auto = iconeAutomatico(ctl.text.trim());
        return AlertDialog(
          scrollable: true,
          title: Text(titulo),
          content: Row(children: [
            Tooltip(
              message: 'Escolher o emoji',
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  final r = await escolherEmoji(c, atual: emoji ?? auto, automatico: auto);
                  if (r != null) set(() => emoji = r.isEmpty ? null : r);
                },
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                      border: Border.all(color: Theme.of(c).colorScheme.outlineVariant),
                      borderRadius: BorderRadius.circular(12)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(emoji ?? auto, style: const TextStyle(fontSize: 28)),
                    Text('Trocar', style: Theme.of(c).textTheme.labelSmall),
                  ]),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: ctl,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nome', hintText: 'Ex.: Viagens'),
                onChanged: (_) => set(() {}),
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, (ctl.text, emoji)), child: const Text('Salvar')),
          ],
        );
      },
    ),
  );
}

Future<void> _trocarEmoji(BuildContext context, Estado e, Categoria cat) async {
  final r = await escolherEmoji(context, atual: cat.icone, automatico: iconeAutomatico(cat.nome));
  if (r == null) return;
  await e.banco.definirIconeCategoria(cat.id, r);
  e.mudou();
}

void _aviso(BuildContext context, Object erro) {
  final msg = erro is ArgumentError ? erro.message.toString() : '$erro';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// Quais categorias são contas fixas (o resto é gasto do dia a dia). Igual ao PC.
class _Fixas extends StatelessWidget {
  const _Fixas();
  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: Future.wait([e.banco.categorias('saida'), e.banco.categoriasFixas()]),
      builder: (c, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final cats = (s.data![0] as List<Categoria>).where((k) => !k.interna);
        final fixas = s.data![1] as Set<String>;
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text('Marque as contas que vêm todo mês e são difíceis de cortar (aluguel, luz, internet, assinaturas...). '
              'O que se repete com o mesmo valor e as parcelas também contam como fixo.',
              style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in cats)
              FilterChip(
                label: Text('${k.icone} ${k.nome}'),
                selected: fixas.contains(k.nome),
                onSelected: (v) async {
                  await e.banco.definirCategoriasFixas(v ? {...fixas, k.nome} : fixas.difference({k.nome}));
                  e.mudou();
                },
              ),
          ]),
        ]);
      },
    );
  }
}

class _Categorias extends StatelessWidget {
  const _Categorias();
  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder<List<Categoria>>(
      future: e.banco.categorias(),
      builder: (c, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        Widget grupo(String tipo, String titulo) {
          final cats = s.data!.where((c) => c.tipo == tipo).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(
              title: Text(titulo, style: Theme.of(context).textTheme.titleMedium),
              trailing: TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Nova'),
                onPressed: () async {
                  final r = await pedirCategoria(context, 'Nova categoria de $titulo'.toLowerCase().replaceFirst('n', 'N'));
                  if (r == null || r.$1.trim().isEmpty) return;
                  try {
                    await e.banco.criarCategoria(r.$1, tipo, icone: r.$2);
                    e.mudou();
                  } catch (erro) {
                    if (context.mounted) _aviso(context, erro);
                  }
                },
              ),
            ),
            for (final cat in cats)
              ListTile(
                leading: IconButton(
                  tooltip: 'Trocar o emoji',
                  onPressed: () => _trocarEmoji(context, e, cat),
                  icon: Text(cat.icone, style: const TextStyle(fontSize: 22)),
                ),
                title: Text(cat.nome),
                trailing: PopupMenuButton<String>(
                  onSelected: (acao) async {
                    try {
                      if (acao == 'emoji') {
                        await _trocarEmoji(context, e, cat);
                        return;
                      }
                      if (acao == 'renomear') {
                        final nome = await _pedirTexto(context, 'Renomear', inicial: cat.nome);
                        if (nome == null) return;
                        await e.banco.renomearCategoria(cat.id, nome);
                      } else {
                        if (!await confirmarExclusao(context, 'Excluir a categoria ${cat.nome}?')) return;
                        await e.banco.excluirCategoria(cat.id);
                      }
                      e.mudou();
                    } catch (erro) {
                      if (context.mounted) _aviso(context, erro);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'emoji', child: Text('Trocar o emoji')),
                    PopupMenuItem(value: 'renomear', child: Text('Renomear')),
                    PopupMenuItem(value: 'excluir', child: Text('Excluir')),
                  ],
                ),
              ),
          ]);
        }

        return ListView(children: [grupo('saida', 'Saídas'), const Divider(), grupo('entrada', 'Entradas')]);
      },
    );
  }
}

class _Regras extends StatefulWidget {
  const _Regras();
  @override
  State<_Regras> createState() => _RegrasState();
}

class _RegrasState extends State<_Regras> {
  String _busca = '';

  Future<void> _nova(Estado e) async {
    final cats = await e.banco.categorias();
    if (!mounted) return;
    final ctl = TextEditingController();
    int? cat;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(scrollable: true, 
          title: const Text('Nova regra'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: ctl,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: 'Quando a descrição tiver', hintText: 'Ex.: UBER, PADARIA'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Usar a categoria'),
              items: [
                for (final k in cats)
                  DropdownMenuItem(value: k.id, child: Text('${k.icone} ${k.nome}${k.tipo == 'entrada' ? ' (entrada)' : ''}'))
              ],
              onChanged: (v) => set(() => cat = v),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    if (ok != true || cat == null) return;
    try {
      await e.banco.criarRegra(ctl.text, cat!);
      e.mudou();
    } catch (erro) {
      if (mounted) _aviso(context, erro);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _nova(e), icon: const Icon(Icons.add), label: const Text('Regra')),
      body: Legivel(child: Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text('Quando a descrição de um lançamento novo tem o texto da regra, '
              'a categoria já vem escolhida. A regra mais específica (texto mais longo) ganha.'),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: SearchBar(
            hintText: 'Buscar regra',
            leading: const Icon(Icons.search),
            elevation: const WidgetStatePropertyAll(0),
            onChanged: (t) => setState(() => _busca = t.toUpperCase()),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Regra>>(
            future: e.banco.regras(),
            builder: (c, s) {
              if (!s.hasData) return const Center(child: CircularProgressIndicator());
              final lista = s.data!
                  .where((r) => _busca.isEmpty || r.padrao.contains(_busca) || r.categoria.toUpperCase().contains(_busca))
                  .toList();
              return ListView.builder(
                padding: const EdgeInsets.only(bottom: 96),
                itemCount: lista.length,
                itemBuilder: (c, i) {
                  final r = lista[i];
                  return ListTile(
                    title: Text(r.padrao),
                    subtitle: Text('→ ${r.categoria}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Excluir regra',
                      onPressed: () async {
                        if (!await confirmarExclusao(context, 'Excluir a regra "${r.padrao}"?')) return;
                        await e.banco.excluirRegra(r.id);
                        e.mudou();
                      },
                    ),
                  );
                },
              );
            },
          ),
        ),
      ])),
    );
  }
}

const novaCategoria = -1; // "Criar categoria nova" nas listas de escolha

Widget criarNaLista(BuildContext c, [Object valor = novaCategoria]) => ListTile(
      leading: const Icon(Icons.add_circle_outline),
      title: const Text('Criar categoria nova'),
      onTap: () => Navigator.pop(c, valor),
    );

/// Pede o nome (e o emoji) e devolve o id da categoria; se o nome já existe, usa a que existe.
Future<int?> criarNaHora(BuildContext context, Banco banco, String tipo) async {
  final r = await pedirCategoria(context, 'Criar categoria nova');
  if (r == null || r.$1.trim().isEmpty) return null;
  return await banco.acharCategoria(r.$1, tipo) ?? await banco.criarCategoria(r.$1, tipo, icone: r.$2);
}
