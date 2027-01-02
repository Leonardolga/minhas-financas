"""Backup automático da pasta perfis/ (todos os perfis) em arquivos .zip com data e hora."""
import json
import os
import shutil
import sqlite3
import tempfile
import zipfile
from datetime import datetime, timedelta
from pathlib import Path

import cofre
import perfis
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


# ---------- cópias de antes da senha ----------
def _guardadas(pasta_perfis):
    return sorted(Path(pasta_perfis).parent.glob("perfis-antes-da-restauracao-*"))


def _abertos_no_zip(z, nome):
    return [n for n in z.namelist() if Path(n).parts[:2] == ("perfis", nome) and cofre.legivel(Path(n).parts[2:])]


def copias_legiveis(pasta_perfis, pasta_backup, nome):
    """Backups e pastas de antes de uma restauração com dados deste perfil sem criptografia."""
    achados = []
    for arq in listar(pasta_backup):
        try:
            with zipfile.ZipFile(arq) as z:
                if _abertos_no_zip(z, nome):
                    achados.append(arq)
        except (zipfile.BadZipFile, OSError):
            continue
    for pasta in _guardadas(pasta_perfis):
        perfil = pasta / nome
        if any(a.is_file() and cofre.legivel(a.relative_to(perfil).parts) for a in perfil.rglob("*")):
            achados.append(pasta)
    return achados


def _mesma_chave(guardado, atual):
    """O cofre.json de uma cópia abre com a chave de hoje? (trocar a senha não muda a parte da recuperação)"""
    try:
        return json.loads(guardado)["recuperacao"] == json.loads(atual)["recuperacao"]
    except (ValueError, KeyError):
        return False


def _trancar_zip(arq, nome, chave, cofre_json):
    """Refaz o .zip com os arquivos deste perfil cifrados e o cofre dele junto; o resto fica igual."""
    datas, tmp = arq.stat(), arq.with_name(arq.name + ".parcial")
    ref = f"perfis/{nome}/cofre.json"
    try:
        with zipfile.ZipFile(arq) as z, zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as novo:
            nomes = set(z.namelist())
            if ref in nomes and not _mesma_chave(z.read(ref), cofre_json):
                return False
            abertos = set(_abertos_no_zip(z, nome))
            for info in z.infolist():
                n, dados = info.filename, z.read(info)
                if n in abertos:
                    k, p = 1, Path(n)
                    while n + cofre.SUFIXO in nomes:
                        k += 1
                        n = p.with_name(f"{p.stem} ({k}){p.suffix}").as_posix()
                    n, dados = n + cofre.SUFIXO, cofre.cifrar(dados, chave)
                novo.writestr(zipfile.ZipInfo(n, info.date_time), dados, zipfile.ZIP_DEFLATED)
            if ref not in nomes:
                novo.writestr(ref, cofre_json)
        with zipfile.ZipFile(tmp) as z:
            if z.testzip() is not None or _abertos_no_zip(z, nome):
                return False
        os.utime(tmp, (datas.st_atime, datas.st_mtime))  # continua sendo o backup daquele dia
        os.replace(tmp, arq)
        return True
    finally:
        tmp.unlink(missing_ok=True)


def trancar_copias(pasta_perfis, pasta_backup, nome, chave):
    """Cifra, nas cópias antigas, o que é deste perfil. Não apaga cópia nenhuma. Devolve quantas trancou."""
    cofre_json, n = (Path(pasta_perfis) / nome / "cofre.json").read_bytes(), 0
    for copia in copias_legiveis(pasta_perfis, pasta_backup, nome):
        try:
            if copia.is_dir():
                arq = copia / nome / "cofre.json"
                if arq.exists() and not _mesma_chave(arq.read_bytes(), cofre_json):
                    continue
                arq.write_bytes(cofre_json)
                cofre.cifrar_perfil(copia / nome, copia / nome / "dados" / "financas.db", chave)
                n += 1
            else:
                n += _trancar_zip(copia, nome, chave, cofre_json)
        except (ValueError, OSError, zipfile.BadZipFile):
            continue  # segue listada em copias_legiveis
    return n


# ---------- apagar os dados de um perfil ----------
def tirar_das_copias(pasta_perfis, pasta_backup, nome):
    """Tira o perfil dos backups deste computador e das pastas de antes de uma restauração. Os outros perfis
    ficam como estão. Devolve as cópias em que não deu para mexer."""
    nome = perfis.nome_valido(nome)
    de_dele, faltaram = ("perfis", nome), []
    for arq in listar(pasta_backup):
        tmp = arq.with_name(arq.name + ".parcial")
        try:
            with zipfile.ZipFile(arq) as z:
                ficam = [i for i in z.infolist() if Path(i.filename).parts[:2] != de_dele]
                if len(ficam) == len(z.infolist()):
                    continue
                if ficam:
                    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as novo:
                        for i in ficam:
                            novo.writestr(i, z.read(i), zipfile.ZIP_DEFLATED)
            if ficam:
                datas = arq.stat()
                os.utime(tmp, (datas.st_atime, datas.st_mtime))
                os.replace(tmp, arq)
            else:
                arq.unlink()
        except (zipfile.BadZipFile, OSError):
            faltaram.append(arq)
        finally:
            tmp.unlink(missing_ok=True)
    for pasta in _guardadas(pasta_perfis):
        if (pasta / nome).is_dir():
            shutil.rmtree(pasta / nome, ignore_errors=True)
            if (pasta / nome).exists():
                faltaram.append(pasta / nome)
    return faltaram
