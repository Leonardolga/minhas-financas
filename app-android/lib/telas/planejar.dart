import 'package:material_ui/material_ui.dart';

import 'calculadora.dart';
import 'metas.dart';
import 'orcamento.dart';

class TelaPlanejar extends StatelessWidget {
  const TelaPlanejar({super.key});
  @override
  Widget build(BuildContext context) => const DefaultTabController(
        length: 3,
        child: Column(children: [
          TabBar(tabs: [Tab(text: 'Orçamento'), Tab(text: 'Metas'), Tab(text: 'Calculadora')]),
          Expanded(child: TabBarView(children: [TelaOrcamento(), TelaMetas(), TelaCalculadora()])),
        ]),
      );
}
