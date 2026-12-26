// Ajustes › Backup e atualizações no computador, como no programa.
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../estado.dart';
import '../formato.dart';
import '../perfis.dart';
import 'comum.dart';
import 'copia.dart';
import 'quadros.dart';

class BackupComputador extends StatefulWidget {
  const BackupComputador({super.key});
  @override
  State<BackupComputador> createState() => _BackupComputadorState();
}

class _BackupComputadorState extends State<BackupComputador> {
  Future<void> _voltar(Estado e, DateTime dia, dynamic arquivo) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text('Voltar para ${dataLonga(dia)}?'),
              content: const Text('Restaurar troca o perfil aberto pelo conteúdo da cópia escolhida. '
                  'O que foi lançado depois dessa cópia será perdido.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Restaurar')),
              ],
            ));
    if (ok != true) return;
    await e.banco.voltarBackup(arquivo);
    e.mudou();
    if (mounted) avisar(context, 'Pronto: dados como estavam em ${dataLonga(dia)}.');
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    final pequeno = Theme.of(context).textTheme.bodySmall;
    final lista = Banco.backups(perfilAtual.value.arquivo);
    final pasta = Banco.pastaBackups;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const TituloPagina('Backup e atualizações'),
        const SizedBox(height: 8),
        Text(
            'Todo dia, ao abrir o app, é feita uma cópia do perfil aberto (lançamentos, contas, faturas, orçamento, '
            'metas e regras). A cópia continua criptografada e só abre neste computador.',
            style: pequeno),
        const SizedBox(height: 12),
        Numeros([
          Numero('Último backup', lista.isEmpty ? 'nenhum' : dataLonga(lista.first.$1)),
          Numero('Backups guardados', '${lista.length}'),
          const Numero('Guarda os últimos', '${Banco.backupsGuardados}'),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: SelectableText('Pasta: ${pasta ?? '-'}', maxLines: 1)),
          FilledButton(
              onPressed: () async {
                try {
                  if (await e.banco.backupAgora(perfilAtual.value.arquivo)) {
                    setState(() {});
                    if (context.mounted) avisar(context, 'Backup criado.');
                  }
                } catch (x) {
                  if (context.mounted) avisar(context, 'Não consegui fazer o backup: $x');
                }
              },
              child: const Text('💾 Fazer backup agora')),
        ]),
        const SizedBox(height: 14),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Quadro('📱 Levar para o celular',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                        'Gera um arquivo com os dados deste perfil (lançamentos, contas, faturas, orçamento, metas, '
                        'regras) trancado com uma senha sua. No celular: Mais › Cópia de segurança › Restaurar e '
                        'escolha o arquivo. Restaurar troca tudo o que já estava no celular.',
                        style: pequeno),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton(
                          onPressed: () async {
                            await fazerCopia(context, e.banco);
                          },
                          child: const Text('Gerar arquivo')),
                      OutlinedButton(
                          onPressed: () => trocarSenhaCopia(context), child: const Text('🔑 Trocar a senha')),
                    ]),
                    const SizedBox(height: 10),
                    Text(
                        'Passe o arquivo para o celular por cabo USB ou pelo seu Google Drive. Ele está '
                        'criptografado, mas não mande por WhatsApp nem e-mail.',
                        style: pequeno),
                  ])),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Quadro('♻️ Restaurar um backup',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(
                      child: ListaEmPaginas(
                        altura: 40,
                        vazio: 'Ainda não há backups automáticos.',
                        itens: [
                          for (final (dia, arquivo) in lista)
                            Row(children: [
                              Expanded(child: Text(dataLonga(dia))),
                              TextButton(onPressed: () => _voltar(e, dia, arquivo), child: const Text('Restaurar')),
                            ]),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                        onPressed: () async {
                          await restaurarDeArquivo(context, e);
                          if (mounted) setState(() {});
                        },
                        child: const Text('Restaurar de um arquivo (.mfbk)')),
                  ])),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Quadro('🔄 Atualizações',
                  child: Text(
                      'Nesta versão de teste, para atualizar baixe o arquivo novo. A atualização automática vem '
                      'junto com o instalador. Seus perfis e dados não são alterados pela atualização.',
                      style: pequeno)),
            ),
          ]),
        ),
      ]),
    );
  }
}
