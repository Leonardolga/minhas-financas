// Contas das páginas Gráficos e Avisos do computador: as mesmas do app.py, insights.py e graficos.py.
import 'banco.dart';
import 'formato.dart';
import 'insights.dart';

typedef Mes = (int ano, int mes);

Mes mesesAtras(int ano, int mes, int n) {
  final d = DateTime(ano, mes - n, 1);
  return (d.year, d.month);
}

class TotalMes {
  final double entradas, saidas;
  final bool temDados;
  const TotalMes(this.entradas, this.saidas, this.temDados);
  double get saldo => entradas - saidas;
}

/// Tudo o que as duas páginas precisam, lido uma vez só.
class Historico {
  final Map<Mes, TotalMes> totais;
  final Map<Mes, Map<String, double>> categorias; // saídas por categoria, com as compras do cartão abertas
  final Map<Mes, List<Gasto>> gastos;
  final Set<String> categoriasFixas;
  final Map<Mes, List<(String, double)>> cartao; // compras de fatura do mês: (categoria, valor)
  const Historico(this.totais, this.categorias, this.gastos, this.categoriasFixas, {this.cartao = const {}});

  TotalMes total(Mes m) => totais[m] ?? const TotalMes(0, 0, false);

  /// Os meses até (ano, mes), do mais antigo ao mais novo, sem os vazios do começo.
  List<Mes> serie(int ano, int mes, [int n = 12]) {
    final r = [for (var i = n - 1; i >= 0; i--) mesesAtras(ano, mes, i)];
    final primeiro = r.indexWhere((m) => total(m).temDados);
    return primeiro < 0 ? [r.last] : r.sublist(primeiro);
  }
}

// o histórico inteiro é a conta mais pesada das telas de gráficos: fica guardado até alguma coisa mudar no arquivo
final _guardado = Expando<(int, Historico)>();

Future<Historico> lerHistorico(Banco b) async {
  final mudancas = (await b.db.rawQuery('SELECT total_changes() AS n')).first['n'] as int;
  if (_guardado[b.db] case (final antes, final h) when antes == mudancas) return h;
  final h = await _calcularHistorico(b);
  _guardado[b.db] = (mudancas, h);
  return h;
}

Future<Historico> _calcularHistorico(Banco b) async {
  final lancs = await b.lancamentosEntre(DateTime(1900), DateTime(2200));
  final meses = <Mes>{for (final l in lancs) (l.data.year, l.data.month)};
  for (final f in await b.faturas()) {
    meses.add((f.vencimento.year, f.vencimento.month));
  }
  final totais = <Mes, TotalMes>{};
  final categorias = <Mes, Map<String, double>>{};
  final gastos = <Mes, List<Gasto>>{};
  final cartao = <Mes, List<(String, double)>>{};
  for (final m in meses) {
    cartao[m] = [for (final i in await b.itensFaturasDoMes(m.$1, m.$2)) (i.categoria, i.valor)];
    final r = await b.resumo(m.$1, m.$2);
    final g = await gastosDoMes(b, m.$1, m.$2);
    totais[m] = TotalMes(r.entradas, r.saidas, r.entradas != 0 || r.saidas != 0 || g.isNotEmpty);
    categorias[m] = r.saidasPorCategoria;
    gastos[m] = g;
  }
  return Historico(totais, categorias, gastos, await b.categoriasFixas(), cartao: cartao);
}

const semFatura = 'Pagamento sem fatura importada';
const _cartaoNome = 'Cartão de crédito';

/// A visão "cartão junto" do gráfico do mês (analise.cartao_junto). [porCategoria] já tem as compras do cartão em cada
/// categoria; [itens] são as compras de fatura do mês. Devolve (junto, dentro), do maior para o menor: junto tem o
/// cartão numa fatia só; dentro é o que há nela (vazio quando o mês não tem fatura).
(List<(String, double)>, List<(String, double)>) cartaoJunto(
    Map<String, double> porCategoria, List<(String, double)> itens) {
  final noCartao = <String, double>{};
  for (final (c, v) in itens) {
    noCartao[c] = (noCartao[c] ?? 0) + v;
  }
  List<(String, double)> ordenar(Map<String, double> m) => [
        for (final x in m.entries)
          if (x.value > .005) (x.key, (x.value * 100).round() / 100)
      ]..sort((a, b) => b.$2.compareTo(a.$2));
  if (noCartao.isEmpty) return (ordenar(porCategoria), const []);
  final junto = {
    for (final x in porCategoria.entries)
      if (x.key != _cartaoNome) x.key: x.value - (noCartao[x.key] ?? 0)
  };
  final avulso = (porCategoria[_cartaoNome] ?? 0) - (noCartao[_cartaoNome] ?? 0); // pagamento de outro cartão
  junto[_cartaoNome] = noCartao.values.fold(0.0, (a, v) => a + v) + avulso;
  return (ordenar(junto), ordenar({...noCartao, if (avulso > .005) semFatura: avulso}));
}

/// No máximo 8 fatias (a última é "Demais"), sem nunca esconder a fatia [destaque] dentro dela.
List<(String, double)> fatiasDaRosca(List<(String, double)> itens, [String? destaque]) {
  if (itens.length <= 8) return itens;
  final lista = [...itens];
  final i = lista.indexWhere((e) => e.$1 == destaque);
  if (i >= 7) lista.insert(6, lista.removeAt(i));
  return [...lista.take(7), ('Demais', lista.skip(7).fold(0.0, (a, e) => a + e.$2))];
}

/// "novo", "zerou", % ou a diferença em reais quando o % fica absurdo.
String variacaoTexto(double atual, double antes) {
  if (antes == 0 && atual == 0) return '–';
  if (antes == 0) return 'novo';
  if (atual == 0) return 'zerou · melhor';
  final v = (atual - antes) / antes * 100;
  if (v.abs() < .05) return 'igual';
  final quanto = v.abs() > 200 ? brl((atual - antes).abs()) : '${v.abs().toStringAsFixed(1).replaceAll('.', ',')}%';
  return '${v > 0 ? '▲' : '▼'} $quanto · ${v < 0 ? 'melhor' : 'pior'}';
}

/// O "+12,3%" embaixo dos números.
String? deltaTexto(double atual, double antes) {
  if (antes == 0) return null;
  final v = (atual - antes) / antes.abs() * 100;
  if (v.abs() > 200) return '${atual > antes ? '↑ +' : '↓ -'}${brl((atual - antes).abs())}';
  return '${v >= 0 ? '↑ +' : '↓ '}${v.toStringAsFixed(1).replaceAll('.', ',')}%';
}

/// A comparação embaixo de Sobrou/Faltou: com falta nos dois meses, compara o que faltou; quando vira de um
/// para o outro, mostra a diferença em reais.
String? deltaSaldoTexto(double atual, double antes) {
  if (antes == 0) return null;
  if (atual < 0 && antes < 0) return deltaTexto(-atual, -antes);
  if ((atual < 0) != (antes < 0)) return '${atual > antes ? '↑ +' : '↓ -'}${brl((atual - antes).abs())}';
  return deltaTexto(atual, antes);
}

// ---------------------------------------------------------------- gastos que se repetem
class Fixo {
  final String nome, categoria;
  final double valorMes;
  final int meses;
  final String chave;
  const Fixo(this.nome, this.categoria, this.valorMes, this.meses, this.chave);
}

double _mediana(List<double> v) {
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

const _naoEFixo = {'Cartão de crédito', 'Transferência entre contas', 'Poupança', 'Provável poupança'};

/// Cobranças com o mesmo nome e valor parecido em pelo menos 3 dos últimos 6 meses (parcelas fora).
List<Fixo> gastosFixos(Historico h, int ano, int mes) {
  final todos = [
    for (var i = 5; i >= 0; i--) ...?h.gastos[mesesAtras(ano, mes, i)],
  ].where((g) => g.parcela.isEmpty && g.valor >= 5 && !_naoEFixo.contains(g.categoria)).toList();
  final rotina = separarRotina([for (final g in todos) (chaveRecorrente(g), g.data, g.valor, g.marca)]);
  final grupos = <String, List<Gasto>>{};
  for (var i = 0; i < todos.length; i++) {
    final k = chaveRecorrente(todos[i]);
    if (rotina[i] == false || k.isEmpty) continue; // pedido extra na mesma loja não é a conta do mês
    grupos.putIfAbsent(k, () => []).add(todos[i]);
  }
  final r = <Fixo>[];
  grupos.forEach((chave, gs) {
    final mensal = <Mes, double>{};
    for (final g in gs) {
      mensal.update((g.data.year, g.data.month), (v) => v + g.valor, ifAbsent: () => g.valor);
    }
    final med = _mediana(mensal.values.toList());
    if (mensal.length < 3 || mensal.values.where((v) => (v - med).abs() <= med * .15).length < 3) return;
    final vezes = <String, int>{};
    for (final g in gs) {
      vezes.update(g.categoria, (v) => v + 1, ifAbsent: () => 1);
    }
    final categoria = (vezes.keys.toList()..sort()).reduce((a, b) => vezes[b]! > vezes[a]! ? b : a);
    final ultimo = gs.last;
    r.add(Fixo(ultimo.pessoa.isNotEmpty ? 'PIX para ${ultimo.pessoa}' : nomeCurto(ultimo.descricao), categoria, med,
        mensal.length, chave));
  });
  return r..sort((a, b) => b.valorMes.compareTo(a.valorMes));
}

/// 'fixa', 'poupanca' ou 'variavel' para cada gasto de [todos] (o histórico inteiro), olhando o mês pedido.
/// Igual a insights.marcar_fixas do computador.
List<String> marcarFixas(Historico h, List<Gasto> todos, int ano, int mes) {
  final recorrentes = {for (final f in gastosFixos(h, ano, mes)) f.chave};
  // conta fixa aparece uma vez por mês; o que aparece várias vezes no mês (mercado, posto) é variável
  final vezes = <String, Map<Mes, int>>{};
  for (var i = 0; i < 6; i++) {
    final m = mesesAtras(ano, mes, i);
    for (final g in h.gastos[m] ?? const <Gasto>[]) {
      vezes.putIfAbsent(chaveRecorrente(g), () => {}).update(m, (v) => v + 1, ifAbsent: () => 1);
    }
  }
  recorrentes.removeWhere((c) {
    final n = vezes[c]?.values.toList() ?? const <int>[];
    return n.isNotEmpty && _mediana([for (final x in n) x.toDouble()]) > 1.5;
  });
  final rotina = separarRotina(
      [for (final g in todos) (g.parcela.isNotEmpty ? null : chaveRecorrente(g), g.data, g.valor, g.marca)]);
  return [
    for (var i = 0; i < todos.length; i++)
      switch (todos[i]) {
        final g when categoriasPoupanca.contains(g.categoria) => 'poupanca',
        final g when rotina[i] != null && g.parcela.isEmpty => rotina[i]! ? 'fixa' : 'variavel',
        final g
            when h.categoriasFixas.contains(g.categoria) ||
                g.parcela.isNotEmpty ||
                (!variaveisSempre.contains(g.categoria) &&
                    g.categoria != _cartaoNome &&
                    recorrentes.contains(chaveRecorrente(g))) =>
          'fixa',
        _ => 'variavel',
      }
  ];
}

/// Os gastos do histórico inteiro, do mês mais antigo ao mais novo.
List<Gasto> todosOsGastos(Historico h) {
  final meses = h.gastos.keys.toList()..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return [for (final m in meses) ...h.gastos[m]!];
}

// ---------------------------------------------------------------- categorias acima do normal
class Alerta {
  final String categoria;
  final double atual, media;
  final int mesesBase;
  const Alerta(this.categoria, this.atual, this.media, this.mesesBase);
  double? get pct => media == 0 ? null : (atual - media) / media * 100;
}

List<Alerta> foraDoNormal(Historico h, int ano, int mes) {
  bool tem(Mes m) => (h.gastos[m] ?? const []).isNotEmpty;
  final base = [for (var i = 1; i <= 12; i++) mesesAtras(ano, mes, i)].where(tem).take(3).toList();
  if (base.isEmpty || !tem((ano, mes))) return const [];
  Map<String, double> porCat(Mes m) {
    final r = <String, double>{};
    for (final g in h.gastos[m] ?? const <Gasto>[]) {
      r.update(g.categoria, (v) => v + g.valor, ifAbsent: () => g.valor);
    }
    return r;
  }

  final atual = porCat((ano, mes));
  final antes = base.map(porCat).toList();
  final r = <Alerta>[];
  for (final cat in {...atual.keys, for (final a in antes) ...a.keys}) {
    if (categoriasPoupanca.contains(cat)) continue;
    final v = atual[cat] ?? 0;
    final media = antes.fold(0.0, (s, a) => s + (a[cat] ?? 0)) / base.length;
    if (v - media >= 50 && (media == 0 || (v - media) / media * 100 >= 30)) {
      r.add(Alerta(cat, v, media, base.length));
    }
  }
  return r..sort((a, b) => (b.atual - b.media).compareTo(a.atual - a.media));
}

// ---------------------------------------------------------------- parcelas que ainda vêm
class Compra {
  final String descricao;
  final double valor;
  final int faltam;
  final Mes ultima;
  const Compra(this.descricao, this.valor, this.faltam, this.ultima);
  double get restante => faltam * valor;
}

/// A partir da fatura mais recente de cada cartão.
Future<(List<Compra>, List<(Mes, double)>)> parcelasQueVem(Banco b) async {
  final ultimas = <String, FaturaSalva>{};
  for (final f in await b.faturas()) {
    final k = '${f.banco}|${f.cartao}';
    if (ultimas[k] == null || f.vencimento.isAfter(ultimas[k]!.vencimento)) ultimas[k] = f;
  }
  final compras = <Compra>[];
  final porMes = <Mes, double>{};
  for (final f in ultimas.values) {
    for (final i in await b.itensFatura(f.id)) {
      final p = i.parcela.split('/');
      if (p.length != 2) continue;
      final faltam = (int.tryParse(p[1]) ?? 0) - (int.tryParse(p[0]) ?? 0);
      if (faltam <= 0) continue;
      for (var k = 1; k <= faltam; k++) {
        final m = mesesAtras(f.vencimento.year, f.vencimento.month, -k);
        porMes.update(m, (v) => v + i.valor, ifAbsent: () => i.valor);
      }
      compras.add(
          Compra(i.descricao, i.valor, faltam, mesesAtras(f.vencimento.year, f.vencimento.month, -faltam)));
    }
  }
  compras.sort((a, b) => b.restante.compareTo(a.restante));
  final chaves = porMes.keys.toList()..sort((a, b) => (a.$1 * 12 + a.$2).compareTo(b.$1 * 12 + b.$2));
  return (compras, [for (final m in chaves) (m, porMes[m]!)]);
}

// ---------------------------------------------------------------- onde dá para economizar
class Sugestao {
  final String titulo, texto;
  final double porAno;
  const Sugestao(this.titulo, this.texto, this.porAno);
}

const _essenciais = {
  'Saúde', 'Moradia', 'Farmácia', 'Internet/Celular', 'Contas e serviços', 'Educação', 'Cartão de crédito',
  'Transferência entre contas', 'PIX', 'Poupança', 'Provável poupança',
};

String _r(double v) => brl(v);

(List<Sugestao>, double?) sugestoesEconomia(Historico h, int ano, int mes) {
  List<Mes> janela(int n) => [for (var i = 0; i < n; i++) mesesAtras(ano, mes, i)]
      .where((m) => (h.gastos[m] ?? const []).isNotEmpty)
      .toList();
  final m3 = janela(3), m12 = janela(12);
  if (m3.isEmpty) return (const [], null);
  List<Gasto> de(Iterable<Mes> ms) => [for (final m in ms) ...?h.gastos[m]];
  final recentes = de(m3), anoTodo = de(m12);
  final r = <Sugestao>[];

  Map<String, double> somaCat(List<Gasto> gs, int n) {
    final s = <String, double>{};
    for (final g in gs.where((g) => g.parcela.isEmpty)) {
      s.update(g.categoria, (v) => v + g.valor, ifAbsent: () => g.valor);
    }
    return s.map((k, v) => MapEntry(k, v / n));
  }

  // 1. categorias que cresceram
  final antigos = m12.where((m) => !m3.contains(m)).toList();
  if (antigos.length >= 2) {
    final rec = somaCat(recentes, m3.length), ant = somaCat(de(antigos), antigos.length);
    rec.forEach((cat, v) {
      if (_essenciais.contains(cat) || cat == 'Assinaturas') return;
      final base = ant[cat] ?? 0;
      if (base > 0 && v - base >= 50 && (v - base) / base >= .2) {
        r.add(Sugestao(
            '$cat aumentou',
            'Nos últimos ${m3.length} meses você gastou em média ${_r(v)} por mês com $cat, contra ${_r(base)} '
                'antes. Voltando ao que era, sobra esse tanto no ano.',
            (v - base) * 12));
      }
    });
  }
  // 2. assinaturas
  final fixos = gastosFixos(h, ano, mes);
  final assin = fixos.where((f) => f.categoria == 'Assinaturas').toList();
  if (assin.isNotEmpty) {
    final total = assin.fold(0.0, (s, f) => s + f.valorMes);
    r.add(Sugestao(
        'Assinaturas',
        'Você paga ${_r(total)} por mês em assinaturas (${assin.take(4).map((f) => f.nome).join(', ')}). Vale rever '
            'se ainda usa todas; o valor ao lado é o que custam no ano.',
        total * 12));
  }
  // 3. delivery
  bool contem(Gasto g, String padrao) => RegExp(padrao).hasMatch(normalizar(g.descricao));
  final delivery = recentes.where((g) => contem(g, r'\bIFD\b|IFOOD|RAPPI|\bZE DELIVERY')).toList();
  if (delivery.length >= 2) {
    final soma = delivery.fold(0.0, (s, g) => s + g.valor);
    final porMes = soma / m3.length;
    final qtd = (delivery.length / m3.length).round();
    r.add(Sugestao(
        'Pedidos de delivery',
        'Em média $qtd pedido${qtd == 1 ? '' : 's'} de delivery por mês, de ${_r(soma / delivery.length)} cada '
            '(${_r(porMes)} por mês). Cortando metade, você economiza o valor ao lado.',
        porMes / 2 * 12));
  }
  // 4. estacionamento e tarifas
  double media(String p) => recentes.where((g) => contem(g, p)).fold(0.0, (s, g) => s + g.valor) / m3.length;
  final estac = media('PARK|ESTACION'), tarifa = media(r'TARIFA|\bTAR\b|PACOTE');
  if (estac >= 20 || tarifa > 0) {
    final partes = [
      if (estac >= 20) '${_r(estac)} por mês em estacionamento (um mensalista ou outro trajeto pode sair mais barato)',
      if (tarifa > 0) '${_r(tarifa)} por mês de tarifa do banco (dá para pedir um pacote gratuito)',
    ];
    r.add(Sugestao(
        'Estacionamento e tarifas',
        'Você gasta ${partes.join(' e ')}. A economia ao lado considera zerar a tarifa e reduzir o estacionamento '
            'em 30%.',
        (estac * .3 + tarifa) * 12));
  }
  // 5. IOF
  final iof = anoTodo.where((g) => contem(g, r'\bIOF\b')).fold(0.0, (s, g) => s + g.valor);
  if (iof > 0) {
    r.add(Sugestao(
        'IOF de compras no exterior',
        'Nos últimos ${m12.length} meses você pagou ${_r(iof)} de IOF. Pagando essas compras em reais (quando o '
            'serviço oferece) o imposto some.',
        iof / m12.length * 12));
  }
  r.removeWhere((s) => s.porAno < 10);
  r.sort((a, b) => b.porAno.compareTo(a.porAno));
  // 6. meta de 10% do dia a dia
  final variaveis = recentes
          .where((g) => g.parcela.isEmpty && !_naoEFixo.contains(g.categoria))
          .fold(0.0, (s, g) => s + g.valor) /
      m3.length;
  final varMes = variaveis - fixos.fold(0.0, (s, f) => s + f.valorMes);
  return (r, varMes > 0 ? varMes : null);
}

// ---------------------------------------------------------------- ritmo do mês
/// Gasto somado dia a dia (sem poupança) e a média dos até 6 meses anteriores com dados.
(List<double>, List<double>, int) ritmo(Historico h, int ano, int mes) {
  List<double> acumulado(Mes m) {
    final dias = DateTime(m.$1, m.$2 + 1, 0).day;
    final r = List<double>.filled(dias, 0);
    for (final g in h.gastos[m] ?? const <Gasto>[]) {
      if (!categoriasPoupanca.contains(g.categoria)) r[(g.data.day - 1).clamp(0, dias - 1)] += g.valor;
    }
    for (var i = 1; i < dias; i++) {
      r[i] += r[i - 1];
    }
    return r;
  }

  final atual = acumulado((ano, mes));
  final antes = [for (var i = 1; i <= 6; i++) mesesAtras(ano, mes, i)]
      .where((m) => (h.gastos[m] ?? const []).isNotEmpty)
      .map(acumulado)
      .toList();
  if (antes.isEmpty) return (atual, const [], 0);
  return (
    atual,
    [
      for (var d = 0; d < atual.length; d++)
        antes.fold(0.0, (s, a) => s + a[d < a.length ? d : a.length - 1]) / antes.length
    ],
    antes.length
  );
}
