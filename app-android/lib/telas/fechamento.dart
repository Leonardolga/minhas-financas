import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../calendario.dart';
import '../contas_pagar.dart' as cp;
import '../estado.dart';
import '../formato.dart';
import '../insights.dart' show excecao;
import '../regras.dart';
import 'comum.dart';
import 'painel.dart';
import 'quadros.dart';
import 'tabela.dart';

/// O que o app previa para o mês x o que aconteceu, conta por conta.
class TelaFechamento extends StatelessWidget {
  const TelaFechamento({super.key});

  Future<Fechamento?> _dados(Estado e) async {
    final hoje = DateTime.now();
    if (DateTime(e.ano, e.mes).isAfter(hoje)) return null;
    return fechamento(await e.banco.lancamentosEntre(DateTime(1900), DateTime(2200), contaId: e.contaId), e.ano,
        e.mes, hoje,
        previstos: await e.banco.previstos(contaId: e.contaId), categoriasFixas: await e.banco.categoriasFixas(),
        mudancas: await cp.mudancas(e.banco),
        contas: e.contaId != null ? const [] : await cp.doFechamento(e.banco, e.ano, e.mes));
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final tema = Theme.of(context).textTheme;
    return FutureBuilder<Fechamento?>(
      future: _dados(e),
      builder: (context, s) {
        if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        final r = s.data;
        if (telaGrande(context)) return _Computador(e, r);
        if (r == null) {
          return const Vazio('🧾', 'Ainda não há o que comparar',
              'Escolha um mês que já começou e que tenha meses anteriores importados.');
        }
        Future<void> marcar(List<int> ids, bool sim) async {
          await e.banco.marcarExcecao(ids, sim);
          e.mudou();
        }

        return ListView(padding: const EdgeInsets.fromLTRB(4, 12, 4, 32), children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
                'O app previa gastar ${brl(r.previsto)}. ${r.parcial ? 'Até agora foram' : 'Foram'} ${brl(r.real)}. '
                'Marque o que foi só desta vez: continua nos totais, mas sai das próximas projeções.'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Text('Contas previstas', style: tema.titleMedium),
          ),
          for (final x in r.linhas)
            CheckboxListTile(
              dense: true,
              value: x.foiExcecao,
              onChanged: x.ids.isEmpty ? null : (v) => marcar(x.ids, v!),
              title: Text(x.nome, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('${x.situacao} · previsto ${brl(x.previsto)}'
                  '${x.real > 0 ? ' · foi ${brl(x.real)}' : ''}'),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Text('Fora das contas previstas', style: tema.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text('Reservado para o dia a dia: ${brl(r.diaADia)}. Foram ${brl(r.resto)}.', style: tema.bodySmall),
          ),
          for (final Lancamento l in r.fora.take(30))
            CheckboxListTile(
              dense: true,
              value: l.fixa == excecao,
              onChanged: (v) => marcar([l.id!], v!),
              title: Text(nomeCurto(l.descricao), maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('${dataCurta(l.data)} · ${brl(l.valor)}'),
            ),
        ]);
      },
    );
  }
}

const _situacao = {
  'como previsto': '✅ como previsto',
  'veio maior': '🔺 veio maior',
  'veio menor': '🔻 veio menor',
  'não veio': '❌ não veio',
  'ainda não veio': '⏳ ainda não veio',
};

/// A página do programa: três números, as contas previstas e o que ficou fora delas.
class _Computador extends StatefulWidget {
  const _Computador(this.e, this.r);
  final Estado e;
  final Fechamento? r;

  @override
  State<_Computador> createState() => _ComputadorState();
}

class _ComputadorState extends State<_Computador> {
  bool _fora = false;

  Future<void> _marcar(List<int> ids, bool sim) async {
    await widget.e.banco.marcarExcecao(ids, sim);
    widget.e.mudou();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.e, r = widget.r;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const TituloPagina('Fechamento do mês'),
        const SizedBox(height: 8),
        Text.rich(TextSpan(children: [
          TextSpan(text: '${meses[e.mes - 1]} de ${e.ano}', style: const TextStyle(fontWeight: FontWeight.w700)),
          const TextSpan(text: ' · troque o mês na barra lateral'),
        ]), style: t.bodySmall),
        const SizedBox(height: 14),
        if (r == null)
          const Expanded(
              child: Vazio('🧾', 'Ainda não há o que comparar',
                  'Escolha um mês que já começou e que tenha meses anteriores importados.'))
        else ...[
          Numeros([
            Numero('O app previa gastar', brl(r.previsto)),
            Numero(r.parcial ? 'Gastou até agora' : 'Gastou', brl(r.real)),
            r.parcial ? Numero('Ainda pode sair', brl(r.falta)) : Numero('Diferença', brl(r.real - r.previsto)),
          ]),
          if (r.parcial) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer.withValues(alpha: .5),
                  borderRadius: BorderRadius.circular(10)),
              child: const Text('⏳ O mês ainda não acabou: os números vão mudar.'),
            ),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text('Contas previstas (${r.linhas.length})')),
                ButtonSegment(value: true, label: Text('Fora das contas previstas (${r.fora.take(30).length})')),
              ],
              selected: {_fora},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _fora = v.first),
            ),
          ),
          const SizedBox(height: 10),
          if (_fora) ...[
            Text(
                'O app reservava ${brl(r.diaADia)} para o dia a dia; foram ${brl(r.resto)}. Marque o que foi só desta '
                'vez (um conserto, um presente): continua nos totais, mas não entra nas próximas projeções.',
                style: t.bodySmall),
            const SizedBox(height: 8),
          ],
          Expanded(child: _fora ? _tabelaFora(r) : _tabelaPrevistas(r)),
        ],
      ]),
    );
  }

  Widget _tabelaPrevistas(Fechamento r) {
    if (r.linhas.isEmpty) {
      return const Align(
          alignment: Alignment.topLeft, child: Text('Nenhuma conta se repetia o bastante para ser prevista.'));
    }
    return TabelaEmPaginas(
        key: const ValueKey('previstas'),
        titulos: const ['Só desta vez', 'Conta', 'Previsto', 'Aconteceu', 'Situação'],
        larguras: const [130, -5, -2, -2, -2],
        total: r.linhas.length,
        chaves: {
          1: (i) => r.linhas[i].nome.toLowerCase(),
          2: (i) => r.linhas[i].previsto,
          3: (i) => r.linhas[i].real,
          4: (i) => _situacao[r.linhas[i].situacao] ?? r.linhas[i].situacao,
        },
        linha: (i) {
          final x = r.linhas[i];
          return [
            Checkbox(value: x.foiExcecao, onChanged: x.ids.isEmpty ? null : (v) => _marcar(x.ids, v!)),
            celula(x.nome),
            celula(brl(x.previsto)),
            celula(brl(x.real)),
            celula(_situacao[x.situacao] ?? x.situacao),
          ];
        });
  }

  Widget _tabelaFora(Fechamento r) {
    final fora = r.fora.take(30).toList();
    return TabelaEmPaginas(
        key: const ValueKey('fora'),
        titulos: const ['Só desta vez', 'Data', 'Descrição', 'Valor', 'Categoria'],
        larguras: const [130, 90, -5, -2, -3],
        total: fora.length,
        chaves: {
          1: (i) => fora[i].data,
          2: (i) => fora[i].descricao.toLowerCase(),
          3: (i) => fora[i].valor,
          4: (i) => fora[i].categoria,
        },
        linha: (i) {
          final l = fora[i];
          return [
            Checkbox(value: l.fixa == excecao, onChanged: (v) => _marcar([l.id!], v!)),
            celula(dataCurta(l.data)),
            celula(l.descricao),
            celula(brl(l.valor)),
            celula('${iconeCategoria(l.categoria)} ${l.categoria}'),
          ];
        });
  }
}
