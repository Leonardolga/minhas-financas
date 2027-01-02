"""Assina a versão antes de publicar. Sem isto a atualização automática recusa a versão nova.

    python scripts/assinar.py              # depois de fazer o commit: grava ASSINATURA.json (commite também)
    python scripts/assinar.py --conferir   # confere se o que está no commit bate com a assinatura

A chave particular fica fora do GitHub: caminho em CHAVE_ASSINATURA ou o padrão abaixo.
"""
import hashlib
import os
import subprocess
import sys
from pathlib import Path

PASTA = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PASTA))
import assinatura  # noqa: E402
import atualizar  # noqa: E402

CHAVE = "/mnt/project-files/financas-chave-atualizacao/chave.pem"


def arquivos_do_commit():
    """Os arquivos que a atualização instala, como estão no commit (sem troca de fim de linha)."""
    git = lambda *a: subprocess.run(["git", "-C", str(PASTA), *a], check=True, capture_output=True).stdout
    nomes = git("ls-tree", "-r", "-z", "--name-only", "HEAD").decode().split("\0")
    return {n: git("cat-file", "blob", f"HEAD:{n}") for n in nomes
            if n and n != assinatura.ARQUIVO and atualizar._caminho_seguro(n)}


def main(args):
    arquivos = arquivos_do_commit()
    versao = arquivos["VERSAO"].decode().strip()
    if "--conferir" in args:
        v, resumos = assinatura.conferir((PASTA / assinatura.ARQUIVO).read_bytes())
        errados = sorted(n for n in set(resumos) | set(arquivos)
                         if n not in arquivos or resumos.get(n) != hashlib.sha256(arquivos[n]).hexdigest())
        if v != versao or errados:
            sys.exit(f"Assinatura desatualizada (versão {v}, {len(errados)} arquivo(s) diferentes: {errados[:5]}). "
                     "Rode scripts/assinar.py antes de publicar.")
        print(f"Assinatura da versão {v} confere.")
        return
    from cryptography.hazmat.primitives import serialization
    chave = serialization.load_pem_private_key(
        Path(os.environ.get("CHAVE_ASSINATURA") or CHAVE).read_bytes(), password=None)
    if assinatura.publica_em_texto(chave) != assinatura.CHAVE_PUBLICA:
        sys.exit("Essa não é a chave que o programa confere.")
    (PASTA / assinatura.ARQUIVO).write_bytes(assinatura.assinar(chave, versao, arquivos))
    print(f"Versão {versao} assinada ({len(arquivos)} arquivos).")


if __name__ == "__main__":
    main(sys.argv[1:])
