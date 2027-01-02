// Contas a pagar: o que vence, o que já foi pago e o que o extrato mostra que foi pago.
// Fica tudo na tabela config (pagar_<id>, pago_<id>_<AAAA-MM>, pagnao_..., pagmes_/pagdaqui_ = mudanças por mês, prevmud_ =
// mudanças no que "costuma vir"), igual ao contas_pagar.py.
import 'dart:convert';
import 'dart:math';

import 'banco.dart';
import 'calendario.dart';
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
  final Map<String, dynamic>? costume; // o item "de costume" no lugar do qual ela entrou
  bool get substitui => costume != null;
  const ContaPagar(this.id, this.nome, this.valor, this.vencimento, this.vezes, this.primeira, this.categoria,
      [this.costume]);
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
  final List<Ocorrencia> opcoes; // as parcelas em aberto que este pagamento pode ser
  final bool clara; // um pagamento só, para uma conta só, com o mesmo nome
  const Sugestao(this.conta, this.lanc, this.tipo, [this.opcoes = const [], this.clara = false]);
}

/// Uma conta que o extrato marcou como paga (ou que foi marcada e o extrato não mostra).
class Novidade {
  final String id, mes, nome;
  final DateTime data;
  final double valor;
  final Map<String, dynamic>? antes; // como estava antes de o extrato marcar
  final List<dynamic>? lanc;
  const Novidade(this.id, this.mes, this.nome, this.data, this.valor, [this.antes, this.lanc]);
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
    {int? vezes, int primeira = 1, String categoria = '', String? id, Map<String, dynamic>? costume}) async {
  if (nome.trim().isEmpty) throw ArgumentError('Diga o nome da conta, por exemplo: Internet, Financiamento do carro.');
  if (valor <= 0) throw ArgumentError('O valor precisa ser maior que zero.');
  if (vezes != null && vezes < 1) throw ArgumentError('Diga quantas parcelas faltam.');
  if (id != null) {
    // mudar pelas Contas a pagar não esquece que ela entrou no lugar de um item "de costume"
    final antes = (await _ler(b, 'pagar_$id'))['pagar_$id'] as Map<String, dynamic>?;
    costume ??= antes?['costume'] as Map<String, dynamic>?;
  }
  final s = Random.secure();
  id ??= List.generate(6, (_) => s.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  await b.definirConfig('pagar_$id', jsonEncode({
    'categoria': categoria, 'nome': nome.trim(), 'primeira': primeira < 1 ? 1 : primeira, 'valor': _r(valor),
    'vencimento': _iso(vencimento), 'vezes': vezes, if (costume != null) ...{'substitui': true, 'costume': costume}
  }));
  return id;
}

Future<List<ContaPagar>> listar(Banco b) async {
  final contas = [
    for (final e in (await _ler(b, 'pagar_*')).entries)
      ContaPagar(e.key.substring(6), e.value['nome'] as String, (e.value['valor'] as num).toDouble(),
          DateTime.parse(e.value['vencimento'] as String), e.value['vezes'] as int?,
          e.value['primeira'] as int? ?? 1, e.value['categoria'] as String? ?? '', e.value['costume'] as Map<String, dynamic>?)
  ];
  return contas
    ..sort((a, b) => a.vencimento.day != b.vencimento.day
        ? a.vencimento.day.compareTo(b.vencimento.day)
        : a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));
}

/// Tira a conta e o que se sabia dos pagamentos. Os gastos lançados continuam.
Future<void> excluir(Banco b, String id) async {
  for (final padrao in ['pagar_$id', 'pago_${id}_*', 'pagnao_${id}_*', 'pagmes_${id}_*', 'pagdaqui_${id}_*']) {
    await _apagar(b, padrao);
  }
}

Future<Map<String, Pagamento>> _pagos(Banco b) async => {
      for (final e in (await _ler(b, 'pago_*')).entries)
        e.key: Pagamento(DateTime.parse(e.value['data'] as String), (e.value['valor'] as num).toDouble(),
            e.value['forma'] as String, e.value['lanc'] as List?, e.value['manual'] == true)
    };

String _mes(DateTime d) => _iso(d).substring(0, 7);

Future<Map<String, dynamic>> _ajustes(Banco b) async =>
    {...await _ler(b, 'pagmes_*'), ...await _ler(b, 'pagdaqui_*')};

Map<String, dynamic> _ajuste(Map<String, dynamic> ajustes, String id, String mes) {
  final daqui = [
    for (final k in ajustes.keys)
      if (k.startsWith('pagdaqui_${id}_') && k.substring(k.length - 7).compareTo(mes) <= 0) k
  ]..sort();
  return {
    if (daqui.isNotEmpty) ...ajustes[daqui.last] as Map<String, dynamic>,
    ...?ajustes['pagmes_${id}_$mes'] as Map<String, dynamic>?,
  };
}

Ocorrencia? _ocorrencia(ContaPagar c, int ano, int mes, Map<String, Pagamento> pagos, DateTime hoje,
    Map<String, dynamic> ajustes) {
  final n = (ano - c.vencimento.year) * 12 + mes - c.vencimento.month;
  final vezes = c.vezes;
  if (n < 0 || (vezes != null && n >= vezes)) return null;
  final chaveMes = _mes(DateTime(ano, mes));
  final paga = pagos['pago_${c.id}_$chaveMes'];
  final a = _ajuste(ajustes, c.id, chaveMes);
  if (a['fora'] == true && paga == null) return null;
  final venc = _noMes(ano, mes, a['dia'] as int? ?? c.vencimento.day);
  if (a.containsKey('valor') || a.containsKey('nome')) {
    c = ContaPagar(c.id, a['nome'] as String? ?? c.nome, (a['valor'] as num?)?.toDouble() ?? c.valor, c.vencimento,
        c.vezes, c.primeira, c.categoria, c.costume);
  }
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
  final aj = await _ajustes(b);
  final atrasadas = <Ocorrencia>[];
  if (ano == hoje.year && mes == hoje.month) {
    for (var k = _atrasoMaximo; k > 0; k--) {
      final d = DateTime(ano, mes - k);
      for (final c in contas) {
        final o = _ocorrencia(c, d.year, d.month, pagos, hoje, aj);
        if (o != null && o.paga == null) atrasadas.add(o);
      }
    }
  }
  final deste = [for (final c in contas) ?_ocorrencia(c, ano, mes, pagos, hoje, aj)]
    ..sort((a, b) => a.vencimento != b.vencimento
        ? a.vencimento.compareTo(b.vencimento)
        : a.conta.nome.toLowerCase().compareTo(b.conta.nome.toLowerCase()));
  return [...atrasadas, ...deste];
}

/// Atrasadas e as que vencem nos próximos dias (inclusive as do comecinho do mês que vem).
Future<List<Ocorrencia>> avisos(Banco b, DateTime hoje) async {
  final contas = await listar(b);
  final pagos = await _pagos(b);
  final aj = await _ajustes(b);
  final prox = DateTime(hoje.year, hoje.month + 1);
  return [
    ...await doMes(b, hoje.year, hoje.month, hoje),
    for (final c in contas) ?_ocorrencia(c, prox.year, prox.month, pagos, hoje, aj)
  ].where((o) => o.situacao == 'atrasada' || o.situacao == 'vence').toList();
}

List<dynamic> _chaveLanc(Lancamento l) => [_iso(l.data), _norm(l.descricao), _r(l.valor)];
String _txt(List<dynamic> k) => '${k[0]}|${k[1]}|${(k[2] as num).toStringAsFixed(2)}';

/// forma "dinheiro": o gasto é lançado na hora, porque nenhum extrato vai trazê-lo. "banco": só marca.
Future<void> pagar(Banco b, String id, String mes, DateTime data, double valor, String forma) async {
  final conta = (await listar(b)).firstWhere((c) => c.id == id);
  if ((await _pagos(b)).containsKey('pago_${id}_$mes')) {
    throw StateError('Essa conta já está marcada como paga neste mês. Se foi engano, desmarque antes.');
  }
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

bool _manual(Map<String, Object?> l) => l['origem'] == null || l['origem'] == 'manual';
String _linha(Map<String, Object?> l) =>
    _txt([l['data'], _norm(l['descricao'] as String), (l['valor'] as num).toDouble()]);

/// Apagou o gasto de uma conta paga (anotado em dinheiro ou vindo do extrato): ela volta a não paga, se não
/// sobrou outro lançamento igual para ela.
Future<void> soltarPagos(Banco b, List<Map<String, Object?>> apagados) async {
  final sumiram = {for (final l in apagados) if (l['tipo'] == 'saida') '${_manual(l)}|${_linha(l)}'};
  if (sumiram.isEmpty) return;
  final ficaram = <String, int>{};
  for (final l in await b.db.query('lancamentos',
      columns: ['data', 'descricao', 'valor', 'origem'], where: "tipo = 'saida'")) {
    final k = '${_manual(l)}|${_linha(l)}';
    ficaram[k] = (ficaram[k] ?? 0) + 1;
  }
  final ligados = <String, List<String>>{};
  for (final e in (await _pagos(b)).entries) {
    if (e.value.lanc != null) ligados.putIfAbsent('${e.value.manual}|${_txt(e.value.lanc!)}', () => []).add(e.key);
  }
  for (final k in sumiram) {
    for (final chave in ((ligados[k] ?? [])..sort()).skip(ficaram[k] ?? 0)) {
      await _apagar(b, chave);
    }
  }
}

/// O lançamento de uma conta paga foi editado: o pagamento acompanha (dia, valor e nome). Se deixou de ser um
/// gasto, a conta volta a não paga.
Future<void> religar(Banco b, Map<String, Object?> antes, Map<String, Object?> depois) async {
  if (antes['tipo'] != 'saida') return;
  final velha = _linha(antes), manual = _manual(antes);
  final pagos = await _pagos(b);
  for (final chave in pagos.keys.toList()..sort()) {
    final p = pagos[chave]!;
    if (p.manual != manual || p.lanc == null || _txt(p.lanc!) != velha) continue;
    if (depois['tipo'] != 'saida') {
      await _apagar(b, chave);
    } else if (_linha(depois) != velha) {
      final valor = _r((depois['valor'] as num).toDouble());
      await b.definirConfig(chave, jsonEncode({
        'data': depois['data'], 'forma': p.forma, 'manual': p.manual, 'valor': valor,
        'lanc': [depois['data'], _norm(depois['descricao'] as String), valor]
      }));
    }
    return;
  }
}

Future<void> desmarcar(Banco b, String id, String mes) async {
  final p = (await _pagos(b))['pago_${id}_$mes'];
  if (p != null && p.manual && p.lanc != null) await _apagarAnotado(b, p.lanc!);
  await _apagar(b, 'pago_${id}_$mes');
}

Set<String> _palavras(String t) => {for (final p in _norm(t).split(' ')) if (p.length >= 4) p};

bool mesmoNome(String nome, String outro) => _palavras(nome).intersection(_palavras(outro)).isNotEmpty;

/// Pode ser a mesma conta: valor quase igual (juros, centavos) ou, com o mesmo nome ou categoria, até 30%.
bool parecida(double valor, String nome, String categoria, double outroValor, String outroNome, String outraCategoria) {
  final dif = (outroValor - valor).abs();
  if (dif <= (valor * 0.03 > 5 ? valor * 0.03 : 5)) return true;
  final junto = mesmoNome(nome, outroNome) ||
      (categoria == outraCategoria && categoria != '' && categoria != 'Outras despesas');
  return junto && dif <= valor * 0.3;
}

String _nao(String id, String mes, List<dynamic> k) =>
    'pagnao_${id}_${mes}_${k[0]}_${(k[2] as num).toStringAsFixed(2)}_${k[1]}';

// palavras que aparecem em qualquer pagamento: sozinhas não dizem de qual conta é
const _genericas = 'conta pagamento pagto boleto parcela debito automatico transferencia enviado enviada fatura '
    'cartao banco mensalidade compra';
const _folgaExtrato = 3; // dias que o banco pode levar para mostrar um pagamento

bool _nomeClaro(String nome, String outro) =>
    _palavras(nome).difference(_palavras(_genericas)).intersection(_palavras(outro)).isNotEmpty;

/// Para marcar sozinho: o nome de verdade e, se o valor mudou, o nome inteiro da conta (uma palavra solta em comum,
/// como "casa", junta gastos de coisas diferentes).
bool _semDuvida(String nome, double valor, String outro, double outroValor) {
  if (!_nomeClaro(nome, outro)) return false;
  if ((outroValor - valor).abs() <= (valor * 0.03 > 5 ? valor * 0.03 : 5)) return true;
  return _palavras(outro).containsAll(_palavras(nome).difference(_palavras(_genericas)));
}

/// Pagamentos do extrato que combinam com uma conta, para a pessoa confirmar.
Future<List<Sugestao>> sugestoes(Banco b, DateTime hoje) async {
  final contas = await listar(b);
  if (contas.isEmpty) return const [];
  final pagos = await _pagos(b);
  final recusados = (await _ler(b, 'pagnao_*')).keys.toSet();
  final aj = await _ajustes(b);
  final abertas = <Ocorrencia>[];
  for (var k = _atrasoMaximo; k > -2; k--) {
    final d = DateTime(hoje.year, hoje.month - k);
    for (final c in contas) {
      final o = _ocorrencia(c, d.year, d.month, pagos, hoje, aj);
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
  final contasDe = <int, Set<int>>{}, pagamentosDe = <int, Set<int>>{};
  for (final (_, _, i, j) in pares) {
    contasDe.putIfAbsent(j, () => {}).add(i);
    pagamentosDe.putIfAbsent(i, () => {}).add(j);
  }
  final usadas = <int>{}, gastos = <int>{};
  final saida = <(int, Sugestao)>[];
  for (final (_, _, primeiro, j) in pares) {
    if (usadas.contains(primeiro) || gastos.contains(j)) continue;
    // duas parcelas em aberto e um pagamento só: começa pela mais antiga
    final opcoes = [
      for (final k in contasDe[j]!)
        if (abertas[k].conta.id == abertas[primeiro].conta.id && !usadas.contains(k)) k
    ]..sort();
    final i = opcoes.first;
    usadas.add(i);
    gastos.add(j);
    final clara = contasDe[j]!.length == 1 &&
        pagamentosDe[i]!.length == 1 &&
        _semDuvida(abertas[i].conta.nome, abertas[i].conta.valor, livres[j].descricao, livres[j].valor);
    saida.add((
      i,
      Sugestao(abertas[i], livres[j], abertas[i].paga?.manual == true ? 'mesmo' : 'essa',
          [for (final k in opcoes) abertas[k]], clara)
    ));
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

Future<Map<String, dynamic>?> _registro(Banco b, String id, String mes) async =>
    (await _ler(b, 'pago_${id}_$mes'))['pago_${id}_$mes'] as Map<String, dynamic>?;

Novidade _novidade(String id, String mes, String nome, Map<String, dynamic> r) => Novidade(
    id, mes, nome, DateTime.parse(r['data'] as String), (r['valor'] as num).toDouble(),
    (r['auto'] as Map?)?['antes'] as Map<String, dynamic>?, r['lanc'] as List?);

/// Marca sozinho as contas que o extrato mostra sem deixar dúvida. O que a pessoa já tinha marcado passa a
/// seguir o dia e o valor do extrato, e só vira aviso se o dia mudou.
Future<List<Novidade>> marcarPeloExtrato(Banco b, DateTime hoje) async {
  final feitas = <Novidade>[];
  for (final s in await sugestoes(b, hoje)) {
    if (!s.clara || s.tipo != 'essa') continue;
    final id = s.conta.conta.id, mes = s.conta.mes;
    final antes = await _registro(b, id, mes);
    await confirmar(b, s);
    final r = (await _registro(b, id, mes))!;
    r['auto'] = {'antes': antes, 'visto': antes != null && antes['data'] == r['data']};
    await b.definirConfig('pago_${id}_$mes', jsonEncode(r));
    feitas.add(_novidade(id, mes, s.conta.conta.nome, r));
  }
  return feitas;
}

/// O que foi marcado pelo extrato e a pessoa ainda não viu.
Future<List<Novidade>> novidades(Banco b) async {
  final nomes = {for (final c in await listar(b)) c.id: c.nome};
  final regs = await _ler(b, 'pago_*');
  return [
    for (final chave in regs.keys.toList()..sort())
      if (nomes[chave.substring(5, chave.lastIndexOf('_'))] != null &&
          regs[chave]['auto'] != null &&
          regs[chave]['auto']['visto'] != true)
        _novidade(chave.substring(5, chave.lastIndexOf('_')), chave.substring(chave.lastIndexOf('_') + 1),
            nomes[chave.substring(5, chave.lastIndexOf('_'))]!, regs[chave] as Map<String, dynamic>)
  ];
}

Future<void> visto(Banco b, Novidade x) async {
  final r = await _registro(b, x.id, x.mes);
  if (r == null || r['auto'] == null) return;
  r['auto']['visto'] = true;
  await b.definirConfig('pago_${x.id}_${x.mes}', jsonEncode(r));
}

/// "Não é essa": volta ao que estava e não junta mais esse pagamento com essa conta.
Future<void> desfazerAutomatico(Banco b, Novidade x) async {
  if (x.antes != null) {
    await b.definirConfig('pago_${x.id}_${x.mes}', jsonEncode(x.antes));
  } else {
    await _apagar(b, 'pago_${x.id}_${x.mes}');
  }
  await b.definirConfig(_nao(x.id, x.mes, x.lanc!), '1');
}

Future<String?> _ultimoExtrato(Banco b) async {
  final u = await b.db.rawQuery("SELECT MAX(data) AS d FROM lancamentos WHERE origem IS NOT NULL AND origem != 'manual'");
  return u.first['d'] as String?;
}

/// Marcadas como pagas no banco, num dia que o extrato já cobre, sem o pagamento aparecer.
Future<List<Novidade>> semExtrato(Banco b, DateTime hoje) async {
  final ultimo = await _ultimoExtrato(b);
  if (ultimo == null) return const [];
  final nomes = {for (final c in await listar(b)) c.id: c.nome};
  final regs = await _ler(b, 'pago_*');
  final saida = <Novidade>[];
  for (final chave in regs.keys.toList()..sort()) {
    final corte = chave.lastIndexOf('_');
    final id = chave.substring(5, corte), mes = chave.substring(corte + 1);
    final r = regs[chave] as Map<String, dynamic>;
    if (nomes[id] == null || r['manual'] == true || r['lanc'] != null || r['por_fora'] == true) continue;
    final d = DateTime.parse(r['data'] as String);
    if (ultimo.compareTo(_iso(DateTime(d.year, d.month, d.day + _folgaExtrato))) < 0) continue;
    saida.add(_novidade(id, mes, nomes[id]!, r));
  }
  if (saida.isEmpty) return saida;
  // se o extrato tem um parecido, quem pergunta é o "Parece que você já pagou"
  final comSugestao = {for (final s in await sugestoes(b, hoje)) '${s.conta.conta.id}|${s.conta.mes}'};
  return [for (final x in saida) if (!comSugestao.contains('${x.id}|${x.mes}')) x];
}

/// Foi paga por um banco cujo extrato não está aqui: não perguntar de novo.
Future<void> pagueiPorFora(Banco b, Novidade x) async {
  final r = await _registro(b, x.id, x.mes);
  if (r != null) await b.definirConfig('pago_${x.id}_${x.mes}', jsonEncode({...r, 'por_fora': true}));
}

/// As contas do mês no formato dos "previstos" do calendário. As pagas vêm marcadas: não entram nas somas,
/// só servem para a previsão não repetir a mesma conta que ela já reconheceu nos extratos.
/// As contas cadastradas do mês, para o Fechamento (contas_pagar.do_fechamento no computador).
Future<List<({String nome, double valor, int dia, List<dynamic>? lanc})>> doFechamento(Banco b, int ano, int mes) async {
  final chave = '$ano-${'$mes'.padLeft(2, '0')}';
  return [
    for (final o in await doMes(b, ano, mes, DateTime(ano, mes, 1)))
      if (o.mes == chave) (nome: o.conta.nome, valor: o.conta.valor, dia: o.vencimento.day, lanc: o.paga?.lanc)
  ];
}

Future<List<Previsto>> previstos(Banco b, int ano, int mes, DateTime hoje) async {
  final dia1 = DateTime(hoje.year, hoje.month, hoje.day + 1);
  final saida = [
    for (final o in await doMes(b, ano, mes, hoje))
      Previsto(
          data: ano == hoje.year && mes == hoje.month && !o.vencimento.isAfter(hoje)
              ? _noMes(ano, mes, dia1.month == mes ? dia1.day : 31)
              : o.vencimento,
          diaVencimento: o.vencimento.day,
          descricao: o.conta.nome, valor: o.conta.valor, tipo: 'saida', categoria: o.conta.categoria,
          esperado: true, contaPagar: true, paga: o.paga != null, substitui: o.conta.substitui,
          atrasadaDesde: o.situacao == 'atrasada' ? o.vencimento : null,
          chaveFalta: 'previsto|pagar:${o.conta.id}:${o.mes}')
  ];
  if (ano == hoje.year && mes == hoje.month) await _pagasForaDoExtrato(b, hoje, saida);
  return saida;
}

/// Marcada como paga no banco e o extrato ainda não trouxe: o dinheiro já saiu, então continua no saldo previsto
/// e no que falta. Quando o extrato passar do dia do pagamento, quem conta é o lançamento.
Future<void> _pagasForaDoExtrato(Banco b, DateTime hoje, List<Previsto> saida) async {
  final ultimo = await _ultimoExtrato(b);
  final contas = {for (final c in await listar(b)) c.id: c};
  final dia1 = DateTime(hoje.year, hoje.month, hoje.day + 1);
  final amanha = _noMes(hoje.year, hoje.month, dia1.month == hoje.month ? dia1.day : 31);
  final pagos = await _pagos(b);
  for (final chave in pagos.keys.toList()..sort()) {
    final p = pagos[chave]!;
    final corte = chave.lastIndexOf('_');
    final id = chave.substring('pago_'.length, corte), mes = chave.substring(corte + 1);
    final c = contas[id];
    if (c == null || p.manual || p.lanc != null || (ultimo != null && _iso(p.data).compareTo(ultimo) < 0)) continue;
    final ref = 'previsto|pagar:$id:$mes';
    saida.removeWhere((x) => x.chaveFalta == ref);
    saida.add(Previsto(
        data: p.data.isAfter(amanha) ? p.data : amanha,
        diaVencimento: c.vencimento.day,
        descricao: '${c.nome} (paga, falta no extrato)', valor: p.valor, tipo: 'saida', categoria: c.categoria,
        esperado: true, contaPagar: true, faltaExtrato: true, pagaEm: p.data, substitui: c.substitui, chaveFalta: ref));
  }
}

// ---------- editar o mês que ainda não chegou ----------

Future<List<Map<String, dynamic>>> mudancas(Banco b) async => [
      for (final e in (await _ler(b, 'prevmud_*')).entries)
        {...e.value as Map<String, dynamic>, 'id': e.key.substring(8)}
    ];

String _novoId() {
  final s = Random.secure();
  return List.generate(6, (_) => s.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Guarda o que a pessoa mudou num item "de costume". Vale só no mês ou dali em diante.
Future<void> _mudarCostume(
    Banco b, Map<String, dynamic> ref, String mes, bool todoMes, Map<String, dynamic> campos) async {
  bool mesmo(Map<String, dynamic> m) =>
      m['novo'] != true && m['tipo'] == ref['tipo'] && m['chave'] == ref['chave'] && m['dia_meio'] == ref['dia_meio'];
  String? id;
  for (final m in await mudancas(b)) {
    if (!mesmo(m)) continue;
    if (m[todoMes ? 'desde' : 'mes'] == mes) {
      id = m['id'] as String; // a mesma decisão, refeita
    } else if (todoMes &&
        (((m['mes'] as String?)?.compareTo(mes) ?? -1) >= 0 || ((m['desde'] as String?)?.compareTo(mes) ?? -1) > 0)) {
      await _apagar(b, 'prevmud_${m['id']}'); // a decisão nova vale mais que as antigas dali em diante
    }
  }
  if (todoMes) {
    for (final m in await mudancas(b)) {
      if (mesmo(m) && m['mes'] == mes) await _apagar(b, 'prevmud_${m['id']}');
    }
  }
  await b.definirConfig('prevmud_${id ?? _novoId()}', jsonEncode({...ref, todoMes ? 'desde' : 'mes': mes, ...campos}));
}

Future<void> _mudarConta(Banco b, String conta, String mes, bool todoMes, Map<String, dynamic> campos) async {
  if (todoMes) {
    for (final padrao in ['pagmes_${conta}_*', 'pagdaqui_${conta}_*']) {
      for (final chave in (await _ler(b, padrao)).keys) {
        if (chave.substring(chave.length - 7).compareTo(mes) >= 0) await _apagar(b, chave);
      }
    }
    await b.definirConfig('pagdaqui_${conta}_$mes', jsonEncode(campos));
  } else {
    final chave = 'pagmes_${conta}_$mes';
    final antes = (await _ler(b, chave))[chave] as Map<String, dynamic>?;
    await b.definirConfig(chave, jsonEncode({...?antes, ...campos}));
  }
}

void _conferir(String nome, double valor) {
  if (nome.trim().isEmpty) throw ArgumentError('Diga o nome.');
  if (valor <= 0) throw ArgumentError('O valor precisa ser maior que zero.');
}

/// Uma conta vai para as Contas a pagar; uma entrada fica no calendário (ou vem todo mês).
Future<void> adicionarItem(Banco b, String tipo, int ano, int mes, String nome, double valor, int dia,
    {required bool repete, String categoria = ''}) async {
  _conferir(nome, valor);
  final data = _noMes(ano, mes, dia);
  if (tipo == 'saida') {
    await salvar(b, nome, valor, data, vezes: repete ? null : 1, categoria: categoria);
  } else if (repete) {
    final id = _novoId();
    await b.definirConfig('prevmud_$id', jsonEncode({
      'novo': true, 'tipo': tipo, 'chave': 'novo:$id', 'dia_meio': data.day, 'desde': _mes(data),
      'nome': nome.trim(), 'valor': _r(valor), 'dia': data.day
    }));
  } else {
    await b.salvarPrevisto(
        Previsto(data: data, descricao: nome.trim(), valor: _r(valor), tipo: tipo, categoria: categoria));
  }
}

/// [item] é uma linha de calendario.mesFuturo.
Future<void> mudarItem(Banco b, ItemFuturo item, int ano, int mes, String nome, double valor, int dia,
    {required bool todoMes}) async {
  _conferir(nome, valor);
  final data = _noMes(ano, mes, dia), m = _mes(data), ref = item.ref!;
  if (ref['conta'] != null) {
    final c = (await listar(b)).firstWhere((x) => x.id == ref['conta']);
    if (todoMes && c.vezes == 1) {
      // era só deste mês: passa a ser todo mês
      if (c.costume != null) await _mudarCostume(b, c.costume!, m, true, {'fora': true});
      await salvar(b, c.nome, c.valor, c.vencimento, categoria: c.categoria, id: c.id);
    }
    await _mudarConta(b, ref['conta'] as String, m, todoMes, {'nome': nome.trim(), 'valor': _r(valor), 'dia': data.day});
  } else if (ref.containsKey('previsto')) {
    final p = (await b.previstos()).firstWhere((x) => x.id == ref['previsto']);
    if (todoMes) {
      await b.excluirPrevisto(p.id!);
      await adicionarItem(b, p.tipo, ano, mes, nome, valor, dia, repete: true, categoria: p.categoria);
    } else {
      await b.salvarPrevisto(Previsto(
          id: p.id, data: data, descricao: nome.trim(), valor: _r(valor), tipo: p.tipo, categoria: p.categoria,
          contaId: p.contaId));
    }
  } else if (ref['tipo'] == 'saida') {
    // conta de costume que a pessoa mexeu passa a ser uma conta a pagar
    await _mudarCostume(b, ref, m, todoMes, {'fora': true});
    await salvar(b, nome, valor, data, vezes: todoMes ? null : 1, categoria: item.categoria, costume: ref);
  } else {
    await _mudarCostume(b, ref, m, todoMes, {'nome': nome.trim(), 'valor': _r(valor), 'dia': data.day});
  }
}

Future<void> tirarItem(Banco b, ItemFuturo item, int ano, int mes, {required bool todoMes}) async {
  final m = _mes(DateTime(ano, mes)), ref = item.ref!;
  if (ref['conta'] != null) {
    await _mudarConta(b, ref['conta'] as String, m, todoMes, {'fora': true});
  } else if (ref.containsKey('previsto')) {
    await b.excluirPrevisto(ref['previsto'] as int);
  } else {
    await _mudarCostume(b, ref, m, todoMes, {'fora': true});
  }
}

// ---------- mudar direto pelo calendário ----------

/// [item] é uma linha de um dia do calendário: um [Previsto] (conta a pagar ou o que costuma vir no mês de hoje)
/// ou uma [ContaPrevista] (o que a projeção repete). [todoMes] = deste mês em diante.
Future<void> mudarNoCalendario(Banco b, Object item, int ano, int mes, double valor, {required bool todoMes}) async {
  if (item is ContaPrevista) {
    _conferir(item.nome, valor);
    await mudarItem(b, (
      dia: item.dia, nome: item.nome, valor: item.valor, categoria: item.categoria, origem: 'todo mês',
      tipo: item.tipo, ref: {'tipo': item.tipo, 'chave': item.chave, 'dia_meio': item.diaMeio},
    ), ano, mes, item.nome, valor, item.dia, todoMes: todoMes);
    return;
  }
  final p = item as Previsto;
  _conferir(p.descricao, valor);
  final v = _r(valor);
  if (p.contaPagar) {
    final id = p.chaveFalta.split(':'); // previsto|pagar:conta:mês
    await _mudarConta(b, id[1], id[2], todoMes, {'valor': v});
    return;
  }
  final ref = _refDeCostume(p), m = _mes(DateTime(ano, mes));
  if (!todoMes) {
    // continua sendo uma estimativa, só com outro valor neste mês
    final (tirados, valores) = await b.ajustesFalta(ano, mes);
    await b.definirAjustesFalta(ano, mes, tirados, {...valores, p.chaveFalta: v});
  } else if (p.tipo == 'entrada') {
    await _mudarCostume(b, ref, m, true, {'valor': v});
  } else {
    await _mudarCostume(b, ref, m, true, {'fora': true});
    await salvar(b, p.descricao, v, p.data, categoria: p.categoria, costume: ref);
  }
}

/// Não vai ter.
Future<void> tirarDoCalendario(Banco b, Object item, int ano, int mes, {required bool todoMes}) async {
  final m = _mes(DateTime(ano, mes));
  if (item is ContaPrevista) {
    await _mudarCostume(b, {'tipo': item.tipo, 'chave': item.chave, 'dia_meio': item.diaMeio}, m, todoMes, {'fora': true});
    return;
  }
  final p = item as Previsto;
  if (p.contaPagar) {
    final id = p.chaveFalta.split(':');
    await _mudarConta(b, id[1], id[2], todoMes, {'fora': true});
  } else if (todoMes) {
    await _mudarCostume(b, _refDeCostume(p), m, true, {'fora': true});
  } else {
    final (tirados, valores) = await b.ajustesFalta(ano, mes);
    await b.definirAjustesFalta(ano, mes, {...tirados, p.chaveFalta}, valores);
  }
}

Map<String, dynamic> _refDeCostume(Previsto p) {
  final corte = p.chaveFalta.lastIndexOf('|');
  return {
    'tipo': p.tipo,
    'chave': p.chaveFalta.substring(0, corte),
    'dia_meio': int.parse(p.chaveFalta.substring(corte + 1)),
  };
}

// ---------- o que vai vir e ainda não é uma conta cadastrada ----------

/// Uma linha do que vai vir: o item (como no mês futuro) e o dia em que vence.
typedef AVir = ({ItemFuturo item, DateTime vencimento});

/// O que ainda vai sair no mês e não está cadastrado: o que se repete, o que foi anotado no calendário e a fatura
/// do cartão. No mês de hoje vale a mesma lista do "Falta pagar neste mês"; mês que já passou, nada.
Future<List<AVir>> aVir(Banco b, int ano, int mes, DateTime hoje, List<Lancamento> lancs,
    {List<FaturaPrevista> faturas = const []}) async {
  final k = ano * 12 + mes, agora = hoje.year * 12 + hoje.month;
  if (k < agora) return const [];
  final todos = [...await b.previstos(), ...await previstos(b, ano, mes, hoje)];
  final fixas = await b.categoriasFixas(), muda = await mudancas(b);
  AVir linha(ItemFuturo x) => (item: x, vencimento: _noMes(ano, mes, x.dia));
  if (k > agora) {
    final r = mesFuturo(lancs, ano, mes, hoje,
        categoriasFixas: fixas, previstos: todos, faturas: faturas, mudancas: muda,
        parcelas: await b.parcelasDoMes(ano, mes));
    return [
      for (final x in r?.contas ?? const <ItemFuturo>[])
        if (x.origem == 'todo mês' || x.origem == 'anotado' || x.origem == 'fatura') linha(x)
    ];
  }
  final (tirados, valores) = await b.ajustesFalta(ano, mes);
  final (marcados, lembra) = await b.marcasFalta(ano, mes);
  final falta = faltaPagar(lancs, ano, mes, hoje,
      categoriasFixas: fixas, previstos: todos, tirados: tirados, valores: valores, marcados: marcados,
      lembra: lembra, mudancas: muda);
  final saida = <AVir>[];
  for (final i in falta?.itens ?? const <ItemFalta>[]) {
    if (!i.marcado || i.chave.startsWith('previsto|pagar:')) continue;
    final corte = i.chave.lastIndexOf('|');
    final chave = i.chave.substring(0, corte), resto = i.chave.substring(corte + 1);
    final diaMeio = int.tryParse(resto);
    final anotado = chave == 'previsto';
    saida.add(linha((
      dia: i.dia,
      nome: i.nome,
      valor: _r(i.valor),
      categoria: i.categoria,
      origem: anotado ? 'anotado' : 'todo mês',
      tipo: 'saida',
      ref: anotado
          ? {'previsto': diaMeio}
          : diaMeio == null
              ? null
              : {'tipo': 'saida', 'chave': chave, 'dia_meio': diaMeio},
    )));
  }
  return saida;
}

/// O que se repete mas não é conta (padaria, mercado...) fica à parte e não soma no que há para pagar.
(List<AVir>, List<AVir>) separarCostume(List<AVir> vem, Set<String> fixas) {
  bool costuma(AVir x) =>
      x.item.origem == 'todo mês' && x.item.categoria != 'Cartão de crédito' && !fixas.contains(x.item.categoria);
  return ([for (final x in vem) if (!costuma(x)) x], [for (final x in vem) if (costuma(x)) x]);
}

/// Passa uma linha de [aVir] para as contas cadastradas (para marcar como paga). Devolve o id da conta.
Future<String> assumir(Banco b, AVir x) async {
  final item = x.item, ref = item.ref;
  Map<String, dynamic>? costume;
  int? vezes = 1;
  if (ref != null && ref.containsKey('previsto')) {
    await b.excluirPrevisto(ref['previsto'] as int);
  } else if (ref != null) {
    costume = ref;
    vezes = null;
    await _mudarCostume(b, ref, _mes(x.vencimento), true, {'fora': true});
  }
  return salvar(b, item.nome, item.valor, x.vencimento, vezes: vezes, categoria: item.categoria, costume: costume);
}
