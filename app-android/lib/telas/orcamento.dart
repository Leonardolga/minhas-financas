import 'package:material_ui/material_ui.dart';
import 'painel.dart';

import '../cores.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import 'comum.dart';
import '../regras.dart';
import 'quadros.dart';
import 'tabela.dart';

class TelaOrcamento extends StatelessWidget {
  const TelaOrcamento({super.key});

  Future<void> _editar(BuildContext context, Estado e, LinhaOrcamento l, double? media) async {
    final v = await pedirValor(context, 'Orçamento: ${l.categoria.nome}',
        inicial: l.orcado,
        ajuda: 'Quanto você quer gastar por mês nesta categoria? Deixe vazio para tirar o orçamento.'
            '${media != null && media > 0 ? '\nMédia dos últimos 3 meses: ${brl(media)}' : ''}');
    if (v == null) return;
    await e.banco.definirOrcamento(l.categoria.id, v);
    e.mudou();
  }

  Future<void> _historico(BuildContext context, Estado e, LinhaOrcamento l) async {
    final h = await e.banco.historicoOrcamento(l.categoria.id);
    if (!context.mounted) return;
    abrirPainel(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(title: Text('Alterações: ${l.categoria.nome}', style: Theme.of(c).textTheme.titleMedium)),
          if (h.isEmpty) const ListTile(title: Text('Nenhuma alteração ainda.')),
          for (final (quando, valor) in h)
            ListTile(title: Text(valor > 0 ? brl(valor) : 'Sem orçamento'), subtitle: Text(dataLonga(quando))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    if (telaGrande(context)) return _Computador(e, key: ValueKey((e.ano, e.mes)));
    return FutureBuilder(
      future: Future.wait([e.banco.orcamento(e.ano, e.mes), e.banco.mediaGastos(e.ano, e.mes)]),
      builder: (c, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final linhas = s.data![0] as List<LinhaOrcamento>;
        final media = s.data![1] as Map<String, double>;
        final com = linhas.where((l) => l.orcado != null).toList()
          ..sort((a, b) => (b.gasto / b.orcado!).compareTo(a.gasto / a.orcado!));
        final sem = linhas.where((l) => l.orcado == null).toList()..sort((a, b) => b.gasto.compareTo(a.gasto));
        final totalOrc = com.fold<double>(0, (a, l) => a + l.orcado!);
        final totalGasto = com.fold<double>(0, (a, l) => a + l.gasto);
        return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(mesAno(e.ano, e.mes), style: Theme.of(context).textTheme.titleMedium),
          ),
          if (com.isEmpty)
            const Vazio('🎯', 'Defina quanto quer gastar', 'Toque numa categoria abaixo e escreva o limite do mês. '
                'O app mostra quanto já foi usado e avisa quando estourar.')
          else ...[
            Card(
              margin: const EdgeInsets.all(16),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Usado ${brl(totalGasto)} de ${brl(totalOrc)}'),
                  const SizedBox(height: 8),
                  BarraUso(totalOrc == 0 ? 0 : totalGasto / totalOrc),
                  const SizedBox(height: 6),
                  Text(totalGasto <= totalOrc ? 'Ainda dá para gastar ${brl(totalOrc - totalGasto)}'
                      : 'Passou ${brl(totalGasto - totalOrc)} do total',
                      style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
            ),
            for (final l in com)
              ListTile(
                leading: Text(l.categoria.icone, style: const TextStyle(fontSize: 24)),
                title: Row(children: [
                  Expanded(child: Text(l.categoria.nome, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text('${brl(l.gasto)} / ${brl(l.orcado!)}', style: Theme.of(context).textTheme.bodySmall),
                    ),
                  ),
                ]),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    BarraUso(l.gasto / l.orcado!),
                    if (l.gasto > l.orcado!)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('⚠️ Estourou ${brl(l.gasto - l.orcado!)}',
                            style: TextStyle(color: corAlerta(context))),
                      ),
                  ]),
                ),
                onTap: () => _editar(context, e, l, media[l.categoria.nome]),
                onLongPress: () => _historico(context, e, l),
              ),
          ],
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Sem orçamento', style: Theme.of(context).textTheme.titleSmall),
          ),
          for (final l in sem)
            ListTile(
              dense: true,
              leading: Text(l.categoria.icone, style: const TextStyle(fontSize: 20)),
              title: Text(l.categoria.nome),
              subtitle: (media[l.categoria.nome] ?? 0) > 0
                  ? Text('Média dos últimos 3 meses: ${brl(media[l.categoria.nome]!)}')
                  : null,
              trailing: Text(l.gasto > 0 ? brl(l.gasto) : '', style: Theme.of(context).textTheme.bodySmall),
              onTap: () => _editar(context, e, l, media[l.categoria.nome]),
            ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Toque para mudar o valor. Segure o dedo numa categoria com orçamento para ver o histórico '
                'de alterações.'),
          ),
        ]);
      },
    );
  }
}

/// A página do programa: a tabela com média, gasto do mês, quanto já usou e o orçamento para digitar.
class _Computador extends StatefulWidget {
  const _Computador(this.e, {super.key});
  final Estado e;

  @override
  State<_Computador> createState() => _ComputadorState();
}

typedef _Dados = ({
  List<LinhaOrcamento> linhas,
  Map<String, double> media,
  List<({DateTime quando, String categoria, double antes, double depois})> historico,
  bool temDados,
});

class _ComputadorState extends State<_Computador> {
  final _digitado = <int, String>{}; // o que foi escrito e ainda não foi salvo
  bool _vazias = false;
  late Future<_Dados> _dados = _carregar();

  Future<_Dados> _carregar() async {
    final b = widget.e.banco;
    final ultimo = await b.ultimoMesComDados();
    // como no programa: os últimos 3 meses que têm lançamentos
    final media = ultimo == null ? <String, double>{} : await b.mediaGastos(ultimo.$1, ultimo.$2 + 1);
    final linhas = [
      for (final l in await b.orcamento(widget.e.ano, widget.e.mes))
        if (!l.categoria.interna && l.categoria.nome != 'Transferência entre contas') l
    ]..sort((a, b) => (media[b.categoria.nome] ?? 0).compareTo(media[a.categoria.nome] ?? 0));
    return (linhas: linhas, media: media, historico: await b.historicoDoOrcamento(), temDados: ultimo != null);
  }

  static String _numero(double? v) => v == null ? '' : brl(v).replaceAll('R\$', '').trim();

  double? _valor(LinhaOrcamento l) {
    final d = _digitado[l.categoria.id];
    if (d == null) return l.orcado;
    final v = lerValor(d);
    return v == null || v <= 0 ? null : v;
  }

  Future<void> _salvar(_Dados d) async {
    var n = 0;
    for (final l in d.linhas) {
      final novo = _valor(l);
      if (novo != l.orcado) {
        await widget.e.banco.definirOrcamento(l.categoria.id, novo);
        n++;
      }
    }
    if (!mounted) return;
    avisar(context, n > 0 ? 'Orçamento salvo ($n categoria(s) alterada(s)).' : 'Nada mudou.');
    setState(() {
      _digitado.clear();
      _dados = _carregar();
    });
  }

  void _historico(_Dados d) {
    final h = d.historico;
    abrirPainel<void>(
      context: context,
      largura: 760,
      builder: (c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Histórico de alterações (${h.length})', style: Theme.of(c).textTheme.titleLarge),
          const SizedBox(height: 10),
          Flexible(
            child: TabelaEmPaginas(
                titulos: const ['Quando', 'Categoria', 'Antes', 'Depois'],
                larguras: const [160, -3, -2, -2],
                total: h.length,
                chaves: {
                  0: (i) => h[i].quando,
                  1: (i) => h[i].categoria,
                  2: (i) => h[i].antes,
                  3: (i) => h[i].depois,
                },
                linha: (i) {
                  final x = h[i];
                  return [
                    celula('${dataLonga(x.quando)} ${x.quando.hour.toString().padLeft(2, '0')}:'
                        '${x.quando.minute.toString().padLeft(2, '0')}'),
                    celula('${iconeCategoria(x.categoria)} ${x.categoria}'),
                    celula(x.antes > 0 ? brl(x.antes) : '–'),
                    celula(x.depois > 0 ? brl(x.depois) : 'removido'),
                  ];
                }),
          ),
          Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final mes = meses[widget.e.mes - 1].substring(0, 3).toLowerCase();
    return FutureBuilder<_Dados>(
      future: _dados,
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final d = s.data!;
        bool usada(LinhaOrcamento l) => (d.media[l.categoria.nome] ?? 0) > 0 || l.orcado != null || l.gasto > 0;
        final usadas = d.linhas.where(usada).toList();
        final vazias = d.linhas.where((l) => !usada(l)).toList();
        final lista = _vazias ? vazias : usadas;
        final total = d.linhas.fold<double>(0, (a, l) => a + (_valor(l) ?? 0));
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const TituloPagina('Orçamento mensal'),
            const SizedBox(height: 8),
            if (!d.temDados)
              Text(
                  '💡 Ainda não há gastos importados, então a coluna Média gasta/mês está zerada. Depois de importar '
                  'extratos, ela mostra quanto você costuma gastar em cada categoria.',
                  style: t.bodySmall),
            Text(
                'A média considera os últimos 3 meses com lançamentos, só para servir de referência. Clique na coluna '
                'Orçamento para digitar. Deixe 0 nas que não quiser controlar.',
                style: t.bodySmall),
            const SizedBox(height: 10),
            if (vazias.isNotEmpty) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: false, label: Text('Categorias com gastos (${usadas.length})')),
                    ButtonSegment(value: true, label: Text('Categorias sem gastos (${vazias.length})')),
                  ],
                  selected: {_vazias},
                  showSelectedIcon: false,
                  onSelectionChanged: (v) => setState(() => _vazias = v.first),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Expanded(
              child: TabelaEmPaginas(
                  key: ValueKey(_vazias),
                  titulos: ['Categoria', 'Média gasta/mês', 'Gasto em $mes', 'Usado', 'Orçamento (R\$)'],
                  larguras: const [-4, -2, -2, -3, 170],
                  ajudas: const {3: 'Quanto do orçamento já foi gasto neste mês'},
                  total: lista.length,
                  chaves: {
                    0: (i) => lista[i].categoria.nome.toLowerCase(),
                    1: (i) => d.media[lista[i].categoria.nome] ?? 0,
                    2: (i) => lista[i].gasto,
                    3: (i) => lista[i].orcado == null ? -1.0 : lista[i].gasto / lista[i].orcado!,
                    4: (i) => _valor(lista[i]) ?? 0,
                  },
                  linha: (i) {
                    final l = lista[i];
                    final limite = _valor(l); // o que está digitado já conta, antes de salvar
                    final uso = limite == null ? null : l.gasto / limite;
                    return [
                      celula('${l.categoria.icone} ${l.categoria.nome}'),
                      celula(brl(d.media[l.categoria.nome] ?? 0)),
                      celula(brl(l.gasto)),
                      uso == null
                          ? const SizedBox.shrink()
                          : Tooltip(
                              message: 'Quanto do orçamento já foi gasto neste mês',
                              child: Padding(
                                padding: const EdgeInsets.only(right: 16),
                                child: Row(children: [
                                  Expanded(child: BarraUso(uso)),
                                  const SizedBox(width: 8),
                                  SizedBox(width: 56, child: Text('${uso > 1 ? '⚠️ ' : ''}${(uso * 100).round()}%')),
                                ]),
                              ),
                            ),
                      _CampoValor(
                        key: ValueKey('orc ${l.categoria.id} ${l.orcado}'),
                        inicial: _digitado[l.categoria.id] ?? _numero(l.orcado),
                        aoMudar: (v) => setState(() => _digitado[l.categoria.id] = v),
                        aoConfirmar: () => _salvar(d),
                      ),
                    ];
                  }),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: Text.rich(TextSpan(children: [
                  const TextSpan(text: 'Total do orçamento: ', style: TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: '${brl(total)} por mês'),
                  if (d.linhas.any((l) => _valor(l) != l.orcado))
                    TextSpan(
                        text: '   ⚠️ Há valores ainda não salvos.',
                        style: TextStyle(color: corAlerta(context), fontWeight: FontWeight.w600)),
                ])),
              ),
              if (d.historico.isNotEmpty) ...[
                OutlinedButton(
                    onPressed: () => _historico(d), child: Text('Histórico de alterações (${d.historico.length})')),
                const SizedBox(width: 12),
              ],
              FilledButton(onPressed: () => _salvar(d), child: const Text('Salvar orçamento')),
            ]),
          ]),
        );
      },
    );
  }
}

/// Campo de reais da tabela: ao entrar, o que estava fica marcado (é só digitar por cima); ao sair, um número
/// inteiro vira reais ("2500" → "2.500,00"), como na tabela do programa.
class _CampoValor extends StatefulWidget {
  const _CampoValor({super.key, required this.inicial, required this.aoMudar, required this.aoConfirmar});
  final String inicial;
  final ValueChanged<String> aoMudar;
  final VoidCallback aoConfirmar;

  @override
  State<_CampoValor> createState() => _CampoValorState();
}

class _CampoValorState extends State<_CampoValor> {
  late final _texto = TextEditingController(text: widget.inicial);
  final _foco = FocusNode();

  @override
  void initState() {
    super.initState();
    _foco.addListener(() {
      if (_foco.hasFocus) {
        // depois do clique, que põe o cursor no lugar tocado
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _texto.selection = TextSelection(baseOffset: 0, extentOffset: _texto.text.length);
        });
      } else {
        _formatar();
      }
    });
  }

  void _formatar() {
    final v = lerValor(_texto.text);
    if (v != null) _texto.text = brl(v).replaceAll('R\$', '').trim();
  }

  @override
  void dispose() {
    _texto.dispose();
    _foco.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _texto,
        focusNode: _foco,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.right,
        decoration: const InputDecoration(isDense: true, hintText: '0,00', border: OutlineInputBorder()),
        onChanged: widget.aoMudar,
        onTapOutside: (_) => _foco.unfocus(),
        onSubmitted: (_) {
          _formatar();
          widget.aoConfirmar();
        },
      );
}
