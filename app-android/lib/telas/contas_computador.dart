// Ajustes › Contas no computador, como a página Contas do programa.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../conferencia.dart';
import '../estado.dart';
import '../formato.dart';
import 'comum.dart';
import 'contas.dart';
import 'quadros.dart';

class ContasComputador extends StatefulWidget {
  const ContasComputador({super.key});
  @override
  State<ContasComputador> createState() => _ContasComputadorState();
}

class _ContasComputadorState extends State<ContasComputador> {
  final _nomes = <int, String>{}; // nome digitado e ainda não salvo
  final _nova = TextEditingController();
  int _pagina = 0;

  Future<void> _salvar(Estado e, Conta c, String nome) async {
    try {
      await e.banco.salvarConta(
          Conta(id: c.id, nome: nome, banco: c.banco, numero: c.numero, saldo: c.saldo, saldoData: c.saldoData));
      _nomes.remove(c.id);
      e.mudou();
      if (mounted) avisar(context, c.id == null ? '✅ Conta ${nome.trim()} criada.' : '✅ Nome salvo.');
    } catch (x) {
      if (mounted) avisar(context, x);
    }
  }

  Future<void> _criar(Estado e) async {
    final nome = _nova.text.trim();
    if (nome.isEmpty) return avisar(context, 'Dê um nome para a conta.');
    await _salvar(e, const Conta(nome: ''), nome);
    _nova.clear();
  }

  Future<void> _excluir(Estado e, Conta c) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
              title: Text('Excluir a conta ${c.nome}?'),
              content: const Text('Os lançamentos continuam no app, só deixam de ter conta.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Excluir conta')),
              ],
            ));
    if (ok != true) return;
    await e.banco.excluirConta(c.id!);
    if (e.contaId == c.id) e.filtrarConta(null);
    e.mudou();
  }

  Future<void> _informarSaldo(Estado e, List<Conta> contas) async {
    var conta = contas.first;
    final valor = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        scrollable: true,
        title: const Text('🏦 Informar o saldo de hoje da conta'),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<int>(
              initialValue: conta.id,
              decoration: const InputDecoration(labelText: 'Conta'),
              items: [for (final c in contas) DropdownMenuItem(value: c.id, child: Text(c.nome))],
              onChanged: (v) => conta = contas.firstWhere((c) => c.id == v),
            ),
            TextField(
              controller: valor,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: 'Quanto tem hoje nela (R\$)',
                  helperText: 'Pode ser negativo, se estiver no cheque especial.'),
              onSubmitted: (_) => Navigator.pop(d, true),
            ),
            const SizedBox(height: 12),
            const Text('Coloque o saldo que aparece agora no app do banco. O calendário calcula os outros dias a '
                'partir dele, com os lançamentos importados.'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Salvar saldo')),
        ],
      ),
    );
    final v = lerValor(valor.text);
    if (ok != true) return;
    if (v == null) {
      if (mounted) avisar(context, 'Digite o valor, por exemplo 1.234,56.');
      return;
    }
    final h = DateTime.now();
    await e.banco.salvarConta(Conta(
        id: conta.id,
        nome: conta.nome,
        banco: conta.banco,
        numero: conta.numero,
        saldo: v,
        saldoData: DateTime(h.year, h.month, h.day)));
    e.mudou();
    if (mounted) avisar(context, '✅ Saldo guardado.');
  }

  Widget _conta(Estado e, Conta c, int quantos) {
    final pequeno = Theme.of(context).textTheme.bodySmall;
    final nome = _nomes[c.id] ?? c.nome;
    final detalhe = [
      if (c.banco.isNotEmpty) c.banco,
      if (c.numero.isNotEmpty) 'conta ${c.numero}',
      '$quantos lançamento(s)',
    ].join(' · ');
    return Container(
      decoration: bordaQuadro(context),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            flex: 3,
            child: TextFormField(
              key: ValueKey('${c.id}-${c.nome}'),
              initialValue: nome,
              decoration: const InputDecoration(labelText: 'Nome', isDense: true, border: OutlineInputBorder()),
              onChanged: (t) => setState(() => _nomes[c.id!] = t),
              onFieldSubmitted: (t) => _salvar(e, c, t),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: Text(detalhe, style: pequeno, maxLines: 2, overflow: TextOverflow.ellipsis)),
          if (nome.trim() != c.nome) FilledButton(onPressed: () => _salvar(e, c, nome), child: const Text('Salvar')),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: () => _excluir(e, c), child: const Text('Excluir')),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: FutureBuilder<Conferencia?>(
            future: e.banco.conferirSaldo(c.id!),
            builder: (context, s) {
              if (s.connectionState != ConnectionState.done && !s.hasData) return const SizedBox.shrink();
              final r = s.data;
              if (r == null) {
                return Text('🔎 Para conferir: informe o saldo de hoje (abaixo) ou importe mais um extrato com saldo.',
                    style: pequeno);
              }
              // o que não couber aparece na janela
              return InkWell(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (d) => AlertDialog(
                    scrollable: true,
                    title: Text(c.nome),
                    content: SizedBox(width: 560, child: ResultadoConferencia(r)),
                    actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Fechar'))],
                  ),
                ),
                child: ClipRect(
                  child: OverflowBox(
                      alignment: Alignment.topLeft,
                      maxHeight: double.infinity,
                      child: SizedBox(width: double.infinity, child: ResultadoConferencia(r))),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return FutureBuilder(
      future: Future.wait([e.banco.contas(), e.banco.lancamentosPorConta()]),
      builder: (c, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final contas = s.data![0] as List<Conta>;
        final quantos = s.data![1] as Map<int, int>;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const TituloPagina('Contas'),
            const SizedBox(height: 12),
            if (contas.isEmpty)
              const Text('🏦 Ainda não há contas. Elas aparecem sozinhas quando você importa o extrato de um banco. '
                  'Também dá para criar uma abaixo, por exemplo Dinheiro ou Carteira.'),
            Expanded(
              child: LayoutBuilder(builder: (context, lim) {
                const alto = 148.0, vao = 12.0, barra = 44.0;
                var linhas = ((lim.maxHeight + vao) / (alto + vao)).floor();
                if (contas.length > linhas * 2) linhas = ((lim.maxHeight - barra + vao) / (alto + vao)).floor();
                if (linhas < 1) linhas = 1;
                final cabem = linhas * 2;
                final paginas = contas.isEmpty ? 1 : (contas.length / cabem).ceil();
                final atual = _pagina < paginas ? _pagina : paginas - 1;
                final visiveis = contas.skip(atual * cabem).take(cabem).toList();
                return Column(children: [
                  for (var i = 0; i < visiveis.length; i += 2)
                    Padding(
                      padding: const EdgeInsets.only(bottom: vao),
                      child: SizedBox(
                        height: alto,
                        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Expanded(child: _conta(e, visiveis[i], quantos[visiveis[i].id] ?? 0)),
                          const SizedBox(width: vao),
                          Expanded(
                              child: i + 1 < visiveis.length
                                  ? _conta(e, visiveis[i + 1], quantos[visiveis[i + 1].id] ?? 0)
                                  : const SizedBox.shrink()),
                        ]),
                      ),
                    ),
                  if (paginas > 1)
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      IconButton(
                          onPressed: atual > 0 ? () => setState(() => _pagina = atual - 1) : null,
                          icon: const Icon(Icons.chevron_left)),
                      Text('${atual + 1} de $paginas'),
                      IconButton(
                          onPressed: atual < paginas - 1 ? () => setState(() => _pagina = atual + 1) : null,
                          icon: const Icon(Icons.chevron_right)),
                    ]),
                ]);
              }),
            ),
            const SizedBox(height: 12),
            Row(children: [
              if (contas.isNotEmpty) ...[
                OutlinedButton(
                    onPressed: () => _informarSaldo(e, contas),
                    child: const Text('🏦 Informar o saldo de hoje da conta')),
                const SizedBox(width: 32),
              ],
              Expanded(
                child: TextField(
                  controller: _nova,
                  decoration: const InputDecoration(
                      labelText: 'Nova conta',
                      hintText: 'Ex.: Dinheiro, Caixa da Vó',
                      isDense: true,
                      border: OutlineInputBorder()),
                  onSubmitted: (_) => _criar(e),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(onPressed: () => _criar(e), child: const Text('Criar conta')),
            ]),
          ]),
        );
      },
    );
  }
}
