"""Faturas de cartão INVENTADAS (nomes, lojas e valores fictícios) para testar o leitor genérico.
Imitam faturas com vários cartões (titular + adicionais), numa coluna e em duas colunas."""
from fpdf import FPDF

CARTOES = [
    ("1111", "TITULAR FICTICIO", [("15/12", "MERCADO EXEMPLO", "", "245,90"), ("16/12", "POSTO FICTICIO", "", "180,00"),
                                  ("18/12", "LOJA INVENTADA", "03/10", "99,90"), ("20/12", "ESTORNO LOJA INVENTADA", "", "-15,00")]),
    ("2222", "ADICIONAL UM", [("10/12", "PADARIA TESTE", "", "32,50"), ("12/12", "FARMACIA EXEMPLO", "", "57,80"),
                              ("22/12", "STREAMING FICTICIO", "", "39,90")]),
    ("3333", "ADICIONAL DOIS", [("05/12", "RESTAURANTE MODELO", "", "128,40"), ("08/12", "LIVRARIA FICTICIA", "02/04", "75,00"),
                                ("28/12", "APP DE TRANSPORTE", "", "23,75")]),
]
FUTURAS = [("LOJA INVENTADA", "04/10", "99,90"), ("LIVRARIA FICTICIA", "03/04", "75,00")]


def _v(txt):
    return float(txt.replace(".", "").replace(",", "."))


def soma_cartao(itens):
    return round(sum(_v(v) for *_, v in itens), 2)


TOTAL = round(sum(soma_cartao(i) for _, _, i in CARTOES), 2)


def _br(x):
    return f"{x:,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")


def _cabecalho(pdf):
    pdf.set_font("Helvetica", "B", 12)
    pdf.cell(0, 7, "CAIXA - Fatura do Cartao de Credito (EXEMPLO FICTICIO)", new_x="LMARGIN", new_y="NEXT")
    pdf.set_font("Helvetica", size=10)
    for l in ("Vencimento: 10/01/2027", "Data de fechamento: 02/01/2027", f"Total desta fatura R$ {_br(TOTAL)}",
              "Pagamento minimo R$ 150,00", "Limite total de credito 8.000,00"):
        pdf.cell(0, 6, l, new_x="LMARGIN", new_y="NEXT")
    pdf.ln(3)


def _bloco_linhas(final, nome, itens):
    linhas = [f"CARTAO 5555 XXXX XXXX {final} - {nome}", "Data Descricao Parcela Valor R$"]
    for d, desc, parc, v in itens:
        linhas.append((d, desc, parc, v))
    linhas.append(f"Total do cartao final {final} {_br(soma_cartao(itens))}")
    return linhas


def uma_coluna():
    pdf = FPDF()
    pdf.add_page()
    _cabecalho(pdf)
    pdf.cell(0, 6, "Pagamento recebido 05/12 -1.020,00", new_x="LMARGIN", new_y="NEXT")
    for final, nome, itens in CARTOES:
        for l in _bloco_linhas(final, nome, itens):
            if isinstance(l, str):
                pdf.set_font("Helvetica", "B" if l.startswith("CARTAO") else "", 10)
                pdf.cell(0, 6, l, new_x="LMARGIN", new_y="NEXT")
            else:
                pdf.set_font("Helvetica", size=10)
                d, desc, parc, v = l
                y = pdf.get_y()
                pdf.set_xy(10, y); pdf.cell(20, 6, d)
                pdf.cell(90, 6, desc); pdf.cell(25, 6, parc)
                pdf.cell(40, 6, v, align="R", new_x="LMARGIN", new_y="NEXT")
        pdf.ln(2)
    pdf.set_font("Helvetica", "B", 10)
    pdf.cell(0, 6, "Compras parceladas - proximas faturas", new_x="LMARGIN", new_y="NEXT")
    pdf.set_font("Helvetica", size=10)
    for desc, parc, v in FUTURAS:
        pdf.cell(0, 6, f"10/02 {desc} {parc} {v}", new_x="LMARGIN", new_y="NEXT")
    return bytes(pdf.output())


def duas_colunas():
    """Como a fatura do Itaú: lançamentos na coluna da esquerda e da direita; o bloco do 2º cartão começa
    na esquerda e continua na direita; no fim da direita, parcelas das próximas faturas (não contam)."""
    pdf = FPDF()
    pdf.add_page()
    _cabecalho(pdf)
    todas = []
    for final, nome, itens in CARTOES:
        todas += _bloco_linhas(final, nome, itens)
    todas += ["Compras parceladas - proximas faturas"] + [("10/02", d, p, v) for d, p, v in FUTURAS]
    metade = 10  # quebra no meio do 2º cartão
    y0 = pdf.get_y() + 2
    for col, linhas in ((0, todas[:metade]), (1, todas[metade:])):
        x = 10 if col == 0 else 110
        y = y0
        for l in linhas:
            pdf.set_xy(x, y)
            if isinstance(l, str):
                pdf.set_font("Helvetica", "B", 8)
                pdf.cell(95, 5, l)
            else:
                pdf.set_font("Helvetica", size=8)
                d, desc, parc, v = l
                pdf.cell(11, 5, d); pdf.cell(50, 5, desc); pdf.cell(12, 5, parc); pdf.cell(20, 5, v, align="R")
            y += 5
    return bytes(pdf.output())


if __name__ == "__main__":
    open("/tmp/gen/caixa-1col.pdf", "wb").write(uma_coluna())
    open("/tmp/gen/caixa-2col.pdf", "wb").write(duas_colunas())
