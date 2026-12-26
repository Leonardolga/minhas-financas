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
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(t,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary)),
        );
    Widget item(IconData icone, String titulo, String? sub, VoidCallback aoTocar) => ListTile(
          leading: Icon(icone),
          title: Text(titulo),
          subtitle: sub == null ? null : Text(sub),
          trailing: const Icon(Icons.chevron_right),
          onTap: aoTocar,
        );
    return ListView(padding: const EdgeInsets.only(bottom: 88), children: montar(e, abrir, grupo, item));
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
