import 'package:material_ui/material_ui.dart';
import 'painel.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import 'comum.dart';

/// Revisão dos nomes que o app juntou como a mesma empresa (e as dúvidas).
class TelaNomes extends StatelessWidget {
  const TelaNomes({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Nomes parecidos')), body: const Legivel(child: NomesParecidos()));
}

class NomesParecidos extends StatelessWidget {
  const NomesParecidos({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: e.banco.gruposDeNomes(),
      builder: (context, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final (grupos, perguntas) = s.data!;
        final titulo = Theme.of(context).textTheme.titleSmall;
        return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
          const Text('O app junta sozinho quando o nome só foi cortado, abreviado ou grudado. Na dúvida, pergunta. '
              'Trocar a categoria de um vale para o grupo.'),
          if (perguntas.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('É a mesma empresa? (${perguntas.length})', style: titulo),
            for (final p in perguntas.take(15)) _Pergunta(e, p),
          ],
          const SizedBox(height: 16),
          Text(grupos.isEmpty ? 'Nenhum nome juntado ainda.' : 'Juntados (${grupos.length})', style: titulo),
          for (final g in grupos.take(60))
            Card(
              child: ListTile(
                title: Text(g.nome),
                subtitle: Text('${qtd(g.vezes, 'lançamento')} · ${g.categorias.values.expand((c) => c).toSet().join(', ')}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _abrirGrupo(context, e, g),
              ),
            ),
        ]);
      },
    );
  }

  Future<void> _abrirGrupo(BuildContext context, Estado e, GrupoNomes g) async {
    final avisos = ScaffoldMessenger.of(context);
    await abrirPainel<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .8),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Text(g.nome, style: Theme.of(c).textTheme.titleMedium),
            for (final (chave, nome, vezes) in g.variantes)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(nome),
                subtitle: Text(qtd(vezes, 'vez', 'vezes')),
                trailing: TextButton(
                  onPressed: () async {
                    Navigator.pop(c);
                    await e.banco.separarNome(chave);
                    e.mudou();
                  },
                  child: const Text('Separar'),
                ),
              ),
            for (final tipo in g.categorias.keys)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.sell_outlined),
                  label: Text(tipo == 'saida' ? 'Trocar a categoria de todos' : 'Trocar a categoria das entradas'),
                  onPressed: () async {
                    final cats = await e.banco.categorias(tipo);
                    if (!c.mounted) return;
                    final id = await showDialog<int>(
                      context: c,
                      builder: (d) => SimpleDialog(title: const Text('Categoria de todos'), children: [
                        for (final k in cats)
                          SimpleDialogOption(
                            onPressed: () => Navigator.pop(d, k.id),
                            child: Text('${k.icone} ${k.nome}'),
                          ),
                      ]),
                    );
                    if (id == null) return;
                    await e.banco.mudarCategoriaGrupo(g.chave, tipo, id);
                    if (c.mounted) Navigator.pop(c);
                    e.mudou();
                    if (e.banco.iguaisFeitos.isNotEmpty) avisarIguais(avisos, e.banco, e.mudou);
                  },
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Pergunta extends StatelessWidget {
  const _Pergunta(this.e, this.p);
  final Estado e;
  final PerguntaNomes p;
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${p.nomeA} (${p.vezesA}x)'),
            Text('${p.nomeB} (${p.vezesB}x)'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              FilledButton(
                  onPressed: () async {
                    await e.banco.juntarNomes(p.a, p.b);
                    e.mudou();
                  },
                  child: const Text('É a mesma')),
              OutlinedButton(
                  onPressed: () async {
                    await e.banco.nomesDiferentes(p.a, p.b);
                    e.mudou();
                  },
                  child: const Text('São diferentes')),
            ]),
          ]),
        ),
      );
}
