import 'package:material_ui/material_ui.dart';

import '../cores.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import '../regras.dart';
import 'editar.dart';

class TelaLancamentos extends StatefulWidget {
  const TelaLancamentos({super.key});
  @override
  State<TelaLancamentos> createState() => _TelaLancamentosState();
}

class _TelaLancamentosState extends State<TelaLancamentos> {
  String _busca = '';

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: SearchBar(
          hintText: 'Buscar descrição ou categoria',
          leading: const Icon(Icons.search),
          elevation: const WidgetStatePropertyAll(0),
          onChanged: (t) => setState(() => _busca = t),
        ),
      ),
      Expanded(
        child: FutureBuilder<List<Lancamento>>(
          future: e.banco.lancamentos(e.ano, e.mes, busca: _busca),
          builder: (c, s) {
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final lista = s.data!;
            if (lista.isEmpty) {
              return Center(child: Text(_busca.isEmpty ? 'Nenhum lançamento neste mês.' : 'Nada encontrado.'));
            }
            final saldo = lista.fold<double>(0, (a, l) => a + l.comSinal);
            final itens = <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text('${lista.length} lançamento(s) · saldo ${brl(saldo)}',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            ];
            DateTime? dia;
            for (final l in lista) {
              if (dia != l.data) {
                dia = l.data;
                itens.add(Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                  child: Text(dataCurta(l.data), style: Theme.of(context).textTheme.labelLarge),
                ));
              }
              itens.add(_Linha(l));
            }
            itens.add(const SizedBox(height: 96));
            return ListView(children: itens);
          },
        ),
      ),
    ]);
  }
}

class _Linha extends StatelessWidget {
  const _Linha(this.l);
  final Lancamento l;
  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final entrada = l.tipo == 'entrada';
    return Dismissible(
      key: ValueKey(l.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Theme.of(context).colorScheme.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete_outline),
      ),
      confirmDismiss: (_) async => await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                title: const Text('Excluir este lançamento?'),
                content: Text('${l.descricao} · ${brl(l.valor)}'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Excluir')),
                ],
              )),
      onDismissed: (_) async {
        await e.banco.excluirLancamento(l.id!);
        e.mudou();
      },
      child: ListTile(
        leading: CircleAvatar(child: Text(iconeCategoria(l.categoria))),
        title: Text(l.descricao, overflow: TextOverflow.ellipsis),
        subtitle: Text(l.categoria),
        trailing: Text('${entrada ? '+' : '−'} ${brl(l.valor)}',
            style: TextStyle(fontSize: 15,
                fontWeight: FontWeight.w600, color: entrada ? corEntrada(context) : null)),
        onTap: () => abrirEditor(context, e, l),
      ),
    );
  }
}
