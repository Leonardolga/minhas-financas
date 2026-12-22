import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../cores.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import 'comum.dart';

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
      if (r == 'excluir') await e.banco.excluirItemCalculadora(i!.id!);
      if (r == 'salvar') {
        await e.banco.salvarItemCalculadora(
            ItemCalculadora(id: i?.id, tipo: tipo, nome: nome.text, valor: lerValor(valor.text) ?? 0));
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
                    Text(brl(sobra.abs()),
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: sobra >= 0 ? corEntrada(context) : cores.error, fontWeight: FontWeight.w600)),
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
