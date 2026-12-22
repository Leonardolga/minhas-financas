"""Atualização automática pelo GitHub.

Ao abrir o app, compara o arquivo VERSAO local com o do repositório. Se o do GitHub for mais novo,
baixa o código e substitui os arquivos do programa. NUNCA mexe nos dados: perfis/, config.json,
regras_pessoais.json, .venv/ e os backups ficam como estão. Os arquivos substituídos são guardados
em .versoes/<versão antiga>/ para dar para voltar atrás.

Sem internet, sem acesso ao repositório ou com qualquer erro, não faz nada (só anota em atualizacao.log)
e o app abre normalmente com a versão atual.
"""
import io
import json
import shutil
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile
from datetime import datetime
from pathlib import Path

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
              "Financas Backups", ".git", "app-android"}


def _protegido(rel: Path) -> bool:
    topo = rel.parts[0]
    return topo in PROTEGIDOS or topo.startswith("perfis-") or (topo.startswith(".") and topo != ".streamlit")


def ler_config():
    try:
        cfg = json.loads(ARQ_CONFIG.read_text(encoding="utf-8"))
    except Exception:
        cfg = {}
    return {"repo": cfg.get("github_repo") or REPO_PADRAO, "token": (cfg.get("github_token") or "").strip(),
            "ativa": cfg.get("atualizacao_automatica", True)}


def salvar_token(token):
    try:
        cfg = json.loads(ARQ_CONFIG.read_text(encoding="utf-8"))
    except Exception:
        cfg = {}
    cfg["github_token"] = token.strip()
    ARQ_CONFIG.write_text(json.dumps(cfg, indent=1, ensure_ascii=False), encoding="utf-8")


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


def aplicar_zip(conteudo: bytes, destino: Path, pasta_guarda: Path):
    """Copia os arquivos do .zip (formato do GitHub: uma pasta raiz) para destino.
    Guarda em pasta_guarda os arquivos que serão substituídos. Devolve quantos arquivos mudaram."""
    destino = Path(destino).resolve()
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        with zipfile.ZipFile(io.BytesIO(conteudo)) as z:
            novos = {}
            for info in z.infolist():
                if info.is_dir():
                    continue
                partes = Path(info.filename).parts[1:]  # tira a pasta raiz "dono-repo-commit/"
                if not partes or any(p in ("..", "") for p in partes) or Path(info.filename).is_absolute():
                    continue
                rel = Path(*partes)
                if _protegido(rel):
                    continue
                arq = tmp / rel
                arq.parent.mkdir(parents=True, exist_ok=True)
                arq.write_bytes(z.read(info))
                novos[rel] = arq
        if "app.py" not in {str(r) for r in novos}:
            raise ValueError("o pacote baixado não parece ser o programa (sem app.py)")
        mudados = 0
        for rel, arq in novos.items():
            alvo = destino / rel
            if alvo.exists() and alvo.read_bytes() == arq.read_bytes():
                continue
            if alvo.exists():
                guarda = pasta_guarda / rel
                guarda.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(alvo, guarda)
            alvo.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(arq, alvo)
            mudados += 1
        return mudados


def atualizar(forcar=False):
    """Devolve (situação, mensagem). situação: 'atualizado', 'em_dia', 'desligado' ou 'erro'."""
    cfg = ler_config()
    if not cfg["ativa"] and not forcar:
        return "desligado", "Atualização automática desligada em config.json."
    local = versao_local()
    try:
        remota = versao_remota(cfg)
        if not mais_nova(remota, local):
            return "em_dia", f"Você já está na versão mais nova ({local})."
        url = f"https://api.github.com/repos/{cfg['repo']}/zipball/{RAMO}"
        conteudo = _pedir(url, cfg["token"], "application/vnd.github+json")
        n = aplicar_zip(conteudo, PASTA_APP, PASTA_VERSOES / local)
        msg = f"Atualizado da versão {local} para {remota} ({n} arquivos)."
        _log(msg)
        return "atualizado", msg
    except urllib.error.HTTPError as e:
        if e.code in (401, 403, 404):
            msg = ("Sem acesso ao repositório do GitHub. Se ele for privado, coloque um token de leitura "
                   "na página Backup > Atualizações.")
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
