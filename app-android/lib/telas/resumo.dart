import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../cores.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import '../insights.dart';
import '../regras.dart';
import 'analises.dart';
import 'cartao.dart';
import 'contas.dart';
import 'copia.dart';
import 'graficos.dart';
import 'lancamentos.dart';

/// Cores das fatias, sempre na mesma ordem (maior gasto = 1ª cor). O resto vira "Outras".
const coresFatias = [
  Color(0xFF257DE0), Color(0xFFE8833A), Color(0xFF2E9E6B), Color(0xFFC94F7C),
  Color(0xFF8A63D2), Color(0xFFD4B13A),
];
const corOutras = Color(0xFF9AA3AD);

class TelaResumo extends StatelessWidget {
  const TelaResumo({super.key});
  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder<ResumoMes>(
      future: e.banco.resumo(e.ano, e.mes, contaId: e.contaId),
      builder: (c, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final r = s.data!;
        final cores = Theme.of(context).colorScheme;
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
          Align(alignment: Alignment.centerLeft, child: FiltroConta(e)),
          Row(children: [
            Expanded(child: _Cartao('Entrou', brl(r.entradas), corEntrada(context), Icons.arrow_downward)),
            const SizedBox(width: 8),
            Expanded(child: _Cartao('Saiu', brl(r.saidas), corSaida(context), Icons.arrow_upward)),
          ]),
          const SizedBox(height: 8),
          _Cartao(r.saldo >= 0 ? 'Sobrou' : 'Faltou', brl(r.saldo.abs()),
              r.saldo >= 0 ? cores.primary : cores.error, Icons.account_balance_wallet_outlined, grande: true),
          if (r.cartao != 0)
            Card(
              child: ListTile(
                leading: const Icon(Icons.credit_card),
                title: Text('Fatura do cartão: ${brl(r.cartao)}'),
                subtitle: const Text('Os gastos dela estão nas categorias abaixo. Toque para ver as compras.'),
                onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaCartao()))),
              ),
            ),
          FutureBuilder<bool>(
            future: lembrarCopia(e.banco),
            builder: (c, s) => s.data == true
                ? Card(
                    child: ListTile(
                      leading: const Icon(Icons.cloud_upload_outlined),
                      title: const Text('Hora de guardar a cópia no Drive'),
                      subtitle: const Text('Faz uma semana (ou mais) desde a última. Toque para fazer agora.'),
                      onTap: () async {
                        if (await fazerCopia(context, e.banco)) e.mudou();
                      },
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          _AvisoOrcamento(e),
          _Avisos(e),
          if (e.contaId == null) _PorConta(e),
          const SizedBox(height: 20),
          if (r.quantidade == 0)
            _Vazio()
          else if (r.saidasPorCategoria.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Text('Nenhuma saída neste mês.', textAlign: TextAlign.center))
          else ...[
            Text('Para onde foi o dinheiro', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _Rosca(r),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaGraficos()))),
                  icon: const Icon(Icons.bar_chart),
                  label: const Text('Gráficos'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaAnalises()))),
                  icon: const Icon(Icons.insights),
                  label: const Text('Análises'),
                ),
              ),
            ]),
          ],
        ]);
      },
    );
  }
}

/// Transferências entre contas para confirmar e cobranças estranhas do mês.
class _Avisos extends StatelessWidget {
  const _Avisos(this.e);
  final Estado e;
  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: Future.wait([e.banco.transferenciasEntreContas(), cobrancasParaConferir(e.banco, e.ano, e.mes)]),
        builder: (c, s) {
          if (!s.hasData) return const SizedBox.shrink();
          final pares = s.data![0] as List<ParTransferencia>;
          final cob = s.data![1] as List<Cobranca>;
          void abrir(Widget t) =>
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: t)));
          return Column(children: [
            if (pares.isNotEmpty)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: Text('${pares.length} possível(is) transferência(s) entre suas contas'),
                  subtitle: const Text('Confirme para não contar como gasto. Toque para ver.'),
                  onTap: () => abrir(const TelaContas()),
                ),
              ),
            if (cob.isNotEmpty)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.search),
                  title: Text('${cob.length} cobrança(s) para conferir'),
                  subtitle: Text(cob.take(2).map((x) => '${x.nome}: ${x.texto}').join('\n'),
                      maxLines: 3, overflow: TextOverflow.ellipsis),
                  onTap: () => abrir(const TelaAnalises()),
                ),
              ),
          ]);
        },
      );
}

/// Entrou e saiu por conta (só com 2 contas ou mais).
class _PorConta extends StatelessWidget {
  const _PorConta(this.e);
  final Estado e;
  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, (double, double)>>(
        future: e.banco.porConta(e.ano, e.mes),
        builder: (c, s) {
          final m = s.data ?? const {};
          if (m.length < 2) return const SizedBox.shrink();
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Por conta', style: Theme.of(context).textTheme.titleSmall),
                for (final x in m.entries)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(children: [
                      Expanded(child: Text(x.key)),
                      Text('+${brl(x.value.$1)}  ', style: TextStyle(color: corEntrada(context))),
                      Text('−${brl(x.value.$2)}'),
                    ]),
                  ),
              ]),
            ),
          );
        },
      );
}

class _AvisoOrcamento extends StatelessWidget {
  const _AvisoOrcamento(this.e);
  final Estado e;
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<LinhaOrcamento>>(
      future: e.banco.orcamento(e.ano, e.mes),
      builder: (c, s) {
        final estouradas = (s.data ?? []).where((l) => l.orcado != null && l.gasto > l.orcado!).toList();
        if (estouradas.isEmpty) return const SizedBox.shrink();
        return Card(
          color: Theme.of(context).colorScheme.errorContainer,
          child: ListTile(
            leading: const Text('⚠️', style: TextStyle(fontSize: 22)),
            title: Text(estouradas.length == 1
                ? '${estouradas.first.categoria.nome} passou do orçamento'
                : '${estouradas.length} categorias passaram do orçamento'),
            subtitle: Text(estouradas
                .map((l) => '${l.categoria.nome}: +${brl(l.gasto - l.orcado!)}')
                .join(' · ')),
          ),
        );
      },
    );
  }
}

class _Cartao extends StatelessWidget {
  const _Cartao(this.titulo, this.valor, this.cor, this.icone, {this.grande = false});
  final String titulo, valor;
  final Color cor;
  final IconData icone;
  final bool grande;
  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          CircleAvatar(backgroundColor: cor.withValues(alpha: .15), child: Icon(icone, color: cor)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: Theme.of(context).textTheme.labelLarge),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(valor,
                    style: (grande ? Theme.of(context).textTheme.headlineSmall : Theme.of(context).textTheme.titleLarge)
                        ?.copyWith(fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Vazio extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 40, horizontal: 16),
        child: Column(children: [
          Text('📝', style: TextStyle(fontSize: 48)),
          SizedBox(height: 12),
          Text('Nada lançado neste mês ainda.', textAlign: TextAlign.center),
          SizedBox(height: 4),
          Text('Toque em "+ Lançamento" para anotar um gasto ou uma entrada. '
              'A categoria é sugerida pela descrição.', textAlign: TextAlign.center),
        ]),
      );
}

class _Rosca extends StatefulWidget {
  const _Rosca(this.r);
  final ResumoMes r;
  @override
  State<_Rosca> createState() => _RoscaState();
}

class _RoscaState extends State<_Rosca> {
  int? _tocado;

  @override
  Widget build(BuildContext context) {
    final itens = widget.r.saidasPorCategoria.entries.toList();
    final fatias = <(String, double, Color)>[];
    for (var i = 0; i < itens.length; i++) {
      if (i < coresFatias.length) {
        fatias.add((itens[i].key, itens[i].value, coresFatias[i]));
      } else if (fatias.length == coresFatias.length) {
        fatias.add(('Outras', itens[i].value, corOutras));
      } else {
        final o = fatias.last;
        fatias[fatias.length - 1] = (o.$1, o.$2 + itens[i].value, o.$3);
      }
    }
    final total = widget.r.saidas;
    final sel = _tocado != null && _tocado! < fatias.length ? fatias[_tocado!] : null;
    final fundo = Theme.of(context).colorScheme.surface;
    return Column(children: [
      SizedBox(
        height: 220,
        child: Stack(alignment: Alignment.center, children: [
          PieChart(PieChartData(
            sectionsSpace: 2,
            centerSpaceRadius: 62,
            pieTouchData: PieTouchData(touchCallback: (ev, resp) {
              if (!ev.isInterestedForInteractions || resp?.touchedSection == null) return;
              final i = resp!.touchedSection!.touchedSectionIndex;
              setState(() => _tocado = i < 0 ? null : i);
            }),
            sections: [
              for (var i = 0; i < fatias.length; i++)
                PieChartSectionData(
                  value: fatias[i].$2,
                  color: fatias[i].$3,
                  radius: i == _tocado ? 40 : 32,
                  showTitle: false,
                  borderSide: BorderSide(color: fundo, width: 0),
                ),
            ],
          )),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Text(sel?.$1 ?? 'Total', style: Theme.of(context).textTheme.labelMedium),
            Text(brl(sel?.$2 ?? total), style: Theme.of(context).textTheme.titleMedium),
            if (sel != null) Text('${(sel.$2 / total * 100).round()}%'),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      for (var i = 0; i < fatias.length; i++)
        InkWell(
          onTap: () => setState(() => _tocado = _tocado == i ? null : i),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Container(width: 12, height: 12, decoration: BoxDecoration(color: fatias[i].$3, shape: BoxShape.circle)),
              const SizedBox(width: 10),
              Text(fatias[i].$1 == 'Outras' ? '➕' : iconeCategoria(fatias[i].$1)),
              const SizedBox(width: 6),
              Expanded(child: Text(fatias[i].$1, overflow: TextOverflow.ellipsis)),
              Text('${(fatias[i].$2 / total * 100).round()}%  ',
                  style: Theme.of(context).textTheme.bodySmall),
              Text(brl(fatias[i].$2), style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
    ]);
  }
}
