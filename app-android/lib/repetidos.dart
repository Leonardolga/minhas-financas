// A mesma compra escrita de jeitos diferentes (dois arquivos do banco, ou a sincronização): acha as cópias
// que já estão no app e reconhece, ao importar, o que já entrou com outro nome. Nada é apagado sozinho.
// Mesmas regras do repetidos.py do computador.
import 'dart:convert';

import 'banco.dart';
import 'formato.dart';
import 'importador.dart';

const _sobra = {
  'COMPRA', 'DEBITO', 'ELCSS', 'ELO', 'VISA', 'MASTER', 'MASTERCARD', 'CARTAO', 'PAGAMENTO', 'PAG', 'DEB', 'PIX',
  'TRANSF', 'TRANSFERENCIA', 'ENVIADO', 'RECEBIDO', 'QR', 'CODE', 'DE', 'DA', 'DO', 'NO', 'NA'
};

/// O que sobra da descrição sem números, pontuação e palavras de formalidade, tudo junto.
String nomeDaCompra(String descricao) => [
      for (final m in RegExp('[A-Z]+').allMatches(normalizar(descricao)))
        if (!_sobra.contains(m.group(0))) m.group(0)!
    ].join();

bool mesmoNome(String a, String b) {
  var x = nomeDaCompra(a), y = nomeDaCompra(b);
  if (x.length > y.length) (x, y) = (y, x);
  return x.isNotEmpty && (x == y || (x.length >= 5 && y.startsWith(x)));
}

String _semNumeros(String s) => normalizar(s.replaceAll(RegExp(r'\d+'), ' '));

String _chave(DateTime data, double comSinal) =>
    '${data.year}-${data.month}-${data.day}|${comSinal.abs().toStringAsFixed(2)}|${comSinal > 0}';

/// Grupos (2 ou mais) com mesmo dia, valor, entrada/saída, conta e nome. [descartados]: ids que a pessoa
/// disse serem compras de verdade.
List<List<Lancamento>> achar(List<Lancamento> lancs, [Set<int> descartados = const {}]) {
  final mesmos = <String, List<Lancamento>>{};
  for (final l in [...lancs]..sort((a, b) => a.id!.compareTo(b.id!))) {
    mesmos.putIfAbsent(_chave(l.data, l.comSinal), () => []).add(l);
  }
  final grupos = <List<Lancamento>>[];
  for (final itens in mesmos.values) {
    final deste = <List<Lancamento>>[];
    for (final l in itens) {
      final g = deste
          .where((g) =>
              mesmoNome(g.first.descricao, l.descricao) &&
              g.every((y) => y.contaId == null || l.contaId == null || y.contaId == l.contaId))
          .firstOrNull;
      g == null ? deste.add([l]) : g.add(l);
    }
    grupos.addAll(deste.where((g) => g.length > 1 && !g.every((y) => descartados.contains(y.id))));
  }
  return grupos..sort((a, b) => a.first.data.compareTo(b.first.data));
}

/// [novos]: (data, descrição, valor com sinal) do arquivo; [existentes]: o que já foi importado na conta;
/// [exatas]: índices de [novos] que já casaram pela chave. Devolve os outros índices que já estão no app.
/// Com [soPeloNome] falso (conta que já existe), vale quantas compras de mesmo dia e valor o banco traz e
/// quantas o app já tem, ainda que o nome não lembre em nada.
Set<int> jaNoApp(List<(DateTime, String, double)> novos, List<(DateTime, String, double)> existentes,
    Set<int> exatas, {bool soPeloNome = true}) {
  final livres = <String, List<String>>{};
  for (final (data, desc, valor) in existentes) {
    livres.putIfAbsent(_chave(data, valor), () => []).add(desc);
  }
  final semDono = <int>[];
  for (final i in exatas.toList()..sort()) {
    final (data, desc, valor) = novos[i]; // quem casou pela chave já tem dono
    final iguais = livres[_chave(data, valor)];
    final dono = iguais?.indexWhere((x) => _semNumeros(x) == _semNumeros(desc)) ?? -1;
    if (dono >= 0) {
      iguais!.removeAt(dono);
    } else {
      semDono.add(i);
    }
  }
  final achados = <int>{};
  for (var i = 0; i < novos.length; i++) {
    if (exatas.contains(i)) continue;
    final (data, desc, valor) = novos[i];
    final iguais = livres[_chave(data, valor)];
    final dono = iguais?.indexWhere((x) => mesmoNome(x, desc)) ?? -1;
    if (dono >= 0) {
      iguais!.removeAt(dono);
      achados.add(i);
    }
  }
  if (!soPeloNome) {
    for (final i in [
      ...semDono,
      for (var i = 0; i < novos.length; i++) if (!exatas.contains(i) && !achados.contains(i)) i
    ]) {
      final iguais = livres[_chave(novos[i].$1, novos[i].$3)];
      if (iguais != null && iguais.isNotEmpty) {
        iguais.removeAt(0);
        if (!exatas.contains(i)) achados.add(i);
      }
    }
  }
  return achados;
}

Future<Set<int>> jaComOutroNome(Banco b, List<Transacao> ts, int? contaId, Set<int> exatas) async {
  final linhas = await b.db.rawQuery(
      'SELECT data, descricao, valor, tipo FROM lancamentos WHERE chave IS NOT NULL '
      'AND (conta_id IS NULL OR conta_id IS ?)',
      [contaId]);
  return jaNoApp([
    for (final t in ts) (t.data, t.descricao, t.valor)
  ], [
    for (final l in linhas)
      (
        DateTime.parse(l['data'] as String),
        l['descricao'] as String,
        (l['tipo'] == 'entrada' ? 1 : -1) * (l['valor'] as num).toDouble()
      )
  ], exatas, soPeloNome: contaId == null);
}

Future<Set<int>> _descartados(Banco b) async =>
    {for (final x in jsonDecode(await b.config('repetidos_ok') ?? '[]') as List) x as int};

Future<List<List<Lancamento>>> repetidos(Banco b) async =>
    achar(await b.lancamentosEntre(DateTime(1900), DateTime(2200)), await _descartados(b));

Future<void> naoSaoRepetidos(Banco b, List<int> ids) async =>
    b.definirConfig('repetidos_ok', jsonEncode(({...await _descartados(b), ...ids}.toList())..sort()));

/// Fica um de cada grupo: de preferência o que já tem categoria certa, senão o mais antigo.
Future<void> apagarCopias(Banco b, List<Lancamento> grupo) async {
  const incertas = {'Outras despesas', 'Outras receitas', 'PIX'};
  final fica = grupo.where((l) => !incertas.contains(l.categoria)).firstOrNull ?? grupo.first;
  await b.excluirLancamentos([for (final l in grupo) if (l.id != fica.id) l.id!]);
}

/// As duas listas de compras (dia, valor, parcela) são quase a mesma fatura? PDF e CSV da mesma fatura dão nomes
/// e vencimentos diferentes, mas os dias e valores batem. Parcelas de números diferentes não são a mesma compra.
bool mesmaFatura(List<(DateTime, double, String)> novos, List<(DateTime, double, String)> outros) {
  if (novos.isEmpty || outros.isEmpty) return false;
  final livres = <String, List<String>>{};
  for (final (data, valor, parcela) in outros) {
    livres.putIfAbsent(_chave(data, valor) , () => []).add(parcela.trim());
  }
  var comuns = 0;
  for (final (data, valor, parcela) in novos) {
    final parcelas = livres[_chave(data, valor)];
    if (parcelas == null) continue;
    final p = parcela.trim();
    final i = parcelas.indexWhere((x) => x == p || x.isEmpty || p.isEmpty);
    if (i >= 0) {
      parcelas.removeAt(i);
      comuns++;
    }
  }
  return comuns * 5 >= (novos.length < outros.length ? novos.length : outros.length) * 3; // 60%
}
