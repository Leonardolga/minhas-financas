// Banco de dados do app, criptografado (SQLCipher). A chave é aleatória e fica guardada no
// cofre do Android (Keystore), então o arquivo do banco não abre fora deste app.
import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';

import 'faturas.dart';
import 'formato.dart';
import 'importador.dart';
import 'regras.dart';

class Categoria {
  final int id;
  final String nome;
  final String tipo;
  const Categoria(this.id, this.nome, this.tipo);
  String get icone => iconeCategoria(nome);
}

class Lancamento {
  final int? id;
  final DateTime data;
  final String descricao;
  final double valor; // sempre positivo; o tipo diz se entrou ou saiu
  final String tipo;
  final int categoriaId;
  final String categoria;
  const Lancamento({this.id, required this.data, required this.descricao, required this.valor,
      required this.tipo, required this.categoriaId, this.categoria = ''});
  double get comSinal => tipo == 'entrada' ? valor : -valor;
}

class Regra {
  final int id;
  final String padrao;
  final int categoriaId;
  final String categoria;
  const Regra(this.id, this.padrao, this.categoriaId, this.categoria);
}

class FaturaSalva {
  final int id;
  final String banco, cartao;
  final DateTime vencimento;
  final double total;
  const FaturaSalva(this.id, this.banco, this.cartao, this.vencimento, this.total);
  String get nome => cartao.isEmpty ? banco : '$banco final $cartao';
}

class ItemSalvo {
  final int id;
  final DateTime data;
  final String descricao, parcela, categoria;
  final double valor;
  final int categoriaId;
  const ItemSalvo(this.id, this.data, this.descricao, this.parcela, this.valor, this.categoriaId, this.categoria);
}

class Meta {
  final int? id;
  final String nome;
  final double alvo, guardado;
  final DateTime? prazo;
  const Meta({this.id, required this.nome, required this.alvo, this.guardado = 0, this.prazo});
  double get falta => (alvo - guardado).clamp(0, double.infinity).toDouble();
  double get progresso => alvo <= 0 ? 0 : (guardado / alvo).clamp(0, 1).toDouble();
}

class ItemCalculadora {
  final int? id;
  final String tipo, nome;
  final double valor;
  const ItemCalculadora({this.id, required this.tipo, required this.nome, required this.valor});
}

class LinhaOrcamento {
  final Categoria categoria;
  final double? orcado;
  final double gasto;
  const LinhaOrcamento(this.categoria, this.orcado, this.gasto);
}

class ResumoMes {
  final double entradas;
  final double saidas;
  final Map<String, double> saidasPorCategoria; // da maior para a menor
  final int quantidade;
  final double cartao; // soma das faturas que vencem no mês (0 se nenhuma)
  const ResumoMes(this.entradas, this.saidas, this.saidasPorCategoria, this.quantidade, [this.cartao = 0]);
  double get saldo => entradas - saidas;
}

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class Banco {
  Banco._(this.db);

  /// Só para os testes: usa um banco já aberto (sem criptografia).
  static Future<Banco> paraTeste(Database db) async {
    await _criar(db, versaoBanco);
    return Banco._(db);
  }
  final Database db;
  static Banco? _instancia;
  static const _cofre = FlutterSecureStorage();

  static Future<Banco> abrir() async {
    if (_instancia != null) return _instancia!;
    var chave = await _cofre.read(key: 'chave_banco');
    if (chave == null) {
      final r = Random.secure();
      chave = base64Url.encode(List<int>.generate(32, (_) => r.nextInt(256)));
      await _cofre.write(key: 'chave_banco', value: chave);
    }
    final caminho = p.join(await getDatabasesPath(), 'financas.db');
    final db = await openDatabase(caminho, password: chave, version: versaoBanco, onCreate: _criar,
        onUpgrade: (db, de, para) async {
      if (de < 2) await _v2(db);
    });
    return _instancia = Banco._(db);
  }

  static const versaoBanco = 2;

  /// Versão 2: importação (chave para não repetir), faturas do cartão, orçamento, metas e calculadora.
  static Future<void> _v2(Database db) async {
    await db.execute('ALTER TABLE lancamentos ADD COLUMN chave TEXT');
    await db.execute('ALTER TABLE lancamentos ADD COLUMN origem TEXT');
    await db.execute('CREATE UNIQUE INDEX lanc_chave ON lancamentos (chave) WHERE chave IS NOT NULL');
    await db.execute('CREATE TABLE faturas (id INTEGER PRIMARY KEY, banco TEXT NOT NULL, cartao TEXT NOT NULL, '
        'vencimento TEXT NOT NULL, emissao TEXT NOT NULL, total REAL NOT NULL, UNIQUE (banco, cartao, vencimento))');
    await db.execute('CREATE TABLE fatura_itens (id INTEGER PRIMARY KEY, '
        'fatura_id INTEGER NOT NULL REFERENCES faturas(id) ON DELETE CASCADE, data TEXT NOT NULL, '
        'descricao TEXT NOT NULL, valor REAL NOT NULL, parcela TEXT NOT NULL DEFAULT \'\', '
        'internacional INTEGER NOT NULL DEFAULT 0, categoria_id INTEGER NOT NULL REFERENCES categorias(id))');
    await db.execute('CREATE TABLE orcamento (categoria_id INTEGER PRIMARY KEY REFERENCES categorias(id) '
        'ON DELETE CASCADE, valor REAL NOT NULL)');
    await db.execute('CREATE TABLE orcamento_historico (id INTEGER PRIMARY KEY, categoria_id INTEGER NOT NULL, '
        "valor REAL NOT NULL, quando TEXT DEFAULT (datetime('now','localtime')))");
    await db.execute('CREATE TABLE metas (id INTEGER PRIMARY KEY, nome TEXT NOT NULL, alvo REAL NOT NULL, '
        'guardado REAL NOT NULL DEFAULT 0, prazo TEXT)');
    await db.execute("CREATE TABLE calculadora (id INTEGER PRIMARY KEY, tipo TEXT NOT NULL CHECK (tipo IN "
        "('saldo','conta','extra')), nome TEXT NOT NULL, valor REAL NOT NULL)");
    await db.insert('categorias', {'nome': 'Poupança', 'tipo': 'saida'}, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> _criar(Database db, int versao) async {
    await db.execute('CREATE TABLE categorias (id INTEGER PRIMARY KEY, nome TEXT NOT NULL, '
        "tipo TEXT NOT NULL CHECK (tipo IN ('entrada','saida')), UNIQUE (nome, tipo))");
    await db.execute('CREATE TABLE lancamentos (id INTEGER PRIMARY KEY, data TEXT NOT NULL, '
        'descricao TEXT NOT NULL, valor REAL NOT NULL CHECK (valor > 0), tipo TEXT NOT NULL, '
        "categoria_id INTEGER NOT NULL REFERENCES categorias(id), criado TEXT DEFAULT (datetime('now')))");
    await db.execute('CREATE INDEX lanc_data ON lancamentos (data)');
    await db.execute('CREATE TABLE regras (id INTEGER PRIMARY KEY, padrao TEXT NOT NULL, '
        'categoria_id INTEGER NOT NULL REFERENCES categorias(id) ON DELETE CASCADE, UNIQUE (padrao, categoria_id))');
    await db.execute('CREATE TABLE config (chave TEXT PRIMARY KEY, valor TEXT NOT NULL)');
    final ids = <String, int>{};
    for (final c in categoriasIniciais) {
      ids['${c.tipo}:${c.nome}'] = await db.insert('categorias', {'nome': c.nome, 'tipo': c.tipo});
    }
    for (final r in regrasIniciais) {
      final cid = ids['saida:${r[1]}'] ?? ids['entrada:${r[1]}'];
      if (cid != null) await db.insert('regras', {'padrao': r[0], 'categoria_id': cid});
    }
    await _v2(db);
  }

  // ---------------------------------------------------------------- categorias
  Future<List<Categoria>> categorias([String? tipo]) async {
    final linhas = await db.query('categorias',
        where: tipo == null ? null : 'tipo = ?', whereArgs: tipo == null ? null : [tipo], orderBy: 'nome');
    return [for (final l in linhas) Categoria(l['id'] as int, l['nome'] as String, l['tipo'] as String)];
  }

  Future<int> criarCategoria(String nome, String tipo) async {
    nome = maiuscula(nome.trim());
    if (nome.isEmpty) throw ArgumentError('Informe o nome da categoria.');
    try {
      return await db.insert('categorias', {'nome': nome, 'tipo': tipo});
    } on DatabaseException {
      throw ArgumentError('A categoria "$nome" já existe.');
    }
  }

  Future<void> renomearCategoria(int id, String nome) async {
    nome = maiuscula(nome.trim());
    if (nome.isEmpty) throw ArgumentError('Informe o nome da categoria.');
    try {
      await db.update('categorias', {'nome': nome}, where: 'id = ?', whereArgs: [id]);
    } on DatabaseException {
      throw ArgumentError('A categoria "$nome" já existe.');
    }
  }

  Future<void> excluirCategoria(int id) async {
    final n = (Sqflite.firstIntValue(
                await db.rawQuery('SELECT COUNT(*) FROM lancamentos WHERE categoria_id = ?', [id])) ?? 0) +
        (Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM fatura_itens WHERE categoria_id = ?', [id])) ?? 0);
    if (n > 0) {
      throw ArgumentError('Esta categoria tem $n lançamento(s). Mude a categoria deles antes de excluir.');
    }
    await db.delete('regras', where: 'categoria_id = ?', whereArgs: [id]);
    await db.delete('orcamento', where: 'categoria_id = ?', whereArgs: [id]);
    await db.delete('categorias', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------------------------------------------------------- regras
  Future<List<Regra>> regras() async {
    final linhas = await db.rawQuery('SELECT r.id, r.padrao, r.categoria_id, c.nome FROM regras r '
        'JOIN categorias c ON c.id = r.categoria_id ORDER BY r.padrao');
    return [
      for (final l in linhas)
        Regra(l['id'] as int, l['padrao'] as String, l['categoria_id'] as int, l['nome'] as String)
    ];
  }

  Future<void> criarRegra(String padrao, int categoriaId) async {
    final p = normalizar(padrao);
    if (p.replaceAll('*', '').length < 2) throw ArgumentError('Escreva pelo menos 2 letras.');
    await db.insert('regras', {'padrao': p, 'categoria_id': categoriaId},
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> excluirRegra(int id) => db.delete('regras', where: 'id = ?', whereArgs: [id]);

  /// Categoria sugerida pela descrição (null se nenhuma regra casa).
  Future<int?> sugerirCategoria(String descricao, String tipo) async {
    final linhas = await db.rawQuery('SELECT r.padrao, r.categoria_id FROM regras r '
        'JOIN categorias c ON c.id = r.categoria_id WHERE c.tipo = ?', [tipo]);
    final r = melhorRegra(descricao, linhas, (l) => l['padrao'] as String);
    return r == null ? null : r['categoria_id'] as int;
  }

  /// "Lembrar": a descrição vira regra para a categoria (troca a regra antiga do mesmo texto).
  Future<void> aprenderRegra(String descricao, int categoriaId) async {
    final p = normalizar(descricao);
    if (p.length < 2) return;
    final tipo = (await db.query('categorias', where: 'id = ?', whereArgs: [categoriaId])).first['tipo'];
    await db.rawDelete('DELETE FROM regras WHERE padrao = ? AND categoria_id IN '
        '(SELECT id FROM categorias WHERE tipo = ?)', [p, tipo]);
    await db.insert('regras', {'padrao': p, 'categoria_id': categoriaId});
  }

  // ---------------------------------------------------------------- lançamentos
  Future<List<Lancamento>> lancamentos(int ano, int mes, {String busca = ''}) async {
    final ini = DateTime(ano, mes, 1), fim = DateTime(ano, mes + 1, 1);
    final linhas = await db.rawQuery('SELECT l.*, c.nome AS categoria FROM lancamentos l '
        'JOIN categorias c ON c.id = l.categoria_id WHERE l.data >= ? AND l.data < ? '
        'ORDER BY l.data DESC, l.id DESC', [_iso(ini), _iso(fim)]);
    final termo = normalizar(busca);
    return [
      for (final l in linhas)
        if (termo.isEmpty || normalizar('${l['descricao']} ${l['categoria']}').contains(termo))
          Lancamento(
              id: l['id'] as int,
              data: DateTime.parse(l['data'] as String),
              descricao: l['descricao'] as String,
              valor: (l['valor'] as num).toDouble(),
              tipo: l['tipo'] as String,
              categoriaId: l['categoria_id'] as int,
              categoria: l['categoria'] as String)
    ];
  }

  Future<void> salvarLancamento(Lancamento l) async {
    if (l.descricao.trim().isEmpty) throw ArgumentError('Escreva uma descrição.');
    if (l.valor <= 0) throw ArgumentError('O valor precisa ser maior que zero.');
    final dados = {
      'data': _iso(l.data),
      'descricao': l.descricao.trim(),
      'valor': double.parse(l.valor.toStringAsFixed(2)),
      'tipo': l.tipo,
      'categoria_id': l.categoriaId,
    };
    if (l.id == null) {
      await db.insert('lancamentos', dados);
    } else {
      await db.update('lancamentos', dados, where: 'id = ?', whereArgs: [l.id]);
    }
  }

  Future<void> excluirLancamento(int id) => db.delete('lancamentos', where: 'id = ?', whereArgs: [id]);

  /// Resumo do mês. Quando há fatura do cartão vencendo no mês, os itens dela entram no lugar do
  /// pagamento "Cartão de crédito" do extrato (assim o gasto aparece por categoria e não conta duas vezes).
  Future<ResumoMes> resumo(int ano, int mes) async {
    final lancs = await lancamentos(ano, mes);
    final itens = await itensFaturasDoMes(ano, mes);
    var ent = 0.0, sai = 0.0;
    final porCat = <String, double>{};
    void somar(String cat, double v) {
      sai += v;
      porCat[cat] = (porCat[cat] ?? 0) + v;
    }

    for (final l in lancs) {
      if (l.tipo == 'entrada') {
        ent += l.valor;
      } else if (!(itens.isNotEmpty && l.categoria == 'Cartão de crédito')) {
        somar(l.categoria, l.valor);
      }
    }
    var cartao = 0.0;
    for (final i in itens) {
      somar(i.categoria, i.valor);
      cartao += i.valor;
    }
    porCat.removeWhere((k, v) => v.abs() < 0.005);
    final ordenado = Map.fromEntries(porCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
    return ResumoMes(ent, sai, ordenado, lancs.length + itens.length, cartao);
  }

  /// Saídas dos últimos [n] meses até (ano, mes), do mais antigo ao mais novo.
  Future<List<double>> saidasPorMes(int ano, int mes, int n) async {
    final r = <double>[];
    for (var i = n - 1; i >= 0; i--) {
      final d = DateTime(ano, mes - i, 1);
      r.add((await resumo(d.year, d.month)).saidas);
    }
    return r;
  }

  Future<(int, int)?> ultimoMesComDados() async {
    final l = await db.rawQuery('SELECT MAX(data) AS d FROM lancamentos');
    final d = l.first['d'] as String?;
    if (d == null) return null;
    final dt = DateTime.parse(d);
    return (dt.year, dt.month);
  }

  // ---------------------------------------------------------------- importação
  /// Categoria para uma transação importada: regra, senão Poupança (/500), PIX ou Outras.
  Future<int> categoriaPara(String descricao, String tipo) async {
    final r = await sugerirCategoria(descricao, tipo);
    if (r != null) return r;
    String nome = tipo == 'entrada' ? 'Outras receitas' : 'Outras despesas';
    if (tipo == 'saida' && ehPoupanca(descricao)) {
      nome = 'Poupança';
    } else if (ehPix(descricao)) {
      nome = 'PIX';
    }
    final l = await db.query('categorias', where: 'nome = ? AND tipo = ?', whereArgs: [nome, tipo]);
    if (l.isNotEmpty) return l.first['id'] as int;
    return (await db.query('categorias', where: 'tipo = ?', whereArgs: [tipo], limit: 1)).first['id'] as int;
  }

  Future<Set<String>> chavesExistentes(List<String> chaves) async {
    final r = <String>{};
    for (var i = 0; i < chaves.length; i += 500) {
      final parte = chaves.sublist(i, (i + 500).clamp(0, chaves.length));
      final l = await db.rawQuery(
          'SELECT chave FROM lancamentos WHERE chave IN (${List.filled(parte.length, '?').join(',')})', parte);
      r.addAll(l.map((e) => e['chave'] as String));
    }
    return r;
  }

  /// Grava os lançamentos importados (os que já existem são pulados). Devolve quantos entraram.
  Future<int> importar(List<(Transacao, String chave, int categoriaId)> itens, String origem) async {
    var n = 0;
    await db.transaction((tx) async {
      for (final (t, chave, cat) in itens) {
        final id = await tx.insert(
            'lancamentos',
            {
              'data': _iso(t.data),
              'descricao': t.descricao.trim(),
              'valor': double.parse(t.valor.abs().toStringAsFixed(2)),
              'tipo': t.tipo,
              'categoria_id': cat,
              'chave': chave,
              'origem': origem,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore);
        if (id > 0) n++;
      }
    });
    return n;
  }

  Future<Map<String, Map<String, String>>> formatosPlanilha() async {
    final t = await config('formatos_planilha');
    if (t == null) return {};
    final m = jsonDecode(t) as Map<String, dynamic>;
    return m.map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
  }

  Future<void> salvarFormatoPlanilha(String assinatura, Map<String, String> mapa) async {
    final f = await formatosPlanilha();
    f[assinatura] = mapa;
    await definirConfig('formatos_planilha', jsonEncode(f));
  }

  // ---------------------------------------------------------------- faturas
  Future<bool> faturaExiste(Fatura f) async => (await db.query('faturas',
          where: 'banco = ? AND cartao = ? AND vencimento = ?', whereArgs: [f.banco, f.cartao, _iso(f.vencimento)]))
      .isNotEmpty;

  /// Grava a fatura (substitui a mesma fatura importada antes). [categorias] = categoria de cada item.
  Future<void> salvarFatura(Fatura f, List<int> categorias) async {
    await db.transaction((tx) async {
      final onde = 'banco = ? AND cartao = ? AND vencimento = ?';
      final args = [f.banco, f.cartao, _iso(f.vencimento)];
      await tx.rawDelete('DELETE FROM fatura_itens WHERE fatura_id IN (SELECT id FROM faturas WHERE $onde)', args);
      await tx.delete('faturas', where: onde, whereArgs: args);
      final id = await tx.insert('faturas', {
        'banco': f.banco,
        'cartao': f.cartao,
        'vencimento': _iso(f.vencimento),
        'emissao': _iso(f.emissao),
        'total': f.totalFatura,
      });
      for (var i = 0; i < f.itens.length; i++) {
        final it = f.itens[i];
        await tx.insert('fatura_itens', {
          'fatura_id': id,
          'data': _iso(it.data),
          'descricao': it.descricao,
          'valor': it.valor,
          'parcela': it.parcela,
          'internacional': it.internacional ? 1 : 0,
          'categoria_id': categorias[i],
        });
      }
    });
  }

  Future<List<FaturaSalva>> faturas({int? ano, int? mes}) async {
    final where = ano == null ? null : 'vencimento >= ? AND vencimento < ?';
    final args = ano == null ? null : [_iso(DateTime(ano, mes!, 1)), _iso(DateTime(ano, mes + 1, 1))];
    final l = await db.query('faturas', where: where, whereArgs: args, orderBy: 'vencimento DESC, banco, cartao');
    return [
      for (final r in l)
        FaturaSalva(r['id'] as int, r['banco'] as String, r['cartao'] as String,
            DateTime.parse(r['vencimento'] as String), (r['total'] as num).toDouble())
    ];
  }

  Future<List<ItemSalvo>> itensFatura(int faturaId) => _itens('i.fatura_id = ?', [faturaId]);

  Future<List<ItemSalvo>> itensFaturasDoMes(int ano, int mes) => _itens(
      'f.vencimento >= ? AND f.vencimento < ?', [_iso(DateTime(ano, mes, 1)), _iso(DateTime(ano, mes + 1, 1))]);

  Future<List<ItemSalvo>> _itens(String where, List<Object> args) async {
    final l = await db.rawQuery('SELECT i.*, c.nome AS categoria FROM fatura_itens i '
        'JOIN faturas f ON f.id = i.fatura_id JOIN categorias c ON c.id = i.categoria_id WHERE $where '
        'ORDER BY i.data, i.id', args);
    return [
      for (final r in l)
        ItemSalvo(r['id'] as int, DateTime.parse(r['data'] as String), r['descricao'] as String,
            r['parcela'] as String, (r['valor'] as num).toDouble(), r['categoria_id'] as int, r['categoria'] as String)
    ];
  }

  Future<void> mudarCategoriaItem(int itemId, int categoriaId) =>
      db.update('fatura_itens', {'categoria_id': categoriaId}, where: 'id = ?', whereArgs: [itemId]);

  Future<void> excluirFatura(int id) async {
    await db.delete('fatura_itens', where: 'fatura_id = ?', whereArgs: [id]);
    await db.delete('faturas', where: 'id = ?', whereArgs: [id]);
  }

  /// Parcelas que ainda vão cair nas próximas faturas (da última fatura de cada cartão).
  Future<List<(String, String, double, int)>> parcelasFuturas() async {
    final l = await db.rawQuery('SELECT i.descricao, i.parcela, i.valor FROM fatura_itens i JOIN faturas f '
        'ON f.id = i.fatura_id WHERE i.parcela != \'\' AND f.vencimento = (SELECT MAX(vencimento) FROM faturas '
        'f2 WHERE f2.banco = f.banco AND f2.cartao = f.cartao)');
    final r = <(String, String, double, int)>[];
    for (final x in l) {
      final p = (x['parcela'] as String).split('/');
      final faltam = int.parse(p[1]) - int.parse(p[0]);
      if (faltam > 0) r.add((x['descricao'] as String, x['parcela'] as String, (x['valor'] as num).toDouble(), faltam));
    }
    return r;
  }

  // ---------------------------------------------------------------- orçamento
  Future<List<LinhaOrcamento>> orcamento(int ano, int mes) async {
    final cats = await categorias('saida');
    final orc = {
      for (final r in await db.query('orcamento')) r['categoria_id'] as int: (r['valor'] as num).toDouble()
    };
    final gasto = (await resumo(ano, mes)).saidasPorCategoria;
    return [for (final c in cats) LinhaOrcamento(c, orc[c.id], gasto[c.nome] ?? 0)];
  }

  Future<void> definirOrcamento(int categoriaId, double? valor) async {
    if (valor == null || valor <= 0) {
      await db.delete('orcamento', where: 'categoria_id = ?', whereArgs: [categoriaId]);
    } else {
      await db.insert('orcamento', {'categoria_id': categoriaId, 'valor': valor},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await db.insert('orcamento_historico', {'categoria_id': categoriaId, 'valor': valor ?? 0});
  }

  Future<List<(DateTime, double)>> historicoOrcamento(int categoriaId) async {
    final l = await db.query('orcamento_historico',
        where: 'categoria_id = ?', whereArgs: [categoriaId], orderBy: 'id DESC', limit: 20);
    return [for (final r in l) (DateTime.parse(r['quando'] as String), (r['valor'] as num).toDouble())];
  }

  /// Média de gasto por categoria nos 3 meses antes de (ano, mes): sugestão de orçamento.
  Future<Map<String, double>> mediaGastos(int ano, int mes) async {
    final soma = <String, double>{};
    for (var i = 1; i <= 3; i++) {
      final d = DateTime(ano, mes - i, 1);
      (await resumo(d.year, d.month)).saidasPorCategoria.forEach((k, v) => soma[k] = (soma[k] ?? 0) + v);
    }
    return soma.map((k, v) => MapEntry(k, v / 3));
  }

  // ---------------------------------------------------------------- metas
  Future<List<Meta>> metas() async {
    final l = await db.query('metas', orderBy: 'id');
    return [
      for (final r in l)
        Meta(
            id: r['id'] as int,
            nome: r['nome'] as String,
            alvo: (r['alvo'] as num).toDouble(),
            guardado: (r['guardado'] as num).toDouble(),
            prazo: r['prazo'] == null ? null : DateTime.parse(r['prazo'] as String))
    ];
  }

  Future<void> salvarMeta(Meta m) async {
    if (m.nome.trim().isEmpty) throw ArgumentError('Dê um nome para a meta.');
    if (m.alvo <= 0) throw ArgumentError('O valor da meta precisa ser maior que zero.');
    final dados = {
      'nome': m.nome.trim(),
      'alvo': m.alvo,
      'guardado': m.guardado,
      'prazo': m.prazo == null ? null : _iso(m.prazo!),
    };
    if (m.id == null) {
      await db.insert('metas', dados);
    } else {
      await db.update('metas', dados, where: 'id = ?', whereArgs: [m.id]);
    }
  }

  Future<void> excluirMeta(int id) => db.delete('metas', where: 'id = ?', whereArgs: [id]);

  // ---------------------------------------------------------------- calculadora
  Future<List<ItemCalculadora>> calculadora() async {
    final l = await db.query('calculadora', orderBy: 'id');
    return [
      for (final r in l)
        ItemCalculadora(
            id: r['id'] as int, tipo: r['tipo'] as String, nome: r['nome'] as String, valor: (r['valor'] as num).toDouble())
    ];
  }

  Future<void> salvarItemCalculadora(ItemCalculadora i) async {
    if (i.nome.trim().isEmpty) throw ArgumentError('Escreva um nome.');
    if (i.valor <= 0) throw ArgumentError('O valor precisa ser maior que zero.');
    final dados = {'tipo': i.tipo, 'nome': i.nome.trim(), 'valor': i.valor};
    if (i.id == null) {
      await db.insert('calculadora', dados);
    } else {
      await db.update('calculadora', dados, where: 'id = ?', whereArgs: [i.id]);
    }
  }

  Future<void> excluirItemCalculadora(int id) => db.delete('calculadora', where: 'id = ?', whereArgs: [id]);

  /// Saídas que se repetem em pelo menos 2 dos últimos 3 meses (contas fixas), com o valor médio.
  Future<List<(String, double)>> contasQueSeRepetem(int ano, int mes) async {
    final porDesc = <String, List<double>>{};
    final nomes = <String, String>{};
    for (var i = 1; i <= 3; i++) {
      final d = DateTime(ano, mes - i, 1);
      final vistos = <String>{};
      for (final l in await lancamentos(d.year, d.month)) {
        if (l.tipo != 'saida') continue;
        final k = normalizar(l.descricao).replaceAll(RegExp(r'\d+'), '').trim();
        if (k.isEmpty || !vistos.add(k)) continue;
        porDesc.putIfAbsent(k, () => []).add(l.valor);
        nomes[k] = l.descricao;
      }
    }
    final r = [
      for (final e in porDesc.entries)
        if (e.value.length >= 2) (nomes[e.key]!, e.value.reduce((a, b) => a + b) / e.value.length)
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return r;
  }

  // ---------------------------------------------------------------- config
  Future<String?> config(String chave) async {
    final l = await db.query('config', where: 'chave = ?', whereArgs: [chave]);
    return l.isEmpty ? null : l.first['valor'] as String;
  }

  Future<void> definirConfig(String chave, String valor) => db.insert('config', {'chave': chave, 'valor': valor},
      conflictAlgorithm: ConflictAlgorithm.replace);
}
