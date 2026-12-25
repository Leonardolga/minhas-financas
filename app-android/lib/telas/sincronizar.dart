import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../drive.dart';
import '../estado.dart';
import '../perfis.dart';
import 'comum.dart';

/// Ligar a sincronização com o computador: entrar com o Google uma vez e escolher a senha do arquivo.
class TelaSincronizar extends StatefulWidget {
  const TelaSincronizar({super.key});
  @override
  State<TelaSincronizar> createState() => _TelaSincronizarState();
}

class _TelaSincronizarState extends State<TelaSincronizar> {
  final _senha = TextEditingController();
  String? _aviso;
  bool _ligada = false, _ocupado = false, _carregado = false;

  Future<void> _carregar(Estado e) async {
    _carregado = true;
    _senha.text = await e.banco.config('sinc_senha') ?? '';
    _ligada = await e.sinc.ligada();
    if (mounted) setState(() {});
  }

  /// Se não há arquivo com o nome deste perfil mas há outros, a pessoa escolhe (nunca misturar sozinho).
  Future<String?> _qualArquivo(Nuvem drive) async {
    final meu = nomeDoArquivo(perfilAtual.value.nome);
    final nomes = {for (final a in await drive.listar()) a.nome};
    if (nomes.isEmpty || nomes.contains(meu)) return meu;
    if (!mounted) return null;
    String curto(String n) => n.replaceFirst('$prefixoArquivo - ', '').replaceFirst('.mfsync', '');
    return showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('Quais dados são os seus?'), children: [
        for (final n in nomes)
          SimpleDialogOption(onPressed: () => Navigator.pop(c, n), child: Text('Juntar com o perfil "${curto(n)}"')),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, meu), child: const Text('Nenhum: começar um novo')),
      ]),
    );
  }

  Future<void> _entrar(Estado e) async {
    final Banco b = e.banco;
    final senha = _senha.text;
    if (senha.length < 6) {
      setState(() => _aviso = 'Use uma senha com pelo menos 6 caracteres (a mesma do computador).');
      return;
    }
    setState(() {
      _ocupado = true;
      _aviso = null;
    });
    try {
      final drive = await abrirDrive(interativo: true);
      final arquivo = await _qualArquivo(drive);
      if (arquivo == null) return;
      await b.definirConfig('sinc_arquivo', arquivo);
      await b.definirConfig('sinc_senha', senha);
      await b.definirConfig('sinc_google', '1');
      _ligada = true;
      await e.sinc.iniciar();
    } on FalhaSinc catch (x) {
      _aviso = x.texto;
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _desligar(Estado e) async {
    e.sinc.parar();
    await e.banco.definirConfig('sinc_google', '');
    if (mounted) setState(() => _ligada = false);
  }

  Future<void> _trocarSenha(Estado e) async {
    if (_senha.text.length < 6) return;
    await e.banco.definirConfig('sinc_senha', _senha.text);
    await e.sinc.agora();
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    if (!_carregado) _carregar(e);
    final tema = Theme.of(context);
    final rodando = const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
    return Scaffold(
      appBar: AppBar(title: const Text('Sincronizar')),
      body: Legivel(
        child: ListenableBuilder(
          listenable: e.sinc,
          builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: [
            const Text('Entre com o Google uma vez. Depois o celular e o computador se atualizam sozinhos, ao abrir '
                'e depois de cada mudança. Os dados vão num arquivo trancado com a sua senha, numa pasta '
                '"Minhas Finanças" do seu Drive, e o app não enxerga os seus outros arquivos.'),
            const SizedBox(height: 16),
            if (_ligada) ...[
              Text(
                e.sinc.ocupada
                    ? 'Sincronizando...'
                    : e.sinc.erro.isNotEmpty
                        ? e.sinc.erro
                        : e.sinc.quando == null
                            ? 'Ligado.'
                            : 'Ligado. Sincronizado às ${TimeOfDay.fromDateTime(e.sinc.quando!).format(context)}.',
                style: tema.textTheme.titleMedium?.copyWith(
                    color: e.sinc.erro.isEmpty ? tema.colorScheme.primary : tema.colorScheme.error),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: e.sinc.ocupada ? null : e.sinc.agora,
                icon: e.sinc.ocupada ? rodando : const Icon(Icons.sync),
                label: const Text('Sincronizar agora'),
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _senha,
              obscureText: true,
              decoration: const InputDecoration(
                  labelText: 'Senha do arquivo',
                  helperText: 'A mesma no computador',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            if (_ligada) ...[
              OutlinedButton(onPressed: () => _trocarSenha(e), child: const Text('Salvar a senha')),
              TextButton(onPressed: () => _desligar(e), child: const Text('Desligar neste celular')),
            ] else
              FilledButton.icon(
                onPressed: _ocupado ? null : () => _entrar(e),
                icon: _ocupado ? rodando : const Icon(Icons.login),
                label: const Text('Entrar com o Google'),
              ),
            if (_aviso != null) ...[
              const SizedBox(height: 16),
              Text(_aviso!, style: TextStyle(color: tema.colorScheme.error)),
            ],
          ]),
        ),
      ),
    );
  }
}
