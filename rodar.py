"""Abre o Streamlit (o mesmo que "python -m streamlit ...").

No Windows, o servidor do Streamlit roda no laço de eventos "Proactor" do Python. Quando uma conexão
cai antes de ser aceita (antivírus, VPN, navegador que desiste de uma conexão), esse laço registra
"WinError 64" e FECHA a porta: o servidor continua de pé, mas não atende mais ninguém e o navegador
fica numa página em branco. O laço "Selector" não tem esse problema, então usamos ele no Windows.
"""
import asyncio
import sys

if sys.platform == "win32":
    _run_original = asyncio.run

    def _run_com_selector(main, **kwargs):
        kwargs.setdefault("loop_factory", asyncio.SelectorEventLoop)
        return _run_original(main, **kwargs)

    if sys.version_info >= (3, 12):
        asyncio.run = _run_com_selector
    else:
        asyncio.set_event_loop_policy(asyncio.WindowsSelectorEventLoopPolicy())

from streamlit.web.cli import main  # noqa: E402

if __name__ == "__main__":
    sys.exit(main())
