// Tela de computador: menu completo na lateral (o mesmo do programa do PC) e a página ocupando o resto.
import 'package:material_ui/material_ui.dart';

import '../estado.dart';
import '../formato.dart';
import '../perfis.dart';
import 'ajuda.dart';
import 'ajustes.dart';
import 'analises.dart';
import 'calculadora.dart';
import 'calendario.dart';
import 'cartao.dart';
import 'categorias.dart';
import 'comum.dart';
import 'contas.dart';
import 'contas_bancarias.dart';
import 'copia.dart';
import 'editar.dart';
import 'fechamento.dart';
import 'graficos.dart';
import 'importar.dart';
import 'lancamentos.dart';
import 'metas.dart';
import 'nomes.dart';
import 'orcamento.dart';
import 'pendentes.dart';
import 'perfis.dart';
import 'pix.dart';
import 'resumo.dart';

class _Pagina {
  const _Pagina(this.chave, this.icone, this.nome, this.tela, {this.titulo = false, this.largura = 1200});
  final String chave, icone, nome;
  final Widget Function(Estado) tela;
  final bool titulo; // a tela não tem barra de título própria
  final double largura;
}

final _secoes = <(String, List<_Pagina>)>[
  ('', [_Pagina('resumo', '🏠', 'Início', (_) => const TelaResumo())]),
  ('Lançamentos', [
    _Pagina('lancamentos', '📒', 'Lançamentos', (_) => const TelaLancamentos(), titulo: true, largura: 1500),
    _Pagina('categorizar', '🏷️', 'Categorizar pendentes', (_) => const TelaPendentes(), largura: 900),
    _Pagina('importar', '📥', 'Importar', (e) => TelaImportar(estado: e), largura: 900),
  ]),
  ('Planejar', [
    _Pagina('calendario', '📅', 'Calendário', (_) => const TelaCalendario(), titulo: true),
    _Pagina('orcamento', '🎯', 'Orçamento', (_) => const TelaOrcamento(), titulo: true, largura: 900),
    _Pagina('metas', '🏁', 'Metas', (_) => const TelaMetas(), titulo: true, largura: 900),
    _Pagina('calculadora', '🧮', 'Calculadora', (_) => const TelaCalculadora(), titulo: true, largura: 900),
    _Pagina('fechamento', '🧾', 'Fechamento do mês', (_) => const TelaFechamento(), titulo: true, largura: 900),
  ]),
  ('Gráficos e avisos', [
    _Pagina('graficos', '📊', 'Gráficos', (_) => const TelaGraficos()),
    _Pagina('avisos', '💡', 'Avisos', (_) => const TelaAnalises(), largura: 900),
    _Pagina('bancarias', '🏦', 'Contas bancárias', (_) => const TelaContasBancarias()),
    _Pagina('cartao', '💳', 'Cartão de crédito', (_) => const TelaCartao()),
    _Pagina('pix', '👥', 'PIX por pessoa', (_) => const TelaPix(), largura: 900),
  ]),
  ('Ajustes e ajuda', [
    _Pagina('categorias', '🏷️', 'Categorias e regras', (_) => const TelaCategorias(), titulo: true, largura: 900),
    _Pagina('contas', '🏛️', 'Contas', (_) => const TelaContas(), largura: 900),
    _Pagina('nomes', '🏪', 'Nomes parecidos', (_) => const TelaNomes(), largura: 900),
    _Pagina('regras', '📤', 'Exportar categorias', (_) => const TelaCompartilharRegras(), largura: 900),
    _Pagina('copia', '💾', 'Cópia de segurança', (_) => const TelaCopia(), largura: 900),
    _Pagina('perfis', '👤', 'Perfis', (_) => const TelaPerfis(), largura: 900),
    _Pagina('aparencia', '🔒', 'Aparência e PIN', (_) => const TelaAjustes(), titulo: true, largura: 900),
    _Pagina('ajuda', '❓', 'Ajuda', (_) => const TelaAjuda(), largura: 900),
  ]),
];

/// As abas do celular (usadas por atalhos como "sem categoria") apontam para estas páginas.
const _daAba = ['resumo', 'lancamentos', 'orcamento', 'graficos', 'copia'];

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
    final pagina = [for (final (_, ps) in _secoes) ...ps].firstWhere((p) => p.chave == _atual);
    var tela = pagina.tela(e);
    if (pagina.titulo) tela = Scaffold(appBar: AppBar(title: Text(pagina.nome)), body: tela);
    return Scaffold(
      body: Row(children: [
        SizedBox(
          width: 250,
          child: Material(
          color: cores.surfaceContainerLow,
          child: ListView(padding: const EdgeInsets.fromLTRB(10, 12, 10, 16), children: [
            Row(children: [
              IconButton(tooltip: 'Mês anterior', icon: const Icon(Icons.chevron_left), onPressed: () => e.mudarMes(-1)),
              Expanded(
                  child: Text(mesAno(e.ano, e.mes),
                      textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
              IconButton(tooltip: 'Próximo mês', icon: const Icon(Icons.chevron_right), onPressed: () => e.mudarMes(1)),
            ]),
            const SizedBox(height: 6),
            FilledButton.icon(
                onPressed: () => abrirEditor(context, e),
                icon: const Icon(Icons.add),
                label: const Text('Novo lançamento')),
            const SizedBox(height: 4),
            for (final (nome, paginas) in _secoes) ...[
              if (nome.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 12, 10, 2),
                  child: Text(nome, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: cores.primary)),
                ),
              for (final p in paginas)
                ListTile(
                  dense: true,
                  visualDensity: const VisualDensity(vertical: -4),
                  minLeadingWidth: 24,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  selected: p.chave == _atual,
                  selectedTileColor: cores.secondaryContainer,
                  leading: Text(p.icone, style: const TextStyle(fontSize: 16)),
                  title: Text(p.nome, style: const TextStyle(fontSize: 14)),
                  onTap: () => setState(() => _atual = p.chave),
                ),
            ],
            if (perfis.length > 1) ...[
              const Divider(),
              Text('Perfil: ${perfilAtual.value.nome}', textAlign: TextAlign.center),
            ],
          ]),
        )),
        const VerticalDivider(width: 1),
        Expanded(
          // cada página tem a sua própria pilha: o que abrir por cima fica ao lado do menu
          child: Navigator(
            key: ValueKey(_atual),
            onGenerateRoute: (_) => MaterialPageRoute(
                builder: (_) => Scaffold(body: Legivel(largura: pagina.largura, child: tela))),
          ),
        ),
      ]),
    );
  }
}
