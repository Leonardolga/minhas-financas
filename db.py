"""Camada de dados: SQLite local com categorias e lançamentos."""
import json
import math
from collections import Counter
import re
import sqlite3
from types import SimpleNamespace
from contextlib import contextmanager
from datetime import date, timedelta
from pathlib import Path

import conferencia
import repetidos
import segredo

DB_PADRAO = Path(__file__).parent / "dados" / "financas.db"

TIPOS = ("entrada", "saida")
CATEGORIA_INTERNA = "Transferência entre contas"  # não conta como entrada nem saída

CATEGORIAS_INICIAIS = [
    ("Salário", "entrada"),
    ("Rendimentos", "entrada"),
    ("PIX", "entrada"),
    ("Outras receitas", "entrada"),
    ("Moradia", "saida"),
    ("Mercado", "saida"),
    ("Alimentação", "saida"),
    ("Farmácia", "saida"),
    ("Pet", "saida"),
    ("Carro", "saida"),
    ("Cartão de crédito", "saida"),
    ("Internet/Celular", "saida"),
    ("PIX", "saida"),
    ("Transporte", "saida"),
    ("Saúde", "saida"),
    ("Educação", "saida"),
    ("Lazer", "saida"),
    ("Assinaturas", "saida"),
    ("Compras", "saida"),
    ("Contas e serviços", "saida"),
    ("Outras despesas", "saida"),
]

# O programa acha estas categorias pelo nome para fazer as contas: mudar ou apagar faria contar em dobro
CATEGORIAS_DO_PROGRAMA = {"Cartão de crédito", CATEGORIA_INTERNA, "Poupança", "Provável poupança",
                          "Outras despesas", "Outras receitas", "PIX", "Aplicação", "Resgate"}

# Regras da versão 1 (usadas só para reconhecer o que não foi aprendido)
REGRAS_V1 = {"SALARIO", "RENDIMENTO", "REND PAGO", "TARIFA", "DROGASIL", "DROGA RAIA",
             "FARMACIA", "ODONTO", "PSICOLOG", "POSTO", "PARK", "UBER", "99APP", "IFOOD",
             "RESTAURANTE", "SUPERMERCADO", "NETFLIX", "SPOTIFY"}

# a versão do programa quando este arquivo foi lido (o app.py confere com a do disco)
VERSAO_CARREGADA = Path(__file__).with_name("VERSAO").read_text(encoding="utf-8").strip()

def _regras_pessoais():
    """Regras de quem usa o app (lojas, planos de saúde etc.), guardadas fora do código em
    regras_pessoais.json, para não irem junto quando o programa é compartilhado/atualizado."""
    arq = Path(__file__).parent / "regras_pessoais.json"
    if not arq.exists():
        return []
    try:
        return [tuple(r) for r in json.loads(arq.read_text(encoding="utf-8"))]
    except Exception:
        return []


ARQ_COMUNIDADE = Path(__file__).parent / "regras_comunidade.json"


def regras_comunidade():
    """Regras que outros usuários compartilharam e entraram numa versão do app (regras_comunidade.json).
    Lista de dicts {padrao, categoria, tipo}."""
    try:
        return json.loads(ARQ_COMUNIDADE.read_text(encoding="utf-8")).get("regras", [])
    except Exception:
        return []


# Regras fixas: palavra da descrição (sem acento, maiúsculas) -> categoria.
# A palavra precisa aparecer inteira. "VETERINARI*" casa com qualquer palavra que começa assim,
# "*PET" com qualquer palavra que termina assim.
REGRAS_PADRAO = [
    # regras gerais
    ("MC DONALDS", "Alimentação"),
    ("VETERINARI*", "Pet"), ("PET", "Pet"), ("*PET", "Pet"), ("COBASI", "Pet"), ("RACOES", "Pet"),
    ("RACAO", "Pet"), ("PETZ", "Pet"),
    ("CENTRO MEDICO", "Saúde"), ("SERVICOS MEDICOS", "Saúde"),
    ("IOF", "Contas e serviços"),
    ("PORTOSEG", "Cartão de crédito"), ("ITAU MC", "Cartão de crédito"),
    ("INSS", "Salário"), ("SALARIO", "Salário"),
    ("RENDIMENTO*", "Rendimentos"), ("REND PAGO", "Rendimentos"),
    ("VIVO", "Internet/Celular"),
    ("DETRAN", "Carro"), ("IPVA", "Carro"),
    ("SONY*", "Jogos"), ("PLAYSTATION*", "Jogos"), ("STEAM*", "Jogos"),
    ("AMAZONPRIME*", "Assinaturas"), ("AMAZON PRIME", "Assinaturas"), ("DISCORD*", "Assinaturas"),
    ("IFD", "Alimentação"), ("MERCADOLIVRE*", "Mercado Livre"), ("MERCADO LIVRE", "Mercado Livre"),
    ("DROGARIA*", "Farmácia"), ("DROGASIL*", "Farmácia"), ("DROGA RAIA", "Farmácia"),
    ("FARMACIA*", "Farmácia"),
    # lojas comuns em faturas de cartão
    ("DELL", "Eletrônicos"), ("PANINI", "Mangás"), ("AETHON*", "Assinaturas"),
    ("SALGADO*", "Alimentação"), ("BATTLENET*", "Jogos"), ("JASTUSA*", "Jogos"), ("PLAYSTATI*", "Jogos"),
    ("AUTOPOSTO*", "Transporte"), ("ESTACIO*", "Transporte"), ("ESTACIONAMENTO*", "Transporte"), ("PARK*", "Transporte"),
    ("AMAZON*", "Compras"),
    # complementares
    ("FATURA", "Cartão de crédito"), ("IFOOD", "Alimentação"), ("RESTAURANTE*", "Alimentação"),
    ("ODONTO*", "Saúde"), ("PSICOLOG*", "Saúde"), ("TARIFA", "Contas e serviços"),
    ("POSTO", "Transporte"), ("*PARK", "Transporte"), ("UBER", "Transporte"),
    ("SUPERMERCADO*", "Mercado"), ("NETFLIX", "Assinaturas"), ("SPOTIFY", "Assinaturas"),
]
REGRAS_PADRAO += _regras_pessoais()


def pix_com_cartao(descricao):
    """'PIX ENVIADO COM CARTÃO …' e o 'CRÉDITO LIBERADO PARA CREDICARD … PIX' que vem junto."""
    from importador import normalizar
    d = normalizar(descricao)
    return "PIX ENVIADO COM CARTAO" in d or ("CREDITO LIBERADO" in d and "PIX" in d)


def regra_casa(padrao, descricao_normalizada):
    p = padrao.strip()
    inicio, fim = r"\b", r"\b"
    if p.startswith("*"):
        p, inicio = p[1:], r""
    if p.endswith("*"):
        p, fim = p[:-1], r""
    if not p:
        return False
    return re.search(inicio + re.escape(p) + fim, descricao_normalizada) is not None



def maiuscula(nome):
    """Primeira letra maiúscula, o resto como a pessoa escreveu ('cabeleireiro' → 'Cabeleireiro')."""
    return nome[:1].upper() + nome[1:] if nome else nome

def _chave_separado(previsto):
    return (f"separado_{str(previsto['data'])[:10]}_{previsto['tipo']}_{float(previsto['valor']):.2f}_"
            f"{previsto['descricao']}")


def sem_tipo(padrao):
    """"entrada|LOJA" -> "LOJA" (ver Banco._aprender)."""
    return padrao.split("|", 1)[-1]


# dinheiro é guardado em centavos inteiros (coluna <nome>_centavos); <nome> continua legível, em reais
DINHEIRO = {"lancamentos": ("valor",), "faturas": ("total_fatura", "total_lancamentos"), "fatura_itens": ("valor",),
            "previstos": ("valor",), "calculadora": ("valor",), "metas": ("alvo", "inicial"), "contas": ("saldo",),
            "orcamento": ("valor",), "orcamento_historico": ("valor_anterior", "valor_novo")}


def centavos(valor):
    return None if valor is None else int(round(float(valor) * 100))


def em_centavos(tabela, colunas):
    """Troca, no que vai ser gravado, cada valor em reais pela coluna em centavos."""
    dinheiro = DINHEIRO.get(tabela, ())
    return {(k + "_centavos" if k in dinheiro else k): (centavos(v) if k in dinheiro else v)
            for k, v in colunas.items()}


class Banco:
    def __init__(self, caminho=DB_PADRAO, chave=None):
        """chave: com ela, o banco fica só cifrado no disco (financas.db.cripto) e é aberto na memória."""
        self.caminho = Path(caminho)
        self.caminho.parent.mkdir(parents=True, exist_ok=True)
        self.chave = chave
        if chave:
            import threading
            import cofre
            self._cifrado = cofre.caminho_banco_cifrado(self.caminho)
            if not self._cifrado.exists() and self.caminho.exists():
                raise PermissionError("Este perfil não está mais protegido por senha. Troque de perfil e entre de novo.")
            self._trava = threading.RLock()
            self._mem = sqlite3.connect(":memory:", check_same_thread=False)
            if self._cifrado.exists():
                self._mem.deserialize(cofre.decifrar(self._cifrado.read_bytes(), chave))
        self._criar_tabelas()
        import sincronia
        with self._conexao() as con:
            sincronia.consertar_gatilhos(con)
        self.proteger_segredos()
        if chave:
            self._salvar_cifrado()

    def _salvar_cifrado(self):
        import cofre
        cofre.gravar(self.caminho, self._mem.serialize(), self.chave)

    @contextmanager
    def _conexao(self):
        if self.chave:
            with self._trava:
                con = self._mem
                con.row_factory = sqlite3.Row
                con.execute("PRAGMA foreign_keys = ON")
                antes = con.total_changes
                try:
                    yield con
                    con.commit()
                except BaseException:
                    con.rollback()
                    raise
                if con.total_changes != antes:
                    self._salvar_cifrado()
            return
        import cofre
        if cofre.caminho_banco_cifrado(self.caminho).exists():
            raise PermissionError("Este perfil agora é protegido por senha. Troque de perfil e entre de novo.")
        con = sqlite3.connect(self.caminho)
        con.row_factory = sqlite3.Row
        con.execute("PRAGMA foreign_keys = ON")
        try:
            yield con
            con.commit()
        finally:
            con.close()

    def _criar_tabelas(self):
        with self._conexao() as con:
            con.executescript(
                """
                CREATE TABLE IF NOT EXISTS categorias (
                    id INTEGER PRIMARY KEY,
                    nome TEXT NOT NULL,
                    tipo TEXT NOT NULL CHECK (tipo IN ('entrada','saida')),
                    UNIQUE (nome, tipo)
                );
                CREATE TABLE IF NOT EXISTS lancamentos (
                    id INTEGER PRIMARY KEY,
                    data TEXT NOT NULL,
                    descricao TEXT NOT NULL,
                    valor REAL NOT NULL CHECK (valor > 0),
                    tipo TEXT NOT NULL CHECK (tipo IN ('entrada','saida')),
                    categoria_id INTEGER NOT NULL REFERENCES categorias(id),
                    origem TEXT NOT NULL DEFAULT 'manual',
                    criado_em TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                );
                CREATE INDEX IF NOT EXISTS idx_lanc_data ON lancamentos(data);
                CREATE TABLE IF NOT EXISTS regras (
                    id INTEGER PRIMARY KEY,
                    padrao TEXT NOT NULL UNIQUE,
                    categoria_id INTEGER NOT NULL REFERENCES categorias(id) ON DELETE CASCADE
                );
                """
            )
            if con.execute("SELECT COUNT(*) FROM categorias").fetchone()[0] == 0:
                con.executemany(
                    "INSERT INTO categorias (nome, tipo) VALUES (?, ?)",
                    CATEGORIAS_INICIAIS,
                )
            colunas = {r[1] for r in con.execute("PRAGMA table_info(lancamentos)")}
            if "chave_importacao" not in colunas:
                con.execute("ALTER TABLE lancamentos ADD COLUMN chave_importacao TEXT")
            con.execute(
                "CREATE UNIQUE INDEX IF NOT EXISTS idx_lanc_chave ON lancamentos(chave_importacao)"
            )
            con.execute(
                "INSERT OR IGNORE INTO categorias (nome, tipo) VALUES ('Rendimentos', 'entrada')"
            )
            if con.execute("PRAGMA user_version").fetchone()[0] < 2:
                # a 1ª versão importava também os agendados (futuros). Só nela: depois disso, data posterior à
                # criação é normal (compra anotada que o extrato trouxe dias depois, data corrigida à mão)
                con.execute(
                    "DELETE FROM lancamentos WHERE origem != 'manual'"
                    " AND chave_importacao IS NOT NULL AND data > date(criado_em, '-3 hours')"
                )
                self._migrar_v2(con)
                con.execute("PRAGMA user_version = 2")
            if con.execute("PRAGMA user_version").fetchone()[0] < 3:
                self._migrar_v3(con)
                con.execute("PRAGMA user_version = 3")
            if con.execute("PRAGMA user_version").fetchone()[0] < 4:
                self._migrar_v4(con)
                con.execute("PRAGMA user_version = 4")
            if con.execute("PRAGMA user_version").fetchone()[0] < 5:
                self._sincronizar_regras_padrao(con)
                con.execute("PRAGMA user_version = 5")
            if con.execute("PRAGMA user_version").fetchone()[0] < 6:
                self._migrar_v6(con)
                con.execute("PRAGMA user_version = 6")
            if con.execute("PRAGMA user_version").fetchone()[0] < 7:
                self._migrar_v7(con)
                con.execute("PRAGMA user_version = 7")
            if con.execute("PRAGMA user_version").fetchone()[0] < 8:
                # categoria Jogos (Sony/PlayStation/Steam) e regras vindas da fatura do cartão
                con.execute("INSERT OR IGNORE INTO categorias (nome, tipo) VALUES ('Jogos', 'saida')")
                self._sincronizar_regras_padrao(con)
                con.execute("PRAGMA user_version = 8")
            if con.execute("PRAGMA user_version").fetchone()[0] < 9:
                con.execute("INSERT OR IGNORE INTO categorias (nome, tipo) VALUES ('Mercado Livre', 'saida')")
                self._sincronizar_regras_padrao(con)
                con.execute("PRAGMA user_version = 9")
            if con.execute("PRAGMA user_version").fetchone()[0] < 10:
                # faturas do cartão 2026: categorias Eletrônicos e Mangás e novas regras
                for nome in ("Eletrônicos", "Mangás"):
                    con.execute("INSERT OR IGNORE INTO categorias (nome, tipo) VALUES (?, 'saida')", (nome,))
                self._sincronizar_regras_padrao(con)
                con.execute("PRAGMA user_version = 10")
            if con.execute("PRAGMA user_version").fetchone()[0] < 11:
                # faturas de cartão de crédito (importadas mês a mês)
                con.executescript(
                    """
                    CREATE TABLE IF NOT EXISTS faturas (
                        id INTEGER PRIMARY KEY,
                        banco TEXT NOT NULL,
                        cartao TEXT NOT NULL,
                        vencimento TEXT NOT NULL,
                        emissao TEXT NOT NULL,
                        total_fatura REAL NOT NULL,
                        total_lancamentos REAL NOT NULL,
                        arquivo TEXT,
                        importado_em TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                        UNIQUE (banco, cartao, vencimento)
                    );
                    CREATE TABLE IF NOT EXISTS fatura_itens (
                        id INTEGER PRIMARY KEY,
                        fatura_id INTEGER NOT NULL REFERENCES faturas(id) ON DELETE CASCADE,
                        data TEXT NOT NULL,
                        descricao TEXT NOT NULL,
                        parcela TEXT NOT NULL DEFAULT '',
                        valor REAL NOT NULL,
                        internacional INTEGER NOT NULL DEFAULT 0,
                        categoria_id INTEGER NOT NULL REFERENCES categorias(id)
                    );
                    CREATE INDEX IF NOT EXISTS idx_fatura_itens ON fatura_itens(fatura_id);
                    """
                )
                self._sincronizar_regras_padrao(con)
                con.execute("PRAGMA user_version = 11")
            if con.execute("PRAGMA user_version").fetchone()[0] < 12:
                # poupança confirmada: transferência para a própria conta com /500 no final
                from importador import POUPANCA, RE_CONTA_POUPANCA
                con.execute("INSERT OR IGNORE INTO categorias (nome, tipo) VALUES (?, 'saida')", (POUPANCA,))
                cid = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = 'saida'", (POUPANCA,)).fetchone()[0]
                for lid, desc in con.execute("SELECT id, descricao FROM lancamentos WHERE tipo = 'saida'").fetchall():
                    if RE_CONTA_POUPANCA.search(desc):
                        con.execute("UPDATE lancamentos SET categoria_id = ?, pessoa = ? WHERE id = ?", (cid, POUPANCA, lid))
                con.execute("PRAGMA user_version = 12")
            if con.execute("PRAGMA user_version").fetchone()[0] < 13:
                self._migrar_v13(con)
                con.execute("PRAGMA user_version = 13")
            if con.execute("PRAGMA user_version").fetchone()[0] < 14:
                con.execute("CREATE TABLE IF NOT EXISTS metas (id INTEGER PRIMARY KEY, nome TEXT NOT NULL,"
                            " alvo REAL NOT NULL, prazo TEXT, inicial REAL NOT NULL DEFAULT 0,"
                            " usar_poupanca INTEGER NOT NULL DEFAULT 1, criada TEXT NOT NULL)")
                con.execute("PRAGMA user_version = 14")
            if con.execute("PRAGMA user_version").fetchone()[0] < 15:
                con.execute("CREATE TABLE IF NOT EXISTS calculadora (id INTEGER PRIMARY KEY, tipo TEXT NOT NULL,"
                            " nome TEXT NOT NULL, valor REAL NOT NULL, dia INTEGER, criado TEXT NOT NULL)")
                con.execute("PRAGMA user_version = 15")
            if con.execute("PRAGMA user_version").fetchone()[0] < 16:
                if "grupo" not in [c[1] for c in con.execute("PRAGMA table_info(calculadora)")]:
                    con.execute("ALTER TABLE calculadora ADD COLUMN grupo TEXT")
                con.execute("PRAGMA user_version = 16")
            if con.execute("PRAGMA user_version").fetchone()[0] < 17:
                self._migrar_v17(con)
                con.execute("PRAGMA user_version = 17")
            if con.execute("PRAGMA user_version").fetchone()[0] < 18:
                # parte (%) de cada transferência para a poupança que vai para a meta
                if "parte" not in [c[1] for c in con.execute("PRAGMA table_info(metas)")]:
                    con.execute("ALTER TABLE metas ADD COLUMN parte REAL NOT NULL DEFAULT 100")
                con.execute("PRAGMA user_version = 18")
            if con.execute("PRAGMA user_version").fetchone()[0] < 19:
                # emoji escolhido pela pessoa para a categoria (vazio = o app escolhe pelo nome)
                if "icone" not in [c[1] for c in con.execute("PRAGMA table_info(categorias)")]:
                    con.execute("ALTER TABLE categorias ADD COLUMN icone TEXT")
                con.execute("PRAGMA user_version = 19")
            if con.execute("PRAGMA user_version").fetchone()[0] < 20:
                # entradas e saídas que a pessoa espera num dia que ainda não chegou (Calendário)
                con.execute("CREATE TABLE IF NOT EXISTS previstos (id INTEGER PRIMARY KEY, data TEXT NOT NULL,"
                            " descricao TEXT NOT NULL, valor REAL NOT NULL, tipo TEXT NOT NULL,"
                            " categoria TEXT NOT NULL DEFAULT '', conta_id INTEGER)")
                con.execute("PRAGMA user_version = 20")
            if con.execute("PRAGMA user_version").fetchone()[0] < 21:
                self._migrar_v21(con)
                con.execute("PRAGMA user_version = 21")
            if con.execute("PRAGMA user_version").fetchone()[0] < 22:
                # escolha da pessoa: 1 = conta fixa, 0 = dia a dia, vazio = o app decide
                if "fixa" not in [r[1] for r in con.execute("PRAGMA table_info(lancamentos)")]:
                    con.execute("ALTER TABLE lancamentos ADD COLUMN fixa INTEGER")
                con.execute("PRAGMA user_version = 22")
            if con.execute("PRAGMA user_version").fetchone()[0] < 23:
                self._migrar_v23(con)
            self._sincronizar_comunidade(con)

    def _migrar_v23(self, con):
        """Passa o dinheiro de REAL para centavos inteiros. Antes guarda uma cópia do banco como estava; ou muda
        tudo ou não muda nada."""
        con.commit()
        if any(con.execute(f"SELECT 1 FROM {t} LIMIT 1").fetchone() for t in DINHEIRO):
            self._copiar_antes(con, "antes-dos-centavos")
        con.execute("BEGIN IMMEDIATE")
        # a mudança de formato não é uma alteração da pessoa: a sincronização não pode achar que tudo mudou agora
        marcas = con.execute("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'alteracoes'").fetchone()
        if marcas:
            con.execute("CREATE TEMP TABLE marcas_antes AS SELECT * FROM alteracoes")
        for tabela, colunas in DINHEIRO.items():
            feitas = {r[1] for r in con.execute(f"PRAGMA table_xinfo({tabela})")}
            for c in colunas:
                novo = f"{c}_centavos"
                if novo in feitas:
                    continue
                regra = f" CHECK ({novo} > 0)" if tabela == "lancamentos" else \
                    f" CHECK ({novo} >= 0)" if tabela == "orcamento" else ""
                con.execute(f"ALTER TABLE {tabela} ADD COLUMN {novo} INTEGER{regra}")
                valor = f"CAST(ROUND({c} * 100) AS INTEGER)"
                con.execute(f"UPDATE {tabela} SET {novo} = " +
                            (f"MAX({valor}, 1)" if tabela == "lancamentos" else valor))
                con.execute(f"ALTER TABLE {tabela} DROP COLUMN {c}")
                con.execute(f"ALTER TABLE {tabela} ADD COLUMN {c} REAL GENERATED ALWAYS AS ({novo} / 100.0) VIRTUAL")
        if marcas:
            con.execute("DELETE FROM alteracoes")
            con.execute("INSERT INTO alteracoes SELECT * FROM marcas_antes")
            con.execute("DROP TABLE marcas_antes")
        con.execute("PRAGMA user_version = 23")
        con.commit()

    def _copiar_antes(self, con, nome):
        """Cópia do banco ao lado dele, cifrada se o perfil tem senha."""
        destino = self.caminho.with_name(f"{self.caminho.stem}-{nome}.db")
        if self.chave:
            import cofre
            cofre.gravar(destino, con.serialize(), self.chave)
        else:
            copia = sqlite3.connect(destino)
            try:
                con.backup(copia)
            finally:
                copia.close()

    def _migrar_v17(self, con):
        """Nomes de categoria começam com letra maiúscula ('cabeleireiro' → 'Cabeleireiro')."""
        for cid, nome, tipo in con.execute("SELECT id, nome, tipo FROM categorias").fetchall():
            novo = maiuscula(nome)
            if novo == nome:
                continue
            if con.execute("SELECT 1 FROM categorias WHERE nome = ? AND tipo = ?", (novo, tipo)).fetchone():
                continue  # já existe uma igual com maiúscula: deixa como está
            con.execute("UPDATE categorias SET nome = ? WHERE id = ?", (novo, cid))
            self._renomear_nas_fixas(con, nome, novo)

    def _renomear_nas_fixas(self, con, antigo, novo):
        linha = con.execute("SELECT valor FROM config WHERE chave = 'categorias_fixas'").fetchone()
        if not linha:
            return
        nomes = json.loads(linha[0])
        if antigo in nomes:
            nomes = sorted(novo if n == antigo else n for n in nomes)
            con.execute("UPDATE config SET valor = ? WHERE chave = 'categorias_fixas'",
                        (json.dumps(nomes, ensure_ascii=False),))

    def _tirar_das_fixas(self, con, nome):
        linha = con.execute("SELECT valor FROM config WHERE chave = 'categorias_fixas'").fetchone()
        if linha and nome in json.loads(linha[0]):
            con.execute("UPDATE config SET valor = ? WHERE chave = 'categorias_fixas'",
                        (json.dumps([n for n in json.loads(linha[0]) if n != nome], ensure_ascii=False),))

    @staticmethod
    def _contas_em_aberto(con, categoria):
        """Nomes das contas a pagar dessa categoria que ainda têm algum mês sem pagar."""
        pagos = {r[0] for r in con.execute("SELECT chave FROM config WHERE chave GLOB 'pago_*'")}
        abertas = []
        for chave, valor in con.execute("SELECT chave, valor FROM config WHERE chave GLOB 'pagar_*'"):
            conta = json.loads(valor)
            if conta.get("categoria") != categoria:
                continue
            ano, mes = int(conta["vencimento"][:4]), int(conta["vencimento"][5:7])
            meses = (divmod(ano * 12 + mes - 1 + k, 12) for k in range(conta["vezes"] or 0))
            if not conta["vezes"] or any(f"pago_{chave[6:]}_{a:04d}-{m + 1:02d}" not in pagos for a, m in meses):
                abertas.append(conta["nome"])
        return sorted(abertas)

    def _renomear_nas_contas(self, con, antigo, novo):
        """Contas a pagar e o que foi anotado no calendário guardam o nome da categoria."""
        con.execute("UPDATE previstos SET categoria = ? WHERE categoria = ?", (novo, antigo))
        for chave, valor in list(con.execute("SELECT chave, valor FROM config WHERE chave GLOB 'pagar_*'")):
            conta = json.loads(valor)
            if conta.get("categoria") == antigo:
                conta["categoria"] = novo
                con.execute("UPDATE config SET valor = ? WHERE chave = ?",
                            (json.dumps(conta, ensure_ascii=False, sort_keys=True), chave))

    def _migrar_v13(self, con):
        """Contas (um banco/conta por extrato), conta de cada lançamento e par das transferências entre contas."""
        con.execute("CREATE TABLE IF NOT EXISTS contas (id INTEGER PRIMARY KEY, nome TEXT UNIQUE NOT NULL,"
                    " banco TEXT NOT NULL DEFAULT '', numero TEXT NOT NULL DEFAULT '', saldo REAL, saldo_data TEXT)")
        colunas = {r[1] for r in con.execute("PRAGMA table_info(lancamentos)")}
        if "conta_id" not in colunas:
            con.execute("ALTER TABLE lancamentos ADD COLUMN conta_id INTEGER REFERENCES contas(id)")
        if "par_id" not in colunas:  # transferência entre contas: id do lançamento do outro lado
            con.execute("ALTER TABLE lancamentos ADD COLUMN par_id INTEGER")
        for (origem,) in con.execute("SELECT DISTINCT origem FROM lancamentos WHERE origem != 'manual'").fetchall():
            con.execute("INSERT OR IGNORE INTO contas (nome, banco) VALUES (?, ?)", (origem, origem))
            cid = con.execute("SELECT id FROM contas WHERE nome = ?", (origem,)).fetchone()[0]
            con.execute("UPDATE lancamentos SET conta_id = ? WHERE origem = ?", (cid, origem))

    # ---------- Metas ----------
    def listar_metas(self):
        with self._conexao() as con:
            return [dict(r) for r in con.execute("SELECT * FROM metas ORDER BY prazo IS NULL, prazo, id")]

    def salvar_meta(self, nome, alvo, prazo=None, inicial=0.0, usar_poupanca=True, meta_id=None, parte=100.0):
        nome = (nome or "").strip()
        if not nome:
            raise ValueError("Dê um nome para a meta.")
        if not alvo or alvo <= 0:
            raise ValueError("O valor da meta precisa ser maior que zero.")
        valores = (nome, centavos(alvo), prazo.isoformat() if prazo else None,
                   centavos(inicial or 0), 1 if usar_poupanca else 0,
                   max(0.0, min(100.0, round(float(100 if parte is None else parte), 1))))
        from importador import normalizar_texto
        with self._conexao() as con:
            todas = con.execute("SELECT id, nome FROM metas").fetchall()
            # só ao criar ou trocar o nome: repetidas que já existiam continuam podendo ser mexidas
            mesmo = any(i == meta_id and normalizar_texto(d) == normalizar_texto(nome) for i, d in todas)
            for outra, dele in [] if mesmo else todas:
                if outra != meta_id and normalizar_texto(dele) == normalizar_texto(nome):
                    raise ValueError(f"A meta '{dele}' já existe. Escolha outro nome.")
            if meta_id:
                con.execute("UPDATE metas SET nome=?, alvo_centavos=?, prazo=?, inicial_centavos=?, usar_poupanca=?, parte=? WHERE id=?",
                            valores + (meta_id,))
                return meta_id
            return con.execute("INSERT INTO metas (nome, alvo_centavos, prazo, inicial_centavos, usar_poupanca, parte, criada)"
                               " VALUES (?, ?, ?, ?, ?, ?, ?)", valores + (date.today().isoformat(),)).lastrowid

    def excluir_meta(self, meta_id):
        with self._conexao() as con:
            con.execute("DELETE FROM metas WHERE id = ?", (meta_id,))

    # ---------- Calculadora (saldo x contas do mês) ----------
    TIPOS_CALC = ("saldo", "conta", "destino")
    GRUPOS_DESTINO = ("Reserva", "Gasto extra")

    def listar_calculadora(self):
        with self._conexao() as con:
            return [dict(r) for r in con.execute(
                "SELECT * FROM calculadora ORDER BY tipo, dia IS NULL, dia, id")]

    def salvar_item_calculadora(self, tipo, nome, valor, dia=None, item_id=None, grupo=None):
        if tipo not in self.TIPOS_CALC:
            raise ValueError("Tipo inválido.")
        nome = (nome or "").strip()
        if not nome:
            raise ValueError("Dê um nome, por exemplo " + {"saldo": "Salário.", "conta": "Aluguel.", "destino": "Reserva de emergência."}[tipo])
        if valor is None or valor <= 0:
            raise ValueError("O valor precisa ser maior que zero.")
        if dia is not None and not 1 <= int(dia) <= 31:
            raise ValueError("O dia do vencimento vai de 1 a 31.")
        if tipo == "destino":
            grupo = grupo if grupo in self.GRUPOS_DESTINO else self.GRUPOS_DESTINO[0]
        else:
            grupo = None
        valores = (tipo, nome, centavos(valor), int(dia) if dia else None, grupo)
        with self._conexao() as con:
            if item_id:
                con.execute("UPDATE calculadora SET tipo=?, nome=?, valor_centavos=?, dia=?, grupo=? WHERE id=?",
                            valores + (item_id,))
                return item_id
            return con.execute("INSERT INTO calculadora (tipo, nome, valor_centavos, dia, grupo, criado)"
                               " VALUES (?, ?, ?, ?, ?, ?)",
                               valores + (date.today().isoformat(),)).lastrowid

    # ---------- Previstos (Calendário) ----------
    def listar_previstos(self, conta_id=None):
        """Entradas e saídas que a pessoa colocou no calendário para dias que ainda não chegaram."""
        sql, args = "SELECT * FROM previstos", ()
        if conta_id:
            sql, args = sql + " WHERE conta_id = ?", (conta_id,)
        with self._conexao() as con:
            linhas = [dict(r) for r in con.execute(sql + " ORDER BY data, id", args)]
            separados = {r[0] for r in con.execute("SELECT chave FROM config WHERE chave GLOB 'separado_*'")}
        for l in linhas:
            l["data"] = date.fromisoformat(l["data"])
            l["separado"] = _chave_separado(l) in separados
        return linhas

    def salvar_previsto(self, data_, descricao, valor, tipo, categoria="", conta_id=None, previsto_id=None):
        descricao = (descricao or "").strip()
        if not descricao:
            raise ValueError("Diga o que é, por exemplo: Salário, Conta de luz, Presente.")
        if valor is None or float(valor) <= 0:
            raise ValueError("O valor precisa ser maior que zero.")
        if tipo not in TIPOS:
            raise ValueError("Tipo inválido.")
        valores = (data_.isoformat(), descricao, centavos(valor), tipo, categoria or "", conta_id)
        with self._conexao() as con:
            if previsto_id:
                con.execute("UPDATE previstos SET data=?, descricao=?, valor_centavos=?, tipo=?, categoria=?, conta_id=?"
                            " WHERE id=?", valores + (previsto_id,))
                return previsto_id
            return con.execute("INSERT INTO previstos (data, descricao, valor_centavos, tipo, categoria, conta_id)"
                               " VALUES (?, ?, ?, ?, ?, ?)", valores).lastrowid

    def excluir_previsto(self, previsto_id):
        with self._conexao() as con:
            con.execute("DELETE FROM previstos WHERE id = ?", (previsto_id,))

    def excluir_item_calculadora(self, item_id):
        with self._conexao() as con:
            con.execute("DELETE FROM calculadora WHERE id = ?", (item_id,))

    def ajustes_falta(self, ano, mes):
        """O que a pessoa desmarcou ou corrigiu na lista "Falta pagar" do mês."""
        a = json.loads(self.obter_config(f"falta_{ano}-{mes:02d}") or "{}")
        lembra = json.loads(self.obter_config("falta_lembra") or "{}")
        return {**a, "lembra": lembra} if lembra else a

    def definir_ajustes_falta(self, ano, mes, ajustes):
        mes_ = {k: v for k, v in ajustes.items() if k != "lembra"}
        self.definir_config(f"falta_{ano}-{mes:02d}", json.dumps(mes_, ensure_ascii=False))

    def marcar_falta(self, ano, mes, item, marcado):
        """Marcar ou desmarcar uma linha do que falta. Conta que se repete: o app lembra nos outros meses."""
        a = self.ajustes_falta(ano, mes)
        tirados, marcados = set(a.get("tirados", [])), set(a.get("marcados", []))
        (tirados if marcado else marcados).discard(item["chave"])
        (marcados if marcado else tirados).add(item["chave"])
        self.definir_ajustes_falta(ano, mes, {**a, "tirados": sorted(tirados), "marcados": sorted(marcados)})
        if item.get("conta"):
            lembra = {**a.get("lembra", {}), item["conta"]: bool(marcado)}
            self.definir_config("falta_lembra", json.dumps(lembra, ensure_ascii=False))

    # ---------- Contas fixas ----------
    def categorias_fixas(self):
        from insights import FIXAS_PADRAO
        salvo = self.obter_config("categorias_fixas")
        return tuple(json.loads(salvo)) if salvo else FIXAS_PADRAO

    def definir_categorias_fixas(self, nomes):
        self.definir_config("categorias_fixas", json.dumps(sorted(nomes), ensure_ascii=False))

    # ---------- Contas ----------
    def listar_contas(self):
        with self._conexao() as con:
            return [dict(r) for r in con.execute(
                "SELECT c.*, (SELECT COUNT(*) FROM lancamentos l WHERE l.conta_id = c.id) AS lancamentos"
                " FROM contas c ORDER BY c.nome")]

    def conta_do_extrato(self, banco, numero=""):
        """Conta já cadastrada para este banco/número (ou None). Uma conta antiga sem número do mesmo banco
        é reaproveitada, para que extratos importados antes das contas continuem na mesma."""
        numero = (numero or "").strip()
        with self._conexao() as con:
            if numero:
                r = con.execute("SELECT id FROM contas WHERE banco = ? AND numero = ?", (banco, numero)).fetchone()
                if r:
                    return r[0]
            r = con.execute("SELECT id FROM contas WHERE banco = ? AND numero = '' ORDER BY id", (banco,)).fetchone()
            if r:
                return r[0]
            if not numero:  # sem número: se o banco só tem uma conta, é ela
                rs = con.execute("SELECT id FROM contas WHERE banco = ?", (banco,)).fetchall()
                if len(rs) == 1:
                    return rs[0][0]
        return None

    def nome_sugerido_conta(self, banco, numero=""):
        nomes = {c["nome"] for c in self.listar_contas()}
        nome = banco or "Conta"
        if nome in nomes and numero:
            nome = f"{banco} final {numero[-4:]}"
        base, i = nome, 2
        while nome in nomes:
            nome, i = f"{base} {i}", i + 1
        return nome

    def criar_conta(self, nome, banco="", numero=""):
        nome = (nome or "").strip()
        if not nome:
            raise ValueError("Dê um nome para a conta.")
        with self._conexao() as con:
            if con.execute("SELECT 1 FROM contas WHERE nome = ?", (nome,)).fetchone():
                raise ValueError(f"Já existe uma conta chamada {nome}.")
            return con.execute("INSERT INTO contas (nome, banco, numero) VALUES (?, ?, ?)",
                               (nome, banco or "", (numero or "").strip())).lastrowid

    def renomear_conta(self, conta_id, nome):
        nome = (nome or "").strip()
        if not nome:
            raise ValueError("Dê um nome para a conta.")
        with self._conexao() as con:
            if con.execute("SELECT 1 FROM contas WHERE nome = ? AND id != ?", (nome, conta_id)).fetchone():
                raise ValueError(f"Já existe uma conta chamada {nome}.")
            con.execute("UPDATE contas SET nome = ? WHERE id = ?", (nome, conta_id))

    def preparar_conta(self, conta_id, numero="", saldo=None, saldo_data=None):
        """Depois de importar: guarda o número (se a conta não tinha) e o saldo informado no extrato."""
        if saldo is not None and saldo_data:
            self._guardar_saldo(conta_id, saldo, saldo_data)
        with self._conexao() as con:
            if numero:
                con.execute("UPDATE contas SET numero = ? WHERE id = ? AND numero = ''", (numero.strip(), conta_id))
            if saldo is not None and saldo_data:
                con.execute("UPDATE contas SET saldo_centavos = ?, saldo_data = ? WHERE id = ?"
                            " AND (saldo_data IS NULL OR saldo_data <= ?)",
                            (centavos(saldo), saldo_data, conta_id, saldo_data))

    def definir_saldo_conta(self, conta_id, saldo, saldo_data):
        """Saldo informado à mão (ex.: o que aparece hoje no app do banco). Vale mesmo se for mais antigo
        que o do último extrato: a pessoa está corrigindo."""
        self._guardar_saldo(conta_id, saldo, saldo_data)
        with self._conexao() as con:
            con.execute("UPDATE contas SET saldo_centavos = ?, saldo_data = ? WHERE id = ?",
                        (centavos(saldo), saldo_data, conta_id))

    def _guardar_saldo(self, conta_id, saldo, saldo_data):
        """Histórico dos saldos de cada conta, para conferir se os lançamentos fecham com o banco."""
        chave = conferencia.CHAVE.format(conta_id)
        guardado = self.obter_config(chave)
        if guardado is None:  # o saldo que a conta já tinha é o primeiro ponto
            with self._conexao() as con:
                r = con.execute("SELECT saldo, saldo_data FROM contas WHERE id = ?", (conta_id,)).fetchone()
            if r and r[0] is not None and r[1]:
                guardado = conferencia.guardar(None, r[1], r[0])
        self.definir_config(chave, conferencia.guardar(guardado, saldo_data, saldo))

    def conferir_saldo(self, conta_id):
        return conferencia.conferir(self.obter_config(conferencia.CHAVE.format(conta_id)),
                                    self.listar_lancamentos(), conta_id)

    def excluir_conta(self, conta_id):
        """Só apaga a conta; os lançamentos continuam, sem conta."""
        with self._conexao() as con:
            con.execute("UPDATE lancamentos SET conta_id = NULL WHERE conta_id = ?", (conta_id,))
            con.execute("DELETE FROM contas WHERE id = ?", (conta_id,))

    def ja_importadas(self, chaves, chaves_antigas, conta_id):
        """Chaves (novas) das transações que já estão no banco. Considera também a chave antiga, sem conta,
        dos extratos importados antes da versão com contas, quando o lançamento é da mesma conta."""
        existentes = self.chaves_existentes(chaves)
        if not chaves_antigas:
            return existentes
        with self._conexao() as con:
            marc = ",".join("?" * len(chaves_antigas))
            antigas = {r[0] for r in con.execute(
                f"SELECT chave_importacao FROM lancamentos WHERE chave_importacao IN ({marc})"
                " AND (conta_id IS NULL OR conta_id = ?)", list(chaves_antigas) + [conta_id])}
        return existentes | {n for n, a in zip(chaves, chaves_antigas) if a in antigas}

    # ---------- A mesma compra lançada duas vezes ----------
    def ja_com_outro_nome(self, transacoes, conta_id, exatas, vistos=()):
        """Índices das transações do arquivo que já estão no app com a descrição escrita de outro jeito.
        `vistos`: as de outros arquivos da mesma importação, que ainda não foram gravadas."""
        with self._conexao() as con:
            existentes = [dict(r) for r in con.execute(
                "SELECT data, descricao, valor, tipo FROM lancamentos WHERE chave_importacao IS NOT NULL"
                " AND (conta_id IS NULL OR conta_id IS ?)", (conta_id,))]
        existentes += [{"data": t.data.isoformat(), "descricao": t.descricao, "valor": abs(t.valor),
                        "tipo": "entrada" if t.valor > 0 else "saida"} for t in vistos]
        return repetidos.ja_no_app([(t.data, t.descricao, t.valor) for t in transacoes], existentes, exatas,
                                   so_pelo_nome=conta_id is None)

    def conta_com_os_mesmos(self, transacoes):
        """A conta que já tem pelo menos metade (e no mínimo 3) dos lançamentos do arquivo, por dia e valor.
        Serve para não criar outra conta, e duplicar tudo, quando o arquivo não diz qual é."""
        if not transacoes:
            return None
        with self._conexao() as con:
            linhas = con.execute("SELECT conta_id, data, valor, tipo FROM lancamentos"
                                 " WHERE conta_id IS NOT NULL AND chave_importacao IS NOT NULL").fetchall()
        do_arquivo = Counter((t.data.isoformat(), round(abs(t.valor), 2), "entrada" if t.valor > 0 else "saida")
                             for t in transacoes)
        por_conta = {}
        for c, data_, valor, tipo in linhas:
            por_conta.setdefault(c, Counter())[(data_, round(valor, 2), tipo)] += 1
        achados = {c: sum((do_arquivo & tem).values()) for c, tem in por_conta.items()}
        melhor = max(achados, key=achados.get, default=None)
        if melhor is None or achados[melhor] < 3 or achados[melhor] * 2 < len(transacoes):
            return None
        return melhor

    def conferir_extrato(self, arquivos, conta_id):
        """O app contra os arquivos do extrato de uma conta (ver conferencia.extrato). None se a conta é nova."""
        if conta_id is None:
            return None
        with self._conexao() as con:
            lancs = [dict(r) for r in con.execute(
                "SELECT l.id, l.data, l.descricao, l.valor, l.tipo, l.conta_id, c.nome AS categoria,"
                " l.chave_importacao IS NOT NULL AS importado FROM lancamentos l"
                " JOIN categorias c ON c.id = l.categoria_id WHERE l.conta_id IS NULL OR l.conta_id = ?",
                (conta_id,))]
        return conferencia.extrato(arquivos, lancs, conta_id)

    def repetidos(self):
        """Grupos de lançamentos que parecem a mesma compra (a pessoa confirma antes de apagar)."""
        return repetidos.achar(self.listar_lancamentos(),
                               json.loads(self.obter_config("repetidos_ok", "[]")))

    def nao_sao_repetidos(self, ids):
        ja = set(json.loads(self.obter_config("repetidos_ok", "[]")))
        self.definir_config("repetidos_ok", json.dumps(sorted(ja | set(ids))))

    def apagar_copias(self, grupo):
        """Fica um de cada grupo: de preferência o que já tem categoria certa, senão o mais antigo."""
        fica = next((x for x in grupo if x["categoria"] not in ("Outras despesas", "Outras receitas", "PIX")),
                    grupo[0])
        self.excluir_lancamentos([x["id"] for x in grupo if x["id"] != fica["id"]])

    # ---------- Transferências entre as próprias contas ----------
    def transferencias_entre_contas(self, dias=2):
        """Pares (saída, entrada) de mesmo valor entre contas diferentes, com até `dias` de diferença,
        que ainda não foram confirmados nem descartados. A pessoa confirma antes de sair dos totais."""
        descartados = set(json.loads(self.obter_config("pares_descartados", "[]")))
        with self._conexao() as con:
            linhas = [dict(r) for r in con.execute(
                "SELECT l.id, l.data, l.descricao, l.valor, l.tipo, l.conta_id, l.forma, ct.nome AS conta"
                " FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id"
                " JOIN contas ct ON ct.id = l.conta_id"
                " WHERE l.par_id IS NULL AND c.interna = 0"
                " AND COALESCE(l.forma, 'Outros') IN ('PIX', 'Transferência', 'Outros')")]
        entradas = {}
        for l in linhas:
            if l["tipo"] == "entrada":
                entradas.setdefault(round(l["valor"], 2), []).append(l)
        pares, usados = [], set()
        for s in sorted((l for l in linhas if l["tipo"] == "saida"), key=lambda l: (l["data"], l["id"])):
            ds = date.fromisoformat(s["data"])
            for e in entradas.get(round(s["valor"], 2), []):
                if (e["id"] in usados or e["conta_id"] == s["conta_id"]
                        or s["id"] in descartados or e["id"] in descartados):
                    continue
                if abs((date.fromisoformat(e["data"]) - ds).days) <= dias:
                    pares.append((s, e))
                    usados.add(e["id"])
                    break
        return pares

    def confirmar_transferencia(self, saida_id, entrada_id):
        with self._conexao() as con:
            cat_int = {r[1]: r[0] for r in con.execute("SELECT id, tipo FROM categorias WHERE nome = ?",
                                                        (CATEGORIA_INTERNA,))}
            con.execute("UPDATE lancamentos SET categoria_id = ?, par_id = ?, forma = COALESCE(NULLIF(forma, 'Outros'),"
                        " 'Transferência') WHERE id = ?", (cat_int["saida"], entrada_id, saida_id))
            con.execute("UPDATE lancamentos SET categoria_id = ?, par_id = ?, forma = COALESCE(NULLIF(forma, 'Outros'),"
                        " 'Transferência') WHERE id = ?", (cat_int["entrada"], saida_id, entrada_id))

    def descartar_transferencia(self, saida_id, entrada_id):
        """Nenhum dos dois lados volta a ser oferecido como transferência."""
        descartados = json.loads(self.obter_config("pares_descartados", "[]"))
        descartados += [saida_id, entrada_id]
        self.definir_config("pares_descartados", json.dumps(descartados))

    def desfazer_transferencia(self, lancamento_id):
        """Volta os dois lados de uma transferência confirmada para a categoria sugerida."""
        with self._conexao() as con:
            r = con.execute("SELECT par_id FROM lancamentos WHERE id = ?", (lancamento_id,)).fetchone()
            ids = [lancamento_id] + ([r[0]] if r and r[0] else [])
            for lid in ids:
                desc, tipo = con.execute("SELECT descricao, tipo FROM lancamentos WHERE id = ?", (lid,)).fetchone()
                con.execute("UPDATE lancamentos SET par_id = NULL, categoria_id = ? WHERE id = ?",
                            (self._sugerir(con, desc, tipo, ignorar_internos=True, pelo_nome=False), lid))

    def _migrar_v7(self, con):
        """Categoria "Provável poupança" (conta nos totais) e tabelas de orçamento."""
        from importador import PROVAVEL_POUPANCA, classificar_forma

        con.execute("INSERT OR IGNORE INTO categorias (nome, tipo) VALUES (?, 'saida')", (PROVAVEL_POUPANCA,))
        cid = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = 'saida'",
                          (PROVAVEL_POUPANCA,)).fetchone()[0]
        genericas = "('Outras despesas', 'PIX')"
        for lid, desc, tipo, cat in con.execute(
            "SELECT l.id, l.descricao, l.tipo, c.nome FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id"
            " WHERE l.forma = 'Transferência'"
        ).fetchall():
            forma, pessoa = classificar_forma(desc)
            if pessoa == PROVAVEL_POUPANCA:
                con.execute("UPDATE lancamentos SET pessoa = ? WHERE id = ?", (pessoa, lid))
                if tipo == "saida" and cat in ("Outras despesas", "PIX"):
                    con.execute("UPDATE lancamentos SET categoria_id = ? WHERE id = ?", (cid, lid))
        con.executescript(
            """
            CREATE TABLE IF NOT EXISTS orcamento (
                categoria_id INTEGER PRIMARY KEY REFERENCES categorias(id) ON DELETE CASCADE,
                valor REAL NOT NULL CHECK (valor >= 0)
            );
            CREATE TABLE IF NOT EXISTS orcamento_historico (
                id INTEGER PRIMARY KEY,
                categoria_id INTEGER NOT NULL REFERENCES categorias(id) ON DELETE CASCADE,
                valor_anterior REAL,
                valor_novo REAL,
                alterado_em TEXT NOT NULL DEFAULT (datetime('now', '-3 hours'))
            );
            """
        )

    # ---------- Orçamento ----------
    def obter_orcamento(self):
        """{categoria_id: valor mensal}."""
        with self._conexao() as con:
            return {r[0]: r[1] for r in con.execute("SELECT categoria_id, valor FROM orcamento")}

    def salvar_orcamento(self, valores):
        """valores: {categoria_id: valor ou None}. None/0 remove. Registra cada mudança no histórico.
        Retorna quantas categorias mudaram."""
        atual = self.obter_orcamento()
        mudou = 0
        with self._conexao() as con:
            for cid, novo in valores.items():
                novo = round(float(novo), 2) if novo else None
                antes = atual.get(cid)
                if (antes or None) == novo:
                    continue
                if novo is None:
                    con.execute("DELETE FROM orcamento WHERE categoria_id = ?", (cid,))
                else:
                    con.execute(
                        "INSERT INTO orcamento (categoria_id, valor_centavos) VALUES (?, ?)"
                        " ON CONFLICT(categoria_id) DO UPDATE SET valor_centavos = excluded.valor_centavos",
                        (cid, centavos(novo)))
                con.execute(
                    "INSERT INTO orcamento_historico (categoria_id, valor_anterior_centavos, valor_novo_centavos)"
                    " VALUES (?, ?, ?)", (cid, centavos(antes), centavos(novo)))
                mudou += 1
            con.execute(
                "INSERT INTO config (chave, valor) VALUES ('orcamento_visto', '1')"
                " ON CONFLICT(chave) DO UPDATE SET valor = '1'")
        return mudou

    def historico_orcamento(self):
        with self._conexao() as con:
            return [dict(r) for r in con.execute(
                "SELECT h.alterado_em, c.nome AS categoria, h.valor_anterior, h.valor_novo"
                " FROM orcamento_historico h JOIN categorias c ON c.id = h.categoria_id"
                " ORDER BY h.id DESC")]

    def orcamento_visto(self):
        """True depois que a pessoa salvou o orçamento ou escolheu pular."""
        with self._conexao() as con:
            return con.execute("SELECT 1 FROM config WHERE chave = 'orcamento_visto'").fetchone() is not None

    def pular_orcamento(self):
        with self._conexao() as con:
            con.execute(
                "INSERT INTO config (chave, valor) VALUES ('orcamento_visto', '1')"
                " ON CONFLICT(chave) DO UPDATE SET valor = '1'")

    SEGREDOS = ("sinc_senha", "sinc_google")  # ficam trancados com o usuário do Windows (segredo.py)

    def obter_config(self, chave, padrao=None):
        with self._conexao() as con:
            r = con.execute("SELECT valor FROM config WHERE chave = ?", (chave,)).fetchone()
        if r and chave in self.SEGREDOS:
            return segredo.abrir(r[0])
        return r[0] if r else padrao

    def proteger_segredos(self):
        """Tranca o que as versões até 1.64 gravaram legível."""
        if not segredo.disponivel():
            return
        with self._conexao() as con:
            linhas = [(r[0], r[1]) for r in con.execute(
                "SELECT chave, valor FROM config WHERE chave IN (?, ?)", self.SEGREDOS)]
        for chave, valor in linhas:
            if valor and not valor.startswith(segredo.PREFIXO):
                self.definir_config(chave, valor)

    def definir_config(self, chave, valor):
        if chave in self.SEGREDOS:
            valor = segredo.fechar(str(valor))
        with self._conexao() as con:
            con.execute("INSERT INTO config (chave, valor) VALUES (?, ?)"
                        " ON CONFLICT(chave) DO UPDATE SET valor = excluded.valor", (chave, str(valor)))

    def _migrar_v6(self, con):
        """Transferências entre contas do próprio titular (não contam nos totais) e PIX sem nome."""
        con.execute("CREATE TABLE IF NOT EXISTS config (chave TEXT PRIMARY KEY, valor TEXT NOT NULL)")
        if "interna" not in {r[1] for r in con.execute("PRAGMA table_info(categorias)")}:
            con.execute("ALTER TABLE categorias ADD COLUMN interna INTEGER NOT NULL DEFAULT 0")
        for tipo in TIPOS:
            con.execute("INSERT OR IGNORE INTO categorias (nome, tipo) VALUES (?, ?)", (CATEGORIA_INTERNA, tipo))
        con.execute("UPDATE categorias SET interna = 1 WHERE nome = ?", (CATEGORIA_INTERNA,))
        con.execute(
            "UPDATE lancamentos SET pessoa = 'Desconhecido'"
            " WHERE forma IN ('PIX', 'Transferência') AND (pessoa IS NULL OR pessoa = '')"
        )

    # ---------- Transferências entre contas próprias ----------
    def nomes_internos(self):
        """Nomes tratados como o próprio titular: PIX/transferências para eles não são gasto nem renda."""
        with self._conexao() as con:
            r = con.execute("SELECT valor FROM config WHERE chave = 'nomes_internos'").fetchone()
        return json.loads(r[0]) if r else []

    def _salvar_nomes_internos(self, nomes):
        with self._conexao() as con:
            con.execute(
                "INSERT INTO config (chave, valor) VALUES ('nomes_internos', ?)"
                " ON CONFLICT(chave) DO UPDATE SET valor = excluded.valor",
                (json.dumps(nomes, ensure_ascii=False),),
            )
        return self.aplicar_transferencias_internas()

    def adicionar_nome_interno(self, nome):
        from importador import normalizar_texto

        nome = (nome or "").strip()
        nomes = self.nomes_internos()
        if not nome or normalizar_texto(nome) in {normalizar_texto(n) for n in nomes}:
            return 0
        return self._salvar_nomes_internos(nomes + [nome])

    def remover_nome_interno(self, nome):
        return self._salvar_nomes_internos([n for n in self.nomes_internos() if n != nome])

    def _eh_interno(self, pessoa, internos_norm):
        """Compara sem "de/da/do/dos/das/e": alguns bancos tiram essas palavras do nome no Pix."""
        from importador import normalizar_texto

        def sem_particulas(nome):
            return " ".join(p for p in nome.split() if p not in ("DE", "DA", "DO", "DOS", "DAS", "E"))

        return bool(pessoa) and sem_particulas(normalizar_texto(pessoa)) in {sem_particulas(n) for n in internos_norm}

    def aplicar_transferencias_internas(self):
        """Move PIX/transferências dos nomes internos para "Transferência entre contas" e
        devolve à categoria sugerida os que deixaram de ser internos. Retorna quantos mudaram."""
        from importador import normalizar_texto

        internos = {normalizar_texto(n) for n in self.nomes_internos()}
        mudou = 0
        with self._conexao() as con:
            cat_int = {r[1]: r[0] for r in con.execute("SELECT id, tipo FROM categorias WHERE nome = ?",
                                                        (CATEGORIA_INTERNA,))}
            for lid, desc, tipo, cid, pessoa in con.execute(
                "SELECT id, descricao, tipo, categoria_id, pessoa FROM lancamentos"
                " WHERE forma IN ('PIX', 'Transferência') AND par_id IS NULL"
            ).fetchall():
                if self._eh_interno(pessoa, internos):
                    novo = cat_int.get(tipo)
                elif cid in cat_int.values():
                    novo = self._sugerir(con, desc, tipo, ignorar_internos=True, pelo_nome=False)
                else:
                    continue
                if novo and novo != cid:
                    con.execute("UPDATE lancamentos SET categoria_id = ? WHERE id = ?", (novo, lid))
                    mudou += 1
        return mudou

    def _migrar_v21(self, con):
        """Aplicação e resgate de CDB: categorias próprias, fora dos gastos e da renda. Os lançamentos já
        importados só mudam se estavam onde o app os deixa sozinho (Outras, PIX, Provável poupança)."""
        from importador import APLICACAO, DEPOSITO, RESGATE, categoria_pelo_texto

        ids = {}
        for nome, tipo, fora in ((APLICACAO, "saida", 1), (RESGATE, "entrada", 1), (DEPOSITO, "entrada", 0),
                                 (DEPOSITO, "saida", 0)):
            con.execute("INSERT OR IGNORE INTO categorias (nome, tipo, interna) VALUES (?, ?, ?)",
                        (nome, tipo, fora))
            r = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = ?", (nome, tipo)).fetchone()
            if r:
                ids[nome, tipo] = r[0]
        for lid, desc, tipo in con.execute(
                "SELECT l.id, l.descricao, l.tipo FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id"
                " WHERE l.par_id IS NULL AND c.nome IN"
                " ('Outras despesas', 'Outras receitas', 'PIX', 'Provável poupança')").fetchall():
            chave = (categoria_pelo_texto(desc, tipo), tipo)
            if chave in ids:
                con.execute("UPDATE lancamentos SET categoria_id = ? WHERE id = ?", (ids[chave], lid))

    def investimentos_nos_totais(self):
        from importador import APLICACAO
        with self._conexao() as con:
            r = con.execute("SELECT interna FROM categorias WHERE nome = ? AND tipo = 'saida'",
                            (APLICACAO,)).fetchone()
        return bool(r) and not r[0]

    def definir_investimentos_nos_totais(self, contar):
        """contar=True: aplicação vira gasto e resgate vira renda; False (padrão): ficam fora."""
        from importador import APLICACAO, RESGATE
        with self._conexao() as con:
            con.execute("UPDATE categorias SET interna = ? WHERE nome IN (?, ?)",
                        (0 if contar else 1, APLICACAO, RESGATE))

    def _sincronizar_comunidade(self, con):
        """Acrescenta as regras compartilhadas por outros usuários que chegaram numa versão nova.
        Nunca muda uma escolha da pessoa nem recategoriza o que já foi lançado: só vale para o que
        ainda não tem regra. Cada regra é oferecida uma vez (se a pessoa apagar, não volta)."""
        comunidade = regras_comunidade()
        if not comunidade:
            return
        r = con.execute("SELECT valor FROM config WHERE chave = 'comunidade_aplicadas'").fetchone()
        aplicadas = set(json.loads(r[0])) if r else set()
        novas = [c for c in comunidade if c.get("padrao") and c["padrao"] not in aplicadas]
        if not novas:
            return
        for c in novas:
            tipo = c.get("tipo", "saida")
            nome_cat = maiuscula(c["categoria"])
            con.execute("INSERT OR IGNORE INTO categorias (nome, tipo) VALUES (?, ?)", (nome_cat, tipo))
            cid = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = ?",
                              (nome_cat, tipo)).fetchone()
            if cid:
                con.execute("INSERT INTO regras (padrao, categoria_id, automatica) VALUES (?, ?, 2)"
                            " ON CONFLICT(padrao) DO NOTHING", (c["padrao"], cid[0]))
            aplicadas.add(c["padrao"])
        con.execute("INSERT INTO config (chave, valor) VALUES ('comunidade_aplicadas', ?)"
                    " ON CONFLICT(chave) DO UPDATE SET valor = excluded.valor",
                    (json.dumps(sorted(aplicadas), ensure_ascii=False),))

    def importar_regras(self, dados):
        """Traz regras de um arquivo (o "Compartilhar" do app ou um preparado para a pessoa):
        {"regras": [{padrao, categoria, tipo}], "nomes_internos": [...]}. Cria as categorias que faltam,
        grava as regras como escolhas da pessoa e recategoriza os lançamentos que estavam em Outras ou PIX
        e casam com uma regra nova. Devolve (regras, nomes, lancamentos mudados)."""
        regras = [r for r in dados.get("regras", []) if r.get("padrao") and r.get("categoria")]
        with self._conexao() as con:
            antes = dict(con.execute("SELECT id, categoria_id FROM lancamentos").fetchall())
        n_regras = 0
        for r in regras:
            tipo = r.get("tipo", "saida")
            nome = maiuscula(r["categoria"].strip())
            cid = self.achar_categoria(nome, tipo)
            if cid is None:
                cid = self.criar_categoria(nome, tipo, r.get("icone"))
            self.criar_regra(r["padrao"], cid)
            n_regras += 1
        n_nomes = 0
        for n in dados.get("nomes_internos", []):
            novos = {x.lower() for x in self.nomes_internos()}
            if n.strip() and n.strip().lower() not in novos:
                self.adicionar_nome_interno(n)
                n_nomes += 1
        with self._conexao() as con:
            soltas = {r[0] for r in con.execute(
                "SELECT id FROM categorias WHERE nome IN ('Outras despesas', 'Outras receitas', 'PIX')")}
            for lid, desc, tipo, cid in con.execute(
                    "SELECT id, descricao, tipo, categoria_id FROM lancamentos WHERE par_id IS NULL").fetchall():
                if cid not in soltas:
                    continue
                novo = self._sugerir(con, desc, tipo, pelo_nome=False)
                if novo and novo != cid:
                    con.execute("UPDATE lancamentos SET categoria_id = ? WHERE id = ?", (novo, lid))
        self.aplicar_transferencias_internas()
        with self._conexao() as con:
            depois = dict(con.execute("SELECT id, categoria_id FROM lancamentos").fetchall())
        return n_regras, n_nomes, sum(1 for k, v in depois.items() if antes.get(k) != v)

    def regras_para_compartilhar(self):
        """Regras que a pessoa ensinou e que podem ir para outros usuários: só loja -> categoria de gasto.
        Ficam de fora: entradas (salário, nomes de quem pagou), PIX e transferências (nomes de pessoas),
        nomes do titular, categorias internas e as regras que já vêm no app."""
        from importador import classificar_forma, normalizar_texto
        ja_no_app = {p for p, _ in REGRAS_PADRAO} | {c["padrao"] for c in regras_comunidade()}
        excluir_cat = {"PIX", "Poupança", "Provável poupança", "Transferência entre contas", "Outras despesas"}
        internos = [normalizar_texto(n) for n in self.nomes_internos()]
        with self._conexao() as con:
            linhas = con.execute(
                "SELECT r.padrao, c.nome, c.tipo, c.icone FROM regras r JOIN categorias c ON c.id = r.categoria_id"
                " WHERE r.automatica IN (0, 1) AND c.tipo = 'saida' AND COALESCE(c.interna, 0) = 0"
                " ORDER BY c.nome, r.padrao").fetchall()
        saida = []
        for padrao, cat, tipo, icone in linhas:
            padrao = sem_tipo(padrao)
            forma, pessoa = classificar_forma(padrao)
            if (padrao in ja_no_app or cat in excluir_cat or len(padrao.strip("* ")) < 3
                    or forma in ("PIX", "Transferência") or pessoa
                    or any(n and n in padrao for n in internos)):
                continue
            saida.append({"padrao": padrao, "categoria": cat, "tipo": tipo, **({"icone": icone} if icone else {})})
        return saida

    def _sincronizar_regras_padrao(self, con):
        """Grava as regras fixas, descarta escolhas aprendidas que as contrariam e recategoriza."""
        for padrao, nome in REGRAS_PADRAO:
            cid = con.execute("SELECT id FROM categorias WHERE nome = ?", (nome,)).fetchone()
            if cid:
                con.execute(
                    "INSERT INTO regras (padrao, categoria_id, automatica) VALUES (?, ?, 0)"
                    " ON CONFLICT(padrao) DO UPDATE SET categoria_id = excluded.categoria_id, automatica = 0",
                    (padrao, cid[0]),
                )
        fixas = [p for p, _ in REGRAS_PADRAO]
        for rid, padrao in con.execute("SELECT id, padrao FROM regras WHERE automatica = 1").fetchall():
            if any(regra_casa(f, padrao) for f in fixas):
                con.execute("DELETE FROM regras WHERE id = ?", (rid,))
        self._aplicar_regras_fixas(con)

    # ---------- Faturas de cartão ----------
    def _faturas_com_itens(self):
        with self._conexao() as con:
            fats = [dict(r) for r in con.execute("SELECT * FROM faturas ORDER BY vencimento, id")]
            for f in fats:
                f["itens"] = [dict(r) for r in con.execute(
                    "SELECT data, valor, parcela FROM fatura_itens WHERE fatura_id = ?", (f["id"],))]
        return fats

    def faturas_parecidas(self, fatura):
        """Faturas já guardadas que parecem ser esta mesma, com outro final de cartão ou vencimento. A de mesmo
        banco, final e vencimento não entra: essa já é substituída sozinha."""
        novos = [{"data": i.data.isoformat(), "valor": i.valor, "parcela": i.parcela} for i in fatura.itens]
        chave = (fatura.banco, fatura.cartao, fatura.vencimento.isoformat())
        return [f for f in self._faturas_com_itens()
                if (f["banco"], f["cartao"], f["vencimento"]) != chave and repetidos.mesma_fatura(novos, f["itens"])]

    def faturas_repetidas(self):
        """Pares de faturas guardadas quase iguais, para a pessoa conferir."""
        ok = set(json.loads(self.obter_config("faturas_ok", "[]")))
        fats = self._faturas_com_itens()
        return [(a, b) for n, a in enumerate(fats) for b in fats[n + 1:]
                if not (a["id"] in ok and b["id"] in ok) and repetidos.mesma_fatura(a["itens"], b["itens"])]

    def nao_sao_faturas_repetidas(self, ids):
        ja = set(json.loads(self.obter_config("faturas_ok", "[]")))
        self.definir_config("faturas_ok", json.dumps(sorted(ja | set(ids))))

    def anotados_na_fatura(self, itens, dias=3):
        """{posição do item: lançamento anotado à mão que parece ser a mesma compra}."""
        compras = [(n, SimpleNamespace(data=i.data, valor=-i.valor)) for n, i in enumerate(itens) if i.valor > 0]
        return self.parecidos_manuais(compras, dias=dias, qualquer_conta=True)

    def ja_lancado(self, data_, valor, tipo, dias=3):
        """O que já veio de um extrato ou fatura com o mesmo valor, até `dias` de diferença: para avisar antes
        de anotar à mão a mesma compra."""
        de, ate = (data_ - timedelta(days=dias)).isoformat(), (data_ + timedelta(days=dias)).isoformat()
        args = (de, ate, round(abs(valor), 2))
        with self._conexao() as con:
            linhas = [dict(r, onde="extrato") for r in con.execute(
                "SELECT data, descricao, valor FROM lancamentos WHERE chave_importacao IS NOT NULL"
                " AND data BETWEEN ? AND ? AND ABS(valor - ?) < 0.005 AND tipo = ?", args + (tipo,))]
            if tipo == "saida":
                linhas += [dict(r, onde="fatura") for r in con.execute(
                    "SELECT data, descricao, valor FROM fatura_itens WHERE data BETWEEN ? AND ?"
                    " AND ABS(valor - ?) < 0.005", args)]
        return sorted(linhas, key=lambda x: abs((date.fromisoformat(x["data"]) - data_).days))

    def separar_previsto(self, previsto_id):
        """A pessoa disse que o anotado não é a conta que se repete: as duas voltam a contar."""
        p = next((p for p in self.listar_previstos() if p["id"] == previsto_id), None)
        if p:
            self.definir_config(_chave_separado(p), "1")

    def salvar_fatura(self, fatura, arquivo=None, categorias=None, substituir=()):
        """Grava a fatura (substitui a mesma fatura importada antes). categorias: lista opcional
        de categoria_id na ordem dos itens. Retorna (fatura_id, substituiu)."""
        with self._conexao() as con:
            antiga = con.execute(
                "SELECT id FROM faturas WHERE banco = ? AND cartao = ? AND vencimento = ?",
                (fatura.banco, fatura.cartao, fatura.vencimento.isoformat()),
            ).fetchone()
            anteriores = {}  # mantém categorias que a pessoa já tinha ajustado
            trocadas = list(substituir) + ([antiga[0]] if antiga else [])
            for velha in trocadas:
                for d, desc, parc, v, cid in con.execute(
                    "SELECT data, descricao, parcela, valor, categoria_id FROM fatura_itens WHERE fatura_id = ?",
                    (velha,),
                ):
                    anteriores[(d, desc, parc, round(v, 2))] = cid
                    anteriores.setdefault((d, round(v, 2)), cid)  # outro arquivo escreve o nome de outro jeito
                con.execute("DELETE FROM faturas WHERE id = ?", (velha,))
            cur = con.execute(
                "INSERT INTO faturas (banco, cartao, vencimento, emissao, total_fatura_centavos,"
                " total_lancamentos_centavos, arquivo)"
                " VALUES (?, ?, ?, ?, ?, ?, ?)",
                (fatura.banco, fatura.cartao, fatura.vencimento.isoformat(), fatura.emissao.isoformat(),
                 centavos(fatura.total_fatura), centavos(fatura.total_lancamentos), str(arquivo) if arquivo else None),
            )
            fid = cur.lastrowid
            for n, item in enumerate(fatura.itens):
                cid = categorias[n] if categorias else None
                if cid is None:
                    cid = anteriores.get((item.data.isoformat(), item.descricao, item.parcela, round(item.valor, 2)))
                    if cid is None:
                        cid = anteriores.get((item.data.isoformat(), round(item.valor, 2)))
                if cid is None:
                    cid = self._sugerir(con, item.descricao, "saida", ignorar_internos=True)
                con.execute(
                    "INSERT INTO fatura_itens (fatura_id, data, descricao, parcela, valor_centavos, internacional,"
                    " categoria_id)"
                    " VALUES (?, ?, ?, ?, ?, ?, ?)",
                    (fid, item.data.isoformat(), item.descricao, item.parcela, centavos(item.valor),
                     int(item.internacional), cid),
                )
            return fid, bool(trocadas)

    def faturas_que_nao_fecham(self, ids=None):
        """Faturas em que a soma das compras não bate com o total (compra em dobro ou faltando)."""
        with self._conexao() as con:
            linhas = con.execute(
                "SELECT f.id, f.banco, f.cartao, f.vencimento, f.total_lancamentos AS total,"
                " COALESCE(SUM(i.valor_centavos), 0) / 100.0 AS soma FROM faturas f"
                " LEFT JOIN fatura_itens i ON i.fatura_id = f.id GROUP BY f.id ORDER BY f.vencimento").fetchall()
        return [dict(r) for r in linhas
                if abs(r["total"] - r["soma"]) > 0.01 and (ids is None or r["id"] in ids)]

    def listar_faturas(self, ano=None, mes=None):
        sql = "SELECT * FROM faturas"
        args = ()
        if ano and mes:
            sql += " WHERE substr(vencimento, 1, 7) = ?"
            args = (f"{ano:04d}-{mes:02d}",)
        elif ano:
            sql += " WHERE substr(vencimento, 1, 4) = ?"
            args = (f"{ano:04d}",)
        with self._conexao() as con:
            fats = [dict(r) for r in con.execute(sql + " ORDER BY vencimento, cartao", args)]
        import analise
        pagas, partes = self._pagamentos_das_faturas()
        for f in fats:  # pago_em diz de onde sai o pagamento no extrato; conta_em, o mês em que as compras contam
            f["pago_em"] = pagas.get(f["id"])
            f["pagamentos"] = partes.get(f["id"], [])
            f["conta_em"] = analise.conta_em(f)
        return fats

    def _pagamentos_das_faturas(self):
        """({id da fatura: dia do pagamento}, {id da fatura: ids dos lançamentos que a pagam})."""
        import analise
        with self._conexao() as con:
            todas = [dict(r) for r in con.execute("SELECT * FROM faturas")]
        if not todas:
            return {}, {}
        lancs = self.listar_lancamentos()
        partes = {}
        for n, fid in analise.casar_extrato(todas, lancs).items():
            partes.setdefault(fid, []).append(lancs[n]["id"])
        return analise.datas_de_pagamento(todas, lancs), partes

    def lancamentos_com_faturas(self, ano=None, mes=None, conta_id=None):
        """Lançamentos com o pagamento do cartão trocado pelas compras da fatura (analise.com_faturas).
        Filtrando uma conta, as faturas ficam de fora (não são de nenhuma conta)."""
        import analise
        lancs = self.listar_lancamentos(ano, mes, conta_id=conta_id)
        if conta_id:
            return lancs
        todas = self.listar_faturas()
        no_periodo = [f["id"] for f in todas
                      if ano is None or (int(f["conta_em"][:4]) == ano and (mes is None or int(f["conta_em"][5:7]) == mes))]
        return analise.com_faturas(lancs, todas, self.itens_fatura(no_periodo))

    def itens_fatura(self, fatura_ids):
        if not fatura_ids:
            return []
        marcas = ",".join("?" * len(fatura_ids))
        with self._conexao() as con:
            itens = [dict(r) for r in con.execute(
                "SELECT i.*, c.nome AS categoria, f.cartao, f.vencimento FROM fatura_itens i"
                " JOIN categorias c ON c.id = i.categoria_id JOIN faturas f ON f.id = i.fatura_id"
                f" WHERE i.fatura_id IN ({marcas}) ORDER BY f.vencimento, i.internacional, i.data, i.id",
                tuple(fatura_ids),
            )]
        import analise
        pagas = self._pagamentos_das_faturas()[0]
        for i in itens:
            i["pago_em"] = pagas.get(i["fatura_id"])
            i["conta_em"] = analise.conta_em(i)
        return itens

    def mudar_categoria_item_fatura(self, item_id, categoria_id):
        with self._conexao() as con:
            con.execute("UPDATE fatura_itens SET categoria_id = ? WHERE id = ?", (categoria_id, item_id))

    def excluir_fatura(self, fatura_id):
        with self._conexao() as con:
            con.execute("DELETE FROM faturas WHERE id = ?", (fatura_id,))

    def _migrar_v4(self, con):
        """Remove escolhas aprendidas que eram só eco de um erro da versão 1
        (ex.: "POSTO" casava dentro de "IMPOSTO" e o IOF ia para Transporte)."""
        v1 = {"POSTO": "Transporte", "PARK": "Transporte", "UBER": "Transporte", "TARIFA": "Contas e serviços",
              "ODONTO": "Saúde", "PSICOLOG": "Saúde", "FARMACIA": "Saúde", "SALARIO": "Salário"}
        for rid, padrao, cat in con.execute(
            "SELECT r.id, r.padrao, c.nome FROM regras r JOIN categorias c ON c.id = r.categoria_id"
            " WHERE r.automatica = 1"
        ).fetchall():
            for p, cv1 in v1.items():
                if p in padrao and cat == cv1 and not re.search(rf"\b{p}", padrao):
                    con.execute("DELETE FROM regras WHERE id = ?", (rid,))
        for padrao, nome in REGRAS_PADRAO:
            cid = con.execute("SELECT id FROM categorias WHERE nome = ?", (nome,)).fetchone()
            if cid:
                con.execute(
                    "INSERT INTO regras (padrao, categoria_id, automatica) VALUES (?, ?, 0)"
                    " ON CONFLICT(padrao) DO UPDATE SET categoria_id = excluded.categoria_id, automatica = 0",
                    (padrao, cid[0]),
                )
        self._aplicar_regras_fixas(con)

    def _migrar_v3(self, con):
        """Categoria PIX: PIX que estavam em "Outras" passam para PIX."""
        con.executemany("INSERT OR IGNORE INTO categorias (nome, tipo) VALUES (?, ?)",
                        [("PIX", "entrada"), ("PIX", "saida")])
        outras = "('Outras despesas', 'Outras receitas')"
        con.execute(
            "DELETE FROM regras WHERE automatica = 1 AND (padrao LIKE 'PIX %' OR padrao LIKE 'PAGAMENTO DE PIX%')"
            f" AND categoria_id IN (SELECT id FROM categorias WHERE nome IN {outras})"
        )
        con.execute(
            "UPDATE lancamentos SET categoria_id ="
            " (SELECT id FROM categorias c WHERE c.nome = 'PIX' AND c.tipo = lancamentos.tipo)"
            f" WHERE forma = 'PIX' AND categoria_id IN (SELECT id FROM categorias WHERE nome IN {outras})"
        )

    def _migrar_v2(self, con):
        """Categorias e regras definidas pelo Leo, tipo de transação e pessoa do PIX."""
        from importador import classificar_forma, normalizar

        colunas = {r[1] for r in con.execute("PRAGMA table_info(lancamentos)")}
        for col in ("forma", "pessoa"):
            if col not in colunas:
                con.execute(f"ALTER TABLE lancamentos ADD COLUMN {col} TEXT")
        if "automatica" not in {r[1] for r in con.execute("PRAGMA table_info(regras)")}:
            con.execute("ALTER TABLE regras ADD COLUMN automatica INTEGER NOT NULL DEFAULT 0")
            marc = ",".join("?" * len(REGRAS_V1))
            con.execute(f"UPDATE regras SET automatica = 1 WHERE padrao NOT IN ({marc})", list(REGRAS_V1))
            con.execute(f"DELETE FROM regras WHERE padrao IN ({marc})", list(REGRAS_V1))
        # "Alimentação fora" passa a se chamar "Alimentação"
        if not con.execute("SELECT 1 FROM categorias WHERE nome='Alimentação' AND tipo='saida'").fetchone():
            con.execute("UPDATE categorias SET nome='Alimentação' WHERE nome='Alimentação fora' AND tipo='saida'")
        con.executemany("INSERT OR IGNORE INTO categorias (nome, tipo) VALUES (?, ?)", CATEGORIAS_INICIAIS)
        for padrao, nome in REGRAS_PADRAO:
            cid = con.execute("SELECT id FROM categorias WHERE nome = ?", (nome,)).fetchone()
            if cid:
                con.execute(
                    "INSERT INTO regras (padrao, categoria_id, automatica) VALUES (?, ?, 0)"
                    " ON CONFLICT(padrao) DO UPDATE SET categoria_id = excluded.categoria_id, automatica = 0",
                    (padrao, cid[0]),
                )
        # regras aprendidas que contrariam as regras fixas novas deixam de valer
        fixas = con.execute("SELECT padrao FROM regras WHERE automatica = 0").fetchall()
        for rid, padrao in con.execute("SELECT id, padrao FROM regras WHERE automatica = 1").fetchall():
            if any(regra_casa(f[0], padrao) for f in fixas):
                con.execute("DELETE FROM regras WHERE id = ?", (rid,))
        # preenche tipo de transação/pessoa e aplica as regras fixas ao que já foi importado
        for lid, desc in con.execute("SELECT id, descricao FROM lancamentos").fetchall():
            forma, pessoa = classificar_forma(desc)
            con.execute("UPDATE lancamentos SET forma = ?, pessoa = ? WHERE id = ?", (forma, pessoa, lid))
        self._aplicar_regras_fixas(con)

    def _aplicar_regras_fixas(self, con):
        """Recategoriza lançamentos importados que casam com uma regra fixa. Retorna quantos mudaram."""
        from importador import normalizar

        regras = con.execute(
            "SELECT r.padrao, r.categoria_id, c.tipo FROM regras r JOIN categorias c ON c.id = r.categoria_id"
            " WHERE r.automatica = 0 ORDER BY LENGTH(r.padrao) DESC"
        ).fetchall()
        mudou = 0
        for lid, desc, tipo, cat in con.execute(
            "SELECT id, descricao, tipo, categoria_id FROM lancamentos WHERE origem != 'manual'"
        ).fetchall():
            norm = normalizar(desc)
            for padrao, cid, ctipo in regras:
                if ctipo == tipo and regra_casa(padrao, norm):
                    if cid != cat:
                        con.execute("UPDATE lancamentos SET categoria_id = ? WHERE id = ?", (cid, lid))
                        mudou += 1
                    break
        return mudou

    def aplicar_regras_fixas(self):
        with self._conexao() as con:
            return self._aplicar_regras_fixas(con)

    # ---------- Regras ----------
    def listar_regras(self, automaticas=False):
        with self._conexao() as con:
            linhas = [{**dict(r), "padrao": sem_tipo(r["padrao"])} for r in con.execute(
                "SELECT r.id, r.padrao, c.nome AS categoria, c.tipo FROM regras r"
                " JOIN categorias c ON c.id = r.categoria_id WHERE (r.automatica = 1) = ?",
                (1 if automaticas else 0,))]
        return sorted(linhas, key=lambda r: r["padrao"])

    def criar_regra(self, padrao, categoria_id):
        from importador import normalizar_texto

        padrao = re.sub(r"\s+", " ", normalizar_texto(padrao or "")).strip()
        padrao = re.sub(r"\d+", " ", padrao).strip()
        if len(padrao.strip("*")) < 2:
            raise ValueError("Informe uma palavra com pelo menos 2 letras.")
        with self._conexao() as con:
            con.execute(
                "INSERT INTO regras (padrao, categoria_id, automatica) VALUES (?, ?, 0)"
                " ON CONFLICT(padrao) DO UPDATE SET categoria_id = excluded.categoria_id, automatica = 0",
                (padrao, categoria_id),
            )
            fixas = [padrao]
            for rid, p in con.execute("SELECT id, padrao FROM regras WHERE automatica = 1").fetchall():
                if any(regra_casa(f, sem_tipo(p)) for f in fixas):
                    con.execute("DELETE FROM regras WHERE id = ?", (rid,))

    def excluir_regra(self, regra_id):
        with self._conexao() as con:
            con.execute("DELETE FROM regras WHERE id = ?", (regra_id,))

    # ---------- Categorias ----------
    def listar_categorias(self, tipo=None):
        sql = "SELECT id, nome, tipo, icone FROM categorias"
        args = ()
        if tipo:
            sql += " WHERE tipo = ?"
            args = (tipo,)
        sql += " ORDER BY tipo, nome"
        with self._conexao() as con:
            return [dict(r) for r in con.execute(sql, args)]

    @staticmethod
    def _livre_para_mudar(nome):
        if nome in CATEGORIAS_DO_PROGRAMA:
            raise ValueError(f"'{nome}' é usada pelo programa nas contas: não dá para renomear nem apagar.")

    @staticmethod
    def _nome_livre(con, nome, tipo, ignorar=None):
        """"Pet", "PET" e "Pét" são a mesma categoria."""
        from importador import normalizar_texto
        for cid, outro in con.execute("SELECT id, nome FROM categorias WHERE tipo = ?", (tipo,)).fetchall():
            if cid != ignorar and normalizar_texto(outro) == normalizar_texto(nome):
                raise ValueError(f"A categoria '{outro}' já existe.")

    def achar_categoria(self, nome, tipo):
        """id da categoria com esse nome, sem ligar para maiúsculas e acentos (None se não há)."""
        from importador import normalizar_texto
        alvo = normalizar_texto(nome)
        return next((c["id"] for c in self.listar_categorias(tipo) if normalizar_texto(c["nome"]) == alvo), None)

    def criar_categoria(self, nome, tipo, icone=None):
        nome = maiuscula(nome.strip())
        if not nome:
            raise ValueError("Informe o nome da categoria.")
        if tipo not in TIPOS:
            raise ValueError("Tipo inválido.")
        with self._conexao() as con:
            self._nome_livre(con, nome, tipo)
            try:
                cur = con.execute(
                    "INSERT INTO categorias (nome, tipo, icone) VALUES (?, ?, ?)", (nome, tipo, icone or None)
                )
            except sqlite3.IntegrityError:
                raise ValueError(f"A categoria '{nome}' já existe.")
            return cur.lastrowid

    def definir_icone_categoria(self, categoria_id, icone):
        """Emoji escolhido para a categoria (None ou vazio = volta ao automático pelo nome)."""
        with self._conexao() as con:
            con.execute("UPDATE categorias SET icone = ? WHERE id = ?", ((icone or "").strip() or None, categoria_id))

    def icones_categorias(self):
        """{nome: emoji} das categorias com emoji escolhido pela pessoa."""
        with self._conexao() as con:
            return dict(con.execute("SELECT nome, icone FROM categorias WHERE icone IS NOT NULL AND icone != ''"))

    def renomear_categoria(self, categoria_id, novo_nome):
        novo_nome = maiuscula(novo_nome.strip())
        if not novo_nome:
            raise ValueError("Informe o nome da categoria.")
        with self._conexao() as con:
            antigo = con.execute("SELECT nome, tipo FROM categorias WHERE id = ?", (categoria_id,)).fetchone()
            if antigo and antigo[0] != novo_nome:
                self._livre_para_mudar(antigo[0])
                self._nome_livre(con, novo_nome, antigo[1], categoria_id)
            try:
                con.execute(
                    "UPDATE categorias SET nome = ? WHERE id = ?",
                    (novo_nome, categoria_id),
                )
            except sqlite3.IntegrityError:
                raise ValueError(f"A categoria '{novo_nome}' já existe.")
            if antigo and antigo[0] != novo_nome:
                self._renomear_nas_fixas(con, antigo[0], novo_nome)
                self._renomear_nas_contas(con, antigo[0], novo_nome)
                import orcamento
                orcamento.renomear(con, antigo[0], novo_nome)

    def excluir_categoria(self, categoria_id):
        with self._conexao() as con:
            atual = con.execute("SELECT nome, tipo FROM categorias WHERE id = ?", (categoria_id,)).fetchone()
            if atual:
                self._livre_para_mudar(atual[0])
            usados = con.execute(
                "SELECT (SELECT COUNT(*) FROM lancamentos WHERE categoria_id = ?)"
                " + (SELECT COUNT(*) FROM fatura_itens WHERE categoria_id = ?)",
                (categoria_id, categoria_id),
            ).fetchone()[0]
            if usados:
                raise ValueError(
                    f"Esta categoria tem {usados} lançamento(s). "
                    "Mova-os para outra categoria antes de excluir."
                )
            if atual and atual[1] == "saida":
                contas = self._contas_em_aberto(con, atual[0])
                if contas:
                    raise ValueError(
                        f"Esta categoria é usada em contas a pagar: {', '.join(contas)}. "
                        "Mude a categoria delas em Contas a pagar antes de excluir."
                    )
            con.execute("DELETE FROM categorias WHERE id = ?", (categoria_id,))
            if atual:
                import orcamento  # aqui dentro: orcamento.py importa o db
                orcamento.apagar(con, atual[0])
                # conta já encerrada, anotado no calendário e marca de fixa não guardam o nome que sumiu
                if not con.execute("SELECT 1 FROM categorias WHERE nome = ?", (atual[0],)).fetchone():
                    self._renomear_nas_contas(con, atual[0], "")
                    self._tirar_das_fixas(con, atual[0])

    # ---------- Lançamentos ----------
    def _validar(self, con, data_, descricao, valor, tipo, categoria_id):
        if not isinstance(data_, date):
            raise ValueError("Data inválida.")
        if not descricao or not descricao.strip():
            raise ValueError("Informe uma descrição.")
        if valor is None or not math.isfinite(valor) or round(valor, 2) <= 0:
            raise ValueError("O valor deve ser maior que zero.")
        if tipo not in TIPOS:
            raise ValueError("Tipo inválido.")
        cat = con.execute(
            "SELECT tipo FROM categorias WHERE id = ?", (categoria_id,)
        ).fetchone()
        if cat is None:
            raise ValueError("Categoria não encontrada.")
        if cat["tipo"] != tipo:
            raise ValueError("A categoria escolhida não corresponde ao tipo.")

    def criar_lancamento(self, data_, descricao, valor, tipo, categoria_id, origem="manual", conta_id=None, fixa=None):
        with self._conexao() as con:
            self._validar(con, data_, descricao, valor, tipo, categoria_id)
            from importador import classificar_forma
            forma, pessoa = classificar_forma(descricao)
            cur = con.execute(
                "INSERT INTO lancamentos (data, descricao, valor_centavos, tipo, categoria_id, origem, forma, pessoa, conta_id)"
                " VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                (data_.isoformat(), descricao.strip(), centavos(valor), tipo, categoria_id, origem,
                 forma, pessoa, conta_id),
            )
            if fixa is not None:
                con.execute("UPDATE lancamentos SET fixa = ? WHERE id = ?", (fixa, cur.lastrowid))
            return cur.lastrowid

    # ---------- Importação ----------
    def chaves_existentes(self, chaves):
        if not chaves:
            return set()
        with self._conexao() as con:
            marc = ",".join("?" * len(chaves))
            return {
                r[0]
                for r in con.execute(
                    f"SELECT chave_importacao FROM lancamentos WHERE chave_importacao IN ({marc})",
                    list(chaves),
                )
            }

    def parecidos_manuais(self, transacoes, conta_id=None, dias=3, qualquer_conta=False):
        """{posição na lista: lançamento feito à mão que parece ser o mesmo}: mesmo tipo e valor, até `dias` de
        diferença, sem conta ou na mesma conta. Cada lançamento à mão casa com uma transação só (a mais perto)."""
        with self._conexao() as con:
            manuais = [dict(r) for r in con.execute(
                "SELECT l.id, l.data, l.descricao, l.valor, l.tipo, l.conta_id, l.categoria_id, c.nome AS categoria"
                " FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id"
                " WHERE l.chave_importacao IS NULL AND l.origem = 'manual'")]
        pares = []
        for i, t in transacoes:
            tipo = "entrada" if t.valor > 0 else "saida"
            for m in manuais:
                longe = abs((t.data - date.fromisoformat(m["data"])).days)
                if m["tipo"] == tipo and abs(m["valor"] - abs(t.valor)) < 0.005 and longe <= dias \
                        and (qualquer_conta or m["conta_id"] in (None, conta_id)):
                    pares.append((longe, i, m["id"], m))
        out, usados = {}, set()
        for _, i, mid, m in sorted(pares, key=lambda p: p[:3]):
            if i not in out and mid not in usados:
                out[i] = m
                usados.add(mid)
        return out

    def juntar_manual(self, lancamento_id, data_, descricao, chave, origem, conta_id=None):
        """O lançamento feito à mão passa a ser o do extrato (data, nome e conta do banco), mantendo a
        categoria e a frequência que a pessoa escolheu. Não entra um segundo."""
        from importador import classificar_forma

        forma, pessoa = classificar_forma(descricao)
        with self._conexao() as con:
            con.execute("UPDATE lancamentos SET data = ?, descricao = ?, chave_importacao = ?, origem = ?,"
                        " conta_id = ?, forma = ?, pessoa = COALESCE(?, pessoa) WHERE id = ?",
                        (data_.isoformat(), descricao.strip(), chave, origem, conta_id, forma, pessoa or None,
                         lancamento_id))

    def importar(self, itens, origem, conta_id=None):
        """itens: dicts com data_, descricao, valor (>0), tipo, categoria_id, chave.
        Ignora os já importados. Aprende a categoria de cada descrição. Retorna quantos entraram."""
        from importador import POUPANCA, classificar_forma, normalizar

        novos = 0
        with self._conexao() as con:
            for it in itens:
                self._validar(con, it["data_"], it["descricao"], it["valor"], it["tipo"], it["categoria_id"])
                forma, pessoa = classificar_forma(it["descricao"])
                pessoa = it.get("pessoa", pessoa) or None
                cur = con.execute(
                    "INSERT OR IGNORE INTO lancamentos"
                    " (data, descricao, valor_centavos, tipo, categoria_id, origem, chave_importacao, forma, pessoa, conta_id)"
                    " VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    (it["data_"].isoformat(), it["descricao"].strip(), centavos(it["valor"]),
                     it["tipo"], it["categoria_id"], origem, it["chave"], forma, pessoa, conta_id),
                )
                novos += cur.rowcount
                padrao = normalizar(it["descricao"])
                interna = con.execute("SELECT interna FROM categorias WHERE id = ?",
                                      (it["categoria_id"],)).fetchone()[0]
                if padrao and not interna and pessoa != POUPANCA and self._sugerir(con, it["descricao"], it["tipo"], pelo_nome=False) != it["categoria_id"]:
                    # aprende só quando a escolha difere do que as regras já sugerem
                    self._aprender(con, padrao, it["categoria_id"])
        return novos

    def marcar_poupanca(self, chaves):
        """Confirma como Poupança lançamentos já importados que estavam como "Provável poupança"."""
        from importador import POUPANCA, PROVAVEL_POUPANCA
        if not chaves:
            return 0
        with self._conexao() as con:
            cid = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = 'saida'", (POUPANCA,)).fetchone()
            prov = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = 'saida'",
                               (PROVAVEL_POUPANCA,)).fetchone()
            if not cid:
                return 0
            marcas = ",".join("?" * len(chaves))
            # só troca a categoria se ainda estava na automática (Provável poupança); a pessoa sempre
            cur = con.execute(
                f"UPDATE lancamentos SET pessoa = ?, categoria_id = CASE WHEN categoria_id = ? THEN ? ELSE categoria_id END"
                f" WHERE pessoa = ? AND chave_importacao IN ({marcas})",
                (POUPANCA, prov[0] if prov else -1, cid[0], PROVAVEL_POUPANCA, *chaves),
            )
            return cur.rowcount

    @staticmethod
    def _aprender(con, padrao, categoria_id):
        """Regra aprendida. Se a mesma descrição já tem regra do outro tipo (a compra e o estorno dela), a nova
        é guardada como "tipo|descrição", para uma não apagar a outra."""
        tipo = con.execute("SELECT tipo FROM categorias WHERE id = ?", (categoria_id,)).fetchone()[0]
        outra = con.execute("SELECT c.tipo FROM regras r JOIN categorias c ON c.id = r.categoria_id"
                            " WHERE r.padrao = ?", (padrao,)).fetchone()
        if outra and outra[0] != tipo:
            padrao = f"{tipo}|{padrao}"
        con.execute(
            "INSERT INTO regras (padrao, categoria_id, automatica) VALUES (?, ?, 1)"
            " ON CONFLICT(padrao) DO UPDATE SET categoria_id = excluded.categoria_id"
            " WHERE regras.automatica = 1",
            (padrao, categoria_id))

    def aprender_regra(self, descricao, categoria_id):
        """Guarda a resposta da pessoa: da próxima vez, descrições iguais já vêm nesta categoria."""
        from importador import normalizar
        padrao = normalizar(descricao)
        if not padrao:
            return
        with self._conexao() as con:
            self._aprender(con, padrao, categoria_id)

    def sugerir_categoria(self, descricao, tipo):
        with self._conexao() as con:
            return self._sugerir(con, descricao, tipo)

    def sugerir_categorias(self, pares):
        """Como sugerir_categoria para muitos (descrição, tipo) de uma vez: os nomes já classificados são
        lidos uma vez só (um extrato grande levava segundos a cada clique na revisão)."""
        nomes, feitas, saida = {}, {}, []
        with self._conexao() as con:
            for par in pares:
                if par not in feitas:
                    feitas[par] = self._sugerir(con, par[0], par[1], nomes=nomes)
                saida.append(feitas[par])
        return saida

    @staticmethod
    def _categoria_da_empresa(con, descricao):
        """Categoria pela base de empresas (empresas.py), se ela for clara e a categoria existir no perfil."""
        import empresas

        e = empresas.consultar(descricao)
        if not e or not e.claro:
            return None
        r = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = 'saida'", (e.categoria,)).fetchone()
        return r[0] if r else None

    def reconhecer_empresas(self):
        """Gastos já lançados que ficaram em Outras ou PIX e que hoje cairiam na categoria de uma empresa
        conhecida. Não muda nada: devolve [{origem, id, data, descricao, valor, categoria_id, categoria}]."""
        achados = []
        with self._conexao() as con:
            nomes = dict(con.execute("SELECT id, nome FROM categorias").fetchall())
            paradas = [i for i, n in con.execute("SELECT id, nome FROM categorias WHERE tipo = 'saida'")
                       if n in ("Outras despesas", "PIX")]
            for origem in ("lancamentos", "fatura_itens"):
                so_saida = " AND tipo = 'saida'" if origem == "lancamentos" else ""
                marcas = ",".join("?" * len(paradas))
                for i, data_, desc, valor, atual in con.execute(
                        f"SELECT id, data, descricao, valor, categoria_id FROM {origem}"
                        f" WHERE categoria_id IN ({marcas}){so_saida} ORDER BY data DESC", paradas).fetchall():
                    novo = self._categoria_da_empresa(con, desc)
                    # _sugerir manda: se há regra da pessoa para esta descrição, ela já decidiu
                    if novo and novo != atual and self._sugerir(con, desc, "saida", pelo_nome=False) == novo:
                        achados.append({"origem": origem, "id": i, "data": data_, "descricao": desc, "valor": valor,
                                        "categoria_id": novo, "categoria": nomes[novo]})
        return achados

    def aplicar_empresas(self, achados):
        """Grava as categorias de reconhecer_empresas(). Devolve quantos mudaram."""
        with self._conexao() as con:
            for a in achados:
                tabela = "fatura_itens" if a["origem"] == "fatura_itens" else "lancamentos"
                con.execute(f"UPDATE {tabela} SET categoria_id = ? WHERE id = ?", (a["categoria_id"], a["id"]))
        return len(achados)

    def _sugerir(self, con, descricao, tipo, ignorar_internos=False, pelo_nome=True, nomes=None):
        """Usa a regra mais específica (padrão mais longo) que casa com a descrição."""
        from importador import classificar_forma, normalizar, normalizar_texto

        if pix_com_cartao(descricao):
            # PIX pago com o cartão de crédito: o crédito liberado e o PIX se anulam no extrato;
            # o gasto de verdade aparece depois na fatura do cartão
            r = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = ?", (CATEGORIA_INTERNA, tipo)).fetchone()
            if r:
                return r[0]
        if not ignorar_internos:
            forma, pessoa = classificar_forma(descricao)
            r = con.execute("SELECT valor FROM config WHERE chave = 'nomes_internos'").fetchone()
            internos = {normalizar_texto(n) for n in json.loads(r[0])} if r else set()
            if forma in ("PIX", "Transferência") and self._eh_interno(pessoa, internos):
                r = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = ?", (CATEGORIA_INTERNA, tipo)).fetchone()
                if r:
                    return r[0]
            from importador import POUPANCA, PROVAVEL_POUPANCA
            if pessoa in (POUPANCA, PROVAVEL_POUPANCA) and tipo == "saida":
                r = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = 'saida'",
                                (pessoa,)).fetchone()
                if r:
                    return r[0]
        desc = normalizar(descricao)
        regras = con.execute(
            "SELECT r.padrao, r.categoria_id, r.automatica FROM regras r"
            " JOIN categorias c ON c.id = r.categoria_id WHERE c.tipo = ?"
            " ORDER BY LENGTH(r.padrao) DESC",
            (tipo,),
        ).fetchall()
        for padrao, cid, automatica in sorted(regras, key=lambda r: -len(sem_tipo(r[0]))):
            padrao = sem_tipo(padrao)
            if (padrao in desc) if automatica == 1 else regra_casa(padrao, desc):
                return cid
        from importador import categoria_pelo_texto
        pelo_texto = categoria_pelo_texto(descricao, tipo)
        if pelo_texto:
            r = con.execute("SELECT id FROM categorias WHERE nome = ? AND tipo = ?", (pelo_texto, tipo)).fetchone()
            if r:
                return r[0]
        cid = pelo_nome and self._categoria_do_nome_parecido(con, descricao, tipo, nomes)
        if cid:
            return cid
        if tipo == "saida":  # nenhuma regra: vê se é empresa conhecida (só quando não há dúvida do setor)
            cid = self._categoria_da_empresa(con, descricao)
            if cid:
                return cid
        padrao = "Outras receitas" if tipo == "entrada" else "Outras despesas"
        if classificar_forma(descricao)[0] == "PIX":
            padrao = "PIX"  # PIX sem regra específica vai para a categoria PIX
        r = con.execute(
            "SELECT id FROM categorias WHERE nome = ? AND tipo = ?", (padrao, tipo)
        ).fetchone()
        if r:
            return r[0]
        r = con.execute("SELECT id FROM categorias WHERE tipo = ? LIMIT 1", (tipo,)).fetchone()
        return r[0] if r else None

    def atualizar_lancamento(self, lancamento_id, data_, descricao, valor, tipo, categoria_id, pessoa=None,
                             conta_id=False, fixa="manter"):
        import contas_pagar
        antes = next((l for l in self.listar_lancamentos() if l["id"] == lancamento_id), None)
        with self._conexao() as con:
            self._validar(con, data_, descricao, valor, tipo, categoria_id)
            if conta_id is not False:  # False = não mexe; None = sem conta
                con.execute("UPDATE lancamentos SET conta_id = ? WHERE id = ?", (conta_id, lancamento_id))
            con.execute(
                "UPDATE lancamentos SET data=?, descricao=?, valor_centavos=?, tipo=?, categoria_id=?"
                " WHERE id=?",
                (data_.isoformat(), descricao.strip(), centavos(valor), tipo, categoria_id, lancamento_id),
            )
            if fixa != "manter":
                con.execute("UPDATE lancamentos SET fixa = ? WHERE id = ?", (fixa, lancamento_id))
            if pessoa is not None:
                con.execute("UPDATE lancamentos SET pessoa = ? WHERE id = ?",
                            (pessoa.strip() or None, lancamento_id))
        if antes:
            contas_pagar.religar(self, antes, next(l for l in self.listar_lancamentos() if l["id"] == lancamento_id))

    def definir_fixa_lancamentos(self, ids, fixa):
        """A resposta de "Esse gasto é" para vários de uma vez (vazio = o app decide)."""
        with self._conexao() as con:
            con.executemany("UPDATE lancamentos SET fixa = ? WHERE id = ?", [(fixa, int(i)) for i in ids])

    def marcar_excecao(self, ids, excecao):
        """Foi exceção: continua nos totais, mas não entra nas projeções dos próximos meses."""
        with self._conexao() as con:
            con.executemany("UPDATE lancamentos SET fixa = ? WHERE id = ?" + ("" if excecao else " AND fixa = 2"),
                            [(2 if excecao else None, i) for i in ids])

    def mudar_categoria_lancamentos(self, ids, categoria_id):
        """Troca a categoria de vários lançamentos de uma vez. Só muda os do mesmo tipo da categoria
        (uma categoria de saída não vai para uma entrada). Devolve quantos mudaram."""
        ids = [int(i) for i in ids]
        if not ids:
            return 0
        with self._conexao() as con:
            r = con.execute("SELECT tipo FROM categorias WHERE id = ?", (categoria_id,)).fetchone()
            if not r:
                raise ValueError("Categoria não encontrada.")
            marcas = ",".join("?" * len(ids))
            cur = con.execute(f"UPDATE lancamentos SET categoria_id = ? WHERE tipo = ? AND id IN ({marcas})",
                              (categoria_id, r[0], *ids))
            return cur.rowcount

    # ---------------- lançamentos que se repetem ----------------
    # ---------------- nomes parecidos da mesma empresa ----------------
    def _lista_config(self, chave):
        return json.loads(self.obter_config(chave) or "[]")

    def _linhas_com_nome(self):
        """(tabela, id, tipo, descricao, chave do nome, categoria_id) de lançamentos e itens de fatura."""
        from importador import POUPANCA
        from insights import chave_nome

        with self._conexao() as con:
            lancs = con.execute("SELECT id, tipo, descricao, pessoa, categoria_id, par_id FROM lancamentos").fetchall()
            itens = con.execute("SELECT id, descricao, categoria_id FROM fatura_itens").fetchall()
        linhas = [("lancamentos", i, t, d, chave_nome(d, p or ""), c) for i, t, d, p, c, par in lancs
                  if not par and p != POUPANCA]
        linhas += [("fatura_itens", i, "saida", d, chave_nome(d, ""), c) for i, d, c in itens]
        return [l for l in linhas if l[4]]

    def nomes_parecidos(self, linhas=None):
        """(mapa {chave: chave principal}, pares em dúvida, {chave: quantas vezes})."""
        import nomes

        contagens = Counter(l[4] for l in (linhas if linhas is not None else self._linhas_com_nome()))
        mapa, duvidas = nomes.agrupar(contagens, self._lista_config("nomes_juntos"),
                                      self._lista_config("nomes_diferentes"), self._lista_config("nomes_sozinhos"))
        return mapa, duvidas, contagens

    def grupos_de_nomes(self):
        """(grupos com 2+ nomes, perguntas). Cada grupo: chave principal, nome, variantes e categorias."""
        from insights import nome_exibicao

        linhas = self._linhas_com_nome()
        mapa, duvidas, contagens = self.nomes_parecidos(linhas)
        nomes_cat = {c["id"]: c["nome"] for c in self.listar_categorias()}
        exemplo, por_grupo = {}, {}
        for tabela, i, tipo, desc, chave, cat in linhas:
            exemplo[chave] = desc
            por_grupo.setdefault(mapa[chave], []).append((tipo, chave, cat))

        def rotulo(chave):
            return chave[7:].title() if chave.startswith("PESSOA ") else nome_exibicao(exemplo[chave])

        grupos = []
        for principal, itens in por_grupo.items():
            variantes = sorted({c for _, c, _ in itens}, key=lambda c: (-contagens[c], c))
            if len(variantes) < 2:
                continue
            grupos.append({
                "chave": principal, "nome": rotulo(principal), "vezes": len(itens),
                "variantes": [{"chave": c, "nome": rotulo(c), "vezes": contagens[c]} for c in variantes],
                "categorias": {t: sorted({nomes_cat.get(c, "") for tt, _, c in itens if tt == t})
                               for t in {t for t, _, _ in itens}},
            })
        grupos.sort(key=lambda g: (-g["vezes"], g["nome"]))
        perguntas = [{"a": a, "b": b, "nome_a": rotulo(a), "nome_b": rotulo(b),
                      "vezes_a": contagens[a], "vezes_b": contagens[b]} for a, b in duvidas]
        perguntas.sort(key=lambda p: -(p["vezes_a"] + p["vezes_b"]))
        return grupos, perguntas

    def pendentes(self, com_pix=False):
        """Lançamentos e compras de fatura ainda sem categoria, juntos por empresa/pessoa: quem tem mais
        aparece primeiro. Cada grupo: tipo, nome, vezes, total, palpite (nome da categoria) e linhas."""
        from importador import normalizar
        from insights import nome_exibicao

        soltas = ["Outras despesas", "Outras receitas"] + (["PIX"] if com_pix else [])
        with self._conexao() as con:
            cats = {r[0]: r[1] for r in con.execute("SELECT id, nome FROM categorias")}
            dados = {("lancamentos", r[0]): (r[1], r[2], r[3]) for r in con.execute(
                "SELECT id, data, descricao, valor FROM lancamentos")}
            dados.update({("fatura_itens", r[0]): (r[1], r[2], r[3]) for r in con.execute(
                "SELECT id, data, descricao, valor FROM fatura_itens")})
        linhas = self._linhas_com_nome()
        mapa = self.nomes_parecidos(linhas)[0]
        com_nome = {(l[0], l[1]) for l in linhas}
        # quem não tem nome reconhecível (PIX sem pessoa etc.) junta pela descrição
        with self._conexao() as con:
            for i, t, d, c, par in con.execute("SELECT id, tipo, descricao, categoria_id, par_id FROM lancamentos"):
                if ("lancamentos", i) not in com_nome and not par and cats[c] in soltas:
                    chave = "=" + normalizar(d)
                    linhas.append(("lancamentos", i, t, d, chave, c))
                    mapa[chave] = chave
        grupos, classificadas = {}, {}
        for tabela, i, tipo, desc, chave, cat in linhas:
            g = (tipo, mapa[chave])
            if cats[cat] in soltas:
                grupos.setdefault(g, []).append((tabela, i, desc, chave))
            elif cats[cat] != "PIX":
                classificadas.setdefault(g, Counter())[cats[cat]] += 1
        saida = []
        for (tipo, principal), itens in grupos.items():
            desc = max(itens, key=lambda x: dados[(x[0], x[1])][0])[2]
            nome = principal[7:].title() if principal.startswith("PESSOA ") else (nome_exibicao(desc) or desc)
            ja = classificadas.get((tipo, principal))
            saida.append({"tipo": tipo, "chave": principal, "nome": nome, "vezes": len(itens),
                          "total": round(sum(dados[(x[0], x[1])][2] for x in itens), 2),
                          "ultima": max(dados[(x[0], x[1])][0] for x in itens), "descricao": desc,
                          "exemplos": sorted({x[2] for x in itens})[:3],
                          "palpite": ja.most_common(1)[0][0] if ja else None,
                          "linhas": [(x[0], x[1]) for x in itens], "descricoes": sorted({x[2] for x in itens})})
        saida.sort(key=lambda g: (-g["vezes"], -g["total"], g["nome"]))
        return saida

    def categorizar_pendente(self, grupo, categoria_id, fixa=None):
        """Põe o grupo na categoria e aprende para as próximas importações. Devolve o que dá para desfazer.
        fixa: a frequência que a pessoa disse (1 todo mês, 0 dia a dia, 2 só desta vez; None não mexe).
        Pode ser um número (vale para o grupo todo) ou {id do lançamento: número} (só as compras marcadas).
        Vale para os lançamentos do extrato; item de fatura não guarda essa marca."""
        from importador import normalizar

        with self._conexao() as con:
            r = con.execute("SELECT tipo FROM categorias WHERE id = ?", (categoria_id,)).fetchone()
            if not r or r[0] != grupo["tipo"]:
                raise ValueError("Escolha uma categoria do mesmo tipo.")
            feito = {"linhas": [], "regras": [], "fixas": []}
            for tabela, i in grupo["linhas"]:
                antiga = con.execute(f"SELECT categoria_id FROM {tabela} WHERE id = ?", (i,)).fetchone()
                if antiga:
                    feito["linhas"].append((tabela, i, antiga[0]))
                    con.execute(f"UPDATE {tabela} SET categoria_id = ? WHERE id = ?", (categoria_id, i))
                    marca = fixa.get(i) if isinstance(fixa, dict) else fixa
                    if marca is not None and tabela == "lancamentos":
                        antes = con.execute("SELECT fixa FROM lancamentos WHERE id = ?", (i,)).fetchone()[0]
                        feito["fixas"].append((i, antes))
                        con.execute("UPDATE lancamentos SET fixa = ? WHERE id = ?", (marca, i))
            for padrao in {normalizar(d) for d in grupo["descricoes"]} - {""}:
                for p in (padrao, f"saida|{padrao}", f"entrada|{padrao}"):
                    antes = con.execute("SELECT categoria_id, automatica FROM regras WHERE padrao = ?", (p,)).fetchone()
                    feito["regras"].append((p, tuple(antes) if antes else None))
        for d in grupo["descricoes"]:
            self.aprender_regra(d, categoria_id)
        return feito

    def desfazer_pendente(self, feito):
        with self._conexao() as con:
            for i, antes in feito.get("fixas", []):
                con.execute("UPDATE lancamentos SET fixa = ? WHERE id = ?", (antes, i))
            for tabela, i, cat in feito["linhas"]:
                con.execute(f"UPDATE {tabela} SET categoria_id = ? WHERE id = ?", (cat, i))
            for padrao, antes in feito["regras"]:
                if antes is None:
                    con.execute("DELETE FROM regras WHERE padrao = ?", (padrao,))
                else:
                    con.execute("INSERT INTO regras (padrao, categoria_id, automatica) VALUES (?, ?, ?)"
                                " ON CONFLICT(padrao) DO UPDATE SET categoria_id = excluded.categoria_id,"
                                " automatica = excluded.automatica", (padrao, *antes))

    def juntar_nomes(self, a, b):
        self.definir_config("nomes_juntos", json.dumps(self._lista_config("nomes_juntos") + [[a, b]]))
        par = {a, b}
        self.definir_config("nomes_diferentes", json.dumps(
            [p for p in self._lista_config("nomes_diferentes") if set(p) != par]))
        self.definir_config("nomes_sozinhos", json.dumps(
            [c for c in self._lista_config("nomes_sozinhos") if c not in par]))

    def nomes_diferentes(self, a, b):
        self.definir_config("nomes_diferentes", json.dumps(self._lista_config("nomes_diferentes") + [[a, b]]))

    def separar_nome(self, chave):
        """Tira um nome do grupo em que estava."""
        self.definir_config("nomes_juntos", json.dumps(
            [p for p in self._lista_config("nomes_juntos") if chave not in p]))
        self.definir_config("nomes_sozinhos", json.dumps(
            sorted(set(self._lista_config("nomes_sozinhos")) | {chave})))

    def mudar_categoria_grupo(self, principal, tipo, categoria_id):
        """Todos os lançamentos do grupo de nomes (deste tipo) passam para a categoria, e as próximas
        importações também. Devolve o que dá para desfazer."""
        linhas = self._linhas_com_nome()
        mapa = self.nomes_parecidos(linhas)[0]
        feito = {"lancamentos": [], "itens": [], "regra": None}
        descricoes = {}
        for tabela, i, t, desc, chave, cat in linhas:
            if t == tipo and mapa[chave] == principal:
                descricoes[chave] = desc
                if cat != categoria_id:
                    feito["lancamentos" if tabela == "lancamentos" else "itens"].append((i, cat))
        with self._conexao() as con:
            r = con.execute("SELECT tipo FROM categorias WHERE id = ?", (categoria_id,)).fetchone()
            if not r or r[0] != tipo:
                raise ValueError("Escolha uma categoria do mesmo tipo.")
            for tabela, chave in (("lancamentos", "lancamentos"), ("fatura_itens", "itens")):
                con.executemany(f"UPDATE {tabela} SET categoria_id = ? WHERE id = ?",
                                [(categoria_id, i) for i, _ in feito[chave]])
        for desc in descricoes.values():
            self.aprender_regra(desc, categoria_id)
        return feito

    def _categoria_do_nome_parecido(self, con, descricao, tipo, guardados=None):
        """Nome novo que é, com certeza, o mesmo de um já classificado: usa a mesma categoria.
        guardados: {tipo: {nome limpo: categoria}} reaproveitado quando são muitos de uma vez."""
        import nomes
        from insights import chave_nome

        chave = chave_nome(descricao, "")
        if not chave:
            return None
        guardados = {} if guardados is None else guardados
        if tipo not in guardados:
            conhecidos = guardados[tipo] = {}
            for desc, cid in con.execute(
                    "SELECT l.descricao, l.categoria_id FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id"
                    " WHERE l.tipo = ? AND c.nome NOT IN ('Outras despesas', 'Outras receitas', 'PIX')"
                    " ORDER BY l.data DESC", (tipo,)):
                outra = chave_nome(desc, "")
                if outra:
                    conhecidos.setdefault(outra, cid)  # vale o mais recente
        return next((cid for outra, cid in guardados[tipo].items() if nomes.parecidos(chave, outra) == "certo"), None)

    def mudar_iguais(self, descricao, tipo, de_id, para_id, aprender=True, simular=False):
        """A pessoa trocou a categoria de um item: os outros de mesma descrição (números não contam), no
        extrato e nas faturas, vão junto. Só mudam os que estavam na categoria antiga ou em "Outras": o
        que ela classificou de outro jeito é exceção e fica. Devolve o que dá para desfazer."""
        from importador import POUPANCA, classificar_forma, normalizar

        feito = {"lancamentos": [], "itens": [], "regra": None}
        padrao = normalizar(descricao)
        sem_nome = ("Desconhecido", POUPANCA)  # PIX/transferência sem nome: podem ser coisas diferentes
        if de_id == para_id or len(padrao) < 3 or classificar_forma(descricao)[1] in sem_nome:
            return feito
        linhas = self._linhas_com_nome()
        mapa = self.nomes_parecidos(linhas)[0]
        forma, pessoa_dele = classificar_forma(descricao)
        from insights import chave_nome
        dele = chave_nome(descricao, pessoa_dele or "")
        grupo = mapa.get(dele, dele)
        # outros nomes da mesma empresa: (tabela, id) que acompanham
        do_grupo = {(tab, i) for tab, i, t, _, c, _ in linhas if t == tipo and grupo and mapa[c] == grupo}
        with self._conexao() as con:
            antigas = {de_id} | {r[0] for r in con.execute(
                "SELECT id FROM categorias WHERE tipo = ? AND nome LIKE 'Outras %'", (tipo,))}
            antigas -= {para_id, None}
            # no outro nome, também sai do que o app pôs sozinho (PIX, Provável poupança)
            automaticas = antigas | ({r[0] for r in con.execute(
                "SELECT id FROM categorias WHERE tipo = ? AND nome IN ('PIX', 'Provável poupança')", (tipo,))}
                - {para_id})
            for i, desc, cat, pessoa, par in con.execute(
                    "SELECT id, descricao, categoria_id, pessoa, par_id FROM lancamentos WHERE tipo = ?",
                    (tipo,)).fetchall():
                if not par and pessoa not in sem_nome and (
                        (cat in antigas and normalizar(desc) == padrao)
                        or (cat in automaticas and ("lancamentos", i) in do_grupo)):
                    feito["lancamentos"].append((i, cat))
            if tipo == "saida":
                for i, desc, cat in con.execute("SELECT id, descricao, categoria_id FROM fatura_itens").fetchall():
                    if (cat in antigas and normalizar(desc) == padrao) or (
                            cat in automaticas and ("fatura_itens", i) in do_grupo):
                        feito["itens"].append((i, cat))
            if simular:  # só contar quantos iriam junto
                return feito
            for tabela, chave in (("lancamentos", "lancamentos"), ("fatura_itens", "itens")):
                con.executemany(f"UPDATE {tabela} SET categoria_id = ? WHERE id = ?",
                                [(para_id, i) for i, _ in feito[chave]])
            if aprender:  # as próximas importações também
                antes = con.execute("SELECT categoria_id, automatica FROM regras WHERE padrao = ?",
                                    (padrao,)).fetchone()
                feito["regra"] = (padrao, tuple(antes) if antes else None)
        if aprender:
            self.aprender_regra(descricao, para_id)
        return feito

    def desfazer_iguais(self, feito):
        """Volta os outros para a categoria de antes (fica só o que a pessoa trocou) e a regra também."""
        with self._conexao() as con:
            for tabela, chave in (("lancamentos", "lancamentos"), ("fatura_itens", "itens")):
                con.executemany(f"UPDATE {tabela} SET categoria_id = ? WHERE id = ?",
                                [(cat, i) for i, cat in feito[chave]])
            if feito["regra"]:
                padrao, antes = feito["regra"]
                if antes is None:
                    con.execute("DELETE FROM regras WHERE padrao = ? AND automatica = 1", (padrao,))
                else:
                    con.execute("UPDATE regras SET categoria_id = ?, automatica = ? WHERE padrao = ?",
                                (*antes, padrao))

    def excluir_lancamentos(self, ids):
        import contas_pagar
        ids = [int(i) for i in ids]
        if not ids:
            return
        apagados = [l for l in self.listar_lancamentos() if l["id"] in set(ids)]
        with self._conexao() as con:
            con.execute(f"DELETE FROM lancamentos WHERE id IN ({','.join('?' * len(ids))})", ids)
        contas_pagar.soltar_pagos(self, apagados)

    def excluir_lancamento(self, lancamento_id):
        self.excluir_lancamentos([lancamento_id])

    def listar_lancamentos(self, ano=None, mes=None, conta_id=None):
        """conta_id: só os lançamentos dessa conta (None = todas)."""
        sql = (
            "SELECT l.id, l.data, l.descricao, l.valor, l.tipo, l.categoria_id,"
            " c.nome AS categoria, l.origem, l.forma, l.pessoa, c.interna, l.conta_id, l.par_id, l.fixa,"
            " ct.nome AS conta"
            " FROM lancamentos l JOIN categorias c ON c.id = l.categoria_id"
            " LEFT JOIN contas ct ON ct.id = l.conta_id"
        )
        filtros, args = [], []
        if conta_id:
            filtros.append("l.conta_id = ?")
            args.append(conta_id)
        if ano:
            filtros.append("strftime('%Y', l.data) = ?")
            args.append(f"{int(ano):04d}")
        if mes:
            filtros.append("strftime('%m', l.data) = ?")
            args.append(f"{int(mes):02d}")
        if filtros:
            sql += " WHERE " + " AND ".join(filtros)
        sql += " ORDER BY l.data DESC, l.id DESC"
        with self._conexao() as con:
            linhas = [dict(r) for r in con.execute(sql, args)]
        for l in linhas:
            l["data"] = date.fromisoformat(l["data"])
        return linhas

    def anos_disponiveis(self):
        with self._conexao() as con:
            anos = [
                int(r[0])
                for r in con.execute(
                    "SELECT DISTINCT strftime('%Y', data) FROM lancamentos"
                    " UNION SELECT DISTINCT substr(vencimento, 1, 4) FROM faturas ORDER BY 1 DESC"
                )
            ]
        hoje = date.today().year
        if hoje not in anos:
            anos.insert(0, hoje)
        return anos

    def ultimo_mes_com_dados(self):
        """(ano, mês) do lançamento mais recente, ou None se não houver lançamentos."""
        with self._conexao() as con:
            r = con.execute("SELECT MAX(data) FROM lancamentos").fetchone()[0]
        if not r:
            return None
        d = date.fromisoformat(r)
        return d.year, d.month

    def resumo(self, ano=None, mes=None):
        lanc = [l for l in self.listar_lancamentos(ano, mes) if not l["interna"]]
        entradas = sum(l["valor"] for l in lanc if l["tipo"] == "entrada")
        saidas = sum(l["valor"] for l in lanc if l["tipo"] == "saida")
        return {"entradas": entradas, "saidas": saidas, "saldo": entradas - saidas}


LIMITE_VALOR = 1_000_000.0


def valor_estranho(valor, data_, hoje=None):
    """Valor ou data que quase sempre são erro de digitação: quem lança precisa confirmar. None se está normal."""
    hoje = hoje or date.today()
    if abs(valor) >= LIMITE_VALOR:
        return "O valor passa de um milhão."
    if data_.year < 2000 or data_.year > hoje.year + 5:
        return f"A data é do ano {data_.year}."
    return None
