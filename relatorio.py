"""Relatório do mês em PDF (uma ou duas páginas A4), feito com fpdf2, sem depender de navegador."""
import re

from fpdf import FPDF

AZUL = (37, 125, 224)
LARANJA = (244, 114, 48)
VERDE = (0, 138, 23)
VERMELHO = (200, 40, 40)
CINZA = (110, 110, 110)
TRILHO = (232, 236, 242)
TEXTO = (30, 30, 30)
MESES = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro",
         "outubro", "novembro", "dezembro"]


def _t(texto):
    """Fontes padrão do PDF só têm o alfabeto latino: tira emojis e troca símbolos que não existem."""
    texto = str(texto).replace("–", "-").replace("—", "-").replace("→", "->").replace("•", "-")
    texto = texto.replace("“", '"').replace("”", '"').replace("’", "'").replace("…", "...")
    texto = texto.encode("latin-1", "ignore").decode("latin-1")
    return re.sub(r"\s{2,}", " ", texto).strip()


def brl(v):
    s = f"{abs(v):,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")
    return f"-R$ {s}" if v < 0 else f"R$ {s}"


class _PDF(FPDF):
    def __init__(self, rodape):
        super().__init__(format="A4")
        self.rodape = rodape
        self.set_auto_page_break(True, margin=16)
        self.set_margins(15, 15, 15)

    def footer(self):
        self.set_y(-12)
        self.set_font("Helvetica", size=8)
        self.set_text_color(*CINZA)
        self.cell(0, 5, _t(f"{self.rodape} - página {self.page_no()}"), align="C")


def _titulo_secao(pdf, texto):
    if pdf.get_y() > 250:
        pdf.add_page()
    pdf.ln(3)
    pdf.set_font("Helvetica", "B", 12)
    pdf.set_text_color(*TEXTO)
    pdf.cell(0, 7, _t(texto), new_x="LMARGIN", new_y="NEXT")
    pdf.set_draw_color(*TRILHO)
    pdf.line(15, pdf.get_y(), 195, pdf.get_y())
    pdf.ln(2)


def _kpi(pdf, x, y, w, rotulo, valor, variacao=None, cor_var=CINZA):
    pdf.set_fill_color(246, 248, 251)
    pdf.rect(x, y, w, 22, style="F")
    pdf.set_xy(x + 3, y + 2)
    pdf.set_font("Helvetica", size=9)
    pdf.set_text_color(*CINZA)
    pdf.cell(w - 6, 5, _t(rotulo))
    pdf.set_xy(x + 3, y + 7)
    pdf.set_font("Helvetica", "B", 14)
    pdf.set_text_color(*TEXTO)
    pdf.cell(w - 6, 8, _t(valor))
    if variacao:
        pdf.set_xy(x + 3, y + 15)
        pdf.set_font("Helvetica", size=8)
        pdf.set_text_color(*cor_var)
        pdf.cell(w - 6, 5, _t(variacao))


def _barra(pdf, rotulo, valor_txt, fracao, cor, extra=""):
    """Linha com rótulo à esquerda, barra horizontal e valor à direita."""
    y = pdf.get_y()
    pdf.set_font("Helvetica", size=9)
    pdf.set_text_color(*TEXTO)
    pdf.set_xy(15, y)
    pdf.cell(55, 6, _t(rotulo)[:34])
    pdf.set_fill_color(*TRILHO)
    pdf.rect(72, y + 1.5, 66, 3.5, style="F")
    pdf.set_fill_color(*cor)
    if fracao > 0:
        pdf.rect(72, y + 1.5, max(66 * min(fracao, 1.0), 0.8), 3.5, style="F")
    pdf.set_xy(140, y)
    pdf.cell(55, 6, _t(valor_txt + (f"  {extra}" if extra else "")), align="R")
    pdf.set_y(y + 6.5)


def _variacao(atual, anterior, menor_e_melhor):
    if not anterior:
        return None, CINZA
    pct = (atual - anterior) / anterior * 100
    melhor = pct < 0 if menor_e_melhor else pct > 0
    seta = "+" if pct > 0 else ""
    return f"{seta}{pct:.0f}% vs mês anterior", (VERDE if melhor else VERMELHO) if abs(pct) >= 0.5 else CINZA


def gerar(d):
    """d: dicionário montado pelo app (perfil, ano, mes, totais, categorias, fixas, orcamento, avisos,
    serie, metas, contas). Devolve os bytes do PDF."""
    nome_mes = f"{MESES[d['mes'] - 1]} de {d['ano']}"
    pdf = _PDF(f"Minhas Finanças - {d['perfil']} - {nome_mes} - gerado em {d['gerado_em']}")
    pdf.add_page()

    # ---- cabeçalho ----
    pdf.set_fill_color(*AZUL)
    pdf.rect(0, 0, 210, 4, style="F")
    pdf.set_font("Helvetica", "B", 20)
    pdf.set_text_color(*TEXTO)
    pdf.cell(0, 11, _t(f"Resumo de {nome_mes}"), new_x="LMARGIN", new_y="NEXT")
    pdf.set_font("Helvetica", size=10)
    pdf.set_text_color(*CINZA)
    pdf.cell(0, 6, _t(f"{d['perfil']}" + (f" - conta {d['conta']}" if d.get("conta") else " - todas as contas")),
             new_x="LMARGIN", new_y="NEXT")
    pdf.ln(3)

    # ---- números do mês ----
    t, a = d["atual"], d["anterior"]
    y = pdf.get_y()
    w = 58
    v, c = _variacao(t["entradas"], a.get("entradas"), False)
    _kpi(pdf, 15, y, w, "Entradas", brl(t["entradas"]), v, c)
    v, c = _variacao(t["saidas"], a.get("saidas"), True)
    _kpi(pdf, 15 + w + 3, y, w, "Saídas", brl(t["saidas"]), v, c)
    _kpi(pdf, 15 + 2 * (w + 3), y, w, "Saldo do mês", brl(t["saldo"]),
         "sobrou dinheiro" if t["saldo"] >= 0 else "gastou mais do que entrou",
         VERDE if t["saldo"] >= 0 else VERMELHO)
    pdf.set_y(y + 26)

    # ---- fixas x variáveis ----
    fv = d.get("fixas")
    if fv and (fv["fixas"] or fv["variaveis"]):
        _titulo_secao(pdf, "Contas fixas x gastos do dia a dia")
        total = fv["fixas"] + fv["variaveis"] + fv["poupanca"] or 1
        _barra(pdf, "Contas fixas", brl(fv["fixas"]), fv["fixas"] / total, AZUL, f"{fv['fixas'] / total * 100:.0f}%")
        _barra(pdf, "Dia a dia (variáveis)", brl(fv["variaveis"]), fv["variaveis"] / total, LARANJA,
               f"{fv['variaveis'] / total * 100:.0f}%")
        if fv["poupanca"]:
            _barra(pdf, "Guardado (poupança)", brl(fv["poupanca"]), fv["poupanca"] / total, VERDE,
                   f"{fv['poupanca'] / total * 100:.0f}%")
        pdf.set_font("Helvetica", size=9)
        pdf.set_text_color(*CINZA)
        pdf.multi_cell(0, 5, _t(f"Depois das contas fixas, sobraram {brl(fv['sobra_depois_fixas'])} das entradas "
                                "para o dia a dia e para guardar."), new_x="LMARGIN", new_y="NEXT")

    # ---- para onde foi ----
    cats = d.get("categorias") or []
    if cats:
        _titulo_secao(pdf, "Para onde foi o dinheiro")
        maior = max(v for _, v in cats) or 1
        total = sum(v for _, v in cats) or 1
        for nome, valor in cats[:10]:
            _barra(pdf, nome, brl(valor), valor / maior, LARANJA, f"{valor / total * 100:.0f}%")

    # ---- orçamento ----
    orc = d.get("orcamento") or []
    if orc:
        _titulo_secao(pdf, "Orçamento")
        for nome, gasto, limite in orc:
            frac = gasto / limite if limite else 0
            cor = VERMELHO if frac > 1 else (LARANJA if frac >= 0.8 else VERDE)
            _barra(pdf, nome, f"{brl(gasto)} de {brl(limite)}", frac, cor, f"{frac * 100:.0f}%")

    # ---- últimos 6 meses ----
    serie = d.get("serie") or []
    if len(serie) >= 2:
        _titulo_secao(pdf, "Últimos meses (entradas x saídas)")
        if pdf.get_y() > 225:
            pdf.add_page()
        y0 = pdf.get_y() + 2
        altura = 32
        maior = max(max(e, s) for _, e, s in serie) or 1
        larg = 180 / len(serie)
        for i, (rot, e, s) in enumerate(serie):
            x = 15 + i * larg + larg * 0.15
            bw = larg * 0.33
            for j, (val, cor) in enumerate(((e, AZUL), (s, LARANJA))):
                h = altura * val / maior
                pdf.set_fill_color(*cor)
                if h > 0:
                    pdf.rect(x + j * (bw + 1), y0 + altura - h, bw, h, style="F")
            pdf.set_xy(15 + i * larg, y0 + altura + 1)
            pdf.set_font("Helvetica", size=8)
            pdf.set_text_color(*CINZA)
            pdf.cell(larg, 4, _t(rot), align="C")
        pdf.set_y(y0 + altura + 6)
        pdf.set_font("Helvetica", size=8)
        pdf.set_text_color(*AZUL)
        pdf.cell(25, 4, "Entradas")
        pdf.set_text_color(*LARANJA)
        pdf.cell(25, 4, _t("Saídas"), new_x="LMARGIN", new_y="NEXT")

    # ---- avisos ----
    avisos = d.get("avisos") or []
    if avisos:
        _titulo_secao(pdf, "Avisos")
        pdf.set_font("Helvetica", size=9)
        pdf.set_text_color(*TEXTO)
        for a in avisos[:10]:
            pdf.multi_cell(0, 5, _t(f"- {a}"), new_x="LMARGIN", new_y="NEXT")

    # ---- metas ----
    metas = d.get("metas") or []
    if metas:
        _titulo_secao(pdf, "Metas")
        for nome, juntado, alvo, texto in metas:
            _barra(pdf, nome, f"{brl(juntado)} de {brl(alvo)}", juntado / alvo if alvo else 0, VERDE,
                   f"{min(juntado / alvo, 1) * 100:.0f}%" if alvo else "")
            if texto:
                pdf.set_font("Helvetica", size=8)
                pdf.set_text_color(*CINZA)
                pdf.cell(0, 4, _t(texto), new_x="LMARGIN", new_y="NEXT")

    return bytes(pdf.output())


def planilha(lancamentos):
    """Os lançamentos num .xlsx (saídas negativas)."""
    import io
    from datetime import date

    from openpyxl import Workbook
    from openpyxl.styles import Font

    wb = Workbook()
    ws = wb.active
    ws.title = "Lançamentos"
    ws.append(["Data", "Descrição", "Categoria", "Tipo", "Valor"])
    for c in ws[1]:
        c.font = Font(bold=True)
    for l in lancamentos:
        d = l["data"] if isinstance(l["data"], date) else date.fromisoformat(str(l["data"])[:10])
        saida = l["tipo"] == "saida"
        ws.append([d, l["descricao"], l["categoria"], "Saída" if saida else "Entrada",
                   -float(l["valor"]) if saida else float(l["valor"])])
        linha = ws[ws.max_row]
        linha[0].number_format = "DD/MM/YYYY"
        linha[1].data_type = linha[2].data_type = "s"  # texto que começa com "=" não vira fórmula
        linha[4].number_format = "#,##0.00"
    for letra, largura in zip("ABCDE", (12, 48, 24, 10, 14)):
        ws.column_dimensions[letra].width = largura
    ws.freeze_panes = "A2"
    saida_ = io.BytesIO()
    wb.save(saida_)
    return saida_.getvalue()
