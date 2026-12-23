import 'package:material_ui/material_ui.dart';
import 'comum.dart';

import '../ajuda.dart';
import '../banco.dart';
import '../formato.dart';

/// Tour de boas-vindas: aparece uma vez por perfil (e pode ser revisto na Ajuda).
Future<void> mostrarTourSePreciso(BuildContext context, Banco b) async {
  if (await b.config('tour_visto') != null) return;
  if (!context.mounted) return;
  await mostrarTour(context);
  await b.definirConfig('tour_visto', '1');
}

Future<void> mostrarTour(BuildContext context) => showDialog(
    context: context, barrierDismissible: false, builder: (_) => const _Tour());

class _Tour extends StatefulWidget {
  const _Tour();
  @override
  State<_Tour> createState() => _TourState();
}

class _TourState extends State<_Tour> {
  final _pag = PageController();
  int _i = 0;

  @override
  Widget build(BuildContext context) {
    final ultimo = _i == passosTour.length - 1;
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: (MediaQuery.sizeOf(context).height * .5).clamp(260, 420).toDouble(),
            child: PageView(
              controller: _pag,
              onPageChanged: (i) => setState(() => _i = i),
              children: [
                for (final (emoji, titulo, texto) in passosTour)
                  SingleChildScrollView(
                      child: Column(children: [
                    Text(emoji, style: const TextStyle(fontSize: 44)),
                    const SizedBox(height: 12),
                    Text(titulo,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 10),
                    Text(texto, textAlign: TextAlign.center),
                  ])),
              ],
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var j = 0; j < passosTour.length; j++)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: j == _i ? Theme.of(context).colorScheme.primary : Theme.of(context).dividerColor),
              ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Pular')),
            const Spacer(),
            FilledButton(
              onPressed: ultimo
                  ? () => Navigator.pop(context)
                  : () => _pag.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
              child: Text(ultimo ? 'Começar' : 'Próximo'),
            ),
          ]),
        ]),
      ),
    );
  }

  @override
  void dispose() {
    _pag.dispose();
    super.dispose();
  }
}

/// Perguntas frequentes com busca (sem ligar para acentos).
class TelaAjuda extends StatefulWidget {
  const TelaAjuda({super.key});
  @override
  State<TelaAjuda> createState() => _TelaAjudaState();
}

class _TelaAjudaState extends State<TelaAjuda> {
  String _busca = '';

  @override
  Widget build(BuildContext context) {
    final termo = normalizar(_busca);
    final achadas = perguntas.where((p) => termo.isEmpty || normalizar('${p.$1} ${p.$2}').contains(termo)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Ajuda')),
      body: Legivel(child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SearchBar(
            hintText: 'O que você quer saber?',
            leading: const Icon(Icons.search),
            elevation: const WidgetStatePropertyAll(0),
            onChanged: (t) => setState(() => _busca = t),
          ),
        ),
        if (achadas.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Text('Nenhuma pergunta com essas palavras.')),
        for (final (p, r) in achadas)
          ExpansionTile(
            title: Text(p),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedAlignment: Alignment.centerLeft,
            children: [Text(r)],
          ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.slideshow_outlined),
          title: const Text('Ver o tour de boas-vindas de novo'),
          onTap: () => mostrarTour(context),
        ),
      ])),
    );
  }
}
