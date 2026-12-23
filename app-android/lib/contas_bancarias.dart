// Visão por conta bancária: o que entrou, saiu e sobrou em cada conta, o saldo e no que foi gasto.
// Mesmas contas do contas_bancarias.py do computador.
import 'banco.dart';
import 'formas.dart';
import 'calendario.dart';

const semConta = 0; // lançamentos digitados sem conta

class Totais {
  final double entradas, saidas, enviado, recebido;
  final int quantos;
  const Totais(this.entradas, this.saidas, this.enviado, this.recebido, this.quantos);
  double get sobra => entradas - saidas;

  factory Totais.de(Iterable<Lancamento> lancs) {
    var ent = 0.0, sai = 0.0, env = 0.0, rec = 0.0, n = 0;
    for (final l in lancs) {
      n++;
      final entrada = l.tipo == 'entrada';
      if (l.interna) {
        if (l.categoria == aplicacao || l.categoria == resgate) continue;
        entrada ? rec += l.valor : env += l.valor;
      } else {
        entrada ? ent += l.valor : sai += l.valor;
      }
    }
    return Totais(_r(ent), _r(sai), _r(env), _r(rec), n);
  }
}

class ResumoConta {
  final int id; // semConta = lançamentos sem conta
  final String nome, banco;
  final Totais mes, anterior;
  final double? saldo;
  final DateTime? saldoDia;
  const ResumoConta(this.id, this.nome, this.banco, this.mes, this.anterior, this.saldo, this.saldoDia);
}

double _r(double v) => (v * 100).roundToDouble() / 100;

Iterable<Lancamento> daConta(Iterable<Lancamento> lancs, int id) =>
    id == semConta ? lancs.where((l) => l.contaId == null || l.contaId == 0) : lancs.where((l) => l.contaId == id);

Iterable<Lancamento> _noMes(Iterable<Lancamento> lancs, int ano, int mes) =>
    lancs.where((l) => l.data.year == ano && l.data.month == mes);

/// Uma linha por conta: entradas, saídas e sobra do mês (sem transferências entre as próprias contas),
/// o mesmo do mês anterior, o que foi transferido e o saldo no fim do mês (ou hoje, se o mês não acabou).
List<ResumoConta> resumoContas(List<Conta> contas, List<Lancamento> lancs, int ano, int mes, DateTime hoje) {
  final fim = DateTime(ano, mes + 1, 0);
  final h = DateTime(hoje.year, hoje.month, hoje.day);
  final diaSaldo = (ano * 12 + mes) >= (hoje.year * 12 + hoje.month) && h.isBefore(fim) ? h : fim;
  final ant = DateTime(ano, mes - 1, 1);
  final r = <ResumoConta>[];
  for (final c in contas) {
    if (c.id == null) continue;
    final dela = daConta(lancs, c.id!).toList();
    final (saldo, _) = saldoNoDia([c], dela, diaSaldo);
    r.add(ResumoConta(c.id!, c.nome, c.banco, Totais.de(_noMes(dela, ano, mes)),
        Totais.de(_noMes(dela, ant.year, ant.month)), saldo, saldo == null ? null : diaSaldo));
  }
  final sem = daConta(lancs, semConta).toList();
  if (_noMes(sem, ano, mes).isNotEmpty) {
    r.add(ResumoConta(semConta, 'Sem conta (à mão)', '', Totais.de(_noMes(sem, ano, mes)),
        Totais.de(_noMes(sem, ant.year, ant.month)), null, null));
  }
  return r;
}

/// Saídas do mês da conta por categoria (sem transferências entre contas próprias), maior primeiro.
List<MapEntry<String, double>> categoriasDaConta(List<Lancamento> lancs, int contaId, int ano, int mes) {
  final soma = <String, double>{};
  for (final l in _noMes(daConta(lancs, contaId), ano, mes)) {
    if (l.tipo != 'saida' || l.interna) continue;
    final cat = l.categoria.isEmpty ? 'Outras despesas' : l.categoria;
    soma[cat] = (soma[cat] ?? 0) + l.valor;
  }
  return soma.entries.map((e) => MapEntry(e.key, _r(e.value))).toList()..sort((a, b) => b.value.compareTo(a.value));
}

/// Entradas e saídas de cada mês do ano na conta (índice 0 = janeiro).
List<Totais> mesAMes(List<Lancamento> lancs, int contaId, int ano) {
  final dela = daConta(lancs, contaId).toList();
  return [for (var m = 1; m <= 12; m++) Totais.de(_noMes(dela, ano, m))];
}
