// Janelas do mês que ainda não chegou: mudar, tirar e adicionar (igual ao programa do PC).
import 'package:material_ui/material_ui.dart';

import '../calendario.dart';
import '../contas_pagar.dart' as cp;
import '../estado.dart';
import '../formato.dart';
import '../regras.dart';
import 'comum.dart';

String _numero(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

Widget _erro(BuildContext c, String? erro) => erro == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(erro, style: TextStyle(color: Theme.of(c).colorScheme.error)));

Widget _diaEValor(TextEditingController dia, TextEditingController valor) => Row(children: [
      Expanded(
          child: TextField(
              controller: dia,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Dia'))),
      const SizedBox(width: 10),
      Expanded(child: TextField(controller: valor, decoration: const InputDecoration(labelText: 'Valor (R\$)'))),
    ]);

Widget _escolha(List<String> opcoes, int atual, void Function(int) mudar) => Wrap(spacing: 8, runSpacing: 8, children: [
      for (final (i, t) in opcoes.indexed)
        ChoiceChip(label: Text(t), selected: atual == i, onSelected: (_) => mudar(i)),
    ]);

/// Faz a mudança, avisa as telas e fecha a janela; se não der, mostra o porquê.
Future<String?> _aplicar(BuildContext c, Estado e, Future<void> Function() acao) async {
  try {
    await acao();
  } on ArgumentError catch (x) {
    return '${x.message}';
  }
  e.mudou();
  if (c.mounted) Navigator.pop(c);
  return null;
}

int? _lerDia(String t) {
  final d = int.tryParse(t.trim());
  return d == null || d < 1 || d > 31 ? null : d;
}

Future<void> janelaItemFuturo(BuildContext context, Estado e, ItemFuturo x) async {
  final ano = e.ano, mes = e.mes;
  if (x.ref == null) {
    await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text('${x.nome} · dia ${x.dia} · ${brl(x.valor)}'),
              content: Text(x.origem == 'fatura'
                  ? 'A fatura vem do arquivo do cartão: para mudar, importe de novo ou mude os itens em '
                      'Gráficos e avisos › Cartão.'
                  : 'Já está lançado neste mês: para mudar, abra Lançamentos.'),
              actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
            ));
    return;
  }
  final nome = TextEditingController(text: x.nome);
  final dia = TextEditingController(text: '${x.dia}');
  final valor = TextEditingController(text: _numero(x.valor));
  var vale = 0;
  String? erro;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
        builder: (c, mudar) => AlertDialog(
              title: const Text('Previsto para o mês'),
              scrollable: true,
              content: SizedBox(
                width: 520,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(controller: nome, decoration: const InputDecoration(labelText: 'Nome')),
                  const SizedBox(height: 10),
                  _diaEValor(dia, valor),
                  const SizedBox(height: 14),
                  const Text('Vale para'),
                  const SizedBox(height: 6),
                  _escolha(['Só neste mês', 'Deste mês em diante'], vale, (i) => mudar(() => vale = i)),
                  _erro(c, erro),
                ]),
              ),
              actions: [
                TextButton(
                    onPressed: () async {
                      if (!await confirmarExclusao(c, 'Tirar da previsão, conforme o "Vale para"?', botao: 'Tirar')) return;
                      if (!c.mounted) return;
                      final r = await _aplicar(c, e, () => cp.tirarItem(e.banco, x, ano, mes, todoMes: vale == 1));
                      if (r != null && c.mounted) mudar(() => erro = r);
                    },
                    child: const Text('🗑️ Tirar')),
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () async {
                      final d = _lerDia(dia.text);
                      final r = d == null
                          ? 'Diga o dia, de 1 a 31.'
                          : await _aplicar(
                              c,
                              e,
                              () => cp.mudarItem(e.banco, x, ano, mes, nome.text, lerValor(valor.text) ?? 0, d,
                                  todoMes: vale == 1));
                      if (r != null && c.mounted) mudar(() => erro = r);
                    },
                    child: const Text('Salvar')),
              ],
            )),
  );
}

Future<void> janelaNovoFuturo(BuildContext context, Estado e, String tipo) async {
  final ano = e.ano, mes = e.mes;
  final entrada = tipo == 'entrada';
  final cats = entrada ? const <String>[] : [for (final c in await e.banco.categorias('saida')) c.nome];
  if (!context.mounted) return;
  final nome = TextEditingController(), dia = TextEditingController(text: '5'), valor = TextEditingController();
  var categoria = entrada ? '' : (cats.contains('Outras despesas') ? 'Outras despesas' : cats.first);
  var repete = 0;
  String? erro;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
        builder: (c, mudar) => AlertDialog(
              title: Text(entrada ? 'Nova entrada' : 'Nova conta'),
              scrollable: true,
              content: SizedBox(
                width: 520,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                      controller: nome,
                      autofocus: true,
                      decoration: InputDecoration(
                          labelText: 'Nome', hintText: entrada ? 'Ex.: 13º salário' : 'Ex.: Seguro do carro')),
                  const SizedBox(height: 10),
                  _diaEValor(dia, valor),
                  if (!entrada) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                        initialValue: categoria,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Categoria'),
                        items: [for (final n in cats) DropdownMenuItem(value: n, child: Text('${iconeCategoria(n)} $n'))],
                        onChanged: (v) => categoria = v!),
                  ],
                  const SizedBox(height: 14),
                  const Text('Repete'),
                  const SizedBox(height: 6),
                  _escolha(['Só neste mês', 'Todo mês'], repete, (i) => mudar(() => repete = i)),
                  _erro(c, erro),
                ]),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () async {
                      final d = _lerDia(dia.text);
                      final r = d == null
                          ? 'Diga o dia, de 1 a 31.'
                          : await _aplicar(
                              c,
                              e,
                              () => cp.adicionarItem(e.banco, tipo, ano, mes, nome.text, lerValor(valor.text) ?? 0, d,
                                  repete: repete == 1, categoria: categoria));
                      if (r != null && c.mounted) mudar(() => erro = r);
                    },
                    child: const Text('Adicionar')),
              ],
            )),
  );
}
