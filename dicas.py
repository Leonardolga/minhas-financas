"""Pistas e palpites para os lançamentos que o app não soube categorizar.
Tudo é calculado no próprio computador, sem internet."""
from collections import defaultdict

import empresas
from importador import normalizar_texto

# palavras do nome -> (categoria do palpite, explicação)
PALAVRAS = [
    (("SAUDE", "BENEFICIO*", "ODONTO*", "MEDIC*", "CLINICA*", "HOSPITAL*", "LABORAT*", "UNIMED", "AMIL",
      "SULAMERICA", "HAPVIDA", "NOTREDAME", "PREVENT", "PLANO DE SAUDE", "ASSISTENCIA MEDICA"),
     "Saúde", "o nome lembra plano ou serviço de saúde"),
    (("DROGA*", "FARMA*", "PHARMA*", "DROGARIA*"), "Farmácia", "o nome lembra farmácia"),
    (("ESCOLA*", "COLEGIO*", "FACULDADE*", "UNIVERS*", "CURSO*", "EDUCACIO*", "ENSINO", "IDIOMAS"),
     "Educação", "o nome lembra escola ou curso"),
    (("CONDOMINIO*", "ALUGUEL", "IMOBILIARIA*", "ENERGIA", "ELETROPAULO", "ENEL", "CEMIG", "COPEL", "LIGHT",
      "SABESP", "SANEAMENTO", "COMGAS", "NATURGY", "IPTU"),
     "Moradia", "o nome lembra conta da casa (condomínio, aluguel, luz, água ou gás)"),
    (("ACADEMIA*", "SMARTFIT", "SMART FIT", "BODYTECH", "CINEMA*", "CINEMARK", "INGRESSO*", "TEATRO*",
      "SHOW*", "PARQUE*"), "Lazer", "o nome lembra lazer ou academia"),
    (("PADARIA*", "PANIFIC*", "LANCHONETE*", "LANCHES", "PIZZA*", "BURGER*", "RESTAURANTE*", "CAFE*",
      "CAFETERIA*", "SORVETERIA*", "ACAI*", "CHURRASC*", "PASTELARIA*", "BAR"),
     "Alimentação", "o nome lembra lugar de comer"),
    (("SUPERMERCADO*", "MERCADO*", "ATACAD*", "ASSAI", "CARREFOUR", "HORTIFRUTI*", "SACOLAO*", "ACOUGUE*",
      "EMPORIO*"), "Mercado", "o nome lembra mercado"),
    (("POSTO*", "AUTOPOSTO*", "COMBUST*", "SHELL", "IPIRANGA", "ESTACION*", "PEDAGIO*", "SEMPARAR",
      "SEM PARAR", "VELOE", "CONECTCAR", "99APP", "UBER*", "TAXI*", "METRO", "BILHETE*"),
     "Transporte", "o nome lembra transporte ou combustível"),
    (("OFICINA*", "AUTOPECAS*", "PNEU*", "LAVA RAPIDO", "LAVAGEM*", "MECANICA*", "DETRAN", "IPVA",
      "LICENCIAMENTO"), "Carro", "o nome lembra gasto com carro"),
    (("NETFLIX", "SPOTIFY", "YOUTUBE*", "DISNEY*", "HBO*", "GLOBOPLAY", "DEEZER", "PARAMOUNT*", "CRUNCHYROLL",
      "ICLOUD", "APPLE COM*", "GOOGLE ONE", "MICROSOFT*", "ADOBE*"), "Assinaturas", "o nome lembra assinatura"),
    (("PET", "*PET", "VETERIN*", "RACAO", "RACOES"), "Pet", "o nome lembra pet"),
    (("CLARO", "TIM", "VIVO", "OI", "NET", "INTERNET", "TELECOM*", "FIBRA*"),
     "Internet/Celular", "o nome lembra operadora de internet ou celular"),
    (("LOJA*", "LOJAS*", "MAGAZINE*", "SHOP*", "STORE*", "MODA*", "CALCADOS*", "RENNER", "RIACHUELO", "C&A",
      "SHEIN", "SHOPEE", "ALIEXPRESS", "AMERICANAS"), "Compras", "o nome lembra loja"),
    (("SEGURO*", "SEGURADORA*", "SEGUROS"), None, "o nome lembra seguro (de carro, casa ou vida)"),
]


def _casa(padrao, palavras, texto):
    if padrao.endswith("*"):
        return any(p.startswith(padrao[:-1]) for p in palavras)
    if padrao.startswith("*"):
        return any(p.endswith(padrao[1:]) for p in palavras)
    if " " in padrao:
        return f" {padrao} " in f" {texto} "
    return padrao in palavras


def palpite_pelo_nome(descricao, categorias):
    """(categoria, motivo) pelo nome, só com categorias que existem; (None, motivo) quando só há pista."""
    texto = normalizar_texto(descricao)
    palavras = texto.split()
    for padroes, cat, motivo in PALAVRAS:
        if any(_casa(p, palavras, texto) for p in padroes):
            if cat is None or cat in categorias:
                return cat, motivo
    return None, None


def recorrencia(descricao, historico, valor):
    """Em quantos meses diferentes a mesma descrição aparece com valor parecido (±15%).
    historico: lista de (descricao, data, valor)."""
    chave = normalizar_texto(descricao)
    meses = set()
    for d, data, v in historico:
        if normalizar_texto(d) == chave and abs(abs(v) - abs(valor)) <= 0.15 * abs(valor) + 0.01:
            meses.add((data.year, data.month))
    return len(meses)


def pistas(descricao, valor, data, categorias, historico=(), parcela="", forma=None):
    """Devolve (palpite ou None, lista de pistas em texto curto)."""
    textos = []
    palpite, motivo = palpite_pelo_nome(descricao, categorias)
    empresa = empresas.consultar(descricao)  # "CACAU SHOW" é chocolate, não um show: o nome inteiro vale mais
    if empresa and empresa.categoria in categorias and (empresa.claro or not palpite):
        palpite, motivo = empresa.categoria, empresa.motivo
    if motivo:
        textos.append(motivo)
    n = recorrencia(descricao, historico, valor)
    if n >= 2 and not parcela:  # parcelas se repetem por natureza
        textos.append(f"aparece em {n} meses com valor parecido: parece conta fixa, mensalidade, plano ou assinatura")
    if parcela:
        textos.append(f"compra parcelada ({parcela})")
    if forma == "Boleto":
        textos.append("pago por boleto: costuma ser conta, mensalidade ou plano")
    if data is not None:
        textos.append(f"em {data:%d/%m/%Y}")
    return palpite, textos


def agrupar_historico(lancamentos, itens_fatura=()):
    """Junta lançamentos e itens de fatura no formato (descricao, data, valor)."""
    from datetime import date
    h = [(l["descricao"], l["data"], l["valor"]) for l in lancamentos]
    for i in itens_fatura:
        d = i["data"] if not isinstance(i["data"], str) else date.fromisoformat(i["data"][:10])
        h.append((i["descricao"], d, i["valor"]))
    return h
