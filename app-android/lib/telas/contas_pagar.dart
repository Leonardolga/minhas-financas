// Contas a pagar no celular: o mesmo da página do computador, em cartões.
import 'package:material_ui/material_ui.dart';

import '../contas_pagar.dart' as cp;
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../regras.dart';
import 'contas_pagar_computador.dart';
import 'futuro_computador.dart';

String _dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

class TelaContasPagar extends StatelessWidget {
  const TelaContasPagar({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: carregarContas(e),
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final (:linhas, :temContas, :pago, :falta, :atrasadas, :costumam, :costumamTotal) = s.data!;
        final t = Theme.of(context).textTheme;
        Widget numero(String rotulo, String valor, [Color? cor]) => Expanded(
              child: Column(children: [
                Text(rotulo, style: t.labelMedium, textAlign: TextAlign.center),
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(valor, style: t.titleMedium?.copyWith(color: cor, fontWeight: FontWeight.w700))),
              ]),
            );
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
          FilledButton.icon(
              onPressed: () => janelaConta(context, e),
              icon: const Icon(Icons.add),
              label: const Text('Nova conta a pagar')),
          const SizedBox(height: 4),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(children: [
                Row(children: [numero('A pagar no mês', brl(pago + falta)), numero('Já pago', brl(pago))]),
                const SizedBox(height: 8),
                Row(children: [
                  numero('Falta pagar', brl(falta)),
                  numero('Atrasadas', '$atrasadas', atrasadas > 0 ? corAlerta(context) : null),
                ]),
              ]),
            ),
          ),
          if (costumam > 0) chaveCostume(e, costumam, costumamTotal),
          if (linhas.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                  temContas
                      ? 'Nenhuma conta vence neste mês.'
                      : '🧾 Nenhuma conta neste mês. Cadastre o que você tem para pagar: internet, água, parcelas, boletos.',
                  textAlign: TextAlign.center),
            ),
          for (final l in linhas)
            if (l.v case final v?) _aVir(context, e, v) else _conta(context, e, l.o!),
        ]);
      },
    );
  }

  Widget _cartao(BuildContext context, String categoria, String nome, String detalhe, double valor,
          {Widget? situacao, required List<Widget> botoes}) =>
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // tudo centralizado, como no quadro da fatura: nome, valor, vencimento e situação
            Text('${iconeCategoria(categoria.isEmpty ? 'Outras despesas' : categoria)} $nome',
                textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(brl(valor),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text(detalhe, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            if (situacao != null) Center(child: situacao),
            if (botoes.isNotEmpty) ...[
              const SizedBox(height: 10),
              // os botões dividem a largura em partes iguais
              Row(children: [
                for (final (i, x) in botoes.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: x),
                ],
              ]),
            ],
          ]),
        ),
      );

  Widget _aVir(BuildContext context, Estado e, cp.AVir v) {
    final x = v.item;
    final vem = switch (x.origem) { 'fatura' => '💳 Fatura', 'anotado' => '📝 Anotada', _ => '🔁 Se repete' };
    return _cartao(context, x.categoria, x.nome, 'Vence ${_dm(v.vencimento)} · $vem', x.valor, botoes: [
      // o pagamento da fatura vem no extrato
      if (x.origem != 'fatura') ...[
        if (x.ref != null)
          OutlinedButton(onPressed: () => janelaItemFuturo(context, e, x), child: const Text('✏️ Mudar')),
        FilledButton(onPressed: () => janelaPagueiAVir(context, e, v), child: const Text('Paguei')),
      ],
    ]);
  }

  Widget _conta(BuildContext context, Estado e, cp.Ocorrencia o) {
    final (texto, cor) = situacaoDaConta(o);
    return _cartao(
        context,
        o.conta.categoria,
        o.conta.nome,
        'Vence ${_dm(o.vencimento)}${o.parcela.isEmpty ? '' : ' · ${o.parcela}'}',
        o.paga?.valor ?? o.conta.valor,
        situacao: Text(texto, style: TextStyle(color: cor, fontWeight: FontWeight.w600)),
        botoes: [
          OutlinedButton(onPressed: () => janelaConta(context, e, o.conta), child: const Text('✏️ Mudar')),
          if (o.paga == null)
            FilledButton(onPressed: () => janelaPaguei(context, e, o), child: const Text('Paguei'))
          else
            OutlinedButton(
                onPressed: () async {
                  await cp.desmarcar(e.banco, o.conta.id, o.mes);
                  e.mudou();
                },
                child: const Text('Desmarcar')),
        ]);
  }
}
