import 'package:material_ui/material_ui.dart';
import 'painel.dart';

import '../emojis.dart';

/// Folha com muitos emojis por grupo. Devolve o emoji tocado, '' para "o app escolhe pelo nome"
/// ou null se a pessoa fechou sem escolher.
Future<String?> escolherEmoji(BuildContext context, {required String atual, required String automatico}) {
  return abrirPainel<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => SizedBox(
      height: MediaQuery.sizeOf(c).height * .62,
      child: DefaultTabController(
        length: gruposEmoji.length,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Text(atual, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 12),
              const Expanded(child: Text('Escolha o emoji da categoria')),
            ]),
          ),
          TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            for (final g in gruposEmoji) Tab(text: g.$1),
          ]),
          Expanded(
            child: TabBarView(children: [
              for (final (_, emojis) in gruposEmoji)
                GridView.extent(
                  maxCrossAxisExtent: 56,
                  padding: const EdgeInsets.all(8),
                  children: [
                    for (final e in emojis)
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => Navigator.pop(c, e),
                        child: Center(child: Text(e, style: const TextStyle(fontSize: 28))),
                      ),
                  ],
                ),
            ]),
          ),
          SafeArea(
            top: false,
            child: TextButton(
                onPressed: () => Navigator.pop(c, ''),
                child: Text('Deixar o app escolher pelo nome ($automatico)')),
          ),
        ]),
      ),
    ),
  );
}
