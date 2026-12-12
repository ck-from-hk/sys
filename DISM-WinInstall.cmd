@echo off
setlocal EnableExtensions EnableDelayedExpansion
mode con: cols=100 lines=42 >nul 2>&1

:: Self-Integrity Guard: zero-findstr, zero-literal-double-equals check before cls
set "_E=a=b"
set "_EQ=!_E:~1,1!"
"%SystemRoot%\System32\find.exe" """!_EQ!!_EQ!""" < "%~f0" >nul 2>&1
if errorlevel 1 (
    echo [FATAL] Script corrupted during save/paste: comparison operators are missing.
    echo         Use the Copy icon at the top-right of the code block and save as UTF-8 [no BOM] + CRLF.
    pause
    exit /b 1
)
set "_E="
set "_EQ="

:: ============================================================================
:: DISM Windows Installer v0.12rc
:: Project URL: www.github.com/ck-from-hk/sys
:: Architecture: Pure ASCII Batch Core + Tail UTF-8 Language Pack [EN / TC / SC]
:: Features: Command Dock [Last 4 + Next Preview], Submenu Previews,
::           Read-Only / Dry-Run Mode [RO_SAFE], One-Click Copy & Export,
::           Fail-Closed DiskPart & GPT GUID Guards, DISM Apply/Drivers/Debloat,
::           OOBE XML [Auto Self-Cleanup], BitLocker, WTG,
::           ISO Tools [Extract / Built-in IMAPI2FS Pack / oscdimg Bootable],
::           Dual-Env Hardened [Official Minimal WinPE + Full Windows]
:: ============================================================================
set "APP_VER=0.12rc"
set "APP_URL=www.github.com/ck-from-hk/sys"

:: Explicit system binary paths [prevents PATH hijacking & GNU find collision]
set "FIND_EXE=%SystemRoot%\System32\find.exe"
set "FINDSTR_EXE="
if exist "%SystemRoot%\System32\findstr.exe" set "FINDSTR_EXE=%SystemRoot%\System32\findstr.exe"
set "PS_EXE="
if exist "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "DISM_EXE=%SystemRoot%\System32\dism.exe"
set "DP_EXE=%SystemRoot%\System32\diskpart.exe"
set "REG_EXE=%SystemRoot%\System32\reg.exe"
set "BCDBOOT_EXE=%SystemRoot%\System32\bcdboot.exe"
set "BCDEDIT_EXE=%SystemRoot%\System32\bcdedit.exe"
set "BDE_EXE=%SystemRoot%\System32\manage-bde.exe"
set "CLIP_EXE=%SystemRoot%\System32\clip.exe"
set "FSUTIL_EXE=%SystemRoot%\System32\fsutil.exe"
set "CERTUTIL_EXE=%SystemRoot%\System32\certutil.exe"
set "CHCP_EXE=%SystemRoot%\System32\chcp.com"
set "PING_EXE=%SystemRoot%\System32\ping.exe"
set "FLTMC_EXE=%SystemRoot%\System32\fltmc.exe"
set "MOUNTVOL_EXE=%SystemRoot%\System32\mountvol.exe"
set "XCOPY_EXE=%SystemRoot%\System32\xcopy.exe"

:: Capture original console code page safely across localized Windows
set "ORIG_CP=437"
for /f "tokens=2 delims=:" %%A in ('"%CHCP_EXE%" 2^>nul') do set "ORIG_CP=%%A"
set "ORIG_CP=!ORIG_CP: =!"
set "ORIG_CP=!ORIG_CP:.=!"
call :IS_NUM ORIG_CP _CP_OK
if "!_CP_OK!"=="0" set "ORIG_CP=437"
if "!ORIG_CP!"=="0" set "ORIG_CP=437"
set "CP_CHANGED=0"

:: Default language: English [EN] - press [L] anytime to switch to TC / SC
set "CUR_LANG=EN"
call :LOAD_LANG
title !L_APP_TITLE! - !APP_URL!

:: Detect WinPE vs Installed Windows and WinPE boot firmware [UEFI / BIOS]
set "IS_WINPE=0"
set "PE_FW="
"%REG_EXE%" query "HKLM\SYSTEM\CurrentControlSet\Control\MiniNT" >nul 2>&1
if not errorlevel 1 (
    set "IS_WINPE=1"
    for /f "tokens=1,3" %%A in ('"%REG_EXE%" query "HKLM\SYSTEM\CurrentControlSet\Control" /v PEFirmwareType 2^>nul') do (
        if /i "%%A"=="PEFirmwareType" (
            if /i "%%B"=="0x1" set "PE_FW=BIOS"
            if /i "%%B"=="0x2" set "PE_FW=UEFI"
        )
    )
)

:: Detect Admin privilege [verifies with net session if fltmc fails or is absent]
set "IS_ADMIN=1"
set "READ_ONLY=0"
if "%IS_WINPE%"=="0" (
    if exist "%FLTMC_EXE%" (
        "%FLTMC_EXE%" >nul 2>&1
        if errorlevel 1 (
            "%SystemRoot%\System32\net.exe" session >nul 2>&1
            if errorlevel 1 (
                set "IS_ADMIN=0"
                set "READ_ONLY=1"
            )
        )
    ) else (
        "%SystemRoot%\System32\net.exe" session >nul 2>&1
        if errorlevel 1 (
            set "IS_ADMIN=0"
            set "READ_ONLY=1"
        )
    )
)

:: Verify TEMP writability using unique filename [no wildcard deletion]
set "SESSION_ID=!RANDOM!_!RANDOM!"
if not defined TEMP set "TEMP=%SystemRoot%\Temp"
if not exist "%TEMP%" mkdir "%TEMP%" >nul 2>&1
set "_T_FILE=%TEMP%\._dism_t_!SESSION_ID!.tmp"
set "_T_OK=0"
(echo. > "!_T_FILE!") 2>nul && (
    del /f /q "!_T_FILE!" >nul 2>&1
    set "_T_OK=1"
)
if "!_T_OK!"=="0" (
    set "TEMP=%SystemRoot%\Temp"
    if not exist "%TEMP%" mkdir "%TEMP%" >nul 2>&1
)

:: Exclusive per-session temporary directory creation [retry loop prevents pre-created hijacking]
set "WORK_TMP="
set "WORK_TMP_OWNED=0"
for /L %%R in (1,1,5) do (
    if "!WORK_TMP_OWNED!"=="0" (
        set "_TRY_SID=!RANDOM!_!RANDOM!_%%R"
        set "_TRY_TMP=%TEMP%\DismWin_!_TRY_SID!"
        if not exist "!_TRY_TMP!\" (
            mkdir "!_TRY_TMP!" >nul 2>&1
            if not errorlevel 1 (
                set "SESSION_ID=!_TRY_SID!"
                set "WORK_TMP=!_TRY_TMP!"
                set "WORK_TMP_OWNED=1"
            )
        )
    )
)
if "!WORK_TMP_OWNED!"=="0" set "WORK_TMP=%TEMP%"

set "DP_SCRIPT=%WORK_TMP%\dism_dp_!SESSION_ID!.txt"
set "DP_OUT=%WORK_TMP%\dism_dp_out_!SESSION_ID!.txt"
set "APPX_TMP=%WORK_TMP%\dism_appx_!SESSION_ID!.txt"
set "CLIP_TMP=%WORK_TMP%\dism_clip_!SESSION_ID!.txt"
set "LANG_TMP=%WORK_TMP%\dism_lang_!SESSION_ID!.txt"

:: Verify temp script writability for fail-closed DiskPart operations
set "DP_WRITE_OK=0"
(echo. > "%DP_SCRIPT%") 2>nul && (
    del /f /q "%DP_SCRIPT%" >nul 2>&1
    set "DP_WRITE_OK=1"
)

:: Session-unique offline registry hive mount names [never collides with other instances/tools]
set "HIVE_SW=HKLM\DW_SW_!SESSION_ID!"
set "HIVE_SYS=HKLM\DW_SYS_!SESSION_ID!"
set "HIVE_DEF=HKLM\DW_DEF_!SESSION_ID!"

:: Check clip.exe availability [absent in standard WinPE]
set "HAS_CLIP=0"
if exist "%CLIP_EXE%" set "HAS_CLIP=1"

:: Determine writable base directory without creating an empty log prematurely
set "WORK_BASE=%TEMP%"
set "_W_FILE=%~dp0._dism_w_!SESSION_ID!.tmp"
(echo. > "!_W_FILE!") 2>nul && (
    del /f /q "!_W_FILE!" >nul 2>&1
    set "WORK_BASE=%~dp0"
    if "!WORK_BASE:~-1!"=="\" set "WORK_BASE=!WORK_BASE:~0,-1!"
)
set "LOG_FILE=!WORK_BASE!\DismWinInstaller.log"
if exist "!LOG_FILE!\" (
    set "WORK_BASE=%TEMP%"
    set "LOG_FILE=%TEMP%\DismWinInstaller.log"
)
set "EXPORT_FILE=!WORK_BASE!\DismWinInstaller_Plan.cmd"
set "DP_EXPORT_FILE=!WORK_BASE!\DismWinInstaller_DiskPart.txt"

set "HAS_BDE=0"
if exist "%BDE_EXE%" set "HAS_BDE=1"

:: Default settings
set "IMG_PATH="
set "IMG_SRC_NOTE="
set "IMG_ISO_DRV="
set "LAST_MNT_ISO="
set "AUTO_CNT=0"
set "AUTO_DRVS="
set "WIM_INDEX="
set "TARGET_DRV="
set "BOOT_DRV=AUTO"
set "FW_MODE=ALL"
set "DO_BCD=Y"
set "KEEP_DEF=N"
set "KEEP_DEF_BAK="
set "USE_COMPACT=N"
set "USE_VERIFY=N"
set "NO_BITLOCKER=Y"
set "SKIP_OOBE=Y"
set "OOBE_MODE=PROMPT"
set "OOBE_USER=User"
set "OOBE_PASS="
set "OOBE_ARCH=AUTO"
set "OOBE_COMPNAME="
set "OOBE_FIRSTLOGON="
set "NO_ADS=N"
set "DEBLOAT_APPX=N"
set "WTG_MODE=N"
set "WTG_SAN_SHIELD=Y"
set "SHOW_CMD_DOCK=Y"
set "DRV_DIR="
set "DRV_ISO_MNT="
set "DRV_UNSIGNED=N"
set "SEVENZ="
set "SEVENZ_PORTABLE=0"
set "SEVENZ_CONFIRMED=0"
set "OSCDIMG="
set "OSCDIMG_PORTABLE=0"
set "OSCDIMG_CONFIRMED=0"
set "BCD_STORE="
set "BCD_STORE_IS_HOST=0"
set "LOCKED_HIVES="
set "CLIP_MSG="

:: Initialize 4-slot Command Dock ring buffer
set "CH_1="
set "CR_1=------"
set "CH_2="
set "CR_2=------"
set "CH_3="
set "CR_3=------"
set "CH_4="
set "CR_4=------"

:: Preset bloatware package prefixes [split into short lines]
set "BLOAT_LIST=Clipchamp.Clipchamp Microsoft.BingNews Microsoft.BingWeather Microsoft.BingSearch Microsoft.GamingApp Microsoft.GetHelp Microsoft.Getstarted Microsoft.MicrosoftOfficeHub Microsoft.MicrosoftSolitaireCollection"
set "BLOAT_LIST=!BLOAT_LIST! Microsoft.People Microsoft.PowerAutomateDesktop Microsoft.Todos Microsoft.WindowsFeedbackHub Microsoft.WindowsMaps Microsoft.XboxApp Microsoft.XboxGamingOverlay Microsoft.XboxIdentityProvider Microsoft.XboxSpeechToTextOverlay"
set "BLOAT_LIST=!BLOAT_LIST! Microsoft.Xbox.TCUI Microsoft.YourPhone Microsoft.ZuneMusic Microsoft.ZuneVideo Microsoft.549981C3F5F10 MicrosoftCorporationII.QuickAssist MicrosoftTeams MSTeams Microsoft.Copilot Microsoft.OutlookForWindows Microsoft.WindowsCommunicationsApps Microsoft.SkypeApp Microsoft.MixedReality.Portal Microsoft.3DViewer Microsoft.Microsoft3DViewer Microsoft.Wallet"

:: Protected core Appx prefixes [blocked from keyword removal]
set "APPX_PROTECT=Microsoft.WindowsStore Microsoft.StorePurchaseApp Microsoft.VCLibs Microsoft.NET.Native Microsoft.UI.Xaml Microsoft.DesktopAppInstaller Microsoft.SecHealthUI Microsoft.WindowsTerminal Microsoft.WindowsNotepad Microsoft.WindowsCalculator"
set "APPX_PROTECT=!APPX_PROTECT! Microsoft.HEIFImageExtension Microsoft.VP9VideoExtensions Microsoft.WebMediaExtensions Microsoft.WebpImageExtension Microsoft.Windows.Photos Microsoft.Paint Microsoft.ScreenSketch"

call :AUTO_DETECT_IMG
call :FIND_7Z

:: ============================================================================
:: MAIN MENU [Compact 31-Line Layout + Non-numbered Status Tags + Command Dock]
:: ============================================================================
:MAIN_MENU
call :BUILD_INSTALL_CMDS
cls
echo ============================================================================
if "%IS_WINPE%"=="1" (
    set "_PE_TAG=!L_MODE_PE!"
    if defined PE_FW set "_PE_TAG=!_PE_TAG! ^| !PE_FW!"
    if "!READ_ONLY!"=="1" (
        echo   !L_APP_TITLE!  [!_PE_TAG! ^| DRY-RUN ^| !CUR_LANG!]
    ) else (
        echo   !L_APP_TITLE!  [!_PE_TAG! ^| !CUR_LANG!]
    )
) else (
    if "!IS_ADMIN!"=="0" (
        echo   !L_APP_TITLE!  [NO ADMIN: READ-ONLY ^| !CUR_LANG!]  !APP_URL!
    ) else if "!READ_ONLY!"=="1" (
        echo   !L_APP_TITLE!  [!L_MODE_WIN! ^| DRY-RUN ^| !CUR_LANG!]
    ) else (
        echo   !L_APP_TITLE!  [!L_MODE_WIN! ^| !CUR_LANG!]  !APP_URL!
    )
)
echo ============================================================================
if defined IMG_PATH (
    if defined IMG_SRC_NOTE (
        echo   [IMG] !L_S_IMG! : !IMG_PATH! [!IMG_SRC_NOTE!]
    ) else (
        echo   [IMG] !L_S_IMG! : !IMG_PATH!
    )
    if !AUTO_CNT! GTR 1 (
        echo                   [!L_FOUND_MULTI! !AUTO_CNT! - !AUTO_DRVS!]
    )
) else (
    echo   [IMG] !L_S_IMG! : [!L_NOT_SET!]
)
echo   [TGT] !L_S_IDX! : Index !WIM_INDEX!  ^|  !L_S_TGT! : !TARGET_DRV!
if "!DO_BCD!"=="Y" (
    echo   [BCD] !L_S_BCD! : ON [Boot: !BOOT_DRV! / FW: !FW_MODE! / KeepDef: !KEEP_DEF!]
) else (
    echo   [BCD] !L_S_BCD! : OFF
)
if "!NO_BITLOCKER!"=="Y" (set "BL_TAG=OFF") else (set "BL_TAG=OS")
echo   [OPT] !L_S_OPT! : Compact [!USE_COMPACT!] ^| Verify [!USE_VERIFY!] ^| AutoBL [!BL_TAG!] ^| OOBE [!SKIP_OOBE!/!OOBE_MODE!] ^| RO [!READ_ONLY!]
echo   [TWK] !L_S_TWK! : NoAds/Tel [!NO_ADS!] ^| DebloatAppx [!DEBLOAT_APPX!] ^| WTG [!WTG_MODE! / SAN:!WTG_SAN_SHIELD!]
if defined DRV_DIR (
    echo   [DRV] !L_S_DRV! : !DRV_DIR! [ForceUnsigned: !DRV_UNSIGNED!]
) else (
    echo   [DRV] !L_S_DRV! : [None]
)
echo ----------------------------------------------------------------------------
echo   [1] !L_M1!
echo   [2] !L_M2!
echo   [3] !L_M3!
echo   [4] !L_M4!
echo   [5] !L_M5!
echo   [6] !L_M6!
echo   [7] !L_M7!
echo   [8] !L_M8!
echo   [O] !L_MO!
echo   [W] !L_MW!
echo   [I] !L_MI!
echo   [L] !L_ML! [!CUR_LANG!]   ^|   [C] !L_MC!
echo   [9] !L_M9!   ^|   [0] !L_M0!
if "!SHOW_CMD_DOCK!"=="Y" call :DRAW_CMD_DOCK
if defined CLIP_MSG (
    echo   !CLIP_MSG!
    set "CLIP_MSG="
)
echo ============================================================================
call :ASK MENU_SEL "!L_P_OPT! "
call :CLEAN_INPUT MENU_SEL

if "!MENU_SEL!"=="1" goto :OPT_SELECT_IMG
if "!MENU_SEL!"=="2" goto :OPT_SELECT_INDEX
if "!MENU_SEL!"=="3" goto :OPT_DISKPART_MENU
if "!MENU_SEL!"=="4" goto :OPT_TARGET_BOOT
if "!MENU_SEL!"=="5" goto :OPT_DRIVER_MENU
if "!MENU_SEL!"=="6" goto :OPT_BCD_MENU
if "!MENU_SEL!"=="7" goto :OPT_BITLOCKER_MENU
if "!MENU_SEL!"=="8" goto :OPT_OOBE_MENU
if /i "!MENU_SEL!"=="O" goto :OPT_OPTIMIZE_MENU
if /i "!MENU_SEL!"=="W" goto :OPT_WTG_MENU
if /i "!MENU_SEL!"=="I" goto :OPT_ISO_MENU
if /i "!MENU_SEL!"=="L" goto :OPT_SWITCH_LANG
if /i "!MENU_SEL!"=="C" (
    call :COPY_PIPELINE_CMDS
    goto :MAIN_MENU
)
if /i "!MENU_SEL!"=="C1" (call :COPY_SLOT 1 & goto :MAIN_MENU)
if /i "!MENU_SEL!"=="C2" (call :COPY_SLOT 2 & goto :MAIN_MENU)
if /i "!MENU_SEL!"=="C3" (call :COPY_SLOT 3 & goto :MAIN_MENU)
if /i "!MENU_SEL!"=="C4" (call :COPY_SLOT 4 & goto :MAIN_MENU)
if "!MENU_SEL!"=="9" goto :OPT_RUN_INSTALL
if "!MENU_SEL!"=="0" (
    call :CLEANUP_TMP
    call :RESTORE_CP
    exit /b 0
)
goto :MAIN_MENU

:: ============================================================================
:: [L] Switch Language [EN / TC / SC]
:: ============================================================================
:OPT_SWITCH_LANG
cls
echo ============================================================================
echo  [L] !L_ML!
echo ============================================================================
echo   [1] English [EN - Default, Pure ASCII, works in all WinPE]
echo   [2] Traditional Chinese [TC - UTF-8]
echo   [3] Simplified Chinese [SC - UTF-8]
echo   [0] !L_BACK!
echo ----------------------------------------------------------------------------
if "%IS_WINPE%"=="1" if not "!ORIG_CP!"=="950" if not "!ORIG_CP!"=="936" (
    echo   [NOTE] Non-Chinese WinPE [CP !ORIG_CP!] may lack CJK fonts [square boxes].
    echo          Press [L] then [1] anytime to return to English.
)
call :ASK LG_SEL "!L_P_OPT! "
call :CLEAN_INPUT LG_SEL
if "!LG_SEL!"=="1" (
    set "CUR_LANG=EN"
    call :LOAD_LANG
    title !L_APP_TITLE! - !APP_URL!
)
if "!LG_SEL!"=="2" (
    set "CUR_LANG=TC"
    call :LOAD_LANG
    title !L_APP_TITLE! - !APP_URL!
)
if "!LG_SEL!"=="3" (
    set "CUR_LANG=SC"
    call :LOAD_LANG
    title !L_APP_TITLE! - !APP_URL!
)
goto :MAIN_MENU

:: ============================================================================
:: [1] Scan or Select Image File [Skips Mapped Network Drives]
:: ============================================================================
:OPT_SELECT_IMG
cls
echo ============================================================================
echo  [1] !L_M1!
echo ============================================================================
echo !L_SCAN_MSG!
echo.
set "SCAN_CNT=0"
for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z X) do (
    "%REG_EXE%" query "HKCU\Network\%%D" >nul 2>&1
    if errorlevel 1 (
        if exist "%%D:\" (
            for %%P in (
                "%%D:\sources\install.wim"
                "%%D:\sources\install.esd"
                "%%D:\sources\install.swm"
                "%%D:\ExtractedWIM\install.wim"
                "%%D:\ExtractedWIM\install.esd"
                "%%D:\ExtractedWIM\install.swm"
            ) do (
                if exist "%%~P" (
                    set /a SCAN_CNT+=1
                    set "SCAN_!SCAN_CNT!=%%~P"
                    echo   [!SCAN_CNT!] %%~P
                )
            )
        )
    )
)
if "!SCAN_CNT!"=="0" echo   [!L_NO_IMG_FOUND!]
echo.
echo !L_P_IMG_HINT!
call :ASK IN_IMG "!L_P_PATH! "
call :CLEAN_INPUT IN_IMG
if not defined IN_IMG goto :MAIN_MENU

set "MATCHED_SCAN="
for /L %%N in (1,1,!SCAN_CNT!) do (
    if "!IN_IMG!"=="%%N" set "MATCHED_SCAN=!SCAN_%%N!"
)

if defined MATCHED_SCAN (
    set "IMG_PATH=!MATCHED_SCAN!"
    set "IMG_SRC_NOTE=Media"
    set "IMG_ISO_DRV="
    set "AUTO_CNT=0"
    set "AUTO_DRVS="
) else (
    call :IS_SAFE_PATH IN_IMG _P_OK
    if "!_P_OK!"=="0" (
        echo !L_ERR_PATH!
        pause
        goto :OPT_SELECT_IMG
    )
    set "_IMG_EXT="
    for %%F in ("!IN_IMG!") do set "_IMG_EXT=%%~xF"
    if /i "!_IMG_EXT!"==".iso" (
        echo [INFO] .iso files must be mounted or extracted via Menu [I] -^> [1].
        pause
        goto :OPT_ISO_MENU
    )
    if /i not "!_IMG_EXT!"==".wim" if /i not "!_IMG_EXT!"==".esd" if /i not "!_IMG_EXT!"==".swm" (
        echo [ERROR] Unsupported file type [!_IMG_EXT!]. Select .wim, .esd, or .swm.
        pause
        goto :OPT_SELECT_IMG
    )
    if not exist "!IN_IMG!" (
        if "!READ_ONLY!"=="1" (
            echo [READ-ONLY] File not found locally; accepted for command generation.
            set "IMG_PATH=!IN_IMG!"
            set "IMG_SRC_NOTE=Virtual"
            set "IMG_ISO_DRV="
            set "AUTO_CNT=0"
            set "AUTO_DRVS="
            set "WIM_INDEX="
            pause
            goto :OPT_SELECT_INDEX
        )
        echo !L_ERR_NOTFOUND! "!IN_IMG!"
        pause
        goto :OPT_SELECT_IMG
    )
    for %%F in ("!IN_IMG!") do set "IMG_PATH=%%~fF"
    set "IMG_SRC_NOTE=Manual"
    set "IMG_ISO_DRV="
    set "AUTO_CNT=0"
    set "AUTO_DRVS="
)
set "WIM_INDEX="
call :WARN_IF_SWM_SUBFILE "!IMG_PATH!"
echo [OK] !IMG_PATH!
pause
goto :OPT_SELECT_INDEX

:: ============================================================================
:: [2] Query WIM/ESD Editions and Select Index [RO_SAFE Enabled]
:: ============================================================================
:OPT_SELECT_INDEX
cls
echo ============================================================================
echo  [2] !L_M2!
echo ============================================================================
if not defined IMG_PATH (
    echo !L_ERR_NOIMG!
    pause
    goto :MAIN_MENU
)
echo !L_S_IMG!: "!IMG_PATH!"
echo ----------------------------------------------------------------------------
set "_VALID_IDXS="
set "_RUN_CMD="!DISM_EXE!" /English /Get-WimInfo /WimFile:"!IMG_PATH!""
set "_DISP_CMD=dism /Get-WimInfo /WimFile:"!IMG_PATH!""
if "!IS_ADMIN!"=="0" (
    call :EXEC_VAR _RUN_CMD _DISP_CMD
    echo [READ-ONLY] DISM query requires Administrator. Enter estimated Index below.
) else (
    echo [CMD] !_DISP_CMD!
    if "!READ_ONLY!"=="0" >>"%LOG_FILE%" echo [%DATE% %TIME%] CMD: !_DISP_CMD!
    "!DISM_EXE!" /English /Get-WimInfo /WimFile:"!IMG_PATH!" > "%APPX_TMP%" 2>&1
    set "_EXEC_RC=!ERRORLEVEL!"
    if "!READ_ONLY!"=="0" >>"%LOG_FILE%" echo [%DATE% %TIME%] RC=!_EXEC_RC!
    call :PUSH_CMD _DISP_CMD !_EXEC_RC!
    if exist "%APPX_TMP%" type "%APPX_TMP%"
    if "!_EXEC_RC!"=="0" (
        set "_VALID_IDXS= "
        for /f "usebackq tokens=1,2 delims=:" %%A in ("%APPX_TMP%") do (
            set "_IK=%%A"
            set "_IK=!_IK: =!"
            if /i "!_IK!"=="Index" (
                set "_IV=%%B"
                set "_IV=!_IV: =!"
                call :IS_NUM _IV _IV_OK
                if "!_IV_OK!"=="1" (
                    call :NORM_NUM _IV
                    set "_VALID_IDXS=!_VALID_IDXS!!_IV! "
                )
            )
        )
    )
    del /f /q "%APPX_TMP%" >nul 2>&1
    if not "!_EXEC_RC!"=="0" (
        echo.
        echo !L_ERR_DISM_READ!
        if "%IS_WINPE%"=="1" echo [WinPE TIP] Older WinPE DISM may fail on newer Win11 ESD/WIM. Boot from a newer Win11 ISO.
        if "!READ_ONLY!"=="0" (
            pause
            goto :MAIN_MENU
        )
    )
)
echo ----------------------------------------------------------------------------
call :ASK IN_IDX "!L_P_INDEX! "
call :CLEAN_INPUT IN_IDX
if not defined IN_IDX goto :MAIN_MENU
call :IS_NUM IN_IDX _IDX_OK
if "!_IDX_OK!"=="0" (
    echo !L_ERR_NUM!
    pause
    goto :OPT_SELECT_INDEX
)
call :NORM_NUM IN_IDX
if "!IN_IDX!"=="0" (
    echo [ERROR] Edition Index must be 1 or greater.
    pause
    goto :OPT_SELECT_INDEX
)
if defined _VALID_IDXS (
    for %%V in ("!IN_IDX!") do (
        if "!_VALID_IDXS: %%~V =!"=="!_VALID_IDXS!" (
            echo [ERROR] Index !IN_IDX! does not exist in this image [available:!_VALID_IDXS!].
            pause
            goto :OPT_SELECT_INDEX
        )
    )
)
set "WIM_INDEX=!IN_IDX!"
goto :MAIN_MENU

:: ============================================================================
:: [3] DiskPart Disk Management Submenu
:: ============================================================================
:OPT_DISKPART_MENU
cls
echo ============================================================================
echo  [3] !L_M3!
echo ============================================================================
call :RUN_DP OVERVIEW
echo ============================================================================
echo   [1] !L_DP1!
echo   [2] !L_DP2!
echo   [3] !L_DP3!
echo   [4] !L_DP4!
echo   [5] !L_DP5!
echo   [6] !L_DP6!
echo   [7] !L_DP7!
echo   [0] !L_BACK!
echo ============================================================================
call :ASK DP_SEL "!L_P_OPT! "
call :CLEAN_INPUT DP_SEL

if "!DP_SEL!"=="1" goto :DP_LIST_PARTS
if "!DP_SEL!"=="2" goto :DP_AUTO_UEFI
if "!DP_SEL!"=="3" goto :DP_AUTO_MBR
if "!DP_SEL!"=="4" goto :DP_FORMAT_VOL
if "!DP_SEL!"=="5" goto :DP_ASSIGN_EFI
if "!DP_SEL!"=="6" goto :DP_REMOVE_LTR
if "!DP_SEL!"=="7" (
    if "!READ_ONLY!"=="1" (
        echo [READ-ONLY] Interactive DiskPart is disabled in Read-Only / Dry-Run mode.
        pause
    ) else (
        echo [INFO] Entering DiskPart. Type EXIT to return and refresh disk list.
        setlocal
        set "OOBE_PASS="
        set "UL_KEY="
        set "_RUN_CMD="
        set "_MASK_CMD="
        "%DP_EXE%"
        endlocal
    )
    goto :OPT_DISKPART_MENU
)
if "!DP_SEL!"=="0" goto :MAIN_MENU
goto :OPT_DISKPART_MENU

:DP_LIST_PARTS
echo.
call :ASK DP_D "!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_DISKPART_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)
call :NORM_NUM DP_D
echo ----------------------------------------------------------------------------
set "_DP_SUM=diskpart^> select disk !DP_D! ; detail disk ; list partition"
call :ANNOUNCE_CMD _DP_SUM
if "!IS_ADMIN!"=="0" (
    echo [READ-ONLY] DiskPart query skipped [No Admin].
    call :FINISH_CMD _DP_SUM RO
) else (
    call :RUN_DP PARTS !DP_D!
    call :FINISH_CMD _DP_SUM 0
)
echo ----------------------------------------------------------------------------
pause
goto :OPT_DISKPART_MENU

:DP_AUTO_UEFI
cls
echo ============================================================================
echo  !L_WARN_WIPE!
echo ============================================================================
call :RUN_DP OVERVIEW
echo ----------------------------------------------------------------------------
call :ASK DP_D "!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_DISKPART_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)
call :NORM_NUM DP_D

call :CHECK_DISK_SAFE !DP_D! _DISK_ST _DISK_BLK
if /i "!_DISK_ST!"=="BLOCKED" (
    echo !L_ERR_DISK_PROTECT! [!_DISK_BLK!]
    if "%IS_WINPE%"=="1" if /i "!_DISK_BLK:~0,6!"=="Script" (
        echo [TIP] In WinPE, copy this script to X:\ and run from X:\ if you intend to wipe %~d0.
    )
    pause
    goto :OPT_DISKPART_MENU
)
if "!READ_ONLY!"=="0" if /i not "!_DISK_ST!"=="SAFE" (
    echo !L_ERR_DISK_PROTECT! [!_DISK_BLK!]
    pause
    goto :OPT_DISKPART_MENU
)

if "%IS_WINPE%"=="1" if /i "!PE_FW!"=="BIOS" (
    echo [WARNING] Current WinPE booted in Legacy BIOS mode, but you selected UEFI / GPT.
)

if "!IS_ADMIN!"=="1" (
    echo.
    echo --- Current Details and Partitions on Disk !DP_D! ---
    call :RUN_DP PARTS !DP_D!
    echo ----------------------------------------------------------------------------
    if "%IS_WINPE%"=="0" (
        echo !L_WARN_NOT_OSDISK! [Active OS: %SystemDrive%]
    )
)
echo.

set "EFI_LTR=S"
set "WIN_LTR=W"
call :ASK IN_EL "!L_P_EFILTR! [S]: "
call :CLEAN_INPUT IN_EL
if defined IN_EL set "EFI_LTR=!IN_EL!"
call :ASK IN_WL "!L_P_WINLTR! [W]: "
call :CLEAN_INPUT IN_WL
if defined IN_WL set "WIN_LTR=!IN_WL!"

call :NORM_LETTER EFI_LTR
call :NORM_LETTER WIN_LTR
if not defined EFI_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if not defined WIN_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!EFI_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!WIN_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)
if /i "!EFI_LTR!"=="!WIN_LTR!" (echo !L_ERR_SAME_LTR! & pause & goto :OPT_DISKPART_MENU)

call :IS_LETTER_USED !EFI_LTR! _USED_E
if "!_USED_E!"=="1" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_DISKPART_MENU)
    echo [READ-ONLY WARN] !EFI_LTR!: is currently in use on this PC [allowed for script].
)
call :IS_LETTER_USED !WIN_LTR! _USED_W
if "!_USED_W!"=="1" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_DISKPART_MENU)
    echo [READ-ONLY WARN] !WIN_LTR!: is currently in use on this PC [allowed for script].
)

echo.
echo --- [!L_PREV_HDR!] DiskPart Script for Disk !DP_D! ---
echo   diskpart^> select disk !DP_D!
echo   diskpart^> clean
echo   diskpart^> convert gpt
echo   diskpart^> create partition efi size=260
echo   diskpart^> format quick fs=fat32 label="System"
echo   diskpart^> assign letter=!EFI_LTR!
echo   diskpart^> create partition msr size=16
echo   diskpart^> create partition primary
echo   diskpart^> format quick fs=ntfs label="Windows"
echo   diskpart^> assign letter=!WIN_LTR!
echo   diskpart^> list volume
echo   diskpart^> exit
echo ----------------------------------------------------------------------------
if "!READ_ONLY!"=="1" (
    call :ASK DP_CONF "[READ-ONLY] Type APPLY to set virtual drives, or C to copy script [Enter cancels]: "
) else (
    call :ASK DP_CONF "Type CLEAN!DP_D! to run, or C to copy script [Enter cancels]: "
)
set "_DP_SUM=diskpart^> disk !DP_D! ; clean ; gpt ; efi(260M !EFI_LTR!:) ; win(!WIN_LTR!:)"

call :CONFIRM_EQ DP_CONF "C" _C_OK
if "!_C_OK!"=="1" (
    if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_DISKPART_MENU)
    (
        echo select disk !DP_D!
        echo clean
        echo convert gpt
        echo create partition efi size=260
        echo format quick fs=fat32 label="System"
        echo assign letter=!EFI_LTR!
        echo create partition msr size=16
        echo create partition primary
        echo format quick fs=ntfs label="Windows"
        echo assign letter=!WIN_LTR!
        echo list volume
        echo exit
    ) > "%DP_SCRIPT%"
    call :PUSH_CMD _DP_SUM RO
    call :COPY_FILE_CLIP "%DP_SCRIPT%" "DiskPart UEFI Script"
    del /f /q "%DP_SCRIPT%" >nul 2>&1
    echo   !CLIP_MSG!
    set "CLIP_MSG="
    pause
    goto :OPT_DISKPART_MENU
)
if "!READ_ONLY!"=="1" (
    call :CONFIRM_EQ DP_CONF "APPLY" _AP_OK
    if "!_AP_OK!"=="1" (
        call :ANNOUNCE_CMD _DP_SUM
        call :FINISH_CMD _DP_SUM RO
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!EFI_LTR!:"
        set "FW_MODE=UEFI"
        set "DO_BCD=Y"
        set "KEEP_DEF=N"
        set "WTG_MODE=N"
        set "BCD_STORE="
        echo [READ-ONLY OK] Virtual Target=!TARGET_DRV! Boot=!BOOT_DRV! [UEFI]
        pause
    )
    goto :OPT_DISKPART_MENU
)
call :CONFIRM_EQ DP_CONF "CLEAN!DP_D!" _CL_OK
if "!_CL_OK!"=="0" goto :OPT_DISKPART_MENU
if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_DISKPART_MENU)

(
    echo select disk !DP_D!
    echo clean
    echo convert gpt
    echo create partition efi size=260
    echo format quick fs=fat32 label="System"
    echo assign letter=!EFI_LTR!
    echo create partition msr size=16
    echo create partition primary
    echo format quick fs=ntfs label="Windows"
    echo assign letter=!WIN_LTR!
    echo list volume
    echo exit
) > "%DP_SCRIPT%"

call :ANNOUNCE_CMD _DP_SUM
echo.
"%DP_EXE%" /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
    if exist "!WIN_LTR!:\" if exist "!EFI_LTR!:\" (
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!EFI_LTR!:"
        set "FW_MODE=UEFI"
        set "DO_BCD=Y"
        set "KEEP_DEF=N"
        set "WTG_MODE=N"
        set "BCD_STORE="
        echo.
        echo [OK] Target=!TARGET_DRV! Boot=!BOOT_DRV! [UEFI]
    ) else (
        echo.
        echo [WARNING] DiskPart returned 0, but !EFI_LTR!: or !WIN_LTR!: did not mount. Check [3-1] and assign letters manually.
    )
) else (
    echo.
    echo [ERROR] DiskPart Code !DP_RC!
)
pause
goto :OPT_DISKPART_MENU

:DP_AUTO_MBR
cls
echo ============================================================================
echo  !L_WARN_WIPE!
echo ============================================================================
call :RUN_DP OVERVIEW
echo ----------------------------------------------------------------------------
call :ASK DP_D "!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_DISKPART_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)
call :NORM_NUM DP_D

call :CHECK_DISK_SAFE !DP_D! _DISK_BLK_ST _DISK_BLK
if /i "!_DISK_BLK_ST!"=="BLOCKED" (
    echo !L_ERR_DISK_PROTECT! [!_DISK_BLK!]
    if "%IS_WINPE%"=="1" if /i "!_DISK_BLK:~0,6!"=="Script" (
        echo [TIP] In WinPE, copy this script to X:\ and run from X:\ if you intend to wipe %~d0.
    )
    pause
    goto :OPT_DISKPART_MENU
)
if "!READ_ONLY!"=="0" if /i not "!_DISK_BLK_ST!"=="SAFE" (
    echo !L_ERR_DISK_PROTECT! [!_DISK_BLK!]
    pause
    goto :OPT_DISKPART_MENU
)

if "%IS_WINPE%"=="1" if /i "!PE_FW!"=="UEFI" (
    echo [WARNING] Current WinPE booted in UEFI mode, but you selected Legacy BIOS / MBR.
)

if "!IS_ADMIN!"=="1" (
    echo.
    echo --- Current Details and Partitions on Disk !DP_D! ---
    call :RUN_DP PARTS !DP_D!
    echo ----------------------------------------------------------------------------
    if "%IS_WINPE%"=="0" (
        echo !L_WARN_NOT_OSDISK! [Active OS: %SystemDrive%]
    )
    if defined PS_EXE (
        "!PS_EXE!" -NoProfile -Command "try { if ((Get-Disk -Number !DP_D! -ErrorAction Stop).Size -gt 2199023255552) { exit 2 } } catch {}" >nul 2>&1
        if errorlevel 2 echo [WARNING] Disk !DP_D! exceeds 2 TiB; MBR partitions cannot address space beyond 2 TiB. Use UEFI/GPT instead.
    )
)
echo.

set "WIN_LTR=W"
call :ASK IN_WL "!L_P_WINLTR! [W]: "
call :CLEAN_INPUT IN_WL
if defined IN_WL set "WIN_LTR=!IN_WL!"
call :NORM_LETTER WIN_LTR
if not defined WIN_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!WIN_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)
call :IS_LETTER_USED !WIN_LTR! _USED_W
if "!_USED_W!"=="1" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_DISKPART_MENU)
    echo [READ-ONLY WARN] !WIN_LTR!: is currently in use on this PC [allowed for script].
)

echo.
echo --- [!L_PREV_HDR!] DiskPart Script for Disk !DP_D! ---
echo   diskpart^> select disk !DP_D!
echo   diskpart^> clean
echo   diskpart^> convert mbr
echo   diskpart^> create partition primary
echo   diskpart^> format quick fs=ntfs label="Windows"
echo   diskpart^> active
echo   diskpart^> assign letter=!WIN_LTR!
echo   diskpart^> list volume
echo   diskpart^> exit
echo ----------------------------------------------------------------------------
if "!READ_ONLY!"=="1" (
    call :ASK DP_CONF "[READ-ONLY] Type APPLY to set virtual drive, or C to copy script [Enter cancels]: "
) else (
    call :ASK DP_CONF "Type CLEAN!DP_D! to run MBR wipe, or C to copy script [Enter cancels]: "
)
set "_DP_SUM=diskpart^> disk !DP_D! ; clean ; mbr ; primary active(!WIN_LTR!:)"

call :CONFIRM_EQ DP_CONF "C" _C_OK
if "!_C_OK!"=="1" (
    if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_DISKPART_MENU)
    (
        echo select disk !DP_D!
        echo clean
        echo convert mbr
        echo create partition primary
        echo format quick fs=ntfs label="Windows"
        echo active
        echo assign letter=!WIN_LTR!
        echo list volume
        echo exit
    ) > "%DP_SCRIPT%"
    call :PUSH_CMD _DP_SUM RO
    call :COPY_FILE_CLIP "%DP_SCRIPT%" "DiskPart MBR Script"
    del /f /q "%DP_SCRIPT%" >nul 2>&1
    echo   !CLIP_MSG!
    set "CLIP_MSG="
    pause
    goto :OPT_DISKPART_MENU
)
if "!READ_ONLY!"=="1" (
    call :CONFIRM_EQ DP_CONF "APPLY" _AP_OK
    if "!_AP_OK!"=="1" (
        call :ANNOUNCE_CMD _DP_SUM
        call :FINISH_CMD _DP_SUM RO
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!WIN_LTR!:"
        set "FW_MODE=BIOS"
        set "DO_BCD=Y"
        set "KEEP_DEF=N"
        set "WTG_MODE=N"
        set "BCD_STORE="
        echo [READ-ONLY OK] Virtual Target=!TARGET_DRV! Boot=!BOOT_DRV! [BIOS]
        pause
    )
    goto :OPT_DISKPART_MENU
)
call :CONFIRM_EQ DP_CONF "CLEAN!DP_D!" _CL_OK
if "!_CL_OK!"=="0" goto :OPT_DISKPART_MENU
if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_DISKPART_MENU)

(
    echo select disk !DP_D!
    echo clean
    echo convert mbr
    echo create partition primary
    echo format quick fs=ntfs label="Windows"
    echo active
    echo assign letter=!WIN_LTR!
    echo list volume
    echo exit
) > "%DP_SCRIPT%"

call :ANNOUNCE_CMD _DP_SUM
echo.
"%DP_EXE%" /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
    if exist "!WIN_LTR!:\" (
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!WIN_LTR!:"
        set "FW_MODE=BIOS"
        set "DO_BCD=Y"
        set "KEEP_DEF=N"
        set "WTG_MODE=N"
        set "BCD_STORE="
        echo.
        echo [OK] Target=!TARGET_DRV! Boot=!BOOT_DRV! [BIOS]
    ) else (
        echo.
        echo [WARNING] DiskPart returned 0, but !WIN_LTR!: did not mount. Check [3-1] and assign a letter manually.
    )
) else (
    echo.
    echo [ERROR] DiskPart Code !DP_RC!
)
pause
goto :OPT_DISKPART_MENU

:DP_FORMAT_VOL
cls
echo ============================================================================
echo  [3-4] !L_DP4!
echo ============================================================================
call :RUN_DP VOL
echo ----------------------------------------------------------------------------
call :ASK DP_V "!L_P_VOLNUM! "
call :CLEAN_INPUT DP_V
if not defined DP_V goto :OPT_DISKPART_MENU
call :IS_NUM DP_V _V_OK
if "!_V_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)
call :NORM_NUM DP_V

:: Programmatic protection against formatting OS, ESP/MSR/Recovery GPT GUIDs, WinPE X:, Image, Script, or Hidden volume
set "_FMT_DRV="
set "_FMT_WORD=FORMAT!DP_V!"
if "!IS_ADMIN!"=="1" (
    if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_DISKPART_MENU)
    call :GET_VOL_LETTER !DP_V! _FMT_DRV
    (
        echo select volume !DP_V!
        echo detail partition
        echo exit
    ) > "%DP_SCRIPT%"
    "%DP_EXE%" /s "%DP_SCRIPT%" > "%CLIP_TMP%" 2>&1
    set "_PART_KIND="
    "!FIND_EXE!" /i "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" < "%CLIP_TMP%" >nul 2>&1 && set "_PART_KIND=EFI System Partition [ESP]"
    "!FIND_EXE!" /i "e3c9e316-0b5c-4db8-817d-f92df00215ae" < "%CLIP_TMP%" >nul 2>&1 && set "_PART_KIND=Microsoft Reserved Partition [MSR]"
    "!FIND_EXE!" /i "de94bba4-06d1-4d40-a16a-bfd50179d6ac" < "%CLIP_TMP%" >nul 2>&1 && set "_PART_KIND=Windows Recovery Partition"
    del /f /q "%DP_SCRIPT%" "%CLIP_TMP%" >nul 2>&1
    if defined _PART_KIND (
        echo !L_ERR_FMT_PROTECT! [Volume !DP_V! = !_PART_KIND!]
        echo [INFO] NTFS formatting is blocked on ESP/MSR/Recovery partitions.
        pause
        goto :OPT_DISKPART_MENU
    )
    if "%IS_WINPE%"=="0" if not defined _FMT_DRV if defined PS_EXE (
        (
            echo select volume !DP_V!
            echo detail volume
            echo exit
        ) > "%DP_SCRIPT%"
        "%DP_EXE%" /s "%DP_SCRIPT%" > "%CLIP_TMP%" 2>nul
        set "_VOL_FAT=0"
        "!FIND_EXE!" /i "FAT32" < "%CLIP_TMP%" >nul 2>&1 && set "_VOL_FAT=1"
        set "_VOL_DISK="
        for /f "usebackq tokens=1,2,3" %%A in ("%CLIP_TMP%") do (
            if "%%A"=="*" (
                set "_VD_CAND=%%C"
                call :IS_NUM _VD_CAND _VD_OK
                if "!_VD_OK!"=="1" set "_VOL_DISK=%%C"
            )
        )
        del /f /q "%DP_SCRIPT%" "%CLIP_TMP%" >nul 2>&1
        if "!_VOL_FAT!"=="1" if defined _VOL_DISK (
            "!PS_EXE!" -NoProfile -Command "try { $d = Get-Disk -Number !_VOL_DISK! -ErrorAction Stop; if ($d.IsSystem -or $d.IsBoot) { exit 2 } } catch {}" >nul 2>&1
            if errorlevel 2 (
                echo !L_ERR_FMT_PROTECT! [Volume !DP_V! = Active System EFI Partition on Disk !_VOL_DISK!]
                pause
                goto :OPT_DISKPART_MENU
            )
        )
    )
    echo.
    call :RUN_DP VDETAIL !DP_V!
    echo ----------------------------------------------------------------------------
)
if defined _FMT_DRV (
    echo [DETECTED] Volume !DP_V! Drive Letter: !_FMT_DRV!
    if "%IS_WINPE%"=="0" if /i "!_FMT_DRV!"=="%SystemDrive%" (
        echo !L_ERR_FMT_PROTECT! [!_FMT_DRV! = Active OS]
        pause
        goto :OPT_DISKPART_MENU
    )
    if "%IS_WINPE%"=="1" if /i "!_FMT_DRV!"=="X:" (
        echo !L_ERR_FMT_PROTECT! [!_FMT_DRV! = WinPE RAM]
        pause
        goto :OPT_DISKPART_MENU
    )
    if defined IMG_PATH if /i "!_FMT_DRV!"=="!IMG_PATH:~0,2!" (
        echo !L_ERR_FMT_PROTECT! [!_FMT_DRV! = Source Image Drive]
        pause
        goto :OPT_DISKPART_MENU
    )
    if defined IMG_ISO_DRV if /i "!_FMT_DRV!"=="!IMG_ISO_DRV!" (
        echo !L_ERR_FMT_PROTECT! [!_FMT_DRV! = Mounted Source ISO Drive]
        pause
        goto :OPT_DISKPART_MENU
    )
    if not "%~d0"=="" if /i "!_FMT_DRV!"=="%~d0" (
        echo !L_ERR_FMT_PROTECT! [!_FMT_DRV! = Script Drive]
        if "%IS_WINPE%"=="1" echo [TIP] In WinPE, copy this script to X:\ and run from X:\ if you intend to format %~d0.
        pause
        goto :OPT_DISKPART_MENU
    )
    if defined DRV_DIR if /i "!_FMT_DRV!"=="!DRV_DIR:~0,2!" (
        echo !L_ERR_FMT_PROTECT! [!_FMT_DRV! = Auto-Inject Drivers Drive]
        pause
        goto :OPT_DISKPART_MENU
    )
    if defined OOBE_FIRSTLOGON if /i "!_FMT_DRV!"=="!OOBE_FIRSTLOGON:~0,2!" (
        echo !L_ERR_FMT_PROTECT! [!_FMT_DRV! = FirstLogon Script Drive]
        pause
        goto :OPT_DISKPART_MENU
    )
    if defined TEMP if /i "!_FMT_DRV!"=="!TEMP:~0,2!" (
        echo !L_ERR_FMT_PROTECT! [!_FMT_DRV! = TEMP Drive]
        pause
        goto :OPT_DISKPART_MENU
    )
    if "%HAS_BDE%"=="1" (
        "%BDE_EXE%" -status !_FMT_DRV! > "%CLIP_TMP%" 2>nul
        if not errorlevel 1 (
            set "_IS_BL=0"
            "!FIND_EXE!" /i "AES" < "%CLIP_TMP%" >nul 2>&1 && set "_IS_BL=1"
            "!FIND_EXE!" " 0.0%" < "%CLIP_TMP%" >nul 2>&1 || set "_IS_BL=1"
            if "!_IS_BL!"=="1" echo [WARNING] Volume !DP_V! [!_FMT_DRV!] appears BitLocker-encrypted/locked. Verify before formatting.
        )
        del /f /q "%CLIP_TMP%" >nul 2>&1
    )
    if defined BOOT_DRV if /i "!_FMT_DRV!"=="!BOOT_DRV!" (
        echo [WARNING] Volume !DP_V! [!_FMT_DRV!] is currently set as your Boot/EFI Drive.
    )
    if defined TARGET_DRV if /i "!_FMT_DRV!"=="!TARGET_DRV!" (
        echo [INFO] Volume !DP_V! [!_FMT_DRV!] matches your current Target Drive.
    )
) else if "!IS_ADMIN!"=="1" (
    echo [WARNING] Volume !DP_V! has NO drive letter [possibly Hidden System / OEM / RAW].
    set "_FMT_WORD=FORMAT-HIDDEN!DP_V!"
)
if "%IS_WINPE%"=="1" echo [WinPE TIP] Locked BitLocker partitions appear as unlabelled RAW; verify carefully.
if defined IMG_PATH echo [CHECK] Image Drive: !IMG_PATH:~0,2!
if "%IS_WINPE%"=="0" echo [CHECK] Active OS: %SystemDrive%
echo.

set "FMT_LBL=Windows"
call :ASK IN_LBL "Volume label [A-Z 0-9 _ -, NONE for blank, Enter=Windows]: "
call :CLEAN_INPUT IN_LBL
if /i "!IN_LBL!"=="NONE" (
    set "FMT_LBL="
) else if defined IN_LBL (
    call :IS_SAFE_LABEL IN_LBL _LBL_OK
    if "!_LBL_OK!"=="1" (
        set "FMT_LBL=!IN_LBL!"
    ) else (
        echo [ERROR] Invalid label characters [use A-Z, 0-9, _, -, space, max 32 chars].
        pause
        goto :OPT_DISKPART_MENU
    )
)

echo.
echo --- [!L_PREV_HDR!] DiskPart Script ---
echo   diskpart^> select volume !DP_V!
if defined FMT_LBL (
    echo   diskpart^> format quick fs=ntfs label="!FMT_LBL!"
) else (
    echo   diskpart^> format quick fs=ntfs
)
echo   diskpart^> exit
echo ----------------------------------------------------------------------------
call :ASK DP_CONF "Type !_FMT_WORD! to run, or C to copy script [Enter cancels]: "
set "_DP_SUM=diskpart^> select volume !DP_V! ; format quick fs=ntfs"
if defined FMT_LBL set "_DP_SUM=!_DP_SUM! label="!FMT_LBL!""

call :CONFIRM_EQ DP_CONF "C" _C_OK
if "!_C_OK!"=="1" (
    if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_DISKPART_MENU)
    (
        echo select volume !DP_V!
        if defined FMT_LBL (
            echo format quick fs=ntfs label="!FMT_LBL!"
        ) else (
            echo format quick fs=ntfs
        )
        echo exit
    ) > "%DP_SCRIPT%"
    call :PUSH_CMD _DP_SUM RO
    call :COPY_FILE_CLIP "%DP_SCRIPT%" "DiskPart Format Script"
    del /f /q "%DP_SCRIPT%" >nul 2>&1
    echo   !CLIP_MSG!
    set "CLIP_MSG="
    pause
    goto :OPT_DISKPART_MENU
)
call :CONFIRM_EQ DP_CONF "!_FMT_WORD!" _FM_OK
if "!_FM_OK!"=="0" goto :OPT_DISKPART_MENU
if "!READ_ONLY!"=="1" (
    call :ANNOUNCE_CMD _DP_SUM
    call :FINISH_CMD _DP_SUM RO
    pause
    goto :OPT_DISKPART_MENU
)
if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_DISKPART_MENU)

(
    echo select volume !DP_V!
    if defined FMT_LBL (
        echo format quick fs=ntfs label="!FMT_LBL!"
    ) else (
        echo format quick fs=ntfs
    )
    echo exit
) > "%DP_SCRIPT%"

call :ANNOUNCE_CMD _DP_SUM
"%DP_EXE%" /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!
pause
goto :OPT_DISKPART_MENU

:DP_ASSIGN_EFI
cls
echo ============================================================================
echo  [3-5] !L_DP5!
echo ============================================================================
call :RUN_DP DISK
echo ----------------------------------------------------------------------------
call :ASK DP_D "!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_DISKPART_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)
call :NORM_NUM DP_D

if "!IS_ADMIN!"=="1" (
    echo ----------------------------------------------------------------------------
    call :RUN_DP PARTS_ONLY !DP_D!
    echo ----------------------------------------------------------------------------
)
call :ASK DP_P "!L_P_PARTNUM! "
call :CLEAN_INPUT DP_P
if not defined DP_P goto :OPT_DISKPART_MENU
call :IS_NUM DP_P _P_OK
if "!_P_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)
call :NORM_NUM DP_P
if "!DP_P!"=="0" (
    echo [ERROR] Partition number must be 1 or greater.
    pause
    goto :OPT_DISKPART_MENU
)

set "EFI_LTR=S"
call :ASK IN_EL "!L_P_EFILTR! [S]: "
call :CLEAN_INPUT IN_EL
if defined IN_EL set "EFI_LTR=!IN_EL!"
call :NORM_LETTER EFI_LTR
if not defined EFI_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!EFI_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)
call :IS_LETTER_USED !EFI_LTR! _USED_E
if "!_USED_E!"=="1" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_DISKPART_MENU)
    echo [READ-ONLY WARN] !EFI_LTR!: is currently in use on this PC [allowed for script].
)

set "_DP_SUM=diskpart^> disk !DP_D! ; partition !DP_P! ; assign letter=!EFI_LTR!"
if "!READ_ONLY!"=="1" (
    call :ANNOUNCE_CMD _DP_SUM
    call :FINISH_CMD _DP_SUM RO
    pause
    goto :OPT_DISKPART_MENU
)
if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_DISKPART_MENU)

(
    echo select disk !DP_D!
    echo select partition !DP_P!
    echo assign letter=!EFI_LTR!
    echo exit
) > "%DP_SCRIPT%"

call :ANNOUNCE_CMD _DP_SUM
"%DP_EXE%" /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
    echo [OK] Assigned letter !EFI_LTR!: to Disk !DP_D! Partition !DP_P!.
    if "%IS_WINPE%"=="0" (
        echo [NOTE] On installed Windows, this drive letter persists across reboots. Use [3-6] to hide EFI when done.
    )
    set "SET_EB="
    call :ASK SET_EB "Also set !EFI_LTR!: as installation Boot Drive [UEFI]? [Y/N, default N]: "
    call :CLEAN_INPUT SET_EB
    if /i "!SET_EB!"=="Y" (
        set "BOOT_DRV=!EFI_LTR!:"
        set "FW_MODE=UEFI"
        set "DO_BCD=Y"
        if exist "!EFI_LTR!:\EFI\Microsoft\Boot\BCD" (
            set "BCD_STORE=!EFI_LTR!:\EFI\Microsoft\Boot\BCD"
            call :REFRESH_BCD_HOST_FLAG
        ) else (
            set "BCD_STORE="
            set "BCD_STORE_IS_HOST=0"
        )
        echo [OK] Installation Boot Drive updated to !EFI_LTR!: [UEFI].
    )
)
pause
goto :OPT_DISKPART_MENU

:DP_REMOVE_LTR
cls
echo ============================================================================
echo  [3-6] !L_DP6!
echo ============================================================================
call :RUN_DP VOL
echo ----------------------------------------------------------------------------
call :ASK RM_LTR "!L_P_DRV! "
call :CLEAN_INPUT RM_LTR
if not defined RM_LTR goto :OPT_DISKPART_MENU
call :NORM_LETTER RM_LTR
if not defined RM_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="0" if /i "!RM_LTR!:"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!RM_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)
if not "%~d0"=="" if /i "!RM_LTR!:"=="%~d0" (
    echo !L_ERR_FMT_PROTECT! [!RM_LTR!: = Script Drive]
    if "%IS_WINPE%"=="1" echo [TIP] In WinPE, copy this script to X:\ and run from X:\ first.
    pause
    goto :OPT_DISKPART_MENU
)

set "_DP_SUM=diskpart^> select volume !RM_LTR! ; remove letter=!RM_LTR!"
if "!READ_ONLY!"=="1" (
    call :ANNOUNCE_CMD _DP_SUM
    call :FINISH_CMD _DP_SUM RO
    pause
    goto :OPT_DISKPART_MENU
)
if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_DISKPART_MENU)

echo.
echo [WARNING] Removing drive letter !RM_LTR!: will hide the volume from File Explorer.
call :ASK RM_CONF "Type REMOVE!RM_LTR! to confirm [Enter cancels]: "
call :CONFIRM_EQ RM_CONF "REMOVE!RM_LTR!" _RM_OK
if "!_RM_OK!"=="0" goto :OPT_DISKPART_MENU

(
    echo select volume !RM_LTR!
    echo remove letter=!RM_LTR!
    echo exit
) > "%DP_SCRIPT%"

call :ANNOUNCE_CMD _DP_SUM
"%DP_EXE%" /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
    if /i "!BOOT_DRV!"=="!RM_LTR!:" set "BOOT_DRV=AUTO"
    if /i "!TARGET_DRV!"=="!RM_LTR!:" set "TARGET_DRV="
    if defined BCD_STORE if /i "!BCD_STORE:~0,2!"=="!RM_LTR!:" (
        set "BCD_STORE="
        set "BCD_STORE_IS_HOST=0"
    )
    if defined IMG_PATH if /i "!IMG_PATH:~0,2!"=="!RM_LTR!:" (
        set "IMG_PATH="
        set "IMG_SRC_NOTE="
        set "IMG_ISO_DRV="
        set "WIM_INDEX="
    )
    if defined DRV_DIR if /i "!DRV_DIR:~0,2!"=="!RM_LTR!:" (
        set "DRV_DIR="
        set "DRV_ISO_MNT="
    )
    if defined OOBE_FIRSTLOGON if /i "!OOBE_FIRSTLOGON:~0,2!"=="!RM_LTR!:" set "OOBE_FIRSTLOGON="
    echo [OK] Removed letter !RM_LTR!: and invalidated referencing paths.
)
pause
goto :OPT_DISKPART_MENU

:: ============================================================================
:: [4] Target Drive, Bootloader and Install Options [With 2-Line Live Preview]
:: ============================================================================
:OPT_TARGET_BOOT
call :BUILD_INSTALL_CMDS
cls
echo ============================================================================
echo  [4] !L_M4!
echo ============================================================================
call :RUN_DP VOL
echo ----------------------------------------------------------------------------
echo   Target [!TARGET_DRV!] ^| BCDBoot [!DO_BCD!] ^| Boot [!BOOT_DRV!] ^| FW [!FW_MODE!] ^| KeepDef [!KEEP_DEF!]
echo   Compact [!USE_COMPACT!] ^| Verify [!USE_VERIFY!] ^| AutoBL Off [!NO_BITLOCKER!] ^| OOBE [!SKIP_OOBE!] ^| RO [!READ_ONLY!]
echo ----------------------------------------------------------------------------
echo   [1] !L_TB1! [!TARGET_DRV!]
echo   [2] !L_TB2!
echo   [3] !L_TB3! [!USE_COMPACT!]
echo   [4] !L_TB4! [!USE_VERIFY!]
echo   [5] !L_TB5! [!NO_BITLOCKER!]
echo   [6] !L_TB6! [!SKIP_OOBE!]
echo   [7] !L_TB7! [!SHOW_CMD_DOCK!]
echo   [8] !L_TB8! [!READ_ONLY!]
echo   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]   [C: Copy Preview]
call :FMT_TRUNC PREV_APPLY _PA 63
echo    Apply: !_PA!
if defined PREV_BCD (
    call :FMT_TRUNC PREV_BCD _PB 63
    echo    Boot : !_PB!
) else (
    echo    Boot : [Disabled]
)
if defined CLIP_MSG (
    echo   !CLIP_MSG!
    set "CLIP_MSG="
)
echo ============================================================================
call :ASK TB_SEL "!L_P_OPT! "
call :CLEAN_INPUT TB_SEL

if "!TB_SEL!"=="1" goto :TB_SET_TARGET
if "!TB_SEL!"=="2" goto :TB_SET_BOOT
if "!TB_SEL!"=="3" (if "!USE_COMPACT!"=="N" (set "USE_COMPACT=Y") else (set "USE_COMPACT=N") & goto :OPT_TARGET_BOOT)
if "!TB_SEL!"=="4" (if "!USE_VERIFY!"=="N" (set "USE_VERIFY=Y") else (set "USE_VERIFY=N") & goto :OPT_TARGET_BOOT)
if "!TB_SEL!"=="5" (if "!NO_BITLOCKER!"=="Y" (set "NO_BITLOCKER=N") else (set "NO_BITLOCKER=Y") & goto :OPT_TARGET_BOOT)
if "!TB_SEL!"=="6" (if "!SKIP_OOBE!"=="Y" (set "SKIP_OOBE=N") else (set "SKIP_OOBE=Y") & goto :OPT_TARGET_BOOT)
if "!TB_SEL!"=="7" (if "!SHOW_CMD_DOCK!"=="Y" (set "SHOW_CMD_DOCK=N") else (set "SHOW_CMD_DOCK=Y") & goto :OPT_TARGET_BOOT)
if "!TB_SEL!"=="8" (
    if "!IS_ADMIN!"=="0" (
        set "CLIP_MSG=[INFO] Running without Admin; Read-Only mode is locked ON."
    ) else (
        if "!READ_ONLY!"=="0" (set "READ_ONLY=1") else (set "READ_ONLY=0")
    )
    goto :OPT_TARGET_BOOT
)
if /i "!TB_SEL!"=="C" (
    call :COPY_SINGLE_VAR PREV_APPLY "DISM Apply Preview"
    goto :OPT_TARGET_BOOT
)
if "!TB_SEL!"=="0" goto :MAIN_MENU
goto :OPT_TARGET_BOOT

:TB_SET_TARGET
echo.
call :ASK IN_TGT "!L_P_DRV! "
call :CLEAN_INPUT IN_TGT
if not defined IN_TGT goto :OPT_TARGET_BOOT
call :NORM_DRIVE IN_TGT
if not defined IN_TGT (echo !L_ERR_LTR! & pause & goto :OPT_TARGET_BOOT)
if "%IS_WINPE%"=="1" if /i "!IN_TGT!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_TARGET_BOOT)
if "%IS_WINPE%"=="0" if /i "!IN_TGT!"=="%SystemDrive%" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_SYSDRV! & pause & goto :OPT_TARGET_BOOT)
    echo [READ-ONLY WARN] !IN_TGT! is the running host OS drive [allowed for script generation only].
    pause
)
if not exist "!IN_TGT!\" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_NOTFOUND! !IN_TGT!\ & pause & goto :OPT_TARGET_BOOT)
    echo [READ-ONLY] !IN_TGT!\ does not exist locally; accepted for command generation.
    pause
)
if defined IMG_PATH if /i "!IN_TGT!"=="!IMG_PATH:~0,2!" (
    echo [WARNING] Target drive [!IN_TGT!] is the same drive as Source Image.
    pause
)
set "TARGET_DRV=!IN_TGT!"
goto :OPT_TARGET_BOOT

:TB_SET_BOOT
echo.
call :ASK IN_BCD "Run BCDBoot [Y/N, current !DO_BCD!]: "
call :CLEAN_INPUT IN_BCD
if /i "!IN_BCD!"=="Y" set "DO_BCD=Y"
if /i "!IN_BCD!"=="N" set "DO_BCD=N"
if /i not "!DO_BCD!"=="Y" goto :OPT_TARGET_BOOT

echo.
call :ASK IN_BOOT "Boot/EFI Drive [e.g. S or AUTO, current !BOOT_DRV!]: "
call :CLEAN_INPUT IN_BOOT
if defined IN_BOOT (
    if /i "!IN_BOOT!"=="AUTO" (
        set "BOOT_DRV=AUTO"
    ) else (
        call :NORM_DRIVE IN_BOOT
        if not defined IN_BOOT (echo !L_ERR_LTR! & pause & goto :OPT_TARGET_BOOT)
        if "%IS_WINPE%"=="1" if /i "!IN_BOOT!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_TARGET_BOOT)
        if "%IS_WINPE%"=="0" if /i "!IN_BOOT!"=="%SystemDrive%" (
            if "!READ_ONLY!"=="0" (echo !L_ERR_SYSDRV! & pause & goto :OPT_TARGET_BOOT)
        )
        if not "%~d0"=="" if /i "!IN_BOOT!"=="%~d0" (
            if "!READ_ONLY!"=="0" (echo !L_ERR_FMT_PROTECT! [!IN_BOOT! = Script Drive] & pause & goto :OPT_TARGET_BOOT)
        )
        if defined IMG_PATH if /i "!IN_BOOT!"=="!IMG_PATH:~0,2!" (
            if "!READ_ONLY!"=="0" (echo !L_ERR_FMT_PROTECT! [!IN_BOOT! = Source Image Drive] & pause & goto :OPT_TARGET_BOOT)
        )
        if not exist "!IN_BOOT!\" (
            if "!READ_ONLY!"=="0" (echo !L_ERR_NOTFOUND! !IN_BOOT!\ & pause & goto :OPT_TARGET_BOOT)
            echo [READ-ONLY] !IN_BOOT!\ does not exist locally; accepted for command generation.
            pause
        )
        set "BOOT_DRV=!IN_BOOT!"
    )
)
if /i not "!BOOT_DRV!"=="AUTO" (
    echo.
    call :ASK IN_FW "Firmware [1=ALL, 2=UEFI, 3=BIOS, current !FW_MODE!]: "
    call :CLEAN_INPUT IN_FW
    if "!IN_FW!"=="1" set "FW_MODE=ALL"
    if "!IN_FW!"=="2" set "FW_MODE=UEFI"
    if "!IN_FW!"=="3" set "FW_MODE=BIOS"
)
echo.
call :ASK IN_KD "Keep existing default boot order /d [Y/N, current !KEEP_DEF!]: "
call :CLEAN_INPUT IN_KD
if /i "!IN_KD!"=="Y" (
    set "KEEP_DEF=Y"
    set "KEEP_DEF_BAK="
)
if /i "!IN_KD!"=="N" (
    set "KEEP_DEF=N"
    set "KEEP_DEF_BAK="
)
goto :OPT_TARGET_BOOT

:: ============================================================================
:: [5] DISM Driver Export and Inject Tools [With Live Preview]
:: ============================================================================
:OPT_DRIVER_MENU
call :BUILD_INSTALL_CMDS
cls
echo ============================================================================
echo  [5] !L_M5!
echo ============================================================================
echo   !L_S_DRV! : !DRV_DIR!  ^|  /ForceUnsigned: [!DRV_UNSIGNED!]
echo   !L_NOTE_26H2_DRV!
if "!SEVENZ_PORTABLE!"=="1" echo   [7-Zip] Portable binary in script folder: "!SEVENZ!"
echo ----------------------------------------------------------------------------
echo   [1] !L_DR1!
echo   [2] !L_DR2!
echo   [3] !L_DR3!
echo   [4] !L_DR4!
echo   [5] !L_DR5!
echo   [6] !L_DR6!
echo   [7] !L_DR7! [!DRV_UNSIGNED!]
echo   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]   [C: Copy Preview]
if defined PREV_DRV (
    call :FMT_TRUNC PREV_DRV _PD 63
    echo    Drv  : !_PD!
) else (
    echo    Drv  : [None - set folder in Option 6 to auto-inject on install]
)
if defined CLIP_MSG (
    echo   !CLIP_MSG!
    set "CLIP_MSG="
)
echo ============================================================================
call :ASK DRV_SEL "!L_P_OPT! "
call :CLEAN_INPUT DRV_SEL

if "!DRV_SEL!"=="1" goto :DRV_EXPORT_ONLINE
if "!DRV_SEL!"=="2" goto :DRV_EXPORT_OFFLINE
if "!DRV_SEL!"=="3" goto :DRV_EXPORT_IMAGE
if "!DRV_SEL!"=="4" goto :DRV_INJECT_NOW
if "!DRV_SEL!"=="5" goto :DRV_LIST_INSTALLED
if "!DRV_SEL!"=="6" goto :DRV_SET_AUTODIR
if "!DRV_SEL!"=="7" (if "!DRV_UNSIGNED!"=="N" (set "DRV_UNSIGNED=Y") else (set "DRV_UNSIGNED=N") & goto :OPT_DRIVER_MENU)
if /i "!DRV_SEL!"=="C" (
    call :COPY_SINGLE_VAR PREV_DRV "DISM Add-Driver Preview"
    goto :OPT_DRIVER_MENU
)
if "!DRV_SEL!"=="0" goto :MAIN_MENU
goto :OPT_DRIVER_MENU

:DRV_EXPORT_ONLINE
cls
echo ============================================================================
echo  [5-1] !L_DR1!
echo ============================================================================
if "%IS_WINPE%"=="1" (
    echo [INFO] Not available in WinPE. Use [2] Offline Windows Drive instead.
    pause
    goto :OPT_DRIVER_MENU
)
set "DEF_DRV_OUT=!WORK_BASE!\ExportedDrivers"
if "!READ_ONLY!"=="1" set "DEF_DRV_OUT=D:\ExportedDrivers"
call :ASK DRV_OUT "!L_P_OUT_DIR! [!DEF_DRV_OUT!]: "
call :CLEAN_INPUT DRV_OUT
if not defined DRV_OUT set "DRV_OUT=!DEF_DRV_OUT!"
call :IS_SAFE_PATH DRV_OUT _PO_OK
if "!_PO_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_DRIVER_MENU)
call :STRIP_TRAIL_BS DRV_OUT
if "!DRV_OUT:~2!"=="" set "DRV_OUT=!DRV_OUT!\."
if "!DRV_OUT:~2!"=="\" set "DRV_OUT=!DRV_OUT!."

set "_RUN_CMD="!DISM_EXE!" /Online /Export-Driver /Destination:"!DRV_OUT!""
set "_DISP_CMD=dism /Online /Export-Driver /Destination:"!DRV_OUT!""
if "!READ_ONLY!"=="1" (
    call :EXEC_VAR _RUN_CMD _DISP_CMD
    pause
    goto :OPT_DRIVER_MENU
)
if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
if not exist "!DRV_OUT!\" (echo [ERROR] mkdir failed & pause & goto :OPT_DRIVER_MENU)

call :EXEC_VAR _RUN_CMD _DISP_CMD
if "!_EXEC_RC!"=="0" (
    echo [OK] !DRV_OUT!
    call :PROMPT_USE_DRV_DIR "!DRV_OUT!"
) else (
    echo [ERROR] DISM failed [Code: !_EXEC_RC!].
    pause
)
goto :OPT_DRIVER_MENU

:DRV_EXPORT_OFFLINE
cls
echo ============================================================================
echo  [5-2] !L_DR2!
echo ============================================================================
call :RUN_DP VOL
echo ----------------------------------------------------------------------------
call :ASK SRC_OS "!L_P_WIN_DRV! "
call :CLEAN_INPUT SRC_OS
if not defined SRC_OS goto :OPT_DRIVER_MENU
call :NORM_DRIVE SRC_OS
if not defined SRC_OS (echo !L_ERR_LTR! & pause & goto :OPT_DRIVER_MENU)
if "%IS_WINPE%"=="1" if /i "!SRC_OS!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_DRIVER_MENU)
if "!READ_ONLY!"=="0" if not exist "!SRC_OS!\Windows\System32" (echo !L_ERR_NOWIN! & pause & goto :OPT_DRIVER_MENU)

set "_IS_LIVE=0"
if "%IS_WINPE%"=="0" if /i "!SRC_OS!"=="%SystemDrive%" set "_IS_LIVE=1"
if "!_IS_LIVE!"=="0" (
    call :CHECK_OFFLINE_HIBER "!SRC_OS!" _HB_OK
    if "!_HB_OK!"=="0" goto :OPT_DRIVER_MENU
)

set "DEF_DRV_OUT=!SRC_OS!\ExportedDrivers"
if "%IS_WINPE%"=="1" if /i not "!WORK_BASE:~0,2!"=="X:" set "DEF_DRV_OUT=!WORK_BASE!\ExportedDrivers"
call :ASK DRV_OUT "!L_P_OUT_DIR! [!DEF_DRV_OUT!]: "
call :CLEAN_INPUT DRV_OUT
if not defined DRV_OUT set "DRV_OUT=!DEF_DRV_OUT!"
call :IS_SAFE_PATH DRV_OUT _PO_OK
if "!_PO_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_DRIVER_MENU)
call :STRIP_TRAIL_BS DRV_OUT
if "!DRV_OUT:~2!"=="" set "DRV_OUT=!DRV_OUT!\."
if "!DRV_OUT:~2!"=="\" set "DRV_OUT=!DRV_OUT!."

if "!_IS_LIVE!"=="1" (
    set "_RUN_CMD="!DISM_EXE!" /Online /Export-Driver /Destination:"!DRV_OUT!""
    set "_DISP_CMD=dism /Online /Export-Driver /Destination:"!DRV_OUT!""
) else (
    set "_RUN_CMD="!DISM_EXE!" /Image:!SRC_OS!\ /Export-Driver /Destination:"!DRV_OUT!""
    set "_DISP_CMD=dism /Image:!SRC_OS!\ /Export-Driver /Destination:"!DRV_OUT!""
)
if "!READ_ONLY!"=="1" (
    call :EXEC_VAR _RUN_CMD _DISP_CMD
    pause
    goto :OPT_DRIVER_MENU
)
if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
if not exist "!DRV_OUT!\" (echo [ERROR] mkdir failed & pause & goto :OPT_DRIVER_MENU)

call :EXEC_VAR _RUN_CMD _DISP_CMD
if "!_EXEC_RC!"=="0" (
    echo [OK] !DRV_OUT!
    call :PROMPT_USE_DRV_DIR "!DRV_OUT!"
) else (
    echo [ERROR] Code !_EXEC_RC!
    pause
)
goto :OPT_DRIVER_MENU

:DRV_EXPORT_IMAGE
cls
echo ============================================================================
echo  [5-3] !L_DR3!
echo ============================================================================
if defined IMG_PATH echo Current: "!IMG_PATH!"
call :ASK DRV_SRC_IN "!L_P_PATH! [Enter=Current]: "
call :CLEAN_INPUT DRV_SRC_IN
if not defined DRV_SRC_IN (
    if defined IMG_PATH (set "DRV_SRC_IN=!IMG_PATH!") else (goto :OPT_DRIVER_MENU)
)
call :IS_SAFE_PATH DRV_SRC_IN _PS_OK
if "!_PS_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_DRIVER_MENU)
if not exist "!DRV_SRC_IN!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)

set "DRV_EXT="
for %%F in ("!DRV_SRC_IN!") do set "DRV_EXT=%%~xF"
set "DRV_IMG=!DRV_SRC_IN!"
set "CLEAN_ISO_DIR="
set "ISO_MNT="

if /i "!DRV_EXT!"==".iso" (
    call :FIND_7Z
    if "!READ_ONLY!"=="1" (
        echo [READ-ONLY] ISO mounting/extraction is disabled in Read-Only mode.
        echo             Mount the ISO manually or extract install.wim, then select .wim/.esd/.swm here.
        pause
        goto :OPT_DRIVER_MENU
    )
    if "%IS_WINPE%"=="0" (
        call :MOUNT_ISO_WIN "!DRV_SRC_IN!" ISO_MNT
        if not defined ISO_MNT (pause & goto :OPT_DRIVER_MENU)
        set "DRV_IMG="
        if exist "!ISO_MNT!\sources\" call :PICK_IMG_IN_FOLDER "!ISO_MNT!\sources" DRV_IMG
        if not defined DRV_IMG (
            dir /s /b "!ISO_MNT!\*.inf" >nul 2>&1
            if not errorlevel 1 (
                echo.
                echo [INFO] Detected a Driver ISO [contains .inf files directly on !ISO_MNT!].
                echo   [1] Copy all driver files from !ISO_MNT!\ to a local folder [Recommended]
                echo   [2] Use mounted !ISO_MNT!\ directly for this session [Do NOT eject ISO]
                echo   [0] Cancel
                call :ASK DI_ACT "Select [1/2/0]: "
                call :CLEAN_INPUT DI_ACT
                if "!DI_ACT!"=="2" (
                    set "DRV_DIR=!ISO_MNT!\."
                    set "DRV_ISO_MNT=!ISO_MNT!"
                    echo [OK] Auto-Inject Drivers Folder set to: !DRV_DIR!
                    echo [WARNING] Virtual ISO mount !ISO_MNT! is temporary for this session; do NOT eject ISO before install finishes.
                    pause
                    goto :OPT_DRIVER_MENU
                )
                if "!DI_ACT!"=="1" (
                    set "DEF_DRV_OUT=!WORK_BASE!\ExportedDrivers"
                    call :ASK DRV_OUT "!L_P_OUT_DIR! [!DEF_DRV_OUT!]: "
                    call :CLEAN_INPUT DRV_OUT
                    if not defined DRV_OUT set "DRV_OUT=!DEF_DRV_OUT!"
                    call :IS_SAFE_PATH DRV_OUT _PO_OK
                    if "!_PO_OK!"=="0" (echo !L_ERR_PATH! & call :UNMOUNT_ISO ISO_MNT & pause & goto :OPT_DRIVER_MENU)
                    call :STRIP_TRAIL_BS DRV_OUT
                    if "!DRV_OUT:~2!"=="" set "DRV_OUT=!DRV_OUT!\."
                    if "!DRV_OUT:~2!"=="\" set "DRV_OUT=!DRV_OUT!."
                    if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
                    if not exist "!DRV_OUT!\" (echo [ERROR] mkdir failed & call :UNMOUNT_ISO ISO_MNT & pause & goto :OPT_DRIVER_MENU)
                    set "_RUN_CMD="!XCOPY_EXE!" "!ISO_MNT!\*.*" "!DRV_OUT!\" /E /I /H /Y"
                    call :ANNOUNCE_CMD _RUN_CMD
                    "!XCOPY_EXE!" "!ISO_MNT!\*.*" "!DRV_OUT!\" /E /I /H /Y >nul
                    set "_XC_RC=!ERRORLEVEL!"
                    call :FINISH_CMD _RUN_CMD !_XC_RC!
                    call :UNMOUNT_ISO ISO_MNT
                    if "!_XC_RC!"=="0" (
                        echo [OK] Copied Driver ISO contents to: "!DRV_OUT!"
                        call :PROMPT_USE_DRV_DIR "!DRV_OUT!"
                    ) else (
                        echo [ERROR] Failed to copy files from !ISO_MNT!\ [Code: !_XC_RC!].
                        pause
                    )
                    goto :OPT_DRIVER_MENU
                )
                call :UNMOUNT_ISO ISO_MNT
                goto :OPT_DRIVER_MENU
            )
            echo [ERROR] Neither \sources\install.* nor .inf drivers found on !ISO_MNT!\.
            call :UNMOUNT_ISO ISO_MNT
            pause
            goto :OPT_DRIVER_MENU
        )
    ) else (
        if not defined SEVENZ (
            call :ASK IN_7Z "7z.exe path: "
            call :CLEAN_INPUT IN_7Z
            if not defined IN_7Z goto :OPT_DRIVER_MENU
            call :IS_SAFE_PATH IN_7Z _P7_OK
            if "!_P7_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_DRIVER_MENU)
            for %%F in ("!IN_7Z!") do if /i not "%%~xF"==".exe" (echo [ERROR] Must be a .exe file. & pause & goto :OPT_DRIVER_MENU)
            if not exist "!IN_7Z!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)
            set "SEVENZ=!IN_7Z!"
            set "SEVENZ_PORTABLE=1"
        )
        call :CONFIRM_PORTABLE_7Z _P7_GO
        if "!_P7_GO!"=="0" goto :OPT_DRIVER_MENU
        echo   [1] Windows Setup ISO [sources\install.*]
        echo   [2] Windows Setup ISO [sources\boot.wim]
        echo   [3] Direct Driver ISO [extract all contents to destination folder]
        call :ASK ISO_T "Select [1/2/3, default 1]: "
        call :CLEAN_INPUT ISO_T
        if "!ISO_T!"=="3" (
            call :RUN_DP VOL
            call :ASK DRV_OUT "!L_P_OUT_DIR! [e.g. D:\ExportedDrivers, NOT X:]: "
            call :CLEAN_INPUT DRV_OUT
            if not defined DRV_OUT goto :OPT_DRIVER_MENU
            call :IS_SAFE_PATH DRV_OUT _PO_OK
            if "!_PO_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_DRIVER_MENU)
            call :STRIP_TRAIL_BS DRV_OUT
            if /i "!DRV_OUT:~0,2!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_DRIVER_MENU)
            if "!DRV_OUT:~2!"=="" set "DRV_OUT=!DRV_OUT!\"
            if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
            if not exist "!DRV_OUT!\" (echo [ERROR] mkdir failed & pause & goto :OPT_DRIVER_MENU)
            if "!DRV_OUT:~-1!"=="\" (
                set "SZ_OUT=-o!DRV_OUT!"
                set "DRV_OUT=!DRV_OUT!."
            ) else (
                set "SZ_OUT=-o"!DRV_OUT!""
            )
            set "_RUN_CMD="!SEVENZ!" x "!DRV_SRC_IN!" !SZ_OUT! -y"
            call :EXEC_VAR _RUN_CMD
            if "!_EXEC_RC!"=="0" (
                echo [OK] Extracted Driver ISO to: "!DRV_OUT!"
                call :PROMPT_USE_DRV_DIR "!DRV_OUT!"
            ) else (
                echo [ERROR] 7-Zip extraction failed [Code: !_EXEC_RC!].
                echo [WinPE TIP] Ensure 64-bit 7z.exe + 7z.dll are used [WinPE has no 32-bit WoW64].
                pause
            )
            goto :OPT_DRIVER_MENU
        )
        call :RUN_DP VOL
        call :ASK TMP_I_DRV "Temp NTFS drive [NOT X:, e.g. D]: "
        call :CLEAN_INPUT TMP_I_DRV
        call :NORM_DRIVE TMP_I_DRV
        if not defined TMP_I_DRV goto :OPT_DRIVER_MENU
        if /i "!TMP_I_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_DRIVER_MENU)
        set "CLEAN_ISO_DIR=!TMP_I_DRV!\DismIsoTmp_!SESSION_ID!"
        mkdir "!CLEAN_ISO_DIR!" >nul 2>&1
        if "!ISO_T!"=="2" (
            set "_RUN_CMD="!SEVENZ!" e "!DRV_SRC_IN!" sources\boot.wim -o"!CLEAN_ISO_DIR!" -y"
        ) else (
            set "_RUN_CMD="!SEVENZ!" e "!DRV_SRC_IN!" sources\install*.wim sources\install*.esd sources\install*.swm -o"!CLEAN_ISO_DIR!" -y"
        )
        call :EXEC_VAR _RUN_CMD
        if not "!_EXEC_RC!"=="0" (
            echo [WinPE TIP] Ensure 64-bit 7z.exe + 7z.dll are used [WinPE has no 32-bit WoW64].
            rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
            pause
            goto :OPT_DRIVER_MENU
        )
        call :PICK_IMG_IN_FOLDER "!CLEAN_ISO_DIR!" DRV_IMG
        if not defined DRV_IMG (
            echo !L_ERR_NOTFOUND!
            rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
            pause
            goto :OPT_DRIVER_MENU
        )
    )
)

for %%F in ("!DRV_IMG!") do set "DRV_IMG_EXT=%%~xF"
if /i not "!DRV_IMG_EXT!"==".wim" if /i not "!DRV_IMG_EXT!"==".esd" if /i not "!DRV_IMG_EXT!"==".swm" (
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    echo [ERROR] Use .iso, .wim, .esd or .swm
    pause
    goto :OPT_DRIVER_MENU
)

set "_VALID_D_IDXS="
set "_RUN_CMD="!DISM_EXE!" /English /Get-WimInfo /WimFile:"!DRV_IMG!""
set "_DISP_CMD=dism /Get-WimInfo /WimFile:"!DRV_IMG!""
if "!IS_ADMIN!"=="0" (
    call :EXEC_VAR _RUN_CMD _DISP_CMD
) else (
    echo [CMD] !_DISP_CMD!
    if "!READ_ONLY!"=="0" >>"%LOG_FILE%" echo [%DATE% %TIME%] CMD: !_DISP_CMD!
    "!DISM_EXE!" /English /Get-WimInfo /WimFile:"!DRV_IMG!" > "%APPX_TMP%" 2>&1
    set "_EXEC_RC=!ERRORLEVEL!"
    if "!READ_ONLY!"=="0" >>"%LOG_FILE%" echo [%DATE% %TIME%] RC=!_EXEC_RC!
    call :PUSH_CMD _DISP_CMD !_EXEC_RC!
    if exist "%APPX_TMP%" type "%APPX_TMP%"
    if "!_EXEC_RC!"=="0" (
        set "_VALID_D_IDXS= "
        for /f "usebackq tokens=1,2 delims=:" %%A in ("%APPX_TMP%") do (
            set "_IK=%%A"
            set "_IK=!_IK: =!"
            if /i "!_IK!"=="Index" (
                set "_IV=%%B"
                set "_IV=!_IV: =!"
                call :IS_NUM _IV _IV_OK
                if "!_IV_OK!"=="1" (
                    call :NORM_NUM _IV
                    set "_VALID_D_IDXS=!_VALID_D_IDXS!!_IV! "
                )
            )
        )
    )
    del /f /q "%APPX_TMP%" >nul 2>&1
    if not "!_EXEC_RC!"=="0" (
        if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
        if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
        pause
        goto :OPT_DRIVER_MENU
    )
)

call :ASK DRV_IDX "!L_P_INDEX! "
call :CLEAN_INPUT DRV_IDX
if not defined DRV_IDX (
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    goto :OPT_DRIVER_MENU
)
call :IS_NUM DRV_IDX _DI_OK
if "!_DI_OK!"=="0" (
    echo !L_ERR_NUM!
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    pause
    goto :OPT_DRIVER_MENU
)
call :NORM_NUM DRV_IDX
if "!DRV_IDX!"=="0" (
    echo [ERROR] Edition Index must be 1 or greater.
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    pause
    goto :OPT_DRIVER_MENU
)
if defined _VALID_D_IDXS (
    for %%V in ("!DRV_IDX!") do (
        if "!_VALID_D_IDXS: %%~V =!"=="!_VALID_D_IDXS!" (
            echo [ERROR] Index !DRV_IDX! does not exist in this image [available:!_VALID_D_IDXS!].
            if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
            if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
            pause
            goto :OPT_DRIVER_MENU
        )
    )
)

call :RUN_DP VOL
call :ASK WORK_DRV "Temp NTFS drive for DISM Mount [NOT FAT32/X:, e.g. D]: "
call :CLEAN_INPUT WORK_DRV
call :NORM_DRIVE WORK_DRV
if not defined WORK_DRV (
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    goto :OPT_DRIVER_MENU
)
if "!READ_ONLY!"=="0" if not exist "!WORK_DRV!\" (
    echo !L_ERR_NOTFOUND! !WORK_DRV!\
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    pause
    goto :OPT_DRIVER_MENU
)
if "%IS_WINPE%"=="1" if /i "!WORK_DRV!"=="X:" (
    echo !L_ERR_XDRV!
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    pause
    goto :OPT_DRIVER_MENU
)
if "!READ_ONLY!"=="0" (
    call :GET_VOL_FS !WORK_DRV! _WORK_FS
    if /i not "!_WORK_FS!"=="NTFS" (
        if /i "!_WORK_FS!"=="UNKNOWN" (
            echo [WARNING] Could not verify filesystem of !WORK_DRV! [Detected: !_WORK_FS!]; DISM mount requires NTFS.
            call :ASK _FORCE_FS "Type FORCE-NTFS only if !WORK_DRV! is really NTFS [Enter cancels]: "
            call :CONFIRM_EQ _FORCE_FS "FORCE-NTFS" _FORCE_OK
            if "!_FORCE_OK!"=="0" (
                if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
                if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
                goto :OPT_DRIVER_MENU
            )
        ) else (
            echo [BLOCKED] DISM mount temp drive must be NTFS: !WORK_DRV! [Detected: !_WORK_FS!]
            if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
            if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
            pause
            goto :OPT_DRIVER_MENU
        )
    )
)

set "DEF_DRV_OUT=!WORK_DRV!\ExportedDrivers"
call :ASK DRV_OUT "!L_P_OUT_DIR! [!DEF_DRV_OUT!]: "
call :CLEAN_INPUT DRV_OUT
if not defined DRV_OUT set "DRV_OUT=!DEF_DRV_OUT!"
call :IS_SAFE_PATH DRV_OUT _PO_OK
if "!_PO_OK!"=="0" (
    echo !L_ERR_PATH!
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    pause
    goto :OPT_DRIVER_MENU
)
call :STRIP_TRAIL_BS DRV_OUT
if "!DRV_OUT:~2!"=="" set "DRV_OUT=!DRV_OUT!\."
if "!DRV_OUT:~2!"=="\" set "DRV_OUT=!DRV_OUT!."

set "WORK_DIR=!WORK_DRV!\DismDrvWork_!SESSION_ID!"
set "MNT_DIR=!WORK_DIR!\Mount"

:: Prevent output folder overlapping temporary mount/work directory
set "_OUT_CHK=!DRV_OUT!\."
for %%F in ("!_OUT_CHK!") do set "_OUT_ABS=%%~fF\"
set "_WRK_ABS=!WORK_DIR!\"
>"%CLIP_TMP%" echo !_OUT_ABS!
"!FIND_EXE!" /i "!_WRK_ABS!" < "%CLIP_TMP%" >nul 2>&1
if not errorlevel 1 (
    del /f /q "%CLIP_TMP%" >nul 2>&1
    echo [ERROR] Output folder cannot be inside temporary work folder [!WORK_DIR!].
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    pause
    goto :OPT_DRIVER_MENU
)
del /f /q "%CLIP_TMP%" >nul 2>&1

if "!READ_ONLY!"=="1" (
    set "_RO_WIM=!DRV_IMG!"
    set "_RO_IDX=!DRV_IDX!"
    if /i "!DRV_IMG_EXT!"==".esd" (
        set "_RUN_CMD=dism /Export-Image /SourceImageFile:"!DRV_IMG!" /SourceIndex:!DRV_IDX! /DestinationImageFile:"!WORK_DIR!\temp_index.wim" /Compress:fast"
        call :EXEC_VAR _RUN_CMD
        set "_RO_WIM=!WORK_DIR!\temp_index.wim"
        set "_RO_IDX=1"
    ) else if /i "!DRV_IMG_EXT!"==".swm" (
        for %%F in ("!DRV_IMG!") do set "_SWM_B=%%~dpnF"
        set "_RUN_CMD=dism /Export-Image /SourceImageFile:"!DRV_IMG!" /SWMFile:"!_SWM_B!*.swm" /SourceIndex:!DRV_IDX! /DestinationImageFile:"!WORK_DIR!\temp_index.wim" /Compress:fast"
        call :EXEC_VAR _RUN_CMD
        set "_RO_WIM=!WORK_DIR!\temp_index.wim"
        set "_RO_IDX=1"
    )
    set "_RUN_CMD=dism /Mount-Wim /WimFile:"!_RO_WIM!" /Index:!_RO_IDX! /MountDir:"!MNT_DIR!" /ReadOnly"
    call :EXEC_VAR _RUN_CMD
    set "_RUN_CMD=dism /Image:"!MNT_DIR!" /Export-Driver /Destination:"!DRV_OUT!""
    call :EXEC_VAR _RUN_CMD
    set "_RUN_CMD=dism /Unmount-Wim /MountDir:"!MNT_DIR!" /Discard"
    call :EXEC_VAR _RUN_CMD
    pause
    goto :OPT_DRIVER_MENU
)

if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
if not exist "!DRV_OUT!\" (
    echo [ERROR] Cannot create output folder: "!DRV_OUT!"
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    pause
    goto :OPT_DRIVER_MENU
)
dir /s /b "!DRV_OUT!\*.inf" >nul 2>&1
if not errorlevel 1 (
    echo [WARNING] Output folder [!DRV_OUT!] already contains existing .inf driver files.
)

set "TMP_WIM="
set "MNT_WIM=!DRV_IMG!"
set "MNT_IDX=!DRV_IDX!"
mkdir "!WORK_DIR!" >nul 2>&1
if exist "!MNT_DIR!\" (
    rd "!MNT_DIR!" >nul 2>&1
)
if exist "!MNT_DIR!\" (
    echo [INFO] Cleaning up stale DISM mountpoint at "!MNT_DIR!" ...
    "!DISM_EXE!" /Unmount-Wim /MountDir:"!MNT_DIR!" /Discard >nul 2>&1
    if errorlevel 1 (
        echo [ERROR] Stale mountpoint at "!MNT_DIR!" could not be unmounted. Clean manually before retrying.
        if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
        if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
        pause
        goto :OPT_DRIVER_MENU
    )
    rd /s /q "!MNT_DIR!" >nul 2>&1
)
mkdir "!MNT_DIR!" >nul 2>&1

:: Use NTFS work drive scratch space in WinPE to prevent X: RAMDisk overflow
set "_MNT_SCR="
set "_MNT_SCR_DIR="
if "%IS_WINPE%"=="1" (
    set "_MNT_SCR_DIR=!WORK_DIR!\Scratch"
    mkdir "!_MNT_SCR_DIR!" >nul 2>&1
    if exist "!_MNT_SCR_DIR!\" set "_MNT_SCR=/ScratchDir:"!_MNT_SCR_DIR!""
)

if /i "!DRV_IMG_EXT!"==".esd" goto :DRV_CONV_TEMP_WIM
if /i "!DRV_IMG_EXT!"==".swm" goto :DRV_CONV_TEMP_WIM
goto :DRV_DO_MOUNT

:DRV_CONV_TEMP_WIM
set "TMP_WIM=!WORK_DIR!\temp_index.wim"
if exist "!TMP_WIM!" del /f /q "!TMP_WIM!" >nul 2>&1
set "DRV_SWM="
if /i "!DRV_IMG_EXT!"==".swm" (
    for %%F in ("!DRV_IMG!") do set "_SWM_B=%%~dpnF"
    set "DRV_SWM=/SWMFile:"!_SWM_B!*.swm""
)
set "_RUN_CMD="!DISM_EXE!" /Export-Image /SourceImageFile:"!DRV_IMG!""
set "_DISP_CMD=dism /Export-Image /SourceImageFile:"!DRV_IMG!""
if defined DRV_SWM (
    set "_RUN_CMD=!_RUN_CMD! !DRV_SWM!"
    set "_DISP_CMD=!_DISP_CMD! !DRV_SWM!"
)
set "_RUN_CMD=!_RUN_CMD! /SourceIndex:!DRV_IDX! /DestinationImageFile:"!TMP_WIM!" /Compress:fast"
set "_DISP_CMD=!_DISP_CMD! /SourceIndex:!DRV_IDX! /DestinationImageFile:"!TMP_WIM!" /Compress:fast"
if defined _MNT_SCR set "_RUN_CMD=!_RUN_CMD! !_MNT_SCR!"
call :EXEC_VAR _RUN_CMD _DISP_CMD
if not "!_EXEC_RC!"=="0" (
    if exist "!TMP_WIM!" del /f /q "!TMP_WIM!" >nul 2>&1
    if defined _MNT_SCR_DIR if exist "!_MNT_SCR_DIR!\" rd /s /q "!_MNT_SCR_DIR!" >nul 2>&1
    rd "!WORK_DIR!" >nul 2>&1
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    pause
    goto :OPT_DRIVER_MENU
)
set "MNT_WIM=!TMP_WIM!"
set "MNT_IDX=1"

:DRV_DO_MOUNT
set "_RUN_CMD="!DISM_EXE!" /Mount-Wim /WimFile:"!MNT_WIM!" /Index:!MNT_IDX! /MountDir:"!MNT_DIR!" /ReadOnly"
set "_DISP_CMD=dism /Mount-Wim /WimFile:"!MNT_WIM!" /Index:!MNT_IDX! /MountDir:"!MNT_DIR!" /ReadOnly"
call :EXEC_VAR _RUN_CMD _DISP_CMD
if not "!_EXEC_RC!"=="0" (
    if exist "!TMP_WIM!" del /f /q "!TMP_WIM!" >nul 2>&1
    if defined _MNT_SCR_DIR if exist "!_MNT_SCR_DIR!\" rd /s /q "!_MNT_SCR_DIR!" >nul 2>&1
    rd /s /q "!MNT_DIR!" >nul 2>&1
    rd "!WORK_DIR!" >nul 2>&1
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
    pause
    goto :OPT_DRIVER_MENU
)
set "_RUN_CMD="!DISM_EXE!" /Image:"!MNT_DIR!" /Export-Driver /Destination:"!DRV_OUT!""
set "_DISP_CMD=dism /Image:"!MNT_DIR!" /Export-Driver /Destination:"!DRV_OUT!""
if defined _MNT_SCR set "_RUN_CMD=!_RUN_CMD! !_MNT_SCR!"
call :EXEC_VAR _RUN_CMD _DISP_CMD
set "EXP_RC=!_EXEC_RC!"

set "_RUN_CMD="!DISM_EXE!" /Unmount-Wim /MountDir:"!MNT_DIR!" /Discard"
set "_DISP_CMD=dism /Unmount-Wim /MountDir:"!MNT_DIR!" /Discard"
call :EXEC_VAR _RUN_CMD _DISP_CMD
if "!_EXEC_RC!"=="0" (
    rd /s /q "!MNT_DIR!" >nul 2>&1
    if defined TMP_WIM if exist "!TMP_WIM!" del /f /q "!TMP_WIM!" >nul 2>&1
    if defined _MNT_SCR_DIR if exist "!_MNT_SCR_DIR!\" rd /s /q "!_MNT_SCR_DIR!" >nul 2>&1
    rd "!WORK_DIR!" >nul 2>&1
) else (
    echo [WARNING] Unmount failed. Run manually: dism /Unmount-Wim /MountDir:"!MNT_DIR!" /Discard
)
if defined CLEAN_ISO_DIR if exist "!CLEAN_ISO_DIR!\" rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
if defined ISO_MNT call :UNMOUNT_ISO ISO_MNT
if "!EXP_RC!"=="0" (
    dir /s /b "!DRV_OUT!\*.inf" >nul 2>&1
    if errorlevel 1 (
        echo [DONE] 0 OEM drivers found in this image.
        pause
    ) else (
        echo [OK] !DRV_OUT!
        call :PROMPT_USE_DRV_DIR "!DRV_OUT!"
    )
) else (
    echo [ERROR] Code !EXP_RC!
    pause
)
goto :OPT_DRIVER_MENU

:DRV_INJECT_NOW
cls
echo ============================================================================
echo  [5-4] !L_DR4!
echo ============================================================================
call :RUN_DP VOL
echo ----------------------------------------------------------------------------
set "INJ_TGT=!TARGET_DRV!"
call :ASK IN_ITGT "!L_P_WIN_DRV! [!INJ_TGT!]: "
call :CLEAN_INPUT IN_ITGT
if defined IN_ITGT set "INJ_TGT=!IN_ITGT!"
if not defined INJ_TGT goto :OPT_DRIVER_MENU
call :NORM_DRIVE INJ_TGT
if not defined INJ_TGT (echo !L_ERR_LTR! & pause & goto :OPT_DRIVER_MENU)
if "%IS_WINPE%"=="1" if /i "!INJ_TGT!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_DRIVER_MENU)
if "%IS_WINPE%"=="0" if /i "!INJ_TGT!"=="%SystemDrive%" (echo [INFO] Offline Windows only. & pause & goto :OPT_DRIVER_MENU)
if "!READ_ONLY!"=="0" if not exist "!INJ_TGT!\Windows\System32" (echo !L_ERR_NOWIN! & pause & goto :OPT_DRIVER_MENU)

set "INJ_SRC=!DRV_DIR!"
call :ASK IN_ISRC "!L_P_PATH! [!INJ_SRC!]: "
call :CLEAN_INPUT IN_ISRC
if defined IN_ISRC set "INJ_SRC=!IN_ISRC!"
if not defined INJ_SRC goto :OPT_DRIVER_MENU
call :IS_SAFE_PATH INJ_SRC _PI_OK
if "!_PI_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_DRIVER_MENU)
call :STRIP_TRAIL_BS INJ_SRC
if "!INJ_SRC:~2!"=="" set "INJ_SRC=!INJ_SRC!\."
if "!INJ_SRC:~2!"=="\" set "INJ_SRC=!INJ_SRC!."
if "!READ_ONLY!"=="0" if not exist "!INJ_SRC!\" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)

call :CHECK_OFFLINE_HIBER "!INJ_TGT!" _HB_OK
if "!_HB_OK!"=="0" goto :OPT_DRIVER_MENU

echo.
echo [Preview] Target: !INJ_TGT!\  ^|  Source: "!INJ_SRC!"  ^|  ForceUnsigned: [!DRV_UNSIGNED!]
call :ASK INJ_CONF "Proceed with offline driver injection? [Y/N, default N]: "
call :CLEAN_INPUT INJ_CONF
if /i not "!INJ_CONF!"=="Y" goto :OPT_DRIVER_MENU

call :PREP_PE_SCRATCH "!INJ_TGT!" _INJ_SCR _INJ_SCR_D
set "_RUN_CMD="!DISM_EXE!" /Image:!INJ_TGT!\ /Add-Driver /Driver:"!INJ_SRC!" /Recurse"
set "_DISP_CMD=dism /Image:!INJ_TGT!\ /Add-Driver /Driver:"!INJ_SRC!" /Recurse"
if "!DRV_UNSIGNED!"=="Y" (
    set "_RUN_CMD=!_RUN_CMD! /ForceUnsigned"
    set "_DISP_CMD=!_DISP_CMD! /ForceUnsigned"
)
if defined _INJ_SCR set "_RUN_CMD=!_RUN_CMD! !_INJ_SCR!"
call :EXEC_VAR _RUN_CMD _DISP_CMD
call :CLEAN_PE_SCRATCH _INJ_SCR_D
pause
goto :OPT_DRIVER_MENU

:DRV_LIST_INSTALLED
cls
echo ============================================================================
echo  [5-5] !L_DR5!
echo ============================================================================
call :RUN_DP VOL
set "LST_DRV=!TARGET_DRV!"
if not defined LST_DRV if "%IS_WINPE%"=="0" set "LST_DRV=%SystemDrive%"
call :ASK IN_LD "!L_P_WIN_DRV! [!LST_DRV!]: "
call :CLEAN_INPUT IN_LD
if defined IN_LD set "LST_DRV=!IN_LD!"
if not defined LST_DRV goto :OPT_DRIVER_MENU
call :NORM_DRIVE LST_DRV
if not defined LST_DRV goto :OPT_DRIVER_MENU
if "%IS_WINPE%"=="1" if /i "!LST_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_DRIVER_MENU)

set "_IS_LIVE=0"
if "%IS_WINPE%"=="0" if /i "!LST_DRV!"=="%SystemDrive%" set "_IS_LIVE=1"
if "!_IS_LIVE!"=="1" (
    set "_RUN_CMD="!DISM_EXE!" /Online /Get-Drivers /Format:Table"
    set "_DISP_CMD=dism /Online /Get-Drivers /Format:Table"
) else (
    set "_RUN_CMD="!DISM_EXE!" /Image:!LST_DRV!\ /Get-Drivers /Format:Table"
    set "_DISP_CMD=dism /Image:!LST_DRV!\ /Get-Drivers /Format:Table"
)
call :EXEC_VAR _RUN_CMD _DISP_CMD RO_SAFE
pause
goto :OPT_DRIVER_MENU

:DRV_SET_AUTODIR
cls
echo ============================================================================
echo  [5-6] !L_DR6!
echo ============================================================================
echo Current: !DRV_DIR!
call :ASK IN_AD "!L_P_PATH! [CLEAR to remove]: "
call :CLEAN_INPUT IN_AD
if not defined IN_AD goto :OPT_DRIVER_MENU
if /i "!IN_AD!"=="CLEAR" (
    set "DRV_DIR="
    set "DRV_ISO_MNT="
    goto :OPT_DRIVER_MENU
)
call :IS_SAFE_PATH IN_AD _PA_OK
if "!_PA_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_DRIVER_MENU)
if not exist "!IN_AD!\" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)
    echo [READ-ONLY] Folder not found locally; accepted for command generation.
    call :STRIP_TRAIL_BS IN_AD
    pause
) else (
    for %%F in ("!IN_AD!") do set "IN_AD=%%~fF"
    call :STRIP_TRAIL_BS IN_AD
)
if "!IN_AD:~2!"=="" set "IN_AD=!IN_AD!\."
if "!IN_AD:~2!"=="\" set "IN_AD=!IN_AD!."
set "DRV_DIR=!IN_AD!"
set "DRV_ISO_MNT="
goto :OPT_DRIVER_MENU

:: ============================================================================
:: [6] BCD Boot Menu Manager [External BCD Priority + Host Guard + PE Store Lock]
:: ============================================================================
:OPT_BCD_MENU
call :AUTO_DETECT_BCD_STORE
call :REFRESH_BCD_HOST_FLAG
call :BUILD_BCD_OPT
call :BUILD_INSTALL_CMDS
cls
echo ============================================================================
echo  [6] !L_M6!
echo ============================================================================
if defined BCD_STORE (
    if "!BCD_STORE_IS_HOST!"=="1" (
        echo   BCD Store : !BCD_STORE! [LIVE HOST PC!]
    ) else (
        echo   BCD Store : !BCD_STORE!
    )
) else (
    if "%IS_WINPE%"=="0" (
        echo   BCD Store : [LIVE HOST PC - Local System BCD]
    ) else (
        echo   BCD Store : [NONE - Mount EFI in [3-5] and set in [6-6] before editing]
    )
)
echo ----------------------------------------------------------------------------
echo   [1] !L_BC1!
echo   [2] !L_BC2!
echo   [3] !L_BC3!
echo   [4] !L_BC4!
echo   [5] !L_BC5!
echo   [6] !L_BC6!
echo   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]   [C: Copy Preview]
set "_P_BCDE=bcdedit /enum osloader"
if defined BCD_OPT set "_P_BCDE=bcdedit !BCD_OPT! /enum osloader"
call :FMT_TRUNC _P_BCDE _PE 63
echo    Edit : !_PE!
if defined PREV_BCD (
    call :FMT_TRUNC PREV_BCD _PB 63
    echo    Boot : !_PB!
) else (
    echo    Boot : [BCDBoot Disabled in Menu 4]
)
if defined CLIP_MSG (
    echo   !CLIP_MSG!
    set "CLIP_MSG="
)
echo ============================================================================
call :ASK BCD_SEL "!L_P_OPT! "
call :CLEAN_INPUT BCD_SEL

if "!BCD_SEL!"=="1" goto :BCD_ADD_WIN
if "!BCD_SEL!"=="2" goto :BCD_VIEW
if "!BCD_SEL!"=="3" goto :BCD_DEFAULT_TIME
if "!BCD_SEL!"=="4" goto :BCD_RENAME
if "!BCD_SEL!"=="5" goto :BCD_DELETE
if "!BCD_SEL!"=="6" goto :BCD_SET_STORE
if /i "!BCD_SEL!"=="C" (
    if defined PREV_BCD (
        call :COPY_SINGLE_VAR PREV_BCD "BCDBoot Preview"
    ) else (
        call :COPY_SINGLE_VAR _P_BCDE "BCDEdit Preview"
    )
    goto :OPT_BCD_MENU
)
if "!BCD_SEL!"=="0" goto :MAIN_MENU
goto :OPT_BCD_MENU

:BCD_ADD_WIN
cls
echo ============================================================================
echo  [6-1] !L_BC1!
echo ============================================================================
call :RUN_DP VOL
echo ----------------------------------------------------------------------------
set "ADD_WIN=!TARGET_DRV!"
call :ASK IN_ADD_WIN "!L_P_WIN_DRV! [!ADD_WIN!]: "
call :CLEAN_INPUT IN_ADD_WIN
if defined IN_ADD_WIN set "ADD_WIN=!IN_ADD_WIN!"
if not defined ADD_WIN goto :OPT_BCD_MENU
call :NORM_DRIVE ADD_WIN
if not defined ADD_WIN (echo !L_ERR_LTR! & pause & goto :OPT_BCD_MENU)
if "%IS_WINPE%"=="1" if /i "!ADD_WIN!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BCD_MENU)
if "!READ_ONLY!"=="0" (
    set "HAS_WIN=0"
    if exist "!ADD_WIN!\Windows\System32\winload.efi" set "HAS_WIN=1"
    if exist "!ADD_WIN!\Windows\System32\winload.exe" set "HAS_WIN=1"
    if "!HAS_WIN!"=="0" (echo !L_ERR_NOWIN! & pause & goto :OPT_BCD_MENU)
)

set "ADD_BOOT=!BOOT_DRV!"
call :ASK IN_ADD_BOOT "Boot/EFI Drive [e.g. S or AUTO, current !ADD_BOOT!]: "
call :CLEAN_INPUT IN_ADD_BOOT
if defined IN_ADD_BOOT (
    if /i "!IN_ADD_BOOT!"=="AUTO" (
        set "ADD_BOOT=AUTO"
    ) else (
        call :NORM_DRIVE IN_ADD_BOOT
        if not defined IN_ADD_BOOT (echo !L_ERR_LTR! & pause & goto :OPT_BCD_MENU)
        set "ADD_BOOT=!IN_ADD_BOOT!"
    )
)
if /i not "!ADD_BOOT!"=="AUTO" (
    if "%IS_WINPE%"=="1" if /i "!ADD_BOOT!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BCD_MENU)
    if "%IS_WINPE%"=="0" if /i "!ADD_BOOT!"=="%SystemDrive%" (
        if "!READ_ONLY!"=="0" (echo !L_ERR_SYSDRV! & pause & goto :OPT_BCD_MENU)
    )
    if not "%~d0"=="" if /i "!ADD_BOOT!"=="%~d0" (
        if "!READ_ONLY!"=="0" (echo !L_ERR_FMT_PROTECT! [!ADD_BOOT! = Script Drive] & pause & goto :OPT_BCD_MENU)
    )
    if defined IMG_PATH if /i "!ADD_BOOT!"=="!IMG_PATH:~0,2!" (
        if "!READ_ONLY!"=="0" (echo !L_ERR_FMT_PROTECT! [!ADD_BOOT! = Source Image Drive] & pause & goto :OPT_BCD_MENU)
    )
    if "!READ_ONLY!"=="0" if not exist "!ADD_BOOT!\" (
        echo !L_ERR_NOTFOUND! !ADD_BOOT!\
        pause
        goto :OPT_BCD_MENU
    )
)

set "ADD_FW=!FW_MODE!"
if /i not "!ADD_BOOT!"=="AUTO" (
    call :ASK IN_AFW "Firmware [1=ALL, 2=UEFI, 3=BIOS, current !ADD_FW!]: "
    call :CLEAN_INPUT IN_AFW
    if "!IN_AFW!"=="1" set "ADD_FW=ALL"
    if "!IN_AFW!"=="2" set "ADD_FW=UEFI"
    if "!IN_AFW!"=="3" set "ADD_FW=BIOS"

    if /i "!ADD_BOOT!"=="!ADD_WIN!" if /i not "!ADD_FW!"=="BIOS" (
        echo !L_ERR_SAME_UEFI!
        pause
        goto :OPT_BCD_MENU
    )
)

set "ADD_KD=!KEEP_DEF!"
if "!WTG_MODE!"=="Y" (
    set "ADD_KD=Y"
    echo [WTG] Keep Default /d forced to Y to protect host boot order.
)
call :ASK IN_AKD "Keep Default /d [Y/N, default !ADD_KD!]: "
call :CLEAN_INPUT IN_AKD
if /i "!IN_AKD!"=="Y" set "ADD_KD=Y"
if /i "!IN_AKD!"=="N" set "ADD_KD=N"

set "_RUN_CMD="!BCDBOOT_EXE!" !ADD_WIN!\Windows"
set "_DISP_CMD=bcdboot !ADD_WIN!\Windows"
if /i not "!ADD_BOOT!"=="AUTO" (
    set "_RUN_CMD=!_RUN_CMD! /s !ADD_BOOT! /f !ADD_FW!"
    set "_DISP_CMD=!_DISP_CMD! /s !ADD_BOOT! /f !ADD_FW!"
)
if /i "!ADD_KD!"=="Y" (
    set "_RUN_CMD=!_RUN_CMD! /d"
    set "_DISP_CMD=!_DISP_CMD! /d"
)

echo.
echo [Preview] !_DISP_CMD!
if "%IS_WINPE%"=="1" if /i "!ADD_BOOT!"=="AUTO" (
    echo [WARNING] WinPE + Boot=AUTO may fail or write boot files to your USB media. Mount EFI in [3-5] and set Boot Drive first.
)
if "%IS_WINPE%"=="0" if /i "!ADD_BOOT!"=="AUTO" (
    echo [WARNING] BOOT=AUTO on Live Windows will modify THIS HOST PC's bootloader.
)
call :ASK BCD_CONF "Type RUN to execute BCDBoot [Enter cancels]: "
call :CONFIRM_EQ BCD_CONF "RUN" _RN_OK
if "!_RN_OK!"=="0" goto :OPT_BCD_MENU

call :EXEC_VAR _RUN_CMD _DISP_CMD
if "!READ_ONLY!"=="0" if "!_EXEC_RC!"=="0" (
    if /i not "!ADD_BOOT!"=="AUTO" (
        if exist "!ADD_BOOT!\EFI\Microsoft\Boot\BCD" (
            set "BCD_STORE=!ADD_BOOT!\EFI\Microsoft\Boot\BCD"
            call :REFRESH_BCD_HOST_FLAG
        ) else if exist "!ADD_BOOT!\Boot\BCD" (
            set "BCD_STORE=!ADD_BOOT!\Boot\BCD"
            call :REFRESH_BCD_HOST_FLAG
        )
    )
)
pause
goto :OPT_BCD_MENU

:BCD_VIEW
cls
if "%IS_WINPE%"=="1" if not defined BCD_STORE if "!READ_ONLY!"=="0" (
    echo !L_ERR_BCD_PE_STORE!
    pause
    goto :OPT_BCD_MENU
)
call :BUILD_BCD_OPT
set "_RUN_CMD="!BCDEDIT_EXE!""
set "_DISP_CMD=bcdedit"
if defined BCD_OPT (
    set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
    set "_DISP_CMD=!_DISP_CMD! !BCD_OPT!"
)
set "_RUN_CMD=!_RUN_CMD! /enum {bootmgr}"
set "_DISP_CMD=!_DISP_CMD! /enum {bootmgr}"
call :EXEC_VAR _RUN_CMD _DISP_CMD RO_SAFE
echo.
set "_RUN_CMD="!BCDEDIT_EXE!""
set "_DISP_CMD=bcdedit"
if defined BCD_OPT (
    set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
    set "_DISP_CMD=!_DISP_CMD! !BCD_OPT!"
)
set "_RUN_CMD=!_RUN_CMD! /enum osloader"
set "_DISP_CMD=!_DISP_CMD! /enum osloader"
call :EXEC_VAR _RUN_CMD _DISP_CMD RO_SAFE
pause
goto :OPT_BCD_MENU

:BCD_DEFAULT_TIME
cls
if "%IS_WINPE%"=="1" if not defined BCD_STORE if "!READ_ONLY!"=="0" (
    echo !L_ERR_BCD_PE_STORE!
    pause
    goto :OPT_BCD_MENU
)
call :REFRESH_BCD_HOST_FLAG
call :BUILD_BCD_OPT
if "!BCD_STORE_IS_HOST!"=="1" (
    echo [WARNING] You are modifying THIS HOST PC's live boot menu.
)
if "!IS_ADMIN!"=="1" "%BCDEDIT_EXE%" !BCD_OPT! /enum osloader
echo ----------------------------------------------------------------------------
call :ASK IN_GUID "Default GUID [with braces, empty skips]: "
call :CLEAN_INPUT IN_GUID
if defined IN_GUID (
    call :IS_SAFE_GUID IN_GUID _G_OK
    if "!_G_OK!"=="0" (
        echo !L_ERR_GUID!
        pause
        goto :OPT_BCD_MENU
    )
    if "!BCD_STORE_IS_HOST!"=="1" (
        call :ASK HOST_C "Confirm changing default boot entry on LIVE HOST PC [Y/N]: "
        call :CLEAN_INPUT HOST_C
        if /i not "!HOST_C!"=="Y" goto :OPT_BCD_MENU
    )
    set "_RUN_CMD="!BCDEDIT_EXE!""
    set "_DISP_CMD=bcdedit"
    if defined BCD_OPT (
        set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
        set "_DISP_CMD=!_DISP_CMD! !BCD_OPT!"
    )
    set "_RUN_CMD=!_RUN_CMD! /default !IN_GUID!"
    set "_DISP_CMD=!_DISP_CMD! /default !IN_GUID!"
    call :EXEC_VAR _RUN_CMD _DISP_CMD
)
call :ASK IN_SEC "Timeout seconds [0=immediate boot/no menu, e.g. 5 or 10, empty skips]: "
call :CLEAN_INPUT IN_SEC
if defined IN_SEC (
    call :IS_NUM IN_SEC _SEC_OK
    if "!_SEC_OK!"=="1" (
        call :NORM_NUM IN_SEC
        if "!BCD_STORE_IS_HOST!"=="1" (
            if "!IN_SEC!"=="0" echo [WARNING] Timeout 0 hides the boot menu on next startup.
            call :ASK HOST_T "Confirm setting boot timeout to !IN_SEC!s on LIVE HOST PC [Y/N]: "
            call :CLEAN_INPUT HOST_T
            if /i not "!HOST_T!"=="Y" goto :OPT_BCD_MENU
        )
        set "_RUN_CMD="!BCDEDIT_EXE!""
        set "_DISP_CMD=bcdedit"
        if defined BCD_OPT (
            set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
            set "_DISP_CMD=!_DISP_CMD! !BCD_OPT!"
        )
        set "_RUN_CMD=!_RUN_CMD! /timeout !IN_SEC!"
        set "_DISP_CMD=!_DISP_CMD! /timeout !IN_SEC!"
        call :EXEC_VAR _RUN_CMD _DISP_CMD
    ) else (
        echo !L_ERR_NUM!
    )
)
pause
goto :OPT_BCD_MENU

:BCD_RENAME
cls
if "%IS_WINPE%"=="1" if not defined BCD_STORE if "!READ_ONLY!"=="0" (
    echo !L_ERR_BCD_PE_STORE!
    pause
    goto :OPT_BCD_MENU
)
call :REFRESH_BCD_HOST_FLAG
call :BUILD_BCD_OPT
if "!BCD_STORE_IS_HOST!"=="1" (
    echo [WARNING] You are modifying THIS HOST PC's live boot menu.
)
if "!IS_ADMIN!"=="1" "%BCDEDIT_EXE%" !BCD_OPT! /enum osloader
echo ----------------------------------------------------------------------------
call :ASK IN_GUID "GUID [with braces]: "
call :CLEAN_INPUT IN_GUID
if not defined IN_GUID goto :OPT_BCD_MENU
call :IS_SAFE_GUID IN_GUID _G_OK
if "!_G_OK!"=="0" (echo !L_ERR_GUID! & pause & goto :OPT_BCD_MENU)

call :ASK IN_DESC "New display name: "
call :CLEAN_INPUT IN_DESC
if not defined IN_DESC goto :OPT_BCD_MENU
call :IS_SAFE_TEXT IN_DESC _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_TEXT! & pause & goto :OPT_BCD_MENU)

set "_RUN_CMD="!BCDEDIT_EXE!""
set "_DISP_CMD=bcdedit"
if defined BCD_OPT (
    set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
    set "_DISP_CMD=!_DISP_CMD! !BCD_OPT!"
)
set "_RUN_CMD=!_RUN_CMD! /set !IN_GUID! description "!IN_DESC!""
set "_DISP_CMD=!_DISP_CMD! /set !IN_GUID! description "!IN_DESC!""
call :EXEC_VAR _RUN_CMD _DISP_CMD
pause
goto :OPT_BCD_MENU

:BCD_DELETE
cls
if "%IS_WINPE%"=="1" if not defined BCD_STORE if "!READ_ONLY!"=="0" (
    echo !L_ERR_BCD_PE_STORE!
    pause
    goto :OPT_BCD_MENU
)
call :REFRESH_BCD_HOST_FLAG
call :BUILD_BCD_OPT
if "!IS_ADMIN!"=="1" "%BCDEDIT_EXE%" !BCD_OPT! /enum osloader
echo ----------------------------------------------------------------------------
call :ASK IN_GUID "GUID to delete: "
call :CLEAN_INPUT IN_GUID
if not defined IN_GUID goto :OPT_BCD_MENU
call :IS_SAFE_GUID IN_GUID _G_OK
if "!_G_OK!"=="0" (echo !L_ERR_GUID! & pause & goto :OPT_BCD_MENU)

:: Block deleting core BCD containers and live host {current} entry
set "_BCD_BLK=0"
for %%P in ({bootmgr} {fwbootmgr} {default} {current} {memdiag} {globalsettings} {bootloadersettings} {resumeloadersettings} {emssettings} {badmemory} {dbgsettings} {hypervisorsettings} {ramdiskoptions}) do (
    if /i "!IN_GUID!"=="%%P" set "_BCD_BLK=1"
)
if "!BCD_STORE_IS_HOST!"=="1" if /i "!IN_GUID!"=="{current}" set "_BCD_BLK=1"
if "!_BCD_BLK!"=="1" (
    echo !L_ERR_BCD_PROTECT! !IN_GUID!
    pause
    goto :OPT_BCD_MENU
)

set "_DEL_WORD=DELETE"
if "!BCD_STORE_IS_HOST!"=="1" (
    echo [WARNING] You are deleting an entry from THIS HOST PC's live boot menu.
    set "_DEL_WORD=DELETE-HOST"
)
call :ASK DEL_CONF "Type !_DEL_WORD! to confirm [Enter cancels]: "
call :CONFIRM_EQ DEL_CONF "!_DEL_WORD!" _DL_OK
if "!_DL_OK!"=="1" (
    if "!READ_ONLY!"=="0" (
        set "_BCD_BAK=!WORK_BASE!\BCD_Backup_!SESSION_ID!_!RANDOM!.bak"
        if defined BCD_STORE (
            copy /y "!BCD_STORE!" "!_BCD_BAK!" >nul 2>&1
        ) else (
            "%BCDEDIT_EXE%" /export "!_BCD_BAK!" >nul 2>&1
        )
        if errorlevel 1 (
            echo !L_ERR_BCD_BACKUP!
            pause
            goto :OPT_BCD_MENU
        )
        set "_X_NOTE="
        if "%IS_WINPE%"=="1" if /i "!_BCD_BAK:~0,2!"=="X:" set "_X_NOTE= [RAM X: - copy off X: before reboot]"
        echo [BACKUP] Saved BCD backup to "!_BCD_BAK!"!_X_NOTE!
    )
    set "_RUN_CMD="!BCDEDIT_EXE!""
    set "_DISP_CMD=bcdedit"
    if defined BCD_OPT (
        set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
        set "_DISP_CMD=!_DISP_CMD! !BCD_OPT!"
    )
    set "_RUN_CMD=!_RUN_CMD! /delete !IN_GUID!"
    set "_DISP_CMD=!_DISP_CMD! /delete !IN_GUID!"
    call :EXEC_VAR _RUN_CMD _DISP_CMD
)
pause
goto :OPT_BCD_MENU

:BCD_SET_STORE
cls
call :RUN_DP VOL
echo ----------------------------------------------------------------------------
call :ASK IN_BDRV "Boot/EFI Drive [e.g. S] or DEFAULT: "
call :CLEAN_INPUT IN_BDRV
if not defined IN_BDRV goto :OPT_BCD_MENU
if /i "!IN_BDRV!"=="DEFAULT" (
    set "BCD_STORE="
    call :REFRESH_BCD_HOST_FLAG
    goto :OPT_BCD_MENU
)
call :NORM_DRIVE IN_BDRV
if not defined IN_BDRV goto :OPT_BCD_MENU
if "%IS_WINPE%"=="1" if /i "!IN_BDRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BCD_MENU)
if exist "!IN_BDRV!\EFI\Microsoft\Boot\BCD" (
    set "BCD_STORE=!IN_BDRV!\EFI\Microsoft\Boot\BCD"
    call :REFRESH_BCD_HOST_FLAG
) else if exist "!IN_BDRV!\Boot\BCD" (
    set "BCD_STORE=!IN_BDRV!\Boot\BCD"
    call :REFRESH_BCD_HOST_FLAG
) else (
    if "!READ_ONLY!"=="1" (
        set "BCD_STORE=!IN_BDRV!\EFI\Microsoft\Boot\BCD"
        call :REFRESH_BCD_HOST_FLAG
        echo [READ-ONLY] Set virtual BCD store: !BCD_STORE!
    ) else (
        echo !L_ERR_NOTFOUND! BCD
    )
)
pause
goto :OPT_BCD_MENU

:: ============================================================================
:: [7] BitLocker Control and Management [With Live Preview + Key Masking]
:: ============================================================================
:OPT_BITLOCKER_MENU
cls
echo ============================================================================
echo  [7] !L_M7!
echo ============================================================================
echo   Disable Auto BitLocker [!NO_BITLOCKER!]  ^|  manage-bde.exe [!HAS_BDE!]
echo ----------------------------------------------------------------------------
echo   [1] !L_BL1! [!NO_BITLOCKER!]
echo   [2] !L_BL2!
echo   [3] !L_BL3!
echo   [4] !L_BL4!
echo   [5] !L_BL5!
echo   [6] !L_BL6!
echo   [7] !L_BL7!
echo   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]   [C: Copy Preview]
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=[TARGET]"
set "_P_BL=reg add "...\Control\BitLocker" /v PreventDeviceEncryption /d 1"
if "!NO_BITLOCKER!"=="Y" (
    echo    Reg  : !_P_BL!
    echo    Tgt  : !_PT!\Windows\System32\config\SYSTEM [Auto Encryption OFF]
) else (
    echo    Reg  : [Disabled - OS Default BitLocker behavior on !_PT!]
)
if defined CLIP_MSG (
    echo   !CLIP_MSG!
    set "CLIP_MSG="
)
echo ============================================================================
call :ASK BL_SEL "!L_P_OPT! "
call :CLEAN_INPUT BL_SEL

if "!BL_SEL!"=="1" (if "!NO_BITLOCKER!"=="Y" (set "NO_BITLOCKER=N") else (set "NO_BITLOCKER=Y") & goto :OPT_BITLOCKER_MENU)
if "!BL_SEL!"=="2" goto :BL_OFFLINE_REG
if "!BL_SEL!"=="3" goto :BL_STATUS
if "!BL_SEL!"=="4" goto :BL_UNLOCK
if "!BL_SEL!"=="5" goto :BL_TURN_OFF
if "!BL_SEL!"=="6" goto :BL_SUSPEND_RESUME
if "!BL_SEL!"=="7" goto :BL_TURN_ON
if /i "!BL_SEL!"=="C" (
    call :COPY_SINGLE_VAR _P_BL "BitLocker Policy Preview"
    goto :OPT_BITLOCKER_MENU
)
if "!BL_SEL!"=="0" goto :MAIN_MENU
goto :OPT_BITLOCKER_MENU

:BL_OFFLINE_REG
cls
call :RUN_DP VOL
set "BL_DRV=!TARGET_DRV!"
call :ASK IN_BLD "!L_P_WIN_DRV! [!BL_DRV!]: "
call :CLEAN_INPUT IN_BLD
if defined IN_BLD set "BL_DRV=!IN_BLD!"
if not defined BL_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE BL_DRV
if not defined BL_DRV goto :OPT_BITLOCKER_MENU
if "%IS_WINPE%"=="1" if /i "!BL_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BITLOCKER_MENU)

if "%IS_WINPE%"=="0" if /i "!BL_DRV!"=="%SystemDrive%" (
    echo [WARNING] Targeting LIVE HOST Windows [%SystemDrive%].
    call :ASK LIVE_CONF "Type LIVE to confirm modifying host registry [Enter cancels]: "
    call :CONFIRM_EQ LIVE_CONF "LIVE" _LV_OK
    if "!_LV_OK!"=="0" goto :OPT_BITLOCKER_MENU
) else (
    call :CHECK_OFFLINE_HIBER "!BL_DRV!" _HB_OK
    if "!_HB_OK!"=="0" goto :OPT_BITLOCKER_MENU
)

echo   [1] PreventDeviceEncryption = 1 [Disable Auto]
echo   [2] PreventDeviceEncryption = 0 [OS Default]
call :ASK BL_ACT "Select [1/2]: "
call :CLEAN_INPUT BL_ACT
if "!BL_ACT!"=="1" call :APPLY_BITLOCKER_POLICY "!BL_DRV!" 1
if "!BL_ACT!"=="2" call :APPLY_BITLOCKER_POLICY "!BL_DRV!" 0
pause
goto :OPT_BITLOCKER_MENU

:BL_STATUS
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
set "_RUN_CMD="!BDE_EXE!" -status"
set "_DISP_CMD=manage-bde -status"
call :EXEC_VAR _RUN_CMD _DISP_CMD RO_SAFE
pause
goto :OPT_BITLOCKER_MENU

:BL_UNLOCK
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
if "!IS_ADMIN!"=="1" "%BDE_EXE%" -status
call :ASK UL_DRV "!L_P_DRV! "
call :CLEAN_INPUT UL_DRV
if not defined UL_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE UL_DRV
if not defined UL_DRV goto :OPT_BITLOCKER_MENU
if "%IS_WINPE%"=="1" if /i "!UL_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BITLOCKER_MENU)
echo   [1] 48-digit Recovery Key   [2] Password
call :ASK UL_MODE "Select [1/2]: "
call :CLEAN_INPUT UL_MODE
if "!UL_MODE!"=="1" (
    call :ASK UL_KEY "Recovery Key [with hyphens, visible on screen]: "
    call :CLEAN_INPUT UL_KEY
    if defined UL_KEY (
        call :IS_SAFE_RECOVERY_KEY UL_KEY _RK_OK
        if "!_RK_OK!"=="0" (
            set "UL_KEY="
            echo !L_ERR_KEY!
            pause
            goto :OPT_BITLOCKER_MENU
        )
        set "_RUN_CMD="!BDE_EXE!" -unlock !UL_DRV! -RecoveryPassword !UL_KEY!"
        set "_MASK_CMD=manage-bde -unlock !UL_DRV! -RecoveryPassword [REDACTED]"
        call :EXEC_VAR _RUN_CMD _MASK_CMD
        set "_RUN_CMD="
        set "_MASK_CMD="
        set "UL_KEY="
        if "%HAS_CLIP%"=="1" echo [TIP] If you copied the recovery key to clipboard, clear it via: echo off^|clip
    )
) else if "!UL_MODE!"=="2" (
    set "_RUN_CMD="!BDE_EXE!" -unlock !UL_DRV! -Password"
    set "_DISP_CMD=manage-bde -unlock !UL_DRV! -Password"
    call :EXEC_VAR _RUN_CMD _DISP_CMD
    set "_RUN_CMD="
)
pause
goto :OPT_BITLOCKER_MENU

:BL_TURN_OFF
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
if "!IS_ADMIN!"=="1" "%BDE_EXE%" -status
call :ASK OFF_DRV "!L_P_DRV! "
call :CLEAN_INPUT OFF_DRV
if not defined OFF_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE OFF_DRV
if not defined OFF_DRV goto :OPT_BITLOCKER_MENU
if "%IS_WINPE%"=="1" if /i "!OFF_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BITLOCKER_MENU)
call :ASK OFF_CONF "Type DECRYPT to confirm decrypting !OFF_DRV! [Enter cancels]: "
call :CONFIRM_EQ OFF_CONF "DECRYPT" _DC_OK
if "!_DC_OK!"=="1" (
    set "_RUN_CMD="!BDE_EXE!" -off !OFF_DRV!"
    set "_DISP_CMD=manage-bde -off !OFF_DRV!"
    call :EXEC_VAR _RUN_CMD _DISP_CMD
)
pause
goto :OPT_BITLOCKER_MENU

:BL_SUSPEND_RESUME
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
call :ASK SR_DRV "!L_P_DRV! "
call :CLEAN_INPUT SR_DRV
if not defined SR_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE SR_DRV
if not defined SR_DRV goto :OPT_BITLOCKER_MENU
if "%IS_WINPE%"=="1" if /i "!SR_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BITLOCKER_MENU)
echo   [1] Suspend [1 reboot - auto-resumes, safe default]
echo   [2] Suspend indefinitely [until manually resumed]
echo   [3] Resume protection
call :ASK SR_ACT "Select [1/2/3]: "
call :CLEAN_INPUT SR_ACT
if not "!SR_ACT!"=="1" if not "!SR_ACT!"=="2" if not "!SR_ACT!"=="3" goto :OPT_BITLOCKER_MENU
if "%IS_WINPE%"=="0" if /i "!SR_DRV!"=="%SystemDrive%" (
    echo [WARNING] Modifying BitLocker protector on running OS drive [%SystemDrive%].
)
call :ASK SR_CONF "Confirm BitLocker protector change on !SR_DRV! [Y/N]: "
call :CLEAN_INPUT SR_CONF
if /i not "!SR_CONF!"=="Y" goto :OPT_BITLOCKER_MENU
if "!SR_ACT!"=="1" (
    set "_RUN_CMD="!BDE_EXE!" -protectors -disable !SR_DRV! -RebootCount 1"
    set "_DISP_CMD=manage-bde -protectors -disable !SR_DRV! -RebootCount 1"
    call :EXEC_VAR _RUN_CMD _DISP_CMD
)
if "!SR_ACT!"=="2" (
    set "_RUN_CMD="!BDE_EXE!" -protectors -disable !SR_DRV! -RebootCount 0"
    set "_DISP_CMD=manage-bde -protectors -disable !SR_DRV! -RebootCount 0"
    call :EXEC_VAR _RUN_CMD _DISP_CMD
)
if "!SR_ACT!"=="3" (
    set "_RUN_CMD="!BDE_EXE!" -protectors -enable !SR_DRV!"
    set "_DISP_CMD=manage-bde -protectors -enable !SR_DRV!"
    call :EXEC_VAR _RUN_CMD _DISP_CMD
)
pause
goto :OPT_BITLOCKER_MENU

:BL_TURN_ON
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
if "%IS_WINPE%"=="1" echo [WARNING] Turning on BitLocker in WinPE usually fails. Boot Windows first.
call :ASK ON_DRV "!L_P_DRV! "
call :CLEAN_INPUT ON_DRV
if not defined ON_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE ON_DRV
if not defined ON_DRV goto :OPT_BITLOCKER_MENU
if "%IS_WINPE%"=="1" if /i "!ON_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BITLOCKER_MENU)
if "!IS_ADMIN!"=="1" "%BDE_EXE%" -status !ON_DRV!
call :ASK ON_CONF "Type YES to encrypt !ON_DRV! [Enter cancels]: "
call :CONFIRM_EQ ON_CONF "YES" _ON_OK
if "!_ON_OK!"=="1" (
    set "_RUN_CMD="!BDE_EXE!" -on !ON_DRV! -UsedSpaceOnly -RecoveryPassword"
    set "_DISP_CMD=manage-bde -on !ON_DRV! -UsedSpaceOnly -RecoveryPassword"
    call :EXEC_VAR _RUN_CMD _DISP_CMD
    if "!READ_ONLY!"=="0" if "!_EXEC_RC!"=="0" (
        echo.
        echo [IMPORTANT] Record the 48-digit Recovery Password above BEFORE continuing [screen will clear].
        set "_KEY_OK=0"
        for /L %%I in (1,1,999) do (
            if "!_KEY_OK!"=="0" (
                set "_KEY_ACK="
                call :ASK _KEY_ACK "Type DONE after saving the recovery key: "
                call :CONFIRM_EQ _KEY_ACK "DONE" _KEY_OK
            )
        )
    )
)
pause
goto :OPT_BITLOCKER_MENU

:: ============================================================================
:: [8] OOBE Unattend XML Control [With Live Preview + Auto FirstLogon Cleanup]
:: ============================================================================
:OPT_OOBE_MENU
cls
echo ============================================================================
echo  [8] !L_M8!
echo ============================================================================
echo   Auto-Apply [!SKIP_OOBE!] ^| Mode [!OOBE_MODE!] ^| Arch [!OOBE_ARCH!] ^| User [!OOBE_USER!]
echo   ComputerName [!OOBE_COMPNAME!] ^| FirstLogon [!OOBE_FIRSTLOGON!]
echo ----------------------------------------------------------------------------
echo   [1] !L_OB1! [!SKIP_OOBE!]
echo   [2] !L_OB2! [!OOBE_MODE!]
echo   [3] !L_OB3!
echo   [4] !L_OB4!
echo   [5] !L_OB5!
echo   [6] !L_OB6! [!OOBE_ARCH!]
echo   [7] !L_OB7!
echo   [8] !L_OB8!
echo   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]   [C: Copy Preview]
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=[TARGET]"
set "_P_OOBE=write !_PT!\Windows\Panther\unattend.xml [!OOBE_ARCH!/!OOBE_MODE!] + AutoCleanup + BypassNRO=1"
if "!SKIP_OOBE!"=="Y" (
    set "_P_O1=!_PT!\Windows\Panther\unattend.xml [!OOBE_ARCH!]"
    set "_P_O2=HideOnline=true / HideWiFi=true / AutoDelXML=Order1 / Account=!OOBE_MODE!"
    if /i "!OOBE_MODE!"=="USER" set "_P_O2=!_P_O2!(!OOBE_USER!)"
    if defined OOBE_COMPNAME set "_P_O2=!_P_O2! / PC=!OOBE_COMPNAME!"
    call :FMT_TRUNC _P_O1 _PO1 63
    call :FMT_TRUNC _P_O2 _PO2 63
    echo    XML  : !_PO1!
    echo    Rule : !_PO2!
    echo    Reg  : BypassNRO=1 [Legacy fallback for pre-24H2 Win11 builds]
) else (
    echo    OOBE : [Disabled - OS Default OOBE]
)
if defined CLIP_MSG (
    echo   !CLIP_MSG!
    set "CLIP_MSG="
)
echo ============================================================================
call :ASK OOBE_SEL "!L_P_OPT! "
call :CLEAN_INPUT OOBE_SEL

if "!OOBE_SEL!"=="1" (if "!SKIP_OOBE!"=="Y" (set "SKIP_OOBE=N") else (set "SKIP_OOBE=Y") & goto :OPT_OOBE_MENU)
if "!OOBE_SEL!"=="2" (
    if /i "!OOBE_MODE!"=="PROMPT" (
        set "OOBE_MODE=USER"
        if defined OOBE_COMPNAME if /i "!OOBE_USER!"=="!OOBE_COMPNAME!" (
            echo [WARNING] Local Username [!OOBE_USER!] matches Computer Name [!OOBE_COMPNAME!]. Change one before installing.
            pause
        )
    ) else (
        set "OOBE_MODE=PROMPT"
    )
    goto :OPT_OOBE_MENU
)
if "!OOBE_SEL!"=="3" goto :OOBE_SET_USER
if "!OOBE_SEL!"=="4" goto :OOBE_SET_COMP
if "!OOBE_SEL!"=="5" goto :OOBE_SET_SCRIPT
if "!OOBE_SEL!"=="6" goto :OOBE_SET_ARCH
if "!OOBE_SEL!"=="7" goto :OOBE_APPLY_NOW
if "!OOBE_SEL!"=="8" goto :OOBE_REMOVE_NOW
if /i "!OOBE_SEL!"=="C" (
    call :COPY_SINGLE_VAR _P_OOBE "OOBE Unattend Preview"
    goto :OPT_OOBE_MENU
)
if "!OOBE_SEL!"=="0" goto :MAIN_MENU
goto :OPT_OOBE_MENU

:OOBE_SET_USER
call :ASK IN_OU "Username [A-Z 0-9 _ -, avoid Administrator/Guest, Enter=!OOBE_USER!]: "
call :CLEAN_INPUT IN_OU
set "_NEW_USER=!OOBE_USER!"
if defined IN_OU (
    call :IS_SAFE_USER IN_OU _OU_OK
    if "!_OU_OK!"=="1" (
        set "_RESV=0"
        if /i "!IN_OU!"=="Administrator" set "_RESV=1"
        if /i "!IN_OU!"=="Guest" set "_RESV=1"
        if /i "!IN_OU!"=="DefaultAccount" set "_RESV=1"
        if /i "!IN_OU!"=="WDAGUtilityAccount" set "_RESV=1"
        if "!_RESV!"=="1" (
            echo !L_ERR_RESERVE_USR! [!IN_OU!]
            pause
            goto :OPT_OOBE_MENU
        )
        if defined OOBE_COMPNAME if /i "!IN_OU!"=="!OOBE_COMPNAME!" (
            echo !L_ERR_SAME_USER_COMP! [!IN_OU!]
            pause
            goto :OPT_OOBE_MENU
        )
        set "_NEW_USER=!IN_OU!"
    ) else (
        echo [ERROR] Invalid chars [A-Z, 0-9, _, -, max 20 chars].
        pause
        goto :OPT_OOBE_MENU
    )
)
if defined OOBE_COMPNAME if /i "!_NEW_USER!"=="!OOBE_COMPNAME!" (
    echo !L_ERR_SAME_USER_COMP! [!_NEW_USER!]
    pause
    goto :OPT_OOBE_MENU
)
call :ASK IN_OP "Password [visible on screen; A-Z 0-9 _ - . @ # +, CLEAR for blank, Enter keeps]: "
call :CLEAN_INPUT IN_OP
if /i "!IN_OP!"=="CLEAR" (
    set "OOBE_PASS="
) else if defined IN_OP (
    call :IS_SAFE_PASS IN_OP _OP_OK
    if "!_OP_OK!"=="1" (
        set "OOBE_PASS=!IN_OP!"
    ) else (
        set "IN_OP="
        echo [ERROR] Password contains unsupported characters.
        pause
        goto :OPT_OOBE_MENU
    )
)
set "IN_OP="
set "OOBE_USER=!_NEW_USER!"
set "OOBE_MODE=USER"
goto :OPT_OOBE_MENU

:OOBE_SET_COMP
call :ASK IN_CN "Computer Name [1-15 chars, at least 1 letter, CLEAR resets]: "
call :CLEAN_INPUT IN_CN
if not defined IN_CN goto :OPT_OOBE_MENU
if /i "!IN_CN!"=="CLEAR" (set "OOBE_COMPNAME=" & goto :OPT_OOBE_MENU)
call :IS_SAFE_COMP IN_CN _CN_OK
if "!_CN_OK!"=="1" (
    if /i "!OOBE_MODE!"=="USER" if defined OOBE_USER if /i "!IN_CN!"=="!OOBE_USER!" (
        echo !L_ERR_SAME_USER_COMP! [!IN_CN!]
        pause
        goto :OPT_OOBE_MENU
    )
    set "OOBE_COMPNAME=!IN_CN!"
) else (
    echo [ERROR] Invalid NetBIOS name [1-15 chars, A-Z 0-9 hyphen, must include a letter].
    pause
)
goto :OPT_OOBE_MENU

:OOBE_SET_SCRIPT
echo [INFO] FirstLogon script runs elevated [Administrator] on first sign-in.
call :ASK IN_FL "FirstLogon .cmd/.bat path [CLEAR resets]: "
call :CLEAN_INPUT IN_FL
if not defined IN_FL goto :OPT_OOBE_MENU
if /i "!IN_FL!"=="CLEAR" (set "OOBE_FIRSTLOGON=" & goto :OPT_OOBE_MENU)
call :IS_SAFE_PATH IN_FL _PF_OK
if "!_PF_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_OOBE_MENU)
set "_FL_EXT="
for %%F in ("!IN_FL!") do set "_FL_EXT=%%~xF"
if /i not "!_FL_EXT!"==".cmd" if /i not "!_FL_EXT!"==".bat" (
    echo !L_ERR_SCRIPT_EXT!
    pause
    goto :OPT_OOBE_MENU
)
if exist "!IN_FL!" (
    for %%F in ("!IN_FL!") do set "OOBE_FIRSTLOGON=%%~fF"
) else (
    if "!READ_ONLY!"=="1" (
        set "OOBE_FIRSTLOGON=!IN_FL!"
        echo [READ-ONLY] Script path not found locally; accepted for command generation.
    ) else (
        echo !L_ERR_NOTFOUND!
    )
    pause
)
goto :OPT_OOBE_MENU

:OOBE_SET_ARCH
call :ASK IN_AR "Architecture [1=AUTO, 2=amd64, 3=arm64]: "
call :CLEAN_INPUT IN_AR
if "!IN_AR!"=="1" set "OOBE_ARCH=AUTO"
if "!IN_AR!"=="2" set "OOBE_ARCH=amd64"
if "!IN_AR!"=="3" set "OOBE_ARCH=arm64"
goto :OPT_OOBE_MENU

:OOBE_APPLY_NOW
cls
call :RUN_DP VOL
set "OA_DRV=!TARGET_DRV!"
call :ASK IN_OAD "!L_P_WIN_DRV! [!OA_DRV!]: "
call :CLEAN_INPUT IN_OAD
if defined IN_OAD set "OA_DRV=!IN_OAD!"
if not defined OA_DRV goto :OPT_OOBE_MENU
call :NORM_DRIVE OA_DRV
if not defined OA_DRV goto :OPT_OOBE_MENU
if "%IS_WINPE%"=="1" if /i "!OA_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OOBE_MENU)
if "%IS_WINPE%"=="0" if /i "!OA_DRV!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :OPT_OOBE_MENU)
call :CHECK_OFFLINE_HIBER "!OA_DRV!" _HB_OK
if "!_HB_OK!"=="0" goto :OPT_OOBE_MENU
if "!READ_ONLY!"=="0" if exist "!OA_DRV!\Windows\Panther\unattend.xml" (
    call :ASK OV_XML "Existing unattend.xml found on !OA_DRV!. Backup and overwrite? [Y/N, default N]: "
    call :CLEAN_INPUT OV_XML
    if /i not "!OV_XML!"=="Y" goto :OPT_OOBE_MENU
    copy /y "!OA_DRV!\Windows\Panther\unattend.xml" "!OA_DRV!\Windows\Panther\unattend.xml.bak" >nul 2>&1
)
call :APPLY_OOBE_UNATTEND "!OA_DRV!"
pause
goto :OPT_OOBE_MENU

:OOBE_REMOVE_NOW
cls
call :RUN_DP VOL
set "OR_DRV=!TARGET_DRV!"
call :ASK IN_ORD "!L_P_WIN_DRV! [!OR_DRV!]: "
call :CLEAN_INPUT IN_ORD
if defined IN_ORD set "OR_DRV=!IN_ORD!"
if not defined OR_DRV goto :OPT_OOBE_MENU
call :NORM_DRIVE OR_DRV
if not defined OR_DRV goto :OPT_OOBE_MENU
if "%IS_WINPE%"=="1" if /i "!OR_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OOBE_MENU)
if "%IS_WINPE%"=="0" if /i "!OR_DRV!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :OPT_OOBE_MENU)
if "!READ_ONLY!"=="0" if not exist "!OR_DRV!\Windows\System32" (echo !L_ERR_NOWIN! & pause & goto :OPT_OOBE_MENU)
call :CHECK_OFFLINE_HIBER "!OR_DRV!" _HB_OK
if "!_HB_OK!"=="0" goto :OPT_OOBE_MENU

call :ASK OR_CONF "Confirm removing unattend.xml on !OR_DRV! [Y/N]: "
call :CLEAN_INPUT OR_CONF
if /i not "!OR_CONF!"=="Y" goto :OPT_OOBE_MENU

set "_RM_ANY=0"
if exist "!OR_DRV!\Windows\Panther\unattend.xml" (
    set "_RUN_CMD=del /f /q "!OR_DRV!\Windows\Panther\unattend.xml""
    call :EXEC_VAR _RUN_CMD
    if "!READ_ONLY!"=="0" (
        if exist "!OR_DRV!\Windows\Panther\unattend.xml" (
            echo [ERROR] Failed to delete unattend.xml [file may be locked or read-only].
        ) else (
            echo [OK] Removed unattend.xml
        )
    )
    set "_RM_ANY=1"
)
if exist "!OR_DRV!\Windows\Panther\autounattend.xml" (
    set "_RUN_CMD=del /f /q "!OR_DRV!\Windows\Panther\autounattend.xml""
    call :EXEC_VAR _RUN_CMD
    if "!READ_ONLY!"=="0" (
        if exist "!OR_DRV!\Windows\Panther\autounattend.xml" (
            echo [ERROR] Failed to delete autounattend.xml [file may be locked or read-only].
        ) else (
            echo [OK] Removed autounattend.xml
        )
    )
    set "_RM_ANY=1"
)
if "!_RM_ANY!"=="0" (
    if "!READ_ONLY!"=="1" (
        set "_RUN_CMD=del /f /q "!OR_DRV!\Windows\Panther\unattend.xml""
        call :EXEC_VAR _RUN_CMD
    ) else (
        echo [INFO] No unattend.xml found under !OR_DRV!\Windows\Panther.
    )
)
pause
goto :OPT_OOBE_MENU

:: ============================================================================
:: [O] Optimize and Debloat [With Live Preview]
:: ============================================================================
:OPT_OPTIMIZE_MENU
cls
echo ============================================================================
echo  [O] !L_MO!
echo ============================================================================
echo   !L_OPT_DESC!
echo   Install Step - Disable Ads/Telemetry : [!NO_ADS!]
echo   Install Step - Remove Bloatware Appx : [!DEBLOAT_APPX!]
echo ----------------------------------------------------------------------------
echo   [1] !L_OP1! [!NO_ADS!]
echo   [2] !L_OP2! [!DEBLOAT_APPX!]
echo   [3] !L_OP3!
echo   [4] !L_OP4!
echo   [5] !L_OP5!
echo   [6] !L_OP6!
echo   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]   [C: Copy Preview]
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=[TARGET]"
set "_P_OPT=dism /Image:!_PT!\ /Remove-ProvisionedAppxPackage [Safe Preset]"
if "!NO_ADS!"=="Y" (
    echo    Ads  : reg add [SOFTWARE+DefaultUser+DiagTrack: 28 keys on !_PT!]
) else (
    echo    Ads  : [Off on Install - use Option 3 to apply now]
)
if "!DEBLOAT_APPX!"=="Y" (
    echo    Appx : !_P_OPT!
) else (
    echo    Appx : [Off on Install - use Option 5/6 to run now]
)
if defined CLIP_MSG (
    echo   !CLIP_MSG!
    set "CLIP_MSG="
)
echo ============================================================================
call :ASK OP_SEL "!L_P_OPT! "
call :CLEAN_INPUT OP_SEL

if "!OP_SEL!"=="1" (if "!NO_ADS!"=="N" (set "NO_ADS=Y") else (set "NO_ADS=N") & goto :OPT_OPTIMIZE_MENU)
if "!OP_SEL!"=="2" (if "!DEBLOAT_APPX!"=="N" (set "DEBLOAT_APPX=Y") else (set "DEBLOAT_APPX=N") & goto :OPT_OPTIMIZE_MENU)
if "!OP_SEL!"=="3" goto :OP_ADS_NOW
if "!OP_SEL!"=="4" goto :OP_APPX_LIST
if "!OP_SEL!"=="5" goto :OP_APPX_PRESET_NOW
if "!OP_SEL!"=="6" goto :OP_APPX_CUSTOM_NOW
if /i "!OP_SEL!"=="C" (
    call :COPY_SINGLE_VAR _P_OPT "DISM Debloat Preview"
    goto :OPT_OPTIMIZE_MENU
)
if "!OP_SEL!"=="0" goto :MAIN_MENU
goto :OPT_OPTIMIZE_MENU

:OP_ADS_NOW
cls
call :RUN_DP VOL
set "AD_DRV=!TARGET_DRV!"
call :ASK IN_ADD "!L_P_WIN_DRV! [!AD_DRV!]: "
call :CLEAN_INPUT IN_ADD
if defined IN_ADD set "AD_DRV=!IN_ADD!"
if not defined AD_DRV goto :OPT_OPTIMIZE_MENU
call :NORM_DRIVE AD_DRV
if not defined AD_DRV goto :OPT_OPTIMIZE_MENU
if "%IS_WINPE%"=="1" if /i "!AD_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OPTIMIZE_MENU)

if "%IS_WINPE%"=="0" if /i "!AD_DRV!"=="%SystemDrive%" (
    echo [WARNING] Targeting LIVE HOST Windows [%SystemDrive%].
    echo [INFO] HKCU tweaks will apply to current elevated user [%USERNAME%]; services take effect after reboot.
    call :ASK LIVE_CONF "Type LIVE to confirm modifying host telemetry/ads [Enter cancels]: "
    call :CONFIRM_EQ LIVE_CONF "LIVE" _LV_OK
    if "!_LV_OK!"=="0" goto :OPT_OPTIMIZE_MENU
) else (
    call :CHECK_OFFLINE_HIBER "!AD_DRV!" _HB_OK
    if "!_HB_OK!"=="0" goto :OPT_OPTIMIZE_MENU
)
call :APPLY_ADS_TELEMETRY "!AD_DRV!"
pause
goto :OPT_OPTIMIZE_MENU

:OP_APPX_LIST
cls
call :RUN_DP VOL
set "AP_DRV=!TARGET_DRV!"
if not defined AP_DRV if "%IS_WINPE%"=="0" set "AP_DRV=%SystemDrive%"
call :ASK IN_APD "!L_P_WIN_DRV! [!AP_DRV!]: "
call :CLEAN_INPUT IN_APD
if defined IN_APD set "AP_DRV=!IN_APD!"
if not defined AP_DRV goto :OPT_OPTIMIZE_MENU
call :NORM_DRIVE AP_DRV
if not defined AP_DRV goto :OPT_OPTIMIZE_MENU
if "%IS_WINPE%"=="1" if /i "!AP_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OPTIMIZE_MENU)
echo.
set "_D_TGT=/Image:!AP_DRV!\"
if "%IS_WINPE%"=="0" if /i "!AP_DRV!"=="%SystemDrive%" set "_D_TGT=/Online"
set "_AP_SUM=dism /English !_D_TGT! /Get-ProvisionedAppxPackages"
call :ANNOUNCE_CMD _AP_SUM
if "!IS_ADMIN!"=="0" (
    echo [READ-ONLY] DISM Appx query skipped [No Admin].
    call :FINISH_CMD _AP_SUM RO
    pause
    goto :OPT_OPTIMIZE_MENU
)
call :ENSURE_WORK_TMP
call :PREP_PE_SCRATCH "!AP_DRV!" _AP_SCR _AP_SCR_D
"!DISM_EXE!" /English !_D_TGT! /Get-ProvisionedAppxPackages !_AP_SCR! > "%APPX_TMP%" 2>&1
set "_AP_RC=!ERRORLEVEL!"
call :CLEAN_PE_SCRATCH _AP_SCR_D
call :FINISH_CMD _AP_SUM !_AP_RC!
if not "!_AP_RC!"=="0" (
    echo [ERROR] DISM /Get-ProvisionedAppxPackages failed [Code: !_AP_RC!].
    echo         Older WinPE may not support servicing newer Windows 11 images.
) else (
    set "_PKG_FOUND=0"
    for /f "usebackq tokens=1,2 delims=:" %%A in ("%APPX_TMP%") do (
        set "_AK=%%A"
        set "_AK=!_AK: =!"
        if /i "!_AK!"=="PackageName" (
            set "_PKG=%%B"
            set "_PKG=!_PKG: =!"
            echo   PackageName : !_PKG!
            set "_PKG_FOUND=1"
        )
    )
    if "!_PKG_FOUND!"=="0" echo [INFO] No provisioned Appx packages found.
)
del /f /q "%APPX_TMP%" >nul 2>&1
echo ----------------------------------------------------------------------------
pause
goto :OPT_OPTIMIZE_MENU

:OP_APPX_PRESET_NOW
cls
call :RUN_DP VOL
set "AP_DRV=!TARGET_DRV!"
call :ASK IN_APD "!L_P_WIN_DRV! [!AP_DRV!]: "
call :CLEAN_INPUT IN_APD
if defined IN_APD set "AP_DRV=!IN_APD!"
if not defined AP_DRV goto :OPT_OPTIMIZE_MENU
call :NORM_DRIVE AP_DRV
if not defined AP_DRV goto :OPT_OPTIMIZE_MENU
if "%IS_WINPE%"=="1" if /i "!AP_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OPTIMIZE_MENU)
if "%IS_WINPE%"=="0" if /i "!AP_DRV!"=="%SystemDrive%" (
    echo [WARNING] Targeting LIVE HOST Windows [%SystemDrive%].
    echo [INFO] /Online removes provisioned packages for NEW users only; existing user apps remain installed.
    call :ASK LIVE_CONF "Type LIVE to confirm targeting live host OS [Enter cancels]: "
    call :CONFIRM_EQ LIVE_CONF "LIVE" _LV_OK
    if "!_LV_OK!"=="0" goto :OPT_OPTIMIZE_MENU
) else (
    call :CHECK_OFFLINE_HIBER "!AP_DRV!" _HB_OK
    if "!_HB_OK!"=="0" goto :OPT_OPTIMIZE_MENU
)

set "_D_TGT=/Image:!AP_DRV!\"
if "%IS_WINPE%"=="0" if /i "!AP_DRV!"=="%SystemDrive%" set "_D_TGT=/Online"
if "!READ_ONLY!"=="1" (
    set "_PR_SUM=dism /English !_D_TGT! /Remove-ProvisionedAppxPackage [Safe Preset]"
    call :ANNOUNCE_CMD _PR_SUM
    call :FINISH_CMD _PR_SUM RO
    pause
    goto :OPT_OPTIMIZE_MENU
)

call :ENSURE_WORK_TMP
call :PREP_PE_SCRATCH "!AP_DRV!" _AP_SCR _AP_SCR_D
"!DISM_EXE!" /English !_D_TGT! /Get-ProvisionedAppxPackages !_AP_SCR! > "%APPX_TMP%" 2>&1
if errorlevel 1 (
    echo [ERROR] DISM /Get-ProvisionedAppxPackages failed [Code: !ERRORLEVEL!].
    echo         Older WinPE may not support servicing newer Windows 11 images.
    del /f /q "%APPX_TMP%" >nul 2>&1
    call :CLEAN_PE_SCRATCH _AP_SCR_D
    pause
    goto :OPT_OPTIMIZE_MENU
)

echo.
echo Matched Safe Preset bloatware packages on !AP_DRV! [Store/Calc/Photos/Terminal kept]:
set "_PC=0"
for /f "usebackq tokens=1,2 delims=:" %%A in ("%APPX_TMP%") do (
    set "_AK=%%A"
    set "_AK=!_AK: =!"
    if /i "!_AK!"=="PackageName" (
        set "_PKG=%%B"
        set "_PKG=!_PKG: =!"
        for /f "tokens=1 delims=_" %%N in ("!_PKG!") do set "_PNAME=%%N"
        set "_HIT=0"
        for %%M in (!BLOAT_LIST!) do (
            if /i "!_PNAME!"=="%%M" set "_HIT=1"
        )
        if "!_HIT!"=="1" (
            set /a _PC+=1
            set "_PP_!_PC!=!_PKG!"
            echo   [!_PC!] !_PKG!
        )
    )
)
del /f /q "%APPX_TMP%" >nul 2>&1
if "!_PC!"=="0" (
    echo [INFO] No preset bloatware packages found on !AP_DRV!.
    call :CLEAN_PE_SCRATCH _AP_SCR_D
    pause
    goto :OPT_OPTIMIZE_MENU
)
echo.
call :ASK AP_CONF "Type YES to remove these !_PC! preset package[s] on !AP_DRV! [Enter cancels]: "
call :CONFIRM_EQ AP_CONF "YES" _AP_OK
if "!_AP_OK!"=="0" (
    call :CLEAN_PE_SCRATCH _AP_SCR_D
    goto :OPT_OPTIMIZE_MENU
)

set "_P_OK=0"
set "_P_NG=0"
set "_PR_SUM=dism !_D_TGT! /Remove-ProvisionedAppxPackage [Safe Preset, cnt:!_PC!]"
call :ANNOUNCE_CMD _PR_SUM
for /L %%K in (1,1,!_PC!) do (
    echo   [CMD] dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_PP_%%K!
    >>"%LOG_FILE%" echo [%DATE% %TIME%] CMD: dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_PP_%%K!
    "!DISM_EXE!" /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_PP_%%K! !_AP_SCR! >nul
    if not errorlevel 1 (
        echo   [OK] Removed !_PP_%%K!
        set /a _P_OK+=1
    ) else (
        echo   [WARN] Failed [Code: !ERRORLEVEL!]
        set /a _P_NG+=1
    )
)
call :CLEAN_PE_SCRATCH _AP_SCR_D
set "_PR_SUM=dism !_D_TGT! /Remove-Appx [Preset OK:!_P_OK! Fail:!_P_NG!]"
call :FINISH_CMD _PR_SUM !_P_NG!
pause
goto :OPT_OPTIMIZE_MENU

:OP_APPX_CUSTOM_NOW
cls
call :RUN_DP VOL
set "AP_DRV=!TARGET_DRV!"
call :ASK IN_APD "!L_P_WIN_DRV! [!AP_DRV!]: "
call :CLEAN_INPUT IN_APD
if defined IN_APD set "AP_DRV=!IN_APD!"
if not defined AP_DRV goto :OPT_OPTIMIZE_MENU
call :NORM_DRIVE AP_DRV
if not defined AP_DRV goto :OPT_OPTIMIZE_MENU
if "%IS_WINPE%"=="1" if /i "!AP_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OPTIMIZE_MENU)
if "%IS_WINPE%"=="0" if /i "!AP_DRV!"=="%SystemDrive%" (
    echo [WARNING] Targeting LIVE HOST Windows [%SystemDrive%].
    echo [INFO] /Online removes provisioned packages for NEW users only; existing user apps remain installed.
    call :ASK LIVE_CONF "Type LIVE to confirm targeting live host OS [Enter cancels]: "
    call :CONFIRM_EQ LIVE_CONF "LIVE" _LV_OK
    if "!_LV_OK!"=="0" goto :OPT_OPTIMIZE_MENU
) else (
    call :CHECK_OFFLINE_HIBER "!AP_DRV!" _HB_OK
    if "!_HB_OK!"=="0" goto :OPT_OPTIMIZE_MENU
)

call :ASK AP_KW "Enter keyword to match [A-Z 0-9 . - _, e.g. Xbox, Bing, Clipchamp]: "
call :CLEAN_INPUT AP_KW
if not defined AP_KW goto :OPT_OPTIMIZE_MENU
call :IS_SAFE_PKG_KW AP_KW _KW_OK
if "!_KW_OK!"=="0" (echo !L_ERR_PKG_KW! & pause & goto :OPT_OPTIMIZE_MENU)

set "_D_TGT=/Image:!AP_DRV!\"
if "%IS_WINPE%"=="0" if /i "!AP_DRV!"=="%SystemDrive%" set "_D_TGT=/Online"
if "!READ_ONLY!"=="1" (
    set "_KW_SUM=dism /English !_D_TGT! /Remove-ProvisionedAppxPackage [match: !AP_KW!]"
    call :ANNOUNCE_CMD _KW_SUM
    call :FINISH_CMD _KW_SUM RO
    pause
    goto :OPT_OPTIMIZE_MENU
)

call :ENSURE_WORK_TMP
call :PREP_PE_SCRATCH "!AP_DRV!" _AP_SCR _AP_SCR_D
"!DISM_EXE!" /English !_D_TGT! /Get-ProvisionedAppxPackages !_AP_SCR! > "%APPX_TMP%" 2>&1
if errorlevel 1 (
    echo [ERROR] DISM /Get-ProvisionedAppxPackages failed [Code: !ERRORLEVEL!].
    echo         Older WinPE may not support servicing newer Windows 11 images.
    del /f /q "%APPX_TMP%" >nul 2>&1
    call :CLEAN_PE_SCRATCH _AP_SCR_D
    pause
    goto :OPT_OPTIMIZE_MENU
)

echo.
echo Matching packages on !AP_DRV! [core Store/VCLibs/Terminal auto-protected]:
set "_MC=0"
set "_SKIP_CORE=0"
for /f "usebackq tokens=1,2 delims=:" %%A in ("%APPX_TMP%") do (
    set "_AK=%%A"
    set "_AK=!_AK: =!"
    if /i "!_AK!"=="PackageName" (
        set "_PKG=%%B"
        set "_PKG=!_PKG: =!"
        >"%CLIP_TMP%" echo !_PKG!
        "!FIND_EXE!" /i "!AP_KW!" < "%CLIP_TMP%" >nul 2>&1
        if not errorlevel 1 (
            set "_IS_CORE=0"
            for %%C in (!APPX_PROTECT!) do (
                if not "!_PKG:%%C=!"=="!_PKG!" set "_IS_CORE=1"
            )
            if "!_IS_CORE!"=="1" (
                set /a _SKIP_CORE+=1
            ) else (
                set /a _MC+=1
                set "_MP_!_MC!=!_PKG!"
                echo   [!_MC!] !_PKG!
            )
        )
    )
)
del /f /q "%APPX_TMP%" "%CLIP_TMP%" >nul 2>&1
if not "!_SKIP_CORE!"=="0" echo   [PROTECTED] Skipped !_SKIP_CORE! core system/Store/runtime package[s].
if "!_MC!"=="0" (
    echo [INFO] No removable provisioned packages matched "!AP_KW!".
    call :CLEAN_PE_SCRATCH _AP_SCR_D
    pause
    goto :OPT_OPTIMIZE_MENU
)
echo.
call :ASK AP_CONF "Type YES to remove all !_MC! matched package[s] [Enter cancels]: "
call :CONFIRM_EQ AP_CONF "YES" _AP_OK
if "!_AP_OK!"=="0" (
    call :CLEAN_PE_SCRATCH _AP_SCR_D
    goto :OPT_OPTIMIZE_MENU
)

set "_K_OK=0"
set "_K_NG=0"
set "_KW_SUM=dism !_D_TGT! /Remove-ProvisionedAppxPackage [kw:!AP_KW!, cnt:!_MC!]"
call :ANNOUNCE_CMD _KW_SUM
for /L %%K in (1,1,!_MC!) do (
    echo   [CMD] dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_MP_%%K!
    >>"%LOG_FILE%" echo [%DATE% %TIME%] CMD: dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_MP_%%K!
    "!DISM_EXE!" /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_MP_%%K! !_AP_SCR! >nul
    if not errorlevel 1 (
        echo   [OK] Removed !_MP_%%K!
        set /a _K_OK+=1
    ) else (
        echo   [WARN] Failed [Code: !ERRORLEVEL!]
        set /a _K_NG+=1
    )
)
call :CLEAN_PE_SCRATCH _AP_SCR_D
set "_KW_SUM=dism !_D_TGT! /Remove-Appx [kw:!AP_KW! OK:!_K_OK! Fail:!_K_NG!]"
call :FINISH_CMD _KW_SUM !_K_NG!
pause
goto :OPT_OPTIMIZE_MENU

:: ============================================================================
:: [W] Windows To Go [WTG] Mode and USB Disk Prep [With Live Preview]
:: ============================================================================
:OPT_WTG_MENU
call :BUILD_INSTALL_CMDS
cls
echo ============================================================================
echo  [W] !L_MW!
echo ============================================================================
echo   WTG Install Mode           : [!WTG_MODE!] [PortableOperatingSystem=1, No FastStartup]
echo   Shield Host Internal Disks : [!WTG_SAN_SHIELD!] [SanPolicy=4]
echo   Current Target / Boot      : [!TARGET_DRV!] / [!BOOT_DRV!] [FW: !FW_MODE!]
echo ----------------------------------------------------------------------------
echo   [1] !L_WT1! [!WTG_MODE!]
echo   [2] !L_WT2! [!WTG_SAN_SHIELD!]
echo   [3] !L_WT3!
echo   [4] !L_WT4!
echo   [5] !L_WT5!
echo   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]   [C: Copy Preview]
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=[TARGET]"
set "_P_WTG=reg add [WTG PortableOS=1 / Hiberboot=0 / Hibernate=0 / SanPolicy=!WTG_SAN_SHIELD! on !_PT!]"
if "!WTG_MODE!"=="Y" (
    echo    Reg  : !_P_WTG!
    if defined PREV_BCD (
        call :FMT_TRUNC PREV_BCD _PB 63
        echo    Boot : !_PB!
    ) else (
        echo    Boot : [BCDBoot Disabled]
    )
) else (
    echo    WTG  : [Off - toggle Option 1 or prep USB in Option 3/4]
)
if defined CLIP_MSG (
    echo   !CLIP_MSG!
    set "CLIP_MSG="
)
echo ============================================================================
call :ASK WT_SEL "!L_P_OPT! "
call :CLEAN_INPUT WT_SEL

if "!WT_SEL!"=="1" (
    if "!WTG_MODE!"=="N" (
        set "KEEP_DEF_BAK=!KEEP_DEF!"
        set "WTG_MODE=Y"
        set "KEEP_DEF=Y"
    ) else (
        set "WTG_MODE=N"
        if defined KEEP_DEF_BAK (
            set "KEEP_DEF=!KEEP_DEF_BAK!"
            set "KEEP_DEF_BAK="
        )
    )
    goto :OPT_WTG_MENU
)
if "!WT_SEL!"=="2" (
    if "!WTG_SAN_SHIELD!"=="Y" (set "WTG_SAN_SHIELD=N") else (set "WTG_SAN_SHIELD=Y")
    goto :OPT_WTG_MENU
)
if "!WT_SEL!"=="3" goto :WTG_PART_MBR
if "!WT_SEL!"=="4" goto :WTG_PART_GPT
if "!WT_SEL!"=="5" goto :WTG_APPLY_NOW
if /i "!WT_SEL!"=="C" (
    call :COPY_SINGLE_VAR _P_WTG "WTG Policy Preview"
    goto :OPT_WTG_MENU
)
if "!WT_SEL!"=="0" goto :MAIN_MENU
goto :OPT_WTG_MENU

:WTG_PART_MBR
cls
echo ============================================================================
echo  !L_WARN_WIPE! [WTG MBR Dual-Boot: UEFI + Legacy BIOS]
echo ============================================================================
call :RUN_DP OVERVIEW
echo ----------------------------------------------------------------------------
call :ASK DP_D "!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_WTG_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_WTG_MENU)
call :NORM_NUM DP_D

call :CHECK_DISK_SAFE !DP_D! _DISK_ST _DISK_BLK
if /i "!_DISK_ST!"=="BLOCKED" (
    echo !L_ERR_DISK_PROTECT! [!_DISK_BLK!]
    if "%IS_WINPE%"=="1" if /i "!_DISK_BLK:~0,6!"=="Script" (
        echo [TIP] In WinPE, copy this script to X:\ and run from X:\ if you intend to wipe %~d0.
    )
    pause
    goto :OPT_WTG_MENU
)
if "!READ_ONLY!"=="0" if /i not "!_DISK_ST!"=="SAFE" (
    echo !L_ERR_DISK_PROTECT! [!_DISK_BLK!]
    pause
    goto :OPT_WTG_MENU
)

set "_WTG_CLEAN_WORD=CLEAN!DP_D!"
if "!IS_ADMIN!"=="1" (
    echo.
    echo --- Current Details and Partitions on Disk !DP_D! ---
    call :RUN_DP PARTS !DP_D!
    echo ----------------------------------------------------------------------------
    (
        echo select disk !DP_D!
        echo detail disk
        echo exit
    ) > "%DP_SCRIPT%"
    "%DP_EXE%" /s "%DP_SCRIPT%" > "%CLIP_TMP%" 2>nul
    set "_IS_USB_BUS=0"
    set "_BT_DONE=0"
    for /f "usebackq tokens=1,2 delims=:" %%A in ("%CLIP_TMP%") do (
        if "!_BT_DONE!"=="0" (
            set "_BT_A=%%A"
            if "!_BT_A:~0,3!"=="---" set "_BT_DONE=1"
            if "!_BT_DONE!"=="0" (
                set "_BT_V=%%B"
                if defined _BT_V (
                    set "_BT_V=!_BT_V: =!"
                    if /i "!_BT_V!"=="USB" set "_IS_USB_BUS=1"
                )
            )
        )
    )
    if "!_IS_USB_BUS!"=="0" (
        echo [WARNING] Disk !DP_D! does NOT report Bus Type USB. Verify it is not an internal drive.
        set "_WTG_CLEAN_WORD=CLEAN-INTERNAL!DP_D!"
    )
    del /f /q "%DP_SCRIPT%" "%CLIP_TMP%" >nul 2>&1
    if "%IS_WINPE%"=="0" (
        echo !L_WARN_NOT_OSDISK! [Active OS: %SystemDrive%]
    )
    if defined PS_EXE (
        "!PS_EXE!" -NoProfile -Command "try { if ((Get-Disk -Number !DP_D! -ErrorAction Stop).Size -gt 2199023255552) { exit 2 } } catch {}" >nul 2>&1
        if errorlevel 2 echo [WARNING] Disk !DP_D! exceeds 2 TiB; MBR partitions cannot address space beyond 2 TiB. Use [W-4] GPT instead.
    )
)
echo.

set "EFI_LTR=U"
set "WIN_LTR=V"
call :ASK IN_EL "USB Boot FAT32 letter [default U]: "
call :CLEAN_INPUT IN_EL
if defined IN_EL set "EFI_LTR=!IN_EL!"
call :ASK IN_WL "USB Windows NTFS letter [default V]: "
call :CLEAN_INPUT IN_WL
if defined IN_WL set "WIN_LTR=!IN_WL!"

call :NORM_LETTER EFI_LTR
call :NORM_LETTER WIN_LTR
if not defined EFI_LTR (echo !L_ERR_LTR! & pause & goto :OPT_WTG_MENU)
if not defined WIN_LTR (echo !L_ERR_LTR! & pause & goto :OPT_WTG_MENU)
if "%IS_WINPE%"=="1" if /i "!EFI_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_WTG_MENU)
if "%IS_WINPE%"=="1" if /i "!WIN_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_WTG_MENU)
if /i "!EFI_LTR!"=="!WIN_LTR!" (echo !L_ERR_SAME_LTR! & pause & goto :OPT_WTG_MENU)
call :IS_LETTER_USED !EFI_LTR! _UE
if "!_UE!"=="1" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_WTG_MENU)
    echo [READ-ONLY WARN] !EFI_LTR!: is currently in use on this PC [allowed for script].
)
call :IS_LETTER_USED !WIN_LTR! _UW
if "!_UW!"=="1" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_WTG_MENU)
    echo [READ-ONLY WARN] !WIN_LTR!: is currently in use on this PC [allowed for script].
)

echo.
echo --- [!L_PREV_HDR!] DiskPart WTG MBR Script for Disk !DP_D! ---
echo   diskpart^> select disk !DP_D!
echo   diskpart^> clean
echo   diskpart^> convert mbr
echo   diskpart^> create partition primary size=300
echo   diskpart^> format quick fs=fat32 label="WTG_BOOT"
echo   diskpart^> active
echo   diskpart^> assign letter=!EFI_LTR!
echo   diskpart^> create partition primary
echo   diskpart^> format quick fs=ntfs label="WTG_WIN"
echo   diskpart^> assign letter=!WIN_LTR!
echo   diskpart^> list volume
echo   diskpart^> exit
echo ----------------------------------------------------------------------------
if "!READ_ONLY!"=="1" (
    call :ASK DP_CONF "[READ-ONLY] Type APPLY to set virtual WTG drives, or C to copy script [Enter cancels]: "
) else (
    call :ASK DP_CONF "Type !_WTG_CLEAN_WORD! to run, or C to copy script [Enter cancels]: "
)
set "_DP_SUM=diskpart^> disk !DP_D! ; clean ; WTG MBR ; boot(!EFI_LTR!:) ; win(!WIN_LTR!:)"

call :CONFIRM_EQ DP_CONF "C" _C_OK
if "!_C_OK!"=="1" (
    if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_WTG_MENU)
    (
        echo select disk !DP_D!
        echo clean
        echo convert mbr
        echo create partition primary size=300
        echo format quick fs=fat32 label="WTG_BOOT"
        echo active
        echo assign letter=!EFI_LTR!
        echo create partition primary
        echo format quick fs=ntfs label="WTG_WIN"
        echo assign letter=!WIN_LTR!
        echo list volume
        echo exit
    ) > "%DP_SCRIPT%"
    call :PUSH_CMD _DP_SUM RO
    call :COPY_FILE_CLIP "%DP_SCRIPT%" "DiskPart WTG MBR Script"
    del /f /q "%DP_SCRIPT%" >nul 2>&1
    echo   !CLIP_MSG!
    set "CLIP_MSG="
    pause
    goto :OPT_WTG_MENU
)
if "!READ_ONLY!"=="1" (
    call :CONFIRM_EQ DP_CONF "APPLY" _AP_OK
    if "!_AP_OK!"=="1" (
        call :ANNOUNCE_CMD _DP_SUM
        call :FINISH_CMD _DP_SUM RO
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!EFI_LTR!:"
        set "FW_MODE=ALL"
        set "DO_BCD=Y"
        set "KEEP_DEF=Y"
        set "WTG_MODE=Y"
        set "NO_BITLOCKER=Y"
        set "BCD_STORE="
        echo [READ-ONLY OK] Virtual WTG MBR: Target=!TARGET_DRV! Boot=!BOOT_DRV! [ALL]
        pause
    )
    goto :OPT_WTG_MENU
)
call :CONFIRM_EQ DP_CONF "!_WTG_CLEAN_WORD!" _CL_OK
if "!_CL_OK!"=="0" goto :OPT_WTG_MENU
if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_WTG_MENU)

(
    echo select disk !DP_D!
    echo clean
    echo convert mbr
    echo create partition primary size=300
    echo format quick fs=fat32 label="WTG_BOOT"
    echo active
    echo assign letter=!EFI_LTR!
    echo create partition primary
    echo format quick fs=ntfs label="WTG_WIN"
    echo assign letter=!WIN_LTR!
    echo list volume
    echo exit
) > "%DP_SCRIPT%"

call :ANNOUNCE_CMD _DP_SUM
"%DP_EXE%" /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
    if exist "!WIN_LTR!:\" if exist "!EFI_LTR!:\" (
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!EFI_LTR!:"
        set "FW_MODE=ALL"
        set "DO_BCD=Y"
        set "KEEP_DEF=Y"
        set "WTG_MODE=Y"
        set "NO_BITLOCKER=Y"
        set "BCD_STORE="
        echo [OK] WTG MBR Ready: Target=!TARGET_DRV! Boot=!BOOT_DRV! [ALL / UEFI+BIOS]
    ) else (
        echo [WARNING] DiskPart returned 0, but !EFI_LTR!: or !WIN_LTR!: did not mount.
    )
) else (
    echo [ERROR] DiskPart Code !DP_RC!
    echo [TIP] Removable USB flash drives may not allow dual partitions on older Windows.
    echo       Use an external USB SSD [Fixed Disk] or partition inside WinPE instead.
)
pause
goto :OPT_WTG_MENU

:WTG_PART_GPT
cls
echo ============================================================================
echo  !L_WARN_WIPE! [WTG GPT Pure UEFI]
echo ============================================================================
call :RUN_DP OVERVIEW
echo ----------------------------------------------------------------------------
call :ASK DP_D "!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_WTG_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_WTG_MENU)
call :NORM_NUM DP_D

call :CHECK_DISK_SAFE !DP_D! _DISK_ST _DISK_BLK
if /i "!_DISK_ST!"=="BLOCKED" (
    echo !L_ERR_DISK_PROTECT! [!_DISK_BLK!]
    if "%IS_WINPE%"=="1" if /i "!_DISK_BLK:~0,6!"=="Script" (
        echo [TIP] In WinPE, copy this script to X:\ and run from X:\ if you intend to wipe %~d0.
    )
    pause
    goto :OPT_WTG_MENU
)
if "!READ_ONLY!"=="0" if /i not "!_DISK_ST!"=="SAFE" (
    echo !L_ERR_DISK_PROTECT! [!_DISK_BLK!]
    pause
    goto :OPT_WTG_MENU
)

set "_WTG_CLEAN_WORD=CLEAN!DP_D!"
if "!IS_ADMIN!"=="1" (
    echo.
    echo --- Current Details and Partitions on Disk !DP_D! ---
    call :RUN_DP PARTS !DP_D!
    echo ----------------------------------------------------------------------------
    (
        echo select disk !DP_D!
        echo detail disk
        echo exit
    ) > "%DP_SCRIPT%"
    "%DP_EXE%" /s "%DP_SCRIPT%" > "%CLIP_TMP%" 2>nul
    set "_IS_USB_BUS=0"
    set "_BT_DONE=0"
    for /f "usebackq tokens=1,2 delims=:" %%A in ("%CLIP_TMP%") do (
        if "!_BT_DONE!"=="0" (
            set "_BT_A=%%A"
            if "!_BT_A:~0,3!"=="---" set "_BT_DONE=1"
            if "!_BT_DONE!"=="0" (
                set "_BT_V=%%B"
                if defined _BT_V (
                    set "_BT_V=!_BT_V: =!"
                    if /i "!_BT_V!"=="USB" set "_IS_USB_BUS=1"
                )
            )
        )
    )
    if "!_IS_USB_BUS!"=="0" (
        echo [WARNING] Disk !DP_D! does NOT report Bus Type USB. Verify it is not an internal drive.
        set "_WTG_CLEAN_WORD=CLEAN-INTERNAL!DP_D!"
    )
    del /f /q "%DP_SCRIPT%" "%CLIP_TMP%" >nul 2>&1
    if "%IS_WINPE%"=="0" (
        echo !L_WARN_NOT_OSDISK! [Active OS: %SystemDrive%]
    )
)
echo.

set "EFI_LTR=U"
set "WIN_LTR=V"
call :ASK IN_EL "USB EFI FAT32 letter [default U]: "
call :CLEAN_INPUT IN_EL
if defined IN_EL set "EFI_LTR=!IN_EL!"
call :ASK IN_WL "USB Windows NTFS letter [default V]: "
call :CLEAN_INPUT IN_WL
if defined IN_WL set "WIN_LTR=!IN_WL!"

call :NORM_LETTER EFI_LTR
call :NORM_LETTER WIN_LTR
if not defined EFI_LTR (echo !L_ERR_LTR! & pause & goto :OPT_WTG_MENU)
if not defined WIN_LTR (echo !L_ERR_LTR! & pause & goto :OPT_WTG_MENU)
if "%IS_WINPE%"=="1" if /i "!EFI_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_WTG_MENU)
if "%IS_WINPE%"=="1" if /i "!WIN_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_WTG_MENU)
if /i "!EFI_LTR!"=="!WIN_LTR!" (echo !L_ERR_SAME_LTR! & pause & goto :OPT_WTG_MENU)
call :IS_LETTER_USED !EFI_LTR! _UE
if "!_UE!"=="1" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_WTG_MENU)
    echo [READ-ONLY WARN] !EFI_LTR!: is currently in use on this PC [allowed for script].
)
call :IS_LETTER_USED !WIN_LTR! _UW
if "!_UW!"=="1" (
    if "!READ_ONLY!"=="0" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_WTG_MENU)
    echo [READ-ONLY WARN] !WIN_LTR!: is currently in use on this PC [allowed for script].
)

echo.
echo --- [!L_PREV_HDR!] DiskPart WTG GPT Script for Disk !DP_D! ---
echo   diskpart^> select disk !DP_D!
echo   diskpart^> clean
echo   diskpart^> convert gpt
echo   diskpart^> create partition efi size=260
echo   diskpart^> format quick fs=fat32 label="WTG_EFI"
echo   diskpart^> assign letter=!EFI_LTR!
echo   diskpart^> create partition msr size=16
echo   diskpart^> create partition primary
echo   diskpart^> format quick fs=ntfs label="WTG_WIN"
echo   diskpart^> assign letter=!WIN_LTR!
echo   diskpart^> list volume
echo   diskpart^> exit
echo ----------------------------------------------------------------------------
if "!READ_ONLY!"=="1" (
    call :ASK DP_CONF "[READ-ONLY] Type APPLY to set virtual WTG drives, or C to copy script [Enter cancels]: "
) else (
    call :ASK DP_CONF "Type !_WTG_CLEAN_WORD! to run, or C to copy script [Enter cancels]: "
)
set "_DP_SUM=diskpart^> disk !DP_D! ; clean ; WTG GPT ; efi(!EFI_LTR!:) ; win(!WIN_LTR!:)"

call :CONFIRM_EQ DP_CONF "C" _C_OK
if "!_C_OK!"=="1" (
    if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_WTG_MENU)
    (
        echo select disk !DP_D!
        echo clean
        echo convert gpt
        echo create partition efi size=260
        echo format quick fs=fat32 label="WTG_EFI"
        echo assign letter=!EFI_LTR!
        echo create partition msr size=16
        echo create partition primary
        echo format quick fs=ntfs label="WTG_WIN"
        echo assign letter=!WIN_LTR!
        echo list volume
        echo exit
    ) > "%DP_SCRIPT%"
    call :PUSH_CMD _DP_SUM RO
    call :COPY_FILE_CLIP "%DP_SCRIPT%" "DiskPart WTG GPT Script"
    del /f /q "%DP_SCRIPT%" >nul 2>&1
    echo   !CLIP_MSG!
    set "CLIP_MSG="
    pause
    goto :OPT_WTG_MENU
)
if "!READ_ONLY!"=="1" (
    call :CONFIRM_EQ DP_CONF "APPLY" _AP_OK
    if "!_AP_OK!"=="1" (
        call :ANNOUNCE_CMD _DP_SUM
        call :FINISH_CMD _DP_SUM RO
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!EFI_LTR!:"
        set "FW_MODE=UEFI"
        set "DO_BCD=Y"
        set "KEEP_DEF=Y"
        set "WTG_MODE=Y"
        set "NO_BITLOCKER=Y"
        set "BCD_STORE="
        echo [READ-ONLY OK] Virtual WTG GPT: Target=!TARGET_DRV! Boot=!BOOT_DRV! [UEFI]
        pause
    )
    goto :OPT_WTG_MENU
)
call :CONFIRM_EQ DP_CONF "!_WTG_CLEAN_WORD!" _CL_OK
if "!_CL_OK!"=="0" goto :OPT_WTG_MENU
if "!DP_WRITE_OK!"=="0" (echo !L_ERR_DP_TMP! & pause & goto :OPT_WTG_MENU)

(
    echo select disk !DP_D!
    echo clean
    echo convert gpt
    echo create partition efi size=260
    echo format quick fs=fat32 label="WTG_EFI"
    echo assign letter=!EFI_LTR!
    echo create partition msr size=16
    echo create partition primary
    echo format quick fs=ntfs label="WTG_WIN"
    echo assign letter=!WIN_LTR!
    echo list volume
    echo exit
) > "%DP_SCRIPT%"

call :ANNOUNCE_CMD _DP_SUM
"%DP_EXE%" /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
    if exist "!WIN_LTR!:\" if exist "!EFI_LTR!:\" (
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!EFI_LTR!:"
        set "FW_MODE=UEFI"
        set "DO_BCD=Y"
        set "KEEP_DEF=Y"
        set "WTG_MODE=Y"
        set "NO_BITLOCKER=Y"
        set "BCD_STORE="
        echo [OK] WTG GPT Ready: Target=!TARGET_DRV! Boot=!BOOT_DRV! [UEFI]
    ) else (
        echo [WARNING] DiskPart returned 0, but !EFI_LTR!: or !WIN_LTR!: did not mount.
    )
) else (
    echo [ERROR] DiskPart Code !DP_RC!
    echo [TIP] Removable USB flash drives may not allow GPT/EFI on older Windows.
    echo       Use an external USB SSD [Fixed Disk] or partition inside WinPE instead.
)
pause
goto :OPT_WTG_MENU

:WTG_APPLY_NOW
cls
call :RUN_DP VOL
set "WT_DRV=!TARGET_DRV!"
call :ASK IN_WTD "!L_P_WIN_DRV! [!WT_DRV!]: "
call :CLEAN_INPUT IN_WTD
if defined IN_WTD set "WT_DRV=!IN_WTD!"
if not defined WT_DRV goto :OPT_WTG_MENU
call :NORM_DRIVE WT_DRV
if not defined WT_DRV goto :OPT_WTG_MENU
if "%IS_WINPE%"=="1" if /i "!WT_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_WTG_MENU)
if "%IS_WINPE%"=="0" if /i "!WT_DRV!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :OPT_WTG_MENU)
call :CHECK_OFFLINE_HIBER "!WT_DRV!" _HB_OK
if "!_HB_OK!"=="0" goto :OPT_WTG_MENU
call :APPLY_WTG_POLICY "!WT_DRV!"
pause
goto :OPT_WTG_MENU

:: ============================================================================
:: [I] ISO Tools Submenu [Extract Image / Pack Tool / Pack Folder / Bootable]
:: ============================================================================
:OPT_ISO_MENU
call :FIND_OSCDIMG
cls
echo ============================================================================
echo  [I] !L_MI!
echo ============================================================================
if defined OSCDIMG (
    echo   Engine : IMAPI2FS [Built-in, No Admin]  ^|  oscdimg.exe [Detected]
) else (
    echo   Engine : IMAPI2FS [Built-in, No Admin]  ^|  oscdimg.exe [Not found]
)
echo ----------------------------------------------------------------------------
echo   [1] !L_IS1!
echo   [2] !L_IS2!
echo   [3] !L_IS3!
echo   [4] !L_IS4!
echo   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]
echo    Pack : IMAPI2FS Data ISO [ISO9660+Joliet, auto UDF 1.02 if 4GB+/long/deep]
if defined OSCDIMG (
    call :FMT_TRUNC OSCDIMG _PO_SC 63
    echo    Boot : !_PO_SC!
) else (
    echo    Boot : [Option 4 requires Windows ADK oscdimg.exe or tools\oscdimg.exe]
)
echo ============================================================================
call :ASK ISO_SEL "!L_P_OPT! "
call :CLEAN_INPUT ISO_SEL

if "!ISO_SEL!"=="1" goto :OPT_EXTRACT_ISO
if "!ISO_SEL!"=="2" goto :ISO_PACK_TOOL
if "!ISO_SEL!"=="3" goto :ISO_PACK_FOLDER
if "!ISO_SEL!"=="4" goto :ISO_PACK_BOOTABLE
if "!ISO_SEL!"=="0" goto :MAIN_MENU
goto :OPT_ISO_MENU

:OPT_EXTRACT_ISO
cls
echo ============================================================================
echo  [I-1] !L_IS1!
echo ============================================================================
call :FIND_7Z
if "%IS_WINPE%"=="1" (
    if defined SEVENZ (
        echo [7-Zip] "!SEVENZ!"
    ) else (
        echo [INFO] WinPE needs 64-bit 7z.exe + 7z.dll for raw .iso extraction.
        call :ASK IN_7Z "7z.exe path: "
        call :CLEAN_INPUT IN_7Z
        if not defined IN_7Z goto :OPT_ISO_MENU
        call :IS_SAFE_PATH IN_7Z _P7_OK
        if "!_P7_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_EXTRACT_ISO)
        for %%F in ("!IN_7Z!") do if /i not "%%~xF"==".exe" (echo [ERROR] Must be a .exe file. & pause & goto :OPT_EXTRACT_ISO)
        if not exist "!IN_7Z!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_EXTRACT_ISO)
        set "SEVENZ=!IN_7Z!"
        set "SEVENZ_PORTABLE=1"
    )
)
call :ASK IN_ISO "ISO path [drag-and-drop]: "
call :CLEAN_INPUT IN_ISO
if not defined IN_ISO goto :OPT_ISO_MENU
call :IS_SAFE_PATH IN_ISO _PI_OK
if "!_PI_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_EXTRACT_ISO)
set "_ISO_EXT="
for %%F in ("!IN_ISO!") do set "_ISO_EXT=%%~xF"
if /i not "!_ISO_EXT!"==".iso" (
    echo !L_ERR_ISO!
    pause
    goto :OPT_EXTRACT_ISO
)
if not exist "!IN_ISO!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_EXTRACT_ISO)

if "%IS_WINPE%"=="1" goto :EXTRACT_WITH_7Z
if defined SEVENZ (
    echo   [1] Windows Native ISO Mount [Default]   [2] 7-Zip Extract
    call :ASK ISO_M "Select [1/2, default 1]: "
    call :CLEAN_INPUT ISO_M
    if "!ISO_M!"=="2" goto :EXTRACT_WITH_7Z
)
goto :EXTRACT_NATIVE_WIN

:EXTRACT_WITH_7Z
call :CONFIRM_PORTABLE_7Z _P7_GO
if "!_P7_GO!"=="0" goto :OPT_ISO_MENU
for %%F in ("!IN_ISO!") do set "ISO_DRV=%%~dF"
set "DEF_OUT=!ISO_DRV!\ExtractedWIM"
if "%IS_WINPE%"=="1" if /i "!ISO_DRV!"=="X:" (
    call :PICK_WRITABLE_PE_DRV _PE_DRV
    if defined _PE_DRV (set "DEF_OUT=!_PE_DRV!\ExtractedWIM") else (set "DEF_OUT=")
)
call :ASK EXT_DIR "!L_P_OUT_DIR! [!DEF_OUT!]: "
call :CLEAN_INPUT EXT_DIR
if not defined EXT_DIR set "EXT_DIR=!DEF_OUT!"
if not defined EXT_DIR goto :OPT_ISO_MENU
call :IS_SAFE_PATH EXT_DIR _PE_OK
if "!_PE_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_EXTRACT_ISO)
call :STRIP_TRAIL_BS EXT_DIR
if "%IS_WINPE%"=="1" if /i "!EXT_DIR:~0,2!"=="X:" (
    echo !L_ERR_XDRV!
    pause
    goto :OPT_EXTRACT_ISO
)
if "!EXT_DIR:~2!"=="" set "EXT_DIR=!EXT_DIR!\"
set "_EXT_PFX=!EXT_DIR!"
if not "!_EXT_PFX:~-1!"=="\" set "_EXT_PFX=!_EXT_PFX!\"

if "!EXT_DIR:~-1!"=="\" (set "SZ_OUT=-o!EXT_DIR!") else (set "SZ_OUT=-o"!EXT_DIR!"")
set "_RUN_CMD="!SEVENZ!" e "!IN_ISO!" sources\install*.wim sources\install*.esd sources\install*.swm !SZ_OUT! -y"
if "!READ_ONLY!"=="1" (
    call :EXEC_VAR _RUN_CMD
    pause
    goto :OPT_ISO_MENU
)

if not exist "!_EXT_PFX!" mkdir "!_EXT_PFX!" >nul 2>&1
if not exist "!_EXT_PFX!" (echo [ERROR] Cannot create folder: "!EXT_DIR!" & pause & goto :OPT_EXTRACT_ISO)

set "_HAS_EXIST_IMG=0"
if exist "!_EXT_PFX!install.*" set "_HAS_EXIST_IMG=1"
if exist "!_EXT_PFX!install*.swm" set "_HAS_EXIST_IMG=1"
if "!_HAS_EXIST_IMG!"=="1" (
    call :ASK OV_CONF "Existing install image[s] found in [!EXT_DIR!]. Overwrite? [Y/N, default N]: "
    call :CLEAN_INPUT OV_CONF
    if /i not "!OV_CONF!"=="Y" goto :OPT_ISO_MENU
)

set "_EXT_STAGE=!_EXT_PFX!._stage_!SESSION_ID!"
mkdir "!_EXT_STAGE!" >nul 2>&1
if not exist "!_EXT_STAGE!\" (echo [ERROR] Cannot create staging folder. & pause & goto :OPT_EXTRACT_ISO)

set "_STG_CMD="!SEVENZ!" e "!IN_ISO!" sources\install*.wim sources\install*.esd sources\install*.swm -o"!_EXT_STAGE!" -y"
call :EXEC_VAR _STG_CMD _RUN_CMD
if not "!_EXEC_RC!"=="0" (
    echo [ERROR] 7-Zip extraction failed [check NTFS / 4GB limit / free space].
    if "%IS_WINPE%"=="1" echo [WinPE TIP] Ensure 64-bit 7z.exe + 7z.dll are used [WinPE has no 32-bit WoW64].
    rd /s /q "!_EXT_STAGE!" >nul 2>&1
    pause
    goto :OPT_ISO_MENU
)
set "_NEW_EXT="
if exist "!_EXT_STAGE!\install.wim" set "_NEW_EXT=!_EXT_STAGE!\install.wim"
if not defined _NEW_EXT if exist "!_EXT_STAGE!\install.esd" set "_NEW_EXT=!_EXT_STAGE!\install.esd"
if not defined _NEW_EXT if exist "!_EXT_STAGE!\install.swm" set "_NEW_EXT=!_EXT_STAGE!\install.swm"
set "_NEW_SZ=0"
if defined _NEW_EXT for %%S in ("!_NEW_EXT!") do set "_NEW_SZ=%%~zS"
if not defined _NEW_EXT (
    echo [ERROR] Valid install image not found inside ISO.
    rd /s /q "!_EXT_STAGE!" >nul 2>&1
    pause
    goto :OPT_ISO_MENU
)
if "!_NEW_SZ!"=="0" (
    echo [ERROR] Extracted image is 0 bytes.
    rd /s /q "!_EXT_STAGE!" >nul 2>&1
    pause
    goto :OPT_ISO_MENU
)
del /f /q "!_EXT_PFX!install.wim" "!_EXT_PFX!install.esd" "!_EXT_PFX!install*.swm" >nul 2>&1
move /y "!_EXT_STAGE!\*.*" "!_EXT_PFX!" >nul 2>&1
rd /s /q "!_EXT_STAGE!" >nul 2>&1
goto :CHECK_EXTRACTED

:EXTRACT_NATIVE_WIN
if "!READ_ONLY!"=="1" (
    echo [READ-ONLY] Live ISO mounting is disabled in Read-Only / Dry-Run mode.
    pause
    goto :OPT_ISO_MENU
)
set "MNT_DRV="
call :MOUNT_ISO_WIN "!IN_ISO!" MNT_DRV
if not defined MNT_DRV goto :OPT_ISO_MENU
if not exist "!MNT_DRV!\sources\install.*" (
    echo !L_ERR_NOTFOUND! !MNT_DRV!\sources\install.*
    call :UNMOUNT_ISO MNT_DRV
    pause
    goto :OPT_ISO_MENU
)
dir /b "!MNT_DRV!\sources\install.*"
echo   [1] Use directly from mounted ISO [Default]   [2] Copy to folder
call :ASK EXT_MODE "Select [1/2, default 1]: "
call :CLEAN_INPUT EXT_MODE
if not "!EXT_MODE!"=="2" (
    set "FOUND_IMG="
    if exist "!MNT_DRV!\sources\install.wim" set "FOUND_IMG=!MNT_DRV!\sources\install.wim"
    if not defined FOUND_IMG if exist "!MNT_DRV!\sources\install.esd" set "FOUND_IMG=!MNT_DRV!\sources\install.esd"
    if not defined FOUND_IMG if exist "!MNT_DRV!\sources\install.swm" set "FOUND_IMG=!MNT_DRV!\sources\install.swm"
    if defined FOUND_IMG (
        set "IMG_PATH=!FOUND_IMG!"
        set "IMG_SRC_NOTE=ISO Mount"
        for %%F in ("!IN_ISO!") do set "IMG_ISO_DRV=%%~dF"
        set "AUTO_CNT=0"
        set "AUTO_DRVS="
        set "WIM_INDEX="
        goto :OPT_SELECT_INDEX
    )
    echo [ERROR] No install.wim, install.esd, or install.swm found on !MNT_DRV!\sources\.
    call :UNMOUNT_ISO MNT_DRV
    pause
    goto :OPT_ISO_MENU
)
for %%F in ("!IN_ISO!") do set "ISO_DRV=%%~dF"
set "DEF_OUT=!ISO_DRV!\ExtractedWIM"
call :ASK EXT_DIR "!L_P_OUT_DIR! [!DEF_OUT!]: "
call :CLEAN_INPUT EXT_DIR
if not defined EXT_DIR set "EXT_DIR=!DEF_OUT!"
call :IS_SAFE_PATH EXT_DIR _PE_OK
if "!_PE_OK!"=="0" (echo !L_ERR_PATH! & call :UNMOUNT_ISO MNT_DRV & pause & goto :OPT_EXTRACT_ISO)
call :STRIP_TRAIL_BS EXT_DIR
if "!EXT_DIR:~2!"=="" set "EXT_DIR=!EXT_DIR!\"
set "_EXT_PFX=!EXT_DIR!"
if not "!_EXT_PFX:~-1!"=="\" set "_EXT_PFX=!_EXT_PFX!\"

if not exist "!_EXT_PFX!" mkdir "!_EXT_PFX!" >nul 2>&1
if not exist "!_EXT_PFX!" (echo [ERROR] Cannot create folder: "!EXT_DIR!" & call :UNMOUNT_ISO MNT_DRV & pause & goto :OPT_EXTRACT_ISO)

set "_HAS_EXIST_IMG=0"
if exist "!_EXT_PFX!install.*" set "_HAS_EXIST_IMG=1"
if exist "!_EXT_PFX!install*.swm" set "_HAS_EXIST_IMG=1"
if "!_HAS_EXIST_IMG!"=="1" (
    call :ASK OV_CONF "Existing install image[s] found in [!EXT_DIR!]. Overwrite? [Y/N, default N]: "
    call :CLEAN_INPUT OV_CONF
    if /i not "!OV_CONF!"=="Y" (
        call :UNMOUNT_ISO MNT_DRV
        goto :OPT_ISO_MENU
    )
)

set "_EXT_STAGE=!_EXT_PFX!._stage_!SESSION_ID!"
mkdir "!_EXT_STAGE!" >nul 2>&1
if not exist "!_EXT_STAGE!\" (echo [ERROR] Cannot create staging folder. & call :UNMOUNT_ISO MNT_DRV & pause & goto :OPT_EXTRACT_ISO)

set "COPY_ERR=0"
if exist "!MNT_DRV!\sources\install.wim" (
    set "_STG_CMD=copy /y "!MNT_DRV!\sources\install.wim" "!_EXT_STAGE!\""
    set "_DISP_CMD=copy /y "!MNT_DRV!\sources\install.wim" "!_EXT_PFX!""
    call :EXEC_VAR _STG_CMD _DISP_CMD
    if not "!_EXEC_RC!"=="0" set "COPY_ERR=1"
)
if exist "!MNT_DRV!\sources\install.esd" (
    set "_STG_CMD=copy /y "!MNT_DRV!\sources\install.esd" "!_EXT_STAGE!\""
    set "_DISP_CMD=copy /y "!MNT_DRV!\sources\install.esd" "!_EXT_PFX!""
    call :EXEC_VAR _STG_CMD _DISP_CMD
    if not "!_EXEC_RC!"=="0" set "COPY_ERR=1"
)
if exist "!MNT_DRV!\sources\install*.swm" (
    set "_STG_CMD=copy /y "!MNT_DRV!\sources\install*.swm" "!_EXT_STAGE!\""
    set "_DISP_CMD=copy /y "!MNT_DRV!\sources\install*.swm" "!_EXT_PFX!""
    call :EXEC_VAR _STG_CMD _DISP_CMD
    if not "!_EXEC_RC!"=="0" set "COPY_ERR=1"
)
call :UNMOUNT_ISO MNT_DRV
if "!COPY_ERR!"=="1" (
    echo [ERROR] Copy failed [existing images preserved].
    rd /s /q "!_EXT_STAGE!" >nul 2>&1
    pause
    goto :OPT_ISO_MENU
)
del /f /q "!_EXT_PFX!install.wim" "!_EXT_PFX!install.esd" "!_EXT_PFX!install*.swm" >nul 2>&1
move /y "!_EXT_STAGE!\*.*" "!_EXT_PFX!" >nul 2>&1
rd /s /q "!_EXT_STAGE!" >nul 2>&1

:CHECK_EXTRACTED
set "FOUND_EXT="
if exist "!_EXT_PFX!install.wim" set "FOUND_EXT=!_EXT_PFX!install.wim"
if not defined FOUND_EXT if exist "!_EXT_PFX!install.esd" set "FOUND_EXT=!_EXT_PFX!install.esd"
if not defined FOUND_EXT if exist "!_EXT_PFX!install.swm" set "FOUND_EXT=!_EXT_PFX!install.swm"
set "EXT_SIZE=0"
if defined FOUND_EXT for %%S in ("!FOUND_EXT!") do set "EXT_SIZE=%%~zS"
if defined FOUND_EXT if not "!EXT_SIZE!"=="0" (
    set "IMG_PATH=!FOUND_EXT!"
    set "IMG_SRC_NOTE=ISO Extracted"
    set "IMG_ISO_DRV="
    set "AUTO_CNT=0"
    set "AUTO_DRVS="
    set "WIM_INDEX="
    goto :OPT_SELECT_INDEX
)
echo [ERROR] Valid image not found.
pause
goto :OPT_ISO_MENU

:ISO_PACK_TOOL
cls
echo ============================================================================
echo  [I-2] !L_IS2!
echo ============================================================================
if not defined PS_EXE (
    echo !L_ERR_NO_IMAPI!
    pause
    goto :OPT_ISO_MENU
)

set "PK_INC_DRV=N"
set "PK_INC_FL=N"
set "PK_INC_7Z=N"

echo   Always included : %~nx0
if exist "%~dp0CheckCRLF.cmd" echo   Auto included   : CheckCRLF.cmd
echo.

if defined DRV_DIR if exist "!DRV_DIR!\" (
    call :ASK IN_PKD "Include Auto-Inject Drivers [!DRV_DIR!] into \Drivers? [Y/N, default N]: "
    call :CLEAN_INPUT IN_PKD
    if /i "!IN_PKD!"=="Y" set "PK_INC_DRV=Y"
)
if defined OOBE_FIRSTLOGON if exist "!OOBE_FIRSTLOGON!" (
    call :ASK IN_PKF "Include FirstLogon script [!OOBE_FIRSTLOGON!] into \Scripts? [Y/N, default N]: "
    call :CLEAN_INPUT IN_PKF
    if /i "!IN_PKF!"=="Y" set "PK_INC_FL=Y"
)
call :FIND_7Z
if defined SEVENZ if exist "!SEVENZ!" (
    for %%Z in ("!SEVENZ!") do set "_7Z_DIR=%%~dpZ"
    if exist "!_7Z_DIR!7z.dll" (
        if not "!SEVENZ:(x86)=!"=="!SEVENZ!" (
            echo [WARNING] 32-bit 7-Zip detected [!SEVENZ!]. 64-bit WinPE lacks WoW64 and CANNOT run 32-bit 7z.exe.
        )
        call :ASK IN_PK7 "Include 7z.exe + 7z.dll into \tools [for WinPE ISO extract]? [Y/N, default N]: "
        call :CLEAN_INPUT IN_PK7
        if /i "!IN_PK7!"=="Y" set "PK_INC_7Z=Y"
    )
)

set "DEF_ISO_OUT=!WORK_BASE!\DismWinTools.iso"
if "%IS_WINPE%"=="1" if /i "!WORK_BASE:~0,2!"=="X:" (
    call :PICK_WRITABLE_PE_DRV _PE_DRV
    if defined _PE_DRV (set "DEF_ISO_OUT=!_PE_DRV!\DismWinTools.iso") else (set "DEF_ISO_OUT=")
)
call :ASK ISO_OUT "Output .iso path [!DEF_ISO_OUT!]: "
call :CLEAN_INPUT ISO_OUT
if not defined ISO_OUT set "ISO_OUT=!DEF_ISO_OUT!"
if not defined ISO_OUT goto :OPT_ISO_MENU
call :IS_SAFE_PATH ISO_OUT _PO_OK
if "!_PO_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_ISO_MENU)
if "!ISO_OUT:~-1!"=="\" (
    set "ISO_OUT=!ISO_OUT!DismWinTools.iso"
) else if exist "!ISO_OUT!\" (
    set "ISO_OUT=!ISO_OUT!\DismWinTools.iso"
)
for %%F in ("!ISO_OUT!") do (
    if /i not "%%~xF"==".iso" (set "ISO_OUT=%%~fF.iso") else (set "ISO_OUT=%%~fF")
)
if "%IS_WINPE%"=="1" if /i "!ISO_OUT:~0,2!"=="X:" (
    echo !L_ERR_XDRV!
    pause
    goto :OPT_ISO_MENU
)

if exist "!ISO_OUT!" (
    call :ASK OV_ISO "File already exists [!ISO_OUT!]. Overwrite? [Y/N, default N]: "
    call :CLEAN_INPUT OV_ISO
    if /i not "!OV_ISO!"=="Y" goto :OPT_ISO_MENU
)

set "ISO_LBL=DISMWIN_TOOLS"
call :ASK IN_ILBL "ISO Volume Label [A-Z 0-9 _ -, max 16, Enter=DISMWIN_TOOLS]: "
call :CLEAN_INPUT IN_ILBL
if defined IN_ILBL (
    call :IS_SAFE_ISOLBL IN_ILBL _IL_OK
    if "!_IL_OK!"=="0" (echo !L_ERR_ISOLBL! & pause & goto :OPT_ISO_MENU)
    set "ISO_LBL=!IN_ILBL!"
)

echo.
echo --- [Pack Summary] ---
echo   Output : "!ISO_OUT!" [Label: !ISO_LBL!]
echo   Items  : %~nx0 ^| Drivers [!PK_INC_DRV!] ^| FirstLogon [!PK_INC_FL!] ^| 7-Zip [!PK_INC_7Z!]
call :ASK PK_CONF "Proceed to build ISO? [Y/N, default Y]: "
call :CLEAN_INPUT PK_CONF
if /i "!PK_CONF!"=="N" goto :OPT_ISO_MENU

:: Early Dry-Run return before staging/copying large driver folders
if "!IS_ADMIN!"=="1" if "!READ_ONLY!"=="1" (
    set "_MK_SUM=pack-iso [DismWinTools_Stage] to [!ISO_OUT!] [!ISO_LBL!]"
    echo [DRY-RUN] !_MK_SUM!
    call :PUSH_CMD _MK_SUM RO
    pause
    goto :OPT_ISO_MENU
)

if "!WORK_TMP_OWNED!"=="0" (
    echo [ERROR] Could not create isolated staging directory in TEMP.
    pause
    goto :OPT_ISO_MENU
)

:: Build clean whitelist staging folder inside per-session WORK_TMP [excludes hidden/log/bak files]
set "_ISO_STAGE=%WORK_TMP%\iso_stage"
if exist "!_ISO_STAGE!\" rd /s /q "!_ISO_STAGE!" >nul 2>&1
mkdir "!_ISO_STAGE!" >nul 2>&1
if not exist "!_ISO_STAGE!\" (echo [ERROR] Failed to create staging folder. & pause & goto :OPT_ISO_MENU)

copy /y "%~f0" "!_ISO_STAGE!\" >nul
if errorlevel 1 (
    echo [ERROR] Failed to copy script into staging folder.
    rd /s /q "!_ISO_STAGE!" >nul 2>&1
    pause
    goto :OPT_ISO_MENU
)
if exist "%~dp0CheckCRLF.cmd" copy /y "%~dp0CheckCRLF.cmd" "!_ISO_STAGE!\" >nul 2>&1
if "!PK_INC_DRV!"=="Y" (
    echo Copying drivers to staging folder [excluding hidden system files]...
    mkdir "!_ISO_STAGE!\Drivers" >nul 2>&1
    "!XCOPY_EXE!" "!DRV_DIR!\*.*" "!_ISO_STAGE!\Drivers\" /E /I /Y >nul
    if errorlevel 1 (
        echo [ERROR] Failed to copy driver files [check free space in TEMP].
        rd /s /q "!_ISO_STAGE!" >nul 2>&1
        pause
        goto :OPT_ISO_MENU
    )
)
if "!PK_INC_FL!"=="Y" (
    mkdir "!_ISO_STAGE!\Scripts" >nul 2>&1
    copy /y "!OOBE_FIRSTLOGON!" "!_ISO_STAGE!\Scripts\FirstLogon.cmd" >nul
    if errorlevel 1 (
        echo [ERROR] Failed to copy FirstLogon script.
        rd /s /q "!_ISO_STAGE!" >nul 2>&1
        pause
        goto :OPT_ISO_MENU
    )
)
if "!PK_INC_7Z!"=="Y" (
    mkdir "!_ISO_STAGE!\tools" >nul 2>&1
    set "_CP7_ERR=0"
    copy /y "!SEVENZ!" "!_ISO_STAGE!\tools\" >nul || set "_CP7_ERR=1"
    copy /y "!_7Z_DIR!7z.dll" "!_ISO_STAGE!\tools\" >nul || set "_CP7_ERR=1"
    if "!_CP7_ERR!"=="1" (
        echo [ERROR] Failed to copy 7-Zip files.
        rd /s /q "!_ISO_STAGE!" >nul 2>&1
        pause
        goto :OPT_ISO_MENU
    )
)

call :RUN_IMAPI_ISO "!_ISO_STAGE!" "!ISO_OUT!" "!ISO_LBL!"
rd /s /q "!_ISO_STAGE!" >nul 2>&1
pause
goto :OPT_ISO_MENU

:ISO_PACK_FOLDER
cls
echo ============================================================================
echo  [I-3] !L_IS3!
echo ============================================================================
if not defined PS_EXE (
    echo !L_ERR_NO_IMAPI!
    pause
    goto :OPT_ISO_MENU
)

call :ASK ISO_SRC "Source folder to pack [drag-and-drop]: "
call :CLEAN_INPUT ISO_SRC
if not defined ISO_SRC goto :OPT_ISO_MENU
call :IS_SAFE_PATH ISO_SRC _PS_OK
if "!_PS_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_ISO_MENU)
for %%F in ("!ISO_SRC!") do set "ISO_SRC=%%~fF"
call :STRIP_TRAIL_BS ISO_SRC
if not exist "!ISO_SRC!\" (echo !L_ERR_NOTFOUND! "!ISO_SRC!" & pause & goto :OPT_ISO_MENU)

:: Prevent accidentally packing entire running OS drive or WinPE RAMDisk X:
set "_SRC_CHK=!ISO_SRC!"
if "!_SRC_CHK:~-1!"=="\" set "_SRC_CHK=!_SRC_CHK:~0,-1!"
if "%IS_WINPE%"=="0" if /i "!_SRC_CHK!"=="%SystemDrive%" (
    echo !L_ERR_SYSDRV!
    pause
    goto :OPT_ISO_MENU
)
if "%IS_WINPE%"=="1" if /i "!_SRC_CHK!"=="X:" (
    echo !L_ERR_XDRV!
    pause
    goto :OPT_ISO_MENU
)

for %%F in ("!ISO_SRC!") do set "_SRC_NAME=%%~nxF"
if not defined _SRC_NAME set "_SRC_NAME=DataPack"
set "DEF_ISO_OUT=!WORK_BASE!\!_SRC_NAME!.iso"
if "%IS_WINPE%"=="1" if /i "!WORK_BASE:~0,2!"=="X:" (
    call :PICK_WRITABLE_PE_DRV _PE_DRV
    if defined _PE_DRV (set "DEF_ISO_OUT=!_PE_DRV!\!_SRC_NAME!.iso") else (set "DEF_ISO_OUT=")
)
call :ASK ISO_OUT "Output .iso path [!DEF_ISO_OUT!]: "
call :CLEAN_INPUT ISO_OUT
if not defined ISO_OUT set "ISO_OUT=!DEF_ISO_OUT!"
if not defined ISO_OUT goto :OPT_ISO_MENU
call :IS_SAFE_PATH ISO_OUT _PO_OK
if "!_PO_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_ISO_MENU)
if "!ISO_OUT:~-1!"=="\" (
    set "ISO_OUT=!ISO_OUT!!_SRC_NAME!.iso"
) else if exist "!ISO_OUT!\" (
    set "ISO_OUT=!ISO_OUT!\!_SRC_NAME!.iso"
)
for %%F in ("!ISO_OUT!") do (
    if /i not "%%~xF"==".iso" (set "ISO_OUT=%%~fF.iso") else (set "ISO_OUT=%%~fF")
)
if "%IS_WINPE%"=="1" if /i "!ISO_OUT:~0,2!"=="X:" (
    echo !L_ERR_XDRV!
    pause
    goto :OPT_ISO_MENU
)

if exist "!ISO_OUT!" (
    call :ASK OV_ISO "File already exists [!ISO_OUT!]. Overwrite? [Y/N, default N]: "
    call :CLEAN_INPUT OV_ISO
    if /i not "!OV_ISO!"=="Y" goto :OPT_ISO_MENU
)

set "ISO_LBL=DATA_ISO"
call :ASK IN_ILBL "ISO Volume Label [A-Z 0-9 _ -, max 16, Enter=DATA_ISO]: "
call :CLEAN_INPUT IN_ILBL
if defined IN_ILBL (
    call :IS_SAFE_ISOLBL IN_ILBL _IL_OK
    if "!_IL_OK!"=="0" (echo !L_ERR_ISOLBL! & pause & goto :OPT_ISO_MENU)
    set "ISO_LBL=!IN_ILBL!"
)

call :RUN_IMAPI_ISO "!ISO_SRC!" "!ISO_OUT!" "!ISO_LBL!"
pause
goto :OPT_ISO_MENU

:ISO_PACK_BOOTABLE
cls
echo ============================================================================
echo  [I-4] !L_IS4!
echo ============================================================================
call :FIND_OSCDIMG
if not defined OSCDIMG (
    echo [INFO] oscdimg.exe not found in Windows ADK or script folder.
    echo        Install Windows ADK [Deployment Tools] or place oscdimg.exe in tools\.
    call :ASK IN_OSC "Enter oscdimg.exe path manually [Enter cancels]: "
    call :CLEAN_INPUT IN_OSC
    if not defined IN_OSC goto :OPT_ISO_MENU
    call :IS_SAFE_PATH IN_OSC _PO_OK
    if "!_PO_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_ISO_MENU)
    for %%F in ("!IN_OSC!") do if /i not "%%~xF"==".exe" (echo [ERROR] Must be a .exe file. & pause & goto :OPT_ISO_MENU)
    if not exist "!IN_OSC!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_ISO_MENU)
    set "OSCDIMG=!IN_OSC!"
    set "OSCDIMG_PORTABLE=1"
)
call :CONFIRM_PORTABLE_OSCDIMG _PO_GO
if "!_PO_GO!"=="0" goto :OPT_ISO_MENU
echo [oscdimg] "!OSCDIMG!"

call :ASK ISO_SRC "Extracted Windows setup folder [contains \efi\microsoft\boot\efisys.bin]: "
call :CLEAN_INPUT ISO_SRC
if not defined ISO_SRC goto :OPT_ISO_MENU
call :IS_SAFE_PATH ISO_SRC _PS_OK
if "!_PS_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_ISO_MENU)
for %%F in ("!ISO_SRC!") do set "ISO_SRC=%%~fF"
call :STRIP_TRAIL_BS ISO_SRC

set "_SRC_PFX=!ISO_SRC!"
if not "!_SRC_PFX:~-1!"=="\" set "_SRC_PFX=!_SRC_PFX!\"
if not exist "!_SRC_PFX!efi\microsoft\boot\efisys.bin" (
    echo [ERROR] Boot file not found: "!_SRC_PFX!efi\microsoft\boot\efisys.bin"
    pause
    goto :OPT_ISO_MENU
)

set "_EFI_BIN=efisys.bin"
if exist "!_SRC_PFX!efi\microsoft\boot\efisys_noprompt.bin" (
    call :ASK IN_NP "Use efisys_noprompt.bin [no 'Press any key' prompt]? [Y/N, default N]: "
    call :CLEAN_INPUT IN_NP
    if /i "!IN_NP!"=="Y" set "_EFI_BIN=efisys_noprompt.bin"
)

set "_BOOT_ARG=-bootdata:1#pEF,e,b"!_SRC_PFX!efi\microsoft\boot\!_EFI_BIN!""
if exist "!_SRC_PFX!boot\etfsboot.com" (
    set "_BOOT_ARG=-bootdata:2#p0,e,b"!_SRC_PFX!boot\etfsboot.com"#pEF,e,b"!_SRC_PFX!efi\microsoft\boot\!_EFI_BIN!""
    echo [INFO] Detected BIOS + UEFI dual-boot files [!_EFI_BIN!].
) else (
    echo [INFO] Detected UEFI-only boot files [!_EFI_BIN!].
)

set "DEF_ISO_OUT=!WORK_BASE!\Windows_Custom.iso"
if "%IS_WINPE%"=="1" if /i "!WORK_BASE:~0,2!"=="X:" (
    call :PICK_WRITABLE_PE_DRV _PE_DRV
    if defined _PE_DRV (set "DEF_ISO_OUT=!_PE_DRV!\Windows_Custom.iso") else (set "DEF_ISO_OUT=")
)
call :ASK ISO_OUT "Output bootable .iso path [!DEF_ISO_OUT!]: "
call :CLEAN_INPUT ISO_OUT
if not defined ISO_OUT set "ISO_OUT=!DEF_ISO_OUT!"
if not defined ISO_OUT goto :OPT_ISO_MENU
call :IS_SAFE_PATH ISO_OUT _PO_OK
if "!_PO_OK!"=="0" (echo !L_ERR_PATH! & pause & goto :OPT_ISO_MENU)
if "!ISO_OUT:~-1!"=="\" (
    set "ISO_OUT=!ISO_OUT!Windows_Custom.iso"
) else if exist "!ISO_OUT!\" (
    set "ISO_OUT=!ISO_OUT!\Windows_Custom.iso"
)
for %%F in ("!ISO_OUT!") do (
    if /i not "%%~xF"==".iso" (set "ISO_OUT=%%~fF.iso") else (set "ISO_OUT=%%~fF")
)
if "%IS_WINPE%"=="1" if /i "!ISO_OUT:~0,2!"=="X:" (
    echo !L_ERR_XDRV!
    pause
    goto :OPT_ISO_MENU
)

for %%F in ("!ISO_OUT!") do set "_OUT_DIR_CHK=%%~dpF"
>"%CLIP_TMP%" echo !_OUT_DIR_CHK!
"!FIND_EXE!" /i "!_SRC_PFX!" < "%CLIP_TMP%" >nul 2>&1
if not errorlevel 1 (
    del /f /q "%CLIP_TMP%" >nul 2>&1
    echo [ERROR] Output ISO cannot be placed inside the source folder.
    pause
    goto :OPT_ISO_MENU
)
del /f /q "%CLIP_TMP%" >nul 2>&1

if exist "!ISO_OUT!" (
    call :ASK OV_ISO "File already exists [!ISO_OUT!]. Overwrite? [Y/N, default N]: "
    call :CLEAN_INPUT OV_ISO
    if /i not "!OV_ISO!"=="Y" goto :OPT_ISO_MENU
)

set "ISO_LBL=WIN_CUSTOM"
call :ASK IN_ILBL "ISO Volume Label [A-Z 0-9 _ -, max 16, Enter=WIN_CUSTOM]: "
call :CLEAN_INPUT IN_ILBL
if defined IN_ILBL (
    call :IS_SAFE_ISOLBL IN_ILBL _IL_OK
    if "!_IL_OK!"=="0" (echo !L_ERR_ISOLBL! & pause & goto :OPT_ISO_MENU)
    set "ISO_LBL=!IN_ILBL!"
)

:: Avoid trailing \" quote-escape if ISO_SRC is a drive root like E:\
if "!ISO_SRC:~-1!"=="\" (set "_OSC_SRC=!ISO_SRC!") else (set "_OSC_SRC="!ISO_SRC!"")
set "_RUN_CMD="!OSCDIMG!" -m -o -u2 -udfver102 -l!ISO_LBL! !_BOOT_ARG! !_OSC_SRC! "!ISO_OUT!""
echo.
echo [Preview] !_RUN_CMD!
call :ASK OSC_CONF "Type RUN to build bootable ISO, or C to copy command [Enter cancels]: "
call :CONFIRM_EQ OSC_CONF "C" _C_OK
if "!_C_OK!"=="1" (
    call :COPY_SINGLE_VAR _RUN_CMD "oscdimg Command"
    echo   !CLIP_MSG!
    set "CLIP_MSG="
    pause
    goto :OPT_ISO_MENU
)
call :CONFIRM_EQ OSC_CONF "RUN" _RN_OK
if "!_RN_OK!"=="0" goto :OPT_ISO_MENU

if "!IS_ADMIN!"=="1" if "!READ_ONLY!"=="1" (
    echo [DRY-RUN] !_RUN_CMD!
    call :PUSH_CMD _RUN_CMD RO
    set "_RUN_CMD="
    pause
    goto :OPT_ISO_MENU
)

for %%F in ("!ISO_OUT!") do if not exist "%%~dpF" mkdir "%%~dpF" >nul 2>&1
echo [CMD] !_RUN_CMD!
if "!READ_ONLY!"=="0" >>"%LOG_FILE%" echo [%DATE% %TIME%] CMD: !_RUN_CMD!
!_RUN_CMD!
set "_OSC_RC=!ERRORLEVEL!"
if "!READ_ONLY!"=="0" >>"%LOG_FILE%" echo [%DATE% %TIME%] RC=!_OSC_RC!
call :PUSH_CMD _RUN_CMD !_OSC_RC!
set "_RUN_CMD="
if "!_OSC_RC!"=="0" (
    echo [OK] Bootable ISO created: "!ISO_OUT!"
) else (
    echo [ERROR] oscdimg failed [Code: !_OSC_RC!].
)
pause
goto :OPT_ISO_MENU

:: ============================================================================
:: [9] Execute Full Installation Pipeline [Or Copy / Export in Any Mode]
:: ============================================================================
:OPT_RUN_INSTALL
cls
echo ============================================================================
echo  [9] !L_M9!
echo ============================================================================
if not defined IMG_PATH (echo !L_ERR_NOIMG! & pause & goto :MAIN_MENU)
if "!READ_ONLY!"=="0" if not exist "!IMG_PATH!" (echo !L_ERR_NOTFOUND! "!IMG_PATH!" & pause & goto :MAIN_MENU)
if not defined WIM_INDEX (echo !L_ERR_NOIDX! & pause & goto :MAIN_MENU)
if not defined TARGET_DRV (echo !L_ERR_NOTGT! & pause & goto :MAIN_MENU)
if "!READ_ONLY!"=="0" if not exist "!TARGET_DRV!\" (echo !L_ERR_NOTFOUND! !TARGET_DRV!\ & pause & goto :MAIN_MENU)
if "%IS_WINPE%"=="1" if /i "!TARGET_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :MAIN_MENU)
if "%IS_WINPE%"=="0" if /i "!TARGET_DRV!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :MAIN_MENU)

:: Enforce NTFS on target [locale-independent GET_VOL_FS; prevents FAT32 EFI/USB apply]
if "!READ_ONLY!"=="0" (
    call :GET_VOL_FS !TARGET_DRV! _TGT_FS
    if /i not "!_TGT_FS!"=="NTFS" (
        if /i "!_TGT_FS!"=="UNKNOWN" (
            echo [WARNING] Could not verify filesystem of !TARGET_DRV! [Detected: !_TGT_FS!].
            echo            Applying to a non-NTFS volume will fail or corrupt boot files.
            call :ASK _FORCE_FS "Type FORCE-NTFS only if !TARGET_DRV! is really NTFS [Enter cancels]: "
            call :CONFIRM_EQ _FORCE_FS "FORCE-NTFS" _FORCE_OK
            if "!_FORCE_OK!"=="0" goto :MAIN_MENU
        ) else (
            echo !L_ERR_NOT_NTFS! [!TARGET_DRV!] [Detected: !_TGT_FS!]
            pause
            goto :MAIN_MENU
        )
    )
)

if "!SKIP_OOBE!"=="Y" if /i "!OOBE_MODE!"=="USER" if defined OOBE_COMPNAME if /i "!OOBE_USER!"=="!OOBE_COMPNAME!" (
    echo !L_ERR_SAME_USER_COMP! [!OOBE_USER!]
    pause
    goto :MAIN_MENU
)

if /i "!DO_BCD!"=="Y" (
    if "!WTG_MODE!"=="Y" if /i "!BOOT_DRV!"=="AUTO" (
        echo !L_ERR_WTG_BOOT!
        pause
        goto :MAIN_MENU
    )
    if /i not "!BOOT_DRV!"=="AUTO" (
        if "!READ_ONLY!"=="0" (
            if "%IS_WINPE%"=="0" if /i "!BOOT_DRV!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :MAIN_MENU)
            if not "%~d0"=="" if /i "!BOOT_DRV!"=="%~d0" (echo !L_ERR_FMT_PROTECT! [!BOOT_DRV! = Script Drive] & pause & goto :MAIN_MENU)
            if defined IMG_PATH if /i "!BOOT_DRV!"=="!IMG_PATH:~0,2!" (echo !L_ERR_FMT_PROTECT! [!BOOT_DRV! = Source Image Drive] & pause & goto :MAIN_MENU)
            if not exist "!BOOT_DRV!\" (
                echo !L_ERR_NOTFOUND! !BOOT_DRV!\
                pause
                goto :MAIN_MENU
            )
        )
        if /i "!BOOT_DRV!"=="!TARGET_DRV!" (
            if "!WTG_MODE!"=="Y" (
                echo !L_ERR_SAME_UEFI!
                pause
                goto :MAIN_MENU
            )
            if /i not "!FW_MODE!"=="BIOS" (
                echo !L_ERR_SAME_UEFI!
                pause
                goto :MAIN_MENU
            )
        )
    )
)

if defined DRV_DIR if "!READ_ONLY!"=="0" if not exist "!DRV_DIR!\" (
    echo !L_ERR_NOTFOUND! "!DRV_DIR!"
    pause
    goto :MAIN_MENU
)

call :BUILD_INSTALL_CMDS

set "_FREE_LINE="
for /f "delims=" %%L in ('dir "!TARGET_DRV!\" 2^>nul') do set "_FREE_LINE=%%L"
if defined _FREE_LINE echo   [!TARGET_DRV!] !_FREE_LINE!
set "_X_NOTE="
if "%IS_WINPE%"=="1" if /i "!WORK_BASE:~0,2!"=="X:" set "_X_NOTE= [RAM X: - copy off X: before reboot]"
echo   [Log] !LOG_FILE!!_X_NOTE!
if defined _SWM_BASE (
    echo   [SWM] Matched split files [ensure only one split set is in this folder]:
    for %%M in ("!_SWM_BASE!*.swm") do echo         - %%~nxM
)
echo.
echo   [Step 1] !CMD_APPLY!
if defined CMD_DRV echo   [Step 2] !CMD_DRV!
if "!SKIP_OOBE!"=="Y" echo   [OOBE  ] unattend.xml [HideOnline + HideWiFi + AutoCleanup] + Legacy BypassNRO [!OOBE_MODE!]
if "!NO_BITLOCKER!"=="Y" echo   [BitLck] PreventDeviceEncryption=1 [Off]
if "!NO_ADS!"=="Y" echo   [NoAds ] Disable Ads, Consumer Features and Telemetry
if "!DEBLOAT_APPX!"=="Y" echo   [Appx  ] Remove Preset Provisioned Bloatware [DISM]
if "!WTG_MODE!"=="Y" echo   [WTG   ] PortableOperatingSystem=1, No FastStartup [SAN:!WTG_SAN_SHIELD!]
if defined CMD_BCD echo   [Boot  ] !CMD_BCD!
echo ============================================================================
if defined IMG_PATH if /i "!TARGET_DRV!"=="!IMG_PATH:~0,2!" (
    echo  [WARNING] Target drive [!TARGET_DRV!] is the same drive as Source Image.
)
if "!READ_ONLY!"=="0" if /i "!DO_BCD!"=="Y" if /i not "!BOOT_DRV!"=="AUTO" if /i not "!FW_MODE!"=="BIOS" (
    call :GET_VOL_FS !BOOT_DRV! _BOOT_FS
    if /i "!_BOOT_FS!"=="UNKNOWN" (
        echo  [WARNING] Could not verify UEFI Boot Drive [!BOOT_DRV!] filesystem [Detected: !_BOOT_FS!]; FAT32/FAT required.
    ) else if /i not "!_BOOT_FS!"=="FAT32" if /i not "!_BOOT_FS!"=="FAT" (
        echo  [WARNING] UEFI Boot Drive [!BOOT_DRV!] is not FAT32/FAT [Detected: !_BOOT_FS!]; exFAT/NTFS cannot boot UEFI.
    )
)
if "%IS_WINPE%"=="1" if /i "!DO_BCD!"=="Y" if /i "!BOOT_DRV!"=="AUTO" (
    echo  [WARNING] WinPE + Boot=AUTO may fail or write boot files to your USB media. Mount EFI in [3-5] and set Boot Drive in [4-2].
)
if "%IS_WINPE%"=="0" if /i "!DO_BCD!"=="Y" if /i "!BOOT_DRV!"=="AUTO" (
    echo  [NOTE] BOOT=AUTO on Live Windows will update THIS HOST PC's active bootloader.
)

set "_INST_WORD=YES"
if "!READ_ONLY!"=="0" (
    if exist "!TARGET_DRV!\Windows\" (
        echo  [WARNING] Existing \Windows folder detected on !TARGET_DRV!.
        echo            Applying over an existing OS leaves stale files. Format in [3-4] first.
        set "_INST_WORD=OVERWRITE"
    ) else (
        set "_TGT_NONEMPTY=0"
        for /f "delims=" %%F in ('dir /b /a "!TARGET_DRV!\" 2^>nul') do (
            if /i not "%%F"=="System Volume Information" if /i not "%%F"=="$RECYCLE.BIN" if /i not "%%F"=="Recovery" set "_TGT_NONEMPTY=1"
        )
        if "!_TGT_NONEMPTY!"=="1" (
            echo  [WARNING] Target drive [!TARGET_DRV!] is NOT EMPTY [contains existing files/folders].
            echo            DISM will extract Windows directly into !TARGET_DRV!\ and overwrite matching paths.
            set "_INST_WORD=OVERWRITE"
        )
    )
)

if "!READ_ONLY!"=="1" (
    echo  [READ-ONLY MODE] Live execution is locked.
    call :ASK CONFIRM "Type COPY to copy commands, or EXPORT to save .cmd [Enter cancels]: "
) else (
    call :ASK CONFIRM "Type !_INST_WORD! to run, COPY to copy commands, or EXPORT to save .cmd: "
)
call :CONFIRM_EQ CONFIRM "COPY" _CP_OK
if "!_CP_OK!"=="1" (
    call :COPY_PIPELINE_CMDS
    echo   !CLIP_MSG!
    set "CLIP_MSG="
    pause
    goto :MAIN_MENU
)
call :CONFIRM_EQ CONFIRM "EXPORT" _EX_OK
if "!_EX_OK!"=="1" (
    call :WRITE_PIPELINE_TEMP "!EXPORT_FILE!"
    set "_X_NOTE="
    if "%IS_WINPE%"=="1" if /i "!EXPORT_FILE:~0,2!"=="X:" set "_X_NOTE= [RAM X: - copy off X: before reboot]"
    if "!_WP_RC!"=="0" (echo [SAVED] !EXPORT_FILE!!_X_NOTE!) else (echo [ERROR] Export failed; plan left at !EXPORT_FILE!.tmp)
    if /i "!OOBE_MODE!"=="USER" if defined OOBE_PASS (
        echo [SECURITY] Password was NOT saved to Plan.cmd; you will be prompted at runtime.
    )
    pause
    goto :MAIN_MENU
)
if "!READ_ONLY!"=="1" goto :MAIN_MENU
call :CONFIRM_EQ CONFIRM "!_INST_WORD!" _GO_OK
if "!_GO_OK!"=="0" goto :MAIN_MENU

set "LOCKED_HIVES="
set "STEP_WARNS="
set "BCD_FAIL=0"
call :LOG_MSG "================ START INSTALL [v!APP_VER! / WinPE=%IS_WINPE%] ================"
call :LOG_VAR IMG_PATH
call :LOG_MSG "Index=!WIM_INDEX! Target=!TARGET_DRV! Boot=!BOOT_DRV! FW=!FW_MODE! WTG=!WTG_MODE!"

echo.
echo === [1] Applying Windows Image ===
call :PREP_PE_SCRATCH "!TARGET_DRV!" _S1_SCR _S1_SCR_D
set "_S1_CMD=!EXEC_APPLY!"
if defined _S1_SCR set "_S1_CMD=!_S1_CMD! !_S1_SCR!"
call :EXEC_VAR _S1_CMD CMD_APPLY
call :CLEAN_PE_SCRATCH _S1_SCR_D
if not "!_EXEC_RC!"=="0" (
    echo [ERROR] DISM /Apply-Image Code !_EXEC_RC!
    if "%IS_WINPE%"=="1" echo [WinPE TIP] Older WinPE DISM may fail on newer Win11 ESD/WIM. Boot from a newer Win11 ISO.
    pause
    goto :MAIN_MENU
)

if defined CMD_DRV (
    echo.
    echo === [2] Injecting Offline Drivers ===
    call :PREP_PE_SCRATCH "!TARGET_DRV!" _S2_SCR _S2_SCR_D
    set "_S2_CMD=!EXEC_DRV!"
    if defined _S2_SCR set "_S2_CMD=!_S2_CMD! !_S2_SCR!"
    call :EXEC_VAR _S2_CMD CMD_DRV
    call :CLEAN_PE_SCRATCH _S2_SCR_D
    if not "!_EXEC_RC!"=="0" (
        echo [WARNING] Driver injection returned code !_EXEC_RC! - continuing...
        set "STEP_WARNS=!STEP_WARNS! [Step2:Add-Driver=!_EXEC_RC!]"
    )
)
if "!SKIP_OOBE!"=="Y" (
    echo.
    echo === [3] Applying OOBE Bypass [unattend.xml] ===
    call :APPLY_OOBE_UNATTEND "!TARGET_DRV!"
    if not "!_SUB_RC!"=="0" set "STEP_WARNS=!STEP_WARNS! [Step3:OOBE=!_SUB_RC!]"
)
if "!NO_BITLOCKER!"=="Y" (
    echo.
    echo === [4] Disabling Auto BitLocker ===
    call :APPLY_BITLOCKER_POLICY "!TARGET_DRV!" 1
    if not "!_SUB_RC!"=="0" set "STEP_WARNS=!STEP_WARNS! [Step4:BitLocker=!_SUB_RC!]"
)
if "!NO_ADS!"=="Y" (
    echo.
    echo === [5] Disabling Ads and Telemetry ===
    call :APPLY_ADS_TELEMETRY "!TARGET_DRV!"
    if not "!_SUB_RC!"=="0" set "STEP_WARNS=!STEP_WARNS! [Step5:AdsTel=!_SUB_RC!]"
)
if "!DEBLOAT_APPX!"=="Y" (
    echo.
    echo === [6] Removing Provisioned Bloatware Appx ===
    call :APPLY_DEBLOAT_PRESET "!TARGET_DRV!"
    if not "!_SUB_RC!"=="0" set "STEP_WARNS=!STEP_WARNS! [Step6:Debloat=!_SUB_RC!]"
)
if "!WTG_MODE!"=="Y" (
    echo.
    echo === [7] Applying Windows To Go Registry Tweaks ===
    call :APPLY_WTG_POLICY "!TARGET_DRV!"
    if not "!_SUB_RC!"=="0" set "STEP_WARNS=!STEP_WARNS! [Step7:WTG=!_SUB_RC!]"
)
if defined CMD_BCD (
    echo.
    echo === [8] Creating Bootloader [BCDBoot] ===
    call :EXEC_VAR EXEC_BCD CMD_BCD
    if not "!_EXEC_RC!"=="0" (
        set "BCD_FAIL=1"
        set "STEP_WARNS=!STEP_WARNS! [Step8:BCDBoot=!_EXEC_RC!]"
        echo [ERROR] BCDBoot failed [Code: !_EXEC_RC!].
        echo [TIP] Windows files were already applied to !TARGET_DRV!.
        echo       Check EFI free space / Boot Drive, then run [6-1] BCDBoot directly [no need to re-apply image].
    )
)

:: Post-apply bootability verification
set "_VER_ERR="
if not exist "!TARGET_DRV!\Windows\System32\winload.efi" if not exist "!TARGET_DRV!\Windows\System32\winload.exe" (
    set "_VER_ERR=!_VER_ERR! [Missing winload]"
)
if not exist "!TARGET_DRV!\Windows\System32\config\SYSTEM" (
    set "_VER_ERR=!_VER_ERR! [Missing SYSTEM hive]"
)
if not exist "!TARGET_DRV!\Windows\System32\config\SOFTWARE" (
    set "_VER_ERR=!_VER_ERR! [Missing SOFTWARE hive]"
)
if /i "!DO_BCD!"=="Y" if /i not "!BOOT_DRV!"=="AUTO" if "!BCD_FAIL!"=="0" (
    if not exist "!BOOT_DRV!\EFI\Microsoft\Boot\BCD" if not exist "!BOOT_DRV!\Boot\BCD" (
        set "_VER_ERR=!_VER_ERR! [Missing BCD on !BOOT_DRV!]"
    )
)
if /i "!DO_BCD!"=="Y" if /i "!BOOT_DRV!"=="AUTO" if "!BCD_FAIL!"=="0" if defined CMD_BCD (
    echo [NOTE] Boot=AUTO: BCDBoot wrote to the system partition automatically; no explicit BCD path to verify.
)
if defined _VER_ERR set "STEP_WARNS=!STEP_WARNS!!_VER_ERR!"
if defined STEP_WARNS call :LOG_MSG "WARNINGS:!STEP_WARNS!"
call :LOG_MSG "================ INSTALL COMPLETED [BCD_FAIL=!BCD_FAIL!] ================"

if defined LOCKED_HIVES (
    echo.
    echo ============================================================================
    echo  [WARNING] Some offline registry hives remained locked: !LOCKED_HIVES!
    echo            Unloading is required before ejecting USB or rebooting cleanly.
    echo ============================================================================
    call :ASK RT_UNL "Retry unloading locked hives now? [Y/N]: "
    call :CLEAN_INPUT RT_UNL
    if /i "!RT_UNL!"=="Y" (
        for %%H in (!LOCKED_HIVES!) do (
            "%REG_EXE%" unload %%H >nul 2>&1
            if errorlevel 1 (
                echo   [STILL LOCKED] Run manually: reg unload %%H
            ) else (
                echo   [OK] Unloaded %%H
            )
        )
    )
)

echo.
echo ============================================================================
if "!BCD_FAIL!"=="1" (
    echo  [INCOMPLETE - DO NOT REBOOT YET] Image applied, but BCDBoot failed.
    echo  Fix Boot/EFI Drive and run [6-1] BCDBoot before rebooting.
) else if defined _VER_ERR (
    echo  [INCOMPLETE - VERIFICATION FAILED] Critical boot files missing:!_VER_ERR!
) else if defined STEP_WARNS (
    echo  [COMPLETED WITH WARNINGS] !L_DONE_INSTALL!
) else (
    echo  [OK] !L_DONE_INSTALL!
)
if defined STEP_WARNS (
    echo  [WARNINGS] Details:!STEP_WARNS!
)
if "%IS_WINPE%"=="1" (
    echo  [WinPE] Run "wpeutil reboot" to restart, or "wpeutil shutdown" to power off.
)
echo  [Log saved] !LOG_FILE!
echo ============================================================================
pause
goto :MAIN_MENU
exit /b 0

:: ============================================================================
:: COMMAND DOCK, PREVIEW BUILDER & EXECUTION ENGINE [Pure ASCII]
:: ============================================================================
:BUILD_INSTALL_CMDS
set "_PI=!IMG_PATH!"
if not defined _PI set "_PI=[IMAGE]"
set "_PX=!WIM_INDEX!"
if not defined _PX set "_PX=[INDEX]"
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=[TARGET]"

set "SWM_OPT="
set "_SWM_BASE="
if defined IMG_PATH (
    for %%F in ("!IMG_PATH!") do (
        if /i "%%~xF"==".swm" (
            set "_SWM_BASE=%%~dpnF"
            set "SWM_OPT=/SWMFile:"!_SWM_BASE!*.swm""
        )
    )
)

set "PREV_APPLY="%%SystemRoot%%\System32\dism.exe" /Apply-Image /ImageFile:"!_PI!""
set "_EA_TAIL=/Index:!_PX! /ApplyDir:!_PT!\"
if "!USE_COMPACT!"=="Y" set "_EA_TAIL=!_EA_TAIL! /Compact"
if "!USE_VERIFY!"=="Y" set "_EA_TAIL=!_EA_TAIL! /Verify"
if defined SWM_OPT (
    set "PREV_APPLY=!PREV_APPLY! !SWM_OPT! !_EA_TAIL!"
) else (
    set "PREV_APPLY=!PREV_APPLY! !_EA_TAIL!"
)

set "CMD_APPLY="
set "EXEC_APPLY="
if defined IMG_PATH if defined WIM_INDEX if defined TARGET_DRV (
    set "CMD_APPLY=!PREV_APPLY!"
    set "EXEC_APPLY="!DISM_EXE!" /Apply-Image /ImageFile:"!_PI!""
    if defined SWM_OPT set "EXEC_APPLY=!EXEC_APPLY! !SWM_OPT!"
    set "EXEC_APPLY=!EXEC_APPLY! !_EA_TAIL!"
)

set "PREV_DRV="
set "CMD_DRV="
set "EXEC_DRV="
if defined DRV_DIR (
    set "PREV_DRV="%%SystemRoot%%\System32\dism.exe" /Image:!_PT!\ /Add-Driver /Driver:"!DRV_DIR!" /Recurse"
    if "!DRV_UNSIGNED!"=="Y" set "PREV_DRV=!PREV_DRV! /ForceUnsigned"
    if defined TARGET_DRV (
        set "CMD_DRV=!PREV_DRV!"
        set "EXEC_DRV="!DISM_EXE!" /Image:!_PT!\ /Add-Driver /Driver:"!DRV_DIR!" /Recurse"
        if "!DRV_UNSIGNED!"=="Y" set "EXEC_DRV=!EXEC_DRV! /ForceUnsigned"
    )
)

set "PREV_BCD="
set "CMD_BCD="
set "EXEC_BCD="
if /i "!DO_BCD!"=="Y" (
    set "_EB_TAIL=!_PT!\Windows"
    if /i not "!BOOT_DRV!"=="AUTO" set "_EB_TAIL=!_EB_TAIL! /s !BOOT_DRV! /f !FW_MODE!"
    if /i "!KEEP_DEF!"=="Y" (
        set "_EB_TAIL=!_EB_TAIL! /d"
    ) else if "!WTG_MODE!"=="Y" (
        set "_EB_TAIL=!_EB_TAIL! /d"
    )
    set "PREV_BCD="%%SystemRoot%%\System32\bcdboot.exe" !_EB_TAIL!"
    if defined TARGET_DRV (
        set "CMD_BCD=!PREV_BCD!"
        set "EXEC_BCD="!BCDBOOT_EXE!" !_EB_TAIL!"
    )
)
goto :eof

:DRAW_CMD_DOCK
call :FMT_TRUNC LOG_FILE _LOG_D 18
echo -- [!L_DOCK_HDR!] [C1-C4] Log: !_LOG_D!
if not defined CH_4 (
    echo    1. [------] !L_DOCK_EMPTY!
    echo    2. [------]
    echo    3. [------]
    echo    4. [------]
) else (
    for %%N in (1 2 3 4) do (
        if defined CH_%%N (
            call :FMT_TRUNC CH_%%N _D_LINE 61
            echo    %%N. [!CR_%%N!] !_D_LINE!
        ) else (
            echo    %%N. [------]
        )
    )
)
call :FMT_TRUNC PREV_APPLY _D_NEXT 62
echo   [!L_DOCK_NEXT!] !_D_NEXT!
goto :eof

:FMT_TRUNC
set "_FT_S=!%~1!"
set "%~2="
if not defined _FT_S goto :eof
set "_FT_CHK=!_FT_S:~%~3,1!"
if defined _FT_CHK (
    set /a _FT_CUT=%~3-3
    for %%L in (!_FT_CUT!) do set "%~2=!_FT_S:~0,%%L!..."
) else (
    set "%~2=!_FT_S!"
)
goto :eof

:EXEC_VAR
:: %1=cmdVar, %2=maskVar [optional], %3=RO_SAFE [optional]
set "_EV_CMD=!%~1!"
if not "%~2"=="" (
    set "_EV_DISP=!%~2!"
) else (
    set "_EV_DISP=!_EV_CMD!"
)
set "_EV_ALLOW=1"
if "!READ_ONLY!"=="1" (
    set "_EV_ALLOW=0"
    if /i "%~3"=="RO_SAFE" if "!IS_ADMIN!"=="1" set "_EV_ALLOW=1"
)
if "!_EV_ALLOW!"=="0" (
    echo [READ-ONLY] !_EV_DISP!
    call :PUSH_CMD _EV_DISP RO
    set "_EXEC_RC=0"
    set "_EV_CMD="
    set "_EV_DISP="
    goto :eof
)
echo [CMD] !_EV_DISP!
if "!READ_ONLY!"=="0" >>"%LOG_FILE%" echo [%DATE% %TIME%] CMD: !_EV_DISP!
setlocal
set "OOBE_PASS="
set "UL_KEY="
!_EV_CMD!
for %%R in (!ERRORLEVEL!) do (
    endlocal
    set "_EXEC_RC=%%R"
)
if "!READ_ONLY!"=="0" >>"%LOG_FILE%" echo [%DATE% %TIME%] RC=!_EXEC_RC!
call :PUSH_CMD _EV_DISP !_EXEC_RC!
set "_EV_CMD="
set "_EV_DISP="
goto :eof

:ANNOUNCE_CMD
set "_AC_TXT=!%~1!"
if "!READ_ONLY!"=="1" (
    echo [READ-ONLY] !_AC_TXT!
    goto :eof
)
echo [CMD] !_AC_TXT!
>>"%LOG_FILE%" echo [%DATE% %TIME%] CMD: !_AC_TXT!
goto :eof

:FINISH_CMD
set "_FC_TXT=!%~1!"
set "_FC_RC=%~2"
if "!READ_ONLY!"=="1" (
    call :PUSH_CMD _FC_TXT RO
    goto :eof
)
>>"%LOG_FILE%" echo [%DATE% %TIME%] RC=!_FC_RC!
call :PUSH_CMD _FC_TXT !_FC_RC!
goto :eof

:PUSH_CMD
set "_PC_TXT=!%~1!"
set "_PC_RC=%~2"
if /i "!_PC_RC!"=="RO" (
    set "_PC_TAG=RO    "
) else if "!_PC_RC!"=="0" (
    set "_PC_TAG=OK    "
) else (
    set "_PC_TAG=RC=!_PC_RC!      "
    set "_PC_TAG=!_PC_TAG:~0,6!"
)
set "CH_1=!CH_2!"
set "CR_1=!CR_2!"
set "CH_2=!CH_3!"
set "CR_2=!CR_3!"
set "CH_3=!CH_4!"
set "CR_3=!CR_4!"
set "CH_4=!_PC_TXT!"
set "CR_4=!_PC_TAG!"
goto :eof

:COPY_SLOT
set "_SL_N=%~1"
set "_SL_TXT=!CH_%_SL_N%!"
if not defined _SL_TXT (
    set "CLIP_MSG=[INFO] Command Dock slot !_SL_N! is empty."
    goto :eof
)
call :COPY_SINGLE_VAR _SL_TXT "Slot !_SL_N!"
goto :eof

:COPY_SINGLE_VAR
:: Copies single-line variable %1 to clipboard [strips newline cleanly]
set "_CS_V=!%~1!"
set "_CS_LBL=%~2"
if not defined _CS_V (
    set "CLIP_MSG=[INFO] Nothing to copy."
    goto :eof
)
>"%CLIP_TMP%" echo !_CS_V!
set "_HAS_EQ=0"
"!FIND_EXE!" "=" < "%CLIP_TMP%" >nul 2>&1 && set "_HAS_EQ=1"
if "!_HAS_EQ!"=="0" (
    set "_CS_F=!_CS_V:~0,1!"
    set "_CS_FQ=!_CS_F!"
    call :CLEAN_INPUT _CS_FQ
    if defined _CS_F if not defined _CS_FQ set "_CS_V=call !_CS_V!"
    <nul set /p "=!_CS_V!" > "%CLIP_TMP%"
) else if defined PS_EXE (
    "!PS_EXE!" -NoProfile -Command "Set-Clipboard -Value $env:_CS_V" >nul 2>&1
    if not errorlevel 1 (
        del /f /q "%CLIP_TMP%" >nul 2>&1
        set "_CS_V="
        set "CLIP_MSG=[COPIED] !_CS_LBL! [no trailing newline]"
        goto :eof
    )
)
if "%HAS_CLIP%"=="1" (
    "%CLIP_EXE%" < "%CLIP_TMP%"
    del /f /q "%CLIP_TMP%" >nul 2>&1
    if "!_HAS_EQ!"=="0" (
        set "CLIP_MSG=[COPIED] !_CS_LBL! [no trailing newline]"
    ) else (
        set "CLIP_MSG=[COPIED] !_CS_LBL! [with newline - contains =]"
    )
) else (
    copy /y "%CLIP_TMP%" "!EXPORT_FILE!" >nul 2>&1
    del /f /q "%CLIP_TMP%" >nul 2>&1
    set "_X_NOTE= [clip.exe unavailable in WinPE]"
    if "%IS_WINPE%"=="1" if /i "!EXPORT_FILE:~0,2!"=="X:" set "_X_NOTE= [RAM X: - copy off X: before reboot]"
    set "CLIP_MSG=[SAVED] !EXPORT_FILE!!_X_NOTE!"
)
set "_CS_V="
goto :eof

:COPY_FILE_CLIP
:: %1 = file path, %2 = label
set "_CF_P=%~1"
set "_CF_L=%~2"
if not exist "!_CF_P!" goto :eof
if "%HAS_CLIP%"=="1" (
    "%CLIP_EXE%" < "!_CF_P!"
    set "CLIP_MSG=[COPIED] !_CF_L! [multi-line script copied to clipboard]"
) else (
    copy /y "!_CF_P!" "!DP_EXPORT_FILE!" >nul 2>&1
    set "_X_NOTE= [clip.exe unavailable in WinPE]"
    if "%IS_WINPE%"=="1" if /i "!DP_EXPORT_FILE:~0,2!"=="X:" set "_X_NOTE= [RAM X: - copy off X: before reboot]"
    set "CLIP_MSG=[SAVED] !DP_EXPORT_FILE!!_X_NOTE!"
)
goto :eof

:COPY_PIPELINE_CMDS
call :BUILD_INSTALL_CMDS
if "%HAS_CLIP%"=="1" (
    call :WRITE_PIPELINE_TEMP "%CLIP_TMP%"
    "%CLIP_EXE%" < "%CLIP_TMP%"
    del /f /q "%CLIP_TMP%" >nul 2>&1
    set "CLIP_MSG=[COPIED] Full Step 9 pipeline [admin commands - no password included]."
) else (
    call :WRITE_PIPELINE_TEMP "!EXPORT_FILE!"
    set "_X_NOTE= [clip.exe unavailable in WinPE]"
    if "%IS_WINPE%"=="1" if /i "!EXPORT_FILE:~0,2!"=="X:" set "_X_NOTE= [RAM X: - copy off X: before reboot]"
    set "CLIP_MSG=[SAVED] !EXPORT_FILE!!_X_NOTE!"
)
goto :eof

:WRITE_PIPELINE_TEMP
set "_WP_OUT=%~1"
set "_WP_TMP=!_WP_OUT!.tmp"
set "_WP_UTF8=%CP_CHANGED%"
set "_PT=!TARGET_DRV!"
set "_HAS_REAL_TGT=1"
if not defined _PT (
    set "_PT=%%TGT%%"
    set "_HAS_REAL_TGT=0"
)
set "_HAS_REAL_IMG=1"
if not defined IMG_PATH set "_HAS_REAL_IMG=0"
set "_HAS_REAL_IDX=1"
if not defined WIM_INDEX set "_HAS_REAL_IDX=0"

set "_ARCH=amd64"
if /i "!OOBE_ARCH!"=="arm64" (
    set "_ARCH=arm64"
) else if /i "!OOBE_ARCH!"=="AUTO" (
    if defined TARGET_DRV if exist "!TARGET_DRV!\Windows\System32\xtajit64.dll" (
        set "_ARCH=arm64"
    ) else if defined TARGET_DRV if exist "!TARGET_DRV!\Windows\SysArm32\" (
        set "_ARCH=arm64"
    ) else if defined TARGET_DRV if exist "!TARGET_DRV!\Windows\SysWOW64\" (
        set "_ARCH=amd64"
    ) else if exist "!TARGET_DRV!\Windows\System32\ntoskrnl.exe" (
        set "_ARCH=x86"
    ) else if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" (
        set "_ARCH=arm64"
    )
)

set "_EXP_FL=0"
if defined OOBE_FIRSTLOGON if exist "!OOBE_FIRSTLOGON!" set "_EXP_FL=1"

set "_EXP_APPLY=!PREV_APPLY!"
set "_EXP_DRV=!PREV_DRV!"
set "_EXP_BCD=!PREV_BCD!"
if "!_HAS_REAL_IMG!"=="0" (
    set "_EXP_APPLY=!_EXP_APPLY:[IMAGE]=%%IMG%%!"
)
if "!_HAS_REAL_IDX!"=="0" (
    set "_EXP_APPLY=!_EXP_APPLY:[INDEX]=%%IDX%%!"
)
if "!_HAS_REAL_TGT!"=="0" (
    set "_EXP_APPLY=!_EXP_APPLY:[TARGET]=%%TGT%%!"
    if defined PREV_DRV set "_EXP_DRV=!_EXP_DRV:[TARGET]=%%TGT%%!"
    if defined PREV_BCD set "_EXP_BCD=!_EXP_BCD:[TARGET]=%%TGT%%!"
)

:: Switch to DisableDelayedExpansion so ! and ^ write cleanly in a single pass
setlocal DisableDelayedExpansion
>"%_WP_TMP%" echo @echo off
>>"%_WP_TMP%" echo setlocal EnableExtensions EnableDelayedExpansion
if "%_WP_UTF8%"=="1" (
    >>"%_WP_TMP%" echo if exist "%%SystemRoot%%\System32\chcp.com" "%%SystemRoot%%\System32\chcp.com" 65001 ^>nul 2^>^&1
)
>>"%_WP_TMP%" echo :: DISM Windows Installer v%APP_VER% - Generated Command Plan
>>"%_WP_TMP%" echo :: [SECURITY] Contains privileged admin deployment commands; delete after use.
>>"%_WP_TMP%" echo ::            For managed enterprise devices use LAPS / CSP instead.
>>"%_WP_TMP%" echo set "_ADM=1"
>>"%_WP_TMP%" echo "%%SystemRoot%%\System32\reg.exe" query "HKLM\SYSTEM\CurrentControlSet\Control\MiniNT" ^>nul 2^>^&1 ^|^| ^(
>>"%_WP_TMP%" echo     if exist "%%SystemRoot%%\System32\fltmc.exe" ^(
>>"%_WP_TMP%" echo         "%%SystemRoot%%\System32\fltmc.exe" ^>nul 2^>^&1 ^|^| ^(
>>"%_WP_TMP%" echo             "%%SystemRoot%%\System32\net.exe" session ^>nul 2^>^&1 ^|^| set "_ADM=0"
>>"%_WP_TMP%" echo         ^)
>>"%_WP_TMP%" echo     ^) else ^(
>>"%_WP_TMP%" echo         "%%SystemRoot%%\System32\net.exe" session ^>nul 2^>^&1 ^|^| set "_ADM=0"
>>"%_WP_TMP%" echo     ^)
>>"%_WP_TMP%" echo ^)
>>"%_WP_TMP%" echo if "%%_ADM%%"=="0" ^(
>>"%_WP_TMP%" echo     echo [ERROR] Right-click this file and Run as administrator.
>>"%_WP_TMP%" echo     pause
>>"%_WP_TMP%" echo     exit /b 1
>>"%_WP_TMP%" echo ^)
if "%_HAS_REAL_IMG%"=="0" (
    >>"%_WP_TMP%" echo set "IMG=[EDIT_IMAGE_PATH]"
    >>"%_WP_TMP%" echo if not exist "%%IMG%%" ^(
    >>"%_WP_TMP%" echo     echo [ERROR] Edit IMG in this script before running.
    >>"%_WP_TMP%" echo     pause
    >>"%_WP_TMP%" echo     exit /b 1
    >>"%_WP_TMP%" echo ^)
)
if "%_HAS_REAL_IDX%"=="0" (
    >>"%_WP_TMP%" echo set "IDX=[EDIT_INDEX]"
    >>"%_WP_TMP%" echo if "%%IDX%%"=="[EDIT_INDEX]" ^(
    >>"%_WP_TMP%" echo     echo [ERROR] Edit IDX in this script before running.
    >>"%_WP_TMP%" echo     pause
    >>"%_WP_TMP%" echo     exit /b 1
    >>"%_WP_TMP%" echo ^)
)
if "%_HAS_REAL_TGT%"=="0" (
    >>"%_WP_TMP%" echo set "TGT=[EDIT_TARGET_DRIVE]"
    >>"%_WP_TMP%" echo if not exist "%%TGT%%\" ^(
    >>"%_WP_TMP%" echo     echo [ERROR] Edit TGT in this script before running.
    >>"%_WP_TMP%" echo     pause
    >>"%_WP_TMP%" echo     exit /b 1
    >>"%_WP_TMP%" echo ^)
)
>>"%_WP_TMP%" echo if /i "%_PT%"=="%%SystemDrive%%" ^(echo [BLOCKED] Cannot target running Windows drive. ^& pause ^& exit /b 1^)
>>"%_WP_TMP%" echo if /i "%_PT%"=="X:" ^(echo [BLOCKED] Cannot target WinPE RAM drive X:. ^& pause ^& exit /b 1^)
>>"%_WP_TMP%" echo call :PLAN_GET_FS %_PT% _PLAN_FS
>>"%_WP_TMP%" echo if /i not "!_PLAN_FS!"=="NTFS" ^(
>>"%_WP_TMP%" echo     if /i "!_PLAN_FS!"=="UNKNOWN" ^(
>>"%_WP_TMP%" echo         echo [WARNING] Could not verify filesystem of %_PT% [Detected: !_PLAN_FS!].
>>"%_WP_TMP%" echo         set "_FORCE_FS="
>>"%_WP_TMP%" echo         set /p "_FORCE_FS=Type FORCE-NTFS only if %_PT% is really NTFS [Enter cancels]: "
>>"%_WP_TMP%" echo         if /i not "!_FORCE_FS!"=="FORCE-NTFS" ^(pause ^& exit /b 1^)
>>"%_WP_TMP%" echo     ^) else ^(
>>"%_WP_TMP%" echo         echo [BLOCKED] Target drive %_PT% is NOT NTFS [Detected: !_PLAN_FS!].
>>"%_WP_TMP%" echo         pause
>>"%_WP_TMP%" echo         exit /b 1
>>"%_WP_TMP%" echo     ^)
>>"%_WP_TMP%" echo ^)
>>"%_WP_TMP%" echo echo ============================================================================
>>"%_WP_TMP%" echo echo  Target Drive Inspection [%_PT%]:
>>"%_WP_TMP%" echo vol %_PT%
>>"%_WP_TMP%" echo dir "%_PT%\"
>>"%_WP_TMP%" echo echo ============================================================================
>>"%_WP_TMP%" echo set "_CONF_WORD=YES-%_PT:~0,1%"
>>"%_WP_TMP%" echo if "%_HAS_REAL_TGT%"=="0" set "_CONF_WORD=YES"
>>"%_WP_TMP%" echo if exist "%_PT%\Windows\" ^(
>>"%_WP_TMP%" echo     echo [WARNING] Existing \Windows folder detected on %_PT%.
>>"%_WP_TMP%" echo     set "_CONF_WORD=OVERWRITE"
>>"%_WP_TMP%" echo ^)
>>"%_WP_TMP%" echo set "PLAN_CONF="
>>"%_WP_TMP%" echo set /p "PLAN_CONF=Type !_CONF_WORD! to apply image to %_PT% [Enter cancels]: "
>>"%_WP_TMP%" echo if /i not "!PLAN_CONF!"=="!_CONF_WORD!" exit /b 0
>>"%_WP_TMP%" echo set "WARN_STEPS="
>>"%_WP_TMP%" echo.
>>"%_WP_TMP%" echo :: [Step 1] Apply Windows Image
setlocal EnableDelayedExpansion
>>"!_WP_TMP!" echo !_EXP_APPLY!
endlocal
>>"%_WP_TMP%" echo if errorlevel 1 ^(echo [ERROR] DISM /Apply-Image failed. ^& pause ^& exit /b 1^)
if defined PREV_DRV (
    >>"%_WP_TMP%" echo.
    >>"%_WP_TMP%" echo :: [Step 2] Inject Offline Drivers
    setlocal EnableDelayedExpansion
    >>"!_WP_TMP!" echo !_EXP_DRV!
    endlocal
    >>"%_WP_TMP%" echo if errorlevel 1 set "WARN_STEPS=!WARN_STEPS! [Step2:Add-Driver]"
)
if "%SKIP_OOBE%"=="Y" (
    >>"%_WP_TMP%" echo.
    >>"%_WP_TMP%" echo :: [Step 3] OOBE Bypass [unattend.xml + Auto Self-Cleanup + Legacy BypassNRO]
    >>"%_WP_TMP%" echo if not exist "%_PT%\Windows\Panther\" mkdir "%_PT%\Windows\Panther"
    if "%_EXP_FL%"=="1" (
        >>"%_WP_TMP%" echo if not exist "%_PT%\Windows\Setup\Scripts\" mkdir "%_PT%\Windows\Setup\Scripts"
        setlocal EnableDelayedExpansion
        >>"!_WP_TMP!" echo copy /y "!OOBE_FIRSTLOGON!" "!_PT!\Windows\Setup\Scripts\FirstLogon.cmd"
        endlocal
    )
    >>"%_WP_TMP%" echo ^>"%_PT%\Windows\Panther\unattend.xml" echo ^^^<?xml version="1.0" encoding="utf-8"?^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo ^^^<unattend xmlns="urn:schemas-microsoft-com:unattend"^^^>
    if defined OOBE_COMPNAME (
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo   ^^^<settings pass="specialize"^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo     ^^^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="%_ARCH%" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo       ^^^<ComputerName^^^>%OOBE_COMPNAME%^^^</ComputerName^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo     ^^^</component^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo   ^^^</settings^^^>
    )
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo   ^^^<settings pass="oobeSystem"^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo     ^^^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="%_ARCH%" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo       ^^^<OOBE^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^<HideEULAPage^^^>true^^^</HideEULAPage^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^<HideLocalAccountScreen^^^>false^^^</HideLocalAccountScreen^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^<HideOnlineAccountScreens^^^>true^^^</HideOnlineAccountScreens^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^<HideWirelessSetupInOOBE^^^>true^^^</HideWirelessSetupInOOBE^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^<ProtectYourPC^^^>3^^^</ProtectYourPC^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo       ^^^</OOBE^^^>
    if /i "%OOBE_MODE%"=="USER" (
        if defined OOBE_PASS (
            >>"%_WP_TMP%" echo set "USER_PASS="
            >>"%_WP_TMP%" echo set /p "USER_PASS=Enter password for local account [%OOBE_USER%] [A-Z 0-9 _ - . @ # +, Enter for blank]: "
            >>"%_WP_TMP%" echo if defined USER_PASS set "USER_PASS=!USER_PASS:"=!"
            >>"%_WP_TMP%" echo if defined USER_PASS ^(
            >>"%_WP_TMP%" echo     set "_UP_BAD="
            >>"%_WP_TMP%" echo     for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-.@#+" %%%%A in ^("A!USER_PASS!"^) do set "_UP_BAD=1"
            >>"%_WP_TMP%" echo     if defined _UP_BAD ^(echo [ERROR] Unsupported characters in password. ^& pause ^& exit /b 1^)
            >>"%_WP_TMP%" echo ^) else ^(
            >>"%_WP_TMP%" echo     set "_BL_OK="
            >>"%_WP_TMP%" echo     set /p "_BL_OK=Create local Administrator account [%OOBE_USER%] with BLANK password? [Y/N]: "
            >>"%_WP_TMP%" echo     if /i not "!_BL_OK!"=="Y" exit /b 1
            >>"%_WP_TMP%" echo ^)
        )
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo       ^^^<UserAccounts^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^<LocalAccounts^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo           ^^^<LocalAccount wcm:action="add"^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo             ^^^<Name^^^>%OOBE_USER%^^^</Name^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo             ^^^<DisplayName^^^>%OOBE_USER%^^^</DisplayName^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo             ^^^<Group^^^>Administrators^^^</Group^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo             ^^^<Password^^^>
        if defined OOBE_PASS (
            >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo               ^^^<Value^^^>!USER_PASS!^^^</Value^^^>
        ) else (
            >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo               ^^^<Value^^^>^^^</Value^^^>
        )
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo               ^^^<PlainText^^^>true^^^</PlainText^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo             ^^^</Password^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo           ^^^</LocalAccount^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^</LocalAccounts^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo       ^^^</UserAccounts^^^>
        if defined OOBE_PASS (
            >>"%_WP_TMP%" echo set "USER_PASS="
            >>"%_WP_TMP%" echo set "_UP_BAD="
        )
    )
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo       ^^^<FirstLogonCommands^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^<SynchronousCommand wcm:action="add"^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo           ^^^<Order^^^>1^^^</Order^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo           ^^^<Description^^^>Cleanup unattend.xml [security]^^^</Description^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo           ^^^<CommandLine^^^>cmd.exe /c del /f /q "%%%%WINDIR%%%%\Panther\unattend.xml"^^^</CommandLine^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^</SynchronousCommand^^^>
    if "%_EXP_FL%"=="1" (
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^<SynchronousCommand wcm:action="add"^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo           ^^^<Order^^^>2^^^</Order^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo           ^^^<Description^^^>Custom Post-Install Script^^^</Description^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo           ^^^<CommandLine^^^>cmd.exe /c "%%%%SystemRoot%%%%\Setup\Scripts\FirstLogon.cmd"^^^</CommandLine^^^>
        >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo         ^^^</SynchronousCommand^^^>
    )
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo       ^^^</FirstLogonCommands^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo     ^^^</component^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo   ^^^</settings^^^>
    >>"%_WP_TMP%" echo ^>^>"%_PT%\Windows\Panther\unattend.xml" echo ^^^</unattend^^^>
    >>"%_WP_TMP%" echo "%%SystemRoot%%\System32\reg.exe" load HKLM\DW_PLAN_SW "%_PT%\Windows\System32\config\SOFTWARE"
    >>"%_WP_TMP%" echo if not errorlevel 1 ^(
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SW\Microsoft\Windows\CurrentVersion\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" unload HKLM\DW_PLAN_SW
    >>"%_WP_TMP%" echo ^) else ^(
    >>"%_WP_TMP%" echo     set "WARN_STEPS=!WARN_STEPS! [Step3:BypassNRO]"
    >>"%_WP_TMP%" echo ^)
)
if "%NO_BITLOCKER%"=="Y" (
    >>"%_WP_TMP%" echo.
    >>"%_WP_TMP%" echo :: [Step 4] Disable Auto BitLocker [Dynamic ControlSet - Zero Pipe]
    >>"%_WP_TMP%" echo "%%SystemRoot%%\System32\reg.exe" load HKLM\DW_PLAN_SYS "%_PT%\Windows\System32\config\SYSTEM"
    >>"%_WP_TMP%" echo if not errorlevel 1 ^(
    >>"%_WP_TMP%" echo     set "CS=ControlSet001"
    >>"%_WP_TMP%" echo     for /f "tokens=1,3" %%%%A in ^('"%%SystemRoot%%\System32\reg.exe" query "HKLM\DW_PLAN_SYS\Select" /v Current 2^^^>nul'^) do ^(
    >>"%_WP_TMP%" echo         if /i "%%%%A"=="Current" ^(
    >>"%_WP_TMP%" echo             if /i "%%%%B"=="0x2" set "CS=ControlSet002"
    >>"%_WP_TMP%" echo             if /i "%%%%B"=="0x3" set "CS=ControlSet003"
    >>"%_WP_TMP%" echo         ^)
    >>"%_WP_TMP%" echo     ^)
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SYS\!CS!\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d 1 /f
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" unload HKLM\DW_PLAN_SYS
    >>"%_WP_TMP%" echo ^) else ^(
    >>"%_WP_TMP%" echo     set "WARN_STEPS=!WARN_STEPS! [Step4:BitLocker]"
    >>"%_WP_TMP%" echo ^)
)
if "%NO_ADS%"=="Y" (
    >>"%_WP_TMP%" echo.
    >>"%_WP_TMP%" echo :: [Step 5] Disable Consumer Features, Telemetry and DiagTrack
    >>"%_WP_TMP%" echo "%%SystemRoot%%\System32\reg.exe" load HKLM\DW_PLAN_SW "%_PT%\Windows\System32\config\SOFTWARE"
    >>"%_WP_TMP%" echo if not errorlevel 1 ^(
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SW\Policies\Microsoft\Windows\CloudContent" /v DisableWindowsConsumerFeatures /t REG_DWORD /d 1 /f
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SW\Policies\Microsoft\Windows\DataCollection" /v AllowTelemetry /t REG_DWORD /d 0 /f
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" unload HKLM\DW_PLAN_SW
    >>"%_WP_TMP%" echo ^) else ^(
    >>"%_WP_TMP%" echo     set "WARN_STEPS=!WARN_STEPS! [Step5:AdsSW]"
    >>"%_WP_TMP%" echo ^)
    >>"%_WP_TMP%" echo "%%SystemRoot%%\System32\reg.exe" load HKLM\DW_PLAN_SYS "%_PT%\Windows\System32\config\SYSTEM"
    >>"%_WP_TMP%" echo if not errorlevel 1 ^(
    >>"%_WP_TMP%" echo     set "CS=ControlSet001"
    >>"%_WP_TMP%" echo     for /f "tokens=1,3" %%%%A in ^('"%%SystemRoot%%\System32\reg.exe" query "HKLM\DW_PLAN_SYS\Select" /v Current 2^^^>nul'^) do ^(
    >>"%_WP_TMP%" echo         if /i "%%%%A"=="Current" ^(
    >>"%_WP_TMP%" echo             if /i "%%%%B"=="0x2" set "CS=ControlSet002"
    >>"%_WP_TMP%" echo             if /i "%%%%B"=="0x3" set "CS=ControlSet003"
    >>"%_WP_TMP%" echo         ^)
    >>"%_WP_TMP%" echo     ^)
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SYS\!CS!\Services\DiagTrack" /v Start /t REG_DWORD /d 4 /f
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SYS\!CS!\Services\dmwappushservice" /v Start /t REG_DWORD /d 4 /f
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" unload HKLM\DW_PLAN_SYS
    >>"%_WP_TMP%" echo ^) else ^(
    >>"%_WP_TMP%" echo     set "WARN_STEPS=!WARN_STEPS! [Step5:DiagTrack]"
    >>"%_WP_TMP%" echo ^)
)
if "%DEBLOAT_APPX%"=="Y" (
    >>"%_WP_TMP%" echo.
    >>"%_WP_TMP%" echo :: [Step 6] Provisioned Appx Packages [Batch preset removal runs inside DismWinInstaller.cmd]
    >>"%_WP_TMP%" echo "%%SystemRoot%%\System32\dism.exe" /English /Image:%_PT%\ /Get-ProvisionedAppxPackages
)
if "%WTG_MODE%"=="Y" (
    >>"%_WP_TMP%" echo.
    >>"%_WP_TMP%" echo :: [Step 7] Windows To Go Registry Tweaks [Dynamic ControlSet - Zero Pipe]
    >>"%_WP_TMP%" echo "%%SystemRoot%%\System32\reg.exe" load HKLM\DW_PLAN_SYS "%_PT%\Windows\System32\config\SYSTEM"
    >>"%_WP_TMP%" echo if not errorlevel 1 ^(
    >>"%_WP_TMP%" echo     set "CS=ControlSet001"
    >>"%_WP_TMP%" echo     for /f "tokens=1,3" %%%%A in ^('"%%SystemRoot%%\System32\reg.exe" query "HKLM\DW_PLAN_SYS\Select" /v Current 2^^^>nul'^) do ^(
    >>"%_WP_TMP%" echo         if /i "%%%%A"=="Current" ^(
    >>"%_WP_TMP%" echo             if /i "%%%%B"=="0x2" set "CS=ControlSet002"
    >>"%_WP_TMP%" echo             if /i "%%%%B"=="0x3" set "CS=ControlSet003"
    >>"%_WP_TMP%" echo         ^)
    >>"%_WP_TMP%" echo     ^)
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SYS\!CS!\Control" /v PortableOperatingSystem /t REG_DWORD /d 1 /f
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SYS\!CS!\Control\Session Manager\Power" /v HiberbootEnabled /t REG_DWORD /d 0 /f
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SYS\!CS!\Control\Power" /v HibernateEnabled /t REG_DWORD /d 0 /f
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SYS\!CS!\Policies\Microsoft\PortableOperatingSystem" /v Sleep /t REG_DWORD /d 0 /f
    if "%WTG_SAN_SHIELD%"=="Y" (
        >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" add "HKLM\DW_PLAN_SYS\!CS!\Services\partmgr\Parameters" /v SanPolicy /t REG_DWORD /d 4 /f
    ) else (
        >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" delete "HKLM\DW_PLAN_SYS\!CS!\Services\partmgr\Parameters" /v SanPolicy /f ^>nul 2^>^&1
    )
    >>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\reg.exe" unload HKLM\DW_PLAN_SYS
    >>"%_WP_TMP%" echo ^) else ^(
    >>"%_WP_TMP%" echo     set "WARN_STEPS=!WARN_STEPS! [Step7:WTG]"
    >>"%_WP_TMP%" echo ^)
)
if defined PREV_BCD (
    >>"%_WP_TMP%" echo.
    >>"%_WP_TMP%" echo :: [Step 8] Create Bootloader
    setlocal EnableDelayedExpansion
    >>"!_WP_TMP!" echo !_EXP_BCD!
    endlocal
    >>"%_WP_TMP%" echo if errorlevel 1 ^(echo [ERROR] BCDBoot failed. Fix Boot/EFI drive and re-run bcdboot. ^& pause ^& exit /b 1^)
)
>>"%_WP_TMP%" echo.
>>"%_WP_TMP%" echo if defined WARN_STEPS ^(echo [COMPLETED WITH WARNINGS]!WARN_STEPS!^) else ^(echo [OK] Plan execution completed.^)
>>"%_WP_TMP%" echo pause
>>"%_WP_TMP%" echo exit /b 0
>>"%_WP_TMP%" echo.
>>"%_WP_TMP%" echo :PLAN_GET_FS
>>"%_WP_TMP%" echo :: Dual-layer locale-independent NTFS check: fsutil ntfsinfo exit code, then diskpart filesystems
>>"%_WP_TMP%" echo set "_PF_DRV=%%~1"
>>"%_WP_TMP%" echo set "%%~2=UNKNOWN"
>>"%_WP_TMP%" echo if exist "%%SystemRoot%%\System32\fsutil.exe" ^(
>>"%_WP_TMP%" echo     "%%SystemRoot%%\System32\fsutil.exe" fsinfo ntfsinfo !_PF_DRV! ^>nul 2^>^&1
>>"%_WP_TMP%" echo     if not errorlevel 1 ^(set "%%~2=NTFS" ^& goto :eof^)
>>"%_WP_TMP%" echo ^)
>>"%_WP_TMP%" echo if not exist "%%SystemRoot%%\System32\diskpart.exe" goto :eof
>>"%_WP_TMP%" echo ^> "%%TEMP%%\dw_plan_dp.txt" echo select volume !_PF_DRV:~0,1!
>>"%_WP_TMP%" echo ^>^>"%%TEMP%%\dw_plan_dp.txt" echo filesystems
>>"%_WP_TMP%" echo ^>^>"%%TEMP%%\dw_plan_dp.txt" echo exit
>>"%_WP_TMP%" echo "%%SystemRoot%%\System32\diskpart.exe" /s "%%TEMP%%\dw_plan_dp.txt" ^>"%%TEMP%%\dw_plan_fs.tmp" 2^>nul
>>"%_WP_TMP%" echo set "_PF_DONE=0"
>>"%_WP_TMP%" echo for /f "usebackq delims=" %%%%L in ^("%%TEMP%%\dw_plan_fs.tmp"^) do ^(
>>"%_WP_TMP%" echo     if "!_PF_DONE!"=="0" ^(
>>"%_WP_TMP%" echo         set "_PF_L=%%%%L"
>>"%_WP_TMP%" echo         if "!_PF_L:~0,2!"=="  " if not "!_PF_L!"=="!_PF_L::=!" ^(
>>"%_WP_TMP%" echo             set "_PF_DONE=1"
>>"%_WP_TMP%" echo             set "_PF_V=!_PF_L:*:=!"
>>"%_WP_TMP%" echo             set "_PF_V=!_PF_V: =!"
>>"%_WP_TMP%" echo             for %%%%F in ^(NTFS FAT32 FAT exFAT RAW ReFS UDF CDFS^) do if /i "!_PF_V!"=="%%%%F" set "%%~2=%%%%F"
>>"%_WP_TMP%" echo         ^)
>>"%_WP_TMP%" echo     ^)
>>"%_WP_TMP%" echo ^)
>>"%_WP_TMP%" echo del /f /q "%%TEMP%%\dw_plan_dp.txt" "%%TEMP%%\dw_plan_fs.tmp" ^>nul 2^>^&1
>>"%_WP_TMP%" echo goto :eof
endlocal
set "_WP_RC=1"
if exist "!_WP_TMP!" move /y "!_WP_TMP!" "!_WP_OUT!" >nul 2>&1
if exist "!_WP_TMP!" goto :eof
if exist "!_WP_OUT!" set "_WP_RC=0"
goto :eof

:: ============================================================================
:: GENERAL SUBROUTINES [Pure ASCII]
:: ============================================================================
:LOG_MSG
if "!READ_ONLY!"=="1" goto :eof
set "_LM=%~1"
>>"%LOG_FILE%" echo [%DATE% %TIME%] !_LM!
goto :eof

:LOG_VAR
if "!READ_ONLY!"=="1" goto :eof
>>"%LOG_FILE%" echo [%DATE% %TIME%] %~1: !%~1!
goto :eof

:CLEANUP_TMP
if "!WORK_TMP_OWNED!"=="1" (
    if exist "%WORK_TMP%\" rd /s /q "%WORK_TMP%" >nul 2>&1
) else (
    del /f /q "%DP_SCRIPT%" "%DP_OUT%" "%APPX_TMP%" "%CLIP_TMP%" "%LANG_TMP%" >nul 2>&1
)
goto :eof

:RESTORE_CP
if "!CP_CHANGED!"=="1" (
    call :IS_NUM ORIG_CP _CP_OK
    if "!_CP_OK!"=="1" if not "!ORIG_CP!"=="0" if exist "%CHCP_EXE%" "%CHCP_EXE%" !ORIG_CP! >nul 2>&1
    set "CP_CHANGED=0"
)
goto :eof

:LOAD_LANG
call :LOAD_EN_DEFAULTS
if /i "!CUR_LANG!"=="EN" (
    call :RESTORE_CP
    goto :eof
)
if not exist "%CHCP_EXE%" (
    echo [INFO] chcp.com unavailable in this WinPE; staying in English.
    set "CUR_LANG=EN"
    goto :eof
)
"%CHCP_EXE%" 65001 >nul 2>&1
if errorlevel 1 (
    echo [INFO] UTF-8 codepage [65001] not supported in this console; staying in English.
    set "CUR_LANG=EN"
    goto :eof
)
set "CP_CHANGED=1"
set "_LPFX=@@!CUR_LANG!~"
if defined FINDSTR_EXE (
    "!FINDSTR_EXE!" /l "!_LPFX!" "%~f0" > "%LANG_TMP%" 2>nul
) else (
    "!FIND_EXE!" "!_LPFX!" < "%~f0" > "%LANG_TMP%" 2>nul
)
set "_L_LOADED=0"
for /f "usebackq delims=" %%L in ("%LANG_TMP%") do (
    set "_LN=%%L"
    for %%P in ("!_LPFX!") do set "_LN=!_LN:*%%~P=!"
    set "_LN=!_LN:@@=!"
    for /f "tokens=1,* delims==" %%A in ("!_LN!") do (
        if not "%%A"=="" (
            set "L_%%A=%%B"
            set /a _L_LOADED+=1
        )
    )
)
del /f /q "%LANG_TMP%" >nul 2>&1
if not "!_L_LOADED!"=="143" (
    echo [WARNING] Incomplete language pack [!_L_LOADED!/143] [!CUR_LANG!]; reverting to English.
    set "CUR_LANG=EN"
    call :LOAD_EN_DEFAULTS
    call :RESTORE_CP
)
goto :eof

:LOAD_EN_DEFAULTS
set "L_APP_TITLE=DISM Windows Installer v0.12rc"
set "L_MODE_PE=Windows PE Setup"
set "L_MODE_WIN=Installed Windows"
set "L_CUR_CFG=Current Settings:"
set "L_S_IMG=Image"
set "L_S_IDX=Edition"
set "L_S_TGT=Target"
set "L_S_BCD=Bootloader"
set "L_S_OPT=Core"
set "L_S_TWK=Tweaks"
set "L_S_DRV=Drivers"
set "L_NOT_SET=Not set - press 1 to scan or I for ISO"
set "L_FOUND_MULTI=Multiple images found, press 1 to switch:"
set "L_M1=Scan / Select Image File [.wim / .esd / .swm]"
set "L_M2=List Editions and Select Index [DISM /Get-WimInfo]"
set "L_M3=DiskPart Disk Tools [View / Auto UEFI or MBR / Format / Mount EFI]"
set "L_M4=Set Target Drive, Bootloader and Install Options [Compact / Verify]"
set "L_M5=Driver Tools [Export from Live/Offline OS/ISO/WIM/ESD and Inject]"
set "L_M6=BCD Boot Menu Manager [Add Windows / Default / Rename / Delete]"
set "L_M7=BitLocker Control [Default: Off / Offline Reg / manage-bde]"
set "L_M8=OOBE Unattend XML [Default: Skip MSA/Wi-Fi, Manual Local User]"
set "L_MO=Optimize and Debloat [Disable Ads/Telemetry, Remove Bloatware Appx]"
set "L_MW=Windows To Go [WTG] Mode and USB Disk Prep"
set "L_MI=ISO Tools [Extract Install Image / Pack Script or Folder to ISO]"
set "L_ML=Switch Language [EN / TC / SC]"
set "L_MC=Copy Full Step 9 Commands"
set "L_M9=Start Windows Installation [or Copy / Export]"
set "L_M0=Exit"
set "L_BACK=Back to Main Menu"
set "L_DOCK_HDR=Command Dock - Last 4"
set "L_DOCK_EMPTY=(no commands executed yet)"
set "L_DOCK_NEXT=Next 9"
set "L_PREV_HDR=Command Preview"
set "L_P_OPT=Enter option:"
set "L_P_PATH=Enter or drag path:"
set "L_P_INDEX=Enter Index number [e.g. 1 or 6]:"
set "L_P_DISKNUM=Enter Disk number [e.g. 0]:"
set "L_P_VOLNUM=Enter Volume number:"
set "L_P_PARTNUM=Enter EFI Partition number [usually 1]:"
set "L_P_EFILTR=EFI drive letter [A-Z]"
set "L_P_WINLTR=Windows drive letter [A-Z]"
set "L_P_DRV=Enter drive letter [e.g. W]:"
set "L_P_WIN_DRV=Windows drive letter"
set "L_P_OUT_DIR=Output folder"
set "L_SCAN_MSG=Scanning drives for \sources\install.* and \ExtractedWIM\install.* ..."
set "L_NO_IMG_FOUND=No image found. Use Menu I for raw .iso."
set "L_P_IMG_HINT=Enter number above or drag full path [empty cancels]:"
set "L_ERR_ADMIN=[ERROR] Right-click this file and Run as administrator."
set "L_ERR_NOTFOUND=[ERROR] Not found:"
set "L_ERR_NOIMG=[ERROR] Please select a source image first."
set "L_ERR_NOIDX=[ERROR] Please select an Edition Index first."
set "L_ERR_NOTGT=[ERROR] Please set Target Drive first."
set "L_ERR_NUM=[ERROR] Input must be numeric."
set "L_ERR_LTR=[ERROR] Invalid drive letter [enter single letter A-Z, e.g. W or W:]."
set "L_ERR_GUID=[ERROR] Invalid GUID format [must be enclosed in braces, e.g. {current} or {xxxxxxxx-...}]."
set "L_ERR_TEXT=[ERROR] Input contains disallowed shell characters [& | < > ^ %%] or trailing backslash."
set "L_ERR_PATH=[ERROR] Path contains illegal chars [| < > ^ %% * ? !], UNC \\, relative drive, or ADS colon."
set "L_ERR_ISO=[ERROR] File must be a .iso image."
set "L_ERR_SCRIPT_EXT=[ERROR] FirstLogon script must be a .cmd or .bat file."
set "L_ERR_KEY=[ERROR] Invalid BitLocker recovery key format [must be 8 groups of 6 digits separated by hyphens]."
set "L_ERR_PKG_KW=[ERROR] Keyword may only contain A-Z, 0-9, dot, hyphen, and underscore."
set "L_ERR_NO_IMAPI=[ERROR] PowerShell / IMAPI2FS unavailable [run in full Windows to pack ISO]."
set "L_ERR_ISOLBL=[ERROR] Invalid ISO label [use A-Z, 0-9, _, -, max 16 chars]."
set "L_ERR_XDRV=[ERROR] WinPE RAM drive X: cannot be used."
set "L_ERR_SYSDRV=[BLOCKED] Cannot target current running Windows drive."
set "L_ERR_NOT_NTFS=[BLOCKED] Target drive must be formatted as NTFS:"
set "L_ERR_BCD_PROTECT=[BLOCKED] Protected system BCD entry cannot be deleted:"
set "L_ERR_BCD_PE_STORE=[BLOCKED] In WinPE, mount EFI in [3-5] and set target BCD in [6-6] first."
set "L_ERR_BCD_BACKUP=[ABORTED] Failed to back up BCD store; deletion cancelled for safety."
set "L_ERR_DP_TMP=[BLOCKED] Temp directory is not writable for DiskPart script execution."
set "L_ERR_FMT_PROTECT=[BLOCKED] Formatting protected volume is prohibited:"
set "L_ERR_DISK_PROTECT=[BLOCKED] Disk is protected or could not be verified safe:"
set "L_ERR_SAME_LTR=[ERROR] Boot and Windows drive letters must differ."
set "L_ERR_SAME_UEFI=[BLOCKED] Boot and Target drives cannot be identical for UEFI/ALL/WTG [use separate FAT32 EFI or BIOS mode]."
set "L_ERR_USED=[ERROR] Drive letter already in use:"
set "L_ERR_NOWIN=[ERROR] Valid Windows installation not found on that drive."
set "L_ERR_DISM_READ=[ERROR] DISM failed to read this image."
set "L_ERR_WTG_BOOT=[BLOCKED] WTG Mode requires an explicit USB Boot Drive [not AUTO]."
set "L_ERR_RESERVE_USR=[ERROR] Reserved Windows built-in account name cannot be used."
set "L_ERR_SAME_USER_COMP=[ERROR] Computer Name and Local Username cannot be identical."
set "L_WARN_WIPE=[WARNING] DiskPart clean WILL ERASE ALL DATA on the selected disk."
set "L_WARN_NOT_OSDISK=[CHECK] Verify the partitions above do NOT belong to your running Windows disk."
set "L_DP1=List Partitions of a Disk [list partition]"
set "L_DP2=Auto Partition Disk: UEFI / GPT [WIPES DISK - EFI+MSR+Win]"
set "L_DP3=Auto Partition Disk: Legacy BIOS / MBR [WIPES DISK - Active]"
set "L_DP4=Quick Format Single Volume as NTFS [Keeps other partitions]"
set "L_DP5=Mount Existing Hidden EFI Partition [Assign Letter]"
set "L_DP6=Remove Drive Letter from Volume [Hide EFI]"
set "L_DP7=Run Interactive DiskPart [Synchronized]"
set "L_TB1=Set Target Drive"
set "L_TB2=Configure BCDBoot [Boot Drive / Firmware / Keep Default]"
set "L_TB3=Toggle Compact OS [/Compact]"
set "L_TB4=Toggle Verify Image [/Verify]"
set "L_TB5=Toggle Disable Auto BitLocker on Install"
set "L_TB6=Toggle Skip OOBE MSA/Wi-Fi on Install"
set "L_TB7=Toggle Main Menu Bottom Command Dock"
set "L_TB8=Toggle Read-Only / Dry-Run Simulation Mode"
set "L_NOTE_26H2_DRV=Note [Win11 26H2+]: Prefer WHCP-signed drivers for kernel trust."
set "L_DR1=Export Drivers from Current Running Windows [/Online]"
set "L_DR2=Export Drivers from Offline Windows Drive [e.g. Old C:\]"
set "L_DR3=Export Drivers from ISO / WIM / ESD / SWM Image [incl. Driver ISO]"
set "L_DR4=Inject Drivers into Offline Windows Now [/Add-Driver]"
set "L_DR5=List Installed Third-Party Drivers [/Get-Drivers]"
set "L_DR6=Set / Clear Auto-Inject Folder for Installation"
set "L_DR7=Toggle /ForceUnsigned"
set "L_BC1=Add Installed Windows to Boot Menu [BCDBoot]"
set "L_BC2=View Current Boot Menu Entries"
set "L_BC3=Set Default OS and Menu Timeout"
set "L_BC4=Rename Boot Menu Entry [description]"
set "L_BC5=Delete Boot Menu Entry [/delete]"
set "L_BC6=Switch Target BCD Drive [/store]"
set "L_BL1=Toggle Disable Auto BitLocker on Install"
set "L_BL2=Apply/Remove PreventDeviceEncryption Policy [Offline/Live]"
set "L_BL3=View BitLocker Status [manage-bde -status]"
set "L_BL4=Unlock BitLocker Drive [Recovery Key / Password]"
set "L_BL5=Turn Off / Decrypt BitLocker [manage-bde -off]"
set "L_BL6=Suspend / Resume BitLocker Protection"
set "L_BL7=Manually Turn On BitLocker [manage-bde -on]"
set "L_OB1=Toggle Auto-Skip OOBE MSA/Wi-Fi on Install"
set "L_OB2=Switch Account Mode [PROMPT Manual / USER Auto]"
set "L_OB3=Configure Auto Account Username and Password [USER mode]"
set "L_OB4=Set / Clear Optional Computer Name"
set "L_OB5=Set / Clear Optional First-Logon Script"
set "L_OB6=Select XML Architecture [AUTO / amd64 / arm64]"
set "L_OB7=Apply unattend.xml + Legacy BypassNRO to Offline Windows Now"
set "L_OB8=Remove unattend.xml from Offline Windows"
set "L_OPT_DESC=Dism++ style privacy tweaks and pure DISM Appx debloating [No PowerShell]."
set "L_OP1=Toggle Disable Ads and Telemetry during Installation"
set "L_OP2=Toggle Remove Preset Bloatware Appx during Installation"
set "L_OP3=Apply Disable Ads and Telemetry Now [Offline or Live Windows]"
set "L_OP4=List Provisioned Appx Packages on a Windows Drive"
set "L_OP5=Remove Safe Preset Bloatware Appx Now [Keeps Store/Calc/Photos]"
set "L_OP6=Remove Provisioned Appx by Keyword [e.g. Xbox, Bing, Teams]"
set "L_WT1=Toggle Windows To Go [WTG] Mode for Installation"
set "L_WT2=Toggle Shield Host Internal Disks [SanPolicy=4]"
set "L_WT3=Prep USB Disk: MBR Dual-Boot [300MB FAT32 Active + NTFS, UEFI+BIOS]"
set "L_WT4=Prep USB Disk: GPT Pure UEFI [260MB EFI + MSR + NTFS, 2TB+ SSD]"
set "L_WT5=Apply WTG Registry Tweaks to an Existing Offline Windows Now"
set "L_IS1=Extract Install Image from ISO [Native Mount / 7-Zip]"
set "L_IS2=Pack This Tool to ISO [DismWinTools.iso + Optional Drivers/Scripts]"
set "L_IS3=Pack Any Folder to Standard Data ISO [IMAPI2FS, No Admin]"
set "L_IS4=Build Bootable Windows ISO [UEFI+BIOS, requires oscdimg.exe]"
set "L_DONE_INSTALL=All installation steps completed. Reboot and remove install media."
goto :eof

:CHECK_OFFLINE_HIBER
:: %1 = offline Windows drive [e.g. W:], %2 = out flag [1=proceed, 0=cancel]
set "%~2=1"
if "!READ_ONLY!"=="1" goto :eof
set "_HB_D=%~1"
if not exist "!_HB_D!\hiberfil.sys" goto :eof
echo [WARNING] !_HB_D!\hiberfil.sys detected [Windows Fast Startup / Hibernation enabled].
echo           Modifying an offline OS that was hibernated can cause registry or data corruption.
echo           Ensure that OS performed a full shutdown [powercfg -h off / Restart] before continuing.
call :ASK _HB_C "Type HIBER-OK to continue anyway [Enter cancels]: "
call :CONFIRM_EQ _HB_C "HIBER-OK" _HB_OK2
if "!_HB_OK2!"=="0" set "%~2=0"
goto :eof

:REFRESH_BCD_HOST_FLAG
set "BCD_STORE_IS_HOST=0"
if "%IS_WINPE%"=="1" goto :eof
if not defined BCD_STORE (
    set "BCD_STORE_IS_HOST=1"
    goto :eof
)
if not defined PS_EXE (
    set "BCD_STORE_IS_HOST=1"
    goto :eof
)
set "_BS_LTR=!BCD_STORE:~0,1!"
"!PS_EXE!" -NoProfile -Command "try { $d = Get-Partition -DriveLetter '!_BS_LTR!' -ErrorAction Stop | Get-Disk -ErrorAction Stop; if ($d.IsSystem -or $d.IsBoot) { exit 2 } else { exit 0 } } catch { exit 2 }" >nul 2>&1
if errorlevel 2 set "BCD_STORE_IS_HOST=1"
goto :eof

:PICK_WRITABLE_PE_DRV
:: Finds first writable non-X:, non-image, non-target drive in WinPE
set "%~1="
for %%D in (D E F G H I J K L M N O P Q R S T U V W Y Z C) do (
    if not defined %~1 if exist "%%D:\" (
        set "_PW_SKIP=0"
        if defined IMG_PATH if /i "%%D:"=="!IMG_PATH:~0,2!" set "_PW_SKIP=1"
        if defined IMG_ISO_DRV if /i "%%D:"=="!IMG_ISO_DRV!" set "_PW_SKIP=1"
        if defined TARGET_DRV if /i "%%D:"=="!TARGET_DRV!" set "_PW_SKIP=1"
        if "!_PW_SKIP!"=="0" (
            set "_PW_T=%%D:\._dism_pw_!SESSION_ID!.tmp"
            (echo. > "!_PW_T!") 2>nul && (
                del /f /q "!_PW_T!" >nul 2>&1
                set "%~1=%%D:"
            )
        )
    )
)
goto :eof

:CONFIRM_PORTABLE_7Z
set "%~1=1"
if not "!SEVENZ_PORTABLE!"=="1" goto :eof
if "!SEVENZ_CONFIRMED!"=="1" goto :eof
echo [SECURITY] About to execute portable 7-Zip binary from script folder:
echo            "!SEVENZ!"
call :ASK _P7_C "Trust and run this portable 7z.exe? [Y/N, default N]: "
call :CLEAN_INPUT _P7_C
if /i "!_P7_C!"=="Y" (
    set "SEVENZ_CONFIRMED=1"
) else (
    set "%~1=0"
)
goto :eof

:CONFIRM_PORTABLE_OSCDIMG
set "%~1=1"
if not "!OSCDIMG_PORTABLE!"=="1" goto :eof
if "!OSCDIMG_CONFIRMED!"=="1" goto :eof
echo [SECURITY] About to execute portable oscdimg.exe binary from script folder:
echo            "!OSCDIMG!"
call :ASK _PO_C "Trust and run this portable oscdimg.exe? [Y/N, default N]: "
call :CLEAN_INPUT _PO_C
if /i "!_PO_C!"=="Y" (
    set "OSCDIMG_CONFIRMED=1"
) else (
    set "%~1=0"
)
goto :eof

:PREP_PE_SCRATCH
:: %1 = target NTFS drive [e.g. W:], %2 = out DISM switch var, %3 = out folder var
set "%~2="
set "%~3="
if "%IS_WINPE%"=="0" goto :eof
if "!READ_ONLY!"=="1" goto :eof
set "_PS_D=%~1"
if not defined _PS_D goto :eof
if /i "!_PS_D!"=="X:" goto :eof
if not exist "!_PS_D!\" goto :eof
set "_PS_DIR=!_PS_D!\$DismScr_!SESSION_ID!_!RANDOM!"
if exist "!_PS_DIR!\" goto :eof
mkdir "!_PS_DIR!" >nul 2>&1
if exist "!_PS_DIR!\" (
    set "%~2=/ScratchDir:"!_PS_DIR!""
    set "%~3=!_PS_DIR!"
)
goto :eof

:CLEAN_PE_SCRATCH
set "_CS_DIR=!%~1!"
if defined _CS_DIR if exist "!_CS_DIR!\" rd /s /q "!_CS_DIR!" >nul 2>&1
set "%~1="
goto :eof

:RUN_IMAPI_ISO
:: %1 = source folder, %2 = output .iso path, %3 = volume label
set "_ISO_SRC=%~1"
set "_ISO_OUT=%~2"
set "_ISO_LBL=%~3"
set "_PS_MK=%WORK_TMP%\dism_mkiso_!SESSION_ID!.ps1"
set "_MK_SUM=pack-iso [!_ISO_SRC!] to [!_ISO_OUT!] [!_ISO_LBL!]"

if "!IS_ADMIN!"=="1" if "!READ_ONLY!"=="1" (
    echo [DRY-RUN] !_MK_SUM!
    call :PUSH_CMD _MK_SUM RO
    set "_ISO_SRC="
    set "_ISO_OUT="
    set "_ISO_LBL="
    goto :eof
)

if "!WORK_TMP_OWNED!"=="0" (
    echo [ERROR] Refusing to write PowerShell script in shared TEMP directory.
    set "_ISO_SRC="
    set "_ISO_OUT="
    set "_ISO_LBL="
    goto :eof
)

echo [CMD] !_MK_SUM!
if "!READ_ONLY!"=="0" >>"%LOG_FILE%" echo [%DATE% %TIME%] CMD: !_MK_SUM!
echo Building ISO via Windows IMAPI2FS [no admin / no third-party tools]...

>"!_PS_MK!" echo $ErrorActionPreference = 'Stop'
>>"!_PS_MK!" echo $cs = @'
>>"!_PS_MK!" echo using System;
>>"!_PS_MK!" echo using System.IO;
>>"!_PS_MK!" echo using System.Runtime.InteropServices;
>>"!_PS_MK!" echo using System.Runtime.InteropServices.ComTypes;
>>"!_PS_MK!" echo public class DismIsoWriter {
>>"!_PS_MK!" echo   public static void Write(object comStream, string outPath) {
>>"!_PS_MK!" echo     IStream src = (IStream)comStream;
>>"!_PS_MK!" echo     byte[] buf = new byte[1048576];
>>"!_PS_MK!" echo     IntPtr ptr = Marshal.AllocCoTaskMem(4);
>>"!_PS_MK!" echo     try {
>>"!_PS_MK!" echo       using (FileStream fs = new FileStream(outPath, FileMode.Create, FileAccess.Write)) {
>>"!_PS_MK!" echo         while (true) {
>>"!_PS_MK!" echo           src.Read(buf, buf.Length, ptr);
>>"!_PS_MK!" echo           int n = Marshal.ReadInt32(ptr);
>>"!_PS_MK!" echo           if (n == 0) break;
>>"!_PS_MK!" echo           fs.Write(buf, 0, n);
>>"!_PS_MK!" echo         }
>>"!_PS_MK!" echo       }
>>"!_PS_MK!" echo     } finally {
>>"!_PS_MK!" echo       Marshal.FreeCoTaskMem(ptr);
>>"!_PS_MK!" echo       Marshal.ReleaseComObject(src);
>>"!_PS_MK!" echo     }
>>"!_PS_MK!" echo   }
>>"!_PS_MK!" echo }
>>"!_PS_MK!" echo '@
>>"!_PS_MK!" echo $tmp = $null
>>"!_PS_MK!" echo $fsi = $null
>>"!_PS_MK!" echo $res = $null
>>"!_PS_MK!" echo try {
>>"!_PS_MK!" echo   $src = [IO.Path]::GetFullPath($env:_ISO_SRC).TrimEnd('\')
>>"!_PS_MK!" echo   if ($src.Length -eq 2 -and $src[1] -eq ':') { $src = $src + '\' }
>>"!_PS_MK!" echo   $out = [IO.Path]::GetFullPath($env:_ISO_OUT)
>>"!_PS_MK!" echo   $lbl = $env:_ISO_LBL.ToUpperInvariant()
>>"!_PS_MK!" echo   if (-not (Test-Path -LiteralPath $src -PathType Container)) { throw 'Source folder not found.' }
>>"!_PS_MK!" echo   $srcPfx = $src.TrimEnd('\') + '\'
>>"!_PS_MK!" echo   if ($out.StartsWith($srcPfx, [StringComparison]::OrdinalIgnoreCase)) { throw 'Output ISO cannot be inside the source folder.' }
>>"!_PS_MK!" echo   $outDir = [IO.Path]::GetDirectoryName($out)
>>"!_PS_MK!" echo   if ($outDir -and -not (Test-Path -LiteralPath $outDir)) { [void][IO.Directory]::CreateDirectory($outDir) }
>>"!_PS_MK!" echo   $needUdf = $false
>>"!_PS_MK!" echo   $fileCount = 0
>>"!_PS_MK!" echo   $totalBytes = [int64]0
>>"!_PS_MK!" echo   $blocked = New-Object System.Collections.Generic.List[string]
>>"!_PS_MK!" echo   $baseDepth = ($src.TrimEnd('\').Split('\')).Count
>>"!_PS_MK!" echo   $stack = New-Object System.Collections.Stack
>>"!_PS_MK!" echo   $stack.Push($src)
>>"!_PS_MK!" echo   while ($stack.Count -gt 0) {
>>"!_PS_MK!" echo     $cur = $stack.Pop()
>>"!_PS_MK!" echo     try {
>>"!_PS_MK!" echo       foreach ($f in [IO.Directory]::EnumerateFiles($cur)) {
>>"!_PS_MK!" echo         $fi = [IO.FileInfo]$f
>>"!_PS_MK!" echo         if ($fi.Attributes -band [IO.FileAttributes]::ReparsePoint) {
>>"!_PS_MK!" echo           [void]$blocked.Add('[FileSymlink] ' + $f)
>>"!_PS_MK!" echo           continue
>>"!_PS_MK!" echo         }
>>"!_PS_MK!" echo         $fileCount++
>>"!_PS_MK!" echo         $totalBytes += $fi.Length
>>"!_PS_MK!" echo         if ($fi.Length -ge 4294967295 -or $fi.Name.Length -gt 64) { $needUdf = $true }
>>"!_PS_MK!" echo       }
>>"!_PS_MK!" echo       foreach ($d in [IO.Directory]::EnumerateDirectories($cur)) {
>>"!_PS_MK!" echo         $di = [IO.DirectoryInfo]$d
>>"!_PS_MK!" echo         if ($di.Attributes -band [IO.FileAttributes]::ReparsePoint) {
>>"!_PS_MK!" echo           [void]$blocked.Add('[Junction/Symlink] ' + $d)
>>"!_PS_MK!" echo           continue
>>"!_PS_MK!" echo         }
>>"!_PS_MK!" echo         $depth = ($d.TrimEnd('\').Split('\')).Count - $baseDepth
>>"!_PS_MK!" echo         if ($depth -ge 8 -or $di.Name.Length -gt 64) { $needUdf = $true }
>>"!_PS_MK!" echo         $stack.Push($d)
>>"!_PS_MK!" echo       }
>>"!_PS_MK!" echo     } catch [System.UnauthorizedAccessException] {
>>"!_PS_MK!" echo       [void]$blocked.Add('[AccessDenied] ' + $cur)
>>"!_PS_MK!" echo     }
>>"!_PS_MK!" echo   }
>>"!_PS_MK!" echo   if ($blocked.Count -gt 0) {
>>"!_PS_MK!" echo     foreach ($b in $blocked) { Write-Host ('[BLOCKED] ' + $b) }
>>"!_PS_MK!" echo     throw 'Source folder contains symlinks/junctions or restricted folders unsupported by IMAPI2FS. Pack a clean subfolder or use Option 4 [oscdimg.exe].'
>>"!_PS_MK!" echo   }
>>"!_PS_MK!" echo   if ($fileCount -eq 0) { throw 'Source folder contains no readable files.' }
>>"!_PS_MK!" echo   $mb = [Math]::Round($totalBytes / 1048576.0, 2)
>>"!_PS_MK!" echo   Write-Host ('[INFO] Staging ' + $fileCount + ' file(s), total ' + $mb + ' MB...')
>>"!_PS_MK!" echo   $fsi = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
>>"!_PS_MK!" echo   if ($needUdf) {
>>"!_PS_MK!" echo     Write-Host '[INFO] Large file [4GB+], long name [64+], or deep path [8+] detected; using UDF 1.02.'
>>"!_PS_MK!" echo     $fsi.FileSystemsToCreate = 4
>>"!_PS_MK!" echo     $fsi.UDFRevision = 0x102
>>"!_PS_MK!" echo   } else {
>>"!_PS_MK!" echo     $fsi.FileSystemsToCreate = 3
>>"!_PS_MK!" echo   }
>>"!_PS_MK!" echo   $fsi.VolumeName = $lbl
>>"!_PS_MK!" echo   $fsi.FreeMediaBlocks = 0
>>"!_PS_MK!" echo   $fsi.Root.AddTree($src, $false)
>>"!_PS_MK!" echo   $res = $fsi.CreateResultImage()
>>"!_PS_MK!" echo   $tmp = $out + '.tmp'
>>"!_PS_MK!" echo   try {
>>"!_PS_MK!" echo     Add-Type -TypeDefinition $cs
>>"!_PS_MK!" echo   } catch {
>>"!_PS_MK!" echo     throw ('C# stream writer blocked by policy: ' + $_.Exception.Message + ' [Use Option 4 oscdimg.exe instead]')
>>"!_PS_MK!" echo   }
>>"!_PS_MK!" echo   [DismIsoWriter]::Write($res.ImageStream, $tmp)
>>"!_PS_MK!" echo   if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
>>"!_PS_MK!" echo   Move-Item -LiteralPath $tmp -Destination $out -Force
>>"!_PS_MK!" echo   Write-Host ('[OK] ISO created successfully: ' + $out)
>>"!_PS_MK!" echo   exit 0
>>"!_PS_MK!" echo } catch {
>>"!_PS_MK!" echo   if ($tmp -and (Test-Path -LiteralPath $tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
>>"!_PS_MK!" echo   Write-Host ('[ERROR] ' + $_.Exception.Message)
>>"!_PS_MK!" echo   exit 1
>>"!_PS_MK!" echo } finally {
>>"!_PS_MK!" echo   if ($res) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($res) }
>>"!_PS_MK!" echo   if ($fsi) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($fsi) }
>>"!_PS_MK!" echo }

"!PS_EXE!" -NoProfile -ExecutionPolicy Bypass -File "!_PS_MK!"
set "_MK_RC=!ERRORLEVEL!"
del /f /q "!_PS_MK!" >nul 2>&1
if "!READ_ONLY!"=="0" >>"%LOG_FILE%" echo [%DATE% %TIME%] RC=!_MK_RC!
call :PUSH_CMD _MK_SUM !_MK_RC!
set "_ISO_SRC="
set "_ISO_OUT="
set "_ISO_LBL="
goto :eof

:B64_ENC_UTF16LE
:: Encodes %1 + "Password" into UTF-16LE Base64 in %2 for unattend.xml PlainText=false
set "%~2="
set "_B6_S=!%~1!"
if not defined _B6_S goto :B6_CLEAN
if not exist "%CERTUTIL_EXE%" goto :B6_CLEAN
set "_B6_HEX="
set "_B6_REST=!_B6_S!Password"
:B6_LOOP
if not defined _B6_REST goto :B6_HEXDONE
set "_B6_C=!_B6_REST:~0,1!"
set "_B6_ADD="
for %%A in ("A=41" "B=42" "C=43" "D=44" "E=45" "F=46" "G=47" "H=48" "I=49" "J=4A" "K=4B" "L=4C" "M=4D" "N=4E" "O=4F" "P=50" "Q=51" "R=52" "S=53" "T=54" "U=55" "V=56" "W=57" "X=58" "Y=59" "Z=5A" "a=61" "b=62" "c=63" "d=64" "e=65" "f=66" "g=67" "h=68" "i=69" "j=6A" "k=6B" "l=6C" "m=6D" "n=6E" "o=6F" "p=70" "q=71" "r=72" "s=73" "t=74" "u=75" "v=76" "w=77" "x=78" "y=79" "z=7A" "0=30" "1=31" "2=32" "3=33" "4=34" "5=35" "6=36" "7=37" "8=38" "9=39" "_=5F" "-=2D" ".=2E" "@=40" "#=23" "+=2B") do (
    for /f "tokens=1,2 delims==" %%B in (%%A) do (
        if "!_B6_C!"=="%%B" set "_B6_ADD=%%C"
    )
)
if not defined _B6_ADD goto :B6_CLEAN
set "_B6_HEX=!_B6_HEX!!_B6_ADD!00"
set "_B6_REST=!_B6_REST:~1!"
goto :B6_LOOP
:B6_HEXDONE
set "_B6_T=%WORK_TMP%\dism_b64_hex_!SESSION_ID!.tmp"
set "_B6_B=%WORK_TMP%\dism_b64_bin_!SESSION_ID!.tmp"
set "_B6_C2=%WORK_TMP%\dism_b64_out_!SESSION_ID!.tmp"
echo !_B6_HEX!>"!_B6_T!"
"%CERTUTIL_EXE%" -f -decodehex "!_B6_T!" "!_B6_B!" 12 >nul 2>&1 || goto :B6_CLEAN
"%CERTUTIL_EXE%" -f -encode "!_B6_B!" "!_B6_C2!" >nul 2>&1 || goto :B6_CLEAN
set "_B6_OUT="
for /f "usebackq skip=1 delims=" %%L in ("!_B6_C2!") do (
    if /i not "%%L"=="-----END CERTIFICATE-----" set "_B6_OUT=!_B6_OUT!%%L"
)
set "%~2=!_B6_OUT!"
:B6_CLEAN
del /f /q "!_B6_T!" "!_B6_B!" "!_B6_C2!" >nul 2>&1
set "_B6_S="
set "_B6_HEX="
set "_B6_REST="
set "_B6_C="
set "_B6_ADD="
set "_B6_OUT="
goto :eof

:ASK
:: %1 = target variable, %2 = prompt text
:: Keeps CP 65001 active [avoids conhost screen-clear on DBCS<->UTF-8 chcp switch]
set "%~1="
set "_ASK_P=%~2"
set /p "%~1=!_ASK_P!"
goto :eof

:TRIM
set "_TR=!%~1!"
if not defined _TR goto :eof
:TR_L
if defined _TR if "!_TR:~0,1!"==" " (set "_TR=!_TR:~1!" & goto :TR_L)
:TR_R
if defined _TR if "!_TR:~-1!"==" " (set "_TR=!_TR:~0,-1!" & goto :TR_R)
set "%~1=!_TR!"
goto :eof

:CLEAN_INPUT
if not defined %~1 goto :eof
set "%~1=!%~1:"=!"
call :TRIM %~1
goto :eof

:CONFIRM_EQ
:: %1 = input var name, %2 = expected literal, %3 = out flag [1 if exact match without quotes]
set "%~3=0"
if not defined %~1 goto :eof
set "_CE_RAW=!%~1!"
call :TRIM _CE_RAW
set "_CE_NOQ=!_CE_RAW!"
call :CLEAN_INPUT _CE_NOQ
set "_CE_LR=0"
set "_CE_T=!_CE_RAW!"
:CE_LEN_R
if defined _CE_T (set "_CE_T=!_CE_T:~1!" & set /a _CE_LR+=1 & goto :CE_LEN_R)
set "_CE_LN=0"
set "_CE_T=!_CE_NOQ!"
:CE_LEN_N
if defined _CE_T (set "_CE_T=!_CE_T:~1!" & set /a _CE_LN+=1 & goto :CE_LEN_N)
if not "!_CE_LR!"=="!_CE_LN!" goto :eof
for /f "delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789- " %%A in ("A!_CE_RAW!") do goto :eof
call :TRIM _CE_RAW
if /i "!_CE_RAW!"=="%~2" set "%~3=1"
goto :eof

:IS_NUM
set "_N_VAL=!%~1!"
set "%~2=0"
if not defined _N_VAL goto :eof
set "_N_BAD="
for /f "eol=0 delims=0123456789" %%A in ("0!_N_VAL!") do set "_N_BAD=1"
if not defined _N_BAD set "%~2=1"
goto :eof

:NORM_NUM
:: Strips leading zeros from numeric variable %1 [e.g. 00 -> 0, 01 -> 1]
set "_NN_V=!%~1!"
if not defined _NN_V goto :eof
:NN_LOOP
if not "!_NN_V:~1,1!"=="" if "!_NN_V:~0,1!"=="0" (
    set "_NN_V=!_NN_V:~1!"
    goto :NN_LOOP
)
set "%~1=!_NN_V!"
goto :eof

:IS_SAFE_USER
set "_U_VAL=!%~1!"
set "%~2=0"
if not defined _U_VAL goto :eof
if not "!_U_VAL:~20,1!"=="" goto :eof
set "_U_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-" %%A in ("A!_U_VAL!") do set "_U_BAD=1"
if not defined _U_BAD set "%~2=1"
goto :eof

:IS_SAFE_COMP
set "_C_VAL=!%~1!"
set "%~2=0"
if not defined _C_VAL goto :eof
if not "!_C_VAL:~15,1!"=="" goto :eof
if "!_C_VAL:~0,1!"=="-" goto :eof
if "!_C_VAL:~-1!"=="-" goto :eof
set "_C_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-" %%A in ("A!_C_VAL!") do set "_C_BAD=1"
if defined _C_BAD goto :eof
set "_C_HASLTR="
for /f "eol=0 delims=0123456789-" %%A in ("0!_C_VAL!") do set "_C_HASLTR=1"
if defined _C_HASLTR set "%~2=1"
goto :eof

:IS_SAFE_PASS
set "_P_VAL=!%~1!"
set "%~2=0"
if not defined _P_VAL goto :eof
set "_P_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-.@#+" %%A in ("A!_P_VAL!") do set "_P_BAD=1"
if not defined _P_BAD set "%~2=1"
goto :eof

:IS_SAFE_RECOVERY_KEY
:: Enforces exact 8 groups of 6 digits separated by hyphens [55 chars total]
set "_K_VAL=!%~1!"
set "%~2=0"
if not defined _K_VAL goto :eof
if "!_K_VAL:~54,1!"=="" goto :eof
if not "!_K_VAL:~55,1!"=="" goto :eof
set "_K_BAD="
for /f "eol=0 delims=0123456789-" %%A in ("0!_K_VAL!") do set "_K_BAD=1"
if defined _K_BAD goto :eof
for %%P in (6 13 20 27 34 41 48) do (
    if not "!_K_VAL:~%%P,1!"=="-" goto :eof
)
set "_K_DIG=!_K_VAL:-=!"
if "!_K_DIG:~47,1!"=="" goto :eof
if not "!_K_DIG:~48,1!"=="" goto :eof
set "%~2=1"
goto :eof

:IS_SAFE_PKG_KW
set "_KW_VAL=!%~1!"
set "%~2=0"
if not defined _KW_VAL goto :eof
set "_KW_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-_" %%A in ("A!_KW_VAL!") do set "_KW_BAD=1"
if not defined _KW_BAD set "%~2=1"
goto :eof

:IS_SAFE_LABEL
set "_B_VAL=!%~1!"
set "%~2=0"
if not defined _B_VAL goto :eof
if not "!_B_VAL:~32,1!"=="" goto :eof
set "_B_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_- " %%A in ("A!_B_VAL!") do set "_B_BAD=1"
if not defined _B_BAD set "%~2=1"
goto :eof

:IS_SAFE_ISOLBL
set "_IL_VAL=!%~1!"
set "%~2=0"
if not defined _IL_VAL goto :eof
if not "!_IL_VAL:~16,1!"=="" goto :eof
set "_IL_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-" %%A in ("A!_IL_VAL!") do set "_IL_BAD=1"
if not defined _IL_BAD set "%~2=1"
goto :eof

:IS_SAFE_GUID
set "_G_VAL=!%~1!"
set "%~2=0"
if not defined _G_VAL goto :eof
if not "!_G_VAL:~64,1!"=="" goto :eof
if not "!_G_VAL:~0,1!"=="{" goto :eof
if not "!_G_VAL:~-1!"=="}" goto :eof
set "_G_BAD="
for /f "eol=A delims={}ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_" %%A in ("A!_G_VAL!") do set "_G_BAD=1"
if not defined _G_BAD set "%~2=1"
goto :eof

:IS_SAFE_TEXT
:: Rejects & | < > ^ % and trailing backslash \ to prevent injection or quote escape
set "_T_VAL=!%~1!"
set "%~2=0"
if not defined _T_VAL goto :eof
if "!_T_VAL:~-1!"=="\" goto :eof
set "_T_CHK=!_T_VAL!"
set "_T_CHK=!_T_CHK:&=!"
set "_T_CHK=!_T_CHK:|=!"
set "_T_CHK=!_T_CHK:<=!"
set "_T_CHK=!_T_CHK:>=!"
set "_T_CHK=!_T_CHK:^=!"
set "_T_CHK=!_T_CHK:%%=!"
if "!_T_CHK!"=="!_T_VAL!" set "%~2=1"
goto :eof

:HAS_BANG
:: %1 = variable name, %2 = output flag [1 if value contains !]
set "%~2=0"
setlocal DisableDelayedExpansion
set "_HB_HIT=0"
for /f "tokens=1,* delims==" %%A in ('set %~1 2^>nul') do (
    if /i "%%A"=="%~1" (
        >"%CLIP_TMP%" echo(%%B
        "%FIND_EXE%" "!" < "%CLIP_TMP%" >nul 2>&1 && set "_HB_HIT=1"
        del /f /q "%CLIP_TMP%" >nul 2>&1
    )
)
endlocal & set "%~2=%_HB_HIT%"
goto :eof

:IS_SAFE_PATH
:: Rejects | < > ^ % * ? !, leading colon, UNC/device paths \\, drive-relative C:foo, and ADS colons
set "%~2=0"
if not defined %~1 goto :eof
call :HAS_BANG %~1 _P_BANG
if "!_P_BANG!"=="1" goto :eof
set "_P_VAL=!%~1!"
if not defined _P_VAL goto :eof
if "!_P_VAL:~0,1!"==":" goto :eof
if "!_P_VAL:~0,2!"=="\\" goto :eof
if "!_P_VAL:~1,1!"==":" (
    if not "!_P_VAL:~2,1!"=="" if not "!_P_VAL:~2,1!"=="\" goto :eof
)
set "_P_TAIL=!_P_VAL:~2!"
if defined _P_TAIL if not "!_P_TAIL::=!"=="!_P_TAIL!" goto :eof
for /f "tokens=1,2 delims=*?" %%A in ("A!_P_VAL!A") do if not "%%B"=="" goto :eof
set "_P_CHK=!_P_VAL!"
set "_P_CHK=!_P_CHK:|=!"
set "_P_CHK=!_P_CHK:<=!"
set "_P_CHK=!_P_CHK:>=!"
set "_P_CHK=!_P_CHK:^=!"
set "_P_CHK=!_P_CHK:%%=!"
if "!_P_CHK!"=="!_P_VAL!" set "%~2=1"
goto :eof

:STRIP_TRAIL_BS
:: Strips redundant trailing backslashes while preserving drive root single backslash [e.g. D:\]
set "_SB=!%~1!"
if not defined _SB goto :eof
:SB_LOOP
if "!_SB:~-1!"=="\" if not "!_SB:~3!"=="" (
    set "_SB=!_SB:~0,-1!"
    goto :SB_LOOP
)
set "%~1=!_SB!"
goto :eof

:NORM_LETTER
:: Accepts strictly X, X:, or X:\ [rejects multi-char words like Windows or C:\Windows]
set "_L=!%~1!"
set "%~1="
if not defined _L goto :eof
call :TRIM _L
if not defined _L goto :eof
if not "!_L:~3,1!"=="" goto :eof
if not "!_L:~2,1!"=="" (
    if not "!_L:~1,2!"==":\" goto :eof
) else if not "!_L:~1,1!"=="" (
    if not "!_L:~1,1!"==":" goto :eof
)
set "_L=!_L:~0,1!"
for %%A in (A B C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
    if /i "!_L!"=="%%A" set "%~1=%%A"
)
goto :eof

:NORM_DRIVE
call :NORM_LETTER %~1
if defined %~1 set "%~1=!%~1!:"
goto :eof

:GET_VOL_FS
:: %1 = drive with colon [e.g. C:], %2 = out filesystem
:: Locale-independent three-tier detection; returns NTFS/FAT32/FAT/exFAT/RAW/ReFS/UDF/CDFS/UNKNOWN
:: Tier 1: fsutil ntfsinfo exit code only [zero text parsing]
:: Tier 2: diskpart filesystems, first two-space indented colon line, exact match [WinPE built-in]
:: Tier 3: fsutil volumeinfo, 4th colon line only [non-admin fallback, label cannot spoof]
set "_GVF_DRV=%~1"
set "%~2=UNKNOWN"
if not defined _GVF_DRV goto :eof
if exist "%FSUTIL_EXE%" (
    "%FSUTIL_EXE%" fsinfo ntfsinfo !_GVF_DRV! >nul 2>&1
    if not errorlevel 1 (
        set "%~2=NTFS"
        goto :eof
    )
)
set "_GVF_TMP=%WORK_TMP%\dism_gvf_!SESSION_ID!.txt"
set "_GVF_SCR=%WORK_TMP%\dism_gvf_dp_!SESSION_ID!.txt"
if "%IS_ADMIN%"=="1" if "!DP_WRITE_OK!"=="1" if exist "%DP_EXE%" (
    (
        echo select volume !_GVF_DRV:~0,1!
        echo filesystems
        echo exit
    ) > "!_GVF_SCR!" 2>nul
    "%DP_EXE%" /s "!_GVF_SCR!" > "!_GVF_TMP!" 2>nul
    set "_GVF_DONE=0"
    for /f "usebackq delims=" %%L in ("!_GVF_TMP!") do (
        if "!_GVF_DONE!"=="0" (
            set "_GVF_L=%%L"
            if "!_GVF_L:~0,2!"=="  " if not "!_GVF_L!"=="!_GVF_L::=!" (
                set "_GVF_DONE=1"
                set "_GVF_V=!_GVF_L:*:=!"
                set "_GVF_V=!_GVF_V: =!"
                for %%F in (NTFS FAT32 FAT exFAT RAW ReFS UDF CDFS) do (
                    if /i "!_GVF_V!"=="%%F" set "%~2=%%F"
                )
            )
        )
    )
    del /f /q "!_GVF_SCR!" "!_GVF_TMP!" >nul 2>&1
    if not "!%~2!"=="UNKNOWN" goto :eof
)
if exist "%FSUTIL_EXE%" (
    "%FSUTIL_EXE%" fsinfo volumeinfo !_GVF_DRV!\ > "!_GVF_TMP!" 2>nul
    set "_GVF_N=0"
    for /f "usebackq delims=" %%L in ("!_GVF_TMP!") do (
        set "_GVF_L=%%L"
        if not "!_GVF_L!"=="!_GVF_L::=!" (
            set /a _GVF_N+=1
            if "!_GVF_N!"=="4" (
                set "_GVF_V=!_GVF_L:*:=!"
                set "_GVF_V=!_GVF_V: =!"
                for %%F in (NTFS FAT32 FAT exFAT RAW ReFS UDF CDFS) do (
                    if /i "!_GVF_V!"=="%%F" set "%~2=%%F"
                )
            )
        )
    )
    del /f /q "!_GVF_TMP!" >nul 2>&1
)
goto :eof

:IS_LETTER_USED
set "_CHK_L=%~1"
set "%~2=0"
if exist "!_CHK_L!:\" set "%~2=1"
if "!%~2!"=="1" goto :eof
if "%IS_WINPE%"=="1" (
    "%REG_EXE%" query "HKLM\SYSTEM\MountedDevices" /v "\DosDevices\!_CHK_L!:" >nul 2>&1
    if not errorlevel 1 set "%~2=1"
    goto :eof
)
if exist "%MOUNTVOL_EXE%" (
    set "_MV_TMP=%WORK_TMP%\dism_mv_!SESSION_ID!.txt"
    "%MOUNTVOL_EXE%" > "!_MV_TMP!" 2>nul
    "!FIND_EXE!" /i "!_CHK_L!:\" < "!_MV_TMP!" >nul 2>&1
    if not errorlevel 1 set "%~2=1"
    del /f /q "!_MV_TMP!" >nul 2>&1
)
goto :eof

:GET_VOL_LETTER
:: %1 = Normalized volume number, %2 = output drive letter with colon [e.g. C:]
set "_GVL_N=%~1"
set "%~2="
if "%IS_ADMIN%"=="0" goto :eof
if "!DP_WRITE_OK!"=="0" goto :eof
(
    echo list volume
    echo exit
) > "%DP_SCRIPT%"
for /f "tokens=1,2,3*" %%A in ('"%DP_EXE%" /s "%DP_SCRIPT%" 2^>nul') do (
    if "%%B"=="!_GVL_N!" (
        set "_GVL_CAND=%%C"
        if "!_GVL_CAND:~1,1!"=="" (
            call :NORM_LETTER _GVL_CAND
            if defined _GVL_CAND (
                call :IS_LETTER_USED !_GVL_CAND! _GVL_U
                if "!_GVL_U!"=="1" set "%~2=!_GVL_CAND!:"
            )
        )
    )
)
del /f /q "%DP_SCRIPT%" >nul 2>&1
goto :eof

:CHECK_DISK_SAFE
:: Fail-Closed: %1 = disk num, %2 = out status [SAFE / BLOCKED / UNKNOWN], %3 = out reason
set "_CDS_D=%~1"
set "%~2=UNKNOWN"
set "%~3=Disk safety verification did not complete"
if "%IS_ADMIN%"=="0" (
    set "%~3=Requires Administrator to inspect disk"
    goto :eof
)
if "!DP_WRITE_OK!"=="0" (
    set "%~3=Temp directory not writable for DiskPart check"
    goto :eof
)
(
    echo select disk !_CDS_D!
    echo detail disk
    echo exit
) > "%DP_SCRIPT%" 2>nul
if not exist "%DP_SCRIPT%" goto :eof

"%DP_EXE%" /s "%DP_SCRIPT%" > "%DP_OUT%" 2>&1
set "_CDS_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1
if not "!_CDS_RC!"=="0" (
    del /f /q "%DP_OUT%" >nul 2>&1
    set "%~3=DiskPart detail disk failed [RC=!_CDS_RC!]"
    goto :eof
)
set "_CDS_LINES=0"
set "_CDS_BLK="
set "_IN_VOL=0"
for /f "usebackq tokens=1,2,3*" %%A in ("%DP_OUT%") do (
    set /a _CDS_LINES+=1
    if not defined _CDS_BLK (
        set "_CDS_A=%%A"
        if "!_CDS_A:~0,3!"=="---" set "_IN_VOL=1"
        if "!_IN_VOL!"=="1" (
            set "_CDS_V=%%B"
            set "_CDS_L=%%C"
            call :IS_NUM _CDS_V _CDS_VN
            if "!_CDS_VN!"=="1" if not "!_CDS_L!"=="" if "!_CDS_L:~1,1!"=="" (
                call :NORM_LETTER _CDS_L
                if defined _CDS_L (
                    if "%IS_WINPE%"=="0" if /i "!_CDS_L!:"=="%SystemDrive%" set "_CDS_BLK=Active OS %SystemDrive%"
                    if "%IS_WINPE%"=="1" if /i "!_CDS_L!"=="X" set "_CDS_BLK=WinPE RAM X:"
                    if defined IMG_PATH if /i "!_CDS_L!:"=="!IMG_PATH:~0,2!" set "_CDS_BLK=Source Image !IMG_PATH:~0,2!"
                    if defined IMG_ISO_DRV if /i "!_CDS_L!:"=="!IMG_ISO_DRV!" set "_CDS_BLK=Source ISO !IMG_ISO_DRV!"
                    if not "%~d0"=="" if /i "!_CDS_L!:"=="%~d0" set "_CDS_BLK=Script Drive %~d0"
                    if defined DRV_DIR if /i "!_CDS_L!:"=="!DRV_DIR:~0,2!" set "_CDS_BLK=Drivers Drive !DRV_DIR:~0,2!"
                    if defined OOBE_FIRSTLOGON if /i "!_CDS_L!:"=="!OOBE_FIRSTLOGON:~0,2!" set "_CDS_BLK=FirstLogon Drive !OOBE_FIRSTLOGON:~0,2!"
                    if defined TEMP if /i "!_CDS_L!:"=="!TEMP:~0,2!" set "_CDS_BLK=TEMP Drive !TEMP:~0,2!"
                )
            )
        )
    )
)
del /f /q "%DP_OUT%" >nul 2>&1
if "!_CDS_LINES!"=="0" (
    set "%~3=DiskPart returned empty output"
    goto :eof
)
if defined _CDS_BLK (
    set "%~2=BLOCKED"
    set "%~3=!_CDS_BLK!"
    goto :eof
)
if "%IS_WINPE%"=="0" if defined PS_EXE (
    "!PS_EXE!" -NoProfile -Command "try { $d = Get-Disk -Number !_CDS_D! -ErrorAction Stop; if ($d.IsSystem -or $d.IsBoot) { exit 2 } } catch { exit 3 }" >nul 2>&1
    if "!ERRORLEVEL!"=="2" (
        set "%~2=BLOCKED"
        set "%~3=Active System/Boot Disk"
        goto :eof
    )
    if "!ERRORLEVEL!"=="3" (
        set "%~2=UNKNOWN"
        set "%~3=Get-Disk failed to verify Disk !_CDS_D!"
        goto :eof
    )
)
set "%~2=SAFE"
set "%~3="
goto :eof

:WARN_IF_SWM_SUBFILE
for %%F in ("%~1") do (
    if /i "%%~xF"==".swm" (
        set "_SW_N=%%~nF"
        set "_SW_D=%%~dpF"
        set "_SW_LAST=!_SW_N:~-1!"
        call :IS_NUM _SW_LAST _SW_IS_NUM
        if "!_SW_IS_NUM!"=="1" (
            set "_SW_BASE_TRY=!_SW_N:~0,-1!"
            if exist "!_SW_D!!_SW_BASE_TRY!.swm" (
                echo [WARNING] Selected split sub-file %%~nxF; select the first file [!_SW_BASE_TRY!.swm] instead.
            ) else (
                echo [WARNING] Ensure %%~nxF is the FIRST .swm split file [e.g. install.swm], not a numbered part.
            )
        )
    )
)
goto :eof

:PROMPT_USE_DRV_DIR
set "_NEW_D=%~1"
call :ASK USE_NOW "Set as Auto-Inject Drivers Folder for install? [Y/N]: "
call :CLEAN_INPUT USE_NOW
if /i "!USE_NOW!"=="Y" (
    set "DRV_DIR=!_NEW_D!"
    set "DRV_ISO_MNT="
)
pause
goto :eof

:PICK_IMG_IN_FOLDER
set "_FDIR=%~1"
set "%~2="
set "_P_CNT=0"
for %%I in (install.wim install.esd install.swm boot.wim) do (
    if exist "!_FDIR!\%%I" (
        set /a _P_CNT+=1
        set "_P_ITEM_!_P_CNT!=!_FDIR!\%%I"
    )
)
if "!_P_CNT!"=="0" goto :eof
if "!_P_CNT!"=="1" (set "%~2=!_P_ITEM_1!" & goto :eof)
for /L %%K in (1,1,!_P_CNT!) do echo   [%%K] !_P_ITEM_%%K!
call :ASK _P_SEL "Select [default 1]: "
call :CLEAN_INPUT _P_SEL
if not defined _P_SEL set "_P_SEL=1"
for /L %%K in (1,1,!_P_CNT!) do if "!_P_SEL!"=="%%K" set "%~2=!_P_ITEM_%%K!"
goto :eof

:MOUNT_ISO_WIN
:: Safely mounts .iso via Storage API [PowerShell] or prompts manual Mount; never runs start ""
set "_M_ISO=%~1"
set "%~2="
for %%F in ("!_M_ISO!") do (
    if /i not "%%~xF"==".iso" goto :eof
    set "_M_ISO=%%~fF"
)
set "_MI_SUM=mount-iso "!_M_ISO!""
call :ANNOUNCE_CMD _MI_SUM
set "_M_OUT="
if not defined PS_EXE goto :MI_MANUAL
echo Mounting ISO via Windows Storage API...
"!PS_EXE!" -NoProfile -Command "try { $i = Mount-DiskImage -ImagePath $env:_M_ISO -PassThru -ErrorAction Stop; for($k=0;$k -lt 10;$k++){ $dl=($i | Get-Volume -ErrorAction SilentlyContinue).DriveLetter; if($dl){ $dl; break }; Start-Sleep -Milliseconds 300 } } catch { '' }" > "%CLIP_TMP%" 2>nul
for /f "usebackq delims=" %%L in ("%CLIP_TMP%") do (
    if not "%%L"=="" set "_M_OUT=%%L:"
)
del /f /q "%CLIP_TMP%" >nul 2>&1
if defined _M_OUT (
    call :NORM_DRIVE _M_OUT
    if defined _M_OUT if exist "!_M_OUT!\" (
        echo [OK] Mounted virtual drive: !_M_OUT!
        set "LAST_MNT_ISO=!_M_ISO!"
        set "%~2=!_M_OUT!"
        call :FINISH_CMD _MI_SUM 0
        goto :eof
    )
)
:MI_MANUAL
echo [INFO] Auto-mount unavailable or ISO is already mounted.
echo        Right-click the .iso in File Explorer and click Mount, then enter its drive letter:
call :ASK _IN_M "Virtual drive [e.g. E:, empty cancels]: "
call :CLEAN_INPUT _IN_M
if not defined _IN_M (call :FINISH_CMD _MI_SUM 1 & goto :eof)
call :NORM_DRIVE _IN_M
if defined _IN_M if exist "!_IN_M!\" (
    set "LAST_MNT_ISO="
    set "%~2=!_IN_M!"
    call :FINISH_CMD _MI_SUM 0
    goto :eof
)
call :FINISH_CMD _MI_SUM 1
goto :eof

:UNMOUNT_ISO
if "%IS_WINPE%"=="1" goto :eof
set "_UM_L=!%~1!"
if not defined _UM_L goto :eof
if defined DRV_ISO_MNT if /i "!_UM_L!"=="!DRV_ISO_MNT!" (
    echo [INFO] Keeping !_UM_L! mounted because it is set as Auto-Inject Drivers Folder.
    goto :eof
)
if not defined PS_EXE goto :UM_TIP
if defined LAST_MNT_ISO (
    "!PS_EXE!" -NoProfile -Command "try { Dismount-DiskImage -ImagePath $env:LAST_MNT_ISO -ErrorAction Stop | Out-Null } catch { exit 1 }" >nul 2>&1
    if not errorlevel 1 (
        echo [OK] Unmounted virtual ISO drive !_UM_L!
        set "LAST_MNT_ISO="
        set "%~1="
        goto :eof
    )
)
"!PS_EXE!" -NoProfile -Command "try { Get-Volume -DriveLetter '!_UM_L:~0,1!' -ErrorAction Stop | Get-DiskImage | Dismount-DiskImage -ErrorAction Stop | Out-Null } catch { exit 1 }" >nul 2>&1
if not errorlevel 1 (
    echo [OK] Unmounted virtual ISO drive !_UM_L!
    set "LAST_MNT_ISO="
    set "%~1="
    goto :eof
)
:UM_TIP
echo [TIP] Virtual drive !_UM_L! is still mounted [right-click in Explorer ^> Eject when done].
set "LAST_MNT_ISO="
set "%~1="
goto :eof

:UNLOAD_HIVE_SAFE
set "_UH=%~1"
"%REG_EXE%" unload !_UH! >nul 2>&1
if errorlevel 1 (
    if exist "%PING_EXE%" (
        "%PING_EXE%" -n 2 127.0.0.1 >nul 2>&1
    ) else (
        for /L %%W in (1,1,3000) do rem
    )
    "%REG_EXE%" unload !_UH! >nul 2>&1
    if errorlevel 1 (
        echo [WARNING] Hive !_UH! still locked. Run manually: reg unload !_UH!
        set "LOCKED_HIVES=!LOCKED_HIVES! !_UH!"
        set "_SUB_RC=1"
    )
)
goto :eof

:APPLY_OOBE_UNATTEND
set "_SUB_RC=0"
set "_O_DRV=%~1"
set "_ARCH=amd64"
if /i "!OOBE_ARCH!"=="arm64" (
    set "_ARCH=arm64"
) else if /i "!OOBE_ARCH!"=="AUTO" (
    if exist "!_O_DRV!\Windows\System32\xtajit64.dll" (
        set "_ARCH=arm64"
    ) else if exist "!_O_DRV!\Windows\SysArm32\" (
        set "_ARCH=arm64"
    ) else if exist "!_O_DRV!\Windows\SysWOW64\" (
        set "_ARCH=amd64"
    ) else if exist "!_O_DRV!\Windows\System32\ntoskrnl.exe" (
        set "_ARCH=x86"
    ) else if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" (
        set "_ARCH=arm64"
    )
)
set "_XML=!_O_DRV!\Windows\Panther\unattend.xml"
set "_XML_TMP=!_XML!.!SESSION_ID!.tmp"
set "_OB_SUM=write "!_XML!" [!_ARCH!/!OOBE_MODE!] + AutoCleanup + BypassNRO=1"
call :ANNOUNCE_CMD _OB_SUM

if "!READ_ONLY!"=="1" (
    call :FINISH_CMD _OB_SUM RO
    goto :eof
)
if not exist "!_O_DRV!\Windows\System32" (echo !L_ERR_NOWIN! & set "_SUB_RC=1" & call :FINISH_CMD _OB_SUM 1 & goto :eof)
if /i "!OOBE_MODE!"=="USER" if defined OOBE_COMPNAME if /i "!OOBE_USER!"=="!OOBE_COMPNAME!" (
    echo !L_ERR_SAME_USER_COMP! [!OOBE_USER!]
    set "_SUB_RC=1"
    call :FINISH_CMD _OB_SUM 1
    goto :eof
)
set "_PANTHER=!_O_DRV!\Windows\Panther"
if not exist "!_PANTHER!\" mkdir "!_PANTHER!" >nul 2>&1

set "_HAS_FL=0"
if defined OOBE_FIRSTLOGON if exist "!OOBE_FIRSTLOGON!" (
    if not exist "!_O_DRV!\Windows\Setup\Scripts\" mkdir "!_O_DRV!\Windows\Setup\Scripts" >nul 2>&1
    copy /y "!OOBE_FIRSTLOGON!" "!_O_DRV!\Windows\Setup\Scripts\FirstLogon.cmd" >nul 2>&1
    if not errorlevel 1 (
        set "_HAS_FL=1"
    ) else (
        echo [WARNING] Failed to copy FirstLogon script.
        set "_SUB_RC=1"
    )
)

>"!_XML_TMP!" echo ^<?xml version="1.0" encoding="utf-8"?^>
>>"!_XML_TMP!" echo ^<unattend xmlns="urn:schemas-microsoft-com:unattend"^>
if defined OOBE_COMPNAME (
    >>"!_XML_TMP!" echo   ^<settings pass="specialize"^>
    >>"!_XML_TMP!" echo     ^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="!_ARCH!" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^>
    >>"!_XML_TMP!" echo       ^<ComputerName^>!OOBE_COMPNAME!^</ComputerName^>
    >>"!_XML_TMP!" echo     ^</component^>
    >>"!_XML_TMP!" echo   ^</settings^>
)
>>"!_XML_TMP!" echo   ^<settings pass="oobeSystem"^>
>>"!_XML_TMP!" echo     ^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="!_ARCH!" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^>
>>"!_XML_TMP!" echo       ^<OOBE^>
>>"!_XML_TMP!" echo         ^<HideEULAPage^>true^</HideEULAPage^>
>>"!_XML_TMP!" echo         ^<HideLocalAccountScreen^>false^</HideLocalAccountScreen^>
>>"!_XML_TMP!" echo         ^<HideOnlineAccountScreens^>true^</HideOnlineAccountScreens^>
>>"!_XML_TMP!" echo         ^<HideWirelessSetupInOOBE^>true^</HideWirelessSetupInOOBE^>
>>"!_XML_TMP!" echo         ^<ProtectYourPC^>3^</ProtectYourPC^>
>>"!_XML_TMP!" echo       ^</OOBE^>
if /i "!OOBE_MODE!"=="USER" (
    set "_PASS_B64="
    if defined OOBE_PASS call :B64_ENC_UTF16LE OOBE_PASS _PASS_B64
    >>"!_XML_TMP!" echo       ^<UserAccounts^>
    >>"!_XML_TMP!" echo         ^<LocalAccounts^>
    >>"!_XML_TMP!" echo           ^<LocalAccount wcm:action="add"^>
    >>"!_XML_TMP!" echo             ^<Name^>!OOBE_USER!^</Name^>
    >>"!_XML_TMP!" echo             ^<DisplayName^>!OOBE_USER!^</DisplayName^>
    >>"!_XML_TMP!" echo             ^<Group^>Administrators^</Group^>
    >>"!_XML_TMP!" echo             ^<Password^>
    if defined _PASS_B64 (
        >>"!_XML_TMP!" echo               ^<Value^>!_PASS_B64!^</Value^>
        >>"!_XML_TMP!" echo               ^<PlainText^>false^</PlainText^>
    ) else if defined OOBE_PASS (
        echo [INFO] certutil.exe unavailable; using PlainText=true [auto-deleted at FirstLogon].
        >>"!_XML_TMP!" echo               ^<Value^>!OOBE_PASS!^</Value^>
        >>"!_XML_TMP!" echo               ^<PlainText^>true^</PlainText^>
    ) else (
        >>"!_XML_TMP!" echo               ^<Value^>^</Value^>
        >>"!_XML_TMP!" echo               ^<PlainText^>true^</PlainText^>
    )
    >>"!_XML_TMP!" echo             ^</Password^>
    >>"!_XML_TMP!" echo           ^</LocalAccount^>
    >>"!_XML_TMP!" echo         ^</LocalAccounts^>
    >>"!_XML_TMP!" echo       ^</UserAccounts^>
    set "_PASS_B64="
)
>>"!_XML_TMP!" echo       ^<FirstLogonCommands^>
>>"!_XML_TMP!" echo         ^<SynchronousCommand wcm:action="add"^>
>>"!_XML_TMP!" echo           ^<Order^>1^</Order^>
>>"!_XML_TMP!" echo           ^<Description^>Cleanup unattend.xml [security]^</Description^>
>>"!_XML_TMP!" echo           ^<CommandLine^>cmd.exe /c del /f /q "%%WINDIR%%\Panther\unattend.xml"^</CommandLine^>
>>"!_XML_TMP!" echo         ^</SynchronousCommand^>
if "!_HAS_FL!"=="1" (
    >>"!_XML_TMP!" echo         ^<SynchronousCommand wcm:action="add"^>
    >>"!_XML_TMP!" echo           ^<Order^>2^</Order^>
    >>"!_XML_TMP!" echo           ^<Description^>Custom Post-Install Script^</Description^>
    >>"!_XML_TMP!" echo           ^<CommandLine^>cmd.exe /c "%%SystemRoot%%\Setup\Scripts\FirstLogon.cmd"^</CommandLine^>
    >>"!_XML_TMP!" echo         ^</SynchronousCommand^>
)
>>"!_XML_TMP!" echo       ^</FirstLogonCommands^>
>>"!_XML_TMP!" echo     ^</component^>
>>"!_XML_TMP!" echo   ^</settings^>
>>"!_XML_TMP!" echo ^</unattend^>

set "_XML_OK=0"
if exist "!_XML_TMP!" (
    "!FIND_EXE!" "</unattend>" < "!_XML_TMP!" >nul 2>&1 && set "_XML_OK=1"
)
if "!_XML_OK!"=="1" (
    move /y "!_XML_TMP!" "!_XML!" >nul 2>&1
    if not errorlevel 1 (
        echo [OK] !_XML! [!_ARCH! / !OOBE_MODE! / AutoCleanup=Order1]
    ) else (
        echo [ERROR] Failed to commit !_XML!
        del /f /q "!_XML_TMP!" >nul 2>&1
        set "_SUB_RC=1"
    )
) else (
    echo [ERROR] Failed to generate valid !_XML!
    del /f /q "!_XML_TMP!" >nul 2>&1
    set "_SUB_RC=1"
)

set "_SW_HIVE=!_O_DRV!\Windows\System32\config\SOFTWARE"
if exist "!_SW_HIVE!" (
    "%REG_EXE%" load "!HIVE_SW!" "!_SW_HIVE!" >nul 2>&1
    if not errorlevel 1 (
        "%REG_EXE%" add "!HIVE_SW!\Microsoft\Windows\CurrentVersion\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f >nul 2>&1
        if errorlevel 1 (
            echo [WARNING] Failed to write BypassNRO=1.
            set "_SUB_RC=1"
        ) else (
            echo [OK] BypassNRO=1 [!_O_DRV! - legacy fallback]
        )
        call :UNLOAD_HIVE_SAFE "!HIVE_SW!"
    ) else (
        echo [WARNING] Could not load SOFTWARE hive for BypassNRO fallback.
        set "_SUB_RC=1"
    )
)
call :FINISH_CMD _OB_SUM !_SUB_RC!
goto :eof

:APPLY_BITLOCKER_POLICY
set "_SUB_RC=0"
set "_BL_DRV=%~1"
set "_BL_VAL=%~2"
set "_BL_SUM=reg add [BitLocker PreventDeviceEncryption=!_BL_VAL! on !_BL_DRV!]"
call :ANNOUNCE_CMD _BL_SUM

if "!READ_ONLY!"=="1" (
    call :FINISH_CMD _BL_SUM RO
    goto :eof
)
if "%IS_WINPE%"=="0" if /i "!_BL_DRV!"=="%SystemDrive%" (
    "%REG_EXE%" add "HKLM\SYSTEM\CurrentControlSet\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d !_BL_VAL! /f >nul
    set "_SUB_RC=!ERRORLEVEL!"
    if "!_SUB_RC!"=="0" echo [OK] PreventDeviceEncryption=!_BL_VAL! [Live OS]
    call :FINISH_CMD _BL_SUM !_SUB_RC!
    goto :eof
)
set "_SYS_HIVE=!_BL_DRV!\Windows\System32\config\SYSTEM"
if not exist "!_SYS_HIVE!" (echo !L_ERR_NOTFOUND! "!_SYS_HIVE!" & set "_SUB_RC=1" & call :FINISH_CMD _BL_SUM 1 & goto :eof)
"%REG_EXE%" load "!HIVE_SYS!" "!_SYS_HIVE!" >nul || (echo [ERROR] reg load SYSTEM failed & set "_SUB_RC=1" & call :FINISH_CMD _BL_SUM 1 & goto :eof)
set "_CS_NAME=ControlSet001"
for /f "tokens=1,3" %%A in ('"%REG_EXE%" query "!HIVE_SYS!\Select" /v Current 2^>nul') do (
    if /i "%%A"=="Current" (
        if /i "%%B"=="0x2" set "_CS_NAME=ControlSet002"
        if /i "%%B"=="0x3" set "_CS_NAME=ControlSet003"
    )
)
"%REG_EXE%" add "!HIVE_SYS!\!_CS_NAME!\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d !_BL_VAL! /f >nul
set "_SUB_RC=!ERRORLEVEL!"
call :UNLOAD_HIVE_SAFE "!HIVE_SYS!"
if "!_SUB_RC!"=="0" (
    echo [OK] PreventDeviceEncryption=!_BL_VAL! [!_BL_DRV! / !_CS_NAME!]
) else (
    echo [ERROR] Failed to write BitLocker policy [Code: !_SUB_RC!].
)
call :FINISH_CMD _BL_SUM !_SUB_RC!
goto :eof

:APPLY_ADS_TELEMETRY
set "_SUB_RC=0"
set "_AD_ERR=0"
set "_AD_DRV=%~1"
set "_AD_SUM=reg add [Ads/Telemetry: 28 keys + DiagTrack=4 on !_AD_DRV!]"
call :ANNOUNCE_CMD _AD_SUM

if "!READ_ONLY!"=="1" (
    call :FINISH_CMD _AD_SUM RO
    goto :eof
)
set "_IS_LIVE=0"
if "%IS_WINPE%"=="0" if /i "!_AD_DRV!"=="%SystemDrive%" set "_IS_LIVE=1"

if "!_IS_LIVE!"=="1" (
    call :WRITE_ADS_SW "HKLM\SOFTWARE"
    call :WRITE_ADS_USER "HKCU"
    "%REG_EXE%" add "HKLM\SYSTEM\CurrentControlSet\Services\DiagTrack" /v Start /t REG_DWORD /d 4 /f >nul 2>&1 || set /a _AD_ERR+=1
    "%REG_EXE%" add "HKLM\SYSTEM\CurrentControlSet\Services\dmwappushservice" /v Start /t REG_DWORD /d 4 /f >nul 2>&1 || set /a _AD_ERR+=1
    if not "!_AD_ERR!"=="0" set "_SUB_RC=1"
    echo [OK] Applied Live OS Ads, Consumer Features and Telemetry policies [Errors: !_AD_ERR!].
    call :FINISH_CMD _AD_SUM !_SUB_RC!
    goto :eof
)

if not exist "!_AD_DRV!\Windows\System32\config\SOFTWARE" (echo !L_ERR_NOWIN! & set "_SUB_RC=1" & call :FINISH_CMD _AD_SUM 1 & goto :eof)

"%REG_EXE%" load "!HIVE_SW!" "!_AD_DRV!\Windows\System32\config\SOFTWARE" >nul 2>&1
if not errorlevel 1 (
    call :WRITE_ADS_SW "!HIVE_SW!"
    call :UNLOAD_HIVE_SAFE "!HIVE_SW!"
    echo [OK] Applied SOFTWARE Ads/Telemetry policies [!_AD_DRV!].
) else (
    echo [WARNING] Could not load SOFTWARE hive on !_AD_DRV!.
    set "_SUB_RC=1"
)

if exist "!_AD_DRV!\Users\Default\NTUSER.DAT" (
    "%REG_EXE%" load "!HIVE_DEF!" "!_AD_DRV!\Users\Default\NTUSER.DAT" >nul 2>&1
    if not errorlevel 1 (
        call :WRITE_ADS_USER "!HIVE_DEF!"
        call :UNLOAD_HIVE_SAFE "!HIVE_DEF!"
        echo [OK] Applied Default User ContentDelivery/Ads policies [!_AD_DRV!].
    ) else (
        echo [WARNING] Could not load Default User NTUSER.DAT on !_AD_DRV!.
        set "_SUB_RC=1"
    )
)

if exist "!_AD_DRV!\Windows\System32\config\SYSTEM" (
    "%REG_EXE%" load "!HIVE_SYS!" "!_AD_DRV!\Windows\System32\config\SYSTEM" >nul 2>&1
    if not errorlevel 1 (
        set "_CS_NAME=ControlSet001"
        for /f "tokens=1,3" %%A in ('"%REG_EXE%" query "!HIVE_SYS!\Select" /v Current 2^>nul') do (
            if /i "%%A"=="Current" (
                if /i "%%B"=="0x2" set "_CS_NAME=ControlSet002"
                if /i "%%B"=="0x3" set "_CS_NAME=ControlSet003"
            )
        )
        "%REG_EXE%" add "!HIVE_SYS!\!_CS_NAME!\Services\DiagTrack" /v Start /t REG_DWORD /d 4 /f >nul 2>&1 || set /a _AD_ERR+=1
        "%REG_EXE%" add "!HIVE_SYS!\!_CS_NAME!\Services\dmwappushservice" /v Start /t REG_DWORD /d 4 /f >nul 2>&1 || set /a _AD_ERR+=1
        call :UNLOAD_HIVE_SAFE "!HIVE_SYS!"
        echo [OK] Disabled DiagTrack/Telemetry services [!_AD_DRV!].
    ) else (
        echo [WARNING] Could not load SYSTEM hive on !_AD_DRV!.
        set "_SUB_RC=1"
    )
)
if not "!_AD_ERR!"=="0" (
    echo [WARNING] !_AD_ERR! registry value[s] failed to write.
    set "_SUB_RC=1"
)
call :FINISH_CMD _AD_SUM !_SUB_RC!
goto :eof

:WRITE_ADS_SW
set "_SWB=%~1"
"%REG_EXE%" add "!_SWB!\Policies\Microsoft\Windows\DataCollection" /v AllowTelemetry /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_SWB!\Policies\Microsoft\Windows\DataCollection" /v DoNotShowFeedbackNotifications /t REG_DWORD /d 1 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_SWB!\Microsoft\Windows\CurrentVersion\Policies\DataCollection" /v AllowTelemetry /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_SWB!\Policies\Microsoft\Windows\CloudContent" /v DisableWindowsConsumerFeatures /t REG_DWORD /d 1 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_SWB!\Policies\Microsoft\Windows\CloudContent" /v DisableSoftLanding /t REG_DWORD /d 1 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_SWB!\Policies\Microsoft\Windows\CloudContent" /v DisableCloudOptimizedContent /t REG_DWORD /d 1 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_SWB!\Policies\Microsoft\Windows\AdvertisingInfo" /v DisabledByGroupPolicy /t REG_DWORD /d 1 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_SWB!\Policies\Microsoft\Windows\Windows Search" /v AllowCortana /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_SWB!\Policies\Microsoft\Windows\System" /v EnableActivityFeed /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_SWB!\Policies\Microsoft\Windows\System" /v PublishUserActivities /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
goto :eof

:WRITE_ADS_USER
set "_UB=%~1"
set "_CDM=!_UB!\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
for %%V in (
    ContentDeliveryAllowed OemPreInstalledAppsEnabled PreInstalledAppsEnabled
    PreInstalledAppsEverEnabled SilentInstalledAppsEnabled SystemPaneSuggestionsEnabled
    SoftLandingEnabled SubscribedContent-338388Enabled SubscribedContent-338389Enabled
    SubscribedContent-338393Enabled SubscribedContent-353694Enabled SubscribedContent-353696Enabled
) do (
    "%REG_EXE%" add "!_CDM!" /v %%V /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
)
"%REG_EXE%" add "!_UB!\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" /v Enabled /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_UB!\Software\Microsoft\Windows\CurrentVersion\Privacy" /v TailoredExperiencesWithDiagnosticDataEnabled /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_UB!\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v Start_IrisRecommendations /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_UB!\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v ShowSyncProviderNotifications /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_UB!\Software\Policies\Microsoft\Windows\Explorer" /v DisableSearchBoxSuggestions /t REG_DWORD /d 1 /f >nul 2>&1 || set /a _AD_ERR+=1
"%REG_EXE%" add "!_UB!\Software\Microsoft\Siuf\Rules" /v NumberOfSIUFInPeriod /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _AD_ERR+=1
goto :eof

:APPLY_DEBLOAT_PRESET
set "_SUB_RC=0"
set "_DB_DRV=%~1"
set "_D_TGT=/Image:!_DB_DRV!\"
if "%IS_WINPE%"=="0" if /i "!_DB_DRV!"=="%SystemDrive%" set "_D_TGT=/Online"
set "_RM_CNT=0"
set "_RM_FAIL=0"
set "_DB_SUM=dism !_D_TGT! /Remove-ProvisionedAppxPackage [Safe Preset]"
call :ANNOUNCE_CMD _DB_SUM
if "!READ_ONLY!"=="1" (
    call :FINISH_CMD _DB_SUM RO
    goto :eof
)
call :ENSURE_WORK_TMP
call :PREP_PE_SCRATCH "!_DB_DRV!" _DB_SCR _DB_SCR_D
echo Scanning provisioned Appx packages on !_DB_DRV! ...
"!DISM_EXE!" /English !_D_TGT! /Get-ProvisionedAppxPackages !_DB_SCR! > "%APPX_TMP%" 2>&1
set "_SUB_RC=!ERRORLEVEL!"
if not "!_SUB_RC!"=="0" (
    echo [ERROR] DISM /Get-ProvisionedAppxPackages failed [Code: !_SUB_RC!].
    echo         Older WinPE may not support servicing newer Windows 11 images.
    del /f /q "%APPX_TMP%" >nul 2>&1
    call :CLEAN_PE_SCRATCH _DB_SCR_D
    call :FINISH_CMD _DB_SUM !_SUB_RC!
    goto :eof
)
for /f "usebackq tokens=1,2 delims=:" %%A in ("%APPX_TMP%") do (
    set "_AK=%%A"
    set "_AK=!_AK: =!"
    if /i "!_AK!"=="PackageName" (
        set "_PKG=%%B"
        set "_PKG=!_PKG: =!"
        for /f "tokens=1 delims=_" %%N in ("!_PKG!") do set "_PNAME=%%N"
        set "_HIT=0"
        for %%M in (!BLOAT_LIST!) do (
            if /i "!_PNAME!"=="%%M" set "_HIT=1"
        )
        if "!_HIT!"=="1" (
            echo   Removing !_PKG! ...
            >>"%LOG_FILE%" echo [%DATE% %TIME%] CMD: dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_PKG!
            "!DISM_EXE!" /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_PKG! !_DB_SCR! >nul 2>&1
            if not errorlevel 1 (set /a _RM_CNT+=1) else (set /a _RM_FAIL+=1)
        )
    )
)
del /f /q "%APPX_TMP%" >nul 2>&1
call :CLEAN_PE_SCRATCH _DB_SCR_D
echo [OK] Removed !_RM_CNT! preset bloatware package[s] on !_DB_DRV! [Failed/Skipped: !_RM_FAIL!].
if not "!_RM_FAIL!"=="0" set "_SUB_RC=!_RM_FAIL!"
set "_DB_SUM=dism !_D_TGT! /Remove-Appx [Preset OK:!_RM_CNT! Fail:!_RM_FAIL!]"
call :FINISH_CMD _DB_SUM !_RM_FAIL!
goto :eof

:APPLY_WTG_POLICY
set "_SUB_RC=0"
set "_WT_ERR=0"
set "_WT_DRV=%~1"
set "_WT_SUM=reg add [WTG PortableOS=1 / Hiberboot=0 / SAN:!WTG_SAN_SHIELD! on !_WT_DRV!]"
call :ANNOUNCE_CMD _WT_SUM
if "!READ_ONLY!"=="1" (
    call :FINISH_CMD _WT_SUM RO
    goto :eof
)
set "_SYS_HIVE=!_WT_DRV!\Windows\System32\config\SYSTEM"
if not exist "!_SYS_HIVE!" (echo !L_ERR_NOWIN! & set "_SUB_RC=1" & call :FINISH_CMD _WT_SUM 1 & goto :eof)
"%REG_EXE%" load "!HIVE_SYS!" "!_SYS_HIVE!" >nul || (echo [ERROR] reg load SYSTEM failed & set "_SUB_RC=1" & call :FINISH_CMD _WT_SUM 1 & goto :eof)
set "_CS_NAME=ControlSet001"
for /f "tokens=1,3" %%A in ('"%REG_EXE%" query "!HIVE_SYS!\Select" /v Current 2^>nul') do (
    if /i "%%A"=="Current" (
        if /i "%%B"=="0x2" set "_CS_NAME=ControlSet002"
        if /i "%%B"=="0x3" set "_CS_NAME=ControlSet003"
    )
)
"%REG_EXE%" add "!HIVE_SYS!\!_CS_NAME!\Control" /v PortableOperatingSystem /t REG_DWORD /d 1 /f >nul 2>&1 || set /a _WT_ERR+=1
"%REG_EXE%" add "!HIVE_SYS!\!_CS_NAME!\Control\Session Manager\Power" /v HiberbootEnabled /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _WT_ERR+=1
"%REG_EXE%" add "!HIVE_SYS!\!_CS_NAME!\Control\Power" /v HibernateEnabled /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _WT_ERR+=1
"%REG_EXE%" add "!HIVE_SYS!\!_CS_NAME!\Policies\Microsoft\PortableOperatingSystem" /v Sleep /t REG_DWORD /d 0 /f >nul 2>&1 || set /a _WT_ERR+=1
if "!WTG_SAN_SHIELD!"=="Y" (
    "%REG_EXE%" add "!HIVE_SYS!\!_CS_NAME!\Services\partmgr\Parameters" /v SanPolicy /t REG_DWORD /d 4 /f >nul 2>&1 || set /a _WT_ERR+=1
) else (
    "%REG_EXE%" delete "!HIVE_SYS!\!_CS_NAME!\Services\partmgr\Parameters" /v SanPolicy /f >nul 2>&1
)
call :UNLOAD_HIVE_SAFE "!HIVE_SYS!"
if not "!_WT_ERR!"=="0" set "_SUB_RC=1"
if "!_SUB_RC!"=="0" (
    echo [OK] Applied WTG PortableOperatingSystem=1 and Power/SAN tweaks [!_WT_DRV!].
) else (
    echo [WARNING] WTG policy completed with !_WT_ERR! error[s] [!_WT_DRV!].
)
call :FINISH_CMD _WT_SUM !_SUB_RC!
goto :eof

:AUTO_DETECT_IMG
set "AUTO_CNT=0"
set "AUTO_DRVS="
set "IMG_SRC_NOTE="
for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z X) do (
    "%REG_EXE%" query "HKCU\Network\%%D" >nul 2>&1
    if errorlevel 1 (
        if exist "%%D:\" (
            for %%P in (
                "%%D:\sources\install.wim"
                "%%D:\sources\install.esd"
                "%%D:\sources\install.swm"
                "%%D:\ExtractedWIM\install.wim"
                "%%D:\ExtractedWIM\install.esd"
                "%%D:\ExtractedWIM\install.swm"
            ) do (
                if exist "%%~P" (
                    set /a AUTO_CNT+=1
                    if not defined AUTO_DRVS (
                        set "AUTO_DRVS=%%D:"
                    ) else (
                        if "!AUTO_DRVS:%%D:=!"=="!AUTO_DRVS!" set "AUTO_DRVS=!AUTO_DRVS!, %%D:"
                    )
                    if not defined IMG_PATH (
                        set "IMG_PATH=%%~P"
                        set "IMG_SRC_NOTE=Auto"
                    )
                )
            )
        )
    )
)
goto :eof

:FIND_7Z
:: Prefer trusted Program Files locations first; verify 7z.dll co-exists; flag portable binary
set "SEVENZ="
set "SEVENZ_PORTABLE=0"
if exist "%ProgramFiles%\7-Zip\7z.exe" if exist "%ProgramFiles%\7-Zip\7z.dll" set "SEVENZ=%ProgramFiles%\7-Zip\7z.exe"
if not defined SEVENZ if exist "%ProgramFiles(x86)%\7-Zip\7z.exe" if exist "%ProgramFiles(x86)%\7-Zip\7z.dll" set "SEVENZ=%ProgramFiles(x86)%\7-Zip\7z.exe"
if not defined SEVENZ if exist "%~dp07z.exe" if exist "%~dp07z.dll" (
    set "SEVENZ=%~dp07z.exe"
    set "SEVENZ_PORTABLE=1"
)
if not defined SEVENZ if exist "%~dp0tools\7z.exe" if exist "%~dp0tools\7z.dll" (
    set "SEVENZ=%~dp0tools\7z.exe"
    set "SEVENZ_PORTABLE=1"
)
if defined SEVENZ call :CLEAN_INPUT SEVENZ
goto :eof

:FIND_OSCDIMG
:: Prefer trusted Windows ADK locations matching native arch first, then script folder
set "OSCDIMG="
set "OSCDIMG_PORTABLE=0"
set "_ADK_X64=Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe"
set "_ADK_ARM=Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\arm64\Oscdimg\oscdimg.exe"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" (
    if exist "%ProgramFiles%\%_ADK_ARM%" set "OSCDIMG=%ProgramFiles%\%_ADK_ARM%"
    if not defined OSCDIMG if exist "%ProgramFiles(x86)%\%_ADK_ARM%" set "OSCDIMG=%ProgramFiles(x86)%\%_ADK_ARM%"
)
if not defined OSCDIMG if exist "%ProgramFiles(x86)%\%_ADK_X64%" set "OSCDIMG=%ProgramFiles(x86)%\%_ADK_X64%"
if not defined OSCDIMG if exist "%ProgramFiles%\%_ADK_X64%" set "OSCDIMG=%ProgramFiles%\%_ADK_X64%"
if not defined OSCDIMG if exist "%ProgramFiles%\%_ADK_ARM%" set "OSCDIMG=%ProgramFiles%\%_ADK_ARM%"
if not defined OSCDIMG if exist "%ProgramFiles(x86)%\%_ADK_ARM%" set "OSCDIMG=%ProgramFiles(x86)%\%_ADK_ARM%"
if not defined OSCDIMG if exist "%~dp0oscdimg.exe" (
    set "OSCDIMG=%~dp0oscdimg.exe"
    set "OSCDIMG_PORTABLE=1"
)
if not defined OSCDIMG if exist "%~dp0tools\oscdimg.exe" (
    set "OSCDIMG=%~dp0tools\oscdimg.exe"
    set "OSCDIMG_PORTABLE=1"
)
if defined OSCDIMG call :CLEAN_INPUT OSCDIMG
goto :eof

:AUTO_DETECT_BCD_STORE
if defined BCD_STORE if not exist "!BCD_STORE!" set "BCD_STORE="
if not defined BCD_STORE if /i not "!BOOT_DRV!"=="AUTO" (
    if exist "!BOOT_DRV!\EFI\Microsoft\Boot\BCD" (
        set "BCD_STORE=!BOOT_DRV!\EFI\Microsoft\Boot\BCD"
    ) else if exist "!BOOT_DRV!\Boot\BCD" (
        set "BCD_STORE=!BOOT_DRV!\Boot\BCD"
    )
)
goto :eof

:BUILD_BCD_OPT
set "BCD_OPT="
if defined BCD_STORE set "BCD_OPT=/store "!BCD_STORE!""
goto :eof

:ENSURE_WORK_TMP
:: Recreate per-session temp dir if removed externally [e.g. temp cleanup between runs]
if "!WORK_TMP_OWNED!"=="1" if not exist "%WORK_TMP%\" mkdir "%WORK_TMP%" >nul 2>&1
if exist "%WORK_TMP%\" (set "DP_WRITE_OK=1") else (set "DP_WRITE_OK=0")
goto :eof

:RUN_DP
set "_DP_ACT=%~1"
set "_DP_ARG=%~2"
if "!IS_ADMIN!"=="0" (
    echo   [READ-ONLY / NoAdmin] Active Drive Letters on Host:
    set "_RO_VOLS="
    for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
        "%REG_EXE%" query "HKCU\Network\%%D" >nul 2>&1
        if errorlevel 1 if exist "%%D:\" set "_RO_VOLS=!_RO_VOLS! %%D:"
    )
    if defined _RO_VOLS (
        echo    !_RO_VOLS!
    ) else (
        echo     [None detected]
    )
    goto :eof
)
call :ENSURE_WORK_TMP
if "!DP_WRITE_OK!"=="0" (
    echo   !L_ERR_DP_TMP!
    goto :eof
)
if /i "!_DP_ACT!"=="OVERVIEW" (
    (
        echo list disk
        echo list volume
        echo exit
    ) > "%DP_SCRIPT%"
) else if /i "!_DP_ACT!"=="VOL" (
    (
        echo list volume
        echo exit
    ) > "%DP_SCRIPT%"
) else if /i "!_DP_ACT!"=="DISK" (
    (
        echo list disk
        echo exit
    ) > "%DP_SCRIPT%"
) else if /i "!_DP_ACT!"=="PARTS" (
    (
        echo select disk !_DP_ARG!
        echo detail disk
        echo list partition
        echo exit
    ) > "%DP_SCRIPT%"
) else if /i "!_DP_ACT!"=="PARTS_ONLY" (
    (
        echo select disk !_DP_ARG!
        echo list partition
        echo exit
    ) > "%DP_SCRIPT%"
) else if /i "!_DP_ACT!"=="VDETAIL" (
    (
        echo select volume !_DP_ARG!
        echo detail volume
        echo exit
    ) > "%DP_SCRIPT%"
) else (
    goto :eof
)
"%DP_EXE%" /s "%DP_SCRIPT%" > "%DP_OUT%" 2>&1
if defined FINDSTR_EXE (
    "!FINDSTR_EXE!" /v /c:"Microsoft DiskPart" /c:"(C)" /c:"DISKPART>" < "%DP_OUT%"
    if errorlevel 1 if exist "%DP_OUT%" type "%DP_OUT%"
) else (
    "!FIND_EXE!" /v "Microsoft DiskPart" < "%DP_OUT%" > "%DP_OUT%.1"
    "!FIND_EXE!" /v "(C)" < "%DP_OUT%.1" > "%DP_OUT%.2"
    "!FIND_EXE!" /v "DISKPART>" < "%DP_OUT%.2"
    if errorlevel 1 if exist "%DP_OUT%" type "%DP_OUT%"
    del /f /q "%DP_OUT%.1" "%DP_OUT%.2" >nul 2>&1
)
del /f /q "%DP_SCRIPT%" "%DP_OUT%" >nul 2>&1
goto :eof

exit /b 0
@@TC~APP_TITLE=DISM Windows 安裝小幫手 v0.12rc@@
@@TC~MODE_PE=Windows PE 安裝程式@@
@@TC~MODE_WIN=已安裝的 Windows@@
@@TC~CUR_CFG=目前設定摘要：@@
@@TC~S_IMG=來源映像@@
@@TC~S_IDX=系統版本@@
@@TC~S_TGT=安裝目標@@
@@TC~S_BCD=開機載入器@@
@@TC~S_OPT=核心選項@@
@@TC~S_TWK=最佳化與 WTG@@
@@TC~S_DRV=插入驅動程式@@
@@TC~NOT_SET=尚未設定，請按 1 掃描或按 I 從 ISO 擷取@@
@@TC~FOUND_MULTI=共偵測到多個映像檔，按 1 切換：@@
@@TC~M1=掃描 / 指定映像檔 (.wim / .esd / .swm)@@
@@TC~M2=讀取映像版本清單並選擇索引 (DISM /Get-WimInfo)@@
@@TC~M3=DiskPart 磁碟管理工具 (檢視 / 一鍵 UEFI 或 MBR / 格式化 / 掛接 EFI)@@
@@TC~M4=設定安裝目標、開機引導與核心選項 (Compact / Verify)@@
@@TC~M5=驅動程式工具 (從線上 / 離線系統 / ISO / WIM / ESD 匯出並插入)@@
@@TC~M6=BCD 開機功能表管理工具 (加入新系統 / 設預設 / 改名 / 刪除)@@
@@TC~M7=BitLocker 控制與管理 (預設停用自動加密 / 離線原則 / manage-bde)@@
@@TC~M8=OOBE 自動安裝 XML (預設略過 Microsoft 帳戶與 Wi-Fi，手動輸入本機帳戶)@@
@@TC~MO=系統最佳化與精簡 (關閉廣告與診斷資料 / 純 DISM 移除佈建應用程式)@@
@@TC~MW=Windows To Go (WTG) 可攜式系統模式與 USB 磁碟機分割@@
@@TC~MI=ISO 工具 (從 ISO 擷取映像檔 / 一鍵打包工具或資料夾為 ISO)@@
@@TC~ML=切換介面語言 (英 / 繁 / 簡)@@
@@TC~MC=複製完整步驟 9 安裝指令@@
@@TC~M9=開始執行 DISM 安裝 Windows (或複製 / 匯出)@@
@@TC~M0=結束@@
@@TC~BACK=返回主功能表@@
@@TC~DOCK_HDR=底部指令區 - 最近 4 筆@@
@@TC~DOCK_EMPTY=(尚未執行任何指令)@@
@@TC~DOCK_NEXT=預覽 9@@
@@TC~PREV_HDR=指令預覽@@
@@TC~P_OPT=請輸入選項：@@
@@TC~P_PATH=請輸入或拖曳路徑：@@
@@TC~P_INDEX=請輸入版本索引編號 (例如 1 或 6)：@@
@@TC~P_DISKNUM=請輸入磁碟編號 (例如 0)：@@
@@TC~P_VOLNUM=請輸入磁碟區編號 (Volume)：@@
@@TC~P_PARTNUM=請輸入 EFI 磁碟分割編號 (通常為 1)：@@
@@TC~P_EFILTR=EFI 磁碟機代號 (A-Z)@@
@@TC~P_WINLTR=Windows 磁碟機代號 (A-Z)@@
@@TC~P_DRV=請輸入磁碟機代號 (例如 W)：@@
@@TC~P_WIN_DRV=Windows 磁碟機代號@@
@@TC~P_OUT_DIR=輸出資料夾@@
@@TC~SCAN_MSG=正在掃描各磁碟機的 \sources\install.* 與 \ExtractedWIM\install.* ...@@
@@TC~NO_IMG_FOUND=未掃描到現成映像檔，若只有 .iso 請按 I。@@
@@TC~P_IMG_HINT=請輸入上方編號，或拖曳完整檔案路徑 (留空取消)：@@
@@TC~ERR_ADMIN=[錯誤] 請對本檔案按右鍵「以系統管理員身分執行」。@@
@@TC~ERR_NOTFOUND=[錯誤] 找不到路徑：@@
@@TC~ERR_NOIMG=[錯誤] 請先設定來源映像檔。@@
@@TC~ERR_NOIDX=[錯誤] 請先選擇系統版本索引。@@
@@TC~ERR_NOTGT=[錯誤] 請先設定安裝目標磁碟機。@@
@@TC~ERR_NUM=[錯誤] 必須輸入純數字。@@
@@TC~ERR_LTR=[錯誤] 無效的磁碟機代號 (請輸入單一英文字母 A-Z，例如 W 或 W:)。@@
@@TC~ERR_GUID=[錯誤] 無效的 GUID 格式 (必須以大括號包住，例如 {current} 或 {xxxxxxxx-...})。@@
@@TC~ERR_TEXT=[錯誤] 輸入內容包含不允許的特殊字元或結尾反斜線。@@
@@TC~ERR_PATH=[錯誤] 路徑包含無效字元 [| < > ^ % * ? !]、UNC \\、相對磁碟或資料流冒號。@@
@@TC~ERR_ISO=[錯誤] 檔案副檔名必須為 .iso。@@
@@TC~ERR_SCRIPT_EXT=[錯誤] 首次登入指令碼必須為 .cmd 或 .bat 檔案。@@
@@TC~ERR_KEY=[錯誤] 無效的 BitLocker 復原金鑰格式 (必須為 8 組 6 位數字並以連字號分隔)。@@
@@TC~ERR_PKG_KW=[錯誤] 關鍵字僅限包含 A-Z、0-9、句點、連字號與底線。@@
@@TC~ERR_NO_IMAPI=[錯誤] 此環境缺少 PowerShell / IMAPI2FS (請於一般 Windows 執行打包)。@@
@@TC~ERR_ISOLBL=[錯誤] 無效的 ISO 磁碟區標籤 (僅限 A-Z、0-9、_、-，最多 16 字元)。@@
@@TC~ERR_XDRV=[錯誤] 不可使用 WinPE 記憶體磁碟機 X:。@@
@@TC~ERR_SYSDRV=[安全攔截] 不可操作目前正在執行中的系統磁碟機。@@
@@TC~ERR_NOT_NTFS=[安全攔截] 安裝目標磁碟機必須為 NTFS 檔案系統：@@
@@TC~ERR_BCD_PROTECT=[安全攔截] 禁止刪除受保護的系統核心 BCD 項目：@@
@@TC~ERR_BCD_PE_STORE=[安全攔截] 在 WinPE 下請先於 [3-5] 掛接 EFI 並於 [6-6] 指定目標 BCD。@@
@@TC~ERR_BCD_BACKUP=[安全中止] BCD 備份失敗，已取消刪除操作以確保安全。@@
@@TC~ERR_DP_TMP=[安全攔截] 暫存目錄無法寫入，無法執行 DiskPart 指令碼。@@
@@TC~ERR_FMT_PROTECT=[安全攔截] 禁止格式化受保護的磁碟區：@@
@@TC~ERR_DISK_PROTECT=[安全攔截] 該磁碟受保護或無法確認安全性：@@
@@TC~ERR_SAME_LTR=[錯誤] 開機磁碟機與系統磁碟機代號不可相同。@@
@@TC~ERR_SAME_UEFI=[安全攔截] UEFI / ALL / WTG 模式下開機與系統磁碟機代號不可相同 (請指定獨立 FAT32 EFI 或改為 BIOS 模式)。@@
@@TC~ERR_USED=[錯誤] 該磁碟機代號已被佔用：@@
@@TC~ERR_NOWIN=[錯誤] 該磁碟機找不到有效的 Windows 安裝目錄。@@
@@TC~ERR_DISM_READ=[錯誤] DISM 無法讀取此映像檔。@@
@@TC~ERR_WTG_BOOT=[安全攔截] WTG 模式必須明確指定 USB 開機磁碟機代號，不可使用 AUTO。@@
@@TC~ERR_RESERVE_USR=[錯誤] 不可使用 Windows 內建保留帳戶名稱。@@
@@TC~ERR_SAME_USER_COMP=[錯誤] 電腦名稱與本機使用者名稱不可相同。@@
@@TC~WARN_WIPE=[警告] DiskPart clean 將徹底清除所選磁碟的所有資料。@@
@@TC~WARN_NOT_OSDISK=[確認] 請核對上方磁碟分割不是您目前執行中的系統磁碟。@@
@@TC~DP1=檢視指定磁碟的磁碟分割 (list partition)@@
@@TC~DP2=一鍵分割整顆磁碟：UEFI / GPT 標準配置 (清除整碟！EFI+MSR+Win)@@
@@TC~DP3=一鍵分割整顆磁碟：Legacy BIOS / MBR 配置 (清除整碟！使用中主分割)@@
@@TC~DP4=快速格式化單一磁碟區為 NTFS (保留同磁碟其他磁碟分割)@@
@@TC~DP5=掛接既有隱藏 EFI 磁碟分割並指派磁碟機代號@@
@@TC~DP6=移除指定磁碟區的磁碟機代號 (隱藏 EFI 用)@@
@@TC~DP7=執行原生 DiskPart 互動模式 (同步執行)@@
@@TC~TB1=設定安裝目標磁碟機@@
@@TC~TB2=設定 BCDBoot (開機磁碟機 / 韌體模式 / 保留原預設)@@
@@TC~TB3=切換 Compact OS 壓縮安裝 (/Compact)@@
@@TC~TB4=切換驗證映像完整性 (/Verify)@@
@@TC~TB5=切換安裝時禁止 BitLocker 自動裝置加密@@
@@TC~TB6=切換安裝時自動略過 OOBE 的 Microsoft 帳戶與 Wi-Fi@@
@@TC~TB7=切換主功能表底部指令區顯示@@
@@TC~TB8=切換唯讀 / 模擬測試模式 (Dry-Run)@@
@@TC~NOTE_26H2_DRV=提示 (Win11 26H2+)：核心強化簽章檢查，建議優先使用 WHCP 簽署的驅動程式。@@
@@TC~DR1=從目前執行中的 Windows 匯出驅動程式 (/Online)@@
@@TC~DR2=從離線 Windows 磁碟機匯出驅動程式 (例如重灌前備份舊 C:\)@@
@@TC~DR3=從 ISO / WIM / ESD / SWM 映像擷取驅動程式 (含純驅動 ISO)@@
@@TC~DR4=立即插入驅動程式到離線 Windows (/Add-Driver)@@
@@TC~DR5=列出 Windows 磁碟機已安裝的協力廠商驅動程式 (/Get-Drivers)@@
@@TC~DR6=設定 / 清除安裝時自動插入的驅動程式資料夾@@
@@TC~DR7=切換允許未簽署驅動程式 (/ForceUnsigned)@@
@@TC~BC1=直接將新安裝的 Windows 加入開機功能表 (BCDBoot)@@
@@TC~BC2=檢視目前開機功能表項目@@
@@TC~BC3=設定預設開機系統與功能表逾時秒數@@
@@TC~BC4=修改開機功能表顯示名稱 (description)@@
@@TC~BC5=刪除開機功能表項目 (/delete)@@
@@TC~BC6=切換目標 BCD 磁碟區 (/store)@@
@@TC~BL1=切換安裝時禁止 BitLocker 自動裝置加密@@
@@TC~BL2=立即寫入或解除 PreventDeviceEncryption 原則 (離線/線上)@@
@@TC~BL3=檢視所有磁碟區 BitLocker 狀態 (manage-bde -status)@@
@@TC~BL4=解除鎖定 BitLocker 加密磁碟機 (48 位復原金鑰或密碼)@@
@@TC~BL5=關閉並解密 BitLocker (manage-bde -off)@@
@@TC~BL6=暫停 / 繼續 BitLocker 保護@@
@@TC~BL7=手動開啟 BitLocker 加密 (manage-bde -on)@@
@@TC~OB1=切換安裝時自動套用 OOBE 略過設定@@
@@TC~OB2=切換本機帳戶模式 (PROMPT 手動輸入名稱 / USER 自動建立)@@
@@TC~OB3=設定自動建立帳戶的使用者名稱與密碼 (USER 模式用)@@
@@TC~OB4=設定 / 清除自訂電腦名稱 (選填)@@
@@TC~OB5=設定 / 清除首次登入自動執行指令碼 (FirstLogonCommands)@@
@@TC~OB6=選擇 XML 處理器架構 (AUTO / amd64 / arm64)@@
@@TC~OB7=立即對離線 Windows 寫入 unattend.xml 與舊版 BypassNRO@@
@@TC~OB8=從離線 Windows 移除 unattend.xml@@
@@TC~OPT_DESC=仿 Dism++ 隱私最佳化與純 DISM 移除佈建應用程式 (免 PowerShell，保留 Microsoft Store 與基礎工具)。@@
@@TC~OP1=切換安裝時自動關閉廣告推廣與診斷資料 (遙測)@@
@@TC~OP2=切換安裝時自動移除預設清單的冗餘佈建應用程式@@
@@TC~OP3=立即對指定 Windows 套用「關閉廣告與診斷資料」(離線/線上)@@
@@TC~OP4=列出指定 Windows 的佈建應用程式清單 (Provisioned Appx)@@
@@TC~OP5=立即執行安全預設清單移除冗餘應用程式 (保留 Store/小算盤/相片)@@
@@TC~OP6=依關鍵字移除指定佈建應用程式 (例如 Xbox、Bing、Clipchamp、Teams)@@
@@TC~WT1=切換安裝為 Windows To Go (WTG) 可攜式系統模式@@
@@TC~WT2=切換屏蔽主機內建磁碟 (SanPolicy=4，防止誤動主機資料)@@
@@TC~WT3=一鍵準備 WTG 外接磁碟：MBR 雙開機 (300MB FAT32 + NTFS，相容 UEFI+BIOS)@@
@@TC~WT4=一鍵準備 WTG 外接磁碟：GPT 純 UEFI (260MB EFI + MSR + NTFS，支援 2TB+ SSD)@@
@@TC~WT5=立即對既有離線 Windows 套用 WTG 登錄參數@@
@@TC~IS1=從 ISO 掛接或擷取安裝映像檔 (Windows 原生 / 7-Zip)@@
@@TC~IS2=一鍵打包本工具為 ISO (DismWinTools.iso，可選附帶驅動與指令碼)@@
@@TC~IS3=將任意資料夾打包為標準資料 ISO (Windows 原生 IMAPI2FS，免管理員)@@
@@TC~IS4=封裝可開機 Windows ISO (UEFI+BIOS 雙開機，需 oscdimg.exe)@@
@@TC~DONE_INSTALL=全部安裝作業已完成，請重新啟動電腦並移除安裝媒體。@@
@@SC~APP_TITLE=DISM Windows 安装助手 v0.12rc@@
@@SC~MODE_PE=Windows PE 安装程序@@
@@SC~MODE_WIN=已安装的 Windows@@
@@SC~CUR_CFG=当前设置摘要：@@
@@SC~S_IMG=源映像@@
@@SC~S_IDX=系统版本@@
@@SC~S_TGT=安装目标@@
@@SC~S_BCD=启动加载程序@@
@@SC~S_OPT=核心选项@@
@@SC~S_TWK=优化与 WTG@@
@@SC~S_DRV=注入驱动@@
@@SC~NOT_SET=尚未设置，请按 1 扫描或按 I 从 ISO 提取@@
@@SC~FOUND_MULTI=共检测到多个映像文件，按 1 切换：@@
@@SC~M1=扫描 / 指定映像文件 (.wim / .esd / .swm)@@
@@SC~M2=读取映像版本列表并选择索引 (DISM /Get-WimInfo)@@
@@SC~M3=DiskPart 磁盘管理工具 (查看 / 一键 UEFI 或 MBR / 格式化 / 装载 EFI)@@
@@SC~M4=设置安装目标、启动引导与核心选项 (Compact / Verify)@@
@@SC~M5=驱动程序工具 (从联机 / 脱机系统 / ISO / WIM / ESD 导出并添加)@@
@@SC~M6=BCD 启动菜单管理工具 (添加新系统 / 设默认 / 重命名 / 删除)@@
@@SC~M7=BitLocker 控制与管理 (默认禁用自动加密 / 脱机策略 / manage-bde)@@
@@SC~M8=OOBE 无人参与 XML (默认跳过 Microsoft 帐户与 Wi-Fi，手动输入本地帐户)@@
@@SC~MO=系统优化与精简 (关闭广告与诊断数据 / 纯 DISM 删除预配应用)@@
@@SC~MW=Windows To Go (WTG) 便携式系统模式与 USB 磁盘分区@@
@@SC~MI=ISO 工具 (从 ISO 提取映像文件 / 一键打包工具或文件夹为 ISO)@@
@@SC~ML=切换界面语言 (英 / 繁 / 简)@@
@@SC~MC=复制完整步骤 9 安装命令@@
@@SC~M9=开始执行 DISM 安装 Windows (或复制 / 导出)@@
@@SC~M0=退出@@
@@SC~BACK=返回主菜单@@
@@SC~DOCK_HDR=底部命令区 - 最近 4 条@@
@@SC~DOCK_EMPTY=(尚未执行任何命令)@@
@@SC~DOCK_NEXT=预览 9@@
@@SC~PREV_HDR=命令预览@@
@@SC~P_OPT=请输入选项：@@
@@SC~P_PATH=请输入或拖放路径：@@
@@SC~P_INDEX=请输入版本索引号 (例如 1 或 6)：@@
@@SC~P_DISKNUM=请输入磁盘编号 (例如 0)：@@
@@SC~P_VOLNUM=请输入卷编号 (Volume)：@@
@@SC~P_PARTNUM=请输入 EFI 分区编号 (通常为 1)：@@
@@SC~P_EFILTR=EFI 驱动器号 (A-Z)@@
@@SC~P_WINLTR=Windows 驱动器号 (A-Z)@@
@@SC~P_DRV=请输入驱动器号 (例如 W)：@@
@@SC~P_WIN_DRV=Windows 驱动器号@@
@@SC~P_OUT_DIR=输出文件夹@@
@@SC~SCAN_MSG=正在扫描各驱动器的 \sources\install.* 与 \ExtractedWIM\install.* ...@@
@@SC~NO_IMG_FOUND=未扫描到现成映像文件，若只有 .iso 请按 I。@@
@@SC~P_IMG_HINT=请输入上方编号，或拖放完整文件路径 (留空取消)：@@
@@SC~ERR_ADMIN=[错误] 请对此文件右键“以管理员身份运行”。@@
@@SC~ERR_NOTFOUND=[错误] 找不到路径：@@
@@SC~ERR_NOIMG=[错误] 请先设置源映像文件。@@
@@SC~ERR_NOIDX=[错误] 请先选择系统版本索引。@@
@@SC~ERR_NOTGT=[错误] 请先设置安装目标驱动器。@@
@@SC~ERR_NUM=[错误] 必须输入纯数字。@@
@@SC~ERR_LTR=[错误] 无效的驱动器号 (请输入单个英文字母 A-Z，例如 W 或 W:)。@@
@@SC~ERR_GUID=[错误] 无效的 GUID 格式 (必须以大括号包围，例如 {current} 或 {xxxxxxxx-...})。@@
@@SC~ERR_TEXT=[错误] 输入内容包含不允许的特殊字符或末尾反斜线。@@
@@SC~ERR_PATH=[错误] 路径包含无效字符 [| < > ^ % * ? !]、UNC \\、相对磁盘或数据流冒号。@@
@@SC~ERR_ISO=[错误] 文件扩展名必须为 .iso。@@
@@SC~ERR_SCRIPT_EXT=[错误] 首次登录脚本必须为 .cmd 或 .bat 文件。@@
@@SC~ERR_KEY=[错误] 无效的 BitLocker 恢复密钥格式 (必须为 8 组 6 位数字并以连字符分隔)。@@
@@SC~ERR_PKG_KW=[错误] 关键词仅限包含 A-Z、0-9、句点、连字符与下划线。@@
@@SC~ERR_NO_IMAPI=[错误] 此环境缺少 PowerShell / IMAPI2FS (请在常规 Windows 执行打包)。@@
@@SC~ERR_ISOLBL=[错误] 无效的 ISO 卷标 (仅限 A-Z、0-9、_、-，最多 16 字符)。@@
@@SC~ERR_XDRV=[错误] 不可使用 WinPE 内存驱动器 X:。@@
@@SC~ERR_SYSDRV=[安全拦截] 不可操作当前正在运行的系统驱动器。@@
@@SC~ERR_NOT_NTFS=[安全拦截] 安装目标驱动器必须为 NTFS 文件系统：@@
@@SC~ERR_BCD_PROTECT=[安全拦截] 禁止删除受保护的系统核心 BCD 项：@@
@@SC~ERR_BCD_PE_STORE=[安全拦截] 在 WinPE 下请先于 [3-5] 装载 EFI 并于 [6-6] 指定目标 BCD。@@
@@SC~ERR_BCD_BACKUP=[安全中止] BCD 备份失败，已取消删除操作以确保安全。@@
@@SC~ERR_DP_TMP=[安全拦截] 临时目录无法写入，无法执行 DiskPart 脚本。@@
@@SC~ERR_FMT_PROTECT=[安全拦截] 禁止格式化受保护的卷：@@
@@SC~ERR_DISK_PROTECT=[安全拦截] 该磁盘受保护或无法确认安全性：@@
@@SC~ERR_SAME_LTR=[错误] 启动驱动器号与系统驱动器号不可相同。@@
@@SC~ERR_SAME_UEFI=[安全拦截] UEFI / ALL / WTG 模式下启动与系统驱动器号不可相同 (请指定独立 FAT32 EFI 或改为 BIOS 模式)。@@
@@SC~ERR_USED=[错误] 该驱动器号已被占用：@@
@@SC~ERR_NOWIN=[错误] 该驱动器找不到有效的 Windows 安装目录。@@
@@SC~ERR_DISM_READ=[错误] DISM 无法读取此映像文件。@@
@@SC~ERR_WTG_BOOT=[安全拦截] WTG 模式必须明确指定 USB 启动驱动器号，不可使用 AUTO。@@
@@SC~ERR_RESERVE_USR=[错误] 不可使用 Windows 内置保留帐户名称。@@
@@SC~ERR_SAME_USER_COMP=[错误] 计算机名与本地用户名不可相同。@@
@@SC~WARN_WIPE=[警告] DiskPart clean 将彻底清除所选磁盘的所有数据。@@
@@SC~WARN_NOT_OSDISK=[确认] 请核对上方分区不是您当前运行的系统磁盘。@@
@@SC~DP1=查看指定磁盘的分区 (list partition)@@
@@SC~DP2=一键分区整块磁盘：UEFI / GPT 标准配置 (清除整盘！EFI+MSR+Win)@@
@@SC~DP3=一键分区整块磁盘：Legacy BIOS / MBR 配置 (清除整盘！活动主分区)@@
@@SC~DP4=快速格式化单个卷为 NTFS (保留同磁盘其他分区)@@
@@SC~DP5=装载现有隐藏 EFI 分区并分配驱动器号@@
@@SC~DP6=删除指定卷的驱动器号 (隐藏 EFI 用)@@
@@SC~DP7=运行原生 DiskPart 交互模式 (同步运行)@@
@@SC~TB1=设置安装目标驱动器@@
@@SC~TB2=设置 BCDBoot (启动驱动器 / 固件模式 / 保留原默认)@@
@@SC~TB3=切换 Compact OS 压缩安装 (/Compact)@@
@@SC~TB4=切换验证映像完整性 (/Verify)@@
@@SC~TB5=切换安装时禁用 BitLocker 自动设备加密@@
@@SC~TB6=切换安装时自动跳过 OOBE 的 Microsoft 帐户与 Wi-Fi@@
@@SC~TB7=切换主菜单底部命令区显示@@
@@SC~TB8=切换只读 / 模拟测试模式 (Dry-Run)@@
@@SC~NOTE_26H2_DRV=提示 (Win11 26H2+)：内核强化签名校验，建议优先使用 WHCP 签名的驱动程序。@@
@@SC~DR1=从当前运行的 Windows 导出驱动程序 (/Online)@@
@@SC~DR2=从脱机 Windows 驱动器导出驱动程序 (例如重装前备份旧 C:\)@@
@@SC~DR3=从 ISO / WIM / ESD / SWM 映像提取驱动程序 (含纯驱动 ISO)@@
@@SC~DR4=立即向脱机 Windows 添加驱动程序 (/Add-Driver)@@
@@SC~DR5=列出 Windows 驱动器已安装的第三方驱动程序 (/Get-Drivers)@@
@@SC~DR6=设置 / 清除安装时自动添加的驱动程序文件夹@@
@@SC~DR7=切换允许未签名驱动程序 (/ForceUnsigned)@@
@@SC~BC1=直接将新安装的 Windows 添加到启动菜单 (BCDBoot)@@
@@SC~BC2=查看当前启动菜单项@@
@@SC~BC3=设置默认启动系统与菜单超时秒数@@
@@SC~BC4=修改启动菜单显示名称 (description)@@
@@SC~BC5=删除启动菜单项 (/delete)@@
@@SC~BC6=切换目标 BCD 驱动器 (/store)@@
@@SC~BL1=切换安装时禁用 BitLocker 自动设备加密@@
@@SC~BL2=立即写入或解除 PreventDeviceEncryption 策略 (脱机/联机)@@
@@SC~BL3=查看所有卷的 BitLocker 状态 (manage-bde -status)@@
@@SC~BL4=解锁 BitLocker 加密驱动器 (48 位恢复密钥或密码)@@
@@SC~BL5=关闭并解密 BitLocker (manage-bde -off)@@
@@SC~BL6=挂起 / 恢复 BitLocker 保护@@
@@SC~BL7=手动开启 BitLocker 加密 (manage-bde -on)@@
@@SC~OB1=切换安装时自动应用 OOBE 跳过设置@@
@@SC~OB2=切换本地帐户模式 (PROMPT 手动输入名称 / USER 自动创建)@@
@@SC~OB3=设置自动创建帐户的用户名与密码 (USER 模式用)@@
@@SC~OB4=设置 / 清除自定义计算机名 (选填)@@
@@SC~OB5=设置 / 清除首次登录自动执行脚本 (FirstLogonCommands)@@
@@SC~OB6=选择 XML 处理器体系结构 (AUTO / amd64 / arm64)@@
@@SC~OB7=立即向脱机 Windows 写入 unattend.xml 与旧版 BypassNRO@@
@@SC~OB8=从脱机 Windows 删除 unattend.xml@@
@@SC~OPT_DESC=仿 Dism++ 隐私优化与纯 DISM 删除预配应用 (免 PowerShell，保留 Microsoft Store 与基础工具)。@@
@@SC~OP1=切换安装时自动关闭广告推广与诊断数据 (遥测)@@
@@SC~OP2=切换安装时自动删除默认列表的冗余预配应用@@
@@SC~OP3=立即对指定 Windows 应用“关闭广告与诊断数据”(脱机/联机)@@
@@SC~OP4=列出指定 Windows 的预配应用列表 (Provisioned Appx)@@
@@SC~OP5=立即执行安全默认列表删除冗余应用 (保留 Store/计算器/照片)@@
@@SC~OP6=按关键词删除指定预配应用 (例如 Xbox、Bing、Clipchamp、Teams)@@
@@SC~WT1=切换安装为 Windows To Go (WTG) 便携式系统模式@@
@@SC~WT2=切换屏蔽主机内置磁盘 (SanPolicy=4，防止误动主机数据)@@
@@SC~WT3=一键准备 WTG 外接磁盘：MBR 双启动 (300MB FAT32 + NTFS，兼容 UEFI+BIOS)@@
@@SC~WT4=一键准备 WTG 外接磁盘：GPT 纯 UEFI (260MB EFI + MSR + NTFS，支持 2TB+ SSD)@@
@@SC~WT5=立即对现有脱机 Windows 应用 WTG 注册表参数@@
@@SC~IS1=从 ISO 装载或提取安装映像文件 (Windows 原生 / 7-Zip)@@
@@SC~IS2=一键打包本工具为 ISO (DismWinTools.iso，可选附带驱动与脚本)@@
@@SC~IS3=将任意文件夹打包为标准数据 ISO (Windows 原生 IMAPI2FS，免管理员)@@
@@SC~IS4=封装可启动 Windows ISO (UEFI+BIOS 双启动，需 oscdimg.exe)@@
@@SC~DONE_INSTALL=全部安装作业已完成，请重启计算机并移除安装介质。@@