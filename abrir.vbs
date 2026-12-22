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

If Not fso.FileExists(pasta & "\.venv\Scripts\python.exe") Or _
   Not fso.FileExists(pasta & "\.venv\pyvenv.cfg") Or _
   Not (fso.FolderExists(pasta & "\.venv\Lib\site-packages\streamlit") Or _
        fso.FolderExists(pasta & "\ferramentas\embutido\python\Lib\site-packages\streamlit")) Then
    ' primeira vez (ou preparacao que ficou pela metade): prepara com a janela visivel (mostra o progresso)
    sh.Run """" & pasta & "\iniciar.bat""", 1, False
    WScript.Quit
End If

If Rodando() Then
    sh.Run url
    WScript.Quit
End If

' 0 = janela escondida. Antes de abrir: busca atualizacao no GitHub (nunca mexe em perfis/),
' instala o que faltar (preparar.bat: so quando requirements.txt muda) e abre o Streamlit (sem abrir o navegador: quem abre e este script, pelo Windows,
' porque em alguns PCs o Streamlit escondido nao conseguia abrir o navegador)
' A saida vai para app.log, para dar para ver o erro se o app nao abrir.
' app.log antigo fora, para o plano B (LogDizQueSubiu) nao achar a URL de uma vez anterior
On Error Resume Next
If fso.FileExists(pasta & "\app.log") Then fso.DeleteFile pasta & "\app.log", True
On Error GoTo 0
' Acesso pelo celular (Ajustes > Celular) ligado: o app aceita a rede de casa; o codigo de acesso e pedido pelo app
Dim endereco
endereco = "127.0.0.1"
If CelularLigado() Then endereco = "0.0.0.0"
sh.Run "cmd /c "".venv\Scripts\python atualizar.py & call preparar.bat & .venv\Scripts\python -m streamlit run app.py --server.port 8501 --server.address " & endereco & " --server.headless true --server.showEmailPrompt false --browser.gatherUsageStats false > app.log 2>&1""", 0, False

' Espera o app responder (ate ~3 minutos, por causa da atualizacao e das bibliotecas).
' Se nao abrir, avisa e oferece abrir a preparacao com a janela visivel.
Dim i
For i = 1 To 90
    WScript.Sleep 2000
    If Rodando() Or LogDizQueSubiu() Then
        sh.Run url
        WScript.Quit
    End If
Next
' (acentos com ChrW: o Windows le o .vbs como ANSI)
Dim nome
nome = "Minhas Finan" & ChrW(231) & "as"
If MsgBox("O " & nome & " n" & ChrW(227) & "o abriu." & vbCrLf & vbCrLf & _
          "Quer rodar a prepara" & ChrW(231) & ChrW(227) & "o com a janela aberta para ver o que aconteceu?" & vbCrLf & _
          "(O registro do erro fica no arquivo app.log, na pasta do app.)", vbYesNo + vbExclamation, _
          nome) = vbYes Then
    sh.Run """" & pasta & "\iniciar.bat""", 1, False
End If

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

' Plano B quando a checagem pela rede falha (ex.: proxy no PC): o Streamlit escreve a URL no app.log ao subir.
Function LogDizQueSubiu()
    Dim f, txt
    LogDizQueSubiu = False
    On Error Resume Next
    If fso.FileExists(pasta & "\app.log") Then
        Set f = fso.OpenTextFile(pasta & "\app.log", 1, False)
        txt = f.ReadAll
        f.Close
        LogDizQueSubiu = (InStr(txt, "127.0.0.1:8501") > 0)
    End If
    On Error GoTo 0
End Function

Function CelularLigado()
    Dim f, txt
    CelularLigado = False
    On Error Resume Next
    If fso.FileExists(pasta & "\config.json") Then
        Set f = fso.OpenTextFile(pasta & "\config.json", 1)
        txt = f.ReadAll
        f.Close
        If InStr(Replace(txt, " ", ""), """celular_ligado"":true") > 0 Then CelularLigado = True
    End If
End Function
