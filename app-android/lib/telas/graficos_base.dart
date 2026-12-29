// Peças dos gráficos do computador, nas cores do programa: barras, linhas, rosca, abas e legenda.
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../formato.dart';
import '../painel_dados.dart' show fatiasDaRosca;

const azul = Color(0xFF257DE0), laranja = Color(0xFFF47230), verde = Color(0xFF00B894),
    vermelho = Color(0xFFEC4647), cinza = Color(0xFF9AA5B4), amarelo = Color(0xFFF2A600);

const paleta = [azul, laranja, verde, amarelo, Color(0xFFEE7FAC), Color(0xFF008A17), Color(0xFF6A4CE2), vermelho];

const _corDaCategoria = <String, int?>{
  'Alimentação': 1, 'Mercado': 2, 'Moradia': 5, 'Farmácia': 4, 'Saúde': 7, 'Pet': 3, 'Carro': 0, 'Transporte': 0,
  'Cartão de crédito': 6, 'Internet/Celular': 0, 'PIX': 2, 'Educação': 6, 'Lazer': 3, 'Assinaturas': 5,
  'Compras': 4, 'Contas e serviços': 3, 'Outras despesas': null, 'Salário': 0, 'Jogos': 6, 'Eletrônicos': 0,
  'Mangás': 7, 'Mercado Livre': 3, 'Poupança': 2, 'Provável poupança': 2, 'Demais': null,
};

/// Cada categoria com a sua cor; duas iguais no mesmo gráfico: a segunda passa para a próxima livre.
List<Color> coresDe(List<String> nomes) {
  final usadas = <Color>{};
  return [
    for (final n in nomes)
      () {
        const neutro = Color(0xFF8B95A3);
        final i = _corDaCategoria.containsKey(n) ? _corDaCategoria[n] : n.codeUnits.fold(0, (a, c) => a + c) % 8;
        var c = i == null ? neutro : paleta[i];
        if (c != neutro && usadas.contains(c)) {
          c = paleta.firstWhere((p) => !usadas.contains(p), orElse: () => neutro);
        }
        usadas.add(c);
        return c;
      }()
  ];
}

const mesesCurtos = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
String rotuloMes(int ano, int mes) => '${mesesCurtos[mes - 1]}/${'$ano'.substring(2)}';

String valorCurto(double v) {
  if (v.abs() >= 1000) return '${(v / 1000).toStringAsFixed(v.abs() >= 10000 ? 0 : 1).replaceAll('.', ',')} mil';
  return v.round().toString();
}

/// Os botões de escolha (o segmented_control do programa).
class Abas extends StatelessWidget {
  const Abas(this.nomes, this.atual, this.aoMudar, {super.key});
  final List<String> nomes;
  final int atual;
  final ValueChanged<int> aoMudar;

  @override
  Widget build(BuildContext context) => Align(
        widthFactor: 1,
        alignment: Alignment.centerLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [for (final (i, n) in nomes.indexed) ButtonSegment(value: i, label: Text(n))],
            selected: {atual},
            onSelectionChanged: (s) => aoMudar(s.first),
          ),
        ),
      );
}

class Legenda extends StatelessWidget {
  const Legenda(this.itens, {super.key});
  final List<(Color, String)> itens;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 16, runSpacing: 2, children: [
        for (final (cor, t) in itens)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 12, height: 12, decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 6),
            Text(t, style: Theme.of(context).textTheme.bodySmall),
          ]),
      ]);
}

/// Título de um gráfico (o st.subheader).
class Subtitulo extends StatelessWidget {
  const Subtitulo(this.texto, {super.key});
  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(texto, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      );
}

Widget legendaPequena(BuildContext c, String texto) =>
    Text(texto, style: Theme.of(c).textTheme.bodySmall?.copyWith(color: Theme.of(c).colorScheme.onSurfaceVariant));

FlTitlesData _eixos(BuildContext c, List<String> x, {int passo = 1}) => FlTitlesData(
      topTitles: const AxisTitles(),
      rightTitles: const AxisTitles(),
      leftTitles: AxisTitles(
          sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 56,
              getTitlesWidget: (v, m) => v == m.max || v == m.min && v < 0
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(valorCurto(v),
                          textAlign: TextAlign.right, maxLines: 1, style: Theme.of(c).textTheme.labelSmall)))),
      bottomTitles: AxisTitles(
          sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              interval: 1,
              getTitlesWidget: (v, m) {
                final i = v.round();
                if (i < 0 || i >= x.length || i % passo != 0 || (v - i).abs() > .01) return const SizedBox.shrink();
                return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(x[i], maxLines: 1, style: Theme.of(c).textTheme.labelSmall));
              })),
    );

FlGridData _grade(BuildContext c) => FlGridData(
    drawVerticalLine: false,
    getDrawingHorizontalLine: (_) => FlLine(color: Theme.of(c).dividerColor.withValues(alpha: .35), strokeWidth: 1));

Color _fundoDica(BuildContext c) => Theme.of(c).colorScheme.inverseSurface;
TextStyle _textoDica(BuildContext c) => TextStyle(color: Theme.of(c).colorScheme.onInverseSurface, fontSize: 12);

class Serie {
  const Serie(this.nome, this.cor, this.valores, {this.tracejada = false});
  final String nome;
  final Color cor;
  final List<double> valores;
  final bool tracejada;
}

/// Barras lado a lado (ou empilhadas). [marcas] põe um traço em cada mês (as entradas, nas contas fixas).
class Barras extends StatelessWidget {
  const Barras(this.x, this.series,
      {super.key, this.empilhado = false, this.marcas, this.coresPorBarra, this.valoresEmCima = false, this.media,
      this.legenda = true});
  final List<String> x;
  final List<Serie> series;
  final bool empilhado, valoresEmCima, legenda;
  final List<double>? marcas;
  final List<Color>? coresPorBarra;
  final double? media;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme.labelSmall!;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (legenda)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Legenda([
            for (final s in series) (s.cor, s.nome),
            if (marcas != null) (Theme.of(context).colorScheme.onSurface, 'Entradas (traço)'),
          ]),
        ),
      Expanded(
        child: LayoutBuilder(builder: (context, lim) {
          final grupos = x.isEmpty ? 1 : x.length;
          final porGrupo = empilhado ? 1 : series.length;
          final largura = ((lim.maxWidth - 70) / grupos / porGrupo * .6).clamp(5.0, 42.0);
          var maximo = 0.0, minimo = 0.0;
          for (var i = 0; i < x.length; i++) {
            final vs = [for (final s in series) s.valores[i]];
            final topo = empilhado ? vs.fold(0.0, (a, v) => a + v) : vs.fold(0.0, (a, v) => v > a ? v : a);
            if (topo > maximo) maximo = topo;
            for (final v in vs) {
              if (v < minimo) minimo = v;
            }
            if (marcas != null && marcas![i] > maximo) maximo = marcas![i];
          }
          if (maximo == 0 && minimo == 0) maximo = 1;
          return BarChart(BarChartData(
            alignment: BarChartAlignment.spaceAround,
            maxY: maximo * 1.15,
            minY: minimo < 0 ? (minimo * 1.2 < -maximo * .15 ? minimo * 1.2 : -maximo * .15) : 0,
            gridData: _grade(context),
            borderData: FlBorderData(show: false),
            titlesData: _eixos(context, x, passo: x.length > 18 ? 2 : 1),
            extraLinesData: ExtraLinesData(horizontalLines: [
              if (minimo < 0) HorizontalLine(y: 0, color: cinza, strokeWidth: 1),
              if (media != null)
                HorizontalLine(
                    y: media!, color: Theme.of(context).colorScheme.onSurface, strokeWidth: 1, dashArray: [4, 4]),
            ]),
            barTouchData: BarTouchData(
                handleBuiltInTouches: !valoresEmCima,
                touchTooltipData: BarTouchTooltipData(
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    tooltipPadding: valoresEmCima ? EdgeInsets.zero : const EdgeInsets.all(8),
                    tooltipMargin: valoresEmCima ? 2 : 8,
                    getTooltipColor: (_) => valoresEmCima ? Colors.transparent : _fundoDica(context),
                    getTooltipItem: (g, gi, rod, ri) {
                      final i = g.x;
                      if (valoresEmCima) {
                        final v = series.first.valores[i];
                        return BarTooltipItem(v == 0 ? '' : brl(v), texto);
                      }
                      final t = empilhado
                          ? [
                              x[i],
                              for (final s in series) '${s.nome}: ${brl(s.valores[i])}',
                              if (marcas != null) 'Entradas: ${brl(marcas![i])}',
                            ].join('\n')
                          : '${x[i]}\n${series[ri].nome}: ${brl(series[ri].valores[i])}';
                      return BarTooltipItem(t, _textoDica(context));
                    })),
            barGroups: [
              for (var i = 0; i < x.length; i++)
                BarChartGroupData(
                  x: i,
                  barsSpace: 2,
                  showingTooltipIndicators: valoresEmCima ? const [0] : const [],
                  barRods: empilhado
                      ? [
                          () {
                            var base = 0.0;
                            final partes = <BarChartRodStackItem>[];
                            for (final s in series) {
                              partes.add(BarChartRodStackItem(base, base + s.valores[i], s.cor));
                              base += s.valores[i];
                            }
                            return BarChartRodData(
                              toY: base,
                              width: largura,
                              color: Colors.transparent,
                              rodStackItems: partes,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                              backDrawRodData: BackgroundBarChartRodData(show: false),
                            );
                          }(),
                          if (marcas != null)
                            BarChartRodData(
                                fromY: marcas![i] - maximo * .006,
                                toY: marcas![i] + maximo * .006,
                                width: largura * 1.4,
                                color: Theme.of(context).colorScheme.onSurface,
                                borderRadius: BorderRadius.zero),
                        ]
                      : [
                          for (final s in series)
                            BarChartRodData(
                                toY: s.valores[i],
                                width: largura,
                                color: coresPorBarra?[i] ?? s.cor,
                                borderRadius: s.valores[i] >= 0
                                    ? const BorderRadius.vertical(top: Radius.circular(4))
                                    : const BorderRadius.vertical(bottom: Radius.circular(4))),
                        ],
                  groupVertically: empilhado, // o traço das entradas fica em cima da própria barra
                ),
            ],
          ));
        }),
      ),
    ]);
  }
}

class Linhas extends StatelessWidget {
  const Linhas(this.x, this.series, {super.key, this.passo = 1, this.pontos = false});
  final List<String> x;
  final List<Serie> series; // valores mais curtos que x param antes do fim; NaN = sem ponto
  final int passo;
  final bool pontos;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(bottom: 6), child: Legenda([for (final s in series) (s.cor, s.nome)])),
        Expanded(
          child: LineChart(LineChartData(
            minX: 0,
            maxX: x.length <= 1 ? 1 : x.length - 1,
            gridData: _grade(context),
            borderData: FlBorderData(show: false),
            titlesData: _eixos(context, x, passo: passo),
            lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipColor: (_) => _fundoDica(context),
                    getTooltipItems: (ps) => [
                          for (final p in ps)
                            LineTooltipItem(
                                '${series[p.barIndex].nome} (${x[p.x.round()]}): ${brl(p.y)}', _textoDica(context))
                        ])),
            lineBarsData: [
              for (final s in series)
                LineChartBarData(
                    color: s.cor,
                    barWidth: 2,
                    dashArray: s.tracejada ? [5, 4] : null,
                    dotData: FlDotData(show: pontos),
                    spots: [
                      for (var i = 0; i < s.valores.length; i++)
                        s.valores[i].isNaN ? FlSpot.nullSpot : FlSpot(i.toDouble(), s.valores[i])
                    ]),
            ],
          )),
        ),
      ]);
}

/// A rosca do programa: no máximo 8 fatias, o total no meio e a legenda ao lado.
class Rosca extends StatefulWidget {
  const Rosca(this.itens, this.centro, {super.key, this.antes, this.icone, this.destaque, this.aoAbrir});
  final String? destaque; // fatia que abre ao ser clicada
  final VoidCallback? aoAbrir;
  final List<(String, double)> itens; // do maior para o menor
  final String centro;
  final Map<String, double>? antes; // para o "vs mês anterior" na dica
  final String Function(String)? icone;

  @override
  State<Rosca> createState() => _RoscaState();
}

class _RoscaState extends State<Rosca> {
  int _qual = -1; // fatia com o mouse em cima

  @override
  Widget build(BuildContext context) {
    final centro = widget.centro, icone = widget.icone;
    final lista = fatiasDaRosca(widget.itens, widget.destaque);
    bool abre(int i) => widget.aoAbrir != null && i >= 0 && i < lista.length && lista[i].$1 == widget.destaque;
    final total = lista.fold(0.0, (a, e) => a + e.$2);
    final cores = coresDe([for (final e in lista) e.$1]);
    String parte(double v) => total <= 0 || v / total < .01 ? '<1%' : '${(v / total * 100).round()}%';
    final t = Theme.of(context).textTheme;
    final qual = _qual < lista.length ? _qual : -1;
    String variacao((String, double) e) {
      final antes = widget.antes?[e.$1];
      if (widget.antes == null || e.$1 == 'Demais') return '';
      if (antes == null || antes == 0) return 'novo';
      final v = (e.$2 - antes) / antes * 100;
      if (v.round() == 0) return 'igual ao mês anterior';
      return '${v >= 0 ? '▲' : '▼'} ${v.abs().round()}% vs mês anterior';
    }
    return LayoutBuilder(builder: (context, lim) {
      final lado = [lim.maxHeight, lim.maxWidth * .5].reduce((a, b) => a < b ? a : b).clamp(120.0, 440.0);
      final letra = (lado / 320 * 12).clamp(12.0, 15.0); // acompanha o tamanho da rosca
      return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(
          width: lado,
          height: lado,
          child: Stack(alignment: Alignment.center, children: [
            PieChart(PieChartData(
              centerSpaceRadius: lado * .29,
              sectionsSpace: 2,
              startDegreeOffset: -90,
              pieTouchData: PieTouchData(touchCallback: (ev, r) {
                final i = ev.isInterestedForInteractions ? r?.touchedSection?.touchedSectionIndex ?? -1 : -1;
                if (i != _qual) setState(() => _qual = i);
                if (ev is FlTapUpEvent && abre(r?.touchedSection?.touchedSectionIndex ?? -1)) widget.aoAbrir!();
              }),
              sections: [
                for (final (i, e) in lista.indexed)
                  PieChartSectionData(
                      value: e.$2,
                      color: cores[i],
                      radius: lado * (i == qual ? .21 : .19),
                      // a legenda em cima da própria fatia (nas fininhas não cabe)
                      showTitle: total > 0 && e.$2 / total >= .05,
                      title: '${icone?.call(e.$1) ?? ''}\n${parte(e.$2)}'.trim(),
                      titleStyle: TextStyle(
                          fontFamily: 'SourceSans', fontSize: letra, fontWeight: FontWeight.w700, color: Colors.white,
                          height: 1.1, shadows: const [Shadow(blurRadius: 3)])),
              ],
            )),
            SizedBox(
              width: lado * .54,
              child: IgnorePointer(
                child: qual < 0
                    ? Text(centro,
                        textAlign: TextAlign.center, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700))
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(lista[qual].$1, maxLines: 2, textAlign: TextAlign.center, style: t.bodySmall),
                        FittedBox(
                            child: Text(brl(lista[qual].$2),
                                style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
                        Text('${parte(lista[qual].$2)} do total', style: t.bodySmall),
                        if (variacao(lista[qual]).isNotEmpty)
                          FittedBox(child: Text(variacao(lista[qual]), style: t.bodySmall)),
                      ]),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (i, e) in lista.indexed)
              Flexible(
                child: Tooltip(
                  message: '${e.$1}: ${brl(e.$2)} (${parte(e.$2)})',
                  child: InkWell(
                    onTap: abre(i) ? widget.aoAbrir : null,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                    padding: EdgeInsets.symmetric(vertical: 3, horizontal: abre(i) ? 6 : 0),
                    decoration: abre(i)
                        ? BoxDecoration(
                            color: azul.withValues(alpha: .14),
                            border: Border.all(color: azul),
                            borderRadius: BorderRadius.circular(8))
                        : null,
                    child: Row(children: [
                      Container(width: 11, height: 11, decoration: BoxDecoration(color: cores[i], shape: BoxShape.circle)),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text.rich(
                              // o nome curto para o "›" caber também em janela estreita
                              TextSpan(text: '${icone?.call(e.$1) ?? ''} ${abre(i) ? 'Cartão' : e.$1}', children: [
                                if (abre(i))
                                  const TextSpan(
                                      text: ' ›', style: TextStyle(color: azul, fontWeight: FontWeight.w700)),
                              ]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis)),
                      Text('${brl(e.$2)}  ·  ${parte(e.$2)}', style: t.bodySmall),
                    ]),
                  ),
                  ),
                ),
              ),
          ]),
        ),
      ]);
    });
  }
}
