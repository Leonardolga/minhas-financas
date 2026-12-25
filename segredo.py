"""Guarda a senha da sincronização e o acesso ao Google trancados com o usuário do Windows (DPAPI), para não
ficarem legíveis no banco nem no backup. Em outro computador ou usuário não abrem: é só entrar de novo."""
import base64
import sys

PREFIXO = "dpapi:"


def _dpapi(dados, trancar):
    import ctypes
    from ctypes import wintypes

    class Bloco(ctypes.Structure):
        _fields_ = [("tamanho", wintypes.DWORD), ("dados", ctypes.POINTER(ctypes.c_char))]

    crypt32 = ctypes.WinDLL("crypt32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.LocalFree.argtypes = [ctypes.c_void_p]
    funcao = crypt32.CryptProtectData if trancar else crypt32.CryptUnprotectData
    funcao.argtypes = [ctypes.POINTER(Bloco), ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p,
                       wintypes.DWORD, ctypes.POINTER(Bloco)]
    funcao.restype = wintypes.BOOL
    memoria = ctypes.create_string_buffer(dados, len(dados))
    entrada = Bloco(len(dados), ctypes.cast(memoria, ctypes.POINTER(ctypes.c_char)))
    saida = Bloco()
    # 1 = CRYPTPROTECT_UI_FORBIDDEN: nunca abre janela
    if not funcao(ctypes.byref(entrada), None, None, None, None, 1, ctypes.byref(saida)):
        raise OSError(ctypes.get_last_error(), "DPAPI")
    try:
        return ctypes.string_at(saida.dados, saida.tamanho)
    finally:
        kernel32.LocalFree(ctypes.cast(saida.dados, ctypes.c_void_p))


def disponivel():
    return sys.platform == "win32"


def fechar(texto):
    if not texto or texto.startswith(PREFIXO) or not disponivel():
        return texto
    try:
        return PREFIXO + base64.b64encode(_dpapi(texto.encode(), True)).decode()
    except OSError:
        return texto  # melhor funcionar como antes do que perder a sincronização


def abrir(valor):
    if not valor or not valor.startswith(PREFIXO):
        return valor
    try:
        return _dpapi(base64.b64decode(valor[len(PREFIXO):]), False).decode()
    except (OSError, ValueError, AttributeError):
        return ""
