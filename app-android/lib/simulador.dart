// "Posso comprar?": o saldo dos próximos meses sem e com uma compra parcelada (igual ao simulador.py do
// computador). Usa a mesma conta do Calendário e não grava nada.
import 'banco.dart';
import 'calendario.dart';
import 'contas_pagar.dart' as cp;

const mesesVistos = 12;
const maxParcelas = 72;

typedef Liquido = ((int, int), double);
typedef LinhaSimulada = ({(int, int) mes, double sem, double com});
typedef Simulacao = ({double parcela, List<LinhaSimulada> meses, (int, int)? primeiroNegativo, LinhaSimulada pior});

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
Future<({bool conta, double saldo, List<Liquido> liquidos})?> baseDaSimulacao(Banco b, DateTime hoje,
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
  final liquidos = <Liquido>[];
  for (var k = 1; k <= n; k++) {
    final (a, m) = somarMeses(ano, mes, k);
    final p = projecao(lancs, a, m, hoje,
        categoriasFixas: fixas,
        previstos: await previstos(a, m),
        soRecentes: true,
        mudancas: muda,
        parcelas: contaId == null ? await b.parcelasDoMes(a, m) : null);
    if (p == null) return null;
    liquidos.add(((a, m), p.saldoFim));
  }
  // o dia a dia que ainda deve sair até o fim deste mês também conta
  final saldo = cal.saldoPrevistoFim - (falta?.diaADia ?? 0);
  return (conta: cal.saldoDaConta, saldo: (saldo * 100).round() / 100, liquidos: liquidos);
}

Simulacao aplicarCompra(
    List<Liquido> liquidos, double saldo, double valor, int parcelas, (int, int) primeira, (int, int) mesHoje) {
  final centavos = (valor * 100).round();
  final cada = centavos ~/ parcelas;
  final quanto = {
    for (var k = 0; k < parcelas; k++)
      somarMeses(primeira.$1, primeira.$2, k): (k < parcelas - 1 ? cada : centavos - cada * (parcelas - 1)) / 100
  };
  var sem = saldo, com = saldo - (quanto[mesHoje] ?? 0);
  final linhas = <LinhaSimulada>[];
  double r(double v) => (v * 100).round() / 100;
  for (final (mes, liquido) in liquidos) {
    sem += liquido;
    com += liquido - (quanto[mes] ?? 0);
    linhas.add((mes: mes, sem: r(sem), com: r(com)));
  }
  (int, int)? negativo;
  for (final x in linhas) {
    if (x.com < 0) {
      negativo = x.mes;
      break;
    }
  }
  return (
    parcela: cada / 100,
    meses: linhas,
    primeiroNegativo: negativo,
    pior: linhas.reduce((a, b) => b.com < a.com ? b : a)
  );
}
