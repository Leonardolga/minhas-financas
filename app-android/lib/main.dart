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
                    onTap: () => _escolherMes(context, e),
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
          bottomNavigationBar: larga ? null : MediaQuery.withNoTextScaling(child: NavigationBar(
            selectedIndex: _aba,
            onDestinationSelected: irPara,
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Início'),
              NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long),
                  label: 'Lançamentos'),
              NavigationDestination(icon: Icon(Icons.flag_outlined), selectedIcon: Icon(Icons.flag), label: 'Planejar'),
              NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart),
                  label: 'Gráficos'),
              NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings),
                  label: 'Ajustes'),
            ],
          )),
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

  Future<void> _escolherMes(BuildContext context, Estado e) async {
    var ano = e.ano;
    await showModalBottomSheet(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(onPressed: () => set(() => ano--), icon: const Icon(Icons.chevron_left)),
                Text('$ano', style: Theme.of(c).textTheme.titleLarge),
                IconButton(onPressed: () => set(() => ano++), icon: const Icon(Icons.chevron_right)),
              ]),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                childAspectRatio: 1.6,
                children: [
                  for (var m = 1; m <= 12; m++)
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: (ano == e.ano && m == e.mes)
                          ? FilledButton(
                              style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                              onPressed: () => Navigator.pop(c),
                              child: _Mes(meses[m - 1]))
                          : OutlinedButton(
                              onPressed: () {
                                e.irPara(ano, m);
                                Navigator.pop(c);
                              },
                              style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                              child: _Mes(meses[m - 1])),
                    ),
                ],
              ),
            ]),
          ),
        );
      }),
    );
  }
}

/// "Jan", "Fev"... sempre inteiro dentro do botão, mesmo com letra grande.
class _Mes extends StatelessWidget {
  const _Mes(this.nome);
  final String nome;
  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(nome.substring(0, 3), maxLines: 1));
}

/// Tema do app. A barra de baixo usa letra um pouco menor para "Lançamentos" caber com letra grande.
ThemeData temaDoApp(Brightness b, {String? fonte, List<String>? reserva}) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: corPrincipal, brightness: b),
      useMaterial3: true,
      fontFamily: fonte,
      fontFamilyFallback: reserva,
      navigationBarTheme: const NavigationBarThemeData(
          labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 10, letterSpacing: -0.1, fontWeight: FontWeight.w500))),
    );
