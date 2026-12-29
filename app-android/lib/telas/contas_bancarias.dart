import 'package:material_ui/material_ui.dart';
import '../plataforma.dart';

import '../banco.dart';
import '../contas_bancarias.dart';
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../regras.dart';
import 'comum.dart';

/// Cada conta bancária separada (como as faturas do cartão), e todas lado a lado.
class TelaContasBancarias extends StatefulWidget {
  const TelaContasBancarias({super.key});
  @override
  State<TelaContasBancarias> createState() => _TelaContasBancariasState();
}

class _Dados {
  final List<ResumoConta> contas;
  final List<Lancamento> lancs;
  const _Dados(this.contas, this.lancs);
}

class _TelaContasBancariasState extends State<TelaContasBancarias> {
  int? _escolhida; // null = todas lado a lado

  Future<_Dados> _carregar(Estado e) async {
    final contas = await e.banco.contas();
    final lancs = await e.banco.lancamentosEntre(DateTime(1900), DateTime(2200));
    return _Dados(resumoContas(contas, lancs, e.ano, e.mes, DateTime.now()), lancs);
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return Scaffold(
      appBar: AppBar(title: TituloComMes(noComputador ? 'Contas bancárias' : 'Bancos', mesAno(e.ano, e.mes)), actions: [
        IconButton(onPressed: () => e.mudarMes(-1), icon: const Icon(Icons.chevron_left)),
        IconButton(onPressed: () => e.mudarMes(1), icon: const Icon(Icons.chevron_right)),
      ]),
      body: Legivel(child: FutureBuilder<_Dados>(
        future: _carregar(e),
        builder: (c, s) {
          if (s.hasError) return Center(child: Text('Não deu para abrir as contas: ${s.error}'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final d = s.data!;
          if (d.contas.isEmpty) {
            return const Vazio('🏦', 'Nenhuma conta ainda',
                'Cada extrato importado fica ligado a uma conta. Elas aparecem aqui, cada uma separada, '
                'como as faturas do cartão.');
          }
          final escolhida = d.contas.where((r) => r.id == _escolhida).firstOrNull;
          return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 4, children: [
              ChoiceChip(
                  label: const Text('Todas lado a lado'),
                  selected: escolhida == null,
                  onSelected: (_) => setState(() => _escolhida = null)),
              for (final r in d.contas)
                ChoiceChip(
                    label: Text(r.nome),
                    selected: escolhida?.id == r.id,
                    onSelected: (_) => setState(() => _escolhida = r.id)),
            ]),
            const SizedBox(height: 12),
            if (escolhida == null) ..._todas(context, d) else ..._uma(context, e, d, escolhida),
          ]);
        },
      )),
    );
  }

  List<Widget> _todas(BuildContext context, _Dados d) {
    final maior = d.contas.fold(0.0, (m, r) => [m, r.mes.entradas, r.mes.saidas].reduce((a, b) => a > b ? a : b));
    return [
      for (final r in d.contas)
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _escolhida = r.id),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Text('🏦 ', style: TextStyle(fontSize: 18)),
                  Expanded(
                      child: Text(r.nome,
                          style: Theme.of(context).textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  const Icon(Icons.chevron_right),
                ]),
                const SizedBox(height: 6),
                Text(r.saldo == null ? (r.id == semConta ? 'Lançamentos digitados sem conta' : 'Saldo: – (o extrato não trouxe)') : 'Saldo em ${dataCurta(r.saldoDia!)}',
                    style: Theme.of(context).textTheme.bodySmall),
                if (r.saldo != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(brl(r.saldo!),
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold, color: r.saldo! < 0 ? corAlerta(context) : null)),
                  ),
                const SizedBox(height: 8),
                _Barra('Entrou', r.mes.entradas, maior, corEntrada(context)),
                _Barra('Saiu', r.mes.saidas, maior, corSaida(context)),
                const SizedBox(height: 4),
                Text('${r.mes.sobra >= 0 ? 'Sobrou' : 'Faltou'} ${brl(r.mes.sobra.abs())}',
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: r.mes.sobra >= 0 ? corEntrada(context) : corAlerta(context))),
                if (r.mes.enviado > 0 || r.mes.recebido > 0)
                  Text('Entre as suas contas: enviou ${brl(r.mes.enviado)}, recebeu ${brl(r.mes.recebido)}',
                      style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ),
        ),
      Text('Transferências entre as suas próprias contas não contam como entrada nem saída. O saldo vem do '
          'último extrato (OFX ou PDF do BB) e anda dia a dia com os lançamentos.',
          style: Theme.of(context).textTheme.bodySmall),
    ];
  }

  List<Widget> _uma(BuildContext context, Estado e, _Dados d, ResumoConta r) {
    final cats = categoriasDaConta(d.lancs, r.id, e.ano, e.mes);
    final total = cats.fold(0.0, (a, c) => a + c.value);
    final anos = mesAMes(d.lancs, r.id, e.ano);
    final maiorMes = anos.fold(0.0, (m, t) => [m, t.entradas, t.saidas].reduce((a, b) => a > b ? a : b));
    String? variacao(double atual, double ant) {
      if (ant <= 0) return null;
      final v = (atual - ant) / ant * 100;
      return '${v >= 0 ? '+' : ''}${v.toStringAsFixed(0)}% vs mês anterior';
    }

    Widget valor(String titulo, String v, {Color? cor, String? sub}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: Theme.of(context).textTheme.bodySmall),
            FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(v,
                    maxLines: 1,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, color: cor))),
            if (sub != null) Text(sub, style: Theme.of(context).textTheme.bodySmall),
          ],
        );
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(children: [
            Row(children: [
              Expanded(
                  child: valor('Entrou', brl(r.mes.entradas),
                      cor: corEntrada(context), sub: variacao(r.mes.entradas, r.anterior.entradas))),
              const SizedBox(width: 12),
              Expanded(
                  child: valor('Saiu', brl(r.mes.saidas),
                      cor: corSaida(context), sub: variacao(r.mes.saidas, r.anterior.saidas))),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: valor(r.mes.sobra >= 0 ? 'Sobrou' : 'Faltou', brl(r.mes.sobra.abs()),
                      cor: r.mes.sobra >= 0 ? null : corAlerta(context))),
              const SizedBox(width: 12),
              Expanded(
                  child: r.saldo == null
                      ? valor('Saldo', '–', sub: 'o extrato não trouxe')
                      : valor('Saldo em ${dataCurta(r.saldoDia!)}', brl(r.saldo!),
                          cor: r.saldo! < 0 ? corAlerta(context) : null)),
            ]),
          ]),
        ),
      ),
      if (r.mes.enviado > 0 || r.mes.recebido > 0)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Text(
              'Fora desses números: transferências entre as suas contas (enviou ${brl(r.mes.enviado)}, '
              'recebeu ${brl(r.mes.recebido)}).',
              style: Theme.of(context).textTheme.bodySmall),
        ),
      const SizedBox(height: 12),
      Text('No que foi gasto', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      if (cats.isEmpty) const Text('Nenhuma saída desta conta neste mês.'),
      for (final c in cats.take(10))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text('${iconeCategoria(c.key)} ${c.key}', maxLines: 1, overflow: TextOverflow.ellipsis)),
              Text('${brl(c.value)}  ${(c.value / total * 100).toStringAsFixed(0)}%'),
            ]),
            const SizedBox(height: 3),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                  value: c.value / total,
                  minHeight: 6,
                  color: corSaida(context),
                  backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest),
            ),
          ]),
        ),
      const SizedBox(height: 16),
      Text('Mês a mês · ${e.ano}', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      for (var m = 0; m < 12; m++)
        if (anos[m].quantos > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              SizedBox(
                  width: 44,
                  child: Text(meses[m].substring(0, 3),
                      style: TextStyle(fontWeight: m + 1 == e.mes ? FontWeight.bold : null))),
              Expanded(
                  child: Column(children: [
                _Barra(null, anos[m].entradas, maiorMes, corEntrada(context)),
                _Barra(null, anos[m].saidas, maiorMes, corSaida(context)),
              ])),
            ]),
          ),
      const SizedBox(height: 12),
      if (r.id != semConta)
        OutlinedButton.icon(
          onPressed: () {
            e.filtrarConta(r.id);
            e.aba.value = 1;
            Navigator.of(context).popUntil((rota) => rota.isFirst);
          },
          icon: const Icon(Icons.receipt_long),
          label: const Text('Ver os lançamentos desta conta'),
        ),
    ];
  }
}

/// Barra horizontal com o valor escrito ao lado (entradas e saídas de uma conta ou de um mês).
class _Barra extends StatelessWidget {
  const _Barra(this.rotulo, this.valor, this.maior, this.cor);
  final String? rotulo;
  final double valor, maior;
  final Color cor;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          if (rotulo != null) SizedBox(width: MediaQuery.textScalerOf(context).scale(48) + 8, child: Text(rotulo!, style: Theme.of(context).textTheme.bodySmall)),
          Expanded(
            flex: 3,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: maior <= 0 ? 0 : (valor / maior).clamp(0.0, 1.0).toDouble(),
                child: Container(
                    height: 10, decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(4))),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
              flex: 2,
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(brl(valor), style: Theme.of(context).textTheme.bodySmall))),
        ]),
      );
}
