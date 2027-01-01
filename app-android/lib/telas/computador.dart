// Tela de computador, como no programa do PC: cinco lugares no menu lateral e as páginas de cada um
// em abas no topo.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../estado.dart';
import '../formato.dart';
import '../perfis.dart';
import 'ajuda_computador.dart';
import 'ajustes.dart';
import 'backup_computador.dart';
import 'calculadora.dart';
import 'calendario.dart';
import 'categorias_computador.dart';
import 'como_usar.dart';
import 'comum.dart';
import 'contas_computador.dart';
import 'editar.dart';
import 'fechamento.dart';
import 'simulador.dart';
import 'graficos_computador.dart';
import 'importar_computador.dart';
import 'avisos_computador.dart';
import 'inicio_computador.dart';
import 'lancamentos.dart';
import 'lancamentos_computador.dart';
import 'metas.dart';
import 'orcamento.dart';
import 'pendentes.dart';
import 'perfis.dart';
import 'sincronizar_computador.dart';
import 'contas_pagar_computador.dart';
import 'repetidos_computador.dart';

class _Pagina {
  const _Pagina(this.chave, this.icone, this.nome, this.tela, {this.largura = 1200});
  final String chave, icone, nome;
  final Widget Function(Estado) tela;
  final double largura;
}

final _secoes = <(String, List<_Pagina>)>[
  ('🏠 Início', [_Pagina('resumo', '🏠', 'Início', (_) => const SizedBox.shrink(), largura: 2400)]),
  ('📒 Lançamentos', [
    _Pagina('lancamentos', '📒', 'Lançamentos', (_) => const SizedBox.shrink(), largura: 2400),
    _Pagina('categorizar', '🏷️', 'Categorizar pendentes', (_) => const TelaPendentes(), largura: 2400),
    _Pagina('importar', '📥', 'Importar', (_) => const SizedBox.shrink(), largura: 2400),
  ]),
  ('🎯 Planejar', [
    _Pagina('calendario', '📅', 'Calendário', (_) => const TelaCalendario(), largura: 2400),
    _Pagina('pagar', '🧾', 'Contas a pagar', (_) => const ContasPagarComputador(), largura: 2400),
    _Pagina('orcamento', '🎯', 'Orçamento', (_) => const TelaOrcamento(), largura: 2400),
    _Pagina('metas', '🏁', 'Metas', (_) => const TelaMetas(), largura: 2400),
    _Pagina('calculadora', '🧮', 'Calculadora', (_) => const TelaCalculadora(), largura: 2400),
    _Pagina('fechamento', '🧾', 'Fechamento do mês', (_) => const TelaFechamento(), largura: 2400),
    _Pagina('simulador', '🛒', 'Posso comprar?', (_) => const TelaSimulador(), largura: 2400),
  ]),
  ('📊 Gráficos e avisos', [
    _Pagina('graficos', '📊', 'Gráficos', (_) => const SizedBox.shrink(), largura: 2400),
    _Pagina('avisos', '💡', 'Avisos', (_) => const SizedBox.shrink(), largura: 2400),
  ]),
  ('⚙️ Ajustes e ajuda', [
    _Pagina('categorias', '🏷️', 'Categorias', (_) => const CategoriasComputador(), largura: 2400),
    _Pagina('contas', '🏛️', 'Contas', (_) => const ContasComputador(), largura: 2400),
    _Pagina('sincronizar', '🔄', 'Sincronizar', (_) => const SincronizarComputador(), largura: 2400),
    _Pagina('copia', '💾', 'Backup', (_) => const BackupComputador(), largura: 2400),
    _Pagina('perfis', '👤', 'Perfis', (_) => const TelaPerfis(), largura: 900),
    _Pagina('aparencia', '🔒', 'Aparência e PIN', (_) => const TelaAjustes(), largura: 900),
    _Pagina('ajuda', '❓', 'Ajuda', (_) => const AjudaComputador(), largura: 2400),
  ]),
];

/// As abas do celular (usadas por atalhos como "sem categoria") apontam para estas páginas.
const _daAba = ['resumo', 'lancamentos', 'orcamento', 'graficos', 'copia'];

/// Os dois botões do menu lateral, altos e fáceis de acertar.
final _botaoLateral = ButtonStyle(
  visualDensity: VisualDensity.standard,
  minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52)),
);

/// Em tela grande a página cresce inteira (letras, botões e espaços juntos), na proporção do espaço que
/// sobra. Em tela menor fica do tamanho normal.
class _Proporcional extends StatelessWidget {
  const _Proporcional({required this.ligado, required this.child});
  final bool ligado;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, lim) {
        // sempre a mesma árvore, para a página não recomeçar quando a janela muda de tamanho
        final sobra = math.min(lim.maxHeight / 780, lim.maxWidth / 1150);
        // em janela pequena (notebook com o Windows em 125%) encolhe um pouco, para nada ficar espremido
        final falta = math.min(lim.maxHeight / 700, lim.maxWidth / 1000).clamp(.8, 1.0);
        final vezes = falta < 1 ? falta : (ligado ? sobra.clamp(1.0, 1.25) : 1.0);
        final tamanho = Size(lim.maxWidth / vezes, lim.maxHeight / vezes);
        final dados = MediaQuery.of(context);
        return FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.fromSize(
            size: tamanho,
            child: MediaQuery(
                data: dados.copyWith(size: dados.size / vezes, devicePixelRatio: dados.devicePixelRatio * vezes),
                child: child),
          ),
        );
      });
}

class CasaComputador extends StatefulWidget {
  const CasaComputador({super.key, required this.estado, this.inicial = 'resumo'});
  final Estado estado;
  final String inicial;
  @override
  State<CasaComputador> createState() => _CasaComputadorState();
}

class _CasaComputadorState extends State<CasaComputador> {
  late String _atual = widget.inicial;

  void _mudouAba() => setState(() => _atual = _daAba[widget.estado.aba.value]);

  @override
  void initState() {
    super.initState();
    widget.estado.aba.addListener(_mudouAba);
  }

  @override
  void dispose() {
    widget.estado.aba.removeListener(_mudouAba);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final cores = Theme.of(context).colorScheme;
    final (_, abas) = _secoes.firstWhere((s) => s.$2.any((p) => p.chave == _atual));
    final pagina = abas.firstWhere((p) => p.chave == _atual);
    void irPara(String c) {
      // as contas e o cartão são abas da página Gráficos
      final aba = const {'bancarias': 1, 'cartao': 2}[c];
      if (aba != null) widget.estado.abaGraficos = aba;
      // nomes e regras são abas da página Categorias
      final sub = const {'nomes': 1, 'regras': 2}[c];
      if (sub != null) widget.estado.abaCategorias = sub;
      setState(() => _atual = aba != null ? 'graficos' : (sub != null ? 'categorias' : c));
    }
    final tela = switch (_atual) {
      'resumo' => InicioComputador(irPara: irPara),
      'graficos' => GraficosComputador(irPara: irPara),
      'avisos' => AvisosComputador(irPara: irPara),
      'lancamentos' => LancamentosComputador(irPara: irPara),
      'importar' => ImportarComputador(irPara: irPara),
      _ => pagina.tela(e),
    };
    return Scaffold(
      body: Row(children: [
        SizedBox(
          width: 280,
          child: Material(
            color: cores.surfaceContainerLow,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 20, 16, 20), children: [
              Row(children: [
                IconButton(
                    tooltip: 'Mês anterior', icon: const Icon(Icons.chevron_left), onPressed: () => e.mudarMes(-1)),
                Expanded(
                    child: TextButton(
                        onPressed: () => escolherMes(context, e),
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(mesAno(e.ano, e.mes), style: Theme.of(context).textTheme.titleMedium),
                              const Icon(Icons.arrow_drop_down),
                            ])))),
                IconButton(
                    tooltip: 'Próximo mês', icon: const Icon(Icons.chevron_right), onPressed: () => e.mudarMes(1)),
              ]),
              const SizedBox(height: 10),
              TextButton(
                  onPressed: () async {
                    final u = await e.banco.ultimoMesComDados();
                    if (u != null) e.irPara(u.$1, u.$2);
                  },
                  child: const Text('Ir para o último mês com lançamentos', textAlign: TextAlign.center)),
              const SizedBox(height: 18),
              FilledButton.icon(
                  style: _botaoLateral,
                  onPressed: () => setState(() => _atual = 'importar'),
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Importar extrato ou fatura')),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                  style: _botaoLateral,
                  onPressed: () => abrirEditor(context, e),
                  icon: const Icon(Icons.add),
                  label: const Text('Novo lançamento')),
              const Divider(height: 40),
              for (final (nome, paginas) in _secoes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: ListTile(
                    minTileHeight: 52,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    selected: paginas == abas,
                    selectedTileColor: cores.secondaryContainer,
                    selectedColor: cores.onSecondaryContainer,
                    title: Text(nome),
                    onTap: () => setState(() => _atual = paginas.first.chave),
                  ),
                ),
              FiltroConta(e, naLateral: true),
              if (perfis.length > 1) ...[
                const Divider(),
                Text('Perfil: ${perfilAtual.value.nome}', textAlign: TextAlign.center),
              ],
            ]),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: Column(children: [
            if (abas.length > 1)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final p in abas)
                        ChoiceChip(
                          label: Text('${p.icone} ${p.nome}'),
                          selected: p.chave == _atual,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _atual = p.chave),
                        ),
                    ]),
                  ),
                  const BotaoTema(),
                  const SizedBox(width: 10),
                  ComoUsar(_atual),
                ]),
              ),
            if (const ['lancamentos', 'importar', 'pagar', 'avisos', 'calendario'].contains(_atual)) const AvisoPagamentos(),
            if (const ['lancamentos', 'importar', 'pagar', 'avisos', 'calendario'].contains(_atual)) const AvisoJaPagou(),
            // no Início o aviso de repetidos vai na linha dos outros avisos
            if (const ['lancamentos', 'importar', 'pagar', 'avisos'].contains(_atual)) const AvisoRepetidos(),
            Expanded(
              // cada página tem a sua própria pilha: o que abrir por cima fica ao lado do menu
              child: _Proporcional(
                // por enquanto só as telas já refeitas a partir do programa
                ligado: pagina.largura == 2400,
                child: Navigator(
                  key: ValueKey(_atual),
                  onGenerateRoute: (_) => MaterialPageRoute(
                      builder: (_) => Scaffold(body: Legivel(largura: pagina.largura, child: tela))),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}
