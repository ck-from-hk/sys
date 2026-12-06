@echo off
rem ============================================================================
rem  BCD / UEFI Boot Menu Editor [WinPE Console Edition 0.11a v2]
rem  Project : www.github.com/ck-from-hk/sys
rem  Target  : WinPE / WinRE / Windows Admin CMD (Zero PowerShell / .NET / WMIC)
rem  Encoding: 100% Pure ASCII (No BOM), Windows Line Endings (CRLF)
rem ============================================================================
setlocal EnableExtensions EnableDelayedExpansion

set "APP_VER=0.11a v2"
set "REPO_URL=www.github.com/ck-from-hk/sys"

rem --- Resolve native system executables (Sysnative priority for 32-bit hosts) ---
call :ResolveSysExe bcdedit.exe BCDEDIT
call :ResolveSysExe diskpart.exe DISKPART
call :ResolveSysExe bcdboot.exe BCDBOOT
call :ResolveSysExe wpeutil.exe WPEUTIL
call :ResolveSysExe shutdown.exe SHUTDOWN
call :ResolveSysExe manage-bde.exe MANAGEBDE
call :ResolveSysExe findstr.exe FINDSTR
call :ResolveSysExe reg.exe REGEXE
call :ResolveSysExe mountvol.exe MOUNTVOL
call :ResolveSysExe more.com MORECOM

if not exist "!BCDEDIT!" (
    echo [FATAL] bcdedit.exe was not found on this system.
    pause
    exit /b 1
)

rem --- Detect architecture default EFI path (for Ventoy auto-detection) ---
set "ARCH_EFI=\EFI\BOOT\BOOTX64.EFI"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "ARCH_EFI=\EFI\BOOT\BOOTAA64.EFI"
if /i "%PROCESSOR_ARCHITEW6432%"=="ARM64" set "ARCH_EFI=\EFI\BOOT\BOOTAA64.EFI"
if /i "%PROCESSOR_ARCHITECTURE%"=="x86" if not defined PROCESSOR_ARCHITEW6432 set "ARCH_EFI=\EFI\BOOT\BOOTIA32.EFI"

rem --- Detect WinPE environment & firmware mode (UEFI vs Legacy BIOS) ---
set "IS_WINPE=0"
"!REGEXE!" query "HKLM\SYSTEM\CurrentControlSet\Control\MiniNT" >nul 2>&1
if not errorlevel 1 set "IS_WINPE=1"

set "IS_UEFI=0"
set "FW_MODE_TXT=Legacy BIOS"
"!REGEXE!" query "HKLM\SYSTEM\CurrentControlSet\Control\PEFirmwareType" /v PEFirmwareType >nul 2>&1
if not errorlevel 1 (
    for /f "usebackq tokens=3" %%A in (`""!REGEXE!" query "HKLM\SYSTEM\CurrentControlSet\Control\PEFirmwareType" /v PEFirmwareType 2^>nul"`) do (
        if /i "%%A"=="0x2" (
            set "IS_UEFI=1"
            set "FW_MODE_TXT=UEFI"
        )
    )
)
if "!IS_UEFI!"=="0" (
    "!BCDEDIT!" /enum {fwbootmgr} >nul 2>&1
    if not errorlevel 1 (
        set "IS_UEFI=1"
        set "FW_MODE_TXT=UEFI"
    )
)

rem --- Require Administrator privileges if running on full Windows ---
if "!IS_WINPE!"=="0" (
    fltmc >nul 2>&1
    if errorlevel 1 (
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
                > "!CAND_WD!\.probe" echo ok 2>nul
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
set "IS_OFFLINE=0"
set "NVRAM_ONLY=0"
set "STORE_PATH="
set "BITLOCKER_ON=0"
set "BL_DETAIL=Not Detected"
set "DPV_COUNT=0"
set "E_COUNT=0"
set "MENU_COUNT=0"
set "FW_COUNT=0"
set "ORP_COUNT=0"
set "WARN_COUNT=0"
set "BOOTMGR_DEV="
set "LIVE_BOOTMGR_DEV="

rem --- Core 11 protected BCD GUIDs (cannot be deleted) ---
set "BOOTMGR_ID={9dea862c-5cdd-4e70-acc1-f32b344d4795}"
set "FWBOOTMGR_ID={a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba}"
set "RAMDISKOPT_ID={ae5534e0-a924-466c-b836-758539a3ee3a}"
set "PROTECTED_IDS={9dea862c-5cdd-4e70-acc1-f32b344d4795} {a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba} {7ea2e1ac-2e61-4728-aaa3-896d9d0a9f0e} {6efb52bf-1766-41db-a6b3-0ee5eff72bd7} {1afa9c49-16ab-4a5c-901b-212802da9460} {4636856e-540f-4170-a130-a84776f4c654} {0ce4991b-e6b3-4b16-b23c-5e0d9250e5d9} {5189b25c-5558-4bf2-bca4-289b11bd29e2} {7ff607e0-4395-11db-b0de-0800200c9a66} {b2721d73-1db4-4c62-bf78-c548a880142d} {ae5534e0-a924-466c-b836-758539a3ee3a}"
set "NONRENAME_IDS={7ea2e1ac-2e61-4728-aaa3-896d9d0a9f0e} {6efb52bf-1766-41db-a6b3-0ee5eff72bd7} {1afa9c49-16ab-4a5c-901b-212802da9460} {4636856e-540f-4170-a130-a84776f4c654} {0ce4991b-e6b3-4b16-b23c-5e0d9250e5d9} {5189b25c-5558-4bf2-bca4-289b11bd29e2} {7ff607e0-4395-11db-b0de-0800200c9a66} {ae5534e0-a924-466c-b836-758539a3ee3a}"

call :LogLine "=== BCD / UEFI Boot Menu Editor [WinPE Console !APP_VER!] ==="
call :LogLine "[Env] WinPE=!IS_WINPE! / Firmware=!FW_MODE_TXT! / ArchEfi=!ARCH_EFI!"

rem --- Initialize persistent backup directory with real write probe ---
call :InitBackupDir

rem --- Check BitLocker protection / lock status (Pure ASCII) ---
call :CheckBitLocker

rem --- Startup target selection (WinPE avoids editing X: RAMDisk by default) ---
if "!IS_WINPE!"=="1" (
    call :StartupTargetWizard
    if "!WIZ_EXIT!"=="1" goto :CleanupAndExit
) else (
    set "IS_OFFLINE=0"
    set "NVRAM_ONLY=0"
    set "STORE_PATH="
)

call :LoadBcdData
goto :MainMenu

rem ============================================================================
rem  INITIALIZATION HELPERS
rem ============================================================================
:ResolveSysExe
set "RSE_EXE=%~1"
set "RSE_OUT=%~2"
set "%RSE_OUT%=!RSE_EXE!"
if exist "%SystemRoot%\Sysnative\!RSE_EXE!" (
    set "%RSE_OUT%=%SystemRoot%\Sysnative\!RSE_EXE!"
    exit /b 0
)
if exist "%SystemRoot%\System32\!RSE_EXE!" (
    set "%RSE_OUT%=%SystemRoot%\System32\!RSE_EXE!"
    exit /b 0
)
exit /b 0

:InitBackupDir
set "BACKUP_DIR="
set "BACKUP_IS_RAM=0"

rem 1. Prefer script directory if not on X: (WinPE RAMDisk) and writable
set "SCR_DIR=%~dp0"
if "!SCR_DIR:~-1!"=="\" set "SCR_DIR=!SCR_DIR:~0,-1!"
set "SCR_DRV=!SCR_DIR:~0,2!"
if /i not "!SCR_DRV!"=="X:" (
    call :TrySetBackupDir "!SCR_DIR!\BCD_PE_Backup"
)

rem 2. If offline STORE_PATH is on a non-X writable drive, prefer that disk
if not defined BACKUP_DIR if defined STORE_PATH (
    set "ST_DRV=!STORE_PATH:~0,2!"
    if /i not "!ST_DRV!"=="X:" if "!ST_DRV:~1,1!"==":" (
        call :TrySetBackupDir "!ST_DRV!\BCD_PE_Backup"
    )
)

rem 3. If not WinPE, try %ProgramData%\BCD_UEFI_Editor\AutoBackup
if not defined BACKUP_DIR if "!IS_WINPE!"=="0" if defined ProgramData (
    call :TrySetBackupDir "%ProgramData%\BCD_UEFI_Editor\AutoBackup"
)

rem 4. Scan mounted drives D..Z, C (excluding X:) for a writable disk
if not defined BACKUP_DIR (
    for %%D in (D E F G H I J K L M N O P Q R S T U V W Y Z C) do (
        if not defined BACKUP_DIR if exist "%%D:\" (
            call :TrySetBackupDir "%%D:\BCD_PE_Backup"
        )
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

:ReprobeBackupDirIfRam
if "!BACKUP_IS_RAM!"=="1" call :InitBackupDir
exit /b 0

:TrySetBackupDir
set "TSB_CAND=%~1"
if not exist "!TSB_CAND!" mkdir "!TSB_CAND!" >nul 2>&1
if not exist "!TSB_CAND!" exit /b 1
set "TSB_PRB=!TSB_CAND!\.write_probe_!RANDOM!"
> "!TSB_PRB!" echo probe 2>nul
if exist "!TSB_PRB!" (
    del /f /q "!TSB_PRB!" >nul 2>&1
    set "BACKUP_DIR=!TSB_CAND!"
    exit /b 0
)
exit /b 1

:CheckBitLocker
set "BITLOCKER_ON=0"
set "BL_DETAIL=Not Detected"
if not exist "!MANAGEBDE!" (
    set "BL_DETAIL=Unknown (manage-bde N/A)"
    exit /b 0
)
"!MANAGEBDE!" -status >"!WORKDIR!\bde_out.txt" 2>&1
if errorlevel 1 (
    set "BL_DETAIL=Unknown"
    exit /b 0
)
set "BL_HIT=0"
"!FINDSTR!" /i /c:"Protection On" /c:"Locked" /c:"XTS-AES" /c:"AES 128" /c:"AES 256" /c:"Hardware Encryption" "!WORKDIR!\bde_out.txt" >nul 2>&1
if not errorlevel 1 set "BL_HIT=1"
if "!BL_HIT!"=="1" (
    set "BITLOCKER_ON=1"
    set "BL_DETAIL=ACTIVE / LOCKED"
    call :LogLine "[Warning] BitLocker protection, encryption, or locked volume detected."
    exit /b 0
)
"!FINDSTR!" /i /c:"Protection Off" /c:"0.0%%" /c:"No volumes" "!WORKDIR!\bde_out.txt" >nul 2>&1
if errorlevel 1 (
    set "BL_DETAIL=Unknown (Check Manually)"
    call :LogLine "[Info] manage-bde output unrecognized (localized?); verify BitLocker manually."
)
exit /b 0

rem ============================================================================
rem  WINPE STARTUP TARGET DISCOVERY WIZARD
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
echo  [^^!] WinPE booted from RAMDisk (X:). Select your hard disk BCD below so you
echo      do NOT accidentally edit the temporary WinPE boot menu on X:.
echo --------------------------------------------------------------------------------
echo  Scanning mounted drives (excluding X:) for BCD stores...

for /l %%I in (1,1,52) do set "BCD_CAND_%%I="
set "CAND_CNT=0"
for %%D in (A B C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
    if exist "%%D:\EFI\Microsoft\Boot\BCD" (
        set /a CAND_CNT+=1
        set "BCD_CAND_!CAND_CNT!=%%D:\EFI\Microsoft\Boot\BCD"
    )
    if exist "%%D:\Boot\BCD" (
        set /a CAND_CNT+=1
        set "BCD_CAND_!CAND_CNT!=%%D:\Boot\BCD"
    )
)

if !CAND_CNT! EQU 0 (
    echo   ^(No mounted disk BCD found yet. Hidden EFI partitions may lack a drive letter.^)
) else (
    for /l %%I in (1,1,!CAND_CNT!) do (
        echo   [%%I] Open Disk BCD : !BCD_CAND_%%I!
    )
)
echo --------------------------------------------------------------------------------
echo   [M] Auto-Mount Hidden EFI System Partition (ESP) ^& Load BCD
echo   [B] Enter Custom Offline BCD File Path
if "!IS_UEFI!"=="1" echo   [F] Manage Motherboard UEFI NVRAM Only ({fwbootmgr}, No Disk BCD)
echo   [R] Rebuild Boot Files via bcdboot Wizard (if disk BCD is missing/corrupt)
echo   [0] Exit
echo --------------------------------------------------------------------------------
set "W_OPT="
set "W_OPT_F="
if "!IS_UEFI!"=="1" set "W_OPT_F=, F"
if !CAND_CNT! EQU 0 (
    set /p "W_OPT= Select target [M, B!W_OPT_F!, R, 0]: "
) else (
    set /p "W_OPT= Select target [1-!CAND_CNT!, M, B!W_OPT_F!, R, 0]: "
)
call :StripQuotes W_OPT
if "!W_OPT!"=="" goto :StartupWizardLoop
if "!W_OPT!"=="0" (
    set "WIZ_EXIT=1"
    exit /b 0
)
if /i "!W_OPT!"=="M" (
    call :AutoMountEspAndPickBcd
    if "!ESP_PICK_OK!"=="1" (
        call :ReprobeBackupDirIfRam
        exit /b 0
    )
    goto :StartupWizardLoop
)
if /i "!W_OPT!"=="B" (
    call :PromptOpenOfflineBcd
    if "!OFF_PICK_OK!"=="1" (
        call :ReprobeBackupDirIfRam
        exit /b 0
    )
    goto :StartupWizardLoop
)
if /i "!W_OPT!"=="F" if "!IS_UEFI!"=="1" (
    set "IS_OFFLINE=1"
    set "NVRAM_ONLY=1"
    set "STORE_PATH="
    call :LogLine "[Mode] WinPE UEFI NVRAM-only mode selected."
    exit /b 0
)
if /i "!W_OPT!"=="R" (
    call :BcdbootRebuildWizard
    if "!BB_OK!"=="1" if defined STORE_PATH (
        call :ReprobeBackupDirIfRam
        exit /b 0
    )
    goto :StartupWizardLoop
)
call :ValidateIndex "!W_OPT!" !CAND_CNT! W_IDX
if defined W_IDX (
    for %%K in (!W_IDX!) do set "STORE_PATH=!BCD_CAND_%%K!"
    if not defined STORE_PATH (
        echo [ERROR] Invalid selection.
        pause
        goto :StartupWizardLoop
    )
    set "IS_OFFLINE=1"
    set "NVRAM_ONLY=0"
    call :LogLine "[Mode] Selected disk BCD: !STORE_PATH!"
    call :ReprobeBackupDirIfRam
    exit /b 0
)
echo [ERROR] Invalid selection.
pause
goto :StartupWizardLoop

:AutoMountEspAndPickBcd
set "ESP_PICK_OK=0"
call :ScanDiskpartVolumes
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
    echo   [%%I] Volume !DPV_NUM_%%I!  !M_TAG!  Fs=!DPV_FS_%%I!  Label=!L_SHOW!
)
set "ESP_SEL="
set /p "ESP_SEL= Select volume to mount/inspect [1-!DPV_COUNT!] (blank=cancel): "
call :StripQuotes ESP_SEL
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
) else (
    call :MountSessionEsp "!PICK_VNUM!" ESP_DRV
    if not "!SESS_MNT_OK!"=="1" (
        pause
        exit /b 1
    )
)
if exist "!ESP_DRV!\EFI\Microsoft\Boot\BCD" (
    set "STORE_PATH=!ESP_DRV!\EFI\Microsoft\Boot\BCD"
    set "IS_OFFLINE=1"
    set "NVRAM_ONLY=0"
    set "ESP_PICK_OK=1"
    call :LogLine "[ESP] Loaded BCD from !STORE_PATH!"
    call :ReprobeBackupDirIfRam
    exit /b 0
)
if exist "!ESP_DRV!\Boot\BCD" (
    set "STORE_PATH=!ESP_DRV!\Boot\BCD"
    set "IS_OFFLINE=1"
    set "NVRAM_ONLY=0"
    set "ESP_PICK_OK=1"
    call :LogLine "[ESP] Loaded BCD from !STORE_PATH!"
    call :ReprobeBackupDirIfRam
    exit /b 0
)
echo [WARN] Volume !PICK_VNUM! (!ESP_DRV!) was mounted, but no \EFI\Microsoft\Boot\BCD
echo        or \Boot\BCD file exists on it.
pause
exit /b 1

:PromptOpenOfflineBcd
set "OFF_PICK_OK=0"
set "CUSTOM_BCD="
set /p "CUSTOM_BCD= Enter full path to BCD file (e.g. S:\EFI\Microsoft\Boot\BCD): "
call :StripQuotes CUSTOM_BCD
if "!CUSTOM_BCD!"=="" exit /b 1
if not exist "!CUSTOM_BCD!" (
    echo [ERROR] File not found: "!CUSTOM_BCD!"
    pause
    exit /b 1
)
if exist "!CUSTOM_BCD!\*" (
    echo [ERROR] Path is a directory, not a file: "!CUSTOM_BCD!"
    pause
    exit /b 1
)
"!BCDEDIT!" /store "!CUSTOM_BCD!" /enum all /v >nul 2>&1
if errorlevel 1 (
    echo [ERROR] File is not a valid BCD store: "!CUSTOM_BCD!"
    pause
    exit /b 1
)
set "STORE_PATH=!CUSTOM_BCD!"
set "IS_OFFLINE=1"
set "NVRAM_ONLY=0"
set "OFF_PICK_OK=1"
call :LogLine "[Mode] Opened custom offline BCD: !STORE_PATH!"
call :ReprobeBackupDirIfRam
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
echo  Env    : !ENV_TAG! [!FW_MODE_TXT!]   ^|   BitLocker : !BL_DETAIL!
if "!NVRAM_ONLY!"=="1" (
    echo  Store  : UEFI NVRAM ONLY ({fwbootmgr} - No Disk BCD Loaded)
) else if "!IS_OFFLINE!"=="1" (
    echo  Store  : OFFLINE -^> !STORE_PATH!
) else (
    echo  Store  : LIVE SYSTEM BCD
)
set "BAK_TAG="
if "!BACKUP_IS_RAM!"=="1" set "BAK_TAG= [RAMDISK - LOST ON REBOOT^^!]"
echo  Backup : !BACKUP_DIR!!BAK_TAG!
echo  Counts : Menu=!MENU_COUNT! ^| UEFI=!FW_COUNT! ^| Total=!E_COUNT! ^| Orphan=!ORP_COUNT! ^| Warn=!WARN_COUNT!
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
set /p "M_OPT= Select option: "
call :StripQuotes M_OPT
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
if !MENU_COUNT! EQU 0 (
    echo  ^(No entries found in {bootmgr} displayorder.^)
) else (
    for /l %%I in (1,1,!MENU_COUNT!) do (
        set "MID=!MENU_ID_%%I!"
        call :FindEntryById "!MID!" EIX
        set "MTAGS="
        if /i "!MID!"=="!DEFAULT_ID!" set "MTAGS=!MTAGS![DEF] "
        if "!IS_OFFLINE!"=="0" if /i "!MID!"=="!CURRENT_ID!" set "MTAGS=!MTAGS![CUR] "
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
set /p "S_OPT= Select action: "
call :StripQuotes S_OPT
if "!S_OPT!"=="0" goto :MainMenu
if /i "!S_OPT!"=="V" (
    call :PromptSelectFromList MENU !MENU_COUNT! SEL_ID SEL_NAME
    if defined SEL_ID call :ShowRawById "!SEL_ID!"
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
call :IsProtectedGuid "!TID!" IS_PROT
if "!IS_PROT!"=="1" (
    echo [WARN] System reserved containers cannot be set as default.
    pause
    goto :Menu1_BootMenu
)
call :CheckDefaultWarnings "!TID!" "!TNAME!" DEF_OK
if not "!DEF_OK!"=="1" goto :Menu1_BootMenu
call :RunBcd /displayorder !TID! /addfirst
if not "!LAST_RC!"=="0" (
    echo [ERROR] Failed to move entry to top:
    type "!CMD_OUT!"
    pause
    goto :Menu1_BootMenu
)
call :RunBcd /default !TID!
if "!LAST_RC!"=="0" (
    echo [OK] Moved "!TNAME!" to #1 and set as default.
) else (
    echo [WARN] Moved to #1, but failed to set default:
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
set /p "RO_IN= New order or M (blank=cancel): "
call :StripQuotes RO_IN
if "!RO_IN!"=="" goto :Menu1_BootMenu
if /i "!RO_IN!"=="M" (
    call :SingleMoveReorder MENU !MENU_COUNT!
    goto :Menu1_BootMenu
)
call :ApplyCustomSequenceOrder MENU !MENU_COUNT! "!RO_IN!"
goto :Menu1_BootMenu

:M1_SetDefault
call :PromptSelectFromList MENU !MENU_COUNT! TID TNAME
if not defined TID goto :Menu1_BootMenu
call :IsProtectedGuid "!TID!" IS_PROT
if "!IS_PROT!"=="1" (
    echo [WARN] System reserved containers cannot be set as default.
    pause
    goto :Menu1_BootMenu
)
call :CheckDefaultWarnings "!TID!" "!TNAME!" DEF_OK
if not "!DEF_OK!"=="1" goto :Menu1_BootMenu
call :RunBcd /default !TID!
if "!LAST_RC!"=="0" (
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
if defined BOOTSEQ_ID if /i not "!BOOTSEQ_ID!"=="!TID!" (
    set "OV_ANS="
    set /p "OV_ANS= Next-boot is already set to !BOOTSEQ_ID!. Overwrite with [!TNAME!]? [Y/N]: "
    call :StripQuotes OV_ANS
    if /i not "!OV_ANS!"=="Y" goto :Menu1_BootMenu
)
call :RunBcd /bootsequence !TID!
if "!LAST_RC!"=="0" (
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
call :RunBcd /deletevalue {bootmgr} bootsequence
if "!LAST_RC!"=="0" (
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
set "WAS_DEF=0"
if /i "!TID!"=="!DEFAULT_ID!" set "WAS_DEF=1"

call :CheckBootPathRisks "!TID!" HIDEMENU
if !RISK_COUNT! GTR 0 (
    call :ConfirmTripleDanger "Hide from Boot Menu (keep entry)" "!TNAME!" "!TID!" 0
    if not "!TRIPLE_OK!"=="1" goto :Menu1_BootMenu
    call :AutoBackup
    if not "!BAK_OK!"=="1" (
        set "HB_ANS="
        set /p "HB_ANS= [WARN] Auto-backup failed before hiding^^! Continue anyway? [Y/N]: "
        call :StripQuotes HB_ANS
        if /i not "!HB_ANS!"=="Y" goto :Menu1_BootMenu
    )
) else (
    set "HM_ANS="
    set /p "HM_ANS= Hide [!TNAME!] from Boot Menu (entry kept in BCD)? [Y/N]: "
    call :StripQuotes HM_ANS
    if /i not "!HM_ANS!"=="Y" goto :Menu1_BootMenu
)

if /i "!BOOTSEQ_ID!"=="!TID!" call :RunBcd /deletevalue {bootmgr} bootsequence
call :RunBcd /displayorder !TID! /remove
if "!LAST_RC!"=="0" (
    echo [OK] Hidden "!TNAME!" from Boot Menu.
    call :LoadBcdData
    if "!WAS_DEF!"=="1" if !MENU_COUNT! GTR 0 (
        set "NEW_FIRST=!MENU_ID_1!"
        call :FindEntryById "!NEW_FIRST!" NFIX
        if !NFIX! GTR 0 (
            for %%K in (!NFIX!) do set "NF_NAME=!E_DESC_%%K!"
            set "SD_ANS="
            set /p "SD_ANS= Hidden entry was default. Set new #1 [!NF_NAME!] as default? [Y/N]: "
            call :StripQuotes SD_ANS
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
    echo  [INFO] System is booted in Legacy BIOS mode. UEFI NVRAM is unavailable.
    echo --------------------------------------------------------------------------------
    pause
    goto :MainMenu
)
if !FW_COUNT! EQU 0 (
    echo  ^(No entries found in {fwbootmgr} displayorder, or NVRAM is inaccessible.^)
) else (
    for /l %%I in (1,1,!FW_COUNT!) do (
        set "FID=!FW_ID_%%I!"
        call :FindEntryById "!FID!" EIX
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
set /p "S_OPT= Select action: "
call :StripQuotes S_OPT
if "!S_OPT!"=="0" goto :MainMenu
if /i "!S_OPT!"=="V" (
    call :PromptSelectFromList FW !FW_COUNT! SEL_ID SEL_NAME
    if defined SEL_ID call :ShowRawById "!SEL_ID!"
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
set /p "RO_IN= New order or M (blank=cancel): "
call :StripQuotes RO_IN
if "!RO_IN!"=="" goto :Menu2_UefiFw
if /i "!RO_IN!"=="M" (
    call :SingleMoveReorder FW !FW_COUNT!
    goto :Menu2_UefiFw
)
call :ApplyCustomSequenceOrder FW !FW_COUNT! "!RO_IN!"
goto :Menu2_UefiFw

:M2_FwSeq
call :PromptSelectFromList FW !FW_COUNT! TID TNAME
if not defined TID goto :Menu2_UefiFw
if defined FWBOOTSEQ_ID if /i not "!FWBOOTSEQ_ID!"=="!TID!" (
    set "OV_ANS="
    set /p "OV_ANS= UEFI next-boot is already set to !FWBOOTSEQ_ID!. Overwrite with [!TNAME!]? [Y/N]: "
    call :StripQuotes OV_ANS
    if /i not "!OV_ANS!"=="Y" goto :Menu2_UefiFw
)
call :RunBcdLive /set {fwbootmgr} bootsequence !TID!
if "!LAST_RC!"=="0" (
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
call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
if "!LAST_RC!"=="0" (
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

call :CheckBootPathRisks "!TID!" HIDEFW
if !RISK_COUNT! GTR 0 (
    call :ConfirmTripleDanger "Remove (hide) from UEFI boot order" "!TNAME!" "!TID!" 1
    if not "!TRIPLE_OK!"=="1" goto :Menu2_UefiFw
    call :ConfirmBitLockerRisk "Hide [!TNAME!] from UEFI boot order"
    if not "!BL_OK!"=="1" goto :Menu2_UefiFw
) else (
    set "HF_ANS="
    set /p "HF_ANS= Remove [!TNAME!] from UEFI boot order (entry kept)? [Y/N]: "
    call :StripQuotes HF_ANS
    if /i not "!HF_ANS!"=="Y" goto :Menu2_UefiFw
)

call :SnapshotFw
if /i "!FWBOOTSEQ_ID!"=="!TID!" call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
call :RunBcdLive /set {fwbootmgr} displayorder !TID! /remove
if "!LAST_RC!"=="0" (
    echo [OK] Hidden "!TNAME!" from UEFI boot order.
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
set /p "AU_OPT= Select mode: "
call :StripQuotes AU_OPT
if "!AU_OPT!"=="1" goto :M2_AddVentoyAuto
if "!AU_OPT!"=="2" goto :M2_AddCustomEfi
goto :Menu2_UefiFw

:M2_AddVentoyAuto
echo.
echo  Scanning FAT/FAT16/FAT32 volumes for Ventoy (VTOYEFI)...
call :ScanDiskpartVolumes
for /l %%I in (1,1,40) do set "VTY_DPIDX_%%I="
set "VTY_CNT=0"
for /l %%I in (1,1,!DPV_COUNT!) do (
    if /i "!DPV_LBL_%%I!"=="VTOYEFI" (
        set /a VTY_CNT+=1
        set "VTY_DPIDX_!VTY_CNT!=%%I"
        set "VTY_MNT_TAG=[Unlettered - Auto Temp Mount]"
        if defined DPV_LTR_%%I set "VTY_MNT_TAG=[Mounted !DPV_LTR_%%I!:]"
        echo   [!VTY_CNT!] Volume !DPV_NUM_%%I!  !VTY_MNT_TAG!  Label=!DPV_LBL_%%I!  Fs=!DPV_FS_%%I!
    )
)
if !VTY_CNT! EQU 0 (
    echo.
    echo  [INFO] No VTOYEFI partition detected.
    echo         Make sure your Ventoy USB/disk is connected.
    set "FB_ANS="
    set /p "FB_ANS= Browse a custom .efi file manually instead? [Y/N]: "
    call :StripQuotes FB_ANS
    if /i "!FB_ANS!"=="Y" goto :M2_AddCustomEfi
    goto :Menu2_UefiFw
)
if !VTY_CNT! EQU 1 (
    set "V_PICK_DP=!VTY_DPIDX_1!"
    echo  Auto-selected VTOYEFI candidate #1.
) else (
    set "V_SEL="
    set /p "V_SEL= Select VTOYEFI partition [1-!VTY_CNT!] (blank=cancel): "
    call :StripQuotes V_SEL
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
    call :ScanEfiFilesInDir "!TGT_DRV!\EFI\BOOT" 0
    if !EFI_CNT! EQU 0 (
        echo [ERROR] No Ventoy EFI bootloader found on !TGT_DRV!.
        set "ADD_PAUSE=1"
        goto :M2_AddCleanup
    )
    echo.
    echo  Default !ARCH_EFI! not found; available .efi files in \EFI\BOOT:
    call :PrintScannedEfiList
    set "VB_SEL="
    set /p "VB_SEL= Select .efi file [1-!EFI_CNT!] (blank=cancel): "
    call :StripQuotes VB_SEL
    if "!VB_SEL!"=="" goto :M2_AddCleanup
    call :ValidateIndex "!VB_SEL!" !EFI_CNT! VB_IDX
    if not defined VB_IDX (
        echo [ERROR] Invalid selection.
        set "ADD_PAUSE=1"
        goto :M2_AddCleanup
    )
    call :GetScannedEfiLine !VB_IDX! EFI_REL_PATH
)

rem Verify Ventoy signature files
set "VTY_SIG=0"
if exist "!TGT_DRV!\ventoy\" set "VTY_SIG=1"
if exist "!TGT_DRV!\grub\grub.cfg" set "VTY_SIG=1"
if "!VTY_SIG!"=="0" (
    echo [WARN] VTOYEFI volume lacks \ventoy\ or \grub\grub.cfg signature files.
    set "VS_ANS="
    set /p "VS_ANS= Continue using !TGT_DRV!!EFI_REL_PATH! anyway? [Y/N]: "
    call :StripQuotes VS_ANS
    if /i not "!VS_ANS!"=="Y" goto :M2_AddCleanup
)

echo.
echo  Detected Ventoy Bootloader : !TGT_DRV!!EFI_REL_PATH!
set "NEW_UEFI_NAME="
set /p "NEW_UEFI_NAME= Display name in UEFI BIOS (Enter for 'Ventoy', C to cancel): "
if not defined NEW_UEFI_NAME set "NEW_UEFI_NAME=Ventoy"
call :SanitizeName NEW_UEFI_NAME NEW_UEFI_NAME
if not "!SAN_OK!"=="1" (
    set "ADD_PAUSE=1"
    goto :M2_AddCleanup
)
if /i "!NEW_UEFI_NAME!"=="C" goto :M2_AddCleanup
call :CheckAsciiOnly "!NEW_UEFI_NAME!" ASC_OK
if not "!ASC_OK!"=="1" (
    set "ASC_ANS="
    set /p "ASC_ANS= [WARN] Non-ASCII characters may show as boxes in UEFI BIOS. Continue? [Y/N]: "
    call :StripQuotes ASC_ANS
    if /i not "!ASC_ANS!"=="Y" goto :M2_AddCleanup
)
goto :M2_CommitNewUefiEntry

:M2_AddCustomEfi
if "!TMP_MNT_ACTIVE!"=="1" call :TempUnmountVolume
echo.
echo  Scanning UEFI-compatible FAT/FAT16/FAT32 volumes...
call :ScanDiskpartVolumes
if !DPV_COUNT! EQU 0 (
    echo  ^(No FAT/FAT16/FAT32 volumes detected via diskpart.^)
) else (
    for /l %%I in (1,1,!DPV_COUNT!) do (
        set "M_TAG=[Unlettered - Auto Temp Mount]"
        if defined DPV_LTR_%%I set "M_TAG=[Mounted !DPV_LTR_%%I!:]"
        set "L_SHOW=!DPV_LBL_%%I!"
        if "!L_SHOW!"=="" set "L_SHOW=(No Label)"
        echo   [%%I] Volume !DPV_NUM_%%I!  !M_TAG!  Fs=!DPV_FS_%%I!  Label=!L_SHOW!
    )
)
echo --------------------------------------------------------------------------------
echo   [L] Manually enter a mounted drive letter (e.g. S)
echo   [0] Cancel
set "CV_SEL="
if !DPV_COUNT! EQU 0 (
    set /p "CV_SEL= Select L or 0: "
) else (
    set /p "CV_SEL= Select volume [1-!DPV_COUNT!], L, or 0: "
)
call :StripQuotes CV_SEL
if "!CV_SEL!"=="" goto :Menu2_UefiFw
if "!CV_SEL!"=="0" goto :Menu2_UefiFw

set "TGT_DRV="
if /i "!CV_SEL!"=="L" (
    set "ML_IN="
    set /p "ML_IN= Enter mounted drive letter (A-Z, excluding X; blank=cancel): "
    call :StripQuotes ML_IN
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
        set /p "NF_ANS= [WARN] !TGT_DRV! was not listed as FAT/FAT32. Most UEFI firmwares only boot FAT partitions. Continue? [Y/N]: "
        call :StripQuotes NF_ANS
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
    set /p "EF_SEL= Select M or 0: "
) else (
    set /p "EF_SEL= Select .efi file [1-!EFI_CNT!], M, or 0: "
)
call :StripQuotes EF_SEL
if "!EF_SEL!"=="" goto :M2_AddCleanup
if "!EF_SEL!"=="0" goto :M2_AddCleanup

set "EFI_REL_PATH="
if /i "!EF_SEL!"=="M" (
    set "MAN_EFI="
    set /p "MAN_EFI= Enter relative .efi path: "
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
    set /p "WM_ANS= Register it as a manual UEFI entry anyway? [Y/N]: "
    call :StripQuotes WM_ANS
    if /i not "!WM_ANS!"=="Y" goto :M2_AddCleanup
)
if not "!EFI_REL_PATH!"=="!EFI_REL_PATH: =!" (
    echo  [WARN] Path contains spaces; some UEFI firmwares may not boot paths with spaces.
)

call :SuggestEfiName "!EFI_REL_PATH!" SUG_NAME
echo.
echo  Selected Target : !TGT_DRV!!EFI_REL_PATH!
set "NEW_UEFI_NAME="
set /p "NEW_UEFI_NAME= Display name in UEFI BIOS (Enter for '!SUG_NAME!', C to cancel): "
if not defined NEW_UEFI_NAME set "NEW_UEFI_NAME=!SUG_NAME!"
call :SanitizeName NEW_UEFI_NAME NEW_UEFI_NAME
if not "!SAN_OK!"=="1" (
    set "ADD_PAUSE=1"
    goto :M2_AddCleanup
)
if /i "!NEW_UEFI_NAME!"=="C" goto :M2_AddCleanup
call :CheckAsciiOnly "!NEW_UEFI_NAME!" ASC_OK
if not "!ASC_OK!"=="1" (
    set "ASC_ANS="
    set /p "ASC_ANS= [WARN] Non-ASCII characters may show as boxes in UEFI BIOS. Continue? [Y/N]: "
    call :StripQuotes ASC_ANS
    if /i not "!ASC_ANS!"=="Y" goto :M2_AddCleanup
)
goto :M2_CommitNewUefiEntry

:M2_CommitNewUefiEntry
rem --- Duplicate entry detection (LIVEFW only, showing Device info) ---
set "DUP_ID="
set "DUP_NAME="
set "DUP_DEV="
set "DUP_PATH="
set "IS_STD_BOOT=0"
if /i "!EFI_REL_PATH!"=="\EFI\BOOT\BOOTX64.EFI" set "IS_STD_BOOT=1"
if /i "!EFI_REL_PATH!"=="\EFI\BOOT\BOOTAA64.EFI" set "IS_STD_BOOT=1"
if /i "!EFI_REL_PATH!"=="\EFI\BOOT\BOOTIA32.EFI" set "IS_STD_BOOT=1"

for /l %%I in (1,1,!E_COUNT!) do (
    if not defined DUP_ID if "!E_IN_LIVEFW_%%I!"=="1" (
        set "CHK_FW_ENT=0"
        if "!E_ISFW_%%I!"=="1" set "CHK_FW_ENT=1"
        call :IsInList FW !FW_COUNT! "!E_ID_%%I!" IN_F_DUP
        if "!IN_F_DUP!"=="1" set "CHK_FW_ENT=1"
        if "!CHK_FW_ENT!"=="1" (
            if /i "!E_DESC_%%I!"=="!NEW_UEFI_NAME!" (
                set "DUP_ID=!E_ID_%%I!"
                set "DUP_NAME=!E_DESC_%%I!"
                set "DUP_DEV=!E_DEV_%%I!"
                set "DUP_PATH=!E_PATH_%%I!"
            ) else if "!IS_STD_BOOT!"=="0" if /i "!E_PATH_%%I!"=="!EFI_REL_PATH!" (
                set "DUP_ID=!E_ID_%%I!"
                set "DUP_NAME=!E_DESC_%%I!"
                set "DUP_DEV=!E_DEV_%%I!"
                set "DUP_PATH=!E_PATH_%%I!"
            )
        )
    )
)

set "DEL_DUP_ID="
if defined DUP_ID (
    call :IsProtectedGuid "!DUP_ID!" DUP_PROT
    echo.
    echo  [NOTICE] A matching UEFI entry already exists:
    echo    Name   : !DUP_NAME!
    echo    Device : !DUP_DEV!
    echo    Path   : !DUP_PATH!
    echo    ID     : !DUP_ID!
    echo    ^(If this belongs to another disk/OS, choose [3] to keep both.^)
    echo   [1] Keep existing entry ^& schedule for Next UEFI Boot only (bootsequence)
    if "!DUP_PROT!"=="0" echo   [2] Create new entry first, then remove old entry
    echo   [3] Keep old entry and create an additional new entry
    echo   [0] Cancel
    set "DP_OPT="
    set /p "DP_OPT= Select action: "
    call :StripQuotes DP_OPT
    if "!DP_OPT!"=="1" (
        call :RunBcdLive /set {fwbootmgr} bootsequence !DUP_ID!
        if "!LAST_RC!"=="0" (
            set "ADD_DIRTY=1"
            set "ADD_PAUSE=1"
            echo [OK] Scheduled existing "!DUP_NAME!" for next UEFI boot only.
        ) else (
            set "ADD_PAUSE=1"
            echo [ERROR] Failed to set bootsequence:
            type "!CMD_OUT!"
        )
        goto :M2_AddCleanup
    ) else if "!DP_OPT!"=="2" (
        if "!DUP_PROT!"=="1" (
            set "ADD_PAUSE=1"
            echo [BLOCKED] Existing entry is a protected core GUID and cannot be deleted.
            goto :M2_AddCleanup
        )
        set "DEL_DUP_ID=!DUP_ID!"
    ) else if not "!DP_OPT!"=="3" (
        goto :M2_AddCleanup
    )
)

echo.
echo  Select Position in Motherboard UEFI Boot Order:
echo   [1] Add to bottom of UEFI order          [Safest]
echo   [2] Add to bottom + Next UEFI Boot only  [Recommended for Ventoy / Tools]
echo   [3] Add to #1 top of UEFI order          [Boots this first every restart]
echo   [0] Cancel
set "POS_OPT="
set /p "POS_OPT= Select [1-3, 0=cancel] (Enter for 2): "
call :StripQuotes POS_OPT
if "!POS_OPT!"=="" set "POS_OPT=2"
if "!POS_OPT!"=="0" goto :M2_AddCleanup
if not "!POS_OPT!"=="1" if not "!POS_OPT!"=="2" if not "!POS_OPT!"=="3" goto :M2_AddCleanup

if "!POS_OPT!"=="3" (
    set "TOP_ANS="
    set /p "TOP_ANS= [WARN] Putting [!NEW_UEFI_NAME!] at UEFI #1 changes your primary boot target. Continue? [Y/N]: "
    call :StripQuotes TOP_ANS
    if /i not "!TOP_ANS!"=="Y" goto :M2_AddCleanup
)

call :ConfirmBitLockerRisk "Add UEFI NVRAM entry !NEW_UEFI_NAME!"
if not "!BL_OK!"=="1" goto :M2_AddCleanup

call :SnapshotFw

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
    call :RunBcdLive /set {fwbootmgr} displayorder !NEW_GUID! /addfirst
) else (
    call :RunBcdLive /set {fwbootmgr} displayorder !NEW_GUID! /addlast
)
if not "!LAST_RC!"=="0" (
    echo [ERROR] Failed to add !NEW_GUID! to {fwbootmgr} displayorder. Rolling back...
    type "!CMD_OUT!"
    call :RunBcdLive /delete !NEW_GUID! /f
    set "ADD_PAUSE=1"
    goto :M2_AddCleanup
)

set "BSQ_OK=1"
if "!POS_OPT!"=="2" (
    call :RunBcdLive /set {fwbootmgr} bootsequence !NEW_GUID!
    if not "!LAST_RC!"=="0" (
        set "BSQ_OK=0"
        echo [WARN] Entry added to UEFI order, but failed to schedule bootsequence:
        type "!CMD_OUT!"
    )
)

if defined DEL_DUP_ID (
    if not "!POS_OPT!"=="2" if /i "!FWBOOTSEQ_ID!"=="!DEL_DUP_ID!" (
        call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
    )
    call :RunBcdLive /delete !DEL_DUP_ID! /f
)

set "ADD_DIRTY=1"
set "ADD_PAUSE=1"
echo.
echo [OK] Added UEFI entry "!NEW_UEFI_NAME!" (!NEW_GUID!)
echo      Target : !TGT_DRV!!EFI_REL_PATH!
if "!POS_OPT!"=="2" if "!BSQ_OK!"=="1" echo      Mode   : Bottom of UEFI order + Scheduled for Next Boot only
if "!POS_OPT!"=="3" echo      Mode   : #1 Top of UEFI order
echo  NOTE: If this resides on a removable USB drive, some motherboards will hide
echo        the entry when the USB is unplugged. If Secure Boot is enabled, Ventoy
echo        uses the signed shim at \EFI\BOOT\BOOTX64.EFI.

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
if not defined TCU_GUID exit /b 1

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
set /p "RM_SEL= Select entry number to remove [1-!RMFW_CNT!] (blank=cancel): "
call :StripQuotes RM_SEL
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

call :CheckBootPathRisks "!TID!" DELETE
if !RISK_COUNT! GTR 0 (
    call :ConfirmTripleDanger "Remove UEFI NVRAM entry" "!TNAME!" "!TID!" 1
    if not "!TRIPLE_OK!"=="1" goto :Menu2_UefiFw
) else (
    set "RM_ANS="
    set /p "RM_ANS= Remove UEFI NVRAM entry [!TNAME!] (!TID!)? [Y/N]: "
    call :StripQuotes RM_ANS
    if /i not "!RM_ANS!"=="Y" goto :Menu2_UefiFw
)

call :ConfirmBitLockerRisk "Remove UEFI entry !TNAME!"
if not "!BL_OK!"=="1" goto :Menu2_UefiFw

call :SnapshotFw
if /i "!FWBOOTSEQ_ID!"=="!TID!" call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
call :RunBcdLive /delete !TID! /f
if "!LAST_RC!"=="0" (
    echo [OK] Removed UEFI entry "!TNAME!" (!TID!).
    call :LoadBcdData
) else (
    echo [ERROR] Failed to delete NVRAM entry:
    type "!CMD_OUT!"
    call :IsInList FW !FW_COUNT! "!TID!" IN_FW_FALLBACK
    if "!IN_FW_FALLBACK!"=="1" if !FW_COUNT! GTR 1 (
        echo.
        set "HF_ANS="
        set /p "HF_ANS= Motherboard may write-protect this entry. Hide it from UEFI boot order instead? [Y/N]: "
        call :StripQuotes HF_ANS
        if /i "!HF_ANS!"=="Y" (
            call :RunBcdLive /set {fwbootmgr} displayorder !TID! /remove
            if "!LAST_RC!"=="0" (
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
    set "ALL_LINE1_%%I="
    set "ALL_LINE2_%%I="
)
set "ALL_CNT=0"

for /l %%I in (1,1,!E_COUNT!) do (
    set "EID=!E_ID_%%I!"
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

    call :FindIndexInList MENU !MENU_COUNT! "!EID!" M_POS
    call :FindIndexInList FW !FW_COUNT! "!EID!" F_POS

    set "PASS_FLT=1"
    if "!ALL_FLT!"=="2" if /i "!EDIAG!"=="OK" set "PASS_FLT=0"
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
        set "HAY=!EDESC! !ETYPE! !EDEV! !EPTH! !EID! !EDIAG!"
        call :CheckSubstringInsensitive HAY ALL_KW KW_HIT
        if not "!KW_HIT!"=="1" set "PASS_FLT=0"
    )

    if "!PASS_FLT!"=="1" if !ALL_CNT! LSS 200 (
        set /a ALL_CNT+=1
        set "ALL_ID_!ALL_CNT!=!EID!"
        set "ALL_NAME_!ALL_CNT!=!EDESC!"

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
        call :PadRight "!ST_TAG!" 12 PST
        call :PadRight "!EDIAG!" 13 PDIAG
        set "ALL_LINE1_!ALL_CNT!= !PNUM! !PST! !PDIAG! !EDESC!"
        if defined EPTH (
            set "ALL_LINE2_!ALL_CNT!=                               ^> !EDEV! !EPTH!  ^|  !EID!"
        ) else (
            set "ALL_LINE2_!ALL_CNT!=                               ^> !EID!"
        )
    )
)

set "SHOW_ORP=0"
if "!ALL_FLT!"=="1" set "SHOW_ORP=1"
if "!ALL_FLT!"=="2" set "SHOW_ORP=1"
if "!SHOW_ORP!"=="1" if !ORP_COUNT! GTR 0 (
    for /l %%I in (1,1,!ORP_COUNT!) do (
        set "OID=!ORP_ID_%%I!"
        set "PASS_O=1"
        if defined ALL_KW (
            set "HAY=(Orphaned) !OID!"
            call :CheckSubstringInsensitive HAY ALL_KW KW_HIT
            if not "!KW_HIT!"=="1" set "PASS_O=0"
        )
        if "!PASS_O!"=="1" if !ALL_CNT! LSS 200 (
            set /a ALL_CNT+=1
            set "ALL_ID_!ALL_CNT!=!OID!"
            set "ALL_NAME_!ALL_CNT!=(Orphaned Reference)"
            call :PadRight "!ALL_CNT!" 3 PNUM
            call :PadRight "[ORPHAN]" 12 PST
            call :PadRight "MISSING-DEF" 13 PDIAG
            set "ALL_LINE1_!ALL_CNT!= !PNUM! !PST! !PDIAG! (Orphaned Reference - Missing BCD Definition)"
            set "ALL_LINE2_!ALL_CNT!=                               ^> !OID!"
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
echo  [ 3. ALL ENTRIES, SMART DIAGNOSIS, CLONE ^& DELETE ]  Page !ALL_PAGE!/!ALL_MAXP! (!ALL_CNT! total)
echo  Filter: [!FLT_LBL!]   ^|   Search: [!KW_LBL!]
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
set /p "S_OPT= Select action: "
call :StripQuotes S_OPT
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
    set /p "NF_OPT= Category [1-5]: "
    call :StripQuotes NF_OPT
    call :ValidateIndex "!NF_OPT!" 5 NF_IDX
    if defined NF_IDX (
        set "ALL_FLT=!NF_IDX!"
        set "ALL_PAGE=1"
    )
    goto :Menu3_Loop
)
if /i "!S_OPT!"=="S" (
    set "NKW="
    set /p "NKW= Enter search keyword (blank=clear): "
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
    call :PromptSelectFromList ALL !ALL_CNT! SEL_ID SEL_NAME
    if defined SEL_ID call :ShowRawById "!SEL_ID!"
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
call :PromptSelectFromList ALL !ALL_CNT! TID TNAME
if not defined TID goto :Menu3_Loop
call :FindEntryById "!TID!" EIX
if !EIX! EQU 0 (
    echo [WARN] Orphaned entries with no definition cannot be added.
    pause
    goto :Menu3_Loop
)
for %%K in (!EIX!) do (
    set "IN_ST=!E_IN_STORE_%%K!"
    set "E_WINRE=!E_ISWINRE_%%K!"
    set "E_HIB=!E_ISHIB_%%K!"
    set "E_DEVOPT=!E_ISDEVOPT_%%K!"
    set "E_OS=!E_ISOS_%%K!"
)
if "!IS_OFFLINE!"=="1" if not "!IN_ST!"=="1" (
    echo [BLOCKED] This entry belongs to live motherboard NVRAM and does not exist in
    echo           the open offline disk BCD store.
    pause
    goto :Menu3_Loop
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
if not "!E_OS!"=="1" (
    set "AO_ANS="
    set /p "AO_ANS= [!TNAME!] is not a standard Windows OS loader. Add anyway? [Y/N]: "
    call :StripQuotes AO_ANS
    if /i not "!AO_ANS!"=="Y" goto :Menu3_Loop
)
call :RunBcd /displayorder !TID! /addlast
if "!LAST_RC!"=="0" (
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
    echo [INFO] UEFI firmware order is unavailable in Legacy BIOS mode.
    pause
    goto :Menu3_Loop
)
call :PromptSelectFromList ALL !ALL_CNT! TID TNAME
if not defined TID goto :Menu3_Loop
if /i "!TID!"=="!FWBOOTMGR_ID!" (
    echo [WARN] Cannot add {fwbootmgr} to its own order.
    pause
    goto :Menu3_Loop
)
call :FindEntryById "!TID!" EIX
if !EIX! EQU 0 (
    echo [WARN] Orphaned entries with no definition cannot be added.
    pause
    goto :Menu3_Loop
)
for %%K in (!EIX!) do (
    set "IN_LFW=!E_IN_LIVEFW_%%K!"
    set "E_WINRE=!E_ISWINRE_%%K!"
    set "E_HIB=!E_ISHIB_%%K!"
    set "E_DEVOPT=!E_ISDEVOPT_%%K!"
    set "E_OS=!E_ISOS_%%K!"
)
if "!IS_OFFLINE!"=="1" if not "!IN_LFW!"=="1" if /i not "!TID!"=="!BOOTMGR_ID!" (
    echo [BLOCKED] This entry belongs to the offline disk BCD store and cannot be added
    echo           directly to live motherboard UEFI NVRAM.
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
if "!E_OS!"=="1" (
    set "AF_ANS="
    set /p "AF_ANS= [!TNAME!] is an internal BCD OS loader, not a UEFI app. Add anyway? [Y/N]: "
    call :StripQuotes AF_ANS
    if /i not "!AF_ANS!"=="Y" goto :Menu3_Loop
)
call :SnapshotFw
call :RunBcdLive /set {fwbootmgr} displayorder !TID! /addlast
if "!LAST_RC!"=="0" (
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
call :PromptSelectFromList ALL !ALL_CNT! TID TNAME
if not defined TID goto :Menu3_Loop
call :FindEntryById "!TID!" EIX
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
set /p "CP_NAME= Enter display name for test clone (Enter for '!TNAME! (Test)', C to cancel): "
if not defined CP_NAME set "CP_NAME=!TNAME! (Test)"
call :SanitizeName CP_NAME SAFE_CP
if not "!SAN_OK!"=="1" (
    pause
    goto :Menu3_Loop
)
if /i "!SAFE_CP!"=="C" goto :Menu3_Loop
call :RunBcd /copy !TID! /d "!SAFE_CP!"
if "!LAST_RC!"=="0" (
    call :ExtractGuidFromCmdOut NEW_CP_GUID
    if defined NEW_CP_GUID (
        call :RunBcd /displayorder !NEW_CP_GUID! /addlast
    )
    echo [OK] Cloned "!SAFE_CP!" and added to the bottom of Boot Menu.
    call :LoadBcdData
) else (
    echo [ERROR] Clone failed:
    type "!CMD_OUT!"
)
pause
goto :Menu3_Loop

:M3_Rename
call :PromptSelectFromList ALL !ALL_CNT! TID TNAME
if not defined TID goto :Menu3_Loop
call :DoRenameEntry "!TID!" AUTO
goto :Menu3_Loop

:M3_Delete
call :PromptSelectFromList ALL !ALL_CNT! TID TNAME
if not defined TID goto :Menu3_Loop
call :IsProtectedGuid "!TID!" IS_PROT
if "!IS_PROT!"=="1" (
    echo [BLOCKED] "!TNAME!" (!TID!) is a core protected BCD structure and cannot be deleted.
    pause
    goto :Menu3_Loop
)
call :FindEntryById "!TID!" EIX
if !EIX! EQU 0 (
    call :IsInList MENU !MENU_COUNT! "!TID!" IN_M_ORP
    call :IsInList FW !FW_COUNT! "!TID!" IN_F_ORP
    if "!IN_F_ORP!"=="1" if !FW_COUNT! LEQ 1 (
        echo [WARN] At least one entry must remain in UEFI boot order.
        pause
        goto :Menu3_Loop
    )
    set "ORP_ANS="
    set /p "ORP_ANS= !TID! has no BCD definition (orphaned). Remove from displayorder? [Y/N]: "
    call :StripQuotes ORP_ANS
    if /i not "!ORP_ANS!"=="Y" goto :Menu3_Loop
    if "!IN_F_ORP!"=="1" (
        call :ConfirmBitLockerRisk "Remove orphaned UEFI reference !TID!"
        if not "!BL_OK!"=="1" goto :Menu3_Loop
    )
    if "!NVRAM_ONLY!"=="0" call :AutoBackup
    set "ORP_ERR=0"
    if "!IN_M_ORP!"=="1" (
        call :RunBcd /displayorder !TID! /remove
        if not "!LAST_RC!"=="0" (
            set "ORP_ERR=1"
            type "!CMD_OUT!"
        )
    )
    if "!IN_F_ORP!"=="1" (
        call :SnapshotFw
        call :RunBcdLive /set {fwbootmgr} displayorder !TID! /remove
        if not "!LAST_RC!"=="0" (
            set "ORP_ERR=1"
            type "!CMD_OUT!"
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

for %%K in (!EIX!) do (
    set "E_WINRE=!E_ISWINRE_%%K!"
    set "E_HIB=!E_ISHIB_%%K!"
    set "IN_ST=!E_IN_STORE_%%K!"
    set "IN_LFW=!E_IN_LIVEFW_%%K!"
)
if "!E_WINRE!"=="1" (
    set "WR_ANS="
    set /p "WR_ANS= [WARN] [!TNAME!] is a WinRE Recovery entry. Deleting breaks Windows Recovery^^! Continue? [Y/N]: "
    call :StripQuotes WR_ANS
    if /i not "!WR_ANS!"=="Y" goto :Menu3_Loop
) else if "!E_HIB!"=="1" (
    set "HB_ANS="
    set /p "HB_ANS= [WARN] [!TNAME!] is a Hibernate Resume entry. Deleting breaks hibernation resume^^! Continue? [Y/N]: "
    call :StripQuotes HB_ANS
    if /i not "!HB_ANS!"=="Y" goto :Menu3_Loop
)

set "DEL_IS_FW=0"
if "!IN_LFW!"=="1" set "DEL_IS_FW=1"
call :IsInList FW !FW_COUNT! "!TID!" IN_F_DEL
if "!IN_F_DEL!"=="1" set "DEL_IS_FW=1"

set "WAS_DEF_DEL=0"
if /i "!TID!"=="!DEFAULT_ID!" set "WAS_DEF_DEL=1"

call :CheckBootPathRisks "!TID!" DELETE
if !RISK_COUNT! GTR 0 (
    call :ConfirmTripleDanger "Permanently delete entry (/delete /f)" "!TNAME!" "!TID!" !DEL_IS_FW!
    if not "!TRIPLE_OK!"=="1" goto :Menu3_Loop
) else (
    set "DL_ANS="
    set /p "DL_ANS= Permanently delete [!TNAME!] (!TID!)? This cannot be undone. [Y/N]: "
    call :StripQuotes DL_ANS
    if /i not "!DL_ANS!"=="Y" goto :Menu3_Loop
)

if "!DEL_IS_FW!"=="1" (
    call :ConfirmBitLockerRisk "Delete UEFI entry [!TNAME!]"
    if not "!BL_OK!"=="1" goto :Menu3_Loop
)

set "USE_LIVE=0"
if "!IS_OFFLINE!"=="1" (
    if not "!IN_ST!"=="1" if "!IN_LFW!"=="1" set "USE_LIVE=1"
)

if "!USE_LIVE!"=="0" if "!NVRAM_ONLY!"=="0" (
    call :AutoBackup
    if not "!BAK_OK!"=="1" (
        set "DB_ANS="
        set /p "DB_ANS= [WARN] Auto-backup failed before deletion^^! Proceed without backup? [Y/N]: "
        call :StripQuotes DB_ANS
        if /i not "!DB_ANS!"=="Y" goto :Menu3_Loop
    )
)
if "!DEL_IS_FW!"=="1" if "!IS_UEFI!"=="1" call :SnapshotFw

if "!USE_LIVE!"=="1" (
    if /i "!FWBOOTSEQ_ID!"=="!TID!" call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
    call :RunBcdLive /delete !TID! /f
) else (
    if /i "!BOOTSEQ_ID!"=="!TID!" call :RunBcd /deletevalue {bootmgr} bootsequence
    if "!IS_OFFLINE!"=="0" if /i "!FWBOOTSEQ_ID!"=="!TID!" call :RunBcdLive /deletevalue {fwbootmgr} bootsequence
    call :RunBcd /delete !TID! /f
)
if "!LAST_RC!"=="0" (
    echo [OK] Permanently deleted "!TNAME!" (!TID!).
    call :LoadBcdData
    if "!WAS_DEF_DEL!"=="1" if "!NVRAM_ONLY!"=="0" if !MENU_COUNT! GTR 0 (
        set "NEW_FIRST=!MENU_ID_1!"
        call :FindEntryById "!NEW_FIRST!" NFIX
        if !NFIX! GTR 0 (
            for %%K in (!NFIX!) do set "NF_NAME=!E_DESC_%%K!"
            set "SD_ANS="
            set /p "SD_ANS= Deleted entry was default. Set new #1 [!NF_NAME!] as default? [Y/N]: "
            call :StripQuotes SD_ANS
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
for /l %%I in (1,1,50) do set "OS_EIX_%%I="
for /l %%I in (1,1,!E_COUNT!) do (
    if "!E_ISOS_%%I!"=="1" if !OS_CNT! LSS 50 (
        set /a OS_CNT+=1
        set "OS_EIX_!OS_CNT!=%%I"
        set "OTAG="
        if /i "!E_ID_%%I!"=="!DEFAULT_ID!" set "OTAG=!OTAG![DEF] "
        set "POL_V=Standard"
        if /i "!E_POLICY_%%I!"=="Legacy" set "POL_V=Legacy"
        set "SB_V=Off"
        if defined E_SAFEBOOT_%%I set "SB_V=!E_SAFEBOOT_%%I!"
        set "TS_V=Off"
        if /i "!E_TESTSIGN_%%I!"=="Yes" set "TS_V=On"
        if /i "!E_TESTSIGN_%%I!"=="On" set "TS_V=On"
        echo   [!OS_CNT!] !OTAG!!E_DESC_%%I!
        echo       Policy=!POL_V! ^| SafeBoot=!SB_V! ^| TestSign=!TS_V! ^| !E_ID_%%I!
    )
)
if !OS_CNT! EQU 0 echo   ^(No Windows OS Loader entries found.^)
echo --------------------------------------------------------------------------------
echo  Actions:
echo   [1] Set Boot Menu Timeout (sec)     [5] Set OS Menu Style (Standard / Legacy)
echo   [2] Set Infinite Wait (No Timeout)  [6] Set OS Safe Mode (Minimal / Net / Cmd)
echo   [3] Set Boot Menu Locale            [7] Toggle OS Driver Test Signing
echo   [4] Toggle Always Show Boot Menu    [0] Back to Main Menu
echo --------------------------------------------------------------------------------
set "S_OPT="
set /p "S_OPT= Select action: "
call :StripQuotes S_OPT
if "!S_OPT!"=="0" goto :MainMenu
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
set /p "NEW_TO= Enter timeout in seconds (0-999999, recommended >= 3): "
call :StripQuotes NEW_TO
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
    set /p "T0_ANS= [WARN] 0 sec skips the boot menu at startup. Set timeout to 0 anyway? [Y/N]: "
    call :StripQuotes T0_ANS
    if /i not "!T0_ANS!"=="Y" goto :Menu4_AdvParams
)
call :RunBcd /timeout !NEW_TO!
if "!LAST_RC!"=="0" (
    echo [OK] Timeout updated to !NEW_TO! seconds.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to set timeout:
    type "!CMD_OUT!"
)
pause
goto :Menu4_AdvParams

:M4_InfTimeout
call :RunBcd /deletevalue {bootmgr} timeout
if "!LAST_RC!"=="0" (
    echo [OK] Removed timeout (menu will wait indefinitely).
    call :LoadBcdData
) else (
    echo [INFO] Timeout already unset or command returned:
    type "!CMD_OUT!"
)
pause
goto :Menu4_AdvParams

:M4_SetLocale
echo   [1] en-US   [2] zh-TW   [3] zh-HK   [4] zh-CN   [5] Custom   [C] Clear
set "LC_OPT="
set /p "LC_OPT= Select preset [1-5, C] (blank=cancel): "
call :StripQuotes LC_OPT
if "!LC_OPT!"=="" goto :Menu4_AdvParams
if /i "!LC_OPT!"=="C" (
    call :RunBcd /deletevalue {bootmgr} locale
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
    set /p "NEW_LOC= Enter custom locale code (e.g. ja-JP): "
)
if not defined NEW_LOC goto :Menu4_AdvParams
call :SanitizeName NEW_LOC SAFE_LOC
if not "!SAN_OK!"=="1" (
    pause
    goto :Menu4_AdvParams
)
call :RunBcd /set {bootmgr} locale "!SAFE_LOC!"
if "!LAST_RC!"=="0" (
    echo [OK] Boot menu locale set to !SAFE_LOC!.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to set locale:
    type "!CMD_OUT!"
)
pause
goto :Menu4_AdvParams

:M4_ToggleDispMenu
if "!DISP_BOOT_MENU!"=="1" (
    call :RunBcd /deletevalue {bootmgr} displaybootmenu
) else (
    call :RunBcd /set {bootmgr} displaybootmenu yes
)
if "!LAST_RC!"=="0" (
    echo [OK] Updated displaybootmenu setting.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to update displaybootmenu:
    type "!CMD_OUT!"
)
pause
goto :Menu4_AdvParams

:M4_SetPolicy
call :PromptSelectOsEntry OS_IDX
if not defined OS_IDX goto :Menu4_AdvParams
for %%K in (!OS_IDX!) do set "EIX=!OS_EIX_%%K!"
for %%K in (!EIX!) do set "TID=!E_ID_%%K!"
echo   [1] Standard (Windows Blue Graphical Menu)
echo   [2] Legacy   (Classic Black Text Menu, Fastest)
set "P_OPT="
set /p "P_OPT= Select policy [1-2]: "
call :StripQuotes P_OPT
set "P_VAL="
if "!P_OPT!"=="1" set "P_VAL=Standard"
if "!P_OPT!"=="2" set "P_VAL=Legacy"
if not defined P_VAL goto :Menu4_AdvParams
call :RunBcd /set !TID! bootmenupolicy !P_VAL!
if "!LAST_RC!"=="0" (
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
set /p "SB_OPT= Select Safe Mode [1-4]: "
call :StripQuotes SB_OPT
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
        echo [OK] Safe Mode disabled.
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
    call :RunBcd /deletevalue !TID! safebootalternateshell
)
if "!SB_OPT!"=="3" (
    call :RunBcd /set !TID! safeboot Network
    if not "!LAST_RC!"=="0" set "SB_ERR=1"
    call :RunBcd /deletevalue !TID! safebootalternateshell
)
if "!SB_OPT!"=="4" (
    call :RunBcd /set !TID! safeboot Minimal
    if not "!LAST_RC!"=="0" set "SB_ERR=1"
    call :RunBcd /set !TID! safebootalternateshell Yes
    if not "!LAST_RC!"=="0" set "SB_ERR=1"
)
if "!SB_ERR!"=="0" (
    echo [OK] Safe Mode updated (remains active until switched back to Off).
) else (
    echo [ERROR] Failed to update Safe Mode:
    type "!CMD_OUT!"
)
call :LoadBcdData
pause
goto :Menu4_AdvParams

:M4_ToggleTestSign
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
set /p "OS_SEL= Select target Windows OS [1-!OS_CNT!] (blank=cancel): "
call :StripQuotes OS_SEL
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
echo   [0] Back to Main Menu
echo --------------------------------------------------------------------------------
set "S_OPT="
set /p "S_OPT= Select action: "
call :StripQuotes S_OPT
if "!S_OPT!"=="0" goto :MainMenu
if "!S_OPT!"=="1" goto :M5_ManualBackup
if "!S_OPT!"=="2" goto :M5_RestoreCustom
if "!S_OPT!"=="3" goto :M5_RestoreAuto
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
set /p "DST= Enter backup file path (Enter for '!DEF_BAK!', C to cancel): "
if not defined DST set "DST=!DEF_BAK!"
call :ValidateOutputFilePath DST VOF_OK
if not "!VOF_OK!"=="1" (
    pause
    goto :Menu5_BackupRestore
)
if /i "!DST!"=="C" goto :Menu5_BackupRestore

if "!IS_OFFLINE!"=="1" (
    for %%A in ("!STORE_PATH!") do set "NORM_SRC=%%~fA"
    for %%B in ("!DST!") do set "NORM_DST=%%~fB"
    if /i "!NORM_SRC!"=="!NORM_DST!" (
        echo [BLOCKED] Backup destination cannot be the same as the open offline BCD file^^!
        pause
        goto :Menu5_BackupRestore
    )
    copy /y "!STORE_PATH!" "!DST!" >nul 2>&1
    if not errorlevel 1 (
        echo [OK] Offline BCD backed up to: !DST!
        call :LogLine "[ManualBackup] Offline copy !STORE_PATH! -> !DST!"
    ) else (
        echo [ERROR] Failed to copy offline BCD to: !DST!
    )
) else (
    set "TMP_DST=!DST!.tmp_!RANDOM!"
    call :RunBcdLive /export "!TMP_DST!"
    set "EXP_OK=0"
    if "!LAST_RC!"=="0" if exist "!TMP_DST!" set "EXP_OK=1"
    if "!EXP_OK!"=="1" (
        move /y "!TMP_DST!" "!DST!" >nul 2>&1
        echo [OK] Live BCD exported to: !DST!
    ) else (
        if exist "!TMP_DST!" del /f /q "!TMP_DST!" >nul 2>&1
        echo [ERROR] Export failed:
        type "!CMD_OUT!"
    )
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
set /p "SRC_BAK= Enter path to .bcd backup file to restore: "
call :StripQuotes SRC_BAK
if "!SRC_BAK!"=="" goto :Menu5_BackupRestore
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
set /p "AB_SEL= Select auto-backup [1-!AB_CNT!] (blank=cancel): "
call :StripQuotes AB_SEL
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

"!BCDEDIT!" /store "!R_SRC!" /enum all /v >"!WORKDIR!\bak_chk.txt" 2>&1
if errorlevel 1 (
    echo [ERROR] Selected file is NOT a valid BCD store^^! Restore aborted.
    type "!WORKDIR!\bak_chk.txt"
    pause
    exit /b 1
)

set "BAK_HAS_MGR=0"
set "BAK_HAS_OS=0"
set "BAK_HAS_CUR=1"
"!FINDSTR!" /i "{9dea862c-5cdd-4e70-acc1-f32b344d4795}" "!WORKDIR!\bak_chk.txt" >nul 2>&1
if not errorlevel 1 set "BAK_HAS_MGR=1"
"!FINDSTR!" /i "winload" "!WORKDIR!\bak_chk.txt" >nul 2>&1
if not errorlevel 1 set "BAK_HAS_OS=1"
if "!IS_OFFLINE!"=="0" if defined CURRENT_ID (
    set "BAK_HAS_CUR=0"
    "!FINDSTR!" /i "!CURRENT_ID!" "!WORKDIR!\bak_chk.txt" >nul 2>&1
    if not errorlevel 1 set "BAK_HAS_CUR=1"
)

set "RISK_COUNT=0"
if "!BAK_HAS_MGR!"=="0" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=Backup file is missing Windows Boot Manager ({bootmgr}) settings"
)
if "!BAK_HAS_OS!"=="0" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=No Windows OS loader (winload) was found in this backup file"
)
if "!BAK_HAS_CUR!"=="0" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=Backup does not contain currently running OS identifier (!CURRENT_ID!)"
)

if !RISK_COUNT! GTR 0 (
    call :ConfirmTripleDanger "Overwrite BCD with incomplete backup" "!R_SRC!" "!R_TGT_LBL!" 0
    if not "!TRIPLE_OK!"=="1" exit /b 1
) else (
    set "RS_ANS="
    set /p "RS_ANS= Overwrite [!R_TGT_LBL!] with [!R_SRC!]? (Current BCD will be backed up first) [Y/N]: "
    call :StripQuotes RS_ANS
    if /i not "!RS_ANS!"=="Y" exit /b 1
)

call :AutoBackup
if not "!BAK_OK!"=="1" (
    echo [FATAL ABORT] Mandatory auto-backup failed before restore^^!
    echo               Target BCD was NOT modified to prevent unrecoverable boot loss.
    pause
    exit /b 1
)

if "!IS_OFFLINE!"=="1" (
    copy /y "!R_SRC!" "!STORE_PATH!" >nul 2>&1
    if not errorlevel 1 (
        echo [OK] Offline BCD restored from: !R_SRC!
        call :LogLine "[Restore] Offline copy !R_SRC! -> !STORE_PATH!"
        call :LoadBcdData
    ) else (
        echo [ERROR] Failed to overwrite offline BCD: !STORE_PATH!
    )
) else (
    call :RunBcdLive /import "!R_SRC!"
    if "!LAST_RC!"=="0" (
        echo [OK] Live system BCD restored from: !R_SRC!
        call :LoadBcdData
    ) else (
        echo [ERROR] BCD /import failed:
        type "!CMD_OUT!"
    )
)
pause
exit /b 0

:M5_ExportReport
call :GetTimestampStamp TS_R
set "DEF_RPT=!BACKUP_DIR!\bcd_report_!TS_R!.txt"
set "RPT_DST="
set /p "RPT_DST= Enter report output path (Enter for '!DEF_RPT!', C to cancel): "
if not defined RPT_DST set "RPT_DST=!DEF_RPT!"
call :ValidateOutputFilePath RPT_DST VOF_OK
if not "!VOF_OK!"=="1" (
    pause
    goto :Menu5_BackupRestore
)
if /i "!RPT_DST!"=="C" goto :Menu5_BackupRestore
(
    echo ==================================================
    echo BCD / UEFI Diagnostic Report [WinPE Console !APP_VER!]
    echo Project : !REPO_URL!
    echo Env     : WinPE=!IS_WINPE! / Firmware=!FW_MODE_TXT! / BitLocker=!BL_DETAIL!
    echo Offline : !IS_OFFLINE! / Store=!STORE_PATH!
    echo ==================================================
    echo.
) >"!RPT_DST!" 2>nul
if not exist "!RPT_DST!" (
    echo [ERROR] Failed to write report file: !RPT_DST!
    pause
    goto :Menu5_BackupRestore
)
if "!NVRAM_ONLY!"=="0" (
    >>"!RPT_DST!" echo --- [bcdedit /enum all /v] ---
    if "!IS_OFFLINE!"=="1" (
        "!BCDEDIT!" /store "!STORE_PATH!" /enum all /v >>"!RPT_DST!" 2>&1
    ) else (
        "!BCDEDIT!" /enum all /v >>"!RPT_DST!" 2>&1
    )
)
if "!IS_UEFI!"=="1" (
    >>"!RPT_DST!" echo.
    >>"!RPT_DST!" echo --- [bcdedit /enum firmware /v] ---
    "!BCDEDIT!" /enum firmware /v >>"!RPT_DST!" 2>&1
)
echo [OK] Diagnostic report saved to: !RPT_DST!
call :LogLine "[Report] Exported to !RPT_DST!"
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
echo   [3] Unmount Session Auto-Mounted ESP Drive Letters (!AUTO_MOUNT_LIST!)
echo   [4] Open Custom Offline BCD File by Path
echo   [5] Switch to Live System BCD
echo   [6] bcdboot Boot Rebuild Wizard (Rebuild UEFI / BIOS Boot Files)
echo   [7] View DiskPart Volume Map
echo   [0] Back to Main Menu
echo --------------------------------------------------------------------------------
set "S_OPT="
set /p "S_OPT= Select action: "
call :StripQuotes S_OPT
if "!S_OPT!"=="0" goto :MainMenu
if "!S_OPT!"=="1" (
    call :StartupTargetWizard
    if "!WIZ_EXIT!"=="1" goto :CleanupAndExit
    call :LoadBcdData
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="2" (
    call :AutoMountEspAndPickBcd
    if "!ESP_PICK_OK!"=="1" call :LoadBcdData
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="3" (
    call :SilentUnmountAllEsp
    echo [OK] Unmounted all session-mounted ESP drive letters.
    if not exist "!BACKUP_DIR!\*" call :InitBackupDir
    if "!IS_OFFLINE!"=="1" if defined STORE_PATH if not exist "!STORE_PATH!" (
        echo [INFO] Previously open offline BCD [!STORE_PATH!] was on an unmounted ESP.
        set "STORE_PATH="
        set "NVRAM_ONLY=1"
        call :LoadBcdData
    )
    pause
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="4" (
    call :PromptOpenOfflineBcd
    if "!OFF_PICK_OK!"=="1" call :LoadBcdData
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="5" (
    if "!IS_WINPE!"=="1" (
        set "LV_ANS="
        set /p "LV_ANS= [WARN] In WinPE, Live BCD is the X: RAMDisk^^! Switch anyway? [Y/N]: "
        call :StripQuotes LV_ANS
        if /i not "!LV_ANS!"=="Y" goto :Menu6_WinPeRescue
    )
    set "IS_OFFLINE=0"
    set "NVRAM_ONLY=0"
    set "STORE_PATH="
    call :LoadBcdData
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="6" (
    call :BcdbootRebuildWizard
    if "!BB_OK!"=="1" call :LoadBcdData
    goto :Menu6_WinPeRescue
)
if "!S_OPT!"=="7" (
    call :ScanDiskpartVolumes
    echo.
    call :PageFile "!WORKDIR!\dp_vout.txt"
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
if not exist "!BCDBOOT!" (
    echo  [ERROR] bcdboot.exe was not found on this system.
    pause
    exit /b 1
)
echo  Scanning drives (excluding X: RAMDisk) for Windows installations...
for /l %%I in (1,1,26) do set "WIN_DIR_%%I="
set "WIN_CNT=0"
for %%D in (A B C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
    if exist "%%D:\Windows\System32\winload.efi" (
        set /a WIN_CNT+=1
        set "WIN_DIR_!WIN_CNT!=%%D:\Windows"
        echo   [!WIN_CNT!] %%D:\Windows
    ) else if exist "%%D:\Windows\System32\winload.exe" (
        set /a WIN_CNT+=1
        set "WIN_DIR_!WIN_CNT!=%%D:\Windows"
        echo   [!WIN_CNT!] %%D:\Windows
    )
)
if !WIN_CNT! EQU 0 (
    echo  ^(No Windows installations found on mounted drives.^)
    echo --------------------------------------------------------------------------------
    pause
    exit /b 1
)
set "W_SEL="
set /p "W_SEL= Select Windows directory [1-!WIN_CNT!] (blank=cancel): "
call :StripQuotes W_SEL
if "!W_SEL!"=="" exit /b 1
call :ValidateIndex "!W_SEL!" !WIN_CNT! W_IDX
if not defined W_IDX (
    echo [ERROR] Invalid selection.
    pause
    exit /b 1
)
for %%K in (!W_IDX!) do set "TGT_WIN=!WIN_DIR_%%K!"

echo.
echo  Select Target System / EFI Partition (unlettered ESP will be auto-mounted):
call :ScanDiskpartVolumes
if !DPV_COUNT! EQU 0 (
    echo  ^(No FAT/FAT16/FAT32 volumes detected via diskpart.^)
) else (
    for /l %%I in (1,1,!DPV_COUNT!) do (
        set "M_TAG=[Unlettered - Auto Mount]"
        if defined DPV_LTR_%%I set "M_TAG=[Mounted !DPV_LTR_%%I!:]"
        set "L_SHOW=!DPV_LBL_%%I!"
        if "!L_SHOW!"=="" set "L_SHOW=(No Label)"
        echo   [%%I] Volume !DPV_NUM_%%I!  !M_TAG!  Fs=!DPV_FS_%%I!  Label=!L_SHOW!
    )
)
echo   [L] Manually enter a mounted drive letter (e.g. S or C)
set "BB_TGT_SEL="
if !DPV_COUNT! EQU 0 (
    set /p "BB_TGT_SEL= Select L (blank=cancel): "
) else (
    set /p "BB_TGT_SEL= Select volume [1-!DPV_COUNT!] or L (blank=cancel): "
)
call :StripQuotes BB_TGT_SEL
if "!BB_TGT_SEL!"=="" exit /b 1

set "ESP_TGT="
set "TGT_IS_FAT=0"
if /i "!BB_TGT_SEL!"=="L" (
    set "S_DRV="
    set /p "S_DRV= Enter target drive letter (A-Z, excluding X): "
    call :StripQuotes S_DRV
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
        if /i "!DPV_LTR_%%I!:"=="!ESP_TGT!" set "TGT_IS_FAT=1"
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
    )
    set "TGT_IS_FAT=1"
    if defined BB_VLTR (
        set "ESP_TGT=!BB_VLTR!:"
    ) else (
        call :MountSessionEsp "!BB_VNUM!" ESP_TGT
        if not "!SESS_MNT_OK!"=="1" (
            pause
            exit /b 1
        )
    )
)

echo.
echo  Select Firmware Boot Architecture:
echo   [1] UEFI (/f UEFI)       [Recommended for GPT / Modern PCs]
echo   [2] Legacy BIOS (/f BIOS) [For MBR / Legacy PCs]
echo   [3] Dual (/f ALL)        [Both UEFI + BIOS boot files]
set "F_OPT="
set /p "F_OPT= Select mode [1-3] (Enter for 1): "
call :StripQuotes F_OPT
if "!F_OPT!"=="" set "F_OPT=1"
if not "!F_OPT!"=="1" if not "!F_OPT!"=="2" if not "!F_OPT!"=="3" (
    echo [ERROR] Invalid firmware mode selection.
    pause
    exit /b 1
)
set "F_ARG=UEFI"
if "!F_OPT!"=="2" set "F_ARG=BIOS"
if "!F_OPT!"=="3" set "F_ARG=ALL"

if /i "!F_ARG!"=="UEFI" if "!TGT_IS_FAT!"=="0" (
    set "NFB_ANS="
    set /p "NFB_ANS= [WARN] !ESP_TGT! is not listed as FAT/FAT32. UEFI requires a FAT32 ESP. Continue? [Y/N]: "
    call :StripQuotes NFB_ANS
    if /i not "!NFB_ANS!"=="Y" exit /b 1
)
if "!IS_UEFI!"=="0" if /i "!F_ARG!"=="UEFI" (
    echo  [NOTE] WinPE was booted in Legacy BIOS mode; bcdboot will copy EFI files
    echo         but cannot register NVRAM variables until booted in UEFI mode.
)

set "BB_ANS="
set /p "BB_ANS= Run: bcdboot !TGT_WIN! /s !ESP_TGT! /f !F_ARG! ? [Y/N]: "
call :StripQuotes BB_ANS
if /i not "!BB_ANS!"=="Y" exit /b 1

"!BCDBOOT!" "!TGT_WIN!" /s "!ESP_TGT!" /f !F_ARG! >"!CMD_OUT!" 2>&1
if not errorlevel 1 (
    set "BB_OK=1"
    echo [OK] Boot files rebuilt successfully^^!
    type "!CMD_OUT!"
    call :LogLine "[bcdboot] !TGT_WIN! /s !ESP_TGT! /f !F_ARG! -> OK"
    if exist "!ESP_TGT!\EFI\Microsoft\Boot\BCD" (
        set "STORE_PATH=!ESP_TGT!\EFI\Microsoft\Boot\BCD"
        set "IS_OFFLINE=1"
        set "NVRAM_ONLY=0"
    ) else if exist "!ESP_TGT!\Boot\BCD" (
        set "STORE_PATH=!ESP_TGT!\Boot\BCD"
        set "IS_OFFLINE=1"
        set "NVRAM_ONLY=0"
    )
    call :ReprobeBackupDirIfRam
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
set /p "L_OPT= Select action: "
call :StripQuotes L_OPT
if "!L_OPT!"=="1" (
    call :GetTimestampStamp TS_L
    set "DEF_LG=!BACKUP_DIR!\bcd_pe_log_!TS_L!.txt"
    set "LG_DST="
    set /p "LG_DST= Enter log output path (Enter for '!DEF_LG!', C to cancel): "
    if not defined LG_DST set "LG_DST=!DEF_LG!"
    call :ValidateOutputFilePath LG_DST VOF_OK
    if "!VOF_OK!"=="1" (
        if /i not "!LG_DST!"=="C" (
            copy /y "!LOGFILE!" "!LG_DST!" >nul 2>&1
            if not errorlevel 1 (
                echo [OK] Log saved to: !LG_DST!
            ) else (
                echo [ERROR] Failed to save log.
            )
            pause
        )
    ) else (
        pause
    )
)
if "!L_OPT!"=="2" (
    > "!LOGFILE!" echo [Log cleared]
)
goto :MainMenu

rem ============================================================================
rem  MENU 8: REBOOT / SHUTDOWN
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
set /p "S_OPT= Select action: "
call :StripQuotes S_OPT
if "!S_OPT!"=="0" goto :MainMenu
if "!S_OPT!"=="1" (
    if not exist "!SHUTDOWN!" (
        echo [INFO] shutdown.exe is not available in this WinPE. Reboot normally and press
        echo        your motherboard BIOS key (Del / F2 / F12) during POST.
        pause
        goto :Menu8_Reboot
    )
    set "RB_ANS="
    set /p "RB_ANS= Reboot IMMEDIATELY into UEFI BIOS Setup? [Y/N]: "
    call :StripQuotes RB_ANS
    if /i not "!RB_ANS!"=="Y" goto :Menu8_Reboot
    call :TempUnmountVolume
    call :SilentUnmountAllEsp
    if exist "!WORKDIR!" rmdir /s /q "!WORKDIR!" >nul 2>&1
    "!SHUTDOWN!" /r /fw /t 0
    pause
    goto :Menu8_Reboot
)
if "!S_OPT!"=="2" (
    set "RB_ANS="
    set /p "RB_ANS= Reboot IMMEDIATELY? [Y/N]: "
    call :StripQuotes RB_ANS
    if /i not "!RB_ANS!"=="Y" goto :Menu8_Reboot
    call :TempUnmountVolume
    call :SilentUnmountAllEsp
    if exist "!WORKDIR!" rmdir /s /q "!WORKDIR!" >nul 2>&1
    if "!IS_WINPE!"=="1" if exist "!WPEUTIL!" (
        "!WPEUTIL!" reboot
        exit /b 0
    )
    if exist "!SHUTDOWN!" (
        "!SHUTDOWN!" /r /t 0
        exit /b 0
    )
    echo [WARN] Neither wpeutil.exe nor shutdown.exe is available to reboot.
    pause
    goto :Menu8_Reboot
)
if "!S_OPT!"=="3" (
    set "RB_ANS="
    set /p "RB_ANS= Shutdown PC IMMEDIATELY? [Y/N]: "
    call :StripQuotes RB_ANS
    if /i not "!RB_ANS!"=="Y" goto :Menu8_Reboot
    call :TempUnmountVolume
    call :SilentUnmountAllEsp
    if exist "!WORKDIR!" rmdir /s /q "!WORKDIR!" >nul 2>&1
    if "!IS_WINPE!"=="1" if exist "!WPEUTIL!" (
        "!WPEUTIL!" shutdown
        exit /b 0
    )
    if exist "!SHUTDOWN!" (
        "!SHUTDOWN!" /s /t 0
        exit /b 0
    )
    echo [WARN] Neither wpeutil.exe nor shutdown.exe is available to shut down.
    pause
    goto :Menu8_Reboot
)
goto :Menu8_Reboot

rem ============================================================================
rem  CORE BCD EXECUTION, LOOKBEHIND PARSER & DIAGNOSTIC ENGINE
rem ============================================================================
:RunBcd
if not "!IS_OFFLINE!"=="1" goto :RunBcdLive
if not defined STORE_PATH goto :RunBcdLive
"!BCDEDIT!" /store "!STORE_PATH!" %* >"!CMD_OUT!" 2>&1
set "LAST_RC=0"
if errorlevel 1 set "LAST_RC=1"
call :BuildSafeLogArgs %*
set "RB_LOG=[ExecStore] bcdedit /store !STORE_PATH!!BSA_OUT! => RC=!LAST_RC!"
call :LogVar RB_LOG
exit /b !LAST_RC!

:RunBcdLive
"!BCDEDIT!" %* >"!CMD_OUT!" 2>&1
set "LAST_RC=0"
if errorlevel 1 set "LAST_RC=1"
call :BuildSafeLogArgs %*
set "RB_LOG=[ExecLive] bcdedit!BSA_OUT! => RC=!LAST_RC!"
call :LogVar RB_LOG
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
    set "E_IN_STORE_%%I="
    set "E_IN_LIVEFW_%%I="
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
for /l %%I in (1,1,!OLD_O_CNT!) do set "ORP_ID_%%I="

set "WARN_COUNT=0"
set "FW_MGR_PARSED=0"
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
    if "!IS_OFFLINE!"=="0" (
        "!BCDEDIT!" /enum {current} /v >"!WORKDIR!\bcd_cur.txt" 2>&1
        if not errorlevel 1 (
            call :ExtractFirstGuidFromFile "!WORKDIR!\bcd_cur.txt" CURRENT_ID
        )
    )
    if "!IS_OFFLINE!"=="1" (
        "!BCDEDIT!" /store "!STORE_PATH!" /enum all /v >"!WORKDIR!\bcd_all.txt" 2>&1
    ) else (
        "!BCDEDIT!" /enum all /v >"!WORKDIR!\bcd_all.txt" 2>&1
    )
    if not errorlevel 1 (
        call :ParseBcdStore "!WORKDIR!\bcd_all.txt" STORE
        "!FINDSTR!" /c:"identifier" "!WORKDIR!\bcd_all.txt" >nul 2>&1
        if errorlevel 1 (
            echo [WARN] bcdedit labels appear non-English; descriptions/order may not parse.
            echo        Run from an English WinPE/Windows for full parser compatibility.
            call :LogLine "[Warning] bcdedit output lacks English 'identifier' label."
            pause
        )
    )
)

if "!IS_UEFI!"=="1" (
    "!BCDEDIT!" /enum {fwbootmgr} /v >"!WORKDIR!\bcd_fwmgr.txt" 2>&1
    if not errorlevel 1 (
        call :ParseBcdStore "!WORKDIR!\bcd_fwmgr.txt" LIVEFW
    )
    "!BCDEDIT!" /enum firmware /v >"!WORKDIR!\bcd_fw.txt" 2>&1
    if not errorlevel 1 (
        call :ParseBcdStore "!WORKDIR!\bcd_fw.txt" LIVEFW
    )
)

if not defined LIVE_BOOTMGR_DEV if "!IS_OFFLINE!"=="0" set "LIVE_BOOTMGR_DEV=!BOOTMGR_DEV!"

call :DiagnoseEntries
exit /b 0

:ExtractFirstGuidFromFile
set "EFG_FILE=%~1"
set "%~2="
for /f usebackq^ delims^=^ eol^= %%L in ("!EFG_FILE!") do (
    set "EFG_LN=%%L"
    call :ExtractGuidFromText EFG_LN EFG_GOT
    if defined EFG_GOT (
        set "%~2=!EFG_GOT!"
        exit /b 0
    )
)
exit /b 0

:ParseBcdStore
set "PBS_FILE=%~1"
set "PBS_SRC=%~2"
set "BLK_ACTIVE=0"
set "HAVE_PENDING=0"
set "PEND_LINE="
set "BLK_TYPE="
set "BLK_ID="
set "BLK_DESC="
set "BLK_DEV="
set "BLK_OSDEV="
set "BLK_SYSROOT="
set "BLK_PATH="
set "BLK_LOCALE="
set "BLK_DEF="
set "BLK_TO="
set "BLK_POLICY="
set "BLK_SAFEBOOT="
set "BLK_SBALT="
set "BLK_TESTSIGN="
set "BLK_DISPBM="
set "BLK_RECSEQ="
set "BLK_RESOBJ="
set "BLK_ORD_LIST="
set "BLK_SEQ_LIST="
set "CUR_MULTI_KEY="
set "NEXT_IS_ID=0"
set "BLK_RAW=!WORKDIR!\cur_blk.txt"
if exist "!BLK_RAW!" del /f /q "!BLK_RAW!" >nul 2>&1

for /f usebackq^ delims^=^ eol^= %%L in ("!PBS_FILE!") do (
    set "LN=%%L"
    call :ProcessBcdLine
)
if "!HAVE_PENDING!"=="1" if "!BLK_ACTIVE!"=="1" (
    call :ParseBcdBodyLine
)
if "!BLK_ACTIVE!"=="1" call :FlushBcdBlock
exit /b 0

:ProcessBcdLine
if not defined LN exit /b 0

rem 1-line lookbehind state machine: divider "----" commits previous block & starts new block with PEND_LINE
set "CHK_DASH=!LN: =!"
if "!CHK_DASH:~0,4!"=="----" (
    if "!BLK_ACTIVE!"=="1" call :FlushBcdBlock
    set "BLK_ACTIVE=1"
    set "BLK_TYPE=!PEND_LINE!"
    set "HAVE_PENDING=0"
    set "PEND_LINE="
    set "BLK_ID="
    set "BLK_DESC="
    set "BLK_DEV="
    set "BLK_OSDEV="
    set "BLK_SYSROOT="
    set "BLK_PATH="
    set "BLK_LOCALE="
    set "BLK_DEF="
    set "BLK_TO="
    set "BLK_POLICY="
    set "BLK_SAFEBOOT="
    set "BLK_SBALT="
    set "BLK_TESTSIGN="
    set "BLK_DISPBM="
    set "BLK_RECSEQ="
    set "BLK_RESOBJ="
    set "BLK_ORD_LIST="
    set "BLK_SEQ_LIST="
    set "CUR_MULTI_KEY="
    set "NEXT_IS_ID=1"
    > "!BLK_RAW!" echo(!BLK_TYPE!
    >>"!BLK_RAW!" echo(!LN!
    exit /b 0
)

if "!HAVE_PENDING!"=="1" if "!BLK_ACTIVE!"=="1" (
    call :ParseBcdBodyLine
)
set "PEND_LINE=!LN!"
set "HAVE_PENDING=1"
exit /b 0

:ParseBcdBodyLine
set "BLN=!PEND_LINE!"
if not defined BLN exit /b 0
>>"!BLK_RAW!" echo(!BLN!

if "!BLN:~0,1!"==" " (
    if /i "!CUR_MULTI_KEY!"=="DISPLAYORDER" (
        call :ExtractGuidFromText BLN C_GUID
        if defined C_GUID set "BLK_ORD_LIST=!BLK_ORD_LIST! !C_GUID!"
    ) else if /i "!CUR_MULTI_KEY!"=="BOOTSEQUENCE" (
        call :ExtractGuidFromText BLN C_GUID
        if defined C_GUID set "BLK_SEQ_LIST=!BLK_SEQ_LIST! !C_GUID!"
    )
    exit /b 0
)

set "CUR_MULTI_KEY="
set "K_NAME="
set "K_VAL="
for /f "tokens=1*" %%A in ("!BLN!") do (
    set "K_NAME=%%A"
    set "K_VAL=%%B"
)

if "!NEXT_IS_ID!"=="1" (
    set "NEXT_IS_ID=0"
    call :ExtractGuidFromText K_VAL FIRST_G
    if defined FIRST_G set "BLK_ID=!FIRST_G!"
)

if /i "!K_NAME!"=="identifier" (
    call :ExtractGuidFromText K_VAL G_TMP
    if defined G_TMP set "BLK_ID=!G_TMP!"
) else if /i "!K_NAME!"=="description" (
    set "BLK_DESC=!K_VAL!"
) else if /i "!K_NAME!"=="device" (
    set "BLK_DEV=!K_VAL!"
) else if /i "!K_NAME!"=="osdevice" (
    set "BLK_OSDEV=!K_VAL!"
) else if /i "!K_NAME!"=="systemroot" (
    set "BLK_SYSROOT=!K_VAL!"
) else if /i "!K_NAME!"=="path" (
    set "BLK_PATH=!K_VAL!"
) else if /i "!K_NAME!"=="locale" (
    set "BLK_LOCALE=!K_VAL!"
) else if /i "!K_NAME!"=="default" (
    call :ExtractGuidFromText K_VAL G_TMP
    if defined G_TMP set "BLK_DEF=!G_TMP!"
) else if /i "!K_NAME!"=="timeout" (
    set "BLK_TO=!K_VAL!"
) else if /i "!K_NAME!"=="bootmenupolicy" (
    set "BLK_POLICY=!K_VAL!"
) else if /i "!K_NAME!"=="safeboot" (
    set "BLK_SAFEBOOT=!K_VAL!"
) else if /i "!K_NAME!"=="safebootalternateshell" (
    set "BLK_SBALT=!K_VAL!"
) else if /i "!K_NAME!"=="testsigning" (
    set "BLK_TESTSIGN=!K_VAL!"
) else if /i "!K_NAME!"=="displaybootmenu" (
    set "BLK_DISPBM=!K_VAL!"
) else if /i "!K_NAME!"=="recoverysequence" (
    call :ExtractGuidFromText K_VAL G_TMP
    if defined G_TMP set "BLK_RECSEQ=!G_TMP!"
) else if /i "!K_NAME!"=="resumeobject" (
    call :ExtractGuidFromText K_VAL G_TMP
    if defined G_TMP set "BLK_RESOBJ=!G_TMP!"
) else if /i "!K_NAME!"=="displayorder" (
    set "CUR_MULTI_KEY=DISPLAYORDER"
    call :ExtractGuidFromText K_VAL G_TMP
    if defined G_TMP set "BLK_ORD_LIST=!BLK_ORD_LIST! !G_TMP!"
) else if /i "!K_NAME!"=="bootsequence" (
    set "CUR_MULTI_KEY=BOOTSEQUENCE"
    call :ExtractGuidFromText K_VAL G_TMP
    if defined G_TMP set "BLK_SEQ_LIST=!BLK_SEQ_LIST! !G_TMP!"
)
exit /b 0

:FlushBcdBlock
set "BLK_ACTIVE=0"
if not defined BLK_ID exit /b 0
call :ValidateGuid "!BLK_ID!" V_BLK
if not "!V_BLK!"=="1" exit /b 0

rem Sanitize parsed string values before further processing
if defined BLK_TO (
    set "BLK_TO=!BLK_TO:"=!"
    set "BLK_TO=!BLK_TO:%%=!"
)
if defined BLK_DEV (
    set "BLK_DEV=!BLK_DEV:"=!"
    set "BLK_DEV=!BLK_DEV:%%=!"
)
if defined BLK_OSDEV (
    set "BLK_OSDEV=!BLK_OSDEV:"=!"
    set "BLK_OSDEV=!BLK_OSDEV:%%=!"
)
if defined BLK_PATH (
    set "BLK_PATH=!BLK_PATH:"=!"
    set "BLK_PATH=!BLK_PATH:%%=!"
)
if defined BLK_SYSROOT (
    set "BLK_SYSROOT=!BLK_SYSROOT:"=!"
    set "BLK_SYSROOT=!BLK_SYSROOT:%%=!"
)
if defined BLK_TYPE (
    set "BLK_TYPE=!BLK_TYPE:"=!"
    set "BLK_TYPE=!BLK_TYPE:%%=!"
)
if defined BLK_LOCALE (
    set "BLK_LOCALE=!BLK_LOCALE:"=!"
    set "BLK_LOCALE=!BLK_LOCALE:%%=!"
)

rem Extract global {bootmgr} ONLY from STORE (never let live X: overwrite offline disk BCD)
if /i "!BLK_ID!"=="!BOOTMGR_ID!" (
    if /i "!PBS_SRC!"=="STORE" (
        set "BOOTMGR_DEV=!BLK_DEV!"
        set "BOOTMGR_LOCALE=!BLK_LOCALE!"
        if defined BLK_DEF set "DEFAULT_ID=!BLK_DEF!"
        if defined BLK_TO (
            call :IsAllDigits "!BLK_TO!" TO_DIG
            if "!TO_DIG!"=="1" (
                call :StripLeadingZeros BLK_TO
                set "TIMEOUT_INF=0"
                set "TIMEOUT_SEC=!BLK_TO!"
            ) else (
                call :LogLine "[Warning] Invalid non-numeric timeout '!BLK_TO!' on {bootmgr}."
            )
        )
        if /i "!BLK_DISPBM!"=="Yes" set "DISP_BOOT_MENU=1"
        for %%G in (!BLK_ORD_LIST!) do (
            set /a MENU_COUNT+=1
            set "MENU_ID_!MENU_COUNT!=%%G"
        )
        for %%G in (!BLK_SEQ_LIST!) do (
            if not defined BOOTSEQ_ID set "BOOTSEQ_ID=%%G"
        )
    ) else if /i "!PBS_SRC!"=="LIVEFW" (
        if defined BLK_DEV set "LIVE_BOOTMGR_DEV=!BLK_DEV!"
    )
)

rem Parse {fwbootmgr} displayorder ONLY from LIVEFW to prevent offline BCD hijacking & duplicates
if /i "!PBS_SRC!"=="LIVEFW" if /i "!BLK_ID!"=="!FWBOOTMGR_ID!" if "!FW_MGR_PARSED!"=="0" (
    set "FW_MGR_PARSED=1"
    for %%G in (!BLK_ORD_LIST!) do (
        set /a FW_COUNT+=1
        set "FW_ID_!FW_COUNT!=%%G"
    )
    for %%G in (!BLK_SEQ_LIST!) do (
        if not defined FWBOOTSEQ_ID set "FWBOOTSEQ_ID=%%G"
    )
)

call :FindEntryById "!BLK_ID!" DUP_EIX
if !DUP_EIX! GTR 0 (
    if /i "!PBS_SRC!"=="STORE" set "E_IN_STORE_!DUP_EIX!=1"
    if /i "!PBS_SRC!"=="LIVEFW" set "E_IN_LIVEFW_!DUP_EIX!=1"
    exit /b 0
)

if defined BLK_DESC (
    set "BLK_DESC=!BLK_DESC:"=!"
    set "BLK_DESC=!BLK_DESC:%%=!"
)
if not defined BLK_DESC set "BLK_DESC=(Unnamed)"

set /a E_COUNT+=1
set "E_ID_!E_COUNT!=!BLK_ID!"
set "E_TYPE_!E_COUNT!=!BLK_TYPE!"
set "E_DESC_!E_COUNT!=!BLK_DESC!"
set "E_DEV_!E_COUNT!=!BLK_DEV!"
set "E_OSDEV_!E_COUNT!=!BLK_OSDEV!"
set "E_SYSROOT_!E_COUNT!=!BLK_SYSROOT!"
set "E_PATH_!E_COUNT!=!BLK_PATH!"
set "E_LOCALE_!E_COUNT!=!BLK_LOCALE!"
set "E_DEF_!E_COUNT!=!BLK_DEF!"
set "E_TO_!E_COUNT!=!BLK_TO!"
set "E_POLICY_!E_COUNT!=!BLK_POLICY!"
set "E_SAFEBOOT_!E_COUNT!=!BLK_SAFEBOOT!"
set "E_SBALT_!E_COUNT!=!BLK_SBALT!"
set "E_TESTSIGN_!E_COUNT!=!BLK_TESTSIGN!"
set "E_DISPBM_!E_COUNT!=!BLK_DISPBM!"
set "E_RECSEQ_!E_COUNT!=!BLK_RECSEQ!"
set "E_RESOBJ_!E_COUNT!=!BLK_RESOBJ!"
set "E_IN_STORE_!E_COUNT!=0"
set "E_IN_LIVEFW_!E_COUNT!=0"
if /i "!PBS_SRC!"=="STORE" set "E_IN_STORE_!E_COUNT!=1"
if /i "!PBS_SRC!"=="LIVEFW" set "E_IN_LIVEFW_!E_COUNT!=1"

if defined BLK_RECSEQ set "WINRE_REFS=!WINRE_REFS! !BLK_RECSEQ!"
if defined BLK_RESOBJ set "HIBER_REFS=!HIBER_REFS! !BLK_RESOBJ!"

call :IsProtectedGuid "!BLK_ID!" P_CHK
set "E_ISPROT_!E_COUNT!=!P_CHK!"

set "IS_FW=0"
if defined BLK_TYPE (
    if /i not "!BLK_TYPE!"=="!BLK_TYPE:Firmware=!" set "IS_FW=1"
    if /i not "!BLK_TYPE!"=="!BLK_TYPE:101fffff=!" set "IS_FW=1"
)
set "E_ISFW_!E_COUNT!=!IS_FW!"

set "IS_DEVOPT=0"
if defined BLK_TYPE (
    if /i not "!BLK_TYPE!"=="!BLK_TYPE:Device Options=!" set "IS_DEVOPT=1"
)
set "E_ISDEVOPT_!E_COUNT!=!IS_DEVOPT!"

set "IS_WINRE=0"
if defined BLK_DEV if /i "!BLK_DEV:~0,8!"=="ramdisk=" set "IS_WINRE=1"
if defined BLK_OSDEV if /i "!BLK_OSDEV:~0,8!"=="ramdisk=" set "IS_WINRE=1"
set "E_ISWINRE_!E_COUNT!=!IS_WINRE!"

set "IS_HIB=0"
if defined BLK_PATH if /i not "!BLK_PATH!"=="!BLK_PATH:winresume=!" set "IS_HIB=1"
if defined BLK_TYPE (
    if /i not "!BLK_TYPE!"=="!BLK_TYPE:Resume=!" set "IS_HIB=1"
)
set "E_ISHIB_!E_COUNT!=!IS_HIB!"

set "IS_OS=0"
if "!IS_FW!"=="0" if "!IS_DEVOPT!"=="0" if "!IS_WINRE!"=="0" if "!IS_HIB!"=="0" (
    if defined BLK_OSDEV set "IS_OS=1"
    if defined BLK_SYSROOT set "IS_OS=1"
)
set "E_ISOS_!E_COUNT!=!IS_OS!"

set "E_ISWINEFI_!E_COUNT!=0"
if exist "!BLK_RAW!" copy /y "!BLK_RAW!" "!WORKDIR!\raw_!E_COUNT!.txt" >nul 2>&1
exit /b 0

:DiagnoseEntries
set "WARN_COUNT=0"
set "ORP_COUNT=0"

for /l %%I in (1,1,!E_COUNT!) do (
    set "CHK_ID=!E_ID_%%I!"
    if defined WINRE_REFS (
        for %%R in (!WINRE_REFS!) do (
            if /i "%%R"=="!CHK_ID!" (
                set "E_ISWINRE_%%I=1"
                set "E_ISOS_%%I=0"
            )
        )
    )
    if defined HIBER_REFS (
        for %%H in (!HIBER_REFS!) do (
            if /i "%%H"=="!CHK_ID!" (
                set "E_ISHIB_%%I=1"
                set "E_ISOS_%%I=0"
            )
        )
    )

    rem Accurate Windows UEFI detection (excludes unknown devices and Ventoy BOOTX64.EFI)
    set "IS_WEFI=0"
    set "D_DEV=!E_DEV_%%I!"
    set "D_OS=!E_OSDEV_%%I!"
    set "D_PTH=!E_PATH_%%I!"
    set "D_SYS=!E_SYSROOT_%%I!"
    set "D_DSC=!E_DESC_%%I!"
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
    set "E_ISWINEFI_%%I=!IS_WEFI!"

    set "DG=OK"
    if "!E_ISPROT_%%I!"=="0" (
        if "!DEV_UNK!"=="1" set "DG=UNKNOWN-DEV"
        if "!DG!"=="OK" if defined D_OS (
            if /i not "!D_OS!"=="!D_OS:unknown=!" set "DG=UNKNOWN-DEV"
        )

        if "!DG!"=="OK" if defined D_DEV (
            call :TrimSpaces D_DEV D_DEV_T
            if /i "!D_DEV_T:~0,10!"=="partition=" (
                set "P_VAL=!D_DEV_T:~10!"
                if "!P_VAL:~1,2!"==":" (
                    set "P_DRV=!P_VAL:~0,2!"
                    if not exist "!P_DRV!\" (
                        set "DG=UNMOUNTED"
                    ) else if defined D_PTH if "!D_PTH:~0,1!"=="\" (
                        if not exist "!P_DRV!!D_PTH!" (
                            vol !P_DRV! >nul 2>&1
                            if errorlevel 1 (
                                set "DG=LOCKED/UNREAD"
                            ) else (
                                set "DG=FILE-MISS"
                            )
                        )
                    )
                )
            )
        )
        if "!DG!"=="OK" if defined D_OS (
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
                        )
                    )
                )
            )
        )
    )
    set "E_DIAG_%%I=!DG!"
    if /i not "!DG!"=="OK" set /a WARN_COUNT+=1
)

for /l %%I in (1,1,!MENU_COUNT!) do (
    set "OID=!MENU_ID_%%I!"
    call :FindEntryById "!OID!" F_EIX
    if !F_EIX! EQU 0 (
        call :IsInList ORP !ORP_COUNT! "!OID!" IN_ORP
        if "!IN_ORP!"=="0" (
            set /a ORP_COUNT+=1
            set "ORP_ID_!ORP_COUNT!=!OID!"
            set /a WARN_COUNT+=1
        )
    )
)
for /l %%I in (1,1,!FW_COUNT!) do (
    set "OID=!FW_ID_%%I!"
    call :FindEntryById "!OID!" F_EIX
    if !F_EIX! EQU 0 (
        call :IsInList ORP !ORP_COUNT! "!OID!" IN_ORP
        if "!IN_ORP!"=="0" (
            set /a ORP_COUNT+=1
            set "ORP_ID_!ORP_COUNT!=!OID!"
            set /a WARN_COUNT+=1
        )
    )
)
exit /b 0

rem ============================================================================
rem  SAFETY CHECKS, TRIPLE CONFIRMATION & AUTO-BACKUP
rem ============================================================================
:CheckBootPathRisks
set "CBR_ID=%~1"
set "CBR_ACT=%~2"
for /l %%I in (1,1,15) do set "RISK_TXT_%%I="
set "RISK_COUNT=0"

call :FindEntryById "!CBR_ID!" CBR_EIX

if "!IS_OFFLINE!"=="0" if defined CURRENT_ID (
    if /i "!CBR_ID!"=="!CURRENT_ID!" (
        set /a RISK_COUNT+=1
        set "RISK_TXT_!RISK_COUNT!=This entry is the currently running Windows OS ({current})"
    ) else if !CBR_EIX! GTR 0 (
        call :FindEntryById "!CURRENT_ID!" CUR_EIX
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
if defined DEFAULT_ID if /i "!CBR_ID!"=="!DEFAULT_ID!" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=This entry is the current default boot OS ({default})"
)
if /i "!CBR_ID!"=="!BOOTMGR_ID!" (
    set /a RISK_COUNT+=1
    set "RISK_TXT_!RISK_COUNT!=This entry is Windows Boot Manager ({bootmgr}); removing may prevent booting"
)

set "CHK_FW_RISK=0"
if /i "!CBR_ACT!"=="DELETE" set "CHK_FW_RISK=1"
if /i "!CBR_ACT!"=="HIDEFW" set "CHK_FW_RISK=1"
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
                    call :FindEntryById "!FID_R!" FE_R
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
if /i "!CBR_ACT!"=="DELETE" set "CHK_MENU_RISK=1"
if /i "!CBR_ACT!"=="HIDEMENU" set "CHK_MENU_RISK=1"
if "!CHK_MENU_RISK!"=="1" (
    call :IsInList MENU !MENU_COUNT! "!CBR_ID!" IN_MN_R
    if "!IN_MN_R!"=="1" (
        set "REM_OS=0"
        for /l %%I in (1,1,!MENU_COUNT!) do (
            set "MID_R=!MENU_ID_%%I!"
            if /i not "!MID_R!"=="!CBR_ID!" (
                call :FindEntryById "!MID_R!" ME_R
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
set /p "A1= Do you want to continue? [Y/N]: "
call :StripQuotes A1
if /i not "!A1!"=="Y" (
    call :LogLine "[Blocked 1/3] !TD_ACT! (!TD_ID!)"
    exit /b 1
)

echo.
echo ================================================================================
echo  [CONFIRMATION 2 / 3] CONFIRM CONSEQUENCES
echo ================================================================================
echo  If you remove your only valid boot path, your PC will NOT boot into Windows^^!
if "!TD_ISFW!"=="1" (
    echo  NOTE: Motherboard NVRAM entries/order CANNOT be restored from BCD backups.
) else (
    echo  An automatic BCD backup will be attempted before execution.
)
echo --------------------------------------------------------------------------------
set "A2="
set /p "A2= Are you sure you have backups or another valid boot path? [Y/N]: "
call :StripQuotes A2
if /i not "!A2!"=="Y" (
    call :LogLine "[Blocked 2/3] !TD_ACT! (!TD_ID!)"
    exit /b 1
)

echo.
echo ================================================================================
echo  [FINAL CONFIRMATION 3 / 3] TYPE 'YES' TO UNLOCK EXECUTION
echo ================================================================================
set "A3="
set /p "A3= Type YES in full to execute (anything else cancels): "
call :StripQuotes A3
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
if not "!BITLOCKER_ON!"=="1" exit /b 0
set "BL_OK=0"
echo.
echo  [BITLOCKER WARNING] BitLocker is ACTIVE or LOCKED (!BL_DETAIL!).
echo  Performing [!BL_ACT!] may require your 48-digit recovery key on next boot.
set "BL_ANS="
set /p "BL_ANS= Confirm you have your 48-digit BitLocker recovery key and continue? [Y/N]: "
call :StripQuotes BL_ANS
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
set "GTS_T=!TIME:~0,2!!TIME:~3,2!!TIME:~6,2!"
set "GTS_T=!GTS_T: =0!"
set "%~1=!GTS_D!_!GTS_T!_!RANDOM!"
exit /b 0

:AutoBackup
set "BAK_OK=0"
if "!NVRAM_ONLY!"=="1" exit /b 0
if not exist "!BACKUP_DIR!" mkdir "!BACKUP_DIR!" >nul 2>&1
call :GetTimestampStamp TS_B
if "!IS_OFFLINE!"=="1" (
    if not defined STORE_PATH exit /b 1
    if not exist "!STORE_PATH!" exit /b 1
    set "BF=!BACKUP_DIR!\bcd_offline_!TS_B!.bcd"
    copy /y "!STORE_PATH!" "!BF!" >nul 2>&1
    if not errorlevel 1 if exist "!BF!" (
        set "BAK_OK=1"
        call :LogLine "[AutoBackup] Offline BCD saved: !BF!"
        call :PruneOldFiles "!BACKUP_DIR!" "bcd_offline_*.bcd" 15
    )
    exit /b 0
)
set "BF=!BACKUP_DIR!\bcd_auto_!TS_B!.bcd"
"!BCDEDIT!" /export "!BF!" >nul 2>&1
if not errorlevel 1 if exist "!BF!" (
    set "BAK_OK=1"
    call :LogLine "[AutoBackup] Live BCD saved: !BF!"
    call :PruneOldFiles "!BACKUP_DIR!" "bcd_auto_*.bcd" 15
) else (
    if exist "!BF!" del /f /q "!BF!" >nul 2>&1
    call :LogLine "[AutoBackup] Live export failed."
)
exit /b 0

:SnapshotFw
if not "!IS_UEFI!"=="1" exit /b 0
if not exist "!BACKUP_DIR!" mkdir "!BACKUP_DIR!" >nul 2>&1
call :GetTimestampStamp TS_F
set "SF=!BACKUP_DIR!\fw_state_!TS_F!.txt"
"!BCDEDIT!" /enum firmware /v >"!SF!" 2>&1
if not errorlevel 1 (
    call :LogLine "[AutoBackup] UEFI NVRAM text snapshot saved: !SF!"
    call :PruneOldFiles "!BACKUP_DIR!" "fw_state_*.txt" 15
)
exit /b 0

:PruneOldFiles
set "PR_DIR=%~1"
set "PR_PAT=%~2"
set "PR_KEEP=%~3"
set "PR_CNT=0"
for /f usebackq^ delims^=^ eol^= %%F in (`dir /a-d /b /o-d "!PR_DIR!\!PR_PAT!" 2^>nul`) do (
    set /a PR_CNT+=1
    if !PR_CNT! GTR !PR_KEEP! (
        del /f /q "!PR_DIR!\%%F" >nul 2>&1
    )
)
exit /b 0

:CheckDefaultWarnings
set "CD_ID=%~1"
set "CD_NAME=%~2"
set "%~3=1"
call :FindEntryById "!CD_ID!" CD_EIX
if !CD_EIX! GTR 0 (
    for %%K in (!CD_EIX!) do (
        set "CD_DG=!E_DIAG_%%K!"
        set "CD_OS=!E_ISOS_%%K!"
    )
    if /i not "!CD_DG!"=="OK" (
        set "WD_ANS="
        set /p "WD_ANS= [WARN] [!CD_NAME!] has status [!CD_DG!]. Set as default anyway? [Y/N]: "
        call :StripQuotes WD_ANS
        if /i not "!WD_ANS!"=="Y" (
            set "%~3=0"
            exit /b 1
        )
    ) else if not "!CD_OS!"=="1" (
        set "NO_ANS="
        set /p "NO_ANS= [NOTE] [!CD_NAME!] is not a standard Windows OS loader. Set as default? [Y/N]: "
        call :StripQuotes NO_ANS
        if /i not "!NO_ANS!"=="Y" (
            set "%~3=0"
            exit /b 1
        )
    )
)
if "!TIMEOUT_INF!"=="0" if "!TIMEOUT_SEC!"=="0" (
    set "WARN_T0=0"
    if "!IS_OFFLINE!"=="1" set "WARN_T0=1"
    if "!IS_OFFLINE!"=="0" if defined CURRENT_ID if /i not "!CD_ID!"=="!CURRENT_ID!" set "WARN_T0=1"
    if "!WARN_T0!"=="1" (
        set "Z0_ANS="
        set /p "Z0_ANS= [WARN] Timeout is 0 sec^^! Boot menu will be skipped on next boot^^! Continue? [Y/N]: "
        call :StripQuotes Z0_ANS
        if /i not "!Z0_ANS!"=="Y" (
            set "%~3=0"
            exit /b 1
        )
    )
)
exit /b 0

rem ============================================================================
rem  SHARED LIST, REORDER, RENAME & DISKPART HELPERS
rem ============================================================================
:PageFile
set "PF_TGT=%~1"
if not exist "!PF_TGT!" exit /b 0
if exist "!MORECOM!" (
    "!MORECOM!" < "!PF_TGT!"
) else (
    type "!PF_TGT!"
)
exit /b 0

:PromptSelectFromList
set "PSL_KIND=%~1"
set "PSL_MAX=%~2"
set "%~3="
set "%~4="
if !PSL_MAX! EQU 0 (
    echo [INFO] List is empty.
    pause
    exit /b 1
)
set "PSL_IN="
set /p "PSL_IN= Select entry number [1-!PSL_MAX!] (blank=cancel): "
call :StripQuotes PSL_IN
if "!PSL_IN!"=="" exit /b 1
call :ValidateIndex "!PSL_IN!" !PSL_MAX! PSL_IDX
if not defined PSL_IDX (
    echo [ERROR] Invalid selection.
    pause
    exit /b 1
)
if /i "!PSL_KIND!"=="MENU" (
    for %%K in (!PSL_IDX!) do set "%~3=!MENU_ID_%%K!"
    call :FindEntryById "!%~3!" FEI
    if !FEI! GTR 0 (
        for %%K in (!FEI!) do set "%~4=!E_DESC_%%K!"
    ) else (
        set "%~4=(Orphaned)"
    )
) else if /i "!PSL_KIND!"=="FW" (
    for %%K in (!PSL_IDX!) do set "%~3=!FW_ID_%%K!"
    call :FindEntryById "!%~3!" FEI
    if !FEI! GTR 0 (
        for %%K in (!FEI!) do set "%~4=!E_DESC_%%K!"
    ) else (
        set "%~4=(Orphaned)"
    )
) else if /i "!PSL_KIND!"=="ALL" (
    for %%K in (!PSL_IDX!) do (
        set "%~3=!ALL_ID_%%K!"
        set "%~4=!ALL_NAME_%%K!"
    )
)
exit /b 0

:ShowRawById
set "SR_ID=%~1"
call :FindEntryById "!SR_ID!" SR_EIX
echo.
echo ================================================================================
if !SR_EIX! GTR 0 if exist "!WORKDIR!\raw_!SR_EIX!.txt" (
    call :PageFile "!WORKDIR!\raw_!SR_EIX!.txt"
) else (
    echo  Identifier: !SR_ID!
    echo  ^(Definition not found in current BCD store - orphaned reference.^)
)
echo ================================================================================
pause
exit /b 0

:DoRenameEntry
set "RN_ID=%~1"
set "RN_MODE=%~2"
call :IsNonRenameableGuid "!RN_ID!" IS_NR
if "!IS_NR!"=="1" (
    echo [WARN] System settings containers cannot be renamed.
    pause
    exit /b 1
)
call :FindEntryById "!RN_ID!" RN_EIX
if !RN_EIX! EQU 0 (
    echo [WARN] Orphaned entries have no definition and cannot be renamed.
    pause
    exit /b 1
)
for %%K in (!RN_EIX!) do (
    set "CUR_DESC=!E_DESC_%%K!"
    set "IN_ST=!E_IN_STORE_%%K!"
    set "IN_LFW=!E_IN_LIVEFW_%%K!"
)
set "USE_LIVE=0"
if /i "!RN_MODE!"=="LIVEFW" (
    set "USE_LIVE=1"
) else if /i "!RN_MODE!"=="STORE" (
    set "USE_LIVE=0"
) else (
    if "!IS_OFFLINE!"=="1" (
        if not "!IN_ST!"=="1" if "!IN_LFW!"=="1" set "USE_LIVE=1"
    )
)

set "RN_FW=0"
if "!USE_LIVE!"=="1" set "RN_FW=1"
if "!IN_LFW!"=="1" set "RN_FW=1"
call :IsInList FW !FW_COUNT! "!RN_ID!" IN_FW_RN
if "!IN_FW_RN!"=="1" set "RN_FW=1"

echo.
echo  Current Name : !CUR_DESC!
set "NEW_DESC="
set /p "NEW_DESC= Enter new display name (blank=cancel): "
if not defined NEW_DESC exit /b 0
call :SanitizeName NEW_DESC SAFE_DESC
if not "!SAN_OK!"=="1" (
    pause
    exit /b 1
)
if "!RN_FW!"=="1" (
    call :CheckAsciiOnly "!SAFE_DESC!" ASC_OK
    if not "!ASC_OK!"=="1" (
        set "ASC_ANS="
        set /p "ASC_ANS= [WARN] Non-ASCII characters may show as boxes in UEFI BIOS. Continue? [Y/N]: "
        call :StripQuotes ASC_ANS
        if /i not "!ASC_ANS!"=="Y" exit /b 0
    )
)
if "!USE_LIVE!"=="1" (
    call :RunBcdLive /set !RN_ID! description "!SAFE_DESC!"
) else (
    call :RunBcd /set !RN_ID! description "!SAFE_DESC!"
)
if "!LAST_RC!"=="0" (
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
set "ACS_STR=%~3"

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
set /p "MV_DIR= Select direction [1-4]: "
call :StripQuotes MV_DIR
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
set "CSO_IDS=%~2"

rem Check for orphaned GUIDs in order list and offer to skip them before writing
set "CSO_ORP_CNT=0"
set "CSO_CLEAN_IDS="
set "CSO_KEEP_CNT=0"
for %%G in (!CSO_IDS!) do (
    call :FindEntryById "%%G" C_FEI
    if !C_FEI! EQU 0 (
        set /a CSO_ORP_CNT+=1
    ) else (
        set "CSO_CLEAN_IDS=!CSO_CLEAN_IDS! %%G"
        set /a CSO_KEEP_CNT+=1
    )
)
if !CSO_ORP_CNT! GTR 0 (
    set "CL_ANS="
    set /p "CL_ANS= [WARN] Order contains !CSO_ORP_CNT! orphaned GUID(s) which may cause write failure. Skip them? [Y/N]: "
    call :StripQuotes CL_ANS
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

if /i "!CSO_KIND!"=="MENU" (
    call :RunBcd /displayorder !CSO_IDS!
    if "!LAST_RC!"=="0" (
        echo [OK] Boot Menu order updated.
        call :LoadBcdData
        if defined FIRST_NEW if /i not "!FIRST_NEW!"=="!DEFAULT_ID!" (
            call :FindEntryById "!FIRST_NEW!" F1_EIX
            if !F1_EIX! GTR 0 (
                for %%K in (!F1_EIX!) do (
                    set "F1_OS=!E_ISOS_%%K!"
                    set "F1_NM=!E_DESC_%%K!"
                )
                if "!F1_OS!"=="1" (
                    set "SD_ANS="
                    set /p "SD_ANS= Set new #1 [!F1_NM!] as default boot OS too? [Y/N]: "
                    call :StripQuotes SD_ANS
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
call :FindEntryById "!FIRST_NEW!" FW1_EIX
if !FW1_EIX! GTR 0 (
    for %%K in (!FW1_EIX!) do (
        set "FW1_WE=!E_ISWINEFI_%%K!"
        set "FW1_NM=!E_DESC_%%K!"
    )
    if "!FW1_WE!"=="1" set "IS_WIN_1ST=1"
) else (
    set "FW1_NM=!FIRST_NEW!"
)
if "!IS_WIN_1ST!"=="0" (
    set "NW_ANS="
    set /p "NW_ANS= [WARN] New UEFI #1 is [!FW1_NM!], not Windows Boot Manager. Apply? [Y/N]: "
    call :StripQuotes NW_ANS
    if /i not "!NW_ANS!"=="Y" exit /b 1
)
call :ConfirmBitLockerRisk "Modify motherboard UEFI boot order"
if not "!BL_OK!"=="1" exit /b 1
if "!NVRAM_ONLY!"=="0" call :AutoBackup
call :SnapshotFw
call :RunBcdLive /set {fwbootmgr} displayorder !CSO_IDS!
if "!LAST_RC!"=="0" (
    echo [OK] UEFI firmware boot order updated.
    call :LoadBcdData
) else (
    echo [ERROR] Failed to update UEFI order:
    type "!CMD_OUT!"
)
pause
exit /b 0

rem ============================================================================
rem  DISKPART FIXED-COLUMN PARSER (WITH FALLBACK) & ESP MOUNT / UNMOUNT ENGINE
rem ============================================================================
:ScanDiskpartVolumes
for /l %%I in (1,1,40) do (
    set "DPV_NUM_%%I="
    set "DPV_LTR_%%I="
    set "DPV_LBL_%%I="
    set "DPV_FS_%%I="
)
set "DPV_COUNT=0"
set "DP_COL_READY=0"
set "DP_OFF1=0"
set "DP_LEN1=0"
set "DP_OFF2=0"
set "DP_LEN2=0"
set "DP_OFF3=0"
set "DP_LEN3=0"
set "DP_OFF4=0"
set "DP_LEN4=0"
if not exist "!DISKPART!" exit /b 1
(
    echo list volume
) >"!WORKDIR!\dp_vlist.txt"
"!DISKPART!" /s "!WORKDIR!\dp_vlist.txt" >"!WORKDIR!\dp_vout.txt" 2>&1
for /f usebackq^ delims^=^ eol^= %%L in ("!WORKDIR!\dp_vout.txt") do (
    set "DP_LN=%%L"
    call :ParseDiskpartVolLine
)
exit /b 0

:ParseDiskpartVolLine
if not defined DP_LN exit /b 0
if !DPV_COUNT! GEQ 40 exit /b 0

if "!DP_COL_READY!"=="0" if not "!DP_LN!"=="!DP_LN:----------=!" (
    call :ParseDiskpartDivider DP_LN
    exit /b 0
)

if not "!DP_COL_READY!"=="1" exit /b 0

set "C_VOL=!DP_LN:~%DP_OFF1%,%DP_LEN1%!"
set "C_LTR=!DP_LN:~%DP_OFF2%,%DP_LEN2%!"
set "C_LBL=!DP_LN:~%DP_OFF3%,%DP_LEN3%!"
set "C_FS=!DP_LN:~%DP_OFF4%,%DP_LEN4%!"

set "PV_NUM="
for /f "tokens=1,2" %%A in ("!C_VOL!") do set "PV_NUM=%%B"
if not defined PV_NUM exit /b 0
call :StripLeadingZeros PV_NUM
call :IsAllDigits "!PV_NUM!" VN_DIG
if not "!VN_DIG!"=="1" exit /b 0

set "PV_FS="
for /f "tokens=1" %%F in ("!C_FS!") do set "PV_FS=%%F"
set "IS_FAT=0"
if /i "!PV_FS!"=="FAT32" set "IS_FAT=1"
if /i "!PV_FS!"=="FAT16" set "IS_FAT=1"
if /i "!PV_FS!"=="FAT" set "IS_FAT=1"

set "PV_LTR="
set "PV_LBL="
if "!IS_FAT!"=="1" (
    for /f "tokens=1" %%D in ("!C_LTR!") do set "PV_LTR=%%D"
    call :TrimSpaces C_LBL PV_LBL
) else (
    rem Fallback for CJK labels that shift fixed column offsets in localized Windows
    set "LINE_HAS_FAT=0"
    if /i not "!DP_LN!"=="!DP_LN: FAT32 =!" (
        set "LINE_HAS_FAT=1"
        set "PV_FS=FAT32"
    ) else if /i not "!DP_LN!"=="!DP_LN: FAT16 =!" (
        set "LINE_HAS_FAT=1"
        set "PV_FS=FAT16"
    ) else if /i not "!DP_LN!"=="!DP_LN: FAT =!" (
        set "LINE_HAS_FAT=1"
        set "PV_FS=FAT"
    )
    if "!LINE_HAS_FAT!"=="0" exit /b 0
    for /f "tokens=1,2,3,4" %%A in ("!DP_LN!") do (
        set "FB_T3=%%C"
        set "FB_T4=%%D"
    )
    if defined FB_T3 (
        if "!FB_T3:~1,1!"=="" (
            set "PV_LTR=!FB_T3!"
            if /i not "!FB_T4!"=="!PV_FS!" set "PV_LBL=!FB_T4!"
        ) else if /i not "!FB_T3!"=="!PV_FS!" (
            set "PV_LBL=!FB_T3!"
        )
    )
)

if defined PV_LTR (
    if not "!PV_LTR:~1,1!"=="" set "PV_LTR="
    if /i "!PV_LTR!"=="X" exit /b 0
)
if defined PV_LBL (
    set "PV_LBL=!PV_LBL:"=!"
    set "PV_LBL=!PV_LBL:%%=!"
)

set /a DPV_COUNT+=1
set "DPV_NUM_!DPV_COUNT!=!PV_NUM!"
set "DPV_LTR_!DPV_COUNT!=!PV_LTR!"
set "DPV_LBL_!DPV_COUNT!=!PV_LBL!"
set "DPV_FS_!DPV_COUNT!=!PV_FS!"
exit /b 0

:ParseDiskpartDivider
set "DIV_S=!%~1!"
set "GRP=0"
set "IN_D=0"
set "CUR_ST=0"
set "CUR_LN=0"
for /l %%P in (0,1,95) do (
    set "CH=!DIV_S:~%%P,1!"
    if "!CH!"=="-" (
        if "!IN_D!"=="0" (
            set "IN_D=1"
            set /a GRP+=1
            set "CUR_ST=%%P"
            set "CUR_LN=1"
        ) else (
            set /a CUR_LN+=1
        )
    ) else (
        if "!IN_D!"=="1" (
            set "IN_D=0"
            if !GRP! EQU 1 (
                set "DP_OFF1=!CUR_ST!"
                set "DP_LEN1=!CUR_LN!"
            ) else if !GRP! EQU 2 (
                set "DP_OFF2=!CUR_ST!"
                set "DP_LEN2=!CUR_LN!"
            ) else if !GRP! EQU 3 (
                set "DP_OFF3=!CUR_ST!"
                set "DP_LEN3=!CUR_LN!"
            ) else if !GRP! EQU 4 (
                set "DP_OFF4=!CUR_ST!"
                set "DP_LEN4=!CUR_LN!"
                set "DP_COL_READY=1"
            )
        )
    )
)
exit /b 0

:TempMountVolume
set "TM_VOL=%~1"
set "%~2="
set "TMP_MNT_OK=0"
if not exist "!DISKPART!" (
    echo [ERROR] diskpart.exe not found.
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
                for /l %%W in (1,1,3) do (
                    if not exist "%%L:\" ping -n 2 127.0.0.1 >nul
                )
                if exist "%%L:\" (
                    set "TMP_MNT_ACTIVE=1"
                    set "TMP_MNT_VOL=!TM_VOL!"
                    set "TMP_MNT_LTR=%%L"
                    set "%~2=%%L:"
                    set "TMP_MNT_OK=1"
                    call :LogLine "[TempMount] Mounted Volume !TM_VOL! as %%L:"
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
    (
        echo select volume !TMP_MNT_VOL!
        echo remove letter=!TMP_MNT_LTR!
    ) >"!WORKDIR!\dp_tmpunm.txt"
    "!DISKPART!" /s "!WORKDIR!\dp_tmpunm.txt" >nul 2>&1
    call :LogLine "[TempMount] Unmounted Volume !TMP_MNT_VOL! (letter !TMP_MNT_LTR!:)"
)
set "TMP_MNT_ACTIVE=0"
set "TMP_MNT_VOL="
set "TMP_MNT_LTR="
exit /b 0

:MountSessionEsp
set "SM_VOL=%~1"
set "%~2="
set "SESS_MNT_OK=0"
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
                for /l %%W in (1,1,3) do (
                    if not exist "%%L:\" ping -n 2 127.0.0.1 >nul
                )
                if exist "%%L:\" (
                    set "AUTO_MOUNT_LIST=!AUTO_MOUNT_LIST! !SM_VOL!:%%L"
                    set "%~2=%%L:"
                    set "SESS_MNT_OK=1"
                    call :LogLine "[ESP] Session-mounted Volume !SM_VOL! as %%L:"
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

:SilentUnmountAllEsp
if not defined AUTO_MOUNT_LIST exit /b 0
for %%P in (!AUTO_MOUNT_LIST!) do (
    for /f "tokens=1,2 delims=:" %%V in ("%%P") do (
        (
            echo select volume %%V
            echo remove letter=%%W
        ) >"!WORKDIR!\dp_unm_all.txt"
        "!DISKPART!" /s "!WORKDIR!\dp_unm_all.txt" >nul 2>&1
        call :LogLine "[Cleanup] Unmounted session ESP Volume %%V (%%W:)"
    )
)
set "AUTO_MOUNT_LIST="
exit /b 0

:IsDriveLetterFree
set "IDLF_L=%~1"
set "%~2=1"
if exist "!IDLF_L!:\" (
    set "%~2=0"
    exit /b 0
)
if exist "!MOUNTVOL!" (
    "!MOUNTVOL!" !IDLF_L!:\ /L >nul 2>&1
    if not errorlevel 1 (
        set "%~2=0"
        exit /b 0
    )
)
exit /b 0

rem ============================================================================
rem  BANG-SAFE EFI FILE SCANNER, INPUT VALIDATION & STRING UTILITIES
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

:ValidateOutputFilePath
rem %1=source variable NAME, %2=output flag var (1/0)
set "VOF_VNAME=%~1"
set "%~2=0"

>"!WORKDIR!\vof_chk.txt" set !VOF_VNAME! 2>nul
"!FINDSTR!" /b /i /c:"!VOF_VNAME!=" "!WORKDIR!\vof_chk.txt" >"!WORKDIR!\vof_exact.txt" 2>nul
"!FINDSTR!" /c:"^!" "!WORKDIR!\vof_exact.txt" >nul 2>&1
if not errorlevel 1 (
    echo [ERROR] Output path cannot contain exclamation mark ^^!.
    exit /b 1
)

call :StripQuotes !VOF_VNAME!
set "VOF_IN=!%~1!"
if not defined VOF_IN (
    echo [ERROR] Output path cannot be empty.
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
    if !VOF_I! LSS 240 goto :VofWildLoop
)
if exist "!VOF_IN!\*" (
    echo [ERROR] Output path is an existing directory, not a file.
    exit /b 1
)
for %%P in ("!VOF_IN!") do set "VOF_DIR=%%~dpP"
if defined VOF_DIR if not exist "!VOF_DIR!" (
    echo [ERROR] Parent directory does not exist: "!VOF_DIR!"
    exit /b 1
)
if exist "!VOF_IN!" (
    set "OW_ANS="
    set /p "OW_ANS= File already exists [!VOF_IN!]. Overwrite? [Y/N]: "
    call :StripQuotes OW_ANS
    if /i not "!OW_ANS!"=="Y" exit /b 1
)
set "%~2=1"
exit /b 0

:ValidateEfiPath
set "VP_VNAME=%~1"
set "VP_DRV=%~2"
set "%~3="
set "VEFI_OK=0"

>"!WORKDIR!\vp_chk.txt" set !VP_VNAME! 2>nul
"!FINDSTR!" /b /i /c:"!VP_VNAME!=" "!WORKDIR!\vp_chk.txt" >"!WORKDIR!\vp_exact.txt" 2>nul
"!FINDSTR!" /c:"^!" "!WORKDIR!\vp_exact.txt" >nul 2>&1
if not errorlevel 1 (
    echo [ERROR] Path contains forbidden exclamation mark ^^!.
    exit /b 1
)

call :StripQuotes !VP_VNAME!
set "VP_IN=!%~1!"
if not defined VP_IN (
    echo [ERROR] .efi path cannot be empty.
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
    if !VP_I! LSS 240 goto :VpWildLoop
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

:SanitizeName
rem %1=source variable NAME (not value, so ! is not eaten at call boundary), %2=output var
set "SN_VNAME=%~1"
set "%~2="
set "SAN_OK=0"
>"!WORKDIR!\san_chk.txt" set !SN_VNAME! 2>nul
"!FINDSTR!" /b /i /c:"!SN_VNAME!=" "!WORKDIR!\san_chk.txt" >"!WORKDIR!\san_exact.txt" 2>nul
"!FINDSTR!" /c:"^!" "!WORKDIR!\san_exact.txt" >nul 2>&1
if not errorlevel 1 (
    echo [ERROR] Name cannot contain exclamation mark ^^!.
    exit /b 1
)
set "SN_IN=!%~1!"
if not defined SN_IN (
    echo [ERROR] Name cannot be empty.
    exit /b 1
)
set "SN_A=!SN_IN:"=X!"
set "SN_B=!SN_IN:"=Y!"
if not "!SN_A!"=="!SN_B!" (
    echo [ERROR] Name cannot contain double quotes.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:&=!" (
    echo [ERROR] Name cannot contain ^&.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:|=!" (
    echo [ERROR] Name cannot contain ^|.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:<=!" (
    echo [ERROR] Name cannot contain ^<.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:>=!" (
    echo [ERROR] Name cannot contain ^>.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:^=!" (
    echo [ERROR] Name cannot contain ^^.
    exit /b 1
)
if not "!SN_IN!"=="!SN_IN:%%=!" (
    echo [ERROR] Name cannot contain %%.
    exit /b 1
)
call :TrimSpaces SN_IN SN_TRIM
if not defined SN_TRIM (
    echo [ERROR] Name cannot be empty.
    exit /b 1
)
set "%~2=!SN_TRIM!"
set "SAN_OK=1"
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
set "CA_VALID=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 _-./\:+#$@[]{}()',~"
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
for %%P in (!PROTECTED_IDS!) do (
    if /i "%%P"=="!IPG_ID!" (
        set "%~2=1"
        exit /b 0
    )
)
exit /b 0

:IsNonRenameableGuid
set "INR_ID=%~1"
set "%~2=0"
for %%N in (!NONRENAME_IDS!) do (
    if /i "%%N"=="!INR_ID!" (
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
set "FEI_ID=%~1"
set "%~2=0"
for /l %%I in (1,1,!E_COUNT!) do (
    if /i "!E_ID_%%I!"=="!FEI_ID!" (
        set "%~2=%%I"
        exit /b 0
    )
)
exit /b 0

rem ============================================================================
rem  CLEANUP & EXIT (Auto-unmounts any ESP letters mounted during session)
rem ============================================================================
:CleanupAndExit
call :TempUnmountVolume
call :SilentUnmountAllEsp
if exist "!WORKDIR!" rmdir /s /q "!WORKDIR!" >nul 2>&1
endlocal
exit /b 0
