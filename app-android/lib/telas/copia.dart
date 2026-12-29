import '../perfis.dart';
import '../plataforma.dart';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../copia.dart';
import '../estado.dart';
import '../formato.dart';
import 'comum.dart';

const _cofre = FlutterSecureStorage();

/// Dias desde a última cópia (null = nunca fez).
Future<int?> diasDesdeCopia(Banco b) async {
  final u = await b.config('ultima_copia');
  if (u == null) return null;
  return DateTime.now().difference(DateTime.parse(u)).inDays;
}

/// A pessoa escolheu guardar cópia no Drive e já faz uma semana (ou nunca fez).
Future<bool> lembrarCopia(Banco b) async {
  if (await b.config('copia_modo') != 'drive') return false;
  final d = await diasDesdeCopia(b);
  return d == null || d >= 7;
}

Future<String?> _pedirSenha(BuildContext context, {required bool nova}) {
  final a = TextEditingController(), b = TextEditingController();
  String? erro;
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(nova ? 'Crie a senha da cópia' : 'Senha da cópia'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(nova
              ? 'A cópia sai do celular trancada com esta senha. Anote num lugar seguro: sem ela, '
                  'não dá para abrir a cópia (nem eu consigo).'
              : 'Digite a senha usada quando a cópia foi feita.'),
          TextField(controller: a, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'Senha')),
          if (nova) TextField(controller: b, obscureText: true, decoration: const InputDecoration(labelText: 'Repita a senha')),
          if (erro != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(erro!, style: TextStyle(color: Theme.of(c).colorScheme.error))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              if (nova && a.text.length < 8) return set(() => erro = 'Use pelo menos 8 caracteres.');
              if (nova && a.text != b.text) return set(() => erro = 'As senhas não são iguais.');
              Navigator.pop(c, a.text);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}

Future<T?> _esperando<T>(BuildContext context, String texto, Future<T> Function() f) async {
  final aviso = Navigator.of(context, rootNavigator: true); // o mesmo em que o showDialog abre
  showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(scrollable: true, content: Row(children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(child: Text(texto)),
          ]))));
  try {
    return await f();
  } finally {
    aviso.pop();
  }
}

/// Faz a cópia e abre a tela do Android para escolher onde salvar (ex.: Google Drive).
Future<bool> fazerCopia(BuildContext context, Banco b) async {
  var senha = await _cofre.read(key: 'senha_copia');
  if (senha == null) {
    if (!context.mounted) return false;
    senha = await _pedirSenha(context, nova: true);
    if (senha == null) return false;
    await _cofre.write(key: 'senha_copia', value: senha);
  }
  if (!context.mounted) return false;
  final s = senha;
  final arquivo = await _esperando(context, 'Criptografando...', () async => cifrar(await exportar(b.db), s));
  if (arquivo == null || !context.mounted) return false;
  final h = DateTime.now();
  final nome = 'minhas-financas-${h.year}-${h.month.toString().padLeft(2, '0')}-${h.day.toString().padLeft(2, '0')}.mfbk';
  final uri = await salvarArquivo(context, nome: nome, bytes: arquivo, titulo: 'Onde guardar a cópia');
  if (uri == null) return false;
  await b.definirConfig('ultima_copia', h.toIso8601String());
  if (context.mounted) avisar(context, 'Cópia salva. Ela está criptografada com a sua senha.');
  return true;
}

/// Escolhe um arquivo .mfbk, pede a senha, confirma e troca os dados do perfil aberto.
Future<void> restaurarDeArquivo(BuildContext context, Estado e) async {
  final r = await FilePicker.pickFiles(type: FileType.any);
  if (r.isEmpty || !context.mounted) return;
  final bytes = Uint8List.fromList(await r.single.xFile.readAsBytes());
  if (!context.mounted) return;
  final senha = await _pedirSenha(context, nova: false);
  if (senha == null || !context.mounted) return;
  Map<String, dynamic>? dados;
  try {
    dados = await _esperando(context, 'Abrindo a cópia...', () => decifrar(bytes, senha));
  } catch (erro) {
    if (context.mounted) avisar(context, erro is FormatException ? erro.message : erro);
    return;
  }
  if (dados == null || !context.mounted) return;
  if ((dados['versao'] as int? ?? 0) > Banco.versaoBanco) {
    avisar(context, 'Esta cópia é de uma versão mais nova do app. Atualize o app primeiro.');
    return;
  }
  final n = (dados['lancamentos'] as List).length;
  final criada = DateTime.tryParse(dados['criada'] as String? ?? '');
  final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(scrollable: true, 
            title: Text('Trocar os dados deste $aparelho pela cópia?'),
            content: Text('${dados!['origem'] == 'computador' ? 'O arquivo do computador' : 'A cópia'}'
                '${criada == null ? '' : ' de ${dataLonga(criada)}'} tem ${qtd(n, 'lançamento')}. '
                'Tudo o que está no app agora será substituído.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Restaurar')),
            ],
          ));
  if (ok != true) return;
  await restaurar(e.banco.db, dados);
  await e.banco.carregarIcones();
  await _cofre.write(key: 'senha_copia', value: senha);
  final u = await e.banco.ultimoMesComDados();
  if (u != null) e.irPara(u.$1, u.$2);
  e.mudou();
  if (context.mounted) avisar(context, 'Pronto: dados restaurados.');
}

Future<void> trocarSenhaCopia(BuildContext context) async {
  final nova = await _pedirSenha(context, nova: true);
  if (nova == null) return;
  await _cofre.write(key: 'senha_copia', value: nova);
  if (context.mounted) avisar(context, 'Senha trocada. As próximas cópias usam a senha nova.');
}

class TelaCopia extends StatefulWidget {
  const TelaCopia({super.key});
  @override
  State<TelaCopia> createState() => _TelaCopiaState();
}

class _TelaCopiaState extends State<TelaCopia> {
  /// Computador: as cópias que o app faz sozinho, uma por dia.
  List<Widget> _automaticos(BuildContext context, Estado e) {
    final lista = Banco.backups(perfilAtual.value.arquivo);
    return [
      const SizedBox(height: 24),
      Text('Backup automático', style: Theme.of(context).textTheme.titleMedium),
      Text('Uma cópia por dia, ao abrir o app (as ${Banco.backupsGuardados} últimas), em ${Banco.pastaBackups}. '
          'Só abre neste computador; para guardar em outro lugar, use "Fazer cópia agora".',
          style: Theme.of(context).textTheme.bodySmall),
      for (final (dia, arquivo) in lista)
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: const Icon(Icons.history),
          title: Text(dataLonga(dia)),
          trailing: TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                          scrollable: true,
                          title: Text('Voltar para ${dataLonga(dia)}?'),
                          content: const Text('O que foi lançado depois dessa cópia será perdido.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Voltar')),
                          ],
                        ));
                if (ok != true) return;
                await e.banco.voltarBackup(arquivo);
                e.mudou();
                if (context.mounted) avisar(context, 'Pronto: dados como estavam em ${dataLonga(dia)}.');
              },
              child: const Text('Restaurar')),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const FittedBox(fit: BoxFit.scaleDown, child: Text('Cópia de segurança'))),
      body: Legivel(child: FutureBuilder(
        future: Future.wait([e.banco.config('copia_modo'), diasDesdeCopia(e.banco)]),
        builder: (c, s) {
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final modo = (s.data![0] as String?) ?? 'local';
          final dias = s.data![1] as int?;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text('Onde ficam os seus dados', style: Theme.of(context).textTheme.titleMedium),
            RadioGroup<String>(
              groupValue: modo,
              onChanged: (v) async {
                await e.banco.definirConfig('copia_modo', v!);
                setState(() {});
              },
              child: Column(children: [
                RadioListTile<String>(
                  value: 'local',
                  title: Text('Só neste $aparelho'),
                  subtitle: Text('Criptografado. Se perder ou trocar de $aparelho, os dados vão junto.'),
                ),
                if (!noComputador) const RadioListTile<String>(
                  value: 'drive',
                  title: Text('Celular + cópia no meu Google Drive'),
                  subtitle: Text('Uma vez por semana o app lembra de fazer a cópia. Você escolhe a pasta do seu '
                      'Drive; o arquivo vai criptografado com a sua senha.'),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            Text(dias == null ? 'Nenhuma cópia feita ainda.' : 'Última cópia: ${dias == 0 ? 'hoje' : 'há ${qtd(dias, 'dia')}'}.'),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () async {
                if (await fazerCopia(context, e.banco)) setState(() {});
              },
              icon: const Icon(Icons.cloud_upload_outlined),
              label: const Text('Fazer cópia agora'),
            ),
            const SizedBox(height: 4),
            Text(noComputador
                ? 'Na tela que abrir, escolha a pasta e clique em Salvar.'
                : 'Na tela que abrir, abra o menu lateral e escolha "Drive" (ou outra pasta) e depois em Salvar.'),
            if (Banco.pastaBackups != null) ..._automaticos(context, e),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () => restaurarDeArquivo(context, e),
              icon: const Icon(Icons.restore),
              label: const Text('Restaurar de uma cópia'),
            ),
            const SizedBox(height: 4),
            const Text('Use no celular novo (escolha o arquivo .mfbk no seu Drive) ou para trazer os dados do computador '
                '(lá: Backup e atualizações › Levar para o celular).'),
            const SizedBox(height: 20),
            TextButton.icon(
              onPressed: () => trocarSenhaCopia(context),
              icon: const Icon(Icons.key),
              label: const Text('Trocar a senha da cópia'),
            ),
          ]);
        },
      )),
    );
  }
}
