import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import relatorio  # noqa: E402


def test_gera_pdf_com_acentos_e_emojis():
    d = {"perfil": "Ana", "ano": 2026, "mes": 11, "gerado_em": "21/12/2026", "conta": None,
         "atual": {"entradas": 5000.0, "saidas": 3200.5, "saldo": 1799.5},
         "anterior": {"entradas": 4800.0, "saidas": 3500.0},
         "fixas": {"fixas": 1800.0, "variaveis": 1100.5, "poupanca": 300.0, "sobra_depois_fixas": 3200.0},
         "categorias": [("🏠 Moradia", 1500.0), ("🛒 Mercado", 700.0), ("Farmácia", 120.0)],
         "orcamento": [("Mercado", 700.0, 600.0), ("Lazer", 100.0, 300.0)],
         "serie": [("jun", 4000, 3000), ("jul", 4200, 3900), ("ago", 5000, 3200)],
         "avisos": ["Enel veio 70% acima do normal → confira", "Netflix: assinatura nova"],
         "metas": [("Viagem", 1200.0, 5000.0, "Guarde R$ 633,33 por mês até junho")]}
    pdf = relatorio.gerar(d)
    assert pdf[:5] == b"%PDF-" and len(pdf) > 1500
    assert relatorio._t("🏠 Moradia → ok") == "Moradia -> ok"
