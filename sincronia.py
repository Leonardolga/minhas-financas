"""Sincronizar PC e celular por um arquivo cifrado que a pessoa guarda (no Google Drive dela).

Os dois lados guardam a "base" (como os dados estavam na última sincronização). Comparando a base com o
que há no aparelho e com o que veio no arquivo, dá para saber o que cada um mudou ou apagou:
  - mudou só de um lado: vale essa mudança;
  - mudou dos dois: vale a mais recente; se um apagou e o outro mudou, fica o que foi mudado.
Os registros são identificados pelo conteúdo (data, descrição, valor, conta), nunca pelos ids de cada
banco. O app do celular faz o mesmo em lib/sincronia.dart."""
import datetime as dt
import json
import shutil
import uuid
from pathlib import Path

import levar_celular
import repetidos
from db import centavos, em_centavos
from importador import chave_importacao, normalizar

VERSAO_ARQUIVO = 100  # alto de propósito: o "Restaurar" do celular recusa este arquivo
ORDEM = ("categorias", "contas", "regras", "faturas", "itens", "lancamentos", "previstos", "orcamento",
         "metas", "calculadora", "config")
TABELAS_SQL = ("categorias", "contas", "regras", "faturas", "fatura_itens", "lancamentos", "previstos",
               "orcamento", "metas", "calculadora", "config")


MARCA_RESTAURADO = "sinc-restaurado"  # o backup.restaurar deixa na pasta de cada perfil


def esquecer_se_restaurado(banco, con):
    """Depois de restaurar um backup, a base da última sincronização é esquecida: senão o que voltou pareceria
    "apagado no outro aparelho" e sairia de novo. Sem base nada é apagado, só se soma."""
    marca = Path(banco.caminho).parent / MARCA_RESTAURADO
    if marca.exists():
        con.execute("DELETE FROM config WHERE chave = 'sinc_base'")
    return marca


def pendente(con):
    """True se algo mudou neste aparelho desde a última sincronização."""
    return con.execute("SELECT 1 FROM alteracoes LIMIT 1").fetchone() is not None


def consertar_gatilhos(con):
    """Troca os gatilhos das versões 1.60 a 1.63 (davam erro ao gravar) assim que o banco é aberto."""
    if con.execute("SELECT 1 FROM sqlite_master WHERE type = 'trigger' AND (name LIKE 'sinc!_%' ESCAPE '!'"
                   " OR name LIKE 's2!_%' ESCAPE '!')").fetchone():
        preparar(con)


def preparar(con):
    """Anota a hora de cada mudança, para saber qual é a mais recente quando os dois lados mexem no mesmo."""
    con.execute("CREATE TABLE IF NOT EXISTS alteracoes (tabela TEXT, linha INTEGER, quando TEXT,"
                " PRIMARY KEY (tabela, linha))")
    for t in TABELAS_SQL:
        # as configurações da própria sincronização não contam como mudança
        novo = " WHEN NEW.chave NOT LIKE 'sinc_%'" if t == "config" else ""
        velho = " WHEN OLD.chave NOT LIKE 'sinc_%'" if t == "config" else ""
        for nome, evento, quando, tabela, linha in (
                ("ins", "INSERT", novo, t, "NEW.rowid"), ("upd", "UPDATE", novo, t, "NEW.rowid"),
                ("del", "DELETE", velho, "!apagou " + t, "OLD.rowid")):
            con.execute(f"DROP TRIGGER IF EXISTS sinc_{t}_{'insert' if nome == 'ins' else 'update'}")
            con.execute(f"DROP TRIGGER IF EXISTS s2_{t}_{nome}")
            # Sem "OR REPLACE": dentro do gatilho vale a regra de conflito do comando de fora (um "ON CONFLICT DO
            # UPDATE" fazia a gravação falhar). Apagar e inserir funciona com qualquer comando.
            con.execute(f"CREATE TRIGGER IF NOT EXISTS s3_{t}_{nome} AFTER {evento} ON {t}{quando} BEGIN"
                        f" DELETE FROM alteracoes WHERE tabela = '{tabela}' AND linha = {linha};"
                        f" INSERT INTO alteracoes VALUES ('{tabela}', {linha}, datetime('now')); END")


# ---------- no computador: o arquivo na pasta do Drive e a cópia de antes ----------
def nome_arquivo(perfil):
    return f"Sincronizacao Minhas Financas - {perfil}.mfsync"


def pasta_sugerida():
    """Pasta do Google Drive para computador, se houver."""
    for p in (Path("G:/Meu Drive"), Path("G:/My Drive"), Path.home() / "Google Drive", Path.home() / "Meu Drive"):
        try:
            if p.is_dir():
                return str(p)
        except OSError:
            pass
    return ""


def _copias(banco):
    """O arquivo do banco (cifrado, se o perfil tem senha) e onde fica a cópia de antes de sincronizar."""
    atual = Path(banco.caminho)
    if banco.chave:
        import cofre
        atual = cofre.caminho_banco_cifrado(atual)
    return atual, atual.with_name("antes-de-sincronizar-" + atual.name)


def no_computador(banco, arquivo, senha):
    """Sincroniza o perfil com o arquivo (caminho), guardando antes uma cópia dos dois. Devolve o resumo."""
    arquivo = Path(arquivo)
    atual, copia = _copias(banco)
    antigo = arquivo.read_bytes() if arquivo.exists() else None
    antes = atual.read_bytes()
    anterior = copia.with_name("antes-de-sincronizar.mfsync")
    anterior.unlink(missing_ok=True)
    if antigo:
        anterior.write_bytes(antigo)
    with banco._conexao() as con:
        marca = esquecer_se_restaurado(banco, con)
        novo, resumo = sincronizar(con, antigo, senha)
    marca.unlink(missing_ok=True)
    guardar_antes(banco, antes, resumo)
    temporario = arquivo.with_name(arquivo.name + ".novo")
    temporario.write_bytes(novo)
    temporario.replace(arquivo)
    return resumo


def guardar_antes(banco, antes, resumo):
    """Guarda como estava o banco antes de receber mudanças (rodada que não trouxe nada não apaga a cópia)."""
    if antes is not None and any(resumo["recebido"].values()):
        _copias(banco)[1].write_bytes(antes)


def quando_desfazer(banco):
    """De quando é a cópia de antes da última sincronização que trouxe mudanças (None se não há)."""
    copia = _copias(banco)[1]
    return dt.datetime.fromtimestamp(copia.stat().st_mtime) if copia.exists() else None


def pode_desfazer(banco):
    return _copias(banco)[1].exists()


def desfazer(banco, arquivo=None):
    """Volta o perfil a como estava antes da última sincronização que trouxe mudanças. Quem chama reabre o
    banco e desliga a sincronização automática, senão as mudanças voltam em seguida."""
    atual, copia = _copias(banco)
    (atual.parent / MARCA_RESTAURADO).touch()
    shutil.copy2(copia, atual)
    copia.unlink()
    anterior = copia.with_name("antes-de-sincronizar.mfsync")
    if arquivo and anterior.exists():
        shutil.copy2(anterior, arquivo)


def _k(*partes):
    return json.dumps(partes, ensure_ascii=False, separators=(",", ":"))


def _n(v):
    return None if v is None else round(float(v), 2)


def _linhas(con, sql, args=()):
    cur = con.execute(sql, args)
    nomes = [d[0] for d in cur.description]
    return [dict(zip(nomes, r)) for r in cur.fetchall()]


def _numerar(itens):
    """itens = [(base da chave, registro, linha)]. Iguais (duas compras idênticas no dia) levam 0, 1, 2..."""
    docs, linhas, vistos = {}, {}, {}
    for base, reg, linha in sorted(itens, key=lambda x: (x[0], json.dumps(x[1], sort_keys=True, default=str))):
        n = vistos.get(base, 0)
        vistos[base] = n + 1
        chave = base[:-1] + f",{n}]"
        docs[chave] = reg
        linhas[chave] = linha
    return docs, linhas


def ler_local(con):
    """(documento {tabela: {chave: registro}}, {tabela: {chave: linha}}, {tabela: {chave: quando}})."""
    doc, linhas = {}, {}
    cats = {r["id"]: [r["tipo"], r["nome"]] for r in _linhas(con, "SELECT id, tipo, nome FROM categorias")}
    contas = {r["id"]: r["nome"] for r in _linhas(con, "SELECT id, nome FROM contas")}

    def por(tabela, itens):
        doc[tabela] = {c: reg for c, reg, _ in itens}
        linhas[tabela] = {c: lin for c, _, lin in itens}

    por("categorias", [(_k(r["tipo"], r["nome"]), {"interna": int(r["interna"] or 0), "icone": r["icone"] or ""},
                        r["id"]) for r in _linhas(con, "SELECT id, nome, tipo, interna, icone FROM categorias")])
    por("contas", [(_k(r["nome"]), {"banco": r["banco"] or "", "numero": r["numero"] or "", "saldo": _n(r["saldo"]),
                                    "saldo_data": r["saldo_data"]}, r["id"])
                   for r in _linhas(con, "SELECT * FROM contas")])
    por("regras", [(_k(r["padrao"]), {"categoria": cats[r["categoria_id"]], "automatica": int(r["automatica"] or 0)},
                    r["id"]) for r in _linhas(con, "SELECT * FROM regras")])
    faturas = {r["id"]: r for r in _linhas(con, "SELECT * FROM faturas")}
    for f in faturas.values():
        f["k"] = _k(f["banco"], f["cartao"] or "", f["vencimento"])
    por("faturas", [(f["k"], {"banco": f["banco"], "cartao": f["cartao"] or "", "vencimento": f["vencimento"],
                              "emissao": f["emissao"], "total": _n(f["total_fatura"])}, i)
                    for i, f in faturas.items()])
    itens = []
    for r in _linhas(con, "SELECT * FROM fatura_itens"):
        f = faturas[r["fatura_id"]]["k"]
        reg = {"fatura": f, "data": r["data"], "descricao": r["descricao"], "valor": _n(r["valor"]),
               "parcela": r["parcela"] or "", "internacional": int(r["internacional"] or 0),
               "categoria": cats[r["categoria_id"]]}
        itens.append((_k(f, r["data"], normalizar(r["descricao"]), reg["valor"], reg["parcela"]), reg, r["id"]))
    doc["itens"], linhas["itens"] = _numerar(itens)

    lancs = _linhas(con, "SELECT * FROM lancamentos WHERE valor > 0")
    itens = []
    for r in lancs:
        conta = contas.get(r["conta_id"], "")
        reg = {"data": r["data"], "descricao": r["descricao"], "valor": _n(r["valor"]), "tipo": r["tipo"],
               "categoria": cats[r["categoria_id"]], "conta": conta, "forma": r["forma"] or "",
               "pessoa": r["pessoa"] or "", "fixa": r["fixa"], "origem": r["origem"] or "manual",
               "importado": int(bool(r["chave_importacao"])), "par": None}
        itens.append((_k(r["data"], normalizar(r["descricao"]), reg["valor"], r["tipo"], conta), reg, r["id"]))
    doc["lancamentos"], linhas["lancamentos"] = _numerar(itens)
    por_id = {i: c for c, i in linhas["lancamentos"].items()}
    for r in lancs:
        if r["par_id"] in por_id:
            doc["lancamentos"][por_id[r["id"]]]["par"] = por_id[r["par_id"]]

    itens = []
    for r in _linhas(con, "SELECT * FROM previstos"):
        conta = contas.get(r["conta_id"], "")
        reg = {"data": r["data"], "descricao": r["descricao"], "valor": _n(r["valor"]), "tipo": r["tipo"],
               "categoria": r["categoria"] or "", "conta": conta}
        itens.append((_k(r["data"], normalizar(r["descricao"]), reg["valor"], r["tipo"], conta), reg, r["id"]))
    doc["previstos"], linhas["previstos"] = _numerar(itens)

    por("orcamento", [(_k(*cats[r["categoria_id"]]), {"valor": _n(r["valor"])}, r["categoria_id"])
                      for r in _linhas(con, "SELECT categoria_id, valor FROM orcamento")])
    por("metas", [(_k(r["nome"]), {"nome": r["nome"], "alvo": _n(r["alvo"]), "prazo": r["prazo"] or None,
                                   "inicial": _n(r["inicial"]), "usar_poupanca": int(bool(r["usar_poupanca"])),
                                   "criada": (r["criada"] or "")[:10],
                                   "parte": _n(r["parte"] if r["parte"] is not None else 100)}, r["id"])
                  for r in _linhas(con, "SELECT * FROM metas")])
    itens = []
    for r in _linhas(con, "SELECT id, tipo, nome, valor, dia, grupo FROM calculadora"):
        tipo = "extra" if r["tipo"] == "destino" else r["tipo"]
        # dia e grupo só vão quando preenchidos: arquivos antigos, sem eles, continuam iguais
        mais = {k: r[k] for k in ("dia", "grupo") if r[k] is not None}
        itens.append((_k(tipo, r["nome"]), {"tipo": tipo, "nome": r["nome"], "valor": _n(r["valor"]), **mais}, r["id"]))
    doc["calculadora"], linhas["calculadora"] = _numerar(itens)

    conf = []
    for r in _linhas(con, "SELECT rowid AS linha, chave, valor FROM config WHERE chave IN"
                          " ('nomes_internos', 'categorias_fixas',"
                          " 'nomes_juntos', 'nomes_diferentes', 'nomes_sozinhos') OR chave GLOB 'falta_*' OR chave GLOB 'ancoras_*'"
                          " OR chave GLOB 'pagar_*' OR chave GLOB 'pago_*' OR chave GLOB 'pagnao_*'"
                          " OR chave GLOB 'pagmes_*' OR chave GLOB 'pagdaqui_*' OR chave GLOB 'prevmud_*'"
                          " OR chave GLOB 'separado_*' OR chave GLOB 'orcmes_*'"):
        chave = r["chave"]
        if chave.startswith("ancoras_"):  # o id da conta muda de um aparelho para o outro: vai o nome
            cid = chave.split("_", 1)[1]
            if not cid.isdigit() or int(cid) not in contas:
                continue
            chave = "ancoras:" + contas[int(cid)]
        conf.append((_k(chave), {"chave": chave, "valor": r["valor"]}, r["linha"]))
    por("config", conf)

    horas = {(r["tabela"], r["linha"]): r["quando"] for r in _linhas(con, "SELECT * FROM alteracoes")}
    sql = {"itens": "fatura_itens"}
    quando = {t: {c: horas[(sql.get(t, t), lin)] for c, lin in linhas[t].items() if (sql.get(t, t), lin) in horas}
              for t in ORDEM}
    return doc, linhas, quando


def unir_contas(con, base, remoto):
    """A mesma conta com nomes diferentes em cada aparelho ("Itaú" e "Itau 1234") duplicaria os lançamentos: a
    daqui passa a ter o nome que está no arquivo. Só vale para contas que nunca foram sincronizadas (renomear
    depois continua sendo uma mudança normal) e quando não há dúvida: mesmo nome sem acento, mesmo banco e
    número, ou mesmo banco com pelo menos metade dos lançamentos iguais."""
    daqui = {r["nome"]: r for r in _linhas(con, "SELECT id, nome, banco, numero FROM contas")}
    la = {json.loads(c)[0]: v for c, v in remoto.get("contas", {}).items()}
    ja = {json.loads(c)[0] for c in base.get("contas", {})}
    minhas = [n for n in daqui if n not in ja and n not in la]
    deles = [n for n in la if n not in ja and n not in daqui]
    if not minhas or not deles:
        return

    def lancs_daqui(cid):
        return {(r["data"], normalizar(r["descricao"]), _n(r["valor"]), r["tipo"]) for r in _linhas(
            con, "SELECT data, descricao, valor, tipo FROM lancamentos WHERE conta_id = ?", (cid,))}

    def lancs_la(nome):
        return {(v["data"], normalizar(v["descricao"]), v["valor"], v["tipo"])
                for v in remoto.get("lancamentos", {}).values() if v["conta"] == nome}

    def mesma(a, b):
        if normalizar(a) == normalizar(b):
            return True
        x, y = daqui[a], la[b]
        banco_x, banco_y = normalizar(x["banco"] or ""), normalizar(y["banco"] or "")
        num_x, num_y = x["numero"] or "", y["numero"] or ""
        if not banco_x or banco_x != banco_y or (num_x and num_y and num_x != num_y):
            return False
        if num_x and num_y:
            return True
        meus, seus = lancs_daqui(x["id"]), lancs_la(b)
        iguais = len(meus & seus)
        return iguais > 0 and iguais * 2 >= min(len(meus), len(seus))

    pares = [(a, b) for a in minhas for b in deles if mesma(a, b)]
    for a, b in pares:
        if sum(p[0] == a for p in pares) == 1 and sum(p[1] == b for p in pares) == 1:
            con.execute("UPDATE contas SET nome = ? WHERE id = ?", (b, daqui[a]["id"]))


_SEM_CATEGORIA = ("Outras despesas", "Outras receitas", "PIX")


def mesmas_compras(base, local, remoto, q_remoto):
    """A mesma compra importada nos dois aparelhos com o nome escrito diferente viraria duas: a do arquivo
    passa a ter a chave da daqui. Só lançamentos importados, novos dos dois lados, de mesmo dia, valor e conta.
    Devolve (base, remoto, q_remoto) ajustados."""
    b, l = base.get("lancamentos", {}), local.get("lancamentos", {})
    r, q = dict(remoto.get("lancamentos", {})), dict(q_remoto.get("lancamentos", {}))

    def onde(v):
        return v["data"], v["valor"], v["tipo"], v["conta"]

    livres = {}
    for c in sorted(set(l) - set(r) - set(b)):
        if l[c]["importado"]:
            livres.setdefault(onde(l[c]), []).append(c)
    b, novo_nome = dict(b), {}
    for c in sorted(set(r) - set(l) - set(b)):
        iguais = livres.get(onde(r[c]), [])
        par = next((x for x in iguais if repetidos.mesmo_nome(l[x]["descricao"], r[c]["descricao"])), None)
        if not r[c]["importado"] or par is None:
            continue
        iguais.remove(par)
        novo_nome[c] = par
        v = r.pop(c)
        q.pop(c, None)
        daqui = l[par]
        if daqui["categoria"][1] in _SEM_CATEGORIA and v["categoria"][1] not in _SEM_CATEGORIA:
            b[par] = daqui  # só a categoria de lá mudou: ela vale
            r[par] = {**daqui, "categoria": v["categoria"]}
        else:
            r[par] = daqui
    for c, v in r.items():
        if v.get("par") in novo_nome:
            r[c] = {**v, "par": novo_nome[v["par"]]}
    return ({**base, "lancamentos": b}, {**remoto, "lancamentos": r}, {**q_remoto, "lancamentos": q})


def juntar(base, local, remoto, q_local, q_remoto):
    """Junta as duas versões em relação à base. Devolve (documento, quando)."""
    doc, quando = {}, {}
    for t in ORDEM:
        b, l, r = base.get(t, {}), local.get(t, {}), remoto.get(t, {})
        ql, qr = q_local.get(t, {}), q_remoto.get(t, {})
        doc[t], quando[t] = {}, {}
        for c in {*l, *r}:
            vb, vl, vr = b.get(c), l.get(c), r.get(c)
            if vl == vr:
                v, q = vl, max(ql.get(c, ""), qr.get(c, ""))
            elif vl == vb:
                v, q = vr, qr.get(c, "")
            elif vr == vb:
                v, q = vl, ql.get(c, "")
            elif vl is None:
                v, q = vr, qr.get(c, "")
            elif vr is None or ql.get(c, "") >= qr.get(c, ""):
                v, q = vl, ql.get(c, "")
            else:
                v, q = vr, qr.get(c, "")
            if v is not None:
                # veio do extrato em um dos aparelhos: continua sendo do extrato (senão fica indo e voltando)
                if t == "lancamentos" and any(x and x.get("importado") for x in (vl, vr)):
                    v = {**v, "importado": 1}
                doc[t][c] = v
                if q:
                    quando[t][c] = q
    return doc, quando


def _aplicar(con, antes, linhas, depois):
    """Leva o banco de `antes` para `depois`, mexendo só no que mudou."""

    def cat(par):
        tipo, nome = par
        con.execute("INSERT OR IGNORE INTO categorias (nome, tipo) VALUES (?, ?)", (nome, tipo))
        return con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = ?", (nome, tipo)).fetchone()[0]

    def conta(nome):
        if not nome:
            return None
        con.execute("INSERT OR IGNORE INTO contas (nome) VALUES (?)", (nome,))
        return con.execute("SELECT id FROM contas WHERE nome = ?", (nome,)).fetchone()[0]

    def gravar(tabela, sql, c, colunas):
        colunas = em_centavos(sql, colunas)
        linha = linhas[tabela].get(c)
        if linha is None:
            cur = con.execute(f"INSERT INTO {sql} ({', '.join(colunas)}) VALUES ({', '.join('?' * len(colunas))})",
                              list(colunas.values()))
            linhas[tabela][c] = cur.lastrowid
        else:
            con.execute(f"UPDATE {sql} SET {', '.join(k + ' = ?' for k in colunas)} WHERE rowid = ?",
                        [*colunas.values(), linha])

    def mudados(t):
        return [(c, v) for c, v in sorted(depois[t].items()) if antes[t].get(c) != v]

    def apagados(t):
        return [linhas[t][c] for c in antes[t] if c not in depois[t]]

    for c, v in mudados("categorias"):
        tipo, nome = json.loads(c)
        cid = cat((tipo, nome))
        con.execute("UPDATE categorias SET interna = ?, icone = ? WHERE id = ?",
                    (v["interna"], v["icone"] or None, cid))
    for c, v in mudados("contas"):
        cid = conta(json.loads(c)[0])
        con.execute("UPDATE contas SET banco = ?, numero = ?, saldo_centavos = ?, saldo_data = ? WHERE id = ?",
                    (v["banco"], v["numero"], centavos(v["saldo"]), v["saldo_data"], cid))
    for c, v in mudados("regras"):
        gravar("regras", "regras", c, {"padrao": json.loads(c)[0], "categoria_id": cat(v["categoria"]),
                                       "automatica": v["automatica"]})

    for linha in apagados("lancamentos"):
        con.execute("UPDATE lancamentos SET par_id = NULL WHERE par_id = ?", (linha,))
        con.execute("DELETE FROM lancamentos WHERE id = ?", (linha,))
    for linha in apagados("itens"):
        con.execute("DELETE FROM fatura_itens WHERE id = ?", (linha,))

    for c, v in mudados("faturas"):
        colunas = {"banco": v["banco"], "cartao": v["cartao"], "vencimento": v["vencimento"],
                   "emissao": v["emissao"], "total_fatura": v["total"]}
        if linhas["faturas"].get(c) is None:
            colunas["total_lancamentos"] = v["total"]
        gravar("faturas", "faturas", c, colunas)
    for c, v in mudados("itens"):
        if v["fatura"] not in linhas["faturas"]:
            continue
        gravar("itens", "fatura_itens", c, {
            "fatura_id": linhas["faturas"][v["fatura"]], "data": v["data"], "descricao": v["descricao"],
            "valor": v["valor"], "parcela": v["parcela"], "internacional": v["internacional"],
            "categoria_id": cat(v["categoria"])})

    novos = mudados("lancamentos")
    # fatura nova: o que veio é o boleto (zero se paga antes); o gasto é a soma das compras
    for c, _ in mudados("faturas"):
        if c not in antes["faturas"]:
            con.execute("UPDATE faturas SET total_lancamentos_centavos = (SELECT COALESCE(SUM(valor_centavos), 0)"
                        " FROM fatura_itens WHERE fatura_id = faturas.id) WHERE id = ?", (linhas["faturas"][c],))

    for c, v in novos:
        conta_id = conta(v["conta"])
        colunas = {"data": v["data"], "descricao": v["descricao"], "valor": v["valor"], "tipo": v["tipo"],
                   "categoria_id": cat(v["categoria"]), "conta_id": conta_id, "forma": v["forma"] or None,
                   "pessoa": v["pessoa"] or None, "fixa": v["fixa"], "origem": v["origem"]}
        era = antes["lancamentos"].get(c, {}).get("importado")
        if v["importado"] and (linhas["lancamentos"].get(c) is None or not era):
            # a chave de importação usa o número da conta neste aparelho: calcula de novo
            t = type("T", (), {"data": dt.date.fromisoformat(v["data"]), "descricao": v["descricao"],
                               "valor": v["valor"] if v["tipo"] == "entrada" else -v["valor"]})
            n = json.loads(c)[-1]
            for chave in chave_importacao([t] * (n + 20), conta_id)[n:]:
                if not con.execute("SELECT 1 FROM lancamentos WHERE chave_importacao = ?", (chave,)).fetchone():
                    colunas["chave_importacao"] = chave
                    break
        gravar("lancamentos", "lancamentos", c, colunas)
    for c, v in novos:
        con.execute("UPDATE lancamentos SET par_id = ? WHERE id = ?",
                    (linhas["lancamentos"].get(v["par"]), linhas["lancamentos"][c]))

    for linha in apagados("faturas"):
        con.execute("DELETE FROM faturas WHERE id = ?", (linha,))
    for c, v in mudados("previstos"):
        gravar("previstos", "previstos", c, {"data": v["data"], "descricao": v["descricao"], "valor": v["valor"],
                                             "tipo": v["tipo"], "categoria": v["categoria"],
                                             "conta_id": conta(v["conta"])})
    for c, v in mudados("orcamento"):
        con.execute("INSERT OR REPLACE INTO orcamento (categoria_id, valor_centavos) VALUES (?, ?)",
                    (cat(json.loads(c)), centavos(v["valor"])))
    for c, v in mudados("metas"):
        gravar("metas", "metas", c, dict(v))
    for c, v in mudados("calculadora"):
        colunas = {"tipo": "destino" if v["tipo"] == "extra" else v["tipo"], "nome": v["nome"], "valor": v["valor"],
                   "dia": v.get("dia"), "grupo": v.get("grupo")}
        if linhas["calculadora"].get(c) is None:
            colunas["criado"] = dt.datetime.now().isoformat(timespec="seconds")
        gravar("calculadora", "calculadora", c, colunas)
    for c, v in mudados("config"):
        chave = v["chave"]
        if chave.startswith("ancoras:"):
            chave = f"ancoras_{conta(chave.split(':', 1)[1])}"
        con.execute("INSERT OR REPLACE INTO config (chave, valor) VALUES (?, ?)", (chave, v["valor"]))

    for t, sql, coluna in (("previstos", "previstos", "id"), ("regras", "regras", "id"),
                           ("orcamento", "orcamento", "categoria_id"), ("metas", "metas", "id"),
                           ("calculadora", "calculadora", "id"), ("config", "config", "rowid")):
        for linha in apagados(t):
            con.execute(f"DELETE FROM {sql} WHERE {coluna} = ?", (linha,))
    for linha in apagados("contas"):
        if not con.execute("SELECT 1 FROM lancamentos WHERE conta_id = ?", (linha,)).fetchone():
            con.execute("DELETE FROM contas WHERE id = ?", (linha,))
    for linha in apagados("categorias"):
        if not any(con.execute(f"SELECT 1 FROM {t} WHERE categoria_id = ?", (linha,)).fetchone()
                   for t in ("lancamentos", "fatura_itens", "regras", "orcamento")):
            con.execute("DELETE FROM categorias WHERE id = ?", (linha,))


def _resumo(antes, depois):
    """Quantos lançamentos e compras de fatura entraram, mudaram ou saíram."""
    novos = mudados = apagados = outros = 0
    for t in ORDEM:
        a, d = antes.get(t, {}), depois.get(t, {})
        n = sum(c not in a for c in d)
        m = sum(c in a and a[c] != v for c, v in d.items())
        x = sum(c not in d for c in a)
        if t in ("lancamentos", "itens"):
            novos, mudados, apagados = novos + n, mudados + m, apagados + x
        else:
            outros += n + m + x
    return {"novos": novos, "mudados": mudados, "apagados": apagados, "outros": outros}


def sincronizar(con, arquivo, senha):
    """Junta o banco com o arquivo (bytes, ou None se ainda não existe). Devolve (bytes novos, resumo).
    Grava no banco; quem chama faz a cópia de segurança antes."""
    if len(senha or "") < 6:
        raise ValueError("Use uma senha com pelo menos 6 caracteres.")
    preparar(con)
    remoto = None
    if arquivo:
        try:
            remoto = levar_celular.decifrar(arquivo, senha)
        except ValueError:
            raise
        except Exception:
            raise ValueError("Senha errada (ou o arquivo está incompleto).")
        if remoto.get("sinc") != 1:
            raise ValueError("Este arquivo não é o de sincronização do Minhas Finanças.")
    if not con.in_transaction:
        con.execute("BEGIN IMMEDIATE")  # ninguém grava entre a leitura e a junção
    linha = con.execute("SELECT valor FROM config WHERE chave = 'sinc_base'").fetchone()
    salvo = json.loads(linha[0]) if linha else {}
    bases = salvo.get("bases") or ([{"rev": None, "dados": salvo["dados"]}] if "dados" in salvo else [])
    # A base só vale se o arquivo descende dela. Se o envio falhou, se o outro aparelho gravou por cima ou
    # se o arquivo sumiu ou é outro, ela é ignorada: aí nada é apagado, só se soma.
    base = {}
    if remoto and salvo.get("id") == remoto["id"]:
        linhagem = remoto.get("linhagem")
        base = next((x for x in reversed(bases) if linhagem is None or x["rev"] in linhagem), {})
    if remoto and not remoto.get("contas_a_pagar"):
        # quem gravou o arquivo não conhece Contas a pagar: faltar lá não quer dizer que foi apagado
        conf = base.get("dados", {}).get("config")
        if conf:
            base = {**base, "dados": {**base["dados"], "config": {
                c: v for c, v in conf.items() if not v["chave"].startswith(("pagar_", "pago_", "pagnao_"))}}}
    if remoto and not remoto.get("orcamento_mes"):  # o mesmo para o orçamento de cada mês
        conf = base.get("dados", {}).get("config")
        if conf:
            base = {**base, "dados": {**base["dados"], "config": {
                c: v for c, v in conf.items() if not v["chave"].startswith("orcmes_")}}}
    if remoto:
        unir_contas(con, base.get("dados", {}), remoto["dados"])
    local, linhas, q_local = ler_local(con)
    remoto = remoto or {"id": uuid.uuid4().hex, "dados": {}, "quando": {}}
    rev = uuid.uuid4().hex
    antes_dados, la, q_la = mesmas_compras(base.get("dados", {}), local, remoto["dados"], remoto["quando"])
    doc, quando = juntar(antes_dados, local, la, q_local, q_la)
    _aplicar(con, local, linhas, doc)
    final = ler_local(con)[0]
    recebido, enviado = _resumo(local, final), _resumo(remoto["dados"], final)
    con.execute("DELETE FROM alteracoes")
    con.execute("INSERT OR REPLACE INTO config (chave, valor) VALUES ('sinc_base', ?)",
                (json.dumps({"id": remoto["id"], "bases": [*([base] if base else bases[-1:]),
                                                           {"rev": rev, "dados": final}]}, ensure_ascii=False),))
    con.execute("DELETE FROM alteracoes")
    linhagem = [*(remoto.get("linhagem") or [x["rev"] for x in bases if x["rev"]]), rev][-300:]
    novo = levar_celular.cifrar({"sinc": 1, "versao": VERSAO_ARQUIVO, "id": remoto["id"], "linhagem": linhagem,
                                 "contas_a_pagar": 1, "orcamento_mes": 1,
                                 "criada": dt.datetime.now().isoformat(timespec="seconds"),
                                 "dados": final, "quando": quando}, senha)
    return novo, {"recebido": recebido, "enviado": enviado}
