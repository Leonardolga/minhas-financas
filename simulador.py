"""Simulador de compra ("Posso comprar?"): o saldo dos próximos meses sem e com uma compra parcelada.

Usa a mesma conta do Calendário (como o mês de hoje fecha e depois a projeção de cada mês). Olha também o dia de
menor saldo: o mês pode fechar no azul e faltar dinheiro antes do salário. Não grava nada."""
from datetime import date

import calendario
import contas_pagar
from insights import somar_meses

MESES_VISTOS = 12
MAX_PARCELAS = 72


def meses_da_compra(parcelas, primeira, hoje):
    """Quantos meses mostrar: 12, ou até a última parcela."""
    ultimo = somar_meses(*primeira, parcelas - 1)
    return max(MESES_VISTOS, (ultimo[0] - hoje.year) * 12 + ultimo[1] - hoje.month)


def _mes_de_hoje(cal, hoje, esperados, previstos, faturas, dia_a_dia):
    """(saldo no fim do mês, (dia, menor saldo de hoje em diante)). Troca o pagamento de costume pela fatura importada
    que ainda vai vencer e desconta aos poucos o dia a dia que falta."""
    a_vencer = [f for f in faturas if f["vencimento"] > hoje and not f.get("paga")
                and (f["vencimento"].year, f["vencimento"].month) == (hoje.year, hoje.month)]
    costume = [{**e, "dia": e["data"].day, "chave": e["chave_falta"].rpartition("|")[0], "nome": e["descricao"]}
               for e in esperados]
    postos = [p for p in previstos if not p.get("paga") and (p["data"] if isinstance(p["data"], date) else
                                                             date.fromisoformat(str(p["data"])[:10])) >= hoje]
    _, saem, entram = calendario.trocar_por_faturas(costume, postos, a_vencer, hoje.year, hoje.month)
    mexe = [(e["data"], float(e["valor"])) for e in saem] + [(f["vencimento"], -float(f["valor"])) for f in entram]
    dias = [x for x in cal["dias"] if x["dia"] >= hoje]
    faltam = max(1, len(dias) - 1)
    saldos = [(x["dia"], round(x["saldo"] + sum(v for d, v in mexe if d <= x["dia"])
                               - dia_a_dia * (n / faltam if len(dias) > 1 else 1), 2)) for n, x in enumerate(dias)]
    return saldos[-1][1], min(saldos, key=lambda x: x[1])


def base(b, hoje, n=MESES_VISTOS, conta=None):
    """{"modo", "saldo": como o mês de hoje deve fechar, "menor_hoje": (dia, menor saldo de hoje até lá),
    "liquidos": [((ano, mes), entra menos sai)], "menores": [(dia, menor saldo do mês, começando de zero)]}.
    None se não há histórico para prever."""
    lancs, contas = b.listar_lancamentos(), b.listar_contas()
    if conta:
        lancs = [l for l in lancs if l.get("conta_id") == conta]
        contas = [c for c in contas if c["id"] == conta]
    if not lancs:
        return None
    ano, mes = hoje.year, hoje.month
    fixas, muda = b.categorias_fixas(), contas_pagar.mudancas(b)
    anotados = b.listar_previstos(conta)

    def previstos(a, m):  # conta a pagar não tem conta bancária: com o filtro fica de fora, como no Calendário
        return anotados + ([] if conta else contas_pagar.previstos(b, a, m, hoje))

    ajustes = b.ajustes_falta(ano, mes)
    esperados = calendario.ajustar_esperados(
        calendario.esperados_do_mes(lancs, ano, mes, hoje, fixas, mudancas=muda), ajustes,
        calendario.falta_pagar(lancs, ano, mes, hoje, fixas, previstos(ano, mes), ajustes, muda))
    cal = calendario.dias_do_mes(lancs, ano, mes, contas, hoje=hoje, previstos=previstos(ano, mes),
                                 esperados=esperados)
    falta = calendario.falta_pagar(lancs, ano, mes, hoje, fixas, previstos(ano, mes), ajustes, muda)
    fats = [] if conta else b.listar_faturas()
    itens = b.itens_fatura([f["id"] for f in fats]) if fats else []
    previstas = calendario.faturas_previstas(fats, itens, lancs)
    liquidos, menores = [], []
    for k in range(1, n + 1):
        a, m = somar_meses(ano, mes, k)
        p = calendario.projecao(lancs, a, m, hoje, fixas, previstos=previstos(a, m), so_recentes=True, mudancas=muda,
                                parcelas=calendario.parcelas_do_mes(fats, itens, a, m), faturas=previstas)
        if p is None:
            return None
        liquidos.append(((a, m), p["saldo_fim"]))
        menores.append(p["menor"])
    saldo, menor = _mes_de_hoje(cal, hoje, esperados, previstos(ano, mes),
                                [{**p, "paga": bool(f["pagamentos"])} for f, p in zip(fats, previstas)],
                                falta["dia_a_dia"] if falta else 0.0)
    return {"modo": cal.get("modo"), "saldo": saldo, "menor_hoje": menor, "liquidos": liquidos, "menores": menores}


def aplicar(liquidos, saldo, valor, parcelas, primeira, mes_hoje, menores=None, menor_hoje=None):
    """{"parcela", "inicio": saldo no fim do mês de hoje já com a compra, "meses": [{"mes", "sem", "com", "parcela",
    "menor", "menor_sem", "dia"}], "primeiro_negativo": mês ou None, "sem_negativo": idem sem a compra, "pior"}.
    "menor" é o saldo no pior dia do mês, com a parcela já paga (não se sabe em que dia ela cai). O mês de hoje só
    aparece se a primeira parcela é nele."""
    centavos = round(valor * 100)
    cada = centavos // parcelas
    quanto = {somar_meses(*primeira, k): (cada if k < parcelas - 1 else centavos - cada * (parcelas - 1)) / 100
              for k in range(parcelas)}
    sem, com = saldo, saldo - quanto.get(mes_hoje, 0.0)
    inicio, linhas = round(com, 2), []
    if menor_hoje and mes_hoje in quanto:
        dia, menor = menor_hoje
        linhas.append({"mes": mes_hoje, "sem": round(sem, 2), "com": inicio, "parcela": quanto[mes_hoje], "dia": dia,
                       "menor_sem": round(menor, 2), "menor": round(menor - quanto[mes_hoje], 2)})
    for n, (mes, liquido) in enumerate(liquidos):
        parcela = quanto.get(mes, 0.0)
        dia, menor = menores[n] if menores else (None, liquido)
        antes_sem, antes_com = sem, com - parcela
        sem, com = sem + liquido, antes_com + liquido
        linhas.append({"mes": mes, "sem": round(sem, 2), "com": round(com, 2), "parcela": parcela, "dia": dia,
                       "menor_sem": round(antes_sem + menor, 2), "menor": round(antes_com + menor, 2)})

    def primeiro(campo):
        return next((x["mes"] for x in linhas if x[campo] < 0), None)

    return {"parcela": cada / 100, "inicio": inicio, "meses": linhas, "primeiro_negativo": primeiro("menor"),
            "sem_negativo": primeiro("menor_sem"), "pior": min(linhas, key=lambda x: x["menor"])}


def simular(previsao, valor, parcelas, primeira, mes_hoje, saldo=None):
    """aplicar() sobre o que base() devolveu. `saldo`: o fim do mês de hoje que a pessoa digitou (a diferença vale
    para o mês inteiro)."""
    saldo = previsao["saldo"] if saldo is None else saldo
    dia, menor = previsao["menor_hoje"]
    return aplicar(previsao["liquidos"], saldo, valor, parcelas, primeira, mes_hoje, previsao["menores"],
                   (dia, menor + saldo - previsao["saldo"]))
