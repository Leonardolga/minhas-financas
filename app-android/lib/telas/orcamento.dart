import 'package:material_ui/material_ui.dart';
import 'painel.dart';

import '../cores.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import 'comum.dart';

class TelaOrcamento extends StatelessWidget {
  const TelaOrcamento({super.key});

  Future<void> _editar(BuildContext context, Estado e, LinhaOrcamento l, double? media) async {
    final v = await pedirValor(context, 'Orçamento: ${l.categoria.nome}',
        inicial: l.orcado,
        ajuda: 'Quanto você quer gastar por mês nesta categoria? Deixe vazio para tirar o orçamento.'
            '${media != null && media > 0 ? '\nMédia dos últimos 3 meses: ${brl(media)}' : ''}');
    if (v == null) return;
    await e.banco.definirOrcamento(l.categoria.id, v);
    e.mudou();
  }

  Future<void> _historico(BuildContext context, Estado e, LinhaOrcamento l) async {
    final h = await e.banco.historicoOrcamento(l.categoria.id);
    if (!context.mounted) return;
    abrirPainel(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(title: Text('Alterações: ${l.categoria.nome}', style: Theme.of(c).textTheme.titleMedium)),
          if (h.isEmpty) const ListTile(title: Text('Nenhuma alteração ainda.')),
          for (final (quando, valor) in h)
            ListTile(title: Text(valor > 0 ? brl(valor) : 'Sem orçamento'), subtitle: Text(dataLonga(quando))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: Future.wait([e.banco.orcamento(e.ano, e.mes), e.banco.mediaGastos(e.ano, e.mes)]),
      builder: (c, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final linhas = s.data![0] as List<LinhaOrcamento>;
        final media = s.data![1] as Map<String, double>;
        final com = linhas.where((l) => l.orcado != null).toList()
          ..sort((a, b) => (b.gasto / b.orcado!).compareTo(a.gasto / a.orcado!));
        final sem = linhas.where((l) => l.orcado == null).toList()..sort((a, b) => b.gasto.compareTo(a.gasto));
        final totalOrc = com.fold<double>(0, (a, l) => a + l.orcado!);
        final totalGasto = com.fold<double>(0, (a, l) => a + l.gasto);
        return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(mesAno(e.ano, e.mes), style: Theme.of(context).textTheme.titleMedium),
          ),
          if (com.isEmpty)
            const Vazio('🎯', 'Defina quanto quer gastar', 'Toque numa categoria abaixo e escreva o limite do mês. '
                'O app mostra quanto já foi usado e avisa quando estourar.')
          else ...[
            Card(
              margin: const EdgeInsets.all(16),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Usado ${brl(totalGasto)} de ${brl(totalOrc)}'),
                  const SizedBox(height: 8),
                  BarraUso(totalOrc == 0 ? 0 : totalGasto / totalOrc),
                  const SizedBox(height: 6),
                  Text(totalGasto <= totalOrc ? 'Ainda dá para gastar ${brl(totalOrc - totalGasto)}'
                      : 'Passou ${brl(totalGasto - totalOrc)} do total',
                      style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
            ),
            for (final l in com)
              ListTile(
                leading: Text(l.categoria.icone, style: const TextStyle(fontSize: 24)),
                title: Row(children: [
                  Expanded(child: Text(l.categoria.nome, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text('${brl(l.gasto)} / ${brl(l.orcado!)}', style: Theme.of(context).textTheme.bodySmall),
                    ),
                  ),
                ]),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    BarraUso(l.gasto / l.orcado!),
                    if (l.gasto > l.orcado!)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('⚠️ Estourou ${brl(l.gasto - l.orcado!)}',
                            style: TextStyle(color: corAlerta(context))),
                      ),
                  ]),
                ),
                onTap: () => _editar(context, e, l, media[l.categoria.nome]),
                onLongPress: () => _historico(context, e, l),
              ),
          ],
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Sem orçamento', style: Theme.of(context).textTheme.titleSmall),
          ),
          for (final l in sem)
            ListTile(
              dense: true,
              leading: Text(l.categoria.icone, style: const TextStyle(fontSize: 20)),
              title: Text(l.categoria.nome),
              subtitle: (media[l.categoria.nome] ?? 0) > 0
                  ? Text('Média dos últimos 3 meses: ${brl(media[l.categoria.nome]!)}')
                  : null,
              trailing: Text(l.gasto > 0 ? brl(l.gasto) : '', style: Theme.of(context).textTheme.bodySmall),
              onTap: () => _editar(context, e, l, media[l.categoria.nome]),
            ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Toque para mudar o valor. Segure o dedo numa categoria com orçamento para ver o histórico '
                'de alterações.'),
          ),
        ]);
      },
    );
  }
}
