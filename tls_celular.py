"""A porta do acesso pelo celular: fala HTTPS com a rede de casa e repassa ao app, que continua só no
próprio PC (127.0.0.1). O que passa pelo Wi-Fi vai cifrado.

O certificado é feito aqui mesmo (ninguém de fora o assina), por isso o celular avisa na primeira vez.
Cada aparelho chega ao app por um endereço 127.x.y.z diferente de 127.0.0.1: assim o app sabe que não é o
próprio computador (pede o código) e conta as tentativas erradas por aparelho.
"""
import asyncio
import hashlib
import ipaddress
import ssl
import threading
from datetime import datetime, timedelta, timezone
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID

PASTA = Path(__file__).parent
CERT, CHAVE = "celular-cert.pem", "celular-chave.pem"
PORTA = 8502


def certificado(pasta=PASTA, ip="127.0.0.1"):
    """(certificado, chave). Refaz quando falta, está vencendo ou o endereço do PC na rede mudou."""
    pasta = Path(pasta)
    cert_arq, chave_arq = pasta / CERT, pasta / CHAVE
    agora = datetime.now(timezone.utc)
    endereco = ipaddress.ip_address(ip)
    try:
        atual = x509.load_pem_x509_certificate(cert_arq.read_bytes())
        nomes = atual.extensions.get_extension_for_class(x509.SubjectAlternativeName).value
        if (chave_arq.exists() and endereco in nomes.get_values_for_type(x509.IPAddress)
                and atual.not_valid_after_utc - agora > timedelta(days=30)):
            return cert_arq, chave_arq
    except (OSError, ValueError, x509.ExtensionNotFound):
        pass
    chave = ec.generate_private_key(ec.SECP256R1())
    nome = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "Minhas Financas")])
    cert = (x509.CertificateBuilder().subject_name(nome).issuer_name(nome).public_key(chave.public_key())
            .serial_number(x509.random_serial_number())
            .not_valid_before(agora - timedelta(days=1)).not_valid_after(agora + timedelta(days=397))
            .add_extension(x509.SubjectAlternativeName([x509.IPAddress(endereco), x509.DNSName("localhost")]), False)
            .add_extension(x509.BasicConstraints(ca=False, path_length=None), True)
            .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), False)
            .sign(chave, hashes.SHA256()))
    chave_arq.write_bytes(chave.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                              serialization.NoEncryption()))
    cert_arq.write_bytes(cert.public_bytes(serialization.Encoding.PEM))
    return cert_arq, chave_arq


def origem(ip_do_aparelho):
    h = hashlib.sha256(str(ip_do_aparelho).encode()).digest()
    return f"127.{1 + h[0] % 254}.{h[1]}.{1 + h[2] % 254}"


class Ponte:
    def __init__(self, destino, cert, chave, porta=PORTA, escutar="0.0.0.0"):
        self.destino = destino
        self.cert = Path(cert).read_bytes()
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.minimum_version = ssl.TLSVersion.TLSv1_2
        ctx.load_cert_chain(cert, chave)
        # laço "Selector": o padrão do Windows fecha a porta quando uma conexão cai (ver rodar.py)
        self._laco = asyncio.SelectorEventLoop()
        self._abertas = set()
        try:
            self._servidor = self._laco.run_until_complete(
                asyncio.start_server(self._atender, escutar, porta, ssl=ctx))
        except OSError:
            self._laco.close()
            raise
        self.porta = self._servidor.sockets[0].getsockname()[1]
        self._fio = threading.Thread(target=self._laco.run_forever, daemon=True)
        self._fio.start()

    async def _atender(self, de_fora, para_fora):
        tarefa = asyncio.current_task()
        self._abertas.add(tarefa)
        escritores = [para_fora]
        try:
            aparelho = para_fora.get_extra_info("peername")[0]
            # sem o endereço 127.x não há repasse: nunca chegar ao app parecendo o próprio PC
            do_app, para_app = await asyncio.open_connection("127.0.0.1", self.destino,
                                                             local_addr=(origem(aparelho), 0))
            escritores.append(para_app)
            await asyncio.gather(self._copiar(de_fora, para_app), self._copiar(do_app, para_fora))
        except (OSError, asyncio.CancelledError):
            pass
        finally:
            for e in escritores:
                e.close()
            self._abertas.discard(tarefa)

    @staticmethod
    async def _copiar(de, para):
        try:
            while dados := await de.read(65536):
                para.write(dados)
                await para.drain()
        finally:
            para.close()

    def parar(self):
        async def fechar():
            self._servidor.close()
            for t in list(self._abertas):
                t.cancel()
            await asyncio.gather(*self._abertas, return_exceptions=True)

        asyncio.run_coroutine_threadsafe(fechar(), self._laco).result(5)
        self._laco.call_soon_threadsafe(self._laco.stop)
        self._fio.join(5)
        self._laco.close()


_ponte = None
_trava = threading.Lock()


def ajustar(ligado, destino, ip, pasta=PASTA):
    """Liga, desliga ou refaz a ponte conforme a configuração. Devolve o erro (texto) ou ""."""
    global _ponte
    with _trava:
        try:
            cert = certificado(pasta, ip or "127.0.0.1") if ligado else None
            if _ponte and (not ligado or _ponte.cert != cert[0].read_bytes() or _ponte.destino != destino):
                _ponte.parar()
                _ponte = None
            if ligado and not _ponte:
                _ponte = Ponte(destino, *cert)
        except (OSError, ValueError) as e:
            return str(e)
    return ""
