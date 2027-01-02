import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../calendario.dart';
import '../contas_pagar.dart' as cp;
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../regras.dart';
import 'como_usar.dart';
import 'comum.dart';
import 'editar.dart';
import 'painel.dart';
import 'quadros.dart';
import 'tabela.dart';

const _semana = ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'];
const _grupos = {
  'fixa': ('🔒', 'Fixa'),
  'variavel': ('🔀', 'Variável'),
  'poupanca': ('🐷', 'Guardar'),
  'entrada': ('💰', 'Entrada'),
};

/// 1234 -> "1,2 mil"; 85,4 -> "85".
String curtoCal(double v) {
  final s = v < 0 ? '−' : '';
  final a = v.abs();
  if (a >= 1000) return '$s${(a / 1000).toStringAsFixed(1).replaceAll('.', ',')} mil';
  if (a < 10 && a.roundToDouble() != a) return '$s${a.toStringAsFixed(2).replaceAll('.', ',')}'; // centavos
  return '$s${a.toStringAsFixed(0)}';
}

/// Os dias do mês com o que entrou e saiu e o saldo da conta (verde/vermelho),
/// mais a projeção do mês seguinte pelos 6 meses anteriores.
class TelaCalendario extends StatefulWidget {
  const TelaCalendario({super.key});
  @override
  State<TelaCalendario> createState() => _TelaCalendarioState();
}

class _TelaCalendarioState extends State<TelaCalendario> {
  bool _projecao = false;
  DateTime? _dia;

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder<(MesCalendario, Projecao?)>(
      future: calendarioDoMes(e.banco, e.ano, e.mes, contaId: e.contaId),
      builder: (c, s) {
        if (s.hasError) return Center(child: Text('Não deu para montar o calendário: ${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final (cal, proj) = s.data!;
        // mês que ainda não chegou: só a projeção dele
        final agora = DateTime.now();
        final futuro = DateTime(e.ano, e.mes, 1).isAfter(DateTime(agora.year, agora.month, 1));
        final prox = futuro ? DateTime(e.ano, e.mes, 1) : DateTime(e.ano, e.mes + 1, 1);
        if (futuro) _projecao = true;
        if (telaGrande(context)) return _computador(context, cal, proj, prox, futuro);
        return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
          if (futuro)
            Text('🔮 ${meses[prox.month - 1]}/${prox.year} ainda não chegou: veja o que se espera dele.')
          else
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: FittedBox(child: Text('${meses[e.mes - 1]} ${e.ano}', maxLines: 1))),
              ButtonSegment(
                  value: true,
                  label: FittedBox(child: Text('Projeção de ${meses[prox.month - 1]}', maxLines: 1))),
            ],
            selected: {_projecao},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() {
              _projecao = v.first;
              _dia = null;
            }),
          ),
          const SizedBox(height: 12),
          if (!_projecao) ..._mes(context, cal) else ..._proj(context, cal, proj),
        ]);
      },
    );
  }

  Future<void> _informarSaldo(BuildContext context) async {
    final e = EstadoScope.of(context);
    final contas = await e.banco.contas();
    if (!context.mounted) return;
    if (contas.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Importe um extrato primeiro: cada extrato fica ligado a uma conta.')));
      return;
    }
    var conta = contas.firstWhere((c) => c.id == e.contaId, orElse: () => contas.first);
    final valor = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          scrollable: true,
          title: const Text('Saldo de hoje'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (contas.length > 1)
              DropdownButton<Conta>(
                  isExpanded: true,
                  value: conta,
                  items: [for (final x in contas) DropdownMenuItem(value: x, child: Text(x.nome))],
                  onChanged: (x) => set(() => conta = x ?? conta)),
            TextField(
                controller: valor,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(
                    labelText: 'Quanto tem hoje nela (R\$)',
                    hintText: 'Ex.: 1250,00',
                    suffixIcon: Interrogacao('Pode ser negativo, se estiver no cheque especial.'))),
            const SizedBox(height: 8),
            Text('Coloque o saldo que aparece agora no app do banco. O calendário calcula os outros dias a partir dele.',
                style: Theme.of(c).textTheme.bodySmall),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    final v = lerValor(valor.text);
    if (ok != true || v == null) return;
    final h = DateTime.now();
    await e.banco.salvarConta(Conta(
        id: conta.id, nome: conta.nome, banco: conta.banco, numero: conta.numero, saldo: v,
        saldoData: DateTime(h.year, h.month, h.day)));
    e.mudou();
  }

  List<Widget> _mes(BuildContext context, MesCalendario cal) {
    final hoje = DateTime.now();
    final comMov = cal.dias.where((d) => d.itens.isNotEmpty).toList();
    final hojeD = DateTime(hoje.year, hoje.month, hoje.day);
    final escolhido = _dia ??
        (comMov.any((d) => d.dia == hojeD) ? hojeD : (comMov.isNotEmpty ? comMov.last.dia : cal.dias.first.dia));
    final doDia = cal.dias.firstWhere((d) => d.dia == escolhido, orElse: () => cal.dias.first);
    final rotulo = cal.saldoDaConta ? 'Saldo da conta' : 'Saldo acumulado';
    final semSaldo = !cal.saldoDaConta; // sem o saldo do banco, qualquer "saldo" seria chute
    return [
      _Totais([
        ('Entrou', cal.entradas, corEntrada(context)),
        ('Saiu', cal.saidas, null),
        if (semSaldo)
          ('Entrou menos saiu', cal.entradas - cal.saidas, null)
        else
          (rotulo, cal.saldoFim, cal.saldoFim >= 0 ? corOk(context) : corAlerta(context)),
      ]),
      // uma linha só, para a grade do mês caber melhor na tela (o "toque num dia" fica na Ajuda)
      if (semSaldo)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('🏦 Para ver o saldo de cada dia, informe o saldo de hoje da conta.',
              style: Theme.of(context).textTheme.bodySmall),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: () => _informarSaldo(context),
            icon: const Icon(Icons.account_balance),
            label: const Text('Informar o saldo de hoje da conta')),
      ),
      _Grade(cal.dias, semSaldo: semSaldo, hoje: hojeD, escolhido: escolhido, aoTocar: (d) => setState(() => _dia = d)),
      if (!semSaldo && cal.menor != null && cal.menor!.$2 < 0)
        _Aviso('O saldo ficou negativo no mês. O pior dia foi ${_dm(cal.menor!.$1)} (${brl(cal.menor!.$2)}).'),
      const SizedBox(height: 12),
      Text('${_dm(escolhido)} · ${_diaSemana(escolhido)}', style: Theme.of(context).textTheme.titleMedium),
      if (doDia.itens.isEmpty && doDia.postos.isEmpty && doDia.atrasadas.isEmpty && doDia.pagas.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Nada entrou nem saiu neste dia.')),
      for (final l in doDia.itens)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          onTap: () => abrirEditor(context, EstadoScope.of(context), l),
          title: Text((l.pessoa ?? '').isNotEmpty
              ? 'PIX ${l.tipo == 'entrada' ? 'de' : 'para'} ${l.pessoa}'
              : nomeCurto(l.descricao), maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(l.interna ? '${l.categoria} (entre as suas contas)' : l.categoria),
          trailing: Text(brl(l.comSinal),
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: l.tipo == 'entrada' ? corEntrada(context) : null)),
        ),
      for (final p in doDia.atrasadas) _linhaAtrasada(context, p, doDia.dia),
      for (final p in doDia.pagas) _linhaPaga(context, p),
      for (final p in doDia.postos)
        if (!(p.faltaExtrato && doDia.pagas.isNotEmpty)) _linhaPrevisto(context, p),
      if (!semSaldo && doDia.saldo != null)
        Text('$rotulo no fim do dia${doDia.projetado ? ' (previsto)' : ''}: ${brl(doDia.saldo!)}',
            style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      _botaoAdicionar(context, escolhido, real: !escolhido.isAfter(hojeD)),
      if (doDia.itens.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Toque num lançamento para mudar ou excluir.', style: Theme.of(context).textTheme.bodySmall),
        ),
    ];
  }

  Widget _linhaAtrasada(BuildContext context, Previsto p, DateTime dia) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: const Text('⚠️', style: TextStyle(fontSize: 20)),
        title: Text(p.descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: _detalheEValor(
            context,
            Text('Atrasada desde ${_dm(p.atrasadaDesde!)} · falta pagar',
                style: TextStyle(color: corAlerta(context), fontWeight: FontWeight.w700)),
            p.comSinal,
            null,
            lapis: true),
        onTap: () => _mudarValor(context, p, dia),
      );

  Widget _linhaPaga(BuildContext context, Previsto p) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: const Text('✅', style: TextStyle(fontSize: 20)),
        title: Text(p.descricao.replaceAll(' (paga, falta no extrato)', ''), maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: const Text('Paga neste dia, ainda falta no extrato'),
        trailing: Text(brl(p.comSinal), style: const TextStyle(fontWeight: FontWeight.w600)),
      );

  /// O valor e, no que ainda não foi pago nem lançado, o ✏️ (a linha toda abre).
  Widget _valorComLapis(BuildContext context, double v, Color? cor) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(brl(v), style: TextStyle(fontWeight: FontWeight.w600, color: cor)),
        const SizedBox(width: 8),
        const Text('✏️'),
      ]);

  Widget _detalheEValor(BuildContext context, Widget detalhe, double v, Color? cor, {required bool lapis}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        detalhe,
        Align(
            alignment: Alignment.centerRight,
            child: lapis
                ? _valorComLapis(context, v, cor)
                : Text(brl(v), style: TextStyle(fontWeight: FontWeight.w600, color: cor))),
      ]);

  Widget _linhaPrevisto(BuildContext context, Previsto p) {
    final cor = p.tipo == 'entrada' ? corEntrada(context) : null;
    // o que já foi pago (falta só no extrato) não muda por aqui
    final muda = p.esperado && !p.faltaExtrato && !p.fatura;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Text(p.fatura ? '💳' : p.contaPagar ? '🧾' : p.esperado ? '🔁' : '🗓️', style: const TextStyle(fontSize: 20)),
      title: Text(p.descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: _detalheEValor(
          context,
          Text(p.fatura
              ? 'Fatura importada · vence neste dia'
              : p.contaPagar
              ? 'Conta a pagar${p.categoria.isEmpty ? '' : ' · ${p.categoria}'}'
              : p.esperado
                  ? 'Costuma vir neste dia${p.quando.isEmpty ? '' : ' (${p.quando})'} · ainda não veio'
                  : 'Previsto${p.categoria.isEmpty ? '' : ' · ${p.categoria}'} · toque para mudar'),
          p.comSinal,
          cor,
          lapis: muda),
      onTap: muda
          ? () => _mudarValor(context, p, p.data)
          : p.esperado ? null : () => _editarPrevisto(context, p.data, p),
    );
  }

  Widget _botaoAdicionar(BuildContext context, DateTime dia, {required bool real}) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.tonalIcon(
            icon: const Icon(Icons.add),
            label: FittedBox(child: Text('Adicionar entrada ou saída em ${_dm(dia)}', maxLines: 1)),
            onPressed: () => real
                ? abrirEditor(context, EstadoScope.of(context), null, dia)
                : _editarPrevisto(context, dia),
          ),
          if (!real)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Dia que ainda não chegou: fica como previsto. Entra no saldo do calendário, mas não nos '
                  'totais do mês.', style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
      );

  /// Novo previsto (sem [atual]) ou mudar/excluir um que já existe.
  Future<void> _editarPrevisto(BuildContext context, DateTime dia, [Previsto? atual]) async {
    final e = EstadoScope.of(context);
    var tipo = atual?.tipo ?? 'saida';
    var data = atual?.data ?? dia;
    final valor = TextEditingController(text: atual == null ? '' : brl(atual.valor).replaceAll('R\$', '').trim());
    final desc = TextEditingController(text: atual?.descricao ?? '');
    var cats = await e.banco.categorias(tipo);
    String? cat = atual?.categoria;
    if (!context.mounted) return;
    final r = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          scrollable: true,
          title: Text(atual == null ? 'Previsto em ${_dm(data)}' : 'Mudar previsto'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'saida', label: Text('Saída')),
                ButtonSegment(value: 'entrada', label: Text('Entrada')),
              ],
              selected: {tipo},
              showSelectedIcon: false,
              onSelectionChanged: (v) async {
                final novas = await e.banco.categorias(v.first);
                set(() {
                  tipo = v.first;
                  cats = novas;
                  cat = null;
                });
              },
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.event),
              label: Text('Dia: ${dataLonga(data)}'),
              onPressed: () async {
                final d = await showDatePicker(
                    context: c, initialDate: data, firstDate: DateTime(2000), lastDate: DateTime(2100));
                if (d != null) set(() => data = d);
              },
            ),
            TextField(
                controller: valor,
                autofocus: atual == null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Valor (R\$)')),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: cats.any((k) => k.nome == cat) ? cat : null,
              decoration: const InputDecoration(labelText: 'Categoria'),
              items: [for (final k in cats) DropdownMenuItem(value: k.nome, child: Text('${k.icone} ${k.nome}'))],
              onChanged: (v) => cat = v,
            ),
            TextField(
                controller: desc,
                textCapitalization: TextCapitalization.sentences,
                decoration:
                    const InputDecoration(labelText: 'Descrição', hintText: 'ex.: conserto do carro, 13º salário')),
            const SizedBox(height: 10),
            Text(
                'Fica como previsto: entra no saldo do calendário, mas não nos totais do mês. Quando acontecer, o '
                'lançamento de verdade vem pelo extrato ou à mão.',
                style: Theme.of(c).textTheme.bodySmall),
          ]),
          actions: [
            if (atual != null) TextButton(onPressed: () => Navigator.pop(c, 'excluir'), child: const Text('Excluir')),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, 'salvar'), child: Text(atual == null ? 'Adicionar' : 'Salvar')),
          ],
        ),
      ),
    );
    try {
      if (r == 'excluir' && context.mounted && await confirmarExclusao(context, 'Tirar este previsto do calendário?', botao: 'Tirar')) {
        await e.banco.excluirPrevisto(atual!.id!);
      }
      if (r == 'salvar') {
        await e.banco.salvarPrevisto(Previsto(
            id: atual?.id, data: data, descricao: desc.text, valor: lerValor(valor.text) ?? 0, tipo: tipo,
            categoria: cat ?? '', contaId: atual?.contaId ?? e.contaId));
      }
      if (r != null) e.mudou();
    } catch (erro) {
      if (context.mounted) avisar(context, erro is ArgumentError ? erro.message.toString() : erro);
    }
  }

  /// Despesas que se repetiam mas não vieram nos 2 últimos meses: ficam fora, a pessoa inclui se quiser.
  Widget _sugestoes(BuildContext context, Projecao p) {
    final e = EstadoScope.of(context);
    final total = p.sugestoes.fold<double>(0, (a, r) => a + r.valor);
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ExpansionTile(
        shape: const Border(),
        title: Text('💡 Sugestões fora da projeção: ${p.sugestoes.length} (${brl(total)})'),
        subtitle: const Text('Não vieram nos 2 últimos meses. Inclua o que vai acontecer de novo.'),
        children: [
          for (final r in p.sugestoes)
            ListTile(
              dense: true,
              title: Text(r.nome, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('Dia ${r.dia} · ${brl(r.valor)} · veio em ${r.meses} de ${r.deMeses} meses'),
              trailing: TextButton(
                onPressed: () async {
                  await e.banco.salvarPrevisto(Previsto(
                      data: DateTime(p.ano, p.mes, r.dia), descricao: r.nome, valor: r.valor, tipo: 'saida',
                      categoria: r.categoria, contaId: e.contaId));
                  e.mudou();
                },
                child: const Text('Incluir'),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _proj(BuildContext context, MesCalendario cal, Projecao? p) {
    if (p == null) {
      return [
        const Vazio('🔮', 'Ainda não dá para projetar',
            'O app precisa de pelo menos um mês completo de lançamentos antes do mês projetado.')
      ];
    }
    final base = p.base.map((m) => meses[m.$2 - 1]).join(', ');
    final tema = Theme.of(context).textTheme;
    return [
      Text(
          'Feita com $base. As contas que se repetem caem no dia de costume; o dia a dia completa o que '
          'você costuma gastar num mês, um pouco por dia. '
          '${cal.saldoDaConta ? 'Começa com o saldo de ${brl(p.saldoInicio)} (saldo da conta).' : ''}',
          style: tema.bodySmall),
      const SizedBox(height: 8),
      _Totais([
        ('Deve entrar', p.entradas, corEntrada(context)),
        ('🔒 Fixas e boletos', p.fixas + p.previstosSaidas, null),
        ('🔀 Variáveis', p.variaveis, null),
        if (cal.saldoDaConta)
          ('Saldo no fim', p.saldoFim, p.saldoFim >= 0 ? corOk(context) : corAlerta(context))
        else
          ('Deve sobrar', p.entradas - p.fixas - p.variaveis - p.previstosSaidas, null),
      ]),
      if (cal.saldoDaConta && p.negativoEm != null)
        _Aviso('Pela projeção, o saldo fica negativo a partir do dia ${_dm(p.negativoEm!)}. '
            'O pior dia é ${_dm(p.menor!.$1)} (${brl(p.menor!.$2)}).'),
      const SizedBox(height: 8),
      _Grade(p.dias, semSaldo: !cal.saldoDaConta, projetado: true, escolhido: _dia, aoTocar: (d) => setState(() => _dia = d)),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text('É uma projeção: nada disso aconteceu ainda. '
            '${cal.saldoDaConta ? 'Os gastos do dia a dia não aparecem em cada quadrinho, mas já estão descontados do saldo. ' : ''}'
            'Sabe de algo que vai entrar ou sair? Toque no dia e adicione.', style: tema.bodySmall),
      ),
      if (_dia != null && _dia!.month == p.mes) ...[
        const SizedBox(height: 8),
        Text('${_dm(_dia!)} · ${_diaSemana(_dia!)}', style: tema.titleMedium),
        for (final r in p.dias.firstWhere((d) => d.dia.day == _dia!.day).previstas)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Text('🔁', style: TextStyle(fontSize: 20)),
            title: Text(r.nome, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text('Costuma vir neste dia · ${r.categoria}'),
            trailing: _valorComLapis(context, r.comSinal, r.tipo == 'entrada' ? corEntrada(context) : null),
            onTap: () => _mudarValor(context, r, _dia!),
          ),
        for (final x in p.dias.firstWhere((d) => d.dia.day == _dia!.day).postos) _linhaPrevisto(context, x),
        if (cal.saldoDaConta)
          Text('Saldo previsto no fim do dia: ${brl(p.dias.firstWhere((d) => d.dia.day == _dia!.day).saldo ?? 0)}',
              style: tema.bodySmall),
        const SizedBox(height: 4),
        _botaoAdicionar(context, _dia!, real: false),
      ],
      if (p.sugestoes.isNotEmpty) _sugestoes(context, p),
      if (p.grandes.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
              'Ficaram de fora por serem compras grandes que não se repetem: '
              '${p.grandes.take(4).map((l) => '${nomeCurto(l.descricao)} (${brl(l.valor)}, ${_dm(l.data)})').join(', ')}. '
              'Se alguma vai acontecer de novo, toque no dia e adicione.',
              style: tema.bodySmall),
        ),
      const SizedBox(height: 12),
      Text('O que deve cair em cada dia', style: tema.titleMedium),
      Text('🔒 Fixa: quase o mesmo valor todo mês. 🔀 Variável: se repete, mas o valor muda.', style: tema.bodySmall),
      for (final r in p.recorrentes)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          selected: _dia != null && _dia!.day == r.dia,
          leading: CircleAvatar(radius: 16, child: Text('${r.dia}')),
          title: Text(r.nome, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('${_grupos[r.grupo]!.$1} ${_grupos[r.grupo]!.$2} · '
              '${r.minimo == r.maximo ? brl(r.minimo) : '${brl(r.minimo)} a ${brl(r.maximo)}'}'
              '${r.quando.isEmpty ? '' : ' · ${r.quando}'}'),
          trailing: _valorComLapis(context, r.comSinal, r.tipo == 'entrada' ? corEntrada(context) : null),
          onTap: () => _mudarValor(context, r, DateTime(p.ano, p.mes, r.dia)),
        ),
      for (final x in p.postos) _linhaPrevisto(context, x),
      if (p.diaADia > 0)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(radius: 16, child: Icon(Icons.repeat, size: 16)),
          title: const Text('Gastos do dia a dia (média)'),
          subtitle: Text('🔀 Variável · ${brl(p.diaADia / p.dias.length)} por dia'
              '${p.diaADiaPorCategoria.isEmpty ? '' : ' · ${p.diaADiaPorCategoria.take(3).map((c) => c.$1).join(', ')}'}'),
          trailing: Text(brl(-p.diaADia), style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      if (p.outrasEntradasMedia > 0)
        Text('Ficaram de fora ${brl(p.outrasEntradasMedia)} por mês, em média, de entradas que não se repetem.',
            style: tema.bodySmall),
    ];
  }

  // ------------------------------------------------------------------ computador

  bool _lista = false; // na projeção: a tabela "o que deve cair" no lugar da grade

  Widget _computador(BuildContext context, MesCalendario cal, Projecao? proj, DateTime prox, bool futuro) {
    final e = EstadoScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const TituloPagina('Calendário'),
          const SizedBox(width: 24),
          if (futuro)
            Flexible(
                child: Text('🔮 ${meses[prox.month - 1]}/${prox.year} ainda não chegou: veja o que se espera dele.'))
          else
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text('📅 ${meses[e.mes - 1]}/${e.ano}')),
              ButtonSegment(value: true, label: Text('🔮 Projeção de ${meses[prox.month - 1]}/${prox.year}')),
            ],
            selected: {_projecao},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() {
              _projecao = v.first;
              _dia = null;
              _lista = false;
            }),
          ),
        ]),
        const SizedBox(height: 10),
        Expanded(child: _projecao ? _projPc(context, cal, proj) : _mesPc(context, cal)),
      ]),
    );
  }

  Widget _mesPc(BuildContext context, MesCalendario cal) {
    final e = EstadoScope.of(context);
    final hoje = DateTime.now();
    final hojeD = DateTime(hoje.year, hoje.month, hoje.day);
    final comMov = cal.dias.where((d) => d.itens.isNotEmpty || d.postos.isNotEmpty).toList();
    final esteMes = e.ano == hoje.year && e.mes == hoje.month;
    final padrao = esteMes ? hojeD : (comMov.isNotEmpty ? comMov.last.dia : cal.dias.first.dia);
    final doDia = cal.dias.firstWhere((d) => d.dia == (_dia ?? padrao), orElse: () => cal.dias.first);
    final rotulo = cal.saldoDaConta ? 'Saldo da conta' : 'Saldo acumulado';
    final semSaldo = !cal.saldoDaConta;
    final t = Theme.of(context).textTheme;
    final negativo = !semSaldo && cal.menor != null && cal.menor!.$2 < 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Numeros([
        Numero('Entrou', brl(cal.entradas)),
        Numero('Saiu', brl(cal.saidas)),
        semSaldo
            ? Numero('Entrou menos saiu', brl(cal.entradas - cal.saidas))
            : Numero('$rotulo ${esteMes ? 'hoje' : 'no fim do mês'}', brl(cal.saldoFim),
                sub: cal.saldoFim < 0 ? 'negativo' : null, corSub: corAlerta(context)),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: semSaldo
              ? const Text('🏦 Para ver o saldo de cada dia, informe o saldo de hoje da conta aqui:')
              : const Text.rich(TextSpan(children: [
                  TextSpan(text: 'Clique num dia', style: TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: ' para ver, editar ou adicionar lançamentos.'),
                ])),
        ),
        OutlinedButton(
            onPressed: () => _informarSaldo(context), child: const Text('🏦 Informar o saldo de hoje da conta')),
      ]),
      const SizedBox(height: 8),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                  child: _GradePc(cal.dias,
                      semSaldo: semSaldo,
                      hoje: hojeD,
                      escolhido: doDia.dia,
                      aoTocar: (d) => setState(() => _dia = d))),
              if (!semSaldo && cal.dias.any((x) => x.projetado)) ...[
                const SizedBox(height: 4),
                Text(
                    'Quadrinhos tracejados = dias que ainda não chegaram: o saldo de hoje mais o que se repete todo mês '
                    'e ainda não veio (🔁) e o que você colocou como previsto (fim do mês: '
                    '${brl(cal.saldoPrevistoFim)}).',
                    style: t.bodySmall),
              ],
              if (negativo) ...[
                const SizedBox(height: 4),
                Text(
                    '🔴 O saldo fica negativo no mês. O pior dia é ${_dm(cal.menor!.$1)} (${brl(cal.menor!.$2)}).',
                    style: TextStyle(color: corAlerta(context), fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
          const SizedBox(width: 14),
          SizedBox(
              width: 370,
              child: _painelDoDia(context, cal.dias, doDia,
                  rotuloSaldo: semSaldo ? null : rotulo, soPrevisto: false)),
        ]),
      ),
    ]);
  }

  /// O ✏️ de uma conta que ainda não foi paga nem lançada: muda o valor ou tira da previsão.
  Future<void> _mudarValor(BuildContext context, Object item, DateTime dia) async {
    final e = EstadoScope.of(context);
    final (nome, atual) = item is ContaPrevista ? (item.nome, item.valor) : ((item as Previsto).descricao, item.valor);
    final conta = item is Previsto && item.contaPagar ? item.chaveFalta.split(':')[1] : null;
    final umaVez = conta != null && (await cp.listar(e.banco)).any((c) => c.id == conta && c.vezes == 1);
    final viraConta = item is Previsto && !item.contaPagar && item.tipo == 'saida';
    if (!context.mounted) return;
    final valor = TextEditingController(text: brl(atual).replaceAll('R\$', '').trim());
    var vale = 0;
    String? erro;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        Future<void> fazer(Future<void> Function() acao) async {
          try {
            await acao();
          } on ArgumentError catch (x) {
            set(() => erro = '${x.message}');
            return;
          }
          e.mudou();
          if (c.mounted) Navigator.pop(c);
        }

        return AlertDialog(
          title: const Text('Mudar o valor'),
          scrollable: true,
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('$nome · hoje está ${brl(atual)}', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              TextField(
                  controller: valor,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Novo valor (R\$)')),
              if (!umaVez) ...[
                const SizedBox(height: 14),
                const Text('Vale para'),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (i, t) in const ['Só neste mês', 'Deste mês em diante'].indexed)
                    ChoiceChip(label: Text(t), selected: vale == i, onSelected: (_) => set(() => vale = i)),
                ]),
              ],
              if (viraConta && vale == 1) ...[
                const SizedBox(height: 8),
                Text('Vira uma conta em Contas a pagar: se não for paga no dia, aparece como atrasada.',
                    style: Theme.of(c).textTheme.bodySmall),
              ],
              if (erro != null) ...[
                const SizedBox(height: 8),
                Text(erro!, style: TextStyle(color: corAlerta(c))),
              ],
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () async {
                  if (!await confirmarExclusao(c, 'Tirar da previsão, conforme o "Vale para"?', botao: 'Tirar')) return;
                  fazer(() => cp.tirarDoCalendario(e.banco, item, dia.year, dia.month, todoMes: !umaVez && vale == 1));
                },
                child: const Text('🗑️ Tirar')),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            FilledButton(
                onPressed: () => fazer(() => cp.mudarNoCalendario(
                    e.banco, item, dia.year, dia.month, lerValor(valor.text) ?? 0,
                    todoMes: !umaVez && vale == 1)),
                child: const Text('Salvar')),
          ],
        );
      }),
    );
  }

  /// Escolher um dia, ver o que entrou e saiu nele e adicionar uma entrada ou saída.
  Widget _painelDoDia(BuildContext context, List<DiaCalendario> dias, DiaCalendario x,
      {String? rotuloSaldo, required bool soPrevisto}) {
    final e = EstadoScope.of(context);
    final t = Theme.of(context).textTheme;
    final hoje = DateTime.now();
    final real = !soPrevisto && !x.dia.isAfter(DateTime(hoje.year, hoje.month, hoje.day));
    final esperados = x.postos.where((p) => p.esperado).toList();
    final postos = x.postos.where((p) => !p.esperado).toList();
    Widget valor(double v) => Text(brl(v), style: const TextStyle(fontWeight: FontWeight.w700));
    Widget botao(String icone, String dica, VoidCallback aoTocar) => Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Tooltip(
            message: dica,
            child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(40, 36), padding: const EdgeInsets.symmetric(horizontal: 6)),
                onPressed: aoTocar,
                child: Text(icone)),
          ),
        );
    Widget linha(String nome, String detalhe, double v, [List<Widget> botoes = const []]) => Row(children: [
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                      message: nome,
                      child: Text(nome,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700))),
                  Text(detalhe, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                ]),
          ),
          const SizedBox(width: 8),
          valor(v),
          ...botoes,
        ]);
    final itens = <Widget>[
      // na projeção: as contas que se repetem e caem neste dia
      for (final r in x.previstas)
        linha(
            '🔁 ${r.nome}',
            '${_grupos[r.grupo]!.$1} ${_grupos[r.grupo]!.$2} · ${r.categoria}'
                '${r.quando.isEmpty ? '' : ' · ${r.quando}'}',
            r.comSinal,
            [botao('✏️', 'Mudar o valor ou tirar', () => _mudarValor(context, r, x.dia))]),
      for (final l in x.itens)
        linha(
            '${iconeCategoria(l.categoria)} '
                '${(l.pessoa ?? '').isNotEmpty ? 'PIX ${l.tipo == 'entrada' ? 'de' : 'para'} ${l.pessoa}' : nomeCurto(l.descricao)}'
                '${l.interna ? ' ↔' : ''}',
            l.categoria,
            l.comSinal, [
          botao('✏️', 'Editar este lançamento', () => abrirEditor(context, e, l)),
          botao('🗑️', 'Excluir este lançamento', () async {
            final sim = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                      content: Text('Excluir ${nomeCurto(l.descricao)} (${brl(l.valor)})? Não dá para desfazer.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Excluir')),
                      ],
                    ));
            if (sim != true) return;
            await e.banco.excluirLancamento(l.id!);
            e.mudou();
          }),
        ]),
      for (final p in postos)
        linha('🗓️ ${p.descricao}', 'previsto${p.categoria.isEmpty ? '' : ' · ${p.categoria}'}', p.comSinal, [
          botao('✏️', 'Editar este previsto', () => _editarPrevisto(context, p.data, p)),
          botao('🗑️', 'Tirar este previsto do calendário', () async {
            if (!await confirmarExclusao(context, 'Tirar ${p.descricao} do calendário?', botao: 'Tirar')) return;
            await e.banco.excluirPrevisto(p.id!);
            e.mudou();
          }),
        ]),
      for (final p in x.atrasadas)
        linha('⚠️ ${p.descricao}', 'atrasada desde ${_dm(p.atrasadaDesde!)} · falta pagar', p.comSinal,
            [botao('✏️', 'Mudar o valor ou tirar', () => _mudarValor(context, p, x.dia))]),
      for (final p in x.pagas)
        linha('✅ ${p.descricao.replaceAll(' (paga, falta no extrato)', '')}',
            'paga neste dia, ainda falta no extrato', p.comSinal),
      for (final p in esperados.where((p) => !(p.faltaExtrato && x.pagas.isNotEmpty)))
        linha(
            '${p.fatura ? '💳' : p.contaPagar ? '🧾' : '🔁'} ${p.descricao}',
            p.fatura ? 'fatura importada, vence neste dia' : p.contaPagar ? 'conta a pagar${p.categoria.isEmpty ? '' : ' · ${p.categoria}'}' : 'costuma vir neste dia${p.quando.isEmpty ? '' : ' (${p.quando})'}'
                '${p.categoria.isEmpty ? '' : ' · ${p.categoria}'} · média',
            p.comSinal,
            // a que já foi paga (falta só no extrato) e a fatura importada não mudam por aqui
            p.faltaExtrato || p.fatura ? const [] : [botao('✏️', 'Mudar o valor ou tirar', () => _mudarValor(context, p, x.dia))]),
    ];
    return Container(
      decoration: bordaQuadro(context),
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('Escolha o dia', style: t.labelLarge),
          const SizedBox(width: 6),
          const Interrogacao('Os dias com • têm alguma entrada ou saída.'),
        ]),
        DropdownButton<DateTime>(
            isExpanded: true,
            value: x.dia,
            items: [
              for (final d in dias)
                DropdownMenuItem(
                    value: d.dia,
                    child: Text('${_dm(d.dia)} (${_diaSemana(d.dia)})'
                        '${d.itens.isNotEmpty || d.postos.isNotEmpty || d.previstas.isNotEmpty ? '  •' : ''}')),
            ],
            onChanged: (d) => setState(() => _dia = d)),
        const SizedBox(height: 6),
        Expanded(
            child: ListaEmPaginas(
                key: ValueKey(x.dia), altura: 48, vazio: 'Nada neste dia.', itens: itens)),
        if (esperados.isNotEmpty)
          Text(
              '🔁 = se repete todo mês nos seus extratos (pelos 6 meses anteriores). Entra no saldo previsto até o '
              'lançamento de verdade chegar.',
              style: t.bodySmall),
        if (rotuloSaldo != null && x.saldo != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '$rotuloSaldo no fim do dia${x.projetado ? ' (previsto)' : ''}: '),
              TextSpan(text: brl(x.saldo!), style: const TextStyle(fontWeight: FontWeight.w700)),
            ])),
          ),
        Tooltip(
          message: real
              ? 'Vira um lançamento de verdade (o dia já chegou).'
              : 'Fica como previsto: entra no saldo do calendário, mas não nos totais do mês. Quando acontecer, o '
                  'lançamento de verdade vem pelo extrato ou à mão.',
          child: OutlinedButton(
              onPressed: () =>
                  real ? abrirEditor(context, e, null, x.dia) : _editarPrevisto(context, x.dia),
              child: Text('➕ Adicionar entrada ou saída em ${_dm(x.dia)}', maxLines: 1, overflow: TextOverflow.ellipsis)),
        ),
      ]),
    );
  }

  Widget _projPc(BuildContext context, MesCalendario cal, Projecao? p) {
    if (p == null) {
      return const Vazio('🔮', 'Ainda não dá para projetar',
          'Para projetar o próximo mês, o app precisa de pelo menos um mês completo de lançamentos antes dele.');
    }
    final t = Theme.of(context).textTheme;
    final semSaldo = !cal.saldoDaConta;
    final base = p.base.map((m) => meses[m.$2 - 1]).join(', ');
    final doDia = p.dias.firstWhere((d) => d.dia == _dia, orElse: () => p.dias.first);
    final totalSug = p.sugestoes.fold<double>(0, (a, r) => a + r.valor);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          'Feita com $base. As contas que se repetem caem no dia de costume; o dia a dia completa o que você costuma '
          'gastar num mês, espalhado pelos dias. Entradas que não se repetem não entram (não dá para contar com elas). '
          '${semSaldo ? '' : 'Começa com o saldo de ${brl(p.saldoInicio)} (saldo da conta).'}',
          style: t.bodySmall),
      const SizedBox(height: 8),
      Numeros([
        Numero('Deve entrar', brl(p.entradas)),
        Numero('🔒 Contas fixas e boletos', brl(p.fixas + p.previstosSaidas)),
        Numero('🔀 Variáveis', brl(p.variaveis),
            ajuda: 'Contas que se repetem com valor que muda (${brl(p.variaveisRecorrentes)}) + gastos do dia a dia '
                '(${brl(p.diaADia)}).'),
        semSaldo
            ? Numero('Deve sobrar', brl(p.entradas - p.fixas - p.variaveis - p.previstosSaidas))
            : Numero('Saldo no fim do mês', brl(p.saldoFim),
                sub: p.saldoFim < 0 ? 'negativo' : null, corSub: corAlerta(context)),
      ]),
      const SizedBox(height: 6),
      if (p.negativoEm != null && !semSaldo)
        Text(
            '⚠️ Pela projeção, o saldo fica negativo a partir do dia ${_dm(p.negativoEm!)}. O pior dia é '
            '${_dm(p.menor!.$1)} (${brl(p.menor!.$2)}).',
            style: TextStyle(color: corAlerta(context), fontWeight: FontWeight.w600))
      else if (p.poupanca > 0)
        Text('✅ Pela projeção o mês fecha no azul, guardando ${brl(p.poupanca)}.',
            style: TextStyle(color: corOk(context), fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Row(children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('🗓️ Calendário')),
            ButtonSegment(value: true, label: Text('🧾 O que deve cair em cada dia')),
          ],
          selected: {_lista},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _lista = v.first),
        ),
        const SizedBox(width: 8),
        const Interrogacao('🔒 Fixa: conta de valor quase igual todo mês (aluguel, internet, plano…). 🔀 Variável: se '
            'repete, mas o valor muda (fatura do cartão, luz…). Você escolhe quais categorias são sempre fixas em '
            'Categorias.'),
        const Spacer(),
        if (p.sugestoes.isNotEmpty)
          OutlinedButton(
              onPressed: () => _sugestoesPc(context, p),
              child: Text('💡 Sugestões fora da projeção: ${p.sugestoes.length} (${brl(totalSug)})')),
      ]),
      const SizedBox(height: 8),
      if (_lista)
        Expanded(child: _tabelaPrevisao(p))
      else
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: _GradePc(p.dias,
                  semSaldo: semSaldo,
                  projetado: true,
                  escolhido: doDia.dia,
                  aoTocar: (d) => setState(() => _dia = d)),
            ),
            const SizedBox(width: 14),
            SizedBox(
                width: 370,
                child: _painelDoDia(context, p.dias, doDia,
                    rotuloSaldo: semSaldo ? null : 'Saldo previsto', soPrevisto: true)),
          ]),
        ),
      const SizedBox(height: 4),
      if (!_lista)
        Text(
            'Quadrinhos tracejados = projeção, não aconteceu ainda. Sabe de algo que vai entrar ou sair? Clique no dia '
            '(ou escolha na lista ao lado) e adicione: a projeção já conta com ele.'
            '${p.diaADia > 0 ? ' Os gastos do dia a dia (cerca de ${brl(p.diaADia / p.dias.length)} por dia) não aparecem em cada quadrinho, mas já estão descontados do saldo.' : ''}',
            style: t.bodySmall),
      if (p.grandes.isNotEmpty && !_lista)
        Text(
            'Ficaram de fora por serem compras grandes que não se repetem: '
            '${p.grandes.take(4).map((l) => '${nomeCurto(l.descricao)} (${brl(l.valor)}, ${_dm(l.data)})').join(', ')}. '
            'Se alguma vai acontecer de novo, clique no dia e adicione.',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.bodySmall),
      if (p.outrasEntradasMedia > 0 && _lista)
        Text('Ficaram de fora ${brl(p.outrasEntradasMedia)} por mês, em média, de entradas que não se repetem.',
            style: t.bodySmall),
    ]);
  }

  Widget _tabelaPrevisao(Projecao p) {
    String grupo(String g) => '${_grupos[g]!.$1} ${_grupos[g]!.$2}';
    final linhas = <({int dia, String conta, String quando, String tipo, String categoria, double valor, String antes})>[
      for (final r in p.recorrentes)
        (
          dia: r.dia,
          conta: r.nome,
          quando: r.quando.isEmpty ? 'dia de costume' : r.quando,
          tipo: grupo(r.grupo),
          categoria: r.categoria,
          valor: r.comSinal,
          antes: '${r.minimo == r.maximo ? brl(r.minimo) : '${brl(r.minimo)} a ${brl(r.maximo)}'} '
              '(${r.meses} de ${r.deMeses} meses)'
        ),
      for (final x in p.postos)
        (
          dia: x.data.day,
          conta: x.descricao,
          quando: x.fatura ? 'fatura importada' : 'você anotou',
          tipo: x.fatura ? '💳 Fatura' : '🗓️ Você colocou',
          categoria: x.categoria,
          valor: x.comSinal,
          antes: '—'
        ),
    ]..sort((a, b) => a.dia.compareTo(b.dia));
    if (p.diaADia > 0) {
      linhas.add((
        dia: 99,
        conta: 'Gastos do dia a dia (média, todo dia)',
        quando: 'todo dia',
        tipo: grupo('variavel'),
        categoria: p.diaADiaPorCategoria.take(3).map((c) => c.$1).join(', '),
        valor: -p.diaADia,
        antes: '${brl(p.diaADia / p.dias.length)} por dia'
      ));
    }
    return TabelaEmPaginas(
        titulos: const ['Dia', 'Conta', 'Quando', 'Tipo', 'Categoria', 'Valor', 'Nos últimos meses'],
        larguras: const [70, -5, -3, -2, -3, -2, -6],
        total: linhas.length,
        chaves: {
          0: (i) => linhas[i].dia,
          1: (i) => linhas[i].conta.toLowerCase(),
          2: (i) => linhas[i].quando,
          3: (i) => linhas[i].tipo,
          4: (i) => linhas[i].categoria,
          5: (i) => linhas[i].valor,
        },
        linha: (i) {
          final l = linhas[i];
          return [
            celula(l.dia == 99 ? 'todo dia' : l.dia.toString().padLeft(2, '0')),
            celula(l.conta),
            celula(l.quando),
            celula(l.tipo),
            celula(l.categoria),
            celula(brl(l.valor)),
            celula(l.antes),
          ];
        });
  }

  /// Já se repetiram, mas não vieram nos 2 últimos meses: a pessoa marca o que quer incluir.
  Future<void> _sugestoesPc(BuildContext context, Projecao p) async {
    final e = EstadoScope.of(context);
    final marcadas = <int>{};
    final s = p.sugestoes;
    await abrirPainel<void>(
      context: context,
      largura: 760,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('💡 Sugestões fora da projeção: ${s.length}', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('Já se repetiram, mas não vieram nos 2 últimos meses, então não entram nas contas. Marque o que '
                'vai acontecer de novo e clique em incluir.'),
            const SizedBox(height: 10),
            SizedBox(
              height: ((s.length + 1) * 40.0 + 4).clamp(90.0, 360.0),
              child: TabelaEmPaginas(
                  titulos: const ['Incluir', 'Dia', 'Conta', 'Valor', 'Veio em'],
                  larguras: const [80, 60, -5, -2, -2],
                  total: s.length,
                  chaves: {1: (i) => s[i].dia, 2: (i) => s[i].nome, 3: (i) => s[i].valor, 4: (i) => s[i].meses},
                  linha: (i) => [
                        Checkbox(
                            value: marcadas.contains(i),
                            onChanged: (v) => set(() => v! ? marcadas.add(i) : marcadas.remove(i))),
                        celula('${s[i].dia}'),
                        celula(s[i].nome),
                        celula(brl(s[i].valor)),
                        celula('${s[i].meses} de ${s[i].deMeses} meses'),
                      ]),
            ),
            const SizedBox(height: 10),
            Row(children: [
              FilledButton(
                  onPressed: marcadas.isEmpty
                      ? null
                      : () async {
                          for (final i in marcadas) {
                            await e.banco.salvarPrevisto(Previsto(
                                data: DateTime(p.ano, p.mes, s[i].dia), descricao: s[i].nome, valor: s[i].valor,
                                tipo: 'saida', categoria: s[i].categoria, contaId: e.contaId));
                          }
                          if (c.mounted) Navigator.pop(c);
                          e.mudou();
                        },
                  child: const Text('Incluir na projeção')),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar')),
            ]),
          ]),
        ),
      ),
    );
  }
}

String _dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
String _diaSemana(DateTime d) =>
    const ['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'][d.weekday - 1];

class _Aviso extends StatelessWidget {
  const _Aviso(this.texto);
  final String texto;
  @override
  Widget build(BuildContext context) => Card(
        color: corAlerta(context).withValues(alpha: .12),
        margin: const EdgeInsets.only(top: 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            const Text('⚠️'),
            const SizedBox(width: 8),
            Expanded(child: Text(texto)),
          ]),
        ),
      );
}

class _Totais extends StatelessWidget {
  const _Totais(this.itens);
  final List<(String, double, Color?)> itens;
  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          child: Wrap(
            alignment: WrapAlignment.spaceAround,
            runSpacing: 8,
            children: [
              for (final (rotulo, valor, cor) in itens)
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 90),
                  child: Column(children: [
                    Text(rotulo, style: Theme.of(context).textTheme.labelMedium),
                    FittedBox(
                      child: Text(brl(valor),
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(color: cor, fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ),
            ],
          ),
        ),
      );
}

/// Grade do mês (domingo a sábado), com legenda: ▲ entrou, ▼ saiu e o saldo no fim do dia.
class _Grade extends StatelessWidget {
  const _Grade(this.dias,
      {this.hoje, this.escolhido, this.projetado = false, this.semSaldo = false, required this.aoTocar});
  final bool semSaldo;
  final List<DiaCalendario> dias;
  final DateTime? hoje, escolhido;
  final bool projetado;
  final ValueChanged<DateTime> aoTocar;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final largo = telaLarga(context);
    final antes = dias.first.dia.weekday % 7; // domingo = 0
    final celulas = <Widget>[
      for (var k = 0; k < antes; k++) const SizedBox.shrink(),
      for (final d in dias) _celula(context, d, cores, largo),
    ];
    final negrito = Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700);
    Widget amostra(Color fundo, Color? letra) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(4)),
        child: Text('saldo', style: negrito?.copyWith(color: letra)));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(spacing: 14, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.arrow_upward, size: 16, color: corEntrada(context)),
            Text(' entrou', style: negrito?.copyWith(color: corEntrada(context))),
          ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.arrow_downward, size: 16, color: corAlerta(context)),
            Text(' saiu', style: negrito?.copyWith(color: corAlerta(context))),
          ]),
          if (dias.any((d) => d.atrasadas.isNotEmpty))
            Text('⚠ atrasada', style: negrito?.copyWith(color: corAlerta(context))),
          if (dias.any((d) => d.pagas.isNotEmpty))
            Text('✓ paga', style: negrito?.copyWith(color: corOk(context))),
          if (!semSaldo) Row(mainAxisSize: MainAxisSize.min, children: [
            amostra(cores.surfaceContainerHighest, null),
            Flexible(child: Text(' quanto fica no fim do dia', style: Theme.of(context).textTheme.labelMedium)),
          ]),
          if (!semSaldo) Row(mainAxisSize: MainAxisSize.min, children: [
            amostra(corAlerta(context).withValues(alpha: .2), corAlerta(context)),
            Flexible(child: Text(' ficou negativo', style: Theme.of(context).textTheme.labelMedium)),
          ]),
        ]),
      ),
      Row(children: [
        for (final s in _semana)
          Expanded(
              child: Center(
                  child: Text(s, style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)))),
      ]),
      const SizedBox(height: 4),
      GridView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        // altura pela letra: com letra grande o quadrinho cresce junto
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 3,
            crossAxisSpacing: 3,
            mainAxisExtent: MediaQuery.textScalerOf(context).scale(largo ? 96 : 76) + 8),
        children: celulas,
      ),
    ]);
  }

  String _curto(double v, bool largo) => largo ? curtoCal(v) : curtoCal(v).replaceAll(' mil', 'k');

  Widget _valor(BuildContext context, IconData seta, String texto, Color cor) => FittedBox(
      alignment: Alignment.centerLeft,
      fit: BoxFit.scaleDown,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(seta, size: 12, color: cor),
        Text(texto,
            maxLines: 1,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: cor, fontWeight: FontWeight.w700)),
      ]));

  Widget _celula(BuildContext context, DiaCalendario d, ColorScheme cores, bool largo) {
    final eHoje = hoje != null && d.dia == hoje;
    final eEscolhido = escolhido != null && d.dia == escolhido;
    final saldo = semSaldo ? null : d.saldo;
    final txt = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: 'Dia ${d.dia.day}${saldo == null ? '' : ', saldo ${brl(saldo)}'}',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => aoTocar(d.dia),
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: eEscolhido ? cores.primaryContainer.withValues(alpha: .5) : null,
            border: Border.all(
                color: eHoje ? cores.primary : cores.outlineVariant,
                width: eHoje ? 2 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                  child: Text('${d.dia.day}',
                      maxLines: 1, softWrap: false, style: txt.labelMedium?.copyWith(fontWeight: FontWeight.w700))),
              // tamanho fixo: com letra grande o número do dia precisa caber ao lado
              if (d.atrasadas.isNotEmpty)
                Icon(Icons.warning_rounded, size: 12, color: corAlerta(context))
              else if (d.pagas.isNotEmpty)
                Icon(Icons.check_circle, size: 12, color: corOk(context)),
            ]),
            if (d.entradas > 0) _valor(context, Icons.arrow_upward, _curto(d.entradas, largo), corEntrada(context)),
            // na projeção a média do dia a dia não aparece em cada quadrinho (já está no saldo)
            if (d.saidas - d.variavelDoDia >= .5)
              _valor(context, Icons.arrow_downward, _curto(d.saidas - d.variavelDoDia, largo), corAlerta(context)),
            const Spacer(),
            if (saldo != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                decoration: BoxDecoration(
                    color: saldo < 0 ? corAlerta(context).withValues(alpha: .2) : cores.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4)),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(largo ? 'saldo ${curtoCal(saldo)}' : _curto(saldo, false),
                      maxLines: 1,
                      style: txt.labelMedium?.copyWith(
                          color: saldo < 0 ? corAlerta(context) : null, fontWeight: FontWeight.w700)),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// A grade do programa: ▲ entrou, ▼ saiu, o quadro "saldo", dias por vir tracejados. Ocupa a altura que houver.
class _GradePc extends StatelessWidget {
  const _GradePc(this.dias,
      {this.hoje, this.escolhido, this.projetado = false, this.semSaldo = false, required this.aoTocar});
  final List<DiaCalendario> dias;
  final DateTime? hoje, escolhido;
  final bool projetado, semSaldo;
  final ValueChanged<DateTime> aoTocar;

  static const _verde = Color(0xFF00A383), _vermelho = Color(0xFFE5534B);

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final neutro = cores.onSurface.withValues(alpha: .09);
    Widget amostra(Color fundo, Color? letra) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(5)),
        child: Text('saldo', style: TextStyle(color: letra, fontWeight: FontWeight.w700)));
    final antes = dias.first.dia.weekday % 7; // domingo = 0
    final semanas = ((antes + dias.length) / 7).ceil();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 18, runSpacing: 4, children: [
        const Text('▲ entrou', style: TextStyle(color: _verde, fontWeight: FontWeight.w700)),
        const Text('▼ saiu', style: TextStyle(color: _vermelho, fontWeight: FontWeight.w700)),
        if (!semSaldo)
          Row(mainAxisSize: MainAxisSize.min, children: [amostra(neutro, null), const Text(' quanto fica no fim do dia')]),
        if (!semSaldo)
          Row(mainAxisSize: MainAxisSize.min,
              children: [amostra(_vermelho.withValues(alpha: .25), _vermelho), const Text(' ficou negativo')]),
        if (dias.any((d) => d.atrasadas.isNotEmpty))
          const Text('⚠ atrasada', style: TextStyle(color: _vermelho, fontWeight: FontWeight.w700)),
        if (dias.any((d) => d.pagas.isNotEmpty))
          const Text('✓ paga, falta no extrato', style: TextStyle(color: _verde, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 4),
      Row(children: [
        for (final s in const ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'])
          Expanded(child: Center(child: Text(s, style: t.labelLarge))),
      ]),
      const SizedBox(height: 2),
      Expanded(
        child: Column(children: [
          for (var semana = 0; semana < semanas; semana++) ...[
            if (semana > 0) const SizedBox(height: 4),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var k = 0; k < 7; k++) ...[
                  if (k > 0) const SizedBox(width: 4),
                  Expanded(
                    child: semana * 7 + k < antes || semana * 7 + k - antes >= dias.length
                        ? const SizedBox.shrink()
                        : _celula(context, dias[semana * 7 + k - antes], neutro),
                  ),
                ],
              ]),
            ),
          ],
        ]),
      ),
    ]);
  }

  Widget _celula(BuildContext context, DiaCalendario d, Color neutro) {
    final cores = Theme.of(context).colorScheme;
    final eHoje = hoje != null && d.dia == hoje;
    final eEscolhido = escolhido != null && d.dia == escolhido;
    final tracejado = projetado || d.projetado;
    final saldo = semSaldo ? null : d.saldo;
    final saidas = d.saidas - d.variavelDoDia;
    const forte = TextStyle(fontWeight: FontWeight.w700, fontSize: 13, height: 1.2);
    final ent = d.entradas > 0 ? Text('▲ ${curtoCal(d.entradas)}', maxLines: 1, style: forte.copyWith(color: _verde)) : null;
    final sai = saidas >= .5 ? Text('▼ ${curtoCal(saidas)}', maxLines: 1, style: forte.copyWith(color: _vermelho)) : null;
    final numero = Text('${d.dia.day}', style: forte.copyWith(color: cores.onSurface.withValues(alpha: .75)));
    final nA = d.atrasadas.length, nP = d.pagas.length;
    final atr = nA == 0
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: BoxDecoration(color: _vermelho, borderRadius: BorderRadius.circular(5)),
            child: Text('⚠ $nA ${nA == 1 ? 'atrasada' : 'atrasadas'}', style: forte.copyWith(color: Colors.white)));
    final paga = nP == 0 ? null : Text('✓ $nP ${nP == 1 ? 'paga' : 'pagas'}', style: forte.copyWith(color: _verde));
    final borda = eEscolhido ? const Color(0xFFF47230) : eHoje ? const Color(0xFF257DE0) : null;
    return Semantics(
      button: true,
      label: 'Dia ${d.dia.day}${saldo == null ? '' : ', saldo ${brl(saldo)}'}',
      child: Tooltip(
        message: 'Ver ${_dm(d.dia)}',
        waitDuration: const Duration(milliseconds: 600),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => aoTocar(d.dia),
          child: CustomPaint(
            foregroundPainter: _Borda(borda ?? cores.outline.withValues(alpha: .5),
                grossa: borda != null, tracejada: tracejado && borda == null),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 3, 6, 3),
              child: LayoutBuilder(builder: (context, lim) {
                // quadrinho baixo: entrou e saiu vão ao lado do número, para a letra não encolher
                final baixo = lim.maxHeight < 86;
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topLeft,
                      child: baixo
                          ? Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              numero,
                              const SizedBox(width: 6),
                              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [?atr, ?paga, ?ent, ?sai]),
                            ])
                          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [numero, ?atr, ?paga, ?ent, ?sai]),
                    ),
                  ),
                  if (saldo != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                          color: saldo < 0 ? _vermelho.withValues(alpha: .25) : neutro,
                          borderRadius: BorderRadius.circular(6)),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('saldo ${curtoCal(saldo)}',
                            maxLines: 1, style: forte.copyWith(color: saldo < 0 ? _vermelho : null)),
                      ),
                    ),
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class _Borda extends CustomPainter {
  const _Borda(this.cor, {required this.grossa, required this.tracejada});
  final Color cor;
  final bool grossa, tracejada;

  @override
  void paint(Canvas canvas, Size size) {
    final pincel = Paint()
      ..color = cor
      ..style = PaintingStyle.stroke
      ..strokeWidth = grossa ? 2 : 1;
    final forma = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(.5), const Radius.circular(8)));
    if (!tracejada) {
      canvas.drawPath(forma, pincel);
      return;
    }
    for (final m in forma.computeMetrics()) {
      for (var x = 0.0; x < m.length; x += 8) {
        canvas.drawPath(m.extractPath(x, x + 4), pincel);
      }
    }
  }

  @override
  bool shouldRepaint(_Borda a) => a.cor != cor || a.grossa != grossa || a.tracejada != tracejada;
}
