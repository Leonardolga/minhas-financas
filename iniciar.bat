@echo off
cd /d "%~dp0"
echo Preparando o app. Na primeira vez pode levar alguns minutos...
call "%~dp0preparar.bat"
if errorlevel 1 (
    echo.
    echo Nao foi possivel preparar o ambiente. Confira a internet e tente de novo.
    echo Os detalhes ficaram no arquivo preparar.log, nesta pasta: %~dp0
    pause
    exit /b 1
)
rem Atalho "Minhas Financas" na area de trabalho: abre o app sem a janela preta (via abrir.vbs)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$nome = 'Minhas Finan' + [char]0x00E7 + 'as.lnk'; $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) $nome; $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk); $s.TargetPath = Join-Path $env:WINDIR 'System32\wscript.exe'; $s.Arguments = [char]34 + '%~dp0abrir.vbs' + [char]34; $s.WorkingDirectory = '%~dp0'; $s.IconLocation = '%~dp0icone.ico'; $s.WindowStyle = 1; $s.Description = 'Abrir o app de finan' + [char]0x00E7 + 'as'; $s.Save()"
echo Abrindo o app...
start "" wscript.exe "%~dp0abrir.vbs"
exit /b 0
