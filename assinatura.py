"""Assinatura das versões: a atualização automática só instala o que foi assinado com a chave de quem
publica. Assim, quem conseguir mexer no GitHub não consegue mandar programa para o computador dos outros.

A chave particular nunca vai para o GitHub; aqui fica só a pública, que confere.
"""
import base64
import hashlib
import json

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

ARQUIVO = "ASSINATURA.json"
CHAVE_PUBLICA = "3us24kmQT8EdV8gM46om0Xc3DrIA7LgzBtxYJhn5HCw="


def publica_em_texto(chave):
    cru = chave.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    return base64.b64encode(cru).decode()


def _mensagem(versao, arquivos):
    return json.dumps([versao, arquivos], sort_keys=True, separators=(",", ":")).encode()


def assinar(chave, versao, arquivos):
    """arquivos: {nome: conteúdo}. Devolve o conteúdo do ASSINATURA.json."""
    resumos = {n: hashlib.sha256(c).hexdigest() for n, c in arquivos.items() if n != ARQUIVO}
    firma = base64.b64encode(chave.sign(_mensagem(versao, resumos))).decode()
    return json.dumps({"versao": versao, "arquivos": resumos, "assinatura": firma}, indent=1,
                      sort_keys=True).encode()


def conferir(dados):
    """(versão, {nome: sha256}) do ASSINATURA.json. Levanta ValueError se não foi assinado por quem publica."""
    try:
        j = json.loads(dados)
        versao, arquivos = j["versao"], j["arquivos"]
        publica = Ed25519PublicKey.from_public_bytes(base64.b64decode(CHAVE_PUBLICA))
        publica.verify(base64.b64decode(j["assinatura"]), _mensagem(versao, arquivos))
    except Exception as e:
        raise ValueError("a assinatura da versão nova não confere") from e
    return versao, arquivos
