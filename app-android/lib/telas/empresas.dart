import 'package:material_ui/material_ui.dart';
import 'comum.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';

/// Gastos antigos em Outras/PIX que a base de empresas reconhece: a pessoa confere antes de mudar.
class TelaEmpresas extends StatefulWidget {
  const TelaEmpresas({super.key});
  @override
  State<TelaEmpresas> createState() => _TelaEmpresasState();
}

class _TelaEmpresasState extends State<TelaEmpresas> {
  List<(Lancamento, Categoria)>? _achados;
  final _fora = <int>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_achados == null) {
      EstadoScope.of(context).banco.reconhecerEmpresas().then((l) {
        if (mounted) setState(() => _achados = l);
      });
    }
  }

  Future<void> _aplicar(Estado e, List<(Lancamento, Categoria)> escolhidos) async {
    await e.banco.aplicarEmpresas(escolhidos);
    e.mudou();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final achados = _achados;
    if (achados == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final escolhidos = achados.where((a) => !_fora.contains(a.$1.id)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Empresas')),
      body: Legivel(child: ListView(padding: const EdgeInsets.only(bottom: 96), children: [
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Pelo nome da empresa, usando os dados públicos da Receita Federal guardados no app. '
              'Nada do seu extrato sai do celular. Desmarque o que não concordar.'),
        ),
        for (final (l, c) in achados)
          CheckboxListTile(
            value: !_fora.contains(l.id),
            onChanged: (v) => setState(() => v == true ? _fora.remove(l.id) : _fora.add(l.id!)),
            title: Text(l.descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text('${dataCurta(l.data)} · ${brl(l.valor)} · ${c.icone} ${c.nome}'),
          ),
        TextButton(
          onPressed: () async {
            await e.banco.definirConfig('empresas_dispensado', '1');
            e.mudou();
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Não mostrar mais'),
        ),
      ])),
      floatingActionButton: escolhidos.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _aplicar(e, escolhidos),
              icon: const Icon(Icons.done_all),
              label: Text('Aplicar em ${escolhidos.length}')),
    );
  }
}
