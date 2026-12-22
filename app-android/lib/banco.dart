// Banco de dados do app, criptografado (SQLCipher). A chave é aleatória e fica guardada no
// cofre do Android (Keystore), então o arquivo do banco não abre fora deste app.
import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';

import 'formato.dart';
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

class ResumoMes {
  final double entradas;
  final double saidas;
  final Map<String, double> saidasPorCategoria; // da maior para a menor
  final int quantidade;
  const ResumoMes(this.entradas, this.saidas, this.saidasPorCategoria, this.quantidade);
  double get saldo => entradas - saidas;
}

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class Banco {
  Banco._(this.db);

  /// Só para os testes: usa um banco já aberto (sem criptografia).
  static Future<Banco> paraTeste(Database db) async {
    await _criar(db, 1);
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
    final db = await openDatabase(caminho, password: chave, version: 1, onCreate: _criar);
    return _instancia = Banco._(db);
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
    final n = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM lancamentos WHERE categoria_id = ?', [id])) ?? 0;
    if (n > 0) {
      throw ArgumentError('Esta categoria tem $n lançamento(s). Mude a categoria deles antes de excluir.');
    }
    await db.delete('regras', where: 'categoria_id = ?', whereArgs: [id]);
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

  Future<ResumoMes> resumo(int ano, int mes) async {
    final lancs = await lancamentos(ano, mes);
    var ent = 0.0, sai = 0.0;
    final porCat = <String, double>{};
    for (final l in lancs) {
      if (l.tipo == 'entrada') {
        ent += l.valor;
      } else {
        sai += l.valor;
        porCat[l.categoria] = (porCat[l.categoria] ?? 0) + l.valor;
      }
    }
    final ordenado = Map.fromEntries(porCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
    return ResumoMes(ent, sai, ordenado, lancs.length);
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

  // ---------------------------------------------------------------- config
  Future<String?> config(String chave) async {
    final l = await db.query('config', where: 'chave = ?', whereArgs: [chave]);
    return l.isEmpty ? null : l.first['valor'] as String;
  }

  Future<void> definirConfig(String chave, String valor) => db.insert('config', {'chave': chave, 'valor': valor},
      conflictAlgorithm: ConflictAlgorithm.replace);
}
