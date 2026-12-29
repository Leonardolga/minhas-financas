// Painéis de escolha: no celular sobem de baixo; no computador abrem como janela no meio da tela.
import 'package:material_ui/material_ui.dart';

import '../estado.dart';
import '../plataforma.dart';

bool telaGrande(BuildContext c) => noComputador && MediaQuery.sizeOf(c).width >= 900;

/// Os mesmos parâmetros de showModalBottomSheet.
Future<T?> abrirPainel<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool showDragHandle = false,
  double largura = 560, // só da janela do computador
}) {
  if (!telaGrande(context)) {
    return showModalBottomSheet<T>(
        context: context, builder: builder, isScrollControlled: isScrollControlled, showDragHandle: showDragHandle);
  }
  // a janela fica por cima de tudo, então precisa levar o estado junto
  final estado = EstadoScope.maybeOf(context);
  return showDialog<T>(
    context: context,
    builder: (c) {
      final janela = Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .84),
          child: SizedBox(
            width: largura,
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Builder(builder: builder)),
          ),
        ),
      );
      return estado == null ? janela : EstadoScope(estado: estado, child: janela);
    },
  );
}

/// Lista comprida dentro de um painel: no celular a folha se arrasta; na janela ela só rola.
class ListaDoPainel extends StatelessWidget {
  const ListaDoPainel({super.key, required this.initialChildSize, required this.builder});
  final double initialChildSize;
  final Widget Function(BuildContext, ScrollController?) builder;

  @override
  Widget build(BuildContext context) => telaGrande(context)
      ? builder(context, null)
      : DraggableScrollableSheet(expand: false, initialChildSize: initialChildSize, builder: builder);
}
