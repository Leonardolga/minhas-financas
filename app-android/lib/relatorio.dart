// Relatório do mês em PDF (para guardar, imprimir ou mandar para alguém).
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'banco.dart';
import 'formato.dart';
import 'insights.dart';

Future<Uint8List> relatorioDoMes(Banco b, int ano, int mes) async {
  final r = await b.resumo(ano, mes);
  final orc = (await b.orcamento(ano, mes)).where((l) => l.orcado != null).toList();
  final ins = await calcularInsights(b, ano, mes);
  final lancs = await b.lancamentos(ano, mes);
  final azul = PdfColor.fromInt(0xFF257DE0);
  final doc = pw.Document(title: 'Minhas Finanças - ${mesAno(ano, mes)}');
  pw.Widget titulo(String t) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
      child: pw.Text(t, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: azul)));
  pw.Widget kpi(String t, String v) => pw.Expanded(
      child: pw.Container(
          margin: const pw.EdgeInsets.only(right: 8),
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400), borderRadius: pw.BorderRadius.circular(4)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(t, style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
            pw.Text(v, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          ])));
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    build: (c) => [
      pw.Text('Minhas Finanças', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
      pw.Text(mesAno(ano, mes), style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 10),
      pw.Row(children: [
        kpi('Entrou', _brl(r.entradas)),
        kpi('Saiu', _brl(r.saidas)),
        kpi(r.saldo >= 0 ? 'Sobrou' : 'Faltou', _brl(r.saldo.abs())),
        if (ins.previsao != null && !ins.previsao!.semHistorico) kpi('Previsão de gastos', _brl(ins.previsao!.previsto)),
      ]),
      if (r.cartao != 0)
        pw.Padding(
            padding: const pw.EdgeInsets.only(top: 6),
            child: pw.Text('Inclui ${_brl(r.cartao)} da fatura do cartão, separado por categoria.',
                style: const pw.TextStyle(fontSize: 9))),
      titulo('Para onde foi o dinheiro'),
      pw.TableHelper.fromTextArray(
        headers: ['Categoria', 'Valor', '%'],
        data: [
          for (final e in r.saidasPorCategoria.entries)
            [e.key, _brl(e.value), '${(e.value / r.saidas * 100).round()}%']
        ],
        cellAlignments: {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight},
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
        cellStyle: const pw.TextStyle(fontSize: 10),
        border: null,
        headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
      ),
      if (orc.isNotEmpty) ...[
        titulo('Orçamento'),
        pw.TableHelper.fromTextArray(
          headers: ['Categoria', 'Orçado', 'Gasto', 'Situação'],
          data: [
            for (final l in orc)
              [l.categoria.nome, _brl(l.orcado!), _brl(l.gasto),
                l.gasto > l.orcado! ? 'Passou ${_brl(l.gasto - l.orcado!)}' : 'Sobra ${_brl(l.orcado! - l.gasto)}']
          ],
          cellAlignments: {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight},
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 10),
          border: null,
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
        ),
      ],
      if (ins.foraDoNormal.isNotEmpty) ...[
        titulo('Fora do normal'),
        for (final f in ins.foraDoNormal)
          pw.Bullet(text: '${f.categoria}: ${_brl(f.gasto)} (média ${_brl(f.media)}, +${(f.pct * 100).round()}%)'),
      ],
      if (ins.dicas.isNotEmpty) ...[
        titulo('Onde dá para economizar'),
        for (final d in ins.dicas) pw.Bullet(text: '${d.titulo}: ${d.texto}'),
      ],
      titulo('Lançamentos'),
      pw.TableHelper.fromTextArray(
        headers: ['Data', 'Descrição', 'Categoria', 'Valor'],
        data: [
          for (final l in lancs.reversed)
            [dataCurta(l.data), l.descricao, l.categoria, '${l.tipo == 'entrada' ? '+' : '-'} ${_brl(l.valor)}']
        ],
        cellAlignments: {3: pw.Alignment.centerRight},
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
        cellStyle: const pw.TextStyle(fontSize: 8),
        border: null,
        headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
      ),
    ],
    footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Página ${c.pageNumber} de ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8))),
  ));
  return doc.save();
}

/// Valor para o PDF (a fonte do PDF não tem o espaço que não quebra).
String _brl(double v) => brl(v).replaceAll('\u00A0', ' ');
