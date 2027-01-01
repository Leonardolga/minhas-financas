import 'package:material_ui/material_ui.dart';

import 'calculadora.dart';
import 'calendario.dart';
import 'contas_pagar.dart';
import 'fechamento.dart';
import 'metas.dart';
import 'orcamento.dart';
import 'simulador.dart';

class TelaPlanejar extends StatelessWidget {
  const TelaPlanejar({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 7,
        child: Column(children: [
          // com letra grande as abas rolam para o lado, todas do mesmo tamanho de letra
          TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            for (final t in ['Calendário', 'Contas a pagar', 'Orçamento', 'Metas', 'Calculadora', 'Fechamento', 'Posso comprar?']) Tab(text: t),
          ]),
          Expanded(child: TabBarView(children: [
            TelaCalendario(), TelaContasPagar(), TelaOrcamento(), TelaMetas(), TelaCalculadora(), TelaFechamento(), TelaSimulador()
          ])),
        ]),
      );
}
