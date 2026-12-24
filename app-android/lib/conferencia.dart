/// Conferir o saldo: o que o banco diz x o que os lançamentos somam entre dois saldos (igual ao conferencia.py).
library;

import 'dart:convert';

import 'banco.dart';

String chaveAncoras(int conta) => 'ancoras_$conta';

String _dia(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Junta um saldo à lista guardada (um por dia, o último vale).
String guardarSaldo(String? anterior, DateTime data, double saldo) {
  final m = {for (final a in jsonDecode(anterior ?? '[]') as List) (a as List)[0] as String: (a[1] as num).toDouble()};
  m[_dia(data)] = (saldo * 100).round() / 100;
  final ordem = m.keys.toList()..sort();
  return jsonEncode([for (final k in ordem.skip(ordem.length > 24 ? ordem.length - 24 : 0)) [k, m[k]]]);
}

class Conferencia {
  final DateTime de, ate;
  final double banco, esperado, diferenca;
  final List<(String, Lancamento)> suspeitos;
  const Conferencia(this.de, this.ate, this.banco, this.esperado, this.diferenca, this.suspeitos);
  bool get confere => diferenca.abs() < 0.01;
}

double _sinal(Lancamento l) => l.tipo == 'entrada' ? l.valor : -l.valor;
double _r(double v) => (v * 100).round() / 100;

/// Null enquanto só há um saldo conhecido.
Conferencia? conferir(String? guardado, List<Lancamento> lancs, int conta) {
  final a = [
    for (final x in jsonDecode(guardado ?? '[]') as List)
      (DateTime.parse((x as List)[0] as String), (x[1] as num).toDouble())
  ];
  if (a.length < 2) return null;
  final (d0, s0) = a[a.length - 2];
  final (d1, s1) = a.last;
  DateTime dia(Lancamento l) => DateTime(l.data.year, l.data.month, l.data.day);
  // o saldo de um dia pode ter sido visto antes ou depois do movimento daquele dia: vale a conta que fecha melhor
  List<Lancamento>? meio;
  var melhor = double.infinity;
  for (final (tiraFim, poeInicio) in [(false, false), (false, true), (true, false), (true, true)]) {
    final m = [
      for (final l in lancs)
        if (l.contaId == conta &&
            (dia(l).isAfter(d0) || (poeInicio && dia(l) == d0)) &&
            (dia(l).isBefore(d1) || (!tiraFim && dia(l) == d1)))
          l
    ];
    final erro = _r(s1 - s0 - m.fold(0.0, (t, l) => t + _sinal(l))).abs();
    if (erro < melhor) (melhor, meio) = (erro, m);
  }
  final movimento = _r(meio!.fold(0.0, (t, l) => t + _sinal(l)));
  final dif = _r(s1 - s0 - movimento);
  final suspeitos = <(String, Lancamento)>[];
  if (dif.abs() >= 0.01) {
    final vistos = <(DateTime, double), List<Lancamento>>{};
    for (final l in meio) {
      vistos.putIfAbsent((dia(l), _sinal(l)), () => []).add(l);
    }
    for (final e in vistos.entries) {
      if (e.value.length > 1 && (e.key.$2 + dif).abs() < 0.01) suspeitos.add(('pode estar repetido', e.value.last));
    }
    final ja = {for (final s in suspeitos) s.$2};
    suspeitos.addAll([
      for (final l in meio)
        if ((_sinal(l) + dif).abs() < 0.01 && !ja.contains(l)) ('sem ele a conta fecha', l),
      for (final l in lancs)
        if (l.contaId == null && !dia(l).isBefore(d0) && !dia(l).isAfter(d1) && (_sinal(l) - dif).abs() < 0.01)
          ('sem conta: se for desta, a conta fecha', l),
    ]);
  }
  return Conferencia(d0, d1, s1, _r(s0 + movimento), dif, suspeitos.take(5).toList());
}
