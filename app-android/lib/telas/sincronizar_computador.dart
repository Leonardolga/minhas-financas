// Ajustes › Sincronizar no computador, como a página "Sincronizar com o celular" do programa.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../drive.dart';
import '../estado.dart';
import '../perfis.dart';
import 'comum.dart';
import 'quadros.dart';

class SincronizarComputador extends StatefulWidget {
  const SincronizarComputador({super.key});
  @override
  State<SincronizarComputador> createState() => _SincronizarComputadorState();
}

class _SincronizarComputadorState extends State<SincronizarComputador> {
  final _senha = TextEditingController();
  bool _ligada = false, _carregado = false, _ocupado = false;
  Completer<void>? _cancelar;
  DateTime? _antes;
  String? _aviso;

  Future<void> _carregar(Estado e) async {
    _carregado = true;
    _senha.text = await e.banco.config('sinc_senha') ?? '';
    _ligada = await e.sinc.ligada();
    _antes = await e.sinc.quandoDesfazer();
    if (mounted) setState(() {});
  }

  /// Com arquivos já no Drive, a pessoa sempre escolhe: juntar mistura os dados dos dois.
  Future<String?> _qualArquivo(Nuvem drive) async {
    final nomes = {for (final a in await drive.listar()) a.nome};
    final meu = nomeDoArquivo(perfilAtual.value.nome);
    if (nomes.isEmpty) return meu;
    final novo = nomes.contains(meu) ? nomeDoArquivo('${perfilAtual.value.nome} (teste)') : meu;
    if (!mounted) return null;
    String curto(String n) => n.replaceFirst('$prefixoArquivo - ', '').replaceFirst('.mfsync', '');
    return showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('Quais dados do Drive são os seus?'), children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: SizedBox(
              width: 460,
              child: Text('Juntar mistura o que está neste app com o que está no arquivo, e o que você mudar aqui '
                  'aparece no programa e no celular que usam o mesmo arquivo.')),
        ),
        for (final n in nomes)
          SimpleDialogOption(onPressed: () => Navigator.pop(c, n), child: Text('Juntar com o perfil "${curto(n)}"')),
        if (!nomes.contains(novo))
          SimpleDialogOption(
              onPressed: () => Navigator.pop(c, novo), child: const Text('Nenhum: começar um novo, só deste app')),
      ]),
    );
  }

  Future<void> _entrar(Estado e) async {
    final senha = _senha.text;
    if (senha.length < 6) {
      setState(() => _aviso = 'Use uma senha com pelo menos 6 caracteres.');
      return;
    }
    final cancelar = Completer<void>();
    setState(() {
      _ocupado = true;
      _cancelar = cancelar;
      _aviso = null;
    });
    try {
      final drive = await abrirDrive(interativo: true, cancelar: cancelar.future);
      final guardado = await e.banco.config('sinc_arquivo');
      // entrando de novo com a sincronização ligada, continua no mesmo arquivo
      final arquivo = _ligada && guardado != null ? guardado : await _qualArquivo(drive);
      if (arquivo == null) return;
      await e.banco.definirConfig('sinc_arquivo', arquivo);
      await e.banco.definirConfig('sinc_senha', senha);
      await e.banco.definirConfig('sinc_google', '1');
      _ligada = true;
      e.sinc.erro = '';
      await e.sinc.iniciar();
      await e.sinc.agora();
    } on FalhaSinc catch (x) {
      _aviso = x.texto;
    } finally {
      _cancelar = null;
      _ocupado = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _desligar(Estado e) async {
    e.sinc.parar();
    await e.banco.definirConfig('sinc_google', '');
    await esquecerGoogle();
    if (mounted) setState(() => _ligada = false);
  }

  Future<void> _desfazer(Estado e) async {
    final q = _antes!;
    String dois(int n) => n.toString().padLeft(2, '0');
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('↩️ Desfazer a última sincronização'),
              content: SizedBox(
                width: 460,
                child: Text('Volta este computador a como estava em ${dois(q.day)}/${dois(q.month)} às '
                    '${dois(q.hour)}:${dois(q.minute)}, antes de receber as mudanças. O que você mudou aqui depois '
                    'disso se perde. A sincronização fica desligada; quando ligar de novo, os dois lados são '
                    'somados e nada é apagado.'),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Desfazer')),
              ],
            ));
    if (ok != true) return;
    try {
      await e.sinc.desfazer();
      _ligada = false;
      _antes = null;
      _aviso = 'Pronto: voltou a como estava antes. A sincronização está desligada.';
    } on FalhaSinc catch (x) {
      _aviso = x.texto;
    } catch (_) {
      _aviso = 'Não deu para desfazer: a senha mudou ou a cópia está incompleta.';
    }
    if (mounted) setState(() {});
  }

  Future<void> _trocarSenha(Estado e) async {
    if (_senha.text.length < 6) return avisar(context, 'Use uma senha com pelo menos 6 caracteres.');
    await e.banco.definirConfig('sinc_senha', _senha.text);
    if (mounted) avisar(context, 'Senha salva.');
    await e.sinc.agora();
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    if (!_carregado) _carregar(e);
    final tema = Theme.of(context);
    const rodando = SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
    String dois(int n) => n.toString().padLeft(2, '0');

    Widget campoSenha(String rotulo) => SizedBox(
          width: 460,
          child: TextField(
            controller: _senha,
            obscureText: true,
            decoration: InputDecoration(
                labelText: rotulo,
                helperText: 'Pelo menos 6 caracteres. A mesma no celular.',
                border: const OutlineInputBorder()),
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: ListenableBuilder(
        listenable: e.sinc,
        builder: (context, _) {
          final q = e.sinc.quando;
          final estado = e.sinc.ocupada
              ? 'Sincronizando...'
              : e.sinc.erro.isNotEmpty
                  ? e.sinc.erro
                  : q == null
                      ? 'Ligado. A primeira sincronização já vai acontecer.'
                      : '✅ Ligado. Última sincronização em ${dois(q.day)}/${dois(q.month)} às '
                          '${dois(q.hour)}:${dois(q.minute)}.';
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const TituloPagina('Sincronizar com o celular'),
            const SizedBox(height: 8),
            Text(
                'Entre com o Google uma vez. Depois o computador e o celular se atualizam sozinhos, ao abrir e '
                'depois de cada mudança. Os dados vão num arquivo trancado com a sua senha, numa pasta "Minhas '
                'Finanças" do seu Drive, e o app não enxerga os seus outros arquivos.',
                style: tema.textTheme.bodySmall),
            const SizedBox(height: 16),
            if (_ligada) ...[
              Container(
                decoration: bordaQuadro(context),
                padding: const EdgeInsets.all(14),
                child: Text(estado,
                    style: tema.textTheme.titleMedium?.copyWith(
                        color: e.sinc.erro.isEmpty ? tema.colorScheme.primary : tema.colorScheme.error)),
              ),
              const SizedBox(height: 16),
              Row(children: [
                FilledButton.icon(
                    onPressed: e.sinc.ocupada ? null : e.sinc.agora,
                    icon: e.sinc.ocupada ? rodando : const Icon(Icons.sync),
                    label: const Text('Sincronizar agora')),
                const SizedBox(width: 12),
                OutlinedButton(onPressed: () => _desligar(e), child: const Text('Desligar neste computador')),
                if (e.sinc.erro.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  OutlinedButton(
                      onPressed: _ocupado ? null : () => _entrar(e), child: const Text('Entrar de novo')),
                ],
              ]),
              const SizedBox(height: 24),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                campoSenha('Senha do arquivo'),
                const SizedBox(width: 12),
                OutlinedButton(onPressed: () => _trocarSenha(e), child: const Text('Salvar a senha')),
              ]),
            ] else
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                campoSenha('Crie uma senha para o arquivo (a mesma no celular)'),
                const SizedBox(width: 12),
                FilledButton.icon(
                    onPressed: _ocupado ? null : () => _entrar(e),
                    icon: _ocupado ? rodando : const Icon(Icons.login),
                    label: const Text('Entrar com o Google')),
              ]),
            if (_cancelar != null) ...[
              const SizedBox(height: 12),
              Row(children: [
                const Text('Conclua o login na aba do navegador que abriu...'),
                const SizedBox(width: 12),
                TextButton(
                    onPressed: () {
                      if (!_cancelar!.isCompleted) _cancelar!.complete();
                    },
                    child: const Text('Cancelar')),
              ]),
            ],
            if (_antes != null) ...[
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                    onPressed: e.sinc.ocupada ? null : () => _desfazer(e),
                    icon: const Icon(Icons.undo),
                    label: const Text('Desfazer a última sincronização')),
              ),
            ],
            if (_aviso != null) ...[const SizedBox(height: 16), Text(_aviso!)],
          ]);
        },
      ),
    );
  }
}
