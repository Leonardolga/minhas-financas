"""Backup automático da pasta perfis/ (todos os perfis) em arquivos .zip com data e hora."""
import json
import shutil
import sqlite3
import tempfile
import zipfile
from datetime import datetime, timedelta
from pathlib import Path

import sincronia

PASTA_APP = Path(__file__).parent
ARQ_CONFIG = PASTA_APP / "config.json"
PREFIXO = "financas-backup-"
PADRAO = {"pasta_backup": str(PASTA_APP.parent / "Financas Backups"), "manter": 14, "intervalo_horas": 24}


def ler_config(arquivo=ARQ_CONFIG):
    cfg = dict(PADRAO)
    if Path(arquivo).exists():
        try:
            cfg.update(json.loads(Path(arquivo).read_text(encoding="utf-8")))
        except Exception:
            pass
    return cfg


def salvar_config(cfg, arquivo=ARQ_CONFIG):
    Path(arquivo).write_text(json.dumps(cfg, indent=1, ensure_ascii=False), encoding="utf-8")


def listar(pasta_backup):
    pasta = Path(pasta_backup)
    if not pasta.exists():
        return []
    return sorted(pasta.glob(f"{PREFIXO}*.zip"), reverse=True)


def ultimo(pasta_backup):
    b = listar(pasta_backup)
    return datetime.fromtimestamp(b[0].stat().st_mtime) if b else None


def _copiar_sqlite(origem, destino):
    """Cópia consistente do banco, mesmo que o app esteja gravando nele."""
    src = sqlite3.connect(origem)
    dst = sqlite3.connect(destino)
    try:
        src.backup(dst)
    finally:
        dst.close()
        src.close()


def fazer_backup(pasta_perfis, pasta_backup, manter=14):
    """Cria o .zip e apaga os mais antigos além de `manter`. Retorna o caminho do zip."""
    pasta_perfis, pasta_backup = Path(pasta_perfis), Path(pasta_backup)
    pasta_backup.mkdir(parents=True, exist_ok=True)
    nome = f"{PREFIXO}{datetime.now():%Y-%m-%d_%H%M%S}.zip"
    tmp = pasta_backup / (nome + ".parcial")
    with tempfile.TemporaryDirectory() as td, zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as z:
        for arq in sorted(pasta_perfis.rglob("*")):
            if not arq.is_file() or arq.name.endswith((".tmp", "-journal", "-wal", "-shm")):
                continue
            rel = Path("perfis") / arq.relative_to(pasta_perfis)
            if arq.suffix == ".db":
                copia = Path(td) / "copia.db"
                _copiar_sqlite(arq, copia)
                z.write(copia, rel)
                copia.unlink()
            else:
                z.write(arq, rel)
    with zipfile.ZipFile(tmp) as z:  # confere antes de dar o backup como pronto
        if z.testzip() is not None:
            tmp.unlink()
            raise IOError("O backup ficou com erro e foi descartado.")
    destino = pasta_backup / nome
    tmp.replace(destino)
    outros = [a for a in listar(pasta_backup) if a != destino]  # o que acabou de ser feito sempre fica
    for antigo in outros[max(int(manter) - 1, 0):]:
        antigo.unlink(missing_ok=True)
    return destino


def backup_se_preciso(pasta_perfis, cfg=None):
    """Faz o backup se o último tiver mais que `intervalo_horas`. Retorna o zip criado ou None."""
    cfg = cfg or ler_config()
    if not Path(pasta_perfis).exists():
        return None
    u = ultimo(cfg["pasta_backup"])
    if u and datetime.now() - u < timedelta(hours=float(cfg["intervalo_horas"])):
        return None
    return fazer_backup(pasta_perfis, cfg["pasta_backup"], cfg["manter"])


def restaurar(arquivo_zip, pasta_perfis):
    """Troca a pasta perfis pelo conteúdo do backup. A pasta atual é guardada ao lado
    (perfis-antes-da-restauracao-<data>). Retorna o caminho dessa pasta guardada."""
    pasta_perfis = Path(pasta_perfis)
    if not zipfile.is_zipfile(arquivo_zip):
        raise ValueError("Este arquivo de backup está estragado ou incompleto. Escolha outro.")
    with zipfile.ZipFile(arquivo_zip) as z:
        nomes = z.namelist()
        if not nomes or any(not n.startswith("perfis/") or ".." in Path(n).parts for n in nomes):
            raise ValueError("Este arquivo não é um backup do app.")
        if z.testzip() is not None:
            raise ValueError("O arquivo de backup está corrompido.")
        temp = pasta_perfis.parent / f"perfis-restaurando-{datetime.now():%Y%m%d%H%M%S}"
        z.extractall(temp)
    guardada = pasta_perfis.parent / f"perfis-antes-da-restauracao-{datetime.now():%Y-%m-%d_%H%M%S}"
    if pasta_perfis.exists():
        pasta_perfis.rename(guardada)
    (temp / "perfis").rename(pasta_perfis)
    for dados in pasta_perfis.glob("*/dados"):  # a sincronização não pode apagar de novo o que voltou
        (dados / sincronia.MARCA_RESTAURADO).touch()
    shutil.rmtree(temp, ignore_errors=True)
    return guardada
