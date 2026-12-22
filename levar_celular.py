"""Arquivo "Levar para o celular": tudo do perfil num arquivo criptografado que o app Android
restaura (Mais › Cópia de segurança › Restaurar). Mesmo formato das cópias do celular:
b"MFBK1" + sal(16) + nonce(12) + AES-256-GCM(gzip(JSON)) com chave PBKDF2-SHA256 (150 mil voltas)
da senha que a pessoa escolhe. O arquivo nunca sai do PC sozinho: a pessoa decide onde colocar."""
import datetime as dt
import gzip
import json
import os

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC

MAGICO = b"MFBK1"
ITERACOES = 150_000
VERSAO_CELULAR = 3
CATEGORIAS_POUPANCA = ("Poupança", "Provável poupança")
CONFIG_LEVADA = ("nomes_internos", "pares_descartados")


def _linhas(con, sql, args=()):
    cur = con.execute(sql, args)
    nomes = [d[0] for d in cur.description]
    return [dict(zip(nomes, r)) for r in cur.fetchall()]


def _juntado(con, meta):
    """Quanto a meta já tem (como insights.progresso_meta): valor inicial + poupança desde a criação."""
    total = float(meta.get("inicial") or 0)
    if meta.get("usar_poupanca"):
        marc = ",".join("?" * len(CATEGORIAS_POUPANCA))
        r = con.execute(
            "SELECT COALESCE(SUM(l.valor), 0) FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id"
            f" WHERE l.tipo = 'saida' AND c.nome IN ({marc}) AND l.data >= ?",
            (*CATEGORIAS_POUPANCA, (meta.get("criada") or "0000-00-00")[:10]),
        ).fetchone()
        total += float(r[0] or 0)
    return round(total, 2)


def dados_para_celular(con):
    """Converte o banco do computador para as tabelas do app do celular."""
    d = {"versao": VERSAO_CELULAR, "criada": dt.datetime.now().isoformat(timespec="seconds"),
         "origem": "computador"}
    d["categorias"] = _linhas(con, "SELECT id, nome, tipo, COALESCE(interna, 0) AS interna FROM categorias")
    d["regras"] = _linhas(con, "SELECT id, padrao, categoria_id, COALESCE(automatica, 0) AS automatica FROM regras")
    d["contas"] = _linhas(con, "SELECT id, nome, COALESCE(banco, '') AS banco, COALESCE(numero, '') AS numero,"
                               " saldo, saldo_data FROM contas")
    d["lancamentos"] = _linhas(
        con, "SELECT id, data, descricao, valor, tipo, categoria_id, chave_importacao AS chave, origem, forma,"
             " pessoa, conta_id, par_id FROM lancamentos WHERE valor > 0")
    d["faturas"] = _linhas(con, "SELECT id, banco, COALESCE(cartao, '') AS cartao, vencimento, emissao,"
                                " total_fatura AS total FROM faturas")
    d["fatura_itens"] = _linhas(con, "SELECT id, fatura_id, data, descricao, valor, COALESCE(parcela, '') AS parcela,"
                                     " COALESCE(internacional, 0) AS internacional, categoria_id FROM fatura_itens")
    d["orcamento"] = _linhas(con, "SELECT categoria_id, valor FROM orcamento")
    d["orcamento_historico"] = _linhas(
        con, "SELECT id, categoria_id, COALESCE(valor_novo, 0) AS valor, alterado_em AS quando"
             " FROM orcamento_historico")
    d["metas"] = [{"id": m["id"], "nome": m["nome"], "alvo": m["alvo"], "guardado": _juntado(con, m),
                   "prazo": m.get("prazo")}
                  for m in _linhas(con, "SELECT * FROM metas")]
    d["calculadora"] = [{"id": c["id"], "tipo": "extra" if c["tipo"] == "destino" else c["tipo"],
                         "nome": c["nome"], "valor": c["valor"]}
                        for c in _linhas(con, "SELECT id, tipo, nome, valor FROM calculadora")]
    marc = ",".join("?" * len(CONFIG_LEVADA))
    d["config"] = _linhas(con, f"SELECT chave, valor FROM config WHERE chave IN ({marc})", CONFIG_LEVADA)
    return d


def _chave(senha, sal):
    return PBKDF2HMAC(algorithm=hashes.SHA256(), length=32, salt=sal, iterations=ITERACOES).derive(senha.encode())


def cifrar(dados, senha):
    sal, nonce = os.urandom(16), os.urandom(12)
    claro = gzip.compress(json.dumps(dados, ensure_ascii=False).encode())
    return MAGICO + sal + nonce + AESGCM(_chave(senha, sal)).encrypt(nonce, claro, None)


def decifrar(arquivo, senha):
    if arquivo[:5] != MAGICO:
        raise ValueError("Este arquivo não é uma cópia do Minhas Finanças.")
    sal, nonce, resto = arquivo[5:21], arquivo[21:33], arquivo[33:]
    return json.loads(gzip.decompress(AESGCM(_chave(senha, sal)).decrypt(nonce, resto, None)))


def gerar(con, senha):
    """Bytes do arquivo .mfbk para o celular."""
    if len(senha or "") < 6:
        raise ValueError("Use uma senha com pelo menos 6 caracteres.")
    return cifrar(dados_para_celular(con), senha)
