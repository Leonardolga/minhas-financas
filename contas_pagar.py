"""Contas a pagar: o que vence, o que já foi pago e o que o extrato mostra que foi pago.

Fica tudo na tabela config, uma linha por coisa, e assim viaja na sincronização sem mudar o banco:
  pagar_<id>            a conta (nome, valor, primeiro vencimento, quantas vezes)
  pago_<id>_<AAAA-MM>   o pagamento de um mês
  pagnao_<id>_...       "esse lançamento do extrato não é essa conta"
  pagmes_<id>_<AAAA-MM>   mudança só daquele mês (valor, dia, nome ou fora)
  pagdaqui_<id>_<AAAA-MM> mudança daquele mês em diante
  prevmud_<id>            mudança no que "costuma vir" nos meses futuros
O programa do app novo faz o mesmo em lib/contas_pagar.dart."""
import calendar
import json
import uuid
from collections import Counter
from datetime import date, timedelta

from importador import normalizar

PERTO_DIAS = 7  # "vence em N dias" e os avisos
ANTES, DEPOIS = 10, 30  # em volta do vencimento, onde procurar o pagamento no extrato
ATRASO_MAXIMO = 12  # meses para trás em que uma conta não paga continua aparecendo


def _ler(b, padrao):
    with b._conexao() as con:
        return {r[0]: json.loads(r[1]) for r in con.execute(
            "SELECT chave, valor FROM config WHERE chave GLOB ?", (padrao,))}


def _gravar(b, chave, valor):
    b.definir_config(chave, json.dumps(valor, ensure_ascii=False, sort_keys=True))


def _apagar(b, padrao):
    with b._conexao() as con:
        con.execute("DELETE FROM config WHERE chave GLOB ?", (padrao,))


# ---------- as contas ----------

def salvar(b, nome, valor, vencimento, vezes=None, primeira=1, categoria="", conta_id=None, costume=None):
    """vezes: None = todo mês sem fim; 1 = só uma vez; N = faltam N meses, a partir de `vencimento`."""
    nome = (nome or "").strip()
    if not nome:
        raise ValueError("Diga o nome da conta, por exemplo: Internet, Financiamento do carro.")
    if valor is None or float(valor) <= 0:
        raise ValueError("O valor precisa ser maior que zero.")
    if vezes is not None and int(vezes) < 1:
        raise ValueError("Diga quantas parcelas faltam.")
    if conta_id:  # mudar pelas Contas a pagar não esquece que ela entrou no lugar de um item "de costume"
        antes = _ler(b, f"pagar_{conta_id}").get(f"pagar_{conta_id}", {})
        costume = costume or antes.get("costume")
    conta_id = conta_id or uuid.uuid4().hex[:12]
    _gravar(b, f"pagar_{conta_id}", {"nome": nome, "valor": round(float(valor), 2),
                                     "vencimento": vencimento.isoformat(), "vezes": int(vezes) if vezes else None,
                                     "primeira": max(1, int(primeira or 1)), "categoria": categoria or "",
                                     **({"substitui": True, "costume": costume} if costume else {})})
    return conta_id


def listar(b):
    contas = [{**v, "id": k[len("pagar_"):], "vencimento": date.fromisoformat(v["vencimento"])}
              for k, v in _ler(b, "pagar_*").items()]
    return sorted(contas, key=lambda c: (c["vencimento"].day, c["nome"].casefold()))


def excluir(b, conta_id):
    """Tira a conta e o que se sabia dos pagamentos. Os gastos lançados continuam."""
    for padrao in (f"pagar_{conta_id}", f"pago_{conta_id}_*", f"pagnao_{conta_id}_*", f"pagmes_{conta_id}_*",
                   f"pagdaqui_{conta_id}_*"):
        _apagar(b, padrao)


# ---------- os meses ----------

def _mes(ano, mes):
    return f"{ano:04d}-{mes:02d}"


def _ajustes(b):
    return {**_ler(b, "pagmes_*"), **_ler(b, "pagdaqui_*")}


def _ajuste(ajustes, conta_id, ano, mes):
    m = _mes(ano, mes)
    daqui = [(k[-7:], v) for k, v in ajustes.items() if k.startswith(f"pagdaqui_{conta_id}_") and k[-7:] <= m]
    return {**(max(daqui, key=lambda x: x[0])[1] if daqui else {}), **ajustes.get(f"pagmes_{conta_id}_{m}", {})}


def _ocorrencia(conta, ano, mes, pagos, hoje, ajustes=None):
    """A conta naquele mês, ou None se ela não vence nele."""
    v = conta["vencimento"]
    n = (ano - v.year) * 12 + mes - v.month
    vezes = conta["vezes"]
    if n < 0 or (vezes and n >= vezes):
        return None
    paga = pagos.get(f"pago_{conta['id']}_{_mes(ano, mes)}")
    a = _ajuste(ajustes or {}, conta["id"], ano, mes)
    if a.get("fora") and not paga:
        return None
    conta = {**conta, **{k: a[k] for k in ("nome", "valor") if k in a}}
    venc = date(ano, mes, min(a.get("dia", v.day), calendar.monthrange(ano, mes)[1]))
    dias = (venc - hoje).days
    situacao = "paga" if paga else "atrasada" if dias < 0 else "vence" if dias <= PERTO_DIAS else "a_vencer"
    if vezes == 1:
        parcela = "uma vez"
    elif vezes:
        parcela = f"{conta['primeira'] + n} de {conta['primeira'] + vezes - 1}"
    else:
        parcela = "todo mês"
    return {**conta, "mes": _mes(ano, mes), "vencimento": venc, "parcela": parcela, "paga": paga,
            "situacao": situacao, "dias": abs(dias)}


def do_mes(b, ano, mes, hoje):
    """As contas do mês. No mês de hoje vêm junto as que ficaram para trás sem pagar."""
    contas, pagos, aj = listar(b), _ler(b, "pago_*"), _ajustes(b)
    atrasadas = []
    if (ano, mes) == (hoje.year, hoje.month):
        for k in range(ATRASO_MAXIMO, 0, -1):
            a, m = divmod(ano * 12 + mes - 1 - k, 12)
            atrasadas += [o for c in contas if (o := _ocorrencia(c, a, m + 1, pagos, hoje, aj)) and not o["paga"]]
    deste = [o for c in contas if (o := _ocorrencia(c, ano, mes, pagos, hoje, aj))]
    return atrasadas + sorted(deste, key=lambda o: (o["vencimento"], o["nome"].casefold()))


def do_fechamento(b, ano, mes):
    """As contas cadastradas do mês, para o Fechamento: entram no previsto, como no Falta pagar do Início."""
    return [{"nome": o["nome"], "valor": o["valor"], "dia": o["vencimento"].day,
             "lanc": (o["paga"] or {}).get("lanc")}
            for o in do_mes(b, ano, mes, date(ano, mes, 1)) if o["mes"] == _mes(ano, mes)]


def avisos(b, hoje):
    """Atrasadas e as que vencem nos próximos dias (inclusive as do comecinho do mês que vem)."""
    contas, pagos, aj = listar(b), _ler(b, "pago_*"), _ajustes(b)
    a, m = divmod(hoje.year * 12 + hoje.month, 12)
    proximo = [o for c in contas if (o := _ocorrencia(c, a, m + 1, pagos, hoje, aj))]
    return [o for o in do_mes(b, hoje.year, hoje.month, hoje) + proximo if o["situacao"] in ("atrasada", "vence")]


# ---------- pagar ----------

def _chave_lanc(l):
    return [l["data"].isoformat(), normalizar(l["descricao"]), round(float(l["valor"]), 2)]


def _categoria_saida(b, nome):
    cats = {c["nome"]: c["id"] for c in b.listar_categorias("saida")}
    return cats.get(nome) or cats.get("Outras despesas") or next(iter(cats.values()))


def pagar(b, conta_id, mes, data_, valor, forma):
    """forma "dinheiro": o gasto é lançado na hora, porque nenhum extrato vai trazê-lo. "banco": só marca."""
    conta = next(c for c in listar(b) if c["id"] == conta_id)
    reg = {"data": data_.isoformat(), "valor": round(float(valor), 2), "forma": forma, "lanc": None, "manual": False}
    if forma == "dinheiro":
        reg["manual"] = True
        reg["lanc"] = [data_.isoformat(), normalizar(conta["nome"]), reg["valor"]]
    chave = f"pago_{conta_id}_{mes}"
    # marca primeiro, sem sobrescrever: duas telas abertas não conseguem pagar a mesma conta duas vezes
    with b._conexao() as con:
        novo = con.execute("INSERT OR IGNORE INTO config (chave, valor) VALUES (?, ?)",
                           (chave, json.dumps(reg, ensure_ascii=False, sort_keys=True))).rowcount
    if not novo:
        raise ValueError("Essa conta já está marcada como paga neste mês. Se foi engano, desmarque antes.")
    if forma == "dinheiro":
        try:
            b.criar_lancamento(data_, conta["nome"], float(valor), "saida", _categoria_saida(b, conta["categoria"]))
        except Exception:
            _apagar(b, chave)
            raise


def _apagar_anotado(b, chave):
    for l in b.listar_lancamentos():
        if l["origem"] == "manual" and _chave_lanc(l) == chave:
            b.excluir_lancamento(l["id"])
            return


def soltar_pagos(b, apagados):
    """Apagou o gasto de uma conta paga (anotado em dinheiro ou vindo do extrato): ela volta a não paga, se não
    sobrou outro lançamento igual para ela."""
    sumiram = {(l["origem"] == "manual", *_chave_lanc(l)) for l in apagados if l["tipo"] == "saida"}
    if not sumiram:
        return
    ficaram = Counter((l["origem"] == "manual", *_chave_lanc(l)) for l in b.listar_lancamentos() if l["tipo"] == "saida")
    ligados = {}
    for chave, reg in _ler(b, "pago_*").items():
        if reg.get("lanc"):
            ligados.setdefault((bool(reg.get("manual")), *reg["lanc"]), []).append(chave)
    for k in sumiram & set(ligados):
        for chave in sorted(ligados[k])[ficaram[k]:]:
            _apagar(b, chave)


def religar(b, antes, depois):
    """O lançamento de uma conta paga foi editado: o pagamento acompanha (dia, valor e nome). Se deixou de ser
    um gasto, a conta volta a não paga."""
    velha, manual = _chave_lanc(antes), antes["origem"] == "manual"
    for chave, reg in sorted(_ler(b, "pago_*").items()):
        if antes["tipo"] == "saida" and bool(reg.get("manual")) == manual and reg.get("lanc") == velha:
            if depois["tipo"] != "saida":
                _apagar(b, chave)
            elif _chave_lanc(depois) != velha:
                _gravar(b, chave, {**reg, "data": depois["data"].isoformat(), "valor": round(float(depois["valor"]), 2),
                                   "lanc": _chave_lanc(depois)})
            return


def desmarcar(b, conta_id, mes):
    reg = _ler(b, f"pago_{conta_id}_{mes}").get(f"pago_{conta_id}_{mes}")
    if reg and reg.get("manual"):
        _apagar_anotado(b, reg["lanc"])
    _apagar(b, f"pago_{conta_id}_{mes}")


# ---------- o que o extrato mostra ----------

def _palavras(texto):
    return {p for p in normalizar(texto).split() if len(p) >= 4}


def mesmo_nome(nome, outro):
    return bool(_palavras(nome) & _palavras(outro))


def parecida(valor, nome, categoria, outro_valor, outro_nome, outra_categoria):
    """Pode ser a mesma conta: valor quase igual (juros, centavos) ou, com o mesmo nome ou categoria, até 30%."""
    dif = abs(float(outro_valor) - float(valor))
    if dif <= max(5.0, float(valor) * 0.03):
        return True
    junto = mesmo_nome(nome, outro_nome) or \
        (categoria == outra_categoria and categoria not in ("", "Outras despesas"))
    return junto and dif <= float(valor) * 0.3


# palavras que aparecem em qualquer pagamento: sozinhas não dizem de qual conta é
GENERICAS = ("conta", "pagamento", "pagto", "boleto", "parcela", "debito", "automatico", "transferencia", "enviado",
             "enviada", "fatura", "cartao", "banco", "mensalidade", "compra")
FOLGA_EXTRATO = 3  # dias que o banco pode levar para mostrar um pagamento (fim de semana)


def _nome_claro(nome, outro):
    """O mesmo nome de verdade, não só uma palavra como "conta" ou "boleto"."""
    return bool((_palavras(nome) - _palavras(" ".join(GENERICAS))) & _palavras(outro))


def _sem_duvida(conta, lanc):
    """Para marcar sozinho: o nome de verdade e, se o valor mudou, o nome inteiro da conta (uma palavra solta em
    comum, como "casa", junta gastos de coisas diferentes)."""
    nome, outro, valor = conta["nome"], lanc["descricao"], float(conta["valor"])
    if not _nome_claro(nome, outro):
        return False
    if abs(float(lanc["valor"]) - valor) <= max(5.0, valor * 0.03):
        return True
    return _palavras(nome) - _palavras(" ".join(GENERICAS)) <= _palavras(outro)


def _nao(conta, mes, chave):
    return f"pagnao_{conta}_{mes}_{chave[0]}_{chave[2]:.2f}_{chave[1]}"


def sugestoes(b, hoje):
    """Pagamentos do extrato que combinam com uma conta, para a pessoa confirmar. tipo "essa": a conta ainda não
    tem lançamento; "mesmo": já foi anotada em dinheiro e o extrato trouxe o mesmo pagamento."""
    return _combinar(b, hoje)[0]


def _combinar(b, hoje):
    """(sugestões, as que não deixam dúvida: um pagamento só, para uma conta só, com o mesmo nome)."""
    contas, pagos, recusados = listar(b), _ler(b, "pago_*"), _ler(b, "pagnao_*")
    if not contas:
        return [], []
    abertas, aj = [], _ajustes(b)
    for k in range(ATRASO_MAXIMO, -2, -1):
        a, m = divmod(hoje.year * 12 + hoje.month - 1 - k, 12)
        for c in contas:
            o = _ocorrencia(c, a, m + 1, pagos, hoje, aj)
            if o and (not o["paga"] or o["paga"]["manual"] or not o["paga"]["lanc"]):
                abertas.append(o)
    ligados = [p["lanc"] for p in pagos.values() if p["lanc"] and not p["manual"]]
    livres = []
    for l in b.listar_lancamentos():
        if l["tipo"] != "saida" or l["interna"] or l["origem"] == "manual":
            continue
        chave = _chave_lanc(l)
        if chave in ligados:
            ligados.remove(chave)
        else:
            livres.append((l, chave))
    pares = []
    for i, o in enumerate(abertas):
        paga = o["paga"]
        if paga:
            base = date.fromisoformat(paga["data"])
            de, ate, valor = base - timedelta(days=7), base + timedelta(days=7), paga["valor"]
        else:
            base, valor = o["vencimento"], o["valor"]
            de, ate = base - timedelta(days=ANTES), base + timedelta(days=DEPOIS)
        for j, (l, chave) in enumerate(livres):
            if de <= l["data"] <= ate and _nao(o["id"], o["mes"], chave) not in recusados and \
                    parecida(valor, o["nome"], o["categoria"], l["valor"], l["descricao"], l["categoria"]):
                pares.append((abs(float(l["valor"]) - valor), abs((l["data"] - base).days), i, j))
    contas_de, pagamentos_de = {}, {}
    for _, _, i, j in pares:
        contas_de.setdefault(j, set()).add(i)
        pagamentos_de.setdefault(i, set()).add(j)
    usadas, gastos, saida = set(), set(), []
    for _, _, i, j in sorted(pares):
        if i not in usadas and j not in gastos:
            # duas parcelas em aberto e um pagamento só: começa pela mais antiga
            opcoes = sorted(k for k in contas_de[j] if abertas[k]["id"] == abertas[i]["id"] and k not in usadas)
            i = opcoes[0]
            usadas.add(i)
            gastos.add(j)
            clara = len(contas_de[j]) == 1 and len(pagamentos_de[i]) == 1 and \
                _sem_duvida(abertas[i], livres[j][0])
            saida.append((i, {"conta": abertas[i], "mes": abertas[i]["mes"], "lanc": livres[j][0],
                              "opcoes": [abertas[k] for k in opcoes], "clara": clara,
                              "tipo": "mesmo" if abertas[i]["paga"] and abertas[i]["paga"]["manual"] else "essa"}))
    saida = [s for _, s in sorted(saida, key=lambda x: x[0])]
    return saida, [s for s in saida if s["clara"] and s["tipo"] == "essa"]


def marcar_pelo_extrato(b, hoje):
    """Marca sozinho as contas que o extrato mostra sem deixar dúvida. Devolve o que marcou. O que a pessoa já
    tinha marcado passa a seguir o dia e o valor do extrato, e só vira aviso se o dia mudou."""
    feitas = []
    for s in _combinar(b, hoje)[1]:
        antes, l = s["conta"]["paga"], s["lanc"]
        confirmar(b, s)
        chave = f"pago_{s['conta']['id']}_{s['mes']}"
        reg = _ler(b, chave)[chave]
        reg["auto"] = {"antes": antes, "visto": bool(antes) and antes["data"] == reg["data"]}
        _gravar(b, chave, reg)
        feitas.append(_novidade(s["conta"]["id"], s["mes"], s["conta"]["nome"], reg))
    return feitas


def _novidade(conta_id, mes, nome, reg):
    return {"id": conta_id, "mes": mes, "nome": nome, "data": reg["data"], "valor": reg["valor"],
            "antes": reg["auto"]["antes"], "lanc": reg["lanc"]}


def novidades(b):
    """O que foi marcado pelo extrato e a pessoa ainda não viu."""
    nomes = {c["id"]: c["nome"] for c in listar(b)}
    saida = []
    for chave, reg in sorted(_ler(b, "pago_*").items()):
        conta_id, mes = chave[len("pago_"):].rsplit("_", 1)
        if conta_id in nomes and reg.get("auto") and not reg["auto"]["visto"]:
            saida.append(_novidade(conta_id, mes, nomes[conta_id], reg))
    return saida


def visto(b, x):
    chave = f"pago_{x['id']}_{x['mes']}"
    reg = _ler(b, chave).get(chave)
    if reg and reg.get("auto"):
        reg["auto"]["visto"] = True
        _gravar(b, chave, reg)


def desfazer_automatico(b, x):
    """"Não é essa": volta ao que estava e não junta mais esse pagamento com essa conta."""
    chave = f"pago_{x['id']}_{x['mes']}"
    if x["antes"]:
        _gravar(b, chave, x["antes"])
    else:
        _apagar(b, chave)
    _gravar(b, _nao(x["id"], x["mes"], x["lanc"]), 1)


def _ultimo_extrato(b):
    return max((l["data"] for l in b.listar_lancamentos() if l["origem"] != "manual"), default=date.min)


def sem_extrato(b, hoje=None):
    """Marcadas como pagas no banco, num dia que o extrato já cobre, sem o pagamento aparecer."""
    ultimo = _ultimo_extrato(b)
    nomes = {c["id"]: c["nome"] for c in listar(b)}
    saida = []
    for chave, reg in sorted(_ler(b, "pago_*").items()):
        conta_id, mes = chave[len("pago_"):].rsplit("_", 1)
        if conta_id not in nomes or reg.get("manual") or reg.get("lanc") or reg.get("por_fora") \
                or ultimo < date.fromisoformat(reg["data"]) + timedelta(days=FOLGA_EXTRATO):
            continue
        saida.append({"id": conta_id, "mes": mes, "nome": nomes[conta_id], "data": reg["data"],
                      "valor": reg["valor"]})
    if saida:  # se o extrato tem um parecido, quem pergunta é o "Parece que você já pagou"
        com_sugestao = {(s["conta"]["id"], s["mes"]) for s in sugestoes(b, hoje or date.today())}
        saida = [x for x in saida if (x["id"], x["mes"]) not in com_sugestao]
    return saida


def paguei_por_fora(b, x):
    """Foi paga por um banco cujo extrato não está aqui: não perguntar de novo."""
    chave = f"pago_{x['id']}_{x['mes']}"
    reg = _ler(b, chave).get(chave)
    if reg:
        _gravar(b, chave, {**reg, "por_fora": True})


def confirmar(b, s):
    conta, l = s["conta"], s["lanc"]
    if s["tipo"] == "mesmo":
        _apagar_anotado(b, conta["paga"]["lanc"])
    _gravar(b, f"pago_{conta['id']}_{s['mes']}", {
        "data": l["data"].isoformat(), "valor": round(float(l["valor"]), 2), "forma": "banco",
        "lanc": _chave_lanc(l), "manual": False})


def recusar(b, s):
    _gravar(b, _nao(s["conta"]["id"], s["mes"], _chave_lanc(s["lanc"])), 1)


# ---------- calendário e previsão ----------

def previstos(b, ano, mes, hoje):
    """As contas do mês no formato dos "previstos" do calendário. As pagas vêm marcadas: não entram nas somas,
    só servem para a previsão não repetir a mesma conta que ela já reconheceu nos extratos."""
    saida = []
    for o in do_mes(b, ano, mes, hoje):
        dia = o["vencimento"]
        if (ano, mes) == (hoje.year, hoje.month) and dia <= hoje:  # venceu: conta a partir de amanhã
            dia = min(hoje + timedelta(days=1), date(ano, mes, calendar.monthrange(ano, mes)[1]))
        saida.append({"data": dia, "dia_vencimento": o["vencimento"].day, "descricao": o["nome"], "valor": o["valor"], "tipo": "saida",
                      "categoria": o["categoria"], "conta_id": None, "id": f"pagar:{o['id']}:{o['mes']}",
                      "conta_pagar": True, "paga": bool(o["paga"]), "substitui": bool(o.get("substitui")),
                      **({"atrasada_desde": o["vencimento"]} if o["situacao"] == "atrasada" else {})})
    if (ano, mes) == (hoje.year, hoje.month):
        _pagas_fora_do_extrato(b, hoje, saida)
    return saida


def _pagas_fora_do_extrato(b, hoje, saida):
    """Marcada como paga no banco e o extrato ainda não trouxe: o dinheiro já saiu, então continua no saldo
    previsto e no que falta. Quando o extrato passar do dia do pagamento, quem conta é o lançamento."""
    ultimo = _ultimo_extrato(b)
    contas = {c["id"]: c for c in listar(b)}
    amanha = min(hoje + timedelta(days=1), date(hoje.year, hoje.month, calendar.monthrange(hoje.year, hoje.month)[1]))
    for chave, reg in sorted(_ler(b, "pago_*").items()):
        conta_id, mes = chave[len("pago_"):].rsplit("_", 1)
        c = contas.get(conta_id)
        if not c or reg.get("manual") or reg.get("lanc") or date.fromisoformat(reg["data"]) < ultimo:
            continue
        ref = f"pagar:{conta_id}:{mes}"
        item = {"data": max(amanha, date.fromisoformat(reg["data"])), "dia_vencimento": c["vencimento"].day,
                "descricao": c["nome"], "valor": reg["valor"],
                "tipo": "saida", "categoria": c["categoria"], "conta_id": None, "id": ref, "conta_pagar": True,
                "paga": False, "falta_extrato": True, "paga_em": date.fromisoformat(reg["data"]), "substitui": bool(c.get("substitui"))}
        saida[:] = [p for p in saida if p["id"] != ref] + [item]


# ---------- editar o mês que ainda não chegou ----------

def mudancas(b):
    return [{**v, "id": k[len("prevmud_"):]} for k, v in _ler(b, "prevmud_*").items()]


def _mudar_costume(b, ref, mes, todo_mes, campos):
    """Guarda o que a pessoa mudou num item "de costume". Vale só no mês ou dali em diante."""
    quando = {"desde": mes} if todo_mes else {"mes": mes}
    mesmo = f"{ref['tipo']}|{ref['chave']}|{ref['dia_meio']}|{'desde' if todo_mes else 'mes'}|{mes}"
    _gravar(b, "prevmud_" + uuid.uuid5(uuid.NAMESPACE_OID, mesmo).hex[:12], {**ref, **quando, **campos})
    if todo_mes:  # a decisão nova vale mais que as antigas dali em diante
        for m in mudancas(b):
            if (m["tipo"], m["chave"], m["dia_meio"]) == (ref["tipo"], ref["chave"], ref["dia_meio"]) \
                    and not m.get("novo") and (m.get("mes", "") >= mes or m.get("desde", "") > mes):
                _apagar(b, f"prevmud_{m['id']}")


def _mudar_conta(b, conta_id, mes, todo_mes, campos):
    if todo_mes:
        for padrao in (f"pagmes_{conta_id}_", f"pagdaqui_{conta_id}_"):
            for chave in _ler(b, padrao + "*"):
                if chave[-7:] >= mes:
                    _apagar(b, chave)
        _gravar(b, f"pagdaqui_{conta_id}_{mes}", campos)
    else:
        chave = f"pagmes_{conta_id}_{mes}"
        _gravar(b, chave, {**_ler(b, chave).get(chave, {}), **campos})


def _conferir(nome, valor):
    if not (nome or "").strip():
        raise ValueError("Diga o nome.")
    if valor is None or float(valor) <= 0:
        raise ValueError("O valor precisa ser maior que zero.")


def adicionar_item(b, tipo, ano, mes, nome, valor, dia, repete, categoria=""):
    """Uma conta vai para as Contas a pagar; uma entrada fica no calendário (ou vem todo mês)."""
    _conferir(nome, valor)
    nome, valor = nome.strip(), round(float(valor), 2)
    data_ = date(ano, mes, min(int(dia), calendar.monthrange(ano, mes)[1]))
    if tipo == "saida":
        salvar(b, nome, valor, data_, None if repete else 1, categoria=categoria)
    elif repete:
        novo = uuid.uuid4().hex[:12]
        _gravar(b, f"prevmud_{novo}", {"novo": True, "tipo": tipo, "chave": "novo:" + novo, "dia_meio": data_.day,
                                       "desde": _mes(ano, mes), "nome": nome, "valor": valor, "dia": data_.day})
    else:
        b.salvar_previsto(data_, nome, valor, tipo, categoria)


def mudar_item(b, item, ano, mes, nome, valor, dia, todo_mes):
    """`item` é uma linha de calendario.mes_futuro."""
    _conferir(nome, valor)
    nome, valor, m = nome.strip(), round(float(valor), 2), _mes(ano, mes)
    dia = min(int(dia), calendar.monthrange(ano, mes)[1])
    ref = item["ref"]
    if "conta" in ref:
        c = next(x for x in listar(b) if x["id"] == ref["conta"])
        if todo_mes and c["vezes"] == 1:  # era só deste mês: passa a ser todo mês
            if c.get("costume"):
                _mudar_costume(b, c["costume"], m, True, {"fora": True})
            salvar(b, c["nome"], c["valor"], c["vencimento"], None, categoria=c["categoria"], conta_id=c["id"])
        _mudar_conta(b, ref["conta"], m, todo_mes, {"nome": nome, "valor": valor, "dia": dia})
    elif "previsto" in ref:
        p = next(x for x in b.listar_previstos() if x["id"] == ref["previsto"])
        if todo_mes:
            b.excluir_previsto(p["id"])
            adicionar_item(b, p["tipo"], ano, mes, nome, valor, dia, True, p["categoria"])
        else:
            b.salvar_previsto(date(ano, mes, dia), nome, valor, p["tipo"], p["categoria"], p["conta_id"],
                              previsto_id=p["id"])
    elif ref["tipo"] == "saida":  # conta de costume que a pessoa mexeu passa a ser uma conta a pagar
        _mudar_costume(b, ref, m, todo_mes, {"fora": True})
        salvar(b, nome, valor, date(ano, mes, dia), None if todo_mes else 1, categoria=item["categoria"],
               costume=ref)
    else:
        _mudar_costume(b, ref, m, todo_mes, {"nome": nome, "valor": valor, "dia": dia})


def tirar_item(b, item, ano, mes, todo_mes):
    ref, m = item["ref"], _mes(ano, mes)
    if "conta" in ref:
        _mudar_conta(b, ref["conta"], m, todo_mes, {"fora": True})
    elif "previsto" in ref:
        b.excluir_previsto(ref["previsto"])
    else:
        _mudar_costume(b, ref, m, todo_mes, {"fora": True})


# ---------- mudar direto pelo calendário ----------

def mudar_no_calendario(b, item, ano, mes, hoje, valor, todo_mes):
    """`item` é uma linha de um dia do calendário: conta a pagar, o que costuma vir (mês de hoje) ou o que a
    projeção repete. `todo_mes` = deste mês em diante."""
    _conferir(item["nome"], valor)
    valor = round(float(valor), 2)
    if item.get("conta_pagar"):
        _, conta_id, m = item["id"].split(":")
        _mudar_conta(b, conta_id, m, todo_mes, {"valor": valor})
    elif item.get("chave_falta"):
        chave, ref = item["chave_falta"], _ref_de_costume(item)
        if not todo_mes:  # continua sendo uma estimativa, só com outro valor neste mês
            aj = b.ajustes_falta(ano, mes)
            b.definir_ajustes_falta(ano, mes, {**aj, "valores": {**aj.get("valores", {}), chave: valor}})
        elif item["tipo"] == "entrada":
            _mudar_costume(b, ref, _mes(ano, mes), True, {"valor": valor})
        else:
            _mudar_costume(b, ref, _mes(ano, mes), True, {"fora": True})
            salvar(b, item["nome"], valor, item["data"], None, categoria=item["categoria"], costume=ref)
    else:
        ref = {"tipo": item["tipo"], "chave": item["chave"], "dia_meio": item["dia_meio"]}
        mudar_item(b, {"ref": ref, "categoria": item["categoria"]}, ano, mes, item["nome"], valor, item["dia"],
                   todo_mes)


def tirar_do_calendario(b, item, ano, mes, hoje, todo_mes):
    """Não vai ter."""
    if item.get("conta_pagar"):
        _, conta_id, m = item["id"].split(":")
        _mudar_conta(b, conta_id, m, todo_mes, {"fora": True})
    elif item.get("chave_falta"):
        if todo_mes:
            _mudar_costume(b, _ref_de_costume(item), _mes(ano, mes), True, {"fora": True})
        else:
            aj = b.ajustes_falta(ano, mes)
            b.definir_ajustes_falta(ano, mes, {**aj, "tirados": sorted({*aj.get("tirados", []), item["chave_falta"]})})
    else:
        ref = {"tipo": item["tipo"], "chave": item["chave"], "dia_meio": item["dia_meio"]}
        _mudar_costume(b, ref, _mes(ano, mes), todo_mes, {"fora": True})


def _ref_de_costume(item):
    chave, dia_meio = item["chave_falta"].rsplit("|", 1)
    return {"tipo": item["tipo"], "chave": chave, "dia_meio": int(dia_meio)}


# ---------- o que vai vir e ainda não é uma conta cadastrada ----------

def a_vir(b, ano, mes, hoje, lancamentos, faturas=()):
    """O que ainda vai sair no mês e não está cadastrado aqui: o que se repete, o que foi anotado no calendário e
    a fatura do cartão. No mês de hoje vale a mesma lista do "Falta pagar neste mês"; mês que já passou, nada."""
    import calendario

    if (ano, mes) < (hoje.year, hoje.month):
        return []
    anotados = b.listar_previstos()
    todos = anotados + previstos(b, ano, mes, hoje)
    fixas, muda = b.categorias_fixas(), mudancas(b)
    fim = calendar.monthrange(ano, mes)[1]

    def linha(nome, valor, dia, categoria, origem, ref):
        return {"nome": nome, "valor": round(float(valor), 2), "dia": dia, "vencimento": date(ano, mes, min(dia, fim)),
                "categoria": categoria, "origem": origem, "ref": ref, "tipo": "saida"}

    if (ano, mes) > (hoje.year, hoje.month):
        fats = b.listar_faturas()
        itens = b.itens_fatura([f["id"] for f in fats]) if fats else []
        r = calendario.mes_futuro(lancamentos, ano, mes, hoje, fixas, todos, faturas, muda,
                                  parcelas=calendario.parcelas_do_mes(fats, itens, ano, mes))
        return [linha(x["nome"], x["valor"], x["dia"], x["categoria"], x["origem"], x["ref"])
                for x in (r or {}).get("contas", []) if x["origem"] in ("todo mês", "anotado", "fatura")]
    falta = calendario.falta_pagar(lancamentos, ano, mes, hoje, fixas, todos, b.ajustes_falta(ano, mes), muda)
    saida = []
    for i in (falta or {}).get("itens", []):
        if not i["marcado"] or i["chave"].startswith("previsto|pagar:"):
            continue
        chave, _, resto = i["chave"].rpartition("|")
        if chave == "previsto":
            origem, ref = "anotado", {"previsto": i["previsto_id"]}
        else:
            origem = "todo mês"
            ref = {"tipo": "saida", "chave": chave, "dia_meio": int(resto)} if resto.isdigit() else None
        saida.append(linha(i["nome"], i["valor"], i["dia"], i["categoria"], origem, ref))
    return saida


def assumir(b, item, ano, mes):
    """Passa uma linha de a_vir para as contas cadastradas (para marcar como paga). Devolve o id da conta."""
    ref, costume, vezes = item["ref"] or {}, None, 1
    if "previsto" in ref:
        b.excluir_previsto(ref["previsto"])
    elif ref:
        costume, vezes = ref, None
        _mudar_costume(b, ref, _mes(ano, mes), True, {"fora": True})
    return salvar(b, item["nome"], item["valor"], item["vencimento"], vezes, categoria=item["categoria"],
                  costume=costume)
