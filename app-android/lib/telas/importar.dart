import 'dart:typed_data';
import 'painel.dart';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'comum.dart';
import 'dobro.dart';
import 'como_usar.dart';
import 'contas.dart' show ResultadoConferencia;

import '../cores.dart';

import '../banco.dart';
import '../conferencia.dart';
import '../estado.dart';
import '../faturas.dart';
import '../formas.dart';
import 'tabela.dart';
import '../formato.dart';
import '../importador.dart';
import '../regras.dart';
import '../repetidos.dart' as rp;
import 'categorias.dart' show criarNaHora, criarNaLista, novaCategoria;

/// Escolher o arquivo e o que ele é (extrato ou fatura).
class TelaImportar extends StatelessWidget {
  const TelaImportar({super.key, required this.estado});
  final Estado estado;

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
            aoTocar: () async {
              if (await importarExtratos(context, estado) && context.mounted && Navigator.canPop(context)) {
                Navigator.pop(context);
              }
            }),
        const SizedBox(height: 8),
        _Opcao(
            icone: Icons.credit_card,
            titulo: 'Fatura do cartão',
            texto: 'PDF de qualquer banco ou CSV (Nubank, Inter, C6, XP). Os gastos aparecem por categoria no mês em que a fatura vence (ou no do pagamento, se paga antes), '
                'no lugar do pagamento da fatura.',
            aoTocar: () async {
              if (await importarFatura(context, estado) != null && context.mounted && Navigator.canPop(context)) {
                Navigator.pop(context);
              }
            }),
        const SizedBox(height: 16),
        const Text('Onde baixar: no app do banco, procure "Extrato" › "Exportar" ou "Compartilhar" e escolha OFX '
            '(ou CSV). A fatura do cartão costuma estar em "Cartão" › "Fatura" › "Baixar PDF". '
            'Os arquivos são lidos só aqui no celular.'),
      ])),
    );
  }
}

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
/// Devolve true se a pessoa importou algum.
Future<bool> importarExtratos(BuildContext context, Estado estado) async {
  const extensoes = ['ofx', 'csv', 'txt', 'pdf', 'xlsx', 'xls'];
  final escolhidos = await FilePicker.pickFiles(type: FileType.any);
  if (escolhidos.isEmpty || !context.mounted) return false;
  final bons = [for (final f in escolhidos) if (extensoes.contains(f.name.split('.').last.toLowerCase())) f]
    ..sort((a, b) => a.name.compareTo(b.name));
  if (bons.length < escolhidos.length) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Escolha arquivos ${extensoes.map((e) => e.toUpperCase()).join(', ')}.')));
  }
  var algum = false;
  for (var i = 0; i < bons.length; i++) {
    final bytes = await bons[i].xFile.readAsBytes();
    if (!context.mounted) return algum;
    algum = await abrirExtrato(context, estado, bons[i].name, bytes,
            parte: bons.length > 1 ? 'Arquivo ${i + 1} de ${bons.length}' : null) ||
        algum;
    if (!context.mounted) return algum;
  }
  return algum;
}

/// Devolve o vencimento da fatura importada (null se desistiu).
Future<DateTime?> importarFatura(BuildContext context, Estado estado) async {
  final a = await _escolher(context, ['pdf', 'csv']);
  if (a == null || !context.mounted) return null;
  final sair = await _carregando(context, 'Lendo a fatura…', () => lerFatura(Uint8List.fromList(a.$2), a.$1));
  if (sair == null || !context.mounted) return null;
  final partes = dividirPorCartao(sair);
  final m = ScaffoldMessenger.of(context);
  var ok = false;
  for (final f in partes) {
    if (!context.mounted) return null;
    final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => TelaConferirFatura(banco: estado.banco, fatura: f, parte: partes.length > 1
            ? 'Cartão ${partes.indexOf(f) + 1} de ${partes.length}' : null)));
    ok = ok || r == true;
  }
  if (ok) {
    estado.irPara(sair.vencimento.year, sair.vencimento.month);
    estado.mudou();
    avisarIguais(m, estado.banco, estado.mudou);
  }
  return ok ? sair.vencimento : null;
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
  // o aviso abre por cima de tudo: é desse Navigator que ele sai (no computador as telas têm um próprio)
  final aviso = Navigator.of(context, rootNavigator: true);
  showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(canPop: false, child: _Aguarde(texto)));
  try {
    await Future<void>.delayed(const Duration(milliseconds: 80)); // o aviso aparece antes do trabalho pesado
    final r = await f();
    aviso.pop();
    return r;
  } catch (e) {
    aviso.pop();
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
  if (ext.ignoradas.isNotEmpty && context.mounted) {
    final n = ext.ignoradas.length;
    await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text(n == 1 ? '1 linha ficou de fora' : '$n linhas ficaram de fora'),
              content: Text('Não deu para ler a data ou o valor. Confira no arquivo:\n\n${ext!.ignoradas.take(5).join('\n')}'),
              actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Entendi'))],
            ));
    if (!context.mounted) return false;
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
                  decoration: InputDecoration(
                      labelText: e.value,
                      helperText: e.key == 'descricao'
                          ? 'O texto que diz o que foi o gasto: histórico, lançamento, estabelecimento...'
                          : null,
                      helperMaxLines: 2),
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
  Map<int, ({int id, DateTime data, String descricao, int categoriaId})> _manuais = {}; // parecem já lançados à mão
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
  ConferenciaExtrato? _extrato; // o app contra este arquivo, na conta escolhida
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
    _conta = await widget.banco.contaSugerida(ext.banco, ext.numero) ?? await widget.banco.contaComOsMesmos(ts);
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
    // a mesma compra que já entrou com o nome escrito de outro jeito
    final exatas = {for (var i = 0; i < ts.length; i++) if (_ja.contains(_chaves[i])) i};
    _ja.addAll([for (final i in await rp.jaComOutroNome(widget.banco, ts, _conta, exatas)) _chaves[i]]);
    _manuais = await widget.banco.parecidosManuais(
        [for (var i = 0; i < ts.length; i++) if (!_ja.contains(_chaves[i])) (i, ts[i])], _conta);
    _extrato = await widget.banco.conferirExtrato([ts], _conta);
  }

  /// Dias em que o que foi lido do PDF não fecha com o saldo do banco.
  List<(DateTime, double, double)> get _leitura =>
      leituraNaoFecha(widget.extrato.saldos, widget.extrato.transacoes);

  /// (texto, botão) do resultado da conferência; botão null quando não há o que fazer.
  (String, String?)? get _resultado {
    if (_leitura.isNotEmpty) {
      final (dia, lido, banco) = _leitura.first;
      return (
        '🛑 A leitura não fecha com o saldo do banco em ${qtd(_leitura.length, 'dia')}. Em ${dataCurta(dia)} daria '
            '${brl(lido)} e o banco diz ${brl(banco)}. Não apague nada por esta conferência.',
        null
      );
    }
    final r = _extrato;
    if (r == null) return null;
    final periodo = 'de ${dataCurta(r.de)} a ${dataCurta(r.ate)}';
    if (r.bate) return ('✅ O app bate com o extrato $periodo: nada sobrando e nada faltando.', null);
    if (r.sobram.isEmpty) return ('🔎 Nada sobrando $periodo. Faltam ${r.faltam.length} do extrato no app.', null);
    return ('⚠️ ${qtd(r.sobram.length, 'lançamento')} a mais no app $periodo, que o extrato não tem.', 'Ver e apagar');
  }

  Future<void> _verSobras() async {
    final sobram = _extrato!.sobram;
    var certo = false;
    final apagar = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Row(children: [
            Expanded(child: Text('${sobram.length} a mais no app')),
            const Interrogacao('O app compara o dia e o valor de cada lançamento desta conta com o que o arquivo traz. '
                'O que passa disso está aqui, em geral cópias da mesma compra.'),
          ]),
          content: SizedBox(
            width: 640,
            height: 420,
            child: Column(children: [
              Expanded(
                child: ListView.builder(
                  itemCount: sobram.length,
                  itemBuilder: (_, i) => ListTile(
                    dense: true,
                    title: Text(sobram[i].descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${dataCurta(sobram[i].data)} · ${sobram[i].categoria}'),
                    trailing: Text('${sobram[i].tipo == 'entrada' ? '+' : '−'} ${brl(sobram[i].valor)}'),
                  ),
                ),
              ),
              CheckboxListTile(
                dense: true,
                value: certo,
                onChanged: (v) => set(() => certo = v!),
                title: const Text('Este arquivo é o extrato completo desses dias'),
                subtitle: const Text('Se veio filtrado, o que ficou de fora apareceria aqui como sobra.'),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
            FilledButton(
                onPressed: certo ? () => Navigator.pop(d, true) : null,
                child: Text(sobram.length == 1 ? 'Apagar o que sobra' : 'Apagar os ${sobram.length} que sobram')),
          ],
        ),
      ),
    );
    if (apagar != true) return;
    await widget.banco.excluirLancamentos([for (final l in sobram) l.id!]);
    await _calcularChaves();
    if (mounted) setState(() {});
  }

  String? _nomeDigitado; // "Nome da nova conta", escrito pela pessoa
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
    var escolhida = await abrirPainel<int>(
      context: context,
      isScrollControlled: true,
      builder: (c) => ListaDoPainel(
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
      final nome = _agrupar == 'categoria'
          ? '${_cats[i]}'
          : _agrupar == 'pessoa'
              ? (classificarForma(ts[i].descricao).$2 ?? '')
              : normalizar(ts[i].descricao);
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
        await widget.banco.salvarConta(Conta(nome: (_nomeDigitado ?? '').trim().isEmpty ? _nomeContaNova : _nomeDigitado!.trim(), banco: ext.banco, numero: ext.numero));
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

  String _nomeGrupo(List<int> g) {
    final t = widget.extrato.transacoes[g.first];
    if (_agrupar == 'categoria') {
      return '${_todas[_cats[g.first]]?.icone ?? ''} ${_todas[_cats[g.first]]?.nome ?? ''}';
    }
    if (_agrupar == 'pessoa') return classificarForma(t.descricao).$2 ?? '(sem nome)';
    return t.descricao;
  }

  Widget _botaoCategoria(int i, [List<int> grupo = const []]) {
    final cats = {for (final j in grupo.isEmpty ? [i] : grupo) _cats[j]};
    final c = cats.length == 1 ? _todas[cats.single] : null;
    return InkWell(
      onTap: () => _trocar(i, grupo),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
              child: celula(
                  c == null ? 'Várias categorias' : '${c.icone} ${c.nome}',
                  _outras(i)
                      ? TextStyle(color: Theme.of(context).colorScheme.tertiary, fontWeight: FontWeight.w700)
                      : null)),
          const Icon(Icons.arrow_drop_down, size: 18),
        ]),
      ),
    );
  }

  /// "Ajude a categorizar": os que ficariam em Outras, juntos por descrição, do maior valor ao menor.
  Future<void> _ajudar(List<int> novos) async {
    final ts = widget.extrato.transacoes;
    final g = <(String, String), List<int>>{};
    for (final i in novos.where(_outras)) {
      (g[(normalizar(ts[i].descricao), ts[i].tipo)] ??= []).add(i);
    }
    double total(List<int> l) => l.fold(0, (a, i) => a + ts[i].valor.abs());
    final grupos = g.values.toList()..sort((a, b) => total(b).compareTo(total(a)));
    var pagina = 0;
    await abrirPainel<void>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final t = Theme.of(c).textTheme;
        final comPalpite = grupos.where((x) => _outras(x.first) && _palpite(x.first) != null).toList();
        final paginas = (grupos.length / 5).ceil();
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('🤔 Ajude a categorizar (${grupos.length})', style: t.titleLarge),
            const SizedBox(height: 4),
            Text(
                'Não tenho certeza da categoria destes. Responda os que souber: o app lembra nas próximas '
                'importações. Os sem resposta vão para Outras, e dá para mudar depois.',
                style: t.bodySmall),
            if (comPalpite.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton.tonal(
                    onPressed: () {
                      setState(() {
                        for (final x in comPalpite) {
                          final p = _palpite(x.first)!.id;
                          for (final i in x) {
                            _cats[i] = p;
                            _mudou.add(i);
                          }
                        }
                      });
                      set(() {});
                    },
                    child: Tooltip(
                        message: 'Preenche só os que ainda estão sem resposta. Dá para trocar depois.',
                        child: Text('💡 Usar os ${comPalpite.length} palpite(s)'))),
              ),
            for (final x in grupos.skip(pagina * 5).take(5)) ...[
              const Divider(height: 12),
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    celula(ts[x.first].descricao, const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                        '${x.length > 1 ? '${x.length}× · ' : ''}${brl(total(x))} · '
                        '${ts[x.first].tipo == 'entrada' ? 'entrada' : 'saída'}'
                        '${_outras(x.first) && _palpite(x.first) != null ? ' · 💡 palpite: ${_palpite(x.first)!.nome}' : ''}',
                        style: t.bodySmall),
                  ]),
                ),
                OutlinedButton(
                    onPressed: () async {
                      await _trocar(x.first, x);
                      if (c.mounted) set(() {});
                    },
                    child: Text(_outras(x.first)
                        ? 'Escolher categoria'
                        : '${_todas[_cats[x.first]]?.icone} ${_todas[_cats[x.first]]?.nome}')),
              ]),
            ],
            const SizedBox(height: 8),
            Row(children: [
              if (paginas > 1) ...[
                IconButton(
                    onPressed: pagina > 0 ? () => set(() => pagina--) : null, icon: const Icon(Icons.chevron_left)),
                Text('${pagina + 1} de $paginas'),
                IconButton(
                    onPressed: pagina < paginas - 1 ? () => set(() => pagina++) : null,
                    icon: const Icon(Icons.chevron_right)),
              ],
              const Spacer(),
              FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Pronto')),
            ]),
          ]),
        );
      }),
    );
  }

  /// Os que parecem já lançados à mão: marcado = fica um só.
  Future<void> _verManuais() async {
    final ts = widget.extrato.transacoes;
    await abrirPainel<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('👯 Parecem já lançados à mão', style: Theme.of(c).textTheme.titleLarge),
            Text('Marcado: fica um lançamento só, com a data e o nome do banco e a sua categoria. '
                'Desmarque se forem duas coisas diferentes.', style: Theme.of(c).textTheme.bodySmall),
            for (final e in _manuais.entries)
              CheckboxListTile(
                dense: true,
                value: !_naoJuntar.contains(e.key),
                onChanged: (v) {
                  setState(() => v == true ? _naoJuntar.remove(e.key) : _naoJuntar.add(e.key));
                  set(() {});
                },
                title: celula('${brl(ts[e.key].valor.abs())} · ${ts[e.key].descricao}'),
                subtitle: celula('À mão em ${dataCurta(e.value.data)}: ${e.value.descricao}'),
              ),
            Align(
                alignment: Alignment.centerRight,
                child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Pronto'))),
          ]),
        ),
      ),
    );
  }

  Widget _computador(BuildContext context, List<int> novos, int emOutras) {
    final ts = widget.extrato.transacoes;
    final t = Theme.of(context).textTheme;
    final vao = novos.where((i) => !_fora.contains(i)).length;
    final ordem = [...novos, for (var i = 0; i < ts.length; i++) if (_ja.contains(_chaves[i])) i];
    final apagado = TextStyle(color: Theme.of(context).disabledColor);
    final grupos = _agrupar.isEmpty ? const <List<int>>[] : _grupos(novos);
    String valor(double v) => '${v > 0 ? '+' : '−'} ${brl(v.abs())}';
    TextStyle cor(double v) =>
        TextStyle(fontWeight: FontWeight.w600, color: v > 0 ? corEntrada(context) : corSaida(context));
    final avisos = <Widget>[
      if (_resultado case (final String texto, final botao)) _Chamada(texto, botao, _verSobras),
      if (_titularNovo != null)
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text('👤 $_titularNovo é o titular: transferências para a própria conta não contam.'),
          ),
        ),
      if (emOutras > 0)
        _Chamada('🤔 $emOutras ${emOutras == 1 ? 'ficaria' : 'ficariam'} em "Outras".', 'Ajude a categorizar',
            () => _ajudar(novos)),
      if (_manuais.isNotEmpty)
        _Chamada('👯 ${_manuais.length == 1 ? '1 parece já lançado' : '${_manuais.length} parecem já lançados'} à mão.',
            'Conferir', _verManuais),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(widget.parte ?? 'Conferir o extrato ${widget.extrato.banco}')),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(
                  '${widget.extrato.banco} · ${qtd(ts.length, 'transação', 'transações')} · ${qtd(novos.length, 'nova')}'
                  '${_ja.isEmpty ? '' : ' · ${_ja.length} já importada(s) antes'}'
                  '${_consertados == 0 ? '' : ' · $_consertados texto(s) antigo(s) corrigido(s)'}',
                  style: t.titleMedium),
            ),
            SizedBox(
              width: 320,
              child: DropdownButtonFormField<int?>(
                initialValue: _conta,
                isExpanded: true,
                decoration: const InputDecoration(
                    isDense: true, labelText: 'Conta deste extrato', border: OutlineInputBorder()),
                items: [
                  for (final c in _contas) DropdownMenuItem<int?>(value: c.id, child: Text(c.nome)),
                  DropdownMenuItem<int?>(value: null, child: Text('➕ Nova conta: $_nomeContaNova')),
                ],
                onChanged: (v) async {
                  _conta = v;
                  await _calcularChaves();
                  setState(() {});
                },
              ),
            ),
            const SizedBox(width: 4),
            const Interrogacao('Cada banco (ou cada conta) fica separado. Assim dá para ver os gastos por conta e o '
                'app reconhece as transferências entre as suas próprias contas.'),
            if (_conta == null) ...[
              const SizedBox(width: 12),
              SizedBox(
                width: 220,
                child: TextFormField(
                  initialValue: _nomeDigitado ?? _nomeContaNova,
                  onChanged: (v) => _nomeDigitado = v,
                  decoration: const InputDecoration(
                      isDense: true, labelText: 'Nome da nova conta', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 4),
              const Interrogacao('Ex.: Itaú Leo, Nubank, Conta salário'),
            ],
          ]),
          if (avisos.isNotEmpty) ...[
            const SizedBox(height: 8),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (i, a) in avisos.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: a)],
              ]),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Text('Agrupar por'),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: '', label: Text('Não agrupar')),
                ButtonSegment(value: 'descricao', label: Text('Descrição')),
                ButtonSegment(value: 'pessoa', label: Text('Pessoa / empresa')),
                ButtonSegment(value: 'categoria', label: Text('Categoria')),
              ],
              selected: {_agrupar},
              onSelectionChanged: (v) => setState(() => _agrupar = v.first),
            ),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Switch(value: _lembrar, onChanged: (v) => setState(() => _lembrar = v)),
              const SizedBox(width: 6),
              const Text('Lembrar as categorias que eu trocar'),
            ]),
            FilledButton.icon(
                onPressed: vao == 0 ? null : _importar,
                icon: const Icon(Icons.download_done),
                label: Text('Importar $vao lançamento(s)')),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: _agrupar.isEmpty
                ? TabelaEmPaginas(
                    key: const ValueKey('lista'),
                    titulos: const ['Importar', 'Data', 'Descrição', 'Valor', 'Categoria', 'Tipo', 'Pessoa / empresa'],
                    larguras: const [90, 90, -5, 140, -3, -2, -3],
                    total: ordem.length,
                    chaves: {
                      1: (n) => ts[ordem[n]].data,
                      2: (n) => normalizar(ts[ordem[n]].descricao),
                      3: (n) => ts[ordem[n]].valor,
                      4: (n) => normalizar(_todas[_cats[ordem[n]]]?.nome ?? ''),
                      5: (n) => classificarForma(ts[ordem[n]].descricao).$1,
                      6: (n) => normalizar(classificarForma(ts[ordem[n]].descricao).$2 ?? ''),
                    },
                    linha: (n) {
                      final i = ordem[n];
                      final ja = _ja.contains(_chaves[i]);
                      final (forma, pessoa) = classificarForma(ts[i].descricao);
                      return [
                        Checkbox(
                            value: !ja && !_fora.contains(i),
                            onChanged: ja ? null : (v) => setState(() => v! ? _fora.remove(i) : _fora.add(i))),
                        celula(dataCurta(ts[i].data), ja ? apagado : null),
                        celula(ts[i].descricao, ja ? apagado : null),
                        celula(valor(ts[i].valor), ja ? apagado : cor(ts[i].valor)),
                        ja ? celula('já importado', apagado) : _botaoCategoria(i),
                        celula(forma, ja ? apagado : null),
                        celula(pessoa ?? '', ja ? apagado : null),
                      ];
                    })
                : TabelaEmPaginas(
                    key: ValueKey(_agrupar),
                    titulos: const ['Importar', 'Grupo', 'Qtd.', 'Total', 'Categoria'],
                    larguras: const [90, -6, 80, 160, -3],
                    total: grupos.length,
                    chaves: {
                      1: (n) => normalizar(_nomeGrupo(grupos[n])),
                      2: (n) => grupos[n].length,
                      3: (n) => grupos[n].fold<double>(0, (a, i) => a + ts[i].valor),
                      4: (n) => normalizar(_todas[_cats[grupos[n].first]]?.nome ?? ''),
                    },
                    linha: (n) {
                      final g = grupos[n];
                      final total = g.fold<double>(0, (a, i) => a + ts[i].valor);
                      return [
                        Checkbox(
                            value: !g.every(_fora.contains),
                            onChanged: (v) => setState(() => v! ? _fora.removeAll(g) : _fora.addAll(g))),
                        celula(_nomeGrupo(g)),
                        celula('${g.length}'),
                        celula(valor(total), cor(total)),
                        _botaoCategoria(g.first, g),
                      ];
                    }),
          ),
          Text(
              _agrupar.isEmpty
                  ? 'Trocou a categoria de uma linha? As de mesma descrição mudam junto.'
                  : 'Marcar ou trocar a categoria aqui vale para todos os lançamentos do grupo.',
              style: t.bodySmall),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ts = widget.extrato.transacoes;
    if (!_pronto) return const Scaffold(body: _Aguarde('Separando por categoria…'));
    final novos = [for (var i = 0; i < ts.length; i++) if (!_ja.contains(_chaves[i])) i];
    final emOutras = novos.where(_outras).length;
    if (telaGrande(context)) return _computador(context, novos, emOutras);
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
        if (_resultado case (final String texto, final botao))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: _Chamada(texto, botao, _verSobras),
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
    var r = await abrirPainel<int>(
        context: context,
        isScrollControlled: true,
        builder: (c) => ListaDoPainel(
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
    final dobro = await perguntarDobroDaFatura(context, widget.banco, widget.fatura, _cats, _mudou);
    if (dobro == null || !mounted) return;
    final (substituir, apagar) = dobro;
    final ok = await _carregando(context, 'Importando a fatura…', () => _gravar(substituir, apagar));
    if (ok == true && mounted) Navigator.pop(context, true);
  }

  Future<bool> _gravar(List<int> substituir, List<int> apagar) async {
    final f = widget.fatura;
    for (final i in _mudou) {
      await widget.banco.mudarIguais(f.itens[i].descricao, 'saida', _sugeridas[i], _cats[i]);
    }
    await widget.banco.salvarFatura(f, _cats, substituir: substituir);
    for (final id in apagar) {
      await widget.banco.excluirLancamento(id); // fica só a compra da fatura
    }
    final feitos = <String>{};
    for (final i in _mudou) {
      if (feitos.add(normalizar(f.itens[i].descricao))) await widget.banco.aprenderRegra(f.itens[i].descricao, _cats[i]);
    }
    return true;
  }

  void _tirar(int i) => setState(() {
        widget.fatura.itens.removeAt(i);
        _cats.removeAt(i);
        _sugeridas.removeAt(i);
        _mudou.clear();
        widget.fatura.totalLancamentos = widget.fatura.somaItens;
      });

  /// Corrigir ou acrescentar uma compra da fatura lida pelo leitor geral.
  Future<void> _editarItem([int? i]) async {
    final f = widget.fatura;
    final atual = i == null ? null : f.itens[i];
    var data = atual?.data ?? f.vencimento;
    final desc = TextEditingController(text: atual?.descricao ?? '');
    final parcela = TextEditingController(text: atual?.parcela ?? '');
    final valor = TextEditingController(text: atual == null ? '' : atual.valor.toStringAsFixed(2).replaceAll('.', ','));
    final cartao = TextEditingController(text: atual?.cartao ?? '');
    final salvar = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          scrollable: true,
          title: Text(i == null ? 'Acrescentar compra' : 'Corrigir compra'),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              OutlinedButton.icon(
                  icon: const Icon(Icons.event),
                  label: Text(dataLonga(data)),
                  onPressed: () async {
                    final d = await showDatePicker(
                        context: c, initialDate: data, firstDate: DateTime(2000), lastDate: DateTime(2100));
                    if (d != null) set(() => data = d);
                  }),
              TextField(controller: desc, decoration: const InputDecoration(labelText: 'Descrição')),
              TextField(
                  controller: valor,
                  decoration: const InputDecoration(labelText: 'Valor (R\$)', helperText: 'Compra positiva; estorno ou crédito negativo.')),
              TextField(
                  controller: parcela, decoration: const InputDecoration(labelText: 'Parcela', helperText: 'Ex.: 03/10. Deixe vazio se não é parcelado.')),
              TextField(
                  controller: cartao,
                  decoration: const InputDecoration(
                      labelText: 'Cartão', helperText: 'Final do cartão desta compra. Vazio = o informado acima.')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    var texto = valor.text.replaceAll('R\$', '').replaceAll(' ', '');
    if (texto.contains(',')) texto = texto.replaceAll('.', '').replaceAll(',', '.');
    final v = double.tryParse(texto);
    if (salvar != true || v == null || desc.text.trim().isEmpty || !mounted) return;
    final item = ItemFatura(data, desc.text.trim(), v,
        parcela: parcela.text.trim(), internacional: atual?.internacional ?? false, cartao: cartao.text.trim());
    final cat = i != null && atual!.descricao == item.descricao
        ? _cats[i]
        : await widget.banco.categoriaPara(item.descricao, 'saida');
    if (!mounted) return;
    setState(() {
      if (i == null) {
        f.itens.add(item);
        _cats.add(cat);
        _sugeridas.add(cat);
      } else {
        f.itens[i] = item;
        _cats[i] = cat;
      }
      f.totalLancamentos = f.somaItens;
    });
  }

  Widget _computador(BuildContext context, bool podeSalvar) {
    final f = widget.fatura;
    final t = Theme.of(context).textTheme;
    final cores = Theme.of(context).colorScheme;
    final bate = (f.totalFatura - f.somaItens).abs() < 0.01;
    Widget campo(String rotulo, String valor, int letras, void Function(String) mudar) => SizedBox(
          width: 220,
          child: TextFormField(
              initialValue: valor,
              maxLength: letras,
              onChanged: (v) => mudar(v.trim()),
              decoration: InputDecoration(
                  isDense: true, counterText: '', labelText: rotulo, border: const OutlineInputBorder())),
        );
    return Scaffold(
      appBar: AppBar(title: Text(widget.parte ?? 'Conferir a fatura do cartão')),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (f.generica) ...[
              campo('Banco', f.banco, 30, (v) => f.banco = v.isEmpty ? 'Cartão' : v),
              campo('Final do cartão', f.cartao, 4, (v) => f.cartao = v),
              const Interrogacao('Serve para separar um cartão do outro.'),
            ] else
              Text('${f.banco}${f.cartao.isEmpty ? '' : ' · final ${f.cartao}'}', style: t.titleMedium),
            OutlinedButton.icon(
                icon: const Icon(Icons.edit_calendar),
                label: Text('Vence ${dataLonga(f.vencimento)}'),
                onPressed: () async {
                  final d = await showDatePicker(
                      context: context,
                      initialDate: f.vencimento,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100));
                  if (d != null) setState(() => f.vencimento = d);
                }),
            const Interrogacao(
                'Nos totais, a fatura entra no mês do vencimento (paga num mês anterior, no do pagamento) e é referente ao mês anterior.'),
            Text(
                '${qtd(f.itens.length, 'item', 'itens')} · soma ${brl(f.somaItens)} · total da fatura '
                '${brl(f.totalFatura)} ${bate ? '✅ bate' : '⚠️ não bate (pode ser saldo anterior, juros ou linha faltando)'}'),
          ]),
          if (_existe)
            const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('🔄 Esta fatura já foi importada. Ao salvar, ela é substituída por esta.')),
          for (final a in f.avisos.take(2))
            Card(
                margin: const EdgeInsets.only(top: 6),
                color: cores.errorContainer,
                child: Padding(padding: const EdgeInsets.all(8), child: Text('⚠️ $a'))),
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (f.generica) ...[
              OutlinedButton.icon(
                  onPressed: _editarItem, icon: const Icon(Icons.add), label: const Text('Acrescentar compra')),
              if (f.estranhas.isNotEmpty)
                OutlinedButton(
                    onPressed: () => abrirPainel<void>(
                        context: context,
                        builder: (c) => SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                const Text('Pareciam lançamento e ficaram de fora. Se alguma for compra, use '
                                    '"Acrescentar compra".'),
                                const SizedBox(height: 8),
                                for (final l in f.estranhas) Text(l, style: t.bodySmall),
                              ]),
                            )),
                    child: Text('${f.estranhas.length} linha(s) que ficaram de fora')),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Checkbox(value: _conferi, onChanged: (v) => setState(() => _conferi = v ?? false)),
                const Text('Conferi os itens desta fatura'),
              ]),
            ],
            FilledButton.icon(
                onPressed: podeSalvar ? _salvar : null,
                icon: const Icon(Icons.download_done),
                label: Text(podeSalvar ? 'Importar fatura' : 'Confira os itens primeiro')),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: TabelaEmPaginas(
                titulos: const ['Data', 'Descrição', 'Parcela', 'Valor', 'Categoria', ''],
                larguras: const [90, -5, 90, 130, -3, 96],
                total: f.itens.length,
                chaves: {
                  0: (i) => f.itens[i].data,
                  1: (i) => normalizar(f.itens[i].descricao),
                  2: (i) => f.itens[i].parcela,
                  3: (i) => f.itens[i].valor,
                  4: (i) => normalizar(_todas[_cats[i]]?.nome ?? ''),
                },
                linha: (i) {
                  final it = f.itens[i];
                  final c = _todas[_cats[i]];
                  return [
                    celula(dataCurta(it.data)),
                    celula(it.cartao.isEmpty ? it.descricao : '${it.descricao} (final ${it.cartao})'),
                    celula(it.parcela),
                    celula(brl(it.valor), const TextStyle(fontWeight: FontWeight.w600)),
                    InkWell(
                        onTap: () => _trocar(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Flexible(child: celula('${c?.icone ?? ''} ${c?.nome ?? ''}')),
                            const Icon(Icons.arrow_drop_down, size: 18),
                          ]),
                        )),
                    f.generica
                        ? Row(children: [
                            IconButton(
                                tooltip: 'Corrigir',
                                iconSize: 18,
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => _editarItem(i)),
                            IconButton(
                                tooltip: 'Tirar',
                                iconSize: 18,
                                icon: const Icon(Icons.close),
                                onPressed: () => _tirar(i)),
                          ])
                        : const SizedBox.shrink(),
                  ];
                }),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.fatura;
    final cores = Theme.of(context).colorScheme;
    if (_cats.length != f.itens.length) return const Scaffold(body: _Aguarde('Separando por categoria…'));
    final podeSalvar = !f.generica || _conferi;
    if (telaGrande(context)) return _computador(context, podeSalvar);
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


/// Aviso com um botão, na conferência do computador.
class _Chamada extends StatelessWidget {
  const _Chamada(this.texto, this.botao, this.aoTocar);
  final String texto;
  final String? botao;
  final VoidCallback aoTocar;
  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            Expanded(child: Text(texto)),
            if (botao case final String nome) ...[
              const SizedBox(width: 8),
              FilledButton(onPressed: aoTocar, child: Text(nome)),
            ],
          ]),
        ),
      );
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
