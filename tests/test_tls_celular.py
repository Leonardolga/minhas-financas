"""Acesso pelo celular cifrado: a porta da rede fala só HTTPS e repassa ao app marcada como "de fora"."""
import socket
import ssl
import threading

import pytest
from cryptography import x509

import tls_celular as T


def _app_falso():
    """Um "app" que responde com o endereço de quem ligou."""
    s = socket.create_server(("127.0.0.1", 0))

    def atender():
        while True:
            try:
                c, quem = s.accept()
            except OSError:
                return
            with c:
                c.recv(100)
                c.sendall(quem[0].encode())

    threading.Thread(target=atender, daemon=True).start()
    return s


def _pedir(porta, cert):
    ctx = ssl.create_default_context(cafile=str(cert))
    with socket.create_connection(("127.0.0.1", porta), timeout=5) as s, \
            ctx.wrap_socket(s, server_hostname="127.0.0.1") as t:
        t.sendall(b"oi")
        return t.recv(100).decode()


def test_certificado_vale_para_o_endereco_e_e_reaproveitado(tmp_path):
    cert, chave = T.certificado(tmp_path, "192.168.0.10")
    nomes = x509.load_pem_x509_certificate(cert.read_bytes()).extensions.get_extension_for_class(
        x509.SubjectAlternativeName).value
    assert "192.168.0.10" in [str(i) for i in nomes.get_values_for_type(x509.IPAddress)]
    antes = cert.read_bytes()
    assert T.certificado(tmp_path, "192.168.0.10")[0].read_bytes() == antes
    assert T.certificado(tmp_path, "192.168.0.77")[0].read_bytes() != antes  # o roteador trocou o endereço


def test_repassa_cifrado_e_nunca_como_o_proprio_pc(tmp_path):
    app = _app_falso()
    ponte = T.Ponte(app.getsockname()[1], *T.certificado(tmp_path, "127.0.0.1"), porta=0, escutar="127.0.0.1")
    try:
        quem = _pedir(ponte.porta, tmp_path / T.CERT)
        assert quem.startswith("127.") and quem != "127.0.0.1"
        with socket.create_connection(("127.0.0.1", ponte.porta), timeout=5) as s:  # sem cifrar não passa
            s.sendall(b"GET / HTTP/1.1\r\n\r\n")
            try:
                assert b"127." not in s.recv(100)
            except OSError:
                pass
    finally:
        ponte.parar()
        app.close()
    with pytest.raises(OSError):
        _pedir(ponte.porta, tmp_path / T.CERT)


def test_cada_aparelho_tem_o_seu_endereco():
    a, b = T.origem("192.168.0.20"), T.origem("192.168.0.21")
    assert a != b and a == T.origem("192.168.0.20")
    assert all(x.startswith("127.") and x != "127.0.0.1" for x in (a, b))
