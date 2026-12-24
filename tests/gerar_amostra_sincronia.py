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
        con.execute("INSERT INTO contas (nome, banco, saldo, saldo_data) VALUES ('Banco Inventado','Inventado',100,'2026-05-31')")
        for dia, desc, v, tipo, cat in [(5, "SALÁRIO INVENTADO", 3000, "entrada", "Salário"), (7, "PADARIA INVENTADA", 12, "saida", "Lazer"),
                                        (7, "PADARIA INVENTADA", 12, "saida", "Alimentação"), (9, "Água & cia \"X\"", 89.9, "saida", "Moradia")]:
            con.execute("INSERT INTO lancamentos (data, descricao, valor, tipo, categoria_id, conta_id, fixa) VALUES (?,?,?,?,?,1,?)",
                        (f"2026-05-{dia:02d}", desc, v, tipo, cid(cat, tipo), 2 if v == 89.9 else None))
        con.execute("INSERT INTO faturas (banco, cartao, vencimento, emissao, total_fatura, total_lancamentos) VALUES ('Inventado','1234','2026-05-10','2026-05-03',50,50)")
        con.execute("INSERT INTO fatura_itens (fatura_id, data, descricao, valor, categoria_id) VALUES (1,'2026-04-20','LOJA INVENTADA',50,?)", (cid("Lazer"),))
        con.execute("INSERT INTO orcamento (categoria_id, valor) VALUES (?, 300)", (cid("Lazer"),))
        con.execute("INSERT INTO metas (nome, alvo, inicial, criada) VALUES ('Viagem inventada', 1000, 50, '2026-05-01')")
        con.execute("INSERT INTO calculadora (tipo, nome, valor, criado) VALUES ('conta','Aluguel inventado',900,'2026-05-01')")
        con.execute("INSERT INTO previstos (data, descricao, valor, tipo, conta_id) VALUES ('2026-06-02','Presente',40,'saida',1)")
        con.execute("INSERT OR REPLACE INTO config VALUES ('ancoras_1', '[[\"2026-05-31\", 100]]')")
    destino = RAIZ / "app-android/test/amostras"
    with b._conexao() as con:
        (destino / "sinc_levar.mfbk").write_bytes(levar_celular.gerar(con, "senha-teste"))
        (destino / "sinc_pc.mfsync").write_bytes(sincronia.sincronizar(con, None, "senha-teste")[0])
