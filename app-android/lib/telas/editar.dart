import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';

/// Abre a tela de novo lançamento (ou de edição, se [l] vier).
Future<void> abrirEditor(BuildContext context, Estado e, [Lancamento? l]) async {
  final salvou = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => TelaEditar(banco: e.banco, lancamento: l, ano: e.ano, mes: e.mes)));
  if (salvou == true) e.mudou();
}

class TelaEditar extends StatefulWidget {
  const TelaEditar({super.key, required this.banco, this.lancamento, required this.ano, required this.mes});
  final Banco banco;
  final Lancamento? lancamento;
  final int ano, mes;
  @override
  State<TelaEditar> createState() => _TelaEditarState();
}

class _TelaEditarState extends State<TelaEditar> {
  late String _tipo;
  late DateTime _data;
  final _valor = TextEditingController();
  final _desc = TextEditingController();
  int? _categoria;
  bool _categoriaManual = false;
  bool _lembrar = false;
  List<Categoria> _cats = [];
  String? _erro;
  Timer? _espera;

  @override
  void initState() {
    super.initState();
    final l = widget.lancamento;
    _tipo = l?.tipo ?? 'saida';
    final hoje = DateTime.now();
    _data = l?.data ??
        (hoje.year == widget.ano && hoje.month == widget.mes ? DateTime(hoje.year, hoje.month, hoje.day)
            : DateTime(widget.ano, widget.mes, 1));
    if (l != null) {
      _valor.text = brl(l.valor).replaceAll('R\$', '').trim();
      _desc.text = l.descricao;
      _categoria = l.categoriaId;
      _categoriaManual = true;
    }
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

  Future<void> _salvar() async {
    final v = lerValor(_valor.text);
    if (v == null || v <= 0) return setState(() => _erro = 'Digite o valor, por exemplo 25,90');
    if (_desc.text.trim().isEmpty) return setState(() => _erro = 'Escreva uma descrição');
    if (_categoria == null) return setState(() => _erro = 'Escolha a categoria');
    try {
      await widget.banco.salvarLancamento(Lancamento(
          id: widget.lancamento?.id, data: _data, descricao: _desc.text, valor: v, tipo: _tipo,
          categoriaId: _categoria!));
      if (_lembrar) await widget.banco.aprenderRegra(_desc.text, _categoria!);
      if (mounted) Navigator.pop(context, true);
    } on ArgumentError catch (e) {
      setState(() => _erro = e.message.toString());
    }
  }

  Future<void> _excluir() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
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

  @override
  Widget build(BuildContext context) {
    final editando = widget.lancamento != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editando ? 'Editar lançamento' : 'Novo lançamento'),
        actions: [
          if (editando) IconButton(onPressed: _excluir, icon: const Icon(Icons.delete_outline), tooltip: 'Excluir'),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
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
          key: ValueKey('$_tipo-$_categoria-${_cats.length}'),
          initialValue: _categoria,
          isExpanded: true,
          decoration: InputDecoration(
              labelText: 'Categoria',
              helperText: _categoriaManual ? null : 'Sugerida pela descrição',
              border: const OutlineInputBorder()),
          items: [for (final c in _cats) DropdownMenuItem(value: c.id, child: Text('${c.icone}  ${c.nome}'))],
          onChanged: (v) => setState(() {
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
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event),
          title: Text(dataLonga(_data)),
          subtitle: const Text('Data'),
          onTap: () async {
            final d = await showDatePicker(
                context: context, initialDate: _data, firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (d != null) setState(() => _data = d);
          },
        ),
        if (_erro != null)
          Padding(padding: const EdgeInsets.only(top: 8),
              child: Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: _salvar, icon: const Icon(Icons.check), label: const Text('Salvar')),
      ]),
    );
  }

  @override
  void dispose() {
    _espera?.cancel();
    _valor.dispose();
    _desc.dispose();
    super.dispose();
  }
}
