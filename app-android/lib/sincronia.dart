// Sincronizar PC e celular por um arquivo cifrado no Google Drive da pessoa. Porte de sincronia.py:
// junta a base (como estava na última sincronização), o que há no aparelho e o que veio no arquivo.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqflite_common/sqlite_api.dart';

import 'banco.dart' show centavos, emCentavos;
import 'copia.dart';
import 'formato.dart';
import 'importador.dart';
import 'repetidos.dart' show mesmoNome;

/// Como o normalizar do importador.py (tira os números): a chave precisa ser igual nos dois programas.
String _norm(String s) => normalizar(s.replaceAll(RegExp(r'\d+'), ' '));

const versaoArquivo = 100; // alto de propósito: o "Restaurar" recusa este arquivo
const _ordem = [
  'categorias', 'contas', 'regras', 'faturas', 'itens', 'lancamentos', 'previstos', 'orcamento', 'metas',
  'calculadora', 'config',
];
const _tabelasSql = [
  'categorias', 'contas', 'regras', 'faturas', 'fatura_itens', 'lancamentos', 'previstos', 'orcamento', 'metas',
  'calculadora', 'config',
];

typedef Doc = Map<String, Map<String, Map<String, Object?>>>;
typedef Horas = Map<String, Map<String, String>>;

class Contagem {
  int novos = 0, mudados = 0, apagados = 0, outros = 0;
  String get texto {
    final p = [
      if (novos > 0) '$novos novos',
      if (mudados > 0) '$mudados alterados',
      if (apagados > 0) '$apagados apagados',
      if (outros > 0) '$outros ajustes',
    ];
    return p.isEmpty ? 'nada' : p.join(', ');
  }
}

class Resumo {
  final Contagem recebido, enviado;
  const Resumo(this.recebido, this.enviado);
}

/// True se algo mudou neste aparelho desde a última sincronização.
Future<bool> pendente(DatabaseExecutor db) async {
  await preparar(db);
  return (await db.query('alteracoes', limit: 1)).isNotEmpty;
}

/// Troca os gatilhos das versões antigas (davam erro ao gravar) assim que o banco é aberto.
Future<void> consertarGatilhos(DatabaseExecutor db) async {
  final velhos = await db.rawQuery("SELECT 1 FROM sqlite_master WHERE type = 'trigger' AND "
      "(name LIKE 'sinc!_%' ESCAPE '!' OR name LIKE 's2!_%' ESCAPE '!') LIMIT 1");
  if (velhos.isNotEmpty) await preparar(db);
}

/// Anota a hora de cada mudança, para saber qual é a mais recente quando os dois lados mexem no mesmo.
Future<void> preparar(DatabaseExecutor db) async {
  await db.execute('CREATE TABLE IF NOT EXISTS alteracoes (tabela TEXT, linha INTEGER, quando TEXT, '
      'PRIMARY KEY (tabela, linha))');
  for (final t in _tabelasSql) {
    // as configurações da própria sincronização não contam como mudança
    final novo = t == 'config' ? " WHEN NEW.chave NOT LIKE 'sinc_%'" : '';
    final velho = t == 'config' ? " WHEN OLD.chave NOT LIKE 'sinc_%'" : '';
    for (final (nome, ev, quando, tabela, linha) in [
      ('ins', 'INSERT', novo, t, 'NEW.rowid'),
      ('upd', 'UPDATE', novo, t, 'NEW.rowid'),
      ('del', 'DELETE', velho, '!apagou $t', 'OLD.rowid'),
    ]) {
      if (nome != 'del') await db.execute('DROP TRIGGER IF EXISTS sinc_${t}_${ev.toLowerCase()}');
      await db.execute('DROP TRIGGER IF EXISTS s2_${t}_$nome');
      // sem "OR REPLACE": dentro do gatilho vale a regra de conflito do comando de fora, e a gravação falhava
      await db.execute('CREATE TRIGGER IF NOT EXISTS s3_${t}_$nome AFTER $ev ON $t$quando BEGIN '
          "DELETE FROM alteracoes WHERE tabela = '$tabela' AND linha = $linha; "
          "INSERT INTO alteracoes VALUES ('$tabela', $linha, datetime('now')); END");
    }
  }
}

/// JSON com as chaves em ordem, para comparar registros.
String _c(Object? v) => jsonEncode(v is Map ? {for (final k in v.keys.toList()..sort()) k: v[k]} : v);
String _k(List<Object?> partes) => jsonEncode(partes);
double? _n(Object? v) => v == null ? null : ((v as num) * 100).round() / 100;
int _i(Object? v, [int padrao = 0]) => v == null ? padrao : (v as num).toInt();
String _s(Object? v) => (v as String?) ?? '';

class _Local {
  final Doc doc = {};
  final Map<String, Map<String, int>> linhas = {};

  void por(String t, Iterable<(String, Map<String, Object?>, int)> itens) {
    doc[t] = {for (final (c, r, _) in itens) c: r};
    linhas[t] = {for (final (c, _, l) in itens) c: l};
  }

  /// Iguais (duas compras idênticas no dia) levam 0, 1, 2...
  void numerar(String t, List<(List<Object?>, Map<String, Object?>, int)> itens) {
    final ord = [for (final (b, r, l) in itens) (_k(b), _c(r), b, r, l)]
      ..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    final vistos = <String, int>{};
    por(t, [
      for (final (k, _, b, r, l) in ord)
        () {
          final n = vistos[k] ?? 0;
          vistos[k] = n + 1;
          return (_k([...b, n]), r, l);
        }()
    ]);
  }
}

Future<_Local> _lerLocal(DatabaseExecutor db) async {
  final s = _Local();
  final cats = {
    for (final r in await db.query('categorias')) r['id'] as int: [r['tipo'] as String, r['nome'] as String]
  };
  final contasL = await db.query('contas');
  final contas = {for (final r in contasL) r['id'] as int: r['nome'] as String};

  s.por('categorias', [
    for (final r in await db.query('categorias'))
      (_k([r['tipo'], r['nome']]), {'interna': _i(r['interna']), 'icone': _s(r['icone'])}, r['id'] as int)
  ]);
  s.por('contas', [
    for (final r in contasL)
      (
        _k([r['nome']]),
        {'banco': _s(r['banco']), 'numero': _s(r['numero']), 'saldo': _n(r['saldo']), 'saldo_data': r['saldo_data']},
        r['id'] as int
      )
  ]);
  s.por('regras', [
    for (final r in await db.query('regras'))
      (_k([r['padrao']]), {'categoria': cats[r['categoria_id']], 'automatica': _i(r['automatica'])}, r['id'] as int)
  ]);
  final fats = <int, (String, Map<String, Object?>)>{
    for (final r in await db.query('faturas'))
      r['id'] as int: (
        _k([r['banco'], _s(r['cartao']), r['vencimento']]),
        {
          'banco': r['banco'],
          'cartao': _s(r['cartao']),
          'vencimento': r['vencimento'],
          'emissao': r['emissao'],
          'total': _n(r['total'])
        }
      )
  };
  s.por('faturas', [for (final e in fats.entries) (e.value.$1, e.value.$2, e.key)]);
  final itens = <(List<Object?>, Map<String, Object?>, int)>[];
  for (final r in await db.query('fatura_itens')) {
    final f = fats[r['fatura_id']]!.$1;
    final valor = _n(r['valor']), parcela = _s(r['parcela']);
    itens.add((
      [f, r['data'], _norm(r['descricao'] as String), valor, parcela],
      {
        'fatura': f,
        'data': r['data'],
        'descricao': r['descricao'],
        'valor': valor,
        'parcela': parcela,
        'internacional': _i(r['internacional']),
        'categoria': cats[r['categoria_id']],
      },
      r['id'] as int
    ));
  }
  s.numerar('itens', itens);

  final lancs = await db.query('lancamentos', where: 'valor > 0');
  final ls = <(List<Object?>, Map<String, Object?>, int)>[];
  for (final r in lancs) {
    final conta = contas[r['conta_id']] ?? '';
    final valor = _n(r['valor']);
    ls.add((
      [r['data'], _norm(r['descricao'] as String), valor, r['tipo'], conta],
      {
        'data': r['data'],
        'descricao': r['descricao'],
        'valor': valor,
        'tipo': r['tipo'],
        'categoria': cats[r['categoria_id']],
        'conta': conta,
        'forma': _s(r['forma']),
        'pessoa': _s(r['pessoa']),
        'fixa': r['fixa'],
        'origem': r['origem'] ?? 'manual',
        'importado': r['chave'] == null || r['chave'] == '' ? 0 : 1,
        'par': null,
      },
      r['id'] as int
    ));
  }
  s.numerar('lancamentos', ls);
  final porId = {for (final e in s.linhas['lancamentos']!.entries) e.value: e.key};
  for (final r in lancs) {
    final par = porId[r['par_id']];
    if (par != null) s.doc['lancamentos']![porId[r['id']]!]!['par'] = par;
  }

  final prevs = <(List<Object?>, Map<String, Object?>, int)>[];
  for (final r in await db.query('previstos')) {
    final conta = contas[r['conta_id']] ?? '';
    final valor = _n(r['valor']);
    prevs.add((
      [r['data'], _norm(r['descricao'] as String), valor, r['tipo'], conta],
      {
        'data': r['data'],
        'descricao': r['descricao'],
        'valor': valor,
        'tipo': r['tipo'],
        'categoria': _s(r['categoria']),
        'conta': conta
      },
      r['id'] as int
    ));
  }
  s.numerar('previstos', prevs);

  s.por('orcamento', [
    for (final r in await db.query('orcamento'))
      (_k(cats[r['categoria_id']]!), {'valor': _n(r['valor'])}, r['categoria_id'] as int)
  ]);
  s.por('metas', [
    for (final r in await db.query('metas'))
      (
        _k([r['nome']]),
        {
          'nome': r['nome'],
          'alvo': _n(r['alvo']),
          'prazo': _s(r['prazo']).isEmpty ? null : r['prazo'],
          'inicial': _n(r['guardado'] ?? 0),
          'usar_poupanca': _i(r['usar_poupanca']),
          'criada': _s(r['criada']).length > 10 ? _s(r['criada']).substring(0, 10) : _s(r['criada']),
          'parte': _n(r['parte'] ?? 100),
        },
        r['id'] as int
      )
  ]);
  s.numerar('calculadora', [
    for (final r in await db.query('calculadora'))
      (
        [r['tipo'], r['nome']],
        {
          'tipo': r['tipo'], 'nome': r['nome'], 'valor': _n(r['valor']),
          // dia e grupo só vão quando preenchidos: arquivos antigos, sem eles, continuam iguais
          if (r['dia'] != null) 'dia': r['dia'],
          if (r['grupo'] != null) 'grupo': r['grupo'],
        },
        r['id'] as int
      )
  ]);

  final conf = <(String, Map<String, Object?>, int)>[];
  for (final r in await db.rawQuery('SELECT rowid AS linha, chave, valor FROM config WHERE chave IN '
      "('nomes_internos', 'categorias_fixas', 'nomes_juntos', 'nomes_diferentes', 'nomes_sozinhos') OR chave GLOB 'falta_*' OR chave GLOB 'ancoras_*' "
      "OR chave GLOB 'pagar_*' OR chave GLOB 'pago_*' OR chave GLOB 'pagnao_*' "
      "OR chave GLOB 'pagmes_*' OR chave GLOB 'pagdaqui_*' OR chave GLOB 'prevmud_*' OR chave GLOB 'separado_*' OR chave GLOB 'orcmes_*'")) {
    var chave = r['chave'] as String;
    if (chave.startsWith('ancoras_')) {
      // o id da conta muda de um aparelho para o outro: vai o nome
      final nome = contas[int.tryParse(chave.substring(8))];
      if (nome == null) continue;
      chave = 'ancoras:$nome';
    }
    conf.add((_k([chave]), {'chave': chave, 'valor': r['valor']}, r['linha'] as int));
  }
  s.por('config', conf);
  return s;
}

Future<Horas> _horas(DatabaseExecutor db, _Local s) async {
  final h = {for (final r in await db.query('alteracoes')) '${r['tabela']}|${r['linha']}': r['quando'] as String};
  return {
    for (final t in _ordem)
      t: {
        for (final e in s.linhas[t]!.entries)
          if (h['${t == 'itens' ? 'fatura_itens' : t}|${e.value}'] case final String q) e.key: q
      }
  };
}

const _semCategoria = {'Outras despesas', 'Outras receitas', 'PIX'};

/// A mesma compra importada nos dois aparelhos com o nome escrito diferente viraria duas: a do arquivo passa
/// a ter a chave da daqui (igual ao mesmas_compras do sincronia.py).
(Doc, Doc, Horas) mesmasCompras(Doc base, Doc local, Doc remoto, Horas qRemoto) {
  final b = {...?base['lancamentos']}, l = local['lancamentos'] ?? {};
  final r = {...?remoto['lancamentos']}, q = {...?qRemoto['lancamentos']};
  String onde(dynamic v) => '${v['data']}|${v['valor']}|${v['tipo']}|${v['conta']}';
  bool importado(dynamic v) => v['importado'] == 1 || v['importado'] == true;
  final livres = <String, List<String>>{};
  for (final c in l.keys.where((c) => !r.containsKey(c) && !b.containsKey(c)).toList()..sort()) {
    if (importado(l[c])) livres.putIfAbsent(onde(l[c]), () => []).add(c);
  }
  final novoNome = <String, String>{};
  for (final c in r.keys.where((c) => !l.containsKey(c) && !b.containsKey(c)).toList()..sort()) {
    final iguais = livres[onde(r[c])];
    final i = iguais?.indexWhere((x) => mesmoNome(l[x]!['descricao'] as String, r[c]!['descricao'] as String)) ?? -1;
    if (!importado(r[c]) || i < 0) continue;
    final par = iguais!.removeAt(i);
    novoNome[c] = par;
    final v = r.remove(c)!;
    q.remove(c);
    final daqui = l[par]!;
    if (_semCategoria.contains((daqui['categoria'] as List)[1]) &&
        !_semCategoria.contains((v['categoria'] as List)[1])) {
      b[par] = daqui; // só a categoria de lá mudou: ela vale
      r[par] = {...daqui, 'categoria': v['categoria']};
    } else {
      r[par] = daqui;
    }
  }
  for (final c in r.keys.toList()) {
    if (novoNome[r[c]!['par']] case final String par) r[c] = {...r[c]!, 'par': par};
  }
  return ({...base, 'lancamentos': b}, {...remoto, 'lancamentos': r}, {...qRemoto, 'lancamentos': q});
}

/// Junta as duas versões em relação à base. Devolve (documento, quando).
(Doc, Horas) juntar(Doc base, Doc local, Doc remoto, Horas qLocal, Horas qRemoto) {
  final Doc doc = {};
  final Horas quando = {};
  for (final t in _ordem) {
    final b = base[t] ?? {}, l = local[t] ?? {}, r = remoto[t] ?? {};
    final ql = qLocal[t] ?? {}, qr = qRemoto[t] ?? {};
    doc[t] = {};
    quando[t] = {};
    for (final c in {...l.keys, ...r.keys}) {
      final vl = l[c], vr = r[c];
      final sb = _c(b[c]), sl = _c(vl), sr = _c(vr);
      final a = ql[c] ?? '', z = qr[c] ?? '';
      final (v, q) = sl == sr
          ? (vl, a.compareTo(z) >= 0 ? a : z)
          : sl == sb
              ? (vr, z)
              : sr == sb
                  ? (vl, a)
                  : vl == null
                      ? (vr, z)
                      : vr == null || a.compareTo(z) >= 0
                          ? (vl, a)
                          : (vr, z);
      if (v != null) {
        // veio do extrato em um dos aparelhos: continua sendo do extrato (senão fica indo e voltando)
        final doExtrato = t == 'lancamentos' &&
            [vl, vr].any((x) => x != null && (x['importado'] == 1 || x['importado'] == true));
        doc[t]![c] = doExtrato ? {...v, 'importado': 1} : v;
        if (q.isNotEmpty) quando[t]![c] = q;
      }
    }
  }
  return (doc, quando);
}

/// A mesma conta com nomes diferentes em cada aparelho ("Itaú" e "Itau 1234") duplicaria os lançamentos: a
/// daqui passa a ter o nome que está no arquivo (= unir_contas do PC).
Future<void> _unirContas(DatabaseExecutor db, Doc base, Doc remoto) async {
  String nomeDe(String chave) => (jsonDecode(chave) as List).first as String;
  final daqui = {for (final c in await db.query('contas')) c['nome'] as String: c};
  final la = {for (final e in (remoto['contas'] ?? {}).entries) nomeDe(e.key): e.value};
  final ja = {for (final c in (base['contas'] ?? {}).keys) nomeDe(c)};
  final minhas = [for (final n in daqui.keys) if (!ja.contains(n) && !la.containsKey(n)) n];
  final deles = [for (final n in la.keys) if (!ja.contains(n) && !daqui.containsKey(n)) n];
  if (minhas.isEmpty || deles.isEmpty) return;
  String marca(Object? data, Object? descricao, Object? valor, Object? tipo) =>
      '$data|${_norm(descricao as String)}|${(valor as num).toDouble().toStringAsFixed(2)}|$tipo';

  Future<bool> mesma(String a, String b) async {
    if (_norm(a) == _norm(b)) return true;
    final x = daqui[a]!, y = la[b]!;
    final bancoX = _norm(x['banco'] as String? ?? ''), bancoY = _norm(y['banco'] as String? ?? '');
    final numX = x['numero'] as String? ?? '', numY = y['numero'] as String? ?? '';
    if (bancoX.isEmpty || bancoX != bancoY || (numX.isNotEmpty && numY.isNotEmpty && numX != numY)) return false;
    if (numX.isNotEmpty && numY.isNotEmpty) return true;
    final meus = {
      for (final l in await db.query('lancamentos', where: 'conta_id = ?', whereArgs: [x['id']]))
        marca(l['data'], l['descricao'], l['valor'], l['tipo'])
    };
    final seus = {
      for (final l in (remoto['lancamentos'] ?? {}).values)
        if (l['conta'] == b) marca(l['data'], l['descricao'], l['valor'], l['tipo'])
    };
    final iguais = meus.intersection(seus).length;
    return iguais > 0 && iguais * 2 >= (meus.length < seus.length ? meus.length : seus.length);
  }

  final pares = <(String, String)>[
    for (final a in minhas)
      for (final b in deles)
        if (await mesma(a, b)) (a, b)
  ];
  for (final (a, b) in pares) {
    if (pares.where((p) => p.$1 == a).length == 1 && pares.where((p) => p.$2 == b).length == 1) {
      await db.update('contas', {'nome': b}, where: 'id = ?', whereArgs: [daqui[a]!['id']]);
    }
  }
}

/// Leva o banco de `antes` para `depois`, mexendo só no que mudou.
Future<void> _aplicar(DatabaseExecutor db, _Local antes, Doc depois) async {
  final linhas = antes.linhas;

  Future<int> cat(Object? par) async {
    final [tipo, nome] = par as List;
    final r = await db.query('categorias', where: 'nome = ? AND tipo = ?', whereArgs: [nome, tipo]);
    if (r.isNotEmpty) return r.first['id'] as int;
    return db.insert('categorias', {'nome': nome, 'tipo': tipo});
  }

  Future<int?> conta(Object? nome) async {
    if (nome == null || nome == '') return null;
    final r = await db.query('contas', where: 'nome = ?', whereArgs: [nome]);
    if (r.isNotEmpty) return r.first['id'] as int;
    return db.insert('contas', {'nome': nome});
  }

  Future<void> gravar(String t, String sql, String c, Map<String, Object?> colunas) async {
    colunas = emCentavos(sql, colunas);
    final linha = linhas[t]![c];
    if (linha == null) {
      linhas[t]![c] = await db.insert(sql, colunas);
    } else {
      await db.update(sql, colunas, where: 'rowid = ?', whereArgs: [linha]);
    }
  }

  List<(String, Map<String, Object?>)> mudados(String t) => [
        for (final c in depois[t]!.keys.toList()..sort())
          if (_c(antes.doc[t]![c]) != _c(depois[t]![c])) (c, depois[t]![c]!)
      ];
  List<int> apagados(String t) => [
        for (final c in antes.doc[t]!.keys)
          if (!depois[t]!.containsKey(c)) linhas[t]![c]!
      ];
  List<Object?> chave(String c) => jsonDecode(c) as List;

  for (final (c, v) in mudados('categorias')) {
    final id = await cat(chave(c));
    await db.update('categorias', {'interna': v['interna'], 'icone': v['icone'] == '' ? null : v['icone']},
        where: 'id = ?', whereArgs: [id]);
  }
  for (final (c, v) in mudados('contas')) {
    final id = await conta(chave(c)[0]);
    await db.update('contas',
        {'banco': v['banco'], 'numero': v['numero'], 'saldo_centavos': centavos(v['saldo']), 'saldo_data': v['saldo_data']},
        where: 'id = ?', whereArgs: [id]);
  }
  for (final (c, v) in mudados('regras')) {
    await gravar('regras', 'regras', c,
        {'padrao': chave(c)[0], 'categoria_id': await cat(v['categoria']), 'automatica': v['automatica']});
  }

  for (final l in apagados('lancamentos')) {
    await db.update('lancamentos', {'par_id': null}, where: 'par_id = ?', whereArgs: [l]);
    await db.delete('lancamentos', where: 'id = ?', whereArgs: [l]);
  }
  for (final l in apagados('itens')) {
    await db.delete('fatura_itens', where: 'id = ?', whereArgs: [l]);
  }

  for (final (c, v) in mudados('faturas')) {
    await gravar('faturas', 'faturas', c, {
      'banco': v['banco'],
      'cartao': v['cartao'],
      'vencimento': v['vencimento'],
      'emissao': v['emissao'],
      'total': v['total']
    });
  }
  for (final (c, v) in mudados('itens')) {
    final fatura = linhas['faturas']![v['fatura']];
    if (fatura == null) continue;
    await gravar('itens', 'fatura_itens', c, {
      'fatura_id': fatura,
      'data': v['data'],
      'descricao': v['descricao'],
      'valor': v['valor'],
      'parcela': v['parcela'],
      'internacional': v['internacional'],
      'categoria_id': await cat(v['categoria']),
    });
  }

  final novos = mudados('lancamentos');
  for (final (c, v) in novos) {
    final contaId = await conta(v['conta']);
    final colunas = <String, Object?>{
      'data': v['data'],
      'descricao': v['descricao'],
      'valor': v['valor'],
      'tipo': v['tipo'],
      'categoria_id': await cat(v['categoria']),
      'conta_id': contaId,
      'forma': v['forma'] == '' ? null : v['forma'],
      'pessoa': v['pessoa'] == '' ? null : v['pessoa'],
      'fixa': v['fixa'],
      'origem': v['origem'],
    };
    final era = antes.doc['lancamentos']![c]?['importado'];
    if (v['importado'] == 1 && (linhas['lancamentos']![c] == null || era != 1)) {
      // a chave de importação usa o número da conta neste aparelho: calcula de novo
      final valor = (v['valor'] as num).toDouble();
      final t = Transacao(
          DateTime.parse(v['data'] as String), v['descricao'] as String, v['tipo'] == 'entrada' ? valor : -valor);
      final n = chave(c).last as int;
      for (final nova in chavesImportacao(List.filled(n + 20, t), contaId).skip(n)) {
        if ((await db.query('lancamentos', where: 'chave = ?', whereArgs: [nova])).isEmpty) {
          colunas['chave'] = nova;
          break;
        }
      }
    }
    await gravar('lancamentos', 'lancamentos', c, colunas);
  }
  for (final (c, v) in novos) {
    await db.update('lancamentos', {'par_id': linhas['lancamentos']![v['par']]},
        where: 'id = ?', whereArgs: [linhas['lancamentos']![c]]);
  }

  for (final l in apagados('faturas')) {
    await db.delete('faturas', where: 'id = ?', whereArgs: [l]);
  }
  for (final (c, v) in mudados('previstos')) {
    await gravar('previstos', 'previstos', c, {
      'data': v['data'],
      'descricao': v['descricao'],
      'valor': v['valor'],
      'tipo': v['tipo'],
      'categoria': v['categoria'],
      'conta_id': await conta(v['conta']),
    });
  }
  for (final (c, v) in mudados('orcamento')) {
    await db.insert('orcamento', {'categoria_id': await cat(chave(c)), 'valor_centavos': centavos(v['valor'])},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
  for (final (c, v) in mudados('metas')) {
    await gravar('metas', 'metas', c, {
      'nome': v['nome'],
      'alvo': v['alvo'],
      'prazo': v['prazo'],
      'guardado': v['inicial'],
      'usar_poupanca': v['usar_poupanca'],
      'criada': v['criada'],
      'parte': v['parte'],
    });
  }
  for (final (c, v) in mudados('calculadora')) {
    await gravar('calculadora', 'calculadora', c, {'tipo': v['tipo'], 'nome': v['nome'], 'valor': v['valor'], 'dia': v['dia'], 'grupo': v['grupo']});
  }
  for (final (_, v) in mudados('config')) {
    var nome = v['chave'] as String;
    if (nome.startsWith('ancoras:')) nome = 'ancoras_${await conta(nome.substring(8))}';
    await db.insert('config', {'chave': nome, 'valor': v['valor']}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  for (final (t, sql, col) in [
    ('previstos', 'previstos', 'id'),
    ('regras', 'regras', 'id'),
    ('orcamento', 'orcamento', 'categoria_id'),
    ('metas', 'metas', 'id'),
    ('calculadora', 'calculadora', 'id'),
    ('config', 'config', 'rowid'),
  ]) {
    for (final l in apagados(t)) {
      await db.delete(sql, where: '$col = ?', whereArgs: [l]);
    }
  }
  for (final l in apagados('contas')) {
    if ((await db.query('lancamentos', where: 'conta_id = ?', whereArgs: [l], limit: 1)).isEmpty) {
      await db.delete('contas', where: 'id = ?', whereArgs: [l]);
    }
  }
  for (final l in apagados('categorias')) {
    var usada = false;
    for (final t in ['lancamentos', 'fatura_itens', 'regras', 'orcamento']) {
      usada |= (await db.query(t, where: 'categoria_id = ?', whereArgs: [l], limit: 1)).isNotEmpty;
    }
    if (!usada) await db.delete('categorias', where: 'id = ?', whereArgs: [l]);
  }
}

Contagem _contar(Doc antes, Doc depois) {
  final r = Contagem();
  for (final t in _ordem) {
    final a = antes[t] ?? {}, d = depois[t] ?? {};
    final n = d.keys.where((c) => !a.containsKey(c)).length;
    final m = d.keys.where((c) => a.containsKey(c) && _c(a[c]) != _c(d[c])).length;
    final x = a.keys.where((c) => !d.containsKey(c)).length;
    if (t == 'lancamentos' || t == 'itens') {
      r.novos += n;
      r.mudados += m;
      r.apagados += x;
    } else {
      r.outros += n + m + x;
    }
  }
  return r;
}

Doc _doc(Object? m) => {
      for (final t in ((m ?? {}) as Map).entries)
        t.key as String: {
          for (final e in (t.value as Map).entries) e.key as String: Map<String, Object?>.from(e.value as Map)
        }
    };

Horas _quando(Object? m) =>
    {for (final t in ((m ?? {}) as Map).entries) t.key as String: Map<String, String>.from(t.value as Map)};

/// Junta o banco com o arquivo (null = ainda não existe). Devolve (bytes novos, resumo).
/// Grava no banco; quem chama guarda a cópia de segurança antes.
Future<(Uint8List, Resumo)> sincronizar(Database db, Uint8List? arquivo, String senha) async {
  await preparar(db);
  Map<String, dynamic>? remoto;
  if (arquivo != null && arquivo.isNotEmpty) {
    remoto = await decifrar(arquivo, senha);
    if (remoto['sinc'] != 1) {
      throw const FormatException('Este arquivo não é o de sincronização do Minhas Finanças.');
    }
  }
  String sorteio() => List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  final id = remoto?['id'] as String? ?? sorteio();
  final rev = sorteio();
  var linhagem = <String>[];
  final dadosRemotos = _doc(remoto?['dados']);
  late Doc finais;
  late Horas quando;
  late Resumo resumo;
  await db.transaction((tx) async {
    final salvo = await tx.query('config', where: "chave = 'sinc_base'");
    final guardado =
        salvo.isEmpty ? <String, dynamic>{} : jsonDecode(salvo.first['valor'] as String) as Map<String, dynamic>;
    final bases = <Map>[
      if (guardado['bases'] != null)
        ...(guardado['bases'] as List).cast<Map>()
      else if (guardado['dados'] != null)
        {'rev': null, 'dados': guardado['dados']}
    ];
    // A base só vale se o arquivo descende dela. Se o envio falhou, se o outro aparelho gravou por cima ou
    // se o arquivo sumiu ou é outro, ela é ignorada: aí nada é apagado, só se soma.
    final descende = remoto?['linhagem'] as List?;
    Map base = {};
    if (remoto != null && guardado['id'] == id) {
      base = bases.reversed.where((x) => descende == null || descende.contains(x['rev'])).firstOrNull ?? {};
    }
    final conf = (base['dados'] as Map?)?['config'] as Map?;
    if (remoto != null && remoto['contas_a_pagar'] == null && conf != null) {
      // quem gravou o arquivo não conhece Contas a pagar: faltar lá não quer dizer que foi apagado
      base = {
        ...base,
        'dados': {
          ...base['dados'] as Map,
          'config': {
            for (final e in conf.entries)
              if (!RegExp(r'^(pagar|pago|pagnao)_').hasMatch((e.value as Map)['chave'] as String)) e.key: e.value
          }
        }
      };
    }
    final conf2 = (base['dados'] as Map?)?['config'] as Map?;
    if (remoto != null && remoto['orcamento_mes'] == null && conf2 != null) {
      base = {
        ...base,
        'dados': {
          ...base['dados'] as Map,
          'config': {
            for (final e in conf2.entries)
              if (!((e.value as Map)['chave'] as String).startsWith('orcmes_')) e.key: e.value
          }
        }
      };
    }
    linhagem = [
      ...?descende?.cast<String>(),
      if (descende == null)
        for (final x in bases) ?x['rev'] as String?,
      rev
    ];
    if (linhagem.length > 300) linhagem = linhagem.sublist(linhagem.length - 300);
    if (remoto != null) await _unirContas(tx, _doc(base['dados']), dadosRemotos);
    final local = await _lerLocal(tx);
    final (antes, la, qLa) =
        mesmasCompras(_doc(base['dados']), local.doc, dadosRemotos, _quando(remoto?['quando']));
    final (doc, q) = juntar(antes, local.doc, la, await _horas(tx, local), qLa);
    quando = q;
    final original = {for (final t in local.doc.entries) t.key: {...t.value}};
    await _aplicar(tx, local, doc);
    finais = (await _lerLocal(tx)).doc;
    resumo = Resumo(_contar(original, finais), _contar(dadosRemotos, finais));
    final novas = [
      if (base.isNotEmpty) base else if (bases.isNotEmpty) bases.last,
      {'rev': rev, 'dados': finais}
    ];
    await tx.insert('config', {'chave': 'sinc_base', 'valor': jsonEncode({'id': id, 'bases': novas})},
        conflictAlgorithm: ConflictAlgorithm.replace);
    await tx.delete('alteracoes');
  });
  final novo = await cifrar({
    'sinc': 1,
    'versao': versaoArquivo,
    'id': id,
    'linhagem': linhagem,
    'contas_a_pagar': 1,
    'orcamento_mes': 1,
    'criada': DateTime.now().toIso8601String(),
    'dados': finais,
    'quando': quando,
  }, senha);
  return (novo, resumo);
}
