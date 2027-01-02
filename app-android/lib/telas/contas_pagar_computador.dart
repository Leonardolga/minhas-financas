// Contas a pagar no computador, como a pagina_pagar do app.py.
import 'package:material_ui/material_ui.dart';

import '../contas_pagar.dart' as cp;
import '../estado.dart';
import '../formato.dart';
import '../regras.dart';
import 'quadros.dart';
import 'tabela.dart';
import 'futuro_computador.dart';

String _dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
String _dma(DateTime d) => '${_dm(d)}/${d.year}';
String _numero(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

/// Texto e cor da situação.
(String, Color?) situacaoDaConta(cp.Ocorrencia o) {
  if (o.paga != null) {
    return ('✅ Paga em ${_dm(o.paga!.data)} · ${o.paga!.forma == 'dinheiro' ? 'dinheiro' : 'banco'}', Colors.green);
  }
  final dias = '${o.dias} dia${o.dias != 1 ? 's' : ''}';
  return switch (o.situacao) {
    'atrasada' => ('❗ Atrasada há $dias', Colors.red),
    'vence' => (o.dias == 0 ? '⏳ Vence hoje' : '⏳ Vence em $dias', Colors.orange),
    _ => ('A vencer', null),
  };
}

Future<DateTime?> _escolherDia(BuildContext context, DateTime inicial) =>
    showDatePicker(context: context, initialDate: inicial, firstDate: DateTime(2000), lastDate: DateTime(2100));

Widget _campoData(BuildContext context, String rotulo, DateTime d, void Function(DateTime) mudou) => InkWell(
      onTap: () async {
        final novo = await _escolherDia(context, d);
        if (novo != null) mudou(novo);
      },
      child: InputDecorator(
          decoration: InputDecoration(labelText: rotulo, suffixIcon: const Icon(Icons.calendar_month)),
          child: Text(_dma(d))),
    );

/// O texto com os botões ao lado; no celular, os botões vão para a linha de baixo.
Widget _textoEBotoes(BuildContext c, List<Widget> texto, List<Widget> botoes) => MediaQuery.sizeOf(c).width < 700
    ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ...texto,
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.end, children: botoes),
      ])
    : Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: texto)),
        for (final b in botoes) ...[const SizedBox(width: 8), b],
      ]);

/// Nova conta ou mudança numa que já existe.
Future<void> janelaConta(BuildContext context, Estado e, [cp.ContaPagar? conta]) async {
  final cats = [for (final c in await e.banco.categorias('saida')) c.nome];
  if (!context.mounted) return;
  final nome = TextEditingController(text: conta?.nome ?? '');
  final valor = TextEditingController(text: conta == null ? '' : _numero(conta.valor));
  final faltam = TextEditingController(text: '${(conta?.vezes ?? 0) > 1 ? conta!.vezes : 6}');
  final primeira = TextEditingController(text: '${conta?.primeira ?? 1}');
  var venc = conta?.vencimento ?? DateTime.now();
  var categoria = cats.contains(conta?.categoria) ? conta!.categoria : 'Outras despesas';
  if (!cats.contains(categoria)) categoria = cats.first;
  var repete = conta == null || conta.vezes == null ? 1 : conta.vezes == 1 ? 0 : 2;
  String? erro;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, mudar) {
      final n = int.tryParse(faltam.text) ?? 0;
      final ultima = DateTime(venc.year, venc.month + (n < 1 ? 0 : n - 1), 1);
      final fim = DateTime(ultima.year, ultima.month + 1, 0).day;
      return AlertDialog(
        title: const Text('Conta a pagar'),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
                controller: nome,
                autofocus: conta == null,
                decoration: const InputDecoration(labelText: 'Nome', hintText: 'Ex.: Internet, Financiamento do carro')),
            const SizedBox(height: 10),
            if (MediaQuery.sizeOf(c).width < 700) ...[
              TextField(
                  controller: valor,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Valor (R\$)')),
              const SizedBox(height: 10),
              _campoData(c, 'Primeiro vencimento', venc, (d) => mudar(() => venc = d)),
            ] else
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: valor, decoration: const InputDecoration(labelText: 'Valor (R\$)'))),
                const SizedBox(width: 10),
                Expanded(child: _campoData(c, 'Primeiro vencimento', venc, (d) => mudar(() => venc = d))),
              ]),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
                initialValue: categoria,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Categoria'),
                items: [
                  for (final n in cats) DropdownMenuItem(value: n, child: Text('${iconeCategoria(n)} $n'))
                ],
                onChanged: (v) => categoria = v!),
            const SizedBox(height: 14),
            const Text('Repete'),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (i, t) in ['Só uma vez', 'Todo mês', 'Por um número de meses'].indexed)
                ChoiceChip(label: Text(t), selected: repete == i, onSelected: (_) => mudar(() => repete = i)),
            ]),
            if (repete == 2) ...[
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: faltam,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => mudar(() {}),
                        decoration: const InputDecoration(labelText: 'Quantas faltam'))),
                const SizedBox(width: 10),
                Expanded(
                    child: TextField(
                        controller: primeira,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'A primeira é a parcela nº'))),
              ]),
              if (n > 0)
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                        'Última parcela: ${_dma(DateTime(ultima.year, ultima.month, venc.day < fim ? venc.day : fim))}. '
                        'Depois disso a conta some sozinha.')),
            ],
            if (erro != null)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(erro!, style: TextStyle(color: Theme.of(c).colorScheme.error))),
          ]),
        ),
        actions: [
          if (conta != null)
            TextButton(
                onPressed: () async {
                  final sim = await showDialog<bool>(
                      context: c,
                      builder: (x) => AlertDialog(
                            content: const Text('Excluir esta conta? Sai da lista, com o que estava marcado como pago. '
                                'Os gastos já lançados continuam.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Cancelar')),
                              FilledButton(onPressed: () => Navigator.pop(x, true), child: const Text('Excluir')),
                            ],
                          ));
                  if (sim != true) return;
                  await cp.excluir(e.banco, conta.id);
                  e.mudou();
                  if (c.mounted) Navigator.pop(c);
                },
                child: const Text('🗑️ Excluir conta')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () async {
                try {
                  await cp.salvar(e.banco, nome.text, lerValor(valor.text) ?? 0, venc,
                      vezes: repete == 0 ? 1 : repete == 1 ? null : (int.tryParse(faltam.text) ?? 0),
                      primeira: repete == 2 ? (int.tryParse(primeira.text) ?? 1) : 1,
                      categoria: categoria,
                      id: conta?.id);
                } on ArgumentError catch (x) {
                  mudar(() => erro = '${x.message}');
                  return;
                }
                e.mudou();
                if (c.mounted) Navigator.pop(c);
              },
              child: const Text('Salvar')),
        ],
      );
    }),
  );
}

/// [item]: linha de contas_pagar.aVir, que vira conta cadastrada só quando a pessoa confirma.
Future<void> janelaPaguei(BuildContext context, Estado e, cp.Ocorrencia o, [cp.AVir? item]) async {
  var dinheiro = false;
  final agora = DateTime.now();
  final hoje = DateTime(agora.year, agora.month, agora.day);
  String? resposta; // Pagou quando? (sem nada marcado, para não passar sem olhar)
  DateTime? outro;
  final valor = TextEditingController(text: _numero(o.conta.valor));
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, mudar) => AlertDialog(
        title: const Text('Paguei'),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${o.conta.nome} · vence em ${_dm(o.vencimento)} · ${brl(o.conta.valor)}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            const Text('Como você pagou?'),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              ChoiceChip(
                  label: const Text('PIX, boleto ou banco'),
                  selected: !dinheiro,
                  onSelected: (_) => mudar(() => dinheiro = false)),
              ChoiceChip(label: const Text('Dinheiro'), selected: dinheiro, onSelected: (_) => mudar(() => dinheiro = true)),
            ]),
            const SizedBox(height: 10),
            const Text('Pagou quando?'),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final r in ['Hoje', if (o.vencimento.isBefore(hoje)) 'No vencimento', 'Outro dia'])
                ChoiceChip(label: Text(r), selected: resposta == r, onSelected: (_) => mudar(() => resposta = r)),
            ]),
            if (resposta == 'Outro dia') ...[
              const SizedBox(height: 10),
              _campoData(c, 'Dia do pagamento', outro ?? hoje,
                  (d) => mudar(() => outro = d.isAfter(hoje) ? hoje : d)),
            ],
            const SizedBox(height: 10),
            TextField(controller: valor, decoration: const InputDecoration(labelText: 'Valor pago (R\$)')),
            const SizedBox(height: 8),
            const Text('Em dinheiro, o app já lança o gasto. No banco, só marca: o gasto vem no extrato.'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(
              onPressed: resposta == null || (resposta == 'Outro dia' && outro == null) ? null : () async {
                final v = lerValor(valor.text) ?? 0;
                if (v <= 0) return;
                final quando = resposta == 'Hoje' ? hoje : resposta == 'No vencimento' ? o.vencimento : outro!;
                final id = item == null ? o.conta.id : await cp.assumir(e.banco, item);
                try {
                  await cp.pagar(e.banco, id, o.mes, quando, v, dinheiro ? 'dinheiro' : 'banco');
                } on StateError catch (erro) {
                  if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(erro.message)));
                }
                e.mudou();
                if (c.mounted) Navigator.pop(c);
              },
              child: const Text('Marcar como paga')),
        ],
      ),
    ),
  );
}

Future<void> janelaJaPagou(BuildContext context, Estado e) async {
  var lista = await cp.sugestoes(e.banco, DateTime.now());
  if (!context.mounted) return;
  var ocupado = false;
  final qual = <int, int>{}; // parcela escolhida em cada linha com mais de uma
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, mudar) {
      Future<void> responder(Future<void> Function() acao) async {
        if (ocupado) return;
        ocupado = true;
        await acao();
        lista = await cp.sugestoes(e.banco, DateTime.now());
        qual.clear();
        ocupado = false;
        e.mudou();
        if (c.mounted) mudar(() {});
      }

      return AlertDialog(
        title: const Text('Parece que você já pagou'),
        scrollable: true,
        content: SizedBox(
          width: 760,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(lista.isEmpty
                ? '✅ Tudo conferido.'
                : 'Encontrei no extrato pagamentos que combinam com contas a pagar. Confirme para não contar duas vezes.'),
            for (final (n, original) in lista.take(4).indexed)
              for (final s in [
                original.opcoes.length > 1
                    ? cp.Sugestao(original.opcoes[qual[n] ?? 0], original.lanc, original.tipo, original.opcoes)
                    : original
              ])
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Container(
                  decoration: bordaQuadro(c),
                  padding: const EdgeInsets.all(12),
                  child: _textoEBotoes(c, [
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                            s.tipo == 'mesmo'
                                ? '${s.conta.conta.nome} · marcada como paga em dinheiro (${brl(s.conta.paga!.valor)})'
                                : '${s.conta.conta.nome} · ${brl(s.conta.conta.valor)} · vencimento ${_dm(s.conta.vencimento)}',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('Extrato: ${_dm(s.lanc.data)} · ${s.lanc.descricao} · ${brl(s.lanc.valor)}',
                            style: Theme.of(c).textTheme.bodySmall),
                        if (s.opcoes.length > 1)
                          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            const Text('Qual parcela é essa?'),
                            for (final (k, o) in s.opcoes.indexed)
                              ChoiceChip(
                                  label: Text('a de ${_dm(o.vencimento)}'),
                                  selected: (qual[n] ?? 0) == k,
                                  onSelected: (_) => mudar(() => qual[n] = k)),
                          ]),
                      ]),
                  ], [
                    FilledButton(
                        onPressed: () => responder(() => cp.confirmar(e.banco, s)),
                        child: Text(s.tipo == 'mesmo' ? 'É o mesmo' : 'É essa')),
                    OutlinedButton(
                        onPressed: () => responder(() => cp.recusar(e.banco, s)),
                        child: Text(s.tipo == 'mesmo' ? 'São dois' : 'Não é')),
                  ]),
                ),
              ),
            if (lista.length > 4) Padding(padding: const EdgeInsets.only(top: 6), child: Text('E mais ${lista.length - 4}.')),
            const SizedBox(height: 10),
            Text('“É essa” marca a conta como paga com o lançamento do extrato. “É o mesmo” apaga o gasto anotado à '
                'mão e fica só o do extrato.', style: Theme.of(c).textTheme.bodySmall),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
      );
    }),
  );
}

/// Faixa no topo das páginas quando o extrato tem pagamentos para conferir.
class AvisoJaPagou extends StatelessWidget {
  const AvisoJaPagou({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: cp.sugestoes(e.banco, DateTime.now()),
      builder: (context, s) {
        final n = s.data?.length ?? 0;
        if (n == 0) return const SizedBox.shrink();
        return Card(
          margin: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              const SizedBox(width: 6),
              Expanded(
                  child: Text('🧾 $n ${n == 1 ? 'pagamento' : 'pagamentos'} no extrato '
                      '${n == 1 ? 'combina' : 'combinam'} com contas a pagar.')),
              FilledButton(onPressed: () => janelaJaPagou(context, e), child: const Text('Conferir')),
            ]),
          ),
        );
      },
    );
  }
}

/// O que o extrato marcou sozinho e o que foi marcado como pago e não aparece nele.
Future<void> janelaPagamentos(BuildContext context, Estado e) async {
  Future<(List<cp.Novidade>, List<cp.Novidade>)> ler() async =>
      (await cp.novidades(e.banco), await cp.semExtrato(e.banco, DateTime.now()));
  var (marcadas, faltam) = await ler();
  if (!context.mounted) return;
  var ocupado = false;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, mudar) {
      Future<void> responder(Future<void> Function() acao) async {
        if (ocupado) return;
        ocupado = true;
        await acao();
        (marcadas, faltam) = await ler();
        ocupado = false;
        e.mudou();
        if (c.mounted) mudar(() {});
      }

      Widget linha(String texto, List<Widget> botoes) => Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              decoration: bordaQuadro(c),
              padding: const EdgeInsets.all(12),
              child: _textoEBotoes(c, [Text(texto)], botoes),
            ),
          );
      const forte = TextStyle(fontWeight: FontWeight.w700);
      return AlertDialog(
        title: const Text('Pagamentos para conferir'),
        scrollable: true,
        content: SizedBox(
          width: 760,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (marcadas.isEmpty && faltam.isEmpty) const Text('✅ Tudo conferido.'),
            if (marcadas.isNotEmpty) Text('✅ Marquei como paga pelo extrato (${marcadas.length})', style: forte),
            for (final x in marcadas.take(4))
              linha(
                  '${x.nome} · ${_dm(x.data)} · ${brl(x.valor)}'
                  '${x.antes == null ? '' : ' (você tinha marcado ${_dm(DateTime.parse(x.antes!['data'] as String))}; fiquei com o do extrato)'}',
                  [
                    FilledButton(onPressed: () => responder(() => cp.visto(e.banco, x)), child: const Text('Ok')),
                    OutlinedButton(
                        onPressed: () => responder(() => cp.desfazerAutomatico(e.banco, x)),
                        child: const Text('Não é essa')),
                  ]),
            if (faltam.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('🔎 Marcada como paga, mas o extrato não mostra (${faltam.length})', style: forte),
            ],
            for (final x in faltam.take(3))
              linha('${x.nome} · ${_dm(x.data)} · ${brl(x.valor)}', [
                OutlinedButton(
                    onPressed: () => responder(() => cp.pagueiPorFora(e.banco, x)),
                    child: const Text('Paguei por outro banco')),
                OutlinedButton(
                    onPressed: () => responder(() => cp.desmarcar(e.banco, x.id, x.mes)),
                    child: const Text('Não paguei')),
              ]),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
      );
    }),
  );
}

/// Faixa no topo das páginas: marca o que o extrato deixa claro e chama para conferir.
class AvisoPagamentos extends StatelessWidget {
  const AvisoPagamentos({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: () async {
        if ((await cp.marcarPeloExtrato(e.banco, DateTime.now())).isNotEmpty) e.mudou();
        return ((await cp.novidades(e.banco)).length, (await cp.semExtrato(e.banco, DateTime.now())).length);
      }(),
      builder: (context, s) {
        final (n, f) = s.data ?? (0, 0);
        if (n + f == 0) return const SizedBox.shrink();
        return Card(
          margin: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              const SizedBox(width: 6),
              Expanded(child: Text(textoPagamentos(n, f))),
              FilledButton(onPressed: () => janelaPagamentos(context, e), child: const Text('Ver')),
            ]),
          ),
        );
      },
    );
  }
}

String textoPagamentos(int marcadas, int faltam) => [
      if (marcadas > 0) '✅ Marquei $marcadas ${marcadas == 1 ? 'conta como paga' : 'contas como pagas'} pelo extrato.',
      if (faltam > 0) '🔎 $faltam ${faltam == 1 ? 'marcada como paga não aparece' : 'marcadas como pagas não aparecem'} no extrato.',
    ].join(' ');

const _comoVem = {
  'todo mês': ('todo mês', '🔁 Se repete'),
  'anotado': ('uma vez', '📝 Anotada'),
  'fatura': ('fatura', '💳 Fatura'),
};

/// Uma linha do que vai vir e ainda não foi cadastrado.
List<Widget> _linhaAVir(BuildContext context, Estado e, cp.AVir v) {
  final x = v.item;
  final (parcela, situacao) = _comoVem[x.origem]!;
  final categoria = x.categoria.isEmpty ? 'Outras despesas' : x.categoria;
  return [
    celula('${iconeCategoria(categoria)} ${x.nome}', const TextStyle(fontWeight: FontWeight.w700)),
    celula(_dm(v.vencimento)),
    celula(brl(x.valor)),
    celula(parcela),
    celula(situacao),
    // o pagamento da fatura vem no extrato
    x.origem == 'fatura'
        ? const SizedBox.shrink()
        : Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            FilledButton(onPressed: () => janelaPagueiAVir(context, e, v), child: const Text('Paguei')),
            if (x.ref != null)
              IconButton(
                  tooltip: 'Mudar ou tirar',
                  onPressed: () => janelaItemFuturo(context, e, x),
                  icon: const Text('✏️')),
          ]),
  ];
}

/// A chave "Mostrar também os gastos que costumam acontecer", igual no computador e no celular.
bool mostrarCostume = false;

Widget chaveCostume(Estado e, int quantos, double total) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text('Mostrar também os gastos que costumam acontecer ($quantos, ${brl(total)})'),
    value: mostrarCostume,
    onChanged: (v) {
      mostrarCostume = v;
      e.mudou();
    });

/// As contas do mês e o que vai vir, pela data (as atrasadas primeiro), com os totais. Serve ao computador e ao celular.
Future<
    ({
      List<({cp.Ocorrencia? o, cp.AVir? v, DateTime venc})> linhas,
      bool temContas,
      double pago,
      double falta,
      int atrasadas,
      int costumam,
      double costumamTotal
    })> carregarContas(Estado e) async {
  final hoje = DateTime.now();
  // o que se repete, o anotado e a fatura aparecem junto, sem precisar cadastrar
  final tudo = e.contaId != null
      ? const <cp.AVir>[]
      : await cp.aVir(e.banco, e.ano, e.mes, hoje, await e.banco.lancamentosEntre(DateTime(1900), DateTime(2200)),
          faturas: await e.banco.faturasPrevistas(e.ano, e.mes));
  final (vem, costume) = cp.separarCostume(tudo, await e.banco.categoriasFixas());
  final lista = await cp.doMes(e.banco, e.ano, e.mes, hoje);
  final linhas = <({cp.Ocorrencia? o, cp.AVir? v, DateTime venc})>[
    for (final o in lista) (o: o, v: null, venc: o.vencimento),
    for (final v in [...vem, if (mostrarCostume) ...costume]) (o: null, v: v, venc: v.vencimento),
  ]..sort((a, b) {
      final x = a.o?.situacao == 'atrasada' ? 0 : 1, y = b.o?.situacao == 'atrasada' ? 0 : 1;
      return x != y ? x - y : a.venc.compareTo(b.venc);
    });
  return (
    linhas: linhas,
    temContas: (await cp.listar(e.banco)).isNotEmpty,
    pago: lista.fold(0.0, (a, o) => a + (o.paga?.valor ?? 0)),
    falta: lista.fold(0.0, (a, o) => a + (o.paga == null ? o.conta.valor : 0)) + vem.fold(0.0, (a, v) => a + v.item.valor),
    atrasadas: lista.where((o) => o.situacao == 'atrasada').length,
    costumam: costume.length,
    costumamTotal: costume.fold<double>(0, (a, v) => a + v.item.valor),
  );
}

/// O "Paguei" de uma linha que ainda não é uma conta cadastrada.
Future<void> janelaPagueiAVir(BuildContext context, Estado e, cp.AVir v) {
  final x = v.item;
  final conta = cp.ContaPagar('', x.nome, x.valor, v.vencimento, 1, 1, x.categoria);
  final mes = '${e.ano}-${e.mes.toString().padLeft(2, '0')}';
  return janelaPaguei(context, e, cp.Ocorrencia(conta, mes, v.vencimento, '', null, 'a_vencer', 0), v);
}

class ContasPagarComputador extends StatelessWidget {
  const ContasPagarComputador({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return Scaffold(
      body: FutureBuilder(
        future: carregarContas(e),
        builder: (context, s) {
          if (s.hasError) return Center(child: Text('${s.error}'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final (:linhas, :temContas, :pago, :falta, :atrasadas, :costumam, :costumamTotal) = s.data!;
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const TituloPagina('Contas a pagar'),
                const SizedBox(width: 16),
                Text('${meses[e.mes - 1]} de ${e.ano} · troque o mês na barra lateral',
                    style: Theme.of(context).textTheme.bodySmall),
              ]),
              const SizedBox(height: 10),
              Numeros([
                Numero('A pagar no mês', brl(pago + falta)),
                Numero('Já pago', brl(pago)),
                Numero('Falta pagar', brl(falta)),
                Numero('Atrasadas', '$atrasadas'),
              ]),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                    onPressed: () => janelaConta(context, e),
                    icon: const Icon(Icons.add),
                    label: const Text('Nova conta a pagar')),
              ),
              if (costumam > 0) chaveCostume(e, costumam, costumamTotal),
              const SizedBox(height: 10),
              Expanded(
                child: linhas.isEmpty
                    ? Text(temContas
                        ? 'Nenhuma conta vence neste mês.'
                        : '🧾 Nenhuma conta neste mês. Cadastre o que você tem para pagar: internet, água, parcelas, boletos.')
                    : TabelaEmPaginas(
                        key: ValueKey('pagar ${e.ano} ${e.mes}'),
                        titulos: const ['Conta', 'Vence', 'Valor', 'Parcela', 'Situação', ''],
                        larguras: const [-4, -1, -2, -2, -3, 190],
                        total: linhas.length,
                        chaves: {
                          0: (i) => normalizar(linhas[i].o?.conta.nome ?? linhas[i].v!.item.nome),
                          1: (i) => linhas[i].venc,
                          2: (i) => linhas[i].o?.paga?.valor ?? linhas[i].o?.conta.valor ?? linhas[i].v!.item.valor,
                        },
                        linha: (i) {
                          if (linhas[i].v case final v?) return _linhaAVir(context, e, v);
                          final o = linhas[i].o!;
                          final (texto, cor) = situacaoDaConta(o);
                          return [
                            celula(
                                '${iconeCategoria(o.conta.categoria.isEmpty ? 'Outras despesas' : o.conta.categoria)} ${o.conta.nome}',
                                const TextStyle(fontWeight: FontWeight.w700)),
                            celula(_dm(o.vencimento)),
                            celula(brl(o.paga?.valor ?? o.conta.valor)),
                            celula(o.parcela),
                            celula(texto, TextStyle(color: cor)),
                            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                              if (o.paga == null)
                                FilledButton(
                                    onPressed: () => janelaPaguei(context, e, o), child: const Text('Paguei'))
                              else
                                OutlinedButton(
                                    onPressed: () async {
                                      await cp.desmarcar(e.banco, o.conta.id, o.mes);
                                      e.mudou();
                                    },
                                    child: const Text('Desmarcar')),
                              IconButton(
                                  tooltip: 'Mudar ou excluir esta conta',
                                  onPressed: () => janelaConta(context, e, o.conta),
                                  icon: const Text('✏️')),
                            ]),
                          ];
                        }),
              ),
            ]),
          );
        },
      ),
    );
  }
}
