import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../cores.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import 'comum.dart';
import 'painel.dart';
import 'quadros.dart';

/// Planejamento do mês: quanto tenho, contas a pagar e o que quero fazer com a sobra.
/// Não mexe nos lançamentos.
class TelaCalculadora extends StatelessWidget {
  const TelaCalculadora({super.key});

  static const _titulos = {
    'saldo': ('💰 Quanto tenho', 'Saldo na conta, salário que vai entrar...'),
    'conta': ('🧾 Contas a pagar', 'Aluguel, luz, fatura do cartão...'),
    'extra': ('🎯 Usar a sobra', 'Reservas e gastos extras que você quer fazer'),
  };

  Future<void> _editar(BuildContext context, Estado e, String tipo, [ItemCalculadora? i]) async {
    final nome = TextEditingController(text: i?.nome ?? '');
    final valor = TextEditingController(text: i == null ? '' : brl(i.valor).replaceAll('R\$', '').trim());
    final r = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(scrollable: true, 
        title: Text(_titulos[tipo]!.$1),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: nome,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: 'Nome', hintText: _titulos[tipo]!.$2)),
          TextField(
              controller: valor,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Valor', prefixText: 'R\$ ')),
        ]),
        actions: [
          if (i != null) TextButton(onPressed: () => Navigator.pop(c, 'excluir'), child: const Text('Excluir')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, 'salvar'), child: const Text('Salvar')),
        ],
      ),
    );
    try {
      if (r == 'excluir' && context.mounted && await confirmarExclusao(context, 'Excluir ${i!.nome}?')) {
        await e.banco.excluirItemCalculadora(i.id!);
      }
      if (r == 'salvar') {
        await e.banco.salvarItemCalculadora(
            ItemCalculadora(
                id: i?.id, tipo: tipo, nome: nome.text, valor: lerValor(valor.text) ?? 0, dia: i?.dia, grupo: i?.grupo));
      }
      if (r != null) e.mudou();
    } catch (erro) {
      if (context.mounted) avisar(context, erro);
    }
  }

  Future<void> _trazerContas(BuildContext context, Estado e, List<ItemCalculadora> atuais) async {
    final h = DateTime.now();
    final contas = await e.banco.contasQueSeRepetem(h.year, h.month);
    if (!context.mounted) return;
    final ja = atuais.where((i) => i.tipo == 'conta').map((i) => normalizar(i.nome)).toSet();
    final opcoes = contas.where((c) => !ja.contains(normalizar(c.$1))).toList();
    if (opcoes.isEmpty) {
      avisar(context, 'Não achei contas que se repetem nos últimos 3 meses (ou já estão na lista).');
      return;
    }
    final marcadas = <int>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(scrollable: true, 
          title: const Text('Contas que se repetem'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              const Text('Apareceram em pelo menos 2 dos últimos 3 meses (valor médio):'),
              for (var k = 0; k < opcoes.length; k++)
                CheckboxListTile(
                  value: marcadas.contains(k),
                  onChanged: (v) => set(() => v == true ? marcadas.add(k) : marcadas.remove(k)),
                  title: Text(opcoes[k].$1, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(brl(opcoes[k].$2)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Adicionar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    for (final k in marcadas) {
      await e.banco.salvarItemCalculadora(ItemCalculadora(
          tipo: 'conta', nome: opcoes[k].$1, valor: double.parse(opcoes[k].$2.toStringAsFixed(2))));
    }
    e.mudou();
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    if (telaGrande(context)) return _Computador(e);
    return FutureBuilder<List<ItemCalculadora>>(
      future: e.banco.calculadora(),
      builder: (c, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final itens = s.data!;
        double soma(String t) => itens.where((i) => i.tipo == t).fold(0, (a, i) => a + i.valor);
        final tenho = soma('saldo'), contas = soma('conta'), extras = soma('extra');
        final sobra = tenho - contas;
        final livre = sobra - extras;
        final cores = Theme.of(context).colorScheme;
        return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
          Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                SizedBox(width: 110, height: 110, child: _Pizza(tenho, contas, extras)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(sobra >= 0 ? 'Sobra depois das contas' : 'Falta para pagar as contas',
                        style: Theme.of(context).textTheme.labelLarge),
                    FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(brl(sobra.abs()),
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                color: sobra >= 0 ? corEntrada(context) : cores.error, fontWeight: FontWeight.w600))),
                    if (extras > 0) ...[
                      const SizedBox(height: 6),
                      Text(livre >= 0 ? 'Livre depois da sobra: ${brl(livre)}' : '⚠️ Os planos passam da sobra em ${brl(-livre)}',
                          style: TextStyle(color: livre >= 0 ? null : cores.error)),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
          for (final tipo in ['saldo', 'conta', 'extra']) ...[
            ListTile(
              title: Text(_titulos[tipo]!.$1, style: Theme.of(context).textTheme.titleMedium),
              subtitle: Text('Total ${brl(soma(tipo))}'),
              trailing: IconButton.filledTonal(
                  icon: const Icon(Icons.add), tooltip: 'Adicionar', onPressed: () => _editar(context, e, tipo)),
            ),
            for (final i in itens.where((i) => i.tipo == tipo))
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(left: 32, right: 16),
                title: Text(i.nome),
                trailing: Text(brl(i.valor), style: const TextStyle(fontWeight: FontWeight.w600)),
                onTap: () => _editar(context, e, tipo, i),
              ),
            if (tipo == 'conta')
              Padding(
                padding: const EdgeInsets.only(left: 24),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                      onPressed: () => _trazerContas(context, e, itens),
                      icon: const Icon(Icons.repeat),
                      label: const Text('Trazer as contas que se repetem nos meus extratos')),
                ),
              ),
            const Divider(),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text('A calculadora é só para planejar: não muda os seus lançamentos. Toque num item para editar ou excluir.'),
          ),
        ]);
      },
    );
  }
}

class _Pizza extends StatelessWidget {
  const _Pizza(this.tenho, this.contas, this.extras);
  final double tenho, contas, extras;
  @override
  Widget build(BuildContext context) {
    final secoes = <PieChartSectionData>[];
    void fatia(double v, Color c) {
      if (v > 0) secoes.add(PieChartSectionData(value: v, color: c, radius: 22, showTitle: false));
    }

    if (tenho >= contas) {
      fatia(contas, const Color(0xFFE8833A));
      final usoExtra = extras.clamp(0, tenho - contas).toDouble();
      fatia(usoExtra, const Color(0xFF257DE0));
      fatia(tenho - contas - usoExtra, const Color(0xFF2E9E6B));
    } else {
      fatia(tenho, const Color(0xFF257DE0));
      fatia(contas - tenho, const Color(0xFFC62828));
    }
    if (secoes.isEmpty) fatia(1, Theme.of(context).colorScheme.surfaceContainerHighest);
    return PieChart(PieChartData(
        sections: secoes, centerSpaceRadius: 30, sectionsSpace: 2, startDegreeOffset: -90,
        pieTouchData: PieTouchData(enabled: false)));
  }
}

/// A página do programa: os três números e as abas "Saldo e contas" e "Usar a sobra", com a pizza ao lado.
class _Computador extends StatefulWidget {
  const _Computador(this.e);
  final Estado e;

  @override
  State<_Computador> createState() => _ComputadorState();
}

class _ComputadorState extends State<_Computador> {
  bool _sobra = false;

  Banco get _b => widget.e.banco;

  Future<void> _formulario(String tipo, {ItemCalculadora? item, String? grupo}) async {
    await abrirPainel<void>(
        context: context, largura: 460, builder: (c) => _Formulario(_b, tipo, item: item, grupo: grupo));
    widget.e.mudou();
  }

  Future<void> _excluir(ItemCalculadora i) async {
    if (!await confirmarExclusao(context, 'Excluir ${i.nome}?')) return;
    await _b.excluirItemCalculadora(i.id!);
    if (mounted) avisar(context, '${i.nome} excluído.');
    widget.e.mudou();
  }

  /// Os gastos que se repetem nos extratos e ainda não estão na lista.
  Future<void> _sugestoes(List<(String, double)> opcoes) async {
    final marcadas = <int>{};
    await abrirPainel<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('💡 Contas que se repetem nos seus extratos (${opcoes.length})',
                style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('Marque as que quer trazer para a lista. O valor é o de um mês típico; dá para editar depois.'),
            const SizedBox(height: 8),
            SizedBox(
              height: (opcoes.length * 40.0 + 40).clamp(80.0, 360.0),
              child: ListaEmPaginas(itens: [
                for (final (i, o) in opcoes.indexed)
                  CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: marcadas.contains(i),
                    onChanged: (v) => set(() => v! ? marcadas.add(i) : marcadas.remove(i)),
                    title: Text('${o.$1} · ${brl(o.$2)}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Row(children: [
              FilledButton(
                  onPressed: marcadas.isEmpty
                      ? null
                      : () async {
                          for (final i in marcadas) {
                            await _b.salvarItemCalculadora(ItemCalculadora(
                                tipo: 'conta',
                                nome: opcoes[i].$1,
                                valor: double.parse(opcoes[i].$2.toStringAsFixed(2))));
                          }
                          if (c.mounted) Navigator.pop(c);
                        },
                  child: const Text('Trazer marcadas')),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            ]),
          ]),
        ),
      ),
    );
    widget.e.mudou();
  }

  Future<(List<ItemCalculadora>, List<(String, double)>)> _carregar() async {
    final itens = await _b.calculadora();
    final ja = {for (final i in itens) if (i.tipo == 'conta') normalizar(i.nome)};
    final h = DateTime.now();
    final repetem = await _b.contasQueSeRepetem(h.year, h.month);
    return (itens, [for (final r in repetem) if (!ja.contains(normalizar(r.$1))) r]);
  }

  /// Uma linha: nome (e vencimento), valor, ✏️ Editar e 🗑️.
  Widget _linha(ItemCalculadora i, {String? grupo}) => Row(children: [
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(i.nome,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (i.dia != null) Text('vence dia ${i.dia}', style: Theme.of(context).textTheme.bodySmall),
              ]),
        ),
        const SizedBox(width: 8),
        Text(brl(i.valor)),
        const SizedBox(width: 10),
        OutlinedButton(onPressed: () => _formulario(i.tipo, item: i, grupo: grupo), child: const Text('✏️ Editar')),
        const SizedBox(width: 6),
        Tooltip(message: 'Excluir', child: OutlinedButton(onPressed: () => _excluir(i), child: const Text('🗑️'))),
      ]);

  Widget _lista(String titulo, String ajuda, List<ItemCalculadora> itens, String tipo,
          {String? grupo, String adicionar = '', Widget? extra}) =>
      Quadro(titulo,
          ajuda: ajuda,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: ListaEmPaginas(
                  altura: 52,
                  vazio: tipo == 'conta' ? 'Nenhuma conta cadastrada ainda.' : 'Nada cadastrado ainda.',
                  itens: [for (final i in itens) _linha(i, grupo: grupo)]),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => _formulario(tipo, grupo: grupo), child: Text('➕ Adicionar $adicionar')),
            if (extra != null) ...[const SizedBox(height: 8), extra],
          ]));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return FutureBuilder(
      future: _carregar(),
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final (itens, opcoes) = s.data!;
        List<ItemCalculadora> de(String tipo) => itens.where((i) => i.tipo == tipo).toList();
        double soma(String tipo) => de(tipo).fold(0, (a, i) => a + i.valor);
        final saldo = soma('saldo'), contas = soma('conta'), destinos = soma('extra');
        final sobra = saldo - contas;
        final sobrou = sobra > -.005;
        final livre = (sobra > 0 ? sobra : 0) - destinos;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const TituloPagina('Calculadora'),
            const SizedBox(height: 12),
            Numeros([
              Numero('Saldo e entradas', brl(saldo)),
              Numero('Contas do mês', brl(contas)),
              sobrou
                  ? Numero('Sobra', brl(sobra),
                      sub: saldo == 0 ? null : '${((1 - contas / saldo) * 100).round()}% do saldo',
                      corSub: corEntrada(context))
                  : Numero('Falta', brl(-sobra), sub: 'as contas passam do saldo', corSub: corAlerta(context)),
            ]),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('🧾 Saldo e contas')),
                  ButtonSegment(value: true, label: Text('🎯 Usar a sobra')),
                ],
                selected: {_sobra},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() => _sobra = v.first),
              ),
            ),
            const SizedBox(height: 12),
            if (_sobra) ...[
              Text(
                  'Planeje para onde vai o dinheiro que sobra depois das contas: guardar numa reserva ou separar para '
                  'um gasto extra.',
                  style: t.bodySmall),
              const SizedBox(height: 10),
              Numeros([
                Numero('Sobra para usar', brl(sobra > 0 ? sobra : 0)),
                Numero('Já destinado', brl(destinos)),
                livre > -.005
                    ? Numero('Ainda livre', brl(livre))
                    : Numero('Passou da sobra', brl(-livre),
                        sub: 'os destinos passam da sobra', corSub: corAlerta(context)),
              ]),
              if (sobra <= 0) ...[
                const SizedBox(height: 8),
                Text(
                    '⚠️ Este mês não sobra dinheiro: as contas já usam todo o saldo. Você pode cadastrar os destinos '
                    'mesmo assim, para quando sobrar.',
                    style: TextStyle(color: corAlerta(context))),
              ],
              const SizedBox(height: 12),
            ],
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (!_sobra) ...[
                  Expanded(
                    flex: 3,
                    child: _lista(
                        '💰 Saldo e entradas',
                        'O dinheiro que você tem ou vai receber para pagar as contas: saldo da conta, salário, '
                            'dinheiro guardado que vai usar…',
                        de('saldo'),
                        'saldo',
                        adicionar: 'saldo ou entrada'),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 3,
                    child: _lista(
                        '🧾 Contas do mês',
                        'Tudo o que precisa pagar no mês: aluguel, luz, internet, cartão, escola… O dia do vencimento '
                            'é opcional e ordena a lista.',
                        de('conta'),
                        'conta',
                        adicionar: 'conta',
                        extra: opcoes.isEmpty
                            ? null
                            : OutlinedButton(
                                onPressed: () => _sugestoes(opcoes),
                                child: Text('💡 Contas que se repetem nos seus extratos (${opcoes.length})',
                                    maxLines: 1, overflow: TextOverflow.ellipsis))),
                  ),
                ] else ...[
                  for (final (grupo, titulo, ajuda, adicionar) in const [
                    ('Reserva', '🐷 Reservas', 'Dinheiro para guardar: reserva de emergência, viagem, carro novo…',
                        'reserva'),
                    ('Gasto extra', '🛍️ Gastos extras',
                        'Algo a mais que quer pagar com a sobra: presente, conserto, um passeio…', 'gasto extra'),
                  ]) ...[
                    if (grupo != 'Reserva') const SizedBox(width: 16),
                    Expanded(
                      flex: 3,
                      child: _lista(
                          titulo,
                          ajuda,
                          de('extra').where((i) => (i.grupo ?? 'Reserva') == grupo).toList(),
                          'extra',
                          grupo: grupo,
                          adicionar: adicionar),
                    ),
                  ],
                ],
                const SizedBox(width: 16),
                Expanded(
                  flex: 2,
                  child: _sobra
                      ? Quadro('🍕 Como a sobra fica dividida', child: _pizzaSobra(de('extra'), sobra, livre, destinos))
                      : Quadro('🍕 Sobrou ou faltou', child: _pizzaContas(de('conta'), saldo, contas)),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }

  Widget _pizzaContas(List<ItemCalculadora> contas, double saldo, double total) {
    if (saldo <= 0 && total <= 0) return const Text('Cadastre o saldo e as contas para ver o gráfico.');
    final sobra = saldo - total;
    const laranja = Color(0xFFF47230);
    final ordenadas = [...contas]..sort((a, b) => b.valor.compareTo(a.valor));
    return _Fatias(
      sobra >= 0
          ? [
              for (final c in ordenadas) (c.nome, c.valor, laranja),
              if (sobra > 0) ('Sobra', sobra, const Color(0xFF00B894)),
            ]
          : [
              if (saldo > 0) ('Saldo cobre', saldo, const Color(0xFF257DE0)),
              ('Falta', -sobra, const Color(0xFFEC4647)),
            ],
      legenda: sobra >= 0
          ? 'Cada fatia laranja é uma conta (passe o mouse para ver qual). A fatia verde é o que sobra do saldo.'
          : 'A parte azul é o que o saldo consegue pagar; a vermelha é quanto falta.',
    );
  }

  Widget _pizzaSobra(List<ItemCalculadora> destinos, double sobra, double livre, double soma) {
    if (destinos.isEmpty) return const Text('Cadastre uma reserva ou um gasto extra para ver o gráfico.');
    final ordenados = [...destinos]
      ..sort((a, b) {
        final g = ((a.grupo ?? 'Reserva') != 'Reserva' ? 1 : 0) - ((b.grupo ?? 'Reserva') != 'Reserva' ? 1 : 0);
        return g != 0 ? g : b.valor.compareTo(a.valor);
      });
    return _Fatias(
      [
        for (final d in ordenados)
          (d.nome, d.valor, (d.grupo ?? 'Reserva') == 'Reserva' ? const Color(0xFF00B894) : const Color(0xFFF47230)),
        if (livre > 0) ('Ainda livre', livre, const Color(0xFF9AA5B4)),
        if (livre < 0) ('Passou da sobra', -livre, const Color(0xFFEC4647)),
      ],
      legenda: livre < 0
          ? '🚨 Os destinos somam ${brl(soma)}, ${brl(-livre)} a mais do que sobra (${brl(sobra > 0 ? sobra : 0)}). '
              'Diminua algum valor ou deixe para o mês que vem.'
          : 'Verde = reservas, laranja = gastos extras, cinza = o que ainda não tem destino. Passe o mouse em cada '
              'fatia para ver o nome.',
    );
  }
}

/// Rosca em que o mouse (ou o toque) mostra no meio o nome e o valor da fatia.
class _Fatias extends StatefulWidget {
  const _Fatias(this.fatias, {required this.legenda});
  final List<(String, double, Color)> fatias;
  final String legenda;

  @override
  State<_Fatias> createState() => _FatiasState();
}

class _FatiasState extends State<_Fatias> {
  int _qual = -1;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final total = widget.fatias.fold<double>(0, (a, f) => a + f.$2);
    final f = _qual >= 0 && _qual < widget.fatias.length ? widget.fatias[_qual] : null;
    return Column(children: [
      Expanded(
        child: LayoutBuilder(builder: (context, lim) {
          final lado = lim.biggest.shortestSide;
          return Stack(alignment: Alignment.center, children: [
            PieChart(PieChartData(
                centerSpaceRadius: lado * .28,
                sectionsSpace: 2,
                startDegreeOffset: -90,
                pieTouchData: PieTouchData(
                    touchCallback: (ev, r) {
                      final i = r?.touchedSection?.touchedSectionIndex ?? -1;
                      if (i != _qual) setState(() => _qual = i);
                    }),
                sections: [
                  for (final (i, x) in widget.fatias.indexed)
                    PieChartSectionData(
                        value: x.$2, color: x.$3, showTitle: false, radius: lado * (i == _qual ? .19 : .16)),
                ])),
            if (f != null)
              SizedBox(
                width: lado * .5,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(f.$1, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
                  FittedBox(child: Text(brl(f.$2), style: t.titleMedium)),
                  Text('${(f.$2 / total * 100).round()}%', style: t.bodySmall),
                ]),
              ),
          ]);
        }),
      ),
      const SizedBox(height: 8),
      Text(widget.legenda, style: t.bodySmall),
    ]);
  }
}

class _Formulario extends StatefulWidget {
  const _Formulario(this.banco, this.tipo, {this.item, this.grupo});
  final Banco banco;
  final String tipo;
  final ItemCalculadora? item;
  final String? grupo;

  @override
  State<_Formulario> createState() => _FormularioState();
}

class _FormularioState extends State<_Formulario> {
  late final i = widget.item;
  late final _nome = TextEditingController(text: i?.nome ?? '');
  late final _valor = TextEditingController(text: i == null ? '' : brl(i!.valor).replaceAll('R\$', '').trim());
  late int? _dia = i?.dia;
  late String? _grupo = widget.tipo == 'extra' ? (i?.grupo ?? widget.grupo ?? 'Reserva') : null;
  String? _erro;

  Future<void> _salvar() async {
    try {
      await widget.banco.salvarItemCalculadora(ItemCalculadora(
          id: i?.id, tipo: widget.tipo, nome: _nome.text, valor: lerValor(_valor.text) ?? 0, dia: _dia, grupo: _grupo));
      if (mounted) Navigator.pop(context);
    } on ArgumentError catch (e) {
      setState(() => _erro = '${e.message}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rotulo = switch (widget.tipo) {
      'saldo' => 'saldo ou entrada',
      'conta' => 'conta',
      _ => _grupo == 'Reserva' ? 'reserva' : 'gasto extra',
    };
    final exemplo = switch (widget.tipo) {
      'saldo' => 'Ex.: Salário, Saldo da conta',
      'conta' => 'Ex.: Aluguel, Luz, Internet',
      _ => _grupo == 'Reserva' ? 'Ex.: Reserva de emergência, Viagem' : 'Ex.: Presente, Conserto do carro',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(i == null ? '➕ Adicionar $rotulo' : '✏️ Editar', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 14),
        TextField(
            controller: _nome,
            autofocus: true,
            decoration: InputDecoration(labelText: 'Nome', hintText: exemplo, border: const OutlineInputBorder())),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            flex: 2,
            child: TextField(
                controller: _valor,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onSubmitted: (_) => _salvar(),
                decoration: const InputDecoration(labelText: 'Valor (R\$)', border: OutlineInputBorder())),
          ),
          if (widget.tipo == 'conta') ...[
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<int?>(
                initialValue: _dia,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Vence dia', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem<int?>(value: null, child: Text('opcional')),
                  for (var d = 1; d <= 31; d++) DropdownMenuItem<int?>(value: d, child: Text('$d')),
                ],
                onChanged: (v) => _dia = v,
              ),
            ),
          ],
        ]),
        if (widget.tipo == 'extra' && i != null) ...[
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Reserva', label: Text('Reserva')),
              ButtonSegment(value: 'Gasto extra', label: Text('Gasto extra')),
            ],
            selected: {_grupo!},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _grupo = v.first),
          ),
        ],
        if (_erro != null) Text(_erro!, style: TextStyle(color: corAlerta(context))),
        const SizedBox(height: 14),
        Row(children: [
          FilledButton(onPressed: _salvar, child: Text(i == null ? 'Adicionar' : 'Salvar')),
          const Spacer(),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        ]),
      ]),
    );
  }
}
