// Lê a primeira aba de uma planilha do Excel (.xlsx) como linhas de texto, para o mesmo leitor do CSV.
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

List<List<String>> lerXlsx(Uint8List bytes) {
  const erro = FormatException('Não consegui abrir esta planilha. Salve como .xlsx ou CSV e tente de novo.');
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw erro;
  }
  XmlDocument? xml(String nome) {
    final a = zip.findFile(nome);
    return a == null ? null : XmlDocument.parse(utf8.decode(a.content));
  }

  Iterable<XmlElement> todos(XmlNode? n, String tag) =>
      n?.descendants.whereType<XmlElement>().where((e) => e.name.local == tag) ?? const [];
  String texto(XmlElement e) => todos(e, 't').map((t) => t.innerText).join();

  final textos = [for (final si in todos(xml('xl/sharedStrings.xml'), 'si')) texto(si)];

  // quais estilos são de data: o Excel guarda a data como um número de dias
  final estilos = xml('xl/styles.xml');
  final proprios = {
    for (final f in todos(estilos, 'numFmt'))
      int.parse(f.getAttribute('numFmtId')!):
          RegExp(r'[dy]', caseSensitive: false).hasMatch(f.getAttribute('formatCode')!.replaceAll(RegExp(r'"[^"]*"|\[[^\]]*\]'), ''))
  };
  final celulas = todos(estilos, 'cellXfs').firstOrNull;
  final datas = [
    for (final x in todos(celulas, 'xf'))
      () {
        final id = int.parse(x.getAttribute('numFmtId') ?? '0');
        return (id >= 14 && id <= 17) || id == 22 || (proprios[id] ?? false);
      }()
  ];

  // a primeira aba na ordem da pasta de trabalho
  var caminho = 'xl/worksheets/sheet1.xml';
  final aba = todos(xml('xl/workbook.xml'), 'sheet').firstOrNull;
  final id = aba?.attributes.where((a) => a.name.local == 'id').firstOrNull?.value;
  for (final r in todos(xml('xl/_rels/workbook.xml.rels'), 'Relationship')) {
    if (r.getAttribute('Id') == id) {
      final alvo = r.getAttribute('Target')!;
      caminho = alvo.startsWith('/') ? alvo.substring(1) : 'xl/$alvo';
    }
  }
  final folha = xml(caminho);
  if (folha == null) throw erro;

  String valor(XmlElement c) {
    final tipo = c.getAttribute('t');
    if (tipo == 'inlineStr') return texto(c).trim();
    final v = todos(c, 'v').firstOrNull?.innerText ?? '';
    if (v.isEmpty) return '';
    if (tipo == 's') return textos[int.parse(v)].trim();
    if (tipo == 'str' || tipo == 'e' || tipo == 'b') return v.trim();
    final n = double.tryParse(v);
    if (n == null) return v.trim();
    final estilo = int.parse(c.getAttribute('s') ?? '0');
    if (estilo < datas.length && datas[estilo]) {
      final d = DateTime.utc(1899, 12, 30).add(Duration(days: n.floor()));
      return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    }
    return n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toStringAsFixed(2);
  }

  final linhas = <List<String>>[];
  for (final row in todos(folha, 'row')) {
    final linha = <String>[];
    for (final c in todos(row, 'c')) {
      // a letra da coluna diz a posição: células vazias não vêm no arquivo
      final letras = RegExp(r'^[A-Z]+').stringMatch(c.getAttribute('r') ?? '');
      var col = linha.length;
      if (letras != null) col = letras.codeUnits.fold(0, (a, u) => a * 26 + u - 64) - 1;
      while (linha.length < col) {
        linha.add('');
      }
      linha.add(valor(c));
    }
    if (linha.any((x) => x.isNotEmpty)) linhas.add(linha);
  }
  return linhas;
}
