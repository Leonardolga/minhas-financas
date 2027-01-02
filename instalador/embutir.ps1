# Monta instalador\embutido: um Python 3.13 portátil já com as bibliotecas do app.
# O instalador leva essa pasta junto, então instalar não precisa baixar nada.
# Roda no GitHub Actions (Windows) antes de compilar o MinhasFinancas.iss.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$raiz = Split-Path $PSScriptRoot -Parent
$destino = Join-Path $PSScriptRoot 'embutido'
$tmp = Join-Path $env:RUNNER_TEMP 'embutir'
if (-not $env:RUNNER_TEMP) { $tmp = Join-Path $env:TEMP 'embutir' }
Remove-Item $destino, $tmp -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $tmp, $destino | Out-Null

Invoke-WebRequest 'https://github.com/astral-sh/uv/releases/download/0.14.0/uv-x86_64-pc-windows-msvc.zip' -OutFile "$tmp\uv.zip"
Expand-Archive "$tmp\uv.zip" "$tmp\uv"
$uv = "$tmp\uv\uv.exe"

$env:UV_PYTHON_INSTALL_DIR = "$tmp\py"
& $uv python install cpython-3.13-windows-x86_64-none
if ($LASTEXITCODE) { throw 'uv python install falhou' }
# a pasta de verdade (as outras são atalhos/junctions, que não vão no instalador)
$real = Get-ChildItem "$tmp\py" -Directory | Where-Object { $_.Name -like 'cpython-3.13.*' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | Select-Object -First 1
Copy-Item $real.FullName "$destino\python" -Recurse
$py = "$destino\python\python.exe"
# este Python é só do app: sem a marca "externally managed" o pip funciona nele normalmente
Get-ChildItem "$destino\python\Lib" -Filter EXTERNALLY-MANAGED -ErrorAction SilentlyContinue | Remove-Item -Force
& $py -m ensurepip --upgrade
if ($LASTEXITCODE) { throw 'ensurepip falhou' }
& $uv pip install --python $py --system --break-system-packages -r "$raiz\requirements.txt" -c "$raiz\versoes.txt"
if ($LASTEXITCODE) { throw 'instalação das bibliotecas falhou' }
& $py -c "import streamlit, pandas, pdfplumber, cryptography, fpdf; print('ok', streamlit.__version__)"
if ($LASTEXITCODE) { throw 'bibliotecas não importam' }
Copy-Item "$raiz\requirements.txt" "$destino\requisitos.txt"
# encolhe: testes das bibliotecas e caches não fazem falta
Get-ChildItem "$destino\python\Lib\site-packages" -Directory -Recurse -Include tests -ErrorAction SilentlyContinue | Where-Object { $_.FullName -match 'site-packages\\(pandas|numpy|pyarrow)\\' } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
# partes do Python que o app não usa (testes, tkinter/tcl, IDLE)
foreach ($x in 'Lib\test', 'Lib\idlelib', 'Lib\tkinter', 'tcl', 'Lib\turtledemo') {
    Remove-Item (Join-Path "$destino\python" $x) -Recurse -Force -ErrorAction SilentlyContinue
}
& $py -c "import streamlit, pandas, pdfplumber, cryptography, fpdf, openpyxl, altair, pip; print('ok depois de encolher')"
if ($LASTEXITCODE) { throw 'algo necessário foi removido' }
$mb = [math]::Round(((Get-ChildItem $destino -Recurse -File | Measure-Object Length -Sum).Sum / 1MB), 0)
"embutido pronto: $mb MB"
