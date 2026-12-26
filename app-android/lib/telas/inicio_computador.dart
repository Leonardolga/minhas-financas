// Início na tela de computador: os mesmos quadros, na mesma ordem, da página Início do programa do PC.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../insights.dart';
import '../regras.dart';
import 'analises.dart';
import 'comum.dart';

class _Dados {
  late ResumoMes mes, anterior;
  late Insights ins;
  late ({double fixas, double diaADia, double poupanca, List<(String, String, double)> itens}) destino;
  late List<LinhaOrcamento> orcamento;
  late List<Cobranca> cobrancas;
  late List<FaturaSalva> faturas;
  late List<Meta> metas;
  late Map<String, (double, double)> porConta;
  (double, double, double)? investimentos;
  late int semCategoria, nomesEmDuvida, transferencias;
}

Future<_Dados> _carregar(Estado e) async {
  final b = e.banco;
  final d = _Dados();
  d.mes = await b.resumo(e.ano, e.mes, contaId: e.contaId);
  final ant = DateTime(e.ano, e.mes - 1, 1);
  d.anterior = await b.resumo(ant.year, ant.month, contaId: e.contaId);
  d.ins = await calcularInsights(b, e.ano, e.mes);
  d.destino = await fixasDoMes(b, e.ano, e.mes);
  d.orcamento = await b.orcamento(e.ano, e.mes);
  d.cobrancas = await cobrancasParaConferir(b, e.ano, e.mes);
  d.faturas = await b.faturas(ano: e.ano, mes: e.mes);
  d.metas = await b.metas();
  d.porConta = await b.porConta(e.ano, e.mes);
  d.investimentos = await b.resumoInvestimentos(e.ano, e.mes);
  d.semCategoria = (await b.lancamentos(e.ano, e.mes, contaId: e.contaId)).where(semCategoria).length;
  d.nomesEmDuvida = (await b.nomesParecidos()).$2.length;
  d.transferencias = (await b.transferenciasEntreContas()).length;
  return d;
}

class InicioComputador extends StatelessWidget {
  const InicioComputador({super.key, required this.irPara});

  /// Abre outra página do menu (pela chave usada em computador.dart).
  final void Function(String) irPara;

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder<_Dados>(
      future: _carregar(e),
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return _pagina(context, e, s.data!);
      },
    );
  }

  Widget _pagina(BuildContext context, Estado e, _Dados d) {
    final t = Theme.of(context).textTheme;
    final cores = Theme.of(context).colorScheme;
    final r = d.mes;

    // cada quadro preenche o seu lugar na grade; se o conteúdo não couber, encolhe um pouco em vez de rolar
    _Quadro quadro(String titulo, List<Widget> filhos, {String? botao, String? destino}) => _Quadro(
        titulo,
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, l) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                        width: l.maxWidth,
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: filhos)),
                  ),
                ),
              ),
              if (botao != null) TextButton(onPressed: () => irPara(destino!), child: Text(botao)),
            ]),
          ),
        ));
    Widget linha(String a, String b, {Color? cor}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(a, maxLines: 1, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 8),
            Text(b, style: TextStyle(fontWeight: FontWeight.w600, color: cor)),
          ]),
        );

    String variacao(double v, double antes) =>
        antes <= 0 ? '' : '${v >= antes ? '▲' : '▼'} ${((v - antes).abs() / antes * 100).round()}% vs mês anterior';
    Widget numero(String titulo, double valor, String sub, Color cor) => Expanded(
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titulo, style: t.labelLarge),
                FittedBox(
                    child: Text(brl(valor),
                        style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: cor))),
                Text(sub, style: t.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ),
        );
    final prev = d.ins.previsao;

    // ---- do que entrou, para onde foi ----
    final f = d.destino;
    final sobra = r.entradas - f.fixas - f.diaADia - f.poupanca;
    final base = r.entradas > f.fixas + f.diaADia + f.poupanca ? r.entradas : f.fixas + f.diaADia + f.poupanca;
    final partes = [
      ('Contas fixas', f.fixas, const Color(0xFF257DE0)),
      ('Dia a dia', f.diaADia, const Color(0xFFF47230)),
      ('Guardado', f.poupanca, const Color(0xFF00B894)),
      (sobra >= 0 ? 'Sobrou' : 'Faltou', sobra.abs(), sobra >= 0 ? const Color(0xFF9AA5B4) : const Color(0xFFEC4647)),
    ];
    final falta = prev?.falta;
    final destino = Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text('🧾 Do que entrou, para onde foi',
                    style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
            if (falta != null)
              FilledButton.tonalIcon(
                  onPressed: () => _abrirFalta(context, e),
                  icon: const Icon(Icons.receipt_long),
                  label: Text('Falta pagar neste mês: ${brl(falta.total)}')),
            if (f.itens.isNotEmpty) ...[
              const SizedBox(width: 10),
              OutlinedButton.icon(
                  onPressed: () => _abrir(context, 'Contas fixas do mês', [
                        for (final (nome, cat, v) in f.itens)
                          linha('${iconeCategoria(cat)} ${nomeCurto(nome)}', brl(v)),
                      ]),
                  icon: const Icon(Icons.list),
                  label: Text('Ver as ${f.itens.length} contas fixas')),
            ],
          ]),
          const SizedBox(height: 8),
      if (base > 0)
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 22,
            child: Row(children: [
              for (final (i, (_, v, cor)) in partes.indexed)
                if (v > 0 && (i < 3 || sobra > 0))
                  Expanded(flex: (v / base * 1000).round().clamp(1, 1000), child: Container(
                      margin: const EdgeInsets.only(right: 2), color: cor)),
            ]),
          ),
        ),
      const SizedBox(height: 8),
      Row(children: [
        for (final (nome, v, cor) in partes)
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: '● ', style: TextStyle(color: cor)),
                TextSpan(text: '$nome${r.entradas > 0 ? ' · ${(v / r.entradas * 100).round()}%' : ''}'),
              ])),
              Text(brl(v), style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
      ]),
        ]),
      ),
    );

    // ---- maiores gastos ----
    final maiores = r.saidasPorCategoria.entries.where((x) => !categoriasPoupanca.contains(x.key)).take(5);
    final maioresQ = quadro('📊 Maiores gastos', [
      if (maiores.isEmpty) const Text('Sem despesas neste mês.'),
      for (final c in maiores) ...[
        linha('${iconeCategoria(c.key)} ${c.key}', '${brl(c.value)} · ${(c.value / r.saidas * 100).round()}%'),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: LinearProgressIndicator(value: (c.value / r.saidas).clamp(0, 1), minHeight: 6),
        ),
      ],
    ], botao: 'Ver os gráficos completos', destino: 'graficos');

    // ---- orçamento ----
    final orc = d.orcamento.where((l) => l.orcado != null).toList();
    final totalG = orc.fold<double>(0, (a, l) => a + l.gasto), totalO = orc.fold<double>(0, (a, l) => a + l.orcado!);
    final passou = orc.where((l) => l.gasto > l.orcado!).toList();
    final perto = orc.where((l) => l.gasto <= l.orcado! && l.gasto >= .8 * l.orcado!).toList();
    final orcQ = quadro(
        '🎯 Orçamento',
        [
          if (totalO <= 0)
            const Text('Você ainda não definiu um orçamento.')
          else ...[
            Text('${(totalG / totalO * 100).round()}% usado · ${brl(totalG)} de ${brl(totalO)}'),
            const SizedBox(height: 6),
            LinearProgressIndicator(
                value: (totalG / totalO).clamp(0, 1),
                minHeight: 8,
                color: totalG > totalO ? corAlerta(context) : totalG >= .8 * totalO ? corAtencao(context) : corEntrada(context)),
            const SizedBox(height: 8),
            if (passou.isNotEmpty)
              Text('🚨 Passou do limite: ${passou.map((l) => l.categoria.nome).join(', ')}'),
            if (perto.isNotEmpty) Text('⚠️ Perto do limite: ${perto.map((l) => l.categoria.nome).join(', ')}'),
            if (passou.isEmpty && perto.isEmpty) const Text('✅ Todas as categorias dentro do orçamento.'),
          ],
        ],
        botao: totalO <= 0 ? 'Definir orçamento' : 'Ajustar orçamento',
        destino: 'orcamento');

    // ---- avisos, fatura, investimentos, metas, contas ----
    final avisos = <String>[
      for (final c in d.cobrancas.take(2))
        '${c.tipo == 'dobro' ? '👯' : c.tipo == 'acima' ? '⚡' : '🆕'} ${nomeCurto(c.nome)} (${brl(c.valor)}): ${c.texto}',
      for (final x in d.ins.foraDoNormal.take(2))
        '🚨 ${x.categoria} acima do normal: ${brl(x.gasto)} (+${(x.pct * 100).round()}%)',
    ];
    for (final x in d.ins.dicas.take(avisos.length < 3 ? 3 - avisos.length : 0)) {
      avisos.add('💰 ${x.titulo}: até ${brl(x.economia * 12)} por ano');
    }
    final quadros = <_Quadro>[
      quadro('💡 Avisos', [
        if (avisos.isEmpty) const Text('✅ Nada fora do normal neste mês.'),
        for (final a in avisos) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(a)),
      ], botao: 'Ver todos os avisos', destino: 'avisos'),
      if (d.faturas.isNotEmpty || r.cartao != 0)
        quadro('💳 Fatura do cartão', [
          for (final x in d.faturas) linha('${x.nome} · vence ${dataCurta(x.vencimento)}', brl(x.total)),
          if (d.faturas.isEmpty) linha('Já somada nas categorias', brl(r.cartao)),
        ], botao: 'Ver a fatura', destino: 'cartao'),
      if (d.investimentos case (final aplicado, final resgatado, final liquido))
        quadro('📈 Investimentos', [
          linha('Aplicado no mês', brl(aplicado)),
          linha('Resgatado no mês', brl(resgatado)),
          linha(liquido >= 0 ? 'Continua aplicado' : 'Resgatou a mais', brl(liquido.abs())),
        ]),
      quadro(
          '🏁 Metas',
          [
            if (d.metas.isEmpty)
              const Text('Junte dinheiro para uma viagem, uma reserva ou uma compra grande.'),
            for (final m in d.metas.take(3)) ...[
              linha(m.nome, '${brl(m.juntado)} de ${brl(m.alvo)}'),
              Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: LinearProgressIndicator(value: m.progresso.clamp(0, 1), minHeight: 6)),
            ],
          ],
          botao: d.metas.isEmpty ? 'Criar uma meta' : 'Ver e editar as metas',
          destino: 'metas'),
      if (d.porConta.length >= 2)
        quadro('🏦 Por conta', [
          for (final x in d.porConta.entries)
            Row(children: [
              Expanded(child: Text(x.key)),
              Text('+${brl(x.value.$1)}   ', style: TextStyle(color: corEntrada(context))),
              Text('−${brl(x.value.$2)}', style: TextStyle(color: corSaida(context))),
            ]),
        ], botao: 'Ver as contas', destino: 'bancarias'),
    ];

    Widget aviso(String texto, String botao, String para) => Expanded(
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                const SizedBox(width: 4),
                Expanded(child: Text(texto, maxLines: 3, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 10),
                FilledButton(
                    style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.standard,
                        minimumSize: const Size(180, 48),
                        textStyle: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                    onPressed: () => irPara(para),
                    child: Text(botao)),
              ]),
            ),
          ),
        );
    final avisosDoTopo = <Widget>[
      if (d.semCategoria > 0)
        aviso('🏷️ ${qtd(d.semCategoria, 'lançamento')} sem categoria.', 'Categorizar agora', 'categorizar'),
      if (d.transferencias > 0)
        aviso('🔁 ${qtd(d.transferencias, 'transferência')} entre as suas contas para confirmar.', 'Conferir', 'contas'),
      if (d.nomesEmDuvida > 0)
        aviso('🏪 ${d.nomesEmDuvida} par(es) de nomes parecidos para responder.', 'Responder', 'nomes'),
    ];

    // A página ocupa a janela inteira, sem rolagem (só rola se a janela for muito baixa).
    return LayoutBuilder(builder: (context, lim) {
      final altura = lim.maxHeight < 640 ? 640.0 : lim.maxHeight;
      return SingleChildScrollView(
        child: SizedBox(
          height: altura,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                    child: Text('${meses[e.mes - 1]} de ${e.ano}',
                        style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
                OutlinedButton.icon(
                    onPressed: () => salvarRelatorio(context, e),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Relatório PDF')),
              ]),
              const SizedBox(height: 8),
              if (avisosDoTopo.isNotEmpty) ...[
                IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final (i, a) in avisosDoTopo.indexed) ...[if (i > 0) const SizedBox(width: 10), a],
                  ]),
                ),
                const SizedBox(height: 8),
              ],
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  numero('Entrou', r.entradas, variacao(r.entradas, d.anterior.entradas), corEntrada(context)),
                  const SizedBox(width: 10),
                  numero('Saiu', r.saidas, variacao(r.saidas, d.anterior.saidas), corSaida(context)),
                  const SizedBox(width: 10),
                  numero(r.saldo >= 0 ? 'Sobrou' : 'Faltou', r.saldo.abs(), 'entradas menos saídas',
                      r.saldo >= 0 ? cores.primary : corAlerta(context)),
                  const SizedBox(width: 10),
                  prev != null
                      ? numero('Previsão de gastos', prev.previsto, 'faltam ${brl(prev.previsto - prev.jaGasto)}',
                          cores.onSurface)
                      : numero('Guardado no mês', f.poupanca, 'transferências para a poupança', cores.onSurface),
                ]),
              ),
              const SizedBox(height: 8),
              if (r.quantidade == 0)
                Expanded(
                    child: Vazio('📝', 'Nenhum lançamento em ${meses[e.mes - 1].toLowerCase()}/${e.ano}',
                        'Importe o extrato ou anote um lançamento.'))
              else ...[
                destino,
                const SizedBox(height: 8),
                Expanded(child: _Grade([maioresQ, orcQ, ...quadros])),
              ],
            ]),
          ),
        ),
      );
    });
  }

  void _abrir(BuildContext context, String titulo, List<Widget> filhos) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: Text(titulo),
          content: SizedBox(width: 520, child: Column(mainAxisSize: MainAxisSize.min, children: filhos)),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
        ),
      );

  /// A lista muda enquanto a janela está aberta, por isso ela é recalculada a cada mudança.
  void _abrirFalta(BuildContext context, Estado e) => _abrir(context, 'Falta pagar neste mês', [
        ListenableBuilder(
          listenable: e,
          builder: (_, _) => FutureBuilder<Insights>(
            future: calcularInsights(e.banco, e.ano, e.mes),
            builder: (_, s) {
              final falta = s.data?.previsao?.falta;
              if (falta == null) return const Center(child: CircularProgressIndicator());
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Total: ${brl(falta.total)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ListaFalta(e, falta),
              ]);
            },
          ),
        ),
      ]);
}

class _Quadro {
  const _Quadro(this.titulo, this.card);
  final String titulo;
  final Widget card;
}

/// Quadros que enchem o espaço disponível. Os que não couberem ficam atrás dos botões de cima.
class _Grade extends StatefulWidget {
  const _Grade(this.quadros);
  final List<_Quadro> quadros;
  @override
  State<_Grade> createState() => _GradeState();
}

class _GradeState extends State<_Grade> {
  int _pagina = 0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, lim) {
        final todos = widget.quadros;
        final colunas = lim.maxWidth >= 2000 ? 4 : lim.maxWidth >= 1000 ? 3 : 2;
        const alturaMinima = 230.0, botoes = 48.0;
        int linhasEm(double h) => ((h + 10) / (alturaMinima + 10)).floor().clamp(1, 3);
        final cabeTudo = todos.length <= colunas * linhasEm(lim.maxHeight);
        final porPagina = cabeTudo ? todos.length : colunas * linhasEm(lim.maxHeight - botoes);
        final paginas = [
          for (var i = 0; i < todos.length; i += porPagina)
            todos.sublist(i, i + porPagina < todos.length ? i + porPagina : todos.length)
        ];
        final atual = _pagina < paginas.length ? _pagina : 0;
        final visiveis = paginas[atual];
        final linhas = (visiveis.length / colunas).ceil();
        // divide por igual entre as linhas, sem deixar lugar vazio
        final porLinha = [for (var i = 0; i < linhas; i++) (visiveis.length + i) ~/ linhas].reversed.toList();
        var k = 0;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (paginas.length > 1)
            SizedBox(
              height: botoes,
              child: Align(
                alignment: Alignment.topLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: [
                      for (var i = 0; i < paginas.length; i++)
                        ButtonSegment(value: i, label: Text(paginas[i].map((q) => q.titulo).join('   '))),
                    ],
                    selected: {atual},
                    onSelectionChanged: (v) => setState(() => _pagina = v.first),
                  ),
                ),
              ),
            ),
          for (var i = 0; i < linhas; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var j = 0; j < porLinha[i]; j++) ...[
                  if (j > 0) const SizedBox(width: 10),
                  Expanded(child: visiveis[k++].card),
                ],
              ]),
            ),
          ],
        ]);
      });
}
