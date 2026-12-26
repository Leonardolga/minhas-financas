// "❓ Como usar" de cada página e os pontos de interrogação dos quadros, como no programa do PC.
import 'package:material_ui/material_ui.dart';

import '../ajuda_paginas.dart';

class ComoUsar extends StatelessWidget {
  const ComoUsar(this.chave, {super.key});
  final String chave;

  @override
  Widget build(BuildContext context) {
    final texto = comoUsar[chave];
    if (texto == null) return const SizedBox.shrink();
    return OutlinedButton.icon(
      icon: const Icon(Icons.help_outline),
      label: const Text('Como usar'),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: const Text('Como usar'),
          content: SizedBox(
            width: 520,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(texto.$1),
              const SizedBox(height: 12),
              for (final dica in texto.$2)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('•  $dica')),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Entendi'))],
        ),
      ),
    );
  }
}

/// O "?" pequeno ao lado de um título: passe o mouse ou clique para ler a explicação.
class Interrogacao extends StatelessWidget {
  const Interrogacao(this.texto, {super.key});
  final String texto;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: texto,
        triggerMode: TooltipTriggerMode.tap,
        showDuration: const Duration(seconds: 12),
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.all(12),
        textStyle: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.onInverseSurface),
        child: Icon(Icons.help_outline, size: 17, color: Theme.of(context).colorScheme.onSurfaceVariant),
      );
}
