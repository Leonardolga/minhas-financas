import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'comum.dart';
import 'como_usar.dart';
import 'painel.dart';

import '../banco.dart';
import '../estado.dart';
import 'categorias.dart' show criarNaHora, novaCategoria;
import '../formas.dart';
import '../formato.dart';
import '../insights.dart' show ajudaFrequencia, frequencias;
import 'dobro.dart';

/// Abre a tela de novo lançamento (ou de edição, se [l] vier).
/// [data]: dia já escolhido para um lançamento novo (ex.: o dia tocado no calendário).
Future<void> abrirEditor(BuildContext context, Estado e, [Lancamento? l, DateTime? data]) async {
  final m = ScaffoldMessenger.of(context);
  Widget tela(bool janela) => TelaEditar(
      banco: e.banco, lancamento: l, ano: e.ano, mes: e.mes, contaPadrao: e.contaId, dataInicial: data, emJanela: janela);
  // no computador é uma janela por cima, como no programa; no celular, uma tela
  final salvou = telaGrande(context)
      ? await showDialog<bool>(
          context: context,
          builder: (_) => Dialog(child: SizedBox(width: 660, child: tela(true))))
      : await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => tela(false)));
  if (salvou == true) {
    e.mudou();
    avisarIguais(m, e.banco, e.mudou);
  }
}

class TelaEditar extends StatefulWidget {
  const TelaEditar(
      {super.key, required this.banco, this.lancamento, required this.ano, required this.mes, this.contaPadrao,
      this.dataInicial, this.emJanela = false});
  final bool emJanela;
  final int? contaPadrao;
  final DateTime? dataInicial;
  final Banco banco;
  final Lancamento? lancamento;
  final int ano, mes;
  @override
  State<TelaEditar> createState() => _TelaEditarState();
}

class _TelaEditarState extends State<TelaEditar> {
  late String _tipo;
  int? _fixa; // conta fixa (1), dia a dia (0) ou o app decide (null)
  late DateTime _data;
  final _valor = TextEditingController();
  final _desc = TextEditingController();
  int? _categoria;
  bool _categoriaManual = false;
  bool _lembrar = false;
  int _listaVersao = 0;
  List<Categoria> _cats = [];
  List<Conta> _contas = [];
  int? _conta;
  final _pessoa = TextEditingController();
  final _dataTxt = TextEditingController();
  String? _erro;
  Timer? _espera;

  @override
  void initState() {
    super.initState();
    final l = widget.lancamento;
    _tipo = l?.tipo ?? 'saida';
    final hoje = DateTime.now();
    _data = l?.data ??
        widget.dataInicial ??
        (hoje.year == widget.ano && hoje.month == widget.mes ? DateTime(hoje.year, hoje.month, hoje.day)
            : DateTime(widget.ano, widget.mes, 1));
    if (l != null) {
      _valor.text = brl(l.valor).replaceAll('R\$', '').trim();
      _desc.text = l.descricao;
      _categoria = l.categoriaId;
      _categoriaManual = true;
      _conta = l.contaId;
      _pessoa.text = l.pessoa ?? '';
      _fixa = l.fixa;
    } else {
      _conta = widget.contaPadrao;
    }
    _dataTxt.text = dataLonga(_data);
    widget.banco.contas().then((c) => mounted ? setState(() => _contas = c) : null);
    _carregarCategorias();
  }

  Future<void> _carregarCategorias() async {
    final cats = await widget.banco.categorias(_tipo);
    setState(() {
      _cats = cats;
      if (!cats.any((c) => c.id == _categoria)) {
        _categoria = null;
        _categoriaManual = false;
      }
    });
    _sugerir();
  }

  void _sugerir() {
    if (_categoriaManual) return;
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 250), () async {
      final id = await widget.banco.sugerirCategoria(_desc.text, _tipo);
      if (!mounted || _categoriaManual) return;
      final outras = _cats.where((c) => c.nome.startsWith('Outras')).firstOrNull;
      setState(() => _categoria = id ?? outras?.id ?? _categoria);
    });
  }

  Future<void> _criarCategoria() async {
    final id = await criarNaHora(context, widget.banco, _tipo);
    final cats = await widget.banco.categorias(_tipo);
    if (!mounted) return;
    setState(() {
      _cats = cats;
      _listaVersao++; // refaz o campo: ao cancelar, volta a mostrar a categoria de antes
      if (id != null) {
        _categoria = id;
        _categoriaManual = true;
      }
    });
  }

  Future<void> _salvar() async {
    final v = lerValor(_valor.text);
    if (v == null || v <= 0) return setState(() => _erro = 'Digite o valor, por exemplo 25,90');
    if (_desc.text.trim().isEmpty) return setState(() => _erro = 'Escreva uma descrição');
    if (_categoria == null) return setState(() => _erro = 'Escolha a categoria');
    if (widget.emJanela && _lerData(_dataTxt.text) == null) {
      return setState(() => _erro = 'Digite a data assim: 25/12/2026');
    }
    final estranho = valorEstranho(v, _data);
    if (estranho != null) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                title: const Text('Confere?'),
                content: Text('$estranho Salvar assim mesmo?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Voltar')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salvar assim')),
                ],
              ));
      if (ok != true || !mounted) return;
    }
    if (widget.lancamento == null && !await confirmarSeNovo(context, widget.banco, _data, v, _tipo)) return;
    if (!mounted) return;
    try {
      await widget.banco.salvarLancamento(Lancamento(
          id: widget.lancamento?.id, data: _data, descricao: _desc.text, valor: v, tipo: _tipo,
          categoriaId: _categoria!, pessoa: _pessoa.text, contaId: _conta,
          fixa: _fixa));
      if (_lembrar) await widget.banco.aprenderRegra(_desc.text, _categoria!);
      final antigo = widget.lancamento;
      if (antigo != null && antigo.tipo == _tipo) {
        // na janela do computador, como no programa: trocar a categoria já vale como regra
        await widget.banco.mudarIguais(_desc.text, _tipo, antigo.categoriaId, _categoria!,
            aprender: _lembrar || widget.emJanela);
      }
      if (antigo != null) await widget.banco.aplicarTransferenciasInternas();
      if (mounted) Navigator.pop(context, true);
    } on ArgumentError catch (e) {
      setState(() => _erro = e.message.toString());
    }
  }

  Future<void> _excluir() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(scrollable: true, 
              title: const Text('Excluir este lançamento?'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Excluir')),
              ],
            ));
    if (ok == true) {
      await widget.banco.excluirLancamento(widget.lancamento!.id!);
      if (mounted) Navigator.pop(context, true);
    }
  }

  bool get _ehPix {
    final f = classificarForma(_desc.text).$1;
    return f == 'PIX' || f == 'Transferência' || _pessoa.text.isNotEmpty;
  }

  DateTime? _lerData(String t) {
    final m = RegExp(r'^\s*(\d{1,2})/(\d{1,2})/(\d{4})\s*$').firstMatch(t);
    if (m == null) return null;
    final dia = int.parse(m[1]!), mes = int.parse(m[2]!), ano = int.parse(m[3]!);
    final d = DateTime(ano, mes, dia);
    return d.day == dia && d.month == mes && ano >= 2000 && ano <= 2100 ? d : null;
  }

  Future<void> _escolherData() async {
    final d = await showDatePicker(
        context: context, initialDate: _data, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d == null) return;
    setState(() {
      _data = d;
      _dataTxt.text = dataLonga(d);
    });
  }

  void _somar(double passo) {
    final v = (lerValor(_valor.text) ?? 0) + passo;
    _valor.text = brl(v < 0 ? 0 : v).replaceAll('R\$', '').trim();
  }

  /// A janela do computador, com os mesmos campos e botões de "Editar lançamento" do programa.
  Widget _janela(BuildContext context) {
    final editando = widget.lancamento != null;
    final t = Theme.of(context).textTheme;
    final cores = Theme.of(context).colorScheme;
    InputDecoration campo(String rotulo, {String? ajuda, Widget? fim, String? dica}) => InputDecoration(
        isDense: true,
        labelText: rotulo,
        hintText: dica,
        border: const OutlineInputBorder(),
        suffixIcon: fim,
        helperText: ajuda);
    Widget comAjuda(Widget c, String texto) => Row(children: [
          Expanded(child: c),
          const SizedBox(width: 4),
          Interrogacao(texto),
        ]);
    Widget dupla(Widget a, Widget? b) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: a),
          const SizedBox(width: 12),
          Expanded(child: b ?? const SizedBox.shrink()),
        ]);
    final conta = _contas.isEmpty
        ? null
        : comAjuda(
            DropdownButtonFormField<int?>(
              key: ValueKey('conta-${_contas.length}'),
              initialValue: _contas.any((c) => c.id == _conta) ? _conta : null,
              isExpanded: true,
              decoration: campo('Conta'),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('Sem conta (dinheiro, outro)')),
                for (final c in _contas) DropdownMenuItem<int?>(value: c.id, child: Text(c.nome)),
              ],
              onChanged: (v) => setState(() => _conta = v),
            ),
            'De qual conta saiu (ou em qual entrou) o dinheiro.');
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(editando ? 'Editar lançamento' : 'Novo lançamento',
                  style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
          IconButton(tooltip: 'Fechar', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        ]),
        const SizedBox(height: 6),
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 8, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'saida', label: Text('Saída')),
                ButtonSegment(value: 'entrada', label: Text('Entrada')),
              ],
              selected: {_tipo},
              onSelectionChanged: (s) {
                setState(() => _tipo = s.first);
                _carregarCategorias();
              },
            ),
            const SizedBox(width: 4),
            const Interrogacao('Saída é um gasto. Entrada é dinheiro que você recebeu.'),
          ]),
          OutlinedButton(onPressed: _criarCategoria, child: const Text('➕ Criar categoria nova')),
        ]),
        const SizedBox(height: 14),
        dupla(
          TextField(
              controller: _dataTxt,
              decoration: campo('Data',
                  dica: 'dd/mm/aaaa',
                  fim: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: IconButton.filled(
                        visualDensity: const VisualDensity(horizontal: -2, vertical: -3),
                        tooltip: 'Abrir o calendário',
                        icon: const Icon(Icons.calendar_month),
                        onPressed: _escolherData),
                  )),
              onChanged: (v) {
                final d = _lerData(v);
                if (d != null) _data = d;
              }),
          comAjuda(TextField(
              controller: _valor,
              autofocus: !editando,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: campo('Valor (R\$)',
                  fim: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: 'Menos 10', icon: const Icon(Icons.remove), onPressed: () => _somar(-10)),
                    IconButton(tooltip: 'Mais 10', icon: const Icon(Icons.add), onPressed: () => _somar(10)),
                  ]))),
              'Sempre positivo. O tipo (saída ou entrada) já diz se é gasto ou ganho.'),
        ),
        const SizedBox(height: 14),
        TextField(
            controller: _desc,
            decoration: campo('Descrição', dica: 'ex.: feira, aluguel, presente da Maria'),
            onChanged: (_) => _sugerir()),
        const SizedBox(height: 14),
        dupla(
          comAjuda(
              DropdownButtonFormField<int>(
                key: ValueKey('$_tipo-$_categoria-${_cats.length}-$_listaVersao'),
                initialValue: _cats.any((c) => c.id == _categoria) ? _categoria : null,
                isExpanded: true,
                decoration: campo('Categoria'),
                items: [for (final c in _cats) DropdownMenuItem(value: c.id, child: Text('${c.icone}  ${c.nome}'))],
                onChanged: (v) => setState(() {
                  _categoria = v;
                  _categoriaManual = true;
                }),
              ),
              'Não achou a categoria certa? Use o botão Criar categoria nova, acima.'),
          conta,
        ),
        const SizedBox(height: 14),
        dupla(
          comAjuda(
              DropdownButtonFormField<int?>(
                key: ValueKey(_tipo),
                initialValue: _fixa,
                isExpanded: true,
                decoration: campo(_tipo == 'entrada' ? 'Essa entrada é' : 'Esse gasto é'),
                items: [for (final (v, nome) in frequencias) DropdownMenuItem<int?>(value: v, child: Text(nome))],
                onChanged: (v) => setState(() => _fixa = v),
              ),
              _tipo == 'entrada'
                  ? ajudaFrequencia(_tipo)
                  : '${ajudaFrequencia(_tipo)} Todo mês e Dia a dia valem também para os de valor parecido da mesma '
                      'loja.'),
          editando
              ? TextField(controller: _pessoa, decoration: campo('Pessoa / empresa (PIX e transferências)'))
              : null,
        ),
        if (_erro != null)
          Padding(
              padding: const EdgeInsets.only(top: 8), child: Text(_erro!, style: TextStyle(color: cores.error))),
        const SizedBox(height: 16),
        Wrap(spacing: 10, runSpacing: 8, children: [
          FilledButton(onPressed: _salvar, child: const Text('Salvar')),
          if (widget.lancamento?.parId != null)
            Tooltip(
              message: 'Volta este lançamento e o do outro banco para a categoria de antes.',
              child: OutlinedButton(
                  onPressed: () async {
                    await widget.banco.desfazerTransferencia(widget.lancamento!.id!);
                    if (context.mounted) Navigator.pop(context, true);
                  },
                  child: const Text('↩️ Não é transferência entre minhas contas')),
            ),
          if (editando) OutlinedButton(onPressed: _excluir, child: const Text('🗑️ Excluir este lançamento')),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.emJanela) return _janela(context);
    final editando = widget.lancamento != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editando ? 'Editar lançamento' : 'Novo lançamento'),
        actions: [
          if (editando) IconButton(onPressed: _excluir, icon: const Icon(Icons.delete_outline), tooltip: 'Excluir'),
        ],
      ),
      body: Legivel(child: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'saida', label: Text('Saída'), icon: Icon(Icons.arrow_upward)),
            ButtonSegment(value: 'entrada', label: Text('Entrada'), icon: Icon(Icons.arrow_downward)),
          ],
          selected: {_tipo},
          onSelectionChanged: (s) {
            setState(() => _tipo = s.first);
            _carregarCategorias();
          },
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _valor,
          autofocus: !editando,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: Theme.of(context).textTheme.headlineSmall,
          decoration: const InputDecoration(labelText: 'Valor', prefixText: 'R\$ ', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _desc,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
              labelText: 'Descrição', hintText: 'Ex.: Mercado, Uber, Salário', border: OutlineInputBorder()),
          onChanged: (_) => _sugerir(),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          key: ValueKey('$_tipo-$_categoria-${_cats.length}-$_listaVersao'),
          // antes de as categorias chegarem do banco não há item para marcar
          initialValue: _cats.any((c) => c.id == _categoria) ? _categoria : null,
          isExpanded: true,
          decoration: InputDecoration(
              labelText: 'Categoria',
              helperText: _categoriaManual ? null : 'Sugerida pela descrição',
              border: const OutlineInputBorder()),
          items: [
            const DropdownMenuItem(value: novaCategoria, child: Text('➕  Criar categoria nova')),
            for (final c in _cats) DropdownMenuItem(value: c.id, child: Text('${c.icone}  ${c.nome}')),
          ],
          onChanged: (v) => v == novaCategoria ? _criarCategoria() : setState(() {
            _categoria = v;
            _categoriaManual = true;
          }),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _lembrar,
          onChanged: (v) => setState(() => _lembrar = v ?? false),
          title: const Text('Lembrar esta categoria'),
          subtitle: const Text('Da próxima vez que a descrição for igual, ela já vem escolhida.'),
        ),
        if (_ehPix) ...[
          const SizedBox(height: 4),
          TextField(
            controller: _pessoa,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
                labelText: 'Pessoa', helperText: 'De quem recebeu ou para quem enviou (PIX/transferência)',
                border: OutlineInputBorder()),
          ),
        ],
        ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int?>(
            key: ValueKey(_tipo),
            initialValue: _fixa,
            isExpanded: true,
            decoration: InputDecoration(
                labelText: _tipo == 'entrada' ? 'Essa entrada é' : 'Esse gasto é',
                helperText: _tipo == 'entrada'
                    ? 'A previsão só conta com as de todo mês (ou que o app reconhece sozinho).'
                    : 'Todo mês e Dia a dia valem também para os de valor parecido da mesma loja.',
                helperMaxLines: 3,
                border: const OutlineInputBorder()),
            items: [for (final (v, nome) in frequencias) DropdownMenuItem<int?>(value: v, child: Text(nome))],
            onChanged: (v) => setState(() => _fixa = v),
          ),
        ],
        if (_contas.isNotEmpty) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int?>(
            initialValue: _contas.any((c) => c.id == _conta) ? _conta : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Conta', border: OutlineInputBorder()),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('Sem conta')),
              for (final c in _contas) DropdownMenuItem<int?>(value: c.id, child: Text(c.nome)),
            ],
            onChanged: (v) => setState(() => _conta = v),
          ),
        ],
        if (widget.lancamento?.parId != null)
          Card(
            margin: const EdgeInsets.only(top: 12),
            child: ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: const Text('Transferência entre suas contas'),
              subtitle: const Text('Não conta como gasto nem como entrada.'),
              trailing: TextButton(
                  onPressed: () async {
                    await widget.banco.desfazerTransferencia(widget.lancamento!.id!);
                    if (context.mounted) Navigator.pop(context, true);
                  },
                  child: const Text('Não é')),
            ),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event),
          title: Text(dataLonga(_data)),
          subtitle: const Text('Data'),
          onTap: () async {
            final d = await showDatePicker(
                context: context, initialDate: _data, firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (d != null) {
              setState(() {
                _data = d;
                _dataTxt.text = dataLonga(d);
              });
            }
          },
        ),
        if (_erro != null)
          Padding(padding: const EdgeInsets.only(top: 8),
              child: Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: _salvar, icon: const Icon(Icons.check), label: const Text('Salvar')),
      ])),
    );
  }

  @override
  void dispose() {
    _espera?.cancel();
    _valor.dispose();
    _desc.dispose();
    _pessoa.dispose();
    _dataTxt.dispose();
    super.dispose();
  }
}
