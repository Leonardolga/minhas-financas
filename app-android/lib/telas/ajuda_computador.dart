// Ajuda no computador: a busca, o tour e as perguntas por tema, como a página Ajuda do programa.
import 'package:material_ui/material_ui.dart';

import '../ajuda_computador.dart';
import '../formato.dart';
import 'ajuda.dart';
import 'graficos_base.dart';
import 'quadros.dart';

/// Texto com os trechos **em negrito**.
Widget _rico(BuildContext context, String texto) => SelectableText.rich(TextSpan(
      style: Theme.of(context).textTheme.bodyLarge,
      children: [
        for (final (i, t) in texto.split('**').indexed)
          TextSpan(text: t, style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null),
      ],
    ));

class AjudaComputador extends StatefulWidget {
  const AjudaComputador({super.key});
  @override
  State<AjudaComputador> createState() => _AjudaComputadorState();
}

class _AjudaComputadorState extends State<AjudaComputador> {
  static final _temas = {for (final p in perguntasComputador) p.$1}.toList();
  int _tema = 0;
  String _busca = '';
  String? _aberta;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final termo = normalizar(_busca);
    final achadas = [
      for (final p in perguntasComputador)
        if (termo.isEmpty ? p.$1 == _temas[_tema] : normalizar('${p.$1} ${p.$2} ${p.$3}').contains(termo)) p
    ];
    final aberta = achadas.where((p) => p.$2 == _aberta).firstOrNull ?? achadas.firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const TituloPagina('❓ Ajuda'),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(
                  labelText: '🔎 Procure sua dúvida',
                  hintText: 'ex.: senha, fatura, outras, backup, extrato',
                  isDense: true,
                  border: OutlineInputBorder()),
              onChanged: (t) => setState(() => _busca = t),
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(onPressed: () => mostrarTour(context), child: const Text('▶️ Rever o tour de boas-vindas')),
        ]),
        const SizedBox(height: 10),
        if (termo.isEmpty) Abas(_temas, _tema, (i) => setState(() => _tema = i)),
        const SizedBox(height: 10),
        Expanded(
          child: achadas.isEmpty
              ? const Text('Nada encontrado. Tente outra palavra, como extrato, categoria, senha ou backup.')
              : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    flex: 2,
                    child: Container(
                      decoration: bordaQuadro(context),
                      padding: const EdgeInsets.all(8),
                      child: ListaEmPaginas(
                        altura: 52,
                        itens: [
                          for (final p in achadas)
                            Material(
                              color: p.$2 == aberta?.$2 ? cores.secondaryContainer : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(() => _aberta = p.$2),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(p.$2, maxLines: 2, overflow: TextOverflow.ellipsis)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 3,
                    child: Container(
                      decoration: bordaQuadro(context),
                      padding: const EdgeInsets.all(18),
                      alignment: Alignment.topLeft,
                      child: SingleChildScrollView(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(aberta!.$2,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 12),
                          _rico(context, aberta.$3),
                        ]),
                      ),
                    ),
                  ),
                ]),
        ),
        const SizedBox(height: 8),
        Text(
            'Não achou? Anote a dúvida e pergunte a quem te passou o app. Seus dados ficam só neste computador: '
            'nunca mande as cópias dos dados por e-mail ou WhatsApp.',
            style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}
