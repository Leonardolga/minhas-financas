"""Apagar os dados de um perfil: o perfil, as cópias de backup e as pastas de antes de restaurar (dados inventados)."""
import zipfile

import backup
import perfis


def _perfil(raiz, nome):
    p = perfis.criar(nome, raiz)
    (p.pasta / "dados" / "financas.db.cripto").write_bytes(b"x")
    (p.extratos / "a.ofx.cripto").write_bytes(b"x")


def test_apaga_perfil_e_tira_das_copias(tmp_path):
    raiz, copias = tmp_path / "perfis", tmp_path / "copias"
    _perfil(raiz, "Ana")
    _perfil(raiz, "Bia")
    z = backup.fazer_backup(raiz, copias)
    antes = tmp_path / "perfis-antes-da-restauracao-2027-01-01_000000"
    _perfil(antes, "Ana")
    _perfil(antes, "Bia")

    assert backup.tirar_das_copias(raiz, copias, "Ana") == []
    perfis.apagar("Ana", raiz)

    assert perfis.listar(raiz) == ["Bia"]
    assert perfis.listar(antes) == ["Bia"]
    with zipfile.ZipFile(z) as arq:
        nomes = arq.namelist()
    assert nomes and not [n for n in nomes if n.startswith("perfis/Ana/")]


def test_copia_que_so_tinha_o_perfil_some_e_a_estragada_e_avisada(tmp_path):
    raiz, copias = tmp_path / "perfis", tmp_path / "copias"
    _perfil(raiz, "Ana")
    z = backup.fazer_backup(raiz, copias)
    ruim = copias / f"{backup.PREFIXO}2020-01-01_000000.zip"
    ruim.write_bytes(b"nao e zip")
    assert backup.tirar_das_copias(raiz, copias, "Ana") == [ruim]
    assert not z.exists()


def test_apagar_nao_sai_da_pasta_de_perfis(tmp_path):
    import pytest
    for nome in ("", "..", ".", "a/../.."):
        with pytest.raises(ValueError):
            perfis.apagar(nome, tmp_path / "perfis")
