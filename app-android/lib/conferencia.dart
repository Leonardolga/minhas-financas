/// Conferir o saldo: o que o banco diz x o que os lançamentos somam entre dois saldos (igual ao conferencia.py).
library;

import 'dart:convert';

import 'banco.dart';
import 'importador.dart';
import 'repetidos.dart';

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

// ---------- o app contra o arquivo do extrato ----------
class ConferenciaExtrato {
  final DateTime de, ate;
  final int noArquivo;
  final List<Lancamento> sobram, aMao;
  final List<Transacao> faltam;
  const ConferenciaExtrato(this.de, this.ate, this.noArquivo, this.sobram, this.faltam, this.aMao);
  bool get bate => sobram.isEmpty && faltam.isEmpty;
}

String _diaValor(DateTime d, double v) => '${_dia(d)}|${v.toStringAsFixed(2)}';

/// Confere os lançamentos da conta com o que os arquivos do extrato trazem, nos dias que cada um cobre.
/// Vale dia e valor; o nome não importa. [importados]: ids que vieram de extrato (os outros são à mão).
/// Null se não há o que conferir. Mesmas regras do conferencia.py.
ConferenciaExtrato? conferirArquivos(
    List<List<Transacao>> arquivos, List<Lancamento> lancs, Set<int> importados, int conta) {
  final cheios = [for (final a in arquivos) if (a.isNotEmpty) a];
  if (cheios.isEmpty) return null;
  final periodos = [
    for (final a in cheios)
      (
        a.map((t) => t.data).reduce((x, y) => x.isBefore(y) ? x : y),
        a.map((t) => t.data).reduce((x, y) => x.isAfter(y) ? x : y)
      )
  ];
  final doBanco = <String, List<Transacao>>{}; // o mesmo dia em dois arquivos não conta em dobro
  for (final a in cheios) {
    final deste = <String, List<Transacao>>{};
    for (final t in a) {
      deste.putIfAbsent(_diaValor(t.data, t.valor), () => []).add(t);
    }
    for (final e in deste.entries) {
      if (e.value.length > (doBanco[e.key]?.length ?? 0)) doBanco[e.key] = e.value;
    }
  }
  final doApp = <String, List<Lancamento>>{};
  for (final l in lancs) {
    final dia = DateTime(l.data.year, l.data.month, l.data.day);
    if ((l.contaId != conta && l.contaId != null) ||
        !periodos.any((p) => !dia.isBefore(p.$1) && !dia.isAfter(p.$2))) {
      continue;
    }
    doApp.putIfAbsent(_diaValor(dia, _sinal(l)), () => []).add(l);
  }
  final sobram = <Lancamento>[], aMao = <Lancamento>[];
  final faltam = <Transacao>[];
  const incertas = {'Outras despesas', 'Outras receitas', 'PIX'};
  for (final c in {...doBanco.keys, ...doApp.keys}.toList()..sort()) {
    final banco = [...?doBanco[c]], app = [...?doApp[c]];
    // quem casa primeiro fica: o desta conta, com o nome do arquivo, já com categoria, o mais antigo
    (int, int, int, int) peso(Lancamento l) => (
          l.contaId == null ? 1 : 0,
          banco.any((t) => mesmoNome(l.descricao, t.descricao)) ? 0 : 1,
          incertas.contains(l.categoria) ? 1 : 0,
          l.id!
        );
    final pesos = {for (final l in app) l: peso(l)};
    app.sort((a, b) {
      final x = pesos[a]!, y = pesos[b]!;
      for (final d in [x.$1 - y.$1, x.$2 - y.$2, x.$3 - y.$3, x.$4 - y.$4]) {
        if (d != 0) return d;
      }
      return 0;
    });
    final quantos = banco.length;
    for (final l in app.take(quantos)) {
      final i = banco.indexWhere((t) => mesmoNome(l.descricao, t.descricao));
      banco.removeAt(i < 0 ? 0 : i);
    }
    faltam.addAll(banco);
    for (final l in app.skip(quantos)) {
      if (!importados.contains(l.id)) {
        aMao.add(l);
      } else if (l.contaId != null) {
        sobram.add(l);
      }
    }
  }
  DateTime menor(DateTime x, DateTime y) => x.isBefore(y) ? x : y;
  DateTime maior(DateTime x, DateTime y) => x.isAfter(y) ? x : y;
  return ConferenciaExtrato(periodos.map((p) => p.$1).reduce(menor), periodos.map((p) => p.$2).reduce(maior),
      doBanco.values.fold(0, (s, x) => s + x.length), sobram, faltam, aMao);
}

/// O PDF traz o saldo de cada dia: de um para o outro, a soma do que foi lido tem que fechar.
/// (dia, saldo esperado pela leitura, saldo do banco) dos dias que não fecham.
List<(DateTime, double, double)> leituraNaoFecha(Map<DateTime, double> saldos, List<Transacao> ts) {
  final dias = saldos.keys.toList()..sort();
  final erros = <(DateTime, double, double)>[];
  for (var i = 1; i < dias.length; i++) {
    final antes = dias[i - 1], dia = dias[i];
    final esperado = _r(saldos[antes]! +
        ts.where((t) => t.data.isAfter(antes) && !t.data.isAfter(dia)).fold(0.0, (s, t) => s + t.valor));
    if ((esperado - saldos[dia]!).abs() >= 0.01) erros.add((dia, esperado, _r(saldos[dia]!)));
  }
  return erros;
}
