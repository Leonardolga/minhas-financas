@echo off
cd /d "%~dp0"
if not exist .venv\Scripts\python.exe (
    echo Primeira execucao: preparando o ambiente. Pode levar alguns minutos...
    if exist .venv rmdir /s /q .venv
    call :criar_ambiente
)
if not exist .venv\Scripts\python.exe (
    echo.
    echo Nao foi possivel preparar o ambiente. Confira a internet e tente de novo.
    pause
    exit /b 1
)
echo Verificando dependencias...
.venv\Scripts\python -m pip install -q --upgrade pip
.venv\Scripts\python -m pip install -q -r requirements.txt
rem Atalho "Minhas Financas" na area de trabalho: abre o app sem a janela preta (via abrir.vbs)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$nome = 'Minhas Finan' + [char]0x00E7 + 'as.lnk'; $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) $nome; $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk); $s.TargetPath = Join-Path $env:WINDIR 'System32\wscript.exe'; $s.Arguments = [char]34 + '%~dp0abrir.vbs' + [char]34; $s.WorkingDirectory = '%~dp0'; $s.IconLocation = '%~dp0icone.ico'; $s.WindowStyle = 1; $s.Description = 'Abrir o app de finan' + [char]0x00E7 + 'as'; $s.Save()"
echo Abrindo o app...
start "" wscript.exe "%~dp0abrir.vbs"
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
echo Python nao encontrado. Baixando um Python portatil so para o app...
if not exist ferramentas\uv.exe (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = 'Tls12'; New-Item -ItemType Directory -Force ferramentas | Out-Null; Invoke-WebRequest 'https://github.com/astral-sh/uv/releases/latest/download/uv-x86_64-pc-windows-msvc.zip' -OutFile 'ferramentas\uv.zip'; Expand-Archive -Force 'ferramentas\uv.zip' 'ferramentas'; Remove-Item 'ferramentas\uv.zip'"
)
if not exist ferramentas\uv.exe exit /b
set "UV_PYTHON_INSTALL_DIR=%~dp0ferramentas\python"
set "UV_CACHE_DIR=%~dp0ferramentas\cache"
ferramentas\uv.exe venv .venv --seed --python 3.13 --managed-python
exit /b
