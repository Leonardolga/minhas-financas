// Avisos antes de contar em dobro, iguais aos do programa do PC. Nada é apagado sem a pessoa escolher.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../calendario.dart';
import '../estado.dart';
import '../faturas.dart';
import '../formato.dart';

/// O que fazer com a fatura que vai ser importada. Devolve (ids a substituir, anotados a apagar); null = desistir.
/// Os anotados confirmados passam a categoria para a compra da fatura, se a pessoa não escolheu outra.
Future<(List<int>, List<int>)?> perguntarDobroDaFatura(
    BuildContext context, Banco b, Fatura f, List<int> cats, Set<int> escolhidas) async {
  final substituir = <int>[], apagar = <int>[];
  final ja = await b.faturasParecidas(f);
  if (ja.isNotEmpty) {
    if (!context.mounted) return null;
    final r = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              scrollable: true,
              title: const Text('👯 Essa fatura já está no app?'),
              content: Text('Ela tem as mesmas compras de: '
                  '${ja.map((x) => '${x.nome}, vencimento ${dataLonga(x.vencimento)}').join('; ')}.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('São faturas diferentes')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Substituir a que já está')),
              ],
            ));
    if (r == null) return null;
    if (r) {
      final antigas = <String, int>{};
      for (final x in ja) {
        substituir.add(x.id);
        for (final i in await b.itensFatura(x.id)) {
          antigas['${i.data}|${i.valor.toStringAsFixed(2)}'] = i.categoriaId;
        }
      }
      for (var i = 0; i < f.itens.length; i++) {
        final antiga = antigas['${f.itens[i].data}|${f.itens[i].valor.toStringAsFixed(2)}'];
        if (antiga != null && !escolhidas.contains(i)) cats[i] = antiga;
      }
    }
  }
  final anotados = await b.anotadosNaFatura(f.itens);
  if (anotados.isEmpty) return (substituir, apagar);
  if (!context.mounted) return null;
  final marcados = anotados.keys.toSet();
  final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
          builder: (c, mudar) => AlertDialog(
                scrollable: true,
                title: const Text('✍️ Você já anotou estas compras'),
                content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Marcada: fica só a compra da fatura. Desmarque se forem duas coisas diferentes.'),
                  for (final e in anotados.entries)
                    CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: marcados.contains(e.key),
                        onChanged: (v) => mudar(() => v == true ? marcados.add(e.key) : marcados.remove(e.key)),
                        title: Text('${e.value.descricao} em ${dataCurta(e.value.data)} é a compra '
                            '${f.itens[e.key].descricao} (${brl(f.itens[e.key].valor)})')),
                ]),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Continuar')),
                ],
              )));
  if (ok != true) return null;
  for (final i in marcados) {
    apagar.add(anotados[i]!.id);
    if (!escolhidas.contains(i)) cats[i] = anotados[i]!.categoriaId;
  }
  return (substituir, apagar);
}

/// Antes de gravar um lançamento novo à mão. True = pode salvar.
Future<bool> confirmarSeNovo(BuildContext context, Banco b, DateTime data, double valor, String tipo) async {
  final ja = await b.jaLancado(data, valor, tipo);
  if (ja.isEmpty) return true;
  if (!context.mounted) return false;
  final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
            scrollable: true,
            title: const Text('👯 Isso já está no app?'),
            content: Text('Encontrei o mesmo valor:\n${ja.take(3).map((x) => '${dataCurta(x.data)} · ${x.descricao} · '
                '${brl(x.valor)} (veio ${x.onde == 'extrato' ? 'do extrato' : 'da fatura'})').join('\n')}'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Voltar')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('É outro, salvar')),
              FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('É esse mesmo, não salvar')),
            ],
          ));
  if (r == false && context.mounted) Navigator.pop(context, false); // fecha a janela do lançamento
  return r == true;
}

/// Anotado com outro nome que conta uma vez só junto com a conta que se repete: dá para separar.
class AvisoJuntadas extends StatelessWidget {
  const AvisoJuntadas(this.estado, this.juntadas, {super.key});
  final Estado estado;
  final List<Juntada> juntadas;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        for (final j in juntadas)
          Row(children: [
            Expanded(
                child: Text('👯 ${j.nome} e ${j.com} têm o mesmo valor (${brl(j.valor)}) em dias próximos: contei '
                    'uma vez só.')),
            TextButton(
                onPressed: () async {
                  await estado.banco.separarPrevisto(j.id!);
                  estado.mudou();
                },
                child: const Text('São contas diferentes')),
          ]),
      ]);
}

/// Duas faturas guardadas com as mesmas compras (contando em dobro): a pessoa apaga uma ou diz que são duas.
class AvisoFaturasRepetidas extends StatelessWidget {
  const AvisoFaturasRepetidas(this.estado, {super.key});
  final Estado estado;

  Future<void> _conferir(BuildContext context, FaturaSalva a, FaturaSalva b) async {
    String linha(FaturaSalva f) => '${f.nome}, vencimento ${dataLonga(f.vencimento)}, ${brl(f.total)}';
    final r = await showDialog<int>(
        context: context,
        builder: (c) => AlertDialog(
              scrollable: true,
              title: const Text('👯 Estas faturas parecem a mesma'),
              content: Text('${linha(a)}\n${linha(b)}'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Voltar')),
                TextButton(onPressed: () => Navigator.pop(c, 0), child: const Text('São faturas diferentes')),
                for (final f in [a, b])
                  OutlinedButton(
                      onPressed: () => Navigator.pop(c, f.id), child: Text('Apagar a de ${dataCurta(f.vencimento)}')),
              ],
            ));
    if (r == null) return;
    r == 0 ? await estado.banco.naoSaoFaturasRepetidas([a.id, b.id]) : await estado.banco.excluirFatura(r);
    estado.mudou();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<(FaturaSalva, FaturaSalva)>>(
        future: estado.banco.faturasRepetidas(),
        builder: (context, s) {
          final pares = s.data ?? const <(FaturaSalva, FaturaSalva)>[];
          if (pares.isEmpty) return const SizedBox.shrink();
          final (a, b) = pares.first; // um par por vez
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              const Expanded(
                  child: Text('👯 Há duas faturas com as mesmas compras, contando em dobro.',
                      style: TextStyle(fontWeight: FontWeight.w600))),
              FilledButton.tonal(onPressed: () => _conferir(context, a, b), child: const Text('Conferir')),
            ]),
          );
        },
      );
}
