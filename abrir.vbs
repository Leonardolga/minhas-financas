' Abre o app Minhas Financas sem deixar a janela preta (cmd) aberta.
' Se o app ja estiver rodando, so abre o navegador nele.
' O app so aceita conexoes do proprio PC (127.0.0.1); o acesso de fora e pelo Tailscale Serve.
Option Explicit
Dim sh, fso, pasta, url
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
pasta = fso.GetParentFolderName(WScript.ScriptFullName)
sh.CurrentDirectory = pasta
url = "http://127.0.0.1:8501"

If Not fso.FolderExists(pasta & "\.venv") Then
    ' primeira vez: prepara o ambiente com a janela visivel (mostra o progresso)
    sh.Run """" & pasta & "\iniciar.bat""", 1, False
    WScript.Quit
End If

If Rodando() Then
    sh.Run url
    WScript.Quit
End If

' 0 = janela escondida. Antes de abrir: busca atualizacao no GitHub (nunca mexe em perfis/),
' instala o que faltar e abre o Streamlit, que abre o navegador sozinho
sh.Run "cmd /c "".venv\Scripts\python atualizar.py & .venv\Scripts\python -m pip install -q -r requirements.txt & .venv\Scripts\python -m streamlit run app.py --server.port 8501 --server.address 127.0.0.1""", 0, False

Function Rodando()
    Dim http
    Rodando = False
    On Error Resume Next
    Set http = CreateObject("MSXML2.ServerXMLHTTP")
    http.setTimeouts 1000, 1000, 1000, 1000
    http.Open "GET", url & "/_stcore/health", False
    http.Send
    If Err.Number = 0 Then Rodando = (http.Status = 200)
    On Error GoTo 0
End Function
