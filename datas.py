"""Em que dia do mês uma conta costuma cair: dia fixo (no fim de semana ou feriado, o banco empurra ou
antecipa), N-ésimo dia útil (salário, tarifa) ou dia da semana certo (a 2ª terça do mês)."""
import calendar
import statistics
from datetime import date, timedelta
from functools import lru_cache

SEMANAS = ("segunda", "terça", "quarta", "quinta", "sexta", "sábado", "domingo")


def _pascoa(ano):
    a, b, c = ano % 19, ano // 100, ano % 100
    d, e = b // 4, b % 4
    g = (8 * b + 13) // 25
    h = (19 * a + b - d - g + 15) % 30
    i, k = c // 4, c % 4
    l = (32 + 2 * e + 2 * i - h - k) % 7
    m = (a + 11 * h + 19 * l) // 433
    mes = (h + l - 7 * m + 90) // 25
    return date(ano, mes, (h + l - 7 * m + 33 * mes + 19) % 32)


@lru_cache(maxsize=64)
def feriados(ano):
    """Dias em que o banco não funciona no país todo (sem os da cidade)."""
    p = _pascoa(ano)
    fixos = ((1, 1), (4, 21), (5, 1), (9, 7), (10, 12), (11, 2), (11, 15), (11, 20), (12, 25))
    return {date(ano, m, d) for m, d in fixos} | {p + timedelta(days=n) for n in (-48, -47, -2, 60)}


def util(d):
    return d.weekday() < 5 and d not in feriados(d.year)


def _fixo(ano, mes, dia, passo):
    d = date(ano, mes, min(dia, calendar.monthrange(ano, mes)[1]))
    x = d
    while passo and not util(x):
        x += timedelta(days=passo)
    return x if x.month == mes else d


def _nesimo_util(ano, mes, n):
    uteis = [d for d in (date(ano, mes, i) for i in range(1, calendar.monthrange(ano, mes)[1] + 1)) if util(d)]
    return uteis[n - 1]


def _nesima_semana(ano, mes, n, semana):
    """n = 1 a 4, ou -1 para a última."""
    dias = [date(ano, mes, i) for i in range(1, calendar.monthrange(ano, mes)[1] + 1)]
    dias = [d for d in dias if d.weekday() == semana]
    return dias[n - 1 if n > 0 else n]


def _regras(datas):
    """(prioridade, função(ano, mes) -> date, explicação)."""
    for dia in sorted({d.day for d in datas}):
        yield 0, lambda a, m, dia=dia: _fixo(a, m, dia, 0), f"todo dia {dia}"
    meio = round(statistics.median(d.day for d in datas))
    perto = sorted({x for d in datas for x in range(d.day - 3, d.day + 4) if 1 <= x <= 31},
                   key=lambda x: abs(x - meio))
    for passo, texto in ((1, "ou o próximo dia útil"), (-1, "ou o dia útil antes")):
        for dia in perto:
            yield 1, lambda a, m, dia=dia, passo=passo: _fixo(a, m, dia, passo), f"dia {dia}, {texto}"
    for n in range(1, 11):
        yield 2, lambda a, m, n=n: _nesimo_util(a, m, n), f"{n}º dia útil"
    for semana in sorted({d.weekday() for d in datas}):
        for n in (1, 2, 3, 4, -1):
            nome = SEMANAS[semana]
            fem = semana < 5
            qual = ("última" if fem else "último") if n < 0 else f"{n}{'ª' if fem else 'º'}"
            yield 3, lambda a, m, n=n, s=semana: _nesima_semana(a, m, n, s), f"{qual} {nome} do mês"


def dia_costume(datas, ano, mes):
    """(dia do mês em (ano, mes), explicação ou ""). Vale a regra que explica mais datas (pelo menos 3 e 60%
    delas); sem regra, o dia do meio."""
    meio = min(calendar.monthrange(ano, mes)[1], max(1, round(statistics.median(d.day for d in datas))))
    if len(datas) < 3:
        return meio, ""
    melhor = None
    for prioridade, regra, texto in _regras(datas):
        acertos = sum(1 for d in datas if regra(d.year, d.month) == d)
        nota = (acertos, -prioridade)
        if acertos >= 3 and acertos >= 0.6 * len(datas) and (melhor is None or nota > melhor[0]):
            melhor = nota, regra, texto
    if not melhor:
        return meio, ""
    return melhor[1](ano, mes).day, melhor[2]
