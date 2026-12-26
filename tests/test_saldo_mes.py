"""O saldo que passa de um mês para o outro e o total guardado e investido (dados inventados)."""
from datetime import date

import calendario


def L(d, valor, tipo="saida", cat="Outras despesas", interna=0, conta=1):
    return {"data": d, "descricao": cat, "valor": valor, "tipo": tipo, "categoria": cat, "conta_id": conta,
            "pessoa": "", "interna": interna}


def test_sobra_de_novembro_e_dezembro_aparece_em_janeiro():
    ls = [L(date(2026, 11, 5), 3000, "entrada", "Salário"), L(date(2026, 11, 9), 2000),
          L(date(2026, 12, 5), 3000, "entrada", "Salário"), L(date(2026, 12, 9), 2000)]
    r = calendario.saldo_do_mes(ls, 2027, 1)
    assert (r["veio"], r["entrou"], r["saiu"], r["saldo"], r["modo"]) == (2000, 0, 0, 2000, "sobra")
    d = calendario.saldo_do_mes(ls, 2026, 12)
    assert (d["veio"], d["entrou"], d["saiu"], d["saldo"], d["outros"]) == (1000, 3000, 2000, 2000, 0)


def test_aplicar_e_resgatar_aparecem_separados_com_qualquer_configuracao():
    for interna in (0, 1):
        ls = [L(date(2026, 12, 1), 5000, "entrada", "Salário"),
              L(date(2026, 12, 2), 1000, cat="Aplicação", interna=interna),
              L(date(2026, 12, 3), 200, "entrada", "Resgate", interna=interna),
              L(date(2026, 12, 4), 70, cat="Transferência entre contas", interna=1)]
        r = calendario.saldo_do_mes(ls, 2026, 12)
        assert (r["entrou"], r["saiu"], r["aplicado"], r["resgatado"], r["saldo"], r["outros"]) == \
            (5000, 0, 1000, 200, 4200, 0)


def test_com_saldo_do_banco_a_conta_fecha():
    contas = [{"id": 1, "nome": "Banco Teste", "saldo": 500.0, "saldo_data": "2026-12-20"}]
    ls = [L(date(2026, 12, 5), 3000, "entrada", "Salário"), L(date(2026, 12, 9), 2600),
          L(date(2026, 12, 21), 100, conta=None)]  # em dinheiro: não sai da conta do banco
    r = calendario.saldo_do_mes(ls, 2026, 12, contas)
    assert (r["modo"], r["veio"], r["saldo"], r["outros"]) == ("conta", 100, 500, 100)
    assert round(r["veio"] + r["entrou"] - r["saiu"] + r["outros"], 2) == r["saldo"]


def test_total_guardado_soma_todos_os_meses_ate_o_escolhido():
    ls = [L(date(2026, 11, 2), 1000, cat="Aplicação"), L(date(2026, 12, 2), 1000, cat="Aplicação"),
          L(date(2026, 12, 9), 300, "entrada", "Resgate"), L(date(2026, 12, 10), 400, cat="Poupança"),
          L(date(2026, 12, 11), 50, cat="Provável poupança"), L(date(2027, 2, 1), 999, cat="Aplicação")]
    assert calendario.guardado(ls, 2027, 1) == {"investido": 1700, "poupanca": 450, "total": 2150}
    assert calendario.guardado(ls, 2026, 11)["total"] == 1000
