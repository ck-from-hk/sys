:: DISM Windows Installer v0.1 - 100% Pure ASCII Single-File Edition
@echo off
setlocal EnableExtensions EnableDelayedExpansion

:: ============================================================================
:: DISM Windows Installer v0.1
:: Project URL: www.github.com/ck-from-hk/sys
:: 100% Pure ASCII Single-File + Runtime Hex-Decoded UTF-8 [EN / TC / SC]
:: Immune to ANSI / UTF-8 / UTF-8 BOM / CRLF / LF / Indentation shifts
:: ============================================================================
set "APP_VER=0.1"
set "APP_URL=www.github.com/ck-from-hk/sys"

:: Capture original console code page for clean restore on exit / EN switch
set "ORIG_CP=437"
for /f "tokens=*" %%C in ('chcp 2^>nul') do (
    for %%W in (%%C) do set "ORIG_CP=%%W"
)
set "ORIG_CP=!ORIG_CP:.=!"
set "CP_CHANGED=0"

:: Default language: English [EN] - press [L] anytime to switch to TC / SC
set "CUR_LANG=EN"
call :LOAD_LANG
title !L_APP_TITLE! - !APP_URL!

:: Detect WinPE vs Installed Windows, and Admin privilege
set "IS_WINPE=0"
reg query "HKLM\SYSTEM\CurrentControlSet\Control\MiniNT" >nul 2>&1
if not errorlevel 1 set "IS_WINPE=1"

set "IS_ADMIN=1"
set "READ_ONLY=0"
if "%IS_WINPE%"=="0" (
    fltmc >nul 2>&1
    if errorlevel 1 (
        set "IS_ADMIN=0"
        set "READ_ONLY=1"
    )
)

:: Ensure writable TEMP directory [fallback to %SystemRoot%\Temp if read-only]
if not defined TEMP set "TEMP=%SystemRoot%\Temp"
if not exist "%TEMP%" mkdir "%TEMP%" >nul 2>&1
echo. > "%TEMP%\._dism_ttest.tmp" 2>nul
if exist "%TEMP%\._dism_ttest.tmp" (
    del /f /q "%TEMP%\._dism_ttest.tmp" >nul 2>&1
) else (
    set "TEMP=%SystemRoot%\Temp"
    if not exist "!TEMP!" mkdir "!TEMP!" >nul 2>&1
)
set "DP_SCRIPT=!TEMP!\dism_dp_tmp.txt"
set "APPX_TMP=!TEMP!\dism_appx_tmp.txt"
set "CLIP_TMP=!TEMP!\dism_clip_tmp.txt"

:: Check clip.exe availability [absent in standard WinPE]
set "HAS_CLIP=0"
if exist "%SystemRoot%\System32\clip.exe" set "HAS_CLIP=1"

:: Determine writable base directory [script folder preferred, else TEMP]
set "WORK_BASE=!TEMP!"
echo. > "%~dp0._dism_wtest.tmp" 2>nul
if exist "%~dp0._dism_wtest.tmp" (
    del /f /q "%~dp0._dism_wtest.tmp" >nul 2>&1
    set "WORK_BASE=%~dp0"
    if "!WORK_BASE:~-1!"=="\" set "WORK_BASE=!WORK_BASE:~0,-1!"
)
set "LOG_FILE=!WORK_BASE!\DismWinInstaller.log"
set "EXPORT_FILE=!WORK_BASE!\DismWinInstaller_Plan.cmd"

set "HAS_BDE=0"
if exist "%SystemRoot%\System32\manage-bde.exe" set "HAS_BDE=1"

:: Default settings
set "IMG_PATH="
set "IMG_SRC_NOTE="
set "AUTO_CNT=0"
set "AUTO_DRVS="
set "WIM_INDEX="
set "TARGET_DRV="
set "BOOT_DRV=AUTO"
set "FW_MODE=ALL"
set "DO_BCD=Y"
set "KEEP_DEF=N"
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
set "DRV_UNSIGNED=N"
set "SEVENZ="
set "BCD_STORE="
set "LOCKED_HIVES="
set "CLIP_MSG="

:: Initialize 4-slot Command Dock ring buffer [7-char tag width: 1.[NoAdmin] ]
set "CH_1="
set "CR_1=-------"
set "CH_2="
set "CR_2=-------"
set "CH_3="
set "CR_3=-------"
set "CH_4="
set "CR_4=-------"

set "BLOAT_LIST=Clipchamp.Clipchamp Microsoft.BingNews Microsoft.BingWeather Microsoft.BingSearch Microsoft.GamingApp Microsoft.GetHelp Microsoft.Getstarted Microsoft.MicrosoftOfficeHub Microsoft.MicrosoftSolitaireCollection Microsoft.People Microsoft.PowerAutomateDesktop Microsoft.Todos Microsoft.WindowsFeedbackHub Microsoft.WindowsMaps Microsoft.XboxApp Microsoft.XboxGamingOverlay Microsoft.XboxIdentityProvider Microsoft.XboxSpeechToTextOverlay Microsoft.Xbox.TCUI Microsoft.YourPhone Microsoft.ZuneMusic Microsoft.ZuneVideo Microsoft.549981C3F5F10 MicrosoftCorporationII.QuickAssist MicrosoftTeams MSTeams Microsoft.Copilot Microsoft.OutlookForWindows Microsoft.WindowsCommunicationsApps Microsoft.SkypeApp Microsoft.MixedReality.Portal Microsoft.3DViewer Microsoft.Microsoft3DViewer Microsoft.Wallet"

call :AUTO_DETECT_IMG
call :FIND_7Z
call :UPDATE_TITLE

:: ============================================================================
:: MAIN MENU [With Bottom 1/4 Command Dock + One-Click Copy]
:: ============================================================================
:MAIN_MENU
call :BUILD_INSTALL_CMDS
cls
echo ============================================================================
if "%IS_WINPE%"=="1" (
    if "!READ_ONLY!"=="1" (
        echo   !L_APP_TITLE!  [!L_MODE_PE! ^| DRY-RUN ^| !CUR_LANG!]
    ) else (
        echo   !L_APP_TITLE!  [!L_MODE_PE! ^| !CUR_LANG!]  !APP_URL!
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
        echo   1. !L_S_IMG! : !IMG_PATH! [!IMG_SRC_NOTE!]
    ) else (
        echo   1. !L_S_IMG! : !IMG_PATH!
    )
    if !AUTO_CNT! GTR 1 (
        echo                 [!L_FOUND_MULTI! !AUTO_CNT! - !AUTO_DRVS!]
    )
) else (
    echo   1. !L_S_IMG! : [!L_NOT_SET!]
)
echo   2. !L_S_IDX! : Index !WIM_INDEX!  ^|  !L_S_TGT! : !TARGET_DRV!
if "!DO_BCD!"=="Y" (
    echo   3. !L_S_BCD! : ON [Boot: !BOOT_DRV! / FW: !FW_MODE! / KeepDef: !KEEP_DEF!]
) else (
    echo   3. !L_S_BCD! : OFF
)
if "!NO_BITLOCKER!"=="Y" (set "BL_TAG=OFF") else (set "BL_TAG=OS")
echo   4. !L_S_OPT! : Compact [!USE_COMPACT!] ^| Verify [!USE_VERIFY!] ^| AutoBL [!BL_TAG!] ^| OOBE [!SKIP_OOBE!/!OOBE_MODE!] ^| RO [!READ_ONLY!]
echo   5. !L_S_TWK! : NoAds/Tel [!NO_ADS!] ^| DebloatAppx [!DEBLOAT_APPX!] ^| WTG [!WTG_MODE! / SAN:!WTG_SAN_SHIELD!]
if defined DRV_DIR (
    echo   6. !L_S_DRV! : !DRV_DIR! [ForceUnsigned: !DRV_UNSIGNED!]
) else (
    echo   6. !L_S_DRV! : [None]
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
echo   [9] !L_M9!
echo   [0] !L_M0!
if "!SHOW_CMD_DOCK!"=="Y" call :DRAW_CMD_DOCK
if defined CLIP_MSG (
    echo   !CLIP_MSG!
    set "CLIP_MSG="
)
echo ============================================================================
set "MENU_SEL="
set /p "MENU_SEL=!L_P_OPT! "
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
if /i "!MENU_SEL!"=="I" goto :OPT_EXTRACT_ISO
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
echo   [2] Traditional Chinese [TC - Runtime UTF-8 Decode]
echo   [3] Simplified Chinese [SC - Runtime UTF-8 Decode]
echo   [0] !L_BACK!
echo ----------------------------------------------------------------------------
if "%IS_WINPE%"=="1" if not "!ORIG_CP!"=="950" if not "!ORIG_CP!"=="936" (
    echo   [NOTE] Non-Chinese WinPE [CP !ORIG_CP!] may lack CJK fonts [square boxes].
    echo          Press [L] then [1] anytime to return to English.
)
set "LG_SEL="
set /p "LG_SEL=!L_P_OPT! "
call :CLEAN_INPUT LG_SEL
if "!LG_SEL!"=="1" (set "CUR_LANG=EN" & call :LOAD_LANG & call :UPDATE_TITLE)
if "!LG_SEL!"=="2" (set "CUR_LANG=TC" & call :LOAD_LANG & call :UPDATE_TITLE)
if "!LG_SEL!"=="3" (set "CUR_LANG=SC" & call :LOAD_LANG & call :UPDATE_TITLE)
goto :MAIN_MENU

:: ============================================================================
:: [1] Scan or Select Image File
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
if "!SCAN_CNT!"=="0" echo   [!L_NO_IMG_FOUND!]
echo.
echo !L_P_IMG_HINT!
set "IN_IMG="
set /p "IN_IMG=!L_P_PATH! "
call :CLEAN_INPUT IN_IMG
if not defined IN_IMG goto :MAIN_MENU

set "MATCHED_SCAN="
for /L %%N in (1,1,!SCAN_CNT!) do (
    if "!IN_IMG!"=="%%N" set "MATCHED_SCAN=!SCAN_%%N!"
)

if defined MATCHED_SCAN (
    set "IMG_PATH=!MATCHED_SCAN!"
    set "IMG_SRC_NOTE=Media"
    set "AUTO_CNT=0"
    set "AUTO_DRVS="
) else (
    if not exist "!IN_IMG!" (
        if "!READ_ONLY!"=="1" (
            echo [READ-ONLY] !L_RO_ALLOW_PATH!
            set "IMG_PATH=!IN_IMG!"
            set "IMG_SRC_NOTE=Virtual"
            set "AUTO_CNT=0"
            set "AUTO_DRVS="
        ) else (
            echo !L_ERR_NOTFOUND! "!IN_IMG!"
            pause
            goto :OPT_SELECT_IMG
        )
    ) else (
        set "IMG_PATH=!IN_IMG!"
        set "IMG_SRC_NOTE=Manual"
        set "AUTO_CNT=0"
        set "AUTO_DRVS="
    )
)
set "WIM_INDEX="
call :WARN_IF_SWM_SUBFILE "!IMG_PATH!"
echo [OK] !IMG_PATH!
pause
goto :OPT_SELECT_INDEX

:: ============================================================================
:: [2] Query WIM/ESD Editions and Select Index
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
set "_RUN_CMD=dism /Get-WimInfo /WimFile:"!IMG_PATH!""
if "!READ_ONLY!"=="1" (
    call :EXEC_VAR _RUN_CMD
    echo [READ-ONLY] !L_RO_MANUAL_IDX!
) else (
    call :EXEC_VAR _RUN_CMD
    if not "!_EXEC_RC!"=="0" (
        echo.
        echo !L_ERR_DISM_READ!
        pause
        goto :MAIN_MENU
    )
)
echo ----------------------------------------------------------------------------
set "IN_IDX="
set /p "IN_IDX=!L_P_INDEX! "
call :CLEAN_INPUT IN_IDX
if not defined IN_IDX goto :MAIN_MENU
call :IS_NUM IN_IDX _IDX_OK
if "!_IDX_OK!"=="0" (
    echo !L_ERR_NUM!
    pause
    goto :OPT_SELECT_INDEX
)
set "WIM_INDEX=!IN_IDX!"
goto :MAIN_MENU

:: ============================================================================
:: [3] DiskPart Disk Management Submenu [Script Preview + One-Click Copy]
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
set "DP_SEL="
set /p "DP_SEL=!L_P_OPT! "
call :CLEAN_INPUT DP_SEL

if "!DP_SEL!"=="1" goto :DP_LIST_PARTS
if "!DP_SEL!"=="2" goto :DP_AUTO_UEFI
if "!DP_SEL!"=="3" goto :DP_AUTO_MBR
if "!DP_SEL!"=="4" goto :DP_FORMAT_VOL
if "!DP_SEL!"=="5" goto :DP_ASSIGN_EFI
if "!DP_SEL!"=="6" goto :DP_REMOVE_LTR
if "!DP_SEL!"=="7" (
    if "!READ_ONLY!"=="1" (
        echo [READ-ONLY] !L_RO_BLOCKED!
        pause
    ) else (
        start "DiskPart" cmd /k diskpart
    )
    goto :OPT_DISKPART_MENU
)
if "!DP_SEL!"=="0" goto :MAIN_MENU
goto :OPT_DISKPART_MENU

:DP_LIST_PARTS
echo.
set "DP_D="
set /p "DP_D=!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_DISKPART_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)
echo ----------------------------------------------------------------------------
set "_DP_SUM=diskpart^> select disk !DP_D! ; detail disk ; list partition"
call :ANNOUNCE_CMD _DP_SUM
if "!IS_ADMIN!"=="1" call :RUN_DP PARTS !DP_D!
call :FINISH_CMD _DP_SUM 0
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
set "DP_D="
set /p "DP_D=!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_DISKPART_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)

if "!IS_ADMIN!"=="1" (
    echo.
    echo --- Current Details and Partitions on Disk !DP_D! ---
    call :RUN_DP PARTS !DP_D!
    echo ----------------------------------------------------------------------------
    if "%IS_WINPE%"=="0" echo !L_WARN_NOT_OSDISK! [Active OS: %SystemDrive%]
    echo.
)

set "EFI_LTR=S"
set "WIN_LTR=W"
set "IN_EL="
set /p "IN_EL=!L_P_EFILTR! [S]: "
call :CLEAN_INPUT IN_EL
if defined IN_EL set "EFI_LTR=!IN_EL!"
set "IN_WL="
set /p "IN_WL=!L_P_WINLTR! [W]: "
call :CLEAN_INPUT IN_WL
if defined IN_WL set "WIN_LTR=!IN_WL!"

call :NORM_LETTER EFI_LTR
call :NORM_LETTER WIN_LTR
if not defined EFI_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if not defined WIN_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!EFI_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!WIN_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)
if /i "!EFI_LTR!"=="!WIN_LTR!" (echo !L_ERR_SAME_LTR! & pause & goto :OPT_DISKPART_MENU)

if "!READ_ONLY!"=="0" (
    call :IS_LETTER_USED !EFI_LTR! _USED_E
    if "!_USED_E!"=="1" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_DISKPART_MENU)
    call :IS_LETTER_USED !WIN_LTR! _USED_W
    if "!_USED_W!"=="1" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_DISKPART_MENU)
)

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
) > "!DP_SCRIPT!"

:DP_UEFI_PROMPT
echo.
echo --- [!L_PREV_HDR!] DiskPart Script for Disk !DP_D! ---
for /f "usebackq delims=" %%L in ("!DP_SCRIPT!") do echo   diskpart^> %%L
echo ----------------------------------------------------------------------------
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
set "_DP_SUM=diskpart^> disk !DP_D! ; clean ; gpt ; efi(260M !EFI_LTR!:) ; win(!WIN_LTR!:)"

if "!READ_ONLY!"=="1" (
    set "DP_CONF="
    set /p "DP_CONF=[READ-ONLY] C=Copy script | A=Apply letters to settings | Enter=Back: "
    call :CLEAN_INPUT DP_CONF
    if /i "!DP_CONF!"=="C" (
        call :COPY_FILE "!DP_SCRIPT!" "DiskPart UEFI Script"
        goto :DP_UEFI_PROMPT
    )
    if /i "!DP_CONF!"=="A" (
        call :ANNOUNCE_CMD _DP_SUM
        call :FINISH_CMD _DP_SUM 0
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!EFI_LTR!:"
        set "FW_MODE=UEFI"
        set "DO_BCD=Y"
        set "KEEP_DEF=N"
        set "WTG_MODE=N"
        set "BCD_STORE="
        echo [READ-ONLY] Applied Target=!TARGET_DRV! Boot=!BOOT_DRV! [UEFI] to settings.
        pause
    )
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    goto :OPT_DISKPART_MENU
)

set "DP_CONF="
set /p "DP_CONF=Type CLEAN!DP_D! to run, or C to copy script [empty cancels]: "
call :CLEAN_INPUT DP_CONF
if /i "!DP_CONF!"=="C" (
    call :COPY_FILE "!DP_SCRIPT!" "DiskPart UEFI Script"
    goto :DP_UEFI_PROMPT
)
if /i not "!DP_CONF!"=="CLEAN!DP_D!" (
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    goto :OPT_DISKPART_MENU
)

call :ANNOUNCE_CMD _DP_SUM
echo.
diskpart /s "!DP_SCRIPT!"
set "DP_RC=!ERRORLEVEL!"
del /f /q "!DP_SCRIPT!" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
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
set "DP_D="
set /p "DP_D=!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_DISKPART_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)

if "!IS_ADMIN!"=="1" (
    echo.
    echo --- Current Details and Partitions on Disk !DP_D! ---
    call :RUN_DP PARTS !DP_D!
    echo ----------------------------------------------------------------------------
    if "%IS_WINPE%"=="0" echo !L_WARN_NOT_OSDISK! [Active OS: %SystemDrive%]
    echo.
)

set "WIN_LTR=W"
set "IN_WL="
set /p "IN_WL=!L_P_WINLTR! [W]: "
call :CLEAN_INPUT IN_WL
if defined IN_WL set "WIN_LTR=!IN_WL!"
call :NORM_LETTER WIN_LTR
if not defined WIN_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!WIN_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)

if "!READ_ONLY!"=="0" (
    call :IS_LETTER_USED !WIN_LTR! _USED_W
    if "!_USED_W!"=="1" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_DISKPART_MENU)
)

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
) > "!DP_SCRIPT!"

:DP_MBR_PROMPT
echo.
echo --- [!L_PREV_HDR!] DiskPart Script for Disk !DP_D! ---
for /f "usebackq delims=" %%L in ("!DP_SCRIPT!") do echo   diskpart^> %%L
echo ----------------------------------------------------------------------------
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
set "_DP_SUM=diskpart^> disk !DP_D! ; clean ; mbr ; primary active(!WIN_LTR!:)"

if "!READ_ONLY!"=="1" (
    set "DP_CONF="
    set /p "DP_CONF=[READ-ONLY] C=Copy script | A=Apply letter to settings | Enter=Back: "
    call :CLEAN_INPUT DP_CONF
    if /i "!DP_CONF!"=="C" (
        call :COPY_FILE "!DP_SCRIPT!" "DiskPart MBR Script"
        goto :DP_MBR_PROMPT
    )
    if /i "!DP_CONF!"=="A" (
        call :ANNOUNCE_CMD _DP_SUM
        call :FINISH_CMD _DP_SUM 0
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!WIN_LTR!:"
        set "FW_MODE=BIOS"
        set "DO_BCD=Y"
        set "KEEP_DEF=N"
        set "WTG_MODE=N"
        set "BCD_STORE="
        echo [READ-ONLY] Applied Target=!TARGET_DRV! Boot=!BOOT_DRV! [BIOS] to settings.
        pause
    )
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    goto :OPT_DISKPART_MENU
)

set "DP_CONF="
set /p "DP_CONF=Type CLEAN!DP_D! to run, or C to copy script [empty cancels]: "
call :CLEAN_INPUT DP_CONF
if /i "!DP_CONF!"=="C" (
    call :COPY_FILE "!DP_SCRIPT!" "DiskPart MBR Script"
    goto :DP_MBR_PROMPT
)
if /i not "!DP_CONF!"=="CLEAN!DP_D!" (
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    goto :OPT_DISKPART_MENU
)

call :ANNOUNCE_CMD _DP_SUM
echo.
diskpart /s "!DP_SCRIPT!"
set "DP_RC=!ERRORLEVEL!"
del /f /q "!DP_SCRIPT!" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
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
set "DP_V="
set /p "DP_V=!L_P_VOLNUM! "
call :CLEAN_INPUT DP_V
if not defined DP_V goto :OPT_DISKPART_MENU
call :IS_NUM DP_V _V_OK
if "!_V_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)

if "!IS_ADMIN!"=="1" (
    echo.
    call :RUN_DP VDETAIL !DP_V!
    echo ----------------------------------------------------------------------------
)
if defined IMG_PATH echo [CHECK] Image Drive: !IMG_PATH:~0,2!
if "%IS_WINPE%"=="0" echo [CHECK] Active OS: %SystemDrive%
echo.

set "FMT_LBL=Windows"
set "IN_LBL="
set /p "IN_LBL=Volume label [A-Z 0-9 _ -, NONE for blank, Enter=Windows]: "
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

(
    echo select volume !DP_V!
    if defined FMT_LBL (
        echo format quick fs=ntfs label="!FMT_LBL!"
    ) else (
        echo format quick fs=ntfs
    )
    echo exit
) > "!DP_SCRIPT!"

:DP_FMT_PROMPT
echo.
echo --- [!L_PREV_HDR!] DiskPart Script ---
for /f "usebackq delims=" %%L in ("!DP_SCRIPT!") do echo   diskpart^> %%L
echo ----------------------------------------------------------------------------
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
set "_DP_SUM=diskpart^> select volume !DP_V! ; format quick fs=ntfs"
if defined FMT_LBL set "_DP_SUM=!_DP_SUM! label="!FMT_LBL!""

if "!READ_ONLY!"=="1" (
    set "DP_CONF="
    set /p "DP_CONF=[READ-ONLY] C=Copy script | Enter=Back: "
    call :CLEAN_INPUT DP_CONF
    if /i "!DP_CONF!"=="C" (
        call :COPY_FILE "!DP_SCRIPT!" "DiskPart Format Script"
        goto :DP_FMT_PROMPT
    )
    call :ANNOUNCE_CMD _DP_SUM
    call :FINISH_CMD _DP_SUM 0
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    goto :OPT_DISKPART_MENU
)

set "DP_CONF="
set /p "DP_CONF=Type FORMAT!DP_V! to run, or C to copy script [empty cancels]: "
call :CLEAN_INPUT DP_CONF
if /i "!DP_CONF!"=="C" (
    call :COPY_FILE "!DP_SCRIPT!" "DiskPart Format Script"
    goto :DP_FMT_PROMPT
)
if /i not "!DP_CONF!"=="FORMAT!DP_V!" (
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    goto :OPT_DISKPART_MENU
)

call :ANNOUNCE_CMD _DP_SUM
diskpart /s "!DP_SCRIPT!"
set "DP_RC=!ERRORLEVEL!"
del /f /q "!DP_SCRIPT!" >nul 2>&1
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
set "DP_D="
set /p "DP_D=!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_DISKPART_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)

if "!IS_ADMIN!"=="1" (
    echo ----------------------------------------------------------------------------
    call :RUN_DP PARTS_ONLY !DP_D!
    echo ----------------------------------------------------------------------------
)
set "DP_P="
set /p "DP_P=!L_P_PARTNUM! "
call :CLEAN_INPUT DP_P
if not defined DP_P goto :OPT_DISKPART_MENU
call :IS_NUM DP_P _P_OK
if "!_P_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_DISKPART_MENU)

set "EFI_LTR=S"
set "IN_EL="
set /p "IN_EL=!L_P_EFILTR! [S]: "
call :CLEAN_INPUT IN_EL
if defined IN_EL set "EFI_LTR=!IN_EL!"
call :NORM_LETTER EFI_LTR
if not defined EFI_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!EFI_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)
if "!READ_ONLY!"=="0" (
    call :IS_LETTER_USED !EFI_LTR! _USED_E
    if "!_USED_E!"=="1" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_DISKPART_MENU)
)

(
    echo select disk !DP_D!
    echo select partition !DP_P!
    echo assign letter=!EFI_LTR!
    echo exit
) > "!DP_SCRIPT!"

set "_DP_SUM=diskpart^> disk !DP_D! ; partition !DP_P! ; assign letter=!EFI_LTR!"
if "!READ_ONLY!"=="1" (
    call :ANNOUNCE_CMD _DP_SUM
    call :FINISH_CMD _DP_SUM 0
    call :COPY_FILE "!DP_SCRIPT!" "DiskPart Assign Script"
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    set "BOOT_DRV=!EFI_LTR!:"
    set "FW_MODE=UEFI"
    set "DO_BCD=Y"
    echo [READ-ONLY] !CLIP_MSG!
    echo [READ-ONLY] Set Boot Drive = !EFI_LTR!: [UEFI] in settings.
    set "CLIP_MSG="
    pause
    goto :OPT_DISKPART_MENU
)

call :ANNOUNCE_CMD _DP_SUM
diskpart /s "!DP_SCRIPT!"
set "DP_RC=!ERRORLEVEL!"
del /f /q "!DP_SCRIPT!" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
    set "BOOT_DRV=!EFI_LTR!:"
    set "FW_MODE=UEFI"
    set "DO_BCD=Y"
    if exist "!EFI_LTR!:\EFI\Microsoft\Boot\BCD" (
        set "BCD_STORE=!EFI_LTR!:\EFI\Microsoft\Boot\BCD"
    ) else (
        set "BCD_STORE="
    )
    echo [OK] EFI = !EFI_LTR!:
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
set "RM_LTR="
set /p "RM_LTR=!L_P_DRV! "
call :CLEAN_INPUT RM_LTR
if not defined RM_LTR goto :OPT_DISKPART_MENU
call :NORM_LETTER RM_LTR
if not defined RM_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="0" if /i "!RM_LTR!:"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!RM_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)

(
    echo select volume !RM_LTR!
    echo remove letter=!RM_LTR!
    echo exit
) > "!DP_SCRIPT!"

set "_DP_SUM=diskpart^> select volume !RM_LTR! ; remove letter=!RM_LTR!"
if "!READ_ONLY!"=="1" (
    call :ANNOUNCE_CMD _DP_SUM
    call :FINISH_CMD _DP_SUM 0
    call :COPY_FILE "!DP_SCRIPT!" "DiskPart Remove Letter Script"
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    echo [READ-ONLY] !CLIP_MSG!
    set "CLIP_MSG="
    pause
    goto :OPT_DISKPART_MENU
)

call :ANNOUNCE_CMD _DP_SUM
diskpart /s "!DP_SCRIPT!"
set "DP_RC=!ERRORLEVEL!"
del /f /q "!DP_SCRIPT!" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
    if /i "!BOOT_DRV!"=="!RM_LTR!:" set "BOOT_DRV=AUTO"
    if /i "!TARGET_DRV!"=="!RM_LTR!:" set "TARGET_DRV="
    if defined BCD_STORE if /i "!BCD_STORE:~0,2!"=="!RM_LTR!:" set "BCD_STORE="
    if defined IMG_PATH if /i "!IMG_PATH:~0,2!"=="!RM_LTR!:" (
        set "IMG_PATH="
        set "IMG_SRC_NOTE="
        set "WIM_INDEX="
    )
    if defined DRV_DIR if /i "!DRV_DIR:~0,2!"=="!RM_LTR!:" set "DRV_DIR="
    if defined OOBE_FIRSTLOGON if /i "!OOBE_FIRSTLOGON:~0,2!"=="!RM_LTR!:" set "OOBE_FIRSTLOGON="
    echo [OK] Removed letter !RM_LTR!: and invalidated referencing paths.
)
pause
goto :OPT_DISKPART_MENU

:: ============================================================================
:: [4] Target Drive, Bootloader and Install Options [Preview + Copy + RO Toggle]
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
echo   Compact [!USE_COMPACT!] ^| Verify [!USE_VERIFY!] ^| AutoBL Off [!NO_BITLOCKER!] ^| OOBE [!SKIP_OOBE!]
echo ----------------------------------------------------------------------------
echo   [1] !L_TB1! [!TARGET_DRV!]
echo   [2] !L_TB2!
echo   [3] !L_TB3! [!USE_COMPACT!]
echo   [4] !L_TB4! [!USE_VERIFY!]
echo   [5] !L_TB5! [!NO_BITLOCKER!]
echo   [6] !L_TB6! [!SKIP_OOBE!]
echo   [7] !L_TB7! [!SHOW_CMD_DOCK!]
echo   [8] !L_TB8! [!READ_ONLY!]
echo   [C] !L_COPY_PREV! [C=Apply / CB=Boot]   ^|   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]
call :FMT_TRUNC PREV_APPLY _PA 63
echo    Apply: !_PA!
if defined PREV_BCD (
    call :FMT_TRUNC PREV_BCD _PB 63
    echo    Boot : !_PB!
) else (
    echo    Boot : [Disabled]
)
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
echo ============================================================================
set "TB_SEL="
set /p "TB_SEL=!L_P_OPT! "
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
        set "CLIP_MSG=[LOCKED] !L_RO_NOADMIN_LOCK!"
    ) else (
        if "!READ_ONLY!"=="0" (set "READ_ONLY=1") else (set "READ_ONLY=0")
        call :UPDATE_TITLE
    )
    goto :OPT_TARGET_BOOT
)
if /i "!TB_SEL!"=="C" (call :COPY_SINGLE_VAR PREV_APPLY "Apply-Image" & goto :OPT_TARGET_BOOT)
if /i "!TB_SEL!"=="CB" (
    if defined PREV_BCD (call :COPY_SINGLE_VAR PREV_BCD "BCDBoot") else (set "CLIP_MSG=[INFO] BCDBoot is disabled.")
    goto :OPT_TARGET_BOOT
)
if "!TB_SEL!"=="0" goto :MAIN_MENU
goto :OPT_TARGET_BOOT

:TB_SET_TARGET
echo.
set "IN_TGT="
set /p "IN_TGT=!L_P_DRV! "
call :CLEAN_INPUT IN_TGT
if not defined IN_TGT goto :OPT_TARGET_BOOT
call :NORM_DRIVE IN_TGT
if not defined IN_TGT (echo !L_ERR_LTR! & pause & goto :OPT_TARGET_BOOT)
if "%IS_WINPE%"=="1" if /i "!IN_TGT!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_TARGET_BOOT)
if "%IS_WINPE%"=="0" if /i "!IN_TGT!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :OPT_TARGET_BOOT)
if not exist "!IN_TGT!\" (
    if "!READ_ONLY!"=="1" (
        echo [READ-ONLY] !L_RO_ALLOW_PATH!
    ) else (
        echo !L_ERR_NOTFOUND! !IN_TGT!\
        pause
        goto :OPT_TARGET_BOOT
    )
)
set "TARGET_DRV=!IN_TGT!"
goto :OPT_TARGET_BOOT

:TB_SET_BOOT
echo.
set "IN_BCD="
set /p "IN_BCD=Run BCDBoot [Y/N, current !DO_BCD!]: "
call :CLEAN_INPUT IN_BCD
if /i "!IN_BCD!"=="Y" set "DO_BCD=Y"
if /i "!IN_BCD!"=="N" set "DO_BCD=N"
if /i not "!DO_BCD!"=="Y" goto :OPT_TARGET_BOOT

echo.
set "IN_BOOT="
set /p "IN_BOOT=Boot/EFI Drive [e.g. S or AUTO, current !BOOT_DRV!]: "
call :CLEAN_INPUT IN_BOOT
if defined IN_BOOT (
    if /i "!IN_BOOT!"=="AUTO" (
        set "BOOT_DRV=AUTO"
    ) else (
        call :NORM_DRIVE IN_BOOT
        if not defined IN_BOOT (echo !L_ERR_LTR! & pause & goto :OPT_TARGET_BOOT)
        if "%IS_WINPE%"=="1" if /i "!IN_BOOT!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_TARGET_BOOT)
        if not exist "!IN_BOOT!\" (
            if "!READ_ONLY!"=="1" (
                echo [READ-ONLY] !L_RO_ALLOW_PATH!
            ) else (
                echo !L_ERR_NOTFOUND! !IN_BOOT!\
                pause
                goto :OPT_TARGET_BOOT
            )
        )
        set "BOOT_DRV=!IN_BOOT!"
    )
)
if /i not "!BOOT_DRV!"=="AUTO" (
    echo.
    set "IN_FW="
    set /p "IN_FW=Firmware [1=ALL, 2=UEFI, 3=BIOS, current !FW_MODE!]: "
    call :CLEAN_INPUT IN_FW
    if "!IN_FW!"=="1" set "FW_MODE=ALL"
    if "!IN_FW!"=="2" set "FW_MODE=UEFI"
    if "!IN_FW!"=="3" set "FW_MODE=BIOS"
)
echo.
set "IN_KD="
set /p "IN_KD=Keep existing default boot order /d [Y/N, current !KEEP_DEF!]: "
call :CLEAN_INPUT IN_KD
if /i "!IN_KD!"=="Y" set "KEEP_DEF=Y"
if /i "!IN_KD!"=="N" set "KEEP_DEF=N"
goto :OPT_TARGET_BOOT

:: ============================================================================
:: [5] DISM Driver Export and Inject Tools [Preview + Copy]
:: ============================================================================
:OPT_DRIVER_MENU
call :BUILD_INSTALL_CMDS
cls
echo ============================================================================
echo  [5] !L_M5!
echo ============================================================================
echo   !L_S_DRV! : !DRV_DIR!  ^|  /ForceUnsigned: [!DRV_UNSIGNED!]
echo   !L_NOTE_26H2_DRV!
echo ----------------------------------------------------------------------------
echo   [1] !L_DR1!
echo   [2] !L_DR2!
echo   [3] !L_DR3!
echo   [4] !L_DR4!
echo   [5] !L_DR5!
echo   [6] !L_DR6!
echo   [7] !L_DR7! [!DRV_UNSIGNED!]
echo   [C] !L_COPY_PREV!   ^|   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]
if defined PREV_DRV (
    call :FMT_TRUNC PREV_DRV _PD 63
    echo    Drv  : !_PD!
) else (
    echo    Drv  : [None - set folder in Option 6 to auto-inject on install]
)
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
echo ============================================================================
set "DRV_SEL="
set /p "DRV_SEL=!L_P_OPT! "
call :CLEAN_INPUT DRV_SEL

if "!DRV_SEL!"=="1" goto :DRV_EXPORT_ONLINE
if "!DRV_SEL!"=="2" goto :DRV_EXPORT_OFFLINE
if "!DRV_SEL!"=="3" goto :DRV_EXPORT_IMAGE
if "!DRV_SEL!"=="4" goto :DRV_INJECT_NOW
if "!DRV_SEL!"=="5" goto :DRV_LIST_INSTALLED
if "!DRV_SEL!"=="6" goto :DRV_SET_AUTODIR
if "!DRV_SEL!"=="7" (if "!DRV_UNSIGNED!"=="N" (set "DRV_UNSIGNED=Y") else (set "DRV_UNSIGNED=N") & goto :OPT_DRIVER_MENU)
if /i "!DRV_SEL!"=="C" (
    if defined PREV_DRV (call :COPY_SINGLE_VAR PREV_DRV "Add-Driver") else (set "CLIP_MSG=[INFO] Driver folder not set.")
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
set "DEF_DRV_OUT=%~d0\ExportedDrivers"
set "DRV_OUT="
set /p "DRV_OUT=!L_P_OUT_DIR! [!DEF_DRV_OUT!]: "
call :CLEAN_INPUT DRV_OUT
if not defined DRV_OUT set "DRV_OUT=!DEF_DRV_OUT!"
if "!DRV_OUT:~-1!"=="\" set "DRV_OUT=!DRV_OUT:~0,-1!"
if "!READ_ONLY!"=="0" (
    if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
    if not exist "!DRV_OUT!\" (echo [ERROR] mkdir failed & pause & goto :OPT_DRIVER_MENU)
)
set "_RUN_CMD=dism /Online /Export-Driver /Destination:"!DRV_OUT!""
call :EXEC_VAR _RUN_CMD
if "!READ_ONLY!"=="1" (pause & goto :OPT_DRIVER_MENU)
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
set "SRC_OS="
set /p "SRC_OS=!L_P_WIN_DRV! "
call :CLEAN_INPUT SRC_OS
if not defined SRC_OS goto :OPT_DRIVER_MENU
call :NORM_DRIVE SRC_OS
if not defined SRC_OS (echo !L_ERR_LTR! & pause & goto :OPT_DRIVER_MENU)
if "%IS_WINPE%"=="1" if /i "!SRC_OS!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_DRIVER_MENU)
if "!READ_ONLY!"=="0" if not exist "!SRC_OS!\Windows\System32" (echo !L_ERR_NOWIN! & pause & goto :OPT_DRIVER_MENU)

set "DEF_DRV_OUT=!SRC_OS!\ExportedDrivers"
if "%IS_WINPE%"=="1" if /i not "%~d0"=="X:" set "DEF_DRV_OUT=%~d0\ExportedDrivers"
set "DRV_OUT="
set /p "DRV_OUT=!L_P_OUT_DIR! [!DEF_DRV_OUT!]: "
call :CLEAN_INPUT DRV_OUT
if not defined DRV_OUT set "DRV_OUT=!DEF_DRV_OUT!"
if "!DRV_OUT:~-1!"=="\" set "DRV_OUT=!DRV_OUT:~0,-1!"
if "!READ_ONLY!"=="0" (
    if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
    if not exist "!DRV_OUT!\" (echo [ERROR] mkdir failed & pause & goto :OPT_DRIVER_MENU)
)

set "_IS_LIVE=0"
if "%IS_WINPE%"=="0" if /i "!SRC_OS!"=="%SystemDrive%" set "_IS_LIVE=1"
if "!_IS_LIVE!"=="1" (
    set "_RUN_CMD=dism /Online /Export-Driver /Destination:"!DRV_OUT!""
) else (
    set "_RUN_CMD=dism /Image:!SRC_OS!\ /Export-Driver /Destination:"!DRV_OUT!""
)
call :EXEC_VAR _RUN_CMD
if "!READ_ONLY!"=="1" (pause & goto :OPT_DRIVER_MENU)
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
set "DRV_SRC_IN="
set /p "DRV_SRC_IN=!L_P_PATH! [Enter=Current]: "
call :CLEAN_INPUT DRV_SRC_IN
if not defined DRV_SRC_IN (
    if defined IMG_PATH (set "DRV_SRC_IN=!IMG_PATH!") else (goto :OPT_DRIVER_MENU)
)
if "!READ_ONLY!"=="0" if not exist "!DRV_SRC_IN!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)

set "DRV_EXT="
for %%F in ("!DRV_SRC_IN!") do set "DRV_EXT=%%~xF"
set "DRV_IMG=!DRV_SRC_IN!"
set "CLEAN_ISO_DIR="

if /i "!DRV_EXT!"==".iso" (
    if "!READ_ONLY!"=="1" (
        call :FIND_7Z
        if defined SEVENZ (
            set "_RO_ISO_CMD="!SEVENZ!" x "!DRV_SRC_IN!" -o"D:\ExportedDrivers" -y"
        ) else (
            set "_RO_ISO_CMD=7z.exe x "!DRV_SRC_IN!" -o"D:\ExportedDrivers" -y"
        )
        call :ANNOUNCE_CMD _RO_ISO_CMD
        call :FINISH_CMD _RO_ISO_CMD 0
        echo [READ-ONLY] Mount ISO first and pass its .wim/.esd path, or use the 7-Zip command above [pushed to Dock].
        pause
        goto :OPT_DRIVER_MENU
    )
    call :FIND_7Z
    if "%IS_WINPE%"=="0" (
        set "ISO_MNT="
        call :MOUNT_ISO_WIN "!DRV_SRC_IN!" ISO_MNT
        if not defined ISO_MNT (pause & goto :OPT_DRIVER_MENU)
        set "DRV_IMG="
        if exist "!ISO_MNT!\sources\" call :PICK_IMG_IN_FOLDER "!ISO_MNT!\sources" DRV_IMG
        if not defined DRV_IMG (
            dir /s /b "!ISO_MNT!\*.inf" >nul 2>&1
            if not errorlevel 1 (
                echo.
                echo [INFO] Detected a Driver ISO [contains .inf files directly on !ISO_MNT!].
                echo   [1] Copy all driver files from !ISO_MNT!\ to a local folder
                echo   [2] Use mounted !ISO_MNT!\ directly as Auto-Inject Drivers Folder
                echo   [0] Cancel
                set "DI_ACT="
                set /p "DI_ACT=Select [1/2/0]: "
                call :CLEAN_INPUT DI_ACT
                if "!DI_ACT!"=="2" (
                    set "DRV_DIR=!ISO_MNT!"
                    echo [OK] Auto-Inject Drivers Folder set to: !DRV_DIR!
                    pause
                    goto :OPT_DRIVER_MENU
                )
                if "!DI_ACT!"=="1" (
                    set "DEF_DRV_OUT=%~d0\ExportedDrivers"
                    set "DRV_OUT="
                    set /p "DRV_OUT=!L_P_OUT_DIR! [!DEF_DRV_OUT!]: "
                    call :CLEAN_INPUT DRV_OUT
                    if not defined DRV_OUT set "DRV_OUT=!DEF_DRV_OUT!"
                    if "!DRV_OUT:~-1!"=="\" set "DRV_OUT=!DRV_OUT:~0,-1!"
                    if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
                    if not exist "!DRV_OUT!\" (echo [ERROR] mkdir failed & pause & goto :OPT_DRIVER_MENU)
                    set "_RUN_CMD=xcopy "!ISO_MNT!\*.*" "!DRV_OUT!\" /E /I /H /Y"
                    call :ANNOUNCE_CMD _RUN_CMD
                    xcopy "!ISO_MNT!\*.*" "!DRV_OUT!\" /E /I /H /Y >nul
                    set "_XC_RC=!ERRORLEVEL!"
                    call :FINISH_CMD _RUN_CMD !_XC_RC!
                    if "!_XC_RC!"=="0" (
                        echo [OK] Copied Driver ISO contents to: "!DRV_OUT!"
                        call :PROMPT_USE_DRV_DIR "!DRV_OUT!"
                    ) else (
                        echo [ERROR] Failed to copy files from !ISO_MNT!\ [Code: !_XC_RC!].
                        pause
                    )
                )
                goto :OPT_DRIVER_MENU
            )
            echo [ERROR] Neither \sources\install.* nor .inf drivers found on !ISO_MNT!\.
            pause
            goto :OPT_DRIVER_MENU
        )
    ) else (
        if not defined SEVENZ (
            set "IN_7Z="
            set /p "IN_7Z=7z.exe path: "
            call :CLEAN_INPUT IN_7Z
            if not defined IN_7Z goto :OPT_DRIVER_MENU
            if not exist "!IN_7Z!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)
            set "SEVENZ=!IN_7Z!"
        )
        echo   [1] Windows Setup ISO [sources\install.*]
        echo   [2] Windows Setup ISO [sources\boot.wim]
        echo   [3] Direct Driver ISO [extract all contents to destination folder]
        set "ISO_T="
        set /p "ISO_T=Select [1/2/3, default 1]: "
        call :CLEAN_INPUT ISO_T
        if "!ISO_T!"=="3" (
            call :RUN_DP VOL
            set "DRV_OUT="
            set /p "DRV_OUT=!L_P_OUT_DIR! [e.g. D:\ExportedDrivers, NOT X:]: "
            call :CLEAN_INPUT DRV_OUT
            if not defined DRV_OUT goto :OPT_DRIVER_MENU
            if "!DRV_OUT:~-1!"=="\" set "DRV_OUT=!DRV_OUT:~0,-1!"
            if /i "!DRV_OUT:~0,2!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_DRIVER_MENU)
            if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
            if not exist "!DRV_OUT!\" (echo [ERROR] mkdir failed & pause & goto :OPT_DRIVER_MENU)
            set "_RUN_CMD="!SEVENZ!" x "!DRV_SRC_IN!" -o"!DRV_OUT!" -y"
            call :EXEC_VAR _RUN_CMD
            if "!_EXEC_RC!"=="0" (
                echo [OK] Extracted Driver ISO to: "!DRV_OUT!"
                call :PROMPT_USE_DRV_DIR "!DRV_OUT!"
            ) else (
                echo [ERROR] 7-Zip extraction failed [Code: !_EXEC_RC!].
                pause
            )
            goto :OPT_DRIVER_MENU
        )
        call :RUN_DP VOL
        set "TMP_I_DRV="
        set /p "TMP_I_DRV=Temp NTFS drive [NOT X:, e.g. D]: "
        call :CLEAN_INPUT TMP_I_DRV
        call :NORM_DRIVE TMP_I_DRV
        if not defined TMP_I_DRV goto :OPT_DRIVER_MENU
        if /i "!TMP_I_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_DRIVER_MENU)
        set "CLEAN_ISO_DIR=!TMP_I_DRV!\DismIsoDrvTmp"
        if exist "!CLEAN_ISO_DIR!\" rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
        mkdir "!CLEAN_ISO_DIR!" >nul 2>&1
        if "!ISO_T!"=="2" (
            set "_RUN_CMD="!SEVENZ!" e "!DRV_SRC_IN!" sources\boot.wim -o"!CLEAN_ISO_DIR!" -y"
        ) else (
            set "_RUN_CMD="!SEVENZ!" e "!DRV_SRC_IN!" sources\install*.wim sources\install*.esd sources\install*.swm -o"!CLEAN_ISO_DIR!" -y"
        )
        call :EXEC_VAR _RUN_CMD
        if not "!_EXEC_RC!"=="0" (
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
    echo [ERROR] Use .iso, .wim, .esd or .swm
    pause
    goto :OPT_DRIVER_MENU
)

if "!READ_ONLY!"=="0" (
    set "_RUN_CMD=dism /Get-WimInfo /WimFile:"!DRV_IMG!""
    call :EXEC_VAR _RUN_CMD
    if not "!_EXEC_RC!"=="0" (
        if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
        pause
        goto :OPT_DRIVER_MENU
    )
)

set "DRV_IDX="
set /p "DRV_IDX=!L_P_INDEX! "
call :CLEAN_INPUT DRV_IDX
if not defined DRV_IDX (
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    goto :OPT_DRIVER_MENU
)
call :IS_NUM DRV_IDX _DI_OK
if "!_DI_OK!"=="0" (
    echo !L_ERR_NUM!
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    pause
    goto :OPT_DRIVER_MENU
)

call :RUN_DP VOL
set "WORK_DRV="
set /p "WORK_DRV=Temp NTFS drive for DISM Mount [NOT FAT32/X:, e.g. D]: "
call :CLEAN_INPUT WORK_DRV
call :NORM_DRIVE WORK_DRV
if not defined WORK_DRV (
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    goto :OPT_DRIVER_MENU
)
if "!READ_ONLY!"=="0" if not exist "!WORK_DRV!\" (
    echo !L_ERR_NOTFOUND! !WORK_DRV!\
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    pause
    goto :OPT_DRIVER_MENU
)
if "%IS_WINPE%"=="1" if /i "!WORK_DRV!"=="X:" (
    echo !L_ERR_XDRV!
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    pause
    goto :OPT_DRIVER_MENU
)

set "DEF_DRV_OUT=!WORK_DRV!\ExportedDrivers"
set "DRV_OUT="
set /p "DRV_OUT=!L_P_OUT_DIR! [!DEF_DRV_OUT!]: "
call :CLEAN_INPUT DRV_OUT
if not defined DRV_OUT set "DRV_OUT=!DEF_DRV_OUT!"
if "!DRV_OUT:~-1!"=="\" set "DRV_OUT=!DRV_OUT:~0,-1!"

set "WORK_DIR=!WORK_DRV!\DismDrvWork"
set "MNT_DIR=!WORK_DIR!\Mount"

if "!READ_ONLY!"=="1" (
    set "_RUN_CMD=dism /Mount-Wim /WimFile:"!DRV_IMG!" /Index:!DRV_IDX! /MountDir:"!MNT_DIR!" /ReadOnly"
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
    pause
    goto :OPT_DRIVER_MENU
)

set "TMP_WIM="
set "MNT_WIM=!DRV_IMG!"
set "MNT_IDX=!DRV_IDX!"
if not exist "!WORK_DIR!\" mkdir "!WORK_DIR!" >nul 2>&1
if exist "!MNT_DIR!\Windows\" (
    echo [INFO] Cleaning up stale DISM mountpoint at "!MNT_DIR!" ...
    dism /Unmount-Wim /MountDir:"!MNT_DIR!" /Discard >nul 2>&1
)
if exist "!MNT_DIR!\" rd /s /q "!MNT_DIR!" >nul 2>&1
mkdir "!MNT_DIR!" >nul 2>&1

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
set "_RUN_CMD=dism /Export-Image /SourceImageFile:"!DRV_IMG!""
if defined DRV_SWM set "_RUN_CMD=!_RUN_CMD! !DRV_SWM!"
set "_RUN_CMD=!_RUN_CMD! /SourceIndex:!DRV_IDX! /DestinationImageFile:"!TMP_WIM!" /Compress:fast"
call :EXEC_VAR _RUN_CMD
if not "!_EXEC_RC!"=="0" (
    if exist "!TMP_WIM!" del /f /q "!TMP_WIM!" >nul 2>&1
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    pause
    goto :OPT_DRIVER_MENU
)
set "MNT_WIM=!TMP_WIM!"
set "MNT_IDX=1"

:DRV_DO_MOUNT
set "_RUN_CMD=dism /Mount-Wim /WimFile:"!MNT_WIM!" /Index:!MNT_IDX! /MountDir:"!MNT_DIR!" /ReadOnly"
call :EXEC_VAR _RUN_CMD
if not "!_EXEC_RC!"=="0" (
    if exist "!TMP_WIM!" del /f /q "!TMP_WIM!" >nul 2>&1
    if defined CLEAN_ISO_DIR rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
    pause
    goto :OPT_DRIVER_MENU
)
set "_RUN_CMD=dism /Image:"!MNT_DIR!" /Export-Driver /Destination:"!DRV_OUT!""
call :EXEC_VAR _RUN_CMD
set "EXP_RC=!_EXEC_RC!"

set "_RUN_CMD=dism /Unmount-Wim /MountDir:"!MNT_DIR!" /Discard"
call :EXEC_VAR _RUN_CMD
if "!_EXEC_RC!"=="0" (
    rd /s /q "!MNT_DIR!" >nul 2>&1
    if defined TMP_WIM if exist "!TMP_WIM!" del /f /q "!TMP_WIM!" >nul 2>&1
    rd "!WORK_DIR!" >nul 2>&1
) else (
    echo [WARNING] Unmount failed. Run manually: dism /Unmount-Wim /MountDir:"!MNT_DIR!" /Discard
)
if defined CLEAN_ISO_DIR if exist "!CLEAN_ISO_DIR!\" rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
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
set "IN_ITGT="
set /p "IN_ITGT=!L_P_WIN_DRV! [!INJ_TGT!]: "
call :CLEAN_INPUT IN_ITGT
if defined IN_ITGT set "INJ_TGT=!IN_ITGT!"
if not defined INJ_TGT goto :OPT_DRIVER_MENU
call :NORM_DRIVE INJ_TGT
if not defined INJ_TGT (echo !L_ERR_LTR! & pause & goto :OPT_DRIVER_MENU)
if "%IS_WINPE%"=="1" if /i "!INJ_TGT!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_DRIVER_MENU)
if "%IS_WINPE%"=="0" if /i "!INJ_TGT!"=="%SystemDrive%" (echo [INFO] Offline Windows only. & pause & goto :OPT_DRIVER_MENU)
if "!READ_ONLY!"=="0" if not exist "!INJ_TGT!\Windows\System32" (echo !L_ERR_NOWIN! & pause & goto :OPT_DRIVER_MENU)

set "INJ_SRC=!DRV_DIR!"
set "IN_ISRC="
set /p "IN_ISRC=!L_P_PATH! [!INJ_SRC!]: "
call :CLEAN_INPUT IN_ISRC
if defined IN_ISRC set "INJ_SRC=!IN_ISRC!"
if not defined INJ_SRC goto :OPT_DRIVER_MENU
if "!INJ_SRC:~-1!"=="\" set "INJ_SRC=!INJ_SRC:~0,-1!"
if "!READ_ONLY!"=="0" if not exist "!INJ_SRC!\" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)

set "_RUN_CMD=dism /Image:!INJ_TGT!\ /Add-Driver /Driver:"!INJ_SRC!" /Recurse"
if "!DRV_UNSIGNED!"=="Y" set "_RUN_CMD=!_RUN_CMD! /ForceUnsigned"
call :EXEC_VAR _RUN_CMD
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
set "IN_LD="
set /p "IN_LD=!L_P_WIN_DRV! [!LST_DRV!]: "
call :CLEAN_INPUT IN_LD
if defined IN_LD set "LST_DRV=!IN_LD!"
if not defined LST_DRV goto :OPT_DRIVER_MENU
call :NORM_DRIVE LST_DRV
if not defined LST_DRV goto :OPT_DRIVER_MENU
if "%IS_WINPE%"=="1" if /i "!LST_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_DRIVER_MENU)

set "_IS_LIVE=0"
if "%IS_WINPE%"=="0" if /i "!LST_DRV!"=="%SystemDrive%" set "_IS_LIVE=1"
if "!_IS_LIVE!"=="1" (
    set "_RUN_CMD=dism /Online /Get-Drivers /Format:Table"
) else (
    set "_RUN_CMD=dism /Image:!LST_DRV!\ /Get-Drivers /Format:Table"
)
call :EXEC_VAR _RUN_CMD
pause
goto :OPT_DRIVER_MENU

:DRV_SET_AUTODIR
cls
echo ============================================================================
echo  [5-6] !L_DR6!
echo ============================================================================
echo Current: !DRV_DIR!
set "IN_AD="
set /p "IN_AD=!L_P_PATH! [CLEAR to remove]: "
call :CLEAN_INPUT IN_AD
if not defined IN_AD goto :OPT_DRIVER_MENU
if /i "!IN_AD!"=="CLEAR" (set "DRV_DIR=" & goto :OPT_DRIVER_MENU)
if "!IN_AD:~-1!"=="\" set "IN_AD=!IN_AD:~0,-1!"
if not exist "!IN_AD!\" (
    if "!READ_ONLY!"=="1" (
        echo [READ-ONLY] !L_RO_ALLOW_PATH!
        pause
    ) else (
        echo !L_ERR_NOTFOUND!
        pause
        goto :OPT_DRIVER_MENU
    )
)
set "DRV_DIR=!IN_AD!"
goto :OPT_DRIVER_MENU

:: ============================================================================
:: [6] BCD Boot Menu Manager [Preview + Copy + GUID Whitelist Validation]
:: ============================================================================
:OPT_BCD_MENU
call :AUTO_DETECT_BCD_STORE
call :BUILD_BCD_OPT
call :BUILD_INSTALL_CMDS
cls
echo ============================================================================
echo  [6] !L_M6!
echo ============================================================================
if defined BCD_STORE (
    echo   BCD Store : !BCD_STORE!
) else (
    echo   BCD Store : [Default / Local]
)
echo ----------------------------------------------------------------------------
echo   [1] !L_BC1!
echo   [2] !L_BC2!
echo   [3] !L_BC3!
echo   [4] !L_BC4!
echo   [5] !L_BC5!
echo   [6] !L_BC6!
echo   [C] !L_COPY_PREV! [C=BCDBoot / CE=BCDEdit]   ^|   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]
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
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
echo ============================================================================
set "BCD_SEL="
set /p "BCD_SEL=!L_P_OPT! "
call :CLEAN_INPUT BCD_SEL

if "!BCD_SEL!"=="1" goto :BCD_ADD_WIN
if "!BCD_SEL!"=="2" goto :BCD_VIEW
if "!BCD_SEL!"=="3" goto :BCD_DEFAULT_TIME
if "!BCD_SEL!"=="4" goto :BCD_RENAME
if "!BCD_SEL!"=="5" goto :BCD_DELETE
if "!BCD_SEL!"=="6" goto :BCD_SET_STORE
if /i "!BCD_SEL!"=="C" (
    if defined PREV_BCD (call :COPY_SINGLE_VAR PREV_BCD "BCDBoot") else (set "CLIP_MSG=[INFO] BCDBoot is disabled.")
    goto :OPT_BCD_MENU
)
if /i "!BCD_SEL!"=="CE" (call :COPY_SINGLE_VAR _P_BCDE "BCDEdit" & goto :OPT_BCD_MENU)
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
set "IN_ADD_WIN="
set /p "IN_ADD_WIN=!L_P_WIN_DRV! [!ADD_WIN!]: "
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
set "IN_ADD_BOOT="
set /p "IN_ADD_BOOT=Boot/EFI Drive [e.g. S or AUTO, current !ADD_BOOT!]: "
call :CLEAN_INPUT IN_ADD_BOOT
if defined IN_ADD_BOOT (
    if /i "!IN_ADD_BOOT!"=="AUTO" (
        set "ADD_BOOT=AUTO"
    ) else (
        call :NORM_DRIVE IN_ADD_BOOT
        if not defined IN_ADD_BOOT (echo !L_ERR_LTR! & pause & goto :OPT_BCD_MENU)
        if "%IS_WINPE%"=="1" if /i "!IN_ADD_BOOT!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BCD_MENU)
        set "ADD_BOOT=!IN_ADD_BOOT!"
    )
)
if "!READ_ONLY!"=="0" if /i not "!ADD_BOOT!"=="AUTO" (
    if not exist "!ADD_BOOT!\" (
        echo !L_ERR_NOTFOUND! !ADD_BOOT!\
        pause
        goto :OPT_BCD_MENU
    )
)

set "ADD_FW=!FW_MODE!"
if /i not "!ADD_BOOT!"=="AUTO" (
    set "IN_AFW="
    set /p "IN_AFW=Firmware [1=ALL, 2=UEFI, 3=BIOS, current !ADD_FW!]: "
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

set "ADD_KD=N"
set "IN_AKD="
set /p "IN_AKD=Keep Default /d [Y/N, default N]: "
call :CLEAN_INPUT IN_AKD
if /i "!IN_AKD!"=="Y" set "ADD_KD=Y"

set "_RUN_CMD=bcdboot !ADD_WIN!\Windows"
if /i not "!ADD_BOOT!"=="AUTO" set "_RUN_CMD=!_RUN_CMD! /s !ADD_BOOT! /f !ADD_FW!"
if /i "!ADD_KD!"=="Y" set "_RUN_CMD=!_RUN_CMD! /d"
call :EXEC_VAR _RUN_CMD
if "!READ_ONLY!"=="0" if "!_EXEC_RC!"=="0" (
    if /i not "!ADD_BOOT!"=="AUTO" (
        if exist "!ADD_BOOT!\EFI\Microsoft\Boot\BCD" (
            set "BCD_STORE=!ADD_BOOT!\EFI\Microsoft\Boot\BCD"
        ) else if exist "!ADD_BOOT!\Boot\BCD" (
            set "BCD_STORE=!ADD_BOOT!\Boot\BCD"
        )
    )
)
pause
goto :OPT_BCD_MENU

:BCD_VIEW
cls
call :BUILD_BCD_OPT
set "_RUN_CMD=bcdedit"
if defined BCD_OPT set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
set "_RUN_CMD=!_RUN_CMD! /enum {bootmgr}"
call :EXEC_VAR _RUN_CMD
echo.
set "_RUN_CMD=bcdedit"
if defined BCD_OPT set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
set "_RUN_CMD=!_RUN_CMD! /enum osloader"
call :EXEC_VAR _RUN_CMD
pause
goto :OPT_BCD_MENU

:BCD_DEFAULT_TIME
cls
call :BUILD_BCD_OPT
if "!IS_ADMIN!"=="1" (
    bcdedit !BCD_OPT! /enum osloader
) else (
    echo [NoAdmin] bcdedit /enum skipped; enter GUID manually [e.g. {current}].
)
echo ----------------------------------------------------------------------------
set "IN_GUID="
set /p "IN_GUID=Default GUID [with braces, empty skips]: "
call :CLEAN_INPUT IN_GUID
if defined IN_GUID (
    call :IS_SAFE_GUID IN_GUID _G_OK
    if "!_G_OK!"=="1" (
        set "_RUN_CMD=bcdedit"
        if defined BCD_OPT set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
        set "_RUN_CMD=!_RUN_CMD! /default !IN_GUID!"
        call :EXEC_VAR _RUN_CMD
    ) else (
        echo !L_ERR_GUID!
    )
)
set "IN_SEC="
set /p "IN_SEC=Timeout seconds [0=immediate boot/no menu, e.g. 5 or 10, empty skips]: "
call :CLEAN_INPUT IN_SEC
if defined IN_SEC (
    call :IS_NUM IN_SEC _SEC_OK
    if "!_SEC_OK!"=="1" (
        set "_RUN_CMD=bcdedit"
        if defined BCD_OPT set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
        set "_RUN_CMD=!_RUN_CMD! /timeout !IN_SEC!"
        call :EXEC_VAR _RUN_CMD
    ) else (
        echo !L_ERR_NUM!
    )
)
pause
goto :OPT_BCD_MENU

:BCD_RENAME
cls
call :BUILD_BCD_OPT
if "!IS_ADMIN!"=="1" (
    bcdedit !BCD_OPT! /enum osloader
) else (
    echo [NoAdmin] bcdedit /enum skipped; enter GUID manually [e.g. {current}].
)
echo ----------------------------------------------------------------------------
set "IN_GUID="
set /p "IN_GUID=GUID [with braces]: "
call :CLEAN_INPUT IN_GUID
if not defined IN_GUID goto :OPT_BCD_MENU
call :IS_SAFE_GUID IN_GUID _G_OK
if "!_G_OK!"=="0" (echo !L_ERR_GUID! & pause & goto :OPT_BCD_MENU)
set "IN_DESC="
set /p "IN_DESC=New display name: "
call :CLEAN_INPUT IN_DESC
if not defined IN_DESC goto :OPT_BCD_MENU
set "_RUN_CMD=bcdedit"
if defined BCD_OPT set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
set "_RUN_CMD=!_RUN_CMD! /set !IN_GUID! description "!IN_DESC!""
call :EXEC_VAR _RUN_CMD
pause
goto :OPT_BCD_MENU

:BCD_DELETE
cls
call :BUILD_BCD_OPT
if "!IS_ADMIN!"=="1" (
    bcdedit !BCD_OPT! /enum osloader
) else (
    echo [NoAdmin] bcdedit /enum skipped; enter GUID manually.
)
echo ----------------------------------------------------------------------------
set "IN_GUID="
set /p "IN_GUID=GUID to delete: "
call :CLEAN_INPUT IN_GUID
if not defined IN_GUID goto :OPT_BCD_MENU
call :IS_SAFE_GUID IN_GUID _G_OK
if "!_G_OK!"=="0" (echo !L_ERR_GUID! & pause & goto :OPT_BCD_MENU)
set "_RUN_CMD=bcdedit"
if defined BCD_OPT set "_RUN_CMD=!_RUN_CMD! !BCD_OPT!"
set "_RUN_CMD=!_RUN_CMD! /delete !IN_GUID!"
if "!READ_ONLY!"=="1" (
    call :EXEC_VAR _RUN_CMD
    pause
    goto :OPT_BCD_MENU
)
set "DEL_CONF="
set /p "DEL_CONF=Type DELETE to confirm: "
call :CLEAN_INPUT DEL_CONF
if /i "!DEL_CONF!"=="DELETE" call :EXEC_VAR _RUN_CMD
pause
goto :OPT_BCD_MENU

:BCD_SET_STORE
cls
call :RUN_DP VOL
echo ----------------------------------------------------------------------------
set "IN_BDRV="
set /p "IN_BDRV=Boot/EFI Drive [e.g. S] or DEFAULT: "
call :CLEAN_INPUT IN_BDRV
if not defined IN_BDRV goto :OPT_BCD_MENU
if /i "!IN_BDRV!"=="DEFAULT" (set "BCD_STORE=" & goto :OPT_BCD_MENU)
call :NORM_DRIVE IN_BDRV
if not defined IN_BDRV goto :OPT_BCD_MENU
if "%IS_WINPE%"=="1" if /i "!IN_BDRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BCD_MENU)
if "!READ_ONLY!"=="1" (
    set "BCD_STORE=!IN_BDRV!\EFI\Microsoft\Boot\BCD"
    echo [READ-ONLY] Virtual BCD Store set to: !BCD_STORE!
    pause
    goto :OPT_BCD_MENU
)
if exist "!IN_BDRV!\EFI\Microsoft\Boot\BCD" (
    set "BCD_STORE=!IN_BDRV!\EFI\Microsoft\Boot\BCD"
) else if exist "!IN_BDRV!\Boot\BCD" (
    set "BCD_STORE=!IN_BDRV!\Boot\BCD"
) else (
    echo !L_ERR_NOTFOUND! BCD
)
pause
goto :OPT_BCD_MENU

:: ============================================================================
:: [7] BitLocker Control and Management [Preview + Copy + Key Masking]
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
echo   [C] !L_COPY_PREV!   ^|   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=<Target>"
set "_P_BLREG=reg add "HKLM\SYSTEM\CurrentControlSet\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d 1 /f"
if "!NO_BITLOCKER!"=="Y" (
    echo    Reg  : reg add "...\Control\BitLocker" /v PreventDeviceEncryption /d 1
    echo    Tgt  : !_PT!\Windows\System32\config\SYSTEM [Auto Encryption OFF]
) else (
    echo    Reg  : [Disabled - OS Default BitLocker behavior on !_PT!]
)
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
echo ============================================================================
set "BL_SEL="
set /p "BL_SEL=!L_P_OPT! "
call :CLEAN_INPUT BL_SEL

if "!BL_SEL!"=="1" (if "!NO_BITLOCKER!"=="Y" (set "NO_BITLOCKER=N") else (set "NO_BITLOCKER=Y") & goto :OPT_BITLOCKER_MENU)
if "!BL_SEL!"=="2" goto :BL_OFFLINE_REG
if "!BL_SEL!"=="3" goto :BL_STATUS
if "!BL_SEL!"=="4" goto :BL_UNLOCK
if "!BL_SEL!"=="5" goto :BL_TURN_OFF
if "!BL_SEL!"=="6" goto :BL_SUSPEND_RESUME
if "!BL_SEL!"=="7" goto :BL_TURN_ON
if /i "!BL_SEL!"=="C" (call :COPY_SINGLE_VAR _P_BLREG "BitLocker Reg" & goto :OPT_BITLOCKER_MENU)
if "!BL_SEL!"=="0" goto :MAIN_MENU
goto :OPT_BITLOCKER_MENU

:BL_OFFLINE_REG
cls
call :RUN_DP VOL
set "BL_DRV=!TARGET_DRV!"
if not defined BL_DRV if "%IS_WINPE%"=="0" set "BL_DRV=%SystemDrive%"
set "IN_BLD="
set /p "IN_BLD=!L_P_WIN_DRV! [!BL_DRV!]: "
call :CLEAN_INPUT IN_BLD
if defined IN_BLD set "BL_DRV=!IN_BLD!"
if not defined BL_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE BL_DRV
if not defined BL_DRV goto :OPT_BITLOCKER_MENU
if "%IS_WINPE%"=="1" if /i "!BL_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_BITLOCKER_MENU)
echo   [1] PreventDeviceEncryption = 1 [Disable Auto]
echo   [2] PreventDeviceEncryption = 0 [OS Default]
set "BL_ACT="
set /p "BL_ACT=Select [1/2]: "
call :CLEAN_INPUT BL_ACT
if "!BL_ACT!"=="1" call :APPLY_BITLOCKER_POLICY "!BL_DRV!" 1
if "!BL_ACT!"=="2" call :APPLY_BITLOCKER_POLICY "!BL_DRV!" 0
pause
goto :OPT_BITLOCKER_MENU

:BL_STATUS
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
set "_RUN_CMD=manage-bde -status"
call :EXEC_VAR _RUN_CMD
pause
goto :OPT_BITLOCKER_MENU

:BL_UNLOCK
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
if "!IS_ADMIN!"=="1" manage-bde -status
set "UL_DRV="
set /p "UL_DRV=!L_P_DRV! "
call :CLEAN_INPUT UL_DRV
if not defined UL_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE UL_DRV
if not defined UL_DRV goto :OPT_BITLOCKER_MENU
echo   [1] 48-digit Recovery Key   [2] Password
set "UL_MODE="
set /p "UL_MODE=Select [1/2]: "
call :CLEAN_INPUT UL_MODE
if "!UL_MODE!"=="1" (
    set "UL_KEY="
    set /p "UL_KEY=Recovery Key [with hyphens]: "
    call :CLEAN_INPUT UL_KEY
    if defined UL_KEY (
        set "_RUN_CMD=manage-bde -unlock !UL_DRV! -RecoveryPassword !UL_KEY!"
        set "_MASK_CMD=manage-bde -unlock !UL_DRV! -RecoveryPassword [REDACTED]"
        call :EXEC_VAR _RUN_CMD _MASK_CMD
        set "UL_KEY="
    )
) else if "!UL_MODE!"=="2" (
    set "_RUN_CMD=manage-bde -unlock !UL_DRV! -Password"
    call :EXEC_VAR _RUN_CMD
)
pause
goto :OPT_BITLOCKER_MENU

:BL_TURN_OFF
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
if "!IS_ADMIN!"=="1" manage-bde -status
set "OFF_DRV="
set /p "OFF_DRV=!L_P_DRV! "
call :CLEAN_INPUT OFF_DRV
if not defined OFF_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE OFF_DRV
if defined OFF_DRV (
    set "_RUN_CMD=manage-bde -off !OFF_DRV!"
    call :EXEC_VAR _RUN_CMD
)
pause
goto :OPT_BITLOCKER_MENU

:BL_SUSPEND_RESUME
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
set "SR_DRV="
set /p "SR_DRV=!L_P_DRV! "
call :CLEAN_INPUT SR_DRV
if not defined SR_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE SR_DRV
if not defined SR_DRV goto :OPT_BITLOCKER_MENU
echo   [1] Suspend   [2] Resume
set "SR_ACT="
set /p "SR_ACT=Select [1/2]: "
call :CLEAN_INPUT SR_ACT
if "!SR_ACT!"=="1" (
    set "_RUN_CMD=manage-bde -protectors -disable !SR_DRV!"
    call :EXEC_VAR _RUN_CMD
)
if "!SR_ACT!"=="2" (
    set "_RUN_CMD=manage-bde -protectors -enable !SR_DRV!"
    call :EXEC_VAR _RUN_CMD
)
pause
goto :OPT_BITLOCKER_MENU

:BL_TURN_ON
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
if "%IS_WINPE%"=="1" echo [WARNING] Turning on BitLocker in WinPE usually fails. Boot Windows first.
set "ON_DRV="
set /p "ON_DRV=!L_P_DRV! "
call :CLEAN_INPUT ON_DRV
if not defined ON_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE ON_DRV
if not defined ON_DRV goto :OPT_BITLOCKER_MENU
set "_RUN_CMD=manage-bde -on !ON_DRV! -UsedSpaceOnly -RecoveryPassword"
if "!READ_ONLY!"=="1" (
    call :EXEC_VAR _RUN_CMD
    pause
    goto :OPT_BITLOCKER_MENU
)
set "ON_CONF="
set /p "ON_CONF=Type YES to encrypt !ON_DRV!: "
call :CLEAN_INPUT ON_CONF
if /i "!ON_CONF!"=="YES" call :EXEC_VAR _RUN_CMD
pause
goto :OPT_BITLOCKER_MENU

:: ============================================================================
:: [8] OOBE Unattend XML Control [Preview + Copy]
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
echo   [C] !L_COPY_PREV! [BypassNRO Reg]   ^|   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=<Target>"
set "_P_NRO=reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f"
if "!SKIP_OOBE!"=="Y" (
    set "_P_O1=!_PT!\Windows\Panther\unattend.xml [!OOBE_ARCH!]"
    set "_P_O2=HideOnline=true / HideWiFi=true / Account=!OOBE_MODE!"
    if /i "!OOBE_MODE!"=="USER" set "_P_O2=!_P_O2!(!OOBE_USER!)"
    if defined OOBE_COMPNAME set "_P_O2=!_P_O2! / PC=!OOBE_COMPNAME!"
    call :FMT_TRUNC _P_O1 _PO1 63
    call :FMT_TRUNC _P_O2 _PO2 63
    echo    XML  : !_PO1!
    echo    Rule : !_PO2!
    echo    Reg  : reg add "...\CurrentVersion\OOBE" /v BypassNRO /d 1
) else (
    echo    OOBE : [Disabled - OS Default OOBE]
)
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
echo ============================================================================
set "OOBE_SEL="
set /p "OOBE_SEL=!L_P_OPT! "
call :CLEAN_INPUT OOBE_SEL

if "!OOBE_SEL!"=="1" (if "!SKIP_OOBE!"=="Y" (set "SKIP_OOBE=N") else (set "SKIP_OOBE=Y") & goto :OPT_OOBE_MENU)
if "!OOBE_SEL!"=="2" (if /i "!OOBE_MODE!"=="PROMPT" (set "OOBE_MODE=USER") else (set "OOBE_MODE=PROMPT") & goto :OPT_OOBE_MENU)
if "!OOBE_SEL!"=="3" goto :OOBE_SET_USER
if "!OOBE_SEL!"=="4" goto :OOBE_SET_COMP
if "!OOBE_SEL!"=="5" goto :OOBE_SET_SCRIPT
if "!OOBE_SEL!"=="6" goto :OOBE_SET_ARCH
if "!OOBE_SEL!"=="7" goto :OOBE_APPLY_NOW
if "!OOBE_SEL!"=="8" goto :OOBE_REMOVE_NOW
if /i "!OOBE_SEL!"=="C" (call :COPY_SINGLE_VAR _P_NRO "BypassNRO Reg" & goto :OPT_OOBE_MENU)
if "!OOBE_SEL!"=="0" goto :MAIN_MENU
goto :OPT_OOBE_MENU

:OOBE_SET_USER
set "IN_OU="
set /p "IN_OU=Username [A-Z 0-9 _ -, avoid Administrator/Guest, Enter=!OOBE_USER!]: "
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
        set "_NEW_USER=!IN_OU!"
    ) else (
        echo [ERROR] Invalid chars [A-Z, 0-9, _, -, max 20 chars].
        pause
        goto :OPT_OOBE_MENU
    )
)
set "IN_OP="
set /p "IN_OP=Password [A-Z 0-9 _ - . @ # +, CLEAR for blank, Enter keeps]: "
call :CLEAN_INPUT IN_OP
if /i "!IN_OP!"=="CLEAR" (
    set "OOBE_PASS="
) else if defined IN_OP (
    call :IS_SAFE_PASS IN_OP _OP_OK
    if "!_OP_OK!"=="1" (
        set "OOBE_PASS=!IN_OP!"
    ) else (
        echo [ERROR] Password contains unsupported characters.
        pause
        goto :OPT_OOBE_MENU
    )
)
set "OOBE_USER=!_NEW_USER!"
set "OOBE_MODE=USER"
goto :OPT_OOBE_MENU

:OOBE_SET_COMP
set "IN_CN="
set /p "IN_CN=Computer Name [1-15 chars, at least 1 letter, CLEAR resets]: "
call :CLEAN_INPUT IN_CN
if not defined IN_CN goto :OPT_OOBE_MENU
if /i "!IN_CN!"=="CLEAR" (set "OOBE_COMPNAME=" & goto :OPT_OOBE_MENU)
call :IS_SAFE_COMP IN_CN _CN_OK
if "!_CN_OK!"=="1" (
    set "OOBE_COMPNAME=!IN_CN!"
) else (
    echo [ERROR] Invalid NetBIOS name [1-15 chars, A-Z 0-9 hyphen, must include a letter].
    pause
)
goto :OPT_OOBE_MENU

:OOBE_SET_SCRIPT
set "IN_FL="
set /p "IN_FL=FirstLogon .cmd/.bat path [CLEAR resets]: "
call :CLEAN_INPUT IN_FL
if not defined IN_FL goto :OPT_OOBE_MENU
if /i "!IN_FL!"=="CLEAR" (set "OOBE_FIRSTLOGON=" & goto :OPT_OOBE_MENU)
if not exist "!IN_FL!" (
    if "!READ_ONLY!"=="1" (
        echo [READ-ONLY] !L_RO_ALLOW_PATH!
        pause
    ) else (
        echo !L_ERR_NOTFOUND!
        pause
        goto :OPT_OOBE_MENU
    )
)
set "OOBE_FIRSTLOGON=!IN_FL!"
goto :OPT_OOBE_MENU

:OOBE_SET_ARCH
set "IN_AR="
set /p "IN_AR=Architecture [1=AUTO, 2=amd64, 3=arm64]: "
call :CLEAN_INPUT IN_AR
if "!IN_AR!"=="1" set "OOBE_ARCH=AUTO"
if "!IN_AR!"=="2" set "OOBE_ARCH=amd64"
if "!IN_AR!"=="3" set "OOBE_ARCH=arm64"
goto :OPT_OOBE_MENU

:OOBE_APPLY_NOW
cls
call :RUN_DP VOL
set "OA_DRV=!TARGET_DRV!"
set "IN_OAD="
set /p "IN_OAD=!L_P_WIN_DRV! [!OA_DRV!]: "
call :CLEAN_INPUT IN_OAD
if defined IN_OAD set "OA_DRV=!IN_OAD!"
if not defined OA_DRV goto :OPT_OOBE_MENU
call :NORM_DRIVE OA_DRV
if not defined OA_DRV goto :OPT_OOBE_MENU
if "%IS_WINPE%"=="1" if /i "!OA_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OOBE_MENU)
if "%IS_WINPE%"=="0" if /i "!OA_DRV!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :OPT_OOBE_MENU)
call :APPLY_OOBE_UNATTEND "!OA_DRV!"
pause
goto :OPT_OOBE_MENU

:OOBE_REMOVE_NOW
cls
call :RUN_DP VOL
set "OR_DRV=!TARGET_DRV!"
set "IN_ORD="
set /p "IN_ORD=!L_P_WIN_DRV! [!OR_DRV!]: "
call :CLEAN_INPUT IN_ORD
if defined IN_ORD set "OR_DRV=!IN_ORD!"
if not defined OR_DRV goto :OPT_OOBE_MENU
call :NORM_DRIVE OR_DRV
if not defined OR_DRV goto :OPT_OOBE_MENU
if "%IS_WINPE%"=="1" if /i "!OR_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OOBE_MENU)
if "!READ_ONLY!"=="1" (
    set "_RUN_CMD=del /f /q "!OR_DRV!\Windows\Panther\unattend.xml" "!OR_DRV!\Windows\Panther\autounattend.xml""
    call :EXEC_VAR _RUN_CMD
    pause
    goto :OPT_OOBE_MENU
)
set "_RM_ANY=0"
if exist "!OR_DRV!\Windows\Panther\unattend.xml" (
    set "_RUN_CMD=del /f /q "!OR_DRV!\Windows\Panther\unattend.xml""
    call :EXEC_VAR _RUN_CMD
    echo [OK] Removed unattend.xml
    set "_RM_ANY=1"
)
if exist "!OR_DRV!\Windows\Panther\autounattend.xml" (
    set "_RUN_CMD=del /f /q "!OR_DRV!\Windows\Panther\autounattend.xml""
    call :EXEC_VAR _RUN_CMD
    echo [OK] Removed autounattend.xml
    set "_RM_ANY=1"
)
if "!_RM_ANY!"=="0" echo [INFO] No unattend.xml found under !OR_DRV!\Windows\Panther\.
pause
goto :OPT_OOBE_MENU

:: ============================================================================
:: [O] Optimize and Debloat [Preview + Copy]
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
echo   [C] !L_COPY_PREV! [DISM List Appx]   ^|   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=<Target>"
set "_P_APX=dism /English /Image:!_PT!\ /Get-ProvisionedAppxPackages"
if "!NO_ADS!"=="Y" (
    echo    Ads  : reg add [SOFTWARE+DefaultUser+DiagTrack: 28 keys on !_PT!]
) else (
    echo    Ads  : [Off on Install - use Option 3 to apply now]
)
if "!DEBLOAT_APPX!"=="Y" (
    echo    Appx : dism /Image:!_PT!\ /Remove-ProvisionedAppxPackage [Safe Preset]
) else (
    echo    Appx : [Off on Install - use Option 5/6 to run now]
)
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
echo ============================================================================
set "OP_SEL="
set /p "OP_SEL=!L_P_OPT! "
call :CLEAN_INPUT OP_SEL

if "!OP_SEL!"=="1" (if "!NO_ADS!"=="N" (set "NO_ADS=Y") else (set "NO_ADS=N") & goto :OPT_OPTIMIZE_MENU)
if "!OP_SEL!"=="2" (if "!DEBLOAT_APPX!"=="N" (set "DEBLOAT_APPX=Y") else (set "DEBLOAT_APPX=N") & goto :OPT_OPTIMIZE_MENU)
if "!OP_SEL!"=="3" goto :OP_ADS_NOW
if "!OP_SEL!"=="4" goto :OP_APPX_LIST
if "!OP_SEL!"=="5" goto :OP_APPX_PRESET_NOW
if "!OP_SEL!"=="6" goto :OP_APPX_CUSTOM_NOW
if /i "!OP_SEL!"=="C" (call :COPY_SINGLE_VAR _P_APX "Get-ProvisionedAppxPackages" & goto :OPT_OPTIMIZE_MENU)
if "!OP_SEL!"=="0" goto :MAIN_MENU
goto :OPT_OPTIMIZE_MENU

:OP_ADS_NOW
cls
call :RUN_DP VOL
set "AD_DRV=!TARGET_DRV!"
if not defined AD_DRV if "%IS_WINPE%"=="0" set "AD_DRV=%SystemDrive%"
set "IN_ADD="
set /p "IN_ADD=!L_P_WIN_DRV! [!AD_DRV!]: "
call :CLEAN_INPUT IN_ADD
if defined IN_ADD set "AD_DRV=!IN_ADD!"
if not defined AD_DRV goto :OPT_OPTIMIZE_MENU
call :NORM_DRIVE AD_DRV
if not defined AD_DRV goto :OPT_OPTIMIZE_MENU
if "%IS_WINPE%"=="1" if /i "!AD_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OPTIMIZE_MENU)
call :APPLY_ADS_TELEMETRY "!AD_DRV!"
pause
goto :OPT_OPTIMIZE_MENU

:OP_APPX_LIST
cls
call :RUN_DP VOL
set "AP_DRV=!TARGET_DRV!"
if not defined AP_DRV if "%IS_WINPE%"=="0" set "AP_DRV=%SystemDrive%"
set "IN_APD="
set /p "IN_APD=!L_P_WIN_DRV! [!AP_DRV!]: "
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
if "!READ_ONLY!"=="1" (
    call :FINISH_CMD _AP_SUM 0
    pause
    goto :OPT_OPTIMIZE_MENU
)
dism /English !_D_TGT! /Get-ProvisionedAppxPackages > "!APPX_TMP!" 2>&1
set "_AP_RC=!ERRORLEVEL!"
call :FINISH_CMD _AP_SUM !_AP_RC!
if not "!_AP_RC!"=="0" (
    echo [ERROR] DISM /Get-ProvisionedAppxPackages failed [Code: !_AP_RC!].
    echo         Older WinPE may not support servicing newer Windows 11 images.
) else (
    findstr /i /b "PackageName" "!APPX_TMP!"
    if errorlevel 1 echo [INFO] No provisioned Appx packages found.
)
del /f /q "!APPX_TMP!" >nul 2>&1
echo ----------------------------------------------------------------------------
pause
goto :OPT_OPTIMIZE_MENU

:OP_APPX_PRESET_NOW
cls
call :RUN_DP VOL
set "AP_DRV=!TARGET_DRV!"
if not defined AP_DRV if "%IS_WINPE%"=="0" set "AP_DRV=%SystemDrive%"
set "IN_APD="
set /p "IN_APD=!L_P_WIN_DRV! [!AP_DRV!]: "
call :CLEAN_INPUT IN_APD
if defined IN_APD set "AP_DRV=!IN_APD!"
if not defined AP_DRV goto :OPT_OPTIMIZE_MENU
call :NORM_DRIVE AP_DRV
if not defined AP_DRV goto :OPT_OPTIMIZE_MENU
if "%IS_WINPE%"=="1" if /i "!AP_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OPTIMIZE_MENU)
if "!READ_ONLY!"=="1" (
    call :APPLY_DEBLOAT_PRESET "!AP_DRV!"
    pause
    goto :OPT_OPTIMIZE_MENU
)
echo.
echo Safe Preset targets: Bing, Clipchamp, Xbox, Solitaire, Teams, Copilot,
echo FeedbackHub, GetHelp, OfficeHub, YourPhone, Zune, Maps, People, etc.
echo [Keeps Store, Calculator, Photos, Notepad, Terminal, Codecs, VCLibs]
set "AP_CONF="
set /p "AP_CONF=Type YES to remove preset bloatware on !AP_DRV!: "
call :CLEAN_INPUT AP_CONF
if /i "!AP_CONF!"=="YES" call :APPLY_DEBLOAT_PRESET "!AP_DRV!"
pause
goto :OPT_OPTIMIZE_MENU

:OP_APPX_CUSTOM_NOW
cls
call :RUN_DP VOL
set "AP_DRV=!TARGET_DRV!"
if not defined AP_DRV if "%IS_WINPE%"=="0" set "AP_DRV=%SystemDrive%"
set "IN_APD="
set /p "IN_APD=!L_P_WIN_DRV! [!AP_DRV!]: "
call :CLEAN_INPUT IN_APD
if defined IN_APD set "AP_DRV=!IN_APD!"
if not defined AP_DRV goto :OPT_OPTIMIZE_MENU
call :NORM_DRIVE AP_DRV
if not defined AP_DRV goto :OPT_OPTIMIZE_MENU
if "%IS_WINPE%"=="1" if /i "!AP_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_OPTIMIZE_MENU)

set "AP_KW="
set /p "AP_KW=Enter keyword to match [e.g. Xbox, Bing, Clipchamp]: "
call :CLEAN_INPUT AP_KW
if not defined AP_KW goto :OPT_OPTIMIZE_MENU

set "_D_TGT=/Image:!AP_DRV!\"
if "%IS_WINPE%"=="0" if /i "!AP_DRV!"=="%SystemDrive%" set "_D_TGT=/Online"

if "!READ_ONLY!"=="1" (
    set "_KW_SUM=dism /English !_D_TGT! /Remove-ProvisionedAppxPackage [Keyword:!AP_KW!]"
    call :ANNOUNCE_CMD _KW_SUM
    call :FINISH_CMD _KW_SUM 0
    pause
    goto :OPT_OPTIMIZE_MENU
)

dism /English !_D_TGT! /Get-ProvisionedAppxPackages > "!APPX_TMP!" 2>&1
if errorlevel 1 (
    echo [ERROR] DISM /Get-ProvisionedAppxPackages failed [Code: !ERRORLEVEL!].
    echo         Older WinPE may not support servicing newer Windows 11 images.
    del /f /q "!APPX_TMP!" >nul 2>&1
    pause
    goto :OPT_OPTIMIZE_MENU
)

echo.
echo Matching packages on !AP_DRV!:
set "_MC=0"
for /f "tokens=2 delims=:" %%P in ('findstr /i /b "PackageName" "!APPX_TMP!"') do (
    set "_PKG=%%P"
    set "_PKG=!_PKG: =!"
    echo !_PKG! | findstr /i /l /c:"!AP_KW!" >nul
    if not errorlevel 1 (
        set /a _MC+=1
        set "_MP_!_MC!=!_PKG!"
        echo   [!_MC!] !_PKG!
    )
)
del /f /q "!APPX_TMP!" >nul 2>&1
if "!_MC!"=="0" (
    echo [INFO] No provisioned packages matched "!AP_KW!".
    pause
    goto :OPT_OPTIMIZE_MENU
)
echo.
set "AP_CONF="
set /p "AP_CONF=Type YES to remove all !_MC! matched package[s]: "
call :CLEAN_INPUT AP_CONF
if /i not "!AP_CONF!"=="YES" goto :OPT_OPTIMIZE_MENU

set "_K_OK=0"
set "_K_NG=0"
set "_KW_SUM=dism !_D_TGT! /Remove-ProvisionedAppxPackage [kw:!AP_KW!, cnt:!_MC!]"
call :ANNOUNCE_CMD _KW_SUM
for /L %%K in (1,1,!_MC!) do (
    echo   [CMD] dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_MP_%%K!
    >>"!LOG_FILE!" echo [%DATE% %TIME%] CMD: dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_MP_%%K!
    dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_MP_%%K! >nul
    if not errorlevel 1 (
        echo   [OK] Removed !_MP_%%K!
        set /a _K_OK+=1
    ) else (
        echo   [WARN] Failed [Code: !ERRORLEVEL!]
        set /a _K_NG+=1
    )
)
set "_KW_SUM=dism !_D_TGT! /Remove-Appx [kw:!AP_KW! OK:!_K_OK! Fail:!_K_NG!]"
call :FINISH_CMD _KW_SUM !_K_NG!
pause
goto :OPT_OPTIMIZE_MENU

:: ============================================================================
:: [W] Windows To Go [WTG] Mode and USB Disk Prep [Preview + Copy]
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
echo   [C] !L_COPY_PREV! [WTG BCDBoot]   ^|   [0] !L_BACK!
echo ----------------------------------------------------------------------------
echo   [!L_PREV_HDR!]
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=<Target>"
if "!WTG_MODE!"=="Y" (
    echo    Reg  : PortableOS=1 / Hiberboot=0 / Hibernate=0 / SanPolicy=!WTG_SAN_SHIELD! [!_PT!]
    if defined PREV_BCD (
        call :FMT_TRUNC PREV_BCD _PB 63
        echo    Boot : !_PB!
    ) else (
        echo    Boot : [BCDBoot Disabled]
    )
) else (
    echo    WTG  : [Off - toggle Option 1 or prep USB in Option 3/4]
)
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
echo ============================================================================
set "WT_SEL="
set /p "WT_SEL=!L_P_OPT! "
call :CLEAN_INPUT WT_SEL

if "!WT_SEL!"=="1" (
    if "!WTG_MODE!"=="N" (set "WTG_MODE=Y" & set "KEEP_DEF=Y") else (set "WTG_MODE=N")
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
    if defined PREV_BCD (call :COPY_SINGLE_VAR PREV_BCD "WTG BCDBoot") else (set "CLIP_MSG=[INFO] BCDBoot is disabled.")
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
set "DP_D="
set /p "DP_D=!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_WTG_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_WTG_MENU)

if "!IS_ADMIN!"=="1" (
    echo.
    echo --- Current Details and Partitions on Disk !DP_D! ---
    call :RUN_DP PARTS !DP_D!
    echo ----------------------------------------------------------------------------
    if "%IS_WINPE%"=="0" echo !L_WARN_NOT_OSDISK! [Active OS: %SystemDrive%]
    echo.
)

set "EFI_LTR=U"
set "WIN_LTR=V"
set "IN_EL="
set /p "IN_EL=USB Boot FAT32 letter [default U]: "
call :CLEAN_INPUT IN_EL
if defined IN_EL set "EFI_LTR=!IN_EL!"
set "IN_WL="
set /p "IN_WL=USB Windows NTFS letter [default V]: "
call :CLEAN_INPUT IN_WL
if defined IN_WL set "WIN_LTR=!IN_WL!"

call :NORM_LETTER EFI_LTR
call :NORM_LETTER WIN_LTR
if not defined EFI_LTR (echo !L_ERR_LTR! & pause & goto :OPT_WTG_MENU)
if not defined WIN_LTR (echo !L_ERR_LTR! & pause & goto :OPT_WTG_MENU)
if "%IS_WINPE%"=="1" if /i "!EFI_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_WTG_MENU)
if "%IS_WINPE%"=="1" if /i "!WIN_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_WTG_MENU)
if /i "!EFI_LTR!"=="!WIN_LTR!" (echo !L_ERR_SAME_LTR! & pause & goto :OPT_WTG_MENU)
if "!READ_ONLY!"=="0" (
    call :IS_LETTER_USED !EFI_LTR! _UE
    if "!_UE!"=="1" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_WTG_MENU)
    call :IS_LETTER_USED !WIN_LTR! _UW
    if "!_UW!"=="1" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_WTG_MENU)
)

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
) > "!DP_SCRIPT!"

:WTG_MBR_PROMPT
echo.
echo --- [!L_PREV_HDR!] DiskPart WTG MBR Script for Disk !DP_D! ---
for /f "usebackq delims=" %%L in ("!DP_SCRIPT!") do echo   diskpart^> %%L
echo ----------------------------------------------------------------------------
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
set "_DP_SUM=diskpart^> disk !DP_D! ; clean ; WTG MBR ; boot(!EFI_LTR!:) ; win(!WIN_LTR!:)"

if "!READ_ONLY!"=="1" (
    set "DP_CONF="
    set /p "DP_CONF=[READ-ONLY] C=Copy script | A=Apply WTG settings only | Enter=Back: "
    call :CLEAN_INPUT DP_CONF
    if /i "!DP_CONF!"=="C" (
        call :COPY_FILE "!DP_SCRIPT!" "DiskPart WTG MBR Script"
        goto :WTG_MBR_PROMPT
    )
    if /i "!DP_CONF!"=="A" (
        call :ANNOUNCE_CMD _DP_SUM
        call :FINISH_CMD _DP_SUM 0
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!EFI_LTR!:"
        set "FW_MODE=ALL"
        set "DO_BCD=Y"
        set "KEEP_DEF=Y"
        set "WTG_MODE=Y"
        set "NO_BITLOCKER=Y"
        set "BCD_STORE="
        echo [READ-ONLY] Applied WTG MBR Target=!TARGET_DRV! Boot=!BOOT_DRV! [ALL] to settings.
        pause
    )
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    goto :OPT_WTG_MENU
)

set "DP_CONF="
set /p "DP_CONF=Type CLEAN!DP_D! to run, or C to copy script [empty cancels]: "
call :CLEAN_INPUT DP_CONF
if /i "!DP_CONF!"=="C" (
    call :COPY_FILE "!DP_SCRIPT!" "DiskPart WTG MBR Script"
    goto :WTG_MBR_PROMPT
)
if /i not "!DP_CONF!"=="CLEAN!DP_D!" (
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    goto :OPT_WTG_MENU
)

call :ANNOUNCE_CMD _DP_SUM
diskpart /s "!DP_SCRIPT!"
set "DP_RC=!ERRORLEVEL!"
del /f /q "!DP_SCRIPT!" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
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
set "DP_D="
set /p "DP_D=!L_P_DISKNUM! "
call :CLEAN_INPUT DP_D
if not defined DP_D goto :OPT_WTG_MENU
call :IS_NUM DP_D _D_OK
if "!_D_OK!"=="0" (echo !L_ERR_NUM! & pause & goto :OPT_WTG_MENU)

if "!IS_ADMIN!"=="1" (
    echo.
    echo --- Current Details and Partitions on Disk !DP_D! ---
    call :RUN_DP PARTS !DP_D!
    echo ----------------------------------------------------------------------------
    if "%IS_WINPE%"=="0" echo !L_WARN_NOT_OSDISK! [Active OS: %SystemDrive%]
    echo.
)

set "EFI_LTR=U"
set "WIN_LTR=V"
set "IN_EL="
set /p "IN_EL=USB EFI FAT32 letter [default U]: "
call :CLEAN_INPUT IN_EL
if defined IN_EL set "EFI_LTR=!IN_EL!"
set "IN_WL="
set /p "IN_WL=USB Windows NTFS letter [default V]: "
call :CLEAN_INPUT IN_WL
if defined IN_WL set "WIN_LTR=!IN_WL!"

call :NORM_LETTER EFI_LTR
call :NORM_LETTER WIN_LTR
if not defined EFI_LTR (echo !L_ERR_LTR! & pause & goto :OPT_WTG_MENU)
if not defined WIN_LTR (echo !L_ERR_LTR! & pause & goto :OPT_WTG_MENU)
if "%IS_WINPE%"=="1" if /i "!EFI_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_WTG_MENU)
if "%IS_WINPE%"=="1" if /i "!WIN_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_WTG_MENU)
if /i "!EFI_LTR!"=="!WIN_LTR!" (echo !L_ERR_SAME_LTR! & pause & goto :OPT_WTG_MENU)
if "!READ_ONLY!"=="0" (
    call :IS_LETTER_USED !EFI_LTR! _UE
    if "!_UE!"=="1" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_WTG_MENU)
    call :IS_LETTER_USED !WIN_LTR! _UW
    if "!_UW!"=="1" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_WTG_MENU)
)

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
) > "!DP_SCRIPT!"

:WTG_GPT_PROMPT
echo.
echo --- [!L_PREV_HDR!] DiskPart WTG GPT Script for Disk !DP_D! ---
for /f "usebackq delims=" %%L in ("!DP_SCRIPT!") do echo   diskpart^> %%L
echo ----------------------------------------------------------------------------
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")
set "_DP_SUM=diskpart^> disk !DP_D! ; clean ; WTG GPT ; efi(!EFI_LTR!:) ; win(!WIN_LTR!:)"

if "!READ_ONLY!"=="1" (
    set "DP_CONF="
    set /p "DP_CONF=[READ-ONLY] C=Copy script | A=Apply WTG settings only | Enter=Back: "
    call :CLEAN_INPUT DP_CONF
    if /i "!DP_CONF!"=="C" (
        call :COPY_FILE "!DP_SCRIPT!" "DiskPart WTG GPT Script"
        goto :WTG_GPT_PROMPT
    )
    if /i "!DP_CONF!"=="A" (
        call :ANNOUNCE_CMD _DP_SUM
        call :FINISH_CMD _DP_SUM 0
        set "TARGET_DRV=!WIN_LTR!:"
        set "BOOT_DRV=!EFI_LTR!:"
        set "FW_MODE=UEFI"
        set "DO_BCD=Y"
        set "KEEP_DEF=Y"
        set "WTG_MODE=Y"
        set "NO_BITLOCKER=Y"
        set "BCD_STORE="
        echo [READ-ONLY] Applied WTG GPT Target=!TARGET_DRV! Boot=!BOOT_DRV! [UEFI] to settings.
        pause
    )
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    goto :OPT_WTG_MENU
)

set "DP_CONF="
set /p "DP_CONF=Type CLEAN!DP_D! to run, or C to copy script [empty cancels]: "
call :CLEAN_INPUT DP_CONF
if /i "!DP_CONF!"=="C" (
    call :COPY_FILE "!DP_SCRIPT!" "DiskPart WTG GPT Script"
    goto :WTG_GPT_PROMPT
)
if /i not "!DP_CONF!"=="CLEAN!DP_D!" (
    del /f /q "!DP_SCRIPT!" >nul 2>&1
    goto :OPT_WTG_MENU
)

call :ANNOUNCE_CMD _DP_SUM
diskpart /s "!DP_SCRIPT!"
set "DP_RC=!ERRORLEVEL!"
del /f /q "!DP_SCRIPT!" >nul 2>&1
call :FINISH_CMD _DP_SUM !DP_RC!

if "!DP_RC!"=="0" (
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
set "IN_WTD="
set /p "IN_WTD=!L_P_WIN_DRV! [!WT_DRV!]: "
call :CLEAN_INPUT IN_WTD
if defined IN_WTD set "WT_DRV=!IN_WTD!"
if not defined WT_DRV goto :OPT_WTG_MENU
call :NORM_DRIVE WT_DRV
if not defined WT_DRV goto :OPT_WTG_MENU
if "%IS_WINPE%"=="1" if /i "!WT_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_WTG_MENU)
if "%IS_WINPE%"=="0" if /i "!WT_DRV!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :OPT_WTG_MENU)
call :APPLY_WTG_POLICY "!WT_DRV!"
pause
goto :OPT_WTG_MENU

:: ============================================================================
:: [I] Optional Fallback: Extract Install Image from ISO
:: ============================================================================
:OPT_EXTRACT_ISO
cls
echo ============================================================================
echo  [I] !L_MI!
echo ============================================================================
call :FIND_7Z
if "%IS_WINPE%"=="1" (
    if defined SEVENZ (
        echo [7-Zip] "!SEVENZ!"
    ) else (
        echo [INFO] WinPE needs 64-bit 7z.exe + 7z.dll for raw .iso extraction.
        set "IN_7Z="
        set /p "IN_7Z=7z.exe path: "
        call :CLEAN_INPUT IN_7Z
        if not defined IN_7Z goto :MAIN_MENU
        if not exist "!IN_7Z!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_EXTRACT_ISO)
        set "SEVENZ=!IN_7Z!"
    )
)
set "IN_ISO="
set /p "IN_ISO=ISO path [drag-and-drop]: "
call :CLEAN_INPUT IN_ISO
if not defined IN_ISO goto :MAIN_MENU
if not exist "!IN_ISO!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_EXTRACT_ISO)

if "%IS_WINPE%"=="1" goto :EXTRACT_WITH_7Z
if defined SEVENZ (
    echo   [1] Windows Native ISO Mount [Default]   [2] 7-Zip Extract
    set "ISO_M="
    set /p "ISO_M=Select [1/2, default 1]: "
    call :CLEAN_INPUT ISO_M
    if "!ISO_M!"=="2" goto :EXTRACT_WITH_7Z
)
goto :EXTRACT_NATIVE_WIN

:EXTRACT_WITH_7Z
for %%F in ("!IN_ISO!") do set "ISO_DRV=%%~dF"
set "DEF_OUT=!ISO_DRV!\ExtractedWIM"
set "EXT_DIR="
set /p "EXT_DIR=!L_P_OUT_DIR! [!DEF_OUT!]: "
call :CLEAN_INPUT EXT_DIR
if not defined EXT_DIR set "EXT_DIR=!DEF_OUT!"
if "!EXT_DIR:~-1!"=="\" set "EXT_DIR=!EXT_DIR:~0,-1!"
if "!EXT_DIR:~2!"=="" (set "SZ_OUT=-o!EXT_DIR!\") else (set "SZ_OUT=-o"!EXT_DIR!"")
set "_RUN_CMD="!SEVENZ!" e "!IN_ISO!" sources\install*.wim sources\install*.esd sources\install*.swm !SZ_OUT! -y"
if "!READ_ONLY!"=="1" (
    call :EXEC_VAR _RUN_CMD
    pause
    goto :MAIN_MENU
)
if not exist "!EXT_DIR!\" mkdir "!EXT_DIR!" >nul 2>&1
if not exist "!EXT_DIR!\" (echo [ERROR] Cannot create folder: "!EXT_DIR!" & pause & goto :OPT_EXTRACT_ISO)
del /f /q "!EXT_DIR!\install.wim" "!EXT_DIR!\install.esd" "!EXT_DIR!\install*.swm" >nul 2>&1
call :EXEC_VAR _RUN_CMD
if not "!_EXEC_RC!"=="0" (
    echo [ERROR] 7-Zip extraction failed [check NTFS / 4GB limit / free space].
    del /f /q "!EXT_DIR!\install.wim" "!EXT_DIR!\install.esd" "!EXT_DIR!\install*.swm" >nul 2>&1
    pause
    goto :MAIN_MENU
)
goto :CHECK_EXTRACTED

:EXTRACT_NATIVE_WIN
set "MNT_DRV="
call :MOUNT_ISO_WIN "!IN_ISO!" MNT_DRV
if not defined MNT_DRV goto :MAIN_MENU
if not exist "!MNT_DRV!\sources\install.*" (
    echo !L_ERR_NOTFOUND! !MNT_DRV!\sources\install.*
    pause
    goto :MAIN_MENU
)
dir /b "!MNT_DRV!\sources\install.*"
echo   [1] Use directly from mounted ISO [Default]   [2] Copy to folder
set "EXT_MODE="
set /p "EXT_MODE=Select [1/2, default 1]: "
call :CLEAN_INPUT EXT_MODE
if not "!EXT_MODE!"=="2" (
    set "FOUND_IMG="
    if exist "!MNT_DRV!\sources\install.wim" set "FOUND_IMG=!MNT_DRV!\sources\install.wim"
    if not defined FOUND_IMG if exist "!MNT_DRV!\sources\install.esd" set "FOUND_IMG=!MNT_DRV!\sources\install.esd"
    if not defined FOUND_IMG if exist "!MNT_DRV!\sources\install.swm" set "FOUND_IMG=!MNT_DRV!\sources\install.swm"
    if defined FOUND_IMG (
        set "IMG_PATH=!FOUND_IMG!"
        set "IMG_SRC_NOTE=ISO Mount"
        set "AUTO_CNT=0"
        set "AUTO_DRVS="
        set "WIM_INDEX="
        goto :OPT_SELECT_INDEX
    )
    goto :MAIN_MENU
)
if "!READ_ONLY!"=="1" (
    echo [READ-ONLY] File copy skipped; select [1] to use mounted ISO path directly.
    pause
    goto :MAIN_MENU
)
for %%F in ("!IN_ISO!") do set "ISO_DRV=%%~dF"
set "DEF_OUT=!ISO_DRV!\ExtractedWIM"
set "EXT_DIR="
set /p "EXT_DIR=!L_P_OUT_DIR! [!DEF_OUT!]: "
call :CLEAN_INPUT EXT_DIR
if not defined EXT_DIR set "EXT_DIR=!DEF_OUT!"
if "!EXT_DIR:~-1!"=="\" set "EXT_DIR=!EXT_DIR:~0,-1!"
if not exist "!EXT_DIR!\" mkdir "!EXT_DIR!" >nul 2>&1
if not exist "!EXT_DIR!\" (echo [ERROR] Cannot create folder: "!EXT_DIR!" & pause & goto :OPT_EXTRACT_ISO)
del /f /q "!EXT_DIR!\install.wim" "!EXT_DIR!\install.esd" "!EXT_DIR!\install*.swm" >nul 2>&1
set "COPY_ERR=0"
if exist "!MNT_DRV!\sources\install.wim" (
    set "_RUN_CMD=copy /y "!MNT_DRV!\sources\install.wim" "!EXT_DIR!\""
    call :EXEC_VAR _RUN_CMD
    if not "!_EXEC_RC!"=="0" set "COPY_ERR=1"
)
if exist "!MNT_DRV!\sources\install.esd" (
    set "_RUN_CMD=copy /y "!MNT_DRV!\sources\install.esd" "!EXT_DIR!\""
    call :EXEC_VAR _RUN_CMD
    if not "!_EXEC_RC!"=="0" set "COPY_ERR=1"
)
if exist "!MNT_DRV!\sources\install*.swm" (
    set "_RUN_CMD=copy /y "!MNT_DRV!\sources\install*.swm" "!EXT_DIR!\""
    call :EXEC_VAR _RUN_CMD
    if not "!_EXEC_RC!"=="0" set "COPY_ERR=1"
)
if "!COPY_ERR!"=="1" (
    echo [ERROR] Copy failed.
    del /f /q "!EXT_DIR!\install.wim" "!EXT_DIR!\install.esd" "!EXT_DIR!\install*.swm" >nul 2>&1
    pause
    goto :MAIN_MENU
)

:CHECK_EXTRACTED
set "FOUND_EXT="
if exist "!EXT_DIR!\install.wim" set "FOUND_EXT=!EXT_DIR!\install.wim"
if not defined FOUND_EXT if exist "!EXT_DIR!\install.esd" set "FOUND_EXT=!EXT_DIR!\install.esd"
if not defined FOUND_EXT if exist "!EXT_DIR!\install.swm" set "FOUND_EXT=!EXT_DIR!\install.swm"
set "EXT_SIZE=0"
if defined FOUND_EXT for %%S in ("!FOUND_EXT!") do set "EXT_SIZE=%%~zS"
if defined FOUND_EXT if not "!EXT_SIZE!"=="0" (
    set "IMG_PATH=!FOUND_EXT!"
    set "IMG_SRC_NOTE=ISO Extracted"
    set "AUTO_CNT=0"
    set "AUTO_DRVS="
    set "WIM_INDEX="
    goto :OPT_SELECT_INDEX
)
echo [ERROR] Valid image not found.
pause
goto :MAIN_MENU

:: ============================================================================
:: [9] Execute Full Installation Pipeline [Or Copy / Export in Read-Only Mode]
:: ============================================================================
:OPT_RUN_INSTALL
cls
echo ============================================================================
if "!READ_ONLY!"=="1" (
    echo  [9] !L_M9! [READ-ONLY / GENERATOR]
) else (
    echo  [9] !L_M9!
)
echo ============================================================================
if not defined IMG_PATH (echo !L_ERR_NOIMG! & pause & goto :MAIN_MENU)
if not defined WIM_INDEX (echo !L_ERR_NOIDX! & pause & goto :MAIN_MENU)
if not defined TARGET_DRV (echo !L_ERR_NOTGT! & pause & goto :MAIN_MENU)
if "%IS_WINPE%"=="1" if /i "!TARGET_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :MAIN_MENU)
if "%IS_WINPE%"=="0" if /i "!TARGET_DRV!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :MAIN_MENU)

if "!READ_ONLY!"=="0" (
    if not exist "!IMG_PATH!" (echo !L_ERR_NOTFOUND! "!IMG_PATH!" & pause & goto :MAIN_MENU)
    if not exist "!TARGET_DRV!\" (echo !L_ERR_NOTFOUND! !TARGET_DRV!\ & pause & goto :MAIN_MENU)
)

if /i "!DO_BCD!"=="Y" (
    if "!WTG_MODE!"=="Y" if /i "!BOOT_DRV!"=="AUTO" (
        echo !L_ERR_WTG_BOOT!
        pause
        goto :MAIN_MENU
    )
    if /i not "!BOOT_DRV!"=="AUTO" (
        if "!READ_ONLY!"=="0" if not exist "!BOOT_DRV!\" (
            echo !L_ERR_NOTFOUND! !BOOT_DRV!\
            pause
            goto :MAIN_MENU
        )
        if /i "!BOOT_DRV!"=="!TARGET_DRV!" (
            if "!WTG_MODE!"=="Y" (echo !L_ERR_SAME_UEFI! & pause & goto :MAIN_MENU)
            if /i not "!FW_MODE!"=="BIOS" (echo !L_ERR_SAME_UEFI! & pause & goto :MAIN_MENU)
        )
    )
)

if "!READ_ONLY!"=="0" if defined DRV_DIR if not exist "!DRV_DIR!\" (
    echo !L_ERR_NOTFOUND! "!DRV_DIR!"
    pause
    goto :MAIN_MENU
)

:: Build exact commands from Single Source of Truth
call :BUILD_INSTALL_CMDS

:RUN_INSTALL_PROMPT
if "!READ_ONLY!"=="0" (
    set "_FREE_LINE="
    for /f "delims=" %%L in ('dir "!TARGET_DRV!\" 2^>nul') do set "_FREE_LINE=%%L"
    if defined _FREE_LINE echo   [!TARGET_DRV!] !_FREE_LINE!
)
echo   [Log] !LOG_FILE!
if defined _SWM_BASE (
    echo   [SWM] Matched split files [ensure only one split set is in this folder]:
    for %%M in ("!_SWM_BASE!*.swm") do echo         - %%~nxM
)
echo.
echo   [Step 1] !CMD_APPLY!
if defined CMD_DRV echo   [Step 2] !CMD_DRV!
if "!SKIP_OOBE!"=="Y" echo   [OOBE  ] unattend.xml + BypassNRO [!OOBE_MODE!]
if "!NO_BITLOCKER!"=="Y" echo   [BitLck] PreventDeviceEncryption=1 [Off]
if "!NO_ADS!"=="Y" echo   [NoAds ] Disable Ads, Consumer Features and Telemetry
if "!DEBLOAT_APPX!"=="Y" echo   [Appx  ] Remove Preset Provisioned Bloatware [DISM]
if "!WTG_MODE!"=="Y" echo   [WTG   ] PortableOperatingSystem=1, No FastStartup [SAN:!WTG_SAN_SHIELD!]
if defined CMD_BCD echo   [Boot  ] !CMD_BCD!
echo ============================================================================
if defined CLIP_MSG (echo   !CLIP_MSG! & set "CLIP_MSG=")

if "!READ_ONLY!"=="1" (
    echo   [READ-ONLY] !L_RO_NO_EXEC!
    set "CONFIRM="
    set /p "CONFIRM=Type COPY to copy commands, EXPORT to save .cmd [Enter=Back]: "
    call :CLEAN_INPUT CONFIRM
    if /i "!CONFIRM!"=="COPY" (
        call :COPY_PIPELINE_CMDS
        cls
        echo ============================================================================
        echo  [9] !L_M9! [READ-ONLY / GENERATOR]
        echo ============================================================================
        goto :RUN_INSTALL_PROMPT
    )
    if /i "!CONFIRM!"=="EXPORT" (
        call :EXPORT_PIPELINE_FILE
        cls
        echo ============================================================================
        echo  [9] !L_M9! [READ-ONLY / GENERATOR]
        echo ============================================================================
        goto :RUN_INSTALL_PROMPT
    )
    goto :MAIN_MENU
)

set "CONFIRM="
set /p "CONFIRM=Type YES to run, COPY to copy commands, or EXPORT to save .cmd: "
call :CLEAN_INPUT CONFIRM
if /i "!CONFIRM!"=="COPY" (
    call :COPY_PIPELINE_CMDS
    cls
    echo ============================================================================
    echo  [9] !L_M9!
    echo ============================================================================
    goto :RUN_INSTALL_PROMPT
)
if /i "!CONFIRM!"=="EXPORT" (
    call :EXPORT_PIPELINE_FILE
    cls
    echo ============================================================================
    echo  [9] !L_M9!
    echo ============================================================================
    goto :RUN_INSTALL_PROMPT
)
if /i not "!CONFIRM!"=="YES" goto :MAIN_MENU

set "LOCKED_HIVES="
set "STEP_WARNS="
call :LOG_MSG "================ START INSTALL [v!APP_VER! / WinPE=%IS_WINPE%] ================"
call :LOG_VAR IMG_PATH
call :LOG_MSG "Index=!WIM_INDEX! Target=!TARGET_DRV! Boot=!BOOT_DRV! FW=!FW_MODE! WTG=!WTG_MODE!"

echo.
echo === [1] Applying Windows Image ===
call :EXEC_VAR CMD_APPLY
if not "!_EXEC_RC!"=="0" (echo [ERROR] DISM /Apply-Image Code !_EXEC_RC! & pause & goto :MAIN_MENU)

if defined CMD_DRV (
    echo.
    echo === [2] Injecting Offline Drivers ===
    call :EXEC_VAR CMD_DRV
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
    call :EXEC_VAR CMD_BCD
    if not "!_EXEC_RC!"=="0" (echo [ERROR] BCDBoot Code !_EXEC_RC! & pause & goto :MAIN_MENU)
)

call :LOG_MSG "================ INSTALL COMPLETED ================"

if defined LOCKED_HIVES (
    echo.
    echo ============================================================================
    echo  [WARNING] Some offline registry hives remained locked: !LOCKED_HIVES!
    echo            Unloading is required before ejecting USB or rebooting cleanly.
    echo ============================================================================
    set "RT_UNL="
    set /p "RT_UNL=Retry unloading locked hives now? [Y/N]: "
    call :CLEAN_INPUT RT_UNL
    if /i "!RT_UNL!"=="Y" (
        for %%H in (!LOCKED_HIVES!) do (
            reg unload %%H >nul 2>&1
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
echo  !L_DONE_INSTALL!
if defined STEP_WARNS (
    echo  [WARNINGS] Non-zero optional steps:!STEP_WARNS!
)
echo  [Log saved] !LOG_FILE!
echo ============================================================================
pause
goto :MAIN_MENU

:: ============================================================================
:: COMMAND DOCK, CLIPBOARD COPY & EXECUTION ENGINE [Pure ASCII]
:: ============================================================================
:UPDATE_TITLE
if "!IS_ADMIN!"=="0" (
    title !L_APP_TITLE! [READ-ONLY / NO ADMIN] - !APP_URL!
) else if "!READ_ONLY!"=="1" (
    title !L_APP_TITLE! [DRY-RUN / READ-ONLY] - !APP_URL!
) else (
    title !L_APP_TITLE! - !APP_URL!
)
goto :eof

:BUILD_INSTALL_CMDS
:: Single Source of Truth for Previews [PREV_*], Execution [CMD_*], and Copy/Export
set "_PI=!IMG_PATH!"
if not defined _PI set "_PI=<Image>"
set "_PX=!WIM_INDEX!"
if not defined _PX set "_PX=<Index>"
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=<Target>"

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

set "PREV_APPLY=dism /Apply-Image /ImageFile:"!_PI!""
if defined SWM_OPT set "PREV_APPLY=!PREV_APPLY! !SWM_OPT!"
set "PREV_APPLY=!PREV_APPLY! /Index:!_PX! /ApplyDir:!_PT!\"
if "!USE_COMPACT!"=="Y" set "PREV_APPLY=!PREV_APPLY! /Compact"
if "!USE_VERIFY!"=="Y" set "PREV_APPLY=!PREV_APPLY! /Verify"

set "CMD_APPLY="
if defined IMG_PATH if defined WIM_INDEX if defined TARGET_DRV set "CMD_APPLY=!PREV_APPLY!"

set "PREV_DRV="
set "CMD_DRV="
if defined DRV_DIR (
    set "PREV_DRV=dism /Image:!_PT!\ /Add-Driver /Driver:"!DRV_DIR!" /Recurse"
    if "!DRV_UNSIGNED!"=="Y" set "PREV_DRV=!PREV_DRV! /ForceUnsigned"
    if defined TARGET_DRV set "CMD_DRV=!PREV_DRV!"
)

set "PREV_BCD="
set "CMD_BCD="
if /i "!DO_BCD!"=="Y" (
    set "PREV_BCD=bcdboot !_PT!\Windows"
    if /i not "!BOOT_DRV!"=="AUTO" set "PREV_BCD=!PREV_BCD! /s !BOOT_DRV! /f !FW_MODE!"
    if /i "!KEEP_DEF!"=="Y" (
        set "PREV_BCD=!PREV_BCD! /d"
    ) else if "!WTG_MODE!"=="Y" (
        set "PREV_BCD=!PREV_BCD! /d"
    )
    if defined TARGET_DRV set "CMD_BCD=!PREV_BCD!"
)
goto :eof

:DRAW_CMD_DOCK
call :FMT_TRUNC LOG_FILE _LOG_D 30
echo ----------------------------------------------------------------------------
echo   [!L_DOCK_HDR!]   [C1-C4]   Log: !_LOG_D!
if not defined CH_4 (
    echo    1.[-------] !L_DOCK_EMPTY!
    echo    2.[-------]
    echo    3.[-------]
    echo    4.[-------]
) else (
    for %%N in (1 2 3 4) do (
        if defined CH_%%N (
            call :FMT_TRUNC CH_%%N _D_LINE 61
            echo    %%N.[!CR_%%N!] !_D_LINE!
        ) else (
            echo    %%N.[-------]
        )
    )
)
call :FMT_TRUNC PREV_APPLY _D_NEXT 62
echo   [!L_DOCK_NEXT!] !_D_NEXT!
goto :eof

:FMT_TRUNC
:: Safely truncates variable %1 into %2 with max length %3 [immune to quotes/&/|]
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

:COPY_SINGLE_VAR
:: Copies single-line command in variable %1 safely; strips trailing newline when no '=' present
set "_CS_V=!%~1!"
set "_CS_LBL=%~2"
if not defined _CS_V (
    set "CLIP_MSG=[INFO] Nothing to copy."
    goto :eof
)
>"!CLIP_TMP!" echo !_CS_V!
set "_CS_NL=0"
findstr /l "=" "!CLIP_TMP!" >nul 2>&1
if not errorlevel 1 set "_CS_NL=1"
if "!_CS_V:~0,1!"==" " set "_CS_NL=1"

if "!_CS_NL!"=="0" (
    if "!_CS_V:~0,1!"=="^"" set "_CS_V=call !_CS_V!"
    <nul set /p "=!_CS_V!" > "!CLIP_TMP!"
)

if "%HAS_CLIP%"=="1" (
    clip < "!CLIP_TMP!"
    del /f /q "!CLIP_TMP!" >nul 2>&1
    if "!_CS_NL!"=="0" (
        set "CLIP_MSG=[COPIED] !_CS_LBL! [no trailing newline - press Enter after paste]"
    ) else (
        set "CLIP_MSG=[COPIED] !_CS_LBL! [contains '=' - kept full text with newline]"
    )
) else (
    copy /y "!CLIP_TMP!" "!EXPORT_FILE!" >nul 2>&1
    del /f /q "!CLIP_TMP!" >nul 2>&1
    set "CLIP_MSG=[SAVED] !EXPORT_FILE! [clip.exe unavailable in WinPE]"
)
goto :eof

:COPY_SLOT
set "_SL_N=%~1"
if not defined CH_%_SL_N% (
    set "CLIP_MSG=[INFO] Slot %_SL_N% is empty."
    goto :eof
)
call :COPY_SINGLE_VAR CH_%_SL_N% "Slot %_SL_N%"
goto :eof

:WRITE_PIPELINE_TEMP
:: Writes standalone executable installation plan to %1 [includes Admin check + full unattend.xml]
set "_WP_OUT=%~1"
call :BUILD_INSTALL_CMDS
set "_PT=!TARGET_DRV!"
if not defined _PT set "_PT=<Target>"
set "_ARCH=amd64"
if /i "!OOBE_ARCH!"=="arm64" set "_ARCH=arm64"
if /i "!OOBE_ARCH!"=="AUTO" if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "_ARCH=arm64"

>"!_WP_OUT!" echo @echo off
>>"!_WP_OUT!" echo :: DISM Windows Installer v!APP_VER! [!APP_URL!]
>>"!_WP_OUT!" echo :: Auto-generated deployment script - review paths before running
>>"!_WP_OUT!" echo reg query "HKLM\SYSTEM\CurrentControlSet\Control\MiniNT" ^>nul 2^>^&1 ^|^| fltmc ^>nul 2^>^&1 ^|^| ^(echo [ERROR] Run as Administrator! ^& pause ^& exit /b 1^)
>>"!_WP_OUT!" echo.
>>"!_WP_OUT!" echo :: [Step 1] Apply Windows Image
>>"!_WP_OUT!" echo !PREV_APPLY!
if defined PREV_DRV (
    >>"!_WP_OUT!" echo.
    >>"!_WP_OUT!" echo :: [Step 2] Inject Offline Drivers
    >>"!_WP_OUT!" echo !PREV_DRV!
)
if "!SKIP_OOBE!"=="Y" (
    >>"!_WP_OUT!" echo.
    >>"!_WP_OUT!" echo :: [Step 3] OOBE Bypass [Full unattend.xml for Win11 24H2-26H2+ & BypassNRO]
    >>"!_WP_OUT!" echo if not exist "!_PT!\Windows\Panther\" mkdir "!_PT!\Windows\Panther"
    >>"!_WP_OUT!" echo ^>"!_PT!\Windows\Panther\unattend.xml" echo ^^^<?xml version="1.0" encoding="utf-8"?^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo ^^^<unattend xmlns="urn:schemas-microsoft-com:unattend"^^^>
    if defined OOBE_COMPNAME (
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo   ^^^<settings pass="specialize"^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo     ^^^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="!_ARCH!" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo       ^^^<ComputerName^^^>!OOBE_COMPNAME!^^^</ComputerName^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo     ^^^</component^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo   ^^^</settings^^^>
    )
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo   ^^^<settings pass="oobeSystem"^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo     ^^^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="!_ARCH!" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo       ^^^<OOBE^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo         ^^^<HideEULAPage^^^>true^^^</HideEULAPage^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo         ^^^<HideLocalAccountScreen^^^>false^^^</HideLocalAccountScreen^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo         ^^^<HideOnlineAccountScreens^^^>true^^^</HideOnlineAccountScreens^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo         ^^^<HideWirelessSetupInOOBE^^^>true^^^</HideWirelessSetupInOOBE^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo         ^^^<ProtectYourPC^^^>3^^^</ProtectYourPC^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo       ^^^</OOBE^^^>
    if /i "!OOBE_MODE!"=="USER" (
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo       ^^^<UserAccounts^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo         ^^^<LocalAccounts^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo           ^^^<LocalAccount wcm:action="add"^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo             ^^^<Name^^^>!OOBE_USER!^^^</Name^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo             ^^^<DisplayName^^^>!OOBE_USER!^^^</DisplayName^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo             ^^^<Group^^^>Administrators^^^</Group^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo             ^^^<Password^^^>
        if defined OOBE_PASS (
            >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo               ^^^<Value^^^>!OOBE_PASS!^^^</Value^^^>
        ) else (
            >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo               ^^^<Value^^^>^^^</Value^^^>
        )
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo               ^^^<PlainText^^^>true^^^</PlainText^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo             ^^^</Password^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo           ^^^</LocalAccount^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo         ^^^</LocalAccounts^^^>
        >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo       ^^^</UserAccounts^^^>
    )
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo     ^^^</component^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo   ^^^</settings^^^>
    >>"!_WP_OUT!" echo ^>^>"!_PT!\Windows\Panther\unattend.xml" echo ^^^</unattend^^^>
    >>"!_WP_OUT!" echo reg load HKLM\OFFLINE_SW "!_PT!\Windows\System32\config\SOFTWARE"
    >>"!_WP_OUT!" echo reg add "HKLM\OFFLINE_SW\Microsoft\Windows\CurrentVersion\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f
    >>"!_WP_OUT!" echo reg unload HKLM\OFFLINE_SW
)
if "!NO_BITLOCKER!"=="Y" (
    >>"!_WP_OUT!" echo.
    >>"!_WP_OUT!" echo :: [Step 4] Disable Auto BitLocker Device Encryption
    >>"!_WP_OUT!" echo reg load HKLM\OFFLINE_SYS "!_PT!\Windows\System32\config\SYSTEM"
    >>"!_WP_OUT!" echo reg add "HKLM\OFFLINE_SYS\ControlSet001\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d 1 /f
    >>"!_WP_OUT!" echo reg unload HKLM\OFFLINE_SYS
)
if "!NO_ADS!"=="Y" (
    >>"!_WP_OUT!" echo.
    >>"!_WP_OUT!" echo :: [Step 5] Disable Ads and Telemetry [Core policies; run main tool for full 28-key set]
    >>"!_WP_OUT!" echo reg load HKLM\OFFLINE_SW "!_PT!\Windows\System32\config\SOFTWARE"
    >>"!_WP_OUT!" echo reg add "HKLM\OFFLINE_SW\Policies\Microsoft\Windows\DataCollection" /v AllowTelemetry /t REG_DWORD /d 0 /f
    >>"!_WP_OUT!" echo reg add "HKLM\OFFLINE_SW\Policies\Microsoft\Windows\CloudContent" /v DisableWindowsConsumerFeatures /t REG_DWORD /d 1 /f
    >>"!_WP_OUT!" echo reg unload HKLM\OFFLINE_SW
)
if "!DEBLOAT_APPX!"=="Y" (
    >>"!_WP_OUT!" echo.
    >>"!_WP_OUT!" echo :: [Step 6] List Provisioned Appx [Automatic preset batch removal requires main tool]
    >>"!_WP_OUT!" echo dism /English /Image:!_PT!\ /Get-ProvisionedAppxPackages
)
if "!WTG_MODE!"=="Y" (
    >>"!_WP_OUT!" echo.
    >>"!_WP_OUT!" echo :: [Step 7] Windows To Go [WTG] PortableOS and SAN Policy
    >>"!_WP_OUT!" echo reg load HKLM\OFFLINE_SYS "!_PT!\Windows\System32\config\SYSTEM"
    >>"!_WP_OUT!" echo reg add "HKLM\OFFLINE_SYS\ControlSet001\Control" /v PortableOperatingSystem /t REG_DWORD /d 1 /f
    >>"!_WP_OUT!" echo reg add "HKLM\OFFLINE_SYS\ControlSet001\Control\Session Manager\Power" /v HiberbootEnabled /t REG_DWORD /d 0 /f
    if "!WTG_SAN_SHIELD!"=="Y" (
        >>"!_WP_OUT!" echo reg add "HKLM\OFFLINE_SYS\ControlSet001\Services\partmgr\Parameters" /v SanPolicy /t REG_DWORD /d 4 /f
    )
    >>"!_WP_OUT!" echo reg unload HKLM\OFFLINE_SYS
)
if defined PREV_BCD (
    >>"!_WP_OUT!" echo.
    >>"!_WP_OUT!" echo :: [Step 8] Create Bootloader
    >>"!_WP_OUT!" echo !PREV_BCD!
)
<nul set /p "=:: [End of generated commands - review before running]" >>"!_WP_OUT!"
goto :eof

:COPY_PIPELINE_CMDS
call :WRITE_PIPELINE_TEMP "!CLIP_TMP!"
if "%HAS_CLIP%"=="1" (
    clip < "!CLIP_TMP!"
    del /f /q "!CLIP_TMP!" >nul 2>&1
    set "CLIP_MSG=[COPIED] Full Step 9 command list copied to clipboard."
) else (
    copy /y "!CLIP_TMP!" "!EXPORT_FILE!" >nul 2>&1
    del /f /q "!CLIP_TMP!" >nul 2>&1
    set "CLIP_MSG=[SAVED] !EXPORT_FILE! [clip.exe unavailable in WinPE]"
)
goto :eof

:EXPORT_PIPELINE_FILE
call :WRITE_PIPELINE_TEMP "!EXPORT_FILE!"
set "CLIP_MSG=[EXPORTED] Saved standalone script: !EXPORT_FILE!"
goto :eof

:COPY_FILE
:: Copies a multi-line script file %1 to clipboard [or exports to EXPORT_FILE in WinPE]
set "_CF_SRC=%~1"
set "_CF_LBL=%~2"
if "%HAS_CLIP%"=="1" (
    clip < "!_CF_SRC!"
    set "CLIP_MSG=[COPIED] !_CF_LBL! copied to clipboard."
) else (
    copy /y "!_CF_SRC!" "!EXPORT_FILE!" >nul 2>&1
    set "CLIP_MSG=[SAVED] !EXPORT_FILE! [clip.exe unavailable in WinPE]"
)
goto :eof

:EXEC_VAR
:: Executes command stored in variable %1; skips execution if READ_ONLY=1
set "_EV_CMD=!%~1!"
if not "%~2"=="" (
    set "_EV_DISP=!%~2!"
) else (
    set "_EV_DISP=!_EV_CMD!"
)
if "!READ_ONLY!"=="1" (
    echo [READ-ONLY] !_EV_DISP!
    call :PUSH_CMD _EV_DISP RO
    set "_EXEC_RC=0"
    goto :eof
)
echo [CMD] !_EV_DISP!
>>"!LOG_FILE!" echo [%DATE% %TIME%] CMD: !_EV_DISP!
!_EV_CMD!
set "_EXEC_RC=!ERRORLEVEL!"
>>"!LOG_FILE!" echo [%DATE% %TIME%] RC=!_EXEC_RC!
call :PUSH_CMD _EV_DISP !_EXEC_RC!
goto :eof

:ANNOUNCE_CMD
set "_AC_TXT=!%~1!"
if "!READ_ONLY!"=="1" (
    echo [READ-ONLY] !_AC_TXT!
) else (
    echo [CMD] !_AC_TXT!
    >>"!LOG_FILE!" echo [%DATE% %TIME%] CMD: !_AC_TXT!
)
goto :eof

:FINISH_CMD
set "_FC_TXT=!%~1!"
set "_FC_RC=%~2"
if "!READ_ONLY!"=="1" (
    call :PUSH_CMD _FC_TXT RO
    goto :eof
)
>>"!LOG_FILE!" echo [%DATE% %TIME%] RC=!_FC_RC!
call :PUSH_CMD _FC_TXT !_FC_RC!
goto :eof

:PUSH_CMD
:: Formats 7-char status tag so "   1.[NoAdmin] " aligns identically with "   1.[OK     ] "
set "_PC_TXT=!%~1!"
set "_PC_RC=%~2"
if /i "!_PC_RC!"=="RO" (
    if "!IS_ADMIN!"=="0" (
        set "_PC_TAG=NoAdmin"
    ) else (
        set "_PC_TAG=DryRun "
    )
) else if "!_PC_RC!"=="0" (
    set "_PC_TAG=OK     "
) else (
    set "_PC_TAG=RC=!_PC_RC!       "
    set "_PC_TAG=!_PC_TAG:~0,7!"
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

:: ============================================================================
:: GENERAL SUBROUTINES & RUNTIME HEX-TO-UTF8 LANGUAGE DECODER [100% Pure ASCII]
:: ============================================================================
:LOG_MSG
if "!READ_ONLY!"=="1" goto :eof
set "_LM=%~1"
>>"!LOG_FILE!" echo [%DATE% %TIME%] !_LM!
goto :eof

:LOG_VAR
if "!READ_ONLY!"=="1" goto :eof
>>"!LOG_FILE!" echo [%DATE% %TIME%] %~1: !%~1!
goto :eof

:RESTORE_CP
if "!CP_CHANGED!"=="1" (
    call :IS_NUM ORIG_CP _CP_OK
    if "!_CP_OK!"=="1" if not "!ORIG_CP!"=="0" chcp !ORIG_CP! >nul 2>&1
    set "CP_CHANGED=0"
)
goto :eof

:LOAD_LANG
call :LOAD_EN_DEFAULTS
if /i "!CUR_LANG!"=="EN" (
    call :RESTORE_CP
    goto :eof
)
if not exist "%SystemRoot%\System32\certutil.exe" (
    set "CLIP_MSG=[INFO] certutil.exe not found; using English."
    set "CUR_LANG=EN"
    goto :eof
)
set "_L_HEX=!TEMP!\dism_lang_hex.txt"
set "_L_UTF=!TEMP!\dism_lang_utf8.txt"
del /f /q "!_L_HEX!" "!_L_UTF!" >nul 2>&1
set "_LPFX=@@!CUR_LANG!~"
(for /f "usebackq delims=" %%H in (`findstr /r /c:"^ *!_LPFX!" "%~f0"`) do (
    set "_HX=%%H"
    set "_HX=!_HX:*@@=!"
    set "_HX=!_HX:~3!"
    echo !_HX!
)) > "!_L_HEX!"
certutil -f -decodehex "!_L_HEX!" "!_L_UTF!" >nul 2>&1
if errorlevel 1 (
    set "_CU_RC=!ERRORLEVEL!"
    del /f /q "!_L_HEX!" "!_L_UTF!" >nul 2>&1
    set "CLIP_MSG=[INFO] Language decode failed [Code: !_CU_RC!]; using English."
    set "CUR_LANG=EN"
    goto :eof
)
chcp 65001 >nul 2>&1
set "CP_CHANGED=1"
for /f "usebackq tokens=1,* delims==" %%A in ("!_L_UTF!") do (
    set "L_%%A=%%B"
)
del /f /q "!_L_HEX!" "!_L_UTF!" >nul 2>&1
goto :eof

:LOAD_EN_DEFAULTS
set "L_APP_TITLE=DISM Windows Installer v0.1"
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
set "L_M4=Set Target Drive, Bootloader and Install Options [Compact / Verify / RO]"
set "L_M5=Driver Tools [Export from Live/Offline OS/ISO/WIM/ESD and Inject]"
set "L_M6=BCD Boot Menu Manager [Add Windows / Default / Rename / Delete]"
set "L_M7=BitLocker Control [Default: Off / Offline Reg / manage-bde]"
set "L_M8=OOBE Unattend XML [Default: Skip MSA/Wi-Fi, Manual Local User]"
set "L_MO=Optimize and Debloat [Disable Ads/Telemetry, Remove Bloatware Appx]"
set "L_MW=Windows To Go [WTG] Mode and USB Disk Prep"
set "L_MI=[Optional Fallback] Extract Install Image from ISO [Native / 7-Zip]"
set "L_ML=Switch Language [EN / TC / SC]"
set "L_MC=Copy Full Step 9 Commands"
set "L_M9=Start Windows Installation [DISM /Apply-Image]"
set "L_M0=Exit"
set "L_BACK=Back to Main Menu"
set "L_DOCK_HDR=Command Dock - Last 4"
set "L_DOCK_EMPTY=(no commands executed yet)"
set "L_DOCK_NEXT=Next 9"
set "L_PREV_HDR=Command Preview"
set "L_COPY_PREV=Copy Preview Cmd"
set "L_RO_ALLOW_PATH=Not found locally; allowed in Read-Only mode for command generation."
set "L_RO_MANUAL_IDX=DISM query skipped without Admin; enter Edition Index manually [e.g. 1 or 6]."
set "L_RO_NOADMIN_LOCK=Admin rights required to disable Read-Only mode."
set "L_RO_BLOCKED=Interactive write tools are disabled in Read-Only mode."
set "L_RO_NO_EXEC=Direct execution is disabled in Read-Only mode."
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
set "L_ERR_LTR=[ERROR] Invalid drive letter [must be A-Z]."
set "L_ERR_GUID=[ERROR] Invalid GUID format [must be enclosed in braces, e.g. {current} or {xxxxxxxx-...}]."
set "L_ERR_XDRV=[ERROR] WinPE RAM drive X: cannot be used."
set "L_ERR_SYSDRV=[BLOCKED] Cannot target current running Windows drive."
set "L_ERR_SAME_LTR=[ERROR] Boot and Windows drive letters must differ."
set "L_ERR_SAME_UEFI=[BLOCKED] Boot and Target drives cannot be identical for UEFI/ALL/WTG [use separate FAT32 EFI or BIOS mode]."
set "L_ERR_USED=[ERROR] Drive letter already in use:"
set "L_ERR_NOWIN=[ERROR] Valid Windows installation not found on that drive."
set "L_ERR_DISM_READ=[ERROR] DISM failed to read this image."
set "L_ERR_WTG_BOOT=[BLOCKED] WTG Mode requires an explicit USB Boot Drive [not AUTO]."
set "L_ERR_RESERVE_USR=[ERROR] Reserved Windows built-in account name cannot be used."
set "L_WARN_WIPE=[WARNING] DiskPart clean WILL ERASE ALL DATA on the selected disk."
set "L_WARN_NOT_OSDISK=[CHECK] Verify the partitions above do NOT belong to your running Windows disk."
set "L_DP1=List Partitions of a Disk [list partition]"
set "L_DP2=Auto Partition Disk: UEFI / GPT [WIPES DISK - EFI+MSR+Win]"
set "L_DP3=Auto Partition Disk: Legacy BIOS / MBR [WIPES DISK - Active]"
set "L_DP4=Quick Format Single Volume as NTFS [Keeps other partitions]"
set "L_DP5=Mount Existing Hidden EFI Partition [Assign Letter]"
set "L_DP6=Remove Drive Letter from Volume [Hide EFI]"
set "L_DP7=Open Interactive DiskPart Window"
set "L_TB1=Set Target Drive"
set "L_TB2=Configure BCDBoot [Boot Drive / Firmware / Keep Default]"
set "L_TB3=Toggle Compact OS [/Compact]"
set "L_TB4=Toggle Verify Image [/Verify]"
set "L_TB5=Toggle Disable Auto BitLocker on Install"
set "L_TB6=Toggle Skip OOBE MSA/Wi-Fi on Install"
set "L_TB7=Toggle Main Menu Bottom Command Dock"
set "L_TB8=Toggle Read-Only / Dry-Run Mode [Command Generator]"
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
set "L_OB7=Apply unattend.xml + BypassNRO to Offline Windows Now"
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
set "L_DONE_INSTALL=All installation steps completed. Reboot and remove install media."
goto :eof

:CLEAN_INPUT
if not defined %~1 goto :eof
set "%~1=!%~1:"=!"
goto :eof

:IS_NUM
set "_N_VAL=!%~1!"
set "%~2=0"
if not defined _N_VAL goto :eof
set "_N_BAD="
for /f "eol=0 delims=0123456789" %%A in ("0!_N_VAL!") do set "_N_BAD=1"
if not defined _N_BAD set "%~2=1"
goto :eof

:IS_SAFE_GUID
set "_G_VAL=!%~1!"
set "%~2=0"
if not defined _G_VAL goto :eof
if not "!_G_VAL:~0,1!"=="{" goto :eof
if not "!_G_VAL:~-1!"=="}" goto :eof
set "_G_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-{}_" %%A in ("A!_G_VAL!") do set "_G_BAD=1"
if not defined _G_BAD set "%~2=1"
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

:IS_SAFE_LABEL
set "_B_VAL=!%~1!"
set "%~2=0"
if not defined _B_VAL goto :eof
if not "!_B_VAL:~32,1!"=="" goto :eof
set "_B_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_- " %%A in ("A!_B_VAL!") do set "_B_BAD=1"
if not defined _B_BAD set "%~2=1"
goto :eof

:NORM_LETTER
set "_L=!%~1!"
if not defined _L goto :eof
set "_L=!_L: =!"
set "_L=!_L:\=!"
set "_L=!_L::=!"
set "_L=!_L:~0,1!"
set "_VALID="
for %%A in (A B C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
    if /i "!_L!"=="%%A" set "_VALID=%%A"
)
set "%~1=!_VALID!"
goto :eof

:NORM_DRIVE
call :NORM_LETTER %~1
if defined %~1 set "%~1=!%~1!:"
goto :eof

:IS_LETTER_USED
set "_CHK_L=%~1"
set "%~2=0"
if exist "!_CHK_L!:\" set "%~2=1"
if "!%~2!"=="1" goto :eof
mountvol 2>nul | findstr /i /l /c:"!_CHK_L!:\" >nul 2>&1
if not errorlevel 1 set "%~2=1"
goto :eof

:WARN_IF_SWM_SUBFILE
for %%F in ("%~1") do (
    if /i "%%~xF"==".swm" (
        set "_SW_N=%%~nF"
        set "_SW_LAST=!_SW_N:~-1!"
        call :IS_NUM _SW_LAST _SW_IS_NUM
        if "!_SW_IS_NUM!"=="1" echo [WARNING] Select the FIRST .swm file [e.g. install.swm], not %%~nxF.
    )
)
goto :eof

:PROMPT_USE_DRV_DIR
set "_NEW_D=%~1"
set "USE_NOW="
set /p "USE_NOW=Set as Auto-Inject Drivers Folder for install? [Y/N]: "
call :CLEAN_INPUT USE_NOW
if /i "!USE_NOW!"=="Y" set "DRV_DIR=!_NEW_D!"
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
set "_P_SEL="
set /p "_P_SEL=Select [default 1]: "
call :CLEAN_INPUT _P_SEL
if not defined _P_SEL set "_P_SEL=1"
for /L %%K in (1,1,!_P_CNT!) do if "!_P_SEL!"=="%%K" set "%~2=!_P_ITEM_%%K!"
goto :eof

:MOUNT_ISO_WIN
set "_M_ISO=%~1"
set "%~2="
set "_B_DRVS= "
for %%D in (A B C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
    if exist "%%D:\" set "_B_DRVS=!_B_DRVS!%%D "
)
set "_MI_SUM=mount-iso "!_M_ISO!""
call :ANNOUNCE_CMD _MI_SUM
start "" "!_M_ISO!"
set "_M_OUT="
for /L %%I in (1,1,8) do (
    if not defined _M_OUT (
        ping -n 2 127.0.0.1 >nul
        for %%D in (D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
            if not defined _M_OUT (
                echo !_B_DRVS! | findstr /C:" %%D " >nul
                if errorlevel 1 if exist "%%D:\" set "_M_OUT=%%D:"
            )
        )
    )
)
if defined _M_OUT (
    echo [OK] Mounted virtual drive: !_M_OUT!
    set "%~2=!_M_OUT!"
    call :FINISH_CMD _MI_SUM 0
    goto :eof
)
echo [INFO] Virtual drive not auto-detected [or already mounted].
echo        Right-click the .iso in Explorer and click Mount, then enter its drive letter:
set "_IN_M="
set /p "_IN_M=Virtual drive [e.g. E:, empty cancels]: "
call :CLEAN_INPUT _IN_M
if not defined _IN_M (call :FINISH_CMD _MI_SUM 1 & goto :eof)
call :NORM_DRIVE _IN_M
if defined _IN_M if exist "!_IN_M!\" (
    set "%~2=!_IN_M!"
    call :FINISH_CMD _MI_SUM 0
    goto :eof
)
call :FINISH_CMD _MI_SUM 1
goto :eof

:UNLOAD_HIVE_SAFE
set "_UH=%~1"
reg unload !_UH! >nul 2>&1
if errorlevel 1 (
    ping -n 2 127.0.0.1 >nul
    reg unload !_UH! >nul 2>&1
    if errorlevel 1 (
        echo [WARNING] Hive !_UH! still locked. Run manually: reg unload !_UH!
        set "LOCKED_HIVES=!LOCKED_HIVES! !_UH!"
    )
)
goto :eof

:APPLY_OOBE_UNATTEND
set "_SUB_RC=0"
set "_O_DRV=%~1"
set "_PANTHER=!_O_DRV!\Windows\Panther"
set "_XML=!_PANTHER!\unattend.xml"
set "_ARCH=amd64"
if /i "!OOBE_ARCH!"=="arm64" set "_ARCH=arm64"
if /i "!OOBE_ARCH!"=="AUTO" if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "_ARCH=arm64"
set "_OB_SUM=write "!_XML!" [!_ARCH!/!OOBE_MODE!] + reg BypassNRO=1"
call :ANNOUNCE_CMD _OB_SUM
if "!READ_ONLY!"=="1" (
    call :FINISH_CMD _OB_SUM 0
    goto :eof
)
if not exist "!_O_DRV!\Windows\System32" (echo !L_ERR_NOWIN! & set "_SUB_RC=1" & call :FINISH_CMD _OB_SUM 1 & goto :eof)
if not exist "!_PANTHER!\" mkdir "!_PANTHER!" >nul 2>&1

set "_HAS_FL=0"
if defined OOBE_FIRSTLOGON if exist "!OOBE_FIRSTLOGON!" (
    if not exist "!_O_DRV!\Windows\Setup\Scripts\" mkdir "!_O_DRV!\Windows\Setup\Scripts" >nul 2>&1
    copy /y "!OOBE_FIRSTLOGON!" "!_O_DRV!\Windows\Setup\Scripts\FirstLogon.cmd" >nul 2>&1
    if not errorlevel 1 (
        set "_HAS_FL=1"
    ) else (
        echo [WARNING] Failed to copy FirstLogon script.
    )
)

>"!_XML!" echo ^<?xml version="1.0" encoding="utf-8"?^>
>>"!_XML!" echo ^<unattend xmlns="urn:schemas-microsoft-com:unattend"^>
if defined OOBE_COMPNAME (
    >>"!_XML!" echo   ^<settings pass="specialize"^>
    >>"!_XML!" echo     ^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="!_ARCH!" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^>
    >>"!_XML!" echo       ^<ComputerName^>!OOBE_COMPNAME!^</ComputerName^>
    >>"!_XML!" echo     ^</component^>
    >>"!_XML!" echo   ^</settings^>
)
>>"!_XML!" echo   ^<settings pass="oobeSystem"^>
>>"!_XML!" echo     ^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="!_ARCH!" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^>
>>"!_XML!" echo       ^<OOBE^>
>>"!_XML!" echo         ^<HideEULAPage^>true^</HideEULAPage^>
>>"!_XML!" echo         ^<HideLocalAccountScreen^>false^</HideLocalAccountScreen^>
>>"!_XML!" echo         ^<HideOnlineAccountScreens^>true^</HideOnlineAccountScreens^>
>>"!_XML!" echo         ^<HideWirelessSetupInOOBE^>true^</HideWirelessSetupInOOBE^>
>>"!_XML!" echo         ^<ProtectYourPC^>3^</ProtectYourPC^>
>>"!_XML!" echo       ^</OOBE^>
if /i "!OOBE_MODE!"=="USER" (
    >>"!_XML!" echo       ^<UserAccounts^>
    >>"!_XML!" echo         ^<LocalAccounts^>
    >>"!_XML!" echo           ^<LocalAccount wcm:action="add"^>
    >>"!_XML!" echo             ^<Name^>!OOBE_USER!^</Name^>
    >>"!_XML!" echo             ^<DisplayName^>!OOBE_USER!^</DisplayName^>
    >>"!_XML!" echo             ^<Group^>Administrators^</Group^>
    >>"!_XML!" echo             ^<Password^>
    if defined OOBE_PASS (
        >>"!_XML!" echo               ^<Value^>!OOBE_PASS!^</Value^>
    ) else (
        >>"!_XML!" echo               ^<Value^>^</Value^>
    )
    >>"!_XML!" echo               ^<PlainText^>true^</PlainText^>
    >>"!_XML!" echo             ^</Password^>
    >>"!_XML!" echo           ^</LocalAccount^>
    >>"!_XML!" echo         ^</LocalAccounts^>
    >>"!_XML!" echo       ^</UserAccounts^>
)
if "!_HAS_FL!"=="1" (
    >>"!_XML!" echo       ^<FirstLogonCommands^>
    >>"!_XML!" echo         ^<SynchronousCommand wcm:action="add"^>
    >>"!_XML!" echo           ^<Order^>1^</Order^>
    >>"!_XML!" echo           ^<Description^>Custom Post-Install Script^</Description^>
    >>"!_XML!" echo           ^<CommandLine^>cmd.exe /c "%%SystemRoot%%\Setup\Scripts\FirstLogon.cmd"^</CommandLine^>
    >>"!_XML!" echo         ^</SynchronousCommand^>
    >>"!_XML!" echo       ^</FirstLogonCommands^>
)
>>"!_XML!" echo     ^</component^>
>>"!_XML!" echo   ^</settings^>
>>"!_XML!" echo ^</unattend^>
if exist "!_XML!" (
    echo [OK] !_XML! [!_ARCH! / !OOBE_MODE!]
) else (
    echo [ERROR] Failed to write !_XML!
    set "_SUB_RC=1"
)

set "_SW_HIVE=!_O_DRV!\Windows\System32\config\SOFTWARE"
if exist "!_SW_HIVE!" (
    reg unload HKLM\OFFLINE_SW >nul 2>&1
    reg load HKLM\OFFLINE_SW "!_SW_HIVE!" >nul 2>&1
    if not errorlevel 1 (
        reg add "HKLM\OFFLINE_SW\Microsoft\Windows\CurrentVersion\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f >nul 2>&1
        call :UNLOAD_HIVE_SAFE HKLM\OFFLINE_SW
        echo [OK] BypassNRO=1 [!_O_DRV!]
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
    call :FINISH_CMD _BL_SUM 0
    goto :eof
)

if "%IS_WINPE%"=="0" if /i "!_BL_DRV!"=="%SystemDrive%" (
    reg add "HKLM\SYSTEM\CurrentControlSet\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d !_BL_VAL! /f >nul
    set "_SUB_RC=!ERRORLEVEL!"
    if "!_SUB_RC!"=="0" echo [OK] PreventDeviceEncryption=!_BL_VAL! [Live OS]
    call :FINISH_CMD _BL_SUM !_SUB_RC!
    goto :eof
)
set "_SYS_HIVE=!_BL_DRV!\Windows\System32\config\SYSTEM"
if not exist "!_SYS_HIVE!" (echo !L_ERR_NOTFOUND! "!_SYS_HIVE!" & set "_SUB_RC=1" & call :FINISH_CMD _BL_SUM 1 & goto :eof)
reg unload HKLM\OFFLINE_SYS >nul 2>&1
reg load HKLM\OFFLINE_SYS "!_SYS_HIVE!" >nul || (echo [ERROR] reg load SYSTEM failed & set "_SUB_RC=1" & call :FINISH_CMD _BL_SUM 1 & goto :eof)
set "_CS_NAME=ControlSet001"
for /f "tokens=3" %%R in ('reg query "HKLM\OFFLINE_SYS\Select" /v Current 2^>nul ^| findstr /i "Current"') do (
    if /i "%%R"=="0x2" set "_CS_NAME=ControlSet002"
    if /i "%%R"=="0x3" set "_CS_NAME=ControlSet003"
)
reg add "HKLM\OFFLINE_SYS\!_CS_NAME!\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d !_BL_VAL! /f >nul
set "_SUB_RC=!ERRORLEVEL!"
call :UNLOAD_HIVE_SAFE HKLM\OFFLINE_SYS
if "!_SUB_RC!"=="0" (
    echo [OK] PreventDeviceEncryption=!_BL_VAL! [!_BL_DRV! / !_CS_NAME!]
) else (
    echo [ERROR] Failed to write BitLocker policy [Code: !_SUB_RC!].
)
call :FINISH_CMD _BL_SUM !_SUB_RC!
goto :eof

:APPLY_ADS_TELEMETRY
set "_SUB_RC=0"
set "_AD_DRV=%~1"
set "_AD_SUM=reg add [Ads/Telemetry: 28 keys + DiagTrack=4 on !_AD_DRV!]"
call :ANNOUNCE_CMD _AD_SUM
if "!READ_ONLY!"=="1" (
    call :FINISH_CMD _AD_SUM 0
    goto :eof
)

set "_IS_LIVE=0"
if "%IS_WINPE%"=="0" if /i "!_AD_DRV!"=="%SystemDrive%" set "_IS_LIVE=1"

if "!_IS_LIVE!"=="1" (
    call :WRITE_ADS_SW "HKLM\SOFTWARE"
    call :WRITE_ADS_USER "HKCU"
    reg add "HKLM\SYSTEM\CurrentControlSet\Services\DiagTrack" /v Start /t REG_DWORD /d 4 /f >nul 2>&1
    reg add "HKLM\SYSTEM\CurrentControlSet\Services\dmwappushservice" /v Start /t REG_DWORD /d 4 /f >nul 2>&1
    echo [OK] Disabled Ads, Consumer Features and Telemetry on Live OS.
    call :FINISH_CMD _AD_SUM 0
    goto :eof
)

if not exist "!_AD_DRV!\Windows\System32\config\SOFTWARE" (echo !L_ERR_NOWIN! & set "_SUB_RC=1" & call :FINISH_CMD _AD_SUM 1 & goto :eof)

reg unload HKLM\OFFLINE_SW >nul 2>&1
reg load HKLM\OFFLINE_SW "!_AD_DRV!\Windows\System32\config\SOFTWARE" >nul 2>&1
if not errorlevel 1 (
    call :WRITE_ADS_SW "HKLM\OFFLINE_SW"
    call :UNLOAD_HIVE_SAFE HKLM\OFFLINE_SW
    echo [OK] Applied SOFTWARE Ads/Telemetry policies [!_AD_DRV!].
) else (
    echo [WARNING] Could not load SOFTWARE hive on !_AD_DRV!.
    set "_SUB_RC=1"
)

if exist "!_AD_DRV!\Users\Default\NTUSER.DAT" (
    reg unload HKLM\OFFLINE_DEF >nul 2>&1
    reg load HKLM\OFFLINE_DEF "!_AD_DRV!\Users\Default\NTUSER.DAT" >nul 2>&1
    if not errorlevel 1 (
        call :WRITE_ADS_USER "HKLM\OFFLINE_DEF"
        call :UNLOAD_HIVE_SAFE HKLM\OFFLINE_DEF
        echo [OK] Applied Default User ContentDelivery/Ads policies [!_AD_DRV!].
    )
)

if exist "!_AD_DRV!\Windows\System32\config\SYSTEM" (
    reg unload HKLM\OFFLINE_SYS >nul 2>&1
    reg load HKLM\OFFLINE_SYS "!_AD_DRV!\Windows\System32\config\SYSTEM" >nul 2>&1
    if not errorlevel 1 (
        set "_CS_NAME=ControlSet001"
        for /f "tokens=3" %%R in ('reg query "HKLM\OFFLINE_SYS\Select" /v Current 2^>nul ^| findstr /i "Current"') do (
            if /i "%%R"=="0x2" set "_CS_NAME=ControlSet002"
            if /i "%%R"=="0x3" set "_CS_NAME=ControlSet003"
        )
        reg add "HKLM\OFFLINE_SYS\!_CS_NAME!\Services\DiagTrack" /v Start /t REG_DWORD /d 4 /f >nul 2>&1
        reg add "HKLM\OFFLINE_SYS\!_CS_NAME!\Services\dmwappushservice" /v Start /t REG_DWORD /d 4 /f >nul 2>&1
        call :UNLOAD_HIVE_SAFE HKLM\OFFLINE_SYS
        echo [OK] Disabled DiagTrack/Telemetry services [!_AD_DRV!].
    )
)
call :FINISH_CMD _AD_SUM !_SUB_RC!
goto :eof

:WRITE_ADS_SW
set "_SWB=%~1"
reg add "!_SWB!\Policies\Microsoft\Windows\DataCollection" /v AllowTelemetry /t REG_DWORD /d 0 /f >nul 2>&1
reg add "!_SWB!\Policies\Microsoft\Windows\DataCollection" /v DoNotShowFeedbackNotifications /t REG_DWORD /d 1 /f >nul 2>&1
reg add "!_SWB!\Microsoft\Windows\CurrentVersion\Policies\DataCollection" /v AllowTelemetry /t REG_DWORD /d 0 /f >nul 2>&1
reg add "!_SWB!\Policies\Microsoft\Windows\CloudContent" /v DisableWindowsConsumerFeatures /t REG_DWORD /d 1 /f >nul 2>&1
reg add "!_SWB!\Policies\Microsoft\Windows\CloudContent" /v DisableSoftLanding /t REG_DWORD /d 1 /f >nul 2>&1
reg add "!_SWB!\Policies\Microsoft\Windows\CloudContent" /v DisableCloudOptimizedContent /t REG_DWORD /d 1 /f >nul 2>&1
reg add "!_SWB!\Policies\Microsoft\Windows\AdvertisingInfo" /v DisabledByGroupPolicy /t REG_DWORD /d 1 /f >nul 2>&1
reg add "!_SWB!\Policies\Microsoft\Windows\Windows Search" /v AllowCortana /t REG_DWORD /d 0 /f >nul 2>&1
reg add "!_SWB!\Policies\Microsoft\Windows\System" /v EnableActivityFeed /t REG_DWORD /d 0 /f >nul 2>&1
reg add "!_SWB!\Policies\Microsoft\Windows\System" /v PublishUserActivities /t REG_DWORD /d 0 /f >nul 2>&1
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
    reg add "!_CDM!" /v %%V /t REG_DWORD /d 0 /f >nul 2>&1
)
reg add "!_UB!\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" /v Enabled /t REG_DWORD /d 0 /f >nul 2>&1
reg add "!_UB!\Software\Microsoft\Windows\CurrentVersion\Privacy" /v TailoredExperiencesWithDiagnosticDataEnabled /t REG_DWORD /d 0 /f >nul 2>&1
reg add "!_UB!\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v Start_IrisRecommendations /t REG_DWORD /d 0 /f >nul 2>&1
reg add "!_UB!\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v ShowSyncProviderNotifications /t REG_DWORD /d 0 /f >nul 2>&1
reg add "!_UB!\Software\Policies\Microsoft\Windows\Explorer" /v DisableSearchBoxSuggestions /t REG_DWORD /d 1 /f >nul 2>&1
reg add "!_UB!\Software\Microsoft\Siuf\Rules" /v NumberOfSIUFInPeriod /t REG_DWORD /d 0 /f >nul 2>&1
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
    call :FINISH_CMD _DB_SUM 0
    goto :eof
)
echo Scanning provisioned Appx packages on !_DB_DRV! ...
dism /English !_D_TGT! /Get-ProvisionedAppxPackages > "!APPX_TMP!" 2>&1
set "_SUB_RC=!ERRORLEVEL!"
if not "!_SUB_RC!"=="0" (
    echo [ERROR] DISM /Get-ProvisionedAppxPackages failed [Code: !_SUB_RC!].
    echo         Older WinPE may not support servicing newer Windows 11 images.
    del /f /q "!APPX_TMP!" >nul 2>&1
    call :FINISH_CMD _DB_SUM !_SUB_RC!
    goto :eof
)
for /f "tokens=2 delims=:" %%P in ('findstr /i /b "PackageName" "!APPX_TMP!"') do (
    set "_PKG=%%P"
    set "_PKG=!_PKG: =!"
    for /f "tokens=1 delims=_" %%N in ("!_PKG!") do set "_PNAME=%%N"
    set "_HIT=0"
    for %%B in (!BLOAT_LIST!) do (
        if /i "!_PNAME!"=="%%B" set "_HIT=1"
    )
    if "!_HIT!"=="1" (
        echo   Removing !_PKG! ...
        >>"!LOG_FILE!" echo [%DATE% %TIME%] CMD: dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_PKG!
        dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_PKG! >nul 2>&1
        if not errorlevel 1 (set /a _RM_CNT+=1) else (set /a _RM_FAIL+=1)
    )
)
del /f /q "!APPX_TMP!" >nul 2>&1
echo [OK] Removed !_RM_CNT! preset bloatware package[s] on !_DB_DRV! [Failed/Skipped: !_RM_FAIL!].
set "_DB_SUM=dism !_D_TGT! /Remove-Appx [Preset OK:!_RM_CNT! Fail:!_RM_FAIL!]"
call :FINISH_CMD _DB_SUM 0
goto :eof

:APPLY_WTG_POLICY
set "_SUB_RC=0"
set "_WT_DRV=%~1"
set "_WT_SUM=reg add [WTG PortableOS=1 / Hiberboot=0 / SAN:!WTG_SAN_SHIELD! on !_WT_DRV!]"
call :ANNOUNCE_CMD _WT_SUM
if "!READ_ONLY!"=="1" (
    call :FINISH_CMD _WT_SUM 0
    goto :eof
)
set "_SYS_HIVE=!_WT_DRV!\Windows\System32\config\SYSTEM"
if not exist "!_SYS_HIVE!" (echo !L_ERR_NOWIN! & set "_SUB_RC=1" & call :FINISH_CMD _WT_SUM 1 & goto :eof)
reg unload HKLM\OFFLINE_SYS >nul 2>&1
reg load HKLM\OFFLINE_SYS "!_SYS_HIVE!" >nul || (echo [ERROR] reg load SYSTEM failed & set "_SUB_RC=1" & call :FINISH_CMD _WT_SUM 1 & goto :eof)
set "_CS_NAME=ControlSet001"
for /f "tokens=3" %%R in ('reg query "HKLM\OFFLINE_SYS\Select" /v Current 2^>nul ^| findstr /i "Current"') do (
    if /i "%%R"=="0x2" set "_CS_NAME=ControlSet002"
    if /i "%%R"=="0x3" set "_CS_NAME=ControlSet003"
)
reg add "HKLM\OFFLINE_SYS\!_CS_NAME!\Control" /v PortableOperatingSystem /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKLM\OFFLINE_SYS\!_CS_NAME!\Control\Session Manager\Power" /v HiberbootEnabled /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKLM\OFFLINE_SYS\!_CS_NAME!\Control\Power" /v HibernateEnabled /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKLM\OFFLINE_SYS\!_CS_NAME!\Policies\Microsoft\PortableOperatingSystem" /v Sleep /t REG_DWORD /d 0 /f >nul 2>&1
if "!WTG_SAN_SHIELD!"=="Y" (
    reg add "HKLM\OFFLINE_SYS\!_CS_NAME!\Services\partmgr\Parameters" /v SanPolicy /t REG_DWORD /d 4 /f >nul 2>&1
)
call :UNLOAD_HIVE_SAFE HKLM\OFFLINE_SYS
echo [OK] Applied WTG PortableOperatingSystem=1 and Power/SAN tweaks [!_WT_DRV!].
call :FINISH_CMD _WT_SUM !_SUB_RC!
goto :eof

:AUTO_DETECT_IMG
set "AUTO_CNT=0"
set "AUTO_DRVS="
set "IMG_SRC_NOTE="
for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z X) do (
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
                    echo !AUTO_DRVS! | findstr /i /c:"%%D:" >nul
                    if errorlevel 1 set "AUTO_DRVS=!AUTO_DRVS!, %%D:"
                )
                if not defined IMG_PATH (
                    set "IMG_PATH=%%~P"
                    set "IMG_SRC_NOTE=Auto"
                )
            )
        )
    )
)
goto :eof

:FIND_7Z
set "SEVENZ="
if exist "%~dp07z.exe" set "SEVENZ=%~dp07z.exe"
if not defined SEVENZ if exist "%~dp0tools\7z.exe" set "SEVENZ=%~dp0tools\7z.exe"
if not defined SEVENZ if exist "%ProgramFiles%\7-Zip\7z.exe" set "SEVENZ=%ProgramFiles%\7-Zip\7z.exe"
if not defined SEVENZ if exist "%ProgramFiles(x86)%\7-Zip\7z.exe" set "SEVENZ=%ProgramFiles(x86)%\7-Zip\7z.exe"
if not defined SEVENZ (
    for /f "delims=" %%P in ('where 7z.exe 2^>nul') do if not defined SEVENZ set "SEVENZ=%%P"
)
goto :eof

:AUTO_DETECT_BCD_STORE
if defined BCD_STORE if not exist "!BCD_STORE!" set "BCD_STORE="
if not defined BCD_STORE if "%IS_WINPE%"=="1" if /i not "!BOOT_DRV!"=="AUTO" (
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

:RUN_DP
:: When IS_ADMIN=0, diskpart.exe cannot run; show non-elevated drive letters/labels instead
if "!IS_ADMIN!"=="0" (
    echo   [NoAdmin] Active Drive Letters [DiskPart requires Administrator]:
    for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
        if exist "%%D:\" (
            set "_VL="
            for /f "tokens=5*" %%A in ('vol %%D: 2^>nul ^| findstr /i /c:"%%D"') do set "_VL=%%B"
            set "_VTAG="
            if /i "%%D:"=="%SystemDrive%" set "_VTAG=[Active OS]"
            if "%IS_WINPE%"=="1" if /i "%%D:"=="X:" set "_VTAG=[WinPE RAM]"
            echo     - %%D:\  !_VL! !_VTAG!
        )
    )
    goto :eof
)
set "_DP_ACT=%~1"
set "_DP_ARG=%~2"
if /i "!_DP_ACT!"=="OVERVIEW" (
    (
        echo list disk
        echo list volume
        echo exit
    ) > "!DP_SCRIPT!"
) else if /i "!_DP_ACT!"=="VOL" (
    (
        echo list volume
        echo exit
    ) > "!DP_SCRIPT!"
) else if /i "!_DP_ACT!"=="DISK" (
    (
        echo list disk
        echo exit
    ) > "!DP_SCRIPT!"
) else if /i "!_DP_ACT!"=="PARTS" (
    (
        echo select disk !_DP_ARG!
        echo detail disk
        echo list partition
        echo exit
    ) > "!DP_SCRIPT!"
) else if /i "!_DP_ACT!"=="PARTS_ONLY" (
    (
        echo select disk !_DP_ARG!
        echo list partition
        echo exit
    ) > "!DP_SCRIPT!"
) else if /i "!_DP_ACT!"=="VDETAIL" (
    (
        echo select volume !_DP_ARG!
        echo detail volume
        echo exit
    ) > "!DP_SCRIPT!"
) else (
    goto :eof
)
diskpart /s "!DP_SCRIPT!" | findstr /V /C:"Microsoft DiskPart" /C:"(C)" /C:"DISKPART>"
del /f /q "!DP_SCRIPT!" >nul 2>&1
goto :eof

exit /b 0
@@TC~4150505F5449544C453D4449534D2057696E646F777320E5AE89E8A39DE5B08FE5B9ABE6898B2076302E310D0A
@@TC~4D4F44455F50453D57696E646F777320504520E5AE89E8A39DE7A88BE5BC8F0D0A
@@TC~4D4F44455F57494E3DE5B7B2E5AE89E8A39DE79A842057696E646F77730D0A
@@TC~4355525F4346473DE79BAEE5898DE8A8ADE5AE9AE69198E8A681EFBC9A0D0A
@@TC~535F494D473DE4BE86E6BA90E698A0E5838F0D0A
@@TC~535F4944583DE7B3BBE7B5B1E78988E69CAC0D0A
@@TC~535F5447543DE5AE89E8A39DE79BAEE6A8990D0A
@@TC~535F4243443DE9968BE6A99FE8BC89E585A5E599A80D0A
@@TC~535F4F50543DE6A0B8E5BF83E981B8E9A0850D0A
@@TC~535F54574B3DE69C80E4BDB3E58C96E88887205754470D0A
@@TC~535F4452563DE68F92E585A5E9A985E58B95E7A88BE5BC8F0D0A
@@TC~4E4F545F5345543DE5B09AE69CAAE8A8ADE5AE9AEFBC8CE8AB8BE68C89203120E68E83E68F8FE68896E68C89204920E5BE9E2049534F20E693B7E58F960D0A
@@TC~464F554E445F4D554C54493DE585B1E581B5E6B8ACE588B0E5A49AE5808BE698A0E5838FE6AA94EFBC8CE68C89203120E58887E68F9BEFBC9A0D0A
@@TC~4D313DE68E83E68F8F202F20E68C87E5AE9AE698A0E5838FE6AA9420282E77696D202F202E657364202F202E73776D290D0A
@@TC~4D323DE8AE80E58F96E698A0E5838FE78988E69CACE6B885E596AEE4B8A6E981B8E69387E7B4A2E5BC9520284449534D202F4765742D57696D496E666F290D0A
@@TC~4D333D4469736B5061727420E7A381E7A29FE7AEA1E79086E5B7A5E585B72028E6AAA2E8A696202F20E4B880E98DB5205545464920E68896204D4252202F20E6A0BCE5BC8FE58C96202F20E68E9BE68EA520454649290D0A
@@TC~4D343DE8A8ADE5AE9AE5AE89E8A39DE79BAEE6A899E38081E9968BE6A99FE5BC95E5B08EE88887E6A0B8E5BF83E981B8E9A0852028436F6D70616374202F20566572696679202F20E594AFE8AE80E6A8A1E5BC8F290D0A
@@TC~4D353DE9A985E58B95E7A88BE5BC8FE5B7A5E585B72028E5BE9EE7B79AE4B88A202F20E99BA2E7B79AE7B3BBE7B5B1202F2049534F202F2057494D202F2045534420E58CAFE587BAE4B8A6E68F92E585A5290D0A
@@TC~4D363D42434420E9968BE6A99FE58A9FE883BDE8A1A8E7AEA1E79086E5B7A5E585B72028E58AA0E585A5E696B0E7B3BBE7B5B1202F20E8A8ADE9A090E8A8AD202F20E694B9E5908D202F20E588AAE999A4290D0A
@@TC~4D373D4269744C6F636B657220E68EA7E588B6E88887E7AEA1E790862028E9A090E8A8ADE5819CE794A8E887AAE58B95E58AA0E5AF86202F20E99BA2E7B79AE58E9FE58987202F206D616E6167652D626465290D0A
@@TC~4D383D4F4F424520E887AAE58B95E5AE89E8A39D20584D4C2028E9A090E8A8ADE795A5E9818E204D6963726F736F667420E5B8B3E688B6E888872057692D4669EFBC8CE6898BE58B95E8BCB8E585A5E69CACE6A99FE5B8B3E688B6290D0A
@@TC~4D4F3DE7B3BBE7B5B1E69C80E4BDB3E58C96E88887E7B2BEE7B0A12028E9979CE99689E5BBA3E5918AE88887E8A8BAE696B7E8B387E69699202F20E7B494204449534D20E7A7BBE999A4E4BD88E5BBBAE68789E794A8E7A88BE5BC8F290D0A
@@TC~4D573D57696E646F777320546F20476F20285754472920E58FAFE6949CE5BC8FE7B3BBE7B5B1E6A8A1E5BC8FE888872055534220E7A381E7A29FE6A99FE58886E589B20D0A
@@TC~4D493D5BE58FAFE981B8E58299E68FB45D20E5BE9E2049534F20E693B7E58F96E698A0E5838FE6AA94202857696E646F777320E58E9FE7949FE68E9BE68EA5202F20372D5A6970290D0A
@@TC~4D4C3DE58887E68F9BE4BB8BE99DA2E8AA9EE8A8802028E88BB1202F20E7B981202F20E7B0A1290D0A
@@TC~4D433DE8A487E8A3BDE5AE8CE695B4E6ADA5E9A99F203920E68C87E4BBA40D0A
@@TC~4D393DE9968BE5A78BE59FB7E8A18C204449534D20E5AE89E8A39D2057696E646F77730D0A
@@TC~4D303DE7B590E69D9F0D0A
@@TC~4241434B3DE8BF94E59B9EE4B8BBE58A9FE883BDE8A1A80D0A
@@TC~444F434B5F4844523DE5BA95E983A8E68C87E4BBA4E58D80202D20E69C80E8BF91203420E7AD860D0A
@@TC~444F434B5F454D5054593D28E5B09AE69CAAE59FB7E8A18CE4BBBBE4BD95E68C87E4BBA4290D0A
@@TC~444F434B5F4E4558543DE9A090E8A6BD20390D0A
@@TC~505245565F4844523DE68C87E4BBA4E9A090E8A6BD0D0A
@@TC~434F50595F505245563DE8A487E8A3BDE9A090E8A6BDE68C87E4BBA40D0A
@@TC~524F5F414C4C4F575F504154483DE69CACE6A99FE689BEE4B88DE588B0E6ADA4E8B7AFE5BE91EFBC9BE594AFE8AE80E6A8A1E5BC8FE4B88BE5B7B2E694BEE8A18CE4BE9BE794A2E7949FE68C87E4BBA4E380820D0A
@@TC~524F5F4D414E55414C5F4944583DE784A1E7B3BBE7B5B1E7AEA1E79086E593A1E6AC8AE99990E5B7B2E795A5E9818E204449534D20E69FA5E8A9A2EFBC9BE8AB8BE6898BE58B95E8BCB8E585A5E78988E69CACE7B4A2E5BC952028E4BE8BE5A682203120E68896203629E380820D0A
@@TC~524F5F4E4F41444D494E5F4C4F434B3DE99C80E8A681E7B3BBE7B5B1E7AEA1E79086E593A1E6AC8AE99990E6898DE883BDE9979CE99689E594AFE8AE80E6A8A1E5BC8FE380820D0A
@@TC~524F5F424C4F434B45443DE594AFE8AE80E6A8A1E5BC8FE4B88BE5B7B2E5819CE794A8E4BA92E58B95E5BC8FE5AFABE585A5E5B7A5E585B7E380820D0A
@@TC~524F5F4E4F5F455845433DE594AFE8AE80E6A8A1E5BC8FE4B88BE5B7B2E5819CE794A8E79BB4E68EA5E59FB7E8A18CE58A9FE883BDE380820D0A
@@TC~505F4F50543DE8AB8BE8BCB8E585A5E981B8E9A085EFBC9A0D0A
@@TC~505F504154483DE8AB8BE8BCB8E585A5E68896E68B96E69BB3E8B7AFE5BE91EFBC9A0D0A
@@TC~505F494E4445583DE8AB8BE8BCB8E585A5E78988E69CACE7B4A2E5BC95E7B7A8E8999F2028E4BE8BE5A682203120E68896203629EFBC9A0D0A
@@TC~505F4449534B4E554D3DE8AB8BE8BCB8E585A5E7A381E7A29FE7B7A8E8999F2028E4BE8BE5A682203029EFBC9A0D0A
@@TC~505F564F4C4E554D3DE8AB8BE8BCB8E585A5E7A381E7A29FE58D80E7B7A8E8999F2028566F6C756D6529EFBC9A0D0A
@@TC~505F504152544E554D3DE8AB8BE8BCB8E585A52045464920E7A381E7A29FE58886E589B2E7B7A8E8999F2028E9809AE5B8B8E782BA203129EFBC9A0D0A
@@TC~505F4546494C54523D45464920E7A381E7A29FE6A99FE4BBA3E8999F2028412D5A290D0A
@@TC~505F57494E4C54523D57696E646F777320E7A381E7A29FE6A99FE4BBA3E8999F2028412D5A290D0A
@@TC~505F4452563DE8AB8BE8BCB8E585A5E7A381E7A29FE6A99FE4BBA3E8999F2028E4BE8BE5A682205729EFBC9A0D0A
@@TC~505F57494E5F4452563D57696E646F777320E7A381E7A29FE6A99FE4BBA3E8999F0D0A
@@TC~505F4F55545F4449523DE8BCB8E587BAE8B387E69699E5A4BE0D0A
@@TC~5343414E5F4D53473DE6ADA3E59CA8E68E83E68F8FE59084E7A381E7A29FE6A99FE79A84205C736F75726365735C696E7374616C6C2E2A20E88887205C45787472616374656457494D5C696E7374616C6C2E2A202E2E2E0D0A
@@TC~4E4F5F494D475F464F554E443DE69CAAE68E83E68F8FE588B0E78EB0E68890E698A0E5838FE6AA94EFBC8CE88BA5E58FAAE69C89202E69736F20E8AB8BE68C892049E380820D0A
@@TC~505F494D475F48494E543DE8AB8BE8BCB8E585A5E4B88AE696B9E7B7A8E8999FEFBC8CE68896E68B96E69BB3E5AE8CE695B4E6AA94E6A188E8B7AFE5BE912028E79599E7A9BAE58F96E6B68829EFBC9A0D0A
@@TC~4552525F41444D494E3D5BE98CAFE8AA45D20E8AB8BE5B08DE69CACE6AA94E6A188E68C89E58FB3E98DB5E3808CE4BBA5E7B3BBE7B5B1E7AEA1E79086E593A1E8BAABE4BBBDE59FB7E8A18CE3808DEFBC810D0A
@@TC~4552525F4E4F54464F554E443D5BE98CAFE8AA45D20E689BEE4B88DE588B0E8B7AFE5BE91EFBC9A0D0A
@@TC~4552525F4E4F494D473D5BE98CAFE8AA45D20E8AB8BE58588E8A8ADE5AE9AE4BE86E6BA90E698A0E5838FE6AA94E380820D0A
@@TC~4552525F4E4F4944583D5BE98CAFE8AA45D20E8AB8BE58588E981B8E69387E7B3BBE7B5B1E78988E69CACE7B4A2E5BC95E380820D0A
@@TC~4552525F4E4F5447543D5BE98CAFE8AA45D20E8AB8BE58588E8A8ADE5AE9AE5AE89E8A39DE79BAEE6A899E7A381E7A29FE6A99FE380820D0A
@@TC~4552525F4E554D3D5BE98CAFE8AA45D20E5BF85E9A088E8BCB8E585A5E7B494E695B8E5AD97E380820D0A
@@TC~4552525F4C54523D5BE98CAFE8AA45D20E784A1E69588E79A84E7A381E7A29FE6A99FE4BBA3E8999F2028E5BF85E9A088E782BA20412D5A29E380820D0A
@@TC~4552525F475549443D5BE98CAFE8AA45D20E784A1E69588E79A84204755494420E6A0BCE5BC8F2028E5BF85E9A088E4BBA5E5A4A7E68BACE8999FE58C85E4BD8FEFBC8CE4BE8BE5A682207B63757272656E747D20E68896207B78787878787878782D2E2E2E7D29E380820D0A
@@TC~4552525F584452563D5BE98CAFE8AA45D20E4B88DE58FAFE4BDBFE794A82057696E504520E8A898E686B6E9AB94E7A381E7A29FE6A99F20583AE380820D0A
@@TC~4552525F5359534452563D5BE5AE89E585A8E69494E688AA5D20E4B88DE58FAFE6938DE4BD9CE79BAEE5898DE6ADA3E59CA8E59FB7E8A18CE4B8ADE79A84E7B3BBE7B5B1E7A381E7A29FE6A99FE380820D0A
@@TC~4552525F53414D455F4C54523D5BE98CAFE8AA45D20E9968BE6A99FE7A381E7A29FE6A99FE88887E7B3BBE7B5B1E7A381E7A29FE6A99FE4BBA3E8999FE4B88DE58FAFE79BB8E5908CE380820D0A
@@TC~4552525F53414D455F554546493D5BE5AE89E585A8E69494E688AA5D2055454649202F20414C4C202F2057544720E6A8A1E5BC8FE4B88BE9968BE6A99FE88887E7B3BBE7B5B1E7A381E7A29FE6A99FE4BBA3E8999FE4B88DE58FAFE79BB8E5908C2028E8AB8BE68C87E5AE9AE78DA8E7AB8B2046415433322045464920E68896E694B9E782BA2042494F5320E6A8A1E5BC8F29E380820D0A
@@TC~4552525F555345443D5BE98CAFE8AA45D20E8A9B2E7A381E7A29FE6A99FE4BBA3E8999FE5B7B2E8A2ABE4BD94E794A8EFBC9A0D0A
@@TC~4552525F4E4F57494E3D5BE98CAFE8AA45D20E8A9B2E7A381E7A29FE6A99FE689BEE4B88DE588B0E69C89E69588E79A842057696E646F777320E5AE89E8A39DE79BAEE98C84E380820D0A
@@TC~4552525F4449534D5F524541443D5BE98CAFE8AA45D204449534D20E784A1E6B395E8AE80E58F96E6ADA4E698A0E5838FE6AA94E380820D0A
@@TC~4552525F5754475F424F4F543D5BE5AE89E585A8E69494E688AA5D2057544720E6A8A1E5BC8FE5BF85E9A088E6988EE7A2BAE68C87E5AE9A2055534220E9968BE6A99FE7A381E7A29FE6A99FE4BBA3E8999FEFBC8CE4B88DE58FAFE4BDBFE794A8204155544FE380820D0A
@@TC~4552525F524553455256455F5553523D5BE98CAFE8AA45D20E4B88DE58FAFE4BDBFE794A82057696E646F777320E585A7E5BBBAE4BF9DE79599E5B8B3E688B6E5908DE7A8B1E380820D0A
@@TC~5741524E5F574950453D5BE8ADA6E5918A5D204469736B5061727420636C65616E20E5B087E5BEB9E5BA95E6B885E999A4E68980E981B8E7A381E7A29FE79A84E68980E69C89E8B387E69699EFBC810D0A
@@TC~5741524E5F4E4F545F4F534449534B3D5BE7A2BAE8AA8D5D20E8AB8BE6A0B8E5B08DE4B88AE696B9E7A381E7A29FE58886E589B2E4B88DE698AFE682A8E79BAEE5898DE59FB7E8A18CE4B8ADE79A84E7B3BBE7B5B1E7A381E7A29FE380820D0A
@@TC~4450313DE6AAA2E8A696E68C87E5AE9AE7A381E7A29FE79A84E7A381E7A29FE58886E589B220286C69737420706172746974696F6E290D0A
@@TC~4450323DE4B880E98DB5E58886E589B2E695B4E9A186E7A381E7A29FEFBC9A55454649202F2047505420E6A899E6BA96E9858DE7BDAE2028E6B885E999A4E695B4E7A29FEFBC814546492B4D53522B57696E290D0A
@@TC~4450333DE4B880E98DB5E58886E589B2E695B4E9A186E7A381E7A29FEFBC9A4C65676163792042494F53202F204D425220E9858DE7BDAE2028E6B885E999A4E695B4E7A29FEFBC81E4BDBFE794A8E4B8ADE4B8BBE58886E589B2290D0A
@@TC~4450343DE5BFABE9809FE6A0BCE5BC8FE58C96E596AEE4B880E7A381E7A29FE58D80E782BA204E5446532028E4BF9DE79599E5908CE7A381E7A29FE585B6E4BB96E7A381E7A29FE58886E589B2290D0A
@@TC~4450353DE68E9BE68EA5E697A2E69C89E99AB1E8978F2045464920E7A381E7A29FE58886E589B2E4B8A6E68C87E6B4BEE7A381E7A29FE6A99FE4BBA3E8999F0D0A
@@TC~4450363DE7A7BBE999A4E68C87E5AE9AE7A381E7A29FE58D80E79A84E7A381E7A29FE6A99FE4BBA3E8999F2028E99AB1E8978F2045464920E794A8290D0A
@@TC~4450373DE9968BE5959FE58E9FE7949F204469736B5061727420E4BA92E58B95E8A696E7AA970D0A
@@TC~5442313DE8A8ADE5AE9AE5AE89E8A39DE79BAEE6A899E7A381E7A29FE6A99F0D0A
@@TC~5442323DE8A8ADE5AE9A20424344426F6F742028E9968BE6A99FE7A381E7A29FE6A99F202F20E99F8CE9AB94E6A8A1E5BC8F202F20E4BF9DE79599E58E9FE9A090E8A8AD290D0A
@@TC~5442333DE58887E68F9B20436F6D70616374204F5320E5A393E7B8AEE5AE89E8A39D20282F436F6D70616374290D0A
@@TC~5442343DE58887E68F9BE9A997E8AD89E698A0E5838FE5AE8CE695B4E680A720282F566572696679290D0A
@@TC~5442353DE58887E68F9BE5AE89E8A39DE69982E7A681E6ADA2204269744C6F636B657220E887AAE58B95E8A39DE7BDAEE58AA0E5AF860D0A
@@TC~5442363DE58887E68F9BE5AE89E8A39DE69982E887AAE58B95E795A5E9818E204F4F424520E79A84204D6963726F736F667420E5B8B3E688B6E888872057692D46690D0A
@@TC~5442373DE58887E68F9BE4B8BBE58A9FE883BDE8A1A8E5BA95E983A8E68C87E4BBA4E58D80E9A1AFE7A4BA0D0A
@@TC~5442383DE58887E68F9BE594AFE8AE80202F20E6A8A1E693ACE6A8A1E5BC8F2028E58385E794A2E7949FE88887E8A487E8A3BDE68C87E4BBA4EFBC8CE4B88DE5AFABE585A5E7A381E7A29F290D0A
@@TC~4E4F54455F323648325F4452563DE68F90E7A4BA202857696E313120323648322B29EFBC9AE6A0B8E5BF83E5BCB7E58C96E7B0BDE7ABA0E6AAA2E69FA5EFBC8CE5BBBAE8ADB0E584AAE58588E4BDBFE794A8205748435020E7B0BDE7BDB2E79A84E9A985E58B95E7A88BE5BC8FE380820D0A
@@TC~4452313DE5BE9EE79BAEE5898DE59FB7E8A18CE4B8ADE79A842057696E646F777320E58CAFE587BAE9A985E58B95E7A88BE5BC8F20282F4F6E6C696E65290D0A
@@TC~4452323DE5BE9EE99BA2E7B79A2057696E646F777320E7A381E7A29FE6A99FE58CAFE587BAE9A985E58B95E7A88BE5BC8F2028E4BE8BE5A682E9878DE7818CE5898DE58299E4BBBDE8888A20433A5C290D0A
@@TC~4452333DE5BE9E2049534F202F2057494D202F20455344202F2053574D20E698A0E5838FE693B7E58F96E9A985E58B95E7A88BE5BC8F2028E590ABE7B494E9A985E58B952049534F290D0A
@@TC~4452343DE7AB8BE58DB3E68F92E585A5E9A985E58B95E7A88BE5BC8FE588B0E99BA2E7B79A2057696E646F777320282F4164642D447269766572290D0A
@@TC~4452353DE58897E587BA2057696E646F777320E7A381E7A29FE6A99FE5B7B2E5AE89E8A39DE79A84E58D94E58A9BE5BBA0E59586E9A985E58B95E7A88BE5BC8F20282F4765742D44726976657273290D0A
@@TC~4452363DE8A8ADE5AE9A202F20E6B885E999A4E5AE89E8A39DE69982E887AAE58B95E68F92E585A5E79A84E9A985E58B95E7A88BE5BC8FE8B387E69699E5A4BE0D0A
@@TC~4452373DE58887E68F9BE58581E8A8B1E69CAAE7B0BDE7BDB2E9A985E58B95E7A88BE5BC8F20282F466F726365556E7369676E6564290D0A
@@TC~4243313DE79BB4E68EA5E5B087E696B0E5AE89E8A39DE79A842057696E646F777320E58AA0E585A5E9968BE6A99FE58A9FE883BDE8A1A82028424344426F6F74290D0A
@@TC~4243323DE6AAA2E8A696E79BAEE5898DE9968BE6A99FE58A9FE883BDE8A1A8E9A085E79BAE0D0A
@@TC~4243333DE8A8ADE5AE9AE9A090E8A8ADE9968BE6A99FE7B3BBE7B5B1E88887E58A9FE883BDE8A1A8E980BEE69982E7A792E695B80D0A
@@TC~4243343DE4BFAEE694B9E9968BE6A99FE58A9FE883BDE8A1A8E9A1AFE7A4BAE5908DE7A8B120286465736372697074696F6E290D0A
@@TC~4243353DE588AAE999A4E9968BE6A99FE58A9FE883BDE8A1A8E9A085E79BAE20282F64656C657465290D0A
@@TC~4243363DE58887E68F9BE79BAEE6A8992042434420E7A381E7A29FE58D8020282F73746F7265290D0A
@@TC~424C313DE58887E68F9BE5AE89E8A39DE69982E7A681E6ADA2204269744C6F636B657220E887AAE58B95E8A39DE7BDAEE58AA0E5AF860D0A
@@TC~424C323DE7AB8BE58DB3E5AFABE585A5E68896E8A7A3E999A42050726576656E74446576696365456E6372797074696F6E20E58E9FE589872028E99BA2E7B79A2FE7B79AE4B88A290D0A
@@TC~424C333DE6AAA2E8A696E68980E69C89E7A381E7A29FE58D80204269744C6F636B657220E78B80E6858B20286D616E6167652D626465202D737461747573290D0A
@@TC~424C343DE8A7A3E999A4E98E96E5AE9A204269744C6F636B657220E58AA0E5AF86E7A381E7A29FE6A99F2028343820E4BD8DE5BEA9E58E9FE98791E991B0E68896E5AF86E7A2BC290D0A
@@TC~424C353DE9979CE99689E4B8A6E8A7A3E5AF86204269744C6F636B657220286D616E6167652D626465202D6F6666290D0A
@@TC~424C363DE69AABE5819C202F20E7B9BCE7BA8C204269744C6F636B657220E4BF9DE8ADB70D0A
@@TC~424C373DE6898BE58B95E9968BE5959F204269744C6F636B657220E58AA0E5AF8620286D616E6167652D626465202D6F6E290D0A
@@TC~4F42313DE58887E68F9BE5AE89E8A39DE69982E887AAE58B95E5A597E794A8204F4F424520E795A5E9818EE8A8ADE5AE9A0D0A
@@TC~4F42323DE58887E68F9BE69CACE6A99FE5B8B3E688B6E6A8A1E5BC8F202850524F4D505420E6898BE58B95E8BCB8E585A5E5908DE7A8B1202F205553455220E887AAE58B95E5BBBAE7AB8B290D0A
@@TC~4F42333DE8A8ADE5AE9AE887AAE58B95E5BBBAE7AB8BE5B8B3E688B6E79A84E4BDBFE794A8E88085E5908DE7A8B1E88887E5AF86E7A2BC20285553455220E6A8A1E5BC8FE794A8290D0A
@@TC~4F42343DE8A8ADE5AE9A202F20E6B885E999A4E887AAE8A882E99BBBE885A6E5908DE7A8B12028E981B8E5A1AB290D0A
@@TC~4F42353DE8A8ADE5AE9A202F20E6B885E999A4E9A696E6ACA1E799BBE585A5E887AAE58B95E59FB7E8A18CE68C87E4BBA4E7A2BC202846697273744C6F676F6E436F6D6D616E6473290D0A
@@TC~4F42363DE981B8E6938720584D4C20E89995E79086E599A8E69EB6E6A78B20284155544F202F20616D643634202F2061726D3634290D0A
@@TC~4F42373DE7AB8BE58DB3E5B08DE99BA2E7B79A2057696E646F777320E5AFABE585A520756E617474656E642E786D6C20E88887204279706173734E524F0D0A
@@TC~4F42383DE5BE9EE99BA2E7B79A2057696E646F777320E7A7BBE999A420756E617474656E642E786D6C0D0A
@@TC~4F50545F444553433DE4BBBF204469736D2B2B20E99AB1E7A781E69C80E4BDB3E58C96E88887E7B494204449534D20E7A7BBE999A4E4BD88E5BBBAE68789E794A8E7A88BE5BC8F2028E5858D20506F7765725368656C6CEFBC8CE4BF9DE79599204D6963726F736F66742053746F726520E88887E59FBAE7A48EE5B7A5E585B729E380820D0A
@@TC~4F50313DE58887E68F9BE5AE89E8A39DE69982E887AAE58B95E9979CE99689E5BBA3E5918AE68EA8E5BBA3E88887E8A8BAE696B7E8B387E696992028E98199E6B8AC290D0A
@@TC~4F50323DE58887E68F9BE5AE89E8A39DE69982E887AAE58B95E7A7BBE999A4E9A090E8A8ADE6B885E596AEE79A84E58697E99898E4BD88E5BBBAE68789E794A8E7A88BE5BC8F0D0A
@@TC~4F50333DE7AB8BE58DB3E5B08DE68C87E5AE9A2057696E646F777320E5A597E794A8E3808CE9979CE99689E5BBA3E5918AE88887E8A8BAE696B7E8B387E69699E3808D28E99BA2E7B79A2FE7B79AE4B88A290D0A
@@TC~4F50343DE58897E587BAE68C87E5AE9A2057696E646F777320E79A84E4BD88E5BBBAE68789E794A8E7A88BE5BC8FE6B885E596AE202850726F766973696F6E65642041707078290D0A
@@TC~4F50353DE7AB8BE58DB3E59FB7E8A18CE5AE89E585A8E9A090E8A8ADE6B885E596AEE7A7BBE999A4E58697E99898E68789E794A8E7A88BE5BC8F2028E4BF9DE795992053746F72652FE5B08FE7AE97E79BA42FE79BB8E78987290D0A
@@TC~4F50363DE4BE9DE9979CE98DB5E8A99EE7A7BBE999A4E68C87E5AE9AE4BD88E5BBBAE68789E794A8E7A88BE5BC8F2028E4BE8BE5A6822058626F78E3808142696E67E38081436C69706368616D70E380815465616D73290D0A
@@TC~5754313DE58887E68F9BE5AE89E8A39DE782BA2057696E646F777320546F20476F20285754472920E58FAFE6949CE5BC8FE7B3BBE7B5B1E6A8A1E5BC8F0D0A
@@TC~5754323DE58887E68F9BE5B18FE894BDE4B8BBE6A99FE585A7E5BBBAE7A381E7A29F202853616E506F6C6963793D34EFBC8CE998B2E6ADA2E8AAA4E58B95E4B8BBE6A99FE8B387E69699290D0A
@@TC~5754333DE4B880E98DB5E6BA96E582992057544720E5A496E68EA5E7A381E7A29FEFBC9A4D425220E99B99E9968BE6A99F20283330304D42204641543332202B204E544653EFBC8CE79BB8E5AEB920554546492B42494F53290D0A
@@TC~5754343DE4B880E98DB5E6BA96E582992057544720E5A496E68EA5E7A381E7A29FEFBC9A47505420E7B494205545464920283236304D4220454649202B204D5352202B204E544653EFBC8CE694AFE68FB4203254422B20535344290D0A
@@TC~5754353DE7AB8BE58DB3E5B08DE697A2E69C89E99BA2E7B79A2057696E646F777320E5A597E794A82057544720E799BBE98C84E58F83E695B80D0A
@@TC~444F4E455F494E5354414C4C3DE585A8E983A8E5AE89E8A39DE4BD9CE6A5ADE5B7B2E5AE8CE68890EFBC81E8AB8BE9878DE696B0E5959FE58B95E99BBBE885A6E4B8A6E7A7BBE999A4E5AE89E8A39DE5AA92E9AB94E380820D0A
@@SC~4150505F5449544C453D4449534D2057696E646F777320E5AE89E8A385E58AA9E6898B2076302E310D0A
@@SC~4D4F44455F50453D57696E646F777320504520E5AE89E8A385E7A88BE5BA8F0D0A
@@SC~4D4F44455F57494E3DE5B7B2E5AE89E8A385E79A842057696E646F77730D0A
@@SC~4355525F4346473DE5BD93E5898DE8AEBEE7BDAEE69198E8A681EFBC9A0D0A
@@SC~535F494D473DE6BA90E698A0E5838F0D0A
@@SC~535F4944583DE7B3BBE7BB9FE78988E69CAC0D0A
@@SC~535F5447543DE5AE89E8A385E79BAEE6A0870D0A
@@SC~535F4243443DE590AFE58AA8E58AA0E8BDBD58B8BE5BA8F0D0A
@@SC~535F4F50543DE6A0B8E5BF83E98089E9A1B90D0A
@@SC~535F54574B3DE4BC98E58C96E4B88E205754470D0A
@@SC~535F4452563DE6B3A8E585A5E9A9B1E58AA80D0A
@@SC~4E4F545F5345543DE5B09AE69CAAE8AEBEE7BDAEEFBC8CE8AFB7E68C89203120E689ABE68F8FE68896E68C89204920E4BB8E2049534F20E68F90E58F960D0A
@@SC~464F554E445F4D554C54493DE585B1E6A380E6B58BE588B0E5A49AE4B8AAE698A0E5838FE69687E4BBB6EFBC8CE68C89203120E58887E68DA2EFBC9A0D0A
@@SC~4D313DE689ABE68F8F202F20E68C87E5AE9AE698A0E5838FE69687E4BBB620282E77696D202F202E657364202F202E73776D290D0A
@@SC~4D323DE8AFBBE58F96E698A0E5838FE78988E69CACE58897E8A1A8E5B9B6E98089E68BA9E7B4A2E5BC9520284449534D202F4765742D57696D496E666F290D0A
@@SC~4D333D4469736B5061727420E7A381E79B98E7AEA1E79086E5B7A5E585B72028E69FA5E79C8B202F20E4B880E994AE205545464920E68896204D4252202F20E6A0BCE5BC8FE58C96202F20E8A385E8BDBD20454649290D0A
@@SC~4D343DE8AEBEE7BDAEE5AE89E8A385E79BAEE6A087E38081E590AFE58AA8E5BC95E5AFBCE4B88EE6A0B8E5BF83E98089E9A1B92028436F6D70616374202F20566572696679202F20E58FAAE8AFBBE6A8A1E5BC8F290D0A
@@SC~4D353DE9A9B1E58AA8E7A88BE5BA8FE5B7A5E585B72028E4BB8EE88194E69CBA202F20E884B1E69CBAE7B3BBE7BB9F202F2049534F202F2057494D202F2045534420E5AFBCE587BAE5B9B6E6B7BBE58AA0290D0A
@@SC~4D363D42434420E590AFE58AA8E88F9CE58D95E7AEA1E79086E5B7A5E585B72028E6B7BBE58AA0E696B0E7B3BBE7BB9F202F20E8AEBEE9BB98E8AEA4202F20E9878DE591BDE5908D202F20E588A0E999A4290D0A
@@SC~4D373D4269744C6F636B657220E68EA7E588B6E4B88EE7AEA1E790862028E9BB98E8AEA4E7A681E794A8E887AAE58AA8E58AA0E5AF86202F20E884B1E69CBAE7AD96E795A5202F206D616E6167652D626465290D0A
@@SC~4D383D4F4F424520E697A0E4BABAE58F82E4B88E20584D4C2028E9BB98E8AEA4E8B7B3E8BF87204D6963726F736F667420E5B890E688B7E4B88E2057692D4669EFBC8CE6898BE58AA8E8BE93E585A5E69CACE59CB0E5B890E688B7290D0A
@@SC~4D4F3DE7B3BBE7BB9FE4BC98E58C96E4B88EE7B2BEE7AE802028E585B3E997ADE5B9BFE5918AE4B88EE8AF8AE696ADE695B0E68DAE202F20E7BAAF204449534D20E588A0E999A4E9A284E9858DE5BA94E794A8290D0A
@@SC~4D573D57696E646F777320546F20476F20285754472920E4BEBFE690BAE5BC8FE7B3BBE7BB9FE6A8A1E5BC8FE4B88E2055534220E7A381E79B98E58886E58CBA0D0A
@@SC~4D493D5BE58FAFE98089E5A487E980895D20E4BB8E2049534F20E68F90E58F96E698A0E5838FE69687E4BBB6202857696E646F777320E58E9FE7949FE8A385E8BDBD202F20372D5A6970290D0A
@@SC~4D4C3DE58887E68DA2E7958CE99DA2E8AFADE8A8802028E88BB1202F20E7B981202F20E7AE80290D0A
@@SC~4D433DE5A48DE588B6E5AE8CE695B4E6ADA5E9AA44203920E591BDE4BBA40D0A
@@SC~4D393DE5BC80E5A78BE689A7E8A18C204449534D20E5AE89E8A3852057696E646F77730D0A
@@SC~4D303DE98080E587BA0D0A
@@SC~4241434B3DE8BF94E59B9EE4B8BBE88F9CE58D950D0A
@@SC~444F434B5F4844523DE5BA95E983A8E591BDE4BBA4E58CBA202D20E69C80E8BF91203420E69DA10D0A
@@SC~444F434B5F454D5054593D28E5B09AE69CAAE689A7E8A18CE4BBBBE4BD95E591BDE4BBA4290D0A
@@SC~444F434B5F4E4558543DE9A284E8A78820390D0A
@@SC~505245565F4844523DE591BDE4BBA4E9A284E8A7880D0A
@@SC~434F50595F505245563DE5A48DE588B6E9A284E8A788E591BDE4BBA40D0A
@@SC~524F5F414C4C4F575F504154483DE69CACE59CB0E689BEE4B88DE588B0E6ADA4E8B7AFE5BE84EFBC9BE58FAAE8AFBBE6A8A1E5BC8FE4B88BE5B7B2E694BEE8A18CE4BE9BE7949FE68890E591BDE4BBA4E380820D0A
@@SC~524F5F4D414E55414C5F4944583DE697A0E7AEA1E79086E59198E69D83E99990E5B7B2E8B7B3E8BF87204449534D20E69FA5E8AFA2EFBC9BE8AFB7E6898BE58AA8E8BE93E585A5E78988E69CACE7B4A2E5BC952028E4BE8BE5A682203120E68896203629E380820D0A
@@SC~524F5F4E4F41444D494E5F4C4F434B3DE99C80E8A681E7AEA1E79086E59198E69D83E99990E6898DE883BDE585B3E997ADE58FAAE8AFBBE6A8A1E5BC8FE380820D0A
@@SC~524F5F424C4F434B45443DE58FAAE8AFBBE6A8A1E5BC8FE4B88BE5B7B2E7A681E794A8E4BAA4E4BA92E5BC8FE58699E585A5E5B7A5E585B7E380820D0A
@@SC~524F5F4E4F5F455845433DE58FAAE8AFBBE6A8A1E5BC8FE4B88BE5B7B2E7A681E794A8E79BB4E68EA5E689A7E8A18CE58A9FE883BDE380820D0A
@@SC~505F4F50543DE8AFB7E8BE93E585A5E98089E9A1B9EFBC9A0D0A
@@SC~505F504154483DE8AFB7E8BE93E585A5E68896E68B96E694BEE8B7AFE5BE84EFBC9A0D0A
@@SC~505F494E4445583DE8AFB7E8BE93E585A5E78988E69CACE7B4A2E5BC95E58FB72028E4BE8BE5A682203120E68896203629EFBC9A0D0A
@@SC~505F4449534B4E554D3DE8AFB7E8BE93E585A5E7A381E79B98E7BC96E58FB72028E4BE8BE5A682203029EFBC9A0D0A
@@SC~505F564F4C4E554D3DE8AFB7E8BE93E585A5E58DB7E7BC96E58FB72028566F6C756D6529EFBC9A0D0A
@@SC~505F504152544E554D3DE8AFB7E8BE93E585A52045464920E58886E58CBAE7BC96E58FB72028E9809AE5B8B8E4B8BA203129EFBC9A0D0A
@@SC~505F4546494C54523D45464920E9A9B1E58AA8E599A8E58FB72028412D5A290D0A
@@SC~505F57494E4C54523D57696E646F777320E9A9B1E58AA8E599A8E58FB72028412D5A290D0A
@@SC~505F4452563DE8AFB7E8BE93E585A5E9A9B1E58AA8E599A8E58FB72028E4BE8BE5A682205729EFBC9A0D0A
@@SC~505F57494E5F4452563D57696E646F777320E9A9B1E58AA8E599A8E58FB70D0A
@@SC~505F4F55545F4449523DE8BE93E587BAE69687E4BBB6E5A4B90D0A
@@SC~5343414E5F4D53473DE6ADA3E59CA8E689ABE68F8FE59084E9A9B1E58AA8E599A8E79A84205C736F75726365735C696E7374616C6C2E2A20E4B88E205C45787472616374656457494D5C696E7374616C6C2E2A202E2E2E0D0A
@@SC~4E4F5F494D475F464F554E443DE69CAAE689ABE68F8FE588B0E78EB0E68890E698A0E5838FE69687E4BBB6EFBC8CE88BA5E58FAAE69C89202E69736F20E8AFB7E68C892049E380820D0A
@@SC~505F494D475F48494E543DE8AFB7E8BE93E585A5E4B88AE696B9E7BC96E58FB7EFBC8CE68896E68B96E694BEE5AE8CE695B4E69687E4BBB6E8B7AFE5BE842028E79599E7A9BAE58F96E6B68829EFBC9A0D0A
@@SC~4552525F41444D494E3D5BE99499E8AFAF5D20E8AFB7E5AFB9E6ADA4E69687E4BBB6E58FB3E994AEE2809CE4BBA5E7AEA1E79086E59198E8BAABE4BBBDE8BF90E8A18CE2809DEFBC810D0A
@@SC~4552525F4E4F54464F554E443D5BE99499E8AFAF5D20E689BEE4B88DE588B0E8B7AFE5BE84EFBC9A0D0A
@@SC~4552525F4E4F494D473D5BE99499E8AFAF5D20E8AFB7E58588E8AEBEE7BDAEE6BA90E698A0E5838FE69687E4BBB6E380820D0A
@@SC~4552525F4E4F4944583D5BE99499E8AFAF5D20E8AFB7E58588E98089E68BA9E7B3BBE7BB9FE78988E69CACE7B4A2E5BC95E380820D0A
@@SC~4552525F4E4F5447543D5BE99499E8AFAF5D20E8AFB7E58588E8AEBEE7BDAEE5AE89E8A385E79BAEE6A087E9A9B1E58AA8E599A8E380820D0A
@@SC~4552525F4E554D3D5BE99499E8AFAF5D20E5BF85E9A1BBE8BE93E585A5E7BAAFE695B0E5AD97E380820D0A
@@SC~4552525F4C54523D5BE99499E8AFAF5D20E697A0E69588E79A84E9A9B1E58AA8E599A8E58FB72028E5BF85E9A1BBE4B8BA20412D5A29E380820D0A
@@SC~4552525F475549443D5BE99499E8AFAF5D20E697A0E69588E79A84204755494420E6A0BCE5BC8F2028E5BF85E9A1BBE794A8E88AB1E68BACE58FB7E68BACE8B5B7EFBC8CE4BE8BE5A682207B63757272656E747D20E68896207B78787878787878782D2E2E2E7D29E380820D0A
@@SC~4552525F584452563D5BE99499E8AFAF5D20E4B88DE58FAFE4BDBFE794A82057696E504520E58685E5AD98E9A9B1E58AA8E599A820583AE380820D0A
@@SC~4552525F5359534452563D5BE5AE89E585A8E68BA6E688AA5D20E4B88DE58FAFE6938DE4BD9CE5BD93E5898DE6ADA3E59CA8E8BF90E8A18CE4B8ADE79A84E7B3BBE7BB9FE9A9B1E58AA8E599A8E380820D0A
@@SC~4552525F53414D455F4C54523D5BE99499E8AFAF5D20E590AFE58AA8E9A9B1E58AA8E599A8E58FB7E4B88EE7B3BBE7BB9FE9A9B1E58AA8E599A8E58FB7E4B88DE58FAFE79BB8E5908CE380820D0A
@@SC~4552525F53414D455F554546493D5BE5AE89E585A8E68BA6E688AA5D2055454649202F20414C4C202F2057544720E6A8A1E5BC8FE4B88BE590AFE58AA8E4B88EE7B3BBE7BB9FE9A9B1E58AA8E599A8E58FB7E4B88DE58FAFE79BB8E5908C2028E8AFB7E68C87E5AE9AE78BACE7AB8B2046415433322045464920E68896E694B9E4B8BA2042494F5320E6A8A1E5BC8F29E380820D0A
@@SC~4552525F555345443D5BE99499E8AFAF5D20E8AFA5E9A9B1E58AA8E599A8E58FB7E5B7B2E8A2ABE58DA0E794A8EFBC9A0D0A
@@SC~4552525F4E4F57494E3D5BE99499E8AFAF5D20E8AFA5E9A9B1E58AA8E599A8E689BEE4B88DE588B0E69C89E69588E79A842057696E646F777320E5AE89E8A385E79BAEE5BD95E380820D0A
@@SC~4552525F4449534D5F524541443D5BE99499E8AFAF5D204449534D20E697A0E6B395E8AFBBE58F96E6ADA4E698A0E5838FE69687E4BBB6E380820D0A
@@SC~4552525F5754475F424F4F543D5BE5AE89E585A8E68BA6E688AA5D2057544720E6A8A1E5BC8FE5BF85E9A1BBE6988EE7A1AE68C87E5AE9A2055534220E590AFE58AA8E9A9B1E58AA8E599A8E58FB7EFBC8CE4B88DE58FAFE4BDBFE794A8204155544FE380820D0A
@@SC~4552525F524553455256455F5553523D5BE99499E8AFAF5D20E4B88DE58FAFE4BDBFE794A82057696E646F777320E58685E7BDAEE4BF9DE79599E5B890E688B7E5908DE7A7B0E380820D0A
@@SC~5741524E5F574950453D5BE8ADA6E5918A5D204469736B5061727420636C65616E20E5B086E5BDBBE5BA95E6B885E999A4E68980E98089E7A381E79B98E79A84E68980E69C89E695B0E68DAEEEFBC810D0A
@@SC~5741524E5F4E4F545F4F534449534B3D5BE7A1AEE8AEA45D20E8AFB7E6A0B8E5AFB9E4B88AE696B9E58886E58CBAE4B88DE698AFE682A8E5BD93E5898DE8BF90E8A18CE4B8ADE79A84E7B3BBE7BB9FE7A381E79B98E380820D0A
@@SC~4450313DE69FA5E79C8BE68C87E5AE9AE7A381E79B98E79A84E58886E58CBA20286C69737420706172746974696F6E290D0A
@@SC~4450323DE4B880E994AEE58886E58CBAE695B4E59D97E7A381E79B98EFBC9A55454649202F2047505420E6A087E58786E9858DE7BDAE2028E6B885E999A4E695B4E79B98EFBC814546492B4D53522B57696E290D0A
@@SC~4450333DE4B880E994AEE58886E58CBAE695B4E59D97E7A381E79B98EFBC9A4C65676163792042494F53202F204D425220E9858DE7BDAE2028E6B885E999A4E695B4E79B98EFBC81E6B4BBE58AA8E4B8BBE58886E58CBA290D0A
@@SC~4450343DE5BFABE9809FE6A0BCE5BC8FE58C96E58D95E4B88AE58DB7E4B8BA204E5446532028E4BF9DE79599E5908CE7A381E79B98E585B6E4BB96E58886E58CBA290D0A
@@SC~4450353DE8A385E8BDBD2045464920E58886E58CBAE5B9B6E58886E9858DE9A9B1E58AA8E599A8E58FB70D0A
@@SC~4450363DE588A0E999A4E68C87E5AE9AE58DB7E79A84E9A9B1E58AA8E599A8E58FB72028E99A90E8978F2045464920E794A8290D0A
@@SC~4450373DE68993E5BC80E58E9FE7949F204469736B5061727420E4BAA4E4BA92E7AA97E58FA30D0A
@@SC~5442313DE8AEBEE7BDAEE5AE89E8A385E79BAEE6A087E9A9B1E58AA8E599A80D0A
@@SC~5442323DE8AEBEE7BDAE20424344426F6F742028E590AFE58AA8E9A9B1E58AA8E599A8202F20E59BBAE4BBB6E6A8A1E5BC8F202F20E4BF9DE79599E58E9FE9BB98E8AEA4290D0A
@@SC~5442333DE58887E68DA220436F6D70616374204F5320E58E8BE7BCA9E5AE89E8A38520282F436F6D70616374290D0A
@@SC~5442343DE58887E68DA2E9AA8CE8AF81E698A0E5838FE5AE8CE695B4E680A720282F566572696679290D0A
@@SC~5442353DE58887E68DA2E5AE89E8A385E697B6E7A681E794A8204269744C6F636B657220E887AAE58AA8E8AEBEE5A487E58AA0E5AF860D0A
@@SC~5442363DE58887E68DA2E5AE89E8A385E697B6E887AAE58AA8E8B7B3E8BF87204F4F424520E79A84204D6963726F736F667420E5B890E688B7E4B88E2057692D46690D0A
@@SC~5442373DE58887E68DA2E4B8BBE88F9CE58D95E5BA95E983A8E591BDE4BBA4E58CBAE698BEE7A4BA0D0A
@@SC~5442383DE58887E68DA2E58FAAE8AFBB202F20E6A8A1E68B9FE6A8A1E5BC8F2028E4BB85E7949FE68890E4B88EE5A48DE588B6E591BDE4BBA4EFBC8CE4B88DE58699E585A5E7A381E79B98290D0A
@@SC~4E4F54455F323648325F4452563DE68F90E7A4BA202857696E313120323648322B29EFBC9AE58685E6A0B8E5BCBAE58C96E7ADBEE5908DE6A0A1E9AA8CEFBC8CE5BBBAE8AEAEE4BC98E58588E4BDBFE794A8205748435020E7ADBEE5908DE79A84E9A9B1E58AA8E7A88BE5BA8FE380820D0A
@@SC~4452313DE4BB8EE5BD93E5898DE8BF90E8A18CE79A842057696E646F777320E5AFBCE587BAE9A9B1E58AA8E7A88BE5BA8F20282F4F6E6C696E65290D0A
@@SC~4452323DE4BB8EE884B1E69CBA2057696E646F777320E9A9B1E58AA8E599A8E5AFBCE587BAE9A9B1E58AA8E7A88BE5BA8F2028E4BE8BE5A682E9878DE8A385E5898DE5A487E4BBBDE697A720433A5C290D0A
@@SC~4452333DE4BB8E2049534F202F2057494D202F20455344202F2053574D20E698A0E5838FE68F90E58F96E9A9B1E58AA8E7A88BE5BA8F2028E590ABE7BAAFE9A9B1E58AA82049534F290D0A
@@SC~4452343DE7AB8BE58DB3E59091E884B1E69CBA2057696E646F777320E6B7BBE58AA0E9A9B1E58AA8E7A88BE5BA8F20282F4164642D447269766572290D0A
@@SC~4452353DE58897E587BA2057696E646F777320E9A9B1E58AA8E599A8E5B7B2E5AE89E8A385E79A84E7ACACE4B889E696B9E9A9B1E58AA8E7A88BE5BA8F20282F4765742D44726976657273290D0A
@@SC~4452363DE8AEBEE7BDAE202F20E6B885E999A4E5AE89E8A385E697B6E887AAE58AA8E6B7BBE58AA0E79A84E9A9B1E58AA8E7A88BE5BA8FE69687E4BBB6E5A4B90D0A
@@SC~4452373DE58887E68DA2E58581E8AEB8E69CAAE7ADBEE5908DE9A9B1E58AA8E7A88BE5BA8F20282F466F726365556E7369676E6564290D0A
@@SC~4243313DE79BB4E68EA5E5B086E696B0E5AE89E8A385E79A842057696E646F777320E6B7BBE58AA0E588B0E590AFE58AA8E88F9CE58D952028424344426F6F74290D0A
@@SC~4243323DE69FA5E79C8BE5BD93E5898DE590AFE58AA8E88F9CE58D95E9A1B90D0A
@@SC~4243333DE8AEBEE7BDAEE9BB98E8AEA4E590AFE58AA8E7B3BBE7BB9FE4B88EE88F9CE58D95E8B685E697B6E7A792E695B00D0A
@@SC~4243343DE4BFAEE694B9E590AFE58AA8E88F9CE58D95E698BEE7A4BAE5908DE7A7B020286465736372697074696F6E290D0A
@@SC~4243353DE588A0E999A4E590AFE58AA8E88F9CE58D95E9A1B920282F64656C657465290D0A
@@SC~4243363DE58887E68DA2E79BAEE6A0872042434420E9A9B1E58AA8E599A820282F73746F7265290D0A
@@SC~424C313DE58887E68DA2E5AE89E8A385E697B6E7A681E794A8204269744C6F636B657220E887AAE58AA8E8AEBEE5A487E58AA0E5AF860D0A
@@SC~424C323DE7AB8BE58DB3E58699E585A5E68896E8A7A3E999A42050726576656E74446576696365456E6372797074696F6E20E7AD96E795A52028E884B1E69CBA2FE88194E69CBA290D0A
@@SC~424C333DE69FA5E79C8BE68980E69C89E58DB7E79A84204269744C6F636B657220E78AB6E6808120286D616E6167652D626465202D737461747573290D0A
@@SC~424C343DE8A7A3E99481204269744C6F636B657220E58AA0E5AF86E9A9B1E58AA8E599A82028343820E4BD8DE681A2E5A48DE5AF86E992A5E68896E5AF86E7A081290D0A
@@SC~424C353DE585B3E997ADE5B9B6E8A7A3E5AF86204269744C6F636B657220286D616E6167652D626465202D6F6666290D0A
@@SC~424C363DE68C82E8B5B7202F20E681A2E5A48D204269744C6F636B657220E4BFAEE68AA40D0A
@@SC~424C373DE6898BE58AA8E5BC80E590AF204269744C6F636B657220E58AA0E5AF8620286D616E6167652D626465202D6F6E290D0A
@@SC~4F42313DE58887E68DA2E5AE89E8A385E697B6E887AAE58AA8E5BA94E794A8204F4F424520E8B7B3E8BF87E8AEBEE7BDAE0D0A
@@SC~4F42323DE58887E68DA2E69CACE59CB0E5B890E688B7E6A8A1E5BC8F202850524F4D505420E6898BE58AA8E8BE93E585A5E5908DE7A7B0202F205553455220E887AAE58AA8E5889BE5BBBA290D0A
@@SC~4F42333DE8AEBEE7BDAEE887AAE58AA8E5889BE5BBBAE5B890E688B7E79A84E794A8E688B7E5908DE4B88EE5AF86E7A08120285553455220E6A8A1E5BC8FE794A8290D0A
@@SC~4F42343DE8AEBEE7BDAE202F20E6B885E999A4E887AAE5AE9AE4B989E8AEA1E7AE97E69CBAE5908D2028E98089E5A1AB290D0A
@@SC~4F42353DE8AEBEE7BDAE202F20E6B885E999A4E9A696E6ACA1E799BBE5BD95E887AAE58AA8E689A7E8A18CE8849AE69CAC202846697273744C6F676F6E436F6D6D616E6473290D0A
@@SC~4F42363DE98089E68BA920584D4C20E5A484E79086E599A8E4BD93E7B3BBE7BB93E69E8420284155544F202F20616D643634202F2061726D3634290D0A
@@SC~4F42373DE7AB8BE58DB3E59091E884B1E69CBA2057696E646F777320E58699E585A520756E617474656E642E786D6C20E4B88E204279706173734E524F0D0A
@@SC~4F42383DE4BB8EE884B1E69CBA2057696E646F777320E588A0E999A420756E617474656E642E786D6C0D0A
@@SC~4F50545F444553433DE4BBBF204469736D2B2B20E99A90E7A781E4BC98E58C96E4B88EE7BAAF204449534D20E588A0E999A4E9A284E9858DE5BA94E794A82028E5858D20506F7765725368656C6CEFBC8CE4BF9DE79599204D6963726F736F66742053746F726520E4B88EE59FBAE7A180E5B7A5E585B729E380820D0A
@@SC~4F50313DE58887E68DA2E5AE89E8A385E697B6E887AAE58AA8E585B3E997ADE5B9BFE5918AE68EA8E5B9BFE4B88EE8AF8AE696ADE695B0E68DAE2028E981A5E6B58B290D0A
@@SC~4F50323DE58887E68DA2E5AE89E8A385E697B6E887AAE58AA8E588A0E999A4E9BB98E8AEA4E58897E8A1A8E79A84E58697E4BD99E9A284E9858DE5BA94E794A80D0A
@@SC~4F50333DE7AB8BE58DB3E5AFB9E68C87E5AE9A2057696E646F777320E5BA94E794A8E2809CE585B3E997ADE5B9BFE5918AE4B88EE8AF8AE696ADE695B0E68DAEE2809D28E884B1E69CBA2FE88194E69CBA290D0A
@@SC~4F50343DE58897E587BAE68C87E5AE9A2057696E646F777320E79A84E9A284E9858DE5BA94E794A8E58897E8A1A8202850726F766973696F6E65642041707078290D0A
@@SC~4F50353DE7AB8BE58DB3E689A7E8A18CE5AE89E585A8E9BB98E8AEA4E58897E8A1A8E588A0E999A4E58697E4BD99E5BA94E794A82028E4BF9DE795992053746F72652FE8AEA1E7AE97E599A82FE785A7E78987290D0A
@@SC~4F50363DE68C89E585B3E994AEE8AF8DE588A0E999A4E68C87E5AE9AE9A284E9858DE5BA94E794A82028E4BE8BE5A6822058626F78E3808142696E67E38081436C69706368616D70E380815465616D73290D0A
@@SC~5754313DE58887E68DA2E5AE89E8A385E4B8BA2057696E646F777320546F20476F20285754472920E4BEBFE690BAE5BC8FE7B3BBE7BB9FE6A8A1E5BC8F0D0A
@@SC~5754323DE58887E68DA2E5B18FE894BDE4B8BBE69CBAE58685E7BDAEE7A381E79B98202853616E506F6C6963793D34EFBC8CE998B2E6ADA2E8AFAFE58AA8E4B8BBE69CBAE695B0E68DAE290D0A
@@SC~5754333DE4B880E994AEE58786E5A4872057544720E5A496E68EA5E7A381E79B98EFBC9A4D425220E58F8CE590AFE58AA820283330304D42204641543332202B204E544653EFBC8CE585BCE5AEB920554546492B42494F53290D0A
@@SC~5754343DE4B880E994AEE58786E5A4872057544720E5A496E68EA5E7A381E79B98EFBC9A47505420E7BAAF205545464920283236304D4220454649202B204D5352202B204E544653EFBC8CE694AFE68C81203254422B20535344290D0A
@@SC~5754353DE7AB8BE58DB3E5AFB9E78EB0E69C89E884B1E69CBA2057696E646F777320E5BA94E794A82057544720E6B3A8E5868CE8A1A8E58F82E695B00D0A
@@SC~444F4E455F494E5354414C4C3DE585A8E983A8E5AE89E8A385E4BD9CE4B89AE5B7B2E5AE8CE68890EFBC81E8AFB7E9878DE590AFE8AEA1E7AE97E69CBAE5B9B6E7A7BBE999A4E5AE89E8A39DE5AA92E8B4A8E380820D0A
