; ---------------------------------------------------------------------------
; FluxLog - NSIS installer script
;
; Build (do NOT run makensis by hand):
;   pwsh -NoProfile -ExecutionPolicy Bypass -File tools\build\make_installer.ps1 -Version 1.0.0
;
; Compile-time macros injected by make_installer.ps1:
;   VERSION / OUTFILE / PAYLOAD_DIR / ESTIMATED_SIZE_KB / ICON_PATH
;
; ENCODING NOTE (verified on this machine, see installer_doc.md):
;   This file MUST stay UTF-8 *with BOM*. Without the BOM makensis decodes it
;   with the system ANSI codepage (cp936 here) and aborts with a syntax error
;   on the first Chinese literal. The `\uXXXX` escape trick silently produces
;   nothing usable and must not be relied on.
;
; RENAME (Task 33, 2026-11-11 + B65, 2026-12-08): the product was renamed
;   PractiLog -> FluxLog (renamed twice; the intermediate name is not used).
;   APP_NAME / APP_BRAND / APP_DIR / APP_EXE / SM_FOLDER / DIR_COMPAT_KEY /
;   UNINST_KEY / the Run value name all carry the new name now.  The display
;   name is FluxLog in every language (there is no separate Chinese name).
;
; LEGACY UPGRADE PATH (Task 33 + Task 34 Part C, extended by B65): the user's
;   database lives in <install dir>\userdata, so installing into a fresh
;   directory would silently start with an empty ledger.  .onInit therefore
;   looks the old install dir up (previous install -> versionless pointer ->
;   legacy registry pointer -> legacy uninstall entry -> the well-known legacy
;   paths) and then MIGRATES that folder to the new folder name `fluxlog`:
;     * <parent>\fluxlog missing  -> Rename the whole folder (every byte,
;       userdata included, stays in place).  This is the normal upgrade.
;     * <parent>\fluxlog present  -> copy the PROGRAM FILES only (userdata is
;       excluded); the old folder and its userdata are left untouched.
;     * both fail (db locked by a running exe) -> stay in the old folder,
;       print + log ACTLOG_MIGRATE=RENAME_FAIL, never silently.
;   SecMain then removes the old exe / shortcuts / registry pointers.
; ---------------------------------------------------------------------------

Unicode true

!include MUI2.nsh
!include LogicLib.nsh
!include x64.nsh
!include FileFunc.nsh   ; ${GetParent} - used to derive <parent>\fluxlog

; ---------------- macros from the command line, with safe defaults ---------
!ifndef VERSION
  !define VERSION "0.0.0"
!endif
!ifndef OUTFILE
  !define OUTFILE "fluxlog-setup.exe"
!endif
!ifndef ESTIMATED_SIZE_KB
  !define ESTIMATED_SIZE_KB 0
!endif
!ifndef PAYLOAD_DIR
  !error "PAYLOAD_DIR is not defined. Build via tools\build\make_installer.ps1"
!endif

; ---------------- identity -------------------------------------------------
!define APP_NAME      "fluxlog"            ; ascii, used for registry value names
!define APP_BRAND     "fluxlog"            ; shortcut file name / Start Menu folder
!define APP_CN        "FluxLog"     ; display name (product brand)
!define APP_DIR       "fluxlog"            ; default folder leaf name
!define APP_EXE       "fluxlog.exe"
!define APP_DATA_DIR  "userdata"
!define SM_FOLDER     "fluxlog"
!define PUBLISHER     "FluxLog"
; Users group by SID so the text never depends on a localised group name.
!define USERS_SID     "*S-1-5-32-545"
; NOTE: requirement 1 only asks "if a D: drive exists, default to
; D:\Program Files\fluxlog". NSIS 3.12 has no DriveSpaceFree command, so there
; is deliberately no free-space gate; a full volume fails loudly at File().

; --- identities of the OLD product, kept for the upgrade path only ---------
; These are READ to find the old install dir, and WRITTEN to nothing: the
; legacy pointers are only DELETED (see SecMain) when this install really
; takes the old install dir over.
!define LEGACY_APP_NAME        "PractiLog"
!define LEGACY_APP_DIR         "practilog"
!define LEGACY_APP_EXE         "practilog.exe"
!define LEGACY_DIR_COMPAT_KEY  "SOFTWARE\${LEGACY_APP_NAME}"
!define LEGACY_SM_FOLDER       "知行日志"
!define LEGACY_APP_CN          "知行日志"

; --- tier 2: the release this one replaces -------------------------------
; Same contract as the tier above: READ to find the old install dir, WRITE to
; nothing; the legacy pointers are only DELETED (see SecMain) when this install
; really takes the old install dir over.
!define LEGACY2_APP_NAME       "actlog"
!define LEGACY2_APP_DIR        "actlog"
!define LEGACY2_APP_EXE        "actlog.exe"
!define LEGACY2_DIR_COMPAT_KEY "SOFTWARE\${LEGACY2_APP_NAME}"
!define LEGACY2_SM_FOLDER      "actlog"

!define UNINST_PARENT  "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"
!define UNINST_KEY     "${UNINST_PARENT}\${APP_NAME}_${VERSION}"
!define LEGACY_UNINST_KEY "${UNINST_PARENT}\${LEGACY_APP_NAME}_${VERSION}"
!define LEGACY2_UNINST_KEY "${UNINST_PARENT}\${LEGACY2_APP_NAME}_${VERSION}"
!define RUN_KEY       "SOFTWARE\Microsoft\Windows\CurrentVersion\Run"

; ---------------- core settings -------------------------------------------
Name "${APP_CN}" "${APP_CN} ${VERSION}"
OutFile "${OUTFILE}"
InstallDir "$PROGRAMFILES64\${APP_DIR}"
; Second safety net. InstallDirRegKey only accepts a 32/64-neutral root (HKLM),
; and NSIS core reads it before .onInit using the default (32-bit redirected)
; view - so the value it looks for is written by SecMain under HKLM32
; (DIR_COMPAT_KEY below). .onInit still has the final say after verifying that
; fluxlog.exe really exists.
!define DIR_COMPAT_KEY "SOFTWARE\${APP_NAME}"
InstallDirRegKey HKLM "${DIR_COMPAT_KEY}" "InstallDir"
DirText "FluxLog 将安装到以下文件夹。$\n$\n若要选择其它文件夹，请点击「浏览」…"

RequestExecutionLevel admin
SetCompressor /SOLID lzma
BrandingText "${APP_CN} ${VERSION}"
ShowInstDetails show
ShowUninstDetails show

!ifdef ICON_PATH
  !define MUI_ICON      "${ICON_PATH}"
  !define MUI_UNICON    "${ICON_PATH}"
!endif
!define MUI_ABORTWARNING
!define MUI_UNCONFIRMPAGE_TEXT_TOP "即将卸载 FluxLog。$\n$\n卸载会移除程序文件与快捷方式；安装目录内的 userdata 数据会单独询问你是否删除。"

; ---------------- pages ----------------------------------------------------
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "立即运行 FluxLog"
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "SimpChinese"

; ---------------- version resource ----------------------------------------
VIProductVersion "${VERSION}.0"
VIAddVersionKey ProductName      "${APP_CN}"
VIAddVersionKey CompanyName      "${PUBLISHER}"
VIAddVersionKey FileDescription  "${APP_CN} 安装程序"
VIAddVersionKey FileVersion      "${VERSION}"
VIAddVersionKey ProductVersion   "${VERSION}"
VIAddVersionKey LegalCopyright   "Copyright (C) 2026 ${PUBLISHER}"

Var /GLOBAL DelUserData
; 1 = the folder found in .onInit is a legacy folder (tier 2 or PractiLog):
;     migrated it to <parent>\fluxlog, so the stale legacy pointers are removed.
Var /GLOBAL LegacyInstall
; The folder found before migration (still the OLD path at that moment).
Var /GLOBAL LegacyDir

; ---------------------------------------------------------------------------
; migration trace -----------------------------------------------------------
; The rename / copy outcome must never be silent.  It is reported twice:
;   1. DetailPrint (always visible in the details pane, and captured by the
;      installer's own /LOG=file ONLY on NSIS builds compiled with
;      NSIS_CONFIG_LOG.  A plain `LogSet on` does not compile on a standard
;      makensis, so it is guarded by the preprocessor symbol - harmless when
;      the build has no logging support, active when it has).
;   2. ALWAYS: one appended line in $APPDATA\fluxlog\setup.log, so the outcome
;      can be checked on any machine without a logging NSIS build.  $APPDATA is
;      a real NSIS 3 constant (the old $COMMONAPPDATA does not exist and expands
;      to an EMPTY string, which silently produced no file at all).  .onInit
;      calls SetShellVarContext all, so $APPDATA resolves to the shared
;      %ProgramData%\fluxlog\setup.log; under the per-user context it would be
;      the installing user's %APPDATA%\fluxlog\setup.log.  Both are writable by
;      the elevated installer, which is what this trace needs.
;
; Keyword contract (stable, ASCII, grep-able):
;   ACTLOG_MIGRATE=RENAME_OK   <old> -> <new>   whole folder renamed, userdata kept
;   ACTLOG_MIGRATE=RENAME_FAIL <old> -> <new>   rename blocked, stayed in <old>
;   ACTLOG_MIGRATE=COPY_START  <old> -> <new>
;   ACTLOG_MIGRATE=COPY_OK     rc=<n> <old> -> <new>
;   ACTLOG_MIGRATE=COPY_FAIL   rc=<n> <old> -> <new>
;   ACTLOG_MIGRATE=NONE        instdir=<path>   nothing to migrate
; ---------------------------------------------------------------------------
!define FLUXLOG_TRACE_DIR  "$APPDATA\${APP_NAME}"
!define FLUXLOG_TRACE_FILE "${FLUXLOG_TRACE_DIR}\setup.log"

!macro FluxLogTrace TEXT
  ClearErrors
  CreateDirectory "${FLUXLOG_TRACE_DIR}"
  FileOpen $R8 "${FLUXLOG_TRACE_FILE}" a
  ${If} $R8 != ""
    FileWrite $R8 "${TEXT}$\r$\n"
    FileClose $R8
  ${EndIf}
!macroend
!define FluxLogTrace "!insertmacro FluxLogTrace"

; ---------------------------------------------------------------------------
; .onInit : x64 gate, 64-bit registry view, install-location decision
;   1. reuse a previous install's InstallLocation, but only if fluxlog.exe
;      is really there;
;   1b. otherwise reuse the versionless compat pointer, same check;
;   1c. otherwise reuse a LEGACY install dir: tier 2 (the release this one
;      replaces) is probed first, then tier 3 (PractiLog);
;   1d. the folder found in 1..1c is MIGRATED to the new folder name `fluxlog`
;      (rename when the target does not exist, program-file copy otherwise);
;   2. otherwise default to D:\Program Files\fluxlog when D: exists;
;   3. otherwise $PROGRAMFILES64\fluxlog.
; ---------------------------------------------------------------------------
Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_ICONSTOP "FluxLog 只能安装在 64 位 Windows 上。$\n$\n当前系统是 32 位，安装程序将退出。"
    Abort
  ${EndIf}

  SetRegView 64
  SetShellVarContext all
  ; whatever NSIS core resolved: InstallDirRegKey (32-bit view) or InstallDir
  StrCpy $R9 "$INSTDIR"
  StrCpy $INSTDIR ""
  StrCpy $LegacyInstall "0"
  StrCpy $LegacyDir ""
  ; LogSet is only meaningful - and only COMPILES - on NSIS builds made with
  ; NSIS_CONFIG_LOG.  The preprocessor symbol tells us which build we have, so
  ; the directive is harmless on a standard makensis instead of breaking it.
  !ifdef NSIS_CONFIG_LOG
    LogSet on
  !endif

  ; --- 1. previous install --------------------------------------------------
  ReadRegStr $R0 HKLM64 "${UNINST_KEY}" "InstallLocation"
  ${If} ${FileExists} "$R0\${APP_EXE}"
    StrCpy $LegacyDir "$R0"
  ${EndIf}

  ; --- 1b. versionless compat key (survives version bumps) ------------------
  ${If} $LegacyDir == ""
    ${If} ${FileExists} "$R9\${APP_EXE}"
      StrCpy $LegacyDir "$R9"
    ${EndIf}
  ${EndIf}

  ; --- 1c2. LEGACY tier-2 install (the release this one replaces) --------
  ; Probed BEFORE the PractiLog tier: it is the newer of the two legacy
  ; generations, so a machine that has that release must be upgraded from
  ; THERE (its userdata is the live ledger), not from an even older folder.
  ; A folder counts as the old install when it holds the legacy exe or
  ; fluxlog.exe (an in-place upgrade of the legacy folder).
  ${If} $LegacyDir == ""
    ReadRegStr $R1 HKLM32 "${LEGACY2_DIR_COMPAT_KEY}" "InstallDir"
    ${If} $R1 != ""
      ${If} ${FileExists} "$R1\${APP_EXE}"
        StrCpy $LegacyDir "$R1"
      ${Else}
        ${If} ${FileExists} "$R1\${LEGACY2_APP_EXE}"
          StrCpy $LegacyDir "$R1"
        ${EndIf}
      ${EndIf}
    ${EndIf}
  ${EndIf}
  ${If} $LegacyDir == ""
    ReadRegStr $R1 HKLM64 "${LEGACY2_UNINST_KEY}" "InstallLocation"
    ${If} $R1 != ""
      ${If} ${FileExists} "$R1\${APP_EXE}"
        StrCpy $LegacyDir "$R1"
      ${Else}
        ${If} ${FileExists} "$R1\${LEGACY2_APP_EXE}"
          StrCpy $LegacyDir "$R1"
        ${EndIf}
      ${EndIf}
    ${EndIf}
  ${EndIf}
  ${If} $LegacyDir == ""
    ${If} ${FileExists} "$PROGRAMFILES64\${LEGACY2_APP_DIR}\${APP_EXE}"
      StrCpy $LegacyDir "$PROGRAMFILES64\${LEGACY2_APP_DIR}"
    ${Else}
      ${If} ${FileExists} "$PROGRAMFILES64\${LEGACY2_APP_DIR}\${LEGACY2_APP_EXE}"
        StrCpy $LegacyDir "$PROGRAMFILES64\${LEGACY2_APP_DIR}"
      ${EndIf}
    ${EndIf}
  ${EndIf}
  ${If} $LegacyDir == ""
    ${If} ${FileExists} "D:\Program Files\${LEGACY2_APP_DIR}\${APP_EXE}"
      StrCpy $LegacyDir "D:\Program Files\${LEGACY2_APP_DIR}"
    ${Else}
      ${If} ${FileExists} "D:\Program Files\${LEGACY2_APP_DIR}\${LEGACY2_APP_EXE}"
        StrCpy $LegacyDir "D:\Program Files\${LEGACY2_APP_DIR}"
      ${EndIf}
    ${EndIf}
  ${EndIf}

  ; --- 1c. LEGACY PractiLog install ----------------------------------------
  ; Lookup ORDER is unchanged from Task 33:
  ;   a) HKLM32\SOFTWARE\PractiLog\InstallDir  (versionless pointer the old
  ;      installer wrote in the 32-bit view);
  ;   b) the old uninstall entry's InstallLocation (same version);
  ;   c) the two well-known legacy folders.
  ; What the hit is used FOR changed: the folder is no longer installed into
  ;   as-is, it is migrated to <parent>\fluxlog in 1d.
  ; A folder counts as the old install when it holds practilog.exe (the tier-1
  ;   exe) or fluxlog.exe (an in-place upgrade of that folder): a machine that
  ;   already went through a rename keeps the old folder name, while a stale
  ;   registry pointer at a folder with no exe at all must be ignored.
  ; Tier 2 (the release this one replaces) is probed FIRST, in block 1c2
  ;   below, because it is the newer of the two legacy generations.
  ${If} $LegacyDir == ""
    ReadRegStr $R1 HKLM32 "${LEGACY_DIR_COMPAT_KEY}" "InstallDir"
    ${If} ${FileExists} "$R1\${APP_EXE}"
      StrCpy $LegacyDir "$R1"
    ${Else}
      ${If} ${FileExists} "$R1\${LEGACY_APP_EXE}"
        StrCpy $LegacyDir "$R1"
      ${EndIf}
    ${EndIf}
  ${EndIf}
  ${If} $LegacyDir == ""
    ReadRegStr $R1 HKLM64 "${LEGACY_UNINST_KEY}" "InstallLocation"
    ${If} ${FileExists} "$R1\${APP_EXE}"
      StrCpy $LegacyDir "$R1"
    ${Else}
      ${If} ${FileExists} "$R1\${LEGACY_APP_EXE}"
        StrCpy $LegacyDir "$R1"
      ${EndIf}
    ${EndIf}
  ${EndIf}
  ${If} $LegacyDir == ""
    ${If} ${FileExists} "$PROGRAMFILES64\${LEGACY_APP_DIR}\${APP_EXE}"
      StrCpy $LegacyDir "$PROGRAMFILES64\${LEGACY_APP_DIR}"
    ${Else}
      ${If} ${FileExists} "$PROGRAMFILES64\${LEGACY_APP_DIR}\${LEGACY_APP_EXE}"
        StrCpy $LegacyDir "$PROGRAMFILES64\${LEGACY_APP_DIR}"
      ${EndIf}
    ${EndIf}
  ${EndIf}
  ${If} $LegacyDir == ""
    ${If} ${FileExists} "D:\Program Files\${LEGACY_APP_DIR}\${APP_EXE}"
      StrCpy $LegacyDir "D:\Program Files\${LEGACY_APP_DIR}"
    ${Else}
      ${If} ${FileExists} "D:\Program Files\${LEGACY_APP_DIR}\${LEGACY_APP_EXE}"
        StrCpy $LegacyDir "D:\Program Files\${LEGACY_APP_DIR}"
      ${EndIf}
    ${EndIf}
  ${EndIf}

  ; --- 1d. migrate that folder to the `fluxlog` folder name ------------------
  ; The ledger lives in <install dir>\userdata and the app resolves it from the
  ; exe location, so the folder has to be RENAMED, not re-created: installing
  ; into a fresh fluxlog folder next to a stale legacy folder would start
  ; with an EMPTY ledger.  A same-volume rename keeps every byte in place.
  ${If} $LegacyDir != ""
    ; tolerate a trailing backslash coming from a registry value
    StrCpy $R2 "$LegacyDir" 1 -1
    ${If} $R2 == "\"
      StrCpy $LegacyDir "$LegacyDir" -1
    ${EndIf}

    ; already <...>\fluxlog (plain version bump of a fluxlog install)
    StrCpy $R2 "$LegacyDir" 7 -7
    ${If} $R2 == "${APP_DIR}"
      StrCpy $INSTDIR "$LegacyDir"
    ${Else}
      StrCpy $LegacyInstall "1"
      ${GetParent} "$LegacyDir" $R3
      StrCpy $R5 "$R3\${APP_DIR}"
      StrCpy $INSTDIR "$R5"

      ; does the target folder exist at all (also when it is empty)?
      StrCpy $R6 "0"
      ${If} ${FileExists} "$R5\*.*"
        StrCpy $R6 "1"
      ${Else}
        ${If} ${FileExists} "$R5\."
          StrCpy $R6 "1"
        ${EndIf}
      ${EndIf}

      ${If} $R6 == "1"
        ; ---- (b) target folder exists: copy PROGRAM FILES only ------------
        ; userdata is NEVER copied, moved or deleted here: the old ledger
        ; stays exactly where it is, in the old folder.
        DetailPrint "目标目录 $R5 已存在：复制 $LegacyDir 的程序文件（不含 userdata）…"
        ${FluxLogTrace} "ACTLOG_MIGRATE=COPY_START $LegacyDir -> $R5"
        nsExec::ExecToLog 'robocopy "$LegacyDir" "$R5" /E /XD "$LegacyDir\${APP_DATA_DIR}" "${APP_DATA_DIR}" /XF "${LEGACY_APP_EXE}" "${LEGACY2_APP_EXE}" /R:1 /W:1 /NFL /NDL /NJH /NJS /NP'
        Pop $R4
        ; robocopy exit codes are bit flags: 0-7 success, >= 8 = failure
        ${If} $R4 < 8
          DetailPrint "程序文件复制完成（robocopy 返回码 $R4）。旧目录 $LegacyDir 及其 userdata 保持原样。"
          ${FluxLogTrace} "ACTLOG_MIGRATE=COPY_OK rc=$R4 $LegacyDir -> $R5"
        ${Else}
          DetailPrint "警告：从 $LegacyDir 复制程序文件失败（robocopy 返回码 $R4），安装继续。"
          ${FluxLogTrace} "ACTLOG_MIGRATE=COPY_FAIL rc=$R4 $LegacyDir -> $R5"
          ${IfNot} ${Silent}
            MessageBox MB_OK|MB_ICONEXCLAMATION "无法把旧目录 $LegacyDir 中的程序文件复制到 $R5（robocopy 返回码 $R4）。$\n$\n安装会继续，但新目录可能缺文件。旧目录和里面的 userdata 都没有被删除。"
          ${EndIf}
        ${EndIf}
      ${Else}
        ; ---- (a) target folder missing: rename the whole folder -----------
        ; A still-running FluxLog is the normal reason this rename fails, and a
        ; tray-resident instance has NO window: the user finds no entry to close
        ; and believes the app is gone.  Windows also refuses to rename a
        ; directory whose loaded images (.exe/.dll) or open SQLite database live
        ; inside it, so terminate the candidates FIRST and retry the rename
        ; instead of reporting a failure the user cannot see the cause of.
        ; taskkill exits non-zero when the process was not running: expected.
        DetailPrint "结束可能占用 $LegacyDir 的进程（若存在）…"
        nsExec::ExecToLog 'taskkill /IM "${APP_EXE}" /F /T'
        Pop $R0
        Sleep 800
        nsExec::ExecToLog 'taskkill /IM "${LEGACY2_APP_EXE}" /F /T'
        Pop $R0
        Sleep 800
        nsExec::ExecToLog 'taskkill /IM "${LEGACY_APP_EXE}" /F /T'
        Pop $R0
        Sleep 800
        ${FluxLogTrace} "ACTLOG_MIGRATE=RENAME_PREKILL dir=$LegacyDir"

        ; up to 3 attempts; $R3 = success flag, $R6 = attempt counter
        StrCpy $R3 "0"
        StrCpy $R6 "0"
        ${Do}
          ClearErrors
          Rename "$LegacyDir" "$R5"
          ${IfNot} ${Errors}
            StrCpy $R3 "1"
            ${ExitDo}
          ${EndIf}
          IntOp $R6 $R6 + 1
          ${If} $R6 >= 3
            ${ExitDo}
          ${EndIf}
          DetailPrint "重命名失败（第 $R6/3 次），1 秒后重试…"
          ${FluxLogTrace} "ACTLOG_MIGRATE=RENAME_RETRY n=$R6"
          Sleep 1000
        ${Loop}

        ${If} $R3 != "1"
          ; Almost always fluxlog.exe (or a legacy exe) still running: Windows refuses to rename a
          ; folder whose database is open.  Falling back to an in-place install
          ; in the OLD folder keeps the ledger attached to the program - a loud,
          ; recoverable failure instead of an empty ledger in a new folder.
          StrCpy $INSTDIR "$LegacyDir"
          DetailPrint "警告：无法把 $LegacyDir 重命名为 $R5（文件被占用），本次就地安装以保住 userdata。"
          ${FluxLogTrace} "ACTLOG_MIGRATE=RENAME_FAIL $LegacyDir -> $R5"
          ${IfNot} ${Silent}
            MessageBox MB_OK|MB_ICONEXCLAMATION "无法把安装目录 $LegacyDir 重命名为 $R5。$\n$\n最常见的原因是 FluxLog 仍在运行、$LegacyDir 里的数据库被占用。为了不让日志数据（userdata）和程序被拆散，本次安装就地留在 $LegacyDir。$\n$\n请退出 FluxLog 后重新运行安装程序，安装目录就会改名为 fluxlog。"
          ${EndIf}
        ${Else}
          DetailPrint "已把旧安装目录 $LegacyDir 整体改名为 $R5（userdata 原地保留）。"
          ${FluxLogTrace} "ACTLOG_MIGRATE=RENAME_OK $LegacyDir -> $R5"
        ${EndIf}
      ${EndIf}
    ${EndIf}
  ${EndIf}

  ; --- 2/3. first install (or stale registry entry) ------------------------
  ${If} $INSTDIR == ""
    ${If} ${FileExists} "D:\*.*"
      StrCpy $INSTDIR "D:\Program Files\${APP_DIR}"
    ${Else}
      StrCpy $INSTDIR "$PROGRAMFILES64\${APP_DIR}"
    ${EndIf}
  ${EndIf}
  ${If} $LegacyInstall == "0"
    ${FluxLogTrace} "ACTLOG_MIGRATE=NONE instdir=$INSTDIR"
  ${EndIf}
FunctionEnd

; ---------------------------------------------------------------------------
; Section 1 (required, read-only): payload, userdata ACL, start menu, registry
; ---------------------------------------------------------------------------
Section "FluxLog 程序文件" SecMain
  SectionIn RO

  ; Flutter dlls are locked while fluxlog.exe runs -> kill it first.
  ; taskkill exits non-zero when the process was not running, which is normal.
  DetailPrint "结束正在运行的 FluxLog 进程（若存在）…"
  nsExec::ExecToLog 'taskkill /IM "${APP_EXE}" /F'
  Pop $R0
  Sleep 1200
  ; The old product may still be running from the legacy install dir.
  nsExec::ExecToLog 'taskkill /IM "${LEGACY_APP_EXE}" /F'
  Pop $R0
  Sleep 600
  nsExec::ExecToLog 'taskkill /IM "${LEGACY2_APP_EXE}" /F'
  Pop $R0
  Sleep 600

  SetOutPath "$INSTDIR"
  File /r "${PAYLOAD_DIR}\*.*"

  ; The legacy executable must not survive the upgrade: it would keep the old
  ; icon in the taskbar and leave two exes in one install dir.  Delete is a
  ; no-op when the file is not there.
  Delete "$INSTDIR\${LEGACY_APP_EXE}"
  Delete "$INSTDIR\${LEGACY2_APP_EXE}"

  ; Data lives inside the install dir, so the un-elevated Users group must be
  ; able to write there even when the app was installed into Program Files.
  CreateDirectory "$INSTDIR\${APP_DATA_DIR}"
  DetailPrint "授权 Users 组修改 $INSTDIR\${APP_DATA_DIR} …"
  nsExec::ExecToLog 'icacls "$INSTDIR\${APP_DATA_DIR}" /grant "${USERS_SID}:(OI)(CI)M" /t /c /q'
  Pop $R0
  ${If} $R0 != "0"
    DetailPrint "警告：userdata 目录授权失败（icacls 返回码 $R0），安装继续。"
    ${IfNot} ${Silent}
      MessageBox MB_OK|MB_ICONEXCLAMATION "无法给 Users 组授予 $INSTDIR\${APP_DATA_DIR} 的修改权限（icacls 返回码 $R0）。$\n$\n安装仍然会继续，但没有管理员权限的账户可能无法写入日志数据；FluxLog 在这种情况下会退回使用自己的用户数据目录。"
    ${EndIf}
  ${EndIf}

  ; Start menu shortcut is mandatory (this section cannot be unchecked).
  CreateDirectory "$SMPROGRAMS\${SM_FOLDER}"
  CreateShortCut "$SMPROGRAMS\${SM_FOLDER}\${APP_BRAND}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0 SW_SHOWNORMAL "" "$INSTDIR"
  CreateShortCut "$SMPROGRAMS\${SM_FOLDER}\卸载 FluxLog.lnk" "$INSTDIR\uninstall.exe"

  ; --- 清理本产品旧版本卸载注册表键 -----------------------------------------
  ; 根因：卸载键名是 ${APP_NAME}_${VERSION}（即 fluxlog_<版本>），每次升级
  ; 都会写入一条新键名；旧版本的 fluxlog_* 键从不删除，于是「设置 → 应用」
  ; 里会累积出多个 FluxLog。
  ; 行为：在写入当前版本的卸载键之前，无条件枚举 Uninstall 父键，删除所有以
  ; "${APP_NAME}_"（fluxlog_）开头的子键；每删一个就把索引归零重扫（删除后
  ; 后续索引会移位，与下方 legacy 清理循环同形）。只清 fluxlog_ 前缀，不碰
  ; PractiLog / actlog 旧产品的键。
  StrCpy $R7 0
  EnumFluxLogUninstLoop:
  EnumRegKey $R2 HKLM64 "${UNINST_PARENT}" $R7
  ${If} $R2 == ""
    Goto EnumFluxLogUninstDone
  ${EndIf}
  IntOp $R7 $R7 + 1
  StrCpy $R3 $R2 8
  ${If} $R3 == "${APP_NAME}_"
    DeleteRegKey HKLM64 "${UNINST_PARENT}\$R2"
    StrCpy $R7 0
  ${EndIf}
  Goto EnumFluxLogUninstLoop
  EnumFluxLogUninstDone:

  ; --- uninstall registry ---------------------------------------------------
  WriteRegStr   HKLM64 "${UNINST_KEY}" "DisplayName"           "${APP_CN}"
  WriteRegStr   HKLM64 "${UNINST_KEY}" "UninstallDisplayName"  "${APP_CN}"
  WriteRegStr   HKLM64 "${UNINST_KEY}" "DisplayVersion"        "${VERSION}"
  WriteRegStr   HKLM64 "${UNINST_KEY}" "Publisher"             "${PUBLISHER}"
  WriteRegStr   HKLM64 "${UNINST_KEY}" "DisplayIcon"           "$INSTDIR\${APP_EXE}"
  WriteRegStr   HKLM64 "${UNINST_KEY}" "InstallLocation"       "$INSTDIR"
  WriteRegStr   HKLM64 "${UNINST_KEY}" "UninstallString"       '"$INSTDIR\uninstall.exe"'
  WriteRegStr   HKLM64 "${UNINST_KEY}" "QuietUninstallString"  '"$INSTDIR\uninstall.exe" /S'
  WriteRegDWORD HKLM64 "${UNINST_KEY}" "EstimatedSize"          ${ESTIMATED_SIZE_KB}
  WriteRegDWORD HKLM64 "${UNINST_KEY}" "NoModify"               1
  WriteRegDWORD HKLM64 "${UNINST_KEY}" "NoRepair"               1

  ; versionless pointer for InstallDirRegKey, written in the 32-bit view that
  ; NSIS core uses when it evaluates InstallDirRegKey before .onInit
  WriteRegStr HKLM32 "${DIR_COMPAT_KEY}" "InstallDir" "$INSTDIR"

  ; --- legacy cleanup -------------------------------------------------------
  ; Only when this install really took the old install dir over: then the old
  ; pointers are stale (they point at practilog.exe, which no longer exists)
  ; and the Apps & Features list would show a dead entry.  A parallel legacy
  ; install that was NOT taken over keeps its own valid pointers and is left
  ; completely alone.
  ${If} $LegacyInstall == "1"
    DetailPrint "检测到旧版安装（${LEGACY_APP_DIR}），已迁移到 ${APP_DIR} 目录，清理旧版残留…"
    ; old Start Menu / Desktop shortcuts pointed at the old exe
    Delete "$SMPROGRAMS\${LEGACY_SM_FOLDER}\${LEGACY_APP_CN}.lnk"
    Delete "$SMPROGRAMS\${LEGACY_SM_FOLDER}\卸载${LEGACY_APP_CN}.lnk"
    RMDir  "$SMPROGRAMS\${LEGACY_SM_FOLDER}"
    Delete "$DESKTOP\${LEGACY_APP_CN}.lnk"
    ; tier 2 (previous release) leftovers
    Delete "$SMPROGRAMS\${LEGACY2_SM_FOLDER}\${LEGACY2_APP_NAME}.lnk"
    Delete "$DESKTOP\${LEGACY2_APP_NAME}.lnk"
    RMDir  "$SMPROGRAMS\${LEGACY2_SM_FOLDER}"
    ; old autostart value (name = PractiLog) pointed at the old exe
    DeleteRegValue HKLM64 "${RUN_KEY}" "${LEGACY_APP_NAME}"
    DeleteRegValue HKLM64 "${RUN_KEY}" "${LEGACY2_APP_NAME}"
    ; old versionless compat pointer
    DeleteRegKey HKLM32 "${LEGACY_DIR_COMPAT_KEY}"
    DeleteRegKey HKLM32 "${LEGACY2_DIR_COMPAT_KEY}"
    ; old uninstall entries of ANY version: scan the Uninstall parent and drop
    ; every subkey whose name starts with "PractiLog".  The index is reset
    ; after a delete, because removing a key shifts the following indexes.
    StrCpy $R7 0
    EnumRegKeyLoop:
    EnumRegKey $R2 HKLM64 "${UNINST_PARENT}" $R7
    ${If} $R2 == ""
      Goto EnumRegKeyDone
    ${EndIf}
    IntOp $R7 $R7 + 1
    StrCpy $R3 $R2 9
    ${If} $R3 == "${LEGACY_APP_NAME}"
      DeleteRegKey HKLM64 "${UNINST_PARENT}\$R2"
      StrCpy $R7 0
    ${EndIf}
    Goto EnumRegKeyLoop
    EnumRegKeyDone:
  ${EndIf}
  ; tier 2: the previous release's uninstall entries (any version)
  ${If} $LegacyInstall == "1"
    StrCpy $R7 0
    EnumRegKeyLoop2:
    EnumRegKey $R2 HKLM64 "${UNINST_PARENT}" $R7
    ${If} $R2 == ""
      Goto EnumRegKeyDone2
    ${EndIf}
    IntOp $R7 $R7 + 1
    StrCpy $R3 $R2 6
    ${If} $R3 == "${LEGACY2_APP_NAME}"
      DeleteRegKey HKLM64 "${UNINST_PARENT}\$R2"
      StrCpy $R7 0
    ${EndIf}
    Goto EnumRegKeyLoop2
    EnumRegKeyDone2:
  ${EndIf}

  WriteUninstaller "$INSTDIR\uninstall.exe"
SectionEnd

; ---------------------------------------------------------------------------
; Section 2 (optional, checked by default): desktop shortcut
; ---------------------------------------------------------------------------
Section "创建桌面快捷方式" SecDesktop
  CreateShortCut "$DESKTOP\${APP_BRAND}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0 SW_SHOWNORMAL "" "$INSTDIR"
SectionEnd

; ---------------------------------------------------------------------------
; Section 3 (optional, checked by default): start at logon
; ---------------------------------------------------------------------------
Section "开机自动启动" SecAutostart
  WriteRegStr HKLM64 "${RUN_KEY}" "${APP_NAME}" "$INSTDIR\${APP_EXE}"
SectionEnd

; ---------------- component descriptions ----------------------------------
!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecMain}      "程序文件、开始菜单快捷方式与卸载注册信息（必选）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecDesktop}   "在公共桌面创建「FluxLog」快捷方式。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecAutostart} "登录 Windows 后自动启动 FluxLog（HKLM 的 Run 键）。"
!insertmacro MUI_FUNCTION_DESCRIPTION_END

; ===========================================================================
; Uninstaller
; ===========================================================================
Function un.onInit
  SetRegView 64
  SetShellVarContext all
FunctionEnd

Section "Uninstall"
  ; Decide about the data dir only after MUI_UNPAGE_CONFIRM, so a cancelled
  ; uninstall never asks (and never deletes). Silent mode keeps the data.
  ${If} ${Silent}
    StrCpy $DelUserData "0"
  ${Else}
    MessageBox MB_YESNO|MB_ICONEXCLAMATION "是否同时删除安装目录内的 ${APP_DATA_DIR}（含全部日志与工作记录）？$\n$\n选「是」：永久删除 $INSTDIR\${APP_DATA_DIR}，数据无法恢复。$\n$\n选「否」：保留数据目录，安装目录也会因此留在磁盘上。" IDYes PL_ask_yes
      StrCpy $DelUserData "0"
      Goto PL_ask_end
      PL_ask_yes:
      StrCpy $DelUserData "1"
    PL_ask_end:
  ${EndIf}

  DetailPrint "结束正在运行的 FluxLog 进程（若存在）…"
  nsExec::ExecToLog 'taskkill /IM "${APP_EXE}" /F'
  Pop $R0
  Sleep 1000
  nsExec::ExecToLog 'taskkill /IM "${LEGACY_APP_EXE}" /F'
  Pop $R0
  Sleep 400
  nsExec::ExecToLog 'taskkill /IM "${LEGACY2_APP_EXE}" /F'
  Pop $R0
  Sleep 400

  Delete "$SMPROGRAMS\${SM_FOLDER}\${APP_BRAND}.lnk"
  Delete "$SMPROGRAMS\${SM_FOLDER}\卸载 FluxLog.lnk"
  RMDir  "$SMPROGRAMS\${SM_FOLDER}"
  Delete "$DESKTOP\${APP_BRAND}.lnk"
  ; the legacy Chinese-named shortcuts, in case the install dir was inherited
  Delete "$SMPROGRAMS\${LEGACY_SM_FOLDER}\${LEGACY_APP_CN}.lnk"
  Delete "$SMPROGRAMS\${LEGACY_SM_FOLDER}\卸载${LEGACY_APP_CN}.lnk"
  RMDir  "$SMPROGRAMS\${LEGACY_SM_FOLDER}"
  Delete "$DESKTOP\${LEGACY_APP_CN}.lnk"

  DeleteRegValue HKLM64 "${RUN_KEY}" "${APP_NAME}"
  DeleteRegValue HKLM64 "${RUN_KEY}" "${LEGACY_APP_NAME}"
  DeleteRegValue HKLM64 "${RUN_KEY}" "${LEGACY2_APP_NAME}"

  ${If} $DelUserData == "1"
    DetailPrint "删除数据目录 $INSTDIR\${APP_DATA_DIR} …"
    RMDir /r "$INSTDIR\${APP_DATA_DIR}"
  ${Else}
    DetailPrint "保留数据目录 $INSTDIR\${APP_DATA_DIR}"
  ${EndIf}

  Delete "$INSTDIR\${APP_EXE}"
  Delete "$INSTDIR\${LEGACY_APP_EXE}"
  Delete "$INSTDIR\${LEGACY2_APP_EXE}"
  Delete "$INSTDIR\*.dll"
  Delete "$INSTDIR\*.json"
  RMDir /r "$INSTDIR\data"
  Delete "$INSTDIR\uninstall.exe"

  DeleteRegKey HKLM64 "${UNINST_KEY}"
  DeleteRegKey HKLM32 "${DIR_COMPAT_KEY}"
  ; best effort: the legacy compat pointer. It can only be removed when the
  ; uninstaller runs elevated, exactly like the new one.
  DeleteRegKey HKLM32 "${LEGACY_DIR_COMPAT_KEY}"
  DeleteRegKey HKLM32 "${LEGACY2_DIR_COMPAT_KEY}"
  ; Only removes $INSTDIR when it is empty. If the user chose to keep userdata
  ; this is expected to fail and the folder stays behind on purpose.
  RMDir "$INSTDIR"
SectionEnd
