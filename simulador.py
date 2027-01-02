"""Simulador de compra ("Posso comprar?"): o saldo dos próximos meses sem e com uma compra parcelada.

Usa a mesma conta do Calendário (como o mês de hoje fecha e depois a projeção de cada mês). Não grava nada."""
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


def base(b, hoje, n=MESES_VISTOS, conta=None):
    """{"modo", "saldo": como o mês de hoje deve fechar, "liquidos": [((ano, mes), entra menos sai)]}.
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
    liquidos = []
    for k in range(1, n + 1):
        a, m = somar_meses(ano, mes, k)
        p = calendario.projecao(lancs, a, m, hoje, fixas, previstos=previstos(a, m), so_recentes=True, mudancas=muda,
                                parcelas=calendario.parcelas_do_mes(fats, itens, a, m))
        if p is None:
            return None
        liquidos.append(((a, m), p["saldo_fim"]))
    # o dia a dia que ainda deve sair até o fim deste mês também conta
    dia_a_dia = falta["dia_a_dia"] if falta else 0.0
    return {"modo": cal.get("modo"), "saldo": round(cal["saldo_previsto_fim"] - dia_a_dia, 2), "liquidos": liquidos}


def aplicar(liquidos, saldo, valor, parcelas, primeira, mes_hoje):
    """{"parcela", "inicio": saldo no fim do mês de hoje já com a compra, "meses": [{"mes", "sem", "com",
    "parcela"}], "primeiro_negativo": mês ou None (só quando é por causa da compra ou com ela), "pior"}."""
    centavos = round(valor * 100)
    cada = centavos // parcelas
    quanto = {somar_meses(*primeira, k): (cada if k < parcelas - 1 else centavos - cada * (parcelas - 1)) / 100
              for k in range(parcelas)}
    sem, com = saldo, saldo - quanto.get(mes_hoje, 0.0)
    inicio, linhas = round(com, 2), []
    for mes, liquido in liquidos:
        sem += liquido
        com += liquido - quanto.get(mes, 0.0)
        linhas.append({"mes": mes, "sem": round(sem, 2), "com": round(com, 2), "parcela": quanto.get(mes, 0.0)})
    return {"parcela": cada / 100, "inicio": inicio, "meses": linhas,
            "primeiro_negativo": next((x["mes"] for x in linhas if x["com"] < 0), None),
            "pior": min(linhas, key=lambda x: x["com"])}
