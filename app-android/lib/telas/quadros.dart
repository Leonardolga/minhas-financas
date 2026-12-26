// Os quadros com borda das telas de computador, como no programa: números no topo e blocos com título e "?".
import 'package:material_ui/material_ui.dart';

import 'como_usar.dart';

BoxDecoration bordaQuadro(BuildContext context) => BoxDecoration(
    border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), borderRadius: BorderRadius.circular(10));

/// Título da página, como o cabecalho() do programa.
class TituloPagina extends StatelessWidget {
  const TituloPagina(this.texto, {super.key});
  final String texto;

  @override
  Widget build(BuildContext context) =>
      Text(texto, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700));
}

/// st.metric com borda.
class Numero extends StatelessWidget {
  const Numero(this.rotulo, this.valor, {super.key, this.ajuda, this.sub, this.corSub});
  final String rotulo, valor;
  final String? ajuda, sub;
  final Color? corSub;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      decoration: bordaQuadro(context),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Flexible(child: Text(rotulo, style: t.labelLarge, maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (ajuda != null) ...[const SizedBox(width: 6), Interrogacao(ajuda!)],
        ]),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, child: Text(valor, style: t.headlineSmall)),
        if (sub != null) Text(sub!, style: t.bodySmall?.copyWith(color: corSub), maxLines: 1),
      ]),
    );
  }
}

/// Os números lado a lado, do mesmo tamanho.
class Numeros extends StatelessWidget {
  const Numeros(this.itens, {super.key});
  final List<Numero> itens;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, n) in itens.indexed) ...[if (i > 0) const SizedBox(width: 16), Expanded(child: n)],
        ]),
      );
}

/// st.container(border=True) com titulo_quadro.
class Quadro extends StatelessWidget {
  const Quadro(this.titulo, {super.key, required this.child, this.ajuda});
  final String titulo;
  final String? ajuda;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        decoration: bordaQuadro(context),
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Flexible(
                child: Text(titulo,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
            if (ajuda != null) ...[const SizedBox(width: 6), Interrogacao(ajuda!)],
          ]),
          const SizedBox(height: 10),
          Expanded(child: child),
        ]),
      );
}

/// Lista que mostra o que cabe e põe o resto em outras páginas, sem rolar.
class ListaEmPaginas extends StatefulWidget {
  const ListaEmPaginas({super.key, required this.itens, this.altura = 40, this.vazio = ''});
  final List<Widget> itens;
  final double altura;
  final String vazio;

  @override
  State<ListaEmPaginas> createState() => _ListaEmPaginasState();
}

class _ListaEmPaginasState extends State<ListaEmPaginas> {
  int _pagina = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.itens.isEmpty) {
      return Align(alignment: Alignment.topLeft, child: Text(widget.vazio, style: Theme.of(context).textTheme.bodySmall));
    }
    return LayoutBuilder(builder: (context, lim) {
      var cabem = (lim.maxHeight / widget.altura).floor();
      if (widget.itens.length > cabem) cabem = ((lim.maxHeight - 40) / widget.altura).floor();
      if (cabem < 1) cabem = 1;
      final paginas = (widget.itens.length / cabem).ceil();
      final atual = _pagina < paginas ? _pagina : paginas - 1;
      final visiveis = widget.itens.skip(atual * cabem).take(cabem);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final w in visiveis) SizedBox(height: widget.altura, child: w),
        if (paginas > 1)
          SizedBox(
            height: 40,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  tooltip: 'Anterior',
                  onPressed: atual > 0 ? () => setState(() => _pagina = atual - 1) : null,
                  icon: const Icon(Icons.chevron_left)),
              Text('${atual + 1} de $paginas'),
              IconButton(
                  tooltip: 'Próxima',
                  onPressed: atual < paginas - 1 ? () => setState(() => _pagina = atual + 1) : null,
                  icon: const Icon(Icons.chevron_right)),
            ]),
          ),
      ]);
    });
  }
}
