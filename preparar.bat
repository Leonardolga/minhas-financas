@echo off
rem Instalador ou programa de 32 bits? Roda de novo num cmd de 64 bits, senao o Python portatil vem errado.
if defined PREPARAR_64 goto ja_64
if not defined PROCESSOR_ARCHITEW6432 goto ja_64
if not exist "%WINDIR%\Sysnative\cmd.exe" goto ja_64
set PREPARAR_64=1
"%WINDIR%\Sysnative\cmd.exe" /c ""%~f0""
exit /b
:ja_64
rem Prepara o ambiente do app (Python + bibliotecas). Usado pelo iniciar.bat e pelo instalador.
rem Sai com codigo 0 se deu certo e 1 se nao conseguiu. Os detalhes ficam em preparar.log.
setlocal
cd /d "%~dp0"
set "LOG=%~dp0preparar.log"
echo ==== %date% %time% ==== >> "%LOG%"
echo Windows %PROCESSOR_ARCHITECTURE% %PROCESSOR_ARCHITEW6432% >> "%LOG%"

rem Ambiente que ficou pela metade (ex.: sem pyvenv.cfg) e apagado e criado de novo.
call :valido
if not errorlevel 1 goto bibliotecas
echo Ambiente ausente ou incompleto, criando... >> "%LOG%"
call :apagar

rem 1) Se o PC ja tem Python 3.11 ou mais novo, usa ele
call :criar_com_python_do_pc
call :valido
if not errorlevel 1 goto bibliotecas
echo Python do PC nao serviu, usando Python portatil. >> "%LOG%"
call :apagar

rem 2) Python portatil que fica so dentro da pasta "ferramentas" do app
call :criar_com_uv
call :valido
if not errorlevel 1 goto bibliotecas
echo Nao foi possivel criar o ambiente. >> "%LOG%"
exit /b 1

:bibliotecas
echo Instalando bibliotecas... >> "%LOG%"
.venv\Scripts\python.exe -m pip install -q --disable-pip-version-check -r requirements.txt >> "%LOG%" 2>&1
if errorlevel 1 (
    echo Falhou a instalacao das bibliotecas. >> "%LOG%"
    exit /b 1
)
echo OK >> "%LOG%"
exit /b 0

:valido
if not exist .venv\pyvenv.cfg exit /b 1
if not exist .venv\Scripts\python.exe exit /b 1
.venv\Scripts\python.exe -c "import sys, pip" >> "%LOG%" 2>&1
exit /b %errorlevel%

:apagar
if exist .venv rmdir /s /q .venv >> "%LOG%" 2>&1
exit /b 0

:criar_com_python_do_pc
if defined FORCAR_PORTATIL exit /b 1
py -3 -c "import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)" >nul 2>&1
if errorlevel 1 exit /b 1
echo Criando com o Python do PC: >> "%LOG%"
py -3 -c "import sys; print(sys.executable, sys.version)" >> "%LOG%" 2>&1
py -3 -m venv .venv >> "%LOG%" 2>&1
exit /b

:criar_com_uv
echo Baixando um Python portatil so para o app...
if not exist ferramentas\uv.exe (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = 'Tls12'; New-Item -ItemType Directory -Force ferramentas | Out-Null; Invoke-WebRequest 'https://github.com/astral-sh/uv/releases/latest/download/uv-x86_64-pc-windows-msvc.zip' -OutFile 'ferramentas\uv.zip'; Add-Type -AssemblyName System.IO.Compression.FileSystem; [IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path 'ferramentas\uv.zip').Path, (Resolve-Path 'ferramentas').Path); Remove-Item 'ferramentas\uv.zip'" >> "%LOG%" 2>&1
)
if not exist ferramentas\uv.exe (
    echo Nao foi possivel baixar o uv. >> "%LOG%"
    exit /b 1
)
set "UV_PYTHON_INSTALL_DIR=%~dp0ferramentas\python"
set "UV_CACHE_DIR=%~dp0ferramentas\cache"
ferramentas\uv.exe venv .venv --seed --python cpython-3.13-windows-x86_64-none --managed-python >> "%LOG%" 2>&1
exit /b
