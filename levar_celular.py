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
# o mesmo que a sincronização leva, mais as escolhas de nomes; nunca senhas nem dados de sincronização
CONFIG_LEVADA = ("nomes_internos", "pares_descartados", "categorias_fixas", "nomes_juntos", "nomes_diferentes",
                 "nomes_sozinhos")
CONFIG_PREFIXOS = ("ancoras_", "falta_", "pagar_", "pago_", "pagnao_", "pagmes_", "pagdaqui_", "prevmud_", "separado_", "orcmes_")


def _linhas(con, sql, args=()):
    cur = con.execute(sql, args)
    nomes = [d[0] for d in cur.description]
    return [dict(zip(nomes, r)) for r in cur.fetchall()]


def dados_para_celular(con):
    """Converte o banco do computador para as tabelas do app do celular."""
    d = {"versao": VERSAO_CELULAR, "criada": dt.datetime.now().isoformat(timespec="seconds"),
         "origem": "computador"}
    d["categorias"] = _linhas(con, "SELECT id, nome, tipo, COALESCE(interna, 0) AS interna, icone FROM categorias")
    d["regras"] = _linhas(con, "SELECT id, padrao, categoria_id, COALESCE(automatica, 0) AS automatica FROM regras")
    d["contas"] = _linhas(con, "SELECT id, nome, COALESCE(banco, '') AS banco, COALESCE(numero, '') AS numero,"
                               " saldo, saldo_data FROM contas")
    d["lancamentos"] = _linhas(
        con, "SELECT id, data, descricao, valor, tipo, categoria_id, chave_importacao AS chave, origem, forma,"
             " pessoa, conta_id, par_id, fixa FROM lancamentos WHERE valor > 0")
    tem_prev = con.execute("SELECT 1 FROM sqlite_master WHERE name = 'previstos'").fetchone()
    d["previstos"] = _linhas(con, "SELECT id, data, descricao, valor, tipo, categoria, conta_id FROM previstos") \
        if tem_prev else []
    d["faturas"] = _linhas(con, "SELECT id, banco, COALESCE(cartao, '') AS cartao, vencimento, emissao,"
                                " total_fatura AS total FROM faturas")
    d["fatura_itens"] = _linhas(con, "SELECT id, fatura_id, data, descricao, valor, COALESCE(parcela, '') AS parcela,"
                                     " COALESCE(internacional, 0) AS internacional, categoria_id FROM fatura_itens")
    d["orcamento"] = _linhas(con, "SELECT categoria_id, valor FROM orcamento")
    d["orcamento_historico"] = _linhas(
        con, "SELECT id, categoria_id, COALESCE(valor_novo, 0) AS valor, alterado_em AS quando"
             " FROM orcamento_historico")
    # o celular (0.3.13+) soma a poupança sozinho, como o PC: vai o que já tinha guardado e como somar
    d["metas"] = [{"id": m["id"], "nome": m["nome"], "alvo": m["alvo"], "prazo": m.get("prazo"),
                   "guardado": float(m.get("inicial") or 0),
                   "usar_poupanca": int(bool(m.get("usar_poupanca"))), "criada": (m.get("criada") or "")[:10],
                   "parte": float(m.get("parte", 100) if m.get("parte") is not None else 100)}
                  for m in _linhas(con, "SELECT * FROM metas")]
    d["calculadora"] = [{"id": c["id"], "tipo": "extra" if c["tipo"] == "destino" else c["tipo"],
                         "nome": c["nome"], "valor": c["valor"], "dia": c["dia"], "grupo": c["grupo"]}
                        for c in _linhas(con, "SELECT id, tipo, nome, valor, dia, grupo FROM calculadora")]
    marc = ",".join("?" * len(CONFIG_LEVADA))
    prefixos = " OR ".join(f"chave GLOB '{p}*'" for p in CONFIG_PREFIXOS)
    d["config"] = _linhas(con, f"SELECT chave, valor FROM config WHERE chave IN ({marc}) OR {prefixos}", CONFIG_LEVADA)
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
