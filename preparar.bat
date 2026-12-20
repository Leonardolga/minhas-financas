@echo off
rem Prepara o ambiente do app (Python + bibliotecas). Usado pelo iniciar.bat e pelo instalador.
rem Sai com codigo 0 se deu certo e 1 se nao conseguiu.
cd /d "%~dp0"
if not exist .venv\Scripts\python.exe (
    if exist .venv rmdir /s /q .venv
    call :criar_ambiente
)
if not exist .venv\Scripts\python.exe exit /b 1
.venv\Scripts\python -m pip install -q --disable-pip-version-check -r requirements.txt
if errorlevel 1 exit /b 1
exit /b 0

:criar_ambiente
rem 1) Se o PC ja tem Python 3.11 ou mais novo, usa ele
py -3 -c "import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)" >nul 2>&1
if not errorlevel 1 (
    py -3 -m venv .venv
    exit /b
)
rem 2) Sem Python: baixa o uv e um Python portatil que fica so dentro da pasta "ferramentas" do app.
rem    Nada e instalado no Windows e nao precisa de administrador.
echo Baixando um Python portatil so para o app...
if not exist ferramentas\uv.exe (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = 'Tls12'; New-Item -ItemType Directory -Force ferramentas | Out-Null; Invoke-WebRequest 'https://github.com/astral-sh/uv/releases/latest/download/uv-x86_64-pc-windows-msvc.zip' -OutFile 'ferramentas\uv.zip'; Expand-Archive -Force 'ferramentas\uv.zip' 'ferramentas'; Remove-Item 'ferramentas\uv.zip'"
)
if not exist ferramentas\uv.exe exit /b
set "UV_PYTHON_INSTALL_DIR=%~dp0ferramentas\python"
set "UV_CACHE_DIR=%~dp0ferramentas\cache"
ferramentas\uv.exe venv .venv --seed --python 3.13 --managed-python
exit /b
