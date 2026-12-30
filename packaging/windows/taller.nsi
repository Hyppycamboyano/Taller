Unicode true
!include "MUI2.nsh"

!ifndef APP_VERSION
  !define APP_VERSION "0.6.2"
!endif
!ifndef STAGE_DIR
  !define STAGE_DIR "../../dist/Taller-${APP_VERSION}-windows"
!endif
!ifndef OUT_FILE
  !define OUT_FILE "../../dist/Taller-${APP_VERSION}-setup.exe"
!endif

!define APP_NAME "Taller"
!define APP_PUBLISHER "Hyppycamboyano"
!define APP_URL "https://github.com/Hyppycamboyano/Taller"

Name "${APP_NAME} ${APP_VERSION}"
OutFile "${OUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\Taller"
InstallDirRegKey HKCU "Software\Taller" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma

!define MUI_ICON "../../share/taller.ico"
!define MUI_UNICON "../../share/taller.ico"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\taller.exe"
!define MUI_FINISHPAGE_LINK "${APP_URL}"
!define MUI_FINISHPAGE_LINK_LOCATION "${APP_URL}"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "Spanish"
!insertmacro MUI_LANGUAGE "English"

Section "Taller" SecMain
  SectionIn RO
  SetShellVarContext current
  SetOutPath "$INSTDIR"
  File /r "${STAGE_DIR}/*"
  File "../../LICENSE"
  WriteRegStr HKCU "Software\Taller" "InstallDir" "$INSTDIR"
  WriteUninstaller "$INSTDIR\uninstall.exe"
  CreateDirectory "$SMPROGRAMS\Taller"
  CreateShortcut "$SMPROGRAMS\Taller\Taller.lnk" "$INSTDIR\taller.exe"
  CreateShortcut "$SMPROGRAMS\Taller\Desinstalar Taller.lnk" "$INSTDIR\uninstall.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Taller" "DisplayName" "Taller"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Taller" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Taller" "Publisher" "${APP_PUBLISHER}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Taller" "DisplayIcon" "$INSTDIR\taller.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Taller" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Taller" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Taller" "NoRepair" 1
SectionEnd

Section "Acceso directo en el escritorio / Desktop shortcut" SecDesktop
  SetShellVarContext current
  CreateShortcut "$DESKTOP\Taller.lnk" "$INSTDIR\taller.exe"
SectionEnd

LangString DESC_SecMain ${LANG_SPANISH} "Taller: editor, git, terminal y opencode."
LangString DESC_SecMain ${LANG_ENGLISH} "Taller: editor, git, terminal and opencode."
LangString DESC_SecDesktop ${LANG_SPANISH} "Crear un acceso directo en el escritorio."
LangString DESC_SecDesktop ${LANG_ENGLISH} "Create a desktop shortcut."

!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecMain} $(DESC_SecMain)
  !insertmacro MUI_DESCRIPTION_TEXT ${SecDesktop} $(DESC_SecDesktop)
!insertmacro MUI_FUNCTION_DESCRIPTION_END

Section "Uninstall"
  SetShellVarContext current
  RMDir /r "$INSTDIR"
  Delete "$SMPROGRAMS\Taller\Taller.lnk"
  Delete "$SMPROGRAMS\Taller\Desinstalar Taller.lnk"
  RMDir "$SMPROGRAMS\Taller"
  Delete "$DESKTOP\Taller.lnk"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Taller"
  DeleteRegKey HKCU "Software\Taller"
SectionEnd
