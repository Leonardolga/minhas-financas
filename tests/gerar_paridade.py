"""Os dois programas têm que mostrar os mesmos números. Este arquivo gera dados inventados e os totais que o
programa do PC calcula; o app novo lê o mesmo arquivo e confere (app-android/test/paridade_test.dart).
Depois de mudar uma regra de soma: python3 tests/gerar_paridade.py"""
import json
import sys
import tempfile
from datetime import date
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(RAIZ))
import analise  # noqa: E402
import db  # noqa: E402
from faturas import Fatura, ItemFatura  # noqa: E402

DESTINO = RAIZ / "app-android" / "test" / "amostras" / "paridade.json"

LANCAMENTOS = [  # data, descrição, valor, tipo, categoria
    ("2026-09-05", "SALARIO", 4000, "entrada", "Salário"),
    ("2026-09-10", "PADARIA EXEMPLO", 45.90, "saida", "Mercado"),
    ("2026-09-12", "APLICACAO CDB", 500, "saida", "Aplicação"),
    ("2026-10-05", "SALARIO", 4000, "entrada", "Salário"),
    ("2026-10-06", "PAGAMENTO DE FATURA", 430, "saida", "Cartão de crédito"),  # outro cartão, sem banco
    ("2026-10-08", "PAGAMENTO DE FATURA", 1900, "saida", "Cartão de crédito"),  # o da fatura importada
    ("2026-10-09", "RESGATE CDB", 200, "entrada", "Resgate"),
    ("2026-10-20", "POUPANCA", 300, "saida", "Poupança"),
    ("2026-11-05", "SALARIO", 4000, "entrada", "Salário"),
    ("2026-11-07", "PAGTO FATURA", 900, "saida", "Cartão de crédito"),  # fatura paga em duas vezes
    ("2026-11-09", "PAGTO FATURA", 1000, "saida", "Cartão de crédito"),
    ("2026-11-15", "BOLETO PORTOSEG", 80, "saida", "Cartão de crédito"),
    ("2026-11-25", "FATURA PAGA ITAU", 600, "saida", "Cartão de crédito"),  # a de dezembro, paga adiantada
    ("2026-12-05", "SALARIO", 4000, "entrada", "Salário"),
    ("2026-12-10", "FARMACIA EXEMPLO", 70.25, "saida", "Farmácia"),
]
FATURAS = [  # vencimento, boleto, [(data, descrição, valor, categoria)]
    ("2026-10-08", 1900, [("2026-09-15", "LOJA MODELO", 1500, "Compras"), ("2026-09-20", "MERCADO MODELO", 400, "Mercado")]),
    ("2026-11-08", 1900, [("2026-10-15", "LOJA MODELO", 1900, "Compras")]),
    ("2026-12-01", 600, [("2026-11-15", "CINEMA MODELO", 600, "Lazer")]),
]
MESES = [(2026, m) for m in (9, 10, 11, 12)]


def gerar():
    with tempfile.TemporaryDirectory() as pasta:
        b = db.Banco(Path(pasta) / "f.db")
        ids = {(c["nome"], c["tipo"]): c["id"] for c in b.listar_categorias()}
        for data, desc, valor, tipo, cat in LANCAMENTOS:
            b.criar_lancamento(date.fromisoformat(data), desc, valor, tipo, ids[(cat, tipo)])
        for venc, boleto, itens in FATURAS:
            v = date.fromisoformat(venc)
            gasto = sum(i[2] for i in itens)
            f = Fatura("Itaú", "1111", v, v, boleto, gasto,
                       itens=[ItemFatura(date.fromisoformat(d), n, x) for d, n, x, _ in itens])
            b.salvar_fatura(f, categorias=[ids[(c, "saida")] for *_, c in itens])
        df = analise.para_dataframe(b.lancamentos_com_faturas())
        esperado = {}
        for ano, mes in MESES:
            t = analise.totais(df, ano, mes)
            do_mes = df[(df["ano"] == ano) & (df["mes"] == mes) & (df["tipo"] == "saida")]
            esperado[f"{ano}-{mes:02d}"] = {
                "entradas": round(float(t["entradas"]), 2), "saidas": round(float(t["saidas"]), 2),
                "categorias": {c: round(float(v), 2) for c, v in do_mes.groupby("categoria")["valor"].sum().items()}}
    return {"lancamentos": LANCAMENTOS, "faturas": FATURAS, "esperado": esperado}


def texto():
    return json.dumps(gerar(), ensure_ascii=False, indent=1) + "\n"


if __name__ == "__main__":
    DESTINO.parent.mkdir(parents=True, exist_ok=True)
    DESTINO.write_text(texto(), encoding="utf-8")
    print(DESTINO)
