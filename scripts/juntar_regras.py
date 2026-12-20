"""Junta arquivos regras-compartilhadas-*.json (enviados por usuários) ao regras_comunidade.json.

Uso (na pasta do app):
    python scripts/juntar_regras.py arquivo1.json arquivo2.json ...          # só mostra o que mudaria
    python scripts/juntar_regras.py --gravar arquivo1.json arquivo2.json ... # grava

Regras que já existem no app ficam de fora. Se pessoas discordarem sobre a mesma loja, a regra
fica de fora e aparece em "Conflitos" para decidir à mão. Depois de gravar, suba o número em VERSAO.
"""
import json
import sys
from collections import defaultdict
from pathlib import Path

PASTA = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PASTA))
from db import ARQ_COMUNIDADE, REGRAS_PADRAO, regra_casa, regras_comunidade  # noqa: E402


def main(args):
    gravar = "--gravar" in args
    arquivos = [a for a in args if a != "--gravar"]
    atuais = regras_comunidade()
    conhecidas = {c["padrao"]: c["categoria"] for c in atuais}
    votos = defaultdict(lambda: defaultdict(int))  # padrao -> categoria -> quantas pessoas
    tipo = {}
    for arq in arquivos:
        dados = json.loads(Path(arq).read_text(encoding="utf-8"))
        for r in dados.get("regras", []):
            if r.get("tipo", "saida") != "saida":
                continue
            votos[r["padrao"]][r["categoria"]] += 1
            tipo[r["padrao"]] = "saida"
    novas, conflitos, ja = [], [], []
    for padrao, cats in sorted(votos.items()):
        if padrao in conhecidas or any(regra_casa(p, padrao) for p, _ in REGRAS_PADRAO):
            ja.append(padrao)
            continue
        if len(cats) > 1:
            conflitos.append((padrao, dict(cats)))
            continue
        novas.append({"padrao": padrao, "categoria": next(iter(cats)), "tipo": tipo[padrao]})
    print(f"Novas ({len(novas)}):")
    for n in novas:
        print(f"  {n['padrao']}  ->  {n['categoria']}")
    print(f"Conflitos ({len(conflitos)}):")
    for p, c in conflitos:
        print(f"  {p}: {c}")
    print(f"Já cobertas pelo app: {len(ja)}")
    if gravar and novas:
        ARQ_COMUNIDADE.write_text(json.dumps({"regras": atuais + novas}, ensure_ascii=False, indent=1) + "\n",
                                  encoding="utf-8")
        print(f"Gravado em {ARQ_COMUNIDADE.name}. Agora suba o número em VERSAO e publique.")


if __name__ == "__main__":
    main(sys.argv[1:])
