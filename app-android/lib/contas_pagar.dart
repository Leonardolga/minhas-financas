// Contas a pagar: o que vence, o que já foi pago e o que o extrato mostra que foi pago.
// Fica tudo na tabela config (pagar_<id>, pago_<id>_<AAAA-MM>, pagnao_...), igual ao contas_pagar.py.
import 'dart:convert';
import 'dart:math';

import 'banco.dart';
import 'formato.dart';

const pertoDias = 7; // "vence em N dias" e os avisos
const _antes = 10, _depois = 30; // em volta do vencimento, onde procurar o pagamento no extrato
const _atrasoMaximo = 12; // meses para trás em que uma conta não paga continua aparecendo

class ContaPagar {
  final String id, nome, categoria;
  final double valor;
  final DateTime vencimento; // o primeiro
  final int? vezes; // null = todo mês sem fim; 1 = só uma vez; N = N meses
  final int primeira; // número da primeira parcela
  const ContaPagar(this.id, this.nome, this.valor, this.vencimento, this.vezes, this.primeira, this.categoria);
}

class Pagamento {
  final DateTime data;
  final double valor;
  final String forma; // "dinheiro" ou "banco"
  final List<dynamic>? lanc; // [data, descrição sem números, valor] do gasto ligado
  final bool manual; // o app lançou o gasto
  const Pagamento(this.data, this.valor, this.forma, this.lanc, this.manual);
}

/// A conta num mês em que ela vence.
class Ocorrencia {
  final ContaPagar conta;
  final String mes, parcela, situacao; // paga, atrasada, vence, a_vencer
  final DateTime vencimento;
  final int dias;
  final Pagamento? paga;
  const Ocorrencia(this.conta, this.mes, this.vencimento, this.parcela, this.paga, this.situacao, this.dias);
}

/// Um gasto do extrato que parece ser o pagamento de uma conta. tipo "essa": a conta ainda não tem lançamento;
/// "mesmo": já foi anotada em dinheiro e o extrato trouxe o mesmo pagamento.
class Sugestao {
  final Ocorrencia conta;
  final Lancamento lanc;
  final String tipo;
  const Sugestao(this.conta, this.lanc, this.tipo);
}

String _iso(DateTime d) => d.toIso8601String().substring(0, 10);
double _r(double v) => (v * 100).roundToDouble() / 100;
String _norm(String s) =>
    normalizar(s.replaceAll(RegExp(r'\d+'), ' ')).replaceAll(RegExp(r'\s+'), ' ').trim();
DateTime _noMes(int ano, int mes, int dia) {
  final fim = DateTime(ano, mes + 1, 0).day;
  return DateTime(ano, mes, dia < fim ? dia : fim);
}

Future<Map<String, dynamic>> _ler(Banco b, String padrao) async => {
      for (final r in await b.db.query('config', where: 'chave GLOB ?', whereArgs: [padrao]))
        r['chave'] as String: jsonDecode(r['valor'] as String)
    };

Future<void> _apagar(Banco b, String padrao) => b.db.delete('config', where: 'chave GLOB ?', whereArgs: [padrao]);

Future<String> salvar(Banco b, String nome, double valor, DateTime vencimento,
    {int? vezes, int primeira = 1, String categoria = '', String? id}) async {
  if (nome.trim().isEmpty) throw ArgumentError('Diga o nome da conta, por exemplo: Internet, Financiamento do carro.');
  if (valor <= 0) throw ArgumentError('O valor precisa ser maior que zero.');
  if (vezes != null && vezes < 1) throw ArgumentError('Diga quantas parcelas faltam.');
  final s = Random.secure();
  id ??= List.generate(6, (_) => s.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  await b.definirConfig('pagar_$id', jsonEncode({
    'categoria': categoria, 'nome': nome.trim(), 'primeira': primeira < 1 ? 1 : primeira, 'valor': _r(valor),
    'vencimento': _iso(vencimento), 'vezes': vezes
  }));
  return id;
}

Future<List<ContaPagar>> listar(Banco b) async {
  final contas = [
    for (final e in (await _ler(b, 'pagar_*')).entries)
      ContaPagar(e.key.substring(6), e.value['nome'] as String, (e.value['valor'] as num).toDouble(),
          DateTime.parse(e.value['vencimento'] as String), e.value['vezes'] as int?,
          e.value['primeira'] as int? ?? 1, e.value['categoria'] as String? ?? '')
  ];
  return contas
    ..sort((a, b) => a.vencimento.day != b.vencimento.day
        ? a.vencimento.day.compareTo(b.vencimento.day)
        : a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));
}

/// Tira a conta e o que se sabia dos pagamentos. Os gastos lançados continuam.
Future<void> excluir(Banco b, String id) async {
  for (final padrao in ['pagar_$id', 'pago_${id}_*', 'pagnao_${id}_*']) {
    await _apagar(b, padrao);
  }
}

Future<Map<String, Pagamento>> _pagos(Banco b) async => {
      for (final e in (await _ler(b, 'pago_*')).entries)
        e.key: Pagamento(DateTime.parse(e.value['data'] as String), (e.value['valor'] as num).toDouble(),
            e.value['forma'] as String, e.value['lanc'] as List?, e.value['manual'] == true)
    };

String _mes(DateTime d) => _iso(d).substring(0, 7);

Ocorrencia? _ocorrencia(ContaPagar c, int ano, int mes, Map<String, Pagamento> pagos, DateTime hoje) {
  final n = (ano - c.vencimento.year) * 12 + mes - c.vencimento.month;
  final vezes = c.vezes;
  if (n < 0 || (vezes != null && n >= vezes)) return null;
  final venc = _noMes(ano, mes, c.vencimento.day);
  final chaveMes = _mes(venc);
  final paga = pagos['pago_${c.id}_$chaveMes'];
  // em UTC para o horário de verão não comer um dia
  final dias = DateTime.utc(venc.year, venc.month, venc.day)
      .difference(DateTime.utc(hoje.year, hoje.month, hoje.day))
      .inDays;
  final situacao = paga != null ? 'paga' : dias < 0 ? 'atrasada' : dias <= pertoDias ? 'vence' : 'a_vencer';
  final parcela = vezes == 1 ? 'uma vez' : vezes != null ? '${c.primeira + n} de ${c.primeira + vezes - 1}' : 'todo mês';
  return Ocorrencia(c, chaveMes, venc, parcela, paga, situacao, dias.abs());
}

/// As contas do mês. No mês de hoje vêm junto as que ficaram para trás sem pagar.
Future<List<Ocorrencia>> doMes(Banco b, int ano, int mes, DateTime hoje) async {
  final contas = await listar(b);
  final pagos = await _pagos(b);
  final atrasadas = <Ocorrencia>[];
  if (ano == hoje.year && mes == hoje.month) {
    for (var k = _atrasoMaximo; k > 0; k--) {
      final d = DateTime(ano, mes - k);
      for (final c in contas) {
        final o = _ocorrencia(c, d.year, d.month, pagos, hoje);
        if (o != null && o.paga == null) atrasadas.add(o);
      }
    }
  }
  final deste = [for (final c in contas) ?_ocorrencia(c, ano, mes, pagos, hoje)]
    ..sort((a, b) => a.vencimento != b.vencimento
        ? a.vencimento.compareTo(b.vencimento)
        : a.conta.nome.toLowerCase().compareTo(b.conta.nome.toLowerCase()));
  return [...atrasadas, ...deste];
}

/// Atrasadas e as que vencem nos próximos dias (inclusive as do comecinho do mês que vem).
Future<List<Ocorrencia>> avisos(Banco b, DateTime hoje) async {
  final contas = await listar(b);
  final pagos = await _pagos(b);
  final prox = DateTime(hoje.year, hoje.month + 1);
  return [
    ...await doMes(b, hoje.year, hoje.month, hoje),
    for (final c in contas) ?_ocorrencia(c, prox.year, prox.month, pagos, hoje)
  ].where((o) => o.situacao == 'atrasada' || o.situacao == 'vence').toList();
}

List<dynamic> _chaveLanc(Lancamento l) => [_iso(l.data), _norm(l.descricao), _r(l.valor)];
String _txt(List<dynamic> k) => '${k[0]}|${k[1]}|${(k[2] as num).toStringAsFixed(2)}';

/// forma "dinheiro": o gasto é lançado na hora, porque nenhum extrato vai trazê-lo. "banco": só marca.
Future<void> pagar(Banco b, String id, String mes, DateTime data, double valor, String forma) async {
  final conta = (await listar(b)).firstWhere((c) => c.id == id);
  List<dynamic>? lanc;
  if (forma == 'dinheiro') {
    final cats = await b.categorias('saida');
    final cat = cats.where((c) => c.nome == conta.categoria).firstOrNull ??
        cats.where((c) => c.nome == 'Outras despesas').firstOrNull ??
        cats.first;
    await b.salvarLancamento(
        Lancamento(data: data, descricao: conta.nome, valor: valor, tipo: 'saida', categoriaId: cat.id));
    lanc = [_iso(data), _norm(conta.nome), _r(valor)];
  }
  await b.definirConfig('pago_${id}_$mes', jsonEncode(
      {'data': _iso(data), 'forma': forma, 'lanc': lanc, 'manual': forma == 'dinheiro', 'valor': _r(valor)}));
}

Future<Set<int>> _idsManuais(Banco b) async => {
      for (final r in await b.db.query('lancamentos', columns: ['id'], where: "origem IS NULL OR origem = 'manual'"))
        r['id'] as int
    };

Future<List<Lancamento>> _todos(Banco b) => b.lancamentosEntre(DateTime(1900), DateTime(2200));

Future<void> _apagarAnotado(Banco b, List<dynamic> chave) async {
  final manuais = await _idsManuais(b);
  final l = (await _todos(b)).where((l) => manuais.contains(l.id) && _txt(_chaveLanc(l)) == _txt(chave)).firstOrNull;
  if (l != null) await b.excluirLancamento(l.id!);
}

Future<void> desmarcar(Banco b, String id, String mes) async {
  final p = (await _pagos(b))['pago_${id}_$mes'];
  if (p != null && p.manual && p.lanc != null) await _apagarAnotado(b, p.lanc!);
  await _apagar(b, 'pago_${id}_$mes');
}

Set<String> _palavras(String t) => {for (final p in _norm(t).split(' ')) if (p.length >= 4) p};

/// Pode ser a mesma conta: valor quase igual (juros, centavos) ou, com o mesmo nome ou categoria, até 30%.
bool parecida(double valor, String nome, String categoria, double outroValor, String outroNome, String outraCategoria) {
  final dif = (outroValor - valor).abs();
  if (dif <= (valor * 0.03 > 5 ? valor * 0.03 : 5)) return true;
  final junto = _palavras(nome).intersection(_palavras(outroNome)).isNotEmpty ||
      (categoria == outraCategoria && categoria != '' && categoria != 'Outras despesas');
  return junto && dif <= valor * 0.3;
}

String _nao(String id, String mes, List<dynamic> k) =>
    'pagnao_${id}_${mes}_${k[0]}_${(k[2] as num).toStringAsFixed(2)}_${k[1]}';

/// Pagamentos do extrato que combinam com uma conta, para a pessoa confirmar.
Future<List<Sugestao>> sugestoes(Banco b, DateTime hoje) async {
  final contas = await listar(b);
  if (contas.isEmpty) return const [];
  final pagos = await _pagos(b);
  final recusados = (await _ler(b, 'pagnao_*')).keys.toSet();
  final abertas = <Ocorrencia>[];
  for (var k = _atrasoMaximo; k > -2; k--) {
    final d = DateTime(hoje.year, hoje.month - k);
    for (final c in contas) {
      final o = _ocorrencia(c, d.year, d.month, pagos, hoje);
      if (o != null && (o.paga == null || o.paga!.manual || o.paga!.lanc == null)) abertas.add(o);
    }
  }
  final ligados = [for (final p in pagos.values) if (p.lanc != null && !p.manual) _txt(p.lanc!)];
  final manuais = await _idsManuais(b);
  final livres = <Lancamento>[];
  for (final l in (await _todos(b)).reversed) {
    if (l.tipo != 'saida' || l.interna || manuais.contains(l.id)) continue;
    if (!ligados.remove(_txt(_chaveLanc(l)))) livres.add(l);
  }
  final pares = <(double, int, int, int)>[];
  for (var i = 0; i < abertas.length; i++) {
    final o = abertas[i];
    final paga = o.paga;
    final base = paga?.data ?? o.vencimento;
    final valor = paga?.valor ?? o.conta.valor;
    final de = DateTime(base.year, base.month, base.day - (paga != null ? 7 : _antes));
    final ate = DateTime(base.year, base.month, base.day + (paga != null ? 7 : _depois));
    for (var j = 0; j < livres.length; j++) {
      final l = livres[j];
      if (!l.data.isBefore(de) && !l.data.isAfter(ate) &&
          !recusados.contains(_nao(o.conta.id, o.mes, _chaveLanc(l))) &&
          parecida(valor, o.conta.nome, o.conta.categoria, l.valor, l.descricao, l.categoria)) {
        pares.add(((l.valor - valor).abs(), l.data.difference(base).inDays.abs(), i, j));
      }
    }
  }
  pares.sort((a, b) => a.$1 != b.$1
      ? a.$1.compareTo(b.$1)
      : a.$2 != b.$2
          ? a.$2.compareTo(b.$2)
          : a.$3 != b.$3
              ? a.$3.compareTo(b.$3)
              : a.$4.compareTo(b.$4));
  final usadas = <int>{}, gastos = <int>{};
  final saida = <(int, Sugestao)>[];
  for (final (_, _, i, j) in pares) {
    if (usadas.contains(i) || gastos.contains(j)) continue;
    usadas.add(i);
    gastos.add(j);
    saida.add((i, Sugestao(abertas[i], livres[j], abertas[i].paga?.manual == true ? 'mesmo' : 'essa')));
  }
  saida.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final s in saida) s.$2];
}

Future<void> confirmar(Banco b, Sugestao s) async {
  if (s.tipo == 'mesmo') await _apagarAnotado(b, s.conta.paga!.lanc!);
  await b.definirConfig('pago_${s.conta.conta.id}_${s.conta.mes}', jsonEncode({
    'data': _iso(s.lanc.data), 'forma': 'banco', 'lanc': _chaveLanc(s.lanc), 'manual': false,
    'valor': _r(s.lanc.valor)
  }));
}

Future<void> recusar(Banco b, Sugestao s) =>
    b.definirConfig(_nao(s.conta.conta.id, s.conta.mes, _chaveLanc(s.lanc)), '1');

/// As contas do mês no formato dos "previstos" do calendário. As pagas vêm marcadas: não entram nas somas,
/// só servem para a previsão não repetir a mesma conta que ela já reconheceu nos extratos.
Future<List<Previsto>> previstos(Banco b, int ano, int mes, DateTime hoje) async {
  final dia1 = DateTime(hoje.year, hoje.month, hoje.day + 1);
  return [
    for (final o in await doMes(b, ano, mes, hoje))
      Previsto(
          data: ano == hoje.year && mes == hoje.month && !o.vencimento.isAfter(hoje)
              ? _noMes(ano, mes, dia1.month == mes ? dia1.day : 31)
              : o.vencimento,
          descricao: o.conta.nome, valor: o.conta.valor, tipo: 'saida', categoria: o.conta.categoria,
          esperado: true, contaPagar: true, paga: o.paga != null,
          chaveFalta: 'previsto|pagar:${o.conta.id}:${o.mes}')
  ];
}
