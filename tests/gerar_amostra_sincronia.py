"""Gera os arquivos inventados que o teste do celular usa para conferir que PC e celular concordam."""
import sys, tempfile
from pathlib import Path
RAIZ = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(RAIZ))
import levar_celular, sincronia
from db import Banco

with tempfile.TemporaryDirectory() as d:
    b = Banco(Path(d) / "pc.db")
    with b._conexao() as con:
        cid = lambda n, t="saida": con.execute("SELECT id FROM categorias WHERE nome=? AND tipo=?", (n, t)).fetchone()[0]
        con.execute("INSERT INTO contas (nome, banco, saldo_centavos, saldo_data) VALUES ('Banco Inventado','Inventado',10000,'2026-05-31')")
        for dia, desc, v, tipo, cat in [(5, "SALÁRIO INVENTADO", 3000, "entrada", "Salário"), (7, "PADARIA INVENTADA", 12, "saida", "Lazer"),
                                        (7, "PADARIA INVENTADA", 12, "saida", "Alimentação"), (9, "Água & cia \"X\"", 89.9, "saida", "Moradia")]:
            con.execute("INSERT INTO lancamentos (data, descricao, valor_centavos, tipo, categoria_id, conta_id, fixa) VALUES (?,?,CAST(ROUND(? * 100) AS INTEGER),?,?,1,?)",
                        (f"2026-05-{dia:02d}", desc, v, tipo, cid(cat, tipo), 2 if v == 89.9 else None))
        con.execute("INSERT INTO faturas (banco, cartao, vencimento, emissao, total_fatura_centavos, total_lancamentos_centavos) VALUES ('Inventado','1234','2026-05-10','2026-05-03',5000,5000)")
        con.execute("INSERT INTO fatura_itens (fatura_id, data, descricao, valor_centavos, categoria_id) VALUES (1,'2026-04-20','LOJA INVENTADA',5000,?)", (cid("Lazer"),))
        con.execute("INSERT INTO orcamento (categoria_id, valor_centavos) VALUES (?, 30000)", (cid("Lazer"),))
        con.execute("INSERT INTO metas (nome, alvo_centavos, inicial_centavos, criada) VALUES ('Viagem inventada', 100000, 5000, '2026-05-01')")
        con.execute("INSERT INTO calculadora (tipo, nome, valor_centavos, criado) VALUES ('conta','Aluguel inventado',90000,'2026-05-01')")
        con.execute("INSERT INTO previstos (data, descricao, valor_centavos, tipo, conta_id) VALUES ('2026-06-02','Presente',4000,'saida',1)")
        con.execute("INSERT OR REPLACE INTO config VALUES ('ancoras_1', '[[\"2026-05-31\", 100]]')")
    destino = RAIZ / "app-android/test/amostras"
    with b._conexao() as con:
        (destino / "sinc_levar.mfbk").write_bytes(levar_celular.gerar(con, "senha-teste"))
        (destino / "sinc_pc.mfsync").write_bytes(sincronia.sincronizar(con, None, "senha-teste")[0])
