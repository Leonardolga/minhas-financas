// Formatação no jeito brasileiro (sem depender de dados de idioma do aparelho).

const meses = [
  'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
  'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'
];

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
  return '${negativo ? '-' : ''}R\$ $buf,$resto';
}

/// "1.234,56", "1234,56", "1234.56" ou "R$ 12" → número (null se não der).
double? lerValor(String txt) {
  var t = txt.replaceAll('R\$', '').replaceAll(' ', '').trim();
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  }
  return double.tryParse(t);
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
