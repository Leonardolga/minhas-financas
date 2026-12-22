"""Monta empresas.bin (a base de empresas do app) com os dados públicos de CNPJ da Receita Federal.

Uso (só quem publica versões precisa rodar; leva uns 40 min, a maior parte baixando 6,5 GB):
    pip install duckdb numpy
    python scripts/montar_empresas.py PASTA_DE_TRABALHO [--mes 2026-12]

Precisa de uns 12 GB livres, `unzip` e `iconv`. Dá para interromper e rodar de novo: continua de onde parou.

O que vai para o arquivo (formato descrito em empresas.py):
- nomes de empresas ativas (fantasia e razão social, 20 primeiras letras sem espaços) → categoria, só quando
  pelo menos 85% das empresas com aquele nome são do mesmo setor;
- começos de nome que dizem o setor sozinhos ("DROGARIA", "RESTAURANTE"…), no lugar de milhares de nomes;
- raiz do CNPJ → categoria dos empresários individuais/MEI. O nome deles é o nome da pessoa, então fica de FORA:
  só vai o número;
- primeiros nomes e sobrenomes comuns (palavras soltas), para o app não confundir pessoa com empresa.
  Empresa cujo nome é só um nome de pessoa também fica de fora.
Nenhum dado de quem usa o app entra aqui.
"""
import argparse
import json
import re
import struct
import subprocess
import time
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
# Pasta pública da Receita (o código do compartilhamento muda de vez em quando: ver arquivos.receitafederal.gov.br)
COMPARTILHAMENTO = "gn672Ad4CF8N6TK"
SITE = "https://arquivos.receitafederal.gov.br/public.php/webdav/Dados/Cadastros/CNPJ/"

# Atividade principal (CNAE) → categoria do app. O prefixo mais longo vence. O que não está aqui (indústria,
# atacado, serviços para empresas) só serve para saber que um nome é ambíguo.
SETORES = {
    "Alimentação": "5611 5612 5620103 5620104 4721101 4721102 4721104 1091102 1053800 4723700",
    "Mercado": "4711 4712 4721103 4722 4724 4729602 4729699 4639701 4691500",
    "Farmácia": "4771701 4771702 4771703",
    "Pet": "4771704 4789004 7500100 9609203 9609207 9609208",
    "Transporte": "4731800 5221400 5223100 4912 4921 4922 4923 4929 5111100 5229001 5222200 5091",
    "Carro": "4520 4530703 4530704 4530705 4543900 4541205 4541206 4541207 5229002 8599601",
    "Saúde": "861 862 863 864 865 8660700 8690 6550200 6520100 4774100 4773300",
    "Educação": "8511 8512 8513 852 853 854 8592 8593 8599",
    "Lazer": "5914600 9001 9102 9103 9311500 9312300 9313100 9319 9321200 9329 5510 5590 7911200 7912100"
             " 7990200 8591100 4950700",
    "Compras": "4713 4741 4742 4743 4744 4751 4752 4753 4754 4755 4756 4757 4759 4761 4762 4763 4772 4781 4782"
               " 4783 4785 4789",
    "Internet/Celular": "6110 6120 6141800 6142600 6143400 6190601",
    "Moradia": "6821802 6822600 8112500",
    "Contas e serviços": "3514 3520402 3600601 4784900",
    "Seguro": "6511101 6512000",
    "Impostos": "8411600",
    "Cabeleireiro": "9602501 9602502",
}
LETRAS = 20          # tamanho máximo guardado de cada nome
PUREZA = 0.85        # parte das empresas com o nome que precisa ser do mesmo setor
PUREZA_GRUPO = 0.93  # idem, para um começo de nome valer sozinho...
MINIMO_GRUPO = 20    # ...com pelo menos este tanto de empresas
MINIMO_PESSOA = 300  # vezes que uma palavra aparece em nome de pessoa para contar como tal
BLOCO_NOMES = 2048
BLOCO_RAIZES = 4096
PEDACO = 48 * 2**20


# ---------------------------------------------------------------- baixar
def _curl(*args):
    return subprocess.run(["curl", "-s", "-f", "-u", COMPARTILHAMENTO + ":", *args], capture_output=True).stdout


def baixar(pasta, mes):
    if not mes:
        lista = _curl("-X", "PROPFIND", "-H", "Depth: 1", SITE).decode()
        mes = max(re.findall(r"/(\d{4}-\d{2})/</d:href>", lista))
    lista = _curl("-X", "PROPFIND", "-H", "Depth: 1", f"{SITE}{mes}/").decode()
    tamanhos = {h.split("/")[-1]: int(n) for h, n in
                re.findall(r"<d:href>([^<]*zip)</d:href>.*?getcontentlength>(\d+)", lista, re.S)}
    feitos_arq = pasta / f"baixados-{mes}.txt"
    feitos = set(feitos_arq.read_text().split()) if feitos_arq.exists() else set()
    tarefas = []
    for nome, tam in tamanhos.items():
        if not re.match(r"(Estabelecimentos|Empresas)\d", nome) or (pasta / f"{nome[:-4]}.parquet").exists():
            continue
        if not (pasta / nome).exists():
            with open(pasta / nome, "wb") as f:
                f.truncate(tam)
        tarefas += [(nome, a, min(a + PEDACO, tam) - 1) for a in range(0, tam, PEDACO)]

    def pegar(tarefa):
        nome, a, b = tarefa
        if f"{nome}:{a}" in feitos:
            return
        for _ in range(12):
            dados = _curl("--max-time", "600", "-r", f"{a}-{b}", f"{SITE}{mes}/{nome}")
            if len(dados) == b - a + 1:
                with open(pasta / nome, "r+b") as f:
                    f.seek(a)
                    f.write(dados)
                with open(feitos_arq, "a") as f:
                    f.write(f"{nome}:{a}\n")
                return
            time.sleep(5)
        raise RuntimeError(f"não consegui baixar {nome} ({a})")

    with ThreadPoolExecutor(10) as p:
        list(p.map(pegar, tarefas))
    return mes


# ---------------------------------------------------------------- ler
def converter(pasta):
    """Cada .zip vira um .parquet só com as colunas usadas (e só empresas ativas)."""
    import duckdb
    for z in sorted(pasta.glob("E*.zip")):
        saida = pasta / f"{z.stem}.parquet"
        if saida.exists():
            continue
        if z.stem.startswith("Est"):
            n, onde = 30, "WHERE c05 = '02'"
            campos = "c00 raiz, c03 = '1' matriz, c04 fantasia, c11 cnae"
        else:
            n, onde, campos = 7, "", "c00 raiz, c01 razao, c02 natureza"
        colunas = "{" + ",".join(f"'c{i:02d}':'VARCHAR'" for i in range(n)) + "}"
        fonte = subprocess.Popen(f"unzip -p '{z}' | iconv -f latin1 -t utf8 | tr -d '\\000'", shell=True,
                                 stdout=subprocess.PIPE)
        con = duckdb.connect()
        con.execute(f"COPY (SELECT {campos} FROM read_csv('/dev/fd/{fonte.stdout.fileno()}', delim=';', quote='\"',"
                    f" escape='\"', header=false, auto_detect=false, columns={colunas}, ignore_errors=true,"
                    f" strict_mode=false, null_padding=true, parallel=false) {onde}) TO '{saida}.tmp' (FORMAT parquet)")
        Path(f"{saida}.tmp").rename(saida)
        z.unlink()
        print("lido", z.stem, flush=True)


def tabelas(pasta):
    """Devolve (nomes, raizes, palavras de nome de gente) já contados."""
    import duckdb
    con = duckdb.connect()
    con.execute(f"SET temp_directory = '{pasta}/tmp'; SET memory_limit = '10GB'; SET preserve_insertion_order = false")
    con.execute(f"CREATE VIEW est AS SELECT * FROM '{pasta}/Estabelecimentos*.parquet'")
    con.execute(f"CREATE VIEW emp AS SELECT * FROM '{pasta}/Empresas*.parquet'")
    con.execute("CREATE TABLE setor (p VARCHAR, cat VARCHAR)")
    con.executemany("INSERT INTO setor VALUES (?, ?)", [(p, c) for c, ps in SETORES.items() for p in ps.split()])
    con.execute("CREATE TABLE cn AS SELECT cnae, coalesce(arg_max(cat, length(p)), '') cat FROM"
                " (SELECT DISTINCT cnae FROM est) LEFT JOIN setor ON starts_with(cnae, p) GROUP BY 1")
    # mesmo preparo de empresas.nucleo()
    con.execute("CREATE MACRO limpa(s) AS trim(regexp_replace(regexp_replace(upper(strip_accents(s)),"
                " '[^A-Z0-9 ]', ' ', 'g'), ' +', ' ', 'g'))")
    con.execute("CREATE MACRO nucleo(s) AS regexp_replace(limpa(s),"
                " '( (LTDA|ME|EPP|EIRELI|S A|SA|MEI|CIA|LIMITADA|UNIPESSOAL))+$', '')")
    # nomes de gente: palavras comuns nos empresários individuais, cujo nome empresarial é o da pessoa
    con.execute(r"""
        CREATE TABLE gente AS SELECT string_split(trim(regexp_replace(limpa(razao), '[0-9]+', '', 'g')), ' ') ps
        FROM emp WHERE natureza = '2135'""")
    con.execute(f"""
        CREATE TABLE sobrenomes AS SELECT p FROM (SELECT p, count(*) n FROM (SELECT unnest(ps) p FROM gente) GROUP BY 1)
        LEFT JOIN (SELECT p, count(*) e FROM (SELECT unnest(string_split(limpa(fantasia), ' ')) p FROM est
                   WHERE fantasia <> '') GROUP BY 1) USING (p)
        WHERE n >= {MINIMO_PESSOA} AND length(p) >= 2 AND coalesce(e, 0) < n / 2""")
    # "CASA", "AUTO", "BAR" também abrem nome de individual; nas outras empresas são bem mais comuns
    con.execute(f"""
        CREATE TABLE primeiros AS SELECT p FROM (SELECT ps[1] p, count(*) n FROM gente GROUP BY 1)
        LEFT JOIN (SELECT split_part(limpa(fantasia), ' ', 1) p, count(*) e FROM est WHERE fantasia <> '' GROUP BY 1)
        USING (p) WHERE n >= {MINIMO_PESSOA} AND length(p) >= 3 AND coalesce(e, 0) < n / 2""")
    sobrenomes = {p for p, in con.execute("SELECT p FROM sobrenomes").fetchall()}
    primeiros = {p for p, in con.execute("SELECT p FROM primeiros").fetchall()}
    nomes = con.execute(f"""
        WITH j AS (SELECT e.fantasia f, m.razao r, m.natureza = '2135' individual, cn.cat cat
                   FROM est e JOIN cn USING (cnae) LEFT JOIN emp m USING (raiz)),
        k AS (SELECT nucleo(f) n, cat FROM j WHERE f <> ''
                AND (individual IS NOT TRUE OR NOT contains(limpa(r), nucleo(f)))
              UNION ALL SELECT nucleo(r) n, cat FROM j WHERE r <> '' AND individual IS NOT TRUE)
        SELECT left(replace(n, ' ', ''), {LETRAS}) k, cat, count(*)::INT n,
               CASE WHEN bool_and(split_part(n, ' ', 1) IN (SELECT p FROM primeiros)) THEN min(n) END talvez_pessoa
        FROM k WHERE length(replace(n, ' ', '')) >= 4 GROUP BY ALL""").fetchnumpy()
    import numpy as np
    fica = np.fromiter((not isinstance(x, str) or not all(p in sobrenomes for p in x.split())
                        for x in nomes.pop("talvez_pessoa").tolist()), bool, len(nomes["k"]))
    nomes = {c: v[fica] for c, v in nomes.items()}
    raizes = con.execute("""
        SELECT raiz::INT r, arg_max(cat, matriz::INT) cat FROM est JOIN cn USING (cnae) JOIN emp USING (raiz)
        WHERE natureza = '2135' AND regexp_full_match(raiz, '[0-9]{8}') AND cat <> ''
        GROUP BY 1 ORDER BY 1""").fetchnumpy()
    return nomes, raizes, {"primeiros": sorted(primeiros), "sobrenomes": sorted(sobrenomes - primeiros)}


# ---------------------------------------------------------------- resumir
def resumir(nomes, categorias):
    """Escolhe o que vale guardar. Devolve arrays (chave, categoria, quantas até 5, letras mínimas)."""
    import numpy as np
    ids = {c: i + 1 for i, c in enumerate(categorias)}
    ids[""] = 0
    qtd_cat = len(ids)
    k = np.array(nomes["k"], dtype=f"S{LETRAS}")
    cat = np.fromiter((ids[c] for c in nomes["cat"]), np.int64, len(k))
    ordem = np.argsort(k, kind="stable")
    k, cat, n = k[ordem], cat[ordem], nomes["n"].astype(np.int64)[ordem]
    letras = k.view("u1").reshape(-1, LETRAS)
    muda = np.logical_or.accumulate(
        np.vstack([np.ones((1, LETRAS), bool), letras[1:] != letras[:-1]]), axis=1)

    def nivel(tam):
        """Agrupa pelas `tam` primeiras letras: (grupo de cada linha, setor campeão, pureza, total)."""
        g = np.cumsum(muda[:, tam - 1]) - 1
        m = np.bincount(g * qtd_cat + cat, weights=n, minlength=(g[-1] + 1) * qtd_cat).reshape(-1, qtd_cat)
        campeao = m.argmax(1)
        return g, campeao, m.max(1) / m.sum(1), m.sum(1)

    # letras mínimas: com este tanto (ou mais) de letras do nome, o setor já é um só
    minimo = np.full(len(k), 5)
    grupo_em = np.full(len(k), 99)
    for tam in range(5, LETRAS + 1):
        g, campeao, pureza, total = nivel(tam)
        minimo[((pureza < PUREZA) | (campeao == 0))[g]] = tam + 1
        if 6 <= tam < LETRAS:
            bom = ((pureza >= PUREZA_GRUPO) & (total >= MINIMO_GRUPO) & (campeao > 0))[g] & (grupo_em == 99)
            grupo_em[bom] = tam
    inicio = np.flatnonzero(muda[:, LETRAS - 1])
    _, campeao, pureza, total = nivel(LETRAS)
    chave, grupo_em = k[inicio], grupo_em[inicio]
    minimo = np.maximum.reduceat(minimo, inicio)
    fica = (pureza >= PUREZA) & (campeao > 0) & (grupo_em == 99)
    partes = [(chave[fica], campeao[fica], total[fica], minimo[fica])]
    for tam in range(6, LETRAS):
        m = grupo_em[np.cumsum(muda[:, LETRAS - 1]) - 1] == tam  # linhas originais do grupo
        if m.any():
            comeco, inv = np.unique(np.array([x[:tam] for x in k[m].tolist()], dtype=k.dtype), return_inverse=True)
            soma = np.zeros((len(comeco), qtd_cat))
            np.add.at(soma, (inv, cat[m]), n[m])
            partes.append((comeco, soma.argmax(1), soma.sum(1), np.zeros(len(comeco), int)))
    chave, campeao, total, minimo = (np.concatenate(x) for x in zip(*partes))
    o = np.argsort(chave, kind="stable")
    return chave[o], campeao[o] - 1, np.minimum(total[o], 5).astype(int), minimo[o]


# ---------------------------------------------------------------- gravar
def _varint(x):
    b = bytearray()
    while x > 127:
        b.append(x & 127 | 128)
        x >>= 7
    b.append(x)
    return bytes(b)


def gravar(arquivo, mes, categorias, nomes, raizes, pessoas):
    corpo, indice_nomes, indice_raizes = bytearray(), [], []
    chave, cat, n, minimo = nomes
    for i in range(0, len(chave), BLOCO_NOMES):
        ks = chave[i:i + BLOCO_NOMES].tolist()
        anterior, iguais, restos = b"", bytearray(), []
        for x in ks:
            j = 0
            while j < min(len(anterior), len(x)) and anterior[j] == x[j]:
                j += 1
            iguais.append(j)
            restos.append(x[j:])
            anterior = x
        dados = (bytes(iguais) + bytes(int(c) | int(q) << 4 for c, q in zip(cat[i:i + BLOCO_NOMES], n[i:i + BLOCO_NOMES]))
                 + bytes(int(m) for m in minimo[i:i + BLOCO_NOMES]) + b"\n".join(restos))
        z = zlib.compress(dados, 9)
        indice_nomes.append([ks[0].decode(), len(ks), len(corpo), len(z)])
        corpo += z
    ids = {c: i for i, c in enumerate(categorias)}
    r, rc = raizes["r"].tolist(), [ids[c] for c in raizes["cat"]]
    for i in range(0, len(r), BLOCO_RAIZES):
        rs = r[i:i + BLOCO_RAIZES]
        dados = bytes(rc[i:i + BLOCO_RAIZES]) + b"".join(_varint(b - a) for a, b in zip([rs[0]] + rs, rs))
        z = zlib.compress(dados, 9)
        indice_raizes.append([rs[0], len(rs), len(corpo), len(z)])
        corpo += z
    cabecalho = zlib.compress(json.dumps({
        "mes": mes, "categorias": categorias, "nomes": indice_nomes, "raizes": indice_raizes, "pessoas": pessoas,
        "quantos_nomes": len(chave), "quantas_raizes": len(r)}, ensure_ascii=False, separators=(",", ":")).encode(), 9)
    Path(arquivo).write_bytes(b"MFEMP1\n\0" + struct.pack("<I", len(cabecalho)) + cabecalho + bytes(corpo))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("pasta", type=Path)
    ap.add_argument("--mes", help="AAAA-MM; sem isso, o mais novo")
    ap.add_argument("--sem-baixar", action="store_true", help="usa os .parquet que já estão na pasta (exige --mes)")
    ap.add_argument("--saida", type=Path, default=RAIZ / "empresas.bin")
    a = ap.parse_args()
    a.pasta.mkdir(parents=True, exist_ok=True)
    if a.sem_baixar and not a.mes:
        ap.error("--sem-baixar exige --mes")
    mes = a.mes if a.sem_baixar else baixar(a.pasta, a.mes)
    converter(a.pasta)
    nomes, raizes, pessoas = tabelas(a.pasta)
    categorias = list(SETORES)
    resumo = resumir(nomes, categorias)
    gravar(a.saida, mes, categorias, resumo, raizes, pessoas)
    print(f"{a.saida}: {len(resumo[0]):,} nomes, {len(raizes['r']):,} CNPJs, {len(pessoas['primeiros']):,} primeiros nomes,"
          f" {a.saida.stat().st_size / 2**20:.1f} MB")


if __name__ == "__main__":
    main()
