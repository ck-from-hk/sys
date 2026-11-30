@echo off
setlocal EnableExtensions EnableDelayedExpansion

:: ============================================================================
:: DISM Windows Installer v0.1
:: Project URL: www.github.com/ck-from-hk/sys
:: Pure ASCII Batch Core + Tail UTF-8 Language Pack [EN / TC / SC]
:: Features: Auto Read-Only Mode [NoAdmin / Manual Dry-Run], One-Click Copy,
::           Command Dock [1.[NoAdmin] aligned], DiskPart, DISM, OOBE, WTG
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
(echo. > "%TEMP%\._dism_ttest.tmp") 2>nul && (
    del /f /q "%TEMP%\._dism_ttest.tmp" >nul 2>&1
) || (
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
(echo. > "%~dp0._dism_wtest.tmp") 2>nul && (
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
echo   [2] Traditional Chinese [TC - UTF-8]
echo   [3] Simplified Chinese [SC - UTF-8]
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
:: Write first via echo [100% immune to &, |, <, >, quotes], then test for '=' safely on file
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
:: GENERAL SUBROUTINES [Pure ASCII]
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
chcp 65001 >nul 2>&1
set "CP_CHANGED=1"
set "_LPFX=@@!CUR_LANG!~"
for /f "usebackq tokens=1,* delims==" %%A in (`findstr /b /l "!_LPFX!" "%~f0"`) do (
    set "_LK=%%A"
    set "_LV=%%B"
    set "_LK=!_LK:~5!"
    if defined _LV set "_LV=!_LV:@@=!"
    set "L_!_LK!=!_LV!"
)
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
@@TC~APP_TITLE=DISM Windows 安裝小幫手 v0.1@@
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
@@TC~M4=設定安裝目標、開機引導與核心選項 (Compact / Verify / 唯讀模式)@@
@@TC~M5=驅動程式工具 (從線上 / 離線系統 / ISO / WIM / ESD 匯出並插入)@@
@@TC~M6=BCD 開機功能表管理工具 (加入新系統 / 設預設 / 改名 / 刪除)@@
@@TC~M7=BitLocker 控制與管理 (預設停用自動加密 / 離線原則 / manage-bde)@@
@@TC~M8=OOBE 自動安裝 XML (預設略過 Microsoft 帳戶與 Wi-Fi，手動輸入本機帳戶)@@
@@TC~MO=系統最佳化與精簡 (關閉廣告與診斷資料 / 純 DISM 移除佈建應用程式)@@
@@TC~MW=Windows To Go (WTG) 可攜式系統模式與 USB 磁碟機分割@@
@@TC~MI=[可選備援] 從 ISO 擷取映像檔 (Windows 原生掛接 / 7-Zip)@@
@@TC~ML=切換介面語言 (英 / 繁 / 簡)@@
@@TC~MC=複製完整步驟 9 指令@@
@@TC~M9=開始執行 DISM 安裝 Windows@@
@@TC~M0=結束@@
@@TC~BACK=返回主功能表@@
@@TC~DOCK_HDR=底部指令區 - 最近 4 筆@@
@@TC~DOCK_EMPTY=(尚未執行任何指令)@@
@@TC~DOCK_NEXT=預覽 9@@
@@TC~PREV_HDR=指令預覽@@
@@TC~COPY_PREV=複製預覽指令@@
@@TC~RO_ALLOW_PATH=本機找不到此路徑；唯讀模式下已放行供產生指令。@@
@@TC~RO_MANUAL_IDX=無系統管理員權限已略過 DISM 查詢；請手動輸入版本索引 (例如 1 或 6)。@@
@@TC~RO_NOADMIN_LOCK=需要系統管理員權限才能關閉唯讀模式。@@
@@TC~RO_BLOCKED=唯讀模式下已停用互動式寫入工具。@@
@@TC~RO_NO_EXEC=唯讀模式下已停用直接執行功能。@@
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
@@TC~ERR_ADMIN=[錯誤] 請對本檔案按右鍵「以系統管理員身分執行」！@@
@@TC~ERR_NOTFOUND=[錯誤] 找不到路徑：@@
@@TC~ERR_NOIMG=[錯誤] 請先設定來源映像檔。@@
@@TC~ERR_NOIDX=[錯誤] 請先選擇系統版本索引。@@
@@TC~ERR_NOTGT=[錯誤] 請先設定安裝目標磁碟機。@@
@@TC~ERR_NUM=[錯誤] 必須輸入純數字。@@
@@TC~ERR_LTR=[錯誤] 無效的磁碟機代號 (必須為 A-Z)。@@
@@TC~ERR_GUID=[錯誤] 無效的 GUID 格式 (必須以大括號包住，例如 {current} 或 {xxxxxxxx-...})。@@
@@TC~ERR_XDRV=[錯誤] 不可使用 WinPE 記憶體磁碟機 X:。@@
@@TC~ERR_SYSDRV=[安全攔截] 不可操作目前正在執行中的系統磁碟機。@@
@@TC~ERR_SAME_LTR=[錯誤] 開機磁碟機與系統磁碟機代號不可相同。@@
@@TC~ERR_SAME_UEFI=[安全攔截] UEFI / ALL / WTG 模式下開機與系統磁碟機代號不可相同 (請指定獨立 FAT32 EFI 或改為 BIOS 模式)。@@
@@TC~ERR_USED=[錯誤] 該磁碟機代號已被佔用：@@
@@TC~ERR_NOWIN=[錯誤] 該磁碟機找不到有效的 Windows 安裝目錄。@@
@@TC~ERR_DISM_READ=[錯誤] DISM 無法讀取此映像檔。@@
@@TC~ERR_WTG_BOOT=[安全攔截] WTG 模式必須明確指定 USB 開機磁碟機代號，不可使用 AUTO。@@
@@TC~ERR_RESERVE_USR=[錯誤] 不可使用 Windows 內建保留帳戶名稱。@@
@@TC~WARN_WIPE=[警告] DiskPart clean 將徹底清除所選磁碟的所有資料！@@
@@TC~WARN_NOT_OSDISK=[確認] 請核對上方磁碟分割不是您目前執行中的系統磁碟。@@
@@TC~DP1=檢視指定磁碟的磁碟分割 (list partition)@@
@@TC~DP2=一鍵分割整顆磁碟：UEFI / GPT 標準配置 (清除整碟！EFI+MSR+Win)@@
@@TC~DP3=一鍵分割整顆磁碟：Legacy BIOS / MBR 配置 (清除整碟！使用中主分割)@@
@@TC~DP4=快速格式化單一磁碟區為 NTFS (保留同磁碟其他磁碟分割)@@
@@TC~DP5=掛接既有隱藏 EFI 磁碟分割並指派磁碟機代號@@
@@TC~DP6=移除指定磁碟區的磁碟機代號 (隱藏 EFI 用)@@
@@TC~DP7=開啟原生 DiskPart 互動視窗@@
@@TC~TB1=設定安裝目標磁碟機@@
@@TC~TB2=設定 BCDBoot (開機磁碟機 / 韌體模式 / 保留原預設)@@
@@TC~TB3=切換 Compact OS 壓縮安裝 (/Compact)@@
@@TC~TB4=切換驗證映像完整性 (/Verify)@@
@@TC~TB5=切換安裝時禁止 BitLocker 自動裝置加密@@
@@TC~TB6=切換安裝時自動略過 OOBE 的 Microsoft 帳戶與 Wi-Fi@@
@@TC~TB7=切換主功能表底部指令區顯示@@
@@TC~TB8=切換唯讀 / 模擬模式 (僅產生與複製指令，不寫入磁碟)@@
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
@@TC~OB7=立即對離線 Windows 寫入 unattend.xml 與 BypassNRO@@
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
@@TC~DONE_INSTALL=全部安裝作業已完成！請重新啟動電腦並移除安裝媒體。@@
@@SC~APP_TITLE=DISM Windows 安装助手 v0.1@@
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
@@SC~M4=设置安装目标、启动引导与核心选项 (Compact / Verify / 只读模式)@@
@@SC~M5=驱动程序工具 (从联机 / 脱机系统 / ISO / WIM / ESD 导出并添加)@@
@@SC~M6=BCD 启动菜单管理工具 (添加新系统 / 设默认 / 重命名 / 删除)@@
@@SC~M7=BitLocker 控制与管理 (默认禁用自动加密 / 脱机策略 / manage-bde)@@
@@SC~M8=OOBE 无人参与 XML (默认跳过 Microsoft 帐户与 Wi-Fi，手动输入本地帐户)@@
@@SC~MO=系统优化与精简 (关闭广告与诊断数据 / 纯 DISM 删除预配应用)@@
@@SC~MW=Windows To Go (WTG) 便携式系统模式与 USB 磁盘分区@@
@@SC~MI=[可选备选] 从 ISO 提取映像文件 (Windows 原生装载 / 7-Zip)@@
@@SC~ML=切换界面语言 (英 / 繁 / 简)@@
@@SC~MC=复制完整步骤 9 命令@@
@@SC~M9=开始执行 DISM 安装 Windows@@
@@SC~M0=退出@@
@@SC~BACK=返回主菜单@@
@@SC~DOCK_HDR=底部命令区 - 最近 4 条@@
@@SC~DOCK_EMPTY=(尚未执行任何命令)@@
@@SC~DOCK_NEXT=预览 9@@
@@SC~PREV_HDR=命令预览@@
@@SC~COPY_PREV=复制预览命令@@
@@SC~RO_ALLOW_PATH=本地找不到此路径；只读模式下已放行供生成命令。@@
@@SC~RO_MANUAL_IDX=无管理员权限已跳过 DISM 查询；请手动输入版本索引 (例如 1 或 6)。@@
@@SC~RO_NOADMIN_LOCK=需要管理员权限才能关闭只读模式。@@
@@SC~RO_BLOCKED=只读模式下已禁用交互式写入工具。@@
@@SC~RO_NO_EXEC=只读模式下已禁用直接执行功能。@@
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
@@SC~ERR_ADMIN=[错误] 请对此文件右键“以管理员身份运行”！@@
@@SC~ERR_NOTFOUND=[错误] 找不到路径：@@
@@SC~ERR_NOIMG=[错误] 请先设置源映像文件。@@
@@SC~ERR_NOIDX=[错误] 请先选择系统版本索引。@@
@@SC~ERR_NOTGT=[错误] 请先设置安装目标驱动器。@@
@@SC~ERR_NUM=[错误] 必须输入纯数字。@@
@@SC~ERR_LTR=[错误] 无效的驱动器号 (必须为 A-Z)。@@
@@SC~ERR_GUID=[错误] 无效的 GUID 格式 (必须用花括号括起，例如 {current} 或 {xxxxxxxx-...})。@@
@@SC~ERR_XDRV=[错误] 不可使用 WinPE 内存驱动器 X:。@@
@@SC~ERR_SYSDRV=[安全拦截] 不可操作当前正在运行的系统驱动器。@@
@@SC~ERR_SAME_LTR=[错误] 启动驱动器号与系统驱动器号不可相同。@@
@@SC~ERR_SAME_UEFI=[安全拦截] UEFI / ALL / WTG 模式下启动与系统驱动器号不可相同 (请指定独立 FAT32 EFI 或改为 BIOS 模式)。@@
@@SC~ERR_USED=[错误] 该驱动器号已被占用：@@
@@SC~ERR_NOWIN=[错误] 该驱动器找不到有效的 Windows 安装目录。@@
@@SC~ERR_DISM_READ=[错误] DISM 无法读取此映像文件。@@
@@SC~ERR_WTG_BOOT=[安全拦截] WTG 模式必须明确指定 USB 启动驱动器号，不可使用 AUTO。@@
@@SC~ERR_RESERVE_USR=[错误] 不可使用 Windows 内置保留帐户名称。@@
@@SC~WARN_WIPE=[警告] DiskPart clean 将彻底清除所选磁盘的所有数据！@@
@@SC~WARN_NOT_OSDISK=[确认] 请核对上方分区不是您当前运行的系统磁盘。@@
@@SC~DP1=查看指定磁盘的分区 (list partition)@@
@@SC~DP2=一键分区整块磁盘：UEFI / GPT 标准配置 (清除整盘！EFI+MSR+Win)@@
@@SC~DP3=一键分区整块磁盘：Legacy BIOS / MBR 配置 (清除整盘！活动主分区)@@
@@SC~DP4=快速格式化单个卷为 NTFS (保留同磁盘其他分区)@@
@@SC~DP5=装载现有隐藏 EFI 分区并分配驱动器号@@
@@SC~DP6=删除指定卷的驱动器号 (隐藏 EFI 用)@@
@@SC~DP7=打开原生 DiskPart 交互窗口@@
@@SC~TB1=设置安装目标驱动器@@
@@SC~TB2=设置 BCDBoot (启动驱动器 / 固件模式 / 保留原默认)@@
@@SC~TB3=切换 Compact OS 压缩安装 (/Compact)@@
@@SC~TB4=切换验证映像完整性 (/Verify)@@
@@SC~TB5=切换安装时禁用 BitLocker 自动设备加密@@
@@SC~TB6=切换安装时自动跳过 OOBE 的 Microsoft 帐户与 Wi-Fi@@
@@SC~TB7=切换主菜单底部命令区显示@@
@@SC~TB8=切换只读 / 模拟模式 (仅生成与复制命令，不写入磁盘)@@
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
@@SC~OB7=立即向脱机 Windows 写入 unattend.xml 与 BypassNRO@@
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
@@SC~DONE_INSTALL=全部安装作业已完成！请重启计算机并移除安装介质。@@
