import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import '../estado.dart';
import 'painel.dart';
import 'package:material_ui/material_ui.dart';
import '../plataforma.dart';

import '../cores.dart';

import '../banco.dart';
import '../formato.dart';

/// Pede um valor em reais. Devolve null se cancelar; 0 se apagar.
Future<double?> pedirValor(BuildContext context, String titulo, {double? inicial, String? ajuda}) {
  final ctl = TextEditingController(text: inicial == null ? '' : brl(inicial).replaceAll('R\$', '').trim());
  return showDialog<double>(
    context: context,
    builder: (c) => AlertDialog(scrollable: true, 
      title: Text(titulo),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (ajuda != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(ajuda)),
        TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(prefixText: 'R\$ '),
          onSubmitted: (t) => Navigator.pop(c, lerValor(t) ?? 0),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, lerValor(ctl.text) ?? 0), child: const Text('Salvar')),
      ],
    ),
  );
}

void avisar(BuildContext context, Object erro) {
  final msg = erro is ArgumentError ? '${erro.message}' : '$erro';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// Abre o "Salvar como" e grava o arquivo. No Windows um PDF aberto fica travado: avisa em vez de calar.
Future<Uri?> salvarArquivo(BuildContext context,
    {required String nome, required Uint8List bytes, required String titulo, String? tipo}) async {
  try {
    return await FilePicker.saveFile(
        fileName: nome, bytes: bytes, mimeType: tipo ?? 'application/octet-stream', dialogTitle: titulo);
  } on FileSystemException {
    if (context.mounted) {
      avisar(context, 'Não deu para salvar. Se esse arquivo estiver aberto, feche e tente de novo, ou mude o nome.');
    }
    return null;
  }
}

/// Avisa quantos lançamentos iguais mudaram junto, com o botão para deixar só o que a pessoa trocou.
void avisarIguais(ScaffoldMessengerState m, Banco b, VoidCallback mudou) {
  final feitos = List.of(b.iguaisFeitos);
  b.iguaisFeitos.clear();
  if (feitos.isEmpty) return;
  final n = feitos.fold<int>(0, (s, f) => s + f.total);
  m.clearSnackBars();
  m.showSnackBar(SnackBar(
    duration: const Duration(seconds: 8),
    persist: false,
    content: Text(n == 1 ? '1 lançamento igual também mudou.' : '$n lançamentos iguais também mudaram.'),
    action: SnackBarAction(
        label: 'Só este',
        onPressed: () async {
          await b.desfazerIguais(feitos);
          mudou();
        }),
  ));
}

/// Num mês ainda sem lançamentos: o caminho de volta para o último que tem.
class BotaoUltimoMes extends StatelessWidget {
  const BotaoUltimoMes(this.e, {super.key});
  final Estado e;
  @override
  Widget build(BuildContext context) => FutureBuilder<(int, int)?>(
        future: e.banco.ultimoMesComDados(),
        builder: (context, s) {
          final u = s.data;
          if (u == null || u == (e.ano, e.mes)) return const SizedBox.shrink();
          return OutlinedButton(
              onPressed: () => e.irPara(u.$1, u.$2),
              child: Text('Ver ${meses[u.$2 - 1].toLowerCase()}/${u.$1}, o último com lançamentos',
                  textAlign: TextAlign.center));
        },
      );
}

class Vazio extends StatelessWidget {
  const Vazio(this.emoji, this.titulo, this.texto, {super.key});
  final String emoji, titulo, texto;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
        child: Column(children: [
          Text(emoji, style: const TextStyle(fontSize: 44)),
          const SizedBox(height: 10),
          Text(titulo, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(texto, textAlign: TextAlign.center),
        ]),
      );
}

/// Barra de progresso com cor: verde até 80%, laranja até 100%, vermelho acima.
class BarraUso extends StatelessWidget {
  const BarraUso(this.fracao, {super.key});
  final double fracao;
  @override
  Widget build(BuildContext context) {
    final cor = fracao > 1 ? corAlerta(context) : fracao > .8 ? corAtencao(context) : corOk(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
          value: fracao.clamp(0, 1).toDouble(), minHeight: 8, color: cor,
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest),
    );
  }
}

/// Título de tela com o mês embaixo, menor (cabe junto com as setas e outros botões).
class TituloComMes extends StatelessWidget {
  const TituloComMes(this.titulo, this.mes, {super.key});
  final String titulo, mes;
  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: noComputador ? Alignment.centerLeft : Alignment.center,
        // no celular: centralizado e do mesmo tamanho em todas as telas
        child: Column(crossAxisAlignment: noComputador ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
          Text(titulo, maxLines: 1, style: noComputador ? null : const TextStyle(fontSize: 18)),
          Text(mes, maxLines: 1, style: noComputador ? Theme.of(context).textTheme.bodySmall : const TextStyle(fontSize: 12)),
        ]),
      );
}

/// Largura máxima confortável para ler (tablet): o conteúdo fica centralizado e o fundo ocupa a tela toda.
const larguraLegivel = 840.0;

/// Tela larga (tablet): menu na lateral em vez da barra de baixo.
bool telaLarga(BuildContext context) => MediaQuery.sizeOf(context).width >= 600;

class Legivel extends StatelessWidget {
  const Legivel({super.key, required this.child, this.largura = larguraLegivel});
  final Widget child;
  final double largura;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: largura), child: child),
    );
  }
}

/// Escolher mês e ano: setas no ano e um botão por mês.
Future<void> escolherMes(BuildContext context, Estado e) async {
  var ano = e.ano;
  await abrirPainel(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(onPressed: () => set(() => ano--), icon: const Icon(Icons.chevron_left)),
              Text('$ano', style: Theme.of(c).textTheme.titleLarge),
              IconButton(onPressed: () => set(() => ano++), icon: const Icon(Icons.chevron_right)),
            ]),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              childAspectRatio: 1.6,
              children: [
                for (var m = 1; m <= 12; m++)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: (ano == e.ano && m == e.mes)
                        ? FilledButton(
                            style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                            onPressed: () => Navigator.pop(c),
                            child: _Mes(meses[m - 1]))
                        : OutlinedButton(
                            onPressed: () {
                              e.irPara(ano, m);
                              Navigator.pop(c);
                            },
                            style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                            child: _Mes(meses[m - 1])),
                  ),
              ],
            ),
          ]),
        ),
      );
    }),
  );
}

/// "Jan", "Fev"... sempre inteiro dentro do botão, mesmo com letra grande.
class _Mes extends StatelessWidget {
  const _Mes(this.nome);
  final String nome;
  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(nome.substring(0, 3), maxLines: 1));
}

/// Toda exclusão pergunta antes.
Future<bool> confirmarExclusao(BuildContext context, String pergunta, {String botao = 'Excluir'}) async =>
    await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              scrollable: true,
              content: Text(pergunta),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(botao)),
              ],
            )) ==
    true;
