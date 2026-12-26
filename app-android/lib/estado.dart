import 'package:material_ui/material_ui.dart';

import 'banco.dart';
import 'drive.dart';

/// Mês escolhido (o mesmo em todas as telas) e aviso para as telas recarregarem quando algo muda.
class Estado extends ChangeNotifier {
  Estado(this.banco) {
    final h = DateTime.now();
    ano = h.year;
    mes = h.month;
  }
  final Banco banco;
  late final sinc = SincroniaAutomatica(this); // Google Drive
  late int ano, mes;
  int? contaId; // filtro "Conta" (null = todas)
  final aba = ValueNotifier<int>(0); // aba de baixo aberta (Início, Lançamentos, Planejar, Gráficos, Ajustes)

  /// Categoria que a tela de Lançamentos deve mostrar ao abrir (o "Ver" do Início no computador).
  String? categoriaPedida;

  /// Aba que a página Gráficos do computador deve abrir (o "Ver a fatura" e o "Ver as contas" do Início).
  int? abaGraficos;
  int? abaCategorias; // sub-aba a abrir em Ajustes › Categorias

  /// Lançamentos mostrando só os que ficaram em "Outras" (sem categoria).
  final soSemCategoria = ValueNotifier<bool>(false);

  /// Abre a aba Lançamentos já filtrada nos sem categoria.
  void verSemCategoria() {
    soSemCategoria.value = true;
    aba.value = 1;
  }

  void filtrarConta(int? id) {
    contaId = id;
    notifyListeners();
  }

  void mudarMes(int passo) {
    final d = DateTime(ano, mes + passo, 1);
    ano = d.year;
    mes = d.month;
    notifyListeners();
  }

  void irPara(int a, int m) {
    ano = a;
    mes = m;
    notifyListeners();
  }

  void mudou() {
    banco.carregarNomes().whenComplete(notifyListeners);
  }
}

class EstadoScope extends InheritedNotifier<Estado> {
  const EstadoScope({super.key, required Estado estado, required super.child}) : super(notifier: estado);
  static Estado of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<EstadoScope>()!.notifier!;
  static Estado? maybeOf(BuildContext c) => c.getInheritedWidgetOfExactType<EstadoScope>()?.notifier;
}
