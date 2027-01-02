import sys
from datetime import date
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import levar_celular  # noqa: E402
from db import Banco  # noqa: E402


def test_arquivo_para_celular(tmp_path):
    b = Banco(tmp_path / "f.db")
    cats = {c["nome"]: c["id"] for c in b.listar_categorias("saida")}
    b.criar_lancamento(date(2026, 12, 1), "PIX ENVIADO MARIA", 50, "saida", cats["Mercado"])
    with b._conexao() as con:
        con.execute("INSERT INTO metas (nome, alvo_centavos, inicial_centavos, usar_poupanca, criada) VALUES ('Viagem', 100000, 10000, 0, '2026-01-01')")
        con.execute("INSERT INTO calculadora (tipo, nome, valor_centavos, criado) VALUES ('destino', 'Reserva', 20000, '2026-12-01')")
        arq = levar_celular.gerar(con, "segredo1")
    assert arq[:5] == b"MFBK1"
    d = levar_celular.decifrar(arq, "segredo1")
    assert d["versao"] == 3
    assert d["lancamentos"][0]["descricao"] == "PIX ENVIADO MARIA"
    assert {"chave", "forma", "pessoa", "conta_id"} <= set(d["lancamentos"][0])
    assert d["metas"][0]["guardado"] == 100
    assert d["calculadora"][0]["tipo"] == "extra"
    assert any(c["interna"] for c in d["categorias"])
    with pytest.raises(Exception):
        levar_celular.decifrar(arq, "errada")
    with pytest.raises(ValueError):
        levar_celular.gerar(None, "123")


def test_o_arquivo_leva_contas_a_pagar_ajustes_nomes_juntos_e_calculadora_completa(tmp_path):
    from datetime import date

    import contas_pagar
    from db import Banco
    b = Banco(tmp_path / "f.db")
    conta = contas_pagar.salvar(b, "Internet", 100, date(2026, 6, 10))
    contas_pagar.pagar(b, conta, "2026-06", date(2026, 6, 10), 100, "banco")
    b.definir_config("categorias_fixas", '["Moradia"]')
    b.juntar_nomes("ALFA", "ALFA LTDA")
    b.definir_config("sinc_senha", "nao pode sair daqui")
    b.salvar_item_calculadora("conta", "Aluguel", 900, dia=5)
    b.salvar_item_calculadora("destino", "Reserva", 100, grupo=b.GRUPOS_DESTINO[0])
    with b._conexao() as con:
        d = levar_celular.dados_para_celular(con)
    chaves = {c["chave"] for c in d["config"]}
    assert {f"pagar_{conta}", f"pago_{conta}_2026-06", "categorias_fixas", "nomes_juntos"} <= chaves
    assert not any(c.startswith("sinc_") for c in chaves)
    calc = {c["nome"]: (c["tipo"], c["dia"], c["grupo"]) for c in d["calculadora"]}
    assert calc == {"Aluguel": ("conta", 5, None), "Reserva": ("extra", None, b.GRUPOS_DESTINO[0])}
