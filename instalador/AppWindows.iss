; Instalador do app novo de computador (versão de teste), montado pelo teste-app-windows.yml.
; Instala só para o usuário, sem pedir administrador. Os dados ficam em %LOCALAPPDATA%\Minhas Financas Teste,
; fora da pasta do programa: instalar, atualizar e desinstalar não mexem neles.
#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#define MyAppName "Minhas Finanças (teste)"

[Setup]
AppId={{9C4E2A71-58D3-4B0F-A6E1-7D2B90C4F813}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher=Minhas Finanças
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DefaultDirName={localappdata}\Programs\Minhas Financas Teste
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=saida
OutputBaseFilename=Instalar-Minhas-Financas-teste
SetupIconFile=..\icone.ico
UninstallDisplayIcon={app}\minhas_financas.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=no
CloseApplications=force
RestartApplications=no

[Languages]
Name: "pt"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Files]
Source: "..\app-android\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{userprograms}\{#MyAppName}"; Filename: "{app}\minhas_financas.exe"
Name: "{userdesktop}\{#MyAppName}"; Filename: "{app}\minhas_financas.exe"

[Run]
; sem skipifsilent: a atualização automática também precisa abrir o app no fim
Filename: "{app}\minhas_financas.exe"; Description: "Abrir o app agora"; Flags: postinstall nowait
