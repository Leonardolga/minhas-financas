import 'package:material_ui/material_ui.dart';
import 'painel.dart';

import '../plataforma.dart';
import '../banco.dart';
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../insights.dart' show frequencias;
import '../regras.dart';
import 'categorias.dart' show criarNaHora, novaCategoria;
import 'comum.dart';
import 'pendentes.dart';
import 'editar.dart';

class TelaLancamentos extends StatefulWidget {
  const TelaLancamentos({super.key});
  @override
  State<TelaLancamentos> createState() => _TelaLancamentosState();
}

class _TelaLancamentosState extends State<TelaLancamentos> {
  String _busca = '';
  bool _anoTodo = false;
  Categoria? _categoria;
  String? _tipo; // null = todos, 'entrada' ou 'saida'
  final _marcados = <int>{};

  bool get _marcando => _marcados.isNotEmpty;
  Estado? _e;
  Future<List<Lancamento>>? _futuro; // só busca de novo quando algo muda, não a cada toque
  Object? _chaveFuturo;
  bool _dicaAberta = false; // a dica do "Sem categoria" some de vez quando a pessoa fecha ou já usou

  Future<void> _carregarDica(Estado e) async {
    final vista = await e.banco.config('dica_sem_categoria') != null;
    if (mounted) setState(() => _dicaAberta = !vista);
  }

  Future<void> _fecharDica(Estado e) async {
    setState(() => _dicaAberta = false);
    await e.banco.definirConfig('dica_sem_categoria', '1');
  }

  void _semCatMudou() => setState(() {});

  Future<void> _aplicarPedido(Estado e) async {
    final nome = e.categoriaPedida;
    if (nome == null) return;
    e.categoriaPedida = null;
    final cats = await e.banco.categorias('saida');
    if (mounted) setState(() => _categoria = cats.where((c) => c.nome == nome).firstOrNull);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final e = EstadoScope.of(context);
    _futuro = null; // os dados mudaram (ou o mês, a conta)
    if (!identical(e, _e)) {
      _e?.soSemCategoria.removeListener(_semCatMudou);
      _e = e..soSemCategoria.addListener(_semCatMudou);
      _carregarDica(e);
      _aplicarPedido(e);
    }
  }

  @override
  void dispose() {
    _e?.soSemCategoria.removeListener(_semCatMudou);
    super.dispose();
  }

  Future<void> _escolherCategoriaFiltro(Estado e) async {
    final cats = await e.banco.categorias();
    if (!mounted) return;
    final r = await abrirPainel<Object>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        // na janela do computador, todas lado a lado, sem precisar rolar
        builder: (c) => telaGrande(c)
            ? SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Categoria', style: Theme.of(c).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    ActionChip(label: const Text('Todas as categorias'), onPressed: () => Navigator.pop(c, 'todas')),
                    for (final cat in cats)
                      ActionChip(
                        label: Text('${cat.icone} ${cat.nome}'
                            '${cats.where((x) => x.nome == cat.nome).length > 1 ? (cat.tipo == 'entrada' ? ' (entrada)' : ' (saída)') : ''}'),
                        onPressed: () => Navigator.pop(c, cat),
                      ),
                  ]),
                ]),
              )
            : ListaDoPainel(
 initialChildSize: 0.7,
              builder: (c, sc) => ListView(controller: sc, children: [
                ListTile(
                    leading: const Icon(Icons.clear_all),
                    title: const Text('Todas as categorias'),
                    onTap: () => Navigator.pop(c, 'todas')),
                for (final cat in cats)
                  ListTile(
                    leading: Text(cat.icone, style: const TextStyle(fontSize: 22)),
                    title: Text(cat.nome),
                    subtitle: Text(cat.tipo == 'entrada' ? 'Entrada' : 'Saída'),
                    onTap: () => Navigator.pop(c, cat),
                  ),
              ]),
            ));
    if (r == null) return;
    setState(() => _categoria = r is Categoria ? r : null);
  }

  /// Tudo o que filtra a lista num lugar só: tipo, período, categoria e conta.
  Future<void> _abrirFiltros(Estado e) async {
    final contas = await e.banco.contas();
    if (!mounted) return;
    await abrirPainel<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (c) => StatefulBuilder(builder: (c, set) {
              void mudar(VoidCallback f) {
                setState(f);
                set(() {});
              }

              final titulo = Theme.of(c).textTheme.labelLarge;
              return SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (telaGrande(c)) ...[
                      Text('Filtros', style: Theme.of(c).textTheme.titleLarge),
                      const SizedBox(height: 12),
                    ],
                    Text('Tipo', style: titulo),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, children: [
                      for (final (v, nome) in const [(null, 'Todos'), ('entrada', 'Entradas'), ('saida', 'Saídas')])
                        ChoiceChip(label: Text(nome), selected: _tipo == v, onSelected: (_) => mudar(() => _tipo = v)),
                    ]),
                    const SizedBox(height: 10),
                    Text('Período', style: titulo),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, children: [
                      ChoiceChip(
                          label: const Text('Este mês'),
                          selected: !_anoTodo,
                          onSelected: (_) => mudar(() => _anoTodo = false)),
                      ChoiceChip(
                          label: Text('Ano de ${e.ano}'),
                          selected: _anoTodo,
                          onSelected: (_) => mudar(() => _anoTodo = true)),
                    ]),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Text(_categoria?.icone ?? '🏷️', style: const TextStyle(fontSize: 22)),
                      title: const Text('Categoria'),
                      subtitle: Text(_categoria?.nome ?? 'Todas'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await _escolherCategoriaFiltro(e);
                        if (c.mounted) set(() {});
                      },
                    ),
                    if (contas.length > 1) ...[
                      Text('Conta', style: titulo),
                      const SizedBox(height: 6),
                      Wrap(spacing: 8, children: [
                        for (final (id, nome) in [(null, 'Todas'), for (final x in contas) (x.id, x.nome)])
                          ChoiceChip(
                              label: Text(nome),
                              selected: e.contaId == id,
                              onSelected: (_) {
                                e.filtrarConta(id);
                                set(() {});
                              }),
                      ]),
                    ],
                    const SizedBox(height: 14),
                    Row(children: [
                      TextButton(
                          onPressed: () {
                            e.filtrarConta(null);
                            mudar(() {
                              _tipo = null;
                              _anoTodo = false;
                              _categoria = null;
                            });
                          },
                          child: const Text('Limpar')),
                      const Spacer(),
                      FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Ver lista')),
                    ]),
                  ]),
                ),
              );
            }));
  }

  /// O lápis com lançamentos marcados: um abre a edição dele; vários mudam juntos numa janela.
  Future<void> _editarMarcados(Estado e, List<Lancamento> lista) async {
    final sel = lista.where((l) => _marcados.contains(l.id)).toList();
    if (sel.isEmpty) return;
    if (sel.length == 1) {
      setState(_marcados.clear);
      return abrirEditor(context, e, sel.single);
    }
    // com entradas e saídas marcadas, só as saídas mudam de categoria (como no PC)
    final tipo = sel.any((l) => l.tipo == 'saida') ? 'saida' : 'entrada';
    final doTipo = sel.where((l) => l.tipo == tipo).toList();
    var cats = await e.banco.categorias(tipo);
    if (!mounted) return;
    int? categoria;
    var freq = -1; // posição em [frequencias]; -1 = não mudar
    var lembrar = false;
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
              builder: (c, set) => AlertDialog(
                scrollable: true,
                title: Text('Editar ${qtd(sel.length, 'lançamento')}'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButtonFormField<int?>(
                    key: ValueKey('$categoria-${cats.length}'),
                    initialValue: categoria,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Categoria', border: OutlineInputBorder()),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('Não mudar')),
                      const DropdownMenuItem<int?>(value: novaCategoria, child: Text('➕  Criar categoria nova')),
                      for (final x in cats) DropdownMenuItem<int?>(value: x.id, child: Text('${x.icone}  ${x.nome}')),
                    ],
                    onChanged: (v) async {
                      if (v != novaCategoria) return set(() => categoria = v);
                      final id = await criarNaHora(c, e.banco, tipo);
                      final novas = await e.banco.categorias(tipo);
                      if (c.mounted) {
                        set(() {
                          cats = novas;
                          categoria = id ?? categoria;
                        });
                      }
                    },
                  ),
                  if (doTipo.length < sel.length)
                    Text('A categoria muda só nas ${qtd(doTipo.length, 'saída')}.',
                        style: Theme.of(c).textTheme.bodySmall),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: freq,
                    isExpanded: true,
                    decoration: InputDecoration(
                        labelText: tipo == 'entrada' ? 'Essa entrada é' : 'Esse gasto é',
                        border: const OutlineInputBorder()),
                    items: [
                      const DropdownMenuItem(value: -1, child: Text('Não mudar')),
                      for (final (i, (_, nome)) in frequencias.indexed) DropdownMenuItem(value: i, child: Text(nome)),
                    ],
                    onChanged: (v) => set(() => freq = v!),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: lembrar,
                    onChanged: (v) => set(() => lembrar = v),
                    title: const Text('Lembrar a categoria nas próximas importações'),
                  ),
                ]),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: categoria == null && freq < 0 ? null : () => Navigator.pop(c, true),
                      child: const Text('Salvar')),
                ],
              ),
            ));
    if (ok != true || !mounted) return;
    if (freq >= 0) await e.banco.definirFixa([for (final l in sel) l.id!], frequencias[freq].$1);
    final nova = categoria;
    if (nova != null) {
      await e.banco.mudarCategoria([for (final l in doTipo) l.id!], nova);
      if (lembrar) {
        for (final d in doTipo.map((l) => l.descricao).toSet()) {
          await e.banco.aprenderRegra(d, nova);
        }
      }
      for (final (d, t, de) in {for (final l in doTipo) (l.descricao, l.tipo, l.categoriaId)}) {
        await e.banco.mudarIguais(d, t, de, nova, aprender: lembrar);
      }
    }
    setState(_marcados.clear);
    e.mudou();
    if (!mounted) return;
    if (nova == null || e.banco.iguaisFeitos.isEmpty) {
      avisar(context, '${qtd(sel.length, 'lançamento')} atualizados.');
    } else {
      avisarIguais(ScaffoldMessenger.of(context), e.banco, e.mudou);
    }
  }

  Future<void> _excluirMarcados(Estado e) async {
    final n = _marcados.length;
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(scrollable: true, 
              title: Text('Excluir ${qtd(n, 'lançamento')}?'),
              content: const Text('Isso não pode ser desfeito.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Excluir')),
              ],
            ));
    if (ok != true) return;
    await e.banco.excluirLancamentos(_marcados.toList());
    setState(_marcados.clear);
    e.mudou();
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final chave = (e.ano, e.mes, _busca, _anoTodo, e.contaId, _categoria?.id);
    if (_futuro == null || chave != _chaveFuturo) {
      _chaveFuturo = chave;
      _futuro = e.banco
          .lancamentos(e.ano, e.mes, busca: _busca, anoTodo: _anoTodo, contaId: e.contaId, categoriaId: _categoria?.id);
    }
    return FutureBuilder<List<Lancamento>>(
      future: _futuro,
      builder: (c, s) {
        final todos = s.data ?? const <Lancamento>[];
        final soSem = e.soSemCategoria.value;
        final doTipo = _tipo == null ? todos : todos.where((l) => l.tipo == _tipo).toList();
        final nSem = doTipo.where(semCategoria).length;
        final lista = soSem ? doTipo.where(semCategoria).toList() : doTipo;
        final nFiltros = [_tipo != null, _anoTodo, _categoria != null, e.contaId != null].where((x) => x).length;
        return Column(children: [
          if (_marcando)
            Material(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(children: [
                  IconButton(
                      tooltip: 'Cancelar', icon: const Icon(Icons.close), onPressed: () => setState(_marcados.clear)),
                  Expanded(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(qtd(_marcados.length, 'marcado')))),
                  IconButton(
                      tooltip: 'Marcar todos',
                      icon: const Icon(Icons.select_all),
                      onPressed: () => setState(() => _marcados.addAll(lista.map((l) => l.id!)))),
                  TextButton.icon(
                      onPressed: () => _editarMarcados(e, lista),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Editar')),
                  IconButton(
                      tooltip: 'Excluir', icon: const Icon(Icons.delete_outline), onPressed: () => _excluirMarcados(e)),
                ]),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SearchBar(
                hintText: 'Buscar descrição, categoria ou pessoa',
                leading: const Icon(Icons.search),
                elevation: const WidgetStatePropertyAll(0),
                onChanged: (t) => setState(() => _busca = t),
              ),
            ),
          // quebra de linha em vez de rolar de lado: com letra grande o último botão ficava escondido
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
            child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilterChip(
                    avatar: const Icon(Icons.tune, size: 18),
                    label: Text(nFiltros > 0 ? 'Filtros ($nFiltros)' : 'Filtros'),
                    selected: nFiltros > 0,
                    showCheckmark: false,
                    onSelected: (_) => _abrirFiltros(e),
                  ),
                  if (nSem > 0 || soSem)
                    FilterChip(
                      label: Text('Sem categoria ($nSem)'),
                      selected: soSem,
                      showCheckmark: false,
                      onSelected: (v) => e.soSemCategoria.value = v,
                    ),
                  if (soSem && nSem > 0)
                    ActionChip(
                      avatar: const Icon(Icons.auto_awesome_motion_outlined, size: 18),
                      label: const Text('Categorizar em grupos'),
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaPendentes()))),
                    ),
                ]),
          ),
          if (soSem && lista.isNotEmpty && !_marcando && _dicaAberta)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
              child: Row(children: [
                Icon(Icons.touch_app_outlined, size: 18, color: Theme.of(context).colorScheme.tertiary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Toque para escolher a categoria. Segure para marcar vários.',
                      style: Theme.of(context).textTheme.bodySmall),
                ),
                IconButton(
                  tooltip: 'Fechar dica',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => _fecharDica(e),
                ),
              ]),
            ),
          Expanded(
              child: noComputador && lista.isNotEmpty && MediaQuery.sizeOf(context).width >= 900
                  ? _tabela(context, e, lista)
                  : _lista(context, e, s.hasData, lista)),
        ]);
      },
    );
  }

  /// No computador a lista vira tabela, com uma coluna para cada informação (como no programa do PC).
  Widget _tabela(BuildContext context, Estado e, List<Lancamento> lista) {
    final cores = Theme.of(context).colorScheme;
    final forte = Theme.of(context).textTheme.labelLarge;
    Widget linha(Widget marca, List<Widget> c, {VoidCallback? aoTocar, Color? fundo}) => Material(
          color: fundo ?? Colors.transparent,
          child: InkWell(
            onTap: aoTocar,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cores.outlineVariant, width: 0.5))),
              child: Row(children: [
                SizedBox(width: 44, child: marca),
                SizedBox(width: 70, child: c[0]),
                Expanded(flex: 5, child: c[1]),
                Expanded(flex: 3, child: c[2]),
                Expanded(flex: 2, child: c[3]),
                SizedBox(width: 130, child: Align(alignment: Alignment.centerRight, child: c[4])),
              ]),
            ),
          ),
        );
    Widget t(String s, [TextStyle? estilo]) =>
        Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo);
    void marcar(Lancamento l) => setState(() => _marcados.contains(l.id) ? _marcados.remove(l.id) : _marcados.add(l.id!));
    return Column(children: [
      linha(
          Checkbox(
              value: _marcados.length == lista.length,
              onChanged: (v) => setState(() {
                    _marcados.clear();
                    if (v == true) _marcados.addAll(lista.map((l) => l.id!));
                  })),
          [for (final n in const ['Data', 'Descrição', 'Categoria', 'Conta', 'Valor']) t(n, forte)],
          fundo: cores.surfaceContainerHigh),
      Expanded(
        child: ListView.builder(
          itemCount: lista.length,
          itemBuilder: (c, i) {
            final l = lista[i];
            return linha(
                Checkbox(value: _marcados.contains(l.id), onChanged: (_) => marcar(l)),
                [
                  t('${l.data.day.toString().padLeft(2, '0')}/${l.data.month.toString().padLeft(2, '0')}'),
                  t(l.descricao),
                  t('${iconeCategoria(l.categoria)} ${l.categoria}'),
                  t(l.conta),
                  t('${l.tipo == 'entrada' ? '+' : '−'}${brl(l.valor)}',
                      TextStyle(color: l.tipo == 'entrada' ? corEntrada(context) : corSaida(context))),
                ],
                aoTocar: () => abrirEditor(context, e, l),
                fundo: _marcados.contains(l.id) ? cores.secondaryContainer : null);
          },
        ),
      ),
    ]);
  }

  Widget _lista(BuildContext context, Estado e, bool carregou, List<Lancamento> lista) {
    if (!carregou) return const Center(child: CircularProgressIndicator());
    if (lista.isEmpty) {
      final filtrado = _busca.isNotEmpty || _tipo != null || _categoria != null || e.contaId != null;
      return ListView(children: [
        if (e.soSemCategoria.value && !filtrado)
          const Vazio('✅', 'Tudo categorizado', 'Nenhum lançamento ficou em "Outras" neste período.')
        else if (filtrado)
          const Vazio('🔎', 'Nada encontrado', 'Tente outra busca ou tire os filtros.')
        else
          Vazio('🧾', 'Nenhum lançamento ${_anoTodo ? 'neste ano' : 'neste mês'}',
                'Toque em "+ Adicionar" para anotar um gasto ou importar o extrato do banco.'),
      ]);
    }
    final soma = lista.where((l) => !l.interna).fold<double>(0, (a, l) => a + l.comSinal);
    final itens = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        // os filtros ligados aparecem aqui, já que os botões deles ficam dentro de "Filtros"
        child: Text(
            [
              if (_tipo != null) _tipo == 'entrada' ? 'Só entradas' : 'Só saídas',
              if (_anoTodo) 'Ano de ${e.ano}',
              if (_categoria != null) '${_categoria!.icone} ${_categoria!.nome}',
              qtd(lista.length, 'lançamento'),
              'saldo ${brl(soma)}',
            ].join(' · '),
            style: Theme.of(context).textTheme.bodySmall),
      ),
    ];
    final porDia = <DateTime, double>{};
    for (final l in lista) {
      if (!l.interna) porDia[l.data] = (porDia[l.data] ?? 0) + l.comSinal;
    }
    final rotulo = Theme.of(context).textTheme.labelLarge;
    DateTime? dia;
    for (final l in lista) {
      if (dia != l.data) {
        dia = l.data;
        final t = porDia[l.data] ?? 0;
        itens.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
          child: Row(children: [
            Expanded(child: Text(diaSemana(l.data), style: rotulo)),
            if (t != 0)
              Text('${t > 0 ? '+' : '−'} ${brl(t.abs())}',
                  style: rotulo?.copyWith(color: Theme.of(context).hintColor, fontWeight: FontWeight.w400)),
          ]),
        ));
      }
      itens.add(_Linha(
        l,
        marcado: _marcados.contains(l.id),
        marcando: _marcando,
        alternar: () => setState(() => _marcados.contains(l.id) ? _marcados.remove(l.id) : _marcados.add(l.id!)),
      ));
    }
    itens.add(const SizedBox(height: 96));
    // monta só as linhas que aparecem na tela
    return ListView.builder(itemCount: itens.length, itemBuilder: (_, i) => itens[i]);
  }
}

/// Chip "Conta" (só aparece com 2 ou mais contas). Filtra Resumo e Lançamentos.
class FiltroConta extends StatelessWidget {
  const FiltroConta(this.e, {super.key, this.naLateral = false});
  final Estado e;

  /// No menu do computador, do mesmo tamanho dos outros itens.
  final bool naLateral;
  @override
  Widget build(BuildContext context) => FutureBuilder<List<Conta>>(
        future: e.banco.contas(),
        builder: (c, s) {
          final contas = s.data ?? const <Conta>[];
          if (contas.length < 2) return const SizedBox.shrink();
          final atual = contas.where((x) => x.id == e.contaId).firstOrNull;
          return PopupMenuButton<int>(
            onSelected: (id) => e.filtrarConta(id == 0 ? null : id),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 0, child: Text('Todas as contas')),
              for (final x in contas) PopupMenuItem(value: x.id, child: Text(x.nome)),
            ],
            child: IgnorePointer(
              child: naLateral
                  ? ListTile(
                      minTileHeight: 52,
                      title: Text('🏦 ${atual?.nome ?? 'Conta'}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: const Icon(Icons.arrow_drop_down),
                      selected: atual != null,
                    )
                  : FilterChip(
                avatar: const Icon(Icons.account_balance_outlined, size: 18),
                label: Text(atual?.nome ?? 'Conta'),
                selected: atual != null,
                onSelected: (_) {},
              ),
            ),
          );
        },
      );
}

class _Linha extends StatelessWidget {
  const _Linha(this.l, {required this.marcado, required this.marcando, required this.alternar});
  final Lancamento l;
  final bool marcado, marcando;
  final VoidCallback alternar;
  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final entrada = l.tipo == 'entrada';
    // PIX e transferência: o nome da pessoa é o que interessa; a descrição do banco vai embaixo
    final temPessoa = (l.forma == 'PIX' || l.forma == 'Transferência') &&
        l.pessoa != null && l.pessoa!.isNotEmpty && l.pessoa != 'Desconhecido';
    final titulo = temPessoa ? l.pessoa! : l.descricao;
    // a categoria vem primeiro: com letra grande, o fim desta linha é cortado
    final detalhes = [
      if (!temPessoa || l.categoria != 'PIX') l.categoria,
      if (temPessoa)
        l.forma == 'PIX'
            ? (entrada ? 'PIX recebido' : 'PIX enviado')
            : (entrada ? 'Transferência recebida' : 'Transferência enviada'),
      if (l.conta.isNotEmpty) l.conta,
    ].join(' · ');
    final tile = ListTile(
      selected: marcado,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      horizontalTitleGap: 10,
      leading: marcando
          ? Checkbox(value: marcado, onChanged: (_) => alternar())
          : CircleAvatar(radius: 18, child: Text(iconeCategoria(l.categoria))),
      // até 2 linhas: em tela estreita com letra grande, 1 linha mostrava só "PAGAME…"
      title: Text(titulo, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(detalhes, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(l.interna ? '⇄ ${brl(l.valor)}' : '${entrada ? '+' : '−'} ${brl(l.valor)}',
          style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: l.interna ? Theme.of(context).hintColor : (entrada ? corEntrada(context) : null))),
      onTap: marcando ? alternar : () => abrirEditor(context, e, l),
      onLongPress: alternar,
    );
    if (marcando) return tile;
    return Dismissible(
      key: ValueKey(l.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Theme.of(context).colorScheme.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete_outline),
      ),
      confirmDismiss: (_) async => await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(scrollable: true, 
                title: const Text('Excluir este lançamento?'),
                content: Text('${l.descricao} · ${brl(l.valor)}'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Excluir')),
                ],
              )),
      onDismissed: (_) async {
        await e.banco.excluirLancamento(l.id!);
        e.mudou();
      },
      child: tile,
    );
  }
}
