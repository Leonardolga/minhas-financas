import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../banco.dart';
import '../copia.dart';
import '../estado.dart';
import '../sincronia.dart';
import 'comum.dart';

const _canal = MethodChannel('minhasfinancas/arquivo');

/// Junta os dados do celular com os do computador pelo arquivo guardado no Google Drive.
class TelaSincronizar extends StatefulWidget {
  const TelaSincronizar({super.key});
  @override
  State<TelaSincronizar> createState() => _TelaSincronizarState();
}

class _TelaSincronizarState extends State<TelaSincronizar> {
  final _senha = TextEditingController();
  String? _uri, _nome, _aviso;
  bool _erro = false, _ocupado = false, _carregado = false, _temCopia = false;

  File _copia(Banco b) => File('${b.db.path}.antes-sinc');
  File _anterior(Banco b) => File('${b.db.path}.antes-sinc.mfsync');

  Future<void> _carregar(Banco b) async {
    _carregado = true;
    _uri = await b.config('sinc_uri');
    _nome = await b.config('sinc_nome');
    _senha.text = await b.config('sinc_senha') ?? '';
    _temCopia = await _copia(b).exists();
    if (mounted) setState(() {});
  }

  void _dizer(String texto, {bool erro = false}) => setState(() {
        _aviso = texto;
        _erro = erro;
      });

  Future<void> _escolher(Banco b) async {
    final r = await _canal.invokeMapMethod<String, String>('escolher');
    if (r == null) return;
    await b.definirConfig('sinc_uri', r['uri']!);
    await b.definirConfig('sinc_nome', r['nome']!);
    setState(() {
      _uri = r['uri'];
      _nome = r['nome'];
      _aviso = null;
    });
  }

  Future<void> _sincronizar(Estado e) async {
    final b = e.banco;
    final senha = _senha.text;
    if (senha.length < 6) return _dizer('Digite a senha do arquivo (a mesma do computador).', erro: true);
    setState(() => _ocupado = true);
    try {
      final antigo = await _canal.invokeMethod<Uint8List>('ler', {'uri': _uri});
      await _copia(b).writeAsBytes(await cifrar(await exportar(b.db), senha), flush: true);
      await _anterior(b).writeAsBytes(antigo!, flush: true);
      final (novo, r) = await sincronizar(b.db, antigo, senha);
      await _canal.invokeMethod('gravar', {'uri': _uri, 'bytes': novo});
      await b.definirConfig('sinc_senha', senha);
      await b.carregarIcones();
      _temCopia = true;
      final u = await b.ultimoMesComDados();
      if (u != null && r.recebido.novos > 0) e.irPara(u.$1, u.$2);
      e.mudou();
      _dizer('Sincronizado. Chegou neste celular: ${r.recebido.texto}. Foi para o arquivo: ${r.enviado.texto}.');
    } on SenhaErrada {
      _dizer('Senha errada. Use a mesma senha do computador.', erro: true);
    } on FormatException catch (x) {
      _dizer(x.message, erro: true);
    } on PlatformException {
      _dizer('Não consegui abrir o arquivo. Confira a internet e escolha o arquivo de novo.', erro: true);
    } catch (x) {
      _dizer('Não deu para sincronizar: $x', erro: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _desfazer(Estado e) async {
    final b = e.banco;
    final senha = await b.config('sinc_senha');
    if (senha == null) return;
    setState(() => _ocupado = true);
    try {
      await restaurar(b.db, await decifrar(await _copia(b).readAsBytes(), senha));
      await _canal.invokeMethod('gravar', {'uri': _uri, 'bytes': await _anterior(b).readAsBytes()});
      await _copia(b).delete();
      _temCopia = false;
      await b.carregarIcones();
      e.mudou();
      _dizer('Voltou a como estava antes da última sincronização.');
    } catch (x) {
      _dizer('Não deu para desfazer: $x', erro: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadoScope.of(context);
    if (!_carregado) _carregar(e.banco);
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Sincronizar')),
      body: Legivel(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Junta os dados deste celular com os do computador. O que for novo num aparece no outro; '
              'se o mesmo item mudar nos dois, vale a mudança mais recente.'),
          const SizedBox(height: 16),
          if (_uri == null)
            const Text('1. No computador, toque em "Sincronizar" primeiro.\n'
                '2. Aqui, toque em "Escolher o arquivo", abra o menu, entre em "Drive" e escolha o arquivo '
                '"Sincronizacao Minhas Financas".')
          else
            Text('Arquivo: $_nome'),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _ocupado ? null : () => _escolher(e.banco),
            icon: const Icon(Icons.folder_open),
            label: Text(_uri == null ? 'Escolher o arquivo' : 'Trocar o arquivo'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _senha,
            obscureText: true,
            decoration: const InputDecoration(
                labelText: 'Senha do arquivo', helperText: 'A mesma do computador', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _uri == null || _ocupado ? null : () => _sincronizar(e),
            icon: _ocupado
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync),
            label: Text(_ocupado ? 'Sincronizando...' : 'Sincronizar'),
          ),
          if (_aviso != null) ...[
            const SizedBox(height: 16),
            Text(_aviso!, style: TextStyle(color: _erro ? tema.colorScheme.error : tema.colorScheme.primary)),
          ],
          if (_temCopia) ...[
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: _ocupado ? null : () => _desfazer(e),
              icon: const Icon(Icons.undo),
              label: const Text('Desfazer a última sincronização'),
            ),
          ],
        ]),
      ),
    );
  }
}
