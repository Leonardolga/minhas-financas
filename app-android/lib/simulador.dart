// "Posso comprar?": o saldo dos próximos meses sem e com uma compra parcelada (igual ao simulador.py do
// computador). Usa a mesma conta do Calendário e não grava nada. Olha também o dia de menor saldo: o mês pode fechar
// no azul e faltar dinheiro antes do salário.
import 'banco.dart';
import 'calendario.dart';
import 'contas_pagar.dart' as cp;

const mesesVistos = 12;
const maxParcelas = 72;

typedef Liquido = ((int, int), double);
typedef MenorSaldo = (DateTime, double);

/// [menor]: o saldo no pior dia do mês ([dia]), com a parcela já paga (não se sabe em que dia ela cai).
typedef LinhaSimulada = ({(int, int) mes, double sem, double com, double menorSem, double menor, DateTime? dia});
typedef Simulacao = ({
  double parcela,
  List<LinhaSimulada> meses,
  (int, int)? primeiroNegativo,
  (int, int)? semNegativo, // já ficaria negativo sem a compra
  LinhaSimulada pior
});

/// [saldo]: como o mês de hoje deve fechar; [menorHoje]: o menor de hoje até lá; [menores]: o de cada mês seguinte,
/// começando de zero.
typedef BaseDaSimulacao = ({
  bool conta,
  double saldo,
  MenorSaldo menorHoje,
  List<Liquido> liquidos,
  List<MenorSaldo> menores
});

(int, int) somarMeses(int ano, int mes, int k) {
  final d = DateTime(ano, mes + k, 1);
  return (d.year, d.month);
}

/// Quantos meses mostrar: 12, ou até a última parcela.
int mesesDaCompra(int parcelas, (int, int) primeira, DateTime hoje) {
  final ultimo = somarMeses(primeira.$1, primeira.$2, parcelas - 1);
  final n = (ultimo.$1 - hoje.year) * 12 + ultimo.$2 - hoje.month;
  return n > mesesVistos ? n : mesesVistos;
}

/// Como o mês de hoje deve fechar e quanto entra menos sai em cada um dos [n] meses seguintes.
/// Null se não há histórico para prever.
Future<BaseDaSimulacao?> baseDaSimulacao(Banco b, DateTime hoje,
    {int n = mesesVistos, int? contaId}) async {
  var contas = await b.contas();
  if (contaId != null) contas = contas.where((c) => c.id == contaId).toList();
  final lancs = await b.lancamentosEntre(DateTime(1900), DateTime(2200), contaId: contaId);
  if (lancs.isEmpty) return null;
  final ano = hoje.year, mes = hoje.month;
  final fixas = await b.categoriasFixas();
  final muda = await cp.mudancas(b);
  final anotados = await b.previstos(contaId: contaId);
  // conta a pagar não tem conta bancária: com o filtro fica de fora, como no Calendário
  Future<List<Previsto>> previstos(int a, int m) async =>
      [...anotados, if (contaId == null) ...await cp.previstos(b, a, m, hoje)];
  final (tirados, valores) = await b.ajustesFalta(ano, mes);
  final (marcados, lembra) = await b.marcasFalta(ano, mes);
  final doMes = await previstos(ano, mes);
  final falta = faltaPagar(lancs, ano, mes, hoje,
      categoriasFixas: fixas, previstos: doMes, tirados: tirados, valores: valores, marcados: marcados,
      lembra: lembra, mudancas: muda);
  final esperados = ajustarEsperados(
      esperadosDoMes(lancs, ano, mes, hoje, categoriasFixas: fixas, mudancas: muda), tirados, valores, falta);
  final cal = diasDoMes(lancs, ano, mes, contas, hoje: hoje, previstos: [...doMes, ...esperados]);
  final faturas = contaId == null ? await b.faturasPrevistas() : const <FaturaPrevista>[];
  final liquidos = <Liquido>[], menores = <MenorSaldo>[];
  for (var k = 1; k <= n; k++) {
    final (a, m) = somarMeses(ano, mes, k);
    final p = projecao(lancs, a, m, hoje,
        categoriasFixas: fixas,
        previstos: await previstos(a, m),
        soRecentes: true,
        mudancas: muda,
        parcelas: contaId == null ? await b.parcelasDoMes(a, m) : null,
        faturas: faturas);
    if (p == null) return null;
    liquidos.add(((a, m), p.saldoFim));
    menores.add(p.menor!);
  }
  final (saldo, menorHoje) = _mesDeHoje(cal, hoje, esperados, doMes, faturas, falta?.diaADia ?? 0);
  return (conta: cal.saldoDaConta, saldo: saldo, menorHoje: menorHoje, liquidos: liquidos, menores: menores);
}

double _r(double v) => (v * 100).round() / 100;

/// (saldo no fim do mês, menor saldo de hoje em diante). Troca o pagamento de costume pela fatura importada que ainda
/// vai vencer e desconta aos poucos o dia a dia que falta.
(double, MenorSaldo) _mesDeHoje(MesCalendario cal, DateTime hoje, List<Previsto> esperados, List<Previsto> previstos,
    List<FaturaPrevista> faturas, double diaADia) {
  final h = DateTime(hoje.year, hoje.month, hoje.day);
  final (_, saem, entram) = trocarPorFaturas(
      esperados,
      (Previsto p) => (p.tipo, p.valor, p.descricao, p.categoria, p.data.day),
      (p) => p.chaveFalta.contains('|') ? p.chaveFalta.substring(0, p.chaveFalta.lastIndexOf('|')) : '',
      [for (final p in previstos) if (!p.paga && !p.data.isBefore(h)) p],
      [for (final f in faturas) if (!f.paga && f.vencimento.isAfter(h)) f],
      h.year,
      h.month);
  final mexe = [for (final e in saem) (e.data, e.valor), for (final f in entram) (f.vencimento, -f.valor)];
  final dias = [for (final x in cal.dias) if (!x.dia.isBefore(h)) x];
  final saldos = <MenorSaldo>[
    for (final (n, x) in dias.indexed)
      (
        x.dia,
        _r(x.saldo! +
            mexe.where((m) => !m.$1.isAfter(x.dia)).fold(0.0, (a, m) => a + m.$2) -
            diaADia * (dias.length > 1 ? n / (dias.length - 1) : 1))
      )
  ];
  return (saldos.last.$2, saldos.reduce((a, b) => b.$2 < a.$2 ? b : a));
}

/// O mês de hoje só aparece nas linhas se a primeira parcela é nele. Sem [menores], vale o fim de cada mês.
Simulacao aplicarCompra(
    List<Liquido> liquidos, double saldo, double valor, int parcelas, (int, int) primeira, (int, int) mesHoje,
    {List<MenorSaldo>? menores, MenorSaldo? menorHoje}) {
  final centavos = (valor * 100).round();
  final cada = centavos ~/ parcelas;
  final quanto = {
    for (var k = 0; k < parcelas; k++)
      somarMeses(primeira.$1, primeira.$2, k): (k < parcelas - 1 ? cada : centavos - cada * (parcelas - 1)) / 100
  };
  final agora = quanto[mesHoje];
  var sem = saldo, com = saldo - (agora ?? 0);
  final linhas = <LinhaSimulada>[
    if (menorHoje != null && agora != null)
      (mes: mesHoje, sem: _r(sem), com: _r(com), menorSem: _r(menorHoje.$2), menor: _r(menorHoje.$2 - agora),
          dia: menorHoje.$1)
  ];
  for (final (n, (mes, liquido)) in liquidos.indexed) {
    final antesSem = sem, antesCom = com - (quanto[mes] ?? 0);
    final menor = menores?[n].$2 ?? liquido;
    sem = antesSem + liquido;
    com = antesCom + liquido;
    linhas.add((mes: mes, sem: _r(sem), com: _r(com), menorSem: _r(antesSem + menor), menor: _r(antesCom + menor),
        dia: menores?[n].$1));
  }
  return (
    parcela: cada / 100,
    meses: linhas,
    primeiroNegativo: linhas.where((x) => x.menor < 0).firstOrNull?.mes,
    semNegativo: linhas.where((x) => x.menorSem < 0).firstOrNull?.mes,
    pior: linhas.reduce((a, b) => b.menor < a.menor ? b : a)
  );
}

/// aplicarCompra sobre a [base]. [saldo]: o fim do mês de hoje que a pessoa digitou (a diferença vale para o mês
/// inteiro).
Simulacao simularCompra(BaseDaSimulacao base, double valor, int parcelas, (int, int) primeira, (int, int) mesHoje,
    {double? saldo}) {
  final fim = saldo ?? base.saldo;
  return aplicarCompra(base.liquidos, fim, valor, parcelas, primeira, mesHoje,
      menores: base.menores, menorHoje: (base.menorHoje.$1, base.menorHoje.$2 + fim - base.saldo));
}
