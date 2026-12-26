"""Conferir o saldo: o que o banco diz x o que os lançamentos do app somam entre dois saldos conhecidos."""
import json
from datetime import date

import repetidos

CHAVE = "ancoras_{}"  # config: saldos já informados de uma conta, [[data, saldo], ...]


def guardar(anterior, data_, saldo):
    """Junta um saldo à lista guardada (um por dia, o último vale)."""
    ancoras = dict(json.loads(anterior or "[]"))
    ancoras[str(data_)[:10]] = round(float(saldo), 2)
    return json.dumps(sorted(ancoras.items())[-24:])


def _data(l):
    d = l["data"]
    return d if isinstance(d, date) else date.fromisoformat(str(d)[:10])


def _sinal(l):
    return round(float(l["valor"]), 2) * (1 if l["tipo"] == "entrada" else -1)


def conferir(guardado, lancamentos, conta_id):
    """Confere o último saldo conhecido contra o anterior mais os lançamentos da conta no meio.
    Devolve None enquanto só há um saldo. `suspeitos` = [(motivo, lançamento)] quando não bate."""
    ancoras = [(date.fromisoformat(d), s) for d, s in json.loads(guardado or "[]")]
    if len(ancoras) < 2:
        return None
    (d0, s0), (d1, s1) = ancoras[-2], ancoras[-1]
    da_conta = [l for l in lancamentos if l["conta_id"] == conta_id]
    # o saldo de um dia pode ter sido visto antes ou depois do movimento daquele dia: vale a conta que fecha melhor
    opcoes = []
    for tira_fim in (False, True):
        for poe_inicio in (False, True):
            meio = [l for l in da_conta if (d0 < _data(l) or (poe_inicio and d0 == _data(l)))
                    and (_data(l) < d1 or (not tira_fim and _data(l) == d1))]
            opcoes.append((abs(round(s1 - s0 - sum(map(_sinal, meio)), 2)), tira_fim + poe_inicio, meio))
    _, _, meio = min(opcoes, key=lambda o: o[:2])
    movimento = round(sum(map(_sinal, meio)), 2)
    dif = round(s1 - s0 - movimento, 2)
    suspeitos = []
    if abs(dif) >= 0.01:
        vistos = {}
        for l in meio:
            vistos.setdefault((_data(l), _sinal(l)), []).append(l)
        for (_, v), ls in vistos.items():
            if len(ls) > 1 and abs(v + dif) < 0.01:
                suspeitos.append(("pode estar repetido", ls[-1]))
        ja = {id(l) for _, l in suspeitos}
        suspeitos += [("sem ele a conta fecha", l) for l in meio if abs(_sinal(l) + dif) < 0.01 and id(l) not in ja]
        suspeitos += [("sem conta: se for desta, a conta fecha", l) for l in lancamentos
                      if not l["conta_id"] and d0 <= _data(l) <= d1 and abs(_sinal(l) - dif) < 0.01]
    return {"de": d0, "ate": d1, "saldo_de": s0, "movimento": movimento, "esperado": round(s0 + movimento, 2),
            "banco": s1, "diferenca": dif, "quantos": len(meio), "suspeitos": suspeitos[:5]}


# ---------- o app contra o arquivo do extrato ----------
def _chave(data_, valor_com_sinal):
    return data_, round(valor_com_sinal, 2)


def extrato(arquivos, lancamentos, conta_id):
    """Confere os lançamentos da conta com o que os arquivos do extrato trazem, nos dias que cada um cobre.
    Vale dia e valor; o nome não importa (o mesmo banco escreve de um jeito em cada arquivo).
    `arquivos`: uma lista de transações por arquivo. Devolve None se não há o que conferir."""
    arquivos = [a for a in arquivos if a]
    if not arquivos:
        return None
    periodos = [(min(t.data for t in a), max(t.data for t in a)) for a in arquivos]
    do_banco = {}  # (dia, valor) -> transações; o mesmo dia em dois arquivos não conta em dobro
    for a in arquivos:
        deste = {}
        for t in a:
            deste.setdefault(_chave(t.data, t.valor), []).append(t)
        for c, ts in deste.items():
            if len(ts) > len(do_banco.get(c, ())):
                do_banco[c] = ts
    do_app, a_mao = {}, []
    for l in lancamentos:
        dia = _data(l)
        if l["conta_id"] not in (conta_id, None) or not any(de <= dia <= ate for de, ate in periodos):
            continue
        do_app.setdefault(_chave(dia, _sinal(l)), []).append(l)
    sobram, faltam = [], []
    for c in sorted({*do_banco, *do_app}):
        banco, app = list(do_banco.get(c, ())), list(do_app.get(c, ()))
        # quem casa primeiro fica: o desta conta, com o nome do arquivo, já com categoria, o mais antigo
        app.sort(key=lambda l: (l["conta_id"] is None,
                                not any(repetidos.mesmo_nome(l["descricao"], t.descricao) for t in banco),
                                l.get("categoria") in ("Outras despesas", "Outras receitas", "PIX"), l["id"]))
        for l in app[:len(banco)]:
            par = next((t for t in banco if repetidos.mesmo_nome(l["descricao"], t.descricao)), banco[0])
            banco.remove(par)
        faltam += banco
        for l in app[len(do_banco.get(c, ())):]:
            if not l["importado"]:
                a_mao.append(l)
            elif l["conta_id"] is not None or conta_id is None:
                sobram.append(l)
    return {"de": min(de for de, _ in periodos), "ate": max(ate for _, ate in periodos),
            "no_arquivo": sum(map(len, do_banco.values())), "sobram": sobram, "faltam": faltam, "a_mao": a_mao,
            "bate": not sobram and not faltam}


def leitura(saldos, transacoes):
    """O PDF traz o saldo de cada dia: de um para o outro, a soma do que foi lido tem que fechar.
    Devolve [(dia, saldo esperado pela leitura, saldo do banco)] dos dias que não fecham."""
    erros = []
    dias = sorted(saldos)
    for antes, dia in zip(dias, dias[1:]):
        esperado = round(saldos[antes] + sum(t.valor for t in transacoes if antes < t.data <= dia), 2)
        if abs(esperado - saldos[dia]) >= 0.01:
            erros.append((dia, esperado, round(saldos[dia], 2)))
    return erros
