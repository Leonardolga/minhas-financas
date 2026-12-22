// Perfis: cada pessoa da casa com os próprios dados (um banco criptografado por perfil).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class Perfil {
  final String nome, arquivo;
  const Perfil(this.nome, this.arquivo);
  Map<String, String> toJson() => {'nome': nome, 'arquivo': arquivo};
}

const _cofre = FlutterSecureStorage();

/// Arquivo do banco do perfil aberto agora.
final perfilAtual = ValueNotifier<Perfil>(const Perfil('Eu', 'financas.db'));
List<Perfil> _perfis = [const Perfil('Eu', 'financas.db')];

List<Perfil> get perfis => List.unmodifiable(_perfis);

Future<void> carregarPerfis() async {
  try {
    final t = await _cofre.read(key: 'perfis');
    if (t != null) {
      _perfis = [for (final m in jsonDecode(t) as List) Perfil(m['nome'] as String, m['arquivo'] as String)];
    }
    final atual = await _cofre.read(key: 'perfil_atual');
    perfilAtual.value = _perfis.firstWhere((p) => p.arquivo == atual, orElse: () => _perfis.first);
  } catch (_) {
    // sem cofre (testes): fica o perfil padrão
  }
}

Future<void> _gravar() => _cofre.write(key: 'perfis', value: jsonEncode([for (final p in _perfis) p.toJson()]));

String _normal(String s) => s.trim().toLowerCase();

Future<Perfil> criarPerfil(String nome) async {
  nome = nome.trim();
  if (nome.isEmpty) throw ArgumentError('Escreva o nome do perfil.');
  if (_perfis.any((p) => _normal(p.nome) == _normal(nome))) throw ArgumentError('Já existe o perfil "$nome".');
  var n = 2;
  while (_perfis.any((p) => p.arquivo == 'financas-$n.db')) {
    n++;
  }
  final p = Perfil(nome, 'financas-$n.db');
  _perfis = [..._perfis, p];
  await _gravar();
  return p;
}

Future<void> renomearPerfil(Perfil p, String nome) async {
  nome = nome.trim();
  if (nome.isEmpty) throw ArgumentError('Escreva o nome do perfil.');
  if (_perfis.any((x) => x.arquivo != p.arquivo && _normal(x.nome) == _normal(nome))) {
    throw ArgumentError('Já existe o perfil "$nome".');
  }
  _perfis = [for (final x in _perfis) x.arquivo == p.arquivo ? Perfil(nome, x.arquivo) : x];
  await _gravar();
  if (perfilAtual.value.arquivo == p.arquivo) perfilAtual.value = Perfil(nome, p.arquivo);
}

Future<void> tirarPerfil(Perfil p) async {
  _perfis = _perfis.where((x) => x.arquivo != p.arquivo).toList();
  await _gravar();
}

Future<void> trocarPerfil(Perfil p) async {
  await _cofre.write(key: 'perfil_atual', value: p.arquivo);
  perfilAtual.value = p;
}
