import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../calendario.dart';
import '../estado.dart';
import '../formato.dart';
import '../insights.dart' show excecao;
import 'comum.dart';

/// O que o app previa para o mês x o que aconteceu, conta por conta.
class TelaFechamento extends StatelessWidget {
  const TelaFechamento({super.key});

  Future<Fechamento?> _dados(Estado e) async {
    final hoje = DateTime.now();
    if (DateTime(e.ano, e.mes).isAfter(hoje)) return null;
    return fechamento(await e.banco.lancamentosEntre(DateTime(1900), DateTime(2200), contaId: e.contaId), e.ano,
        e.mes, hoje,
        previstos: await e.banco.previstos(contaId: e.contaId), categoriasFixas: await e.banco.categoriasFixas());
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
