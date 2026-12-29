// Lançamentos na tela de computador, como a página do programa do PC: avisos, busca e filtros, totais,
// e a tabela com a categoria trocada na própria linha. A lista é dividida em páginas, sem rolar.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../cores.dart';
import '../estado.dart';
import '../formas.dart';
import '../formato.dart';
import '../regras.dart';
import 'categorias.dart';
import 'como_usar.dart';
import 'comum.dart';
import 'editar.dart';
import 'empresas.dart';
import 'inicio_computador.dart';
import 'lancamentos.dart';
import 'painel.dart';
import 'tabela.dart';

const _diasSemana = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];

class _Filtro {
  bool anoTodo = false, todosMeses = false;
  final categorias = <String>{};
  String? forma;
  int get ligados => [anoTodo, todosMeses, categorias.isNotEmpty, forma != null].where((x) => x).length;
}

class _Dados {
  late List<Lancamento> lancs;
  late List<Categoria> categorias;
  late int transferencias, nomes, empresas, contas;
  late List<ItemSalvo> itensFatura;
}

class LancamentosComputador extends StatefulWidget {
  const LancamentosComputador({super.key, required this.irPara});
  final void Function(String) irPara;
  @override
  State<LancamentosComputador> createState() => _LancamentosComputadorState();
}

class _LancamentosComputadorState extends State<LancamentosComputador> {
  String _busca = '';
  String? _tipo;
  final _filtro = _Filtro();
  final _marcados = <int>{};
  int _pagina = 0;
  Ordem _ordem = const Ordem();
  Future<_Dados>? _futuro;
  Object? _chave;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final e = EstadoScope.of(context);
    _futuro = null;
    final pedido = e.categoriaPedida; // o "Ver" do Início
    if (pedido != null) {
      e.categoriaPedida = null;
      _filtro.categorias
        ..clear()
        ..add(pedido);
    }
  }

  Future<_Dados> _carregar(Estado e) async {
    final b = e.banco;
    final d = _Dados();
    final (ini, fim) = _filtro.todosMeses && _busca.trim().isNotEmpty
        ? (DateTime(2000), DateTime(2100))
        : _filtro.anoTodo
            ? (DateTime(e.ano), DateTime(e.ano + 1))
            : (DateTime(e.ano, e.mes), DateTime(e.ano, e.mes + 1));
    d.lancs = (await b.lancamentosEntre(ini, fim, contaId: e.contaId)).reversed.toList();
    d.categorias = await b.categorias();
    d.transferencias = (await b.transferenciasEntreContas()).length;
    d.nomes = (await b.nomesParecidos()).$2.length;
    d.empresas =
        await b.config('empresas_dispensado') != null ? 0 : (await b.reconhecerEmpresas()).length;
    d.contas = (await b.contas()).length;
    d.itensFatura = e.contaId != null || _filtro.anoTodo || _filtro.todosMeses
        ? const []
        : await b.itensFaturasDoMes(e.ano, e.mes);
    return d;
  }

  String _forma(Lancamento l) => l.forma ?? classificarForma(l.descricao).$1;

  List<Lancamento> _filtrar(List<Lancamento> lancs) {
    final palavras = normalizar(_busca).split(' ').where((p) => p.isNotEmpty).toList();
    return [
      for (final l in lancs)
        if ((_tipo == null || l.tipo == _tipo) &&
            (_filtro.categorias.isEmpty || _filtro.categorias.contains(l.categoria)) &&
            (_filtro.forma == null || _forma(l) == _filtro.forma) &&
            palavras.every((p) => normalizar('${l.descricao} ${l.pessoa ?? ''} ${l.categoria}').contains(p)))
          l
    ];
  }

  void _mudou(VoidCallback f) => setState(() {
        f();
        _pagina = 0;
        _marcados.clear();
        _futuro = null;
      });

  Future<void> _maisFiltros(Estado e, _Dados d) async {
    final contas = await e.banco.contas();
    if (!mounted) return;
    final nomes = {for (final c in d.categorias) c.nome}.toList()..sort();
    final formas = {for (final l in d.lancs) _forma(l)}.toList()..sort();
    await abrirPainel<void>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        void mudar(VoidCallback f) {
          _mudou(f);
          set(() {});
        }

        final titulo = Theme.of(c).textTheme.labelLarge;
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Mais filtros', style: Theme.of(c).textTheme.titleLarge),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Row(children: [
                  Text('Ver ${e.ano} inteiro'),
                  const SizedBox(width: 6),
                  const Interrogacao('Desligado: só o mês escolhido na barra lateral.'),
                ]),
                value: _filtro.anoTodo,
                onChanged: (v) => mudar(() => _filtro.anoTodo = v)),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Buscar em todos os meses'),
                subtitle: const Text('Vale quando há algo escrito na busca'),
                value: _filtro.todosMeses,
                onChanged: (v) => mudar(() => _filtro.todosMeses = v)),
            Text('Categorias (nenhuma marcada = todas)', style: titulo),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final n in nomes)
                FilterChip(
                    label: Text('${iconeCategoria(n)} $n'),
                    selected: _filtro.categorias.contains(n),
                    onSelected: (v) => mudar(() => v ? _filtro.categorias.add(n) : _filtro.categorias.remove(n))),
            ]),
            const SizedBox(height: 10),
            Text('Tipo de transação', style: titulo),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final f in <String?>[null, ...formas])
                ChoiceChip(
                    label: Text(f ?? 'Todas'),
                    selected: _filtro.forma == f,
                    onSelected: (_) => mudar(() => _filtro.forma = f)),
            ]),
            if (contas.length > 1) ...[
              const SizedBox(height: 10),
              Text('Conta', style: titulo),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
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
            const SizedBox(height: 12),
            Row(children: [
              TextButton(
                  onPressed: () => mudar(() {
                        _filtro
                          ..anoTodo = false
                          ..todosMeses = false
                          ..forma = null
                          ..categorias.clear();
                        e.filtrarConta(null);
                      }),
                  child: const Text('Limpar')),
              const Spacer(),
              FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Ver lista')),
            ]),
          ]),
        );
      }),
    );
  }

  /// Pares saída/entrada de mesmo valor entre contas diferentes, para confirmar ou recusar ali mesmo.
  Future<void> _transferencias(Estado e) async {
    var pares = await e.banco.transferenciasEntreContas();
    if (!mounted || pares.isEmpty) return;
    await abrirPainel<void>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final t = Theme.of(c).textTheme;
        final mostra = pares.take(4).toList(); // os outros aparecem conforme estes saem
        Future<void> resolver(Future<void> Function() f) async {
          await f();
          pares = await e.banco.transferenciasEntreContas();
          e.mudou();
          if (!c.mounted) return;
          if (pares.isEmpty) {
            Navigator.pop(c);
          } else {
            set(() {});
          }
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('🔁 ${qtd(pares.length, 'possível transferência')} entre as suas contas', style: t.titleLarge),
            const SizedBox(height: 4),
            Text(
                'O mesmo valor saiu de uma conta e entrou em outra sua em até 2 dias. Se for você mudando dinheiro '
                'de lugar, confirme: assim ele não conta como gasto nem como ganho.',
                style: t.bodySmall),
            for (final p in mostra) ...[
              const Divider(height: 14),
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                        '${brl(p.saida.valor)} em ${dataCurta(p.saida.data)} · saiu de ${p.saida.conta} → '
                        'entrou em ${p.entrada.conta}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${p.saida.descricao} · ${p.entrada.descricao}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                  ]),
                ),
                const SizedBox(width: 8),
                Column(children: [
                  FilledButton(
                      onPressed: () => resolver(() => e.banco.confirmarTransferencia(p)),
                      child: const Text('É transferência')),
                  TextButton(
                      onPressed: () => resolver(() => e.banco.descartarTransferencia(p)), child: const Text('Não é')),
                ]),
              ]),
            ],
            const SizedBox(height: 10),
            Row(children: [
              if (mostra.length > 1)
                TextButton(
                    onPressed: () => resolver(() async {
                          for (final p in mostra) {
                            await e.banco.confirmarTransferencia(p);
                          }
                        }),
                    child: Text('Confirmar as ${mostra.length} como transferência')),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar')),
            ]),
          ]),
        );
      }),
    );
    if (mounted) _mudou(() {});
  }

  /// Troca a categoria de uma linha (e dos iguais), como na edição.
  Future<void> _trocarCategoria(Estado e, Lancamento l) async {
    var cats = await e.banco.categorias(l.tipo);
    if (!mounted) return;
    final r = await abrirPainel<int>(
      context: context,
      builder: (c) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Categoria', style: Theme.of(c).textTheme.titleLarge),
          Text(l.descricao, style: Theme.of(c).textTheme.bodySmall),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ActionChip(label: const Text('➕ Criar categoria nova'), onPressed: () => Navigator.pop(c, -1)),
            for (final cat in cats)
              ChoiceChip(
                  label: Text('${cat.icone} ${cat.nome}'),
                  selected: cat.id == l.categoriaId,
                  onSelected: (_) => Navigator.pop(c, cat.id)),
          ]),
        ]),
      ),
    );
    var nova = r;
    if (nova == -1 && mounted) nova = await criarNaHora(context, e.banco, l.tipo);
    if (nova == null || nova == l.categoriaId || !mounted) return;
    final barra = ScaffoldMessenger.of(context);
    await e.banco.mudarCategoria([l.id!], nova);
    await e.banco.aprenderRegra(l.descricao, nova);
    await e.banco.mudarIguais(l.descricao, l.tipo, l.categoriaId, nova);
    final iguais = e.banco.iguaisFeitos.isNotEmpty;
    e.mudou();
    if (iguais) {
      avisarIguais(barra, e.banco, e.mudou);
    } else {
      barra.showSnackBar(SnackBar(content: Text('${l.descricao}: categoria trocada.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final chave = (e.ano, e.mes, e.contaId);
    if (chave != _chave) {
      _chave = chave;
      _futuro = null;
      _pagina = 0;
      _marcados.clear();
    }
    _futuro ??= _carregar(e);
    return FutureBuilder<_Dados>(
      future: _futuro,
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return _conteudo(context, e, s.data!);
      },
    );
  }

  Widget _conteudo(BuildContext context, Estado e, _Dados d) {
    final t = Theme.of(context).textTheme;
    final cores = Theme.of(context).colorScheme;
    final lista = _filtrar(d.lancs);
    _marcados.retainAll(lista.map((l) => l.id!));
    final contam = lista.where((l) => !l.interna);
    final entradas = contam.where((l) => l.tipo == 'entrada').fold<double>(0, (a, l) => a + l.valor);
    final saidas = contam.where((l) => l.tipo == 'saida').fold<double>(0, (a, l) => a + l.valor);
    final outras = lista.where(semCategoria).length;
    final fora = _tipo != 'entrada' && _busca.trim().isEmpty && _filtro.forma == null
        ? d.itensFatura.where((i) => _filtro.categorias.isEmpty || _filtro.categorias.contains(i.categoria)).toList()
        : const <ItemSalvo>[];
    final avisos = <Widget>[
      if (d.transferencias > 0)
        AvisoTopo('🔁 ${qtd(d.transferencias, 'possível transferência')} entre as suas contas.', 'Conferir',
            () => _transferencias(e)),
      if (d.nomes > 0)
        AvisoTopo('🏪 ${d.nomes} par(es) de nomes parecidos esperam sua resposta.', 'Revisar nomes',
            () => widget.irPara('nomes')),
      if (d.empresas > 0)
        AvisoTopo('🏢 Reconheci ${qtd(d.empresas, 'gasto')} que estavam em Outras ou PIX.', 'Ver', () async {
          await Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaEmpresas())));
          if (mounted) _mudou(() {});
        }),
    ];
    TextStyle valor(Color c) => TextStyle(color: c, fontWeight: FontWeight.w700);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (e.contaId != null)
          Text('🏦 Mostrando só uma conta. Para ver tudo, escolha Todas as contas no menu.', style: t.bodySmall),
        if (avisos.isNotEmpty) ...[
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, a) in avisos.indexed) ...[if (i > 0) const SizedBox(width: 10), a],
            ]),
          ),
          const SizedBox(height: 8),
        ],
        Row(children: [
          Expanded(
            child: TextFormField(
              initialValue: _busca,
              onChanged: (v) => _mudou(() => _busca = v),
              decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Buscar descrição, pessoa ou categoria',
                  border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(width: 10),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: '', label: Text('Todos')),
              ButtonSegment(value: 'entrada', label: Text('Entradas')),
              ButtonSegment(value: 'saida', label: Text('Saídas')),
            ],
            selected: {_tipo ?? ''},
            onSelectionChanged: (v) => _mudou(() => _tipo = v.first.isEmpty ? null : v.first),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
              onPressed: () => _maisFiltros(e, d),
              icon: const Icon(Icons.tune),
              label: Text(_filtro.ligados > 0 ? 'Mais filtros (${_filtro.ligados})' : 'Mais filtros')),
        ]),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(children: [
              Expanded(
                child: Text.rich(TextSpan(children: [
                  const TextSpan(text: 'Entradas '),
                  TextSpan(text: brl(entradas), style: valor(corEntrada(context))),
                  const TextSpan(text: '   ·   Saídas '),
                  TextSpan(text: brl(saidas), style: valor(corSaida(context))),
                  const TextSpan(text: '   ·   Saldo '),
                  TextSpan(text: brl(entradas - saidas), style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: '   ·   ${qtd(lista.length, 'lançamento')}'),
                ])),
              ),
              if (outras > 0)
                TextButton(
                    onPressed: () => widget.irPara('categorizar'),
                    child: Text('🔸 $outras em Outras · Categorizar')),
            ]),
          ),
        ),
        if (_filtro.categorias.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(children: [
              Text('Mostrando só: ${_filtro.categorias.map((n) => '${iconeCategoria(n)} $n').join(', ')}',
                  style: t.bodySmall),
              TextButton(
                  onPressed: () => _mudou(_filtro.categorias.clear), child: const Text('Ver todas as categorias')),
            ]),
          ),
        const SizedBox(height: 6),
        if (lista.isEmpty)
          Expanded(
              child: Center(
                  child: Text(
                      d.lancs.isEmpty
                          ? 'Nenhum lançamento neste período. Troque o mês no menu ou importe o extrato.'
                          : 'Nada encontrado com esses filtros. Apague a busca ou tire algum filtro.',
                      style: t.bodyLarge)))
        else ...[
          SizedBox(
            height: 44,
            child: Row(children: [
              FilledButton.icon(
                  onPressed: _marcados.isEmpty
                      ? null
                      : () async {
                          final sel = lista.where((l) => _marcados.contains(l.id)).toList();
                          if (sel.length == 1) {
                            await abrirEditor(context, e, sel.single);
                            if (mounted) setState(_marcados.clear);
                          } else if (await editarVarios(context, e, sel) && mounted) {
                            setState(_marcados.clear);
                          }
                        },
                  style: FilledButton.styleFrom(
                      disabledBackgroundColor: cores.primary.withValues(alpha: .28),
                      disabledForegroundColor: cores.onSurface.withValues(alpha: .75)),
                  icon: const Text('✏️'),
                  label: Text(_marcados.length > 1 ? 'Editar (${_marcados.length})' : 'Editar')),
              const SizedBox(width: 12),
              if (_marcados.isEmpty)
                Text('Marque na coluna ✔ para editar ou excluir.', style: t.bodySmall)
              else ...[
                Text(
                    '${qtd(_marcados.length, 'marcado')} · ${brl(lista.where((l) => _marcados.contains(l.id)).fold<double>(0, (a, l) => a - l.comSinal).abs())}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                TextButton(onPressed: () => setState(_marcados.clear), child: const Text('Desmarcar')),
                TextButton.icon(
                    onPressed: () async {
                      if (await excluirVarios(context, e, _marcados.toList()) && mounted) setState(_marcados.clear);
                    },
                    icon: const Text('🗑️'),
                    label: const Text('Excluir')),
              ],
              const Spacer(),
              Text('Marcar todos os ${lista.length}'),
              Switch(
                  value: _marcados.length == lista.length,
                  onChanged: (v) => setState(() {
                        _marcados.clear();
                        if (v) _marcados.addAll(lista.map((l) => l.id!));
                      })),
            ]),
          ),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                  border: Border.all(color: cores.outlineVariant), borderRadius: BorderRadius.circular(10)),
              clipBehavior: Clip.antiAlias,
              child: _tabela(context, e, lista, d.contas >= 2 && e.contaId == null, cores),
            ),
          ),
        ],
        if (fora.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
                '💳 Fora desta lista: ${brl(fora.fold<double>(0, (a, i) => a + i.valor))} em ${fora.length} '
                'compra(s) do cartão, que vêm da fatura. Elas entram nos totais no lugar do pagamento da fatura.',
                style: t.bodySmall),
          ),
      ]),
    );
  }

  Comparable<Object> Function(Lancamento)? get _chaveOrdem => switch (_ordem.coluna) {
        1 => (l) => l.data,
        2 => (l) => normalizar(l.descricao),
        3 => (l) => l.comSinal,
        4 => (l) => normalizar(l.categoria),
        5 => (l) => normalizar(l.conta),
        _ => null,
      };

  Widget _tabela(BuildContext context, Estado e, List<Lancamento> filtrada, bool comConta, ColorScheme cores) {
    final lista = _ordem.aplicar(filtrada, _chaveOrdem);
    const altura = 36.0, barra = 40.0;
    return LayoutBuilder(builder: (context, lim) {
      // quantas linhas cabem; o resto fica nas outras páginas
      var cabem = ((lim.maxHeight - altura - 2) / altura).floor();
      if (lista.length > cabem) cabem = ((lim.maxHeight - altura - barra - 2) / altura).floor();
      if (cabem < 1) cabem = 1;
      final paginas = (lista.length / cabem).ceil();
      final atual = _pagina < paginas ? _pagina : paginas - 1;
      final daPagina = lista.skip(atual * cabem).take(cabem).toList();

      Widget linha(Widget marca, List<Widget> c, {VoidCallback? aoTocar, Color? fundo}) => Material(
            color: fundo ?? Colors.transparent,
            child: InkWell(
              onTap: aoTocar,
              child: Container(
                height: altura,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cores.outlineVariant, width: .5))),
                child: Row(children: [
                  SizedBox(width: 44, child: marca),
                  SizedBox(width: 92, child: c[0]),
                  Expanded(flex: 5, child: c[1]),
                  SizedBox(width: 130, child: Align(alignment: Alignment.centerRight, child: c[2])),
                  const SizedBox(width: 24),
                  Expanded(flex: 3, child: c[3]),
                  if (comConta) Expanded(flex: 2, child: c[4]),
                ]),
              ),
            ),
          );
      Widget txt(String s, [TextStyle? estilo]) => Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo);
      String data(DateTime x) {
        final dm = '${x.day.toString().padLeft(2, '0')}/${x.month.toString().padLeft(2, '0')}';
        final variosAnos = filtrada.first.data.year != filtrada.last.data.year;
        return variosAnos ? '$dm/${x.year}' : '${_diasSemana[x.weekday - 1]} $dm';
      }

      return Column(children: [
        linha(
            const Tooltip(message: 'Marque e clique em ✏️ Editar, acima.', child: Center(child: Text('✔'))),
            [
              for (final (i, n) in const ['Data', 'Descrição', 'Valor', 'Categoria', 'Conta'].indexed)
                Align(
                  alignment: i == 2 ? Alignment.centerRight : Alignment.centerLeft,
                  child: TituloOrdenavel(n, i + 1, _ordem, (o) => setState(() {
                        _ordem = o;
                        _pagina = 0;
                      })),
                )
            ],
            fundo: cores.surfaceContainerHigh),
        for (final l in daPagina)
          linha(
              Checkbox(
                  value: _marcados.contains(l.id),
                  onChanged: (v) => setState(() => v! ? _marcados.add(l.id!) : _marcados.remove(l.id))),
              [
                txt(data(l.data)),
                txt(l.descricao),
                txt('${l.tipo == 'entrada' ? '' : '−'}${brl(l.valor)}',
                    TextStyle(
                        fontWeight: FontWeight.w600,
                        color: l.tipo == 'entrada' ? corEntrada(context) : corSaida(context))),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Tooltip(
                    message: 'Clique para trocar',
                    child: InkWell(
                      onTap: () => _trocarCategoria(e, l),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Flexible(child: txt('${iconeCategoria(l.categoria)} ${l.categoria}')),
                          Icon(Icons.arrow_drop_down, size: 18, color: cores.onSurfaceVariant),
                        ]),
                      ),
                    ),
                  ),
                ),
                txt(l.conta),
              ],
              aoTocar: () => abrirEditor(context, e, l),
              fundo: _marcados.contains(l.id) ? cores.secondaryContainer : null),
        if (paginas > 1) ...[
          const Spacer(),
          SizedBox(
            height: barra,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              OutlinedButton.icon(
                  onPressed: atual > 0 ? () => setState(() => _pagina = atual - 1) : null,
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('Anterior')),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('Página ${atual + 1} de $paginas')),
              OutlinedButton.icon(
                  onPressed: atual < paginas - 1 ? () => setState(() => _pagina = atual + 1) : null,
                  icon: const Icon(Icons.chevron_right),
                  iconAlignment: IconAlignment.end,
                  label: const Text('Próxima')),
            ]),
          ),
        ],
      ]);
    });
  }
}
