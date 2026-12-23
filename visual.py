"""Identidade visual: ícone e cor fixos de cada categoria, os mesmos em todas as telas."""
import hashlib
import threading

PALETA = ["#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac", "#008a17", "#6a4ce2", "#ec4647"]
CINZA = "#8b95a3"

# ícone e cor preferida (índice da PALETA) das categorias conhecidas
CATEGORIAS = {
    "Alimentação": ("🍔", 1), "Mercado": ("🛒", 2), "Moradia": ("🏠", 5), "Farmácia": ("💊", 4),
    "Saúde": ("🩺", 7), "Pet": ("🐾", 3), "Carro": ("🚙", 0), "Transporte": ("🚌", 0),
    "Cartão de crédito": ("💳", 6), "Internet/Celular": ("📱", 0), "PIX": ("💸", 2),
    "Educação": ("🎓", 6), "Lazer": ("🎉", 3), "Assinaturas": ("📺", 5), "Compras": ("🛍️", 4),
    "Contas e serviços": ("🧾", 3), "Outras despesas": ("📦", None), "Outras receitas": ("💰", None),
    "Salário": ("💼", 0), "Rendimentos": ("📈", 5), "Jogos": ("🎮", 6), "Eletrônicos": ("💻", 0),
    "Mangás": ("📚", 7), "Mercado Livre": ("📦", 3), "Poupança": ("🐷", 2),
    "Provável poupança": ("🐷", 2), "Transferência entre contas": ("🔁", None),
    "Aplicação": ("📈", 2), "Resgate": ("💰", 2), "Depósito": ("🏧", 0), "Demais": ("➕", None),
}


# Categorias criadas pela pessoa: ícone pela palavra do nome (sem acento, minúsculo).
ICONES_POR_PALAVRA = [
    (("cabel", "salao", "barbe", "corte"), "💈"), (("beleza", "estetica", "manicure", "unha", "maquiagem"), "💅"),
    (("academia", "gym", "esporte", "crossfit", "natacao", "futebol"), "🏋️"), (("dentist", "odonto"), "🦷"),
    (("medic", "consulta", "exame", "hospital", "terapia", "psicolog"), "🩺"), (("remedio",), "💊"),
    (("viage", "hotel", "passage", "ferias", "turismo"), "✈️"), (("presente", "aniversario", "natal"), "🎁"),
    (("roupa", "vestu", "calcado", "sapato", "tenis"), "👕"), (("combust", "gasolina", "posto", "etanol"), "⛽"),
    (("estacion",), "🅿️"), (("uber", "taxi", "99"), "🚕"), (("aluguel", "condominio", "casa", "moradia"), "🏠"),
    (("luz", "energia", "eletric"), "💡"), (("agua", "saneamento"), "💧"), (("gas",), "🔥"),
    (("seguro",), "🛡️"), (("imposto", "iptu", "ipva", "taxa", "tributo"), "🏛️"),
    (("igreja", "dizimo", "doacao", "caridade"), "🙏"), (("bebe", "filho", "crianca", "fralda"), "🍼"),
    (("escola", "curso", "faculdade", "estudo", "livro"), "🎓"), (("cafe", "padaria"), "☕"),
    (("bar", "cerveja", "bebida"), "🍺"), (("restaurante", "lanche", "comida", "ifood", "delivery"), "🍽️"),
    (("cinema", "filme", "show", "teatro"), "🎬"), (("musica", "spotify"), "🎵"),
    (("manutencao", "reforma", "conserto", "obra", "ferramenta"), "🔧"), (("investimento", "acoes", "tesouro"), "📈"),
    (("emprestimo", "financiamento", "divida", "juros"), "🏦"), (("tarifa", "banco"), "🏦"), (("saque", "dinheiro"), "💵"),
    (("freela", "extra", "bico", "venda"), "🤝"), (("reembolso", "devolucao"), "↩️"),
]


# Emojis para a pessoa escolher ao criar ou editar uma categoria (os mesmos no app do celular).
EMOJIS = {
    "Comida": "🍔 🍕 🍟 🌭 🥪 🌮 🍣 🍜 🍝 🥗 🍗 🥩 🍳 🥐 🍞 🧀 🍎 🍌 🍇 🥦 🍰 🍩 🍫 🍦 ☕ 🧃 🍺 🍷 🥤 🍽️ 🛒 🧺",
    "Casa": "🏠 🏡 🏢 🛏️ 🛋️ 🚿 🧹 🧺 🧼 🧽 🪴 🔑 💡 💧 🔥 🔌 📺 🧊 🪑 🔨 🔧 🪛 🧰 🏗️",
    "Transporte": "🚗 🚙 🚕 🚌 🚇 🚆 ✈️ 🛵 🏍️ 🚲 🛴 ⛽ 🅿️ 🚦 🛞 🚘 🛳️ 🚐",
    "Saúde": "🩺 💊 💉 🏥 🦷 👓 🧘 🏋️ 🏃 ⚕️ 🩹 🧴 💆 🫀 🧠 🌡️",
    "Lazer": "🎉 🎬 🎮 🎵 🎧 🎸 🎨 📚 📖 ⚽ 🏀 🎾 🏖️ 🏕️ 🎡 🎲 🎭 🎤 🍿 🎳 🎟️ 📷 🧩 🃏",
    "Compras": "🛍️ 👕 👖 👗 👟 👠 👜 🎒 💄 💅 💍 ⌚ 🕶️ 🎁 📦 🧸 💻 📱 🖥️ 🎧 🖨️ 🪒 🧢 🧦",
    "Pessoas": "👶 🍼 👧 👦 👨‍👩‍👧 👵 👴 🧑‍🎓 💑 🐶 🐱 🐾 🐟 🐦 🐴 🙏 ⛪ 💈 💇 🧑‍⚕️ 🧑‍🏫 🤝",
    "Trabalho e estudo": "💼 🏢 🧑‍💻 🎓 🏫 ✏️ 📝 📐 📊 📈 📉 🗂️ 📎 🖊️ 🧮 📅",
    "Dinheiro": "💰 💵 💸 💳 🏦 🐷 🪙 💲 🧾 📃 🏛️ 🛡️ 🔁 ↩️ 📌 ⚖️ 💎 🎰",
    "Outros": "🏷️ ⭐ ❤️ 🔔 ⚠️ ✅ ❓ 📍 🌱 🌳 🌞 🌙 ☔ ❄️ 🎄 🎂 🎈 🚀 🔒 🧭 🗑️ ➕",
}


def todos_emojis():
    vistos, out = set(), []
    for grupo in EMOJIS.values():
        for e in grupo.split():
            if e not in vistos:
                vistos.add(e)
                out.append(e)
    return out


# emojis escolhidos pela pessoa no perfil aberto ({nome: emoji}); um por sessão (cada sessão roda numa thread)
_escolhidos = threading.local()


def definir_escolhidos(icones):
    _escolhidos.icones = dict(icones or {})


def _sem_acento(txt):
    import unicodedata
    return "".join(c for c in unicodedata.normalize("NFD", txt.lower()) if unicodedata.category(c) != "Mn")


def icone_automatico(nome):
    """Emoji que o app escolhe pelo nome (sem olhar a escolha da pessoa)."""
    if nome in CATEGORIAS:
        return CATEGORIAS[nome][0]
    simples = _sem_acento(nome or "")
    for conhecido, (ic, _) in CATEGORIAS.items():
        if _sem_acento(conhecido) == simples:
            return ic
    palavras = simples.replace("/", " ").replace("-", " ").split()
    for chaves, ic in ICONES_POR_PALAVRA:
        if any(p.startswith(k) if len(k) > 3 else p == k for p in palavras for k in chaves):
            return ic
    return "🏷️"


def icone(nome):
    escolhido = getattr(_escolhidos, "icones", {}).get(nome)
    return escolhido or icone_automatico(nome)


def rotulo(nome):
    """'🍔 Alimentação' (texto vazio continua vazio)."""
    return f"{icone(nome)} {nome}" if nome else ""


def cor(nome):
    """Cor preferida da categoria; as que não estão na lista ganham uma cor fixa pelo nome."""
    if nome in CATEGORIAS:
        i = CATEGORIAS[nome][1]
        return CINZA if i is None else PALETA[i]
    h = int(hashlib.md5(nome.encode("utf-8")).hexdigest(), 16)
    return PALETA[h % len(PALETA)]


def cores(nomes):
    """Cores para um gráfico: cada categoria fica com a sua cor; se duas coincidirem no mesmo
    gráfico, a segunda passa para a próxima cor livre (nunca duas fatias iguais)."""
    usadas, saida = set(), []
    for n in nomes:
        c = cor(n)
        if c != CINZA and c in usadas:
            livres = [p for p in PALETA if p not in usadas]
            c = livres[0] if livres else CINZA
        usadas.add(c)
        saida.append(c)
    return saida
