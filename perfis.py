"""Perfis: cada pessoa tem sua própria pasta em perfis/<Nome>/ com dados e extratos."""
import re
import shutil
from pathlib import Path

PASTA_APP = Path(__file__).parent
PASTA_PERFIS = PASTA_APP / "perfis"
PERFIL_LEGADO = "Leo"  # dono dos dados criados antes de existir perfis


class Perfil:
    def __init__(self, nome, raiz=PASTA_PERFIS):
        self.nome = nome
        self.pasta = Path(raiz) / nome

    @property
    def banco(self):
        return self.pasta / "dados" / "financas.db"

    @property
    def extratos(self):
        return self.pasta / "extratos"


def nome_valido(nome):
    nome = re.sub(r"\s+", " ", (nome or "").strip())
    if not nome:
        raise ValueError("Informe um nome para o perfil.")
    if re.search(r'[\\/:*?"<>|]', nome) or nome in (".", ".."):
        raise ValueError('O nome não pode ter os caracteres \\ / : * ? " < > |')
    if len(nome) > 40:
        raise ValueError("Use um nome com até 40 caracteres.")
    return nome


def listar(raiz=PASTA_PERFIS):
    raiz = Path(raiz)
    if not raiz.exists():
        return []
    return sorted((p.name for p in raiz.iterdir() if p.is_dir()), key=str.lower)


def criar(nome, raiz=PASTA_PERFIS):
    nome = nome_valido(nome)
    if nome.lower() in (n.lower() for n in listar(raiz)):
        raise ValueError(f"Já existe um perfil chamado {nome}.")
    p = Perfil(nome, raiz)
    (p.pasta / "dados").mkdir(parents=True)
    p.extratos.mkdir()
    return p


def apagar(nome, raiz=PASTA_PERFIS):
    """Apaga a pasta inteira do perfil (dados, extratos, faturas, senha e sincronização)."""
    nome = nome_valido(nome)
    pasta = Path(raiz) / nome
    if pasta.parent != Path(raiz) or nome in (".", ".."):
        raise ValueError("Nome de perfil inválido.")
    shutil.rmtree(pasta)


def migrar_legado(pasta_app=PASTA_APP, raiz=PASTA_PERFIS, nome=PERFIL_LEGADO):
    """Move dados/ e extratos/ da raiz do app (versão sem perfis) para perfis/<nome>/."""
    pasta_app, raiz = Path(pasta_app), Path(raiz)
    antigos = [pasta_app / "dados", pasta_app / "extratos"]
    if not any(a.exists() for a in antigos):
        return False
    destino = raiz / nome
    destino.mkdir(parents=True, exist_ok=True)
    for a in antigos:
        if a.exists() and not (destino / a.name).exists():
            shutil.move(str(a), str(destino / a.name))
    return True


# ---------------- Senha por perfil ----------------
# Guarda só um "resumo" (hash PBKDF2 com sal) em perfis/<nome>/senha.json, nunca a senha em si.
# Protege a entrada pelo app; não criptografa os arquivos de dados.
ITERACOES = 200_000
SENHA_MINIMA = 6  # vale para senha nova; as antigas, mais curtas, continuam entrando
TENTATIVAS = 5  # depois disso, cada erro faz esperar mais 30 segundos


def _arquivo_tentativas(nome, raiz):
    return Perfil(nome, raiz).pasta / "tentativas.json"


def _tentativas(nome, raiz):
    import json
    try:
        d = json.loads(_arquivo_tentativas(nome, raiz).read_text())
        return int(d["erros"]), float(d["ate"])
    except (OSError, ValueError, KeyError, TypeError):
        return 0, 0.0


def espera_senha(nome, raiz=PASTA_PERFIS, agora=None):
    """Segundos que faltam para poder tentar a senha de novo."""
    import math
    import time
    ate = _tentativas(nome, raiz)[1]
    return max(0, math.ceil(ate - (time.time() if agora is None else agora)))


def anotar_tentativa(nome, acertou, raiz=PASTA_PERFIS, agora=None):
    """Guardado no arquivo do perfil: fechar o programa não zera a contagem."""
    import json
    import time
    arq = _arquivo_tentativas(nome, raiz)
    if acertou:
        arq.unlink(missing_ok=True)
        return
    erros = _tentativas(nome, raiz)[0] + 1
    espera = 30 * (erros - TENTATIVAS + 1) if erros >= TENTATIVAS else 0
    arq.write_text(json.dumps({"erros": erros, "ate": (time.time() if agora is None else agora) + espera}))


def _arquivo_senha(nome, raiz=PASTA_PERFIS):
    return Perfil(nome, raiz).pasta / "senha.json"


def _resumo(senha, sal, iteracoes=ITERACOES):
    import hashlib
    return hashlib.pbkdf2_hmac("sha256", senha.encode("utf-8"), sal, iteracoes).hex()


def tem_senha(nome, raiz=PASTA_PERFIS):
    """Perfil protegido: com cofre (criptografado) ou com a senha simples da versão anterior."""
    pasta = Perfil(nome, raiz).pasta
    return _arquivo_senha(nome, raiz).exists() or (pasta / "cofre.json").exists()


def definir_senha(nome, senha, raiz=PASTA_PERFIS):
    """Cria ou troca a senha. Senha vazia/None remove a proteção."""
    import json
    import os
    arq = _arquivo_senha(nome, raiz)
    if not senha:
        arq.unlink(missing_ok=True)
        return
    if len(senha) < SENHA_MINIMA:
        raise ValueError(f"Use uma senha com pelo menos {SENHA_MINIMA} caracteres.")
    sal = os.urandom(16)
    arq.parent.mkdir(parents=True, exist_ok=True)
    arq.write_text(json.dumps({"sal": sal.hex(), "iteracoes": ITERACOES, "resumo": _resumo(senha, sal)}))


def conferir_senha(nome, senha, raiz=PASTA_PERFIS):
    """True se o perfil não tem senha ou se a senha confere."""
    import hmac
    import json
    arq = _arquivo_senha(nome, raiz)
    if not arq.exists():
        return True
    dados = json.loads(arq.read_text())
    calculado = _resumo(senha or "", bytes.fromhex(dados["sal"]), dados.get("iteracoes", ITERACOES))
    return hmac.compare_digest(calculado, dados["resumo"])
