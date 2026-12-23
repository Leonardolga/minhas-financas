import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import 'comum.dart';

/// Contas por banco, nomes do titular e transferências entre as próprias contas.
class TelaContas extends StatefulWidget {
  const TelaContas({super.key});
  @override
  State<TelaContas> createState() => _TelaContasState();
}

class _TelaContasState extends State<TelaContas> {
  Future<void> _editarConta(Estado e, [Conta? c]) async {
    final nome = TextEditingController(text: c?.nome ?? '');
    final banco = TextEditingController(text: c?.banco ?? '');
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(scrollable: true, 
              title: Text(c == null ? 'Nova conta' : 'Editar conta'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: nome,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Nome', hintText: 'Ex.: Itaú, Nubank')),
                TextField(controller: banco, decoration: const InputDecoration(labelText: 'Banco')),
              ]),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Salvar')),
              ],
            ));
    if (ok != true) return;
    try {
      await e.banco.salvarConta(Conta(
          id: c?.id,
          nome: nome.text,
          banco: banco.text.trim(),
          numero: c?.numero ?? '',
          saldo: c?.saldo,
          saldoData: c?.saldoData));
      e.mudou();
      setState(() {});
    } on ArgumentError catch (x) {
      if (mounted) avisar(context, x);
    }
  }

  Future<void> _excluirConta(Estado e, Conta c) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(scrollable: true, 
              title: Text('Excluir a conta ${c.nome}?'),
              content: const Text('Os lançamentos dela continuam no app, só ficam sem conta.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Excluir')),
              ],
            ));
    if (ok != true) return;
    await e.banco.excluirConta(c.id!);
    if (e.contaId == c.id) e.filtrarConta(null);
    e.mudou();
    setState(() {});
  }

  Future<void> _adicionarNome(Estado e) async {
    final t = TextEditingController();
    final nome = await showDialog<String>(
        context: context,
        builder: (d) => AlertDialog(scrollable: true, 
              title: const Text('Nome do titular'),
              content: TextField(
                  controller: t,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                      hintText: 'Como aparece no PIX', helperText: 'Ex.: o seu nome, como sai no extrato')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(d, t.text), child: const Text('Adicionar')),
              ],
            ));
    if (nome == null || nome.trim().isEmpty) return;
    await e.banco.adicionarNomeInterno(nome);
    e.mudou();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final tema = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Contas')),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _editarConta(e), icon: const Icon(Icons.add), label: const Text('Conta')),
      body: Legivel(child: FutureBuilder(
        future: Future.wait([e.banco.contas(), e.banco.nomesInternos(), e.banco.transferenciasEntreContas()]),
        builder: (c, s) {
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final contas = s.data![0] as List<Conta>;
          final nomes = s.data![1] as List<String>;
          final pares = s.data![2] as List<ParTransferencia>;
          return ListView(padding: const EdgeInsets.only(bottom: 96), children: [
            if (pares.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text('Transferências entre suas contas?', style: tema.titleMedium),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text('Saiu de uma conta e entrou na outra o mesmo valor. Se foi você passando dinheiro '
                    'entre suas contas, confirme: não conta como gasto nem como entrada.'),
              ),
              for (final p in pares)
                Card(
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${brl(p.saida.valor)} · de ${p.saida.conta} para ${p.entrada.conta}', style: tema.titleSmall),
                      Text('${dataCurta(p.saida.data)}: ${p.saida.descricao}\n'
                          '${dataCurta(p.entrada.data)}: ${p.entrada.descricao}'),
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        TextButton(
                            onPressed: () async {
                              await e.banco.descartarTransferencia(p);
                              setState(() {});
                            },
                            child: const Text('Não é')),
                        FilledButton.tonal(
                            onPressed: () async {
                              await e.banco.confirmarTransferencia(p);
                              e.mudou();
                              setState(() {});
                            },
                            child: const Text('É transferência')),
                      ]),
                    ]),
                  ),
                ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text('Suas contas', style: tema.titleMedium),
            ),
            if (contas.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text('Nenhuma conta ainda. Ao importar um extrato, a conta do banco é criada sozinha.'),
              ),
            for (final ct in contas)
              ListTile(
                leading: const CircleAvatar(child: Icon(Icons.account_balance_outlined)),
                title: Text(ct.nome),
                subtitle: Text([
                  if (ct.banco.isNotEmpty && ct.banco != ct.nome) ct.banco,
                  if (ct.numero.isNotEmpty) ct.numero,
                  if (ct.saldo != null) 'saldo ${brl(ct.saldo!)} em ${dataCurta(ct.saldoData!)}',
                ].join(' · ')),
                onTap: () => _editarConta(e, ct),
                trailing: IconButton(
                    tooltip: 'Excluir', icon: const Icon(Icons.delete_outline), onPressed: () => _excluirConta(e, ct)),
              ),
            const Divider(height: 32),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('Nomes do titular', style: tema.titleMedium),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text('PIX e transferências para estes nomes são dinheiro indo para outra conta sua: '
                  'ficam em "Transferência entre contas" e não contam nos totais. O nome do extrato do Itaú '
                  'entra sozinho.'),
            ),
            for (final n in nomes)
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(n),
                trailing: IconButton(
                    tooltip: 'Remover',
                    icon: const Icon(Icons.close),
                    onPressed: () async {
                      await e.banco.removerNomeInterno(n);
                      e.mudou();
                      setState(() {});
                    }),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: TextButton.icon(
                    onPressed: () => _adicionarNome(e),
                    icon: const Icon(Icons.person_add_alt),
                    label: const Text('Adicionar nome')),
              ),
            ),
          ]);
        },
      )),
    );
  }
}
