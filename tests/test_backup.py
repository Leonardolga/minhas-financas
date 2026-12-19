import sys
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import backup  # noqa: E402
from db import Banco  # noqa: E402


def test_backup_e_restauracao(tmp_path):
    perfis = tmp_path / "perfis"
    b = Banco(perfis / "Ana" / "dados" / "financas.db")
    cid = next(c["id"] for c in b.listar_categorias("saida") if c["nome"] == "Mercado")
    b.criar_lancamento(date(2026, 1, 5), "MERCADO", 50, "saida", cid)
    (perfis / "Ana" / "extratos").mkdir()
    (perfis / "Ana" / "extratos" / "x.pdf.cripto").write_bytes(b"cifrado")
    destino = tmp_path / "bk"
    z1 = backup.fazer_backup(perfis, destino, manter=2)
    assert z1.exists() and backup.listar(destino) == [z1]
    cfg = {"pasta_backup": str(destino), "manter": 2, "intervalo_horas": 24}
    assert backup.backup_se_preciso(perfis, cfg) is None  # já tem um recente

    b.criar_lancamento(date(2026, 1, 6), "PADARIA", 10, "saida", cid)
    guardada = backup.restaurar(z1, perfis)
    assert guardada.exists()
    assert [l["descricao"] for l in Banco(perfis / "Ana" / "dados" / "financas.db").listar_lancamentos()] == ["MERCADO"]
    assert (perfis / "Ana" / "extratos" / "x.pdf.cripto").read_bytes() == b"cifrado"


def test_guarda_so_os_ultimos(tmp_path):
    perfis = tmp_path / "perfis"
    (perfis / "Ana").mkdir(parents=True)
    (perfis / "Ana" / "a.txt").write_text("oi")
    import time
    for _ in range(3):
        backup.fazer_backup(perfis, tmp_path / "bk", manter=2)
        time.sleep(1.1)
    assert len(backup.listar(tmp_path / "bk")) == 2
