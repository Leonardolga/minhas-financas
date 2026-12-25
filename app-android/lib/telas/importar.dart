import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'comum.dart';
import 'contas.dart' show ResultadoConferencia;

import '../cores.dart';

import '../banco.dart';
import '../estado.dart';
import '../faturas.dart';
import '../formato.dart';
import '../importador.dart';
import '../regras.dart';
import 'categorias.dart' show criarNaHora, criarNaLista, novaCategoria;

/// Escolher o arquivo e o que ele é (extrato ou fatura).
class TelaImportar extends StatelessWidget {
  const TelaImportar({super.key, required this.estado});
  final Estado estado;

  Future<(String, List<int>)?> _escolher(BuildContext context, List<String> extensoes) async {
    final f = await FilePicker.pickFile(type: FileType.any);
    if (f == null) return null;
    final ext = f.name.contains('.') ? f.name.split('.').last.toLowerCase() : '';
    if (!extensoes.contains(ext)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Escolha um arquivo ${extensoes.map((e) => e.toUpperCase()).join(', ')}.')));
      }
      return null;
    }
    return (f.name, await f.xFile.readAsBytes());
  }

  /// Um ou vários extratos (vários meses): abre a conferência de um por vez, do primeiro nome ao último.
  Future<void> _extrato(BuildContext context) async {
    const extensoes = ['ofx', 'csv', 'txt', 'pdf', 'xlsx', 'xls'];
    final escolhidos = await FilePicker.pickFiles(type: FileType.any);
    if (escolhidos.isEmpty || !context.mounted) return;
    final bons = [for (final f in escolhidos) if (extensoes.contains(f.name.split('.').last.toLowerCase())) f]
      ..sort((a, b) => a.name.compareTo(b.name));
    if (bons.length < escolhidos.length) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Escolha arquivos ${extensoes.map((e) => e.toUpperCase()).join(', ')}.')));
    }
    var algum = false;
    for (var i = 0; i < bons.length; i++) {
      final bytes = await bons[i].xFile.readAsBytes();
      if (!context.mounted) return;
      algum = await abrirExtrato(context, estado, bons[i].name, bytes,
              parte: bons.length > 1 ? 'Arquivo ${i + 1} de ${bons.length}' : null) ||
          algum;
      if (!context.mounted) return;
    }
    if (algum) Navigator.pop(context);
  }

  Future<void> _fatura(BuildContext context) async {
    final a = await _escolher(context, ['pdf', 'csv']);
    if (a == null || !context.mounted) return;
    final sair = await _carregando(context, 'Lendo a fatura…', () => lerFatura(Uint8List.fromList(a.$2), a.$1));
    if (sair == null || !context.mounted) return;
    final partes = dividirPorCartao(sair);
    final m = ScaffoldMessenger.of(context);
    var ok = false;
    for (final f in partes) {
      if (!context.mounted) return;
      final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => TelaConferirFatura(banco: estado.banco, fatura: f, parte: partes.length > 1
              ? 'Cartão ${partes.indexOf(f) + 1} de ${partes.length}' : null)));
      ok = ok || r == true;
    }
    if (ok) {
      estado.irPara(sair.vencimento.year, sair.vencimento.month);
      estado.mudou();
      avisarIguais(m, estado.banco, estado.mudou);
      if (context.mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Importar')),
      body: Legivel(child: ListView(padding: const EdgeInsets.all(16), children: [
        _Opcao(
            icone: Icons.account_balance,
            titulo: 'Extrato da conta',
            texto: 'OFX ou CSV de qualquer banco (Inter, C6, Mercado Pago e PicPay são reconhecidos sozinhos), ou PDF do Itaú e do Banco do Brasil. '
                'Dá para escolher vários meses de uma vez. O que já foi importado antes não entra de novo.',
            aoTocar: () => _extrato(context)),
        const SizedBox(height: 8),
        _Opcao(
            icone: Icons.credit_card,
            titulo: 'Fatura do cartão',
            texto: 'PDF de qualquer banco ou CSV (Nubank, Inter, C6, XP). Os gastos aparecem por categoria no mês em que a fatura foi paga, '
                'no lugar do pagamento da fatura.',
            aoTocar: () => _fatura(context)),
        const SizedBox(height: 16),
        const Text('Onde baixar: no app do banco, procure "Extrato" › "Exportar" ou "Compartilhar" e escolha OFX '
            '(ou CSV). A fatura do cartão costuma estar em "Cartão" › "Fatura" › "Baixar PDF". '
            'Os arquivos são lidos só aqui no celular.'),
      ])),
    );
  }
}

/// Aviso que cobre a tela enquanto o app lê, separa ou grava.
class _Aguarde extends StatelessWidget {
  const _Aguarde(this.texto);
  final String texto;
  @override
  Widget build(BuildContext context) => Center(
        child: Card(
          margin: const EdgeInsets.all(32),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(texto, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              const Text('Aguarde, não feche o app.', textAlign: TextAlign.center),
            ]),
          ),
        ),
      );
}

Future<T?> _carregando<T>(BuildContext context, String texto, Future<T> Function() f) async {
  showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(canPop: false, child: _Aguarde(texto)));
  try {
    await Future<void>.delayed(const Duration(milliseconds: 80)); // o aviso aparece antes do trabalho pesado
    final r = await f();
    if (context.mounted) Navigator.pop(context);
    return r;
  } catch (e) {
    if (context.mounted) Navigator.pop(context);
    if (e is PrecisaColunas) rethrow;
    if (context.mounted) {
      await showDialog(
          context: context,
          builder: (c) => AlertDialog(scrollable: true, 
                title: const Text('Não consegui ler o arquivo'),
                content: Text(e is FormatException ? e.message : '$e'),
                actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
              ));
    }
    return null;
  }
}

/// Lê o arquivo e mostra a conferência. Devolve true se a pessoa importou.
Future<bool> abrirExtrato(BuildContext context, Estado estado, String nome, List<int> bytes, {String? parte}) async {
  final dados = Uint8List.fromList(bytes);
  final formatos = await estado.banco.formatosPlanilha();
  if (!context.mounted) return false;
  Extrato? ext;
  try {
    ext = await _carregando(context, 'Lendo o extrato…', () => lerExtrato(nome, dados, formatos));
  } on PrecisaColunas catch (p) {
    if (!context.mounted) return false;
    final mapa = await _ensinarColunas(context, p);
    if (mapa == null) return false;
    await estado.banco.salvarFormatoPlanilha(p.assinatura, mapa);
    if (!context.mounted) return false;
    return abrirExtrato(context, estado, nome, bytes, parte: parte);
  }
  if (ext == null) return false;
  if (ext.transacoes.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Não achei lançamentos neste arquivo.')));
    }
    return false;
  }
  if (!context.mounted) return false;
  final m = ScaffoldMessenger.of(context);
  final ok = await Navigator.of(context)
      .push<bool>(MaterialPageRoute(builder: (_) => TelaConferirExtrato(banco: estado.banco, extrato: ext!, parte: parte)));
  if (ok == true) {
    final ultima = ext.transacoes.map((t) => t.data).reduce((a, b) => a.isAfter(b) ? a : b);
    estado.irPara(ultima.year, ultima.month);
    estado.mudou();
    final sem = (await estado.banco.lancamentos(ultima.year, ultima.month)).where(semCategoria).length;
    if (sem > 0) estado.verSemCategoria();
    avisarIguais(m, estado.banco, estado.mudou);
  }
  return ok == true;
}


Future<Map<String, String>?> _ensinarColunas(BuildContext context, PrecisaColunas p) {
  final mapa = Map<String, String>.from(p.palpite);
  const papeis = {'data': 'Data', 'descricao': 'Descrição', 'valor': 'Valor'};
  return showDialog<Map<String, String>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(scrollable: true, 
        title: const Text('Quais são as colunas?'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Não reconheci esta planilha. Diga uma vez quais colunas são data, descrição e valor; '
                'da próxima vez o app já sabe.'),
            const SizedBox(height: 12),
            for (final e in papeis.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: DropdownButtonFormField<String>(
                  initialValue: p.colunas.contains(mapa[e.key]) ? mapa[e.key] : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: e.value),
                  items: [for (final col in p.colunas) DropdownMenuItem(value: col, child: Text(col))],
                  onChanged: (v) => set(() => mapa[e.key] = v!),
                ),
              ),
            const SizedBox(height: 8),
            Text('Primeiras linhas:', style: Theme.of(c).textTheme.labelLarge),
            for (final l in p.amostra.take(3)) Text(l.join(' | '), style: Theme.of(c).textTheme.bodySmall),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(
            onPressed: ['data', 'descricao', 'valor'].every((k) => (mapa[k] ?? '').isNotEmpty)
                ? () => Navigator.pop(c, {for (final k in ['data', 'descricao', 'valor']) k: mapa[k]!})
                : null,
            child: const Text('Continuar'),
          ),
        ],
      ),
    ),
  );
}

/// Lista o que vai entrar, com a categoria de cada um (dá para trocar e "lembrar").
class TelaConferirExtrato extends StatefulWidget {
  const TelaConferirExtrato({super.key, required this.banco, required this.extrato, this.parte});
  final String? parte; // "Arquivo 2 de 3", quando vieram vários
  final Banco banco;
  final Extrato extrato;
  @override
  State<TelaConferirExtrato> createState() => _TelaConferirExtratoState();
}

class _TelaConferirExtratoState extends State<TelaConferirExtrato> {
  List<String> _chaves = [];
  Set<String> _ja = {};
  Map<int, ({int id, DateTime data, String descricao})> _manuais = {}; // parecem já lançados à mão
  final Set<int> _naoJuntar = {}; // a pessoa disse que são duas coisas diferentes
  int _consertados = 0; // lançamentos antigos com palavras coladas que ganharam o texto certo
  List<int> _cats = [];
  List<int> _sugeridas = []; // como o app sugeriu, antes de a pessoa trocar
  final Set<int> _mudou = {};
  bool _lembrar = true;
  String _agrupar = ''; // '' = lista; 'descricao' ou 'categoria'
  final Set<int> _fora = {}; // grupos desmarcados: não entram
  Map<int, Categoria> _todas = {};
  bool _pronto = false;
  List<Conta> _contas = [];
  int? _conta; // null = criar conta nova para este banco
  String? _titularNovo;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final ext = widget.extrato;
    final ts = ext.transacoes;
    // o nome do titular faz os PIX para as outras contas dele saírem dos totais
    if (ext.titular != null && await widget.banco.adicionarNomeInterno(ext.titular!)) _titularNovo = ext.titular;
    _contas = await widget.banco.contas();
    _conta = await widget.banco.contaSugerida(ext.banco, ext.numero);
    await _calcularChaves();
    final poup = await widget.banco.categorias('saida').then((l) => l.where((c) => c.nome == 'Poupança').firstOrNull);
    final nomes = <String, Map<String, int>>{}; // lidos uma vez para o extrato todo
    _cats = [
      for (final t in ts)
        (ext.ehPoupanca(t) && poup != null) ? poup.id : await widget.banco.categoriaPara(t.descricao, t.tipo, nomes: nomes)
    ];
    _sugeridas = List.of(_cats);
    _todas = {for (final c in await widget.banco.categorias()) c.id: c};
    for (var i = 0; i < ts.length; i++) {
      if (_outras(i) && ts[i].tipo == 'saida') _palpites[i] = await widget.banco.palpiteEmpresa(ts[i].descricao);
    }
    setState(() => _pronto = true);
  }

  /// Chaves para não importar de novo. Vale também a chave sem conta (importações antigas).
  Future<void> _calcularChaves() async {
    final ts = widget.extrato.transacoes;
    _chaves = chavesImportacao(ts, _conta);
    _consertados += await widget.banco.consertarColados(ts, _chaves);
    final semConta = chavesImportacao(ts);
    final ja = await widget.banco.chavesExistentes([..._chaves, ...semConta]);
    _ja = {for (var i = 0; i < ts.length; i++) if (ja.contains(_chaves[i]) || ja.contains(semConta[i])) _chaves[i]};
    _manuais = await widget.banco.parecidosManuais(
        [for (var i = 0; i < ts.length; i++) if (!_ja.contains(_chaves[i])) (i, ts[i])], _conta);
  }

  String get _nomeContaNova {
    final base = widget.extrato.banco;
    var nome = base;
    for (var n = 2; _contas.any((c) => c.nome == nome); n++) {
      nome = '$base $n';
    }
    return nome;
  }

  final _palpites = <int, int?>{}; // empresa parecida na base: só sugestão, a pessoa confirma
  Categoria? _palpite(int i) => _outras(i) ? _todas[_palpites[i]] : null;

  bool _outras(int i) => _todas[_cats[i]]?.nome.startsWith('Outras') ?? false;

  Future<void> _trocar(int i, [List<int> grupo = const []]) async {
    final t = widget.extrato.transacoes[i];
    final opcoes = _todas.values.where((c) => c.tipo == t.tipo).toList()..sort((a, b) => a.nome.compareTo(b.nome));
    final palpite = _palpite(i);
    var escolhida = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .6,
        builder: (c, sc) => ListView(controller: sc, children: [
          ListTile(title: Text(t.descricao, style: const TextStyle(fontWeight: FontWeight.w600))),
          criarNaLista(c),
          if (palpite != null)
            ListTile(
              leading: Text(palpite.icone, style: const TextStyle(fontSize: 22)),
              title: Text('${palpite.nome} (palpite)', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Há empresa com nome parecido neste setor'),
              onTap: () => Navigator.pop(c, palpite.id),
            ),
          for (final o in opcoes)
            ListTile(
              leading: Text(o.icone, style: const TextStyle(fontSize: 22)),
              title: Text(o.nome),
              selected: o.id == _cats[i],
              onTap: () => Navigator.pop(c, o.id),
            ),
        ]),
      ),
    );
    if (escolhida == null || !mounted) return;
    if (escolhida == novaCategoria) {
      escolhida = await criarNaHora(context, widget.banco, t.tipo);
      if (escolhida == null) return;
      final todas = {for (final c in await widget.banco.categorias()) c.id: c};
      if (!mounted) return;
      _todas = todas;
    }
    setState(() {
      // a mesma descrição na lista inteira vai junto
      final alvo = normalizar(t.descricao);
      for (var j = 0; j < _cats.length; j++) {
        final tj = widget.extrato.transacoes[j];
        // num grupo por categoria, muda o grupo inteiro
        if (grupo.contains(j) || (_agrupar != 'categoria' && normalizar(tj.descricao) == alvo && tj.tipo == t.tipo)) {
          _cats[j] = escolhida!;
          _mudou.add(j);
        }
      }
    });
  }

  /// Lançamentos novos juntos por descrição ou categoria, os maiores grupos primeiro.
  List<List<int>> _grupos(List<int> novos) {
    final ts = widget.extrato.transacoes;
    final g = <(String, bool), List<int>>{};
    for (final i in novos) {
      final nome = _agrupar == 'categoria' ? '${_cats[i]}' : normalizar(ts[i].descricao);
      (g[(nome.isEmpty ? ts[i].descricao : nome, ts[i].valor > 0)] ??= []).add(i);
    }
    return g.values.toList()..sort((a, b) => b.length - a.length);
  }

  Widget _grupo(List<int> g) {
    final ts = widget.extrato.transacoes;
    final total = g.fold<double>(0, (s, i) => s + ts[i].valor);
    final cats = {for (final i in g) _cats[i]};
    final categoria = cats.length == 1 ? _todas[cats.single]?.nome ?? '' : 'Várias categorias';
    final dentro = !g.every(_fora.contains);
    return ListTile(
      leading: Checkbox(value: dentro, onChanged: (v) => setState(() => v == true ? _fora.removeAll(g) : _fora.addAll(g))),
      title: Text(_agrupar == 'categoria' ? categoria : ts[g.first].descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
      // o total vai embaixo: com letra grande, ao lado ele espremia o nome
      subtitle: Text.rich(TextSpan(children: [
        TextSpan(
            text: '${total > 0 ? '+' : '−'} ${brl(total.abs())}\n',
            style: TextStyle(fontWeight: FontWeight.w600, color: total > 0 ? corEntrada(context) : null)),
        TextSpan(text: '${qtd(g.length, 'lançamento')}${_agrupar == 'categoria' ? '' : ' · $categoria'}'),
      ])),
      onTap: () => _trocar(g.first, g),
    );
  }

  Future<void> _importar() async {
    final n = await _carregando(context, 'Importando o extrato…', _gravar);
    if (n == null || !mounted) return;
    final c = _contaGravada == null ? null : await widget.banco.conferirSaldo(_contaGravada!);
    if (!mounted) return;
    if (c != null && !c.confere) {
      await showDialog(
          context: context,
          builder: (d) => AlertDialog(
                scrollable: true,
                title: const Text('O saldo não fecha'),
                content: ResultadoConferencia(c),
                actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
              ));
      if (!mounted) return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${n == 1 ? '1 lançamento importado.' : '$n lançamentos importados.'}'
            '${_juntados == 0 ? '' : ' $_juntados já lançado${_juntados == 1 ? '' : 's'} à mão, sem repetir.'}')));
    Navigator.pop(context, true);
  }

  int? _contaGravada;
  int _juntados = 0;

  Future<int> _gravar() async {
    final ext = widget.extrato;
    final ts = ext.transacoes;
    final novos = [for (var i = 0; i < ts.length; i++) if (!_ja.contains(_chaves[i]) && !_fora.contains(i)) i];
    final contaId = _conta ??
        await widget.banco.salvarConta(Conta(nome: _nomeContaNova, banco: ext.banco, numero: ext.numero));
    _contaGravada = contaId;
    final chaves = chavesImportacao(ts, contaId);
    final juntar = [for (final i in novos) if (_manuais.containsKey(i) && !_naoJuntar.contains(i)) i];
    for (final i in juntar) {
      await widget.banco.juntarManual(_manuais[i]!.id, ts[i], chaves[i], ext.banco, contaId);
    }
    _juntados = juntar.length;
    final n = await widget.banco.importar(
        [for (final i in novos) if (!juntar.contains(i)) (ts[i], chaves[i], _cats[i])], ext.banco,
        contaId: contaId);
    if (ext.saldo != null) {
      final c = (await widget.banco.contas()).firstWhere((c) => c.id == contaId);
      if (c.saldoData == null || !ext.saldoData!.isBefore(c.saldoData!)) {
        await widget.banco.salvarConta(Conta(
            id: c.id, nome: c.nome, banco: c.banco, numero: c.numero, saldo: ext.saldo, saldoData: ext.saldoData));
      }
    }
    if (_lembrar) {
      final feitos = <String>{};
      for (final i in _mudou) {
        if (feitos.add(normalizar(ts[i].descricao))) await widget.banco.aprenderRegra(ts[i].descricao, _cats[i]);
      }
    }
    // o que foi trocado vale também para os lançamentos antigos iguais
    // uma escolha por descrição (a mais usada): a exceção de um só não leva os antigos
    final porDescricao = <(String, String), Map<int, List<int>>>{};
    for (final i in _mudou) {
      if (novos.contains(i)) {
        ((porDescricao[(normalizar(ts[i].descricao), ts[i].tipo)] ??= {})[_cats[i]] ??= []).add(i);
      }
    }
    for (final escolhas in porDescricao.values) {
      final i = escolhas.values.reduce((a, b) => b.length > a.length ? b : a).first;
      await widget.banco.mudarIguais(ts[i].descricao, ts[i].tipo, _sugeridas[i], _cats[i], aprender: _lembrar);
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final ts = widget.extrato.transacoes;
    if (!_pronto) return const Scaffold(body: _Aguarde('Separando por categoria…'));
    final novos = [for (var i = 0; i < ts.length; i++) if (!_ja.contains(_chaves[i])) i];
    final emOutras = novos.where(_outras).length;
    return Scaffold(
      appBar: AppBar(title: Text(widget.parte ?? 'Extrato ${widget.extrato.banco}')),
      body: Legivel(child: ListView(padding: const EdgeInsets.only(bottom: 96), children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text('${qtd(ts.length, 'lançamento')} no arquivo · ${qtd(novos.length, 'novo')}'
              '${_ja.isEmpty ? '' : ' · ${_ja.length == 1 ? '1 já importado antes fica' : '${_ja.length} já importados antes ficam'} de fora'}.'
              '${_consertados == 0 ? '' : ' ${_consertados == 1 ? '1 lançamento antigo teve' : '$_consertados lançamentos antigos tiveram'} o texto corrigido.'}'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: DropdownButtonFormField<int?>(
            initialValue: _conta,
            isExpanded: true,
            decoration: const InputDecoration(
                labelText: 'Conta', helperText: 'De qual conta é este extrato', border: OutlineInputBorder()),
            items: [
              for (final c in _contas) DropdownMenuItem<int?>(value: c.id, child: Text(c.nome)),
              DropdownMenuItem<int?>(value: null, child: Text('Nova conta: $_nomeContaNova')),
            ],
            onChanged: (v) async {
              _conta = v;
              await _calcularChaves();
              setState(() {});
            },
          ),
        ),
        if (_titularNovo != null)
          Card(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text('$_titularNovo é o titular'),
              subtitle: const Text('PIX e transferências para outras contas suas não contam como gasto. '
                  'Dá para mudar em Ajustes › Contas.'),
            ),
          ),
        if (emOutras > 0)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('Ajude a categorizar: ${emOutras == 1 ? '1 lançamento ficaria' : '$emOutras lançamentos ficariam'} em "Outras". Toque num deles para '
                  'escolher a categoria; os de mesma descrição mudam juntos.'),
            ),
          ),
        if (_manuais.isNotEmpty)
          Card(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(children: [
              ListTile(
                title: Text('👯 ${_manuais.length == 1 ? '1 parece já lançado' : '${_manuais.length} parecem já lançados'} à mão'),
                subtitle: const Text('Marcado: fica um lançamento só, com a data e o nome do banco e a sua categoria. '
                    'Desmarque se forem duas coisas diferentes.'),
              ),
              for (final e in _manuais.entries)
                CheckboxListTile(
                  value: !_naoJuntar.contains(e.key),
                  onChanged: (v) => setState(() => v == true ? _naoJuntar.remove(e.key) : _naoJuntar.add(e.key)),
                  title: Text('${brl(ts[e.key].valor.abs())} · ${ts[e.key].descricao}',
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text('À mão em ${dataCurta(e.value.data)}: ${e.value.descricao} · '
                      'no banco em ${dataCurta(ts[e.key].data)}'),
                ),
            ]),
          ),
        SwitchListTile(
          value: _lembrar,
          onChanged: (v) => setState(() => _lembrar = v),
          title: const Text('Lembrar as categorias que eu trocar'),
          subtitle: const Text('Viram regras para as próximas importações.'),
        ),
        if (novos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(spacing: 8, children: [
              for (final (valor, nome) in const [('', 'Lista'), ('descricao', 'Por descrição'), ('categoria', 'Por categoria')])
                ChoiceChip(
                    label: Text(nome), selected: _agrupar == valor, onSelected: (_) => setState(() => _agrupar = valor)),
            ]),
          ),
        if (_agrupar.isNotEmpty)
          for (final g in _grupos(novos)) _grupo(g),
        for (final i in _agrupar.isEmpty ? novos : const <int>[])
          ListTile(
            leading: CircleAvatar(child: Text(iconeCategoria(_todas[_cats[i]]?.nome ?? ''))),
            title: Text(ts[i].descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text('${dataCurta(ts[i].data)} · ${_todas[_cats[i]]?.nome ?? ''}'
                '${_palpite(i) == null ? '' : ' · palpite: ${_palpite(i)!.nome}'}'
                '${_fora.contains(i) ? ' · não vai entrar' : ''}',
                style: TextStyle(
                    color: _outras(i) ? Theme.of(context).colorScheme.tertiary : null,
                    fontWeight: _outras(i) ? FontWeight.w600 : null)),
            trailing: Text('${ts[i].valor > 0 ? '+' : '−'} ${brl(ts[i].valor.abs())}',
                style: TextStyle(fontWeight: FontWeight.w600, color: ts[i].valor > 0 ? corEntrada(context) : null)),
            onTap: () => _trocar(i),
          ),
      ])),
      floatingActionButton: novos.every(_fora.contains)
          ? null
          : FloatingActionButton.extended(
              onPressed: _importar,
              icon: const Icon(Icons.download_done),
              label: Text('Importar ${novos.where((i) => !_fora.contains(i)).length}')),
    );
  }
}

/// Conferência da fatura: soma x total, avisos, categoria de cada item.
class TelaConferirFatura extends StatefulWidget {
  const TelaConferirFatura({super.key, required this.banco, required this.fatura, this.parte});
  final Banco banco;
  final Fatura fatura;
  final String? parte;
  @override
  State<TelaConferirFatura> createState() => _TelaConferirFaturaState();
}

class _TelaConferirFaturaState extends State<TelaConferirFatura> {
  List<int> _cats = [];
  Map<int, Categoria> _todas = {};
  List<int> _sugeridas = [];
  bool _conferi = false;
  bool _existe = false;
  final Set<int> _mudou = {};

  @override
  void initState() {
    super.initState();
    () async {
      final f = widget.fatura;
      final nomes = <String, Map<String, int>>{};
      final cats = [for (final i in f.itens) await widget.banco.categoriaPara(i.descricao, 'saida', nomes: nomes)];
      final todas = {for (final c in await widget.banco.categorias('saida')) c.id: c};
      final existe = await widget.banco.faturaExiste(f);
      setState(() {
        _cats = cats;
        _sugeridas = List.of(cats);
        _todas = todas;
        _existe = existe;
      });
    }();
  }

  Future<void> _trocar(int i) async {
    final opcoes = _todas.values.toList()..sort((a, b) => a.nome.compareTo(b.nome));
    var r = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        builder: (c) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: .6,
            builder: (c, sc) => ListView(controller: sc, children: [
                  criarNaLista(c),
                  for (final o in opcoes)
                    ListTile(
                        leading: Text(o.icone, style: const TextStyle(fontSize: 22)),
                        title: Text(o.nome),
                        selected: o.id == _cats[i],
                        onTap: () => Navigator.pop(c, o.id)),
                ])));
    if (r == null || !mounted) return;
    if (r == novaCategoria) {
      r = await criarNaHora(context, widget.banco, 'saida');
      if (r == null) return;
      final todas = {for (final c in await widget.banco.categorias('saida')) c.id: c};
      if (!mounted) return;
      _todas = todas;
    }
    setState(() {
      final alvo = normalizar(widget.fatura.itens[i].descricao);
      for (var j = 0; j < _cats.length; j++) {
        if (normalizar(widget.fatura.itens[j].descricao) == alvo) {
          _cats[j] = r!;
          _mudou.add(j);
        }
      }
    });
  }

  Future<void> _salvar() async {
    final ok = await _carregando(context, 'Importando a fatura…', _gravar);
    if (ok == true && mounted) Navigator.pop(context, true);
  }

  Future<bool> _gravar() async {
    final f = widget.fatura;
    for (final i in _mudou) {
      await widget.banco.mudarIguais(f.itens[i].descricao, 'saida', _sugeridas[i], _cats[i]);
    }
    await widget.banco.salvarFatura(f, _cats);
    final feitos = <String>{};
    for (final i in _mudou) {
      if (feitos.add(normalizar(f.itens[i].descricao))) await widget.banco.aprenderRegra(f.itens[i].descricao, _cats[i]);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.fatura;
    final cores = Theme.of(context).colorScheme;
    if (_cats.length != f.itens.length) return const Scaffold(body: _Aguarde('Separando por categoria…'));
    final podeSalvar = !f.generica || _conferi;
    return Scaffold(
      appBar: AppBar(title: Text(widget.parte ?? 'Fatura do cartão')),
      body: Legivel(child: ListView(padding: const EdgeInsets.only(bottom: 96), children: [
        ListTile(
          title: Text('${f.banco}${f.cartao.isEmpty ? '' : ' · final ${f.cartao}'}',
              style: Theme.of(context).textTheme.titleMedium),
          subtitle: Text('Vence ${dataLonga(f.vencimento)} · ${f.itens.length} itens · soma ${brl(f.somaItens)}'
              '${(f.totalFatura - f.somaItens).abs() >= 0.01 ? ' · boleto ${brl(f.totalFatura)}' : ''}'),
          trailing: IconButton(
            icon: const Icon(Icons.edit_calendar),
            tooltip: 'Mudar o vencimento',
            onPressed: () async {
              final d = await showDatePicker(
                  context: context, initialDate: f.vencimento, firstDate: DateTime(2000), lastDate: DateTime(2100));
              if (d != null) setState(() => f.vencimento = d);
            },
          ),
        ),
        if (_existe)
          const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('Esta fatura já foi importada. Ao salvar, ela é substituída por esta.')),
        for (final a in f.avisos)
          Card(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              color: cores.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(a))),
        if (f.estranhas.isNotEmpty)
          ExpansionTile(
            title: Text('${qtd(f.estranhas.length, 'linha')} com data e valor que não consegui ler'),
            children: [for (final l in f.estranhas) ListTile(dense: true, title: Text(l))],
          ),
        if (f.generica)
          CheckboxListTile(
            value: _conferi,
            onChanged: (v) => setState(() => _conferi = v ?? false),
            title: const Text('Conferi os itens com a fatura'),
            subtitle: const Text('Este banco é lido pelo leitor geral: confira se não faltou nem sobrou nada. '
                'Deslize um item para o lado para tirá-lo.'),
          ),
        for (var i = 0; i < f.itens.length; i++)
          Dismissible(
            key: ObjectKey(f.itens[i]),
            direction: f.generica ? DismissDirection.endToStart : DismissDirection.none,
            background: Container(color: cores.errorContainer),
            onDismissed: (_) => setState(() {
              f.itens.removeAt(i);
              _cats.removeAt(i);
              _sugeridas.removeAt(i);
              _mudou.clear();
              f.totalLancamentos = f.somaItens;
            }),
            child: ListTile(
              leading: CircleAvatar(child: Text(iconeCategoria(_todas[_cats[i]]?.nome ?? ''))),
              title: Text(f.itens[i].descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('${dataCurta(f.itens[i].data)}'
                  '${f.itens[i].parcela.isEmpty ? '' : ' · parcela ${f.itens[i].parcela}'} · ${_todas[_cats[i]]?.nome ?? ''}'),
              trailing: Text(brl(f.itens[i].valor), style: const TextStyle(fontWeight: FontWeight.w600)),
              onTap: () => _trocar(i),
            ),
          ),
      ])),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: podeSalvar ? _salvar : null,
        backgroundColor: podeSalvar ? null : cores.surfaceContainerHighest,
        icon: const Icon(Icons.download_done),
        label: Text(podeSalvar ? 'Importar fatura' : 'Confira os itens primeiro'),
      ),
    );
  }
}


/// Cartão de opção com o ícone ao lado do título (não numa coluna própria, que espremia o texto com letra grande).
class _Opcao extends StatelessWidget {
  const _Opcao({required this.icone, required this.titulo, required this.texto, required this.aoTocar});
  final IconData icone;
  final String titulo;
  final String texto;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: aoTocar,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icone, size: 28, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Text(titulo, style: Theme.of(context).textTheme.titleMedium)),
                const Icon(Icons.chevron_right),
              ]),
              const SizedBox(height: 8),
              Text(texto, style: Theme.of(context).textTheme.bodyMedium),
            ]),
          ),
        ),
      );
}
