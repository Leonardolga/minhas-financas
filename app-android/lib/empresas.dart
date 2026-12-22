// Base de empresas: do nome (ou CNPJ) no extrato para a categoria do gasto. Mesmas contas de empresas.py, com o
// mesmo arquivo (empresas.bin, na raiz do repositório; copiado para assets/ antes de compilar). Tudo no aparelho.
import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import 'formato.dart';

const _letras = 20;
const _bastante = 5; // empresas com o mesmo nome e setor para confiar sem perguntar
const _nomeLongo = 15; // nome inteiro com tantas letras dificilmente é de outra empresa

final _formas = RegExp(
    r'^(COMPRA (NO |COM |CARTAO )?(DE )?DEBITO|COMPRA NO DEBITO|PAGAMENTO DE BOLETO( PAG BOLETO)?|PAGAMENTO DE PIX QR( CODE)?|'
    r'PAGAMENTO DE BOLETO EFETUADO|PIX ENVIADO|TRANSFERENCIA ENVIADA( PELO PIX)?|DEBITO AUTOMATICO( DA)?|'
    r'COMPRA CARTAO|SAIDA PAGAMENTOCONTA)\b[ :-]*');
final _intermediario = RegExp(r'^(ELCSS[ -]+|MP +(?=\w{3})|[A-Z0-9.]{2,10} ?\* ?)');
final _sufixo = RegExp(r'( (LTDA|ME|EPP|EIRELI|S A|SA|MEI|CIA|LIMITADA|UNIPESSOAL))+$');
final _cnpj = RegExp(r'(?<!\d)(\d{2}\.?\d{3}\.?\d{3})/?\d{4}-?\d{2}(?!\d)');
final _mei = RegExp(r'^(\d{2}\.?\d{3}\.?\d{3}) ?[A-Z]{3}');

class Empresa {
  final String categoria;
  final bool claro; // false: só palpite
  const Empresa(this.categoria, this.claro);
}

/// Só letras e números, sem acento e sem LTDA/ME/S.A. no final.
String nucleoEmpresa(String nome) =>
    normalizar(nome).replaceAll(RegExp(r'[^A-Z0-9]+'), ' ').trim().replaceFirst(_sufixo, '');

/// O nome da empresa dentro da descrição do extrato.
String lojaDaDescricao(String descricao) {
  var d = normalizar(descricao).replaceFirst(_formas, '');
  if (d.contains(' - ')) d = d.split(' - ').first; // Nubank: "NOME - CNPJ - BANCO"
  d = d.replaceAll(RegExp(r'\bCODE\b'), ' ').trim().replaceFirst(_intermediario, '');
  d = d.replaceFirst(RegExp(r'\s*-\s?CT?\b.*$'), ''); // faturas do Itaú: "LOJA -CT CIDADE"
  d = d.replaceFirst(RegExp(r'[ -]*(0[1-9]|[12]\d|3[01])/?(0[1-9]|1[0-2])$'), ''); // data colada no fim
  return nucleoEmpresa(d);
}

class _BlocoNomes {
  final List<String> chaves;
  final Uint8List categoriaQuantas, minimo;
  const _BlocoNomes(this.chaves, this.categoriaQuantas, this.minimo);
}

typedef _Item = (String nome, int categoria, int quantas, int minimo);

class BaseEmpresas {
  final Uint8List _dados;
  late final int _corpo;
  late final String mes;
  late final List<String> _categorias;
  late final List<List<dynamic>> _nomes, _raizes; // [primeira chave, itens, início, tamanho]
  late final Set<String> _primeiros, _gente;
  final _cacheNomes = <int, _BlocoNomes>{};
  final _cache = <String, Empresa?>{};

  BaseEmpresas(this._dados) {
    if (latin1.decode(_dados.sublist(0, 6)) != 'MFEMP1') throw const FormatException('arquivo de empresas inválido');
    final n = ByteData.sublistView(_dados, 8, 12).getUint32(0, Endian.little);
    final c = jsonDecode(utf8.decode(zlib.decode(Uint8List.sublistView(_dados, 12, 12 + n)))) as Map<String, dynamic>;
    _corpo = 12 + n;
    mes = c['mes'] as String;
    _categorias = List<String>.from(c['categorias'] as List);
    _nomes = List<List<dynamic>>.from(c['nomes'] as List);
    _raizes = List<List<dynamic>>.from(c['raizes'] as List);
    final p = c['pessoas'] as Map<String, dynamic>;
    _primeiros = Set<String>.from(p['primeiros'] as List);
    _gente = {..._primeiros, ...List<String>.from(p['sobrenomes'] as List)};
  }

  /// A base do app; null se o arquivo não veio (o app segue só com as regras).
  static Future<BaseEmpresas?>? _doApp;
  static Future<BaseEmpresas?> doApp() => _doApp ??= () async {
        try {
          final d = await rootBundle.load('assets/empresas.bin');
          return BaseEmpresas(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
        } catch (_) {
          return null;
        }
      }();

  Uint8List _bloco(List<dynamic> b) {
    final ini = _corpo + (b[2] as int);
    return Uint8List.fromList(zlib.decode(Uint8List.sublistView(_dados, ini, ini + (b[3] as int))));
  }

  _BlocoNomes _blocoNomes(int i) {
    final pronto = _cacheNomes[i];
    if (pronto != null) return pronto;
    if (_cacheNomes.length >= 32) _cacheNomes.remove(_cacheNomes.keys.first);
    final n = _nomes[i][1] as int, d = _bloco(_nomes[i]);
    final restos = latin1.decode(Uint8List.sublistView(d, 3 * n)).split('\n');
    final chaves = <String>[];
    var ant = '';
    for (var j = 0; j < n; j++) {
      ant = ant.substring(0, d[j]) + restos[j];
      chaves.add(ant);
    }
    return _cacheNomes[i] = _BlocoNomes(chaves, Uint8List.sublistView(d, n, 2 * n), Uint8List.sublistView(d, 2 * n, 3 * n));
  }

  /// Quantos itens vêm antes de [alvo] (lista em ordem).
  static int _antes(int tamanho, int Function(int) comparar) {
    var a = 0, b = tamanho;
    while (a < b) {
      final m = (a + b) >> 1;
      comparar(m) < 0 ? a = m + 1 : b = m;
    }
    return a;
  }

  /// Itens em ordem, começando no primeiro que é igual ou vem depois de [chave].
  Iterable<_Item> _aPartir(String chave) sync* {
    var i = _antes(_nomes.length, (m) => (_nomes[m][0] as String).compareTo(chave) <= 0 ? -1 : 1) - 1;
    if (i < 0) i = 0;
    for (; i < _nomes.length; i++) {
      final b = _blocoNomes(i);
      for (var j = _antes(b.chaves.length, (m) => b.chaves[m].compareTo(chave)); j < b.chaves.length; j++) {
        yield (b.chaves[j], b.categoriaQuantas[j] & 15, b.categoriaQuantas[j] >> 4, b.minimo[j]);
      }
    }
  }

  _Item? _exato(String chave) {
    for (final x in _aPartir(chave)) {
      return x.$1 == chave ? x : null;
    }
    return null;
  }

  /// Categoria pela raiz (8 números) do CNPJ, só de empresários individuais/MEI.
  String? porCnpj(int raiz) {
    final i = _antes(_raizes.length, (m) => (_raizes[m][0] as int) <= raiz ? -1 : 1) - 1;
    if (i < 0) return null;
    final n = _raizes[i][1] as int, d = _bloco(_raizes[i]);
    var valor = _raizes[i][0] as int, soma = 0, desloca = 0, item = 0;
    for (var p = n; p < d.length; p++) {
      soma |= (d[p] & 127) << desloca;
      desloca += 7;
      if (d[p] < 128) {
        valor += soma;
        if (valor == raiz) return _categorias[d[item]];
        if (valor > raiz) return null;
        item++;
        soma = desloca = 0;
      }
    }
    return null;
  }

  /// 'JOANA DA SILVA' sim, 'JOANA MODAS' não. A última palavra pode estar cortada.
  bool pareceuPessoa(String nome) {
    final p = nome.split(' ');
    if (p.length < 2 || !_primeiros.contains(p.first)) return false;
    if (!p.sublist(1, p.length - 1).every((x) => x.length <= 2 || _gente.contains(x))) return false;
    return p.last.length <= 2 || _gente.contains(p.last) || _gente.any((g) => g.startsWith(p.last));
  }

  Empresa? consultar(String descricao) {
    if (_cache.length > 4000) _cache.clear();
    return _cache.putIfAbsent(descricao, () => _consultar(descricao));
  }

  Empresa? _consultar(String descricao) {
    final texto = normalizar(descricao);
    final m = _cnpj.firstMatch(texto) ??
        _mei.firstMatch(texto.replaceFirst(_formas, '').replaceFirst(_intermediario, ''));
    if (m != null) {
      final cat = porCnpj(int.parse(m[1]!.replaceAll('.', '')));
      if (cat != null) return Empresa(cat, true);
    }
    final nome = lojaDaDescricao(descricao);
    final inteiro = nome.replaceAll(' ', '');
    if (inteiro.length < 5 || RegExp(r'^\d+$').hasMatch(inteiro) || pareceuPessoa(nome)) return null;
    final chave = inteiro.length > _letras ? inteiro.substring(0, _letras) : inteiro;
    var quantas = 0, cat = 0;
    for (final (k, c, q, minimo) in _aPartir(chave)) {
      if (k == chave) return Empresa(_categorias[c], minimo == 0 || q >= _bastante || inteiro.length >= _nomeLongo);
      // nome cortado no extrato: serve se, com estas letras, todas as empresas já são do mesmo setor
      if (!k.startsWith(chave) || minimo == 0 || minimo > chave.length) break;
      cat = c;
      quantas += q;
      if (quantas >= _bastante) break;
    }
    if (quantas > 0) return Empresa(_categorias[cat], quantas >= _bastante);
    for (var n = chave.length - 1; n > 5; n--) {
      // começo de nome que diz o setor ("DROGARIA...")
      final x = _exato(chave.substring(0, n));
      if (x != null && x.$4 == 0) return Empresa(_categorias[x.$2], true);
    }
    final palavras = nome.split(' ');
    for (var n = palavras.length - 1; n > 0; n--) {
      // "COBASI CAMPINAS": tira a cidade/filial do fim
      final curto = palavras.take(n).join();
      if (curto.length < 6 || curto.length > _letras) continue;
      final x = _exato(curto);
      if (x != null && x.$3 >= _bastante) return Empresa(_categorias[x.$2], false);
    }
    return null;
  }
}
