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
          TabBar(tabs: [
            for (final t in ['Orçamento', 'Metas', 'Calendário', 'Calculadora'])
              Tab(child: FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1))),
          ]),
          Expanded(child: TabBarView(children: [TelaOrcamento(), TelaMetas(), TelaCalendario(), TelaCalculadora()])),
        ]),
      );
}
