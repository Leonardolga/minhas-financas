// Cores com significado (entrou, saiu, alerta), com um tom para o tema claro e outro para o escuro,
// para continuarem legíveis no fundo escuro.
import 'plataforma.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

bool _escuro(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

Color corEntrada(BuildContext c) => _escuro(c) ? const Color(0xFF5CC98B) : const Color(0xFF1F8A4C);
Color corSaida(BuildContext c) => _escuro(c) ? const Color(0xFFF0915F) : const Color(0xFFD4591F);
Color corAlerta(BuildContext c) => _escuro(c) ? const Color(0xFFFF8A80) : const Color(0xFFC62828);
Color corAtencao(BuildContext c) => _escuro(c) ? const Color(0xFFFFB067) : const Color(0xFFE8833A);
Color corOk(BuildContext c) => _escuro(c) ? const Color(0xFF5CC98B) : const Color(0xFF2E9E6B);

/// Tema escolhido em Ajustes: igual ao celular, claro ou escuro.
final temaApp = ValueNotifier<ThemeMode>(ThemeMode.system);
const _cofre = FlutterSecureStorage();

Future<void> carregarTema() async {
  try {
    final v = await _cofre.read(key: 'tema');
    temaApp.value = ThemeMode.values.firstWhere((m) => m.name == v, orElse: () => ThemeMode.system);
  } catch (_) {}
}

Future<void> definirTema(ThemeMode m) async {
  temaApp.value = m;
  await _cofre.write(key: 'tema', value: m.name);
}

/// Letra grande do celular: respeita até 1,3x (acima disso as telas não cabem).
Widget limitarLetra(BuildContext c, Widget? filho) => ampliarNoComputador(
    c, MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: filho ?? const SizedBox.shrink()));

/// No computador, aumenta tudo junto (letras, botões, quadros e janelas) conforme a largura da janela:
/// até 1366 fica como é; em tela grande chega a 1,4 vez.
double ampliacao(double largura) => (largura / 1366).clamp(1.0, 1.4);

Widget ampliarNoComputador(BuildContext c, Widget filho) {
  if (!noComputador) return filho;
  final dados = MediaQuery.of(c);
  final vezes = ampliacao(dados.size.width);
  if (vezes <= 1) return filho;
  final tamanho = dados.size / vezes;
  return FittedBox(
    fit: BoxFit.fill,
    child: SizedBox.fromSize(
      size: tamanho,
      child: MediaQuery(
          data: dados.copyWith(size: tamanho, devicePixelRatio: dados.devicePixelRatio * vezes), child: filho),
    ),
  );
}
