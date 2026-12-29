// Reconhecer a mesma empresa escrita de jeitos diferentes (o banco corta, abrevia ou gruda o nome).
// Porte do nomes.py do computador.
import 'formas.dart';
import 'formato.dart';

/// {chave do nome: chave principal do grupo} do perfil aberto (o Banco preenche).
final apelidosNomes = <String, String>{};

/// Nome "limpo" (igual ao chave_nome do computador): sem o tipo da transação e números, 3 primeiras palavras.
/// Em PIX e transferências vale a pessoa.
String chaveNome(String descricao, [String pessoa = '']) {
  if (pessoa.isNotEmpty) {
    return {desconhecido, poupanca, provavelPoupanca}.contains(pessoa) ? '' : 'PESSOA ${normalizar(pessoa)}';
  }
  var n = normalizar(descricao);
  for (final (prefixo, temPessoa) in prefixosForma) {
    if (n.startsWith(prefixo)) {
      if (temPessoa) return ''; // PIX/transferência sem pessoa identificada
      // "Pagamento de fatura" sem mais nada (Nubank): o nome é esse mesmo, senão a conta some da previsão
      final resto = n.substring(prefixo.length);
      if (prefixo != 'PAGAMENTO DE FATURA' || resto.contains(RegExp('[A-Z]{2}'))) n = resto;
      break;
    }
  }
  return n.replaceAll(RegExp(r'[^A-Z ]'), ' ').split(' ').where((p) => p.length > 1).take(3).join(' ');
}

const _genericos = {
  'SUPERMERCADO', 'SUPERMERCADOS', 'MERCADO', 'MERCADINHO', 'DROGARIA', 'DROGARIAS', 'FARMACIA', 'RESTAURANTE',
  'LANCHONETE', 'PADARIA', 'PANIFICADORA', 'POSTO', 'AUTOPOSTO', 'LOJA', 'LOJAS', 'COMERCIAL', 'COMERCIO', 'CLINICA',
  'INSTITUTO', 'CONSULTORIO', 'ASSOCIACAO', 'SERVICOS', 'CONDOMINIO', 'PAGAMENTO', 'PAGAMENTOS', 'BANCO', 'IGREJA',
  'ESCOLA', 'ACADEMIA', 'FLORICULTURA', 'OTICA', 'LIVRARIA', 'ACOUGUE', 'CANTINA', 'PIZZARIA', 'HAMBURGUERIA',
  'SORVETERIA', 'BARBEARIA', 'OFICINA', 'ESTACIONAMENTO', 'DISTRIBUIDORA', 'COLEGIO', 'HOTEL', 'BAR', 'CASA', 'CENTRO',
};
const _sufixos = {'LTDA', 'SA', 'ME', 'EIRELI', 'EPP', 'MEI', 'CIA', 'COM'};
const _corteMinimo = 9; // letras para aceitar um nome cortado sem perguntar

(bool, List<String>, String) _partes(String chave) {
  final pessoa = chave.startsWith('PESSOA ');
  final palavras = [
    for (final p in (pessoa ? chave.substring(7) : chave).split(' '))
      if (p.isNotEmpty && !_sufixos.contains(p)) p == 'BRASIL' ? 'BR' : p
  ];
  return (pessoa, palavras, palavras.join());
}

/// Quantas letras em comum, em blocos (igual ao SequenceMatcher do Python).
int _emComum(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  var melhor = 0, ia = 0, ib = 0;
  var antes = List<int>.filled(b.length + 1, 0);
  for (var i = 0; i < a.length; i++) {
    final agora = List<int>.filled(b.length + 1, 0);
    for (var j = 0; j < b.length; j++) {
      if (a[i] != b[j]) continue;
      final k = agora[j + 1] = antes[j] + 1;
      if (k > melhor) {
        melhor = k;
        ia = i - k + 1;
        ib = j - k + 1;
      }
    }
    antes = agora;
  }
  if (melhor == 0) return 0;
  return melhor +
      _emComum(a.substring(0, ia), b.substring(0, ib)) +
      _emComum(a.substring(ia + melhor), b.substring(ib + melhor));
}

/// 'certo', 'duvida' ou null.
String? parecidos(String a, String b) {
  final (pa, ta, ca) = _partes(a);
  final (pb, tb, cb) = _partes(b);
  if (pa != pb || ca.length < 4 || cb.length < 4) return null;
  if (ca == cb) return 'certo';
  final aCurto = ca.length <= cb.length;
  final curto = aCurto ? ca : cb, longo = aCurto ? cb : ca;
  final tc = aCurto ? ta : tb, tl = aCurto ? tb : ta;
  final soRamo = tc.every(_genericos.contains);
  if (longo.startsWith(curto)) {
    var fim = 0;
    final fins = {for (final p in tl) fim += p.length};
    if (curto.length >= _corteMinimo && !fins.contains(curto.length) && !soRamo) return 'certo';
    return curto.length >= 7 && !soRamo ? 'duvida' : null;
  }
  if (_genericos.contains(tc.first) || _genericos.contains(tl.first)) return null;
  if (ta.first == tb.first && ta.first.length >= 6 && !pa) return 'duvida';
  if (ca.substring(0, 4) == cb.substring(0, 4) &&
      2 * _emComum(ca, cb) / (ca.length + cb.length) >= (pa ? 0.92 : 0.84)) {
    return 'duvida';
  }
  return null;
}

String _par(String a, String b) => a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';

/// Devolve (mapa {chave: chave principal do grupo}, pares em dúvida).
(Map<String, String>, List<(String, String)>) agrupar(Map<String, int> contagens,
    {List<(String, String)> juntos = const [],
    List<(String, String)> diferentes = const [],
    Set<String> sozinhos = const {}}) {
  final nao = {for (final (a, b) in diferentes) _par(a, b)};
  final pai = {for (final c in contagens.keys) c: c};
  final membros = {for (final c in contagens.keys) c: <String>{c}};
  String raiz(String c) {
    while (pai[c] != c) {
      c = pai[c] = pai[pai[c]!]!;
    }
    return c;
  }

  void unir(String a, String b) {
    final ra = raiz(a), rb = raiz(b);
    if (ra == rb || membros[ra]!.any((x) => membros[rb]!.any((y) => nao.contains(_par(x, y))))) return;
    pai[rb] = ra;
    membros[ra]!.addAll(membros.remove(rb)!);
  }

  for (final (a, b) in juntos) {
    if (pai.containsKey(a) && pai.containsKey(b)) unir(a, b);
  }
  final baldes = <String, List<String>>{}; // só compara nomes que começam igual
  for (final c in contagens.keys.toList()..sort()) {
    final (pessoa, _, junto) = _partes(c);
    baldes.putIfAbsent('$pessoa${junto.length > 4 ? junto.substring(0, 4) : junto}', () => []).add(c);
  }
  final duvidas = <(String, String)>[];
  for (final balde in baldes.values) {
    for (var i = 0; i < balde.length; i++) {
      for (var j = i + 1; j < balde.length; j++) {
        final a = balde[i], b = balde[j];
        final tipo = parecidos(a, b);
        if (tipo == null || sozinhos.contains(a) || sozinhos.contains(b) || nao.contains(_par(a, b))) continue;
        if (tipo == 'certo') {
          unir(a, b);
        } else {
          duvidas.add((a, b));
        }
      }
    }
  }
  int ordem(String x, String y) {
    if (contagens[x] != contagens[y]) return contagens[x]!.compareTo(contagens[y]!);
    return x.length != y.length ? x.length.compareTo(y.length) : x.compareTo(y);
  }

  final mapa = <String, String>{};
  for (final grupo in membros.values) {
    final principal = grupo.reduce((x, y) => ordem(x, y) >= 0 ? x : y);
    for (final c in grupo) {
      mapa[c] = principal;
    }
  }
  final vistas = <String>{};
  final restam = <(String, String)>[];
  for (final (a, b) in duvidas) {
    final x = mapa[a]!, y = mapa[b]!; // uma pergunta por par de grupos
    if (x != y && !nao.contains(_par(x, y)) && vistas.add(_par(x, y))) restam.add((a, b));
  }
  return (mapa, restam);
}
