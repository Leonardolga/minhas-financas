import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../insights.dart';
import '../regras.dart';
import 'comum.dart';
import 'pix.dart';

/// Gráficos: mês a mês, ano a ano, fixas x dia a dia, ritmo do mês e mapa de calor.
class TelaGraficos extends StatelessWidget {
  const TelaGraficos({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return Scaffold(
      appBar: AppBar(title: TituloComMes('Gráficos', mesAno(e.ano, e.mes)), actions: [
        IconButton(onPressed: () => e.mudarMes(-1), icon: const Icon(Icons.chevron_left)),
        IconButton(onPressed: () => e.mudarMes(1), icon: const Icon(Icons.chevron_right)),
      ]),
      body: Legivel(child: FutureBuilder(
        future: Future.wait(
            [mesesAte(e.banco, e.ano, e.mes, 24), ritmoDoMes(e.banco, e.ano, e.mes), mapaDeCalor(e.banco, e.ano, e.mes),
              saldoDasContas(e.banco, e.ano, e.mes, contaId: e.contaId)]),
        builder: (c, s) {
          if (s.hasError) return Center(child: Text('${s.error}'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final meses = s.data![0] as List<MesValores>;
          final ritmo = s.data![1] as (List<double>, List<double>);
          final mapa = s.data![2] as MapaCalor;
          final saldos = s.data![3] as List<(String, List<(int, double)>)>;
          final ultimos = meses.sublist(12);
          if (ultimos.every((m) => m.saidas == 0 && m.entradas == 0)) {
            return const Center(
                child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Lance ou importe alguns meses para ver os gráficos.', textAlign: TextAlign.center)));
          }
          return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            _Secao('Mês a mês', _MesAMes(ultimos)),
            _Secao('Ano a ano', _AnoAAno(meses, e.ano, e.mes)),
            _Secao('Sobrou ou faltou', _Sobra(ultimos)),
            _Secao('Ritmo do mês', _Ritmo(ritmo.$1, ritmo.$2, e.ano, e.mes)),
            _Secao('Contas fixas x dia a dia', _Fixas(ultimos.sublist(6))),
            if (mapa.categorias.isNotEmpty) _Secao('Mapa de calor', _Mapa(mapa)),
            if (saldos.isNotEmpty) _Secao('Saldo das contas', _Saldos(saldos, ultimos)),
            Card(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: ListTile(
                leading: const Icon(Icons.people_outline),
                title: const Text('PIX por pessoa'),
                subtitle: const Text('Quanto recebeu e enviou para cada um'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaPix()))),
              ),
            ),
          ]);
        },
      )),
    );
  }
}

class _Secao extends StatelessWidget {
  const _Secao(this.titulo, this.filho);
  final String titulo;
  final Widget filho;
  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titulo, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            filho,
          ]),
        ),
      );
}

String _curto(double v) {
  if (v.abs() >= 1000) return '${(v / 1000).toStringAsFixed(v.abs() >= 10000 ? 0 : 1).replaceAll('.', ',')} mil';
  return v.round().toString();
}

/// "+12%" em laranja quando o gasto subiu, "−8%" em verde quando caiu.
class _Var extends StatelessWidget {
  const _Var(this.rotulo, this.v, {this.gasto = true});
  final String rotulo;
  final double? v;
  final bool gasto;
  @override
  Widget build(BuildContext context) {
    if (v == null) {
      return Text(rotulo.isEmpty ? 'sem comparação' : '$rotulo: sem dados para comparar',
          style: Theme.of(context).textTheme.bodySmall);
    }
    final subiu = v! > 0;
    final bom = gasto ? !subiu : subiu;
    final pct = '${subiu ? '+' : '−'}${(v!.abs() * 100).round()}%';
    return Text.rich(TextSpan(children: [
      if (rotulo.isNotEmpty) TextSpan(text: '$rotulo: '),
      TextSpan(
          text: pct,
          style: TextStyle(fontWeight: FontWeight.w600, color: bom ? corEntrada(context) : corSaida(context))),
    ]));
  }
}

Widget _legenda(BuildContext c, List<(Color, String)> itens) => Wrap(spacing: 16, children: [
      for (final (cor, t) in itens)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 6),
          Text(t, style: Theme.of(c).textTheme.bodySmall),
        ]),
    ]);

FlTitlesData _titulos(BuildContext c, List<String> rotulos, {int passo = 1}) => FlTitlesData(
      topTitles: const AxisTitles(),
      rightTitles: const AxisTitles(),
      leftTitles: AxisTitles(
          sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 48,
              getTitlesWidget: (v, m) => v == m.max
                  ? const SizedBox.shrink()
                  : SizedBox(
                      width: 44,
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(_curto(v), maxLines: 1, style: Theme.of(c).textTheme.labelSmall))))),
      bottomTitles: AxisTitles(
          sideTitles: SideTitles(
              showTitles: true,
              interval: 1,
              getTitlesWidget: (v, m) {
                final i = v.toInt();
                if (i < 0 || i >= rotulos.length || i % passo != 0) return const SizedBox.shrink();
                return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(rotulos[i], style: Theme.of(c).textTheme.labelSmall));
              })),
    );

FlGridData _grade(BuildContext c) => FlGridData(
    drawVerticalLine: false,
    getDrawingHorizontalLine: (_) => FlLine(color: Theme.of(c).dividerColor.withValues(alpha: .4), strokeWidth: 1));

String _abrev(int mes) => meses[mes - 1].substring(0, 3);

class _MesAMes extends StatelessWidget {
  const _MesAMes(this.m);
  final List<MesValores> m;
  @override
  Widget build(BuildContext context) {
    final atual = m.last, antes = m[m.length - 2];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Var('Gastos vs ${meses[antes.mes - 1]}', variacao(atual.saidas, antes.saidas)),
      const SizedBox(height: 12),
      SizedBox(
        height: 200,
        child: BarChart(BarChartData(
          gridData: _grade(context),
          borderData: FlBorderData(show: false),
          titlesData: _titulos(context, [for (final x in m) _abrev(x.mes)], passo: 2),
          barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                  getTooltipItem: (g, gi, rod, ri) => BarTooltipItem(
                      '${_abrev(m[g.x].mes)}/${m[g.x].ano}\n${ri == 0 ? 'Entrou' : 'Saiu'} ${brl(rod.toY)}',
                      const TextStyle(color: Colors.white, fontSize: 12)))),
          barGroups: [
            for (var i = 0; i < m.length; i++)
              BarChartGroupData(x: i, barsSpace: 2, barRods: [
                BarChartRodData(
                    toY: m[i].entradas,
                    width: 6,
                    color: corEntrada(context),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3))),
                BarChartRodData(
                    toY: m[i].saidas,
                    width: 6,
                    color: corSaida(context),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3))),
              ]),
          ],
        )),
      ),
      const SizedBox(height: 8),
      _legenda(context, [(corEntrada(context), 'Entrou'), (corSaida(context), 'Saiu')]),
    ]);
  }
}

class _AnoAAno extends StatelessWidget {
  const _AnoAAno(this.m, this.ano, this.mes);
  final List<MesValores> m; // 24 meses
  final int ano, mes;
  @override
  Widget build(BuildContext context) {
    double soma(int a, double Function(MesValores) f) =>
        m.where((x) => x.ano == a && x.mes <= mes).fold(0.0, (s, x) => s + f(x));
    final gAtual = soma(ano, (x) => x.saidas), gAntes = soma(ano - 1, (x) => x.saidas);
    final eAtual = soma(ano, (x) => x.entradas), eAntes = soma(ano - 1, (x) => x.entradas);
    final mesmoMesAntes = m[11];
    final periodo = mes == 1 ? 'janeiro' : 'jan a ${_abrev(mes).toLowerCase()}';
    final t = Theme.of(context).textTheme;
    Widget linha(String a, double atual, double antes, {bool gasto = true}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(a, style: const TextStyle(fontWeight: FontWeight.w600))),
              _Var('', variacao(atual, antes), gasto: gasto),
            ]),
            Text('$ano: ${brl(atual)}', style: t.bodySmall),
            Text('${ano - 1}: ${antes > 0 ? brl(antes) : 'sem lançamentos'}', style: t.bodySmall),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('De $periodo, comparado com o mesmo período de ${ano - 1}:', style: t.bodySmall),
      linha('Gastos', gAtual, gAntes),
      linha('Entradas', eAtual, eAntes, gasto: false),
      const Divider(),
      _Var('Gastos de ${meses[mes - 1]} vs ${meses[mes - 1]} de ${ano - 1}',
          variacao(m.last.saidas, mesmoMesAntes.saidas)),
    ]);
  }
}

class _Ritmo extends StatelessWidget {
  const _Ritmo(this.atual, this.media, this.ano, this.mes);
  final List<double> atual, media;
  final int ano, mes;
  @override
  Widget build(BuildContext context) {
    final hoje = DateTime.now();
    final corrente = hoje.year == ano && hoje.month == mes;
    final ate = corrente ? hoje.day : atual.length;
    final t = Theme.of(context).textTheme;
    final dif = media.isEmpty ? null : atual[ate - 1] - media[ate - 1];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          dif == null
              ? 'Gasto acumulado dia a dia no mês.'
              : 'Até o dia $ate: ${brl(atual[ate - 1])}, '
                  '${dif.abs() < 1 ? 'igual à' : '${brl(dif.abs())} ${dif > 0 ? 'acima' : 'abaixo'} da'} média dos meses anteriores.',
          style: t.bodyMedium),
      const SizedBox(height: 12),
      SizedBox(
        height: 180,
        child: LineChart(LineChartData(
          gridData: _grade(context),
          borderData: FlBorderData(show: false),
          minY: 0,
          titlesData: _titulos(context, [for (var d = 1; d <= atual.length; d++) '$d'], passo: 5),
          lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                  getTooltipItems: (ps) => [
                        for (final p in ps)
                          LineTooltipItem('${p.barIndex == 0 ? 'Este mês' : 'Média'} dia ${p.x.toInt() + 1}: ${brl(p.y)}',
                              const TextStyle(color: Colors.white, fontSize: 12))
                      ])),
          lineBarsData: [
            LineChartBarData(
                spots: [for (var i = 0; i < ate; i++) FlSpot(i.toDouble(), atual[i])],
                color: corSaida(context),
                barWidth: 2,
                dotData: const FlDotData(show: false)),
            if (media.isNotEmpty)
              LineChartBarData(
                  spots: [for (var i = 0; i < media.length; i++) FlSpot(i.toDouble(), media[i])],
                  color: Theme.of(context).hintColor,
                  barWidth: 2,
                  dashArray: [5, 4],
                  dotData: const FlDotData(show: false)),
          ],
        )),
      ),
      const SizedBox(height: 8),
      _legenda(context, [
        (corSaida(context), 'Este mês'),
        if (media.isNotEmpty) (Theme.of(context).hintColor, 'Média dos 3 meses anteriores'),
      ]),
    ]);
  }
}

class _Sobra extends StatelessWidget {
  const _Sobra(this.m);
  final List<MesValores> m;
  @override
  Widget build(BuildContext context) {
    final verde = corEntrada(context), vermelho = Theme.of(context).colorScheme.error;
    final media = m.fold<double>(0, (a, x) => a + x.entradas - x.saidas) / m.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 180,
        child: BarChart(BarChartData(
          gridData: _grade(context),
          borderData: FlBorderData(show: false),
          titlesData: _titulos(context, [for (final x in m) _abrev(x.mes)], passo: 2),
          barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(getTooltipItem: (g, gi, rod, ri) {
            final v = m[g.x].entradas - m[g.x].saidas;
            return BarTooltipItem('${v < 0 ? 'Faltou' : 'Sobrou'} ${brl(v.abs())}',
                const TextStyle(color: Colors.white, fontSize: 12));
          })),
          barGroups: [
            for (var i = 0; i < m.length; i++)
              BarChartGroupData(x: i, barRods: [
                BarChartRodData(
                    toY: m[i].entradas - m[i].saidas,
                    width: 14,
                    color: m[i].entradas >= m[i].saidas ? verde : vermelho,
                    borderRadius: BorderRadius.circular(3)),
              ]),
          ],
        )),
      ),
      const SizedBox(height: 8),
      _legenda(context, [(verde, 'Sobrou'), (vermelho, 'Faltou')]),
      const SizedBox(height: 4),
      Text('Entradas menos saídas de cada mês. Média do período: ${brl(media)} por mês.',
          style: Theme.of(context).textTheme.bodySmall),
    ]);
  }
}

class _Saldos extends StatelessWidget {
  const _Saldos(this.contas, this.m);
  final List<(String, List<(int, double)>)> contas; // (conta, [(posição do mês, saldo no fim)])
  final List<MesValores> m;
  @override
  Widget build(BuildContext context) {
    const cores = [Color(0xFF257DE0), Color(0xFFE8833A), Color(0xFF2E9E6A), Color(0xFFC94F7C), Color(0xFF8A63D2)];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 180,
        child: LineChart(LineChartData(
          minX: 0,
          maxX: m.length - 1,
          gridData: _grade(context),
          borderData: FlBorderData(show: false),
          titlesData: _titulos(context, [for (final x in m) _abrev(x.mes)], passo: 2),
          lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                  getTooltipItems: (pontos) => [
                        for (final p in pontos)
                          LineTooltipItem('${contas[p.barIndex].$1} ${brl(p.y)}',
                              const TextStyle(color: Colors.white, fontSize: 12))
                      ])),
          lineBarsData: [
            for (final (i, (_, pontos)) in contas.indexed)
              LineChartBarData(
                  color: cores[i % cores.length],
                  barWidth: 2,
                  spots: [for (final (x, v) in pontos) FlSpot(x.toDouble(), v)]),
          ],
        )),
      ),
      const SizedBox(height: 8),
      _legenda(context, [for (final (i, (nome, _)) in contas.indexed) (cores[i % cores.length], nome)]),
      const SizedBox(height: 4),
      Text('Saldo no fim de cada mês, calculado a partir do saldo do último extrato. Lançamentos que faltam no app '
          'deixam a conta aproximada.', style: Theme.of(context).textTheme.bodySmall),
    ]);
  }
}

class _Fixas extends StatelessWidget {
  const _Fixas(this.m);
  final List<MesValores> m;
  @override
  Widget build(BuildContext context) {
    final corFixa = Theme.of(context).colorScheme.primary;
    final corDia = corSaida(context);
    final fundo = Theme.of(context).colorScheme.surfaceContainerLow;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Fixas: moradia, internet, assinaturas, seguros, escola e parcelas do cartão. '
          'O resto é o dia a dia, onde dá para controlar.', style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 12),
      SizedBox(
        height: 180,
        child: BarChart(BarChartData(
          gridData: _grade(context),
          borderData: FlBorderData(show: false),
          titlesData: _titulos(context, [for (final x in m) _abrev(x.mes)]),
          barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                  getTooltipItem: (g, gi, rod, ri) => BarTooltipItem(
                      'Fixas ${brl(m[g.x].fixas)}\nDia a dia ${brl(m[g.x].diaADia)}',
                      const TextStyle(color: Colors.white, fontSize: 12)))),
          barGroups: [
            for (var i = 0; i < m.length; i++)
              BarChartGroupData(x: i, barRods: [
                BarChartRodData(
                  toY: m[i].saidas,
                  width: 18,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  rodStackItems: [
                    BarChartRodStackItem(0, m[i].fixas, corFixa, borderSide: BorderSide(color: fundo, width: 1)),
                    BarChartRodStackItem(m[i].fixas, m[i].saidas, corDia, borderSide: BorderSide(color: fundo, width: 1)),
                  ],
                ),
              ]),
          ],
        )),
      ),
      const SizedBox(height: 8),
      _legenda(context, [(corFixa, 'Fixas'), (corDia, 'Dia a dia')]),
    ]);
  }
}

class _Mapa extends StatelessWidget {
  const _Mapa(this.m);
  final MapaCalor m;

  Color _cor(BuildContext c, int f) {
    final escuro = Theme.of(c).brightness == Brightness.dark;
    const claro = [Color(0xFF3B78C4), Color(0xFFA9C8EC), Color(0xFFE4E4E4), Color(0xFFF7BE95), Color(0xFFD4591F)];
    const noturno = [Color(0xFF5B95DB), Color(0xFF2F4A6B), Color(0xFF3A3A3A), Color(0xFF7A4A2A), Color(0xFFF0915F)];
    return (escuro ? noturno : claro)[f + 2];
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Color texto(int f) =>
        f.abs() == 2 ? (Theme.of(context).brightness == Brightness.dark ? Colors.black : Colors.white) : t.bodySmall!.color!;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Cada categoria comparada com a média dela mesma nestes meses.', style: t.bodySmall),
      const SizedBox(height: 10),
      Row(children: [
        const SizedBox(width: 96),
        for (final (_, mes) in m.meses)
          Expanded(
              child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(_abrev(mes), style: t.labelSmall)))),
      ]),
      for (final cat in m.categorias)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(children: [
            SizedBox(
                width: 96,
                child: Text('${iconeCategoria(cat)} $cat', overflow: TextOverflow.ellipsis, style: t.bodySmall)),
            for (var i = 0; i < m.meses.length; i++)
              Expanded(
                child: Tooltip(
                  message: '$cat · ${meses[m.meses[i].$2 - 1]}: ${brl(m.valores[cat]![i])} (média ${brl(m.media(cat))})',
                  triggerMode: TooltipTriggerMode.tap,
                  child: Container(
                    height: 30,
                    margin: const EdgeInsets.all(1),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: m.valores[cat]![i] <= 0 ? Colors.transparent : _cor(context, m.faixa(cat, i)),
                        borderRadius: BorderRadius.circular(4)),
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                          m.valores[cat]![i] <= 0
                              ? '–'
                              : m.valores[cat]![i] < 1
                                  ? '<1'
                                  : _curto(m.valores[cat]![i]),
                          maxLines: 1,
                          style: TextStyle(fontSize: 10, color: texto(m.faixa(cat, i)))),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      const SizedBox(height: 10),
      Wrap(spacing: 10, runSpacing: 4, children: [
        for (final (f, nome) in [(-2, 'bem abaixo'), (-1, 'abaixo'), (0, 'normal'), (1, 'acima'), (2, 'bem acima')])
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: _cor(context, f), borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 4),
            Text(nome, style: t.labelSmall),
          ]),
      ]),
    ]);
  }
}
