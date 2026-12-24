from datetime import date

from datas import dia_costume


def test_dia_fixo_dia_util_e_dia_da_semana():
    assert dia_costume([date(2026, m, 6) for m in (7, 8, 9, 10)], 2027, 1) == (6, "todo dia 6")
    # dia 20, antecipado quando cai no fim de semana ou feriado
    pagos = [date(2026, 8, 20), date(2026, 9, 18), date(2026, 10, 20), date(2026, 11, 19)]
    assert dia_costume(pagos, 2026, 12) == (18, "dia 20, ou o dia útil antes")
    tarifa = [date(2026, 6, 2), date(2026, 7, 2), date(2026, 8, 4), date(2026, 9, 2), date(2026, 11, 4)]
    assert dia_costume(tarifa, 2027, 1) == (5, "2º dia útil")
    tercas = [date(2026, 7, 14), date(2026, 8, 11), date(2026, 9, 8), date(2026, 10, 13)]
    assert dia_costume(tercas, 2027, 1) == (12, "2ª terça do mês")
    assert dia_costume([date(2026, 7, 3), date(2026, 8, 17), date(2026, 9, 25)], 2027, 1) == (17, "")
    assert dia_costume([date(2026, 7, 10), date(2026, 8, 12)], 2027, 1) == (11, "")
