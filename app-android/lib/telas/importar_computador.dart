// Importar na tela de computador, como a página do programa do PC: aba do extrato e aba da fatura,
// o resultado com atalhos e a lista das faturas já importadas.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import 'como_usar.dart';
import 'importar.dart';
import 'tabela.dart';

class ImportarComputador extends StatefulWidget {
  const ImportarComputador({super.key, required this.irPara});
  final void Function(String) irPara;
  @override
  State<ImportarComputador> createState() => _ImportarComputadorState();
}

class _ImportarComputadorState extends State<ImportarComputador> {
  String _aba = 'extrato';
  String? _feito; // "extrato" ou "fatura": mostra o que dá para fazer depois

  Future<void> _extrato(Estado e) async {
    if (await importarExtratos(context, e) && mounted) setState(() => _feito = 'extrato');
  }

  Future<void> _fatura(Estado e) async {
    if (await importarFatura(context, e) != null && mounted) setState(() => _feito = 'fatura');
  }

  Future<void> _remover(Estado e, FaturaSalva f) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              scrollable: true,
              title: const Text('Remover esta fatura?'),
              content: Text('${f.nome}, vence ${dataLonga(f.vencimento)}. Os itens dela saem dos totais. '
                  'Dá para importar de novo depois.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remover')),
              ],
            ));
    if (ok == true) {
      await e.banco.excluirFatura(f.id);
      e.mudou();
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final t = Theme.of(context).textTheme;
    final extrato = _aba == 'extrato';
    final grande = ButtonStyle(
        padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 32, vertical: 22)),
        textStyle: WidgetStateProperty.all(t.titleMedium));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'extrato', label: Text('🏦 Extrato do banco')),
            ButtonSegment(value: 'fatura', label: Text('💳 Fatura do cartão')),
          ],
          selected: {_aba},
          onSelectionChanged: (v) => setState(() {
            _aba = v.first;
            _feito = null;
          }),
        ),
        const SizedBox(height: 14),
        Text(
            extrato
                ? 'Aceita OFX, CSV ou Excel de qualquer banco e o PDF do Itaú e do Banco do Brasil. O CSV do Inter, '
                    'C6, Mercado Pago, PicPay, Nubank e Bradesco é reconhecido sozinho. Pode escolher vários meses de '
                    'uma vez; o que já foi importado não entra de novo.'
                : 'Faturas do cartão em PDF, uma por mês, de qualquer banco, ou em CSV (Nubank, Inter, C6 e XP). '
                    'As do Itaú e do Nubank em PDF são lidas com precisão; as outras você confere antes de importar. '
                    'Nos totais, as compras entram no mês em que a fatura vence, como no app do banco (paga num mês anterior, no do pagamento).',
            style: t.bodyLarge),
        const SizedBox(height: 14),
        Wrap(spacing: 14, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          FilledButton.icon(
              style: grande,
              onPressed: () => extrato ? _extrato(e) : _fatura(e),
              icon: const Icon(Icons.upload_file),
              label: Text(extrato ? 'Escolher o extrato' : 'Escolher a fatura')),
          if (extrato)
            const Interrogacao('Baixe o extrato no site ou app do banco; pode escolher vários meses de uma vez. O '
                'formato que funciona melhor é o OFX (às vezes chamado de Money ou Quicken). CSV e Excel também '
                'servem. PDF, por enquanto, só do Itaú e do Banco do Brasil.'),
          if (extrato)
            TextButton(
                onPressed: () => widget.irPara('ajuda'),
                child: const Text('❓ Como baixar o extrato do meu banco?')),
        ]),
        if (_feito != null) ...[
          const SizedBox(height: 14),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(_feito == 'extrato' ? '✅ Extrato importado.' : '✅ Fatura importada.', style: t.titleMedium),
                if (_feito == 'extrato')
                  OutlinedButton(
                      onPressed: () => widget.irPara('categorizar'), child: const Text('🏷️ Categorizar o que faltou')),
                OutlinedButton(onPressed: () => widget.irPara('resumo'), child: const Text('🏠 Ver o resumo do mês')),
                OutlinedButton(
                    onPressed: () => widget.irPara('lancamentos'), child: const Text('📒 Ver os lançamentos')),
                OutlinedButton(onPressed: () => widget.irPara('graficos'), child: const Text('📊 Ver os gráficos')),
              ]),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Expanded(child: extrato ? const SizedBox.shrink() : _faturas(e, t)),
      ]),
    );
  }

  Widget _faturas(Estado e, TextTheme t) => FutureBuilder<List<FaturaSalva>>(
        future: e.banco.faturas(),
        builder: (context, s) {
          final fats = s.data ?? const <FaturaSalva>[];
          if (fats.isEmpty) return const SizedBox.shrink();
          final lista = [...fats]..sort((a, b) => b.vencimento.compareTo(a.vencimento));
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Faturas já importadas (${lista.length})', style: t.titleMedium),
            const SizedBox(height: 6),
            Expanded(
              child: TabelaEmPaginas(
                  titulos: const ['Vencimento', 'Cartão', 'Valor da fatura', ''],
                  larguras: const [150, -1, 180, 60],
                  total: lista.length,
                  chaves: {
                    0: (i) => lista[i].vencimento,
                    1: (i) => lista[i].nome,
                    2: (i) => lista[i].total,
                  },
                  linha: (i) => [
                        celula(dataLonga(lista[i].vencimento)),
                        celula(lista[i].nome),
                        celula(brl(lista[i].total), const TextStyle(fontWeight: FontWeight.w600)),
                        IconButton(
                            tooltip: 'Remover fatura',
                            iconSize: 20,
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _remover(e, lista[i])),
                      ]),
            ),
          ]);
        },
      );
}
