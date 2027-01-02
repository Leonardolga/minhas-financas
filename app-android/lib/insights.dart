// Análises do mês: o que fugiu do normal, contas fixas, parcelas que vêm por aí, previsão e onde economizar.
import 'painel_dados.dart';
import 'banco.dart';
import 'contas_pagar.dart' as cp;
import 'calendario.dart';
import 'formato.dart';
import 'nomes.dart';

class ForaDoNormal {
  final String categoria;
  final double gasto, media;
  const ForaDoNormal(this.categoria, this.gasto, this.media);
  double get acima => gasto - media;
  double get pct => media <= 0 ? 1 : acima / media;
}

class Previsao {
  final double jaGasto, previsto, media;
  final bool semHistorico; // sem mês anterior: não dá para prever
  final Falta? falta; // com histórico, a previsão é o já gasto mais o que falta pagar
  const Previsao(this.jaGasto, this.previsto, this.media, [this.falta, this.semHistorico = false]);

  /// Quanto do que falta pagar é fatura cujas compras já estão no que foi gasto (não soma de novo).
  double get naFatura => falta == null ? 0 : ((jaGasto + falta!.total - previsto) * 100).round() / 100;
  String get avisoFatura => naFatura > 0
      ? 'Do que falta, ${brl(naFatura)} é a fatura do cartão, que já está no que foi gasto.'
      : '';
}

class Dica {
  final String titulo, texto;
  final double economia; // por mês, aproximada
  const Dica(this.titulo, this.texto, this.economia);
}

class Insights {
  final List<ForaDoNormal> foraDoNormal;
  final List<(String, double)> fixas;
  final List<(String, String, double, int)> parcelas;
  final Map<String, double> parcelasPorMes; // "jan/2027" → valor
  final Previsao? previsao;
  final List<Dica> dicas;
  final double poupancaAno;
  const Insights(this.foraDoNormal, this.fixas, this.parcelas, this.parcelasPorMes, this.previsao, this.dicas,
      this.poupancaAno);
}

const _semDicas = {'Moradia', 'Saúde', 'Farmácia', 'Educação', 'Cartão de crédito', 'Poupança', 'PIX'};

Future<Insights> calcularInsights(Banco b, int ano, int mes, {DateTime? hoje}) async {
  hoje ??= DateTime.now();
  final atual = await b.resumo(ano, mes);
  final media = await b.mediaGastos(ano, mes);

  // 1. categorias bem acima da média dos 3 meses anteriores (≥30% e ≥ R$ 50)
  final fora = <ForaDoNormal>[];
  atual.saidasPorCategoria.forEach((cat, v) {
    final m = media[cat] ?? 0;
    if (cat == 'Poupança' || m <= 0) return;
    if (v - m >= 50 && (v - m) / m >= .3) fora.add(ForaDoNormal(cat, v, m));
  });
  fora.sort((a, b) => b.acima.compareTo(a.acima));

  // 2. contas fixas
  final fixas = await b.contasQueSeRepetem(ano, mes);

  // 3. parcelas que ainda vão cair
  final parcelas = await b.parcelasFuturas();
  final porMes = <String, double>{};
  for (final (_, _, valor, faltam) in parcelas) {
    for (var i = 1; i <= faltam && i <= 12; i++) {
      final d = DateTime(hoje.year, hoje.month + i, 1);
      final k = '${meses[d.month - 1].substring(0, 3).toLowerCase()}/${d.year}';
      porMes[k] = (porMes[k] ?? 0) + valor;
    }
  }

  // 4. previsão (só para o mês corrente): ritmo do mês misturado com a média, pesando mais o ritmo no fim
  Previsao? prev;
  if (ano == hoje.year && mes == hoje.month) {
    final dias = DateTime(ano, mes + 1, 0).day;
    // o extrato costuma estar dias atrás: a conta vai até o último gasto conhecido, não até hoje
    var dia = 0;
    for (final l in await b.lancamentos(ano, mes)) {
      if (l.tipo == 'saida' && !l.interna && l.data.day <= hoje.day && l.data.day > dia) dia = l.data.day;
    }
    if (dia == 0 || hoje.day - dia <= 3) dia = hoje.day; // poucos dias sem gasto é normal
    final gasto = atual.saidas - (atual.saidasPorCategoria['Poupança'] ?? 0);
    final mediaTotal = media.entries.where((e) => e.key != 'Poupança').fold<double>(0, (a, e) => a + e.value);
    if (mediaTotal > 0 || gasto > 0) {
      final p = (dia / dias) * (dia / dias) * (dia / dias);
      final ritmo = p * (gasto / dia) + (1 - p) * (mediaTotal / dias);
      final (tirados, valores) = await b.ajustesFalta(ano, mes);
      final (marcados, lembra) = await b.marcasFalta(ano, mes);
      final falta = faltaPagar(await b.lancamentosEntre(DateTime(1900), DateTime(ano, mes + 1, 1)), ano, mes, hoje,
          previstos: [...await b.previstos(), ...await cp.previstos(b, ano, mes, hoje)], tirados: tirados, valores: valores,
          marcados: marcados, lembra: lembra,
          categoriasFixas: await b.categoriasFixas(), mudancas: await cp.mudancas(b));
      // a fatura em aberto já está no que foi gasto: o pagamento dela, que está na lista, não soma de novo
      final resta = falta == null ? 0.0 : falta.total - cartaoJaContado(falta.itens, await b.faturasPrevistas(), ano, mes);
      // sem mês anterior para comparar, esticar os primeiros dias seria chute
      prev = media.isEmpty
          ? Previsao(gasto, gasto + resta, 0, falta, true)
          : falta != null
              ? Previsao(gasto, gasto + resta, mediaTotal, falta)
              : Previsao(gasto, gasto + ritmo * (dias - dia), mediaTotal);
    }
  }

  // 5. onde dá para economizar
  final dicas = <Dica>[];
  final assin = atual.saidasPorCategoria['Assinaturas'] ?? media['Assinaturas'] ?? 0;
  if (assin > 0) {
    dicas.add(Dica('Assinaturas', 'Você gasta ${brl(assin)} por mês com assinaturas. Cancelar uma que usa pouco '
        'costuma economizar uns 30%.', assin * .3));
  }
  final ifood = (await b.lancamentos(ano, mes)).where((l) => normalizar(l.descricao).contains('IFOOD') ||
      normalizar(l.descricao).startsWith('IFD')).fold<double>(0, (a, l) => a + l.valor);
  if (ifood > 0) {
    dicas.add(Dica('Delivery', 'Foram ${brl(ifood)} em delivery neste mês. Pedir metade das vezes economiza '
        '${brl(ifood / 2)}.', ifood / 2));
  }
  for (final f in fora.where((f) => !_semDicas.contains(f.categoria)).take(3)) {
    dicas.add(Dica(f.categoria, '${f.categoria} está ${(f.pct * 100).round()}% acima do normal '
        '(${brl(f.gasto)} contra ${brl(f.media)} de média). Voltar à média economiza ${brl(f.acima)}.', f.acima));
  }
  final variaveis = atual.saidasPorCategoria.entries
      .where((e) => !_semDicas.contains(e.key) && !fixas.any((x) => normalizar(x.$1) == normalizar(e.key)))
      .fold<double>(0, (a, e) => a + e.value);
  if (variaveis > 0) {
    dicas.add(Dica('Meta de 10%', 'Cortando 10% dos gastos do dia a dia você guarda ${brl(variaveis * .1)} por mês '
        '(${brl(variaveis * 1.2)} por ano).', variaveis * .1));
  }

  // 6. poupança do ano
  var poup = 0.0;
  for (var m = 1; m <= 12; m++) {
    poup += (await b.resumo(ano, m)).saidasPorCategoria['Poupança'] ?? 0;
  }
  return Insights(fora, fixas, parcelas, porMes, prev, dicas, poup);
}

// ---------------------------------------------------------------- gastos detalhados
/// Um gasto do mês já com a fatura do cartão aberta em itens (no lugar do pagamento "Cartão de crédito").
const excecao = 2; // lancamentos.fixa: foi exceção (fica fora das projeções)

/// A mesma pergunta ("Esse gasto é"), com as mesmas respostas, em todas as telas.
/// A explicação do "?" ao lado de "Esse gasto é" / "Essa entrada é", igual à do programa.
String ajudaFrequencia(String tipo) => tipo == 'entrada'
    ? 'Todo mês: a previsão conta com esse dinheiro. Dia a dia ou Só desta vez: fica nos totais, mas a previsão '
        'não conta com ele.'
    : 'Todo mês: conta fixa, a previsão espera que venha de novo. Dia a dia: compra fora da rotina. Só desta vez: '
        'fica nos totais, mas fora das previsões.';

const frequencias = <(int?, String)>[
  (null, 'Deixar o app decidir'),
  (1, 'Todo mês'),
  (0, 'Dia a dia'),
  (excecao, 'Só desta vez'),
];

class Gasto {
  final DateTime data;
  final String descricao, categoria, pessoa, parcela;
  final double valor;
  final int? marca; // escolha da pessoa: 1 fixa, 0 dia a dia
  const Gasto(this.data, this.descricao, this.valor, this.categoria, {this.pessoa = '', this.parcela = '', this.marca});
}

const categoriasPoupanca = {'Poupança', 'Provável poupança'};
const fixasPadrao = {
  'Moradia', 'Internet/Celular', 'Assinaturas', 'Educação', 'Contas e serviços', 'Seguro', 'Aluguel',
  'Condomínio', 'Plano de saúde',
};
const variaveisSempre = {
  'Mercado', 'Alimentação', 'Transporte', 'Compras', 'Farmácia', 'Lazer e restaurantes', 'Restaurante',
  'Combustível', 'Mercado Livre',
};

// "Parecido": até 30% no valor e 6 dias no dia do mês.
const folgaValor = .3, _folgaDia = 6;
typedef ItemRotina = (String? chave, DateTime data, double valor, int? marca);

/// A compra que se repete (um valor e um dia parecidos em pelo menos 3 meses).
((int, double, int)?, Set<int>) _contaDoMes(List<ItemRotina> itens, List<List<int>> meses) {
  (int, double, int)? melhor;
  var achados = <int>{};
  if (meses.length < 3) return (melhor, achados);
  // cada mês ordenado por valor: só olha os de valor parecido, em vez do mês inteiro a cada compra
  final ordenados = [
    for (final doMes in meses) [...doMes]..sort((a, b) => itens[a].$3.compareTo(itens[b].$3))
  ];
  for (final a in meses.expand((m) => m)) {
    final (_, da, va, _) = itens[a];
    if (va < 50) continue;
    final achou = <int>[];
    var confusos = 0;
    final folga = va * folgaValor;
    for (final doMes in ordenados) {
      var ini = 0, fim = doMes.length;
      while (ini < fim) {
        final meio = (ini + fim) >> 1;
        itens[doMes[meio]].$3 < va - folga - 0.01 ? ini = meio + 1 : fim = meio;
      }
      final iguais = <int>[];
      for (var i = ini; i < doMes.length && itens[doMes[i]].$3 <= va + folga + 0.01; i++) {
        if ((itens[doMes[i]].$3 - va).abs() <= folga) iguais.add(doMes[i]);
      }
      if (iguais.length > 1) {
        confusos++; // várias compras parecidas no mês: é compra frequente, não conta do mês
      } else if (iguais.length == 1 && (itens[iguais.first].$2.day - da.day).abs() <= _folgaDia) {
        achou.add(iguais.first);
      }
    }
    if (achou.length >= 3 &&
        confusos < achou.length &&
        (melhor == null || achou.length > melhor.$1 || (achou.length == melhor.$1 && va > melhor.$2))) {
      final dias = [for (final n in achou) itens[n].$2.day]..sort();
      melhor = (achou.length, va, dias[dias.length ~/ 2]);
      achados = achou.toSet();
    }
  }
  return (melhor, achados);
}

/// Igual ao PC (insights.separar_rotina): na mesma loja ou pessoa, separa a compra de todo mês dos pedidos
/// extras. true = conta do mês, false = extra, null = sem opinião (vale a regra de sempre).
List<bool?> separarRotina(List<ItemRotina> itens) {
  final saida = List<bool?>.filled(itens.length, null);
  final grupos = <String, List<int>>{};
  for (var n = 0; n < itens.length; n++) {
    final chave = itens[n].$1;
    if (chave != null && chave.isNotEmpty) grupos.putIfAbsent(chave, () => []).add(n);
  }
  for (final ns in grupos.values) {
    final meses = <(int, int), List<int>>{};
    for (final n in ns) {
      meses.putIfAbsent((itens[n].$2.year, itens[n].$2.month), () => []).add(n);
    }
    if (ns.length > meses.length) {
      final (melhor, achados) = _contaDoMes(itens, meses.values.toList());
      // se o resto também se repete todo mês, são várias compras de rotina: fica a regra de sempre
      final resto = [for (final m in meses.values) [for (final n in m) if (!achados.contains(n)) n]];
      if (melhor != null && _contaDoMes(itens, resto).$1 == null) {
        final (_, va, dia) = melhor;
        for (final doMes in meses.values) {
          final perto = [
            for (final n in doMes)
              if ((itens[n].$3 - va).abs() <= va * folgaValor && (itens[n].$2.day - dia).abs() <= _folgaDia) n
          ]..sort((a, b) => (itens[a].$3 - va).abs().compareTo((itens[b].$3 - va).abs()));
          for (final n in doMes) {
            saida[n] = perto.isNotEmpty && n == perto.first;
          }
        }
      }
    }
    final marcados = [for (final n in ns) if (itens[n].$4 != null) (itens[n].$3, itens[n].$4 == 1)];
    if (marcados.isEmpty) continue;
    for (final n in ns) {
      var marca = itens[n].$4 == null ? null : itens[n].$4 == 1;
      if (marca == null) {
        final valor = itens[n].$3;
        final perto = marcados.reduce((a, b) => (b.$1 - valor).abs() < (a.$1 - valor).abs() ? b : a);
        if ((valor - perto.$1).abs() <= perto.$1 * folgaValor) marca = perto.$2;
      }
      if (marca != null) saida[n] = marca;
    }
  }
  return saida;
}

Future<List<Gasto>> gastosDoMes(Banco b, int ano, int mes) async {
  final itens = await b.itensFaturasDoMes(ano, mes);
  final lancs = await b.lancamentos(ano, mes);
  final daFatura = await b.idsDePagamentoDeFatura();
  return [
    for (final l in lancs)
      if (l.tipo == 'saida' && !l.interna && !daFatura.contains(l.id))
        Gasto(l.data, l.descricao, l.valor, l.categoria, pessoa: l.pessoa ?? '', marca: l.fixa == excecao ? null : l.fixa),
    for (final i in itens) Gasto(i.data, i.descricao, i.valor, i.categoria, parcela: i.parcela),
  ];
}


/// Nome para reconhecer a mesma cobrança em meses diferentes (no PIX vale a pessoa).
// nomes parecidos da mesma empresa contam como um (mesmo nome do _chave_recorrente do computador)
String chaveRecorrente(Gasto g) {
  final chave = chaveNome(g.descricao, g.pessoa);
  return apelidosNomes[chave] ?? chave;
}

// ---------------------------------------------------------------- cobranças para conferir
class Cobranca {
  final String tipo; // dobro, acima, nova
  final String nome, categoria, texto;
  final double valor;
  const Cobranca(this.tipo, this.nome, this.valor, this.categoria, this.texto);
}

double _mediana(List<double> v) {
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// Cobrança em dobro (mesmo nome e valor em até 3 dias), conta bem acima do normal (≥30% e ≥R$ 20
/// acima da mediana dos meses anteriores) e assinatura nova. Igual ao computador.
Future<List<Cobranca>> cobrancasParaConferir(Banco b, int ano, int mes, {int janela = 6}) async {
  final atual = await gastosDoMes(b, ano, mes);
  if (atual.isEmpty) return [];
  final avisos = <Cobranca>[];
  // 1. em dobro (PIX para pessoa fica de fora: pagar duas vezes a mesma pessoa é comum)
  final grupos = <String, List<Gasto>>{};
  for (final g in atual) {
    // estorno/devolução (valor negativo) não é cobrança
    if (g.pessoa.isNotEmpty || g.parcela.isNotEmpty || g.valor <= 0 || categoriasPoupanca.contains(g.categoria)) continue;
    final d = normalizar(g.descricao);
    if (d.isEmpty) continue;
    grupos.putIfAbsent('$d|${g.valor.toStringAsFixed(2)}', () => []).add(g);
  }
  for (final gr in grupos.values) {
    if (gr.length < 2) continue;
    final datas = gr.map((g) => g.data).toList()..sort();
    var perto = false;
    for (var i = 1; i < datas.length; i++) {
      if (datas[i].difference(datas[i - 1]).inDays <= 3) perto = true;
    }
    if (perto) {
      avisos.add(Cobranca('dobro', gr.first.descricao, gr.first.valor, gr.first.categoria,
          'apareceu ${gr.length} vezes com o mesmo valor em poucos dias'));
    }
  }
  // histórico por nome
  final porMes = <String, Map<int, List<double>>>{};
  var mesesComDados = 0;
  for (var i = 1; i <= janela; i++) {
    final d = DateTime(ano, mes - i, 1);
    final gs = await gastosDoMes(b, d.year, d.month);
    if (gs.isNotEmpty) mesesComDados++;
    for (final g in gs) {
      if (g.parcela.isNotEmpty) continue;
      final k = chaveRecorrente(g);
      if (k.isEmpty) continue;
      porMes.putIfAbsent(k, () => {}).putIfAbsent(i, () => []).add(g.valor);
    }
  }
  final doMes = <String, List<Gasto>>{};
  for (final g in atual) {
    if (g.parcela.isNotEmpty || categoriasPoupanca.contains(g.categoria) || g.categoria == 'Cartão de crédito') {
      continue;
    }
    final k = chaveRecorrente(g);
    if (k.isNotEmpty) doMes.putIfAbsent(k, () => []).add(g);
  }
  doMes.forEach((k, gr) {
    final valor = gr.fold<double>(0, (a, g) => a + g.valor);
    final nome = k.startsWith('PESSOA ') ? 'PIX para ${gr.last.pessoa}' : gr.last.descricao;
    final hist = porMes[k];
    if (hist != null) {
      final somas = [for (final v in hist.values) v.fold<double>(0, (a, x) => a + x)];
      final umaPorMes = gr.length == 1 && _mediana([for (final v in hist.values) v.length.toDouble()]) <= 1;
      if (somas.length >= 2 && umaPorMes && !variaveisSempre.contains(gr.first.categoria)) {
        final med = _mediana(somas);
        if (valor - med >= 20 && valor >= med * 1.3) {
          avisos.add(Cobranca('acima', nome, valor, gr.first.categoria,
              'veio ${((valor / med - 1) * 100).round()}% acima do normal (costuma ser ${brl(med)})'));
        }
      }
    } else if (mesesComDados >= 2 && gr.first.categoria == 'Assinaturas') {
      avisos.add(Cobranca('nova', nome, valor, gr.first.categoria, 'assinatura nova: não aparecia nos meses anteriores'));
    }
  });
  const ordem = {'dobro': 0, 'acima': 1, 'nova': 2};
  avisos.sort((a, b) => ordem[a.tipo] != ordem[b.tipo] ? ordem[a.tipo]!.compareTo(ordem[b.tipo]!) : b.valor.compareTo(a.valor));
  return avisos;
}

// ---------------------------------------------------------------- gráficos
class MesValores {
  final int ano, mes;
  final double entradas, saidas, fixas;
  const MesValores(this.ano, this.mes, this.entradas, this.saidas, this.fixas);
  double get diaADia => saidas - fixas;
}

/// Entradas, saídas e contas fixas dos últimos [n] meses até (ano, mes), do mais antigo ao mais novo.
Future<List<MesValores>> mesesAte(Banco b, int ano, int mes, int n) async {
  final meses = [for (var i = n - 1; i >= 0; i--) DateTime(ano, mes - i, 1)];
  final h = await lerHistorico(b);
  final todos = todosOsGastos(h);
  final r = <MesValores>[];
  for (final d in meses) {
    final res = await b.resumo(d.year, d.month);
    final grupos = marcarFixas(h, todos, d.year, d.month);
    var fixas = 0.0;
    for (var k = 0; k < todos.length; k++) {
      if (grupos[k] == 'fixa' && todos[k].data.year == d.year && todos[k].data.month == d.month) fixas += todos[k].valor;
    }
    r.add(MesValores(d.year, d.month, res.entradas, res.saidas, fixas));
  }
  return r;
}

/// Variação em % (null quando não há base para comparar).
double? variacao(double atual, double antes) => antes <= 0 ? null : (atual - antes) / antes;

/// Mapa de calor: gasto de cada categoria por mês e a média da própria categoria no período.
class MapaCalor {
  final List<(int, int)> meses;
  final List<String> categorias;
  final Map<String, List<double>> valores; // categoria → valor por mês
  const MapaCalor(this.meses, this.categorias, this.valores);
  double media(String cat) {
    final v = valores[cat]!.where((x) => x > 0).toList();
    return v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  }

  /// −2..2: muito abaixo, abaixo, normal (±10%), acima, muito acima (±30%) da média da categoria.
  int faixa(String cat, int i) {
    final m = media(cat), v = valores[cat]![i];
    if (m <= 0 || v <= 0) return 0;
    final d = (v - m) / m;
    if (d >= .3) return 2;
    if (d >= .1) return 1;
    if (d <= -.3) return -2;
    if (d <= -.1) return -1;
    return 0;
  }
}

Future<MapaCalor> mapaDeCalor(Banco b, int ano, int mes, {int n = 6, int maxCategorias = 8}) async {
  final meses = <(int, int)>[];
  final porCat = <String, List<double>>{};
  for (var i = n - 1; i >= 0; i--) {
    final d = DateTime(ano, mes - i, 1);
    meses.add((d.year, d.month));
    (await b.resumo(d.year, d.month)).saidasPorCategoria.forEach((c, v) {
      if (categoriasPoupanca.contains(c)) return;
      porCat.putIfAbsent(c, () => List.filled(n, 0))[n - 1 - i] = v;
    });
  }
  final cats = porCat.keys.toList()
    ..sort((a, b) => porCat[b]!.reduce((x, y) => x + y).compareTo(porCat[a]!.reduce((x, y) => x + y)));
  final top = cats.take(maxCategorias).toList();
  return MapaCalor(meses, top, {for (final c in top) c: porCat[c]!});
}

/// Ritmo do mês: gasto acumulado dia a dia no mês e a média acumulada dos 3 meses anteriores.
Future<(List<double>, List<double>)> ritmoDoMes(Banco b, int ano, int mes) async {
  List<double> acumulado(List<Gasto> gs, int dias) {
    final porDia = List<double>.filled(dias, 0);
    for (final g in gs) {
      if (categoriasPoupanca.contains(g.categoria)) continue;
      porDia[(g.data.day - 1).clamp(0, dias - 1)] += g.valor;
    }
    for (var i = 1; i < dias; i++) {
      porDia[i] += porDia[i - 1];
    }
    return porDia;
  }

  final dias = DateTime(ano, mes + 1, 0).day;
  final atual = acumulado(await gastosDoMes(b, ano, mes), dias);
  final media = List<double>.filled(dias, 0);
  var n = 0;
  for (var i = 1; i <= 3; i++) {
    final d = DateTime(ano, mes - i, 1);
    final gs = await gastosDoMes(b, d.year, d.month);
    if (gs.isEmpty) continue;
    n++;
    final a = acumulado(gs, DateTime(d.year, d.month + 1, 0).day);
    for (var j = 0; j < dias; j++) {
      media[j] += a[j.clamp(0, a.length - 1)];
    }
  }
  return (atual, n == 0 ? <double>[] : [for (final v in media) v / n]);
}

/// Saldo no fim de cada um dos últimos 12 meses até (ano, mes), por conta, andando para trás a partir do
/// saldo do último extrato (igual ao graficos.saldo_das_contas do PC). Só contas com saldo informado.
Future<List<(String, List<(int, double)>)>> saldoDasContas(Banco b, int ano, int mes, {int? contaId}) async {
  final contas = (await b.contas())
      .where((c) => c.saldo != null && c.saldoData != null && (contaId == null || c.id == contaId))
      .toList();
  if (contas.isEmpty) return const [];
  final lancs = await b.lancamentosEntre(DateTime(1900), DateTime(2200));
  final r = <(String, List<(int, double)>)>[];
  for (final c in contas) {
    final dela = lancs.where((l) => l.contaId == c.id).toList();
    if (dela.isEmpty) continue;
    final primeiro = dela.map((l) => l.data).reduce((a, b) => a.isBefore(b) ? a : b);
    final ref = c.saldoData!;
    final pontos = <(int, double)>[];
    for (var i = 0; i < 12; i++) {
      final fim = DateTime(ano, mes - 11 + i + 1, 0);
      if (fim.isBefore(DateTime(primeiro.year, primeiro.month, 1))) continue;
      final depois = !fim.isBefore(ref);
      final (de, ate) = depois ? (ref, fim) : (fim, ref);
      final mov = dela
          .where((l) => l.data.isAfter(de) && !l.data.isAfter(ate))
          .fold<double>(0, (a, l) => a + l.comSinal);
      pontos.add((i, c.saldo! + (depois ? mov : -mov)));
    }
    if (pontos.isNotEmpty) r.add((c.nome, pontos));
  }
  return r;
}

/// Do que saiu no mês: quanto foi para conta fixa, dia a dia e poupança, e quais são as fixas
/// (igual ao insights.fixas_variaveis do PC).
Future<({double fixas, double diaADia, double poupanca, List<(String, String, double)> itens})> fixasDoMes(
    Banco b, int ano, int mes) async {
  final h = await lerHistorico(b);
  final todos = todosOsGastos(h);
  final grupos = marcarFixas(h, todos, ano, mes);
  var fixas = 0.0, resto = 0.0, poupanca = 0.0;
  final itens = <(String, String, double)>[];
  for (var k = 0; k < todos.length; k++) {
    final g = todos[k];
    if (g.data.year != ano || g.data.month != mes) continue;
    if (grupos[k] == 'poupanca') {
      poupanca += g.valor;
    } else if (grupos[k] == 'fixa') {
      fixas += g.valor;
      itens.add((g.descricao, g.categoria, g.valor));
    } else {
      resto += g.valor;
    }
  }
  itens.sort((a, b) => b.$3.compareTo(a.$3));
  return (fixas: fixas, diaADia: resto, poupanca: poupanca, itens: itens);
}

final _parcela = RegExp(r'^\s*(?:parcela\s*)?(\d{1,2})\s*(?:/|-|de)\s*(\d{1,2})\s*$', caseSensitive: false);

/// "03/10", "3 de 10" -> (3, 10). Null se não for uma parcela que faça sentido (insights.ler_parcela).
(int, int)? lerParcela(String texto) {
  final m = _parcela.firstMatch(texto);
  if (m == null) return null;
  final n = int.parse(m[1]!), total = int.parse(m[2]!);
  return n >= 1 && n <= total ? (n, total) : null;
}
