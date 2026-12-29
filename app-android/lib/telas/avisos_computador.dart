// A página Avisos do computador, como a pagina_insights do app.py.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../contas_pagar.dart' as cp;
import '../estado.dart';
import '../formato.dart';
import '../insights.dart';
import '../painel_dados.dart';
import '../regras.dart';
import 'analises.dart' show salvarRelatorio;
import 'contas_pagar_computador.dart';
import 'graficos_base.dart';
import 'quadros.dart';
import 'tabela.dart';

class _Dados {
  final Historico h;
  final List<Lancamento> lancs;
  final List<Cobranca> estranhas;
  final bool temFaturas;
  final List<Compra> compras;
  final List<(Mes, double)> porMes;
  final List<cp.Ocorrencia> aPagar;
  const _Dados(this.h, this.lancs, this.estranhas, this.temFaturas, this.compras, this.porMes, this.aPagar);
}

class AvisosComputador extends StatefulWidget {
  const AvisosComputador({super.key, required this.irPara});
  final void Function(String) irPara;
  @override
  State<AvisosComputador> createState() => _AvisosComputadorState();
}

class _AvisosComputadorState extends State<AvisosComputador> {
  int _aba = 0;
  Future<_Dados>? _dados;

  Future<_Dados> _carregar(Estado e) async {
    final b = e.banco;
    final (compras, porMes) = await parcelasQueVem(b);
    return _Dados(
      await lerHistorico(b),
      await b.lancamentosEntre(DateTime(1900), DateTime(2200)),
      await cobrancasParaConferir(b, e.ano, e.mes),
      (await b.faturas()).isNotEmpty,
      compras,
      porMes,
      await cp.avisos(b, DateTime.now()),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dados = _carregar(EstadoScope.of(context));
  }

  /// A aba escolhida no número de sempre: -1 = contas a pagar, que só aparece quando há aviso.
  int _qual(_Dados d) {
    var i = _aba - (d.aPagar.isEmpty ? 0 : 1);
    if (i < 0) return -1;
    if (!d.temFaturas && i >= 3) i++;
    return i;
  }

  Widget _aPagar(BuildContext context, Estado e, _Dados d) => Quadro('🧾 Contas a pagar',
      ajuda: 'Contas vencidas e sem marcar, e as que vencem nos próximos 7 dias.',
      child: ListaEmPaginas(altura: 56, itens: [
        for (final o in d.aPagar)
          Row(children: [
            Expanded(
                child: Text.rich(TextSpan(children: [
              TextSpan(text: situacaoDaConta(o).$1, style: TextStyle(color: situacaoDaConta(o).$2)),
              TextSpan(text: ' · ${o.conta.nome}', style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: ' · ${o.vencimento.day}/${o.vencimento.month} · ${brl(o.conta.valor)}'),
            ]), maxLines: 2, overflow: TextOverflow.ellipsis)),
            FilledButton(onPressed: () => janelaPaguei(context, e, o), child: const Text('Paguei')),
          ]),
      ]));

  void _ver(Estado e, String categoria) {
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
          if (d.lancs.isEmpty && !d.temFaturas && d.aPagar.isEmpty) {
            return const Center(
                child: Text('💡 Os avisos aparecem aqui\n\nDepois de importar alguns meses de extrato, o app mostra '
                    'gastos acima do normal, contas que se repetem e onde dá para economizar.',
                    textAlign: TextAlign.center));
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const TituloPagina('Avisos'),
                const SizedBox(width: 16),
                Expanded(
                    child: legendaPequena(
                        context,
                        '${meses[e.mes - 1]} de ${e.ano} · troque o mês na barra lateral'
                        '${d.temFaturas ? '. Nos meses com fatura importada, o pagamento do cartão é trocado pelas compras de dentro da fatura.' : ''}')),
                OutlinedButton(onPressed: () => salvarRelatorio(context, e), child: const Text('📄 Relatório PDF')),
              ]),
              const SizedBox(height: 10),
              Abas([
                if (d.aPagar.isNotEmpty) '🧾 Contas a pagar (${d.aPagar.length})',
                '🕵️ Para conferir',
                '🔁 Gastos que se repetem',
                '🐷 Poupança em ${e.ano}',
                if (d.temFaturas) '💳 Parcelas que ainda vêm',
                '💰 Onde dá para economizar',
              ], _aba, (i) => setState(() => _aba = i)),
              const SizedBox(height: 10),
              Expanded(
                  child: switch (_qual(d)) {
                -1 => _aPagar(context, e, d),
                0 => _conferir(context, e, d),
                1 => _repetidos(context, e, d),
                2 => _poupanca(context, e, d),
                3 => _parcelas(context, d),
                _ => _economia(context, e, d),
              }),
            ]),
          );
        },
      ),
    );
  }

  Widget _conferir(BuildContext context, Estado e, _Dados d) {
    final hoje = DateTime.now();
    final jaDitas = {for (final a in d.estranhas) a.categoria};
    final alertas = foraDoNormal(d.h, e.ano, e.mes).where((a) => !jaDitas.contains(a.categoria)).toList();
    final apagado = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    const forte = TextStyle(fontWeight: FontWeight.w700);
    Widget linha(List<InlineSpan> texto, String categoria) => Row(children: [
          Expanded(child: Text.rich(TextSpan(children: texto), maxLines: 2, overflow: TextOverflow.ellipsis)),
          TextButton(onPressed: () => _ver(e, categoria), child: const Text('Ver')),
        ]);
    const tipos = {'dobro': '👯 Em dobro', 'acima': '⚡ Acima do normal', 'nova': '🆕 Assinatura nova'};
    return Quadro('🕵️ Para conferir',
        ajuda: 'Cobrança repetida em poucos dias, conta bem acima do normal, assinatura nova e categoria que passou a '
            'média dos 3 meses anteriores em pelo menos 30% e R\$ 50.',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (e.ano == hoje.year && e.mes == hoje.month)
            legendaPequena(context, 'O mês ainda não acabou: os valores podem subir.'),
          Expanded(
              child: ListaEmPaginas(
                  altura: 48,
                  vazio: '✅ Nada fora do normal em ${meses[e.mes - 1].toLowerCase()}/${e.ano}.',
                  itens: [
                for (final a in d.estranhas)
                  linha([
                    TextSpan(text: '${tipos[a.tipo]} · '),
                    TextSpan(text: nomeCurto(a.nome), style: forte),
                    TextSpan(text: ' · ${brl(a.valor)} · '),
                    TextSpan(text: a.texto, style: apagado),
                  ], a.categoria),
                for (final a in alertas)
                  linha([
                    const TextSpan(text: '🚨 Categoria acima do normal · '),
                    TextSpan(text: '${iconeCategoria(a.categoria)} ${a.categoria}', style: forte),
                    TextSpan(text: ' · ${brl(a.atual)} · '),
                    TextSpan(text: 'média de ${brl(a.media)} nos ${a.mesesBase} meses anteriores', style: apagado),
                    TextSpan(
                        text: ' · ${a.pct == null ? 'categoria nova' : '+${a.pct!.round()}%'}',
                        style: const TextStyle(color: vermelho)),
                  ], a.categoria),
              ])),
        ]));
  }

  Widget _repetidos(BuildContext context, Estado e, _Dados d) {
    final juntos = <String, Fixo>{}; // mesmo nome (dois pedidos fixos da mesma loja) vira uma linha só
    for (final f in gastosFixos(d.h, e.ano, e.mes)) {
      final j = juntos[f.nome];
      juntos[f.nome] = j == null ? f : Fixo(f.nome, j.categoria, j.valorMes + f.valorMes, j.meses, j.chave);
    }
    final fixos = juntos.values.toList()..sort((a, b) => b.valorMes.compareTo(a.valorMes));
    final total = fixos.fold(0.0, (a, f) => a + f.valorMes);
    return Quadro('🔁 Gastos que se repetem',
        ajuda: 'Mesmo nome e valor parecido em pelo menos 3 dos últimos 6 meses. Parcelas ficam de fora.',
        child: fixos.isEmpty
            ? const Text('Ainda não encontrei cobranças que se repetem todo mês.')
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Numeros([Numero('Por mês', brl(total), sub: '${brl(total * 12)} em um ano')]),
                const SizedBox(height: 8),
                Expanded(
                    child: TabelaEmPaginas(
                  key: ValueKey('fixos ${e.ano} ${e.mes}'),
                  titulos: const ['Gasto', 'Por mês', 'Categoria'],
                  larguras: const [-4, -2, -3],
                  total: fixos.length,
                  chaves: {
                    0: (i) => normalizar(fixos[i].nome),
                    1: (i) => fixos[i].valorMes,
                    2: (i) => normalizar(fixos[i].categoria),
                  },
                  linha: (i) => [
                    celula(fixos[i].nome),
                    celula(brl(fixos[i].valorMes)),
                    celula('${iconeCategoria(fixos[i].categoria)} ${fixos[i].categoria}'),
                  ],
                )),
              ]));
  }

  Widget _poupanca(BuildContext context, Estado e, _Dados d) {
    var guardado = 0.0, entradas = 0.0;
    final porMes = List<double>.filled(12, 0);
    for (final l in d.lancs) {
      if (l.data.year != e.ano || l.interna) continue;
      if (l.tipo == 'entrada') {
        entradas += l.valor;
      } else if (categoriasPoupanca.contains(l.categoria)) {
        guardado += l.valor;
        porMes[l.data.month - 1] += l.valor;
      }
    }
    final n = porMes.where((v) => v > 0).length;
    return Quadro('🐷 Poupança em ${e.ano}',
        ajuda: 'Inclui "Poupança" e "Provável poupança".',
        child: guardado == 0
            ? Text('Nenhuma transferência para a poupança encontrada em ${e.ano}.')
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Numeros([
                  Numero('Guardado no ano', brl(guardado),
                      sub: entradas > 0
                          ? '${(guardado / entradas * 100).toStringAsFixed(1).replaceAll('.', ',')}% das entradas'
                          : null)
                ]),
                const SizedBox(height: 10),
                Expanded(child: Barras(mesesCurtos, [Serie('Guardado', azul, porMes)], legenda: false)),
                legendaPequena(context, n == 1 ? 'Guardou em 1 mês.' : 'Média de ${brl(guardado / n)} nos $n meses em que guardou.'),
              ]));
  }

  Widget _parcelas(BuildContext context, _Dados d) => Quadro('💳 Parcelas que ainda vêm',
      ajuda: 'Calculado a partir da fatura mais recente de cada cartão.',
      child: d.compras.isEmpty
          ? const Text('Nenhuma parcela pendente nas faturas importadas.')
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Numeros(
                  [Numero('Já comprometido no cartão', brl(d.compras.fold(0.0, (a, c) => a + c.restante)))]),
              const SizedBox(height: 10),
              Expanded(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                    flex: 2,
                    child: Barras([for (final (m, _) in d.porMes.take(12)) rotuloMes(m.$1, m.$2)],
                        [Serie('Parcelas', laranja, [for (final (_, v) in d.porMes.take(12)) v])],
                        legenda: false, valoresEmCima: d.porMes.length <= 7)),
                const SizedBox(width: 16),
                Expanded(
                    flex: 3,
                    child: TabelaEmPaginas(
                      titulos: const ['Compra', 'Parcela', 'Faltam', 'Última', 'Restante'],
                      larguras: const [-4, -2, -1, -2, -2],
                      total: d.compras.length,
                      chaves: {
                        0: (i) => normalizar(d.compras[i].descricao),
                        1: (i) => d.compras[i].valor,
                        2: (i) => d.compras[i].faltam,
                        3: (i) => d.compras[i].ultima.$1 * 12 + d.compras[i].ultima.$2,
                        4: (i) => d.compras[i].restante,
                      },
                      linha: (i) {
                        final c = d.compras[i];
                        return [
                          celula(nomeCurto(c.descricao)),
                          celula(brl(c.valor)),
                          celula('${c.faltam}'),
                          celula(rotuloMes(c.ultima.$1, c.ultima.$2)),
                          celula(brl(c.restante)),
                        ];
                      },
                    )),
              ])),
            ]));

  Widget _economia(BuildContext context, Estado e, _Dados d) {
    final (sugestoes, variaveis) = sugestoesEconomia(d.h, e.ano, e.mes);
    final t = Theme.of(context).textTheme;
    return Quadro('💰 Onde dá para economizar',
        child: sugestoes.isEmpty && variaveis == null
            ? const Text('Ainda não há dados suficientes para sugerir economias.')
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (variaveis != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: verde.withValues(alpha: .15), borderRadius: BorderRadius.circular(8)),
                    child: Text(
                        'Meta simples: seus gastos do dia a dia (fora contas fixas e parcelas) ficam em torno de '
                        '${brl(variaveis)} por mês. Cortando 10% deles, você guarda ${brl(variaveis * .1)} por mês, ou '
                        '${brl(variaveis * 1.2)} em um ano.'),
                  ),
                const SizedBox(height: 8),
                Expanded(
                    child: ListaEmPaginas(altura: 66, itens: [
                  for (final s in sugestoes)
                    Row(children: [
                      Expanded(
                          child: Tooltip(
                        message: s.texto,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(s.titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(s.texto, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                        ]),
                      )),
                      const SizedBox(width: 16),
                      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(brl(s.porAno), style: const TextStyle(color: verde, fontWeight: FontWeight.w700)),
                        Text('por ano', style: t.bodySmall),
                      ]),
                    ])
                ])),
                legendaPequena(
                    context,
                    'Calculado com os últimos 3 meses, comparados aos meses anteriores. Algumas sugestões se sobrepõem '
                    '(estacionamento também está em Transporte), então não some todas.'),
              ]));
  }
}
