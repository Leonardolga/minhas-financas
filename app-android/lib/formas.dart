// Tipo da transação (PIX, boleto, débito...) e a pessoa do PIX/transferência, pela descrição do extrato.
// Porte de importador.classificar_forma do app do computador.
import 'formato.dart';

const desconhecido = 'Desconhecido';
const provavelPoupanca = 'Provável poupança';
const poupanca = 'Poupança';
const categoriaInterna = 'Transferência entre contas';
const aplicacao = 'Aplicação', resgate = 'Resgate'; // categorias de investimento (CDB e afins)
const deposito = 'Depósito'; // existe como entrada e como saída

/// Categoria que o próprio texto do extrato já diz: Aplicação, Resgate, Depósito ou null.
String? categoriaPeloTexto(String descricao, String tipo) =>
    categoriaInvestimento(descricao, tipo) ??
    (RegExp(r'\bDEPOSITO\b').hasMatch(normalizar(descricao.replaceAll(RegExp(r'\d+'), ' '))) ? deposito : null);

/// Igual ao categoria_investimento do computador: aplicação (saída) e resgate (entrada). Juros são renda.
String? categoriaInvestimento(String descricao, String tipo) {
  final n = normalizar(descricao.replaceAll(RegExp(r'\d+'), ' '));
  if (RegExp(r'RENDIMENTO|\bREND\b|\bJUROS\b').hasMatch(n)) return null;
  if (tipo == 'saida') return RegExp(r'\bCDB\b|\bRDB\b|\bAPLIC(ACAO)?\b').hasMatch(n) ? aplicacao : null;
  return RegExp(r'\bRESG(ATE)?\b').hasMatch(n) && RegExp(r'CDB|RDB|\bAPLIC|INVEST|\bLC[IA]\b').hasMatch(n) ? resgate : null;
}
final reContaPoupanca = RegExp(r'\d{4}\.?\d{5}-\d\s*/\s*500\b');

const _formas = [
  ['PAGAMENTO DE PIX QR', 'PIX', 'pessoa'], ['PIX ENVIADO', 'PIX', 'pessoa'], ['PIX RECEBIDO', 'PIX', 'pessoa'],
  ['TRANSFERENCIA ENVIADA', 'Transferência', 'pessoa'], ['TRANSFERENCIA RECEBIDA', 'Transferência', 'pessoa'],
  ['TRANSFERENCIA INT', 'Transferência', 'poupanca'], ['TED', 'Transferência', 'pessoa'],
  ['COMPRA DEBITO', 'Cartão de débito', ''], ['PAGAMENTO DE BOLETO', 'Boleto', ''], ['PAGAMENTO DE FATURA', 'Fatura', ''],
  ['DEBITO AUTOMATICO', 'Débito automático', ''], ['PAGAMENTO DE TARIFA', 'Tarifa', ''],
  ['PAGAMENTO DE SEGURO', 'Seguro', ''], ['PAGAMENTO DE IMPOSTO', 'Imposto', ''], ['IPVA', 'Imposto', ''],
  ['LICENCIAMENTO', 'Imposto', ''], ['SAIDA PAGAMENTOCONTA', 'Pagamento de conta', ''],
  ['RENDIMENTOS', 'Rendimento', ''], ['DEPOSITO', 'Depósito', ''], ['SALARIO', 'Salário', ''],
  ['ENTRADA PGTO', 'Benefício', ''],
];

/// (prefixo, tem pessoa) de cada tipo de transação.
final prefixosForma = [for (final f in _formas) (f[0], f[2].isNotEmpty)];

const _genericas = [
  [r'\bPIX\b', 'PIX', 'pessoa'],
  [r'\b(TED|DOC|TEV|TRANSF\w*|TRANSFERENCIA)\b', 'Transferência', 'pessoa'],
  [r'\b(BOLETO|COBRANCA|TITULO|PAGTO? CONTA|CONVENIO)\b', 'Boleto', ''],
  [r'\b(FATURA|CARTAO DE CREDITO|CART CRED)\b', 'Fatura', ''],
  [r'\b(COMPRA|VISA ELECTRON|MAESTRO|ELO DEBITO|DEB(ITO)? (EM )?CARTAO|CARTAO DEBITO|COMPRA CARTAO)\b', 'Cartão de débito', ''],
  [r'\b(DEB(ITO)?\.? AUT(OMATICO)?|DEBITO AUTOM)\b', 'Débito automático', ''],
  [r'\b(TARIFA|TAR\b|CESTA|PACOTE SERV|MENSALIDADE PACOTE)', 'Tarifa', ''],
  [r'\b(SAQUE|SAQ)\b', 'Saque', ''],
  [r'\b(IOF|IMPOSTO|IPVA|DARF|GPS|DAS)\b', 'Imposto', ''],
  [r'\b(RENDIMENTO|REND\b|JUROS POUP|REMUNERACAO)', 'Rendimento', ''],
  [r'\b(DEPOSITO|DEP\b)', 'Depósito', ''],
  [r'\b(SALARIO|PROVENTOS|FOLHA)\b', 'Salário', ''],
  [r'\b(INSS|BENEFICIO)\b', 'Benefício', ''],
];

final _semNome = RegExp(
    r'\b(PIX|TED|DOC|TEV|TRANSF\w*|TRANSFERENCIA|ENVIAD[OA]|RECEBID[OA]|EMIT(IDO)?|RECEB|ENVIO|'
    r'ENV|REC|DES|REM|PARA|DE|QR ?CODE|QRCODE|AGENDAD[OA]|CHAVE|CONTA|CORRENTE|POUPANCA|'
    r'MESMA TITULARIDADE|OUTRA TITULARIDADE|INTERNET|BANKING|MOBILE|APP|CEL|ON ?LINE|SAIDA|ENTRADA|'
    r'CREDITO|DEBITO|CR|DB|C|D|OUTRA IF|IF|PAGAMENTO|PAGTO|PGTO|COMPRA)\b|[-–:/*.]|\d+',
    caseSensitive: false);

const _minusculas = {'de', 'da', 'do', 'das', 'dos', 'e'};
const _siglas = {'LTDA', 'S/A', 'SA', 'ME', 'EPP', 'EIRELI'};

String? formatarPessoa(String? nome) {
  if (nome == null || nome.trim().isEmpty) return null;
  var n = nome.trim().replaceAll(RegExp(r'\s*-\s*$'), '');
  n = n.replaceFirst(RegExp(r'^(REM|DES|DE|PARA)\s*:\s*', caseSensitive: false), '');
  n = n.replaceFirst(RegExp(r'\s+\d{2}/\d{2}(/\d{2,4})?$'), '');
  final ps = n.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  return [
    for (var i = 0; i < ps.length; i++)
      _siglas.contains(ps[i].toUpperCase())
          ? ps[i].toUpperCase()
          : (i > 0 && _minusculas.contains(ps[i].toLowerCase()))
              ? ps[i].toLowerCase()
              : ps[i][0].toUpperCase() + ps[i].substring(1).toLowerCase()
  ].join(' ');
}

/// (forma, pessoa). A pessoa só vem em PIX e transferências.
(String, String?) classificarForma(String descricao) {
  final norm = normalizar(descricao);
  if (reContaPoupanca.hasMatch(descricao)) return ('Transferência', poupanca);
  if (norm.contains(' PELO PIX')) {
    final partes = descricao.split(' - ').map((p) => p.trim()).toList();
    return ('PIX', formatarPessoa(partes.length > 1 ? partes[1] : null) ?? desconhecido);
  }
  for (final f in _formas) {
    final prefixo = f[0];
    if (!norm.startsWith(prefixo)) continue;
    if (f[2] == 'poupanca') return (f[1], provavelPoupanca);
    if (f[2].isEmpty) return (f[1], null);
    final palavras = descricao.trim().split(RegExp(r'\s+'));
    var resto = palavras.skip(prefixo.split(' ').length).join(' ');
    if (prefixo == 'PAGAMENTO DE PIX QR') resto = resto.replaceFirst(RegExp(r'\bCODE\b'), ' ');
    resto = resto.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (resto.isEmpty ||
        [prefixo, 'PIX ENVIADO', 'PIX RECEBIDO', 'TRANSFERENCIA ENVIADA', 'TRANSFERENCIA RECEBIDA']
            .contains(normalizar(resto))) {
      return (f[1], prefixo == 'TRANSFERENCIA ENVIADA' ? provavelPoupanca : desconhecido);
    }
    return (f[1], formatarPessoa(resto));
  }
  for (final g in _genericas) {
    if (!RegExp(g[0]).hasMatch(norm)) continue;
    if (g[2].isEmpty) return (g[1], null);
    final semAcento = normalizar(descricao); // já sem acento (maiúsculas)
    final resto = semAcento.replaceAll(_semNome, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return (g[1], resto.length >= 3 ? formatarPessoa(resto) : desconhecido);
  }
  return ('Outros', null);
}
