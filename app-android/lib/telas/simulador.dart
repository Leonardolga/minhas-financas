import 'package:material_ui/material_ui.dart';

import '../cores.dart';
import '../estado.dart';
import '../formato.dart';
import '../simulador.dart';
import 'como_usar.dart';
import 'comum.dart';

const _azul = Color(0xFF257DE0);

/// "Posso comprar?": o saldo dos próximos meses sem e com uma compra parcelada. Nada é gravado.
class TelaSimulador extends StatefulWidget {
  const TelaSimulador({super.key, this.hoje});
  final DateTime? hoje; // nos testes

  @override
  State<TelaSimulador> createState() => _TelaSimuladorState();
}

class _TelaSimuladorState extends State<TelaSimulador> {
  final _valor = TextEditingController(), _parcelas = TextEditingController(text: '1'), _saldo = TextEditingController();
  int _primeira = 1; // meses depois do mês de hoje
  int _bloco = 0;
  Object? _chave; // só recalcula a previsão quando muda o número de meses, a conta ou os dados
  Future<BaseDaSimulacao?>? _base;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chave = null; // os dados mudaram (o app avisa): calcula de novo
  }

  @override
  void dispose() {
    _valor.dispose();
    _parcelas.dispose();
    _saldo.dispose();
    super.dispose();
  }

  String _nome((int, int) m) => '${meses[m.$2 - 1].toLowerCase()}/${m.$1}';
  String _curto((int, int) m) => '${meses[m.$2 - 1].substring(0, 3).toLowerCase()}/${'${m.$1 % 100}'.padLeft(2, '0')}';
  String _inteiro(double v) => brl(v.roundToDouble()).replaceAll(RegExp(r'R\$\s*|,00'), '');

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final hoje = widget.hoje ?? DateTime.now();
    final parcelas = (int.tryParse(_parcelas.text) ?? 1).clamp(1, maxParcelas);
    final primeira = somarMeses(hoje.year, hoje.month, _primeira);
    final n = mesesDaCompra(parcelas, primeira, hoje);
    final chave = (n, e.contaId);
    if (chave != _chave) {
      _chave = chave;
      _base = baseDaSimulacao(e.banco, hoje, n: n, contaId: e.contaId);
    }
    return FutureBuilder(
      future: _base,
      builder: (context, s) {
        if (!s.hasData) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          return const Vazio('🛒', 'Ainda não dá para simular',
              'O app precisa de pelo menos um mês completo de lançamentos.');
        }
        final base = s.data!;
        final valor = lerValor(_valor.text) ?? 0;
        final r = valor > 0
            ? simularCompra(base, valor, parcelas, primeira, (hoje.year, hoje.month),
                saldo: lerValor(_saldo.text))
            : null;
        return LayoutBuilder(builder: (context, lim) {
          final largo = lim.maxWidth >= 800;
          Widget campo(Widget w) => SizedBox(width: largo ? 230 : lim.maxWidth - 32, child: w);
          return ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: Text('Posso comprar?', style: Theme.of(context).textTheme.headlineSmall)),
              const ComoUsar('simulador'),
            ]),
            const Text('Simule uma compra parcelada. Nada aqui é gravado nos seus lançamentos.'),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              campo(TextField(
                  controller: _valor,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Valor da compra (R\$)', border: OutlineInputBorder()),
                  onChanged: (_) => setState(() {}))),
              campo(TextField(
                  controller: _parcelas,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Parcelas (1 = à vista)', border: OutlineInputBorder()),
                  onChanged: (_) => setState(() => _bloco = 0))),
              campo(DropdownButtonFormField<int>(
                  initialValue: _primeira,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'Primeira parcela em', border: OutlineInputBorder()),
                  items: [
                    for (var k = 0; k <= 12; k++)
                      DropdownMenuItem(value: k, child: Text(_nome(somarMeses(hoje.year, hoje.month, k))))
                  ],
                  onChanged: (v) => setState(() {
                        _primeira = v!;
                        _bloco = 0;
                      }))),
              campo(TextField(
                  controller: _saldo,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: InputDecoration(
                      labelText: '${base.conta ? 'Saldo' : 'Sobra'} no fim de ${meses[hoje.month - 1].substring(0, 3).toLowerCase()}',
                      hintText: brl(base.saldo),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      helperText: 'Calculado. Digite para trocar.',
                      border: const OutlineInputBorder()),
                  onChanged: (_) => setState(() {}))),
            ]),
            const SizedBox(height: 12),
            if (r == null)
              const Card(
                  child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('🛒 Informe o valor da compra para ver como ficam os próximos meses.')))
            else
              ..._resultado(context, r, valor, parcelas, largo),
          ]);
        });
      },
    );
  }

  List<Widget> _resultado(BuildContext context, Simulacao r, double valor, int parcelas, bool largo) {
    final negativo = corAlerta(context);
    final quanto = parcelas > 1 ? '$parcelas × ${brl(r.parcela)}' : '${brl(valor)} à vista';
    final semNegativo = r.semNegativo;
    final pior = '${dataCurta(r.pior.dia!)}/${r.pior.mes.$1}';
    final ruim = r.primeiroNegativo != null;
    final frase = ruim
        ? '⚠️ $quanto: com essa compra o saldo pode ficar negativo em ${_nome(r.primeiroNegativo!)}. O pior dia é '
            '$pior (${brl(r.pior.menor)}). ${semNegativo != null ? 'Mesmo sem a compra ele já ficaria negativo em ${_nome(semNegativo)}.' : 'Sem a compra ele não fica negativo.'}'
        : '✅ $quanto: o saldo não fica negativo. O dia mais apertado é $pior, com ${brl(r.pior.menor)}.';
    final blocos = [
      for (var i = 0; i < r.meses.length; i += 12)
        r.meses.sublist(i, i + 12 > r.meses.length ? r.meses.length : i + 12)
    ];
    final linhas = blocos[_bloco < blocos.length ? _bloco : 0];
    TextStyle? cor(double v) => v < 0 ? TextStyle(color: negativo, fontWeight: FontWeight.bold) : null;
    Widget celula(String t, {TextStyle? estilo, bool primeiro = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: primeiro ? Alignment.centerLeft : Alignment.centerRight,
              child: Text(t, style: estilo)),
        );
    const negrito = TextStyle(fontWeight: FontWeight.bold);
    return [
      Card(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: ruim ? negativo : corEntrada(context), width: 1.5)),
          child: Padding(padding: const EdgeInsets.all(14), child: Text(frase, style: const TextStyle(fontSize: 17)))),
      if (blocos.length > 1)
        Wrap(spacing: 8, children: [
          for (final (i, b) in blocos.indexed)
            ChoiceChip(
                label: Text('${_curto(b.first.mes)} a ${_curto(b.last.mes)}'),
                selected: linhas == b,
                onSelected: (_) => setState(() => _bloco = i)),
        ]),
      const SizedBox(height: 8),
      const Wrap(spacing: 16, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('- - sem a compra'),
        Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 22, height: 4, child: ColoredBox(color: _azul)),
          SizedBox(width: 6),
          Text('com a compra'),
        ]),
      ]),
      SizedBox(
          height: largo ? 240 : 180,
          child: CustomPaint(
              size: Size.infinite,
              painter: _Grafico([for (final x in linhas) x.sem], [for (final x in linhas) x.com], negativo,
                  Theme.of(context).colorScheme.outline))),
      const SizedBox(height: 8),
      if (largo)
        Table(columnWidths: const {0: FlexColumnWidth(2)}, children: [
          TableRow(children: [
            celula('R\$', estilo: negrito, primeiro: true),
            for (final x in linhas) Align(alignment: Alignment.centerRight, child: celula(_curto(x.mes), estilo: negrito))
          ]),
          TableRow(children: [
            celula('Sem a compra', primeiro: true),
            for (final x in linhas)
              Align(alignment: Alignment.centerRight, child: celula(_inteiro(x.sem), estilo: cor(x.sem)))
          ]),
          TableRow(children: [
            celula('Com a compra', estilo: negrito, primeiro: true),
            for (final x in linhas)
              Align(alignment: Alignment.centerRight, child: celula(_inteiro(x.com), estilo: cor(x.com)))
          ]),
          TableRow(children: [
            celula('Pior dia, com a compra', primeiro: true),
            for (final x in linhas)
              Align(alignment: Alignment.centerRight, child: celula(_inteiro(x.menor), estilo: cor(x.menor)))
          ]),
        ])
      else
        Table(children: [
          TableRow(children: [
            celula('Mês', estilo: negrito, primeiro: true),
            celula('Sem a compra', estilo: negrito),
            celula('Com a compra', estilo: negrito),
            celula('Pior dia', estilo: negrito)
          ]),
          for (final x in linhas)
            TableRow(children: [
              celula(_curto(x.mes), primeiro: true),
              Align(alignment: Alignment.centerRight, child: celula(_inteiro(x.sem), estilo: cor(x.sem))),
              Align(alignment: Alignment.centerRight, child: celula(_inteiro(x.com), estilo: cor(x.com))),
              Align(alignment: Alignment.centerRight, child: celula(_inteiro(x.menor), estilo: cor(x.menor))),
            ]),
        ]),
      const SizedBox(height: 6),
      Text(
          'Sem e com a compra mostram o fim de cada mês. O pior dia conta a parcela como já paga, porque o app não sabe '
          'em que dia ela vai cair.',
          style: Theme.of(context).textTheme.bodySmall),
    ];
  }
}

/// Duas linhas (sem a compra, tracejada; com a compra, azul) e a linha do zero.
class _Grafico extends CustomPainter {
  const _Grafico(this.sem, this.com, this.negativo, this.cinza);
  final List<double> sem, com;
  final Color negativo, cinza;

  @override
  void paint(Canvas canvas, Size size) {
    final todos = [...sem, ...com, 0.0];
    final alto = todos.reduce((a, b) => a > b ? a : b), baixo = todos.reduce((a, b) => a < b ? a : b);
    final faixa = alto - baixo == 0 ? 1.0 : alto - baixo;
    Offset ponto(int i, double v) => Offset(
        // cada ponto fica no meio da sua coluna, como na tabela de baixo
        size.width * (i + 0.5) / sem.length,
        8 + (alto - v) / faixa * (size.height - 16));
    final zero = ponto(0, 0).dy;
    canvas.drawLine(
        Offset(0, zero), Offset(size.width, zero), Paint()..color = negativo..strokeWidth = 1);
    for (final (valores, cor, tracejado) in [(sem, cinza, true), (com, _azul, false)]) {
      final traco = Paint()
        ..color = cor
        ..strokeWidth = 3;
      for (var i = 0; i + 1 < valores.length; i++) {
        final a = ponto(i, valores[i]), b = ponto(i + 1, valores[i + 1]);
        if (!tracejado) {
          canvas.drawLine(a, b, traco);
          continue;
        }
        final d = b - a, n = (d.distance / 12).ceil();
        for (var k = 0; k < n; k++) {
          canvas.drawLine(a + d * (k / n), a + d * ((k + 0.6) / n), traco);
        }
      }
      for (var i = 0; i < valores.length; i++) {
        canvas.drawCircle(ponto(i, valores[i]), 4, Paint()..color = valores[i] < 0 ? negativo : cor);
      }
    }
  }

  @override
  bool shouldRepaint(_Grafico o) => o.sem != sem || o.com != com || o.negativo != negativo;
}
