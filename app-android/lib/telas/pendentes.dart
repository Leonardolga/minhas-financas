import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import 'categorias.dart' show criarNaHora;
import 'comum.dart';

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
    final g = _atual;
    _empresa = g == null || g.palpite != null ? null : await b.palpiteEmpresa(g.descricoes.first);
    if (mounted) setState(() => _ocupado = false);
  }

  Future<void> _guardar(Estado e, GrupoPendente g, int categoria) async {
    setState(() => _ocupado = true);
    final feito = await e.banco.categorizarPendente(g, categoria);
    final nome = (await e.banco.categorias(g.tipo)).firstWhere((c) => c.id == categoria).nome;
    _ultimo = (g.nome, nome, feito);
    e.mudou();
    await _carregar(e.banco);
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
                      label: const Text('Criar categoria'),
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
