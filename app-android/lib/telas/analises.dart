import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../cores.dart';

import '../estado.dart';
import '../formato.dart';
import '../insights.dart';
import '../regras.dart';
import '../relatorio.dart';
import 'comum.dart';

Future<void> salvarRelatorio(BuildContext context, Estado e) async {
  final bytes = await relatorioDoMes(e.banco, e.ano, e.mes);
  final nome = 'relatorio-${e.ano}-${e.mes.toString().padLeft(2, '0')}.pdf';
  final uri = await FilePicker.saveFile(fileName: nome, bytes: bytes, mimeType: 'application/pdf',
      dialogTitle: 'Onde salvar o relatório');
  if (uri != null && context.mounted) avisar(context, 'Relatório salvo ($nome).');
}

class TelaAnalises extends StatelessWidget {
  const TelaAnalises({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final t = Theme.of(context).textTheme;
    Widget secao(String titulo, List<Widget> filhos) => Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: t.titleMedium),
              const SizedBox(height: 8),
              ...filhos,
            ]),
          ),
        );
    Widget linha(String a, String b, {String? sub}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a, maxLines: 2, overflow: TextOverflow.ellipsis),
              if (sub != null) Text(sub, style: t.bodySmall),
            ])),
            const SizedBox(width: 12),
            Text(b, style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: TituloComMes('Análises', mesAno(e.ano, e.mes)), actions: [
        IconButton(onPressed: () => e.mudarMes(-1), icon: const Icon(Icons.chevron_left), tooltip: 'Mês anterior'),
        IconButton(onPressed: () => e.mudarMes(1), icon: const Icon(Icons.chevron_right), tooltip: 'Próximo mês'),
        IconButton(
            onPressed: () => salvarRelatorio(context, e),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            tooltip: 'Salvar relatório do mês em PDF'),
      ]),
      body: Legivel(child: FutureBuilder<Insights>(
        future: calcularInsights(e.banco, e.ano, e.mes),
        builder: (c, s) {
          if (s.hasError) return Center(child: Text('${s.error}'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final i = s.data!;
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            if (i.previsao != null)
              secao('🔮 Previsão de gastos do mês', [
                Text(brl(i.previsao!.previsto), style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                Text('Já gastou ${brl(i.previsao!.jaGasto)}. '
                    '${i.previsao!.media > 0 ? 'A média dos 3 meses anteriores é ${brl(i.previsao!.media)}.' : ''}'),
                if (i.previsao!.media > 0 && i.previsao!.previsto > i.previsao!.media * 1.1)
                  const Padding(padding: EdgeInsets.only(top: 6), child: Text('⚠️ No ritmo atual, este mês vai passar da média.')),
              ]),
            FutureBuilder<List<Cobranca>>(
              future: cobrancasParaConferir(e.banco, e.ano, e.mes),
              builder: (c, s) => secao('🔍 Cobranças para conferir', [
                if (!s.hasData) const LinearProgressIndicator(),
                if (s.hasData && s.data!.isEmpty) const Text('Nada estranho nas cobranças deste mês. 👍'),
                for (final cb in s.data ?? const <Cobranca>[])
                  linha('${cb.tipo == 'dobro' ? '⚠️' : cb.tipo == 'acima' ? '📈' : '🆕'} ${nomeCurto(cb.nome)}', brl(cb.valor),
                      sub: '${cb.texto} · ${cb.categoria}'),
              ]),
            ),
            secao('📈 Fora do normal', [
              if (i.foraDoNormal.isEmpty) const Text('Nenhuma categoria bem acima da média dos últimos 3 meses. 👍'),
              for (final f in i.foraDoNormal)
                linha('${iconeCategoria(f.categoria)} ${f.categoria}', '+${(f.pct * 100).round()}%',
                    sub: '${brl(f.gasto)} · média ${brl(f.media)}'),
            ]),
            secao('💡 Onde dá para economizar', [
              if (i.dicas.isEmpty) const Text('Lance ou importe alguns meses para ver sugestões.'),
              for (final d in i.dicas)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(d.titulo, style: const TextStyle(fontWeight: FontWeight.w600))),
                      Text('~${brl(d.economia)}/mês', style: TextStyle(color: corEntrada(context))),
                    ]),
                    Text(d.texto, style: t.bodySmall),
                  ]),
                ),
            ]),
            secao('🔁 Contas que se repetem', [
              if (i.fixas.isEmpty) const Text('Aparecem aqui as saídas que vieram em pelo menos 2 dos últimos 3 meses.'),
              for (final f in i.fixas.take(10)) linha(nomeCurto(f.$1), brl(f.$2)),
              if (i.fixas.isNotEmpty)
                linha('Total por mês', brl(i.fixas.fold<double>(0, (a, f) => a + f.$2))),
            ]),
            secao('💳 Parcelas que ainda vão cair', [
              if (i.parcelas.isEmpty) const Text('Nenhuma parcela nas últimas faturas importadas.'),
              for (final p in i.parcelas) linha(p.$1, brl(p.$3), sub: 'parcela ${p.$2} · faltam ${p.$4}'),
              if (i.parcelasPorMes.isNotEmpty) ...[
                const Divider(),
                for (final m in i.parcelasPorMes.entries.take(6)) linha('Em ${m.key}', brl(m.value)),
              ],
            ]),
            if (i.poupancaAno > 0)
              secao('🐷 Poupança em ${e.ano}', [Text('Você guardou ${brl(i.poupancaAno)} até agora.')]),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: FilledButton.tonalIcon(
                onPressed: () => salvarRelatorio(context, e),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Salvar o relatório do mês em PDF'),
              ),
            ),
          ]);
        },
      )),
    );
  }
}
