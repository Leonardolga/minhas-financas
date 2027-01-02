// Cópia de segurança criptografada. O arquivo é cifrado com uma senha da pessoa (PBKDF2 + AES-256-GCM)
// antes de sair do app; a pessoa escolhe onde guardar (Google Drive, pasta do celular, etc.).
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:sqflite_common/sqlite_api.dart';

import 'banco.dart' show emCentavos;
import 'formas.dart';

const _magico = 'MFBK1';
const iteracoes = 150000;
const tabelasCopia = [
  'categorias', 'regras', 'lancamentos', 'config', 'faturas', 'fatura_itens', 'orcamento', 'orcamento_historico',
  'metas', 'calculadora', 'contas', 'previstos',
];

class SenhaErrada implements Exception {
  @override
  String toString() => 'Senha errada (ou o arquivo não é uma cópia do Minhas Finanças).';
}

Future<SecretKey> _chave(String senha, List<int> sal) => Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iteracoes,
      bits: 256,
    ).deriveKeyFromPassword(password: senha, nonce: sal);

/// Todas as tabelas do banco em JSON (para a cópia).
Future<Map<String, dynamic>> exportar(Database db, {int versao = 3}) async {
  final dados = <String, dynamic>{'versao': versao, 'criada': DateTime.now().toIso8601String()};
  for (final t in tabelasCopia) {
    // a cópia continua em reais, como sempre foi: os centavos são só o jeito de guardar no aparelho
    dados[t] = [
      for (final l in await db.query(t))
        {for (final e in l.entries) if (!e.key.endsWith('_centavos')) e.key: e.value}
    ];
  }
  return dados;
}

/// Troca tudo do banco pelo conteúdo da cópia.
/// Também serve para o arquivo "Levar para o celular" do computador e para cópias de versões
/// antigas: colunas que o banco não tem são ignoradas.
Future<void> restaurar(Database db, Map<String, dynamic> dados) async {
  await db.transaction((tx) async {
    for (final t in tabelasCopia.reversed) {
      await tx.delete(t);
    }
    for (final t in tabelasCopia) {
      final colunas = {for (final c in await tx.rawQuery('PRAGMA table_info($t)')) c['name'] as String};
      for (final linha in (dados[t] as List? ?? [])) {
        final m = emCentavos(t, Map<String, Object?>.from(linha as Map))..removeWhere((k, _) => !colunas.contains(k));
        await tx.insert(t, m, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    // cópias antigas não têm as categorias de transferência entre contas
    for (final tipo in ['entrada', 'saida']) {
      await tx.insert('categorias', {'nome': categoriaInterna, 'tipo': tipo, 'interna': 1},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await tx.update('categorias', {'interna': 1}, where: 'nome = ?', whereArgs: [categoriaInterna]);
      // cópia antiga, sem as categorias de investimento
      for (final (nome, tipo, fora) in [
        (aplicacao, 'saida', 1),
        (resgate, 'entrada', 1),
        (deposito, 'entrada', 0),
        (deposito, 'saida', 0),
      ]) {
        await tx.insert('categorias', {'nome': nome, 'tipo': tipo, 'interna': fora},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    for (final nome in [poupanca, provavelPoupanca]) {
      await tx.insert('categorias', {'nome': nome, 'tipo': 'saida'}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    // a sincronização não pode apagar de novo o que voltou: sem base nada é apagado, só se soma
    await tx.delete('config', where: "chave = 'sinc_base'");
  });
}

Future<Uint8List> cifrar(Map<String, dynamic> dados, String senha) async {
  final sal = SecretKeyData.random(length: 16).bytes;
  final aes = AesGcm.with256bits();
  final caixa = await aes.encrypt(gzip.encode(utf8.encode(jsonEncode(dados))),
      secretKey: await _chave(senha, sal));
  return Uint8List.fromList([...ascii.encode(_magico), ...sal, ...caixa.concatenation()]);
}

Future<Map<String, dynamic>> decifrar(Uint8List arquivo, String senha) async {
  if (arquivo.length < 50 || ascii.decode(arquivo.sublist(0, 5), allowInvalid: true) != _magico) {
    throw const FormatException('Este arquivo não é uma cópia do Minhas Finanças.');
  }
  final sal = arquivo.sublist(5, 21);
  final caixa = SecretBox.fromConcatenation(arquivo.sublist(21), nonceLength: 12, macLength: 16);
  try {
    final claro = await AesGcm.with256bits().decrypt(caixa, secretKey: await _chave(senha, sal));
    return jsonDecode(utf8.decode(gzip.decode(claro))) as Map<String, dynamic>;
  } on SecretBoxAuthenticationError {
    throw SenhaErrada();
  }
}
