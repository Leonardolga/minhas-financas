// Ajustes › Categorias no computador: as mesmas seis abas e textos do programa do PC.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../estado.dart';
import '../formas.dart';
import '../formato.dart';
import '../regras.dart';
import 'comum.dart';
import 'escolher_emoji.dart';
import 'perfis.dart';
import 'quadros.dart';
import 'tabela.dart';

class CategoriasComputador extends StatefulWidget {
  const CategoriasComputador({super.key});
  @override
  State<CategoriasComputador> createState() => _CategoriasComputadorState();
}

class _CategoriasComputadorState extends State<CategoriasComputador> {
  static const _abas = [
    '🏷️ Categorias',
    '🏪 Nomes parecidos',
    '⚙️ Regras automáticas',
    '🧾 Contas fixas',
    '🔁 Entre contas próprias',
    '📤 Exportar / importar categorias',
  ];
  int _aba = 0;
  bool _primeira = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_primeira) {
      _primeira = false;
      final e = EstadoScope.of(context);
      _aba = e.abaCategorias ?? 0;
      e.abaCategorias = null;
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const TituloPagina('Categorias'),
          const SizedBox(height: 8),
          DefaultTabController(
            length: _abas.length,
            initialIndex: _aba,
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelPadding: const EdgeInsets.symmetric(horizontal: 14),
              onTap: (i) => setState(() => _aba = i),
              tabs: [for (final n in _abas) Tab(text: n, height: 40)],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: switch (_aba) {
              1 => const _Nomes(),
              2 => const _Regras(),
              3 => const _Fixas(),
              4 => const _Internos(),
              5 => const _Compartilhar(),
              _ => const _Lista(),
            },
          ),
        ]),
      );
}

Widget _legenda(BuildContext context, String texto) =>
    Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(texto, style: Theme.of(context).textTheme.bodySmall));

InputDecoration _campo(String rotulo, [String? dica]) => InputDecoration(
    labelText: rotulo, hintText: dica, isDense: true, border: const OutlineInputBorder());

const _carregando = Center(child: CircularProgressIndicator());

// ---------------------------------------------------------------- categorias

class _Lista extends StatefulWidget {
  const _Lista();
  @override
  State<_Lista> createState() => _ListaState();
}

class _ListaState extends State<_Lista> {
  final _nome = TextEditingController();
  String _tipo = 'saida';
  String? _emoji;
  final _novos = <int, String>{}; // categoria -> nome novo ainda não salvo
  final _excluir = <int>{};
  int? _editando;

  String get _sugestao => _nome.text.trim().isEmpty ? '🏷️' : iconeAutomatico(_nome.text.trim());

  Future<void> _adicionar(Estado e) async {
    try {
      final nome = _nome.text.trim();
      await e.banco.criarCategoria(nome, _tipo, icone: _emoji);
      if (mounted) avisar(context, "Categoria ${_emoji ?? _sugestao} '$nome' criada.");
      _nome.clear();
      setState(() => _emoji = null);
      e.mudou();
    } catch (x) {
      if (mounted) avisar(context, x);
    }
  }

  Future<void> _trocar(Estado e, Categoria cat) async {
    final r = await escolherEmoji(context, atual: cat.icone, automatico: iconeAutomatico(cat.nome));
    if (r == null) return;
    await e.banco.definirIconeCategoria(cat.id, r);
    e.mudou();
  }

  Future<void> _escolherParaTrocar(Estado e, List<Categoria> cats) async {
    final cat = await showDialog<Categoria>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('🎨 Trocar o emoji de uma categoria'),
        content: SizedBox(
          width: 640,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in cats)
              ActionChip(label: Text('${k.icone} ${k.nome}'), onPressed: () => Navigator.pop(c, k)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
      ),
    );
    if (cat != null && mounted) await _trocar(e, cat);
  }

  Future<void> _salvar(Estado e, List<Categoria> cats) async {
    final saem = [for (final c in cats) if (_excluir.contains(c.id)) c.nome];
    if (saem.isNotEmpty && !await confirmarExclusao(context, 'Excluir ${saem.join(', ')}?')) return;
    final erros = <String>[];
    for (final c in cats) {
      try {
        if (_excluir.contains(c.id)) {
          await e.banco.excluirCategoria(c.id);
        } else if (_novos.containsKey(c.id)) {
          await e.banco.renomearCategoria(c.id, _novos[c.id]!);
        }
      } on ArgumentError catch (x) {
        erros.add('${c.nome}: ${x.message}');
      }
    }
    setState(() {
      _excluir.clear();
      _novos.clear();
      _editando = null;
    });
    e.mudou();
    if (mounted) avisar(context, erros.isEmpty ? '✅ Categorias salvas.' : erros.join('\n'));
  }

  Widget _tabela(Estado e, String titulo, List<Categoria> cats) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$titulo (${cats.length})',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Expanded(
            child: TabelaEmPaginas(
              titulos: const ['', 'Nome', 'Excluir'],
              larguras: const [48, -1, 80],
              total: cats.length,
              linha: (i) {
                final c = cats[i];
                return [
                  InkWell(
                      onTap: () => _trocar(e, c),
                      child: Tooltip(message: 'Trocar o emoji', child: Text(c.icone, style: const TextStyle(fontSize: 18)))),
                  _editando == c.id
                      ? TextFormField(
                          key: ValueKey('nome${c.id}'),
                          initialValue: _novos[c.id] ?? c.nome,
                          autofocus: true,
                          decoration: const InputDecoration(isDense: true),
                          onChanged: (t) => setState(() {
                            if (t.trim().isEmpty || t.trim() == c.nome) {
                              _novos.remove(c.id);
                            } else {
                              _novos[c.id] = t.trim();
                            }
                          }),
                          onFieldSubmitted: (_) => setState(() => _editando = null),
                        )
                      : GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onDoubleTap: () => setState(() => _editando = c.id),
                          child: SizedBox(width: double.infinity, child: celula(_novos[c.id] ?? c.nome)),
                        ),
                  Checkbox(
                    value: _excluir.contains(c.id),
                    onChanged: (v) => setState(() => v == true ? _excluir.add(c.id) : _excluir.remove(c.id)),
                  ),
                ];
              },
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder<List<Categoria>>(
      future: e.banco.categorias(),
      builder: (c, s) {
        if (!s.hasData) return _carregando;
        final cats = s.data!;
        final mudancas = {..._excluir, ..._novos.keys}.length;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              flex: 3,
              child: TextField(
                  controller: _nome,
                  decoration: _campo('Nova categoria'),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _adicionar(e)),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 160,
              child: DropdownButtonFormField<String>(
                initialValue: _tipo,
                decoration: _campo('Tipo'),
                items: const [
                  DropdownMenuItem(value: 'saida', child: Text('Saída')),
                  DropdownMenuItem(value: 'entrada', child: Text('Entrada')),
                ],
                onChanged: (v) => _tipo = v!,
              ),
            ),
            const SizedBox(width: 12),
            Tooltip(
              message: 'Escolha o emoji que aparece junto da categoria em todo o app.',
              child: OutlinedButton(
                onPressed: () async {
                  final r = await escolherEmoji(context, atual: _emoji ?? _sugestao, automatico: _sugestao);
                  if (r != null) setState(() => _emoji = r.isEmpty ? null : r);
                },
                child: Text('${_emoji ?? _sugestao} Emoji'),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(onPressed: () => _adicionar(e), child: const Text('Adicionar')),
            const SizedBox(width: 24),
            OutlinedButton(
                onPressed: () => _escolherParaTrocar(e, cats),
                child: const Text('🎨 Trocar o emoji de uma categoria')),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: Text(
                    'Para renomear, clique duas vezes no nome. Para apagar, marque Excluir. Depois clique em '
                    'Salvar mudanças. Categorias com lançamentos não podem ser excluídas.',
                    style: Theme.of(context).textTheme.bodySmall)),
            const SizedBox(width: 12),
            FilledButton(
                onPressed: mudancas == 0 ? null : () => _salvar(e, cats),
                child: Text(mudancas == 0 ? 'Salvar mudanças' : 'Salvar mudanças ($mudancas)')),
          ]),
          const SizedBox(height: 10),
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _tabela(e, 'Saídas', [for (final k in cats) if (k.tipo == 'saida') k]),
              const SizedBox(width: 32),
              _tabela(e, 'Entradas', [for (final k in cats) if (k.tipo == 'entrada') k]),
            ]),
          ),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- nomes parecidos

class _Nomes extends StatelessWidget {
  const _Nomes();

  Future<void> _abrir(BuildContext context, Estado e, GrupoNomes g) async {
    final todas = await e.banco.categorias();
    if (!context.mounted) return;
    final escolha = <String, int>{};
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          scrollable: true,
          title: Text('${g.nome} · ${qtd(g.vezes, 'lançamento')}'),
          content: SizedBox(
            width: 620,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final (chave, nome, vezes) in g.variantes)
                Row(children: [
                  Expanded(child: Text('$nome  ·  ${vezes}x')),
                  Tooltip(
                    message: 'Tira este nome do grupo',
                    child: TextButton(
                        onPressed: () async {
                          await e.banco.separarNome(chave);
                          e.mudou();
                          if (c.mounted) Navigator.pop(c);
                        },
                        child: const Text('Separar')),
                  ),
                ]),
              for (final tipo in g.categorias.keys.toList()..sort())
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        isExpanded: true,
                        decoration: _campo('Categoria de todos (${tipo == 'entrada' ? 'entrada' : 'saída'})',
                            'escolha a categoria'),
                        items: [
                          for (final k in todas)
                            if (k.tipo == tipo) DropdownMenuItem(value: k.id, child: Text('${k.icone} ${k.nome}'))
                        ],
                        onChanged: (v) => set(() => escolha[tipo] = v!),
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                        onPressed: escolha[tipo] == null
                            ? null
                            : () async {
                                await e.banco.mudarCategoriaGrupo(g.chave, tipo, escolha[tipo]!);
                                e.mudou();
                                if (c.mounted) Navigator.pop(c);
                              },
                        child: const Text('Aplicar')),
                  ]),
                ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
        ),
      ),
    );
  }

  Future<void> _juntar(BuildContext context, Estado e) async {
    final rotulos = <String, String>{};
    for (final (_, _, _, desc, chave, _) in await e.banco.linhasComNome()) {
      rotulos.putIfAbsent(
          chave,
          () => chave.startsWith('PESSOA ')
              ? formatarPessoa(chave.substring(7).toLowerCase())!
              : nomeCurto(desc));
    }
    final chaves = rotulos.keys.toList()
      ..sort((a, b) => rotulos[a]!.toLowerCase().compareTo(rotulos[b]!.toLowerCase()));
    if (!context.mounted) return;
    String? a, b;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          Widget lista(String rotulo, ValueChanged<String?> aoMudar) => DropdownMenu<String>(
                width: 480,
                menuHeight: 320,
                enableFilter: true,
                requestFocusOnTap: true,
                label: Text(rotulo),
                dropdownMenuEntries: [for (final k in chaves) DropdownMenuEntry(value: k, label: rotulos[k]!)],
                onSelected: aoMudar,
              );
          return AlertDialog(
            scrollable: true,
            title: const Text('Juntar dois nomes que o app não percebeu'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              lista('Este nome', (v) => set(() => a = v)),
              const SizedBox(height: 12),
              lista('é a mesma empresa que', (v) => set(() => b = v)),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
              FilledButton(
                  onPressed: a == null || b == null || a == b
                      ? null
                      : () async {
                          await e.banco.juntarNomes(a!, b!);
                          e.mudou();
                          if (c.mounted) Navigator.pop(c);
                        },
                  child: const Text('Juntar')),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: e.banco.gruposDeNomes(),
      builder: (c, s) {
        if (!s.hasData) return _carregando;
        final (grupos, perguntas) = s.data!;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _legenda(context,
              'O app junta sozinho quando o nome só foi cortado, abreviado ou grudado. Na dúvida, pergunta. '
              'Trocar a categoria de um vale para o grupo.'),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
                onPressed: () => _juntar(context, e),
                child: const Text('Juntar dois nomes que o app não percebeu')),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Quadro('É a mesma empresa? (${perguntas.length})',
                    child: ListaEmPaginas(
                      altura: 56,
                      vazio: 'Nenhuma dúvida agora.',
                      itens: [
                        for (final p in perguntas)
                          Row(children: [
                            Expanded(
                                child: Text('${p.nomeA} (${p.vezesA}x)  e  ${p.nomeB} (${p.vezesB}x)',
                                    maxLines: 2, overflow: TextOverflow.ellipsis)),
                            const SizedBox(width: 8),
                            FilledButton(
                                onPressed: () async {
                                  await e.banco.juntarNomes(p.a, p.b);
                                  e.mudou();
                                },
                                child: const Text('É a mesma')),
                            const SizedBox(width: 8),
                            OutlinedButton(
                                onPressed: () async {
                                  await e.banco.nomesDiferentes(p.a, p.b);
                                  e.mudou();
                                },
                                child: const Text('São diferentes')),
                          ]),
                      ],
                    )),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Quadro(grupos.isEmpty ? 'Nenhum nome juntado ainda.' : 'Juntados (${grupos.length})',
                    child: ListaEmPaginas(
                      altura: 48,
                      vazio: '',
                      itens: [
                        for (final g in grupos)
                          InkWell(
                            onTap: () => _abrir(context, e, g),
                            child: Row(children: [
                              Expanded(
                                  child: Text(
                                      '${g.nome} · ${qtd(g.vezes, 'lançamento')} · '
                                      '${(g.categorias.values.expand((x) => x).toSet().toList()..sort()).join(', ')}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis)),
                              const Icon(Icons.chevron_right),
                            ]),
                          ),
                      ],
                    )),
              ),
            ]),
          ),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- regras

class _Regras extends StatefulWidget {
  const _Regras();
  @override
  State<_Regras> createState() => _RegrasState();
}

class _RegrasState extends State<_Regras> {
  final _palavra = TextEditingController();
  int? _cat;
  String _busca = '';
  final _marcadas = <int>{};

  Future<void> _adicionar(Estado e, int cat) async {
    try {
      await e.banco.criarRegra(_palavra.text, cat);
      final n = await e.banco.aplicarRegrasFixas();
      _palavra.clear();
      e.mudou();
      if (mounted) avisar(context, 'Regra criada. $n lançamento(s) importado(s) recategorizado(s).');
    } catch (x) {
      if (mounted) avisar(context, x);
    }
  }

  void _aprendidas(List<Regra> lista) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Escolhas aprendidas nas importações (${lista.length})'),
          content: SizedBox(
            width: 640,
            height: 460,
            child: TabelaEmPaginas(
              titulos: const ['Descrição', 'Categoria'],
              larguras: const [-3, -2],
              total: lista.length,
              chaves: {0: (i) => lista[i].padrao, 1: (i) => lista[i].categoria},
              linha: (i) => [celula(lista[i].padrao), celula(lista[i].categoria)],
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: Future.wait([e.banco.categorias(), e.banco.regras()]),
      builder: (c, s) {
        if (!s.hasData) return _carregando;
        final cats = s.data![0] as List<Categoria>;
        final todas = s.data![1] as List<Regra>;
        final regras = [for (final r in todas) if (r.automatica != 1) r];
        final aprendidas = [for (final r in todas) if (r.automatica == 1) r];
        final alvo = normalizar(_busca);
        final mostrar = [
          for (final r in regras)
            if (alvo.isEmpty || normalizar('${r.padrao} ${r.categoria}').contains(alvo)) r
        ];
        final cat = cats.any((k) => k.id == _cat) ? _cat! : cats.first.id;
        final icones = {for (final k in cats) k.id: k.icone};
        final marcadas = [for (final r in mostrar) if (_marcadas.contains(r.id)) r];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _legenda(context,
              'Quando a descrição do extrato tem a palavra, o lançamento já entra na categoria. Use * para pedaços '
              'de palavra: VETERINARI* pega VETERINARIA e VETERINARIOS; *PET pega BITAPET.'),
          Row(children: [
            Expanded(
              child: TextField(
                  controller: _palavra,
                  decoration: _campo('Se a descrição tiver', 'Ex.: COBASI'),
                  onSubmitted: (_) => _adicionar(e, cat)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<int>(
                key: ValueKey('cat$cat'),
                initialValue: cat,
                isExpanded: true,
                decoration: _campo('Vai para a categoria'),
                items: [
                  for (final k in cats)
                    DropdownMenuItem(
                        value: k.id,
                        child: Text('${k.icone} ${k.nome} (${k.tipo == 'entrada' ? 'entrada' : 'saída'})'))
                ],
                onChanged: (v) => setState(() => _cat = v),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(onPressed: () => _adicionar(e, cat), child: const Text('Adicionar')),
          ]),
          const SizedBox(height: 12),
          if (regras.isNotEmpty) ...[
            TextField(
                decoration: _campo('🔎 Procurar regra', 'palavra ou categoria'),
                onChanged: (t) => setState(() => _busca = t)),
            const SizedBox(height: 8),
            Expanded(
              child: TabelaEmPaginas(
                titulos: const ['Excluir', 'Se a descrição tiver', 'Vai para'],
                larguras: const [80, -1, -1],
                total: mostrar.length,
                chaves: {1: (i) => mostrar[i].padrao, 2: (i) => mostrar[i].categoria},
                linha: (i) {
                  final r = mostrar[i];
                  return [
                    Checkbox(
                        value: _marcadas.contains(r.id),
                        onChanged: (v) => setState(() => v == true ? _marcadas.add(r.id) : _marcadas.remove(r.id))),
                    celula(r.padrao),
                    celula('${icones[r.categoriaId] ?? ''} ${r.categoria}'),
                  ];
                },
              ),
            ),
          ] else
            const Spacer(),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: Text(
                    regras.isEmpty ? '' : '${mostrar.length} de ${regras.length} regras. Marque as que quiser apagar.',
                    style: Theme.of(context).textTheme.bodySmall)),
            if (marcadas.isNotEmpty) ...[
              FilledButton(
                  onPressed: () async {
                    if (!await confirmarExclusao(context, 'Excluir ${marcadas.length} regra(s)?')) return;
                    for (final r in marcadas) {
                      await e.banco.excluirRegra(r.id);
                    }
                    _marcadas.clear();
                    e.mudou();
                  },
                  child: Text('🗑️ Excluir ${marcadas.length} regra(s)')),
              const SizedBox(width: 12),
            ],
            if (aprendidas.isNotEmpty)
              OutlinedButton(
                  onPressed: () => _aprendidas(aprendidas),
                  child: Text('Escolhas aprendidas nas importações (${aprendidas.length})')),
          ]),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- contas fixas

class _Fixas extends StatefulWidget {
  const _Fixas();
  @override
  State<_Fixas> createState() => _FixasState();
}

class _FixasState extends State<_Fixas> {
  Set<String>? _escolha; // só enquanto não salvou

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: Future.wait([e.banco.categorias('saida'), e.banco.categoriasFixas()]),
      builder: (c, s) {
        if (!s.hasData) return _carregando;
        final cats = (s.data![0] as List<Categoria>).where((k) => !k.interna).toList()
          ..sort((a, b) => a.nome.compareTo(b.nome));
        final salvas = s.data![1] as Set<String>;
        final escolha = _escolha ?? salvas;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _legenda(context,
              'Categorias de contas que vêm todo mês e são difíceis de cortar (aluguel, luz, internet, '
              'assinaturas...). Além delas, o app conta como fixo o que se repete todo mês com o mesmo valor e as '
              'parcelas. O resto é gasto do dia a dia.'),
          Row(children: [
            Expanded(child: Text('Categorias de contas fixas', style: Theme.of(context).textTheme.labelLarge)),
            FilledButton(
                onPressed: () async {
                  await e.banco.definirCategoriasFixas(escolha);
                  e.mudou();
                  if (context.mounted) avisar(context, '✅ Contas fixas salvas.');
                },
                child: const Text('Salvar contas fixas')),
          ]),
          const SizedBox(height: 12),
          Expanded(
            child: LayoutBuilder(builder: (context, lim) {
              // colunas iguais ocupando toda a largura; as linhas apertam se não couberem
              const vao = 10.0;
              final colunas = (lim.maxWidth / 200).floor().clamp(1, 8);
              final linhas = (cats.length / colunas).ceil();
              final altura = ((lim.maxHeight - vao * (linhas - 1)) / linhas).clamp(28.0, 52.0);
              return GridView.count(
                crossAxisCount: colunas,
                mainAxisSpacing: vao,
                crossAxisSpacing: vao,
                childAspectRatio: (lim.maxWidth - vao * (colunas - 1)) / colunas / altura,
                children: [
                  for (final k in cats)
                    FilterChip(
                      label: SizedBox(
                          width: double.infinity,
                          child: Text('${k.icone} ${k.nome}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                      selected: escolha.contains(k.nome),
                      onSelected: (v) => setState(
                          () => _escolha = v ? {...escolha, k.nome} : escolha.difference({k.nome})),
                    ),
                ],
              );
            }),
          ),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- entre contas próprias

class _Internos extends StatefulWidget {
  const _Internos();
  @override
  State<_Internos> createState() => _InternosState();
}

class _InternosState extends State<_Internos> {
  String? _escolha;

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: Future.wait([e.banco.nomesInternos(), e.banco.pessoasDosPix()]),
      builder: (c, s) {
        if (!s.hasData) return _carregando;
        final nomes = s.data![0];
        final pessoas = [for (final p in s.data![1]) if (!nomes.contains(p)) p];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _legenda(context,
              'PIX e transferências para estes nomes vão para "Transferência entre contas" e não contam como '
              'entrada nem saída (é o dinheiro mudando de conta). O nome do titular é preenchido sozinho a partir '
              'do extrato.'),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('${pessoas.length}'),
                initialValue: pessoas.contains(_escolha) ? _escolha : null,
                isExpanded: true,
                menuMaxHeight: 360,
                decoration: _campo('Adicionar nome (ex.: outra conta do mesmo titular)', 'Escolha uma pessoa dos PIX'),
                items: [for (final p in pessoas) DropdownMenuItem(value: p, child: Text(p))],
                onChanged: (v) => _escolha = v,
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
                onPressed: () async {
                  final nome = _escolha;
                  if (nome == null) return;
                  await e.banco.adicionarNomeInterno(nome);
                  _escolha = null;
                  e.mudou();
                  if (context.mounted) avisar(context, '$nome passou para transferência entre contas.');
                },
                child: const Text('Adicionar')),
          ]),
          const SizedBox(height: 12),
          Expanded(
            child: ListaEmPaginas(
              altura: 48,
              itens: [
                for (final n in nomes)
                  Row(children: [
                    Expanded(child: Text('👤 $n')),
                    IconButton(
                        tooltip: 'Voltar a contar como entrada/saída',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await e.banco.removerNomeInterno(n);
                          e.mudou();
                          if (context.mounted) avisar(context, '$n voltou a contar nos totais.');
                        }),
                  ]),
              ],
            ),
          ),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- exportar / importar

class _Compartilhar extends StatefulWidget {
  const _Compartilhar();
  @override
  State<_Compartilhar> createState() => _CompartilharState();
}

class _CompartilharState extends State<_Compartilhar> {
  final _fora = <String>{}; // padrões desmarcados

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final pequeno = Theme.of(context).textTheme.bodySmall;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        flex: 2,
        child: Quadro('📥 Importar categorias de um arquivo',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  'Um arquivo de regras (.json): do botão ao lado, de outra pessoa ou preparado para você. Antes de '
                  'usar, o app mostra o que veio nele.',
                  style: pequeno),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                  onPressed: () => trazerRegras(context),
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Escolher o arquivo de regras')),
            ])),
      ),
      const SizedBox(width: 16),
      Expanded(
        flex: 3,
        child: Quadro('📤 Exportar categorias',
            child: FutureBuilder<List<Map<String, String>>>(
              future: e.banco.regrasParaCompartilhar(),
              builder: (c, s) {
                if (!s.hasData) return _carregando;
                final regras = s.data!;
                final escolhidas = [for (final r in regras) if (!_fora.contains(r['padrao'])) r];
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(
                      'Ajude o app a acertar mais para todo mundo: as lojas que você ensinou (ex.: EMPRESA X → Saúde) '
                      'podem entrar nas próximas versões. O arquivo leva só o nome da loja e a categoria. Valores, '
                      'datas, saldos, entradas e nomes de pessoas (PIX e transferências) nunca vão.',
                      style: pequeno),
                  const SizedBox(height: 10),
                  if (regras.isEmpty)
                    const Expanded(
                        child: Text('Ainda não há regras para compartilhar. Elas surgem quando você corrige a '
                            'categoria de um lançamento ou responde o "Ajude a categorizar" na importação.'))
                  else ...[
                    Expanded(
                      child: TabelaEmPaginas(
                        titulos: const ['Enviar', 'Loja (como aparece no extrato)', 'Categoria'],
                        larguras: const [70, -3, -2],
                        total: regras.length,
                        linha: (i) {
                          final r = regras[i];
                          return [
                            Checkbox(
                                value: !_fora.contains(r['padrao']),
                                onChanged: (v) => setState(
                                    () => v == true ? _fora.remove(r['padrao']) : _fora.add(r['padrao']!))),
                            celula(r['padrao']!),
                            celula(r['categoria']!),
                          ];
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton(
                          onPressed: escolhidas.isEmpty ? null : () => salvarRegras(context, escolhidas),
                          child: Text('📤 Exportar arquivo com ${escolhidas.length} regra(s)')),
                      OutlinedButton(
                          onPressed: () => showDialog<void>(
                                context: context,
                                builder: (d) => AlertDialog(
                                  scrollable: true,
                                  title: const Text('Ver o conteúdo do arquivo'),
                                  content: SelectableText(conteudoRegras(escolhidas)),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(d), child: const Text('Fechar'))
                                  ],
                                ),
                              ),
                          child: const Text('Ver o conteúdo do arquivo')),
                    ]),
                    const SizedBox(height: 6),
                    Text(
                        'Desmarque o que não quiser mandar. Depois envie o arquivo para quem cuida do app (por '
                        'WhatsApp ou e-mail). Dá para abrir o arquivo no Bloco de Notas e conferir antes.',
                        style: pequeno),
                  ],
                ]);
              },
            )),
      ),
    ]);
  }
}
