// A página Gráficos do computador, como a pagina_painel do app.py: os três números do mês e as cinco abas.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../contas_bancarias.dart';
import '../estado.dart';
import '../formato.dart';
import '../insights.dart';
import '../painel_dados.dart';
import '../regras.dart';
import 'cartao.dart' show trocarCategoriaDoItem;
import 'graficos_base.dart';
import 'quadros.dart';
import 'tabela.dart';
import 'dobro.dart';

class _Dados {
  final Historico h;
  final List<Lancamento> lancs;
  final List<Conta> contas;
  final List<FaturaSalva> faturas;
  final Map<int, List<ItemSalvo>> itens; // fatura → itens
  final List<LinhaOrcamento> orcamento;
  final Previsao? previsao;
  final List<(String, List<(int, double)>)> saldos;
  final Map<int, DateTime> pagasAntes;
  final List<({int id, String cartao, double total, double soma})> naoFecham;
  const _Dados(
      this.h, this.lancs, this.contas, this.faturas, this.itens, this.orcamento, this.previsao, this.saldos, this.pagasAntes,
      this.naoFecham);
}

class GraficosComputador extends StatefulWidget {
  const GraficosComputador({super.key, required this.irPara});
  final void Function(String) irPara;
  @override
  State<GraficosComputador> createState() => _GraficosComputadorState();
}

class _GraficosComputadorState extends State<GraficosComputador> {
  late int _aba;
  int _mes = 0, _evol = 0, _contaSel = 0, _cartao = 0, _cartaoVer = 0, _pix = 0, _pagContas = 0;
  bool _tabela = false, _pronto = false;
  int _verCartao = 0; // 0 = cartão junto, 1 = por categoria
  Mes? _dentroDoCartao; // o mês em que o cartão está aberto
  Future<_Dados>? _dados;

  Future<_Dados> _carregar(Estado e) async {
    final b = e.banco;
    final faturas = await b.faturas();
    final insights = await calcularInsights(b, e.ano, e.mes);
    return _Dados(
      await lerHistorico(b),
      await b.lancamentosEntre(DateTime(1900), DateTime(2200)),
      await b.contas(),
      faturas,
      {for (final f in faturas) f.id: await b.itensFatura(f.id)},
      await b.orcamento(e.ano, e.mes),
      insights.previsao,
      await saldoDasContas(b, e.ano, e.mes, contaId: e.contaId),
      await b.pagasAntes(e.ano, e.mes),
      await b.faturasQueNaoFecham(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final e = EstadoScope.of(context); // muda quando o mês ou os lançamentos mudam
    if (!_pronto) {
      _pronto = true;
      _aba = e.abaGraficos ?? 0;
      e.abaGraficos = null;
    }
    _dados = _carregar(e);
  }

  void _verCategoria(Estado e, String categoria) {
    e.categoriaPedida = categoria;
    widget.irPara('lancamentos');
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return Scaffold(
      body: FutureBuilder<_Dados>(
        future: _dados,
        builder: (context, s) {
          if (s.hasError) return Center(child: Text('${s.error}'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final d = s.data!;
          if (d.lancs.isEmpty && d.faturas.isEmpty) {
            return const Center(
                child: Text('📊 Os gráficos aparecem aqui\n\nImporte pelo menos um extrato para ver os gastos por '
                    'categoria. Com dois meses ou mais, o painel também compara um mês com o outro.',
                    textAlign: TextAlign.center));
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ..._topo(context, e, d),
              Abas(const [
                '📅 Este mês',
                '🏦 Contas bancárias',
                '💳 Cartão de crédito',
                '📈 Evolução',
                '👥 PIX e pessoas'
              ], _aba, (i) => setState(() => _aba = i)),
              const SizedBox(height: 10),
              if (_aba == 2) AvisoFaturasRepetidas(e),
              Expanded(
                  child: switch (_aba) {
                0 => _esteMes(context, e, d),
                1 => _contas(context, e, d),
                2 => _faturas(context, e, d),
                3 => _evolucao(context, e, d),
                _ => _pessoas(context, e, d),
              }),
            ]),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------- resumo do mês
  List<Widget> _topo(BuildContext context, Estado e, _Dados d) {
    final atual = d.h.total((e.ano, e.mes));
    final a = mesesAtras(e.ano, e.mes, 1);
    final ant = d.h.total(a);
    final internas = d.lancs.where((l) =>
        l.data.year == e.ano && l.data.month == e.mes && l.interna && l.categoria != 'Aplicação' && l.categoria != 'Resgate');
    var nota = ant.temDados
        ? 'Comparado com ${meses[a.$2 - 1].toLowerCase()}/${a.$1}.'
        : 'Sem dados do mês anterior para comparar.';
    if (internas.isNotEmpty) {
      double soma(String t) => internas.where((l) => l.tipo == t).fold(0.0, (s, l) => s + l.valor);
      nota += ' Fora dos totais: transferências entre contas próprias (enviado ${brl(soma('saida'))}, recebido '
          '${brl(soma('entrada'))}).';
    }
    if (!atual.temDados) nota = 'Nenhum lançamento em ${meses[e.mes - 1]}/${e.ano}. $nota';

    Numero numero(String rotulo, double v, double antes, String ajuda, {bool menorMelhor = false, bool saldo = false}) {
      final delta = ant.temDados && atual.temDados ? (saldo ? deltaSaldoTexto : deltaTexto)(v, antes) : null;
      final bom = (v >= antes) != menorMelhor;
      return Numero(rotulo, brl(v.abs()), ajuda: ajuda, sub: delta, corSub: bom ? verde : vermelho);
    }

    return [
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        const TituloPagina('Gráficos'),
        const SizedBox(width: 16),
        Expanded(
            child: legendaPequena(
                context,
                '${meses[e.mes - 1]} de ${e.ano} · troque o mês na barra lateral'
                '${d.faturas.isEmpty ? '' : ' · nos meses com fatura importada, as compras do cartão entram em cada categoria no lugar do pagamento da fatura'}')),
      ]),
      const SizedBox(height: 8),
      Numeros([
        numero('Entradas', atual.entradas, ant.entradas, 'Em relação ao mês anterior.'),
        numero(
            'Saídas',
            atual.saidas,
            ant.saidas,
            'Em relação ao mês anterior. Nos meses com fatura importada, contam as compras do cartão no lugar do '
                'pagamento da fatura.',
            menorMelhor: true),
        numero(atual.saldo >= 0 ? 'Sobrou no mês' : 'Faltou no mês', atual.saldo, ant.saldo,
            'Entradas menos saídas do mês. Em relação ao mês anterior.', saldo: true),
      ]),
      const SizedBox(height: 4),
      legendaPequena(context, nota),
      const SizedBox(height: 8),
    ];
  }

  // ---------------------------------------------------------------- este mês
  Widget _esteMes(BuildContext context, Estado e, _Dados d) {
    final cats = d.h.categorias[(e.ano, e.mes)] ?? const <String, double>{};
    final a = mesesAtras(e.ano, e.mes, 1);
    final antes = d.h.categorias[a] ?? const <String, double>{};
    final doMes = cats.entries.where((c) => c.value > 0).map((c) => (c.key, c.value)).toList()
      ..sort((x, y) => y.$2.compareTo(x.$2));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Abas(const ['Ritmo e para onde foi', 'Orçamento do mês', 'Comparação por categoria'], _mes,
          (i) => setState(() => _mes = i)),
      const SizedBox(height: 10),
      Expanded(
          child: switch (_mes) {
        0 => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(flex: 6, child: _ritmo(context, e, d)),
            const SizedBox(width: 16),
            Expanded(flex: 5, child: _paraOndeFoi(context, e, d, cats, antes, doMes)),
          ]),
        1 => _orcamento(context, d),
        _ => _comparacao(context, e, d, cats, antes),
      }),
    ]);
  }

  /// Com fatura importada no mês, a rosca começa com o cartão numa fatia só, que abre por dentro.
  Widget _paraOndeFoi(BuildContext context, Estado e, _Dados d, Map<String, double> cats,
      Map<String, double> antes, List<(String, double)> doMes) {
    final mes = (e.ano, e.mes);
    final itens = d.h.cartao[mes] ?? const <(String, double)>[];
    final (fatias, dentro) = cartaoJunto(cats, itens);
    if (itens.isNotEmpty && _dentroDoCartao == mes) {
      return Quadro('💳 Cartão de crédito · por dentro',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                    onPressed: () => setState(() => _dentroDoCartao = null), child: const Text('‹ Voltar'))),
            const SizedBox(height: 8),
            Expanded(
                child: Rosca(dentro, brl(dentro.fold(0.0, (a, x) => a + x.$2)), icone: iconeCategoria)),
            legendaPequena(context, 'As porcentagens aqui são sobre o total do cartão. Os totais do mês não mudam.'),
          ]));
    }
    final junto = itens.isNotEmpty && _verCartao == 0;
    final antesJunto = {
      for (final (c, v) in cartaoJunto(antes, d.h.cartao[mesesAtras(e.ano, e.mes, 1)] ?? const []).$1) c: v
    };
    final saidas = brl(d.h.total(mes).saidas);
    return Quadro('Para onde foi o dinheiro',
        ajuda: itens.isEmpty
            ? null
            : 'Cartão junto: as compras das faturas do mês numa fatia só, que você abre para ver o que tem dentro. '
                'Por categoria: cada compra do cartão somada à categoria dela.',
        child: doMes.isEmpty
            ? legendaPequena(context, 'Sem despesas neste mês.')
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (itens.isNotEmpty) ...[
                  Abas(const ['Cartão junto', 'Por categoria'], _verCartao, (i) => setState(() => _verCartao = i)),
                  const SizedBox(height: 8),
                ],
                Expanded(
                    child: junto
                        ? Rosca(fatias, saidas,
                            antes: antesJunto,
                            icone: iconeCategoria,
                            destaque: 'Cartão de crédito',
                            aoAbrir: () => setState(() => _dentroDoCartao = mes))
                        : Rosca(doMes, saidas, antes: antes, icone: iconeCategoria)),
                if (junto) legendaPequena(context, 'Clique no cartão para ver o que tem dentro.'),
              ]));
  }

  Widget _ritmo(BuildContext context, Estado e, _Dados d) {
    final (atual, media, n) = ritmo(d.h, e.ano, e.mes);
    final hoje = DateTime.now();
    final corrente = hoje.year == e.ano && hoje.month == e.mes;
    final ate = corrente ? hoje.day : atual.length;
    final prev = corrente && d.previsao?.semHistorico == false ? d.previsao!.previsto : null;
    final x = [for (var i = 1; i <= atual.length; i++) '$i'];
    final series = [
      Serie('Este mês', azul, atual.sublist(0, ate)),
      if (n > 0) Serie('Média dos $n meses anteriores', cinza, media),
      if (prev != null && ate < atual.length)
        Serie('Previsão', laranja, [
          for (var i = 0; i < atual.length; i++)
            i < ate - 1
                ? double.nan
                : atual[ate - 1] + (prev - atual[ate - 1]) * (i - (ate - 1)) / (atual.length - ate)
        ], tracejada: true),
    ];
    return Quadro('Ritmo do mês',
        child: (d.h.gastos[(e.ano, e.mes)] ?? const []).isEmpty
            ? legendaPequena(context, 'Sem despesas neste mês.')
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: Linhas(x, series, passo: 5)),
                const SizedBox(height: 6),
                legendaPequena(
                    context,
                    'Gasto somado dia a dia (sem poupança)${n > 0 ? ', comparado com a média dos $n meses anteriores' : ''}'
                    '${prev != null ? '. O tracejado laranja vai até a previsão do fim do mês.' : '.'}'
                    ' Linha azul acima da cinza = gastando mais rápido que o normal.'),
              ]));
  }

  Widget _orcamento(BuildContext context, _Dados d) {
    final linhas = d.orcamento.where((l) => (l.orcado ?? 0) > 0).toList()
      ..sort((a, b) => (b.gasto / b.orcado!).compareTo(a.gasto / a.orcado!));
    if (linhas.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Nenhum orçamento definido ainda.'),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () => widget.irPara('orcamento'), child: const Text('🎯 Definir o orçamento')),
      ]);
    }
    final totalO = linhas.fold(0.0, (a, l) => a + l.orcado!);
    final totalG = linhas.fold(0.0, (a, l) => a + l.gasto);
    return Quadro('Orçamento do mês',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
              child: ListaEmPaginas(altura: 44, itens: [
            for (final l in linhas)
              () {
                final p = l.gasto / l.orcado!;
                final cor = p > 1 ? const Color(0xFFDC3C3D) : (p >= .8 ? const Color(0xFFFBB315) : const Color(0xFF0AAC23));
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text('${l.categoria.icone} ${l.categoria.nome}', maxLines: 1)),
                    Text('${brl(l.gasto)} / ${brl(l.orcado!)} · ${(p * 100).round()}%${p > 1 ? ' ⚠️' : ''}'),
                  ]),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                      value: p.clamp(0.0, 1.0),
                      minHeight: 12,
                      color: cor,
                      borderRadius: BorderRadius.circular(4),
                      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest),
                ]);
              }()
          ])),
          legendaPequena(
              context,
              'Total nas categorias com orçamento: ${brl(totalG)} de ${brl(totalO)} (${(totalG / totalO * 100).round()}%). '
              'Verde: dentro · amarelo: acima de 80% · vermelho: passou.'),
        ]));
  }

  Widget _comparacao(BuildContext context, Estado e, _Dados d, Map<String, double> cats, Map<String, double> antes) {
    final anoPassado = (e.ano - 1, e.mes);
    final temAno = d.h.total(anoPassado).temDados;
    final doAno = d.h.categorias[anoPassado] ?? const <String, double>{};
    final nomes = {...cats.keys, ...antes.keys}.where((c) => (cats[c] ?? 0) > 0 || (antes[c] ?? 0) > 0).toList()
      ..sort((a, b) => (cats[b] ?? 0).compareTo(cats[a] ?? 0));
    if (nomes.isEmpty) return legendaPequena(context, 'Sem despesas para comparar.');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
          child: TabelaEmPaginas(
        key: ValueKey('comp ${e.ano} ${e.mes} $temAno'),
        titulos: [
          'Categoria',
          'Este mês',
          'Mês anterior',
          'Variação',
          if (temAno) ...['${meses[e.mes - 1]}/${e.ano - 1}', 'Variação no ano'],
        ],
        larguras: [-4, -2, -2, -3, if (temAno) ...[-2, -3]],
        total: nomes.length,
        chaves: {
          0: (i) => normalizar(nomes[i]),
          1: (i) => cats[nomes[i]] ?? 0,
          2: (i) => antes[nomes[i]] ?? 0,
          if (temAno) 4: (i) => doAno[nomes[i]] ?? 0,
        },
        linha: (i) {
          final c = nomes[i], v = cats[c] ?? 0;
          return [
            celula('${iconeCategoria(c)} $c'),
            celula(brl(v)),
            celula(brl(antes[c] ?? 0)),
            celula(variacaoTexto(v, antes[c] ?? 0)),
            if (temAno) ...[celula(brl(doAno[c] ?? 0)), celula(variacaoTexto(v, doAno[c] ?? 0))],
          ];
        },
        aoTocar: (i) => _verCategoria(e, nomes[i]),
      )),
      const SizedBox(height: 6),
      legendaPequena(context, 'Clique numa linha para ver os lançamentos dessa categoria.'),
    ]);
  }

  // ---------------------------------------------------------------- contas bancárias
  Widget _contas(BuildContext context, Estado e, _Dados d) {
    if (d.contas.isEmpty) {
      return const Text('Nenhuma conta ainda. Cada extrato importado fica ligado a uma conta; elas aparecem aqui, '
          'cada uma separada, como as faturas do cartão.');
    }
    final linhas = resumoContas(d.contas, d.lancs, e.ano, e.mes, DateTime.now());
    final sel = _contaSel > linhas.length ? 0 : _contaSel;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Abas(['Todas lado a lado', for (final r in linhas) r.nome], sel, (i) => setState(() => _contaSel = i)),
      const SizedBox(height: 10),
      Expanded(child: sel == 0 ? _todasAsContas(context, e, linhas) : _umaConta(context, e, d, linhas[sel - 1])),
    ]);
  }

  Widget _todasAsContas(BuildContext context, Estado e, List<ResumoConta> linhas) {
    final paginas = (linhas.length / 3).ceil();
    final pag = _pagContas < paginas ? _pagContas : 0;
    final vistas = linhas.skip(pag * 3).take(3).toList();
    final t = Theme.of(context).textTheme;
    Widget conta(ResumoConta r) => Container(
          decoration: bordaQuadro(context),
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(
                '🏦 ${r.nome}${r.banco.isNotEmpty && !r.nome.toLowerCase().contains(r.banco.toLowerCase()) ? ' · ${r.banco}' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Row(children: [
              Text(r.saldo == null ? 'Saldo' : 'Saldo em ${dataCurta(r.saldoDia!)}', style: t.bodySmall),
              if (r.saldo == null) ...[
                const SizedBox(width: 6),
                const Tooltip(
                    message: 'O extrato desta conta não trouxe o saldo (só OFX e PDF do BB trazem).',
                    child: Icon(Icons.help_outline, size: 16)),
              ],
            ]),
            Text(r.saldo == null ? '–' : brl(r.saldo!), style: t.headlineSmall),
            Text.rich(TextSpan(children: [
              const TextSpan(text: 'Entrou '),
              TextSpan(text: brl(r.mes.entradas), style: const TextStyle(color: azul, fontWeight: FontWeight.w700)),
              const TextSpan(text: '   Saiu '),
              TextSpan(text: brl(r.mes.saidas), style: const TextStyle(color: laranja, fontWeight: FontWeight.w700)),
            ])),
            Text.rich(TextSpan(children: [
              TextSpan(text: r.mes.sobra >= 0 ? 'Sobrou ' : 'Faltou '),
              TextSpan(
                  text: brl(r.mes.sobra.abs()),
                  style: TextStyle(color: r.mes.sobra >= 0 ? azul : vermelho, fontWeight: FontWeight.w700)),
            ])),
            if (r.mes.enviado > 0 || r.mes.recebido > 0)
              Text('Entre as suas contas: enviou ${brl(r.mes.enviado)}, recebeu ${brl(r.mes.recebido)}',
                  maxLines: 2, style: t.bodySmall),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 16),
            Expanded(child: i < vistas.length ? conta(vistas[i]) : const SizedBox()),
          ],
          if (paginas > 1)
            IconButton(
                tooltip: 'Mais contas',
                onPressed: () => setState(() => _pagContas = (pag + 1) % paginas),
                icon: const Icon(Icons.chevron_right)),
        ]),
      ),
      const SizedBox(height: 10),
      Subtitulo('Entrou e saiu em ${meses[e.mes - 1].toLowerCase()}/${e.ano}'),
      Expanded(
          child: Barras([for (final r in linhas) r.nome], [
        Serie('Entrou', azul, [for (final r in linhas) r.mes.entradas]),
        Serie('Saiu', laranja, [for (final r in linhas) r.mes.saidas]),
      ])),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
            child: legendaPequena(
                context,
                'Transferências entre as suas próprias contas não contam como entrada nem saída. O saldo vem do '
                'último extrato (OFX ou PDF do BB) e anda dia a dia com os lançamentos.')),
        OutlinedButton(onPressed: () => widget.irPara('contas'), child: const Text('🏦 Dar nome e organizar as contas')),
      ]),
    ]);
  }

  Widget _umaConta(BuildContext context, Estado e, _Dados d, ResumoConta r) {
    final cats = [for (final c in categoriasDaConta(d.lancs, r.id, e.ano, e.mes)) (c.key, c.value)];
    final mm = mesAMes(d.lancs, r.id, e.ano);
    Numero n(String rotulo, double v, double antes, {bool menorMelhor = false}) {
      final delta = deltaTexto(v, antes);
      return Numero(rotulo, brl(v), sub: delta, corSub: (v >= antes) != menorMelhor ? verde : vermelho);
    }

    var nota = 'Comparado com o mês anterior desta conta.';
    if (r.mes.enviado > 0 || r.mes.recebido > 0) {
      nota += ' Fora desses números: transferências entre as suas contas (enviou ${brl(r.mes.enviado)}, recebeu '
          '${brl(r.mes.recebido)}).';
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Numeros([
        n('Entrou', r.mes.entradas, r.anterior.entradas),
        n('Saiu', r.mes.saidas, r.anterior.saidas, menorMelhor: true),
        Numero(r.mes.sobra >= 0 ? 'Sobrou' : 'Faltou', brl(r.mes.sobra.abs())),
        r.saldo == null
            ? const Numero('Saldo', '–', ajuda: 'O extrato desta conta não trouxe o saldo (só OFX e PDF do BB trazem).')
            : Numero('Saldo em ${dataCurta(r.saldoDia!)}', brl(r.saldo!)),
      ]),
      const SizedBox(height: 4),
      legendaPequena(context, nota),
      const SizedBox(height: 8),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
              child: Quadro('No que foi gasto',
                  child: cats.isEmpty
                      ? legendaPequena(context, 'Nenhuma saída desta conta em ${meses[e.mes - 1].toLowerCase()}/${e.ano}.')
                      : Rosca(cats, brl(r.mes.saidas), icone: iconeCategoria))),
          const SizedBox(width: 16),
          Expanded(
              child: Quadro('Mês a mês · ${e.ano}',
                  child: Barras(mesesCurtos, [
                    Serie('Entrou', azul, [for (final m in mm) m.entradas]),
                    Serie('Saiu', laranja, [for (final m in mm) m.saidas]),
                  ]))),
        ]),
      ),
      if (r.id != semConta) ...[
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
              onPressed: () {
                e.filtrarConta(r.id);
                widget.irPara('lancamentos');
              },
              child: const Text('📒 Ver os lançamentos desta conta')),
        ),
      ],
    ]);
  }

  // ---------------------------------------------------------------- cartão de crédito
  Widget _faturas(BuildContext context, Estado e, _Dados d) {
    String nome(FaturaSalva f) => '${f.banco} · final ${f.cartao.isEmpty ? '?' : f.cartao}';
    final cartoes = {for (final f in d.faturas) nome(f)}.toList()..sort();
    final sel = cartoes.length >= 2 && _cartao <= cartoes.length ? _cartao : 0;
    bool doCartao(FaturaSalva f) => sel == 0 || nome(f) == cartoes[sel - 1];
    List<FaturaSalva> doMes(Mes m) =>
        d.faturas.where((f) => doCartao(f) && f.vencimento.year == m.$1 && f.vencimento.month == m.$2).toList();
    final faturas = doMes((e.ano, e.mes));
    final filtro = cartoes.length >= 2
        ? Abas(['Todos', ...cartoes], sel, (i) => setState(() => _cartao = i))
        : const SizedBox.shrink();
    if (faturas.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        filtro,
        const SizedBox(height: 8),
        Text('Nenhuma fatura ${sel == 0 ? 'de cartão' : 'do cartão ${cartoes[sel - 1]}'} com vencimento em '
            '${meses[e.mes - 1].toLowerCase()}/${e.ano}. Importe as faturas em Importar › 💳 Fatura do cartão.'),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () => widget.irPara('importar'), child: const Text('📥 Importar')),
      ]);
    }
    List<ItemSalvo> itensDe(List<FaturaSalva> fs) => [for (final f in fs) ...?d.itens[f.id]];
    double soma(Iterable<ItemSalvo> it) => it.fold(0.0, (a, i) => a + i.valor);
    final itens = itensDe(faturas);
    final gasto = soma(itens);
    final anteriores = doMes(mesesAtras(e.ano, e.mes, 1));
    final gastoAnt = anteriores.isEmpty ? null : soma(itensDe(anteriores));
    final boleto = faturas.fold(0.0, (a, f) => a + f.total);
    final parcelas = soma(itens.where((i) => i.parcela.isNotEmpty));
    final ids = {for (final f in faturas) f.id};
    var nota = notaDoCartao(faturas.length, {
      for (final x in d.pagasAntes.entries)
        if (ids.contains(x.key)) x.key: x.value
    });
    if (boleto < gasto - .01) nota += ' O boleto ficou menor porque parte da fatura foi paga antes do fechamento.';
    final porCat = <String, double>{};
    for (final i in itens.where((i) => i.valor > 0)) {
      porCat.update(i.categoria, (v) => v + i.valor, ifAbsent: () => i.valor);
    }
    final cats = porCat.entries.map((c) => (c.key, c.value)).toList()..sort((a, b) => b.$2.compareTo(a.$2));
    final doAno = [for (var m = 1; m <= 12; m++) soma(itensDe(doMes((e.ano, m))))];
    final comFatura = doAno.where((v) => v > 0).toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (cartoes.length >= 2) filtro,
        Abas(const ['Gráficos', 'Tudo o que está na fatura'], _cartaoVer, (i) => setState(() => _cartaoVer = i)),
        for (final f in faturas)
          Text('${f.banco} · cartão final ${f.cartao.isEmpty ? '?' : f.cartao} · ${referenteA(f.vencimento)}'
              '${f.emissao == null ? '' : ' · fechou em ${dataLonga(f.emissao!)}'} · vence em ${dataLonga(f.vencimento)}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
      ]),
      for (final x in d.naoFecham)
        if (ids.contains(x.id))
          legendaPequena(
              context,
              '⚠️ A soma das compras da fatura final ${x.cartao.isEmpty ? '?' : x.cartao} (${brl(x.soma)}) não bate com o '
              'total dela (${brl(x.total)}). Se não for de propósito, importe o PDF de novo.'),
      const SizedBox(height: 8),
      if (_cartaoVer == 0) ...[
        Numeros([
          Numero('Gastos na fatura', brl(gasto),
              sub: gastoAnt == null ? null : deltaTexto(gasto, gastoAnt),
              corSub: gastoAnt != null && gasto <= gastoAnt ? verde : vermelho),
          Numero('Compras novas', brl(gasto - parcelas)),
          Numero('Parcelas de compras antigas', brl(parcelas)),
          Numero('Valor do boleto', brl(boleto)),
        ]),
        const SizedBox(height: 4),
        legendaPequena(context, nota),
        const SizedBox(height: 8),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: Quadro('No que foi gasto', child: Rosca(cats, brl(gasto), icone: iconeCategoria))),
            const SizedBox(width: 16),
            Expanded(
                child: Quadro('Fatura mês a mês · ${e.ano}',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(
                          child: Barras(mesesCurtos, [Serie('Gastos', laranja, doAno)],
                              legenda: false,
                              coresPorBarra: [for (var m = 1; m <= 12; m++) m == e.mes ? laranja : cinza])),
                      if (comFatura.isNotEmpty)
                        legendaPequena(
                            context,
                            'Média de ${brl(comFatura.reduce((a, b) => a + b) / comFatura.length)} por mês em '
                            '${e.ano} (${comFatura.length} ${comFatura.length == 1 ? 'mês' : 'meses'} com fatura).'),
                    ]))),
          ]),
        ),
      ] else ...[
        Expanded(
            child: TabelaEmPaginas(
          key: ValueKey('fatura ${e.ano} ${e.mes} $sel'),
          titulos: const ['Data da compra', 'Descrição', 'Parcela', 'Valor (R\$)', 'Categoria', 'Exterior'],
          larguras: const [150, -5, 100, 140, -3, 100],
          total: itens.length,
          chaves: {
            0: (i) => itens[i].data.millisecondsSinceEpoch,
            1: (i) => normalizar(itens[i].descricao),
            3: (i) => itens[i].valor,
            4: (i) => normalizar(itens[i].categoria),
            5: (i) => itens[i].exterior ? 1 : 0,
          },
          linha: (i) {
            final it = itens[i];
            return [
              celula(dataLonga(it.data)),
              celula(it.descricao),
              celula(it.parcela),
              celula(brl(it.valor)),
              celula('${iconeCategoria(it.categoria)} ${it.categoria}  ▾'),
              celula(it.exterior ? '☑' : '☐'),
            ];
          },
          aoTocar: (i) => trocarCategoriaDoItem(context, e, itens[i]),
        )),
        const SizedBox(height: 6),
        legendaPequena(context,
            'Clique numa compra para trocar a categoria. Valores negativos são estornos ou devoluções. A data é a da '
            'compra (nas parceladas, o dia da compra original).'),
      ],
    ]);
  }

  // ---------------------------------------------------------------- evolução
  Widget _evolucao(BuildContext context, Estado e, _Dados d) {
    final serie = d.h.serie(e.ano, e.mes);
    final x = [for (final m in serie) rotuloMes(m.$1, m.$2)];
    final tot = [for (final m in serie) d.h.total(m)];
    Widget comTabela(Widget grafico, Widget tabela, String nome) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
                onPressed: () => setState(() => _tabela = !_tabela),
                child: Text(_tabela ? 'Ver o gráfico' : 'Ver $nome')),
          ),
          const SizedBox(height: 6),
          Expanded(child: _tabela ? tabela : grafico),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Abas(const [
        'Gasto por categoria',
        'Entradas x saídas',
        'Sobrou ou faltou',
        'Fixas x dia a dia',
        'Saldo das contas',
        'Ano a ano'
      ], _evol, (i) => setState(() {
            _evol = i;
            _tabela = false;
          })),
      const SizedBox(height: 10),
      Expanded(
          child: switch (_evol) {
        0 => _mapa(context, d, serie),
        1 => comTabela(
            Barras(x, [
              Serie('Entradas', azul, [for (final t in tot) t.entradas]),
              Serie('Saídas', laranja, [for (final t in tot) t.saidas]),
            ]),
            TabelaEmPaginas(
              titulos: const ['Mês', 'Entradas', 'Saídas', 'Saldo', 'Saídas vs mês anterior'],
              larguras: const [-2, -2, -2, -2, -3],
              total: serie.length,
              chaves: {
                0: (i) => -i,
                1: (i) => tot[serie.length - 1 - i].entradas,
                2: (i) => tot[serie.length - 1 - i].saidas,
                3: (i) => tot[serie.length - 1 - i].saldo,
              },
              linha: (i) {
                final k = serie.length - 1 - i;
                return [
                  celula('${meses[serie[k].$2 - 1]} ${serie[k].$1}'),
                  celula(brl(tot[k].entradas)),
                  celula(brl(tot[k].saidas)),
                  celula(brl(tot[k].saldo)),
                  celula(k == 0 ? '–' : variacaoTexto(tot[k].saidas, tot[k - 1].saidas)),
                ];
              },
            ),
            'tabela mês a mês'),
        2 => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
                child: Barras(x, [Serie('Sobrou ou faltou', verde, [for (final t in tot) t.saldo])],
                    legenda: false,
                    valoresEmCima: true,
                    media: tot.fold(0.0, (a, t) => a + t.saldo) / tot.length,
                    coresPorBarra: [for (final t in tot) t.saldo >= 0 ? verde : vermelho])),
            const SizedBox(height: 6),
            const Legenda([(verde, 'Sobrou'), (vermelho, 'Faltou')]),
            legendaPequena(
                context,
                'Entradas menos saídas de cada mês. A linha tracejada é a média do período '
                '(${brl(tot.fold(0.0, (a, t) => a + t.saldo) / tot.length)} por mês).'),
          ]),
        3 => _fixas(context, d, serie, x),
        4 => _saldos(context, e, d),
        _ => _anoAAno(context, d, comTabela),
      }),
    ]);
  }

  Widget _mapa(BuildContext context, _Dados d, List<Mes> serie) {
    final total = <String, double>{};
    for (final m in serie) {
      (d.h.categorias[m] ?? const <String, double>{}).forEach((c, v) {
        if (v > 0) total.update(c, (a) => a + v, ifAbsent: () => v);
      });
    }
    if (total.isEmpty) return const Text('Sem despesas no período.');
    var cats = total.keys.toList()..sort((a, b) => total[b]!.compareTo(total[a]!));
    final demais = cats.length > 10 ? cats.sublist(9) : const <String>[];
    if (demais.isNotEmpty) cats = [...cats.take(9), 'Demais'];
    double valor(String c, Mes m) {
      final v = d.h.categorias[m] ?? const <String, double>{};
      return c == 'Demais' ? demais.fold(0.0, (a, x) => a + (v[x] ?? 0)) : v[c] ?? 0;
    }

    final escuro = Theme.of(context).brightness == Brightness.dark;
    final faixas = escuro
        ? const [Color(0xFF3B78C4), Color(0xFF2F4A6B), Color(0xFF2A3543), Color(0xFF7A4A2A), Color(0xFFD4591F)]
        : const [Color(0xFF3B78C4), Color(0xFFA9C8EC), Color(0xFFDFE5EE), Color(0xFFF7BE95), Color(0xFFE8682A)];
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const SizedBox(width: 180),
        for (final m in serie) Expanded(child: Center(child: Text(rotuloMes(m.$1, m.$2), style: t.labelMedium))),
      ]),
      const SizedBox(height: 4),
      for (final c in cats)
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 40),
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                  width: 180,
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('${iconeCategoria(c)} $c', maxLines: 1, overflow: TextOverflow.ellipsis))),
              for (final m in serie)
                Expanded(
                  child: () {
                    final v = valor(c, m);
                    final media = serie.fold(0.0, (a, x) => a + valor(c, x)) / serie.length;
                    final dif = media <= 0 ? 0.0 : (v / media - 1).clamp(-1.0, 1.0);
                    final f = dif < -.3 ? 0 : (dif < -.1 ? 1 : (dif < .1 ? 2 : (dif < .3 ? 3 : 4)));
                    if (v <= 0) return const SizedBox();
                    return Tooltip(
                      message: '$c · ${rotuloMes(m.$1, m.$2)}: ${brl(v)} (média ${brl(media)}, '
                          '${dif >= 0 ? '+' : ''}${(dif * 100).round()}%)',
                      child: Container(
                        margin: const EdgeInsets.all(1),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: faixas[f], borderRadius: BorderRadius.circular(4)),
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(valorCurto(v),
                                style: TextStyle(fontSize: 12, color: f == 0 || f == 4 ? Colors.white : null))),
                      ),
                    );
                  }(),
                ),
            ]),
          ),
        ),
      const SizedBox(height: 6),
      legendaPequena(
          context,
          'Cada linha é comparada com a média da própria categoria no período: laranja = gastou mais que o normal '
          '(forte = 30% ou mais), azul = menos, cinza = perto da média (±10%). Passe o mouse para ver os valores.'),
    ]);
  }

  Widget _fixas(BuildContext context, _Dados d, List<Mes> serie, List<String> x) {
    final todos = todosOsGastos(d.h);
    final fixas = <double>[], resto = <double>[], guardado = <double>[];
    for (final m in serie) {
      var f = 0.0, r = 0.0, p = 0.0;
      final grupos = marcarFixas(d.h, todos, m.$1, m.$2);
      for (var k = 0; k < todos.length; k++) {
        final g = todos[k];
        if (g.data.year != m.$1 || g.data.month != m.$2) continue;
        if (grupos[k] == 'poupanca') {
          p += g.valor;
        } else if (grupos[k] == 'fixa') {
          f += g.valor;
        } else {
          r += g.valor;
        }
      }
      fixas.add(f);
      resto.add(r);
      guardado.add(p);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
          child: Barras(x, [
        Serie('Contas fixas', azul, fixas),
        Serie('Dia a dia', laranja, resto),
        Serie('Guardado', verde, guardado),
      ], empilhado: true, marcas: [for (final m in serie) d.h.total(m).entradas])),
      const SizedBox(height: 6),
      legendaPequena(context,
          'O traço em cada mês marca as entradas: o que fica entre o topo da barra e o traço é o que sobrou.'),
    ]);
  }

  Widget _saldos(BuildContext context, Estado e, _Dados d) {
    if (d.saldos.isEmpty) {
      return const Text('O saldo aparece quando algum extrato importado traz o saldo (OFX ou PDF do BB).');
    }
    final m12 = [for (var i = 11; i >= 0; i--) mesesAtras(e.ano, e.mes, i)];
    final primeiro = d.saldos.fold(11, (a, s) => s.$2.first.$1 < a ? s.$2.first.$1 : a);
    final x = [for (final m in m12.sublist(primeiro)) rotuloMes(m.$1, m.$2)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
          child: Linhas(x, [
        for (final (i, (nome, pontos)) in d.saldos.indexed)
          Serie(nome, paleta[i % paleta.length], [
            for (var k = primeiro; k < 12; k++)
              pontos.where((p) => p.$1 == k).map((p) => p.$2).firstOrNull ?? double.nan
          ])
      ], pontos: true)),
      const SizedBox(height: 6),
      legendaPequena(
          context,
          'Saldo no fim de cada mês, calculado para trás a partir do saldo do último extrato importado (OFX). '
          'Lançamentos que faltam no app deixam a conta aproximada.'),
    ]);
  }

  Widget _anoAAno(BuildContext context, _Dados d, Widget Function(Widget, Widget, String) comTabela) {
    final comDados = d.h.totais.entries.where((m) => m.value.temDados).toList();
    final anos = {for (final m in comDados) m.key.$1}.toList()..sort();
    final n = {for (final a in anos) a: comDados.where((m) => m.key.$1 == a).length};
    double soma(int a, double Function(TotalMes) f) =>
        comDados.where((m) => m.key.$1 == a).fold(0.0, (s, m) => s + f(m.value));
    final ent = [for (final a in anos) soma(a, (t) => t.entradas)];
    final sai = [for (final a in anos) soma(a, (t) => t.saidas)];
    final media = [for (final (i, a) in anos.indexed) sai[i] / n[a]!];
    return comTabela(
        anos.length < 2
            ? legendaPequena(context, 'A comparação entre anos aparece quando houver lançamentos de pelo menos dois anos.')
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                    child: Barras([for (final a in anos) '$a'], [Serie('Média de saídas por mês', laranja, media)],
                        valoresEmCima: true)),
                legendaPequena(context, 'Média mensal, para comparar anos de forma justa mesmo com um ano incompleto.'),
              ]),
        TabelaEmPaginas(
          titulos: const [
            'Ano',
            'Meses com dados',
            'Entradas',
            'Saídas',
            'Saldo',
            'Média de saídas/mês',
            'Média vs ano anterior'
          ],
          larguras: const [-2, -3, -3, -3, -3, -4, -4],
          total: anos.length,
          linha: (i) {
            final k = anos.length - 1 - i;
            return [
              celula('${anos[k]}'),
              celula('${n[anos[k]]}'),
              celula(brl(ent[k])),
              celula(brl(sai[k])),
              celula(brl(ent[k] - sai[k])),
              celula(brl(media[k])),
              celula(k == 0 ? '–' : variacaoTexto(media[k], media[k - 1])),
            ];
          },
        ),
        'tabela ano a ano');
  }

  // ---------------------------------------------------------------- PIX e pessoas
  Widget _pessoas(BuildContext context, Estado e, _Dados d) {
    final ano = _pix == 1;
    final soma = <String, (double, double, int)>{};
    for (final l in d.lancs) {
      final p = l.pessoa;
      if (p == null || p.isEmpty || l.interna || l.data.year != e.ano || (!ano && l.data.month != e.mes)) continue;
      final (r, env, q) = soma[p] ?? (0.0, 0.0, 0);
      soma[p] = l.tipo == 'entrada' ? (r + l.valor, env, q + 1) : (r, env + l.valor, q + 1);
    }
    final lista = soma.entries.toList()
      ..sort((a, b) => (b.value.$1 + b.value.$2).compareTo(a.value.$1 + a.value.$2));
    final titulo = ano ? '${e.ano} inteiro' : '${meses[e.mes - 1]}/${e.ano}';
    final maior = lista.fold(0.0, (m, p) => [m, p.value.$1, p.value.$2].reduce((a, b) => a > b ? a : b));
    final t = Theme.of(context).textTheme;

    Widget barra(String nome, double rec, double env) => Row(children: [
          SizedBox(width: 220, child: Text(nome, maxLines: 1, overflow: TextOverflow.ellipsis)),
          Expanded(
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (env > 0) Text('${brl(env)} ', style: t.bodySmall),
            Flexible(
                child: FractionallySizedBox(
                    widthFactor: maior == 0 ? 0 : env / maior,
                    alignment: Alignment.centerRight,
                    child: Container(height: 16, color: laranja))),
          ])),
          Container(width: 1, height: 22, color: cinza),
          Expanded(
              child: Row(children: [
            Flexible(
                child: FractionallySizedBox(
                    widthFactor: maior == 0 ? 0 : rec / maior,
                    alignment: Alignment.centerLeft,
                    child: Container(height: 16, color: azul))),
            if (rec > 0) Text(' ${brl(rec)}', style: t.bodySmall),
          ])),
        ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Abas(['Este mês', 'Ano de ${e.ano}'], _pix, (i) => setState(() => _pix = i)),
      const SizedBox(height: 10),
      if (lista.isEmpty)
        legendaPequena(context, 'Nenhum PIX ou transferência no período.')
      else ...[
        Subtitulo('PIX e transferências · $titulo'),
        Numeros([
          Numero('Recebido', brl(lista.fold(0.0, (a, p) => a + p.value.$1))),
          Numero('Enviado', brl(lista.fold(0.0, (a, p) => a + p.value.$2))),
        ]),
        const SizedBox(height: 8),
        const Legenda([(azul, 'Recebido'), (laranja, 'Enviado')]),
        const SizedBox(height: 4),
        Expanded(
          child: _tabela
              ? TabelaEmPaginas(
                  titulos: const ['Pessoa / empresa', 'Recebido', 'Enviado', 'Qtd.'],
                  larguras: const [-5, -2, -2, -1],
                  total: lista.length,
                  chaves: {
                    0: (i) => normalizar(lista[i].key),
                    1: (i) => lista[i].value.$1,
                    2: (i) => lista[i].value.$2,
                    3: (i) => lista[i].value.$3,
                  },
                  linha: (i) => [
                    celula(lista[i].key),
                    celula(lista[i].value.$1 == 0 ? '' : brl(lista[i].value.$1)),
                    celula(lista[i].value.$2 == 0 ? '' : brl(lista[i].value.$2)),
                    celula('${lista[i].value.$3}'),
                  ],
                )
              : Column(children: [
                  for (final p in lista.take(8))
                    Expanded(
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 36),
                            child: barra(p.key, p.value.$1, p.value.$2))),
                ]),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
              child: legendaPequena(context,
                  'As 8 pessoas com mais movimento. Recebido para a direita, enviado para a esquerda.')),
          OutlinedButton(
              onPressed: () => setState(() => _tabela = !_tabela),
              child: Text(_tabela ? 'Ver o gráfico' : 'Ver todas as ${lista.length} pessoas')),
        ]),
      ],
    ]);
  }
}
