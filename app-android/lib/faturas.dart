// Leitura de faturas de cartão em PDF. Mesmo funcionamento do app do computador (faturas.py):
// leitor próprio do Itaú e leitor genérico (qualquer banco) que a pessoa confere antes de importar.
import 'dart:typed_data';

import 'formato.dart';
import 'importador.dart';
import 'pdf_texto.dart';

class ItemFatura {
  DateTime data;
  String descricao;
  double valor; // positivo = gasto; negativo = estorno/crédito
  String parcela;
  bool internacional;
  String cartao;
  ItemFatura(this.data, this.descricao, this.valor,
      {this.parcela = '', this.internacional = false, this.cartao = ''});
}

class Fatura {
  String banco;
  String cartao;
  DateTime vencimento;
  DateTime emissao;
  double totalFatura;
  double totalLancamentos;
  List<ItemFatura> itens;
  bool generica;
  List<String> avisos = [];
  List<String> estranhas = [];
  Map<String, double> subtotais = {};
  Fatura(this.banco, this.cartao, this.vencimento, this.emissao, this.totalFatura, this.totalLancamentos,
      {List<ItemFatura>? itens, this.generica = false})
      : itens = itens ?? [];

  List<String> get cartoes {
    final v = <String>[];
    for (final i in itens) {
      final c = i.cartao.isEmpty ? cartao : i.cartao;
      if (!v.contains(c)) v.add(c);
    }
    return v;
  }

  double get somaItens => _r2(itens.fold<double>(0, (a, i) => a + i.valor));
  bool get confere => (somaItens - totalLancamentos).abs() < 0.01;
}

double _r2(double v) => (v * 100).roundToDouble() / 100;
double valorBr(String t) => double.parse(t.replaceAll(' ', '').replaceAll('.', '').replaceAll(',', '.'));

String reais(double v) {
  final neg = v < 0;
  final c = (v.abs() * 100).round();
  final s = (c ~/ 100).toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return '${neg ? '-' : ''}R\$ $b,${(c % 100).toString().padLeft(2, '0')}';
}

DateTime? _data(int a, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final r = DateTime(a, m, d);
  return r.month == m ? r : null;
}

DateTime _dataCompra(int dia, int mes, DateTime emissao) {
  final ano = mes <= emissao.month ? emissao.year : emissao.year - 1;
  return _data(ano, mes, dia) ?? DateTime(ano, mes, 28);
}

// ------------------------------------------------------------------ Itaú
const divisaItau = 345.0;
final _reItem = RegExp(r'^(\d{2})/(\d{2})\s*(.+?)\s+(-\s?)?(\d{1,3}(?:\.\d{3})*,\d{2})$');
final _reParcela = RegExp(r'\s*(\d{2})/(\d{2})$');
const _reValor = r'(-?\s?\d{1,3}(?:\.\d{3})*,\d{2})';

bool eFaturaItau(String texto) {
  final t = texto.replaceAll(' ', '');
  return t.contains('Totaldestafatura') && t.contains('Lançamentos:compras');
}

String? _achar(String padrao, String texto, [bool obrigatorio = true]) {
  final m = RegExp(padrao).firstMatch(texto);
  if (m == null) {
    if (obrigatorio) throw FormatException('Não reconheci esta fatura (faltou: $padrao).');
    return null;
  }
  return m.group(1);
}

DateTime _dmy(String s) {
  final p = s.split('/');
  return DateTime(int.parse(p[2]), int.parse(p[1]), int.parse(p[0]));
}

Fatura lerFaturaItau(String inteiro, String colunas) {
  final compacto = inteiro.replaceAll(' ', '');
  if (!eFaturaItau(inteiro)) throw const FormatException('Este PDF não parece uma fatura de cartão do Itaú.');
  final venc = _dmy(_achar(r'Vencimento:(\d{2}/\d{2}/\d{4})', compacto)!);
  final emissao = _dmy(_achar(r'Emissão:(\d{2}/\d{2}/\d{4})', compacto)!);
  final total = valorBr(_achar(r'=Totaldestafatura(\d{1,3}(?:\.\d{3})*,\d{2})', compacto)!);
  final totalLanc = valorBr(_achar(r'Totaldoslançamentosatuais(\d{1,3}(?:\.\d{3})*,\d{2})', compacto)!);
  final cartao = _achar(r'\d{4}\.XXXX\.XXXX\.(\d{4})', compacto, false) ??
      _achar(r'final(\d{4})', compacto, false) ??
      '';
  final f = Fatura('Itaú', cartao, venc, emissao, total, totalLanc);
  String? secao;
  var viuIof = false;
  final reIof = RegExp(r'^RepassedeIOFemR\$' + _reValor);
  const fim = ['Compraspar', 'Totaldoslançamentos', 'Totaltransações', 'Totallançamentos',
    'Pagamentosefetuados', 'Limitesdecrédito', 'Encargos'];
  var atual = ''; // final do cartão do bloco (titular e adicionais: "NOME (final 1234)")
  final reSub = RegExp(r'^Lançamentosnocartão\(final(\d{4})\)' + _reValor);
  final reDono = RegExp(r'^(\D.*?)\(final(\d{4})\)$');
  for (var linha in colunas.split('\n')) {
    linha = linha.trim();
    final se = linha.replaceAll(' ', '');
    if (se.startsWith('Lançamentos:compras') || se.startsWith('Lançamentos:produtos')) {
      secao = 'nacional';
      if (se.startsWith('Lançamentos:produtos')) atual = f.cartao; // anuidade, seguro: do cartão da fatura
      continue;
    }
    final ms = reSub.firstMatch(se);
    if (ms != null) { // subtotal do cartão: o bloco do próximo cartão continua na mesma seção
      f.subtotais[ms.group(1)!] = _r2((f.subtotais[ms.group(1)!] ?? 0) + valorBr(ms.group(2)!));
      continue;
    }
    final md = reDono.firstMatch(se);
    if (md != null && secao != null) {
      atual = md.group(2)!;
      if (f.cartao.isEmpty) f.cartao = atual;
      continue;
    }
    if (se.startsWith('Lançamentosinternaci')) {
      secao = 'internacional';
      continue;
    }
    final mi = reIof.firstMatch(se);
    if (mi != null && !viuIof) {
      final v = valorBr(mi.group(1)!);
      if (v != 0) f.itens.add(ItemFatura(emissao, 'IOF de compra internacional', v, internacional: true));
      viuIof = true;
      continue;
    }
    if (fim.any(se.startsWith)) {
      secao = null;
      continue;
    }
    if (secao == null) continue;
    final m = _reItem.firstMatch(linha);
    if (m == null) continue;
    var desc = m.group(3)!;
    if (RegExp(r'^pagamento', caseSensitive: false).hasMatch(desc.replaceAll(' ', ''))) continue;
    var parcela = '';
    final mp = _reParcela.firstMatch(desc);
    if (mp != null && int.parse(mp.group(1)!) <= int.parse(mp.group(2)!)) {
      parcela = '${mp.group(1)}/${mp.group(2)}';
      desc = desc.substring(0, mp.start);
    }
    desc = desc.replaceAll(RegExp(r'\s+'), ' ').trim().replaceAll(RegExp(r'^[ -]+|[ -]+$'), '');
    final v = valorBr(m.group(5)!) * (m.group(4) != null ? -1 : 1);
    f.itens.add(ItemFatura(_dataCompra(int.parse(m.group(1)!), int.parse(m.group(2)!), emissao), desc, v,
        parcela: parcela, internacional: secao == 'internacional', cartao: atual == f.cartao ? '' : atual));
  }
  return f;
}

// ------------------------------------------------------------------ genérico
const mesesAbrev = {'jan': 1, 'fev': 2, 'mar': 3, 'abr': 4, 'mai': 5, 'jun': 6, 'jul': 7, 'ago': 8, 'set': 9,
  'out': 10, 'nov': 11, 'dez': 12};
const _mes = r'(?:jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)[a-zç]*\.?';

const bancosFatura = [
  [r'nubank|nu pagamentos', 'Nubank'], [r'ita[uú]', 'Itaú'], [r'santander', 'Santander'],
  [r'bradesco|bradescard', 'Bradesco'], [r'banco do brasil|ourocard', 'Banco do Brasil'],
  [r'caixa econ[oô]mica|cart[aã]o caixa|\bcaixa\b', 'Caixa'], [r'banco inter\b|\binter\b', 'Inter'],
  [r'\bc6\b|c6 bank', 'C6 Bank'], [r'\bbtg\b', 'BTG'], [r'\bxp\b', 'XP'], [r'sicoob', 'Sicoob'],
  [r'sicredi', 'Sicredi'], [r'mercado pago', 'Mercado Pago'], [r'picpay', 'PicPay'],
  [r'porto seguro|porto bank', 'Porto'], [r'\bneon\b', 'Neon'], [r'\bpan\b|banco pan', 'Pan'],
  [r'will bank', 'Will Bank'],
];

final _reData = RegExp(
    r'^(\d{1,2})[/.](\d{1,2})(?:[/.](\d{2,4}))?\s+|^(\d{1,2})\s*(?:de\s+)?(' + _mes + r')(?:\s*(\d{4}))?\s+',
    caseSensitive: false);
final _reValorG = RegExp(
    r'\s+([-−–+]?)\s*(?:R\$\s*)?([-−–]?)\s*(\d{1,3}(?:\.\d{3})+,\d{2}|\d+,\d{2})(?:\s*([-−–]|CR|C|D)(?=\s|$))?(?=\s|$)',
    caseSensitive: false);
final _reMoedaFora = RegExp(r'(US\$|USD|U\$|EUR|€|GBP)\s*$', caseSensitive: false);
final _reParcelaG =
    RegExp(r'\s*(?:-\s*)?(?:parcela\s*)?(?<!\d)(\d{1,2})\s*(?:/|de)\s*(\d{1,2})\b\s*$', caseSensitive: false);
final _ignorar = RegExp(
    r'pagamento|pgto|saldo anterior|saldo em aberto|\btotal\b|subtotal|\blimite|vencimento|'
    r'valor m[ií]nimo|pagto|fatura anterior|cr[eé]dito rotativo|juros do rotativo previsto|'
    r'melhor dia|fechamento|per[ií]odo|cet\b|custo efetivo',
    caseSensitive: false);

String detectarBanco(String texto) {
  final baixo = texto.toLowerCase();
  for (final b in bancosFatura) {
    if (RegExp(b[0]).hasMatch(baixo)) return b[1];
  }
  return 'Cartão';
}

String finalCartao(String texto) {
  for (final p in [
    r'(?:final|terminado em|t[eé]rmino)\s*:?\s*(\d{4})\b',
    r'(?:\d{4}|[X*•.]{4})[\s.]*[X*•]{4}[\s.]*[X*•]{4}[\s.]*(\d{4})\b',
    r'[X*•]{2,}\s*(\d{4})\b',
  ]) {
    final m = RegExp(p, caseSensitive: false).firstMatch(texto);
    if (m != null) return m.group(1)!;
  }
  return '';
}

DateTime? _dataTexto(String txt) {
  txt = txt.trim();
  var m = RegExp(r'^(\d{1,2})[/.](\d{1,2})[/.](\d{2,4})').firstMatch(txt);
  if (m != null) {
    final a = int.parse(m.group(3)!);
    return _data(a < 100 ? a + 2000 : a, int.parse(m.group(2)!), int.parse(m.group(1)!));
  }
  m = RegExp(r'^(\d{1,2})\s*(?:de\s+)?(' + _mes + r')\s*(?:de\s+)?(\d{4})', caseSensitive: false).firstMatch(txt);
  if (m != null) {
    return _data(int.parse(m.group(3)!), mesesAbrev[m.group(2)!.substring(0, 3).toLowerCase()]!, int.parse(m.group(1)!));
  }
  return null;
}

const _dataCompleta = r'(\d{1,2}[/.]\d{1,2}[/.]\d{2,4}|\d{1,2}\s*(?:de\s+)?' + _mes + r'\s*(?:de\s+)?\d{4})';

DateTime? _dataRotulo(List<String> rotulos, String texto) {
  for (final r in rotulos) {
    final m = RegExp(r + r'[^\n\d]{0,40}?' + _dataCompleta, caseSensitive: false).firstMatch(texto);
    if (m != null) {
      final d = _dataTexto(m.group(1)!);
      if (d != null) return d;
    }
  }
  return null;
}

double? _totalRotulo(String texto) {
  for (final r in [
    r'total\s*desta\s*fatura', r'valor\s*total\s*desta\s*fatura', r'total\s*da\s*fatura(?!\s*anterior)',
    r'valor\s*total\s*da\s*fatura(?!\s*anterior)', r'total\s*da\s*sua\s*fatura', r'valor\s*da\s*fatura(?!\s*anterior)',
    r'total\s*a\s*pagar', r'valor\s*(?:total\s*)?a\s*pagar',
  ]) {
    for (final m in RegExp(r + r'[^\n\d]{0,30}?(\d{1,3}(?:\.\d{3})*,\d{2})', caseSensitive: false).allMatches(texto)) {
      final v = valorBr(m.group(1)!);
      if (v != 0) return v;
    }
  }
  return null;
}

/// Lê uma linha como lançamento: ItemFatura, 'ignorar' ou null.
Object? lerLinhaFatura(String linha, DateTime emissao) {
  final m = _reData.firstMatch(linha);
  if (m == null) return null;
  final valores = _reValorG.allMatches(linha, m.end - 1).toList();
  if (valores.isEmpty) return null;
  var mv = valores.first;
  var desc = mv.start > m.end ? linha.substring(m.end, mv.start).trim() : '';
  var internacional = false;
  if (_reMoedaFora.hasMatch(desc) && valores.length > 1) {
    internacional = true;
    desc = desc.replaceAll(_reMoedaFora, '').trim();
    mv = valores[1];
  }
  if (desc.isEmpty || !RegExp(r'[A-Za-zÀ-ú]').hasMatch(desc)) return null;
  if (_ignorar.hasMatch(desc)) return 'ignorar';
  final antes = mv.group(1) ?? '', meio = mv.group(2) ?? '', sufixo = (mv.group(4) ?? '').toUpperCase();
  var negativo = (antes.isNotEmpty && antes != '+') || meio.isNotEmpty || ['-', '−', '–', 'C', 'CR'].contains(sufixo);
  if (RegExp(r'estorno|cr[eé]dito|reembolso|devolu', caseSensitive: false).hasMatch(desc)) negativo = true;
  int dia, mes;
  String? ano;
  if (m.group(1) != null) {
    dia = int.parse(m.group(1)!);
    mes = int.parse(m.group(2)!);
    ano = m.group(3);
  } else {
    dia = int.parse(m.group(4)!);
    mes = mesesAbrev[m.group(5)!.substring(0, 3).toLowerCase()]!;
    ano = m.group(6);
  }
  if (mes < 1 || mes > 12 || dia < 1 || dia > 31) return null;
  DateTime quando;
  if (ano != null) {
    final a = int.parse(ano);
    final d = _data(a < 100 ? a + 2000 : a, mes, dia);
    if (d == null) return null;
    quando = d;
  } else {
    quando = _dataCompra(dia, mes, emissao);
  }
  var parcela = '';
  final mp = _reParcelaG.firstMatch(desc);
  if (mp != null) {
    final a = int.parse(mp.group(1)!), b = int.parse(mp.group(2)!);
    if (a >= 1 && a <= b && b > 1) {
      parcela = '${a.toString().padLeft(2, '0')}/${b.toString().padLeft(2, '0')}';
      desc = desc.substring(0, mp.start);
    }
  }
  desc = desc.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^[\s\-–·•]+|[\s\-–·•]+$'), '');
  if (desc.isEmpty) return null;
  internacional = internacional || RegExp(r'US\$|USD|EUR|€|internacional', caseSensitive: false).hasMatch(desc);
  return ItemFatura(quando, desc, valorBr(mv.group(3)!) * (negativo ? -1 : 1),
      parcela: parcela, internacional: internacional);
}

int _contarItens(String txt) {
  final hoje = DateTime.now();
  return txt.split('\n').where((l) => lerLinhaFatura(l.trim(), hoje) is ItemFatura).length;
}

final _rePalavraDataValor = RegExp(r'^(\d{1,2}/\d{1,2}|[-−]?\d{1,3}(?:\.\d{3})*,\d{2})$');

/// Posição x da separação entre duas colunas de lançamentos (ou null se a página tem uma coluna só).
double? divisaColunas(PaginaPdf p) {
  final todas = p.palavras();
  if (todas.length < 20) return null;
  final porLinha = <int, List<Letra>>{};
  for (final w in todas) {
    porLinha.putIfAbsent((w.top / 3).round(), () => []).add(w);
  }
  final palavras = [
    for (final ps in porLinha.values)
      if (ps.any((q) => _rePalavraDataValor.hasMatch(q.c))) ...ps
  ];
  if (palavras.length < 10) return null;
  final linhas = {for (final w in palavras) (w.top / 3).round()};
  final limite = 0.15 * linhas.length;
  final livres = <int>[];
  for (var x = (p.largura * 0.25).toInt(); x < (p.largura * 0.75).toInt(); x += 2) {
    if (palavras.where((w) => w.x0 < x && x < w.x1).length <= limite) livres.add(x);
  }
  final candidatas = <int>[];
  var faixa = <int>[];
  for (final x in [...livres, null]) {
    if (faixa.isNotEmpty && (x == null || x - faixa.last > 2)) {
      candidatas.add(faixa[faixa.length ~/ 2]);
      faixa = [];
    }
    if (x != null) faixa.add(x);
  }
  var melhor = _contarItens(p.texto());
  double? xMelhor;
  for (final x in candidatas) {
    final e = _contarItens(p.texto(x1: x.toDouble())), d = _contarItens(p.texto(x0: x.toDouble()));
    if (e >= 1 && d >= 1 && e + d > melhor) {
      melhor = e + d;
      xMelhor = x.toDouble();
    }
  }
  return xMelhor;
}

String textoLancamentos(List<PaginaPdf> paginas) {
  final partes = <String>[];
  for (final p in paginas) {
    final x = divisaColunas(p);
    if (x == null) {
      partes.add(p.texto());
    } else {
      partes
        ..add(p.texto(x1: x))
        ..add(p.texto(x0: x));
    }
  }
  return partes.join('\n\f\n');
}

final _reFuturas = RegExp(r'pr[oó]ximas\s*faturas|lan[cç]amentos\s*futuros|parcelas?\s*(?:a\s*vencer|futuras)',
    caseSensitive: false);

bool _tituloFuturas(String linha) {
  final inicio = linha.replaceFirst(RegExp(r'^compras\s*parceladas\s*[-–:]?\s*', caseSensitive: false), '');
  return linha.length <= 60 && _reFuturas.matchAsPrefix(inicio) != null && !RegExp(r'\d,\d{2}\s*$').hasMatch(linha);
}

Fatura lerFaturaTexto(String texto, [String? lancamentos]) {
  var venc = _dataRotulo([r'vencimento', r'vence\s*em', r'pagar\s*at[eé]'], texto);
  var emissao = _dataRotulo([r'emiss[aã]o', r'fechamento', r'data\s*de\s*corte', r'fechou\s*em'], texto);
  if (venc == null && emissao != null) venc = emissao.add(const Duration(days: 7));
  if (venc == null) {
    final h = DateTime.now();
    venc = DateTime(h.year, h.month, h.day);
  }
  if (emissao == null || emissao.isAfter(venc)) emissao = venc.subtract(const Duration(days: 7));
  final f = Fatura(detectarBanco(texto), finalCartao(texto), venc, emissao, 0, 0, generica: true);
  var cartaoAtual = '';
  var futuras = false;
  final reTotal = RegExp(r'\btotal\b', caseSensitive: false);
  for (final bruta in (lancamentos ?? texto).split('\n')) {
    final linha = bruta.replaceAll(RegExp(r'^[ \t\r]+|[ \t\r]+$'), '');
    if (linha.isEmpty) continue;
    final item = lerLinhaFatura(linha, emissao);
    if (item is ItemFatura) {
      if (!futuras) {
        item.cartao = cartaoAtual;
        f.itens.add(item);
      }
      continue;
    }
    final fin = finalCartao(linha);
    if (fin.isNotEmpty && reTotal.hasMatch(linha)) {
      final m = RegExp(r'(\d{1,3}(?:\.\d{3})*,\d{2})\s*$').firstMatch(linha);
      if (m != null) {
        f.subtotais[fin] = valorBr(m.group(1)!);
        continue;
      }
    }
    if (fin.isNotEmpty && item == null) {
      cartaoAtual = fin;
      futuras = false;
      continue;
    }
    if (linha == '\f') {
      futuras = false;
      continue;
    }
    if (_tituloFuturas(linha)) {
      futuras = true;
      continue;
    }
    if (item == null && _reData.hasMatch(linha) && RegExp(r'\d,\d{2}').hasMatch(linha) && !futuras) {
      f.estranhas.add(linha);
    }
  }
  if (f.itens.isEmpty) throw const FormatException('Não encontrei lançamentos (data, descrição e valor) neste PDF.');
  if (f.itens.first.cartao.isNotEmpty) f.cartao = f.itens.first.cartao;
  for (final i in f.itens) {
    if (i.cartao.isEmpty) i.cartao = f.cartao;
  }
  final total = _totalRotulo(texto);
  f.totalFatura = total ?? f.somaItens;
  f.totalLancamentos = f.somaItens;
  if (total == null) {
    f.avisos.insert(0, 'Não achei o total da fatura no PDF para conferir a soma. Confira os itens com a fatura.');
  } else if ((total - f.somaItens).abs() >= 0.01) {
    f.avisos.insert(
        0,
        'A soma dos itens (${reais(f.somaItens)}) é diferente do total da fatura (${reais(total)}). '
        'Pode ter faltado ou sobrado alguma linha, ou a diferença é saldo anterior, juros ou pagamento.');
  }
  f.subtotais.forEach((fin, sub) {
    final soma = _r2(f.itens.where((i) => i.cartao == fin).fold<double>(0, (a, i) => a + i.valor));
    if ((soma - sub).abs() >= 0.01) {
      f.avisos.add('Cartão final $fin: a soma dos itens (${reais(soma)}) é diferente do total desse cartão '
          'no PDF (${reais(sub)}).');
    }
  });
  return f;
}

// ------------------------------------------------------------------ Nubank
// Mesmo resultado do app do computador (faturas.ler_fatura_nubank_texto).
final _reItemNu = RegExp(
    r'^(\d{1,2})\s+(' + _mes + r')\s+(?:[•*.]{4}\s*(\d{4})\s+)?(.+?)\s+([-−–])?\s*R\$\s*(\d{1,3}(?:\.\d{3})*,\d{2})$',
    caseSensitive: false);
final _reBlocoNu = RegExp(r'^([^\d•].*?)\s+[-−–]?\s*R\$\s*\d{1,3}(?:\.\d{3})*,\d{2}$');

bool eFaturaNubank(String texto) =>
    RegExp(r'nu pagamentos', caseSensitive: false).hasMatch(texto) &&
    RegExp(r'TRANSA[ÇC][ÕO]ES\s+DE').hasMatch(texto);

double? _valorRotuloNu(String rotulo, String texto) {
  final m = RegExp(rotulo + r'[^\n]*?([-−–])?\s*R\$\s*(\d{1,3}(?:\.\d{3})*,\d{2})', caseSensitive: false)
      .firstMatch(texto);
  if (m == null) return null;
  return valorBr(m.group(2)!) * (m.group(1) != null ? -1 : 1);
}

Fatura lerFaturaNubankTexto(String texto) {
  final vencimento = _dataRotulo([r'data\s*de\s*vencimento'], texto) ?? _dataRotulo([r'vencimento'], texto);
  if (vencimento == null) throw const FormatException('Não achei a data de vencimento desta fatura do Nubank.');
  var emissao = _dataRotulo([r'emiss[aã]o\s*e\s*envio', r'emiss[aã]o'], texto);
  if (emissao == null || emissao.isAfter(vencimento)) emissao = vencimento.subtract(const Duration(days: 7));
  final f = Fatura('Nubank', '', vencimento, emissao, 0, 0);
  var dentro = false, pagamentos = false;
  var cartaoBloco = '';
  for (final bruta in texto.split('\n')) {
    final linha = bruta.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (RegExp(r'^TRANSA[ÇC][ÕO]ES\s+DE').hasMatch(linha)) {
      dentro = true;
      continue;
    }
    if (!dentro || linha.isEmpty) continue;
    final m = _reItemNu.firstMatch(linha);
    if (m == null) {
      final mb = _reBlocoNu.firstMatch(linha);
      if (mb != null && !RegExp(r'^(fatura|total|saldo|limite)\b', caseSensitive: false).hasMatch(mb.group(1)!)) {
        pagamentos = RegExp(r'^pagamentos?$', caseSensitive: false).hasMatch(mb.group(1)!.trim());
        cartaoBloco = '';
      }
      continue;
    }
    var desc = m.group(4)!;
    if (pagamentos || RegExp(r'^pagamento\s+em\b', caseSensitive: false).hasMatch(desc)) continue;
    final fin = m.group(3) ?? '';
    if (fin.isNotEmpty && cartaoBloco.isEmpty) cartaoBloco = fin;
    final quando = _dataCompra(int.parse(m.group(1)!), mesesAbrev[m.group(2)!.substring(0, 3).toLowerCase()]!, emissao);
    var parcela = '';
    final mp = RegExp(r'\s*-\s*parcela\s+(\d{1,2})\s*/\s*(\d{1,2})\s*$', caseSensitive: false).firstMatch(desc);
    if (mp != null) {
      parcela = '${mp.group(1)!.padLeft(2, '0')}/${mp.group(2)!.padLeft(2, '0')}';
      desc = desc.substring(0, mp.start);
    }
    desc = desc.trim().replaceAll(RegExp(r'^[\s-]+|[\s-]+$'), '');
    final valor = valorBr(m.group(6)!) * (m.group(5) != null ? -1 : 1);
    f.itens.add(ItemFatura(quando, desc, valor,
        parcela: parcela,
        internacional: RegExp(r'US\$|USD|EUR|€|internacional', caseSensitive: false).hasMatch(desc),
        cartao: cartaoBloco));
  }
  if (f.itens.isEmpty) throw const FormatException('Não encontrei as compras desta fatura do Nubank.');
  f.cartao = f.itens.firstWhere((i) => i.cartao.isNotEmpty, orElse: () => f.itens.first).cartao;
  for (final i in f.itens) {
    if (i.cartao.isEmpty) i.cartao = f.cartao;
  }
  final compras = _valorRotuloNu(r'total\s*de\s*compras', texto);
  final outros = _valorRotuloNu(r'outros\s*lan[cç]amentos', texto) ?? 0;
  final total = _valorRotuloNu(r'total\s*a\s*pagar', texto);
  f.totalFatura = total ?? f.somaItens;
  f.totalLancamentos = compras != null ? _r2(compras + outros) : f.somaItens;
  if (!f.confere) {
    f.generica = true;
    f.avisos.add('A soma das compras (${reais(f.somaItens)}) é diferente do resumo da fatura '
        '(${reais(f.totalLancamentos)}). Confira os itens com a fatura.');
  }
  return f;
}

List<Fatura> dividirPorCartao(Fatura f) {
  final cartoes = f.cartoes;
  if (cartoes.length <= 1) return [f];
  final partes = <Fatura>[];
  for (final c in cartoes) {
    final itens = f.itens.where((i) => (i.cartao.isEmpty ? f.cartao : i.cartao) == c).toList();
    final soma = _r2(itens.fold<double>(0, (a, i) => a + i.valor));
    partes.add(Fatura(f.banco, c, f.vencimento, f.emissao, soma, soma, itens: itens, generica: f.generica));
  }
  partes.first.totalFatura = _r2(f.totalFatura - partes.skip(1).fold<double>(0, (a, p) => a + p.totalFatura));
  return partes;
}

/// Lê a fatura: CSV dos bancos conhecidos; PDF pelo leitor do Itaú, do Nubank ou o genérico.
const avisoEhExtrato = 'Este arquivo é o extrato da conta, não a fatura do cartão. Use "Extrato do banco".';

String _semEspacos(String texto) => normalizar(texto).toLowerCase().replaceAll(RegExp(r'\s+'), '');

bool pareceFatura(String texto) {
  final t = _semEspacos(texto);
  return ['totaldafatura', 'totaldestafatura', 'pagamentominimo'].any(t.contains);
}

/// Extrato de conta (de qualquer banco), para o leitor de fatura não tentar adivinhar em cima dele.
bool pareceExtrato(String texto) {
  if (pareceFatura(texto)) return false;
  final t = _semEspacos(texto);
  if (t.contains('itau') && t.contains('datalancamentos')) return true;
  if (RegExp(r'extrato(de|da)?(conta|mensal|consolidado)').hasMatch(t.substring(0, t.length < 800 ? t.length : 800))) {
    return true;
  }
  return t.contains('saldododia') || (t.contains('totaldeentradas') && t.contains('totaldesaidas'));
}

Future<Fatura> lerFatura(Uint8List pdf, [String nome = '']) async {
  final n = nome.toLowerCase();
  final ehPdf = pdf.length >= 4 && String.fromCharCodes(pdf.sublist(0, 4)) == '%PDF';
  if (n.endsWith('.csv') || n.endsWith('.txt') || !ehPdf) {
    try {
      return lerFaturaCsv(decodificar(pdf), nome);
    } on FormatException {
      var extrato = false; // não é fatura que eu conheça: se abre como extrato, avisa
      try {
        extrato = (await lerExtrato(nome.isEmpty ? 'arquivo.csv' : nome, pdf)).transacoes.isNotEmpty;
      } catch (_) {}
      if (extrato) throw const FormatException(avisoEhExtrato);
      rethrow;
    }
  }
  final paginas = await lerPdf(pdf);
  return lerFaturaDasPaginas(paginas);
}

Fatura lerFaturaDasPaginas(List<PaginaPdf> paginas) {
  final texto = paginas.map((p) => p.texto()).join('\n');
  if (texto.trim().isEmpty) {
    throw const FormatException('Não encontrei texto neste PDF (pode ser uma imagem escaneada).');
  }
  if (eFaturaItau(texto)) {
    final colunas = paginas.expand((p) => [p.texto(x1: divisaItau), p.texto(x0: divisaItau)]).join('\n');
    return lerFaturaItau(texto, colunas);
  }
  if (eFaturaNubank(texto)) return lerFaturaNubankTexto(texto);
  if (pareceExtrato(texto)) throw const FormatException(avisoEhExtrato);
  return lerFaturaTexto(texto, textoLancamentos(paginas));
}


// ------------------------------------------------------------------ fatura em CSV (Nubank, Inter, C6, XP)
final _rePagamentoCsv = RegExp(r'PAGAMENTO|PAGTO|INCLUSAO DE PAGAMENTO');

/// '6/12', '1 de 2', 'Única' -> '06/12' ou ''.
String parcelaCsv(String txt) {
  final m = RegExp(r'(\d{1,2})\s*(?:/|de)\s*(\d{1,2})', caseSensitive: false).firstMatch(txt);
  if (m == null || int.parse(m.group(2)!) == 1) return '';
  String dois(String g) => int.parse(g).toString().padLeft(2, '0');
  return '${dois(m.group(1)!)}/${dois(m.group(2)!)}';
}

/// Fatura de cartão em CSV. O arquivo não traz o vencimento: a tela pede para a pessoa conferir.
const _mesesNome = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

/// Vencimento que muitos bancos põem no nome do arquivo (igual ao vencimento_do_nome do computador).
DateTime? vencimentoDoNome(String nome, DateTime ultimaCompra) {
  final n = nome.toLowerCase().replaceAll('ç', 'c');
  RegExpMatch? m;
  int ano, mes;
  int? dia;
  if ((m = RegExp(r'(?<!\d)(20\d\d)[-_. ]?(0[1-9]|1[0-2])[-_. ]?(0[1-9]|[12]\d|3[01])(?!\d)').firstMatch(n)) != null) {
    (ano, mes, dia) = (int.parse(m![1]!), int.parse(m[2]!), int.parse(m[3]!));
  } else if ((m = RegExp(r'(?<!\d)(0[1-9]|[12]\d|3[01])[-_. ](0[1-9]|1[0-2])[-_. ](20\d\d)(?!\d)').firstMatch(n)) != null) {
    (dia, mes, ano) = (int.parse(m![1]!), int.parse(m[2]!), int.parse(m[3]!));
  } else if ((m = RegExp(r'(?<!\d)(20\d\d)[-_. ](0[1-9]|1[0-2])(?!\d)').firstMatch(n)) != null) {
    (ano, mes) = (int.parse(m![1]!), int.parse(m[2]!));
  } else if ((m = RegExp(r'(?<!\d)(0[1-9]|1[0-2])[-_. ](20\d\d)(?!\d)').firstMatch(n)) != null) {
    (mes, ano) = (int.parse(m![1]!), int.parse(m[2]!));
  } else if ((m = RegExp('(?<![a-z])(${_mesesNome.join('|')})[a-z]*[-_. ]*(?:de[-_. ]+)?(20\\d\\d)').firstMatch(n)) != null) {
    (mes, ano) = (_mesesNome.indexOf(m![1]!) + 1, int.parse(m[2]!));
  } else {
    return null;
  }
  // sem o dia no nome: o mesmo dia do palpite (uma semana depois da última compra)
  var d = dia ?? ultimaCompra.add(const Duration(days: 7)).day;
  final fim = DateTime(ano, mes + 1, 0).day;
  if (d > fim) {
    if (dia != null && dia > 31) return null;
    d = fim;
  }
  final venc = DateTime(ano, mes, d);
  final dist = (venc.difference(ultimaCompra).inHours / 24).round();
  return dist >= -5 && dist <= 50 ? venc : null;
}

Fatura lerFaturaCsv(String texto, [String nome = '']) {
  final banco = bancoFaturaCsv(texto);
  if (banco == null) {
    throw const FormatException('Não reconheci esta fatura em CSV (leio as do Nubank, Inter, C6 e XP).');
  }
  final (linhas, c, fora) = linhasDoCsv(texto, cabecalhosFaturaCsv[banco]!);
  final itens = <ItemFatura>[];
  final finais = <String>[];
  for (final l in linhas) {
    var cartao = '', parcela = '';
    DateTime? d;
    double? v;
    String desc;
    switch (banco) {
      case 'Nubank':
        d = dataFlex(l[c('date')]);
        desc = l[c('title')];
        v = valorFlex(l[c('amount')]);
      case 'Inter':
        d = dataFlex(l[c('Data')]);
        desc = l[c('Lançamento')];
        v = valorFlex(l[c('Valor')]);
        parcela = parcelaCsv(l[c('Tipo')]);
      case 'C6 Bank':
        d = dataFlex(l[c('Data de Compra')]);
        desc = l[c('Descrição')];
        v = valorFlex(l[c('Valor (em R\$)')]);
        final dig = l[c('Final do Cartão')].replaceAll(RegExp(r'\D'), '');
        cartao = dig.length > 4 ? dig.substring(dig.length - 4) : dig;
        parcela = parcelaCsv(l[c('Parcela')]);
      default: // XP
        d = dataFlex(l[c('Data')]);
        desc = l[c('Estabelecimento')];
        v = valorFlex(l[c('Valor')]);
        parcela = parcelaCsv(l[c('Parcela')]);
    }
    desc = desc.replaceAll(RegExp(r'\s+'), ' ').trim();
    final (colData, colValor) = switch (banco) {
      'Nubank' => ('date', 'amount'),
      'C6 Bank' => ('Data de Compra', 'Valor (em R\$)'),
      _ => ('Data', 'Valor'),
    };
    if (linhaIlegivel(dataFlex(l[c(colData)]), [l[c(colValor)]])) fora.add(linhaIgnorada(l));
    if (d == null || v == null || v == 0 || desc.isEmpty) continue;
    if (v < 0 && _rePagamentoCsv.hasMatch(normalizar(desc))) continue; // pagamento da fatura anterior
    if (!dataPossivel(d) || v.abs() >= valorMaximo) {
      fora.add(linhaIgnorada([dataLonga(d), desc, v.toStringAsFixed(2)]));
      continue;
    }
    itens.add(ItemFatura(d, desc, _r2(v), parcela: parcela, cartao: cartao));
    if (cartao.isNotEmpty && !finais.contains(cartao)) finais.add(cartao);
  }
  if (itens.isEmpty) throw const FormatException('A fatura em CSV não tem nenhuma compra.');
  final ultima = itens.map((i) => i.data).reduce((a, b) => a.isAfter(b) ? a : b);
  final doNome = vencimentoDoNome(nome, ultima);
  final vencimento = doNome ?? ultima.add(const Duration(days: 7));
  final emissao = doNome != null && !ultima.isBefore(doNome) ? doNome.subtract(const Duration(days: 1)) : ultima;
  final soma = _r2(itens.fold<double>(0, (a, i) => a + i.valor));
  final f = Fatura(banco, finais.isEmpty ? '' : finais.first, vencimento, emissao, soma, soma,
      itens: itens, generica: true);
  f.avisos.add(doNome != null
      ? 'Vencimento ${dataLonga(vencimento)}, tirado do nome do arquivo: confira antes de importar.'
      : 'O arquivo CSV não traz o vencimento: confira a data de vencimento antes de importar '
          '(sem o pagamento no extrato, a fatura entra no mês do vencimento).');
  if (fora.isNotEmpty) {
    final n = fora.length;
    f.avisos.insert(0, '$n ${n == 1 ? 'linha ficou' : 'linhas ficaram'} de fora porque não deu para ler a data ou o '
        'valor: ${fora.take(5).join('; ')}');
  }
  for (final it in itens) {
    if (it.cartao == f.cartao) it.cartao = '';
  }
  return f;
}
