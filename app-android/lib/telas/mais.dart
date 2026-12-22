import 'package:material_ui/material_ui.dart';

import '../estado.dart';
import '../perfis.dart';
import 'ajuda.dart';
import 'ajustes.dart';
import 'analises.dart';
import 'cartao.dart';
import 'copia.dart';
import 'categorias.dart';
import 'contas.dart';
import 'graficos.dart';
import 'importar.dart';
import 'perfis.dart';
import 'pix.dart';

class TelaMais extends StatelessWidget {
  const TelaMais({super.key});
  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    void abrir(Widget tela, String titulo) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => EstadoScope(
            estado: e,
            child: titulo.isEmpty ? tela : Scaffold(appBar: AppBar(title: Text(titulo)), body: tela))));
    return ListView(children: [
      ListTile(
          leading: const Icon(Icons.upload_file),
          title: const Text('Importar extrato ou fatura'),
          subtitle: const Text('OFX, CSV ou PDF'),
          onTap: () => abrir(TelaImportar(estado: e), '')),
      ListTile(
          leading: const Icon(Icons.insights),
          title: const Text('Análises e relatório PDF'),
          subtitle: const Text('Previsão, fora do normal, onde economizar, parcelas'),
          onTap: () => abrir(const TelaAnalises(), '')),
      ListTile(
          leading: const Icon(Icons.bar_chart),
          title: const Text('Gráficos'),
          subtitle: const Text('Mês a mês, ano a ano, ritmo do mês, mapa de calor'),
          onTap: () => abrir(const TelaGraficos(), '')),
      ListTile(
          leading: const Icon(Icons.people_outline),
          title: const Text('PIX por pessoa'),
          onTap: () => abrir(const TelaPix(), '')),
      ListTile(
          leading: const Icon(Icons.account_balance_outlined),
          title: const Text('Contas'),
          subtitle: const Text('Bancos, titular e transferências entre suas contas'),
          onTap: () => abrir(const TelaContas(), '')),
      ListTile(
          leading: const Icon(Icons.credit_card),
          title: const Text('Cartão de crédito'),
          subtitle: const Text('Faturas importadas e a categoria de cada compra'),
          onTap: () => abrir(const TelaCartao(), '')),
      ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: const Text('Cópia de segurança'),
          subtitle: const Text('Guardar no seu Google Drive, criptografada'),
          onTap: () => abrir(const TelaCopia(), '')),
      ListTile(
          leading: const Icon(Icons.sell_outlined),
          title: const Text('Categorias e regras'),
          onTap: () => abrir(const TelaCategorias(), 'Categorias')),
      ListTile(
          leading: const Icon(Icons.share_outlined),
          title: const Text('Compartilhar minhas regras'),
          subtitle: const Text('Lojas que você ensinou, sem valores nem nomes'),
          onTap: () => abrir(const TelaCompartilharRegras(), '')),
      ListTile(
          leading: const Icon(Icons.group_outlined),
          title: const Text('Perfis'),
          subtitle: Text('Aberto: ${perfilAtual.value.nome}'),
          onTap: () => abrir(const TelaPerfis(), '')),
      ListTile(
          leading: const Icon(Icons.help_outline),
          title: const Text('Ajuda'),
          subtitle: const Text('Perguntas frequentes e tour'),
          onTap: () => abrir(const TelaAjuda(), '')),
      ListTile(
          leading: const Icon(Icons.settings_outlined),
          title: const Text('Ajustes'),
          subtitle: const Text('PIN e digital'),
          onTap: () => abrir(const TelaAjustes(), 'Ajustes')),
    ]);
  }
}
