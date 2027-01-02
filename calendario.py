"""Calendário: o que entra e sai em cada dia do mês, o saldo da conta dia a dia
e a projeção do mês seguinte pelos meses anteriores (funções puras, testáveis sem Streamlit)."""
import calendar
import statistics
from collections import Counter
from datetime import date, timedelta

import analise
from datas import dia_costume
from insights import (FOLGA_VALOR, separar_rotina, CARTAO, CATEGORIAS_POUPANCA, FIXAS_PADRAO, ler_parcela, VARIAVEIS_SEMPRE, _chave_recorrente,
                      _meses_antes, nome_exibicao)

ESTAVEL = 0.15  # valor que varia até 15% de um mês para o outro conta como "mesmo valor"
GRUPOS = ["certa", "pode", "parou"]  # os três grupos do que falta pagar
MESES_NOME = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro",
              "outubro", "novembro", "dezembro"]


# A projeção olha 6 meses: com o total do mês do meio, errou menos que com 4.
MESES_BASE = 6


def _sinal(l):
    return float(l["valor"]) if l["tipo"] == "entrada" else -float(l["valor"])


def _data(l):
    d = l["data"]
    return d if isinstance(d, date) else date.fromisoformat(str(d)[:10])


def saldo_no_dia(contas, lancamentos, dia):
    """Saldo no fim de `dia`, somando as contas que têm saldo informado (extrato OFX ou do BB).
    Volta para trás (ou anda para frente) a partir do saldo do último extrato de cada conta.
    Devolve (saldo, ids das contas usadas) ou (None, set()) se nenhuma conta tem saldo."""
    total, usadas = 0.0, set()
    for c in contas:
        if c.get("saldo") is None or not c.get("saldo_data"):
            continue
        ref = date.fromisoformat(str(c["saldo_data"])[:10])
        dela = [l for l in lancamentos if l.get("conta_id") == c["id"]]
        if dia >= ref:
            total += float(c["saldo"]) + sum(_sinal(l) for l in dela if ref < _data(l) <= dia)
        else:
            total += float(c["saldo"]) - sum(_sinal(l) for l in dela if dia < _data(l) <= ref)
        usadas.add(c["id"])
    return (round(total, 2), usadas) if usadas else (None, set())


def _item(l):
    return {"descricao": l["descricao"], "nome": nome_exibicao(l["descricao"]), "categoria": l.get("categoria", ""),
            "valor": float(l["valor"]), "tipo": l["tipo"], "interna": bool(l.get("interna")),
            "pessoa": l.get("pessoa") or "", "id": l.get("id"), "categoria_id": l.get("categoria_id"),
            "conta_id": l.get("conta_id"), "data": _data(l)}


def _item_previsto(p):
    item = {"descricao": p["descricao"], "nome": p["descricao"], "categoria": p.get("categoria") or "",
            "valor": float(p["valor"]), "tipo": p["tipo"], "interna": False, "pessoa": "", "previsto": True,
            "id": p.get("id"), "data": _data(p), "conta_id": p.get("conta_id")}
    if p.get("conta_pagar"):  # se marca e edita em Contas a pagar, não por aqui
        item.update(previsto=False, esperado=True, conta_pagar=True)
        if p.get("falta_extrato"):
            item["nome"] += " (paga, falta no extrato)"
            item["falta_extrato"] = True
    if p.get("esperado"):  # vem da média dos meses anteriores, não foi a pessoa que pôs
        item.update(previsto=False, esperado=True, grupo=p.get("grupo"), dia_costume=p.get("dia_costume"), quando=p.get("quando"))
        item["chave_falta"] = p.get("chave_falta")
    return item


EXCECAO = 2  # lancamentos.fixa: a pessoa disse que foi exceção (não entra na projeção)
DIAS_MESMA_CONTA = 3  # com nomes diferentes, até onde os dias podem distar e ainda ser a mesma conta
FOLGA = 4  # dias: conta que era para ter vindo antes disso provavelmente não vem (ou mudou de nome)


def _aplicar_mudancas(itens, mudancas, ano, mes):
    """O que a pessoa mudou no que "costuma vir" (contas_pagar.mudancas). Devolve (o que fica, o que saiu)."""
    m, n_dias = f"{ano:04d}-{mes:02d}", calendar.monthrange(ano, mes)[1]
    fica, saiu = [], []
    for r in itens:
        valem = [x for x in mudancas if not x.get("novo") and x["tipo"] == r["tipo"] and x["chave"] == r["chave"]
                 and abs(x["dia_meio"] - r["dia_meio"]) <= 5
                 and (x.get("mes") == m or ("desde" in x and x["desde"] <= m))]
        if not valem:
            fica.append(r)
            continue
        x = max(valem, key=lambda x: (x.get("mes") == m, x.get("desde", "")))
        if x.get("fora"):
            saiu.append(r)
            continue
        fica.append({**r, "nome": x["nome"], "valor": x["valor"], "dia": min(x["dia"], n_dias), "quando": ""})
    return fica, saiu


def _novos(mudancas, ano, mes):
    """Entradas que a pessoa disse que vêm todo mês."""
    m, n_dias = f"{ano:04d}-{mes:02d}", calendar.monthrange(ano, mes)[1]
    return [{"dia": min(x["dia"], n_dias), "dia_meio": x["dia_meio"], "quando": "", "nome": x["nome"],
             "categoria": "", "valor": x["valor"], "tipo": x["tipo"], "chave": x["chave"], "grupo": "entrada",
             "estavel": True, "meses": 1, "de_meses": 1, "minimo": x["valor"], "maximo": x["valor"]}
            for x in mudancas if x.get("novo") and x["desde"] <= m]


def sem_repetidas(itens, contas, campo="nome"):
    """Tira do que "costuma se repetir" o que já está em Contas a pagar (um por conta), para não contar duas
    vezes. Devolve (o que sobrou, o que saiu)."""
    from contas_pagar import mesmo_nome, parecida
    resto, fora = list(itens), []
    for c in contas:
        if c.get("substitui"):  # já entrou no lugar de um item que foi tirado pelo nome
            continue
        venc = c.get("dia_vencimento") or _data(c).day
        # sem nada no nome em comum, só é a mesma se cair em dias próximos: duas contas de mesmo valor
        # (ou da mesma categoria) em dias distantes são duas contas, e esconder uma sumiria com o gasto
        iguais = [i for i, r in enumerate(resto) if r["tipo"] == "saida" and parecida(
            c["valor"], c["descricao"], c["categoria"], r["valor"], r[campo], r["categoria"])
            and (mesmo_nome(c["descricao"], r[campo])
                 or abs((r.get("dia") or _data(r).day) - venc) <= DIAS_MESMA_CONTA)]
        if iguais:
            fora.append(resto.pop(min(iguais, key=lambda i: abs(resto[i]["valor"] - c["valor"]))))
    return resto, fora


def ja_lancados(lancamentos, previstos, ano, mes):
    """Posições (em `previstos`) do que a pessoa anotou para o mês e já foi lançado: mesmo tipo e valor, até
    2 dias antes do dia anotado ou depois dele. Cada lançamento serve para um só."""
    do_mes = [l for l in lancamentos if (_data(l).year, _data(l).month) == (ano, mes) and not l.get("interna")]
    feitos, usados = set(), set()
    for n, x in enumerate(previstos):
        d = _data(x)
        if x.get("conta_pagar") or x.get("esperado") or (d.year, d.month) != (ano, mes):
            continue
        achado = next((i for i, l in enumerate(do_mes) if i not in usados and l["tipo"] == x["tipo"]
                       and _data(l).day >= d.day - 2 and abs(float(l["valor"]) - float(x["valor"])) < 0.01), None)
        if achado is not None:
            usados.add(achado)
            feitos.add(n)
    return feitos


def sem_anotadas(itens, anotados, dia=lambda r: r["dia"]):
    """Tira do que "costuma se repetir" o que a pessoa anotou no calendário com outro nome: mesmo valor, em dias
    próximos. Devolve (o que sobrou, o que saiu, [{id, nome, com, valor}] para ela poder separar)."""
    resto, fora, juntadas = list(itens), [], []
    for x in anotados:
        if x.get("conta_pagar") or x.get("separado") or x.get("esperado"):
            continue
        iguais = [i for i, r in enumerate(resto) if r["tipo"] == x["tipo"] and abs(dia(r) - _data(x).day) <= 3
                  and abs(float(r["valor"]) - float(x["valor"])) < 0.01]
        if iguais:
            r = resto.pop(min(iguais, key=lambda i: abs(dia(resto[i]) - _data(x).day)))
            fora.append(r)
            juntadas.append({"id": x.get("id"), "nome": x["descricao"], "valor": round(float(x["valor"]), 2),
                             "com": r.get("nome") or r.get("descricao")})
    return resto, fora, juntadas


def falta_pagar(lancamentos, ano, mes, hoje, categorias_fixas=FIXAS_PADRAO, previstos=(), ajustes=None, mudancas=()):
    """O que ainda falta sair no mês corrente, em três grupos (GRUPOS; só o que está marcado soma), uma conta por linha, para a pessoa conferir: o que se repete e
    ainda não veio (inclusive o cartão) e o que ela mesma anotou. `ajustes` = {"tirados": [chave],
    "valores": {chave: valor}} guarda o que ela desmarcou ou corrigiu.
    Devolve None se não há histórico para saber o que se repete."""
    if (ano, mes) != (hoje.year, hoje.month):
        return None
    p = projecao(lancamentos, ano, mes, hoje, categorias_fixas, mudancas=mudancas)
    if not p or len(p["base"]) < 2:
        return None
    ajustes = ajustes or {}
    valores = ajustes.get("valores", {})
    saidas = [l for l in lancamentos if (_data(l).year, _data(l).month) == (ano, mes) and l["tipo"] == "saida"
              and not l.get("interna") and _data(l).day <= hoje.day]
    ultimo = max((_data(l).day for l in saidas), default=hoje.day)
    feitos = {}
    for l, extra in zip(lancamentos, _rotina(lancamentos)):
        if (_data(l).year, _data(l).month) == (ano, mes) and l["tipo"] == "saida" and extra is not False:
            feitos[_chave(l)] = feitos.get(_chave(l), 0) + 1
    from contas_pagar import mesmo_nome
    itens = []
    base = p["base"]
    tirados_, marcados = set(ajustes.get("tirados", ())), set(ajustes.get("marcados", ()))
    lembra = ajustes.get("lembra", {})

    def item(chave, nome, valor, dia, categoria, previsto_id=None, grupo="certa", conta=None, detalhe=""):
        if conta in lembra and grupo != "parou":  # o que a pessoa marcou ou tirou antes vale nos outros meses
            grupo, detalhe = ("certa", "você marcou antes") if lembra[conta] else ("pode", "você tirou antes")
        itens.append({"chave": chave, "nome": nome, "valor": round(float(valores.get(chave, valor)), 2),
                      "dia": dia, "categoria": categoria, "grupo": grupo, "conta": conta, "detalhe": detalhe,
                      "marcado": chave in marcados or (grupo == "certa" and chave not in tirados_),
                      "previsto_id": previsto_id})

    contas_do_mes = [x for x in previstos if x.get("conta_pagar")
                     and (_data(x).year, _data(x).month) == (ano, mes)]
    a_mostrar = [x for x in previstos if x["tipo"] == "saida" and (_data(x).year, _data(x).month) == (ano, mes)
                 and _data(x).day >= ultimo - FOLGA]
    esperadas, _, juntadas = sem_anotadas(sem_repetidas(p["recorrentes"], contas_do_mes)[0], a_mostrar)

    # o histórico de cada conta nos meses que a projeção olha (sem os pedidos extras)
    historia = {}
    for l, extra in zip(lancamentos, _rotina(lancamentos)):
        m = (_data(l).year, _data(l).month)
        if (l["tipo"] == "saida" and not l.get("interna") and extra is not False and l.get("fixa") != EXCECAO
                and (m in base or m == (ano, mes))):
            historia.setdefault(_chave(l), {}).setdefault(m, []).append(l)

    def classificar(chave):
        """(grupo, detalhe, vezes por mês) de uma conta que se repete."""
        por_mes = historia.get(chave, {})
        vieram = [m for m in base if m in por_mes]
        recentes = [m for m in base[-3:] if m in por_mes]
        vezes = int(statistics.median_high([len(por_mes[m]) for m in (recentes or vieram)] or [1]))
        if vieram and not any(m in por_mes for m in [*base[-2:], (ano, mes)]):
            return "parou", f"nada desde {MESES_NOME[vieram[-1][1] - 1]}", vezes
        ultima = f" · última em {MESES_NOME[vieram[-1][1] - 1]}" if vieram else ""
        if vezes > 1:
            return "pode", "várias vezes por mês", vezes
        if len(recentes) < len(base[-3:]):
            return "pode", "não é todo mês" + ultima, vezes
        v = [float(por_mes[m][0]["valor"]) for m in recentes]
        cat = por_mes[recentes[-1]][0].get("categoria") or ""
        if cat == CARTAO or cat in categorias_fixas or max(v) - min(v) <= ESTAVEL * statistics.median(v):
            return "certa", "todo mês", vezes
        return "pode", "o valor varia" + ultima, vezes

    def varias(chave, nome, dia, categoria):
        """Várias vezes no mês: uma linha só, com o que ainda costuma faltar."""
        por_mes = historia.get(chave, {})
        totais = [sum(float(l["valor"]) for l in por_mes[m]) for m in base if m in por_mes][-3:]
        if not totais or any(mesmo_nome(c["descricao"], nome) for c in contas_do_mes):
            return
        falta = statistics.median(totais) - sum(float(l["valor"]) for l in por_mes.get((ano, mes), []))
        if falta >= 0.01:
            item(f"{chave}|g", nome, falta, dia, categoria, grupo="pode", conta=chave,
                 detalhe="várias vezes por mês · costuma somar")

    fim = calendar.monthrange(ano, mes)[1]
    agrupadas = set()
    for r in esperadas:
        if r["tipo"] != "saida" or r["grupo"] == "poupanca" or r["chave"] in agrupadas:
            continue
        minimo_meses = min(3, len(base))
        grupo, detalhe, vezes = classificar(r["chave"])
        if vezes > 1 and grupo != "parou":
            if r["meses"] >= minimo_meses:
                agrupadas.add(r["chave"])
                dias_dela = [x["dia"] for x in esperadas if x["chave"] == r["chave"]]
                varias(r["chave"], r["nome"], max(dias_dela), r["categoria"])
            continue
        if feitos.get(r["chave"], 0) > 0:
            feitos[r["chave"]] -= 1
            continue
        if r["meses"] >= minimo_meses and r["dia"] >= ultimo - FOLGA:
            item(f"{r['chave']}|{r['dia_meio']}", r["nome"], r["valor"], r["dia"], r["categoria"],
                 grupo=grupo, conta=r["chave"], detalhe=detalhe)
    # PIX para a mesma pessoa várias vezes no mês em dias sem padrão (a projeção não os mostra)
    na_projecao = {r["chave"] for r in p["recorrentes"]}
    for chave, por_mes in historia.items():
        antes = [por_mes[m] for m in base if m in por_mes]
        if chave in na_projecao or len(base) < 4 or len(antes) < len(base) - 1 or not antes[-1][-1].get("pessoa"):
            continue
        valores_antes = [round(float(l["valor"]), 2) for v in antes for l in v]
        if valores_antes.count(statistics.mode(valores_antes)) < 0.7 * len(valores_antes):
            continue
        if statistics.median(len(v) for v in antes) > 1:
            ultimo_pix = max((l for v in antes for l in v), key=_data)
            varias(chave, f"PIX para {ultimo_pix['pessoa']}", fim, ultimo_pix.get("categoria") or "")
    usados = set()
    for x in contas_do_mes:  # o que está em Contas a pagar e sem marcar, falta (seja qual for o dia)
        if not x["paga"]:
            nome = x["descricao"] + (" (paga, falta no extrato)" if x.get("falta_extrato") else "")
            item(f"previsto|{x['id']}", nome, x["valor"], _data(x).day, x.get("categoria") or "", x["id"])
    for x in previstos:
        d = _data(x)
        if x.get("conta_pagar") or x["tipo"] != "saida" or (d.year, d.month) != (ano, mes) or d.day < ultimo - FOLGA:
            continue
        pago = next((i for i, l in enumerate(saidas) if i not in usados and _data(l).day >= d.day - 2
                     and abs(float(l["valor"]) - float(x["valor"])) < 0.01), None)
        if pago is not None:
            usados.add(pago)
            continue
        item(f"previsto|{x['id']}", x["descricao"], x["valor"], d.day, x.get("categoria") or "", x["id"])
    itens.sort(key=lambda i: (GRUPOS.index(i["grupo"]), i["dia"], -i["valor"]))
    dias = calendar.monthrange(ano, mes)[1]
    return {"itens": itens, "juntadas": juntadas, "total": round(sum(i["valor"] for i in itens if i["marcado"]), 2),
            "dia_a_dia": round(p["dia_a_dia"] * (dias - ultimo) / dias, 2), "ultimo": ultimo}


def faturas_previstas(faturas, itens_fatura, lancamentos=()):
    """As faturas importadas no formato da projeção. "chaves": com que nome os pagamentos deste cartão já vieram."""
    nomes, chaves = {l["id"]: _chave(l) for l in lancamentos if l.get("id")}, {}
    for f in faturas:
        chaves.setdefault((f["banco"], f["cartao"]), set()).update(
            nomes[i] for i in f.get("pagamentos", ()) if i in nomes)
    # paga num mês anterior, já contou lá: entra zerada (não vira linha, mas segura o pagamento de costume)
    return [{"nome": f"Fatura {f['banco']} {f['cartao'] or ''}".strip(), "banco": f["banco"],
             "vencimento": date.fromisoformat(str(f["vencimento"])[:10]),
             "chaves": chaves[f["banco"], f["cartao"]],
             "valor": 0.0 if analise.conta_em(f)[:7] != str(f["vencimento"])[:7] else
             round(sum(float(i["valor"]) for i in itens_fatura if i["fatura_id"] == f["id"]), 2)} for f in faturas]


def casar_cartao(itens, faturas):
    """{posição do item: posição da fatura}: quais pagamentos de cartão esperados são destas faturas (no formato de
    faturas_previstas), um para cada. itens: [(chave, nome, valor, dia)]. Na ordem: o nome que já pagou aquele
    cartão; o valor e o banco citado (analise.casar); e o que sobrar, se não cita outro banco."""
    feito = {}

    def dar(pares):
        for *_, n, k in sorted(pares):
            if n not in feito and k not in feito.values():
                feito[n] = k

    def longe(n, k):
        return abs(float(itens[n][2]) - float(faturas[k]["valor"]))

    dar((longe(n, k), n, k) for n, i in enumerate(itens) for k, f in enumerate(faturas)
        if i[0] and i[0] in f.get("chaves", ()))
    faltam = [n for n in range(len(itens)) if n not in feito]
    livres = [{"id": k, "banco": f.get("banco"), "vencimento": f["vencimento"], "total_fatura": f["valor"]}
              for k, f in enumerate(faturas) if k not in feito.values()]
    casados = analise.casar(livres, [(itens[n][3], itens[n][2], itens[n][1]) for n in faltam])
    dar((longe(faltam[i], k), faltam[i], k) for i, k in casados.items())
    dar((longe(n, k), n, k) for n, i in enumerate(itens) for k, f in enumerate(faturas)
        if f.get("banco") in (analise.emissores_citados(i[1]) or {f.get("banco")}))
    return feito


def cartao_ja_contado(itens, faturas, lancamentos, ano, mes):
    """Quanto da lista do que falta (falta_pagar) é pagamento de fatura que já conta nos gastos do mês: as compras
    dela entram no vencimento, então somar também o pagamento contaria o cartão duas vezes."""
    abertas = [{**f, "valor": float(f["total_lancamentos"])} for f in faturas
               if str(f["conta_em"])[:7] == f"{ano:04d}-{mes:02d}" and not f.get("pagamentos")]
    chaves = {(f["banco"], f["cartao"]): p["chaves"] for f, p in zip(faturas, faturas_previstas(faturas, [], lancamentos))}
    abertas = [{**f, "chaves": chaves[f["banco"], f["cartao"]],
                "vencimento": date.fromisoformat(str(f["vencimento"])[:10])} for f in abertas]
    cartao = [i for i in itens if i["marcado"] and i["categoria"] == "Cartão de crédito"]
    casados = casar_cartao([(i["chave"].rpartition("|")[0], i["nome"], i["valor"], date(ano, mes, i["dia"]))
                            for i in cartao], abertas)
    return round(sum(cartao[n]["valor"] for n in casados), 2)


def trocar_por_faturas(recorrentes, previstos, faturas, ano, mes):
    """No mês da projeção, a fatura importada vale no lugar do pagamento de costume daquele cartão. Devolve
    (recorrentes que ficam, pagamentos que saíram, faturas que entram)."""
    do_mes = [f for f in faturas if (f["vencimento"].year, f["vencimento"].month) == (ano, mes)]
    if not do_mes:
        return recorrentes, [], []
    cartao = [r for r in recorrentes if r["tipo"] == "saida" and r["categoria"] == "Cartão de crédito"]
    casados = casar_cartao([(r["chave"], r["nome"], r["valor"], date(ano, mes, r["dia"])) for r in cartao], do_mes)
    fora = [cartao[n] for n in casados]
    # a pessoa já pôs o pagamento desta fatura no mês: vale o dela
    postos = [x for x in previstos if x["tipo"] == "saida" and x.get("categoria") == "Cartão de crédito"]
    ja = set(casar_cartao([("", x["descricao"], x["valor"], _data(x)) for x in postos], do_mes).values())
    return ([r for r in recorrentes if not any(r is x for x in fora)], fora,
            [f for k, f in enumerate(do_mes) if k not in ja and f["valor"]])


def contas_conhecidas(lancamentos):
    """Tudo o que já foi pago alguma vez, uma linha por conta (para pesquisar e repetir): nome, último valor,
    dia de costume e quando foi a última vez. Da mais recente para a mais antiga."""
    grupos = {}
    for l in lancamentos:
        if l["tipo"] == "saida" and not l.get("interna"):
            nome = f"PIX para {l['pessoa']}" if l.get("pessoa") else nome_exibicao(l["descricao"])
            grupos.setdefault(_chave(l) or nome, []).append((l, nome))
    out, nomes = [], set()
    for itens in sorted(grupos.values(), key=lambda v: max(_data(l) for l, _ in v), reverse=True):
        ultimo, nome = max(itens, key=lambda x: _data(x[0]))
        if nome.casefold() in nomes:
            continue
        nomes.add(nome.casefold())
        out.append({"nome": nome, "valor": round(float(ultimo["valor"]), 2), "data": _data(ultimo),
                    "dia": round(statistics.median(_data(l).day for l, _ in itens)),
                    "categoria": ultimo.get("categoria") or ""})
    return out


def dia_para_incluir(dia_costume, ano, mes, hoje):
    """Dia sugerido ao incluir uma conta: o de costume, se ainda está por vir; senão, o fim do mês (um dia perto
    de um pagamento igual já feito faria o app achar que é o mesmo)."""
    fim = calendar.monthrange(ano, mes)[1]
    return dia_costume if dia_costume and hoje.day + 2 < dia_costume <= fim else fim


def fechamento(lancamentos, ano, mes, hoje, categorias_fixas=FIXAS_PADRAO, previstos=(), mudancas=(), contas=()):
    """O que o app teria previsto no dia 1º do mês x o que aconteceu, conta por conta. None sem histórico."""
    p = projecao(lancamentos, ano, mes, date(ano, mes, 1), categorias_fixas, so_recentes=True, previstos=previstos,
                 mudancas=mudancas)
    if p is None:
        return None
    reais = [l for l in lancamentos if (_data(l).year, _data(l).month) == (ano, mes) and l["tipo"] == "saida"
             and not l.get("interna")]
    corrente = (ano, mes) == (hoje.year, hoje.month)
    usados, linhas = set(), []

    def linha(nome, previsto, achados, dia):
        usados.update(id(l) for l in achados)
        real = round(sum(float(l["valor"]) for l in achados), 2)
        if not achados:
            situacao = "ainda não veio" if corrente and dia >= hoje.day - FOLGA else "não veio"
        elif abs(real - previsto) <= previsto * 0.1:
            situacao = "como previsto"
        else:
            situacao = "veio maior" if real > previsto else "veio menor"
        linhas.append({"nome": nome, "previsto": round(previsto, 2), "real": real, "situacao": situacao,
                       "ids": [l["id"] for l in achados if l.get("id")],
                       "excecao": bool(achados) and all(l.get("fixa") == EXCECAO for l in achados)})

    costume = [r for r in p["recorrentes"] if r["tipo"] == "saida" and r["grupo"] != "poupanca"]
    quantas = {}
    for r in costume:
        quantas[r["chave"]] = quantas.get(r["chave"], 0) + 1
    for r in costume:
        livres = [l for l in reais if id(l) not in usados and _chave(l) == r["chave"]]
        if quantas[r["chave"]] > 1 and livres:  # várias vezes por mês: uma de cada, a de valor mais perto
            livres = [min(livres, key=lambda l: abs(float(l["valor"]) - r["valor"]))]
        linha(r["nome"], r["valor"], livres, r["dia"])
    for x in p["previstos"]:
        if x["tipo"] == "saida":
            achado = next((l for l in reais if id(l) not in usados and abs(float(l["valor"]) - x["valor"]) < 0.01), None)
            linha(x["nome"], x["valor"], [achado] if achado else [], x["dia"])
    from contas_pagar import mesmo_nome
    from importador import normalizar
    for c in contas:  # cadastradas em Contas a pagar que o extrato sozinho não previa
        if any(mesmo_nome(c["nome"], x["nome"]) for x in linhas):
            continue
        livres = [l for l in reais if id(l) not in usados]
        pago = c.get("lanc")
        achado = next((l for l in livres if pago and [str(_data(l)), normalizar(l["descricao"]),
                                                      round(float(l["valor"]), 2)] == pago), None) \
            or next((l for l in livres if abs(float(l["valor"]) - c["valor"]) < 0.01
                     or mesmo_nome(c["nome"], l["descricao"])), None)
        linha(c["nome"], c["valor"], [achado] if achado else [], c["dia"])
    guardado = {r["chave"] for r in p["recorrentes"] if r["grupo"] == "poupanca"}
    fora = sorted((l for l in reais if id(l) not in usados and _chave(l) not in guardado
                   and l.get("categoria") not in CATEGORIAS_POUPANCA), key=lambda l: -float(l["valor"]))
    resto = round(sum(float(l["valor"]) for l in fora), 2)
    total_previsto = round(sum(x["previsto"] for x in linhas) + p["dia_a_dia"], 2)
    falta = sum(x["previsto"] for x in linhas if x["situacao"] == "ainda não veio") + max(p["dia_a_dia"] - resto, 0)
    return {"linhas": linhas, "fora": fora, "resto": resto, "dia_a_dia": p["dia_a_dia"], "parcial": corrente,
            "falta": round(falta, 2),
            "previsto": total_previsto, "real": round(sum(x["real"] for x in linhas) + resto, 2)}


def ajustar_esperados(esperados, ajustes, falta=None):
    """O que está fora da lista do que falta (desmarcado, "pode acontecer" sem marcar, parou de vir) ou foi
    corrigido nela vale também no calendário."""
    ajustes = ajustes or {}
    tirados, valores = set(ajustes.get("tirados", ())), ajustes.get("valores", {})
    itens = {i["chave"]: i for i in (falta or {}).get("itens", [])}
    juntas = {i["conta"]: i for i in itens.values() if i["chave"].endswith("|g")}
    out, postas = [], set()
    for e in esperados:
        chave = e.get("chave_falta")
        conta = (chave or "").rpartition("|")[0]
        junta = juntas.get(conta) if e.get("tipo") == "saida" else None
        if junta:  # várias vezes no mês: vale a linha da lista, uma vez só
            if junta["marcado"] and conta not in postas:
                out.append({**e, "valor": junta["valor"], "chave_falta": junta["chave"]})
                postas.add(conta)
            continue
        item = itens.get(chave) if e.get("tipo") == "saida" else None
        if item and not item["marcado"] or not item and chave in tirados:
            continue
        out.append({**e, "valor": valores[chave]} if chave in valores else e)
    return out


def esperados_do_mes(lancamentos, ano, mes, hoje, categorias_fixas=FIXAS_PADRAO, n=MESES_BASE, mudancas=()):
    """No mês de hoje: o que costuma entrar ou sair todo mês (pelos `n` meses anteriores) e ainda não veio.
    Só os que costumam cair depois de hoje (o que era para ter vindo e não veio pode ter mudado de nome
    ou não vir mais). Cada um cai no dia de costume e conta no saldo previsto. Ex.: o PIX que a pessoa faz
    todo fim de mês."""
    if (ano, mes) != (hoje.year, hoje.month):
        return []
    n_dias = calendar.monthrange(ano, mes)[1]
    if hoje.day >= n_dias:
        return []
    p = projecao(lancamentos, ano, mes, hoje, categorias_fixas, n=n, mudancas=mudancas)
    if not p:
        return []
    feitos = {}
    for l, extra in zip(lancamentos, _rotina(lancamentos)):
        if (_data(l).year, _data(l).month) == (ano, mes) and not l.get("interna") and extra is not False:
            k = (l["tipo"], _chave(l))
            feitos[k] = feitos.get(k, 0) + 1
    out, vistos = [], {}
    for r in p["recorrentes"]:  # já vêm em ordem de dia
        k = (r["tipo"], r.get("chave"))
        vistos[k] = vistos.get(k, 0) + 1
        if vistos[k] <= feitos.get(k, 0):
            continue  # esta vez já aconteceu
        if r["dia"] <= hoje.day:
            continue
        dia = r["dia"]
        out.append({"chave_falta": f"{r.get('chave')}|{r['dia_meio']}", "quando": r["quando"],
                    "data": date(ano, mes, dia), "descricao": r["nome"], "valor": r["valor"], "tipo": r["tipo"],
                    "categoria": r["categoria"], "grupo": r["grupo"], "dia_costume": r["dia"]})
    return out


def separar_itens(itens):
    """(lançamentos de verdade, previstos pela pessoa, contas que costumam se repetir). Só o lançamento de
    verdade tem "id" sem ser previsto; o que a projeção repete não tem, e não dá para editar nem excluir."""
    previstos = [i for i in itens if i.get("previsto")]
    reais = [i for i in itens if not i.get("previsto") and not i.get("esperado") and i.get("id") is not None]
    return reais, previstos, [i for i in itens if i not in previstos and i not in reais]


def _mexe_no_saldo(l):
    """Transferência entre as próprias contas não muda o total; aplicar e resgatar muda o que está na conta."""
    return not l.get("interna") or l.get("categoria") in ("Aplicação", "Resgate")


def dias_do_mes(lancamentos, ano, mes, contas=(), hoje=None, previstos=(), esperados=()):
    """Cada dia do mês com o que entrou, o que saiu e o saldo no fim do dia.

    modo "conta": saldo de verdade das contas com saldo informado (só os lançamentos delas mexem no saldo).
    modo "sobra": sem saldo conhecido, começa com o saldo final do mês anterior (tudo o que entrou menos
    tudo o que saiu antes do mês) e soma as entradas e saídas de cada dia.
    Dias depois de `hoje` ainda não aconteceram: mostram o saldo previsto ("projetado"), que é o saldo de hoje
    mais as entradas e saídas previstas que a pessoa colocou daqui para a frente."""
    n = calendar.monthrange(ano, mes)[1]
    inicio = date(ano, mes, 1)
    saldo, usadas = saldo_no_dia(contas, lancamentos, inicio - timedelta(days=1))
    modo = "conta" if saldo is not None else "sobra"
    if saldo is None:
        # sem saldo do banco: começa com o que sobrou de todos os meses anteriores (saldo final do mês passado)
        saldo = round(sum(_sinal(l) for l in lancamentos if _data(l) < inicio and _mexe_no_saldo(l)), 2)
    saldo_inicio = saldo
    do_mes = sorted((l for l in lancamentos if _data(l).year == ano and _data(l).month == mes),
                    key=lambda l: (_data(l), l.get("id") or 0))
    por_dia = {}
    for l in do_mes:
        por_dia.setdefault(_data(l).day, []).append(l)
    # previstos só contam nos dias que ainda não chegaram (depois disso vale o lançamento de verdade)
    prev_dia = {}
    contas_do_mes = [p for p in previstos if p.get("conta_pagar")]
    esperados = sem_repetidas(esperados, contas_do_mes, "descricao")[0]
    anotados_mes = [p for p in previstos if (_data(p).year, _data(p).month) == (ano, mes)
                    and (hoje is None or _data(p) > hoje)]
    esperados = sem_anotadas(esperados, anotados_mes, lambda r: _data(r).day)[0]
    # anotado que já foi lançado (o que ainda não passou de hoje) não conta de novo num dia que vem
    feitos_ = ja_lancados([l for l in lancamentos if hoje is None or _data(l) <= hoje], previstos, ano, mes)
    a_contar = [p for n, p in enumerate(previstos) if not p.get("paga") and n not in feitos_]
    for p in a_contar + [dict(e, esperado=True) for e in esperados]:
        d = _data(p)
        pago_em = p.get("paga_em")  # pago e ainda fora do extrato: aparece no dia em que a pessoa pagou
        if pago_em and hoje and pago_em <= hoje and (pago_em.year, pago_em.month) == (ano, mes):
            prev_dia.setdefault(pago_em.day, []).append(p)
        elif d.year == ano and d.month == mes and (hoje is None or d > hoje or p.get("falta_extrato") and d >= hoje):
            prev_dia.setdefault(d.day, []).append(p)
    dias, menor = [], None
    tot_ent = tot_sai = 0.0
    for d in range(1, n + 1):
        dia = date(ano, mes, d)
        ls = por_dia.get(d, [])
        # o que é entre as próprias contas não é entrada nem gasto de verdade
        entradas = sum(float(l["valor"]) for l in ls if l["tipo"] == "entrada" and not l.get("interna"))
        saidas = sum(float(l["valor"]) for l in ls if l["tipo"] == "saida" and not l.get("interna"))
        tot_ent += entradas
        tot_sai += saidas
        if modo == "conta":
            saldo += sum(_sinal(l) for l in ls if l.get("conta_id") in usadas)
        else:
            saldo += sum(_sinal(l) for l in ls if _mexe_no_saldo(l))
        ps = prev_dia.get(d, [])
        pe = sum(float(p["valor"]) for p in ps if p["tipo"] == "entrada")
        psai = sum(float(p["valor"]) for p in ps if p["tipo"] == "saida")
        saldo += pe - psai
        futuro = hoje is not None and dia > hoje
        projetado = futuro
        s = round(saldo, 2)
        if menor is None or s < menor[1]:
            menor = (dia, s)
        # marcas do quadrinho: o que está atrasado (no dia de hoje) e o que foi pago e o extrato não trouxe
        atrasadas = [{"nome": p["descricao"], "valor": p["valor"], "desde": p["atrasada_desde"], "id": p["id"],
                      "conta_pagar": True}
                     for p in contas_do_mes if dia == hoje and p.get("atrasada_desde") and not p.get("paga")
                     and not p.get("falta_extrato")]
        pagas = [{"nome": p["descricao"], "valor": p["valor"]} for p in contas_do_mes if p.get("paga_em") == dia]
        dias.append({"atrasadas": atrasadas, "pagas": pagas,
                     "dia": dia, "entradas": round(entradas + pe, 2), "saidas": round(saidas + psai, 2),
                     "itens": [_item(l) for l in ls] + [_item_previsto(p) for p in ps], "saldo": s,
                     "projetado": projetado})
    feitos = [x["saldo"] for x in dias if x["saldo"] is not None and not x["projetado"]]
    fim = feitos[-1] if feitos else round(saldo_inicio, 2)
    return {"dias": dias, "modo": modo, "saldo_inicio": round(saldo_inicio, 2),
            "saldo_fim": fim, "menor": menor,
            "saldo_previsto_fim": round(saldo, 2),
            "entradas": round(tot_ent, 2), "saidas": round(tot_sai, 2)}


APLICAR = ("Aplicação", "Resgate")


def saldo_do_mes(lancamentos, ano, mes, contas=()):
    """De onde o mês partiu e onde chegou: veio + entrou − saiu − aplicado + resgatado + outros = saldo.
    Com o saldo do banco é o saldo das contas; sem ele, o que sobrou de tudo o que está lançado. "outros" é o
    que mexeu nos totais mas não nas contas (dinheiro vivo) ou só nas contas (transferência entre elas)."""
    inicio = date(ano, mes, 1)
    fim = date(ano, mes, calendar.monthrange(ano, mes)[1])
    veio, _ = saldo_no_dia(contas, lancamentos, inicio - timedelta(days=1))
    modo = "conta" if veio is not None else "sobra"
    if modo == "conta":
        saldo = saldo_no_dia(contas, lancamentos, fim)[0]
    else:
        veio = sum(_sinal(l) for l in lancamentos if _data(l) < inicio and _mexe_no_saldo(l))
        saldo = sum(_sinal(l) for l in lancamentos if _data(l) <= fim and _mexe_no_saldo(l))
    do_mes = [l for l in lancamentos if inicio <= _data(l) <= fim]

    def soma(serve):
        return round(sum(float(l["valor"]) for l in do_mes if serve(l)), 2)

    comum = lambda l: not l.get("interna") and l.get("categoria") not in APLICAR
    r = {"modo": modo, "veio": round(veio, 2), "saldo": round(saldo, 2),
         "entrou": soma(lambda l: l["tipo"] == "entrada" and comum(l)),
         "saiu": soma(lambda l: l["tipo"] == "saida" and comum(l)),
         "aplicado": soma(lambda l: l.get("categoria") == "Aplicação"),
         "resgatado": soma(lambda l: l.get("categoria") == "Resgate")}
    r["outros"] = round(r["saldo"] - (r["veio"] + r["entrou"] - r["saiu"] - r["aplicado"] + r["resgatado"]), 2) + 0.0
    return r


def guardado(lancamentos, ano, mes):
    """Total investido (aplicações menos resgates) e na poupança, somando todos os meses até (ano, mes)."""
    fim = date(ano, mes, calendar.monthrange(ano, mes)[1])
    investido = poupanca = 0.0
    for l in lancamentos:
        if _data(l) > fim:
            continue
        if l.get("categoria") in APLICAR:
            investido -= _sinal(l)
        elif l.get("categoria") in CATEGORIAS_POUPANCA:
            poupanca -= _sinal(l)
    if investido < 0:  # resgatou mais do que aplicou: o resto saiu da poupança
        poupanca, investido = max(0.0, poupanca + investido), 0.0
    return {"investido": round(investido, 2), "poupanca": round(poupanca, 2),
            "total": round(investido + poupanca, 2)}


def meses_base(ano, mes, hoje, n=MESES_BASE):
    """Os n meses antes de (ano, mes) usados na projeção, pulando o mês de hoje e os seguintes
    (mês pela metade puxaria a média para baixo). Do mais antigo ao mais recente."""
    out = []
    for a, m in _meses_antes(ano, mes, n + 24):
        if (a, m) < (hoje.year, hoje.month):
            out.append((a, m))
        if len(out) == n:
            break
    return sorted(out)


def _mais_comum(cats):
    """A categoria mais frequente; no empate, a que apareceu primeiro (sempre a mesma, como no app novo)."""
    return Counter(cats).most_common(1)[0][0]


def _grupo_saida(categoria, estavel, categorias_fixas):
    if categoria in CATEGORIAS_POUPANCA:
        return "poupanca"
    if categoria in categorias_fixas:
        return "fixa"
    if categoria in VARIAVEIS_SEMPRE or categoria == CARTAO:
        return "variavel"
    return "fixa" if estavel else "variavel"


def _chave(l):
    """Como a projeção reconhece a mesma conta em meses diferentes. Salário é um só: o banco escreve
    o empregador de jeitos diferentes, e às vezes só "Remuneração/Salário"."""
    chave = _chave_recorrente(l["descricao"], l.get("pessoa") or "")
    if l["tipo"] == "entrada" and l.get("categoria") == "Salário":
        return "SALARIO"  # o época do mês separa; o nome no extrato muda de um mês para outro
    return chave


def _marcas_por_valor(itens):
    """A frequência de cada entrada: a que a pessoa marcou ou, sem marca, a da marcada de valor parecido."""
    marcadas = [(float(l["valor"]), l["fixa"]) for l in itens if l.get("fixa") in (0, 1)]
    saida = []
    for l in itens:
        marca, valor = l.get("fixa"), float(l["valor"])
        if marca is None and marcadas:
            v, m = min(marcadas, key=lambda x: abs(x[0] - valor))
            marca = m if abs(valor - v) <= v * FOLGA_VALOR else None
        saida.append(marca)
    return saida


def _por_epoca_do_mes(itens, folga=6):
    """Separa o que entra mais de uma vez por mês em épocas diferentes (ex.: salário no começo e no meio do
    mês). Cada grupo tem os dias próximos entre si."""
    meses = [(_data(l).year, _data(l).month) for l in itens]
    if len(meses) == len(set(meses)):
        return [itens]
    grupos = []
    for l in sorted(itens, key=lambda l: _data(l).day):
        if grupos and _data(l).day - _data(grupos[-1][-1]).day <= folga:
            grupos[-1].append(l)
        else:
            grupos.append([l])
    return grupos


def _rotina(lancamentos):
    """True (conta do mês), False (pedido extra) ou None para cada saída (insights.separar_rotina)."""
    return separar_rotina([(_chave(l) if l["tipo"] == "saida" else None, _data(l), float(l["valor"]), l.get("fixa"))
                           for l in lancamentos])


MESES_DO_13 = (11, 12)


def _sem_13(por_mes):
    """Os meses que valem para o salário: novembro ou dezembro bem acima dos outros tem o 13º junto."""
    somas = {m: sum(float(l["valor"]) for l in v) for m, v in por_mes.items()}
    outros = [somas[m] for m in sorted(somas) if m[1] not in MESES_DO_13]
    if not outros:
        return sorted(somas)
    teto = statistics.median(outros[-3:]) * 1.2
    # um aumento vale para os dois meses e os seguintes; o 13º só aparece em novembro e dezembro
    return [m for m in sorted(somas) if m[1] not in MESES_DO_13 or somas[m] <= teto]


def parcelas_do_mes(faturas, itens_fatura, ano, mes):
    """(quanto de parcelas já terminou até (ano, mes), quanto de parcelas ainda cai nele), pela última fatura de
    cada cartão. None se não há parcela conhecida."""
    ultimas = {}
    for f in faturas:
        chave = (f["banco"], f["cartao"])
        if chave not in ultimas or str(f["vencimento"]) > str(ultimas[chave]["vencimento"]):
            ultimas[chave] = f
    vence = {f["id"]: str(f["vencimento"]) for f in ultimas.values()}
    antes = restam = 0.0
    for i in itens_fatura:
        lida = ler_parcela(i.get("parcela"))
        if i["fatura_id"] not in vence or not lida:
            continue
        n, total = lida
        k = (ano - int(vence[i["fatura_id"]][:4])) * 12 + mes - int(vence[i["fatura_id"]][5:7])
        if k <= 0:
            continue
        antes += float(i["valor"])
        if n + k <= total:
            restam += float(i["valor"])
    return (round(antes - restam, 2), round(restam, 2)) if antes else None


def _tirar_parcelas(recorrentes, parcelas):
    """O pagamento do cartão de costume traz parcelas que já terminaram: tira, sem ficar abaixo das que faltam."""
    cartao = [r for r in recorrentes if r["tipo"] == "saida" and r["categoria"] == "Cartão de crédito"]
    if not parcelas or not cartao:
        return recorrentes
    queda, restam = parcelas
    total = sum(r["valor"] for r in cartao)
    tirar = total - max(total - queda, restam)  # negativo: as parcelas já certas passam do costume
    novos = {}
    for r in sorted(cartao, key=lambda r: -r["valor"]):
        parte = min(tirar, r["valor"])
        tirar -= parte
        novos[id(r)] = round(r["valor"] - parte, 2)
    return [{**r, "valor": novos[id(r)]} if id(r) in novos else r for r in recorrentes
            if novos.get(id(r), 1) > 0]


def projecao(lancamentos, ano, mes, hoje, categorias_fixas=FIXAS_PADRAO, saldo_inicio=0.0, n=MESES_BASE, previstos=(),
             so_recentes=False, mudancas=(), parcelas=None, faturas=()):
    """Projeção de (ano, mes) pelos `n` meses anteriores completos.

    - O que se repete (mesmo nome em pelo menos 2 dos meses, uma vez por mês) cai no dia de costume,
      pelo valor mediano. Saída marcada como "fixa" (categoria fixa ou mesmo valor todo mês),
      "variavel" (se repete mas o valor muda, como a fatura do cartão) ou "poupanca".
    - O total de gastos é o do mês do meio (mediana) entre os meses de base; o que passa das contas previstas
      é o "dia a dia", espalhado igual pelos dias. Com menos de 3 meses, vale a média dos gastos soltos, sem
      compra bem maior que o normal (vem em "grandes").
    - Entradas que não se repetem ficam de fora (não dá para contar com elas).
    - O que a pessoa pôs no calendário para o mês (previstos) entra no dia escolhido, grupo "previsto".
    - so_recentes: despesa só entra se veio nos 2 últimos meses (vale o mês corrente junto com o anterior);
      as outras que se repetiam vêm em "sugestoes", fora dos totais.
    - faturas (faturas_previstas): a que vence no mês entra no vencimento, no lugar do pagamento de costume.
    Devolve None se não há nenhum lançamento nos meses de base."""
    base = meses_base(ano, mes, hoje, n)
    ls = [l for l in lancamentos if (_data(l).year, _data(l).month) in base and not l.get("interna")
          and l.get("fixa") != EXCECAO]
    com_dados = sorted({(_data(l).year, _data(l).month) for l in ls})
    if not com_dados:
        return None
    n_meses = len(com_dados)
    n_dias = calendar.monthrange(ano, mes)[1]

    grupos = {}
    for l in ls:
        chave = _chave(l)
        grupos.setdefault((l["tipo"], chave), []).append(l)

    def conta_prevista(tipo, por_mes):
        """Uma conta prevista a partir do mesmo lançamento em cada mês ({(ano, mes): [lançamentos]})."""
        itens = [l for v in por_mes.values() for l in v]
        somas = [sum(float(l["valor"]) for l in v) for v in por_mes.values()]
        valor = statistics.median(somas)
        if tipo == "entrada" and all(l.get("categoria") == "Salário" for l in itens):
            # salário muda com aumento: valem os 3 meses mais recentes
            valor = statistics.median(sum(float(l["valor"]) for l in por_mes[m])
                                      for m in _sem_13(por_mes)[-3:])
        estavel = all(abs(s - valor) <= valor * ESTAVEL for s in somas)
        dia_meio = min(n_dias, max(1, round(statistics.median(_data(l).day for l in itens))))
        # uma data por mês (a primeira): dia fixo, dia útil ou dia da semana
        dia, quando = dia_costume([min(_data(l) for l in v) for v in por_mes.values()], ano, mes)
        cats = [l.get("categoria", "") for l in itens]
        categoria = _mais_comum(cats)
        ultimo = max(itens, key=_data)
        nome = f"PIX para {ultimo['pessoa']}" if tipo == "saida" and ultimo.get("pessoa") else \
            (f"PIX de {ultimo['pessoa']}" if ultimo.get("pessoa") else nome_exibicao(ultimo["descricao"]))
        return {"dia": dia, "dia_meio": dia_meio, "quando": quando, "nome": nome, "categoria": categoria, "valor": round(valor, 2), "tipo": tipo,
                "chave": _chave(ultimo),
                "grupo": "entrada" if tipo == "entrada" else _grupo_saida(categoria, estavel, categorias_fixas),
                "estavel": estavel, "meses": len(por_mes), "de_meses": n_meses,
                "minimo": round(min(somas), 2), "maximo": round(max(somas), 2)}

    recorrentes, soltas_saida, soltas_entrada, sugestoes = [], [], [], []
    ultimos = com_dados[-2:]
    agora = {_chave(l) for l in lancamentos if (_data(l).year, _data(l).month) == (hoje.year, hoje.month)
             and l["tipo"] == "saida" and not l.get("interna")}
    rotina = dict(zip(map(id, ls), _rotina(ls)))
    salario_em_outros_meses = any(l["tipo"] == "entrada" and l.get("categoria") == "Salário"
                                  and _data(l).month not in MESES_DO_13 for l in ls)
    separados = []
    for (tipo, chave), todos in grupos.items():
        if tipo == "entrada":
            # "dia a dia" numa entrada: não dá para contar com ela (nem com as de valor parecido da mesma origem)
            marcas = _marcas_por_valor(todos)
            soltas_entrada += [l for l, marca in zip(todos, marcas) if marca == 0]
            resto = [l for l, marca in zip(todos, marcas) if marca != 0]
            for parte in _por_epoca_do_mes(resto) if resto else []:
                separados.append((tipo, chave, parte, False))
            continue
        do_mes = [l for l in todos if rotina[id(l)] is True]  # a compra de todo mês
        soltas_saida += [l for l in todos if rotina[id(l)] is False]  # pedidos extras: dia a dia
        sem_opiniao = [l for l in todos if rotina[id(l)] is None]
        if do_mes:
            separados.append((tipo, chave, do_mes, True))
        if sem_opiniao:
            separados.append((tipo, chave, sem_opiniao, False))
    for tipo, chave, itens, do_mes in separados:
        por_mes = {}
        for l in itens:
            por_mes.setdefault((_data(l).year, _data(l).month), []).append(l)
        contagens = [len(v) for v in por_mes.values()]
        cats = [l.get("categoria", "") for l in itens]
        partes = 1
        if statistics.median(contagens) > 1.5:
            # mesmo número de vezes todo mês (ex.: adiantamento e salário) = uma conta para cada vez
            if len(set(contagens)) == 1 and contagens[0] <= 3 and \
                    (tipo == "entrada" or _mais_comum(cats) not in VARIAVEIS_SEMPRE):
                partes = contagens[0]
            else:
                partes = 0
        marcada = (do_mes or tipo == "entrada") and any(l.get("fixa") == 1 for l in itens)  # a pessoa disse que é fixa: um mês basta
        # entrada que não é salário só conta se vem quase sempre (PIX de alguém 2 vezes em 6 meses não é certo)
        minimo = 3 if tipo == "entrada" and n_meses >= 5 and any(c != "Salário" for c in cats) else 2
        if tipo == "entrada" and salario_em_outros_meses and set(cats) == {"Salário"} \
                and all(m in MESES_DO_13 for _, m in por_mes):
            partes = 0  # parcela do 13º, paga num dia só dela: não vem nos outros meses
        if not chave or (len(por_mes) < minimo and not marcada) or not partes:
            (soltas_entrada if tipo == "entrada" else soltas_saida).extend(itens)
            continue
        for i in range(partes):
            conta = conta_prevista(tipo, {m: [sorted(v, key=_data)[i]] if partes > 1 else v
                                          for m, v in por_mes.items()})
            if do_mes:
                conta["grupo"] = "fixa"
            veio = ultimos[-1] in por_mes and (marcada or ultimos[0] in por_mes or chave in agora)
            if so_recentes and tipo == "saida" and len(ultimos) == 2 and not veio:
                sugestoes.append(conta)
            else:
                recorrentes.append(conta)
    # marcada como "todo mês" agora, no mês que ainda não fechou: já vale para os próximos meses
    if (ano, mes) > (hoje.year, hoje.month):
        tem = {(r["tipo"], r["chave"]) for r in recorrentes + sugestoes}
        novas = {}
        for l in lancamentos:
            chave = (l["tipo"], _chave(l))
            if l.get("fixa") == 1 and not l.get("interna") and chave not in tem \
                    and (_data(l).year, _data(l).month) == (hoje.year, hoje.month):
                novas.setdefault(chave, []).append(l)
        for (tipo, _), itens in novas.items():
            conta = conta_prevista(tipo, {(hoje.year, hoje.month): itens})
            if tipo == "saida":
                conta["grupo"] = "fixa"
            recorrentes.append(conta)
    recorrentes, tiradas = _aplicar_mudancas(recorrentes + _novos(mudancas, ano, mes), mudancas, ano, mes)
    sugestoes, tiradas_sug = _aplicar_mudancas(sugestoes, mudancas, ano, mes)
    recorrentes.sort(key=lambda r: (r["dia"], r["tipo"] != "entrada", -r["valor"]))

    do_mes_contas = [p for p in previstos
                     if p.get("conta_pagar") and (_data(p).year, _data(p).month) == (ano, mes)]
    recorrentes, repetidas = sem_repetidas(recorrentes, do_mes_contas)
    sugestoes, repetidas_sug = sem_repetidas(sugestoes, do_mes_contas)
    anotados_mes = [p for p in previstos if (_data(p).year, _data(p).month) == (ano, mes) and not p.get("paga")]
    recorrentes, anotadas, juntadas = sem_anotadas(recorrentes, anotados_mes)
    recorrentes, pagas_na_fatura, do_cartao = trocar_por_faturas(recorrentes, anotados_mes, faturas, ano, mes)
    ja_contadas = sum(r["valor"] for r in repetidas + repetidas_sug + tiradas + tiradas_sug + anotadas + pagas_na_fatura
                      if r["tipo"] == "saida")

    # compra grande que não se repete (um conserto, uma entrada de algo) não é "dia a dia": fica de fora
    valores = [float(l["valor"]) for l in soltas_saida]
    corte = max(500.0, 4 * statistics.median(valores)) if valores else 0.0
    grandes = sorted((l for l in soltas_saida if float(l["valor"]) > corte), key=lambda l: -float(l["valor"]))
    soltas_saida = [l for l in soltas_saida if float(l["valor"]) <= corte]
    dia_a_dia = sum(float(l["valor"]) for l in soltas_saida) / n_meses
    por_cat = {}
    for l in soltas_saida:
        por_cat[l.get("categoria", "")] = por_cat.get(l.get("categoria", ""), 0.0) + float(l["valor"]) / n_meses
    if n_meses >= 3:
        # o total de um mês típico prevê melhor que a soma item a item: o dia a dia é o que falta para chegar nele
        tipico = statistics.median(sum(float(l["valor"]) for l in ls
                                       if l["tipo"] == "saida" and (_data(l).year, _data(l).month) == m)
                                   for m in com_dados)
        # o que virou sugestão não pode voltar pelo dia a dia
        resto = max(0.0, tipico - sum(r["valor"] for r in recorrentes + sugestoes if r["tipo"] == "saida")
                    - ja_contadas)
        escala = resto / dia_a_dia if dia_a_dia else 0.0
        por_cat = {c: v * escala for c, v in por_cat.items()} if dia_a_dia else ({"": resto} if resto else {})
        dia_a_dia = resto
    por_dia_var = dia_a_dia / n_dias
    # depois do "dia a dia": a parcela que terminou não pode voltar como gasto solto
    if not pagas_na_fatura and not do_cartao:  # com a fatura de verdade, as parcelas já estão dentro dela
        recorrentes = _tirar_parcelas(recorrentes, parcelas)
    prev = [{"dia": _data(p).day, "nome": p["descricao"], "categoria": p.get("categoria") or "",
             "valor": round(float(p["valor"]), 2), "tipo": p["tipo"], "grupo": "previsto", "previsto": True,
             "id": p.get("id"),
             **({"conta_pagar": True, "previsto": False, "esperado": True} if p.get("conta_pagar") else {})}
            for p in previstos if _data(p).year == ano and _data(p).month == mes and not p.get("paga")]
    prev += [{"dia": f["vencimento"].day, "nome": f["nome"], "categoria": "Cartão de crédito",
              "valor": round(float(f["valor"]), 2), "tipo": "saida", "grupo": "previsto", "previsto": False,
              "esperado": True, "fatura": True} for f in do_cartao]

    anotados = {p["nome"].casefold() for p in prev}
    sugestoes = sorted((r for r in sugestoes if r["nome"].casefold() not in anotados),
                       key=lambda r: (r["dia"], -r["valor"]))
    saldo, dias, menor, negativo_em = float(saldo_inicio), [], None, None
    for d in range(1, n_dias + 1):
        hoje_itens = [r for r in recorrentes + prev if r["dia"] == d]
        entradas = sum(r["valor"] for r in hoje_itens if r["tipo"] == "entrada")
        saidas = sum(r["valor"] for r in hoje_itens if r["tipo"] == "saida") + por_dia_var
        saldo += entradas - saidas
        dia = date(ano, mes, d)
        if menor is None or saldo < menor[1]:
            menor = (dia, round(saldo, 2))
        if saldo < 0 and negativo_em is None:
            negativo_em = dia
        dias.append({"dia": dia, "entradas": round(entradas, 2), "saidas": round(saidas, 2),
                     "itens": hoje_itens, "variavel_do_dia": round(por_dia_var, 2), "saldo": round(saldo, 2)})

    def soma(grupo):
        return round(sum(r["valor"] for r in recorrentes if r["grupo"] == grupo), 2)

    prev_ent = round(sum(r["valor"] for r in prev if r["tipo"] == "entrada"), 2)
    prev_sai = round(sum(r["valor"] for r in prev if r["tipo"] == "saida"), 2)
    entradas = round(soma("entrada") + prev_ent, 2)
    var_recorrente = soma("variavel")
    return {
        "grandes": [{"data": _data(l), "nome": nome_exibicao(l["descricao"]), "valor": float(l["valor"])}
                    for l in grandes],
        "ano": ano, "mes": mes, "base": com_dados, "dias": dias, "juntadas": juntadas, "recorrentes": recorrentes, "sugestoes": sugestoes,
        "entradas": entradas, "fixas": soma("fixa"), "variaveis_recorrentes": var_recorrente,
        "dia_a_dia": round(dia_a_dia, 2), "variaveis": round(var_recorrente + dia_a_dia, 2),
        "poupanca": soma("poupanca"), "previstos": prev, "previstos_saidas": prev_sai,
        "dia_a_dia_por_categoria": sorted(((c, round(v, 2)) for c, v in por_cat.items()), key=lambda x: -x[1]),
        "outras_entradas_media": round(sum(float(l["valor"]) for l in soltas_entrada) / n_meses, 2),
        "saldo_inicio": round(float(saldo_inicio), 2), "saldo_fim": round(saldo, 2),
        "menor": menor, "negativo_em": negativo_em,
    }


def mes_futuro(lancamentos, ano, mes, hoje, categorias_fixas=FIXAS_PADRAO, previstos=(), faturas=(), mudancas=(),
               parcelas=None):
    """O que se espera de um mês que ainda não chegou: entradas de costume, contas fixas, boletos, o que a pessoa
    anotou e a fatura do cartão. `faturas`: [{nome, vencimento, valor}] já importadas. None se não há nada."""
    p = projecao(lancamentos, ano, mes, hoje, categorias_fixas, previstos=previstos, so_recentes=True,
                 mudancas=mudancas, parcelas=parcelas, faturas=faturas)
    lancados = [l for l in lancamentos if (_data(l).year, _data(l).month) == (ano, mes) and not l.get("interna")]
    ja = {(l["tipo"], _chave(l)) for l in lancados}
    anotados = [x for x in previstos if (_data(x).year, _data(x).month) == (ano, mes) and not x.get("paga")]
    do_mes = [f for f in faturas if (f["vencimento"].year, f["vencimento"].month) == (ano, mes)]
    if p is None and not anotados and not do_mes and not lancados:
        return None
    entradas, contas = [], []

    def por(tipo, dia, nome, valor, categoria, origem, ref=None):
        (entradas if tipo == "entrada" else contas).append(
            {"dia": dia, "nome": nome, "valor": round(float(valor), 2), "categoria": categoria, "origem": origem,
             "tipo": tipo, "ref": ref})  # ref: o que dá para editar (fatura e lançado não)

    for r in (p or {}).get("recorrentes", []):
        if (r["tipo"], r["chave"]) in ja:
            continue
        por(r["tipo"], r["dia"], r["nome"], r["valor"], r["categoria"], "todo mês",
            {"tipo": r["tipo"], "chave": r["chave"], "dia_meio": r["dia_meio"]})
    for x in anotados:
        por(x["tipo"], _data(x).day, x["descricao"], x["valor"], x.get("categoria") or "",
            "boleto" if x.get("conta_pagar") else "anotado",
            {"conta": x["id"].split(":")[1]} if x.get("conta_pagar") else {"previsto": x.get("id")})
    for l in lancados:  # já está no app com data desse mês
        por(l["tipo"], _data(l).day, nome_exibicao(l["descricao"]), l["valor"], l.get("categoria") or "", "lançado")
    for f in trocar_por_faturas([], anotados, do_mes, ano, mes)[2]:
        por("saida", f["vencimento"].day, f["nome"], f["valor"], "Cartão de crédito", "fatura")
    ordem = lambda x: (x["dia"], -x["valor"])
    entradas.sort(key=ordem)
    contas.sort(key=ordem)
    total_e = round(sum(x["valor"] for x in entradas), 2)
    total_c = round(sum(x["valor"] for x in contas), 2)
    return {"juntadas": (p or {}).get("juntadas", []), "entradas": entradas, "contas": contas, "total_entradas": total_e, "total_contas": total_c,
            "sobra": round(total_e - total_c, 2), "dia_a_dia": (p or {}).get("dia_a_dia", 0.0),
            "base": (p or {}).get("base", [])}


# ---------------- Desenho da grade (HTML) ----------------
SEMANA = ("Dom", "Seg", "Ter", "Qua", "Qui", "Sex", "Sáb")


def _curto(v):
    """1234 -> '1,2 mil'; 85,4 -> '85'."""
    sinal = "−" if v < 0 else ""
    v = abs(v)
    if v >= 1000:
        return f"{sinal}{v / 1000:.1f} mil".replace(".", ",")
    if v < 10 and round(v) != v:  # centavos: "+0,03" em vez de "+0"
        return f"{sinal}{v:.2f}".replace(".", ",")
    return f"{sinal}{v:.0f}"


def html_grade(dias, hoje=None, escolhido=None, projetado=False):
    """Grade do mês (domingo a sábado), com legenda. Cada dia: ▲ o que entrou (verde), ▼ o que saiu
    (vermelho) e o quadro "saldo" (quanto fica no fim do dia; vermelho só quando fica negativo).
    Na projeção, a média do dia a dia não aparece em cada quadrinho (está descontada no saldo)."""
    if not dias:
        return ""
    primeiro = dias[0]["dia"]
    vazio_antes = (primeiro.weekday() + 1) % 7  # domingo = 0
    celulas = ['<div class="cal-vazio"></div>'] * vazio_antes
    for x in dias:
        d = x["dia"]
        classes = ["cal-dia"]
        if hoje and d == hoje:
            classes.append("cal-hoje")
        if escolhido and d == escolhido:
            classes.append("cal-escolhido")
        if projetado or x.get("projetado"):
            classes.append("cal-proj")
        linhas = [f'<div class="cal-num">{d.day}</div>']
        if x.get("atrasadas"):
            n = len(x["atrasadas"])
            linhas.append(f'<div class="cal-atr">⚠ {n} atrasada{"s" if n > 1 else ""}</div>')
        if x.get("pagas"):
            n = len(x["pagas"])
            linhas.append(f'<div class="cal-paga">✓ {n} paga{"s" if n > 1 else ""}</div>')
        if x["entradas"]:
            linhas.append(f'<div class="cal-ent">▲ {_curto(x["entradas"])}</div>')
        saidas = x["saidas"] - x.get("variavel_do_dia", 0)
        if saidas >= 0.5:
            linhas.append(f'<div class="cal-sai">▼ {_curto(saidas)}</div>')
        if x["saldo"] is not None:
            cor = "cal-pos" if x["saldo"] >= 0 else "cal-neg"
            linhas.append(f'<div class="cal-saldo {cor}"><small>saldo</small><b>{_curto(x["saldo"])}</b></div>')
        celulas.append(f'<div class="{" ".join(classes)}" data-dia="{d.isoformat()}" title="Ver {d:%d/%m}">'
                       f'{"".join(linhas)}</div>')
    cab = "".join(f'<div class="cal-sem">{s}</div>' for s in SEMANA)
    legenda = '<div class="cal-legenda"><span class="cal-ent">▲ entrou</span><span class="cal-sai">▼ saiu</span>'
    if any(x["saldo"] is not None for x in dias):
        legenda += ('<span><span class="cal-amostra cal-pos">saldo</span> quanto fica no fim do dia</span>'
                    '<span><span class="cal-amostra cal-neg">saldo</span> ficou negativo</span>')
    if any(x.get("atrasadas") for x in dias):
        legenda += '<span class="cal-atr">⚠ atrasada</span>'
    if any(x.get("pagas") for x in dias):
        legenda += '<span class="cal-paga">✓ paga, falta no extrato</span>'
    legenda += "</div>"
    return f"""<style>
.cal-atr {{background:#e5534b; color:#fff; border-radius:5px; padding:0 5px; font-weight:700; font-size:.85em;}}
.cal-paga {{color:#00a383; font-weight:700; font-size:.85em;}}
.cal-legenda {{display:flex; flex-wrap:wrap; gap:6px 18px; font-size:1rem; margin-bottom:8px;}}
.cal-amostra {{border-radius:5px; padding:1px 8px; font-weight:700;}}
.cal-grade {{display:grid; grid-template-columns:repeat(7, minmax(0, 1fr)); gap:5px; font-size:1.05rem;}}
.cal-sem {{text-align:center; font-weight:600; opacity:.7; padding:2px 0;}}
.cal-dia {{border:1px solid rgba(128,128,128,.35); border-radius:8px; padding:5px 7px; min-height:118px;
  display:flex; flex-direction:column; gap:2px; line-height:1.3; cursor:pointer; white-space:nowrap; overflow:hidden;}}
.cal-dia:hover {{background:rgba(37,125,224,.08);}}
.cal-proj {{border-style:dashed;}}
.cal-hoje {{border:2px solid #257de0;}}
.cal-escolhido {{box-shadow:0 0 0 2px #f47230;}}
.cal-num {{font-weight:700; opacity:.75;}}
.cal-ent {{color:#00a383; font-weight:700;}}
.cal-sai {{color:#e5534b; font-weight:700;}}
.cal-saldo {{margin-top:auto; border-radius:6px; padding:2px 6px; display:flex; justify-content:space-between;
  align-items:baseline; flex-wrap:wrap;}}
.cal-saldo small {{opacity:.7; font-size:.75em;}}
.cal-pos {{background:rgba(128,128,128,.18);}}
.cal-neg {{background:rgba(229,83,75,.25); color:#e5534b;}}
@media (max-width: 900px) {{
  .cal-saldo small {{display:none;}}
  .cal-saldo {{justify-content:center; padding:1px 2px;}}
}}
@media (max-width: 640px) {{
  .cal-legenda {{font-size:.8rem;}}
  .cal-grade {{gap:2px; font-size:0.66rem;}}
  .cal-dia {{min-height:68px; padding:2px 1px; text-align:center;}}
}}
</style>{legenda}<div class="cal-grade">{cab}{"".join(celulas)}</div>"""


def vai_faltar(cal):
    """(primeiro dia negativo, pior dia, quanto) daqui para a frente, ou None. Só com o saldo do banco."""
    if cal["modo"] != "conta":
        return None
    ruins = [d for d in cal["dias"] if d["projetado"] and d["saldo"] < 0]
    if not ruins:
        return None
    pior = min(ruins, key=lambda d: d["saldo"])
    return ruins[0]["dia"], pior["dia"], pior["saldo"]
