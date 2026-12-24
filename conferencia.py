"""Conferir o saldo: o que o banco diz x o que os lançamentos do app somam entre dois saldos conhecidos."""
import json
from datetime import date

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
