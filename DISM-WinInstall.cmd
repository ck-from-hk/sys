@echo off
setlocal EnableExtensions EnableDelayedExpansion

:: ============================================================================
:: DISM Windows Installer v0.1
:: Project URL: www.github.com/ck-from-hk/sys
:: Pure ASCII Batch Core + Tail UTF-8 Language Pack [EN / TC / SC]
:: ============================================================================
set "APP_VER=0.1"
set "APP_URL=www.github.com/ck-from-hk/sys"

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

set "IS_WINPE=0"
reg query "HKLM\SYSTEM\CurrentControlSet\Control\MiniNT" >nul 2>&1
if not errorlevel 1 set "IS_WINPE=1"

if "%IS_WINPE%"=="0" (
    fltmc >nul 2>&1
    if errorlevel 1 (
        echo ========================================================================
        echo  !L_ERR_ADMIN!
        echo ========================================================================
        pause
        exit /b 1
    )
)

if not defined TEMP set "TEMP=%SystemRoot%\Temp"
if not exist "%TEMP%" mkdir "%TEMP%" >nul 2>&1
set "DP_SCRIPT=%TEMP%\dism_dp_tmp.txt"
set "APPX_TMP=%TEMP%\dism_appx_tmp.txt"

:: Determine writable install log path [script folder preferred, else TEMP]
set "LOG_FILE=%TEMP%\DismWinInstaller.log"
(echo. > "%~dp0._dism_wtest.tmp") 2>nul && (
    del /f /q "%~dp0._dism_wtest.tmp" >nul 2>&1
    set "LOG_FILE=%~dp0DismWinInstaller.log"
)

set "HAS_BDE=0"
if exist "%SystemRoot%\System32\manage-bde.exe" set "HAS_BDE=1"
set "HAS_FSUTIL=0"
if exist "%SystemRoot%\System32\fsutil.exe" set "HAS_FSUTIL=1"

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
set "DRV_DIR="
set "DRV_UNSIGNED=N"
set "SEVENZ="
set "BCD_STORE="
set "MOUNTED_ISO="
set "LOCKED_HIVES="

set "BLOAT_LIST=Clipchamp.Clipchamp Microsoft.BingNews Microsoft.BingWeather Microsoft.BingSearch Microsoft.GamingApp Microsoft.GetHelp Microsoft.Getstarted Microsoft.MicrosoftOfficeHub Microsoft.MicrosoftSolitaireCollection Microsoft.People Microsoft.PowerAutomateDesktop Microsoft.Todos Microsoft.WindowsFeedbackHub Microsoft.WindowsMaps Microsoft.XboxApp Microsoft.XboxGamingOverlay Microsoft.XboxIdentityProvider Microsoft.XboxSpeechToTextOverlay Microsoft.Xbox.TCUI Microsoft.YourPhone Microsoft.ZuneMusic Microsoft.ZuneVideo Microsoft.549981C3F5F10 MicrosoftCorporationII.QuickAssist MicrosoftTeams MSTeams Microsoft.Copilot Microsoft.OutlookForWindows Microsoft.WindowsCommunicationsApps Microsoft.SkypeApp Microsoft.MixedReality.Portal Microsoft.3DViewer Microsoft.Microsoft3DViewer Microsoft.Wallet"

call :AUTO_DETECT_IMG
call :FIND_7Z

:: ============================================================================
:: MAIN MENU
:: ============================================================================
:MAIN_MENU
cls
echo ============================================================================
if "%IS_WINPE%"=="1" (
    echo   !L_APP_TITLE!  [!L_MODE_PE! ^| !CUR_LANG!]
) else (
    echo   !L_APP_TITLE!  [!L_MODE_WIN! ^| !CUR_LANG!]
)
echo   !APP_URL!
echo ============================================================================
echo   !L_CUR_CFG!
if defined IMG_PATH (
    if defined IMG_SRC_NOTE (
        echo     1. !L_S_IMG! : !IMG_PATH! [!IMG_SRC_NOTE!]
    ) else (
        echo     1. !L_S_IMG! : !IMG_PATH!
    )
    if !AUTO_CNT! GTR 1 (
        echo                   [!L_FOUND_MULTI! !AUTO_CNT! - !AUTO_DRVS!]
    )
) else (
    echo     1. !L_S_IMG! : [!L_NOT_SET!]
)
echo     2. !L_S_IDX! : Index !WIM_INDEX!  ^|  !L_S_TGT! : !TARGET_DRV!
if "!DO_BCD!"=="Y" (
    echo     3. !L_S_BCD! : ON [Boot: !BOOT_DRV! / FW: !FW_MODE! / KeepDef: !KEEP_DEF!]
) else (
    echo     3. !L_S_BCD! : OFF
)
if "!NO_BITLOCKER!"=="Y" (set "BL_TAG=OFF") else (set "BL_TAG=OS")
echo     4. !L_S_OPT! : Compact [!USE_COMPACT!] ^| Verify [!USE_VERIFY!] ^| AutoBL [!BL_TAG!] ^| OOBE [!SKIP_OOBE!/!OOBE_MODE!]
echo     5. !L_S_TWK! : NoAds/Tel [!NO_ADS!] ^| DebloatAppx [!DEBLOAT_APPX!] ^| WTG [!WTG_MODE! / SAN:!WTG_SAN_SHIELD!]
if defined DRV_DIR (
    echo     6. !L_S_DRV! : !DRV_DIR! [ForceUnsigned: !DRV_UNSIGNED!]
) else (
    echo     6. !L_S_DRV! : [None]
)
if defined MOUNTED_ISO echo     [ISO Mounted] : !MOUNTED_ISO!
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
echo   [L] !L_ML! [!CUR_LANG!]
echo   --------------------------------------------------------------------------
echo   [9] !L_M9!
echo   [0] !L_M0!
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
if "!MENU_SEL!"=="9" goto :OPT_RUN_INSTALL
if "!MENU_SEL!"=="0" goto :OPT_EXIT
goto :MAIN_MENU

:OPT_EXIT
if defined MOUNTED_ISO (
    echo.
    echo [INFO] Mounted ISO is still attached: "!MOUNTED_ISO!"
    set "EX_DM="
    set /p "EX_DM=Dismount this ISO before exiting? [Y/N]: "
    call :CLEAN_INPUT EX_DM
    if /i "!EX_DM!"=="Y" call :DISMOUNT_ISO "!MOUNTED_ISO!"
)
exit /b 0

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
        echo !L_ERR_NOTFOUND! "!IN_IMG!"
        pause
        goto :OPT_SELECT_IMG
    )
    set "IMG_PATH=!IN_IMG!"
    set "IMG_SRC_NOTE=Manual"
    set "AUTO_CNT=0"
    set "AUTO_DRVS="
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
dism /Get-WimInfo /WimFile:"!IMG_PATH!"
if errorlevel 1 (
    echo.
    echo !L_ERR_DISM_READ!
    pause
    goto :MAIN_MENU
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
    start "DiskPart" cmd /k diskpart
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
call :RUN_DP PARTS !DP_D!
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
call :IS_LETTER_USED !EFI_LTR! _USED_E
if "!_USED_E!"=="1" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_DISKPART_MENU)
call :IS_LETTER_USED !WIN_LTR! _USED_W
if "!_USED_W!"=="1" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_DISKPART_MENU)

echo.
echo Disk !DP_D!: clean ^> GPT ^> EFI 260MB FAT32 [!EFI_LTR!:] + MSR 16MB + Win NTFS [!WIN_LTR!:]
echo.
set "DP_CONF="
set /p "DP_CONF=Type CLEAN!DP_D! to confirm: "
call :CLEAN_INPUT DP_CONF
if /i not "!DP_CONF!"=="CLEAN!DP_D!" goto :OPT_DISKPART_MENU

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

echo.
diskpart /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1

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

set "WIN_LTR=W"
set "IN_WL="
set /p "IN_WL=!L_P_WINLTR! [W]: "
call :CLEAN_INPUT IN_WL
if defined IN_WL set "WIN_LTR=!IN_WL!"
call :NORM_LETTER WIN_LTR
if not defined WIN_LTR (echo !L_ERR_LTR! & pause & goto :OPT_DISKPART_MENU)
if "%IS_WINPE%"=="1" if /i "!WIN_LTR!"=="X" (echo !L_ERR_XDRV! & pause & goto :OPT_DISKPART_MENU)
call :IS_LETTER_USED !WIN_LTR! _USED_W
if "!_USED_W!"=="1" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_DISKPART_MENU)

echo.
set "DP_CONF="
set /p "DP_CONF=Type CLEAN!DP_D! to confirm MBR wipe: "
call :CLEAN_INPUT DP_CONF
if /i not "!DP_CONF!"=="CLEAN!DP_D!" goto :OPT_DISKPART_MENU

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

echo.
diskpart /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1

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

:: Inspect list volume entry to detect FAT32 / EFI / System volumes
(echo list volume & echo exit) > "%DP_SCRIPT%"
set "_VOL_LINE="
for /f "tokens=1,2,*" %%A in ('diskpart /s "%DP_SCRIPT%" 2^>nul') do (
    if "%%B"=="!DP_V!" if not "%%C"=="" set "_VOL_LINE=%%A %%B %%C"
)
del /f /q "%DP_SCRIPT%" >nul 2>&1

set "_IS_EFI_RISK=0"
if defined _VOL_LINE (
    echo !_VOL_LINE! | findstr /i "FAT32" >nul
    if not errorlevel 1 (
        echo !_VOL_LINE! | findstr /i "MB System EFI ESP" >nul
        if not errorlevel 1 set "_IS_EFI_RISK=1"
    )
    echo !_VOL_LINE! | findstr /i "EFI ESP" >nul
    if not errorlevel 1 set "_IS_EFI_RISK=1"
)

echo.
call :RUN_DP VDETAIL !DP_V!
echo ----------------------------------------------------------------------------
if defined IMG_PATH echo [CHECK] Image Drive: !IMG_PATH:~0,2!
if "%IS_WINPE%"=="0" echo [CHECK] Active OS: %SystemDrive%
echo.

if "!_IS_EFI_RISK!"=="1" (
    color 0C
    echo ============================================================================
    echo  [DANGER] Volume !DP_V! appears to be a FAT32 / EFI System Partition!
    echo           Line: !_VOL_LINE!
    echo           Formatting an EFI partition as NTFS WILL BREAK UEFI BOOT!
    echo ============================================================================
    set "DP_CONF="
    set /p "DP_CONF=Type FORCEFORMAT!DP_V! to override and format as NTFS: "
    color
    call :CLEAN_INPUT DP_CONF
    if /i not "!DP_CONF!"=="FORCEFORMAT!DP_V!" goto :OPT_DISKPART_MENU
) else (
    set "DP_CONF="
    set /p "DP_CONF=Type FORMAT!DP_V! to confirm: "
    call :CLEAN_INPUT DP_CONF
    if /i not "!DP_CONF!"=="FORMAT!DP_V!" goto :OPT_DISKPART_MENU
)

(
    echo select volume !DP_V!
    echo format quick fs=ntfs label="Windows"
    echo exit
) > "%DP_SCRIPT%"
diskpart /s "%DP_SCRIPT%"
del /f /q "%DP_SCRIPT%" >nul 2>&1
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

echo ----------------------------------------------------------------------------
call :RUN_DP PARTS_ONLY !DP_D!
echo ----------------------------------------------------------------------------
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
call :IS_LETTER_USED !EFI_LTR! _USED_E
if "!_USED_E!"=="1" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_DISKPART_MENU)

(
    echo select disk !DP_D!
    echo select partition !DP_P!
    echo assign letter=!EFI_LTR!
    echo exit
) > "%DP_SCRIPT%"
diskpart /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1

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
) > "%DP_SCRIPT%"
diskpart /s "%DP_SCRIPT%"
del /f /q "%DP_SCRIPT%" >nul 2>&1
if /i "!BOOT_DRV!"=="!RM_LTR!:" set "BOOT_DRV=AUTO"
if defined BCD_STORE if /i "!BCD_STORE:~0,2!"=="!RM_LTR!:" set "BCD_STORE="
pause
goto :OPT_DISKPART_MENU

:: ============================================================================
:: [4] Target Drive, Bootloader and Install Options
:: ============================================================================
:OPT_TARGET_BOOT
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
echo   [0] !L_BACK!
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
if not exist "!IN_TGT!\" (echo !L_ERR_NOTFOUND! !IN_TGT!\ & pause & goto :OPT_TARGET_BOOT)
if "%IS_WINPE%"=="1" if /i "!IN_TGT!"=="X:" (echo !L_ERR_XDRV! & pause & goto :OPT_TARGET_BOOT)
if "%IS_WINPE%"=="0" if /i "!IN_TGT!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :OPT_TARGET_BOOT)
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
        if not exist "!IN_BOOT!\" (echo !L_ERR_NOTFOUND! !IN_BOOT!\ & pause & goto :OPT_TARGET_BOOT)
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
:: [5] DISM Driver Export and Inject Tools
:: ============================================================================
:OPT_DRIVER_MENU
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
echo   [0] !L_BACK!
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
if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
if not exist "!DRV_OUT!\" (echo [ERROR] mkdir failed & pause & goto :OPT_DRIVER_MENU)

dism /Online /Export-Driver /Destination:"!DRV_OUT!"
if not errorlevel 1 (
    echo [OK] !DRV_OUT!
    call :PROMPT_USE_DRV_DIR "!DRV_OUT!"
) else (
    echo [ERROR] DISM failed.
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
if not exist "!SRC_OS!\Windows\System32" (echo !L_ERR_NOWIN! & pause & goto :OPT_DRIVER_MENU)

call :PICK_SAFE_DRV_OUT "!SRC_OS!" DEF_DRV_OUT
set "DRV_OUT="
set /p "DRV_OUT=!L_P_OUT_DIR! [!DEF_DRV_OUT!]: "
call :CLEAN_INPUT DRV_OUT
if not defined DRV_OUT set "DRV_OUT=!DEF_DRV_OUT!"
if "!DRV_OUT:~-1!"=="\" set "DRV_OUT=!DRV_OUT:~0,-1!"
if /i "!DRV_OUT:~0,2!"=="!SRC_OS!" (
    echo [WARNING] Output folder "!DRV_OUT!" is on the SAME source Windows drive !SRC_OS!.
    echo           If you format or wipe !SRC_OS! later, these exported drivers will be lost!
)
if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
if not exist "!DRV_OUT!\" (echo [ERROR] mkdir failed & pause & goto :OPT_DRIVER_MENU)

set "_IS_LIVE=0"
if "%IS_WINPE%"=="0" if /i "!SRC_OS!"=="%SystemDrive%" set "_IS_LIVE=1"
if "!_IS_LIVE!"=="1" (
    dism /Online /Export-Driver /Destination:"!DRV_OUT!"
    set "EXP_RC=!ERRORLEVEL!"
) else (
    dism /Image:!SRC_OS!\ /Export-Driver /Destination:"!DRV_OUT!"
    set "EXP_RC=!ERRORLEVEL!"
)
if "!EXP_RC!"=="0" (
    echo [OK] !DRV_OUT!
    call :PROMPT_USE_DRV_DIR "!DRV_OUT!"
) else (
    echo [ERROR] Code !EXP_RC!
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
if not exist "!DRV_SRC_IN!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)

set "DRV_EXT="
for %%F in ("!DRV_SRC_IN!") do set "DRV_EXT=%%~xF"
set "DRV_IMG=!DRV_SRC_IN!"
set "CLEAN_ISO_DIR="
set "_DRV_ISO_MNT="
set "TMP_WIM="
set "_DRV_PAUSE=0"

if /i "!DRV_EXT!"==".iso" (
    call :FIND_7Z
    if "%IS_WINPE%"=="0" (
        set "ISO_MNT="
        call :MOUNT_ISO_WIN "!DRV_SRC_IN!" ISO_MNT
        if not defined ISO_MNT (set "_DRV_PAUSE=1" & goto :DRV_IMG_CLEANUP)
        if /i not "!DRV_SRC_IN!"=="!MOUNTED_ISO!" set "_DRV_ISO_MNT=!DRV_SRC_IN!"
        call :PICK_IMG_IN_FOLDER "!ISO_MNT!\sources" DRV_IMG
        if not defined DRV_IMG (echo !L_ERR_NOTFOUND! & set "_DRV_PAUSE=1" & goto :DRV_IMG_CLEANUP)
    ) else (
        if not defined SEVENZ (
            set "IN_7Z="
            set /p "IN_7Z=7z.exe path: "
            call :CLEAN_INPUT IN_7Z
            if not defined IN_7Z goto :OPT_DRIVER_MENU
            if not exist "!IN_7Z!" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)
            set "SEVENZ=!IN_7Z!"
        )
        echo   [1] sources\install.*   [2] sources\boot.wim
        set "ISO_T="
        set /p "ISO_T=Select [1/2, default 1]: "
        call :CLEAN_INPUT ISO_T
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
            "!SEVENZ!" e "!DRV_SRC_IN!" sources\boot.wim -o"!CLEAN_ISO_DIR!" -y
        ) else (
            "!SEVENZ!" e "!DRV_SRC_IN!" sources\install*.wim sources\install*.esd sources\install*.swm -o"!CLEAN_ISO_DIR!" -y
        )
        if errorlevel 1 (set "_DRV_PAUSE=1" & goto :DRV_IMG_CLEANUP)
        call :PICK_IMG_IN_FOLDER "!CLEAN_ISO_DIR!" DRV_IMG
        if not defined DRV_IMG (set "_DRV_PAUSE=1" & goto :DRV_IMG_CLEANUP)
    )
)

for %%F in ("!DRV_IMG!") do set "DRV_IMG_EXT=%%~xF"
if /i not "!DRV_IMG_EXT!"==".wim" if /i not "!DRV_IMG_EXT!"==".esd" if /i not "!DRV_IMG_EXT!"==".swm" (
    echo [ERROR] Use .iso, .wim, .esd or .swm
    set "_DRV_PAUSE=1"
    goto :DRV_IMG_CLEANUP
)

dism /Get-WimInfo /WimFile:"!DRV_IMG!"
if errorlevel 1 (set "_DRV_PAUSE=1" & goto :DRV_IMG_CLEANUP)
set "DRV_IDX="
set /p "DRV_IDX=!L_P_INDEX! "
call :CLEAN_INPUT DRV_IDX
if not defined DRV_IDX goto :DRV_IMG_CLEANUP
call :IS_NUM DRV_IDX _DI_OK
if "!_DI_OK!"=="0" (echo !L_ERR_NUM! & set "_DRV_PAUSE=1" & goto :DRV_IMG_CLEANUP)

call :RUN_DP VOL
set "WORK_DRV="
set /p "WORK_DRV=Temp NTFS drive for DISM Mount [NOT FAT32/X:, e.g. D]: "
call :CLEAN_INPUT WORK_DRV
call :NORM_DRIVE WORK_DRV
if not defined WORK_DRV goto :DRV_IMG_CLEANUP
if not exist "!WORK_DRV!\" (echo !L_ERR_NOTFOUND! !WORK_DRV!\ & set "_DRV_PAUSE=1" & goto :DRV_IMG_CLEANUP)
if "%IS_WINPE%"=="1" if /i "!WORK_DRV!"=="X:" (echo !L_ERR_XDRV! & set "_DRV_PAUSE=1" & goto :DRV_IMG_CLEANUP)

if "%HAS_FSUTIL%"=="1" (
    fsutil fsinfo volumeinfo "!WORK_DRV!\" 2>nul | findstr /i "NTFS" >nul
    if errorlevel 1 (
        echo [WARNING] !WORK_DRV! does not appear to be NTFS. DISM /Mount-Wim requires NTFS.
        set "FORCE_NTFS="
        set /p "FORCE_NTFS=Continue anyway? [Y/N]: "
        call :CLEAN_INPUT FORCE_NTFS
        if /i not "!FORCE_NTFS!"=="Y" goto :DRV_IMG_CLEANUP
    )
)

set "DEF_DRV_OUT=!WORK_DRV!\ExportedDrivers"
set "DRV_OUT="
set /p "DRV_OUT=!L_P_OUT_DIR! [!DEF_DRV_OUT!]: "
call :CLEAN_INPUT DRV_OUT
if not defined DRV_OUT set "DRV_OUT=!DEF_DRV_OUT!"
if "!DRV_OUT:~-1!"=="\" set "DRV_OUT=!DRV_OUT:~0,-1!"
if not exist "!DRV_OUT!\" mkdir "!DRV_OUT!" >nul 2>&1
if not exist "!DRV_OUT!\" (echo [ERROR] Cannot create output folder & set "_DRV_PAUSE=1" & goto :DRV_IMG_CLEANUP)

set "WORK_DIR=!WORK_DRV!\DismDrvWork"
set "MNT_DIR=!WORK_DIR!\Mount"
set "MNT_WIM=!DRV_IMG!"
set "MNT_IDX=!DRV_IDX!"
if not exist "!WORK_DIR!\" mkdir "!WORK_DIR!" >nul 2>&1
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
dism /Export-Image /SourceImageFile:"!DRV_IMG!" !DRV_SWM! /SourceIndex:!DRV_IDX! /DestinationImageFile:"!TMP_WIM!" /Compress:fast
if errorlevel 1 (set "_DRV_PAUSE=1" & goto :DRV_IMG_CLEANUP)
set "MNT_WIM=!TMP_WIM!"
set "MNT_IDX=1"

:DRV_DO_MOUNT
dism /Mount-Wim /WimFile:"!MNT_WIM!" /Index:!MNT_IDX! /MountDir:"!MNT_DIR!" /ReadOnly
if errorlevel 1 (
    echo [ERROR] DISM /Mount-Wim failed. Ensure !WORK_DRV! is NTFS with sufficient free space.
    set "_DRV_PAUSE=1"
    goto :DRV_IMG_CLEANUP
)
dism /Image:"!MNT_DIR!" /Export-Driver /Destination:"!DRV_OUT!"
set "EXP_RC=!ERRORLEVEL!"
dism /Unmount-Wim /MountDir:"!MNT_DIR!" /Discard
if errorlevel 1 (
    echo [WARNING] DISM /Unmount-Wim failed! Close any window open inside "!MNT_DIR!" and run:
    echo           dism /Unmount-Wim /MountDir:"!MNT_DIR!" /Discard
    echo           dism /Cleanup-Mountpoints
) else (
    rd /s /q "!MNT_DIR!" >nul 2>&1
    if defined TMP_WIM if exist "!TMP_WIM!" del /f /q "!TMP_WIM!" >nul 2>&1
    set "TMP_WIM="
    rd "!WORK_DIR!" >nul 2>&1
)
if defined CLEAN_ISO_DIR if exist "!CLEAN_ISO_DIR!\" (rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1 & set "CLEAN_ISO_DIR=")
if defined _DRV_ISO_MNT (call :DISMOUNT_ISO "!_DRV_ISO_MNT!" & set "_DRV_ISO_MNT=")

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

:DRV_IMG_CLEANUP
if defined TMP_WIM if exist "!TMP_WIM!" del /f /q "!TMP_WIM!" >nul 2>&1
if defined CLEAN_ISO_DIR if exist "!CLEAN_ISO_DIR!\" rd /s /q "!CLEAN_ISO_DIR!" >nul 2>&1
if defined _DRV_ISO_MNT call :DISMOUNT_ISO "!_DRV_ISO_MNT!"
if "!_DRV_PAUSE!"=="1" pause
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
if "%IS_WINPE%"=="0" if /i "!INJ_TGT!"=="%SystemDrive%" (echo [INFO] Offline Windows only. & pause & goto :OPT_DRIVER_MENU)
if not exist "!INJ_TGT!\Windows\System32" (echo !L_ERR_NOWIN! & pause & goto :OPT_DRIVER_MENU)

set "INJ_SRC=!DRV_DIR!"
set "IN_ISRC="
set /p "IN_ISRC=!L_P_PATH! [!INJ_SRC!]: "
call :CLEAN_INPUT IN_ISRC
if defined IN_ISRC set "INJ_SRC=!IN_ISRC!"
if not defined INJ_SRC goto :OPT_DRIVER_MENU
if "!INJ_SRC:~-1!"=="\" set "INJ_SRC=!INJ_SRC:~0,-1!"
if not exist "!INJ_SRC!\" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)

set "UNS_OPT="
if "!DRV_UNSIGNED!"=="Y" set "UNS_OPT=/ForceUnsigned"
dism /Image:!INJ_TGT!\ /Add-Driver /Driver:"!INJ_SRC!" /Recurse !UNS_OPT!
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

set "_IS_LIVE=0"
if "%IS_WINPE%"=="0" if /i "!LST_DRV!"=="%SystemDrive%" set "_IS_LIVE=1"
if "!_IS_LIVE!"=="1" (
    dism /Online /Get-Drivers /Format:Table
) else (
    dism /Image:!LST_DRV!\ /Get-Drivers /Format:Table
)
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
if not exist "!IN_AD!\" (echo !L_ERR_NOTFOUND! & pause & goto :OPT_DRIVER_MENU)
set "DRV_DIR=!IN_AD!"
goto :OPT_DRIVER_MENU

:: ============================================================================
:: [6] BCD Boot Menu Manager
:: ============================================================================
:OPT_BCD_MENU
call :AUTO_DETECT_BCD_STORE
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
echo   [0] !L_BACK!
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
set "HAS_WIN=0"
if exist "!ADD_WIN!\Windows\System32\winload.efi" set "HAS_WIN=1"
if exist "!ADD_WIN!\Windows\System32\winload.exe" set "HAS_WIN=1"
if "!HAS_WIN!"=="0" (echo !L_ERR_NOWIN! & pause & goto :OPT_BCD_MENU)

set "ADD_BOOT=!BOOT_DRV!"
set "IN_ADD_BOOT="
set /p "IN_ADD_BOOT=Boot/EFI Drive [e.g. S or AUTO, current !ADD_BOOT!]: "
call :CLEAN_INPUT IN_ADD_BOOT
if defined IN_ADD_BOOT (
    if /i "!IN_ADD_BOOT!"=="AUTO" (set "ADD_BOOT=AUTO") else (
        call :NORM_DRIVE IN_ADD_BOOT
        if not defined IN_ADD_BOOT (echo !L_ERR_LTR! & pause & goto :OPT_BCD_MENU)
        set "ADD_BOOT=!IN_ADD_BOOT!"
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
)
set "ADD_KD=N"
set "IN_AKD="
set /p "IN_AKD=Keep Default /d [Y/N, default N]: "
call :CLEAN_INPUT IN_AKD
if /i "!IN_AKD!"=="Y" set "ADD_KD=Y"

set "BCD_RUN=bcdboot !ADD_WIN!\Windows"
if /i not "!ADD_BOOT!"=="AUTO" set "BCD_RUN=!BCD_RUN! /s !ADD_BOOT! /f !ADD_FW!"
if /i "!ADD_KD!"=="Y" set "BCD_RUN=!BCD_RUN! /d"
echo !BCD_RUN!
!BCD_RUN!
if not errorlevel 1 (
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
bcdedit !BCD_OPT! /enum {bootmgr}
echo.
bcdedit !BCD_OPT! /enum osloader
pause
goto :OPT_BCD_MENU

:BCD_DEFAULT_TIME
cls
call :BUILD_BCD_OPT
bcdedit !BCD_OPT! /enum osloader
echo ----------------------------------------------------------------------------
set "IN_GUID="
set /p "IN_GUID=Default GUID [with braces, empty skips]: "
call :CLEAN_INPUT IN_GUID
if defined IN_GUID (
    call :IS_BCD_ID IN_GUID _GID_OK
    if "!_GID_OK!"=="1" (
        bcdedit !BCD_OPT! /default !IN_GUID!
    ) else (
        echo [ERROR] Invalid BCD identifier format [must be {GUID} or {current}/{default}].
    )
)
set "IN_SEC="
set /p "IN_SEC=Timeout seconds [empty skips]: "
call :CLEAN_INPUT IN_SEC
if defined IN_SEC (
    call :IS_NUM IN_SEC _SEC_OK
    if "!_SEC_OK!"=="1" (
        bcdedit !BCD_OPT! /timeout !IN_SEC!
    ) else (
        echo !L_ERR_NUM!
    )
)
pause
goto :OPT_BCD_MENU

:BCD_RENAME
cls
call :BUILD_BCD_OPT
bcdedit !BCD_OPT! /enum osloader
echo ----------------------------------------------------------------------------
set "IN_GUID="
set /p "IN_GUID=GUID [with braces]: "
call :CLEAN_INPUT IN_GUID
if not defined IN_GUID goto :OPT_BCD_MENU
call :IS_BCD_ID IN_GUID _GID_OK
if "!_GID_OK!"=="0" (
    echo [ERROR] Invalid BCD identifier format [must be {GUID} or {current}/{default}].
    pause
    goto :OPT_BCD_MENU
)
set "IN_DESC="
set /p "IN_DESC=New display name: "
call :CLEAN_INPUT IN_DESC
if not defined IN_DESC goto :OPT_BCD_MENU
bcdedit !BCD_OPT! /set !IN_GUID! description "!IN_DESC!"
pause
goto :OPT_BCD_MENU

:BCD_DELETE
cls
call :BUILD_BCD_OPT
bcdedit !BCD_OPT! /enum osloader
echo ----------------------------------------------------------------------------
set "IN_GUID="
set /p "IN_GUID=GUID to delete: "
call :CLEAN_INPUT IN_GUID
if not defined IN_GUID goto :OPT_BCD_MENU
call :IS_BCD_ID IN_GUID _GID_OK
if "!_GID_OK!"=="0" (
    echo [ERROR] Invalid BCD identifier format [must be {GUID}].
    pause
    goto :OPT_BCD_MENU
)
set "DEL_CONF="
set /p "DEL_CONF=Type DELETE to confirm: "
call :CLEAN_INPUT DEL_CONF
if /i "!DEL_CONF!"=="DELETE" bcdedit !BCD_OPT! /delete !IN_GUID!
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
:: [7] BitLocker Control and Management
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
manage-bde -status
pause
goto :OPT_BITLOCKER_MENU

:BL_UNLOCK
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
manage-bde -status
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
    if defined UL_KEY manage-bde -unlock !UL_DRV! -RecoveryPassword !UL_KEY!
) else if "!UL_MODE!"=="2" (
    manage-bde -unlock !UL_DRV! -Password
)
pause
goto :OPT_BITLOCKER_MENU

:BL_TURN_OFF
cls
if "%HAS_BDE%"=="0" (echo [INFO] manage-bde.exe not available. & pause & goto :OPT_BITLOCKER_MENU)
manage-bde -status
set "OFF_DRV="
set /p "OFF_DRV=!L_P_DRV! "
call :CLEAN_INPUT OFF_DRV
if not defined OFF_DRV goto :OPT_BITLOCKER_MENU
call :NORM_DRIVE OFF_DRV
if defined OFF_DRV manage-bde -off !OFF_DRV!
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
if "!SR_ACT!"=="1" manage-bde -protectors -disable !SR_DRV!
if "!SR_ACT!"=="2" manage-bde -protectors -enable !SR_DRV!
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
set "ON_CONF="
set /p "ON_CONF=Type YES to encrypt !ON_DRV!: "
call :CLEAN_INPUT ON_CONF
if /i "!ON_CONF!"=="YES" manage-bde -on !ON_DRV! -UsedSpaceOnly -RecoveryPassword
pause
goto :OPT_BITLOCKER_MENU

:: ============================================================================
:: [8] OOBE Unattend XML Control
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
if "!OOBE_SEL!"=="0" goto :MAIN_MENU
goto :OPT_OOBE_MENU

:OOBE_SET_USER
set "IN_OU="
set /p "IN_OU=Username [A-Z 0-9 _ -, avoid Administrator/Guest, Enter=!OOBE_USER!]: "
call :CLEAN_INPUT IN_OU
if defined IN_OU (
    call :IS_SAFE_USER IN_OU _OU_OK
    if "!_OU_OK!"=="1" (
        set "_RESV=0"
        if /i "!IN_OU!"=="Administrator" set "_RESV=1"
        if /i "!IN_OU!"=="Guest" set "_RESV=1"
        if /i "!IN_OU!"=="DefaultAccount" set "_RESV=1"
        if /i "!IN_OU!"=="WDAGUtilityAccount" set "_RESV=1"
        if "!_RESV!"=="1" (
            echo [ERROR] !IN_OU! is a Windows reserved built-in account name.
            pause
            goto :OPT_OOBE_MENU
        )
        set "OOBE_USER=!IN_OU!"
    ) else (
        echo [ERROR] Invalid chars [A-Z, 0-9, _, -, max 20 chars].
        pause
        goto :OPT_OOBE_MENU
    )
)
set "IN_OP="
set /p "IN_OP=Password [CLEAR for blank, Enter keeps]: "
call :CLEAN_INPUT IN_OP
if /i "!IN_OP!"=="CLEAR" (set "OOBE_PASS=") else if defined IN_OP (
    call :IS_SAFE_PASS IN_OP _OP_OK
    if "!_OP_OK!"=="1" (set "OOBE_PASS=!IN_OP!") else (echo [ERROR] Invalid chars & pause)
)
set "OOBE_MODE=USER"
goto :OPT_OOBE_MENU

:OOBE_SET_COMP
set "IN_CN="
set /p "IN_CN=Computer Name [1-15 chars, CLEAR resets]: "
call :CLEAN_INPUT IN_CN
if not defined IN_CN goto :OPT_OOBE_MENU
if /i "!IN_CN!"=="CLEAR" (set "OOBE_COMPNAME=" & goto :OPT_OOBE_MENU)
call :IS_SAFE_COMP IN_CN _CN_OK
if "!_CN_OK!"=="1" (set "OOBE_COMPNAME=!IN_CN!") else (echo [ERROR] Invalid NetBIOS name & pause)
goto :OPT_OOBE_MENU

:OOBE_SET_SCRIPT
set "IN_FL="
set /p "IN_FL=FirstLogon .cmd/.bat path [CLEAR resets]: "
call :CLEAN_INPUT IN_FL
if not defined IN_FL goto :OPT_OOBE_MENU
if /i "!IN_FL!"=="CLEAR" (set "OOBE_FIRSTLOGON=" & goto :OPT_OOBE_MENU)
if exist "!IN_FL!" (set "OOBE_FIRSTLOGON=!IN_FL!") else (echo !L_ERR_NOTFOUND! & pause)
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
set "_RM_ANY=0"
if exist "!OR_DRV!\Windows\Panther\unattend.xml" (
    del /f /q "!OR_DRV!\Windows\Panther\unattend.xml"
    echo [OK] Removed unattend.xml
    set "_RM_ANY=1"
)
if exist "!OR_DRV!\Windows\Panther\autounattend.xml" (
    del /f /q "!OR_DRV!\Windows\Panther\autounattend.xml"
    echo [OK] Removed autounattend.xml
    set "_RM_ANY=1"
)
if "!_RM_ANY!"=="0" echo [INFO] No unattend.xml found under !OR_DRV!\Windows\Panther\.
pause
goto :OPT_OOBE_MENU

:: ============================================================================
:: [O] Optimize and Debloat [Dism++ Style: Ads/Telemetry + Provisioned Appx]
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
echo.
set "_D_TGT=/Image:!AP_DRV!\"
if "%IS_WINPE%"=="0" if /i "!AP_DRV!"=="%SystemDrive%" set "_D_TGT=/Online"
dism /English !_D_TGT! /Get-ProvisionedAppxPackages > "%APPX_TMP%" 2>&1
if errorlevel 1 (
    echo [ERROR] DISM /Get-ProvisionedAppxPackages failed [Code: !ERRORLEVEL!].
    echo         Older WinPE may not support servicing newer Windows 11 images.
) else (
    findstr /i /b "PackageName" "%APPX_TMP%"
)
del /f /q "%APPX_TMP%" >nul 2>&1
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

set "AP_KW="
set /p "AP_KW=Enter keyword to match [e.g. Xbox, Bing, Clipchamp]: "
call :CLEAN_INPUT AP_KW
if not defined AP_KW goto :OPT_OPTIMIZE_MENU

set "_D_TGT=/Image:!AP_DRV!\"
if "%IS_WINPE%"=="0" if /i "!AP_DRV!"=="%SystemDrive%" set "_D_TGT=/Online"

dism /English !_D_TGT! /Get-ProvisionedAppxPackages > "%APPX_TMP%" 2>&1
if errorlevel 1 (
    echo [ERROR] DISM /Get-ProvisionedAppxPackages failed [Code: !ERRORLEVEL!].
    echo         Older WinPE may not support servicing newer Windows 11 images.
    del /f /q "%APPX_TMP%" >nul 2>&1
    pause
    goto :OPT_OPTIMIZE_MENU
)

echo.
echo Matching packages on !AP_DRV!:
set "_MC=0"
for /f "tokens=2 delims=:" %%P in ('findstr /i /b "PackageName" "%APPX_TMP%"') do (
    set "_PKG=%%P"
    set "_PKG=!_PKG: =!"
    echo !_PKG! | findstr /i /l /c:"!AP_KW!" >nul
    if not errorlevel 1 (
        set /a _MC+=1
        set "_MP_!_MC!=!_PKG!"
        echo   [!_MC!] !_PKG!
    )
)
del /f /q "%APPX_TMP%" >nul 2>&1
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

for /L %%K in (1,1,!_MC!) do (
    echo Removing !_MP_%%K! ...
    dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_MP_%%K! >nul
    if not errorlevel 1 (echo   [OK] Removed) else (echo   [WARN] Failed [Code: !ERRORLEVEL!])
)
pause
goto :OPT_OPTIMIZE_MENU

:: ============================================================================
:: [W] Windows To Go [WTG] Mode and USB Disk Prep
:: ============================================================================
:OPT_WTG_MENU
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
echo ============================================================================
set "WT_SEL="
set /p "WT_SEL=!L_P_OPT! "
call :CLEAN_INPUT WT_SEL

if "!WT_SEL!"=="1" (
    if "!WTG_MODE!"=="N" (
        set "WTG_MODE=Y"
        set "KEEP_DEF=Y"
    ) else (
        set "WTG_MODE=N"
        set "KEEP_DEF=N"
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
call :IS_LETTER_USED !EFI_LTR! _UE
if "!_UE!"=="1" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_WTG_MENU)
call :IS_LETTER_USED !WIN_LTR! _UW
if "!_UW!"=="1" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_WTG_MENU)

echo.
echo Plan for USB Disk !DP_D!:
echo   clean ^> MBR ^> 300MB FAT32 Active [!EFI_LTR!:] + NTFS WTG [!WIN_LTR!:]
echo.
set "DP_CONF="
set /p "DP_CONF=Type CLEAN!DP_D! to confirm wiping USB Disk !DP_D!: "
call :CLEAN_INPUT DP_CONF
if /i not "!DP_CONF!"=="CLEAN!DP_D!" goto :OPT_WTG_MENU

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
diskpart /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1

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
call :IS_LETTER_USED !EFI_LTR! _UE
if "!_UE!"=="1" (echo !L_ERR_USED! !EFI_LTR!: & pause & goto :OPT_WTG_MENU)
call :IS_LETTER_USED !WIN_LTR! _UW
if "!_UW!"=="1" (echo !L_ERR_USED! !WIN_LTR!: & pause & goto :OPT_WTG_MENU)

echo.
echo Plan for USB Disk !DP_D!:
echo   clean ^> GPT ^> EFI 260MB FAT32 [!EFI_LTR!:] + MSR 16MB + NTFS WTG [!WIN_LTR!:]
echo.
set "DP_CONF="
set /p "DP_CONF=Type CLEAN!DP_D! to confirm wiping USB Disk !DP_D!: "
call :CLEAN_INPUT DP_CONF
if /i not "!DP_CONF!"=="CLEAN!DP_D!" goto :OPT_WTG_MENU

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
diskpart /s "%DP_SCRIPT%"
set "DP_RC=!ERRORLEVEL!"
del /f /q "%DP_SCRIPT%" >nul 2>&1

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
if defined MOUNTED_ISO (
    echo   [Currently Mounted ISO] !MOUNTED_ISO!
    echo   Type DISMOUNT to eject it now, or enter a new .iso path below.
    echo ----------------------------------------------------------------------------
)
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
set /p "IN_ISO=ISO path [drag-and-drop, or DISMOUNT]: "
call :CLEAN_INPUT IN_ISO
if not defined IN_ISO goto :MAIN_MENU
if /i "!IN_ISO!"=="DISMOUNT" (
    if defined MOUNTED_ISO (
        call :DISMOUNT_ISO "!MOUNTED_ISO!"
    ) else (
        echo [INFO] No tracked mounted ISO.
    )
    pause
    goto :MAIN_MENU
)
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
if not exist "!EXT_DIR!\" mkdir "!EXT_DIR!" >nul 2>&1
if not exist "!EXT_DIR!\" (echo [ERROR] Cannot create folder: "!EXT_DIR!" & pause & goto :OPT_EXTRACT_ISO)
del /f /q "!EXT_DIR!\install.wim" "!EXT_DIR!\install.esd" "!EXT_DIR!\install*.swm" >nul 2>&1

if "!EXT_DIR:~2!"=="" (
    "!SEVENZ!" e "!IN_ISO!" sources\install*.wim sources\install*.esd sources\install*.swm -o!EXT_DIR!\ -y
) else (
    "!SEVENZ!" e "!IN_ISO!" sources\install*.wim sources\install*.esd sources\install*.swm -o"!EXT_DIR!" -y
)
if errorlevel 1 (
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
    echo !L_ERR_NOTFOUND! "!MNT_DRV!\sources\install.*"
    call :DISMOUNT_ISO "!IN_ISO!"
    pause
    goto :MAIN_MENU
)
dir /b "!MNT_DRV!\sources\install.*"
echo   [1] Use directly from mounted ISO [Default]   [2] Copy to folder [Auto-dismount ISO]
set "EXT_MODE="
set /p "EXT_MODE=Select [1/2, default 1]: "
call :CLEAN_INPUT EXT_MODE
if not "!EXT_MODE!"=="2" (
    set "FOUND_IMG="
    if exist "!MNT_DRV!\sources\install.wim" set "FOUND_IMG=!MNT_DRV!\sources\install.wim"
    if not defined FOUND_IMG if exist "!MNT_DRV!\sources\install.esd" set "FOUND_IMG=!MNT_DRV!\sources\install.esd"
    if not defined FOUND_IMG if exist "!MNT_DRV!\sources\install.swm" set "FOUND_IMG=!MNT_DRV!\sources\install.swm"
    if defined FOUND_IMG (
        if defined MOUNTED_ISO if /i not "!MOUNTED_ISO!"=="!IN_ISO!" call :DISMOUNT_ISO "!MOUNTED_ISO!"
        set "MOUNTED_ISO=!IN_ISO!"
        set "IMG_PATH=!FOUND_IMG!"
        set "IMG_SRC_NOTE=ISO Mount"
        set "AUTO_CNT=0"
        set "AUTO_DRVS="
        set "WIM_INDEX="
        goto :OPT_SELECT_INDEX
    )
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
if not exist "!EXT_DIR!\" (
    echo [ERROR] Cannot create folder: "!EXT_DIR!"
    call :DISMOUNT_ISO "!IN_ISO!"
    pause
    goto :OPT_EXTRACT_ISO
)
del /f /q "!EXT_DIR!\install.wim" "!EXT_DIR!\install.esd" "!EXT_DIR!\install*.swm" >nul 2>&1
set "COPY_ERR=0"
if exist "!MNT_DRV!\sources\install.wim" (copy /y "!MNT_DRV!\sources\install.wim" "!EXT_DIR!\" & if errorlevel 1 set "COPY_ERR=1")
if exist "!MNT_DRV!\sources\install.esd" (copy /y "!MNT_DRV!\sources\install.esd" "!EXT_DIR!\" & if errorlevel 1 set "COPY_ERR=1")
if exist "!MNT_DRV!\sources\install*.swm" (copy /y "!MNT_DRV!\sources\install*.swm" "!EXT_DIR!\" & if errorlevel 1 set "COPY_ERR=1")
call :DISMOUNT_ISO "!IN_ISO!"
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
:: [9] Execute Full Installation Pipeline
:: ============================================================================
:OPT_RUN_INSTALL
cls
echo ============================================================================
echo  [9] !L_M9!
echo ============================================================================
if not defined IMG_PATH (echo !L_ERR_NOIMG! & pause & goto :MAIN_MENU)
if not defined WIM_INDEX (echo !L_ERR_NOIDX! & pause & goto :MAIN_MENU)
if not defined TARGET_DRV (echo !L_ERR_NOTGT! & pause & goto :MAIN_MENU)
if "%IS_WINPE%"=="1" if /i "!TARGET_DRV!"=="X:" (echo !L_ERR_XDRV! & pause & goto :MAIN_MENU)
if "%IS_WINPE%"=="0" if /i "!TARGET_DRV!"=="%SystemDrive%" (echo !L_ERR_SYSDRV! & pause & goto :MAIN_MENU)
if "!WTG_MODE!"=="Y" if "!DO_BCD!"=="Y" if /i "!BOOT_DRV!"=="AUTO" (
    echo !L_ERR_WTG_BOOT!
    pause
    goto :MAIN_MENU
)

set "SWM_OPT="
set "_SWM_BASE="
for %%F in ("!IMG_PATH!") do (
    if /i "%%~xF"==".swm" (
        set "_SWM_BASE=%%~dpnF"
        set "SWM_OPT=/SWMFile:"!_SWM_BASE!*.swm""
    )
)
set "EXTRA_OPT="
if "!USE_COMPACT!"=="Y" set "EXTRA_OPT=!EXTRA_OPT! /Compact"
if "!USE_VERIFY!"=="Y" set "EXTRA_OPT=!EXTRA_OPT! /Verify"
set "CMD_APPLY=dism /Apply-Image /ImageFile:"!IMG_PATH!" !SWM_OPT! /Index:!WIM_INDEX! /ApplyDir:!TARGET_DRV!\ !EXTRA_OPT!"

set "CMD_DRV="
if defined DRV_DIR (
    set "UNS_OPT="
    if "!DRV_UNSIGNED!"=="Y" set "UNS_OPT=/ForceUnsigned"
    set "CMD_DRV=dism /Image:!TARGET_DRV!\ /Add-Driver /Driver:"!DRV_DIR!" /Recurse !UNS_OPT!"
)

set "CMD_BCD="
if /i "!DO_BCD!"=="Y" (
    set "CMD_BCD=bcdboot !TARGET_DRV!\Windows"
    if /i not "!BOOT_DRV!"=="AUTO" set "CMD_BCD=!CMD_BCD! /s !BOOT_DRV! /f !FW_MODE!"
    if /i "!KEEP_DEF!"=="Y" (
        set "CMD_BCD=!CMD_BCD! /d"
    ) else if "!WTG_MODE!"=="Y" (
        set "CMD_BCD=!CMD_BCD! /d"
    )
)

set "_FREE_LINE="
for /f "delims=" %%L in ('dir "!TARGET_DRV!\" 2^>nul') do set "_FREE_LINE=%%L"
if defined _FREE_LINE echo   [!TARGET_DRV!] !_FREE_LINE!
echo   [Log] !LOG_FILE!
if defined _SWM_BASE (
    echo   [SWM] Matched split files [ensure only one split set is in this folder]:
    for %%M in ("!_SWM_BASE!*.swm") do echo         - %%~nxM
)
echo.
echo   [Step 1] !CMD_APPLY!
if defined CMD_DRV echo   [Step 2] !CMD_DRV!
if "!SKIP_OOBE!"=="Y" echo   [OOBE  ] unattend.xml + OOBE Reg [!OOBE_MODE!]
if "!NO_BITLOCKER!"=="Y" echo   [BitLck] PreventDeviceEncryption=1 [Off]
if "!NO_ADS!"=="Y" echo   [NoAds ] Disable Ads, Consumer Features and Telemetry
if "!DEBLOAT_APPX!"=="Y" echo   [Appx  ] Remove Preset Provisioned Bloatware [DISM]
if "!WTG_MODE!"=="Y" echo   [WTG   ] PortableOperatingSystem=1, No FastStartup [SAN:!WTG_SAN_SHIELD!]
if defined CMD_BCD echo   [Boot  ] !CMD_BCD!
echo ============================================================================
set "CONFIRM="
set /p "CONFIRM=Type YES to start installation [anything else cancels]: "
call :CLEAN_INPUT CONFIRM
if /i not "!CONFIRM!"=="YES" goto :MAIN_MENU

set "LOCKED_HIVES="
set "_LBUF================ START INSTALL [v!APP_VER! / WinPE=%IS_WINPE%] ================"
call :LOG_VAR _LBUF
set "_LBUF=Image=!IMG_PATH! Index=!WIM_INDEX! Target=!TARGET_DRV! Boot=!BOOT_DRV! FW=!FW_MODE! WTG=!WTG_MODE!"
call :LOG_VAR _LBUF

echo.
echo === [1] Applying Windows Image ===
call :LOG_VAR CMD_APPLY "CMD: "
!CMD_APPLY!
set "_STEP_RC=!ERRORLEVEL!"
set "_LBUF=Step 1 [Apply-Image] RC=!_STEP_RC!"
call :LOG_VAR _LBUF
if not "!_STEP_RC!"=="0" (echo [ERROR] DISM /Apply-Image Code !_STEP_RC! & pause & goto :MAIN_MENU)

if defined CMD_DRV (
    echo.
    echo === [2] Injecting Offline Drivers ===
    call :LOG_VAR CMD_DRV "CMD: "
    !CMD_DRV!
    set "_STEP_RC=!ERRORLEVEL!"
    set "_LBUF=Step 2 [Add-Driver] RC=!_STEP_RC!"
    call :LOG_VAR _LBUF
)
if "!SKIP_OOBE!"=="Y" (
    echo.
    echo === [3] Applying OOBE Bypass [unattend.xml] ===
    call :APPLY_OOBE_UNATTEND "!TARGET_DRV!"
    set "_LBUF=Step 3 [OOBE Unattend] Done [Mode=!OOBE_MODE!]"
    call :LOG_VAR _LBUF
)
if "!NO_BITLOCKER!"=="Y" (
    echo.
    echo === [4] Disabling Auto BitLocker ===
    call :APPLY_BITLOCKER_POLICY "!TARGET_DRV!" 1
    set "_LBUF=Step 4 [BitLocker Off] Done"
    call :LOG_VAR _LBUF
)
if "!NO_ADS!"=="Y" (
    echo.
    echo === [5] Disabling Ads and Telemetry ===
    call :APPLY_ADS_TELEMETRY "!TARGET_DRV!"
    set "_LBUF=Step 5 [Ads/Telemetry Off] Done"
    call :LOG_VAR _LBUF
)
if "!DEBLOAT_APPX!"=="Y" (
    echo.
    echo === [6] Removing Provisioned Bloatware Appx ===
    call :APPLY_DEBLOAT_PRESET "!TARGET_DRV!"
    set "_LBUF=Step 6 [Debloat Appx] Done"
    call :LOG_VAR _LBUF
)
if "!WTG_MODE!"=="Y" (
    echo.
    echo === [7] Applying Windows To Go Registry Tweaks ===
    call :APPLY_WTG_POLICY "!TARGET_DRV!"
    set "_LBUF=Step 7 [WTG Tweaks] Done [SAN=!WTG_SAN_SHIELD!]"
    call :LOG_VAR _LBUF
)
if defined CMD_BCD (
    echo.
    echo === [8] Creating Bootloader [BCDBoot] ===
    call :LOG_VAR CMD_BCD "CMD: "
    !CMD_BCD!
    set "_STEP_RC=!ERRORLEVEL!"
    set "_LBUF=Step 8 [BCDBoot] RC=!_STEP_RC!"
    call :LOG_VAR _LBUF
    if not "!_STEP_RC!"=="0" (echo [ERROR] BCDBoot Code !_STEP_RC! & pause & goto :MAIN_MENU)
)

set "_LBUF================ INSTALL COMPLETED ================"
call :LOG_VAR _LBUF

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

if defined MOUNTED_ISO (
    echo.
    set "DM_POST="
    set /p "DM_POST=Dismount mounted ISO "!MOUNTED_ISO!" now? [Y/N]: "
    call :CLEAN_INPUT DM_POST
    if /i "!DM_POST!"=="Y" call :DISMOUNT_ISO "!MOUNTED_ISO!"
)

echo.
echo ============================================================================
echo  !L_DONE_INSTALL!
echo  [Log saved] !LOG_FILE!
echo ============================================================================
pause
goto :MAIN_MENU

:: ============================================================================
:: SUBROUTINES [Pure ASCII]
:: ============================================================================
:LOG_VAR
>>"!LOG_FILE!" echo [%DATE% %TIME%] %~2!%~1!
goto :eof

:LOAD_LANG
call :LOAD_EN_DEFAULTS
if /i "!CUR_LANG!"=="EN" (
    if "!CP_CHANGED!"=="1" (
        call :IS_NUM ORIG_CP _CP_OK
        if "!_CP_OK!"=="1" chcp !ORIG_CP! >nul 2>&1
        set "CP_CHANGED=0"
    )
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
set "L_M4=Set Target Drive, Bootloader and Install Options [Compact / Verify]"
set "L_M5=Driver Tools [Export from Live/Offline OS/ISO/WIM/ESD and Inject]"
set "L_M6=BCD Boot Menu Manager [Add Windows / Default / Rename / Delete]"
set "L_M7=BitLocker Control [Default: Off / Offline Reg / manage-bde]"
set "L_M8=OOBE Unattend XML [Default: Skip MSA/Wi-Fi, Manual Local User]"
set "L_MO=Optimize and Debloat [Disable Ads/Telemetry, Remove Bloatware Appx]"
set "L_MW=Windows To Go [WTG] Mode and USB Disk Prep"
set "L_MI=[Optional Fallback] Extract Install Image from ISO [Native / 7-Zip]"
set "L_ML=Switch Language [EN / TC / SC]"
set "L_M9=Start Windows Installation [DISM /Apply-Image]"
set "L_M0=Exit"
set "L_BACK=Back to Main Menu"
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
set "L_ERR_XDRV=[ERROR] WinPE RAM drive X: cannot be used."
set "L_ERR_SYSDRV=[BLOCKED] Cannot target current running Windows drive."
set "L_ERR_SAME_LTR=[ERROR] Boot and Windows drive letters must differ."
set "L_ERR_USED=[ERROR] Drive letter already in use:"
set "L_ERR_NOWIN=[ERROR] Valid Windows installation not found on that drive."
set "L_ERR_DISM_READ=[ERROR] DISM failed to read this image."
set "L_ERR_WTG_BOOT=[BLOCKED] WTG Mode requires an explicit USB Boot Drive [not AUTO]."
set "L_WARN_WIPE=[WARNING] DiskPart clean WILL ERASE ALL DATA on the selected disk."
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
set "L_NOTE_26H2_DRV=Note [Win11 26H2+]: Prefer WHCP-signed drivers for kernel trust."
set "L_DR1=Export Drivers from Current Running Windows [/Online]"
set "L_DR2=Export Drivers from Offline Windows Drive [e.g. Old C:\]"
set "L_DR3=Export Drivers from ISO / WIM / ESD / SWM Image"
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
for /f "delims=0123456789" %%A in ("0!_N_VAL!") do set "_N_BAD=1"
if not defined _N_BAD set "%~2=1"
goto :eof

:IS_BCD_ID
set "_BID=!%~1!"
set "%~2=0"
if not defined _BID goto :eof
if not "!_BID:~0,1!"=="{" goto :eof
if not "!_BID:~-1!"=="}" goto :eof
set "_BIN=!_BID:~1,-1!"
if not defined _BIN goto :eof
for %%K in (current default bootmgr memdiag ntldr ramdiskoptions fwbootmgr) do (
    if /i "!_BIN!"=="%%K" (set "%~2=1" & goto :eof)
)
if "!_BIN:~35,1!"=="" goto :eof
if not "!_BIN:~36,1!"=="" goto :eof
if not "!_BIN:~8,1!"=="-" goto :eof
if not "!_BIN:~13,1!"=="-" goto :eof
if not "!_BIN:~18,1!"=="-" goto :eof
if not "!_BIN:~23,1!"=="-" goto :eof
set "_B_NOH=!_BIN:-=!"
if "!_B_NOH:~31,1!"=="" goto :eof
if not "!_B_NOH:~32,1!"=="" goto :eof
set "_B_BAD="
for /f "delims=0123456789abcdefABCDEF" %%A in ("0!_B_NOH!") do set "_B_BAD=1"
if not defined _B_BAD set "%~2=1"
goto :eof

:IS_SAFE_USER
set "_U_VAL=!%~1!"
set "%~2=0"
if not defined _U_VAL goto :eof
if not "!_U_VAL:~20,1!"=="" goto :eof
set "_U_BAD="
for /f "delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-" %%A in ("A!_U_VAL!") do set "_U_BAD=1"
if not defined _U_BAD set "%~2=1"
goto :eof

:IS_SAFE_COMP
set "_C_VAL=!%~1!"
set "%~2=0"
if not defined _C_VAL goto :eof
if not "!_C_VAL:~15,1!"=="" goto :eof
if "!_C_VAL:~0,1!"=="-" goto :eof
if "!_C_VAL:~-1!"=="-" goto :eof
call :IS_NUM _C_VAL _C_ALLNUM
if "!_C_ALLNUM!"=="1" goto :eof
set "_C_BAD="
for /f "delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-" %%A in ("A!_C_VAL!") do set "_C_BAD=1"
if not defined _C_BAD set "%~2=1"
goto :eof

:IS_SAFE_PASS
set "_P_VAL=!%~1!"
set "%~2=0"
if not defined _P_VAL goto :eof
set "_P_BAD="
for /f "delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-.@#+" %%A in ("A!_P_VAL!") do set "_P_BAD=1"
if not defined _P_BAD set "%~2=1"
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

:PICK_SAFE_DRV_OUT
set "_PS_SRC=%~1"
set "%~2=!_PS_SRC!\ExportedDrivers"
set "_PS_SELF=%~d0"
if /i not "!_PS_SELF!"=="X:" if /i not "!_PS_SELF!"=="!_PS_SRC!" (
    (echo. > "!_PS_SELF!\._dism_drvwt.tmp") 2>nul && (
        del /f /q "!_PS_SELF!\._dism_drvwt.tmp" >nul 2>&1
        set "%~2=!_PS_SELF!\ExportedDrivers"
        goto :eof
    )
)
for %%D in (D E F G H I J K L M N O P Q R S T U V W Y Z C) do (
    if exist "%%D:\" if /i not "%%D:"=="!_PS_SRC!" (
        (echo. > "%%D:\._dism_drvwt.tmp") 2>nul && (
            del /f /q "%%D:\._dism_drvwt.tmp" >nul 2>&1
            set "%~2=%%D:\ExportedDrivers"
            goto :eof
        )
    )
)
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
where powershell.exe >nul 2>&1
if errorlevel 1 goto :MOUNT_ISO_EXPLORER
set "_M_PS_DRV="
for /f "usebackq delims=" %%D in (`powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$img = Mount-DiskImage -ImagePath $env:_M_ISO -PassThru -ErrorAction Stop; for($i=0; $i -lt 10; $i++){ $dl = ($img | Get-Volume | Select-Object -First 1).DriveLetter; if($dl){ $dl; break }; Start-Sleep -Milliseconds 400 }" 2^>nul`) do (
    if not defined _M_PS_DRV set "_M_PS_DRV=%%D"
)
if not defined _M_PS_DRV goto :MOUNT_ISO_EXPLORER
call :NORM_DRIVE _M_PS_DRV
if not defined _M_PS_DRV goto :MOUNT_ISO_EXPLORER
if exist "!_M_PS_DRV!\sources\" (
    echo [OK] Mounted ISO via PowerShell: !_M_PS_DRV!
    set "%~2=!_M_PS_DRV!"
    set "_M_ISO="
    goto :eof
)
echo [ERROR] \sources\ not found on mounted drive !_M_PS_DRV!.
call :DISMOUNT_ISO "!_M_ISO!"
set "_M_ISO="
goto :eof

:MOUNT_ISO_EXPLORER
set "_B_DRVS= "
for %%D in (A B C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
    if exist "%%D:\" set "_B_DRVS=!_B_DRVS!%%D "
)
start "" "!_M_ISO!"
set "_M_OUT="
for /L %%I in (1,1,8) do (
    if not defined _M_OUT (
        ping -n 2 127.0.0.1 >nul
        for %%D in (D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
            echo !_B_DRVS! | findstr /C:" %%D " >nul
            if errorlevel 1 if exist "%%D:\sources\" set "_M_OUT=%%D:"
        )
    )
)
if defined _M_OUT (
    set "%~2=!_M_OUT!"
    set "_M_ISO="
    goto :eof
)
echo [INFO] Right-click .iso in Explorer and click Mount, then enter its drive letter:
set "_IN_M="
set /p "_IN_M=Virtual drive [e.g. E:]: "
call :CLEAN_INPUT _IN_M
set "_M_ISO="
if not defined _IN_M goto :eof
call :NORM_DRIVE _IN_M
if defined _IN_M if exist "!_IN_M!\sources\" set "%~2=!_IN_M!"
goto :eof

:DISMOUNT_ISO
set "_DM_ISO=%~1"
if not defined _DM_ISO set "_DM_ISO=!MOUNTED_ISO!"
if not defined _DM_ISO goto :eof
where powershell.exe >nul 2>&1
if errorlevel 1 goto :DISMOUNT_ISO_MANUAL
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "Dismount-DiskImage -ImagePath $env:_DM_ISO -ErrorAction Stop" >nul 2>&1
if errorlevel 1 goto :DISMOUNT_ISO_MANUAL
echo [OK] Dismounted ISO: "!_DM_ISO!"
if /i "!MOUNTED_ISO!"=="!_DM_ISO!" set "MOUNTED_ISO="
set "_DM_ISO="
goto :eof

:DISMOUNT_ISO_MANUAL
echo [INFO] Auto-dismount unavailable [no PowerShell or restricted].
echo        Please right-click the virtual drive in File Explorer and click Eject.
if /i "!MOUNTED_ISO!"=="!_DM_ISO!" set "MOUNTED_ISO="
set "_DM_ISO="
goto :eof

:ENCODE_OOBE_PASS
set "_PW_VAL="
set "_PW_PLAIN=true"
if not defined OOBE_PASS goto :eof
set "_PW_VAL=!OOBE_PASS!"
set "_OOBE_RAW_PW=!OOBE_PASS!"
set "_PW_B64="
where powershell.exe >nul 2>&1
if errorlevel 1 goto :ENCODE_OOBE_PASS_FALLBACK
for /f "usebackq delims=" %%B in (`powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($env:_OOBE_RAW_PW + 'Password'))" 2^>nul`) do (
    if not defined _PW_B64 set "_PW_B64=%%B"
)
:ENCODE_OOBE_PASS_FALLBACK
set "_OOBE_RAW_PW="
if defined _PW_B64 (
    set "_PW_VAL=!_PW_B64!"
    set "_PW_PLAIN=false"
    echo [OK] Encoded OOBE password as UTF-16LE Base64 [PlainText=false].
) else (
    echo [INFO] PowerShell unavailable or restricted; falling back to PlainText=true.
)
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
set "_O_DRV=%~1"
if not exist "!_O_DRV!\Windows\System32" (echo !L_ERR_NOWIN! & goto :eof)
set "_PANTHER=!_O_DRV!\Windows\Panther"
if not exist "!_PANTHER!\" mkdir "!_PANTHER!" >nul 2>&1
set "_XML=!_PANTHER!\unattend.xml"

set "_ARCH=amd64"
if /i "!OOBE_ARCH!"=="arm64" set "_ARCH=arm64"
if /i "!OOBE_ARCH!"=="AUTO" if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "_ARCH=arm64"

set "_HAS_FL=0"
if defined OOBE_FIRSTLOGON if exist "!OOBE_FIRSTLOGON!" (
    if not exist "!_O_DRV!\Windows\Setup\Scripts\" mkdir "!_O_DRV!\Windows\Setup\Scripts" >nul 2>&1
    copy /y "!OOBE_FIRSTLOGON!" "!_O_DRV!\Windows\Setup\Scripts\FirstLogon.cmd" >nul 2>&1
    if not errorlevel 1 set "_HAS_FL=1"
)

if /i "!OOBE_MODE!"=="USER" call :ENCODE_OOBE_PASS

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
    if defined _PW_VAL (
        >>"!_XML!" echo               ^<Value^>!_PW_VAL!^</Value^>
    ) else (
        >>"!_XML!" echo               ^<Value^>^</Value^>
    )
    >>"!_XML!" echo               ^<PlainText^>!_PW_PLAIN!^</PlainText^>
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
if exist "!_XML!" echo [OK] !_XML! [!_ARCH! / !OOBE_MODE!]

set "_SW_HIVE=!_O_DRV!\Windows\System32\config\SOFTWARE"
if not exist "!_SW_HIVE!" (
    echo [WARNING] Offline SOFTWARE hive not found: "!_SW_HIVE!"
    goto :eof
)
reg unload HKLM\OFFLINE_SW >nul 2>&1
reg load HKLM\OFFLINE_SW "!_SW_HIVE!" >nul 2>&1
if errorlevel 1 (
    echo [WARNING] Failed to load offline SOFTWARE hive [!_SW_HIVE!]; OOBE registry keys skipped.
    goto :eof
)
reg add "HKLM\OFFLINE_SW\Microsoft\Windows\CurrentVersion\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKLM\OFFLINE_SW\Microsoft\Windows\CurrentVersion\OOBE" /v HideOnlineAccountScreens /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKLM\OFFLINE_SW\Microsoft\Windows\CurrentVersion\OOBE" /v HideWirelessSetupInOOBE /t REG_DWORD /d 1 /f >nul 2>&1
set "_BUILD_NUM="
for /f "tokens=3" %%R in ('reg query "HKLM\OFFLINE_SW\Microsoft\Windows NT\CurrentVersion" /v CurrentBuildNumber 2^>nul ^| findstr /i "CurrentBuildNumber"') do set "_BUILD_NUM=%%R"
call :UNLOAD_HIVE_SAFE HKLM\OFFLINE_SW
echo [OK] Applied OOBE registry keys [BypassNRO + HideOnline/Wireless] [!_O_DRV!].
call :IS_NUM _BUILD_NUM _BN_OK
if "!_BN_OK!"=="1" if !_BUILD_NUM! GEQ 26100 (
    echo [INFO] Detected Windows Build !_BUILD_NUM! [Win11 24H2/25H2/26H2+]:
    echo        unattend.xml is the primary bypass. If OOBE still prompts for MSA/network,
    echo        press Shift + F10 and run: start ms-cxh:localonly
)
goto :eof

:APPLY_BITLOCKER_POLICY
set "_BL_DRV=%~1"
set "_BL_VAL=%~2"
if "%IS_WINPE%"=="0" if /i "!_BL_DRV!"=="%SystemDrive%" (
    reg add "HKLM\SYSTEM\CurrentControlSet\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d !_BL_VAL! /f >nul
    if not errorlevel 1 echo [OK] PreventDeviceEncryption=!_BL_VAL! [Live OS]
    goto :eof
)
set "_SYS_HIVE=!_BL_DRV!\Windows\System32\config\SYSTEM"
if not exist "!_SYS_HIVE!" (echo !L_ERR_NOTFOUND! "!_SYS_HIVE!" & goto :eof)
reg unload HKLM\OFFLINE_SYS >nul 2>&1
reg load HKLM\OFFLINE_SYS "!_SYS_HIVE!" >nul || (echo [ERROR] reg load SYSTEM failed & goto :eof)
set "_CS_NAME=ControlSet001"
for /f "tokens=3" %%R in ('reg query "HKLM\OFFLINE_SYS\Select" /v Current 2^>nul ^| findstr /i "Current"') do (
    if /i "%%R"=="0x2" set "_CS_NAME=ControlSet002"
    if /i "%%R"=="0x3" set "_CS_NAME=ControlSet003"
)
reg add "HKLM\OFFLINE_SYS\!_CS_NAME!\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d !_BL_VAL! /f >nul
set "_R_RC=!ERRORLEVEL!"
call :UNLOAD_HIVE_SAFE HKLM\OFFLINE_SYS
if "!_R_RC!"=="0" echo [OK] PreventDeviceEncryption=!_BL_VAL! [!_BL_DRV! / !_CS_NAME!]
goto :eof

:APPLY_ADS_TELEMETRY
set "_AD_DRV=%~1"
set "_IS_LIVE=0"
if "%IS_WINPE%"=="0" if /i "!_AD_DRV!"=="%SystemDrive%" set "_IS_LIVE=1"

if "!_IS_LIVE!"=="1" (
    call :WRITE_ADS_SW "HKLM\SOFTWARE"
    call :WRITE_ADS_USER "HKCU"
    reg add "HKLM\SYSTEM\CurrentControlSet\Services\DiagTrack" /v Start /t REG_DWORD /d 4 /f >nul 2>&1
    reg add "HKLM\SYSTEM\CurrentControlSet\Services\dmwappushservice" /v Start /t REG_DWORD /d 4 /f >nul 2>&1
    echo [OK] Disabled Ads, Consumer Features and Telemetry on Live OS.
    goto :eof
)

if not exist "!_AD_DRV!\Windows\System32\config\SOFTWARE" (echo !L_ERR_NOWIN! & goto :eof)

reg unload HKLM\OFFLINE_SW >nul 2>&1
reg load HKLM\OFFLINE_SW "!_AD_DRV!\Windows\System32\config\SOFTWARE" >nul 2>&1
if not errorlevel 1 (
    call :WRITE_ADS_SW "HKLM\OFFLINE_SW"
    call :UNLOAD_HIVE_SAFE HKLM\OFFLINE_SW
    echo [OK] Applied SOFTWARE Ads/Telemetry policies [!_AD_DRV!].
) else (
    echo [WARNING] Failed to load offline SOFTWARE hive [!_AD_DRV!]; SOFTWARE Ads/Telemetry skipped.
)

if exist "!_AD_DRV!\Users\Default\NTUSER.DAT" (
    reg unload HKLM\OFFLINE_DEF >nul 2>&1
    reg load HKLM\OFFLINE_DEF "!_AD_DRV!\Users\Default\NTUSER.DAT" >nul 2>&1
    if not errorlevel 1 (
        call :WRITE_ADS_USER "HKLM\OFFLINE_DEF"
        call :UNLOAD_HIVE_SAFE HKLM\OFFLINE_DEF
        echo [OK] Applied Default User ContentDelivery/Ads policies [!_AD_DRV!].
    ) else (
        echo [WARNING] Failed to load Default NTUSER.DAT [!_AD_DRV!]; Default User policies skipped.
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
    ) else (
        echo [WARNING] Failed to load offline SYSTEM hive [!_AD_DRV!]; Telemetry services skipped.
    )
)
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
set "_DB_DRV=%~1"
set "_D_TGT=/Image:!_DB_DRV!\"
if "%IS_WINPE%"=="0" if /i "!_DB_DRV!"=="%SystemDrive%" set "_D_TGT=/Online"
set "_RM_CNT=0"
echo Scanning provisioned Appx packages on !_DB_DRV! ...
dism /English !_D_TGT! /Get-ProvisionedAppxPackages > "%APPX_TMP%" 2>&1
if errorlevel 1 (
    echo [ERROR] DISM /Get-ProvisionedAppxPackages failed [Code: !ERRORLEVEL!].
    echo         Older WinPE may not support servicing newer Windows 11 images.
    del /f /q "%APPX_TMP%" >nul 2>&1
    goto :eof
)
for /f "tokens=2 delims=:" %%P in ('findstr /i /b "PackageName" "%APPX_TMP%"') do (
    set "_PKG=%%P"
    set "_PKG=!_PKG: =!"
    for /f "tokens=1 delims=_" %%N in ("!_PKG!") do set "_PNAME=%%N"
    set "_HIT=0"
    for %%B in (!BLOAT_LIST!) do (
        if /i "!_PNAME!"=="%%B" set "_HIT=1"
    )
    if "!_HIT!"=="1" (
        echo   Removing !_PKG! ...
        dism /English !_D_TGT! /Remove-ProvisionedAppxPackage /PackageName:!_PKG! >nul 2>&1
        if not errorlevel 1 set /a _RM_CNT+=1
    )
)
del /f /q "%APPX_TMP%" >nul 2>&1
echo [OK] Removed !_RM_CNT! preset bloatware package[s] on !_DB_DRV!.
goto :eof

:APPLY_WTG_POLICY
set "_WT_DRV=%~1"
set "_SYS_HIVE=!_WT_DRV!\Windows\System32\config\SYSTEM"
if not exist "!_SYS_HIVE!" (echo !L_ERR_NOWIN! & goto :eof)
reg unload HKLM\OFFLINE_SYS >nul 2>&1
reg load HKLM\OFFLINE_SYS "!_SYS_HIVE!" >nul || (echo [ERROR] reg load SYSTEM failed & goto :eof)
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
set "_DP_ACT=%~1"
set "_DP_ARG=%~2"
if /i "!_DP_ACT!"=="OVERVIEW" (
    (echo list disk & echo list volume & echo exit) > "%DP_SCRIPT%"
) else if /i "!_DP_ACT!"=="VOL" (
    (echo list volume & echo exit) > "%DP_SCRIPT%"
) else if /i "!_DP_ACT!"=="DISK" (
    (echo list disk & echo exit) > "%DP_SCRIPT%"
) else if /i "!_DP_ACT!"=="PARTS" (
    (echo select disk !_DP_ARG! & echo detail disk & echo list partition & echo exit) > "%DP_SCRIPT%"
) else if /i "!_DP_ACT!"=="PARTS_ONLY" (
    (echo select disk !_DP_ARG! & echo list partition & echo exit) > "%DP_SCRIPT%"
) else if /i "!_DP_ACT!"=="VDETAIL" (
    (echo select volume !_DP_ARG! & echo detail volume & echo exit) > "%DP_SCRIPT%"
) else (
    goto :eof
)
diskpart /s "%DP_SCRIPT%" | findstr /V /C:"Microsoft DiskPart" /C:"(C)" /C:"DISKPART>"
del /f /q "%DP_SCRIPT%" >nul 2>&1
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
@@TC~M4=設定安裝目標、開機引導與核心選項 (Compact / Verify)@@
@@TC~M5=驅動程式工具 (從線上 / 離線系統 / ISO / WIM / ESD 匯出並插入)@@
@@TC~M6=BCD 開機功能表管理工具 (加入新系統 / 設預設 / 改名 / 刪除)@@
@@TC~M7=BitLocker 控制與管理 (預設停用自動加密 / 離線原則 / manage-bde)@@
@@TC~M8=OOBE 自動安裝 XML (預設略過 Microsoft 帳戶與 Wi-Fi，手動輸入本機帳戶)@@
@@TC~MO=系統最佳化與精簡 (關閉廣告與診斷資料 / 純 DISM 移除佈建應用程式)@@
@@TC~MW=Windows To Go (WTG) 可攜式系統模式與 USB 磁碟機分割@@
@@TC~MI=[可選備援] 從 ISO 擷取映像檔 (Windows 原生掛接 / 7-Zip)@@
@@TC~ML=切換介面語言 (英 / 繁 / 簡)@@
@@TC~M9=開始執行 DISM 安裝 Windows@@
@@TC~M0=結束@@
@@TC~BACK=返回主功能表@@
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
@@TC~ERR_XDRV=[錯誤] 不可使用 WinPE 記憶體磁碟機 X:。@@
@@TC~ERR_SYSDRV=[安全攔截] 不可操作目前正在執行中的系統磁碟機。@@
@@TC~ERR_SAME_LTR=[錯誤] 開機磁碟機與系統磁碟機代號不可相同。@@
@@TC~ERR_USED=[錯誤] 該磁碟機代號已被佔用：@@
@@TC~ERR_NOWIN=[錯誤] 該磁碟機找不到有效的 Windows 安裝目錄。@@
@@TC~ERR_DISM_READ=[錯誤] DISM 無法讀取此映像檔。@@
@@TC~ERR_WTG_BOOT=[安全攔截] WTG 模式必須明確指定 USB 開機磁碟機代號，不可使用 AUTO。@@
@@TC~WARN_WIPE=[警告] DiskPart clean 將徹底清除所選磁碟的所有資料！@@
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
@@TC~NOTE_26H2_DRV=提示 (Win11 26H2+)：核心強化簽章檢查，建議優先使用 WHCP 簽署的驅動程式。@@
@@TC~DR1=從目前執行中的 Windows 匯出驅動程式 (/Online)@@
@@TC~DR2=從離線 Windows 磁碟機匯出驅動程式 (例如重灌前備份舊 C:\)@@
@@TC~DR3=從 ISO / WIM / ESD / SWM 映像擷取驅動程式 (自動掛接與轉檔)@@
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
@@TC~OPT_DESC=仿 Dism++ 隱私最佳化與純 DISM 移除佈建應用程式 (免 PowerShell，
