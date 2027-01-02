"""Orçamento por mês e os gastos de uma categoria.

A tabela `orcamento` continua sendo o valor de base. Cada mudança a partir de um mês (ou só naquele mês) fica
numa chave da config, pelo NOME da categoria, para sincronizar entre aparelhos:
    orcmes_AAAA-MM_d_Nome = valor "deste mês em diante"   |   orcmes_AAAA-MM_s_Nome = valor "só neste mês"
"""
import analise
from db import centavos

PREFIXO = "orcmes_"


def _chave(mes, so_este, nome):
    return f"{PREFIXO}{mes}_{'s' if so_este else 'd'}_{nome}"


def _mudancas(b):
    """{nome: {(mês, "d" ou "s"): valor}}"""
    with b._conexao() as con:
        linhas = con.execute("SELECT chave, valor FROM config WHERE chave GLOB 'orcmes_*'").fetchall()
    saida = {}
    for chave, valor in linhas:
        _, mes, tipo, nome = chave.split("_", 3)
        saida.setdefault(nome, {})[(mes, tipo)] = float(valor)
    return saida


def do_mes(b, mes):
    """{categoria_id: valor} que vale no mês "AAAA-MM"."""
    valores = dict(b.obter_orcamento())
    ids = {c["nome"]: c["id"] for c in b.listar_categorias("saida")}
    for nome, mud in _mudancas(b).items():
        cid = ids.get(nome)
        if cid is None:
            continue
        desde = [m for m, t in mud if t == "d" and m <= mes]
        if desde:
            valores[cid] = mud[(max(desde), "d")]
        if (mes, "s") in mud:
            valores[cid] = mud[(mes, "s")]
    return {cid: v for cid, v in valores.items() if v and v > 0}


def definir(b, categoria_id, valor, mes, so_este=False):
    """Guarda o valor do mês. Os meses anteriores continuam como estavam. 0 retira."""
    valor = round(float(valor or 0), 2)
    antes = do_mes(b, mes).get(categoria_id, 0)
    if valor == antes and not so_este:
        return False
    nome = next(c["nome"] for c in b.listar_categorias("saida") if c["id"] == categoria_id)
    mud = _mudancas(b).get(nome, {})
    primeiro = not mud and categoria_id not in b.obter_orcamento()
    with b._conexao() as con:
        if primeiro and not so_este:  # o primeiro valor da categoria serve para todos os meses
            if valor:
                con.execute("INSERT OR REPLACE INTO orcamento (categoria_id, valor_centavos) VALUES (?, ?)",
                            (categoria_id, centavos(valor)))
        else:
            if not so_este:
                for m, t in mud:
                    if m > mes and t == "d" or m == mes and t == "s":
                        con.execute("DELETE FROM config WHERE chave = ?", (_chave(m, t == "s", nome),))
            con.execute("INSERT OR REPLACE INTO config (chave, valor) VALUES (?, ?)",
                        (_chave(mes, so_este, nome), str(valor)))
        con.execute("INSERT INTO orcamento_historico (categoria_id, valor_anterior_centavos, valor_novo_centavos)"
                    " VALUES (?, ?, ?)", (categoria_id, centavos(antes or None), centavos(valor or None)))
        con.execute("INSERT OR REPLACE INTO config (chave, valor) VALUES ('orcamento_visto', '1')")
    return True


def renomear(con, antigo, novo):
    for chave, valor in con.execute("SELECT chave, valor FROM config WHERE chave GLOB 'orcmes_*'").fetchall():
        _, mes, tipo, nome = chave.split("_", 3)
        if nome == antigo:
            con.execute("DELETE FROM config WHERE chave = ?", (chave,))
            con.execute("INSERT OR REPLACE INTO config (chave, valor) VALUES (?, ?)",
                        (_chave(mes, tipo == "s", novo), valor))


def apagar(con, nome):
    """Categoria excluída: os valores de cada mês vão junto, para não voltarem numa nova com o mesmo nome."""
    for (chave,) in con.execute("SELECT chave FROM config WHERE chave GLOB 'orcmes_*'").fetchall():
        if chave.split("_", 3)[3] == nome:
            con.execute("DELETE FROM config WHERE chave = ?", (chave,))


def itens(b, categoria_id, ano, mes):
    """Os gastos do mês numa categoria, como o orçamento soma: sem o pagamento da fatura, com as compras dela.
    categoria_id None: os das OUTRAS categorias (para "trazer")."""
    lancs = b.listar_lancamentos(ano, mes)
    faturas = b.listar_faturas()
    fora = analise.posicoes_cobertas(lancs, faturas)
    lancs = analise.abater_estornos([l for n, l in enumerate(lancs) if n not in fora])
    do_mes_ = [f["id"] for f in faturas if f["conta_em"][:7] == f"{ano}-{mes:02d}"]
    todos = [{"fonte": "lanc", "id": l["id"], "data": str(l["data"]), "descricao": l["descricao"], "valor": l["valor"],
              "categoria_id": l["categoria_id"], "categoria": l["categoria"],
              "rotulo": "À mão" if l["origem"] == "manual" else "Extrato", "pode_apagar": l["origem"] == "manual"}
             for l in lancs if l["tipo"] == "saida" and not l["interna"]]
    todos += [{"fonte": "cartao", "id": i["id"], "data": str(i["data"])[:10], "descricao": i["descricao"], "valor": i["valor"],
               "categoria_id": i["categoria_id"], "categoria": i["categoria"], "rotulo": "Cartão",
               "pode_apagar": False} for i in b.itens_fatura(do_mes_)]
    if categoria_id is None:
        return todos
    return sorted((i for i in todos if i["categoria_id"] == categoria_id), key=lambda i: (i["data"], i["id"]))
