; Glassy Windows installer (NSIS 3.x)
; Build: makensis -DVERSION=2.2.0 -DOUTFILE=..\dist\Glassy-Setup-2.2.0.exe installer\glassy.nsi
; Installs per user in %LOCALAPPDATA%\Programs\Glassy, so no admin rights (no UAC) are needed.

Unicode true
!ifndef VERSION
  !define VERSION "2.2.0"
!endif
!ifndef OUTFILE
  !define OUTFILE "..\dist\Glassy-Setup-${VERSION}.exe"
!endif

Name "Glassy ${VERSION}"
OutFile "${OUTFILE}"
InstallDir "$LOCALAPPDATA\Programs\Glassy"
InstallDirRegKey HKCU "Software\Glassy" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma

!include "MUI2.nsh"

!define MUI_ICON "..\resources\glassy.ico"
!define MUI_UNICON "..\resources\glassy.ico"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\Glassy.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Start Glassy now"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

!macro CloseGlassy
  FindWindow $0 "GlassyMain"
  StrCmp $0 0 +3
    SendMessage $0 0x0010 0 0 ; WM_CLOSE, so Glassy saves its settings and removes its tray icon
    Sleep 700
!macroend

Section "Glassy" SecMain
  !insertmacro CloseGlassy

  SetOutPath "$INSTDIR"
  File "..\build\Glassy.exe"
  File "..\LICENSE"
  File "..\README.md"
  WriteUninstaller "$INSTDIR\uninstall.exe"

  CreateShortCut "$SMPROGRAMS\Glassy.lnk" "$INSTDIR\Glassy.exe"
  CreateShortCut "$DESKTOP\Glassy.lnk" "$INSTDIR\Glassy.exe"

  WriteRegStr HKCU "Software\Glassy" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Glassy" "DisplayName" "Glassy"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Glassy" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Glassy" "Publisher" "Ridvan Aslan"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Glassy" "DisplayIcon" "$INSTDIR\Glassy.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Glassy" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Glassy" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Glassy" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Glassy" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Glassy" "NoRepair" 1
SectionEnd

Section "Uninstall"
  !insertmacro CloseGlassy

  Delete "$SMPROGRAMS\Glassy.lnk"
  Delete "$DESKTOP\Glassy.lnk"
  Delete "$INSTDIR\Glassy.exe"
  Delete "$INSTDIR\LICENSE"
  Delete "$INSTDIR\README.md"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"

  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Glassy"
  DeleteRegKey HKCU "Software\Glassy"
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "Glassy"
SectionEnd
