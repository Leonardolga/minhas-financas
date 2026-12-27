"""A mesma compra escrita de jeitos diferentes (dois arquivos do banco, ou a sincronização): acha as cópias
que já estão no app e reconhece, ao importar, o que já entrou com outro nome. Nada é apagado sozinho."""
import re

from importador import normalizar

# palavras que mudam de um arquivo para outro sem mudar o que foi comprado nem quem recebeu
_SOBRA = {"COMPRA", "DEBITO", "ELCSS", "ELO", "VISA", "MASTER", "MASTERCARD", "CARTAO", "PAGAMENTO", "PAG", "DEB",
          "PIX", "TRANSF", "TRANSFERENCIA", "ENVIADO", "RECEBIDO", "QR", "CODE", "DE", "DA", "DO", "NO", "NA"}


def nome(descricao):
    """O que sobra da descrição sem números, pontuação e palavras de formalidade, tudo junto."""
    return "".join(p for p in re.findall(r"[A-Z]+", normalizar(descricao)) if p not in _SOBRA)


def mesmo_nome(a, b):
    x, y = sorted((nome(a), nome(b)), key=len)
    return bool(x) and (x == y or (len(x) >= 5 and y.startswith(x)))


def _mesma_conta(a, b):
    return a is None or b is None or a == b


def achar(lancamentos, descartados=()):
    """Grupos (2 ou mais) com mesmo dia, valor, entrada/saída, conta e nome. `descartados`: ids que a pessoa
    disse serem compras de verdade."""
    descartados = set(descartados)
    mesmos = {}
    for x in sorted(lancamentos, key=lambda x: x["id"]):
        mesmos.setdefault((str(x["data"])[:10], round(float(x["valor"]), 2), x["tipo"]), []).append(x)
    grupos = []
    for itens in mesmos.values():
        deste = []
        for x in itens:
            for g in deste:
                if mesmo_nome(g[0]["descricao"], x["descricao"]) and all(
                        _mesma_conta(y.get("conta_id"), x.get("conta_id")) for y in g):
                    g.append(x)
                    break
            else:
                deste.append([x])
        grupos += [g for g in deste if len(g) > 1 and not all(y["id"] in descartados for y in g)]
    return sorted(grupos, key=lambda g: (str(g[0]["data"]), g[0]["id"]))


def _sem_numeros(descricao):
    return " ".join(re.sub(r"\d+", " ", normalizar(descricao)).split())


def ja_no_app(novos, existentes, exatas, so_pelo_nome=True):
    """`novos`: [(data, descrição, valor com sinal)] do arquivo; `existentes`: lançamentos importados da conta;
    `exatas`: índices de `novos` que já casaram pela chave. Devolve os outros índices que já estão no app.
    Com `so_pelo_nome` falso (conta que já existe), o que vale é quantas compras de mesmo dia e valor o banco
    traz e quantas o app já tem, ainda que o nome não lembre em nada."""
    livres = {}
    for x in existentes:
        livres.setdefault((str(x["data"])[:10], round(float(x["valor"]), 2), x["tipo"]), []).append(x)

    def iguais(i):
        data, _, valor = novos[i]
        return livres.get((str(data)[:10], round(abs(valor), 2), "entrada" if valor > 0 else "saida"), [])

    achados, sem_dono = set(), []
    for i in sorted(exatas):  # quem casou pela chave já tem dono
        dono = next((x for x in iguais(i) if _sem_numeros(x["descricao"]) == _sem_numeros(novos[i][1])), None)
        if dono is not None:
            iguais(i).remove(dono)
        else:
            sem_dono.append(i)
    for i, (_, desc, _) in enumerate(novos):
        if i in exatas:
            continue
        dono = next((x for x in iguais(i) if mesmo_nome(x["descricao"], desc)), None)
        if dono is not None:
            iguais(i).remove(dono)
            achados.add(i)
    if not so_pelo_nome:
        for i in sem_dono + [i for i in range(len(novos)) if i not in exatas and i not in achados]:
            if iguais(i):
                iguais(i).pop(0)
                if i not in exatas:
                    achados.add(i)
    return achados


# ---------- antes de contar em dobro ----------
def _parcela(i):
    return str(i.get("parcela") or "").strip()


def mesma_fatura(novos, outros):
    """As duas listas de compras são quase a mesma fatura? (PDF e CSV da mesma fatura dão nomes e vencimentos
    diferentes, mas os dias e valores das compras batem.) Parcelas de números diferentes não são a mesma compra."""
    if not novos or not outros:
        return False
    livres = {}
    for i in outros:
        livres.setdefault((str(i["data"])[:10], round(float(i["valor"]), 2)), []).append(_parcela(i))
    comuns = 0
    for i in novos:
        parcelas = livres.get((str(i["data"])[:10], round(float(i["valor"]), 2)), [])
        p = _parcela(i)
        achada = next((x for x in parcelas if x == p or not x or not p), None)
        if achada is not None:
            parcelas.remove(achada)
            comuns += 1
    return comuns * 5 >= min(len(novos), len(outros)) * 3  # 60%
