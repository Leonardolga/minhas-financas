from datetime import date

import dicas

CATS = {"Saúde", "Mercado", "Compras", "Moradia", "Transporte", "Pet", "Alimentação"}


def test_palpite_pelo_nome():
    assert dicas.palpite_pelo_nome("A P S A BENEFICIOS", CATS)[0] == "Saúde"
    assert dicas.palpite_pelo_nome("CONDOMINIO EDIFICIO SOL", CATS)[0] == "Moradia"
    assert dicas.palpite_pelo_nome("POSTO PETROBRAS", CATS)[0] == "Transporte"
    assert dicas.palpite_pelo_nome("PETROBRAS DISTRIB", CATS)[0] is None  # não é pet
    assert dicas.palpite_pelo_nome("ESCOLA ABC", CATS) == (None, None) or \
        dicas.palpite_pelo_nome("ESCOLA ABC", CATS)[0] is None  # Educação não existe nesta lista
    assert dicas.palpite_pelo_nome("PORTO SEGURO SEGUROS", CATS) == (None, "o nome lembra seguro (de carro, casa ou vida)")


def test_pistas_recorrencia_boleto_parcela():
    h = [("BOLETO EMPRESA X", date(2026, 1, 5), 300.0), ("BOLETO EMPRESA X", date(2026, 2, 5), 310.0),
         ("BOLETO EMPRESA X", date(2026, 3, 5), 900.0)]
    palpite, p = dicas.pistas("BOLETO EMPRESA X", 305.0, date(2026, 3, 5), CATS, h, forma="Boleto")
    assert palpite is None
    assert any("2 meses" in t for t in p) and any("boleto" in t for t in p)
    _, p = dicas.pistas("LOJA Y", 50.0, None, CATS, [("LOJA Y", date(2026, 1, 1), 50.0),
                                                      ("LOJA Y", date(2026, 2, 1), 50.0)], parcela="02/10")
    assert any("parcelada" in t for t in p) and not any("meses" in t for t in p)
