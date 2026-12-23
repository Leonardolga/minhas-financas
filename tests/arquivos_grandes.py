"""Extratos grandes e faturas longas INVENTADOS (nomes, lojas e valores fictícios), para testar o app com
arquivos do tamanho dos de verdade: um ano inteiro de conta e faturas de vários cartões em várias páginas.

Tudo é gerado de uma semente fixa, então os mesmos arquivos saem sempre iguais. `python tests/arquivos_grandes.py
<pasta>` grava os arquivos e o esperado.json usados também nos testes do celular (app-android/test/amostras/grandes).
"""
import json
import random
import sys
from datetime import date, timedelta
from pathlib import Path

from fpdf import FPDF

NOMES = ["FULANO DE TAL", "CICLANA EXEMPLO", "BELTRANO TESTE", "MARIA FICTICIA SOUZA", "JOAO INVENTADO",
         "ANA MODELO", "PEDRO DE MENTIRA", "LUCIA AMOSTRA", "CARLOS TESTADOR DA SILVA", "BIA FICTICIA"]
LOJAS = ["MERCADO EXEMPLO", "PADARIA MODELO", "POSTO FICTICIO", "FARMACIA TESTE", "RESTAURANTE INVENTADO",
         "LOJA DE ROUPAS EXEMPLO", "APP DE TRANSPORTE", "STREAMING FICTICIO", "ACADEMIA MODELO", "PET SHOP EXEMPLO",
         "LIVRARIA FICTICIA", "HORTIFRUTI AMOSTRA", "SAPATARIA TESTE", "CINEMA INVENTADO", "PIZZARIA MODELO"]
EMPRESAS = ["ENERGIA EXEMPLO SA", "AGUA FICTICIA", "INTERNET MODELO LTDA", "SEGURADORA TESTE SA", "ESCOLA INVENTADA"]
TITULAR = "PESSOA EXEMPLO DOS TESTES"
SALDO_INICIAL = 5000.00


def br(v, sinal=True):
    s = f"{abs(v):,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")
    return ("-" if v < 0 and sinal else "") + s


def _r(rnd, a, b):
    return round(rnd.uniform(a, b), 2)


# ------------------------------------------------------------------ extrato de um ano
def movimentos(semente=7, ano=2026):
    """Um ano de conta: ~5 lançamentos por dia (≈1.800). Lista de (data, tipo, nome, valor)."""
    rnd = random.Random(semente)
    movs, d = [], date(ano, 1, 1)
    while d.year == ano:
        if d.day == 5:
            movs.append((d, "salario", "EMPRESA FICTICIA LTDA", 6543.21))
        if d.day == 10:
            for e in EMPRESAS:
                movs.append((d, "boleto", e, -_r(rnd, 60, 450)))
        for _ in range(rnd.randint(2, 7)):
            t = rnd.random()
            if t < 0.45:
                movs.append((d, "debito", rnd.choice(LOJAS), -_r(rnd, 4, 380)))
            elif t < 0.75:
                movs.append((d, "pix_env", rnd.choice(NOMES), -_r(rnd, 10, 900)))
            elif t < 0.92:
                movs.append((d, "pix_rec", rnd.choice(NOMES), _r(rnd, 10, 700)))
            else:
                movs.append((d, "ted_rec", rnd.choice(NOMES), _r(rnd, 100, 2500)))
        d += timedelta(days=1)
    return movs


def com_saldo(movs):
    s, saida = SALDO_INICIAL, []
    for m in movs:
        s = round(s + m[3], 2)
        saida.append((*m, s))
    return saida


def descricao(tipo, nome):
    return {"salario": f"SALARIO {nome}", "boleto": f"PAGAMENTO BOLETO {nome}", "debito": f"COMPRA DEBITO {nome}",
            "pix_env": f"PIX ENVIADO {nome}", "pix_rec": f"PIX RECEBIDO {nome}", "ted_rec": f"TED RECEBIDA {nome}"}[tipo]


def ofx(movs):
    ms = com_saldo(movs)
    linhas = ["OFXHEADER:100", "<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS>",
              "<BANKACCTFROM><BANKID>0237</BANKID><BRANCHID>1234</BRANCHID><ACCTID>99999-9</ACCTID></BANKACCTFROM>",
              f"<BANKTRANLIST><DTSTART>{ms[0][0]:%Y%m%d}<DTEND>{ms[-1][0]:%Y%m%d}"]
    for i, (d, tipo, nome, v, _) in enumerate(ms):
        linhas.append(f"<STMTTRN><TRNTYPE>{'CREDIT' if v > 0 else 'DEBIT'}<DTPOSTED>{d:%Y%m%d}120000[-3:BRT]"
                      f"<TRNAMT>{v:.2f}<FITID>{i:06d}<MEMO>{descricao(tipo, nome)}</STMTTRN>")
    linhas += ["</BANKTRANLIST>", f"<LEDGERBAL><BALAMT>{ms[-1][4]:.2f}<DTASOF>{ms[-1][0]:%Y%m%d}</LEDGERBAL>",
               "</STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>"]
    return "\n".join(linhas)


def csv_inter(movs):
    """Inter: ';', do mais novo para o mais antigo, com saldo em cada linha."""
    ms = com_saldo(movs)
    hist = {"salario": "Pix recebido", "boleto": "Pagamento efetuado", "debito": "Compra no debito",
            "pix_env": "Pix enviado", "pix_rec": "Pix recebido", "ted_rec": "TED recebida"}
    l = ["Extrato Conta Corrente", "Conta ;12345678", f"Período ;01/01/{ms[0][0].year} a 31/12/{ms[0][0].year}",
         f"Saldo ;{br(ms[-1][4])}", "", "Data Lançamento;Histórico;Descrição;Valor;Saldo"]
    for d, tipo, nome, v, s in reversed(ms):
        l.append(f"{d:%d/%m/%Y};{hist[tipo]} ;{nome};{br(v)};{br(s)}")
    return "\n".join(l) + "\n"


def csv_c6(movs):
    l = ["\ufeffExtrato personalizado", "Nome: PESSOA EXEMPLO", "Agência: 1,Conta: 2", "",
         "Data Lançamento,Data Contábil,Título,Descrição,Entrada(R$),Saída(R$)"]
    for d, tipo, nome, v in movs:
        l.append(f"{d:%d/%m/%Y},{d:%d/%m/%Y},{descricao(tipo, nome)},X,{max(v, 0):.2f},{max(-v, 0):.2f}")
    return "\n".join(l) + "\n"


def csv_mercado_pago(movs):
    ms = com_saldo(movs)
    cred = sum(m[3] for m in ms if m[3] > 0)
    deb = sum(m[3] for m in ms if m[3] < 0)
    l = ["INITIAL_BALANCE;CREDITS;DEBITS;FINAL_BALANCE", f"{br(SALDO_INICIAL)};{br(cred)};{br(deb)};{br(ms[-1][4])}",
         "", "RELEASE_DATE;TRANSACTION_TYPE;REFERENCE_ID;TRANSACTION_NET_AMOUNT;PARTIAL_BALANCE"]
    for i, (d, tipo, nome, v, s) in enumerate(ms):
        l.append(f"{d:%d-%m-%Y};{descricao(tipo, nome)};{17000000000 + i};{br(v)};{br(s)}")
    return "\n".join(l) + "\n"


def csv_picpay(movs):
    l = ["Data,Hora,Tipo,Origem / Destino,Valor,Forma de pagamento"]
    for i, (d, tipo, nome, v) in enumerate(movs):
        l.append(f'{d:%Y-%m-%d},{i % 24:02d}:{i % 60:02d}:00,{descricao(tipo, nome).rsplit(" ", 1)[0]},{nome},"{br(v)}",Saldo')
    return "\n".join(l) + "\n"


def csv_nubank_conta(movs):
    l = ["Data,Valor,Identificador,Descrição"]
    for i, (d, tipo, nome, v) in enumerate(movs):
        l.append(f"{d:%d/%m/%Y},{v:.2f},id-{i:06d},{descricao(tipo, nome)}")
    return "\n".join(l) + "\n"


def csv_bradesco(movs):
    ms = com_saldo(movs)
    l = ["Extrato de: Ag: 1234 | Conta: 99999-9 | Entre 01/01/2026 e 31/12/2026",
         "Data;Histórico;Docto.;Crédito (R$);Débito (R$);Saldo (R$)"]
    for i, (d, tipo, nome, v, s) in enumerate(ms):
        l.append(f"{d:%d/%m/%Y};{descricao(tipo, nome)};{i};{br(v) if v > 0 else ''};{br(-v) if v < 0 else ''};{br(s)}")
    return "\n".join(l) + "\n"


def _pdf():
    pdf = FPDF()
    pdf.set_auto_page_break(False)
    pdf.set_font("Helvetica", size=8)
    return pdf


def pdf_itau(movs):
    """Como o PDF do Itaú: do mais novo para o mais antigo, linha de saldo no fim de cada dia, descrição longa
    quebrada em duas linhas e o título das colunas repetido em cada página."""
    ms = com_saldo(movs)
    pdf = _pdf()
    linhas = []
    por_dia = {}
    for m in ms:
        por_dia.setdefault(m[0], []).append(m)
    for d in sorted(por_dia, reverse=True):
        linhas.append(f"{d:%d/%m/%Y}   {br(por_dia[d][-1][4])}")
        for _, tipo, nome, v, _ in reversed(por_dia[d]):
            desc = descricao(tipo, nome)
            if len(desc) > 28:  # o Itaú quebra a descrição longa na linha de baixo
                corte = desc.rfind(" ", 0, 28)
                linhas.append(f"{d:%d/%m/%Y} {desc[:corte]} {br(v)}")
                linhas.append(desc[corte + 1:])
            else:
                linhas.append(f"{d:%d/%m/%Y} {desc} {br(v)}")
    linhas.append(f"31/12/{ms[0][0].year - 1}   {br(SALDO_INICIAL)}")
    topo = ["Itaú Unibanco - Extrato conta corrente (EXEMPLO FICTICIO)", TITULAR, "CPF: 000.000.000-00",
            f"Período de visualização: 01/01/{ms[0][0].year} até 31/12/{ms[0][0].year} Emitido em: 31/12/{ms[0][0].year} 10:00:00",
            "Lançamentos"]
    por_pagina = 62
    for p in range(0, len(linhas), por_pagina):
        pdf.add_page()
        y = 10
        for t in (topo if p == 0 else []) + ["Data Lançamentos Descrição Valor (R$) Saldo (R$)"]:
            pdf.set_xy(10, y)
            pdf.cell(0, 4, t)
            y += 4.2
        for t in linhas[p:p + por_pagina]:
            pdf.set_xy(10, y)
            pdf.cell(0, 4, t)
            y += 4.2
    pdf.set_xy(10, pdf.get_y() + 6)
    pdf.cell(0, 4, "Posição consolidada")
    return bytes(pdf.output())


def pdf_bb(movs):
    """Como o PDF do Banco do Brasil: histórico, linha da data/lote/documento/valor e o detalhe; saldo do dia;
    o título das colunas repetido em cada página (às vezes cortando um lançamento no meio)."""
    ms = com_saldo(movs)
    hist = {"salario": "Pix - Recebido", "boleto": "Pagamento de Boleto", "debito": "Compra com Cartão",
            "pix_env": "Pix - Enviado", "pix_rec": "Pix - Recebido", "ted_rec": "TED Crédito em Conta"}
    linhas = [f"00/00/0000 Saldo Anterior {br(SALDO_INICIAL, False)} (+)"]
    for i, (d, tipo, nome, v, s) in enumerate(ms):
        linhas.append(hist[tipo])
        linhas.append(f"{d:%d/%m/%Y} 14397 {100000 + i} {br(v, False)} ({'+' if v > 0 else '-'})")
        linhas.append(f"{d:%d/%m} {i % 24:02d}:{i % 60:02d} {nome}" if tipo != "boleto" else nome)
        if i + 1 == len(ms) or ms[i + 1][0] != d:
            linhas.append(f"{d:%d/%m/%Y} 13105 Saldo do dia {br(s, False)} ({'+' if s >= 0 else '-'})")
    linhas.append(f"31/12/{ms[0][0].year} S A L D O {br(ms[-1][4], False)} ({'+' if ms[-1][4] >= 0 else '-'})")
    pdf = _pdf()
    topo = ["Extrato de Conta Corrente", f"Cliente: {TITULAR}*",
            f"Período: 01/01 a 31/12/{ms[0][0].year} Agência: 1234-5 Conta: 67890-1", "Lançamentos"]
    por_pagina = 61  # não é múltiplo de 3: o corte de página cai no meio de lançamentos
    for p in range(0, len(linhas), por_pagina):
        pdf.add_page()
        y = 10
        for t in topo + ["Dia Lote Documento Histórico Valor"]:
            pdf.set_xy(10, y)
            pdf.cell(0, 4, t)
            y += 4.2
        for t in linhas[p:p + por_pagina]:
            pdf.set_xy(10, y)
            pdf.cell(0, 4, t)
            y += 4.2
    return bytes(pdf.output())


# ------------------------------------------------------------------ faturas longas com vários cartões
def itens_cartoes(semente=11, cartoes=("1111", "2222", "3333", "4444"), por_cartao=(70, 45, 30, 20), mes=11, ano=2026):
    """Itens de uma fatura: {final: [(data, loja, parcela 'NN/MM' ou '', valor)]}; alguns estornos."""
    rnd = random.Random(semente)
    saida = {}
    for final, n in zip(cartoes, por_cartao):
        itens = []
        for _ in range(n):
            d = date(ano, mes, rnd.randint(1, 28))
            loja = rnd.choice(LOJAS)
            parcela = ""
            if rnd.random() < 0.15:
                total = rnd.choice([2, 3, 4, 6, 10, 12])
                parcela = f"{rnd.randint(1, total):02d}/{total:02d}"
            v = _r(rnd, 5, 600)
            if rnd.random() < 0.04:
                loja, v = f"ESTORNO {loja}", -_r(rnd, 5, 80)
            itens.append((d, loja, parcela, v))
        itens.sort(key=lambda i: i[0])
        saida[final] = itens
    return saida


def soma(itens):
    return round(sum(i[3] for i in itens), 2)


def _linhas_fatura_generica(cartoes):
    linhas = []
    for k, (final, itens) in enumerate(cartoes.items()):
        nome = TITULAR if k == 0 else f"ADICIONAL {k} FICTICIO"
        linhas.append(f"CARTAO 5555 XXXX XXXX {final} - {nome}")
        for d, loja, parc, v in itens:
            linhas.append((f"{d:%d/%m}", loja, parc, br(v)))
        linhas.append(f"Total do cartao final {final} {br(soma(itens))}")
    linhas.append("Compras parceladas - proximas faturas")
    linhas += [("10/01", "LOJA FUTURA EXEMPLO", "02/05", "99,90"), ("10/01", "OUTRA FUTURA", "03/04", "45,00")]
    return linhas


def pdf_fatura_generica(cartoes, colunas=1):
    """Fatura de vários cartões em várias páginas, numa ou em duas colunas (como Caixa/Itaú)."""
    total = round(sum(soma(i) for i in cartoes.values()), 2)
    pdf = _pdf()
    linhas = _linhas_fatura_generica(cartoes)
    por_coluna = 52
    por_pagina = por_coluna * colunas
    for p in range(0, len(linhas), por_pagina):
        pdf.add_page()
        pdf.set_font("Helvetica", "B", 10)
        pdf.set_xy(10, 8)
        pdf.cell(0, 5, "CAIXA - Fatura do Cartao de Credito (EXEMPLO FICTICIO)")
        pdf.set_font("Helvetica", size=8)
        cab = ["Vencimento: 10/12/2026", "Data de fechamento: 02/12/2026", f"Total desta fatura R$ {br(total)}",
               "Pagamento minimo R$ 150,00"] if p == 0 else [f"Pagina {p // por_pagina + 1}"]
        y = 14
        for t in cab:
            pdf.set_xy(10, y)
            pdf.cell(0, 4, t)
            y += 4.2
        if p == 0:
            pdf.set_xy(10, y)
            pdf.cell(0, 4, "Pagamento recebido 05/11 -1.020,00")
            y += 4.2
        y0 = y + 2
        pagina = linhas[p:p + por_pagina]
        for c in range(colunas):
            x = 10 if c == 0 else 108
            y = y0
            for l in pagina[c * por_coluna:(c + 1) * por_coluna]:
                pdf.set_xy(x, y)
                if isinstance(l, str):
                    pdf.set_font("Helvetica", "B", 7.5)
                    pdf.cell(92, 4, l)
                    pdf.set_font("Helvetica", size=7.5)
                else:
                    d, desc, parc, v = l
                    pdf.cell(10, 4, d)
                    pdf.cell(48, 4, desc)
                    pdf.cell(12, 4, parc)
                    pdf.cell(20, 4, v, align="R")
                y += 4.6
    return bytes(pdf.output())


def pdf_fatura_itau(cartoes):
    """Como a fatura do Itaú: resumo na 1ª página, lançamentos em duas colunas (divisa em x=345), um bloco por
    portador "NOME (final 1234)" com o subtotal "Lançamentos no cartão (final 1234)", categoria/cidade na linha
    de baixo de cada compra, produtos e serviços (seguro) e as parcelas das próximas faturas, que não contam."""
    finais = list(cartoes)
    seguro = 12.90
    total = round(sum(soma(i) for i in cartoes.values()) + seguro, 2)
    pdf = FPDF(unit="pt")
    pdf.set_auto_page_break(False)
    pdf.set_font("Helvetica", size=7)
    resumo = ["Itaú Unibanco - Cartão Platinum (EXEMPLO FICTICIO)", f"Titular {TITULAR}",
              f"Cartão 5555.XXXX.XXXX.{finais[0]}", "Vencimento: 10/12/2026", "Emissão: 02/12/2026",
              "Total da fatura anterior 2.000,00", "Pagamento efetuado em 05/11 -2.000,00",
              f"Lançamentos atuais {br(total)}", f"= Total desta fatura {br(total)}",
              "Limite total de crédito 60.000,00"]
    linhas = ["Lançamentos: compras e saques", "DATA ESTABELECIMENTO VALOR EM R$"]
    for k, final in enumerate(finais):
        linhas.append(f"{TITULAR if k == 0 else f'ADICIONAL {k} FICTICIO'} (final {final})")
        for d, loja, parc, v in cartoes[final]:
            linhas.append(f"{d:%d/%m} {loja}{' ' + parc if parc else ''} {br(v)}")
            linhas.append("DIVERSOS .CIDADE EXEMPLO")
        linhas.append(f"Lançamentos no cartão (final {final}) {br(soma(cartoes[final]))}")
    linhas += ["Lançamentos: produtos e serviços", f"01/12 SEGURO CARTAO EXEMPLO {br(seguro)}",
               f"Total dos lançamentos atuais {br(total)}", "Compras parceladas - próximas faturas",
               "15/10 LOJA FUTURA EXEMPLO 03/05 99,90", "20/10 OUTRA FUTURA 02/04 45,00",
               "Limites de crédito", "Encargos cobrados nesta fatura 0,00"]
    pdf.add_page()
    y = 30
    for t in resumo:
        pdf.set_xy(30, y)
        pdf.cell(300, 10, t)
        y += 12
    por_coluna = 66
    for p in range(0, len(linhas), por_coluna * 2):
        pdf.add_page()
        for c, x in ((0, 30), (1, 360)):
            y = 30
            for t in linhas[p + c * por_coluna:p + (c + 1) * por_coluna]:
                pdf.set_xy(x, y)
                pdf.cell(300, 10, t)
                y += 11
    return bytes(pdf.output()), seguro


MESES = ["JAN", "FEV", "MAR", "ABR", "MAI", "JUN", "JUL", "AGO", "SET", "OUT", "NOV", "DEZ"]


def pdf_fatura_nubank(cartoes):
    """Fatura do Nubank: titular (com cartão virtual) e adicionais, várias páginas."""
    fonte = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
    pdf = FPDF()
    pdf.set_auto_page_break(False)
    pdf.add_font("DejaVu", fname=fonte)
    pdf.set_font("DejaVu", size=7.5)
    finais = list(cartoes)
    total = round(sum(soma(i) for i in cartoes.values()), 2)

    def mv(v):
        return f"{'−' if v < 0 else ''}R$ {br(abs(v))}"

    def dm(d):
        return f"{d.day:02d} {MESES[d.month - 1]}"
    resumo = ["Olá, Pessoa.", "Esta é a sua fatura de", "dezembro, no valor de", mv(total),
              "Data de vencimento: 08 DEZ 2026", "Período vigente: 01 NOV a 01 DEZ", TITULAR,
              "FATURA 08 DEZ 2026 EMISSÃO E ENVIO 01 DEZ 2026", "RESUMO DA FATURA ATUAL",
              "Fatura anterior R$ 2.000,00", "Pagamento recebido −R$ 2.000,00",
              f"Total de compras de todos os cartões, 01 NOV a 01 DEZ {mv(total)}", f"Total a pagar {mv(total)}",
              "Nu Pagamentos S.A."]
    corpo = [TITULAR, "FATURA 08 DEZ 2026 EMISSÃO E ENVIO 01 DEZ 2026", "TRANSAÇÕES DE 01 NOV A 01 DEZ"]
    for k, final in enumerate(finais):
        itens = cartoes[final]
        nome = "Pessoa E Testes" if k == 0 else f"Compras de Adicional{k} Ficticio"
        corpo.append(f"{nome} {mv(soma(itens))}")
        for d, loja, parc, v in itens:
            desc = loja.title() + (f" - Parcela {int(parc[:2])}/{int(parc[3:])}" if parc else "")
            corpo.append(f"{dm(d)} •••• {final} {desc} {mv(v)}")
    corpo += ["Pagamentos -R$ 2.000,00", "20 NOV Pagamento em 20 NOV −R$ 2.000,00"]
    pdf.add_page()
    y = 10
    for t in resumo:
        pdf.set_xy(10, y)
        pdf.cell(0, 4, t)
        y += 4.4
    por_pagina = 58
    for p in range(0, len(corpo), por_pagina):
        pdf.add_page()
        y = 10
        cab = [] if p == 0 else [TITULAR, "FATURA 08 DEZ 2026 EMISSÃO E ENVIO 01 DEZ 2026"]
        for t in cab + corpo[p:p + por_pagina]:
            pdf.set_xy(10, y)
            pdf.cell(0, 4, t)
            y += 4.4
    return bytes(pdf.output())


def csv_fatura(cartoes, banco):
    l = []
    if banco == "Nubank":
        l = ["date,title,amount"]
        for itens in cartoes.values():
            for d, loja, parc, v in itens:
                desc = loja + (f" - Parcela {int(parc[:2])}/{int(parc[3:])}" if parc else "")
                l.append(f"{d:%Y-%m-%d},{desc},{v:.2f}")
        l.append("2026-11-20,Pagamento recebido,-2000.00")
    elif banco == "C6 Bank":
        l = ["Data de Compra;Nome no Cartão;Final do Cartão;Categoria;Descrição;Parcela;Valor (em US$);"
             "Cotação (em R$);Valor (em R$)"]
        for final, itens in cartoes.items():
            for d, loja, parc, v in itens:
                l.append(f"{d:%d/%m/%Y};PESSOA;{final};Outros;{loja};{parc.lstrip('0').replace('/0', '/') if parc else 'Única'};"
                         f"0;0;{v:.2f}")
        l.append("20/11/2026;PESSOA;1111;-;Inclusao de Pagamento;Única;0;0;-2000.00")
    elif banco == "Inter":
        l = ["Data;Lançamento;Categoria;Tipo;Valor"]
        for itens in cartoes.values():
            for d, loja, parc, v in itens:
                tipo = f"Parcela {int(parc[:2])} de {int(parc[3:])}" if parc else "Compra à vista"
                l.append(f"{d:%d/%m/%Y};{loja};OUTROS;{tipo};{'-' if v < 0 else ''}R$ {br(abs(v))}")
        l.append("20/11/2026;PAGAMENTO ON LINE;OUTROS;Pagamento;-R$ 2.000,00")
    else:  # XP
        l = ["Data;Estabelecimento;Portador;Valor;Parcela"]
        for itens in cartoes.values():
            for d, loja, parc, v in itens:
                p = f"{int(parc[:2])} de {int(parc[3:])}" if parc else "-"
                l.append(f"{d:%d/%m/%Y};{loja};PESSOA;{'-' if v < 0 else ''}R$ {br(abs(v))};{p}")
        l.append("20/11/2026;Pagamento de fatura;PESSOA;-R$ 2.000,00;-")
    return "\n".join(l) + "\n"


# ------------------------------------------------------------------ todos os arquivos + o que se espera
def gerar():
    """{nome do arquivo: bytes} e o esperado de cada um."""
    movs = movimentos()
    final = com_saldo(movs)[-1][4]
    entradas = round(sum(m[3] for m in movs if m[3] > 0), 2)
    saidas = round(sum(m[3] for m in movs if m[3] < 0), 2)
    ex = {"n": len(movs), "entradas": entradas, "saidas": saidas, "ultimo": str(movs[-1][0])}
    arquivos, esperado = {}, {}
    for nome, conteudo, banco, saldo in [
        ("extrato.ofx", ofx(movs), "Bradesco", final), ("inter.csv", csv_inter(movs), "Inter", final),
        ("c6.csv", csv_c6(movs), "C6 Bank", None), ("mercadopago.csv", csv_mercado_pago(movs), "Mercado Pago", final),
        ("picpay.csv", csv_picpay(movs), "PicPay", None), ("nubank.csv", csv_nubank_conta(movs), "Nubank", None),
        ("bradesco.csv", csv_bradesco(movs), "Bradesco", None),
        ("itau.pdf", pdf_itau(movs), "Itaú", final), ("bb.pdf", pdf_bb(movs), "Banco do Brasil", final),
    ]:
        arquivos[nome] = conteudo.encode("utf-8") if isinstance(conteudo, str) else conteudo
        esperado[nome] = {"tipo": "extrato", "banco": banco, "saldo": saldo, **ex}
    cartoes = itens_cartoes()
    fat = {"tipo": "fatura", "n": sum(len(i) for i in cartoes.values()),
           "total": round(sum(soma(i) for i in cartoes.values()), 2),
           "cartoes": {f: {"n": len(i), "total": soma(i)} for f, i in cartoes.items()}}
    itau, seguro = pdf_fatura_itau(cartoes)
    arquivos["fatura-itau.pdf"] = itau
    c_itau = {f: dict(v) for f, v in fat["cartoes"].items()}
    primeiro = next(iter(c_itau))
    c_itau[primeiro] = {"n": c_itau[primeiro]["n"] + 1, "total": round(c_itau[primeiro]["total"] + seguro, 2)}
    esperado["fatura-itau.pdf"] = {**fat, "n": fat["n"] + 1, "total": round(fat["total"] + seguro, 2),
                                   "cartoes": c_itau, "banco": "Itaú", "por_cartao": True}
    for nome, conteudo, banco, por_cartao in [
        ("fatura-1col.pdf", pdf_fatura_generica(cartoes, 1), "Caixa", True),
        ("fatura-2col.pdf", pdf_fatura_generica(cartoes, 2), "Caixa", True),
        ("fatura-nubank.pdf", pdf_fatura_nubank(cartoes), "Nubank", True),
        ("fatura-nubank.csv", csv_fatura(cartoes, "Nubank"), "Nubank", False),
        ("fatura-c6.csv", csv_fatura(cartoes, "C6 Bank"), "C6 Bank", True),
        ("fatura-inter.csv", csv_fatura(cartoes, "Inter"), "Inter", False),
        ("fatura-xp.csv", csv_fatura(cartoes, "XP"), "XP", False),
    ]:
        arquivos[nome] = conteudo.encode("utf-8") if isinstance(conteudo, str) else conteudo
        esperado[nome] = {**fat, "banco": banco, "por_cartao": por_cartao}
    return arquivos, esperado


if __name__ == "__main__":
    pasta = Path(sys.argv[1])
    pasta.mkdir(parents=True, exist_ok=True)
    arquivos, esperado = gerar()
    for nome, conteudo in arquivos.items():
        (pasta / nome).write_bytes(conteudo)
    (pasta / "esperado.json").write_text(json.dumps(esperado, indent=1, ensure_ascii=False), encoding="utf-8")
    print(f"{len(arquivos)} arquivos em {pasta}")
