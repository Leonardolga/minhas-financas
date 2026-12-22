import 'package:material_ui/material_ui.dart';

import '../estado.dart';
import 'ajustes.dart';
import 'analises.dart';
import 'cartao.dart';
import 'copia.dart';
import 'categorias.dart';
import 'importar.dart';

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
          leading: const Icon(Icons.settings_outlined),
          title: const Text('Ajustes'),
          subtitle: const Text('PIN e digital'),
          onTap: () => abrir(const TelaAjustes(), 'Ajustes')),
    ]);
  }
}
