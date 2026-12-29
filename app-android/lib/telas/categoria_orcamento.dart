// A janela de uma categoria do orçamento (janela_categoria_orc do app.py): o valor do mês e o que entrou nela,
// com mover, adicionar e apagar o que foi anotado à mão.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../plataforma.dart';
import 'categorias.dart' show criarNaHora;
import 'comum.dart';
import 'dobro.dart';

const ajudaDaCategoria = [
  'Tudo o que entrou nesta categoria no mês escolhido, e quanto você quer gastar nela.',
  'Orçamento: digite o valor e toque em Salvar. "Em diante" vale para este mês e os próximos; "Só este mês" muda '
      'só ele. Os meses anteriores não mudam. Deixe 0 para tirar o orçamento.',
  'Origem: Extrato veio do banco, Cartão é uma compra da fatura, À mão foi você que anotou.',
  'Mover: escolha a categoria certa. "Todos iguais" leva junto os de mesmo nome, também de outros meses.',
  'Adicionar: primeiro procure se o gasto já está no programa, em outra categoria, e toque em Trazer. Só anote um '
      'novo se não achar, para não contar duas vezes.',
  'Apagar (🗑️): aparece só no que foi anotado à mão. O que veio do banco ou do cartão só muda de categoria.',
  'O que você muda aqui vale no programa todo: Início, gráficos, previsão e relatório.',
];

Future<void> abrirCategoriaDoOrcamento(BuildContext context, Categoria c) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TelaCategoriaOrcamento(c)));

class TelaCategoriaOrcamento extends StatefulWidget {
  const TelaCategoriaOrcamento(this.categoria, {super.key});
  final Categoria categoria;
  @override
  State<TelaCategoriaOrcamento> createState() => _Estado();
}

class _Estado extends State<TelaCategoriaOrcamento> {
  final _valor = TextEditingController(), _busca = TextEditingController();
  bool _soEste = false, _preencheu = false;
  String _ordem = 'data';
  bool _desce = false;
  int _pagina = 0;

  Categoria get cat => widget.categoria;

  @override
  void dispose() {
    _valor.dispose();
    _busca.dispose();
    super.dispose();
  }

  Future<(List<GastoDoMes>, double)> _carregar(Estado e) async => (
        [for (final g in await e.banco.gastosDoMes(e.ano, e.mes)) if (g.categoriaId == cat.id) g],
        (await e.banco.valoresDoOrcamento('${e.ano}-${'${e.mes}'.padLeft(2, '0')}'))[cat.id] ?? 0.0,
      );

  void _ajuda() => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: const Text('Como usar'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final d in ajudaDaCategoria) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('•  $d')),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Entendi'))],
        ),
      );

  Future<void> _salvar(Estado e) async {
    final v = _valor.text.trim().isEmpty ? 0.0 : lerValor(_valor.text);
    if (v == null || v < 0) return avisar(context, 'Escreva um valor, como 500.');
    await e.banco.definirOrcamento(cat.id, v, ano: e.ano, mes: e.mes, soEste: _soEste);
    e.mudou();
    if (mounted) avisar(context, 'Orçamento salvo.');
  }

  Future<void> _apagar(Estado e, GastoDoMes g) async {
    final sim = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              scrollable: true,
              title: const Text('🗑️ Apagar este gasto?'),
              content: Text('${g.descricao} · ${dataCurta(g.data)} · ${brl(g.valor)}\n\nEle sai do saldo, do Início e '
                  'dos gráficos. Não dá para desfazer.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Apagar')),
              ],
            ));
    if (sim != true) return;
    await e.banco.excluirLancamento(g.id);
    e.mudou();
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final mes = meses[e.mes - 1].toLowerCase();
    return Scaffold(
      appBar: AppBar(
        title: FittedBox(fit: BoxFit.scaleDown, child: Text('${cat.icone} ${cat.nome}')),
        actions: [IconButton(icon: const Icon(Icons.help_outline), tooltip: 'Como usar', onPressed: _ajuda)],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: FutureBuilder(
            future: _carregar(e),
            builder: (context, s) {
              if (!s.hasData) return const Center(child: CircularProgressIndicator());
              final (itens, limite) = s.data!;
              if (!_preencheu) {
                _preencheu = true;
                _valor.text = limite > 0 ? brl(limite).replaceAll('R\$', '').trim() : '';
              }
              final gasto = itens.fold<double>(0, (a, g) => a + g.valor);
              final termo = normalizar(_busca.text);
              final vistos = [for (final g in itens) if (normalizar(g.descricao).contains(termo)) g];
              int comparar(GastoDoMes a, GastoDoMes b) => switch (_ordem) {
                    'descricao' => a.descricao.toLowerCase().compareTo(b.descricao.toLowerCase()),
                    'valor' => a.valor.compareTo(b.valor),
                    _ => a.data.compareTo(b.data),
                  };
              vistos.sort((a, b) => _desce ? comparar(b, a) : comparar(a, b));
              return LayoutBuilder(builder: (context, tam) {
                // no computador nada rola: cabem tantas linhas quanto a altura deixar, o resto vai por páginas
                final por = noComputador ? ((tam.maxHeight - 330) / 64).floor().clamp(3, 20) : 20;
                final paginas = vistos.isEmpty ? 1 : (vistos.length - 1) ~/ por + 1;
                final pagina = _pagina.clamp(0, paginas - 1);
                final filhos = <Widget>[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(children: [
                        Text('Orçamento · ${mesAno(e.ano, e.mes)}', style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 8),
                        Row(children: [
                          Expanded(
                            child: TextField(
                              controller: _valor,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              textAlign: TextAlign.center,
                              decoration: const InputDecoration(
                                  isDense: true, prefixText: 'R\$ ', border: OutlineInputBorder()),
                              onSubmitted: (_) => _salvar(e),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(onPressed: () => _salvar(e), child: const Text('Salvar')),
                        ]),
                        const SizedBox(height: 8),
                        SegmentedButton<bool>(
                          segments: [
                            const ButtonSegment(value: false, label: Text('Em diante')),
                            const ButtonSegment(value: true, label: Text('Só este mês')),
                          ],
                          selected: {_soEste},
                          showSelectedIcon: false,
                          onSelectionChanged: (v) => setState(() => _soEste = v.first),
                        ),
                        const SizedBox(height: 10),
                        if (limite > 0) BarraUso(gasto / limite),
                        const SizedBox(height: 4),
                        Text(limite <= 0
                            ? '${brl(gasto)} gastos · sem orçamento'
                            : '${brl(gasto)} de ${brl(limite)} · '
                                '${gasto > limite ? 'passou ${brl(gasto - limite)}' : 'sobram ${brl(limite - gasto)}'}'),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...() {
                    final busca = TextField(
                      controller: _busca,
                      decoration: const InputDecoration(
                          isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Procurar',
                          border: OutlineInputBorder()),
                      onChanged: (_) => setState(() => _pagina = 0),
                    );
                    final botao = FilledButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Adicionar gasto'),
                        onPressed: () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => _Adicionar(cat))));
                    return tam.maxWidth < 600
                        ? [botao, const SizedBox(height: 6), busca]
                        : [
                            Row(children: [Expanded(child: busca), const SizedBox(width: 8), botao])
                          ];
                  }(),
                  Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
                    for (final (campo, nome) in const [('data', 'Data'), ('descricao', 'Descrição'), ('valor', 'Valor')])
                      TextButton.icon(
                        iconAlignment: IconAlignment.end,
                        icon: _ordem == campo
                            ? Icon(_desce ? Icons.arrow_downward : Icons.arrow_upward, size: 16)
                            : const SizedBox.shrink(),
                        onPressed: () => setState(() {
                          _desce = _ordem == campo ? !_desce : false;
                          _ordem = campo;
                          _pagina = 0;
                        }),
                        label: Text(nome),
                      ),
                  ]),
                  if (vistos.isEmpty)
                    Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(itens.isEmpty ? 'Nenhum gasto nesta categoria em $mes.' : 'Nada encontrado.',
                            textAlign: TextAlign.center)),
                  for (final g in vistos.skip(pagina * por).take(por))
                    Card(
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      child: ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.only(left: 12),
                        title: Text(g.descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${dataCurta(g.data)} · ${g.origem}\n${brl(g.valor)}'),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          TextButton(
                              onPressed: () => Navigator.of(context)
                                  .push(MaterialPageRoute<void>(builder: (_) => _Mover(g))),
                              child: const Text('↪ Mover')),
                          if (g.podeApagar)
                            IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: 'Apagar (anotado à mão)',
                                onPressed: () => _apagar(e, g)),
                        ]),
                      ),
                    ),
                  if (paginas > 1)
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      IconButton(
                          icon: const Icon(Icons.chevron_left),
                          tooltip: 'Página anterior',
                          onPressed: pagina == 0 ? null : () => setState(() => _pagina = pagina - 1)),
                      Text('Página ${pagina + 1} de $paginas'),
                      IconButton(
                          icon: const Icon(Icons.chevron_right),
                          tooltip: 'Próxima página',
                          onPressed: pagina >= paginas - 1 ? null : () => setState(() => _pagina = pagina + 1)),
                    ]),
                ];
                return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: filhos);
              });
            },
          ),
        ),
      ),
    );
  }
}

/// Escolher a categoria certa. [para]: já escolhida (veio do "Trazer").
class _Mover extends StatefulWidget {
  const _Mover(this.g, {this.para});
  final GastoDoMes g;
  final Categoria? para;
  @override
  State<_Mover> createState() => _MoverEstado();
}

class _MoverEstado extends State<_Mover> {
  int? _para;
  bool _todos = true;

  @override
  void initState() {
    super.initState();
    _para = widget.para?.id;
  }

  Future<(List<Categoria>, int, Set<String>)> _carregar(Banco b) async => (
        [for (final c in await b.categorias('saida')) if (!c.interna) c],
        _para == null
            ? 0
            : await b.mudarIguais(widget.g.descricao, 'saida', widget.g.categoriaId, _para!, simular: true),
        await b.categoriasFixas(),
      );

  Future<void> _mover(Estado e, bool todos) async {
    final g = widget.g;
    if (g.doCartao) {
      await e.banco.mudarCategoriaItem(g.id, _para!);
    } else {
      await e.banco.mudarCategoria([g.id], _para!);
    }
    if (!mounted) return;
    final avisos = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    if (todos) await e.banco.mudarIguais(g.descricao, 'saida', g.categoriaId, _para!);
    await e.banco.aplicarTransferenciasInternas();
    e.mudou();
    if (e.banco.iguaisFeitos.isNotEmpty) avisarIguais(avisos, e.banco, e.mudou);
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final g = widget.g;
    return FutureBuilder(
      future: _carregar(e.banco),
      builder: (context, s) {
        final (cats, n, fixas) = s.data ?? (<Categoria>[], 0, <String>{});
        final destino = cats.where((c) => c.id == _para).firstOrNull;
        return Scaffold(
          appBar: AppBar(title: const Text('Mover')),
          bottomNavigationBar: destino == null ? null : _confirmar(e, destino, n, fixas),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: ListView(padding: const EdgeInsets.all(12), children: [
                Text('${g.descricao} · ${dataCurta(g.data)} · ${brl(g.valor)} · está em ${g.categoria}',
                    textAlign: TextAlign.center),
                const SizedBox(height: 12),
                if (widget.para == null) ...[
                  Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
                    for (final c in cats)
                      if (c.id != g.categoriaId)
                        ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text('${c.icone} ${c.nome}'),
                            selected: c.id == _para,
                            onSelected: (_) => setState(() => _para = c.id)),
                  ]),
                  const SizedBox(height: 8),
                  Center(
                    child: OutlinedButton(
                        onPressed: () async {
                          final id = await criarNaHora(context, e.banco, 'saida');
                          if (id != null && mounted) setState(() => _para = id);
                        },
                        child: const Text('➕ Criar categoria nova')),
                  ),
                ],
              ]),
            ),
          ),
        );
      },
    );
  }

  Widget _confirmar(Estado e, Categoria destino, int n, Set<String> fixas) => Material(
        elevation: 8,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Para: ${destino.icone} ${destino.nome}', style: Theme.of(context).textTheme.titleMedium),
              if (n > 1) ...[
                const SizedBox(height: 6),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: true, label: Text('Todos iguais ($n)')),
                    const ButtonSegment(value: false, label: Text('Só este')),
                  ],
                  selected: {_todos},
                  showSelectedIcon: false,
                  onSelectionChanged: (v) => setState(() => _todos = v.first),
                ),
                if (_todos)
                  const Text('Vale também para os de outros meses; os totais deles mudam.', textAlign: TextAlign.center),
              ],
              if (fixas.contains(widget.g.categoria) != fixas.contains(destino.nome))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('⚠️ A previsão dos próximos meses vai mudar, porque uma dessas categorias é conta fixa.',
                      textAlign: TextAlign.center, style: TextStyle(color: corAtencao(context))),
                ),
              const SizedBox(height: 8),
              SizedBox(
                  width: double.infinity,
                  child: FilledButton(onPressed: () => _mover(e, n > 1 && _todos), child: const Text('Mover'))),
            ]),
          ),
        ),
      );
}

/// Primeiro procura o que já existe; só depois anota um novo.
class _Adicionar extends StatefulWidget {
  const _Adicionar(this.cat);
  final Categoria cat;
  @override
  State<_Adicionar> createState() => _AdicionarEstado();
}

class _AdicionarEstado extends State<_Adicionar> {
  final _busca = TextEditingController(), _descricao = TextEditingController(), _valor = TextEditingController();
  DateTime? _data;

  @override
  void dispose() {
    _busca.dispose();
    _descricao.dispose();
    _valor.dispose();
    super.dispose();
  }

  Future<void> _anotar(Estado e, DateTime data) async {
    final v = lerValor(_valor.text);
    if (_descricao.text.trim().isEmpty || v == null || v <= 0) {
      return avisar(context, 'Preencha a descrição e o valor.');
    }
    if (!await confirmarSeNovo(context, e.banco, data, v, 'saida') || !mounted) return;
    await e.banco.salvarLancamento(Lancamento(
        data: data, descricao: _descricao.text, valor: v, tipo: 'saida', categoriaId: widget.cat.id));
    e.mudou();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final hoje = DateTime.now();
    final data = _data ??
        (hoje.year == e.ano && hoje.month == e.mes ? hoje : DateTime(e.ano, e.mes + 1, 0));
    final termo = normalizar(_busca.text);
    return Scaffold(
      appBar: AppBar(title: const Text('Adicionar gasto')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text('1. Já está no programa? Traga de outra categoria, sem contar em dobro.',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            TextField(
              controller: _busca,
              decoration: const InputDecoration(
                  isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Nome ou valor',
                  border: OutlineInputBorder()),
              onChanged: (_) => setState(() {}),
            ),
            if (termo.isNotEmpty)
              FutureBuilder(
                future: e.banco.gastosDoMes(e.ano, e.mes),
                builder: (context, s) {
                  final outros = [
                    for (final g in s.data ?? const <GastoDoMes>[])
                      if (g.categoriaId != widget.cat.id &&
                          (normalizar(g.descricao).contains(termo) || brl(g.valor).contains(_busca.text.trim())))
                        g
                  ];
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (s.hasData && outros.isEmpty)
                      const Padding(padding: EdgeInsets.all(8), child: Text('Não achei. Anote abaixo.')),
                    for (final g in outros.take(4))
                      Card(
                        child: ListTile(
                          dense: true,
                          title: Text(g.descricao),
                          subtitle: Text('${dataCurta(g.data)} · ${brl(g.valor)} · em ${g.categoria}'),
                          trailing: FilledButton(
                              onPressed: () => Navigator.of(context).pushReplacement(
                                  MaterialPageRoute<void>(builder: (_) => _Mover(g, para: widget.cat))),
                              child: const Text('Trazer')),
                        ),
                      ),
                  ]);
                },
              ),
            const SizedBox(height: 18),
            Text('2. Não achou? Anote um gasto novo.', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today),
              label: Text(dataLonga(data)),
              onPressed: () async {
                final d = await showDatePicker(
                    context: context, initialDate: data, firstDate: DateTime(2000), lastDate: DateTime(2100));
                if (d != null) setState(() => _data = d);
              },
            ),
            const SizedBox(height: 8),
            TextField(
                controller: _descricao,
                decoration: const InputDecoration(labelText: 'Descrição', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(
                controller: _valor,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Valor (R\$)', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => _anotar(e, data), child: const Text('Anotar')),
          ]),
        ),
      ),
    );
  }
}
