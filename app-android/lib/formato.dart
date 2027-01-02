// Formatação no jeito brasileiro (sem depender de dados de idioma do aparelho).

const meses = [
  'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
  'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'
];

/// A fatura que vence num mês traz as compras do mês anterior.
String referenteA(DateTime vencimento) => 'referente a ${meses[(vencimento.month + 10) % 12].toLowerCase()}';

/// 1234.5 → "R$ 1.234,50" (negativo: "-R$ 1.234,50").
String brl(double v) {
  final negativo = v < 0;
  final centavos = (v.abs() * 100).round();
  final inteiro = (centavos ~/ 100).toString();
  final buf = StringBuffer();
  for (var i = 0; i < inteiro.length; i++) {
    if (i > 0 && (inteiro.length - i) % 3 == 0) buf.write('.');
    buf.write(inteiro[i]);
  }
  final resto = (centavos % 100).toString().padLeft(2, '0');
  return '${negativo ? '-' : ''}R\$\u00A0$buf,$resto'; // espaço que não quebra a linha
}

/// "1 lançamento", "3 lançamentos" ([plural] padrão: singular + "s").
String qtd(int n, String singular, [String? plural]) => '$n ${n == 1 ? singular : (plural ?? '${singular}s')}';

/// "Seg, 22 de dez".
String diaSemana(DateTime d) =>
    '${const ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'][d.weekday - 1]}, ${d.day} de '
    '${meses[d.month - 1].substring(0, 3).toLowerCase()}';

/// "1.234,56", "1234,56", "1234.56", "2.500" ou "R$ 12" → número (null se não der).
double? lerValor(String txt) {
  var t = txt.replaceAll('R\$', '').replaceAll(RegExp(r'[\s\u00A0]'), '').trim();
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^-?[1-9]\d{0,2}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', ''); // "2.500" é dois mil e quinhentos, não 2,5
  }
  return double.tryParse(t);
}

/// Valor ou data que quase sempre são erro de digitação: quem lança precisa confirmar. null se está normal.
String? valorEstranho(double valor, DateTime data, [DateTime? hoje]) {
  hoje ??= DateTime.now();
  if (valor.abs() >= 1000000) return 'O valor passa de um milhão.';
  if (data.year < 2000 || data.year > hoje.year + 5) return 'A data é do ano ${data.year}.';
  return null;
}

String dataCurta(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

String dataLonga(DateTime d) => '${dataCurta(d)}/${d.year}';

String mesAno(int ano, int mes) => '${meses[mes - 1]} $ano';

const _acentos = {
  'Á': 'A', 'À': 'A', 'Â': 'A', 'Ã': 'A', 'Ä': 'A', 'É': 'E', 'È': 'E', 'Ê': 'E', 'Ë': 'E',
  'Í': 'I', 'Ì': 'I', 'Î': 'I', 'Ï': 'I', 'Ó': 'O', 'Ò': 'O', 'Ô': 'O', 'Õ': 'O', 'Ö': 'O',
  'Ú': 'U', 'Ù': 'U', 'Û': 'U', 'Ü': 'U', 'Ç': 'C', 'Ñ': 'N',
};

/// "Padaria São João" → "PADARIA SAO JOAO" (para comparar com as regras).
String normalizar(String s) {
  final up = s.toUpperCase();
  final buf = StringBuffer();
  for (final ch in up.split('')) {
    buf.write(_acentos[ch] ?? ch);
  }
  return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Nome curto para listas (contas que se repetem, cobranças): tira o jeito do banco escrever
/// ("DÉBITO AUTOMÁTICO", "PAGAMENTO DE", "SISDEB", códigos e números soltos) e deixa em letras normais.
/// "DÉBITO AUTOMÁTICO SISDEB PORTO SEGURO" → "Porto Seguro".
String nomeCurto(String descricao) {
  const prefixos = [
    'DEBITO AUTOMATICO', 'PAGAMENTO DE BOLETO', 'PAGAMENTO DE PIX QR', 'PAGAMENTO DE FATURA', 'PAGAMENTO DE',
    'COMPRA DEBITO', 'COMPRA CARTAO', 'COMPRA NO DEBITO', 'PIX ENVIADO', 'PIX RECEBIDO', 'TRANSFERENCIA ENVIADA',
    'TRANSFERENCIA RECEBIDA', 'SAIDA', 'ENTRADA', 'SISDEB', 'ELCSS', 'DEB AUTOR', 'PAG BOLETO',
  ];
  var palavras = descricao.trim().split(RegExp(r'[\s\-]+')).where((p) => p.isNotEmpty).toList();
  var mudou = true;
  while (mudou && palavras.length > 1) {
    mudou = false;
    for (final pre in prefixos) {
      final n = pre.split(' ').length;
      if (palavras.length > n && normalizar(palavras.take(n).join(' ')) == pre) {
        palavras = palavras.sublist(n);
        mudou = true;
        break;
      }
    }
  }
  // tira números soltos e códigos (mantém parcelas como 25/60), "CODE" do Pix QR e palavras repetidas
  final limpas = <String>[];
  for (final p in palavras) {
    if (RegExp(r'^[\d.*#]+$').hasMatch(p) || normalizar(p) == 'CODE') continue;
    if (limpas.isNotEmpty && normalizar(limpas.last) == normalizar(p)) continue;
    limpas.add(p);
  }
  if (limpas.isEmpty) return descricao.trim();
  const pequenas = {'de', 'da', 'do', 'das', 'dos', 'e', 'para'};
  final ehMaiuscula = descricao == descricao.toUpperCase();
  return [
    for (var i = 0; i < limpas.length; i++)
      !ehMaiuscula
          ? limpas[i]
          : (i > 0 && pequenas.contains(limpas[i].toLowerCase()))
              ? limpas[i].toLowerCase()
              : limpas[i][0] + limpas[i].substring(1).toLowerCase(),
  ].join(' ');
}
