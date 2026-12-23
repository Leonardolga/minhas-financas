import 'package:material_ui/material_ui.dart';

import 'calculadora.dart';
import 'calendario.dart';
import 'metas.dart';
import 'orcamento.dart';

class TelaPlanejar extends StatelessWidget {
  const TelaPlanejar({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Column(children: [
          // com letra grande as abas rolam para o lado, todas do mesmo tamanho de letra
          TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            for (final t in ['Orçamento', 'Metas', 'Calendário', 'Calculadora']) Tab(text: t),
          ]),
          Expanded(child: TabBarView(children: [TelaOrcamento(), TelaMetas(), TelaCalendario(), TelaCalculadora()])),
        ]),
      );
}
