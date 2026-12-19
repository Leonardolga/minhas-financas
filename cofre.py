"""Criptografia dos perfis.

Cada perfil com senha tem uma "chave dos dados" aleatória (AES-256-GCM) que cifra o banco de dados
e os extratos/faturas guardados. Essa chave fica em perfis/<nome>/cofre.json, trancada duas vezes:
uma com a senha do perfil e outra com a chave de recuperação (mostrada uma única vez).
Sem uma das duas, os arquivos não podem ser lidos.
"""
import base64
import hashlib
import json
import os
import sqlite3
from pathlib import Path

MAGICA = b"FINCRIPT1"
SUFIXO = ".cripto"
ITERACOES = 300_000
EXTENSOES = (".pdf", ".ofx", ".csv")


class SenhaIncorreta(Exception):
    pass


def _aesgcm(chave):
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM  # só carrega quando precisa
    return AESGCM(chave)


# ---------------- cifrar / decifrar bytes ----------------
def cifrar(dados: bytes, chave: bytes) -> bytes:
    nonce = os.urandom(12)
    return MAGICA + nonce + _aesgcm(chave).encrypt(nonce, dados, MAGICA)


def decifrar(blob: bytes, chave: bytes) -> bytes:
    if not blob.startswith(MAGICA):
        raise ValueError("Arquivo não está no formato criptografado do app.")
    n = len(MAGICA)
    try:
        return _aesgcm(chave).decrypt(blob[n:n + 12], blob[n + 12:], MAGICA)
    except Exception as e:  # InvalidTag: chave errada ou arquivo alterado
        raise SenhaIncorreta("Não foi possível abrir o arquivo com esta chave.") from e


# ---------------- cofre de chaves ----------------
def _arquivo_cofre(pasta_perfil):
    return Path(pasta_perfil) / "cofre.json"


def tem_cofre(pasta_perfil):
    return _arquivo_cofre(pasta_perfil).exists()


def _derivar(segredo: str, sal: bytes, iteracoes: int) -> bytes:
    return hashlib.pbkdf2_hmac("sha256", segredo.encode("utf-8"), sal, iteracoes)


def _trancar(chave_dados, segredo):
    sal = os.urandom(16)
    kek = _derivar(segredo, sal, ITERACOES)
    nonce = os.urandom(12)
    return {"sal": sal.hex(), "iteracoes": ITERACOES, "nonce": nonce.hex(),
            "chave": _aesgcm(kek).encrypt(nonce, chave_dados, b"cofre").hex()}


def _destrancar(trava, segredo):
    kek = _derivar(segredo, bytes.fromhex(trava["sal"]), trava["iteracoes"])
    try:
        return _aesgcm(kek).decrypt(bytes.fromhex(trava["nonce"]), bytes.fromhex(trava["chave"]), b"cofre")
    except Exception as e:
        raise SenhaIncorreta("Senha incorreta.") from e


def _normalizar_recuperacao(codigo):
    return "".join(c for c in (codigo or "").upper() if c.isalnum())


def _gravar_json(caminho, dados):
    tmp = Path(str(caminho) + ".tmp")
    tmp.write_text(json.dumps(dados, indent=1))
    os.replace(tmp, caminho)


def criar_cofre(pasta_perfil, senha):
    """Cria a chave dos dados. Retorna (chave_dados, codigo_de_recuperacao)."""
    chave = os.urandom(32)
    codigo = base64.b32encode(os.urandom(20)).decode()  # 32 letras/números
    codigo_legivel = "-".join(codigo[i:i + 4] for i in range(0, len(codigo), 4))
    _gravar_json(_arquivo_cofre(pasta_perfil), {
        "versao": 1,
        "senha": _trancar(chave, senha),
        "recuperacao": _trancar(chave, _normalizar_recuperacao(codigo)),
    })
    return chave, codigo_legivel


def abrir_com_senha(pasta_perfil, senha):
    dados = json.loads(_arquivo_cofre(pasta_perfil).read_text())
    return _destrancar(dados["senha"], senha or "")


def abrir_com_recuperacao(pasta_perfil, codigo):
    dados = json.loads(_arquivo_cofre(pasta_perfil).read_text())
    try:
        return _destrancar(dados["recuperacao"], _normalizar_recuperacao(codigo))
    except SenhaIncorreta as e:
        raise SenhaIncorreta("Chave de recuperação incorreta.") from e


def trocar_senha(pasta_perfil, chave_dados, nova_senha):
    arq = _arquivo_cofre(pasta_perfil)
    dados = json.loads(arq.read_text())
    dados["senha"] = _trancar(chave_dados, nova_senha)
    _gravar_json(arq, dados)


# ---------------- arquivos ----------------
def nome_real(caminho):
    """Nome do arquivo sem o sufixo .cripto."""
    caminho = Path(caminho)
    return caminho.with_name(caminho.name[:-len(SUFIXO)]) if caminho.name.endswith(SUFIXO) else caminho


def ler(caminho, chave=None) -> bytes:
    caminho = Path(caminho)
    if caminho.name.endswith(SUFIXO):
        if not chave:
            raise SenhaIncorreta("Este arquivo é criptografado.")
        return decifrar(caminho.read_bytes(), chave)
    return caminho.read_bytes()


def gravar(caminho, dados: bytes, chave=None) -> Path:
    """Grava (cifrando se houver chave). Retorna o caminho real gravado."""
    caminho = Path(caminho)
    if chave:
        caminho = caminho.with_name(caminho.name + SUFIXO)
        dados = cifrar(dados, chave)
    tmp = caminho.with_name(caminho.name + ".tmp")
    tmp.write_bytes(dados)
    os.replace(tmp, caminho)
    return caminho


def listar(pasta, extensoes=EXTENSOES):
    """Arquivos de extrato/fatura da pasta (cifrados ou não)."""
    pasta = Path(pasta)
    if not pasta.exists():
        return []
    return [a for a in pasta.rglob("*") if a.is_file() and nome_real(a).suffix.lower() in extensoes]


def existe(caminho):
    caminho = Path(caminho)
    return caminho.exists() or caminho.with_name(caminho.name + SUFIXO).exists()


# ---------------- banco de dados ----------------
def caminho_banco_cifrado(caminho_banco):
    caminho_banco = Path(caminho_banco)
    return caminho_banco.with_name(caminho_banco.name + SUFIXO)


def _conferir_banco(dados: bytes):
    con = sqlite3.connect(":memory:")
    try:
        con.deserialize(dados)
        if con.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
            raise ValueError("Banco de dados com problema; nada foi alterado.")
    finally:
        con.close()


# ---------------- ligar / desligar a criptografia de um perfil ----------------
def cifrar_perfil(pasta_perfil, caminho_banco, chave):
    """Cifra o banco e todos os extratos do perfil. Confere cada arquivo antes de apagar o original."""
    caminho_banco = Path(caminho_banco)
    if caminho_banco.exists():
        dados = caminho_banco.read_bytes()
        _conferir_banco(dados)
        destino = gravar(caminho_banco, dados, chave)
        if decifrar(destino.read_bytes(), chave) != dados:
            raise ValueError("Falha ao conferir o banco cifrado; nada foi apagado.")
        caminho_banco.unlink()
        for extra in ("-journal", "-wal", "-shm"):
            Path(str(caminho_banco) + extra).unlink(missing_ok=True)
    for arq in listar(Path(pasta_perfil) / "extratos"):
        if arq.name.endswith(SUFIXO):
            continue
        dados = arq.read_bytes()
        destino = gravar(arq, dados, chave)
        if decifrar(destino.read_bytes(), chave) != dados:
            raise ValueError(f"Falha ao conferir {arq.name}; o original foi mantido.")
        arq.unlink()


def decifrar_perfil(pasta_perfil, caminho_banco, chave):
    """Volta tudo para arquivos normais (ao remover a senha)."""
    cifrado = caminho_banco_cifrado(caminho_banco)
    if cifrado.exists():
        dados = decifrar(cifrado.read_bytes(), chave)
        _conferir_banco(dados)
        gravar(caminho_banco, dados)
        cifrado.unlink()
    for arq in listar(Path(pasta_perfil) / "extratos"):
        if arq.name.endswith(SUFIXO):
            gravar(nome_real(arq), decifrar(arq.read_bytes(), chave))
            arq.unlink()
    _arquivo_cofre(pasta_perfil).unlink(missing_ok=True)
