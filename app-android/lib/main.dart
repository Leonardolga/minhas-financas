import 'package:material_ui/material_ui.dart';

import 'cores.dart';
import 'package:pdfrx/pdfrx.dart';

import 'banco.dart';
import 'bloqueio.dart';
import 'estado.dart';
import 'formato.dart';
import 'pdf_texto.dart';
import 'perfis.dart';
import 'plataforma.dart';
import 'telas/computador.dart';
import 'telas/ajuda.dart';
import 'telas/boas_vindas.dart';
import 'telas/comum.dart';
import 'telas/copia.dart';
import 'telas/editar.dart';
import 'telas/importar.dart';
import 'telas/lancamentos.dart';
import 'telas/mais.dart';
import 'telas/planejar.dart';
import 'telas/resumo.dart';

const corPrincipal = Color(0xFF257DE0);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  iniciarPdf = pdfrxFlutterInitialize;
  Future.wait([carregarTema(), carregarPerfis()]).whenComplete(() => runApp(const AppFinancas()));
}

class AppFinancas extends StatelessWidget {
  const AppFinancas({super.key});
  @override
  Widget build(BuildContext context) {
    ThemeData tema(Brightness b) => temaDoApp(b);
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: temaApp,
      builder: (_, modo, _) => MaterialApp(
        title: 'Minhas Finanças',
        debugShowCheckedModeBanner: false,
        // calendários e botões do sistema em português
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: tema(Brightness.light),
        darkTheme: tema(Brightness.dark),
        themeMode: modo,
        builder: limitarLetra,
        home: const PortaoBloqueio(filho: Carregar()),
      ),
    );
  }
}

/// Abre o banco (criptografado) e mostra o app.
class Carregar extends StatelessWidget {
  const Carregar({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Perfil>(
      valueListenable: perfilAtual,
      builder: (_, perfil, _) => FutureBuilder<Banco>(
        key: ValueKey(perfil.arquivo),
        future: Banco.abrir(perfil.arquivo),
        builder: (c, s) {
          if (s.hasError) {
            return Scaffold(body: Center(child: Padding(
                padding: const EdgeInsets.all(24), child: Text('Não consegui abrir os dados: ${s.error}'))));
          }
          if (!s.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
          return Casa(key: ValueKey(perfil.arquivo), estado: Estado(s.data!));
        },
      ),
    );
  }
}

class Casa extends StatefulWidget {
  const Casa({super.key, required this.estado});
  final Estado estado;
  @override
  State<Casa> createState() => _CasaState();
}

class _CasaState extends State<Casa> with WidgetsBindingObserver {
  int get _aba => widget.estado.aba.value;

  void _mudouAba() => setState(() {});

  @override
  void dispose() {
    widget.estado.aba.removeListener(_mudouAba);
    widget.estado.sinc.parar();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) widget.estado.sinc.agora(); // traz o que mudou no computador
  }

  @override
  void initState() {
    super.initState();
    widget.estado.aba.addListener(_mudouAba);
    WidgetsBinding.instance.addObserver(this);
    widget.estado.sinc.iniciar();
    widget.estado.banco.ultimoMesComDados().then((u) {
      final h = DateTime.now();
      if (u != null && (u.$1 * 12 + u.$2) < (h.year * 12 + h.month)) widget.estado.irPara(u.$1, u.$2);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final e = widget.estado;
      // escolhas das boas-vindas (onde guardar; trazer dados de uma cópia)
      if (await aplicarEscolhaInicial(e.banco) && mounted) {
        await Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: const TelaCopia())));
      }
      if (mounted) mostrarTourSePreciso(context, e.banco);
    });
  }

  /// Menu de baixo: cada lugar com a sua cor (a mesma dos quadros), e o aberto num fundo cheio dela.
  Widget _barraDeBaixo(BuildContext context, void Function(int) irPara) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    Color tom(Color c) => escuro ? Color.lerp(c, Colors.white, .4)! : c;
    const lugares = [
      (Icons.home, 'Início', Color(0xFF257DE0)),
      (Icons.receipt_long, 'Lançamentos', Color(0xFF00897B)),
      (Icons.flag, 'Planejar', Color(0xFFD4591F)),
      (Icons.bar_chart, 'Gráficos', Color(0xFF6A4CE2)),
      (Icons.settings, 'Ajustes', Color(0xFFC2407A)),
    ];
    final aberta = lugares[_aba].$3;
    return NavigationBar(
      selectedIndex: _aba,
      onDestinationSelected: irPara,
      indicatorColor: aberta,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontSize: 10,
          letterSpacing: -0.1,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
          color: s.contains(WidgetState.selected) ? tom(aberta) : null)),
      destinations: [
        for (final (icone, nome, cor) in lugares)
          NavigationDestination(
              icon: Icon(icone, color: tom(cor)), selectedIcon: Icon(icone, color: Colors.white), label: nome),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final telas = [const TelaResumo(), const TelaLancamentos(), const TelaPlanejar(), const TelaGraficosAvisos(), const TelaMais()];
    return EstadoScope(
      estado: widget.estado,
      child: Builder(builder: (context) {
        if (noComputador && MediaQuery.sizeOf(context).width >= 900) return CasaComputador(estado: widget.estado);
        final e = EstadoScope.of(context);
        final larga = telaLarga(context);
        void irPara(int i) => widget.estado.aba.value = i;
        // com letra grande, só o "+" redondo: o botão largo cobria o fim das linhas da lista
        final letraGrande = MediaQuery.textScalerOf(context).scale(10) > 11.5;
        final botaoAdicionar = letraGrande
            ? FloatingActionButton(
                heroTag: 'novo', tooltip: 'Adicionar', onPressed: () => _adicionar(context, e), child: const Icon(Icons.add))
            : FloatingActionButton.extended(
                heroTag: 'novo',
                onPressed: () => _adicionar(context, e),
                icon: const Icon(Icons.add),
                label: const Text('Adicionar'),
              );
        return Scaffold(
          appBar: _aba <= 3
              ? AppBar(
                  centerTitle: true,
                  leading: IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Mês anterior',
                      onPressed: () => e.mudarMes(-1)),
                  title: GestureDetector(
                    onTap: () => escolherMes(context, e),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(mesAno(e.ano, e.mes))),
                  ),
                  actions: [
                    IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Próximo mês',
                        onPressed: () => e.mudarMes(1)),
                  ],
                )
              : AppBar(title: Text(perfis.length > 1 ? 'Ajustes · ${perfilAtual.value.nome}' : 'Ajustes e ajuda')),
          // tablet: menu na lateral e conteúdo numa largura boa de ler
          body: larga
              ? Row(children: [
                  MediaQuery.withNoTextScaling(child: NavigationRail(
                    selectedIndex: _aba,
                    onDestinationSelected: irPara,
                    labelType: NavigationRailLabelType.all,
                    groupAlignment: -0.9,
                    destinations: const [
                      NavigationRailDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home),
                          label: Text('Início')),
                      NavigationRailDestination(icon: Icon(Icons.receipt_long_outlined),
                          selectedIcon: Icon(Icons.receipt_long), label: Text('Lançamentos')),
                      NavigationRailDestination(icon: Icon(Icons.flag_outlined), selectedIcon: Icon(Icons.flag),
                          label: Text('Planejar')),
                      NavigationRailDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart),
                          label: Text('Gráficos')),
                      NavigationRailDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings),
                          label: Text('Ajustes')),
                    ],
                  )),
                  const VerticalDivider(width: 1),
                  Expanded(child: Legivel(largura: _aba == 0 ? 1200 : larguraLegivel, child: telas[_aba])),
                ])
              : telas[_aba],
          floatingActionButton: _aba <= 1 ? botaoAdicionar : null,
          // a barra de baixo não cresce com a letra do sistema: com letra grande os nomes quebravam
          bottomNavigationBar: larga ? null : MediaQuery.withNoTextScaling(child: _barraDeBaixo(context, irPara)),
        );
      }),
    );
  }

  /// Botão "Adicionar": lançamento à mão ou importar o arquivo do banco.
  Future<void> _adicionar(BuildContext context, Estado e) async {
    final o = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (c) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.edit_outlined)),
                  title: const Text('Novo lançamento'),
                  subtitle: const Text('Anotar um gasto ou uma entrada'),
                  onTap: () => Navigator.pop(c, 'novo'),
                ),
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.upload_file)),
                  title: const Text('Importar extrato ou fatura'),
                  subtitle: const Text('Arquivo OFX, CSV ou PDF do banco'),
                  onTap: () => Navigator.pop(c, 'importar'),
                ),
                const SizedBox(height: 12),
              ]),
            ));
    if (!context.mounted) return;
    if (o == 'novo') {
      await abrirEditor(context, e);
    } else if (o == 'importar') {
      await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => EstadoScope(estado: e, child: TelaImportar(estado: e))));
    }
  }
}

/// As mesmas cores do programa do computador (.streamlit/config.toml): azul forte e fundos claro e escuro.
ColorScheme _coresDoPc(Brightness b) {
  final claro = b == Brightness.light;
  Color cor(int c, int e) => Color(claro ? c : e);
  return ColorScheme.fromSeed(seedColor: corPrincipal, brightness: b).copyWith(
    primary: corPrincipal,
    onPrimary: Colors.white,
    secondaryContainer: cor(0xFFCFE3FA, 0xFF1D4A80),
    onSecondaryContainer: cor(0xFF0B3A6E, 0xFFEAF3FF),
    surface: cor(0xFFF6F8FB, 0xFF0F141B),
    onSurface: cor(0xFF1D2633, 0xFFE8EDF3),
    surfaceContainerLowest: cor(0xFFFFFFFF, 0xFF0B0F15),
    surfaceContainerLow: cor(0xFFFFFFFF, 0xFF141B24),
    surfaceContainer: cor(0xFFFFFFFF, 0xFF19212C),
    surfaceContainerHigh: cor(0xFFEAF0F7, 0xFF19212C),
    surfaceContainerHighest: cor(0xFFE2EAF4, 0xFF222C3A),
    outlineVariant: cor(0xFFD5DDE8, 0xFF2A3543),
  );
}

final _segmentos = SegmentedButtonThemeData(
  style: ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? corPrincipal : null),
    foregroundColor:
        WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
  ),
);

/// Tema do app. A barra de baixo usa letra um pouco menor para "Lançamentos" caber com letra grande.
ThemeData temaDoApp(Brightness b, {String? fonte, List<String>? reserva}) {
  final tema = _temaBase(b, fonte, reserva);
  return noComputador ? _comBordas(tema) : _doCelular(tema);
}

/// Celular: os mesmos cantos, bordas, margens e altura de botão em todas as telas.
ThemeData _doCelular(ThemeData t) {
  final cores = t.colorScheme;
  final borda = BorderSide(color: cores.outlineVariant);
  final botao = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))));
  return t.copyWith(
    filledButtonTheme: FilledButtonThemeData(style: botao),
    outlinedButtonTheme: OutlinedButtonThemeData(style: botao.copyWith(side: WidgetStatePropertyAll(borda))),
    segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
            shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            side: WidgetStatePropertyAll(borda))),
    cardTheme: t.cardTheme.copyWith(
        elevation: 0,
        color: cores.surfaceContainer,
        margin: const EdgeInsets.symmetric(vertical: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: borda)),
    chipTheme: t.chipTheme.copyWith(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
  );
}

/// Cantos pouco arredondados e bordas à vista, como no programa do computador.
ThemeData _comBordas(ThemeData t) {
  final cores = t.colorScheme;
  final borda = BorderSide(color: cores.outlineVariant);
  final canto = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  final forma = WidgetStatePropertyAll<OutlinedBorder>(canto);
  return t.copyWith(
    filledButtonTheme: FilledButtonThemeData(style: ButtonStyle(shape: forma)),
    textButtonTheme: TextButtonThemeData(style: ButtonStyle(shape: forma)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
            shape: forma,
            side: WidgetStatePropertyAll(borda),
            foregroundColor: WidgetStateProperty.resolveWith(
                (s) => s.contains(WidgetState.disabled) ? cores.onSurface.withValues(alpha: .4) : cores.onSurface))),
    segmentedButtonTheme: SegmentedButtonThemeData(
        style: _segmentos.style!.copyWith(shape: forma, side: WidgetStatePropertyAll(borda))),
    chipTheme: t.chipTheme.copyWith(shape: canto, side: borda),
    cardTheme: t.cardTheme.copyWith(
        elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: borda)),
  );
}

ThemeData _temaBase(Brightness b, String? fonte, List<String>? reserva) => ThemeData(
      colorScheme: _coresDoPc(b),
      // celular: barra de cima azul e botão da aba aberta pintado
      appBarTheme: noComputador ? null : AppBarTheme(
          centerTitle: true,
          backgroundColor: b == Brightness.light ? corPrincipal : const Color(0xFF1D4A80),
          foregroundColor: Colors.white,
          scrolledUnderElevation: 0),
      useMaterial3: true,
      visualDensity: noComputador ? VisualDensity.compact : null,
      // no celular as janelas usam quase a largura toda: com letra grande os botões de escolha cortavam
      dialogTheme: noComputador
          ? null
          : const DialogThemeData(insetPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 24)),
      fontFamily: fonte ?? (noComputador ? 'SourceSans' : null),
      fontFamilyFallback: reserva ?? (noComputador ? const ['Segoe UI Emoji'] : null),
      navigationBarTheme: NavigationBarThemeData(
          indicatorColor: noComputador ? null : corPrincipal,
          iconTheme: noComputador ? null : WidgetStateProperty.resolveWith((s) => IconThemeData(
              color: s.contains(WidgetState.selected) ? Colors.white
                  : b == Brightness.light ? const Color(0xFF4A5A70) : const Color(0xFFB7C3D3))),
          labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 10, letterSpacing: -0.1, fontWeight: FontWeight.w600))),
    );
