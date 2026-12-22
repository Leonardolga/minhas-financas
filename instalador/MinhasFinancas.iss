; Instalador do Minhas Finanças (Inno Setup 6). O GitHub Actions compila este arquivo a cada versão nova.
; Instala na pasta Documentos do usuário, sem pedir administrador. Os dados (pasta perfis) nunca são apagados.
#ifndef MyAppVersion
  #define MyAppVersion "0.0.0"
#endif
#define MyAppName "Minhas Finanças"
; Com a pasta embutido (montada pelo embutir.ps1 no GitHub), o instalador leva Python e bibliotecas: não baixa nada.
#if DirExists(AddBackslash(SourcePath) + "embutido\python")
  #define Embutido
#endif

[Setup]
; 64 bits: a preparação roda num cmd de 64 bits (num de 32 bits o Python portátil vinha errado e falhava)
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; O Python portátil usa "junctions" (atalhos de pasta); com a proteção RedirectionGuard do instalador ligada,
; o Windows bloqueia esses atalhos (erro 448) e a preparação falhava. O app é instalado só para o usuário, sem admin.
RedirectionGuard=no
AppId={{6F2B8C1E-3D4A-4B5C-9E7F-1A2B3C4D5E6F}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher=Minhas Finanças
DefaultDirName={userdocs}\Financas
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=saida
OutputBaseFilename=Instalar-Minhas-Financas
SetupIconFile=..\icone.ico
UninstallDisplayIcon={app}\icone.ico
UninstallDisplayName={#MyAppName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=no
CloseApplications=no

[Languages]
Name: "pt"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Messages]
#ifdef Embutido
pt.WelcomeLabel2=Este assistente vai instalar o [name/ver] no seu computador.%n%nSeus dados ficam só neste computador. Não é preciso instalar o Python nem baixar mais nada: tudo já vem neste instalador.
#else
pt.WelcomeLabel2=Este assistente vai instalar o [name/ver] no seu computador.%n%nSeus dados ficam só neste computador. Não é preciso instalar o Python: o instalador prepara tudo sozinho (precisa de internet e leva alguns minutos).
#endif
pt.FinishedLabel=O [name] foi instalado. Use o atalho "Minhas Finanças" na área de trabalho ou no menu Iniciar para abrir.

[Tasks]
Name: "desktopicon"; Description: "Criar atalho na área de trabalho"; GroupDescription: "Atalhos:"

[Files]
Source: "..\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion; Excludes: "\.git\*,\app-android\*,\.github\*,\instalador\*,\tests\*,\perfis\*,\.venv\*,\ferramentas\*,\.versoes\*,__pycache__,*.png,\config.json,\regras_pessoais.json,\analises\*,\capturas\*,.gitignore,atualizacao.log,app.log,preparar.log"

#ifdef Embutido
Source: "embutido\*"; DestDir: "{app}\ferramentas\embutido"; Flags: recursesubdirs createallsubdirs ignoreversion
#endif

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\abrir.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\icone.ico"; Comment: "Abrir o app de finanças"
Name: "{group}\Desinstalar {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{userdesktop}\{#MyAppName}"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\abrir.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\icone.ico"; Comment: "Abrir o app de finanças"; Tasks: desktopicon

[Run]
Filename: "{sys}\wscript.exe"; Parameters: """{app}\abrir.vbs"""; WorkingDir: "{app}"; Description: "Abrir o Minhas Finanças agora"; Flags: postinstall nowait skipifsilent

[UninstallRun]
; desliga o app se estiver aberto (a pasta perfis, com os dados, NÃO é apagada)
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""Get-CimInstance Win32_Process | Where-Object {{ $_.Name -like 'python*' -and $_.CommandLine -like '*streamlit run app.py*8501*' }} | ForEach-Object {{ Stop-Process -Id $_.ProcessId -Force }}"""; Flags: runhidden; RunOnceId: "fecha"

[UninstallDelete]
Type: filesandordirs; Name: "{app}\.venv"
Type: filesandordirs; Name: "{app}\ferramentas"
Type: filesandordirs; Name: "{app}\.versoes"
Type: filesandordirs; Name: "{app}\__pycache__"
Type: files; Name: "{app}\atualizacao.log"
Type: files; Name: "{app}\app.log"
Type: files; Name: "{app}\preparar.log"

[Code]
procedure CurStepChanged(CurStep: TSetupStep);
var
  Codigo: Integer;
begin
  if CurStep = ssPostInstall then
  begin
#ifdef Embutido
    WizardForm.StatusLabel.Caption := 'Preparando o app...';
#else
    WizardForm.StatusLabel.Caption := 'Preparando o app (baixando o que falta). Pode levar alguns minutos...';
#endif
    WizardForm.ProgressGauge.Style := npbstMarquee;
    if not ExecAsOriginalUser(ExpandConstant('{cmd}'), '/c "' + ExpandConstant('{app}\preparar.bat') + '"',
                ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, Codigo) or (Codigo <> 0) then
      SuppressibleMsgBox('Não foi possível terminar a preparação agora (confira a internet).' + #13#10 +
             'Não tem problema: ela será concluída na primeira vez que você abrir o app pelo atalho.' + #13#10 +
             'Se continuar, os detalhes ficam no arquivo preparar.log, na pasta do app.',
             mbInformation, MB_OK, IDOK);
    WizardForm.ProgressGauge.Style := npbstNormal;
  end;
end;

function InitializeUninstall(): Boolean;
begin
  Result := MsgBox('Desinstalar o Minhas Finanças?' + #13#10 + #13#10 +
                   'Seus dados (pasta perfis) e os backups NÃO serão apagados.',
                   mbConfirmation, MB_YESNO) = IDYES;
end;
