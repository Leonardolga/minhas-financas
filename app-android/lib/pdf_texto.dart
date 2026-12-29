// Texto de PDF com posição de cada letra, para ler faturas e extratos. Monta as linhas do mesmo
// jeito que o app do computador (pdfplumber): letras na mesma altura (±3 pt) formam uma linha e um
// espaço entra quando a distância entre duas letras passa de 3 pt.
import 'dart:typed_data';

import 'package:pdfrx_engine/pdfrx_engine.dart';

class Letra {
  final String c;
  final double x0, x1, top, bottom;
  bool espacoDepois; // o PDF tem um espaço logo depois desta letra
  Letra(this.c, this.x0, this.x1, this.top, this.bottom, [this.espacoDepois = false]);
}

class PaginaPdf {
  final double largura, altura;
  final List<Letra> letras;
  /// Texto na ordem em que o pdfium lê (com as quebras de linha dele). No extrato do Banco do Brasil
  /// é o jeito certo: lá as linhas montadas pela posição das letras se misturam.
  final String bruto;
  const PaginaPdf(this.largura, this.altura, this.letras, [this.bruto = '']);

  /// Texto da faixa [x0, x1) da página (a página inteira se não informar).
  /// [porTopo]: linhas pelo topo das letras (±3 pt), como o pdfplumber. Serve para tabelas em que o texto
  /// de uma célula fica em duas linhas apertadas ao lado de uma linha só (extrato do Banco do Brasil).
  String texto({double x0 = 0, double? x1, bool porTopo = false}) {
    final fim = x1 ?? largura;
    return montarTexto(letras.where((l) {
      final meio = (l.x0 + l.x1) / 2;
      return meio >= x0 && meio < fim;
    }).toList(), porTopo: porTopo);
  }

  /// Palavras (texto e posição), para achar colunas.
  List<Letra> palavras() {
    final r = <Letra>[];
    for (final linha in _linhas(letras)) {
      Letra? atual;
      for (final l in linha) {
        if (atual != null && l.x0 - atual.x1 <= 3 && !atual.espacoDepois) {
          atual = Letra(atual.c + l.c, atual.x0, l.x1, atual.top, atual.bottom, l.espacoDepois);
        } else {
          if (atual != null) r.add(atual);
          atual = l;
        }
      }
      if (atual != null) r.add(atual);
    }
    return r;
  }
}

/// Agrupa as letras em linhas. As caixas das letras são justas (vírgula e hífen ficam mais baixos ou
/// mais altos que as letras), então uma letra entra na linha quando sua caixa sobrepõe a faixa da linha.
List<List<Letra>> _linhas(List<Letra> letras) {
  double meio(Letra l) => (l.top + l.bottom) / 2;
  final ordem = [...letras]..sort((a, b) => meio(a).compareTo(meio(b)));
  final linhas = <List<Letra>>[];
  double topo = 0, base = -1e9;
  for (final l in ordem) {
    if (linhas.isEmpty || l.top >= base - 0.3) {
      linhas.add([l]);
      topo = l.top;
      base = l.bottom;
    } else {
      linhas.last.add(l);
      if (l.top < topo) topo = l.top;
      if (l.bottom > base) base = l.bottom;
    }
  }
  for (final linha in linhas) {
    linha.sort((a, b) => a.x0.compareTo(b.x0));
  }
  return linhas;
}

/// Linhas pelo topo das letras: uma letra entra na linha se o topo dela está a até 3 pt do topo da anterior.
List<List<Letra>> _linhasPorTopo(List<Letra> letras) {
  final ordem = [...letras]..sort((a, b) => a.top.compareTo(b.top));
  final linhas = <List<Letra>>[];
  double ultimo = -1e9;
  for (final l in ordem) {
    if (linhas.isEmpty || l.top - ultimo > 3) {
      linhas.add([l]);
    } else {
      linhas.last.add(l);
    }
    ultimo = l.top;
  }
  for (final linha in linhas) {
    linha.sort((a, b) => a.x0.compareTo(b.x0));
  }
  return linhas;
}

/// O pdfium devolve o hífen de alguns extratos como caractere de controle: sem isto a mesma compra ganhava
/// outro nome e entrava de novo.
String _hifen(String s) => s.replaceAll('\u0002', '-').replaceAll('\u00ad', '-');

String montarTexto(List<Letra> letras, {bool porTopo = false}) {
  final saida = <String>[];
  for (final linha in porTopo ? _linhasPorTopo(letras) : _linhas(letras)) {
    final b = StringBuffer();
    Letra? ant;
    for (final l in linha) {
      if (ant != null && (l.x0 - ant.x1 > 3 || (ant.espacoDepois && l.x0 >= ant.x1 - 0.5))) b.write(' ');
      b.write(_hifen(l.c));
      ant = l;
    }
    saida.add(b.toString());
  }
  return saida.join('\n');
}

/// No app, main() inicia o pdfium que vem junto (pdfrxFlutterInitialize) e marca isto; nos testes, baixa.
const arquivoEstragado = 'Este arquivo está estragado ou não é do tipo que o nome diz. '
    'Baixe de novo no site ou app do banco e tente outra vez.';

bool pdfIniciado = false;
Future<void> Function() iniciarPdf = pdfrxInitialize;

/// Lê as letras de cada página do PDF.
/// [espacosSemLargura]: extratos do Itaú baixados pelo app do banco trazem TODOS os espaços com largura
/// zero; nesses, uma página sem nenhum espaço com largura conta os de largura zero. Nas faturas não:
/// lá o pdfium inventa espaços de largura zero no meio das palavras.
Future<List<PaginaPdf>> lerPdf(Uint8List bytes, {bool espacosSemLargura = false}) async {
  if (!pdfIniciado) {
    await iniciarPdf();
    pdfIniciado = true;
  }
  final PdfDocument doc;
  try {
    doc = await PdfDocument.openData(bytes);
  } catch (_) {
    throw const FormatException(arquivoEstragado);
  }
  try {
    final paginas = <PaginaPdf>[];
    for (final p in doc.pages) {
      final t = await p.loadText();
      final letras = <Letra>[];
      if (t != null) {
        // há PDFs (extrato do Itaú baixado pelo app do banco) em que TODOS os espaços vêm com largura zero:
        // nesses, os espaços de largura zero são os de verdade
        var algumLargo = !espacosSemLargura;
        for (var i = 0; !algumLargo && i < t.fullText.length && i < t.charRects.length; i++) {
          if (t.fullText[i] == ' ' && t.charRects[i].right - t.charRects[i].left > 0.01) {
            algumLargo = true;
            break;
          }
        }
        for (var i = 0; i < t.fullText.length && i < t.charRects.length; i++) {
          final c = t.fullText[i];
          if (c.trim().isEmpty) {
            // espaço de verdade (quando a página tem espaços com largura, os de largura zero são
            // inventados pelo pdfium e não contam)
            final r = t.charRects[i];
            if (c == ' ' && letras.isNotEmpty && (!algumLargo || r.right - r.left > 0.01)) {
              letras.last.espacoDepois = true;
            }
            continue;
          }
          final r = t.charRects[i];
          letras.add(Letra(c, r.left, r.right, p.height - r.top, p.height - r.bottom));
        }
      }
      paginas.add(PaginaPdf(p.width, p.height, letras, _hifen(t?.fullText ?? '')));
    }
    return paginas;
  } finally {
    await doc.dispose();
  }
}
