// Análises do mês: o que fugiu do normal, contas fixas, parcelas que vêm por aí, previsão e onde economizar.
import 'banco.dart';
import 'formato.dart';

class ForaDoNormal {
  final String categoria;
  final double gasto, media;
  const ForaDoNormal(this.categoria, this.gasto, this.media);
  double get acima => gasto - media;
  double get pct => media <= 0 ? 1 : acima / media;
}

class Previsao {
  final double jaGasto, previsto, media;
  const Previsao(this.jaGasto, this.previsto, this.media);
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
    final dia = hoje.day;
    final gasto = atual.saidas - (atual.saidasPorCategoria['Poupança'] ?? 0);
    final mediaTotal = media.entries.where((e) => e.key != 'Poupança').fold<double>(0, (a, e) => a + e.value);
    if (mediaTotal > 0 || gasto > 0) {
      final p = (dia / dias) * (dia / dias) * (dia / dias);
      final ritmo = p * (gasto / dia) + (1 - p) * (mediaTotal / dias);
      prev = Previsao(gasto, gasto + ritmo * (dias - dia), mediaTotal);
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
