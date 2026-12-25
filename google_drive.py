"""Entrar com o Google e sincronizar sozinho pelo Drive da pessoa.

O app pede só o acesso drive.file: enxerga apenas os arquivos que ele mesmo criou. O arquivo continua trancado
com a senha da pessoa (sincronia.py). Os dados do cliente abaixo identificam o app, não a conta de ninguém; o
Google trata o "segredo" de app instalado como não confidencial. A permissão de cada pessoa (refresh token) fica
só no banco do perfil, no computador dela."""
import base64
import hashlib
import json
import secrets
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import weakref
import webbrowser
from datetime import datetime
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

import sincronia

CLIENTE = "245351657292-so5ssnld7lm6ir3ek3o0cvscupd2pi0e.apps.googleusercontent.com"
SEGREDO = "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"
ESCOPO = "https://www.googleapis.com/auth/drive.file"
PASTA = "Minhas Finanças"
API = "https://www.googleapis.com/drive/v3/files"
ENVIO = "https://www.googleapis.com/upload/drive/v3/files"


def pagina_de_volta(deu_certo):
    """O que o navegador mostra quando o Google devolve a pessoa para o app."""
    cor, sinal = ("#1a9d5c", "&#10003;") if deu_certo else ("#d64545", "!")
    titulo = "Conta Google conectada" if deu_certo else "O login não foi concluído"
    texto = ("Pode fechar esta aba e voltar para o Minhas Finanças. A sincronização continua lá."
             if deu_certo else
             "Feche esta aba, volte para o Minhas Finanças e toque em \"Entrar com o Google\" de novo.")
    return f"""<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>Minhas Finanças</title><style>
:root{{color-scheme:light dark;--fundo:#f4f6fa;--cartao:#fff;--texto:#1c2533;--fraco:#5b6576}}
@media (prefers-color-scheme:dark){{:root{{--fundo:#0e1117;--cartao:#1a1f2b;--texto:#f0f2f6;--fraco:#a9b1c0}}}}
body{{margin:0;min-height:100vh;display:grid;place-items:center;padding:24px;box-sizing:border-box;
background:var(--fundo);color:var(--texto);font-family:"Segoe UI",system-ui,sans-serif}}
main{{background:var(--cartao);border-radius:16px;padding:40px 32px;max-width:420px;text-align:center;
box-shadow:0 8px 30px rgba(0,0,0,.12);border-top:6px solid #257de0}}
div{{width:72px;height:72px;margin:0 auto 20px;border-radius:50%;background:{cor};color:#fff;
font-size:40px;line-height:72px}}
h1{{font-size:22px;margin:0 0 12px}}p{{margin:0;color:var(--fraco);line-height:1.5}}
small{{display:block;margin-top:24px;color:var(--fraco)}}</style></head>
<body><main><div>{sinal}</div><h1>{titulo}</h1><p>{texto}</p><small>Minhas Finanças</small></main></body></html>"""


class SemAcesso(ValueError):
    """A permissão acabou ou foi retirada: é preciso entrar de novo."""


def _pedir(url, dados=None, cabecalhos=None, metodo=None):
    pedido = urllib.request.Request(url, data=dados, headers=cabecalhos or {}, method=metodo)
    try:
        with urllib.request.urlopen(pedido, timeout=30) as r:
            return r.read()
    except urllib.error.HTTPError as e:
        corpo = e.read().decode(errors="replace")
        if e.code == 401 or "invalid_grant" in corpo:
            raise SemAcesso("O acesso ao Google venceu. Entre de novo.")
        raise OSError(f"O Google respondeu {e.code}. Tente de novo daqui a pouco.")
    except urllib.error.URLError:
        raise OSError("Sem internet: não consegui falar com o Google.")


def _token(**campos):
    campos.update(client_id=CLIENTE, client_secret=SEGREDO)
    return json.loads(_pedir("https://oauth2.googleapis.com/token", urllib.parse.urlencode(campos).encode()))


def entrar(abrir=webbrowser.open, espera=180):
    """Abre o Google no navegador; a pessoa autoriza uma vez. Devolve o refresh token."""
    verificador, estado = secrets.token_urlsafe(64), secrets.token_urlsafe(16)
    desafio = base64.urlsafe_b64encode(hashlib.sha256(verificador.encode()).digest()).rstrip(b"=").decode()
    volta = {}

    class Volta(BaseHTTPRequestHandler):
        def do_GET(self):
            q = dict(urllib.parse.parse_qsl(urllib.parse.urlparse(self.path).query))
            if q.get("state") != estado:  # o navegador também pede o ícone da página
                self.send_error(404)
                return
            volta.update(q)
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            self.wfile.write(pagina_de_volta("code" in q).encode())

        def log_message(self, *args):
            pass

    with HTTPServer(("127.0.0.1", 0), Volta) as servidor:
        servidor.timeout = 1
        redireciona = f"http://127.0.0.1:{servidor.server_port}"
        abrir("https://accounts.google.com/o/oauth2/v2/auth?" + urllib.parse.urlencode({
            "client_id": CLIENTE, "redirect_uri": redireciona, "response_type": "code", "scope": ESCOPO,
            "access_type": "offline", "prompt": "consent", "state": estado,
            "code_challenge": desafio, "code_challenge_method": "S256"}))
        fim = time.time() + espera
        while not volta and time.time() < fim:
            servidor.handle_request()
    if "code" not in volta:
        raise ValueError("O login não foi concluído. Tente de novo.")
    r = _token(code=volta["code"], code_verifier=verificador, grant_type="authorization_code",
               redirect_uri=redireciona)
    if not r.get("refresh_token") or ESCOPO not in r.get("scope", ""):
        raise ValueError("Faltou permitir o acesso ao Drive. Entre de novo e marque a permissão.")
    return r["refresh_token"]


class Drive:
    def __init__(self, refresh):
        self.auth = {"Authorization": "Bearer " + _token(refresh_token=refresh, grant_type="refresh_token")["access_token"]}

    def _listar(self, consulta):
        q = urllib.parse.urlencode({"q": consulta, "fields": "files(id,name,version)", "orderBy": "createdTime"})
        return json.loads(_pedir(f"{API}?{q}", cabecalhos=self.auth))["files"]

    def arquivos(self):
        """Nomes dos arquivos de sincronização que o app já criou neste Drive."""
        return list(dict.fromkeys(a["name"] for a in self._listar(
            "name contains 'Sincronizacao Minhas Financas' and trashed = false")))

    def achar(self, nome):
        nome = nome.replace("\\", "\\\\").replace("'", "\\'")
        achados = self._listar(f"name = '{nome}' and trashed = false")
        return achados[0] if achados else None

    def baixar(self, ident):
        return _pedir(f"{API}/{ident}?alt=media", cabecalhos=self.auth)

    def pasta(self):
        achada = self.achar(PASTA)
        if achada:
            return achada["id"]
        dados = json.dumps({"name": PASTA, "mimeType": "application/vnd.google-apps.folder"}).encode()
        return json.loads(_pedir(API, dados, {**self.auth, "Content-Type": "application/json"}))["id"]

    def criar(self, nome, conteudo):
        meta = json.dumps({"name": nome, "parents": [self.pasta()]}).encode()
        sep = secrets.token_hex(16).encode()
        corpo = (b"--" + sep + b"\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n" + meta
                 + b"\r\n--" + sep + b"\r\nContent-Type: application/octet-stream\r\n\r\n" + conteudo
                 + b"\r\n--" + sep + b"--")
        _pedir(f"{ENVIO}?uploadType=multipart", corpo,
               {**self.auth, "Content-Type": "multipart/related; boundary=" + sep.decode()})

    def atualizar(self, ident, conteudo):
        _pedir(f"{ENVIO}/{ident}?uploadType=media", conteudo,
               {**self.auth, "Content-Type": "application/octet-stream"}, "PATCH")


def sincronizar_perfil(banco, perfil, senha, drive):
    """Baixa, junta e envia. Se o arquivo mudar no meio (o outro aparelho gravou), junta de novo."""
    nome = banco.obter_config("sinc_arquivo") or sincronia.nome_arquivo(perfil)
    total = antes = None
    for _ in range(3):
        meta = drive.achar(nome)
        antigo = drive.baixar(meta["id"]) if meta else None
        atual = sincronia._copias(banco)[0]
        if antigo and antes is None and atual.exists():
            antes = atual.read_bytes()  # como estava, para poder desfazer
        with banco._conexao() as con:
            marca = sincronia.esquecer_se_restaurado(banco, con)
            novo, resumo = sincronia.sincronizar(con, antigo, senha)
        marca.unlink(missing_ok=True)
        sincronia.guardar_antes(banco, antes, total or resumo)
        total = total or resumo
        agora = drive.achar(nome)
        if (agora or {}).get("version") != (meta or {}).get("version"):
            continue
        try:
            if meta:
                drive.atualizar(meta["id"], novo)
            else:
                drive.criar(nome, novo)
        except OSError:
            with banco._conexao() as con:  # não foi: continua pendente para a próxima vez
                con.execute("INSERT OR REPLACE INTO alteracoes VALUES ('!envio', 0, datetime('now'))")
            raise
        return total
    raise OSError("O outro aparelho está sincronizando agora. Tento de novo daqui a pouco.")


_vivos = weakref.WeakSet()


def parar_todos():
    """Antes de trocar os arquivos dos perfis (restaurar backup): nenhuma sincronização pode continuar com o
    banco antigo aberto. Espera a que estiver no meio terminar."""
    for auto in list(_vivos):
        auto.parado = True
        with auto.trava:
            pass


class Automatico:
    """Sincroniza um perfil sozinho: ao abrir, logo depois de cada mudança e de tempos em tempos."""

    def __init__(self, banco, perfil, intervalo=300, passo=8):
        self.banco, self.perfil, self.intervalo, self.passo = banco, perfil, intervalo, passo
        self.trava = threading.Lock()
        self.novidade = False  # chegou algo de fora: a tela precisa reler
        self.erro = ""
        self.quando = None
        self._tentou = 0.0
        self._fio = None
        self.parado = False
        _vivos.add(self)

    def ligado(self):
        return bool(self.banco.obter_config("sinc_google") and self.banco.obter_config("sinc_senha"))

    def _pendente(self):
        with self.banco._conexao() as con:
            sincronia.preparar(con)
            return sincronia.pendente(con)

    def agora(self):
        """Uma rodada. Erros ficam em self.erro (sem internet não pode travar o app)."""
        with self.trava:
            if self.parado or not self.ligado():
                return
            self._tentou = time.time()
            try:
                r = sincronizar_perfil(self.banco, self.perfil, self.banco.obter_config("sinc_senha"),
                                       Drive(self.banco.obter_config("sinc_google")))
                veio = r["recebido"]
                self.novidade = self.novidade or any(veio.values())
                self.erro, self.quando = "", datetime.now()
            except (ValueError, OSError) as e:
                self.erro = str(e)

    def _rodar(self):
        while not self.parado:
            time.sleep(self.passo)
            try:
                if self.parado or not self.ligado():
                    continue
                passou = time.time() - self._tentou
                # depois de um erro, espera o intervalo inteiro para não insistir sem parar
                if passou >= self.intervalo or (not self.erro and self._pendente()):
                    self.agora()
            except Exception as e:  # o fio não pode morrer
                self.erro = str(e)

    def iniciar(self):
        if not self._fio:
            self._fio = threading.Thread(target=self._rodar, daemon=True)
            self._fio.start()
