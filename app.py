"""App de finanças pessoais. Rode com: streamlit run app.py"""
import calendar
from contextlib import contextmanager
from datetime import date, timedelta
from pathlib import Path

import streamlit as st

import hashlib
import html
import json
import re
from collections import Counter
import logging
import os
import sys
import threading

import pandas as pd

import altair as alt

# Atualizou com o app aberto? As telas (este arquivo) são lidas de novo, mas as partes que já estavam na
# memória continuam antigas e quebravam ("object has no attribute ..."). Só fechando e abrindo resolve.


def pedir_para_reabrir():
    st.warning("🔄 O programa foi atualizado enquanto estava aberto. Feche aqui e abra de novo pelo atalho "
               "**Minhas Finanças** para usar a versão nova. Seus dados estão salvos.")
    if st.button("⏻ Fechar o app", type="primary", key="reabrir"):
        st.success("Fechado. Pode fechar esta aba e abrir de novo pelo atalho.")
        threading.Timer(1.0, lambda: os._exit(0)).start()
    st.stop()


_na_memoria = sys.modules.get("db")
if _na_memoria is not None and getattr(_na_memoria, "VERSAO_CARREGADA", None) != \
        Path(__file__).with_name("VERSAO").read_text(encoding="utf-8").strip():
    pedir_para_reabrir()

import ajuda
import analise
import atualizar
import backup
import calendario
import contas_pagar
import celular
import contas_bancarias
import cofre
import conferencia
import dicas
import encerrar
import faturas
import google_drive
import simulador
import sincronia
import graficos
import importador
import insights
import orcamento
import perfis
import relatorio
import repetidos
import visual
from db import Banco, maiuscula

# Avisos do leitor de PDF sobre fontes dos extratos do banco (ex.: "Could not get FontBBox"): inofensivos,
# a leitura continua normal. Só poluíam o app.log.
logging.getLogger("pdfminer").setLevel(logging.ERROR)

COR_ENTRADA = "#257de0"  # azul
COR_SAIDA = "#f47230"    # laranja
# paleta categórica (ordem fixa, validada para daltonismo)
CORES_CATEGORIAS = ["#257de0", "#f47230", "#00b894", "#f2a600",
                    "#ee7fac", "#008a17", "#6a4ce2", "#ec4647"]
# eixo em reais no padrão brasileiro (1.000 em vez de 1,000)
EIXO_REAIS = alt.Axis(labelExpr="replace(format(datum.value, ',.0f'), ',', '.')")

MESES = ["Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho",
         "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro"]
DIAS_SEMANA = ["Seg", "Ter", "Qua", "Qui", "Sex", "Sáb", "Dom"]
ROTULO_TIPO = {"entrada": "Entrada", "saida": "Saída"}

# menu_items faz o menu ⋮ (canto de cima, à direita) aparecer com "Settings", onde se troca o tema claro/escuro
st.set_page_config(page_title="Minhas Finanças", page_icon="💰", layout="wide",
                   menu_items={"About": "**Minhas Finanças** · seus dados ficam só neste computador."})


@st.cache_resource
def _banco(caminho, chave=None):
    return Banco(caminho, chave)


def chave_atual():
    """Chave dos dados do perfil aberto (None se o perfil não tem senha)."""
    return st.session_state.get("chave")


@st.cache_resource
def _migrar_dados_antigos():
    return perfis.migrar_legado()


def perfil_atual():
    return perfis.Perfil(st.session_state["perfil"])


def banco():
    caminho, chave = str(perfil_atual().banco), chave_atual()
    b = _banco(caminho, chave)
    if type(b) is not Banco:  # o db.py foi relido, mas o banco guardado é o de antes da atualização
        pedir_para_reabrir()
    _detectar_titular(caminho, chave)
    _detectar_poupanca(caminho, chave)
    return b


def extratos_guardados():
    """(caminho, conteúdo) de cada extrato do perfil, lendo os cifrados com a chave."""
    for arq in sorted(cofre.listar(perfil_atual().extratos), reverse=True):
        if "Cartão" in arq.name:
            continue
        try:
            yield arq, cofre.ler(arq, chave_atual())
        except Exception:
            continue


@st.cache_resource
def _detectar_poupanca(caminho_banco, chave=None):
    """Confirma como Poupança as transferências que batem com a agendada para conta/500 nos extratos guardados."""
    b = _banco(caminho_banco, chave)
    total = 0
    for arq, conteudo in extratos_guardados():
        try:
            ext = importador.ler_extrato(cofre.nome_real(arq).name, conteudo)
        except Exception:
            continue
        conta = b.conta_do_extrato(ext.banco, ext.numero)
        for chaves in (importador.chave_importacao(ext.transacoes), importador.chave_importacao(ext.transacoes, conta)):
            total += b.marcar_poupanca([c for t, c in zip(ext.transacoes, chaves) if ext.eh_poupanca(t)])
    return total


@st.cache_resource
def _detectar_titular(caminho_banco, chave=None):
    """Na primeira abertura do perfil, pega o nome do titular nos extratos já guardados."""
    b = _banco(caminho_banco, chave)
    if b.nomes_internos():
        return
    for arq, conteudo in extratos_guardados():
        try:
            ext = importador.ler_extrato(cofre.nome_real(arq).name, conteudo)
        except Exception:
            continue
        if ext.titular:
            b.adicionar_nome_interno(ext.titular)
            return


def escolher_perfil(nome):
    st.session_state["perfil"] = nome
    st.query_params["perfil"] = nome


def digitado(texto):
    """Nome ou descrição dentro de um texto formatado: aparece como foi escrito (um $ ou * não vira fórmula nem
    itálico)."""
    return re.sub(r"([\\`*_\[\]<>#$|~])", r"\\\1", str(texto))


def brl(valor):
    s = f"{abs(valor):,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")
    return f"-R$ {s}" if valor < 0 else f"R$ {s}"


def e_celular():
    """Tela de celular? Pelo navegador (User-Agent). ?celular=1 / ?celular=0 força, para testar."""
    forcado = st.query_params.get("celular")
    if forcado in ("1", "0"):
        return forcado == "1"
    ua = (st.context.headers.get("User-Agent") or "").lower()
    return any(p in ua for p in ("iphone", "android", "mobile", "ipod")) and "ipad" not in ua


CSS_GERAL = """<style>
/* abas das seções numa linha só e menu que cabe numa tela de 768 de altura */
[class*="st-key-secao_"] button {padding: .25rem .55rem}
[class*="st-key-secao_"] button p {font-size: .85rem}
[data-testid="stSidebarUserContent"] [data-testid="stVerticalBlock"] {gap: .55rem}
[data-testid="stSidebarUserContent"] hr {margin: .4rem 0}
[data-testid="stMainBlockContainer"] {padding-top: 4rem}
/* envio de arquivo em português (o Streamlit só tem o texto em inglês: "Upload", "200MB per file") */
[data-testid="stFileUploaderDropzone"] button [data-testid="stMarkdownContainer"] {display: none !important}
[data-testid="stFileUploaderDropzone"] button [data-has-shortcut]::after {content: "Escolher arquivo"}
[data-testid="stFileUploaderDropzoneInstructions"] span {font-size: 0 !important}
[data-testid="stFileUploaderDropzoneInstructions"] span::after {content: "ou arraste o arquivo para cá (até 200 MB)";
  font-size: .85rem}
/* barra do orçamento vermelha quando passa do limite, laranja quando está perto */
.st-key-orc_red [data-testid="stProgressBarTrack"] > div {background: #ec4647 !important}
.st-key-orc_orange [data-testid="stProgressBarTrack"] > div {background: #f5a524 !important}
.st-key-orc_green [data-testid="stProgressBarTrack"] > div {background: #00b894 !important}
/* valor grande quebra a linha em vez de virar "R$ 799.9..." */
[data-testid="stMetricValue"], [data-testid="stMetricValue"] * {white-space: normal !important;
  overflow: visible !important; text-overflow: clip !important}
</style>"""


CSS_NUMEROS = ("<style>.st-key-kpis [data-testid='stMetricValue'], .st-key-kpis [data-testid='stMetricValue'] *"
               "{font-size:clamp(1.3rem, 2vw, 2.25rem)}</style>")

CSS_CELULAR = """<style>
/* colunas lado a lado também no celular (o padrão empilha tudo) */
.st-key-kpis [data-testid="stHorizontalBlock"] {flex-wrap: wrap !important; gap: .5rem !important}
.st-key-kpis [data-testid="stColumn"] {min-width: calc(50% - .25rem) !important; max-width: calc(50% - .25rem) !important;
  flex: 1 1 calc(50% - .25rem) !important}
.st-key-kpis [data-testid="stMetric"] {padding: .55rem .7rem !important}
.st-key-kpis [data-testid="stMetricValue"], .st-key-kpis [data-testid="stMetricValue"] * {font-size: 1.2rem !important}
.st-key-kpis [data-testid="stMetricLabel"] p {font-size: .8rem !important}
.st-key-barra_celular [data-testid="stHorizontalBlock"] {flex-wrap: nowrap !important; gap: .35rem !important}
.st-key-barra_celular [data-testid="stColumn"] {min-width: 0 !important; width: auto !important; flex: 1 1 0 !important}
.st-key-barra_celular [data-testid="stColumn"]:nth-child(2) {flex: 2.6 1 0 !important}
.st-key-cabecalho [data-testid="stHorizontalBlock"] {flex-wrap: nowrap !important}
.st-key-cabecalho [data-testid="stColumn"] {min-width: 0 !important; width: auto !important}
.st-key-cabecalho [data-testid="stColumn"]:first-child {flex: 1 1 auto !important}
.st-key-cabecalho [data-testid="stColumn"]:not(:first-child) {flex: 0 0 auto !important}
h1 {font-size: 1.45rem !important; padding: .2rem 0 !important; word-break: normal !important;
  overflow-wrap: normal !important; hyphens: none !important}
[data-testid="stMetricLabel"] p, [data-testid="stMetricLabel"] div {white-space: normal !important;
  overflow: visible !important; text-overflow: clip !important}
[class*="st-key-maiores_"] [data-testid="stHorizontalBlock"] {flex-wrap: nowrap !important}
[class*="st-key-maiores_"] [data-testid="stColumn"] {min-width: 0 !important; width: auto !important}
[class*="st-key-maiores_"] [data-testid="stColumn"]:first-child {flex: 1 1 auto !important}
[class*="st-key-maiores_"] [data-testid="stColumn"]:last-child {flex: 0 0 auto !important}
[data-testid="stMainBlockContainer"] {padding: 4.2rem .8rem 4rem !important}
</style>"""


def barra_celular():
    """No celular a barra lateral fica escondida: mês ◀ ▶ e ➕ Novo lançamento no topo de toda página."""
    st.html(CSS_CELULAR)
    ano, mes = periodo()
    with st.container(key="barra_celular"):
        c1, c2, c3, c4 = st.columns(4, vertical_alignment="center")
        c1.button("◀", key="cel_mes_ant", on_click=mudar_mes, args=(-1,), width="stretch")
        with c2.popover(f"{MESES[mes - 1][:3]} {ano}", width="stretch"):
            anos = sorted(set(banco().anos_disponiveis()) | {ano, date.today().year})
            novo_ano = st.selectbox("Ano", anos, index=anos.index(ano), key=f"cel_ano_{ano}_{mes}")
            novo_mes = st.selectbox("Mês", range(1, 13), index=mes - 1, format_func=lambda m: MESES[m - 1],
                                    key=f"cel_mes_{ano}_{mes}")
            if (novo_ano, novo_mes) != (ano, mes):
                definir_periodo(novo_ano, novo_mes)
                st.rerun()
        c3.button("▶", key="cel_mes_prox", on_click=mudar_mes, args=(1,), width="stretch")
        if c4.button("➕", key="cel_novo", on_click=_novo_lancamento, width="stretch", type="primary",
                     help="Novo lançamento"):
            st.switch_page(PAGINAS["lancamentos"])


# Os 5 lugares do menu; cada um mostra as suas páginas como abas no topo.
SECOES = [
    ("🏠 Início", ["resumo"]),
    ("📒 Lançamentos", ["lancamentos", "categorizar", "importar"]),
    ("🎯 Planejar", ["calendario", "pagar", "orcamento", "metas", "calculadora", "fechamento", "simulador"]),
    ("📊 Gráficos e avisos", ["painel", "insights"]),
    ("⚙️ Ajustes e ajuda", ["categorias", "contas", "sincronizar", "celular", "backup", "ajuda"]),
]


def abas_da_secao(chave):
    paginas = next((p for _, p in SECOES if chave in p), [chave])
    if len(paginas) < 2:
        return
    escolhida = st.segmented_control(
        "Abas", paginas, default=chave, key=f"secao_{chave}", label_visibility="collapsed",
        format_func=lambda k: f"{PAGINAS[k].icon} {PAGINAS[k].title}")
    if escolhida and escolhida != chave:
        st.switch_page(PAGINAS[escolhida])


def menu_lateral(atual):
    st.html("<style>[class*='st-key-menu_'] button{justify-content:flex-start;font-size:1.05rem}"
            "[class*='st-key-menu_'] button>div{justify-content:flex-start}</style>")
    for nome, paginas in SECOES:
        if "lancamentos" in paginas and _n_outras:
            nome += f" ({_n_outras} em Outras)"
        if ("orcamento" in paginas and _estouro) or ("pagar" in paginas and _atrasadas):
            nome += " ⚠️"
        aqui = any(PAGINAS[k] == atual for k in paginas)
        if st.button(nome, key=f"menu_{paginas[0]}", width="stretch", type="secondary" if aqui else "tertiary"):
            st.switch_page(PAGINAS[paginas[0]])


def cabecalho(chave, titulo, extra=None, explicar=False):
    """Título da página + botão "❓ Como usar" + uma linha dizendo para que serve a página.
    extra(coluna): desenha um botão a mais no canto de cima (ex.: baixar o PDF)."""
    sobre, dicas_pg = ajuda.PAGINAS[chave]
    if chave != "importar":  # no Importar o aviso aparece junto do resultado
        aviso_iguais()
    abas_da_secao(chave)
    if chave in ("resumo", "pagar", "insights", "importar", "lancamentos", "calendario"):
        aviso_pago_pelo_extrato(banco())
        aviso_sem_extrato(banco())
        aviso_ja_pagou(banco())
        aviso_repetidos(banco())
    if e_celular():
        with st.container(key="cabecalho"):
            cols = st.columns([4, 1, 1] if extra else [4, 1], vertical_alignment="center")
            cols[0].title(titulo)
            if extra:
                with cols[1]:
                    extra()
            if dicas_pg:
                with cols[-1].popover("❓"):
                    st.caption(sobre)
                    for d in dicas_pg:
                        st.markdown(f"- {d}")
                    st.page_link(PAGINAS["ajuda"], label="Mais perguntas na Ajuda", icon="❓")
        return
    if extra:
        c1, c3, c2 = st.columns([4, 1.3, 1], vertical_alignment="center")
        with c3:
            extra()
    else:
        c1, c2 = st.columns([5, 1], vertical_alignment="center")
    c1.subheader(titulo)
    if dicas_pg:
        with c2.popover("❓ Como usar", width="stretch"):
            st.caption(sobre)
            for d in dicas_pg:
                st.markdown(f"- {d}")
            st.page_link(PAGINAS["ajuda"], label="Mais perguntas na Ajuda", icon="❓")
    if explicar:  # a lista de lançamentos precisa do espaço; a explicação fica no "Como usar"
        st.caption(sobre)
    if chave in ("resumo", "painel", "insights", "lancamentos") and conta_filtro():
        nome = next((c["nome"] for c in banco().listar_contas() if c["id"] == conta_filtro()), "")
        st.info(f"Mostrando só a conta **{digitado(nome)}**. Para ver tudo, escolha *Todas as contas* na barra lateral.",
                icon="🏦")


def mudar_iguais(trocas):
    """trocas: [(descrição, tipo, categoria antiga, categoria nova)]. Leva junto os lançamentos que se
    repetem e guarda para o botão de desfazer."""
    b = banco()
    for desc, tipo, de, para in trocas:
        feito = b.mudar_iguais(desc, tipo, de, para)
        if feito["lancamentos"] or feito["itens"]:
            st.session_state.setdefault("iguais_feitos", []).append(feito)


def aviso_iguais(chave="topo"):
    """Conta quantos iguais mudaram junto e deixa voltar atrás."""
    feitos = st.session_state.get("iguais_feitos")
    if not feitos:
        return
    n = sum(len(f["lancamentos"]) + len(f["itens"]) for f in feitos)

    def desfazer():
        for f in reversed(st.session_state.pop("iguais_feitos", [])):
            banco().desfazer_iguais(f)

    with st.container(border=True):
        st.markdown(f"🔁 **{n} lançamento(s) igual(is)** de antes também mudaram de categoria.")
        c1, c2 = st.columns(2)
        c1.button("↩️ Deixar só o que eu troquei", on_click=desfazer, key=f"iguais_{chave}_desfazer")
        c2.button("✅ Ok", on_click=lambda: st.session_state.pop("iguais_feitos", None), key=f"iguais_{chave}_ok")


def vazio(titulo, texto="Para começar, traga seus lançamentos do banco ou anote um gasto à mão."):
    """Página sem dados: explica o que fazer e leva direto ao próximo passo."""
    with st.container(border=True):
        st.markdown(f"#### 📭 {titulo}")
        st.markdown(texto)
        c1, c2, c3 = st.columns(3, vertical_alignment="center")
        c1.page_link(PAGINAS["importar"], label="Importar extrato", icon="📥")
        if c2.button("➕ Anotar um gasto à mão", type="tertiary", key=f"vazio_novo_{titulo}"):
            st.session_state["abrir_novo"] = True
            st.switch_page(PAGINAS["lancamentos"])
        c3.button("❓ Como baixar o extrato?", type="tertiary", key=f"vazio_ajuda_{titulo}",
                  on_click=ajuda_extrato)


def ajuda_extrato():
    """Abre a Ajuda já mostrando como baixar o extrato de cada banco."""
    st.session_state["ajuda_busca"] = "baixo extrato"
    st.session_state["ir_para_ajuda"] = True


def _tour_visto():
    banco().definir_config("tour_visto", ajuda.TOUR_VERSAO)
    st.session_state.pop("tour_passo", None)


@st.dialog("Conheça o app", width="large", on_dismiss=_tour_visto)
def tour():
    """Tour de boas-vindas em poucos passos. Aparece uma vez por perfil e pode ser revisto na Ajuda."""
    passos = ajuda.TOUR
    i = min(st.session_state.get("tour_passo", 0), len(passos) - 1)
    icone, titulo, texto = passos[i]
    st.subheader(f"{icone} {titulo}")
    st.markdown(texto)
    st.progress((i + 1) / len(passos), text=f"Passo {i + 1} de {len(passos)}")
    c1, c2, c3 = st.columns(3)
    ultimo = i == len(passos) - 1
    if i > 0 and c1.button("◀ Voltar", width="stretch", key="tour_voltar"):
        st.session_state["tour_passo"] = i - 1
        st.rerun(scope="fragment")
    if not ultimo and c2.button("Pular o tour", type="tertiary", width="stretch", key="tour_pular"):
        _tour_visto()
        st.rerun()
    if c3.button("Começar a usar" if ultimo else "Próximo ▶", type="primary", width="stretch", key="tour_prox"):
        if ultimo:
            _tour_visto()
            st.rerun()
        st.session_state["tour_passo"] = i + 1
        st.rerun(scope="fragment")


def pagina_ajuda():
    cabecalho("ajuda", "❓ Ajuda")
    c1, c2 = st.columns([3, 1], vertical_alignment="bottom")
    termo = c1.text_input("🔎 Procure sua dúvida", placeholder="ex.: senha, fatura, outras, backup, extrato",
                          key="ajuda_busca")
    if c2.button("▶️ Rever o tour de boas-vindas", width="stretch"):
        st.session_state["ver_tour"] = True
        st.session_state["tour_passo"] = 0
        st.rerun()
    achadas = ajuda.buscar(termo)
    if not achadas:
        st.info("Nada encontrado. Tente outra palavra, como **extrato**, **categoria**, **senha** ou **backup**.")
    temas = list(dict.fromkeys(t for t, _, _ in achadas))
    abas = st.tabs(temas) if len(temas) > 1 and not termo.strip() else []
    for n, tema in enumerate(temas):
        with abas[n] if abas else st.container():
            if not abas:
                st.subheader(tema)
            for t, pergunta, resposta in achadas:
                if t == tema:
                    with st.expander(pergunta, expanded=bool(termo.strip()) and len(achadas) <= 3):
                        st.markdown(resposta)
    st.divider()
    st.caption("Não achou? Anote a dúvida e pergunte a quem te passou o app. "
               "Seus dados ficam só neste computador: nunca mande a pasta perfis por e-mail ou WhatsApp.")


def _chave_periodo():
    return f"periodo_{st.session_state.get('perfil', '')}"


def periodo():
    """(ano, mês) escolhido na barra lateral, o mesmo para todas as páginas.
    Começa no mês atual."""
    k = _chave_periodo()
    if k not in st.session_state:
        hoje = date.today()
        st.session_state[k] = (hoje.year, hoje.month)
    return st.session_state[k]


def definir_periodo(ano, mes):
    st.session_state[_chave_periodo()] = (int(ano), int(mes))


def seletor_periodo(_chave=None):
    """Compatibilidade: as páginas agora usam o mês escolhido na barra lateral."""
    return periodo()


def mudar_mes(passo):
    ano, mes = periodo()
    total = ano * 12 + (mes - 1) + passo
    definir_periodo(total // 12, total % 12 + 1)


def seletor_mes_lateral():
    """◀ Dezembro 2026 ▶ na barra lateral; clicar no nome abre a escolha de mês e ano."""
    ano, mes = periodo()
    c1, c2, c3 = st.columns([1, 3, 1], vertical_alignment="center", gap="small")
    c1.button("◀", key="mes_ant", on_click=mudar_mes, args=(-1,), help="Mês anterior", width="stretch")
    c3.button("▶", key="mes_prox", on_click=mudar_mes, args=(1,), help="Próximo mês", width="stretch")
    with c2.popover(f"{MESES[mes - 1]} {ano}", width="stretch", help="Escolher mês e ano"):
        anos = sorted(set(banco().anos_disponiveis()) | {ano, date.today().year})
        novo_ano = st.selectbox("Ano", anos, index=anos.index(ano), key=f"pop_ano_{ano}_{mes}")
        novo_mes = st.selectbox("Mês", range(1, 13), index=mes - 1, format_func=lambda m: MESES[m - 1],
                                key=f"pop_mes_{ano}_{mes}")
        if (novo_ano, novo_mes) != (ano, mes):
            definir_periodo(novo_ano, novo_mes)
            st.rerun()
        ultimo = banco().ultimo_mes_com_dados()
        if ultimo and ultimo != (ano, mes) and st.button("Ir para o último mês com lançamentos", type="tertiary"):
            definir_periodo(*ultimo)
            st.rerun()


def conta_filtro():
    """Conta escolhida na barra lateral (None = todas as contas)."""
    return st.session_state.get(f"filtro_conta_{st.session_state.get('perfil', '')}") or None


def seletor_conta_lateral():
    """Filtro de conta na barra lateral; só aparece quando há duas contas ou mais."""
    contas = banco().listar_contas()
    chave = f"filtro_conta_{st.session_state.get('perfil', '')}"
    if len(contas) < 2:
        st.session_state.pop(chave, None)
        return
    nomes = {c["id"]: c["nome"] for c in contas}
    if st.session_state.get(chave) not in nomes:
        st.session_state[chave] = 0  # 0 = todas
    st.selectbox("Conta", [0] + list(nomes), key=chave,
                 format_func=lambda c: "🏦 Todas as contas" if not c else f"🏦 {nomes[c]}",
                 help="Mostra só os lançamentos de uma conta em todas as páginas. As faturas do cartão "
                      "não pertencem a uma conta e não entram neste filtro.")


def ver_lancamentos(categoria=None, ano=None, mes=None):
    """Abre Lançamentos já filtrado pela categoria e pelo mês."""
    if ano and mes:
        definir_periodo(ano, mes)
    chave = f"lista_{st.session_state.get('perfil', '')}"
    st.session_state[f"{chave}_cats"] = [categoria] if categoria else []
    st.session_state[f"{chave}_anotodo"] = False
    st.session_state[f"busca_{st.session_state.get('perfil', '')}"] = ""
    st.switch_page(PAGINAS["lancamentos"])


# A mesma pergunta, com as mesmas respostas, em todas as telas (lancamentos.fixa).
FREQUENCIAS = {"Deixar o app decidir": None, "Todo mês": 1, "Dia a dia": 0, "Só desta vez": calendario.EXCECAO}
AJUDA_FREQ = ("Todo mês: conta fixa, a previsão espera que venha de novo. Dia a dia: compra fora da rotina. "
              "Só desta vez: fica nos totais, mas fora das previsões.")
AJUDA_FREQ_ENTRADA = ("Todo mês: a previsão conta com esse dinheiro. Dia a dia ou Só desta vez: fica nos "
                      "totais, mas a previsão não conta com ele.")
ROTULO_FREQ = {"saida": "Esse gasto é", "entrada": "Essa entrada é"}
CRIAR_CATEGORIA = "➕ Criar categoria nova"


def criar_ou_achar_categoria(b, nome, tipo, icone=None):
    """id da categoria com esse nome (se já existe) ou da que acabou de ser criada."""
    nome = maiuscula(nome.strip())
    return b.achar_categoria(nome, tipo) or b.criar_categoria(nome, tipo, icone)


@st.dialog("Criar categoria nova")
def _janela_categoria(tipo, ao_criar, itens):
    nome = st.text_input("Nome", key="jan_cat_nome", placeholder="Ex.: Viagens").strip()
    emoji = escolher_emoji("jan_cat", visual.icone_automatico(nome) if nome else "🏷️")
    escolhidos = []
    if itens is not None:  # na revisão da importação: quais lançamentos já entram nela
        marcados = st.multiselect("Colocar nela", list(itens), key="jan_cat_itens",
                                  placeholder="Escolha os lançamentos")
        escolhidos = [itens[r] for r in marcados]
    if not st.button("Salvar", type="primary", key="jan_cat_salvar"):
        return
    if not nome:
        return st.warning("Escreva o nome da categoria.")
    if itens is not None:
        tipos = {t for t, _ in escolhidos}
        if len(tipos) != 1:
            return st.warning("Escolha pelo menos um lançamento, só de entradas ou só de saídas.")
        tipo = tipos.pop()
    b = banco()
    cid = criar_ou_achar_categoria(b, nome, tipo, emoji_escolhido("emoji_jan_cat"))
    nome = next(c["nome"] for c in b.listar_categorias(tipo) if c["id"] == cid)
    # roda antes das telas na próxima execução: ainda dá para mudar o que os campos mostram
    st.session_state["_apos_categoria"] = (ao_criar, cid, nome, [x for _, x in escolhidos])
    st.rerun()


def botao_criar_categoria(chave, tipo, ao_criar, itens=None, **botao):
    """O botão "Criar categoria nova", igual em todo o app. ao_criar(id, nome, itens escolhidos)."""
    if st.button(CRIAR_CATEGORIA, key=f"{chave}_criar_cat", **botao):
        for k in [k for k in st.session_state if str(k).startswith(("jan_cat", "emoji_jan_cat"))]:
            del st.session_state[k]
        _janela_categoria(tipo, ao_criar, itens)


def onde_troca_o_mes():
    return "no alto da tela" if e_celular() else "na barra lateral"


def campo_valor(onde, rotulo, valor=0.0, key=None, help=None, placeholder="0,00", minimo=None):
    """Campo de dinheiro no formato brasileiro (1.234,56). Vazio devolve None, se não havia valor, ou 0."""
    inicial = "" if not valor else brl(float(valor)).replace("R$", "").strip()
    texto = onde.text_input(rotulo, value=inicial, key=key, help=help, placeholder=placeholder)
    if not (texto or "").strip():
        lido = None if valor is None else 0.0
    else:
        lido = importador.valor_flex(texto)
        if lido is None:
            onde.error("Não entendi o valor. Escreva como 1.234,56.")
            st.stop()
    if minimo is not None and (lido or 0) < minimo:
        onde.error("O valor precisa ser maior que zero.")
        st.stop()
    return lido


def formulario_lancamento(prefixo, inicial=None, criar=None):
    """Campos do lançamento. Retorna dict com valores ou None se não enviado.
    criar(tipo): usado quando o formulário já está numa janela (não dá para abrir outra por cima)."""
    b = banco()
    inicial = inicial or {}
    tipo = st.radio("Tipo", ["saida", "entrada"], horizontal=True,
                    format_func=ROTULO_TIPO.get, help="Saída é um gasto. Entrada é dinheiro que você recebeu.",
                    index=["saida", "entrada"].index(inicial.get("tipo", "saida")),
                    key=f"{prefixo}_tipo")
    cats = b.listar_categorias(tipo)
    ids = [c["id"] for c in cats]
    nomes = {c["id"]: c["nome"] for c in cats}
    chave_cat = f"{prefixo}_cat_{tipo}"
    if (nova := st.session_state.pop(f"{prefixo}_cat_nova", None)) in ids:
        st.session_state[chave_cat] = nova
    if criar is None:
        botao_criar_categoria(prefixo, tipo,
                              lambda cid, nome, _: st.session_state.update({f"{prefixo}_cat_nova": cid}))
    elif st.button(CRIAR_CATEGORIA, key=f"{prefixo}_criar_cat"):
        criar(tipo)
    with st.form(f"{prefixo}_form"):
        c1, c2 = st.columns(2)
        data_ = c1.date_input("Data", value=inicial.get("data", date.today()),
                              format="DD/MM/YYYY")
        valor = campo_valor(c2, "Valor (R$)", float(inicial.get("valor", 0.0)), help="Sempre positivo. O tipo (saída ou entrada) já diz se é gasto ou ganho.")
        descricao = st.text_input("Descrição", value=inicial.get("descricao", ""),
                                  placeholder="ex.: feira, aluguel, presente da Maria")
        idx = ids.index(inicial["categoria_id"]) if inicial.get("categoria_id") in ids else 0
        if chave_cat not in st.session_state and ids:
            st.session_state[chave_cat] = ids[idx]
        categoria_id = st.selectbox("Categoria", ids, key=chave_cat,
                                    format_func=lambda c: visual.rotulo(nomes[c]),
                                    help="Não achou a categoria certa? Use o botão Criar categoria nova, acima.")
        contas = b.listar_contas()
        conta_id = None
        if contas:
            nomes_c = {c["id"]: c["nome"] for c in contas}
            opcoes = [None] + list(nomes_c)
            atual = inicial.get("conta_id") if inicial else conta_filtro()
            conta_id = st.selectbox("Conta", opcoes, index=opcoes.index(atual) if atual in opcoes else 0,
                                    format_func=lambda c: "Sem conta (dinheiro, outro)" if c is None else nomes_c[c],
                                    help="De qual conta saiu (ou em qual entrou) o dinheiro.")
        # a mesma pergunta nas saídas e nas entradas
        valores = list(FREQUENCIAS.values())
        atual_fixa = inicial.get("fixa")
        escolha = st.selectbox(ROTULO_FREQ[tipo], list(FREQUENCIAS),
                               index=valores.index(atual_fixa) if atual_fixa in valores else 0,
                               help=AJUDA_FREQ_ENTRADA if tipo == "entrada" else
                               AJUDA_FREQ + " Todo mês e Dia a dia valem também para os de valor parecido da "
                                            "mesma loja.")
        fixa = FREQUENCIAS[escolha]
        pessoa = None
        if inicial:
            pessoa = st.text_input("Pessoa / empresa (PIX e transferências)",
                                   value=inicial.get("pessoa") or "")
        enviado = st.form_submit_button("Salvar", type="primary")
    if enviado:
        if not confirmado(prefixo, valor, data_):
            return None
        if not inicial:
            st.session_state.pop(chave_cat, None)  # o formulário volta ao começo
        dados = {"data_": data_, "descricao": descricao, "valor": valor,
                 "tipo": tipo, "categoria_id": categoria_id, "conta_id": conta_id, "fixa": fixa}
        if inicial:
            dados["pessoa"] = pessoa
        return dados
    return None


def confirmado(chave, valor, data_):
    """Valor ou data fora do comum só passam no segundo clique, com os mesmos números."""
    estranho = db.valor_estranho(valor, data_)
    if estranho and st.session_state.get(f"_confirmar_{chave}") != (valor, data_):
        st.session_state[f"_confirmar_{chave}"] = (valor, data_)
        st.warning(f"⚠️ {estranho} Confira e, se estiver certo, clique de novo para confirmar.")
        return False
    st.session_state.pop(f"_confirmar_{chave}", None)
    return True


def pedir_categoria(tipo, ao_criar):
    """Fecha a janela de agora e abre a de criar categoria na próxima execução."""
    for k in [k for k in st.session_state if str(k).startswith(("jan_cat", "emoji_jan_cat"))]:
        del st.session_state[k]
    st.session_state["_pedir_categoria"] = (tipo, ao_criar)
    st.rerun()


def salvar_sem_dobrar(b, chave, dados=None):
    """Grava o lançamento anotado à mão; se o mesmo valor já veio de um extrato ou fatura em dias próximos,
    mostra qual é e pergunta antes. `dados`: o que o formulário acabou de enviar. True quando gravou."""
    pendente = f"_dobro_{chave}"
    if dados:
        st.session_state.pop(pendente, None)
        if not b.ja_lancado(dados["data_"], dados["valor"] or 0, dados["tipo"]):
            b.criar_lancamento(**dados)
            return True
        st.session_state[pendente] = dados
    dados = st.session_state.get(pendente)
    if not dados:
        return False
    achados = b.ja_lancado(dados["data_"], dados["valor"], dados["tipo"])
    linhas = "  \n".join(f"{date.fromisoformat(x['data']):%d/%m} · {x['descricao']} · {brl(x['valor'])} "
                         f"(veio {'do extrato' if x['onde'] == 'extrato' else 'da fatura'})" for x in achados[:3])
    st.warning("**Isso já está no app?** Encontrei o mesmo valor:  \n" + linhas.replace("$", "\\$"), icon="👯")
    c1, c2 = st.columns(2)
    if c1.button("É esse mesmo, não salvar", type="primary", width="stretch", key=f"{pendente}_nao"):
        st.session_state.pop(pendente)
        st.rerun()
    if c2.button("É outro, salvar", width="stretch", key=f"{pendente}_sim"):
        b.criar_lancamento(**st.session_state.pop(pendente))
        st.session_state["_aviso_lanc"] = "Lançamento salvo."
        st.rerun()
    return False


@st.dialog("Novo lançamento", on_dismiss=lambda: st.session_state.pop("_dobro_novo", None))
def janela_novo():
    b = banco()

    def criar(tipo):
        def depois(cid, nome, _):
            st.session_state.update({"novo_cat_nova": cid, "novo_tipo": tipo, "abrir_novo": True})
        pedir_categoria(tipo, depois)

    dados = formulario_lancamento("novo", criar=criar)
    try:
        gravou = salvar_sem_dobrar(b, "novo", dados)
    except ValueError as e:
        return st.error(str(e))
    if gravou:
        d = dados["data_"]
        st.session_state["_aviso_lanc"] = (f"Lançamento salvo em {MESES[d.month - 1].lower()}/{d.year}. "
                                           "Ele já aparece na lista.")
        definir_periodo(d.year, d.month)  # mostra o mês do lançamento que acabou de entrar
        st.rerun()


@st.dialog("Editar lançamento")
def janela_editar(l):
    b = banco()
    lid = l["id"]

    def criar(tipo):
        def depois(cid, nome, _):
            st.session_state.update({f"edit_{lid}_cat_nova": cid, f"edit_{lid}_tipo": tipo, "lanc_editar": lid})
        pedir_categoria(tipo, depois)

    dados = formulario_lancamento(f"edit_{lid}", inicial=l, criar=criar)
    if dados:
        try:
            b.atualizar_lancamento(lid, **dados)
        except ValueError as e:
            return st.error(str(e))
        mudar_iguais([(dados["descricao"], dados["tipo"], l["categoria_id"], dados["categoria_id"])])
        b.aplicar_transferencias_internas()
        st.session_state["_aviso_lanc"] = "Lançamento atualizado. Os totais e gráficos já mudaram."
        _desmarcar_depois(_chave_lista())
        st.rerun()
    if l.get("par_id") and st.button("↩️ Não é transferência entre minhas contas", key=f"par_{lid}",
                                     help="Volta este lançamento e o do outro banco para a categoria de antes."):
        b.desfazer_transferencia(lid)
        st.session_state["_aviso_lanc"] = "Os dois lançamentos voltaram a contar nos totais."
        st.rerun()
    with st.popover("🗑️ Excluir este lançamento"):
        st.write("Excluir este lançamento? Não dá para desfazer.")
        if st.button("Sim, excluir", type="primary", key=f"del_{lid}"):
            b.excluir_lancamento(lid)
            _desmarcar_depois(_chave_lista())
            st.session_state["_aviso_lanc"] = "Lançamento excluído."
            st.rerun()


def trocar_categoria(b, l, cat_id):
    """Troca a categoria de um lançamento (e dos iguais), como a edição faz."""
    b.mudar_categoria_lancamentos([l["id"]], cat_id)
    mudar_iguais([(l["descricao"], l["tipo"], l["categoria_id"], cat_id)])
    b.aplicar_transferencias_internas()
    nome = next(c["nome"] for c in b.listar_categorias(l["tipo"]) if c["id"] == cat_id)
    st.session_state["_aviso_lanc"] = f"{l['descricao']} agora em {nome}."


def tabela_lancamentos(b, lancs, chave, celular):
    """A lista: trocar a categoria na própria linha; "Marcar" e o lápis de cima editam um ou vários."""
    if st.session_state.pop(f"{chave}_desmarcar", False):
        st.session_state[f"{chave}_marcar_todos"] = False
    versao = st.session_state.get(f"{chave}_sel_versao", 0)
    tabela = pd.DataFrame({
        "Marcar": [bool(st.session_state.get(f"{chave}_marcar_todos"))] * len(lancs),
        "Data": [l["data"] for l in lancs],
        "Descrição": [l["descricao"] for l in lancs],
        "Valor": [l["valor"] if l["tipo"] == "entrada" else -l["valor"] for l in lancs],
        "Categoria": [visual.rotulo(l["categoria"]) for l in lancs],
    })
    if celular:  # tela estreita: só o essencial
        tabela = tabela[["Marcar", "Data", "Descrição", "Valor", "Categoria"]]
    contas = len({l["conta"] for l in lancs if l["conta"]}) >= 2 and not conta_filtro()
    if contas:
        tabela.insert(5, "Conta", [l["conta"] or "" for l in lancs])
    um_ano = len({l["data"].year for l in lancs}) == 1
    cor_ent, cor_sai = ("#6fb1ff", "#ff9a5c") if tema_escuro() else (COR_ENTRADA, "#c4511a")
    estilo = (tabela.style
              .format({"Valor": brl, "Data": lambda d: (f"{DIAS_SEMANA[d.weekday()]} " if not celular else "")
                       + d.strftime("%d/%m" if um_ano else "%d/%m/%Y")})
              .map(lambda v: f"color: {cor_ent if v > 0 else cor_sai}; font-weight: 600", subset=["Valor"]))
    nomes = {visual.rotulo(c["nome"]): c["nome"] for c in b.listar_categorias()}
    nomes.update({visual.rotulo(l["categoria"]): l["categoria"] for l in lancs})
    # a lista mudou (filtro, mês): começa de novo, para uma marca não cair na linha errada
    key = f"{chave}_tabela_{versao}_{hash(tuple(l['id'] for l in lancs))}"
    def recomecar():
        st.session_state[f"{chave}_sel_versao"] = versao + 1

    # a barra fica sempre ali, para a lista não pular de lugar quando algo é marcado
    barra = st.container()
    # o canto direito fica livre: é onde o menu flutuante da tabela aparece e taparia o botão
    c_editar, c_info, c_limpar, c_todos, _ = barra.columns([1.5, 2.6, 1.3, 2.2, 1.3], vertical_alignment="center")
    c_todos.toggle(f"Marcar todos os {len(lancs)}", key=f"{chave}_marcar_todos", on_change=recomecar)
    st.data_editor(
        estilo, key=key, hide_index=True, width="stretch", num_rows="fixed",
        disabled=["Data", "Descrição", "Valor", "Conta"], height=min(35 * (len(lancs) + 1) + 3, 35 * 15 + 3),
        column_config={
            "Marcar": st.column_config.CheckboxColumn("✔", width=40, help="Marque e clique em ✏️ Editar, acima."),
            "Data": st.column_config.Column(width=48 if celular else 90),
            "Descrição": st.column_config.TextColumn(width=150 if celular else 300),
            "Valor": st.column_config.Column(width=100 if celular else 120),
            "Categoria": st.column_config.SelectboxColumn(
                options=[CRIAR_CATEGORIA, *sorted(nomes, key=lambda r: nomes[r].lower())], required=True,
                width=130 if celular else 200, help="Clique para trocar."),
        })
    mudancas = st.session_state.get(key, {}).get("edited_rows", {})
    marcados = [l for i, l in enumerate(lancs) if mudancas.get(i, {}).get("Marcar", tabela["Marcar"].iloc[i])]

    n = len(marcados)
    if n:
        total = sum(l["valor"] if l["tipo"] == "saida" else -l["valor"] for l in marcados)
        c_info.markdown(f"**{n} marcado{'s' if n > 1 else ''}** · {brl(abs(total))}".replace("$", "\\$"))
        c_limpar.button("Desmarcar", key=f"{chave}_limpar", type="tertiary", on_click=_desmarcar_depois,
                        args=(chave,))
    else:
        c_info.caption("Marque na coluna ✔ para editar ou excluir.")
    if c_editar.button(f"✏️ Editar ({n})" if n > 1 else "✏️ Editar", key=f"{chave}_editar", disabled=not n,
                       type="primary" if n else "secondary", width="stretch"):
        for k in (f"{chave}_lote_cat", f"{chave}_lote_freq"):
            st.session_state.pop(k, None)
        if n == 1:
            st.session_state["lanc_editar"] = marcados[0]["id"]
        else:
            st.session_state["lanc_editar_varios"] = [l["id"] for l in marcados]
        st.rerun()

    for i, m in mudancas.items():
        if i >= len(lancs):
            continue
        l = lancs[i]
        novo = m.get("Categoria")
        if not novo or novo == visual.rotulo(l["categoria"]):
            continue
        recomecar()
        if novo == CRIAR_CATEGORIA:
            def depois(cid, nome, _, l=l):
                trocar_categoria(banco(), l, cid)
            pedir_categoria(l["tipo"], depois)
        cid = next((c["id"] for c in b.listar_categorias(l["tipo"]) if c["nome"] == nomes[novo]), None)
        if cid is None:
            st.session_state["_aviso_lanc"] = (f"{nomes[novo]} não é uma categoria de "
                                               f"{'entrada' if l['tipo'] == 'entrada' else 'saída'}.")
        else:
            trocar_categoria(b, l, cid)
        st.rerun()


def pagina_lancamentos():
    b = banco()
    cabecalho("lancamentos", "Lançamentos", explicar=False)
    if aviso := st.session_state.pop("_aviso_lanc", None):
        st.toast(aviso, icon="✅")
    aviso_transferencias(b)
    perguntas = b.nomes_parecidos()[1]
    if perguntas:
        c1, c2 = st.columns([5, 2], vertical_alignment="center")
        c1.info(f"{len(perguntas)} par(es) de nomes parecidos esperam sua resposta: é a mesma empresa?", icon="🏪")
        if c2.button("Revisar nomes", width="stretch"):
            st.switch_page(PAGINAS["categorias"])

    ano, mes = periodo()
    perfil = st.session_state.get("perfil", "")
    chave = _chave_lista()
    celular = e_celular()
    oferecer_empresas(b)

    c_busca, c_tipo, c_mais = st.columns([4, 2.3, 1.5], vertical_alignment="center")
    busca = c_busca.text_input("🔎 Buscar", placeholder="🔎 Buscar descrição, pessoa ou categoria",
                               key=f"busca_{perfil}", label_visibility="collapsed")
    tipo_f = c_tipo.segmented_control("Tipo", ["Todos", "Entradas", "Saídas"], default="Todos",
                                      key=f"{chave}_tipo", label_visibility="collapsed") or "Todos"
    ligados = sum([bool(st.session_state.get(f"{chave}_anotodo")), bool(st.session_state.get(f"{chave}_cats")),
                   st.session_state.get(f"{chave}_forma", "Todas") != "Todas",
                   bool(busca.strip() and st.session_state.get(f"{chave}_todos"))])
    todos_meses = False
    with c_mais.popover(f"⚙️ Mais filtros ({ligados})" if ligados else "⚙️ Mais filtros", width="stretch"):
        if st.toggle(f"Ver {ano} inteiro", key=f"{chave}_anotodo",
                     help="Desligado: só o mês escolhido na barra lateral."):
            mes = 0
        lancs = b.listar_lancamentos(ano, mes, conta_filtro()) if mes else \
            b.listar_lancamentos(ano, conta_id=conta_filtro())
        if busca.strip():
            todos_meses = st.toggle("Buscar em todos os meses", key=f"{chave}_todos")
            if todos_meses:
                lancs = b.listar_lancamentos(conta_id=conta_filtro())
        # todas as categorias, mesmo as que ainda não têm lançamento no período (antes só apareciam as usadas)
        cats_lista = sorted({c["nome"] for c in b.listar_categorias()} | {l["categoria"] for l in lancs})
        for c in st.session_state.get(f"{chave}_cats", []):  # filtro vindo de outra página
            if c not in cats_lista:
                cats_lista.append(c)
        cats_f = st.multiselect("Categorias", cats_lista, format_func=visual.rotulo, placeholder="Todas",
                                key=f"{chave}_cats")
        formas = sorted({l["forma"] for l in lancs if l["forma"]})
        forma_f = st.selectbox("Tipo de transação", ["Todas"] + formas, key=f"{chave}_forma")
    em_outras = [l for l in lancs if l["categoria"] in INCERTAS]

    termo = importador.normalizar_texto(busca) if busca.strip() else ""
    def passa(l):
        if tipo_f == "Entradas" and l["tipo"] != "entrada" or tipo_f == "Saídas" and l["tipo"] != "saida":
            return False
        if cats_f and l["categoria"] not in cats_f:
            return False
        if forma_f != "Todas" and l["forma"] != forma_f:
            return False
        if termo:
            alvo = importador.normalizar_texto(f"{l['descricao']} {l['pessoa'] or ''} {l['categoria']}")
            return all(p in alvo for p in termo.split())
        return True
    lancs = [l for l in lancs if passa(l)]

    contam = [l for l in lancs if not l["interna"]]
    ent = sum(l["valor"] for l in contam if l["tipo"] == "entrada")
    sai = sum(l["valor"] for l in contam if l["tipo"] == "saida")
    reais = lambda v: brl(v).replace("$", "\\$")
    with st.container(border=True):
        c1, c2, c3 = st.columns([3.4, 1.2, 0.7], vertical_alignment="center")
        c3.download_button("📤 Excel", relatorio.planilha(lancs), type="tertiary", on_click="ignore",
                           file_name=f"lancamentos-{ano}{f'-{mes:02d}' if mes else ''}.xlsx",
                           help="Baixa o que está na lista, já com os filtros.",
                           mime="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
        c1.markdown(f"Entradas :blue[**{reais(ent)}**] &nbsp;·&nbsp; Saídas :orange[**{reais(sai)}**] &nbsp;·&nbsp; "
                    f"Saldo **{reais(ent - sai)}** &nbsp;·&nbsp; {len(lancs)} lançamentos")
        if em_outras and c2.button(f"🔸 {len(em_outras)} em Outras · Categorizar", type="tertiary"):
            st.switch_page(PAGINAS["categorizar"])
    if cats_f:
        st.caption("Mostrando só: " + ", ".join(visual.rotulo(c) for c in cats_f) + ". Mude em Mais filtros.")

    if pendente := st.session_state.pop("_pedir_categoria", None):
        _janela_categoria(*pendente, None)
    elif st.session_state.pop("abrir_novo", False):
        janela_novo()
    elif (lid := st.session_state.pop("lanc_editar", None)) is not None:
        if l := next((x for x in b.listar_lancamentos() if x["id"] == lid), None):
            janela_editar(l)
    elif ids := st.session_state.pop("lanc_editar_varios", None):
        if escolhidos := [x for x in b.listar_lancamentos() if x["id"] in set(ids)]:
            janela_editar_varios(escolhidos, chave)

    txt_periodo = "todos os meses" if todos_meses else (f"{MESES[mes - 1].lower()}/{ano}" if mes else str(ano))
    if not lancs:
        if not b.ultimo_mes_com_dados():
            vazio("Você ainda não tem lançamentos", "Importe o extrato do banco (o jeito mais rápido) "
                  "ou use **➕ Novo lançamento**, na barra da esquerda, para anotar um gasto à mão.")
        elif busca.strip() or cats_f or tipo_f != "Todos" or forma_f != "Todas":
            st.info(f"Nada encontrado em {txt_periodo} com esses filtros. Tente apagar a busca ou "
                    "tirar algum filtro.", icon="🔎")
        else:
            st.info(f"Nenhum lançamento em {txt_periodo}. Troque o mês na barra da esquerda "
                    "ou importe o extrato deste mês.", icon="📅")
        return

    tabela_lancamentos(b, lancs, chave, celular)
    if not conta_filtro() and not todos_meses and tipo_f != "Entradas" and not termo and forma_f == "Todas":
        fats_p = [f for f in b.listar_faturas() if int(f["conta_em"][:4]) == ano
                  and (not mes or int(f["conta_em"][5:7]) == mes)]
        itens_p = [i for i in b.itens_fatura([f["id"] for f in fats_p]) if not cats_f or i["categoria"] in cats_f]
        if itens_p:
            st.caption(f"💳 Fora desta lista: **{brl(sum(i['valor'] for i in itens_p))}** em {len(itens_p)} compra(s) do "
                       "cartão" + (f" de {', '.join(cats_f)}" if cats_f else "") + ", que vêm da fatura. Elas entram nos "
                       "totais do Início, dos Gráficos e do Orçamento no lugar do pagamento da fatura. Para ver uma a "
                       "uma: Gráficos › 💳 Cartão de crédito.")


def _chave_lista():
    return f"lista_{st.session_state.get('perfil', '')}"


def _desmarcar_depois(chave):
    """Desmarca na próxima execução (o "Marcar todos" já está na tela nesta)."""
    st.session_state[f"{chave}_desmarcar"] = True
    st.session_state[f"{chave}_sel_versao"] = st.session_state.get(f"{chave}_sel_versao", 0) + 1


@st.dialog("Editar lançamentos")
def janela_editar_varios(escolhidos, chave):
    """O lápis com várias linhas marcadas: categoria e "Esse gasto é" de todas, ou excluir."""
    b = banco()
    n = len(escolhidos)
    ids = [l["id"] for l in escolhidos]
    saidas = [l for l in escolhidos if l["tipo"] == "saida"]
    entradas = [l for l in escolhidos if l["tipo"] == "entrada"]
    # entradas e saídas marcadas juntas aparecem separadas: uma descontada da outra não diz nada
    partes = [f"**{brl(sum(l['valor'] for l in lista))}** em {nome}"
              for nome, lista in (("saídas", saidas), ("entradas", entradas)) if lista]
    st.markdown(f"**{n} lançamentos marcados**, somando {' e '.join(partes)}.".replace("$", "\\$"))
    tipo = "saida" if saidas else "entrada"
    nomes = {c["id"]: c["nome"] for c in b.listar_categorias(tipo)}
    cat_id = st.selectbox("Categoria", [None, *nomes], key=f"{chave}_lote_cat",
                          format_func=lambda i: "Não mudar" if i is None else visual.rotulo(nomes[i]))
    if st.button(CRIAR_CATEGORIA, key=f"{chave}_lote_criar"):
        def depois(cid, nome, _):
            st.session_state.update({f"{chave}_lote_cat": cid, "lanc_editar_varios": ids})
        pedir_categoria(tipo, depois)
    if saidas and entradas:
        st.caption(f"Há entradas e saídas marcadas: a categoria muda só nas {len(saidas)} saída(s).")
    freq = st.selectbox(ROTULO_FREQ[tipo], ["Não mudar", *FREQUENCIAS], key=f"{chave}_lote_freq", help=AJUDA_FREQ)
    st.caption("Na troca de categoria, os outros de mesma descrição mudam junto e o app lembra nas próximas "
               "importações. Dá para desfazer.")
    if st.button("Salvar", type="primary", key=f"{chave}_lote_ok", disabled=cat_id is None and freq == "Não mudar"):
        if freq != "Não mudar":
            b.definir_fixa_lancamentos(ids, FREQUENCIAS[freq])
        if cat_id is not None:
            b.mudar_categoria_lancamentos(ids, cat_id)
            mudar_iguais({(l["descricao"], tipo, l["categoria_id"], cat_id) for l in escolhidos if l["tipo"] == tipo})
            b.aplicar_transferencias_internas()
        _desmarcar_depois(chave)
        st.session_state["_aviso_lanc"] = f"{n} lançamentos atualizados."
        st.rerun()
    with st.popover(f"🗑️ Excluir os {n}"):
        st.write(f"Excluir {n} lançamentos? Não dá para desfazer.")
        if st.button("Sim, excluir", type="primary", key=f"{chave}_lote_exc"):
            b.excluir_lancamentos(ids)
            _desmarcar_depois(chave)
            st.session_state["_aviso_lanc"] = f"{n} lançamentos excluídos."
            st.rerun()


def secao_nomes(b, grupos, perguntas):
    """Revisão dos nomes que o app juntou como a mesma empresa (e as dúvidas)."""
    st.caption("O app junta sozinho quando o nome só foi cortado, abreviado ou grudado. Na dúvida, pergunta. "
               "Trocar a categoria de um vale para o grupo.")
    md = lambda s: s.replace("$", "\\$").replace("*", "\\*")
    if perguntas:
        st.markdown(f"**É a mesma empresa?** ({len(perguntas)})")
        for p in perguntas[:15]:
            c1, c2, c3 = st.columns([5, 2, 2], vertical_alignment="center")
            c1.markdown(f"**{md(p['nome_a'])}** ({p['vezes_a']}x)  e  **{md(p['nome_b'])}** ({p['vezes_b']}x)")
            if c2.button("É a mesma", key=f"sim_{p['a']}|{p['b']}", type="primary", width="stretch"):
                b.juntar_nomes(p["a"], p["b"])
                st.rerun()
            if c3.button("São diferentes", key=f"nao_{p['a']}|{p['b']}", width="stretch"):
                b.nomes_diferentes(p["a"], p["b"])
                st.rerun()
    st.markdown(f"**Juntados** ({len(grupos)})" if grupos else "Nenhum nome juntado ainda.")
    for g in grupos[:60]:
        cats = ", ".join(sorted({c for v in g["categorias"].values() for c in v}))
        with st.expander(md(f"{g['nome']} · {g['vezes']} lançamentos · {cats}")):
            for v in g["variantes"]:
                c1, c2 = st.columns([6, 2], vertical_alignment="center")
                c1.markdown(f"{md(v['nome'])}  ·  {v['vezes']}x")
                if c2.button("Separar", key=f"sep_{g['chave']}|{v['chave']}", width="stretch",
                             help="Tira este nome do grupo"):
                    b.separar_nome(v["chave"])
                    st.rerun()
            for tipo in sorted(g["categorias"]):
                cats_t = b.listar_categorias(tipo)
                nomes_t = {c["id"]: c["nome"] for c in cats_t}
                c1, c2 = st.columns([6, 2], vertical_alignment="bottom")
                cid = c1.selectbox(f"Categoria de todos ({ROTULO_TIPO[tipo].lower()})", list(nomes_t), index=None,
                                   placeholder="escolha a categoria", format_func=lambda i: visual.rotulo(nomes_t[i]),
                                   key=f"cat_{tipo}_{g['chave']}")
                if c2.button("Aplicar", key=f"apl_{tipo}_{g['chave']}", disabled=cid is None, width="stretch"):
                    feito = b.mudar_categoria_grupo(g["chave"], tipo, cid)
                    if feito["lancamentos"] or feito["itens"]:
                        st.session_state.setdefault("iguais_feitos", []).append(feito)
                    st.rerun()
    with st.expander("Juntar dois nomes que o app não percebeu"):
        linhas = b._linhas_com_nome()
        rotulos = {}
        for *_, desc, chave, _ in linhas:
            rotulos.setdefault(chave, chave[7:].title() if chave.startswith("PESSOA ") else insights.nome_exibicao(desc))
        opcoes = sorted(rotulos, key=lambda c: rotulos[c].lower())
        a = st.selectbox("Este nome", opcoes, index=None, format_func=rotulos.get, key="juntar_a")
        outro = st.selectbox("é a mesma empresa que", opcoes, index=None, format_func=rotulos.get, key="juntar_b")
        if st.button("Juntar", disabled=not (a and outro and a != outro)):
            b.juntar_nomes(a, outro)
            st.rerun()


def pagina_categorias():
    b = banco()
    cabecalho("categorias", "Categorias")
    grupos_nomes, perguntas = b.grupos_de_nomes()
    aba_cat, aba_nomes, aba_regras, aba_fixas, aba_int, aba_comp = st.tabs(
        # nomes fixos: se o título de uma aba muda, o Streamlit volta para a primeira
        ["🏷️ Categorias", "🏪 Nomes parecidos", "⚙️ Regras automáticas", "🧾 Contas fixas", "🔁 Entre contas próprias",
         "📤 Exportar / importar categorias"], key="abas_categorias")
    with aba_nomes:
        secao_nomes(b, grupos_nomes, perguntas)
    with aba_regras:
        secao_regras()
    with aba_fixas:
        secao_fixas()
    with aba_int:
        secao_internos()
    with aba_comp:
        secao_compartilhar()
    with aba_cat:
        lista_categorias(b)


def escolher_emoji(chave, sugestao, automatico=None):
    """Botão com o emoji atual; abre uma janela com muitos emojis por grupo. Devolve o escolhido
    (ou a sugestão do app, enquanto a pessoa não escolher)."""
    k = f"emoji_{chave}"
    atual = emoji_escolhido(k) or ((automatico or sugestao) if st.session_state.get(k) == "auto" else sugestao)

    def _pegar(grupo):
        st.session_state[k] = st.session_state.get(f"{k}_{grupo}")
        st.session_state[f"{k}_proprio"] = ""
        for g in visual.EMOJIS:
            if g != grupo:
                st.session_state[f"{k}_{g}"] = None

    def _automatico():
        st.session_state[k] = "auto"
        st.session_state[f"{k}_proprio"] = ""
        for g in visual.EMOJIS:
            st.session_state[f"{k}_{g}"] = None

    with st.popover(f"{atual} Emoji", help="Escolha o emoji que aparece junto da categoria em todo o app."):
        abas = st.tabs(list(visual.EMOJIS))
        for aba, (grupo, emojis) in zip(abas, visual.EMOJIS.items()):
            with aba:
                st.pills(grupo, emojis.split(), key=f"{k}_{grupo}", label_visibility="collapsed",
                         on_change=_pegar, args=(grupo,))
        st.text_input("Ou cole outro emoji", key=f"{k}_proprio", max_chars=8,
                      placeholder="Ex.: 🦄 (no Windows: tecla Windows + ponto)")
        st.button("Deixar o app escolher pelo nome", key=f"{k}_auto", type="tertiary", on_click=_automatico)
    return atual


def emoji_escolhido(k):
    """O emoji que a pessoa escolheu no seletor `k` (o colado tem preferência), ou None."""
    v = (st.session_state.get(f"{k}_proprio") or "").strip() or st.session_state.get(k)
    return None if v == "auto" else (v or None)


def lista_categorias(b):
    c1, c2, c3, c4 = st.columns([3, 2, 1, 1], vertical_alignment="bottom")
    nome = c1.text_input("Nova categoria", key=f"nova_cat_nome_{st.session_state.get('cats_versao', 0)}")
    tipo = c2.selectbox("Tipo", ["saida", "entrada"], format_func=ROTULO_TIPO.get)
    with c3:
        emoji = escolher_emoji("nova_cat", visual.icone_automatico(nome) if nome.strip() else "🏷️")
    if c4.button("Adicionar", type="primary", width="stretch"):
        try:
            b.criar_categoria(nome, tipo, emoji_escolhido("emoji_nova_cat"))
            st.toast(f"Categoria {emoji} '{nome.strip()}' criada.")
            for k in [k for k in st.session_state if str(k).startswith("emoji_nova_cat")]:
                del st.session_state[k]
            st.session_state["cats_versao"] = st.session_state.get("cats_versao", 0) + 1
            st.rerun()
        except ValueError as e:
            st.error(str(e))
    with st.expander("🎨 Trocar o emoji de uma categoria"):
        todas = b.listar_categorias()
        e1, e2, e3 = st.columns([3, 1, 1], vertical_alignment="bottom")
        cat = e1.selectbox("Categoria", todas, format_func=lambda c: f"{visual.icone(c['nome'])} {c['nome']}",
                           key="emoji_trocar_cat")
        with e2:
            escolher_emoji(f"trocar_{cat['id']}", visual.icone(cat["nome"]), visual.icone_automatico(cat["nome"]))
        k = f"emoji_trocar_{cat['id']}"
        if e3.button("Salvar emoji", width="stretch",
                     disabled=not (st.session_state.get(k) or (st.session_state.get(f"{k}_proprio") or "").strip())):
            escolhido = emoji_escolhido(k)
            b.definir_icone_categoria(cat["id"], escolhido)
            for kk in [kk for kk in st.session_state if str(kk).startswith(k)]:
                del st.session_state[kk]
            st.toast(f"Emoji de '{cat['nome']}' agora é {escolhido or visual.icone_automatico(cat['nome'])}.")
            st.rerun()
    st.caption("Para renomear, clique duas vezes no nome. Para apagar, marque **Excluir**. Depois clique em "
               "**Salvar mudanças**. Categorias com lançamentos não podem ser excluídas.")
    col_s, col_e = st.columns(2, gap="large")
    mudancas = []
    for col, tipo in ((col_s, "saida"), (col_e, "entrada")):
        cats = b.listar_categorias(tipo)
        with col:
            st.markdown(f"##### {'Saídas' if tipo == 'saida' else 'Entradas'} ({len(cats)})")
            tabela = pd.DataFrame({"": [visual.icone(c["nome"]) for c in cats], "Nome": [c["nome"] for c in cats],
                                   "Excluir": False})
            ed = st.data_editor(tabela, hide_index=True, width="stretch", key=f"cats_{tipo}_{st.session_state.get('cats_versao', 0)}",
                                disabled=[""],
                                height=35 * (len(cats) + 1) + 3,
                                column_config={"": st.column_config.TextColumn(width="small"),
                                               "Excluir": st.column_config.CheckboxColumn(width="small")})
            for c, nome, exc in zip(cats, ed["Nome"], ed["Excluir"]):
                if exc:
                    mudancas.append(("excluir", c, None))
                elif (nome or "").strip() and nome.strip() != c["nome"]:
                    mudancas.append(("renomear", c, nome.strip()))
    saem = [c["nome"] for acao, c, _ in mudancas if acao == "excluir"]
    salvar = False
    if saem:
        with st.popover(f"Salvar mudanças ({len(mudancas)})"):
            st.markdown(f"Excluir **{digitado(', '.join(saem))}**? Não dá para desfazer.")
            salvar = st.button("Excluir e salvar", type="primary", key="cats_confirma")
    elif mudancas:
        salvar = st.button(f"Salvar mudanças ({len(mudancas)})", type="primary")
    if salvar:
        erros = []
        for acao, c, nome in mudancas:
            try:
                b.excluir_categoria(c["id"]) if acao == "excluir" else b.renomear_categoria(c["id"], nome)
            except ValueError as e:
                erros.append(f"{c['nome']}: {e}")
        st.session_state["cats_versao"] = st.session_state.get("cats_versao", 0) + 1
        for e in erros:
            st.error(e)
        if not erros:
            st.toast("Categorias salvas.", icon="✅")
            st.rerun()


def secao_fixas():
    """Quais categorias são contas fixas (o resto é gasto do dia a dia)."""
    b = banco()
    st.caption("Categorias de contas que vêm todo mês e são difíceis de cortar (aluguel, luz, internet, "
               "assinaturas...). Além delas, o app conta como fixo o que se repete todo mês com o mesmo valor "
               "e as parcelas. O resto é gasto do dia a dia.")
    nomes = sorted(c["nome"] for c in b.listar_categorias("saida") if not c.get("interna"))
    atuais = [n for n in b.categorias_fixas() if n in nomes]
    escolha = st.multiselect("Categorias de contas fixas", nomes, default=atuais, format_func=visual.rotulo,
                             key="fixas_escolha")
    if sorted(escolha) != sorted(atuais) and st.button("Salvar contas fixas", type="primary"):
        b.definir_categorias_fixas(escolha)
        st.toast("Contas fixas salvas. O Início já usa a lista nova.", icon="✅")
        st.rerun()


def secao_trazer_regras():
    """Lê um arquivo de regras (do Compartilhar de outra pessoa, do celular ou preparado para este perfil)."""
    import json
    b = banco()
    st.markdown("**📥 Importar categorias de um arquivo**")
    arq = st.file_uploader("Arquivo de regras (.json)", type=["json"], key="trazer_regras",
                           help="Um arquivo de regras: do botão abaixo, de outra pessoa ou preparado para você.")
    if not arq:
        return
    try:
        dados = json.loads(arq.getvalue().decode("utf-8"))
    except Exception:
        st.error("Este arquivo não é um arquivo de regras do app.")
        return
    regras = [r for r in dados.get("regras", []) if r.get("padrao") and r.get("categoria")]
    nomes = dados.get("nomes_internos", [])
    if regras:
        st.dataframe(pd.DataFrame({"Quando a descrição tiver": [r["padrao"] for r in regras],
                                   "Categoria": [visual.rotulo(r["categoria"]) for r in regras],
                                   "Tipo": ["Entrada" if r.get("tipo") == "entrada" else "Saída" for r in regras]}),
                     hide_index=True, width="stretch")
    if nomes:
        st.caption("Não contam como gasto nem entrada (dinheiro entre contas suas): " + ", ".join(nomes))
    if st.button(f"Usar estas {len(regras)} regra(s)", type="primary", disabled=not (regras or nomes)):
        n, nn, mudou = b.importar_regras(dados)
        st.toast(f"{n} regra(s) e {nn} nome(s) gravados; {mudou} lançamento(s) mudaram de categoria.", icon="✅")


def secao_compartilhar():
    """Gera um arquivo só com loja -> categoria para mandar ao responsável pelo app, que junta nas
    regras gerais da próxima versão."""
    import json
    b = banco()
    secao_trazer_regras()
    st.divider()
    st.markdown("**📤 Exportar categorias**")
    st.caption("Ajude o app a acertar mais para todo mundo: as lojas que você ensinou (ex.: EMPRESA X → Saúde) "
               "podem entrar nas próximas versões. O arquivo leva **só o nome da loja e a categoria**. "
               "Valores, datas, saldos, entradas e nomes de pessoas (PIX e transferências) nunca vão.")
    regras = b.regras_para_compartilhar()
    if not regras:
        st.info("Ainda não há regras para compartilhar. Elas surgem quando você corrige a categoria de um "
                "lançamento ou responde o \"Ajude a categorizar\" na importação.")
        return
    tabela = pd.DataFrame({"Enviar": True, "Loja (como aparece no extrato)": [x["padrao"] for x in regras],
                           "Categoria": [visual.rotulo(x["categoria"]) for x in regras]})
    editado = st.data_editor(tabela, hide_index=True, width="stretch", key="compartilhar",
                             disabled=["Loja (como aparece no extrato)", "Categoria"],
                             column_config={"Enviar": st.column_config.CheckboxColumn(width="small")})
    escolhidas = [x for x, enviar in zip(regras, editado["Enviar"]) if enviar]
    conteudo = json.dumps({"app": "Minhas Finanças", "arquivo": "regras-compartilhadas",
                           "versao": atualizar.versao_local(), "gerado_em": date.today().isoformat(),
                           "regras": escolhidas}, ensure_ascii=False, indent=1)
    st.download_button(f"📤 Exportar arquivo com {len(escolhidas)} regra(s)", conteudo.encode("utf-8"),
                       file_name=f"regras-compartilhadas-{date.today():%Y-%m-%d}.json",
                       mime="application/json", type="primary", disabled=not escolhidas)
    st.caption("Desmarque o que não quiser mandar. Depois envie o arquivo para quem cuida do app "
               "(por WhatsApp ou e-mail). Dá para abrir o arquivo no Bloco de Notas e conferir antes.")
    with st.expander("Ver o conteúdo do arquivo"):
        st.code(conteudo, language="json")


def secao_internos():
    b = banco()
    st.caption("PIX e transferências para estes nomes vão para \"Transferência entre contas\" e "
               "não contam como entrada nem saída (é o dinheiro mudando de conta). "
               "O nome do titular é preenchido sozinho a partir do extrato.")
    nomes = b.nomes_internos()
    for n in nomes:
        a, bt = st.columns([6, 1], vertical_alignment="center")
        a.write(f"👤 {n}")
        if bt.button("🗑️", key=f"int_{n}", help="Voltar a contar como entrada/saída"):
            mud = b.remover_nome_interno(n)
            st.toast(f"{mud} lançamento(s) voltaram a contar nos totais.")
            st.rerun()
    pessoas = sorted({l["pessoa"] for l in b.listar_lancamentos()
                      if l["pessoa"] and l["pessoa"] != importador.DESCONHECIDO} - set(nomes))
    with st.form("novo_interno", clear_on_submit=True):
        c1, c2 = st.columns([6, 1], vertical_alignment="bottom")
        escolha = c1.selectbox("Adicionar nome (ex.: outra conta do mesmo titular)", pessoas,
                               index=None, placeholder="Escolha uma pessoa dos PIX")
        if c2.form_submit_button("Adicionar", type="primary") and escolha:
            mud = b.adicionar_nome_interno(escolha)
            st.toast(f"{mud} lançamento(s) passaram para transferência entre contas.")
            st.rerun()


def secao_regras():
    b = banco()
    st.caption("Quando a descrição do extrato tem a palavra, o lançamento já entra na categoria. "
               "Use * para pedaços de palavra: VETERINARI* pega VETERINARIA e VETERINARIOS; "
               "*PET pega BITAPET.")
    cats = b.listar_categorias()
    rotulo = {c["id"]: f'{c["nome"]} ({"entrada" if c["tipo"] == "entrada" else "saída"})' for c in cats}
    with st.form("nova_regra", clear_on_submit=True):
        c1, c2, c3 = st.columns([3, 3, 1], vertical_alignment="bottom")
        palavra = c1.text_input("Se a descrição tiver", placeholder="Ex.: COBASI")
        cid = c2.selectbox("Vai para a categoria", list(rotulo), format_func=lambda c: visual.rotulo(rotulo[c]))
        if c3.form_submit_button("Adicionar", type="primary"):
            try:
                b.criar_regra(palavra, cid)
                n = b.aplicar_regras_fixas()
                st.toast(f"Regra criada. {n} lançamento(s) importado(s) recategorizado(s).")
            except ValueError as e:
                st.error(str(e))
    regras = b.listar_regras()
    if regras:
        busca = st.text_input("🔎 Procurar regra", placeholder="palavra ou categoria", key="busca_regras")
        alvo = importador.normalizar(busca) if busca else ""
        mostrar = [r for r in regras if not alvo or alvo in importador.normalizar(f"{r['padrao']} {r['categoria']}")]
        tabela = pd.DataFrame({"Excluir": False, "Se a descrição tiver": [r["padrao"] for r in mostrar],
                               "Vai para": [visual.rotulo(r["categoria"]) for r in mostrar]})
        editado = st.data_editor(tabela, hide_index=True, width="stretch", key=f"regras_tab_{alvo}",
                                 height=min(38 + 35 * len(mostrar), 420),
                                 disabled=["Se a descrição tiver", "Vai para"],
                                 column_config={"Excluir": st.column_config.CheckboxColumn(width="small")})
        marcadas = [r for r, x in zip(mostrar, editado["Excluir"]) if x]
        st.caption(f"{len(mostrar)} de {len(regras)} regras. Marque as que quiser apagar.")
        if marcadas:
            with st.popover(f"🗑️ Excluir {len(marcadas)} regra(s)"):
                st.markdown(f"Excluir {len(marcadas)} regra(s)? O que já está categorizado não muda.")
                if st.button("Excluir", type="primary", key=f"regras_exc_{alvo}"):
                    for r in marcadas:
                        b.excluir_regra(r["id"])
                    st.rerun()
    aprendidas = b.listar_regras(automaticas=True)
    if aprendidas:
        with st.expander(f"Escolhas aprendidas nas importações ({len(aprendidas)})"):
            st.dataframe(pd.DataFrame({"Descrição": [r["padrao"] for r in aprendidas],
                                       "Categoria": [r["categoria"] for r in aprendidas]}),
                         hide_index=True, width="stretch")


def pct(v, menor_e_melhor=True):
    """'▲ 12,3% (piora)'. Para despesas, cair é melhora."""
    if v is None or pd.isna(v):
        return "–"
    if abs(v) < 0.05:
        return "= 0%"
    melhora = (v < 0) == menor_e_melhor
    seta = "▲" if v > 0 else "▼"
    return f"{seta} {abs(v):.1f}%".replace(".", ",") + (" melhor" if melhora else " pior")


def delta_metric(v):
    return None if v is None else f"{v:+.1f}%".replace(".", ",")


def uso_orcamento(gasto, limite):
    if not limite:
        return "–"
    p = gasto / limite * 100
    return f"{'⚠️ ' if p > 100 else ''}{p:.0f}%"


def resumo_orcamento(cat, orc, b):
    nomes = {c["id"]: c["nome"] for c in b.listar_categorias("saida")}
    gasto = dict(zip(cat["categoria"], cat["atual"]))
    total_orc = sum(orc.values())
    total_gasto = sum(gasto.get(nomes.get(cid), 0) for cid in orc)
    estouro = [f"{nomes[cid]} ({brl(gasto.get(nomes[cid], 0) - v)} acima)"
               for cid, v in orc.items() if cid in nomes and gasto.get(nomes[cid], 0) > v]
    st.progress(min(total_gasto / total_orc, 1.0) if total_orc else 0.0,
                text=f"Orçamento do mês: {brl(total_gasto)} de {brl(total_orc)} "
                     f"({total_gasto / total_orc * 100:.0f}%) nas categorias com orçamento")
    if estouro:
        st.warning("Passou do orçamento: " + ", ".join(estouro))


def media_mensal_por_categoria(b, meses=3):
    """Média de gasto por categoria nos últimos `meses` meses que têm lançamentos."""
    df = analise.para_dataframe(b.lancamentos_com_faturas())
    df = df[df["tipo"] == "saida"]
    if df.empty:
        return {}
    ultimos = sorted({(a, m) for a, m in zip(df["ano"], df["mes"])})[-meses:]
    sel = df[[(a, m) in ultimos for a, m in zip(df["ano"], df["mes"])]]
    return (sel.groupby("categoria")["valor"].sum() / len(ultimos)).to_dict()


def _abrir_categoria_orc(cid):
    for k in [k for k in st.session_state if k.startswith("orcj_")]:
        del st.session_state[k]
    st.session_state["orc_aberta"] = cid


def _fechar_categoria_orc():
    st.session_state.pop("orc_aberta", None)


def _ver(tela, **mais):
    st.session_state.update({"orcj_tela": tela, **{f"orcj_{k}": v for k, v in mais.items()}})


def _ordenar_orc(campo):
    atual, desce = st.session_state.get("orcj_ordem", ("data", False))
    st.session_state["orcj_ordem"] = (campo, not desce if campo == atual else False)
    st.session_state["orcj_pag"] = 0


AJUDA_CATEGORIA = """
**O que é esta tela:** tudo o que entrou nesta categoria no mês escolhido, e quanto você quer gastar nela.

- **Orçamento:** digite o valor e clique em **Salvar**. *De … em diante* vale para este mês e os próximos.
  *Só em …* muda só este mês. Os meses anteriores não mudam. Valor **0** tira o orçamento.
- **Barra:** quanto já foi gasto. A bolinha verde está tranquila, a amarela está perto do limite e a vermelha passou.
- **Origem:** *Extrato* veio do banco, *Cartão* é uma compra da fatura, *À mão* foi você que anotou.
- **Mover:** o gasto está na categoria errada? Escolha a certa. *Todos iguais* leva junto os de mesmo nome,
  também de outros meses; *Só este* muda apenas esse.
- **Adicionar gasto:** primeiro procure se ele já está no programa, em outra categoria, e clique em **Trazer**.
  Só anote um novo se não achar, para não contar duas vezes.
- **🗑️ Apagar:** aparece só no que foi anotado à mão. O que veio do banco ou do cartão só muda de categoria.
- **Ordenar e procurar:** clique em Data, Descrição ou Valor para ordenar; use a busca para achar pelo nome.
- O que você muda aqui vale no programa todo: Início, gráficos, previsão e relatório.
"""


@st.dialog("Orçamento da categoria", width="large", on_dismiss=_fechar_categoria_orc)
def janela_categoria_orc():
    b = banco()
    cid = st.session_state["orc_aberta"]
    ano, mes = periodo()
    ref, nome_mes = f"{ano}-{mes:02d}", MESES[mes - 1].lower()
    cats = {c["id"]: c for c in b.listar_categorias("saida") if not c.get("interna")}
    if cid not in cats:
        return _fechar_categoria_orc()
    nome = cats[cid]["nome"]
    tela = st.session_state.get("orcj_tela", "lista")
    c1, c2 = st.columns([4, 1.4], vertical_alignment="center")
    c1.subheader(f"{visual.rotulo(nome)} · {MESES[mes - 1]} {ano}")
    with c2.popover("❓ Como usar", width="stretch"):
        st.markdown(AJUDA_CATEGORIA)
    if tela != "lista":
        st.button("← Voltar para a lista", on_click=_ver, args=("lista",), key="orcj_voltar")
        return {"mover": _mover_orc, "apagar": _apagar_orc, "adicionar": _adicionar_orc}[tela](b, cid, cats, ano, mes)
    aviso_iguais("orc")

    itens = orcamento.itens(b, cid, ano, mes)
    limite = orcamento.do_mes(b, ref).get(cid, 0.0)
    gasto = sum(i["valor"] for i in itens)
    with st.container(border=True):
        v1, v2, v3 = st.columns([2, 3, 1], vertical_alignment="bottom")
        valor = campo_valor(v1, "Orçamento (R$)", float(limite), key=f"orcj_valor_{cid}_{ref}")
        so = v2.radio("Vale", [False, True], horizontal=True, key="orcj_so",
                      format_func=lambda x: f"Só em {nome_mes}" if x else f"De {nome_mes} em diante")
        if v3.button("Salvar", type="primary", width="stretch", key="orcj_salvar"):
            orcamento.definir(b, cid, valor, ref, so_este=so)
            st.rerun()
        if limite:
            sobra = limite - gasto
            cor = "🔴" if sobra < 0 else "🟡" if gasto >= 0.9 * limite else "🟢"
            st.progress(min(gasto / limite, 1.0), text=f"{cor} {brl(gasto)} de {brl(limite)} · "
                        + (f"passou {brl(-sobra)}" if sobra < 0 else f"sobram {brl(sobra)}"))
        else:
            st.caption(f"{brl(gasto)} gastos em {nome_mes}. Sem orçamento nesta categoria.")

    b1, b2 = st.columns([3, 1.3], vertical_alignment="center")
    busca = b1.text_input("Procurar", placeholder="🔎 Procurar nesta categoria", label_visibility="collapsed",
                          key="orcj_busca", on_change=lambda: st.session_state.update(orcj_pag=0))
    b2.button("➕ Adicionar gasto", type="primary", width="stretch", on_click=_ver, args=("adicionar",), key="orcj_add")

    campo, desce = st.session_state.get("orcj_ordem", ("data", False))
    vistos = [i for i in itens if visual._sem_acento(busca).lower() in visual._sem_acento(i["descricao"]).lower()]
    vistos.sort(key=lambda i: i[campo].lower() if campo == "descricao" else i[campo], reverse=desce)
    if not vistos:
        st.info("Nada encontrado." if itens else f"Nenhum gasto nesta categoria em {nome_mes}.")
        return
    seta = lambda c: (" ↓" if desce else " ↑") if c == campo else ""
    with st.container(horizontal=True, key="orcj_ordens"):
        for c, rotulo in (("data", "Data"), ("descricao", "Descrição"), ("valor", "Valor")):
            st.button(rotulo + seta(c), key=f"orcj_ord_{c}", type="tertiary", on_click=_ordenar_orc, args=(c,))
    por = 4 if e_celular() else 6
    paginas = (len(vistos) - 1) // por + 1
    pag = min(st.session_state.get("orcj_pag", 0), paginas - 1)
    for i in vistos[pag * por:(pag + 1) * por]:
        chave = f"{i['fonte']}_{i['id']}"
        with st.container(border=True):
            texto = f"**{digitado(i['descricao'])}**  \n{date.fromisoformat(i['data']):%d/%m} · {i['rotulo']}"
            if e_celular():
                st.markdown(f"{texto} · **{brl(i['valor'])}**".replace("R$", "R\\$"))
                botoes = st.container(horizontal=True)
                mover, apagar = botoes, botoes
            else:
                t1, t2, mover, apagar = st.columns([4, 1.4, 1.2, 0.6], vertical_alignment="center")
                t1.markdown(texto)
                t2.markdown(f"**{brl(i['valor'])}**".replace("R$", "R\\$"))
            mover.button("↪ Mover", key=f"orcj_mover_{chave}", on_click=_ver, args=("mover",),
                         kwargs={"item": i, "para": None})
            if i["pode_apagar"]:
                apagar.button("🗑️", key=f"orcj_apagar_{chave}", help="Apagar (anotado à mão)", on_click=_ver,
                              args=("apagar",), kwargs={"item": i})
    p1, p2, p3 = st.columns([1, 2, 1], vertical_alignment="center")
    p1.button("‹ Anterior", disabled=pag == 0, on_click=lambda: st.session_state.update(orcj_pag=pag - 1),
              width="stretch", key="orcj_ant")
    p2.caption(f"Página {pag + 1} de {paginas} · {len(vistos)} lançamento(s)")
    p3.button("Próxima ›", disabled=pag >= paginas - 1, width="stretch", key="orcj_prox",
              on_click=lambda: st.session_state.update(orcj_pag=pag + 1))


def _mover_orc(b, cid, cats, ano, mes):
    i, para = st.session_state["orcj_item"], st.session_state.get("orcj_para")
    de = i["categoria_id"]
    st.markdown(f"**{digitado(i['descricao'])}** · {date.fromisoformat(i['data']):%d/%m} · "
                + brl(i["valor"]).replace("$", "\\$") + f" · está em **{visual.rotulo(cats[de]['nome'])}**"
                if de in cats else f"**{digitado(i['descricao'])}**")
    if not para:
        para = st.pills("Mover para", [c for c in cats if c != de], key="orcj_destino",
                        format_func=lambda c: visual.rotulo(cats[c]["nome"]))
        with st.popover("➕ Criar categoria nova"):
            novo = st.text_input("Nome", key="orcj_nova", placeholder="Ex.: Viagens").strip()
            if st.button("Criar e escolher", type="primary", key="orcj_criar") and novo:
                st.session_state["orcj_para"] = criar_ou_achar_categoria(b, novo, "saida")
                st.rerun()
    if not para:
        return
    nomes = b.listar_categorias("saida")
    destino = next(c["nome"] for c in nomes if c["id"] == para)
    st.markdown(f"Para: **{visual.rotulo(destino)}**")
    feito = b.mudar_iguais(i["descricao"], "saida", de, para, simular=True)
    n = len(feito["lancamentos"]) + len(feito["itens"])
    todos = False
    if n > 1:
        todos = st.radio("O que mover?", [True, False], key="orcj_todos",
                         format_func=lambda t: f"Todos iguais ({n}), também os de outros meses" if t else "Só este")
    fixas = b.categorias_fixas()
    origem = cats[de]["nome"] if de in cats else ""
    if (origem in fixas) != (destino in fixas):
        st.warning("A previsão dos próximos meses vai mudar, porque uma dessas categorias é conta fixa.", icon="⚠️")
    if st.button("Mover", type="primary", key="orcj_confirmar"):
        if i["fonte"] == "cartao":
            b.mudar_categoria_item_fatura(i["id"], para)
        else:
            b.mudar_categoria_lancamentos([i["id"]], para)
        if todos:
            mudar_iguais([(i["descricao"], "saida", de, para)])
        b.aplicar_transferencias_internas()
        _ver("lista", para=None)
        st.rerun()


def _apagar_orc(b, cid, cats, ano, mes):
    i = st.session_state["orcj_item"]
    st.warning(f"Apagar **{digitado(i['descricao'])}**, de {date.fromisoformat(i['data']):%d/%m}, "
               + brl(i["valor"]).replace("$", "\\$")
               + "? Ele sai do saldo, do Início e dos gráficos. Não dá para desfazer.", icon="🗑️")
    if st.button("Sim, apagar", type="primary", key="orcj_sim_apagar"):
        b.excluir_lancamento(i["id"])
        _ver("lista")
        st.rerun()


def _adicionar_orc(b, cid, cats, ano, mes):
    nome_mes = MESES[mes - 1].lower()
    st.markdown("**1. Já está no programa?** Traga de outra categoria, sem contar em dobro.")
    busca = st.text_input("Procurar", placeholder=f"🔎 Nome ou valor em {nome_mes}", key="orcj_outros",
                          label_visibility="collapsed")
    q = visual._sem_acento(busca).lower()
    outros = [i for i in orcamento.itens(b, None, ano, mes) if i["categoria_id"] != cid
              and (q in visual._sem_acento(i["descricao"]).lower() or q in brl(i["valor"]).lower())]
    if not q:
        st.caption("Escreva o nome ou o valor para procurar.")
    for i in (outros[:4] if q else []):
        with st.container(border=True, horizontal=True, vertical_alignment="center"):
            st.markdown(f"{date.fromisoformat(i['data']):%d/%m} · **{digitado(i['descricao'])}** · "
                        + brl(i["valor"]).replace("$", "\\$") + f" · em {visual.rotulo(i['categoria'])}")
            st.button("Trazer", key=f"orcj_trazer_{i['fonte']}_{i['id']}", type="primary", on_click=_ver,
                      args=("mover",), kwargs={"item": i, "para": cid})
    if q and not outros:
        st.caption("Não achei. Anote abaixo.")
    elif q and len(outros) > 4:
        st.caption(f"Mais {len(outros) - 4} parecido(s): escreva mais do nome.")
    st.markdown("**2. Não achou?** Anote um gasto novo.")
    hoje = date.today()
    padrao = hoje if (hoje.year, hoje.month) == (ano, mes) else date(ano, mes, calendar.monthrange(ano, mes)[1])
    with st.form("orcj_novo", clear_on_submit=False):
        f1, f2, f3 = st.columns([1.3, 3, 1.2])
        quando = f1.date_input("Data", value=padrao, format="DD/MM/YYYY")
        descricao = f2.text_input("Descrição")
        valor = campo_valor(f3, "Valor (R$)", None)
        enviado = st.form_submit_button("Anotar", type="primary")
    dados = None
    if enviado:
        if not descricao.strip() or not valor:
            return st.warning("Preencha a descrição e o valor.")
        dados = {"data_": quando, "descricao": descricao, "valor": valor, "tipo": "saida", "categoria_id": cid}
    if salvar_sem_dobrar(b, "orc", dados):
        _ver("lista")
        st.rerun()


def pagina_orcamento():
    b = banco()
    cabecalho("orcamento", "Orçamento mensal")
    if not b.orcamento_visto():
        st.info(f"Olá, {st.session_state['perfil']}! Defina quanto pretende gastar por mês em cada "
                "categoria. Deixe 0 nas que não quiser controlar. Dá para mudar depois aqui mesmo.")
        if st.button("Pular por enquanto"):
            b.pular_orcamento()
            st.switch_page(PAGINAS["resumo"])
    ano, mes = periodo()
    ref = f"{ano}-{mes:02d}"
    orc = orcamento.do_mes(b, ref)
    media = media_mensal_por_categoria(b)
    if not b.ultimo_mes_com_dados():
        st.caption("💡 Ainda não há gastos importados, então a coluna **Média gasta/mês** está zerada. "
                   "Depois de importar extratos, ela mostra quanto você costuma gastar em cada categoria.")
    cats = [c for c in b.listar_categorias("saida") if not c.get("interna")]
    cats = [c for c in cats if c["nome"] != "Transferência entre contas"]
    cats.sort(key=lambda c: -media.get(c["nome"], 0.0))  # as que mais pesam primeiro
    lancs_mes = b.lancamentos_com_faturas(ano, mes)  # compras do cartão contam na categoria delas
    gasto_mes = {}
    for l in lancs_mes:
        if l["tipo"] == "saida" and not l["interna"]:
            gasto_mes[l["categoria"]] = gasto_mes.get(l["categoria"], 0.0) + l["valor"]
    usadas = [c for c in cats if media.get(c["nome"], 0.0) > 0 or orc.get(c["id"]) or gasto_mes.get(c["nome"])]
    vazias = [c for c in cats if c not in usadas]

    def tabela(lista, chave, altura=True):
        df = pd.DataFrame({
            "Categoria": [visual.rotulo(c["nome"]) for c in lista],
            "Média gasta/mês": [media.get(c["nome"], 0.0) for c in lista],
            f"Gasto em {MESES[mes - 1][:3].lower()}": [gasto_mes.get(c["nome"], 0.0) for c in lista],
            "Usado": [round(gasto_mes.get(c["nome"], 0.0) / orc[c["id"]] * 100) if orc.get(c["id"]) else None
                      for c in lista],
            "Orçamento (R$)": pd.Series([orc.get(c["id"], 0.0) for c in lista], dtype="float"),
        })
        return st.data_editor(
            em_reais(df, ["Média gasta/mês", df.columns[2]]), hide_index=True, width="stretch", key=f"{chave}_{st.session_state['perfil']}_{ref}",
            height=35 * (len(df) + 1) + 3 if altura else "auto",
            disabled=[c for c in df.columns if c != "Orçamento (R$)"],
            column_config={
                "Orçamento (R$)": st.column_config.NumberColumn(min_value=0, step=10, format="localized"),
                "Usado": st.column_config.ProgressColumn(format="%d%%", min_value=0, max_value=100,
                                                         help="Quanto do orçamento já foi gasto neste mês"),
            })

    if aviso := st.session_state.pop("_aviso_orc", None):
        st.success(aviso)
    com_valor = [c for c in usadas if orc.get(c["id"]) or gasto_mes.get(c["nome"])]
    if com_valor:
        st.caption(f"Clique em **Abrir** para mudar o valor e ver o que entrou na categoria em {MESES[mes - 1].lower()}.")
    for c in com_valor:
        limite, gasto = orc.get(c["id"], 0.0), gasto_mes.get(c["nome"], 0.0)
        with st.container(border=True):
            c1, c2, c3 = st.columns([3, 5, 1.2], vertical_alignment="center")
            c1.markdown(f"**{visual.rotulo(c['nome'])}**")
            if limite:
                c2.progress(min(gasto / limite, 1.0), text=f"{brl(gasto)} de {brl(limite)} · {uso_orcamento(gasto, limite)}")
            else:
                c2.caption(f"{brl(gasto)} gastos · sem orçamento")
            c3.button("Abrir", key=f"orc_abrir_{c['id']}", width="stretch", on_click=_abrir_categoria_orc,
                      args=(c["id"],))
    st.markdown(f"**Total do orçamento:** {brl(sum(orc.values()))} em {MESES[mes - 1].lower()}")
    if st.session_state.get("orc_aberta"):
        janela_categoria_orc()

    with st.expander("✏️ Definir várias categorias de uma vez", expanded=not orc):
        st.caption(f"Os valores salvos aqui valem de {MESES[mes - 1].lower()} em diante. "
                   "A média considera os últimos 3 meses com lançamentos, só para servir de referência. "
                   "Clique duas vezes na coluna Orçamento para digitar. Deixe 0 nas que não quiser controlar.")
        editado = tabela(usadas, "orc")
        edit_vazias = None
        if vazias:
            with st.expander(f"Categorias sem gastos ({len(vazias)})"):
                edit_vazias = tabela(vazias, "orc_vazias")
        todas = usadas + vazias
        valores_ed = list(editado["Orçamento (R$)"]) + (list(edit_vazias["Orçamento (R$)"]) if edit_vazias is not None
                                                         else [0.0] * len(vazias))
        total = sum(0 if pd.isna(v) else v for v in valores_ed)
        c1, c2 = st.columns([3, 1], vertical_alignment="center")
        c1.markdown(f"**Total do orçamento:** {brl(total)} por mês")
        if c2.button("Salvar orçamento", type="primary", width="stretch"):
            valores = {c["id"]: (None if pd.isna(v) or v <= 0 else v) for c, v in zip(todas, valores_ed)}
            # vale do mês escolhido em diante: os meses anteriores continuam como estavam
            n = sum(orcamento.definir(b, cid, v, ref) for cid, v in valores.items() if (v or 0) != orc.get(cid, 0))
            st.session_state["_aviso_orc"] = f"Orçamento salvo ({n} categoria(s))." if n else "Nada mudou."
            st.rerun()

    hist = b.historico_orcamento()
    if hist:
        with st.expander(f"Histórico de alterações ({len(hist)})"):
            st.dataframe(em_reais(pd.DataFrame({
                "Quando": [pd.Timestamp(h["alterado_em"]) for h in hist],
                "Categoria": [visual.rotulo(h["categoria"]) for h in hist],
                "Antes": [h["valor_anterior"] for h in hist],
                "Depois": [h["valor_novo"] for h in hist],
            }), ["Antes", "Depois"]).format(brl, subset=["Depois"], na_rep="removido"), hide_index=True, width="stretch",
                column_config={"Quando": st.column_config.DatetimeColumn(format="DD/MM/YYYY HH:mm")})


def em_reais(df, colunas, vazio="–"):
    """Mostra as colunas em R$ mas guarda o número: ao clicar no título, ordena pelo valor, não pelo texto."""
    df = df.assign(**{c: pd.to_numeric(df[c], errors="coerce") for c in colunas})  # "–" fica vazio
    return df.style.format(brl, subset=colunas, na_rep=vazio)


def coluna_mes(formato="MM/YYYY"):
    """Coluna de mês guardada como data: ao clicar no título, ordena de janeiro a dezembro (ou o contrário).
    Como texto, ordenaria pelo alfabeto (abr, ago, dez...)."""
    return st.column_config.DateColumn(format=formato)


def variacao_txt(atual, anterior, menor_e_melhor=True):
    """Variação legível: "novo", "zerou", % normal, ou diferença em R$ quando o % fica absurdo
    (mês anterior com quase nada)."""
    atual, anterior = float(atual or 0), float(anterior or 0)
    if not anterior and not atual:
        return "–"
    if not anterior:
        return "novo"
    if not atual:
        return "zerou · " + ("melhor" if menor_e_melhor else "pior")
    v = analise.variacao(atual, anterior)
    if abs(v) < 0.05:
        return "= 0%"
    melhora = (v < 0) == menor_e_melhor
    seta = "▲" if v > 0 else "▼"
    if abs(v) > 200 or anterior < 50:
        quanto = f"{brl(abs(atual - anterior))} {'a mais' if v > 0 else 'a menos'}"
    else:
        quanto = f"{abs(v):.1f}%".replace(".", ",")
    return f"{seta} {quanto} · {'melhor' if melhora else 'pior'}"


def delta_kpi(atual, anterior):
    if not anterior:
        return None
    v = analise.variacao(atual, anterior)
    if abs(v) > 200:
        return f"{'+' if atual > anterior else '-'}{brl(abs(atual - anterior))}"
    return f"{v:+.1f}%".replace(".", ",")


def delta_saldo(atual, anterior):
    """Argumentos da comparação do quadro Sobrou/Faltou no mês."""
    if (atual < 0) != (anterior < 0) and anterior:  # virou de sobra para falta (ou o contrário): em reais
        return {"delta": f"{'+' if atual > anterior else '-'}{brl(abs(atual - anterior))}"}
    valor, base, inverter = analise.comparacao_saldo(atual, anterior)
    return {"delta": delta_kpi(valor, base), "delta_color": "inverse" if inverter else "normal"}


STATUS_OK, STATUS_ATENCAO, STATUS_ESTOURO = "#0aac23", "#fbb315", "#dc3c3d"


def grafico_orcamento(cat, orc, b):
    """Barras de gasto x limite por categoria com orçamento, coloridas pelo status."""
    nomes = {c["id"]: c["nome"] for c in b.listar_categorias("saida")}
    gasto = dict(zip(cat["categoria"], cat["atual"]))
    linhas = []
    for cid, limite in orc.items():
        if cid not in nomes:
            continue
        g = float(gasto.get(nomes[cid], 0))
        p = g / limite * 100
        status = "Passou" if p > 100 else ("Perto do limite" if p >= 80 else "Dentro")
        linhas.append({"categoria": nomes[cid], "gasto": g, "limite": limite, "p": p, "status": status,
                       "rotulo": f"{brl(g)} / {brl(limite)} · {p:.0f}%"
                                 + (" ⚠️" if p > 100 else "")})
    if not linhas:
        return
    d = pd.DataFrame(linhas).sort_values("p", ascending=False)
    d["categoria"] = d["categoria"].map(visual.rotulo)
    d["max"] = d[["gasto", "limite"]].max(axis=1)
    ordem = list(d["categoria"])
    y = alt.Y("categoria:N", sort=ordem, title=None, axis=alt.Axis(labelLimit=160, labelColor=cor_texto(), labelFontSize=12))
    fundo = alt.Chart(d).mark_bar(color=cor_trilho(), cornerRadiusEnd=4, size=14, yOffset=8).encode(
        y=y, x=alt.X("limite:Q", axis=None, scale=alt.Scale(domainMax=float(d["max"].max()) * 1.05)))
    barra = alt.Chart(d).mark_bar(cornerRadiusEnd=4, size=14, yOffset=8).encode(
        y=y, x="gasto:Q",
        color=alt.Color("status:N", legend=None,
                        scale=alt.Scale(domain=["Dentro", "Perto do limite", "Passou"],
                                        range=[STATUS_OK, STATUS_ATENCAO, STATUS_ESTOURO])),
        tooltip=[alt.Tooltip("categoria:N", title="Categoria"), alt.Tooltip("rotulo:N", title="Gasto"),
                 alt.Tooltip("status:N", title="Situação")])
    marca = alt.Chart(d).mark_tick(color=cor_texto(), thickness=2, size=22, yOffset=8).encode(y=y, x="limite:Q")
    texto = alt.Chart(d).mark_text(align="left", baseline="middle", dy=-9, fontSize=12, color=cor_texto()).encode(
        y=y, x=alt.datum(0), text="rotulo:N")  # texto em cima da barra: nunca fica cortado
    st.altair_chart((fundo + barra + marca + texto).properties(height=52 * len(d) + 10), width="stretch")
    total_orc = d["limite"].sum()
    total_gasto = d["gasto"].sum()
    st.caption(f"Total nas categorias com orçamento: {brl(total_gasto)} de {brl(total_orc)} "
               f"({total_gasto / total_orc * 100:.0f}%). Verde: dentro · amarelo: acima de 80% · "
               "vermelho: passou. O traço marca o limite.")


def mapa_calor(df, ano, mes, meses=12):
    """Categorias de despesa (linhas) x meses (colunas). A cor compara cada mês com a média da própria
    categoria: laranja = acima do normal, azul = abaixo, cinza = perto da média."""
    serie = analise.serie_mensal(df, ano, mes, meses)
    meses_mapa = list(zip(serie["ano"], serie["mes"], serie["rotulo"]))
    d, ordem = graficos.dados_mapa(df, meses_mapa)
    if d.empty:
        st.info("Sem despesas no período.")
        return
    st.altair_chart(graficos.grafico_mapa(d, ordem, [p[2] for p in meses_mapa], visual.rotulo, tema_escuro(),
                                          cor_fundo()), width="stretch")
    st.caption("Cada linha é comparada com a **média da própria categoria** no período: :orange[laranja] = "
               "gastou mais que o normal (forte = 30% ou mais), :blue[azul] = menos, cinza = perto da média (±10%). "
               "Passe o mouse para ver os valores.")


def tema_escuro():
    return getattr(getattr(st.context, "theme", None), "type", None) == "dark"


def cor_texto():
    return "#e8edf3" if tema_escuro() else "#1d2633"


def cor_fundo():
    """Mesma cor do fundo da página (config.toml): separa fatias e células sem riscar de branco no escuro."""
    return "#0f141b" if tema_escuro() else "#f6f8fb"


def cor_trilho():
    """Fundo neutro de barras (o "trilho" do orçamento)."""
    return "#2a3543" if tema_escuro() else "#dfe5ee"


def grafico_rosca(cat_atual, centro, titulo_var=None):
    """Rosca de despesas. cat_atual: categoria, atual, participacao e (opcional) var_txt."""
    cat_atual = cat_atual.copy()
    if len(cat_atual) > 8:  # no máximo 8 fatias
        cartao = list(cat_atual["categoria"]).index(analise.CARTAO) if analise.CARTAO in set(cat_atual["categoria"]) else 0
        if cartao >= 7:  # o cartão não some dentro de "Demais": é nele que se clica para ver o que tem
            ordem = list(range(len(cat_atual)))
            ordem.insert(6, ordem.pop(cartao))
            cat_atual = cat_atual.iloc[ordem]
        resto = cat_atual.iloc[7:]
        extra = {"categoria": "Demais", "atual": resto["atual"].sum(), "participacao": resto["participacao"].sum()}
        if "mes_anterior" in cat_atual:
            extra["mes_anterior"] = resto["mes_anterior"].sum()
        cat_atual = pd.concat([cat_atual.iloc[:7], pd.DataFrame([extra])], ignore_index=True)
    cat_atual["ordem"] = range(len(cat_atual))
    cat_atual["valor_txt"] = cat_atual["atual"].map(brl)
    cat_atual["part_txt"] = cat_atual["participacao"].map(lambda v: "<1%" if v < 1 else f"{v:.0f}%")
    tooltip = [alt.Tooltip("categoria:N", title="Categoria"),
               alt.Tooltip("valor_txt:N", title="Valor"),
               alt.Tooltip("part_txt:N", title="Do total")]
    if titulo_var and "mes_anterior" in cat_atual:
        cat_atual["var_txt"] = [variacao_txt(a, p) for a, p in zip(cat_atual["atual"], cat_atual["mes_anterior"])]
        tooltip.append(alt.Tooltip("var_txt:N", title=titulo_var))
    cat_atual["legenda"] = cat_atual["categoria"].map(visual.rotulo) + "  " + cat_atual["part_txt"]
    legendas = list(cat_atual["legenda"])
    cores = visual.cores(list(cat_atual["categoria"]))
    base = alt.Chart(cat_atual).encode(
        theta=alt.Theta("atual:Q", stack=True),
        order=alt.Order("ordem:Q"),
        color=alt.Color("legenda:N", sort=legendas,
                        scale=alt.Scale(domain=legendas, range=cores),
                        legend=alt.Legend(title=None, orient="bottom", columns=2, labelFontSize=12,
                                          symbolType="circle", symbolSize=140, labelLimit=220,
                                          labelColor=cor_texto())),
        tooltip=tooltip,
    )
    rosca = base.mark_arc(innerRadius=70, outerRadius=115, stroke=cor_fundo(), strokeWidth=2)
    meio = alt.Chart(pd.DataFrame({"t": [centro]})).mark_text(
        fontSize=16, fontWeight="bold", color=cor_texto()).encode(text="t:N")
    # altura = rosca + linhas da legenda (2 por linha), com folga para não cortar
    altura = 2 * 115 + 30 + 32 * ((len(legendas) + 1) // 2)
    st.altair_chart((rosca + meio).properties(height=altura, padding={"top": 12, "bottom": 8}), width="stretch")


def para_onde_foi(b, df, ano, mes, saidas):
    """A rosca do mês. Com fatura importada no mês, começa com o cartão numa fatia só, que abre por dentro."""
    def do_cartao(a, m):
        return [(l["categoria"], l["valor"]) for l in b.lancamentos_com_faturas(a, m, conta_filtro())
                if l.get("origem") == "cartão"]

    cat = analise.despesas_por_categoria(df, ano, mes)
    itens = do_cartao(ano, mes)
    chave = f"cartao_{st.session_state.get('perfil', '')}_{ano}_{mes}"
    dentro_aberto = bool(itens) and st.session_state.get(chave + "_aberto", False)
    if dentro_aberto:
        _, dentro = analise.cartao_junto(dict(zip(cat["categoria"], cat["atual"])), itens)
        c_titulo, c_voltar = st.columns([3, 1], vertical_alignment="center")
        c_titulo.subheader("💳 Cartão de crédito · por dentro")
        if c_voltar.button("‹ Voltar", key=chave + "_voltar", type="primary", width="stretch"):
            st.session_state[chave + "_aberto"] = False
            st.rerun()
        total = sum(v for _, v in dentro)
        d = pd.DataFrame(dentro, columns=["categoria", "atual"])
        d["participacao"] = d["atual"] / total * 100
        grafico_rosca(d, brl(total))
        st.caption("As porcentagens aqui são sobre o total do cartão. Os totais do mês não mudam.")
        return
    st.subheader("Para onde foi o dinheiro", help="**Cartão junto:** as compras das faturas do mês numa fatia só, "
                 "que você abre para ver o que tem dentro. **Por categoria:** cada compra do cartão somada à categoria "
                 "dela." if itens else None)
    junto = False
    if itens:
        junto = st.segmented_control("Como mostrar", ["Cartão junto", "Por categoria"], default="Cartão junto",
                                     key=f"ver_cartao_{st.session_state.get('perfil', '')}",
                                     label_visibility="collapsed") != "Por categoria"
    if junto:
        antes = dict(analise.cartao_junto(dict(zip(cat["categoria"], cat["mes_anterior"])),
                                          do_cartao(*analise.mes_anterior(ano, mes)))[0])
        fatias, _ = analise.cartao_junto(dict(zip(cat["categoria"], cat["atual"])), itens)
        cat = pd.DataFrame(fatias, columns=["categoria", "atual"])
        cat["participacao"] = cat["atual"] / cat["atual"].sum() * 100
        cat["mes_anterior"] = [antes.get(c, 0.0) for c in cat["categoria"]]
    cat = cat[cat["atual"] > 0]
    if cat.empty:
        st.caption("Sem despesas neste mês.")
        return
    grafico_rosca(cat, brl(saidas), "vs mês anterior")
    if junto and st.button("💳 Ver o que tem no cartão ›", key=chave + "_abrir", type="primary", width="stretch"):
        st.session_state[chave + "_aberto"] = True
        st.rerun()


def secao_cartao(b, ano, mes):
    """Aba do painel: a fatura do cartão que vence no mês escolhido (de um cartão ou de todos)."""
    for par in b.faturas_repetidas():
        a, c = par
        rotulo = [f"vencimento {pd.Timestamp(f['vencimento']):%d/%m/%Y} · final {f['cartao'] or '?'} · "
                  f"{brl(f['total_lancamentos'])}" for f in par]
        with st.container(border=True):
            st.markdown(f"**👯 Estas duas faturas parecem a mesma** e estão contando em dobro:  \n{rotulo[0]}  \n"
                        f"{rotulo[1]}".replace("$", "\\$"))
            c1, c2, c3 = st.columns(3)
            for coluna, fora, fica in ((c1, a, c), (c2, c, a)):
                if coluna.button(f"Apagar a de {pd.Timestamp(fora['vencimento']):%d/%m}", width="stretch",
                                 key=f"fat_dobro_{a['id']}_{c['id']}_{fora['id']}"):
                    b.excluir_fatura(fora["id"])
                    st.rerun()
            if c3.button("São faturas diferentes", width="stretch", key=f"fat_ok_{a['id']}_{c['id']}"):
                b.nao_sao_faturas_repetidas([a["id"], c["id"]])
                st.rerun()
    cartoes = sorted({(f["banco"], f["cartao"]) for f in b.listar_faturas()})
    nome_cartao = {c: f"{c[0]} · final {c[1] or '?'}" for c in cartoes}
    filtro = None
    if len(cartoes) >= 2:
        opcoes = ["Todos"] + [nome_cartao[c] for c in cartoes]
        escolha = st.segmented_control("Cartão", opcoes, default="Todos", key=f"filtro_cartao_{st.session_state.get('perfil', '')}")
        filtro = next((c for c in cartoes if nome_cartao[c] == escolha), None)

    def do_cartao(lista):
        return [f for f in lista if filtro is None or (f["banco"], f["cartao"]) == filtro]

    faturas = do_cartao(b.listar_faturas(ano, mes))
    if not faturas:
        qual = f"do cartão {nome_cartao[filtro]}" if filtro else "de cartão"
        st.info(f"Nenhuma fatura {qual} com vencimento em {MESES[mes - 1].lower()}/{ano}. "
                "Importe as faturas em **Importar › 💳 Fatura do cartão**.")
        return
    for f in b.faturas_que_nao_fecham({f["id"] for f in faturas}):
        st.warning(f"A soma das compras da fatura final {f['cartao'] or '?'} ({brl(f['soma'])}) não bate com o "
                   f"total dela ({brl(f['total'])}). Se não for de propósito, importe o PDF de novo.".replace("$", "\\$"))
    itens = pd.DataFrame(b.itens_fatura([f["id"] for f in faturas]))
    a_ant, m_ant = analise.mes_anterior(ano, mes)
    anteriores = do_cartao(b.listar_faturas(a_ant, m_ant))
    gasto = sum(f["total_lancamentos"] for f in faturas)
    gasto_ant = sum(f["total_lancamentos"] for f in anteriores) if anteriores else None
    boleto = sum(f["total_fatura"] for f in faturas)
    parcelas = itens.loc[itens["parcela"] != "", "valor"].sum()

    for f in faturas:
        st.markdown(f"**{f['banco']} · cartão final {f['cartao'] or '?'}** · {analise.referente_a(f)} · fechou em "
                    f"{pd.Timestamp(f['emissao']):%d/%m/%Y} · vence em {pd.Timestamp(f['vencimento']):%d/%m/%Y}")
    c1, c2, c3, c4 = st.columns(4)
    c1.metric("Gastos na fatura", brl(gasto), delta_kpi(gasto, gasto_ant) if gasto_ant else None,
              delta_color="inverse")
    c2.metric("Compras novas", brl(gasto - parcelas))
    c3.metric("Parcelas de compras antigas", brl(parcelas))
    c4.metric("Valor do boleto", brl(boleto))
    nota = analise.nota_do_cartao(faturas)
    if boleto < gasto - 0.01:
        nota += " O boleto ficou menor porque parte da fatura foi paga antes do fechamento."
    st.caption(nota)

    gastos = itens[itens["valor"] > 0]
    cat = (gastos.groupby("categoria")["valor"].sum().sort_values(ascending=False)
           .rename("atual").reset_index())
    cat["participacao"] = cat["atual"] / cat["atual"].sum() * 100
    col_rosca, col_evol = st.columns([1, 1], gap="large")
    with col_rosca:
        st.subheader("No que foi gasto")
        grafico_rosca(cat, brl(gasto))
    with col_evol:
        st.subheader(f"Fatura mês a mês · {ano}")
        do_ano = pd.DataFrame(do_cartao(b.listar_faturas(ano)))
        meses_df = pd.DataFrame({"mes": range(1, 13)})
        meses_df["rotulo"] = [MESES[m - 1][:3] for m in meses_df["mes"]]
        if not do_ano.empty:
            do_ano["mes"] = pd.to_datetime(do_ano["vencimento"]).dt.month
            meses_df = meses_df.merge(do_ano.groupby("mes")["total_lancamentos"].sum().reset_index(),
                                      on="mes", how="left")
        else:
            meses_df["total_lancamentos"] = 0.0
        meses_df["total_lancamentos"] = meses_df["total_lancamentos"].fillna(0.0)
        meses_df["valor_txt"] = meses_df["total_lancamentos"].map(lambda v: brl(v) if v else "sem fatura")
        meses_df["destaque"] = meses_df["mes"].map(lambda m: "Mês escolhido" if m == mes else "Outros meses")
        ordem = list(meses_df["rotulo"])
        barras = alt.Chart(meses_df).mark_bar(cornerRadiusTopLeft=4, cornerRadiusTopRight=4).encode(
            x=alt.X("rotulo:N", sort=ordem, title=None, axis=alt.Axis(labelAngle=0)),
            y=alt.Y("total_lancamentos:Q", title=None, axis=EIXO_REAIS),
            color=alt.Color("destaque:N", scale=alt.Scale(domain=["Mês escolhido", "Outros meses"],
                                                          range=[COR_SAIDA, "#9aa5b1"]), legend=None),
            tooltip=[alt.Tooltip("rotulo:N", title="Vencimento"), alt.Tooltip("valor_txt:N", title="Gastos")],
        )
        st.altair_chart(barras.properties(height=300), width="stretch")
        com_fatura = meses_df[meses_df["total_lancamentos"] > 0]["total_lancamentos"]
        if len(com_fatura):
            st.caption(f"Média de {brl(com_fatura.mean())} por mês em {ano} "
                       f"({len(com_fatura)} {'mês' if len(com_fatura) == 1 else 'meses'} com fatura).")

    st.subheader("Tudo o que está na fatura")
    cats_saida = sorted(c["nome"] for c in b.listar_categorias("saida"))
    id_cat = {c["nome"]: c["id"] for c in b.listar_categorias("saida")}
    tabela = pd.DataFrame({
        "id": itens["id"],
        "Data": pd.to_datetime(itens["data"]).dt.date,
        "Descrição": itens["descricao"],
        "Parcela": itens["parcela"],
        "Valor": itens["valor"],
        "Categoria": itens["categoria"],
        "Exterior": itens["internacional"].astype(bool),
    })
    editado = st.data_editor(
        tabela, key=f"fatura_{ano}_{mes}_{filtro}_{st.session_state.get('perfil', '')}", hide_index=True,
        width="stretch", disabled=["Data", "Descrição", "Parcela", "Valor", "Exterior"],
        column_order=["Data", "Descrição", "Parcela", "Valor", "Categoria", "Exterior"],
        column_config={
            "Data": st.column_config.DateColumn("Data da compra", format="DD/MM/YYYY"),
            "Valor": st.column_config.NumberColumn("Valor (R$)", format="localized"),
            "Categoria": st.column_config.SelectboxColumn(options=cats_saida, required=True),
            "Exterior": st.column_config.CheckboxColumn("Exterior"),
        },
    )
    mudou = editado[editado["Categoria"] != tabela["Categoria"]]
    if not mudou.empty:
        if st.button(f"Salvar {len(mudou)} categoria(s) alterada(s)", type="primary"):
            for _, linha in mudou.iterrows():
                b.mudar_categoria_item_fatura(int(linha["id"]), id_cat[linha["Categoria"]])
            mudar_iguais({(linha["Descrição"], "saida", id_cat[tabela.loc[n, "Categoria"]], id_cat[linha["Categoria"]])
                          for n, linha in mudou.iterrows()})
            st.rerun()
    st.caption("Valores negativos são estornos ou devoluções. A data é a da compra (nas parceladas, "
               "o dia da compra original).")


def _cor_valor(v):
    return COR_ENTRADA if v >= 0 else "#dc3c3d"


def _quadro_conta(r, ano, mes):
    """Cartão de uma conta na visão "Todas lado a lado"."""
    with st.container(border=True):
        titulo = f"🏦 **{html.escape(r['nome'])}**"
        if r["banco"] and r["banco"].lower() not in r["nome"].lower():
            titulo += f" · {html.escape(r['banco'])}"
        st.markdown(titulo)
        if r["saldo"] is not None:
            st.metric(f"Saldo em {r['saldo_dia']:%d/%m}", brl(r["saldo"]))
        else:
            st.metric("Saldo", "–", help="O extrato desta conta não trouxe o saldo (só OFX e PDF do BB trazem).")
        st.markdown(
            f"Entrou <b style='color:{COR_ENTRADA}'>{brl(r['entradas'])}</b><br>"
            f"Saiu <b style='color:{COR_SAIDA}'>{brl(r['saidas'])}</b><br>"
            f"{'Sobrou' if r['sobra'] >= 0 else 'Faltou'} <b style='color:{_cor_valor(r['sobra'])}'>"
            f"{brl(abs(r['sobra']))}</b>", unsafe_allow_html=True)
        if r["enviado"] or r["recebido"]:
            st.caption(f"Entre as suas contas: enviou {brl(r['enviado'])}, recebeu {brl(r['recebido'])}")


def secao_contas(b, ano, mes):
    """Aba do painel: cada conta bancária separada, e todas lado a lado."""
    contas = b.listar_contas()
    if not contas:
        st.info("Nenhuma conta ainda. Cada extrato importado fica ligado a uma conta; elas aparecem aqui, "
                "cada uma separada, como as faturas do cartão.")
        return
    todos = b.listar_lancamentos()
    linhas = contas_bancarias.resumo_contas(contas, todos, ano, mes, date.today())
    nomes = {r["id"]: r["nome"] for r in linhas}
    opcoes = ["Todas lado a lado"] + [r["nome"] for r in linhas]
    chave = f"painel_conta_{st.session_state.get('perfil', '')}"
    if st.session_state.get(chave) not in opcoes:
        st.session_state[chave] = nomes.get(conta_filtro(), "Todas lado a lado")
    escolha = st.segmented_control("Conta", opcoes, key=chave, label_visibility="collapsed") or "Todas lado a lado"
    nome_mes = f"{MESES[mes - 1].lower()}/{ano}"

    if escolha == "Todas lado a lado":
        por_linha = 1 if e_celular() else min(3, len(linhas))
        for i in range(0, len(linhas), por_linha):
            cols = st.columns(por_linha)
            for col, r in zip(cols, linhas[i:i + por_linha]):
                with col:
                    _quadro_conta(r, ano, mes)
        d = pd.DataFrame([{"conta": r["nome"], "tipo": t, "valor": r[k]}
                          for r in linhas for t, k in (("Entrou", "entradas"), ("Saiu", "saidas"))])
        if d["valor"].sum() > 0:
            st.subheader(f"Entrou e saiu em {nome_mes}")
            d["valor_txt"] = d["valor"].map(brl)
            ordem = [r["nome"] for r in linhas]
            barras = alt.Chart(d).mark_bar(cornerRadiusTopRight=4, cornerRadiusBottomRight=4).encode(
                y=alt.Y("conta:N", sort=ordem, title=None, axis=alt.Axis(labelLimit=180)),
                yOffset=alt.YOffset("tipo:N", sort=["Entrou", "Saiu"]),
                x=alt.X("valor:Q", title=None, axis=alt.Axis(
                    labelExpr="replace(format(datum.value, ',.0f'), ',', '.')", tickCount=5)),
                color=alt.Color("tipo:N", scale=alt.Scale(domain=["Entrou", "Saiu"], range=[COR_ENTRADA, COR_SAIDA]),
                                legend=alt.Legend(title=None, orient="top")),
                tooltip=[alt.Tooltip("conta:N", title="Conta"), alt.Tooltip("tipo:N", title=" "),
                         alt.Tooltip("valor_txt:N", title="Valor")])
            st.altair_chart(barras.properties(height=alt.Step(18)), width="stretch")
        st.caption("Transferências entre as suas próprias contas não contam como entrada nem saída. O saldo vem "
                   "do último extrato (OFX ou PDF do BB) e anda dia a dia com os lançamentos.")
        st.page_link(PAGINAS["contas"], label="Dar nome e organizar as contas", icon="🏦")
        return

    r = next(x for x in linhas if x["nome"] == escolha)
    ant = r["anterior"]
    c1, c2, c3, c4 = st.columns(4)
    c1.metric("Entrou", brl(r["entradas"]), delta_kpi(r["entradas"], ant["entradas"]))
    c2.metric("Saiu", brl(r["saidas"]), delta_kpi(r["saidas"], ant["saidas"]), delta_color="inverse")
    c3.metric("Sobrou" if r["sobra"] >= 0 else "Faltou", brl(abs(r["sobra"])))
    if r["saldo"] is not None:
        c4.metric(f"Saldo em {r['saldo_dia']:%d/%m}", brl(r["saldo"]))
    else:
        c4.metric("Saldo", "–", help="O extrato desta conta não trouxe o saldo (só OFX e PDF do BB trazem).")
    nota = "Comparado com o mês anterior desta conta."
    if r["enviado"] or r["recebido"]:
        nota += (f" Fora desses números: transferências entre as suas contas (enviou {brl(r['enviado'])}, "
                 f"recebeu {brl(r['recebido'])}).")
    st.caption(nota)

    col_rosca, col_evol = st.columns([1, 1], gap="large")
    with col_rosca:
        st.subheader("No que foi gasto")
        cat = contas_bancarias.categorias_da_conta(todos, r["id"], ano, mes)
        if cat.empty:
            st.info(f"Nenhuma saída desta conta em {nome_mes}.")
        else:
            grafico_rosca(cat, brl(r["saidas"]))
    with col_evol:
        st.subheader(f"Mês a mês · {ano}")
        mm = contas_bancarias.mes_a_mes(todos, r["id"], ano)
        mm["rotulo"] = [MESES[m - 1][:3] for m in mm["mes"]]
        d = mm.melt(id_vars=["mes", "rotulo"], value_vars=["entradas", "saidas"], var_name="tipo", value_name="valor")
        d["tipo"] = d["tipo"].map({"entradas": "Entrou", "saidas": "Saiu"})
        d["valor_txt"] = d["valor"].map(brl)
        ordem = list(mm["rotulo"])
        barras = alt.Chart(d).mark_bar(cornerRadiusTopLeft=3, cornerRadiusTopRight=3).encode(
            x=alt.X("rotulo:N", sort=ordem, title=None, axis=alt.Axis(labelAngle=0)),
            xOffset=alt.XOffset("tipo:N", sort=["Entrou", "Saiu"]),
            y=alt.Y("valor:Q", title=None, axis=EIXO_REAIS),
            color=alt.Color("tipo:N", scale=alt.Scale(domain=["Entrou", "Saiu"], range=[COR_ENTRADA, COR_SAIDA]),
                            legend=alt.Legend(title=None, orient="top")),
            tooltip=[alt.Tooltip("rotulo:N", title="Mês"), alt.Tooltip("tipo:N", title=" "),
                     alt.Tooltip("valor_txt:N", title="Valor")])
        st.altair_chart(barras.properties(height=300), width="stretch")
    if r["id"] and st.button("Ver os lançamentos desta conta", icon="📒"):
        st.session_state[f"filtro_conta_{st.session_state.get('perfil', '')}"] = r["id"]
        st.switch_page(PAGINAS["lancamentos"])


def kpis_do_mes(df, ano, mes, atual, ant, colunas=None, linhas=True):
    """Entradas, saídas e saldo em cartões, com a linha dos últimos 6 meses embaixo de cada número
    (linhas=False: só os números, numa faixa baixa)."""
    serie = analise.serie_mensal(df, ano, mes, 6)
    tem_ant = ant["tem_dados"] and atual["tem_dados"]  # mês ainda vazio não "caiu 100%"
    c1, c2, c3 = colunas or st.columns(3)
    ajuda = "A linha mostra os últimos 6 meses." if linhas else "Em relação ao mês anterior."
    if not linhas:
        serie = {k: [] for k in ("entradas", "saidas", "saldo")}
    elif not atual["tem_dados"]:  # mês ainda vazio fica fora da linha, senão ela despenca para zero
        serie = {k: serie[k][:-1] for k in ("entradas", "saidas", "saldo")}
    c1.metric("Entradas", brl(atual["entradas"]), delta_kpi(atual["entradas"], ant["entradas"]) if tem_ant else None,
              border=True, height="stretch", help=ajuda, chart_data=[round(v, 2) for v in serie["entradas"]] or None, chart_type="area")
    c2.metric("Saídas", brl(atual["saidas"]), delta_kpi(atual["saidas"], ant["saidas"]) if tem_ant else None,
              delta_color="inverse", border=True, height="stretch", help=ajuda + " Nos meses com fatura importada, contam as compras "
              "do cartão no lugar do pagamento da fatura.",
              chart_data=[round(v, 2) for v in serie["saidas"]] or None, chart_type="area")
    c3.metric("Sobrou no mês" if atual["saldo"] >= 0 else "Faltou no mês", brl(abs(atual["saldo"])),
              **(delta_saldo(atual["saldo"], ant["saldo"]) if tem_ant else {}),
              border=True, height="stretch", help="Entradas menos saídas do mês. " + ajuda,
              chart_data=[round(v, 2) for v in serie["saldo"]] or None, chart_type="area")


def relatorio_pdf(b, ano, mes, lancs, fats, gastos):
    """Monta os dados do mês e gera o PDF (relatorio.py)."""
    import relatorio
    df = analise.para_dataframe(analise.com_faturas(lancs, [] if conta_filtro() else fats, [] if conta_filtro()
                                                    else b.itens_fatura([f["id"] for f in fats])))
    a_ant, m_ant = analise.mes_anterior(ano, mes)
    atual, ant = analise.totais(df, ano, mes), analise.totais(df, a_ant, m_ant)
    cats = analise.despesas_por_categoria(df, ano, mes)
    cats = [(n, float(v)) for n, v in zip(cats["categoria"], cats["atual"]) if v > 0]
    orc = orcamento.do_mes(b, f"{ano}-{mes:02d}")
    nomes = {c["id"]: c["nome"] for c in b.listar_categorias("saida")}
    gasto = dict(cats)
    linhas_orc = sorted(((nomes[cid], gasto.get(nomes[cid], 0.0), v) for cid, v in orc.items() if cid in nomes and v),
                       key=lambda x: -x[1] / x[2])
    serie = []
    for k in range(5, -1, -1):
        a, m = insights.somar_meses(ano, mes, -k)
        t = analise.totais(df, a, m)
        if t["tem_dados"]:
            serie.append((f"{MESES[m - 1][:3].lower()}/{str(a)[2:]}", t["entradas"], t["saidas"]))
    avisos = [f"{a['nome']} ({brl(a['valor'])}): {a['texto']}" for a in insights.cobrancas_estranhas(gastos, ano, mes)]
    avisos += [f"{a['categoria']} acima do normal: {brl(a['atual'])} (média {brl(a['media'])})"
               for a in insights.fora_do_normal(gastos, ano, mes)[:3]]
    hoje = date.today()
    metas = []
    for m_ in b.listar_metas():
        pr = insights.progresso_meta(m_, b.listar_lancamentos(), hoje)
        txt = ("Meta alcançada!" if pr["concluida"] else
               f"Guarde {brl(pr['por_mes'])} por mês até {date.fromisoformat(m_['prazo']):%m/%Y}" if pr["por_mes"]
               else f"Faltam {brl(pr['falta'])}")
        metas.append((m_["nome"], pr["juntado"], m_["alvo"], txt))
    conta = next((c["nome"] for c in b.listar_contas() if c["id"] == conta_filtro()), None)
    return relatorio.gerar({
        "perfil": st.session_state["perfil"], "ano": ano, "mes": mes, "gerado_em": f"{hoje:%d/%m/%Y}",
        "conta": conta, "atual": atual, "anterior": ant if ant["tem_dados"] else {},
        "fixas": insights.fixas_variaveis(gastos, ano, mes, atual["entradas"], b.categorias_fixas())
        if atual["tem_dados"] else None,
        "categorias": cats, "orcamento": linhas_orc, "serie": serie, "avisos": avisos, "metas": metas})


def aviso_transferencias(b):
    """Pares saída/entrada de mesmo valor entre contas diferentes: a pessoa confirma se é dinheiro dela
    passando de uma conta para outra (aí sai dos totais, para não contar duas vezes)."""
    pares = b.transferencias_entre_contas()
    if not pares:
        return
    with st.expander(f"🔁 Encontrei {len(pares)} possível(is) transferência(s) entre as suas contas", expanded=True):
        st.caption("O mesmo valor saiu de uma conta e entrou em outra sua em até 2 dias. Se for você mudando "
                   "dinheiro de lugar, confirme: assim ele não conta como gasto nem como ganho.")
        for s_, e_ in pares[:8]:
            c1, c2, c3 = st.columns([5, 1.3, 1], vertical_alignment="center")
            ds = date.fromisoformat(s_["data"])
            c1.markdown(f"**{brl(s_['valor'])}** em {ds:%d/%m/%Y} · saiu de **{s_['conta']}** → "
                        f"entrou em **{e_['conta']}**  \n:gray[{s_['descricao']} · {e_['descricao']}]")
            if c2.button("É transferência", key=f"tr_ok_{s_['id']}_{e_['id']}", type="primary", width="stretch"):
                b.confirmar_transferencia(s_["id"], e_["id"])
                st.toast("Confirmado: não conta mais nos totais.", icon="✅")
                st.rerun()
            if c3.button("Não é", key=f"tr_nao_{s_['id']}_{e_['id']}", width="stretch"):
                b.descartar_transferencia(s_["id"], e_["id"])
                st.rerun()
        if len(pares) > 1 and st.button(f"Confirmar as {min(len(pares), 8)} como transferência", type="tertiary"):
            for s_, e_ in pares[:8]:
                b.confirmar_transferencia(s_["id"], e_["id"])
            st.toast("Transferências confirmadas.", icon="✅")
            st.rerun()


def quadro_por_conta(b, ano, mes):
    """Entradas e saídas do mês em cada conta, e o último saldo informado pelo banco."""
    contas = b.listar_contas()
    if not contas:
        return
    lancs = [l for l in b.listar_lancamentos(ano, mes) if not l["interna"]]
    titulo_quadro("🏦", "Por conta")
    linhas = []
    for c in contas:
        dela = [l for l in lancs if l["conta_id"] == c["id"]]
        ent = sum(l["valor"] for l in dela if l["tipo"] == "entrada")
        sai = sum(l["valor"] for l in dela if l["tipo"] == "saida")
        tem = c["saldo"] is not None and c["saldo_data"]
        linhas.append({"Conta": c["nome"], "Entradas": ent, "Saídas": sai,
                       "Saldo no extrato": c["saldo"] if tem else None,
                       "Saldo em": date.fromisoformat(c["saldo_data"]) if tem else None})
    sem = [l for l in lancs if not l["conta_id"]]
    if sem:
        ent = sum(l["valor"] for l in sem if l["tipo"] == "entrada")
        sai = sum(l["valor"] for l in sem if l["tipo"] == "saida")
        linhas.append({"Conta": "Sem conta (à mão)", "Entradas": ent, "Saídas": sai,
                       "Saldo no extrato": None, "Saldo em": None})
    st.dataframe(em_reais(pd.DataFrame(linhas), ["Entradas", "Saídas", "Saldo no extrato"]), hide_index=True,
                 width="stretch", column_config={"Saldo em": st.column_config.DateColumn(format="DD/MM")})
    st.caption("O saldo vem do próprio extrato (OFX). Transferências entre as suas contas não entram nas "
               "entradas e saídas.")
    st.page_link(PAGINAS["contas"], label="Dar nome e organizar as contas", icon="🏦")


def texto_meta(m, pr):
    if pr["concluida"]:
        return "🎉 Meta alcançada!"
    if pr["atrasada"]:
        return f"O prazo passou. Faltam {brl(pr['falta'])}."
    if pr["por_mes"] is not None:
        prazo = date.fromisoformat(m["prazo"])
        quando = f"{MESES[prazo.month - 1].lower()} de {prazo.year}"
        if pr["meses"] == 0:
            return f"Faltam {brl(pr['falta'])} até o fim de {quando}."
        return f"Guarde **{brl(pr['por_mes'])} por mês** até {quando} ({pr['meses']} {'mês' if pr['meses'] == 1 else 'meses'})."
    return f"Faltam {brl(pr['falta'])}."


def pagina_metas():
    b = banco()
    cabecalho("metas", "Metas")
    hoje = date.today()
    lancs = b.listar_lancamentos()
    metas = b.listar_metas()
    if not metas:
        st.info("Crie uma meta, como **Viagem**, **Reserva de emergência** ou **Carro novo**: o app mostra "
                "quanto já juntou e quanto guardar por mês para chegar lá.", icon="🎯")
    for m in metas:
        pr = insights.progresso_meta(m, lancs, hoje)
        with st.container(border=True):
            c1, c2 = st.columns([5, 1], vertical_alignment="center")
            c1.markdown(f"#### {digitado(m['nome'])}")
            c1.progress(pr["pct"], text=f"{brl(pr['juntado'])} de {brl(m['alvo'])} · {pr['pct'] * 100:.0f}%")
            c1.markdown(texto_meta(m, pr))
            d_meta = graficos.dados_meta(m, lancs, hoje)
            if (d_meta["serie"] == "Juntado").sum() >= 2 or m.get("prazo"):
                c1.altair_chart(graficos.grafico_meta(d_meta, float(m["alvo"]), cor_texto(), cor_fundo()),
                                width="stretch")
            if m["usar_poupanca"]:
                parte = insights.parte_meta(m)
                fatia = "as transferências" if parte >= 1 else f"{parte * 100:.0f}% de cada transferência"
                c1.caption(f"Conta o que já tinha guardado ({brl(m['inicial'])}) mais {fatia} para a "
                           f"poupança desde {date.fromisoformat(m['criada']):%d/%m/%Y}.")
            with c2.popover("Editar", width="stretch"):
                formulario_meta(b, m, metas)
    soma = insights.partes_poupanca(metas)
    if soma > 100.05:
        st.warning(f"As metas somam **{soma:.0f}%** da poupança: o mesmo dinheiro está contando em mais de uma "
                   "meta. Em **Editar**, diminua a parte de cada uma para o total ficar em até 100%.", icon="⚠️")
    with st.expander("➕ Nova meta", expanded=not metas):
        formulario_meta(b, None, metas)


def formulario_meta(b, m=None, metas=()):
    m = m or {}
    k = m.get("id", "nova")
    outras = insights.partes_poupanca(metas, sem_id=m.get("id"))
    livre = max(0.0, 100.0 - outras)
    with st.form(f"meta_{k}", clear_on_submit=not m):
        nome = st.text_input("Nome da meta", value=m.get("nome", ""), placeholder="Ex.: Viagem de férias")
        c1, c2 = st.columns(2)
        alvo = campo_valor(c1, "Quanto quer juntar (R$)", float(m.get("alvo", 0.0)))
        prazo = c2.date_input("Até quando", value=date.fromisoformat(m["prazo"]) if m.get("prazo") else None,
                              format="DD/MM/YYYY", min_value=date.today() if not m else None,
                              help="Opcional. Com prazo, o app calcula quanto guardar por mês.")
        inicial = campo_valor(st, "Quanto já tem guardado para isso (R$)", float(m.get("inicial", 0.0)))
        usar = st.checkbox("Somar as transferências para a poupança daqui em diante",
                           value=bool(m.get("usar_poupanca", 1 if livre > 0 else 0)),
                           help="Toda transferência na categoria Poupança, a partir da criação da meta, conta "
                                "para ela. Com várias metas, escolha abaixo quanto de cada transferência vai para "
                                "cada uma.")
        padrao = m.get("parte") if m.get("parte") is not None else (livre if livre > 0 else 100.0)
        parte = st.slider("Quanto de cada transferência para a poupança vai para esta meta", 0, 100,
                          int(round(float(padrao))), step=5, format="%d%%",
                          help="Ex.: 60% para a Viagem e 40% para a Reserva. Uma transferência de R$ 100 soma "
                               "R$ 60 numa e R$ 40 na outra.")
        if outras:
            st.caption(f"As outras metas já usam {outras:.0f}% da poupança"
                       + (f"; sobram {livre:.0f}%." if livre > 0 else ". Para esta, diminua a parte de alguma delas."))
        ok = st.form_submit_button("Salvar meta", type="primary")
    if ok:
        try:
            b.salvar_meta(nome, alvo, prazo, inicial, usar, meta_id=m.get("id"), parte=parte)
            st.toast("Meta salva.", icon="✅")
            st.rerun()
        except ValueError as e:
            st.error(str(e))
    if m:
        with st.popover("🗑️ Excluir meta"):
            st.write("Excluir esta meta? Não dá para desfazer.")
            if st.button("Sim, excluir", type="primary", key=f"meta_exc_{k}"):
                b.excluir_meta(m["id"])
                st.rerun()


GRUPO_CAL = {"fixa": "🔒 Fixa", "variavel": "🔀 Variável", "poupanca": "🐷 Guardar", "entrada": "💰 Entrada",
             "previsto": "🗓️ Você colocou"}


# Grade do calendário com dias clicáveis: o clique manda o dia (AAAA-MM-DD) de volta para o Python.
_GRADE_CLICAVEL = st.components.v2.component(
    "calendario_grade",
    js="""
export default function(component) {
    const { data, setTriggerValue, parentElement } = component;
    let caixa = parentElement.querySelector('.cal-caixa');
    if (!caixa) {
        caixa = document.createElement('div');
        caixa.className = 'cal-caixa';
        parentElement.appendChild(caixa);
    }
    caixa.innerHTML = data;
    caixa.querySelectorAll('[data-dia]').forEach((el) => {
        el.onclick = () => setTriggerValue('dia', el.getAttribute('data-dia'));
    });
}
""",
)


def grade_clicavel(html_grade, chave_dia, chave):
    """Mostra a grade; clicar num dia escolhe esse dia na lista de baixo (chave_dia)."""
    def _clicou():
        dia = (st.session_state.get(chave) or {}).get("dia")
        if dia:
            st.session_state[chave_dia] = date.fromisoformat(dia)

    _GRADE_CLICAVEL(data=html_grade, key=chave, on_dia_change=_clicou)


def _rotulo_dia(d, dias_com):
    return f"{d:%d/%m} ({calendario.SEMANA[(d.weekday() + 1) % 7]})" + ("  •" if d in dias_com else "")


VALE_PARA = ["Só neste mês", "Deste mês em diante"]


@st.dialog("Mudar o valor")
def janela_valor_calendario(item, ano, mes):
    b = banco()
    st.markdown(f"**{digitado(item['nome'])}** · hoje está {digitado(brl(item['valor']))}")
    k = f"{ano}_{mes}_{item.get('id') or item.get('chave_falta') or item.get('chave')}"
    conta = next((c for c in contas_pagar.listar(b) if item.get("conta_pagar") and c["id"] == item["id"].split(":")[1]),
                 None)
    valor = campo_valor(st, "Novo valor (R$)", float(item["valor"]), key=f"cv_valor_{k}", minimo=0.01)
    todo_mes = False
    if not conta or conta["vezes"] != 1:
        vale = st.radio("Vale para", VALE_PARA, horizontal=True, key=f"cv_vale_{k}")
        todo_mes = vale == VALE_PARA[1]
        if todo_mes and not conta and item["tipo"] == "saida":
            st.caption("Vira uma conta em **Contas a pagar**: se não for paga no dia, aparece como atrasada.")
    c1, c2 = st.columns(2)
    try:
        if c1.button("Salvar", type="primary", width="stretch", key=f"cv_ok_{k}"):
            contas_pagar.mudar_no_calendario(b, item, ano, mes, date.today(), valor, todo_mes)
            st.rerun()
        with c2.popover("🗑️ Tirar", width="stretch", help="Tira da previsão, conforme o 'Vale para'."):
            st.markdown("Tirar da previsão, conforme o **Vale para**?")
            tirar = st.button("Tirar", key=f"cv_nao_{k}")
        if tirar:
            contas_pagar.tirar_do_calendario(b, item, ano, mes, date.today(), todo_mes)
            st.rerun()
    except ValueError as e:
        st.error(str(e))


def _linha_em_projecao(texto, valor, item, dia, chave):
    """Uma linha do que ainda não foi pago nem lançado, com o ✏️ para mudar o valor."""
    c1, c2, c3 = st.columns([5, 3, 1], vertical_alignment="center")
    c1.markdown(texto)
    c2.markdown(valor)
    if c3.button("✏️", key=chave, help="Mudar o valor ou tirar"):
        janela_valor_calendario(item, dia.year, dia.month)


def _detalhe_do_dia(b, dias, chave, padrao, hoje, rotulo_saldo=None, so_previsto=False):
    """Escolher um dia, ver o que entrou e saiu nele e adicionar uma entrada ou saída.
    Dia que já chegou: vira lançamento de verdade. Dia que ainda não chegou: fica como previsto
    (conta no saldo do calendário, mas não nos totais do mês)."""
    todos = [x["dia"] for x in dias]
    dias_com = {x["dia"] for x in dias if x["itens"]}
    dia = st.selectbox("Escolha o dia", todos, key=chave, index=todos.index(padrao) if padrao in todos else 0,
                       format_func=lambda d: _rotulo_dia(d, dias_com),
                       help="Os dias com • têm alguma entrada ou saída.")
    x = next(x for x in dias if x["dia"] == dia)
    reais, previstos, esperados = calendario.separar_itens(x["itens"])
    do_mes = {l["id"]: l for l in b.listar_lancamentos(dia.year, dia.month)} if reais else {}
    for i in reais:
        c1, c2, c3, c4 = st.columns([5, 2, 1, 1], vertical_alignment="center")
        nome = (f"PIX {'de' if i['tipo'] == 'entrada' else 'para'} {i['pessoa']}" if i.get("pessoa") else i["nome"])
        c1.markdown(f"{visual.icone(i['categoria'])} **{digitado(nome)}**{' ↔' if i.get('interna') else ''} · {i['categoria']}")
        c2.markdown(f"**{brl(i['valor'] if i['tipo'] == 'entrada' else -i['valor'])}**")
        with c3.popover("✏️", help="Editar este lançamento"):
            l = do_mes.get(i["id"])
            if l:
                dados = formulario_lancamento(f"{chave}_ed_{i['id']}", inicial=l)
                if dados:
                    try:
                        b.atualizar_lancamento(i["id"], **dados)
                        mudar_iguais([(dados["descricao"], dados["tipo"], l["categoria_id"], dados["categoria_id"])])
                        st.toast("Lançamento alterado.", icon="✅")
                        st.rerun()
                    except ValueError as e:
                        st.error(str(e))
        with c4.popover("🗑️", help="Excluir este lançamento"):
            st.markdown(f"Excluir **{digitado(nome)}** ({brl(i['valor'])})? Não dá para desfazer.")
            if st.button("Excluir", type="primary", key=f"{chave}_exc_{i['id']}"):
                b.excluir_lancamento(i["id"])
                st.toast("Lançamento excluído.", icon="🗑️")
                st.rerun()
    for i in previstos:
        c1, c2, c3, c4 = st.columns([5, 2, 1, 1], vertical_alignment="center")
        c1.markdown(f"🗓️ **{digitado(i['nome'])}** · previsto" + (f" · {i['categoria']}" if i["categoria"] else ""))
        c2.markdown(f"**{brl(i['valor'] if i['tipo'] == 'entrada' else -i['valor'])}**")
        with c3.popover("✏️", help="Editar este previsto"):
            _form_previsto(b, f"{chave}_edp_{i['id']}", dia, i)
        with c4.popover("🗑️", help="Tirar este previsto do calendário"):
            st.markdown(f"Tirar **{digitado(i['nome'])}** do calendário?")
            tirar = st.button("Tirar", type="primary", key=f"{chave}_del_{i['id']}")
        if tirar:
            b.excluir_previsto(i["id"])
            st.rerun()
    for n, a in enumerate(x.get("atrasadas", [])):
        _linha_em_projecao(f"⚠️ **{digitado(a['nome'])}** · :red[atrasada desde {a['desde']:%d/%m}] · falta pagar",
                           f"**{brl(-a['valor'])}**", {**a, "tipo": "saida"}, dia, f"{chave}_atr_{n}")
    for a in x.get("pagas", []):
        c1, c2 = st.columns([5, 4], vertical_alignment="center")
        c1.markdown(f"✅ **{digitado(a['nome'])}** · paga neste dia, ainda falta no extrato")
        c2.markdown(f"**{brl(-a['valor'])}**")
    for n, i in enumerate([i for i in esperados if i.get("conta_pagar")
                           and not (x.get("pagas") and i.get("falta_extrato"))]):
        texto = f"🧾 **{digitado(i['nome'])}** · conta a pagar" + (f" · {i['categoria']}" if i["categoria"] else "")
        if i.get("falta_extrato"):  # já foi paga: não há o que mudar
            c1, c2 = st.columns([5, 4], vertical_alignment="center")
            c1.markdown(texto)
            c2.markdown(f"**{brl(-i['valor'])}**")
        else:
            _linha_em_projecao(texto, f"**{brl(-i['valor'])}**", i, dia, f"{chave}_cta_{n}_{i['id']}")
    for i in (i for i in esperados if i.get("fatura")):  # importada: o valor é o da fatura, não há o que mudar aqui
        c1, c2 = st.columns([5, 4], vertical_alignment="center")
        c1.markdown(f"💳 **{digitado(i['nome'])}** · vence neste dia")
        c2.markdown(f"**{brl(-i['valor'])}**")
    esperados = [i for i in esperados if not i.get("conta_pagar") and not i.get("fatura")]
    for n, i in enumerate(esperados):
        quando = i.get("quando")
        texto = (f"🔁 **{digitado(i['nome'])}** · costuma vir " + (f"neste dia ({quando})" if quando else "neste dia")
                 + (f" · {i['categoria']}" if i["categoria"] else ""))
        _linha_em_projecao(texto, f"**{brl(i['valor'] if i['tipo'] == 'entrada' else -i['valor'])}** (média)", i, dia,
                           f"{chave}_rep_{n}_{dia.day}")
    if esperados:
        st.caption("🔁 = se repete todo mês nos seus extratos (pelos 6 meses anteriores). Entra no saldo "
                   "previsto até o lançamento de verdade chegar.")
    if not x["itens"] and not x.get("atrasadas") and not x.get("pagas"):
        st.caption("Nada neste dia.")
    if rotulo_saldo and x.get("saldo") is not None:
        st.caption(f"{rotulo_saldo} no fim do dia{' (previsto)' if x.get('projetado') else ''}: **{brl(x['saldo'])}**")

    real = not so_previsto and dia <= hoje
    with st.popover(f"➕ Adicionar entrada ou saída em {dia:%d/%m}", width="stretch"):
        st.caption("Vira um **lançamento** de verdade (o dia já chegou)." if real else
                   "Fica como **previsto**: entra no saldo do calendário, mas não nos totais do mês. "
                   "Quando acontecer, o lançamento de verdade vem pelo extrato ou à mão.")
        _form_previsto(b, f"{chave}_novo", dia, real=real)


def _form_previsto(b, chave, dia, atual=None, real=False):
    """Formulário curto do calendário: novo lançamento (real=True) ou previsto novo/editado (atual)."""
    atual = atual or {}
    tipos = ["saida", "entrada"]
    tipo = st.radio("Tipo", tipos, horizontal=True, format_func=ROTULO_TIPO.get, key=f"{chave}_tipo",
                    index=tipos.index(atual.get("tipo", "saida")))
    cats = b.listar_categorias(tipo)
    nomes = [c["nome"] for c in cats]
    with st.form(f"{chave}_form", clear_on_submit=not atual):
        c1, c2 = st.columns(2)
        data_ = c1.date_input("Dia", value=atual.get("data", dia), format="DD/MM/YYYY")
        valor = campo_valor(c2, "Valor (R$)", float(atual.get("valor", 0.0)))
        cat = st.selectbox("Categoria", cats, format_func=lambda c: visual.rotulo(c["nome"]),
                           index=nomes.index(atual["categoria"]) if atual.get("categoria") in nomes else 0)
        descricao = st.text_input("Descrição", value=atual.get("nome", ""),
                                  placeholder="ex.: conserto do carro, 13º salário")
        enviado = st.form_submit_button("Salvar" if atual else "Adicionar", type="primary")
    try:
        if enviado and not real:
            b.salvar_previsto(data_, descricao, valor, tipo, cat["nome"] if cat else "",
                              atual.get("conta_id", conta_filtro()), previsto_id=atual.get("id"))
        elif real:
            dados = {"data_": data_, "descricao": descricao, "valor": valor, "tipo": tipo,
                     "categoria_id": cat["id"] if cat else None, "conta_id": conta_filtro()} if enviado else None
            enviado = salvar_sem_dobrar(b, chave, dados)
        if enviado:
            st.toast(("Lançamento salvo" if real else "Previsto salvo") + f" em {data_:%d/%m}.", icon="✅")
            st.rerun()
    except ValueError as e:
        st.error(str(e))

def informar_saldo(b, contas, hoje):
    """Popover para a pessoa dizer quanto tem hoje na conta (o que o app do banco mostra)."""
    with st.popover("🏦 Informar o saldo de hoje da conta"):
        if not contas:
            st.write("Importe um extrato primeiro: cada extrato fica ligado a uma conta.")
            return
        nomes = {c["id"]: c["nome"] for c in contas}
        with st.form("form_saldo_hoje", border=False):
            conta = st.selectbox("Conta", list(nomes), format_func=nomes.get)
            valor = campo_valor(st, "Quanto tem hoje nela (R$)", None, help="Pode ser negativo, se estiver no cheque especial.", placeholder="Ex.: 1250,00")
            if st.form_submit_button("Salvar", type="primary"):
                if valor is None:
                    st.error("Digite o saldo.")
                else:
                    b.definir_saldo_conta(conta, valor, hoje.isoformat())
                    st.toast(f"Saldo de {nomes[conta]} guardado.", icon="✅")
                    st.rerun()
        st.caption("Coloque o saldo que aparece agora no app do banco. O calendário calcula os outros dias a "
                   "partir dele, com os lançamentos importados.")


def buscar_saldos_guardados(b):
    """Uma vez por perfil: lê o saldo dos extratos já guardados (ex.: PDF do Itaú, que passou a ter o saldo
    lido na 1.35) e guarda na conta, para o calendário usar o saldo de verdade."""
    if b.obter_config("saldos_guardados_lidos") == "1":
        return
    if all(c["saldo"] is not None for c in b.listar_contas()):
        b.definir_config("saldos_guardados_lidos", "1")
        return
    pasta = perfil_atual().extratos
    with st.spinner("Lendo o saldo dos extratos guardados…"):
        for caminho in cofre.listar(pasta):
            if "Cartão" in caminho.name:
                continue
            try:
                ex = importador.ler_extrato(cofre.nome_real(caminho).name, cofre.ler(caminho, chave_atual()))
            except Exception:  # arquivo que não dá para ler: segue com os outros
                continue
            if ex.saldo is None or not ex.saldo_data:
                continue
            conta = b.conta_do_extrato(ex.banco, ex.numero)
            if conta:
                b.preparar_conta(conta, "", ex.saldo, ex.saldo_data.isoformat())
    b.definir_config("saldos_guardados_lidos", "1")


def calendario_do_mes(b, lancs, contas, conta, ano, mes, hoje):
    """Os dias do mês com o que já aconteceu e o previsto. Devolve (calendário, previstos)."""
    previstos = b.listar_previstos(conta) + contas_no_calendario(b, ano, mes)
    ajustes, muda = b.ajustes_falta(ano, mes), contas_pagar.mudancas(b)
    esperados = calendario.ajustar_esperados(
        calendario.esperados_do_mes(lancs, ano, mes, hoje, b.categorias_fixas(), mudancas=muda), ajustes,
        calendario.falta_pagar(lancs, ano, mes, hoje, b.categorias_fixas(), previstos, ajustes, muda))
    cal = calendario.dias_do_mes(lancs, ano, mes, contas, hoje=hoje, previstos=previstos, esperados=esperados)
    return cal, previstos


def aviso_vai_faltar(b, lancs):
    """No Início: o saldo previsto fica negativo antes do fim do mês?"""
    hoje = date.today()
    cal, _ = calendario_do_mes(b, lancs, b.listar_contas(), None, hoje.year, hoje.month, hoje)
    falta = calendario.vai_faltar(cal)
    if falta:
        primeiro, pior, quanto = falta
        st.warning(f"Pelo previsto, o saldo fica negativo a partir do dia **{primeiro:%d/%m}** e chega a "
                   f"**{brl(quanto)}** no dia {pior:%d/%m}. Veja os dias no **📅 Calendário**."
                   .replace("$", "\\$"), icon="⚠️")


def pagina_calendario():
    b = banco()
    cabecalho("calendario", "Calendário")
    buscar_saldos_guardados(b)
    ano, mes = periodo()
    hoje = date.today()
    lancs = b.listar_lancamentos()
    if not lancs:
        vazio("Ainda não há lançamentos para montar o calendário")
        return
    contas = b.listar_contas()
    conta = conta_filtro()
    if conta:
        lancs = [l for l in lancs if l.get("conta_id") == conta]
        contas = [c for c in contas if c["id"] == conta]
    futuro = (ano, mes) > (hoje.year, hoje.month)
    escolhido_a, escolhido_m = ano, mes
    if futuro:  # o mês que ainda não chegou é mostrado pela projeção, partindo de como o mês de hoje fecha
        ano, mes = hoje.year, hoje.month
    cal, previstos = calendario_do_mes(b, lancs, contas, conta, ano, mes, hoje)
    prox_a, prox_m = insights.somar_meses(ano, mes, 1)
    nome_mes, nome_prox = f"{MESES[mes - 1]}/{ano}", f"{MESES[prox_m - 1]}/{prox_a}"
    inicio = cal["saldo_previsto_fim"]
    if futuro:
        while (prox_a, prox_m) < (escolhido_a, escolhido_m):
            meio = calendario.projecao(lancs, prox_a, prox_m, hoje, b.categorias_fixas(), saldo_inicio=inicio,
                                       previstos=b.listar_previstos(conta) + contas_no_calendario(b, prox_a, prox_m),
                                       so_recentes=True, mudancas=contas_pagar.mudancas(b),
                                       parcelas=parcelas_do_cartao(b, conta, prox_a, prox_m),
                                       faturas=faturas_importadas(b, conta))
            inicio = meio["saldo_fim"] if meio else inicio
            prox_a, prox_m = insights.somar_meses(prox_a, prox_m, 1)
        nome_prox = f"{MESES[prox_m - 1]}/{prox_a}"
        c1, c2 = st.columns([3, 1], vertical_alignment="center")
        c1.caption(f"🔮 {nome_prox} ainda não chegou: veja o que se espera dele.")
        c2.page_link(PAGINAS["resumo"], label="Mudar ou adicionar", icon="✏️")
        aba_mes, aba_prox = None, st.container()
    else:
        aba_mes, aba_prox = st.tabs([f"📅 {nome_mes}", f"🔮 Projeção de {nome_prox}"])

    rotulo_saldo = "Saldo da conta" if cal["modo"] == "conta" else "Saldo acumulado"
    sem_saldo = cal["modo"] == "sobra"  # sem o saldo do banco, qualquer "saldo" seria chute

    def mes_de_verdade():
        partes = [f"Entrou **{brl(cal['entradas'])}**", f"Saiu **{brl(cal['saidas'])}**"]
        if sem_saldo:
            partes.append(f"Entrou menos saiu **{brl(cal['entradas'] - cal['saidas'])}**")
        else:
            quando = " hoje" if (ano, mes) == (hoje.year, hoje.month) else " no fim do mês"
            partes.append(f"{rotulo_saldo}{quando} **{brl(cal['saldo_fim'])}**"
                          + (" :red[(negativo)]" if cal["saldo_fim"] < 0 else ""))
        with st.container(border=True):
            st.markdown("&emsp;·&emsp;".join(partes).replace("$", "\\$"))
        if sem_saldo:
            st.caption("🏦 Para ver o saldo de cada dia, informe o saldo de hoje da conta aqui:")
        else:
            st.caption("**Clique num dia** para ver, editar ou adicionar lançamentos.")
        informar_saldo(b, contas, hoje)
        com_mov = [x["dia"] for x in cal["dias"] if x["itens"]]
        k = f"cal_dia_{ano}_{mes}"
        padrao = hoje if (hoje.year, hoje.month) == (ano, mes) else (com_mov[-1] if com_mov else date(ano, mes, 1))
        escolhido = st.session_state.get(k, padrao)
        dias_cal = [{**x, "saldo": None} for x in cal["dias"]] if sem_saldo else cal["dias"]
        grade_clicavel(calendario.html_grade(dias_cal, hoje=hoje, escolhido=escolhido), k, f"grade_{k}")
        if not sem_saldo and any(x.get("projetado") for x in cal["dias"]):
            st.caption("Quadrinhos tracejados = dias que ainda não chegaram: o saldo de hoje mais o que se repete "
                       "todo mês e ainda não veio (🔁) e o que você colocou como previsto "
                       f"(fim do mês: {brl(cal['saldo_previsto_fim'])}).")
        if not sem_saldo and cal["menor"] and cal["menor"][1] < 0:
            st.error(f"O saldo fica negativo no mês. O pior dia é **{cal['menor'][0]:%d/%m}** "
                     f"({brl(cal['menor'][1])}).", icon="🔴")
        _detalhe_do_dia(b, dias_cal, k, padrao, hoje, rotulo_saldo)

    if aba_mes is not None:
        with aba_mes:
            mes_de_verdade()

    with aba_prox:
        p = calendario.projecao(lancs, prox_a, prox_m, hoje, b.categorias_fixas(), saldo_inicio=inicio,
                                previstos=b.listar_previstos(conta) + contas_no_calendario(b, prox_a, prox_m),
                                so_recentes=True, mudancas=contas_pagar.mudancas(b),
                                parcelas=parcelas_do_cartao(b, conta, prox_a, prox_m),
                                faturas=faturas_importadas(b, conta))
        if p is None:
            st.info("Para projetar o próximo mês, o app precisa de pelo menos um mês completo de lançamentos "
                    "antes dele.", icon="🔮")
            return
        base = ", ".join(f"{MESES[m - 1]}" for _, m in p["base"])
        st.caption(f"Feita com **{base}**. As contas que se repetem caem no dia de costume; o dia a dia completa "
                   "o que você costuma gastar num mês, espalhado pelos dias. Entradas que não se repetem "
                   "não entram (não dá para contar com elas). "
                   + ("" if sem_saldo else f"Começa com o saldo de {brl(inicio)} (saldo da conta)."))
        c1, c2, c3, c4 = st.columns(4)
        c1.metric("Deve entrar", brl(p["entradas"]), border=True)
        c2.metric("🔒 Contas fixas e boletos", brl(p["fixas"] + p["previstos_saidas"]), border=True,
                  help="O que se repete todo mês, mais os boletos das Contas a pagar, a fatura do cartão já "
                       "importada e as saídas que você anotou.")
        c3.metric("🔀 Variáveis", brl(p["variaveis"]), border=True,
                  help=f"Contas que se repetem com valor que muda ({brl(p['variaveis_recorrentes'])}) + "
                       f"gastos do dia a dia ({brl(p['dia_a_dia'])}).")
        if sem_saldo:
            c4.metric("Deve sobrar", brl(p["entradas"] - p["fixas"] - p["variaveis"] - p["previstos_saidas"]),
                      border=True)
        else:
            c4.metric("Saldo no fim do mês", brl(p["saldo_fim"]),
                      border=True, delta="negativo" if p["saldo_fim"] < 0 else None, delta_color="inverse",
                      delta_arrow="off")
        if p["negativo_em"] and not sem_saldo:
            st.error(f"Pela projeção, o saldo fica **negativo a partir do dia {p['negativo_em']:%d/%m}**. O pior "
                     f"dia é {p['menor'][0]:%d/%m} ({brl(p['menor'][1])}).", icon="⚠️")
        elif p["poupanca"]:
            st.success(f"Pela projeção o mês fecha no azul, guardando {brl(p['poupanca'])}.", icon="✅")
        kp = f"cal_proj_{prox_a}_{prox_m}"
        dias_p = [{**x, "saldo": None} for x in p["dias"]] if sem_saldo else p["dias"]
        grade_clicavel(calendario.html_grade(dias_p, projetado=True, escolhido=st.session_state.get(kp)), kp,
                       f"grade_{kp}")
        st.caption("Quadrinhos tracejados = projeção, não aconteceu ainda. Sabe de algo que vai entrar ou sair? "
                   "Clique no dia (ou escolha na lista abaixo) e adicione: a projeção já conta com ele.")
        if p["sugestoes"]:
            sugestoes_da_projecao(b, p["sugestoes"], prox_a, prox_m)
        if p["grandes"]:
            fora = ", ".join(f"{g['nome']} ({brl(g['valor'])}, {g['data']:%d/%m})" for g in p["grandes"][:4])
            st.caption(f"Ficaram de fora por serem compras grandes que não se repetem: {fora}. Se alguma vai "
                       "acontecer de novo, clique no dia e adicione.".replace("$", "\\$"))
        if p["dia_a_dia"]:
            st.caption(f"Os gastos do dia a dia (cerca de **{brl(p['dia_a_dia'] / len(p['dias']))} por dia**) não "
                       "aparecem em cada quadrinho, mas já estão descontados do saldo.")
        _detalhe_do_dia(b, dias_p, kp, date(prox_a, prox_m, 1), hoje, "Saldo previsto", so_previsto=True)
        titulo_quadro("🧾", "O que deve cair em cada dia",
                      "🔒 Fixa: conta de valor quase igual todo mês (aluguel, internet, plano…). "
                      "🔀 Variável: se repete, mas o valor muda (fatura do cartão, luz…). "
                      "Você escolhe quais categorias são sempre fixas em Categorias.")
        linhas = [{"Dia": f"{r['dia']:02d}", "Conta": r["nome"], "Quando": r["quando"] or "dia de costume", "Tipo": GRUPO_CAL[r["grupo"]], "Categoria": r["categoria"],
                   "Valor": r["valor"] if r["tipo"] == "entrada" else -r["valor"],
                   "Nos últimos meses": (f"{brl(r['minimo'])}" if r["minimo"] == r["maximo"]
                                         else f"{brl(r['minimo'])} a {brl(r['maximo'])}")
                   + f" ({r['meses']} de {r['de_meses']} meses)"} for r in p["recorrentes"]]
        linhas += [{"Dia": f"{r['dia']:02d}", "Conta": r["nome"], "Quando": "conta a pagar" if r.get("conta_pagar") else "fatura importada" if r.get("fatura") else "você anotou",
                    "Tipo": "💳 Fatura" if r.get("fatura") else GRUPO_CAL["previsto"],
                    "Categoria": r["categoria"], "Valor": r["valor"] if r["tipo"] == "entrada" else -r["valor"],
                    "Nos últimos meses": "—"} for r in p["previstos"]]
        linhas.sort(key=lambda l: l["Dia"])
        if p["dia_a_dia"]:
            linhas.append({"Dia": "todo dia", "Quando": "todo dia", "Conta": "Gastos do dia a dia (média, todo dia)", "Tipo": GRUPO_CAL["variavel"],
                           "Categoria": ", ".join(c for c, _ in p["dia_a_dia_por_categoria"][:3]),
                           "Valor": -p["dia_a_dia"], "Nos últimos meses": f"{brl(p['dia_a_dia'] / len(p['dias']))} por dia"})
        st.dataframe(em_reais(pd.DataFrame(linhas), ["Valor"]) if linhas else pd.DataFrame(), hide_index=True,
                     width="stretch")
        if p["outras_entradas_media"]:
            st.caption(f"Ficaram de fora {brl(p['outras_entradas_media'])} por mês, em média, de entradas que "
                       "não se repetem.")


def sugestoes_da_projecao(b, sugestoes, ano, mes):
    """Despesas que se repetiam mas não vieram nos 2 últimos meses: ficam fora, a pessoa inclui se quiser."""
    total = sum(r["valor"] for r in sugestoes)
    titulo = f"💡 Sugestões fora da projeção: {len(sugestoes)} ({brl(total)})".replace("$", "\\$")
    with st.expander(titulo):
        st.caption("Já se repetiram, mas não vieram nos 2 últimos meses, então não entram nas contas. "
                   "Marque o que vai acontecer de novo e clique em incluir.")
        tab = pd.DataFrame({"Incluir": False, "Dia": [r["dia"] for r in sugestoes],
                            "Conta": [r["nome"] for r in sugestoes], "Valor": [r["valor"] for r in sugestoes],
                            "Veio em": [f"{r['meses']} de {r['de_meses']} meses" for r in sugestoes]})
        editada = st.data_editor(em_reais(tab, ["Valor"]), hide_index=True, width="stretch",
                                 disabled=["Dia", "Conta", "Valor", "Veio em"], key=f"sugestoes_{ano}_{mes}_{len(tab)}")
        escolhidas = [r for r, sim in zip(sugestoes, editada["Incluir"]) if sim]
        if st.button("Incluir na projeção", disabled=not escolhidas, key=f"incluir_sug_{ano}_{mes}"):
            for r in escolhidas:
                b.salvar_previsto(date(ano, mes, r["dia"]), r["nome"], r["valor"], "saida", r["categoria"],
                                  conta_filtro())
            st.rerun()


SITUACAO = {"como previsto": "✅ como previsto", "veio maior": "🔺 veio maior", "veio menor": "🔻 veio menor",
            "não veio": "❌ não veio", "ainda não veio": "⏳ ainda não veio"}


def pagina_fechamento():
    b = banco()
    cabecalho("fechamento", "Fechamento do mês")
    ano, mes = periodo()
    hoje = date.today()
    st.caption(f"**{MESES[mes - 1]} de {ano}** · troque o mês {onde_troca_o_mes()}")
    r = None
    if (ano, mes) <= (hoje.year, hoje.month):
        r = calendario.fechamento(b.listar_lancamentos(conta_id=conta_filtro()), ano, mes, hoje,
                                  b.categorias_fixas(), previstos=b.listar_previstos(conta_id=conta_filtro()),
                                  mudancas=contas_pagar.mudancas(b),
                                  contas=[] if conta_filtro() else contas_pagar.do_fechamento(b, ano, mes))
    if r is None:
        vazio("Ainda não há o que comparar", "Escolha um mês que já começou e que tenha meses anteriores importados.")
        return
    c1, c2, c3 = st.columns(3)
    c1.metric("O app previa gastar", brl(r["previsto"]), border=True)
    c2.metric("Gastou até agora" if r["parcial"] else "Gastou", brl(r["real"]), border=True)
    if r["parcial"]:
        c3.metric("Ainda pode sair", brl(r["falta"]), border=True,
                  help="As contas previstas que ainda não vieram e o que sobra do dia a dia.")
    else:
        c3.metric("Diferença", brl(r["real"] - r["previsto"]), border=True)
    if r["parcial"]:
        st.info("O mês ainda não acabou: os números vão mudar.", icon="⏳")
    marcas = {}  # ids -> só desta vez
    st.subheader("Contas previstas")
    if r["linhas"]:
        tab = pd.DataFrame({"Só desta vez": [x["excecao"] for x in r["linhas"]],
                            "Conta": [x["nome"] for x in r["linhas"]],
                            "Previsto": [x["previsto"] for x in r["linhas"]],
                            "Aconteceu": [x["real"] for x in r["linhas"]],
                            "Situação": [SITUACAO[x["situacao"]] for x in r["linhas"]]})
        ed = st.data_editor(em_reais(tab, ["Previsto", "Aconteceu"]), hide_index=True, width="stretch",
                            disabled=["Conta", "Previsto", "Aconteceu", "Situação"], key=f"fech_{ano}_{mes}")
        for x, marcado in zip(r["linhas"], ed["Só desta vez"]):
            if x["ids"] and bool(marcado) != x["excecao"]:
                marcas[tuple(x["ids"])] = bool(marcado)
    else:
        st.write("Nenhuma conta se repetia o bastante para ser prevista.")
    st.subheader("Fora das contas previstas")
    st.caption(f"O app reservava {brl(r['dia_a_dia'])} para o dia a dia; foram {brl(r['resto'])}. Marque o que foi "
               "só desta vez (um conserto, um presente): continua nos totais, mas não entra nas próximas projeções."
               .replace("$", "\\$"))
    if r["fora"]:
        fora = r["fora"][:30]
        tab = pd.DataFrame({"Só desta vez": [l["fixa"] == calendario.EXCECAO for l in fora],
                            "Data": [l["data"] for l in fora], "Descrição": [l["descricao"] for l in fora],
                            "Valor": [l["valor"] for l in fora], "Categoria": [visual.rotulo(l["categoria"]) for l in fora]})
        ed = st.data_editor(em_reais(tab, ["Valor"]), hide_index=True, width="stretch",
                            disabled=["Data", "Descrição", "Valor", "Categoria"], key=f"fora_{ano}_{mes}",
                            column_config={"Data": st.column_config.DateColumn(format="DD/MM")})
        for l, marcado in zip(fora, ed["Só desta vez"]):
            if bool(marcado) != (l["fixa"] == calendario.EXCECAO):
                marcas[(l["id"],)] = bool(marcado)
    if marcas:
        for ids, excecao in marcas.items():
            b.marcar_excecao(ids, excecao)
        st.rerun()


def pagina_simulador():
    b = banco()
    cabecalho("simulador", "Posso comprar?")
    hoje = date.today()
    mes_hoje = (hoje.year, hoje.month)
    st.caption("Simule uma compra parcelada. Nada aqui é gravado nos seus lançamentos.")
    proximos = [insights.somar_meses(*mes_hoje, k) for k in range(0, 13)]
    with st.container(border=True):
        c1, c2, c3, c4 = st.columns(4)
        valor = campo_valor(c1, "Valor da compra (R$)", None, key="sim_valor", placeholder="3000,00")
        parcelas = int(c2.number_input("Parcelas", min_value=1, max_value=simulador.MAX_PARCELAS, value=1,
                                       key="sim_parcelas", help="1 = à vista."))
        primeira = c3.selectbox("Primeira parcela em", proximos, index=1, key="sim_primeira",
                                format_func=lambda m: f"{MESES[m[1] - 1]}/{m[0]}",
                                help="No cartão, é o mês em que vence a fatura com a primeira parcela.")
        previsao = simulador.base(b, hoje, simulador.meses_da_compra(parcelas, primeira, hoje), conta_filtro())
        if previsao is None:
            st.info("Para simular, o app precisa de pelo menos um mês completo de lançamentos.", icon="🔮")
            return
        saldo = campo_valor(c4, f"{'Saldo' if previsao['modo'] == 'conta' else 'Sobra acumulada'} no fim de "
            f"{MESES[hoje.month - 1].lower()} (R$)", float(previsao["saldo"]), key=f"sim_saldo_{conta_filtro()}_{previsao['saldo']}", help="Como o mês de hoje deve fechar. Se você sabe um valor melhor, troque aqui.")
    if not valor:
        st.info("Informe o valor da compra para ver como ficam os próximos meses.", icon="🛒")
        return
    r = simulador.simular(previsao, valor, parcelas, primeira, mes_hoje, saldo)

    def nome(m):
        return f"{MESES[m[1] - 1].lower()}/{m[0]}"

    quanto = f"{parcelas} × {brl(r['parcela'])}" if parcelas > 1 else f"{brl(valor)} à vista"
    sem_negativo, pior = r["sem_negativo"], r["pior"]
    if r["primeiro_negativo"]:
        frase = (f"**{quanto}:** com essa compra o saldo pode ficar **negativo em {nome(r['primeiro_negativo'])}**. "
                 f"O pior dia é {pior['dia']:%d/%m/%Y} ({brl(pior['menor'])}). "
                 + (f"Mesmo sem a compra ele já ficaria negativo em {nome(sem_negativo)}." if sem_negativo
                    else "Sem a compra ele não fica negativo."))
        st.error(frase.replace("$", "\\$"), icon="⚠️")
    else:
        st.success((f"**{quanto}:** o saldo não fica negativo. O dia mais apertado é {pior['dia']:%d/%m/%Y}, "
                      f"com {brl(pior['menor'])}.").replace("$", "\\$"), icon="✅")
    linhas = r["meses"]
    if len(linhas) > 12:
        blocos = [linhas[i:i + 12] for i in range(0, len(linhas), 12)]
        i = st.segmented_control("Meses", range(len(blocos)), default=0, key="sim_bloco", label_visibility="collapsed",
                                 format_func=lambda i: f"{nome(blocos[i][0]['mes'])} a {nome(blocos[i][-1]['mes'])}")
        linhas = blocos[i if i is not None and i < len(blocos) else 0]
    rotulos = [f"{MESES[x['mes'][1] - 1][:3].lower()}/{x['mes'][0] % 100:02d}" for x in linhas]
    st.altair_chart(graficos.grafico_simulador(rotulos, [x["sem"] for x in linhas], [x["com"] for x in linhas],
                                               tema_escuro()), width="stretch")
    celulas = lambda campo: "".join(
        f"<td style='color:#e5534b;font-weight:700'>{graficos.inteiro(x[campo])}</td>" if x[campo] < 0
        else f"<td>{graficos.inteiro(x[campo])}</td>" for x in linhas)
    st.html("<div style='overflow-x:auto'><table style='width:100%;border-collapse:collapse;text-align:right'>"
            "<tr><th style='text-align:left'>R$</th>" + "".join(f"<th>{t}</th>" for t in rotulos) + "</tr>"
            "<tr><td style='text-align:left'>Sem a compra</td>" + celulas("sem") + "</tr>"
            "<tr><td style='text-align:left'><b>Com a compra</b></td>" + celulas("com") + "</tr>"
            "<tr><td style='text-align:left'>Pior dia, com a compra</td>" + celulas("menor") + "</tr></table></div>")
    st.caption("As duas primeiras linhas mostram o fim de cada mês. O pior dia conta a parcela como já paga, porque "
               "o app não sabe em que dia ela vai cair.")


def pagina_calculadora():
    b = banco()
    cabecalho("calculadora", "Calculadora")
    itens = b.listar_calculadora()
    r = graficos.resumo_calculadora(itens)

    c1, c2, c3 = st.columns(3)
    c1.metric("Saldo e entradas", brl(r["saldo"]), border=True)
    c2.metric("Contas do mês", brl(r["contas"]), border=True)
    if r["sobra"] >= 0:
        c3.metric("Sobra", brl(r["sobra"]), border=True,
                  delta=f"{(1 - r['pct_contas']) * 100:.0f}% do saldo" if r["saldo"] else None, delta_arrow="off")
    else:
        c3.metric("Falta", brl(-r["sobra"]), border=True, delta="as contas passam do saldo",
                  delta_color="inverse", delta_arrow="off")

    aba_contas, aba_sobra = st.tabs(["🧾 Saldo e contas", "🎯 Usar a sobra"], key="abas_calculadora")
    with aba_contas:
        col_e, col_d = st.columns([3, 2], gap="large")
        with col_e:
            with st.container(border=True):
                titulo_quadro("💰", "Saldo e entradas", "O dinheiro que você tem ou vai receber para pagar as contas: "
                              "saldo da conta, salário, dinheiro guardado que vai usar…")
                lista_calculadora(b, [i for i in itens if i["tipo"] == "saldo"], "saldo")
            with st.container(border=True):
                titulo_quadro("🧾", "Contas do mês", "Tudo o que precisa pagar no mês: aluguel, luz, internet, "
                              "cartão, escola… O dia do vencimento é opcional e ordena a lista.")
                contas = [i for i in itens if i["tipo"] == "conta"]
                lista_calculadora(b, contas, "conta")
                sugestoes_calculadora(b, contas)
        with col_d:
            with st.container(border=True):
                titulo_quadro("🍕", "Sobrou ou faltou")
                d = graficos.dados_calculadora(itens)
                if d.empty:
                    st.caption("Cadastre o saldo e as contas para ver o gráfico.")
                else:
                    st.altair_chart(graficos.grafico_calculadora(d, cor_texto(), cor_fundo()), width="stretch")
                    if r["sobra"] >= 0:
                        st.caption("Cada fatia laranja é uma conta (passe o mouse para ver qual). "
                                   "A fatia verde é o que sobra do saldo.")
                    else:
                        st.caption("A parte azul é o que o saldo consegue pagar; a vermelha é quanto falta.")
    with aba_sobra:
        aba_usar_sobra(b, itens, r)


def aba_usar_sobra(b, itens, r):
    destinos = [i for i in itens if i["tipo"] == "destino"]
    st.caption("Planeje para onde vai o dinheiro que sobra depois das contas: guardar numa reserva ou "
               "separar para um gasto extra.")
    c1, c2, c3 = st.columns(3)
    c1.metric("Sobra para usar", brl(max(r["sobra"], 0)), border=True)
    c2.metric("Já destinado", brl(r["destinos"]), border=True)
    if r["livre"] >= 0:
        c3.metric("Ainda livre", brl(r["livre"]), border=True)
    else:
        c3.metric("Passou da sobra", brl(-r["livre"]), border=True, delta="os destinos passam da sobra",
                  delta_color="inverse", delta_arrow="off")
    if r["sobra"] <= 0:
        st.warning("Este mês não sobra dinheiro: as contas já usam todo o saldo. Você pode cadastrar os "
                   "destinos mesmo assim, para quando sobrar.", icon="⚠️")
    col_e, col_d = st.columns([3, 2], gap="large")
    with col_e:
        for grupo, icone, ajuda_txt in (("Reserva", "🐷", "Dinheiro para guardar: reserva de emergência, viagem, "
                                         "carro novo…"),
                                        ("Gasto extra", "🛍️", "Algo a mais que quer pagar com a sobra: presente, "
                                         "conserto, um passeio…")):
            with st.container(border=True):
                titulo_quadro(icone, "Reservas" if grupo == "Reserva" else "Gastos extras", ajuda_txt)
                lista_calculadora(b, [i for i in destinos if (i.get("grupo") or "Reserva") == grupo], "destino",
                                  grupo=grupo)
    with col_d:
        with st.container(border=True):
            titulo_quadro("🍕", "Como a sobra fica dividida")
            d = graficos.dados_destinos(itens)
            if d.empty or d[d["grupo"] != "Passou da sobra"].empty:
                st.caption("Cadastre uma reserva ou um gasto extra para ver o gráfico.")
            else:
                st.altair_chart(graficos.grafico_destinos(d, cor_texto(), cor_fundo()), width="stretch")
                if r["livre"] < 0:
                    st.error(f"Os destinos somam {brl(r['destinos'])}, {brl(-r['livre'])} a mais do que sobra "
                             f"({brl(max(r['sobra'], 0))}). Diminua algum valor ou deixe para o mês que vem.",
                             icon="🚨")
                else:
                    st.caption("Verde = reservas, laranja = gastos extras, cinza = o que ainda não tem destino. "
                               "Passe o mouse em cada fatia para ver o nome.")


def lista_calculadora(b, itens, tipo, grupo=None):
    if not itens:
        st.caption({"saldo": "Nada cadastrado ainda.", "conta": "Nenhuma conta cadastrada ainda."}.get(
            tipo, "Nada cadastrado ainda."))
    for i in itens:
        c1, c3, c4 = st.columns([5.8, 1.9, 0.9], vertical_alignment="center")
        venc = f" · <span style='opacity:.7'>vence dia {i['dia']}</span>" if i.get("dia") else ""
        c1.html(f"<div style='display:flex;justify-content:space-between;gap:12px'>"
                f"<span><b>{html.escape(i['nome'])}</b>{venc}</span>"
                f"<span style='white-space:nowrap'>{brl(i['valor'])}</span></div>")
        with c3.popover("✏️ Editar", width="stretch"):
            formulario_calculadora(b, tipo, i, grupo=grupo)
        with c4.popover("🗑️", help="Excluir", width="stretch"):
            st.markdown(f"Excluir **{digitado(i['nome'])}**?")
            excluir = st.button("Excluir", type="primary", key=f"calc_exc_{i['id']}")
        if excluir:
            b.excluir_item_calculadora(i["id"])
            st.toast(f"{i['nome']} excluído.", icon="🗑️")
            st.rerun()
    rotulo = {"saldo": "saldo ou entrada", "conta": "conta"}.get(tipo) or (
        "reserva" if grupo == "Reserva" else "gasto extra")
    with st.expander("➕ Adicionar " + rotulo, expanded=not itens):
        formulario_calculadora(b, tipo, grupo=grupo)


def formulario_calculadora(b, tipo, item=None, grupo=None):
    item = item or {}
    k = f"{tipo}_{grupo or ''}_{item.get('id', 'novo')}"
    exemplo = {"saldo": "Ex.: Salário, Saldo da conta", "conta": "Ex.: Aluguel, Luz, Internet"}.get(tipo) or (
        "Ex.: Reserva de emergência, Viagem" if grupo == "Reserva" else "Ex.: Presente, Conserto do carro")
    with st.form(f"calc_{k}", clear_on_submit=not item, border=False):
        nome = st.text_input("Nome", value=item.get("nome", ""), placeholder=exemplo, key=f"calc_nome_{k}")
        if tipo == "conta":
            c1, c2 = st.columns([2, 1])
        else:
            c1, c2 = st.container(), None
        valor = campo_valor(c1, "Valor (R$)", float(item.get("valor", 0.0)), key=f"calc_valor_{k}")
        dia = None
        if c2 is not None:
            dia = c2.number_input("Vence dia", min_value=1, max_value=31, step=1, value=item.get("dia"),
                                  placeholder="opcional", key=f"calc_dia_{k}")
        novo_grupo = grupo
        if tipo == "destino" and item:
            novo_grupo = st.radio("Tipo", b.GRUPOS_DESTINO, horizontal=True, key=f"calc_grupo_{k}",
                                  index=b.GRUPOS_DESTINO.index(item.get("grupo") or "Reserva"))
        ok = st.form_submit_button("Salvar" if item else "Adicionar", type="primary")
    if ok:
        try:
            b.salvar_item_calculadora(tipo, nome, valor, dia, item_id=item.get("id"), grupo=novo_grupo)
            st.toast("Salvo.", icon="✅")
            st.rerun()
        except ValueError as e:
            st.error(str(e))


def sugestoes_calculadora(b, contas):
    """Oferece as cobranças que se repetem nos extratos e ainda não estão na lista."""
    lancs = b.listar_lancamentos()
    if not lancs:
        return
    hoje = date.today()
    gastos = insights.gastos_detalhados(lancs, b.listar_faturas(), b.itens_fatura([f["id"] for f in b.listar_faturas()]))
    ja = {importador.normalizar(c["nome"]) for c in contas}
    fixos = [f for f in insights.gastos_fixos(gastos, hoje.year, hoje.month)
             if importador.normalizar(f["nome"]) not in ja]
    if not fixos:
        return
    with st.expander(f"💡 Contas que se repetem nos seus extratos ({len(fixos)})"):
        st.caption("Marque as que quer trazer para a lista. O valor é o de um mês típico; dá para editar depois.")
        marcadas = [f for f in fixos if st.checkbox(f"{f['nome']} · {brl(f['valor_mes'])}", key=f"calc_sug_{f['chave']}")]
        if st.button("Trazer marcadas", disabled=not marcadas):
            for f in marcadas:
                b.salvar_item_calculadora("conta", f["nome"], f["valor_mes"])
            st.toast(f"{len(marcadas)} conta(s) adicionada(s).", icon="✅")
            st.rerun()


def quadro_conferencia(b, conta):
    """Diz se os lançamentos fecham com o saldo do banco e, se não, onde olhar."""
    r = b.conferir_saldo(conta["id"])
    if r is None:
        st.caption("🔎 Para conferir: informe o saldo de hoje (abaixo) ou importe mais um extrato com saldo.")
        return
    periodo_txt = f"de {r['de']:%d/%m} a {r['ate']:%d/%m}"
    if abs(r["diferenca"]) < 0.01:
        st.success(f"**Saldo confere** com o banco {periodo_txt}: {brl(r['banco'])}.".replace("$", "\\$"), icon="✅")
        return
    mais = "a mais" if r["diferenca"] > 0 else "a menos"
    falta = ("falta uma entrada no app, ou há uma saída sobrando" if r["diferenca"] > 0
             else "falta uma saída no app, ou há uma entrada sobrando")
    st.warning((f"**Diferença de {brl(abs(r['diferenca']))}** {periodo_txt}. O banco diz {brl(r['banco'])} e os "
                f"lançamentos dão {brl(r['esperado'])}: o banco tem {brl(abs(r['diferenca']))} {mais}, então {falta}. "
                "Se faltar um período, importe o extrato dele.").replace("$", "\\$"), icon="⚠️")
    for motivo, l in r["suspeitos"]:
        st.markdown(f"- {l['data']:%d/%m} · {digitado(l['descricao'])} · {digitado(brl(l['valor']))}: **{motivo}**")


def pagina_contas():
    b = banco()
    cabecalho("contas", "Contas")
    contas = b.listar_contas()
    if not contas:
        st.info("Ainda não há contas. Elas aparecem sozinhas quando você importa o extrato de um banco. "
                "Também dá para criar uma abaixo, por exemplo **Dinheiro** ou **Carteira**.", icon="🏦")
    for c in contas:
        with st.container(border=True):
            c1, c2, c3 = st.columns([3, 2, 1], vertical_alignment="bottom")
            novo = c1.text_input("Nome", value=c["nome"], key=f"cnome_{c['id']}")
            detalhe = " · ".join(x for x in (c["banco"], f"conta {c['numero']}" if c["numero"] else "",
                                             f"{c['lancamentos']} lançamento(s)") if x)
            c2.caption(detalhe)
            if novo.strip() != c["nome"] and c3.button("Salvar", key=f"csalvar_{c['id']}", type="primary"):
                try:
                    b.renomear_conta(c["id"], novo)
                    st.toast("Nome salvo.", icon="✅")
                    st.rerun()
                except ValueError as e:
                    st.error(str(e))
            with c3.popover("Excluir", width="stretch"):
                st.caption("Os lançamentos continuam no app, só deixam de ter conta.")
                if st.button("Excluir conta", key=f"cexc_{c['id']}"):
                    b.excluir_conta(c["id"])
                    st.rerun()
            quadro_conferencia(b, c)
    if contas:
        informar_saldo(b, contas, date.today())
    with st.form("nova_conta", clear_on_submit=True):
        c1, c2 = st.columns([3, 1], vertical_alignment="bottom")
        nome = c1.text_input("Nova conta", placeholder="Ex.: Dinheiro, Caixa da Vó")
        if c2.form_submit_button("Criar conta", width="stretch"):
            try:
                b.criar_conta(nome)
                st.toast(f"Conta {nome} criada.", icon="✅")
                st.rerun()
            except ValueError as e:
                st.error(str(e))


def oferecer_empresas(b):
    """Gastos antigos em Outras/PIX que a base de empresas reconhece: mostra e só muda se a pessoa mandar."""
    if b.obter_config("empresas_dispensado"):
        return
    achados = b.reconhecer_empresas()
    if not achados:
        return
    with st.expander(f"🏢 Reconheci {len(achados)} gasto(s) que estavam em Outras ou PIX", expanded=False):
        st.caption("Pelo nome da empresa, usando os dados públicos da Receita Federal guardados no app. Nada do seu "
                   "extrato sai deste aparelho. Desmarque o que não concordar; dá para trocar a categoria depois.")
        tab = pd.DataFrame({
            "Aplicar": True,
            "Data": [date.fromisoformat(a["data"][:10]) for a in achados],
            "Descrição": [a["descricao"] for a in achados],
            "Valor": [a["valor"] for a in achados],
            "Categoria": [visual.rotulo(a["categoria"]) for a in achados]})
        editada = st.data_editor(em_reais(tab, ["Valor"]), hide_index=True, width="stretch", key="empresas_tab",
                                 disabled=["Data", "Descrição", "Valor", "Categoria"],
                                 column_config={"Data": st.column_config.DateColumn(format="DD/MM/YYYY")})
        escolhidos = [a for a, sim in zip(achados, editada["Aplicar"]) if sim]
        c1, c2 = st.columns([1, 1])
        if c1.button(f"Aplicar em {len(escolhidos)}", type="primary", disabled=not escolhidos, width="stretch"):
            n = b.aplicar_empresas(escolhidos)
            st.session_state.pop("empresas_tab", None)
            st.toast(f"{n} gasto(s) com categoria nova.", icon="✅")
            st.rerun()
        if c2.button("Não mostrar mais", width="stretch"):
            b.definir_config("empresas_dispensado", 1)
            st.rerun()


def primeiros_passos(b, lancs, tem_dados):
    """Guia de 3 passos para quem está começando. Some quando tudo estiver feito ou se a pessoa dispensar."""
    if b.obter_config("guia_dispensado") or (tem_dados and b.orcamento_visto()):
        return  # quem já tem lançamentos e orçamento não precisa do guia
    outras = sum(1 for l in lancs if l["categoria"] in ("Outras despesas", "Outras receitas"))
    cats_ok = bool(b.obter_config("categorias_conferidas")) or (tem_dados and outras <= 0.1 * len(lancs))
    passos = [
        ("Traga seus lançamentos", tem_dados, "importar",
         "Importe o extrato do seu banco (OFX, CSV ou Excel de qualquer banco, ou PDF do Itaú) ou as faturas do cartão. "
         "Se preferir, cadastre à mão em Lançamentos."),
        ("Confira as categorias", cats_ok, "categorizar",
         "O app sugere a categoria de cada gasto e aprende com as suas correções. "
         f"{f'Há {outras} lançamento(s) em Outras: vale dar uma olhada.' if outras else ''}"),
        ("Defina o orçamento", b.orcamento_visto(), "orcamento",
         "Quanto você quer gastar por mês em cada categoria. O painel avisa quando estiver perto do limite."),
    ]
    if all(feito for _, feito, _, _ in passos):
        return
    if tem_dados:  # quem já tem lançamentos vê os números primeiro: o guia vira uma linha
        falta = [(t, pg_) for t, feito, pg_, _ in passos if not feito]
        with st.container(border=True):
            c1, c2, c3 = st.columns([4, 0.8, 1.4], vertical_alignment="center")
            c1.markdown("👋 **Falta um passo:** " + " · ".join(t.lower() for t, _ in falta))
            c2.page_link(PAGINAS[falta[0][1]], label="Ir", icon="➡️")
            if c3.button("Não mostrar mais", type="tertiary", key="guia_fechar"):
                b.definir_config("guia_dispensado", 1)
                st.rerun()
        return
    with st.container(border=True):
        st.subheader("👋 Primeiros passos")
        feitos = sum(1 for _, f, _, _ in passos if f)
        st.progress(feitos / len(passos), text=f"{feitos} de {len(passos)} concluídos")
        for i, (titulo, feito, pagina, texto) in enumerate(passos, 1):
            c1, c2 = st.columns([4, 1], vertical_alignment="center")
            c1.markdown(f"{'✅' if feito else f'**{i}.**'} **{titulo}**  \n:gray[{texto}]")
            if not feito:
                c2.page_link(PAGINAS[pagina], label="Ir", icon="➡️")
                if pagina == "lancamentos" and tem_dados and c2.button("Já conferi", key="guia_cat"):
                    b.definir_config("categorias_conferidas", 1)
                    st.rerun()
        if st.button("Não mostrar mais este guia", type="tertiary"):
            b.definir_config("guia_dispensado", 1)
            st.rerun()


def faixa_saldo(b, lancs, ano, mes):
    """De quanto o mês partiu, onde chegou e o total guardado e investido até ele."""
    contas = b.listar_contas()
    if conta_filtro():
        contas = [c for c in contas if c["id"] == conta_filtro()]
    r = calendario.saldo_do_mes(lancs, ano, mes, contas)
    g = calendario.guardado(lancs, ano, mes)
    nome, anterior = MESES[mes - 1].lower(), MESES[(mes - 2) % 12].lower()
    if r["modo"] == "conta":
        chegada = "Saldo das contas hoje" if (ano, mes) == (date.today().year, date.today().month) \
            else f"Saldo das contas no fim de {nome}"
    else:
        chegada = f"Sobra acumulada até {nome}"
    partes = [f"Veio de {anterior} **{brl(r['veio'])}**", f"+ entrou **{brl(r['entrou'])}**",
              f"− saiu **{brl(r['saiu'])}**"]
    for rotulo, chave, sinal in (("aplicado", "aplicado", "−"), ("resgatado", "resgatado", "+"),
                                 ("outros", "outros", "")):
        if r[chave]:
            partes.append(f"{sinal} {rotulo} **{brl(r[chave])}**".strip())
    with st.container(border=True):
        c1, c2 = st.columns([4, 1.4], vertical_alignment="center")
        c1.markdown((" · ".join(partes) + f"  \n#### = {chegada}: {brl(r['saldo'])}").replace("$", "\\$"),
                    help="O que sobra num mês passa para o seguinte. Com o saldo do banco (OFX ou PDF do Banco do "
                         "Brasil, ou o que você informar no Calendário), é o saldo das contas; sem ele, é tudo o que "
                         "entrou menos tudo o que saiu desde o primeiro lançamento. “Outros” é o que não passou "
                         "pelas contas, como dinheiro vivo, ou só passou entre elas.")
        c2.metric("Guardado e investido", brl(g["total"]),
                  help=f"Somando todos os meses até {nome}: investimentos (aplicações menos resgates) "
                       f"{brl(g['investido'])} e poupança {brl(g['poupanca'])}. Só conta o que está nos "
                       "lançamentos.".replace("$", "\\$"))
        if r["modo"] == "conta" and r["veio"] < 0:
            st.warning(f"O mês começou com saldo negativo. Se a conta não ficou no vermelho em {anterior}, confira "
                       "o saldo (Calendário › Informar o saldo de hoje) e os lançamentos repetidos.", icon="⚠️")




@st.dialog("Previsto para o mês")
def janela_item_futuro(x, ano, mes):
    b = banco()
    if x["ref"] is None:
        st.markdown(f"**{digitado(x['nome'])}** · dia {x['dia']} · {digitado(brl(x['valor']))}")
        st.write("A fatura vem do arquivo do cartão: para mudar, importe de novo ou mude os itens em "
                 "Gráficos e avisos › Cartão." if x["origem"] == "fatura" else
                 "Já está lançado neste mês: para mudar, abra Lançamentos.")
        return
    k = f"{ano}_{mes}_{x['tipo']}_{x['dia']}_{x['nome']}_{x['valor']}"
    nome = st.text_input("Nome", x["nome"], key=f"fut_nome_{k}")
    c1, c2 = st.columns(2)
    dia = c1.number_input("Dia", 1, calendar.monthrange(ano, mes)[1], x["dia"], key=f"fut_dia_{k}")
    valor = campo_valor(c2, "Valor (R$)", x["valor"], key=f"fut_valor_{k}")
    uma_vez = x["origem"] == "anotado"
    vale = st.radio("Vale para", VALE_PARA, index=0, horizontal=True, key=f"fut_vale_{k}",
                    help="Só neste mês: os outros meses continuam como estavam.")
    c1, c2 = st.columns(2)
    if c1.button("Salvar", type="primary", width="stretch", key=f"fut_salvar_{k}"):
        try:
            contas_pagar.mudar_item(b, x, ano, mes, nome, valor, dia, vale == VALE_PARA[1])
        except ValueError as e:
            st.error(str(e))
        else:
            st.rerun()
    with c2.popover("🗑️ Tirar", width="stretch",
                    help="Sai da previsão, conforme o 'Vale para'." if not uma_vez else "Apaga o que foi anotado."):
        st.markdown("Apagar o que foi anotado?" if uma_vez else "Tirar da previsão, conforme o **Vale para**?")
        tirar = st.button("Tirar", key=f"fut_tirar_{k}")
    if tirar:
        contas_pagar.tirar_item(b, x, ano, mes, vale == VALE_PARA[1])
        st.rerun()


@st.dialog("Adicionar ao mês")
def janela_novo_futuro(tipo, ano, mes):
    b = banco()
    st.markdown("**Nova entrada**" if tipo == "entrada" else "**Nova conta**")
    k = f"{tipo}_{ano}_{mes}"
    nome = st.text_input("Nome", key=f"fut_n_nome_{k}",
                         placeholder="Ex.: 13º salário" if tipo == "entrada" else "Ex.: Seguro do carro")
    c1, c2 = st.columns(2)
    dia = c1.number_input("Dia", 1, calendar.monthrange(ano, mes)[1], 5, key=f"fut_n_dia_{k}")
    valor = campo_valor(c2, "Valor (R$)", None, key=f"fut_n_valor_{k}")
    categoria = ""
    if tipo == "saida":
        cats = [c["nome"] for c in b.listar_categorias("saida")]
        categoria = st.selectbox("Categoria", cats, format_func=visual.rotulo, key=f"fut_n_cat_{k}",
                                 index=cats.index("Outras despesas") if "Outras despesas" in cats else 0)
    repete = st.radio("Repete", ["Só neste mês", "Todo mês"], horizontal=True, key=f"fut_n_rep_{k}")
    if st.button("Adicionar", type="primary", width="stretch", key=f"fut_n_ok_{k}"):
        try:
            contas_pagar.adicionar_item(b, tipo, ano, mes, nome, valor, dia, repete == "Todo mês", categoria)
        except ValueError as e:
            st.error(str(e))
        else:
            st.rerun()


def faturas_importadas(b, conta):
    """As faturas importadas, para a projeção usar no lugar do pagamento de costume (com filtro de conta, nenhuma)."""
    fats = [] if conta else b.listar_faturas()
    return calendario.faturas_previstas(fats, b.itens_fatura([f["id"] for f in fats]) if fats else [],
                                        b.listar_lancamentos())


def parcelas_do_cartao(b, conta, ano, mes):
    """Parcelas que terminam ou continuam até o mês, para a previsão (com filtro de conta não há cartão)."""
    fats = [] if conta else b.listar_faturas()
    itens = b.itens_fatura([f["id"] for f in fats]) if fats else []
    return calendario.parcelas_do_mes(fats, itens, ano, mes)


def inicio_futuro(b, lancs, fats, ano, mes):
    """O Início de um mês que ainda não chegou: o que deve entrar e o que já se sabe que vai sair."""
    conta = conta_filtro()
    if conta:
        lancs, fats = [l for l in lancs if l.get("conta_id") == conta], []
    itens = b.itens_fatura([f["id"] for f in fats]) if fats else []
    faturas_mes = calendario.faturas_previstas(fats, itens, lancs)
    r = calendario.mes_futuro(lancs, ano, mes, date.today(), b.categorias_fixas(),
                              b.listar_previstos(conta) + contas_no_calendario(b, ano, mes), faturas_mes,
                              contas_pagar.mudancas(b), parcelas=parcelas_do_cartao(b, conta, ano, mes))
    cabecalho("resumo", f"{MESES[mes - 1]} de {ano} · previsto")
    if r is None:
        st.info("Ainda não dá para prever este mês: importe um extrato ou adicione as contas.", icon="🔮")
        c1, c2 = st.columns(2)
        if c1.button("➕ Nova entrada", width="stretch", key="fut_vazio_entrada"):
            janela_novo_futuro("entrada", ano, mes)
        if c2.button("➕ Nova conta", width="stretch", key="fut_vazio_conta"):
            janela_novo_futuro("saida", ano, mes)
        return
    c1, c2, c3 = st.columns([1, 1, 2], vertical_alignment="center")
    if c1.button("➕ Nova entrada", type="primary", width="stretch", key="fut_nova_entrada"):
        janela_novo_futuro("entrada", ano, mes)
    if c2.button("➕ Nova conta", type="primary", width="stretch", key="fut_nova_conta"):
        janela_novo_futuro("saida", ano, mes)
    c3.caption("Clique numa linha para mudar ou tirar. Vale no Calendário, e as contas vão para Contas a pagar.")
    c1, c2, c3 = st.columns(3)
    c1.metric("Deve entrar", brl(r["total_entradas"]), border=True,
              help="Entradas que costumam vir todo mês (como o salário) e as que você anotou.")
    c2.metric("Contas fixas e boletos", brl(r["total_contas"]), border=True,
              help="Contas que se repetem no dia de costume, boletos das Contas a pagar, o que você anotou no "
                   "calendário e a fatura do cartão que vence no mês.")
    c3.metric("Deve sobrar", brl(r["sobra"]), border=True, delta="negativo" if r["sobra"] < 0 else None,
              delta_color="inverse", delta_arrow="off",
              help="Antes dos gastos do dia a dia (mercado, combustível e outros que não têm dia certo).")
    if r["dia_a_dia"]:
        st.caption(f"O dia a dia costuma somar cerca de **{brl(r['dia_a_dia'])}** num mês e não está nas contas "
                   "acima.".replace("$", "\\$"))
    mostrar_juntadas(b, r.get("juntadas", []), "futuro")
    como = {"todo mês": "🔁 todo mês", "boleto": "🧾 boleto", "anotado": "📝 anotado", "fatura": "💳 fatura",
            "lançado": "✅ lançado"}
    for coluna, titulo, itens_t in zip(st.columns(2), ("📥 Entradas previstas", "📤 Contas e boletos previstos"),
                                       (r["entradas"], r["contas"])):
        with coluna:
            st.markdown(f"**{titulo}**")
            if not itens_t:
                st.caption("Nada previsto.")
                continue
            tab = pd.DataFrame({"Dia": [x["dia"] for x in itens_t], "Nome": [x["nome"] for x in itens_t],
                                "Valor": [x["valor"] for x in itens_t],
                                "De onde": [como[x["origem"]] for x in itens_t]})
            vez = st.session_state.get("fut_vez", 0)  # muda para a linha não ficar marcada depois da janela
            sel = st.dataframe(em_reais(tab, ["Valor"]), hide_index=True, width="stretch", height=260,
                               on_select="rerun", selection_mode="single-row",
                               key=f"fut_{titulo}_{ano}_{mes}_{vez}")
            if sel.selection.rows:
                st.session_state["fut_vez"] = vez + 1
                janela_item_futuro(itens_t[sel.selection.rows[0]], ano, mes)



def pagina_resumo():
    b = banco()
    lancs = b.listar_lancamentos(conta_id=conta_filtro())
    fats = b.listar_faturas()
    tem_dados = bool(lancs or fats)
    if not tem_dados:
        cabecalho("resumo", f"Olá, {st.session_state['perfil']}!")
        st.markdown("Este é o seu app de finanças. 🔒 Os dados ficam **só neste computador**.")
        primeiros_passos(b, lancs, tem_dados)
        if b.obter_config("guia_dispensado"):
            vazio("Ainda não há lançamentos", "Assim que você importar um extrato, o Início mostra quanto "
                  "entrou, quanto saiu e para onde foi o dinheiro no mês.")
        return
    ano, mes = periodo()
    if (ano, mes) > (date.today().year, date.today().month):
        inicio_futuro(b, lancs, fats, ano, mes)
        return
    itens_todos = b.itens_fatura([f["id"] for f in fats])
    df = analise.para_dataframe(analise.com_faturas(lancs, [] if conta_filtro() else fats,
                                                    [] if conta_filtro() else itens_todos))
    a_ant, m_ant = analise.mes_anterior(ano, mes)
    atual, ant = analise.totais(df, ano, mes), analise.totais(df, a_ant, m_ant)
    gastos = insights.gastos_detalhados(lancs, [] if conta_filtro() else fats, itens_todos)
    fixas_cat = b.categorias_fixas()
    previsao, falta = previsao_com_lista(b, lancs, gastos, ano, mes, fixas_cat)
    def botao_pdf():
        try:
            pdf = relatorio_pdf(b, ano, mes, lancs, fats, gastos)
        except ImportError:
            st.caption("PDF: feche e abra o app pelo atalho")
            return
        st.download_button("📄 Relatório PDF", data=pdf, width="stretch",
                           file_name=f"Resumo {MESES[mes - 1]} {ano} - {st.session_state['perfil']}.pdf",
                           mime="application/pdf", help="Uma página com o resumo, os gráficos, o orçamento e as "
                                                       "metas do mês, para guardar ou imprimir.")

    cabecalho("resumo", f"{MESES[mes - 1]} de {ano}", extra=botao_pdf if atual["tem_dados"] else None)
    primeiros_passos(b, lancs, tem_dados)
    soltos = sum(1 for l in [*lancs, *itens_todos] if l["categoria"] in INCERTAS)
    if soltos:
        with st.container(border=True):
            c1, c2 = st.columns([3, 1], vertical_alignment="center")
            c1.markdown(f"🏷️ **{soltos} lançamento(s) sem categoria.** Eles vêm juntos por empresa ou pessoa: "
                        "um toque resolve vários.")
            if c2.button("Categorizar agora", type="primary", width="stretch", key="inicio_categorizar"):
                st.switch_page(PAGINAS["categorizar"])
    aviso_transferencias(b)

    # ---- números do topo: entradas, saídas, saldo e a previsão do mês ----
    celular = e_celular()
    st.html(CSS_NUMEROS)
    caixa_kpis = st.container(key="kpis")
    c1, c2, c3, c4 = caixa_kpis.columns(4)
    kpis_do_mes(df, ano, mes, atual, ant, colunas=(c1, c2, c3), linhas=not celular)
    if previsao and previsao["sem_historico"]:
        c4.metric("Previsão de gastos", "—", "precisa de um mês anterior", delta_color="off", delta_arrow="off",
                  border=True, height="stretch", help="Ainda não dá para prever: importe ou anote pelo menos um mês anterior. "
                                    f"Já gasto neste mês: {brl(previsao['ate_agora'])}.")
    elif previsao and falta:
        c4.metric("Previsão de gastos", brl(previsao["previsto"]),
                  f"faltam {brl(previsao['previsto'] - previsao['ate_agora'])}",
                  delta_color="off", delta_arrow="off", border=True, height="stretch",
                  help=f"Já gasto: {brl(previsao['ate_agora'])}, mais o que falta pagar: {brl(falta['total'])}. "
                       + (f"Menos {brl(previsao['na_fatura'])} do pagamento do cartão, porque as compras da fatura já "
                          "estão no que foi gasto. " if previsao["na_fatura"] else "") +
                       "Confira a lista em Falta pagar neste mês, logo abaixo. O dia a dia dos dias que faltam não "
                       "entra." + (f" O último gasto que o app conhece é do dia {falta['ultimo']}."
                                   if falta["ultimo"] < date.today().day else ""),
                  chart_data=None if celular else gasto_acumulado(gastos, ano, mes), chart_type="area")
    elif previsao:
        faltam = previsao["fixas_faltando"]
        margem = margem_previsao(gastos, ano, mes, previsao["dia"], tuple(fixas_cat))
        atrasado = previsao["dia"] < min(date.today().day, previsao["dias"])
        ajuda_prev = ((f"O último gasto que o app conhece é do dia {previsao['dia']}; importe o extrato mais novo "
                       "para a conta ficar melhor. " if atrasado else "")
                      + f"Já gasto até o dia {previsao['dia']} de {previsao['dias']}: {brl(previsao['ate_agora'])}. "
                      "Soma as contas que vêm todo mês e ainda não chegaram"
                      + (" (" + ", ".join(f"{f['nome']} {brl(f['valor_mes'])}" for f in faltam[:5])
                         + (f" e mais {len(faltam) - 5}" if len(faltam) > 5 else "") + ")" if faltam else "")
                      + (f", mais {brl(previsao['outras_fixas'])} de parcelas e outras fixas pela média dos meses "
                         "anteriores" if previsao["outras_fixas"] > 1 else "")
                      + ", e o dia a dia dos dias que faltam, num ritmo que mistura o deste mês com a média dos "
                      "anteriores." + (f" Compras isoladas bem acima do normal ({brl(previsao['compras_grandes'])}) "
                                       "contam uma vez só." if previsao["compras_grandes"] else "")
                      + " A poupança não entra."
                      + (f" Nos seus meses anteriores, a previsão feita neste mesmo dia errou em média "
                         f"{margem:.0f}%." if margem is not None else ""))
        c4.metric("Previsão de gastos", brl(previsao["previsto"]),
                  (f"± {margem:.0f}% · " if margem is not None else "")
                  + f"faltam {brl(max(previsao['previsto'] - previsao['ate_agora'], 0))}"
                  + (f" · dados até dia {previsao['dia']}" if atrasado else ""), delta_color="off",
                  delta_arrow="off", border=True, height="stretch", help=ajuda_prev + " A linha mostra o gasto somado dia a dia.",
                  chart_data=None if celular else gasto_acumulado(gastos, ano, mes), chart_type="area")
    elif atual["tem_dados"]:
        fv0 = insights.fixas_variaveis(gastos, ano, mes, atual["entradas"], fixas_cat)
        c4.metric("Guardado no mês", brl(fv0["poupanca"]), border=True, height="stretch",
                  help="Transferências para a poupança neste mês.")
    faixa_saldo(b, lancs, ano, mes)
    if (ano, mes) == (date.today().year, date.today().month) and not conta_filtro():
        aviso_vai_faltar(b, lancs)
        quadro_contas_a_vencer(b, limite=3, onde="ini")
    if not atual["tem_dados"]:
        st.info(f"Nenhum lançamento em {MESES[mes - 1].lower()}/{ano} ainda.")
        if st.button("📥 Importar extrato", type="primary", key="inicio_importar"):
            st.switch_page(PAGINAS["importar"])
        ultimo = b.ultimo_mes_com_dados()
        if ultimo and ultimo != (ano, mes):
            st.button(f"Ver {MESES[ultimo[1] - 1].lower()}/{ultimo[0]}, o último mês com lançamentos",
                      key="ver_ultimo_mes", on_click=definir_periodo, args=ultimo)
        if falta:
            secao_falta(b, falta, ano, mes)
        return

    if falta:
        secao_falta(b, falta, ano, mes)

    # ---- do que entrou, quanto foi para cada lado ----
    fv = insights.fixas_variaveis(gastos, ano, mes, atual["entradas"], fixas_cat)
    with st.container(border=True):
        titulo_quadro("🧾", "Do que entrou, para onde foi",
                      "Contas fixas: aluguel, contas, assinaturas, parcelas e o que se repete todo mês. Dia a dia: o "
                      "que dá para controlar. Escolha quais categorias são fixas em Categorias.")
        barra_destino(fv, atual["entradas"])
        if fv["itens_fixos"]:
            with st.expander(f"Ver as {len(fv['itens_fixos'])} contas fixas do mês"):
                st.dataframe(em_reais(pd.DataFrame([{"Conta": i["nome"], "Categoria": visual.rotulo(i["categoria"]),
                                                     "Valor": i["valor"]} for i in fv["itens_fixos"]]), ["Valor"]),
                             hide_index=True, width="stretch")

    col1, col2 = st.columns(2, gap="medium")
    # ---- Para onde foi ----
    with col1.container(border=True, height="stretch"):
        titulo_quadro("📊", "Maiores gastos")
        cat = analise.despesas_por_categoria(df, ano, mes)
        cat = cat[(cat["atual"] > 0) & ~cat["categoria"].isin(insights.CATEGORIAS_POUPANCA)].head(5)
        if cat.empty:
            st.caption("Sem despesas neste mês.")
        total = atual["saidas"] or 1
        for n_cat, (_, c) in enumerate(cat.iterrows()):
            c_bar, c_ver = st.container(key=f"maiores_{n_cat}").columns([6, 1], vertical_alignment="bottom")
            c_bar.progress(min(c["atual"] / total, 1.0),
                           text=f"{visual.rotulo(c['categoria'])} · **{brl(c['atual'])}** · {c['atual'] / total * 100:.0f}%")
            if c_ver.button("Ver", key=f"ver_{c['categoria']}", type="tertiary",
                            help=f"Ver os lançamentos de {c['categoria']} neste mês"):
                ver_lancamentos(c["categoria"], ano, mes)
        st.page_link(PAGINAS["painel"], label="Ver os gráficos completos", icon="📊")

    # ---- Orçamento ----
    with col2.container(border=True, height="stretch"):
        titulo_quadro("🎯", "Orçamento")
        orc = orcamento.do_mes(b, f"{ano}-{mes:02d}")
        if not orc:
            st.caption("Você ainda não definiu um orçamento.")
            st.page_link(PAGINAS["orcamento"], label="Definir orçamento", icon="🎯")
        else:
            todas = analise.despesas_por_categoria(df, ano, mes)
            gasto = dict(zip(todas["categoria"], todas["atual"]))
            nomes = {c["id"]: c["nome"] for c in b.listar_categorias("saida")}
            linhas = sorted(((nomes[cid], float(gasto.get(nomes[cid], 0)), v) for cid, v in orc.items() if cid in nomes),
                            key=lambda x: -x[1] / x[2])
            tot_g, tot_o = sum(g for _, g, _ in linhas), sum(v for _, _, v in linhas)
            usado = tot_g / tot_o if tot_o else 0
            cor = "red" if usado > 1 else "orange" if usado >= 0.8 else "green"
            st.container(key=f"orc_{cor}").progress(
                min(usado, 1.0), text=f":{cor}[**{usado * 100:.0f}% usado**] · {brl(tot_g)} de {brl(tot_o)}")
            passou = [n for n, g, v in linhas if g > v]
            perto = [n for n, g, v in linhas if 0.8 * v <= g <= v]
            risco = [r for r in insights.orcamento_em_risco(previsao, {n: v for n, _, v in linhas},
                                                            {n: g for n, g, _ in linhas}) if r["categoria"] not in passou]
            perto = [n for n in perto if n not in {r["categoria"] for r in risco}]
            linhas_txt = []
            if passou:
                linhas_txt.append("🚨 **Passou do limite:** " + ", ".join(visual.rotulo(n) for n in passou))
            if risco:
                linhas_txt.append("📈 **Deve passar até o fim do mês:** " + ", ".join(
                    visual.rotulo(r["categoria"]) for r in risco[:4]))
            if perto:
                linhas_txt.append("⚠️ **Perto do limite:** " + ", ".join(visual.rotulo(n) for n in perto))
            if linhas_txt:
                st.markdown("\n\n".join(linhas_txt))
            else:
                st.success("Todas as categorias dentro do orçamento.", icon="✅")
            st.page_link(PAGINAS["orcamento"], label="Ajustar orçamento", icon="🎯")

    # ---- quadros que só aparecem quando têm o que mostrar, dois por linha ----
    quadros = [lambda: quadro_avisos(gastos, ano, mes)]
    if fats:
        quadros.append(lambda: quadro_fatura(b, ano, mes))
    metas = b.listar_metas()
    invest = analise.resumo_investimentos(lancs, ano, mes)
    if invest:
        quadros.append(lambda: quadro_investimentos(b, invest, ano, mes))
    quadros.append(lambda: quadro_metas(b, metas))
    if len(b.listar_contas()) >= 2:
        quadros.append(lambda: quadro_por_conta(b, ano, mes))
    for i in range(0, len(quadros), 2):
        cols = st.columns(2, gap="medium")
        for col, desenhar in zip(cols, quadros[i:i + 2]):
            with col.container(border=True, height="stretch"):
                desenhar()


def previsao_com_lista(b, lancs, gastos, ano, mes, fixas_cat):
    """(previsão do mês, lista do que falta). Com histórico, a previsão é o já gasto mais a lista."""
    previsao = insights.previsao_mes(gastos, ano, mes, date.today(), fixas_cat)
    if not previsao:
        return previsao, None
    falta = calendario.falta_pagar(lancs, ano, mes, date.today(), fixas_cat,
                                   b.listar_previstos(conta_filtro()) + contas_no_calendario(b, ano, mes),
                                   b.ajustes_falta(ano, mes), contas_pagar.mudancas(b))
    if falta:
        # a fatura em aberto já está no que foi gasto: o pagamento dela, que está na lista, não soma de novo
        previsao["na_fatura"] = 0 if conta_filtro() else calendario.cartao_ja_contado(
            falta["itens"], b.listar_faturas(), lancs, ano, mes)
        previsao["previsto"] = previsao["ate_agora"] + falta["total"] - previsao["na_fatura"]
        previsao["dia"] = falta["ultimo"]
    return previsao, falta


def incluir_falta(b, falta, ano, mes):
    """Pesquisar uma conta já paga antes (para repetir) ou escrever uma nova."""
    conhecidas = {c["nome"]: c for c in calendario.contas_conhecidas(b.listar_lancamentos(conta_id=conta_filtro()))}
    v = st.session_state.get("versao_nova_falta", 0)
    nome = st.selectbox(
        "Incluir o que falta", list(conhecidas), index=None, accept_new_options=True, key=f"nova_falta_{v}",
        placeholder="Pesquise uma conta já paga ou escreva uma nova e aperte Enter")
    antes = conhecidas.get(nome)
    if antes:
        ja = any(i["nome"].casefold() == nome.casefold() for i in falta["itens"])
        st.caption((f"Última vez: {antes['data']:%d/%m} · {brl(antes['valor'])}."
                    + (" Já está na lista; incluir soma mais uma." if ja else "")).replace("$", "\\$"))
    c1, c2, c3 = st.columns([2, 1, 2], vertical_alignment="bottom")
    valor = campo_valor(c1, "Valor (R$)", antes["valor"] if antes else None, key=f"nova_valor_{v}_{nome}")
    dias = calendar.monthrange(ano, mes)[1]
    dia = c2.number_input("Dia", min_value=1, max_value=dias, key=f"nova_dia_{v}_{nome}",
                          value=calendario.dia_para_incluir(antes["dia"] if antes else None, ano, mes, date.today()))
    if c3.button("➕ Incluir", width="stretch", key=f"nova_incluir_{v}"):
        try:
            b.salvar_previsto(date(ano, mes, int(dia)), nome or "", valor or 0, "saida",
                              antes["categoria"] if antes else "", conta_filtro() or None)
            st.session_state["versao_nova_falta"] = v + 1
            st.rerun()
        except ValueError as erro:
            st.error(str(erro))


def mostrar_juntadas(b, juntadas, chave):
    """Anotado com outro nome que conta uma vez só junto com a conta que se repete: dá para separar."""
    for j in juntadas:
        c1, c2 = st.columns([4, 1], vertical_alignment="center")
        c1.caption(f"👯 **{digitado(j['nome'])}** e **{digitado(j['com'])}** têm o mesmo valor ({digitado(brl(j['valor']))}) em dias próximos: "
                   "contei uma vez só.")
        if c2.button("São contas diferentes", key=f"sep_{chave}_{j['id']}", width="stretch"):
            b.separar_previsto(j["id"])
            st.rerun()


def tabela_falta(b, itens, ano, mes, grupo):
    """Um grupo da lista do que falta: marcar, desmarcar e corrigir o valor."""
    tabela = pd.DataFrame([{"Vai pagar": i["marcado"], "Dia": i["dia"], "Conta": i["nome"], "Valor": i["valor"],
                            "Por quê": i["detalhe"]} for i in itens])
    v = st.session_state.get("versao_falta", 0)
    novo = st.data_editor(
        tabela, hide_index=True, width="stretch", disabled=["Dia", "Conta", "Por quê"],
        key=f"falta_{grupo}_{ano}_{mes}_{v}",
        column_config={"Valor": st.column_config.NumberColumn("Valor (R$)", min_value=0.0, format="%.2f"),
                       "Dia": st.column_config.NumberColumn(width="small")})
    mudou = False
    for i, marcado, valor in zip(itens, novo["Vai pagar"], novo["Valor"]):
        if bool(marcado) != i["marcado"]:
            b.marcar_falta(ano, mes, i, bool(marcado))
            mudou = True
        if pd.notna(valor) and round(float(valor), 2) != i["valor"]:
            a = b.ajustes_falta(ano, mes)
            b.definir_ajustes_falta(ano, mes, {**a, "valores": {**a.get("valores", {}), i["chave"]: round(float(valor), 2)}})
            mudou = True
    if mudou:
        st.session_state["versao_falta"] = v + 1
        st.rerun()


def secao_falta(b, falta, ano, mes):
    """A lista do que falta pagar no mês: desmarcar, corrigir o valor ou incluir uma conta."""
    with st.expander(f"🧾 Falta pagar neste mês: {brl(falta['total'])}"):
        st.caption("É o que soma na **Previsão de gastos**. Desmarque o que não vai ter, corrija o valor ou "
                   "inclua o que faltou. Quando a conta aparecer no extrato, ela sai da lista sozinha.")
        mostrar_juntadas(b, falta.get("juntadas", []), "falta")
        grupos = {g: [i for i in falta["itens"] if i["grupo"] == g] for g in calendario.GRUPOS}
        if grupos["certa"]:
            st.markdown("**✅ Contas certas**")
            st.caption("Vêm todo mês ou estão em Contas a pagar.")
            tabela_falta(b, grupos["certa"], ano, mes, "certa")
        else:
            st.write("Nenhuma conta certa está faltando.")
        if grupos["pode"]:
            st.markdown("**❔ Pode acontecer**")
            st.caption("Não somam no total. Marque a que vai ter neste mês; o app lembra nos próximos.")
            tabela_falta(b, grupos["pode"], ano, mes, "pode")
        if grupos["parou"] and st.toggle(f"Parou de vir ({len(grupos['parou'])})", key="falta_parou",
                                         help="Contas que não aparecem há 2 meses ou mais."):
            tabela_falta(b, grupos["parou"], ano, mes, "parou")
        incluir_falta(b, falta, ano, mes)
        if falta["dia_a_dia"] >= 1:
            st.caption(f"Fora da previsão: o dia a dia (mercado, lanches…), que nos dias que faltam costuma somar "
                       f"cerca de {brl(falta['dia_a_dia'])}.")


@st.cache_data(ttl=3600, show_spinner=False)
def margem_previsao(gastos, ano, mes, dia, fixas):
    """Erro médio (%) da previsão nos meses anteriores, no mesmo dia do mês (guardado por 1 hora)."""
    return insights.erro_da_previsao(gastos, ano, mes, dia, list(fixas))


def gasto_acumulado(gastos, ano, mes):
    """Gasto do mês somado dia a dia (sem poupança), para a linha do cartão de previsão."""
    doms = gastos[(gastos["ano"] == ano) & (gastos["mes"] == mes) & ~gastos["categoria"].isin(insights.CATEGORIAS_POUPANCA)]
    por_dia = {}
    for d, v in zip(doms["data"], doms["valor"]):
        if d:
            por_dia[d.day] = por_dia.get(d.day, 0.0) + float(v)
    if not por_dia:
        return None
    total, serie = 0.0, []
    for dia in range(1, max(por_dia, default=1) + 1):
        total += por_dia.get(dia, 0.0)
        serie.append(round(total, 2))
    return serie


def titulo_quadro(icone, texto, ajuda_txt=None):
    """Mesmo título em todos os quadros (tamanho, ícone e o ❓ opcional)."""
    st.markdown(f"##### {icone} {texto}", help=ajuda_txt)


CORES_DESTINO = {"Contas fixas": "#257de0", "Dia a dia": "#f47230", "Guardado": "#00b894", "Sobrou": "#9aa5b4"}


def barra_destino(fv, entradas):
    """Uma barra só, do tamanho das entradas, dividida em fixas, dia a dia, guardado e o que sobrou."""
    partes = [("Contas fixas", fv["fixas"]), ("Dia a dia", fv["variaveis"]), ("Guardado", fv["poupanca"])]
    sobra = entradas - sum(v for _, v in partes)
    if sobra > 0:
        partes.append(("Sobrou", sobra))
    base = max(entradas, sum(v for _, v in partes)) or 1
    dados = pd.DataFrame([{"parte": n, "valor": v, "pct": v / base, "ordem": i}
                          for i, (n, v) in enumerate(partes) if v > 0])
    if not dados.empty:
        grafico = alt.Chart(dados).mark_bar(height=26, cornerRadius=4, stroke=cor_fundo(), strokeWidth=2).encode(
            x=alt.X("sum(pct):Q", stack="zero", axis=None, scale=alt.Scale(domain=[0, 1])),
            color=alt.Color("parte:N", legend=None, scale=alt.Scale(domain=list(CORES_DESTINO),
                                                                     range=list(CORES_DESTINO.values()))),
            order=alt.Order("ordem:Q"),
            tooltip=[alt.Tooltip("parte:N", title=" "),
                     alt.Tooltip("valor:Q", title="R$", format=",.2f"),
                     alt.Tooltip("pct:Q", title="das entradas", format=".0%")],
        ).properties(height=34)
        st.altair_chart(grafico, width="stretch")
    cols = st.columns(4)
    rotulos = [("Contas fixas", fv["fixas"]), ("Dia a dia", fv["variaveis"]), ("Guardado", fv["poupanca"]),
               ("Sobrou" if sobra >= 0 else "Faltou", abs(sobra))]
    for col, (nome, valor) in zip(cols, rotulos):
        cor = CORES_DESTINO.get(nome, "#ec4647")
        pct = f" · {valor / entradas * 100:.0f}%" if entradas else ""
        col.markdown(f"<span style='color:{cor}'>●</span> {nome}{pct}  \n**{brl(valor)}**",
                     unsafe_allow_html=True)


# ---------- Contas a pagar ----------
REPETE = ["Só uma vez", "Todo mês", "Por um número de meses"]
POR_PAGINA_CONTAS = 8


def contas_no_calendario(b, ano, mes):
    """Contas a pagar no formato dos previstos (com o filtro de conta ligado ficam de fora: não têm conta)."""
    return [] if conta_filtro() else contas_pagar.previstos(b, ano, mes, date.today())


def texto_situacao(o):
    if o["situacao"] == "paga":
        como = "dinheiro" if o["paga"]["forma"] == "dinheiro" else "banco"
        return f":green[✅ Paga em {date.fromisoformat(o['paga']['data']):%d/%m} · {como}]"
    dias = f"{o['dias']} dia" + ("s" if o["dias"] != 1 else "")
    if o["situacao"] == "atrasada":
        return f":red[❗ Atrasada há {dias}]"
    if o["situacao"] == "vence":
        return ":orange[⏳ Vence hoje]" if not o["dias"] else f":orange[⏳ Vence em {dias}]"
    return "A vencer"


@st.dialog("Conta a pagar")
def janela_conta(conta=None):
    b = banco()
    k = conta["id"] if conta else "nova"
    nome = st.text_input("Nome", conta["nome"] if conta else "", key=f"cp_nome_{k}",
                         placeholder="Ex.: Internet, Financiamento do carro")
    c1, c2 = st.columns(2)
    valor = campo_valor(c1, "Valor (R$)", conta["valor"] if conta else None, key=f"cp_valor_{k}")
    venc = c2.date_input("Primeiro vencimento", conta["vencimento"] if conta else date.today(),
                         format="DD/MM/YYYY", key=f"cp_venc_{k}")
    cats = [c["nome"] for c in b.listar_categorias("saida")]
    atual = conta["categoria"] if conta and conta["categoria"] in cats else "Outras despesas"
    categoria = st.selectbox("Categoria", cats, index=cats.index(atual) if atual in cats else 0,
                             format_func=visual.rotulo, key=f"cp_cat_{k}")
    antes = 1 if not conta or conta["vezes"] is None else 0 if conta["vezes"] == 1 else 2
    repete = st.radio("Repete", REPETE, index=antes, horizontal=True, key=f"cp_rep_{k}")
    vezes, primeira = (1 if repete == REPETE[0] else None), 1
    if repete == REPETE[2]:
        c1, c2 = st.columns(2)
        vezes = c1.number_input("Quantas faltam", min_value=1, max_value=600, step=1,
                                value=conta["vezes"] if conta and (conta["vezes"] or 0) > 1 else 6, key=f"cp_vezes_{k}")
        primeira = c2.number_input("A primeira é a parcela nº", min_value=1, max_value=600, step=1,
                                   value=conta["primeira"] if conta else 1, key=f"cp_primeira_{k}")
        a, m = divmod(venc.year * 12 + venc.month - 1 + vezes - 1, 12)
        ultima = date(a, m + 1, min(venc.day, calendar.monthrange(a, m + 1)[1]))
        st.caption(f"Última parcela: {ultima:%d/%m/%Y}. Depois disso a conta some sozinha.")
    c1, c2 = st.columns(2)
    if c1.button("Salvar", type="primary", width="stretch", key=f"cp_salvar_{k}"):
        try:
            contas_pagar.salvar(b, nome, valor, venc, vezes, primeira, categoria, conta["id"] if conta else None)
        except ValueError as e:
            st.error(str(e))
        else:
            st.rerun()
    if conta:
        with c2.popover("🗑️ Excluir conta", width="stretch"):
            st.write("Sai da lista, com o que estava marcado como pago. Os gastos já lançados continuam.")
            if st.button("Excluir", key=f"cp_excluir_{k}"):
                contas_pagar.excluir(b, conta["id"])
                st.rerun()


@st.dialog("Paguei")
def janela_paguei(o, item=None):
    """item: linha de contas_pagar.a_vir, que vira conta cadastrada só quando a pessoa confirma."""
    b = banco()
    st.markdown(f"**{digitado(o['nome'])}** · vence em {o['vencimento']:%d/%m} · {brl(o['valor'])}")
    como = st.radio("Como você pagou?", ["PIX, boleto ou banco", "Dinheiro"], horizontal=True, key="cp_como")
    hoje = date.today()
    escolhas = ["Hoje"] + (["No vencimento"] if o["vencimento"] < hoje else []) + ["Outro dia"]
    resposta = st.segmented_control("Pagou quando?", escolhas, key=f"cp_quando_{o['id']}_{o['mes']}")
    quando = {"Hoje": hoje, "No vencimento": o["vencimento"]}.get(resposta)
    if resposta == "Outro dia":
        quando = st.date_input("Dia do pagamento", None, max_value=hoje, format="DD/MM/YYYY",
                               key=f"cp_dia_{o['id']}_{o['mes']}")
    valor = campo_valor(st, "Valor pago (R$)", float(o["valor"]), key=f"cp_pago_{o['id']}_{o['mes']}", minimo=0.01)
    st.caption("Em dinheiro, o app já lança o gasto. No banco, só marca: o gasto vem no extrato."
               )
    if st.button("Marcar como paga", type="primary", width="stretch", disabled=quando is None,
                 help="Diga antes em que dia pagou." if quando is None else None):
        conta_id = contas_pagar.assumir(b, item, *periodo()) if item else o["id"]
        try:
            contas_pagar.pagar(b, conta_id, o["mes"], quando, valor, "dinheiro" if como == "Dinheiro" else "banco")
        except ValueError as erro:
            st.error(str(erro))
        else:
            st.rerun()


@st.dialog("Parece que você já pagou", width="large")
def janela_ja_pagou():
    b = banco()
    lista = contas_pagar.sugestoes(b, date.today())
    if not lista:
        st.success("Tudo conferido.", icon="✅")
    else:
        st.write("Encontrei no extrato pagamentos que combinam com contas a pagar. "
                 "Confirme para não contar duas vezes.")
    for n, s in enumerate(lista[:4]):
        o, l = s["conta"], s["lanc"]
        mesmo = s["tipo"] == "mesmo"
        with st.container(border=True):
            if len(s["opcoes"]) > 1:  # mais de uma parcela em aberto: a mais antiga vem escolhida
                o = st.selectbox(f"Qual parcela de {o['nome']} é essa?", s["opcoes"], key=f"cp_qual_{n}",
                                 format_func=lambda x: f"a de {x['vencimento']:%d/%m} · {brl(x['valor'])}")
                s = {**s, "conta": o, "mes": o["mes"]}
            c1, c2, c3 = st.columns([5, 2, 2], vertical_alignment="center")
            titulo = f"**{digitado(o['nome'])}** · marcada como paga em dinheiro ({digitado(brl(o['paga']['valor']))})" \
                if mesmo else f"**{digitado(o['nome'])}** · {digitado(brl(o['valor']))} · vencimento {o['vencimento']:%d/%m}"
            c1.markdown((titulo + f"  \n:gray[Extrato: {l['data']:%d/%m} · {digitado(l['descricao'])} · {digitado(brl(l['valor']))}]"))
            c2.button("É o mesmo" if mesmo else "É essa", type="primary", width="stretch", key=f"cp_sim_{n}",
                      on_click=contas_pagar.confirmar, args=(b, s))
            c3.button("São dois" if mesmo else "Não é", width="stretch", key=f"cp_nao_{n}",
                      on_click=contas_pagar.recusar, args=(b, s))
    if len(lista) > 4:
        st.caption(f"E mais {len(lista) - 4}.")
    st.caption("**É essa** marca a conta como paga com o lançamento do extrato. **É o mesmo** apaga o gasto anotado "
               "à mão e fica só o do extrato.")
    if st.button("Fechar", key="cp_fechar"):
        st.rerun()


def aviso_ja_pagou(b):
    n = len(contas_pagar.sugestoes(b, date.today()))
    if not n:
        return
    with st.container(border=True):
        c1, c2 = st.columns([4, 1], vertical_alignment="center")
        c1.markdown(f"🧾 **{n} pagamento(s) no extrato** combinam com contas a pagar.")
        if c2.button("Conferir", type="primary", width="stretch", key="cp_conferir"):
            janela_ja_pagou()


def aviso_pago_pelo_extrato(b):
    """O que o app marcou sozinho: a pessoa confere, e desfaz se não for."""
    lista = contas_pagar.novidades(b)
    if not lista:
        return
    with st.container(border=True):
        st.markdown(f"✅ **Marquei como paga pelo extrato ({len(lista)})**")
        for x in lista[:4]:
            k = f"{x['id']}_{x['mes']}"
            c1, c2, c3 = st.columns([6, 1.2, 1.8], vertical_alignment="center")
            texto = f"**{digitado(x['nome'])}** · {date.fromisoformat(x['data']):%d/%m} · {digitado(brl(x['valor']))}"
            if x["antes"]:
                texto += f" (você tinha marcado {date.fromisoformat(x['antes']['data']):%d/%m}; fiquei com o do extrato)"
            c1.markdown(texto)
            c2.button("Ok", key=f"cp_visto_{k}", width="stretch", type="primary",
                      on_click=contas_pagar.visto, args=(b, x))
            c3.button("Não é essa", key=f"cp_desf_{k}", width="stretch",
                      on_click=contas_pagar.desfazer_automatico, args=(b, x))
        if len(lista) > 4:
            st.caption(f"E mais {len(lista) - 4}.")


def aviso_sem_extrato(b):
    """Marcada como paga e o extrato daqueles dias não mostra."""
    lista = contas_pagar.sem_extrato(b)
    if not lista:
        return
    with st.container(border=True):
        st.markdown(f"🔎 **Marcada como paga, mas o extrato não mostra ({len(lista)})**")
        for x in lista[:3]:
            k = f"{x['id']}_{x['mes']}"
            c1, c2, c3 = st.columns([5, 2.4, 1.6], vertical_alignment="center")
            c1.markdown(f"**{digitado(x['nome'])}** · {date.fromisoformat(x['data']):%d/%m} · {digitado(brl(x['valor']))}")
            c2.button("Paguei por outro banco", key=f"cp_fora_{k}", width="stretch",
                      on_click=contas_pagar.paguei_por_fora, args=(b, x))
            c3.button("Não paguei", key=f"cp_naopg_{k}", width="stretch",
                      on_click=contas_pagar.desmarcar, args=(b, x["id"], x["mes"]))
        if len(lista) > 3:
            st.caption(f"E mais {len(lista) - 3}.")


@st.dialog("🧹 Lançamentos repetidos", width="large")
def janela_repetidos():
    b = banco()
    grupos = b.repetidos()
    if not grupos:
        st.success("Nenhum lançamento repetido.")
        if st.button("Fechar", key="rp_fechar"):
            st.rerun()
        return
    st.caption("Mesmo dia, valor e nome. Confira: se foi uma compra só, apague a cópia. Se foram duas, diga "
               "“São duas” e ela não aparece mais.")
    for g in grupos[:6]:
        ids = "_".join(str(x["id"]) for x in g)
        c1, c2, c3 = st.columns([5, 1.6, 1.2], vertical_alignment="center")
        dia = g[0]["data"]
        c1.markdown((f"**{dia:%d/%m/%Y} · {brl(g[0]['valor'])}** · {len(g)} vezes  \n:gray["
                     + " | ".join(x["descricao"] for x in g) + "]").replace("$", "\\$"))
        if c2.button("Apagar a cópia", key=f"rp_ap_{ids}", type="primary", width="stretch"):
            b.apagar_copias(g)
            st.rerun(scope="fragment")
        if c3.button("São duas", key=f"rp_ok_{ids}", width="stretch"):
            b.nao_sao_repetidos([x["id"] for x in g])
            st.rerun(scope="fragment")
    if len(grupos) > 6:
        st.caption(f"Mais {len(grupos) - 6} depois destes.")
    copias = sum(len(g) - 1 for g in grupos)
    certeza = st.checkbox(f"Conferi: todas as {copias} cópias são a mesma compra", key="rp_certeza")
    if st.button(f"Apagar as {copias} cópias de uma vez", disabled=not certeza, key="rp_todas"):
        for g in grupos:
            b.apagar_copias(g)
        st.rerun()


def aviso_repetidos(b):
    n = sum(len(g) - 1 for g in b.repetidos())
    if not n:
        return
    with st.container(border=True):
        c1, c2 = st.columns([4, 1], vertical_alignment="center")
        c1.markdown(f"🧹 **{n} lançamento(s)** parecem repetidos e podem estar somando em dobro.")
        if c2.button("Conferir", type="primary", width="stretch", key="rp_conferir"):
            janela_repetidos()


COMO_VEM = {"todo mês": ("todo mês", "🔁 Se repete"), "anotado": ("uma vez", "📝 Anotada"),
            "fatura": ("fatura", "💳 Fatura")}


def linha_a_vir(x, k, c, ano, mes):
    """Uma linha do que vai vir e ainda não foi cadastrado."""
    parcela, situacao = COMO_VEM[x["origem"]]
    c[0].markdown(f"{visual.rotulo(x['categoria'] or 'Outras despesas').split()[0]} **{digitado(x['nome'])}**")
    c[1].markdown(f"{x['vencimento']:%d/%m}")
    c[2].markdown(brl(x["valor"]).replace("$", "\\$"))
    c[3].markdown(parcela)
    c[4].markdown(situacao)
    if x["origem"] == "fatura":
        return  # o pagamento da fatura vem no extrato
    if c[5].button("Paguei", key=f"av_ok_{k}", type="primary", width="stretch"):
        janela_paguei({"id": k, "mes": f"{ano:04d}-{mes:02d}", "nome": x["nome"], "valor": x["valor"],
                       "vencimento": x["vencimento"]}, x)
    if x["ref"] and c[6].button("✏️", key=f"av_ed_{k}", help="Mudar ou tirar"):
        janela_item_futuro(x, ano, mes)


def pagina_pagar():
    b = banco()
    cabecalho("pagar", "Contas a pagar")
    ano, mes = periodo()
    hoje = date.today()
    lista = contas_pagar.do_mes(b, ano, mes, hoje)
    vem = []  # o que se repete, o anotado e a fatura: aparecem junto, sem precisar cadastrar
    if not conta_filtro():
        fats = b.listar_faturas(ano, mes)
        itens_f = b.itens_fatura([f["id"] for f in fats]) if fats and (ano, mes) > (hoje.year, hoje.month) else []
        vem = contas_pagar.a_vir(b, ano, mes, hoje, b.listar_lancamentos(), calendario.faturas_previstas(fats, itens_f, b.listar_lancamentos()))
    # o que se repete mas não é conta (padaria, mercado...) fica à parte e não soma no que há para pagar
    fixas = set(b.categorias_fixas()) | {analise.CARTAO}
    costume = [x for x in vem if x["origem"] == "todo mês" and x["categoria"] not in fixas]
    vem = [x for x in vem if x not in costume]
    pago = sum(o["paga"]["valor"] for o in lista if o["paga"])
    falta = sum(o["valor"] for o in lista if not o["paga"]) + sum(x["valor"] for x in vem)
    st.caption(f"**{MESES[mes - 1]} de {ano}** · troque o mês {onde_troca_o_mes()}")
    c1, c2, c3, c4 = st.columns(4)
    c1.metric("A pagar no mês", brl(pago + falta), border=True)
    c2.metric("Já pago", brl(pago), border=True)
    c3.metric("Falta pagar", brl(falta), border=True)
    c4.metric("Atrasadas", sum(o["situacao"] == "atrasada" for o in lista), border=True)
    if st.button("➕ Nova conta a pagar", type="primary"):
        janela_conta()
    linhas = [("conta", o) for o in lista] + [("vem", x) for x in vem]
    linhas.sort(key=lambda l: (l[0] != "conta" or l[1]["situacao"] != "atrasada", l[1]["vencimento"]))
    if costume and st.toggle(f"Mostrar também os gastos que costumam acontecer ({len(costume)}, "
                             f"{brl(sum(x['valor'] for x in costume))})".replace("$", "\\$"), key="cp_costume"):
        linhas += [("vem", x) for x in sorted(costume, key=lambda x: x["vencimento"])]
    if not linhas:
        st.info("Nenhuma conta neste mês. Cadastre o que você tem para pagar: internet, água, parcelas, "
                "boletos." if not contas_pagar.listar(b) else "Nenhuma conta vence neste mês.", icon="🧾")
        return
    paginas = (len(linhas) - 1) // POR_PAGINA_CONTAS + 1
    pagina = 1
    if paginas > 1:
        pagina = st.segmented_control("Página", list(range(1, paginas + 1)), default=1, key=f"cp_pag_{ano}_{mes}") or 1
    larguras = [4, 1.3, 1.8, 1.4, 2.8, 1.8, 0.8]
    for col, t in zip(st.columns(larguras), ["Conta", "Vence", "Valor", "Parcela", "Situação"]):
        col.caption(t)
    contas = {c["id"]: c for c in contas_pagar.listar(b)}
    inicio_pag = (pagina - 1) * POR_PAGINA_CONTAS
    for n, (tipo, o) in enumerate(linhas[inicio_pag:pagina * POR_PAGINA_CONTAS], start=inicio_pag):
        c = st.columns(larguras, vertical_alignment="center")
        if tipo == "vem":
            linha_a_vir(o, f"{ano}_{mes}_{n}", c, ano, mes)
            continue
        k = f"{o['id']}_{o['mes']}"
        c[0].markdown(f"{visual.rotulo(o['categoria'] or 'Outras despesas').split()[0]} **{digitado(o['nome'])}**")
        c[1].markdown(f"{o['vencimento']:%d/%m}")
        c[2].markdown(brl(o["paga"]["valor"] if o["paga"] else o["valor"]).replace("$", "\\$"))
        c[3].markdown(o["parcela"])
        c[4].markdown(texto_situacao(o))
        if o["paga"]:
            c[5].button("Desmarcar", key=f"cp_des_{k}", width="stretch",
                        on_click=contas_pagar.desmarcar, args=(b, o["id"], o["mes"]))
        elif c[5].button("Paguei", key=f"cp_ok_{k}", type="primary", width="stretch"):
            janela_paguei(o)
        if c[6].button("✏️", key=f"cp_ed_{k}", help="Mudar ou excluir esta conta"):
            janela_conta(contas[o["id"]])


def quadro_contas_a_vencer(b, limite=5, onde="av"):
    """No Início e em Avisos: o que venceu ou está para vencer."""
    lista = contas_pagar.avisos(b, date.today())
    if not lista:
        return
    with st.container(border=True):
        titulo_quadro("🧾", f"Contas a pagar ({len(lista)})",
                      "Contas vencidas e sem marcar, e as que vencem nos próximos 7 dias.")
        for o in lista[:limite]:
            c1, c2 = st.columns([8, 1.4], vertical_alignment="center")
            c1.markdown(f"{texto_situacao(o)} · **{digitado(o['nome'])}** · {o['vencimento']:%d/%m} · {digitado(brl(o['valor']))}")
            if c2.button("Paguei", key=f"cp_{onde}_{o['id']}_{o['mes']}", type="primary", width="stretch"):
                janela_paguei(o)
        st.page_link(PAGINAS["pagar"], label="Ver todas as contas a pagar", icon="🧾")


def quadro_avisos(gastos, ano, mes):
    titulo_quadro("💡", "Avisos")
    avisos, cats_ja = [], set()
    icone_tipo = {"dobro": "👯", "acima": "⚡", "nova": "🆕"}
    for a in insights.cobrancas_estranhas(gastos, ano, mes)[:2]:
        cats_ja.add(a["categoria"])
        avisos.append(f"{icone_tipo[a['tipo']]} **{a['nome']}** ({brl(a['valor'])}): {a['texto']}")
    for a in [a for a in insights.fora_do_normal(gastos, ano, mes) if a["categoria"] not in cats_ja][:2]:
        quanto = f"{a['pct']:+.0f}%" if a["pct"] is not None else "nova"
        avisos.append(f"🚨 **{visual.rotulo(a['categoria'])}** acima do normal: {brl(a['atual'])} (:red[{quanto}])")
    for o in contas_pagar.avisos(banco(), date.today())[:3][::-1]:
        avisos.insert(0, f"{texto_situacao(o)}: **{o['nome']}** ({brl(o['valor'])})")
    sugestoes, _ = insights.sugestoes_economia(gastos, ano, mes)
    for sg in sugestoes[:max(3 - len(avisos), 0)]:
        avisos.append(f"💰 **{sg['titulo']}**: até {brl(sg['economia_ano'])} por ano")
    if avisos:
        st.markdown("\n\n".join(avisos))
    else:
        st.success("Nada fora do normal neste mês.", icon="✅")
    st.page_link(PAGINAS["insights"], label="Ver todos os avisos", icon="💡")


def bloco_fatura(f, situacao, aqui, nome=""):
    """Uma fatura no quadro do Início: vencimento, mês das compras, valor gasto e situação."""
    venc = pd.Timestamp(f["vencimento"])
    compras = analise.referente_a({"vencimento": venc.date()}).replace("referente a", "compras de")
    cor = "#9aa5b4" if not aqui else "#1faa6c" if situacao.startswith("✓") else "#e0782f"
    borda = "#257de0;background:rgba(37,125,224,.10)" if aqui else "rgba(130,140,155,.35)"
    st.html(f'''<div style="border:1px solid {borda};border-radius:12px;padding:12px 16px">
<div style="display:flex;justify-content:space-between;align-items:center;gap:12px">
<div><b style="font-size:1.05rem">Vence {venc:%d/%m}</b><div style="opacity:.7;font-size:.9rem">{compras}{nome}</div></div>
<b style="font-size:1.6rem;white-space:nowrap{"" if aqui else ";opacity:.6"}">{brl(f["total_lancamentos"])}</b></div>
<span style="display:inline-block;margin-top:8px;padding:3px 12px;border-radius:20px;font-size:.85rem;
font-weight:700;color:{cor};background:{cor}24">{situacao}</span></div>''')


def quadro_fatura(b, ano, mes):
    titulo_quadro("💳", "Fatura do cartão")
    do_mes = b.listar_faturas(ano, mes)
    mostrar = sorted(do_mes + analise.pagas_adiantadas(b.listar_faturas(), ano, mes), key=lambda f: str(f["vencimento"]))
    if not mostrar:
        st.caption(f"Nenhuma fatura com vencimento em {MESES[mes - 1].lower()}.")
        st.page_link(PAGINAS["importar"], label="Importar faturas", icon="📥")
        return
    cartoes = {f"{f['banco']} final {f['cartao']}" if f["cartao"] else f["banco"] for f in mostrar}
    um = next(iter(cartoes)) if len(cartoes) == 1 else None  # o nome vai no rodapé, não em cada bloco
    for f in mostrar:
        nome = "" if um else f" · {f['banco']} final {f['cartao'] or '?'}"
        bloco_fatura(f, *analise.situacao_fatura(f, ano, mes), nome=nome)
    c_nome, c_ver = st.columns([1, 1], vertical_alignment="center")
    if um:
        c_nome.caption(um)
    if c_ver.button("Ver a fatura ›", type="primary", width="stretch", key="ver_fatura_inicio"):
        st.switch_page(PAGINAS["painel"])


def quadro_investimentos(b, inv, ano, mes):
    titulo_quadro("📈", "Investimentos", "Aplicações e resgates de CDB reconhecidos nos extratos. O rendimento "
                                         "(juros) continua como entrada.")
    c1, c2 = st.columns(2)
    c1.metric(f"Aplicado em {MESES[mes - 1].lower()}", brl(inv["aplicado"]))
    c2.metric(f"Resgatado em {MESES[mes - 1].lower()}", brl(inv["resgatado"]))
    liquido = inv["aplicado_total"] - inv["resgatado_total"]
    if liquido >= 0:
        st.markdown(f"Continua aplicado, pelo que foi importado: **{brl(liquido)}**")
    else:
        st.markdown(f"Você resgatou **{brl(-liquido)}** a mais do que aplicou nos extratos importados "
                    "(dinheiro aplicado antes deles, ou juros).")
    contar = b.investimentos_nos_totais()
    novo = st.toggle("Contar aplicação como gasto e resgate como renda", value=contar, key="inv_nos_totais")
    if novo != contar:
        b.definir_investimentos_nos_totais(novo)
        st.rerun()


def quadro_metas(b, metas):
    titulo_quadro("🏁", "Metas")
    if not metas:
        st.caption("Junte dinheiro para uma viagem, uma reserva ou uma compra grande. O app mostra quanto guardar "
                   "por mês.")
        st.page_link(PAGINAS["metas"], label="Criar uma meta", icon="🏁")
        return
    todos = b.listar_lancamentos()
    for m in metas[:3]:
        pr = insights.progresso_meta(m, todos, date.today())
        st.progress(pr["pct"], text=f"**{m['nome']}** · {brl(pr['juntado'])} de {brl(m['alvo'])}")
        st.caption(texto_meta(m, pr).replace("**", ""))
    st.page_link(PAGINAS["metas"], label="Ver e editar as metas", icon="🏁")


def abas_sob_demanda(nomes, chave):
    """Abas que avisam qual está aberta, para montar só ela (num Streamlit antigo, monta todas como antes)."""
    try:
        return st.tabs(nomes, key=chave, on_change="rerun")
    except TypeError:
        return st.tabs(nomes)


def se_aberta(aba):
    """`for _ in se_aberta(aba):` roda o bloco dentro da aba só se ela estiver aberta."""
    if getattr(aba, "open", None) is not False:
        with aba:
            yield


def pagina_painel():
    b = banco()
    cabecalho("painel", "Gráficos")
    lancs = b.listar_lancamentos(conta_id=conta_filtro())
    if not lancs and not b.listar_faturas():
        vazio("Os gráficos aparecem aqui", "Importe pelo menos um extrato para ver os gastos por categoria. "
              "Com dois meses ou mais, o painel também compara um mês com o outro.")
        return
    df = analise.para_dataframe(b.lancamentos_com_faturas(conta_id=conta_filtro()))
    ano, mes = periodo()
    st.caption(f"{MESES[mes - 1]} de {ano} · troque o mês na barra lateral"
               + ("" if conta_filtro() or not b.listar_faturas() else
                  " · nos meses com fatura importada, as compras do cartão entram em cada categoria no lugar do "
                  "pagamento da fatura"))
    a_ant, m_ant = analise.mes_anterior(ano, mes)
    atual, ant = analise.totais(df, ano, mes), analise.totais(df, a_ant, m_ant)
    tem_ant = ant["tem_dados"]

    # ---- Resumo do mês (sempre visível, sem as linhas: a evolução tem aba própria) ----
    kpis_do_mes(df, ano, mes, atual, ant, linhas=False)
    nota = (f"Comparado com {MESES[m_ant - 1].lower()}/{a_ant}." if tem_ant
            else "Sem dados do mês anterior para comparar.")
    internas = [l for l in b.listar_lancamentos(ano, mes, conta_filtro())
                if l["interna"] and l["categoria"] not in (importador.APLICACAO, importador.RESGATE)]
    if internas:
        env = sum(l["valor"] for l in internas if l["tipo"] == "saida")
        rec = sum(l["valor"] for l in internas if l["tipo"] == "entrada")
        nota += f" Fora dos totais: transferências entre contas próprias (enviado {brl(env)}, recebido {brl(rec)})."
    st.caption(nota)
    if not atual["tem_dados"]:
        st.info(f"Nenhum lançamento em {MESES[mes - 1]}/{ano}.")

    aba_mes, aba_contas, aba_cartao, aba_evol, aba_pix = abas_sob_demanda(
        ["📅 Este mês", "🏦 Contas bancárias", "💳 Cartão de crédito", "📈 Evolução", "👥 PIX e pessoas"], "abas_painel")

    for _ in se_aberta(aba_contas):
        secao_contas(b, ano, mes)

    for _ in se_aberta(aba_cartao):
        secao_cartao(b, ano, mes)

    # ================= Este mês =================
    for _ in se_aberta(aba_mes):
        fats_p = [] if conta_filtro() else b.listar_faturas()
        gastos_p = insights.gastos_detalhados(lancs, fats_p, b.itens_fatura([f["id"] for f in fats_p]))
        if not gastos_p.empty and atual["tem_dados"]:
            prev = previsao_com_lista(b, lancs, gastos_p, ano, mes, b.categorias_fixas())[0]
            d_ritmo, n_media = graficos.dados_ritmo(gastos_p, ano, mes, prev)
            st.subheader("Ritmo do mês")
            st.altair_chart(graficos.grafico_ritmo(d_ritmo, cor_texto(), cor_fundo()), width="stretch")
            st.caption("Gasto somado dia a dia (sem poupança)"
                       + (f", comparado com a média dos {n_media} meses anteriores" if n_media else "")
                       + (". O tracejado laranja vai até a previsão do fim do mês." if prev else ".")
                       + " Linha azul acima da cinza = gastando mais rápido que o normal.")
        cat = analise.despesas_por_categoria(df, ano, mes)
        orc = orcamento.do_mes(b, f"{ano}-{mes:02d}")
        col_rosca, col_orc = st.columns([1, 1], gap="large") if orc else (st.container(), None)
        with col_rosca:
            para_onde_foi(b, df, ano, mes, atual["saidas"])
        if orc:
            with col_orc:
                st.subheader("Orçamento do mês")
                grafico_orcamento(cat, orc, b)

        tabela = cat[(cat["atual"] > 0) | (cat["mes_anterior"] > 0)]
        if not tabela.empty:
            st.subheader("Comparação por categoria")
            t = pd.DataFrame({
                "Categoria": tabela["categoria"].map(visual.rotulo),
                "Este mês": tabela["atual"],
                "Mês anterior": tabela["mes_anterior"],
                "Variação": [variacao_txt(a, p) for a, p in zip(tabela["atual"], tabela["mes_anterior"])],
            })
            if analise.totais(df, ano - 1, mes)["tem_dados"]:
                t[f"{MESES[mes - 1]}/{ano - 1}"] = tabela["ano_anterior"]
                t["Variação no ano"] = [variacao_txt(a, p) for a, p in zip(tabela["atual"], tabela["ano_anterior"])]
            reais = [c for c in t.columns if c in ("Este mês", "Mês anterior", f"{MESES[mes - 1]}/{ano - 1}")]
            sel = st.dataframe(em_reais(t, reais), hide_index=True, width="stretch", on_select="rerun",
                               selection_mode="single-row", key=f"comp_{ano}_{mes}")
            st.caption("Clique numa linha para ver os lançamentos dessa categoria.")
            linhas_sel = sel.selection.rows if sel else []
            if linhas_sel:
                ver_lancamentos(tabela["categoria"].iloc[linhas_sel[0]], ano, mes)

    # ================= Evolução =================
    for _ in se_aberta(aba_evol):
        st.subheader("Gasto por categoria, mês a mês")
        mapa_calor(df, ano, mes)

        st.subheader("Entradas x saídas")
        serie = analise.serie_mensal(df, ano, mes)
        longo = serie.melt(id_vars=["rotulo", "inicio"], value_vars=["entradas", "saidas"],
                           var_name="tipo", value_name="valor")
        longo["tipo"] = longo["tipo"].map({"entradas": "Entradas", "saidas": "Saídas"})
        longo["valor_txt"] = longo["valor"].map(brl)
        ordem = list(serie["rotulo"])
        barras = alt.Chart(longo).mark_bar(cornerRadiusTopLeft=4, cornerRadiusTopRight=4).encode(
            x=alt.X("rotulo:N", sort=ordem, title=None, axis=alt.Axis(labelAngle=0)),
            xOffset=alt.XOffset("tipo:N", sort=["Entradas", "Saídas"]),
            y=alt.Y("valor:Q", title=None, axis=EIXO_REAIS),
            color=alt.Color("tipo:N", sort=["Entradas", "Saídas"],
                            scale=alt.Scale(domain=["Entradas", "Saídas"], range=[COR_ENTRADA, COR_SAIDA]),
                            legend=alt.Legend(title=None, orient="top")),
            tooltip=[alt.Tooltip("rotulo:N", title="Mês"), alt.Tooltip("tipo:N", title="Tipo"),
                     alt.Tooltip("valor_txt:N", title="Valor")],
        )
        st.altair_chart(barras.properties(height=300), width="stretch")

        st.subheader("Sobrou ou faltou")
        st.altair_chart(graficos.grafico_sobra(serie, cor_texto()), width="stretch")
        st.caption(f"Entradas menos saídas de cada mês. A linha tracejada é a média do período "
                   f"({brl(float(serie['saldo'].mean()))} por mês).")

        st.subheader("Contas fixas x dia a dia")
        fats_e = [] if conta_filtro() else b.listar_faturas()
        gastos_e = insights.gastos_detalhados(lancs, fats_e, b.itens_fatura([f["id"] for f in fats_e]))
        meses_e = list(zip(serie["ano"], serie["mes"]))
        d_fx, ent_fx = graficos.dados_fixas_por_mes(gastos_e, meses_e, dict(zip(meses_e, serie["entradas"])),
                                                    b.categorias_fixas())
        st.altair_chart(graficos.grafico_fixas_por_mes(d_fx, ent_fx, cor_texto(), cor_fundo()), width="stretch")
        st.caption("O traço em cada mês marca as entradas: o que fica entre o topo da barra e o traço é o que sobrou.")

        contas_s = [c for c in b.listar_contas() if c["saldo"] is not None and c["saldo_data"]]
        if conta_filtro():
            contas_s = [c for c in contas_s if c["id"] == conta_filtro()]
        if contas_s:
            todos_l = b.listar_lancamentos()
            d_s = graficos.saldo_das_contas(contas_s, todos_l, meses_e)
            if not d_s.empty:
                st.subheader("Saldo das contas")
                st.altair_chart(graficos.grafico_saldos(d_s, list(serie["rotulo"]), CORES_CATEGORIAS, cor_fundo()),
                                width="stretch")
                st.caption("Saldo no fim de cada mês, calculado para trás a partir do saldo do último extrato "
                           "importado (OFX). Lançamentos que faltam no app deixam a conta aproximada.")
        with st.expander("Ver tabela mês a mês"):
            st.dataframe(em_reais(pd.DataFrame({
                "Mês": [date(int(a), int(m), 1) for a, m in zip(serie["ano"], serie["mes"])],
                "Entradas": serie["entradas"],
                "Saídas": serie["saidas"],
                "Saldo": serie["saldo"],
                "Saídas vs mês anterior": [variacao_txt(a, p) if i else "–" for i, (a, p) in
                                           enumerate(zip(serie["saidas"], serie["saidas"].shift(1)))],
            }).iloc[::-1], ["Entradas", "Saídas", "Saldo"]), hide_index=True, width="stretch",
                column_config={"Mês": coluna_mes()})

        st.subheader("Ano a ano")
        anual = analise.serie_anual(df)
        if len(anual) >= 2:
            anual["media_txt"] = anual["media_saidas"].map(brl)
            anual["ano_txt"] = anual["ano"].astype(str)
            g = alt.Chart(anual).encode(
                x=alt.X("ano_txt:N", title=None, axis=alt.Axis(labelAngle=0)),
                y=alt.Y("media_saidas:Q", title="Média de saídas por mês", axis=EIXO_REAIS),
                tooltip=[alt.Tooltip("ano_txt:N", title="Ano"), alt.Tooltip("media_txt:N", title="Média/mês")],
            )
            st.altair_chart((g.mark_bar(color=COR_SAIDA, cornerRadiusTopLeft=4, cornerRadiusTopRight=4, size=40)
                             + g.mark_text(dy=-8, color=cor_texto()).encode(text="media_txt:N")).properties(height=240),
                            width="stretch")
            st.caption("Média mensal, para comparar anos de forma justa mesmo com um ano incompleto.")
        else:
            st.caption("A comparação entre anos aparece quando houver lançamentos de pelo menos dois anos.")
        with st.expander("Ver tabela ano a ano"):
            st.dataframe(em_reais(pd.DataFrame({
                "Ano": anual["ano"].astype(str),
                "Meses com dados": anual["meses"],
                "Entradas": anual["entradas"],
                "Saídas": anual["saidas"],
                "Saldo": anual["saldo"],
                "Média de saídas/mês": anual["media_saidas"],
                "Média vs ano anterior": [variacao_txt(a, p) if i else "–" for i, (a, p) in
                                          enumerate(zip(anual["media_saidas"], anual["media_saidas"].shift(1)))],
            }).iloc[::-1], ["Entradas", "Saídas", "Saldo", "Média de saídas/mês"]), hide_index=True, width="stretch")

    # ================= PIX e pessoas =================
    for _ in se_aberta(aba_pix):
        periodo_pix = st.segmented_control("Período", ["Este mês", f"Ano de {ano}"], default="Este mês",
                                           key="pix_periodo", label_visibility="collapsed")
        com_pessoa = df[df["pessoa"].notna() & (df["pessoa"] != "") & (df["ano"] == ano)]
        if periodo_pix != f"Ano de {ano}":
            com_pessoa = com_pessoa[com_pessoa["mes"] == mes]
            titulo_p = f"{MESES[mes - 1]}/{ano}"
        else:
            titulo_p = f"{ano} inteiro"
        if com_pessoa.empty:
            st.caption("Nenhum PIX ou transferência no período.")
        else:
            st.subheader(f"PIX e transferências · {titulo_p}")
            rec = float(com_pessoa[com_pessoa["tipo"] == "entrada"]["valor"].sum())
            env = float(com_pessoa[com_pessoa["tipo"] == "saida"]["valor"].sum())
            c1, c2 = st.columns(2)
            c1.metric("Recebido", brl(rec))
            c2.metric("Enviado", brl(env))
            d_pix = graficos.dados_pix(com_pessoa[["pessoa", "tipo", "valor"]])
            st.altair_chart(graficos.grafico_pix(d_pix, cor_texto()), width="stretch")
            st.caption("As 8 pessoas com mais movimento. Recebido para a direita, enviado para a esquerda.")
            tab = (com_pessoa.assign(rec=com_pessoa["valor"].where(com_pessoa["tipo"] == "entrada", 0),
                                     env=com_pessoa["valor"].where(com_pessoa["tipo"] == "saida", 0))
                   .groupby("pessoa").agg(rec=("rec", "sum"), env=("env", "sum"), n=("valor", "size"))
                   .assign(tot=lambda x: x["rec"] + x["env"]).sort_values("tot", ascending=False))
            with st.expander(f"Ver todas as {len(tab)} pessoas"):
                st.dataframe(em_reais(pd.DataFrame({
                    "Pessoa / empresa": tab.index,
                    "Recebido": [v or None for v in tab["rec"]],
                    "Enviado": [v or None for v in tab["env"]],
                    "Qtd.": tab["n"].values,
                }), ["Recebido", "Enviado"]), hide_index=True, width="stretch")


def pagina_importar():
    cabecalho("importar", "Importar")
    aba_extrato, aba_fatura = st.tabs(["🏦 Extrato do banco", "💳 Fatura do cartão"])
    with aba_fatura:
        importar_faturas()
    with aba_extrato:
        importar_extrato()


INCERTAS = ("Outras despesas", "Outras receitas")
NOVA_CONTA = "__nova__"


def criar_categoria_na_revisao(chave, itens, associar):
    """Botão "Criar categoria nova" na própria revisão: cria e já põe nela o que a pessoa escolher.
    itens: {rótulo: (tipo, o que associar)}. associar(nome, lista do que foi escolhido)."""
    def ao_criar(_, nome, escolhidos):
        associar(nome, escolhidos)
        st.toast(f"Categoria {nome} aplicada a {len(escolhidos)} item(ns).", icon="✅")

    botao_criar_categoria(chave, None, ao_criar, itens=itens)


def perguntar_duvidas(duvidas, cats, chave, historico=(), limite=15):
    """Pergunta a categoria dos lançamentos que o app não soube classificar, com pistas e um palpite.
    duvidas: lista de (índice, descrição, valor, tipo, data, extra) com extra = {"parcela", "forma"}.
    Responder é opcional. Devolve {índice: nome da categoria} só dos que a pessoa respondeu."""
    if not duvidas:
        return {}
    grupos = {}
    for idx, desc, valor, tipo, data, extra in duvidas:
        g = grupos.setdefault((importador.normalizar(desc) or desc, tipo),
                              {"desc": desc, "tipo": tipo, "idx": [], "total": 0.0, "valor": valor,
                               "data": data, "extra": extra or {}})
        g["idx"].append(idx)
        g["total"] += abs(valor)
    ordem = sorted(grupos.values(), key=lambda g: -g["total"])[:limite]
    nomes_tipo = {t: sorted(c["nome"] for c in cats if c["tipo"] == t and c["nome"] not in INCERTAS)
                  for t in ("entrada", "saida")}
    for n, g in enumerate(ordem):
        g["palpite"], g["pistas"] = dicas.pistas(g["desc"], g["valor"], g["data"], set(nomes_tipo[g["tipo"]]),
                                                 historico, g["extra"].get("parcela", ""), g["extra"].get("forma"))
        g["chave"] = f"duv_{chave}_{n}"

    def usar_palpites():
        for g in ordem:
            if g["palpite"] and not st.session_state.get(g["chave"]):
                st.session_state[g["chave"]] = g["palpite"]

    respostas = {}
    with st.container(border=True):
        st.subheader(f"🤔 Ajude a categorizar ({len(grupos)})")
        st.caption("Não tenho certeza da categoria destes. Responda os que souber: o app lembra da resposta "
                   "nas próximas importações. Os que ficarem sem resposta vão para Outras, e dá para mudar depois.")
        com_palpite = sum(1 for g in ordem if g["palpite"])
        if com_palpite:
            st.button(f"💡 Usar os {com_palpite} palpite(s)", on_click=usar_palpites, key=f"palp_{chave}",
                      help="Preenche só os que ainda estão sem resposta. Dá para trocar depois.")
        for g in ordem:
            opcoes = nomes_tipo[g["tipo"]]
            if g["palpite"]:
                opcoes = [g["palpite"]] + [o for o in opcoes if o != g["palpite"]]
            c1, c2 = st.columns([3, 2], vertical_alignment="center")
            vezes = f"{len(g['idx'])}× · " if len(g["idx"]) > 1 else ""
            pistas = " · ".join(g["pistas"])
            palpite = f"  \n💡 Palpite: **{visual.rotulo(g['palpite'])}**" if g["palpite"] else ""
            c1.markdown(f"**{g['desc']}**  \n:gray[{vezes}{brl(g['total'])} · "
                        f"{'entrada' if g['tipo'] == 'entrada' else 'saída'}"
                        f"{' · ' + pistas if pistas else ''}]{palpite}")
            escolha = c2.selectbox("Categoria", opcoes, index=None, placeholder="Não sei (deixar em Outras)",
                                   format_func=lambda o, p=g["palpite"]: visual.rotulo(o) + ("  (palpite)" if o == p else ""),
                                   key=g["chave"], label_visibility="collapsed")
            if escolha:
                for i in g["idx"]:
                    respostas[i] = escolha
        def responder(nome, chaves):
            for c in chaves:
                st.session_state[c] = nome

        criar_categoria_na_revisao(f"cat_duv_{chave}", {f"{g['desc']} ({'entrada' if g['tipo'] == 'entrada' else 'saída'})":
                                   (g["tipo"], g["chave"]) for g in ordem}, responder)
        if len(grupos) > limite:
            st.caption(f"Mais {len(grupos) - limite} ficaram em Outras. Ajuste na tabela abaixo se quiser.")
        if respostas:
            st.success(f"{len(respostas)} lançamento(s) com categoria escolhida por você.", icon="✅")
    return respostas


@contextmanager
def carregando(texto, mostrar=True):
    """Cobre a tela com um aviso enquanto o trabalho dura. Só aparece se passar de um instante (0,3 s)."""
    espaco = st.empty()
    if mostrar:
        espaco.markdown(
            "<style>.carregando{position:fixed;inset:0;z-index:1000000;display:flex;flex-direction:column;"
            "align-items:center;justify-content:center;gap:18px;background:rgba(14,17,23,.86);color:#fff;"
            "text-align:center;padding:24px;opacity:0;animation:aparece .2s ease .3s forwards}"
            "@keyframes aparece{to{opacity:1}}@keyframes gira{to{transform:rotate(360deg)}}"
            ".carregando i{width:58px;height:58px;border-radius:50%;border:6px solid rgba(255,255,255,.25);"
            "border-top-color:#4c9bf5;animation:gira .9s linear infinite}"
            ".carregando b{font-size:1.4rem}.carregando span{opacity:.8}</style>"
            f"<div class='carregando' role='status'><i></i><b>{html.escape(texto)}</b>"
            "<span>Aguarde, não feche nem clique em nada.</span></div>", unsafe_allow_html=True)
    try:
        yield
    finally:
        espaco.empty()


def arquivos_novos(arquivos):
    """True na primeira vez que este conjunto de arquivos é lido (o aviso de carregando não volta a cada clique)."""
    marca = hashlib.sha1(b"".join(hashlib.sha1(c).digest() for _, c in arquivos)).hexdigest()
    lidos = st.session_state.setdefault("arquivos_lidos", set())
    return marca, marca not in lidos


@st.cache_data(max_entries=40, ttl=3600, show_spinner=False)
def ler_extrato_guardado(nome, conteudo, formatos):
    """Lê uma vez só: a cada clique na conferência a tela é refeita."""
    return importador.ler_extrato(nome, conteudo, formatos)


@st.cache_data(max_entries=40, ttl=3600, show_spinner=False)
def ler_fatura_guardada(conteudo, nome):
    return faturas.ler_fatura(conteudo, nome)


def importar_faturas():
    b = banco()
    st.caption("Faturas do cartão em PDF, uma por mês, de **qualquer banco**, ou em CSV (Nubank, Inter, C6 e "
               "XP). Pode escolher várias de uma vez. As do Itaú e do Nubank em PDF são lidas com precisão; as "
               "outras você confere antes de importar. Cada fatura é guardada em extratos/ano/mês do vencimento. Nos totais, as compras entram no mês em que a fatura vence, como no app do banco. Só se você pagar num mês anterior, elas contam no mês do pagamento.")
    arquivos = st.file_uploader("Escolha as faturas (PDF ou CSV)", type=["pdf", "csv"], accept_multiple_files=True,
                                key=f"up_faturas_{st.session_state.get('perfil', '')}")
    if arquivos:
        marca, novo = arquivos_novos([(a.name, a.getvalue()) for a in arquivos])
        with carregando("Lendo a fatura…", novo):
            lidas, vistas, linhas = [], {}, []
            existentes = {(f["banco"], f["cartao"], f["vencimento"]) for f in b.listar_faturas()}
            lidos, pendentes = [], []
            for arq in arquivos:
                conteudo = arq.getvalue()
                try:
                    lidos.append((arq, conteudo, ler_fatura_guardada(conteudo, arq.name)))
                except faturas.EhExtrato:
                    st.error(f"**{arq.name}** é o extrato da conta, não a fatura do cartão. Envie na aba "
                             "**Extrato**, aqui em cima.", icon="🏦")
                    linhas.append({"Arquivo": arq.name, "Vencimento": "–", "Cartão": "–", "Itens": 0,
                                   "Gastos": "–", "Situação": "❌ é extrato"})
                except Exception as e:
                    linhas.append({"Arquivo": arq.name, "Vencimento": "–", "Cartão": "–", "Itens": 0,
                                   "Gastos": "–", "Situação": f"❌ {e}"})
            genericas = [x for x in lidos if x[2].generica]
            if genericas:
                st.info(f"**{len(genericas)} fatura(s) de outro banco.** O leitor genérico procura data, descrição e "
                        "valor em cada linha e acerta a maioria, mas pode pular ou trazer linha a mais. Abra cada uma "
                        "abaixo, corrija o que precisar e marque **Conferi**.", icon="🔎")
            revisados = []
            for arq, conteudo, fat in lidos:
                if not fat.generica:
                    revisados.append((arq, conteudo, fat))
                    continue
                fat, ok = revisar_fatura_generica(arq.name, conteudo, fat)
                if not ok:
                    pendentes.append(arq.name)
                # fatura com titular + adicionais: uma por cartão (o filtro de cartão dos Gráficos separa)
                revisados += [(arq, conteudo, parte) for parte in faturas.dividir_por_cartao(fat)]
            lidos = revisados
            for arq, conteudo, fat in lidos:
                if not fat.itens:
                    linhas.append({"Arquivo": arq.name, "Vencimento": fat.vencimento, "Cartão": "–",
                                   "Itens": 0, "Gastos": "–", "Situação": "❌ sem itens depois da revisão"})
                    continue
                chave = (fat.banco, fat.cartao, fat.vencimento.isoformat())
                if chave in vistas:
                    situacao = f"↩️ repetida (igual a {vistas[chave]}), será ignorada"
                else:
                    vistas[chave] = arq.name
                    lidas.append((arq.name, conteudo, fat))
                    situacao = "🔄 já importada, será atualizada" if chave in existentes else "🆕 nova"
                    if fat.generica:
                        situacao += " · 🔎 conferida" if arq.name not in pendentes else " · 🔎 falta conferir"
                        if abs(fat.total_fatura - fat.soma_itens) >= 0.01:
                            situacao += f" · ⚠️ soma diferente do total da fatura ({brl(fat.total_fatura)})"
                    elif not fat.confere:
                        situacao += f" · ⚠️ soma dos itens ({brl(fat.soma_itens)}) diferente do total"
                linhas.append({"Arquivo": arq.name, "Vencimento": f"{fat.vencimento:%d/%m/%Y}",
                               "Cartão": f"{fat.banco} final {fat.cartao or '?'}", "Itens": len(fat.itens),
                               "Gastos": fat.total_lancamentos, "Situação": situacao})
            trocar, anotados, ignorar = perguntar_dobro_fatura(b, lidas)
            linhas.sort(key=lambda l: l["Vencimento"])
            st.dataframe(em_reais(pd.DataFrame(linhas), ["Gastos"]), hide_index=True, width="stretch",
                         column_config={"Vencimento": coluna_mes("DD/MM/YYYY")})
            cats = b.listar_categorias()
            nome_cat = {c["id"]: c["nome"] for c in cats}
            id_saida = {c["nome"]: c["id"] for c in cats if c["tipo"] == "saida"}
            duvidas = [((k, n), it.descricao, it.valor, "saida", it.data, {"parcela": it.parcela})
                       for k, (_, _, fat) in enumerate(lidas) for n, it in enumerate(fat.itens)
                       if it.valor > 0 and nome_cat.get(b.sugerir_categoria(it.descricao, "saida")) in INCERTAS]
            historico = []
            if duvidas:
                fats_h = b.listar_faturas()
                historico = dicas.agrupar_historico(b.listar_lancamentos(), b.itens_fatura([f["id"] for f in fats_h]))
                historico += [(it.descricao, fat.vencimento, it.valor) for _, _, fat in lidas for it in fat.itens]
            respostas = perguntar_duvidas(duvidas, cats, "fat_" + hashlib.sha1(
                "".join(nome for nome, _, _ in lidas).encode()).hexdigest()[:8], historico)
            if pendentes:
                st.warning("Falta conferir: " + ", ".join(pendentes) + ". Marque **Conferi** em cada uma para importar.",
                           icon="🔎")
            if lidas and st.button(f"Importar {len(lidas)} fatura(s)", type="primary", disabled=bool(pendentes)):
                with carregando("Importando a fatura…"):
                    pasta = perfil_atual().extratos
                    for (k, n), cat in respostas.items():
                        b.aprender_regra(lidas[k][2].itens[n].descricao, id_saida[cat])
                    falharam = []
                    for k, (nome, conteudo, fat) in enumerate(lidas):
                        if k in ignorar:
                            continue
                        try:
                            destino = importador.arquivar(nome, conteudo, f"{fat.banco} Cartão {fat.cartao}",
                                                          fat.vencimento.year, fat.vencimento.month, pasta, chave_atual())
                            juntar = anotados.get(k, {})
                            escolhidas = [id_saida.get(respostas.get((k, n))) or juntar.get(n, {}).get("categoria_id")
                                          for n in range(len(fat.itens))]
                            b.salvar_fatura(fat, destino.relative_to(perfis.PASTA_APP), categorias=escolhidas,
                                            substituir=trocar.get(k, ()))
                            for m in juntar.values():  # fica só a compra da fatura
                                b.excluir_lancamento(m["id"])
                        except Exception as e:
                            falharam.append(f"{digitado(nome)} ({e})")
                            ignorar.add(k)
                    if falharam:
                        st.error("Não consegui importar: " + "; ".join(falharam) + ". As outras entraram; "
                                 "escolha de novo só essas.", icon="⚠️")
                    mudar_iguais({(lidas[k][2].itens[n].descricao, "saida",
                                   id_saida["Outras despesas"],
                                   id_saida[cat]) for (k, n), cat in respostas.items()})
                lidas = [x for k, x in enumerate(lidas) if k not in ignorar]
                if not lidas:
                    st.stop()
                ultima = max(fat.vencimento for _, _, fat in lidas)
                definir_periodo(ultima.year, ultima.month)
                st.success(f"**{len(lidas)} fatura(s) importada(s).** Nos totais, cada fatura entra no mês em que vence. "
                           "As compras aparecem na aba **💳 Cartão de crédito** dos Gráficos.", icon="✅")
                aviso_iguais("fatura")
                st.page_link(PAGINAS["painel"], label="Ver a fatura nos Gráficos", icon="💳")
        st.session_state["arquivos_lidos"].add(marca)

    salvas = b.listar_faturas()
    if salvas:
        with st.expander(f"Faturas já importadas ({len(salvas)})"):
            st.dataframe(em_reais(pd.DataFrame({
                "Vencimento": [pd.Timestamp(f["vencimento"]).date() for f in salvas],
                "Cartão": [f"{f['banco']} final {f['cartao']}" for f in salvas],
                "Gastos": [f["total_lancamentos"] for f in salvas],
                "Boleto": [f["total_fatura"] for f in salvas],
            }).iloc[::-1], ["Gastos", "Boleto"]), hide_index=True, width="stretch", column_config={"Vencimento": coluna_mes()})
            escolha = st.selectbox("Remover uma fatura", salvas, index=None, placeholder="Escolha para remover",
                                   format_func=lambda f: f"{pd.Timestamp(f['vencimento']):%m/%Y} · final {f['cartao']}")
            if escolha and st.button("Remover fatura"):
                b.excluir_fatura(escolha["id"])
                st.rerun()


def perguntar_dobro_fatura(b, lidas):
    """Antes de importar: faturas que já estão no app (ou duas vezes entre os arquivos) com outro final ou
    vencimento, e compras anotadas à mão. Devolve ({posição: ids a substituir}, {posição: {item: anotado}},
    {posições a não importar})."""
    trocar, anotados, ignorar, usados, vistas = {}, {}, set(), set(), []
    for k, (nome, _, fat) in enumerate(lidas):
        compras = [{"data": i.data.isoformat(), "valor": i.valor, "parcela": i.parcela} for i in fat.itens]
        igual = next((n for n, c in vistas if repetidos.mesma_fatura(compras, c)), None)
        if igual is not None:
            st.warning(f"👯 **{digitado(nome)}** tem as mesmas compras de **{digitado(igual)}**: parece a mesma fatura.")
            if not st.checkbox("São faturas diferentes: importar as duas", key=f"dobro_lote_{k}_{nome}"):
                ignorar.add(k)
                continue
        vistas.append((nome, compras))
        ja = [f for f in b.faturas_parecidas(fat) if f["id"] not in usados]
        if ja:
            quais = ", ".join(f"vencimento {pd.Timestamp(f['vencimento']):%d/%m/%Y} (final {f['cartao'] or '?'})"
                              for f in ja)
            st.warning(f"👯 **{digitado(nome)}** parece a fatura que já está no app: {quais}.")
            if st.radio("O que fazer?", ["Substituir a que já está", "São faturas diferentes"], horizontal=True,
                        key=f"dobro_fat_{k}_{nome}") == "Substituir a que já está":
                trocar[k] = [f["id"] for f in ja]
                usados.update(trocar[k])
    ja_anotados = set()
    for k, (nome, _, fat) in enumerate(lidas):
        if k in ignorar:
            continue
        for n, m in sorted(b.anotados_na_fatura(fat.itens).items()):
            if m["id"] in ja_anotados:
                continue
            ja_anotados.add(m["id"])
            item = fat.itens[n]
            texto = (f"Você já anotou **{m['descricao']}** em {date.fromisoformat(m['data']):%d/%m}: é a compra "
                     f"{item.descricao} de {item.data:%d/%m} ({brl(item.valor)}). Ficar só a da fatura")
            if st.checkbox(texto.replace("$", "\\$"), value=True, key=f"anot_{k}_{n}_{m['id']}"):
                anotados.setdefault(k, {})[n] = m
    return trocar, anotados, ignorar


def revisar_fatura_generica(nome, conteudo, fat):
    """Mostra a fatura lida pelo leitor genérico para a pessoa corrigir. Devolve (fatura editada, conferida)."""
    k = "rev_" + hashlib.sha1(conteudo).hexdigest()[:10]
    conferida = st.session_state.get(k + "_ok", False)
    with st.expander(f"{'✅' if conferida else '🔎'} Conferir {nome} · {fat.banco} · {len(fat.itens)} itens",
                     expanded=not conferida):
        c1, c2, c3 = st.columns(3)
        nomes = sorted({n for _, n in faturas.BANCOS_FATURA} | {"Cartão", fat.banco})
        banco_nome = c1.selectbox("Banco", nomes, index=nomes.index(fat.banco), key=k + "_banco",
                                  accept_new_options=True)
        cartao = c2.text_input("Final do cartão", fat.cartao, max_chars=4, key=k + "_cartao",
                               placeholder="4 últimos números", help="Serve para separar um cartão do outro.")
        venc = c3.date_input("Vencimento", fat.vencimento, format="DD/MM/YYYY", key=k + "_venc",
                             help="Nos totais, a fatura entra no mês do vencimento (paga num mês anterior, no do pagamento) e é referente ao mês anterior.")
        for aviso in fat.avisos:
            st.warning(aviso, icon="⚠️")
        estranhas = fat.estranhas
        if estranhas:
            with st.popover(f"{len(estranhas)} linha(s) que pareciam lançamento e ficaram de fora"):
                st.caption("Se alguma for compra, adicione na tabela (última linha, em branco).")
                st.code("\n".join(estranhas), language=None)
        varios = len(fat.cartoes) > 1
        if varios:
            st.caption(f"Esta fatura tem **{len(fat.cartoes)} cartões** (finais {', '.join(fat.cartoes)}). "
                       "Cada um vira uma fatura separada no app, para dar para filtrar por cartão nos Gráficos. "
                       "Corrija a coluna **Cartão** se alguma compra ficou no cartão errado.")
        df = pd.DataFrame([{"Data": it.data, "Cartão": it.cartao or fat.cartao, "Descrição": it.descricao,
                            "Parcela": it.parcela, "Valor": it.valor} for it in fat.itens])
        editado = st.data_editor(
            df, key=k + "_itens", num_rows="dynamic", hide_index=True, width="stretch",
            column_config={
                "Data": st.column_config.DateColumn("Data", format="DD/MM/YYYY", required=True),
                "Cartão": st.column_config.TextColumn("Cartão", max_chars=4, help="Final do cartão desta compra. "
                                                      "Vazio = o final informado acima."),
                "Descrição": st.column_config.TextColumn("Descrição", required=True),
                "Parcela": st.column_config.TextColumn("Parcela", help="Ex.: 03/10. Deixe vazio se não é parcelado."),
                "Valor": st.column_config.NumberColumn("Valor (R$)", format="%.2f", required=True,
                                                       help="Compra positiva; estorno ou crédito negativo."),
            })
        itens = []
        for _, r in editado.iterrows():
            if pd.isna(r["Valor"]) or pd.isna(r["Data"]) or not str(r["Descrição"] or "").strip():
                continue
            antigo = next((it for it in fat.itens if it.descricao == r["Descrição"]), None)
            cartao_item = str(r["Cartão"] or "").strip() if not pd.isna(r["Cartão"]) else ""
            itens.append(faturas.ItemFatura(pd.Timestamp(r["Data"]).date(), str(r["Descrição"]).strip(),
                                            round(float(r["Valor"]), 2), str(r["Parcela"] or "").strip(),
                                            antigo.internacional if antigo else False,
                                            "" if cartao_item == fat.cartao else cartao_item))
        soma = round(sum(i.valor for i in itens), 2)
        bate = abs(soma - fat.total_fatura) < 0.01
        st.caption(f"Soma dos itens: **{brl(soma)}** · total da fatura no PDF: **{brl(fat.total_fatura)}** "
                   + ("✅ bate" if bate else "⚠️ não bate (pode ser saldo anterior, juros ou linha faltando)"))
        if varios and fat.subtotais:
            partes = []
            for c, sub in fat.subtotais.items():
                s_c = round(sum(i.valor for i in itens if (i.cartao or cartao) == c), 2)
                partes.append(f"final {c}: {brl(s_c)} {'✅' if abs(s_c - sub) < 0.01 else f'⚠️ (PDF: {brl(sub)})'}")
            st.caption("Por cartão: " + " · ".join(partes))
        conferida = st.checkbox("Conferi os itens desta fatura", key=k + "_ok")
    novo = faturas.Fatura(banco_nome or "Cartão", (cartao or "").strip(), venc,
                          venc - timedelta(days=(fat.vencimento - fat.emissao).days),
                          fat.total_fatura, soma, itens, generica=True, avisos=fat.avisos,
                          estranhas=fat.estranhas, subtotais=fat.subtotais)
    return novo, conferida


def ensinar_colunas(b, e, formatos):
    """Planilha de um formato novo: a pessoa indica as colunas uma vez e o app lembra nas próximas."""
    st.info("**Primeira vez com este formato de planilha.** Diga quais colunas são a data, a descrição e o "
            "valor. O app guarda a resposta e, nas próximas vezes, importa direto.", icon="🧩")
    st.dataframe(pd.DataFrame(e.amostra, columns=e.colunas) if e.amostra else pd.DataFrame(columns=e.colunas),
                 hide_index=True, width="stretch")
    cols = e.colunas
    def idx(papel):
        return cols.index(e.palpite[papel]) if e.palpite.get(papel) in cols else None
    c1, c2 = st.columns(2)
    data = c1.selectbox("Coluna da data", cols, index=idx("data"), placeholder="Escolha")
    desc = c2.selectbox("Coluna da descrição", cols, index=idx("descricao"), placeholder="Escolha",
                        help="O texto que diz o que foi o gasto: histórico, lançamento, estabelecimento...")
    modo = st.radio("Como aparecem os valores?",
                    ["Uma coluna só (gasto com sinal de menos ou marcado com D)",
                     "Duas colunas (uma de entradas/créditos e outra de saídas/débitos)"],
                    index=1 if e.palpite.get("credito") and not e.palpite.get("valor") else 0)
    mapa = {"data": data, "descricao": desc}
    if modo.startswith("Uma"):
        c3, c4 = st.columns(2)
        mapa["valor"] = c3.selectbox("Coluna do valor", cols, index=idx("valor"), placeholder="Escolha")
        dc = c4.selectbox("Coluna que diz se é débito (D) ou crédito (C)", ["Não tem"] + cols,
                          index=(cols.index(e.palpite["dc"]) + 1) if e.palpite.get("dc") in cols else 0,
                          help="Alguns bancos mostram o valor sem sinal e uma coluna com D ou C.")
        if dc != "Não tem":
            mapa["dc"] = dc
    else:
        c3, c4 = st.columns(2)
        mapa["credito"] = c3.selectbox("Coluna das entradas (créditos)", cols, index=idx("credito"),
                                       placeholder="Escolha")
        mapa["debito"] = c4.selectbox("Coluna das saídas (débitos)", cols, index=idx("debito"),
                                      placeholder="Escolha")
    pronto = importador.mapa_completo(mapa)
    if st.button("Usar este formato", type="primary", disabled=not pronto):
        formatos[e.assinatura] = {k: v for k, v in mapa.items() if v}
        b.definir_config("formatos_planilha", json.dumps(formatos, ensure_ascii=False))
        st.toast("Formato guardado. Das próximas vezes, este tipo de planilha entra direto.", icon="✅")
        st.rerun()
    if not pronto:
        st.caption("Escolha as colunas acima para continuar.")


AGRUPAR = ["Não agrupar", "Descrição", "Pessoa / empresa", "Categoria"]


def revisar_lancamentos(df, chave, categorias, respostas):
    """Tabela de revisão do extrato, linha a linha ou agrupada. No grupo, marcar Importar ou trocar a
    categoria vale para todos dele. O que a pessoa mudou é mantido quando ela troca o agrupamento."""
    modo = st.segmented_control("Agrupar por", AGRUPAR, default=AGRUPAR[0], key=f"{chave}_modo") or AGRUPAR[0]
    estado = st.session_state.setdefault(f"{chave}_estado", {"mudancas": {}, "modo": None, "base": {}, "v": 0})
    if (modo, respostas) != estado["modo"]:  # a tabela nasce de novo, já com o que foi mudado antes
        estado.update(modo=(modo, respostas), base=dict(estado["mudancas"]), v=estado["v"] + 1)
    atual = df.copy()
    for (i, coluna), valor in estado["base"].items():
        atual.loc[i, coluna] = valor
    key = f"{chave}_tab_{estado['v']}"
    colunas_editaveis = ["Importar", "Descrição", "Categoria", "Pessoa / empresa"]
    selecao = st.column_config.SelectboxColumn(options=categorias, required=True)

    if modo == AGRUPAR[0]:
        editado = st.data_editor(
            atual, key=key, hide_index=True, width="stretch",
            disabled=["Data", "Valor", "Já importado", "Tipo de transação"],
            column_config={"Data": st.column_config.DateColumn(format="DD/MM/YYYY"),
                           "Valor": st.column_config.NumberColumn("Valor (R$)", format="localized"), "Categoria": selecao})
    else:
        grupos = {}
        for i, r in atual[~atual["Já importado"]].iterrows():
            texto = str(r[modo] or "").strip()
            nome = (importador.normalizar(texto) or texto) if modo == "Descrição" else texto
            grupos.setdefault((nome, r["Valor"] > 0), []).append(i)
        ordem = sorted(grupos.values(), key=lambda g: (-len(g), str(atual.loc[g[0], modo]).lower()))
        linhas = []
        for g in ordem:
            cats_g = set(atual.loc[g, "Categoria"])
            linhas.append({"Importar": bool(atual.loc[g, "Importar"].all()),
                           modo if modo != "Categoria" else "Grupo": atual.loc[g[0], modo] or "(sem nome)",
                           "Qtd.": len(g), "Total": float(atual.loc[g, "Valor"].sum()),
                           "Categoria": cats_g.pop() if len(cats_g) == 1 else None})
        tabela = pd.DataFrame(linhas)
        if tabela.empty:
            st.info("Não há lançamentos novos para agrupar.")
            return atual
        novo = st.data_editor(
            tabela, key=key, hide_index=True, width="stretch",
            disabled=[c for c in tabela.columns if c not in ("Importar", "Categoria")],
            column_config={"Total": st.column_config.NumberColumn("Total (R$)", format="localized"), "Categoria": selecao})
        editado = atual.copy()
        for n, g in enumerate(ordem):
            if novo.loc[n, "Importar"] != tabela.loc[n, "Importar"]:
                editado.loc[g, "Importar"] = bool(novo.loc[n, "Importar"])
            escolhida = novo.loc[n, "Categoria"]
            if isinstance(escolhida, str) and escolhida != tabela.loc[n, "Categoria"]:
                editado.loc[g, "Categoria"] = escolhida
        st.caption("Marcar ou trocar a categoria aqui vale para todos os lançamentos do grupo.")

    grupos_novos = {}
    for i, r in editado[~editado["Já importado"]].iterrows():
        tipo = "entrada" if r["Valor"] > 0 else "saida"
        texto = str(r["Descrição"])
        rotulo = f"{texto} ({'entrada' if tipo == 'entrada' else 'saída'})"
        grupos_novos.setdefault(rotulo, (tipo, []))[1].append(i)

    def associar(nome, listas):
        for i in (i for lista in listas for i in lista):
            estado["mudancas"][(i, "Categoria")] = nome
        estado["modo"] = None  # a tabela nasce de novo com a categoria

    mudancas = {}
    for coluna in colunas_editaveis:
        for i in df.index:
            a, d = df.loc[i, coluna], editado.loc[i, coluna]
            if (a != d) and not (pd.isna(a) and pd.isna(d)):
                mudancas[(i, coluna)] = d
    estado["mudancas"] = mudancas
    if modo == AGRUPAR[0]:  # trocou numa linha: as iguais da tabela mudam na hora
        novas = {}
        for (i, coluna), valor in mudancas.items():
            if coluna != "Categoria" or estado["base"].get((i, coluna)) == valor:
                continue  # só o que mudou agora
            padrao = importador.normalizar(str(df.loc[i, "Descrição"]))
            de = atual.loc[i, "Categoria"]
            for j in df.index:
                if (j != i and len(padrao) >= 3 and (j, coluna) not in mudancas
                        and (df.loc[j, "Valor"] > 0) == (df.loc[i, "Valor"] > 0)
                        and editado.loc[j, "Categoria"] in (de, *INCERTAS)
                        and importador.normalizar(str(df.loc[j, "Descrição"])) == padrao):
                    novas[(j, coluna)] = valor
        if novas:
            estado["mudancas"] = {**mudancas, **novas}
            estado["modo"] = None
            st.rerun()
    st.caption("Trocou a categoria de uma linha? As de mesma descrição mudam junto. Troque de novo uma "
               "delas se quiser diferente.")
    criar_categoria_na_revisao(f"cat_{chave}", grupos_novos, associar)
    return editado


def importar_extrato():
    b = banco()
    st.caption("Aceita **OFX, CSV ou Excel de qualquer banco** e o **PDF do Itaú e do Banco do Brasil**. O CSV do "
               "Inter, C6, Mercado Pago, PicPay, Nubank e Bradesco é reconhecido sozinho. Cada extrato importado é "
               "guardado em extratos/ano/mês.")

    pasta_extratos = perfil_atual().extratos
    soltos = [a for a in perfis.PASTA_APP.iterdir()
              if a.is_file() and a.suffix.lower() in (".pdf", ".ofx", ".csv", ".xlsx")]
    if soltos:
        st.info(f"Há {len(soltos)} extrato(s) solto(s) na pasta do app: "
                + ", ".join(a.name for a in soltos))
        if st.button(f"📁 Guardar nos extratos de {perfil_atual().nome}"):
            movidos = importador.organizar_soltos(perfis.PASTA_APP, pasta_extratos, chave_atual())
            for origem, destino in movidos:
                st.success(f"{origem} → {destino.relative_to(perfis.PASTA_APP)}")
            if len(movidos) < len(soltos):
                st.warning("Alguns arquivos não foram reconhecidos e ficaram onde estavam.")

    guardados = sorted((a for a in cofre.listar(pasta_extratos) if "Cartão" not in a.name), reverse=True)
    origem = st.radio("De onde vem o extrato?", ["Da pasta extratos", "Escolher outro arquivo"],
                      horizontal=True, index=0 if guardados else 1)
    if origem == "Da pasta extratos":
        if not guardados:
            st.info("A pasta extratos ainda está vazia.")
            return
        caminho = st.selectbox(
            "Extrato", guardados, index=None, placeholder="Escolha um extrato",
            format_func=lambda a: str(cofre.nome_real(a).relative_to(pasta_extratos))
            + (" 🔒" if a.name.endswith(cofre.SUFIXO) else ""))
        if not caminho:
            return
        arquivos = [(cofre.nome_real(caminho).name, cofre.ler(caminho, chave_atual()))]
    else:
        enviados = st.file_uploader("Escolha um ou vários extratos", type=["ofx", "csv", "xlsx", "xls", "txt", "pdf"],
                                    accept_multiple_files=True,
                                    help="Baixe o extrato no site ou app do banco; pode escolher vários meses de "
                                         "uma vez. O formato que funciona melhor é o OFX (às vezes chamado de Money "
                                         "ou Quicken). CSV e Excel também servem. PDF, por enquanto, só do Itaú e "
                                         "do Banco do Brasil.")
        st.button("❓ Como baixar o extrato do meu banco?", type="tertiary", on_click=ajuda_extrato)
        if not enviados:
            return
        arquivos = [(a.name, a.getvalue()) for a in enviados]
    marca, novo = arquivos_novos(arquivos)
    with carregando("Lendo o extrato…", novo):
        revisar_extratos(b, arquivos, pasta_extratos)
    st.session_state["arquivos_lidos"].add(marca)


def ler_extratos(b, arquivos):
    """[(nome, conteúdo, extrato)] dos arquivos que deram para ler, do mais antigo ao mais novo. None quando
    é preciso perguntar as colunas de uma planilha antes."""
    formatos = json.loads(b.obter_config("formatos_planilha", "{}"))
    lidos = []
    for nome, conteudo in arquivos:
        rotulo = f"**{nome}**: " if len(arquivos) > 1 else ""
        try:
            extrato = ler_extrato_guardado(nome, conteudo, formatos)
        except importador.PrecisaColunas as e:
            ensinar_colunas(b, e, formatos)
            return None
        except Exception as e:
            st.error(f"{rotulo}não consegui ler o arquivo: {e}")
            continue
        if not extrato.transacoes:
            st.warning(f"{rotulo}nenhuma transação encontrada neste arquivo.")
            continue
        if extrato.ignoradas:
            exemplos = "  \n".join(extrato.ignoradas[:5]).replace("$", "\\$")
            n = len(extrato.ignoradas)
            st.warning(f"{rotulo}{n} {'linha ficou' if n == 1 else 'linhas ficaram'} de fora porque não "
                       f"deu para ler a data ou o valor. Confira no arquivo:  \n{exemplos}")
        lidos.append((nome, conteudo, extrato))
    return sorted(lidos, key=lambda x: max(t.data for t in x[2].transacoes))


def perguntar_manuais(b, itens_lidos, posicoes, conta_de, chave):
    """Mostra o que parece já ter sido lançado à mão. Devolve {posição: id do lançamento a juntar}."""
    por_conta = {}
    for i in posicoes:
        por_conta.setdefault(conta_de[itens_lidos[i]["grupo"]], []).append((i, itens_lidos[i]["t"]))
    achados, usados = {}, set()
    for conta_id, transacoes in por_conta.items():
        for i, m in b.parecidos_manuais(transacoes, conta_id).items():
            if m["id"] not in usados:
                achados[i] = m
                usados.add(m["id"])
    if not achados:
        return {}
    juntar = {}
    with st.container(border=True):
        st.markdown(f"**👯 {len(achados)} parece(m) já lançado(s) à mão**")
        st.caption("Marcado: fica um lançamento só, com a data e o nome do banco e a sua categoria. "
                   "Desmarque se forem duas coisas diferentes.")
        for i, m in sorted(achados.items()):
            t = itens_lidos[i]["t"]
            texto = (f"{brl(abs(t.valor))} · à mão em {date.fromisoformat(m['data']):%d/%m}: {m['descricao']} "
                     f"· no banco em {t.data:%d/%m}: {t.descricao}")
            if st.checkbox(texto.replace("$", "\\$").replace("*", "\\*"), value=True, key=f"manual_{chave}_{i}_{m['id']}"):
                juntar[i] = m["id"]
    return juntar


def quadro_extrato(b, lidos, conta_de, chave):
    """O app contra o extrato: o que sobra, o que falta e se o PDF foi lido direito."""
    for nome, _, extrato in lidos:
        erros = conferencia.leitura(extrato.saldos, extrato.transacoes)
        if erros:
            dia, lido, banco_diz = erros[0]
            st.error((f"**{digitado(nome)}: a leitura não fecha com o saldo do banco** em {len(erros)} dia(s). O primeiro é "
                      f"{dia:%d/%m/%Y}: pelo que foi lido daria {digitado(brl(lido))} e o banco diz {digitado(brl(banco_diz))}. "
                      "Não apague nada por esta conferência e avise quem cuida do app."), icon="🛑")
            return
    contas = {}
    for _, _, extrato in lidos:
        contas.setdefault(conta_de[(extrato.banco, extrato.numero or "")], []).append(extrato.transacoes)
    for conta_id, arquivos in contas.items():
        r = b.conferir_extrato(arquivos, conta_id)
        if r is None:
            continue
        periodo_txt = f"de {r['de']:%d/%m/%Y} a {r['ate']:%d/%m/%Y}"
        if r["bate"]:
            st.success(f"**O app bate com o extrato** {periodo_txt}: {r['no_arquivo']} lançamento(s), "
                       "nada sobrando e nada faltando.", icon="✅")
        elif r["sobram"]:
            soma = {tipo: sum(x["valor"] for x in r["sobram"] if x["tipo"] == tipo) for tipo in ("saida", "entrada")}
            st.warning((f"**{len(r['sobram'])} lançamento(s) a mais no app** {periodo_txt}, que o extrato não tem: "
                        f"{brl(soma['saida'])} em saídas e {brl(soma['entrada'])} em entradas. Em geral são "
                        "cópias da mesma compra.").replace("$", "\\$"), icon="⚠️")
            with st.expander(f"Ver e apagar os {len(r['sobram'])} que sobram"):
                certo = st.checkbox("Este arquivo é o extrato completo desses dias", key=f"ext_ok_{chave}_{conta_id}",
                                    help="Se o arquivo veio filtrado (só um tipo, só alguns dias), o que ficou "
                                         "de fora apareceria aqui como sobra.")
                if st.button("🗑️ Apagar o que sobra" if len(r["sobram"]) == 1 else f"🗑️ Apagar os {len(r['sobram'])} que sobram", disabled=not certo,
                             key=f"ext_apagar_{chave}_{conta_id}"):
                    b.excluir_lancamentos([x["id"] for x in r["sobram"]])
                    st.rerun()
                st.dataframe(pd.DataFrame([{"Data": date.fromisoformat(str(x["data"])[:10]),
                                            "Descrição": x["descricao"], "Categoria": x["categoria"],
                                            "Valor": x["valor"] * (1 if x["tipo"] == "entrada" else -1)}
                                           for x in r["sobram"]]), hide_index=True, width="stretch", height=260,
                             column_config={"Data": st.column_config.DateColumn(format="DD/MM/YYYY"),
                                            "Valor": st.column_config.NumberColumn("Valor (R$)", format="localized")})
        else:
            st.info(f"**Nada sobrando** {periodo_txt}. Faltam {len(r['faltam'])} lançamento(s) do extrato no app.",
                    icon="🔎")
        if r["a_mao"]:
            st.caption(f"{len(r['a_mao'])} lançamento(s) feito(s) à mão nesses dias não estão no extrato "
                       "(dinheiro, por exemplo). Ficam como estão.")


def revisar_extratos(b, arquivos, pasta_extratos):
    lidos = ler_extratos(b, arquivos)
    if not lidos:
        return
    hash_arq = hashlib.sha1(b"".join(hashlib.sha1(c).digest() for _, c, _ in lidos)).hexdigest()[:12]
    for _, _, extrato in lidos:
        if extrato.titular and b.adicionar_nome_interno(extrato.titular):
            st.toast(f"{extrato.titular} marcado como titular: transferências para a própria conta não contam.")

    # ---- uma conta para cada banco/número que veio nos arquivos ----
    contas = b.listar_contas()
    nome_conta = {c["id"]: c["nome"] for c in contas}
    grupos = {}  # (banco, número) -> posições em lidos
    for n, (_, _, extrato) in enumerate(lidos):
        grupos.setdefault((extrato.banco, extrato.numero or ""), []).append(n)
    conta_de, nome_nova_de = {}, {}
    for (banco_g, numero), posicoes in grupos.items():
        extrato = lidos[posicoes[0]][2]
        sugerida = b.conta_do_extrato(extrato.banco, extrato.numero) or b.conta_com_os_mesmos(
            [t for n in posicoes for t in lidos[n][2].transacoes])
        opcoes = list(nome_conta) + [NOVA_CONTA]
        de_qual = f" · {banco_g} {numero}".rstrip() if len(grupos) > 1 else ""
        c_conta, c_nome = st.columns(2)
        sel = c_conta.selectbox(
            ("Conta deste extrato" if len(lidos) == 1 else "Conta destes extratos") + de_qual, opcoes,
            index=opcoes.index(sugerida) if sugerida in opcoes else len(opcoes) - 1,
            format_func=lambda c: "➕ Nova conta" if c == NOVA_CONTA else nome_conta[c],
            key=f"conta_{hash_arq}_{banco_g}_{numero}",
            help="Cada banco (ou cada conta) fica separado. Assim dá para ver os gastos por conta e o app "
                 "reconhece as transferências entre as suas próprias contas.")
        conta_de[(banco_g, numero)] = None if sel == NOVA_CONTA else sel
        if sel == NOVA_CONTA:
            nome_nova_de[(banco_g, numero)] = c_nome.text_input(
                "Nome da nova conta" + de_qual, value=b.nome_sugerido_conta(extrato.banco, extrato.numero),
                key=f"nconta_{hash_arq}_{banco_g}_{numero}", help="Ex.: Itaú Leo, Nubank, Conta salário")

    conferido = st.container()  # preenchido no fim: depois de importar, mostra o resultado já atualizado

    # ---- todos os lançamentos numa lista só ----
    itens_lidos = []  # dicts com t, chave, grupo, poupanca, ja
    ja_vistas, poupancas = set(), 0
    resumo = []
    for n, (nome, _, extrato) in enumerate(lidos):
        grupo = (extrato.banco, extrato.numero or "")
        conta_id = conta_de[grupo]
        legado = importador.chave_importacao(extrato.transacoes)
        chaves = importador.chave_importacao(extrato.transacoes, conta_id) if conta_id else legado
        ja = b.ja_importadas(chaves, legado, conta_id)
        outros_arquivos = [x["t"] for x in itens_lidos if x["grupo"] == grupo and (grupo, x["chave"]) in ja_vistas]
        exatas = {i for i, ch in enumerate(chaves) if ch in ja or (grupo, ch) in ja_vistas}
        ja = ja | {chaves[i] for i in b.ja_com_outro_nome(extrato.transacoes, conta_id, exatas, outros_arquivos)}
        if conta_id is not None and extrato.saldo is not None:  # reabrir um extrato importado atualiza o saldo
            b.preparar_conta(conta_id, extrato.numero, extrato.saldo,
                             extrato.saldo_data.isoformat() if extrato.saldo_data else None)
        poup = [extrato.eh_poupanca(t) for t in extrato.transacoes]
        poupancas += b.marcar_poupanca([c for i, ch in enumerate(chaves) if poup[i] and ch in ja
                                        for c in (ch, legado[i])]) or 0
        repetidas = 0
        for t, ch, eh in zip(extrato.transacoes, chaves, poup):
            repetida = (grupo, ch) in ja_vistas  # dois arquivos cobrindo os mesmos dias
            repetidas += repetida and ch not in ja
            ja_vistas.add((grupo, ch))
            itens_lidos.append({"t": t, "arquivo": n, "grupo": grupo, "chave": ch, "poupanca": eh, "ja": ch in ja or repetida})
        ano, mes = extrato.mes_referencia()
        resumo.append({"Arquivo": nome, "Banco": extrato.banco, "Mês": date(ano, mes, 1),
                       "Transações": len(extrato.transacoes), "Já importadas": len(ja),
                       "Repetidas em outro arquivo": repetidas})
    if poupancas:
        st.toast("Transferências para a poupança (conta /500) confirmadas como Poupança.")
    cats = b.listar_categorias()
    nome_cat = {c["id"]: c["nome"] for c in cats}
    id_cat = {(c["nome"], c["tipo"]): c["id"] for c in cats}

    if len(lidos) == 1:
        r = resumo[0]
        st.write(f"**{r['Banco']}** · referência {importador.MESES[r['Mês'].month - 1]}/{r['Mês'].year} · {r['Transações']} transações"
                 + (f" · {r['Já importadas']} já importada(s) antes" if r["Já importadas"] else ""))
    else:
        st.write(f"**{len(lidos)} extratos** · {len(itens_lidos)} transações")
        st.dataframe(pd.DataFrame(resumo), hide_index=True, width="stretch", column_config={"Mês": coluna_mes()})

    sugeridas = b.sugerir_categorias([(x["t"].descricao, x["t"].tipo) for x in itens_lidos])
    sugestoes = [importador.POUPANCA if x["poupanca"] else nome_cat.get(c) for x, c in zip(itens_lidos, sugeridas)]
    duvidas = [(i, x["t"].descricao, x["t"].valor, x["t"].tipo, x["t"].data,
                {"forma": importador.classificar_forma(x["t"].descricao)[0]})
               for i, x in enumerate(itens_lidos) if sugestoes[i] in INCERTAS and not x["ja"]]
    historico = []
    if duvidas:
        fats_h = b.listar_faturas()
        historico = dicas.agrupar_historico(b.listar_lancamentos(), b.itens_fatura([f["id"] for f in fats_h]))
        historico += [(x["t"].descricao, x["t"].data, x["t"].valor) for x in itens_lidos if not x["ja"]]
    respostas = perguntar_duvidas(duvidas, cats, hash_arq, historico)
    linhas = []
    for i, x in enumerate(itens_lidos):
        t = x["t"]
        forma, pessoa = importador.classificar_forma(t.descricao)
        if x["poupanca"]:
            pessoa = importador.POUPANCA
        linhas.append({
            "Importar": not x["ja"],
            "Data": t.data,
            "Descrição": t.descricao,
            "Valor": t.valor,
            "Categoria": respostas.get(i, sugestoes[i]),
            "Tipo de transação": forma,
            "Pessoa / empresa": pessoa or "",
            "Já importado": x["ja"],
        })
        if len(grupos) > 1:
            linhas[-1]["Banco"] = x["grupo"][0]
    df = pd.DataFrame(linhas)
    st.caption("Revise as categorias e, nos PIX, o nome da pessoa. "
               "Na próxima importação o app lembra das suas escolhas.")
    editado = revisar_lancamentos(df, f"rev_{hash_arq}", sorted({c["nome"] for c in cats}),
                                  repr(sorted(respostas.items())))
    selecionados = editado[editado["Importar"] & ~editado["Já importado"]]
    juntar = perguntar_manuais(b, itens_lidos, list(selecionados.index), conta_de, hash_arq)
    if not st.button(f"Importar {len(selecionados)} lançamento(s)", type="primary",
                     disabled=selecionados.empty):
        with conferido:
            quadro_extrato(b, lidos, conta_de, hash_arq)
        return
    else:
        itens, erros = {}, []
        for i, linha in selecionados.iterrows():
            tipo = "entrada" if linha["Valor"] > 0 else "saida"
            cid = id_cat.get((linha["Categoria"], tipo))
            if cid is None:
                erros.append(f'"{linha["Descrição"]}": a categoria {linha["Categoria"]} '
                             f'não é de {"entrada" if tipo == "entrada" else "saída"}.')
                continue
            itens[i] = {"data_": pd.Timestamp(linha["Data"]).date(), "descricao": linha["Descrição"],
                        "valor": abs(linha["Valor"]), "tipo": tipo, "categoria_id": cid,
                        "pessoa": (linha["Pessoa / empresa"] or "").strip() or None}
        if erros:
            st.error("Corrija antes de importar:\n\n" + "\n\n".join(erros))
            return
        criadas = {}
        for grupo, nome_nova in nome_nova_de.items():
            if nome_nova.strip() not in criadas:  # o mesmo nome nos dois = a mesma conta
                try:
                    criadas[nome_nova.strip()] = b.criar_conta(nome_nova, grupo[0], grupo[1] or None)
                except ValueError as e:
                    st.error(str(e))
                    return
            conta_de[grupo] = criadas[nome_nova.strip()]
        with carregando("Importando o extrato…"):
            # o que a pessoa trocou em relação à sugestão vale também para os lançamentos antigos iguais
            trocas = Counter()
            for i, it in itens.items():
                de = id_cat.get((sugestoes[i], it["tipo"]))
                if de and de != it["categoria_id"]:
                    trocas[(it["descricao"], it["tipo"], de, it["categoria_id"])] += 1
            # uma escolha por descrição (a mais usada): a exceção de uma linha só não leva os antigos
            por_descricao = {}
            for troca, _ in trocas.most_common():
                por_descricao.setdefault((importador.normalizar(troca[0]), troca[1]), troca)
            mudar_iguais(por_descricao.values())
            total, juntados, inicio, guardados = 0, 0, 0, []
            for n, (nome, conteudo, extrato) in enumerate(lidos):
                conta_id = conta_de[(extrato.banco, extrato.numero or "")]
                finais = importador.chave_importacao(extrato.transacoes, conta_id)
                do_arquivo = [{**itens[inicio + k], "chave": ch, "pos": inicio + k}
                              for k, ch in enumerate(finais) if inicio + k in itens]
                inicio += len(extrato.transacoes)
                for k, ch in enumerate(finais):
                    pos = inicio - len(finais) + k
                    if pos in juntar and pos in itens:  # já estava lançado à mão: não entra um segundo
                        it = itens[pos]
                        b.juntar_manual(juntar[pos], it["data_"], it["descricao"], ch, extrato.banco, conta_id)
                        juntados += 1
                total += b.importar([x for x in do_arquivo if x["pos"] not in juntar], origem=extrato.banco,
                                    conta_id=conta_id)
                b.preparar_conta(conta_id, extrato.numero, extrato.saldo,
                                 extrato.saldo_data.isoformat() if extrato.saldo_data else None)
                ano, mes = extrato.mes_referencia()
                destino = importador.arquivar(nome, conteudo, extrato.banco, ano, mes, pasta_extratos, chave_atual())
                guardados.append((ano, mes, destino.relative_to(perfis.PASTA_APP)))
        ano, mes, destino = max(guardados)
        definir_periodo(ano, mes)  # as outras páginas já abrem no mês importado
        quando = (f"de {importador.MESES[mes - 1].lower()}/{ano}. O arquivo ficou guardado em {destino}."
                  if len(lidos) == 1 else f"de {len(lidos)} extratos, guardados na pasta extratos por mês.")
        st.success(f"**{total} lançamento(s) importado(s)** {quando}"
                   + (f" {juntados} já estava(m) lançado(s) à mão e não entrou(aram) em dobro." if juntados else "")
                   + ("" if total or juntados else " Nada novo: esses lançamentos já estavam no app."), icon="✅")
        aviso_iguais("importado")
        for c in b.listar_contas():
            if c["id"] in conta_de.values() and b.conferir_saldo(c["id"]):
                st.markdown(f"**{digitado(c['nome'])}**")
                quadro_conferencia(b, c)
        soltos = sum(1 for l in b.listar_lancamentos() if l["categoria"] in INCERTAS)
        if soltos:
            st.page_link(PAGINAS["categorizar"], label=f"Categorizar os {soltos} que ficaram sem categoria", icon="🏷️")
        c1, c2, c3 = st.columns(3)
        c1.page_link(PAGINAS["resumo"], label="Ver o resumo do mês", icon="🏠")
        c2.page_link(PAGINAS["lancamentos"], label="Ver os lançamentos", icon="📒")
        c3.page_link(PAGINAS["painel"], label="Ver os gráficos", icon="📊")
        with conferido:
            quadro_extrato(b, lidos, conta_de, hash_arq)


def pagina_insights():
    b = banco()
    cabecalho("insights", "Avisos")
    quadro_contas_a_vencer(b)
    lancs = b.listar_lancamentos(conta_id=conta_filtro())
    fats = b.listar_faturas()
    if not lancs and not fats:
        vazio("Os avisos aparecem aqui", "Depois de importar alguns meses de extrato, o app mostra gastos "
              "acima do normal, contas que se repetem e onde dá para economizar.")
        return
    ano, mes = periodo()
    st.caption(f"**{MESES[mes - 1]} de {ano}** · troque o mês {onde_troca_o_mes()}"
               + (". Nos meses com fatura importada, o pagamento do cartão é trocado pelas compras de dentro "
                  "da fatura." if fats else ""))
    itens = b.itens_fatura([f["id"] for f in fats])
    gastos = insights.gastos_detalhados(lancs, [] if conta_filtro() else fats, itens)
    nome_mes = f"{MESES[mes - 1].lower()}/{ano}"
    hoje = date.today()

    abas = st.tabs(["🕵️ Para conferir", "🔁 Repetidos e poupança", *(["💳 Parcelas"] if fats else []),
                    "💡 Onde economizar"])
    # ---- para conferir: cobranças estranhas + categorias acima do normal, sem repetir ----
    estranhas = insights.cobrancas_estranhas(gastos, ano, mes)
    cats_ja = {a["categoria"] for a in estranhas}
    alertas = [a for a in insights.fora_do_normal(gastos, ano, mes) if a["categoria"] not in cats_ja]
    with abas[0]:
        with st.container(border=True):
            titulo_quadro("🕵️", "Para conferir",
                          "Cobrança repetida em poucos dias, conta bem acima do normal, assinatura nova e categoria que "
                          "passou a média dos 3 meses anteriores em pelo menos 30% e R$ 50.")
            if (ano, mes) == (hoje.year, hoje.month):
                st.caption("O mês ainda não acabou: os valores podem subir.")
            if not estranhas and not alertas:
                st.success(f"Nada fora do normal em {nome_mes}.", icon="✅")
            icone_tipo = {"dobro": "👯 Em dobro", "acima": "⚡ Acima do normal", "nova": "🆕 Assinatura nova"}
            for n, a in enumerate(estranhas[:8]):
                c1, c2 = st.columns([8, 1], vertical_alignment="center")
                c1.markdown(f"{icone_tipo[a['tipo']]} · **{digitado(a['nome'])}** · {brl(a['valor'])} · :gray[{a['texto']}]")
                if c2.button("Ver", key=f"estr_{n}", type="tertiary"):
                    ver_lancamentos(a["categoria"], ano, mes)
            for a in alertas[:6]:
                quanto = f"{a['pct']:+.0f}%" if a["pct"] is not None else "categoria nova"
                c1, c2 = st.columns([8, 1], vertical_alignment="center")
                c1.markdown(f"🚨 Categoria acima do normal · **{visual.rotulo(a['categoria'])}** · {brl(a['atual'])} · "
                            f":gray[média de {brl(a['media'])} nos {a['meses_base']} meses anteriores] · :red[{quanto}]")
                if c2.button("Ver", key=f"fora_{a['categoria']}", type="tertiary"):
                    ver_lancamentos(a["categoria"], ano, mes)

    with abas[1]:
        col1, col2 = st.columns(2, gap="medium")
        # ---- Gastos que se repetem ----
        with col1.container(border=True, height="stretch"):
            titulo_quadro("🔁", "Gastos que se repetem",
                          "Mesmo nome e valor parecido em pelo menos 3 dos últimos 6 meses. Parcelas ficam de fora.")
            fixos = insights.gastos_fixos(gastos, ano, mes)
            if not fixos:
                st.info("Ainda não encontrei cobranças que se repetem todo mês.")
            else:
                total = sum(f["valor_mes"] for f in fixos)
                st.metric("Por mês", brl(total), f"{brl(total * 12)} em um ano", delta_color="off", delta_arrow="off")
                juntos = {}  # mesmo nome (ex.: dois pedidos fixos do iFood) vira uma linha só
                for f in fixos:
                    if f["nome"] in juntos:
                        juntos[f["nome"]]["valor_mes"] += f["valor_mes"]
                    else:
                        juntos[f["nome"]] = dict(f)
                fixos = sorted(juntos.values(), key=lambda f: -f["valor_mes"])
                st.dataframe(em_reais(pd.DataFrame({
                    "Gasto": [f["nome"] for f in fixos],
                    "Por mês": [f["valor_mes"] for f in fixos],
                    "Categoria": [visual.rotulo(f["categoria"]) for f in fixos],
                }), ["Por mês"]), hide_index=True, width="stretch")

        # ---- Poupança ----
        with col2.container(border=True, height="stretch"):
            titulo_quadro("🐷", f"Poupança em {ano}", "Inclui \"Poupança\" e \"Provável poupança\".")
            p = insights.poupanca_do_ano(lancs, ano)
            if not p["guardado"]:
                st.info(f"Nenhuma transferência para a poupança encontrada em {ano}.")
            else:
                st.metric("Guardado no ano", brl(p["guardado"]),
                          f"{p['pct']:.1f}% das entradas".replace(".", ",") if p["pct"] is not None else None,
                          delta_color="off", delta_arrow="off")
                serie = pd.DataFrame({"mes": range(1, 13)})
                serie["rotulo"] = [MESES[m - 1][:3] for m in serie["mes"]]
                serie["valor"] = serie["mes"].map(lambda m: p["por_mes"].get(m, 0.0))
                serie["valor_txt"] = serie["valor"].map(lambda v: brl(v) if v else "nada guardado")
                g = alt.Chart(serie).mark_bar(color=COR_ENTRADA, cornerRadiusTopLeft=4, cornerRadiusTopRight=4).encode(
                    x=alt.X("rotulo:N", sort=list(serie["rotulo"]), title=None, axis=alt.Axis(labelAngle=0)),
                    y=alt.Y("valor:Q", title=None, axis=EIXO_REAIS),
                    tooltip=[alt.Tooltip("rotulo:N", title="Mês"), alt.Tooltip("valor_txt:N", title="Guardado")])
                st.altair_chart(g.properties(height=200), width="stretch")
                st.caption(f"Média de {brl(p['guardado'] / p['meses'])} nos {p['meses']} meses em que guardou.")

    if fats:
        with abas[2]:
            parcelas_futuras(fats, itens)
    with abas[-1]:
        secao_economia(gastos, ano, mes)


def parcelas_futuras(fats, itens):
    with st.container(border=True):
        titulo_quadro("💳", "Parcelas que ainda vêm", "Calculado a partir da fatura mais recente de cada cartão.")
        compras, por_mes = insights.parcelas_futuras(fats, itens)
        if not compras:
            st.info("Nenhuma parcela pendente nas faturas importadas.")
        else:
            st.metric("Já comprometido no cartão", brl(sum(c["restante"] for c in compras)))
            serie = pd.DataFrame({"rotulo": [f"{MESES[m - 1][:3]}/{str(a)[2:]}" for a, m in por_mes],
                                  "valor": list(por_mes.values())})
            serie["valor_txt"] = serie["valor"].map(brl)
            ordem = list(serie["rotulo"])
            g = alt.Chart(serie).encode(
                x=alt.X("rotulo:N", sort=ordem, title=None, axis=alt.Axis(labelAngle=0)),
                y=alt.Y("valor:Q", title=None, axis=EIXO_REAIS),
                tooltip=[alt.Tooltip("rotulo:N", title="Fatura"), alt.Tooltip("valor_txt:N", title="Parcelas")])
            st.altair_chart((g.mark_bar(color=COR_SAIDA, cornerRadiusTopLeft=4, cornerRadiusTopRight=4, size=36)
                             + g.mark_text(dy=-8, color=cor_texto()).encode(text="valor_txt:N")).properties(height=220),
                            width="stretch")
            st.dataframe(em_reais(pd.DataFrame({
                "Compra": [insights.nome_exibicao(c["descricao"]) for c in compras],
                "Parcela": [c["valor"] for c in compras],
                "Faltam": [c["faltam"] for c in compras],
                "Última": [date(c["ultima"][0], c["ultima"][1], 1) for c in compras],
                "Restante": [c["restante"] for c in compras],
            }), ["Parcela", "Restante"]), hide_index=True, width="stretch", column_config={"Última": coluna_mes()})


def secao_economia(gastos, ano, mes):
    with st.container(border=True):
        titulo_quadro("💰", "Onde dá para economizar")
        sugestoes, meta = insights.sugestoes_economia(gastos, ano, mes)
        if not sugestoes and not meta:
            st.info("Ainda não há dados suficientes para sugerir economias.")
            return
        if meta:
            st.success(f"**Meta simples:** seus gastos do dia a dia (fora contas fixas e parcelas) ficam em torno de "
                       f"{brl(meta['variaveis_mes'])} por mês. Cortando 10% deles, você guarda "
                       f"**{brl(meta['economia_mes'])} por mês**, ou **{brl(meta['economia_ano'])} em um ano**.")
        for sug in sugestoes:
            c_txt, c_val = st.columns([4, 1], vertical_alignment="center")
            c_txt.markdown(f"**{sug['titulo']}**  \n{sug['texto']}")
            c_val.markdown(f":green[**{brl(sug['economia_ano'])}**]  \n:gray[por ano]")
        st.caption("Calculado com os últimos 3 meses, comparados aos meses anteriores. Algumas sugestões se "
                   "sobrepõem (estacionamento também está em Transporte), então não some todas.")


def _limpar_caches():
    _banco.clear()
    _detectar_titular.clear()
    _detectar_poupanca.clear()


def ativar_criptografia(nome, senha):
    """Cria a senha do perfil e cifra o banco e os extratos. Guarda a chave na sessão."""
    p = perfis.Perfil(nome)
    chave, codigo = cofre.criar_cofre(p.pasta, senha)
    try:
        if not p.banco.exists():
            Banco(p.banco)  # perfil novo: cria o banco vazio para cifrar
        cofre.cifrar_perfil(p.pasta, p.banco, chave)
    except Exception:
        cofre.decifrar_perfil(p.pasta, p.banco, chave)  # desfaz o que já tinha sido cifrado
        raise
    perfis.definir_senha(nome, None)  # a senha simples antiga (se havia) dá lugar ao cofre
    _limpar_caches()
    st.session_state["chave"] = chave
    st.session_state["codigo_recuperacao"] = codigo
    backup.trancar_copias(perfis.PASTA_PERFIS, backup.ler_config()["pasta_backup"], nome, chave)


def trancar_sobras(nome):
    """Perfil que já tinha senha: cifra o que versões anteriores deixaram legível (planilhas e cópias do banco)."""
    p = perfis.Perfil(nome)
    try:
        cofre.trancar_sobras(p.pasta, p.banco, st.session_state["chave"])
    except (ValueError, OSError):  # arquivo aberto em outro programa: tenta de novo na próxima vez
        pass


def entrar(nome, senha):
    p = perfis.Perfil(nome)
    if cofre.tem_cofre(p.pasta):
        st.session_state["chave"] = cofre.abrir_com_senha(p.pasta, senha)
        trancar_sobras(nome)
    elif perfis.tem_senha(nome):  # senha da versão anterior: confere e já liga a criptografia
        if not perfis.conferir_senha(nome, senha):
            raise cofre.SenhaIncorreta("Senha incorreta.")
        ativar_criptografia(nome, senha)
    else:
        st.session_state.pop("chave", None)
    escolher_perfil(nome)


def pagina_perfis():
    st.title("Quem vai usar?")
    st.caption("Cada perfil tem seus próprios lançamentos, categorias e extratos, "
               "guardados em perfis/<nome>.")
    apagado = st.session_state.pop("perfil_apagado", None)
    if apagado is not None:
        st.success("Perfil apagado deste computador.")
        if apagado:
            st.warning("Não consegui tirar das cópias: " + ", ".join(apagado) + ". Apague esses arquivos à mão.")
    pedindo = st.session_state.get("pedindo_senha")
    if pedindo:
        st.subheader(f"🔒 {pedindo}")
        with st.form("entrar_com_senha"):
            senha = st.text_input("Senha", type="password")
            c1, c2 = st.columns(2)
            ok = c1.form_submit_button("Entrar", type="primary", width="stretch")
            voltar = c2.form_submit_button("Voltar", width="stretch")
        if voltar:
            del st.session_state["pedindo_senha"]
            st.rerun()
        if ok and perfis.espera_senha(pedindo):
            st.error(f"Muitas senhas erradas. Espere {perfis.espera_senha(pedindo)} segundos e tente de novo.")
        elif ok:
            try:
                entrar(pedindo, senha)
                perfis.anotar_tentativa(pedindo, True)
                del st.session_state["pedindo_senha"]
                st.rerun()
            except cofre.SenhaIncorreta:
                import time
                perfis.anotar_tentativa(pedindo, False)
                time.sleep(1)  # atrasa tentativas seguidas
                st.error("Senha incorreta.")
        if cofre.tem_cofre(perfis.Perfil(pedindo).pasta):
            with st.expander("Esqueci a senha"):
                with st.form("recuperar"):
                    codigo = st.text_input("Chave de recuperação", placeholder="XXXX-XXXX-XXXX-...")
                    nova = st.text_input("Nova senha", type="password")
                    conf = st.text_input("Repita a nova senha", type="password")
                    if st.form_submit_button("Criar nova senha e entrar", type="primary"):
                        try:
                            if len(nova) < perfis.SENHA_MINIMA:
                                raise ValueError(f"Use uma senha com pelo menos {perfis.SENHA_MINIMA} caracteres.")
                            if nova != conf:
                                raise ValueError("As duas senhas não são iguais.")
                            pasta = perfis.Perfil(pedindo).pasta
                            chave = cofre.abrir_com_recuperacao(pasta, codigo)
                            cofre.trocar_senha(pasta, chave, nova)
                            st.session_state["chave"] = chave
                            trancar_sobras(pedindo)
                            escolher_perfil(pedindo)
                            del st.session_state["pedindo_senha"]
                            st.rerun()
                        except (ValueError, cofre.SenhaIncorreta) as e:
                            st.error(str(e))
        return
    existentes = perfis.listar()
    if existentes:
        colunas = st.columns(4)
        for i, nome in enumerate(existentes):
            trancado = perfis.tem_senha(nome)
            if colunas[i % 4].button(f"{'🔒' if trancado else '👤'} {nome}", key=f"perfil_{nome}", width="stretch"):
                if trancado:
                    st.session_state["pedindo_senha"] = nome
                else:
                    entrar(nome, None)
                st.rerun()
    st.divider()
    with st.form("novo_perfil", clear_on_submit=True):
        c1, c2, c3 = st.columns([3, 2, 1], vertical_alignment="bottom")
        nome = c1.text_input("Novo perfil", placeholder="Ex.: Vó")
        senha = c2.text_input("Senha (opcional)", type="password")
        if c3.form_submit_button("Criar perfil", type="primary", width="stretch"):
            try:
                if senha and len(senha) < perfis.SENHA_MINIMA:
                    raise ValueError(f"Use uma senha com pelo menos {perfis.SENHA_MINIMA} caracteres.")
                novo = perfis.criar(nome)
                st.session_state.pop("chave", None)
                if senha:
                    ativar_criptografia(novo.nome, senha)
                escolher_perfil(novo.nome)
                st.rerun()
            except ValueError as e:
                st.error(str(e))
    botao_fechar_app("fechar_perfis")


def secao_senha(nome):
    """Na barra lateral: criar, trocar ou remover a senha (e a criptografia) do perfil aberto."""
    p = perfis.Perfil(nome)
    tem = perfis.tem_senha(nome)
    with st.expander("🔒 Senha do perfil" if tem else "🔓 Proteger com senha"):
        if tem:
            st.caption("Os dados e extratos deste perfil estão criptografados.")
        else:
            st.caption("Ao criar a senha, os dados e extratos deste perfil passam a ser criptografados.")
        with st.form("form_senha", clear_on_submit=True):
            atual = st.text_input("Senha atual", type="password") if tem else ""
            nova = st.text_input("Nova senha", type="password")
            conf = st.text_input("Repita a nova senha", type="password")
            salvar = st.form_submit_button("Trocar senha" if tem else "Criar senha", type="primary", width="stretch")
            remover = st.form_submit_button("Remover senha", width="stretch",
                                            help="Tira a senha e volta os arquivos ao normal.") if tem else False
        if not (salvar or remover):
            return
        try:
            chave = cofre.abrir_com_senha(p.pasta, atual) if tem else None
            if remover:
                with st.spinner("Removendo a criptografia..."):
                    fechados = cofre.decifrar_perfil(p.pasta, p.banco, chave)
                    if fechados:
                        st.toast(f"{len(fechados)} arquivo(s) de extrato são de uma senha antiga e continuam trancados. "
                                 "Os lançamentos não mudam.", icon="🔒", duration="long")
                    perfis.definir_senha(nome, None)
                    _limpar_caches()
                    st.session_state.pop("chave", None)
                st.rerun()
            if len(nova) < perfis.SENHA_MINIMA:
                raise ValueError(f"Use uma senha com pelo menos {perfis.SENHA_MINIMA} caracteres.")
            if nova != conf:
                raise ValueError("As duas senhas novas não são iguais.")
            if tem:
                cofre.trocar_senha(p.pasta, chave, nova)
                st.success("Senha trocada.")
            else:
                with st.spinner("Criptografando os dados e extratos..."):
                    ativar_criptografia(nome, nova)
                st.rerun()
        except cofre.SenhaIncorreta:
            st.error("A senha atual não confere.")
        except ValueError as e:
            st.error(str(e))


@st.cache_resource(ttl=3600, show_spinner=False)
def _backup_automatico():
    """Roda no máximo uma vez por hora; só cria o zip se o último tiver mais de 24 h."""
    try:
        return {"ok": True, "arquivo": backup.backup_se_preciso(perfis.PASTA_PERFIS)}
    except Exception as e:
        return {"ok": False, "erro": str(e)}


@st.cache_resource
def _auto_sinc(caminho, perfil):
    return google_drive.Automatico(_banco(caminho, chave_atual()), perfil)


def auto_sinc():
    """A sincronização automática do perfil aberto (usa o mesmo banco que as telas)."""
    auto = _auto_sinc(str(perfil_atual().banco), st.session_state["perfil"])
    auto.banco = banco()
    return auto


def sincronizar_ao_abrir():
    """Uma vez por sessão traz o que mudou no outro aparelho, antes de mostrar os números."""
    auto = auto_sinc()
    if not auto.ligado():
        return
    auto.iniciar()
    marca = f"sinc_aberto_{st.session_state['perfil']}"
    if not st.session_state.get(marca):
        st.session_state[marca] = True
        with st.spinner("Sincronizando com o Google Drive..."):
            auto.agora()


def situacao_sinc():
    """Linha na barra lateral: quando sincronizou, ou o que impediu."""
    auto = auto_sinc()
    if not auto.ligado():
        return
    if auto.novidade:
        auto.novidade = False
        st.toast("Chegaram novidades do outro aparelho.", icon="🔄")
    if auto.erro:
        st.page_link(PAGINAS["sincronizar"], label="Sincronização parada: ver", icon="⚠️")
    elif auto.quando:
        st.caption(f"🔄 Sincronizado às {auto.quando:%H:%M}")


def _ligar_sinc(token, senha, arquivo):
    b, auto = banco(), auto_sinc()
    b.definir_config("sinc_arquivo", arquivo)
    b.definir_config("sinc_senha", senha)
    b.definir_config("sinc_google", token)
    auto.iniciar()
    with st.spinner("Sincronizando..."):
        auto.agora()


def secao_desfazer_sinc():
    b = banco()
    quando = sincronia.quando_desfazer(b)
    if not quando:
        return
    with st.expander("↩️ Desfazer a última sincronização"):
        st.write(f"Volta este computador a como estava em **{quando:%d/%m às %H:%M}**, antes de receber as "
                 "mudanças. O que você mudou aqui depois disso se perde. A sincronização fica desligada; "
                 "quando ligar de novo, os dois lados são somados e nada é apagado.")
        certeza = st.checkbox("Entendi, quero voltar", key="sinc_desfazer_ok")
        if st.button("Desfazer", disabled=not certeza):
            google_drive.parar_todos()
            _auto_sinc.clear()
            sincronia.desfazer(b)
            _limpar_caches()
            banco().definir_config("sinc_google", "")
            st.session_state["sinc_desfeito"] = True
            st.rerun()


def pagina_sincronizar():
    b = banco()
    auto = auto_sinc()
    cabecalho("sincronizar", "Sincronizar com o celular")
    st.caption("Entre com o Google uma vez. Depois o computador e o celular se atualizam sozinhos, ao abrir e "
               "depois de cada mudança. Os dados vão num arquivo trancado com a sua senha, numa pasta "
               "\"Minhas Finanças\" do seu Drive, e o app não enxerga os seus outros arquivos.")
    if st.session_state.pop("sinc_desfeito", False):
        st.success("Pronto: voltou a como estava antes. A sincronização está desligada.", icon="✅")
    escolha = st.session_state.get("sinc_escolha")
    if escolha:
        token, senha, outros = escolha
        meu = sincronia.nome_arquivo(st.session_state["perfil"])
        curto = lambda n: "Nenhum: começar um novo" if n == meu else \
            f"Juntar com o perfil \"{n.split(' - ', 1)[-1].removesuffix('.mfsync')}\""
        nome = st.radio("Quais dados do Drive são os seus?", [*outros, meu], format_func=curto)
        if st.button("Continuar", type="primary"):
            _ligar_sinc(token, senha, nome)
            del st.session_state["sinc_escolha"]
            st.rerun()
        return
    if not auto.ligado():
        with st.form("sinc_entrar"):
            senha = st.text_input("Crie uma senha para o arquivo (a mesma no celular)", type="password",
                                  value=b.obter_config("sinc_senha", ""), help="Pelo menos 6 caracteres.")
            ir = st.form_submit_button("Entrar com o Google", type="primary")
        if ir:
            if len(senha) < 6:
                st.error("Use uma senha com pelo menos 6 caracteres.")
                return
            try:
                with st.spinner("Conclua o login na aba do navegador que abriu..."):
                    token = google_drive.entrar()
                    nomes = google_drive.Drive(token).arquivos()
            except (ValueError, OSError) as e:
                st.error(str(e))
                return
            meu = sincronia.nome_arquivo(st.session_state["perfil"])
            if nomes and meu not in nomes:
                st.session_state["sinc_escolha"] = (token, senha, nomes)
            else:
                _ligar_sinc(token, senha, meu)
            st.rerun()
        secao_desfazer_sinc()
        return
    if auto.erro:
        st.error(auto.erro)
    elif auto.quando:
        st.success(f"Ligado. Última sincronização em {auto.quando:%d/%m às %H:%M}.", icon="✅")
    else:
        st.info("Ligado. A primeira sincronização já vai acontecer.")
    c1, c2 = st.columns(2)
    if c1.button("🔄 Sincronizar agora", width="stretch"):
        with st.spinner("Sincronizando..."):
            auto.agora()
        st.rerun()
    if c2.button("Desligar neste computador", width="stretch"):
        b.definir_config("sinc_google", "")
        st.rerun()
    secao_desfazer_sinc()
    with st.expander("Trocar a senha digitada"):
        with st.form("sinc_senha_nova"):
            senha = st.text_input("Senha do arquivo", type="password", help="A mesma que abre o arquivo no celular.")
            if st.form_submit_button("Salvar") and len(senha) >= 6:
                b.definir_config("sinc_senha", senha)
                auto.agora()
                st.rerun()


def pagina_categorizar():
    b = banco()
    cabecalho("categorizar", "Categorizar pendentes")
    com_pix = st.toggle("Incluir os que estão só como PIX", key="pend_pix")
    grupos = b.pendentes(com_pix)
    feitos = st.session_state.setdefault("pend_feitos", [])
    pulados = st.session_state.setdefault("pend_pulados", [])
    if feitos:
        nome, onde, _ = feitos[-1]
        c1, c2 = st.columns([4, 1], vertical_alignment="center")
        c1.success(f"{digitado(nome)} foi para {visual.rotulo(onde)}.", icon="✅")
        if c2.button("↩️ Desfazer", width="stretch"):
            b.desfazer_pendente(feitos.pop()[2])
            _limpar_caches()
            st.rerun()
    if not grupos:
        vazio("Tudo categorizado 🎉", "Nenhum lançamento está sem categoria.")
        return
    fila = sorted(grupos, key=lambda g: pulados.index((g["tipo"], g["chave"])) + 1
                  if (g["tipo"], g["chave"]) in pulados else 0)
    g = fila[0]
    falta = sum(x["vezes"] for x in grupos)
    lancamentos = b.listar_lancamentos()
    total = len(lancamentos) + len(b.itens_fatura([f["id"] for f in b.listar_faturas()]))
    st.progress(max(0.0, min(1.0, 1 - falta / total)) if total else 1.0,
                text=f"{'Falta' if falta == 1 else 'Faltam'} {falta} lançamento{'' if falta == 1 else 's'} em "
                     f"{len(grupos)} grupo{'' if len(grupos) == 1 else 's'}")

    # frequência: só para saídas do extrato (compra de fatura não guarda essa marca)
    # num grupo, a marca é compra por compra: a do mês e a fora da rotina são da mesma loja
    ids = [i for t, i in g["linhas"] if t == "lancamentos"]
    chave_freq = f"pend_freq_{g['chave']}"
    marcas = {}

    def guardar(categoria_id, nome_cat):
        fixa = FREQUENCIAS.get(st.session_state.get(chave_freq)) if len(g["linhas"]) == 1 and ids else marcas
        st.session_state.pop(chave_freq, None)
        feitos.append((g["nome"], nome_cat, b.categorizar_pendente(g, categoria_id, fixa)))
        del feitos[:-20]
        _limpar_caches()

    opcoes = sorted((c for c in b.listar_categorias(g["tipo"]) if c["nome"] not in (*INCERTAS, "PIX")),
                    key=lambda c: c["nome"])
    with st.container(border=True):
        st.subheader(g["nome"].replace("$", "\\$"))
        vezes = f"{g['vezes']} vezes" if g["vezes"] > 1 else "1 vez"
        st.markdown(f"**{vezes}** · {brl(g['total'])} · {'entrada' if g['tipo'] == 'entrada' else 'saída'}"
                    f" · última em {date.fromisoformat(g['ultima']):%d/%m/%Y}".replace("$", "\\$"))
        st.caption(" · ".join(g["exemplos"]).replace("$", "\\$"))
        palpite = g["palpite"] or dicas.pistas(g["descricao"], g["total"] / g["vezes"], None,
                                               {c["nome"] for c in opcoes})[0]
        sugerida = next((c for c in opcoes if c["nome"] == palpite), None)
        ajuda_freq = AJUDA_FREQ_ENTRADA if g["tipo"] == "entrada" else AJUDA_FREQ
        coluna_freq = ROTULO_FREQ[g["tipo"]]
        if ids and len(g["linhas"]) == 1:
            st.radio(f"**{coluna_freq}:**", list(FREQUENCIAS), horizontal=True, key=chave_freq, help=ajuda_freq)
        elif ids:
            with st.expander("Alguma dessas compras foge da rotina?" if g["tipo"] == "saida" else
                             "Alguma dessas entradas é diferente das outras?"):
                todas = st.radio("Marcar todas como", list(FREQUENCIAS), horizontal=True, key=chave_freq,
                                 help=ajuda_freq)
                st.caption("Depois mude na lista só as que forem diferentes. A categoria escolhida abaixo vale "
                           "para todas.")
                escolhidos = set(ids)
                compras = sorted((l for l in lancamentos if l["id"] in escolhidos), key=lambda l: l["data"],
                                 reverse=True)
                tabela = pd.DataFrame({"Data": [l["data"] for l in compras],
                                       "Valor": [brl(l["valor"]) for l in compras],
                                       coluna_freq: [todas] * len(compras)})
                editada = st.data_editor(
                    # a chave leva a escolha de "todas": trocar ali recomeça a lista com o valor novo
                    tabela, hide_index=True, width="stretch", key=f"{chave_freq}_compras_{todas}",
                    disabled=["Data", "Valor"],
                    column_config={"Data": st.column_config.DateColumn(format="DD/MM/YYYY"),
                                   coluna_freq: st.column_config.SelectboxColumn(options=list(FREQUENCIAS), required=True)})
                for l, escolha in zip(compras, editada[coluna_freq]):
                    if FREQUENCIAS.get(escolha) is not None:
                        marcas[l["id"]] = FREQUENCIAS[escolha]
        if sugerida:
            st.button(f"Sim, é {visual.rotulo(sugerida['nome'])}", type="primary", key="pend_sugerida",
                      on_click=guardar, args=(sugerida["id"], sugerida["nome"]))
        st.write("**Em qual categoria entra?**")
        colunas = st.columns(2 if e_celular() else 4)
        for n, c in enumerate(opcoes):
            colunas[n % len(colunas)].button(visual.rotulo(c["nome"]), key=f"pend_{c['id']}", width="stretch",
                                             on_click=guardar, args=(c["id"], c["nome"]))
        c1, c2 = st.columns([1, 1])
        with c1:
            botao_criar_categoria("pend", g["tipo"], lambda cid, nome, _: guardar(cid, nome), width="stretch")
        if c2.button("⏭️ Pular este", width="stretch"):
            marca = (g["tipo"], g["chave"])
            if marca in pulados:
                pulados.remove(marca)
            pulados.append(marca)
            st.rerun()


def aviso_copias_legiveis(cfg):
    """Perfil com senha cujas cópias antigas, de antes dela, ainda dá para ler: um botão cifra todas."""
    nome, pasta = st.session_state["perfil"], cfg["pasta_backup"]
    if not chave_atual():
        return
    if st.session_state.pop("copias_trancadas", None):
        st.success("Cópias antigas protegidas com a sua senha.")
    abertas = backup.copias_legiveis(perfis.PASTA_PERFIS, pasta, nome)
    if not abertas:
        return
    with st.container(border=True):
        st.warning(f"{len(abertas)} cópia(s) de antes da senha ainda têm os dados de **{digitado(nome)}** legíveis. "
                   "Proteger não apaga nenhuma: elas passam a pedir a senha deste perfil.")
        if st.button("🔒 Proteger as cópias antigas", type="primary"):
            with st.spinner("Criptografando as cópias antigas..."):
                feitas = backup.trancar_copias(perfis.PASTA_PERFIS, pasta, nome, chave_atual())
            if feitas == len(abertas):
                st.session_state["copias_trancadas"] = True
                st.rerun()
            st.error("Não consegui proteger: " + ", ".join(
                f"`{a.name}`" for a in backup.copias_legiveis(perfis.PASTA_PERFIS, pasta, nome))
                + ". Feche o arquivo se estiver aberto e tente de novo, ou apague essas cópias.")


def pagina_backup():
    cabecalho("backup", "Backup e atualizações")
    cfg = backup.ler_config()
    auto = _backup_automatico()
    if not auto["ok"]:
        st.error(f"O último backup automático falhou: {auto['erro']}")
    st.caption("Todo dia, ao abrir o app, é feita uma cópia de todos os perfis (dados, extratos e faturas) "
               "num arquivo .zip. Os perfis com senha vão criptografados também no backup.")
    lista = backup.listar(cfg["pasta_backup"])
    c1, c2, c3 = st.columns(3)
    u = backup.ultimo(cfg["pasta_backup"])
    c1.metric("Último backup", f"{u:%d/%m/%Y %H:%M}" if u else "nenhum")
    c2.metric("Backups guardados", len(lista))
    c3.metric("Guarda os últimos", cfg["manter"])
    st.markdown(f"Pasta: `{cfg['pasta_backup']}`")
    if st.button("💾 Fazer backup agora", type="primary"):
        with st.spinner("Fazendo backup..."):
            z = backup.fazer_backup(perfis.PASTA_PERFIS, cfg["pasta_backup"], cfg["manter"])
        st.success(f"Backup criado: {z.name}")
        st.rerun()

    sem_senha = [n for n in perfis.listar() if not perfis.tem_senha(n)]
    if sem_senha:
        st.info("Perfis sem senha (" + ", ".join(sem_senha) + ") ficam legíveis dentro do backup. "
                "Se for guardar os backups no OneDrive, Google Drive ou pen drive, crie uma senha para eles antes.")

    aviso_copias_legiveis(cfg)

    with st.expander("⚙️ Onde e quantos guardar"):
        with st.form("cfg_backup"):
            pasta = st.text_input("Pasta dos backups", value=cfg["pasta_backup"],
                                  help="Uma pasta do OneDrive ou um pen drive protege também contra defeito no PC.")
            manter = st.number_input("Quantos backups guardar", min_value=1, max_value=365, value=int(cfg["manter"]))
            if st.form_submit_button("Salvar"):
                try:
                    Path(pasta).mkdir(parents=True, exist_ok=True)
                    cfg.update(pasta_backup=pasta, manter=int(manter))
                    backup.salvar_config(cfg)
                    st.success("Configuração salva.")
                except Exception as e:
                    st.error(f"Não consegui usar essa pasta: {e}")

    secao_levar_celular()
    secao_atualizacoes()
    secao_apagar_dados(cfg)

    if lista:
        with st.expander("♻️ Restaurar um backup"):
            st.warning("Restaurar troca **todos os perfis** pelo conteúdo do backup escolhido. "
                       "Os dados atuais não são apagados: ficam guardados numa pasta "
                       "\"perfis-antes-da-restauracao\" ao lado do app.")
            escolha = st.selectbox("Backup", lista, format_func=lambda a: f"{a.name}  ({a.stat().st_size / 1024:.0f} KB)")
            certeza = st.checkbox("Entendi, quero restaurar este backup")
            if st.button("Restaurar", disabled=not certeza):
                google_drive.parar_todos()
                _auto_sinc.clear()
                try:
                    guardada = backup.restaurar(escolha, perfis.PASTA_PERFIS)
                except (ValueError, OSError) as e:
                    st.error(f"Não consegui restaurar. {e} Seus dados não foram alterados.")
                    st.stop()
                _limpar_caches()
                for k in ("perfil", "chave", "codigo_recuperacao"):
                    st.session_state.pop(k, None)
                st.query_params.clear()
                st.success(f"Backup restaurado. Os dados anteriores ficaram em {guardada.name}.")
                st.rerun()


def secao_apagar_dados(cfg):
    """Apaga o perfil aberto deste computador, com duas confirmações."""
    nome = st.session_state["perfil"]
    with st.expander("🗑️ Apagar meus dados"):
        st.warning(f"Apaga o perfil **{digitado(nome)}** deste computador: lançamentos, faturas, extratos, metas e "
                   "senha. **Não dá para desfazer.** Não apaga o arquivo de sincronização que estiver no seu Google "
                   "Drive, o que foi levado para o celular nem cópias que você salvou em outro lugar.")
        copias = st.checkbox("Apagar também das cópias de backup deste computador", value=True, key="apagar_copias")
        digitou = st.text_input(f"Para confirmar, escreva o nome do perfil: {nome}", key="apagar_nome")
        if st.button("Apagar de vez", type="primary", disabled=digitou.strip() != nome, key="apagar_ok"):
            google_drive.parar_todos()
            _auto_sinc.clear()
            _limpar_caches()
            faltaram = backup.tirar_das_copias(perfis.PASTA_PERFIS, cfg["pasta_backup"], nome) if copias else []
            try:
                perfis.apagar(nome)
            except OSError as e:
                st.error(f"Não consegui apagar tudo: {e}. Feche o que estiver usando os arquivos e tente de novo.")
                st.stop()
            for k in ("perfil", "chave", "codigo_recuperacao"):
                st.session_state.pop(k, None)
            st.session_state["perfil_apagado"] = [a.name for a in faltaram]
            st.query_params.clear()
            st.rerun()


def secao_levar_celular():
    """Gera o arquivo criptografado que o app do celular restaura."""
    import levar_celular

    st.subheader("📱 Levar para o celular")
    st.caption("Gera um arquivo com os dados deste perfil (lançamentos, contas, faturas, orçamento, metas, "
               "regras) trancado com uma senha sua. No celular: **Mais › Cópia de segurança › Restaurar** "
               "e escolha o arquivo. Restaurar troca tudo o que já estava no celular.")
    with st.form("levar_celular"):
        c1, c2 = st.columns(2)
        senha = c1.text_input("Senha para o arquivo", type="password", help="Pelo menos 6 caracteres. "
                              "O celular vai pedir esta senha para abrir o arquivo.")
        senha2 = c2.text_input("Repita a senha", type="password")
        gerar = st.form_submit_button("Gerar arquivo")
    if gerar:
        if senha != senha2:
            st.error("As duas senhas não são iguais.")
        else:
            try:
                with st.spinner("Criptografando..."), banco()._conexao() as con:
                    st.session_state[f"arquivo_celular_{st.session_state.get('perfil')}"] = levar_celular.gerar(con, senha)
            except ValueError as e:
                st.error(str(e))
    arquivo = st.session_state.get(f"arquivo_celular_{st.session_state.get('perfil')}")
    if arquivo:
        st.download_button("⬇️ Baixar arquivo para o celular", arquivo, type="primary",
                           file_name=f"minhas-financas-{date.today():%Y-%m-%d}.mfbk",
                           mime="application/octet-stream")
        st.caption("Passe o arquivo para o celular por cabo USB ou pelo seu Google Drive. Ele está "
                   "criptografado, mas não mande por WhatsApp nem e-mail.")


def secao_atualizacoes():
    st.subheader("🔄 Atualizações")
    cfg = atualizar.ler_config()
    st.caption(f"Versão instalada: **{atualizar.versao_local()}**. Ao abrir, o app procura uma versão nova no "
               f"GitHub ({cfg['repo']}) e se atualiza sozinho. Seus perfis, dados e regras pessoais nunca "
               "são enviados nem alterados pela atualização.")
    c1, c2 = st.columns(2)
    if c1.button("Procurar atualização agora"):
        with st.spinner("Consultando o GitHub..."):
            situacao, msg = atualizar.atualizar(forcar=True)
        if situacao == "atualizado":
            st.success(msg + " Feche o app (botão ⏻ na barra lateral) e abra de novo pelo atalho para usar a versão nova.")
        elif situacao == "em_dia":
            st.info(msg)
        else:
            st.error(msg)


def aviso_recuperacao():
    codigo = st.session_state.get("codigo_recuperacao")
    if not codigo:
        return
    with st.container(border=True):
        st.warning("**Anote sua chave de recuperação agora.** Ela é a única forma de abrir este perfil se "
                   "você esquecer a senha, e não será mostrada de novo. Guarde num papel ou no celular.")
        st.code(codigo, language=None)
        if st.button("Já anotei a chave", type="primary"):
            del st.session_state["codigo_recuperacao"]
            st.rerun()


def e_o_proprio_pc():
    return celular.e_local(st.context.ip_address, dict(st.context.headers))


def porta_celular():
    """Quem entra pela rede de casa (celular) precisa do código de acesso. O próprio PC entra direto."""
    if e_o_proprio_pc() or st.session_state.get("celular_ok"):
        return
    cfg = backup.ler_config()
    if not celular.ligado(cfg) or not celular.tem_codigo(cfg):
        st.error("O acesso pelo celular está desligado. Ligue em **Ajustes › Celular**, no computador.", icon="📵")
        st.stop()
    if celular.token_valido(cfg, st.query_params.get("t")):
        st.session_state["celular_ok"] = True
        st.session_state["celular_token"] = st.query_params.get("t")
        return
    ip = st.context.ip_address
    _, meio, _ = st.columns([1, 3, 1])
    with meio:
        st.title("💰 Minhas Finanças")
        st.write("Digite o **código de acesso pelo celular** (o que foi criado em Ajustes › Celular, no computador).")
        espera = celular.bloqueado(ip)
        if espera:
            st.error(f"Muitas tentativas erradas. Tente de novo em {espera // 60 + 1} minuto(s).")
            st.stop()
        with st.form("codigo_celular"):
            codigo = st.text_input("Código de acesso", type="password")
            if st.form_submit_button("Entrar", type="primary", width="stretch"):
                cfg = backup.ler_config()
                if celular.confere_codigo(cfg, codigo, ip):
                    token = celular.novo_token(cfg)
                    backup.salvar_config(cfg)
                    st.session_state["celular_ok"] = True
                    st.session_state["celular_token"] = token
                    st.session_state["celular_dica"] = True
                    st.query_params["t"] = token
                    st.rerun()
                st.error("Código errado.")
    st.stop()


def dica_tela_inicial():
    if st.session_state.pop("celular_dica", False):
        st.toast("Para não digitar o código de novo: no menu do navegador, toque em **Adicionar à tela inicial**.",
                 icon="📱", duration="long")


def pagina_celular():
    cabecalho("celular", "Celular")
    cfg = backup.ler_config()
    if not e_o_proprio_pc():
        st.info("Estas opções só podem ser mudadas no próprio computador.", icon="💻")
        return
    rodando_na_rede = st.get_option("server.address") in ("0.0.0.0", "::")
    if not celular.tem_codigo(cfg):
        st.subheader("1. Crie um código de acesso")
        st.write("Quem abrir o app pelo celular vai precisar dele. Use pelo menos "
                 f"{celular.MIN_CODIGO} letras ou números. Os perfis com senha continuam pedindo a senha também.")
    with st.expander("🔑 Trocar o código de acesso" if celular.tem_codigo(cfg) else "🔑 Criar o código de acesso",
                     expanded=not celular.tem_codigo(cfg)):
        with st.form("novo_codigo"):
            c1 = st.text_input("Código", type="password")
            c2 = st.text_input("Repita o código", type="password")
            if st.form_submit_button("Salvar código", type="primary"):
                if c1 != c2:
                    st.error("Os dois códigos não são iguais.")
                else:
                    try:
                        backup.salvar_config(celular.definir_codigo(cfg, c1))
                        st.toast("Código salvo.", icon="✅")
                        st.rerun()
                    except ValueError as e:
                        st.error(str(e))
    if not celular.tem_codigo(cfg):
        return

    st.caption("⚠️ Ligue só na rede da sua casa. A conexão com o celular não é criptografada: em Wi-Fi de hotel, "
               "trabalho ou lugar público, outra pessoa na mesma rede poderia ler o que passa.")
    ligado = st.toggle("Permitir abrir pelo celular (Wi-Fi de casa)", value=celular.ligado(cfg))
    if ligado != celular.ligado(cfg):
        cfg["celular_ligado"] = ligado
        backup.salvar_config(cfg)
        st.rerun()
    if ligado != rodando_na_rede:
        st.warning("**Falta reiniciar o app** para valer. " + (
            "Depois de reiniciar, o Windows pode perguntar se o Python pode usar a rede: marque **Redes "
            "privadas** e clique em **Permitir acesso**." if ligado else ""), icon="🔁")
        if st.button("🔁 Reiniciar o app agora", type="primary"):
            reiniciar_app()
        return
    if not ligado:
        return

    url = celular.endereco()
    if not url:
        st.error("Não achei o endereço deste computador na rede. Ele está conectado ao Wi-Fi ou ao cabo?")
        return
    c1, c2 = st.columns([1, 2])
    with c1:
        st.image(celular.qr_svg(url), width=220)
    with c2:
        st.markdown(f"**No celular, conectado ao mesmo Wi-Fi:**\n\n"
                    f"1. Abra a câmera e aponte para o QR code (ou digite `{url}` no navegador).\n"
                    "2. Digite o código de acesso.\n"
                    "3. No menu do navegador, toque em **Adicionar à tela inicial**: vira um ícone e abre sem "
                    "pedir o código de novo.")
        st.caption("Não abriu? Confira se o celular está no mesmo Wi-Fi e se, no Windows, essa rede está como "
                   "**Privada** (Configurações › Rede e Internet › Wi-Fi › nome da rede). Se ao reiniciar o "
                   "Windows perguntou sobre o firewall e você negou, refaça em Firewall do Windows › Permitir um "
                   "aplicativo › Python.")
    n = len(cfg.get("celular_tokens", []))
    st.divider()
    st.write(f"**Celulares conectados:** {n}")
    if n and st.button("Desconectar todos os celulares",
                       help="Eles vão precisar digitar o código de novo. Use se perder um celular."):
        backup.salvar_config(celular.desconectar_todos(cfg))
        st.rerun()


def _pedir_fechar():
    st.session_state["fechando"] = True


def botao_fechar_app(chave):
    """Botão à vista para desligar o app (só no próprio PC: o celular não desliga o computador)."""
    if e_o_proprio_pc():
        st.button("⏻ Fechar o app", width="stretch", key=chave, on_click=_pedir_fechar,
                  help="Desliga o app de vez (ele roda escondido em segundo plano). Tudo já fica salvo a cada "
                       "mudança. Se você só fechar a aba, ele se desliga sozinho alguns minutos depois.")


def tela_despedida():
    """Troca a página inteira por uma despedida e desliga o app (sem o aviso de conexão perdida)."""
    st.markdown("## ✅ O Minhas Finanças foi fechado\nEstá tudo salvo. Pode fechar esta aba do navegador.")
    # a despedida vira uma página própria (blob), para a página do app parar de tentar se reconectar
    # (sem "<" dentro do script: o filtro de segurança do Streamlit apagaria o script)
    pagina = json.dumps(encerrar.DESPEDIDA).replace("<", "\\u003c").replace(">", "\\u003e")
    st.html("<script>const b = new Blob([" + pagina + "], {type: 'text/html'});"
            " window.location.replace(URL.createObjectURL(b));</script>", unsafe_allow_javascript=True)
    encerrar.desligar(4.0)
    st.stop()


def reiniciar_app():
    import os
    import subprocess
    import threading
    if os.name != "nt":
        st.info("Feche o app e abra de novo pelo atalho.")
        return
    pasta = str(perfis.PASTA_APP)
    subprocess.Popen('cmd /c timeout /t 3 /nobreak >nul & wscript "' + pasta + '\\abrir.vbs"', cwd=pasta,
                     creationflags=0x00000008 | 0x08000000)  # DETACHED_PROCESS | CREATE_NO_WINDOW
    st.success("Reiniciando... esta página volta sozinha em alguns segundos (se não voltar, abra pelo atalho).")
    threading.Timer(1.0, lambda: os._exit(0)).start()
    st.stop()


if st.session_state.get("fechando") and e_o_proprio_pc():
    tela_despedida()
if os.name == "nt" or os.environ.get("MF_FECHAR_SOZINHO"):
    # sem nenhuma aba aberta por alguns minutos (e sem acesso pelo celular), o app se desliga sozinho
    encerrar.vigiar(lambda: celular.ligado(backup.ler_config()))
_migrar_dados_antigos()
porta_celular()
_backup_automatico()
_perfil_link = st.query_params.get("perfil")
if "perfil" not in st.session_state and _perfil_link in perfis.listar():
    if perfis.tem_senha(_perfil_link):  # perfil com senha nunca abre só pelo endereço
        st.session_state["pedindo_senha"] = _perfil_link
        st.query_params.clear()
    else:
        st.session_state["perfil"] = _perfil_link

if "perfil" not in st.session_state:
    # os endereços das outras páginas também existem aqui: atualizar (F5) pede o perfil e volta para a mesma tela
    caminhos = ["perfis", *(k for _, paginas in SECOES for k in paginas)]
    st.navigation([st.Page(pagina_perfis, title="Perfis", icon="👤", url_path=k) for k in caminhos],
                  position="hidden").run()
    st.stop()

def _avisos_menu():
    """Textos curtos para o menu: orçamento estourado e lançamentos em Outras no mês escolhido."""
    b = banco()
    ano, mes = periodo()
    lancs = b.listar_lancamentos(ano, mes)
    n_outras = sum(1 for l in lancs if l["categoria"] in INCERTAS)
    estouro = False
    orc = orcamento.do_mes(b, f"{ano}-{mes:02d}")
    if orc:
        nomes = {c["id"]: c["nome"] for c in b.listar_categorias("saida")}
        gasto = {}
        for l in b.lancamentos_com_faturas(ano, mes):  # como a tela Orçamento: conta as compras do cartão
            if l["tipo"] == "saida" and not l["interna"]:
                gasto[l["categoria"]] = gasto.get(l["categoria"], 0) + l["valor"]
        estouro = any(gasto.get(nomes.get(cid), 0) > v for cid, v in orc.items())
    return n_outras, estouro


sincronizar_ao_abrir()
if _nova := st.session_state.pop("_apos_categoria", None):
    _nova[0](*_nova[1:])
    _limpar_caches()
_n_outras, _estouro = _avisos_menu()
contas_pagar.marcar_pelo_extrato(banco(), date.today())  # o que o extrato mostra sem dúvida já fica pago
_atrasadas = any(o["situacao"] == "atrasada" for o in contas_pagar.avisos(banco(), date.today()))
visual.definir_escolhidos(banco().icones_categorias())
insights.definir_apelidos(banco().nomes_parecidos()[0])
PAGINAS = {
    "resumo": st.Page(pagina_resumo, title="Início", icon="🏠", url_path="resumo", default=True),
    "painel": st.Page(pagina_painel, title="Gráficos", icon="📊", url_path="painel"),
    "insights": st.Page(pagina_insights, title="Avisos", icon="💡", url_path="insights"),
    "lancamentos": st.Page(pagina_lancamentos, icon="📒", url_path="lancamentos", title="Lançamentos"),
    "importar": st.Page(pagina_importar, title="Importar", icon="📥", url_path="importar"),
    "orcamento": st.Page(pagina_orcamento, title="Orçamento ⚠️" if _estouro else "Orçamento", icon="🎯",
                         url_path="orcamento"),
    "metas": st.Page(pagina_metas, title="Metas", icon="🏁", url_path="metas"),
    "pagar": st.Page(pagina_pagar, title="Contas a pagar ⚠️" if _atrasadas else "Contas a pagar", icon="🧾",
                     url_path="pagar"),
    "calendario": st.Page(pagina_calendario, title="Calendário", icon="📅", url_path="calendario"),
    "calculadora": st.Page(pagina_calculadora, title="Calculadora", icon="🧮", url_path="calculadora"),
    "simulador": st.Page(pagina_simulador, title="Posso comprar?", icon="🛒", url_path="simulador"),
    "fechamento": st.Page(pagina_fechamento, title="Fechamento do mês", icon="🧾", url_path="fechamento"),
    "categorias": st.Page(pagina_categorias, title="Categorias", icon="🏷️", url_path="categorias"),
    "contas": st.Page(pagina_contas, title="Contas", icon="🏦", url_path="contas"),
    "celular": st.Page(pagina_celular, title="Celular", icon="📱", url_path="celular"),
    "categorizar": st.Page(pagina_categorizar, title="Categorizar pendentes", icon="🏷️", url_path="categorizar"),
    "sincronizar": st.Page(pagina_sincronizar, title="Sincronizar", icon="🔄", url_path="sincronizar"),
    "backup": st.Page(pagina_backup, title="Backup", icon="💾", url_path="backup"),
    "ajuda": st.Page(pagina_ajuda, title="Ajuda", icon="❓", url_path="ajuda"),
}
pg = st.navigation([PAGINAS[k] for _, paginas in SECOES for k in paginas], position="hidden")


def _novo_lancamento():
    st.session_state["abrir_novo"] = True


with st.sidebar:
    seletor_mes_lateral()
    if st.button("📥 Importar extrato ou fatura", width="stretch", type="primary"):
        st.switch_page(PAGINAS["importar"])
    if st.button("➕ Novo lançamento", width="stretch", on_click=_novo_lancamento):
        st.switch_page(PAGINAS["lancamentos"])
    st.divider()
    menu_lateral(pg)
    situacao_sinc()
    st.divider()
    seletor_conta_lateral()
    with st.popover(f"👤 {st.session_state['perfil']}", width="stretch"):
        if st.button("🔁 Trocar perfil", width="stretch"):
            del st.session_state["perfil"]
            st.session_state.pop("chave", None)
            st.query_params.clear()
            st.rerun()
        secao_senha(st.session_state["perfil"])
        st.page_link(PAGINAS["backup"], label="Backup e atualizações", icon="💾")
        st.page_link(PAGINAS["ajuda"], label="Ajuda", icon="❓")
        st.caption(f"Versão {atualizar.versao_local()}")
    botao_fechar_app("fechar_lateral")
@st.dialog("O que há de novo", width="large", on_dismiss=_tour_visto)
def novidades():
    st.markdown(ajuda.NOVIDADES)
    if st.button("Entendi", type="primary", key="novidades_ok"):
        _tour_visto()
        st.rerun()


if st.session_state.pop("ir_para_ajuda", False):
    st.switch_page(PAGINAS["ajuda"])
aviso_recuperacao()
dica_tela_inicial()
# tour de boas-vindas: uma vez por perfil (ou quando pedido na Ajuda); só uma vez por sessão
_visto = banco().obter_config("tour_visto")
_ja_abriu = st.session_state.get(f"tour_aberto_{st.session_state['perfil']}")
if st.session_state.pop("ver_tour", False) or (
        not _visto and not _ja_abriu and "codigo_recuperacao" not in st.session_state):
    st.session_state[f"tour_aberto_{st.session_state['perfil']}"] = True
    tour()
elif _visto and int(_visto) < ajuda.TOUR_VERSAO and not _ja_abriu and "codigo_recuperacao" not in st.session_state:
    # quem já viu o tour antigo recebe só as novidades, uma vez
    st.session_state[f"tour_aberto_{st.session_state['perfil']}"] = True
    novidades()
st.html(CSS_GERAL)
if e_celular():
    barra_celular()
pg.run()
