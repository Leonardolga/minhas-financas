// Categorias e regras iniciais: as mesmas do app do computador (as gerais, sem as pessoais).
import 'formato.dart';

class CategoriaInicial {
  final String nome;
  final String tipo; // 'entrada' ou 'saida'
  const CategoriaInicial(this.nome, this.tipo);
}

const categoriasIniciais = [
  CategoriaInicial('Salário', 'entrada'),
  CategoriaInicial('Rendimentos', 'entrada'),
  CategoriaInicial('PIX', 'entrada'),
  CategoriaInicial('Outras receitas', 'entrada'),
  CategoriaInicial('Moradia', 'saida'),
  CategoriaInicial('Mercado', 'saida'),
  CategoriaInicial('Alimentação', 'saida'),
  CategoriaInicial('Farmácia', 'saida'),
  CategoriaInicial('Saúde', 'saida'),
  CategoriaInicial('Transporte', 'saida'),
  CategoriaInicial('Carro', 'saida'),
  CategoriaInicial('Pet', 'saida'),
  CategoriaInicial('Cartão de crédito', 'saida'),
  CategoriaInicial('Internet/Celular', 'saida'),
  CategoriaInicial('PIX', 'saida'),
  CategoriaInicial('Educação', 'saida'),
  CategoriaInicial('Lazer', 'saida'),
  CategoriaInicial('Assinaturas', 'saida'),
  CategoriaInicial('Compras', 'saida'),
  CategoriaInicial('Contas e serviços', 'saida'),
  CategoriaInicial('Outras despesas', 'saida'),
];

/// (padrão, categoria). "*" no começo/fim = pode ter letras grudadas daquele lado.
const regrasIniciais = [
  ['MC DONALDS', 'Alimentação'], ['IFOOD', 'Alimentação'], ['IFD', 'Alimentação'],
  ['RESTAURANTE*', 'Alimentação'], ['PADARIA*', 'Alimentação'], ['LANCHONETE*', 'Alimentação'],
  ['SUPERMERCADO*', 'Mercado'], ['MERCADO', 'Mercado'], ['ATACADAO', 'Mercado'], ['ASSAI', 'Mercado'],
  ['CARREFOUR', 'Mercado'],
  ['DROGARIA*', 'Farmácia'], ['DROGASIL*', 'Farmácia'], ['DROGA RAIA', 'Farmácia'], ['FARMACIA*', 'Farmácia'],
  ['CENTRO MEDICO', 'Saúde'], ['ODONTO*', 'Saúde'], ['PSICOLOG*', 'Saúde'], ['CLINICA*', 'Saúde'],
  ['LABORATORIO*', 'Saúde'],
  ['UBER', 'Transporte'], ['99APP', 'Transporte'], ['POSTO', 'Transporte'], ['AUTOPOSTO*', 'Transporte'],
  ['ESTACIONAMENTO*', 'Transporte'], ['*PARK', 'Transporte'], ['PARK*', 'Transporte'],
  ['DETRAN', 'Carro'], ['IPVA', 'Carro'],
  ['VETERINARI*', 'Pet'], ['PETZ', 'Pet'], ['COBASI', 'Pet'], ['RACAO', 'Pet'], ['RACOES', 'Pet'],
  ['VIVO', 'Internet/Celular'], ['CLARO', 'Internet/Celular'], ['TIM', 'Internet/Celular'],
  ['NETFLIX', 'Assinaturas'], ['SPOTIFY', 'Assinaturas'], ['AMAZON PRIME', 'Assinaturas'],
  ['AMAZONPRIME*', 'Assinaturas'], ['DISNEY*', 'Assinaturas'], ['YOUTUBE*', 'Assinaturas'],
  ['AMAZON*', 'Compras'], ['MERCADOLIVRE*', 'Compras'], ['SHOPEE', 'Compras'], ['MAGALU', 'Compras'],
  ['ALUGUEL', 'Moradia'], ['CONDOMINIO', 'Moradia'],
  ['ENERGIA', 'Contas e serviços'], ['TARIFA', 'Contas e serviços'], ['IOF', 'Contas e serviços'],
  ['SABESP', 'Contas e serviços'],
  ['FATURA', 'Cartão de crédito'],
  ['ESCOLA*', 'Educação'], ['CURSO*', 'Educação'], ['FACULDADE*', 'Educação'],
  ['CINEMA*', 'Lazer'], ['INGRESSO*', 'Lazer'],
  ['SALARIO', 'Salário'], ['INSS', 'Salário'],
  ['RENDIMENTO*', 'Rendimentos'], ['REND PAGO', 'Rendimentos'],
];

/// Regras que chegaram depois (as mesmas de regras_comunidade.json do computador). Entram uma vez em
/// cada perfil, só se o padrão ainda não tem regra, e podem criar a categoria. Nunca mudam o que já foi lançado.
const regrasNovas = [
  ['CREDICARD', 'Cartão de crédito'], ['ITAU VISA', 'Cartão de crédito'], ['CPFL', 'Contas e serviços'],
  ['FORCA LUZ', 'Contas e serviços'], ['ENERGIA', 'Contas e serviços'], ['JUROS', 'Contas e serviços'],
  ['SEGURO', 'Seguro'], ['PLANO DE SAUDE', 'Saúde'], ['CENTRO MEDIC*', 'Saúde'], ['RECEITA FEDERAL', 'Impostos'],
  ['DARF', 'Impostos'], ['SAQUE', 'Saque em dinheiro'], ['CAPITALIZACAO', 'Poupança'], ['MAGALU*', 'Compras'],
  ['MERCADAO', 'Mercado'],
];

/// "PIX ENVIADO COM CARTÃO …" e o "CRÉDITO LIBERADO PARA CREDICARD … PIX" que vem junto: os dois se anulam
/// no extrato e o gasto de verdade aparece depois na fatura do cartão.
bool pixComCartao(String descricao) {
  final d = normalizar(descricao);
  return d.contains('PIX ENVIADO COM CARTAO') || (d.contains('CREDITO LIBERADO') && d.contains('PIX'));
}

final _letra = RegExp(r'[A-Z0-9]');

/// A regra casa com a descrição (já normalizada)? Igual ao app do computador: palavra inteira,
/// a não ser que o padrão tenha "*" do lado.
bool regraCasa(String padrao, String descricaoNormalizada) {
  var p = normalizar(padrao);
  var livreInicio = false, livreFim = false;
  if (p.startsWith('*')) {
    p = p.substring(1);
    livreInicio = true;
  }
  if (p.endsWith('*')) {
    p = p.substring(0, p.length - 1);
    livreFim = true;
  }
  if (p.isEmpty) return false;
  var i = descricaoNormalizada.indexOf(p);
  while (i >= 0) {
    final antesOk = livreInicio || i == 0 || !_letra.hasMatch(descricaoNormalizada[i - 1]);
    final fimIdx = i + p.length;
    final depoisOk = livreFim || fimIdx == descricaoNormalizada.length ||
        !_letra.hasMatch(descricaoNormalizada[fimIdx]);
    if (antesOk && depoisOk) return true;
    i = descricaoNormalizada.indexOf(p, i + 1);
  }
  return false;
}

/// Entre várias regras que casam, vale a de padrão mais comprido (mais específica).
T? melhorRegra<T>(String descricao, Iterable<T> regras, String Function(T) padraoDe) {
  final d = normalizar(descricao);
  T? melhor;
  var tamanho = -1;
  for (final r in regras) {
    final p = padraoDe(r).replaceAll('*', '');
    if (p.length > tamanho && regraCasa(padraoDe(r), d)) {
      melhor = r;
      tamanho = p.length;
    }
  }
  return melhor;
}

/// Ícone de cada categoria (os mesmos do computador); as criadas pela pessoa ganham pelo nome.
const _icones = {
  'Alimentação': '🍔', 'Mercado': '🛒', 'Moradia': '🏠', 'Farmácia': '💊', 'Saúde': '🩺', 'Pet': '🐾',
  'Carro': '🚙', 'Transporte': '🚌', 'Cartão de crédito': '💳', 'Internet/Celular': '📱', 'PIX': '💸',
  'Educação': '🎓', 'Lazer': '🎉', 'Assinaturas': '📺', 'Compras': '🛍️', 'Contas e serviços': '🧾',
  'Outras despesas': '📦', 'Outras receitas': '💰', 'Salário': '💼', 'Rendimentos': '📈', 'Jogos': '🎮',
  'Eletrônicos': '💻', 'Poupança': '🐷', 'Aplicação': '📈', 'Resgate': '💰', 'Depósito': '🏧',
};
const _porPalavra = [
  [['CABEL', 'SALAO', 'BARBE'], '💈'], [['BELEZA', 'ESTETICA', 'UNHA'], '💅'],
  [['ACADEMIA', 'ESPORTE'], '🏋️'], [['VIAGE', 'HOTEL', 'FERIAS'], '✈️'], [['PRESENTE'], '🎁'],
  [['ROUPA', 'CALCADO'], '👕'], [['COMBUST', 'GASOLINA'], '⛽'], [['LUZ', 'ENERGIA'], '💡'],
  [['AGUA'], '💧'], [['SEGURO'], '🛡️'], [['IMPOSTO', 'IPTU', 'IPVA'], '🏛️'], [['IGREJA', 'DIZIMO', 'DOACAO'], '🙏'],
  [['FILHO', 'BEBE', 'CRIANCA'], '🍼'], [['CAFE'], '☕'], [['BAR', 'CERVEJA'], '🍺'],
  [['INVEST'], '📈'], [['SAQUE', 'DINHEIRO'], '💵'], [['EMPRESTIMO', 'FINANCIAMENTO'], '🏦'],
];

/// Emojis escolhidos pela pessoa no perfil aberto ({nome: emoji}); o Banco atualiza ao ler as categorias.
final iconesEscolhidos = <String, String>{};

String iconeCategoria(String nome) => iconesEscolhidos[nome] ?? iconeAutomatico(nome);

/// Emoji que o app escolhe pelo nome (sem olhar a escolha da pessoa).
String iconeAutomatico(String nome) {
  final direto = _icones[nome];
  if (direto != null) return direto;
  final n = normalizar(nome);
  for (final e in _icones.entries) {
    if (normalizar(e.key) == n) return e.value;
  }
  final palavras = n.split(RegExp(r'[\s/-]+'));
  for (final par in _porPalavra) {
    final chaves = par[0] as List<String>;
    if (palavras.any((p) => chaves.any((k) => k.length > 3 ? p.startsWith(k) : p == k))) {
      return par[1] as String;
    }
  }
  return '🏷️';
}

/// "cabeleireiro" → "Cabeleireiro".
String maiuscula(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
