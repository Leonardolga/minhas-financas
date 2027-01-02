import 'package:material_ui/material_ui.dart';
import '../plataforma.dart';

import '../cores.dart';

import '../calendario.dart';
import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import '../insights.dart';
import '../regras.dart';
import '../relatorio.dart';
import 'comum.dart';
import 'dobro.dart';

Future<void> salvarRelatorio(BuildContext context, Estado e) async {
  final bytes = await relatorioDoMes(e.banco, e.ano, e.mes);
  final nome = 'relatorio-${e.ano}-${e.mes.toString().padLeft(2, '0')}.pdf';
  final uri = !context.mounted
      ? null
      : await salvarArquivo(context,
          nome: nome, bytes: bytes, tipo: 'application/pdf', titulo: 'Onde salvar o relatório');
  if (uri != null && context.mounted) avisar(context, 'Relatório salvo ($nome).');
}

class TelaAnalises extends StatelessWidget {
  const TelaAnalises({super.key});

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final t = Theme.of(context).textTheme;
    Widget secao(String titulo, List<Widget> filhos) => Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: t.titleMedium),
              const SizedBox(height: 8),
              ...filhos,
            ]),
          ),
        );
    Widget linha(String a, String b, {String? sub}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a, maxLines: 2, overflow: TextOverflow.ellipsis),
              if (sub != null) Text(sub, style: t.bodySmall),
            ])),
            const SizedBox(width: 12),
            Text(b, style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: TituloComMes(noComputador ? 'Avisos e previsão' : 'Avisos', mesAno(e.ano, e.mes)), actions: [
        IconButton(onPressed: () => e.mudarMes(-1), icon: const Icon(Icons.chevron_left), tooltip: 'Mês anterior'),
        IconButton(onPressed: () => e.mudarMes(1), icon: const Icon(Icons.chevron_right), tooltip: 'Próximo mês'),
        IconButton(
            onPressed: () => salvarRelatorio(context, e),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            tooltip: 'Salvar relatório do mês em PDF'),
      ]),
      body: Legivel(child: FutureBuilder<Insights>(
        future: calcularInsights(e.banco, e.ano, e.mes),
        builder: (c, s) {
          if (s.hasError) return Center(child: Text('${s.error}'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final i = s.data!;
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            if (i.previsao != null)
              secao('🔮 Previsão de gastos do mês', [
                if (i.previsao!.semHistorico)
                  const Text('Ainda não dá para prever: importe ou anote pelo menos um mês anterior.'),
                Text(i.previsao!.semHistorico ? '—' : brl(i.previsao!.previsto), style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                Text('Já gastou ${brl(i.previsao!.jaGasto)}. '
                    '${i.previsao!.falta != null ? 'Falta pagar ${brl(i.previsao!.falta!.total)}. ' : ''}'
                    '${i.previsao!.avisoFatura.isEmpty ? '' : '${i.previsao!.avisoFatura} '}'
                    '${i.previsao!.media > 0 ? 'A média dos 3 meses anteriores é ${brl(i.previsao!.media)}.' : ''}'),
                if (i.previsao!.falta != null) ListaFalta(e, i.previsao!.falta!),
                if (i.previsao!.media > 0 && i.previsao!.previsto > i.previsao!.media * 1.1)
                  const Padding(padding: EdgeInsets.only(top: 6), child: Text('⚠️ Este mês vai passar da média.')),
              ]),
            FutureBuilder<List<Cobranca>>(
              future: cobrancasParaConferir(e.banco, e.ano, e.mes),
              builder: (c, s) => secao('🔍 Cobranças para conferir', [
                if (!s.hasData) const LinearProgressIndicator(),
                if (s.hasData && s.data!.isEmpty) const Text('Nada estranho nas cobranças deste mês. 👍'),
                for (final cb in s.data ?? const <Cobranca>[])
                  linha('${cb.tipo == 'dobro' ? '⚠️' : cb.tipo == 'acima' ? '📈' : '🆕'} ${nomeCurto(cb.nome)}', brl(cb.valor),
                      sub: '${cb.texto} · ${cb.categoria}'),
              ]),
            ),
            secao('📈 Fora do normal', [
              if (i.foraDoNormal.isEmpty) const Text('Nenhuma categoria bem acima da média dos últimos 3 meses. 👍'),
              for (final f in i.foraDoNormal)
                linha('${iconeCategoria(f.categoria)} ${f.categoria}', '+${(f.pct * 100).round()}%',
                    sub: '${brl(f.gasto)} · média ${brl(f.media)}'),
            ]),
            secao('💡 Onde dá para economizar', [
              if (i.dicas.isEmpty) const Text('Lance ou importe alguns meses para ver sugestões.'),
              for (final d in i.dicas)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(d.titulo, style: const TextStyle(fontWeight: FontWeight.w600))),
                      Text('~${brl(d.economia)}/mês', style: TextStyle(color: corEntrada(context))),
                    ]),
                    Text(d.texto, style: t.bodySmall),
                  ]),
                ),
            ]),
            secao('🔁 Contas que se repetem', [
              if (i.fixas.isEmpty) const Text('Aparecem aqui as saídas que vieram em pelo menos 2 dos últimos 3 meses.'),
              for (final f in i.fixas.take(10)) linha(nomeCurto(f.$1), brl(f.$2)),
              if (i.fixas.isNotEmpty)
                linha('Total por mês', brl(i.fixas.fold<double>(0, (a, f) => a + f.$2))),
            ]),
            secao('💳 Parcelas que ainda vão cair', [
              if (i.parcelas.isEmpty) const Text('Nenhuma parcela nas últimas faturas importadas.'),
              for (final p in i.parcelas) linha(p.$1, brl(p.$3), sub: 'parcela ${p.$2} · faltam ${p.$4}'),
              if (i.parcelasPorMes.isNotEmpty) ...[
                const Divider(),
                for (final m in i.parcelasPorMes.entries.take(6)) linha('Em ${m.key}', brl(m.value)),
              ],
            ]),
            if (i.poupancaAno > 0)
              secao('🐷 Poupança em ${e.ano}', [Text('Você guardou ${brl(i.poupancaAno)} até agora.')]),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: FilledButton.tonalIcon(
                onPressed: () => salvarRelatorio(context, e),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Salvar o relatório do mês em PDF'),
              ),
            ),
          ]);
        },
      )),
    );
  }
}

/// O que ainda falta pagar no mês: desmarcar, corrigir o valor ou incluir uma conta.
class ListaFalta extends StatefulWidget {
  const ListaFalta(this.e, this.f, {super.key});
  final Estado e;
  final Falta f;
  @override
  State<ListaFalta> createState() => _ListaFaltaState();
}

class _ListaFaltaState extends State<ListaFalta> {
  bool _verParou = false;
  Estado get e => widget.e;
  Falta get f => widget.f;

  Future<void> _mudar(void Function(Set<String>, Map<String, double>) mudanca) async {
    final (tirados, valores) = await e.banco.ajustesFalta(e.ano, e.mes);
    mudanca(tirados, valores);
    await e.banco.definirAjustesFalta(e.ano, e.mes, tirados, valores);
    e.mudou();
  }

  Future<(String, double)?> _pedir(BuildContext context, String titulo, {String? nome, double? valor}) {
    final n = TextEditingController(text: nome);
    final v = TextEditingController(text: valor == null ? '' : valor.toStringAsFixed(2).replaceAll('.', ','));
    return showDialog<(String, double)>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(titulo),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (nome == null) TextField(controller: n, autofocus: true, decoration: const InputDecoration(labelText: 'O que é')),
          TextField(
              controller: v,
              autofocus: nome != null,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Valor (R\$)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () {
                var t = v.text.trim();
                if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
                final x = double.tryParse(t);
                if (x != null && x > 0 && n.text.trim().isNotEmpty) Navigator.pop(c, (n.text.trim(), x));
              },
              child: const Text('Salvar')),
        ],
      ),
    );
  }

  Widget _linha(BuildContext context, ItemFalta i) => Row(children: [
        Checkbox(
            value: i.marcado,
            onChanged: (v) async {
              await e.banco.marcarFalta(e.ano, e.mes, i.chave, i.conta, v!);
              e.mudou();
            }),
        Expanded(
            child: InkWell(
          onTap: () async {
            final r = await _pedir(context, i.nome, nome: i.nome, valor: i.valor);
            if (r != null) await _mudar((_, valores) => valores[i.chave] = r.$2);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.nome, maxLines: 2, overflow: TextOverflow.ellipsis),
              Text('${brl(i.valor)} · dia ${i.dia}',
                  style: TextStyle(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.primary)),
              if (i.detalhe.isNotEmpty) Text(i.detalhe, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        )),
      ]);

  @override
  Widget build(BuildContext context) {
    final pequeno = Theme.of(context).textTheme.bodySmall;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 8),
      Text('Desmarque o que não vai ter ou toque no valor para corrigir.', style: pequeno),
      AvisoJuntadas(e, f.juntadas),
      for (final (grupo, titulo, explica) in const [
        ('certa', '✅ Contas certas', 'Vêm todo mês ou estão em Contas a pagar.'),
        ('pode', '❔ Pode acontecer', 'Não somam no total. Marque a que vai ter neste mês; o app lembra nos próximos.'),
        ('parou', '', 'Contas que não aparecem há 2 meses ou mais.'),
      ])
        if (f.itens.any((i) => i.grupo == grupo)) ...[
          if (grupo == 'parou')
            TextButton.icon(
                icon: Icon(_verParou ? Icons.expand_less : Icons.expand_more),
                label: Text('Parou de vir (${f.itens.where((i) => i.grupo == grupo).length})'),
                onPressed: () => setState(() => _verParou = !_verParou))
          else
            Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700))),
          if (grupo != 'parou' || _verParou) ...[
            Text(explica, style: pequeno),
            for (final i in f.itens.where((i) => i.grupo == grupo)) _linha(context, i),
          ],
        ],
      TextButton.icon(
        icon: const Icon(Icons.add),
        label: const Text('Incluir o que falta'),
        onPressed: () async {
          final conhecidas = contasConhecidas(
              await e.banco.lancamentosEntre(DateTime(1900), DateTime(2200), contaId: e.contaId));
          if (!context.mounted) return;
          final r = await showDialog<(String, double, int, String)>(
              context: context, builder: (_) => _NovaFalta(conhecidas, e.ano, e.mes));
          if (r == null) return;
          await e.banco.salvarPrevisto(Previsto(
              data: DateTime(e.ano, e.mes, r.$3), descricao: r.$1, valor: r.$2, tipo: 'saida', categoria: r.$4,
              contaId: e.contaId));
          e.mudou();
        },
      ),
      if (f.diaADia >= 1)
        Text('Fora da previsão: o dia a dia, que nos dias que faltam costuma somar cerca de ${brl(f.diaADia)}.',
            style: pequeno),
    ]);
  }
}

/// Pesquisar uma conta já paga antes (para repetir) ou escrever uma nova.
class _NovaFalta extends StatefulWidget {
  const _NovaFalta(this.conhecidas, this.ano, this.mes);
  final List<ContaConhecida> conhecidas;
  final int ano, mes;
  @override
  State<_NovaFalta> createState() => _NovaFaltaState();
}

class _NovaFaltaState extends State<_NovaFalta> {
  final _valor = TextEditingController();
  String _nome = '';
  ContaConhecida? _antes;

  void _escolher(String nome) {
    _nome = nome.trim();
    final antes = widget.conhecidas.where((c) => c.nome.toLowerCase() == _nome.toLowerCase()).firstOrNull;
    if (antes != null && antes != _antes) _valor.text = antes.valor.toStringAsFixed(2).replaceAll('.', ',');
    setState(() => _antes = antes);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('O que falta pagar'),
        content: SizedBox(
          width: 320,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Autocomplete<ContaConhecida>(
              displayStringForOption: (c) => c.nome,
              optionsBuilder: (t) {
                final busca = t.text.trim().toLowerCase();
                return widget.conhecidas.where((c) => c.nome.toLowerCase().contains(busca)).take(20);
              },
              onSelected: (c) => _escolher(c.nome),
              fieldViewBuilder: (context, controle, foco, _) => TextField(
                  controller: controle,
                  focusNode: foco,
                  autofocus: true,
                  onChanged: _escolher,
                  decoration: const InputDecoration(labelText: 'Pesquise ou escreva uma nova')),
            ),
            if (_antes != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Última vez: ${_antes!.data.day}/${_antes!.data.month} · ${brl(_antes!.valor)}',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            TextField(
                controller: _valor,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Valor (R\$)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () {
                var t = _valor.text.trim();
                if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
                final x = double.tryParse(t);
                if (x == null || x <= 0 || _nome.isEmpty) return;
                Navigator.pop(context,
                    (_nome, x, diaParaIncluir(_antes?.dia, widget.ano, widget.mes, DateTime.now()), _antes?.categoria ?? ''));
              },
              child: const Text('Salvar')),
        ],
      );
}
