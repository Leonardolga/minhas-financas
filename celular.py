"""Acesso pelo celular na rede Wi-Fi de casa.

Desligado por padrão. O app em si só aceita o próprio PC (127.0.0.1). Ligado, abre uma porta cifrada (HTTPS)
para a rede de casa (tls_celular.py), e quem entra por ela precisa do código de acesso. Depois do código,
o celular recebe um "token" no endereço (?t=...): salvo na tela inicial, abre sem pedir o código de novo.
Nada passa pela internet. "Desconectar celulares" invalida todos os tokens.
"""
import hashlib
import hmac
import io
import secrets
import socket
import time

import tls_celular

MIN_CODIGO = 6
TENTATIVAS = 5  # erros seguidos antes de bloquear
BLOQUEIO_S = 300

_erros = {}  # ip → (quantidade, hora do último erro): só na memória do app


def ligado(cfg):
    return bool(cfg.get("celular_ligado"))


def tem_codigo(cfg):
    return bool(cfg.get("celular_codigo"))


def _hash(codigo, sal):
    return hashlib.pbkdf2_hmac("sha256", codigo.encode(), bytes.fromhex(sal), 200_000).hex()


def definir_codigo(cfg, codigo):
    codigo = (codigo or "").strip()
    if len(codigo) < MIN_CODIGO:
        raise ValueError(f"O código precisa ter pelo menos {MIN_CODIGO} caracteres.")
    sal = secrets.token_hex(16)
    cfg["celular_codigo"] = {"sal": sal, "hash": _hash(codigo, sal)}
    cfg["celular_tokens"] = []  # código novo: celulares conectados precisam entrar de novo
    return cfg


def bloqueado(ip, agora=None):
    """Segundos que faltam do bloqueio por erros seguidos (0 = pode tentar)."""
    n, quando = _erros.get(ip, (0, 0))
    agora = agora or time.time()
    if n >= TENTATIVAS and agora - quando < BLOQUEIO_S:
        return int(BLOQUEIO_S - (agora - quando))
    return 0


def confere_codigo(cfg, codigo, ip="?", agora=None):
    if bloqueado(ip, agora):
        return False
    c = cfg.get("celular_codigo")
    ok = bool(c) and hmac.compare_digest(_hash((codigo or "").strip(), c["sal"]), c["hash"])
    if ok:
        _erros.pop(ip, None)
    else:
        n, quando = _erros.get(ip, (0, 0))
        if n >= TENTATIVAS:
            n = 0  # bloqueio acabou: recomeça a contar
        _erros[ip] = (n + 1, agora or time.time())
    return ok


def novo_token(cfg):
    token = secrets.token_urlsafe(24)
    cfg.setdefault("celular_tokens", []).append(hashlib.sha256(token.encode()).hexdigest())
    cfg["celular_tokens"] = cfg["celular_tokens"][-10:]  # no máximo 10 aparelhos
    return token


def token_valido(cfg, token):
    if not token:
        return False
    h = hashlib.sha256(str(token).encode()).hexdigest()
    return any(hmac.compare_digest(h, t) for t in cfg.get("celular_tokens", []))


def desconectar_todos(cfg):
    cfg["celular_tokens"] = []
    return cfg


def ip_local():
    """IP deste PC na rede de casa (ex.: 192.168.0.10). Não envia nada: só pergunta ao Windows a rota."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("10.255.255.255", 1))
        return s.getsockname()[0]
    except OSError:
        return None
    finally:
        s.close()


def endereco(ip=None):
    ip = ip or ip_local()
    return f"https://{ip}:{tls_celular.PORTA}" if ip else None


def qr_svg(texto):
    import segno
    buf = io.BytesIO()
    segno.make(texto, error="m").save(buf, kind="svg", scale=6, border=2, dark="#000", light="#fff")
    return buf.getvalue().decode()


def e_local(ip, cabecalhos):
    """Só o navegador do próprio PC entra sem código. O Streamlit dá ip None para 127.0.0.1, mas quem repassa
    a conexão (Tailscale, túnel) também chega por lá: aí o endereço pedido ou o repasse entregam."""
    if ip is not None:
        return False
    nomes = {k.lower(): v for k, v in cabecalhos.items()}
    if "x-forwarded-for" in nomes:
        return False
    host = nomes.get("host", "localhost").rsplit(":", 1)[0] if "]" not in nomes.get("host", "") else "[::1]"
    return host in ("localhost", "127.0.0.1", "[::1]", "")
