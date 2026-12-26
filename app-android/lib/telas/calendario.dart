import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../calendario.dart';
import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import 'comum.dart';
import 'editar.dart';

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
        final prox = DateTime(e.ano, e.mes + 1, 1);
        return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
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
                decoration: const InputDecoration(labelText: 'Quanto tem hoje nela', prefixText: 'R\$ ')),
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
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
            semSaldo
                ? '🏦 Para ver o saldo de cada dia, informe o saldo de hoje da conta.'
                : 'Toque num dia para ver os lançamentos.',
            style: Theme.of(context).textTheme.bodySmall),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
            onPressed: () => _informarSaldo(context),
            icon: const Icon(Icons.account_balance),
            label: const Text('Informar o saldo de hoje da conta')),
      ),
      _Grade(cal.dias, semSaldo: semSaldo, hoje: hojeD, escolhido: escolhido, aoTocar: (d) => setState(() => _dia = d)),
      if (!semSaldo && cal.menor != null && cal.menor!.$2 < 0)
        _Aviso('O saldo ficou negativo no mês. O pior dia foi ${_dm(cal.menor!.$1)} (${brl(cal.menor!.$2)}).'),
      const SizedBox(height: 12),
      Text('${_dm(escolhido)} · ${_diaSemana(escolhido)}', style: Theme.of(context).textTheme.titleMedium),
      if (doDia.itens.isEmpty && doDia.postos.isEmpty)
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
      for (final p in doDia.postos) _linhaPrevisto(context, p),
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

  Widget _linhaPrevisto(BuildContext context, Previsto p) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Text(p.esperado ? '🔁' : '🗓️', style: const TextStyle(fontSize: 20)),
        title: Text(p.descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(p.esperado
            ? 'Costuma vir neste dia${p.quando.isEmpty ? '' : ' (${p.quando})'} · ainda não veio'
            : 'Previsto${p.categoria.isEmpty ? '' : ' · ${p.categoria}'} · toque para mudar'),
        trailing: Text(brl(p.comSinal),
            style: TextStyle(fontWeight: FontWeight.w600, color: p.tipo == 'entrada' ? corEntrada(context) : null)),
        onTap: p.esperado ? null : () => _editarPrevisto(context, p.data, p),
      );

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
            TextField(
                controller: valor,
                autofocus: atual == null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Valor', prefixText: 'R\$ ')),
            TextField(
                controller: desc,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'O que é', hintText: 'Ex.: conserto do carro, 13º')),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: cats.any((k) => k.nome == cat) ? cat : null,
              decoration: const InputDecoration(labelText: 'Categoria'),
              items: [for (final k in cats) DropdownMenuItem(value: k.nome, child: Text('${k.icone} ${k.nome}'))],
              onChanged: (v) => cat = v,
            ),
            TextButton.icon(
              icon: const Icon(Icons.event),
              label: Text('Dia: ${_dm(data)}'),
              onPressed: () async {
                final d = await showDatePicker(
                    context: c, initialDate: data, firstDate: DateTime(2000), lastDate: DateTime(2100));
                if (d != null) set(() => data = d);
              },
            ),
          ]),
          actions: [
            if (atual != null) TextButton(onPressed: () => Navigator.pop(c, 'excluir'), child: const Text('Excluir')),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, 'salvar'), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    try {
      if (r == 'excluir') await e.banco.excluirPrevisto(atual!.id!);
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
        ('🔒 Fixas', p.fixas, null),
        ('🔀 Variáveis', p.variaveis, null),
        if (cal.saldoDaConta)
          ('Saldo no fim', p.saldoFim, p.saldoFim >= 0 ? corOk(context) : corAlerta(context))
        else
          ('Deve sobrar', p.entradas - p.fixas - p.variaveis, null),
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
          trailing: Text(brl(r.comSinal),
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: r.tipo == 'entrada' ? corEntrada(context) : null)),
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
            Text('${d.dia.day}', style: txt.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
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
