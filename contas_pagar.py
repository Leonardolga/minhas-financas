"""Contas a pagar: o que vence, o que já foi pago e o que o extrato mostra que foi pago.

Fica tudo na tabela config, uma linha por coisa, e assim viaja na sincronização sem mudar o banco:
  pagar_<id>            a conta (nome, valor, primeiro vencimento, quantas vezes)
  pago_<id>_<AAAA-MM>   o pagamento de um mês
  pagnao_<id>_...       "esse lançamento do extrato não é essa conta"
O programa do app novo faz o mesmo em lib/contas_pagar.dart."""
import calendar
import json
import uuid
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

def salvar(b, nome, valor, vencimento, vezes=None, primeira=1, categoria="", conta_id=None):
    """vezes: None = todo mês sem fim; 1 = só uma vez; N = faltam N meses, a partir de `vencimento`."""
    nome = (nome or "").strip()
    if not nome:
        raise ValueError("Diga o nome da conta, por exemplo: Internet, Financiamento do carro.")
    if valor is None or float(valor) <= 0:
        raise ValueError("O valor precisa ser maior que zero.")
    if vezes is not None and int(vezes) < 1:
        raise ValueError("Diga quantas parcelas faltam.")
    conta_id = conta_id or uuid.uuid4().hex[:12]
    _gravar(b, f"pagar_{conta_id}", {"nome": nome, "valor": round(float(valor), 2),
                                     "vencimento": vencimento.isoformat(), "vezes": int(vezes) if vezes else None,
                                     "primeira": max(1, int(primeira or 1)), "categoria": categoria or ""})
    return conta_id


def listar(b):
    contas = [{**v, "id": k[len("pagar_"):], "vencimento": date.fromisoformat(v["vencimento"])}
              for k, v in _ler(b, "pagar_*").items()]
    return sorted(contas, key=lambda c: (c["vencimento"].day, c["nome"].casefold()))


def excluir(b, conta_id):
    """Tira a conta e o que se sabia dos pagamentos. Os gastos lançados continuam."""
    for padrao in (f"pagar_{conta_id}", f"pago_{conta_id}_*", f"pagnao_{conta_id}_*"):
        _apagar(b, padrao)


# ---------- os meses ----------

def _mes(ano, mes):
    return f"{ano:04d}-{mes:02d}"


def _ocorrencia(conta, ano, mes, pagos, hoje):
    """A conta naquele mês, ou None se ela não vence nele."""
    v = conta["vencimento"]
    n = (ano - v.year) * 12 + mes - v.month
    vezes = conta["vezes"]
    if n < 0 or (vezes and n >= vezes):
        return None
    venc = date(ano, mes, min(v.day, calendar.monthrange(ano, mes)[1]))
    paga = pagos.get(f"pago_{conta['id']}_{_mes(ano, mes)}")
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
    contas, pagos = listar(b), _ler(b, "pago_*")
    atrasadas = []
    if (ano, mes) == (hoje.year, hoje.month):
        for k in range(ATRASO_MAXIMO, 0, -1):
            a, m = divmod(ano * 12 + mes - 1 - k, 12)
            atrasadas += [o for c in contas if (o := _ocorrencia(c, a, m + 1, pagos, hoje)) and not o["paga"]]
    deste = [o for c in contas if (o := _ocorrencia(c, ano, mes, pagos, hoje))]
    return atrasadas + sorted(deste, key=lambda o: (o["vencimento"], o["nome"].casefold()))


def avisos(b, hoje):
    """Atrasadas e as que vencem nos próximos dias (inclusive as do comecinho do mês que vem)."""
    contas, pagos = listar(b), _ler(b, "pago_*")
    a, m = divmod(hoje.year * 12 + hoje.month, 12)
    proximo = [o for c in contas if (o := _ocorrencia(c, a, m + 1, pagos, hoje))]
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
        b.criar_lancamento(data_, conta["nome"], float(valor), "saida", _categoria_saida(b, conta["categoria"]))
        reg["manual"] = True
        reg["lanc"] = [data_.isoformat(), normalizar(conta["nome"]), reg["valor"]]
    _gravar(b, f"pago_{conta_id}_{mes}", reg)


def _apagar_anotado(b, chave):
    for l in b.listar_lancamentos():
        if l["origem"] == "manual" and _chave_lanc(l) == chave:
            b.excluir_lancamento(l["id"])
            return


def desmarcar(b, conta_id, mes):
    reg = _ler(b, f"pago_{conta_id}_{mes}").get(f"pago_{conta_id}_{mes}")
    if reg and reg.get("manual"):
        _apagar_anotado(b, reg["lanc"])
    _apagar(b, f"pago_{conta_id}_{mes}")


# ---------- o que o extrato mostra ----------

def _palavras(texto):
    return {p for p in normalizar(texto).split() if len(p) >= 4}


def parecida(valor, nome, categoria, outro_valor, outro_nome, outra_categoria):
    """Pode ser a mesma conta: valor quase igual (juros, centavos) ou, com o mesmo nome ou categoria, até 30%."""
    dif = abs(float(outro_valor) - float(valor))
    if dif <= max(5.0, float(valor) * 0.03):
        return True
    junto = bool(_palavras(nome) & _palavras(outro_nome)) or \
        (categoria == outra_categoria and categoria not in ("", "Outras despesas"))
    return junto and dif <= float(valor) * 0.3


def _nao(conta, mes, chave):
    return f"pagnao_{conta}_{mes}_{chave[0]}_{chave[2]:.2f}_{chave[1]}"


def sugestoes(b, hoje):
    """Pagamentos do extrato que combinam com uma conta, para a pessoa confirmar. tipo "essa": a conta ainda não
    tem lançamento; "mesmo": já foi anotada em dinheiro e o extrato trouxe o mesmo pagamento."""
    contas, pagos, recusados = listar(b), _ler(b, "pago_*"), _ler(b, "pagnao_*")
    if not contas:
        return []
    abertas = []
    for k in range(ATRASO_MAXIMO, -2, -1):
        a, m = divmod(hoje.year * 12 + hoje.month - 1 - k, 12)
        for c in contas:
            o = _ocorrencia(c, a, m + 1, pagos, hoje)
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
    usadas, gastos, saida = set(), set(), []
    for _, _, i, j in sorted(pares):
        if i not in usadas and j not in gastos:
            usadas.add(i)
            gastos.add(j)
            saida.append((i, {"conta": abertas[i], "mes": abertas[i]["mes"], "lanc": livres[j][0],
                              "tipo": "mesmo" if abertas[i]["paga"] and abertas[i]["paga"]["manual"] else "essa"}))
    return [s for _, s in sorted(saida, key=lambda x: x[0])]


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
        saida.append({"data": dia, "descricao": o["nome"], "valor": o["valor"], "tipo": "saida",
                      "categoria": o["categoria"], "conta_id": None, "id": f"pagar:{o['id']}:{o['mes']}",
                      "conta_pagar": True, "paga": bool(o["paga"])})
    return saida
