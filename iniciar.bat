@echo off
cd /d "%~dp0"
if not exist .venv (
    echo Primeira execucao: preparando o ambiente...
    py -m venv .venv || python -m venv .venv
    .venv\Scripts\python -m pip install --upgrade pip
)
echo Verificando dependencias...
.venv\Scripts\python -m pip install -q -r requirements.txt
rem Atalho "Minhas Financas" na area de trabalho: abre o app sem a janela preta (via abrir.vbs)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$nome = 'Minhas Finan' + [char]0x00E7 + 'as.lnk'; $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) $nome; $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk); $s.TargetPath = Join-Path $env:WINDIR 'System32\wscript.exe'; $s.Arguments = [char]34 + '%~dp0abrir.vbs' + [char]34; $s.WorkingDirectory = '%~dp0'; $s.IconLocation = '%~dp0icone.ico'; $s.WindowStyle = 1; $s.Description = 'Abrir o app de finan' + [char]0x00E7 + 'as'; $s.Save()"
echo Abrindo o app...
start "" wscript.exe "%~dp0abrir.vbs"
