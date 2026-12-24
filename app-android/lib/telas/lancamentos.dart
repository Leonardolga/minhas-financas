import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../regras.dart';
import 'categorias.dart' show criarNaHora, criarNaLista, novaCategoria;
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
  final _marcados = <int>{};

  bool get _marcando => _marcados.isNotEmpty;
  Estado? _e;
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final e = EstadoScope.of(context);
    if (!identical(e, _e)) {
      _e?.soSemCategoria.removeListener(_semCatMudou);
      _e = e..soSemCategoria.addListener(_semCatMudou);
      _carregarDica(e);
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
    final r = await showModalBottomSheet<Object>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (c) => DraggableScrollableSheet(
              expand: false,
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

  Future<void> _trocarCategoria(Estado e, List<Lancamento> lista) async {
    final sel = lista.where((l) => _marcados.contains(l.id)).toList();
    final tipos = sel.map((l) => l.tipo).toSet();
    if (tipos.length > 1) {
      return avisar(context, 'Marque só saídas ou só entradas para trocar a categoria juntas.');
    }
    final cats = await e.banco.categorias(tipos.single);
    if (!mounted) return;
    var lembrar = false;
    var escolhida = await showModalBottomSheet<Categoria>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (c) => StatefulBuilder(
              builder: (c, set) => DraggableScrollableSheet(
                expand: false,
                initialChildSize: 0.75,
                builder: (c, sc) => ListView(controller: sc, children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Nova categoria para ${qtd(sel.length, 'lançamento')}',
                        style: Theme.of(c).textTheme.titleMedium),
                  ),
                  SwitchListTile(
                    value: lembrar,
                    onChanged: (v) => set(() => lembrar = v),
                    title: const Text('Lembrar para as próximas importações'),
                    subtitle: const Text('As mesmas descrições já vêm nesta categoria.'),
                  ),
                  const Divider(),
                  criarNaLista(c, const Categoria(novaCategoria, '', '')),
                  for (final cat in cats)
                    ListTile(
                      leading: Text(cat.icone, style: const TextStyle(fontSize: 22)),
                      title: Text(cat.nome),
                      onTap: () => Navigator.pop(c, cat),
                    ),
                ]),
              ),
            ));
    if (escolhida == null || !mounted) return;
    if (escolhida.id == novaCategoria) {
      final tipo = sel.first.tipo;
      final id = await criarNaHora(context, e.banco, tipo);
      if (id == null) return;
      escolhida = (await e.banco.categorias(tipo)).firstWhere((c) => c.id == id);
    }
    await e.banco.mudarCategoria(sel.map((l) => l.id!).toList(), escolhida.id);
    if (lembrar) {
      for (final d in sel.map((l) => l.descricao).toSet()) {
        await e.banco.aprenderRegra(d, escolhida.id);
      }
    }
    for (final (d, t, de) in {for (final l in sel) (l.descricao, l.tipo, l.categoriaId)}) {
      await e.banco.mudarIguais(d, t, de, escolhida.id, aprender: lembrar);
    }
    setState(_marcados.clear);
    e.mudou();
    if (!mounted) return;
    if (e.banco.iguaisFeitos.isEmpty) {
      avisar(context, '${qtd(sel.length, 'lançamento')} agora em ${escolhida.nome}.');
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
    final futuro = e.banco
        .lancamentos(e.ano, e.mes, busca: _busca, anoTodo: _anoTodo, contaId: e.contaId, categoriaId: _categoria?.id);
    return FutureBuilder<List<Lancamento>>(
      future: futuro,
      builder: (c, s) {
        final todos = s.data ?? const <Lancamento>[];
        final soSem = e.soSemCategoria.value;
        final nSem = todos.where(semCategoria).length;
        final lista = soSem ? todos.where(semCategoria).toList() : todos;
        return Column(children: [
          if (_marcando)
            Material(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(children: [
                  IconButton(
                      tooltip: 'Cancelar', icon: const Icon(Icons.close), onPressed: () => setState(_marcados.clear)),
                  Expanded(child: Text(qtd(_marcados.length, 'marcado'))),
                  IconButton(
                      tooltip: 'Marcar todos',
                      icon: const Icon(Icons.select_all),
                      onPressed: () => setState(() => _marcados.addAll(lista.map((l) => l.id!)))),
                  TextButton.icon(
                      onPressed: () => _trocarCategoria(e, lista),
                      icon: const Icon(Icons.label_outline),
                      label: const Text('Categoria')),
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
          SizedBox(
            height: 52,
            child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                children: [
                  if (nSem > 0 || soSem) ...[
                    FilterChip(
                      avatar: soSem ? null : const Icon(Icons.label_off_outlined, size: 18),
                      label: Text('Sem categoria ($nSem)'),
                      selected: soSem,
                      onSelected: (v) => e.soSemCategoria.value = v,
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(Icons.auto_awesome_motion_outlined, size: 18),
                      label: const Text('Categorizar em grupos'),
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaPendentes()))),
                    ),
                    const SizedBox(width: 8),
                  ],
                  FilterChip(
                    label: Text(_anoTodo ? 'Ano de ${e.ano}' : 'Ano inteiro'),
                    selected: _anoTodo,
                    onSelected: (v) => setState(() => _anoTodo = v),
                  ),
                  const SizedBox(width: 8),
                  InputChip(
                    label: Text(_categoria == null ? 'Categoria' : '${_categoria!.icone} ${_categoria!.nome}'),
                    selected: _categoria != null,
                    onPressed: () => _escolherCategoriaFiltro(e),
                    onDeleted: _categoria == null ? null : () => setState(() => _categoria = null),
                  ),
                  const SizedBox(width: 8),
                  FiltroConta(e),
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
          Expanded(child: _lista(context, e, s.hasData, lista)),
        ]);
      },
    );
  }

  Widget _lista(BuildContext context, Estado e, bool carregou, List<Lancamento> lista) {
    if (!carregou) return const Center(child: CircularProgressIndicator());
    if (lista.isEmpty) {
      final filtrado = _busca.isNotEmpty || _categoria != null || e.contaId != null;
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
        child: Text('${qtd(lista.length, 'lançamento')} · saldo ${brl(soma)}',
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
    return ListView(children: itens);
  }
}

/// Chip "Conta" (só aparece com 2 ou mais contas). Filtra Resumo e Lançamentos.
class FiltroConta extends StatelessWidget {
  const FiltroConta(this.e, {super.key});
  final Estado e;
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
              child: FilterChip(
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
    final detalhes = [
      if (temPessoa)
        l.forma == 'PIX'
            ? (entrada ? 'PIX recebido' : 'PIX enviado')
            : (entrada ? 'Transferência recebida' : 'Transferência enviada'),
      if (!temPessoa || l.categoria != 'PIX') l.categoria,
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
