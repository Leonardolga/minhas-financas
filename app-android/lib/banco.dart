// Banco de dados do app, criptografado (SQLCipher). A chave é aleatória e fica guardada no
// cofre do Android (Keystore), então o arquivo do banco não abre fora deste app.
import 'contas_pagar.dart' show religar, soltarPagos;
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';

import 'conferencia.dart';
import 'copia.dart' show exportar, restaurar;
import 'empresas.dart';
import 'faturas.dart';
import 'estornos.dart';
import 'formas.dart';
import 'formato.dart';
import 'repetidos.dart';
import 'importador.dart';
import 'insights.dart' show fixasPadrao, lerParcela;
import 'nomes.dart';
import 'regras.dart';
import 'sincronia.dart' show consertarGatilhos;

class Categoria {
  final int id;
  final String nome;
  final String tipo;
  final bool interna; // transferência entre as próprias contas: fora dos totais
  const Categoria(this.id, this.nome, this.tipo, [this.interna = false]);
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
  final String? forma; // PIX, Boleto, Cartão de débito... (null = descobrir pela descrição)
  final String? pessoa; // de quem recebeu / para quem enviou (PIX e transferências)
  final int? contaId;
  final String conta;
  final int? parId; // a outra metade de uma transferência entre as próprias contas
  final bool interna;
  final int? fixa; // escolha da pessoa: 1 = conta fixa, 0 = dia a dia, null = o app decide
  const Lancamento({this.id, required this.data, required this.descricao, required this.valor,
      required this.tipo, required this.categoriaId, this.categoria = '', this.forma, this.pessoa,
      this.contaId, this.conta = '', this.parId, this.interna = false, this.fixa});
  double get comSinal => tipo == 'entrada' ? valor : -valor;
}

/// Ficou em "Outras despesas" ou "Outras receitas": a pessoa ainda precisa escolher a categoria.
bool semCategoria(Lancamento l) => l.categoria.startsWith('Outras');

/// "entrada|LOJA" -> "LOJA" (ver aprenderRegra).
String _semTipo(String padrao) => padrao.substring(padrao.indexOf('|') + 1);

class Regra {
  final int id;
  final String padrao;
  final int categoriaId;
  final String categoria;
  final int automatica; // 0 criada pela pessoa, 1 aprendida na importação, 2 regra compartilhada
  const Regra(this.id, this.padrao, this.categoriaId, this.categoria, [this.automatica = 0]);
}

/// Entrada ou saída que a pessoa espera num dia que ainda não chegou (Calendário).
class Previsto {
  final int? id;
  final DateTime data;
  final String descricao, tipo, categoria;
  final double valor;
  final int? contaId;
  final bool esperado; // não foi a pessoa que pôs: se repete todo mês e ainda não veio
  final String chaveFalta; // nos esperados: a mesma chave da lista "Falta pagar"
  final String quando; // nos esperados: a regra do dia
  final bool contaPagar, paga; // vem de Contas a pagar (paga: não entra nas somas)
  const Previsto({this.id, required this.data, required this.descricao, required this.valor, required this.tipo,
      this.categoria = '', this.contaId, this.esperado = false, this.chaveFalta = '', this.quando = '',
      this.contaPagar = false, this.paga = false, this.substitui = false, this.separado = false,
      this.faltaExtrato = false, this.diaVencimento, this.atrasadaDesde, this.pagaEm, this.fatura = false});
  final bool fatura; // fatura do cartão já importada, no dia em que vence
  final bool faltaExtrato; // conta paga no banco que o extrato ainda não trouxe
  final DateTime? atrasadaDesde; // conta vencida e não paga: o vencimento
  final DateTime? pagaEm; // nas faltaExtrato: o dia em que a pessoa pagou
  final int? diaVencimento; // nas contas: o dia em que vence (a data pode ter pulado para amanhã)
  final bool substitui; // conta que entrou no lugar de um item "de costume"
  final bool separado; // a pessoa disse que não é a conta que se repete com o mesmo valor
  double get comSinal => tipo == 'entrada' ? valor : -valor;
}

class Conta {
  final int? id;
  final String nome, banco, numero;
  final double? saldo;
  final DateTime? saldoData;
  const Conta({this.id, required this.nome, this.banco = '', this.numero = '', this.saldo, this.saldoData});
}

/// Saída e entrada de mesmo valor em contas diferentes, perto no tempo: provavelmente a pessoa
/// passou dinheiro de uma conta sua para outra.
class ParTransferencia {
  final Lancamento saida, entrada;
  const ParTransferencia(this.saida, this.entrada);
}

class FaturaSalva {
  final int id;
  final String banco, cartao;
  final DateTime vencimento;
  final double total; // o boleto
  final double gasto; // a soma das compras
  final DateTime? emissao; // o dia do fechamento
  const FaturaSalva(this.id, this.banco, this.cartao, this.vencimento, this.total, {this.gasto = 0, this.emissao});
  String get nome => cartao.isEmpty ? banco : '$banco final $cartao';
}

/// Uma fatura importada como a projeção a recebe. A já paga num mês anterior ao do vencimento contou lá: entra com
/// valor zero (não vira linha, mas segura o pagamento de costume).
class FaturaPrevista {
  final String nome, banco;
  final DateTime vencimento;
  final double valor;
  final bool paga; // o pagamento já está no extrato
  final List<Lancamento> pagamentos; // os que já pagaram faturas deste mesmo cartão
  const FaturaPrevista(this.nome, this.vencimento, this.valor,
      {this.banco = '', this.paga = false, this.pagamentos = const []});
}

// como cada emissor de cartão aparece na descrição do pagamento, no extrato (igual ao analise.py do computador)
const _emissores = {
  'Itaú': r'\bITAU|CREDICARD', 'Nubank': r'NUBANK|\bNU PAG', 'Porto': r'PORTOSEG|PORTO SEG|PORTO BANK',
  'Santander': r'SANTANDER', 'Bradesco': r'BRADESC', 'Caixa': r'\bCAIXA\b', 'Banco do Brasil': r'OUROCARD|BANCO DO BRASIL',
  'Inter': r'BANCO INTER\b', 'C6 Bank': r'\bC6\b', 'XP': r'\bXP\b', 'BTG': r'\bBTG\b', 'Sicoob': r'SICOOB',
  'Sicredi': r'SICREDI', 'Mercado Pago': r'MERCADO ?PAGO', 'PicPay': r'PICPAY', 'Neon': r'\bNEON\b', 'Pan': r'BANCO PAN\b',
};

Set<String> emissoresCitados(String descricao) {
  final desc = normalizar(descricao);
  return {for (final e in _emissores.entries) if (RegExp(e.value).hasMatch(desc)) e.key};
}

bool _valorIgual(double valor, List<FaturaSalva> faturas) =>
    faturas.any((f) => (valor - f.total).abs() < 0.01 || (valor - f.gasto).abs() < 0.01);

/// Quanto se espera pagar: o boleto, ou o gasto quando o boleto veio menor (pago antes de fechar).
double _alvo(FaturaSalva f) => f.total > f.gasto ? f.total : f.gasto;

/// {posição do pagamento: id da fatura que ele paga}. Dia nulo = sem conferir a data. Vale o pagamento a até [folga]
/// dias do vencimento ou no mesmo mês dele. Na ordem: 1º o de mesmo valor; 2º o que diz o banco da fatura; 3º o que
/// não diz banco nenhum, se couber no que ainda falta e for pelo menos metade (ou completar outro). O que sobrar é de
/// OUTRO cartão e continua nos gastos. Igual ao analise.py do computador.
Map<int, int> casarPagamentos(List<FaturaSalva> faturas, List<(DateTime?, double, String)> pagamentos, {int folga = 20}) {
  final pago = {for (final f in faturas) f.id: 0.0};
  final feito = <int, int>{};
  final citados = [for (final p in pagamentos) emissoresCitados(p.$3)];

  int dist(FaturaSalva f, int n) {
    final dia = pagamentos[n].$1;
    return dia == null ? 0 : (dia.difference(f.vencimento).inHours / 24).round().abs();
  }

  bool perto(FaturaSalva f, int n) {
    final dia = pagamentos[n].$1;
    return dist(f, n) <= folga || (dia!.year == f.vencimento.year && dia.month == f.vencimento.month);
  }

  void dar(int n, FaturaSalva f) {
    feito[n] = f.id;
    pago[f.id] = pago[f.id]! + pagamentos[n].$2;
  }

  int comparar(List<num> a, List<num> b) {
    for (var i = 0; i < a.length; i++) {
      final c = a[i].compareTo(b[i]);
      if (c != 0) return c;
    }
    return 0;
  }

  final iguais = <(List<num>, int, FaturaSalva)>[
    for (final f in faturas)
      for (var n = 0; n < pagamentos.length; n++)
        if (_valorIgual(pagamentos[n].$2, [f]) && perto(f, n))
          ([citados[n].isNotEmpty && !citados[n].contains(f.banco) ? 1 : 0, dist(f, n), f.id, n], n, f)
  ]..sort((a, b) => comparar(a.$1, b.$1));
  for (final (_, n, f) in iguais) {
    if (!feito.containsKey(n) && pago[f.id] == 0) dar(n, f);
  }

  double falta(FaturaSalva f) => _alvo(f) - pago[f.id]!;
  bool cabe(int n, FaturaSalva f) {
    final valor = pagamentos[n].$2;
    if (citados[n].isNotEmpty) return citados[n].contains(f.banco);
    return _alvo(f) <= 0 ||
        (falta(f) > 0.01 && valor <= falta(f) * 1.1 && (valor >= _alvo(f) / 2 - 0.01 || pago[f.id]! > 0));
  }

  // quem diz o banco; depois o valor que fecha a fatura, o dia mais perto e o maior pagamento
  List<num> ordem(int n, FaturaSalva f) {
    final valor = pagamentos[n].$2, sobra = (valor - falta(f)).abs();
    final resto = falta(f) > 0 ? falta(f) : 0.0;
    return [citados[n].isEmpty ? 1 : 0, sobra > 0.1 * resto ? 1 : 0, dist(f, n), sobra, -valor, n, f.id];
  }

  while (true) {
    // um de cada vez: o que falta em cada fatura muda a cada pagamento
    (List<num>, int, FaturaSalva)? melhor;
    for (var n = 0; n < pagamentos.length; n++) {
      if (feito.containsKey(n)) continue;
      for (final f in faturas) {
        if (!perto(f, n) || !cabe(n, f)) continue;
        final chave = ordem(n, f);
        if (melhor == null || comparar(chave, melhor.$1) < 0) melhor = (chave, n, f);
      }
    }
    if (melhor == null) return feito;
    dar(melhor.$2, melhor.$3);
  }
}

/// Posições dos pagamentos que são das [faturas] (sem conferir datas).
Set<int> pagamentosCobertos(List<(double, String)> pagamentos, List<FaturaSalva> faturas) =>
    casarPagamentos(faturas, [for (final (v, d) in pagamentos) (null, v, d)]).keys.toSet();

/// O recado da aba do cartão: em que mês os gastos das [faturas] faturas mostradas entraram. [antes]: as pagas num mês
/// anterior ao do vencimento (pagasAntes).
String notaDoCartao(int faturas, Map<int, DateTime> antes) {
  const fim = 'Aqui você vê o que tem dentro da fatura.';
  if (antes.isEmpty) return 'Estes gastos já entram no total do mês, cada um na sua categoria. $fim';
  final dia = antes.values.first;
  final todas = antes.length == faturas;
  return 'Paga em ${dataCurta(dia)}, antes do mês do vencimento: ${todas ? 'estes gastos contaram' : 'parte destes gastos contou'} '
      'em ${meses[dia.month - 1].toLowerCase()}, não neste mês. $fim';
}

/// Dia em que as compras da fatura entram nas contas: o do vencimento; paga num mês anterior, o do pagamento.
DateTime contaEm(DateTime vencimento, DateTime? pago) =>
    pago != null && pago.year * 12 + pago.month < vencimento.year * 12 + vencimento.month ? pago : vencimento;

/// Dia do pagamento de cada fatura no extrato; paga em partes, o dia da maior.
Map<int, DateTime> datasDePagamento(List<FaturaSalva> faturas, List<(DateTime, double, String)> pagos, {int folga = 20}) =>
    _datasDosCasados(casarPagamentos(faturas, pagos, folga: folga), pagos);

Map<int, DateTime> _datasDosCasados(Map<int, int> casados, List<(DateTime, double, String)> pagos) {
  final maiores = <int, (double, DateTime)>{};
  for (final MapEntry(key: n, value: id) in casados.entries) {
    final (dia, valor, _) = pagos[n];
    if (!maiores.containsKey(id) || valor > maiores[id]!.$1) maiores[id] = (valor, dia);
  }
  return {for (final e in maiores.entries) e.key: e.value.$2};
}

class GrupoNomes {
  final String chave, nome;
  final int vezes;
  final List<(String, String, int)> variantes; // (chave, nome, vezes)
  final Map<String, List<String>> categorias; // por tipo
  const GrupoNomes(this.chave, this.nome, this.vezes, this.variantes, this.categorias);
}

class PerguntaNomes {
  final String a, b, nomeA, nomeB;
  final int vezesA, vezesB;
  const PerguntaNomes(this.a, this.b, this.nomeA, this.nomeB, this.vezesA, this.vezesB);
}

/// Um grupo de lançamentos sem categoria (mesma empresa ou pessoa).
class GrupoPendente {
  final String tipo, chave, nome;
  final double total;
  final DateTime ultima;
  final List<String> descricoes;
  final List<(String, int)> linhas; // (tabela, id)
  final int? palpite; // categoria que o resto do mesmo grupo já tem
  const GrupoPendente(
      this.tipo, this.chave, this.nome, this.total, this.ultima, this.descricoes, this.linhas, this.palpite);
  int get vezes => linhas.length;
}

/// O que dá para desfazer depois de categorizar um grupo.
class FeitoPendente {
  final linhas = <(String, int, int)>[]; // (tabela, id, categoria de antes)
  final regras = <String, List<Map<String, Object?>>>{};
  final fixas = <(int, int?)>[]; // (id, marca de antes)
}

class Iguais {
  final lancamentos = <(int, int)>[], itens = <(int, int)>[]; // (id, categoria de antes)
  String? padrao;
  List<Map<String, Object?>> regras = [];
  int get total => lancamentos.length + itens.length;
}

/// Um gasto na janela da categoria do orçamento.
class GastoDoMes {
  final int id;
  final bool doCartao;
  final DateTime data;
  final String descricao, categoria, origem;
  final double valor;
  final int categoriaId;
  const GastoDoMes(this.id, this.doCartao, this.data, this.descricao, this.valor, this.categoriaId, this.categoria,
      this.origem);
  bool get podeApagar => origem == 'À mão';
}

class ItemSalvo {
  final int id;
  final DateTime data;
  final String descricao, parcela, categoria;
  final double valor;
  final int categoriaId;
  final bool exterior; // compra feita fora do país
  const ItemSalvo(this.id, this.data, this.descricao, this.parcela, this.valor, this.categoriaId, this.categoria,
      {this.exterior = false});
}

class Meta {
  final int? id;
  final String nome;
  final double alvo;
  /// O que já tinha guardado (ponto de partida; "Guardei mais" soma aqui).
  final double guardado;
  final DateTime? prazo;
  /// Soma as transferências para a poupança desde [criada], na [parte] (%) escolhida, como no computador.
  final bool usarPoupanca;
  final double parte;
  final DateTime? criada;
  /// Quanto veio da poupança (calculado pelos lançamentos).
  final double daPoupanca;
  const Meta(
      {this.id,
      required this.nome,
      required this.alvo,
      this.guardado = 0,
      this.prazo,
      this.usarPoupanca = false,
      this.parte = 100,
      this.criada,
      this.daPoupanca = 0});
  double get juntado => guardado + daPoupanca;
  double get falta => (alvo - juntado).clamp(0, double.infinity).toDouble();
  double get progresso => alvo <= 0 ? 0 : (juntado / alvo).clamp(0, 1).toDouble();
}

/// Soma das partes (%) da poupança usadas pelas metas (menos a [semId]).
double partesPoupanca(List<Meta> metas, {int? semId}) =>
    metas.where((m) => m.usarPoupanca && (semId == null || m.id != semId)).fold<double>(0, (a, m) => a + m.parte);

class ItemCalculadora {
  final int? id;
  final String tipo, nome;
  final double valor;
  final int? dia; // vencimento (só das contas)
  final String? grupo; // 'Reserva' ou 'Gasto extra' (só do uso da sobra)
  const ItemCalculadora({this.id, required this.tipo, required this.nome, required this.valor, this.dia, this.grupo});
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

/// Dinheiro é guardado em centavos inteiros (coluna `nome_centavos`); `nome` continua legível, em reais.
const colunasDeDinheiro = {
  'lancamentos': ['valor'], 'faturas': ['total'], 'fatura_itens': ['valor'], 'previstos': ['valor'],
  'calculadora': ['valor'], 'metas': ['alvo', 'guardado'], 'contas': ['saldo'], 'orcamento': ['valor'],
  'orcamento_historico': ['valor'],
};

int? centavos(Object? v) => v == null ? null : ((v as num) * 100).round();

/// Troca, no que vai ser gravado, cada valor em reais pela coluna em centavos.
Map<String, Object?> emCentavos(String tabela, Map<String, Object?> colunas) {
  final dinheiro = colunasDeDinheiro[tabela] ?? const <String>[];
  return {
    for (final e in colunas.entries)
      dinheiro.contains(e.key) ? '${e.key}_centavos' : e.key: dinheiro.contains(e.key) ? centavos(e.value) : e.value
  };
}

/// Versão 9: o dinheiro sai de REAL e passa a centavos inteiros, sem reconstruir as tabelas.
Future<void> paraCentavos(DatabaseExecutor db) async {
  // a mudança de formato não é uma alteração da pessoa: a sincronização não pode achar que tudo mudou agora
  final marcas = (await db.rawQuery("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'alteracoes'"))
      .isNotEmpty;
  if (marcas) await db.execute('CREATE TEMP TABLE marcas_antes AS SELECT * FROM alteracoes');
  for (final e in colunasDeDinheiro.entries) {
    final feitas = {for (final c in await db.rawQuery('PRAGMA table_xinfo(${e.key})')) c['name']};
    for (final c in e.value) {
      final novo = '${c}_centavos';
      if (feitas.contains(novo)) continue;
      final regra = e.key == 'lancamentos' ? ' CHECK ($novo > 0)' : '';
      await db.execute('ALTER TABLE ${e.key} ADD COLUMN $novo INTEGER$regra');
      final valor = 'CAST(ROUND($c * 100) AS INTEGER)';
      await db.execute('UPDATE ${e.key} SET $novo = ${e.key == 'lancamentos' ? 'MAX($valor, 1)' : valor}');
      await db.execute('ALTER TABLE ${e.key} DROP COLUMN $c');
      await db.execute('ALTER TABLE ${e.key} ADD COLUMN $c REAL GENERATED ALWAYS AS ($novo / 100.0) VIRTUAL');
    }
  }
  if (marcas) {
    await db.execute('DELETE FROM alteracoes');
    await db.execute('INSERT INTO alteracoes SELECT * FROM marcas_antes');
    await db.execute('DROP TABLE marcas_antes');
  }
}

class Banco {
  Banco._(this.db);

  /// Só para os testes: usa um banco já aberto (sem criptografia).
  static Future<Banco> paraTeste(Database db) async {
    await _criar(db, versaoBanco);
    await _sincronizarRegrasNovas(db);
    final b = Banco._(db);
    await b.carregarIcones();
    await b.carregarNomes();
    return b;
  }
  final Database db;

  /// Fecha e apaga o banco de um perfil (não o que está aberto na tela).
  static Future<void> apagar(String arquivo) async {
    await _abertos.remove(arquivo)?.db.close();
    final caminho = await _caminho(arquivo);
    final f = fabrica;
    f == null ? await deleteDatabase(caminho) : await f.deleteDatabase(caminho);
    final antes = File('$caminho$_sufixoAntes');
    if (antes.existsSync()) antes.deleteSync();
  }
  static const _cofre = FlutterSecureStorage();

  /// No celular ficam nulos (SQLCipher do Android). A versão para Windows aponta aqui o seu leitor
  /// de banco (ver tool/main_windows.dart) e a pasta onde os arquivos ficam.
  static DatabaseFactory? fabrica;
  static String? pasta;

  /// Versão para Windows: onde guardar uma cópia por dia dos dados (nulo = sem backup automático).
  static String? pastaBackups;
  static const backupsGuardados = 14;

  /// Uma cópia do arquivo do banco por dia (continua criptografada); guarda as 14 últimas.
  static Future<void> _backupDoDia(String arquivo, String caminho) async {
    final pasta = pastaBackups;
    if (pasta == null || !File(caminho).existsSync()) return;
    try {
      Directory(pasta).createSync(recursive: true);
      final h = DateTime.now();
      String dois(int n) => n.toString().padLeft(2, '0');
      final destino = File(p.join(pasta, '${p.basenameWithoutExtension(arquivo)}_${h.year}-${dois(h.month)}-${dois(h.day)}.db'));
      if (!destino.existsSync()) await File(caminho).copy(destino.path);
      for (final velho in backups(arquivo).skip(backupsGuardados)) {
        velho.$2.deleteSync();
      }
    } on FileSystemException {
      // sem espaço ou pasta bloqueada: o app abre mesmo assim
    }
  }

  /// "Fazer backup agora": refaz a cópia de hoje com o que está no app neste momento.
  Future<bool> backupAgora(String arquivo) async {
    final pasta = pastaBackups;
    if (pasta == null) return false;
    Directory(pasta).createSync(recursive: true);
    final h = DateTime.now();
    String dois(int n) => n.toString().padLeft(2, '0');
    final destino = File(p.join(pasta, '${p.basenameWithoutExtension(arquivo)}_${h.year}-${dois(h.month)}-${dois(h.day)}.db'));
    await File(db.path).copy(destino.path);
    return true;
  }

  /// Quantos lançamentos cada conta tem.
  Future<Map<int, int>> lancamentosPorConta() async => {
        for (final r in await db.rawQuery(
            'SELECT conta_id, COUNT(*) AS n FROM lancamentos WHERE conta_id IS NOT NULL GROUP BY conta_id'))
          r['conta_id'] as int: r['n'] as int
      };

  /// Cópias automáticas de um perfil, da mais nova para a mais antiga.
  static List<(DateTime, File)> backups(String arquivo) {
    final pasta = pastaBackups;
    if (pasta == null || !Directory(pasta).existsSync()) return const [];
    final nome = RegExp('^${RegExp.escape(p.basenameWithoutExtension(arquivo))}_(\\d{4}-\\d{2}-\\d{2})\\.db\$');
    final r = [
      for (final f in Directory(pasta).listSync().whereType<File>())
        if (nome.firstMatch(p.basename(f.path)) case final m?) (DateTime.parse(m.group(1)!), f)
    ];
    return r..sort((a, b) => b.$1.compareTo(a.$1));
  }

  /// Volta os dados do perfil aberto para como estavam numa cópia automática.
  Future<void> voltarBackup(File copia) async {
    final temp = await copia.copy('${copia.path}.abrindo');
    Database? antigo;
    try {
      final chave = (await _cofre.read(key: 'chave_banco'))!;
      antigo = await fabrica!.openDatabase(temp.path,
          options: OpenDatabaseOptions(singleInstance: false, onConfigure: (db) => trancar(db, chave)));
      await restaurar(db, await exportar(antigo));
    } finally {
      await antigo?.close();
      temp.deleteSync();
    }
    await carregarIcones();
    await carregarNomes();
  }

  static Future<String> _caminho(String arquivo) async => p.join(pasta ?? await getDatabasesPath(), arquivo);

  static final _abertos = <String, Banco>{};

  /// Só para os testes: faz o próximo [abrir] abrir o arquivo de novo.
  static void esquecer(String arquivo) => _abertos.remove(arquivo);

  /// Abre o banco de um perfil ([arquivo] = financas.db no primeiro perfil).
  static Future<Banco> abrir([String arquivo = 'financas.db']) async {
    if (_abertos[arquivo] != null) return _abertos[arquivo]!;
    var chave = await _cofre.read(key: 'chave_banco');
    if (chave == null) {
      final r = Random.secure();
      chave = base64Url.encode(List<int>.generate(32, (_) => r.nextInt(256)));
      await _cofre.write(key: 'chave_banco', value: chave);
    }
    final caminho = await _caminho(arquivo);
    await _backupDoDia(arquivo, caminho); // antes de abrir: o arquivo está parado
    Future<void> atualizar(Database db, int de, int para) async {
      if (de < 2) await _v2(db);
      if (de < 3) await _v3(db);
      if (de < 4) await _v4(db);
      if (de < 5) await _v5(db);
      if (de < 6) await _v6(db);
      if (de < 7) await _v7(db);
      if (de < 8) await _v8(db);
      if (de < 9) await paraCentavos(db);
    }

    final f = fabrica;
    await copiarAntesDosCentavos(
        caminho,
        () => f == null
            ? openDatabase(caminho, password: chave, singleInstance: false)
            : f.openDatabase(caminho,
                options: OpenDatabaseOptions(singleInstance: false, onConfigure: (db) => trancar(db, chave!))));
    final db = f == null
        ? await openDatabase(caminho, password: chave, version: versaoBanco, onCreate: _criar, onUpgrade: atualizar)
        : await f.openDatabase(caminho,
            options: OpenDatabaseOptions(
                version: versaoBanco,
                onConfigure: (db) => trancar(db, chave!),
                onCreate: _criar,
                onUpgrade: atualizar));
    await _colunasNovas(db);
    await consertarGatilhos(db);
    await _sincronizarRegrasNovas(db);
    final b = _abertos[arquivo] = Banco._(db);
    await b.carregarIcones();
    return b;
  }

  static const versaoBanco = 9;

  static const _sufixoAntes = '.antes-dos-centavos';

  /// Antes de mudar o formato do dinheiro, guarda o arquivo como estava (continua criptografado).
  static Future<void> copiarAntesDosCentavos(String caminho, Future<Database> Function() abrirParaLer) async {
    final destino = File('$caminho$_sufixoAntes');
    if (!File(caminho).existsSync() || destino.existsSync()) return;
    final db = await abrirParaLer();
    final versao = await db.getVersion();
    await db.close();
    if (versao > 0 && versao < 9) await File(caminho).copy(destino.path);
  }

  /// Colunas que entraram sem mudar a versão do banco, para a cópia de segurança continuar valendo em quem
  /// ainda não atualizou (a restauração ignora colunas que não conhece).
  static Future<void> _colunasNovas(Database db) async {
    final tem = {for (final c in await db.rawQuery('PRAGMA table_info(calculadora)')) c['name']};
    if (!tem.contains('dia')) await db.execute('ALTER TABLE calculadora ADD COLUMN dia INTEGER');
    if (!tem.contains('grupo')) await db.execute('ALTER TABLE calculadora ADD COLUMN grupo TEXT');
  }

  /// Tranca o banco fora do Android (SQLite3 Multiple Ciphers). Sem a criptografia disponível o app
  /// não abre: melhor parar do que gravar os dados abertos.
  static Future<void> trancar(Database db, String chave) async {
    final cifra = await db.rawQuery('PRAGMA cipher');
    if (cifra.isEmpty) throw StateError('Este programa foi montado sem a proteção do banco.');
    await db.rawQuery("PRAGMA key = '${chave.replaceAll("'", "''")}'");
  }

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

  /// Versão 3: contas por banco, tipo da transação e pessoa do PIX, transferências entre as
  /// próprias contas (fora dos totais), regras aprendidas e o que vem do computador.
  static Future<void> _v3(Database db) async {
    await db.execute('ALTER TABLE categorias ADD COLUMN interna INTEGER NOT NULL DEFAULT 0');
    for (final c in ['forma TEXT', 'pessoa TEXT', 'conta_id INTEGER', 'par_id INTEGER']) {
      await db.execute('ALTER TABLE lancamentos ADD COLUMN $c');
    }
    await db.execute('ALTER TABLE regras ADD COLUMN automatica INTEGER NOT NULL DEFAULT 0');
    await db.execute('CREATE TABLE contas (id INTEGER PRIMARY KEY, nome TEXT NOT NULL UNIQUE, '
        "banco TEXT NOT NULL DEFAULT '', numero TEXT NOT NULL DEFAULT '', saldo REAL, saldo_data TEXT)");
    for (final tipo in ['entrada', 'saida']) {
      await db.insert('categorias', {'nome': categoriaInterna, 'tipo': tipo, 'interna': 1},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await db.insert('categorias', {'nome': provavelPoupanca, 'tipo': 'saida'},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    // contas a partir do banco de origem dos extratos já importados
    for (final l in await db.rawQuery('SELECT DISTINCT origem FROM lancamentos WHERE origem IS NOT NULL')) {
      final o = l['origem'] as String;
      final id = await db.insert('contas', {'nome': o, 'banco': o}, conflictAlgorithm: ConflictAlgorithm.ignore);
      if (id > 0) await db.update('lancamentos', {'conta_id': id}, where: 'origem = ?', whereArgs: [o]);
    }
    for (final l in await db.query('lancamentos', columns: ['id', 'descricao'])) {
      final (forma, pessoa) = classificarForma(l['descricao'] as String);
      await db.update('lancamentos', {'forma': forma, 'pessoa': pessoa}, where: 'id = ?', whereArgs: [l['id']]);
    }
  }

  static Future<void> _sincronizarRegrasNovas(Database db) async {
    final c = await db.query('config', where: 'chave = ?', whereArgs: ['regras_novas_aplicadas']);
    final feitas = c.isEmpty ? <String>{} : Set<String>.from(jsonDecode(c.first['valor'] as String) as List);
    final faltam = [for (final r in regrasNovas) if (!feitas.contains(r[0])) r];
    if (faltam.isEmpty) return;
    for (final r in faltam) {
      await db.insert('categorias', {'nome': r[1], 'tipo': 'saida'}, conflictAlgorithm: ConflictAlgorithm.ignore);
      final cat = await db.query('categorias', where: 'nome = ? AND tipo = ?', whereArgs: [r[1], 'saida']);
      final ja = await db.query('regras', where: 'padrao = ?', whereArgs: [r[0]]);
      if (cat.isNotEmpty && ja.isEmpty) {
        await db.insert('regras', {'padrao': r[0], 'categoria_id': cat.first['id'], 'automatica': 2});
      }
      feitas.add(r[0]);
    }
    await db.insert('config', {'chave': 'regras_novas_aplicadas', 'valor': jsonEncode(feitas.toList()..sort())},
        conflictAlgorithm: ConflictAlgorithm.replace);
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
    await _v3(db);
    await _v4(db);
    await _v5(db);
    await _v6(db);
    await _v7(db);
    await _v8(db);
    await _colunasNovas(db);
    await paraCentavos(db);
  }

  /// O que a pessoa desmarcou ou corrigiu na lista "Falta pagar" do mês.
  Future<(Set<String>, Map<String, double>)> ajustesFalta(int ano, int mes) async {
    final j = jsonDecode(await config('falta_$ano-${mes.toString().padLeft(2, '0')}') ?? '{}') as Map;
    return (
      {...(j['tirados'] as List? ?? const []).cast<String>()},
      {for (final e in (j['valores'] as Map? ?? const {}).entries) e.key as String: (e.value as num).toDouble()}
    );
  }

  String _chaveFalta(int ano, int mes) => 'falta_$ano-${mes.toString().padLeft(2, '0')}';

  /// Do que falta pagar: o que a pessoa marcou neste mês e o que o app lembra de meses anteriores.
  Future<(Set<String>, Map<String, bool>)> marcasFalta(int ano, int mes) async {
    final j = jsonDecode(await config(_chaveFalta(ano, mes)) ?? '{}') as Map;
    final lembra = jsonDecode(await config('falta_lembra') ?? '{}') as Map;
    return (
      {...(j['marcados'] as List? ?? const []).cast<String>()},
      {for (final e in lembra.entries) e.key as String: e.value == true}
    );
  }

  Future<void> definirAjustesFalta(int ano, int mes, Set<String> tirados, Map<String, double> valores,
      {Set<String>? marcados}) async {
    marcados ??= (await marcasFalta(ano, mes)).$1;
    await definirConfig(_chaveFalta(ano, mes),
        jsonEncode({'tirados': tirados.toList(), 'valores': valores, 'marcados': marcados.toList()}));
  }

  /// Marcar ou desmarcar uma linha do que falta. Conta que se repete: o app lembra nos outros meses.
  Future<void> marcarFalta(int ano, int mes, String chave, String? conta, bool marcado) async {
    final (tirados, valores) = await ajustesFalta(ano, mes);
    final (marcados, lembra) = await marcasFalta(ano, mes);
    (marcado ? tirados : marcados).remove(chave);
    (marcado ? marcados : tirados).add(chave);
    await definirAjustesFalta(ano, mes, tirados, valores, marcados: marcados);
    if (conta != null) await definirConfig('falta_lembra', jsonEncode({...lembra, conta: marcado}));
  }

  // ---------------------------------------------------------------- previstos (calendário)
  /// Entradas e saídas que a pessoa pôs no calendário para dias que ainda não chegaram.
  /// Foi exceção: continua nos totais, mas não entra nas projeções dos próximos meses.
  Future<void> marcarExcecao(List<int> ids, bool sim) async {
    for (final id in ids) {
      await db.update('lancamentos', {'fixa': sim ? 2 : null},
          where: sim ? 'id = ?' : 'id = ? AND fixa = 2', whereArgs: [id]);
    }
  }

  Future<List<Previsto>> previstos({int? contaId}) async {
    final separados = {
      for (final r in await db.query('config', where: "chave GLOB 'separado_*'")) r['chave'] as String
    };
    return [
      for (final r in await db.query('previstos',
          where: contaId == null ? null : 'conta_id = ?', whereArgs: contaId == null ? null : [contaId],
          orderBy: 'data, id'))
        Previsto(
            id: r['id'] as int,
            data: DateTime.parse(r['data'] as String),
            descricao: r['descricao'] as String,
            valor: (r['valor'] as num).toDouble(),
            tipo: r['tipo'] as String,
            categoria: r['categoria'] as String? ?? '',
            contaId: r['conta_id'] as int?,
            separado: separados.contains(_chaveSeparado(DateTime.parse(r['data'] as String), r['tipo'] as String,
                (r['valor'] as num).toDouble(), r['descricao'] as String)))
    ];
  }

  Future<int> salvarPrevisto(Previsto p) async {
    if (p.descricao.trim().isEmpty) throw ArgumentError('Diga o que é, por exemplo: Salário, Conta de luz.');
    if (p.valor <= 0) throw ArgumentError('O valor precisa ser maior que zero.');
    final m = {
      'data': _iso(p.data), 'descricao': p.descricao.trim(), 'valor': (p.valor * 100).round() / 100,
      'tipo': p.tipo, 'categoria': p.categoria, 'conta_id': p.contaId,
    };
    if (p.id != null) {
      await db.update('previstos', emCentavos('previstos', m), where: 'id = ?', whereArgs: [p.id]);
      return p.id!;
    }
    return db.insert('previstos', emCentavos('previstos', m));
  }

  Future<void> excluirPrevisto(int id) => db.delete('previstos', where: 'id = ?', whereArgs: [id]);

  // ---------------------------------------------------------------- nomes parecidos da mesma empresa
  Future<List<String>> _listaConfig(String chave) async =>
      (jsonDecode(await config(chave) ?? '[]') as List).cast<String>();

  Future<List<(String, String)>> _paresConfig(String chave) async => [
        for (final p in jsonDecode(await config(chave) ?? '[]') as List) ((p as List)[0] as String, p[1] as String)
      ];

  Future<void> _gravarPares(String chave, List<(String, String)> pares) =>
      definirConfig(chave, jsonEncode([for (final (a, b) in pares) [a, b]]));

  /// (tabela, id, tipo, descrição, chave do nome, categoria) de lançamentos e itens de fatura.
  Future<List<(String, int, String, String, String, int)>> linhasComNome() async => [
        for (final r in await db.query('lancamentos'))
          if (r['par_id'] == null && r['pessoa'] != poupanca)
            ('lancamentos', r['id'] as int, r['tipo'] as String, r['descricao'] as String,
                chaveNome(r['descricao'] as String, r['pessoa'] as String? ?? ''), r['categoria_id'] as int),
        for (final r in await db.query('fatura_itens'))
          ('fatura_itens', r['id'] as int, 'saida', r['descricao'] as String, chaveNome(r['descricao'] as String),
              r['categoria_id'] as int),
      ].where((l) => l.$5.isNotEmpty).toList();

  Future<(Map<String, String>, List<(String, String)>, Map<String, int>)> nomesParecidos(
      [List<(String, int, String, String, String, int)>? linhas]) async {
    final contagens = <String, int>{};
    for (final l in linhas ?? await linhasComNome()) {
      contagens[l.$5] = (contagens[l.$5] ?? 0) + 1;
    }
    final (mapa, duvidas) = agrupar(contagens,
        juntos: await _paresConfig('nomes_juntos'),
        diferentes: await _paresConfig('nomes_diferentes'),
        sozinhos: (await _listaConfig('nomes_sozinhos')).toSet());
    return (mapa, duvidas, contagens);
  }

  /// Atualiza os apelidos usados pelas análises e pelo calendário.
  Future<void> carregarNomes() async {
    final mapa = (await nomesParecidos()).$1;
    final tamanho = <String, int>{};
    for (final p in mapa.values) {
      tamanho[p] = (tamanho[p] ?? 0) + 1;
    }
    apelidosNomes
      ..clear()
      ..addAll({for (final m in mapa.entries) if (tamanho[m.value]! > 1) m.key: m.value});
  }

  /// (grupos com 2 nomes ou mais, perguntas).
  Future<(List<GrupoNomes>, List<PerguntaNomes>)> gruposDeNomes() async {
    final linhas = await linhasComNome();
    final (mapa, duvidas, contagens) = await nomesParecidos(linhas);
    final cats = {for (final c in await categorias()) c.id: c.nome};
    final exemplo = <String, String>{};
    final porGrupo = <String, List<(String, String, int)>>{}; // (tipo, chave, categoria)
    for (final (_, _, tipo, desc, chave, cat) in linhas) {
      exemplo[chave] = desc;
      porGrupo.putIfAbsent(mapa[chave]!, () => []).add((tipo, chave, cat));
    }
    String rotulo(String chave) => chave.startsWith('PESSOA ')
        ? formatarPessoa(chave.substring(7).toLowerCase())!
        : nomeCurto(exemplo[chave]!);

    final grupos = <GrupoNomes>[];
    porGrupo.forEach((principal, itens) {
      final variantes = {for (final i in itens) i.$2}.toList()..sort((a, b) => contagens[b]!.compareTo(contagens[a]!));
      if (variantes.length < 2) return;
      grupos.add(GrupoNomes(principal, rotulo(principal), itens.length, [
        for (final v in variantes) (v, rotulo(v), contagens[v]!)
      ], {
        for (final tipo in {for (final i in itens) i.$1})
          tipo: {for (final i in itens) if (i.$1 == tipo) cats[i.$3] ?? ''}.toList()..sort()
      }));
    });
    grupos.sort((a, b) => b.vezes.compareTo(a.vezes));
    final perguntas = [
      for (final (a, b) in duvidas) PerguntaNomes(a, b, rotulo(a), rotulo(b), contagens[a]!, contagens[b]!)
    ]..sort((x, y) => (y.vezesA + y.vezesB).compareTo(x.vezesA + x.vezesB));
    return (grupos, perguntas);
  }

  /// Lançamentos e compras de fatura ainda sem categoria, juntos por empresa/pessoa (quem tem mais primeiro).
  Future<List<GrupoPendente>> pendentes({bool comPix = false}) async {
    final soltas = {'Outras despesas', 'Outras receitas', if (comPix) 'PIX'};
    final cats = {for (final c in await categorias()) c.id: c.nome};
    final dados = <String, (String, String, double)>{
      for (final t in ['lancamentos', 'fatura_itens'])
        for (final r in await db.query(t, columns: ['id', 'data', 'descricao', 'valor']))
          '$t ${r['id']}': (r['data'] as String, r['descricao'] as String, (r['valor'] as num).toDouble())
    };
    final linhas = await linhasComNome();
    final mapa = {...(await nomesParecidos(linhas)).$1};
    // quem não tem nome reconhecível (PIX sem pessoa etc.) junta pela descrição
    final comNome = {for (final l in linhas) '${l.$1} ${l.$2}'};
    for (final r in await db.query('lancamentos')) {
      final cat = r['categoria_id'] as int;
      if (comNome.contains('lancamentos ${r['id']}') || r['par_id'] != null || !soltas.contains(cats[cat])) continue;
      final chave = '=${normalizar(r['descricao'] as String)}';
      linhas.add(('lancamentos', r['id'] as int, r['tipo'] as String, r['descricao'] as String, chave, cat));
      mapa[chave] = chave;
    }
    final grupos = <(String, String), List<(String, int, String)>>{};
    final classificadas = <(String, String), Map<int, int>>{};
    for (final (tabela, id, tipo, desc, chave, cat) in linhas) {
      final g = (tipo, mapa[chave]!);
      if (soltas.contains(cats[cat])) {
        grupos.putIfAbsent(g, () => []).add((tabela, id, desc));
      } else if (cats[cat] != 'PIX') {
        final m = classificadas.putIfAbsent(g, () => {});
        m[cat] = (m[cat] ?? 0) + 1;
      }
    }
    final saida = <GrupoPendente>[];
    grupos.forEach((g, itens) {
      var total = 0.0;
      var ultima = '';
      var desc = itens.first.$3;
      for (final i in itens) {
        final d = dados['${i.$1} ${i.$2}']!;
        total += d.$3;
        if (d.$1.compareTo(ultima) > 0) {
          ultima = d.$1;
          desc = i.$3;
        }
      }
      final nome = g.$2.startsWith('PESSOA ')
          ? formatarPessoa(g.$2.substring(7).toLowerCase())!
          : nomeCurto(desc);
      final ja = classificadas[g]?.entries.toList()?..sort((a, b) => b.value.compareTo(a.value));
      saida.add(GrupoPendente(g.$1, g.$2, nome, total, DateTime.parse(ultima),
          ({for (final i in itens) i.$3}.toList()..sort()), [for (final i in itens) (i.$1, i.$2)], ja?.first.key));
    });
    saida.sort((a, b) => a.vezes != b.vezes ? b.vezes.compareTo(a.vezes) : b.total.compareTo(a.total));
    return saida;
  }

  /// Põe o grupo na categoria e aprende para as próximas importações.
  /// [fixa]: a frequência que a pessoa disse (1 todo mês, 0 dia a dia, 2 só desta vez; null não mexe).
  /// [porId] marca só as compras escolhidas. Vale para os lançamentos do extrato; item de fatura não guarda a marca.
  Future<FeitoPendente> categorizarPendente(GrupoPendente g, int categoria,
      {int? fixa, Map<int, int> porId = const {}}) async {
    final feito = FeitoPendente();
    for (final (tabela, id) in g.linhas) {
      final r = await db.query(tabela, columns: ['categoria_id'], where: 'id = ?', whereArgs: [id]);
      if (r.isEmpty) continue;
      feito.linhas.add((tabela, id, r.first['categoria_id'] as int));
      await db.update(tabela, {'categoria_id': categoria}, where: 'id = ?', whereArgs: [id]);
      final marca = porId[id] ?? fixa;
      if (marca != null && tabela == 'lancamentos') {
        final antes = await db.query(tabela, columns: ['fixa'], where: 'id = ?', whereArgs: [id]);
        feito.fixas.add((id, antes.first['fixa'] as int?));
        await db.update(tabela, {'fixa': marca}, where: 'id = ?', whereArgs: [id]);
      }
    }
    for (final d in g.descricoes) {
      final padrao = normalizar(d.replaceAll(RegExp(r'\d+'), ' '));
      for (final p in [padrao, 'saida|$padrao', 'entrada|$padrao']) {
        feito.regras[p] ??= [...await db.query('regras', where: 'padrao = ?', whereArgs: [p])];
      }
      await aprenderRegra(d, categoria);
    }
    return feito;
  }

  /// Data e valor das compras do extrato de um grupo, da mais nova para a mais antiga.
  Future<List<(int, DateTime, double)>> comprasDoGrupo(GrupoPendente g) async {
    final ids = [for (final (t, id) in g.linhas) if (t == 'lancamentos') id];
    if (ids.isEmpty) return [];
    final r = await db.query('lancamentos',
        columns: ['id', 'data', 'valor'], where: 'id IN (${ids.join(',')})', orderBy: 'data DESC, id DESC');
    return [
      for (final l in r) (l['id'] as int, DateTime.parse(l['data'] as String), (l['valor'] as num).toDouble())
    ];
  }

  Future<void> desfazerPendente(FeitoPendente feito) async {
    for (final (id, antes) in feito.fixas) {
      await db.update('lancamentos', {'fixa': antes}, where: 'id = ?', whereArgs: [id]);
    }
    for (final (tabela, id, cat) in feito.linhas) {
      await db.update(tabela, {'categoria_id': cat}, where: 'id = ?', whereArgs: [id]);
    }
    for (final e in feito.regras.entries) {
      await db.delete('regras', where: 'padrao = ?', whereArgs: [e.key]);
      for (final r in e.value) {
        await db.insert('regras', r);
      }
    }
  }

  Future<void> juntarNomes(String a, String b) async {
    bool mesmo((String, String) p) => (p.$1 == a && p.$2 == b) || (p.$1 == b && p.$2 == a);
    await _gravarPares('nomes_juntos', [...await _paresConfig('nomes_juntos'), (a, b)]);
    await _gravarPares('nomes_diferentes', [...await _paresConfig('nomes_diferentes')]..removeWhere(mesmo));
    await definirConfig('nomes_sozinhos',
        jsonEncode([...await _listaConfig('nomes_sozinhos')]..removeWhere((c) => c == a || c == b)));
    await carregarNomes();
  }

  Future<void> nomesDiferentes(String a, String b) async {
    await _gravarPares('nomes_diferentes', [...await _paresConfig('nomes_diferentes'), (a, b)]);
    await carregarNomes();
  }

  /// Tira um nome do grupo em que estava.
  Future<void> separarNome(String chave) async {
    await _gravarPares(
        'nomes_juntos', [...await _paresConfig('nomes_juntos')]..removeWhere((p) => p.$1 == chave || p.$2 == chave));
    await definirConfig('nomes_sozinhos', jsonEncode({...await _listaConfig('nomes_sozinhos'), chave}.toList()));
    await carregarNomes();
  }

  /// Todos do grupo (deste tipo) passam para a categoria, e as próximas importações também.
  Future<void> mudarCategoriaGrupo(String principal, String tipo, int categoria) async {
    final linhas = await linhasComNome();
    final mapa = (await nomesParecidos(linhas)).$1;
    final feito = Iguais();
    final descricoes = <String, String>{};
    for (final (tabela, id, t, desc, chave, cat) in linhas) {
      if (t != tipo || mapa[chave] != principal) continue;
      descricoes[chave] = desc;
      if (cat == categoria) continue;
      await db.update(tabela, {'categoria_id': categoria}, where: 'id = ?', whereArgs: [id]);
      (tabela == 'lancamentos' ? feito.lancamentos : feito.itens).add((id, cat));
    }
    for (final d in descricoes.values) {
      await aprenderRegra(d, categoria);
    }
    if (feito.total > 0) iguaisFeitos.add(feito);
  }

  /// Nome novo que é, com certeza, o mesmo de um já classificado: usa a mesma categoria.
  /// [guardados]: {tipo: {nome limpo: categoria}} reaproveitado quando são muitos de uma vez.
  Future<int?> _categoriaDoNomeParecido(String descricao, String tipo, [Map<String, Map<String, int>>? guardados]) async {
    final chave = chaveNome(descricao);
    if (chave.isEmpty) return null;
    guardados ??= {};
    var conhecidos = guardados[tipo];
    if (conhecidos == null) {
      conhecidos = guardados[tipo] = <String, int>{};
      for (final r in await db.rawQuery(
          'SELECT l.descricao, l.categoria_id FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id '
          "WHERE l.tipo = ? AND c.nome NOT IN ('Outras despesas', 'Outras receitas', 'PIX') ORDER BY l.data DESC",
          [tipo])) {
        final outra = chaveNome(r['descricao'] as String);
        if (outra.isNotEmpty) conhecidos.putIfAbsent(outra, () => r['categoria_id'] as int); // vale o mais recente
      }
    }
    for (final e in conhecidos.entries) {
      if (parecidos(chave, e.key) == 'certo') return e.value;
    }
    return null;
  }

  // ---------------------------------------------------------------- categorias
  /// Lê os emojis escolhidos pela pessoa (iconeCategoria passa a usá-los em todas as telas).
  Future<void> carregarIcones() async {
    final l = await db.rawQuery("SELECT nome, icone FROM categorias WHERE icone IS NOT NULL AND icone != ''");
    iconesEscolhidos
      ..clear()
      ..addAll({for (final r in l) r['nome'] as String: r['icone'] as String});
  }

  /// Emoji da categoria ([icone] null ou vazio = volta ao automático pelo nome).
  Future<void> definirIconeCategoria(int id, String? icone) async {
    final v = (icone ?? '').trim();
    await db.update('categorias', {'icone': v.isEmpty ? null : v}, where: 'id = ?', whereArgs: [id]);
    await carregarIcones();
  }

  Future<List<Categoria>> categorias([String? tipo]) async {
    final linhas = await db.query('categorias',
        where: tipo == null ? null : 'tipo = ?', whereArgs: tipo == null ? null : [tipo], orderBy: 'nome');
    return [
      for (final l in linhas)
        Categoria(l['id'] as int, l['nome'] as String, l['tipo'] as String, (l['interna'] as int? ?? 0) == 1)
    ];
  }

  /// O programa acha estas categorias pelo nome para fazer as contas (db.py CATEGORIAS_DO_PROGRAMA).
  static const _doPrograma = {
    'Cartão de crédito', 'Transferência entre contas', 'Poupança', 'Provável poupança', 'Outras despesas',
    'Outras receitas', 'PIX', 'Aplicação', 'Resgate'
  };

  void _livreParaMudar(String nome) {
    if (_doPrograma.contains(nome)) {
      throw ArgumentError('"$nome" é usada pelo programa nas contas: não dá para renomear nem apagar.');
    }
  }

  /// "Pet", "PET" e "Pét" são a mesma categoria.
  Future<void> _nomeLivre(String nome, String tipo, [int? ignorar]) async {
    for (final l in await db.query('categorias', columns: ['id', 'nome'], where: 'tipo = ?', whereArgs: [tipo])) {
      if (l['id'] != ignorar && normalizar(l['nome'] as String) == normalizar(nome)) {
        throw ArgumentError('A categoria "${l['nome']}" já existe.');
      }
    }
  }

  /// id da categoria com esse nome, sem ligar para maiúsculas e acentos (null se não há).
  Future<int?> acharCategoria(String nome, String tipo) async => (await db.query('categorias',
          columns: ['id', 'nome'], where: 'tipo = ?', whereArgs: [tipo]))
      .where((l) => normalizar(l['nome'] as String) == normalizar(nome.trim()))
      .firstOrNull?['id'] as int?;

  Future<int> criarCategoria(String nome, String tipo, {String? icone}) async {
    nome = maiuscula(nome.trim());
    if (nome.isEmpty) throw ArgumentError('Informe o nome da categoria.');
    await _nomeLivre(nome, tipo);
    try {
      final id = await db.insert('categorias',
          {'nome': nome, 'tipo': tipo, if ((icone ?? '').trim().isNotEmpty) 'icone': icone!.trim()});
      await carregarIcones();
      return id;
    } on DatabaseException {
      throw ArgumentError('A categoria "$nome" já existe.');
    }
  }

  Future<void> renomearCategoria(int id, String nome) async {
    nome = maiuscula(nome.trim());
    if (nome.isEmpty) throw ArgumentError('Informe o nome da categoria.');
    final antes = await db.query('categorias', columns: ['nome', 'tipo'], where: 'id = ?', whereArgs: [id]);
    if (antes.isNotEmpty && antes.first['nome'] != nome) {
      _livreParaMudar(antes.first['nome'] as String);
      await _nomeLivre(nome, antes.first['tipo'] as String, id);
    }
    try {
      await db.update('categorias', {'nome': nome}, where: 'id = ?', whereArgs: [id]);
    } on DatabaseException {
      throw ArgumentError('A categoria "$nome" já existe.');
    }
    final antigo = antes.isEmpty ? null : antes.first['nome'] as String;
    if (antigo != null && antigo != nome) await _renomearOndeGuardaONome(antigo, nome);
    await carregarIcones();
  }

  /// Contas fixas, contas a pagar e o anotado no calendário guardam o nome da categoria (db.py faz o mesmo).
  Future<void> _renomearOndeGuardaONome(String antigo, String novo) async {
    final fixas = await config('categorias_fixas');
    if (fixas != null && fixas.isNotEmpty) {
      final nomes = (jsonDecode(fixas) as List).cast<String>();
      if (nomes.contains(antigo)) {
        await definirCategoriasFixas({for (final n in nomes) n == antigo ? novo : n});
      }
    }
    await db.update('previstos', {'categoria': novo}, where: 'categoria = ?', whereArgs: [antigo]);
    for (final r in await db.query('config', where: "chave GLOB 'orcmes_*'")) {
      final p = (r['chave'] as String).split('_');
      if (p.sublist(3).join('_') != antigo) continue;
      await db.delete('config', where: 'chave = ?', whereArgs: [r['chave']]);
      await definirConfig('${p.sublist(0, 3).join('_')}_$novo', r['valor'] as String);
    }
    for (final r in await db.query('config', where: "chave GLOB 'pagar_*'")) {
      final conta = jsonDecode(r['valor'] as String) as Map<String, dynamic>;
      if (conta['categoria'] == antigo) {
        await definirConfig(r['chave'] as String, jsonEncode({...conta, 'categoria': novo}));
      }
    }
  }

  Future<void> excluirCategoria(int id) async {
    final atual = await db.query('categorias', columns: ['nome', 'tipo'], where: 'id = ?', whereArgs: [id]);
    if (atual.isNotEmpty) _livreParaMudar(atual.first['nome'] as String);
    final n = (Sqflite.firstIntValue(
                await db.rawQuery('SELECT COUNT(*) FROM lancamentos WHERE categoria_id = ?', [id])) ?? 0) +
        (Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM fatura_itens WHERE categoria_id = ?', [id])) ?? 0);
    if (n > 0) {
      throw ArgumentError('Esta categoria tem ${qtd(n, 'lançamento')}. Mude a categoria deles antes de excluir.');
    }
    final nome = atual.isEmpty ? null : atual.first['nome'] as String;
    if (nome != null && atual.first['tipo'] == 'saida') {
      final contas = await _contasEmAberto(nome);
      if (contas.isNotEmpty) {
        throw ArgumentError('Esta categoria é usada em contas a pagar: ${contas.join(', ')}. '
            'Mude a categoria delas em Contas a pagar antes de excluir.');
      }
    }
    await db.delete('regras', where: 'categoria_id = ?', whereArgs: [id]);
    await db.delete('orcamento', where: 'categoria_id = ?', whereArgs: [id]);
    // os valores de cada mês vão junto, para não voltarem numa categoria nova com o mesmo nome
    for (final r in await db.query('config', where: "chave GLOB 'orcmes_*'")) {
      if (atual.isEmpty || (r['chave'] as String).split('_').sublist(3).join('_') != atual.first['nome']) continue;
      await db.delete('config', where: 'chave = ?', whereArgs: [r['chave']]);
    }
    await db.delete('categorias', where: 'id = ?', whereArgs: [id]);
    // conta já encerrada, anotado no calendário e marca de fixa não guardam o nome que sumiu
    if (nome != null && (await db.query('categorias', where: 'nome = ?', whereArgs: [nome])).isEmpty) {
      await _renomearOndeGuardaONome(nome, '');
      final fixas = await categoriasFixas();
      if (fixas.contains('')) await definirCategoriasFixas({...fixas}..remove(''));
    }
  }

  /// Nomes das contas a pagar dessa categoria que ainda têm algum mês sem pagar (db.py faz o mesmo).
  Future<List<String>> _contasEmAberto(String categoria) async {
    final pagos = {for (final r in await db.query('config', where: "chave GLOB 'pago_*'")) r['chave'] as String};
    final abertas = <String>[];
    for (final r in await db.query('config', where: "chave GLOB 'pagar_*'")) {
      final conta = jsonDecode(r['valor'] as String) as Map<String, dynamic>;
      if (conta['categoria'] != categoria) continue;
      final venc = DateTime.parse(conta['vencimento'] as String);
      final vezes = conta['vezes'] as int?;
      final id = (r['chave'] as String).substring(6);
      bool semPagar(int k) {
        final m = DateTime(venc.year, venc.month + k, 1);
        return !pagos.contains('pago_${id}_${m.year}-${m.month.toString().padLeft(2, '0')}');
      }

      if (vezes == null || Iterable<int>.generate(vezes).any(semPagar)) abertas.add(conta['nome'] as String);
    }
    return abertas..sort();
  }

  // ---------------------------------------------------------------- regras
  Future<List<Regra>> regras() async {
    final linhas = await db.rawQuery('SELECT r.id, r.padrao, r.categoria_id, r.automatica, c.nome FROM regras r '
        'JOIN categorias c ON c.id = r.categoria_id ORDER BY r.padrao');
    return [
      for (final l in linhas)
        Regra(l['id'] as int, _semTipo(l['padrao'] as String), l['categoria_id'] as int, l['nome'] as String,
            l['automatica'] as int? ?? 0)
    ];
  }

  Future<void> criarRegra(String padrao, int categoriaId) async {
    final p = normalizar(padrao).replaceAll(RegExp(r'\d+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (p.replaceAll('*', '').length < 2) throw ArgumentError('Informe uma palavra com pelo menos 2 letras.');
    // a regra escrita pela pessoa troca a antiga do mesmo texto e as aprendidas que ela cobre, como no computador
    await db.delete('regras', where: 'padrao = ?', whereArgs: [p]);
    for (final r in await db.query('regras', where: 'automatica = 1')) {
      if (regraCasa(p, _semTipo(r['padrao'] as String))) await db.delete('regras', where: 'id = ?', whereArgs: [r['id']]);
    }
    await db.insert('regras', {'padrao': p, 'categoria_id': categoriaId, 'automatica': 0});
  }

  /// Recategoriza os lançamentos importados que casam com uma regra escrita pela pessoa. Devolve quantos mudaram.
  Future<int> aplicarRegrasFixas() async {
    final regras = await db.rawQuery('SELECT r.padrao, r.categoria_id, c.tipo FROM regras r '
        'JOIN categorias c ON c.id = r.categoria_id WHERE r.automatica = 0 ORDER BY LENGTH(r.padrao) DESC');
    var mudou = 0;
    for (final l in await db.query('lancamentos', where: "origem IS NOT NULL AND origem != 'manual' AND par_id IS NULL")) {
      final desc = normalizar(l['descricao'] as String);
      for (final r in regras) {
        if (r['tipo'] == l['tipo'] && regraCasa(r['padrao'] as String, desc)) {
          if (r['categoria_id'] != l['categoria_id']) {
            await db.update('lancamentos', {'categoria_id': r['categoria_id']}, where: 'id = ?', whereArgs: [l['id']]);
            mudou++;
          }
          break;
        }
      }
    }
    return mudou;
  }

  /// Nomes de pessoas dos PIX, para escolher quem também é o titular.
  Future<List<String>> pessoasDosPix() async => [
        for (final r in await db.rawQuery(
            'SELECT DISTINCT pessoa FROM lancamentos WHERE pessoa IS NOT NULL AND pessoa != \'\' ORDER BY pessoa'))
          if (r['pessoa'] != desconhecido && r['pessoa'] != poupanca && r['pessoa'] != provavelPoupanca)
            r['pessoa'] as String
      ];

  /// Traz regras de um arquivo (o "Compartilhar" do app, do computador ou preparado para a pessoa):
  /// {"regras": [{padrao, categoria, tipo}], "nomes_internos": [...]}. Cria as categorias que faltam, grava as
  /// regras como escolhas da pessoa e recategoriza o que estava em Outras ou PIX. Igual ao computador.
  /// Devolve (regras, nomes, lançamentos que mudaram de categoria).
  Future<(int, int, int)> importarRegras(Map<String, dynamic> dados) async {
    Future<Map<int, int>> fotografia() async => {
          for (final l in await db.query('lancamentos', columns: ['id', 'categoria_id']))
            l['id'] as int: l['categoria_id'] as int
        };
    final antes = await fotografia();
    var nRegras = 0;
    for (final r in (dados['regras'] as List? ?? const [])) {
      if (r is! Map || r['padrao'] == null || r['categoria'] == null) continue;
      final tipo = r['tipo'] == 'entrada' ? 'entrada' : 'saida';
      final nome = maiuscula((r['categoria'] as String).trim());
      final cid = await acharCategoria(nome, tipo) ?? await criarCategoria(nome, tipo, icone: r['icone'] as String?);
      final p = normalizar(r['padrao'] as String);
      if (p.replaceAll('*', '').length < 2) continue;
      await db.delete('regras', where: 'padrao = ?', whereArgs: [p]);
      await db.insert('regras', {'padrao': p, 'categoria_id': cid, 'automatica': 0});
      nRegras++;
    }
    var nNomes = 0;
    for (final n in (dados['nomes_internos'] as List? ?? const [])) {
      if (n is String && await adicionarNomeInterno(n)) nNomes++;
    }
    final soltas = {
      for (final c in await db.rawQuery(
          "SELECT id FROM categorias WHERE nome IN ('Outras despesas', 'Outras receitas', 'PIX')"))
        c['id'] as int
    };
    final internos = await _internosNorm();
    for (final l in await db.query('lancamentos', where: 'par_id IS NULL')) {
      if (!soltas.contains(l['categoria_id'])) continue;
      final novo = await categoriaPara(l['descricao'] as String, l['tipo'] as String, internos: internos);
      if (novo != l['categoria_id']) {
        await db.update('lancamentos', {'categoria_id': novo}, where: 'id = ?', whereArgs: [l['id']]);
      }
    }
    final depois = await fotografia();
    return (nRegras, nNomes, depois.entries.where((e) => antes[e.key] != e.value).length);
  }

  Future<void> excluirRegra(int id) => db.delete('regras', where: 'id = ?', whereArgs: [id]);

  /// Categoria sugerida pela descrição (null se nenhuma regra casa).
  Future<int?> sugerirCategoria(String descricao, String tipo) async {
    final linhas = await db.rawQuery('SELECT r.padrao, r.categoria_id, r.automatica FROM regras r '
        'JOIN categorias c ON c.id = r.categoria_id WHERE c.tipo = ?', [tipo]);
    // regras aprendidas no computador (automatica = 1) casam como trecho do texto sem números
    final semNumeros = normalizar(descricao.replaceAll(RegExp(r'\d+'), ' '));
    Map<String, Object?>? melhor;
    var tamanho = -1;
    for (final l in linhas) {
      final padrao = _semTipo(l['padrao'] as String);
      final p = padrao.replaceAll('*', '');
      if (p.length <= tamanho) continue;
      final casa = l['automatica'] == 1
          ? semNumeros.contains(p)
          : regraCasa(padrao, normalizar(descricao));
      if (casa) {
        melhor = l;
        tamanho = p.length;
      }
    }
    return melhor?['categoria_id'] as int?;
  }

  /// "Lembrar": a descrição vira regra para a categoria (troca a regra antiga do mesmo texto).
  Future<void> aprenderRegra(String descricao, int categoriaId) async {
    final p = normalizar(descricao.replaceAll(RegExp(r'\d+'), ' '));
    if (p.length < 2) return;
    final tipo = (await db.query('categorias', where: 'id = ?', whereArgs: [categoriaId])).first['tipo'];
    // a compra e o estorno têm a mesma descrição: a do outro tipo fica, e a nova vai como "tipo|descrição"
    await db.rawDelete('DELETE FROM regras WHERE padrao IN (?, ?) AND categoria_id IN '
        '(SELECT id FROM categorias WHERE tipo = ?)', [p, '$tipo|$p', tipo]);
    final outra = await db.query('regras', where: 'padrao = ?', whereArgs: [p]);
    await db.insert('regras', {'padrao': outra.isEmpty ? p : '$tipo|$p', 'categoria_id': categoriaId, 'automatica': 1});
  }

  // ---------------------------------------------------------------- lançamentos que se repetem
  /// Trocas que levaram outros junto e ainda podem ser desfeitas (a tela avisa e limpa).
  final iguaisFeitos = <Iguais>[];

  /// A pessoa trocou a categoria de um item: os outros de mesma descrição (números não contam), no extrato e
  /// nas faturas, vão junto. Só mudam os que estavam na categoria antiga ou em "Outras": o que ela classificou
  /// de outro jeito é exceção e fica. Igual ao mudar_iguais do computador.
  Future<int> mudarIguais(String descricao, String tipo, int de, int para,
      {bool aprender = true, bool simular = false}) async {
    String chave(String d) => normalizar(d.replaceAll(RegExp(r'\d+'), ' '));
    const semNome = {desconhecido, poupanca};
    final padrao = chave(descricao);
    if (de == para || padrao.length < 3 || semNome.contains(classificarForma(descricao).$2)) return 0;
    final antigas = {
      de,
      for (final r in await db.query('categorias', where: "tipo = ? AND nome LIKE 'Outras %'", whereArgs: [tipo]))
        r['id'] as int
    }..remove(para);
    // outros nomes da mesma empresa acompanham (também saem do que o app pôs sozinho: PIX, Provável poupança)
    final linhas = await linhasComNome();
    final mapa = (await nomesParecidos(linhas)).$1;
    final dele = chaveNome(descricao, classificarForma(descricao).$2 ?? '');
    final grupo = mapa[dele] ?? dele;
    final doGrupo = {
      for (final (tabela, id, t, _, chave_, _) in linhas)
        if (t == tipo && grupo.isNotEmpty && mapa[chave_] == grupo) '$tabela:$id'
    };
    final automaticas = {
      ...antigas,
      for (final r in await db.query('categorias',
          where: "tipo = ? AND nome IN ('PIX', ?)", whereArgs: [tipo, provavelPoupanca]))
        r['id'] as int
    }..remove(para);
    final feito = Iguais();
    for (final r in await db.query('lancamentos', where: 'tipo = ?', whereArgs: [tipo])) {
      final cat = r['categoria_id'] as int;
      if (r['par_id'] == null &&
          !semNome.contains(r['pessoa']) &&
          ((antigas.contains(cat) && chave(r['descricao'] as String) == padrao) ||
              (automaticas.contains(cat) && doGrupo.contains('lancamentos:${r['id']}')))) {
        feito.lancamentos.add((r['id'] as int, cat));
      }
    }
    if (tipo == 'saida') {
      for (final r in await db.query('fatura_itens')) {
        final cat = r['categoria_id'] as int;
        if ((antigas.contains(cat) && chave(r['descricao'] as String) == padrao) ||
            (automaticas.contains(cat) && doGrupo.contains('fatura_itens:${r['id']}'))) {
          feito.itens.add((r['id'] as int, cat));
        }
      }
    }
    if (simular) return feito.total; // só contar quantos iriam junto
    for (final (tabela, lista) in [('lancamentos', feito.lancamentos), ('fatura_itens', feito.itens)]) {
      for (final (id, _) in lista) {
        await db.update(tabela, {'categoria_id': para}, where: 'id = ?', whereArgs: [id]);
      }
    }
    if (aprender) {
      feito.padrao = normalizar(descricao.replaceAll(RegExp(r'\d+'), ' '));
      final formas = [feito.padrao, 'saida|${feito.padrao}', 'entrada|${feito.padrao}'];
      feito.regras = [for (final r in await db.query('regras', where: 'padrao IN (?, ?, ?)', whereArgs: formas)) {...r}];
      await aprenderRegra(descricao, para);
    }
    if (feito.total > 0) iguaisFeitos.add(feito);
    return feito.total;
  }

  /// Volta os outros para a categoria de antes (fica só o que a pessoa trocou) e a regra também.
  Future<void> desfazerIguais(List<Iguais> feitos) async {
    for (final f in feitos.reversed) {
      for (final (tabela, lista) in [('lancamentos', f.lancamentos), ('fatura_itens', f.itens)]) {
        for (final (id, cat) in lista) {
          await db.update(tabela, {'categoria_id': cat}, where: 'id = ?', whereArgs: [id]);
        }
      }
      if (f.padrao != null) {
        await db.delete('regras', where: 'padrao IN (?, ?, ?)', whereArgs: [f.padrao, 'saida|${f.padrao}', 'entrada|${f.padrao}']);
        for (final r in f.regras) {
          await db.insert('regras', r);
        }
      }
    }
  }

  // ---------------------------------------------------------------- lançamentos
  /// Lançamentos do mês (ou do ano inteiro, com [anoTodo]). [contaId] e [categoriaId] filtram.
  Future<List<Lancamento>> lancamentos(int ano, int mes,
      {String busca = '', bool anoTodo = false, int? contaId, int? categoriaId}) async {
    final ini = anoTodo ? DateTime(ano, 1, 1) : DateTime(ano, mes, 1);
    final fim = anoTodo ? DateTime(ano + 1, 1, 1) : DateTime(ano, mes + 1, 1);
    final onde = ['l.data >= ?', 'l.data < ?'];
    final args = <Object>[_iso(ini), _iso(fim)];
    if (contaId != null) {
      onde.add('l.conta_id = ?');
      args.add(contaId);
    }
    if (categoriaId != null) {
      onde.add('l.categoria_id = ?');
      args.add(categoriaId);
    }
    final linhas = await db.rawQuery('SELECT l.*, c.nome AS categoria, c.interna, ct.nome AS conta '
        'FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id '
        'LEFT JOIN contas ct ON ct.id = l.conta_id WHERE ${onde.join(' AND ')} '
        'ORDER BY l.data DESC, l.id DESC', args);
    final termo = normalizar(busca);
    return [
      for (final l in linhas)
        if (termo.isEmpty || normalizar('${l['descricao']} ${l['categoria']} ${l['pessoa'] ?? ''}').contains(termo))
          _lanc(l)
    ];
  }

  /// Todos os lançamentos de [ini] (incluído) até [fim] (fora), do mais antigo ao mais novo.
  Future<List<Lancamento>> lancamentosEntre(DateTime ini, DateTime fim, {int? contaId}) async {
    final linhas = await db.rawQuery('SELECT l.*, c.nome AS categoria, c.interna, ct.nome AS conta '
        'FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id '
        'LEFT JOIN contas ct ON ct.id = l.conta_id WHERE l.data >= ? AND l.data < ?'
        '${contaId != null ? ' AND l.conta_id = ?' : ''} ORDER BY l.data, l.id',
        [_iso(ini), _iso(fim), ?contaId]);
    return [for (final l in linhas) _lanc(l)];
  }

  Lancamento _lanc(Map<String, Object?> l) => Lancamento(
      id: l['id'] as int,
      data: DateTime.parse(l['data'] as String),
      descricao: l['descricao'] as String,
      valor: (l['valor'] as num).toDouble(),
      tipo: l['tipo'] as String,
      categoriaId: l['categoria_id'] as int,
      categoria: l['categoria'] as String? ?? '',
      forma: l['forma'] as String?,
      pessoa: l['pessoa'] as String?,
      contaId: l['conta_id'] as int?,
      conta: l['conta'] as String? ?? '',
      parId: l['par_id'] as int?,
      interna: (l['interna'] as int? ?? 0) == 1,
      fixa: l['fixa'] as int?);

  Future<void> salvarLancamento(Lancamento l) async {
    if (l.descricao.trim().isEmpty) throw ArgumentError('Escreva uma descrição.');
    if (!l.valor.isFinite || double.parse(l.valor.toStringAsFixed(2)) <= 0) {
      throw ArgumentError('O valor precisa ser maior que zero.');
    }
    final (forma, pessoa) = classificarForma(l.descricao);
    final dados = <String, Object?>{
      'data': _iso(l.data),
      'descricao': l.descricao.trim(),
      'valor': double.parse(l.valor.toStringAsFixed(2)),
      'tipo': l.tipo,
      'categoria_id': l.categoriaId,
      'forma': l.forma ?? forma,
      'pessoa': (l.pessoa == null || l.pessoa!.trim().isEmpty) ? pessoa : l.pessoa!.trim(),
      if (l.contaId != null) 'conta_id': l.contaId,
      'fixa': l.fixa,
    };
    if (l.id == null) {
      await db.insert('lancamentos', emCentavos('lancamentos', dados));
    } else {
      const colunas = ['data', 'descricao', 'valor', 'tipo', 'origem'];
      final antes = await db.query('lancamentos', columns: colunas, where: 'id = ?', whereArgs: [l.id]);
      await db.update('lancamentos', emCentavos('lancamentos', dados), where: 'id = ?', whereArgs: [l.id]);
      final depois = await db.query('lancamentos', columns: colunas, where: 'id = ?', whereArgs: [l.id]);
      if (antes.isNotEmpty && depois.isNotEmpty) await religar(this, antes.first, depois.first);
    }
  }

  /// Muda a categoria de vários lançamentos de uma vez.
  Future<void> mudarCategoria(List<int> ids, int categoriaId) => db.rawUpdate(
      'UPDATE lancamentos SET categoria_id = ? WHERE id IN (${List.filled(ids.length, '?').join(',')})',
      [categoriaId, ...ids]);

  /// A resposta de "Esse gasto é" para vários de uma vez (null = o app decide).
  Future<void> definirFixa(List<int> ids, int? fixa) =>
      db.update('lancamentos', {'fixa': fixa}, where: 'id IN (${ids.join(',')})');

  Future<void> excluirLancamentos(List<int> ids) async {
    if (ids.isEmpty) return;
    final onde = 'id IN (${List.filled(ids.length, '?').join(',')})';
    final apagados = await db.query('lancamentos',
        columns: ['data', 'descricao', 'valor', 'tipo', 'origem'], where: onde, whereArgs: ids);
    await db.delete('lancamentos', where: onde, whereArgs: ids);
    await soltarPagos(this, apagados);
  }

  Future<void> excluirLancamento(int id) => excluirLancamentos([id]);

  static String _chaveGasto(String banco, String cartao, String vencimento) => 'gasto_fatura_$banco|$cartao|$vencimento';

  /// Faturas em que a soma das compras não bate com o total lido do arquivo (compra em dobro ou faltando).
  Future<List<({int id, String cartao, double total, double soma})>> faturasQueNaoFecham() async {
    final fora = <({int id, String cartao, double total, double soma})>[];
    for (final l in await db.rawQuery('SELECT f.id, f.banco, f.cartao, f.vencimento, '
        'ROUND(COALESCE(SUM(i.valor), 0), 2) AS soma FROM faturas f '
        'LEFT JOIN fatura_itens i ON i.fatura_id = f.id GROUP BY f.id ORDER BY f.vencimento')) {
      final total = double.tryParse(
          await config(_chaveGasto(l['banco'] as String, l['cartao'] as String, l['vencimento'] as String)) ?? '');
      final soma = (l['soma'] as num).toDouble();
      if (total != null && (total - soma).abs() > 0.01) {
        fora.add((id: l['id'] as int, cartao: l['cartao'] as String, total: total, soma: soma));
      }
    }
    return fora;
  }

  /// Resumo do mês. Quando há fatura do cartão vencendo no mês, os itens dela entram no lugar do
  /// pagamento "Cartão de crédito" do extrato (assim o gasto aparece por categoria e não conta duas vezes).
  Future<ResumoMes> resumo(int ano, int mes, {int? contaId}) async {
    final lancs = (await lancamentos(ano, mes, contaId: contaId)).where((l) => !l.interna).toList();
    final itens = contaId != null ? <ItemSalvo>[] : await itensFaturasDoMes(ano, mes);
    final daFatura = contaId != null ? <int>{} : await idsDePagamentoDeFatura();
    var ent = 0.0, sai = 0.0;
    final porCat = <String, double>{};
    void somar(String cat, double v) {
      sai += v;
      porCat[cat] = (porCat[cat] ?? 0) + v;
    }

    final contam = [for (final l in lancs) if (l.tipo == 'entrada' || !daFatura.contains(l.id)) l];
    final estornos = abaterEstornos([
      for (final l in contam) (data: l.data, descricao: l.descricao, valor: l.valor, tipo: l.tipo),
      // as compras da fatura contam no mês dela, como os lançamentos deste mês
      for (final i in itens) (data: DateTime(ano, mes), descricao: i.descricao, valor: i.valor, tipo: 'saida'),
    ]);
    for (final (n, l) in contam.indexed) {
      final valor = estornos[n] ?? l.valor;
      if (l.tipo == 'entrada') {
        ent += valor;
      } else if (valor != 0) {
        somar(l.categoria, valor);
      }
    }
    var cartao = 0.0;
    for (final (n, i) in itens.indexed) {
      final valor = estornos[contam.length + n] ?? i.valor;
      if (valor != 0) somar(i.categoria, valor);
      cartao += valor;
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
  /// Categoria para uma transação importada (igual ao computador): PIX/transferência para o
  /// próprio titular = Transferência entre contas; poupança; regra; senão PIX ou Outras.
  Future<int> categoriaPara(String descricao, String tipo,
      {Set<String>? internos, Map<String, Map<String, int>>? nomes}) async {
    final (forma, pessoa) = classificarForma(descricao);
    internos ??= await _internosNorm();
    Future<int?> porNome(String nome) async {
      final l = await db.query('categorias', where: 'nome = ? AND tipo = ?', whereArgs: [nome, tipo]);
      return l.isEmpty ? null : l.first['id'] as int;
    }

    if (pixComCartao(descricao) ||
        ((forma == 'PIX' || forma == 'Transferência') && pessoa != null && internos.contains(nomeComparavel(pessoa)))) {
      final l = await db.query('categorias', where: 'nome = ? AND tipo = ?', whereArgs: [categoriaInterna, tipo]);
      if (l.isNotEmpty) return l.first['id'] as int;
    }
    if (tipo == 'saida' && (pessoa == poupanca || pessoa == provavelPoupanca)) {
      final id = await porNome(pessoa!);
      if (id != null) return id;
    }
    final r = await sugerirCategoria(descricao, tipo);
    if (r != null) return r;
    final peloTexto = categoriaPeloTexto(descricao, tipo);
    if (peloTexto != null) {
      final id = await porNome(peloTexto);
      if (id != null) return id;
    }
    final parecida = await _categoriaDoNomeParecido(descricao, tipo, nomes);
    if (parecida != null) return parecida;
    if (tipo == 'saida') {
      // nenhuma regra: vê se é empresa conhecida (só quando não há dúvida do setor)
      final emp = (await empresas())?.consultar(descricao);
      if (emp != null && emp.claro) {
        final id = await porNome(emp.categoria);
        if (id != null) return id;
      }
    }
    final id = await porNome(forma == 'PIX' ? 'PIX' : (tipo == 'entrada' ? 'Outras receitas' : 'Outras despesas'));
    if (id != null) return id;
    return (await db.query('categorias', where: 'tipo = ?', whereArgs: [tipo], limit: 1)).first['id'] as int;
  }

  // ---------------------------------------------------------------- base de empresas
  /// De onde vem a base (os testes trocam).
  Future<BaseEmpresas?> Function() empresas = BaseEmpresas.doApp;

  /// Categoria provável de uma empresa que o app não tem certeza (para mostrar como palpite).
  Future<int?> palpiteEmpresa(String descricao) async {
    final emp = (await empresas())?.consultar(descricao);
    if (emp == null) return null;
    final l = await db.query('categorias', where: "nome = ? AND tipo = 'saida'", whereArgs: [emp.categoria]);
    return l.isEmpty ? null : l.first['id'] as int;
  }

  /// Gastos já lançados em Outras ou PIX que hoje cairiam na categoria de uma empresa conhecida.
  /// Não muda nada: a pessoa confirma e aplicarEmpresas grava.
  Future<List<(Lancamento, Categoria)>> reconhecerEmpresas() async {
    final base = await empresas();
    if (base == null || await config('empresas_dispensado') != null) return const [];
    final cats = {for (final c in await categorias('saida')) c.id: c};
    final achados = <(Lancamento, Categoria)>[];
    final nomes = <String, Map<String, int>>{};
    final sugeridas = <String, int>{}; // descrições repetidas são calculadas uma vez
    for (final c in cats.values.where((c) => c.nome == 'Outras despesas' || c.nome == 'PIX')) {
      final linhas = await db.query('lancamentos', where: "categoria_id = ? AND tipo = 'saida'", whereArgs: [c.id]);
      for (final l in linhas) {
        final desc = l['descricao'] as String;
        final emp = base.consultar(desc);
        if (emp == null || !emp.claro) continue;
        final novo = cats[sugeridas[desc] ??= await categoriaPara(desc, 'saida', nomes: nomes)];
        if (novo == null || novo.id == c.id || novo.nome != emp.categoria) continue; // regra da pessoa manda
        achados.add((
          Lancamento(
              id: l['id'] as int,
              data: DateTime.parse(l['data'] as String),
              descricao: desc,
              valor: (l['valor'] as num).toDouble(),
              tipo: 'saida',
              categoriaId: c.id,
              categoria: c.nome),
          novo
        ));
      }
    }
    achados.sort((a, b) => b.$1.data.compareTo(a.$1.data));
    return achados;
  }

  Future<void> aplicarEmpresas(List<(Lancamento, Categoria)> escolhidos) async {
    for (final (l, c) in escolhidos) {
      await mudarCategoria([l.id!], c.id);
    }
  }

  // ---------------------------------------------------------------- titular (nomes internos)
  Future<List<String>> nomesInternos() async =>
      List<String>.from(jsonDecode(await config('nomes_internos') ?? '[]') as List);

  Future<Set<String>> _internosNorm() async => {for (final n in await nomesInternos()) nomeComparavel(n)};

  /// Acrescenta um nome do titular. Devolve true se era novo.
  Future<bool> adicionarNomeInterno(String nome) async {
    nome = nome.trim();
    final nomes = await nomesInternos();
    if (nome.isEmpty || nomes.map(normalizar).contains(normalizar(nome))) return false;
    await definirConfig('nomes_internos', jsonEncode([...nomes, nome]));
    await aplicarTransferenciasInternas();
    return true;
  }

  Future<void> removerNomeInterno(String nome) async {
    await definirConfig('nomes_internos', jsonEncode([...await nomesInternos()]..remove(nome)));
    await aplicarTransferenciasInternas();
  }

  /// PIX/transferências para os nomes do titular vão para "Transferência entre contas"; os que
  /// deixaram de ser do titular voltam para a categoria sugerida. Devolve quantos mudaram.
  Future<int> aplicarTransferenciasInternas() async {
    final internos = await _internosNorm();
    final catInt = {
      for (final r in await db.query('categorias', where: 'nome = ?', whereArgs: [categoriaInterna])) r['tipo'] as String: r['id'] as int
    };
    var mudou = 0;
    for (final l in await db.rawQuery("SELECT id, descricao, tipo, categoria_id, pessoa FROM lancamentos "
        "WHERE forma IN ('PIX', 'Transferência') AND par_id IS NULL")) {
      final pessoa = l['pessoa'] as String?;
      final tipo = l['tipo'] as String;
      int? novo;
      if (pessoa != null && internos.contains(nomeComparavel(pessoa))) {
        novo = catInt[tipo];
      } else if (catInt.values.contains(l['categoria_id'])) {
        novo = await categoriaPara(l['descricao'] as String, tipo, internos: internos);
      }
      if (novo != null && novo != l['categoria_id']) {
        await db.update('lancamentos', {'categoria_id': novo}, where: 'id = ?', whereArgs: [l['id']]);
        mudou++;
      }
    }
    return mudou;
  }

  // ---------------------------------------------------------------- contas
  /// Categorias de contas fixas que a pessoa escolheu (a mesma configuração do programa do PC).
  Future<Set<String>> categoriasFixas() async {
    final salvo = await config('categorias_fixas');
    return salvo == null || salvo.isEmpty ? fixasPadrao : (jsonDecode(salvo) as List).cast<String>().toSet();
  }

  Future<void> definirCategoriasFixas(Set<String> nomes) =>
      definirConfig('categorias_fixas', jsonEncode(nomes.toList()..sort()));

  Future<List<Conta>> contas() async => [
        for (final l in await db.query('contas', orderBy: 'nome'))
          Conta(
              id: l['id'] as int,
              nome: l['nome'] as String,
              banco: l['banco'] as String,
              numero: l['numero'] as String,
              saldo: (l['saldo'] as num?)?.toDouble(),
              saldoData: l['saldo_data'] == null ? null : DateTime.parse(l['saldo_data'] as String))
      ];

  Future<int> salvarConta(Conta c) async {
    final nome = c.nome.trim();
    if (nome.isEmpty) throw ArgumentError('Dê um nome para a conta.');
    final dados = <String, Object?>{
      'nome': nome,
      'banco': c.banco,
      'numero': c.numero,
      if (c.saldo != null) 'saldo': c.saldo,
      if (c.saldoData != null) 'saldo_data': _iso(c.saldoData!),
    };
    try {
      if (c.id == null) {
        final id = await db.insert('contas', emCentavos('contas', dados));
        if (c.saldo != null && c.saldoData != null) await _guardarSaldo(id, c.saldo!, c.saldoData!, null);
        return id;
      }
      final antes = await db.query('contas', where: 'id = ?', whereArgs: [c.id]);
      await db.update('contas', emCentavos('contas', dados), where: 'id = ?', whereArgs: [c.id]);
      if (c.saldo != null && c.saldoData != null) {
        await _guardarSaldo(c.id!, c.saldo!, c.saldoData!, antes.firstOrNull);
      }
      return c.id!;
    } on DatabaseException {
      throw ArgumentError('Já existe uma conta chamada "$nome".');
    }
  }

  /// Histórico dos saldos da conta, para conferir se os lançamentos fecham com o banco.
  Future<void> _guardarSaldo(int conta, double saldo, DateTime data, Map<String, Object?>? antes) async {
    var guardado = await config(chaveAncoras(conta));
    final s = antes?['saldo'] as num?, d = antes?['saldo_data'] as String?;
    // o saldo que a conta já tinha é o primeiro ponto
    if (guardado == null && s != null && d != null) guardado = guardarSaldo(null, DateTime.parse(d), s.toDouble());
    await definirConfig(chaveAncoras(conta), guardarSaldo(guardado, data, saldo));
  }

  Future<Conferencia?> conferirSaldo(int conta) async => conferir(await config(chaveAncoras(conta)),
      await lancamentosEntre(DateTime(1900), DateTime(2200)), conta);

  /// O app contra os arquivos do extrato de uma conta. Null se a conta ainda não existe.
  Future<ConferenciaExtrato?> conferirExtrato(List<List<Transacao>> arquivos, int? conta) async {
    if (conta == null) return null;
    final importados = {
      for (final l in await db.rawQuery('SELECT id FROM lancamentos WHERE chave IS NOT NULL')) l['id'] as int
    };
    return conferirArquivos(
        arquivos, await lancamentosEntre(DateTime(1900), DateTime(2200)), importados, conta);
  }

  /// A conta que já tem pelo menos metade (e no mínimo 3) dos lançamentos do arquivo, por dia e valor: para
  /// não criar outra conta, e duplicar tudo, quando o arquivo não diz qual é.
  Future<int?> contaComOsMesmos(List<Transacao> ts) async {
    if (ts.isEmpty) return null;
    String chave(DateTime d, double v) => '${_iso(d)}|${v.toStringAsFixed(2)}';
    final porConta = <int, Map<String, int>>{};
    for (final l in await db.rawQuery('SELECT conta_id, data, valor, tipo FROM lancamentos '
        'WHERE conta_id IS NOT NULL AND chave IS NOT NULL')) {
      final v = (l['valor'] as num).toDouble() * (l['tipo'] == 'entrada' ? 1 : -1);
      final m = porConta.putIfAbsent(l['conta_id'] as int, () => {});
      final k = chave(DateTime.parse(l['data'] as String), v);
      m[k] = (m[k] ?? 0) + 1;
    }
    int? melhor;
    var mais = 0;
    for (final e in porConta.entries) {
      final livres = {...e.value};
      var achados = 0;
      for (final t in ts) {
        final k = chave(t.data, t.valor);
        if ((livres[k] ?? 0) > 0) {
          livres[k] = livres[k]! - 1;
          achados++;
        }
      }
      if (achados > mais) (mais, melhor) = (achados, e.key);
    }
    return mais >= 3 && mais * 2 >= ts.length ? melhor : null;
  }

  /// Exclui a conta; os lançamentos dela ficam, só sem conta.
  Future<void> excluirConta(int id) async {
    await db.update('lancamentos', {'conta_id': null}, where: 'conta_id = ?', whereArgs: [id]);
    await db.delete('contas', where: 'id = ?', whereArgs: [id]);
  }

  /// Conta para um extrato: a que tem o mesmo banco e número; senão a única daquele banco.
  Future<int?> contaSugerida(String banco, String numero) async {
    final cs = await contas();
    for (final c in cs) {
      if (numero.isNotEmpty && c.numero == numero && c.banco == banco) return c.id;
    }
    final doBanco = cs.where((c) => c.banco == banco).toList();
    return doBanco.length == 1 ? doBanco.first.id : null;
  }

  /// Entradas e saídas do mês por conta (sem as transferências entre contas).
  Future<Map<String, (double, double)>> porConta(int ano, int mes) async {
    final r = <String, (double, double)>{};
    for (final l in await lancamentos(ano, mes)) {
      if (l.interna) continue;
      final nome = l.conta.isEmpty ? 'Sem conta' : l.conta;
      final (e, s) = r[nome] ?? (0.0, 0.0);
      r[nome] = l.tipo == 'entrada' ? (e + l.valor, s) : (e, s + l.valor);
    }
    return r;
  }

  /// Pares saída/entrada de mesmo valor em contas diferentes, com até [dias] de diferença,
  /// ainda não confirmados nem descartados.
  Future<List<ParTransferencia>> transferenciasEntreContas({int dias = 2}) async {
    final descartados = Set<int>.from(jsonDecode(await config('pares_descartados') ?? '[]') as List);
    final linhas = (await db.rawQuery('SELECT l.*, c.nome AS categoria, c.interna, ct.nome AS conta '
            'FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id JOIN contas ct ON ct.id = l.conta_id '
            'WHERE l.par_id IS NULL ORDER BY l.data'))
        .map(_lanc)
        .where((l) => !descartados.contains(l.id))
        .toList();
    final entradas = linhas.where((l) => l.tipo == 'entrada').toList();
    final usadas = <int>{};
    final pares = <ParTransferencia>[];
    for (final s in linhas.where((l) => l.tipo == 'saida')) {
      for (final e in entradas) {
        if (usadas.contains(e.id) || e.contaId == s.contaId || (e.valor - s.valor).abs() > 0.005) continue;
        if (e.data.difference(s.data).inDays.abs() > dias) continue;
        pares.add(ParTransferencia(s, e));
        usadas.add(e.id!);
        break;
      }
    }
    return pares;
  }

  /// Confirma: as duas metades viram "Transferência entre contas" e saem dos totais.
  Future<void> confirmarTransferencia(ParTransferencia p) async {
    final catInt = {
      for (final r in await db.query('categorias', where: 'nome = ?', whereArgs: [categoriaInterna])) r['tipo'] as String: r['id'] as int
    };
    await db.update('lancamentos', {'par_id': p.entrada.id, 'categoria_id': catInt['saida']},
        where: 'id = ?', whereArgs: [p.saida.id]);
    await db.update('lancamentos', {'par_id': p.saida.id, 'categoria_id': catInt['entrada']},
        where: 'id = ?', whereArgs: [p.entrada.id]);
  }

  Future<void> descartarTransferencia(ParTransferencia p) async {
    final d = List<int>.from(jsonDecode(await config('pares_descartados') ?? '[]') as List)
      ..addAll([p.saida.id!, p.entrada.id!]);
    await definirConfig('pares_descartados', jsonEncode(d));
  }

  /// Desfaz uma transferência confirmada: as duas metades voltam para a categoria sugerida.
  Future<void> desfazerTransferencia(int lancamentoId) async {
    final l = await db.query('lancamentos', where: 'id = ?', whereArgs: [lancamentoId]);
    if (l.isEmpty) return;
    final ids = [lancamentoId, if (l.first['par_id'] != null) l.first['par_id'] as int];
    for (final id in ids) {
      final x = (await db.query('lancamentos', where: 'id = ?', whereArgs: [id])).first;
      final cat = await categoriaPara(x['descricao'] as String, x['tipo'] as String, internos: {});
      await db.update('lancamentos', {'par_id': null, 'categoria_id': cat}, where: 'id = ?', whereArgs: [id]);
    }
    await descartarTransferencia(ParTransferencia(
        Lancamento(id: ids.first, data: DateTime(2000), descricao: '', valor: 1, tipo: 'saida', categoriaId: 0),
        Lancamento(id: ids.last, data: DateTime(2000), descricao: '', valor: 1, tipo: 'entrada', categoriaId: 0)));
  }

  // ---------------------------------------------------------------- compartilhar regras
  /// Regras que a pessoa ensinou e que podem ir para outros usuários: só loja → categoria de gasto.
  /// Ficam de fora entradas, PIX e transferências (nomes de pessoas), nomes do titular, categorias
  /// internas e as regras que já vêm no app. Mesmo formato do computador.
  Future<List<Map<String, String>>> regrasParaCompartilhar() async {
    final jaNoApp = {for (final r in regrasIniciais) normalizar(r[0])};
    const excluirCat = {'PIX', 'Poupança', 'Provável poupança', categoriaInterna, 'Outras despesas'};
    final internos = (await nomesInternos()).map(normalizar).toList();
    final linhas = await db.rawQuery("SELECT r.padrao, c.nome, c.icone FROM regras r JOIN categorias c ON c.id = r.categoria_id "
        "WHERE r.automatica IN (0, 1) AND c.tipo = 'saida' AND c.interna = 0 ORDER BY c.nome, r.padrao");
    final saida = <Map<String, String>>[];
    for (final l in linhas) {
      final padrao = l['padrao'] as String, cat = l['nome'] as String;
      final (forma, pessoa) = classificarForma(padrao);
      if (jaNoApp.contains(padrao) ||
          excluirCat.contains(cat) ||
          padrao.replaceAll(RegExp(r'[* ]'), '').length < 3 ||
          forma == 'PIX' ||
          forma == 'Transferência' ||
          pessoa != null ||
          internos.any((n) => n.isNotEmpty && padrao.contains(n))) {
        continue;
      }
      final icone = l['icone'] as String?;
      saida.add({'padrao': padrao, 'categoria': cat, 'tipo': 'saida', if (icone != null && icone.isNotEmpty) 'icone': icone});
    }
    return saida;
  }

  // ---------------------------------------------------------------- PIX por pessoa
  /// Recebido e enviado por PIX/transferência para cada pessoa, no mês ou no ano.
  /// Fica de fora o que é do próprio titular e a poupança.
  Future<List<(String, double, double)>> pixPorPessoa(int ano, int mes, {bool anoTodo = false}) async {
    final r = <String, (double, double)>{};
    for (final l in await lancamentos(ano, mes, anoTodo: anoTodo)) {
      if (l.interna || (l.forma != 'PIX' && l.forma != 'Transferência')) continue;
      final p = l.pessoa ?? desconhecido;
      if (p == poupanca || p == provavelPoupanca) continue;
      final (rec, env) = r[p] ?? (0.0, 0.0);
      r[p] = l.tipo == 'entrada' ? (rec + l.valor, env) : (rec, env + l.valor);
    }
    final lista = [for (final e in r.entries) (e.key, e.value.$1, e.value.$2)];
    lista.sort((a, b) => (b.$2 + b.$3).compareTo(a.$2 + a.$3));
    return lista;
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

  /// Até a 0.3.5 o leitor de PDF do celular colava palavras de alguns extratos ("DÉBITOAUTOMÁTICO").
  /// Ao importar o mesmo extrato de novo, o lançamento antigo (mesma data, valor e tipo, mesmas letras
  /// sem contar os espaços) ganha o texto certo e a chave nova, e não entra repetido. Se estava em
  /// "Outras", a categoria é sugerida de novo. Devolve quantos foram consertados.
  Future<int> consertarColados(List<Transacao> ts, List<String> chaves) async {
    final nomes = <String, Map<String, int>>{};
    String sem(String s) => s.replaceAll(RegExp(r'\s+'), '');
    var n = 0;
    final usados = <int>{};
    for (var i = 0; i < ts.length; i++) {
      final t = ts[i];
      final desc = t.descricao.trim();
      final l = await db.rawQuery(
          'SELECT l.id, l.descricao, c.nome FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id '
          'WHERE l.data = ? AND l.valor = ? AND l.tipo = ?',
          [_iso(t.data), double.parse(t.valor.abs().toStringAsFixed(2)), t.tipo]);
      for (final x in l) {
        final id = x['id'] as int;
        final antiga = x['descricao'] as String;
        if (usados.contains(id) || antiga == desc || sem(antiga) != sem(desc)) continue;
        final (forma, pessoa) = classificarForma(desc);
        await db.update(
            'lancamentos',
            {
              'descricao': desc,
              'chave': chaves[i],
              'forma': forma,
              'pessoa': pessoa,
              if ((x['nome'] as String).startsWith('Outras')) 'categoria_id': await categoriaPara(desc, t.tipo, nomes: nomes),
            },
            where: 'id = ?',
            whereArgs: [id],
            conflictAlgorithm: ConflictAlgorithm.ignore);
        usados.add(id);
        n++;
        break;
      }
    }
    return n;
  }

  /// Grava os lançamentos importados (os que já existem são pulados). Devolve quantos entraram.
  /// {posição: lançamento feito à mão que parece ser o mesmo}: mesmo tipo e valor, até 3 dias de diferença, sem
  /// conta ou na mesma conta. Cada lançamento à mão casa com uma transação só (a mais perto).
  Future<Map<int, ({int id, DateTime data, String descricao, int categoriaId})>> parecidosManuais(
      List<(int, Transacao)> transacoes, int? contaId, {bool qualquerConta = false}) async {
    final manuais = await db.query('lancamentos', where: "chave IS NULL AND (origem IS NULL OR origem = 'manual')");
    final pares = <(int, int, int, Map<String, Object?>)>[];
    for (final (i, t) in transacoes) {
      for (final m in manuais) {
        final d = DateTime.parse(m['data'] as String);
        final longe = DateTime.utc(t.data.year, t.data.month, t.data.day)
            .difference(DateTime.utc(d.year, d.month, d.day))
            .inDays
            .abs();
        if (m['tipo'] == t.tipo &&
            ((m['valor'] as num).toDouble() - t.valor.abs()).abs() < 0.005 &&
            longe <= 3 &&
            (qualquerConta || m['conta_id'] == null || m['conta_id'] == contaId)) {
          pares.add((longe, i, m['id'] as int, m));
        }
      }
    }
    pares.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : (a.$2 != b.$2 ? a.$2 - b.$2 : a.$3 - b.$3));
    final out = <int, ({int id, DateTime data, String descricao, int categoriaId})>{};
    final usados = <int>{};
    for (final (_, i, id, m) in pares) {
      if (!out.containsKey(i) && usados.add(id)) {
        out[i] = (id: id, data: DateTime.parse(m['data'] as String), descricao: m['descricao'] as String,
            categoriaId: m['categoria_id'] as int);
      }
    }
    return out;
  }

  /// O lançamento feito à mão passa a ser o do extrato, mantendo a categoria e a frequência escolhidas.
  Future<void> juntarManual(int id, Transacao t, String chave, String origem, int? contaId) async {
    final (forma, pessoa) = classificarForma(t.descricao);
    await db.update(
        'lancamentos',
        {
          'data': _iso(t.data),
          'descricao': t.descricao.trim(),
          'chave': chave,
          'origem': origem,
          'conta_id': contaId,
          'forma': forma,
          if (pessoa != null && pessoa.isNotEmpty) 'pessoa': pessoa,
        },
        where: 'id = ?',
        whereArgs: [id]);
  }

  Future<int> importar(List<(Transacao, String chave, int categoriaId)> itens, String origem, {int? contaId}) async {
    var n = 0;
    await db.transaction((tx) async {
      for (final (t, chave, cat) in itens) {
        final id = await tx.insert(
            'lancamentos',
            {
              'data': _iso(t.data),
              'descricao': t.descricao.trim(),
              'valor_centavos': centavos(t.valor.abs()),
              'tipo': t.tipo,
              'categoria_id': cat,
              'chave': chave,
              'origem': origem,
              'forma': classificarForma(t.descricao).$1,
              'pessoa': classificarForma(t.descricao).$2,
              'conta_id': contaId,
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
  Future<void> salvarFatura(Fatura f, List<int> categorias, {List<int> substituir = const []}) async {
    await db.transaction((tx) async {
      for (final velha in substituir) {
        await tx.delete('fatura_itens', where: 'fatura_id = ?', whereArgs: [velha]);
        await tx.delete('faturas', where: 'id = ?', whereArgs: [velha]);
      }
      final onde = 'banco = ? AND cartao = ? AND vencimento = ?';
      final args = [f.banco, f.cartao, _iso(f.vencimento)];
      await tx.rawDelete('DELETE FROM fatura_itens WHERE fatura_id IN (SELECT id FROM faturas WHERE $onde)', args);
      await tx.delete('faturas', where: onde, whereArgs: args);
      final id = await tx.insert('faturas', {
        'banco': f.banco,
        'cartao': f.cartao,
        'vencimento': _iso(f.vencimento),
        'emissao': _iso(f.emissao),
        'total_centavos': centavos(f.totalFatura),
      });
      for (var i = 0; i < f.itens.length; i++) {
        final it = f.itens[i];
        await tx.insert('fatura_itens', {
          'fatura_id': id,
          'data': _iso(it.data),
          'descricao': it.descricao,
          'valor_centavos': centavos(it.valor),
          'parcela': it.parcela,
          'internacional': it.internacional ? 1 : 0,
          'categoria_id': categorias[i],
        });
      }
      // o gasto lido do arquivo, para apontar depois se as compras deixarem de somar isso
      await tx.insert('config', {'chave': _chaveGasto(f.banco, f.cartao, _iso(f.vencimento)), 'valor': '${f.totalLancamentos}'},
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  // ---------------------------------------------------------------- antes de contar em dobro
  Future<List<(FaturaSalva, List<(DateTime, double, String)>)>> _faturasComItens() async => [
        for (final f in await faturas())
          (f, [for (final i in await itensFatura(f.id)) (i.data, i.valor, i.parcela)])
      ];

  /// Faturas guardadas que parecem ser esta mesma, com outro final de cartão ou vencimento. A de mesmo banco,
  /// final e vencimento não entra: essa já é substituída sozinha.
  Future<List<FaturaSalva>> faturasParecidas(Fatura f) async {
    final novos = [for (final i in f.itens) (i.data, i.valor, i.parcela)];
    return [
      for (final (g, itens) in await _faturasComItens())
        if (!(g.banco == f.banco && g.cartao == f.cartao && g.vencimento == f.vencimento) && mesmaFatura(novos, itens)) g
    ];
  }

  /// Pares de faturas guardadas quase iguais, para a pessoa conferir.
  Future<List<(FaturaSalva, FaturaSalva)>> faturasRepetidas() async {
    final ok = (await _listaConfig('faturas_ok')).toSet();
    final todas = await _faturasComItens();
    return [
      for (var i = 0; i < todas.length; i++)
        for (var j = i + 1; j < todas.length; j++)
          if (!(ok.contains('${todas[i].$1.id}') && ok.contains('${todas[j].$1.id}')) &&
              mesmaFatura(todas[i].$2, todas[j].$2))
            (todas[i].$1, todas[j].$1)
    ];
  }

  Future<void> naoSaoFaturasRepetidas(List<int> ids) async {
    final ja = (await _listaConfig('faturas_ok')).toSet()..addAll([for (final i in ids) '$i']);
    await definirConfig('faturas_ok', jsonEncode(ja.toList()));
  }

  /// {posição do item: lançamento anotado à mão que parece ser a mesma compra}.
  Future<Map<int, ({int id, DateTime data, String descricao, int categoriaId})>> anotadosNaFatura(
          List<ItemFatura> itens) =>
      parecidosManuais([
        for (var i = 0; i < itens.length; i++)
          if (itens[i].valor > 0) (i, Transacao(itens[i].data, itens[i].descricao, -itens[i].valor))
      ], null, qualquerConta: true);

  /// O que já veio de um extrato ou fatura com o mesmo valor, até 3 dias de diferença: para avisar antes de
  /// anotar à mão a mesma compra.
  Future<List<({DateTime data, String descricao, double valor, String onde})>> jaLancado(
      DateTime data, double valor, String tipo) async {
    final args = [
      _iso(DateTime(data.year, data.month, data.day - 3)),
      _iso(DateTime(data.year, data.month, data.day + 3)),
      valor.abs()
    ];
    const onde = 'data BETWEEN ? AND ? AND ABS(valor - ?) < 0.005';
    final linhas = [
      for (final r in await db.query('lancamentos',
          where: 'chave IS NOT NULL AND $onde AND tipo = ?', whereArgs: [...args, tipo]))
        (data: DateTime.parse(r['data'] as String), descricao: r['descricao'] as String,
            valor: (r['valor'] as num).toDouble(), onde: 'extrato'),
      if (tipo == 'saida')
        for (final r in await db.query('fatura_itens', where: onde, whereArgs: args))
          (data: DateTime.parse(r['data'] as String), descricao: r['descricao'] as String,
              valor: (r['valor'] as num).toDouble(), onde: 'fatura'),
    ];
    int longe(DateTime d) => d.difference(data).inDays.abs();
    return linhas..sort((a, b) => longe(a.data) - longe(b.data));
  }

  /// A pessoa disse que o anotado não é a conta que se repete: as duas voltam a contar.
  Future<void> separarPrevisto(int id) async {
    final p = (await previstos()).where((p) => p.id == id).firstOrNull;
    if (p != null) await definirConfig(_chaveSeparado(p.data, p.tipo, p.valor, p.descricao), '1');
  }

  String _chaveSeparado(DateTime data, String tipo, double valor, String descricao) =>
      'separado_${_iso(data)}_${tipo}_${valor.toStringAsFixed(2)}_$descricao';

  Future<List<FaturaSalva>> faturas({int? ano, int? mes}) async {
    final where = ano == null ? null : 'vencimento >= ? AND vencimento < ?';
    final args = ano == null ? null : [_iso(DateTime(ano, mes!, 1)), _iso(DateTime(ano, mes + 1, 1))];
    final l = await db.query('faturas',
        columns: ['*', '(SELECT SUM(valor) FROM fatura_itens i WHERE i.fatura_id = faturas.id) AS gasto'],
        where: where, whereArgs: args, orderBy: 'vencimento DESC, banco, cartao');
    return [
      for (final r in l)
        FaturaSalva(r['id'] as int, r['banco'] as String, r['cartao'] as String,
            DateTime.parse(r['vencimento'] as String), (r['total'] as num).toDouble(),
            gasto: (r['gasto'] as num?)?.toDouble() ?? 0, emissao: DateTime.tryParse(r['emissao'] as String? ?? ''))
    ];
  }

  Future<List<ItemSalvo>> itensFatura(int faturaId) => _itens('i.fatura_id = ?', [faturaId]);

  /// Faturas cujas compras entram neste mês (contaEm): as que vencem nele, como no app do banco, e as pagas nele
  /// antes do mês do vencimento.
  Future<List<FaturaSalva>> faturasQueContam(int ano, int mes) async {
    final (todas, datas) = await _faturasEPagamentos();
    return [
      for (final f in todas)
        if (contaEm(f.vencimento, datas[f.id]) case final d when d.year == ano && d.month == mes) f
    ];
  }

  /// Faturas que vencem neste mês mas já contaram num mês anterior: {id: dia do pagamento}.
  Future<Map<int, DateTime>> pagasAntes(int ano, int mes) async {
    final (todas, datas) = await _faturasEPagamentos();
    return {
      for (final f in todas)
        if (f.vencimento.year == ano && f.vencimento.month == mes && contaEm(f.vencimento, datas[f.id]) != f.vencimento)
          f.id: datas[f.id]!
    };
  }

  /// O quadro "Fatura do cartão" do Início: (fatura, quanto foi gasto nela, situação, conta neste mês?). São as que
  /// vencem no mês e as que vencem depois mas foram pagas nele. O valor é o das compras: o boleto pode ser zero.
  Future<List<(FaturaSalva, double, String, bool)>> quadroDaFatura(int ano, int mes) async {
    final (todas, datas) = await _faturasEPagamentos();
    final r = <(FaturaSalva, double, String, bool)>[];
    for (final f in todas) {
      final pago = datas[f.id];
      final conta = contaEm(f.vencimento, pago);
      final vence = f.vencimento.year == ano && f.vencimento.month == mes;
      final contaAqui = conta.year == ano && conta.month == mes;
      if (!vence && !contaAqui) continue;
      final gasto = (await itensFatura(f.id)).fold(0.0, (a, i) => a + i.valor);
      final situacao = '${pago == null ? 'Sem pagamento no extrato' : '✓ Paga em ${dataCurta(pago)}'} · '
          '${contaAqui ? 'conta neste mês' : 'contou em ${meses[conta.month - 1].toLowerCase()}'}';
      r.add((f, gasto, situacao, contaAqui));
    }
    return r..sort((a, b) => a.$1.vencimento.compareTo(b.$1.vencimento));
  }

  /// As faturas importadas como a projeção as recebe: todas, ou só as que vencem em ([ano], [mes]).
  Future<List<FaturaPrevista>> faturasPrevistas([int? ano, int? mes]) async {
    final (todas, pagos, ids) = await _pagamentosNoExtrato();
    if (todas.isEmpty) return const [];
    final casados = casarPagamentos(todas, pagos);
    final datas = _datasDosCasados(casados, pagos);
    final porId = {for (final l in await lancamentosEntre(DateTime(1900), DateTime(2200))) l.id: l};
    final doCartao = <(String, String), List<Lancamento>>{};
    for (final f in todas) {
      doCartao.putIfAbsent((f.banco, f.cartao), () => []).addAll([
        for (final MapEntry(key: n, value: id) in casados.entries)
          if (id == f.id) ?porId[ids[n]]
      ]);
    }
    return [
      for (final f in todas)
        if (ano == null || f.vencimento.year == ano && f.vencimento.month == mes)
          FaturaPrevista('Fatura ${f.nome}', f.vencimento,
              contaEm(f.vencimento, datas[f.id]) != f.vencimento ? 0.0 : f.gasto,
              banco: f.banco, paga: datas.containsKey(f.id), pagamentos: doCartao[(f.banco, f.cartao)]!)
    ];
  }

  /// Faturas cujo pagamento está no extrato deste mês (sem pagamento ainda, as que vencem nele): é daqui que o
  /// lançamento "Cartão de crédito" sai, para não contar em dobro com as compras.
  Future<List<FaturaSalva>> faturasPagas(int ano, int mes) async {
    final (todas, datas) = await _faturasEPagamentos();
    return [
      for (final f in todas)
        if ((datas[f.id] ?? f.vencimento) case final d when d.year == ano && d.month == mes) f
    ];
  }

  Future<(List<FaturaSalva>, Map<int, DateTime>)> _faturasEPagamentos() async {
    final (todas, pagos, _) = await _pagamentosNoExtrato();
    return (todas, _datasDosCasados(casarPagamentos(todas, pagos), pagos));
  }

  /// Os lançamentos que são pagamento de fatura importada, olhando o extrato inteiro (saem das somas).
  Future<Set<int>> idsDePagamentoDeFatura() async {
    final (todas, pagos, ids) = await _pagamentosNoExtrato();
    return {for (final n in casarPagamentos(todas, pagos).keys) ids[n]};
  }

  Future<(List<FaturaSalva>, List<(DateTime, double, String)>, List<int>)> _pagamentosNoExtrato() async {
    final todas = await faturas();
    if (todas.isEmpty) return (todas, <(DateTime, double, String)>[], <int>[]);
    final linhas = await db.rawQuery('SELECT l.id, l.data, l.valor, l.descricao FROM lancamentos l '
        "JOIN categorias c ON c.id = l.categoria_id WHERE l.tipo = 'saida' AND c.nome = 'Cartão de crédito' "
        'AND c.interna = 0 ORDER BY l.data DESC, l.id DESC');
    return (
      todas,
      [
        for (final r in linhas)
          (DateTime.parse(r['data'] as String), (r['valor'] as num).toDouble(), r['descricao'] as String)
      ],
      [for (final r in linhas) r['id'] as int]
    );
  }

  Future<List<ItemSalvo>> itensFaturasDoMes(int ano, int mes) async {
    final ids = [for (final f in await faturasQueContam(ano, mes)) f.id];
    if (ids.isEmpty) return [];
    return _itens('i.fatura_id IN (${List.filled(ids.length, '?').join(',')})', ids);
  }

  Future<List<ItemSalvo>> _itens(String where, List<Object> args) async {
    final l = await db.rawQuery('SELECT i.*, c.nome AS categoria FROM fatura_itens i '
        'JOIN faturas f ON f.id = i.fatura_id JOIN categorias c ON c.id = i.categoria_id WHERE $where '
        'ORDER BY i.data, i.id', args);
    return [
      for (final r in l)
        ItemSalvo(r['id'] as int, DateTime.parse(r['data'] as String), r['descricao'] as String,
            r['parcela'] as String, (r['valor'] as num).toDouble(), r['categoria_id'] as int, r['categoria'] as String,
            exterior: r['internacional'] == 1)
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
      final p = lerParcela(x['parcela'] as String);
      if (p == null) continue;
      final faltam = p.$2 - p.$1;
      if (faltam > 0) r.add((x['descricao'] as String, x['parcela'] as String, (x['valor'] as num).toDouble(), faltam));
    }
    return r;
  }

  /// (parcelas que já terminaram até o mês, parcelas que ainda caem nele), pela última fatura de cada cartão
  /// (calendario.parcelas_do_mes no computador). Null se não há parcela conhecida.
  Future<(double, double)?> parcelasDoMes(int ano, int mes) async {
    final l = await db.rawQuery('SELECT i.parcela, i.valor, f.vencimento FROM fatura_itens i JOIN faturas f '
        'ON f.id = i.fatura_id WHERE i.parcela != \'\' AND f.vencimento = (SELECT MAX(vencimento) FROM faturas '
        'f2 WHERE f2.banco = f.banco AND f2.cartao = f.cartao)');
    var antes = 0.0, restam = 0.0;
    for (final x in l) {
      final p = lerParcela(x['parcela'] as String);
      if (p == null) continue;
      final venc = DateTime.parse(x['vencimento'] as String);
      final k = (ano - venc.year) * 12 + mes - venc.month;
      if (k <= 0) continue;
      final valor = (x['valor'] as num).toDouble();
      antes += valor;
      if (p.$1 + k <= p.$2) restam += valor;
    }
    double r(double v) => (v * 100).round() / 100;
    return antes == 0 ? null : (r(antes - restam), r(restam));
  }

  // ---------------------------------------------------------------- orçamento
  Future<List<LinhaOrcamento>> orcamento(int ano, int mes) async {
    final cats = await categorias('saida');
    final orc = await valoresDoOrcamento(_mesTxt(ano, mes));
    final gasto = (await resumo(ano, mes)).saidasPorCategoria;
    return [for (final c in cats) LinhaOrcamento(c, orc[c.id], gasto[c.nome] ?? 0)];
  }

  static String _mesTxt(int ano, int mes) => '$ano-${'$mes'.padLeft(2, '0')}';

  Future<Map<int, double>> _orcamentoBase() async =>
      {for (final r in await db.query('orcamento')) r['categoria_id'] as int: (r['valor'] as num).toDouble()};

  /// Mudanças por mês (orcamento.py): orcmes_AAAA-MM_d_Nome = deste mês em diante; _s_ = só neste mês.
  Future<Map<String, Map<(String, String), double>>> _mudancasDoOrcamento() async {
    final r = <String, Map<(String, String), double>>{};
    for (final l in await db.query('config', where: "chave GLOB 'orcmes_*'")) {
      final p = (l['chave'] as String).split('_');
      (r[p.sublist(3).join('_')] ??= {})[(p[1], p[2])] = double.tryParse(l['valor'] as String) ?? 0;
    }
    return r;
  }

  /// {categoria: valor} que vale no mês "AAAA-MM".
  Future<Map<int, double>> valoresDoOrcamento(String mes) async {
    final valores = await _orcamentoBase();
    final ids = {for (final c in await categorias('saida')) c.nome: c.id};
    for (final e in (await _mudancasDoOrcamento()).entries) {
      final id = ids[e.key];
      if (id == null) continue;
      final desde = [for (final (m, t) in e.value.keys) if (t == 'd' && m.compareTo(mes) <= 0) m]..sort();
      if (desde.isNotEmpty) valores[id] = e.value[(desde.last, 'd')]!;
      final so = e.value[(mes, 's')];
      if (so != null) valores[id] = so;
    }
    return valores..removeWhere((_, v) => v <= 0);
  }

  /// Sem [ano] e [mes], muda o valor de base (todos os meses). Com eles, vale do mês em diante, ou só nele:
  /// os meses anteriores continuam como estavam. Vazio ou 0 retira.
  Future<void> definirOrcamento(int categoriaId, double? valor,
      {int? ano, int? mes, bool soEste = false}) async {
    final v = valor == null || valor <= 0 ? 0.0 : double.parse(valor.toStringAsFixed(2));
    Future<void> base() async {
      if (v == 0) {
        await db.delete('orcamento', where: 'categoria_id = ?', whereArgs: [categoriaId]);
      } else {
        await db.insert('orcamento', {'categoria_id': categoriaId, 'valor_centavos': centavos(v)},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }

    if (ano == null || mes == null) {
      await base();
    } else {
      final quando = _mesTxt(ano, mes);
      // salvar o mesmo valor "em diante" não apaga o que foi combinado para os meses seguintes
      if (!soEste && v == ((await valoresDoOrcamento(quando))[categoriaId] ?? 0)) return;
      final nome = (await db.query('categorias', where: 'id = ?', whereArgs: [categoriaId])).first['nome'] as String;
      final mud = (await _mudancasDoOrcamento())[nome] ?? const {};
      if (mud.isEmpty && !soEste && !(await _orcamentoBase()).containsKey(categoriaId)) {
        await base(); // o primeiro valor da categoria serve para todos os meses
      } else {
        if (!soEste) {
          for (final (m, t) in mud.keys) {
            if ((t == 'd' && m.compareTo(quando) > 0) || (t == 's' && m == quando)) {
              await db.delete('config', where: 'chave = ?', whereArgs: ['orcmes_${m}_${t}_$nome']);
            }
          }
        }
        await definirConfig('orcmes_${quando}_${soEste ? 's' : 'd'}_$nome', '$v');
      }
    }
    await db.insert('orcamento_historico', {'categoria_id': categoriaId, 'valor_centavos': centavos(v)});
  }

  /// Os gastos do mês como o orçamento soma: sem o pagamento da fatura, com as compras dela.
  Future<List<GastoDoMes>> gastosDoMes(int ano, int mes) async {
    final pagos = await idsDePagamentoDeFatura();
    final manuais = {
      for (final r in await db.query('lancamentos', columns: ['id'], where: "origem IS NULL OR origem = 'manual'"))
        r['id'] as int
    };
    final lancs = [for (final l in await lancamentos(ano, mes)) if (!l.interna && !pagos.contains(l.id)) l];
    final estornos = abaterEstornos(
        [for (final l in lancs) (data: l.data, descricao: l.descricao, valor: l.valor, tipo: l.tipo)]);
    return [
      for (final (n, l) in lancs.indexed)
        if (l.tipo == 'saida' && estornos[n] != 0)
          GastoDoMes(l.id!, false, l.data, l.descricao, estornos[n] ?? l.valor, l.categoriaId, l.categoria,
              manuais.contains(l.id) ? 'À mão' : 'Extrato'),
      for (final i in await itensFaturasDoMes(ano, mes))
        GastoDoMes(i.id, true, i.data, i.descricao, i.valor, i.categoriaId, i.categoria, 'Cartão'),
    ];
  }

  Future<List<(DateTime, double)>> historicoOrcamento(int categoriaId) async {
    final l = await db.query('orcamento_historico',
        where: 'categoria_id = ?', whereArgs: [categoriaId], orderBy: 'id DESC', limit: 20);
    return [for (final r in l) (DateTime.parse(r['quando'] as String), (r['valor'] as num).toDouble())];
  }

  /// Todas as alterações do orçamento, da mais nova para a mais antiga, com o valor de antes (0 = sem limite).
  Future<List<({DateTime quando, String categoria, double antes, double depois})>> historicoDoOrcamento() async {
    final l = await db.rawQuery('SELECT h.quando, h.valor, h.categoria_id, c.nome FROM orcamento_historico h '
        'JOIN categorias c ON c.id = h.categoria_id ORDER BY h.id');
    final ultimo = <int, double>{};
    final r = <({DateTime quando, String categoria, double antes, double depois})>[];
    for (final x in l) {
      final id = x['categoria_id'] as int, v = (x['valor'] as num).toDouble();
      r.add((quando: DateTime.parse(x['quando'] as String), categoria: x['nome'] as String, antes: ultimo[id] ?? 0,
          depois: v));
      ultimo[id] = v;
    }
    return r.reversed.toList();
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

  /// Versão 6: entradas e saídas previstas no calendário (dias que ainda não chegaram).
  /// Versão 8: a pessoa pode dizer se um lançamento é conta fixa ou dia a dia.
  static Future<void> _v8(Database db) => db.execute('ALTER TABLE lancamentos ADD COLUMN fixa INTEGER');

  /// Versão 7: aplicação e resgate de CDB fora dos gastos e da renda. Os já importados só mudam se estavam
  /// onde o app os deixa sozinho (Outras, PIX, Provável poupança).
  static Future<void> _v7(Database db) async {
    final ids = <(String?, String), int>{};
    for (final (nome, tipo, fora) in [
      (aplicacao, 'saida', 1),
      (resgate, 'entrada', 1),
      (deposito, 'entrada', 0),
      (deposito, 'saida', 0),
    ]) {
      await db.insert('categorias', {'nome': nome, 'tipo': tipo, 'interna': fora},
          conflictAlgorithm: ConflictAlgorithm.ignore);
      final r = await db.query('categorias', where: 'nome = ? AND tipo = ?', whereArgs: [nome, tipo]);
      if (r.isNotEmpty) ids[(nome, tipo)] = r.first['id'] as int;
    }
    final soltos = await db.rawQuery('SELECT l.id, l.descricao, l.tipo FROM lancamentos l '
        'JOIN categorias c ON c.id = l.categoria_id WHERE l.par_id IS NULL AND c.nome IN '
        "('Outras despesas', 'Outras receitas', 'PIX', 'Provável poupança')");
    for (final l in soltos) {
      final tipo = l['tipo'] as String;
      final id = ids[(categoriaPeloTexto(l['descricao'] as String, tipo), tipo)];
      if (id != null) await db.update('lancamentos', {'categoria_id': id}, where: 'id = ?', whereArgs: [l['id']]);
    }
  }

  Future<bool> investimentosNosTotais() async {
    final r = await db.query('categorias', where: "nome = ? AND tipo = 'saida'", whereArgs: [aplicacao]);
    return r.isNotEmpty && (r.first['interna'] as int? ?? 0) == 0;
  }

  Future<void> definirInvestimentosNosTotais(bool contar) => db.rawUpdate(
      'UPDATE categorias SET interna = ? WHERE nome IN (?, ?)', [contar ? 0 : 1, aplicacao, resgate]);

  /// (aplicado no mês, resgatado no mês, aplicado menos resgatado em tudo). null se nunca houve.
  Future<(double, double, double)?> resumoInvestimentos(int ano, int mes) async {
    final r = await db.rawQuery('SELECT l.data, l.valor, c.nome FROM lancamentos l '
        'JOIN categorias c ON c.id = l.categoria_id WHERE c.nome IN (?, ?)', [aplicacao, resgate]);
    if (r.isEmpty) return null;
    var apl = 0.0, res = 0.0, liquido = 0.0;
    for (final l in r) {
      final v = (l['valor'] as num).toDouble(), d = DateTime.parse(l['data'] as String);
      final saiu = l['nome'] == aplicacao;
      liquido += saiu ? v : -v;
      if (d.year == ano && d.month == mes) saiu ? apl += v : res += v;
    }
    return (apl, res, double.parse(liquido.toStringAsFixed(2)));
  }

  static Future<void> _v6(Database db) async {
    await db.execute('CREATE TABLE IF NOT EXISTS previstos (id INTEGER PRIMARY KEY, data TEXT NOT NULL, '
        "descricao TEXT NOT NULL, valor REAL NOT NULL, tipo TEXT NOT NULL, categoria TEXT NOT NULL DEFAULT '', "
        'conta_id INTEGER)');
  }

  /// Versão 5: emoji escolhido pela pessoa para cada categoria (vazio = o app escolhe pelo nome).
  static Future<void> _v5(Database db) async {
    final cols = await db.rawQuery('PRAGMA table_info(categorias)');
    if (!cols.any((c) => c['name'] == 'icone')) await db.execute('ALTER TABLE categorias ADD COLUMN icone TEXT');
  }

  /// Versão 4: metas somam as transferências para a poupança (como no computador), com a parte de cada meta.
  static Future<void> _v4(Database db) async {
    await db.execute('ALTER TABLE metas ADD COLUMN usar_poupanca INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE metas ADD COLUMN parte REAL NOT NULL DEFAULT 100');
    await db.execute('ALTER TABLE metas ADD COLUMN criada TEXT');
  }

  // ---------------------------------------------------------------- metas
  Future<List<Meta>> metas() async {
    final l = await db.query('metas', orderBy: 'id');
    final r = <Meta>[];
    for (final m in l) {
      final usar = (m['usar_poupanca'] as int? ?? 0) == 1;
      final criada = (m['criada'] as String?)?.isNotEmpty == true ? DateTime.parse(m['criada'] as String) : null;
      final parte = (m['parte'] as num? ?? 100).toDouble();
      var daPoupanca = 0.0;
      if (usar) {
        final s = await db.rawQuery(
            "SELECT COALESCE(SUM(CASE WHEN l.tipo = 'saida' AND c.nome IN ('Poupança', 'Provável poupança') "
            "THEN l.valor END), 0) AS guardou, COALESCE(SUM(CASE WHEN c.nome IN ('Aplicação', 'Resgate') "
            "THEN (CASE WHEN l.tipo = 'entrada' THEN l.valor ELSE -l.valor END) END), 0) AS resgatou "
            "FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id WHERE l.data >= ?",
            [criada == null ? '0000-00-00' : _iso(criada)]);
        // o que se resgatou além do que se aplicou saiu da poupança (insights.poupado no computador)
        final poupado = (s.first['guardou'] as num).toDouble() - max(0.0, (s.first['resgatou'] as num).toDouble());
        daPoupanca = (max(0.0, poupado) * parte).roundToDouble() / 100;
      }
      r.add(Meta(
          id: m['id'] as int,
          nome: m['nome'] as String,
          alvo: (m['alvo'] as num).toDouble(),
          guardado: (m['guardado'] as num).toDouble(),
          prazo: m['prazo'] == null ? null : DateTime.parse(m['prazo'] as String),
          usarPoupanca: usar,
          parte: parte,
          criada: criada,
          daPoupanca: daPoupanca));
    }
    return r;
  }

  /// Transferências para a poupança desde [desde] (para o gráfico da meta).
  Future<List<(DateTime, double)>> transferenciasParaPoupanca(DateTime? desde) async {
    final l = await db.rawQuery(
        "SELECT l.data, l.valor FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id "
        "WHERE l.tipo = 'saida' AND c.nome IN ('Poupança', 'Provável poupança') AND l.data >= ? ORDER BY l.data",
        [desde == null ? '0000-00-00' : _iso(desde)]);
    return [for (final r in l) (DateTime.parse(r['data'] as String), (r['valor'] as num).toDouble())];
  }

  Future<void> salvarMeta(Meta m) async {
    if (m.nome.trim().isEmpty) throw ArgumentError('Dê um nome para a meta.');
    if (m.alvo <= 0) throw ArgumentError('O valor da meta precisa ser maior que zero.');
    // só ao criar ou trocar o nome: repetidas que já existiam continuam podendo ser mexidas
    final outras = await db.query('metas', columns: ['id', 'nome']);
    final mesmoDeAntes = outras.any((r) => r['id'] == m.id && normalizar(r['nome'] as String) == normalizar(m.nome.trim()));
    for (final r in mesmoDeAntes ? const <Map<String, Object?>>[] : outras) {
      if (r['id'] != m.id && normalizar(r['nome'] as String) == normalizar(m.nome.trim())) {
        throw ArgumentError("A meta '${r['nome']}' já existe. Escolha outro nome.");
      }
    }
    final dados = {
      'nome': m.nome.trim(),
      'alvo': m.alvo,
      'guardado': m.guardado,
      'prazo': m.prazo == null ? null : _iso(m.prazo!),
      'usar_poupanca': m.usarPoupanca ? 1 : 0,
      'parte': m.parte.clamp(0, 100).toDouble(),
    };
    if (m.id == null) {
      await db.insert('metas', emCentavos('metas', {...dados, 'criada': _iso(m.criada ?? DateTime.now())}));
    } else {
      await db.update('metas', emCentavos('metas', dados), where: 'id = ?', whereArgs: [m.id]);
    }
  }

  Future<void> excluirMeta(int id) => db.delete('metas', where: 'id = ?', whereArgs: [id]);

  // ---------------------------------------------------------------- calculadora
  Future<List<ItemCalculadora>> calculadora() async {
    final l = await db.query('calculadora', orderBy: 'tipo, dia IS NULL, dia, id');
    return [
      for (final r in l)
        ItemCalculadora(
            id: r['id'] as int,
            tipo: r['tipo'] as String,
            nome: r['nome'] as String,
            valor: (r['valor'] as num).toDouble(),
            dia: r['dia'] as int?,
            grupo: r['grupo'] as String?)
    ];
  }

  Future<void> salvarItemCalculadora(ItemCalculadora i) async {
    if (i.nome.trim().isEmpty) throw ArgumentError('Escreva um nome.');
    if (i.valor <= 0) throw ArgumentError('O valor precisa ser maior que zero.');
    final dados = {'tipo': i.tipo, 'nome': i.nome.trim(), 'valor': i.valor, 'dia': i.dia, 'grupo': i.grupo};
    if (i.id == null) {
      await db.insert('calculadora', emCentavos('calculadora', dados));
    } else {
      await db.update('calculadora', emCentavos('calculadora', dados), where: 'id = ?', whereArgs: [i.id]);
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
        if (l.tipo != 'saida' || l.interna) continue;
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

/// Nome para comparar com os nomes do titular: sem acentos e sem "de/da/do/dos/das/e" (alguns bancos tiram
/// essas palavras do nome no Pix).
String nomeComparavel(String nome) {
  const sem = {'DE', 'DA', 'DO', 'DOS', 'DAS', 'E'};
  return normalizar(nome).split(' ').where((p) => p.isNotEmpty && !sem.contains(p)).join(' ');
}
