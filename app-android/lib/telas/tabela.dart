// Tabela das telas de computador: as linhas que cabem na janela, o resto em outras páginas, sem rolar.
import 'package:material_ui/material_ui.dart';

import 'como_usar.dart';

/// Largura de uma coluna: número = pontos fixos; negativo = parte do que sobra (-5 = cinco partes).
class TabelaEmPaginas extends StatefulWidget {
  const TabelaEmPaginas(
      {super.key,
      required this.titulos,
      required this.larguras,
      required this.total,
      required this.linha,
      this.aoTocar,
      this.chaves = const {},
      this.ajudas = const {}});

  /// Colunas com "?" ao lado do título.
  final Map<int, String> ajudas;

  /// Colunas que ordenam ao clicar no título: coluna -> o valor que se compara em cada linha.
  final Map<int, Comparable<Object> Function(int)> chaves;
  final List<String> titulos;
  final List<double> larguras;
  final int total;
  final List<Widget> Function(int) linha;
  final void Function(int)? aoTocar;

  @override
  State<TabelaEmPaginas> createState() => _TabelaEmPaginasState();
}

class _TabelaEmPaginasState extends State<TabelaEmPaginas> {
  int _pagina = 0;
  Ordem _ordem = const Ordem();

  @override
  Widget build(BuildContext context) {
    const altura = 40.0, barra = 44.0;
    final cores = Theme.of(context).colorScheme;
    final forte = Theme.of(context).textTheme.labelLarge;

    Widget linha(List<Widget> c, {VoidCallback? aoTocar, Color? fundo}) => Material(
          color: fundo ?? Colors.transparent,
          child: InkWell(
            onTap: aoTocar,
            child: Container(
              height: altura,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cores.outlineVariant, width: .5))),
              child: Row(children: [
                for (final (i, w) in widget.larguras.indexed)
                  if (w > 0)
                    SizedBox(width: w, child: Align(alignment: Alignment.centerLeft, child: c[i]))
                  else
                    Expanded(flex: (-w).round(), child: Align(alignment: Alignment.centerLeft, child: c[i])),
              ]),
            ),
          ),
        );

    final linhas = _ordem.aplicar(List.generate(widget.total, (i) => i), widget.chaves[_ordem.coluna]);

    return LayoutBuilder(builder: (context, lim) {
      var cabem = ((lim.maxHeight - altura - 2) / altura).floor();
      if (widget.total > cabem) cabem = ((lim.maxHeight - altura - barra - 2) / altura).floor();
      if (cabem < 1) cabem = 1;
      final paginas = widget.total == 0 ? 1 : (widget.total / cabem).ceil();
      final atual = _pagina < paginas ? _pagina : paginas - 1;
      final fim = (atual + 1) * cabem < widget.total ? (atual + 1) * cabem : widget.total;
      return Container(
          decoration: BoxDecoration(
              border: Border.all(color: cores.outlineVariant), borderRadius: BorderRadius.circular(10)),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
        linha([
          for (final (i, n) in widget.titulos.indexed)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                  child: widget.chaves.containsKey(i)
                      ? TituloOrdenavel(n, i, _ordem, (o) => setState(() {
                            _ordem = o;
                            _pagina = 0;
                          }))
                      : Text(n, style: forte, maxLines: 1)),
              if (widget.ajudas[i] case final ajuda?) ...[const SizedBox(width: 4), Interrogacao(ajuda)],
            ])
        ], fundo: cores.surfaceContainerHigh),
        for (final i in linhas.sublist(atual * cabem, fim))
          linha(widget.linha(i), aoTocar: widget.aoTocar == null ? null : () => widget.aoTocar!(i)),
        if (paginas > 1) ...[
          const Spacer(),
          SizedBox(
            height: barra,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              OutlinedButton.icon(
                  onPressed: atual > 0 ? () => setState(() => _pagina = atual - 1) : null,
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('Anterior')),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('Página ${atual + 1} de $paginas')),
              OutlinedButton.icon(
                  onPressed: atual < paginas - 1 ? () => setState(() => _pagina = atual + 1) : null,
                  icon: const Icon(Icons.chevron_right),
                  iconAlignment: IconAlignment.end,
                  label: const Text('Próxima')),
            ]),
          ),
        ],
      ]));
    });
  }
}

/// Ordenação escolhida no título da coluna: um clique sobe, outro desce, o terceiro volta ao normal.
class Ordem {
  const Ordem([this.coluna, this.sobe = true]);
  final int? coluna;
  final bool sobe;

  Ordem clicar(int c) => coluna != c ? Ordem(c) : (sobe ? Ordem(c, false) : const Ordem());

  List<T> aplicar<T>(List<T> lista, Comparable<Object> Function(T)? chave) {
    if (coluna == null || chave == null) return lista;
    final posicao = {for (final (i, x) in lista.indexed) x: i}; // empates ficam na ordem de antes
    return [...lista]..sort((a, b) {
        final r = chave(a).compareTo(chave(b));
        return r == 0 ? posicao[a]!.compareTo(posicao[b]!) : (sobe ? r : -r);
      });
  }
}

class TituloOrdenavel extends StatelessWidget {
  const TituloOrdenavel(this.nome, this.coluna, this.ordem, this.aoMudar, {super.key});
  final String nome;
  final int coluna;
  final Ordem ordem;
  final void Function(Ordem) aoMudar;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final ativa = ordem.coluna == coluna;
    return InkWell(
      onTap: () => aoMudar(ordem.clicar(coluna)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
              child: Text(nome,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(color: ativa ? cores.primary : null))),
          Icon(!ativa ? Icons.unfold_more : (ordem.sobe ? Icons.arrow_upward : Icons.arrow_downward),
              size: 15, color: ativa ? cores.primary : cores.outline),
        ]),
      ),
    );
  }
}

/// Texto de uma célula: uma linha só.
Widget celula(String s, [TextStyle? estilo]) => Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo);
