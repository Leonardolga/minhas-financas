import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../insights.dart' show frequencias;
import 'categorias.dart' show criarNaHora;
import 'comum.dart';
import 'painel.dart';

/// Dar categoria ao que ficou sem, um grupo (mesma empresa ou pessoa) de cada vez.
class TelaPendentes extends StatefulWidget {
  const TelaPendentes({super.key});
  @override
  State<TelaPendentes> createState() => _TelaPendentesState();
}

class _TelaPendentesState extends State<TelaPendentes> {
  List<GrupoPendente>? _grupos;
  List<Categoria> _cats = [];
  final _pulados = <(String, String)>[];
  (String, String, FeitoPendente)? _ultimo; // (nome, categoria, o que desfazer)
  bool _pix = false, _ocupado = false;
  int? _empresa;
  int? _fixa; // frequência de uma compra sozinha (null = o app decide)
  final _marcas = <int, int>{}; // num grupo, a frequência compra por compra
  List<(int, DateTime, double)> _compras = [];
  int _total = 0; // todos os lançamentos, para a barra de quanto já foi

  GrupoPendente? get _atual {
    final g = _grupos;
    if (g == null || g.isEmpty) return null;
    int ordem(GrupoPendente x) => _pulados.indexOf((x.tipo, x.chave)) + 1;
    return g.reduce((a, b) => ordem(b) < ordem(a) ? b : a);
  }

  Future<void> _carregar(Banco b) async {
    final grupos = await b.pendentes(comPix: _pix);
    _cats = [
      for (final c in await b.categorias())
        if (!c.nome.startsWith('Outras') && c.nome != 'PIX') c
    ]..sort((a, b) => a.nome.compareTo(b.nome));
    _grupos = grupos;
    final n = await b.db.rawQuery(
        'SELECT (SELECT COUNT(*) FROM lancamentos) + (SELECT COUNT(*) FROM fatura_itens) AS n');
    _total = (n.first['n'] as num).toInt();
    _fixa = null;
    _marcas.clear();
    final g = _atual;
    _compras = g == null ? [] : await b.comprasDoGrupo(g);
    _empresa = g == null || g.palpite != null ? null : await b.palpiteEmpresa(g.descricoes.first);
    if (mounted) setState(() => _ocupado = false);
  }

  Future<void> _guardar(Estado e, GrupoPendente g, int categoria) async {
    setState(() => _ocupado = true);
    final feito = await e.banco.categorizarPendente(g, categoria, fixa: _fixa, porId: Map.of(_marcas));
    final nome = (await e.banco.categorias(g.tipo)).firstWhere((c) => c.id == categoria).nome;
    _ultimo = (g.nome, nome, feito);
    e.mudou();
    await _carregar(e.banco);
  }

  Future<void> _desfazer(Estado e, FeitoPendente feito) async {
    setState(() => _ocupado = true);
    await e.banco.desfazerPendente(feito);
    _ultimo = null;
    e.mudou();
    await _carregar(e.banco);
  }

  void _pular(Estado e, GrupoPendente g) {
    setState(() => _ocupado = true);
    _pulados
      ..remove((g.tipo, g.chave))
      ..add((g.tipo, g.chave));
    _carregar(e.banco);
  }

  Future<void> _criar(Estado e, GrupoPendente g) async {
    final id = await criarNaHora(context, e.banco, g.tipo);
    if (id != null) await _guardar(e, g, id);
  }

  void _marcarTodas(int? valor) {
    _marcas.clear();
    if (valor != null) {
      for (final (id, _, _) in _compras) {
        _marcas[id] = valor;
      }
    }
  }

  /// "Alguma dessas compras foge da rotina?": numa janela, para a tela não precisar rolar.
  Future<void> _rotina(GrupoPendente g, String titulo) async {
    var pagina = 0;
    await abrirPainel<void>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        void mudar(VoidCallback f) {
          setState(f);
          set(() {});
        }

        final paginas = (_compras.length / 6).ceil();
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titulo, style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('Marcar todas como:'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (valor, nome) in frequencias)
                ChoiceChip(
                    label: Text(nome),
                    selected: _compras.every((x) => _marcas[x.$1] == valor),
                    onSelected: (_) => mudar(() => _marcarTodas(valor))),
            ]),
            const SizedBox(height: 6),
            Text('Depois mude só as diferentes. A categoria escolhida vale para todas.',
                style: Theme.of(c).textTheme.bodySmall),
            for (final (id, data, valor) in _compras.skip(pagina * 6).take(6))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  SizedBox(width: 200, child: Text('${dataLonga(data)} · ${brl(valor)}')),
                  Expanded(
                    child: DropdownButtonFormField<int?>(
                      key: ValueKey((id, _marcas[id])),
                      initialValue: _marcas[id],
                      isExpanded: true,
                      decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                      items: [for (final (v, nome) in frequencias) DropdownMenuItem<int?>(value: v, child: Text(nome))],
                      onChanged: (v) => mudar(() => v == null ? _marcas.remove(id) : _marcas[id] = v),
                    ),
                  ),
                ]),
              ),
            const SizedBox(height: 10),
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

  /// A tela do computador, com a mesma disposição da página do programa.
  Widget _computador(BuildContext context, Estado e, GrupoPendente? g, Categoria? sugerida) {
    final t = Theme.of(context).textTheme;
    final cores = Theme.of(context).colorScheme;
    final quadro = BoxDecoration(
        border: Border.all(color: cores.outlineVariant), borderRadius: BorderRadius.circular(10));
    final falta = _grupos?.fold<int>(0, (a, x) => a + x.vezes) ?? 0;
    Widget botao(String texto, VoidCallback? aoTocar) => OutlinedButton(
          onPressed: aoTocar,
          style: OutlinedButton.styleFrom(
              backgroundColor: cores.surfaceContainerLow, padding: const EdgeInsets.symmetric(horizontal: 6)),
          child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
    final titulo = g == null
        ? ''
        : (g.tipo == 'entrada' ? 'Alguma dessas entradas é diferente das outras?' : 'Alguma dessas compras foge da rotina?');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1300),
          child: _grupos == null
              ? const Center(child: CircularProgressIndicator())
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Categorizar pendentes', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  Row(children: [
                    SizedBox(
                      width: 40,
                      height: 32,
                      child: FittedBox(
                        child: Switch(
                        value: _pix,
                        onChanged: _ocupado
                            ? null
                            : (v) {
                                setState(() {
                                  _pix = v;
                                  _ocupado = true;
                                });
                                _carregar(e.banco);
                              }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text('Incluir os que estão só como PIX'),
                  ]),
                  if (_ultimo case (final nome, final cat, final feito))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                                color: corOk(context).withValues(alpha: .18), borderRadius: BorderRadius.circular(10)),
                            child: Text('✅ $nome foi para $cat.'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                            onPressed: _ocupado ? null : () => _desfazer(e, feito), child: const Text('↩️ Desfazer')),
                      ]),
                    ),
                  if (g == null)
                    const Expanded(
                        child: Vazio('🎉', 'Tudo categorizado', 'Nenhum lançamento está sem categoria.'))
                  else ...[
                    Text('Faltam ${qtd(falta, 'lançamento')} em ${qtd(_grupos!.length, 'grupo')}'),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                        value: _total == 0 ? 1 : (1 - falta / _total).clamp(0.0, 1.0).toDouble(),
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(4),
                        backgroundColor: cores.surfaceContainerHighest),
                    const SizedBox(height: 10),
                    Flexible(
                      child: Container(
                        decoration: quadro,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text(g.nome,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                          Text.rich(TextSpan(children: [
                            TextSpan(
                                text: g.vezes > 1 ? '${g.vezes} vezes' : '1 vez',
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                            TextSpan(
                                text: ' · ${brl(g.total)} · ${g.tipo == 'entrada' ? 'entrada' : 'saída'} · '
                                    'última em ${dataLonga(g.ultima)}'),
                          ])),
                          Text(g.descricoes.take(3).join(' · '),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                          if (_compras.isNotEmpty && g.vezes == 1) ...[
                            const SizedBox(height: 6),
                            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              Text(g.tipo == 'entrada' ? 'Essa entrada é:' : 'Esse gasto é:',
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              for (final (valor, nome) in frequencias)
                                ChoiceChip(
                                    label: Text(nome),
                                    selected: _fixa == valor,
                                    onSelected: _ocupado ? null : (_) => setState(() => _fixa = valor)),
                            ]),
                          ] else if (_compras.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () => _rotina(g, titulo),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                decoration: quadro,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                child: Row(children: [
                                  const Icon(Icons.chevron_right, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                      child: Text(_marcas.isEmpty
                                          ? titulo
                                          : '$titulo  (${qtd(_marcas.length, 'marcada')})')),
                                ]),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(children: [
                            const Text('Em qual categoria entra?', style: TextStyle(fontWeight: FontWeight.w700)),
                            if (sugerida != null) ...[
                              const SizedBox(width: 16),
                              FilledButton(
                                  onPressed: _ocupado ? null : () => _guardar(e, g, sugerida.id),
                                  child: Text('Sim, é ${sugerida.icone} ${sugerida.nome}')),
                            ],
                          ]),
                          const SizedBox(height: 8),
                          Flexible(
                            child: LayoutBuilder(builder: (context, lim) {
                              final opcoes = _cats.where((c) => c.tipo == g.tipo).toList();
                              // quatro colunas como no programa; mais, só se faltar altura
                              var colunas = 4;
                              while (colunas < 8 && (opcoes.length / colunas).ceil() * 40 > lim.maxHeight) {
                                colunas++;
                              }
                              final linhas = (opcoes.length / colunas).ceil();
                              final altura = linhas == 0 ? 40.0 : (lim.maxHeight / linhas).clamp(30.0, 44.0).toDouble();
                              final largura = (lim.maxWidth - 12 * (colunas - 1)) / colunas;
                              return SingleChildScrollView(
                                child: Wrap(spacing: 12, children: [
                                  for (final c in opcoes)
                                    SizedBox(
                                      width: largura - .1,
                                      height: altura,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 2),
                                        child: botao('${c.icone} ${c.nome}',
                                            _ocupado ? null : () => _guardar(e, g, c.id)),
                                      ),
                                    ),
                                ]),
                              );
                            }),
                          ),
                          const SizedBox(height: 8),
                          Row(children: [
                            Expanded(child: botao('➕ Criar categoria nova', _ocupado ? null : () => _criar(e, g))),
                            const SizedBox(width: 16),
                            Expanded(child: botao('⏭️ Pular este', _ocupado ? null : () => _pular(e, g))),
                          ]),
                        ]),
                      ),
                    ),
                  ],
                ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    if (_grupos == null && !_ocupado) {
      _ocupado = true;
      _carregar(e.banco);
    }
    final tema = Theme.of(context).textTheme;
    final g = _atual;
    final sugerida = g == null ? null : _cats.where((c) => c.id == (g.palpite ?? _empresa) && c.tipo == g.tipo).firstOrNull;
    if (telaGrande(context)) return _computador(context, e, g, sugerida);
    return Scaffold(
      appBar: AppBar(title: const Text('Categorizar')),
      body: Legivel(
        child: _grupos == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                if (_ultimo case (final nome, final cat, final feito)) ...[
                  Text('$nome foi para $cat.'),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.undo),
                      label: const Text('Desfazer'),
                      onPressed: _ocupado
                          ? null
                          : () async {
                              setState(() => _ocupado = true);
                              await e.banco.desfazerPendente(feito);
                              _ultimo = null;
                              e.mudou();
                              await _carregar(e.banco);
                            },
                    ),
                  ),
                ],
                if (g == null)
                  const Vazio('🎉', 'Tudo categorizado', 'Nenhum lançamento está sem categoria.')
                else ...[
                  Text('Faltam ${qtd(_grupos!.fold(0, (a, x) => a + x.vezes), 'lançamento')} em '
                      '${qtd(_grupos!.length, 'grupo')}', style: tema.bodySmall),
                  const SizedBox(height: 8),
                  Text(g.nome, style: tema.titleLarge),
                  Text('${g.vezes > 1 ? '${g.vezes} vezes' : '1 vez'} · ${brl(g.total)} · '
                      '${g.tipo == 'entrada' ? 'entrada' : 'saída'} · última em ${dataLonga(g.ultima)}'),
                  Text(g.descricoes.take(3).join(' · '),
                      maxLines: 3, overflow: TextOverflow.ellipsis, style: tema.bodySmall),
                  const SizedBox(height: 12),
                  if (_compras.isNotEmpty && g.vezes == 1) ...[
                    Text(g.tipo == 'entrada' ? 'Essa entrada é:' : 'Esse gasto é:', style: tema.titleMedium),
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      for (final (valor, nome) in frequencias)
                        ChoiceChip(
                          label: Text(nome),
                          selected: _fixa == valor,
                          onSelected: _ocupado ? null : (_) => setState(() => _fixa = valor),
                        ),
                    ]),
                    const SizedBox(height: 12),
                  ] else if (_compras.isNotEmpty)
                    // num grupo, a compra do mês e a fora da rotina são da mesma loja: marca uma a uma
                    ExpansionTile(
                      key: ValueKey((g.tipo, g.chave)),
                      tilePadding: EdgeInsets.zero,
                      title: Text(g.tipo == 'entrada'
                          ? 'Alguma dessas entradas é diferente das outras?'
                          : 'Alguma dessas compras foge da rotina?'),
                      subtitle: _marcas.isEmpty ? null : Text(qtd(_marcas.length, 'marcada')),
                      children: [
                        const Align(alignment: Alignment.centerLeft, child: Text('Marcar todas como:')),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(spacing: 8, runSpacing: 4, children: [
                            for (final (valor, nome) in frequencias)
                              ChoiceChip(
                                label: Text(nome),
                                selected: _compras.every((c) => _marcas[c.$1] == valor),
                                onSelected: _ocupado
                                    ? null
                                    : (_) => setState(() {
                                          _marcas.clear();
                                          if (valor != null) {
                                            for (final (id, _, _) in _compras) {
                                              _marcas[id] = valor;
                                            }
                                          }
                                        }),
                              ),
                          ]),
                        ),
                        const SizedBox(height: 8),
                        const Text('Depois mude só as diferentes. A categoria escolhida vale para todas.'),
                        for (final (id, data, valor) in _compras)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: DropdownButtonFormField<int?>(
                              key: ValueKey((id, _marcas[id])), // acompanha o "marcar todas"
                              initialValue: _marcas[id],
                              isExpanded: true,
                              decoration: InputDecoration(labelText: '${dataLonga(data)} · ${brl(valor)}'),
                              items: [
                                for (final (v, nome) in frequencias)
                                  DropdownMenuItem<int?>(value: v, child: Text(nome)),
                              ],
                              onChanged: _ocupado
                                  ? null
                                  : (v) => setState(() => v == null ? _marcas.remove(id) : _marcas[id] = v),
                            ),
                          ),
                      ],
                    ),
                  if (sugerida != null)
                    FilledButton(
                      onPressed: _ocupado ? null : () => _guardar(e, g, sugerida.id),
                      child: Text('Sim, é ${sugerida.icone} ${sugerida.nome}'),
                    ),
                  const SizedBox(height: 8),
                  Text('Em qual categoria entra?', style: tema.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    for (final c in _cats.where((c) => c.tipo == g.tipo))
                      ActionChip(
                        onPressed: _ocupado ? null : () => _guardar(e, g, c.id),
                        label: Text('${c.icone} ${c.nome}'),
                      ),
                  ]),
                  const Divider(height: 24),
                  Wrap(spacing: 8, children: [
                    TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Criar categoria nova'),
                      onPressed: _ocupado
                          ? null
                          : () async {
                              final id = await criarNaHora(context, e.banco, g.tipo);
                              if (id != null) await _guardar(e, g, id);
                            },
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.skip_next),
                      label: const Text('Pular este'),
                      onPressed: _ocupado
                          ? null
                          : () {
                              setState(() => _ocupado = true);
                              _pulados
                                ..remove((g.tipo, g.chave))
                                ..add((g.tipo, g.chave));
                              _carregar(e.banco);
                            },
                    ),
                  ]),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Incluir os que estão só como PIX'),
                  value: _pix,
                  onChanged: _ocupado
                      ? null
                      : (v) {
                          setState(() {
                            _pix = v;
                            _ocupado = true;
                          });
                          _carregar(e.banco);
                        },
                ),
              ]),
      ),
    );
  }
}
