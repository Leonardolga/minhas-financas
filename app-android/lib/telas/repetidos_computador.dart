// Aviso e janela dos lançamentos repetidos, como no programa do computador.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import '../repetidos.dart' as rp;

class AvisoRepetidos extends StatelessWidget {
  const AvisoRepetidos({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: rp.repetidos(e.banco),
      builder: (context, s) {
        final n = (s.data ?? const <List<Lancamento>>[]).fold(0, (a, g) => a + g.length - 1);
        if (n == 0) return const SizedBox.shrink();
        return Card(
          margin: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              const SizedBox(width: 6),
              Expanded(
                  child: Text('🧹 $n ${n == 1 ? 'lançamento parece repetido' : 'lançamentos parecem repetidos'} '
                      'e ${n == 1 ? 'pode' : 'podem'} estar somando em dobro.')),
              FilledButton(onPressed: () => janelaRepetidos(context, e), child: const Text('Conferir')),
            ]),
          ),
        );
      },
    );
  }
}

Future<void> janelaRepetidos(BuildContext context, Estado e) async {
  var certeza = false;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, mudar) => FutureBuilder(
        future: rp.repetidos(e.banco),
        builder: (c, s) {
          final grupos = s.data ?? const <List<Lancamento>>[];
          final copias = grupos.fold(0, (a, g) => a + g.length - 1);
          Future<void> feito(Future<void> f) async {
            await f;
            e.mudou();
            if (c.mounted) mudar(() {});
          }

          return AlertDialog(
            scrollable: true,
            title: const Text('🧹 Lançamentos repetidos'),
            content: SizedBox(
              width: 760,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (grupos.isEmpty)
                  const Text('Nenhum lançamento repetido.')
                else
                  const Text('Mesmo dia, valor e nome. Se foi uma compra só, apague a cópia. Se foram duas, diga '
                      '“São duas” e ela não aparece mais.'),
                for (final g in grupos.take(5))
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${dataCurta(g.first.data)} · ${brl(g.first.valor)} · ${g.length} vezes',
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(g.map((l) => l.descricao).join(' | '), style: Theme.of(c).textTheme.bodySmall),
                        ]),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                          onPressed: () => feito(rp.apagarCopias(e.banco, g)), child: const Text('Apagar a cópia')),
                      const SizedBox(width: 8),
                      OutlinedButton(
                          onPressed: () => feito(rp.naoSaoRepetidos(e.banco, [for (final l in g) l.id!])),
                          child: const Text('São duas')),
                    ]),
                  ),
                if (grupos.length > 5)
                  Padding(padding: const EdgeInsets.only(top: 10), child: Text('Mais ${grupos.length - 5} depois destes.')),
                if (grupos.length > 1) ...[
                  const SizedBox(height: 10),
                  CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: certeza,
                      title: Text('Conferi: todas as $copias cópias são a mesma compra'),
                      onChanged: (v) => mudar(() => certeza = v ?? false)),
                  OutlinedButton(
                      onPressed: !certeza
                          ? null
                          : () => feito(() async {
                                for (final g in grupos) {
                                  await rp.apagarCopias(e.banco, g);
                                }
                              }()),
                      child: Text('Apagar as $copias cópias de uma vez')),
                ],
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
          );
        },
      ),
    ),
  );
}
