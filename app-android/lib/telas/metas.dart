import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import 'comum.dart';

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
