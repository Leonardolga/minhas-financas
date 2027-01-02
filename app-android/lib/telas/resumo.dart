import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../calendario.dart' show avisoVaiFaltar;
import '../cores.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import '../insights.dart';
import '../painel_dados.dart' show cartaoJunto;
import '../regras.dart';
import 'analises.dart';
import 'nomes.dart';
import 'pendentes.dart';
import 'comum.dart';
import 'contas.dart';
import 'copia.dart';
import 'graficos.dart';
import 'inicio_celular.dart';
import 'empresas.dart';
import 'lancamentos.dart';

/// Cores das fatias, sempre na mesma ordem (maior gasto = 1ª cor). O resto vira "Outras".
const coresFatias = [
  Color(0xFF257DE0), Color(0xFFE8833A), Color(0xFF2E9E6B), Color(0xFFC94F7C),
  Color(0xFF8A63D2), Color(0xFFD4B13A),
];
const corOutras = Color(0xFF9AA3AD);

class TelaResumo extends StatelessWidget {
  const TelaResumo({super.key});
  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final agora = DateTime.now();
    if (DateTime(e.ano, e.mes).isAfter(DateTime(agora.year, agora.month))) return InicioFuturoCelular(e);
    // no celular o Início é dividido em três abas; no tablet deitado fica em duas colunas
    return DefaultTabController(length: 3, child: FutureBuilder<ResumoMes>(
      future: e.banco.resumo(e.ano, e.mes, contaId: e.contaId),
      builder: (c, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final r = s.data!;
        final cores = Theme.of(context).colorScheme;
        final filtro = Center(child: FiltroConta(e));
        final numeros = <Widget>[
          InicioExtras(e, parte: ParteInicio.recados),
          Row(children: [
            Expanded(child: _Cartao('Entrou', brl(r.entradas), corEntrada(context), Icons.arrow_downward)),
            const SizedBox(width: 8),
            Expanded(child: _Cartao('Saiu', brl(r.saidas), corSaida(context), Icons.arrow_upward)),
          ]),
          const SizedBox(height: 8),
          _Cartao(r.saldo >= 0 ? 'Sobrou' : 'Faltou', brl(r.saldo.abs()),
              r.saldo >= 0 ? cores.primary : cores.error, Icons.account_balance_wallet_outlined, grande: true),
          const SizedBox(height: 4),
          if (r.quantidade == 0) Center(child: BotaoUltimoMes(e)),
          _Avisos(e, r),
        ];
        final contas = <Widget>[
          InicioExtras(e, parte: ParteInicio.contas),
          _Investimentos(e),
          if (e.contaId == null) _PorConta(e),
        ];
        final direita = <Widget>[
          InicioExtras(e, parte: ParteInicio.destino),
          const SizedBox(height: 12),
          if (r.quantidade == 0)
            Column(children: [_Vazio(), BotaoUltimoMes(e)])
          else if (r.saidasPorCategoria.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Text('Nenhuma saída neste mês.', textAlign: TextAlign.center))
          else ...[
            Text('Para onde foi o dinheiro', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _ParaOndeFoi(e, r),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaGraficos()))),
                  icon: const Icon(Icons.bar_chart),
                  label: const Text('Gráficos'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaAnalises()))),
                  icon: const Icon(Icons.insights),
                  label: const Text('Avisos'),
                ),
              ),
            ]),
          ],
        ];
        return LayoutBuilder(builder: (context, lim) {
          const margem = EdgeInsets.fromLTRB(16, 8, 16, 120);
          if (lim.maxWidth >= 1000) {
            return ListView(padding: margem, children: [
              filtro,
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [...numeros, ...contas])),
                const SizedBox(width: 24),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: direita)),
              ]),
            ]);
          }
          Widget aba(String nome, List<Widget> filhos) =>
              ListView(key: PageStorageKey('inicio-$nome'), padding: margem, children: filhos);
          return Column(children: [
            const TabBar(tabs: [Tab(text: 'Resumo'), Tab(text: 'Contas'), Tab(text: 'Gastos')]),
            Expanded(child: TabBarView(children: [
              aba('resumo', [filtro, ...numeros]),
              aba('contas', contas),
              aba('gastos', direita),
            ])),
          ]);
        });
      },
    ));
  }
}

/// Aplicações e resgates de CDB (só aparece quando há algum).
class _Investimentos extends StatelessWidget {
  const _Investimentos(this.e);
  final Estado e;
  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: Future.wait([e.banco.resumoInvestimentos(e.ano, e.mes), e.banco.investimentosNosTotais()]),
        builder: (c, s) {
          final r = s.data?[0] as (double, double, double)?;
          if (r == null) return const SizedBox.shrink();
          final (aplicado, resgatado, liquido) = r;
          return Card(
            margin: const EdgeInsets.only(top: 8),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('📈 Investimentos', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text('Aplicado no mês: ${brl(aplicado)}\nResgatado no mês: ${brl(resgatado)}'),
                const SizedBox(height: 6),
                Text(liquido >= 0
                    ? 'Continua aplicado, pelo que foi importado: ${brl(liquido)}'
                    : 'Resgatou ${brl(-liquido)} a mais do que aplicou nos extratos importados.'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: s.data![1] as bool,
                  title: const Text('Contar nos gastos e na renda'),
                  onChanged: (v) async {
                    await e.banco.definirInvestimentosNosTotais(v);
                    e.mudou();
                  },
                ),
              ]),
            ),
          );
        },
      );
}

/// Um quadro só com o que pede atenção no mês: orçamento, transferências, cobranças, fatura e cópia.
class _Avisos extends StatelessWidget {
  const _Avisos(this.e, this.r);
  final Estado e;
  final ResumoMes r;
  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: Future.wait([
          e.banco.orcamento(e.ano, e.mes),
          e.banco.transferenciasEntreContas(),
          cobrancasParaConferir(e.banco, e.ano, e.mes),
          lembrarCopia(e.banco),
          e.banco.lancamentos(e.ano, e.mes, contaId: e.contaId),
          e.banco.reconhecerEmpresas(),
          e.banco.nomesParecidos(),
          e.contaId == null && (e.ano, e.mes) == (DateTime.now().year, DateTime.now().month)
              ? avisoVaiFaltar(e.banco)
              : Future<String?>.value(),
        ]),
        builder: (c, s) {
          if (!s.hasData) return const SizedBox.shrink();
          final estouradas = (s.data![0] as List<LinhaOrcamento>)
              .where((l) => l.orcado != null && l.gasto > l.orcado!)
              .toList();
          final pares = s.data![1] as List<ParTransferencia>;
          final cob = s.data![2] as List<Cobranca>;
          final copia = s.data![3] as bool;
          final semCat = (s.data![4] as List<Lancamento>).where(semCategoria).length;
          void abrir(Widget t) =>
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: t)));
          final reconhecidos = (s.data![5] as List).length;
          final nomesEmDuvida = (s.data![6] as (Map<String, String>, List<(String, String)>, Map<String, int>)).$2.length;
          final falta = s.data![7] as String?;
          final linhas = <Widget>[
            if (falta != null)
              _LinhaAviso(Icons.trending_down, corAlerta(context), 'Vai faltar dinheiro', falta,
                  () => e.aba.value = 2),
            if (reconhecidos > 0)
              _LinhaAviso(
                Icons.storefront_outlined,
                corAtencao(context),
                reconhecidos == 1 ? 'Reconheci a empresa de 1 gasto' : 'Reconheci as empresas de $reconhecidos gastos',
                'Estavam em "Outras" ou PIX. Toque para conferir e aplicar',
                () => abrir(const TelaEmpresas()),
              ),
            if (semCat > 0)
              _LinhaAviso(
                Icons.label_off_outlined,
                corAtencao(context),
                semCat == 1 ? '1 lançamento sem categoria' : '$semCat lançamentos sem categoria',
                'Ficaram em "Outras". Toque para categorizar em grupos',
                () => abrir(const TelaPendentes()),
              ),
            if (nomesEmDuvida > 0)
              _LinhaAviso(
                Icons.join_inner,
                corAtencao(context),
                nomesEmDuvida == 1 ? 'É a mesma empresa?' : '$nomesEmDuvida pares de nomes parecidos',
                'Responda para somar tudo no mesmo lugar',
                () => abrir(const TelaNomes()),
              ),
            if (estouradas.isNotEmpty)
              _LinhaAviso(
                Icons.warning_amber_rounded,
                corAlerta(context),
                estouradas.length == 1
                    ? '${estouradas.first.categoria.nome} passou do orçamento'
                    : '${estouradas.length} categorias passaram do orçamento',
                estouradas.map((l) => '${l.categoria.nome} +${brl(l.gasto - l.orcado!)}').join(' · '),
                () => e.aba.value = 2,
              ),
            if (pares.isNotEmpty)
              _LinhaAviso(
                Icons.swap_horiz,
                corAtencao(context),
                pares.length == 1
                    ? 'Transferência entre suas contas?'
                    : '${pares.length} transferências entre suas contas?',
                'Confirme para não contar como gasto',
                () => abrir(const TelaContas()),
              ),
            if (cob.isNotEmpty)
              _LinhaAviso(
                Icons.manage_search,
                corAtencao(context),
                '${qtd(cob.length, 'cobrança')} para conferir',
                cob.first.tipo == 'dobro'
                    ? '${nomeCurto(cob.first.nome)} veio em dobro'
                    : cob.first.tipo == 'acima'
                        ? '${nomeCurto(cob.first.nome)} veio acima do normal'
                        : '${nomeCurto(cob.first.nome)}: assinatura nova',
                () => abrir(const TelaAnalises()),
              ),
            if (copia)
              _LinhaAviso(
                Icons.cloud_upload_outlined,
                Theme.of(context).colorScheme.primary,
                'Hora de guardar a cópia no Drive',
                'Faz uma semana ou mais desde a última',
                () async {
                  if (await fazerCopia(context, e.banco)) e.mudou();
                },
              ),
          ];
          if (linhas.isEmpty) return const SizedBox.shrink();
          return Card(
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (var i = 0; i < linhas.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 64),
                linhas[i],
              ],
            ]),
          );
        },
      );
}

class _LinhaAviso extends StatelessWidget {
  const _LinhaAviso(this.icone, this.cor, this.titulo, this.texto, this.aoTocar);
  final IconData icone;
  final Color cor;
  final String titulo, texto;
  final VoidCallback? aoTocar;
  @override
  Widget build(BuildContext context) => ListTile(
        leading: CircleAvatar(backgroundColor: cor.withValues(alpha: .15), child: Icon(icone, color: cor, size: 22)),
        title: Text(titulo),
        subtitle: Text(texto),
        trailing: aoTocar == null ? null : const Icon(Icons.chevron_right),
        onTap: aoTocar,
      );
}

/// Entrou e saiu por conta (só com 2 contas ou mais).
class _PorConta extends StatelessWidget {
  const _PorConta(this.e);
  final Estado e;
  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, (double, double)>>(
        future: e.banco.porConta(e.ano, e.mes),
        builder: (c, s) {
          final m = s.data ?? const {};
          if (m.length < 2) return const SizedBox.shrink();
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Por conta', style: Theme.of(context).textTheme.titleSmall),
                for (final x in m.entries)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    // o nome em cima: com letra grande, ao lado dos valores ele quebrava letra por letra
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(x.key),
                      Wrap(alignment: WrapAlignment.end, spacing: 12, children: [
                        Text('+${brl(x.value.$1)}', style: TextStyle(color: corEntrada(context))),
                        Text('−${brl(x.value.$2)}'),
                      ]),
                    ]),
                  ),
              ]),
            ),
          );
        },
      );
}

class _Cartao extends StatelessWidget {
  const _Cartao(this.titulo, this.valor, this.cor, this.icone, {this.grande = false});
  final String titulo, valor;
  final Color cor;
  final IconData icone;
  final bool grande; // o quadro do que sobrou: pintado inteiro
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final escuro = Theme.of(context).brightness == Brightness.dark;
    final fundo = grande
        ? Color.alphaBlend(Colors.black.withValues(alpha: escuro ? .28 : 0), cor)
        : Color.alphaBlend(cor.withValues(alpha: escuro ? .22 : .12), Theme.of(context).colorScheme.surfaceContainer);
    final letra = grande ? Colors.white : null;
    return Card(
      margin: EdgeInsets.zero,
      color: fundo,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16), side: BorderSide(color: cor.withValues(alpha: .35))),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: grande ? 14 : 10),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            CircleAvatar(
                radius: 13,
                backgroundColor: grande ? Colors.white.withValues(alpha: .22) : cor,
                child: Icon(icone, color: Colors.white, size: 16)),
            const SizedBox(width: 8),
            Flexible(child: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall?.copyWith(color: letra))),
          ]),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(valor,
                style: (grande ? t.headlineMedium : t.titleLarge)?.copyWith(fontWeight: FontWeight.w700, color: letra)),
          ),
        ]),
      ),
    );
  }
}

class _Vazio extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 40, horizontal: 16),
        child: Column(children: [
          Text('📝', style: TextStyle(fontSize: 48)),
          SizedBox(height: 12),
          Text('Nada lançado neste mês ainda.', textAlign: TextAlign.center),
          SizedBox(height: 4),
          Text('Toque em "+ Adicionar" para anotar um gasto ou importar o extrato do banco. '
              'A categoria é sugerida pela descrição.', textAlign: TextAlign.center),
        ]),
      );
}

/// Com fatura importada no mês, a rosca começa com o cartão numa fatia só, que abre por dentro (como no programa).
class _ParaOndeFoi extends StatefulWidget {
  const _ParaOndeFoi(this.e, this.r);
  final Estado e;
  final ResumoMes r;
  @override
  State<_ParaOndeFoi> createState() => _ParaOndeFoiState();
}

class _ParaOndeFoiState extends State<_ParaOndeFoi> {
  bool _porCategoria = false, _dentro = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.e, r = widget.r;
    return FutureBuilder(
      future: e.contaId != null ? Future.value(const <ItemSalvo>[]) : e.banco.itensFaturasDoMes(e.ano, e.mes),
      builder: (context, s) {
        final compras = [for (final i in s.data ?? const <ItemSalvo>[]) (i.categoria, i.valor)];
        final (junto, dentro) = cartaoJunto(r.saidasPorCategoria, compras);
        final categorias = [for (final x in r.saidasPorCategoria.entries) (x.key, x.value)];
        final temCartao = compras.isNotEmpty;
        final pequeno = Theme.of(context).textTheme.bodySmall;
        if (temCartao && _dentro) {
          return Column(children: [
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: () => setState(() => _dentro = false),
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('Voltar · dentro do cartão'))),
            _Rosca(dentro, dentro.fold(0.0, (a, x) => a + x.$2), key: const ValueKey('dentro')),
            Text('As porcentagens aqui são sobre o total do cartão. Os totais do mês não mudam.', style: pequeno),
          ]);
        }
        final cartaoSo = temCartao && !_porCategoria;
        return Column(children: [
          if (temCartao) ...[
            SegmentedButton<bool>(
              expandedInsets: EdgeInsets.zero,
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Cartão junto')),
                ButtonSegment(value: true, label: Text('Por categoria')),
              ],
              selected: {_porCategoria},
              onSelectionChanged: (x) => setState(() => _porCategoria = x.first),
            ),
            const SizedBox(height: 8),
          ],
          _Rosca(cartaoSo ? junto : categorias, r.saidas, key: ValueKey(cartaoSo)),
          if (cartaoSo)
            TextButton(
                onPressed: () => setState(() => _dentro = true), child: const Text('💳 Ver o que tem dentro do cartão')),
        ]);
      },
    );
  }
}

class _Rosca extends StatefulWidget {
  const _Rosca(this.itens, this.total, {super.key});
  final List<(String, double)> itens;
  final double total;
  @override
  State<_Rosca> createState() => _RoscaState();
}

class _RoscaState extends State<_Rosca> {
  int? _tocado;

  @override
  Widget build(BuildContext context) {
    final itens = widget.itens;
    final fatias = <(String, double, Color)>[];
    for (var i = 0; i < itens.length; i++) {
      if (i < coresFatias.length) {
        fatias.add((itens[i].$1, itens[i].$2, coresFatias[i]));
      } else if (fatias.length == coresFatias.length) {
        fatias.add(('Outras', itens[i].$2, corOutras));
      } else {
        final o = fatias.last;
        fatias[fatias.length - 1] = (o.$1, o.$2 + itens[i].$2, o.$3);
      }
    }
    final total = widget.total;
    final sel = _tocado != null && _tocado! < fatias.length ? fatias[_tocado!] : null;
    final fundo = Theme.of(context).colorScheme.surface;
    return Column(children: [
      SizedBox(
        height: 220,
        child: Stack(alignment: Alignment.center, children: [
          PieChart(PieChartData(
            sectionsSpace: 2,
            centerSpaceRadius: 62,
            pieTouchData: PieTouchData(touchCallback: (ev, resp) {
              if (!ev.isInterestedForInteractions || resp?.touchedSection == null) return;
              final i = resp!.touchedSection!.touchedSectionIndex;
              setState(() => _tocado = i < 0 ? null : i);
            }),
            sections: [
              for (var i = 0; i < fatias.length; i++)
                PieChartSectionData(
                  value: fatias[i].$2,
                  color: fatias[i].$3,
                  radius: i == _tocado ? 40 : 32,
                  showTitle: false,
                  borderSide: BorderSide(color: fundo, width: 0),
                ),
            ],
          )),
          SizedBox(
            width: 110,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(sel?.$1 ?? 'Total', style: Theme.of(context).textTheme.labelMedium),
                Text(brl(sel?.$2 ?? total), style: Theme.of(context).textTheme.titleMedium),
                if (sel != null) Text('${(sel.$2 / total * 100).round()}%'),
              ]),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      for (var i = 0; i < fatias.length; i++)
        InkWell(
          onTap: () => setState(() => _tocado = _tocado == i ? null : i),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Container(width: 12, height: 12, decoration: BoxDecoration(color: fatias[i].$3, shape: BoxShape.circle)),
              const SizedBox(width: 10),
              Text(fatias[i].$1 == 'Outras' ? '➕' : iconeCategoria(fatias[i].$1)),
              const SizedBox(width: 6),
              Expanded(child: Text(fatias[i].$1, overflow: TextOverflow.ellipsis)),
              Text('${(fatias[i].$2 / total * 100).round()}%  ',
                  style: Theme.of(context).textTheme.bodySmall),
              Text(brl(fatias[i].$2), style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
    ]);
  }
}
