@echo off
rem ============================================================================
rem  BCD / UEFI Boot Menu Editor [WinPE Console Edition 0.12rc]
rem  Project : www.github.com/ck-from-hk/sys
rem  Target  : WinPE / WinRE / Windows Setup / Admin CMD (Zero findstr/PS/.NET)
rem  Encoding: 100% Pure ASCII (No BOM), Windows Line Endings (CRLF)
rem ============================================================================
setlocal EnableExtensions DisableDelayedExpansion
set "LIT_BANG=!"

rem --- Parse CLI arguments while delayed expansion is OFF (preserves literal !) ---
set "CLI_AUTO=0"
set "CLI_NVRAM=0"
set "CLI_HELP=0"
set "CLI_STORE="
set "CLI_BACKUP="
:CliParseLoop
if "%~1"=="" goto :CliParseDone
if /i "%~1"=="/?" set "CLI_HELP=1"
if /i "%~1"=="/help" set "CLI_HELP=1"
if /i "%~1"=="-h" set "CLI_HELP=1"
if /i "%~1"=="/auto" set "CLI_AUTO=1"
if /i "%~1"=="/nvram" set "CLI_NVRAM=1"
if /i "%~1"=="/store" goto :CliTakeStore
if /i "%~1"=="/backup" goto :CliTakeBackup
shift
goto :CliParseLoop
:CliTakeStore
if "%~2"=="" goto :CliParseDone
set "CLI_STORE=%~2"
shift
shift
goto :CliParseLoop
:CliTakeBackup
if "%~2"=="" goto :CliParseDone
set "CLI_BACKUP=%~2"
shift
shift
goto :CliParseLoop
:CliParseDone

if "%CLI_HELP%"=="1" (
    echo BCD / UEFI Boot Menu Editor [WinPE Console Edition 0.12rc]
    echo Usage: %~nx0 [/auto] [/nvram] [/store "S:\EFI\Microsoft\Boot\BCD"] [/backup "D:\Bak"]
    exit /b 0
)

setlocal EnableDelayedExpansion

set "APP_VER=0.12rc"
echo ================================================================================
echo  BCD / UEFI Boot Menu Editor [WinPE Console Edition !APP_VER!]
echo  Starting, please wait. Checking environment, BitLocker, volumes and BCD...
echo ================================================================================
set "REPO_URL=www.github.com/ck-from-hk/sys"
set "EXIT_CODE=0"
set "MADE_CHANGES=0"
set "EOF_FAST_CNT=0"
set "HIVE_LOADED=0"
set "HIVE_KEY="
set "HIVE_TMP_FILE="

rem --- Obtain literal ESC (0x1B) for fast O(1) display string sanitization ---
set "ESC_CH="
for /f "delims=" %%E in ('echo prompt $E^| "%ComSpec%" /d') do set "ESC_CH=%%E"
if defined ESC_CH if not "!ESC_CH:~1,1!"=="" set "ESC_CH="

rem --- Resolve native system executables (Fail-Closed: empty if missing) ---
call :ResolveSysExe bcdedit.exe BCDEDIT
call :ResolveSysExe reg.exe REGEXE
call :ResolveSysExe diskpart.exe DISKPART
call :ResolveSysExe bcdboot.exe BCDBOOT
call :ResolveSysExe wpeutil.exe WPEUTIL
call :ResolveSysExe shutdown.exe SHUTDOWN
call :ResolveSysExe manage-bde.exe MANAGEBDE
call :ResolveSysExe mountvol.exe MOUNTVOL
call :ResolveSysExe more.com MORECOM
call :ResolveSysExe certutil.exe CERTUTIL
call :ResolveSysExe fltmc.exe FLTMC
call :ResolveSysExe ping.exe PINGEXE

if not defined BCDEDIT (
    echo [FATAL] System bcdedit.exe was not found in Sysnative or System32.
    pause
    exit /b 1
)
if not defined REGEXE (
    echo [FATAL] System reg.exe was not found in Sysnative or System32.
    pause
    exit /b 1
)

rem --- Detect architecture default EFI path (for Ventoy auto-detection) ---
set "ARCH_EFI=\EFI\BOOT\BOOTX64.EFI"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "ARCH_EFI=\EFI\BOOT\BOOTAA64.EFI"
if /i "%PROCESSOR_ARCHITEW6432%"=="ARM64" set "ARCH_EFI=\EFI\BOOT\BOOTAA64.EFI"
if /i "%PROCESSOR_ARCHITECTURE%"=="x86" if not defined PROCESSOR_ARCHITEW6432 set "ARCH_EFI=\EFI\BOOT\BOOTIA32.EFI"

rem --- Detect WinPE environment & firmware mode ---
set "IS_WINPE=0"
"!REGEXE!" query "HKLM\SYSTEM\CurrentControlSet\Control\MiniNT" >nul 2>&1
if not errorlevel 1 set "IS_WINPE=1"

set "FW_STATE=UNKNOWN"
set "IS_UEFI=0"
set "FW_MODE_TXT=Unknown (Check BIOS)"
for /f "usebackq tokens=3" %%A in (`""!REGEXE!" query "HKLM\SYSTEM\CurrentControlSet\Control" /v PEFirmwareType 2^>nul"`) do (
    if /i "%%A"=="0x2" (
        set "FW_STATE=UEFI"
        set "IS_UEFI=1"
        set "FW_MODE_TXT=UEFI"
    ) else if /i "%%A"=="0x1" (
        set "FW_STATE=BIOS"
        set "IS_UEFI=0"
        set "FW_MODE_TXT=Legacy BIOS"
    )
)
if "!FW_STATE!"=="UNKNOWN" (
    "!BCDEDIT!" /enum {fwbootmgr} >nul 2>&1
    if not errorlevel 1 (
        set "FW_STATE=UEFI"
        set "IS_UEFI=1"
        set "FW_MODE_TXT=UEFI"
    )
)

rem --- Require Administrator privileges if running on full Windows (with reg fallback) ---
if "!IS_WINPE!"=="0" (
    set "ADMIN_OK=0"
    if defined FLTMC (
        "!FLTMC!" >nul 2>&1
        if not errorlevel 1 set "ADMIN_OK=1"
    ) else (
        "!REGEXE!" query "HKU\S-1-5-19" >nul 2>&1
        if not errorlevel 1 set "ADMIN_OK=1"
    )
    if "!ADMIN_OK!"=="0" (
        echo [ERROR] Administrator privileges are required.
        echo         Please right-click this .cmd file and select "Run as administrator".
        pause
        exit /b 1
    )
)

rem --- Create unique temporary working directory with %TEMP% fallback ---
set "TMP_BASE=%TEMP%"
if not defined TMP_BASE set "TMP_BASE=X:\Windows\Temp"
if not exist "!TMP_BASE!" (
    if exist "X:\Windows\Temp" (
        set "TMP_BASE=X:\Windows\Temp"
    ) else (
        set "TMP_BASE=%SystemRoot%\Temp"
    )
)
if not exist "!TMP_BASE!" mkdir "!TMP_BASE!" >nul 2>&1

set "WORKDIR="
for /l %%R in (1,1,10) do (
    if not defined WORKDIR (
        set "TS_UNIQ=!TIME:~6,2!!TIME:~9,2!_!RANDOM!"
        set "TS_UNIQ=!TS_UNIQ: =0!"
        set "CAND_WD=!TMP_BASE!\BCDPE_!TS_UNIQ!"
        if not exist "!CAND_WD!" (
            mkdir "!CAND_WD!" >nul 2>&1
            if exist "!CAND_WD!" (
                >"!CAND_WD!\.probe" echo ok 2>nul
                if exist "!CAND_WD!\.probe" (
                    del /f /q "!CAND_WD!\.probe" >nul 2>&1
                    set "WORKDIR=!CAND_WD!"
                )
            )
        )
    )
)
if not defined WORKDIR (
    echo [FATAL] Unable to create a writable temporary directory.
    pause
    exit /b 1
)

set "LOGFILE=!WORKDIR!\session.log"
set "CMD_OUT=!WORKDIR!\cmd_out.txt"
set "AUTO_MOUNT_LIST="
set "TMP_MNT_ACTIVE=0"
set "TMP_MNT_VOL="
set "TMP_MNT_LTR="
set "TMP_MNT_VGUID="
set "IS_OFFLINE=0"
set "NVRAM_ONLY=0"
set "OFFLINE_IS_LIVE_ESP=0"
set "STORE_PATH="
set "STORE_VGUID="
set "READ_ONLY_MODE=0"
set "FW_READ_ONLY=0"
set "LOAD_STATUS=NONE"
set "BITLOCKER_ON=0"
set "BL_STATE=UNKNOWN"
set "BL_DETAIL=Unknown"
set "DP_SCAN_OK=0"
set "DPV_COUNT=0"
set "DPV_TRUNC=0"
set "E_COUNT=0"
set "MENU_COUNT=0"
set "FW_COUNT=0"
set "ORP_COUNT=0"
set "WARN_COUNT=0"
set "BOOTMGR_DEV="
set "LIVE_BOOTMGR_DEV="
set "SESSION_BAK_KEY="
set "SESSION_FW_SNAP=0"
set "SNAP_OK=0"

rem --- Core 11 protected BCD GUIDs (cannot be deleted) ---
set "BOOTMGR_ID={9dea862c-5cdd-4e70-acc1-f32b344d4795}"
set "FWBOOTMGR_ID={a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba}"
set "RAMDISKOPT_ID={ae5534e0-a924-466c-b836-758539a3ee3a}"
set "MEMDIAG_ID={b2721d73-1db4-4c62-bf78-c548a880142d}"
set "PROTECTED_IDS={9dea862c-5cdd-4e70-acc1-f32b344d4795} {a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba} {7ea2e1ac-2e61-4728-aaa3-896d9d0a9f0e} {6efb52bf-1766-41db-a6b3-0ee5eff72bd7} {1afa9c49-16ab-4a5c-901b-212802da9460} {4636856e-540f-4170-a130-a84776f4c654} {0ce4991b-e6b3-4b16-b23c-5e0d9250e5d9} {5189b25c-5558-4bf2-bca4-289b11bd29e2} {7ff607e0-4395-11db-b0de-0800200c9a66} {b2721d73-1db4-4c62-bf78-c548a880142d} {ae5534e0-a924-466c-b836-758539a3ee3a}"
set "NONRENAME_IDS={a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba} {b2721d73-1db4-4c62-bf78-c548a880142d} {7ea2e1ac-2e61-4728-aaa3-896d9d0a9f0e} {6efb52bf-1766-41db-a6b3-0ee5eff72bd7} {1afa9c49-16ab-4a5c-901b-212802da9460} {4636856e-540f-4170-a130-a84776f4c654} {0ce4991b-e6b3-4b16-b23c-5e0d9250e5d9} {5189b25c-5558-4bf2-bca4-289b11bd29e2} {7ff607e0-4395-11db-b0de-0800200c9a66} {ae5534e0-a924-466c-b836-758539a3ee3a}"

rem --- Stage backup dir in WORKDIR initially; choose persistent dir after target selection ---
set "BACKUP_DIR=!WORKDIR!\BCD_PE_Backup"
if not exist "!BACKUP_DIR!" mkdir "!BACKUP_DIR!" >nul 2>&1
set "BACKUP_IS_RAM=1"

call :LogLine "=== BCD / UEFI Boot Menu Editor [WinPE Console !APP_VER!] ==="
call :LogLine "[Env] WinPE=!IS_WINPE! / Firmware=!FW_MODE_TXT! (!FW_STATE!) / ArchEfi=!ARCH_EFI!"

rem --- Check per-volume BitLocker status ---
echo [..] Checking BitLocker status (manage-bde may take a few seconds)...
call :CheckBitLocker
echo [OK] BitLocker check done: !BL_DETAIL!

rem --- Handle CLI target modes or run Startup Wizard ---
set "TARGET_RESOLVED=0"
if "!CLI_NVRAM!"=="1" (
    if "!IS_UEFI!"=="1" (
        set "IS_OFFLINE=1"
        set "NVRAM_ONLY=1"
        set "OFFLINE_IS_LIVE_ESP=0"
        set "STORE_PATH="
        set "STORE_VGUID="
        set "TARGET_RESOLVED=1"
        call :LogLine "[CLI] /nvram mode selected."
    ) else (
        echo [WARN] /nvram ignored because system is not in UEFI mode.
        pause
    )
)
if "!TARGET_RESOLVED!"=="0" if defined CLI_STORE (
    call :ValidateAndLoadOfflineBcd CLI_STORE CLI_ST_OK
    if "!CLI_ST_OK!"=="1" (
        set "TARGET_RESOLVED=1"
    ) else (
        pause
    )
)
if "!TARGET_RESOLVED!"=="0" if "!CLI_AUTO!"=="1" (
    call :AutoMountTrueEsp 1
    if "!ESP_PICK_OK!"=="1" set "TARGET_RESOLVED=1"
)
if "!TARGET_RESOLVED!"=="0" (
    if "!IS_WINPE!"=="1" (
        call :StartupTargetWizard
        if "!WIZ_EXIT!"=="1" goto :CleanupAndExit
    ) else (
        set "IS_OFFLINE=0"
        set "NVRAM_ONLY=0"
        set "STORE_PATH="
        set "STORE_VGUID="
    )
)

rem --- Initialize persistent backup directory (allows writable FAT32 USB, excludes TRUE-ESP/VTOYEFI) ---
echo [..] Scanning volumes for a safe backup directory (diskpart may take a while)...
call :InitBackupDir
echo [OK] Backup directory: !BACKUP_DIR!

echo [..] Loading BCD data (bcdedit / registry hive)...
call :LoadBcdData
echo [OK] BCD load finished (Status=!LOAD_STATUS!, Menu=!MENU_COUNT!, UEFI=!FW_COUNT!, Total=!E_COUNT!).
goto :MainMenu

rem ============================================================================
rem  INITIALIZATION, BACKUP DIRECTORY & SYSTEM HELPERS
rem ============================================================================
:ResolveSysExe
set "RSE_EXE=%~1"
set "RSE_OUT=%~2"
set "%RSE_OUT%="
if exist "%SystemRoot%\Sysnative\%RSE_EXE%" (
    set "%RSE_OUT%=%SystemRoot%\Sysnative\%RSE_EXE%"
    exit /b 0
)
if exist "%SystemRoot%\System32\%RSE_EXE%" (
    set "%RSE_OUT%=%SystemRoot%\System32\%RSE_EXE%"
    exit /b 0
)
exit /b 0

:InitBackupDir
set "BACKUP_DIR="
set "BACKUP_IS_RAM=0"

call :ScanDiskpartVolumes
echo [..] Volume scan done (!DPV_COUNT! FAT volume(s) found); checking mounted FAT volumes...
set "EXCL_DRVS=X"
for /l %%I in (1,1,!DPV_COUNT!) do (
    if defined DPV_LTR_%%I (
        if /i "!DPV_LBL_%%I!"=="VTOYEFI" (
            set "EXCL_DRVS=!EXCL_DRVS! !DPV_LTR_%%I!"
        ) else (
            call :InspectPartitionDetail "!DPV_NUM_%%I!" CHK_ESP IGN_A IGN_D
            if "!CHK_ESP!"=="1" set "EXCL_DRVS=!EXCL_DRVS! !DPV_LTR_%%I!"
        )
    )
)
if defined STORE_PATH if "!STORE_PATH:~1,1!"==":" (
    set "EXCL_DRVS=!EXCL_DRVS! !STORE_PATH:~0,1!"
)
if defined AUTO_MOUNT_LIST (
    for %%P in (!AUTO_MOUNT_LIST!) do (
        for /f "tokens=2 delims=|" %%L in ("%%P") do (
            set "EXCL_DRVS=!EXCL_DRVS! %%L"
        )
    )
)

rem 0. Try CLI /backup path if provided
if defined CLI_BACKUP (
    call :HasBangInVar CLI_BACKUP CBK_BANG
    if "!CBK_BANG!"=="0" (
        set "CLI_BAK_TMP=!CLI_BACKUP!"
        call :StripQuotes CLI_BAK_TMP
        call :TrimSpaces CLI_BAK_TMP CLI_BAK_TMP
        if defined CLI_BAK_TMP if not "!CLI_BAK_TMP:~0,2!"=="\\" if "!CLI_BAK_TMP:~1,2!"==":\" (
            set "CBK_L=!CLI_BAK_TMP:~0,1!"
            call :IsDriveExcluded "!CBK_L!" IS_EX
            if "!IS_EX!"=="0" (
                call :TrySetBackupDir "!CLI_BAK_TMP!"
            )
        )
    )
    if not defined BACKUP_DIR (
        call :LogLine "[Warning] CLI /backup path rejected or unwritable: !CLI_BACKUP!"
    )
    set "CLI_BACKUP="
)

rem 1. Prefer script directory if not on X:, not UNC, not excluded TRUE-ESP/VTOYEFI/source, and writable
set "SCR_DIR=%~dp0"
if "!SCR_DIR:~-1!"=="\" set "SCR_DIR=!SCR_DIR:~0,-1!"
if not defined BACKUP_DIR if not "!SCR_DIR:~0,2!"=="\\" if "!SCR_DIR:~1,1!"==":" (
    set "SCR_LTR=!SCR_DIR:~0,1!"
    call :IsDriveExcluded "!SCR_LTR!" IS_EX
    if "!IS_EX!"=="0" (
        call :TrySetBackupDir "!SCR_DIR!\BCD_PE_Backup"
    )
)

rem 2. If not WinPE, try %ProgramData%\BCD_UEFI_Editor\AutoBackup
if not defined BACKUP_DIR if "!IS_WINPE!"=="0" if defined ProgramData (
    call :TrySetBackupDir "%ProgramData%\BCD_UEFI_Editor\AutoBackup"
)

rem 3. Scan mounted non-excluded drives D..Z, C (includes writable FAT32 rescue USB drives)
if not defined BACKUP_DIR (
    for %%D in (D E F G H I J K L M N O P Q R S T U V W Y Z C) do (
        if not defined BACKUP_DIR if exist "%%D:\" (
            call :IsDriveExcluded "%%D" IS_EX
            if "!IS_EX!"=="0" (
                call :TrySetBackupDir "%%D:\BCD_PE_Backup"
            )
        )
    )
)

rem 4. Allow target offline store drive (if non-X) as fallback before RAMDisk
if not defined BACKUP_DIR if defined STORE_PATH if "!STORE_PATH:~1,1!"==":" (
    set "ST_LTR=!STORE_PATH:~0,1!"
    if /i not "!ST_LTR!"=="X" (
        call :TrySetBackupDir "!ST_LTR!:\BCD_PE_Backup"
    )
)

rem 5. Last resort: RAMDisk temporary folder (lost on reboot)
if not defined BACKUP_DIR (
    set "BACKUP_DIR=!WORKDIR!\BCD_PE_Backup"
    if not exist "!BACKUP_DIR!" mkdir "!BACKUP_DIR!" >nul 2>&1
    set "BACKUP_IS_RAM=1"
)
call :LogLine "[BackupDir] !BACKUP_DIR! (RamDisk=!BACKUP_IS_RAM!)"
exit /b 0

:PromptChangeBackupDir
echo.
echo  Current Backup Directory: !BACKUP_DIR!
echo  Enter a writable directory path on a persistent disk (e.g. D:\BCD_PE_Backup)
set "NEW_BDIR="
call :ReadInput NEW_BDIR " New backup folder (blank=cancel): "
if "!EOF_HIT!"=="1" exit /b 1
call :HasBangInVar NEW_BDIR NBD_BANG
if not "!NBD_BANG!"=="0" (
    echo [ERROR] Path cannot contain exclamation mark ^^! (or validation failed).
    pause
    exit /b 1
)
call :StripQuotes NEW_BDIR
call :TrimSpaces NEW_BDIR NEW_BDIR
if not defined NEW_BDIR exit /b 1
if "!NEW_BDIR:~0,2!"=="\\" (
    echo [ERROR] UNC network paths are not allowed.
    pause
    exit /b 1
)
if not "!NEW_BDIR:~1,2!"==":\" (
    echo [ERROR] Please enter an absolute drive path (e.g. D:\BCD_PE_Backup).
    pause
    exit /b 1
)
if /i "!NEW_BDIR:~0,2!"=="X:" (
    echo [WARN] Drive X: is the WinPE RAMDisk and will be erased on reboot.
)
set "PREV_BDIR=!BACKUP_DIR!"
set "PREV_BRAM=!BACKUP_IS_RAM!"
set "BACKUP_DIR="
set "BACKUP_IS_RAM=0"
call :TrySetBackupDir "!NEW_BDIR!"
if defined BACKUP_DIR (
    if /i "!BACKUP_DIR:~0,2!"=="X:" set "BACKUP_IS_RAM=1"
    echo [OK] Backup directory changed to: !BACKUP_DIR!
    call :LogLine "[BackupDir] User changed backup folder to !BACKUP_DIR!"
    pause
    exit /b 0
)
set "BACKUP_DIR=!PREV_BDIR!"
set "BACKUP_IS_RAM=!PREV_BRAM!"
echo [ERROR] Directory is read-only, low on free space (<5 MB), or invalid: !NEW_BDIR!
pause
exit /b 1

:IsDriveExcluded
set "IDE_L=%~1"
set "%~2=0"
for %%E in (!EXCL_DRVS!) do (
    if /i "%%E"=="!IDE_L!" (
        set "%~2=1"
        exit /b 0
    )
)
exit /b 0

:TrySetBackupDir
set "TSB_CAND=%~1"
set "TSB_DRV=!TSB_CAND:~0,2!"
if not "!TSB_DRV:~1,1!"==":" exit /b 1

rem Locale-independent free space check on last line of dir /-c (~5 MB minimum; skips 0-byte ISOs)
set "FREE_OK=0"
set "DIR_LAST="
for /f usebackq^ delims^=^ eol^= %%A in (`dir /-c "!TSB_DRV!\" 2^>nul`) do (
    set "DIR_LAST=%%A"
)
if defined DIR_LAST (
    set "DIR_SAFE=!DIR_LAST:(= !"
    set "DIR_SAFE=!DIR_SAFE:)= !"
    set "DIR_SAFE=!DIR_SAFE:"= !"
    set "DIR_SAFE=!DIR_SAFE:&= !"
    set "DIR_SAFE=!DIR_SAFE:|= !"
    set "DIR_SAFE=!DIR_SAFE:<= !"
    set "DIR_SAFE=!DIR_SAFE:>= !"
    set "DIR_SAFE=!DIR_SAFE:^= !"
    set "MAX_DIG_TOK="
    for %%T in (!DIR_SAFE!) do (
        set "TOK_C=%%T"
        call :IsAllDigits "!TOK_C!" T_DIG
        if "!T_DIG!"=="1" set "MAX_DIG_TOK=!TOK_C!"
    )
    if defined MAX_DIG_TOK (
        call :StripLeadingZeros MAX_DIG_TOK
        if not "!MAX_DIG_TOK:~7,1!"=="" (
            set "FREE_OK=1"
        ) else if not "!MAX_DIG_TOK:~6,1!"=="" (
            if !MAX_DIG_TOK! GEQ 5000000 set "FREE_OK=1"
        )
    ) else (
        set "FREE_OK=0"
    )
)
if "!FREE_OK!"=="0" exit /b 1

if not exist "!TSB_CAND!" mkdir "!TSB_CAND!" >nul 2>&1
if not exist "!TSB_CAND!" exit /b 1

rem Zero-findstr ReparsePoint / Junction check
set "IS_RP=0"
for %%P in ("!TSB_CAND!") do (
    set "TSB_PAR=%%~dpP"
    set "TSB_NAM=%%~nxP"
)
if defined TSB_PAR if defined TSB_NAM (
    for /f usebackq^ delims^=^ eol^= %%J in (`dir /al /b "!TSB_PAR!" 2^>nul`) do (
        if /i "%%J"=="!TSB_NAM!" set "IS_RP=1"
    )
)
if "!IS_RP!"=="1" (
    call :LogLine "[Security] Rejected ReparsePoint backup path: !TSB_CAND!"
    exit /b 1
)

set "TSB_PRB=!TSB_CAND!\.write_probe_!RANDOM!"
>"!TSB_PRB!" echo probe 2>nul
if exist "!TSB_PRB!" (
    del /f /q "!TSB_PRB!" >nul 2>&1
    set "BACKUP_DIR=!TSB_CAND!"
    exit /b 0
)
exit /b 1

:CheckBitLocker
set "BITLOCKER_ON=0"
set "BL_STATE=UNKNOWN"
set "BL_DETAIL=Unknown"
if not defined MANAGEBDE (
    set "BL_DETAIL=Unknown (manage-bde N/A)"
    exit /b 0
)
"!MANAGEBDE!" -status >"!WORKDIR!\bde_out.txt" 2>&1
if errorlevel 1 (
    set "BL_DETAIL=Unknown (Query Failed)"
    exit /b 0
)

set "BL_VOL_SEEN=0"
set "BL_ON_CNT=0"
set "BL_LOCK_CNT=0"
set "BL_SUSP_CNT=0"
set "BL_OFF_CNT=0"
set "BL_NO_VOL=0"
set "BL_CIPHER_HIT=0"
set "CUR_BL_PROT=UNK"
set "CUR_BL_LOCK=UNK"
set "CUR_BL_CONV=UNK"

for /f usebackq^ delims^=^ eol^= %%L in ("!WORKDIR!\bde_out.txt") do (
    set "BDE_LN=%%L"
    call :ParseBdeLine
)
if !BL_VOL_SEEN! GTR 0 call :CommitBdeVol

if !BL_LOCK_CNT! GTR 0 (
    set "BITLOCKER_ON=1"
    set "BL_STATE=ON"
    set "BL_DETAIL=ACTIVE (!BL_ON_CNT! On, !BL_LOCK_CNT! Locked)"
    call :LogLine "[Warning] BitLocker locked/active volumes detected (!BL_DETAIL!)."
    exit /b 0
)
if !BL_ON_CNT! GTR 0 (
    set "BITLOCKER_ON=1"
    set "BL_STATE=ON"
    set "BL_DETAIL=ACTIVE (!BL_ON_CNT! On)"
    call :LogLine "[Warning] BitLocker protection active (!BL_DETAIL!)."
    exit /b 0
)
if !BL_SUSP_CNT! GTR 0 (
    set "BITLOCKER_ON=1"
    set "BL_STATE=SUSPENDED"
    set "BL_DETAIL=SUSPENDED (!BL_SUSP_CNT! Vol)"
    call :LogLine "[Warning] BitLocker suspended volume detected."
    exit /b 0
)
set /a BL_ACCOUNTED=!BL_ON_CNT!+!BL_LOCK_CNT!+!BL_SUSP_CNT!+!BL_OFF_CNT!
if !BL_OFF_CNT! GTR 0 if !BL_ACCOUNTED! GEQ !BL_VOL_SEEN! (
    set "BITLOCKER_ON=0"
    set "BL_STATE=OFF"
    set "BL_DETAIL=Not Detected"
    exit /b 0
)
if "!BL_NO_VOL!"=="1" (
    set "BITLOCKER_ON=0"
    set "BL_STATE=OFF"
    set "BL_DETAIL=Not Detected"
    exit /b 0
)
if "!BL_CIPHER_HIT!"=="1" (
    set "BITLOCKER_ON=1"
    set "BL_STATE=ON"
    set "BL_DETAIL=ACTIVE (Encrypted Vol Detected)"
    call :LogLine "[Warning] BitLocker encryption algorithm signature detected in localized output."
    exit /b 0
)
set "BL_STATE=UNKNOWN"
set "BL_DETAIL=Unknown (Check Manually)"
call :LogLine "[Info] manage-bde output unrecognized; BitLocker state is Unknown."
exit /b 0

:ParseBdeLine
if not defined BDE_LN exit /b 0
call :TrimSpaces BDE_LN BDE_T
if not defined BDE_T exit /b 0

if /i not "!BDE_T!"=="!BDE_T:No volumes=!" (
    set "BL_NO_VOL=1"
    exit /b 0
)
if /i not "!BDE_T!"=="!BDE_T:XTS-AES=!" set "BL_CIPHER_HIT=1"
if /i not "!BDE_T!"=="!BDE_T:AES 128=!" set "BL_CIPHER_HIT=1"
if /i not "!BDE_T!"=="!BDE_T:AES 256=!" set "BL_CIPHER_HIT=1"
if /i not "!BDE_T!"=="!BDE_T:AES-CBC=!" set "BL_CIPHER_HIT=1"

if /i "!BDE_T:~0,7!"=="Volume " (
    if !BL_VOL_SEEN! GTR 0 call :CommitBdeVol
    set /a BL_VOL_SEEN+=1
    set "CUR_BL_PROT=UNK"
    set "CUR_BL_LOCK=UNK"
    set "CUR_BL_CONV=UNK"
    exit /b 0
)
if !BL_VOL_SEEN! EQU 0 exit /b 0

if /i "!BDE_T:~0,18!"=="Protection Status:" (
    set "PV_RAW=!BDE_T:~18!"
    call :TrimSpaces PV_RAW PV_TRIM
    if /i "!PV_TRIM!"=="Protection On" set "CUR_BL_PROT=ON"
    if /i "!PV_TRIM!"=="Protection Off" set "CUR_BL_PROT=OFF"
    exit /b 0
)
if /i "!BDE_T:~0,12!"=="Lock Status:" (
    set "LV_RAW=!BDE_T:~12!"
    call :TrimSpaces LV_RAW LV_TRIM
    if /i "!LV_TRIM!"=="Locked" set "CUR_BL_LOCK=LOCKED"
    if /i "!LV_TRIM!"=="Unlocked" set "CUR_BL_LOCK=UNLOCKED"
    exit /b 0
)
if /i "!BDE_T:~0,18!"=="Conversion Status:" (
    set "CV_RAW=!BDE_T:~18!"
    call :TrimSpaces CV_RAW CV_TRIM
    if /i "!CV_TRIM!"=="Fully Encrypted" set "CUR_BL_CONV=ENC"
    if /i "!CV_TRIM!"=="Used Space Only Encrypted" set "CUR_BL_CONV=ENC"
    if /i "!CV_TRIM!"=="Encryption in Progress" set "CUR_BL_CONV=ENC"
    if /i "!CV_TRIM!"=="Fully Decrypted" set "CUR_BL_CONV=DEC"
    exit /b 0
)
exit /b 0

:CommitBdeVol
if "!CUR_BL_LOCK!"=="LOCKED" (
    set /a BL_LOCK_CNT+=1
) else if "!CUR_BL_PROT!"=="ON" (
    set /a BL_ON_CNT+=1
) else if "!CUR_BL_CONV!"=="ENC" if "!CUR_BL_PROT!"=="OFF" (
    set /a BL_SUSP_CNT+=1
) else if "!CUR_BL_PROT!"=="OFF" (
    set /a BL_OFF_CNT+=1
)
exit /b 0

rem ============================================================================
rem  WINPE SMART STARTUP TARGET WIZARD ([A] / [Q] / [U] + VOLUME IDENTITY)
rem ============================================================================
:StartupTargetWizard
set "WIZ_EXIT=0"
:StartupWizardLoop
cls
echo ================================================================================
echo  BCD / UEFI Boot Menu Editor [WinPE Console Edition !APP_VER!]
echo  Project: !REPO_URL!
echo ================================================================================
echo  Env: WinPE [!FW_MODE_TXT!]   ^|   BitLocker: !BL_DETAIL!
echo  [!LIT_BANG!] WinPE booted from RAMDisk (X:). Select your hard disk BCD below so you
echo      do NOT accidentally edit the temporary WinPE boot menu on X:.
echo --------------------------------------------------------------------------------
echo  Scanning drives and partitions (excluding X:)...

for /l %%I in (1,1,52) do (
    set "BCD_CAND_%%I="
    set "BCD_CAND_ST_%%I="
    set "BCD_CAND_VG_%%I="
    set "BCD_CAND_INFO_%%I="
)
set "CAND_CNT=0"
set "SEEN_VGUIDS="

for %%D in (A B C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
    if exist "%%D:\" (
        call :GetVolumeIdentity "%%D" V_LBL V_GUID V_INFO
        set "IS_DUP_VG=0"
        if defined V_GUID if defined SEEN_VGUIDS (
            for %%G in (!SEEN_VGUIDS!) do (
                if /i "%%G"=="!V_GUID!" set "IS_DUP_VG=1"
            )
        )
        if "!IS_DUP_VG!"=="0" (
            if defined V_GUID set "SEEN_VGUIDS=!SEEN_VGUIDS! !V_GUID!"
            if exist "%%D:\EFI\Microsoft\Boot\BCD" (
                set /a CAND_CNT+=1
                set "BCD_CAND_!CAND_CNT!=%%D:\EFI\Microsoft\Boot\BCD"
                set "BCD_CAND_VG_!CAND_CNT!=!V_GUID!"
                set "BCD_CAND_INFO_!CAND_CNT!=!V_INFO!"
                "!BCDEDIT!" /store "%%D:\EFI\Microsoft\Boot\BCD" /enum all /v >nul 2>&1
                if errorlevel 1 (
                    set "BCD_CAND_ST_!CAND_CNT!=UNREADABLE/CORRUPT"
                ) else (
                    set "BCD_CAND_ST_!CAND_CNT!=VALID"
                )
            )
            if exist "%%D:\Boot\BCD" (
                set /a CAND_CNT+=1
                set "BCD_CAND_!CAND_CNT!=%%D:\Boot\BCD"
                set "BCD_CAND_VG_!CAND_CNT!=!V_GUID!"
                set "BCD_CAND_INFO_!CAND_CNT!=!V_INFO!"
                "!BCDEDIT!" /store "%%D:\Boot\BCD" /enum all /v >nul 2>&1
                if errorlevel 1 (
                    set "BCD_CAND_ST_!CAND_CNT!=UNREADABLE/CORRUPT"
                ) else (
                    set "BCD_CAND_ST_!CAND_CNT!=VALID"
                )
            )
        )
    )
)

rem --- Also scan unlettered [TRUE-ESP] partitions so user sees them immediately ---
call :ScanDiskpartVolumes
for /l %%I in (1,1,40) do (
    set "HESP_DPIDX_%%I="
    set "HESP_DSK_%%I="
)
set "HESP_CNT=0"
for /l %%I in (1,1,!DPV_COUNT!) do (
    if not defined DPV_LTR_%%I (
        call :InspectPartitionDetail "!DPV_NUM_%%I!" H_IS_ESP IGN_HA H_DSK_STR
        if "!H_IS_ESP!"=="1" (
            set /a HESP_CNT+=1
            set "HESP_DPIDX_!HESP_CNT!=%%I"
            set "HESP_DSK_!HESP_CNT!=!H_DSK_STR!"
        )
    )
)

if !CAND_CNT! EQU 0 (
    echo   Mounted Disk BCDs : ^(None found yet^)
) else (
    echo   Mounted Disk BCDs :
    for /l %%I in (1,1,!CAND_CNT!) do (
        echo     [%%I] [!BCD_CAND_ST_%%I!] !BCD_CAND_%%I!  !BCD_CAND_INFO_%%I!
        if defined BCD_CAND_VG_%%I echo         VolumeGUID: !BCD_CAND_VG_%%I!
    )
)
if !HESP_CNT! GTR 0 (
    echo   Hidden GPT ESPs   :
    for /l %%I in (1,1,!HESP_CNT!) do (
        for %%K in (!HESP_DPIDX_%%I!) do (
            set "HL_S=!DPV_LBL_%%K!"
            if "!HL_S!"=="" set "HL_S=(No Label)"
            echo     * Volume !DPV_NUM_%%K! [TRUE-ESP] [Unlettered] !DPV_FS_%%K! !DPV_SZ_%%K! Label=!HL_S!
        )
        if defined HESP_DSK_%%I echo       !HESP_DSK_%%I!
    )
)
if "!FW_STATE!"=="BIOS" if !HESP_CNT! GTR 0 (
    echo   [MISMATCH] WinPE booted in Legacy BIOS mode, but disk has GPT [TRUE-ESP]^^!
    echo              UEFI NVRAM edits will be unavailable until booted in UEFI mode.
)
echo --------------------------------------------------------------------------------
if !HESP_CNT! GTR 0 echo   [A] Auto-Mount Internal [TRUE-ESP] ^& Load BCD
echo   [M] Browse ^& Mount Any FAT/FAT32 Volume (ESP / USB)
echo   [B] Enter Custom Offline BCD File Path
echo   [Q] Quick Boot Health Check (4-Line Diagnostic Summary)
if defined MANAGEBDE echo   [U] Unlock BitLocker-Encrypted Drive (48-Digit Recovery Key)
if "!IS_UEFI!"=="1" echo   [F] Manage Motherboard UEFI NVRAM Only ({fwbootmgr}, No Disk BCD)
echo   [R] Rebuild Boot Files via bcdboot Wizard (if disk BCD is missing/corrupt)
echo   [0] Exit
echo --------------------------------------------------------------------------------
set "W_OPT="
set "W_HINT="
if !HESP_CNT! GTR 0 set "W_HINT=!W_HINT!A, "
set "W_HINT=!W_HINT!M, B, Q, "
if defined MANAGEBDE set "W_HINT=!W_HINT!U, "
if "!IS_UEFI!"=="1" set "W_HINT=!W_HINT!F, "
set "W_HINT=!W_HINT!R, 0"
if !CAND_CNT! EQU 0 (
    call :ReadInput W_OPT " Select target [!W_HINT!]: "
) else (
    call :ReadInput W_OPT " Select target [1-!CAND_CNT!, !W_HINT!]: "
)
if "!EOF_HIT!"=="1" (
    set "WIZ_EXIT=1"
    exit /b 0
)
if "!W_OPT!"=="" goto :StartupWizardLoop
if "!W_OPT!"=="0" (
    set "WIZ_EXIT=1"
    exit /b 0
)
if /i "!W_OPT!"=="A" (
    call :AutoMountTrueEsp 0
    if "!ESP_PICK_OK!"=="1" exit /b 0
    goto :StartupWizardLoop
)
if /i "!W_OPT!"=="M" (
    call :AutoMountEspAndPickBcd
    if "!ESP_PICK_OK!"=="1" exit /b 0
    goto :StartupWizardLoop
)
if /i "!W_OPT!"=="B" (
    call :PromptOpenOfflineBcd
    if "!OFF_PICK_OK!"=="1" exit /b 0
    goto :StartupWizardLoop
)
if /i "!W_OPT!"=="Q" (
    call :QuickHealthCheck
    goto :StartupWizardLoop
)
if /i "!W_OPT!"=="U" if defined MANAGEBDE (
    call :UnlockBitLockerWizard
    goto :StartupWizardLoop
)
if /i "!W_OPT!"=="F" if "!IS_UEFI!"=="1" (
    set "IS_OFFLINE=1"
    set "NVRAM_ONLY=1"
    set "OFFLINE_IS_LIVE_ESP=0"
    set "STORE_PATH="
    set "STORE_VGUID="
    call :LogLine "[Mode] WinPE UEFI NVRAM-only mode selected."
    exit /b 0
)
if /i "!W_OPT!"=="R" (
    call :BcdbootRebuildWizard
    if "!BB_OK!"=="1" if defined STORE_PATH exit /b 0
    goto :StartupWizardLoop
)
call :ValidateIndex "!W_OPT!" !CAND_CNT! W_IDX
if defined W_IDX (
    for %%K in (!W_IDX!) do (
        set "PICK_ST=!BCD_CAND_ST_%%K!"
        set "PICK_PTH=!BCD_CAND_%%K!"
        set "PICK_VG=!BCD_CAND_VG_%%K!"
    )
    if not defined PICK_PTH (
        echo [ERROR] Invalid selection.
        pause
        goto :StartupWizardLoop
    )
    if not "!PICK_ST!"=="VALID" (
        echo [ERROR] Selected BCD store is unreadable or corrupt: !PICK_PTH!
        echo         Use [R] bcdboot Wizard or [B] Restore from backup instead.
        pause
        goto :StartupWizardLoop
    )
    set "STORE_PATH=!PICK_PTH!"
    set "STORE_VGUID=!PICK_VG!"
    set "IS_OFFLINE=1"
    set "NVRAM_ONLY=0"
    set "OFFLINE_IS_LIVE_ESP=0"
    call :LogLine "[Mode] Selected disk BCD: !STORE_PATH! (!STORE_VGUID!)"
    exit /b 0
)
echo [ERROR] Invalid selection.
pause
goto :StartupWizardLoop

:AutoMountTrueEsp
rem %1=1 if silent /auto mode, 0 if interactive
set "AM_SILENT=%~1"
set "ESP_PICK_OK=0"
call :ScanDiskpartVolumes
if not "!DP_SCAN_OK!"=="1" (
    if not "!AM_SILENT!"=="1" (
        echo [ERROR] DiskPart volume scan failed.
        pause
    )
    exit /b 1
)
for /l %%I in (1,1,40) do (
    set "TESP_DP_%%I="
    set "TESP_DSK_%%I="
)
set "TESP_CNT=0"
for /l %%I in (1,1,!DPV_COUNT!) do (
    if not defined DPV_LTR_%%I (
        call :InspectPartitionDetail "!DPV_NUM_%%I!" T_IS_ESP IGN_A T_DSK_S
        if "!T_IS_ESP!"=="1" (
            set /a TESP_CNT+=1
            set "TESP_DP_!TESP_CNT!=%%I"
            set "TESP_DSK_!TESP_CNT!=!T_DSK_S!"
        )
    )
)
if !TESP_CNT! EQU 0 (
    if not "!AM_SILENT!"=="1" (
        echo [INFO] No unlettered GPT [TRUE-ESP] partition found. Try [M] to inspect all FAT volumes.
        pause
    )
    exit /b 1
)
set "PICK_T_DP="
if !TESP_CNT! EQU 1 (
    set "PICK_T_DP=!TESP_DP_1!"
) else (
    if "!AM_SILENT!"=="1" exit /b 1
    echo.
    echo  Multiple unlettered [TRUE-ESP] partitions found:
    for /l %%I in (1,1,!TESP_CNT!) do (
        for %%K in (!TESP_DP_%%I!) do (
            echo   [%%I] Volume !DPV_NUM_%%K!  !DPV_FS_%%K!  !DPV_SZ_%%K!  !TESP_DSK_%%I!
        )
    )
    set "TE_SEL="
    call :ReadInput TE_SEL " Select [TRUE-ESP] [1-!TESP_CNT!] (blank=cancel): "
    if "!TE_SEL!"=="" exit /b 1
    call :ValidateIndex "!TE_SEL!" !TESP_CNT! TE_IDX
    if not defined TE_IDX (
        echo [ERROR] Invalid selection.
        pause
        exit /b 1
    )
    for %%K in (!TE_IDX!) do set "PICK_T_DP=!TESP_DP_%%K!"
)
for %%K in (!PICK_T_DP!) do set "PICK_VNUM=!DPV_NUM_%%K!"
call :MountSessionEsp "!PICK_VNUM!" ESP_DRV ESP_VG
if not "!SESS_MNT_OK!"=="1" (
    if not "!AM_SILENT!"=="1" pause
    exit /b 1
)

if exist "!ESP_DRV!\EFI\Microsoft\Boot\BCD" (
    "!BCDEDIT!" /store "!ESP_DRV!\EFI\Microsoft\Boot\BCD" /enum all /v >nul 2>&1
    if not errorlevel 1 (
        set "STORE_PATH=!ESP_DRV!\EFI\Microsoft\Boot\BCD"
        set "STORE_VGUID=!ESP_VG!"
        set "IS_OFFLINE=1"
        set "NVRAM_ONLY=0"
        set "ESP_PICK_OK=1"
        call :DetectIfOfflineIsLiveEsp
        call :LogLine "[ESP] Auto-mounted TRUE-ESP and loaded !STORE_PATH!"
        exit /b 0
    )
)
if exist "!ESP_DRV!\Boot\BCD" (
    "!BCDEDIT!" /store "!ESP_DRV!\Boot\BCD" /enum all /v >nul 2>&1
    if not errorlevel 1 (
        set "STORE_PATH=!ESP_DRV!\Boot\BCD"
        set "STORE_VGUID=!ESP_VG!"
        set "IS_OFFLINE=1"
        set "NVRAM_ONLY=0"
        set "ESP_PICK_OK=1"
        call :DetectIfOfflineIsLiveEsp
        call :LogLine "[ESP] Auto-mounted TRUE-ESP and loaded !STORE_PATH!"
        exit /b 0
    )
)

rem No valid BCD found on the mounted ESP -> unmount ONLY this mount so any
rem previously session-mounted ESP (still in use) keeps its drive letter
call :UnmountOneSessionEsp "!PICK_VNUM!" "!ESP_DRV:~0,1!" "!ESP_VG!"
if not "!AM_SILENT!"=="1" (
    echo [WARN] Volume !PICK_VNUM! [TRUE-ESP] had no valid BCD file (drive letter unmounted).
    echo        Use [R] bcdboot Wizard to rebuild boot files onto this ESP.
    pause
)
exit /b 1

:QuickHealthCheck
cls
echo ================================================================================
echo  QUICK BOOT HEALTH CHECK (4-LINE SUMMARY)
echo ================================================================================
set "Q_WIN_CNT=0"
set "Q_HIB_CNT=0"
for %%D in (A B C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
    if exist "%%D:\Windows\System32\config\SYSTEM" (
        set /a Q_WIN_CNT+=1
        if exist "%%D:\hiberfil.sys" set /a Q_HIB_CNT+=1
    )
)
set "Q_NVRAM=Unavailable"
if "!IS_UEFI!"=="1" (
    "!BCDEDIT!" /enum {fwbootmgr} >nul 2>&1
    if not errorlevel 1 (
        set "Q_NVRAM=Accessible ({fwbootmgr} OK)"
    ) else (
        set "Q_NVRAM=Blocked / Unreadable"
    )
)
echo  1. Firmware   : !FW_MODE_TXT! (!FW_STATE!)
echo  2. ESP / BCD  : Mounted Disk BCDs=!CAND_CNT!  ^|  Hidden [TRUE-ESP]=!HESP_CNT!
echo  3. Windows    : !Q_WIN_CNT! OS drive(s) visible (Hibernated=!Q_HIB_CNT!)  ^|  BitLocker=!BL_DETAIL!
echo  4. UEFI NVRAM : !Q_NVRAM!
echo --------------------------------------------------------------------------------
if !CAND_CNT! GTR 0 (
    echo  Advice: Press [1] to open the detected disk BCD and inspect/repair boot entries.
) else if !HESP_CNT! GTR 0 (
    echo  Advice: Press [A] to auto-mount the hidden [TRUE-ESP] and load its BCD.
) else if "!BL_STATE!"=="ON" if !Q_WIN_CNT! EQU 0 (
    echo  Advice: BitLocker is active/locked. Press [U] to unlock your OS drive first.
) else (
    echo  Advice: No disk BCD found. Press [R] to run bcdboot Wizard and rebuild boot files.
)
echo ================================================================================
pause
exit /b 0

:UnlockBitLockerWizard
echo.
echo  [ UNLOCK BITLOCKER DRIVE ]
if not defined MANAGEBDE (
    echo [ERROR] manage-bde.exe is not available in this WinPE image.
    pause
    exit /b 1
)
set "UL_DRV="
call :ReadInput UL_DRV " Enter locked drive letter (A-Z, excluding X; blank=cancel): "
if "!EOF_HIT!"=="1" exit /b 1
if not defined UL_DRV exit /b 1
if "!UL_DRV:~1,1!"==":" if "!UL_DRV:~2,1!"=="" set "UL_DRV=!UL_DRV:~0,1!"
if not "!UL_DRV:~1,1!"=="" (
    echo [ERROR] Enter a single drive letter only (e.g. C).
    pause
    exit /b 1
)
set "UL_VALID=0"
for %%A in (A B C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
    if /i "!UL_DRV!"=="%%A" (
        set "UL_VALID=1"
        set "UL_DRV=%%A:"
    )
)
if not "!UL_VALID!"=="1" (
    echo [ERROR] Invalid or forbidden drive letter.
    pause
    exit /b 1
)
set "UL_KEY="
call :ReadInput UL_KEY " Enter 48-digit BitLocker recovery password (digits and hyphens only): "
if "!EOF_HIT!"=="1" exit /b 1
call :HasBangInVar UL_KEY UK_BANG
if not "!UK_BANG!"=="0" (
    echo [ERROR] Invalid recovery key format.
    pause
    exit /b 1
)
call :TrimSpaces UL_KEY UL_KEY
if not defined UL_KEY exit /b 1
set "UK_CHK=!UL_KEY!"
for %%C in (0 1 2 3 4 5 6 7 8 9 -) do set "UK_CHK=!UK_CHK:%%C=!"
if defined UK_CHK (
    echo [ERROR] Recovery key may contain only digits (0-9) and hyphens (-).
    pause
    exit /b 1
)
if "!UL_KEY:~47,1!"=="" (
    echo [ERROR] Recovery key is too short (must be 48 digits).
    pause
    exit /b 1
)
if not "!UL_KEY:~60,1!"=="" (
    echo [ERROR] Recovery key is too long.
    pause
    exit /b 1
)
"!MANAGEBDE!" -unlock !UL_DRV! -RecoveryPassword !UL_KEY! >"!CMD_OUT!" 2>&1
if not errorlevel 1 (
    echo [OK] Drive !UL_DRV! unlocked successfully^^!
    call :LogLine "[BitLocker] Unlocked !UL_DRV!"
    call :CheckBitLocker
) else (
    echo [ERROR] Failed to unlock !UL_DRV!:
    type "!CMD_OUT!"
)
pause
exit /b 0

:AutoMountEspAndPickBcd
set "ESP_PICK_OK=0"
call :ScanDiskpartVolumes
if not "!DP_SCAN_OK!"=="1" (
    echo [ERROR] DiskPart volume scan failed.
    pause
    exit /b 1
)
if !DPV_COUNT! EQU 0 (
    echo [WARN] No FAT/FAT16/FAT32 partitions detected via diskpart.
    pause
    exit /b 1
)
echo.
echo  FAT/FAT16/FAT32 Partitions Found:
for /l %%I in (1,1,!DPV_COUNT!) do (
    set "M_TAG=[Unlettered]"
    if defined DPV_LTR_%%I set "M_TAG=[Mounted !DPV_LTR_%%I!:]"
    set "L_SHOW=!DPV_LBL_%%I!"
    if "!L_SHOW!"=="" set "L_SHOW=(No Label)"
    call :InspectPartitionDetail "!DPV_NUM_%%I!" AM_ESP IGN_A AM_DSK
    set "ETAG="
    if "!AM_ESP!"=="1" set "ETAG=[TRUE-ESP] "
    echo   [%%I] Volume !DPV_NUM_%%I!  !ETAG!!M_TAG!  Fs=!DPV_FS_%%I!  Size=!DPV_SZ_%%I!  Label=!L_SHOW!
    if defined AM_DSK echo       !AM_DSK!
)
if "!DPV_TRUNC!"=="1" echo  [NOTE] Volume list truncated at 40 entries.
set "ESP_SEL="
call :ReadInput ESP_SEL " Select volume to mount/inspect [1-!DPV_COUNT!] (blank=cancel): "
if "!EOF_HIT!"=="1" exit /b 1
if "!ESP_SEL!"=="" exit /b 1
call :ValidateIndex "!ESP_SEL!" !DPV_COUNT! E_VIDX
if not defined E_VIDX (
    echo [ERROR] Invalid volume number.
    pause
    exit /b 1
)
for %%K in (!E_VIDX!) do (
    set "PICK_VNUM=!DPV_NUM_%%K!"
    set "PICK_VLTR=!DPV_LTR_%%K!"
)
if defined PICK_VLTR (
    set "ESP_DRV=!PICK_VLTR!:"
    call :GetVolumeIdentity "!PICK_VLTR!" IGN_L ESP_VG IGN_I
) else (
    call :MountSessionEsp "!PICK_VNUM!" ESP_DRV ESP_VG
    if not "!SESS_MNT_OK!"=="1" (
        pause
        exit /b 1
    )
)
if exist "!ESP_DRV!\EFI\Microsoft\Boot\BCD" (
    "!BCDEDIT!" /store "!ESP_DRV!\EFI\Microsoft\Boot\BCD" /enum all /v >nul 2>&1
    if errorlevel 1 (
        echo [ERROR] Found !ESP_DRV!\EFI\Microsoft\Boot\BCD, but it is corrupt/unreadable.
        pause
        exit /b 1
    )
    set "STORE_PATH=!ESP_DRV!\EFI\Microsoft\Boot\BCD"
    set "STORE_VGUID=!ESP_VG!"
    set "IS_OFFLINE=1"
    set "NVRAM_ONLY=0"
    set "ESP_PICK_OK=1"
    call :DetectIfOfflineIsLiveEsp
    call :LogLine "[ESP] Loaded BCD from !STORE_PATH! (!STORE_VGUID!)"
    exit /b 0
)
if exist "!ESP_DRV!\Boot\BCD" (
    "!BCDEDIT!" /store "!ESP_DRV!\Boot\BCD" /enum all /v >nul 2>&1
    if errorlevel 1 (
        echo [ERROR] Found !ESP_DRV!\Boot\BCD, but it is corrupt/unreadable.
        pause
        exit /b 1
    )
    set "STORE_PATH=!ESP_DRV!\Boot\BCD"
    set "STORE_VGUID=!ESP_VG!"
    set "IS_OFFLINE=1"
    set "NVRAM_ONLY=0"
    set "ESP_PICK_OK=1"
    call :DetectIfOfflineIsLiveEsp
    call :LogLine "[ESP] Loaded BCD from !STORE_PATH! (!STORE_VGUID!)"
    exit /b 0
)
echo [WARN] Volume !PICK_VNUM! (!ESP_DRV!) was mounted, but no \EFI\Microsoft\Boot\BCD
echo        or \Boot\BCD file exists on it.
pause
exit /b 1

:PromptOpenOfflineBcd
set "OFF_PICK_OK=0"
set "CUSTOM_BCD="
call :ReadInput CUSTOM_BCD " Enter full path to BCD file (e.g. S:\EFI\Microsoft\Boot\BCD): "
if "!EOF_HIT!"=="1" exit /b 1
call :ValidateAndLoadOfflineBcd CUSTOM_BCD OFF_PICK_OK
if not "!OFF_PICK_OK!"=="1" (
    if defined CUSTOM_BCD pause
    exit /b 1
)
exit /b 0

:ValidateAndLoadOfflineBcd
set "VOB_VNAME=%~1"
set "%~2=0"
call :HasBangInVar !VOB_VNAME! CB_BANG
if not "!CB_BANG!"=="0" (
    echo [ERROR] Path cannot contain exclamation mark ^^! (or validation failed).
    exit /b 1
)
call :StripQuotes !VOB_VNAME!
call :TrimSpaces !VOB_VNAME! CUSTOM_BCD
if not defined CUSTOM_BCD exit /b 1

if "!CUSTOM_BCD:~0,2!"=="\\" (
    echo [BLOCKED] UNC network paths are not allowed for offline BCD stores.
    exit /b 1
)
if not "!CUSTOM_BCD:~1,2!"==":\" (
    echo [ERROR] Please specify an absolute drive path (e.g. S:\EFI\Microsoft\Boot\BCD).
    exit /b 1
)
if /i "!CUSTOM_BCD:~0,2!"=="X:" (
    echo [BLOCKED] Drive X: is the WinPE RAMDisk. Use "Switch to Live System BCD" if intended.
    exit /b 1
)
set "CB_I=0"
:CbWildLoop
set "CB_C=!CUSTOM_BCD:~%CB_I%,1!"
if defined CB_C (
    if "!CB_C!"=="*" (
        echo [ERROR] Path cannot contain wildcard *.
        exit /b 1
    )
    if "!CB_C!"=="?" (
        echo [ERROR] Path cannot contain wildcard ?.
        exit /b 1
    )
    set /a CB_I+=1
    goto :CbWildLoop
)
if not exist "!CUSTOM_BCD!" (
    echo [ERROR] File not found: "!CUSTOM_BCD!"
    exit /b 1
)
if exist "!CUSTOM_BCD!\*" (
    echo [ERROR] Path is a directory, not a file: "!CUSTOM_BCD!"
    exit /b 1
)
"!BCDEDIT!" /store "!CUSTOM_BCD!" /enum all /v >nul 2>&1
if errorlevel 1 (
    echo [ERROR] File is not a valid BCD store: "!CUSTOM_BCD!"
    exit /b 1
)
call :GetVolumeIdentity "!CUSTOM_BCD:~0,1!" IGN_L CUST_VG IGN_I
set "STORE_PATH=!CUSTOM_BCD!"
set "STORE_VGUID=!CUST_VG!"
set "IS_OFFLINE=1"
set "NVRAM_ONLY=0"
set "%~2=1"
call :DetectIfOfflineIsLiveEsp
call :LogLine "[Mode] Opened offline BCD: !STORE_PATH! (!STORE_VGUID!)"
exit /b 0

:DetectIfOfflineIsLiveEsp
set "OFFLINE_IS_LIVE_ESP=0"
if "!IS_WINPE!"=="1" exit /b 0
if not defined STORE_PATH exit /b 0
if /i not "!STORE_PATH:~2!"=="\EFI\Microsoft\Boot\BCD" if /i not "!STORE_PATH:~2!"=="\Boot\BCD" exit /b 0

if defined STORE_VGUID if defined MOUNTVOL (
    "!BCDEDIT!" /enum {bootmgr} /v >"!WORKDIR!\live_bm_chk.txt" 2>&1
    for /f "usebackq tokens=1,2" %%A in ("!WORKDIR!\live_bm_chk.txt") do (
        set "LBM_DEV=%%B"
        if /i "!LBM_DEV:~0,10!"=="partition=" (
            set "LBM_P=!LBM_DEV:~10!"
            if "!LBM_P:~1,1!"==":" (
                call :GetVolumeIdentity "!LBM_P:~0,1!" IGN_L LBM_VG IGN_I
                if /i "!LBM_VG!"=="!STORE_VGUID!" set "OFFLINE_IS_LIVE_ESP=1"
            )
        )
    )
)

if "!OFFLINE_IS_LIVE_ESP!"=="0" (
    "!BCDEDIT!" /enum {current} /v >"!WORKDIR!\live_cur_chk.txt" 2>&1
    if not errorlevel 1 (
        call :ExtractFirstGuidFromFile "!WORKDIR!\live_cur_chk.txt" LIVE_CUR_CHK
        if defined LIVE_CUR_CHK (
            "!BCDEDIT!" /store "!STORE_PATH!" /enum !LIVE_CUR_CHK! >nul 2>&1
            if not errorlevel 1 set "OFFLINE_IS_LIVE_ESP=1"
        )
    )
)

if "!OFFLINE_IS_LIVE_ESP!"=="1" (
    call :LogLine "[Warning] Offline BCD matches live system ESP; keeping live OS protections active."
)
exit /b 0

:GetVolumeIdentity
set "GVI_L=%~1"
set "%~2="
set "%~3="
set "%~4="
if not defined GVI_L exit /b 1

if defined MOUNTVOL (
    for /f usebackq^ delims^=^ eol^= %%V in (`""!MOUNTVOL!" !GVI_L!:\ /L 2^>nul"`) do (
        set "VG_RAW=%%V"
        call :ExtractUuidOnlyFromText VG_RAW VG_UUID
        if defined VG_UUID set "%~3=!VG_UUID!"
    )
)

>"!WORKDIR!\vol_out.txt" vol !GVI_L!: 2>nul
if exist "!WORKDIR!\vol_line1.txt" del /f /q "!WORKDIR!\vol_line1.txt" >nul 2>&1
set "VL_GOT="
setlocal DisableDelayedExpansion
set "V_F=%WORKDIR%\vol_out.txt"
set "V_L="
for /f usebackq^ delims^=^ eol^= %%A in ("%V_F%") do (
    if not defined V_L set "V_L=%%A"
)
if defined V_L >"%WORKDIR%\vol_line1.txt" set V_L 2>nul
endlocal
if exist "!WORKDIR!\vol_line1.txt" (
    for /f "usebackq tokens=1* delims==" %%A in ("!WORKDIR!\vol_line1.txt") do (
        if /i "%%A"=="V_L" set "VL_GOT=%%B"
    )
)
if defined VL_GOT (
    call :SanitizeDisplayStr VL_GOT 60
    if defined VL_GOT (
        set "%~2=!VL_GOT!"
        set "%~4=(!VL_GOT!)"
    )
)
exit /b 0

:GetScopeTag
set "GST_MODE=%~1"
if /i "!GST_MODE!"=="LIVEFW" (
    set "%~2=[MOTHERBOARD UEFI NVRAM]"
    exit /b 0
)
if /i "!GST_MODE!"=="BOTH" (
    set "%~2=[LIVE SYSTEM BCD + UEFI NVRAM]"
    exit /b 0
)
if "!IS_OFFLINE!"=="1" (
    if defined STORE_PATH (
        set "%~2=[OFFLINE STORE: !STORE_PATH!]"
    ) else (
        set "%~2=[OFFLINE STORE: UNSET]"
    )
    exit /b 0
)
set "%~2=[LIVE SYSTEM BCD]"
exit /b 0

rem ============================================================================
rem  HEADER & MAIN MENU
rem ============================================================================
:PrintHeader
echo ================================================================================
echo  BCD / UEFI Boot Menu Editor [WinPE Console Edition !APP_VER!]
echo  Project: !REPO_URL!
echo --------------------------------------------------------------------------------
set "ENV_TAG=Windows Admin CMD"
if "!IS_WINPE!"=="1" set "ENV_TAG=WinPE"
set "RO_TAG="
if "!READ_ONLY_MODE!"=="1" set "RO_TAG= [READ-ONLY]"
if "!FW_READ_ONLY!"=="1" set "RO_TAG=!RO_TAG! [NVRAM-RO]"
echo  Env    : !ENV_TAG! [!FW_MODE_TXT!]!RO_TAG!   ^|   BitLocker : !BL_DETAIL!
if "!NVRAM_ONLY!"=="1" (
    echo  Store  : UEFI NVRAM ONLY ({fwbootmgr} - No Disk BCD Loaded)
) else if "!IS_OFFLINE!"=="1" (
    set "LESP_TAG="
    if "!OFFLINE_IS_LIVE_ESP!"=="1" set "LESP_TAG= [LIVE-ESP]"
    echo  Store  : OFFLINE -^> !STORE_PATH!!LESP_TAG!
) else (
    echo  Store  : LIVE SYSTEM BCD
)
set "BAK_TAG="
if "!BACKUP_IS_RAM!"=="1" set "BAK_TAG= [RAMDISK - LOST ON REBOOT!LIT_BANG!]"
echo  Backup : !BACKUP_DIR!!BAK_TAG!
echo  Counts : Menu=!MENU_COUNT! ^| UEFI=!FW_COUNT! ^| Total=!E_COUNT! ^| Orphan=!ORP_COUNT! ^| Warn=!WARN_COUNT!
if "!READ_ONLY_MODE!"=="1" (
    echo  [^^!] READ-ONLY LOCK: Hive/BCD could not be loaded cleanly; write actions disabled.
)
if "!FW_READ_ONLY!"=="1" (
    echo  [^^!] NVRAM-RO: Localized {fwbootmgr} has multiple GUID lists; Menu 2 order locked.
)
if "!LOAD_STATUS!"=="FAILED" (
    echo  [^^!] LOAD FAILED: Could not read BCD store. Check Menu 7 Log or reload [R].
)
echo ================================================================================
exit /b 0

:MainMenu
if "!TMP_MNT_ACTIVE!"=="1" call :TempUnmountVolume
cls
call :PrintHeader
echo.
echo  [ MAIN MENU ]
echo   1. Boot Menu Order ^& Default ({bootmgr})
echo   2. UEFI Firmware Boot Order ({fwbootmgr})      [!FW_MODE_TXT!]
echo   3. All Entries, Smart Diagnosis, Clone ^& Delete
echo   4. Advanced Boot Parameters (Timeout / Locale / SafeBoot / TestSign)
echo   5. Backup, Restore ^& Diagnostic Report
echo   6. WinPE Rescue Tools (Switch/Mount BCD, Disk Map, bcdboot Rebuild)
echo   7. View / Export Session Command Log
echo   8. Reboot / Shutdown (UEFI BIOS / Normal / Power Off)
echo.
echo   R. Reload BCD Data        0. Exit
echo --------------------------------------------------------------------------------
set "M_OPT="
call :ReadInput M_OPT " Select option: "
if "!EOF_HIT!"=="1" (
    set "EXIT_CODE=2"
    goto :CleanupAndExit
)
if "!M_OPT!"=="0" goto :CleanupAndExit
if /i "!M_OPT!"=="R" (
    call :LoadBcdData
    goto :MainMenu
)
if "!M_OPT!"=="1" goto :Menu1_BootMenu
if "!M_OPT!"=="2" goto :Menu2_UefiFw
if "!M_OPT!"=="3" goto :Menu3_AllEntries
if "!M_OPT!"=="4" goto :Menu4_AdvParams
if "!M_OPT!"=="5" goto :Menu5_BackupRestore
if "!M_OPT!"=="6" goto :Menu6_WinPeRescue
if "!M_OPT!"=="7" goto :Menu7_ViewLog
if "!M_OPT!"=="8" goto :Menu8_Reboot
goto :MainMenu

rem ============================================================================
rem  MENU 1: BOOT MENU ORDER & DEFAULT ({bootmgr})
rem ============================================================================
:Menu1_BootMenu
cls
call :PrintHeader
echo  [ 1. BOOT MENU ORDER ^& DEFAULT ({bootmgr}) ]
echo --------------------------------------------------------------------------------
if "!NVRAM_ONLY!"=="1" (
    echo  [INFO] No disk BCD is loaded (NVRAM-only mode). Use Menu 6 to load a BCD.
    echo --------------------------------------------------------------------------------
    pause
    goto :MainMenu
)
if not "!LOAD_STATUS!"=="LOADED" (
    echo  [ERROR] BCD store is not loaded (Status=!LOAD_STATUS!). Reload [R] or check Menu 6.
    echo --------------------------------------------------------------------------------
    pause
    goto :MainMenu
)
if defined DEFAULT_ID (
    call :FindEntryById "!DEFAULT_ID!" D_CHK_IX STORE
    if !D_CHK_IX! EQU 0 echo  [WARN] Current {default} (!DEFAULT_ID!) is DANGLING (missing definition)^^!
)
if defined BOOTSEQ_ID (
    call :FindEntryById "!BOOTSEQ_ID!" B_CHK_IX STORE
    if !B_CHK_IX! EQU 0 echo  [WARN] Current bootsequence (!BOOTSEQ_ID!) is DANGLING (missing definition)^^!
)
if !MENU_COUNT! EQU 0 (
    echo  ^(No entries found in {bootmgr} displayorder.^)
) else (
    for /l %%I in (1,1,!MENU_COUNT!) do (
        set "MID=!MENU_ID_%%I!"
        call :FindEntryById "!MID!" EIX STORE
        set "MTAGS="
        if /i "!MID!"=="!DEFAULT_ID!" set "MTAGS=!MTAGS![DEF] "
        if "!IS_OFFLINE!"=="0" if /i "!MID!"=="!CURRENT_ID!" set "MTAGS=!MTAGS![CUR] "
        if "!OFFLINE_IS_LIVE_ESP!"=="1" if /i "!MID!"=="!CURRENT_ID!" set "MTAGS=!MTAGS![CUR] "
        if /i "!MID!"=="!BOOTSEQ_ID!" set "MTAGS=!MTAGS![NEXT] "
        if !EIX! GTR 0 (
            for %%K in (!EIX!) do (
                set "MDESC=!E_DESC_%%K!"
                set "MDIAG=!E_DIAG_%%K!"
                set "MDEV=!E_DEV_%%K!"
                set "MPTH=!E_PATH_%%K!"
            )
        ) else (
            set "MDESC=(Orphaned / Missing Definition)"
            set "MDIAG=ORPHAN"
            set "MDEV="
            set "MPTH="
        )
        call :PadRight "%%I" 3 PNUM
        call :PadRight "!MDIAG!" 13 PDIAG
        echo  !PNUM! !PDIAG! !MTAGS!!MDESC!
        if defined MPTH (
            echo                    ^> !MDEV! !MPTH!  ^|  !MID!
        ) else (
            echo                    ^> !MID!
        )
    )
)
echo --------------------------------------------------------------------------------
echo  Actions:
echo   [1] Move Top ^& Set Default          [5] Clear Next Boot Override
echo   [2] Reorder Boot Menu               [6] Rename Entry
echo   [3] Set as Default Boot Entry       [7] Hide from Boot Menu (Keep Entry)
echo   [4] Set Next Boot Only              [V] View Raw Entry Details
echo   [0] Back to Main Menu
echo --------------------------------------------------------------------------------
set "S_OPT="
call :ReadInput S_OPT " Select action: "
if "!EOF_HIT!"=="1" (
    set "EXIT_CODE=2"
    goto :CleanupAndExit
)
if "!S_OPT!"=="0" goto :MainMenu
if /i "!S_OPT!"=="V" (
    call :PromptSelectFromList MENU !MENU_COUNT! SEL_ID SEL_NAME
    if defined SEL_ID call :ShowRawById "!SEL_ID!" STORE
    goto :Menu1_BootMenu
)
if "!READ_ONLY_MODE!"=="1" (
    echo [BLOCKED] Read-only mode active; write actions disabled.
    pause
    goto :Menu1_BootMenu
)
if "!S_OPT!"=="1" goto :M1_TopAndDefault
if "!S_OPT!"=="2" goto :M1_Reorder
if "!S_OPT!"=="3" goto :M1_SetDefault
if "!S_OPT!"=="4" goto :M1_BootSeq
if "!S_OPT!"=="5" goto :M1_ClearBootSeq
if "!S_OPT!"=="6" goto :M1_Rename
if "!S_OPT!"=="7" goto :M1_Hide
goto :Menu1_BootMenu

:M1_TopAndDefault
call :PromptSelectFromList MENU !MENU_COUNT! TID TNAME
if not defined TID goto :Menu1_BootMenu
call :RevalidateBeforeWrite "!TID!" STORE REV_OK
if not "!REV_OK!"=="1" goto :Menu1_BootMenu
call :IsProtectedGuid "!TID!" IS_PROT
if "!IS_PROT!"=="1" (
    echo [WARN] System reserved containers cannot be set as default.
    pause
    goto :Menu1_BootMenu
)
call :CheckDefaultWarnings "!TID!" "!TNAME!" DEF_OK
if not "!DEF_OK!"=="1" goto :Menu1_BootMenu
call :GetScopeTag STORE SC_TAG
set "TD_ANS="
call :ReadInput TD_ANS " !SC_TAG! Move [!TNAME!] to #1 and set as default? [Y/N]: "
if /i not "!TD_ANS!"=="Y" goto :Menu1_BootMenu

call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu1_BootMenu
call :RunBcd /displayorder !TID! /addfirst
if not "!LAST_RC!"=="0" (
    echo [ERROR] Failed to move entry to top:
    type "!CMD_OUT!"
    pause
    goto :Menu1_BootMenu
)
set "MADE_CHANGES=1"
call :RunBcd /default !TID!
if "!LAST_RC!"=="0" (
    echo [OK] Moved "!TNAME!" to #1 and set as default.
) else (
    echo [PARTIAL] Moved "!TNAME!" to #1, but failed to set {default}:
    type "!CMD_OUT!"
)
call :LoadBcdData
pause
goto :Menu1_BootMenu

:M1_Reorder
if !MENU_COUNT! LSS 2 (
    echo [INFO] At least 2 entries are required to reorder.
    pause
    goto :Menu1_BootMenu
)
echo.
echo  Enter new order as space-separated numbers (e.g. 2 1 3)
echo  or type M to move a single entry (Top / Up / Down / Bottom):
set "RO_IN="
call :ReadInput RO_IN " New order or M (blank=cancel): "
if "!RO_IN!"=="" goto :Menu1_BootMenu
if /i "!RO_IN!"=="M" (
    call :SingleMoveReorder MENU !MENU_COUNT!
    goto :Menu1_BootMenu
)
call :ApplyCustomSequenceOrder MENU !MENU_COUNT! RO_IN
goto :Menu1_BootMenu

:M1_SetDefault
call :PromptSelectFromList MENU !MENU_COUNT! TID TNAME
if not defined TID goto :Menu1_BootMenu
call :RevalidateBeforeWrite "!TID!" STORE REV_OK
if not "!REV_OK!"=="1" goto :Menu1_BootMenu
call :IsProtectedGuid "!TID!" IS_PROT
if "!IS_PROT!"=="1" (
    echo [WARN] System reserved containers cannot be set as default.
    pause
    goto :Menu1_BootMenu
)
call :CheckDefaultWarnings "!TID!" "!TNAME!" DEF_OK
if not "!DEF_OK!"=="1" goto :Menu1_BootMenu
call :GetScopeTag STORE SC_TAG
set "DF_ANS="
call :ReadInput DF_ANS " !SC_TAG! Set [!TNAME!] as default boot entry? [Y/N]: "
if /i not "!DF_ANS!"=="Y" goto :Menu1_BootMenu
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu1_BootMenu
call :RunBcd /default !TID!
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Set "!TNAME!" as default boot entry.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to set default:
    type "!CMD_OUT!"
)
pause
goto :Menu1_BootMenu

:M1_BootSeq
call :PromptSelectFromList MENU !MENU_COUNT! TID TNAME
if not defined TID goto :Menu1_BootMenu
call :RevalidateBeforeWrite "!TID!" STORE REV_OK
if not "!REV_OK!"=="1" goto :Menu1_BootMenu
call :IsProtectedGuid "!TID!" IS_PROT
if "!IS_PROT!"=="1" (
    echo [WARN] System reserved containers cannot be set as next-boot target.
    pause
    goto :Menu1_BootMenu
)
call :CheckDefaultWarnings "!TID!" "!TNAME!" SEQ_OK
if not "!SEQ_OK!"=="1" goto :Menu1_BootMenu
call :GetScopeTag STORE SC_TAG
if defined BOOTSEQ_ID if /i not "!BOOTSEQ_ID!"=="!TID!" (
    set "OV_ANS="
    call :ReadInput OV_ANS " !SC_TAG! Next-boot is already !BOOTSEQ_ID!. Overwrite with [!TNAME!]? [Y/N]: "
    if /i not "!OV_ANS!"=="Y" goto :Menu1_BootMenu
)
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu1_BootMenu
call :RunBcd /bootsequence !TID!
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Scheduled "!TNAME!" for next boot only.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to set bootsequence:
    type "!CMD_OUT!"
)
pause
goto :Menu1_BootMenu

:M1_ClearBootSeq
if not defined BOOTSEQ_ID (
    echo [INFO] No next-boot override is currently scheduled.
    pause
    goto :Menu1_BootMenu
)
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu1_BootMenu
call :RunBcd /deletevalue {bootmgr} bootsequence
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Cleared next-boot override.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to clear bootsequence:
    type "!CMD_OUT!"
)
pause
goto :Menu1_BootMenu

:M1_Rename
call :PromptSelectFromList MENU !MENU_COUNT! TID TNAME
if not defined TID goto :Menu1_BootMenu
call :DoRenameEntry "!TID!" STORE
goto :Menu1_BootMenu

:M1_Hide
if !MENU_COUNT! LEQ 1 (
    echo [WARN] At least one entry must remain in the Boot Menu.
    pause
    goto :Menu1_BootMenu
)
call :PromptSelectFromList MENU !MENU_COUNT! TID TNAME
if not defined TID goto :Menu1_BootMenu
call :RevalidateBeforeWrite "!TID!" STORE REV_OK
if not "!REV_OK!"=="1" goto :Menu1_BootMenu
set "WAS_DEF=0"
if /i "!TID!"=="!DEFAULT_ID!" set "WAS_DEF=1"

call :GetScopeTag STORE SC_TAG
call :CheckBootPathRisks "!TID!" HIDEMENU STORE
if !RISK_COUNT! GTR 0 (
    call :ConfirmTripleDanger "!SC_TAG! Hide from Boot Menu (keep entry)" "!TNAME!" "!TID!" 0
    if not "!TRIPLE_OK!"=="1" goto :Menu1_BootMenu
) else (
    set "HM_ANS="
    call :ReadInput HM_ANS " !SC_TAG! Hide [!TNAME!] from Boot Menu (entry kept in BCD)? [Y/N]: "
    if /i not "!HM_ANS!"=="Y" goto :Menu1_BootMenu
)
call :AutoBackup TX_HIDE
if not "!BAK_OK!"=="1" (
    set "HB_ANS="
    call :ReadInput HB_ANS " [WARN] Auto-backup failed before hiding^^! Continue anyway? [Y/N]: "
    if /i not "!HB_ANS!"=="Y" goto :Menu1_BootMenu
)

set "CLR_SEQ_ERR=0"
if /i "!BOOTSEQ_ID!"=="!TID!" (
    call :RunBcd /deletevalue {bootmgr} bootsequence
    if not "!LAST_RC!"=="0" set "CLR_SEQ_ERR=1"
)
call :RunBcd /displayorder !TID! /remove
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    if "!CLR_SEQ_ERR!"=="1" (
        echo [PARTIAL] Hidden "!TNAME!" from Boot Menu, but failed to clear bootsequence.
    ) else (
        echo [OK] Hidden "!TNAME!" from Boot Menu.
    )
    call :LoadBcdData
    if "!WAS_DEF!"=="1" if !MENU_COUNT! GTR 0 (
        set "NEW_FIRST=!MENU_ID_1!"
        call :FindEntryById "!NEW_FIRST!" NFIX STORE
        if !NFIX! GTR 0 (
            for %%K in (!NFIX!) do set "NF_NAME=!E_DESC_%%K!"
            set "SD_ANS="
            call :ReadInput SD_ANS " Hidden entry was default. Set new #1 [!NF_NAME!] as default? [Y/N]: "
            if /i "!SD_ANS!"=="Y" (
                call :RunBcd /default !NEW_FIRST!
                call :LoadBcdData
            )
        )
    )
) else (
    echo [ERROR] Failed to hide entry:
    type "!CMD_OUT!"
)
pause
goto :Menu1_BootMenu

rem ============================================================================
rem  MENU 2: UEFI FIRMWARE BOOT ORDER ({fwbootmgr})
rem ============================================================================
:Menu2_UefiFw
if "!TMP_MNT_ACTIVE!"=="1" call :TempUnmountVolume
cls
call :PrintHeader
echo  [ 2. UEFI FIRMWARE BOOT ORDER ({fwbootmgr}) ]
echo --------------------------------------------------------------------------------
if not "!IS_UEFI!"=="1" (
    echo  [INFO] System is not booted in UEFI mode (!FW_MODE_TXT!). UEFI NVRAM unavailable.
    echo --------------------------------------------------------------------------------
    pause
    goto :MainMenu
)
if !FW_COUNT! EQU 0 (
    echo  ^(No entries found in {fwbootmgr} displayorder, or NVRAM is inaccessible.^)
) else (
    for /l %%I in (1,1,!FW_COUNT!) do (
        set "FID=!FW_ID_%%I!"
        call :FindEntryById "!FID!" EIX LIVEFW
        set "FTAGS="
        if %%I EQU 1 set "FTAGS=!FTAGS![1ST] "
        if /i "!FID!"=="!BOOTMGR_ID!" set "FTAGS=!FTAGS![WINMGR] "
        if /i "!FID!"=="!FWBOOTSEQ_ID!" set "FTAGS=!FTAGS![NEXT] "
        if !EIX! GTR 0 (
            for %%K in (!EIX!) do (
                set "FDESC=!E_DESC_%%K!"
                set "FDIAG=!E_DIAG_%%K!"
                set "FDEV=!E_DEV_%%K!"
                set "FPTH=!E_PATH_%%K!"
            )
            if defined LIVE_BOOTMGR_DEV if /i "!FDEV!"=="!LIVE_BOOTMGR_DEV!" if /i not "!FID!"=="!BOOTMGR_ID!" (
                set "FTAGS=!FTAGS![SAME-ESP] "
            )
        ) else (
            set "FDESC=(Orphaned / Unknown Firmware Entry)"
            set "FDIAG=ORPHAN"
            set "FDEV="
            set "FPTH="
        )
        call :PadRight "%%I" 3 PNUM
        call :PadRight "!FDIAG!" 13 PDIAG
        echo  !PNUM! !PDIAG! !FTAGS!!FDESC!
        if defined FPTH (
            echo                    ^> !FDEV! !FPTH!  ^|  !FID!
        ) else (
            echo                    ^> !FID!
        )
    )
)
echo --------------------------------------------------------------------------------
echo  NOTE: Modifies motherboard NVRAM boot order (cannot be restored via BCD).
echo  Actions:
echo   [1] Reorder UEFI Boot Order         [5] Hide from UEFI Boot Order
echo   [2] Set Next UEFI Boot Only         [6] Add Ventoy / Custom UEFI Entry (.efi)
echo   [3] Clear UEFI Next Boot            [7] Remove Ventoy / Custom UEFI Entry
echo   [4] Rename UEFI Entry (ASCII)       [V] View Raw Entry Details
echo   [0] Back to Main Menu
echo --------------------------------------------------------------------------------
set "S_OPT="
call :ReadInput S_OPT " Select action: "
if "!EOF_HIT!"=="1" (
    set "EXIT_CODE=2"
    goto :CleanupAndExit
)
if "!S_OPT!"=="0" goto :MainMenu
if /i "!S_OPT!"=="V" (
    call :PromptSelectFromList FW !FW_COUNT! SEL_ID SEL_NAME
    if defined SEL_ID call :ShowRawById "!SEL_ID!" LIVEFW
    goto :Menu2_UefiFw
)
if "!READ_ONLY_MODE!"=="1" (
    echo [BLOCKED] Read-only mode active; write actions disabled.
    pause
    goto :Menu2_UefiFw
)
if "!FW_READ_ONLY!"=="1" (
    echo [BLOCKED] UEFI NVRAM order could not be verified; NVRAM writes locked.
    pause
    goto :Menu2_UefiFw
)
if "!S_OPT!"=="1" goto :M2_Reorder
if "!S_OPT!"=="2" goto :M2_FwSeq
if "!S_OPT!"=="3" goto :M2_ClearFwSeq
if "!S_OPT!"=="4" goto :M2_Rename
if "!S_OPT!"=="5" goto :M2_Hide
if "!S_OPT!"=="6" goto :M2_AddUefi
if "!S_OPT!"=="7" goto :M2_RemoveCustomUefi
goto :Menu2_UefiFw

:M2_Reorder
if !FW_COUNT! LSS 2 (
    echo [INFO] At least 2 UEFI entries are required to reorder.
    pause
    goto :Menu2_UefiFw
)
echo.
echo  Enter new UEFI order as space-separated numbers (e.g. 2 1 3)
echo  or type M to move a single entry (Top / Up / Down / Bottom):
set "RO_IN="
call :ReadInput RO_IN " New order or M (blank=cancel): "
if "!RO_IN!"=="" goto :Menu2_UefiFw
if /i "!RO_IN!"=="M" (
    call :SingleMoveReorder FW !FW_COUNT!
    goto :Menu2_UefiFw
)
call :ApplyCustomSequenceOrder FW !FW_COUNT! RO_IN
goto :Menu2_UefiFw

:M2_FwSeq
call :PromptSelectFromList FW !FW_COUNT! TID TNAME
if not defined TID goto :Menu2_UefiFw
call :RevalidateBeforeWrite "!TID!" LIVEFW REV_OK
if not "!REV_OK!"=="1" goto :Menu2_UefiFw
call :GetScopeTag LIVEFW SC_TAG
if defined FWBOOTSEQ_ID if /i not "!FWBOOTSEQ_ID!"=="!TID!" (
    set "OV_ANS="
    call :ReadInput OV_ANS " !SC_TAG! UEFI next-boot is already !FWBOOTSEQ_ID!. Overwrite with [!TNAME!]? [Y/N]: "
    if /i not "!OV_ANS!"=="Y" goto :Menu2_UefiFw
)
call :EnsureSessionFwSnap
if not "!ESF_OK!"=="1" goto :Menu2_UefiFw
call :RunBcdLive /set {fwbootmgr} bootsequence !TID!
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Scheduled "!TNAME!" for next UEFI boot only.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to set UEFI bootsequence:
    type "!CMD_OUT!"
)
pause
goto :Menu2_UefiFw

:M2_ClearFwSeq
if not defined FWBOOTSEQ_ID (
    echo [INFO] No UEFI next-boot override is currently scheduled.
    pause
    goto :Menu2_UefiFw
)
call :EnsureSessionFwSnap
if not "!ESF_OK!"=="1" goto :Menu2_UefiFw
call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Cleared UEFI next-boot override.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to clear UEFI bootsequence:
    type "!CMD_OUT!"
)
pause
goto :Menu2_UefiFw

:M2_Rename
call :PromptSelectFromList FW !FW_COUNT! TID TNAME
if not defined TID goto :Menu2_UefiFw
call :DoRenameEntry "!TID!" LIVEFW
goto :Menu2_UefiFw

:M2_Hide
if !FW_COUNT! LEQ 1 (
    echo [WARN] At least one entry must remain in UEFI boot order.
    pause
    goto :Menu2_UefiFw
)
call :PromptSelectFromList FW !FW_COUNT! TID TNAME
if not defined TID goto :Menu2_UefiFw
call :RevalidateBeforeWrite "!TID!" LIVEFW REV_OK
if not "!REV_OK!"=="1" goto :Menu2_UefiFw

call :GetScopeTag LIVEFW SC_TAG
call :CheckBootPathRisks "!TID!" HIDEFW LIVEFW
if !RISK_COUNT! GTR 0 (
    call :ConfirmTripleDanger "!SC_TAG! Remove (hide) from UEFI boot order" "!TNAME!" "!TID!" 1
    if not "!TRIPLE_OK!"=="1" goto :Menu2_UefiFw
    call :ConfirmBitLockerRisk "Hide [!TNAME!] from UEFI boot order"
    if not "!BL_OK!"=="1" goto :Menu2_UefiFw
) else (
    set "HF_ANS="
    call :ReadInput HF_ANS " !SC_TAG! Remove [!TNAME!] from UEFI boot order (entry kept)? [Y/N]: "
    if /i not "!HF_ANS!"=="Y" goto :Menu2_UefiFw
)

call :SnapshotFw TX_HF
call :ConfirmSnapOrAsk
if not "!SNAP_ASK_OK!"=="1" goto :Menu2_UefiFw
set "CLR_FSEQ_ERR=0"
if /i "!FWBOOTSEQ_ID!"=="!TID!" (
    call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
    if not "!LAST_RC!"=="0" set "CLR_FSEQ_ERR=1"
)
call :UpdateFwDisplayOrder REMOVE "!TID!"
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    if "!CLR_FSEQ_ERR!"=="1" (
        echo [PARTIAL] Hidden "!TNAME!" from UEFI order, but failed to clear bootsequence.
    ) else (
        echo [OK] Hidden "!TNAME!" from UEFI boot order.
    )
    call :LoadBcdData
) else (
    echo [ERROR] Failed to update UEFI boot order:
    type "!CMD_OUT!"
)
pause
goto :Menu2_UefiFw

rem --- Menu 2 Extension: Add Ventoy / Custom UEFI Entry (.efi) ---
:M2_AddUefi
if "!TMP_MNT_ACTIVE!"=="1" call :TempUnmountVolume
set "ADD_DIRTY=0"
set "ADD_PAUSE=0"

"!BCDEDIT!" /enum {fwbootmgr} >nul 2>&1
if errorlevel 1 (
    echo.
    echo  [ERROR] Unable to access UEFI NVRAM ({fwbootmgr}) from this environment.
    echo          Tip: Run from an installed Windows Admin CMD, UEFI Shell (bcfg),
    echo               or Linux efibootmgr if this WinPE media blocks NVRAM writes.
    pause
    goto :Menu2_UefiFw
)

cls
call :PrintHeader
echo  [ ADD VENTOY / CUSTOM UEFI ENTRY (.efi) ]
echo --------------------------------------------------------------------------------
echo   [1] Auto-Detect Ventoy Partition (VTOYEFI)
echo   [2] Browse / Select Custom .efi File (rEFInd, GRUB, UEFI Shell, OpenCore...)
echo   [0] Cancel
echo --------------------------------------------------------------------------------
set "AU_OPT="
call :ReadInput AU_OPT " Select mode: "
if "!AU_OPT!"=="1" goto :M2_AddVentoyAuto
if "!AU_OPT!"=="2" goto :M2_AddCustomEfi
goto :Menu2_UefiFw

:M2_AddVentoyAuto
echo.
echo  Scanning FAT/FAT16/FAT32 volumes for Ventoy (VTOYEFI)...
call :ScanDiskpartVolumes
if not "!DP_SCAN_OK!"=="1" (
    echo [ERROR] DiskPart volume scan failed.
    pause
    goto :Menu2_UefiFw
)
for /l %%I in (1,1,40) do set "VTY_DPIDX_%%I="
set "VTY_CNT=0"
for /l %%I in (1,1,!DPV_COUNT!) do (
    if /i "!DPV_LBL_%%I!"=="VTOYEFI" (
        set /a VTY_CNT+=1
        set "VTY_DPIDX_!VTY_CNT!=%%I"
        set "VTY_MNT_TAG=[Unlettered - Auto Temp Mount]"
        if defined DPV_LTR_%%I set "VTY_MNT_TAG=[Mounted !DPV_LTR_%%I!:]"
        echo   [!VTY_CNT!] Volume !DPV_NUM_%%I!  !VTY_MNT_TAG!  Fs=!DPV_FS_%%I!  Size=!DPV_SZ_%%I!  Label=!DPV_LBL_%%I!
    )
)
if !VTY_CNT! EQU 0 (
    echo.
    echo  [INFO] No VTOYEFI partition detected.
    echo         Make sure your Ventoy USB/disk is connected.
    set "FB_ANS="
    call :ReadInput FB_ANS " Browse a custom .efi file manually instead? [Y/N]: "
    if /i "!FB_ANS!"=="Y" goto :M2_AddCustomEfi
    goto :Menu2_UefiFw
)
if !VTY_CNT! EQU 1 (
    set "V_PICK_DP=!VTY_DPIDX_1!"
    echo  Auto-selected VTOYEFI candidate #1.
) else (
    set "V_SEL="
    call :ReadInput V_SEL " Select VTOYEFI partition [1-!VTY_CNT!] (blank=cancel): "
    if "!V_SEL!"=="" goto :Menu2_UefiFw
    call :ValidateIndex "!V_SEL!" !VTY_CNT! V_IDX
    if not defined V_IDX (
        echo [ERROR] Invalid selection.
        pause
        goto :Menu2_UefiFw
    )
    for %%K in (!V_IDX!) do set "V_PICK_DP=!VTY_DPIDX_%%K!"
)

for %%K in (!V_PICK_DP!) do (
    set "TGT_VOL=!DPV_NUM_%%K!"
    set "TGT_LTR=!DPV_LTR_%%K!"
)
if defined TGT_LTR (
    set "TGT_DRV=!TGT_LTR!:"
) else (
    call :TempMountVolume "!TGT_VOL!" TGT_DRV
    if not "!TMP_MNT_OK!"=="1" (
        set "ADD_PAUSE=1"
        goto :M2_AddCleanup
    )
)
if not exist "!TGT_DRV!\" (
    echo [ERROR] Target drive !TGT_DRV! is not accessible.
    set "ADD_PAUSE=1"
    goto :M2_AddCleanup
)

rem Locate Ventoy EFI binary cleanly
set "EFI_REL_PATH="
if exist "!TGT_DRV!!ARCH_EFI!" (
    set "EFI_REL_PATH=!ARCH_EFI!"
) else if exist "!TGT_DRV!\EFI\BOOT\grubx64.efi" (
    set "EFI_REL_PATH=\EFI\BOOT\grubx64.efi"
) else if exist "!TGT_DRV!\EFI\BOOT\grubx64_real.efi" (
    set "EFI_REL_PATH=\EFI\BOOT\grubx64_real.efi"
) else (
    call :ScanEfiFilesInDir "!TGT_DRV!\EFI\BOOT"
    if !EFI_CNT! EQU 0 (
        echo [ERROR] No Ventoy EFI bootloader found on !TGT_DRV!.
        set "ADD_PAUSE=1"
        goto :M2_AddCleanup
    )
    echo.
    echo  Default !ARCH_EFI! not found; available .efi files in \EFI\BOOT:
    call :PrintScannedEfiList
    set "VB_SEL="
    call :ReadInput VB_SEL " Select .efi file [1-!EFI_CNT!] (blank=cancel): "
    if "!VB_SEL!"=="" goto :M2_AddCleanup
    call :ValidateIndex "!VB_SEL!" !EFI_CNT! VB_IDX
    if not defined VB_IDX (
        echo [ERROR] Invalid selection.
        set "ADD_PAUSE=1"
        goto :M2_AddCleanup
    )
    call :GetScannedEfiLine !VB_IDX! RAW_VPICK
    call :ValidateEfiPath RAW_VPICK "!TGT_DRV!" EFI_REL_PATH
    if not "!VEFI_OK!"=="1" (
        set "ADD_PAUSE=1"
        goto :M2_AddCleanup
    )
)

rem Verify Ventoy signature files
set "VTY_SIG=0"
if exist "!TGT_DRV!\ventoy" set "VTY_SIG=1"
if exist "!TGT_DRV!\grub\grub.cfg" set "VTY_SIG=1"
if "!VTY_SIG!"=="0" (
    echo [WARN] VTOYEFI volume lacks \ventoy\ or \grub\grub.cfg signature files.
    set "VS_ANS="
    call :ReadInput VS_ANS " Continue using !TGT_DRV!!EFI_REL_PATH! anyway? [Y/N]: "
    if /i not "!VS_ANS!"=="Y" goto :M2_AddCleanup
)

echo.
echo  Detected Ventoy Bootloader : !TGT_DRV!!EFI_REL_PATH!
set "RAW_UEFI_NAME="
call :ReadInput RAW_UEFI_NAME " Display name in UEFI BIOS (Enter for 'Ventoy', C to cancel): "
if "!EOF_HIT!"=="1" goto :M2_AddCleanup
if not defined RAW_UEFI_NAME set "RAW_UEFI_NAME=Ventoy"
call :SanitizeName RAW_UEFI_NAME NEW_UEFI_NAME
if not "!SAN_OK!"=="1" (
    set "ADD_PAUSE=1"
    goto :M2_AddCleanup
)
if /i "!NEW_UEFI_NAME!"=="C" goto :M2_AddCleanup
call :CheckAsciiOnly "!NEW_UEFI_NAME!" ASC_OK
if not "!ASC_OK!"=="1" (
    set "ASC_ANS="
    call :ReadInput ASC_ANS " [WARN] Non-ASCII characters may show as boxes in UEFI BIOS. Continue? [Y/N]: "
    if /i not "!ASC_ANS!"=="Y" goto :M2_AddCleanup
)
goto :M2_CommitNewUefiEntry

:M2_AddCustomEfi
if "!TMP_MNT_ACTIVE!"=="1" call :TempUnmountVolume
echo.
echo  Scanning UEFI-compatible FAT/FAT16/FAT32 volumes...
call :ScanDiskpartVolumes
if not "!DP_SCAN_OK!"=="1" (
    echo [ERROR] DiskPart volume scan failed.
    pause
    goto :Menu2_UefiFw
)
if !DPV_COUNT! EQU 0 (
    echo  ^(No FAT/FAT16/FAT32 volumes detected via diskpart.^)
) else (
    for /l %%I in (1,1,!DPV_COUNT!) do (
        set "M_TAG=[Unlettered - Auto Temp Mount]"
        if defined DPV_LTR_%%I set "M_TAG=[Mounted !DPV_LTR_%%I!:]"
        set "L_SHOW=!DPV_LBL_%%I!"
        if "!L_SHOW!"=="" set "L_SHOW=(No Label)"
        echo   [%%I] Volume !DPV_NUM_%%I!  !M_TAG!  Fs=!DPV_FS_%%I!  Size=!DPV_SZ_%%I!  Label=!L_SHOW!
    )
    if "!DPV_TRUNC!"=="1" echo  [NOTE] Volume list truncated at 40 entries.
)
echo --------------------------------------------------------------------------------
echo   [L] Manually enter a mounted drive letter (e.g. S)
echo   [0] Cancel
set "CV_SEL="
if !DPV_COUNT! EQU 0 (
    call :ReadInput CV_SEL " Select L or 0: "
) else (
    call :ReadInput CV_SEL " Select volume [1-!DPV_COUNT!], L, or 0: "
)
if "!CV_SEL!"=="" goto :Menu2_UefiFw
if "!CV_SEL!"=="0" goto :Menu2_UefiFw

set "TGT_DRV="
if /i "!CV_SEL!"=="L" (
    set "ML_IN="
    call :ReadInput ML_IN " Enter mounted drive letter (A-Z, excluding X; blank=cancel): "
    if "!ML_IN!"=="" goto :Menu2_UefiFw
    if "!ML_IN:~1,1!"==":" if "!ML_IN:~2,1!"=="" set "ML_IN=!ML_IN:~0,1!"
    if not "!ML_IN:~1,1!"=="" (
        echo [ERROR] Please enter a single drive letter only (e.g. S).
        pause
        goto :Menu2_UefiFw
    )
    if /i "!ML_IN!"=="X" (
        echo [BLOCKED] Drive X: is the WinPE RAMDisk and cannot be registered in UEFI NVRAM.
        pause
        goto :Menu2_UefiFw
    )
    set "ML_VALID=0"
    for %%A in (A B C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
        if /i "!ML_IN!"=="%%A" (
            set "ML_VALID=1"
            set "TGT_DRV=%%A:"
        )
    )
    if not "!ML_VALID!"=="1" (
        echo [ERROR] Invalid drive letter.
        pause
        goto :Menu2_UefiFw
    )
    if not exist "!TGT_DRV!\" (
        echo [ERROR] Drive !TGT_DRV! is not mounted or accessible.
        pause
        goto :Menu2_UefiFw
    )
    set "IS_KNOWN_FAT=0"
    for /l %%I in (1,1,!DPV_COUNT!) do (
        if /i "!DPV_LTR_%%I!:"=="!TGT_DRV!" set "IS_KNOWN_FAT=1"
    )
    if "!IS_KNOWN_FAT!"=="0" (
        set "NF_ANS="
        call :ReadInput NF_ANS " [WARN] !TGT_DRV! was not listed as FAT/FAT32. UEFI requires FAT. Continue? [Y/N]: "
        if /i not "!NF_ANS!"=="Y" goto :Menu2_UefiFw
    )
) else (
    call :ValidateIndex "!CV_SEL!" !DPV_COUNT! CV_IDX
    if not defined CV_IDX (
        echo [ERROR] Invalid selection.
        pause
        goto :Menu2_UefiFw
    )
    for %%K in (!CV_IDX!) do (
        set "TGT_VOL=!DPV_NUM_%%K!"
        set "TGT_LTR=!DPV_LTR_%%K!"
    )
    if defined TGT_LTR (
        set "TGT_DRV=!TGT_LTR!:"
    ) else (
        call :TempMountVolume "!TGT_VOL!" TGT_DRV
        if not "!TMP_MNT_OK!"=="1" (
            set "ADD_PAUSE=1"
            goto :M2_AddCleanup
        )
    )
)
if not exist "!TGT_DRV!\" (
    echo [ERROR] Drive !TGT_DRV! is not accessible.
    set "ADD_PAUSE=1"
    goto :M2_AddCleanup
)

rem Scan .efi files under \EFI and root (bang-safe via DisableDelayedExpansion file)
echo.
echo  Scanning .efi files on !TGT_DRV!...
call :ScanEfiFilesOnDrive "!TGT_DRV!"
if !EFI_CNT! EQU 0 (
    echo  ^(No .efi files found automatically under !TGT_DRV!\EFI or root.^)
) else (
    call :PrintScannedEfiList
    if "!EFI_MORE!"=="1" echo  [NOTE] More than 50 .efi files found; showing first 50. Use [M] for manual path.
)
echo --------------------------------------------------------------------------------
echo   [M] Manually type relative .efi path (e.g. \EFI\refind\refind_x64.efi)
echo   [0] Cancel
set "EF_SEL="
if !EFI_CNT! EQU 0 (
    call :ReadInput EF_SEL " Select M or 0: "
) else (
    call :ReadInput EF_SEL " Select .efi file [1-!EFI_CNT!], M, or 0: "
)
if "!EF_SEL!"=="" goto :M2_AddCleanup
if "!EF_SEL!"=="0" goto :M2_AddCleanup

set "EFI_REL_PATH="
if /i "!EF_SEL!"=="M" (
    set "MAN_EFI="
    call :ReadInput MAN_EFI " Enter relative .efi path: "
    call :ValidateEfiPath MAN_EFI "!TGT_DRV!" EFI_REL_PATH
    if not "!VEFI_OK!"=="1" (
        set "ADD_PAUSE=1"
        goto :M2_AddCleanup
    )
) else (
    call :ValidateIndex "!EF_SEL!" !EFI_CNT! EF_IDX
    if not defined EF_IDX (
        echo [ERROR] Invalid selection.
        set "ADD_PAUSE=1"
        goto :M2_AddCleanup
    )
    call :GetScannedEfiLine !EF_IDX! RAW_PICK
    call :ValidateEfiPath RAW_PICK "!TGT_DRV!" EFI_REL_PATH
    if not "!VEFI_OK!"=="1" (
        set "ADD_PAUSE=1"
        goto :M2_AddCleanup
    )
)

if /i not "!EFI_REL_PATH!"=="!EFI_REL_PATH:bootmgfw.efi=!" (
    echo.
    echo  [NOTE] This file is Windows Boot Manager (bootmgfw.efi).
    echo         For Windows repair, Menu 6 -^> [6] bcdboot Wizard is usually preferred.
    set "WM_ANS="
    call :ReadInput WM_ANS " Register it as a manual UEFI entry anyway? [Y/N]: "
    if /i not "!WM_ANS!"=="Y" goto :M2_AddCleanup
)
if not "!EFI_REL_PATH!"=="!EFI_REL_PATH: =!" (
    echo  [WARN] Path contains spaces; some UEFI firmwares may not boot paths with spaces.
)

call :SuggestEfiName "!EFI_REL_PATH!" SUG_NAME
echo.
echo  Selected Target : !TGT_DRV!!EFI_REL_PATH!
set "RAW_UEFI_NAME="
call :ReadInput RAW_UEFI_NAME " Display name in UEFI BIOS (Enter for '!SUG_NAME!', C to cancel): "
if "!EOF_HIT!"=="1" goto :M2_AddCleanup
if not defined RAW_UEFI_NAME set "RAW_UEFI_NAME=!SUG_NAME!"
call :SanitizeName RAW_UEFI_NAME NEW_UEFI_NAME
if not "!SAN_OK!"=="1" (
    set "ADD_PAUSE=1"
    goto :M2_AddCleanup
)
if /i "!NEW_UEFI_NAME!"=="C" goto :M2_AddCleanup
call :CheckAsciiOnly "!NEW_UEFI_NAME!" ASC_OK
if not "!ASC_OK!"=="1" (
    set "ASC_ANS="
    call :ReadInput ASC_ANS " [WARN] Non-ASCII characters may show as boxes in UEFI BIOS. Continue? [Y/N]: "
    if /i not "!ASC_ANS!"=="Y" goto :M2_AddCleanup
)
goto :M2_CommitNewUefiEntry

:M2_CommitNewUefiEntry
rem --- Verify .efi file size, source volume identity, SHA-256 hash & Secure Boot ---
set "EFI_SIZE=0"
for %%Z in ("!TGT_DRV!!EFI_REL_PATH!") do set "EFI_SIZE=%%~zZ"
if "!EFI_SIZE!"=="0" (
    echo [ERROR] Target .efi file is 0 bytes (empty/corrupt): !TGT_DRV!!EFI_REL_PATH!
    set "ADD_PAUSE=1"
    goto :M2_AddCleanup
)
call :GetVolumeIdentity "!TGT_DRV:~0,1!" SRC_VLBL SRC_VGUID SRC_VINFO
set "EFI_SHA256=(certutil N/A)"
if defined CERTUTIL (
    for /f usebackq^ delims^=^ eol^= %%H in (`""!CERTUTIL!" -hashfile "!TGT_DRV!!EFI_REL_PATH!" SHA256 2^>nul"`) do (
        set "H_CAND=%%H"
        set "H_CAND=!H_CAND: =!"
        if not "!H_CAND:~63,1!"=="" if "!H_CAND:~64,1!"=="" (
            set "H_CHK=!H_CAND!"
            for %%X in (0 1 2 3 4 5 6 7 8 9 a b c d e f A B C D E F) do set "H_CHK=!H_CHK:%%X=!"
            if not defined H_CHK set "EFI_SHA256=!H_CAND!"
        )
    )
)

set "SB_ENABLED=UNKNOWN"
for /f "usebackq tokens=3" %%S in (`""!REGEXE!" query "HKLM\SYSTEM\CurrentControlSet\Control\SecureBoot\State" /v UEFISecureBootEnabled 2^>nul"`) do (
    if /i "%%S"=="0x1" set "SB_ENABLED=ON"
    if /i "%%S"=="0x0" set "SB_ENABLED=OFF"
)

echo.
echo  [ EFI BINARY VERIFICATION ]
echo    Source Volume : !TGT_DRV! !SRC_VINFO!  !SRC_VGUID!
echo    File Size     : !EFI_SIZE! bytes
echo    SHA-256       : !EFI_SHA256!
echo    Secure Boot   : !SB_ENABLED!  (Note: Pure Batch does not verify PE/Authenticode signatures)
if "!SB_ENABLED!"=="UNKNOWN" (
    echo  [WARN] Secure Boot state could NOT be determined. If it is enabled, unsigned
    echo         .efi binaries will fail to boot unless signed or loaded via a signed shim.
    set "SBW_ANS="
    call :ReadInput SBW_ANS " Continue registering this .efi entry? [Y/N]: "
    if /i not "!SBW_ANS!"=="Y" goto :M2_AddCleanup
)
if "!SB_ENABLED!"=="ON" (
    echo  [WARN] Secure Boot is ENABLED. Unsigned .efi binaries will fail to boot unless
    echo         signed or loaded via a signed shim (e.g. Ventoy \EFI\BOOT\BOOTX64.EFI).
    set "SBW_ANS="
    call :ReadInput SBW_ANS " Continue registering this .efi entry under Secure Boot? [Y/N]: "
    if /i not "!SBW_ANS!"=="Y" goto :M2_AddCleanup
)

rem --- Multi-Duplicate detection across all LIVEFW entries (Device + Path + Name) ---
set "DUP_CNT=0"
set "FIRST_DUP_ID="
set "FIRST_DUP_NAME="
set "FIRST_DUP_PROT=0"
set "IS_STD_BOOT=0"
if /i "!EFI_REL_PATH!"=="\EFI\BOOT\BOOTX64.EFI" set "IS_STD_BOOT=1"
if /i "!EFI_REL_PATH!"=="\EFI\BOOT\BOOTAA64.EFI" set "IS_STD_BOOT=1"
if /i "!EFI_REL_PATH!"=="\EFI\BOOT\BOOTIA32.EFI" set "IS_STD_BOOT=1"

for /l %%I in (1,1,!E_COUNT!) do (
    if "!E_IN_LIVEFW_%%I!"=="1" (
        set "CHK_FW_ENT=0"
        if "!E_ISFW_%%I!"=="1" set "CHK_FW_ENT=1"
        call :IsInList FW !FW_COUNT! "!E_ID_%%I!" IN_F_DUP
        if "!IN_F_DUP!"=="1" set "CHK_FW_ENT=1"
        if "!CHK_FW_ENT!"=="1" (
            set "IS_M_DUP=0"
            set "M_KIND="
            if /i "!E_DESC_%%I!"=="!NEW_UEFI_NAME!" (
                set "IS_M_DUP=1"
                set "M_KIND=Same Name"
            )
            if "!IS_STD_BOOT!"=="0" if /i "!E_PATH_%%I!"=="!EFI_REL_PATH!" (
                set "IS_M_DUP=1"
                if defined M_KIND (
                    set "M_KIND=!M_KIND! + Same Path"
                ) else (
                    set "M_KIND=Same Path"
                )
            )
            if "!IS_M_DUP!"=="1" (
                set /a DUP_CNT+=1
                if !DUP_CNT! EQU 1 (
                    set "FIRST_DUP_ID=!E_ID_%%I!"
                    set "FIRST_DUP_NAME=!E_DESC_%%I!"
                    call :IsProtectedGuid "!FIRST_DUP_ID!" FIRST_DUP_PROT
                    echo.
                    echo  [NOTICE] Matching UEFI entry/entries found in NVRAM:
                )
                echo    # !DUP_CNT! [!M_KIND!] !E_DESC_%%I!
                echo       Device: !E_DEV_%%I!  ^|  Path: !E_PATH_%%I!  ^|  ID: !E_ID_%%I!
            )
        )
    )
)

set "DEL_DUP_ID="
if !DUP_CNT! GTR 0 (
    echo    ^(If matching entry belongs to another disk/OS, choose [3] to keep both.^)
    echo   [1] Keep existing #1 ^& schedule for Next UEFI Boot only (bootsequence)
    if "!FIRST_DUP_PROT!"=="0" echo   [2] Create new entry first, then remove existing #1 (!FIRST_DUP_ID!)
    echo   [3] Keep all existing entries and create an additional new entry
    echo   [0] Cancel
    set "DP_OPT="
    call :ReadInput DP_OPT " Select action: "
    if "!DP_OPT!"=="1" (
        call :RunBcdLive /set {fwbootmgr} bootsequence !FIRST_DUP_ID!
        if "!LAST_RC!"=="0" (
            set "MADE_CHANGES=1"
            set "ADD_DIRTY=1"
            set "ADD_PAUSE=1"
            echo [OK] Scheduled existing "!FIRST_DUP_NAME!" for next UEFI boot only.
        ) else (
            set "ADD_PAUSE=1"
            echo [ERROR] Failed to set bootsequence:
            type "!CMD_OUT!"
        )
        goto :M2_AddCleanup
    ) else if "!DP_OPT!"=="2" (
        if "!FIRST_DUP_PROT!"=="1" (
            set "ADD_PAUSE=1"
            echo [BLOCKED] Existing entry is a protected core GUID and cannot be deleted.
            goto :M2_AddCleanup
        )
        set "DEL_DUP_ID=!FIRST_DUP_ID!"
    ) else if not "!DP_OPT!"=="3" (
        goto :M2_AddCleanup
    )
)

call :GetScopeTag LIVEFW SC_TAG
echo.
echo  !SC_TAG! Select Position in Motherboard UEFI Boot Order:
echo   [1] Add to bottom of UEFI order          [Safest]
echo   [2] Add to bottom + Next UEFI Boot only  [Recommended for Ventoy / Tools]
echo   [3] Add to #1 top of UEFI order          [Boots this first every restart]
echo   [0] Cancel
set "POS_OPT="
call :ReadInput POS_OPT " Select [1-3, 0=cancel] (Enter for 2): "
if "!POS_OPT!"=="" set "POS_OPT=2"
if "!POS_OPT!"=="0" goto :M2_AddCleanup
if not "!POS_OPT!"=="1" if not "!POS_OPT!"=="2" if not "!POS_OPT!"=="3" goto :M2_AddCleanup

if "!POS_OPT!"=="3" (
    set "TOP_ANS="
    call :ReadInput TOP_ANS " [WARN] !SC_TAG! Putting [!NEW_UEFI_NAME!] at UEFI #1 changes primary boot. Continue? [Y/N]: "
    if /i not "!TOP_ANS!"=="Y" goto :M2_AddCleanup
)

call :ConfirmBitLockerRisk "Add UEFI NVRAM entry !NEW_UEFI_NAME!"
if not "!BL_OK!"=="1" goto :M2_AddCleanup

call :SnapshotFw TX_ADD
call :ConfirmSnapOrAsk
if not "!SNAP_ASK_OK!"=="1" goto :M2_AddCleanup

rem --- Template priority: (1) LIVEFW 101fffff with path -> (2) {bootmgr} -> (3) LIVEFW 101fffff without path ---
set "TPL_P1="
set "TPL_P3="
for /l %%I in (1,1,!E_COUNT!) do (
    if "!E_IN_LIVEFW_%%I!"=="1" if "!E_ISFW_%%I!"=="1" (
        if defined E_PATH_%%I (
            if not defined TPL_P1 set "TPL_P1=!E_ID_%%I!"
        ) else (
            if not defined TPL_P3 set "TPL_P3=!E_ID_%%I!"
        )
    )
)

set "NEW_GUID="
set "COMMIT_OK=0"

if defined TPL_P1 (
    call :TryCreateAndConfigureUefi "!TPL_P1!" 0 "!NEW_UEFI_NAME!" "!TGT_DRV!" "!EFI_REL_PATH!" NEW_GUID COMMIT_OK
)
if "!COMMIT_OK!"=="0" (
    call :TryCreateAndConfigureUefi "{bootmgr}" 1 "!NEW_UEFI_NAME!" "!TGT_DRV!" "!EFI_REL_PATH!" NEW_GUID COMMIT_OK
)
if "!COMMIT_OK!"=="0" if defined TPL_P3 (
    call :TryCreateAndConfigureUefi "!TPL_P3!" 0 "!NEW_UEFI_NAME!" "!TGT_DRV!" "!EFI_REL_PATH!" NEW_GUID COMMIT_OK
)

if "!COMMIT_OK!"=="0" (
    echo [ERROR] Failed to create and configure new UEFI NVRAM entry:
    type "!CMD_OUT!"
    set "ADD_PAUSE=1"
    goto :M2_AddCleanup
)

rem Unmount temp drive immediately once device and path are written
call :TempUnmountVolume

if "!POS_OPT!"=="3" (
    call :UpdateFwDisplayOrder ADDFIRST "!NEW_GUID!"
) else (
    call :UpdateFwDisplayOrder ADDLAST "!NEW_GUID!"
)
if not "!LAST_RC!"=="0" (
    echo [ERROR] Failed to add !NEW_GUID! to {fwbootmgr} displayorder. Rolling back...
    type "!CMD_OUT!"
    call :RunBcdLive /delete !NEW_GUID! /f
    set "ADD_PAUSE=1"
    goto :M2_AddCleanup
)
set "MADE_CHANGES=1"

set "BSQ_OK=1"
if "!POS_OPT!"=="2" (
    call :RunBcdLive /set {fwbootmgr} bootsequence !NEW_GUID!
    if not "!LAST_RC!"=="0" (
        set "BSQ_OK=0"
        echo [PARTIAL] Entry added to UEFI order, but failed to schedule bootsequence:
        type "!CMD_OUT!"
    )
)

set "DEL_DUP_ERR=0"
if defined DEL_DUP_ID (
    if not "!POS_OPT!"=="2" if /i "!FWBOOTSEQ_ID!"=="!DEL_DUP_ID!" (
        call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
    )
    call :RunBcdLive /delete !DEL_DUP_ID! /f
    if not "!LAST_RC!"=="0" (
        set "DEL_DUP_ERR=1"
        echo [PARTIAL] New entry created, but failed to delete old duplicate !DEL_DUP_ID!:
        type "!CMD_OUT!"
    )
)

set "ADD_DIRTY=1"
set "ADD_PAUSE=1"
echo.
echo [OK] Added UEFI entry "!NEW_UEFI_NAME!" (!NEW_GUID!)
echo      Target : !TGT_DRV!!EFI_REL_PATH!
if "!POS_OPT!"=="2" if "!BSQ_OK!"=="1" echo      Mode   : Bottom of UEFI order + Scheduled for Next Boot only
if "!POS_OPT!"=="3" echo      Mode   : #1 Top of UEFI order
echo  NOTE: If this resides on a removable USB drive, some motherboards hide the
echo        entry when the USB is unplugged.

:M2_AddCleanup
call :TempUnmountVolume
if "!ADD_DIRTY!"=="1" call :LoadBcdData
if "!ADD_PAUSE!"=="1" pause
goto :Menu2_UefiFw

:TryCreateAndConfigureUefi
set "TCU_TPL=%~1"
set "TCU_ISBM=%~2"
set "TCU_NAME=%~3"
set "TCU_DRV=%~4"
set "TCU_PATH=%~5"
set "%~6="
set "%~7=0"
call :LogLine "[Info] Trying UEFI template !TCU_TPL!"
call :RunBcdLive /copy !TCU_TPL! /d "!TCU_NAME!"
if not "!LAST_RC!"=="0" exit /b 1
call :ExtractGuidFromCmdOut TCU_GUID
if not defined TCU_GUID (
    echo [WARN] /copy succeeded, but could not parse the new GUID from bcdedit output.
    echo        Check Menu 2 / Menu 3 for any newly created entry before retrying.
    call :LogLine "[Warning] /copy succeeded but GUID extraction failed."
    exit /b 1
)

for %%P in (loadoptions locale inherit badmemoryaccess customactions) do (
    "!BCDEDIT!" /deletevalue !TCU_GUID! %%P >nul 2>&1
)
if "!TCU_ISBM!"=="1" (
    for %%P in (default displayorder timeout resumeobject toolsdisplayorder bootsequence displaybootmenu) do (
        "!BCDEDIT!" /deletevalue !TCU_GUID! %%P >nul 2>&1
    )
)
call :RunBcdLive /set !TCU_GUID! device partition=!TCU_DRV!
if not "!LAST_RC!"=="0" (
    call :RunBcdLive /delete !TCU_GUID! /f
    exit /b 1
)
call :RunBcdLive /set !TCU_GUID! path "!TCU_PATH!"
if not "!LAST_RC!"=="0" (
    call :RunBcdLive /delete !TCU_GUID! /f
    exit /b 1
)
set "%~6=!TCU_GUID!"
set "%~7=1"
exit /b 0

rem --- Menu 2 Extension: Remove Ventoy / Custom UEFI Entry ---
:M2_RemoveCustomUefi
cls
call :PrintHeader
echo  [ REMOVE VENTOY / CUSTOM UEFI ENTRY ]
echo --------------------------------------------------------------------------------
echo  NOTE: This ONLY removes the UEFI NVRAM boot entry.
echo        Your USB/disk partitions and ISO files will NOT be modified or deleted.
echo --------------------------------------------------------------------------------
for /l %%I in (1,1,100) do (
    set "RMFW_ID_%%I="
    set "RMFW_NAME_%%I="
)
set "RMFW_CNT=0"
for /l %%I in (1,1,!E_COUNT!) do (
    if "!E_IN_LIVEFW_%%I!"=="1" if "!E_ISPROT_%%I!"=="0" (
        set "IS_CAND=0"
        if "!E_ISFW_%%I!"=="1" set "IS_CAND=1"
        call :IsInList FW !FW_COUNT! "!E_ID_%%I!" IN_F_RM
        if "!IN_F_RM!"=="1" set "IS_CAND=1"

        if "!IS_CAND!"=="1" if !RMFW_CNT! LSS 100 (
            set "IS_WINMGR_EFI=0"
            if "!E_ISWINEFI_%%I!"=="1" set "IS_WINMGR_EFI=1"
            if "!IS_WINMGR_EFI!"=="0" (
                set "IS_VTY=0"
                if defined E_DESC_%%I (
                    if /i not "!E_DESC_%%I!"=="!E_DESC_%%I:ventoy=!" set "IS_VTY=1"
                )
                set "HAS_PTH=0"
                if defined E_PATH_%%I set "HAS_PTH=1"
                set "ALLOW_RM=0"
                if "!IS_VTY!"=="1" set "ALLOW_RM=1"
                if "!HAS_PTH!"=="1" set "ALLOW_RM=1"
                if "!ALLOW_RM!"=="1" (
                    set /a RMFW_CNT+=1
                    set "RMFW_ID_!RMFW_CNT!=!E_ID_%%I!"
                    set "RMFW_NAME_!RMFW_CNT!=!E_DESC_%%I!"
                    set "RM_TAG=[CUSTOM-EFI]"
                    if defined E_PATH_%%I (
                        if /i not "!E_PATH_%%I!"=="!E_PATH_%%I:grub=!" set "RM_TAG=[LINUX/GRUB]"
                        if /i not "!E_PATH_%%I!"=="!E_PATH_%%I:shim=!" set "RM_TAG=[LINUX/GRUB]"
                        if /i not "!E_PATH_%%I!"=="!E_PATH_%%I:ubuntu=!" set "RM_TAG=[LINUX/GRUB]"
                        if /i not "!E_PATH_%%I!"=="!E_PATH_%%I:debian=!" set "RM_TAG=[LINUX/GRUB]"
                        if /i not "!E_PATH_%%I!"=="!E_PATH_%%I:fedora=!" set "RM_TAG=[LINUX/GRUB]"
                        if /i not "!E_PATH_%%I!"=="!E_PATH_%%I:refind=!" set "RM_TAG=[CUSTOM-EFI]"
                    )
                    if "!IS_VTY!"=="1" set "RM_TAG=[VENTOY]"
                    call :PadRight "!RMFW_CNT!" 3 PNUM
                    call :PadRight "!RM_TAG!" 13 PTAG
                    echo  !PNUM! !PTAG! !E_DESC_%%I!
                    if defined E_PATH_%%I echo                    ^> !E_DEV_%%I! !E_PATH_%%I!
                    echo                    ^> !E_ID_%%I!
                )
            )
        )
    )
)
if !RMFW_CNT! EQU 0 (
    echo  ^(No Ventoy or custom .efi UEFI entries found. Core Windows/hardware entries are protected.^)
    echo --------------------------------------------------------------------------------
    pause
    goto :Menu2_UefiFw
)
echo --------------------------------------------------------------------------------
set "RM_SEL="
call :ReadInput RM_SEL " Select entry number to remove [1-!RMFW_CNT!] (blank=cancel): "
if "!RM_SEL!"=="" goto :Menu2_UefiFw
call :ValidateIndex "!RM_SEL!" !RMFW_CNT! RM_IDX
if not defined RM_IDX (
    echo [ERROR] Invalid selection.
    pause
    goto :Menu2_UefiFw
)
for %%K in (!RM_IDX!) do (
    set "TID=!RMFW_ID_%%K!"
    set "TNAME=!RMFW_NAME_%%K!"
)
call :RevalidateBeforeWrite "!TID!" LIVEFW REV_OK
if not "!REV_OK!"=="1" goto :Menu2_UefiFw
call :IsInList FW !FW_COUNT! "!TID!" RM_IN_FW
if "!RM_IN_FW!"=="1" if !FW_COUNT! LEQ 1 (
    echo [BLOCKED] This is the only UEFI boot order entry; refusing to remove the last entry.
    pause
    goto :Menu2_UefiFw
)
call :GetScopeTag LIVEFW SC_TAG
call :CheckBootPathRisks "!TID!" DELETE LIVEFW
if !RISK_COUNT! GTR 0 (
    call :ConfirmTripleDanger "!SC_TAG! Remove UEFI NVRAM entry" "!TNAME!" "!TID!" 1
    if not "!TRIPLE_OK!"=="1" goto :Menu2_UefiFw
) else (
    set "RM_ANS="
    call :ReadInput RM_ANS " !SC_TAG! Remove UEFI NVRAM entry [!TNAME!] (!TID!)? [Y/N]: "
    if /i not "!RM_ANS!"=="Y" goto :Menu2_UefiFw
)

call :ConfirmBitLockerRisk "Remove UEFI entry !TNAME!"
if not "!BL_OK!"=="1" goto :Menu2_UefiFw

call :SnapshotFw TX_RMFW
call :ConfirmSnapOrAsk
if not "!SNAP_ASK_OK!"=="1" goto :Menu2_UefiFw
if /i "!FWBOOTSEQ_ID!"=="!TID!" call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
call :RunBcdLive /delete !TID! /f
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Removed UEFI entry "!TNAME!" (!TID!).
    call :LoadBcdData
) else (
    echo [ERROR] Failed to delete NVRAM entry:
    type "!CMD_OUT!"
    call :IsInList FW !FW_COUNT! "!TID!" IN_FW_FALLBACK
    if "!IN_FW_FALLBACK!"=="1" if !FW_COUNT! GTR 1 (
        echo.
        set "HF_ANS="
        call :ReadInput HF_ANS " Motherboard may write-protect this entry. Hide from UEFI order instead? [Y/N]: "
        if /i "!HF_ANS!"=="Y" (
            call :UpdateFwDisplayOrder REMOVE "!TID!"
            if "!LAST_RC!"=="0" (
                set "MADE_CHANGES=1"
                echo [OK] Hidden "!TNAME!" from UEFI boot order.
                call :LoadBcdData
            ) else (
                type "!CMD_OUT!"
            )
        )
    )
)
pause
goto :Menu2_UefiFw

rem ============================================================================
rem  MENU 3: ALL ENTRIES, SMART DIAGNOSIS, CLONE & DELETE (WITH PAGINATION)
rem ============================================================================
:Menu3_AllEntries
set "ALL_FLT=1"
set "ALL_KW="
set "ALL_PAGE=1"
set "ALL_PERPAGE=8"
:Menu3_Loop
for /l %%I in (1,1,200) do (
    set "ALL_ID_%%I="
    set "ALL_NAME_%%I="
    set "ALL_SRC_%%I="
    set "ALL_LINE1_%%I="
    set "ALL_LINE2_%%I="
)
set "ALL_CNT=0"
set "ALL_TRUNC=0"

for /l %%I in (1,1,!E_COUNT!) do (
    set "EID=!E_ID_%%I!"
    set "ESRC=!E_SRC_%%I!"
    set "EINST=!E_IN_STORE_%%I!"
    set "EINFW=!E_IN_LIVEFW_%%I!"
    set "EDESC=!E_DESC_%%I!"
    set "ETYPE=!E_TYPE_%%I!"
    set "EDIAG=!E_DIAG_%%I!"
    set "EDEV=!E_DEV_%%I!"
    set "EPTH=!E_PATH_%%I!"
    set "EISOS=!E_ISOS_%%I!"
    set "EISFW=!E_ISFW_%%I!"
    set "EISPROT=!E_ISPROT_%%I!"
    set "EISWINRE=!E_ISWINRE_%%I!"
    set "EISHIB=!E_ISHIB_%%I!"

    set "M_POS=0"
    set "F_POS=0"
    if "!EINST!"=="1" call :FindIndexInList MENU !MENU_COUNT! "!EID!" M_POS
    if "!EINFW!"=="1" call :FindIndexInList FW !FW_COUNT! "!EID!" F_POS

    set "PASS_FLT=1"
    if "!ALL_FLT!"=="2" (
        if /i "!EDIAG!"=="OK" set "PASS_FLT=0"
        if /i "!EDIAG!"=="NOT-CHECKED" set "PASS_FLT=0"
    )
    if "!ALL_FLT!"=="3" (
        if !M_POS! GTR 0 set "PASS_FLT=0"
        if !F_POS! GTR 0 set "PASS_FLT=0"
        if "!EISPROT!"=="1" set "PASS_FLT=0"
        if "!EISWINRE!"=="1" set "PASS_FLT=0"
        if "!EISHIB!"=="1" set "PASS_FLT=0"
    )
    if "!ALL_FLT!"=="4" if not "!EISOS!"=="1" set "PASS_FLT=0"
    if "!ALL_FLT!"=="5" (
        set "IS_ANY_FW=0"
        if "!EISFW!"=="1" set "IS_ANY_FW=1"
        if !F_POS! GTR 0 set "IS_ANY_FW=1"
        if "!IS_ANY_FW!"=="0" set "PASS_FLT=0"
    )

    if "!PASS_FLT!"=="1" if defined ALL_KW (
        set "HAY=!EDESC! !ETYPE! !EDEV! !EPTH! !EID! !EDIAG! !ESRC!"
        call :CheckSubstringInsensitive HAY ALL_KW KW_HIT
        if not "!KW_HIT!"=="1" set "PASS_FLT=0"
    )

    if "!PASS_FLT!"=="1" (
        if !ALL_CNT! LSS 200 (
            set /a ALL_CNT+=1
            set "ALL_ID_!ALL_CNT!=!EID!"
            set "ALL_NAME_!ALL_CNT!=!EDESC!"
            if "!EINST!"=="1" if "!EINFW!"=="1" (
                set "ALL_SRC_!ALL_CNT!=BOTH"
                set "SRC_TAG=[BCD+NVRAM]"
            ) else if "!EINFW!"=="1" (
                set "ALL_SRC_!ALL_CNT!=LIVEFW"
                set "SRC_TAG=[NVRAM]"
            ) else (
                set "ALL_SRC_!ALL_CNT!=STORE"
                set "SRC_TAG=[BCD]"
            )

            set "ST_TAG="
            if !M_POS! GTR 0 set "ST_TAG=!ST_TAG!Menu#!M_POS! "
            if !F_POS! GTR 0 set "ST_TAG=!ST_TAG!UEFI#!F_POS! "
            if not defined ST_TAG (
                if "!EISPROT!"=="1" (
                    set "ST_TAG=[SYS-PROT]"
                ) else if "!EISWINRE!"=="1" (
                    set "ST_TAG=[WinRE]"
                ) else if "!EISHIB!"=="1" (
                    set "ST_TAG=[HIBER]"
                ) else (
                    set "ST_TAG=[HIDDEN]"
                )
            )
            call :PadRight "!ALL_CNT!" 3 PNUM
            call :PadRight "!ST_TAG!" 11 PST
            call :PadRight "!EDIAG!" 13 PDIAG
            set "ALL_LINE1_!ALL_CNT!= !PNUM! !PST! !PDIAG! !SRC_TAG! !EDESC!"
            if defined EPTH (
                set "ALL_LINE2_!ALL_CNT!=                               ^> !EDEV! !EPTH!  ^|  !EID!"
            ) else (
                set "ALL_LINE2_!ALL_CNT!=                               ^> !EID!"
            )
        ) else (
            set "ALL_TRUNC=1"
        )
    )
)

set "SHOW_ORP=0"
if "!ALL_FLT!"=="1" set "SHOW_ORP=1"
if "!ALL_FLT!"=="2" set "SHOW_ORP=1"
if "!SHOW_ORP!"=="1" if !ORP_COUNT! GTR 0 (
    for /l %%I in (1,1,!ORP_COUNT!) do (
        set "OID=!ORP_ID_%%I!"
        set "OSRC=!ORP_SRC_%%I!"
        set "PASS_O=1"
        if defined ALL_KW (
            set "HAY=(Orphaned) !OID! !OSRC!"
            call :CheckSubstringInsensitive HAY ALL_KW KW_HIT
            if not "!KW_HIT!"=="1" set "PASS_O=0"
        )
        if "!PASS_O!"=="1" (
            if !ALL_CNT! LSS 200 (
                set /a ALL_CNT+=1
                set "ALL_ID_!ALL_CNT!=!OID!"
                set "ALL_NAME_!ALL_CNT!=(Orphaned Reference)"
                set "ALL_SRC_!ALL_CNT!=!OSRC!"
                call :PadRight "!ALL_CNT!" 3 PNUM
                call :PadRight "[ORPHAN]" 11 PST
                call :PadRight "MISSING-DEF" 13 PDIAG
                set "ALL_LINE1_!ALL_CNT!= !PNUM! !PST! !PDIAG! [!OSRC!] (Orphaned Reference - Missing Definition)"
                set "ALL_LINE2_!ALL_CNT!=                               ^> !OID!"
            ) else (
                set "ALL_TRUNC=1"
            )
        )
    )
)

set /a ALL_MAXP=(!ALL_CNT! + !ALL_PERPAGE! - 1) / !ALL_PERPAGE!
if !ALL_MAXP! LSS 1 set "ALL_MAXP=1"
if !ALL_PAGE! GTR !ALL_MAXP! set "ALL_PAGE=!ALL_MAXP!"
if !ALL_PAGE! LSS 1 set "ALL_PAGE=1"
set /a PG_START=(!ALL_PAGE! - 1) * !ALL_PERPAGE! + 1
set /a PG_END=!PG_START! + !ALL_PERPAGE! - 1
if !PG_END! GTR !ALL_CNT! set "PG_END=!ALL_CNT!"

cls
call :PrintHeader
set "FLT_LBL=All Entries"
if "!ALL_FLT!"=="2" set "FLT_LBL=Warnings / Orphaned Only"
if "!ALL_FLT!"=="3" set "FLT_LBL=Not in Menu Only"
if "!ALL_FLT!"=="4" set "FLT_LBL=Windows OS Loaders Only"
if "!ALL_FLT!"=="5" set "FLT_LBL=UEFI Firmware Entries Only"
set "KW_LBL=(None)"
if defined ALL_KW set "KW_LBL=!ALL_KW!"
echo  [ 3. ALL ENTRIES, SMART DIAGNOSIS, CLONE ^& DELETE ]  Page !ALL_PAGE!/!ALL_MAXP! (!ALL_CNT! shown)
echo  Filter: [!FLT_LBL!]   ^|   Search: [!KW_LBL!]
if "!ALL_TRUNC!"=="1" echo  [NOTE] Display list truncated at 200 items. Narrow down using [F] or [S].
echo --------------------------------------------------------------------------------
if !ALL_CNT! EQU 0 (
    echo  ^(No entries match the current filter/search.^)
) else (
    for /l %%I in (!PG_START!,1,!PG_END!) do (
        echo(!ALL_LINE1_%%I!
        echo(!ALL_LINE2_%%I!
    )
)
echo --------------------------------------------------------------------------------
echo  View   : [N] Next Page   [P] Prev Page   [F] Category   [S] Search   [C] Clear
echo  Actions:
echo   [1] Add to Boot Menu (Bottom)       [4] Rename Entry
echo   [2] Add to UEFI Order (Bottom)      [5] Delete Entry (/delete /f) / Clear Orphan
echo   [3] Clone OS Entry (/copy)          [V] View Raw Entry Details
echo   [0] Back to Main Menu
echo --------------------------------------------------------------------------------
set "S_OPT="
call :ReadInput S_OPT " Select action: "
if "!EOF_HIT!"=="1" (
    set "EXIT_CODE=2"
    goto :CleanupAndExit
)
if "!S_OPT!"=="0" goto :MainMenu
if /i "!S_OPT!"=="N" (
    if !ALL_PAGE! LSS !ALL_MAXP! set /a ALL_PAGE+=1
    goto :Menu3_Loop
)
if /i "!S_OPT!"=="P" (
    if !ALL_PAGE! GTR 1 set /a ALL_PAGE-=1
    goto :Menu3_Loop
)
if /i "!S_OPT!"=="F" (
    echo   1=All  2=Warnings/Orphan  3=Not in Menu  4=OS Loaders  5=UEFI Firmware
    set "NF_OPT="
    call :ReadInput NF_OPT " Category [1-5]: "
    call :ValidateIndex "!NF_OPT!" 5 NF_IDX
    if defined NF_IDX (
        set "ALL_FLT=!NF_IDX!"
        set "ALL_PAGE=1"
    )
    goto :Menu3_Loop
)
if /i "!S_OPT!"=="S" (
    set "NKW="
    call :ReadInput NKW " Enter search keyword (blank=clear): "
    if not defined NKW (
        set "ALL_KW="
        set "ALL_PAGE=1"
        goto :Menu3_Loop
    )
    call :SanitizeSearchKw NKW SAFE_KW
    if "!SKW_OK!"=="1" (
        set "ALL_KW=!SAFE_KW!"
        set "ALL_PAGE=1"
    ) else (
        pause
    )
    goto :Menu3_Loop
)
if /i "!S_OPT!"=="C" (
    set "ALL_FLT=1"
    set "ALL_KW="
    set "ALL_PAGE=1"
    goto :Menu3_Loop
)
if /i "!S_OPT!"=="V" (
    call :PromptSelectFromList ALL !ALL_CNT! SEL_ID SEL_NAME SEL_SRC
    if defined SEL_ID call :ShowRawById "!SEL_ID!" "!SEL_SRC!"
    goto :Menu3_Loop
)
if "!READ_ONLY_MODE!"=="1" (
    echo [BLOCKED] Read-only mode active; write actions disabled.
    pause
    goto :Menu3_Loop
)
if "!S_OPT!"=="1" goto :M3_AddToMenu
if "!S_OPT!"=="2" goto :M3_AddToFw
if "!S_OPT!"=="3" goto :M3_CopyEntry
if "!S_OPT!"=="4" goto :M3_Rename
if "!S_OPT!"=="5" goto :M3_Delete
goto :Menu3_Loop

:M3_AddToMenu
if "!NVRAM_ONLY!"=="1" (
    echo [INFO] No disk BCD is loaded (NVRAM-only mode).
    pause
    goto :Menu3_Loop
)
call :PromptSelectFromList ALL !ALL_CNT! TID TNAME TSRC
if not defined TID goto :Menu3_Loop
if /i "!TSRC!"=="LIVEFW" (
    echo [BLOCKED] This entry belongs to motherboard NVRAM, not the active BCD store.
    pause
    goto :Menu3_Loop
)
call :FindEntryById "!TID!" EIX STORE
if !EIX! EQU 0 (
    echo [WARN] Orphaned entries with no definition cannot be added.
    pause
    goto :Menu3_Loop
)
for %%K in (!EIX!) do (
    set "E_WINRE=!E_ISWINRE_%%K!"
    set "E_HIB=!E_ISHIB_%%K!"
    set "E_DEVOPT=!E_ISDEVOPT_%%K!"
    set "E_OS=!E_ISOS_%%K!"
)
call :IsProtectedGuid "!TID!" IS_PROT
if "!IS_PROT!"=="1" (
    echo [WARN] System reserved containers/managers cannot be added to Boot Menu.
    pause
    goto :Menu3_Loop
)
call :IsInList MENU !MENU_COUNT! "!TID!" IN_M
if "!IN_M!"=="1" (
    echo [INFO] This entry is already in the Boot Menu.
    pause
    goto :Menu3_Loop
)
if "!E_WINRE!"=="1" (
    echo [BLOCKED] WinRE recovery entries cannot be added to Boot Menu.
    pause
    goto :Menu3_Loop
)
if "!E_HIB!"=="1" (
    echo [BLOCKED] Hibernate resume entries cannot be added to Boot Menu.
    pause
    goto :Menu3_Loop
)
if "!E_DEVOPT!"=="1" (
    echo [BLOCKED] Device Options containers cannot be added to Boot Menu.
    pause
    goto :Menu3_Loop
)
call :GetScopeTag STORE SC_TAG
if not "!E_OS!"=="1" (
    set "AO_ANS="
    call :ReadInput AO_ANS " !SC_TAG! [!TNAME!] is not a standard Windows OS loader. Add anyway? [Y/N]: "
    if /i not "!AO_ANS!"=="Y" goto :Menu3_Loop
) else (
    set "AO_ANS="
    call :ReadInput AO_ANS " !SC_TAG! Add [!TNAME!] to bottom of Boot Menu? [Y/N]: "
    if /i not "!AO_ANS!"=="Y" goto :Menu3_Loop
)
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu3_Loop
call :RunBcd /displayorder !TID! /addlast
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Added "!TNAME!" to the bottom of the Boot Menu.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to add entry:
    type "!CMD_OUT!"
)
pause
goto :Menu3_Loop

:M3_AddToFw
if not "!IS_UEFI!"=="1" (
    echo [INFO] UEFI firmware order is unavailable in current firmware mode (!FW_MODE_TXT!).
    pause
    goto :Menu3_Loop
)
if "!FW_READ_ONLY!"=="1" (
    echo [BLOCKED] UEFI NVRAM order could not be verified; NVRAM writes locked.
    pause
    goto :Menu3_Loop
)
call :PromptSelectFromList ALL !ALL_CNT! TID TNAME TSRC
if not defined TID goto :Menu3_Loop
if /i "!TID!"=="!FWBOOTMGR_ID!" (
    echo [WARN] Cannot add {fwbootmgr} to its own order.
    pause
    goto :Menu3_Loop
)
if /i "!TSRC!"=="STORE" if /i not "!TID!"=="!BOOTMGR_ID!" (
    echo [BLOCKED] This entry belongs to the offline disk BCD store and cannot be added
    echo           directly to live motherboard UEFI NVRAM.
    pause
    goto :Menu3_Loop
)
call :FindEntryById "!TID!" EIX LIVEFW
if !EIX! EQU 0 if /i "!TID!"=="!BOOTMGR_ID!" call :FindEntryById "!TID!" EIX STORE
if !EIX! EQU 0 (
    echo [WARN] Orphaned entries with no definition cannot be added.
    pause
    goto :Menu3_Loop
)
for %%K in (!EIX!) do (
    set "E_WINRE=!E_ISWINRE_%%K!"
    set "E_HIB=!E_ISHIB_%%K!"
    set "E_DEVOPT=!E_ISDEVOPT_%%K!"
    set "E_OS=!E_ISOS_%%K!"
)
call :IsProtectedGuid "!TID!" IS_PROT
if "!IS_PROT!"=="1" if /i not "!TID!"=="!BOOTMGR_ID!" (
    echo [BLOCKED] Protected system/settings containers (!TID!) cannot be added to UEFI order.
    pause
    goto :Menu3_Loop
)
call :IsInList FW !FW_COUNT! "!TID!" IN_F
if "!IN_F!"=="1" (
    echo [INFO] This entry is already in the UEFI boot order.
    pause
    goto :Menu3_Loop
)
if "!E_WINRE!"=="1" (
    echo [BLOCKED] WinRE recovery entries cannot be added to UEFI order.
    pause
    goto :Menu3_Loop
)
if "!E_HIB!"=="1" (
    echo [BLOCKED] Hibernate resume entries cannot be added to UEFI order.
    pause
    goto :Menu3_Loop
)
if "!E_DEVOPT!"=="1" (
    echo [BLOCKED] Device Options containers cannot be added to UEFI order.
    pause
    goto :Menu3_Loop
)
call :GetScopeTag LIVEFW SC_TAG
if "!E_OS!"=="1" (
    set "AF_ANS="
    call :ReadInput AF_ANS " !SC_TAG! [!TNAME!] is an internal BCD OS loader, not a UEFI app. Add anyway? [Y/N]: "
    if /i not "!AF_ANS!"=="Y" goto :Menu3_Loop
) else (
    set "AF_ANS="
    call :ReadInput AF_ANS " !SC_TAG! Add [!TNAME!] to bottom of UEFI boot order? [Y/N]: "
    if /i not "!AF_ANS!"=="Y" goto :Menu3_Loop
)
call :ConfirmBitLockerRisk "Add [!TNAME!] to UEFI boot order"
if not "!BL_OK!"=="1" goto :Menu3_Loop

call :SnapshotFw TX_ADDFW
call :ConfirmSnapOrAsk
if not "!SNAP_ASK_OK!"=="1" goto :Menu3_Loop
call :UpdateFwDisplayOrder ADDLAST "!TID!"
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Added "!TNAME!" to the bottom of UEFI boot order.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to add to UEFI order:
    type "!CMD_OUT!"
)
pause
goto :Menu3_Loop

:M3_CopyEntry
if "!NVRAM_ONLY!"=="1" (
    echo [INFO] No disk BCD is loaded (NVRAM-only mode).
    pause
    goto :Menu3_Loop
)
call :PromptSelectFromList ALL !ALL_CNT! TID TNAME TSRC
if not defined TID goto :Menu3_Loop
if /i "!TSRC!"=="LIVEFW" (
    echo [BLOCKED] Only OS loaders in the active BCD store can be cloned.
    pause
    goto :Menu3_Loop
)
call :FindEntryById "!TID!" EIX STORE
if !EIX! EQU 0 (
    echo [WARN] Orphaned entries cannot be cloned.
    pause
    goto :Menu3_Loop
)
for %%K in (!EIX!) do set "E_OS=!E_ISOS_%%K!"
if not "!E_OS!"=="1" (
    echo [INFO] Only Windows OS Loader entries can be cloned with /copy.
    pause
    goto :Menu3_Loop
)
set "CP_NAME="
call :ReadInput CP_NAME " Enter display name for test clone (Enter for '!TNAME! (Test)', C to cancel): "
if "!EOF_HIT!"=="1" goto :Menu3_Loop
if not defined CP_NAME set "CP_NAME=!TNAME! (Test)"
call :SanitizeName CP_NAME SAFE_CP
if not "!SAN_OK!"=="1" (
    pause
    goto :Menu3_Loop
)
if /i "!SAFE_CP!"=="C" goto :Menu3_Loop
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu3_Loop
call :RunBcd /copy !TID! /d "!SAFE_CP!"
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    call :ExtractGuidFromCmdOut NEW_CP_GUID
    if defined NEW_CP_GUID (
        call :RunBcd /displayorder !NEW_CP_GUID! /addlast
        if "!LAST_RC!"=="0" (
            echo [OK] Cloned "!SAFE_CP!" and added to the bottom of Boot Menu.
        ) else (
            echo [PARTIAL] Cloned "!SAFE_CP!" (!NEW_CP_GUID!), but failed to add to Boot Menu:
            type "!CMD_OUT!"
        )
    ) else (
        echo [PARTIAL] /copy succeeded, but could not parse new GUID; check hidden entries.
    )
    call :LoadBcdData
) else (
    echo [ERROR] Clone failed:
    type "!CMD_OUT!"
)
pause
goto :Menu3_Loop

:M3_Rename
call :PromptSelectFromList ALL !ALL_CNT! TID TNAME TSRC
if not defined TID goto :Menu3_Loop
call :DoRenameEntry "!TID!" "!TSRC!"
goto :Menu3_Loop

:M3_Delete
call :PromptSelectFromList ALL !ALL_CNT! TID TNAME TSRC
if not defined TID goto :Menu3_Loop
call :IsProtectedGuid "!TID!" IS_PROT
if "!IS_PROT!"=="1" (
    echo [BLOCKED] "!TNAME!" (!TID!) is a core protected BCD structure and cannot be deleted.
    pause
    goto :Menu3_Loop
)
call :FindEntryById "!TID!" EIX "!TSRC!"
if !EIX! EQU 0 (
    set "IN_M_ORP=0"
    set "IN_F_ORP=0"
    if /i "!TSRC!"=="STORE" call :IsInList MENU !MENU_COUNT! "!TID!" IN_M_ORP
    if /i "!TSRC!"=="BOTH" call :IsInList MENU !MENU_COUNT! "!TID!" IN_M_ORP
    if /i "!TSRC!"=="LIVEFW" call :IsInList FW !FW_COUNT! "!TID!" IN_F_ORP
    if /i "!TSRC!"=="BOTH" call :IsInList FW !FW_COUNT! "!TID!" IN_F_ORP
    if "!IN_F_ORP!"=="1" if "!FW_READ_ONLY!"=="1" (
        echo [BLOCKED] NVRAM-RO is active; cannot modify {fwbootmgr} displayorder.
        pause
        goto :Menu3_Loop
    )
    if "!IN_F_ORP!"=="1" if !FW_COUNT! LEQ 1 (
        echo [WARN] At least one entry must remain in UEFI boot order.
        pause
        goto :Menu3_Loop
    )
    if "!IN_M_ORP!"=="1" if !MENU_COUNT! LEQ 1 (
        echo [WARN] At least one entry must remain in Boot Menu order.
        pause
        goto :Menu3_Loop
    )
    call :GetScopeTag "!TSRC!" SC_TAG
    set "ORP_ANS="
    call :ReadInput ORP_ANS " !SC_TAG! !TID! has no definition (orphaned). Remove from displayorder? [Y/N]: "
    if /i not "!ORP_ANS!"=="Y" goto :Menu3_Loop
    if "!IN_F_ORP!"=="1" (
        call :ConfirmBitLockerRisk "Remove orphaned UEFI reference !TID!"
        if not "!BL_OK!"=="1" goto :Menu3_Loop
    )
    if "!IN_M_ORP!"=="1" (
        call :AutoBackup TX_ORP
        if not "!BAK_OK!"=="1" (
            set "OB_ANS="
            call :ReadInput OB_ANS " [WARN] Auto-backup failed before orphan removal^^! Continue anyway? [Y/N]: "
            if /i not "!OB_ANS!"=="Y" goto :Menu3_Loop
        )
    )
    set "ORP_ERR=0"
    if "!IN_M_ORP!"=="1" (
        call :RunBcd /displayorder !TID! /remove
        if not "!LAST_RC!"=="0" (
            set "ORP_ERR=1"
            type "!CMD_OUT!"
        ) else (
            set "MADE_CHANGES=1"
        )
    )
    if "!IN_F_ORP!"=="1" (
        call :SnapshotFw TX_ORP
        call :UpdateFwDisplayOrder REMOVE "!TID!"
        if not "!LAST_RC!"=="0" (
            set "ORP_ERR=1"
            type "!CMD_OUT!"
        ) else (
            set "MADE_CHANGES=1"
        )
    )
    if "!ORP_ERR!"=="0" (
        echo [OK] Orphaned reference !TID! cleared.
    ) else (
        echo [ERROR] Failed to remove orphaned reference !TID!.
    )
    call :LoadBcdData
    pause
    goto :Menu3_Loop
)

call :RevalidateBeforeWrite "!TID!" "!TSRC!" REV_OK
if not "!REV_OK!"=="1" goto :Menu3_Loop

for %%K in (!EIX!) do (
    set "E_WINRE=!E_ISWINRE_%%K!"
    set "E_HIB=!E_ISHIB_%%K!"
    set "E_INFW_DEL=!E_IN_LIVEFW_%%K!"
    set "E_ISFW_DEL=!E_ISFW_%%K!"
)
if "!E_WINRE!"=="1" (
    set "WR_ANS="
    call :ReadInput WR_ANS " [WARN] [!TNAME!] is a WinRE Recovery entry. Deleting breaks Windows Recovery^^! Continue? [Y/N]: "
    if /i not "!WR_ANS!"=="Y" goto :Menu3_Loop
) else if "!E_HIB!"=="1" (
    set "HB_ANS="
    call :ReadInput HB_ANS " [WARN] [!TNAME!] is a Hibernate Resume entry. Deleting breaks hibernation resume^^! Continue? [Y/N]: "
    if /i not "!HB_ANS!"=="Y" goto :Menu3_Loop
)

set "DEL_IS_FW=0"
if /i "!TSRC!"=="LIVEFW" set "DEL_IS_FW=1"
if /i "!TSRC!"=="BOTH" set "DEL_IS_FW=1"
if "!E_INFW_DEL!"=="1" set "DEL_IS_FW=1"
if /i not "!TSRC!"=="STORE" if "!E_ISFW_DEL!"=="1" set "DEL_IS_FW=1"

set "WAS_DEF_DEL=0"
if /i not "!TSRC!"=="LIVEFW" if /i "!TID!"=="!DEFAULT_ID!" set "WAS_DEF_DEL=1"
call :IsInList MENU !MENU_COUNT! "!TID!" DEL_IN_MENU
if "!DEL_IN_MENU!"=="1" if !MENU_COUNT! LEQ 1 (
    echo [BLOCKED] This is the only Boot Menu entry; refusing to delete the last entry.
    pause
    goto :Menu3_Loop
)
if "!E_INFW_DEL!"=="1" if !FW_COUNT! LEQ 1 (
    echo [BLOCKED] This is the only UEFI boot order entry; refusing to delete the last entry.
    pause
    goto :Menu3_Loop
)

call :GetScopeTag "!TSRC!" SC_TAG
call :CheckBootPathRisks "!TID!" DELETE "!TSRC!"
if !RISK_COUNT! GTR 0 (
    call :ConfirmTripleDanger "!SC_TAG! Permanently delete entry (/delete /f)" "!TNAME!" "!TID!" !DEL_IS_FW!
    if not "!TRIPLE_OK!"=="1" goto :Menu3_Loop
) else (
    set "DL_ANS="
    call :ReadInput DL_ANS " !SC_TAG! Permanently delete [!TNAME!] (!TID!)? This cannot be undone. [Y/N]: "
    if /i not "!DL_ANS!"=="Y" goto :Menu3_Loop
)

if "!DEL_IS_FW!"=="1" (
    call :ConfirmBitLockerRisk "Delete UEFI entry [!TNAME!]"
    if not "!BL_OK!"=="1" goto :Menu3_Loop
)

if /i not "!TSRC!"=="LIVEFW" (
    call :AutoBackup TX_DEL
    if not "!BAK_OK!"=="1" (
        set "DB_ANS="
        call :ReadInput DB_ANS " [WARN] Auto-backup failed before deletion^^! Proceed without backup? [Y/N]: "
        if /i not "!DB_ANS!"=="Y" goto :Menu3_Loop
    )
) else (
    echo  [NOTE] Deleting from UEFI NVRAM only (disk BCD is untouched; NVRAM snapshot saved).
)
if "!DEL_IS_FW!"=="1" if "!IS_UEFI!"=="1" (
    call :SnapshotFw TX_DEL
    call :ConfirmSnapOrAsk
    if not "!SNAP_ASK_OK!"=="1" goto :Menu3_Loop
)

if /i "!TSRC!"=="LIVEFW" (
    if /i "!FWBOOTSEQ_ID!"=="!TID!" call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
    call :RunBcdLive /delete !TID! /f
) else (
    if /i "!BOOTSEQ_ID!"=="!TID!" call :RunBcd /deletevalue {bootmgr} bootsequence
    if "!IS_OFFLINE!"=="0" if /i "!FWBOOTSEQ_ID!"=="!TID!" call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
    call :RunBcd /delete !TID! /f
)
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Permanently deleted "!TNAME!" (!TID!).
    if /i "!TSRC!"=="STORE" if "!IS_OFFLINE!"=="1" (
        call :FindEntryById "!TID!" STILL_LFW LIVEFW
        if !STILL_LFW! GTR 0 (
            echo  [NOTE] A matching GUID still exists in live motherboard UEFI NVRAM (not modified).
        )
    )
    call :LoadBcdData
    if "!WAS_DEF_DEL!"=="1" if "!NVRAM_ONLY!"=="0" if !MENU_COUNT! GTR 0 (
        set "NEW_FIRST=!MENU_ID_1!"
        call :FindEntryById "!NEW_FIRST!" NFIX STORE
        if !NFIX! GTR 0 (
            for %%K in (!NFIX!) do set "NF_NAME=!E_DESC_%%K!"
            set "SD_ANS="
            call :ReadInput SD_ANS " Deleted entry was default. Set new #1 [!NF_NAME!] as default? [Y/N]: "
            if /i "!SD_ANS!"=="Y" (
                call :RunBcd /default !NEW_FIRST!
                call :LoadBcdData
            )
        )
    )
) else (
    echo [ERROR] Delete failed:
    type "!CMD_OUT!"
)
pause
goto :Menu3_Loop

rem ============================================================================
rem  MENU 4: ADVANCED BOOT PARAMETERS
rem ============================================================================
:Menu4_AdvParams
cls
call :PrintHeader
echo  [ 4. ADVANCED BOOT PARAMETERS ]
echo --------------------------------------------------------------------------------
if "!NVRAM_ONLY!"=="1" (
    echo  [INFO] No disk BCD is loaded (NVRAM-only mode). Use Menu 6 to load a BCD.
    echo --------------------------------------------------------------------------------
    pause
    goto :MainMenu
)
if not "!LOAD_STATUS!"=="LOADED" (
    echo  [ERROR] BCD store is not loaded (Status=!LOAD_STATUS!). Reload [R] first.
    echo --------------------------------------------------------------------------------
    pause
    goto :MainMenu
)
set "TO_DISP=!TIMEOUT_SEC! sec"
if "!TIMEOUT_INF!"=="1" set "TO_DISP=Infinite (timeout property removed)"
set "LOC_DISP=(Not Set)"
if defined BOOTMGR_LOCALE set "LOC_DISP=!BOOTMGR_LOCALE!"
set "DBM_DISP=No"
if "!DISP_BOOT_MENU!"=="1" set "DBM_DISP=Yes"

echo  Global {bootmgr} Settings:
echo    Timeout           : !TO_DISP!
echo    Boot Menu Locale  : !LOC_DISP!
echo    Always Show Menu  : !DBM_DISP!
echo --------------------------------------------------------------------------------
echo  Windows OS Loaders:
set "OS_CNT=0"
set "OS_TRUNC=0"
for /l %%I in (1,1,50) do set "OS_EIX_%%I="
for /l %%I in (1,1,!E_COUNT!) do (
    if "!E_IN_STORE_%%I!"=="1" if "!E_ISOS_%%I!"=="1" (
        if !OS_CNT! LSS 50 (
            set /a OS_CNT+=1
            set "OS_EIX_!OS_CNT!=%%I"
            set "OTAG="
            if /i "!E_ID_%%I!"=="!DEFAULT_ID!" set "OTAG=!OTAG![DEF] "
            set "POL_V=Standard (Default)"
            if defined E_POLICY_%%I (
                if /i "!E_POLICY_%%I!"=="Legacy" (
                    set "POL_V=Legacy"
                ) else if /i "!E_POLICY_%%I!"=="Standard" (
                    set "POL_V=Standard"
                ) else (
                    set "POL_V=Unknown(!E_POLICY_%%I!)"
                )
            )
            set "SB_V=Off"
            if defined E_SAFEBOOT_%%I (
                set "SB_V=!E_SAFEBOOT_%%I!"
                if /i "!E_SBALT_%%I!"=="Yes" set "SB_V=!SB_V!+AltShell"
            )
            set "TS_V=Off"
            if defined E_TESTSIGN_%%I (
                if /i "!E_TESTSIGN_%%I!"=="Yes" (
                    set "TS_V=On"
                ) else if /i "!E_TESTSIGN_%%I!"=="On" (
                    set "TS_V=On"
                ) else if /i "!E_TESTSIGN_%%I!"=="No" (
                    set "TS_V=Off(Explicit)"
                ) else if /i "!E_TESTSIGN_%%I!"=="Off" (
                    set "TS_V=Off(Explicit)"
                ) else (
                    set "TS_V=Unknown(!E_TESTSIGN_%%I!)"
                )
            )
            echo   [!OS_CNT!] !OTAG!!E_DESC_%%I!
            echo       Policy=!POL_V! ^| SafeBoot=!SB_V! ^| TestSign=!TS_V! ^| !E_ID_%%I!
        ) else (
            set "OS_TRUNC=1"
        )
    )
)
if !OS_CNT! EQU 0 echo   ^(No Windows OS Loader entries found.^)
if "!OS_TRUNC!"=="1" echo   [NOTE] OS list truncated at 50 entries.
echo --------------------------------------------------------------------------------
echo  Actions:
echo   [1] Set Boot Menu Timeout (sec)     [5] Set OS Menu Style (Standard / Legacy)
echo   [2] Set Infinite Wait (No Timeout)  [6] Set OS Safe Mode (Minimal / Net / Cmd)
echo   [3] Set Boot Menu Locale            [7] Toggle OS Driver Test Signing
echo   [4] Toggle Always Show Boot Menu    [0] Back to Main Menu
echo --------------------------------------------------------------------------------
set "S_OPT="
call :ReadInput S_OPT " Select action: "
if "!EOF_HIT!"=="1" (
    set "EXIT_CODE=2"
    goto :CleanupAndExit
)
if "!S_OPT!"=="0" goto :MainMenu
if "!READ_ONLY_MODE!"=="1" (
    echo [BLOCKED] Read-only mode active; write actions disabled.
    pause
    goto :Menu4_AdvParams
)
if "!S_OPT!"=="1" goto :M4_SetTimeout
if "!S_OPT!"=="2" goto :M4_InfTimeout
if "!S_OPT!"=="3" goto :M4_SetLocale
if "!S_OPT!"=="4" goto :M4_ToggleDispMenu
if "!S_OPT!"=="5" goto :M4_SetPolicy
if "!S_OPT!"=="6" goto :M4_SetSafeBoot
if "!S_OPT!"=="7" goto :M4_ToggleTestSign
goto :Menu4_AdvParams

:M4_SetTimeout
set "NEW_TO="
call :ReadInput NEW_TO " Enter timeout in seconds (0-999999, recommended 3-30): "
if "!NEW_TO!"=="" goto :Menu4_AdvParams
call :IsAllDigits "!NEW_TO!" DIG_OK
if not "!DIG_OK!"=="1" (
    echo [ERROR] Timeout must be a non-negative integer.
    pause
    goto :Menu4_AdvParams
)
call :StripLeadingZeros NEW_TO
if not "!NEW_TO:~6,1!"=="" (
    echo [ERROR] Timeout must be 999999 or less.
    pause
    goto :Menu4_AdvParams
)
if "!NEW_TO!"=="0" (
    set "T0_ANS="
    call :ReadInput T0_ANS " [WARN] 0 sec skips the boot menu at startup. Set timeout to 0 anyway? [Y/N]: "
    if /i not "!T0_ANS!"=="Y" goto :Menu4_AdvParams
) else if !NEW_TO! GTR 300 (
    set "T3_ANS="
    call :ReadInput T3_ANS " [NOTE] !NEW_TO! sec is over 5 minutes. Continue? [Y/N]: "
    if /i not "!T3_ANS!"=="Y" goto :Menu4_AdvParams
)
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu4_AdvParams
call :RunBcd /timeout !NEW_TO!
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Timeout updated to !NEW_TO! seconds.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to set timeout:
    type "!CMD_OUT!"
)
pause
goto :Menu4_AdvParams

:M4_InfTimeout
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu4_AdvParams
call :RunBcd /deletevalue {bootmgr} timeout
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Removed timeout (menu will wait indefinitely unless inherited).
    call :LoadBcdData
) else (
    echo [INFO] Timeout already unset or command returned:
    type "!CMD_OUT!"
)
pause
goto :Menu4_AdvParams

:M4_SetLocale
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu4_AdvParams
echo   [1] en-US   [2] zh-TW   [3] zh-HK   [4] zh-CN   [5] Custom   [C] Clear
set "LC_OPT="
call :ReadInput LC_OPT " Select preset [1-5, C] (blank=cancel): "
if "!LC_OPT!"=="" goto :Menu4_AdvParams
if /i "!LC_OPT!"=="C" (
    call :RunBcd /deletevalue {bootmgr} locale
    if "!LAST_RC!"=="0" set "MADE_CHANGES=1"
    call :LoadBcdData
    pause
    goto :Menu4_AdvParams
)
set "NEW_LOC="
if "!LC_OPT!"=="1" set "NEW_LOC=en-US"
if "!LC_OPT!"=="2" set "NEW_LOC=zh-TW"
if "!LC_OPT!"=="3" set "NEW_LOC=zh-HK"
if "!LC_OPT!"=="4" set "NEW_LOC=zh-CN"
if "!LC_OPT!"=="5" (
    call :ReadInput NEW_LOC " Enter custom locale tag (e.g. ja-JP, de-DE): "
)
if not defined NEW_LOC goto :Menu4_AdvParams
call :ValidateLocaleTag NEW_LOC SAFE_LOC
if not "!VLOC_OK!"=="1" (
    pause
    goto :Menu4_AdvParams
)
call :RunBcd /set {bootmgr} locale "!SAFE_LOC!"
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Boot menu locale set to !SAFE_LOC!.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to set locale:
    type "!CMD_OUT!"
)
pause
goto :Menu4_AdvParams

:M4_ToggleDispMenu
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu4_AdvParams
if "!DISP_BOOT_MENU!"=="1" (
    call :RunBcd /deletevalue {bootmgr} displaybootmenu
) else (
    call :RunBcd /set {bootmgr} displaybootmenu yes
)
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Updated displaybootmenu setting.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to update displaybootmenu:
    type "!CMD_OUT!"
)
pause
goto :Menu4_AdvParams

:M4_SetPolicy
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu4_AdvParams
call :PromptSelectOsEntry OS_IDX
if not defined OS_IDX goto :Menu4_AdvParams
for %%K in (!OS_IDX!) do set "EIX=!OS_EIX_%%K!"
for %%K in (!EIX!) do set "TID=!E_ID_%%K!"
echo   [1] Standard (Windows Blue Graphical Menu)
echo   [2] Legacy   (Classic Black Text Menu, Fastest)
set "P_OPT="
call :ReadInput P_OPT " Select policy [1-2]: "
set "P_VAL="
if "!P_OPT!"=="1" set "P_VAL=Standard"
if "!P_OPT!"=="2" set "P_VAL=Legacy"
if not defined P_VAL goto :Menu4_AdvParams
call :RunBcd /set !TID! bootmenupolicy !P_VAL!
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Set bootmenupolicy=!P_VAL!.
    if defined DEFAULT_ID if /i not "!TID!"=="!DEFAULT_ID!" (
        echo [NOTE] Boot menu UI style follows the [DEF] OS entry. Update [DEF] if needed.
    )
    call :LoadBcdData
) else (
    echo [ERROR] Failed:
    type "!CMD_OUT!"
)
pause
goto :Menu4_AdvParams

:M4_SetSafeBoot
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu4_AdvParams
call :PromptSelectOsEntry OS_IDX
if not defined OS_IDX goto :Menu4_AdvParams
for %%K in (!OS_IDX!) do set "EIX=!OS_EIX_%%K!"
for %%K in (!EIX!) do (
    set "TID=!E_ID_%%K!"
    set "CUR_SB=!E_SAFEBOOT_%%K!"
    set "CUR_SBA=!E_SBALT_%%K!"
)
echo   [1] Off (Normal Boot)
echo   [2] Minimal (Basic Safe Mode)
echo   [3] Network (Safe Mode with Networking)
echo   [4] AlternateShell (Safe Mode with Command Prompt)
set "SB_OPT="
call :ReadInput SB_OPT " Select Safe Mode [1-4]: "
set "SB_ERR=0"
if "!SB_OPT!"=="1" (
    if defined CUR_SB (
        call :RunBcd /deletevalue !TID! safeboot
        if not "!LAST_RC!"=="0" set "SB_ERR=1"
    )
    if defined CUR_SBA (
        call :RunBcd /deletevalue !TID! safebootalternateshell
        if not "!LAST_RC!"=="0" set "SB_ERR=1"
    )
    if "!SB_ERR!"=="0" (
        set "MADE_CHANGES=1"
        echo [OK] Safe Mode disabled (note: inherited settings may still apply if set globally).
    ) else (
        echo [ERROR] Failed to disable Safe Mode:
        type "!CMD_OUT!"
    )
    call :LoadBcdData
    pause
    goto :Menu4_AdvParams
)
if not "!SB_OPT!"=="2" if not "!SB_OPT!"=="3" if not "!SB_OPT!"=="4" goto :Menu4_AdvParams
call :ConfirmBitLockerRisk "Enable Safe Mode (safeboot)"
if not "!BL_OK!"=="1" goto :Menu4_AdvParams
if "!SB_OPT!"=="2" (
    call :RunBcd /set !TID! safeboot Minimal
    if not "!LAST_RC!"=="0" set "SB_ERR=1"
    if defined CUR_SBA call :RunBcd /deletevalue !TID! safebootalternateshell
)
if "!SB_OPT!"=="3" (
    call :RunBcd /set !TID! safeboot Network
    if not "!LAST_RC!"=="0" set "SB_ERR=1"
    if defined CUR_SBA call :RunBcd /deletevalue !TID! safebootalternateshell
)
if "!SB_OPT!"=="4" (
    call :RunBcd /set !TID! safeboot Minimal
    if not "!LAST_RC!"=="0" set "SB_ERR=1"
    call :RunBcd /set !TID! safebootalternateshell Yes
    if not "!LAST_RC!"=="0" set "SB_ERR=1"
)
if "!SB_ERR!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Safe Mode updated (remains active until switched back to Off).
) else (
    echo [ERROR] Failed to update Safe Mode:
    type "!CMD_OUT!"
)
call :LoadBcdData
pause
goto :Menu4_AdvParams

:M4_ToggleTestSign
call :EnsureSessionBackup
if not "!ESB_OK!"=="1" goto :Menu4_AdvParams
call :PromptSelectOsEntry OS_IDX
if not defined OS_IDX goto :Menu4_AdvParams
for %%K in (!OS_IDX!) do set "EIX=!OS_EIX_%%K!"
for %%K in (!EIX!) do (
    set "TID=!E_ID_%%K!"
    set "CUR_TS=!E_TESTSIGN_%%K!"
)
set "IS_TS_ON=0"
if /i "!CUR_TS!"=="Yes" set "IS_TS_ON=1"
if /i "!CUR_TS!"=="On" set "IS_TS_ON=1"
if "!IS_TS_ON!"=="1" (
    call :RunBcd /deletevalue !TID! testsigning
) else (
    call :ConfirmBitLockerRisk "Enable Driver Test Signing (testsigning)"
    if not "!BL_OK!"=="1" goto :Menu4_AdvParams
    call :RunBcd /set !TID! testsigning on
)
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Updated testsigning setting.
    call :LoadBcdData
) else (
    echo [ERROR] Failed (ensure Secure Boot is disabled in BIOS):
    type "!CMD_OUT!"
)
pause
goto :Menu4_AdvParams

:PromptSelectOsEntry
set "%~1="
if !OS_CNT! EQU 0 (
    echo [INFO] No Windows OS entries available.
    pause
    exit /b 1
)
set "OS_SEL="
call :ReadInput OS_SEL " Select target Windows OS [1-!OS_CNT!] (blank=cancel): "
if "!OS_SEL!"=="" exit /b 1
call :ValidateIndex "!OS_SEL!" !OS_CNT! O_IDX
if not defined O_IDX (
    echo [ERROR] Invalid selection.
    pause
    exit /b 1
)
set "%~1=!O_IDX!"
exit /b 0

rem ============================================================================
rem  MENU 5: BACKUP, RESTORE & DIAGNOSTIC REPORT
rem ============================================================================
:Menu5_BackupRestore
cls
call :PrintHeader
echo  [ 5. BACKUP, RESTORE ^& DIAGNOSTIC REPORT ]
echo --------------------------------------------------------------------------------
echo   [1] Manual Backup BCD to File
echo   [2] Restore BCD from Custom File
echo   [3] Restore BCD from Auto-Backup Folder (!BACKUP_DIR!)
echo   [4] Export Full Diagnostic Report (.txt)
echo   [D] Change Backup Directory
echo   [0] Back to Main Menu
echo --------------------------------------------------------------------------------
set "S_OPT="
call :ReadInput S_OPT " Select action: "
if "!EOF_HIT!"=="1" (
    set "EXIT_CODE=2"
    goto :CleanupAndExit
)
if "!S_OPT!"=="0" goto :MainMenu
if /i "!S_OPT!"=="D" (
    call :PromptChangeBackupDir
    goto :Menu5_BackupRestore
)
if "!S_OPT!"=="1" goto :M5_ManualBackup
if "!S_OPT!"=="2" (
    if "!READ_ONLY_MODE!"=="1" (
        echo [BLOCKED] Read-only mode active; restore disabled.
        pause
        goto :Menu5_BackupRestore
    )
    goto :M5_RestoreCustom
)
if "!S_OPT!"=="3" (
    if "!READ_ONLY_MODE!"=="1" (
        echo [BLOCKED] Read-only mode active; restore disabled.
        pause
        goto :Menu5_BackupRestore
    )
    goto :M5_RestoreAuto
)
if "!S_OPT!"=="4" goto :M5_ExportReport
goto :Menu5_BackupRestore

:M5_ManualBackup
if "!NVRAM_ONLY!"=="1" (
    echo [INFO] No disk BCD is loaded (NVRAM-only mode). Use [4] Export Report for NVRAM.
    pause
    goto :Menu5_BackupRestore
)
call :GetTimestampStamp TS_M
set "DEF_BAK=!BACKUP_DIR!\bcd_manual_!TS_M!.bcd"
set "DST="
call :ReadInput DST " Enter backup file path (Enter for '!DEF_BAK!', C to cancel): "
if not defined DST set "DST=!DEF_BAK!"
call :ValidateOutputFilePath DST VOF_OK
if "!VOF_OK!"=="CANCEL" goto :Menu5_BackupRestore
if not "!VOF_OK!"=="1" (
    pause
    goto :Menu5_BackupRestore
)

set "TMP_DST=!DST!.tmp_!RANDOM!"
if "!IS_OFFLINE!"=="1" (
    if not defined STORE_PATH (
        echo [ERROR] Offline STORE_PATH is not defined.
        pause
        goto :Menu5_BackupRestore
    )
    copy /y "!STORE_PATH!" "!TMP_DST!" >nul 2>&1
) else (
    call :RunBcdLive /export "!TMP_DST!"
)

set "VER_BAK=0"
if exist "!TMP_DST!" (
    for %%Z in ("!TMP_DST!") do (
        if %%~zZ GTR 0 (
            "!BCDEDIT!" /store "!TMP_DST!" /enum all /v >nul 2>&1
            if not errorlevel 1 set "VER_BAK=1"
        )
    )
)
if "!VER_BAK!"=="1" (
    if exist "!DST!" attrib -r "!DST!" >nul 2>&1
    move /y "!TMP_DST!" "!DST!" >nul 2>&1
    if not errorlevel 1 (
        echo [OK] Verified BCD backup saved to: !DST!
        call :LogLine "[ManualBackup] Verified backup saved to !DST!"
    ) else (
        del /f /q "!TMP_DST!" >nul 2>&1
        echo [ERROR] Failed to finalize backup file: !DST!
    )
) else (
    if exist "!TMP_DST!" del /f /q "!TMP_DST!" >nul 2>&1
    echo [ERROR] Backup failed or produced an invalid BCD file:
    if exist "!CMD_OUT!" type "!CMD_OUT!"
)
pause
goto :Menu5_BackupRestore

:M5_RestoreCustom
if "!NVRAM_ONLY!"=="1" (
    echo [INFO] No disk BCD is loaded (NVRAM-only mode).
    pause
    goto :Menu5_BackupRestore
)
set "SRC_BAK="
call :ReadInput SRC_BAK " Enter path to .bcd backup file to restore: "
call :HasBangInVar SRC_BAK RB_BANG
if not "!RB_BANG!"=="0" (
    echo [ERROR] Backup path cannot contain exclamation mark ^^! (or validation failed).
    pause
    goto :Menu5_BackupRestore
)
call :StripQuotes SRC_BAK
call :TrimSpaces SRC_BAK SRC_BAK
if "!SRC_BAK!"=="" goto :Menu5_BackupRestore
set "RB_I=0"
:RbWildLoop
set "RB_C=!SRC_BAK:~%RB_I%,1!"
if defined RB_C (
    if "!RB_C!"=="*" (
        echo [ERROR] Backup path cannot contain wildcard *.
        pause
        goto :Menu5_BackupRestore
    )
    if "!RB_C!"=="?" (
        echo [ERROR] Backup path cannot contain wildcard ?.
        pause
        goto :Menu5_BackupRestore
    )
    set /a RB_I+=1
    goto :RbWildLoop
)
call :ExecuteBcdRestore "!SRC_BAK!"
goto :Menu5_BackupRestore

:M5_RestoreAuto
if "!NVRAM_ONLY!"=="1" (
    echo [INFO] No disk BCD is loaded (NVRAM-only mode).
    pause
    goto :Menu5_BackupRestore
)
for /l %%I in (1,1,30) do set "AB_FILE_%%I="
set "AB_CNT=0"
if exist "!BACKUP_DIR!" (
    for /f usebackq^ delims^=^ eol^= %%F in (`dir /a-d /b /o-d "!BACKUP_DIR!\*.bcd" 2^>nul`) do (
        if !AB_CNT! LSS 30 (
            set /a AB_CNT+=1
            set "AB_FILE_!AB_CNT!=!BACKUP_DIR!\%%F"
            for %%M in ("!BACKUP_DIR!\%%F") do (
                echo   [!AB_CNT!] %%F   ^(%%~tM, %%~zM bytes^)
            )
        )
    )
)
if !AB_CNT! EQU 0 (
    echo [INFO] No .bcd files found in !BACKUP_DIR!.
    pause
    goto :Menu5_BackupRestore
)
set "AB_SEL="
call :ReadInput AB_SEL " Select auto-backup [1-!AB_CNT!] (blank=cancel): "
if "!AB_SEL!"=="" goto :Menu5_BackupRestore
call :ValidateIndex "!AB_SEL!" !AB_CNT! AB_IDX
if not defined AB_IDX (
    echo [ERROR] Invalid selection.
    pause
    goto :Menu5_BackupRestore
)
for %%K in (!AB_IDX!) do set "PICK_AB=!AB_FILE_%%K!"
call :ExecuteBcdRestore "!PICK_AB!"
goto :Menu5_BackupRestore

:ExecuteBcdRestore
set "R_SRC=%~1"
if not exist "!R_SRC!" (
    echo [ERROR] Backup file not found: "!R_SRC!"
    pause
    exit /b 1
)
if exist "!R_SRC!\*" (
    echo [ERROR] Path is a directory, not a file: "!R_SRC!"
    pause
    exit /b 1
)
set "R_TGT_LBL=LIVE SYSTEM BCD"
if "!IS_OFFLINE!"=="1" (
    if not defined STORE_PATH (
        echo [ERROR] Offline BCD store path is not defined.
        pause
        exit /b 1
    )
    set "R_TGT_LBL=!STORE_PATH!"
    for %%A in ("!STORE_PATH!") do set "NORM_CUR=%%~fA"
    for %%B in ("!R_SRC!") do set "NORM_BAK=%%~fB"
    if /i "!NORM_CUR!"=="!NORM_BAK!" (
        echo [WARN] Selected backup is the exact same file as the open offline BCD^^!
        pause
        exit /b 1
    )
)

rem --- Stage source file in WORKDIR FIRST so PruneOldFiles cannot delete it ---
set "STAGE_BAK=!WORKDIR!\restore_stage.bcd"
if exist "!STAGE_BAK!" del /f /q "!STAGE_BAK!" >nul 2>&1
copy /y "!R_SRC!" "!STAGE_BAK!" >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Failed to stage backup file into working directory.
    pause
    exit /b 1
)
if not exist "!STAGE_BAK!" (
    echo [ERROR] Staged backup file missing.
    pause
    exit /b 1
)

"!BCDEDIT!" /store "!STAGE_BAK!" /enum all /v >"!WORKDIR!\bak_chk.txt" 2>&1
if errorlevel 1 (
    echo [ERROR] Selected file is NOT a valid BCD store^^! Restore aborted.
    type "!WORKDIR!\bak_chk.txt"
    pause
    exit /b 1
)

rem --- Locale-independent Hive verification of staged backup ---
call :InspectBackupFile "!STAGE_BAK!"
if not "!BAK_INSPECT_OK!"=="1" (
    echo [ERROR] Unable to inspect backup BCD registry hive. Restore aborted.
    pause
    exit /b 1
)

set "RISK_COUNT=0"
if "!BAK_HAS_MGR!"=="0" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=Backup file is missing Windows Boot Manager ({bootmgr}) object"
)
if "!BAK_OS_CNT!"=="0" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=No Windows OS loader was found in this backup file"
)
if "!BAK_DEF_DANGLING!"=="1" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=Backup {default} identifier (!BAK_DEF_ID!) has no definition in backup"
)
if not defined BAK_DEF_ID (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=Backup {bootmgr} has no {default} element"
)
if not defined BAK_ORD_IDS (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=Backup {bootmgr} displayorder is empty or missing"
) else if defined BAK_DEF_ID (
    set "BAK_DEF_IN_ORD=0"
    for %%G in (!BAK_ORD_IDS!) do (
        if /i "%%G"=="!BAK_DEF_ID!" set "BAK_DEF_IN_ORD=1"
    )
    if "!BAK_DEF_IN_ORD!"=="0" (
        set /a RISK_COUNT+=1
        set "RISK_TXT_!RISK_COUNT!=Backup {default} is not in displayorder (hidden default)"
    )
)
if "!BAK_TO_ZERO!"=="1" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=Backup {bootmgr} timeout is 0 seconds (boot menu will be skipped)"
)
set "CHK_RES_CUR=0"
if "!IS_OFFLINE!"=="0" set "CHK_RES_CUR=1"
if "!OFFLINE_IS_LIVE_ESP!"=="1" set "CHK_RES_CUR=1"
if "!CHK_RES_CUR!"=="1" if defined CURRENT_ID (
    if "!BAK_HAS_CUR!"=="0" (
        set /a RISK_COUNT+=1
        set "RISK_TXT_!RISK_COUNT!=Backup does not contain currently running OS identifier (!CURRENT_ID!)"
    ) else if "!BAK_CUR_IN_ORD!"=="0" (
        set /a RISK_COUNT+=1
        set "RISK_TXT_!RISK_COUNT!=Current OS (!CURRENT_ID!) exists in backup but is hidden from displayorder"
    )
)

call :GetScopeTag STORE SC_TAG
if !RISK_COUNT! GTR 0 (
    call :ConfirmTripleDanger "!SC_TAG! Overwrite BCD with incomplete/risky backup" "!R_SRC!" "!R_TGT_LBL!" 0
    if not "!TRIPLE_OK!"=="1" exit /b 1
) else (
    set "RS_ANS="
    call :ReadInput RS_ANS " !SC_TAG! Overwrite [!R_TGT_LBL!] with [!R_SRC!]? (Current BCD backed up first) [Y/N]: "
    if /i not "!RS_ANS!"=="Y" exit /b 1
)

for %%N in ("!R_SRC!") do set "PRUNE_PROTECT_NAME=%%~nxN"
call :ConfirmBitLockerRisk "Restore BCD from backup"
if not "!BL_OK!"=="1" exit /b 1
call :AutoBackup TX_RES
if not "!BAK_OK!"=="1" (
    echo [FATAL ABORT] Mandatory auto-backup failed before restore^^!
    echo               Target BCD was NOT modified to prevent unrecoverable boot loss.
    pause
    exit /b 1
)

if "!IS_OFFLINE!"=="1" (
    attrib -r "!STORE_PATH!" >nul 2>&1
    copy /y "!STAGE_BAK!" "!STORE_PATH!" >nul 2>&1
    set "RES_COPY_RC=!ERRORLEVEL!"
    if not "!RES_COPY_RC!"=="0" set "RES_COPY_RC=1"
    if "!RES_COPY_RC!"=="0" (
        "!BCDEDIT!" /store "!STORE_PATH!" /enum all /v >nul 2>&1
        if errorlevel 1 set "RES_COPY_RC=2"
    )
    if "!RES_COPY_RC!"=="0" (
        set "MADE_CHANGES=1"
        echo [OK] Offline BCD restored from: !R_SRC!
        call :LogLine "[Restore] Offline copy !R_SRC! -> !STORE_PATH!"
        call :LoadBcdData
        if not "!LOAD_STATUS!"=="LOADED" (
            echo [WARN] Post-restore verification reported status=!LOAD_STATUS!. Check BCD!
        )
    ) else if "!RES_COPY_RC!"=="2" (
        set "MADE_CHANGES=1"
        echo [ERROR] Offline BCD was overwritten but verification failed: !STORE_PATH!
        echo         Use the pre-restore auto-backup in !BACKUP_DIR! to recover.
        call :LogLine "[Restore] Post-copy verification FAILED for !STORE_PATH!"
    ) else (
        echo [ERROR] Failed to overwrite offline BCD: !STORE_PATH!
    )
) else (
    call :RunBcdLive /import "!STAGE_BAK!"
    if "!LAST_RC!"=="0" (
        set "MADE_CHANGES=1"
        echo [OK] Live system BCD restored from: !R_SRC!
        call :LoadBcdData
        if not "!LOAD_STATUS!"=="LOADED" (
            echo [WARN] Post-restore verification reported status=!LOAD_STATUS!. Check BCD!
        )
    ) else (
        echo [ERROR] BCD /import failed:
        type "!CMD_OUT!"
    )
)
pause
exit /b 0

:InspectBackupFile
set "IBF_HIVE=%~1"
set "BAK_INSPECT_OK=0"
set "BAK_HAS_MGR=0"
set "BAK_OS_CNT=0"
set "BAK_DEF_ID="
set "BAK_DEF_DANGLING=0"
set "BAK_TO_ZERO=0"
set "BAK_HAS_CUR=0"
set "BAK_CUR_IN_ORD=0"
set "BAK_ALL_IDS="
set "BAK_ORD_IDS="

call :DumpHiveObjectsToFile "!IBF_HIVE!" "!WORKDIR!\bak_hive.txt" DHO_OK
if not "!DHO_OK!"=="1" exit /b 1
set "BAK_INSPECT_OK=1"

set "CUR_BGUID="
set "CUR_BSUB="
set "CUR_BEL="
set "BO_TYPE="
set "BO_DEF="
set "BO_TO="
set "BO_ORD="

for /f usebackq^ delims^=^ eol^= %%L in ("!WORKDIR!\bak_hive.txt") do (
    set "BHLN=%%L"
    call :ProcessBakHiveLine
)
if defined CUR_BGUID call :FlushBakHiveObj

if defined BAK_DEF_ID (
    set "BAK_DEF_DANGLING=1"
    for %%G in (!BAK_ALL_IDS!) do (
        if /i "%%G"=="!BAK_DEF_ID!" set "BAK_DEF_DANGLING=0"
    )
)
if defined CURRENT_ID (
    for %%G in (!BAK_ALL_IDS!) do (
        if /i "%%G"=="!CURRENT_ID!" set "BAK_HAS_CUR=1"
    )
    for %%G in (!BAK_ORD_IDS!) do (
        if /i "%%G"=="!CURRENT_ID!" set "BAK_CUR_IN_ORD=1"
    )
)
exit /b 0

:ProcessBakHiveLine
if not defined BHLN exit /b 0
set "BHLN=!BHLN:"=!"
if /i "!BHLN:~0,19!"=="HKEY_LOCAL_MACHINE\" (
    set "B_T3="
    set "B_G="
    set "B_S="
    set "B_E="
    for /f "tokens=3,4,5,6 delims=\" %%A in ("!BHLN!") do (
        set "B_T3=%%A"
        set "B_G=%%B"
        set "B_S=%%C"
        set "B_E=%%D"
    )
    if /i "!B_T3!"=="Objects" if defined B_G (
        if /i not "!B_G!"=="!CUR_BGUID!" (
            if defined CUR_BGUID call :FlushBakHiveObj
            set "CUR_BGUID=!B_G!"
            set "BO_TYPE="
            set "BO_DEF="
            set "BO_TO="
            set "BO_ORD="
        )
        set "CUR_BSUB=!B_S!"
        set "CUR_BEL=!B_E!"
    )
    exit /b 0
)
if not "!BHLN:~0,4!"=="    " exit /b 0
if not defined CUR_BGUID exit /b 0
set "BV_N="
set "BV_T="
set "BV_V="
for /f "tokens=1,2*" %%A in ("!BHLN!") do (
    set "BV_N=%%A"
    set "BV_T=%%B"
    set "BV_V=%%C"
)
if /i "!CUR_BSUB!"=="Description" if /i "!BV_N!"=="Type" (
    set "BO_TYPE=!BV_V!"
    exit /b 0
)
if /i "!CUR_BSUB!"=="Elements" if /i "!BV_N!"=="Element" (
    if /i "!CUR_BEL!"=="23000003" (
        call :ExtractGuidFromText BV_V BG_TMP
        if defined BG_TMP set "BO_DEF=!BG_TMP!"
    ) else if /i "!CUR_BEL!"=="24000001" (
        call :ExtractAllGuidsFromText BV_V BO_ORD
    ) else if /i "!CUR_BEL!"=="25000004" (
        call :DecodeBcdQwordLe "!BV_V!" BO_TO DQ_OK
    )
)
exit /b 0

:FlushBakHiveObj
if not defined CUR_BGUID exit /b 0
call :ValidateGuid "!CUR_BGUID!" B_VOK
if not "!B_VOK!"=="1" exit /b 0
call :ToLower "!CUR_BGUID!" B_LOW
set "BAK_ALL_IDS=!BAK_ALL_IDS! !B_LOW!"
if /i "!B_LOW!"=="!BOOTMGR_ID!" (
    set "BAK_HAS_MGR=1"
    if defined BO_DEF set "BAK_DEF_ID=!BO_DEF!"
    if defined BO_TO if "!BO_TO!"=="0" set "BAK_TO_ZERO=1"
    set "BAK_ORD_IDS=!BO_ORD!"
    exit /b 0
)
if /i "!BO_TYPE!"=="0x10200003" set /a BAK_OS_CNT+=1
exit /b 0

:M5_ExportReport
call :GetTimestampStamp TS_R
set "DEF_RPT=!BACKUP_DIR!\bcd_report_!TS_R!.txt"
set "RPT_DST="
call :ReadInput RPT_DST " Enter report output path (Enter for '!DEF_RPT!', C to cancel): "
if not defined RPT_DST set "RPT_DST=!DEF_RPT!"
call :ValidateOutputFilePath RPT_DST VOF_OK
if "!VOF_OK!"=="CANCEL" goto :Menu5_BackupRestore
if not "!VOF_OK!"=="1" (
    pause
    goto :Menu5_BackupRestore
)

set "RPT_TMP=!WORKDIR!\report_stage.txt"
(
    echo ==================================================
    echo BCD / UEFI Diagnostic Report [WinPE Console !APP_VER!]
    echo Project : !REPO_URL!
    echo Env     : WinPE=!IS_WINPE! / Firmware=!FW_MODE_TXT! / BitLocker=!BL_DETAIL!
    echo Offline : !IS_OFFLINE! / Store=!STORE_PATH!
    echo ==================================================
    echo.
) >"!RPT_TMP!" 2>nul
if not exist "!RPT_TMP!" (
    echo [ERROR] Failed to create temporary report file.
    pause
    goto :Menu5_BackupRestore
)
set "RPT_ERR=0"
if "!NVRAM_ONLY!"=="0" (
    >>"!RPT_TMP!" echo --- [bcdedit /enum all /v] ---
    if "!IS_OFFLINE!"=="1" (
        "!BCDEDIT!" /store "!STORE_PATH!" /enum all /v >>"!RPT_TMP!" 2>&1
    ) else (
        "!BCDEDIT!" /enum all /v >>"!RPT_TMP!" 2>&1
    )
    if errorlevel 1 set "RPT_ERR=1"
)
if "!IS_UEFI!"=="1" (
    >>"!RPT_TMP!" echo.
    >>"!RPT_TMP!" echo --- [bcdedit /enum firmware /v] ---
    "!BCDEDIT!" /enum firmware /v >>"!RPT_TMP!" 2>&1
    if errorlevel 1 set "RPT_ERR=1"
)
move /y "!RPT_TMP!" "!RPT_DST!" >nul 2>&1
if errorlevel 1 (
    del /f /q "!RPT_TMP!" >nul 2>&1
    echo [ERROR] Failed to write report file: !RPT_DST!
) else if "!RPT_ERR!"=="1" (
    echo [PARTIAL] Report saved to !RPT_DST!, but one or more bcdedit queries returned errors.
    call :LogLine "[Report] Exported with partial query errors to !RPT_DST!"
) else (
    echo [OK] Diagnostic report saved to: !RPT_DST!
    call :LogLine "[Report] Exported to !RPT_DST!"
)
pause
goto :Menu5_BackupRestore

rem ============================================================================
rem  MENU 6: WINPE RESCUE TOOLS (MOUNT ESP, SWITCH STORE, BCDBOOT REBUILD)
rem ============================================================================
:Menu6_WinPeRescue
cls
call :PrintHeader
echo  [ 6. WINPE RESCUE TOOLS ]
echo --------------------------------------------------------------------------------
echo   [1] Scan ^& Switch Target Disk BCD Store
echo   [2] Auto-Mount Hidden EFI System Partition (ESP)
echo   [3] Unmount Session Auto-Mounted ESP Drive Letters
echo   [4] Open Custom Offline BCD File by Path
echo   [5] Switch to Live System BCD
echo   [6] bcdboot Boot Rebuild Wizard (Rebuild UEFI / BIOS Boot Files)
echo   [7] View DiskPart Volume Map
echo   [D] Change Backup Directory
echo   [0] Back to Main Menu
echo --------------------------------------------------------------------------------
set "S_OPT="
call :ReadInput S_OPT " Select action: "
if "!EOF_HIT!"=="1" (
    set "EXIT_CODE=2"
    goto :CleanupAndExit
)
if "!S_OPT!"=="0" goto :MainMenu
if /i "!S_OPT!"=="D" (
    call :PromptChangeBackupDir
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="1" (
    call :StartupTargetWizard
    if "!WIZ_EXIT!"=="1" goto :CleanupAndExit
    call :InitBackupDir
    call :LoadBcdData
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="2" (
    call :AutoMountEspAndPickBcd
    if "!ESP_PICK_OK!"=="1" (
        call :InitBackupDir
        call :LoadBcdData
    )
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="3" (
    call :SilentUnmountAllEsp
    echo [OK] Unmount pass completed for session-mounted ESP drive letters.
    call :InitBackupDir
    if "!IS_OFFLINE!"=="1" if defined STORE_PATH if not exist "!STORE_PATH!" (
        echo [INFO] Previously open offline BCD [!STORE_PATH!] was on an unmounted ESP.
        set "STORE_PATH="
        set "STORE_VGUID="
        set "NVRAM_ONLY=1"
        call :LoadBcdData
    )
    pause
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="4" (
    call :PromptOpenOfflineBcd
    if "!OFF_PICK_OK!"=="1" (
        call :InitBackupDir
        call :LoadBcdData
    )
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="5" (
    if "!IS_WINPE!"=="1" (
        set "LV_ANS="
        call :ReadInput LV_ANS " [WARN] In WinPE, Live BCD is the X: RAMDisk^^! Switch anyway? [Y/N]: "
        if /i not "!LV_ANS!"=="Y" goto :Menu6_WinPeRescue
    )
    set "IS_OFFLINE=0"
    set "NVRAM_ONLY=0"
    set "OFFLINE_IS_LIVE_ESP=0"
    set "STORE_PATH="
    set "STORE_VGUID="
    call :InitBackupDir
    call :LoadBcdData
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="6" (
    call :BcdbootRebuildWizard
    if "!BB_OK!"=="1" (
        call :InitBackupDir
        call :LoadBcdData
    )
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="7" (
    call :ScanDiskpartVolumes
    echo.
    if exist "!WORKDIR!\dp_vout.txt" (
        call :PageFile "!WORKDIR!\dp_vout.txt"
    ) else (
        echo [ERROR] DiskPart output unavailable.
    )
    pause
    goto :Menu6_WinPeRescue
)
goto :Menu6_WinPeRescue

:BcdbootRebuildWizard
set "BB_OK=0"
cls
call :PrintHeader
echo  [ BCDBOOT BOOT REBUILD WIZARD ]
echo --------------------------------------------------------------------------------
if not defined BCDBOOT (
    echo  [ERROR] System bcdboot.exe was not found on this system.
    pause
    exit /b 1
)
echo  Scanning drives (excluding X: RAMDisk) for valid Windows installations...
for /l %%I in (1,1,26) do (
    set "WIN_DIR_%%I="
    set "WIN_INFO_%%I="
)
set "WIN_CNT=0"
set "SEEN_WIN_VGS="
for %%D in (A B C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
    set "HAS_WL=0"
    if exist "%%D:\Windows\System32\winload.efi" set "HAS_WL=1"
    if exist "%%D:\Windows\System32\winload.exe" set "HAS_WL=1"
    if "!HAS_WL!"=="1" if exist "%%D:\Windows\System32\config\SYSTEM" (
        call :GetVolumeIdentity "%%D" WL_LBL WL_VG WL_INF
        set "DUP_WVG=0"
        if defined WL_VG if defined SEEN_WIN_VGS (
            for %%G in (!SEEN_WIN_VGS!) do (
                if /i "%%G"=="!WL_VG!" set "DUP_WVG=1"
            )
        )
        if "!DUP_WVG!"=="0" (
            if defined WL_VG set "SEEN_WIN_VGS=!SEEN_WIN_VGS! !WL_VG!"
            set /a WIN_CNT+=1
            set "WIN_DIR_!WIN_CNT!=%%D:\Windows"
            set "W_FLAGS=!WL_INF!"
            if exist "%%D:\hiberfil.sys" set "W_FLAGS=!W_FLAGS! [HIBERNATED/FAST-STARTUP]"
            if /i "%%D:\Windows"=="%SystemRoot%" set "W_FLAGS=!W_FLAGS! [RUNNING OS]"
            set "WIN_INFO_!WIN_CNT!=!W_FLAGS!"
            echo   [!WIN_CNT!] %%D:\Windows  !W_FLAGS!
        )
    )
)
if !WIN_CNT! EQU 0 (
    echo  ^(No valid Windows installations with SYSTEM hive found on mounted drives.^)
    echo --------------------------------------------------------------------------------
    pause
    exit /b 1
)
set "W_SEL="
call :ReadInput W_SEL " Select Windows directory [1-!WIN_CNT!] (blank=cancel): "
if "!W_SEL!"=="" exit /b 1
call :ValidateIndex "!W_SEL!" !WIN_CNT! W_IDX
if not defined W_IDX (
    echo [ERROR] Invalid selection.
    pause
    exit /b 1
)
for %%K in (!W_IDX!) do (
    set "TGT_WIN=!WIN_DIR_%%K!"
    set "TGT_WIN_INF=!WIN_INFO_%%K!"
)
if not "!TGT_WIN_INF!"=="!TGT_WIN_INF:[HIBERNATED/FAST-STARTUP]=!" (
    echo.
    echo  [WARN] Target Windows has hiberfil.sys (hibernated or Fast Startup enabled).
    echo         Repairing boot files on a hibernated OS can cause resume failure.
    set "HIB_ANS="
    call :ReadInput HIB_ANS " Continue anyway? [Y/N]: "
    if /i not "!HIB_ANS!"=="Y" exit /b 1
)

echo.
echo  Select Target System / EFI Partition (checking GPT ESP GUID ^& MBR Active status):
call :ScanDiskpartVolumes
if not "!DP_SCAN_OK!"=="1" (
    echo  [ERROR] DiskPart volume scan failed; aborting bcdboot wizard to avoid stale data.
    pause
    exit /b 1
)
if !DPV_COUNT! EQU 0 (
    echo  ^(No FAT/FAT16/FAT32 volumes detected via diskpart.^)
) else (
    for /l %%I in (1,1,!DPV_COUNT!) do (
        set "M_TAG=[Unlettered - Auto Mount]"
        if defined DPV_LTR_%%I set "M_TAG=[Mounted !DPV_LTR_%%I!:]"
        set "L_SHOW=!DPV_LBL_%%I!"
        if "!L_SHOW!"=="" set "L_SHOW=(No Label)"
        call :InspectPartitionDetail "!DPV_NUM_%%I!" P_IS_ESP P_IS_ACT P_DSK_INF
        set "DPV_ESP_%%I=!P_IS_ESP!"
        set "DPV_ACT_%%I=!P_IS_ACT!"
        set "TYPE_TAG=[FAT-NON-ESP]"
        if "!P_IS_ESP!"=="1" set "TYPE_TAG=[TRUE-ESP]"
        echo   [%%I] Vol !DPV_NUM_%%I! !TYPE_TAG! !M_TAG! Fs=!DPV_FS_%%I! Size=!DPV_SZ_%%I! Label=!L_SHOW!
        if defined P_DSK_INF echo       !P_DSK_INF!
    )
)
echo   [L] Manually enter a mounted drive letter (e.g. S or C)
set "BB_TGT_SEL="
if !DPV_COUNT! EQU 0 (
    call :ReadInput BB_TGT_SEL " Select L (blank=cancel): "
) else (
    call :ReadInput BB_TGT_SEL " Select volume [1-!DPV_COUNT!] or L (blank=cancel): "
)
if "!BB_TGT_SEL!"=="" exit /b 1

set "ESP_TGT="
set "TGT_IS_FAT=0"
set "TGT_IS_TRUE_ESP=0"
set "TGT_IS_ACTIVE=0"
if /i "!BB_TGT_SEL!"=="L" (
    set "S_DRV="
    call :ReadInput S_DRV " Enter target drive letter (A-Z, excluding X): "
    if "!S_DRV!"=="" exit /b 1
    if "!S_DRV:~1,1!"==":" if "!S_DRV:~2,1!"=="" set "S_DRV=!S_DRV:~0,1!"
    if not "!S_DRV:~1,1!"=="" (
        echo [ERROR] Enter a single drive letter only.
        pause
        exit /b 1
    )
    set "S_VALID=0"
    for %%A in (A B C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
        if /i "!S_DRV!"=="%%A" (
            set "S_VALID=1"
            set "ESP_TGT=%%A:"
        )
    )
    if not "!S_VALID!"=="1" (
        echo [ERROR] Invalid or forbidden drive letter.
        pause
        exit /b 1
    )
    if not exist "!ESP_TGT!\" (
        echo [ERROR] Drive !ESP_TGT! is not mounted.
        pause
        exit /b 1
    )
    for /l %%I in (1,1,!DPV_COUNT!) do (
        if /i "!DPV_LTR_%%I!:"=="!ESP_TGT!" (
            set "TGT_IS_FAT=1"
            set "TGT_IS_TRUE_ESP=!DPV_ESP_%%I!"
            set "TGT_IS_ACTIVE=!DPV_ACT_%%I!"
        )
    )
) else (
    call :ValidateIndex "!BB_TGT_SEL!" !DPV_COUNT! BB_VIDX
    if not defined BB_VIDX (
        echo [ERROR] Invalid volume selection.
        pause
        exit /b 1
    )
    for %%K in (!BB_VIDX!) do (
        set "BB_VNUM=!DPV_NUM_%%K!"
        set "BB_VLTR=!DPV_LTR_%%K!"
        set "TGT_IS_TRUE_ESP=!DPV_ESP_%%K!"
        set "TGT_IS_ACTIVE=!DPV_ACT_%%K!"
    )
    set "TGT_IS_FAT=1"
    if defined BB_VLTR (
        set "ESP_TGT=!BB_VLTR!:"
    ) else (
        call :MountSessionEsp "!BB_VNUM!" ESP_TGT IGN_EVG
        if not "!SESS_MNT_OK!"=="1" (
            pause
            exit /b 1
        )
    )
)

echo.
echo  Select Firmware Boot Architecture:
echo   [1] UEFI (/f UEFI)        [Recommended for GPT / Modern PCs]
echo   [2] Legacy BIOS (/f BIOS) [For MBR / Legacy PCs]
echo   [3] Dual (/f ALL)         [Both UEFI + BIOS boot files]
set "F_OPT="
call :ReadInput F_OPT " Select mode [1-3] (Enter for 1): "
if "!F_OPT!"=="" set "F_OPT=1"
if not "!F_OPT!"=="1" if not "!F_OPT!"=="2" if not "!F_OPT!"=="3" (
    echo [ERROR] Invalid firmware mode selection.
    pause
    exit /b 1
)
set "F_ARG=UEFI"
if "!F_OPT!"=="2" set "F_ARG=BIOS"
if "!F_OPT!"=="3" set "F_ARG=ALL"

set "BB_UEFI_CHK=0"
if /i "!F_ARG!"=="UEFI" set "BB_UEFI_CHK=1"
if /i "!F_ARG!"=="ALL" set "BB_UEFI_CHK=1"
if "!BB_UEFI_CHK!"=="1" (
    if "!TGT_IS_FAT!"=="0" (
        set "NFB_ANS="
        call :ReadInput NFB_ANS " [WARN] !ESP_TGT! is NOT FAT/FAT32. UEFI requires a FAT32 ESP. Continue? [Y/N]: "
        if /i not "!NFB_ANS!"=="Y" exit /b 1
    ) else if "!TGT_IS_TRUE_ESP!"=="0" (
        set "NESP_ANS="
        call :ReadInput NESP_ANS " [WARN] !ESP_TGT! lacks GPT EFI System Partition GUID (may be USB/data). Continue? [Y/N]: "
        if /i not "!NESP_ANS!"=="Y" exit /b 1
    )
)
set "BB_BIOS_CHK=0"
if /i "!F_ARG!"=="BIOS" set "BB_BIOS_CHK=1"
if /i "!F_ARG!"=="ALL" set "BB_BIOS_CHK=1"
if "!BB_BIOS_CHK!"=="1" if "!TGT_IS_ACTIVE!"=="0" (
    set "NACT_ANS="
    call :ReadInput NACT_ANS " [WARN] !ESP_TGT! is NOT confirmed Active in DiskPart. MBR boot may fail. Continue? [Y/N]: "
    if /i not "!NACT_ANS!"=="Y" exit /b 1
)
if "!IS_UEFI!"=="0" if /i "!F_ARG!"=="UEFI" (
    echo  [NOTE] System was NOT booted in UEFI mode; bcdboot will copy EFI files
    echo         but cannot register NVRAM variables until booted in UEFI mode.
)

call :ConfirmBitLockerRisk "Rebuild boot files on !ESP_TGT! with bcdboot"
if not "!BL_OK!"=="1" exit /b 1

if "!BACKUP_IS_RAM!"=="1" call :InitBackupDir

call :GetTimestampStamp TS_BB
if exist "!ESP_TGT!\EFI\Microsoft\Boot\BCD" (
    echo  [INFO] Existing BCD found at !ESP_TGT!\EFI\Microsoft\Boot\BCD
    copy /y "!ESP_TGT!\EFI\Microsoft\Boot\BCD" "!BACKUP_DIR!\bcd_pre_bcdboot_!TS_BB!.bcd" >nul 2>&1
    if not errorlevel 1 (
        echo  [OK] Pre-rebuild BCD backed up to !BACKUP_DIR!\bcd_pre_bcdboot_!TS_BB!.bcd
        call :LogLine "[PreBcdbootBackup] Saved !BACKUP_DIR!\bcd_pre_bcdboot_!TS_BB!.bcd"
    ) else (
        echo  [WARN] Could not back up existing !ESP_TGT!\EFI\Microsoft\Boot\BCD before rebuild.
        set "PBB_ANS="
        call :ReadInput PBB_ANS " Continue bcdboot WITHOUT a pre-rebuild BCD backup? [Y/N]: "
        if /i not "!PBB_ANS!"=="Y" exit /b 1
    )
)
if exist "!ESP_TGT!\Boot\BCD" (
    copy /y "!ESP_TGT!\Boot\BCD" "!BACKUP_DIR!\bcd_pre_bcdboot_mbr_!TS_BB!.bcd" >nul 2>&1
)
if "!IS_UEFI!"=="1" call :SnapshotFw "!TS_BB!"

set "BB_ANS="
call :ReadInput BB_ANS " Run: bcdboot !TGT_WIN! /s !ESP_TGT! /f !F_ARG! ? [Y/N]: "
if /i not "!BB_ANS!"=="Y" exit /b 1

"!BCDBOOT!" "!TGT_WIN!" /s "!ESP_TGT!" /f !F_ARG! >"!CMD_OUT!" 2>&1
if not errorlevel 1 (
    set "BB_OK=1"
    set "MADE_CHANGES=1"
    echo [OK] Boot files rebuilt successfully^^!
    type "!CMD_OUT!"
    call :LogLine "[bcdboot] !TGT_WIN! /s !ESP_TGT! /f !F_ARG! -> OK"
    call :GetVolumeIdentity "!ESP_TGT:~0,1!" IGN_L NEW_BB_VG IGN_I
    if exist "!ESP_TGT!\EFI\Microsoft\Boot\BCD" (
        set "STORE_PATH=!ESP_TGT!\EFI\Microsoft\Boot\BCD"
        set "STORE_VGUID=!NEW_BB_VG!"
        set "IS_OFFLINE=1"
        set "NVRAM_ONLY=0"
        call :DetectIfOfflineIsLiveEsp
    ) else if exist "!ESP_TGT!\Boot\BCD" (
        set "STORE_PATH=!ESP_TGT!\Boot\BCD"
        set "STORE_VGUID=!NEW_BB_VG!"
        set "IS_OFFLINE=1"
        set "NVRAM_ONLY=0"
        call :DetectIfOfflineIsLiveEsp
    )
) else (
    echo [ERROR] bcdboot failed:
    type "!CMD_OUT!"
    call :LogLine "[bcdboot] Failed."
)
pause
exit /b 0

rem ============================================================================
rem  MENU 7: VIEW / EXPORT SESSION COMMAND LOG
rem ============================================================================
:Menu7_ViewLog
cls
call :PrintHeader
echo  [ 7. SESSION COMMAND LOG ]
echo --------------------------------------------------------------------------------
if exist "!LOGFILE!" (
    call :PageFile "!LOGFILE!"
) else (
    echo  ^(Log is empty.^)
)
echo --------------------------------------------------------------------------------
echo   [1] Export Log to File        [2] Clear Session Log        [0] Back
set "L_OPT="
call :ReadInput L_OPT " Select action: "
if "!EOF_HIT!"=="1" (
    set "EXIT_CODE=2"
    goto :CleanupAndExit
)
if "!L_OPT!"=="1" (
    call :GetTimestampStamp TS_L
    set "DEF_LG=!BACKUP_DIR!\bcd_pe_log_!TS_L!.txt"
    set "LG_DST="
    call :ReadInput LG_DST " Enter log output path (Enter for '!DEF_LG!', C to cancel): "
    if not defined LG_DST set "LG_DST=!DEF_LG!"
    call :ValidateOutputFilePath LG_DST VOF_OK
    if "!VOF_OK!"=="CANCEL" goto :MainMenu
    if "!VOF_OK!"=="1" (
        copy /y "!LOGFILE!" "!LG_DST!" >nul 2>&1
        if not errorlevel 1 (
            echo [OK] Log saved to: !LG_DST!
        ) else (
            echo [ERROR] Failed to save log.
        )
        pause
    ) else (
        pause
    )
)
if "!L_OPT!"=="2" (
    >"!LOGFILE!" echo [Log cleared]
)
goto :MainMenu

rem ============================================================================
rem  MENU 8: REBOOT / SHUTDOWN (VERIFY MECHANISM BEFORE CLEANUP)
rem ============================================================================
:Menu8_Reboot
cls
call :PrintHeader
echo  [ 8. REBOOT / SHUTDOWN ]
echo --------------------------------------------------------------------------------
echo   [1] Reboot Directly to UEFI BIOS Setup (shutdown /r /fw /t 0)
echo   [2] Reboot Now (Normal)
echo   [3] Shutdown Now (Power Off)
echo   [0] Back to Main Menu
echo --------------------------------------------------------------------------------
set "S_OPT="
call :ReadInput S_OPT " Select action: "
if "!EOF_HIT!"=="1" (
    set "EXIT_CODE=2"
    goto :CleanupAndExit
)
if "!S_OPT!"=="0" goto :MainMenu
if not "!S_OPT!"=="1" if not "!S_OPT!"=="2" if not "!S_OPT!"=="3" goto :Menu8_Reboot

if "!S_OPT!"=="1" (
    if not defined SHUTDOWN (
        echo [INFO] shutdown.exe is not available in this WinPE. Reboot normally and press
        echo        your motherboard BIOS key (Del / F2 / F12) during POST.
        pause
        goto :Menu8_Reboot
    )
    if /i "!FW_STATE!"=="BIOS" (
        echo [WARN] System is in Legacy BIOS mode; /r /fw is only supported on UEFI systems.
        pause
        goto :Menu8_Reboot
    )
)
if "!S_OPT!"=="2" (
    set "CAN_RB=0"
    if "!IS_WINPE!"=="1" if defined WPEUTIL set "CAN_RB=1"
    if defined SHUTDOWN set "CAN_RB=1"
    if "!CAN_RB!"=="0" (
        echo [ERROR] Neither wpeutil.exe nor shutdown.exe is available to reboot.
        pause
        goto :Menu8_Reboot
    )
)
if "!S_OPT!"=="3" (
    set "CAN_SD=0"
    if "!IS_WINPE!"=="1" if defined WPEUTIL set "CAN_SD=1"
    if defined SHUTDOWN set "CAN_SD=1"
    if "!CAN_SD!"=="0" (
        echo [ERROR] Neither wpeutil.exe nor shutdown.exe is available to shut down.
        pause
        goto :Menu8_Reboot
    )
)

if "!BACKUP_IS_RAM!"=="1" if "!MADE_CHANGES!"=="1" (
    echo.
    echo  [WARNING] Your auto-backups and session log are on X: RAMDisk and WILL BE LOST
    echo            when the machine reboots/shuts down^^!
    set "RAM_ANS="
    call :ReadInput RAM_ANS " Continue anyway without exporting backups/log to USB? [Y/N]: "
    if /i not "!RAM_ANS!"=="Y" goto :Menu8_Reboot
)

set "RB_ANS="
if "!S_OPT!"=="1" call :ReadInput RB_ANS " Reboot IMMEDIATELY into UEFI BIOS Setup? [Y/N]: "
if "!S_OPT!"=="2" call :ReadInput RB_ANS " Reboot IMMEDIATELY? [Y/N]: "
if "!S_OPT!"=="3" call :ReadInput RB_ANS " Shutdown PC IMMEDIATELY? [Y/N]: "
if /i not "!RB_ANS!"=="Y" goto :Menu8_Reboot

call :SaveExitSessionLog
call :TempUnmountVolume
call :SilentUnmountAllEsp

if "!S_OPT!"=="1" (
    "!SHUTDOWN!" /r /fw /t 0
    echo [ERROR] shutdown /r /fw failed; WORKDIR preserved at !WORKDIR!.
    pause
    goto :Menu8_Reboot
)
if "!S_OPT!"=="2" (
    if "!IS_WINPE!"=="1" if defined WPEUTIL (
        "!WPEUTIL!" reboot
    )
    if defined SHUTDOWN (
        "!SHUTDOWN!" /r /t 0
    )
    echo [ERROR] Reboot command failed; WORKDIR preserved at !WORKDIR!.
    pause
    goto :Menu8_Reboot
)
if "!S_OPT!"=="3" (
    if "!IS_WINPE!"=="1" if defined WPEUTIL (
        "!WPEUTIL!" shutdown
    )
    if defined SHUTDOWN (
        "!SHUTDOWN!" /s /t 0
    )
    echo [ERROR] Shutdown command failed; WORKDIR preserved at !WORKDIR!.
    pause
    goto :Menu8_Reboot
)
goto :Menu8_Reboot

rem ============================================================================
rem  CORE BCD EXECUTION (FAIL-CLOSED), HIVE ENGINE & PARSERS
rem ============================================================================
:RunBcd
if "!NVRAM_ONLY!"=="1" (
    set "LAST_RC=1"
    >"!CMD_OUT!" echo [BLOCKED] No disk BCD store loaded (NVRAM-only mode).
    call :LogLine "[BLOCKED] RunBcd refused in NVRAM_ONLY mode."
    exit /b 1
)
if not "!IS_OFFLINE!"=="1" goto :RunBcdLive
if not defined STORE_PATH (
    set "LAST_RC=1"
    >"!CMD_OUT!" echo [BLOCKED] Offline mode active but STORE_PATH is empty. Refusing live fallback.
    call :LogLine "[BLOCKED] RunBcd offline STORE_PATH empty; aborted."
    exit /b 1
)
if not exist "!STORE_PATH!" (
    set "LAST_RC=1"
    >"!CMD_OUT!" echo [BLOCKED] Offline BCD store is no longer accessible: !STORE_PATH!
    call :LogLine "[BLOCKED] RunBcd offline STORE_PATH missing: !STORE_PATH!"
    exit /b 1
)
if defined STORE_VGUID (
    call :GetVolumeIdentity "!STORE_PATH:~0,1!" IGN_RB RB_NOW_VG IGN_RI
    set "RB_ID_OK=0"
    if defined RB_NOW_VG if /i "!RB_NOW_VG!"=="!STORE_VGUID!" set "RB_ID_OK=1"
    if not "!RB_ID_OK!"=="1" (
        set "LAST_RC=1"
        >"!CMD_OUT!" echo [BLOCKED] Offline store volume identity could not be verified; refusing write.
        call :LogLine "[BLOCKED] RunBcd volume identity mismatch/unverifiable for !STORE_PATH!"
        exit /b 1
    )
)
"!BCDEDIT!" /store "!STORE_PATH!" %* >"!CMD_OUT!" 2>&1
set "LAST_RC=!ERRORLEVEL!"
if not "!LAST_RC!"=="0" set "LAST_RC=1"
call :BuildSafeLogArgs %*
set "RB_LOG=[ExecStore] bcdedit /store !STORE_PATH!!BSA_OUT! => RC=!LAST_RC!"
call :LogVar RB_LOG
exit /b !LAST_RC!

:RunBcdLive
"!BCDEDIT!" %* >"!CMD_OUT!" 2>&1
set "LAST_RC=!ERRORLEVEL!"
if not "!LAST_RC!"=="0" set "LAST_RC=1"
call :BuildSafeLogArgs %*
set "RB_LOG=[ExecLive] bcdedit!BSA_OUT! => RC=!LAST_RC!"
call :LogVar RB_LOG
exit /b !LAST_RC!

:UpdateFwDisplayOrder
rem %1=ADDFIRST | ADDLAST | REMOVE, %2=target GUID
set "UFD_ACT=%~1"
set "UFD_TGT=%~2"
call :ValidateGuid "!UFD_TGT!" UFD_VOK
if not "!UFD_VOK!"=="1" (
    set "LAST_RC=1"
    >"!CMD_OUT!" echo [BLOCKED] Invalid GUID passed to UpdateFwDisplayOrder: !UFD_TGT!
    exit /b 1
)
set "UFD_LIST="
set "UFD_CNT=0"
if /i "!UFD_ACT!"=="ADDFIRST" (
    set "UFD_LIST=!UFD_TGT!"
    set "UFD_CNT=1"
)
for /l %%I in (1,1,!FW_COUNT!) do (
    set "UFD_CUR=!FW_ID_%%I!"
    if /i not "!UFD_CUR!"=="!UFD_TGT!" (
        call :ValidateGuid "!UFD_CUR!" UFD_CV
        if "!UFD_CV!"=="1" (
            set "UFD_DUP=0"
            for %%D in (!UFD_LIST!) do (
                if /i "%%D"=="!UFD_CUR!" set "UFD_DUP=1"
            )
            if "!UFD_DUP!"=="0" (
                set "UFD_LIST=!UFD_LIST! !UFD_CUR!"
                set /a UFD_CNT+=1
            )
        )
    )
)
if /i "!UFD_ACT!"=="ADDLAST" (
    set "UFD_LIST=!UFD_LIST! !UFD_TGT!"
    set /a UFD_CNT+=1
)
if !UFD_CNT! EQU 0 (
    set "LAST_RC=1"
    >"!CMD_OUT!" echo [BLOCKED] Refusing to write an empty UEFI displayorder.
    call :LogLine "[BLOCKED] UpdateFwDisplayOrder empty result refused."
    exit /b 1
)
call :RunBcdLive /set {fwbootmgr} displayorder !UFD_LIST!
exit /b !LAST_RC!

:BuildSafeLogArgs
set "BSA_OUT="
:BsaLoop
if "%~1"=="" exit /b 0
set "BSA_ONE=%~1"
set "BSA_ONE=!BSA_ONE:"='!"
set "BSA_OUT=!BSA_OUT! !BSA_ONE!"
shift
goto :BsaLoop

:LogVar
>>"!LOGFILE!" echo([!TIME:~0,8!] !%~1!
exit /b 0

:LogLine
set "LL_MSG=%~1"
>>"!LOGFILE!" echo([!TIME:~0,8!] !LL_MSG!
exit /b 0

:RevalidateBeforeWrite
set "RV_ID=%~1"
set "RV_SRC=%~2"
set "%~3=0"
if /i not "!RV_SRC!"=="LIVEFW" (
    if "!IS_OFFLINE!"=="1" (
        if not defined STORE_PATH (
            echo [ERROR] Offline STORE_PATH is empty. Reloading...
            call :LoadBcdData
            pause
            exit /b 1
        )
        if not exist "!STORE_PATH!" (
            echo [ERROR] Offline BCD store disappeared: !STORE_PATH!
            call :LoadBcdData
            pause
            exit /b 1
        )
        if defined STORE_VGUID (
            call :GetVolumeIdentity "!STORE_PATH:~0,1!" IGN_L NOW_VG IGN_I
            set "RV_ID_OK=0"
            if defined NOW_VG if /i "!NOW_VG!"=="!STORE_VGUID!" set "RV_ID_OK=1"
            if not "!RV_ID_OK!"=="1" (
                echo [ERROR] Drive letter !STORE_PATH:~0,2! changed volume identity^^! Aborting write.
                call :LoadBcdData
                pause
                exit /b 1
            )
        )
        "!BCDEDIT!" /store "!STORE_PATH!" /enum !RV_ID! >nul 2>&1
    ) else (
        "!BCDEDIT!" /enum !RV_ID! >nul 2>&1
    )
) else (
    "!BCDEDIT!" /enum !RV_ID! >nul 2>&1
)
if errorlevel 1 (
    echo [WARN] Target entry !RV_ID! no longer exists (changed externally). Reloading...
    call :LoadBcdData
    pause
    exit /b 1
)
set "%~3=1"
exit /b 0

:UnloadTempHive
if "!HIVE_LOADED!"=="1" if defined HIVE_KEY (
    "!REGEXE!" unload "HKLM\!HIVE_KEY!" >nul 2>&1
    if errorlevel 1 (
        call :LogLine "[Warning] reg unload HKLM\!HIVE_KEY! returned non-zero."
    )
)
set "HIVE_LOADED=0"
set "HIVE_KEY="
if defined HIVE_TMP_FILE if exist "!HIVE_TMP_FILE!" (
    del /f /q "!HIVE_TMP_FILE!" >nul 2>&1
)
set "HIVE_TMP_FILE="
exit /b 0

:DumpHiveObjectsToFile
rem %1=source BCD file path (or LIVE for HKLM\BCD00000000), %2=output dump file, %3=ok flag (1/0)
set "DHO_SRC=%~1"
set "DHO_OUT=%~2"
set "%~3=0"
if exist "!DHO_OUT!" del /f /q "!DHO_OUT!" >nul 2>&1

if /i "!DHO_SRC!"=="LIVE" (
    "!REGEXE!" query "HKLM\BCD00000000\Objects" /s >"!DHO_OUT!" 2>&1
    if errorlevel 1 exit /b 1
    set "%~3=1"
    exit /b 0
)

if not exist "!DHO_SRC!" exit /b 1
set "HIVE_TMP_FILE=!WORKDIR!\hive_ro_!RANDOM!.bcd"
copy /y "!DHO_SRC!" "!HIVE_TMP_FILE!" >nul 2>&1
if errorlevel 1 (
    set "HIVE_TMP_FILE="
    call :LogLine "[Error] Hive copy failed for !DHO_SRC!; refusing live-BCD fallback."
    exit /b 1
)

set "HK_R=!TIME:~6,2!!TIME:~9,2!_!RANDOM!"
set "HK_R=!HK_R: =0!"
set "HIVE_KEY=BCDPE_!HK_R!"
"!REGEXE!" load "HKLM\!HIVE_KEY!" "!HIVE_TMP_FILE!" >nul 2>&1
if errorlevel 1 (
    set "HIVE_KEY="
    if exist "!HIVE_TMP_FILE!" del /f /q "!HIVE_TMP_FILE!" >nul 2>&1
    set "HIVE_TMP_FILE="
    exit /b 1
)
set "HIVE_LOADED=1"
"!REGEXE!" query "HKLM\!HIVE_KEY!\Objects" /s >"!DHO_OUT!" 2>&1
set "HQ_RC=!ERRORLEVEL!"
if not "!HQ_RC!"=="0" set "HQ_RC=1"
call :UnloadTempHive
if not "!HQ_RC!"=="0" exit /b 1
set "%~3=1"
exit /b 0

:LoadBcdData
set "OLD_E_CNT=!E_COUNT!"
set "OLD_M_CNT=!MENU_COUNT!"
set "OLD_F_CNT=!FW_COUNT!"
set "OLD_O_CNT=!ORP_COUNT!"
set "E_COUNT=0"
set "MENU_COUNT=0"
set "FW_COUNT=0"
set "ORP_COUNT=0"

for /l %%I in (1,1,!OLD_E_CNT!) do (
    set "E_ID_%%I="
    set "E_SRC_%%I="
    set "E_IN_STORE_%%I="
    set "E_IN_LIVEFW_%%I="
    set "E_TYPE_%%I="
    set "E_DESC_%%I="
    set "E_DEV_%%I="
    set "E_OSDEV_%%I="
    set "E_SYSROOT_%%I="
    set "E_PATH_%%I="
    set "E_LOCALE_%%I="
    set "E_DEF_%%I="
    set "E_TO_%%I="
    set "E_POLICY_%%I="
    set "E_SAFEBOOT_%%I="
    set "E_SBALT_%%I="
    set "E_TESTSIGN_%%I="
    set "E_DISPBM_%%I="
    set "E_RECSEQ_%%I="
    set "E_RESOBJ_%%I="
    set "E_ISOS_%%I="
    set "E_ISFW_%%I="
    set "E_ISWINRE_%%I="
    set "E_ISHIB_%%I="
    set "E_ISDEVOPT_%%I="
    set "E_ISWINEFI_%%I="
    set "E_ISPROT_%%I="
    set "E_DIAG_%%I="
)
for /l %%I in (1,1,!OLD_M_CNT!) do set "MENU_ID_%%I="
for /l %%I in (1,1,!OLD_F_CNT!) do set "FW_ID_%%I="
for /l %%I in (1,1,!OLD_O_CNT!) do (
    set "ORP_ID_%%I="
    set "ORP_SRC_%%I="
)

set "WARN_COUNT=0"
set "FW_MGR_PARSED=0"
set "READ_ONLY_MODE=0"
set "FW_READ_ONLY=0"
set "LOAD_STATUS=LOADED"
set "CURRENT_ID="
set "DEFAULT_ID="
set "BOOTSEQ_ID="
set "FWBOOTSEQ_ID="
set "BOOTMGR_DEV="
set "LIVE_BOOTMGR_DEV="
set "BOOTMGR_LOCALE="
set "TIMEOUT_SEC=30"
set "TIMEOUT_INF=1"
set "DISP_BOOT_MENU=0"
set "WINRE_REFS="
set "HIBER_REFS="

del /f /q "!WORKDIR!\raw_*.txt" >nul 2>&1

if "!NVRAM_ONLY!"=="0" (
    if "!IS_OFFLINE!"=="1" (
        if not defined STORE_PATH (
            set "LOAD_STATUS=FAILED"
            call :LogLine "[Error] LoadBcdData: STORE_PATH is empty in offline mode."
            exit /b 1
        )
        if not exist "!STORE_PATH!" (
            set "LOAD_STATUS=FAILED"
            call :LogLine "[Error] LoadBcdData: STORE_PATH missing (!STORE_PATH!)."
            exit /b 1
        )
    )
    if "!IS_OFFLINE!"=="0" (
        "!BCDEDIT!" /enum {current} /v >"!WORKDIR!\bcd_cur.txt" 2>&1
        if not errorlevel 1 (
            call :ExtractFirstGuidFromFile "!WORKDIR!\bcd_cur.txt" CURRENT_ID
        )
    ) else if "!OFFLINE_IS_LIVE_ESP!"=="1" (
        "!BCDEDIT!" /enum {current} /v >"!WORKDIR!\bcd_cur.txt" 2>&1
        if not errorlevel 1 (
            call :ExtractFirstGuidFromFile "!WORKDIR!\bcd_cur.txt" CURRENT_ID
        )
    )

    rem --- Locale-independent Registry Hive parser for STORE objects ---
    if "!IS_OFFLINE!"=="1" (
        call :DumpHiveObjectsToFile "!STORE_PATH!" "!WORKDIR!\bcd_hive.txt" HIVE_DUMP_OK
    ) else (
        call :DumpHiveObjectsToFile LIVE "!WORKDIR!\bcd_hive.txt" HIVE_DUMP_OK
    )
    if "!HIVE_DUMP_OK!"=="1" (
        call :ParseBcdHive "!WORKDIR!\bcd_hive.txt"
        if "!IS_OFFLINE!"=="1" (
            "!BCDEDIT!" /store "!STORE_PATH!" /enum all /v >"!WORKDIR!\bcd_all.txt" 2>&1
        ) else (
            "!BCDEDIT!" /enum all /v >"!WORKDIR!\bcd_all.txt" 2>&1
        )
        if not errorlevel 1 (
            call :MergeBcdTextDevices "!WORKDIR!\bcd_all.txt"
        )
    ) else (
        set "LOAD_STATUS=FAILED"
        set "READ_ONLY_MODE=1"
        call :LogLine "[Error] LoadBcdData: Failed to dump BCD registry hive."
    )
)

rem --- UEFI NVRAM parsing (supports both English and localized bcdedit labels) ---
if "!IS_UEFI!"=="1" (
    "!BCDEDIT!" /enum {fwbootmgr} /v >"!WORKDIR!\bcd_fwmgr.txt" 2>&1
    if not errorlevel 1 (
        call :ParseFwMgrLocaleSafe "!WORKDIR!\bcd_fwmgr.txt"
    ) else (
        set "FW_READ_ONLY=1"
        call :LogLine "[Warning] {fwbootmgr} enumeration failed; NVRAM writes locked."
    )
    "!BCDEDIT!" /enum firmware /v >"!WORKDIR!\bcd_fw.txt" 2>&1
    if not errorlevel 1 (
        call :ParseFwEntriesLocaleSafe "!WORKDIR!\bcd_fw.txt"
    ) else (
        set "FW_READ_ONLY=1"
        call :LogLine "[Warning] firmware enumeration failed; NVRAM writes locked."
    )
)

if not defined LIVE_BOOTMGR_DEV if "!IS_OFFLINE!"=="0" set "LIVE_BOOTMGR_DEV=!BOOTMGR_DEV!"

if "!NVRAM_ONLY!"=="0" if "!LOAD_STATUS!"=="LOADED" (
    call :FindEntryById "!BOOTMGR_ID!" LD_BM_IX STORE
    if !E_COUNT! EQU 0 set "LD_BM_IX=0"
    if !LD_BM_IX! EQU 0 (
        set "LOAD_STATUS=FAILED"
        set "READ_ONLY_MODE=1"
        call :LogLine "[Error] LoadBcdData: no {bootmgr} object parsed; read-only lock."
    )
)
call :DiagnoseEntries
if "!LOAD_STATUS!"=="FAILED" exit /b 1
exit /b 0

:ParseBcdHive
set "PBH_FILE=%~1"
set "CUR_HGUID="
set "CUR_HSUB="
set "CUR_HEL="
call :ResetHiveObjVars

for /f usebackq^ delims^=^ eol^= %%L in ("!PBH_FILE!") do (
    set "HLN=%%L"
    call :ProcessHiveLine
)
if defined CUR_HGUID call :FlushHiveObj
exit /b 0

:ResetHiveObjVars
set "HO_TYPE_HEX="
set "HO_DESC="
set "HO_PATH="
set "HO_SYSROOT="
set "HO_LOCALE="
set "HO_DEF="
set "HO_RESOBJ="
set "HO_ORD_LIST="
set "HO_SEQ_LIST="
set "HO_REC_LIST="
set "HO_TO="
set "HO_POLICY="
set "HO_SAFEBOOT="
set "HO_SBALT="
set "HO_TESTSIGN="
set "HO_DISPBM="
exit /b 0

:ProcessHiveLine
if not defined HLN exit /b 0
set "HLN=!HLN:"=!"
if /i "!HLN:~0,19!"=="HKEY_LOCAL_MACHINE\" (
    set "HK_T3="
    set "HK_GUID="
    set "HK_SUB="
    set "HK_EL="
    for /f "tokens=3,4,5,6 delims=\" %%A in ("!HLN!") do (
        set "HK_T3=%%A"
        set "HK_GUID=%%B"
        set "HK_SUB=%%C"
        set "HK_EL=%%D"
    )
    if /i "!HK_T3!"=="Objects" if defined HK_GUID (
        if /i not "!HK_GUID!"=="!CUR_HGUID!" (
            if defined CUR_HGUID call :FlushHiveObj
            set "CUR_HGUID=!HK_GUID!"
            call :ResetHiveObjVars
        )
        set "CUR_HSUB=!HK_SUB!"
        set "CUR_HEL=!HK_EL!"
    )
    exit /b 0
)
if not "!HLN:~0,4!"=="    " exit /b 0
if not defined CUR_HGUID exit /b 0

set "HV_NAM="
set "HV_TYP="
set "HV_VAL="
for /f "tokens=1,2*" %%A in ("!HLN!") do (
    set "HV_NAM=%%A"
    set "HV_TYP=%%B"
    set "HV_VAL=%%C"
)
if /i "!CUR_HSUB!"=="Description" if /i "!HV_NAM!"=="Type" (
    set "HO_TYPE_HEX=!HV_VAL!"
    exit /b 0
)
if /i not "!CUR_HSUB!"=="Elements" exit /b 0
if /i not "!HV_NAM!"=="Element" exit /b 0

if /i "!CUR_HEL!"=="12000004" (
    set "HO_DESC=!HV_VAL!"
) else if /i "!CUR_HEL!"=="12000002" (
    set "HO_PATH=!HV_VAL!"
) else if /i "!CUR_HEL!"=="22000002" (
    set "HO_SYSROOT=!HV_VAL!"
) else if /i "!CUR_HEL!"=="12000005" (
    set "HO_LOCALE=!HV_VAL!"
) else if /i "!CUR_HEL!"=="23000003" (
    call :ExtractGuidFromText HV_VAL G_TMP
    if defined G_TMP set "HO_DEF=!G_TMP!"
) else if /i "!CUR_HEL!"=="23000006" (
    call :ExtractGuidFromText HV_VAL G_TMP
    if defined G_TMP set "HO_RESOBJ=!G_TMP!"
) else if /i "!CUR_HEL!"=="24000001" (
    call :ExtractAllGuidsFromText HV_VAL HO_ORD_LIST
) else if /i "!CUR_HEL!"=="24000002" (
    call :ExtractAllGuidsFromText HV_VAL HO_SEQ_LIST
) else if /i "!CUR_HEL!"=="14000008" (
    call :ExtractAllGuidsFromText HV_VAL HO_REC_LIST
) else if /i "!CUR_HEL!"=="25000004" (
    call :DecodeBcdQwordLe "!HV_VAL!" TO_DEC TO_VOK
    if "!TO_VOK!"=="1" set "HO_TO=!TO_DEC!"
) else if /i "!CUR_HEL!"=="250000c2" (
    call :DecodeBcdQwordLe "!HV_VAL!" POL_DEC POL_VOK
    if "!POL_VOK!"=="1" (
        if "!POL_DEC!"=="0" (
            set "HO_POLICY=Legacy"
        ) else if "!POL_DEC!"=="1" (
            set "HO_POLICY=Standard"
        ) else (
            set "HO_POLICY=Unknown(!POL_DEC!)"
        )
    )
) else if /i "!CUR_HEL!"=="25000080" (
    call :DecodeBcdQwordLe "!HV_VAL!" SB_DEC SB_VOK
    if "!SB_VOK!"=="1" (
        if "!SB_DEC!"=="0" (
            set "HO_SAFEBOOT=Minimal"
        ) else if "!SB_DEC!"=="1" (
            set "HO_SAFEBOOT=Network"
        ) else if "!SB_DEC!"=="2" (
            set "HO_SAFEBOOT=DsRepair"
        ) else (
            set "HO_SAFEBOOT=Unknown(!SB_DEC!)"
        )
    )
) else if /i "!CUR_HEL!"=="26000020" (
    if defined HV_VAL if not "!HV_VAL:~0,2!"=="00" set "HO_DISPBM=Yes"
) else if /i "!CUR_HEL!"=="26000081" (
    if defined HV_VAL if not "!HV_VAL:~0,2!"=="00" set "HO_SBALT=Yes"
) else if /i "!CUR_HEL!"=="16000049" (
    if defined HV_VAL (
        if "!HV_VAL:~0,2!"=="00" (
            set "HO_TESTSIGN=No"
        ) else (
            set "HO_TESTSIGN=Yes"
        )
    )
)
exit /b 0

:DecodeBcdQwordLe
rem %1=16-char hex string (e.g. 1E00000000000000), %2=output decimal var, %3=valid flag (1/0)
set "DQ_HEX=%~1"
if defined DQ_HEX set "DQ_HEX=!DQ_HEX: =!"
set "%~2="
set "%~3=0"
if not defined DQ_HEX exit /b 1
if "!DQ_HEX:~15,1!"=="" exit /b 1
if not "!DQ_HEX:~16,1!"=="" exit /b 1
set "DQ_CHK=!DQ_HEX!"
for %%H in (0 1 2 3 4 5 6 7 8 9 a b c d e f A B C D E F) do set "DQ_CHK=!DQ_CHK:%%H=!"
if defined DQ_CHK exit /b 1
if not "!DQ_HEX:~8,8!"=="00000000" (
    set "%~2=OVERFLOW"
    exit /b 1
)
set "DQ_B0=!DQ_HEX:~0,2!"
set "DQ_B1=!DQ_HEX:~2,2!"
set "DQ_B2=!DQ_HEX:~4,2!"
set "DQ_B3=!DQ_HEX:~6,2!"
set "DQ_HN=!DQ_B3:~0,1!"
for %%N in (8 9 a b c d e f A B C D E F) do (
    if /i "!DQ_HN!"=="%%N" (
        set "%~2=OVERFLOW"
        exit /b 1
    )
)
set /a "DQ_OUT=0x!DQ_B3!!DQ_B2!!DQ_B1!!DQ_B0!"
set "%~2=!DQ_OUT!"
set "%~3=1"
exit /b 0

:FlushHiveObj
if not defined CUR_HGUID exit /b 0
call :ValidateGuid "!CUR_HGUID!" V_HG
if not "!V_HG!"=="1" exit /b 0
call :ToLower "!CUR_HGUID!" H_ID

call :SanitizeDisplayStr HO_DESC 100
call :SanitizeDisplayStr HO_PATH 160
call :SanitizeDisplayStr HO_SYSROOT 120
call :SanitizeDisplayStr HO_LOCALE 32

set "H_TYPE=BCD Object (!HO_TYPE_HEX!)"
set "IS_FW=0"
set "IS_DEVOPT=0"
set "IS_HIB=0"
set "IS_OS=0"

if /i "!HO_TYPE_HEX!"=="0x10100002" (
    set "H_TYPE=Windows Boot Manager"
) else if /i "!HO_TYPE_HEX!"=="0x10200003" (
    set "H_TYPE=Windows Boot Loader"
    set "IS_OS=1"
) else if /i "!HO_TYPE_HEX!"=="0x10200004" (
    set "H_TYPE=Windows Resume Application"
    set "IS_HIB=1"
) else if /i "!HO_TYPE_HEX!"=="0x101fffff" (
    set "H_TYPE=Firmware Application (101fffff)"
    set "IS_FW=1"
) else if /i "!HO_TYPE_HEX!"=="0x30000000" (
    set "H_TYPE=Device Options"
    set "IS_DEVOPT=1"
) else if /i "!HO_TYPE_HEX!"=="0x10200005" (
    set "H_TYPE=Windows Memory Tester"
) else if /i "!HO_TYPE_HEX!"=="0x20100000" (
    set "H_TYPE=Inherited Settings"
) else if /i "!HO_TYPE_HEX!"=="0x20200000" (
    set "H_TYPE=Inherited Settings"
) else if /i "!HO_TYPE_HEX!"=="0x20300000" (
    set "H_TYPE=Inherited Settings"
)

if defined HO_PATH if /i not "!HO_PATH!"=="!HO_PATH:winresume=!" (
    set "IS_HIB=1"
    set "IS_OS=0"
)

if /i "!H_ID!"=="!BOOTMGR_ID!" (
    set "BOOTMGR_LOCALE=!HO_LOCALE!"
    if defined HO_DEF set "DEFAULT_ID=!HO_DEF!"
    if defined HO_TO (
        set "TIMEOUT_INF=0"
        set "TIMEOUT_SEC=!HO_TO!"
    )
    if /i "!HO_DISPBM!"=="Yes" set "DISP_BOOT_MENU=1"
    if defined HO_ORD_LIST for %%G in (!HO_ORD_LIST!) do (
        set /a MENU_COUNT+=1
        set "MENU_ID_!MENU_COUNT!=%%G"
    )
    if defined HO_SEQ_LIST for %%G in (!HO_SEQ_LIST!) do (
        if not defined BOOTSEQ_ID set "BOOTSEQ_ID=%%G"
    )
)

if defined HO_REC_LIST for %%G in (!HO_REC_LIST!) do set "WINRE_REFS=!WINRE_REFS! %%G"
if defined HO_RESOBJ set "HIBER_REFS=!HIBER_REFS! !HO_RESOBJ!"

if not defined HO_DESC set "HO_DESC=(Unnamed)"

set /a E_COUNT+=1
set "E_ID_!E_COUNT!=!H_ID!"
set "E_SRC_!E_COUNT!=STORE"
set "E_IN_STORE_!E_COUNT!=1"
set "E_IN_LIVEFW_!E_COUNT!=0"
set "E_TYPE_!E_COUNT!=!H_TYPE!"
set "E_DESC_!E_COUNT!=!HO_DESC!"
set "E_DEV_!E_COUNT!="
set "E_OSDEV_!E_COUNT!="
set "E_SYSROOT_!E_COUNT!=!HO_SYSROOT!"
set "E_PATH_!E_COUNT!=!HO_PATH!"
set "E_LOCALE_!E_COUNT!=!HO_LOCALE!"
set "E_DEF_!E_COUNT!=!HO_DEF!"
set "E_TO_!E_COUNT!=!HO_TO!"
set "E_POLICY_!E_COUNT!=!HO_POLICY!"
set "E_SAFEBOOT_!E_COUNT!=!HO_SAFEBOOT!"
set "E_SBALT_!E_COUNT!=!HO_SBALT!"
set "E_TESTSIGN_!E_COUNT!=!HO_TESTSIGN!"
set "E_DISPBM_!E_COUNT!=!HO_DISPBM!"
set "E_RECSEQ_!E_COUNT!=!HO_REC_LIST!"
set "E_RESOBJ_!E_COUNT!=!HO_RESOBJ!"

call :IsProtectedGuid "!H_ID!" P_CHK
set "E_ISPROT_!E_COUNT!=!P_CHK!"
set "E_ISFW_!E_COUNT!=!IS_FW!"
set "E_ISDEVOPT_!E_COUNT!=!IS_DEVOPT!"
set "E_ISWINRE_!E_COUNT!=0"
set "E_ISHIB_!E_COUNT!=!IS_HIB!"
set "E_ISOS_!E_COUNT!=!IS_OS!"
set "E_ISWINEFI_!E_COUNT!=0"
exit /b 0

:MergeBcdTextDevices
set "MBT_FILE=%~1"
set "MB_ACT=0"
set "MB_HAVEP=0"
set "MB_PEND="
set "MB_NEXT_ID=0"
set "MB_ID="
set "MB_DEV="
set "MB_OSDEV="
set "MB_RAW=!WORKDIR!\cur_blk.txt"
if exist "!MB_RAW!" del /f /q "!MB_RAW!" >nul 2>&1

for /f usebackq^ delims^=^ eol^= %%L in ("!MBT_FILE!") do (
    set "MLN=%%L"
    call :ProcessMergeLine
)
if "!MB_HAVEP!"=="1" if "!MB_ACT!"=="1" call :ParseMergeBody
if "!MB_ACT!"=="1" call :FlushMergeBlk
exit /b 0

:ProcessMergeLine
if not defined MLN exit /b 0
set "M_DASH=!MLN: =!"
if "!M_DASH:~0,4!"=="----" (
    if "!MB_ACT!"=="1" call :FlushMergeBlk
    set "MB_ACT=1"
    set "MB_HAVEP=0"
    set "MB_ID="
    set "MB_DEV="
    set "MB_OSDEV="
    set "MB_NEXT_ID=1"
    >"!MB_RAW!" echo(!MB_PEND!
    >>"!MB_RAW!" echo(!MLN!
    set "MB_PEND="
    exit /b 0
)
if "!MB_HAVEP!"=="1" if "!MB_ACT!"=="1" call :ParseMergeBody
set "MB_PEND=!MLN!"
set "MB_HAVEP=1"
exit /b 0

:ParseMergeBody
set "MBL=!MB_PEND!"
if not defined MBL exit /b 0
>>"!MB_RAW!" echo(!MBL!
set "MBL=!MBL:"=!"
if "!MBL:~0,1!"==" " exit /b 0

set "MK_N="
set "MK_V="
for /f "tokens=1*" %%A in ("!MBL!") do (
    set "MK_N=%%A"
    set "MK_V=%%B"
)
if "!MB_NEXT_ID!"=="1" (
    set "MB_NEXT_ID=0"
    call :ExtractGuidFromText MK_V MG_1
    if defined MG_1 set "MB_ID=!MG_1!"
    exit /b 0
)
if not defined MK_V exit /b 0
call :TrimSpaces MK_V MK_VT
if not defined MK_VT exit /b 0

if /i "!MK_N!"=="device" (
    set "MB_DEV=!MK_VT!"
    exit /b 0
)
if /i "!MK_N!"=="osdevice" (
    set "MB_OSDEV=!MK_VT!"
    exit /b 0
)

rem Locale-independent ASCII device value prefixes (works in EN, TC, SC, JA, DE, FR...)
set "IS_DEV_VAL=0"
if /i "!MK_VT:~0,10!"=="partition=" set "IS_DEV_VAL=1"
if /i "!MK_VT:~0,8!"=="ramdisk=" set "IS_DEV_VAL=1"
if /i "!MK_VT:~0,7!"=="locate=" set "IS_DEV_VAL=1"
if /i "!MK_VT:~0,4!"=="vhd=" set "IS_DEV_VAL=1"
if /i "!MK_VT!"=="boot" set "IS_DEV_VAL=1"
if /i "!MK_VT!"=="unknown" set "IS_DEV_VAL=1"

if "!IS_DEV_VAL!"=="1" (
    if not defined MB_DEV (
        set "MB_DEV=!MK_VT!"
    ) else if not defined MB_OSDEV (
        set "MB_OSDEV=!MK_VT!"
    )
)
exit /b 0

:FlushMergeBlk
set "MB_ACT=0"
if not defined MB_ID exit /b 0
call :FindEntryById "!MB_ID!" M_EIX STORE
if !M_EIX! EQU 0 exit /b 0

call :SanitizeDisplayStr MB_DEV 120
call :SanitizeDisplayStr MB_OSDEV 120

if /i "!MB_ID!"=="!BOOTMGR_ID!" if defined MB_DEV set "BOOTMGR_DEV=!MB_DEV!"

for %%K in (!M_EIX!) do (
    if defined MB_DEV set "E_DEV_%%K=!MB_DEV!"
    if defined MB_OSDEV set "E_OSDEV_%%K=!MB_OSDEV!"
    set "CHK_RD1=!E_DEV_%%K!"
    set "CHK_RD2=!E_OSDEV_%%K!"
    if defined CHK_RD1 if /i "!CHK_RD1:~0,8!"=="ramdisk=" (
        set "E_ISWINRE_%%K=1"
        set "E_ISOS_%%K=0"
    )
    if defined CHK_RD2 if /i "!CHK_RD2:~0,8!"=="ramdisk=" (
        set "E_ISWINRE_%%K=1"
        set "E_ISOS_%%K=0"
    )
)
if exist "!MB_RAW!" copy /y "!MB_RAW!" "!WORKDIR!\raw_!M_EIX!.txt" >nul 2>&1
exit /b 0

:ParseFwMgrLocaleSafe
set "PFM_FILE=%~1"
set "FW_MGR_PARSED=1"
set "FM_EN_MODE=0"
set "FM_CUR_KEY="
set "FM_LIST_CNT=0"
set "FM_LIST_1="
set "FM_SKIP_FIRST=1"
set "FM_IN_BLK=0"
set "FM_PEND="
set "FM_HAVEP=0"

for /f usebackq^ delims^=^ eol^= %%L in ("!PFM_FILE!") do (
    set "FML=%%L"
    call :ProcessFwMgrLine
)
if "!FM_HAVEP!"=="1" if "!FM_IN_BLK!"=="1" call :ParseFwMgrBody

if "!FM_EN_MODE!"=="0" (
    if !FM_LIST_CNT! EQU 1 (
        for %%G in (!FM_LIST_1!) do (
            set /a FW_COUNT+=1
            set "FW_ID_!FW_COUNT!=%%G"
        )
    ) else if !FM_LIST_CNT! GTR 1 (
        set "FW_READ_ONLY=1"
        call :LogLine "[Warning] Localized {fwbootmgr} contains !FM_LIST_CNT! GUID lists; NVRAM writes locked."
    ) else (
        set "FW_READ_ONLY=1"
        call :LogLine "[Warning] Localized {fwbootmgr} displayorder not identified; NVRAM writes locked."
    )
)
exit /b 0

:ProcessFwMgrLine
if not defined FML exit /b 0
set "F_DASH=!FML: =!"
if "!F_DASH:~0,4!"=="----" (
    set "FM_IN_BLK=1"
    set "FM_SKIP_FIRST=1"
    set "FM_PEND="
    set "FM_HAVEP=0"
    exit /b 0
)
if "!FM_HAVEP!"=="1" if "!FM_IN_BLK!"=="1" call :ParseFwMgrBody
set "FM_PEND=!FML!"
set "FM_HAVEP=1"
exit /b 0

:ParseFwMgrBody
set "FMB=!FM_PEND!"
if not defined FMB exit /b 0
set "FMB=!FMB:"=!"
if "!FMB:~0,1!"==" " (
    call :ExtractGuidFromText FMB FG_T
    if defined FG_T (
        if /i "!FM_CUR_KEY!"=="DISPLAYORDER" (
            set /a FW_COUNT+=1
            set "FW_ID_!FW_COUNT!=!FG_T!"
        ) else if /i "!FM_CUR_KEY!"=="BOOTSEQUENCE" (
            if not defined FWBOOTSEQ_ID set "FWBOOTSEQ_ID=!FG_T!"
        ) else if !FM_LIST_CNT! GTR 0 (
            set "FM_LIST_!FM_LIST_CNT!=!FM_LIST_%FM_LIST_CNT%! !FG_T!"
        )
    )
    exit /b 0
)
set "FM_CUR_KEY="
set "FK_N="
set "FK_V="
for /f "tokens=1*" %%A in ("!FMB!") do (
    set "FK_N=%%A"
    set "FK_V=%%B"
)
if "!FM_SKIP_FIRST!"=="1" (
    set "FM_SKIP_FIRST=0"
    exit /b 0
)
if /i "!FK_N!"=="displayorder" (
    set "FM_EN_MODE=1"
    set "FM_CUR_KEY=DISPLAYORDER"
    call :ExtractGuidFromText FK_V FG_T
    if defined FG_T (
        set /a FW_COUNT+=1
        set "FW_ID_!FW_COUNT!=!FG_T!"
    )
    exit /b 0
)
if /i "!FK_N!"=="bootsequence" (
    set "FM_EN_MODE=1"
    set "FM_CUR_KEY=BOOTSEQUENCE"
    call :ExtractGuidFromText FK_V FG_T
    if defined FG_T if not defined FWBOOTSEQ_ID set "FWBOOTSEQ_ID=!FG_T!"
    exit /b 0
)
call :ExtractGuidFromText FK_V FG_T
if defined FG_T (
    set /a FM_LIST_CNT+=1
    set "FM_LIST_!FM_LIST_CNT!=!FG_T!"
)
exit /b 0

:ParseFwEntriesLocaleSafe
set "PFE_FILE=%~1"
set "FE_ACT=0"
set "FE_HAVEP=0"
set "FE_PEND="
set "FE_TYPE="
set "FE_NEXT_ID=0"
set "FE_ID="
set "FE_DESC="
set "FE_DEV="
set "FE_PATH="
set "FE_RAW=!WORKDIR!\cur_fwblk.txt"
if exist "!FE_RAW!" del /f /q "!FE_RAW!" >nul 2>&1

for /f usebackq^ delims^=^ eol^= %%L in ("!PFE_FILE!") do (
    set "FEL=%%L"
    call :ProcessFwEntryLine
)
if "!FE_HAVEP!"=="1" if "!FE_ACT!"=="1" call :ParseFwEntryBody
if "!FE_ACT!"=="1" call :FlushFwEntryBlk
exit /b 0

:ProcessFwEntryLine
if not defined FEL exit /b 0
set "FE_DASH=!FEL: =!"
if "!FE_DASH:~0,4!"=="----" (
    if "!FE_ACT!"=="1" call :FlushFwEntryBlk
    set "FE_ACT=1"
    set "FE_TYPE=!FE_PEND!"
    set "FE_HAVEP=0"
    set "FE_ID="
    set "FE_DESC="
    set "FE_DEV="
    set "FE_PATH="
    set "FE_NEXT_ID=1"
    >"!FE_RAW!" echo(!FE_TYPE!
    >>"!FE_RAW!" echo(!FEL!
    set "FE_PEND="
    exit /b 0
)
if "!FE_HAVEP!"=="1" if "!FE_ACT!"=="1" call :ParseFwEntryBody
set "FE_PEND=!FEL!"
set "FE_HAVEP=1"
exit /b 0

:ParseFwEntryBody
set "FEB=!FE_PEND!"
if not defined FEB exit /b 0
>>"!FE_RAW!" echo(!FEB!
set "FEB=!FEB:"=!"
if "!FEB:~0,1!"==" " exit /b 0

set "FEK_N="
set "FEK_V="
for /f "tokens=1*" %%A in ("!FEB!") do (
    set "FEK_N=%%A"
    set "FEK_V=%%B"
)
if "!FE_NEXT_ID!"=="1" (
    set "FE_NEXT_ID=0"
    call :ExtractGuidFromText FEK_V FEG_1
    if defined FEG_1 set "FE_ID=!FEG_1!"
    exit /b 0
)
if not defined FEK_V exit /b 0
call :TrimSpaces FEK_V FEK_VT
if not defined FEK_VT exit /b 0

if /i "!FEK_N!"=="description" (
    set "FE_DESC=!FEK_VT!"
    exit /b 0
)
if /i "!FEK_N!"=="device" (
    set "FE_DEV=!FEK_VT!"
    exit /b 0
)
if /i "!FEK_N!"=="path" (
    set "FE_PATH=!FEK_VT!"
    exit /b 0
)

rem Locale-independent value classification for non-English bcdedit firmware output
if /i "!FEK_VT:~0,10!"=="partition=" (
    set "FE_DEV=!FEK_VT!"
    exit /b 0
)
if /i "!FEK_VT:~0,7!"=="locate=" (
    set "FE_DEV=!FEK_VT!"
    exit /b 0
)
if "!FEK_VT:~0,1!"=="\" if /i "!FEK_VT:~-4!"==".efi" (
    set "FE_PATH=!FEK_VT!"
    exit /b 0
)
if not defined FE_DESC (
    call :ExtractGuidFromText FEK_VT CHK_G
    if not defined CHK_G (
        call :IsAllDigits "!FEK_VT!" CHK_D
        if not "!CHK_D!"=="1" if /i not "!FEK_VT!"=="Yes" if /i not "!FEK_VT!"=="No" (
            set "FE_DESC=!FEK_VT!"
        )
    )
)
exit /b 0

:FlushFwEntryBlk
set "FE_ACT=0"
if not defined FE_ID exit /b 0
call :ValidateGuid "!FE_ID!" V_FE
if not "!V_FE!"=="1" exit /b 0

call :SanitizeDisplayStr FE_DESC 100
call :SanitizeDisplayStr FE_DEV 120
call :SanitizeDisplayStr FE_PATH 160
call :SanitizeDisplayStr FE_TYPE 80

if /i "!FE_ID!"=="!BOOTMGR_ID!" if defined FE_DEV set "LIVE_BOOTMGR_DEV=!FE_DEV!"

if "!IS_OFFLINE!"=="0" (
    call :FindEntryById "!FE_ID!" DUP_FEIX ANY
    if !DUP_FEIX! GTR 0 (
        for %%K in (!DUP_FEIX!) do (
            set "E_IN_LIVEFW_%%K=1"
            set "E_ISFW_%%K=1"
            if not defined E_DEV_%%K if defined FE_DEV set "E_DEV_%%K=!FE_DEV!"
            if not defined E_PATH_%%K if defined FE_PATH set "E_PATH_%%K=!FE_PATH!"
            if "!E_DESC_%%K!"=="(Unnamed)" if defined FE_DESC set "E_DESC_%%K=!FE_DESC!"
        )
        exit /b 0
    )
) else (
    call :FindEntryById "!FE_ID!" DUP_FEIX LIVEFW
    if !DUP_FEIX! GTR 0 exit /b 0
)

if not defined FE_DESC set "FE_DESC=(Unnamed)"

set /a E_COUNT+=1
set "E_ID_!E_COUNT!=!FE_ID!"
set "E_SRC_!E_COUNT!=LIVEFW"
set "E_IN_STORE_!E_COUNT!=0"
set "E_IN_LIVEFW_!E_COUNT!=1"
set "E_TYPE_!E_COUNT!=!FE_TYPE!"
set "E_DESC_!E_COUNT!=!FE_DESC!"
set "E_DEV_!E_COUNT!=!FE_DEV!"
set "E_OSDEV_!E_COUNT!="
set "E_SYSROOT_!E_COUNT!="
set "E_PATH_!E_COUNT!=!FE_PATH!"
set "E_LOCALE_!E_COUNT!="
set "E_DEF_!E_COUNT!="
set "E_TO_!E_COUNT!="
set "E_POLICY_!E_COUNT!="
set "E_SAFEBOOT_!E_COUNT!="
set "E_SBALT_!E_COUNT!="
set "E_TESTSIGN_!E_COUNT!="
set "E_DISPBM_!E_COUNT!="
set "E_RECSEQ_!E_COUNT!="
set "E_RESOBJ_!E_COUNT!="

call :IsProtectedGuid "!FE_ID!" P_CHK
set "E_ISPROT_!E_COUNT!=!P_CHK!"
set "E_ISFW_!E_COUNT!=1"
set "E_ISDEVOPT_!E_COUNT!=0"
set "E_ISWINRE_!E_COUNT!=0"
set "E_ISHIB_!E_COUNT!=0"
set "E_ISOS_!E_COUNT!=0"
set "E_ISWINEFI_!E_COUNT!=0"
if exist "!FE_RAW!" copy /y "!FE_RAW!" "!WORKDIR!\raw_!E_COUNT!.txt" >nul 2>&1
exit /b 0

:DiagnoseEntries
set "WARN_COUNT=0"
set "ORP_COUNT=0"

for /l %%Y in (1,1,!E_COUNT!) do (
    set "CHK_ID=!E_ID_%%Y!"
    set "CHK_INST=!E_IN_STORE_%%Y!"
    if "!IS_OFFLINE!"=="0" (
        call :IsInList FW !FW_COUNT! "!CHK_ID!" IN_FW_LIVE
        if "!IN_FW_LIVE!"=="1" set "E_IN_LIVEFW_%%Y=1"
    )
    if "!CHK_INST!"=="1" (
        if defined WINRE_REFS (
            for %%R in (!WINRE_REFS!) do (
                if /i "%%R"=="!CHK_ID!" (
                    set "E_ISWINRE_%%Y=1"
                    set "E_ISOS_%%Y=0"
                )
            )
        )
        if defined HIBER_REFS (
            for %%H in (!HIBER_REFS!) do (
                if /i "%%H"=="!CHK_ID!" (
                    set "E_ISHIB_%%Y=1"
                    set "E_ISOS_%%Y=0"
                )
            )
        )
    )

    set "IS_WEFI=0"
    set "D_DEV=!E_DEV_%%Y!"
    set "D_OS=!E_OSDEV_%%Y!"
    set "D_PTH=!E_PATH_%%Y!"
    set "D_SYS=!E_SYSROOT_%%Y!"
    set "D_DSC=!E_DESC_%%Y!"
    set "DEV_UNK=0"
    if defined D_DEV if /i not "!D_DEV!"=="!D_DEV:unknown=!" set "DEV_UNK=1"

    if "!DEV_UNK!"=="0" if defined D_PTH (
        if /i not "!D_PTH!"=="!D_PTH:\efi\microsoft\boot\bootmgfw.efi=!" (
            set "IS_WEFI=1"
        ) else (
            set "IS_FALLBACK_BOOT=0"
            if /i "!D_PTH!"=="\EFI\Boot\bootx64.efi" set "IS_FALLBACK_BOOT=1"
            if /i "!D_PTH!"=="\EFI\Boot\bootaa64.efi" set "IS_FALLBACK_BOOT=1"
            if /i "!D_PTH!"=="\EFI\Boot\bootia32.efi" set "IS_FALLBACK_BOOT=1"
            if "!IS_FALLBACK_BOOT!"=="1" (
                set "IS_VTY_DESC=0"
                if defined D_DSC if /i not "!D_DSC!"=="!D_DSC:ventoy=!" set "IS_VTY_DESC=1"
                if "!IS_VTY_DESC!"=="0" if defined LIVE_BOOTMGR_DEV if /i "!D_DEV!"=="!LIVE_BOOTMGR_DEV!" (
                    set "IS_WEFI=1"
                )
            )
        )
    )
    set "E_ISWINEFI_%%Y=!IS_WEFI!"

    set "DG=NOT-CHECKED"
    if "!E_ISPROT_%%Y!"=="0" (
        if "!DEV_UNK!"=="1" (
            set "DG=UNKNOWN-DEV"
        ) else if defined D_OS (
            if /i not "!D_OS!"=="!D_OS:unknown=!" set "DG=UNKNOWN-DEV"
        )

        if not "!DG!"=="UNKNOWN-DEV" if defined D_DEV (
            call :TrimSpaces D_DEV D_DEV_T
            if /i "!D_DEV_T:~0,10!"=="partition=" (
                set "P_VAL=!D_DEV_T:~10!"
                if "!P_VAL:~1,2!"==":" (
                    set "P_DRV=!P_VAL:~0,2!"
                    if not exist "!P_DRV!\" (
                        set "DG=UNMOUNTED"
                    ) else if defined D_PTH if "!D_PTH:~0,1!"=="\" (
                        if exist "!P_DRV!!D_PTH!" (
                            set "DG=OK"
                        ) else (
                            vol !P_DRV! >nul 2>&1
                            if errorlevel 1 (
                                set "DG=LOCKED/UNREAD"
                            ) else (
                                set "DG=FILE-MISS"
                            )
                        )
                    ) else (
                        vol !P_DRV! >nul 2>&1
                        if errorlevel 1 (
                            set "DG=LOCKED/UNREAD"
                        ) else (
                            set "DG=OK"
                        )
                    )
                )
            )
        )
        if not "!DG!"=="UNKNOWN-DEV" if not "!DG!"=="UNMOUNTED" if not "!DG!"=="LOCKED/UNREAD" if not "!DG!"=="FILE-MISS" if defined D_OS (
            call :TrimSpaces D_OS D_OS_T
            if /i "!D_OS_T:~0,10!"=="partition=" (
                set "O_VAL=!D_OS_T:~10!"
                if "!O_VAL:~1,2!"==":" (
                    set "O_DRV=!O_VAL:~0,2!"
                    if not exist "!O_DRV!\" (
                        set "DG=UNMOUNTED"
                    ) else if defined D_SYS if "!D_SYS:~0,1!"=="\" (
                        if not exist "!O_DRV!!D_SYS!" (
                            vol !O_DRV! >nul 2>&1
                            if errorlevel 1 (
                                set "DG=LOCKED/UNREAD"
                            ) else (
                                set "DG=SYS-MISS"
                            )
                        ) else if "!E_ISOS_%%Y!"=="1" (
                            set "WL_OK=0"
                            if exist "!O_DRV!!D_SYS!\System32\winload.efi" set "WL_OK=1"
                            if exist "!O_DRV!!D_SYS!\System32\winload.exe" set "WL_OK=1"
                            if "!WL_OK!"=="1" (
                                set "DG=OK"
                            ) else (
                                set "DG=WINLOAD-MISS"
                            )
                        ) else (
                            set "DG=OK"
                        )
                    )
                )
            )
        )
    )
    set "E_DIAG_%%Y=!DG!"
    if /i not "!DG!"=="OK" if /i not "!DG!"=="NOT-CHECKED" set /a WARN_COUNT+=1
)

for /l %%Y in (1,1,!MENU_COUNT!) do (
    set "OID=!MENU_ID_%%Y!"
    call :FindEntryById "!OID!" F_EIX STORE
    if !F_EIX! EQU 0 (
        call :IsOrphanTracked "!OID!" STORE IN_ORP
        if "!IN_ORP!"=="0" (
            set /a ORP_COUNT+=1
            set "ORP_ID_!ORP_COUNT!=!OID!"
            set "ORP_SRC_!ORP_COUNT!=STORE"
            set /a WARN_COUNT+=1
        )
    )
)
for /l %%Y in (1,1,!FW_COUNT!) do (
    set "OID=!FW_ID_%%Y!"
    call :FindEntryById "!OID!" F_EIX LIVEFW
    if !F_EIX! EQU 0 (
        call :IsOrphanTracked "!OID!" LIVEFW IN_ORP
        if "!IN_ORP!"=="0" (
            set /a ORP_COUNT+=1
            set "ORP_ID_!ORP_COUNT!=!OID!"
            set "ORP_SRC_!ORP_COUNT!=LIVEFW"
            set /a WARN_COUNT+=1
        )
    )
)
exit /b 0

:IsOrphanTracked
set "IOT_ID=%~1"
set "IOT_SRC=%~2"
set "%~3=0"
for /l %%I in (1,1,!ORP_COUNT!) do (
    if /i "!ORP_ID_%%I!"=="!IOT_ID!" if /i "!ORP_SRC_%%I!"=="!IOT_SRC!" (
        set "%~3=1"
        exit /b 0
    )
)
exit /b 0

rem ============================================================================
rem  SAFETY CHECKS, TRIPLE CONFIRMATION & VERIFIED AUTO-BACKUP
rem ============================================================================
:CheckBootPathRisks
set "CBR_ID=%~1"
set "CBR_ACT=%~2"
set "CBR_SRC=%~3"
if not defined CBR_SRC set "CBR_SRC=STORE"
for /l %%I in (1,1,15) do set "RISK_TXT_%%I="
set "RISK_COUNT=0"

call :FindEntryById "!CBR_ID!" CBR_EIX "!CBR_SRC!"
set "CBR_INFW=0"
if !CBR_EIX! GTR 0 (
    for %%K in (!CBR_EIX!) do set "CBR_INFW=!E_IN_LIVEFW_%%K!"
)

set "CHECK_CUR=0"
if "!IS_OFFLINE!"=="0" set "CHECK_CUR=1"
if "!OFFLINE_IS_LIVE_ESP!"=="1" set "CHECK_CUR=1"

set "CHK_ST_RISK=0"
if /i "!CBR_SRC!"=="STORE" set "CHK_ST_RISK=1"
if /i "!CBR_SRC!"=="BOTH" set "CHK_ST_RISK=1"

if "!CHECK_CUR!"=="1" if "!CHK_ST_RISK!"=="1" if defined CURRENT_ID (
    if /i "!CBR_ID!"=="!CURRENT_ID!" (
        set /a RISK_COUNT+=1
        set "RISK_TXT_!RISK_COUNT!=This entry is the currently running Windows OS ({current})"
    ) else if !CBR_EIX! GTR 0 (
        call :FindEntryById "!CURRENT_ID!" CUR_EIX STORE
        if !CUR_EIX! GTR 0 (
            for %%K in (!CBR_EIX!) do (
                set "T_OS=!E_ISOS_%%K!"
                set "T_OD=!E_OSDEV_%%K!"
                set "T_SR=!E_SYSROOT_%%K!"
            )
            for %%K in (!CUR_EIX!) do (
                set "C_OD=!E_OSDEV_%%K!"
                set "C_SR=!E_SYSROOT_%%K!"
            )
            if "!T_OS!"=="1" if defined T_OD if /i "!T_OD!"=="!C_OD!" if defined T_SR if /i "!T_SR!"=="!C_SR!" (
                set /a RISK_COUNT+=1
                set "RISK_TXT_!RISK_COUNT!=This entry points to the same Windows directory as current OS (!T_OD!!T_SR!)"
            )
        )
    )
)
if "!CHK_ST_RISK!"=="1" if defined DEFAULT_ID if /i "!CBR_ID!"=="!DEFAULT_ID!" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=This entry is the current default boot OS ({default})"
)
if /i "!CBR_ID!"=="!BOOTMGR_ID!" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=This entry is Windows Boot Manager ({bootmgr}); removing may prevent booting"
)

set "CHK_FW_RISK=0"
if /i "!CBR_ACT!"=="HIDEFW" set "CHK_FW_RISK=1"
if /i "!CBR_ACT!"=="DELETE" (
    if /i "!CBR_SRC!"=="LIVEFW" set "CHK_FW_RISK=1"
    if /i "!CBR_SRC!"=="BOTH" set "CHK_FW_RISK=1"
    if "!CBR_INFW!"=="1" set "CHK_FW_RISK=1"
)
if "!CHK_FW_RISK!"=="1" if "!IS_UEFI!"=="1" (
    if !FW_COUNT! GTR 0 if /i "!FW_ID_1!"=="!CBR_ID!" (
        set /a RISK_COUNT+=1
        set "RISK_TXT_!RISK_COUNT!=This entry is currently #1 in motherboard UEFI firmware boot order"
    )
    if !CBR_EIX! GTR 0 (
        for %%K in (!CBR_EIX!) do (
            set "C_WEFI=!E_ISWINEFI_%%K!"
            set "C_PTH=!E_PATH_%%K!"
        )
        if "!C_WEFI!"=="1" (
            set /a RISK_COUNT+=1
            set "RISK_TXT_!RISK_COUNT!=This entry points to a Windows UEFI bootloader (!C_PTH!)"
        )
    )
    call :IsInList FW !FW_COUNT! "!CBR_ID!" IN_FW_R
    if "!IN_FW_R!"=="1" (
        set "REM_WINFW=0"
        for /l %%I in (1,1,!FW_COUNT!) do (
            set "FID_R=!FW_ID_%%I!"
            if /i not "!FID_R!"=="!CBR_ID!" (
                if /i "!FID_R!"=="!BOOTMGR_ID!" (
                    set /a REM_WINFW+=1
                ) else (
                    call :FindEntryById "!FID_R!" FE_R LIVEFW
                    if !FE_R! GTR 0 (
                        for %%K in (!FE_R!) do set "FE_WE=!E_ISWINEFI_%%K!"
                        if "!FE_WE!"=="1" set /a REM_WINFW+=1
                    )
                )
            )
        )
        if !REM_WINFW! EQU 0 (
            set /a RISK_COUNT+=1
            set "RISK_TXT_!RISK_COUNT!=No valid Windows Boot Manager entry will remain in UEFI boot order"
        )
    )
)

set "CHK_MENU_RISK=0"
if /i "!CBR_ACT!"=="HIDEMENU" set "CHK_MENU_RISK=1"
if /i "!CBR_ACT!"=="DELETE" if "!CHK_ST_RISK!"=="1" set "CHK_MENU_RISK=1"
if "!CHK_MENU_RISK!"=="1" (
    call :IsInList MENU !MENU_COUNT! "!CBR_ID!" IN_MN_R
    if "!IN_MN_R!"=="1" (
        set "REM_OS=0"
        for /l %%I in (1,1,!MENU_COUNT!) do (
            set "MID_R=!MENU_ID_%%I!"
            if /i not "!MID_R!"=="!CBR_ID!" (
                call :FindEntryById "!MID_R!" ME_R STORE
                if !ME_R! GTR 0 (
                    for %%K in (!ME_R!) do set "ME_OS=!E_ISOS_%%K!"
                    if "!ME_OS!"=="1" set /a REM_OS+=1
                )
            )
        )
        if !REM_OS! EQU 0 (
            set /a RISK_COUNT+=1
            set "RISK_TXT_!RISK_COUNT!=No Windows OS loaders will remain in the Boot Menu"
        )
    )
)
exit /b 0

:ConfirmTripleDanger
set "TD_ACT=%~1"
set "TD_NAME=%~2"
set "TD_ID=%~3"
set "TD_ISFW=%~4"
set "TRIPLE_OK=0"

echo.
echo ================================================================================
echo  [CONFIRMATION 1 / 3] HIGH-RISK BOOT PATH WARNING
echo ================================================================================
echo  Action : !TD_ACT!
echo  Target : !TD_NAME!
echo  ID     : !TD_ID!
echo.
echo  Detected risks:
for /l %%I in (1,1,!RISK_COUNT!) do echo    * !RISK_TXT_%%I!
echo --------------------------------------------------------------------------------
set "A1="
call :ReadInput A1 " Do you want to continue? [Y/N]: "
if /i not "!A1!"=="Y" (
    call :LogLine "[Blocked 1/3] !TD_ACT! (!TD_ID!)"
    exit /b 1
)

echo.
echo ================================================================================
echo  [CONFIRMATION 2 / 3] CONFIRM CONSEQUENCES
echo ================================================================================
echo  If you remove your only valid boot path, your PC will NOT boot into Windows!LIT_BANG!
if "!TD_ISFW!"=="1" (
    echo  NOTE: Motherboard NVRAM entries/order CANNOT be restored from BCD backups.
) else (
    echo  An automatic verified BCD backup will be attempted before execution.
)
echo --------------------------------------------------------------------------------
set "A2="
call :ReadInput A2 " Are you sure you have backups or another valid boot path? [Y/N]: "
if /i not "!A2!"=="Y" (
    call :LogLine "[Blocked 2/3] !TD_ACT! (!TD_ID!)"
    exit /b 1
)

echo.
echo ================================================================================
echo  [FINAL CONFIRMATION 3 / 3] TYPE 'YES' TO UNLOCK EXECUTION
echo ================================================================================
set "A3="
call :ReadInput A3 " Type YES in full without quotes to execute (anything else cancels): "
set "A3_Q1=!A3:"=X!"
set "A3_Q2=!A3:"=Y!"
if not "!A3_Q1!"=="!A3_Q2!" (
    call :LogLine "[Blocked 3/3 - Quotes Rejected] !TD_ACT! (!TD_ID!)"
    exit /b 1
)
if /i not "!A3!"=="YES" (
    call :LogLine "[Blocked 3/3] !TD_ACT! (!TD_ID!)"
    exit /b 1
)

set "TRIPLE_OK=1"
call :LogLine "[Approved 3/3] !TD_ACT! (!TD_ID!)"
exit /b 0

:ConfirmBitLockerRisk
set "BL_ACT=%~1"
set "BL_OK=1"
call :CheckBitLocker
if "!BL_STATE!"=="OFF" exit /b 0
set "BL_OK=0"
echo.
if "!BL_STATE!"=="UNKNOWN" (
    echo  [BITLOCKER NOTICE] BitLocker status could not be verified (!BL_DETAIL!).
    echo  If BitLocker is enabled on your OS drive, [!BL_ACT!] may require your
    echo  48-digit BitLocker recovery key on next boot.
) else (
    echo  [BITLOCKER WARNING] BitLocker is !BL_STATE! (!BL_DETAIL!).
    echo  Performing [!BL_ACT!] may require your 48-digit recovery key on next boot.
)
set "BL_ANS="
call :ReadInput BL_ANS " Confirm you have your 48-digit BitLocker recovery key and continue? [Y/N]: "
if /i "!BL_ANS!"=="Y" set "BL_OK=1"
exit /b 0

:GetTimestampStamp
set "GTS_D="
set "RAW_D=%DATE%"
set "GTS_I=0"
:GtsDateLoop
set "GTS_C=!RAW_D:~%GTS_I%,1!"
if defined GTS_C (
    for %%N in (0 1 2 3 4 5 6 7 8 9) do (
        if "!GTS_C!"=="%%N" set "GTS_D=!GTS_D!%%N"
    )
    set /a GTS_I+=1
    if !GTS_I! LSS 32 goto :GtsDateLoop
)
if not defined GTS_D set "GTS_D=00000000"
set "GTS_T=!TIME:~0,2!!TIME:~3,2!!TIME:~6,2!!TIME:~9,2!"
set "GTS_T=!GTS_T: =0!"
set "%~1=!GTS_D!_!GTS_T!_!RANDOM!"
exit /b 0

:NormalizeTxTag
rem %1=raw tag (empty | TX_LABEL | LABEL | ready timestamp), %2=output var
rem Always yields a unique timestamped tag so fixed TX_* labels never overwrite
rem history: TX_DEL -> <timestamp>_DEL ; a ready timestamp is kept as-is so a
rem caller can pair AutoBackup+SnapshotFw under one transaction id.
set "NTX_IN=%~1"
set "NTX_LBL="
set "NTX_OUT="
if not defined NTX_IN goto :NtxGen
if /i "!NTX_IN:~0,3!"=="TX_" set "NTX_LBL=!NTX_IN:~3!"
if defined NTX_LBL goto :NtxGen
rem Ready timestamp (starts with digit and contains underscore): keep verbatim
set "NTX_C0=!NTX_IN:~0,1!"
for %%N in (0 1 2 3 4 5 6 7 8 9) do if "!NTX_C0!"=="%%N" if not "!NTX_IN!"=="!NTX_IN:_=!" set "NTX_OUT=!NTX_IN!"
if defined NTX_OUT goto :NtxDone
set "NTX_LBL=!NTX_IN!"
:NtxGen
call :GetTimestampStamp NTX_TS
set "NTX_OUT=!NTX_TS!"
if defined NTX_LBL set "NTX_OUT=!NTX_TS!_!NTX_LBL!"
:NtxDone
rem Strip path-hostile characters from the final tag
set "NTX_OUT=!NTX_OUT:\=!"
set "NTX_OUT=!NTX_OUT:/=!"
set "NTX_OUT=!NTX_OUT::=!"
set "NTX_OUT=!NTX_OUT: =!"
set "NTX_OUT=!NTX_OUT:"=!"
set "%~2=!NTX_OUT!"
exit /b 0

:AutoBackup
set "TX_TAG=%~1"
set "BAK_OK=0"
if "!NVRAM_ONLY!"=="1" exit /b 0
if not exist "!BACKUP_DIR!" mkdir "!BACKUP_DIR!" >nul 2>&1
call :NormalizeTxTag "!TX_TAG!" TX_TAG

if "!IS_OFFLINE!"=="1" (
    if not defined STORE_PATH exit /b 1
    if not exist "!STORE_PATH!" exit /b 1
    set "BF_TMP=!BACKUP_DIR!\bcd_offline_!TX_TAG!.tmp"
    set "BF=!BACKUP_DIR!\bcd_offline_!TX_TAG!.bcd"
    copy /y "!STORE_PATH!" "!BF_TMP!" >nul 2>&1
    set "V_OK=0"
    if exist "!BF_TMP!" (
        for %%Z in ("!BF_TMP!") do (
            if %%~zZ GTR 0 (
                "!BCDEDIT!" /store "!BF_TMP!" /enum all /v >nul 2>&1
                if not errorlevel 1 set "V_OK=1"
            )
        )
    )
    if "!V_OK!"=="1" (
        move /y "!BF_TMP!" "!BF!" >nul 2>&1
        set "MV_RC=!ERRORLEVEL!"
        if "!MV_RC!"=="0" if exist "!BF!" if not exist "!BF_TMP!" (
            set "BAK_OK=1"
            call :LogLine "[AutoBackup] Verified offline BCD saved: !BF!"
            for %%N in ("!BF!") do set "BF_NAME=%%~nxN"
            call :PruneOldFiles "!BACKUP_DIR!" "bcd_offline_*.bcd" 15 "!BF_NAME!"
        )
    ) else (
        if exist "!BF_TMP!" del /f /q "!BF_TMP!" >nul 2>&1
        call :LogLine "[AutoBackup] Offline BCD backup verification failed."
    )
    exit /b 0
)

set "BF_TMP=!BACKUP_DIR!\bcd_auto_!TX_TAG!.tmp"
set "BF=!BACKUP_DIR!\bcd_auto_!TX_TAG!.bcd"
"!BCDEDIT!" /export "!BF_TMP!" >nul 2>&1
set "V_OK=0"
if not errorlevel 1 if exist "!BF_TMP!" (
    for %%Z in ("!BF_TMP!") do (
        if %%~zZ GTR 0 (
            "!BCDEDIT!" /store "!BF_TMP!" /enum all /v >nul 2>&1
            if not errorlevel 1 set "V_OK=1"
        )
    )
)
if "!V_OK!"=="1" (
    move /y "!BF_TMP!" "!BF!" >nul 2>&1
    set "MV_RC=!ERRORLEVEL!"
    if "!MV_RC!"=="0" if exist "!BF!" if not exist "!BF_TMP!" (
        set "BAK_OK=1"
        call :LogLine "[AutoBackup] Verified live BCD saved: !BF!"
        for %%N in ("!BF!") do set "BF_NAME=%%~nxN"
        call :PruneOldFiles "!BACKUP_DIR!" "bcd_auto_*.bcd" 15 "!BF_NAME!"
    )
) else (
    if exist "!BF_TMP!" del /f /q "!BF_TMP!" >nul 2>&1
    call :LogLine "[AutoBackup] Live export or verification failed."
)
exit /b 0

:SnapshotFw
set "SNAP_OK=0"
set "FW_TX=%~1"
if not "!IS_UEFI!"=="1" exit /b 0
if not exist "!BACKUP_DIR!" mkdir "!BACKUP_DIR!" >nul 2>&1
call :NormalizeTxTag "!FW_TX!" FW_TX
set "SF_TMP=!BACKUP_DIR!\fw_state_!FW_TX!.tmp"
set "SF=!BACKUP_DIR!\fw_state_!FW_TX!.txt"
"!BCDEDIT!" /enum firmware /v >"!SF_TMP!" 2>&1
if not errorlevel 1 if exist "!SF_TMP!" (
    for %%Z in ("!SF_TMP!") do (
        if %%~zZ GTR 0 (
            move /y "!SF_TMP!" "!SF!" >nul 2>&1
            set "MV_RC=!ERRORLEVEL!"
            if "!MV_RC!"=="0" if exist "!SF!" if not exist "!SF_TMP!" set "SNAP_OK=1"
            if "!SNAP_OK!"=="1" (
                call :LogLine "[AutoBackup] UEFI NVRAM text snapshot saved: !SF!"
                for %%N in ("!SF!") do set "SF_NAME=%%~nxN"
                call :PruneOldFiles "!BACKUP_DIR!" "fw_state_*.txt" 15 "!SF_NAME!"
            )
        ) else (
            del /f /q "!SF_TMP!" >nul 2>&1
        )
    )
) else (
    if exist "!SF_TMP!" del /f /q "!SF_TMP!" >nul 2>&1
)
exit /b 0

:ConfirmSnapOrAsk
rem After SnapshotFw: SNAP_ASK_OK=1 proceed / 0 abort (user declined)
set "SNAP_ASK_OK=1"
if "!SNAP_OK!"=="1" exit /b 0
if not "!IS_UEFI!"=="1" exit /b 0
set "CSA_ANS="
call :ReadInput CSA_ANS " [WARN] UEFI NVRAM snapshot failed!LIT_BANG! Continue without snapshot? [Y/N]: "
if /i not "!CSA_ANS!"=="Y" set "SNAP_ASK_OK=0"
exit /b 0

:EnsureSessionBackup
rem One verified auto-backup per store per session before small writes
rem (default/timeout/rename/copy/adv params...). Destructive ops keep their
rem own per-operation backup. Sets ESB_OK=1 to proceed, 0 to abort.
set "ESB_OK=1"
if "!NVRAM_ONLY!"=="1" exit /b 0
set "ESB_KEY=!IS_OFFLINE!|!STORE_PATH!"
if /i "!ESB_KEY!"=="!SESSION_BAK_KEY!" exit /b 0
call :AutoBackup TX_SESSION
if "!BAK_OK!"=="1" (
    set "SESSION_BAK_KEY=!ESB_KEY!"
    exit /b 0
)
set "ESB_ANS="
call :ReadInput ESB_ANS " [WARN] Session auto-backup failed!LIT_BANG! Continue without backup? [Y/N]: "
if /i not "!ESB_ANS!"=="Y" set "ESB_OK=0"
exit /b 0

:EnsureSessionFwSnap
rem One UEFI NVRAM snapshot per session before small firmware writes.
set "ESF_OK=1"
if not "!IS_UEFI!"=="1" exit /b 0
if "!SESSION_FW_SNAP!"=="1" exit /b 0
call :SnapshotFw TX_SESSION_FW
if "!SNAP_OK!"=="1" (
    set "SESSION_FW_SNAP=1"
    exit /b 0
)
set "ESF_ANS="
call :ReadInput ESF_ANS " [WARN] UEFI NVRAM snapshot failed!LIT_BANG! Continue without snapshot? [Y/N]: "
if /i not "!ESF_ANS!"=="Y" set "ESF_OK=0"
exit /b 0

:PruneOldFiles
set "PR_DIR=%~1"
set "PR_PAT=%~2"
set "PR_KEEP=%~3"
set "PR_PROTECT=%~4"
if !PR_KEEP! LSS 1 set "PR_KEEP=1"
set "PR_CNT=0"
for /f usebackq^ delims^=^ eol^= %%F in (`dir /a-d /b /o-d "!PR_DIR!\!PR_PAT!" 2^>nul`) do (
    set /a PR_CNT+=1
    if !PR_CNT! GTR !PR_KEEP! (
        set "PR_SKIP=0"
        if defined PR_PROTECT if /i "%%F"=="!PR_PROTECT!" set "PR_SKIP=1"
        if defined PRUNE_PROTECT_NAME if /i "%%F"=="!PRUNE_PROTECT_NAME!" set "PR_SKIP=1"
        if "!PR_SKIP!"=="0" del /f /q "!PR_DIR!\%%F" >nul 2>&1
    )
)
exit /b 0

:CheckDefaultWarnings
set "CD_ID=%~1"
set "CD_NAME=%~2"
set "%~3=1"
call :FindEntryById "!CD_ID!" CD_EIX STORE
if !CD_EIX! EQU 0 (
    echo [BLOCKED] Orphaned entry (!CD_ID!) has no BCD definition and cannot be set as default/next-boot.
    pause
    set "%~3=0"
    exit /b 1
)
for %%K in (!CD_EIX!) do (
    set "CD_DG=!E_DIAG_%%K!"
    set "CD_OS=!E_ISOS_%%K!"
    set "CD_WR=!E_ISWINRE_%%K!"
    set "CD_HB=!E_ISHIB_%%K!"
)
if "!CD_WR!"=="1" (
    echo [BLOCKED] WinRE Recovery entries cannot be set as default OS.
    pause
    set "%~3=0"
    exit /b 1
)
if "!CD_HB!"=="1" (
    echo [BLOCKED] Hibernate Resume entries cannot be set as default OS.
    pause
    set "%~3=0"
    exit /b 1
)
if /i not "!CD_DG!"=="OK" if /i not "!CD_DG!"=="NOT-CHECKED" (
    set "WD_ANS="
    call :ReadInput WD_ANS " [WARN] [!CD_NAME!] has status [!CD_DG!]. Continue anyway? [Y/N]: "
    if /i not "!WD_ANS!"=="Y" (
        set "%~3=0"
        exit /b 1
    )
) else if not "!CD_OS!"=="1" (
    set "NO_ANS="
    call :ReadInput NO_ANS " [NOTE] [!CD_NAME!] is not a standard Windows OS loader. Continue? [Y/N]: "
    if /i not "!NO_ANS!"=="Y" (
        set "%~3=0"
        exit /b 1
    )
)
if "!TIMEOUT_INF!"=="0" if "!TIMEOUT_SEC!"=="0" (
    set "WARN_T0=0"
    if "!IS_OFFLINE!"=="1" set "WARN_T0=1"
    if "!IS_OFFLINE!"=="0" if defined CURRENT_ID if /i not "!CD_ID!"=="!CURRENT_ID!" set "WARN_T0=1"
    if "!WARN_T0!"=="1" (
        set "Z0_ANS="
        call :ReadInput Z0_ANS " [WARN] Timeout is 0 sec^^! Boot menu will be skipped on next boot^^! Continue? [Y/N]: "
        if /i not "!Z0_ANS!"=="Y" (
            set "%~3=0"
            exit /b 1
        )
    )
)
exit /b 0

rem ============================================================================
rem  SHARED LIST, REORDER, RENAME, PAGER & DISKPART HELPERS
rem ============================================================================
:PageFile
set "PF_TGT=%~1"
if not exist "!PF_TGT!" exit /b 0
if defined MORECOM (
    "!MORECOM!" < "!PF_TGT!"
    exit /b 0
)
set "PF_LN_CNT=0"
set "PF_PG=1"
set "PF_QUIT=0"
for /f usebackq^ delims^=^ eol^= %%L in ("!PF_TGT!") do (
    if "!PF_QUIT!"=="0" (
        set "PF_OUT=%%L"
        echo(!PF_OUT!
        set /a PF_LN_CNT+=1
        if !PF_LN_CNT! GEQ 20 (
            set "PF_LN_CNT=0"
            set "PF_ANS="
            call :ReadInput PF_ANS "-- Page !PF_PG! [Enter=Next, Q=Quit] -- "
            if "!EOF_HIT!"=="1" set "PF_QUIT=1"
            if /i "!PF_ANS!"=="Q" set "PF_QUIT=1"
            set /a PF_PG+=1
        )
    )
)
exit /b 0

:PromptSelectFromList
set "PSL_KIND=%~1"
set "PSL_MAX=%~2"
set "%~3="
set "%~4="
if not "%~5"=="" set "%~5="
if !PSL_MAX! EQU 0 (
    echo [INFO] List is empty.
    pause
    exit /b 1
)
set "PSL_IN="
call :ReadInput PSL_IN " Select entry number [1-!PSL_MAX!] (blank=cancel): "
if "!PSL_IN!"=="" exit /b 1
call :ValidateIndex "!PSL_IN!" !PSL_MAX! PSL_IDX
if not defined PSL_IDX (
    echo [ERROR] Invalid selection.
    pause
    exit /b 1
)
if /i "!PSL_KIND!"=="MENU" (
    for %%K in (!PSL_IDX!) do set "%~3=!MENU_ID_%%K!"
    if not "%~5"=="" set "%~5=STORE"
    call :FindEntryById "!%~3!" FEI STORE
    if !FEI! GTR 0 (
        for %%K in (!FEI!) do set "%~4=!E_DESC_%%K!"
    ) else (
        set "%~4=(Orphaned)"
    )
) else if /i "!PSL_KIND!"=="FW" (
    for %%K in (!PSL_IDX!) do set "%~3=!FW_ID_%%K!"
    if not "%~5"=="" set "%~5=LIVEFW"
    call :FindEntryById "!%~3!" FEI LIVEFW
    if !FEI! GTR 0 (
        for %%K in (!FEI!) do set "%~4=!E_DESC_%%K!"
    ) else (
        set "%~4=(Orphaned)"
    )
) else if /i "!PSL_KIND!"=="ALL" (
    for %%K in (!PSL_IDX!) do (
        set "%~3=!ALL_ID_%%K!"
        set "%~4=!ALL_NAME_%%K!"
        if not "%~5"=="" set "%~5=!ALL_SRC_%%K!"
    )
)
exit /b 0

:ShowRawById
set "SR_ID=%~1"
set "SR_SRC=%~2"
call :FindEntryById "!SR_ID!" SR_EIX "!SR_SRC!"
echo.
echo ================================================================================
if !SR_EIX! GTR 0 if exist "!WORKDIR!\raw_!SR_EIX!.txt" (
    call :PageFile "!WORKDIR!\raw_!SR_EIX!.txt"
) else (
    echo  Identifier: !SR_ID!  [Source: !SR_SRC!]
    echo  ^(Definition not found in current store - orphaned reference.^)
)
echo ================================================================================
pause
exit /b 0

:DoRenameEntry
set "RN_ID=%~1"
set "RN_SRC=%~2"
call :NormalizeAliasGuid "!RN_ID!" RN_NORM_ID
call :IsNonRenameableGuid "!RN_NORM_ID!" IS_NR
if "!IS_NR!"=="1" (
    echo [WARN] System settings containers/firmware managers cannot be renamed.
    pause
    exit /b 1
)
call :FindEntryById "!RN_ID!" RN_EIX "!RN_SRC!"
if !RN_EIX! EQU 0 (
    echo [WARN] Orphaned entries have no definition and cannot be renamed.
    pause
    exit /b 1
)
call :RevalidateBeforeWrite "!RN_ID!" "!RN_SRC!" REV_OK
if not "!REV_OK!"=="1" exit /b 1

for %%K in (!RN_EIX!) do set "CUR_DESC=!E_DESC_%%K!"
set "USE_LIVE=0"
if /i "!RN_SRC!"=="LIVEFW" set "USE_LIVE=1"
if /i "!RN_SRC!"=="BOTH" set "USE_LIVE=1"

call :GetScopeTag "!RN_SRC!" SC_TAG
echo.
echo  Scope        : !SC_TAG!
echo  Current Name : !CUR_DESC!
if /i "!RN_NORM_ID!"=="!BOOTMGR_ID!" (
    echo  [NOTE] You are renaming Windows Boot Manager ({bootmgr}).
)
set "NEW_DESC="
call :ReadInput NEW_DESC " Enter new display name (blank=cancel): "
if not defined NEW_DESC exit /b 0
call :SanitizeName NEW_DESC SAFE_DESC
if not "!SAN_OK!"=="1" (
    pause
    exit /b 1
)
if "!USE_LIVE!"=="1" (
    call :EnsureSessionFwSnap
    if not "!ESF_OK!"=="1" exit /b 1
    call :CheckAsciiOnly "!SAFE_DESC!" ASC_OK
    if not "!ASC_OK!"=="1" (
        set "ASC_ANS="
        call :ReadInput ASC_ANS " [WARN] Non-ASCII characters may show as boxes in UEFI BIOS. Continue? [Y/N]: "
        if /i not "!ASC_ANS!"=="Y" exit /b 0
    )
    call :RunBcdLive /set !RN_ID! description "!SAFE_DESC!"
) else (
    call :EnsureSessionBackup
    if not "!ESB_OK!"=="1" exit /b 1
    call :RunBcd /set !RN_ID! description "!SAFE_DESC!"
)
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] Renamed to "!SAFE_DESC!".
    call :LoadBcdData
) else (
    echo [ERROR] Rename failed:
    type "!CMD_OUT!"
)
pause
exit /b 0

:ApplyCustomSequenceOrder
set "ACS_KIND=%~1"
set "ACS_MAX=%~2"
set "ACS_VNAME=%~3"
set "ACS_STR=!%~3!"

if not defined ACS_STR exit /b 1

set "ACS_CHK=!ACS_STR: =!"
if not defined ACS_CHK (
    echo [ERROR] Order sequence cannot be empty.
    pause
    exit /b 1
)
call :IsAllDigits "!ACS_CHK!" ACS_DIG
if not "!ACS_DIG!"=="1" (
    echo [ERROR] Order sequence must contain only space-separated numbers (1-!ACS_MAX!).
    pause
    exit /b 1
)

for /l %%I in (1,1,!ACS_MAX!) do set "SEEN_%%I=0"
set "TOK_CNT=0"
set "NEW_ORD_IDS="

for %%T in (!ACS_STR!) do (
    call :ValidateIndex "%%T" !ACS_MAX! V_T
    if not defined V_T (
        echo [ERROR] Invalid item number "%%T" (must be 1-!ACS_MAX!).
        pause
        exit /b 1
    )
    for %%K in (!V_T!) do set "ALREADY=!SEEN_%%K!"
    if "!ALREADY!"=="1" (
        echo [ERROR] Duplicate number "!V_T!" in sequence. Every entry must appear once.
        pause
        exit /b 1
    )
    set "SEEN_!V_T!=1"
    set /a TOK_CNT+=1
    if /i "!ACS_KIND!"=="MENU" (
        for %%K in (!V_T!) do set "ADD_ID=!MENU_ID_%%K!"
    ) else (
        for %%K in (!V_T!) do set "ADD_ID=!FW_ID_%%K!"
    )
    set "NEW_ORD_IDS=!NEW_ORD_IDS! !ADD_ID!"
)

if !TOK_CNT! NEQ !ACS_MAX! (
    echo [ERROR] You entered !TOK_CNT! item(s), but the list has !ACS_MAX! item(s).
    echo         Include all numbers 1 through !ACS_MAX! to avoid dropping entries.
    pause
    exit /b 1
)

call :CommitSequenceOrder "!ACS_KIND!" "!NEW_ORD_IDS!"
exit /b 0

:SingleMoveReorder
set "SMR_KIND=%~1"
set "SMR_MAX=%~2"
call :PromptSelectFromList "!SMR_KIND!" !SMR_MAX! M_ID M_NAME
if not defined M_ID exit /b 1
echo   [1] Move to Top (#1)   [2] Move Up   [3] Move Down   [4] Move to Bottom
set "MV_DIR="
call :ReadInput MV_DIR " Select direction [1-4]: "
if not "!MV_DIR!"=="1" if not "!MV_DIR!"=="2" if not "!MV_DIR!"=="3" if not "!MV_DIR!"=="4" exit /b 1

set "CUR_POS="
for /l %%I in (1,1,!SMR_MAX!) do (
    if /i "!SMR_KIND!"=="MENU" (
        set "TMP_ARR_%%I=!MENU_ID_%%I!"
    ) else (
        set "TMP_ARR_%%I=!FW_ID_%%I!"
    )
    if /i "!TMP_ARR_%%I!"=="!M_ID!" set "CUR_POS=%%I"
)
if not defined CUR_POS exit /b 1

if "!MV_DIR!"=="1" (
    if !CUR_POS! EQU 1 (
        echo [INFO] Entry is already at the top (#1).
        pause
        exit /b 0
    )
    set "NEW_ORD_IDS=!M_ID!"
    for /l %%I in (1,1,!SMR_MAX!) do (
        if %%I NEQ !CUR_POS! set "NEW_ORD_IDS=!NEW_ORD_IDS! !TMP_ARR_%%I!"
    )
) else if "!MV_DIR!"=="4" (
    if !CUR_POS! EQU !SMR_MAX! (
        echo [INFO] Entry is already at the bottom.
        pause
        exit /b 0
    )
    set "NEW_ORD_IDS="
    for /l %%I in (1,1,!SMR_MAX!) do (
        if %%I NEQ !CUR_POS! set "NEW_ORD_IDS=!NEW_ORD_IDS! !TMP_ARR_%%I!"
    )
    set "NEW_ORD_IDS=!NEW_ORD_IDS! !M_ID!"
) else if "!MV_DIR!"=="2" (
    if !CUR_POS! EQU 1 (
        echo [INFO] Entry is already at the top (#1).
        pause
        exit /b 0
    )
    set /a PREV_POS=!CUR_POS!-1
    for %%K in (!PREV_POS!) do set "SWP=!TMP_ARR_%%K!"
    set "TMP_ARR_!PREV_POS!=!M_ID!"
    set "TMP_ARR_!CUR_POS!=!SWP!"
    set "NEW_ORD_IDS="
    for /l %%I in (1,1,!SMR_MAX!) do set "NEW_ORD_IDS=!NEW_ORD_IDS! !TMP_ARR_%%I!"
) else if "!MV_DIR!"=="3" (
    if !CUR_POS! EQU !SMR_MAX! (
        echo [INFO] Entry is already at the bottom.
        pause
        exit /b 0
    )
    set /a NEXT_POS=!CUR_POS!+1
    for %%K in (!NEXT_POS!) do set "SWP=!TMP_ARR_%%K!"
    set "TMP_ARR_!NEXT_POS!=!M_ID!"
    set "TMP_ARR_!CUR_POS!=!SWP!"
    set "NEW_ORD_IDS="
    for /l %%I in (1,1,!SMR_MAX!) do set "NEW_ORD_IDS=!NEW_ORD_IDS! !TMP_ARR_%%I!"
)

call :CommitSequenceOrder "!SMR_KIND!" "!NEW_ORD_IDS!"
exit /b 0

:CommitSequenceOrder
set "CSO_KIND=%~1"
set "CSO_RAW_IDS=%~2"

if /i not "!CSO_KIND!"=="MENU" if /i not "!CSO_KIND!"=="FW" (
    echo [ERROR] Internal invalid order kind: !CSO_KIND!
    pause
    exit /b 1
)

set "CSO_SRC=STORE"
if /i "!CSO_KIND!"=="FW" set "CSO_SRC=LIVEFW"

set "CSO_DEDUP_IDS="
set "CSO_DEDUP_CNT=0"
set "CSO_ORP_CNT=0"
set "CSO_CLEAN_IDS="
set "CSO_KEEP_CNT=0"

for %%G in (!CSO_RAW_IDS!) do (
    call :ValidateGuid "%%G" G_VOK
    if "!G_VOK!"=="1" (
        set "IS_G_DUP=0"
        for %%D in (!CSO_DEDUP_IDS!) do (
            if /i "%%D"=="%%G" set "IS_G_DUP=1"
        )
        if "!IS_G_DUP!"=="0" (
            set "CSO_DEDUP_IDS=!CSO_DEDUP_IDS! %%G"
            set /a CSO_DEDUP_CNT+=1
            call :FindEntryById "%%G" C_FEI "!CSO_SRC!"
            if !C_FEI! EQU 0 (
                set /a CSO_ORP_CNT+=1
            ) else (
                set "CSO_CLEAN_IDS=!CSO_CLEAN_IDS! %%G"
                set /a CSO_KEEP_CNT+=1
            )
        )
    )
)

if !CSO_DEDUP_CNT! EQU 0 (
    echo [BLOCKED] Refusing to write an empty displayorder list.
    pause
    exit /b 1
)

set "CSO_IDS=!CSO_DEDUP_IDS!"
if !CSO_ORP_CNT! GTR 0 (
    set "CL_ANS="
    call :ReadInput CL_ANS " [WARN] Order contains !CSO_ORP_CNT! orphaned GUID(s). Skip them before saving? [Y/N]: "
    if /i "!CL_ANS!"=="Y" (
        if !CSO_KEEP_CNT! EQU 0 (
            echo [WARN] All items in the order list are orphaned. Apply cancelled.
            pause
            exit /b 1
        )
        set "CSO_IDS=!CSO_CLEAN_IDS!"
    )
)

set "FIRST_NEW="
for %%G in (!CSO_IDS!) do (
    if not defined FIRST_NEW set "FIRST_NEW=%%G"
)
if not defined FIRST_NEW (
    echo [BLOCKED] No valid entry IDs to write.
    pause
    exit /b 1
)

if /i "!CSO_KIND!"=="MENU" (
    call :GetScopeTag STORE SC_TAG
    call :AutoBackup TX_MENU_ORD
    if not "!BAK_OK!"=="1" (
        set "CO_ANS="
        call :ReadInput CO_ANS " [WARN] Auto-backup failed before saving boot menu order^^! Continue anyway? [Y/N]: "
        if /i not "!CO_ANS!"=="Y" exit /b 1
    )
    call :RunBcd /displayorder !CSO_IDS!
    if "!LAST_RC!"=="0" (
        set "MADE_CHANGES=1"
        echo [OK] !SC_TAG! Boot Menu order updated.
        call :LoadBcdData
        if defined FIRST_NEW if /i not "!FIRST_NEW!"=="!DEFAULT_ID!" (
            call :FindEntryById "!FIRST_NEW!" F1_EIX STORE
            if !F1_EIX! GTR 0 (
                for %%K in (!F1_EIX!) do (
                    set "F1_OS=!E_ISOS_%%K!"
                    set "F1_NM=!E_DESC_%%K!"
                )
                if "!F1_OS!"=="1" (
                    set "SD_ANS="
                    call :ReadInput SD_ANS " Set new #1 [!F1_NM!] as default boot OS too? [Y/N]: "
                    if /i "!SD_ANS!"=="Y" (
                        call :RunBcd /default !FIRST_NEW!
                        call :LoadBcdData
                    )
                )
            )
        )
    ) else (
        echo [ERROR] Failed to update Boot Menu order:
        type "!CMD_OUT!"
    )
    pause
    exit /b 0
)

set "IS_WIN_1ST=0"
if /i "!FIRST_NEW!"=="!BOOTMGR_ID!" set "IS_WIN_1ST=1"
call :FindEntryById "!FIRST_NEW!" FW1_EIX LIVEFW
if !FW1_EIX! GTR 0 (
    for %%K in (!FW1_EIX!) do (
        set "FW1_WE=!E_ISWINEFI_%%K!"
        set "FW1_NM=!E_DESC_%%K!"
    )
    if "!FW1_WE!"=="1" set "IS_WIN_1ST=1"
) else (
    set "FW1_NM=!FIRST_NEW!"
)
call :GetScopeTag LIVEFW SC_TAG
if "!IS_WIN_1ST!"=="0" (
    set "NW_ANS="
    call :ReadInput NW_ANS " [WARN] !SC_TAG! New UEFI #1 is [!FW1_NM!], not Windows Boot Manager. Apply? [Y/N]: "
    if /i not "!NW_ANS!"=="Y" exit /b 1
)
call :ConfirmBitLockerRisk "Modify motherboard UEFI boot order"
if not "!BL_OK!"=="1" exit /b 1
call :SnapshotFw TX_FW_ORD
if not "!SNAP_OK!"=="1" (
    set "CS_ANS="
    call :ReadInput CS_ANS " [WARN] UEFI NVRAM snapshot failed before saving firmware order!LIT_BANG! Continue anyway? [Y/N]: "
    if /i not "!CS_ANS!"=="Y" exit /b 1
)
call :RunBcdLive /set {fwbootmgr} displayorder !CSO_IDS!
if "!LAST_RC!"=="0" (
    set "MADE_CHANGES=1"
    echo [OK] !SC_TAG! UEFI firmware boot order updated.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to update UEFI order:
    type "!CMD_OUT!"
)
pause
exit /b 0

rem ============================================================================
rem  CJK-IMMUNE FILESYSTEM-ANCHOR DISKPART PARSER & ESP MOUNT / UNMOUNT ENGINE
rem ============================================================================
:ScanDiskpartVolumes
for /l %%I in (1,1,40) do (
    set "DPV_NUM_%%I="
    set "DPV_LTR_%%I="
    set "DPV_LBL_%%I="
    set "DPV_FS_%%I="
    set "DPV_SZ_%%I="
    set "DPV_ESP_%%I="
    set "DPV_ACT_%%I="
)
set "DP_SCAN_OK=0"
set "DPV_COUNT=0"
set "DPV_TRUNC=0"
if not defined DISKPART exit /b 1
(
    echo list volume
) >"!WORKDIR!\dp_vlist.txt"
"!DISKPART!" /s "!WORKDIR!\dp_vlist.txt" >"!WORKDIR!\dp_vout.txt" 2>&1
if errorlevel 1 exit /b 1
set "DP_SCAN_OK=1"
for /f usebackq^ delims^=^ eol^= %%L in ("!WORKDIR!\dp_vout.txt") do (
    set "DP_LN=%%L"
    call :ParseDiskpartVolLine
)
exit /b 0

:ParseDiskpartVolLine
if not defined DP_LN exit /b 0
set "DP_S=!DP_LN:"=!"
set "DP_S=!DP_S:|= !"
set "DP_PAD=!DP_S! "

rem 1. Match ASCII FAT filesystem token anchor (immune to CJK double-width shift)
set "PV_FS="
if /i not "!DP_PAD!"=="!DP_PAD: FAT32 =!" (
    set "PV_FS=FAT32"
) else if /i not "!DP_PAD!"=="!DP_PAD: FAT16 =!" (
    set "PV_FS=FAT16"
) else if /i not "!DP_PAD!"=="!DP_PAD: FAT =!" (
    set "PV_FS=FAT"
)
if not defined PV_FS exit /b 0

rem 2. Split line into LEFT and RIGHT of the matched filesystem token
if /i "!PV_FS!"=="FAT32" set "DP_MK=!DP_PAD: FAT32 =|!"
if /i "!PV_FS!"=="FAT16" set "DP_MK=!DP_PAD: FAT16 =|!"
if /i "!PV_FS!"=="FAT"   set "DP_MK=!DP_PAD: FAT =|!"

set "DP_LEFT="
set "DP_RIGHT="
for /f "tokens=1,2 delims=|" %%P in ("!DP_MK!") do (
    set "DP_LEFT=%%P"
    set "DP_RIGHT=%%Q"
)
if not defined DP_LEFT exit /b 0

rem 3. Reject false hits where label was literally "FAT32" on an NTFS/exFAT/CDFS volume
set "DP_RPAD= !DP_RIGHT! "
for %%X in (NTFS exFAT CDFS UDF RAW ReFS) do (
    if /i not "!DP_RPAD!"=="!DP_RPAD: %%X =!" exit /b 0
)

rem 4. Extract Volume Number (token 2 in EN/TC/SC/JA/DE: "Volume 2" / "DiskVol 2")
set "PV_NUM="
set "PV_MID="
for /f "tokens=1,2*" %%A in ("!DP_LEFT!") do (
    set "PV_NUM=%%B"
    set "PV_MID=%%C"
)
if not defined PV_NUM exit /b 0
call :StripLeadingZeros PV_NUM
call :IsAllDigits "!PV_NUM!" VN_DIG
if not "!VN_DIG!"=="1" exit /b 0

rem 5. Distinguish mounted single-letter Drive vs unlettered Label
set "PV_LTR="
set "PV_LBL="
if defined PV_MID (
    call :TrimSpaces PV_MID PV_MID_T
    set "T1="
    set "T_REST="
    for /f "tokens=1*" %%A in ("!PV_MID_T!") do (
        set "T1=%%A"
        set "T_REST=%%B"
    )
    set "T1_IS_AZ=0"
    if defined T1 if "!T1:~1,1!"=="" (
        for %%A in (A B C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
            if /i "!T1!"=="%%A" set "T1_IS_AZ=1"
        )
    )
    if "!T1_IS_AZ!"=="1" (
        set "IS_MNT_LTR=0"
        if exist "!T1!:\" set "IS_MNT_LTR=1"
        if "!IS_MNT_LTR!"=="0" if defined MOUNTVOL (
            "!MOUNTVOL!" !T1!:\ /L >nul 2>&1
            if not errorlevel 1 set "IS_MNT_LTR=1"
        )
        if "!IS_MNT_LTR!"=="1" (
            set "PV_LTR=!T1!"
            set "PV_LBL=!T_REST!"
        ) else (
            set "PV_LBL=!PV_MID_T!"
        )
    ) else (
        set "PV_LBL=!PV_MID_T!"
    )
)
if /i "!PV_LTR!"=="X" exit /b 0
call :SanitizeDisplayStr PV_LBL 40

rem 6. Extract Size (<number> <B|KB|MB|GB|TB>) from DP_RIGHT
set "PV_SZ="
set "PREV_RT="
set "DR_SAFE=!DP_RIGHT:(= !"
set "DR_SAFE=!DR_SAFE:)= !"
set "DR_SAFE=!DR_SAFE:&= !"
set "DR_SAFE=!DR_SAFE:<= !"
set "DR_SAFE=!DR_SAFE:>= !"
set "DR_SAFE=!DR_SAFE:^= !"
for %%T in (!DR_SAFE!) do (
    if not defined PV_SZ (
        set "IS_UNIT=0"
        for %%U in (B KB MB GB TB) do (
            if /i "%%T"=="%%U" set "IS_UNIT=1"
        )
        if "!IS_UNIT!"=="1" if defined PREV_RT (
            call :IsAllDigits "!PREV_RT!" SZ_DIG
            if "!SZ_DIG!"=="1" set "PV_SZ=!PREV_RT! %%T"
        )
        set "PREV_RT=%%T"
    )
)
if not defined PV_SZ set "PV_SZ=?"

if !DPV_COUNT! GEQ 40 (
    set "DPV_TRUNC=1"
    exit /b 0
)
set /a DPV_COUNT+=1
set "DPV_NUM_!DPV_COUNT!=!PV_NUM!"
set "DPV_LTR_!DPV_COUNT!=!PV_LTR!"
set "DPV_LBL_!DPV_COUNT!=!PV_LBL!"
set "DPV_FS_!DPV_COUNT!=!PV_FS!"
set "DPV_SZ_!DPV_COUNT!=!PV_SZ!"
exit /b 0

:InspectPartitionDetail
set "IPD_VNUM=%~1"
set "%~2=0"
set "%~3=0"
set "%~4="
if not defined DISKPART exit /b 1
(
    echo select volume !IPD_VNUM!
    echo detail partition
    echo detail disk
) >"!WORKDIR!\dp_pdet_in.txt"
"!DISKPART!" /s "!WORKDIR!\dp_pdet_in.txt" >"!WORKDIR!\dp_pdet_out.txt" 2>&1
if errorlevel 1 exit /b 1

set "DSK_MOD="
set "PREV_PD_LN="
for /f usebackq^ delims^=^ eol^= %%L in ("!WORKDIR!\dp_pdet_out.txt") do (
    set "PD_LN=%%L"
    set "PD_SAFE=!PD_LN:"=!"
    if /i not "!PD_SAFE!"=="!PD_SAFE:c12a7328-f81f-11d2-ba4b-00a0c93ec93b=!" set "%~2=1"
    if /i not "!PD_SAFE!"=="!PD_SAFE:Active  : Yes=!" set "%~3=1"
    if not defined DSK_MOD if not "!PD_SAFE!"=="!PD_SAFE::=!" (
        set "PD_AFTER="
        for /f "tokens=1* delims=:" %%A in ("!PD_SAFE!") do set "PD_AFTER=%%B"
        if defined PD_AFTER (
            call :TrimSpaces PD_AFTER PD_AT
            set "IS_DID=0"
            call :ValidateUuidOnly "!PD_AT!" IS_DID
            if "!IS_DID!"=="0" if not "!PD_AT:~7,1!"=="" if "!PD_AT:~8,1!"=="" (
                set "H8=!PD_AT!"
                for %%H in (0 1 2 3 4 5 6 7 8 9 a b c d e f A B C D E F) do set "H8=!H8:%%H=!"
                if not defined H8 set "IS_DID=1"
            )
            if "!IS_DID!"=="1" if defined PREV_PD_LN if "!PREV_PD_LN!"=="!PREV_PD_LN::=!" set "DSK_MOD=!PREV_PD_LN!"
        )
    )
    set "PREV_PD_LN=!PD_SAFE!"
)
if defined DSK_MOD (
    call :TrimSpaces DSK_MOD DSK_MOD
    call :SanitizeDisplayStr DSK_MOD 50
)
if defined DSK_MOD set "%~4=Target Disk: !DSK_MOD!"
exit /b 0

:WaitDriveReady
set "WDR_L=%~1"
if exist "!WDR_L!:\" exit /b 0
if defined PINGEXE (
    for /l %%W in (1,1,3) do (
        if not exist "!WDR_L!:\" "!PINGEXE!" -n 2 127.0.0.1 >nul 2>&1
    )
    exit /b 0
)
set "WDR_LAST=!TIME:~6,2!"
set "WDR_TICKS=0"
:WdrPollLoop
if exist "!WDR_L!:\" exit /b 0
set "WDR_NOW=!TIME:~6,2!"
if not "!WDR_NOW!"=="!WDR_LAST!" (
    set "WDR_LAST=!WDR_NOW!"
    set /a WDR_TICKS+=1
    if !WDR_TICKS! GEQ 3 exit /b 0
)
goto :WdrPollLoop

:TempMountVolume
set "TM_VOL=%~1"
set "%~2="
set "TMP_MNT_OK=0"
if not defined DISKPART (
    echo [ERROR] System diskpart.exe not found.
    exit /b 1
)
for %%L in (V W Y Z U T S R Q P) do (
    if "!TMP_MNT_OK!"=="0" (
        call :IsDriveLetterFree %%L L_FREE
        if "!L_FREE!"=="1" (
            (
                echo select volume !TM_VOL!
                echo assign letter=%%L
            ) >"!WORKDIR!\dp_tmpmnt.txt"
            "!DISKPART!" /s "!WORKDIR!\dp_tmpmnt.txt" >"!CMD_OUT!" 2>&1
            if not errorlevel 1 (
                call :WaitDriveReady %%L
                if exist "%%L:\" (
                    call :GetVolumeIdentity "%%L" IGN_TL TM_VG IGN_TI
                    set "TMP_MNT_ACTIVE=1"
                    set "TMP_MNT_VOL=!TM_VOL!"
                    set "TMP_MNT_LTR=%%L"
                    set "TMP_MNT_VGUID=!TM_VG!"
                    set "%~2=%%L:"
                    set "TMP_MNT_OK=1"
                    call :LogLine "[TempMount] Mounted Volume !TM_VOL! as %%L: (!TM_VG!)"
                ) else (
                    (
                        echo select volume !TM_VOL!
                        echo remove letter=%%L
                    ) >"!WORKDIR!\dp_tmpunm.txt"
                    "!DISKPART!" /s "!WORKDIR!\dp_tmpunm.txt" >nul 2>&1
                )
            )
        )
    )
)
if not "!TMP_MNT_OK!"=="1" (
    echo [ERROR] Failed to assign a temporary drive letter to Volume !TM_VOL!.
    exit /b 1
)
exit /b 0

:TempUnmountVolume
if not "!TMP_MNT_ACTIVE!"=="1" exit /b 0
if defined TMP_MNT_VOL if defined TMP_MNT_LTR (
    set "ID_MATCH=1"
    if defined TMP_MNT_VGUID (
        call :GetVolumeIdentity "!TMP_MNT_LTR!" IGN_L CUR_TVG IGN_I
        if defined CUR_TVG if /i not "!CUR_TVG!"=="!TMP_MNT_VGUID!" set "ID_MATCH=0"
    )
    if "!ID_MATCH!"=="0" (
        echo [WARN] Temp drive !TMP_MNT_LTR!: changed volume identity; skipped unmount.
        call :LogLine "[Warning] TempMount !TMP_MNT_LTR!: VolumeGUID mismatch; unmount aborted."
    ) else (
        (
            echo select volume !TMP_MNT_VOL!
            echo remove letter=!TMP_MNT_LTR!
        ) >"!WORKDIR!\dp_tmpunm.txt"
        "!DISKPART!" /s "!WORKDIR!\dp_tmpunm.txt" >nul 2>&1
        if exist "!TMP_MNT_LTR!:\" (
            echo [WARN] Failed to unmount temporary drive letter !TMP_MNT_LTR!:.
            call :LogLine "[Warning] Failed to unmount TempMount !TMP_MNT_LTR!:"
        ) else (
            call :LogLine "[TempMount] Unmounted Volume !TMP_MNT_VOL! (letter !TMP_MNT_LTR!:)"
        )
    )
)
if "!ID_MATCH!"=="0" exit /b 1
if defined TMP_MNT_LTR if exist "!TMP_MNT_LTR!:\" exit /b 1
set "TMP_MNT_ACTIVE=0"
set "TMP_MNT_VOL="
set "TMP_MNT_LTR="
set "TMP_MNT_VGUID="
exit /b 0

:MountSessionEsp
set "SM_VOL=%~1"
set "%~2="
if not "%~3"=="" set "%~3="
set "SESS_MNT_OK=0"
if not defined DISKPART (
    echo [ERROR] System diskpart.exe not found.
    exit /b 1
)
for %%L in (S T U V W Y Z R Q P) do (
    if "!SESS_MNT_OK!"=="0" (
        call :IsDriveLetterFree %%L L_FREE
        if "!L_FREE!"=="1" (
            (
                echo select volume !SM_VOL!
                echo assign letter=%%L
            ) >"!WORKDIR!\dp_sessmnt.txt"
            "!DISKPART!" /s "!WORKDIR!\dp_sessmnt.txt" >"!CMD_OUT!" 2>&1
            if not errorlevel 1 (
                call :WaitDriveReady %%L
                if exist "%%L:\" (
                    call :GetVolumeIdentity "%%L" IGN_SL SM_VG IGN_SI
                    set "AUTO_MOUNT_LIST=!AUTO_MOUNT_LIST! !SM_VOL!^|%%L^|!SM_VG!"
                    set "%~2=%%L:"
                    if not "%~3"=="" set "%~3=!SM_VG!"
                    set "SESS_MNT_OK=1"
                    call :LogLine "[ESP] Session-mounted Volume !SM_VOL! as %%L: (!SM_VG!)"
                ) else (
                    (
                        echo select volume !SM_VOL!
                        echo remove letter=%%L
                    ) >"!WORKDIR!\dp_sessunm.txt"
                    "!DISKPART!" /s "!WORKDIR!\dp_sessunm.txt" >nul 2>&1
                )
            )
        )
    )
)
if not "!SESS_MNT_OK!"=="1" (
    echo [ERROR] Could not mount Volume !SM_VOL!.
    exit /b 1
)
exit /b 0

:UnmountOneSessionEsp
rem %1=volume number %2=letter (no colon) %3=expected VolumeGUID (may be empty)
set "UO_VOL=%~1"
set "UO_LTR=%~2"
set "UO_VGD=%~3"
if not defined UO_VOL exit /b 1
if not defined UO_LTR exit /b 1
rem Drop only this entry from AUTO_MOUNT_LIST; keep every other session mount
set "UO_KEEP_LIST="
if defined AUTO_MOUNT_LIST (
    for %%P in (!AUTO_MOUNT_LIST!) do (
        set "UO_ENTRY=%%P"
        if /i not "!UO_ENTRY!"=="!UO_VOL!|!UO_LTR!|!UO_VGD!" set "UO_KEEP_LIST=!UO_KEEP_LIST! %%P"
    )
)
set "AUTO_MOUNT_LIST=!UO_KEEP_LIST!"
set "UO_MATCH=1"
if defined UO_VGD (
    call :GetVolumeIdentity "!UO_LTR!" IGN_UO NOW_UOVG IGN_UI2
    if defined NOW_UOVG if /i not "!NOW_UOVG!"=="!UO_VGD!" set "UO_MATCH=0"
)
if "!UO_MATCH!"=="0" (
    echo [WARN] Drive letter !UO_LTR!: no longer matches mounted ESP VolumeGUID; skipped unmount.
    call :LogLine "[Warning] Skipped single unmount of !UO_LTR!: due to VolumeGUID mismatch."
    set "AUTO_MOUNT_LIST=!AUTO_MOUNT_LIST! !UO_VOL!|!UO_LTR!|!UO_VGD!"
    exit /b 1
)
if not defined DISKPART exit /b 1
(
    echo select volume !UO_VOL!
    echo remove letter=!UO_LTR!
) >"!WORKDIR!\dp_unm_one.txt"
"!DISKPART!" /s "!WORKDIR!\dp_unm_one.txt" >nul 2>&1
set "UO_STILL=0"
if exist "!UO_LTR!:\" set "UO_STILL=1"
if defined MOUNTVOL (
    "!MOUNTVOL!" !UO_LTR!:\ /L >nul 2>&1
    if not errorlevel 1 set "UO_STILL=1"
)
if "!UO_STILL!"=="1" (
    echo [WARN] Failed to unmount ESP drive letter !UO_LTR!: (Volume !UO_VOL!).
    call :LogLine "[Warning] Failed to unmount single ESP Volume !UO_VOL! (!UO_LTR!:)"
    set "AUTO_MOUNT_LIST=!AUTO_MOUNT_LIST! !UO_VOL!|!UO_LTR!|!UO_VGD!"
    exit /b 1
)
call :LogLine "[Cleanup] Verified unmount of single session ESP Volume !UO_VOL! (!UO_LTR!:)"
exit /b 0

:SilentUnmountAllEsp
if not defined AUTO_MOUNT_LIST exit /b 0
set "REMAIN_MNT_LIST="
for %%P in (!AUTO_MOUNT_LIST!) do (
    for /f "tokens=1,2,3 delims=|" %%V in ("%%P") do (
        set "U_VOL=%%V"
        set "U_LTR=%%W"
        set "U_VGD=%%X"
        set "U_MATCH=1"
        if defined U_VGD (
            call :GetVolumeIdentity "!U_LTR!" IGN_UL NOW_UVG IGN_UI
            if defined NOW_UVG if /i not "!NOW_UVG!"=="!U_VGD!" set "U_MATCH=0"
        )
        if "!U_MATCH!"=="0" (
            echo [WARN] Drive letter !U_LTR!: no longer matches mounted ESP VolumeGUID; skipped unmount.
            call :LogLine "[Warning] Skipped unmount of !U_LTR!: due to VolumeGUID mismatch."
            set "REMAIN_MNT_LIST=!REMAIN_MNT_LIST! %%P"
        ) else (
            (
                echo select volume !U_VOL!
                echo remove letter=!U_LTR!
            ) >"!WORKDIR!\dp_unm_all.txt"
            "!DISKPART!" /s "!WORKDIR!\dp_unm_all.txt" >nul 2>&1
            set "STILL_MNT=0"
            if exist "!U_LTR!:\" set "STILL_MNT=1"
            if defined MOUNTVOL (
                "!MOUNTVOL!" !U_LTR!:\ /L >nul 2>&1
                if not errorlevel 1 set "STILL_MNT=1"
            )
            if "!STILL_MNT!"=="1" (
                echo [WARN] Failed to unmount ESP drive letter !U_LTR!: (Volume !U_VOL!).
                call :LogLine "[Warning] Failed to unmount ESP Volume !U_VOL! (!U_LTR!:)"
                set "REMAIN_MNT_LIST=!REMAIN_MNT_LIST! %%P"
            ) else (
                call :LogLine "[Cleanup] Verified unmount of session ESP Volume !U_VOL! (!U_LTR!:)"
            )
        )
    )
)
set "AUTO_MOUNT_LIST=!REMAIN_MNT_LIST!"
exit /b 0

:IsDriveLetterFree
set "IDLF_L=%~1"
set "%~2=1"
if exist "!IDLF_L!:\" (
    set "%~2=0"
    exit /b 0
)
if defined MOUNTVOL (
    "!MOUNTVOL!" !IDLF_L!:\ /L >nul 2>&1
    if not errorlevel 1 (
        set "%~2=0"
        exit /b 0
    )
)
exit /b 0

rem ============================================================================
rem  ZERO-FINDSTR ! VALIDATOR, BANG-SAFE EFI SCANNER & INPUT VALIDATORS
rem ============================================================================
:ScanEfiFilesOnDrive
set "SEF_DRV=%~1"
set "EFI_LIST_FILE=!WORKDIR!\efi_items.txt"
set "EFI_MORE_FLAG=!WORKDIR!\efi_more.flg"
set "EFI_SKIP_FLAG=!WORKDIR!\efi_skip.flg"
if exist "!EFI_LIST_FILE!" del /f /q "!EFI_LIST_FILE!" >nul 2>&1
if exist "!EFI_MORE_FLAG!" del /f /q "!EFI_MORE_FLAG!" >nul 2>&1
if exist "!EFI_SKIP_FLAG!" del /f /q "!EFI_SKIP_FLAG!" >nul 2>&1
set "EFI_CNT=0"
set "EFI_MORE=0"
setlocal DisableDelayedExpansion
set "SC_CNT=0"
set "SC_DRV=%SEF_DRV%"
set "SC_OUT=%EFI_LIST_FILE%"
set "SC_MFLG=%EFI_MORE_FLAG%"
set "SC_SFLG=%EFI_SKIP_FLAG%"
if exist "%SC_DRV%\EFI" (
    for /f usebackq^ delims^=^ eol^= %%F in (`dir /a-d /s /b "%SC_DRV%\EFI\*.efi" 2^>nul`) do (
        set "SC_P=%%F"
        call :AppendEfiLine
    )
)
for /f usebackq^ delims^=^ eol^= %%F in (`dir /a-d /b "%SC_DRV%\*.efi" 2^>nul`) do (
    set "SC_P=%SC_DRV%\%%F"
    call :AppendEfiLine
)
endlocal
call :CountScannedEfiFile
if exist "!EFI_SKIP_FLAG!" echo   [NOTE] Some .efi path(s) with special characters were skipped for safety.
exit /b 0

:ScanEfiFilesInDir
set "SEF_DIR=%~1"
set "EFI_LIST_FILE=!WORKDIR!\efi_items.txt"
set "EFI_MORE_FLAG=!WORKDIR!\efi_more.flg"
set "EFI_SKIP_FLAG=!WORKDIR!\efi_skip.flg"
if exist "!EFI_LIST_FILE!" del /f /q "!EFI_LIST_FILE!" >nul 2>&1
if exist "!EFI_MORE_FLAG!" del /f /q "!EFI_MORE_FLAG!" >nul 2>&1
if exist "!EFI_SKIP_FLAG!" del /f /q "!EFI_SKIP_FLAG!" >nul 2>&1
set "EFI_CNT=0"
set "EFI_MORE=0"
setlocal DisableDelayedExpansion
set "SC_CNT=0"
set "SC_DIR=%SEF_DIR%"
set "SC_OUT=%EFI_LIST_FILE%"
set "SC_MFLG=%EFI_MORE_FLAG%"
set "SC_SFLG=%EFI_SKIP_FLAG%"
if exist "%SC_DIR%" (
    for /f usebackq^ delims^=^ eol^= %%F in (`dir /a-d /b "%SC_DIR%\*.efi" 2^>nul`) do (
        set "SC_P=%SC_DIR%\%%F"
        call :AppendEfiLine
    )
)
endlocal
call :CountScannedEfiFile
if exist "!EFI_SKIP_FLAG!" echo   [NOTE] Some .efi path(s) with special characters were skipped for safety.
exit /b 0

:AppendEfiLine
set "SC_BAD=0"
if not "%SC_P%"=="%SC_P:!=%" set "SC_BAD=1"
if not "%SC_P%"=="%SC_P:&=%" set "SC_BAD=1"
if not "%SC_P%"=="%SC_P:^=%" set "SC_BAD=1"
if not "%SC_P%"=="%SC_P:|=%" set "SC_BAD=1"
if "%SC_BAD%"=="1" (
    >"%SC_SFLG%" echo 1
    exit /b 0
)
if %SC_CNT% GEQ 50 (
    >"%SC_MFLG%" echo 1
    exit /b 0
)
set /a SC_CNT+=1
>>"%SC_OUT%" echo(%SC_P:~2%
exit /b 0

:CountScannedEfiFile
set "EFI_CNT=0"
set "EFI_MORE=0"
if not exist "!EFI_LIST_FILE!" exit /b 0
for /f usebackq^ delims^=^ eol^= %%L in ("!EFI_LIST_FILE!") do (
    set /a EFI_CNT+=1
)
if exist "!EFI_MORE_FLAG!" set "EFI_MORE=1"
exit /b 0

:PrintScannedEfiList
if not exist "!EFI_LIST_FILE!" exit /b 0
setlocal DisableDelayedExpansion
set "PE_N=0"
for /f usebackq^ delims^=^ eol^= %%L in ("%EFI_LIST_FILE%") do (
    set /a PE_N+=1
    set "PE_LN=%%L"
    call :PrintOneEfiLine
)
endlocal
exit /b 0

:PrintOneEfiLine
echo   [%PE_N%] %PE_LN%
exit /b 0

:GetScannedEfiLine
set "GSL_TGT=%~1"
set "%~2="
if not exist "!EFI_LIST_FILE!" exit /b 1
set "GSL_N=0"
for /f usebackq^ delims^=^ eol^= %%L in ("!EFI_LIST_FILE!") do (
    set /a GSL_N+=1
    if !GSL_N! EQU !GSL_TGT! (
        set "%~2=%%L"
        exit /b 0
    )
)
exit /b 1

:HasBangInVar
rem %1=source variable NAME, %2=output flag (1=contains ! or error [fail-closed], 0=clean)
set "HBI_VNAME=%~1"
set "%~2=1"
if not defined HBI_VNAME exit /b 1
if not defined %~1 (
    set "%~2=0"
    exit /b 0
)
set "Z_HBI_CHK_=!%~1!"
if exist "!WORKDIR!\bang_chk.txt" del /f /q "!WORKDIR!\bang_chk.txt" >nul 2>&1
if exist "!WORKDIR!\bang_hit.flg" del /f /q "!WORKDIR!\bang_hit.flg" >nul 2>&1
>"!WORKDIR!\bang_chk.txt" set Z_HBI_CHK_ 2>nul
if errorlevel 1 (
    set "Z_HBI_CHK_="
    exit /b 1
)
if not exist "!WORKDIR!\bang_chk.txt" (
    set "Z_HBI_CHK_="
    exit /b 1
)
set "HBI_SZ=0"
for %%Z in ("!WORKDIR!\bang_chk.txt") do set "HBI_SZ=%%~zZ"
if "!HBI_SZ!"=="0" (
    set "Z_HBI_CHK_="
    exit /b 1
)
set "HBI_HIT=0"
setlocal DisableDelayedExpansion
set "HBI_F=%WORKDIR%\bang_chk.txt"
set "HBI_FLG=%WORKDIR%\bang_hit.flg"
for /f "usebackq tokens=2 delims=!" %%B in ("%HBI_F%") do >"%HBI_FLG%" echo 1
endlocal
if exist "!WORKDIR!\bang_hit.flg" set "HBI_HIT=1"

set "Z_HBI_NOQ=!Z_HBI_CHK_:"=!"
if defined Z_HBI_NOQ (
    if "!Z_HBI_NOQ:~-1!"=="!LIT_BANG!" set "HBI_HIT=1"
)
set "Z_HBI_CHK_="
set "Z_HBI_NOQ="
if "!HBI_HIT!"=="1" exit /b 1
set "%~2=0"
exit /b 0

:IsReparsePoint
rem %1=path %2=output flag (1=reparse point/junction/symlink, 0=not or missing)
set "IRP_PATH=%~1"
set "%~2=0"
if not defined IRP_PATH exit /b 0
if "!IRP_PATH:~-1!"=="\" set "IRP_PATH=!IRP_PATH:~0,-1!"
if not defined IRP_PATH exit /b 0
for %%P in ("!IRP_PATH!") do (
    set "IRP_PAR=%%~dpP"
    set "IRP_NAM=%%~nxP"
)
if not defined IRP_PAR exit /b 0
if not defined IRP_NAM exit /b 0
for /f usebackq^ delims^=^ eol^= %%J in (`dir /al /b "!IRP_PAR!" 2^>nul`) do (
    if /i "%%J"=="!IRP_NAM!" set "%~2=1"
)
exit /b 0

:ValidateOutputFilePath
rem %1=source variable NAME, %2=output status var (1=valid, CANCEL=cancelled, 0=invalid)
set "VOF_VNAME=%~1"
set "%~2=0"

call :HasBangInVar !VOF_VNAME! VOF_BANG
if not "!VOF_BANG!"=="0" (
    echo [ERROR] Output path cannot contain exclamation mark ^^! (or validation failed).
    exit /b 1
)

call :StripQuotes !VOF_VNAME!
call :TrimSpaces !VOF_VNAME! VOF_IN
set "%~1=!VOF_IN!"

if not defined VOF_IN (
    echo [ERROR] Output path cannot be empty.
    exit /b 1
)
if /i "!VOF_IN!"=="C" (
    set "%~2=CANCEL"
    exit /b 0
)

if not "!VOF_IN:~220,1!"=="" (
    echo [ERROR] Output path exceeds 220-character safety limit.
    exit /b 1
)

if not "!VOF_IN!"=="!VOF_IN:&=!" (
    echo [ERROR] Output path cannot contain ^&.
    exit /b 1
)
if not "!VOF_IN!"=="!VOF_IN:|=!" (
    echo [ERROR] Output path cannot contain ^|.
    exit /b 1
)
if not "!VOF_IN!"=="!VOF_IN:<=!" (
    echo [ERROR] Output path cannot contain ^<.
    exit /b 1
)
if not "!VOF_IN!"=="!VOF_IN:>=!" (
    echo [ERROR] Output path cannot contain ^>.
    exit /b 1
)
if not "!VOF_IN!"=="!VOF_IN:^=!" (
    echo [ERROR] Output path cannot contain ^^.
    exit /b 1
)
if not "!VOF_IN!"=="!VOF_IN:%%=!" (
    echo [ERROR] Output path cannot contain %%.
    exit /b 1
)
if not "!VOF_IN!"=="!VOF_IN:..=!" (
    echo [ERROR] Parent directory traversal (..) is not allowed.
    exit /b 1
)

if "!VOF_IN:~0,2!"=="\\" (
    echo [ERROR] UNC network paths are not allowed.
    exit /b 1
)
if not "!VOF_IN:~1,2!"==":\" (
    echo [ERROR] Output path must be an absolute drive path (e.g. D:\folder\file.bcd).
    exit /b 1
)
if "!VOF_IN:~3,1!"=="" (
    echo [ERROR] Output path must include a file name, not just a drive root.
    exit /b 1
)

set "VOF_TAIL=!VOF_IN:~2!"
if not "!VOF_TAIL!"=="!VOF_TAIL::=!" (
    echo [ERROR] Alternate Data Streams or extra colons are not allowed.
    exit /b 1
)

set "VOF_I=0"
:VofWildLoop
set "VOF_C=!VOF_IN:~%VOF_I%,1!"
if defined VOF_C (
    if "!VOF_C!"=="*" (
        echo [ERROR] Output path cannot contain wildcard *.
        exit /b 1
    )
    if "!VOF_C!"=="?" (
        echo [ERROR] Output path cannot contain wildcard ?.
        exit /b 1
    )
    set /a VOF_I+=1
    goto :VofWildLoop
)

for %%P in ("!VOF_IN!") do (
    set "VOF_BASE=%%~nP"
    set "VOF_DIR=%%~dpP"
    set "VOF_NORM=%%~fP"
)
for %%R in (CON PRN AUX NUL COM1 COM2 COM3 COM4 COM5 COM6 COM7 COM8 COM9 LPT1 LPT2 LPT3 LPT4 LPT5 LPT6 LPT7 LPT8 LPT9) do (
    if /i "!VOF_BASE!"=="%%R" (
        echo [ERROR] Output filename uses a reserved Windows device name: !VOF_BASE!
        exit /b 1
    )
)

for %%S in ("%~f0") do set "SELF_NORM=%%~fS"
if /i "!VOF_NORM!"=="!SELF_NORM!" (
    echo [BLOCKED] Cannot overwrite the running script file itself^^!
    exit /b 1
)
if defined STORE_PATH (
    for %%S in ("!STORE_PATH!") do set "ST_NORM=%%~fS"
    if /i "!VOF_NORM!"=="!ST_NORM!" (
        echo [BLOCKED] Output path cannot overwrite the currently open BCD store^^!
        exit /b 1
    )
)
if /i "!VOF_NORM:~2!"=="\EFI\Microsoft\Boot\BCD" (
    echo [BLOCKED] Direct overwrite of \EFI\Microsoft\Boot\BCD is blocked; use Restore instead.
    exit /b 1
)
if /i "!VOF_NORM:~2!"=="\Boot\BCD" (
    echo [BLOCKED] Direct overwrite of \Boot\BCD is blocked; use Restore instead.
    exit /b 1
)

if exist "!VOF_IN!\*" (
    echo [ERROR] Output path is an existing directory, not a file.
    exit /b 1
)
if defined VOF_DIR if not exist "!VOF_DIR!" (
    echo [ERROR] Parent directory does not exist: "!VOF_DIR!"
    exit /b 1
)
call :IsReparsePoint "!VOF_IN!" VOF_RP
if "!VOF_RP!"=="1" (
    echo [BLOCKED] Output path is a reparse point / junction / symlink.
    exit /b 1
)
if defined VOF_DIR (
    call :IsReparsePoint "!VOF_DIR!" VOF_DRP
    if "!VOF_DRP!"=="1" (
        echo [BLOCKED] Output parent directory is a reparse point / junction.
        exit /b 1
    )
)
if exist "!VOF_IN!" (
    set "OW_ANS="
    call :ReadInput OW_ANS " File already exists [!VOF_IN!]. Overwrite? [Y/N]: "
    if /i not "!OW_ANS!"=="Y" exit /b 1
)
set "%~2=1"
exit /b 0

:ValidateEfiPath
set "VP_VNAME=%~1"
set "VP_DRV=%~2"
set "%~3="
set "VEFI_OK=0"

call :HasBangInVar !VP_VNAME! VP_BANG
if not "!VP_BANG!"=="0" (
    echo [ERROR] Path contains forbidden exclamation mark ^^! (or validation failed).
    exit /b 1
)

call :StripQuotes !VP_VNAME!
call :TrimSpaces !VP_VNAME! VP_IN
if not defined VP_IN (
    echo [ERROR] .efi path cannot be empty.
    exit /b 1
)
if not "!VP_IN:~220,1!"=="" (
    echo [ERROR] .efi path exceeds 220 characters.
    exit /b 1
)

set "VP_CHK=!VP_IN!"
if not "!VP_CHK!"=="!VP_CHK:&=!" (
    echo [ERROR] Path contains forbidden character ^&.
    exit /b 1
)
if not "!VP_CHK!"=="!VP_CHK:|=!" (
    echo [ERROR] Path contains forbidden pipe character.
    exit /b 1
)
if not "!VP_CHK!"=="!VP_CHK:<=!" (
    echo [ERROR] Path contains forbidden character ^<.
    exit /b 1
)
if not "!VP_CHK!"=="!VP_CHK:>=!" (
    echo [ERROR] Path contains forbidden character ^>.
    exit /b 1
)
if not "!VP_CHK!"=="!VP_CHK:^=!" (
    echo [ERROR] Path contains forbidden caret character.
    exit /b 1
)
if not "!VP_CHK!"=="!VP_CHK:%%=!" (
    echo [ERROR] Path contains forbidden percent character.
    exit /b 1
)
set "VP_I=0"
:VpWildLoop
set "VP_C=!VP_CHK:~%VP_I%,1!"
if defined VP_C (
    if "!VP_C!"=="*" (
        echo [ERROR] Path contains forbidden wildcard character *.
        exit /b 1
    )
    if "!VP_C!"=="?" (
        echo [ERROR] Path contains forbidden wildcard character ?.
        exit /b 1
    )
    set /a VP_I+=1
    goto :VpWildLoop
)
if not "!VP_IN!"=="!VP_IN:..=!" (
    echo [ERROR] Relative parent traversal (..) is not allowed.
    exit /b 1
)

set "VP_IN=!VP_IN:/=\!"
set "VP_IN=!VP_IN:\\=\!"
set "VP_IN=!VP_IN:\\=\!"

if "!VP_IN:~1,1!"==":" (
    if /i "!VP_IN:~0,2!"=="!VP_DRV!" (
        set "VP_IN=!VP_IN:~2!"
    ) else (
        echo [ERROR] Path specifies a different drive letter than !VP_DRV!.
        exit /b 1
    )
)
if not "!VP_IN!"=="!VP_IN::=!" (
    echo [ERROR] Invalid colon in relative .efi path.
    exit /b 1
)
if not "!VP_IN:~0,1!"=="\" set "VP_IN=\!VP_IN!"
if /i not "!VP_IN:~-4!"==".efi" (
    echo [ERROR] File path must end with .efi.
    exit /b 1
)
if exist "!VP_DRV!!VP_IN!\*" (
    echo [ERROR] Target path is a directory, not an .efi file.
    exit /b 1
)
if not exist "!VP_DRV!!VP_IN!" (
    echo [ERROR] File not found: "!VP_DRV!!VP_IN!"
    exit /b 1
)
set "%~3=!VP_IN!"
set "VEFI_OK=1"
exit /b 0

:SuggestEfiName
set "SE_P=%~1"
set "SE_OUT="
if /i not "!SE_P!"=="!SE_P:ventoy=!" set "SE_OUT=Ventoy"
if not defined SE_OUT if /i not "!SE_P!"=="!SE_P:refind=!" set "SE_OUT=rEFInd"
if not defined SE_OUT if /i not "!SE_P!"=="!SE_P:opencore=!" set "SE_OUT=OpenCore"
if not defined SE_OUT if /i not "!SE_P!"=="!SE_P:clover=!" set "SE_OUT=Clover"
if not defined SE_OUT if /i not "!SE_P!"=="!SE_P:shell=!" set "SE_OUT=UEFI Shell"
if not defined SE_OUT if /i not "!SE_P!"=="!SE_P:ubuntu=!" set "SE_OUT=Ubuntu"
if not defined SE_OUT if /i not "!SE_P!"=="!SE_P:debian=!" set "SE_OUT=Debian"
if not defined SE_OUT if /i not "!SE_P!"=="!SE_P:fedora=!" set "SE_OUT=Fedora"
if not defined SE_OUT if /i not "!SE_P!"=="!SE_P:arch=!" set "SE_OUT=Arch Linux"
if not defined SE_OUT if /i not "!SE_P!"=="!SE_P:grub=!" set "SE_OUT=GRUB"
if not defined SE_OUT (
    for %%F in ("!SE_P!") do set "SE_OUT=%%~nF"
)
if not defined SE_OUT set "SE_OUT=Custom UEFI"
set "%~2=!SE_OUT!"
exit /b 0

:ExtractFirstGuidFromFile
set "%~2="
if not exist "%~1" exit /b 1
for /f usebackq^ delims^=^ eol^= %%L in ("%~1") do (
    set "EFG_LN=%%L"
    call :ExtractGuidFromText EFG_LN EFG_GOT
    if defined EFG_GOT (
        set "%~2=!EFG_GOT!"
        exit /b 0
    )
)
exit /b 1

:ExtractGuidFromCmdOut
set "%~1="
for /f usebackq^ delims^=^ eol^= %%L in ("!CMD_OUT!") do (
    set "EGC_LN=%%L"
    call :ExtractUuidOnlyFromText EGC_LN EGC_GOT
    if defined EGC_GOT (
        set "%~1=!EGC_GOT!"
        exit /b 0
    )
)
exit /b 1

:ExtractUuidOnlyFromText
set "EU_REST=!%~1!"
set "%~2="
if not defined EU_REST exit /b 0
set "EU_REST=!EU_REST:"=!"
set "EU_REST=!EU_REST:%%=!"
:EuScanLoop
if not defined EU_REST exit /b 0
if "!EU_REST!"=="!EU_REST:{=!" exit /b 0
if "!EU_REST!"=="!EU_REST:}=!" exit /b 0
set "EU_AFTER=!EU_REST:*{=!"
if "!EU_AFTER!"=="!EU_REST!" exit /b 0
set "EU_CAND="
for /f "tokens=1 delims=}" %%G in ("!EU_AFTER!") do set "EU_CAND={%%G}"
if defined EU_CAND (
    call :ValidateUuidOnly "!EU_CAND!" EU_VOK
    if "!EU_VOK!"=="1" (
        call :ToLower "!EU_CAND!" "%~2"
        exit /b 0
    )
)
set "EU_REST=!EU_AFTER!"
goto :EuScanLoop

:ExtractGuidFromText
set "EGT_REST=!%~1!"
set "%~2="
if not defined EGT_REST exit /b 0
set "EGT_REST=!EGT_REST:"=!"
set "EGT_REST=!EGT_REST:%%=!"
:EgtScanLoop
if not defined EGT_REST exit /b 0
if "!EGT_REST!"=="!EGT_REST:{=!" exit /b 0
if "!EGT_REST!"=="!EGT_REST:}=!" exit /b 0
set "EGT_AFTER=!EGT_REST:*{=!"
if "!EGT_AFTER!"=="!EGT_REST!" exit /b 0
set "EGT_CAND="
for /f "tokens=1 delims=}" %%G in ("!EGT_AFTER!") do set "EGT_CAND={%%G}"
if defined EGT_CAND (
    call :ValidateGuid "!EGT_CAND!" EGT_VOK
    if "!EGT_VOK!"=="1" (
        call :ToLower "!EGT_CAND!" "%~2"
        exit /b 0
    )
)
set "EGT_REST=!EGT_AFTER!"
goto :EgtScanLoop

:ExtractAllGuidsFromText
set "EAG_REST=!%~1!"
set "%~2="
if not defined EAG_REST exit /b 0
set "EAG_REST=!EAG_REST:"=!"
set "EAG_REST=!EAG_REST:%%=!"
:EagLoop
if not defined EAG_REST exit /b 0
if "!EAG_REST!"=="!EAG_REST:{=!" exit /b 0
if "!EAG_REST!"=="!EAG_REST:}=!" exit /b 0
set "EAG_AFTER=!EAG_REST:*{=!"
if "!EAG_AFTER!"=="!EAG_REST!" exit /b 0
set "EAG_CAND="
for /f "tokens=1 delims=}" %%G in ("!EAG_AFTER!") do set "EAG_CAND={%%G}"
if defined EAG_CAND (
    call :ValidateGuid "!EAG_CAND!" EAG_VOK
    if "!EAG_VOK!"=="1" (
        call :ToLower "!EAG_CAND!" EAG_LOW
        set "%~2=!%~2! !EAG_LOW!"
    )
)
set "EAG_REST=!EAG_AFTER!"
goto :EagLoop

:ValidateUuidOnly
set "VU_IN=%~1"
set "%~2=0"
if not defined VU_IN exit /b 1
if not "!VU_IN:~0,1!"=="{" exit /b 1
if not "!VU_IN:~37,1!"=="}" exit /b 1
if not "!VU_IN:~38,1!"=="" exit /b 1
if not "!VU_IN:~9,1!"=="-" exit /b 1
if not "!VU_IN:~14,1!"=="-" exit /b 1
if not "!VU_IN:~19,1!"=="-" exit /b 1
if not "!VU_IN:~24,1!"=="-" exit /b 1
set "HEX=!VU_IN:~1,8!!VU_IN:~10,4!!VU_IN:~15,4!!VU_IN:~20,4!!VU_IN:~25,12!"
for %%H in (0 1 2 3 4 5 6 7 8 9 a b c d e f A B C D E F) do (
    set "HEX=!HEX:%%H=!"
)
if not defined HEX set "%~2=1"
exit /b 0

:ValidateGuid
set "VG_IN=%~1"
set "%~2=0"
if not defined VG_IN exit /b 1
call :ValidateUuidOnly "!VG_IN!" IS_UU
if "!IS_UU!"=="1" (
    set "%~2=1"
    exit /b 0
)
for %%A in ({bootmgr} {fwbootmgr} {current} {default} {memdiag} {globalsettings} {bootloadersettings} {resumeloadersettings} {dbgsettings} {emssettings} {badmemory} {hypervisorsettings} {ramdiskoptions}) do (
    if /i "!VG_IN!"=="%%A" (
        set "%~2=1"
        exit /b 0
    )
)
exit /b 0

:NormalizeAliasGuid
set "NAG_IN=%~1"
set "%~2=!NAG_IN!"
if /i "!NAG_IN!"=="{bootmgr}" set "%~2=!BOOTMGR_ID!"
if /i "!NAG_IN!"=="{fwbootmgr}" set "%~2=!FWBOOTMGR_ID!"
if /i "!NAG_IN!"=="{memdiag}" set "%~2=!MEMDIAG_ID!"
if /i "!NAG_IN!"=="{ramdiskoptions}" set "%~2=!RAMDISKOPT_ID!"
exit /b 0

:SanitizeName
rem %1=source variable NAME, %2=output var (reads source BEFORE modifying output)
set "SN_VNAME=%~1"
set "SAN_OK=0"
call :HasBangInVar !SN_VNAME! SN_BANG
if not "!SN_BANG!"=="0" (
    set "%~2="
    echo [ERROR] Name cannot contain exclamation mark ^^! (or validation failed).
    exit /b 1
)
set "SN_IN=!%~1!"
if not defined SN_IN (
    set "%~2="
    echo [ERROR] Name cannot be empty.
    exit /b 1
)
set "SN_A=!SN_IN:"=X!"
set "SN_B=!SN_IN:"=Y!"
if not "!SN_A!"=="!SN_B!" (
    set "%~2="
    echo [ERROR] Name cannot contain double quotes.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:&=!" (
    set "%~2="
    echo [ERROR] Name cannot contain ^&.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:|=!" (
    set "%~2="
    echo [ERROR] Name cannot contain ^|.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:<=!" (
    set "%~2="
    echo [ERROR] Name cannot contain ^<.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:>=!" (
    set "%~2="
    echo [ERROR] Name cannot contain ^>.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:^=!" (
    set "%~2="
    echo [ERROR] Name cannot contain ^^.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:%%=!" (
    set "%~2="
    echo [ERROR] Name cannot contain %%.
    exit /b 1
)
call :TrimSpaces SN_IN SN_TRIM
if not defined SN_TRIM (
    set "%~2="
    echo [ERROR] Name cannot be empty.
    exit /b 1
)
if "!SN_TRIM:~0,1!"=="/" (
    set "%~2="
    echo [ERROR] Name cannot start with / (bcdedit would parse it as a switch).
    exit /b 1
)
if "!SN_TRIM:~0,1!"=="\" (
    set "%~2="
    echo [ERROR] Name cannot start with a backslash.
    exit /b 1
)
if "!SN_TRIM:~0,1!"=="-" (
    set "%~2="
    echo [ERROR] Name cannot start with a hyphen.
    exit /b 1
)
if not "!SN_TRIM:~120,1!"=="" (
    set "%~2="
    echo [ERROR] Name exceeds 120-character limit.
    exit /b 1
)
set "%~2=!SN_TRIM!"
set "SAN_OK=1"
exit /b 0

:SanitizeDisplayStr
rem %1=var NAME to sanitize in-place (O(1) strip of quotes, %, ESC; caps length at %2)
set "SDS_MAX=%~2"
set "SDS_V=!%~1!"
if not defined SDS_V exit /b 0
set "SDS_V=!SDS_V:"=!"
set "SDS_V=!SDS_V:%%=!"
if defined ESC_CH set "SDS_V=!SDS_V:%ESC_CH%=!"
set "%~1=!SDS_V:~0,%SDS_MAX%!"
exit /b 0

:ValidateLocaleTag
set "VL_VNAME=%~1"
set "%~2="
set "VLOC_OK=0"
call :SanitizeName !VL_VNAME! VL_TMP
if not "!SAN_OK!"=="1" exit /b 1
if not "!VL_TMP:~15,1!"=="" (
    echo [ERROR] Locale tag must be 15 characters or less (e.g. en-US, zh-TW).
    exit /b 1
)
if "!VL_TMP:~0,1!"=="-" (
    echo [ERROR] Locale tag cannot start with a hyphen.
    exit /b 1
)
if "!VL_TMP:~-1!"=="-" (
    echo [ERROR] Locale tag cannot end with a hyphen.
    exit /b 1
)
set "VL_CHK=!VL_TMP!"
for %%C in (a b c d e f g h i j k l m n o p q r s t u v w x y z 0 1 2 3 4 5 6 7 8 9 -) do (
    set "VL_CHK=!VL_CHK:%%C=!"
)
if defined VL_CHK (
    echo [ERROR] Locale tag may contain only letters, digits, and hyphens (e.g. zh-HK).
    exit /b 1
)
set "%~2=!VL_TMP!"
set "VLOC_OK=1"
exit /b 0

:SanitizeSearchKw
rem %1=source variable NAME, %2=output var
set "SK_VNAME=%~1"
set "%~2="
set "SKW_OK=0"
call :SanitizeName !SK_VNAME! SK_TMP
if not "!SAN_OK!"=="1" exit /b 1
set "SK_I=0"
:SkLoop
set "SK_C=!SK_TMP:~%SK_I%,1!"
if defined SK_C (
    if "!SK_C!"=="*" (
        echo [ERROR] Search keyword cannot contain *.
        exit /b 1
    )
    if "!SK_C!"=="=" (
        echo [ERROR] Search keyword cannot contain =.
        exit /b 1
    )
    set /a SK_I+=1
    if !SK_I! LSS 80 goto :SkLoop
)
set "%~2=!SK_TMP!"
set "SKW_OK=1"
exit /b 0

:CheckAsciiOnly
set "CA_STR=%~1"
set "%~2=1"
if not defined CA_STR exit /b 0
set "CA_VALID=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 _-./:+#$@[]{}()',~"
set "CA_P=0"
:CaLoop
set "CH=!CA_STR:~%CA_P%,1!"
if not defined CH exit /b 0
set "FOUND_CH=0"
for /l %%Q in (0,1,81) do (
    if "!CH!"=="!CA_VALID:~%%Q,1!" set "FOUND_CH=1"
)
if "!FOUND_CH!"=="0" (
    set "%~2=0"
    exit /b 0
)
set /a CA_P+=1
if !CA_P! LSS 128 goto :CaLoop
exit /b 0

:ReadInput
rem %1=output variable NAME, %2=prompt string (distinguishes piped EOF from empty Enter via 0ms repeat count)
set "RI_VAR=%~1"
set "%RI_VAR%="
set "EOF_HIT=0"
set "RI_T1=!TIME!"
ver >nul
set /p "%RI_VAR%=%~2"
if errorlevel 1 (
    set "RI_T2=!TIME!"
    if "!RI_T1!"=="!RI_T2!" (
        set /a EOF_FAST_CNT+=1
    ) else (
        set "EOF_FAST_CNT=0"
    )
    if !EOF_FAST_CNT! GEQ 5 (
        set "EOF_HIT=1"
        call :LogLine "[EOF] Standard input reached EOF; terminating cleanly."
    )
) else (
    set "EOF_FAST_CNT=0"
)
exit /b 0

:StripQuotes
set "SQ_VAL=!%~1!"
if defined SQ_VAL set "SQ_VAL=!SQ_VAL:"=!"
set "%~1=!SQ_VAL!"
exit /b 0

:ValidateIndex
set "VI_IN=%~1"
set "VI_MAX=%~2"
set "%~3="
if not defined VI_IN exit /b 1
if "!VI_IN:~0,1!"=="0" exit /b 1
call :IsAllDigits "!VI_IN!" VI_DIG
if not "!VI_DIG!"=="1" exit /b 1
if not "!VI_IN:~4,1!"=="" exit /b 1
if !VI_IN! LSS 1 exit /b 1
if !VI_IN! GTR !VI_MAX! exit /b 1
set "%~3=!VI_IN!"
exit /b 0

:IsAllDigits
set "IAD_IN=%~1"
set "%~2=0"
if not defined IAD_IN exit /b 1
set "IAD_TMP=!IAD_IN!"
for %%D in (0 1 2 3 4 5 6 7 8 9) do set "IAD_TMP=!IAD_TMP:%%D=!"
if not defined IAD_TMP set "%~2=1"
exit /b 0

:StripLeadingZeros
set "SLZ_V=!%~1!"
if not defined SLZ_V exit /b 0
:SlzLoop
if "!SLZ_V:~0,1!"=="0" if not "!SLZ_V:~1,1!"=="" (
    set "SLZ_V=!SLZ_V:~1!"
    goto :SlzLoop
)
set "%~1=!SLZ_V!"
exit /b 0

:TrimSpaces
set "TS_V=!%~1!"
set "%~2="
if not defined TS_V exit /b 0
:TrimL
if "!TS_V:~0,1!"==" " (
    set "TS_V=!TS_V:~1!"
    if defined TS_V goto :TrimL
)
if not defined TS_V exit /b 0
:TrimR
if "!TS_V:~-1!"==" " (
    set "TS_V=!TS_V:~0,-1!"
    if defined TS_V goto :TrimR
)
set "%~2=!TS_V!"
exit /b 0

:CheckSubstringInsensitive
set "CSI_H=!%~1!"
set "CSI_K=!%~2!"
set "%~3=0"
if not defined CSI_H exit /b 0
if not defined CSI_K (
    set "%~3=1"
    exit /b 0
)
for /f delims^=^ eol^= %%K in ("!CSI_K!") do (
    if /i not "!CSI_H!"=="!CSI_H:%%K=!" set "%~3=1"
)
exit /b 0

:ToLower
set "TL_V=%~1"
if defined TL_V (
    for %%C in (a b c d e f g h i j k l m n o p q r s t u v w x y z) do (
        set "TL_V=!TL_V:%%C=%%C!"
    )
)
set "%~2=!TL_V!"
exit /b 0

:PadRight
set "PR_STR=%~1                                        "
set "PR_LEN=%~2"
set "%~3=!PR_STR:~0,%PR_LEN%!"
exit /b 0

:IsProtectedGuid
set "IPG_ID=%~1"
set "%~2=0"
call :NormalizeAliasGuid "!IPG_ID!" IPG_NORM
for %%P in (!PROTECTED_IDS!) do (
    if /i "%%P"=="!IPG_NORM!" (
        set "%~2=1"
        exit /b 0
    )
)
exit /b 0

:IsNonRenameableGuid
set "INR_ID=%~1"
set "%~2=0"
call :NormalizeAliasGuid "!INR_ID!" INR_NORM
for %%N in (!NONRENAME_IDS!) do (
    if /i "%%N"=="!INR_NORM!" (
        set "%~2=1"
        exit /b 0
    )
)
exit /b 0

:IsInList
set "IIL_KIND=%~1"
set "IIL_MAX=%~2"
set "IIL_TGT=%~3"
set "%~4=0"
for /l %%I in (1,1,!IIL_MAX!) do (
    if /i "!IIL_KIND!"=="MENU" (
        if /i "!MENU_ID_%%I!"=="!IIL_TGT!" (
            set "%~4=1"
            exit /b 0
        )
    ) else if /i "!IIL_KIND!"=="FW" (
        if /i "!FW_ID_%%I!"=="!IIL_TGT!" (
            set "%~4=1"
            exit /b 0
        )
    ) else if /i "!IIL_KIND!"=="ORP" (
        if /i "!ORP_ID_%%I!"=="!IIL_TGT!" (
            set "%~4=1"
            exit /b 0
        )
    )
)
exit /b 0

:FindIndexInList
set "FIL_KIND=%~1"
set "FIL_MAX=%~2"
set "FIL_TGT=%~3"
set "%~4=0"
for /l %%I in (1,1,!FIL_MAX!) do (
    if /i "!FIL_KIND!"=="MENU" (
        if /i "!MENU_ID_%%I!"=="!FIL_TGT!" (
            set "%~4=%%I"
            exit /b 0
        )
    ) else if /i "!FIL_KIND!"=="FW" (
        if /i "!FW_ID_%%I!"=="!FIL_TGT!" (
            set "%~4=%%I"
            exit /b 0
        )
    )
)
exit /b 0

:FindEntryById
rem %1=ID, %2=output index var, %3=optional source filter (STORE|LIVEFW|BOTH|ANY)
set "FEI_ID=%~1"
set "FEI_SRC=%~3"
set "%~2=0"
for /l %%I in (1,1,!E_COUNT!) do (
    if /i "!E_ID_%%I!"=="!FEI_ID!" (
        if not defined FEI_SRC (
            set "%~2=%%I"
            exit /b 0
        ) else if /i "!FEI_SRC!"=="ANY" (
            set "%~2=%%I"
            exit /b 0
        ) else if /i "!FEI_SRC!"=="BOTH" (
            set "%~2=%%I"
            exit /b 0
        ) else if /i "!FEI_SRC!"=="STORE" (
            if "!E_IN_STORE_%%I!"=="1" (
                set "%~2=%%I"
                exit /b 0
            )
        ) else if /i "!FEI_SRC!"=="LIVEFW" (
            if "!E_IN_LIVEFW_%%I!"=="1" (
                set "%~2=%%I"
                exit /b 0
            )
        )
    )
)
exit /b 0

:SaveExitSessionLog
if "!MADE_CHANGES!"=="1" if "!BACKUP_IS_RAM!"=="0" if defined BACKUP_DIR if exist "!LOGFILE!" (
    call :GetTimestampStamp TS_EX
    copy /y "!LOGFILE!" "!BACKUP_DIR!\session_!TS_EX!.log" >nul 2>&1
)
exit /b 0

rem ============================================================================
rem  CLEANUP & EXIT (Unloads any temp Hive & verifies VolumeGUID before unmount)
rem ============================================================================
:CleanupAndExit
if "!EOF_HIT!"=="1" (
    echo.
    echo [EOF] Standard input ended before a menu choice was read.
    echo       If you double-clicked this file, please run it from an Administrator
    echo       Command Prompt instead so the menu can read your keyboard input.
    pause
) else if not "!EXIT_CODE!"=="0" (
    echo.
    echo [EXIT] BCD_UEFIz_PE is exiting with code !EXIT_CODE!.
    pause
)
call :UnloadTempHive
call :SaveExitSessionLog
call :TempUnmountVolume
call :SilentUnmountAllEsp
if "!MADE_CHANGES!"=="1" if "!BACKUP_IS_RAM!"=="1" if not "!EOF_HIT!"=="1" (
    echo.
    echo [NOTE] Auto-backups and session log were stored on X: RAMDisk and will be lost on reboot.
)
if exist "!WORKDIR!" rmdir /s /q "!WORKDIR!" >nul 2>&1
endlocal & exit /b %EXIT_CODE%