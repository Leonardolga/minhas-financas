-- banco como era na versão 22 (valores em REAL), para testar a passagem para centavos
CREATE TABLE categorias (
                    id INTEGER PRIMARY KEY,
                    nome TEXT NOT NULL,
                    tipo TEXT NOT NULL CHECK (tipo IN ('entrada','saida')), interna INTEGER NOT NULL DEFAULT 0, icone TEXT,
                    UNIQUE (nome, tipo)
                );
CREATE TABLE lancamentos (
                    id INTEGER PRIMARY KEY,
                    data TEXT NOT NULL,
                    descricao TEXT NOT NULL,
                    valor REAL NOT NULL CHECK (valor > 0),
                    tipo TEXT NOT NULL CHECK (tipo IN ('entrada','saida')),
                    categoria_id INTEGER NOT NULL REFERENCES categorias(id),
                    origem TEXT NOT NULL DEFAULT 'manual',
                    criado_em TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                , chave_importacao TEXT, forma TEXT, pessoa TEXT, conta_id INTEGER REFERENCES contas(id), par_id INTEGER, fixa INTEGER);
CREATE TABLE regras (
                    id INTEGER PRIMARY KEY,
                    padrao TEXT NOT NULL UNIQUE,
                    categoria_id INTEGER NOT NULL REFERENCES categorias(id) ON DELETE CASCADE
                , automatica INTEGER NOT NULL DEFAULT 0);
CREATE TABLE config (chave TEXT PRIMARY KEY, valor TEXT NOT NULL);
CREATE TABLE orcamento (
                categoria_id INTEGER PRIMARY KEY REFERENCES categorias(id) ON DELETE CASCADE,
                valor REAL NOT NULL CHECK (valor >= 0)
            );
CREATE TABLE orcamento_historico (
                id INTEGER PRIMARY KEY,
                categoria_id INTEGER NOT NULL REFERENCES categorias(id) ON DELETE CASCADE,
                valor_anterior REAL,
                valor_novo REAL,
                alterado_em TEXT NOT NULL DEFAULT (datetime('now', '-3 hours'))
            );
CREATE TABLE faturas (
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
CREATE TABLE fatura_itens (
                        id INTEGER PRIMARY KEY,
                        fatura_id INTEGER NOT NULL REFERENCES faturas(id) ON DELETE CASCADE,
                        data TEXT NOT NULL,
                        descricao TEXT NOT NULL,
                        parcela TEXT NOT NULL DEFAULT '',
                        valor REAL NOT NULL,
                        internacional INTEGER NOT NULL DEFAULT 0,
                        categoria_id INTEGER NOT NULL REFERENCES categorias(id)
                    );
CREATE TABLE contas (id INTEGER PRIMARY KEY, nome TEXT UNIQUE NOT NULL, banco TEXT NOT NULL DEFAULT '', numero TEXT NOT NULL DEFAULT '', saldo REAL, saldo_data TEXT);
CREATE TABLE metas (id INTEGER PRIMARY KEY, nome TEXT NOT NULL, alvo REAL NOT NULL, prazo TEXT, inicial REAL NOT NULL DEFAULT 0, usar_poupanca INTEGER NOT NULL DEFAULT 1, criada TEXT NOT NULL, parte REAL NOT NULL DEFAULT 100);
CREATE TABLE calculadora (id INTEGER PRIMARY KEY, tipo TEXT NOT NULL, nome TEXT NOT NULL, valor REAL NOT NULL, dia INTEGER, criado TEXT NOT NULL, grupo TEXT);
CREATE TABLE previstos (id INTEGER PRIMARY KEY, data TEXT NOT NULL, descricao TEXT NOT NULL, valor REAL NOT NULL, tipo TEXT NOT NULL, categoria TEXT NOT NULL DEFAULT '', conta_id INTEGER);
CREATE TABLE alteracoes (tabela TEXT, linha INTEGER, quando TEXT, PRIMARY KEY (tabela, linha));
CREATE INDEX idx_lanc_data ON lancamentos(data);
CREATE UNIQUE INDEX idx_lanc_chave ON lancamentos(chave_importacao);
CREATE INDEX idx_fatura_itens ON fatura_itens(fatura_id);
CREATE TRIGGER s3_categorias_ins AFTER INSERT ON categorias BEGIN DELETE FROM alteracoes WHERE tabela = 'categorias' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('categorias', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_categorias_upd AFTER UPDATE ON categorias BEGIN DELETE FROM alteracoes WHERE tabela = 'categorias' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('categorias', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_categorias_del AFTER DELETE ON categorias BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou categorias' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou categorias', OLD.rowid, datetime('now')); END;
CREATE TRIGGER s3_contas_ins AFTER INSERT ON contas BEGIN DELETE FROM alteracoes WHERE tabela = 'contas' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('contas', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_contas_upd AFTER UPDATE ON contas BEGIN DELETE FROM alteracoes WHERE tabela = 'contas' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('contas', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_contas_del AFTER DELETE ON contas BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou contas' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou contas', OLD.rowid, datetime('now')); END;
CREATE TRIGGER s3_regras_ins AFTER INSERT ON regras BEGIN DELETE FROM alteracoes WHERE tabela = 'regras' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('regras', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_regras_upd AFTER UPDATE ON regras BEGIN DELETE FROM alteracoes WHERE tabela = 'regras' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('regras', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_regras_del AFTER DELETE ON regras BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou regras' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou regras', OLD.rowid, datetime('now')); END;
CREATE TRIGGER s3_faturas_ins AFTER INSERT ON faturas BEGIN DELETE FROM alteracoes WHERE tabela = 'faturas' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('faturas', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_faturas_upd AFTER UPDATE ON faturas BEGIN DELETE FROM alteracoes WHERE tabela = 'faturas' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('faturas', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_faturas_del AFTER DELETE ON faturas BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou faturas' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou faturas', OLD.rowid, datetime('now')); END;
CREATE TRIGGER s3_fatura_itens_ins AFTER INSERT ON fatura_itens BEGIN DELETE FROM alteracoes WHERE tabela = 'fatura_itens' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('fatura_itens', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_fatura_itens_upd AFTER UPDATE ON fatura_itens BEGIN DELETE FROM alteracoes WHERE tabela = 'fatura_itens' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('fatura_itens', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_fatura_itens_del AFTER DELETE ON fatura_itens BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou fatura_itens' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou fatura_itens', OLD.rowid, datetime('now')); END;
CREATE TRIGGER s3_lancamentos_ins AFTER INSERT ON lancamentos BEGIN DELETE FROM alteracoes WHERE tabela = 'lancamentos' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('lancamentos', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_lancamentos_upd AFTER UPDATE ON lancamentos BEGIN DELETE FROM alteracoes WHERE tabela = 'lancamentos' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('lancamentos', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_lancamentos_del AFTER DELETE ON lancamentos BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou lancamentos' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou lancamentos', OLD.rowid, datetime('now')); END;
CREATE TRIGGER s3_previstos_ins AFTER INSERT ON previstos BEGIN DELETE FROM alteracoes WHERE tabela = 'previstos' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('previstos', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_previstos_upd AFTER UPDATE ON previstos BEGIN DELETE FROM alteracoes WHERE tabela = 'previstos' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('previstos', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_previstos_del AFTER DELETE ON previstos BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou previstos' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou previstos', OLD.rowid, datetime('now')); END;
CREATE TRIGGER s3_orcamento_ins AFTER INSERT ON orcamento BEGIN DELETE FROM alteracoes WHERE tabela = 'orcamento' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('orcamento', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_orcamento_upd AFTER UPDATE ON orcamento BEGIN DELETE FROM alteracoes WHERE tabela = 'orcamento' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('orcamento', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_orcamento_del AFTER DELETE ON orcamento BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou orcamento' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou orcamento', OLD.rowid, datetime('now')); END;
CREATE TRIGGER s3_metas_ins AFTER INSERT ON metas BEGIN DELETE FROM alteracoes WHERE tabela = 'metas' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('metas', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_metas_upd AFTER UPDATE ON metas BEGIN DELETE FROM alteracoes WHERE tabela = 'metas' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('metas', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_metas_del AFTER DELETE ON metas BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou metas' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou metas', OLD.rowid, datetime('now')); END;
CREATE TRIGGER s3_calculadora_ins AFTER INSERT ON calculadora BEGIN DELETE FROM alteracoes WHERE tabela = 'calculadora' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('calculadora', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_calculadora_upd AFTER UPDATE ON calculadora BEGIN DELETE FROM alteracoes WHERE tabela = 'calculadora' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('calculadora', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_calculadora_del AFTER DELETE ON calculadora BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou calculadora' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou calculadora', OLD.rowid, datetime('now')); END;
CREATE TRIGGER s3_config_ins AFTER INSERT ON config WHEN NEW.chave NOT LIKE 'sinc_%' BEGIN DELETE FROM alteracoes WHERE tabela = 'config' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('config', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_config_upd AFTER UPDATE ON config WHEN NEW.chave NOT LIKE 'sinc_%' BEGIN DELETE FROM alteracoes WHERE tabela = 'config' AND linha = NEW.rowid; INSERT INTO alteracoes VALUES ('config', NEW.rowid, datetime('now')); END;
CREATE TRIGGER s3_config_del AFTER DELETE ON config WHEN OLD.chave NOT LIKE 'sinc_%' BEGIN DELETE FROM alteracoes WHERE tabela = '!apagou config' AND linha = OLD.rowid; INSERT INTO alteracoes VALUES ('!apagou config', OLD.rowid, datetime('now')); END;
PRAGMA user_version = 22;
