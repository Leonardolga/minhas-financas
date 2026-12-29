import '../plataforma.dart';
import 'package:material_ui/material_ui.dart';
import 'comum.dart';

import '../estado.dart';
import '../perfis.dart';
import 'ajuda.dart';
import 'ajustes.dart';
import 'analises.dart';
import 'cartao.dart';
import 'copia.dart';
import 'categorias.dart';
import 'contas.dart';
import 'contas_bancarias.dart';
import 'graficos.dart';
import 'importar.dart';
import 'nomes.dart';
import 'perfis.dart';
import 'pix.dart';
import 'pendentes.dart';
import 'sincronizar.dart';

/// Lista de atalhos com grupos, usada em "Gráficos" e em "Ajustes".
class _Atalhos extends StatelessWidget {
  const _Atalhos(this.montar);
  final List<Widget> Function(Estado e, void Function(Widget, String) abrir, Widget Function(String) grupo,
      Widget Function(IconData, String, String?, VoidCallback) item) montar;
  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    void abrir(Widget tela, String titulo) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => EstadoScope(
            estado: e,
            child: titulo.isEmpty ? tela : Scaffold(appBar: AppBar(title: Text(titulo)), body: Legivel(child: tela)))));
    Widget grupo(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(t,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary)),
        );
    // um quadrado colorido para cada atalho, dois por linha: o menu cabe numa tela só
    Widget item(IconData icone, String titulo, String? sub, VoidCallback aoTocar) =>
        _Quadro(icone, _curtos[icone] ?? titulo, _coresDosAtalhos[icone] ?? Theme.of(context).colorScheme.primary, aoTocar);
    final linhas = <Widget>[];
    final par = <Widget>[];
    void fechar() {
      if (par.isEmpty) return;
      linhas.add(Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: i < par.length ? par[i] : const SizedBox()),
          ],
        ])),
      ));
      par.clear();
    }

    for (final w in montar(e, abrir, grupo, item)) {
      if (w is _Quadro) {
        par.add(w);
        if (par.length == 3) fechar();
      } else {
        fechar();
        linhas.add(w);
      }
    }
    fechar();
    return ListView(padding: const EdgeInsets.only(top: 6, bottom: 8), children: linhas);
  }
}

final _coresDosAtalhos = <IconData, Color>{
  Icons.bar_chart: Color(0xFF257DE0),
  Icons.insights: Color(0xFFD4591F),
  Icons.account_balance: Color(0xFF00897B),
  Icons.credit_card: Color(0xFF6A4CE2),
  Icons.people_outline: Color(0xFFC2407A),
  Icons.upload_file: Color(0xFF257DE0),
  Icons.sync: Color(0xFF00897B),
  Icons.label_outline: Color(0xFFD4591F),
  Icons.account_balance_outlined: Color(0xFF00897B),
  Icons.sell_outlined: Color(0xFF6A4CE2),
  Icons.join_inner: Color(0xFFC2407A),
  Icons.share_outlined: Color(0xFF1F8A4C),
  Icons.cloud_outlined: Color(0xFF257DE0),
  Icons.group_outlined: Color(0xFF6A4CE2),
  Icons.lock_outline: Color(0xFF546E7A),
  Icons.help_outline: Color(0xFFB07D00),
};

final _curtos = <IconData, String>{
  Icons.insights: 'Avisos\ne PDF',
  Icons.people_outline: 'PIX',
  Icons.upload_file: 'Importar',
  Icons.sync: 'Sincronizar',
  Icons.bar_chart: 'Gráficos',
  Icons.account_balance: 'Contas\nbancárias',
  Icons.credit_card: 'Cartão de\ncrédito',
  Icons.label_outline: 'Pendentes',
  Icons.sell_outlined: 'Categorias',
  Icons.join_inner: 'Nomes',
  Icons.share_outlined: 'Exportar',
  Icons.cloud_outlined: 'Cópia',
  Icons.lock_outline: 'Aparência',
};

class _Quadro extends StatelessWidget {
  const _Quadro(this.icone, this.titulo, this.cor, this.aoTocar);
  final IconData icone;
  final String titulo;
  final Color cor;
  final VoidCallback aoTocar;
  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Color.alphaBlend(cor.withValues(alpha: escuro ? .28 : .13), Theme.of(context).colorScheme.surfaceContainer),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: aoTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            CircleAvatar(radius: 17, backgroundColor: cor, child: Icon(icone, color: Colors.white)),
            const SizedBox(height: 4),
            // palavra comprida diminui um pouco em vez de quebrar no meio
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(titulo, textAlign: TextAlign.center, softWrap: false,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(height: 1.15)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Aba "Gráficos": tudo o que serve para entender os gastos.
class TelaGraficosAvisos extends StatelessWidget {
  const TelaGraficosAvisos({super.key});
  @override
  Widget build(BuildContext context) => _Atalhos((e, abrir, grupo, item) => [
        item(Icons.bar_chart, 'Gráficos', 'Mês a mês, ano a ano, ritmo, mapa de calor',
            () => abrir(const TelaGraficos(), '')),
        item(Icons.insights, 'Avisos, previsão e relatório PDF', 'Cobranças para conferir, o que falta pagar, onde economizar',
            () => abrir(const TelaAnalises(), '')),
        item(Icons.account_balance, 'Contas bancárias', 'Cada conta separada e todas lado a lado',
            () => abrir(const TelaContasBancarias(), '')),
        item(Icons.credit_card, 'Cartão de crédito', 'Faturas importadas e a categoria de cada compra',
            () => abrir(const TelaCartao(), '')),
        item(Icons.people_outline, 'PIX por pessoa', 'Quanto enviou e recebeu de cada um', () => abrir(const TelaPix(), '')),
      ]);
}

/// Aba "Ajustes": organizar e cuidar do app.
class TelaMais extends StatelessWidget {
  const TelaMais({super.key});
  @override
  Widget build(BuildContext context) => _Atalhos((e, abrir, grupo, item) => [
      grupo('Trazer dados'),
      item(Icons.upload_file, 'Importar extrato ou fatura', 'OFX, CSV ou PDF do banco',
          () => abrir(TelaImportar(estado: e), '')),
      if (!noComputador) item(Icons.sync, 'Sincronizar com o computador', 'Sozinho, pelo seu Google Drive',
          () => abrir(const TelaSincronizar(), '')),
      grupo('Organizar'),
      item(Icons.label_outline, 'Categorizar pendentes', 'O que ficou sem categoria, um grupo de cada vez',
          () => abrir(const TelaPendentes(), '')),
      item(Icons.account_balance_outlined, 'Contas', 'Bancos, titular e transferências entre contas',
          () => abrir(const TelaContas(), '')),
      item(Icons.sell_outlined, 'Categorias e regras', null, () => abrir(const TelaCategorias(), 'Categorias')),
      item(Icons.join_inner, 'Nomes parecidos', 'A mesma empresa escrita de jeitos diferentes',
          () => abrir(const TelaNomes(), '')),
      item(Icons.share_outlined, 'Exportar / importar categorias', 'Salvar as lojas que você ensinou ou usar as de um arquivo',
          () => abrir(const TelaCompartilharRegras(), '')),
      grupo('App'),
      item(Icons.cloud_outlined, 'Cópia de segurança', noComputador
          ? 'Criptografada; trazer dados do programa atual'
          : 'Google Drive, criptografada; trazer dados do computador',
          () => abrir(const TelaCopia(), '')),
      item(Icons.group_outlined, 'Perfis', 'Aberto: ${perfilAtual.value.nome}', () => abrir(const TelaPerfis(), '')),
      item(Icons.lock_outline, 'Aparência e PIN', 'Tema, PIN e digital', () => abrir(const TelaAjustes(), 'Aparência e PIN')),
      item(Icons.help_outline, 'Ajuda', 'Perguntas frequentes e tour', () => abrir(const TelaAjuda(), '')),
      ]);
}
