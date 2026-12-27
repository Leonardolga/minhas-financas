// Leitura de extratos: OFX de qualquer banco, CSV (Nubank e qualquer banco) e PDF do Itaú e do Banco do Brasil.
// Mesmo funcionamento do app do computador (importador.py).
import 'planilha_excel.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'faturas.dart';
import 'formas.dart';
import 'formato.dart';
import 'pdf_texto.dart';

class Transacao {
  final DateTime data;
  final String descricao;
  final double valor; // positivo = entrada, negativo = saída
  const Transacao(this.data, this.descricao, this.valor);
  String get tipo => valor > 0 ? 'entrada' : 'saida';
}

class Extrato {
  final String banco;
  final List<Transacao> transacoes;
  final DateTime? periodoFim;
  final Set<double> valoresPoupanca;
  final String? titular; // dono da conta, quando o extrato informa
  final String numero; // agência/conta (OFX)
  final double? saldo;
  final DateTime? saldoData;
  final Map<DateTime, double> saldos; // dia -> saldo no fim do dia, para conferir a leitura
  final List<String> ignoradas; // linhas da planilha que não deu para ler
  const Extrato(this.banco, this.transacoes,
      {this.periodoFim, this.valoresPoupanca = const {}, this.titular, this.numero = '', this.saldo, this.saldoData,
      this.saldos = const {}, this.ignoradas = const []});

  /// Transferência enviada sem nome com o mesmo valor da agendada para a poupança (Itaú, "/500").
  bool ehPoupanca(Transacao t) =>
      t.valor < 0 &&
      valoresPoupanca.contains((-t.valor * 100).roundToDouble() / 100) &&
      classificarForma(t.descricao).$2 == provavelPoupanca;
}

/// A pessoa precisa dizer quais colunas são data, descrição e valor (o formato fica salvo).
class PrecisaColunas implements Exception {
  final List<String> colunas;
  final List<List<String>> amostra;
  final String assinatura;
  final Map<String, String> palpite;
  PrecisaColunas(this.colunas, this.amostra, this.assinatura, this.palpite);
  @override
  String toString() => 'Não reconheci as colunas desta planilha.';
}

double _r2(double v) => (v * 100).roundToDouble() / 100;
double _valorBr(String t) => double.parse(t.replaceAll('.', '').replaceAll(',', '.'));

// ------------------------------------------------------------------ Itaú PDF
final _reData = RegExp(r'^(\d{2})/(\d{2})/(\d{4})\s*(.*)$');
final _reValorFinal = RegExp(r'\s(-?\d{1,3}(?:\.\d{3})*,\d{2})$');
final _reSoValor = RegExp(r'^-?\d{1,3}(?:\.\d{3})*,\d{2}$');
final _rePeriodo = RegExp(r'(\d{2}/\d{2}/\d{4})\s+at[ée]\s+(\d{2})/(\d{2})/(\d{4})', caseSensitive: false);

bool eExtratoItau(String texto) =>
    RegExp(r'ita[uú]', caseSensitive: false).hasMatch(texto) && texto.contains('Data Lançamentos');

Extrato lerItauPdf(String texto) {
  final transacoes = <Transacao>[];
  final saldos = <DateTime, double>{}; // dia -> saldo no fim do dia
  DateTime? fim;
  final mp = _rePeriodo.firstMatch(texto);
  if (mp != null) fim = DateTime(int.parse(mp.group(4)!), int.parse(mp.group(3)!), int.parse(mp.group(2)!));
  (DateTime, List<String>, double)? atual;
  var dentro = false, futuros = false;
  final poupanca = <double>{};
  void fechar() {
    final a = atual;
    if (a != null) transacoes.add(Transacao(a.$1, a.$2.join(' ').trim(), a.$3));
  }

  for (var linha in texto.split('\n')) {
    linha = linha.trim();
    if (reContaPoupanca.hasMatch(linha)) {
      final mv = _reValorFinal.firstMatch(' $linha');
      if (mv != null && mv.group(1)!.startsWith('-')) poupanca.add(_r2(-_valorBr(mv.group(1)!)));
    }
    if (['Lançamentos futuros', 'Saídas futuras', 'Entradas futuras'].contains(linha)) {
      fechar();
      atual = null;
      futuros = true;
      dentro = false;
      continue;
    }
    if (linha == 'Lançamentos') {
      fechar();
      atual = null;
      futuros = false;
      dentro = false;
      continue;
    }
    if (linha.startsWith('Data Lançamentos')) {
      dentro = !futuros;
      continue;
    }
    if (!dentro || linha.isEmpty) continue;
    if (linha.startsWith('Posição consolidada')) break;
    final md = _reData.firstMatch(linha);
    if (md != null) {
      fechar();
      atual = null;
      final resto = md.group(4)!.trim();
      if (resto.isEmpty || _reSoValor.hasMatch(resto)) {
        // linha de saldo do dia (coluna "Saldo (R$)")
        if (resto.isNotEmpty) {
          saldos[DateTime(int.parse(md.group(3)!), int.parse(md.group(2)!), int.parse(md.group(1)!))] = _valorBr(resto);
        }
        continue;
      }
      final mv = _reValorFinal.firstMatch(' $resto');
      if (mv == null) continue;
      final desc = resto.substring(0, resto.length - mv.group(1)!.length).trim();
      if (desc.toUpperCase().contains('SALDO') && desc.split(RegExp(r'\s+')).length <= 3) continue;
      atual = (DateTime(int.parse(md.group(3)!), int.parse(md.group(2)!), int.parse(md.group(1)!)), [desc],
          _valorBr(mv.group(1)!));
    } else if (atual != null) {
      atual.$2.add(linha);
    }
  }
  fechar();
  final lista = fim == null ? transacoes : transacoes.where((t) => !t.data.isAfter(fim!)).toList();
  // o saldo do dia mais recente vira o saldo da conta (o calendário anda a partir dele)
  final ultimo = saldos.keys.fold<DateTime?>(null, (m, d) => m == null || d.isAfter(m) ? d : m);
  return Extrato('Itaú', lista,
      periodoFim: fim,
      valoresPoupanca: poupanca,
      titular: titularItau(texto),
      saldo: ultimo == null ? null : saldos[ultimo],
      saldoData: ultimo,
      saldos: saldos);
}

// ------------------------------------------------------------------ Banco do Brasil PDF
// Mesmo resultado do app do computador (importador.ler_bb_pdf), lendo o texto na ordem do pdfium:
// "02/12/2026 13105 111111 150,00 (-) Pagamento de Boleto" (o histórico às vezes vem na linha seguinte)
// e depois o detalhe (de quem/para quem) em uma ou mais linhas.
final _reLinhaBB = RegExp(r'^(\d{2})/(\d{2})/(\d{4})\s+(.*?)\s*(\d{1,3}(?:\.\d{3})*,\d{2})\s*\(([+-])\)\s*(.*)$');
final _reSaldoBB = RegExp(r'saldo\s+(anterior|do\s+dia)|^s\s*a\s*l\s*d\s*o$', caseSensitive: false);
const _siglasBB = {'LTDA', 'S/A', 'SA', 'ME', 'EPP', 'EIRELI'};

bool eExtratoBB(String texto) =>
    texto.contains('Extrato de Conta Corrente') &&
    RegExp(r'Dia\s+Lote\s+Documento\s+Hist[óo]rico').hasMatch(texto);

String _limparDetalheBB(String t) {
  t = t.replaceAll(RegExp(r'\b\d{2}/\d{2}\s+\d{2}:\d{2}\b'), ' ');
  t = t.replaceAll(RegExp(r'\b\d{5,}\b'), ' ');
  t = t.replaceAll(RegExp(r'PROCESSADO\s*COM\s*SUCESSO', caseSensitive: false), ' ');
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.split(' ').every((p) => _siglasBB.contains(p.toUpperCase().replaceAll('.', '')))) return '';
  return t;
}

/// O BB corta o nome no Pix: se é o começo do nome do titular, usa o nome inteiro.
String nomeTitularBB(String nome, String? titular) {
  if (nome.isEmpty || titular == null) return nome;
  const sem = {'DE', 'DA', 'DO', 'DAS', 'DOS', 'E'};
  final a = normalizar(nome).split(' ').where((p) => p.isNotEmpty && !sem.contains(p)).toList();
  final b = normalizar(titular).split(' ').where((p) => p.isNotEmpty && !sem.contains(p)).toList();
  if (a.length < 2 || a.length > b.length) return nome;
  for (var i = 0; i < a.length - 1; i++) {
    if (a[i] != b[i]) return nome;
  }
  return b[a.length - 1].startsWith(a.last) ? titular : nome;
}

Extrato lerBbPdf(String texto) {
  final ls = texto.split(RegExp(r'\r?\n')).map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim()).toList();
  final mt = RegExp(r'Cliente:\s*([^\n*]+)').firstMatch(texto);
  final titular = mt == null ? null : formatarPessoa(mt.group(1)!.trim());
  final ts = <Transacao>[];
  double? saldo;
  DateTime? saldoData;
  var dentro = false;
  // (data, histórico, detalhes, valor, histórico ainda por vir na próxima linha)
  (DateTime, String, List<String>, double)? atual;
  var esperaHistorico = false;
  void fechar() {
    final a = atual;
    if (a == null) return;
    var detalhe = _limparDetalheBB(a.$3.join(' '));
    if (a.$2.toLowerCase().startsWith('pix') && detalhe.isNotEmpty) detalhe = nomeTitularBB(detalhe, titular);
    final desc = a.$2.isEmpty ? detalhe : '${a.$2} $detalhe'.trim();
    ts.add(Transacao(a.$1, desc.isEmpty ? 'Lançamento' : desc, a.$4));
  }

  for (final l in ls) {
    if (l.startsWith('Dia Lote Documento')) {
      dentro = true;
      continue;
    }
    if (!dentro || l.isEmpty || l.startsWith('Extrato de Conta Corrente') || l.startsWith('Cliente:') ||
        l.startsWith('Período:') || l == 'Lançamentos') {
      continue;
    }
    final m = _reLinhaBB.firstMatch(l);
    if (m != null) {
      fechar();
      atual = null;
      if (m.group(3) == '0000') continue; // "00/00/0000 Saldo Anterior"
      final d = DateTime(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
      final valor = _valorBr(m.group(5)!) * (m.group(6) == '+' ? 1 : -1);
      final meio = m.group(4)!;
      final semLote = meio.replaceFirst(RegExp(r'^\d+\s*'), '');
      if (_reSaldoBB.hasMatch(semLote) || _reSaldoBB.hasMatch(meio)) {
        saldo = valor;
        saldoData = d;
        if (meio.replaceAll(' ', '').toUpperCase() == 'SALDO') break; // saldo final: acabaram os lançamentos
        continue;
      }
      final resto = meio.replaceFirst(RegExp(r'^\d+\s+\d+\s*'), '');
      final historico = m.group(7)!.trim();
      atual = (d, historico, [if (resto.isNotEmpty) resto], valor);
      esperaHistorico = historico.isEmpty;
      continue;
    }
    final a = atual;
    if (a == null) continue;
    if (esperaHistorico) {
      atual = (a.$1, l, a.$3, a.$4);
      esperaHistorico = false;
    } else {
      a.$3.add(l);
    }
  }
  fechar();
  final mc = RegExp(r'Ag[êe]ncia:\s*([\d-]+)\s+Conta:\s*([\d-]+)').firstMatch(texto);
  return Extrato('Banco do Brasil', ts,
      titular: titular, numero: mc == null ? '' : '${mc.group(1)}/${mc.group(2)}', saldo: saldo, saldoData: saldoData);
}

/// No Itaú o nome do titular vem na linha logo antes de "CPF: ...".
String? titularItau(String texto) {
  final ls = texto.split('\n').map((l) => l.trim()).toList();
  for (var i = 1; i < ls.length && i < 15; i++) {
    if (ls[i].startsWith('CPF:') && ls[i - 1].isNotEmpty) return formatarPessoa(ls[i - 1]);
  }
  return null;
}

// ------------------------------------------------------------------ OFX
const bancos = {
  '001': 'Banco do Brasil', '033': 'Santander', '104': 'Caixa', '237': 'Bradesco', '341': 'Itaú', '260': 'Nubank',
  '077': 'Inter', '336': 'C6 Bank', '212': 'Banco Original', '756': 'Sicoob', '748': 'Sicredi', '290': 'PagBank',
  '323': 'Mercado Pago', '380': 'PicPay', '041': 'Banrisul', '070': 'BRB', '422': 'Safra', '208': 'BTG Pactual',
  '655': 'Neon',
};
const _nomesBanco = [
  [r'nu\s?pagamentos|nubank', 'Nubank'], [r'ita[uú]', 'Itaú'], [r'santander', 'Santander'],
  [r'bradesco', 'Bradesco'], [r'banco do brasil|\bbb\b', 'Banco do Brasil'],
  [r'caixa econ[oô]mica|\bcaixa\b|\bcef\b', 'Caixa'],
];
const _tiposSaida = {'DEBIT', 'PAYMENT', 'CHECK', 'FEE', 'SRVCHG', 'ATM', 'POS', 'CASH', 'DIRECTDEBIT'};

String decodificar(Uint8List bytes) {
  try {
    var t = utf8.decode(bytes);
    if (t.startsWith('\uFEFF')) t = t.substring(1);
    return t;
  } on FormatException {
    return latin1.decode(bytes); // Windows-1252, comum em bancos brasileiros
  }
}

String bancoDoOfx(String texto, [String padrao = 'OFX']) {
  final m = RegExp(r'<BANKID>\s*0*(\d{1,3})\b', caseSensitive: false).firstMatch(texto);
  if (m != null && bancos.containsKey(m.group(1)!.padLeft(3, '0'))) return bancos[m.group(1)!.padLeft(3, '0')]!;
  final org = RegExp(r'<ORG>([^<\r\n]*)', caseSensitive: false).firstMatch(texto);
  for (final alvo in [if (org != null) org.group(1)!, texto.substring(0, texto.length.clamp(0, 3000))]) {
    for (final b in _nomesBanco) {
      if (RegExp(b[0], caseSensitive: false).hasMatch(alvo)) return b[1];
    }
  }
  return padrao;
}

DateTime? _ymd(String s) {
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(s);
  return m == null ? null : _dia(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

// linha de saldo ou de total do extrato: só a expressão inteira, para não engolir loja ("TOTALPASS", "SALDO LIVRE")
final _reResumo = RegExp(r'^(S A L D O|SALDO|TOTAL)'
    r'( (ANTERIOR|ATUAL|FINAL|INICIAL|DISPONIVEL|BLOQUEADO|PARCIAL|TOTAL|GERAL|EM CONTA( CORRENTE)?|DA CONTA|NA DATA|'
    r'NO DIA|DO DIA|DO PERIODO|DO MES|DE ENTRADAS|DE SAIDAS|DE CREDITOS|DE DEBITOS|ENTRADAS|SAIDAS|CREDITOS|DEBITOS|'
    r'EM \d.*))*[ :\d/.,R$()-]*$');

bool linhaDeResumo(String descricao) => _reResumo.hasMatch(normalizar(descricao).replaceAll(RegExp(r'\s+'), ' ').trim());

Extrato lerOfx(String texto) {
  final banco = bancoDoOfx(texto);
  final transacoes = <Transacao>[];
  final ignoradas = <String>[];
  final blocos = RegExp(r'<STMTTRN>([\s\S]*?)(?:</STMTTRN>|(?=<STMTTRN>)|</BANKTRANLIST>)', caseSensitive: false)
      .allMatches(texto);
  for (final b in blocos) {
    final bloco = b.group(1)!;
    String campo(String nome) {
      final m = RegExp('<$nome>([^<\\r\\n]*)', caseSensitive: false).firstMatch(bloco);
      return m == null ? '' : m.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
    }

    final dt = campo('DTPOSTED'), val = campo('TRNAMT');
    final dia = _ymd(dt);
    var valor = valorFlex(val);
    if (dia == null || valor == null) {
      if (dt.isNotEmpty || val.isNotEmpty) {
        ignoradas.add(linhaIgnorada([dt, campo('MEMO').isEmpty ? campo('NAME') : campo('MEMO'), val]));
      }
      continue;
    }
    if (valor > 0 && _tiposSaida.contains(campo('TRNTYPE').toUpperCase())) valor = -valor;
    final memo = campo('MEMO'), nome = campo('NAME');
    String desc;
    if (banco == 'Itaú' || banco == 'Nubank' || nome.isEmpty || memo.isEmpty) {
      desc = memo.isNotEmpty ? memo : nome;
    } else if (normalizar(memo).contains(normalizar(nome))) {
      desc = memo;
    } else if (normalizar(nome).contains(normalizar(memo))) {
      desc = nome;
    } else {
      desc = '$memo $nome';
    }
    if (valor != 0) transacoes.add(Transacao(dia, desc.isEmpty ? 'Sem descrição' : desc, valor));
  }
  final fim = RegExp(r'<DTEND>(\d{8})', caseSensitive: false).firstMatch(texto);
  final periodoFim = fim == null ? null : _ymd(fim.group(1)!);
  String? campoGeral(String nome) =>
      RegExp('<$nome>\\s*([^<\\r\\n]+)', caseSensitive: false).firstMatch(texto)?.group(1)?.trim();
  final numero = [campoGeral('BRANCHID'), campoGeral('ACCTID')].where((x) => x != null && x.isNotEmpty).join('/');
  double? saldo;
  DateTime? saldoData;
  final bal = RegExp(r'<LEDGERBAL>([\s\S]*?)(?:</LEDGERBAL>|<AVAILBAL>|</STMTRS>|$)', caseSensitive: false).firstMatch(texto);
  if (bal != null) {
    final v = RegExp(r'<BALAMT>\s*([-\d.,]+)', caseSensitive: false).firstMatch(bal.group(1)!);
    final d = RegExp(r'<DTASOF>\s*(\d{8})', caseSensitive: false).firstMatch(bal.group(1)!);
    if (v != null) {
      saldo = valorFlex(v.group(1)!);
      saldoData = (d == null ? null : _ymd(d.group(1)!)) ?? periodoFim;
    }
  }
  return Extrato(banco, transacoes,
      periodoFim: periodoFim, numero: numero, saldo: saldo, saldoData: saldoData, ignoradas: ignoradas);
}

// ------------------------------------------------------------------ CSV com formato conhecido de outros bancos
// Formatos tirados de projetos abertos que leem esses arquivos; testados só com arquivos inventados.
List<List<String>> _linhasCsv(String texto, String sep) =>
    lerCsv(texto.startsWith('\ufeff') ? texto.substring(1) : texto, sep);

/// Índice da linha de títulos e o mapa nome normalizado -> coluna.
(int, Map<String, int>)? acharCabecalho(List<List<String>> linhas, List<String> nomes) {
  final alvo = nomes.map(normalizar).toList();
  for (var i = 0; i < linhas.length && i < 40; i++) {
    final cols = linhas[i].map(normalizar).toList();
    if (alvo.every(cols.contains)) return (i, {for (final a in alvo) a: cols.indexOf(a)});
  }
  return null;
}

/// Saldo do dia mais recente. Arquivo do mais novo para o mais antigo: 1ª linha do dia; senão, a última.
(double?, DateTime?) _saldoMaisRecente(List<(DateTime, double)> ls) {
  if (ls.isEmpty) return (null, null);
  final ultimo = ls.map((e) => e.$1).reduce((a, b) => a.isAfter(b) ? a : b);
  final doDia = [for (final e in ls) if (e.$1 == ultimo) e.$2];
  final decrescente = ls.first.$1.isAfter(ls.last.$1);
  return (decrescente ? doDia.first : doDia.last, ultimo);
}

const cabecalhosCsv = <String, (String, List<String>)>{
  'Inter': (';', ['Data Lançamento', 'Histórico', 'Descrição', 'Valor', 'Saldo']),
  'C6 Bank': (',', ['Data Lançamento', 'Data Contábil', 'Título', 'Entrada(R\$)', 'Saída(R\$)']),
  'Mercado Pago': (';', ['RELEASE_DATE', 'TRANSACTION_TYPE', 'TRANSACTION_NET_AMOUNT', 'PARTIAL_BALANCE']),
  'PicPay': (',', ['Data', 'Hora', 'Tipo', 'Origem / Destino', 'Valor']),
};

const cabecalhosFaturaCsv = <String, (String, List<String>)>{
  'Nubank': (',', ['date', 'title', 'amount']),
  'Inter': (';', ['Data', 'Lançamento', 'Categoria', 'Tipo', 'Valor']),
  'C6 Bank': (';', ['Data de Compra', 'Final do Cartão', 'Descrição', 'Parcela', 'Valor (em R\$)']),
  'XP': (';', ['Data', 'Estabelecimento', 'Portador', 'Valor', 'Parcela']),
};

String _inicio(String t) => t.length > 20000 ? t.substring(0, 20000) : t;

/// Qual dos formatos conhecidos de extrato é este CSV (ou null).
String? bancoDoCsv(String texto) {
  for (final e in cabecalhosCsv.entries) {
    if (acharCabecalho(_linhasCsv(_inicio(texto), e.value.$1), e.value.$2) != null) return e.key;
  }
  return null;
}

/// Qual dos formatos conhecidos de fatura de cartão é este CSV (ou null).
String? bancoFaturaCsv(String texto) {
  for (final e in cabecalhosFaturaCsv.entries) {
    final r = acharCabecalho(_linhasCsv(_inicio(texto), e.value.$1), e.value.$2);
    if (r != null && !(e.key == 'Inter' && r.$2.containsKey('SALDO'))) return e.key;
  }
  return null;
}

/// Linhas de dados (depois dos títulos) e o acesso por nome de coluna.
/// Devolve também as linhas curtas demais que têm número (para avisar).
(List<List<String>>, int Function(String), List<String>) linhasDoCsv(String texto, (String, List<String>) formato) {
  final linhas = _linhasCsv(texto, formato.$1);
  final (i, col) = acharCabecalho(linhas, formato.$2)!;
  final maior = col.values.reduce((a, b) => a > b ? a : b);
  final boas = <List<String>>[];
  final curtas = <String>[];
  for (final l in linhas.skip(i + 1)) {
    if (l.length > maior) {
      boas.add(l);
    } else if (l.any(RegExp(r'\d').hasMatch)) {
      curtas.add(linhaIgnorada(l));
    }
  }
  return (boas, (String n) => col[normalizar(n)]!, curtas);
}

String _espacos(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

Extrato lerCsvConhecido(String texto, String banco) {
  final (linhas, c, ignoradas) = linhasDoCsv(texto, cabecalhosCsv[banco]!);
  final transacoes = <Transacao>[];
  final saldos = <(DateTime, double)>[];
  for (final l in linhas) {
    DateTime? d;
    double? v, s;
    String desc;
    final (colData, colValores) = switch (banco) {
      'Inter' => ('Data Lançamento', ['Valor']),
      'C6 Bank' => ('Data Lançamento', ['Entrada(R\$)', 'Saída(R\$)']),
      'Mercado Pago' => ('RELEASE_DATE', ['TRANSACTION_NET_AMOUNT']),
      _ => ('Data', ['Valor']),
    };
    if (linhaIlegivel(dataFlex(l[c(colData)]), [for (final x in colValores) l[c(x)]])) {
      ignoradas.add(linhaIgnorada(l));
      continue;
    }
    switch (banco) {
      case 'Inter':
        d = dataFlex(l[c('Data Lançamento')]);
        v = valorFlex(l[c('Valor')]);
        final hist = l[c('Histórico')], det = l[c('Descrição')];
        desc = det.isNotEmpty && !normalizar(hist).contains(normalizar(det)) ? '$hist $det' : hist;
        s = valorFlex(l[c('Saldo')]);
      case 'C6 Bank':
        d = dataFlex(l[c('Data Lançamento')]);
        v = (valorFlex(l[c('Entrada(R\$)')]) ?? 0) - (valorFlex(l[c('Saída(R\$)')]) ?? 0);
        desc = l[c('Título')];
      case 'Mercado Pago':
        d = dataFlex(l[c('RELEASE_DATE')]);
        v = valorFlex(l[c('TRANSACTION_NET_AMOUNT')]);
        desc = l[c('TRANSACTION_TYPE')];
        s = valorFlex(l[c('PARTIAL_BALANCE')]);
      default: // PicPay
        d = dataFlex(l[c('Data')]);
        v = valorFlex(l[c('Valor')]);
        desc = '${l[c('Tipo')]} ${l[c('Origem / Destino')]}';
    }
    desc = _espacos(desc);
    if (d == null || v == null || v == 0 || desc.isEmpty || linhaDeResumo(desc)) continue;
    transacoes.add(Transacao(d, desc, (v * 100).roundToDouble() / 100));
    if (s != null) saldos.add((d, s));
  }
  final (saldo, data) = _saldoMaisRecente(saldos);
  return Extrato(banco, transacoes, saldo: saldo, saldoData: data, ignoradas: ignoradas);
}

// ------------------------------------------------------------------ CSV
List<List<String>> lerCsv(String texto, String sep) {
  final linhas = <List<String>>[];
  var campo = StringBuffer(), linha = <String>[], aspas = false;
  for (var i = 0; i < texto.length; i++) {
    final c = texto[i];
    if (aspas) {
      if (c == '"') {
        if (i + 1 < texto.length && texto[i + 1] == '"') {
          campo.write('"');
          i++;
        } else {
          aspas = false;
        }
      } else {
        campo.write(c);
      }
    } else if (c == '"') {
      aspas = true;
    } else if (c == sep) {
      linha.add(campo.toString().trim());
      campo = StringBuffer();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < texto.length && texto[i + 1] == '\n') i++;
      linha.add(campo.toString().trim());
      linhas.add(linha);
      linha = [];
      campo = StringBuffer();
    } else {
      campo.write(c);
    }
  }
  if (campo.isNotEmpty || linha.isNotEmpty) {
    linha.add(campo.toString().trim());
    linhas.add(linha);
  }
  return linhas;
}

/// A data só se existir no calendário (o DateTime passa 30/02 para março).
DateTime? _dia(int a, int m, int d) {
  final r = DateTime(a, m, d);
  return r.year == a && r.month == m && r.day == d ? r : null;
}

/// Como a linha que ficou de fora aparece no aviso.
String linhaIgnorada(Iterable<String> partes) {
  final t = partes.map((p) => p.trim()).where((p) => p.isNotEmpty).join(' ');
  return t.length > 80 ? t.substring(0, 80) : t;
}

/// Parcela e boleto podem estar alguns anos à frente.
bool dataPossivel(DateTime d) => d.year >= 2000 && d.year <= DateTime.now().year + 6;

/// Acima disso é leitura errada (dois campos grudados), não um lançamento de casa.
const valorMaximo = 1e8;

/// Linha com cara de lançamento (número onde vai o valor, ou data com valor escrito) que não deu para ler.
bool linhaIlegivel(DateTime? data, Iterable<String> valores) {
  final v = valores.map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
  if (v.any(RegExp(r'\d').hasMatch)) return data == null || v.every((x) => valorFlex(x) == null);
  return data != null && v.isNotEmpty;
}

DateTime? dataFlex(String txt) {
  final t = txt.trim();
  var m = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})').firstMatch(t);
  if (m != null) {
    var a = int.parse(m.group(3)!);
    if (a < 100) a += 2000;
    return _dia(a, int.parse(m.group(2)!), int.parse(m.group(1)!));
  }
  m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(t);
  if (m != null) return _dia(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  return null;
}

/// Valor em qualquer formato comum: 1.234,56 · -1234.56 · R$ 1.234,56 D · (12,30) · 12,30-
double? valorFlex(String txt) {
  var t = txt.trim().toUpperCase().replaceAll('R\$', '').replaceAll(' ', '').replaceAll('\u00a0', '');
  t = t.replaceAll('\u2212', '-').replaceAll('\u2013', '-'); // sinal de menos "bonito" de alguns bancos
  if (t.isEmpty) return null;
  final neg = t.startsWith('-') || t.endsWith('-') || t.endsWith('D') || (t.startsWith('(') && t.endsWith(')'));
  // só moeda, sinal, parênteses e D/C em volta: letra ou aspas no meio não viram outro número
  t = t.replaceFirstMapped(RegExp(r'^(\+|-|\()?(BRL|US\$|\$)?'), (m) => m[1] ?? '').replaceFirst(RegExp(r'BRL$'), '');
  if (!RegExp(r'^[+\-(]{0,2}[\d.,]+[)\-]?[CD]?-?\)?$').hasMatch(t)) return null;
  t = t.replaceAll(RegExp(r'[^\d.,]'), '');
  if (!RegExp(r'\d').hasMatch(t)) return null;
  if (t.contains(',') && t.contains('.')) {
    t = t.lastIndexOf(',') > t.lastIndexOf('.') ? t.replaceAll('.', '').replaceAll(',', '.') : t.replaceAll(',', '');
  } else if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^[1-9]\d{0,2}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', ''); // 1.500 = mil e quinhentos
  }
  final v = double.tryParse(t);
  if (v == null) return null;
  return neg ? -v : v;
}

const _nomesColuna = {
  'data': ['DATA LANCAMENTO', 'DATA DO LANCAMENTO', 'DATA MOVIMENTO', 'DATA', 'DT LANCAMENTO', 'DT', 'DATE'],
  'descricao': ['DESCRICAO', 'HISTORICO', 'LANCAMENTO', 'DETALHAMENTO', 'DETALHES', 'DESCRICAO DO LANCAMENTO',
    'ESTABELECIMENTO', 'FAVORECIDO', 'TITLE', 'MEMO'],
  'valor': ['VALOR (R\$)', 'VALOR R\$', 'VALOR', 'MONTANTE', 'AMOUNT', 'QUANTIA'],
  'credito': ['CREDITO (R\$)', 'CREDITO', 'ENTRADA', 'ENTRADAS', 'CREDITOS'],
  'debito': ['DEBITO (R\$)', 'DEBITO', 'SAIDA', 'SAIDAS', 'DEBITOS'],
  'dc': ['D/C', 'C/D', 'TIPO', 'NATUREZA'],
};

Map<String, String> adivinharColunas(List<String> colunas) {
  final norm = colunas.map(normalizar).toList();
  final mapa = <String, String>{};
  _nomesColuna.forEach((papel, nomes) {
    for (final nome in nomes) {
      String? achou;
      for (var i = 0; i < norm.length && achou == null; i++) {
        if (norm[i] == nome && !mapa.values.contains(colunas[i])) achou = colunas[i];
      }
      for (var i = 0; i < norm.length && achou == null; i++) {
        if (norm[i].startsWith(nome) && !mapa.values.contains(colunas[i])) achou = colunas[i];
      }
      if (achou != null) {
        mapa[papel] = achou;
        break;
      }
    }
  });
  if (mapa.containsKey('valor')) {
    mapa.remove('credito');
    mapa.remove('debito');
  }
  return mapa;
}

bool mapaCompleto(Map<String, String> m) =>
    (m['data'] ?? '').isNotEmpty &&
    (m['descricao'] ?? '').isNotEmpty &&
    ((m['valor'] ?? '').isNotEmpty || ((m['credito'] ?? '').isNotEmpty && (m['debito'] ?? '').isNotEmpty));

String assinaturaColunas(List<String> colunas) =>
    sha1.convert(utf8.encode(colunas.map(normalizar).join('|'))).toString().substring(0, 12);

Extrato lerPlanilha(String nome, String texto, [Map<String, Map<String, String>> formatos = const {}]) {
  final amostra = texto.substring(0, texto.length.clamp(0, 5000));
  var sep = ',';
  var maior = -1;
  for (final s in [';', ',', '\t', '|']) {
    final n = s.allMatches(amostra).length;
    if (n > maior) {
      maior = n;
      sep = s;
    }
  }
  return _lerTabela(nome, lerCsv(texto, sep).where((l) => l.any((c) => c.isNotEmpty)).toList(), formatos);
}

/// Linhas de um CSV ou de uma planilha do Excel: acha os títulos, as colunas e os lançamentos.
Extrato _lerTabela(String nome, List<List<String>> linhas, Map<String, Map<String, String>> formatos) {
  if (linhas.isEmpty) throw const FormatException('A planilha está vazia.');
  var inicio = 0;
  for (var i = 0; i < linhas.length && i < 40; i++) {
    final n = linhas[i].where((c) => c.isNotEmpty).map(normalizar).toList();
    if (n.length >= 2 && n.any((x) => x.startsWith('DATA') || x.startsWith('DT') || x.startsWith('DATE'))) {
      inicio = i;
      break;
    }
  }
  final colunas = [for (var j = 0; j < linhas[inicio].length; j++) linhas[inicio][j].isEmpty ? 'Coluna ${j + 1}' : linhas[inicio][j]];
  final corpo = [
    for (final l in linhas.skip(inicio + 1)) [...l, ...List.filled((colunas.length - l.length).clamp(0, 999), '')]
  ];
  final assinatura = assinaturaColunas(colunas);
  final mapa = formatos[assinatura] ?? adivinharColunas(colunas);
  if (!mapaCompleto(mapa)) throw PrecisaColunas(colunas, corpo.take(5).toList(), assinatura, mapa);
  final idx = {for (final e in mapa.entries) if (colunas.contains(e.value)) e.key: colunas.indexOf(e.value)};
  final ts = <Transacao>[];
  final ignoradas = <String>[];
  for (final l in corpo) {
    final d = dataFlex(l[idx['data']!]);
    final desc = l[idx['descricao']!].replaceAll(RegExp(r'\s+'), ' ').trim();
    if (linhaDeResumo(desc)) continue;
    final valores = [
      for (final p in ['valor', 'credito', 'debito'])
        if (idx.containsKey(p) && l[idx[p]!].trim().isNotEmpty) l[idx[p]!].trim()
    ];
    if (linhaIlegivel(d, valores) || (d != null && desc.isEmpty && valores.any((v) => (valorFlex(v) ?? 0) != 0))) {
      ignoradas.add(linhaIgnorada([l[idx['data']!], desc, ...valores]));
    }
    if (d == null || desc.isEmpty) continue;
    double? v;
    if (idx.containsKey('valor')) {
      v = valorFlex(l[idx['valor']!]);
      if (v != null && idx.containsKey('dc') && normalizar(l[idx['dc']!]).startsWith('D')) v = -v.abs();
    } else {
      final c = valorFlex(l[idx['credito']!]), db = valorFlex(l[idx['debito']!]);
      v = (c?.abs() ?? 0) - (db?.abs() ?? 0);
    }
    if (v != null && v != 0) ts.add(Transacao(d, desc, _r2(v)));
  }
  if (ts.isEmpty) throw PrecisaColunas(colunas, corpo.take(5).toList(), assinatura, mapa);
  final busca = '$nome ${corpo.take(3).map((l) => l.join(' ')).join(' ')}';
  var banco = 'Planilha';
  for (final b in _nomesBanco) {
    if (RegExp(b[0], caseSensitive: false).hasMatch(busca)) {
      banco = b[1];
      break;
    }
  }
  return Extrato(banco, ts, ignoradas: ignoradas);
}

Extrato lerNubankCsv(String texto) {
  final linhas = lerCsv(texto, ',').where((l) => l.any((c) => c.isNotEmpty)).toList();
  final cab = linhas.first.map((c) => c.replaceAll('\uFEFF', '').toLowerCase().trim()).toList();
  final conta = cab.contains('descrição') || cab.contains('descricao'); // conta: Data,Valor,Identificador,Descrição
  final ts = <Transacao>[];
  final ignoradas = <String>[];
  for (final l in linhas.skip(1)) {
    final m = {for (var i = 0; i < cab.length && i < l.length; i++) cab[i]: l[i].trim()};
    final dt = m[conta ? 'data' : 'date'] ?? '', val = m[conta ? 'valor' : 'amount'] ?? '';
    final d = dataFlex(dt);
    var v = valorFlex(val);
    if (linhaIlegivel(d, [val])) {
      ignoradas.add(linhaIgnorada(l));
      continue;
    }
    if (d == null || v == null || v == 0) continue;
    var desc = (conta ? m['descrição'] ?? m['descricao'] : m['title']) ?? '';
    if (desc.isEmpty) desc = 'Sem descrição';
    if (!conta) v = -v; // cartão: valor positivo = compra
    ts.add(Transacao(d, desc, v));
  }
  if (ts.isEmpty && ignoradas.isNotEmpty) {
    throw const FormatException('Não deu para ler nenhuma linha deste arquivo. Baixe de novo no app do banco.');
  }
  return Extrato('Nubank', ts, ignoradas: ignoradas);
}

Future<Extrato> _lerExtrato(String nome, Uint8List bytes, [Map<String, Map<String, String>> formatos = const {}]) async {
  final ext = nome.contains('.') ? nome.substring(nome.lastIndexOf('.')).toLowerCase() : '';
  if (ext == '.pdf') {
    final paginas = await lerPdf(bytes, espacosSemLargura: true);
    final texto = paginas.map((p) => p.texto()).join('\n');
    if (eFaturaItau(texto) || eFaturaNubank(texto) || pareceFatura(texto)) {
      throw const FormatException('Este arquivo é a fatura do cartão, não o extrato da conta. Use "Fatura do cartão".');
    }
    if (eExtratoItau(texto)) return lerItauPdf(texto);
    if (eExtratoBB(texto)) return lerBbPdf(paginas.map((p) => p.bruto).join('\n'));
    throw const FormatException('Ainda não sei ler o PDF de extrato deste banco (leio o do Itaú e o do Banco do Brasil). Baixe o extrato em OFX ou CSV '
        '(funcionam com qualquer banco). Se for fatura de cartão, use "Fatura do cartão".');
  }
  if (ext == '.xlsx') return _lerTabela(nome, lerXlsx(bytes), formatos);
  if (ext == '.xls') {
    throw const FormatException('Arquivo .xls (Excel antigo). Abra no Excel e use Salvar como › .xlsx ou CSV, '
        'ou baixe o extrato em OFX.');
  }
  final texto = decodificar(bytes);
  if (ext == '.ofx' || texto.toUpperCase().contains('<OFX>')) return lerOfx(texto);
  final cabeca = normalizar(texto.substring(0, texto.length.clamp(0, 200)));
  if (cabeca.startsWith('DATA,VALOR,IDENTIFICADOR')) return lerNubankCsv(texto);
  if (bancoFaturaCsv(texto) != null) {
    throw const FormatException('Este arquivo é a fatura do cartão, não o extrato da conta. '
        'Importe em "Fatura do cartão".');
  }
  final banco = bancoDoCsv(texto);
  if (banco != null) return lerCsvConhecido(texto, banco);
  return lerPlanilha(nome, texto, formatos);
}

/// Lê o extrato pelo nome e conteúdo do arquivo.
Future<Extrato> lerExtrato(String nome, Uint8List bytes, [Map<String, Map<String, String>> formatos = const {}]) async {
  final e = await _lerExtrato(nome, bytes, formatos);
  bool ruim(Transacao t) => !dataPossivel(t.data) || t.valor.abs() >= valorMaximo;
  final ruins = e.transacoes.where(ruim).toList();
  if (ruins.isEmpty) return e;
  return Extrato(e.banco, [for (final t in e.transacoes) if (!ruim(t)) t],
      periodoFim: e.periodoFim,
      valoresPoupanca: e.valoresPoupanca,
      titular: e.titular,
      numero: e.numero,
      saldo: e.saldo,
      saldoData: e.saldoData,
      saldos: e.saldos,
      ignoradas: [
        ...e.ignoradas,
        for (final t in ruins)
          linhaIgnorada([t.data.toIso8601String().substring(0, 10), t.descricao, t.valor.toStringAsFixed(2)])
      ]);
}

/// Identificador de cada transação, para não importar duas vezes.
List<String> chavesImportacao(List<Transacao> ts, [int? contaId]) {
  final vistos = <String, int>{};
  final prefixo = contaId == null ? '' : 'conta$contaId|';
  return [
    for (final t in ts)
      () {
        final base = '$prefixo${t.data.toIso8601String().substring(0, 10)}|${normalizar(t.descricao).replaceAll(RegExp(r'\d+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()}|${t.valor.toStringAsFixed(2)}';
        final n = vistos[base] ?? 0;
        vistos[base] = n + 1;
        return sha1.convert(utf8.encode('$base|$n')).toString();
      }()
  ];
}


