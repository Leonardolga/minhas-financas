import 'package:material_ui/material_ui.dart';
import 'painel.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import '../regras.dart';
import 'categorias.dart' show criarNaHora, criarNaLista, novaCategoria;
import 'comum.dart';
import 'dobro.dart';

/// Escolher a categoria de uma compra da fatura (usada também na página Gráficos do computador).
Future<void> trocarCategoriaDoItem(BuildContext context, Estado e, ItemSalvo it) async {
  final cats = await e.banco.categorias('saida');
  if (!context.mounted) return;
  var lembrar = true;
  var r = await abrirPainel<int>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ListaDoPainel(
 initialChildSize: .6,
        builder: (c, sc) => ListView(controller: sc, children: [
          ListTile(title: Text(it.descricao, style: const TextStyle(fontWeight: FontWeight.w600))),
          CheckboxListTile(
              value: lembrar,
              onChanged: (v) => set(() => lembrar = v ?? false),
              title: const Text('Lembrar para as próximas faturas')),
          criarNaLista(c),
          for (final o in cats)
            ListTile(
                leading: Text(o.icone, style: const TextStyle(fontSize: 22)),
                title: Text(o.nome),
                selected: o.id == it.categoriaId,
                onTap: () => Navigator.pop(c, o.id)),
        ]),
      ),
    ),
  );
  if (r == null || !context.mounted) return;
  if (r == novaCategoria) {
    r = await criarNaHora(context, e.banco, 'saida');
    if (r == null || !context.mounted) return;
  }
  final m = ScaffoldMessenger.of(context);
  await e.banco.mudarCategoriaItem(it.id, r);
  if (lembrar) await e.banco.aprenderRegra(it.descricao, r);
  await e.banco.mudarIguais(it.descricao, 'saida', it.categoriaId, r, aprender: lembrar);
  e.mudou();
  avisarIguais(m, e.banco, e.mudou);
}

/// Faturas do cartão que vencem no mês escolhido, com os itens e a categoria de cada um.
class TelaCartao extends StatelessWidget {
  const TelaCartao({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return Scaffold(
      appBar: AppBar(title: TituloComMes('Cartão', mesAno(e.ano, e.mes)), actions: [
        IconButton(onPressed: () => e.mudarMes(-1), icon: const Icon(Icons.chevron_left)),
        IconButton(onPressed: () => e.mudarMes(1), icon: const Icon(Icons.chevron_right)),
      ]),
      body: Legivel(child: FutureBuilder<List<FaturaSalva>>(
        future: e.banco.faturas(ano: e.ano, mes: e.mes),
        builder: (c, s) {
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          if (s.data!.isEmpty) {
            return const Vazio('💳', 'Nenhuma fatura vence neste mês',
                'Importe o PDF da fatura em Importar › Fatura do cartão. Os gastos entram no Início por categoria, '
                'no lugar do pagamento da fatura.');
          }
          return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            AvisoFaturasRepetidas(e),
            for (final f in s.data!) _Fatura(f, (it) => trocarCategoriaDoItem(context, e, it)),
          ]);
        },
      )),
    );
  }
}

class _Fatura extends StatelessWidget {
  const _Fatura(this.f, this.trocar);
  final FaturaSalva f;
  final void Function(ItemSalvo) trocar;
  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder<List<ItemSalvo>>(
      future: e.banco.itensFatura(f.id),
      builder: (c, s) {
        final itens = s.data ?? [];
        final porCat = <String, double>{};
        for (final i in itens) {
          porCat[i.categoria] = (porCat[i.categoria] ?? 0) + i.valor;
        }
        final top = porCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        return Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: ExpansionTile(
            shape: const Border(),
            showTrailingIcon: false, // o "toque para ver" já diz que abre; a seta espremia as linhas
            // em linhas, para não espremer: nome, vencimento, total e as três maiores categorias
            title: Text(f.nome, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Vence ${dataLonga(f.vencimento)} · ${referenteA(f.vencimento)}', textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(brl(f.total),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              Text('${itens.length} itens · toque para ver', textAlign: TextAlign.center),
              const SizedBox(height: 4),
              for (final t in top.take(3))
                Row(children: [
                  Expanded(child: Text('${iconeCategoria(t.key)} ${t.key}')),
                  const SizedBox(width: 8),
                  Text(brl(t.value), style: const TextStyle(fontWeight: FontWeight.w600)),
                ]),
            ]),
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: TextButton.icon(
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Excluir fatura'),
                                onPressed: () async {
                final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(scrollable: true, 
                          title: const Text('Excluir esta fatura?'),
                          content: const Text('Os itens dela saem do Início. Dá para importar de novo depois.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Excluir')),
                          ],
                        ));
                if (ok == true) {
                  await e.banco.excluirFatura(f.id);
                  e.mudou();
                }
              },
                ),
              ),
              for (final i in itens)
                ListTile(
                  dense: true,
                  leading: Text(iconeCategoria(i.categoria), style: const TextStyle(fontSize: 20)),
                  title: Text(i.descricao, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${dataCurta(i.data)}${i.parcela.isEmpty ? '' : ' · ${i.parcela}'} · ${i.categoria}'),
                  trailing: Text(brl(i.valor)),
                  onTap: () => trocar(i),
                ),
            ],
          ),
        );
      },
    );
  }
}
