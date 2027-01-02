// Calendário: o que entra e sai em cada dia do mês, o saldo da conta dia a dia e a projeção do
// mês seguinte pelos meses anteriores. Mesmas contas do calendario.py do computador.
import 'banco.dart';
import 'contas_pagar.dart' as cp;
import 'contas_pagar.dart' show parecida, mesmoNome;
import 'datas.dart';
import 'formas.dart';
import 'formato.dart';
import 'insights.dart';
export 'insights.dart' show lerParcela;

const _estavel = 0.15; // valor que varia até 15% de um mês para o outro conta como "mesmo valor"

DateTime _soDia(DateTime d) => DateTime(d.year, d.month, d.day);
int _diasNoMes(int ano, int mes) => DateTime(ano, mes + 1, 0).day;

/// Saldo no fim de [dia], somando as contas com saldo informado (OFX ou PDF do BB).
/// Volta para trás (ou anda para frente) a partir do saldo do último extrato de cada conta.
/// Devolve (null, {}) se nenhuma conta tem saldo.
(double?, Set<int>) saldoNoDia(List<Conta> contas, List<Lancamento> lancs, DateTime dia) {
  var total = 0.0;
  final usadas = <int>{};
  final d = _soDia(dia);
  for (final c in contas) {
    if (c.saldo == null || c.saldoData == null || c.id == null) continue;
    final ref = _soDia(c.saldoData!);
    final dela = lancs.where((l) => l.contaId == c.id);
    if (!d.isBefore(ref)) {
      total += c.saldo! + dela.where((l) => _soDia(l.data).isAfter(ref) && !_soDia(l.data).isAfter(d))
          .fold(0.0, (a, l) => a + l.comSinal);
    } else {
      total += c.saldo! - dela.where((l) => _soDia(l.data).isAfter(d) && !_soDia(l.data).isAfter(ref))
          .fold(0.0, (a, l) => a + l.comSinal);
    }
    usadas.add(c.id!);
  }
  return usadas.isEmpty ? (null, usadas) : (_r(total), usadas);
}

double _r(double v) => (v * 100).roundToDouble() / 100;

class DiaCalendario {
  final DateTime dia;
  final double entradas, saidas;
  final double? saldo; // null = dia que ainda não chegou
  final List<Lancamento> itens;
  final List<ContaPrevista> previstas; // só na projeção
  final double variavelDoDia; // só na projeção: gastos do dia a dia pela média
  final List<Previsto> postos; // o que a pessoa pôs no calendário para este dia
  final bool projetado; // dia que ainda não chegou, com saldo previsto
  final List<Previsto> atrasadas; // no dia de hoje: contas vencidas sem pagar
  final List<Previsto> pagas; // pagas neste dia e que o extrato ainda não trouxe
  const DiaCalendario(this.dia, this.entradas, this.saidas, this.saldo,
      {this.itens = const [], this.previstas = const [], this.variavelDoDia = 0, this.postos = const [],
      this.projetado = false, this.atrasadas = const [], this.pagas = const []});
}

class MesCalendario {
  final List<DiaCalendario> dias;
  final bool saldoDaConta; // false = sobra acumulada do mês (sem saldo do banco)
  final double saldoInicio, saldoFim, entradas, saidas;
  final double saldoPrevistoFim; // fim do mês contando o que a pessoa pôs no calendário
  final (DateTime, double)? menor;
  const MesCalendario(this.dias, this.saldoDaConta, this.saldoInicio, this.saldoFim, this.entradas, this.saidas,
      this.menor, this.saldoPrevistoFim);
}

/// De onde o mês partiu e onde chegou: veio + entrou − saiu − aplicado + resgatado + outros = saldo.
class SaldoDoMes {
  final bool daConta; // false = sobra acumulada (sem saldo do banco)
  final double veio, entrou, saiu, aplicado, resgatado, saldo, outros;
  final List<Lancamento> internos; // transferências entre as próprias contas do mês (parte do "outros")
  const SaldoDoMes(this.daConta, this.veio, this.entrou, this.saiu, this.aplicado, this.resgatado, this.saldo, this.outros,
      [this.internos = const []]);
}

SaldoDoMes saldoDoMes(List<Lancamento> lancs, int ano, int mes, [List<Conta> contas = const []]) {
  final inicio = DateTime(ano, mes, 1), depois = DateTime(ano, mes + 1, 1);
  var (veio, _) = saldoNoDia(contas, lancs, DateTime(ano, mes, 0));
  final daConta = veio != null;
  final double saldo;
  if (daConta) {
    saldo = saldoNoDia(contas, lancs, DateTime(ano, mes + 1, 0)).$1!;
  } else {
    double ate(DateTime d) =>
        _r(lancs.where((l) => l.data.isBefore(d) && _mexeNoSaldo(l)).fold(0.0, (a, l) => a + l.comSinal));
    veio = ate(inicio);
    saldo = ate(depois);
  }
  final doMes = lancs.where((l) => !l.data.isBefore(inicio) && l.data.isBefore(depois)).toList();
  double soma(bool Function(Lancamento) serve) => _r(doMes.where(serve).fold(0.0, (a, l) => a + l.valor));
  bool comum(Lancamento l) => !l.interna && l.categoria != aplicacao && l.categoria != resgate;
  final entrou = soma((l) => l.tipo == 'entrada' && comum(l));
  final saiu = soma((l) => l.tipo == 'saida' && comum(l));
  final aplicado = soma((l) => l.categoria == aplicacao);
  final resgatado = soma((l) => l.categoria == resgate);
  final outros = _r(saldo - (veio + entrou - saiu - aplicado + resgatado));
  return SaldoDoMes(daConta, _r(veio), entrou, saiu, aplicado, resgatado, _r(saldo), outros == 0 ? 0 : outros,
      [for (final l in doMes) if (l.interna && l.categoria != aplicacao && l.categoria != resgate) l]);
}

/// Total investido (aplicações menos resgates) e na poupança, somando todos os meses até (ano, mes).
({double investido, double poupanca, double total}) guardado(List<Lancamento> lancs, int ano, int mes) {
  final depois = DateTime(ano, mes + 1, 1);
  var investido = 0.0, poupanca = 0.0;
  for (final l in lancs) {
    if (!l.data.isBefore(depois)) continue;
    if (l.categoria == aplicacao || l.categoria == resgate) {
      investido -= l.comSinal;
    } else if (categoriasPoupanca.contains(l.categoria)) {
      poupanca -= l.comSinal;
    }
  }
  if (investido < 0) {
    // resgatou mais do que aplicou: o resto saiu da poupança
    poupanca = poupanca + investido > 0 ? poupanca + investido : 0;
    investido = 0;
  }
  return (investido: _r(investido), poupanca: _r(poupanca), total: _r(investido + poupanca));
}

/// Transferência entre as próprias contas não muda o total; aplicar e resgatar muda o que está na conta.
bool _mexeNoSaldo(Lancamento l) => !l.interna || l.categoria == aplicacao || l.categoria == resgate;

/// O que a pessoa anotou para o mês e já foi lançado: mesmo tipo e valor, até 2 dias antes do dia anotado ou
/// depois dele. Cada lançamento serve para um só.
Set<Previsto> jaLancados(List<Lancamento> lancs, List<Previsto> previstos, int ano, int mes) {
  final doMes = [for (final l in lancs) if (l.data.year == ano && l.data.month == mes && !l.interna) l];
  final feitos = Set<Previsto>.identity(), usados = <int>{};
  for (final x in previstos) {
    if (x.contaPagar || x.esperado || x.data.year != ano || x.data.month != mes) continue;
    for (var i = 0; i < doMes.length; i++) {
      final l = doMes[i];
      if (usados.contains(i) || l.tipo != x.tipo || l.data.day < x.data.day - 2) continue;
      if ((l.valor - x.valor).abs() >= 0.01) continue;
      usados.add(i);
      feitos.add(x);
      break;
    }
  }
  return feitos;
}

/// Cada dia do mês com o que entrou, o que saiu e o saldo no fim do dia.
/// Previstos ([previstos]) só contam nos dias que ainda não chegaram; com eles, esses dias mostram o saldo previsto.
MesCalendario diasDoMes(List<Lancamento> lancs, int ano, int mes, List<Conta> contas,
    {DateTime? hoje, List<Previsto> previstos = const []}) {
  final n = _diasNoMes(ano, mes);
  final (inicial, usadas) = saldoNoDia(contas, lancs, DateTime(ano, mes, 0));
  final daConta = inicial != null;
  // sem saldo do banco: começa com o saldo final do mês anterior (tudo o que entrou − tudo o que saiu antes)
  final inicioMes = DateTime(ano, mes, 1);
  var saldo = inicial ??
      _r(lancs.where((l) => _soDia(l.data).isBefore(inicioMes) && _mexeNoSaldo(l)).fold(0.0, (a, l) => a + l.comSinal));
  final saldoInicio = saldo;
  final porDia = <int, List<Lancamento>>{};
  final doMes = lancs.where((l) => l.data.year == ano && l.data.month == mes).toList()
    ..sort((a, b) => a.data.compareTo(b.data) != 0 ? a.data.compareTo(b.data) : (a.id ?? 0).compareTo(b.id ?? 0));
  for (final l in doMes) {
    porDia.putIfAbsent(l.data.day, () => []).add(l);
  }
  final prevDia = <int, List<Previsto>>{};
  final contasDoMes = [for (final p in previstos) if (p.contaPagar) p];
  final soEsperados = [for (final p in previstos) if (p.esperado && !p.contaPagar) p];
  final repetidos = soEsperados.toSet()..removeAll(semRepetidas(soEsperados, contasDoMes, _dePrevisto).$1);
  final anotadosMes = [
    for (final p in previstos)
      if (p.data.year == ano && p.data.month == mes && (hoje == null || _soDia(p.data).isAfter(_soDia(hoje)))) p
  ];
  repetidos.addAll(semAnotadas(
      [for (final p in soEsperados) if (!repetidos.contains(p)) p], anotadosMes, _dePrevisto, (p) => p.data.day).$2);
  // anotado que já foi lançado (até hoje) não conta de novo num dia que vem
  final lancados = jaLancados(
      [for (final l in lancs) if (hoje == null || !_soDia(l.data).isAfter(_soDia(hoje))) l], previstos, ano, mes);
  for (final p in previstos) {
    if (p.paga || repetidos.contains(p) || lancados.contains(p)) continue;
    final pago = p.pagaEm; // pago e ainda fora do extrato: aparece no dia em que a pessoa pagou
    if (pago != null && hoje != null && !_soDia(pago).isAfter(_soDia(hoje)) && pago.year == ano && pago.month == mes) {
      prevDia.putIfAbsent(pago.day, () => []).add(p);
    } else if (p.data.year == ano &&
        p.data.month == mes &&
        (hoje == null || _soDia(p.data).isAfter(_soDia(hoje)) || p.faltaExtrato && !_soDia(p.data).isBefore(_soDia(hoje)))) {
      prevDia.putIfAbsent(p.data.day, () => []).add(p);
    }
  }
  final dias = <DiaCalendario>[];
  (DateTime, double)? menor;
  var ent = 0.0, sai = 0.0;
  for (var d = 1; d <= n; d++) {
    final dia = DateTime(ano, mes, d);
    final ls = porDia[d] ?? const <Lancamento>[];
    // o que é entre as próprias contas não é entrada nem gasto de verdade
    final e = ls.where((l) => l.tipo == 'entrada' && !l.interna).fold(0.0, (a, l) => a + l.valor);
    final s = ls.where((l) => l.tipo == 'saida' && !l.interna).fold(0.0, (a, l) => a + l.valor);
    ent += e;
    sai += s;
    saldo += daConta
        ? ls.where((l) => usadas.contains(l.contaId)).fold(0.0, (a, l) => a + l.comSinal)
        : ls.where(_mexeNoSaldo).fold(0.0, (a, l) => a + l.comSinal);
    final ps = prevDia[d] ?? const <Previsto>[];
    final pe = ps.where((p) => p.tipo == 'entrada').fold(0.0, (a, p) => a + p.valor);
    final psai = ps.where((p) => p.tipo == 'saida').fold(0.0, (a, p) => a + p.valor);
    saldo += pe - psai;
    final futuro = hoje != null && dia.isAfter(_soDia(hoje));
    final projetado = futuro; // dia que não chegou: saldo de hoje + previstos
    final v = _r(saldo);
    if (menor == null || v < menor.$2) menor = (dia, v);
    // marcas do quadrinho: o que está atrasado (no dia de hoje) e o que foi pago e o extrato não trouxe
    final atrasadas = [
      if (hoje != null && dia == _soDia(hoje))
        for (final p in contasDoMes)
          if (p.atrasadaDesde != null && !p.paga && !p.faltaExtrato) p
    ];
    final pagas = [for (final p in contasDoMes) if (p.pagaEm != null && _soDia(p.pagaEm!) == dia) p];
    dias.add(DiaCalendario(dia, _r(e + pe), _r(s + psai), v,
        itens: ls, postos: ps, projetado: projetado, atrasadas: atrasadas, pagas: pagas));
  }
  final feitos = dias.where((x) => x.saldo != null && !x.projetado).toList();
  final fim = feitos.isEmpty ? _r(saldoInicio) : feitos.last.saldo!;
  return MesCalendario(dias, daConta, _r(saldoInicio), fim, _r(ent), _r(sai), menor,
      _r(saldo));
}

/// Os [n] meses antes de (ano, mes) usados na projeção, pulando o mês de hoje e os seguintes.
// A projeção olha 6 meses: com o total do mês do meio, errou menos que com 4.
const mesesDaProjecao = 6;

List<(int, int)> mesesBase(int ano, int mes, DateTime hoje, {int n = mesesDaProjecao}) {
  final out = <(int, int)>[];
  for (var k = 1; k <= n + 24 && out.length < n; k++) {
    final d = DateTime(ano, mes - k, 1);
    if (d.year * 12 + d.month < hoje.year * 12 + hoje.month) out.add((d.year, d.month));
  }
  return out.reversed.toList();
}

/// fixa / variavel / poupanca / entrada
class ContaPrevista {
  final int dia;
  final String nome, categoria, tipo, grupo;
  final double valor, minimo, maximo;
  final int meses, deMeses;
  final String chave; // a mesma chave dos lançamentos que se repetem
  final int diaMeio; // o dia do meio nos meses de base (não muda de um mês para o outro)
  final String quando; // a regra do dia: "todo dia 6", "2ª terça do mês"…
  const ContaPrevista(this.dia, this.nome, this.categoria, this.valor, this.tipo, this.grupo,
      {this.minimo = 0, this.maximo = 0, this.meses = 0, this.deMeses = 0, this.chave = '', this.diaMeio = 0, this.quando = ''});
  double get comSinal => tipo == 'entrada' ? valor : -valor;
}

class Projecao {
  final int ano, mes;
  final List<(int, int)> base;
  final List<DiaCalendario> dias;
  final List<ContaPrevista> recorrentes;
  final List<Previsto> postos; // o que a pessoa pôs no calendário para o mês
  final double entradas, fixas, variaveisRecorrentes, diaADia, poupanca, outrasEntradasMedia;
  final double saldoInicio, saldoFim;
  final List<(String, double)> diaADiaPorCategoria;
  final List<ContaPrevista> sugestoes; // não vieram nos 2 últimos meses (fora dos totais)
  final List<Juntada> juntadas; // anotados que contam uma vez junto com o que se repete
  final List<Lancamento> grandes; // compras grandes que não se repetem (fora da média do dia a dia)
  final (DateTime, double)? menor;
  final DateTime? negativoEm;
  const Projecao(this.ano, this.mes, this.base, this.dias, this.recorrentes,
      {this.postos = const [],
      this.grandes = const [],
      this.juntadas = const [],
      this.sugestoes = const [],
      required this.entradas, required this.fixas, required this.variaveisRecorrentes, required this.diaADia,
      required this.poupanca, required this.outrasEntradasMedia, required this.saldoInicio,
      required this.saldoFim, required this.diaADiaPorCategoria, this.menor, this.negativoEm});
  double get variaveis => _r(variaveisRecorrentes + diaADia);
  /// Boletos e saídas anotadas do mês (fora das contas que se repetem).
  double get previstosSaidas => _r(postos.where((x) => x.tipo == 'saida').fold(0.0, (a, x) => a + x.valor));
}

double _mediana(List<num> v) {
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return (s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2).toDouble();
}

/// Igual ao PC: só letras, palavras de 2+ letras, as 3 primeiras ("MERCADO A" e "MERCADO B" = "MERCADO").
String _chave(Lancamento l) {
  final c = chaveRecorrente(Gasto(l.data, l.descricao, l.valor, l.categoria, pessoa: l.pessoa ?? ''));
  // salário é um só: a época do mês separa, e o nome no extrato muda de um mês para outro
  if (l.tipo == 'entrada' && l.categoria == 'Salário') return 'SALARIO';
  if (c.startsWith('PESSOA ') || c.isEmpty) return c;
  final palavras = c.replaceAll(RegExp(r'[^A-Z ]'), ' ').split(' ').where((p) => p.length > 1).toList();
  return palavras.take(3).join(' ');
}

/// Separa o que entra mais de uma vez por mês em épocas diferentes (ex.: salário no começo e no meio do mês).
/// A frequência de cada entrada: a que a pessoa marcou ou, sem marca, a da marcada de valor parecido.
List<int?> _marcasPorValor(List<Lancamento> itens) {
  final marcadas = [for (final l in itens) if (l.fixa == 0 || l.fixa == 1) (l.valor, l.fixa!)];
  return [
    for (final l in itens)
      if (l.fixa != null || marcadas.isEmpty)
        l.fixa
      else
        () {
          final perto = marcadas.reduce((a, b) => (b.$1 - l.valor).abs() < (a.$1 - l.valor).abs() ? b : a);
          return (l.valor - perto.$1).abs() <= perto.$1 * folgaValor ? perto.$2 : null;
        }()
  ];
}

List<List<Lancamento>> _porEpocaDoMes(List<Lancamento> itens, {int folga = 6}) {
  if ({for (final l in itens) (l.data.year, l.data.month)}.length == itens.length) return [itens];
  final grupos = <List<Lancamento>>[];
  for (final l in [...itens]..sort((a, b) => a.data.day.compareTo(b.data.day))) {
    if (grupos.isNotEmpty && l.data.day - grupos.last.last.data.day <= folga) {
      grupos.last.add(l);
    } else {
      grupos.add([l]);
    }
  }
  return grupos;
}

/// Para cada lançamento: conta do mês (true), pedido extra (false) ou sem opinião.
Map<Lancamento, bool?> _rotina(List<Lancamento> lancs) {
  final r = separarRotina([
    for (final l in lancs) (l.tipo == 'saida' ? _chave(l) : null, l.data, l.valor, l.fixa == excecao ? null : l.fixa)
  ]);
  final mapa = Map<Lancamento, bool?>.identity();
  for (var i = 0; i < lancs.length; i++) {
    mapa[lancs[i]] = r[i];
  }
  return mapa;
}

String _maisComum(List<Lancamento> itens) {
  final cats = <String, int>{};
  for (final l in itens) {
    cats[l.categoria] = (cats[l.categoria] ?? 0) + 1;
  }
  return cats.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

String _grupoSaida(String categoria, bool estavel, Set<String> fixas) {
  if (categoriasPoupanca.contains(categoria)) return 'poupanca';
  if (fixas.contains(categoria)) return 'fixa';
  if (variaveisSempre.contains(categoria) || categoria == 'Cartão de crédito') return 'variavel';
  return estavel ? 'fixa' : 'variavel';
}

/// O que a pessoa mudou no que "costuma vir" (contas_pagar.mudancas). Devolve (o que fica, o que saiu).
(List<ContaPrevista>, List<ContaPrevista>) _aplicarMudancas(
    List<ContaPrevista> itens, List<Map<String, dynamic>> mudancas, int ano, int mes) {
  final m = '$ano-${mes.toString().padLeft(2, '0')}';
  final fica = <ContaPrevista>[], saiu = <ContaPrevista>[];
  int peso(Map<String, dynamic> x) => x['mes'] == m ? 1 : 0;
  for (final r in itens) {
    final valem = [
      for (final x in mudancas)
        if (x['novo'] != true &&
            x['tipo'] == r.tipo &&
            x['chave'] == r.chave &&
            ((x['dia_meio'] as int) - r.diaMeio).abs() <= 5 &&
            (x['mes'] == m || (x['desde'] != null && (x['desde'] as String).compareTo(m) <= 0)))
          x
    ]..sort((a, b) => peso(a) != peso(b)
        ? peso(a) - peso(b)
        : ((a['desde'] ?? '') as String).compareTo((b['desde'] ?? '') as String));
    if (valem.isEmpty) {
      fica.add(r);
    } else if (valem.last['fora'] == true) {
      saiu.add(r);
    } else {
      final x = valem.last, dia = x['dia'] as int, fim = _diasNoMes(ano, mes);
      fica.add(ContaPrevista(dia < fim ? dia : fim, x['nome'] as String, r.categoria, (x['valor'] as num).toDouble(),
          r.tipo, r.grupo, minimo: r.minimo, maximo: r.maximo, meses: r.meses, deMeses: r.deMeses, chave: r.chave,
          diaMeio: r.diaMeio));
    }
  }
  return (fica, saiu);
}

/// Entradas que a pessoa disse que vêm todo mês.
List<ContaPrevista> _novos(List<Map<String, dynamic>> mudancas, int ano, int mes) {
  final m = '$ano-${mes.toString().padLeft(2, '0')}', fim = _diasNoMes(ano, mes);
  return [
    for (final x in mudancas)
      if (x['novo'] == true && (x['desde'] as String).compareTo(m) <= 0)
        ContaPrevista((x['dia'] as int) < fim ? x['dia'] as int : fim, x['nome'] as String, '',
            (x['valor'] as num).toDouble(), x['tipo'] as String, 'entrada',
            chave: x['chave'] as String, diaMeio: x['dia_meio'] as int, meses: 1, deMeses: 1)
  ];
}

const _mesesDo13 = {11, 12};

/// Os meses que valem para o salário: novembro ou dezembro bem acima dos outros tem o 13º junto.
List<(int, int)> _sem13(Map<(int, int), List<Lancamento>> porMes) {
  final somas = {for (final e in porMes.entries) e.key: e.value.fold(0.0, (a, l) => a + l.valor)};
  final meses = porMes.keys.toList()..sort((a, b) => (a.$1 * 12 + a.$2).compareTo(b.$1 * 12 + b.$2));
  final outros = [for (final m in meses) if (!_mesesDo13.contains(m.$2)) somas[m]!];
  if (outros.isEmpty) return meses;
  final teto = _mediana(outros.skip(outros.length > 3 ? outros.length - 3 : 0).toList()) * 1.2;
  return [for (final m in meses) if (!_mesesDo13.contains(m.$2) || somas[m]! <= teto) m];
}

/// {posição do item: posição da fatura}: quais pagamentos de cartão esperados são destas faturas, um para cada.
/// [itens]: (chave, nome, valor, dia). Na ordem: o nome que já pagou aquele cartão; o valor e o banco citado
/// (casarPagamentos); e o que sobrar, se não cita outro banco. Igual ao calendario.casar_cartao do computador.
Map<int, int> casarCartao(List<(String, String, double, DateTime)> itens, List<FaturaPrevista> faturas) {
  final feito = <int, int>{};
  final chaves = [for (final f in faturas) {for (final l in f.pagamentos) _chave(l)}];
  final citados = [for (final i in itens) emissoresCitados(i.$2)];
  void dar(Iterable<(int, int)> pares) {
    double longe((int, int) p) => (itens[p.$1].$3 - faturas[p.$2].valor).abs();
    final ordem = pares.toList()
      ..sort((a, b) => longe(a) != longe(b)
          ? longe(a).compareTo(longe(b))
          : a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    for (final (n, k) in ordem) {
      if (!feito.containsKey(n) && !feito.containsValue(k)) feito[n] = k;
    }
  }

  dar([
    for (var n = 0; n < itens.length; n++)
      for (var k = 0; k < faturas.length; k++)
        if (itens[n].$1.isNotEmpty && chaves[k].contains(itens[n].$1)) (n, k)
  ]);
  final faltam = [for (var n = 0; n < itens.length; n++) if (!feito.containsKey(n)) n];
  final casados = casarPagamentos([
    for (final (k, f) in faturas.indexed)
      if (!feito.containsValue(k)) FaturaSalva(k, f.banco, '', f.vencimento, f.valor, gasto: f.valor)
  ], [for (final n in faltam) (itens[n].$4, itens[n].$3, itens[n].$2)]);
  dar([for (final MapEntry(key: i, value: k) in casados.entries) (faltam[i], k)]);
  dar([
    for (var n = 0; n < itens.length; n++)
      for (var k = 0; k < faturas.length; k++)
        if (citados[n].isEmpty || citados[n].contains(faturas[k].banco)) (n, k)
  ]);
  return feito;
}

/// Quanto da lista do que falta é pagamento de fatura que já conta nos gastos do mês: as compras dela entram no
/// vencimento, então somar também o pagamento contaria o cartão duas vezes.
double cartaoJaContado(List<ItemFalta> itens, List<FaturaPrevista> faturas, int ano, int mes) {
  final abertas = [
    for (final f in faturas) if (!f.paga && f.vencimento.year == ano && f.vencimento.month == mes) f
  ];
  final pagar = [for (final i in itens) if (i.marcado && i.categoria == _cartao) i];
  String semDia(String chave) => chave.contains('|') ? chave.substring(0, chave.lastIndexOf('|')) : '';
  final casados =
      casarCartao([for (final i in pagar) (semDia(i.chave), i.nome, i.valor, DateTime(ano, mes, i.dia))], abertas);
  return _r(casados.keys.fold(0.0, (a, n) => a + pagar[n].valor));
}

const _cartao = 'Cartão de crédito';

/// No mês, a fatura importada vale no lugar do pagamento de costume daquele cartão. Devolve (o que fica, os
/// pagamentos que saíram, as faturas que entram).
(List<T>, List<T>, List<FaturaPrevista>) trocarPorFaturas<T>(List<T> itens, DadosDeConta Function(T) dados,
    String Function(T) chave, List<Previsto> previstos, List<FaturaPrevista> faturas, int ano, int mes) {
  final doMes = [for (final f in faturas) if (f.vencimento.year == ano && f.vencimento.month == mes) f];
  if (doMes.isEmpty) return (itens, <T>[], const []);
  final cartao = [
    for (final i in itens) if (dados(i) case (final tipo, _, _, final cat, _) when tipo == 'saida' && cat == _cartao) i
  ];
  final casados = casarCartao([
    for (final i in cartao)
      if (dados(i) case (_, final valor, final nome, _, final dia)) (chave(i), nome, valor, DateTime(ano, mes, dia))
  ], doMes);
  final fora = Set<T>.identity()..addAll([for (final n in casados.keys) cartao[n]]);
  // a pessoa já pôs o pagamento desta fatura no mês: vale o dela
  final postos = [for (final x in previstos) if (x.tipo == 'saida' && x.categoria == _cartao) x];
  final ja = casarCartao([for (final x in postos) ('', x.descricao, x.valor, x.data)], doMes).values.toSet();
  return (
    [for (final i in itens) if (!fora.contains(i)) i],
    fora.toList(),
    [for (final (k, f) in doMes.indexed) if (!ja.contains(k) && f.valor != 0) f]
  );
}

/// O pagamento do cartão de costume traz parcelas que já terminaram: tira, sem ficar abaixo das que faltam.
/// [parcelas]: (quanto já terminou, quanto ainda cai no mês).
List<ContaPrevista> _tirarParcelas(List<ContaPrevista> recorrentes, (double, double)? parcelas) {
  final cartao = [for (final r in recorrentes) if (r.tipo == 'saida' && r.categoria == 'Cartão de crédito') r]
    ..sort((a, b) => b.valor.compareTo(a.valor));
  if (parcelas == null || cartao.isEmpty) return recorrentes;
  final (queda, restam) = parcelas;
  final total = cartao.fold(0.0, (a, r) => a + r.valor);
  var tirar = total - (total - queda > restam ? total - queda : restam);
  final novos = <ContaPrevista, double>{};
  for (final r in cartao) {
    final parte = tirar < r.valor ? tirar : r.valor;
    tirar -= parte;
    novos[r] = _r(r.valor - parte);
  }
  return [
    for (final r in recorrentes)
      if (!novos.containsKey(r))
        r
      else if (novos[r]! > 0)
        ContaPrevista(r.dia, r.nome, r.categoria, novos[r]!, r.tipo, r.grupo,
            minimo: r.minimo, maximo: r.maximo, meses: r.meses, deMeses: r.deMeses, chave: r.chave,
            diaMeio: r.diaMeio, quando: r.quando)
  ];
}

/// Projeção de (ano, mes) pelos [n] meses anteriores completos (veja calendario.projecao no PC).
/// [faturas]: a que vence no mês entra no vencimento, no lugar do pagamento de costume.
Projecao? projecao(List<Lancamento> lancs, int ano, int mes, DateTime hoje,
    {Set<String> categoriasFixas = fixasPadrao, double saldoInicio = 0, int n = mesesDaProjecao, List<Previsto> previstos = const [], bool soRecentes = false,
    List<Map<String, dynamic>> mudancas = const [], (double, double)? parcelas,
    List<FaturaPrevista> faturas = const []}) {
  final base = mesesBase(ano, mes, hoje, n: n).toSet();
  final ls = lancs
      .where((l) => base.contains((l.data.year, l.data.month)) && !l.interna && l.fixa != excecao)
      .toList();
  final comDados = {for (final l in ls) (l.data.year, l.data.month)}.toList()
    ..sort((a, b) => (a.$1 * 12 + a.$2).compareTo(b.$1 * 12 + b.$2));
  if (comDados.isEmpty) return null;
  final nMeses = comDados.length;
  final nDias = _diasNoMes(ano, mes);

  final grupos = <(String, String), List<Lancamento>>{};
  for (final l in ls) {
    final chave = _chave(l);
    grupos.putIfAbsent((l.tipo, chave), () => []).add(l);
  }
  ContaPrevista contaPrevista(String tipo, Map<(int, int), List<Lancamento>> porMes, [String? grupo]) {
    final itens = [for (final v in porMes.values) ...v];
    final somas = [for (final v in porMes.values) v.fold(0.0, (a, l) => a + l.valor)];
    var valor = _mediana(somas);
    if (tipo == 'entrada' && itens.every((l) => l.categoria == 'Salário')) {
      // salário muda com aumento: valem os 3 meses mais recentes
      final meses = _sem13(porMes);
      valor = _mediana([
        for (final m in meses.skip(meses.length > 3 ? meses.length - 3 : 0)) porMes[m]!.fold(0.0, (a, l) => a + l.valor)
      ]);
    }
    final estavel = somas.every((s) => (s - valor).abs() <= valor * _estavel);
    final diaMeio = _mediana([for (final l in itens) l.data.day]).round().clamp(1, nDias);
    // uma data por mês (a primeira): dia fixo, dia útil ou dia da semana
    final (dia, quando) = diaCostume(
        [for (final v in porMes.values) v.map((l) => l.data).reduce((a, b) => b.isBefore(a) ? b : a)], ano, mes);
    final categoria = _maisComum(itens);
    final ultimo = itens.reduce((a, b) => b.data.isAfter(a.data) ? b : a);
    final pessoa = ultimo.pessoa ?? '';
    final nome = pessoa.isNotEmpty
        ? (tipo == 'saida' ? 'PIX para $pessoa' : 'PIX de $pessoa')
        : nomeCurto(ultimo.descricao);
    return ContaPrevista(dia, nome, categoria, _r(valor), tipo,
        tipo == 'entrada' ? 'entrada' : grupo ?? _grupoSaida(categoria, estavel, categoriasFixas),
        minimo: _r(somas.reduce((a, b) => a < b ? a : b)), maximo: _r(somas.reduce((a, b) => a > b ? a : b)),
        meses: porMes.length, deMeses: nMeses, chave: _chave(ultimo), diaMeio: diaMeio, quando: quando);
  }

  final recorrentes = <ContaPrevista>[];
  final soltasSaida = <Lancamento>[], soltasEntrada = <Lancamento>[];
  // so_recentes: despesa que não veio nos 2 últimos meses fica fora e vira sugestão
  final sugestoes = <ContaPrevista>[];
  final ultimos = comDados.sublist(comDados.length > 2 ? comDados.length - 2 : 0);
  final agora = {
    for (final l in lancs)
      if ((l.data.year, l.data.month) == (hoje.year, hoje.month) && l.tipo == 'saida' && !l.interna) _chave(l)
  };
  final rotina = _rotina(ls);
  final salarioEmOutrosMeses =
      ls.any((l) => l.tipo == 'entrada' && l.categoria == 'Salário' && !_mesesDo13.contains(l.data.month));
  final separados = <(String, String, List<Lancamento>, bool)>[];
  final extras = <Lancamento>[];
  for (final e in grupos.entries) {
    final (tipo, chave) = e.key;
    if (tipo == 'entrada') {
      // "dia a dia" numa entrada: não dá para contar com ela (nem com as de valor parecido da mesma origem)
      final marcas = _marcasPorValor(e.value);
      final resto = <Lancamento>[];
      for (var i = 0; i < e.value.length; i++) {
        (marcas[i] == 0 ? soltasEntrada : resto).add(e.value[i]);
      }
      if (resto.isNotEmpty) {
        separados.addAll([for (final parte in _porEpocaDoMes(resto)) (tipo, chave, parte, false)]);
      }
      continue;
    }
    final doMes = e.value.where((l) => rotina[l] == true).toList(); // a compra de todo mês
    final semOpiniao = e.value.where((l) => rotina[l] == null).toList();
    extras.addAll(e.value.where((l) => rotina[l] == false)); // pedidos extras: dia a dia
    if (doMes.isNotEmpty) separados.add((tipo, chave, doMes, true));
    if (semOpiniao.isNotEmpty) separados.add((tipo, chave, semOpiniao, false));
  }
  soltasSaida.addAll(extras);
  for (final (tipo, chave, itens, ehDoMes) in separados) {
    final porMes = <(int, int), List<Lancamento>>{};
    for (final l in itens) {
      porMes.putIfAbsent((l.data.year, l.data.month), () => []).add(l);
    }
    final contagens = [for (final v in porMes.values) v.length];
    var partes = 1;
    if (_mediana(contagens) > 1.5) {
      // mesmo número de vezes todo mês (ex.: adiantamento e salário) = uma conta para cada vez
      partes = contagens.toSet().length == 1 &&
              contagens.first <= 3 &&
              (tipo == 'entrada' || !variaveisSempre.contains(_maisComum(itens)))
          ? contagens.first
          : 0;
    }
    final marcada = (ehDoMes || tipo == 'entrada') && itens.any((l) => l.fixa == 1); // a pessoa disse que é fixa: um mês basta
    // entrada que não é salário só conta se vem quase sempre (PIX de alguém 2 vezes em 6 meses não é certo)
    final minimo = tipo == 'entrada' && nMeses >= 5 && itens.any((l) => l.categoria != 'Salário') ? 3 : 2;
    if (tipo == 'entrada' &&
        salarioEmOutrosMeses &&
        itens.every((l) => l.categoria == 'Salário') &&
        porMes.keys.every((m) => _mesesDo13.contains(m.$2))) {
      partes = 0; // parcela do 13º, paga num dia só dela: não vem nos outros meses
    }
    if (chave.isEmpty || (porMes.length < minimo && !marcada) || partes == 0) {
      (tipo == 'entrada' ? soltasEntrada : soltasSaida).addAll(itens);
      continue;
    }
    for (var i = 0; i < partes; i++) {
      final conta = contaPrevista(tipo, {
        for (final e in porMes.entries)
          e.key: partes > 1 ? [([...e.value]..sort((a, b) => a.data.compareTo(b.data)))[i]] : e.value
      }, ehDoMes ? 'fixa' : null);
      final veio = porMes.containsKey(ultimos.last) &&
          (marcada || porMes.containsKey(ultimos.first) || agora.contains(chave));
      (soRecentes && tipo == 'saida' && ultimos.length == 2 && !veio ? sugestoes : recorrentes).add(conta);
    }
  }
  // marcada como "todo mês" agora, no mês que ainda não fechou: já vale para os próximos meses
  if (ano * 12 + mes > hoje.year * 12 + hoje.month) {
    final tem = {for (final r in [...recorrentes, ...sugestoes]) (r.tipo, r.chave)};
    final novas = <(String, String), List<Lancamento>>{};
    for (final l in lancs) {
      final chave = (l.tipo, _chave(l));
      if (l.fixa == 1 && !l.interna && !tem.contains(chave) && (l.data.year, l.data.month) == (hoje.year, hoje.month)) {
        novas.putIfAbsent(chave, () => []).add(l);
      }
    }
    for (final e in novas.entries) {
      recorrentes.add(contaPrevista(e.key.$1, {(hoje.year, hoje.month): e.value}, e.key.$1 == 'saida' ? 'fixa' : null));
    }
  }
  var tiradas = 0.0;
  recorrentes.addAll(_novos(mudancas, ano, mes));
  for (final lista in [recorrentes, sugestoes]) {
    final (fica, saiu) = _aplicarMudancas(lista, mudancas, ano, mes);
    tiradas += saiu.where((r) => r.tipo == 'saida').fold(0.0, (a, r) => a + r.valor);
    lista
      ..clear()
      ..addAll(fica);
  }
  recorrentes.sort((a, b) => a.dia != b.dia
      ? a.dia.compareTo(b.dia)
      : a.tipo != b.tipo
          ? (a.tipo == 'entrada' ? -1 : 1)
          : b.valor.compareTo(a.valor));

  // compra grande que não se repete não é "dia a dia": fica de fora
  final valores = [for (final l in soltasSaida) l.valor];
  final corte = valores.isEmpty ? 0.0 : (4 * _mediana(valores) > 500 ? 4 * _mediana(valores) : 500.0);
  final grandes = soltasSaida.where((l) => l.valor > corte).toList()..sort((a, b) => b.valor.compareTo(a.valor));
  soltasSaida.removeWhere((l) => l.valor > corte);
  final contasDoMes = [
    for (final p in previstos) if (p.contaPagar && p.data.year == ano && p.data.month == mes) p
  ];
  var jaContadas = tiradas;
  for (final lista in [recorrentes, sugestoes]) {
    final (resto, fora) = semRepetidas(lista, contasDoMes, _deRecorrente);
    jaContadas += fora.fold(0.0, (a, r) => a + r.valor);
    lista
      ..clear()
      ..addAll(resto);
  }
  final anotadosMes = [
    for (final p in previstos) if (!p.paga && p.data.year == ano && p.data.month == mes) p
  ];
  final (semAnotado, anotadas, juntadas) = semAnotadas(recorrentes, anotadosMes, _deRecorrente, (r) => r.dia);
  jaContadas += anotadas.where((r) => r.tipo == 'saida').fold(0.0, (a, r) => a + r.valor);
  recorrentes
    ..clear()
    ..addAll(semAnotado);
  final (semCartao, pagasNaFatura, doCartao) =
      trocarPorFaturas(semAnotado, _deRecorrente, (r) => r.chave, anotadosMes, faturas, ano, mes);
  jaContadas += pagasNaFatura.fold(0.0, (a, r) => a + r.valor);
  recorrentes
    ..clear()
    ..addAll(semCartao);
  var diaADia = soltasSaida.fold(0.0, (a, l) => a + l.valor) / nMeses;
  final porCat = <String, double>{};
  for (final l in soltasSaida) {
    porCat[l.categoria] = (porCat[l.categoria] ?? 0) + l.valor / nMeses;
  }
  if (nMeses >= 3) {
    // o total de um mês típico prevê melhor que a soma item a item: o dia a dia é o que falta para chegar nele
    final tipico = _mediana([
      for (final m in comDados)
        ls.where((l) => l.tipo == 'saida' && (l.data.year, l.data.month) == m).fold<double>(0, (a, l) => a + l.valor)
    ]);
    // o que virou sugestão não pode voltar pelo dia a dia
    final falta = tipico - [...recorrentes, ...sugestoes].where((r) => r.tipo == 'saida').fold<double>(0, (a, r) => a + r.valor) - jaContadas;
    final resto = falta > 0 ? falta : 0.0;
    if (diaADia > 0) {
      porCat.updateAll((c, v) => v * resto / diaADia);
    } else if (resto > 0) {
      porCat[''] = resto;
    }
    diaADia = resto;
  }
  final porDiaVar = diaADia / nDias;
  // depois do "dia a dia": a parcela que terminou não pode voltar como gasto solto
  // com a fatura de verdade, as parcelas já estão dentro dela
  final ficam = _tirarParcelas(recorrentes, pagasNaFatura.isEmpty && doCartao.isEmpty ? parcelas : null);
  if (!identical(ficam, recorrentes)) {
    recorrentes
      ..clear()
      ..addAll(ficam);
  }
  final postos = [
    ...anotadosMes,
    for (final f in doCartao)
      Previsto(data: f.vencimento, descricao: f.nome, valor: _r(f.valor), tipo: 'saida', categoria: _cartao,
          esperado: true, fatura: true)
  ];

  final anotados = {for (final p in postos) p.descricao.toLowerCase()};
  sugestoes.removeWhere((r) => anotados.contains(r.nome.toLowerCase()));
  sugestoes.sort((a, b) => a.dia != b.dia ? a.dia.compareTo(b.dia) : b.valor.compareTo(a.valor));

  var saldo = saldoInicio;
  final dias = <DiaCalendario>[];
  (DateTime, double)? menor;
  DateTime? negativoEm;
  for (var d = 1; d <= nDias; d++) {
    final doDia = recorrentes.where((r) => r.dia == d).toList();
    final ps = postos.where((p) => p.data.day == d).toList();
    final e = doDia.where((r) => r.tipo == 'entrada').fold(0.0, (a, r) => a + r.valor) +
        ps.where((p) => p.tipo == 'entrada').fold(0.0, (a, p) => a + p.valor);
    final s = doDia.where((r) => r.tipo == 'saida').fold(0.0, (a, r) => a + r.valor) +
        ps.where((p) => p.tipo == 'saida').fold(0.0, (a, p) => a + p.valor) +
        porDiaVar;
    saldo += e - s;
    final dia = DateTime(ano, mes, d);
    if (menor == null || saldo < menor.$2) menor = (dia, _r(saldo));
    if (saldo < 0 && negativoEm == null) negativoEm = dia;
    dias.add(DiaCalendario(dia, _r(e), _r(s), _r(saldo), previstas: doDia, variavelDoDia: _r(porDiaVar), postos: ps));
  }
  double soma(String g) => _r(recorrentes.where((r) => r.grupo == g).fold(0.0, (a, r) => a + r.valor));
  final postosEnt = postos.where((p) => p.tipo == 'entrada').fold(0.0, (a, p) => a + p.valor);
  return Projecao(ano, mes, comDados, dias, recorrentes,
      postos: postos,
      juntadas: juntadas,
      sugestoes: sugestoes,
      grandes: grandes,
      entradas: _r(soma('entrada') + postosEnt),
      fixas: soma('fixa'),
      variaveisRecorrentes: soma('variavel'),
      diaADia: _r(diaADia),
      poupanca: soma('poupanca'),
      outrasEntradasMedia: _r(soltasEntrada.fold(0.0, (a, l) => a + l.valor) / nMeses),
      saldoInicio: _r(saldoInicio),
      saldoFim: _r(saldo),
      diaADiaPorCategoria: (porCat.entries.map((e) => (e.key, _r(e.value))).toList()
        ..sort((a, b) => b.$2.compareTo(a.$2))),
      menor: menor,
      negativoEm: negativoEm);
}

/// Conta já paga alguma vez, para pesquisar e repetir (veja calendario.contas_conhecidas no PC).
class ContaConhecida {
  final String nome, categoria;
  final double valor;
  final int dia; // dia de costume
  final DateTime data; // última vez
  const ContaConhecida(this.nome, this.valor, this.dia, this.categoria, this.data);
}

List<ContaConhecida> contasConhecidas(List<Lancamento> lancs) {
  String nomeDe(Lancamento l) =>
      (l.pessoa ?? '').isNotEmpty ? 'PIX para ${l.pessoa}' : nomeCurto(l.descricao);
  final grupos = <String, List<Lancamento>>{};
  for (final l in lancs) {
    if (l.tipo != 'saida' || l.interna) continue;
    final chave = _chave(l);
    grupos.putIfAbsent(chave.isEmpty ? nomeDe(l) : chave, () => []).add(l);
  }
  final ultimos = [
    for (final v in grupos.values) (v.reduce((a, b) => b.data.isAfter(a.data) ? b : a), v)
  ]..sort((a, b) => b.$1.data.compareTo(a.$1.data));
  final nomes = <String>{};
  return [
    for (final (u, v) in ultimos)
      if (nomes.add(nomeDe(u).toLowerCase()))
        ContaConhecida(nomeDe(u), _r(u.valor), _mediana([for (final l in v) l.data.day]).round(), u.categoria, u.data)
  ];
}

/// Dia sugerido ao incluir: o de costume se ainda está por vir; senão o fim do mês.
int diaParaIncluir(int? costume, int ano, int mes, DateTime hoje) {
  final fim = _diasNoMes(ano, mes);
  return costume != null && costume > hoje.day + 2 && costume <= fim ? costume : fim;
}

class LinhaFechamento {
  final String nome, situacao;
  final double previsto, real;
  final List<int> ids;
  final bool foiExcecao;
  const LinhaFechamento(this.nome, this.previsto, this.real, this.situacao, this.ids, this.foiExcecao);
}

class Fechamento {
  final List<LinhaFechamento> linhas;
  final List<Lancamento> fora; // gastos fora das contas previstas, do maior para o menor
  final double previsto, real, resto, diaADia, falta; // falta: o que ainda pode sair no mês em andamento
  final bool parcial;
  const Fechamento(this.linhas, this.fora, this.previsto, this.real, this.resto, this.diaADia, this.parcial, this.falta);
}

/// O que o app teria previsto no dia 1º x o que aconteceu (veja calendario.fechamento no PC).
Fechamento? fechamento(List<Lancamento> lancs, int ano, int mes, DateTime hoje,
    {Set<String> categoriasFixas = fixasPadrao, List<Previsto> previstos = const [],
    List<Map<String, dynamic>> mudancas = const [],
    List<({String nome, double valor, int dia, List<dynamic>? lanc})> contas = const []}) {
  final p = projecao(lancs, ano, mes, DateTime(ano, mes, 1),
      categoriasFixas: categoriasFixas, previstos: previstos, soRecentes: true, mudancas: mudancas);
  if (p == null) return null;
  final reais = [
    for (final l in lancs)
      if (l.data.year == ano && l.data.month == mes && l.tipo == 'saida' && !l.interna) l
  ];
  final corrente = ano == hoje.year && mes == hoje.month;
  final usados = Set<Lancamento>.identity();
  final linhas = <LinhaFechamento>[];
  void linha(String nome, double previsto, List<Lancamento> achados, int dia) {
    usados.addAll(achados);
    final real = _r(achados.fold(0.0, (a, l) => a + l.valor));
    final situacao = achados.isEmpty
        ? (corrente && dia >= hoje.day - _folga ? 'ainda não veio' : 'não veio')
        : (real - previsto).abs() <= previsto * 0.1
            ? 'como previsto'
            : real > previsto
                ? 'veio maior'
                : 'veio menor';
    linhas.add(LinhaFechamento(nome, _r(previsto), real, situacao, [for (final l in achados) if (l.id != null) l.id!],
        achados.isNotEmpty && achados.every((l) => l.fixa == excecao)));
  }

  final costume = p.recorrentes.where((r) => r.tipo == 'saida' && r.grupo != 'poupanca').toList();
  for (final r in costume) {
    var livres = [for (final l in reais) if (!usados.contains(l) && _chave(l) == r.chave) l];
    if (costume.where((x) => x.chave == r.chave).length > 1 && livres.isNotEmpty) {
      livres = [livres.reduce((a, b) => (b.valor - r.valor).abs() < (a.valor - r.valor).abs() ? b : a)];
    }
    linha(r.nome, r.valor, livres, r.dia);
  }
  for (final x in p.postos) {
    if (x.tipo != 'saida') continue;
    final achado = reais.where((l) => !usados.contains(l) && (l.valor - x.valor).abs() < 0.01).firstOrNull;
    linha(x.descricao, x.valor, [?achado], x.data.day);
  }
  // cadastradas em Contas a pagar que o extrato sozinho não previa
  for (final k in contas) {
    if (linhas.any((x) => mesmoNome(k.nome, x.nome))) continue;
    final livres = [for (final l in reais) if (!usados.contains(l)) l];
    final pago = k.lanc;
    final achado = livres
            .where((l) =>
                pago != null &&
                '${_isoDia(l.data)}|${normalizar(l.descricao)}' == '${pago[0]}|${pago[1]}' &&
                (l.valor - (pago[2] as num)).abs() < 0.005)
            .firstOrNull ??
        livres.where((l) => (l.valor - k.valor).abs() < 0.01 || mesmoNome(k.nome, l.descricao)).firstOrNull;
    linha(k.nome, k.valor, [?achado], k.dia);
  }
  final guardado = {for (final r in p.recorrentes) if (r.grupo == 'poupanca') r.chave};
  final fora = [
    for (final l in reais)
      if (!usados.contains(l) && !guardado.contains(_chave(l)) && !categoriasPoupanca.contains(l.categoria)) l
  ]..sort((a, b) => b.valor.compareTo(a.valor));
  final resto = _r(fora.fold(0.0, (a, l) => a + l.valor));
  final falta = linhas.where((x) => x.situacao == 'ainda não veio').fold(0.0, (a, x) => a + x.previsto) +
      (p.diaADia > resto ? p.diaADia - resto : 0);
  return Fechamento(linhas, fora, _r(linhas.fold(0.0, (a, x) => a + x.previsto) + p.diaADia),
      _r(linhas.fold(0.0, (a, x) => a + x.real) + resto), resto, p.diaADia, corrente, _r(falta));
}

class ItemFalta {
  final String chave, nome, categoria;
  final double valor;
  final int dia;
  final bool marcado;
  final String grupo, detalhe; // um de [gruposFalta] e o porquê
  final String? conta; // a conta que se repete (o app lembra o que a pessoa marcou); null em boleto e anotado
  const ItemFalta(this.chave, this.nome, this.valor, this.dia, this.categoria, this.marcado,
      {this.grupo = 'certa', this.conta, this.detalhe = ''});
}

const gruposFalta = ['certa', 'pode', 'parou'];
const _meses = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro',
  'dezembro'
];

class Falta {
  final List<ItemFalta> itens;
  final double total, diaADia;
  final int ultimo; // dia do último gasto conhecido no mês
  final List<Juntada> juntadas;
  const Falta(this.itens, this.total, this.diaADia, this.ultimo, [this.juntadas = const []]);
}

const _folga = 4; // dias: conta que era para ter vindo antes disso provavelmente não vem (ou mudou de nome)

typedef DadosDeConta = (String tipo, double valor, String nome, String categoria, int dia);
const _diasMesmaConta = 3; // com nomes diferentes, até onde os dias podem distar e ainda ser a mesma conta
DadosDeConta _deRecorrente(ContaPrevista r) => (r.tipo, r.valor, r.nome, r.categoria, r.dia);
DadosDeConta _dePrevisto(Previsto r) => (r.tipo, r.valor, r.descricao, r.categoria, r.data.day);

/// Tira do que "costuma se repetir" o que já está em Contas a pagar (um por conta), para não contar duas
/// vezes. Devolve (o que sobrou, o que saiu).
(List<T>, List<T>) semRepetidas<T>(List<T> itens, List<Previsto> contas, DadosDeConta Function(T) dados) {
  final resto = [...itens], fora = <T>[];
  for (final c in contas) {
    if (c.substitui) continue; // já entrou no lugar de um item que foi tirado pelo nome
    final venc = c.diaVencimento ?? c.data.day;
    int? melhor;
    for (var i = 0; i < resto.length; i++) {
      final (tipo, valor, nome, categoria, dia) = dados(resto[i]);
      // sem nada no nome em comum, só é a mesma se cair em dias próximos: duas contas de mesmo valor (ou da
      // mesma categoria) em dias distantes são duas contas, e esconder uma sumiria com o gasto
      if (tipo != 'saida' || !parecida(c.valor, c.descricao, c.categoria, valor, nome, categoria)) continue;
      if (!mesmoNome(c.descricao, nome) && (dia - venc).abs() > _diasMesmaConta) continue;
      if (melhor == null || (valor - c.valor).abs() < (dados(resto[melhor]).$2 - c.valor).abs()) melhor = i;
    }
    if (melhor != null) fora.add(resto.removeAt(melhor));
  }
  return (resto, fora);
}

/// Anotado com outro nome que conta uma vez só junto com a conta que se repete.
typedef Juntada = ({int? id, String nome, String com, double valor});

/// Tira do que "costuma se repetir" o que a pessoa anotou no calendário com outro nome: mesmo valor, em dias
/// próximos. Devolve (o que sobrou, o que saiu, o que foi juntado).
(List<T>, List<T>, List<Juntada>) semAnotadas<T>(
    List<T> itens, List<Previsto> anotados, DadosDeConta Function(T) dados, int Function(T) dia) {
  final resto = [...itens], fora = <T>[], juntadas = <Juntada>[];
  for (final x in anotados) {
    if (x.contaPagar || x.separado || x.esperado) continue;
    int? melhor;
    for (var i = 0; i < resto.length; i++) {
      final (tipo, valor, _, _, _) = dados(resto[i]);
      final longe = (dia(resto[i]) - x.data.day).abs();
      if (tipo != x.tipo || longe > 3 || (valor - x.valor).abs() >= 0.01) continue;
      if (melhor == null || longe < (dia(resto[melhor]) - x.data.day).abs()) melhor = i;
    }
    if (melhor != null) {
      final r = resto.removeAt(melhor);
      fora.add(r);
      juntadas.add((id: x.id, nome: x.descricao, com: dados(r).$3, valor: _r(x.valor)));
    }
  }
  return (resto, fora, juntadas);
}

/// O que ainda falta sair no mês corrente, para a pessoa conferir (veja calendario.falta_pagar no PC).
/// Devolve null se não há histórico para saber o que se repete.
Falta? faltaPagar(List<Lancamento> lancs, int ano, int mes, DateTime hoje,
    {Set<String> categoriasFixas = fixasPadrao,
    List<Previsto> previstos = const [],
    Set<String> tirados = const {},
    Map<String, double> valores = const {},
    Set<String> marcados = const {},
    Map<String, bool> lembra = const {},
    List<Map<String, dynamic>> mudancas = const []}) {
  if (ano != hoje.year || mes != hoje.month) return null;
  final p = projecao(lancs, ano, mes, hoje, categoriasFixas: categoriasFixas, mudancas: mudancas);
  if (p == null || p.base.length < 2) return null;
  final base = p.base;
  bool noMes(DateTime d) => d.year == ano && d.month == mes;
  final saidas = [
    for (final l in lancs)
      if (noMes(l.data) && l.tipo == 'saida' && !l.interna && l.data.day <= hoje.day) l
  ];
  final ultimo = saidas.isEmpty ? hoje.day : saidas.map((l) => l.data.day).reduce((a, b) => a > b ? a : b);
  final rotina = _rotina(lancs);
  final feitos = <String, int>{};
  for (final l in lancs) {
    if (noMes(l.data) && l.tipo == 'saida' && rotina[l] != false) feitos[_chave(l)] = (feitos[_chave(l)] ?? 0) + 1;
  }
  final itens = <ItemFalta>[];
  void item(String chave, String nome, double valor, int dia, String categoria,
      {String grupo = 'certa', String? conta, String detalhe = ''}) {
    final antes = lembra[conta];
    if (antes != null && grupo != 'parou') {
      // o que a pessoa marcou ou tirou antes vale nos outros meses
      (grupo, detalhe) = antes ? ('certa', 'você marcou antes') : ('pode', 'você tirou antes');
    }
    itens.add(ItemFalta(chave, nome, _r(valores[chave] ?? valor), dia, categoria,
        marcados.contains(chave) || (grupo == 'certa' && !tirados.contains(chave)),
        grupo: grupo, conta: conta, detalhe: detalhe));
  }

  final contasDoMes = [for (final x in previstos) if (x.contaPagar && noMes(x.data)) x];
  final aMostrar = [
    for (final x in previstos) if (x.tipo == 'saida' && noMes(x.data) && x.data.day >= ultimo - _folga) x
  ];
  final (esperadas, _, juntadas) = semAnotadas(
      semRepetidas(p.recorrentes, contasDoMes, _deRecorrente).$1, aMostrar, _deRecorrente, (r) => r.dia);
  // o histórico de cada conta nos meses que a projeção olha (sem os pedidos extras)
  final historia = <String, Map<(int, int), List<Lancamento>>>{};
  for (final l in lancs) {
    final m = (l.data.year, l.data.month);
    if (l.tipo == 'saida' && !l.interna && rotina[l] != false && l.fixa != excecao && (base.contains(m) || noMes(l.data))) {
      historia.putIfAbsent(_chave(l), () => {}).putIfAbsent(m, () => []).add(l);
    }
  }
  List<T> ultimos<T>(List<T> v, int n) => v.skip(v.length > n ? v.length - n : 0).toList();

  (String, String, int) classificar(String chave) {
    final porMes = historia[chave] ?? const <(int, int), List<Lancamento>>{};
    final vieram = [for (final m in base) if (porMes.containsKey(m)) m];
    final recentes = [for (final m in ultimos(base, 3)) if (porMes.containsKey(m)) m];
    final quantos = [for (final m in recentes.isEmpty ? vieram : recentes) porMes[m]!.length]..sort();
    final vezes = quantos.isEmpty ? 1 : quantos[quantos.length ~/ 2];
    if (vieram.isNotEmpty && ![...ultimos(base, 2), (ano, mes)].any(porMes.containsKey)) {
      return ('parou', 'nada desde ${_meses[vieram.last.$2 - 1]}', vezes);
    }
    final ultima = vieram.isEmpty ? '' : ' · última em ${_meses[vieram.last.$2 - 1]}';
    if (vezes > 1) return ('pode', 'várias vezes por mês', vezes);
    if (recentes.length < ultimos(base, 3).length) return ('pode', 'não é todo mês$ultima', vezes);
    final v = [for (final m in recentes) porMes[m]!.first.valor];
    final cat = porMes[recentes.last]!.first.categoria;
    final variacao = v.reduce((a, b) => a > b ? a : b) - v.reduce((a, b) => a < b ? a : b);
    if (cat == 'Cartão de crédito' || categoriasFixas.contains(cat) || variacao <= _estavel * _mediana(v)) {
      return ('certa', 'todo mês', vezes);
    }
    return ('pode', 'o valor varia$ultima', vezes);
  }

  // várias vezes no mês: uma linha só, com o que ainda costuma faltar
  void varias(String chave, String nome, int dia, String categoria) {
    final porMes = historia[chave] ?? const <(int, int), List<Lancamento>>{};
    final totais = ultimos(
        [for (final m in base) if (porMes.containsKey(m)) porMes[m]!.fold(0.0, (a, l) => a + l.valor)], 3);
    if (totais.isEmpty || contasDoMes.any((c) => mesmoNome(c.descricao, nome))) return;
    final falta = _mediana(totais) - (porMes[(ano, mes)] ?? const <Lancamento>[]).fold(0.0, (a, l) => a + l.valor);
    if (falta >= 0.01) {
      item('$chave|g', nome, falta, dia, categoria,
          grupo: 'pode', conta: chave, detalhe: 'várias vezes por mês · costuma somar');
    }
  }

  final agrupadas = <String>{};
  final minimoMeses = base.length < 3 ? base.length : 3;
  for (final r in esperadas) {
    if (r.tipo != 'saida' || r.grupo == 'poupanca' || agrupadas.contains(r.chave)) continue;
    final (grupo, detalhe, vezes) = classificar(r.chave);
    if (vezes > 1 && grupo != 'parou') {
      if (r.meses >= minimoMeses) {
        agrupadas.add(r.chave);
        final dia = [for (final x in esperadas) if (x.chave == r.chave) x.dia].reduce((a, b) => a > b ? a : b);
        varias(r.chave, r.nome, dia, r.categoria);
      }
      continue;
    }
    if ((feitos[r.chave] ?? 0) > 0) {
      feitos[r.chave] = feitos[r.chave]! - 1;
      continue;
    }
    if (r.meses >= minimoMeses && r.dia >= ultimo - _folga) {
      item('${r.chave}|${r.diaMeio}', r.nome, r.valor, r.dia, r.categoria, grupo: grupo, conta: r.chave, detalhe: detalhe);
    }
  }
  // PIX para a mesma pessoa várias vezes no mês em dias sem padrão (a projeção não os mostra)
  final naProjecao = {for (final r in p.recorrentes) r.chave};
  for (final e in historia.entries) {
    final antes = [for (final m in base) if (e.value[m] != null) e.value[m]!];
    if (naProjecao.contains(e.key) || base.length < 4 || antes.length < base.length - 1) continue;
    if ((antes.last.last.pessoa ?? '').isEmpty) continue;
    final todos = [for (final v in antes) ...v];
    final vezes = <double, int>{};
    for (final l in todos) {
      vezes[_r(l.valor)] = (vezes[_r(l.valor)] ?? 0) + 1;
    }
    if (vezes.values.reduce((a, b) => b > a ? b : a) < 0.7 * todos.length) continue;
    if (_mediana([for (final v in antes) v.length]) > 1) {
      final ultimoPix = todos.reduce((a, b) => b.data.isAfter(a.data) ? b : a);
      varias(e.key, 'PIX para ${ultimoPix.pessoa}', _diasNoMes(ano, mes), ultimoPix.categoria);
    }
  }
  for (final x in contasDoMes) {
    // o que está em Contas a pagar e sem marcar, falta (seja qual for o dia)
    if (!x.paga) item(x.chaveFalta, x.descricao, x.valor, x.data.day, x.categoria);
  }
  final usados = <int>{};
  for (final x in previstos) {
    if (x.contaPagar || x.tipo != 'saida' || !noMes(x.data) || x.data.day < ultimo - _folga) continue;
    var pago = -1;
    for (var i = 0; i < saidas.length; i++) {
      if (!usados.contains(i) && saidas[i].data.day >= x.data.day - 2 && (saidas[i].valor - x.valor).abs() < 0.01) {
        pago = i;
        break;
      }
    }
    if (pago >= 0) {
      usados.add(pago);
      continue;
    }
    item('previsto|${x.id}', x.descricao, x.valor, x.data.day, x.categoria);
  }
  int ordem(ItemFalta i) => gruposFalta.indexOf(i.grupo);
  itens.sort((a, b) => ordem(a) != ordem(b)
      ? ordem(a).compareTo(ordem(b))
      : a.dia != b.dia
          ? a.dia.compareTo(b.dia)
          : b.valor.compareTo(a.valor));
  final dias = _diasNoMes(ano, mes);
  return Falta(itens, _r(itens.where((i) => i.marcado).fold(0.0, (a, i) => a + i.valor)),
      _r(p.diaADia * (dias - ultimo) / dias), ultimo, juntadas);
}

/// O que está fora da lista do que falta (desmarcado, "pode acontecer" sem marcar, parou de vir) ou foi corrigido
/// nela vale também no calendário.
List<Previsto> ajustarEsperados(List<Previsto> esperados, Set<String> tirados, Map<String, double> valores,
    [Falta? falta]) {
  final itens = {for (final i in falta?.itens ?? const <ItemFalta>[]) i.chave: i};
  final juntas = {for (final i in itens.values) if (i.chave.endsWith('|g')) i.conta: i};
  Previsto com(Previsto e, double valor, String chave) => Previsto(
      data: e.data, descricao: e.descricao, valor: valor, tipo: e.tipo, categoria: e.categoria, esperado: true,
      chaveFalta: chave, quando: e.quando);
  final out = <Previsto>[];
  final postas = <String>{};
  for (final e in esperados) {
    final chave = e.chaveFalta;
    final corte = chave.lastIndexOf('|');
    final conta = corte < 0 ? '' : chave.substring(0, corte);
    final junta = e.tipo == 'saida' ? juntas[conta] : null;
    if (junta != null) {
      // várias vezes no mês: vale a linha da lista, uma vez só
      if (junta.marcado && postas.add(conta)) out.add(com(e, junta.valor, junta.chave));
      continue;
    }
    final item = e.tipo == 'saida' ? itens[chave] : null;
    if (item != null ? !item.marcado : tirados.contains(chave)) continue;
    out.add(valores.containsKey(chave) ? com(e, valores[chave]!, chave) : e);
  }
  return out;
}

/// Junta o que o calendário precisa do banco: o mês escolhido e a projeção do seguinte.
/// No mês de hoje: o que costuma entrar ou sair todo mês (pelos 6 meses anteriores), cai depois de hoje
/// e ainda não veio. Entra no saldo previsto dos dias que não chegaram (ex.: o PIX de todo fim de mês).
List<Previsto> esperadosDoMes(List<Lancamento> lancs, int ano, int mes, DateTime hoje,
    {Set<String> categoriasFixas = fixasPadrao, List<Map<String, dynamic>> mudancas = const []}) {
  if (ano != hoje.year || mes != hoje.month || hoje.day >= _diasNoMes(ano, mes)) return const [];
  final p = projecao(lancs, ano, mes, hoje, categoriasFixas: categoriasFixas, mudancas: mudancas);
  if (p == null) return const [];
  final feitos = <(String, String), int>{};
  final rotina = _rotina(lancs);
  for (final l in lancs) {
    if (l.data.year != ano || l.data.month != mes || l.interna || rotina[l] == false) continue;
    final k = (l.tipo, _chave(l));
    feitos[k] = (feitos[k] ?? 0) + 1;
  }
  final vistos = <(String, String), int>{};
  final out = <Previsto>[];
  for (final r in p.recorrentes) {
    final k = (r.tipo, r.chave);
    vistos[k] = (vistos[k] ?? 0) + 1;
    if (vistos[k]! <= (feitos[k] ?? 0) || r.dia <= hoje.day) continue;
    out.add(Previsto(
        data: DateTime(ano, mes, r.dia), descricao: r.nome, valor: r.valor, tipo: r.tipo, categoria: r.categoria,
        esperado: true, chaveFalta: '${r.chave}|${r.diaMeio}', quando: r.quando));
  }
  return out;
}

typedef ItemFuturo = ({
  int dia,
  String nome,
  double valor,
  String categoria,
  String origem,
  String tipo,
  Map<String, dynamic>? ref, // o que dá para editar (fatura e lançado não)
});

class MesFuturo {
  final List<ItemFuturo> entradas, contas;
  final double diaADia;
  final List<Juntada> juntadas;
  const MesFuturo(this.entradas, this.contas, this.diaADia, [this.juntadas = const []]);
  double get totalEntradas => _r(entradas.fold(0.0, (a, x) => a + x.valor));
  double get totalContas => _r(contas.fold(0.0, (a, x) => a + x.valor));
  double get sobra => _r(totalEntradas - totalContas);
}

/// O que se espera de um mês que ainda não chegou (igual ao calendario.mes_futuro do computador): entradas de
/// costume, contas fixas, boletos, o que a pessoa anotou e a fatura do cartão. [faturas]: as já importadas. Null se não há nada.
MesFuturo? mesFuturo(List<Lancamento> lancs, int ano, int mes, DateTime hoje,
    {Set<String> categoriasFixas = fixasPadrao,
    List<Previsto> previstos = const [],
    List<FaturaPrevista> faturas = const [],
    List<Map<String, dynamic>> mudancas = const [], (double, double)? parcelas}) {
  bool doMes(DateTime d) => d.year == ano && d.month == mes;
  final p = projecao(lancs, ano, mes, hoje,
      categoriasFixas: categoriasFixas, previstos: previstos, soRecentes: true, mudancas: mudancas,
      parcelas: parcelas, faturas: faturas);
  final lancados = [for (final l in lancs) if (doMes(l.data) && !l.interna) l];
  final ja = {for (final l in lancados) (l.tipo, _chave(l))};
  final anotados = [for (final x in previstos) if (doMes(x.data) && !x.paga) x];
  final fats = [for (final f in faturas) if (doMes(f.vencimento)) f];
  if (p == null && anotados.isEmpty && fats.isEmpty && lancados.isEmpty) return null;
  final entradas = <ItemFuturo>[], contas = <ItemFuturo>[];
  void por(String tipo, int dia, String nome, double valor, String categoria, String origem,
          [Map<String, dynamic>? ref]) =>
      (tipo == 'entrada' ? entradas : contas).add(
          (dia: dia, nome: nome, valor: _r(valor), categoria: categoria, origem: origem, tipo: tipo, ref: ref));
  for (final r in p?.recorrentes ?? const <ContaPrevista>[]) {
    if (ja.contains((r.tipo, r.chave))) continue;
    por(r.tipo, r.dia, r.nome, r.valor, r.categoria, 'todo mês',
        {'tipo': r.tipo, 'chave': r.chave, 'dia_meio': r.diaMeio});
  }
  for (final x in anotados) {
    por(x.tipo, x.data.day, x.descricao, x.valor, x.categoria, x.contaPagar ? 'boleto' : 'anotado',
        !x.contaPagar
            ? {'previsto': x.id}
            : x.chaveFalta.contains(':')
                ? {'conta': x.chaveFalta.split(':')[1]}
                : null);
  }
  for (final l in lancados) {
    por(l.tipo, l.data.day, nomeCurto(l.descricao), l.valor, l.categoria, 'lançado');
  }
  for (final f in trocarPorFaturas(const <ContaPrevista>[], _deRecorrente, (r) => r.chave, anotados, fats, ano, mes).$3) {
    por('saida', f.vencimento.day, f.nome, f.valor, _cartao, 'fatura');
  }
  int ordem(ItemFuturo a, ItemFuturo b) => a.dia != b.dia ? a.dia - b.dia : b.valor.compareTo(a.valor);
  entradas.sort(ordem);
  contas.sort(ordem);
  return MesFuturo(entradas, contas, p?.diaADia ?? 0, p?.juntadas ?? const []);
}

/// (primeiro dia negativo, pior dia, quanto) daqui para a frente, ou null. Só com o saldo do banco.
(DateTime, DateTime, double)? vaiFaltar(MesCalendario cal) {
  if (!cal.saldoDaConta) return null;
  final ruins = [for (final d in cal.dias) if (d.projetado && (d.saldo ?? 0) < 0) d];
  if (ruins.isEmpty) return null;
  final pior = ruins.reduce((a, b) => b.saldo! < a.saldo! ? b : a);
  return (ruins.first.dia, pior.dia, pior.saldo!);
}

/// O mesmo aviso do programa do computador, para o Início.
Future<String?> avisoVaiFaltar(Banco b, {DateTime? hoje}) async {
  final h = hoje ?? DateTime.now();
  final falta = vaiFaltar((await calendarioDoMes(b, h.year, h.month, hoje: h)).$1);
  if (falta == null) return null;
  final (primeiro, pior, quanto) = falta;
  return 'Pelo previsto, o saldo fica negativo a partir de ${dataCurta(primeiro)} e chega a ${brl(quanto)} '
      'em ${dataCurta(pior)}.';
}

Future<(MesCalendario, Projecao?)> calendarioDoMes(Banco b, int ano, int mes, {int? contaId, DateTime? hoje}) async {
  final h = hoje ?? DateTime.now();
  var contas = await b.contas();
  final escolhido = DateTime(ano, mes, 1);
  // o mês que ainda não chegou é mostrado pela projeção, partindo de como o mês de hoje fecha
  final futuro = escolhido.isAfter(DateTime(h.year, h.month, 1));
  if (futuro) (ano, mes) = (h.year, h.month);
  if (contaId != null) contas = contas.where((c) => c.id == contaId).toList();
  // desde o mais antigo entre: 4 meses antes e a data do saldo de cada conta (para andar o saldo até o mês)
  var ini = DateTime(1900, 1, 1); // tudo: sem saldo do banco, o saldo acumulado vem de todos os meses
  for (final c in contas) {
    if (c.saldoData != null && c.saldoData!.isBefore(ini)) ini = DateTime(c.saldoData!.year, c.saldoData!.month, 1);
  }
  var fim = DateTime(ano, mes + 1, 1);
  for (final c in contas) {
    if (c.saldoData != null && !c.saldoData!.isBefore(fim)) fim = DateTime(c.saldoData!.year, c.saldoData!.month + 1, 1);
  }
  final lancs = await b.lancamentosEntre(ini, fim, contaId: contaId);
  final prev = [
    ...await b.previstos(contaId: contaId),
    if (contaId == null) ...await cp.previstos(b, ano, mes, h)
  ];
  Future<List<Previsto>> doMesDe(DateTime m) async => [
        ...await b.previstos(contaId: contaId),
        if (contaId == null) ...await cp.previstos(b, m.year, m.month, h)
      ];
  final (tirados, valores) = await b.ajustesFalta(ano, mes);
  final fixas = await b.categoriasFixas();
  final mud = await cp.mudancas(b);
  final (marcados, lembra) = await b.marcasFalta(ano, mes);
  final esperados = ajustarEsperados(
      esperadosDoMes(lancs, ano, mes, h, categoriasFixas: fixas, mudancas: mud), tirados, valores,
      faltaPagar(lancs, ano, mes, h,
          categoriasFixas: fixas, previstos: prev, tirados: tirados, valores: valores, marcados: marcados,
          lembra: lembra, mudancas: mud));
  final cal = diasDoMes(lancs, ano, mes, contas, hoje: h, previstos: [...prev, ...esperados]);
  final faturas = contaId == null ? await b.faturasPrevistas() : const <FaturaPrevista>[];
  var prox = DateTime(ano, mes + 1, 1);
  var inicio = cal.saldoPrevistoFim;
  while (futuro && prox.isBefore(escolhido)) {
    final meio = projecao(lancs, prox.year, prox.month, h,
        saldoInicio: inicio, previstos: await doMesDe(prox), soRecentes: true, categoriasFixas: fixas, mudancas: mud,
        parcelas: contaId == null ? await b.parcelasDoMes(prox.year, prox.month) : null,
        faturas: faturas);
    inicio = meio?.saldoFim ?? inicio;
    prox = DateTime(prox.year, prox.month + 1, 1);
  }
  final p = projecao(lancs, prox.year, prox.month, h,
      saldoInicio: inicio, previstos: await doMesDe(prox), soRecentes: true, categoriasFixas: fixas, mudancas: mud,
      parcelas: contaId == null ? await b.parcelasDoMes(prox.year, prox.month) : null,
        faturas: faturas);
  return (cal, p);
}

String _isoDia(DateTime d) => d.toIso8601String().substring(0, 10);
