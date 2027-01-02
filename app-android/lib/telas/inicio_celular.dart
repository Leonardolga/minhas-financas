// Os quadros do Início do programa que faltavam no celular: recados, saldo, falta pagar, para onde foi, fatura e o
// mês que ainda não chegou. Os números vêm das mesmas funções da tela de computador.
import 'package:material_ui/material_ui.dart';

import '../calendario.dart';
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../regras.dart';
import 'cartao.dart';
import 'como_usar.dart';
import 'contas_pagar.dart';
import 'contas_pagar_computador.dart' show janelaJaPagou, janelaPagamentos, situacaoDaConta, textoPagamentos;
import 'dobro.dart';
import 'futuro_computador.dart';
import 'inicio_computador.dart';
import 'repetidos_computador.dart';

void _abrirContas(BuildContext context, Estado e) => Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => EstadoScope(
        estado: e, child: Scaffold(appBar: AppBar(title: const Text('Contas a pagar')), body: const TelaContasPagar()))));

/// Recados pedem um toque; contas: saldo, o que falta e a fatura; destino: do que entrou, para onde foi.
enum ParteInicio { recados, contas, destino }


class InicioExtras extends StatelessWidget {
  const InicioExtras(this.e, {super.key, required this.parte});
  final Estado e;
  final ParteInicio parte;

  @override
  Widget build(BuildContext context) => FutureBuilder<DadosInicio>(
        future: carregarInicio(e),
        builder: (context, s) {
          final d = s.data;
          if (d == null) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch,
              children: parte == ParteInicio.recados
                  ? _recados(context, d)
                  : _quadros(context, d, destino: parte == ParteInicio.destino));
        },
      );

  List<Widget> _recados(BuildContext context, DadosInicio d) {
    // texto em cima e o botão da largura toda embaixo, igual em todos os recados
    Widget recado(List<Widget> conteudo, String botao, VoidCallback aoTocar) => Card(
          color: Color.alphaBlend(corAtencao(context).withValues(alpha: .10), Theme.of(context).colorScheme.surfaceContainer),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ...conteudo,
              const SizedBox(height: 10),
              FilledButton.tonal(onPressed: aoTocar, child: Text(botao)),
            ]),
          ),
        );
    final atrasadas = d.contas.where((o) => o.situacao == 'atrasada').length;
    return [
      if (d.contas.isNotEmpty)
        recado([
          // nome à esquerda, valor à direita e a situação embaixo
          for (final (i, o) in d.contas.take(3).indexed) ...[
            if (i > 0) const Divider(height: 14),
            Row(children: [
              Expanded(child: Text(o.conta.nome, style: const TextStyle(fontWeight: FontWeight.w700))),
              const SizedBox(width: 8),
              Text(brl(o.conta.valor), style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
            Text('${o.situacao == 'atrasada' ? '❗' : '⏳'} ${situacaoDaConta(o).$1.substring(2)}',
                style: TextStyle(color: situacaoDaConta(o).$2)),
          ],
          if (d.contas.length > 3) Text('e mais ${d.contas.length - 3}', textAlign: TextAlign.center),
        ], atrasadas > 0 ? 'Ver as atrasadas' : 'Ver as contas', () => _abrirContas(context, e)),
      if (d.marcadas + d.semExtrato > 0)
        recado([Text(textoPagamentos(d.marcadas, d.semExtrato))], 'Ver', () => janelaPagamentos(context, e)),
      if (d.jaPagou > 0)
        recado(
            [Text('🧾 ${qtd(d.jaPagou, 'pagamento')} no extrato ${d.jaPagou == 1 ? 'combina' : 'combinam'} com contas a pagar.')],
            'Conferir',
            () => janelaJaPagou(context, e)),
      if (d.repetidos > 0)
        recado([Text('🧹 ${qtd(d.repetidos, 'lançamento')} ${d.repetidos == 1 ? 'parece repetido' : 'parecem repetidos'}.')],
            'Conferir', () => janelaRepetidos(context, e)),
    ];
  }

  List<Widget> _quadros(BuildContext context, DadosInicio d, {required bool destino}) {
    final t = Theme.of(context).textTheme;
    final r = d.mes;
    final s = d.saldo, g = d.guardado, prev = d.ins.previsao;
    final nome = meses[e.mes - 1].toLowerCase(), anterior = meses[(e.mes + 10) % 12].toLowerCase();
    final hoje = DateTime.now();
    final chegada = !s.daConta
        ? 'Sobra acumulada até $nome'
        : e.ano == hoje.year && e.mes == hoje.month
            ? 'Saldo das contas hoje'
            : 'Saldo das contas no fim de $nome';
    Widget linha(String a, String b, {bool forte = false, Color? cor}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(a, style: forte ? const TextStyle(fontWeight: FontWeight.w700) : null)),
            const SizedBox(width: 8),
            Text(b, style: TextStyle(fontWeight: forte ? FontWeight.w700 : FontWeight.w600, color: cor)),
          ]),
        );
    Widget quadro(String titulo, String? ajuda, List<Widget> filhos) => Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Flexible(child: Text(titulo, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
                if (ajuda != null) ...[const SizedBox(width: 6), Interrogacao(ajuda)],
              ]),
              const SizedBox(height: 6),
              ...filhos,
            ]),
          ),
        );
    final f = d.destino;
    final sobra = r.entradas - f.fixas - f.diaADia - f.poupanca;
    final base = r.entradas > f.fixas + f.diaADia + f.poupanca ? r.entradas : f.fixas + f.diaADia + f.poupanca;
    final partes = [
      ('Contas fixas', f.fixas, const Color(0xFF257DE0)),
      ('Dia a dia', f.diaADia, const Color(0xFFF47230)),
      ('Guardado', f.poupanca, const Color(0xFF00B894)),
      (sobra >= 0 ? 'Sobrou' : 'Faltou', sobra.abs(), sobra >= 0 ? const Color(0xFF9AA5B4) : const Color(0xFFEC4647)),
    ];
    final cartoes = {for (final (x, _, _, _) in d.quadroFatura) x.nome};
    return [
      if (!destino)
      quadro('💰 Saldo', 'O que sobra num mês passa para o seguinte. Com o saldo do banco, é o saldo das contas; sem '
          'ele, é tudo o que entrou menos tudo o que saiu desde o primeiro lançamento.', [
        linha('Veio de $anterior', brl(s.veio)),
        linha('+ entrou', brl(s.entrou)),
        linha('− saiu', brl(s.saiu)),
        if (s.aplicado != 0) linha('− aplicado', brl(s.aplicado)),
        if (s.resgatado != 0) linha('+ resgatado', brl(s.resgatado)),
        if (s.outros != 0)
          InkWell(onTap: () => abrirOutros(context, s), child: linha('Outros (toque para ver)', brl(s.outros))),
        const Divider(height: 12),
        linha(chegada, brl(s.saldo), forte: true),
        linha('🐷 Guardado e investido', brl(g.total), forte: true),
        if (s.daConta && s.veio < 0)
          Text('⚠️ $anterior fechou negativo? Confira o saldo no Calendário e os repetidos.',
              style: TextStyle(color: corAtencao(context), fontWeight: FontWeight.w700)),
      ]),
      if (!destino && prev != null)
        quadro('🔮 Previsão de gastos', 'Já gasto, mais o que falta pagar. O dia a dia dos dias que faltam não entra.', [
          if (prev.semHistorico)
            Text('Precisa de um mês anterior. Já gasto neste mês: ${brl(prev.jaGasto)}.')
          else ...[
            linha('Previsto para o mês', brl(prev.previsto), forte: true),
            linha('Já gasto', brl(prev.jaGasto)),
            if (prev.avisoFatura.isNotEmpty) Text(prev.avisoFatura, style: Theme.of(context).textTheme.bodySmall),
          ],
          if (prev.falta != null) ...[
            const SizedBox(height: 6),
            FilledButton.tonalIcon(
                onPressed: () => abrirFalta(context, e),
                icon: const Icon(Icons.receipt_long),
                label: FittedBox(child: Text('Falta pagar neste mês: ${brl(prev.falta!.total)}'))),
          ],
        ]),
      if (destino && r.quantidade > 0 && base > 0)
        quadro('🧾 Do que entrou, para onde foi',
            'Contas fixas: aluguel, contas, assinaturas, parcelas e o que se repete todo mês. Dia a dia: o que dá para '
            'controlar.', [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 16,
              child: Row(children: [
                for (final (i, (_, v, cor)) in partes.indexed)
                  if (v > 0 && (i < 3 || sobra > 0))
                    Expanded(flex: (v / base * 1000).round().clamp(1, 1000), child: Container(
                        margin: const EdgeInsets.only(right: 2), color: cor)),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          for (final (nomeParte, v, cor) in partes)
            Row(children: [
              Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.circle, size: 10, color: cor)),
              Expanded(child: Text('$nomeParte${r.entradas > 0 ? ' · ${(v / r.entradas * 100).round()}%' : ''}')),
              Text(brl(v), style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          if (f.itens.isNotEmpty)
            TextButton(
                onPressed: () => abrirLista(context, 'Contas fixas do mês', [
                      for (final (n, cat, v) in f.itens) linha('${iconeCategoria(cat)} ${nomeCurto(n)}', brl(v)),
                    ]),
                child: Text('Ver as ${f.itens.length} contas fixas')),
        ]),
      if (!destino && (d.quadroFatura.isNotEmpty || r.cartao != 0))
        quadro('💳 Fatura do cartão', null, [
          for (final (x, gasto, situacao, aqui) in d.quadroFatura)
            BlocoFatura(x, gasto, situacao, aqui, comNome: cartoes.length > 1, compacto: false, celular: true),
          if (d.quadroFatura.isEmpty) linha('Já somada nas categorias', brl(r.cartao)),
          TextButton(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaCartao()))),
              child: const Text('Ver a fatura')),
        ]),
    ];
  }
}

/// O Início de um mês que ainda não chegou, no celular.
class InicioFuturoCelular extends StatelessWidget {
  const InicioFuturoCelular(this.e, {super.key});
  final Estado e;

  @override
  Widget build(BuildContext context) => FutureBuilder<MesFuturo?>(
        future: carregarFuturo(e),
        builder: (context, s) {
          if (s.hasError) return Center(child: Text('${s.error}'));
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final r = s.data;
          final t = Theme.of(context).textTheme;
          Widget linha(String a, double v, {Color? cor}) => Row(children: [
                Expanded(child: Text(a)),
                Text(brl(v), style: t.titleMedium?.copyWith(color: cor, fontWeight: FontWeight.w700)),
              ]);
          List<Widget> lista(String titulo, List<ItemFuturo> itens) => [
                const SizedBox(height: 12),
                Text(titulo, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                if (itens.isEmpty) const Text('Nada previsto.'),
                for (final x in itens)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(radius: 16, child: Text('${x.dia}')),
                    title: Text(x.nome, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(deOnde[x.origem]!),
                    trailing: Text(brl(x.valor), style: const TextStyle(fontWeight: FontWeight.w600)),
                    onTap: () => janelaItemFuturo(context, e, x),
                  ),
              ];
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 120), children: [
            Text('🔮 ${meses[e.mes - 1]} de ${e.ano} · previsto', style: t.titleMedium),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              FilledButton(onPressed: () => janelaNovoFuturo(context, e, 'entrada'), child: const Text('➕ Nova entrada')),
              FilledButton(onPressed: () => janelaNovoFuturo(context, e, 'saida'), child: const Text('➕ Nova conta')),
            ]),
            const SizedBox(height: 4),
            Text('Toque numa linha para mudar ou tirar. Vale no Calendário, e as contas vão para Contas a pagar.',
                style: t.bodySmall),
            const SizedBox(height: 8),
            if (r == null)
              const Text('Ainda não dá para prever este mês: importe um extrato ou adicione as contas.')
            else ...[
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(children: [
                    linha('Deve entrar', r.totalEntradas, cor: corEntrada(context)),
                    linha('Contas fixas e boletos', r.totalContas),
                    linha('Deve sobrar', r.sobra, cor: r.sobra < 0 ? corAlerta(context) : null),
                  ]),
                ),
              ),
              AvisoJuntadas(e, r.juntadas),
              if (r.diaADia > 0)
                Text('O dia a dia costuma somar cerca de ${brl(r.diaADia)} num mês e não está nas contas acima.',
                    style: t.bodySmall),
              ...lista('📥 Entradas previstas', r.entradas),
              ...lista('📤 Contas e boletos previstos', r.contas),
            ],
          ]);
        },
      );
}
