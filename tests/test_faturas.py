import sys
from datetime import date
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from db import Banco  # noqa: E402
from faturas import Fatura, ItemFatura, e_fatura  # noqa: E402


@pytest.fixture
def b(tmp_path):
    return Banco(tmp_path / "t.db")


def _fatura(venc=date(2026, 3, 1)):
    f = Fatura("Itaú", "1234", venc, date(2026, 2, 22), 100.0, 130.0)
    f.itens = [
        ItemFatura(date(2026, 2, 8), "Steam", 50.0),
        ItemFatura(date(2026, 2, 4), "AMAZON BR DIGITAL", 29.9, "01/12"),
        ItemFatura(date(2026, 2, 20), "DISCORD* NITROMONTHLY", 50.1, internacional=True),
    ]
    return f


def test_salvar_e_ler_fatura(b):
    fid, substituiu = b.salvar_fatura(_fatura())
    assert not substituiu
    assert [f["vencimento"] for f in b.listar_faturas(2026, 3)] == ["2026-03-01"]
    assert b.listar_faturas(2026, 4) == []
    itens = b.itens_fatura([fid])
    assert {i["descricao"]: i["categoria"] for i in itens} == {
        "Steam": "Jogos", "AMAZON BR DIGITAL": "Compras", "DISCORD* NITROMONTHLY": "Assinaturas"}
    assert 2026 in b.anos_disponiveis()


def test_reimportar_substitui_e_mantem_categoria_editada(b):
    fid, _ = b.salvar_fatura(_fatura())
    lazer = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Lazer")
    amazon = next(i for i in b.itens_fatura([fid]) if i["descricao"] == "AMAZON BR DIGITAL")
    b.mudar_categoria_item_fatura(amazon["id"], lazer)
    fid2, substituiu = b.salvar_fatura(_fatura())
    assert substituiu and len(b.listar_faturas()) == 1
    itens = b.itens_fatura([fid2])
    assert len(itens) == 3
    assert next(i for i in itens if i["descricao"] == "AMAZON BR DIGITAL")["categoria"] == "Lazer"


def test_categoria_usada_em_fatura_nao_exclui(b):
    b.salvar_fatura(_fatura())
    jogos = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Jogos")
    with pytest.raises(ValueError):
        b.excluir_categoria(jogos)


def test_reconhece_texto_de_fatura():
    assert e_fatura("Total desta fatura 10,00\nLançamentos: compras e saques")
    assert e_fatura("Totaldestafatura 10,00\nLançamentos:compras esaques")
    assert not e_fatura("Data Lançamentos Razão Social")


# ------------------------------------------------------------- leitor genérico
import faturas  # noqa: E402

NUBANK_FALSO = """Olá, Bia
Esta é a sua fatura de dezembro
Data de vencimento: 15 DEZ 2026
Fechamento em 08 DEZ 2026
Total a pagar R$ 1.234,56
Cartão final 5678
nu pagamentos s.a.
TRANSAÇÕES DE 08 NOV A 08 DEZ
10 NOV Pagamento recebido −R$ 900,00
12 NOV Uber *Trip R$ 23,50
15 NOV Padaria Bom Pao R$ 1.100,06
20 NOV Loja Exemplo - Parcela 2/5 R$ 120,00
25 NOV Estorno Loja Exemplo R$ 9,00
"""

SANTANDER_FALSO = """Santander SX Visa
Cartão 4321 XXXX XXXX 9876
Vencimento 10/01/2027   Emissão 02/01/2027
Total desta fatura 350,40
Data Descrição Parcela Valor
28/12 SALDO ANTERIOR 500,00
29/12 PAGAMENTO DE FATURA 500,00 -
15/12 MERCADO TESTE 200,00
18/12 ACADEMIA TOTALPASS 99,90
20/12 LOJA FICTICIA 03/10 60,50
22/12 linha estranha sem valor
23/12 CREDITO ANUIDADE 10,00-
"""


def test_generico_nubank_falso():
    f = faturas.ler_fatura_texto(NUBANK_FALSO)
    assert f.generica and f.banco == "Nubank" and f.cartao == "5678"
    assert f.vencimento == date(2026, 12, 15) and f.emissao == date(2026, 12, 8)
    descr = [i.descricao for i in f.itens]
    assert descr == ["Uber *Trip", "Padaria Bom Pao", "Loja Exemplo", "Estorno Loja Exemplo"]
    assert f.itens[0].data == date(2026, 11, 12)
    assert f.itens[1].valor == 1100.06
    assert f.itens[2].parcela == "02/05"
    assert f.itens[3].valor == -9.0
    assert f.total_fatura == 1234.56
    assert not f.avisos
    outra = faturas.ler_fatura_texto(NUBANK_FALSO.replace("1.234,56", "1.300,00"))
    assert outra.avisos and "diferente do total" in outra.avisos[0]


def test_generico_santander_falso_virada_de_ano():
    f = faturas.ler_fatura_texto(SANTANDER_FALSO)
    assert f.banco == "Santander" and f.cartao == "9876"
    assert f.vencimento == date(2027, 1, 10)
    assert [i.descricao for i in f.itens] == ["MERCADO TESTE", "ACADEMIA TOTALPASS", "LOJA FICTICIA", "CREDITO ANUIDADE"]
    assert f.itens[0].data == date(2026, 12, 15)  # compra de dezembro, fatura de janeiro
    assert f.itens[2].parcela == "03/10"
    assert f.itens[3].valor == -10.0
    assert round(f.soma_itens, 2) == 350.40 and not f.avisos


def test_generico_sem_lancamentos_da_erro():
    with pytest.raises(ValueError):
        faturas.ler_fatura_texto("Fatura qualquer\nVencimento 10/01/2027\nSem nada aqui")


def _pdf(texto):
    from fpdf import FPDF
    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Helvetica", size=10)
    for linha in texto.splitlines():
        pdf.cell(0, 6, linha.replace("−", "-").replace("Ç", "C").replace("Õ", "O"), new_x="LMARGIN", new_y="NEXT")
    return bytes(pdf.output())


def test_ler_fatura_pdf_usa_generico_para_outro_banco():
    f = faturas.ler_fatura(_pdf(SANTANDER_FALSO))
    assert f.generica and f.banco == "Santander" and len(f.itens) == 4


def test_generico_linha_com_dolar_e_outra_coluna():
    texto = ("Banco Inter\nVencimento: 05/02/2027\n"
             "10/01 STEAM GAMES US$ 10,00 R$ 52,30\n"
             "12/01 LOJA DUAS COLUNAS 26,75 Esses são os seus limites 13.930,00\n"
             "14/01 MERCADO*LIVRE09/10 1.249,90 Compras parceladas\n")
    f = faturas.ler_fatura_texto(texto)
    assert f.banco == "Inter"
    assert [(i.descricao, i.valor, i.parcela, i.internacional) for i in f.itens] == [
        ("STEAM GAMES", 52.30, "", True), ("LOJA DUAS COLUNAS", 26.75, "", False),
        ("MERCADO*LIVRE", 1249.90, "09/10", False)]


def test_fatura_com_tres_cartoes_uma_e_duas_colunas():
    import faturas_falsas as FF
    for pdf in (FF.uma_coluna(), FF.duas_colunas()):
        f = faturas.ler_fatura(pdf)
        assert f.banco == "Caixa" and f.cartoes == ["1111", "2222", "3333"]
        assert f.soma_itens == FF.TOTAL == f.total_fatura and not f.avisos
        assert "LOJA INVENTADA" in [i.descricao for i in f.itens if i.parcela == "03/10"]
        assert not any(i.parcela == "04/10" for i in f.itens)  # parcela da próxima fatura fica de fora
        partes = faturas.dividir_por_cartao(f)
        assert [(p.cartao, len(p.itens)) for p in partes] == [("1111", 4), ("2222", 3), ("3333", 3)]
        assert round(sum(p.total_fatura for p in partes), 2) == FF.TOTAL
        assert [p.total_lancamentos for p in partes] == [FF.soma_cartao(i) for _, _, i in FF.CARTOES]


def test_dividir_fatura_de_um_cartao_nao_muda():
    f = faturas.ler_fatura_texto(SANTANDER_FALSO)
    assert faturas.dividir_por_cartao(f) == [f]
