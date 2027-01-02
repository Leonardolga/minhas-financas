"""Atualização automática pelo GitHub.

Ao abrir o app, compara o arquivo VERSAO local com o do repositório. Se o do GitHub for mais novo,
baixa o código e substitui os arquivos do programa. NUNCA mexe nos dados: perfis/, config.json,
regras_pessoais.json, .venv/ e os backups ficam como estão. Os arquivos substituídos são guardados
em .versoes/<versão antiga>/ para dar para voltar atrás.

Sem internet, sem acesso ao repositório ou com qualquer erro, não faz nada (só anota em atualizacao.log)
e o app abre normalmente com a versão atual.
"""
import hashlib
import io
import json
import shutil
import sys
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from datetime import datetime
from pathlib import Path

import assinatura

PASTA_APP = Path(__file__).parent
ARQ_VERSAO = PASTA_APP / "VERSAO"
ARQ_CONFIG = PASTA_APP / "config.json"
ARQ_LOG = PASTA_APP / "atualizacao.log"
PASTA_VERSOES = PASTA_APP / ".versoes"
REPO_PADRAO = "Leonardolga/minhas-financas"
RAMO = "main"
TEMPO_LIMITE = 8  # segundos

# nomes (primeira parte do caminho) que a atualização nunca toca
PROTEGIDOS = {"perfis", "config.json", "regras_pessoais.json", ".venv", ".versoes", "atualizacao.log", "app.log", "preparar.log", "ferramentas",
              "Financas Backups", ".git", "app-android", "celular-cert.pem", "celular-chave.pem"}


def _protegido(rel: Path) -> bool:
    topo = rel.parts[0]
    return topo in PROTEGIDOS or topo.startswith("perfis-") or (topo.startswith(".") and topo != ".streamlit")


def ler_config():
    try:
        cfg = json.loads(ARQ_CONFIG.read_text(encoding="utf-8"))
    except Exception:
        cfg = {}
    return {"repo": cfg.get("github_repo") or REPO_PADRAO, "token": "",
            "ativa": cfg.get("atualizacao_automatica", True)}


def apagar_token():
    """O repositório é público: o token que versões antigas guardavam em texto puro não serve mais para nada."""
    try:
        cfg = json.loads(ARQ_CONFIG.read_text(encoding="utf-8"))
        if cfg.pop("github_token", None) is not None:
            ARQ_CONFIG.write_text(json.dumps(cfg, indent=1, ensure_ascii=False), encoding="utf-8")
    except Exception:
        pass


def versao_local():
    try:
        return ARQ_VERSAO.read_text(encoding="utf-8").strip()
    except OSError:
        return "0"


def _tupla(v):
    partes = []
    for p in v.strip().split("."):
        try:
            partes.append(int(p))
        except ValueError:
            partes.append(0)
    return tuple(partes)


def mais_nova(remota, local):
    return _tupla(remota) > _tupla(local)


def _pedir(url, token, accept):
    req = urllib.request.Request(url, headers={"Accept": accept, "User-Agent": "minhas-financas-atualizador",
                                               "X-GitHub-Api-Version": "2022-11-28"})
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(req, timeout=TEMPO_LIMITE) as r:
        return r.read()


def versao_remota(cfg=None):
    cfg = cfg or ler_config()
    url = f"https://api.github.com/repos/{cfg['repo']}/contents/VERSAO?ref={RAMO}"
    return _pedir(url, cfg["token"], "application/vnd.github.raw").decode("utf-8").strip()


def _log(msg):
    try:
        with ARQ_LOG.open("a", encoding="utf-8") as f:
            f.write(f"{datetime.now():%Y-%m-%d %H:%M:%S} {msg}\n")
    except OSError:
        pass


def _caminho_seguro(nome):
    """Caminho relativo dentro da pasta do app, ou None se for perigoso ou protegido."""
    partes = nome.split("/")
    if any(p in ("..", ".", "") or "\\" in p or ":" in p for p in partes):
        return None
    rel = Path(*partes)
    return None if _protegido(rel) else rel


def _gravar(novos: dict, destino: Path, pasta_guarda: Path):
    """Copia {caminho relativo: conteúdo} para destino, guardando os arquivos substituídos. Devolve quantos mudaram."""
    destino = Path(destino).resolve()
    mudados = 0
    # VERSAO por último: se algum arquivo falhar (preso pelo OneDrive, antivírus), a próxima abertura tenta de novo
    for rel, conteudo in sorted(novos.items(), key=lambda par: par[0] == Path("VERSAO")):
        alvo = destino / rel
        if alvo.exists() and alvo.read_bytes() == conteudo:
            continue
        # a base de empresas é grande e vem inteira de novo a cada troca: não guarda cópia da antiga
        if alvo.exists() and rel.name != "empresas.bin":
            guarda = pasta_guarda / rel
            guarda.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(alvo, guarda)
        alvo.parent.mkdir(parents=True, exist_ok=True)
        alvo.write_bytes(conteudo)
        mudados += 1
    return mudados


def exigir_assinados(novos: dict, destino: Path, local: str):
    """Só deixa passar se, depois de gravar, o programa ficar igual ao que foi assinado (e for mais novo)."""
    arq = Path(assinatura.ARQUIVO)
    dados = novos.get(arq) or (Path(destino) / arq).read_bytes()
    versao, resumos = assinatura.conferir(dados)
    if not mais_nova(versao, local):
        raise ValueError("a assinatura é de uma versão antiga")
    de_fora = [r.as_posix() for r in novos if r != arq and r.as_posix() not in resumos]
    if de_fora:
        raise ValueError(f"arquivos sem assinatura: {de_fora[:5]}")
    for nome, resumo in resumos.items():
        rel = _caminho_seguro(nome)
        if not rel:
            continue
        conteudo = novos[rel] if rel in novos else (Path(destino) / rel).read_bytes()
        if hashlib.sha256(conteudo).hexdigest() != resumo:
            raise ValueError(f"{nome} não é o que foi assinado")


def aplicar_zip(conteudo: bytes, destino: Path, pasta_guarda: Path, conferir=None):
    """Copia os arquivos do .zip (formato do GitHub: uma pasta raiz) para destino.
    Guarda em pasta_guarda os arquivos que serão substituídos. Devolve quantos arquivos mudaram."""
    novos = {}
    with zipfile.ZipFile(io.BytesIO(conteudo)) as z:
        for info in z.infolist():
            if info.is_dir() or "/" not in info.filename:
                continue
            rel = _caminho_seguro(info.filename.split("/", 1)[1])  # tira a pasta raiz "dono-repo-commit/"
            if rel:
                novos[rel] = z.read(info)
    if Path("app.py") not in novos:
        raise ValueError("o pacote baixado não parece ser o programa (sem app.py)")
    if conferir:
        conferir(novos)
    return _gravar(novos, destino, pasta_guarda)


def _sha_git(conteudo: bytes):
    """O mesmo código que o GitHub usa para identificar o conteúdo de um arquivo."""
    return hashlib.sha1(b"blob %d\0" % len(conteudo) + conteudo).hexdigest()


def baixar_mudados(cfg, destino: Path):
    """Baixa só os arquivos que são diferentes dos daqui (a base de empresas tem uns 30 MB e quase nunca muda).
    Devolve {caminho relativo: conteúdo}; nada é gravado, para não deixar o programa pela metade."""
    api = f"https://api.github.com/repos/{cfg['repo']}"
    commit = json.loads(_pedir(f"{api}/commits/{RAMO}", cfg["token"], "application/vnd.github+json"))["sha"]
    arvore = json.loads(_pedir(f"{api}/git/trees/{commit}?recursive=1", cfg["token"], "application/vnd.github+json"))
    arquivos = {a["path"]: a["sha"] for a in arvore["tree"] if a["type"] == "blob"}
    if arvore.get("truncated") or "app.py" not in arquivos:
        raise ValueError("lista de arquivos incompleta")
    novos = {}
    for nome, sha in arquivos.items():
        rel = _caminho_seguro(nome)
        if not rel:
            continue
        alvo = Path(destino) / rel
        if alvo.exists() and _sha_git(alvo.read_bytes()) == sha:
            continue
        url = f"https://raw.githubusercontent.com/{cfg['repo']}/{commit}/{urllib.parse.quote(nome)}"
        conteudo = _pedir(url, cfg["token"], "*/*")
        if _sha_git(conteudo) != sha:
            raise ValueError(f"{nome} chegou incompleto")
        novos[rel] = conteudo
    return novos


def atualizar(forcar=False):
    """Devolve (situação, mensagem). situação: 'atualizado', 'em_dia', 'desligado' ou 'erro'."""
    apagar_token()
    cfg = ler_config()
    if not cfg["ativa"] and not forcar:
        return "desligado", "Atualização automática desligada em config.json."
    local = versao_local()
    try:
        remota = versao_remota(cfg)
        if not mais_nova(remota, local):
            return "em_dia", f"Você já está na versão mais nova ({local})."
        conferir = lambda novos: exigir_assinados(novos, PASTA_APP, local)  # noqa: E731
        try:
            novos = baixar_mudados(cfg, PASTA_APP)
            conferir(novos)
            n = _gravar(novos, PASTA_APP, PASTA_VERSOES / local)
        except Exception as e:  # plano B: o pacote inteiro
            _log(f"Baixando o pacote inteiro ({e})")
            url = f"https://api.github.com/repos/{cfg['repo']}/zipball/{RAMO}"
            conteudo = _pedir(url, cfg["token"], "application/vnd.github+json")
            n = aplicar_zip(conteudo, PASTA_APP, PASTA_VERSOES / local, conferir)
        msg = f"Atualizado da versão {local} para {remota} ({n} arquivos)."
        _log(msg)
        return "atualizado", msg
    except urllib.error.HTTPError as e:
        if e.code in (401, 403, 404):
            msg = "Sem acesso ao repositório do GitHub agora. Tente de novo mais tarde."
        else:
            msg = f"GitHub respondeu erro {e.code}."
    except Exception as e:  # sem internet, tempo esgotado, zip inválido...
        msg = f"Não foi possível atualizar agora: {e}"
    _log(msg)
    return "erro", msg


if __name__ == "__main__":
    situacao, mensagem = atualizar()
    print(mensagem)
    sys.exit(0)
