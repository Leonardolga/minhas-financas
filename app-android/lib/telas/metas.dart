import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../cores.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import 'como_usar.dart';
import 'comum.dart';
import 'painel.dart';
import 'quadros.dart';

class TelaMetas extends StatelessWidget {
  const TelaMetas({super.key});

  Future<void> _editar(BuildContext context, Estado e, [Meta? m]) async {
    final nome = TextEditingController(text: m?.nome ?? '');
    final alvo = TextEditingController(text: m == null ? '' : brl(m.alvo).replaceAll('R\$', '').trim());
    final guardado = TextEditingController(text: m == null ? '' : brl(m.guardado).replaceAll('R\$', '').trim());
    DateTime? prazo = m?.prazo;
    final todas = await e.banco.metas();
    final outras = partesPoupanca(todas, semId: m?.id);
    final livre = (100 - outras).clamp(0, 100).toDouble();
    var usar = m?.usarPoupanca ?? livre > 0;
    var parte = m?.parte ?? (livre > 0 ? livre : 100);
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(scrollable: true, 
          title: Text(m == null ? 'Nova meta' : 'Editar meta'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: nome,
                  autofocus: m == null,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Para quê?', hintText: 'Ex.: Viagem, Reserva de emergência')),
              TextField(
                  controller: alvo,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Quanto quer juntar', prefixText: 'R\$ ')),
              TextField(
                  controller: guardado,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Quanto já tem guardado', prefixText: 'R\$ ')),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(prazo == null ? 'Sem prazo' : 'Até ${dataLonga(prazo!)}'),
                trailing: prazo == null ? null : IconButton(icon: const Icon(Icons.clear), onPressed: () => set(() => prazo = null)),
                onTap: () async {
                  final h = DateTime.now();
                  final d = await showDatePicker(
                      context: c, initialDate: prazo ?? DateTime(h.year + 1, h.month, 1), firstDate: h, lastDate: DateTime(2100));
                  if (d != null) set(() => prazo = d);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: usar,
                onChanged: (v) => set(() => usar = v),
                title: const Text('Somar as transferências para a poupança'),
                subtitle: const Text('Daqui em diante, o que cair em Poupança soma sozinho nesta meta'),
              ),
              if (usar) ...[
                Text('Quanto de cada transferência vai para esta meta: ${parte.round()}%'),
                Slider(
                  value: parte.clamp(0, 100).toDouble(),
                  min: 0,
                  max: 100,
                  divisions: 20,
                  label: '${parte.round()}%',
                  onChanged: (v) => set(() => parte = v),
                ),
                if (outras > 0)
                  Text(
                      livre > 0
                          ? 'As outras metas já usam ${outras.round()}% da poupança; sobram ${livre.round()}%.'
                          : 'As outras metas já usam ${outras.round()}% da poupança. Diminua a parte de alguma delas.',
                      style: Theme.of(c).textTheme.bodySmall),
              ],
            ]),
          ),
          actions: [
            if (m != null)
              TextButton(
                  onPressed: () async {
                    // como nas outras exclusões: pede confirmação
                    final sim = await showDialog<bool>(
                        context: c,
                        builder: (d) => AlertDialog(
                              title: const Text('Excluir esta meta?'),
                              content: const Text('Não dá para desfazer.'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
                                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Excluir')),
                              ],
                            ));
                    if (sim != true) return;
                    await e.banco.excluirMeta(m.id!);
                    if (c.mounted) Navigator.pop(c, true);
                  },
                  child: const Text('Excluir')),
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (m != null && !(await e.banco.metas()).any((x) => x.id == m.id)) {
      e.mudou();
      return; // foi excluída
    }
    try {
      await e.banco.salvarMeta(Meta(
          id: m?.id,
          nome: nome.text,
          alvo: lerValor(alvo.text) ?? 0,
          guardado: lerValor(guardado.text) ?? 0,
          prazo: prazo,
          usarPoupanca: usar,
          parte: parte.roundToDouble(),
          criada: m?.criada));
      e.mudou();
    } catch (erro) {
      if (context.mounted) avisar(context, erro);
    }
  }

  Future<void> _guardar(BuildContext context, Estado e, Meta m) async {
    final v = await pedirValor(context, 'Guardar mais em "${m.nome}"', ajuda: 'Quanto você guardou agora?');
    if (v == null || v == 0) return;
    await e.banco.salvarMeta(Meta(
        id: m.id,
        nome: m.nome,
        alvo: m.alvo,
        guardado: m.guardado + v,
        prazo: m.prazo,
        usarPoupanca: m.usarPoupanca,
        parte: m.parte,
        criada: m.criada));
    e.mudou();
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    if (telaGrande(context)) return _Computador(e);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
          heroTag: 'meta', onPressed: () => _editar(context, e), icon: const Icon(Icons.add), label: const Text('Meta')),
      body: Legivel(child: FutureBuilder<List<Meta>>(
        future: e.banco.metas(),
        builder: (c, s) {
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          if (s.data!.isEmpty) {
            return const Vazio('🏁', 'Nenhuma meta ainda',
                'Crie uma meta (viagem, reserva, um celular novo...) e acompanhe quanto falta. Com prazo, o app diz quanto guardar por mês.');
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
            if (partesPoupanca(s.data!) > 100.05)
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('As metas somam ${partesPoupanca(s.data!).round()}% da poupança: o mesmo dinheiro conta '
                      'em mais de uma meta. Toque numa meta e diminua a parte dela.'),
                ),
              ),
            for (final m in s.data!) _CartaoMeta(m, () => _editar(context, e, m), () => _guardar(context, e, m)),
          ]);
        },
      )),
    );
  }
}

class _CartaoMeta extends StatelessWidget {
  const _CartaoMeta(this.m, this.editar, this.guardar);
  final Meta m;
  final VoidCallback editar, guardar;
  @override
  Widget build(BuildContext context) {
    String? porMes;
    if (m.prazo != null && m.falta > 0) {
      final h = DateTime.now();
      final meses = ((m.prazo!.year - h.year) * 12 + m.prazo!.month - h.month).clamp(1, 1200);
      porMes = 'Guarde ${brl(m.falta / meses)} por mês para chegar até ${dataLonga(m.prazo!)}';
    }
    return Card(
      child: InkWell(
        onTap: editar,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(m.nome, style: Theme.of(context).textTheme.titleMedium)),
              Text('${(m.progresso * 100).round()}%', style: Theme.of(context).textTheme.titleMedium),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: m.progresso, minHeight: 10),
            ),
            const SizedBox(height: 8),
            Text('${brl(m.juntado)} de ${brl(m.alvo)}${m.falta > 0 ? ' · faltam ${brl(m.falta)}' : ' · 🎉 meta batida!'}'),
            if (m.usarPoupanca)
              Text(
                  '${brl(m.daPoupanca)} vieram da poupança'
                  '${m.parte < 100 ? ' (${m.parte.round()}% de cada transferência)' : ''}',
                  style: Theme.of(context).textTheme.bodySmall),
            if (porMes != null) Text(porMes, style: Theme.of(context).textTheme.bodySmall),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(onPressed: guardar, icon: const Icon(Icons.savings_outlined), label: const Text('Guardei mais')),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Como o texto_meta() do programa.
InlineSpan textoMeta(Meta m, DateTime hoje) {
  if (m.falta <= 0) return const TextSpan(text: '🎉 Meta alcançada!');
  final p = m.prazo;
  if (p == null) return TextSpan(text: 'Faltam ${brl(m.falta)}.');
  if (p.isBefore(DateTime(hoje.year, hoje.month, hoje.day))) {
    return TextSpan(text: 'O prazo passou. Faltam ${brl(m.falta)}.');
  }
  final n = ((p.year - hoje.year) * 12 + p.month - hoje.month).clamp(0, 1200);
  final quando = '${meses[p.month - 1].toLowerCase()} de ${p.year}';
  if (n == 0) return TextSpan(text: 'Faltam ${brl(m.falta)} até o fim de $quando.');
  return TextSpan(children: [
    const TextSpan(text: 'Guarde '),
    TextSpan(text: '${brl(m.falta / n)} por mês', style: const TextStyle(fontWeight: FontWeight.w700)),
    TextSpan(text: ' até $quando (${qtd(n, 'mês', 'meses')}).'),
  ]);
}

class _Computador extends StatefulWidget {
  const _Computador(this.e);
  final Estado e;

  @override
  State<_Computador> createState() => _ComputadorState();
}

class _ComputadorState extends State<_Computador> {
  int _pagina = 0;

  Future<List<(Meta, List<(DateTime, double)>)>> _carregar() async {
    final b = widget.e.banco;
    return [
      for (final m in await b.metas())
        (m, m.usarPoupanca ? await b.transferenciasParaPoupanca(m.criada) : <(DateTime, double)>[])
    ];
  }

  Future<void> _formulario(List<Meta> todas, [Meta? m]) => abrirPainel<void>(
      context: context, builder: (c) => _Formulario(widget.e, todas, m));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return FutureBuilder(
      future: _carregar(),
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final dados = s.data!;
        final metas = [for (final d in dados) d.$1];
        final soma = partesPoupanca(metas);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const TituloPagina('Metas'),
            const SizedBox(height: 14),
            if (metas.isEmpty)
              const Text('🎯 Crie uma meta, como Viagem, Reserva de emergência ou Carro novo: o app mostra quanto já '
                  'juntou e quanto guardar por mês para chegar lá.'),
            if (soma > 100.05) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                    color: const Color(0xFFFBB315).withValues(alpha: .18), borderRadius: BorderRadius.circular(10)),
                child: Text('⚠️ As metas somam ${soma.round()}% da poupança: o mesmo dinheiro está contando em mais '
                    'de uma meta. Em Editar, diminua a parte de cada uma para o total ficar em até 100%.'),
              ),
              const SizedBox(height: 12),
            ],
            if (metas.isNotEmpty)
              Expanded(
                child: LayoutBuilder(builder: (context, lim) {
                  // duas ou três metas lado a lado; o que não couber vai para outra página
                  final colunas = lim.maxWidth >= 1000 ? 3 : 2;
                  final linhas = (lim.maxHeight / 330).floor().clamp(1, 3);
                  final cabem = colunas * linhas;
                  final paginas = (metas.length / cabem).ceil();
                  final atual = _pagina < paginas ? _pagina : paginas - 1;
                  final visiveis = dados.skip(atual * cabem).take(cabem).toList();
                  return Column(children: [
                    for (var i = 0; i < linhas; i++) ...[
                      if (i > 0) const SizedBox(height: 16),
                      Expanded(
                        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (var j = 0; j < colunas; j++) ...[
                            if (j > 0) const SizedBox(width: 16),
                            Expanded(
                              child: i * colunas + j < visiveis.length
                                  ? _cartao(metas, visiveis[i * colunas + j])
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ]),
                      ),
                    ],
                    if (paginas > 1)
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        IconButton(
                            onPressed: atual > 0 ? () => setState(() => _pagina = atual - 1) : null,
                            icon: const Icon(Icons.chevron_left)),
                        Text('Página ${atual + 1} de $paginas', style: t.bodySmall),
                        IconButton(
                            onPressed: atual < paginas - 1 ? () => setState(() => _pagina = atual + 1) : null,
                            icon: const Icon(Icons.chevron_right)),
                      ]),
                  ]);
                }),
              ),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(onPressed: () => _formulario(metas), child: const Text('➕ Nova meta')),
            ),
          ]),
        );
      },
    );
  }

  Widget _cartao(List<Meta> todas, (Meta, List<(DateTime, double)>) d) {
    final (m, transferencias) = d;
    final t = Theme.of(context).textTheme;
    final hoje = DateTime.now();
    final parte = m.parte >= 100 ? 'as transferências' : '${m.parte.round()}% de cada transferência';
    return Container(
      decoration: bordaQuadro(context),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Text(m.nome,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          OutlinedButton(onPressed: () => _formulario(todas, m), child: const Text('Editar')),
        ]),
        const SizedBox(height: 10),
        Text('${brl(m.juntado)} de ${brl(m.alvo)} · ${(m.progresso * 100).round()}%'),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: m.progresso, minHeight: 10, borderRadius: BorderRadius.circular(5)),
        const SizedBox(height: 10),
        Text.rich(textoMeta(m, hoje)),
        const SizedBox(height: 10),
        Expanded(child: _Grafico(m, transferencias, hoje)),
        if (m.usarPoupanca) ...[
          const SizedBox(height: 8),
          Text(
              'Conta o que já tinha guardado (${brl(m.guardado)}) mais $parte para a poupança'
              '${m.criada == null ? '' : ' desde ${dataLonga(m.criada!)}'}.',
              style: t.bodySmall),
        ],
      ]),
    );
  }
}

/// Juntado no fim de cada mês (desde a criação) e o caminho até o alvo no prazo, como graficos.dados_meta().
class _Grafico extends StatelessWidget {
  const _Grafico(this.m, this.transferencias, this.hoje);
  final Meta m;
  final List<(DateTime, double)> transferencias;
  final DateTime hoje;

  static const _verde = Color(0xFF00B894), _cinza = Color(0xFF9AA5B4);

  @override
  Widget build(BuildContext context) {
    final criada = m.criada ?? hoje;
    double x(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(2000)).inDays.toDouble();
    final juntado = <FlSpot>[];
    for (var mes = DateTime(criada.year, criada.month);
        !mes.isAfter(DateTime(hoje.year, hoje.month));
        mes = DateTime(mes.year, mes.month + 1)) {
      var fim = DateTime(mes.year, mes.month + 1, 0);
      if (fim.isAfter(hoje)) fim = hoje;
      final soma = transferencias.where((l) => !l.$1.isAfter(fim)).fold<double>(0, (a, l) => a + l.$2);
      juntado.add(FlSpot(x(fim), m.guardado + soma * m.parte / 100));
    }
    // meta já batida não tem "caminho" a percorrer (a linha descia e saía do quadro)
    final comPrazo = m.prazo != null && m.prazo!.isAfter(criada) && m.guardado < m.alvo;
    final caminho = comPrazo ? [FlSpot(x(criada), m.guardado), FlSpot(x(m.prazo!), m.alvo)] : <FlSpot>[];
    if (juntado.length < 2 && !comPrazo) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme.bodySmall;
    DateTime data(double v) => DateTime.utc(2000).add(Duration(days: v.round()));
    final todos = [...juntado, ...caminho];
    final de = todos.map((p) => p.x).reduce((a, b) => a < b ? a : b);
    final ate = todos.map((p) => p.x).reduce((a, b) => a > b ? a : b);
    Widget legenda(Color cor, String nome) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 14, height: 3, color: cor),
          const SizedBox(width: 6),
          Text(nome, style: t),
        ]);
    return Column(children: [
      Wrap(spacing: 14, children: [legenda(_verde, 'Juntado'), if (comPrazo) legenda(_cinza, 'Caminho até a meta')]),
      const SizedBox(height: 6),
      Expanded(
        child: LineChart(LineChartData(
          minY: 0,
          maxY: m.alvo,
          clipData: const FlClipData.all(),
          minX: de,
          maxX: ate == de ? de + 1 : ate,
          borderData: FlBorderData(show: false),
          gridData: FlGridData(drawVerticalLine: false, horizontalInterval: m.alvo / 4),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 56,
                    interval: m.alvo / 2,
                    getTitlesWidget: (v, meta) => Text(
                        v >= 1000 ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1).replaceAll('.', ',')} mil'
                            : v.round().toString(),
                        style: t))),
            bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    interval: ate == de ? 1 : (ate - de),
                    getTitlesWidget: (v, meta) => SideTitleWidget(
                        meta: meta,
                        fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                        child: Text('${meses[data(v).month - 1].substring(0, 3).toLowerCase()}/${data(v).year % 100}',
                            style: t)))),
          ),
          lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItems: (pontos) => [
                        for (final p in pontos)
                          LineTooltipItem('${dataLonga(data(p.x))}\n${brl(p.y)}',
                              TextStyle(color: p.bar.color, fontWeight: FontWeight.w600))
                      ])),
          lineBarsData: [
            LineChartBarData(spots: juntado, color: _verde, barWidth: 2),
            if (comPrazo)
              LineChartBarData(spots: caminho, color: _cinza, barWidth: 2, dashArray: [5, 4], dotData: const FlDotData(show: false)),
          ],
        )),
      ),
    ]);
  }
}

/// O formulário de meta do programa, com as mesmas explicações.
class _Formulario extends StatefulWidget {
  const _Formulario(this.e, this.todas, this.meta);
  final Estado e;
  final List<Meta> todas;
  final Meta? meta;

  @override
  State<_Formulario> createState() => _FormularioState();
}

class _FormularioState extends State<_Formulario> {
  static String _numero(double v) => brl(v).replaceAll('R\$', '').trim();
  late final m = widget.meta;
  late final _nome = TextEditingController(text: m?.nome ?? '');
  late final _alvo = TextEditingController(text: m == null ? '' : _numero(m!.alvo));
  late final _inicial = TextEditingController(text: m == null ? '' : _numero(m!.guardado));
  late DateTime? _prazo = m?.prazo;
  late final double _outras = partesPoupanca(widget.todas, semId: m?.id);
  late final double _livre = (100 - _outras).clamp(0, 100).toDouble();
  late bool _usar = m?.usarPoupanca ?? _livre > 0;
  late double _parte = (m?.parte ?? (_livre > 0 ? _livre : 100)).clamp(0, 100).toDouble();
  String? _erro;

  Future<void> _salvar() async {
    try {
      await widget.e.banco.salvarMeta(Meta(
          id: m?.id,
          nome: _nome.text,
          alvo: lerValor(_alvo.text) ?? 0,
          guardado: lerValor(_inicial.text) ?? 0,
          prazo: _prazo,
          usarPoupanca: _usar,
          parte: _parte.roundToDouble(),
          criada: m?.criada));
      widget.e.mudou();
      if (mounted) Navigator.pop(context);
    } on ArgumentError catch (erro) {
      setState(() => _erro = '${erro.message}');
    }
  }

  Future<void> _excluir() async {
    final sim = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
              title: const Text('Excluir esta meta?'),
              content: const Text('Excluir esta meta? Não dá para desfazer.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Sim, excluir')),
              ],
            ));
    if (sim != true) return;
    await widget.e.banco.excluirMeta(m!.id!);
    widget.e.mudou();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    InputDecoration campo(String rotulo, {String? dica, String? prefixo}) =>
        InputDecoration(labelText: rotulo, hintText: dica, prefixText: prefixo, border: const OutlineInputBorder());
    Widget comAjuda(Widget w, String ajuda) =>
        Row(children: [Expanded(child: w), const SizedBox(width: 6), Interrogacao(ajuda)]);
    const numero = TextInputType.numberWithOptions(decimal: true);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(m == null ? '➕ Nova meta' : 'Editar meta', style: t.titleLarge),
        const SizedBox(height: 14),
        TextField(controller: _nome, autofocus: m == null, decoration: campo('Nome da meta', dica: 'Ex.: Viagem de férias')),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: TextField(
                  controller: _alvo, keyboardType: numero, decoration: campo('Quanto quer juntar (R\$)'))),
          const SizedBox(width: 12),
          Expanded(
            child: comAjuda(
                InkWell(
                  onTap: () async {
                    final h = DateTime.now();
                    final d = await showDatePicker(
                        context: context,
                        initialDate: _prazo ?? DateTime(h.year + 1, h.month, 1),
                        firstDate: _prazo != null && _prazo!.isBefore(h) ? _prazo! : h,
                        lastDate: DateTime(2100));
                    if (d != null) setState(() => _prazo = d);
                  },
                  child: InputDecorator(
                    decoration: campo('Até quando').copyWith(
                        suffixIcon: _prazo == null
                            ? const Icon(Icons.calendar_month)
                            : IconButton(
                                tooltip: 'Sem prazo',
                                icon: const Icon(Icons.clear),
                                onPressed: () => setState(() => _prazo = null))),
                    child: Text(_prazo == null ? 'dd/mm/aaaa' : dataLonga(_prazo!)),
                  ),
                ),
                'Opcional. Com prazo, o app calcula quanto guardar por mês.'),
          ),
        ]),
        const SizedBox(height: 12),
        TextField(
            controller: _inicial,
            keyboardType: numero,
            decoration: campo('Quanto já tem guardado para isso (R\$)')),
        const SizedBox(height: 8),
        Row(children: [
          Checkbox(value: _usar, onChanged: (v) => setState(() => _usar = v!)),
          const Flexible(child: Text('Somar as transferências para a poupança daqui em diante')),
          const SizedBox(width: 6),
          const Interrogacao('Toda transferência na categoria Poupança, a partir da criação da meta, conta para ela. '
              'Com várias metas, escolha abaixo quanto de cada transferência vai para cada uma.'),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          Flexible(child: Text('Quanto de cada transferência para a poupança vai para esta meta: ${_parte.round()}%')),
          const SizedBox(width: 6),
          const Interrogacao('Ex.: 60% para a Viagem e 40% para a Reserva. Uma transferência de R\$ 100 soma R\$ 60 '
              'numa e R\$ 40 na outra.'),
        ]),
        Slider(
            value: _parte,
            min: 0,
            max: 100,
            divisions: 20,
            label: '${_parte.round()}%',
            onChanged: (v) => setState(() => _parte = v)),
        if (_outras > 0)
          Text(
              'As outras metas já usam ${_outras.round()}% da poupança'
              '${_livre > 0 ? '; sobram ${_livre.round()}%.' : '. Para esta, diminua a parte de alguma delas.'}',
              style: t.bodySmall),
        if (_erro != null) Text(_erro!, style: TextStyle(color: corAlerta(context))),
        const SizedBox(height: 12),
        Row(children: [
          FilledButton(onPressed: _salvar, child: const Text('Salvar meta')),
          const Spacer(),
          if (m != null) TextButton(onPressed: _excluir, child: const Text('🗑️ Excluir meta')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        ]),
      ]),
    );
  }
}
