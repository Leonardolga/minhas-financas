"""Encerramento do app: desligar pelo botão e desligar sozinho quando ninguém está usando.

O app roda escondido em segundo plano. Se a pessoa só fecha a aba do navegador, ele continuaria
ligado (e sem se atualizar na próxima abertura). Por isso, quando nenhuma aba fica conectada por
alguns minutos seguidos, ele se desliga sozinho.

Cuidados:
- recarregar a página ou trocar de aba: a aba volta a se conectar em segundos, longe do limite;
- PC em suspensão: contamos VERIFICAÇÕES seguidas sem ninguém (a cada 30 s), não o tempo do
  relógio. Ao acordar, a primeira verificação não basta para desligar e a aba aberta reconecta;
- importação em andamento: a aba que importa está conectada, então o app não desliga;
- acesso pelo celular ligado: o app fica aberto para o celular poder entrar.
"""
import os
import threading
import time

MINUTOS_SEM_NINGUEM = 10
INTERVALO_S = 30

_iniciado = False
_trava = threading.Lock()


class Vigia:
    """Decide quando desligar. Separado da linha de execução para dar para testar."""

    def __init__(self, minutos=MINUTOS_SEM_NINGUEM, intervalo_s=INTERVALO_S):
        self.limite = max(2, round(minutos * 60 / intervalo_s))
        self.seguidas = 0
        self.ja_teve_alguem = False

    def verificar(self, abas_conectadas, celular_ligado):
        """Uma verificação. Devolve True quando é hora de desligar."""
        if abas_conectadas > 0:
            self.ja_teve_alguem = True
            self.seguidas = 0
            return False
        if celular_ligado or not self.ja_teve_alguem:
            # celular pode entrar a qualquer hora; e se ninguém abriu ainda (navegador demorando), espera
            self.seguidas = 0
            return False
        self.seguidas += 1
        return self.seguidas >= self.limite


def abas_conectadas():
    """Quantas abas do navegador estão ligadas ao app agora."""
    from streamlit.runtime import Runtime
    if not Runtime.exists():
        return 1  # sem como saber: não desliga
    try:
        return Runtime.instance()._session_mgr.num_active_sessions()
    except Exception:
        return 1


def desligar(atraso_s=1.5):
    """Desliga o app daqui a pouco (dá tempo de a última tela chegar ao navegador)."""
    threading.Timer(atraso_s, lambda: os._exit(0)).start()


def vigiar(celular_ligado, contar=abas_conectadas, intervalo_s=INTERVALO_S, minutos=MINUTOS_SEM_NINGUEM):
    """Começa (uma vez só por processo) a vigiar se ainda há alguém usando o app."""
    global _iniciado
    with _trava:
        if _iniciado:
            return
        _iniciado = True
    vigia = Vigia(minutos, intervalo_s)

    def laco():
        while True:
            time.sleep(intervalo_s)
            try:
                ligado = celular_ligado()
            except Exception:
                ligado = True  # na dúvida, fica aberto
            if vigia.verificar(contar(), ligado):
                os._exit(0)

    threading.Thread(target=laco, name="vigia-encerramento", daemon=True).start()


DESPEDIDA = """<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8"><title>Minhas Finanças fechado</title>
<style>
 body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
      font-family:"Segoe UI",system-ui,sans-serif;background:#f6f8fb;color:#1f2a37}
 @media (prefers-color-scheme:dark){body{background:#0e1117;color:#e6e9ef}.c{background:#1a1f2b!important}}
 .c{background:#fff;border-radius:16px;padding:40px 48px;max-width:440px;text-align:center;
    box-shadow:0 4px 24px rgba(0,0,0,.08)}
 .i{font-size:48px} h1{font-size:24px;margin:12px 0 8px} p{line-height:1.5;margin:8px 0;opacity:.85}
</style></head><body><div class="c"><div class="i">💰✅</div>
<h1>O Minhas Finanças foi fechado</h1>
<p>Está tudo salvo. Pode fechar esta aba do navegador.</p>
<p>Para usar de novo, abra pelo atalho <b>Minhas Finanças</b> na área de trabalho.</p>
</div></body></html>"""
