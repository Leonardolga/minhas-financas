import encerrar


def test_desliga_so_depois_de_varias_verificacoes_sem_ninguem():
    v = encerrar.Vigia(minutos=10, intervalo_s=30)  # 20 verificações
    assert not v.verificar(1, False)
    assert not any(v.verificar(0, False) for _ in range(19))
    assert v.verificar(0, False)


def test_aba_que_volta_zera_a_contagem():
    v = encerrar.Vigia(minutos=1, intervalo_s=30)  # 2 verificações
    v.verificar(1, False)
    assert not v.verificar(0, False)  # recarregou a página
    assert not v.verificar(1, False)  # voltou
    assert not v.verificar(0, False)
    assert v.verificar(0, False)


def test_celular_ligado_ou_ninguem_ainda_nao_desliga():
    v = encerrar.Vigia(minutos=1, intervalo_s=30)
    assert not any(v.verificar(0, False) for _ in range(10))  # navegador ainda não abriu
    v.verificar(1, False)
    assert not any(v.verificar(0, True) for _ in range(10))  # acesso pelo celular ligado
    assert not v.verificar(0, False)
    assert v.verificar(0, False)


def test_despedida_diz_que_esta_salvo():
    assert "tudo salvo" in encerrar.DESPEDIDA
