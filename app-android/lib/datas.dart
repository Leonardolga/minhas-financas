// Em que dia do mês uma conta costuma cair (porte do datas.py do computador): dia fixo (no fim de semana ou
// feriado o banco empurra ou antecipa), N-ésimo dia útil ou dia da semana certo (a 2ª terça do mês).

const _semanas = ['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];

DateTime _pascoa(int ano) {
  final a = ano % 19, b = ano ~/ 100, c = ano % 100;
  final d = b ~/ 4, e = b % 4;
  final g = (8 * b + 13) ~/ 25;
  final h = (19 * a + b - d - g + 15) % 30;
  final i = c ~/ 4, k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7;
  final m = (a + 11 * h + 19 * l) ~/ 433;
  final mes = (h + l - 7 * m + 90) ~/ 25;
  return DateTime(ano, mes, (h + l - 7 * m + 33 * mes + 19) % 32);
}

final _feriados = <int, Set<DateTime>>{};

/// Dias em que o banco não funciona no país todo (sem os da cidade).
Set<DateTime> feriados(int ano) => _feriados.putIfAbsent(ano, () {
      final p = _pascoa(ano);
      return {
        for (final (m, d) in const [(1, 1), (4, 21), (5, 1), (9, 7), (10, 12), (11, 2), (11, 15), (11, 20), (12, 25)])
          DateTime(ano, m, d),
        for (final n in const [-48, -47, -2, 60]) DateTime(p.year, p.month, p.day + n),
      };
    });

bool _util(DateTime d) => d.weekday <= 5 && !feriados(d.year).contains(d);

int _dias(int ano, int mes) => DateTime(ano, mes + 1, 0).day;

DateTime _fixo(int ano, int mes, int dia, int passo) {
  final d = DateTime(ano, mes, dia < _dias(ano, mes) ? dia : _dias(ano, mes));
  var x = d;
  while (passo != 0 && !_util(x)) {
    x = DateTime(x.year, x.month, x.day + passo);
  }
  return x.month == mes ? x : d;
}

List<DateTime> _doMes(int ano, int mes) => [for (var i = 1; i <= _dias(ano, mes); i++) DateTime(ano, mes, i)];

/// (dia do mês em (ano, mes), explicação ou ""). Vale a regra que explica mais datas (pelo menos 3 e 60% delas);
/// sem regra, o dia do meio.
(int, String) diaCostume(List<DateTime> datas, int ano, int mes) {
  final ordenados = [for (final d in datas) d.day]..sort();
  final m = ordenados.length ~/ 2;
  final mediana = ordenados.length.isOdd ? ordenados[m].toDouble() : (ordenados[m - 1] + ordenados[m]) / 2;
  // como no Python: metade exata arredonda para o par
  final arred = mediana - mediana.floor() == .5 ? (mediana.floor().isEven ? mediana.floor() : mediana.ceil()) : mediana.round();
  final meio = arred.clamp(1, _dias(ano, mes));
  if (datas.length < 3) return (meio, '');
  (int, int)? nota;
  DateTime Function(int, int)? melhor;
  var texto = '';
  void tentar(int prioridade, DateTime Function(int, int) regra, String t) {
    final acertos = datas.where((d) => regra(d.year, d.month) == DateTime(d.year, d.month, d.day)).length;
    if (acertos < 3 || acertos < 0.6 * datas.length) return;
    final n = nota;
    if (n == null || acertos > n.$1 || (acertos == n.$1 && -prioridade > n.$2)) {
      nota = (acertos, -prioridade);
      melhor = regra;
      texto = t;
    }
  }

  for (final dia in {...ordenados}) {
    tentar(0, (a, m) => _fixo(a, m, dia, 0), 'todo dia $dia');
  }
  final perto = {
    for (final d in datas)
      for (var x = d.day - 3; x <= d.day + 3; x++)
        if (x >= 1 && x <= 31) x
  }.toList()
    ..sort((a, b) {
      final c = (a - arred).abs().compareTo((b - arred).abs());
      return c != 0 ? c : a.compareTo(b);
    });
  for (final (passo, t) in const [(1, 'ou o próximo dia útil'), (-1, 'ou o dia útil antes')]) {
    for (final dia in perto) {
      tentar(1, (a, m) => _fixo(a, m, dia, passo), 'dia $dia, $t');
    }
  }
  for (var n = 1; n <= 10; n++) {
    tentar(2, (a, m) => _doMes(a, m).where(_util).elementAt(n - 1), '$nº dia útil');
  }
  for (final semana in ({for (final d in datas) d.weekday}.toList()..sort())) {
    for (final n in const [1, 2, 3, 4, -1]) {
      final fem = semana <= 5;
      final qual = n < 0 ? (fem ? 'última' : 'último') : '$n${fem ? 'ª' : 'º'}';
      tentar(3, (a, m) {
        final l = _doMes(a, m).where((d) => d.weekday == semana).toList();
        return l[n > 0 ? n - 1 : l.length - 1];
      }, '$qual ${_semanas[semana - 1]} do mês');
    }
  }
  return melhor == null ? (meio, '') : (melhor!(ano, mes).day, texto);
}
