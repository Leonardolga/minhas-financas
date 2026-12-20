"""Identidade visual: ícone e cor fixos de cada categoria, os mesmos em todas as telas."""
import hashlib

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
    "Provável poupança": ("🐷", 2), "Transferência entre contas": ("🔁", None), "Demais": ("➕", None),
}


def icone(nome):
    return CATEGORIAS.get(nome, ("🏷️", None))[0]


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
