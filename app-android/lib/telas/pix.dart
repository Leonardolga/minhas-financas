import 'package:material_ui/material_ui.dart';
import 'comum.dart';

import '../cores.dart';
import '../estado.dart';
import '../formato.dart';

/// Quanto recebeu e enviou para cada pessoa por PIX/transferência, no mês ou no ano.
class TelaPix extends StatefulWidget {
  const TelaPix({super.key});
  @override
  State<TelaPix> createState() => _TelaPixState();
}

class _TelaPixState extends State<TelaPix> {
  bool _ano = false;

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final tema = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('PIX por pessoa')),
      body: Legivel(child: FutureBuilder<List<(String, double, double)>>(
        future: e.banco.pixPorPessoa(e.ano, e.mes, anoTodo: _ano),
        builder: (c, s) {
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final lista = s.data!;
          final maior = lista.fold<double>(1, (m, p) => [m, p.$2, p.$3].reduce((a, b) => a > b ? a : b));
          return ListView(padding: const EdgeInsets.all(16), children: [
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(mesAno(e.ano, e.mes))),
                ButtonSegment(value: true, label: Text('Ano de ${e.ano}')),
              ],
              selected: {_ano},
              onSelectionChanged: (v) => setState(() => _ano = v.first),
            ),
            const SizedBox(height: 8),
            Text('Fora daqui: transferências para suas próprias contas e para a poupança.', style: tema.bodySmall),
            if (lista.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(child: Text('Nenhum PIX ou transferência neste período.')),
              )
            else ...[
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _Legenda(corSaida(context), 'Enviou'),
                const SizedBox(width: 16),
                _Legenda(corEntrada(context), 'Recebeu'),
              ]),
              const SizedBox(height: 8),
              for (final (pessoa, rec, env) in lista)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(child: Text(pessoa.isEmpty ? '?' : pessoa[0])),
                  title: Text(pessoa),
                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text([
                      if (rec > 0) 'recebeu ${brl(rec)}',
                      if (env > 0) 'enviou ${brl(env)}',
                    ].join(' · ')),
                    const SizedBox(height: 4),
                    _BarraDupla(rec / maior, env / maior),
                  ]),
                  trailing: Text(brl(rec - env),
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: (rec - env).abs() < .005 ? null : rec > env ? corEntrada(context) : corSaida(context))),
                ),
            ],
          ]);
        },
      )),
    );
  }
}

class _Legenda extends StatelessWidget {
  const _Legenda(this.cor, this.texto);
  final Color cor;
  final String texto;
  @override
  Widget build(BuildContext context) => Row(children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(texto),
      ]);
}

/// Recebido para a direita (verde) e enviado para a esquerda (laranja), a partir do meio.
class _BarraDupla extends StatelessWidget {
  const _BarraDupla(this.recebido, this.enviado);
  final double recebido, enviado; // 0..1
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 8,
        child: Row(children: [
          Expanded(
              child: FractionallySizedBox(
                  alignment: Alignment.centerRight,
                  widthFactor: enviado.clamp(0, 1).toDouble(),
                  child: Container(
                      decoration: BoxDecoration(
                          color: corSaida(context),
                          borderRadius: const BorderRadius.horizontal(left: Radius.circular(4)))))),
          Container(width: 2, color: Theme.of(context).dividerColor),
          Expanded(
              child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: recebido.clamp(0, 1).toDouble(),
                  child: Container(
                      decoration: BoxDecoration(
                          color: corEntrada(context),
                          borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)))))),
        ]),
      );
}
