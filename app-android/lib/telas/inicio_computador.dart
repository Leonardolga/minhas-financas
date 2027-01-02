// Início na tela de computador: os mesmos quadros, na mesma ordem, da página Início do programa do PC.
import 'package:material_ui/material_ui.dart';

import '../painel_dados.dart';
import '../banco.dart';
import '../calendario.dart';
import '../contas_pagar.dart' as cp;
import 'contas_pagar_computador.dart' show janelaJaPagou, janelaPagamentos, situacaoDaConta, textoPagamentos;
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../repetidos.dart' as rp;
import 'repetidos_computador.dart';
import '../insights.dart';
import '../regras.dart';
import 'analises.dart';
import 'como_usar.dart';
import 'graficos_base.dart' show azul;
import 'futuro_computador.dart';
import 'comum.dart';
import 'quadros.dart';
import 'tabela.dart';
import 'dobro.dart';

class DadosInicio {
  late int repetidos;
  String? vaiFaltar;
  int jaPagou = 0; // pagamentos do extrato que combinam com contas a pagar
  int marcadas = 0, semExtrato = 0; // o que o extrato marcou e o que foi marcado e não aparece nele
  late SaldoDoMes saldo;
  late ({double investido, double poupanca, double total}) guardado;
  List<cp.Ocorrencia> contas = const [];
  late ResumoMes mes, anterior;
  late Insights ins;
  late ({double fixas, double diaADia, double poupanca, List<(String, String, double)> itens}) destino;
  late List<LinhaOrcamento> orcamento;
  late List<Cobranca> cobrancas;
  late List<FaturaSalva> faturas;
  List<(FaturaSalva, double, String, bool)> quadroFatura = [];
  late List<Meta> metas;
  late Map<String, (double, double)> porConta;
  (double, double, double)? investimentos;
  late bool investimentosContam;
  late int semCategoria, transferencias;
  late List<ResumoMes> serie; // os últimos 6 meses, para as linhas dos cartões
  late List<double> acumulado; // gasto do mês somado dia a dia
}

Future<DadosInicio> carregarInicio(Estado e) async {
  final b = e.banco;
  await cp.marcarPeloExtrato(b, DateTime.now()); // antes de somar: o que o extrato deixa claro fica pago
  final d = DadosInicio();
  d.mes = await b.resumo(e.ano, e.mes, contaId: e.contaId);
  final ant = DateTime(e.ano, e.mes - 1, 1);
  d.anterior = await b.resumo(ant.year, ant.month, contaId: e.contaId);
  d.ins = await calcularInsights(b, e.ano, e.mes);
  d.destino = await fixasDoMes(b, e.ano, e.mes);
  d.orcamento = await b.orcamento(e.ano, e.mes);
  d.cobrancas = await cobrancasParaConferir(b, e.ano, e.mes);
  d.contas = await cp.avisos(b, DateTime.now());
  if (e.contaId == null && (e.ano, e.mes) == (DateTime.now().year, DateTime.now().month)) {
    d.vaiFaltar = await avisoVaiFaltar(b);
  }
  final tudo = await b.lancamentosEntre(DateTime(1900), DateTime(2200), contaId: e.contaId);
  var contasBanco = await b.contas();
  if (e.contaId != null) contasBanco = contasBanco.where((c) => c.id == e.contaId).toList();
  d.repetidos = (await rp.repetidos(b)).fold(0, (a, g) => a + g.length - 1);
  d.saldo = saldoDoMes(tudo, e.ano, e.mes, contasBanco);
  d.guardado = guardado(tudo, e.ano, e.mes);
  d.faturas = await b.faturas(ano: e.ano, mes: e.mes);
  d.quadroFatura = await b.quadroDaFatura(e.ano, e.mes);
  d.metas = await b.metas();
  d.porConta = await b.porConta(e.ano, e.mes);
  d.investimentos = await b.resumoInvestimentos(e.ano, e.mes);
  d.investimentosContam = await b.investimentosNosTotais();
  // como no programa do PC: conta o que ficou sem categoria em qualquer mês, inclusive nas faturas
  final soltos = await b.db.rawQuery(
      "SELECT (SELECT COUNT(*) FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id WHERE c.nome IN (?, ?)) "
      "+ (SELECT COUNT(*) FROM fatura_itens i JOIN categorias c ON c.id = i.categoria_id WHERE c.nome IN (?, ?)) AS n",
      ['Outras despesas', 'Outras receitas', 'Outras despesas', 'Outras receitas']);
  d.semCategoria = soltos.first['n'] as int;
  d.serie = [
    for (var i = 5; i >= 0; i--)
      await b.resumo(DateTime(e.ano, e.mes - i, 1).year, DateTime(e.ano, e.mes - i, 1).month, contaId: e.contaId)
  ];
  // mês ainda vazio fica fora da linha, senão ela despenca para zero
  if (d.mes.quantidade == 0) d.serie.removeLast();
  final porDia = <int, double>{};
  for (final g in await gastosDoMes(b, e.ano, e.mes)) {
    if (!categoriasPoupanca.contains(g.categoria)) porDia[g.data.day] = (porDia[g.data.day] ?? 0) + g.valor;
  }
  var soma = 0.0;
  final ultimo = porDia.keys.fold(1, (a, x) => x > a ? x : a);
  d.acumulado = [for (var dia = 1; dia <= ultimo; dia++) soma += porDia[dia] ?? 0];
  d.transferencias = (await b.transferenciasEntreContas()).length;
  d.jaPagou = (await cp.sugestoes(b, DateTime.now())).length;
  d.marcadas = (await cp.novidades(b)).length;
  d.semExtrato = (await cp.semExtrato(b, DateTime.now())).length;
  return d;
}

class InicioComputador extends StatelessWidget {
  const InicioComputador({super.key, required this.irPara});

  /// Abre outra página do menu (pela chave usada em computador.dart).
  final void Function(String) irPara;

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final agora = DateTime.now();
    if (DateTime(e.ano, e.mes, 1).isAfter(DateTime(agora.year, agora.month, 1))) return const InicioFuturo();
    return FutureBuilder<DadosInicio>(
      future: carregarInicio(e),
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return _pagina(context, e, s.data!);
      },
    );
  }

  Widget _pagina(BuildContext context, Estado e, DadosInicio d) {
    final t = Theme.of(context).textTheme;
    final cores = Theme.of(context).colorScheme;
    final r = d.mes;

    // cada quadro preenche o seu lugar na grade; se o conteúdo não couber, encolhe um pouco em vez de rolar
    _Quadro quadro(String titulo, List<Widget> filhos,
            {String? botao, String? destino, String? ajuda, String? rodape}) =>
        _Quadro(
        titulo,
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(titulo, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
                if (ajuda != null) ...[const SizedBox(width: 6), Interrogacao(ajuda)],
              ]),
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
              if (botao != null && rodape == null)
                TextButton(onPressed: () => irPara(destino!), child: Text(botao)),
              if (botao != null && rodape != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 6),
                  child: Row(children: [
                    Expanded(child: Text(rodape, style: t.bodySmall)),
                    FilledButton(onPressed: () => irPara(destino!), child: Text('$botao ›')),
                  ]),
                ),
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

    // diferença para o mês anterior: verde quando melhorou, vermelho quando piorou
    (String, Color)? delta(double atual, double antes, {bool menorMelhor = false, bool saldo = false}) {
      if (antes == 0 || r.quantidade == 0) return null; // mês ainda vazio não "caiu 100%"
      if (saldo) {
        return (deltaSaldoTexto(atual, antes)!, atual >= antes ? corEntrada(context) : corAlerta(context));
      }
      final v = (atual - antes) / antes.abs() * 100;
      final texto = v.abs() > 200
          ? '${atual > antes ? '+' : '−'}${brl((atual - antes).abs())}'
          : '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1).replaceAll('.', ',')}%';
      final melhorou = menorMelhor ? atual <= antes : atual >= antes;
      return ('${atual >= antes ? '↑' : '↓'} $texto', melhorou ? corEntrada(context) : corAlerta(context));
    }

    Widget numero(String titulo, double? valor, Color cor,
            {required String ajuda, (String, Color)? mudou, String? sub, List<double> linha = const []}) =>
        Expanded(
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  flex: 2,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Flexible(child: Text(titulo, style: t.labelLarge, maxLines: 1, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 6),
                      Interrogacao(ajuda),
                    ]),
                    FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(valor == null ? '—' : brl(valor),
                            style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: cor))),
                    Text(sub ?? mudou?.$1 ?? ' ',
                        style: t.bodySmall?.copyWith(color: sub == null ? mudou?.$2 : null),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ]),
                ),
                if (linha.length > 1) ...[
                  const SizedBox(width: 8),
                  Expanded(child: SizedBox(height: 46, child: CustomPaint(painter: _Linha(linha, cor)))),
                ],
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
    final curta = MediaQuery.sizeOf(context).height < 860;
    final destino = Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, curta ? 4 : 8, 14, curta ? 6 : 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('🧾 Do que entrou, para onde foi', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 6),
            const Interrogacao('Contas fixas: aluguel, contas, assinaturas, parcelas e o que se repete todo mês. '
                'Dia a dia: o que dá para controlar. Escolha quais categorias são fixas em Categorias.'),
            const Spacer(),
            if (falta != null)
              FilledButton.tonalIcon(
                  onPressed: () => abrirFalta(context, e),
                  icon: const Icon(Icons.receipt_long),
                  label: Text('Falta pagar neste mês: ${brl(falta.total)}')),
            if (f.itens.isNotEmpty) ...[
              const SizedBox(width: 10),
              OutlinedButton.icon(
                  onPressed: () => abrirLista(context, 'Contas fixas do mês', [
                        for (final (nome, cat, v) in f.itens)
                          linha('${iconeCategoria(cat)} ${nomeCurto(nome)}', brl(v)),
                      ]),
                  icon: const Icon(Icons.list),
                  label: Text('Ver as ${f.itens.length} contas fixas')),
            ],
          ]),
          SizedBox(height: curta ? 4 : 8),
      if (base > 0)
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: curta ? 14 : 22,
            child: Row(children: [
              for (final (i, (_, v, cor)) in partes.indexed)
                if (v > 0 && (i < 3 || sobra > 0))
                  Expanded(flex: (v / base * 1000).round().clamp(1, 1000), child: Container(
                      margin: const EdgeInsets.only(right: 2), color: cor)),
            ]),
          ),
        ),
      SizedBox(height: curta ? 4 : 8),
      Row(children: [
        for (final (nome, v, cor) in partes)
          Expanded(
            child: Builder(builder: (context) {
              final rotulo = Text.rich(TextSpan(children: [
                TextSpan(text: '● ', style: TextStyle(color: cor)),
                TextSpan(text: '$nome${r.entradas > 0 ? ' · ${(v / r.entradas * 100).round()}%' : ''}'),
              ]));
              final valor = Text(brl(v), style: const TextStyle(fontWeight: FontWeight.w700));
              // em janela baixa, nome e valor vão na mesma linha
              return curta
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(children: [rotulo, const SizedBox(width: 8), valor]))
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [rotulo, valor]);
            }),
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
        Row(children: [
          Expanded(
              child: linha('${iconeCategoria(c.key)} ${c.key}', '${brl(c.value)} · ${(c.value / r.saidas * 100).round()}%')),
          const SizedBox(width: 6),
          Tooltip(
            message: 'Ver os lançamentos de ${c.key} neste mês',
            child: InkWell(
                onTap: () {
                  e.categoriaPedida = c.key;
                  irPara('lancamentos');
                },
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text('Ver', style: TextStyle(color: cores.primary, fontWeight: FontWeight.w600)))),
          ),
        ]),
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
    // (ícone, o que vai em negrito, o resto)
    final avisos = <(String, String, String)>[
      for (final o in d.contas.take(3))
        (o.situacao == 'atrasada' ? '❗' : '⏳', o.conta.nome,
            ': ${situacaoDaConta(o).$1.substring(2).toLowerCase()} (${brl(o.conta.valor)})'),
      for (final c in d.cobrancas.take(2))
        (c.tipo == 'dobro' ? '👯' : c.tipo == 'acima' ? '⚡' : '🆕', nomeCurto(c.nome), ' (${brl(c.valor)}): ${c.texto}'),
      for (final x in d.ins.foraDoNormal.take(2))
        ('🚨', x.categoria, ' acima do normal: ${brl(x.gasto)} (+${(x.pct * 100).round()}%)'),
    ];
    for (final x in d.ins.dicas.take(avisos.length < 3 ? 3 - avisos.length : 0)) {
      avisos.add(('💰', x.titulo, ': até ${brl(x.economia * 12)} por ano'));
    }
    final cartoes = {for (final (x, _, _, _) in d.quadroFatura) x.nome};
    final umCartao = cartoes.length == 1 ? cartoes.first : null; // o nome vai no rodapé, não em cada bloco
    final quadros = <_Quadro>[
      quadro('💡 Avisos', [
        if (avisos.isEmpty) const Text('✅ Nada fora do normal neste mês.'),
        for (final (icone, forte, resto) in avisos)
          Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '$icone '),
                TextSpan(text: forte, style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: resto),
              ]))),
      ], botao: 'Ver todos os avisos', destino: 'avisos'),
      if (d.faturas.isNotEmpty || d.quadroFatura.isNotEmpty || r.cartao != 0)
        quadro('💳 Fatura do cartão', [
          for (final (x, gasto, situacao, aqui) in d.quadroFatura)
            BlocoFatura(x, gasto, situacao, aqui, comNome: umCartao == null, compacto: curta),
          if (d.quadroFatura.isEmpty) linha('Já somada nas categorias', brl(r.cartao)),
        ], botao: 'Ver a fatura', destino: 'cartao', rodape: umCartao),
      if (d.investimentos case (final aplicado, final resgatado, final liquido))
        quadro('📈 Investimentos',
            ajuda: 'Aplicações e resgates de CDB reconhecidos nos extratos. O rendimento (juros) continua como entrada.',
            [
          linha('Aplicado no mês', brl(aplicado)),
          linha('Resgatado no mês', brl(resgatado)),
          linha(liquido >= 0 ? 'Continua aplicado' : 'Resgatou a mais', brl(liquido.abs())),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Contar aplicação como gasto e resgate como renda'),
              value: d.investimentosContam,
              onChanged: (v) async {
                await e.banco.definirInvestimentosNosTotais(v);
                e.mudou();
              }),
        ]),
      quadro(
          '🏁 Metas',
          [
            if (d.metas.isEmpty)
              const Text('Junte dinheiro para uma viagem, uma reserva ou uma compra grande.'),
            for (final m in d.metas.take(3)) ...[
              linha(m.nome, '${brl(m.juntado)} de ${brl(m.alvo)}'),
              LinearProgressIndicator(value: m.progresso.clamp(0, 1), minHeight: 6),
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(_textoMeta(m), style: t.bodySmall)),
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

    Widget aviso(String texto, String botao, String para) => AvisoTopo(texto, botao, () => irPara(para), baixo: curta);
    final combinam = '🧾 ${qtd(d.jaPagou, 'pagamento')} no extrato '
        '${d.jaPagou == 1 ? 'combina' : 'combinam'} com contas a pagar.';
    final avisosDoTopo = <Widget>[
      if (d.marcadas + d.semExtrato > 0)
        AvisoTopo(textoPagamentos(d.marcadas, d.semExtrato), 'Ver', () => janelaPagamentos(context, e), baixo: curta),
      if (d.vaiFaltar != null) aviso('⚠️ ${d.vaiFaltar}', 'Ver no calendário', 'calendario'),
      if (d.jaPagou > 0) AvisoTopo(combinam, 'Conferir', () => janelaJaPagou(context, e), baixo: curta),
      if (d.repetidos > 0)
        AvisoTopo('🧹 ${qtd(d.repetidos, 'lançamento')} ${d.repetidos == 1 ? 'parece repetido' : 'parecem repetidos'}.',
            'Conferir', () => janelaRepetidos(context, e), baixo: curta),
      if (d.semCategoria > 0)
        aviso('🏷️ ${qtd(d.semCategoria, 'lançamento')} sem categoria.', 'Categorizar agora', 'categorizar'),
      if (d.transferencias > 0)
        aviso('🔁 ${qtd(d.transferencias, 'transferência')} entre as suas contas para confirmar.', 'Conferir', 'contas'),
    ];

    // com dois ou mais recados, uma barra só, que abre a lista
    final barraDoTopo = avisosDoTopo.length < 2
        ? avisosDoTopo
        : <Widget>[
            AvisoTopo(
                '⚠️ ${avisosDoTopo.length} coisas para conferir: ${[
                  if (d.marcadas + d.semExtrato > 0) 'pagamentos',
                  if (d.vaiFaltar != null) 'saldo previsto negativo',
                  if (d.jaPagou > 0) 'contas a pagar',
                  if (d.repetidos > 0) 'repetidos',
                  if (d.semCategoria > 0) 'sem categoria',
                  if (d.transferencias > 0) 'transferências',
                ].join(', ')}.',
                'Ver',
                () => showDialog<void>(
                      context: context,
                      builder: (c) => AlertDialog(
                        scrollable: true,
                        title: const Text('Para conferir'),
                        content: SizedBox(
                          width: 640,
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            if (d.marcadas + d.semExtrato > 0)
                              _recado(textoPagamentos(d.marcadas, d.semExtrato), 'Ver', () {
                                Navigator.pop(c);
                                janelaPagamentos(context, e);
                              }),
                            if (d.jaPagou > 0)
                              _recado(combinam, 'Conferir', () {
                                Navigator.pop(c);
                                janelaJaPagou(context, e);
                              }),
                            if (d.repetidos > 0)
                              _recado('🧹 ${qtd(d.repetidos, 'lançamento')} ${d.repetidos == 1 ? 'parece repetido' : 'parecem repetidos'}.',
                                  'Conferir', () {
                                Navigator.pop(c);
                                janelaRepetidos(context, e);
                              }),
                            if (d.semCategoria > 0)
                              _recado('🏷️ ${qtd(d.semCategoria, 'lançamento')} sem categoria.', 'Categorizar agora', () {
                                Navigator.pop(c);
                                irPara('categorizar');
                              }),
                            if (d.transferencias > 0)
                              _recado('🔁 ${qtd(d.transferencias, 'transferência')} entre as suas contas para confirmar.',
                                  'Conferir', () {
                                Navigator.pop(c);
                                irPara('contas');
                              }),
                          ]),
                        ),
                        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
                      ),
                    ),
                baixo: curta),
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
                const BotaoTema(),
                const SizedBox(width: 10),
                const ComoUsar('resumo'),
                const SizedBox(width: 10),
                Tooltip(
                  message: 'Uma página com o resumo, os gráficos, o orçamento e as metas do mês, para guardar ou '
                      'imprimir.',
                  child: OutlinedButton.icon(
                      onPressed: () => salvarRelatorio(context, e),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Relatório PDF')),
                ),
              ]),
              const SizedBox(height: 8),
              if (barraDoTopo.isNotEmpty) ...[
                IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final (i, a) in barraDoTopo.indexed) ...[if (i > 0) const SizedBox(width: 10), a],
                  ]),
                ),
                const SizedBox(height: 8),
              ],
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  numero('Entradas', r.entradas, corEntrada(context),
                      ajuda: 'A linha mostra os últimos 6 meses.',
                      mudou: delta(r.entradas, d.anterior.entradas),
                      linha: [for (final m in d.serie) m.entradas]),
                  const SizedBox(width: 10),
                  numero('Saídas', r.saidas, corSaida(context),
                      ajuda: 'A linha mostra os últimos 6 meses. Nos meses com fatura importada, contam as compras do '
                          'cartão no lugar do pagamento da fatura.',
                      mudou: delta(r.saidas, d.anterior.saidas, menorMelhor: true),
                      linha: [for (final m in d.serie) m.saidas]),
                  const SizedBox(width: 10),
                  numero(r.saldo >= 0 ? 'Sobrou no mês' : 'Faltou no mês', r.saldo.abs(),
                      r.saldo >= 0 ? cores.primary : corAlerta(context),
                      ajuda: 'Entradas menos saídas do mês. A linha mostra os últimos 6 meses.',
                      mudou: delta(r.saldo, d.anterior.saldo, saldo: true),
                      linha: [for (final m in d.serie) m.saldo]),
                  const SizedBox(width: 10),
                  prev != null && prev.semHistorico
                      ? numero('Previsão de gastos', null, cores.onSurface,
                          ajuda: 'Ainda não dá para prever: importe ou anote pelo menos um mês anterior. '
                              'Já gasto neste mês: ${brl(prev.jaGasto)}.',
                          sub: 'precisa de um mês anterior')
                      : prev != null
                      ? numero('Previsão de gastos', prev.previsto, cores.onSurface,
                          ajuda: 'Já gasto: ${brl(prev.jaGasto)}, mais o que falta pagar: '
                              '${brl(prev.previsto - prev.jaGasto + prev.naFatura)}. '
                              '${prev.avisoFatura.isEmpty ? '' : '${prev.avisoFatura} '}'
                              'Confira a lista em Falta pagar neste mês. O dia a dia dos dias que faltam não entra. '
                              'A linha mostra o gasto somado dia a dia.',
                          sub: 'faltam ${brl(prev.previsto - prev.jaGasto)}',
                          linha: d.acumulado)
                      : numero('Guardado no mês', f.poupanca, cores.onSurface,
                          ajuda: 'Transferências para a poupança neste mês.'),
                ]),
              ),
              const SizedBox(height: 8),
              _faixaSaldo(context, e, d, lim.maxWidth < 1300, curta),
              const SizedBox(height: 8),
              if (r.quantidade == 0)
                Expanded(
                    child: Center(
                        child: SingleChildScrollView(
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('📝 Nenhum lançamento em ${meses[e.mes - 1].toLowerCase()}/${e.ano} ainda.',
                      style: t.titleMedium, textAlign: TextAlign.center),
                  const SizedBox(height: 6),
                  const Text('Importe o extrato ou anote um lançamento.', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
                    if (falta != null)
                      FilledButton.tonalIcon(
                          onPressed: () => abrirFalta(context, e),
                          icon: const Icon(Icons.receipt_long),
                          label: Text('Falta pagar neste mês: ${brl(falta.total)}')),
                    BotaoUltimoMes(e),
                  ]),
                ]))))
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

  Widget _recado(String texto, String botao, VoidCallback aoTocar) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Text(texto)),
          const SizedBox(width: 12),
          FilledButton(onPressed: aoTocar, child: Text(botao)),
        ]),
      );

  /// De quanto o mês partiu, onde chegou e o total guardado e investido até ele.
  Widget _faixaSaldo(BuildContext context, Estado e, DadosInicio d, bool estreita, bool baixa) {
    final s = d.saldo, g = d.guardado;
    final nome = meses[e.mes - 1].toLowerCase(), anterior = meses[(e.mes + 10) % 12].toLowerCase();
    final hoje = DateTime.now();
    final chegada = !s.daConta
        ? 'Sobra acumulada até $nome'
        : e.ano == hoje.year && e.mes == hoje.month
            ? 'Saldo das contas hoje'
            : 'Saldo das contas no fim de $nome';
    const forte = TextStyle(fontWeight: FontWeight.w700);
    TextSpan parte(String rotulo, double v) => TextSpan(children: [
          TextSpan(text: rotulo),
          TextSpan(text: brl(v), style: forte),
        ]);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: baixa ? 5 : 10),
        child: Row(children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(TextSpan(children: [
                parte('Veio de $anterior ', s.veio),
                // em janela estreita, entrou e saiu já estão nos números de cima
                if (!estreita) ...[parte('  + entrou ', s.entrou), parte('  − saiu ', s.saiu)],
                if (s.aplicado != 0) parte('  − aplicado ', s.aplicado),
                if (s.resgatado != 0) parte('  + resgatado ', s.resgatado),
                if (s.outros != 0)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: Tooltip(
                      message: 'Ver o que é',
                      child: InkWell(
                        onTap: () => abrirOutros(context, s),
                        child: Text.rich(TextSpan(children: [
                          const TextSpan(text: '  · '),
                          TextSpan(
                              text: 'outros ${brl(s.outros)} ›',
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
                        ])),
                      ),
                    ),
                  ),
                TextSpan(
                    text: '   = $chegada: ${brl(s.saldo)}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                if (s.daConta && s.veio < 0)
                  TextSpan(
                      text: '   ⚠️ $anterior fechou negativo? Confira o saldo no Calendário e os repetidos.',
                      style: TextStyle(color: corAtencao(context), fontWeight: FontWeight.w700)),
              ])),
            ),
          ),
          const SizedBox(width: 6),
          const Interrogacao('O que sobra num mês passa para o seguinte. Com o saldo do banco (OFX ou PDF do Banco do '
              'Brasil, ou o que você informar no Calendário), é o saldo das contas; sem ele, é tudo o que entrou menos '
              'tudo o que saiu desde o primeiro lançamento. “Outros” é o que não passou pelas contas, como dinheiro '
              'vivo, ou só passou entre elas.'),
          const SizedBox(width: 24),
          Text.rich(TextSpan(children: [
            const TextSpan(text: '🐷 Guardado e investido: '),
            TextSpan(
                text: brl(g.total),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ])),
          const SizedBox(width: 6),
          Interrogacao('Somando todos os meses até $nome: investimentos (aplicações menos resgates) '
              '${brl(g.investido)} e poupança ${brl(g.poupanca)}. Só conta o que está nos lançamentos.'),
        ]),
      ),
    );
  }

}

/// Aviso do topo das páginas: o texto e um botão grande. Vão lado a lado numa linha.
void abrirOutros(BuildContext context, SaldoDoMes s) {
  final resto = s.outros - s.internos.fold(0.0, (a, l) => a + l.comSinal);
  Widget item(String a, double v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(a)),
          const SizedBox(width: 12),
          Text(brl(v), style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      );
  abrirLista(context, 'O que está em "outros": ${brl(s.outros)}', [
    for (final l in s.internos) item('${dataCurta(l.data)} · ${nomeCurto(l.descricao)} (entre suas contas)', l.comSinal),
    if (resto.abs() >= 0.005)
      item(
          s.daConta
              ? 'Diferença para o saldo do banco que não está nos lançamentos'
              : 'O que não passou pelas contas (como dinheiro vivo)',
          resto),
  ]);
}

void abrirLista(BuildContext context, String titulo, List<Widget> filhos) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(titulo),
        content: SizedBox(width: 520, child: Column(mainAxisSize: MainAxisSize.min, children: filhos)),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
      ),
    );

/// A lista muda enquanto a janela está aberta, por isso ela é recalculada a cada mudança.
void abrirFalta(BuildContext context, Estado e) => abrirLista(context, 'Falta pagar neste mês', [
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

Future<MesFuturo?> carregarFuturo(Estado e) async {
  final b = e.banco;
  final conta = e.contaId;
  final faturas = conta != null
      ? const <FaturaPrevista>[]
      : await b.faturasPrevistas(e.ano, e.mes);
  return mesFuturo(parcelas: conta == null ? await b.parcelasDoMes(e.ano, e.mes) : null,
      await b.lancamentosEntre(DateTime(1900), DateTime(2200), contaId: conta), e.ano, e.mes,
      DateTime.now(),
      categoriasFixas: await b.categoriasFixas(),
      mudancas: await cp.mudancas(b),
      previstos: [
        ...await b.previstos(contaId: conta),
        if (conta == null) ...await cp.previstos(b, e.ano, e.mes, DateTime.now())
      ],
      faturas: faturas);
}

const deOnde = {
  'todo mês': '🔁 todo mês',
  'boleto': '🧾 boleto',
  'anotado': '📝 anotado',
  'fatura': '💳 fatura',
  'lançado': '✅ lançado'
};

/// O Início de um mês que ainda não chegou: o que deve entrar e o que já se sabe que vai sair.
class InicioFuturo extends StatelessWidget {
  const InicioFuturo({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final t = Theme.of(context).textTheme;
    Widget numero(String titulo, double valor, String ajuda, [Color? cor]) => Expanded(
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(titulo, style: t.labelLarge)),
                  const SizedBox(width: 6),
                  Interrogacao(ajuda),
                ]),
                Text(brl(valor), style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: cor)),
              ]),
            ),
          ),
        );
    Widget lista(String titulo, List<ItemFuturo> itens) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(titulo, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Expanded(
              child: itens.isEmpty
                  ? const Text('Nada previsto.')
                  : TabelaEmPaginas(
                      titulos: const ['Dia', 'Nome', 'Valor', 'De onde'],
                      larguras: const [70, -3, 130, 130],
                      total: itens.length,
                      aoTocar: (n) => janelaItemFuturo(context, e, itens[n]),
                      chaves: {
                        0: (n) => itens[n].dia,
                        1: (n) => itens[n].nome.toLowerCase(),
                        2: (n) => itens[n].valor,
                      },
                      linha: (n) => [
                        celula('${itens[n].dia}'),
                        celula(itens[n].nome),
                        celula(brl(itens[n].valor)),
                        celula(deOnde[itens[n].origem]!),
                      ],
                    ),
            ),
          ]),
        );
    return FutureBuilder<MesFuturo?>(
      future: carregarFuturo(e),
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        final r = s.data;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TituloPagina('${meses[e.mes - 1]} de ${e.ano} · previsto'),
            const SizedBox(height: 10),
            Row(children: [
              FilledButton(onPressed: () => janelaNovoFuturo(context, e, 'entrada'), child: const Text('➕ Nova entrada')),
              const SizedBox(width: 10),
              FilledButton(onPressed: () => janelaNovoFuturo(context, e, 'saida'), child: const Text('➕ Nova conta')),
              const SizedBox(width: 14),
              Expanded(
                  child: Text('Clique numa linha para mudar ou tirar. Vale no Calendário, e as contas vão para '
                      'Contas a pagar.', style: t.bodySmall)),
            ]),
            const SizedBox(height: 10),
            if (r == null)
              const Text('Ainda não dá para prever este mês: importe um extrato ou adicione as contas.')
            else ...[
              Row(children: [
                numero('Deve entrar', r.totalEntradas,
                    'Entradas que costumam vir todo mês (como o salário) e as que você anotou.', corEntrada(context)),
                const SizedBox(width: 10),
                numero('Contas fixas e boletos', r.totalContas,
                    'Contas que se repetem no dia de costume, boletos das Contas a pagar, o que você anotou no '
                        'calendário e a fatura do cartão que vence no mês.'),
                const SizedBox(width: 10),
                numero('Deve sobrar', r.sobra,
                    'Antes dos gastos do dia a dia (mercado, combustível e outros que não têm dia certo).',
                    r.sobra < 0 ? corAlerta(context) : null),
              ]),
              AvisoJuntadas(e, r.juntadas),
              if (r.diaADia > 0) ...[
                const SizedBox(height: 8),
                Text('O dia a dia costuma somar cerca de ${brl(r.diaADia)} num mês e não está nas contas acima.',
                    style: t.bodySmall),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  lista('📥 Entradas previstas', r.entradas),
                  const SizedBox(width: 14),
                  lista('📤 Contas e boletos previstos', r.contas),
                ]),
              ),
            ],
          ]),
        );
      },
    );
  }
}

class AvisoTopo extends StatelessWidget {
  const AvisoTopo(this.texto, this.botao, this.aoTocar, {super.key, this.baixo = false});
  final bool baixo;
  final String texto, botao;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: EdgeInsets.all(baixo ? 4 : 10),
            child: Row(children: [
              const SizedBox(width: 4),
              Expanded(child: Text(texto, maxLines: 3, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 10),
              FilledButton(
                  style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.standard,
                      minimumSize: Size(baixo ? 110 : 180, baixo ? 36 : 48),
                      textStyle: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  onPressed: aoTocar,
                  child: Text(botao)),
            ]),
          ),
        ),
      );
}

/// Uma fatura no quadro do Início: o vencimento e de que mês são as compras, o valor gasto e a situação. A que conta
/// no mês fica destacada.
class BlocoFatura extends StatelessWidget {
  const BlocoFatura(this.fatura, this.gasto, this.situacao, this.aqui,
      {super.key, required this.comNome, required this.compacto, this.celular = false});
  final FaturaSalva fatura;
  final double gasto;
  final String situacao;
  final bool aqui, comNome, compacto; // compacto: janela baixa, o mês das compras vai na linha do vencimento
  final bool celular; // tudo centralizado: ao lado, o valor espremia o vencimento

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cores = Theme.of(context).colorScheme;
    final apagado = cores.onSurfaceVariant;
    final pago = situacao.startsWith('✓');
    final corSituacao = !aqui ? apagado : (pago ? corEntrada(context) : corAlerta(context));
    final compras = referenteA(fatura.vencimento).replaceFirst('referente a', 'compras de');
    if (celular) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: aqui ? azul.withValues(alpha: .10) : null,
            border: Border.all(color: aqui ? azul : cores.outlineVariant),
            borderRadius: BorderRadius.circular(12)),
        child: Column(children: [
          Text('Vence ${dataCurta(fatura.vencimento)}${comNome ? ' · ${fatura.nome}' : ''}',
              textAlign: TextAlign.center, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          Text(compras, style: t.bodySmall?.copyWith(color: apagado)),
          Text(brl(gasto),
              style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: aqui ? null : apagado)),
          const SizedBox(height: 4),
          Text(situacao,
              textAlign: TextAlign.center,
              style: t.bodySmall?.copyWith(color: corSituacao, fontWeight: FontWeight.w700)),
        ]),
      );
    }
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: compacto ? 5 : 8),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: compacto ? 4 : 9),
      decoration: BoxDecoration(
          color: aqui ? azul.withValues(alpha: .10) : null,
          border: Border.all(color: aqui ? azul : cores.outlineVariant),
          borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(
                text: 'Vence ${dataCurta(fatura.vencimento)}',
                style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                children: [
                  TextSpan(
                      text: '${compacto ? ' · ${compras.replaceFirst('compras de ', '')}' : '\n$compras'}'
                          '${comNome ? ' · ${fatura.nome}' : ''}',
                      style: t.bodySmall?.copyWith(color: apagado)),
                ])),
          ])),
          Text(brl(gasto),
              style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: aqui ? null : apagado)),
        ]),
        SizedBox(height: compacto ? 1 : 6),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: compacto ? 1 : 3),
          decoration: BoxDecoration(color: corSituacao.withValues(alpha: .14), borderRadius: BorderRadius.circular(20)),
          child: Text(situacao, style: t.bodySmall?.copyWith(color: corSituacao, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }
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
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    // a aberta fica preenchida; as outras, só com o contorno
                    for (var i = 0; i < paginas.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      if (i == atual)
                        FilledButton(
                            onPressed: () {}, child: Text(paginas[i].map((q) => q.titulo).join('   ')))
                      else
                        OutlinedButton(
                            onPressed: () => setState(() => _pagina = i),
                            child: Text(paginas[i].map((q) => q.titulo).join('   '))),
                    ],
                  ]),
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

String _textoMeta(Meta m) {
  if (m.falta <= 0) return '🎉 Meta alcançada!';
  final prazo = m.prazo;
  if (prazo == null) return 'Faltam ${brl(m.falta)}.';
  final hoje = DateTime.now();
  if (prazo.isBefore(DateTime(hoje.year, hoje.month, hoje.day))) return 'O prazo passou. Faltam ${brl(m.falta)}.';
  final quantos = (prazo.year - hoje.year) * 12 + prazo.month - hoje.month;
  final quando = '${meses[prazo.month - 1].toLowerCase()} de ${prazo.year}';
  if (quantos <= 0) return 'Faltam ${brl(m.falta)} até o fim de $quando.';
  return 'Guarde ${brl(m.falta / quantos)} por mês até $quando ($quantos ${quantos == 1 ? 'mês' : 'meses'}).';
}

/// A linha pequena de dentro dos cartões, com o preenchimento embaixo.
class _Linha extends CustomPainter {
  const _Linha(this.valores, this.cor);
  final List<double> valores;
  final Color cor;

  @override
  void paint(Canvas canvas, Size size) {
    final menor = valores.reduce((a, b) => a < b ? a : b), maior = valores.reduce((a, b) => a > b ? a : b);
    final faixa = maior - menor == 0 ? 1.0 : maior - menor;
    final linha = Path();
    for (var i = 0; i < valores.length; i++) {
      final x = size.width * i / (valores.length - 1);
      final y = 2 + (size.height - 4) * (1 - (valores[i] - menor) / faixa);
      i == 0 ? linha.moveTo(x, y) : linha.lineTo(x, y);
    }
    final area = Path.from(linha)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = cor.withValues(alpha: .18));
    canvas.drawPath(
        linha,
        Paint()
          ..color = cor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_Linha antes) => antes.valores != valores || antes.cor != cor;
}
