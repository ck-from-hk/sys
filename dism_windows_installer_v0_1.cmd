@echo off
setlocal EnableExtensions EnableDelayedExpansion

:: ============================================================================
:: DISM Windows Installer v0.1
:: Project URL: www.github.com/ck-from-hk/sys
:: Pure ASCII Batch Core + Tail UTF-8 Language Pack \[EN / TC / SC]
:: Features: Auto Read-Only Mode \[NoAdmin / Manual Dry-Run], One-Click Copy,
::           Command Dock \[1.\[NoAdmin] aligned], DiskPart, DISM, OOBE, WTG
:: ============================================================================
set "APP\_VER=0.1"
set "APP\_URL=www.github.com/ck-from-hk/sys"

:: Capture original console code page for clean restore on exit / EN switch
set "ORIG\_CP=437"
for /f "tokens=\*" %%C in ('chcp 2^>nul') do (
for %%W in (%%C) do set "ORIG\_CP=%%W"
)
set "ORIG\_CP=!ORIG\_CP:.=!"
set "CP\_CHANGED=0"

:: Default language: English \[EN] - press \[L] anytime to switch to TC / SC
set "CUR\_LANG=EN"
call :LOAD\_LANG
title !L\_APP\_TITLE! - !APP\_URL!

:: Detect WinPE vs Installed Windows, and Admin privilege
set "IS\_WINPE=0"
reg query "HKLM\\SYSTEM\\CurrentControlSet\\Control\\MiniNT" >nul 2>\&1
if not errorlevel 1 set "IS\_WINPE=1"

set "IS\_ADMIN=1"
set "READ\_ONLY=0"
if "%IS\_WINPE%"=="0" (
fltmc >nul 2>\&1
if errorlevel 1 (
set "IS\_ADMIN=0"
set "READ\_ONLY=1"
)
)

:: Ensure writable TEMP directory \[fallback to %SystemRoot%\\Temp if read-only]
if not defined TEMP set "TEMP=%SystemRoot%\\Temp"
if not exist "%TEMP%" mkdir "%TEMP%" >nul 2>\&1
(echo. > "%TEMP%.\_dism\_ttest.tmp") 2>nul \&\& (
del /f /q "%TEMP%.\_dism\_ttest.tmp" >nul 2>\&1
) || (
set "TEMP=%SystemRoot%\\Temp"
if not exist "!TEMP!" mkdir "!TEMP!" >nul 2>\&1
)
set "DP\_SCRIPT=!TEMP!\\dism\_dp\_tmp.txt"
set "APPX\_TMP=!TEMP!\\dism\_appx\_tmp.txt"
set "CLIP\_TMP=!TEMP!\\dism\_clip\_tmp.txt"

:: Check clip.exe availability \[absent in standard WinPE]
set "HAS\_CLIP=0"
if exist "%SystemRoot%\\System32\\clip.exe" set "HAS\_CLIP=1"

:: Determine writable base directory \[script folder preferred, else TEMP]
set "WORK\_BASE=!TEMP!"
(echo. > "%\~dp0.\_dism\_wtest.tmp") 2>nul \&\& (
del /f /q "%\~dp0.\_dism\_wtest.tmp" >nul 2>\&1
set "WORK\_BASE=%\~dp0"
if "!WORK\_BASE:\~-1!"=="" set "WORK\_BASE=!WORK\_BASE:\~0,-1!"
)
set "LOG\_FILE=!WORK\_BASE!\\DismWinInstaller.log"
set "EXPORT\_FILE=!WORK\_BASE!\\DismWinInstaller\_Plan.cmd"

set "HAS\_BDE=0"
if exist "%SystemRoot%\\System32\\manage-bde.exe" set "HAS\_BDE=1"

:: Default settings
set "IMG\_PATH="
set "IMG\_SRC\_NOTE="
set "AUTO\_CNT=0"
set "AUTO\_DRVS="
set "WIM\_INDEX="
set "TARGET\_DRV="
set "BOOT\_DRV=AUTO"
set "FW\_MODE=ALL"
set "DO\_BCD=Y"
set "KEEP\_DEF=N"
set "USE\_COMPACT=N"
set "USE\_VERIFY=N"
set "NO\_BITLOCKER=Y"
set "SKIP\_OOBE=Y"
set "OOBE\_MODE=PROMPT"
set "OOBE\_USER=User"
set "OOBE\_PASS="
set "OOBE\_ARCH=AUTO"
set "OOBE\_COMPNAME="
set "OOBE\_FIRSTLOGON="
set "NO\_ADS=N"
set "DEBLOAT\_APPX=N"
set "WTG\_MODE=N"
set "WTG\_SAN\_SHIELD=Y"
set "SHOW\_CMD\_DOCK=Y"
set "DRV\_DIR="
set "DRV\_UNSIGNED=N"
set "SEVENZ="
set "BCD\_STORE="
set "LOCKED\_HIVES="
set "CLIP\_MSG="

:: Initialize 4-slot Command Dock ring buffer \[7-char tag width: 1.\[NoAdmin] ]
set "CH\_1="
set "CR\_1=-------"
set "CH\_2="
set "CR\_2=-------"
set "CH\_3="
set "CR\_3=-------"
set "CH\_4="
set "CR\_4=-------"

set "BLOAT\_LIST=Clipchamp.Clipchamp Microsoft.BingNews Microsoft.BingWeather Microsoft.BingSearch Microsoft.GamingApp Microsoft.GetHelp Microsoft.Getstarted Microsoft.MicrosoftOfficeHub Microsoft.MicrosoftSolitaireCollection Microsoft.People Microsoft.PowerAutomateDesktop Microsoft.Todos Microsoft.WindowsFeedbackHub Microsoft.WindowsMaps Microsoft.XboxApp Microsoft.XboxGamingOverlay Microsoft.XboxIdentityProvider Microsoft.XboxSpeechToTextOverlay Microsoft.Xbox.TCUI Microsoft.YourPhone Microsoft.ZuneMusic Microsoft.ZuneVideo Microsoft.549981C3F5F10 MicrosoftCorporationII.QuickAssist MicrosoftTeams MSTeams Microsoft.Copilot Microsoft.OutlookForWindows Microsoft.WindowsCommunicationsApps Microsoft.SkypeApp Microsoft.MixedReality.Portal Microsoft.3DViewer Microsoft.Microsoft3DViewer Microsoft.Wallet"

call :AUTO\_DETECT\_IMG
call :FIND\_7Z
call :UPDATE\_TITLE

:: ============================================================================
:: MAIN MENU \[With Bottom 1/4 Command Dock + One-Click Copy]
:: ============================================================================
:MAIN\_MENU
call :BUILD\_INSTALL\_CMDS
cls
echo ============================================================================
if "%IS\_WINPE%"=="1" (
if "!READ\_ONLY!"=="1" (
echo   !L\_APP\_TITLE!  \[!L\_MODE\_PE! ^| DRY-RUN ^| !CUR\_LANG!]
) else (
echo   !L\_APP\_TITLE!  \[!L\_MODE\_PE! ^| !CUR\_LANG!]  !APP\_URL!
)
) else (
if "!IS\_ADMIN!"=="0" (
echo   !L\_APP\_TITLE!  \[NO ADMIN: READ-ONLY ^| !CUR\_LANG!]  !APP\_URL!
) else if "!READ\_ONLY!"=="1" (
echo   !L\_APP\_TITLE!  \[!L\_MODE\_WIN! ^| DRY-RUN ^| !CUR\_LANG!]
) else (
echo   !L\_APP\_TITLE!  \[!L\_MODE\_WIN! ^| !CUR\_LANG!]  !APP\_URL!
)
)
echo ============================================================================
if defined IMG\_PATH (
if defined IMG\_SRC\_NOTE (
echo   1. !L\_S\_IMG! : !IMG\_PATH! \[!IMG\_SRC\_NOTE!]
) else (
echo   1. !L\_S\_IMG! : !IMG\_PATH!
)
if !AUTO\_CNT! GTR 1 (
echo                 \[!L\_FOUND\_MULTI! !AUTO\_CNT! - !AUTO\_DRVS!]
)
) else (
echo   1. !L\_S\_IMG! : \[!L\_NOT\_SET!]
)
echo   2. !L\_S\_IDX! : Index !WIM\_INDEX!  ^|  !L\_S\_TGT! : !TARGET\_DRV!
if "!DO\_BCD!"=="Y" (
echo   3. !L\_S\_BCD! : ON \[Boot: !BOOT\_DRV! / FW: !FW\_MODE! / KeepDef: !KEEP\_DEF!]
) else (
echo   3. !L\_S\_BCD! : OFF
)
if "!NO\_BITLOCKER!"=="Y" (set "BL\_TAG=OFF") else (set "BL\_TAG=OS")
echo   4. !L\_S\_OPT! : Compact \[!USE\_COMPACT!] ^| Verify \[!USE\_VERIFY!] ^| AutoBL \[!BL\_TAG!] ^| OOBE \[!SKIP\_OOBE!/!OOBE\_MODE!] ^| RO \[!READ\_ONLY!]
echo   5. !L\_S\_TWK! : NoAds/Tel \[!NO\_ADS!] ^| DebloatAppx \[!DEBLOAT\_APPX!] ^| WTG \[!WTG\_MODE! / SAN:!WTG\_SAN\_SHIELD!]
if defined DRV\_DIR (
echo   6. !L\_S\_DRV! : !DRV\_DIR! \[ForceUnsigned: !DRV\_UNSIGNED!]
) else (
echo   6. !L\_S\_DRV! : \[None]
)
echo ----------------------------------------------------------------------------
echo   \[1] !L\_M1!
echo   \[2] !L\_M2!
echo   \[3] !L\_M3!
echo   \[4] !L\_M4!
echo   \[5] !L\_M5!
echo   \[6] !L\_M6!
echo   \[7] !L\_M7!
echo   \[8] !L\_M8!
echo   \[O] !L\_MO!
echo   \[W] !L\_MW!
echo   \[I] !L\_MI!
echo   \[L] !L\_ML! \[!CUR\_LANG!]   ^|   \[C] !L\_MC!
echo   \[9] !L\_M9!
echo   \[0] !L\_M0!
if "!SHOW\_CMD\_DOCK!"=="Y" call :DRAW\_CMD\_DOCK
if defined CLIP\_MSG (
echo   !CLIP\_MSG!
set "CLIP\_MSG="
)
echo ============================================================================
set "MENU\_SEL="
set /p "MENU\_SEL=!L\_P\_OPT! "
call :CLEAN\_INPUT MENU\_SEL

if "!MENU\_SEL!"=="1" goto :OPT\_SELECT\_IMG
if "!MENU\_SEL!"=="2" goto :OPT\_SELECT\_INDEX
if "!MENU\_SEL!"=="3" goto :OPT\_DISKPART\_MENU
if "!MENU\_SEL!"=="4" goto :OPT\_TARGET\_BOOT
if "!MENU\_SEL!"=="5" goto :OPT\_DRIVER\_MENU
if "!MENU\_SEL!"=="6" goto :OPT\_BCD\_MENU
if "!MENU\_SEL!"=="7" goto :OPT\_BITLOCKER\_MENU
if "!MENU\_SEL!"=="8" goto :OPT\_OOBE\_MENU
if /i "!MENU\_SEL!"=="O" goto :OPT\_OPTIMIZE\_MENU
if /i "!MENU\_SEL!"=="W" goto :OPT\_WTG\_MENU
if /i "!MENU\_SEL!"=="I" goto :OPT\_EXTRACT\_ISO
if /i "!MENU\_SEL!"=="L" goto :OPT\_SWITCH\_LANG
if /i "!MENU\_SEL!"=="C" (
call :COPY\_PIPELINE\_CMDS
goto :MAIN\_MENU
)
if /i "!MENU\_SEL!"=="C1" (call :COPY\_SLOT 1 \& goto :MAIN\_MENU)
if /i "!MENU\_SEL!"=="C2" (call :COPY\_SLOT 2 \& goto :MAIN\_MENU)
if /i "!MENU\_SEL!"=="C3" (call :COPY\_SLOT 3 \& goto :MAIN\_MENU)
if /i "!MENU\_SEL!"=="C4" (call :COPY\_SLOT 4 \& goto :MAIN\_MENU)
if "!MENU\_SEL!"=="9" goto :OPT\_RUN\_INSTALL
if "!MENU\_SEL!"=="0" (
call :RESTORE\_CP
exit /b 0
)
goto :MAIN\_MENU

:: ============================================================================
:: \[L] Switch Language \[EN / TC / SC]
:: ============================================================================
:OPT\_SWITCH\_LANG
cls
echo ============================================================================
echo  \[L] !L\_ML!
echo ============================================================================
echo   \[1] English \[EN - Default, Pure ASCII, works in all WinPE]
echo   \[2] Traditional Chinese \[TC - UTF-8]
echo   \[3] Simplified Chinese \[SC - UTF-8]
echo   \[0] !L\_BACK!
echo ----------------------------------------------------------------------------
if "%IS\_WINPE%"=="1" if not "!ORIG\_CP!"=="950" if not "!ORIG\_CP!"=="936" (
echo   \[NOTE] Non-Chinese WinPE \[CP !ORIG\_CP!] may lack CJK fonts \[square boxes].
echo          Press \[L] then \[1] anytime to return to English.
)
set "LG\_SEL="
set /p "LG\_SEL=!L\_P\_OPT! "
call :CLEAN\_INPUT LG\_SEL
if "!LG\_SEL!"=="1" (set "CUR\_LANG=EN" \& call :LOAD\_LANG \& call :UPDATE\_TITLE)
if "!LG\_SEL!"=="2" (set "CUR\_LANG=TC" \& call :LOAD\_LANG \& call :UPDATE\_TITLE)
if "!LG\_SEL!"=="3" (set "CUR\_LANG=SC" \& call :LOAD\_LANG \& call :UPDATE\_TITLE)
goto :MAIN\_MENU

:: ============================================================================
:: \[1] Scan or Select Image File
:: ============================================================================
:OPT\_SELECT\_IMG
cls
echo ============================================================================
echo  \[1] !L\_M1!
echo ============================================================================
echo !L\_SCAN\_MSG!
echo.
set "SCAN\_CNT=0"
for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z X) do (
if exist "%%D:" (
for %%P in (
"%%D:\\sources\\install.wim"
"%%D:\\sources\\install.esd"
"%%D:\\sources\\install.swm"
"%%D:\\ExtractedWIM\\install.wim"
"%%D:\\ExtractedWIM\\install.esd"
"%%D:\\ExtractedWIM\\install.swm"
) do (
if exist "%%\~P" (
set /a SCAN\_CNT+=1
set "SCAN\_!SCAN\_CNT!=%%\~P"
echo   \[!SCAN\_CNT!] %%\~P
)
)
)
)
if "!SCAN\_CNT!"=="0" echo   \[!L\_NO\_IMG\_FOUND!]
echo.
echo !L\_P\_IMG\_HINT!
set "IN\_IMG="
set /p "IN\_IMG=!L\_P\_PATH! "
call :CLEAN\_INPUT IN\_IMG
if not defined IN\_IMG goto :MAIN\_MENU

set "MATCHED\_SCAN="
for /L %%N in (1,1,!SCAN\_CNT!) do (
if "!IN\_IMG!"=="%%N" set "MATCHED\_SCAN=!SCAN\_%%N!"
)

if defined MATCHED\_SCAN (
set "IMG\_PATH=!MATCHED\_SCAN!"
set "IMG\_SRC\_NOTE=Media"
set "AUTO\_CNT=0"
set "AUTO\_DRVS="
) else (
if not exist "!IN\_IMG!" (
if "!READ\_ONLY!"=="1" (
echo \[READ-ONLY] !L\_RO\_ALLOW\_PATH!
set "IMG\_PATH=!IN\_IMG!"
set "IMG\_SRC\_NOTE=Virtual"
set "AUTO\_CNT=0"
set "AUTO\_DRVS="
) else (
echo !L\_ERR\_NOTFOUND! "!IN\_IMG!"
pause
goto :OPT\_SELECT\_IMG
)
) else (
set "IMG\_PATH=!IN\_IMG!"
set "IMG\_SRC\_NOTE=Manual"
set "AUTO\_CNT=0"
set "AUTO\_DRVS="
)
)
set "WIM\_INDEX="
call :WARN\_IF\_SWM\_SUBFILE "!IMG\_PATH!"
echo \[OK] !IMG\_PATH!
pause
goto :OPT\_SELECT\_INDEX

:: ============================================================================
:: \[2] Query WIM/ESD Editions and Select Index
:: ============================================================================
:OPT\_SELECT\_INDEX
cls
echo ============================================================================
echo  \[2] !L\_M2!
echo ============================================================================
if not defined IMG\_PATH (
echo !L\_ERR\_NOIMG!
pause
goto :MAIN\_MENU
)
echo !L\_S\_IMG!: "!IMG\_PATH!"
echo ----------------------------------------------------------------------------
set "\_RUN\_CMD=dism /Get-WimInfo /WimFile:"!IMG\_PATH!""
if "!READ\_ONLY!"=="1" (
call :EXEC\_VAR \_RUN\_CMD
echo \[READ-ONLY] !L\_RO\_MANUAL\_IDX!
) else (
call :EXEC\_VAR \_RUN\_CMD
if not "!\_EXEC\_RC!"=="0" (
echo.
echo !L\_ERR\_DISM\_READ!
pause
goto :MAIN\_MENU
)
)
echo ----------------------------------------------------------------------------
set "IN\_IDX="
set /p "IN\_IDX=!L\_P\_INDEX! "
call :CLEAN\_INPUT IN\_IDX
if not defined IN\_IDX goto :MAIN\_MENU
call :IS\_NUM IN\_IDX \_IDX\_OK
if "!\_IDX\_OK!"=="0" (
echo !L\_ERR\_NUM!
pause
goto :OPT\_SELECT\_INDEX
)
set "WIM\_INDEX=!IN\_IDX!"
goto :MAIN\_MENU

:: ============================================================================
:: \[3] DiskPart Disk Management Submenu \[Script Preview + One-Click Copy]
:: ============================================================================
:OPT\_DISKPART\_MENU
cls
echo ============================================================================
echo  \[3] !L\_M3!
echo ============================================================================
call :RUN\_DP OVERVIEW
echo ============================================================================
echo   \[1] !L\_DP1!
echo   \[2] !L\_DP2!
echo   \[3] !L\_DP3!
echo   \[4] !L\_DP4!
echo   \[5] !L\_DP5!
echo   \[6] !L\_DP6!
echo   \[7] !L\_DP7!
echo   \[0] !L\_BACK!
echo ============================================================================
set "DP\_SEL="
set /p "DP\_SEL=!L\_P\_OPT! "
call :CLEAN\_INPUT DP\_SEL

if "!DP\_SEL!"=="1" goto :DP\_LIST\_PARTS
if "!DP\_SEL!"=="2" goto :DP\_AUTO\_UEFI
if "!DP\_SEL!"=="3" goto :DP\_AUTO\_MBR
if "!DP\_SEL!"=="4" goto :DP\_FORMAT\_VOL
if "!DP\_SEL!"=="5" goto :DP\_ASSIGN\_EFI
if "!DP\_SEL!"=="6" goto :DP\_REMOVE\_LTR
if "!DP\_SEL!"=="7" (
if "!READ\_ONLY!"=="1" (
echo \[READ-ONLY] !L\_RO\_BLOCKED!
pause
) else (
start "DiskPart" cmd /k diskpart
)
goto :OPT\_DISKPART\_MENU
)
if "!DP\_SEL!"=="0" goto :MAIN\_MENU
goto :OPT\_DISKPART\_MENU

:DP\_LIST\_PARTS
echo.
set "DP\_D="
set /p "DP\_D=!L\_P\_DISKNUM! "
call :CLEAN\_INPUT DP\_D
if not defined DP\_D goto :OPT\_DISKPART\_MENU
call :IS\_NUM DP\_D \_D\_OK
if "!\_D\_OK!"=="0" (echo !L\_ERR\_NUM! \& pause \& goto :OPT\_DISKPART\_MENU)
echo ----------------------------------------------------------------------------
set "\_DP\_SUM=diskpart^> select disk !DP\_D! ; detail disk ; list partition"
call :ANNOUNCE\_CMD \_DP\_SUM
if "!IS\_ADMIN!"=="1" call :RUN\_DP PARTS !DP\_D!
call :FINISH\_CMD \_DP\_SUM 0
echo ----------------------------------------------------------------------------
pause
goto :OPT\_DISKPART\_MENU

:DP\_AUTO\_UEFI
cls
echo ============================================================================
echo  !L\_WARN\_WIPE!
echo ============================================================================
call :RUN\_DP OVERVIEW
echo ----------------------------------------------------------------------------
set "DP\_D="
set /p "DP\_D=!L\_P\_DISKNUM! "
call :CLEAN\_INPUT DP\_D
if not defined DP\_D goto :OPT\_DISKPART\_MENU
call :IS\_NUM DP\_D \_D\_OK
if "!\_D\_OK!"=="0" (echo !L\_ERR\_NUM! \& pause \& goto :OPT\_DISKPART\_MENU)

if "!IS\_ADMIN!"=="1" (
echo.
echo --- Current Details and Partitions on Disk !DP\_D! ---
call :RUN\_DP PARTS !DP\_D!
echo ----------------------------------------------------------------------------
if "%IS\_WINPE%"=="0" echo !L\_WARN\_NOT\_OSDISK! \[Active OS: %SystemDrive%]
echo.
)

set "EFI\_LTR=S"
set "WIN\_LTR=W"
set "IN\_EL="
set /p "IN\_EL=!L\_P\_EFILTR! \[S]: "
call :CLEAN\_INPUT IN\_EL
if defined IN\_EL set "EFI\_LTR=!IN\_EL!"
set "IN\_WL="
set /p "IN\_WL=!L\_P\_WINLTR! \[W]: "
call :CLEAN\_INPUT IN\_WL
if defined IN\_WL set "WIN\_LTR=!IN\_WL!"

call :NORM\_LETTER EFI\_LTR
call :NORM\_LETTER WIN\_LTR
if not defined EFI\_LTR (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_DISKPART\_MENU)
if not defined WIN\_LTR (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_DISKPART\_MENU)
if "%IS\_WINPE%"=="1" if /i "!EFI\_LTR!"=="X" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_DISKPART\_MENU)
if "%IS\_WINPE%"=="1" if /i "!WIN\_LTR!"=="X" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_DISKPART\_MENU)
if /i "!EFI\_LTR!"=="!WIN\_LTR!" (echo !L\_ERR\_SAME\_LTR! \& pause \& goto :OPT\_DISKPART\_MENU)

if "!READ\_ONLY!"=="0" (
call :IS\_LETTER\_USED !EFI\_LTR! \_USED\_E
if "!\_USED\_E!"=="1" (echo !L\_ERR\_USED! !EFI\_LTR!: \& pause \& goto :OPT\_DISKPART\_MENU)
call :IS\_LETTER\_USED !WIN\_LTR! \_USED\_W
if "!\_USED\_W!"=="1" (echo !L\_ERR\_USED! !WIN\_LTR!: \& pause \& goto :OPT\_DISKPART\_MENU)
)

(
echo select disk !DP\_D!
echo clean
echo convert gpt
echo create partition efi size=260
echo format quick fs=fat32 label="System"
echo assign letter=!EFI\_LTR!
echo create partition msr size=16
echo create partition primary
echo format quick fs=ntfs label="Windows"
echo assign letter=!WIN\_LTR!
echo list volume
echo exit
) > "!DP\_SCRIPT!"

:DP\_UEFI\_PROMPT
echo.
echo --- \[!L\_PREV\_HDR!] DiskPart Script for Disk !DP\_D! ---
for /f "usebackq delims=" %%L in ("!DP\_SCRIPT!") do echo   diskpart^> %%L
echo ----------------------------------------------------------------------------
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
set "\_DP\_SUM=diskpart^> disk !DP\_D! ; clean ; gpt ; efi(260M !EFI\_LTR!:) ; win(!WIN\_LTR!:)"

if "!READ\_ONLY!"=="1" (
set "DP\_CONF="
set /p "DP\_CONF=\[READ-ONLY] C=Copy script | A=Apply letters to settings | Enter=Back: "
call :CLEAN\_INPUT DP\_CONF
if /i "!DP\_CONF!"=="C" (
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart UEFI Script"
goto :DP\_UEFI\_PROMPT
)
if /i "!DP\_CONF!"=="A" (
call :ANNOUNCE\_CMD \_DP\_SUM
call :FINISH\_CMD \_DP\_SUM 0
set "TARGET\_DRV=!WIN\_LTR!:"
set "BOOT\_DRV=!EFI\_LTR!:"
set "FW\_MODE=UEFI"
set "DO\_BCD=Y"
set "KEEP\_DEF=N"
set "WTG\_MODE=N"
set "BCD\_STORE="
echo \[READ-ONLY] Applied Target=!TARGET\_DRV! Boot=!BOOT\_DRV! \[UEFI] to settings.
pause
)
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :OPT\_DISKPART\_MENU
)

set "DP\_CONF="
set /p "DP\_CONF=Type CLEAN!DP\_D! to run, or C to copy script \[empty cancels]: "
call :CLEAN\_INPUT DP\_CONF
if /i "!DP\_CONF!"=="C" (
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart UEFI Script"
goto :DP\_UEFI\_PROMPT
)
if /i not "!DP\_CONF!"=="CLEAN!DP\_D!" (
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :OPT\_DISKPART\_MENU
)

call :ANNOUNCE\_CMD \_DP\_SUM
echo.
diskpart /s "!DP\_SCRIPT!"
set "DP\_RC=!ERRORLEVEL!"
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
call :FINISH\_CMD \_DP\_SUM !DP\_RC!

if "!DP\_RC!"=="0" (
set "TARGET\_DRV=!WIN\_LTR!:"
set "BOOT\_DRV=!EFI\_LTR!:"
set "FW\_MODE=UEFI"
set "DO\_BCD=Y"
set "KEEP\_DEF=N"
set "WTG\_MODE=N"
set "BCD\_STORE="
echo.
echo \[OK] Target=!TARGET\_DRV! Boot=!BOOT\_DRV! \[UEFI]
) else (
echo.
echo \[ERROR] DiskPart Code !DP\_RC!
)
pause
goto :OPT\_DISKPART\_MENU

:DP\_AUTO\_MBR
cls
echo ============================================================================
echo  !L\_WARN\_WIPE!
echo ============================================================================
call :RUN\_DP OVERVIEW
echo ----------------------------------------------------------------------------
set "DP\_D="
set /p "DP\_D=!L\_P\_DISKNUM! "
call :CLEAN\_INPUT DP\_D
if not defined DP\_D goto :OPT\_DISKPART\_MENU
call :IS\_NUM DP\_D \_D\_OK
if "!\_D\_OK!"=="0" (echo !L\_ERR\_NUM! \& pause \& goto :OPT\_DISKPART\_MENU)

if "!IS\_ADMIN!"=="1" (
echo.
echo --- Current Details and Partitions on Disk !DP\_D! ---
call :RUN\_DP PARTS !DP\_D!
echo ----------------------------------------------------------------------------
if "%IS\_WINPE%"=="0" echo !L\_WARN\_NOT\_OSDISK! \[Active OS: %SystemDrive%]
echo.
)

set "WIN\_LTR=W"
set "IN\_WL="
set /p "IN\_WL=!L\_P\_WINLTR! \[W]: "
call :CLEAN\_INPUT IN\_WL
if defined IN\_WL set "WIN\_LTR=!IN\_WL!"
call :NORM\_LETTER WIN\_LTR
if not defined WIN\_LTR (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_DISKPART\_MENU)
if "%IS\_WINPE%"=="1" if /i "!WIN\_LTR!"=="X" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_DISKPART\_MENU)

if "!READ\_ONLY!"=="0" (
call :IS\_LETTER\_USED !WIN\_LTR! \_USED\_W
if "!\_USED\_W!"=="1" (echo !L\_ERR\_USED! !WIN\_LTR!: \& pause \& goto :OPT\_DISKPART\_MENU)
)

(
echo select disk !DP\_D!
echo clean
echo convert mbr
echo create partition primary
echo format quick fs=ntfs label="Windows"
echo active
echo assign letter=!WIN\_LTR!
echo list volume
echo exit
) > "!DP\_SCRIPT!"

:DP\_MBR\_PROMPT
echo.
echo --- \[!L\_PREV\_HDR!] DiskPart Script for Disk !DP\_D! ---
for /f "usebackq delims=" %%L in ("!DP\_SCRIPT!") do echo   diskpart^> %%L
echo ----------------------------------------------------------------------------
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
set "\_DP\_SUM=diskpart^> disk !DP\_D! ; clean ; mbr ; primary active(!WIN\_LTR!:)"

if "!READ\_ONLY!"=="1" (
set "DP\_CONF="
set /p "DP\_CONF=\[READ-ONLY] C=Copy script | A=Apply letter to settings | Enter=Back: "
call :CLEAN\_INPUT DP\_CONF
if /i "!DP\_CONF!"=="C" (
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart MBR Script"
goto :DP\_MBR\_PROMPT
)
if /i "!DP\_CONF!"=="A" (
call :ANNOUNCE\_CMD \_DP\_SUM
call :FINISH\_CMD \_DP\_SUM 0
set "TARGET\_DRV=!WIN\_LTR!:"
set "BOOT\_DRV=!WIN\_LTR!:"
set "FW\_MODE=BIOS"
set "DO\_BCD=Y"
set "KEEP\_DEF=N"
set "WTG\_MODE=N"
set "BCD\_STORE="
echo \[READ-ONLY] Applied Target=!TARGET\_DRV! Boot=!BOOT\_DRV! \[BIOS] to settings.
pause
)
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :OPT\_DISKPART\_MENU
)

set "DP\_CONF="
set /p "DP\_CONF=Type CLEAN!DP\_D! to run, or C to copy script \[empty cancels]: "
call :CLEAN\_INPUT DP\_CONF
if /i "!DP\_CONF!"=="C" (
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart MBR Script"
goto :DP\_MBR\_PROMPT
)
if /i not "!DP\_CONF!"=="CLEAN!DP\_D!" (
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :OPT\_DISKPART\_MENU
)

call :ANNOUNCE\_CMD \_DP\_SUM
echo.
diskpart /s "!DP\_SCRIPT!"
set "DP\_RC=!ERRORLEVEL!"
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
call :FINISH\_CMD \_DP\_SUM !DP\_RC!

if "!DP\_RC!"=="0" (
set "TARGET\_DRV=!WIN\_LTR!:"
set "BOOT\_DRV=!WIN\_LTR!:"
set "FW\_MODE=BIOS"
set "DO\_BCD=Y"
set "KEEP\_DEF=N"
set "WTG\_MODE=N"
set "BCD\_STORE="
echo.
echo \[OK] Target=!TARGET\_DRV! Boot=!BOOT\_DRV! \[BIOS]
) else (
echo.
echo \[ERROR] DiskPart Code !DP\_RC!
)
pause
goto :OPT\_DISKPART\_MENU

:DP\_FORMAT\_VOL
cls
echo ============================================================================
echo  \[3-4] !L\_DP4!
echo ============================================================================
call :RUN\_DP VOL
echo ----------------------------------------------------------------------------
set "DP\_V="
set /p "DP\_V=!L\_P\_VOLNUM! "
call :CLEAN\_INPUT DP\_V
if not defined DP\_V goto :OPT\_DISKPART\_MENU
call :IS\_NUM DP\_V \_V\_OK
if "!\_V\_OK!"=="0" (echo !L\_ERR\_NUM! \& pause \& goto :OPT\_DISKPART\_MENU)

if "!IS\_ADMIN!"=="1" (
echo.
call :RUN\_DP VDETAIL !DP\_V!
echo ----------------------------------------------------------------------------
)
if defined IMG\_PATH echo \[CHECK] Image Drive: !IMG\_PATH:\~0,2!
if "%IS\_WINPE%"=="0" echo \[CHECK] Active OS: %SystemDrive%
echo.

set "FMT\_LBL=Windows"
set "IN\_LBL="
set /p "IN\_LBL=Volume label \[A-Z 0-9 \_ -, NONE for blank, Enter=Windows]: "
call :CLEAN\_INPUT IN\_LBL
if /i "!IN\_LBL!"=="NONE" (
set "FMT\_LBL="
) else if defined IN\_LBL (
call :IS\_SAFE\_LABEL IN\_LBL \_LBL\_OK
if "!\_LBL\_OK!"=="1" (
set "FMT\_LBL=!IN\_LBL!"
) else (
echo \[ERROR] Invalid label characters \[use A-Z, 0-9, \_, -, space, max 32 chars].
pause
goto :OPT\_DISKPART\_MENU
)
)

(
echo select volume !DP\_V!
if defined FMT\_LBL (
echo format quick fs=ntfs label="!FMT\_LBL!"
) else (
echo format quick fs=ntfs
)
echo exit
) > "!DP\_SCRIPT!"

:DP\_FMT\_PROMPT
echo.
echo --- \[!L\_PREV\_HDR!] DiskPart Script ---
for /f "usebackq delims=" %%L in ("!DP\_SCRIPT!") do echo   diskpart^> %%L
echo ----------------------------------------------------------------------------
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
set "\_DP\_SUM=diskpart^> select volume !DP\_V! ; format quick fs=ntfs"
if defined FMT\_LBL set "\_DP\_SUM=!\_DP\_SUM! label="!FMT\_LBL!""

if "!READ\_ONLY!"=="1" (
set "DP\_CONF="
set /p "DP\_CONF=\[READ-ONLY] C=Copy script | Enter=Back: "
call :CLEAN\_INPUT DP\_CONF
if /i "!DP\_CONF!"=="C" (
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart Format Script"
goto :DP\_FMT\_PROMPT
)
call :ANNOUNCE\_CMD \_DP\_SUM
call :FINISH\_CMD \_DP\_SUM 0
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :OPT\_DISKPART\_MENU
)

set "DP\_CONF="
set /p "DP\_CONF=Type FORMAT!DP\_V! to run, or C to copy script \[empty cancels]: "
call :CLEAN\_INPUT DP\_CONF
if /i "!DP\_CONF!"=="C" (
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart Format Script"
goto :DP\_FMT\_PROMPT
)
if /i not "!DP\_CONF!"=="FORMAT!DP\_V!" (
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :OPT\_DISKPART\_MENU
)

call :ANNOUNCE\_CMD \_DP\_SUM
diskpart /s "!DP\_SCRIPT!"
set "DP\_RC=!ERRORLEVEL!"
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
call :FINISH\_CMD \_DP\_SUM !DP\_RC!
pause
goto :OPT\_DISKPART\_MENU

:DP\_ASSIGN\_EFI
cls
echo ============================================================================
echo  \[3-5] !L\_DP5!
echo ============================================================================
call :RUN\_DP DISK
echo ----------------------------------------------------------------------------
set "DP\_D="
set /p "DP\_D=!L\_P\_DISKNUM! "
call :CLEAN\_INPUT DP\_D
if not defined DP\_D goto :OPT\_DISKPART\_MENU
call :IS\_NUM DP\_D \_D\_OK
if "!\_D\_OK!"=="0" (echo !L\_ERR\_NUM! \& pause \& goto :OPT\_DISKPART\_MENU)

if "!IS\_ADMIN!"=="1" (
echo ----------------------------------------------------------------------------
call :RUN\_DP PARTS\_ONLY !DP\_D!
echo ----------------------------------------------------------------------------
)
set "DP\_P="
set /p "DP\_P=!L\_P\_PARTNUM! "
call :CLEAN\_INPUT DP\_P
if not defined DP\_P goto :OPT\_DISKPART\_MENU
call :IS\_NUM DP\_P \_P\_OK
if "!\_P\_OK!"=="0" (echo !L\_ERR\_NUM! \& pause \& goto :OPT\_DISKPART\_MENU)

set "EFI\_LTR=S"
set "IN\_EL="
set /p "IN\_EL=!L\_P\_EFILTR! \[S]: "
call :CLEAN\_INPUT IN\_EL
if defined IN\_EL set "EFI\_LTR=!IN\_EL!"
call :NORM\_LETTER EFI\_LTR
if not defined EFI\_LTR (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_DISKPART\_MENU)
if "%IS\_WINPE%"=="1" if /i "!EFI\_LTR!"=="X" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_DISKPART\_MENU)
if "!READ\_ONLY!"=="0" (
call :IS\_LETTER\_USED !EFI\_LTR! \_USED\_E
if "!\_USED\_E!"=="1" (echo !L\_ERR\_USED! !EFI\_LTR!: \& pause \& goto :OPT\_DISKPART\_MENU)
)

(
echo select disk !DP\_D!
echo select partition !DP\_P!
echo assign letter=!EFI\_LTR!
echo exit
) > "!DP\_SCRIPT!"

set "\_DP\_SUM=diskpart^> disk !DP\_D! ; partition !DP\_P! ; assign letter=!EFI\_LTR!"
if "!READ\_ONLY!"=="1" (
call :ANNOUNCE\_CMD \_DP\_SUM
call :FINISH\_CMD \_DP\_SUM 0
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart Assign Script"
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
set "BOOT\_DRV=!EFI\_LTR!:"
set "FW\_MODE=UEFI"
set "DO\_BCD=Y"
echo \[READ-ONLY] !CLIP\_MSG!
echo \[READ-ONLY] Set Boot Drive = !EFI\_LTR!: \[UEFI] in settings.
set "CLIP\_MSG="
pause
goto :OPT\_DISKPART\_MENU
)

call :ANNOUNCE\_CMD \_DP\_SUM
diskpart /s "!DP\_SCRIPT!"
set "DP\_RC=!ERRORLEVEL!"
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
call :FINISH\_CMD \_DP\_SUM !DP\_RC!

if "!DP\_RC!"=="0" (
set "BOOT\_DRV=!EFI\_LTR!:"
set "FW\_MODE=UEFI"
set "DO\_BCD=Y"
if exist "!EFI\_LTR!:\\EFI\\Microsoft\\Boot\\BCD" (
set "BCD\_STORE=!EFI\_LTR!:\\EFI\\Microsoft\\Boot\\BCD"
) else (
set "BCD\_STORE="
)
echo \[OK] EFI = !EFI\_LTR!:
)
pause
goto :OPT\_DISKPART\_MENU

:DP\_REMOVE\_LTR
cls
echo ============================================================================
echo  \[3-6] !L\_DP6!
echo ============================================================================
call :RUN\_DP VOL
echo ----------------------------------------------------------------------------
set "RM\_LTR="
set /p "RM\_LTR=!L\_P\_DRV! "
call :CLEAN\_INPUT RM\_LTR
if not defined RM\_LTR goto :OPT\_DISKPART\_MENU
call :NORM\_LETTER RM\_LTR
if not defined RM\_LTR (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_DISKPART\_MENU)
if "%IS\_WINPE%"=="0" if /i "!RM\_LTR!:"=="%SystemDrive%" (echo !L\_ERR\_SYSDRV! \& pause \& goto :OPT\_DISKPART\_MENU)
if "%IS\_WINPE%"=="1" if /i "!RM\_LTR!"=="X" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_DISKPART\_MENU)

(
echo select volume !RM\_LTR!
echo remove letter=!RM\_LTR!
echo exit
) > "!DP\_SCRIPT!"

set "\_DP\_SUM=diskpart^> select volume !RM\_LTR! ; remove letter=!RM\_LTR!"
if "!READ\_ONLY!"=="1" (
call :ANNOUNCE\_CMD \_DP\_SUM
call :FINISH\_CMD \_DP\_SUM 0
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart Remove Letter Script"
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
echo \[READ-ONLY] !CLIP\_MSG!
set "CLIP\_MSG="
pause
goto :OPT\_DISKPART\_MENU
)

call :ANNOUNCE\_CMD \_DP\_SUM
diskpart /s "!DP\_SCRIPT!"
set "DP\_RC=!ERRORLEVEL!"
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
call :FINISH\_CMD \_DP\_SUM !DP\_RC!

if "!DP\_RC!"=="0" (
if /i "!BOOT\_DRV!"=="!RM\_LTR!:" set "BOOT\_DRV=AUTO"
if /i "!TARGET\_DRV!"=="!RM\_LTR!:" set "TARGET\_DRV="
if defined BCD\_STORE if /i "!BCD\_STORE:\~0,2!"=="!RM\_LTR!:" set "BCD\_STORE="
if defined IMG\_PATH if /i "!IMG\_PATH:\~0,2!"=="!RM\_LTR!:" (
set "IMG\_PATH="
set "IMG\_SRC\_NOTE="
set "WIM\_INDEX="
)
if defined DRV\_DIR if /i "!DRV\_DIR:\~0,2!"=="!RM\_LTR!:" set "DRV\_DIR="
if defined OOBE\_FIRSTLOGON if /i "!OOBE\_FIRSTLOGON:\~0,2!"=="!RM\_LTR!:" set "OOBE\_FIRSTLOGON="
echo \[OK] Removed letter !RM\_LTR!: and invalidated referencing paths.
)
pause
goto :OPT\_DISKPART\_MENU

:: ============================================================================
:: \[4] Target Drive, Bootloader and Install Options \[Preview + Copy + RO Toggle]
:: ============================================================================
:OPT\_TARGET\_BOOT
call :BUILD\_INSTALL\_CMDS
cls
echo ============================================================================
echo  \[4] !L\_M4!
echo ============================================================================
call :RUN\_DP VOL
echo ----------------------------------------------------------------------------
echo   Target \[!TARGET\_DRV!] ^| BCDBoot \[!DO\_BCD!] ^| Boot \[!BOOT\_DRV!] ^| FW \[!FW\_MODE!] ^| KeepDef \[!KEEP\_DEF!]
echo   Compact \[!USE\_COMPACT!] ^| Verify \[!USE\_VERIFY!] ^| AutoBL Off \[!NO\_BITLOCKER!] ^| OOBE \[!SKIP\_OOBE!]
echo ----------------------------------------------------------------------------
echo   \[1] !L\_TB1! \[!TARGET\_DRV!]
echo   \[2] !L\_TB2!
echo   \[3] !L\_TB3! \[!USE\_COMPACT!]
echo   \[4] !L\_TB4! \[!USE\_VERIFY!]
echo   \[5] !L\_TB5! \[!NO\_BITLOCKER!]
echo   \[6] !L\_TB6! \[!SKIP\_OOBE!]
echo   \[7] !L\_TB7! \[!SHOW\_CMD\_DOCK!]
echo   \[8] !L\_TB8! \[!READ\_ONLY!]
echo   \[C] !L\_COPY\_PREV! \[C=Apply / CB=Boot]   ^|   \[0] !L\_BACK!
echo ----------------------------------------------------------------------------
echo   \[!L\_PREV\_HDR!]
call :FMT\_TRUNC PREV\_APPLY \_PA 63
echo    Apply: !\_PA!
if defined PREV\_BCD (
call :FMT\_TRUNC PREV\_BCD \_PB 63
echo    Boot : !\_PB!
) else (
echo    Boot : \[Disabled]
)
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
echo ============================================================================
set "TB\_SEL="
set /p "TB\_SEL=!L\_P\_OPT! "
call :CLEAN\_INPUT TB\_SEL

if "!TB\_SEL!"=="1" goto :TB\_SET\_TARGET
if "!TB\_SEL!"=="2" goto :TB\_SET\_BOOT
if "!TB\_SEL!"=="3" (if "!USE\_COMPACT!"=="N" (set "USE\_COMPACT=Y") else (set "USE\_COMPACT=N") \& goto :OPT\_TARGET\_BOOT)
if "!TB\_SEL!"=="4" (if "!USE\_VERIFY!"=="N" (set "USE\_VERIFY=Y") else (set "USE\_VERIFY=N") \& goto :OPT\_TARGET\_BOOT)
if "!TB\_SEL!"=="5" (if "!NO\_BITLOCKER!"=="Y" (set "NO\_BITLOCKER=N") else (set "NO\_BITLOCKER=Y") \& goto :OPT\_TARGET\_BOOT)
if "!TB\_SEL!"=="6" (if "!SKIP\_OOBE!"=="Y" (set "SKIP\_OOBE=N") else (set "SKIP\_OOBE=Y") \& goto :OPT\_TARGET\_BOOT)
if "!TB\_SEL!"=="7" (if "!SHOW\_CMD\_DOCK!"=="Y" (set "SHOW\_CMD\_DOCK=N") else (set "SHOW\_CMD\_DOCK=Y") \& goto :OPT\_TARGET\_BOOT)
if "!TB\_SEL!"=="8" (
if "!IS\_ADMIN!"=="0" (
set "CLIP\_MSG=\[LOCKED] !L\_RO\_NOADMIN\_LOCK!"
) else (
if "!READ\_ONLY!"=="0" (set "READ\_ONLY=1") else (set "READ\_ONLY=0")
call :UPDATE\_TITLE
)
goto :OPT\_TARGET\_BOOT
)
if /i "!TB\_SEL!"=="C" (call :COPY\_SINGLE\_VAR PREV\_APPLY "Apply-Image" \& goto :OPT\_TARGET\_BOOT)
if /i "!TB\_SEL!"=="CB" (
if defined PREV\_BCD (call :COPY\_SINGLE\_VAR PREV\_BCD "BCDBoot") else (set "CLIP\_MSG=\[INFO] BCDBoot is disabled.")
goto :OPT\_TARGET\_BOOT
)
if "!TB\_SEL!"=="0" goto :MAIN\_MENU
goto :OPT\_TARGET\_BOOT

:TB\_SET\_TARGET
echo.
set "IN\_TGT="
set /p "IN\_TGT=!L\_P\_DRV! "
call :CLEAN\_INPUT IN\_TGT
if not defined IN\_TGT goto :OPT\_TARGET\_BOOT
call :NORM\_DRIVE IN\_TGT
if not defined IN\_TGT (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_TARGET\_BOOT)
if "%IS\_WINPE%"=="1" if /i "!IN\_TGT!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_TARGET\_BOOT)
if "%IS\_WINPE%"=="0" if /i "!IN\_TGT!"=="%SystemDrive%" (echo !L\_ERR\_SYSDRV! \& pause \& goto :OPT\_TARGET\_BOOT)
if not exist "!IN\_TGT!" (
if "!READ\_ONLY!"=="1" (
echo \[READ-ONLY] !L\_RO\_ALLOW\_PATH!
) else (
echo !L\_ERR\_NOTFOUND! !IN\_TGT!  
pause
goto :OPT\_TARGET\_BOOT
)
)
set "TARGET\_DRV=!IN\_TGT!"
goto :OPT\_TARGET\_BOOT

:TB\_SET\_BOOT
echo.
set "IN\_BCD="
set /p "IN\_BCD=Run BCDBoot \[Y/N, current !DO\_BCD!]: "
call :CLEAN\_INPUT IN\_BCD
if /i "!IN\_BCD!"=="Y" set "DO\_BCD=Y"
if /i "!IN\_BCD!"=="N" set "DO\_BCD=N"
if /i not "!DO\_BCD!"=="Y" goto :OPT\_TARGET\_BOOT

echo.
set "IN\_BOOT="
set /p "IN\_BOOT=Boot/EFI Drive \[e.g. S or AUTO, current !BOOT\_DRV!]: "
call :CLEAN\_INPUT IN\_BOOT
if defined IN\_BOOT (
if /i "!IN\_BOOT!"=="AUTO" (
set "BOOT\_DRV=AUTO"
) else (
call :NORM\_DRIVE IN\_BOOT
if not defined IN\_BOOT (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_TARGET\_BOOT)
if "%IS\_WINPE%"=="1" if /i "!IN\_BOOT!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_TARGET\_BOOT)
if not exist "!IN\_BOOT!" (
if "!READ\_ONLY!"=="1" (
echo \[READ-ONLY] !L\_RO\_ALLOW\_PATH!
) else (
echo !L\_ERR\_NOTFOUND! !IN\_BOOT!  
pause
goto :OPT\_TARGET\_BOOT
)
)
set "BOOT\_DRV=!IN\_BOOT!"
)
)
if /i not "!BOOT\_DRV!"=="AUTO" (
echo.
set "IN\_FW="
set /p "IN\_FW=Firmware \[1=ALL, 2=UEFI, 3=BIOS, current !FW\_MODE!]: "
call :CLEAN\_INPUT IN\_FW
if "!IN\_FW!"=="1" set "FW\_MODE=ALL"
if "!IN\_FW!"=="2" set "FW\_MODE=UEFI"
if "!IN\_FW!"=="3" set "FW\_MODE=BIOS"
)
echo.
set "IN\_KD="
set /p "IN\_KD=Keep existing default boot order /d \[Y/N, current !KEEP\_DEF!]: "
call :CLEAN\_INPUT IN\_KD
if /i "!IN\_KD!"=="Y" set "KEEP\_DEF=Y"
if /i "!IN\_KD!"=="N" set "KEEP\_DEF=N"
goto :OPT\_TARGET\_BOOT

:: ============================================================================
:: \[5] DISM Driver Export and Inject Tools \[Preview + Copy]
:: ============================================================================
:OPT\_DRIVER\_MENU
call :BUILD\_INSTALL\_CMDS
cls
echo ============================================================================
echo  \[5] !L\_M5!
echo ============================================================================
echo   !L\_S\_DRV! : !DRV\_DIR!  ^|  /ForceUnsigned: \[!DRV\_UNSIGNED!]
echo   !L\_NOTE\_26H2\_DRV!
echo ----------------------------------------------------------------------------
echo   \[1] !L\_DR1!
echo   \[2] !L\_DR2!
echo   \[3] !L\_DR3!
echo   \[4] !L\_DR4!
echo   \[5] !L\_DR5!
echo   \[6] !L\_DR6!
echo   \[7] !L\_DR7! \[!DRV\_UNSIGNED!]
echo   \[C] !L\_COPY\_PREV!   ^|   \[0] !L\_BACK!
echo ----------------------------------------------------------------------------
echo   \[!L\_PREV\_HDR!]
if defined PREV\_DRV (
call :FMT\_TRUNC PREV\_DRV \_PD 63
echo    Drv  : !\_PD!
) else (
echo    Drv  : \[None - set folder in Option 6 to auto-inject on install]
)
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
echo ============================================================================
set "DRV\_SEL="
set /p "DRV\_SEL=!L\_P\_OPT! "
call :CLEAN\_INPUT DRV\_SEL

if "!DRV\_SEL!"=="1" goto :DRV\_EXPORT\_ONLINE
if "!DRV\_SEL!"=="2" goto :DRV\_EXPORT\_OFFLINE
if "!DRV\_SEL!"=="3" goto :DRV\_EXPORT\_IMAGE
if "!DRV\_SEL!"=="4" goto :DRV\_INJECT\_NOW
if "!DRV\_SEL!"=="5" goto :DRV\_LIST\_INSTALLED
if "!DRV\_SEL!"=="6" goto :DRV\_SET\_AUTODIR
if "!DRV\_SEL!"=="7" (if "!DRV\_UNSIGNED!"=="N" (set "DRV\_UNSIGNED=Y") else (set "DRV\_UNSIGNED=N") \& goto :OPT\_DRIVER\_MENU)
if /i "!DRV\_SEL!"=="C" (
if defined PREV\_DRV (call :COPY\_SINGLE\_VAR PREV\_DRV "Add-Driver") else (set "CLIP\_MSG=\[INFO] Driver folder not set.")
goto :OPT\_DRIVER\_MENU
)
if "!DRV\_SEL!"=="0" goto :MAIN\_MENU
goto :OPT\_DRIVER\_MENU

:DRV\_EXPORT\_ONLINE
cls
echo ============================================================================
echo  \[5-1] !L\_DR1!
echo ============================================================================
if "%IS\_WINPE%"=="1" (
echo \[INFO] Not available in WinPE. Use \[2] Offline Windows Drive instead.
pause
goto :OPT\_DRIVER\_MENU
)
set "DEF\_DRV\_OUT=%\~d0\\ExportedDrivers"
set "DRV\_OUT="
set /p "DRV\_OUT=!L\_P\_OUT\_DIR! \[!DEF\_DRV\_OUT!]: "
call :CLEAN\_INPUT DRV\_OUT
if not defined DRV\_OUT set "DRV\_OUT=!DEF\_DRV\_OUT!"
if "!DRV\_OUT:\~-1!"=="" set "DRV\_OUT=!DRV\_OUT:\~0,-1!"
if "!READ\_ONLY!"=="0" (
if not exist "!DRV\_OUT!" mkdir "!DRV\_OUT!" >nul 2>\&1
if not exist "!DRV\_OUT!" (echo \[ERROR] mkdir failed \& pause \& goto :OPT\_DRIVER\_MENU)
)
set "\_RUN\_CMD=dism /Online /Export-Driver /Destination:"!DRV\_OUT!""
call :EXEC\_VAR \_RUN\_CMD
if "!READ\_ONLY!"=="1" (pause \& goto :OPT\_DRIVER\_MENU)
if "!\_EXEC\_RC!"=="0" (
echo \[OK] !DRV\_OUT!
call :PROMPT\_USE\_DRV\_DIR "!DRV\_OUT!"
) else (
echo \[ERROR] DISM failed \[Code: !\_EXEC\_RC!].
pause
)
goto :OPT\_DRIVER\_MENU

:DRV\_EXPORT\_OFFLINE
cls
echo ============================================================================
echo  \[5-2] !L\_DR2!
echo ============================================================================
call :RUN\_DP VOL
echo ----------------------------------------------------------------------------
set "SRC\_OS="
set /p "SRC\_OS=!L\_P\_WIN\_DRV! "
call :CLEAN\_INPUT SRC\_OS
if not defined SRC\_OS goto :OPT\_DRIVER\_MENU
call :NORM\_DRIVE SRC\_OS
if not defined SRC\_OS (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_DRIVER\_MENU)
if "%IS\_WINPE%"=="1" if /i "!SRC\_OS!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_DRIVER\_MENU)
if "!READ\_ONLY!"=="0" if not exist "!SRC\_OS!\\Windows\\System32" (echo !L\_ERR\_NOWIN! \& pause \& goto :OPT\_DRIVER\_MENU)

set "DEF\_DRV\_OUT=!SRC\_OS!\\ExportedDrivers"
if "%IS\_WINPE%"=="1" if /i not "%\~d0"=="X:" set "DEF\_DRV\_OUT=%\~d0\\ExportedDrivers"
set "DRV\_OUT="
set /p "DRV\_OUT=!L\_P\_OUT\_DIR! \[!DEF\_DRV\_OUT!]: "
call :CLEAN\_INPUT DRV\_OUT
if not defined DRV\_OUT set "DRV\_OUT=!DEF\_DRV\_OUT!"
if "!DRV\_OUT:\~-1!"=="" set "DRV\_OUT=!DRV\_OUT:\~0,-1!"
if "!READ\_ONLY!"=="0" (
if not exist "!DRV\_OUT!" mkdir "!DRV\_OUT!" >nul 2>\&1
if not exist "!DRV\_OUT!" (echo \[ERROR] mkdir failed \& pause \& goto :OPT\_DRIVER\_MENU)
)

set "\_IS\_LIVE=0"
if "%IS\_WINPE%"=="0" if /i "!SRC\_OS!"=="%SystemDrive%" set "\_IS\_LIVE=1"
if "!\_IS\_LIVE!"=="1" (
set "\_RUN\_CMD=dism /Online /Export-Driver /Destination:"!DRV\_OUT!""
) else (
set "\_RUN\_CMD=dism /Image:!SRC\_OS!\\ /Export-Driver /Destination:"!DRV\_OUT!""
)
call :EXEC\_VAR \_RUN\_CMD
if "!READ\_ONLY!"=="1" (pause \& goto :OPT\_DRIVER\_MENU)
if "!\_EXEC\_RC!"=="0" (
echo \[OK] !DRV\_OUT!
call :PROMPT\_USE\_DRV\_DIR "!DRV\_OUT!"
) else (
echo \[ERROR] Code !\_EXEC\_RC!
pause
)
goto :OPT\_DRIVER\_MENU

:DRV\_EXPORT\_IMAGE
cls
echo ============================================================================
echo  \[5-3] !L\_DR3!
echo ============================================================================
if defined IMG\_PATH echo Current: "!IMG\_PATH!"
set "DRV\_SRC\_IN="
set /p "DRV\_SRC\_IN=!L\_P\_PATH! \[Enter=Current]: "
call :CLEAN\_INPUT DRV\_SRC\_IN
if not defined DRV\_SRC\_IN (
if defined IMG\_PATH (set "DRV\_SRC\_IN=!IMG\_PATH!") else (goto :OPT\_DRIVER\_MENU)
)
if "!READ\_ONLY!"=="0" if not exist "!DRV\_SRC\_IN!" (echo !L\_ERR\_NOTFOUND! \& pause \& goto :OPT\_DRIVER\_MENU)

set "DRV\_EXT="
for %%F in ("!DRV\_SRC\_IN!") do set "DRV\_EXT=%%\~xF"
set "DRV\_IMG=!DRV\_SRC\_IN!"
set "CLEAN\_ISO\_DIR="

if /i "!DRV\_EXT!"==".iso" (
if "!READ\_ONLY!"=="1" (
call :FIND\_7Z
if defined SEVENZ (
set "\_RO\_ISO\_CMD="!SEVENZ!" x "!DRV\_SRC\_IN!" -o"D:\\ExportedDrivers" -y"
) else (
set "\_RO\_ISO\_CMD=7z.exe x "!DRV\_SRC\_IN!" -o"D:\\ExportedDrivers" -y"
)
call :ANNOUNCE\_CMD \_RO\_ISO\_CMD
call :FINISH\_CMD \_RO\_ISO\_CMD 0
echo \[READ-ONLY] Mount ISO first and pass its .wim/.esd path, or use the 7-Zip command above \[pushed to Dock].
pause
goto :OPT\_DRIVER\_MENU
)
call :FIND\_7Z
if "%IS\_WINPE%"=="0" (
set "ISO\_MNT="
call :MOUNT\_ISO\_WIN "!DRV\_SRC\_IN!" ISO\_MNT
if not defined ISO\_MNT (pause \& goto :OPT\_DRIVER\_MENU)
set "DRV\_IMG="
if exist "!ISO\_MNT!\\sources" call :PICK\_IMG\_IN\_FOLDER "!ISO\_MNT!\\sources" DRV\_IMG
if not defined DRV\_IMG (
dir /s /b "!ISO\_MNT!\*.inf" >nul 2>\&1
if not errorlevel 1 (
echo.
echo \[INFO] Detected a Driver ISO \[contains .inf files directly on !ISO\_MNT!].
echo   \[1] Copy all driver files from !ISO\_MNT!\\ to a local folder
echo   \[2] Use mounted !ISO\_MNT!\\ directly as Auto-Inject Drivers Folder
echo   \[0] Cancel
set "DI\_ACT="
set /p "DI\_ACT=Select \[1/2/0]: "
call :CLEAN\_INPUT DI\_ACT
if "!DI\_ACT!"=="2" (
set "DRV\_DIR=!ISO\_MNT!"
echo \[OK] Auto-Inject Drivers Folder set to: !DRV\_DIR!
pause
goto :OPT\_DRIVER\_MENU
)
if "!DI\_ACT!"=="1" (
set "DEF\_DRV\_OUT=%\~d0\\ExportedDrivers"
set "DRV\_OUT="
set /p "DRV\_OUT=!L\_P\_OUT\_DIR! \[!DEF\_DRV\_OUT!]: "
call :CLEAN\_INPUT DRV\_OUT
if not defined DRV\_OUT set "DRV\_OUT=!DEF\_DRV\_OUT!"
if "!DRV\_OUT:\~-1!"=="" set "DRV\_OUT=!DRV\_OUT:\~0,-1!"
if not exist "!DRV\_OUT!" mkdir "!DRV\_OUT!" >nul 2>\&1
if not exist "!DRV\_OUT!" (echo \[ERROR] mkdir failed \& pause \& goto :OPT\_DRIVER\_MENU)
set "\_RUN\_CMD=xcopy "!ISO\_MNT!\*.*" "!DRV\_OUT!" /E /I /H /Y"
call :ANNOUNCE\_CMD \_RUN\_CMD
xcopy "!ISO\_MNT!\*.*" "!DRV\_OUT!" /E /I /H /Y >nul
set "\_XC\_RC=!ERRORLEVEL!"
call :FINISH\_CMD \_RUN\_CMD !\_XC\_RC!
if "!\_XC\_RC!"=="0" (
echo \[OK] Copied Driver ISO contents to: "!DRV\_OUT!"
call :PROMPT\_USE\_DRV\_DIR "!DRV\_OUT!"
) else (
echo \[ERROR] Failed to copy files from !ISO\_MNT!\\ \[Code: !\_XC\_RC!].
pause
)
)
goto :OPT\_DRIVER\_MENU
)
echo \[ERROR] Neither \\sources\\install.\* nor .inf drivers found on !ISO\_MNT!.
pause
goto :OPT\_DRIVER\_MENU
)
) else (
if not defined SEVENZ (
set "IN\_7Z="
set /p "IN\_7Z=7z.exe path: "
call :CLEAN\_INPUT IN\_7Z
if not defined IN\_7Z goto :OPT\_DRIVER\_MENU
if not exist "!IN\_7Z!" (echo !L\_ERR\_NOTFOUND! \& pause \& goto :OPT\_DRIVER\_MENU)
set "SEVENZ=!IN\_7Z!"
)
echo   \[1] Windows Setup ISO \[sources\\install.*]
echo   \[2] Windows Setup ISO \[sources\\boot.wim]
echo   \[3] Direct Driver ISO \[extract all contents to destination folder]
set "ISO\_T="
set /p "ISO\_T=Select \[1/2/3, default 1]: "
call :CLEAN\_INPUT ISO\_T
if "!ISO\_T!"=="3" (
call :RUN\_DP VOL
set "DRV\_OUT="
set /p "DRV\_OUT=!L\_P\_OUT\_DIR! \[e.g. D:\\ExportedDrivers, NOT X:]: "
call :CLEAN\_INPUT DRV\_OUT
if not defined DRV\_OUT goto :OPT\_DRIVER\_MENU
if "!DRV\_OUT:\~-1!"=="" set "DRV\_OUT=!DRV\_OUT:\~0,-1!"
if /i "!DRV\_OUT:\~0,2!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_DRIVER\_MENU)
if not exist "!DRV\_OUT!" mkdir "!DRV\_OUT!" >nul 2>\&1
if not exist "!DRV\_OUT!" (echo \[ERROR] mkdir failed \& pause \& goto :OPT\_DRIVER\_MENU)
set "\_RUN\_CMD="!SEVENZ!" x "!DRV\_SRC\_IN!" -o"!DRV\_OUT!" -y"
call :EXEC\_VAR \_RUN\_CMD
if "!\_EXEC\_RC!"=="0" (
echo \[OK] Extracted Driver ISO to: "!DRV\_OUT!"
call :PROMPT\_USE\_DRV\_DIR "!DRV\_OUT!"
) else (
echo \[ERROR] 7-Zip extraction failed \[Code: !\_EXEC\_RC!].
pause
)
goto :OPT\_DRIVER\_MENU
)
call :RUN\_DP VOL
set "TMP\_I\_DRV="
set /p "TMP\_I\_DRV=Temp NTFS drive \[NOT X:, e.g. D]: "
call :CLEAN\_INPUT TMP\_I\_DRV
call :NORM\_DRIVE TMP\_I\_DRV
if not defined TMP\_I\_DRV goto :OPT\_DRIVER\_MENU
if /i "!TMP\_I\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_DRIVER\_MENU)
set "CLEAN\_ISO\_DIR=!TMP\_I\_DRV!\\DismIsoDrvTmp"
if exist "!CLEAN\_ISO\_DIR!" rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
mkdir "!CLEAN\_ISO\_DIR!" >nul 2>\&1
if "!ISO\_T!"=="2" (
set "\_RUN\_CMD="!SEVENZ!" e "!DRV\_SRC\_IN!" sources\\boot.wim -o"!CLEAN\_ISO\_DIR!" -y"
) else (
set "\_RUN\_CMD="!SEVENZ!" e "!DRV\_SRC\_IN!" sources\\install*.wim sources\\install\*.esd sources\\install\*.swm -o"!CLEAN\_ISO\_DIR!" -y"
)
call :EXEC\_VAR \_RUN\_CMD
if not "!\_EXEC\_RC!"=="0" (
rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
pause
goto :OPT\_DRIVER\_MENU
)
call :PICK\_IMG\_IN\_FOLDER "!CLEAN\_ISO\_DIR!" DRV\_IMG
if not defined DRV\_IMG (
echo !L\_ERR\_NOTFOUND!
rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
pause
goto :OPT\_DRIVER\_MENU
)
)
)

for %%F in ("!DRV\_IMG!") do set "DRV\_IMG\_EXT=%%\~xF"
if /i not "!DRV\_IMG\_EXT!"==".wim" if /i not "!DRV\_IMG\_EXT!"==".esd" if /i not "!DRV\_IMG\_EXT!"==".swm" (
if defined CLEAN\_ISO\_DIR rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
echo \[ERROR] Use .iso, .wim, .esd or .swm
pause
goto :OPT\_DRIVER\_MENU
)

if "!READ\_ONLY!"=="0" (
set "\_RUN\_CMD=dism /Get-WimInfo /WimFile:"!DRV\_IMG!""
call :EXEC\_VAR \_RUN\_CMD
if not "!\_EXEC\_RC!"=="0" (
if defined CLEAN\_ISO\_DIR rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
pause
goto :OPT\_DRIVER\_MENU
)
)

set "DRV\_IDX="
set /p "DRV\_IDX=!L\_P\_INDEX! "
call :CLEAN\_INPUT DRV\_IDX
if not defined DRV\_IDX (
if defined CLEAN\_ISO\_DIR rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
goto :OPT\_DRIVER\_MENU
)
call :IS\_NUM DRV\_IDX \_DI\_OK
if "!\_DI\_OK!"=="0" (
echo !L\_ERR\_NUM!
if defined CLEAN\_ISO\_DIR rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
pause
goto :OPT\_DRIVER\_MENU
)

call :RUN\_DP VOL
set "WORK\_DRV="
set /p "WORK\_DRV=Temp NTFS drive for DISM Mount \[NOT FAT32/X:, e.g. D]: "
call :CLEAN\_INPUT WORK\_DRV
call :NORM\_DRIVE WORK\_DRV
if not defined WORK\_DRV (
if defined CLEAN\_ISO\_DIR rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
goto :OPT\_DRIVER\_MENU
)
if "!READ\_ONLY!"=="0" if not exist "!WORK\_DRV!" (
echo !L\_ERR\_NOTFOUND! !WORK\_DRV!  
if defined CLEAN\_ISO\_DIR rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
pause
goto :OPT\_DRIVER\_MENU
)
if "%IS\_WINPE%"=="1" if /i "!WORK\_DRV!"=="X:" (
echo !L\_ERR\_XDRV!
if defined CLEAN\_ISO\_DIR rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
pause
goto :OPT\_DRIVER\_MENU
)

set "DEF\_DRV\_OUT=!WORK\_DRV!\\ExportedDrivers"
set "DRV\_OUT="
set /p "DRV\_OUT=!L\_P\_OUT\_DIR! \[!DEF\_DRV\_OUT!]: "
call :CLEAN\_INPUT DRV\_OUT
if not defined DRV\_OUT set "DRV\_OUT=!DEF\_DRV\_OUT!"
if "!DRV\_OUT:\~-1!"=="" set "DRV\_OUT=!DRV\_OUT:\~0,-1!"

set "WORK\_DIR=!WORK\_DRV!\\DismDrvWork"
set "MNT\_DIR=!WORK\_DIR!\\Mount"

if "!READ\_ONLY!"=="1" (
set "\_RUN\_CMD=dism /Mount-Wim /WimFile:"!DRV\_IMG!" /Index:!DRV\_IDX! /MountDir:"!MNT\_DIR!" /ReadOnly"
call :EXEC\_VAR \_RUN\_CMD
set "\_RUN\_CMD=dism /Image:"!MNT\_DIR!" /Export-Driver /Destination:"!DRV\_OUT!""
call :EXEC\_VAR \_RUN\_CMD
set "\_RUN\_CMD=dism /Unmount-Wim /MountDir:"!MNT\_DIR!" /Discard"
call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_DRIVER\_MENU
)

if not exist "!DRV\_OUT!" mkdir "!DRV\_OUT!" >nul 2>\&1
if not exist "!DRV\_OUT!" (
echo \[ERROR] Cannot create output folder: "!DRV\_OUT!"
if defined CLEAN\_ISO\_DIR rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
pause
goto :OPT\_DRIVER\_MENU
)

set "TMP\_WIM="
set "MNT\_WIM=!DRV\_IMG!"
set "MNT\_IDX=!DRV\_IDX!"
if not exist "!WORK\_DIR!" mkdir "!WORK\_DIR!" >nul 2>\&1
if exist "!MNT\_DIR!\\Windows" (
echo \[INFO] Cleaning up stale DISM mountpoint at "!MNT\_DIR!" ...
dism /Unmount-Wim /MountDir:"!MNT\_DIR!" /Discard >nul 2>\&1
)
if exist "!MNT\_DIR!" rd /s /q "!MNT\_DIR!" >nul 2>\&1
mkdir "!MNT\_DIR!" >nul 2>\&1

if /i "!DRV\_IMG\_EXT!"==".esd" goto :DRV\_CONV\_TEMP\_WIM
if /i "!DRV\_IMG\_EXT!"==".swm" goto :DRV\_CONV\_TEMP\_WIM
goto :DRV\_DO\_MOUNT

:DRV\_CONV\_TEMP\_WIM
set "TMP\_WIM=!WORK\_DIR!\\temp\_index.wim"
if exist "!TMP\_WIM!" del /f /q "!TMP\_WIM!" >nul 2>\&1
set "DRV\_SWM="
if /i "!DRV\_IMG\_EXT!"==".swm" (
for %%F in ("!DRV\_IMG!") do set "\_SWM\_B=%%\~dpnF"
set "DRV\_SWM=/SWMFile:"!\_SWM\_B!\*.swm""
)
set "\_RUN\_CMD=dism /Export-Image /SourceImageFile:"!DRV\_IMG!""
if defined DRV\_SWM set "\_RUN\_CMD=!\_RUN\_CMD! !DRV\_SWM!"
set "\_RUN\_CMD=!\_RUN\_CMD! /SourceIndex:!DRV\_IDX! /DestinationImageFile:"!TMP\_WIM!" /Compress:fast"
call :EXEC\_VAR \_RUN\_CMD
if not "!\_EXEC\_RC!"=="0" (
if exist "!TMP\_WIM!" del /f /q "!TMP\_WIM!" >nul 2>\&1
if defined CLEAN\_ISO\_DIR rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
pause
goto :OPT\_DRIVER\_MENU
)
set "MNT\_WIM=!TMP\_WIM!"
set "MNT\_IDX=1"

:DRV\_DO\_MOUNT
set "\_RUN\_CMD=dism /Mount-Wim /WimFile:"!MNT\_WIM!" /Index:!MNT\_IDX! /MountDir:"!MNT\_DIR!" /ReadOnly"
call :EXEC\_VAR \_RUN\_CMD
if not "!\_EXEC\_RC!"=="0" (
if exist "!TMP\_WIM!" del /f /q "!TMP\_WIM!" >nul 2>\&1
if defined CLEAN\_ISO\_DIR rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
pause
goto :OPT\_DRIVER\_MENU
)
set "\_RUN\_CMD=dism /Image:"!MNT\_DIR!" /Export-Driver /Destination:"!DRV\_OUT!""
call :EXEC\_VAR \_RUN\_CMD
set "EXP\_RC=!\_EXEC\_RC!"

set "\_RUN\_CMD=dism /Unmount-Wim /MountDir:"!MNT\_DIR!" /Discard"
call :EXEC\_VAR \_RUN\_CMD
if "!\_EXEC\_RC!"=="0" (
rd /s /q "!MNT\_DIR!" >nul 2>\&1
if defined TMP\_WIM if exist "!TMP\_WIM!" del /f /q "!TMP\_WIM!" >nul 2>\&1
rd "!WORK\_DIR!" >nul 2>\&1
) else (
echo \[WARNING] Unmount failed. Run manually: dism /Unmount-Wim /MountDir:"!MNT\_DIR!" /Discard
)
if defined CLEAN\_ISO\_DIR if exist "!CLEAN\_ISO\_DIR!" rd /s /q "!CLEAN\_ISO\_DIR!" >nul 2>\&1
if "!EXP\_RC!"=="0" (
dir /s /b "!DRV\_OUT!\*.inf" >nul 2>\&1
if errorlevel 1 (
echo \[DONE] 0 OEM drivers found in this image.
pause
) else (
echo \[OK] !DRV\_OUT!
call :PROMPT\_USE\_DRV\_DIR "!DRV\_OUT!"
)
) else (
echo \[ERROR] Code !EXP\_RC!
pause
)
goto :OPT\_DRIVER\_MENU

:DRV\_INJECT\_NOW
cls
echo ============================================================================
echo  \[5-4] !L\_DR4!
echo ============================================================================
call :RUN\_DP VOL
echo ----------------------------------------------------------------------------
set "INJ\_TGT=!TARGET\_DRV!"
set "IN\_ITGT="
set /p "IN\_ITGT=!L\_P\_WIN\_DRV! \[!INJ\_TGT!]: "
call :CLEAN\_INPUT IN\_ITGT
if defined IN\_ITGT set "INJ\_TGT=!IN\_ITGT!"
if not defined INJ\_TGT goto :OPT\_DRIVER\_MENU
call :NORM\_DRIVE INJ\_TGT
if not defined INJ\_TGT (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_DRIVER\_MENU)
if "%IS\_WINPE%"=="1" if /i "!INJ\_TGT!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_DRIVER\_MENU)
if "%IS\_WINPE%"=="0" if /i "!INJ\_TGT!"=="%SystemDrive%" (echo \[INFO] Offline Windows only. \& pause \& goto :OPT\_DRIVER\_MENU)
if "!READ\_ONLY!"=="0" if not exist "!INJ\_TGT!\\Windows\\System32" (echo !L\_ERR\_NOWIN! \& pause \& goto :OPT\_DRIVER\_MENU)

set "INJ\_SRC=!DRV\_DIR!"
set "IN\_ISRC="
set /p "IN\_ISRC=!L\_P\_PATH! \[!INJ\_SRC!]: "
call :CLEAN\_INPUT IN\_ISRC
if defined IN\_ISRC set "INJ\_SRC=!IN\_ISRC!"
if not defined INJ\_SRC goto :OPT\_DRIVER\_MENU
if "!INJ\_SRC:\~-1!"=="" set "INJ\_SRC=!INJ\_SRC:\~0,-1!"
if "!READ\_ONLY!"=="0" if not exist "!INJ\_SRC!" (echo !L\_ERR\_NOTFOUND! \& pause \& goto :OPT\_DRIVER\_MENU)

set "\_RUN\_CMD=dism /Image:!INJ\_TGT!\\ /Add-Driver /Driver:"!INJ\_SRC!" /Recurse"
if "!DRV\_UNSIGNED!"=="Y" set "\_RUN\_CMD=!\_RUN\_CMD! /ForceUnsigned"
call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_DRIVER\_MENU

:DRV\_LIST\_INSTALLED
cls
echo ============================================================================
echo  \[5-5] !L\_DR5!
echo ============================================================================
call :RUN\_DP VOL
set "LST\_DRV=!TARGET\_DRV!"
if not defined LST\_DRV if "%IS\_WINPE%"=="0" set "LST\_DRV=%SystemDrive%"
set "IN\_LD="
set /p "IN\_LD=!L\_P\_WIN\_DRV! \[!LST\_DRV!]: "
call :CLEAN\_INPUT IN\_LD
if defined IN\_LD set "LST\_DRV=!IN\_LD!"
if not defined LST\_DRV goto :OPT\_DRIVER\_MENU
call :NORM\_DRIVE LST\_DRV
if not defined LST\_DRV goto :OPT\_DRIVER\_MENU
if "%IS\_WINPE%"=="1" if /i "!LST\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_DRIVER\_MENU)

set "\_IS\_LIVE=0"
if "%IS\_WINPE%"=="0" if /i "!LST\_DRV!"=="%SystemDrive%" set "\_IS\_LIVE=1"
if "!\_IS\_LIVE!"=="1" (
set "\_RUN\_CMD=dism /Online /Get-Drivers /Format:Table"
) else (
set "\_RUN\_CMD=dism /Image:!LST\_DRV!\\ /Get-Drivers /Format:Table"
)
call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_DRIVER\_MENU

:DRV\_SET\_AUTODIR
cls
echo ============================================================================
echo  \[5-6] !L\_DR6!
echo ============================================================================
echo Current: !DRV\_DIR!
set "IN\_AD="
set /p "IN\_AD=!L\_P\_PATH! \[CLEAR to remove]: "
call :CLEAN\_INPUT IN\_AD
if not defined IN\_AD goto :OPT\_DRIVER\_MENU
if /i "!IN\_AD!"=="CLEAR" (set "DRV\_DIR=" \& goto :OPT\_DRIVER\_MENU)
if "!IN\_AD:\~-1!"=="" set "IN\_AD=!IN\_AD:\~0,-1!"
if not exist "!IN\_AD!" (
if "!READ\_ONLY!"=="1" (
echo \[READ-ONLY] !L\_RO\_ALLOW\_PATH!
pause
) else (
echo !L\_ERR\_NOTFOUND!
pause
goto :OPT\_DRIVER\_MENU
)
)
set "DRV\_DIR=!IN\_AD!"
goto :OPT\_DRIVER\_MENU

:: ============================================================================
:: \[6] BCD Boot Menu Manager \[Preview + Copy + GUID Whitelist Validation]
:: ============================================================================
:OPT\_BCD\_MENU
call :AUTO\_DETECT\_BCD\_STORE
call :BUILD\_BCD\_OPT
call :BUILD\_INSTALL\_CMDS
cls
echo ============================================================================
echo  \[6] !L\_M6!
echo ============================================================================
if defined BCD\_STORE (
echo   BCD Store : !BCD\_STORE!
) else (
echo   BCD Store : \[Default / Local]
)
echo ----------------------------------------------------------------------------
echo   \[1] !L\_BC1!
echo   \[2] !L\_BC2!
echo   \[3] !L\_BC3!
echo   \[4] !L\_BC4!
echo   \[5] !L\_BC5!
echo   \[6] !L\_BC6!
echo   \[C] !L\_COPY\_PREV! \[C=BCDBoot / CE=BCDEdit]   ^|   \[0] !L\_BACK!
echo ----------------------------------------------------------------------------
echo   \[!L\_PREV\_HDR!]
set "\_P\_BCDE=bcdedit /enum osloader"
if defined BCD\_OPT set "\_P\_BCDE=bcdedit !BCD\_OPT! /enum osloader"
call :FMT\_TRUNC \_P\_BCDE \_PE 63
echo    Edit : !\_PE!
if defined PREV\_BCD (
call :FMT\_TRUNC PREV\_BCD \_PB 63
echo    Boot : !\_PB!
) else (
echo    Boot : \[BCDBoot Disabled in Menu 4]
)
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
echo ============================================================================
set "BCD\_SEL="
set /p "BCD\_SEL=!L\_P\_OPT! "
call :CLEAN\_INPUT BCD\_SEL

if "!BCD\_SEL!"=="1" goto :BCD\_ADD\_WIN
if "!BCD\_SEL!"=="2" goto :BCD\_VIEW
if "!BCD\_SEL!"=="3" goto :BCD\_DEFAULT\_TIME
if "!BCD\_SEL!"=="4" goto :BCD\_RENAME
if "!BCD\_SEL!"=="5" goto :BCD\_DELETE
if "!BCD\_SEL!"=="6" goto :BCD\_SET\_STORE
if /i "!BCD\_SEL!"=="C" (
if defined PREV\_BCD (call :COPY\_SINGLE\_VAR PREV\_BCD "BCDBoot") else (set "CLIP\_MSG=\[INFO] BCDBoot is disabled.")
goto :OPT\_BCD\_MENU
)
if /i "!BCD\_SEL!"=="CE" (call :COPY\_SINGLE\_VAR \_P\_BCDE "BCDEdit" \& goto :OPT\_BCD\_MENU)
if "!BCD\_SEL!"=="0" goto :MAIN\_MENU
goto :OPT\_BCD\_MENU

:BCD\_ADD\_WIN
cls
echo ============================================================================
echo  \[6-1] !L\_BC1!
echo ============================================================================
call :RUN\_DP VOL
echo ----------------------------------------------------------------------------
set "ADD\_WIN=!TARGET\_DRV!"
set "IN\_ADD\_WIN="
set /p "IN\_ADD\_WIN=!L\_P\_WIN\_DRV! \[!ADD\_WIN!]: "
call :CLEAN\_INPUT IN\_ADD\_WIN
if defined IN\_ADD\_WIN set "ADD\_WIN=!IN\_ADD\_WIN!"
if not defined ADD\_WIN goto :OPT\_BCD\_MENU
call :NORM\_DRIVE ADD\_WIN
if not defined ADD\_WIN (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_BCD\_MENU)
if "%IS\_WINPE%"=="1" if /i "!ADD\_WIN!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_BCD\_MENU)
if "!READ\_ONLY!"=="0" (
set "HAS\_WIN=0"
if exist "!ADD\_WIN!\\Windows\\System32\\winload.efi" set "HAS\_WIN=1"
if exist "!ADD\_WIN!\\Windows\\System32\\winload.exe" set "HAS\_WIN=1"
if "!HAS\_WIN!"=="0" (echo !L\_ERR\_NOWIN! \& pause \& goto :OPT\_BCD\_MENU)
)

set "ADD\_BOOT=!BOOT\_DRV!"
set "IN\_ADD\_BOOT="
set /p "IN\_ADD\_BOOT=Boot/EFI Drive \[e.g. S or AUTO, current !ADD\_BOOT!]: "
call :CLEAN\_INPUT IN\_ADD\_BOOT
if defined IN\_ADD\_BOOT (
if /i "!IN\_ADD\_BOOT!"=="AUTO" (
set "ADD\_BOOT=AUTO"
) else (
call :NORM\_DRIVE IN\_ADD\_BOOT
if not defined IN\_ADD\_BOOT (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_BCD\_MENU)
if "%IS\_WINPE%"=="1" if /i "!IN\_ADD\_BOOT!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_BCD\_MENU)
set "ADD\_BOOT=!IN\_ADD\_BOOT!"
)
)
if "!READ\_ONLY!"=="0" if /i not "!ADD\_BOOT!"=="AUTO" (
if not exist "!ADD\_BOOT!" (
echo !L\_ERR\_NOTFOUND! !ADD\_BOOT!  
pause
goto :OPT\_BCD\_MENU
)
)

set "ADD\_FW=!FW\_MODE!"
if /i not "!ADD\_BOOT!"=="AUTO" (
set "IN\_AFW="
set /p "IN\_AFW=Firmware \[1=ALL, 2=UEFI, 3=BIOS, current !ADD\_FW!]: "
call :CLEAN\_INPUT IN\_AFW
if "!IN\_AFW!"=="1" set "ADD\_FW=ALL"
if "!IN\_AFW!"=="2" set "ADD\_FW=UEFI"
if "!IN\_AFW!"=="3" set "ADD\_FW=BIOS"

&#x20;   if /i "!ADD\_BOOT!"=="!ADD\_WIN!" if /i not "!ADD\_FW!"=="BIOS" (
        echo !L\_ERR\_SAME\_UEFI!
        pause
        goto :OPT\_BCD\_MENU
    )

)

set "ADD\_KD=N"
set "IN\_AKD="
set /p "IN\_AKD=Keep Default /d \[Y/N, default N]: "
call :CLEAN\_INPUT IN\_AKD
if /i "!IN\_AKD!"=="Y" set "ADD\_KD=Y"

set "\_RUN\_CMD=bcdboot !ADD\_WIN!\\Windows"
if /i not "!ADD\_BOOT!"=="AUTO" set "\_RUN\_CMD=!\_RUN\_CMD! /s !ADD\_BOOT! /f !ADD\_FW!"
if /i "!ADD\_KD!"=="Y" set "\_RUN\_CMD=!\_RUN\_CMD! /d"
call :EXEC\_VAR \_RUN\_CMD
if "!READ\_ONLY!"=="0" if "!\_EXEC\_RC!"=="0" (
if /i not "!ADD\_BOOT!"=="AUTO" (
if exist "!ADD\_BOOT!\\EFI\\Microsoft\\Boot\\BCD" (
set "BCD\_STORE=!ADD\_BOOT!\\EFI\\Microsoft\\Boot\\BCD"
) else if exist "!ADD\_BOOT!\\Boot\\BCD" (
set "BCD\_STORE=!ADD\_BOOT!\\Boot\\BCD"
)
)
)
pause
goto :OPT\_BCD\_MENU

:BCD\_VIEW
cls
call :BUILD\_BCD\_OPT
set "\_RUN\_CMD=bcdedit"
if defined BCD\_OPT set "\_RUN\_CMD=!\_RUN\_CMD! !BCD\_OPT!"
set "\_RUN\_CMD=!\_RUN\_CMD! /enum {bootmgr}"
call :EXEC\_VAR \_RUN\_CMD
echo.
set "\_RUN\_CMD=bcdedit"
if defined BCD\_OPT set "\_RUN\_CMD=!\_RUN\_CMD! !BCD\_OPT!"
set "\_RUN\_CMD=!\_RUN\_CMD! /enum osloader"
call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_BCD\_MENU

:BCD\_DEFAULT\_TIME
cls
call :BUILD\_BCD\_OPT
if "!IS\_ADMIN!"=="1" (
bcdedit !BCD\_OPT! /enum osloader
) else (
echo \[NoAdmin] bcdedit /enum skipped; enter GUID manually \[e.g. {current}].
)
echo ----------------------------------------------------------------------------
set "IN\_GUID="
set /p "IN\_GUID=Default GUID \[with braces, empty skips]: "
call :CLEAN\_INPUT IN\_GUID
if defined IN\_GUID (
call :IS\_SAFE\_GUID IN\_GUID \_G\_OK
if "!\_G\_OK!"=="1" (
set "\_RUN\_CMD=bcdedit"
if defined BCD\_OPT set "\_RUN\_CMD=!\_RUN\_CMD! !BCD\_OPT!"
set "\_RUN\_CMD=!\_RUN\_CMD! /default !IN\_GUID!"
call :EXEC\_VAR \_RUN\_CMD
) else (
echo !L\_ERR\_GUID!
)
)
set "IN\_SEC="
set /p "IN\_SEC=Timeout seconds \[0=immediate boot/no menu, e.g. 5 or 10, empty skips]: "
call :CLEAN\_INPUT IN\_SEC
if defined IN\_SEC (
call :IS\_NUM IN\_SEC \_SEC\_OK
if "!\_SEC\_OK!"=="1" (
set "\_RUN\_CMD=bcdedit"
if defined BCD\_OPT set "\_RUN\_CMD=!\_RUN\_CMD! !BCD\_OPT!"
set "\_RUN\_CMD=!\_RUN\_CMD! /timeout !IN\_SEC!"
call :EXEC\_VAR \_RUN\_CMD
) else (
echo !L\_ERR\_NUM!
)
)
pause
goto :OPT\_BCD\_MENU

:BCD\_RENAME
cls
call :BUILD\_BCD\_OPT
if "!IS\_ADMIN!"=="1" (
bcdedit !BCD\_OPT! /enum osloader
) else (
echo \[NoAdmin] bcdedit /enum skipped; enter GUID manually \[e.g. {current}].
)
echo ----------------------------------------------------------------------------
set "IN\_GUID="
set /p "IN\_GUID=GUID \[with braces]: "
call :CLEAN\_INPUT IN\_GUID
if not defined IN\_GUID goto :OPT\_BCD\_MENU
call :IS\_SAFE\_GUID IN\_GUID \_G\_OK
if "!\_G\_OK!"=="0" (echo !L\_ERR\_GUID! \& pause \& goto :OPT\_BCD\_MENU)
set "IN\_DESC="
set /p "IN\_DESC=New display name: "
call :CLEAN\_INPUT IN\_DESC
if not defined IN\_DESC goto :OPT\_BCD\_MENU
set "\_RUN\_CMD=bcdedit"
if defined BCD\_OPT set "\_RUN\_CMD=!\_RUN\_CMD! !BCD\_OPT!"
set "\_RUN\_CMD=!\_RUN\_CMD! /set !IN\_GUID! description "!IN\_DESC!""
call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_BCD\_MENU

:BCD\_DELETE
cls
call :BUILD\_BCD\_OPT
if "!IS\_ADMIN!"=="1" (
bcdedit !BCD\_OPT! /enum osloader
) else (
echo \[NoAdmin] bcdedit /enum skipped; enter GUID manually.
)
echo ----------------------------------------------------------------------------
set "IN\_GUID="
set /p "IN\_GUID=GUID to delete: "
call :CLEAN\_INPUT IN\_GUID
if not defined IN\_GUID goto :OPT\_BCD\_MENU
call :IS\_SAFE\_GUID IN\_GUID \_G\_OK
if "!\_G\_OK!"=="0" (echo !L\_ERR\_GUID! \& pause \& goto :OPT\_BCD\_MENU)
set "\_RUN\_CMD=bcdedit"
if defined BCD\_OPT set "\_RUN\_CMD=!\_RUN\_CMD! !BCD\_OPT!"
set "\_RUN\_CMD=!\_RUN\_CMD! /delete !IN\_GUID!"
if "!READ\_ONLY!"=="1" (
call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_BCD\_MENU
)
set "DEL\_CONF="
set /p "DEL\_CONF=Type DELETE to confirm: "
call :CLEAN\_INPUT DEL\_CONF
if /i "!DEL\_CONF!"=="DELETE" call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_BCD\_MENU

:BCD\_SET\_STORE
cls
call :RUN\_DP VOL
echo ----------------------------------------------------------------------------
set "IN\_BDRV="
set /p "IN\_BDRV=Boot/EFI Drive \[e.g. S] or DEFAULT: "
call :CLEAN\_INPUT IN\_BDRV
if not defined IN\_BDRV goto :OPT\_BCD\_MENU
if /i "!IN\_BDRV!"=="DEFAULT" (set "BCD\_STORE=" \& goto :OPT\_BCD\_MENU)
call :NORM\_DRIVE IN\_BDRV
if not defined IN\_BDRV goto :OPT\_BCD\_MENU
if "%IS\_WINPE%"=="1" if /i "!IN\_BDRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_BCD\_MENU)
if "!READ\_ONLY!"=="1" (
set "BCD\_STORE=!IN\_BDRV!\\EFI\\Microsoft\\Boot\\BCD"
echo \[READ-ONLY] Virtual BCD Store set to: !BCD\_STORE!
pause
goto :OPT\_BCD\_MENU
)
if exist "!IN\_BDRV!\\EFI\\Microsoft\\Boot\\BCD" (
set "BCD\_STORE=!IN\_BDRV!\\EFI\\Microsoft\\Boot\\BCD"
) else if exist "!IN\_BDRV!\\Boot\\BCD" (
set "BCD\_STORE=!IN\_BDRV!\\Boot\\BCD"
) else (
echo !L\_ERR\_NOTFOUND! BCD
)
pause
goto :OPT\_BCD\_MENU

:: ============================================================================
:: \[7] BitLocker Control and Management \[Preview + Copy + Key Masking]
:: ============================================================================
:OPT\_BITLOCKER\_MENU
cls
echo ============================================================================
echo  \[7] !L\_M7!
echo ============================================================================
echo   Disable Auto BitLocker \[!NO\_BITLOCKER!]  ^|  manage-bde.exe \[!HAS\_BDE!]
echo ----------------------------------------------------------------------------
echo   \[1] !L\_BL1! \[!NO\_BITLOCKER!]
echo   \[2] !L\_BL2!
echo   \[3] !L\_BL3!
echo   \[4] !L\_BL4!
echo   \[5] !L\_BL5!
echo   \[6] !L\_BL6!
echo   \[7] !L\_BL7!
echo   \[C] !L\_COPY\_PREV!   ^|   \[0] !L\_BACK!
echo ----------------------------------------------------------------------------
echo   \[!L\_PREV\_HDR!]
set "\_PT=!TARGET\_DRV!"
if not defined \_PT set "\_PT=<Target>"
set "\_P\_BLREG=reg add "HKLM\\SYSTEM\\CurrentControlSet\\Control\\BitLocker" /v PreventDeviceEncryption /t REG\_DWORD /d 1 /f"
if "!NO\_BITLOCKER!"=="Y" (
echo    Reg  : reg add "...\\Control\\BitLocker" /v PreventDeviceEncryption /d 1
echo    Tgt  : !\_PT!\\Windows\\System32\\config\\SYSTEM \[Auto Encryption OFF]
) else (
echo    Reg  : \[Disabled - OS Default BitLocker behavior on !\_PT!]
)
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
echo ============================================================================
set "BL\_SEL="
set /p "BL\_SEL=!L\_P\_OPT! "
call :CLEAN\_INPUT BL\_SEL

if "!BL\_SEL!"=="1" (if "!NO\_BITLOCKER!"=="Y" (set "NO\_BITLOCKER=N") else (set "NO\_BITLOCKER=Y") \& goto :OPT\_BITLOCKER\_MENU)
if "!BL\_SEL!"=="2" goto :BL\_OFFLINE\_REG
if "!BL\_SEL!"=="3" goto :BL\_STATUS
if "!BL\_SEL!"=="4" goto :BL\_UNLOCK
if "!BL\_SEL!"=="5" goto :BL\_TURN\_OFF
if "!BL\_SEL!"=="6" goto :BL\_SUSPEND\_RESUME
if "!BL\_SEL!"=="7" goto :BL\_TURN\_ON
if /i "!BL\_SEL!"=="C" (call :COPY\_SINGLE\_VAR \_P\_BLREG "BitLocker Reg" \& goto :OPT\_BITLOCKER\_MENU)
if "!BL\_SEL!"=="0" goto :MAIN\_MENU
goto :OPT\_BITLOCKER\_MENU

:BL\_OFFLINE\_REG
cls
call :RUN\_DP VOL
set "BL\_DRV=!TARGET\_DRV!"
if not defined BL\_DRV if "%IS\_WINPE%"=="0" set "BL\_DRV=%SystemDrive%"
set "IN\_BLD="
set /p "IN\_BLD=!L\_P\_WIN\_DRV! \[!BL\_DRV!]: "
call :CLEAN\_INPUT IN\_BLD
if defined IN\_BLD set "BL\_DRV=!IN\_BLD!"
if not defined BL\_DRV goto :OPT\_BITLOCKER\_MENU
call :NORM\_DRIVE BL\_DRV
if not defined BL\_DRV goto :OPT\_BITLOCKER\_MENU
if "%IS\_WINPE%"=="1" if /i "!BL\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_BITLOCKER\_MENU)
echo   \[1] PreventDeviceEncryption = 1 \[Disable Auto]
echo   \[2] PreventDeviceEncryption = 0 \[OS Default]
set "BL\_ACT="
set /p "BL\_ACT=Select \[1/2]: "
call :CLEAN\_INPUT BL\_ACT
if "!BL\_ACT!"=="1" call :APPLY\_BITLOCKER\_POLICY "!BL\_DRV!" 1
if "!BL\_ACT!"=="2" call :APPLY\_BITLOCKER\_POLICY "!BL\_DRV!" 0
pause
goto :OPT\_BITLOCKER\_MENU

:BL\_STATUS
cls
if "%HAS\_BDE%"=="0" (echo \[INFO] manage-bde.exe not available. \& pause \& goto :OPT\_BITLOCKER\_MENU)
set "\_RUN\_CMD=manage-bde -status"
call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_BITLOCKER\_MENU

:BL\_UNLOCK
cls
if "%HAS\_BDE%"=="0" (echo \[INFO] manage-bde.exe not available. \& pause \& goto :OPT\_BITLOCKER\_MENU)
if "!IS\_ADMIN!"=="1" manage-bde -status
set "UL\_DRV="
set /p "UL\_DRV=!L\_P\_DRV! "
call :CLEAN\_INPUT UL\_DRV
if not defined UL\_DRV goto :OPT\_BITLOCKER\_MENU
call :NORM\_DRIVE UL\_DRV
if not defined UL\_DRV goto :OPT\_BITLOCKER\_MENU
echo   \[1] 48-digit Recovery Key   \[2] Password
set "UL\_MODE="
set /p "UL\_MODE=Select \[1/2]: "
call :CLEAN\_INPUT UL\_MODE
if "!UL\_MODE!"=="1" (
set "UL\_KEY="
set /p "UL\_KEY=Recovery Key \[with hyphens]: "
call :CLEAN\_INPUT UL\_KEY
if defined UL\_KEY (
set "\_RUN\_CMD=manage-bde -unlock !UL\_DRV! -RecoveryPassword !UL\_KEY!"
set "\_MASK\_CMD=manage-bde -unlock !UL\_DRV! -RecoveryPassword \[REDACTED]"
call :EXEC\_VAR \_RUN\_CMD \_MASK\_CMD
set "UL\_KEY="
)
) else if "!UL\_MODE!"=="2" (
set "\_RUN\_CMD=manage-bde -unlock !UL\_DRV! -Password"
call :EXEC\_VAR \_RUN\_CMD
)
pause
goto :OPT\_BITLOCKER\_MENU

:BL\_TURN\_OFF
cls
if "%HAS\_BDE%"=="0" (echo \[INFO] manage-bde.exe not available. \& pause \& goto :OPT\_BITLOCKER\_MENU)
if "!IS\_ADMIN!"=="1" manage-bde -status
set "OFF\_DRV="
set /p "OFF\_DRV=!L\_P\_DRV! "
call :CLEAN\_INPUT OFF\_DRV
if not defined OFF\_DRV goto :OPT\_BITLOCKER\_MENU
call :NORM\_DRIVE OFF\_DRV
if defined OFF\_DRV (
set "\_RUN\_CMD=manage-bde -off !OFF\_DRV!"
call :EXEC\_VAR \_RUN\_CMD
)
pause
goto :OPT\_BITLOCKER\_MENU

:BL\_SUSPEND\_RESUME
cls
if "%HAS\_BDE%"=="0" (echo \[INFO] manage-bde.exe not available. \& pause \& goto :OPT\_BITLOCKER\_MENU)
set "SR\_DRV="
set /p "SR\_DRV=!L\_P\_DRV! "
call :CLEAN\_INPUT SR\_DRV
if not defined SR\_DRV goto :OPT\_BITLOCKER\_MENU
call :NORM\_DRIVE SR\_DRV
if not defined SR\_DRV goto :OPT\_BITLOCKER\_MENU
echo   \[1] Suspend   \[2] Resume
set "SR\_ACT="
set /p "SR\_ACT=Select \[1/2]: "
call :CLEAN\_INPUT SR\_ACT
if "!SR\_ACT!"=="1" (
set "\_RUN\_CMD=manage-bde -protectors -disable !SR\_DRV!"
call :EXEC\_VAR \_RUN\_CMD
)
if "!SR\_ACT!"=="2" (
set "\_RUN\_CMD=manage-bde -protectors -enable !SR\_DRV!"
call :EXEC\_VAR \_RUN\_CMD
)
pause
goto :OPT\_BITLOCKER\_MENU

:BL\_TURN\_ON
cls
if "%HAS\_BDE%"=="0" (echo \[INFO] manage-bde.exe not available. \& pause \& goto :OPT\_BITLOCKER\_MENU)
if "%IS\_WINPE%"=="1" echo \[WARNING] Turning on BitLocker in WinPE usually fails. Boot Windows first.
set "ON\_DRV="
set /p "ON\_DRV=!L\_P\_DRV! "
call :CLEAN\_INPUT ON\_DRV
if not defined ON\_DRV goto :OPT\_BITLOCKER\_MENU
call :NORM\_DRIVE ON\_DRV
if not defined ON\_DRV goto :OPT\_BITLOCKER\_MENU
set "\_RUN\_CMD=manage-bde -on !ON\_DRV! -UsedSpaceOnly -RecoveryPassword"
if "!READ\_ONLY!"=="1" (
call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_BITLOCKER\_MENU
)
set "ON\_CONF="
set /p "ON\_CONF=Type YES to encrypt !ON\_DRV!: "
call :CLEAN\_INPUT ON\_CONF
if /i "!ON\_CONF!"=="YES" call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_BITLOCKER\_MENU

:: ============================================================================
:: \[8] OOBE Unattend XML Control \[Preview + Copy]
:: ============================================================================
:OPT\_OOBE\_MENU
cls
echo ============================================================================
echo  \[8] !L\_M8!
echo ============================================================================
echo   Auto-Apply \[!SKIP\_OOBE!] ^| Mode \[!OOBE\_MODE!] ^| Arch \[!OOBE\_ARCH!] ^| User \[!OOBE\_USER!]
echo   ComputerName \[!OOBE\_COMPNAME!] ^| FirstLogon \[!OOBE\_FIRSTLOGON!]
echo ----------------------------------------------------------------------------
echo   \[1] !L\_OB1! \[!SKIP\_OOBE!]
echo   \[2] !L\_OB2! \[!OOBE\_MODE!]
echo   \[3] !L\_OB3!
echo   \[4] !L\_OB4!
echo   \[5] !L\_OB5!
echo   \[6] !L\_OB6! \[!OOBE\_ARCH!]
echo   \[7] !L\_OB7!
echo   \[8] !L\_OB8!
echo   \[C] !L\_COPY\_PREV! \[BypassNRO Reg]   ^|   \[0] !L\_BACK!
echo ----------------------------------------------------------------------------
echo   \[!L\_PREV\_HDR!]
set "\_PT=!TARGET\_DRV!"
if not defined \_PT set "\_PT=<Target>"
set "\_P\_NRO=reg add "HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\OOBE" /v BypassNRO /t REG\_DWORD /d 1 /f"
if "!SKIP\_OOBE!"=="Y" (
set "\_P\_O1=!\_PT!\\Windows\\Panther\\unattend.xml \[!OOBE\_ARCH!]"
set "\_P\_O2=HideOnline=true / HideWiFi=true / Account=!OOBE\_MODE!"
if /i "!OOBE\_MODE!"=="USER" set "\_P\_O2=!\_P\_O2!(!OOBE\_USER!)"
if defined OOBE\_COMPNAME set "\_P\_O2=!\_P\_O2! / PC=!OOBE\_COMPNAME!"
call :FMT\_TRUNC \_P\_O1 \_PO1 63
call :FMT\_TRUNC \_P\_O2 \_PO2 63
echo    XML  : !\_PO1!
echo    Rule : !\_PO2!
echo    Reg  : reg add "...\\CurrentVersion\\OOBE" /v BypassNRO /d 1
) else (
echo    OOBE : \[Disabled - OS Default OOBE]
)
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
echo ============================================================================
set "OOBE\_SEL="
set /p "OOBE\_SEL=!L\_P\_OPT! "
call :CLEAN\_INPUT OOBE\_SEL

if "!OOBE\_SEL!"=="1" (if "!SKIP\_OOBE!"=="Y" (set "SKIP\_OOBE=N") else (set "SKIP\_OOBE=Y") \& goto :OPT\_OOBE\_MENU)
if "!OOBE\_SEL!"=="2" (if /i "!OOBE\_MODE!"=="PROMPT" (set "OOBE\_MODE=USER") else (set "OOBE\_MODE=PROMPT") \& goto :OPT\_OOBE\_MENU)
if "!OOBE\_SEL!"=="3" goto :OOBE\_SET\_USER
if "!OOBE\_SEL!"=="4" goto :OOBE\_SET\_COMP
if "!OOBE\_SEL!"=="5" goto :OOBE\_SET\_SCRIPT
if "!OOBE\_SEL!"=="6" goto :OOBE\_SET\_ARCH
if "!OOBE\_SEL!"=="7" goto :OOBE\_APPLY\_NOW
if "!OOBE\_SEL!"=="8" goto :OOBE\_REMOVE\_NOW
if /i "!OOBE\_SEL!"=="C" (call :COPY\_SINGLE\_VAR \_P\_NRO "BypassNRO Reg" \& goto :OPT\_OOBE\_MENU)
if "!OOBE\_SEL!"=="0" goto :MAIN\_MENU
goto :OPT\_OOBE\_MENU

:OOBE\_SET\_USER
set "IN\_OU="
set /p "IN\_OU=Username \[A-Z 0-9 \_ -, avoid Administrator/Guest, Enter=!OOBE\_USER!]: "
call :CLEAN\_INPUT IN\_OU
set "\_NEW\_USER=!OOBE\_USER!"
if defined IN\_OU (
call :IS\_SAFE\_USER IN\_OU \_OU\_OK
if "!\_OU\_OK!"=="1" (
set "\_RESV=0"
if /i "!IN\_OU!"=="Administrator" set "\_RESV=1"
if /i "!IN\_OU!"=="Guest" set "\_RESV=1"
if /i "!IN\_OU!"=="DefaultAccount" set "\_RESV=1"
if /i "!IN\_OU!"=="WDAGUtilityAccount" set "\_RESV=1"
if "!\_RESV!"=="1" (
echo !L\_ERR\_RESERVE\_USR! \[!IN\_OU!]
pause
goto :OPT\_OOBE\_MENU
)
set "\_NEW\_USER=!IN\_OU!"
) else (
echo \[ERROR] Invalid chars \[A-Z, 0-9, \_, -, max 20 chars].
pause
goto :OPT\_OOBE\_MENU
)
)
set "IN\_OP="
set /p "IN\_OP=Password \[A-Z 0-9 \_ - . @ # +, CLEAR for blank, Enter keeps]: "
call :CLEAN\_INPUT IN\_OP
if /i "!IN\_OP!"=="CLEAR" (
set "OOBE\_PASS="
) else if defined IN\_OP (
call :IS\_SAFE\_PASS IN\_OP \_OP\_OK
if "!\_OP\_OK!"=="1" (
set "OOBE\_PASS=!IN\_OP!"
) else (
echo \[ERROR] Password contains unsupported characters.
pause
goto :OPT\_OOBE\_MENU
)
)
set "OOBE\_USER=!\_NEW\_USER!"
set "OOBE\_MODE=USER"
goto :OPT\_OOBE\_MENU

:OOBE\_SET\_COMP
set "IN\_CN="
set /p "IN\_CN=Computer Name \[1-15 chars, at least 1 letter, CLEAR resets]: "
call :CLEAN\_INPUT IN\_CN
if not defined IN\_CN goto :OPT\_OOBE\_MENU
if /i "!IN\_CN!"=="CLEAR" (set "OOBE\_COMPNAME=" \& goto :OPT\_OOBE\_MENU)
call :IS\_SAFE\_COMP IN\_CN \_CN\_OK
if "!\_CN\_OK!"=="1" (
set "OOBE\_COMPNAME=!IN\_CN!"
) else (
echo \[ERROR] Invalid NetBIOS name \[1-15 chars, A-Z 0-9 hyphen, must include a letter].
pause
)
goto :OPT\_OOBE\_MENU

:OOBE\_SET\_SCRIPT
set "IN\_FL="
set /p "IN\_FL=FirstLogon .cmd/.bat path \[CLEAR resets]: "
call :CLEAN\_INPUT IN\_FL
if not defined IN\_FL goto :OPT\_OOBE\_MENU
if /i "!IN\_FL!"=="CLEAR" (set "OOBE\_FIRSTLOGON=" \& goto :OPT\_OOBE\_MENU)
if not exist "!IN\_FL!" (
if "!READ\_ONLY!"=="1" (
echo \[READ-ONLY] !L\_RO\_ALLOW\_PATH!
pause
) else (
echo !L\_ERR\_NOTFOUND!
pause
goto :OPT\_OOBE\_MENU
)
)
set "OOBE\_FIRSTLOGON=!IN\_FL!"
goto :OPT\_OOBE\_MENU

:OOBE\_SET\_ARCH
set "IN\_AR="
set /p "IN\_AR=Architecture \[1=AUTO, 2=amd64, 3=arm64]: "
call :CLEAN\_INPUT IN\_AR
if "!IN\_AR!"=="1" set "OOBE\_ARCH=AUTO"
if "!IN\_AR!"=="2" set "OOBE\_ARCH=amd64"
if "!IN\_AR!"=="3" set "OOBE\_ARCH=arm64"
goto :OPT\_OOBE\_MENU

:OOBE\_APPLY\_NOW
cls
call :RUN\_DP VOL
set "OA\_DRV=!TARGET\_DRV!"
set "IN\_OAD="
set /p "IN\_OAD=!L\_P\_WIN\_DRV! \[!OA\_DRV!]: "
call :CLEAN\_INPUT IN\_OAD
if defined IN\_OAD set "OA\_DRV=!IN\_OAD!"
if not defined OA\_DRV goto :OPT\_OOBE\_MENU
call :NORM\_DRIVE OA\_DRV
if not defined OA\_DRV goto :OPT\_OOBE\_MENU
if "%IS\_WINPE%"=="1" if /i "!OA\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_OOBE\_MENU)
if "%IS\_WINPE%"=="0" if /i "!OA\_DRV!"=="%SystemDrive%" (echo !L\_ERR\_SYSDRV! \& pause \& goto :OPT\_OOBE\_MENU)
call :APPLY\_OOBE\_UNATTEND "!OA\_DRV!"
pause
goto :OPT\_OOBE\_MENU

:OOBE\_REMOVE\_NOW
cls
call :RUN\_DP VOL
set "OR\_DRV=!TARGET\_DRV!"
set "IN\_ORD="
set /p "IN\_ORD=!L\_P\_WIN\_DRV! \[!OR\_DRV!]: "
call :CLEAN\_INPUT IN\_ORD
if defined IN\_ORD set "OR\_DRV=!IN\_ORD!"
if not defined OR\_DRV goto :OPT\_OOBE\_MENU
call :NORM\_DRIVE OR\_DRV
if not defined OR\_DRV goto :OPT\_OOBE\_MENU
if "%IS\_WINPE%"=="1" if /i "!OR\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_OOBE\_MENU)
if "!READ\_ONLY!"=="1" (
set "\_RUN\_CMD=del /f /q "!OR\_DRV!\\Windows\\Panther\\unattend.xml" "!OR\_DRV!\\Windows\\Panther\\autounattend.xml""
call :EXEC\_VAR \_RUN\_CMD
pause
goto :OPT\_OOBE\_MENU
)
set "\_RM\_ANY=0"
if exist "!OR\_DRV!\\Windows\\Panther\\unattend.xml" (
set "\_RUN\_CMD=del /f /q "!OR\_DRV!\\Windows\\Panther\\unattend.xml""
call :EXEC\_VAR \_RUN\_CMD
echo \[OK] Removed unattend.xml
set "\_RM\_ANY=1"
)
if exist "!OR\_DRV!\\Windows\\Panther\\autounattend.xml" (
set "\_RUN\_CMD=del /f /q "!OR\_DRV!\\Windows\\Panther\\autounattend.xml""
call :EXEC\_VAR \_RUN\_CMD
echo \[OK] Removed autounattend.xml
set "\_RM\_ANY=1"
)
if "!\_RM\_ANY!"=="0" echo \[INFO] No unattend.xml found under !OR\_DRV!\\Windows\\Panther.
pause
goto :OPT\_OOBE\_MENU

:: ============================================================================
:: \[O] Optimize and Debloat \[Preview + Copy]
:: ============================================================================
:OPT\_OPTIMIZE\_MENU
cls
echo ============================================================================
echo  \[O] !L\_MO!
echo ============================================================================
echo   !L\_OPT\_DESC!
echo   Install Step - Disable Ads/Telemetry : \[!NO\_ADS!]
echo   Install Step - Remove Bloatware Appx : \[!DEBLOAT\_APPX!]
echo ----------------------------------------------------------------------------
echo   \[1] !L\_OP1! \[!NO\_ADS!]
echo   \[2] !L\_OP2! \[!DEBLOAT\_APPX!]
echo   \[3] !L\_OP3!
echo   \[4] !L\_OP4!
echo   \[5] !L\_OP5!
echo   \[6] !L\_OP6!
echo   \[C] !L\_COPY\_PREV! \[DISM List Appx]   ^|   \[0] !L\_BACK!
echo ----------------------------------------------------------------------------
echo   \[!L\_PREV\_HDR!]
set "\_PT=!TARGET\_DRV!"
if not defined \_PT set "\_PT=<Target>"
set "\_P\_APX=dism /English /Image:!\_PT!\\ /Get-ProvisionedAppxPackages"
if "!NO\_ADS!"=="Y" (
echo    Ads  : reg add \[SOFTWARE+DefaultUser+DiagTrack: 28 keys on !\_PT!]
) else (
echo    Ads  : \[Off on Install - use Option 3 to apply now]
)
if "!DEBLOAT\_APPX!"=="Y" (
echo    Appx : dism /Image:!\_PT!\\ /Remove-ProvisionedAppxPackage \[Safe Preset]
) else (
echo    Appx : \[Off on Install - use Option 5/6 to run now]
)
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
echo ============================================================================
set "OP\_SEL="
set /p "OP\_SEL=!L\_P\_OPT! "
call :CLEAN\_INPUT OP\_SEL

if "!OP\_SEL!"=="1" (if "!NO\_ADS!"=="N" (set "NO\_ADS=Y") else (set "NO\_ADS=N") \& goto :OPT\_OPTIMIZE\_MENU)
if "!OP\_SEL!"=="2" (if "!DEBLOAT\_APPX!"=="N" (set "DEBLOAT\_APPX=Y") else (set "DEBLOAT\_APPX=N") \& goto :OPT\_OPTIMIZE\_MENU)
if "!OP\_SEL!"=="3" goto :OP\_ADS\_NOW
if "!OP\_SEL!"=="4" goto :OP\_APPX\_LIST
if "!OP\_SEL!"=="5" goto :OP\_APPX\_PRESET\_NOW
if "!OP\_SEL!"=="6" goto :OP\_APPX\_CUSTOM\_NOW
if /i "!OP\_SEL!"=="C" (call :COPY\_SINGLE\_VAR \_P\_APX "Get-ProvisionedAppxPackages" \& goto :OPT\_OPTIMIZE\_MENU)
if "!OP\_SEL!"=="0" goto :MAIN\_MENU
goto :OPT\_OPTIMIZE\_MENU

:OP\_ADS\_NOW
cls
call :RUN\_DP VOL
set "AD\_DRV=!TARGET\_DRV!"
if not defined AD\_DRV if "%IS\_WINPE%"=="0" set "AD\_DRV=%SystemDrive%"
set "IN\_ADD="
set /p "IN\_ADD=!L\_P\_WIN\_DRV! \[!AD\_DRV!]: "
call :CLEAN\_INPUT IN\_ADD
if defined IN\_ADD set "AD\_DRV=!IN\_ADD!"
if not defined AD\_DRV goto :OPT\_OPTIMIZE\_MENU
call :NORM\_DRIVE AD\_DRV
if not defined AD\_DRV goto :OPT\_OPTIMIZE\_MENU
if "%IS\_WINPE%"=="1" if /i "!AD\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_OPTIMIZE\_MENU)
call :APPLY\_ADS\_TELEMETRY "!AD\_DRV!"
pause
goto :OPT\_OPTIMIZE\_MENU

:OP\_APPX\_LIST
cls
call :RUN\_DP VOL
set "AP\_DRV=!TARGET\_DRV!"
if not defined AP\_DRV if "%IS\_WINPE%"=="0" set "AP\_DRV=%SystemDrive%"
set "IN\_APD="
set /p "IN\_APD=!L\_P\_WIN\_DRV! \[!AP\_DRV!]: "
call :CLEAN\_INPUT IN\_APD
if defined IN\_APD set "AP\_DRV=!IN\_APD!"
if not defined AP\_DRV goto :OPT\_OPTIMIZE\_MENU
call :NORM\_DRIVE AP\_DRV
if not defined AP\_DRV goto :OPT\_OPTIMIZE\_MENU
if "%IS\_WINPE%"=="1" if /i "!AP\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_OPTIMIZE\_MENU)
echo.
set "\_D\_TGT=/Image:!AP\_DRV!"
if "%IS\_WINPE%"=="0" if /i "!AP\_DRV!"=="%SystemDrive%" set "\_D\_TGT=/Online"
set "\_AP\_SUM=dism /English !\_D\_TGT! /Get-ProvisionedAppxPackages"
call :ANNOUNCE\_CMD \_AP\_SUM
if "!READ\_ONLY!"=="1" (
call :FINISH\_CMD \_AP\_SUM 0
pause
goto :OPT\_OPTIMIZE\_MENU
)
dism /English !\_D\_TGT! /Get-ProvisionedAppxPackages > "!APPX\_TMP!" 2>\&1
set "\_AP\_RC=!ERRORLEVEL!"
call :FINISH\_CMD \_AP\_SUM !\_AP\_RC!
if not "!\_AP\_RC!"=="0" (
echo \[ERROR] DISM /Get-ProvisionedAppxPackages failed \[Code: !\_AP\_RC!].
echo         Older WinPE may not support servicing newer Windows 11 images.
) else (
findstr /i /b "PackageName" "!APPX\_TMP!"
if errorlevel 1 echo \[INFO] No provisioned Appx packages found.
)
del /f /q "!APPX\_TMP!" >nul 2>\&1
echo ----------------------------------------------------------------------------
pause
goto :OPT\_OPTIMIZE\_MENU

:OP\_APPX\_PRESET\_NOW
cls
call :RUN\_DP VOL
set "AP\_DRV=!TARGET\_DRV!"
if not defined AP\_DRV if "%IS\_WINPE%"=="0" set "AP\_DRV=%SystemDrive%"
set "IN\_APD="
set /p "IN\_APD=!L\_P\_WIN\_DRV! \[!AP\_DRV!]: "
call :CLEAN\_INPUT IN\_APD
if defined IN\_APD set "AP\_DRV=!IN\_APD!"
if not defined AP\_DRV goto :OPT\_OPTIMIZE\_MENU
call :NORM\_DRIVE AP\_DRV
if not defined AP\_DRV goto :OPT\_OPTIMIZE\_MENU
if "%IS\_WINPE%"=="1" if /i "!AP\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_OPTIMIZE\_MENU)
if "!READ\_ONLY!"=="1" (
call :APPLY\_DEBLOAT\_PRESET "!AP\_DRV!"
pause
goto :OPT\_OPTIMIZE\_MENU
)
echo.
echo Safe Preset targets: Bing, Clipchamp, Xbox, Solitaire, Teams, Copilot,
echo FeedbackHub, GetHelp, OfficeHub, YourPhone, Zune, Maps, People, etc.
echo \[Keeps Store, Calculator, Photos, Notepad, Terminal, Codecs, VCLibs]
set "AP\_CONF="
set /p "AP\_CONF=Type YES to remove preset bloatware on !AP\_DRV!: "
call :CLEAN\_INPUT AP\_CONF
if /i "!AP\_CONF!"=="YES" call :APPLY\_DEBLOAT\_PRESET "!AP\_DRV!"
pause
goto :OPT\_OPTIMIZE\_MENU

:OP\_APPX\_CUSTOM\_NOW
cls
call :RUN\_DP VOL
set "AP\_DRV=!TARGET\_DRV!"
if not defined AP\_DRV if "%IS\_WINPE%"=="0" set "AP\_DRV=%SystemDrive%"
set "IN\_APD="
set /p "IN\_APD=!L\_P\_WIN\_DRV! \[!AP\_DRV!]: "
call :CLEAN\_INPUT IN\_APD
if defined IN\_APD set "AP\_DRV=!IN\_APD!"
if not defined AP\_DRV goto :OPT\_OPTIMIZE\_MENU
call :NORM\_DRIVE AP\_DRV
if not defined AP\_DRV goto :OPT\_OPTIMIZE\_MENU
if "%IS\_WINPE%"=="1" if /i "!AP\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_OPTIMIZE\_MENU)

set "AP\_KW="
set /p "AP\_KW=Enter keyword to match \[e.g. Xbox, Bing, Clipchamp]: "
call :CLEAN\_INPUT AP\_KW
if not defined AP\_KW goto :OPT\_OPTIMIZE\_MENU

set "\_D\_TGT=/Image:!AP\_DRV!"
if "%IS\_WINPE%"=="0" if /i "!AP\_DRV!"=="%SystemDrive%" set "\_D\_TGT=/Online"

if "!READ\_ONLY!"=="1" (
set "\_KW\_SUM=dism /English !\_D\_TGT! /Remove-ProvisionedAppxPackage \[Keyword:!AP\_KW!]"
call :ANNOUNCE\_CMD \_KW\_SUM
call :FINISH\_CMD \_KW\_SUM 0
pause
goto :OPT\_OPTIMIZE\_MENU
)

dism /English !\_D\_TGT! /Get-ProvisionedAppxPackages > "!APPX\_TMP!" 2>\&1
if errorlevel 1 (
echo \[ERROR] DISM /Get-ProvisionedAppxPackages failed \[Code: !ERRORLEVEL!].
echo         Older WinPE may not support servicing newer Windows 11 images.
del /f /q "!APPX\_TMP!" >nul 2>\&1
pause
goto :OPT\_OPTIMIZE\_MENU
)

echo.
echo Matching packages on !AP\_DRV!:
set "\_MC=0"
for /f "tokens=2 delims=:" %%P in ('findstr /i /b "PackageName" "!APPX\_TMP!"') do (
set "\_PKG=%%P"
set "\_PKG=!\_PKG: =!"
echo !\_PKG! | findstr /i /l /c:"!AP\_KW!" >nul
if not errorlevel 1 (
set /a \_MC+=1
set "*MP*!\_MC!=!\_PKG!"
echo   \[!\_MC!] !\_PKG!
)
)
del /f /q "!APPX\_TMP!" >nul 2>\&1
if "!\_MC!"=="0" (
echo \[INFO] No provisioned packages matched "!AP\_KW!".
pause
goto :OPT\_OPTIMIZE\_MENU
)
echo.
set "AP\_CONF="
set /p "AP\_CONF=Type YES to remove all !\_MC! matched package\[s]: "
call :CLEAN\_INPUT AP\_CONF
if /i not "!AP\_CONF!"=="YES" goto :OPT\_OPTIMIZE\_MENU

set "\_K\_OK=0"
set "\_K\_NG=0"
set "\_KW\_SUM=dism !\_D\_TGT! /Remove-ProvisionedAppxPackage \[kw:!AP\_KW!, cnt:!\_MC!]"
call :ANNOUNCE\_CMD \_KW\_SUM
for /L %%K in (1,1,!\_MC!) do (
echo   \[CMD] dism /English !\_D\_TGT! /Remove-ProvisionedAppxPackage /PackageName:!*MP*%%K!
>>"!LOG\_FILE!" echo \[%DATE% %TIME%] CMD: dism /English !\_D\_TGT! /Remove-ProvisionedAppxPackage /PackageName:!*MP*%%K!
dism /English !\_D\_TGT! /Remove-ProvisionedAppxPackage /PackageName:!*MP*%%K! >nul
if not errorlevel 1 (
echo   \[OK] Removed !*MP*%%K!
set /a \_K\_OK+=1
) else (
echo   \[WARN] Failed \[Code: !ERRORLEVEL!]
set /a \_K\_NG+=1
)
)
set "\_KW\_SUM=dism !\_D\_TGT! /Remove-Appx \[kw:!AP\_KW! OK:!\_K\_OK! Fail:!\_K\_NG!]"
call :FINISH\_CMD \_KW\_SUM !\_K\_NG!
pause
goto :OPT\_OPTIMIZE\_MENU

:: ============================================================================
:: \[W] Windows To Go \[WTG] Mode and USB Disk Prep \[Preview + Copy]
:: ============================================================================
:OPT\_WTG\_MENU
call :BUILD\_INSTALL\_CMDS
cls
echo ============================================================================
echo  \[W] !L\_MW!
echo ============================================================================
echo   WTG Install Mode           : \[!WTG\_MODE!] \[PortableOperatingSystem=1, No FastStartup]
echo   Shield Host Internal Disks : \[!WTG\_SAN\_SHIELD!] \[SanPolicy=4]
echo   Current Target / Boot      : \[!TARGET\_DRV!] / \[!BOOT\_DRV!] \[FW: !FW\_MODE!]
echo ----------------------------------------------------------------------------
echo   \[1] !L\_WT1! \[!WTG\_MODE!]
echo   \[2] !L\_WT2! \[!WTG\_SAN\_SHIELD!]
echo   \[3] !L\_WT3!
echo   \[4] !L\_WT4!
echo   \[5] !L\_WT5!
echo   \[C] !L\_COPY\_PREV! \[WTG BCDBoot]   ^|   \[0] !L\_BACK!
echo ----------------------------------------------------------------------------
echo   \[!L\_PREV\_HDR!]
set "\_PT=!TARGET\_DRV!"
if not defined \_PT set "\_PT=<Target>"
if "!WTG\_MODE!"=="Y" (
echo    Reg  : PortableOS=1 / Hiberboot=0 / Hibernate=0 / SanPolicy=!WTG\_SAN\_SHIELD! \[!\_PT!]
if defined PREV\_BCD (
call :FMT\_TRUNC PREV\_BCD \_PB 63
echo    Boot : !\_PB!
) else (
echo    Boot : \[BCDBoot Disabled]
)
) else (
echo    WTG  : \[Off - toggle Option 1 or prep USB in Option 3/4]
)
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
echo ============================================================================
set "WT\_SEL="
set /p "WT\_SEL=!L\_P\_OPT! "
call :CLEAN\_INPUT WT\_SEL

if "!WT\_SEL!"=="1" (
if "!WTG\_MODE!"=="N" (set "WTG\_MODE=Y" \& set "KEEP\_DEF=Y") else (set "WTG\_MODE=N")
goto :OPT\_WTG\_MENU
)
if "!WT\_SEL!"=="2" (
if "!WTG\_SAN\_SHIELD!"=="Y" (set "WTG\_SAN\_SHIELD=N") else (set "WTG\_SAN\_SHIELD=Y")
goto :OPT\_WTG\_MENU
)
if "!WT\_SEL!"=="3" goto :WTG\_PART\_MBR
if "!WT\_SEL!"=="4" goto :WTG\_PART\_GPT
if "!WT\_SEL!"=="5" goto :WTG\_APPLY\_NOW
if /i "!WT\_SEL!"=="C" (
if defined PREV\_BCD (call :COPY\_SINGLE\_VAR PREV\_BCD "WTG BCDBoot") else (set "CLIP\_MSG=\[INFO] BCDBoot is disabled.")
goto :OPT\_WTG\_MENU
)
if "!WT\_SEL!"=="0" goto :MAIN\_MENU
goto :OPT\_WTG\_MENU

:WTG\_PART\_MBR
cls
echo ============================================================================
echo  !L\_WARN\_WIPE! \[WTG MBR Dual-Boot: UEFI + Legacy BIOS]
echo ============================================================================
call :RUN\_DP OVERVIEW
echo ----------------------------------------------------------------------------
set "DP\_D="
set /p "DP\_D=!L\_P\_DISKNUM! "
call :CLEAN\_INPUT DP\_D
if not defined DP\_D goto :OPT\_WTG\_MENU
call :IS\_NUM DP\_D \_D\_OK
if "!\_D\_OK!"=="0" (echo !L\_ERR\_NUM! \& pause \& goto :OPT\_WTG\_MENU)

if "!IS\_ADMIN!"=="1" (
echo.
echo --- Current Details and Partitions on Disk !DP\_D! ---
call :RUN\_DP PARTS !DP\_D!
echo ----------------------------------------------------------------------------
if "%IS\_WINPE%"=="0" echo !L\_WARN\_NOT\_OSDISK! \[Active OS: %SystemDrive%]
echo.
)

set "EFI\_LTR=U"
set "WIN\_LTR=V"
set "IN\_EL="
set /p "IN\_EL=USB Boot FAT32 letter \[default U]: "
call :CLEAN\_INPUT IN\_EL
if defined IN\_EL set "EFI\_LTR=!IN\_EL!"
set "IN\_WL="
set /p "IN\_WL=USB Windows NTFS letter \[default V]: "
call :CLEAN\_INPUT IN\_WL
if defined IN\_WL set "WIN\_LTR=!IN\_WL!"

call :NORM\_LETTER EFI\_LTR
call :NORM\_LETTER WIN\_LTR
if not defined EFI\_LTR (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_WTG\_MENU)
if not defined WIN\_LTR (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_WTG\_MENU)
if "%IS\_WINPE%"=="1" if /i "!EFI\_LTR!"=="X" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_WTG\_MENU)
if "%IS\_WINPE%"=="1" if /i "!WIN\_LTR!"=="X" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_WTG\_MENU)
if /i "!EFI\_LTR!"=="!WIN\_LTR!" (echo !L\_ERR\_SAME\_LTR! \& pause \& goto :OPT\_WTG\_MENU)
if "!READ\_ONLY!"=="0" (
call :IS\_LETTER\_USED !EFI\_LTR! \_UE
if "!\_UE!"=="1" (echo !L\_ERR\_USED! !EFI\_LTR!: \& pause \& goto :OPT\_WTG\_MENU)
call :IS\_LETTER\_USED !WIN\_LTR! \_UW
if "!\_UW!"=="1" (echo !L\_ERR\_USED! !WIN\_LTR!: \& pause \& goto :OPT\_WTG\_MENU)
)

(
echo select disk !DP\_D!
echo clean
echo convert mbr
echo create partition primary size=300
echo format quick fs=fat32 label="WTG\_BOOT"
echo active
echo assign letter=!EFI\_LTR!
echo create partition primary
echo format quick fs=ntfs label="WTG\_WIN"
echo assign letter=!WIN\_LTR!
echo list volume
echo exit
) > "!DP\_SCRIPT!"

:WTG\_MBR\_PROMPT
echo.
echo --- \[!L\_PREV\_HDR!] DiskPart WTG MBR Script for Disk !DP\_D! ---
for /f "usebackq delims=" %%L in ("!DP\_SCRIPT!") do echo   diskpart^> %%L
echo ----------------------------------------------------------------------------
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
set "\_DP\_SUM=diskpart^> disk !DP\_D! ; clean ; WTG MBR ; boot(!EFI\_LTR!:) ; win(!WIN\_LTR!:)"

if "!READ\_ONLY!"=="1" (
set "DP\_CONF="
set /p "DP\_CONF=\[READ-ONLY] C=Copy script | A=Apply WTG settings only | Enter=Back: "
call :CLEAN\_INPUT DP\_CONF
if /i "!DP\_CONF!"=="C" (
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart WTG MBR Script"
goto :WTG\_MBR\_PROMPT
)
if /i "!DP\_CONF!"=="A" (
call :ANNOUNCE\_CMD \_DP\_SUM
call :FINISH\_CMD \_DP\_SUM 0
set "TARGET\_DRV=!WIN\_LTR!:"
set "BOOT\_DRV=!EFI\_LTR!:"
set "FW\_MODE=ALL"
set "DO\_BCD=Y"
set "KEEP\_DEF=Y"
set "WTG\_MODE=Y"
set "NO\_BITLOCKER=Y"
set "BCD\_STORE="
echo \[READ-ONLY] Applied WTG MBR Target=!TARGET\_DRV! Boot=!BOOT\_DRV! \[ALL] to settings.
pause
)
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :OPT\_WTG\_MENU
)

set "DP\_CONF="
set /p "DP\_CONF=Type CLEAN!DP\_D! to run, or C to copy script \[empty cancels]: "
call :CLEAN\_INPUT DP\_CONF
if /i "!DP\_CONF!"=="C" (
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart WTG MBR Script"
goto :WTG\_MBR\_PROMPT
)
if /i not "!DP\_CONF!"=="CLEAN!DP\_D!" (
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :OPT\_WTG\_MENU
)

call :ANNOUNCE\_CMD \_DP\_SUM
diskpart /s "!DP\_SCRIPT!"
set "DP\_RC=!ERRORLEVEL!"
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
call :FINISH\_CMD \_DP\_SUM !DP\_RC!

if "!DP\_RC!"=="0" (
set "TARGET\_DRV=!WIN\_LTR!:"
set "BOOT\_DRV=!EFI\_LTR!:"
set "FW\_MODE=ALL"
set "DO\_BCD=Y"
set "KEEP\_DEF=Y"
set "WTG\_MODE=Y"
set "NO\_BITLOCKER=Y"
set "BCD\_STORE="
echo \[OK] WTG MBR Ready: Target=!TARGET\_DRV! Boot=!BOOT\_DRV! \[ALL / UEFI+BIOS]
) else (
echo \[ERROR] DiskPart Code !DP\_RC!
echo \[TIP] Removable USB flash drives may not allow dual partitions on older Windows.
echo       Use an external USB SSD \[Fixed Disk] or partition inside WinPE instead.
)
pause
goto :OPT\_WTG\_MENU

:WTG\_PART\_GPT
cls
echo ============================================================================
echo  !L\_WARN\_WIPE! \[WTG GPT Pure UEFI]
echo ============================================================================
call :RUN\_DP OVERVIEW
echo ----------------------------------------------------------------------------
set "DP\_D="
set /p "DP\_D=!L\_P\_DISKNUM! "
call :CLEAN\_INPUT DP\_D
if not defined DP\_D goto :OPT\_WTG\_MENU
call :IS\_NUM DP\_D \_D\_OK
if "!\_D\_OK!"=="0" (echo !L\_ERR\_NUM! \& pause \& goto :OPT\_WTG\_MENU)

if "!IS\_ADMIN!"=="1" (
echo.
echo --- Current Details and Partitions on Disk !DP\_D! ---
call :RUN\_DP PARTS !DP\_D!
echo ----------------------------------------------------------------------------
if "%IS\_WINPE%"=="0" echo !L\_WARN\_NOT\_OSDISK! \[Active OS: %SystemDrive%]
echo.
)

set "EFI\_LTR=U"
set "WIN\_LTR=V"
set "IN\_EL="
set /p "IN\_EL=USB EFI FAT32 letter \[default U]: "
call :CLEAN\_INPUT IN\_EL
if defined IN\_EL set "EFI\_LTR=!IN\_EL!"
set "IN\_WL="
set /p "IN\_WL=USB Windows NTFS letter \[default V]: "
call :CLEAN\_INPUT IN\_WL
if defined IN\_WL set "WIN\_LTR=!IN\_WL!"

call :NORM\_LETTER EFI\_LTR
call :NORM\_LETTER WIN\_LTR
if not defined EFI\_LTR (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_WTG\_MENU)
if not defined WIN\_LTR (echo !L\_ERR\_LTR! \& pause \& goto :OPT\_WTG\_MENU)
if "%IS\_WINPE%"=="1" if /i "!EFI\_LTR!"=="X" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_WTG\_MENU)
if "%IS\_WINPE%"=="1" if /i "!WIN\_LTR!"=="X" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_WTG\_MENU)
if /i "!EFI\_LTR!"=="!WIN\_LTR!" (echo !L\_ERR\_SAME\_LTR! \& pause \& goto :OPT\_WTG\_MENU)
if "!READ\_ONLY!"=="0" (
call :IS\_LETTER\_USED !EFI\_LTR! \_UE
if "!\_UE!"=="1" (echo !L\_ERR\_USED! !EFI\_LTR!: \& pause \& goto :OPT\_WTG\_MENU)
call :IS\_LETTER\_USED !WIN\_LTR! \_UW
if "!\_UW!"=="1" (echo !L\_ERR\_USED! !WIN\_LTR!: \& pause \& goto :OPT\_WTG\_MENU)
)

(
echo select disk !DP\_D!
echo clean
echo convert gpt
echo create partition efi size=260
echo format quick fs=fat32 label="WTG\_EFI"
echo assign letter=!EFI\_LTR!
echo create partition msr size=16
echo create partition primary
echo format quick fs=ntfs label="WTG\_WIN"
echo assign letter=!WIN\_LTR!
echo list volume
echo exit
) > "!DP\_SCRIPT!"

:WTG\_GPT\_PROMPT
echo.
echo --- \[!L\_PREV\_HDR!] DiskPart WTG GPT Script for Disk !DP\_D! ---
for /f "usebackq delims=" %%L in ("!DP\_SCRIPT!") do echo   diskpart^> %%L
echo ----------------------------------------------------------------------------
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")
set "\_DP\_SUM=diskpart^> disk !DP\_D! ; clean ; WTG GPT ; efi(!EFI\_LTR!:) ; win(!WIN\_LTR!:)"

if "!READ\_ONLY!"=="1" (
set "DP\_CONF="
set /p "DP\_CONF=\[READ-ONLY] C=Copy script | A=Apply WTG settings only | Enter=Back: "
call :CLEAN\_INPUT DP\_CONF
if /i "!DP\_CONF!"=="C" (
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart WTG GPT Script"
goto :WTG\_GPT\_PROMPT
)
if /i "!DP\_CONF!"=="A" (
call :ANNOUNCE\_CMD \_DP\_SUM
call :FINISH\_CMD \_DP\_SUM 0
set "TARGET\_DRV=!WIN\_LTR!:"
set "BOOT\_DRV=!EFI\_LTR!:"
set "FW\_MODE=UEFI"
set "DO\_BCD=Y"
set "KEEP\_DEF=Y"
set "WTG\_MODE=Y"
set "NO\_BITLOCKER=Y"
set "BCD\_STORE="
echo \[READ-ONLY] Applied WTG GPT Target=!TARGET\_DRV! Boot=!BOOT\_DRV! \[UEFI] to settings.
pause
)
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :OPT\_WTG\_MENU
)

set "DP\_CONF="
set /p "DP\_CONF=Type CLEAN!DP\_D! to run, or C to copy script \[empty cancels]: "
call :CLEAN\_INPUT DP\_CONF
if /i "!DP\_CONF!"=="C" (
call :COPY\_FILE "!DP\_SCRIPT!" "DiskPart WTG GPT Script"
goto :WTG\_GPT\_PROMPT
)
if /i not "!DP\_CONF!"=="CLEAN!DP\_D!" (
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :OPT\_WTG\_MENU
)

call :ANNOUNCE\_CMD \_DP\_SUM
diskpart /s "!DP\_SCRIPT!"
set "DP\_RC=!ERRORLEVEL!"
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
call :FINISH\_CMD \_DP\_SUM !DP\_RC!

if "!DP\_RC!"=="0" (
set "TARGET\_DRV=!WIN\_LTR!:"
set "BOOT\_DRV=!EFI\_LTR!:"
set "FW\_MODE=UEFI"
set "DO\_BCD=Y"
set "KEEP\_DEF=Y"
set "WTG\_MODE=Y"
set "NO\_BITLOCKER=Y"
set "BCD\_STORE="
echo \[OK] WTG GPT Ready: Target=!TARGET\_DRV! Boot=!BOOT\_DRV! \[UEFI]
) else (
echo \[ERROR] DiskPart Code !DP\_RC!
echo \[TIP] Removable USB flash drives may not allow GPT/EFI on older Windows.
echo       Use an external USB SSD \[Fixed Disk] or partition inside WinPE instead.
)
pause
goto :OPT\_WTG\_MENU

:WTG\_APPLY\_NOW
cls
call :RUN\_DP VOL
set "WT\_DRV=!TARGET\_DRV!"
set "IN\_WTD="
set /p "IN\_WTD=!L\_P\_WIN\_DRV! \[!WT\_DRV!]: "
call :CLEAN\_INPUT IN\_WTD
if defined IN\_WTD set "WT\_DRV=!IN\_WTD!"
if not defined WT\_DRV goto :OPT\_WTG\_MENU
call :NORM\_DRIVE WT\_DRV
if not defined WT\_DRV goto :OPT\_WTG\_MENU
if "%IS\_WINPE%"=="1" if /i "!WT\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :OPT\_WTG\_MENU)
if "%IS\_WINPE%"=="0" if /i "!WT\_DRV!"=="%SystemDrive%" (echo !L\_ERR\_SYSDRV! \& pause \& goto :OPT\_WTG\_MENU)
call :APPLY\_WTG\_POLICY "!WT\_DRV!"
pause
goto :OPT\_WTG\_MENU

:: ============================================================================
:: \[I] Optional Fallback: Extract Install Image from ISO
:: ============================================================================
:OPT\_EXTRACT\_ISO
cls
echo ============================================================================
echo  \[I] !L\_MI!
echo ============================================================================
call :FIND\_7Z
if "%IS\_WINPE%"=="1" (
if defined SEVENZ (
echo \[7-Zip] "!SEVENZ!"
) else (
echo \[INFO] WinPE needs 64-bit 7z.exe + 7z.dll for raw .iso extraction.
set "IN\_7Z="
set /p "IN\_7Z=7z.exe path: "
call :CLEAN\_INPUT IN\_7Z
if not defined IN\_7Z goto :MAIN\_MENU
if not exist "!IN\_7Z!" (echo !L\_ERR\_NOTFOUND! \& pause \& goto :OPT\_EXTRACT\_ISO)
set "SEVENZ=!IN\_7Z!"
)
)
set "IN\_ISO="
set /p "IN\_ISO=ISO path \[drag-and-drop]: "
call :CLEAN\_INPUT IN\_ISO
if not defined IN\_ISO goto :MAIN\_MENU
if not exist "!IN\_ISO!" (echo !L\_ERR\_NOTFOUND! \& pause \& goto :OPT\_EXTRACT\_ISO)

if "%IS\_WINPE%"=="1" goto :EXTRACT\_WITH\_7Z
if defined SEVENZ (
echo   \[1] Windows Native ISO Mount \[Default]   \[2] 7-Zip Extract
set "ISO\_M="
set /p "ISO\_M=Select \[1/2, default 1]: "
call :CLEAN\_INPUT ISO\_M
if "!ISO\_M!"=="2" goto :EXTRACT\_WITH\_7Z
)
goto :EXTRACT\_NATIVE\_WIN

:EXTRACT\_WITH\_7Z
for %%F in ("!IN\_ISO!") do set "ISO\_DRV=%%\~dF"
set "DEF\_OUT=!ISO\_DRV!\\ExtractedWIM"
set "EXT\_DIR="
set /p "EXT\_DIR=!L\_P\_OUT\_DIR! \[!DEF\_OUT!]: "
call :CLEAN\_INPUT EXT\_DIR
if not defined EXT\_DIR set "EXT\_DIR=!DEF\_OUT!"
if "!EXT\_DIR:\~-1!"=="" set "EXT\_DIR=!EXT\_DIR:\~0,-1!"
if "!EXT\_DIR:\~2!"=="" (set "SZ\_OUT=-o!EXT\_DIR!") else (set "SZ\_OUT=-o"!EXT\_DIR!"")
set "\_RUN\_CMD="!SEVENZ!" e "!IN\_ISO!" sources\\install\*.wim sources\\install\*.esd sources\\install\*.swm !SZ\_OUT! -y"
if "!READ\_ONLY!"=="1" (
call :EXEC\_VAR \_RUN\_CMD
pause
goto :MAIN\_MENU
)
if not exist "!EXT\_DIR!" mkdir "!EXT\_DIR!" >nul 2>\&1
if not exist "!EXT\_DIR!" (echo \[ERROR] Cannot create folder: "!EXT\_DIR!" \& pause \& goto :OPT\_EXTRACT\_ISO)
del /f /q "!EXT\_DIR!\\install.wim" "!EXT\_DIR!\\install.esd" "!EXT\_DIR!\\install\*.swm" >nul 2>\&1
call :EXEC\_VAR \_RUN\_CMD
if not "!\_EXEC\_RC!"=="0" (
echo \[ERROR] 7-Zip extraction failed \[check NTFS / 4GB limit / free space].
del /f /q "!EXT\_DIR!\\install.wim" "!EXT\_DIR!\\install.esd" "!EXT\_DIR!\\install\*.swm" >nul 2>\&1
pause
goto :MAIN\_MENU
)
goto :CHECK\_EXTRACTED

:EXTRACT\_NATIVE\_WIN
set "MNT\_DRV="
call :MOUNT\_ISO\_WIN "!IN\_ISO!" MNT\_DRV
if not defined MNT\_DRV goto :MAIN\_MENU
if not exist "!MNT\_DRV!\\sources\\install.*" (
echo !L\_ERR\_NOTFOUND! !MNT\_DRV!\\sources\\install.*
pause
goto :MAIN\_MENU
)
dir /b "!MNT\_DRV!\\sources\\install.*"
echo   \[1] Use directly from mounted ISO \[Default]   \[2] Copy to folder
set "EXT\_MODE="
set /p "EXT\_MODE=Select \[1/2, default 1]: "
call :CLEAN\_INPUT EXT\_MODE
if not "!EXT\_MODE!"=="2" (
set "FOUND\_IMG="
if exist "!MNT\_DRV!\\sources\\install.wim" set "FOUND\_IMG=!MNT\_DRV!\\sources\\install.wim"
if not defined FOUND\_IMG if exist "!MNT\_DRV!\\sources\\install.esd" set "FOUND\_IMG=!MNT\_DRV!\\sources\\install.esd"
if not defined FOUND\_IMG if exist "!MNT\_DRV!\\sources\\install.swm" set "FOUND\_IMG=!MNT\_DRV!\\sources\\install.swm"
if defined FOUND\_IMG (
set "IMG\_PATH=!FOUND\_IMG!"
set "IMG\_SRC\_NOTE=ISO Mount"
set "AUTO\_CNT=0"
set "AUTO\_DRVS="
set "WIM\_INDEX="
goto :OPT\_SELECT\_INDEX
)
goto :MAIN\_MENU
)
if "!READ\_ONLY!"=="1" (
echo \[READ-ONLY] File copy skipped; select \[1] to use mounted ISO path directly.
pause
goto :MAIN\_MENU
)
for %%F in ("!IN\_ISO!") do set "ISO\_DRV=%%\~dF"
set "DEF\_OUT=!ISO\_DRV!\\ExtractedWIM"
set "EXT\_DIR="
set /p "EXT\_DIR=!L\_P\_OUT\_DIR! \[!DEF\_OUT!]: "
call :CLEAN\_INPUT EXT\_DIR
if not defined EXT\_DIR set "EXT\_DIR=!DEF\_OUT!"
if "!EXT\_DIR:\~-1!"=="" set "EXT\_DIR=!EXT\_DIR:\~0,-1!"
if not exist "!EXT\_DIR!" mkdir "!EXT\_DIR!" >nul 2>\&1
if not exist "!EXT\_DIR!" (echo \[ERROR] Cannot create folder: "!EXT\_DIR!" \& pause \& goto :OPT\_EXTRACT\_ISO)
del /f /q "!EXT\_DIR!\\install.wim" "!EXT\_DIR!\\install.esd" "!EXT\_DIR!\\install*.swm" >nul 2>\&1
set "COPY\_ERR=0"
if exist "!MNT\_DRV!\\sources\\install.wim" (
set "\_RUN\_CMD=copy /y "!MNT\_DRV!\\sources\\install.wim" "!EXT\_DIR!""
call :EXEC\_VAR \_RUN\_CMD
if not "!\_EXEC\_RC!"=="0" set "COPY\_ERR=1"
)
if exist "!MNT\_DRV!\\sources\\install.esd" (
set "\_RUN\_CMD=copy /y "!MNT\_DRV!\\sources\\install.esd" "!EXT\_DIR!""
call :EXEC\_VAR \_RUN\_CMD
if not "!\_EXEC\_RC!"=="0" set "COPY\_ERR=1"
)
if exist "!MNT\_DRV!\\sources\\install\*.swm" (
set "\_RUN\_CMD=copy /y "!MNT\_DRV!\\sources\\install\*.swm" "!EXT\_DIR!""
call :EXEC\_VAR \_RUN\_CMD
if not "!\_EXEC\_RC!"=="0" set "COPY\_ERR=1"
)
if "!COPY\_ERR!"=="1" (
echo \[ERROR] Copy failed.
del /f /q "!EXT\_DIR!\\install.wim" "!EXT\_DIR!\\install.esd" "!EXT\_DIR!\\install\*.swm" >nul 2>\&1
pause
goto :MAIN\_MENU
)

:CHECK\_EXTRACTED
set "FOUND\_EXT="
if exist "!EXT\_DIR!\\install.wim" set "FOUND\_EXT=!EXT\_DIR!\\install.wim"
if not defined FOUND\_EXT if exist "!EXT\_DIR!\\install.esd" set "FOUND\_EXT=!EXT\_DIR!\\install.esd"
if not defined FOUND\_EXT if exist "!EXT\_DIR!\\install.swm" set "FOUND\_EXT=!EXT\_DIR!\\install.swm"
set "EXT\_SIZE=0"
if defined FOUND\_EXT for %%S in ("!FOUND\_EXT!") do set "EXT\_SIZE=%%\~zS"
if defined FOUND\_EXT if not "!EXT\_SIZE!"=="0" (
set "IMG\_PATH=!FOUND\_EXT!"
set "IMG\_SRC\_NOTE=ISO Extracted"
set "AUTO\_CNT=0"
set "AUTO\_DRVS="
set "WIM\_INDEX="
goto :OPT\_SELECT\_INDEX
)
echo \[ERROR] Valid image not found.
pause
goto :MAIN\_MENU

:: ============================================================================
:: \[9] Execute Full Installation Pipeline \[Or Copy / Export in Read-Only Mode]
:: ============================================================================
:OPT\_RUN\_INSTALL
cls
echo ============================================================================
if "!READ\_ONLY!"=="1" (
echo  \[9] !L\_M9! \[READ-ONLY / GENERATOR]
) else (
echo  \[9] !L\_M9!
)
echo ============================================================================
if not defined IMG\_PATH (echo !L\_ERR\_NOIMG! \& pause \& goto :MAIN\_MENU)
if not defined WIM\_INDEX (echo !L\_ERR\_NOIDX! \& pause \& goto :MAIN\_MENU)
if not defined TARGET\_DRV (echo !L\_ERR\_NOTGT! \& pause \& goto :MAIN\_MENU)
if "%IS\_WINPE%"=="1" if /i "!TARGET\_DRV!"=="X:" (echo !L\_ERR\_XDRV! \& pause \& goto :MAIN\_MENU)
if "%IS\_WINPE%"=="0" if /i "!TARGET\_DRV!"=="%SystemDrive%" (echo !L\_ERR\_SYSDRV! \& pause \& goto :MAIN\_MENU)

if "!READ\_ONLY!"=="0" (
if not exist "!IMG\_PATH!" (echo !L\_ERR\_NOTFOUND! "!IMG\_PATH!" \& pause \& goto :MAIN\_MENU)
if not exist "!TARGET\_DRV!" (echo !L\_ERR\_NOTFOUND! !TARGET\_DRV!\\ \& pause \& goto :MAIN\_MENU)
)

if /i "!DO\_BCD!"=="Y" (
if "!WTG\_MODE!"=="Y" if /i "!BOOT\_DRV!"=="AUTO" (
echo !L\_ERR\_WTG\_BOOT!
pause
goto :MAIN\_MENU
)
if /i not "!BOOT\_DRV!"=="AUTO" (
if "!READ\_ONLY!"=="0" if not exist "!BOOT\_DRV!" (
echo !L\_ERR\_NOTFOUND! !BOOT\_DRV!  
pause
goto :MAIN\_MENU
)
if /i "!BOOT\_DRV!"=="!TARGET\_DRV!" (
if "!WTG\_MODE!"=="Y" (echo !L\_ERR\_SAME\_UEFI! \& pause \& goto :MAIN\_MENU)
if /i not "!FW\_MODE!"=="BIOS" (echo !L\_ERR\_SAME\_UEFI! \& pause \& goto :MAIN\_MENU)
)
)
)

if "!READ\_ONLY!"=="0" if defined DRV\_DIR if not exist "!DRV\_DIR!" (
echo !L\_ERR\_NOTFOUND! "!DRV\_DIR!"
pause
goto :MAIN\_MENU
)

:: Build exact commands from Single Source of Truth
call :BUILD\_INSTALL\_CMDS

:RUN\_INSTALL\_PROMPT
if "!READ\_ONLY!"=="0" (
set "\_FREE\_LINE="
for /f "delims=" %%L in ('dir "!TARGET\_DRV!" 2^>nul') do set "\_FREE\_LINE=%%L"
if defined \_FREE\_LINE echo   \[!TARGET\_DRV!] !\_FREE\_LINE!
)
echo   \[Log] !LOG\_FILE!
if defined \_SWM\_BASE (
echo   \[SWM] Matched split files \[ensure only one split set is in this folder]:
for %%M in ("!\_SWM\_BASE!\*.swm") do echo         - %%\~nxM
)
echo.
echo   \[Step 1] !CMD\_APPLY!
if defined CMD\_DRV echo   \[Step 2] !CMD\_DRV!
if "!SKIP\_OOBE!"=="Y" echo   \[OOBE  ] unattend.xml + BypassNRO \[!OOBE\_MODE!]
if "!NO\_BITLOCKER!"=="Y" echo   \[BitLck] PreventDeviceEncryption=1 \[Off]
if "!NO\_ADS!"=="Y" echo   \[NoAds ] Disable Ads, Consumer Features and Telemetry
if "!DEBLOAT\_APPX!"=="Y" echo   \[Appx  ] Remove Preset Provisioned Bloatware \[DISM]
if "!WTG\_MODE!"=="Y" echo   \[WTG   ] PortableOperatingSystem=1, No FastStartup \[SAN:!WTG\_SAN\_SHIELD!]
if defined CMD\_BCD echo   \[Boot  ] !CMD\_BCD!
echo ============================================================================
if defined CLIP\_MSG (echo   !CLIP\_MSG! \& set "CLIP\_MSG=")

if "!READ\_ONLY!"=="1" (
echo   \[READ-ONLY] !L\_RO\_NO\_EXEC!
set "CONFIRM="
set /p "CONFIRM=Type COPY to copy commands, EXPORT to save .cmd \[Enter=Back]: "
call :CLEAN\_INPUT CONFIRM
if /i "!CONFIRM!"=="COPY" (
call :COPY\_PIPELINE\_CMDS
cls
echo ============================================================================
echo  \[9] !L\_M9! \[READ-ONLY / GENERATOR]
echo ============================================================================
goto :RUN\_INSTALL\_PROMPT
)
if /i "!CONFIRM!"=="EXPORT" (
call :EXPORT\_PIPELINE\_FILE
cls
echo ============================================================================
echo  \[9] !L\_M9! \[READ-ONLY / GENERATOR]
echo ============================================================================
goto :RUN\_INSTALL\_PROMPT
)
goto :MAIN\_MENU
)

set "CONFIRM="
set /p "CONFIRM=Type YES to run, COPY to copy commands, or EXPORT to save .cmd: "
call :CLEAN\_INPUT CONFIRM
if /i "!CONFIRM!"=="COPY" (
call :COPY\_PIPELINE\_CMDS
cls
echo ============================================================================
echo  \[9] !L\_M9!
echo ============================================================================
goto :RUN\_INSTALL\_PROMPT
)
if /i "!CONFIRM!"=="EXPORT" (
call :EXPORT\_PIPELINE\_FILE
cls
echo ============================================================================
echo  \[9] !L\_M9!
echo ============================================================================
goto :RUN\_INSTALL\_PROMPT
)
if /i not "!CONFIRM!"=="YES" goto :MAIN\_MENU

set "LOCKED\_HIVES="
set "STEP\_WARNS="
call :LOG\_MSG "================ START INSTALL \[v!APP\_VER! / WinPE=%IS\_WINPE%] ================"
call :LOG\_VAR IMG\_PATH
call :LOG\_MSG "Index=!WIM\_INDEX! Target=!TARGET\_DRV! Boot=!BOOT\_DRV! FW=!FW\_MODE! WTG=!WTG\_MODE!"

echo.
echo === \[1] Applying Windows Image ===
call :EXEC\_VAR CMD\_APPLY
if not "!\_EXEC\_RC!"=="0" (echo \[ERROR] DISM /Apply-Image Code !\_EXEC\_RC! \& pause \& goto :MAIN\_MENU)

if defined CMD\_DRV (
echo.
echo === \[2] Injecting Offline Drivers ===
call :EXEC\_VAR CMD\_DRV
if not "!\_EXEC\_RC!"=="0" (
echo \[WARNING] Driver injection returned code !\_EXEC\_RC! - continuing...
set "STEP\_WARNS=!STEP\_WARNS! \[Step2:Add-Driver=!\_EXEC\_RC!]"
)
)
if "!SKIP\_OOBE!"=="Y" (
echo.
echo === \[3] Applying OOBE Bypass \[unattend.xml] ===
call :APPLY\_OOBE\_UNATTEND "!TARGET\_DRV!"
if not "!\_SUB\_RC!"=="0" set "STEP\_WARNS=!STEP\_WARNS! \[Step3:OOBE=!\_SUB\_RC!]"
)
if "!NO\_BITLOCKER!"=="Y" (
echo.
echo === \[4] Disabling Auto BitLocker ===
call :APPLY\_BITLOCKER\_POLICY "!TARGET\_DRV!" 1
if not "!\_SUB\_RC!"=="0" set "STEP\_WARNS=!STEP\_WARNS! \[Step4:BitLocker=!\_SUB\_RC!]"
)
if "!NO\_ADS!"=="Y" (
echo.
echo === \[5] Disabling Ads and Telemetry ===
call :APPLY\_ADS\_TELEMETRY "!TARGET\_DRV!"
if not "!\_SUB\_RC!"=="0" set "STEP\_WARNS=!STEP\_WARNS! \[Step5:AdsTel=!\_SUB\_RC!]"
)
if "!DEBLOAT\_APPX!"=="Y" (
echo.
echo === \[6] Removing Provisioned Bloatware Appx ===
call :APPLY\_DEBLOAT\_PRESET "!TARGET\_DRV!"
if not "!\_SUB\_RC!"=="0" set "STEP\_WARNS=!STEP\_WARNS! \[Step6:Debloat=!\_SUB\_RC!]"
)
if "!WTG\_MODE!"=="Y" (
echo.
echo === \[7] Applying Windows To Go Registry Tweaks ===
call :APPLY\_WTG\_POLICY "!TARGET\_DRV!"
if not "!\_SUB\_RC!"=="0" set "STEP\_WARNS=!STEP\_WARNS! \[Step7:WTG=!\_SUB\_RC!]"
)
if defined CMD\_BCD (
echo.
echo === \[8] Creating Bootloader \[BCDBoot] ===
call :EXEC\_VAR CMD\_BCD
if not "!\_EXEC\_RC!"=="0" (echo \[ERROR] BCDBoot Code !\_EXEC\_RC! \& pause \& goto :MAIN\_MENU)
)

call :LOG\_MSG "================ INSTALL COMPLETED ================"

if defined LOCKED\_HIVES (
echo.
echo ============================================================================
echo  \[WARNING] Some offline registry hives remained locked: !LOCKED\_HIVES!
echo            Unloading is required before ejecting USB or rebooting cleanly.
echo ============================================================================
set "RT\_UNL="
set /p "RT\_UNL=Retry unloading locked hives now? \[Y/N]: "
call :CLEAN\_INPUT RT\_UNL
if /i "!RT\_UNL!"=="Y" (
for %%H in (!LOCKED\_HIVES!) do (
reg unload %%H >nul 2>\&1
if errorlevel 1 (
echo   \[STILL LOCKED] Run manually: reg unload %%H
) else (
echo   \[OK] Unloaded %%H
)
)
)
)

echo.
echo ============================================================================
echo  !L\_DONE\_INSTALL!
if defined STEP\_WARNS (
echo  \[WARNINGS] Non-zero optional steps:!STEP\_WARNS!
)
echo  \[Log saved] !LOG\_FILE!
echo ============================================================================
pause
goto :MAIN\_MENU

:: ============================================================================
:: COMMAND DOCK, CLIPBOARD COPY \& EXECUTION ENGINE \[Pure ASCII]
:: ============================================================================
:UPDATE\_TITLE
if "!IS\_ADMIN!"=="0" (
title !L\_APP\_TITLE! \[READ-ONLY / NO ADMIN] - !APP\_URL!
) else if "!READ\_ONLY!"=="1" (
title !L\_APP\_TITLE! \[DRY-RUN / READ-ONLY] - !APP\_URL!
) else (
title !L\_APP\_TITLE! - !APP\_URL!
)
goto :eof

:BUILD\_INSTALL\_CMDS
:: Single Source of Truth for Previews \[PREV\_*], Execution \[CMD\_*], and Copy/Export
set "\_PI=!IMG\_PATH!"
if not defined \_PI set "\_PI=<Image>"
set "\_PX=!WIM\_INDEX!"
if not defined \_PX set "\_PX=<Index>"
set "\_PT=!TARGET\_DRV!"
if not defined \_PT set "\_PT=<Target>"

set "SWM\_OPT="
set "\_SWM\_BASE="
if defined IMG\_PATH (
for %%F in ("!IMG\_PATH!") do (
if /i "%%\~xF"==".swm" (
set "\_SWM\_BASE=%%\~dpnF"
set "SWM\_OPT=/SWMFile:"!\_SWM\_BASE!\*.swm""
)
)
)

set "PREV\_APPLY=dism /Apply-Image /ImageFile:"!\_PI!""
if defined SWM\_OPT set "PREV\_APPLY=!PREV\_APPLY! !SWM\_OPT!"
set "PREV\_APPLY=!PREV\_APPLY! /Index:!\_PX! /ApplyDir:!\_PT!"
if "!USE\_COMPACT!"=="Y" set "PREV\_APPLY=!PREV\_APPLY! /Compact"
if "!USE\_VERIFY!"=="Y" set "PREV\_APPLY=!PREV\_APPLY! /Verify"

set "CMD\_APPLY="
if defined IMG\_PATH if defined WIM\_INDEX if defined TARGET\_DRV set "CMD\_APPLY=!PREV\_APPLY!"

set "PREV\_DRV="
set "CMD\_DRV="
if defined DRV\_DIR (
set "PREV\_DRV=dism /Image:!\_PT!\\ /Add-Driver /Driver:"!DRV\_DIR!" /Recurse"
if "!DRV\_UNSIGNED!"=="Y" set "PREV\_DRV=!PREV\_DRV! /ForceUnsigned"
if defined TARGET\_DRV set "CMD\_DRV=!PREV\_DRV!"
)

set "PREV\_BCD="
set "CMD\_BCD="
if /i "!DO\_BCD!"=="Y" (
set "PREV\_BCD=bcdboot !\_PT!\\Windows"
if /i not "!BOOT\_DRV!"=="AUTO" set "PREV\_BCD=!PREV\_BCD! /s !BOOT\_DRV! /f !FW\_MODE!"
if /i "!KEEP\_DEF!"=="Y" (
set "PREV\_BCD=!PREV\_BCD! /d"
) else if "!WTG\_MODE!"=="Y" (
set "PREV\_BCD=!PREV\_BCD! /d"
)
if defined TARGET\_DRV set "CMD\_BCD=!PREV\_BCD!"
)
goto :eof

:DRAW\_CMD\_DOCK
call :FMT\_TRUNC LOG\_FILE *LOG\_D 30
echo ----------------------------------------------------------------------------
echo   \[!L\_DOCK\_HDR!]   \[C1-C4]   Log: !LOG\_D!
if not defined CH\_4 (
echo    1.\[-------] !L\_DOCK\_EMPTY!
echo    2.\[-------]
echo    3.\[-------]
echo    4.\[-------]
) else (
for %%N in (1 2 3 4) do (
if defined CH%%N (
call :FMT\_TRUNC CH*%%N *D\_LINE 61
echo    %%N.\[!CR*%%N!] !\_D\_LINE!
) else (
echo    %%N.\[-------]
)
)
)
call :FMT\_TRUNC PREV\_APPLY \_D\_NEXT 62
echo   \[!L\_DOCK\_NEXT!] !\_D\_NEXT!
goto :eof

:FMT\_TRUNC
:: Safely truncates variable %1 into %2 with max length %3 \[immune to quotes/\&/|]
set "\_FT\_S=!%\~1!"
set "%\~2="
if not defined \_FT\_S goto :eof
set "\_FT\_CHK=!\_FT\_S:\~%\~3,1!"
if defined \_FT\_CHK (
set /a \_FT\_CUT=%\~3-3
for %%L in (!\_FT\_CUT!) do set "%\~2=!\_FT\_S:\~0,%%L!..."
) else (
set "%\~2=!\_FT\_S!"
)
goto :eof

:COPY\_SINGLE\_VAR
:: Copies single-line command in variable %1 safely; strips trailing newline when no '=' present
set "\_CS\_V=!%\~1!"
set "\_CS\_LBL=%\~2"
if not defined \_CS\_V (
set "CLIP\_MSG=\[INFO] Nothing to copy."
goto :eof
)
:: Write first via echo \[100% immune to \&, |, <, >, quotes], then test for '=' safely on file

>"!CLIP\_TMP!" echo !\_CS\_V!
set "\_CS\_NL=0"
findstr /l "=" "!CLIP\_TMP!" >nul 2>\&1
if not errorlevel 1 set "\_CS\_NL=1"
if "!\_CS\_V:\~0,1!"==" " set "\_CS\_NL=1"

if "!\_CS\_NL!"=="0" (
if "!\_CS\_V:\~0,1!"=="^"" set "\_CS\_V=call !\_CS\_V!"
<nul set /p "=!\_CS\_V!" > "!CLIP\_TMP!"
)

if "%HAS\_CLIP%"=="1" (
clip < "!CLIP\_TMP!"
del /f /q "!CLIP\_TMP!" >nul 2>\&1
if "!\_CS\_NL!"=="0" (
set "CLIP\_MSG=\[COPIED] !\_CS\_LBL! \[no trailing newline - press Enter after paste]"
) else (
set "CLIP\_MSG=\[COPIED] !\_CS\_LBL! \[contains '=' - kept full text with newline]"
)
) else (
copy /y "!CLIP\_TMP!" "!EXPORT\_FILE!" >nul 2>\&1
del /f /q "!CLIP\_TMP!" >nul 2>\&1
set "CLIP\_MSG=\[SAVED] !EXPORT\_FILE! \[clip.exe unavailable in WinPE]"
)
goto :eof

:COPY\_SLOT
set "*SL\_N=%\~1"
if not defined CH*%\_SL\_N% (
set "CLIP\_MSG=\[INFO] Slot %*SL\_N% is empty."
goto :eof
)
call :COPY\_SINGLE\_VAR CH*%\_SL\_N% "Slot %\_SL\_N%"
goto :eof

:WRITE\_PIPELINE\_TEMP
:: Writes standalone executable installation plan to %1 \[includes Admin check + full unattend.xml]
set "\_WP\_OUT=%\~1"
call :BUILD\_INSTALL\_CMDS
set "\_PT=!TARGET\_DRV!"
if not defined \_PT set "\_PT=<Target>"
set "\_ARCH=amd64"
if /i "!OOBE\_ARCH!"=="arm64" set "\_ARCH=arm64"
if /i "!OOBE\_ARCH!"=="AUTO" if /i "%PROCESSOR\_ARCHITECTURE%"=="ARM64" set "\_ARCH=arm64"

>"!\_WP\_OUT!" echo @echo off
>>"!\_WP\_OUT!" echo :: DISM Windows Installer v!APP\_VER! \[!APP\_URL!]
>>"!\_WP\_OUT!" echo :: Auto-generated deployment script - review paths before running
>>"!\_WP\_OUT!" echo reg query "HKLM\\SYSTEM\\CurrentControlSet\\Control\\MiniNT" ^>nul 2^>^\&1 ^|^| fltmc ^>nul 2^>^\&1 ^|^| ^(echo \[ERROR] Run as Administrator! ^\& pause ^\& exit /b 1^)
>>"!\_WP\_OUT!" echo.
>>"!\_WP\_OUT!" echo :: \[Step 1] Apply Windows Image
>>"!\_WP\_OUT!" echo !PREV\_APPLY!
if defined PREV\_DRV (
    >>"!\_WP\_OUT!" echo.
    >>"!\_WP\_OUT!" echo :: \[Step 2] Inject Offline Drivers
    >>"!\_WP\_OUT!" echo !PREV\_DRV!
)
if "!SKIP\_OOBE!"=="Y" (
    >>"!\_WP\_OUT!" echo.
    >>"!\_WP\_OUT!" echo :: \[Step 3] OOBE Bypass \[Full unattend.xml for Win11 24H2-26H2+ \& BypassNRO]
    >>"!\_WP\_OUT!" echo if not exist "!\_PT!\\Windows\\Panther\\" mkdir "!\_PT!\\Windows\\Panther"
    >>"!\_WP\_OUT!" echo ^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo ^^^<?xml version="1.0" encoding="utf-8"?^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo ^^^<unattend xmlns="urn:schemas-microsoft-com:unattend"^^^>
    if defined OOBE\_COMPNAME (
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo   ^^^<settings pass="specialize"^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo     ^^^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="!\_ARCH!" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo       ^^^<ComputerName^^^>!OOBE\_COMPNAME!^^^</ComputerName^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo     ^^^</component^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo   ^^^</settings^^^>
    )
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo   ^^^<settings pass="oobeSystem"^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo     ^^^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="!\_ARCH!" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo       ^^^<OOBE^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo         ^^^<HideEULAPage^^^>true^^^</HideEULAPage^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo         ^^^<HideLocalAccountScreen^^^>false^^^</HideLocalAccountScreen^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo         ^^^<HideOnlineAccountScreens^^^>true^^^</HideOnlineAccountScreens^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo         ^^^<HideWirelessSetupInOOBE^^^>true^^^</HideWirelessSetupInOOBE^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo         ^^^<ProtectYourPC^^^>3^^^</ProtectYourPC^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo       ^^^</OOBE^^^>
    if /i "!OOBE\_MODE!"=="USER" (
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo       ^^^<UserAccounts^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo         ^^^<LocalAccounts^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo           ^^^<LocalAccount wcm:action="add"^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo             ^^^<Name^^^>!OOBE\_USER!^^^</Name^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo             ^^^<DisplayName^^^>!OOBE\_USER!^^^</DisplayName^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo             ^^^<Group^^^>Administrators^^^</Group^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo             ^^^<Password^^^>
        if defined OOBE\_PASS (
            >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo               ^^^<Value^^^>!OOBE\_PASS!^^^</Value^^^>
        ) else (
            >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo               ^^^<Value^^^>^^^</Value^^^>
        )
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo               ^^^<PlainText^^^>true^^^</PlainText^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo             ^^^</Password^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo           ^^^</LocalAccount^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo         ^^^</LocalAccounts^^^>
        >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo       ^^^</UserAccounts^^^>
    )
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo     ^^^</component^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo   ^^^</settings^^^>
    >>"!\_WP\_OUT!" echo ^>^>"!\_PT!\\Windows\\Panther\\unattend.xml" echo ^^^</unattend^^^>
    >>"!\_WP\_OUT!" echo reg load HKLM\\OFFLINE\_SW "!\_PT!\\Windows\\System32\\config\\SOFTWARE"
    >>"!\_WP\_OUT!" echo reg add "HKLM\\OFFLINE\_SW\\Microsoft\\Windows\\CurrentVersion\\OOBE" /v BypassNRO /t REG\_DWORD /d 1 /f
    >>"!\_WP\_OUT!" echo reg unload HKLM\\OFFLINE\_SW
)
if "!NO\_BITLOCKER!"=="Y" (
    >>"!\_WP\_OUT!" echo.
    >>"!\_WP\_OUT!" echo :: \[Step 4] Disable Auto BitLocker Device Encryption
    >>"!\_WP\_OUT!" echo reg load HKLM\\OFFLINE\_SYS "!\_PT!\\Windows\\System32\\config\\SYSTEM"
    >>"!\_WP\_OUT!" echo reg add "HKLM\\OFFLINE\_SYS\\ControlSet001\\Control\\BitLocker" /v PreventDeviceEncryption /t REG\_DWORD /d 1 /f
    >>"!\_WP\_OUT!" echo reg unload HKLM\\OFFLINE\_SYS
)
if "!NO\_ADS!"=="Y" (
    >>"!\_WP\_OUT!" echo.
    >>"!\_WP\_OUT!" echo :: \[Step 5] Disable Ads and Telemetry \[Core policies; run main tool for full 28-key set]
    >>"!\_WP\_OUT!" echo reg load HKLM\\OFFLINE\_SW "!\_PT!\\Windows\\System32\\config\\SOFTWARE"
    >>"!\_WP\_OUT!" echo reg add "HKLM\\OFFLINE\_SW\\Policies\\Microsoft\\Windows\\DataCollection" /v AllowTelemetry /t REG\_DWORD /d 0 /f
    >>"!\_WP\_OUT!" echo reg add "HKLM\\OFFLINE\_SW\\Policies\\Microsoft\\Windows\\CloudContent" /v DisableWindowsConsumerFeatures /t REG\_DWORD /d 1 /f
    >>"!\_WP\_OUT!" echo reg unload HKLM\\OFFLINE\_SW
)
if "!DEBLOAT\_APPX!"=="Y" (
    >>"!\_WP\_OUT!" echo.
    >>"!\_WP\_OUT!" echo :: \[Step 6] List Provisioned Appx \[Automatic preset batch removal requires main tool]
    >>"!\_WP\_OUT!" echo dism /English /Image:!\_PT!\\ /Get-ProvisionedAppxPackages
)
if "!WTG\_MODE!"=="Y" (
    >>"!\_WP\_OUT!" echo.
    >>"!\_WP\_OUT!" echo :: \[Step 7] Windows To Go \[WTG] PortableOS and SAN Policy
    >>"!\_WP\_OUT!" echo reg load HKLM\\OFFLINE\_SYS "!\_PT!\\Windows\\System32\\config\\SYSTEM"
    >>"!\_WP\_OUT!" echo reg add "HKLM\\OFFLINE\_SYS\\ControlSet001\\Control" /v PortableOperatingSystem /t REG\_DWORD /d 1 /f
    >>"!\_WP\_OUT!" echo reg add "HKLM\\OFFLINE\_SYS\\ControlSet001\\Control\\Session Manager\\Power" /v HiberbootEnabled /t REG\_DWORD /d 0 /f
    if "!WTG\_SAN\_SHIELD!"=="Y" (
        >>"!\_WP\_OUT!" echo reg add "HKLM\\OFFLINE\_SYS\\ControlSet001\\Services\\partmgr\\Parameters" /v SanPolicy /t REG\_DWORD /d 4 /f
    )
    >>"!\_WP\_OUT!" echo reg unload HKLM\\OFFLINE\_SYS
)
if defined PREV\_BCD (
    >>"!\_WP\_OUT!" echo.
    >>"!\_WP\_OUT!" echo :: \[Step 8] Create Bootloader
    >>"!\_WP\_OUT!" echo !PREV\_BCD!
)
<nul set /p "=:: \[End of generated commands - review before running]" >>"!\_WP\_OUT!"
goto :eof

:COPY\_PIPELINE\_CMDS
call :WRITE\_PIPELINE\_TEMP "!CLIP\_TMP!"
if "%HAS\_CLIP%"=="1" (
clip < "!CLIP\_TMP!"
del /f /q "!CLIP\_TMP!" >nul 2>\&1
set "CLIP\_MSG=\[COPIED] Full Step 9 command list copied to clipboard."
) else (
copy /y "!CLIP\_TMP!" "!EXPORT\_FILE!" >nul 2>\&1
del /f /q "!CLIP\_TMP!" >nul 2>\&1
set "CLIP\_MSG=\[SAVED] !EXPORT\_FILE! \[clip.exe unavailable in WinPE]"
)
goto :eof

:EXPORT\_PIPELINE\_FILE
call :WRITE\_PIPELINE\_TEMP "!EXPORT\_FILE!"
set "CLIP\_MSG=\[EXPORTED] Saved standalone script: !EXPORT\_FILE!"
goto :eof

:COPY\_FILE
:: Copies a multi-line script file %1 to clipboard \[or exports to EXPORT\_FILE in WinPE]
set "\_CF\_SRC=%\~1"
set "\_CF\_LBL=%\~2"
if "%HAS\_CLIP%"=="1" (
clip < "!\_CF\_SRC!"
set "CLIP\_MSG=\[COPIED] !\_CF\_LBL! copied to clipboard."
) else (
copy /y "!\_CF\_SRC!" "!EXPORT\_FILE!" >nul 2>\&1
set "CLIP\_MSG=\[SAVED] !EXPORT\_FILE! \[clip.exe unavailable in WinPE]"
)
goto :eof

:EXEC\_VAR
:: Executes command stored in variable %1; skips execution if READ\_ONLY=1
set "\_EV\_CMD=!%\~1!"
if not "%\~2"=="" (
set "\_EV\_DISP=!%\~2!"
) else (
set "\_EV\_DISP=!\_EV\_CMD!"
)
if "!READ\_ONLY!"=="1" (
echo \[READ-ONLY] !\_EV\_DISP!
call :PUSH\_CMD \_EV\_DISP RO
set "\_EXEC\_RC=0"
goto :eof
)
echo \[CMD] !\_EV\_DISP!

>>"!LOG\_FILE!" echo \[%DATE% %TIME%] CMD: !\_EV\_DISP!
!\_EV\_CMD!
set "\_EXEC\_RC=!ERRORLEVEL!"
>>"!LOG\_FILE!" echo \[%DATE% %TIME%] RC=!\_EXEC\_RC!
call :PUSH\_CMD \_EV\_DISP !\_EXEC\_RC!
goto :eof

:ANNOUNCE\_CMD
set "\_AC\_TXT=!%\~1!"
if "!READ\_ONLY!"=="1" (
echo \[READ-ONLY] !\_AC\_TXT!
) else (
echo \[CMD] !\_AC\_TXT!
>>"!LOG\_FILE!" echo \[%DATE% %TIME%] CMD: !\_AC\_TXT!
)
goto :eof

:FINISH\_CMD
set "\_FC\_TXT=!%\~1!"
set "\_FC\_RC=%\~2"
if "!READ\_ONLY!"=="1" (
call :PUSH\_CMD \_FC\_TXT RO
goto :eof
)

>>"!LOG\_FILE!" echo \[%DATE% %TIME%] RC=!\_FC\_RC!
call :PUSH\_CMD \_FC\_TXT !\_FC\_RC!
goto :eof

:PUSH\_CMD
:: Formats 7-char status tag so "   1.\[NoAdmin] " aligns identically with "   1.\[OK     ] "
set "\_PC\_TXT=!%\~1!"
set "\_PC\_RC=%\~2"
if /i "!\_PC\_RC!"=="RO" (
if "!IS\_ADMIN!"=="0" (
set "\_PC\_TAG=NoAdmin"
) else (
set "\_PC\_TAG=DryRun "
)
) else if "!\_PC\_RC!"=="0" (
set "\_PC\_TAG=OK     "
) else (
set "\_PC\_TAG=RC=!\_PC\_RC!       "
set "\_PC\_TAG=!\_PC\_TAG:\~0,7!"
)
set "CH\_1=!CH\_2!"
set "CR\_1=!CR\_2!"
set "CH\_2=!CH\_3!"
set "CR\_2=!CR\_3!"
set "CH\_3=!CH\_4!"
set "CR\_3=!CR\_4!"
set "CH\_4=!\_PC\_TXT!"
set "CR\_4=!\_PC\_TAG!"
goto :eof

:: ============================================================================
:: GENERAL SUBROUTINES \[Pure ASCII]
:: ============================================================================
:LOG\_MSG
if "!READ\_ONLY!"=="1" goto :eof
set "\_LM=%\~1"

>>"!LOG\_FILE!" echo \[%DATE% %TIME%] !\_LM!
goto :eof

:LOG\_VAR
if "!READ\_ONLY!"=="1" goto :eof

>>"!LOG\_FILE!" echo \[%DATE% %TIME%] %\~1: !%\~1!
goto :eof

:RESTORE\_CP
if "!CP\_CHANGED!"=="1" (
call :IS\_NUM ORIG\_CP \_CP\_OK
if "!\_CP\_OK!"=="1" if not "!ORIG\_CP!"=="0" chcp !ORIG\_CP! >nul 2>\&1
set "CP\_CHANGED=0"
)
goto :eof

:LOAD\_LANG
call :LOAD\_EN\_DEFAULTS
if /i "!CUR\_LANG!"=="EN" (
call :RESTORE\_CP
goto :eof
)
chcp 65001 >nul 2>\&1
set "CP\_CHANGED=1"
set "\_LPFX=@@!CUR\_LANG!\~"
for /f "usebackq tokens=1,\* delims==" %%A in (`findstr /b /l "!\_LPFX!" "%\~f0"`) do (
set "\_LK=%%A"
set "\_LV=%%B"
set "\_LK=!\_LK:\~5!"
if defined \_LV set "\_LV=!*LV:@@=!"
set "L*!\_LK!=!\_LV!"
)
goto :eof

:LOAD\_EN\_DEFAULTS
set "L\_APP\_TITLE=DISM Windows Installer v0.1"
set "L\_MODE\_PE=Windows PE Setup"
set "L\_MODE\_WIN=Installed Windows"
set "L\_CUR\_CFG=Current Settings:"
set "L\_S\_IMG=Image"
set "L\_S\_IDX=Edition"
set "L\_S\_TGT=Target"
set "L\_S\_BCD=Bootloader"
set "L\_S\_OPT=Core"
set "L\_S\_TWK=Tweaks"
set "L\_S\_DRV=Drivers"
set "L\_NOT\_SET=Not set - press 1 to scan or I for ISO"
set "L\_FOUND\_MULTI=Multiple images found, press 1 to switch:"
set "L\_M1=Scan / Select Image File \[.wim / .esd / .swm]"
set "L\_M2=List Editions and Select Index \[DISM /Get-WimInfo]"
set "L\_M3=DiskPart Disk Tools \[View / Auto UEFI or MBR / Format / Mount EFI]"
set "L\_M4=Set Target Drive, Bootloader and Install Options \[Compact / Verify / RO]"
set "L\_M5=Driver Tools \[Export from Live/Offline OS/ISO/WIM/ESD and Inject]"
set "L\_M6=BCD Boot Menu Manager \[Add Windows / Default / Rename / Delete]"
set "L\_M7=BitLocker Control \[Default: Off / Offline Reg / manage-bde]"
set "L\_M8=OOBE Unattend XML \[Default: Skip MSA/Wi-Fi, Manual Local User]"
set "L\_MO=Optimize and Debloat \[Disable Ads/Telemetry, Remove Bloatware Appx]"
set "L\_MW=Windows To Go \[WTG] Mode and USB Disk Prep"
set "L\_MI=\[Optional Fallback] Extract Install Image from ISO \[Native / 7-Zip]"
set "L\_ML=Switch Language \[EN / TC / SC]"
set "L\_MC=Copy Full Step 9 Commands"
set "L\_M9=Start Windows Installation \[DISM /Apply-Image]"
set "L\_M0=Exit"
set "L\_BACK=Back to Main Menu"
set "L\_DOCK\_HDR=Command Dock - Last 4"
set "L\_DOCK\_EMPTY=(no commands executed yet)"
set "L\_DOCK\_NEXT=Next 9"
set "L\_PREV\_HDR=Command Preview"
set "L\_COPY\_PREV=Copy Preview Cmd"
set "L\_RO\_ALLOW\_PATH=Not found locally; allowed in Read-Only mode for command generation."
set "L\_RO\_MANUAL\_IDX=DISM query skipped without Admin; enter Edition Index manually \[e.g. 1 or 6]."
set "L\_RO\_NOADMIN\_LOCK=Admin rights required to disable Read-Only mode."
set "L\_RO\_BLOCKED=Interactive write tools are disabled in Read-Only mode."
set "L\_RO\_NO\_EXEC=Direct execution is disabled in Read-Only mode."
set "L\_P\_OPT=Enter option:"
set "L\_P\_PATH=Enter or drag path:"
set "L\_P\_INDEX=Enter Index number \[e.g. 1 or 6]:"
set "L\_P\_DISKNUM=Enter Disk number \[e.g. 0]:"
set "L\_P\_VOLNUM=Enter Volume number:"
set "L\_P\_PARTNUM=Enter EFI Partition number \[usually 1]:"
set "L\_P\_EFILTR=EFI drive letter \[A-Z]"
set "L\_P\_WINLTR=Windows drive letter \[A-Z]"
set "L\_P\_DRV=Enter drive letter \[e.g. W]:"
set "L\_P\_WIN\_DRV=Windows drive letter"
set "L\_P\_OUT\_DIR=Output folder"
set "L\_SCAN\_MSG=Scanning drives for \\sources\\install.\* and \\ExtractedWIM\\install.\* ..."
set "L\_NO\_IMG\_FOUND=No image found. Use Menu I for raw .iso."
set "L\_P\_IMG\_HINT=Enter number above or drag full path \[empty cancels]:"
set "L\_ERR\_ADMIN=\[ERROR] Right-click this file and Run as administrator."
set "L\_ERR\_NOTFOUND=\[ERROR] Not found:"
set "L\_ERR\_NOIMG=\[ERROR] Please select a source image first."
set "L\_ERR\_NOIDX=\[ERROR] Please select an Edition Index first."
set "L\_ERR\_NOTGT=\[ERROR] Please set Target Drive first."
set "L\_ERR\_NUM=\[ERROR] Input must be numeric."
set "L\_ERR\_LTR=\[ERROR] Invalid drive letter \[must be A-Z]."
set "L\_ERR\_GUID=\[ERROR] Invalid GUID format \[must be enclosed in braces, e.g. {current} or {xxxxxxxx-...}]."
set "L\_ERR\_XDRV=\[ERROR] WinPE RAM drive X: cannot be used."
set "L\_ERR\_SYSDRV=\[BLOCKED] Cannot target current running Windows drive."
set "L\_ERR\_SAME\_LTR=\[ERROR] Boot and Windows drive letters must differ."
set "L\_ERR\_SAME\_UEFI=\[BLOCKED] Boot and Target drives cannot be identical for UEFI/ALL/WTG \[use separate FAT32 EFI or BIOS mode]."
set "L\_ERR\_USED=\[ERROR] Drive letter already in use:"
set "L\_ERR\_NOWIN=\[ERROR] Valid Windows installation not found on that drive."
set "L\_ERR\_DISM\_READ=\[ERROR] DISM failed to read this image."
set "L\_ERR\_WTG\_BOOT=\[BLOCKED] WTG Mode requires an explicit USB Boot Drive \[not AUTO]."
set "L\_ERR\_RESERVE\_USR=\[ERROR] Reserved Windows built-in account name cannot be used."
set "L\_WARN\_WIPE=\[WARNING] DiskPart clean WILL ERASE ALL DATA on the selected disk."
set "L\_WARN\_NOT\_OSDISK=\[CHECK] Verify the partitions above do NOT belong to your running Windows disk."
set "L\_DP1=List Partitions of a Disk \[list partition]"
set "L\_DP2=Auto Partition Disk: UEFI / GPT \[WIPES DISK - EFI+MSR+Win]"
set "L\_DP3=Auto Partition Disk: Legacy BIOS / MBR \[WIPES DISK - Active]"
set "L\_DP4=Quick Format Single Volume as NTFS \[Keeps other partitions]"
set "L\_DP5=Mount Existing Hidden EFI Partition \[Assign Letter]"
set "L\_DP6=Remove Drive Letter from Volume \[Hide EFI]"
set "L\_DP7=Open Interactive DiskPart Window"
set "L\_TB1=Set Target Drive"
set "L\_TB2=Configure BCDBoot \[Boot Drive / Firmware / Keep Default]"
set "L\_TB3=Toggle Compact OS \[/Compact]"
set "L\_TB4=Toggle Verify Image \[/Verify]"
set "L\_TB5=Toggle Disable Auto BitLocker on Install"
set "L\_TB6=Toggle Skip OOBE MSA/Wi-Fi on Install"
set "L\_TB7=Toggle Main Menu Bottom Command Dock"
set "L\_TB8=Toggle Read-Only / Dry-Run Mode \[Command Generator]"
set "L\_NOTE\_26H2\_DRV=Note \[Win11 26H2+]: Prefer WHCP-signed drivers for kernel trust."
set "L\_DR1=Export Drivers from Current Running Windows \[/Online]"
set "L\_DR2=Export Drivers from Offline Windows Drive \[e.g. Old C:]"
set "L\_DR3=Export Drivers from ISO / WIM / ESD / SWM Image \[incl. Driver ISO]"
set "L\_DR4=Inject Drivers into Offline Windows Now \[/Add-Driver]"
set "L\_DR5=List Installed Third-Party Drivers \[/Get-Drivers]"
set "L\_DR6=Set / Clear Auto-Inject Folder for Installation"
set "L\_DR7=Toggle /ForceUnsigned"
set "L\_BC1=Add Installed Windows to Boot Menu \[BCDBoot]"
set "L\_BC2=View Current Boot Menu Entries"
set "L\_BC3=Set Default OS and Menu Timeout"
set "L\_BC4=Rename Boot Menu Entry \[description]"
set "L\_BC5=Delete Boot Menu Entry \[/delete]"
set "L\_BC6=Switch Target BCD Drive \[/store]"
set "L\_BL1=Toggle Disable Auto BitLocker on Install"
set "L\_BL2=Apply/Remove PreventDeviceEncryption Policy \[Offline/Live]"
set "L\_BL3=View BitLocker Status \[manage-bde -status]"
set "L\_BL4=Unlock BitLocker Drive \[Recovery Key / Password]"
set "L\_BL5=Turn Off / Decrypt BitLocker \[manage-bde -off]"
set "L\_BL6=Suspend / Resume BitLocker Protection"
set "L\_BL7=Manually Turn On BitLocker \[manage-bde -on]"
set "L\_OB1=Toggle Auto-Skip OOBE MSA/Wi-Fi on Install"
set "L\_OB2=Switch Account Mode \[PROMPT Manual / USER Auto]"
set "L\_OB3=Configure Auto Account Username and Password \[USER mode]"
set "L\_OB4=Set / Clear Optional Computer Name"
set "L\_OB5=Set / Clear Optional First-Logon Script"
set "L\_OB6=Select XML Architecture \[AUTO / amd64 / arm64]"
set "L\_OB7=Apply unattend.xml + BypassNRO to Offline Windows Now"
set "L\_OB8=Remove unattend.xml from Offline Windows"
set "L\_OPT\_DESC=Dism++ style privacy tweaks and pure DISM Appx debloating \[No PowerShell]."
set "L\_OP1=Toggle Disable Ads and Telemetry during Installation"
set "L\_OP2=Toggle Remove Preset Bloatware Appx during Installation"
set "L\_OP3=Apply Disable Ads and Telemetry Now \[Offline or Live Windows]"
set "L\_OP4=List Provisioned Appx Packages on a Windows Drive"
set "L\_OP5=Remove Safe Preset Bloatware Appx Now \[Keeps Store/Calc/Photos]"
set "L\_OP6=Remove Provisioned Appx by Keyword \[e.g. Xbox, Bing, Teams]"
set "L\_WT1=Toggle Windows To Go \[WTG] Mode for Installation"
set "L\_WT2=Toggle Shield Host Internal Disks \[SanPolicy=4]"
set "L\_WT3=Prep USB Disk: MBR Dual-Boot \[300MB FAT32 Active + NTFS, UEFI+BIOS]"
set "L\_WT4=Prep USB Disk: GPT Pure UEFI \[260MB EFI + MSR + NTFS, 2TB+ SSD]"
set "L\_WT5=Apply WTG Registry Tweaks to an Existing Offline Windows Now"
set "L\_DONE\_INSTALL=All installation steps completed. Reboot and remove install media."
goto :eof

:CLEAN\_INPUT
if not defined %\~1 goto :eof
set "%\~1=!%\~1:"=!"
goto :eof

:IS\_NUM
set "\_N\_VAL=!%\~1!"
set "%\~2=0"
if not defined \_N\_VAL goto :eof
set "\_N\_BAD="
for /f "eol=0 delims=0123456789" %%A in ("0!\_N\_VAL!") do set "\_N\_BAD=1"
if not defined \_N\_BAD set "%\~2=1"
goto :eof

:IS\_SAFE\_GUID
set "\_G\_VAL=!%\~1!"
set "%\~2=0"
if not defined \_G\_VAL goto :eof
if not "!\_G\_VAL:\~0,1!"=="{" goto :eof
if not "!\_G\_VAL:\~-1!"=="}" goto :eof
set "*G\_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-{}*" %%A in ("A!\_G\_VAL!") do set "\_G\_BAD=1"
if not defined \_G\_BAD set "%\~2=1"
goto :eof

:IS\_SAFE\_USER
set "\_U\_VAL=!%\~1!"
set "%\~2=0"
if not defined \_U\_VAL goto :eof
if not "!\_U\_VAL:\~20,1!"=="" goto :eof
set "*U\_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789*-" %%A in ("A!\_U\_VAL!") do set "\_U\_BAD=1"
if not defined \_U\_BAD set "%\~2=1"
goto :eof

:IS\_SAFE\_COMP
set "\_C\_VAL=!%\~1!"
set "%\~2=0"
if not defined \_C\_VAL goto :eof
if not "!\_C\_VAL:\~15,1!"=="" goto :eof
if "!\_C\_VAL:\~0,1!"=="-" goto :eof
if "!\_C\_VAL:\~-1!"=="-" goto :eof
set "\_C\_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-" %%A in ("A!\_C\_VAL!") do set "\_C\_BAD=1"
if defined \_C\_BAD goto :eof
set "\_C\_HASLTR="
for /f "eol=0 delims=0123456789-" %%A in ("0!\_C\_VAL!") do set "\_C\_HASLTR=1"
if defined \_C\_HASLTR set "%\~2=1"
goto :eof

:IS\_SAFE\_PASS
set "\_P\_VAL=!%\~1!"
set "%\~2=0"
if not defined \_P\_VAL goto :eof
set "*P\_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789*-.@#+" %%A in ("A!\_P\_VAL!") do set "\_P\_BAD=1"
if not defined \_P\_BAD set "%\~2=1"
goto :eof

:IS\_SAFE\_LABEL
set "\_B\_VAL=!%\~1!"
set "%\~2=0"
if not defined \_B\_VAL goto :eof
if not "!\_B\_VAL:\~32,1!"=="" goto :eof
set "*B\_BAD="
for /f "eol=A delims=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789*- " %%A in ("A!\_B\_VAL!") do set "\_B\_BAD=1"
if not defined \_B\_BAD set "%\~2=1"
goto :eof

:NORM\_LETTER
set "\_L=!%\~1!"
if not defined \_L goto :eof
set "\_L=!\_L: =!"
set "\_L=!\_L:=!"
set "\_L=!\_L::=!"
set "\_L=!\_L:\~0,1!"
set "\_VALID="
for %%A in (A B C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
if /i "!\_L!"=="%%A" set "\_VALID=%%A"
)
set "%\~1=!\_VALID!"
goto :eof

:NORM\_DRIVE
call :NORM\_LETTER %\~1
if defined %\~1 set "%\~1=!%\~1!:"
goto :eof

:IS\_LETTER\_USED
set "\_CHK\_L=%\~1"
set "%\~2=0"
if exist "!\_CHK\_L!:" set "%\~2=1"
if "!%\~2!"=="1" goto :eof
mountvol 2>nul | findstr /i /l /c:"!\_CHK\_L!:" >nul 2>\&1
if not errorlevel 1 set "%\~2=1"
goto :eof

:WARN\_IF\_SWM\_SUBFILE
for %%F in ("%\~1") do (
if /i "%%\~xF"==".swm" (
set "\_SW\_N=%%\~nF"
set "\_SW\_LAST=!\_SW\_N:\~-1!"
call :IS\_NUM \_SW\_LAST \_SW\_IS\_NUM
if "!\_SW\_IS\_NUM!"=="1" echo \[WARNING] Select the FIRST .swm file \[e.g. install.swm], not %%\~nxF.
)
)
goto :eof

:PROMPT\_USE\_DRV\_DIR
set "\_NEW\_D=%\~1"
set "USE\_NOW="
set /p "USE\_NOW=Set as Auto-Inject Drivers Folder for install? \[Y/N]: "
call :CLEAN\_INPUT USE\_NOW
if /i "!USE\_NOW!"=="Y" set "DRV\_DIR=!\_NEW\_D!"
pause
goto :eof

:PICK\_IMG\_IN\_FOLDER
set "\_FDIR=%\~1"
set "%\~2="
set "\_P\_CNT=0"
for %%I in (install.wim install.esd install.swm boot.wim) do (
if exist "!\_FDIR!%%I" (
set /a \_P\_CNT+=1
set "*P\_ITEM*!\_P\_CNT!=!\_FDIR!%%I"
)
)
if "!\_P\_CNT!"=="0" goto :eof
if "!\_P\_CNT!"=="1" (set "%\~2=!\_P\_ITEM\_1!" \& goto :eof)
for /L %%K in (1,1,!\_P\_CNT!) do echo   \[%%K] !*P\_ITEM*%%K!
set "\_P\_SEL="
set /p "\_P\_SEL=Select \[default 1]: "
call :CLEAN\_INPUT \_P\_SEL
if not defined \_P\_SEL set "\_P\_SEL=1"
for /L %%K in (1,1,!\_P\_CNT!) do if "!\_P\_SEL!"=="%%K" set "%\~2=!*P\_ITEM*%%K!"
goto :eof

:MOUNT\_ISO\_WIN
set "\_M\_ISO=%\~1"
set "%\~2="
set "\_B\_DRVS= "
for %%D in (A B C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
if exist "%%D:" set "\_B\_DRVS=!\_B\_DRVS!%%D "
)
set "\_MI\_SUM=mount-iso "!\_M\_ISO!""
call :ANNOUNCE\_CMD \_MI\_SUM
start "" "!\_M\_ISO!"
set "\_M\_OUT="
for /L %%I in (1,1,8) do (
if not defined \_M\_OUT (
ping -n 2 127.0.0.1 >nul
for %%D in (D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
if not defined \_M\_OUT (
echo !\_B\_DRVS! | findstr /C:" %%D " >nul
if errorlevel 1 if exist "%%D:" set "\_M\_OUT=%%D:"
)
)
)
)
if defined \_M\_OUT (
echo \[OK] Mounted virtual drive: !\_M\_OUT!
set "%\~2=!\_M\_OUT!"
call :FINISH\_CMD \_MI\_SUM 0
goto :eof
)
echo \[INFO] Virtual drive not auto-detected \[or already mounted].
echo        Right-click the .iso in Explorer and click Mount, then enter its drive letter:
set "\_IN\_M="
set /p "\_IN\_M=Virtual drive \[e.g. E:, empty cancels]: "
call :CLEAN\_INPUT \_IN\_M
if not defined \_IN\_M (call :FINISH\_CMD \_MI\_SUM 1 \& goto :eof)
call :NORM\_DRIVE \_IN\_M
if defined \_IN\_M if exist "!\_IN\_M!" (
set "%\~2=!\_IN\_M!"
call :FINISH\_CMD \_MI\_SUM 0
goto :eof
)
call :FINISH\_CMD \_MI\_SUM 1
goto :eof

:UNLOAD\_HIVE\_SAFE
set "\_UH=%\~1"
reg unload !\_UH! >nul 2>\&1
if errorlevel 1 (
ping -n 2 127.0.0.1 >nul
reg unload !\_UH! >nul 2>\&1
if errorlevel 1 (
echo \[WARNING] Hive !\_UH! still locked. Run manually: reg unload !\_UH!
set "LOCKED\_HIVES=!LOCKED\_HIVES! !\_UH!"
)
)
goto :eof

:APPLY\_OOBE\_UNATTEND
set "\_SUB\_RC=0"
set "\_O\_DRV=%\~1"
set "\_PANTHER=!\_O\_DRV!\\Windows\\Panther"
set "\_XML=!\_PANTHER!\\unattend.xml"
set "\_ARCH=amd64"
if /i "!OOBE\_ARCH!"=="arm64" set "\_ARCH=arm64"
if /i "!OOBE\_ARCH!"=="AUTO" if /i "%PROCESSOR\_ARCHITECTURE%"=="ARM64" set "\_ARCH=arm64"
set "\_OB\_SUM=write "!\_XML!" \[!\_ARCH!/!OOBE\_MODE!] + reg BypassNRO=1"
call :ANNOUNCE\_CMD \_OB\_SUM
if "!READ\_ONLY!"=="1" (
call :FINISH\_CMD \_OB\_SUM 0
goto :eof
)
if not exist "!\_O\_DRV!\\Windows\\System32" (echo !L\_ERR\_NOWIN! \& set "\_SUB\_RC=1" \& call :FINISH\_CMD \_OB\_SUM 1 \& goto :eof)
if not exist "!\_PANTHER!" mkdir "!\_PANTHER!" >nul 2>\&1

set "\_HAS\_FL=0"
if defined OOBE\_FIRSTLOGON if exist "!OOBE\_FIRSTLOGON!" (
if not exist "!\_O\_DRV!\\Windows\\Setup\\Scripts" mkdir "!\_O\_DRV!\\Windows\\Setup\\Scripts" >nul 2>\&1
copy /y "!OOBE\_FIRSTLOGON!" "!\_O\_DRV!\\Windows\\Setup\\Scripts\\FirstLogon.cmd" >nul 2>\&1
if not errorlevel 1 (
set "\_HAS\_FL=1"
) else (
echo \[WARNING] Failed to copy FirstLogon script.
)
)

>"!\_XML!" echo ^<?xml version="1.0" encoding="utf-8"?^>
>>"!\_XML!" echo ^<unattend xmlns="urn:schemas-microsoft-com:unattend"^>
if defined OOBE\_COMPNAME (
    >>"!\_XML!" echo   ^<settings pass="specialize"^>
    >>"!\_XML!" echo     ^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="!\_ARCH!" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^>
    >>"!\_XML!" echo       ^<ComputerName^>!OOBE\_COMPNAME!^</ComputerName^>
    >>"!\_XML!" echo     ^</component^>
    >>"!\_XML!" echo   ^</settings^>
)
>>"!\_XML!" echo   ^<settings pass="oobeSystem"^>
>>"!\_XML!" echo     ^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="!\_ARCH!" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIC/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"^>
>>"!\_XML!" echo       ^<OOBE^>
>>"!\_XML!" echo         ^<HideEULAPage^>true^</HideEULAPage^>
>>"!\_XML!" echo         ^<HideLocalAccountScreen^>false^</HideLocalAccountScreen^>
>>"!\_XML!" echo         ^<HideOnlineAccountScreens^>true^</HideOnlineAccountScreens^>
>>"!\_XML!" echo         ^<HideWirelessSetupInOOBE^>true^</HideWirelessSetupInOOBE^>
>>"!\_XML!" echo         ^<ProtectYourPC^>3^</ProtectYourPC^>
>>"!\_XML!" echo       ^</OOBE^>
if /i "!OOBE\_MODE!"=="USER" (
    >>"!\_XML!" echo       ^<UserAccounts^>
    >>"!\_XML!" echo         ^<LocalAccounts^>
    >>"!\_XML!" echo           ^<LocalAccount wcm:action="add"^>
    >>"!\_XML!" echo             ^<Name^>!OOBE\_USER!^</Name^>
    >>"!\_XML!" echo             ^<DisplayName^>!OOBE\_USER!^</DisplayName^>
    >>"!\_XML!" echo             ^<Group^>Administrators^</Group^>
    >>"!\_XML!" echo             ^<Password^>
    if defined OOBE\_PASS (
        >>"!\_XML!" echo               ^<Value^>!OOBE\_PASS!^</Value^>
    ) else (
        >>"!\_XML!" echo               ^<Value^>^</Value^>
    )
    >>"!\_XML!" echo               ^<PlainText^>true^</PlainText^>
    >>"!\_XML!" echo             ^</Password^>
    >>"!\_XML!" echo           ^</LocalAccount^>
    >>"!\_XML!" echo         ^</LocalAccounts^>
    >>"!\_XML!" echo       ^</UserAccounts^>
)
if "!\_HAS\_FL!"=="1" (
    >>"!\_XML!" echo       ^<FirstLogonCommands^>
    >>"!\_XML!" echo         ^<SynchronousCommand wcm:action="add"^>
    >>"!\_XML!" echo           ^<Order^>1^</Order^>
    >>"!\_XML!" echo           ^<Description^>Custom Post-Install Script^</Description^>
    >>"!\_XML!" echo           ^<CommandLine^>cmd.exe /c "%%SystemRoot%%\\Setup\\Scripts\\FirstLogon.cmd"^</CommandLine^>
    >>"!\_XML!" echo         ^</SynchronousCommand^>
    >>"!\_XML!" echo       ^</FirstLogonCommands^>
)
>>"!\_XML!" echo     ^</component^>
>>"!\_XML!" echo   ^</settings^>
>>"!\_XML!" echo ^</unattend^>
if exist "!\_XML!" (
    echo \[OK] !\_XML! \[!\_ARCH! / !OOBE\_MODE!]
) else (
    echo \[ERROR] Failed to write !\_XML!
    set "\_SUB\_RC=1"
)

set "\_SW\_HIVE=!\_O\_DRV!\\Windows\\System32\\config\\SOFTWARE"
if exist "!\_SW\_HIVE!" (
reg unload HKLM\\OFFLINE\_SW >nul 2>\&1
reg load HKLM\\OFFLINE\_SW "!\_SW\_HIVE!" >nul 2>\&1
if not errorlevel 1 (
reg add "HKLM\\OFFLINE\_SW\\Microsoft\\Windows\\CurrentVersion\\OOBE" /v BypassNRO /t REG\_DWORD /d 1 /f >nul 2>\&1
call :UNLOAD\_HIVE\_SAFE HKLM\\OFFLINE\_SW
echo \[OK] BypassNRO=1 \[!\_O\_DRV!]
)
)
call :FINISH\_CMD \_OB\_SUM !\_SUB\_RC!
goto :eof

:APPLY\_BITLOCKER\_POLICY
set "\_SUB\_RC=0"
set "\_BL\_DRV=%\~1"
set "\_BL\_VAL=%\~2"
set "\_BL\_SUM=reg add \[BitLocker PreventDeviceEncryption=!\_BL\_VAL! on !\_BL\_DRV!]"
call :ANNOUNCE\_CMD \_BL\_SUM
if "!READ\_ONLY!"=="1" (
call :FINISH\_CMD \_BL\_SUM 0
goto :eof
)

if "%IS\_WINPE%"=="0" if /i "!\_BL\_DRV!"=="%SystemDrive%" (
reg add "HKLM\\SYSTEM\\CurrentControlSet\\Control\\BitLocker" /v PreventDeviceEncryption /t REG\_DWORD /d !\_BL\_VAL! /f >nul
set "\_SUB\_RC=!ERRORLEVEL!"
if "!\_SUB\_RC!"=="0" echo \[OK] PreventDeviceEncryption=!\_BL\_VAL! \[Live OS]
call :FINISH\_CMD \_BL\_SUM !\_SUB\_RC!
goto :eof
)
set "\_SYS\_HIVE=!\_BL\_DRV!\\Windows\\System32\\config\\SYSTEM"
if not exist "!\_SYS\_HIVE!" (echo !L\_ERR\_NOTFOUND! "!\_SYS\_HIVE!" \& set "\_SUB\_RC=1" \& call :FINISH\_CMD \_BL\_SUM 1 \& goto :eof)
reg unload HKLM\\OFFLINE\_SYS >nul 2>\&1
reg load HKLM\\OFFLINE\_SYS "!\_SYS\_HIVE!" >nul || (echo \[ERROR] reg load SYSTEM failed \& set "\_SUB\_RC=1" \& call :FINISH\_CMD \_BL\_SUM 1 \& goto :eof)
set "\_CS\_NAME=ControlSet001"
for /f "tokens=3" %%R in ('reg query "HKLM\\OFFLINE\_SYS\\Select" /v Current 2^>nul ^| findstr /i "Current"') do (
if /i "%%R"=="0x2" set "\_CS\_NAME=ControlSet002"
if /i "%%R"=="0x3" set "\_CS\_NAME=ControlSet003"
)
reg add "HKLM\\OFFLINE\_SYS!\_CS\_NAME!\\Control\\BitLocker" /v PreventDeviceEncryption /t REG\_DWORD /d !\_BL\_VAL! /f >nul
set "\_SUB\_RC=!ERRORLEVEL!"
call :UNLOAD\_HIVE\_SAFE HKLM\\OFFLINE\_SYS
if "!\_SUB\_RC!"=="0" (
echo \[OK] PreventDeviceEncryption=!\_BL\_VAL! \[!\_BL\_DRV! / !\_CS\_NAME!]
) else (
echo \[ERROR] Failed to write BitLocker policy \[Code: !\_SUB\_RC!].
)
call :FINISH\_CMD \_BL\_SUM !\_SUB\_RC!
goto :eof

:APPLY\_ADS\_TELEMETRY
set "\_SUB\_RC=0"
set "\_AD\_DRV=%\~1"
set "\_AD\_SUM=reg add \[Ads/Telemetry: 28 keys + DiagTrack=4 on !\_AD\_DRV!]"
call :ANNOUNCE\_CMD \_AD\_SUM
if "!READ\_ONLY!"=="1" (
call :FINISH\_CMD \_AD\_SUM 0
goto :eof
)

set "\_IS\_LIVE=0"
if "%IS\_WINPE%"=="0" if /i "!\_AD\_DRV!"=="%SystemDrive%" set "\_IS\_LIVE=1"

if "!\_IS\_LIVE!"=="1" (
call :WRITE\_ADS\_SW "HKLM\\SOFTWARE"
call :WRITE\_ADS\_USER "HKCU"
reg add "HKLM\\SYSTEM\\CurrentControlSet\\Services\\DiagTrack" /v Start /t REG\_DWORD /d 4 /f >nul 2>\&1
reg add "HKLM\\SYSTEM\\CurrentControlSet\\Services\\dmwappushservice" /v Start /t REG\_DWORD /d 4 /f >nul 2>\&1
echo \[OK] Disabled Ads, Consumer Features and Telemetry on Live OS.
call :FINISH\_CMD \_AD\_SUM 0
goto :eof
)

if not exist "!\_AD\_DRV!\\Windows\\System32\\config\\SOFTWARE" (echo !L\_ERR\_NOWIN! \& set "\_SUB\_RC=1" \& call :FINISH\_CMD \_AD\_SUM 1 \& goto :eof)

reg unload HKLM\\OFFLINE\_SW >nul 2>\&1
reg load HKLM\\OFFLINE\_SW "!\_AD\_DRV!\\Windows\\System32\\config\\SOFTWARE" >nul 2>\&1
if not errorlevel 1 (
call :WRITE\_ADS\_SW "HKLM\\OFFLINE\_SW"
call :UNLOAD\_HIVE\_SAFE HKLM\\OFFLINE\_SW
echo \[OK] Applied SOFTWARE Ads/Telemetry policies \[!\_AD\_DRV!].
) else (
echo \[WARNING] Could not load SOFTWARE hive on !\_AD\_DRV!.
set "\_SUB\_RC=1"
)

if exist "!\_AD\_DRV!\\Users\\Default\\NTUSER.DAT" (
reg unload HKLM\\OFFLINE\_DEF >nul 2>\&1
reg load HKLM\\OFFLINE\_DEF "!\_AD\_DRV!\\Users\\Default\\NTUSER.DAT" >nul 2>\&1
if not errorlevel 1 (
call :WRITE\_ADS\_USER "HKLM\\OFFLINE\_DEF"
call :UNLOAD\_HIVE\_SAFE HKLM\\OFFLINE\_DEF
echo \[OK] Applied Default User ContentDelivery/Ads policies \[!\_AD\_DRV!].
)
)

if exist "!\_AD\_DRV!\\Windows\\System32\\config\\SYSTEM" (
reg unload HKLM\\OFFLINE\_SYS >nul 2>\&1
reg load HKLM\\OFFLINE\_SYS "!\_AD\_DRV!\\Windows\\System32\\config\\SYSTEM" >nul 2>\&1
if not errorlevel 1 (
set "\_CS\_NAME=ControlSet001"
for /f "tokens=3" %%R in ('reg query "HKLM\\OFFLINE\_SYS\\Select" /v Current 2^>nul ^| findstr /i "Current"') do (
if /i "%%R"=="0x2" set "\_CS\_NAME=ControlSet002"
if /i "%%R"=="0x3" set "\_CS\_NAME=ControlSet003"
)
reg add "HKLM\\OFFLINE\_SYS!\_CS\_NAME!\\Services\\DiagTrack" /v Start /t REG\_DWORD /d 4 /f >nul 2>\&1
reg add "HKLM\\OFFLINE\_SYS!\_CS\_NAME!\\Services\\dmwappushservice" /v Start /t REG\_DWORD /d 4 /f >nul 2>\&1
call :UNLOAD\_HIVE\_SAFE HKLM\\OFFLINE\_SYS
echo \[OK] Disabled DiagTrack/Telemetry services \[!\_AD\_DRV!].
)
)
call :FINISH\_CMD \_AD\_SUM !\_SUB\_RC!
goto :eof

:WRITE\_ADS\_SW
set "\_SWB=%\~1"
reg add "!\_SWB!\\Policies\\Microsoft\\Windows\\DataCollection" /v AllowTelemetry /t REG\_DWORD /d 0 /f >nul 2>\&1
reg add "!\_SWB!\\Policies\\Microsoft\\Windows\\DataCollection" /v DoNotShowFeedbackNotifications /t REG\_DWORD /d 1 /f >nul 2>\&1
reg add "!\_SWB!\\Microsoft\\Windows\\CurrentVersion\\Policies\\DataCollection" /v AllowTelemetry /t REG\_DWORD /d 0 /f >nul 2>\&1
reg add "!\_SWB!\\Policies\\Microsoft\\Windows\\CloudContent" /v DisableWindowsConsumerFeatures /t REG\_DWORD /d 1 /f >nul 2>\&1
reg add "!\_SWB!\\Policies\\Microsoft\\Windows\\CloudContent" /v DisableSoftLanding /t REG\_DWORD /d 1 /f >nul 2>\&1
reg add "!\_SWB!\\Policies\\Microsoft\\Windows\\CloudContent" /v DisableCloudOptimizedContent /t REG\_DWORD /d 1 /f >nul 2>\&1
reg add "!\_SWB!\\Policies\\Microsoft\\Windows\\AdvertisingInfo" /v DisabledByGroupPolicy /t REG\_DWORD /d 1 /f >nul 2>\&1
reg add "!\_SWB!\\Policies\\Microsoft\\Windows\\Windows Search" /v AllowCortana /t REG\_DWORD /d 0 /f >nul 2>\&1
reg add "!\_SWB!\\Policies\\Microsoft\\Windows\\System" /v EnableActivityFeed /t REG\_DWORD /d 0 /f >nul 2>\&1
reg add "!\_SWB!\\Policies\\Microsoft\\Windows\\System" /v PublishUserActivities /t REG\_DWORD /d 0 /f >nul 2>\&1
goto :eof

:WRITE\_ADS\_USER
set "\_UB=%\~1"
set "\_CDM=!\_UB!\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager"
for %%V in (
ContentDeliveryAllowed OemPreInstalledAppsEnabled PreInstalledAppsEnabled
PreInstalledAppsEverEnabled SilentInstalledAppsEnabled SystemPaneSuggestionsEnabled
SoftLandingEnabled SubscribedContent-338388Enabled SubscribedContent-338389Enabled
SubscribedContent-338393Enabled SubscribedContent-353694Enabled SubscribedContent-353696Enabled
) do (
reg add "!\_CDM!" /v %%V /t REG\_DWORD /d 0 /f >nul 2>\&1
)
reg add "!\_UB!\\Software\\Microsoft\\Windows\\CurrentVersion\\AdvertisingInfo" /v Enabled /t REG\_DWORD /d 0 /f >nul 2>\&1
reg add "!\_UB!\\Software\\Microsoft\\Windows\\CurrentVersion\\Privacy" /v TailoredExperiencesWithDiagnosticDataEnabled /t REG\_DWORD /d 0 /f >nul 2>\&1
reg add "!\_UB!\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced" /v Start\_IrisRecommendations /t REG\_DWORD /d 0 /f >nul 2>\&1
reg add "!\_UB!\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced" /v ShowSyncProviderNotifications /t REG\_DWORD /d 0 /f >nul 2>\&1
reg add "!\_UB!\\Software\\Policies\\Microsoft\\Windows\\Explorer" /v DisableSearchBoxSuggestions /t REG\_DWORD /d 1 /f >nul 2>\&1
reg add "!\_UB!\\Software\\Microsoft\\Siuf\\Rules" /v NumberOfSIUFInPeriod /t REG\_DWORD /d 0 /f >nul 2>\&1
goto :eof

:APPLY\_DEBLOAT\_PRESET
set "\_SUB\_RC=0"
set "\_DB\_DRV=%\~1"
set "\_D\_TGT=/Image:!\_DB\_DRV!"
if "%IS\_WINPE%"=="0" if /i "!\_DB\_DRV!"=="%SystemDrive%" set "\_D\_TGT=/Online"
set "\_RM\_CNT=0"
set "\_RM\_FAIL=0"
set "\_DB\_SUM=dism !\_D\_TGT! /Remove-ProvisionedAppxPackage \[Safe Preset]"
call :ANNOUNCE\_CMD \_DB\_SUM
if "!READ\_ONLY!"=="1" (
call :FINISH\_CMD \_DB\_SUM 0
goto :eof
)
echo Scanning provisioned Appx packages on !\_DB\_DRV! ...
dism /English !\_D\_TGT! /Get-ProvisionedAppxPackages > "!APPX\_TMP!" 2>\&1
set "\_SUB\_RC=!ERRORLEVEL!"
if not "!\_SUB\_RC!"=="0" (
echo \[ERROR] DISM /Get-ProvisionedAppxPackages failed \[Code: !\_SUB\_RC!].
echo         Older WinPE may not support servicing newer Windows 11 images.
del /f /q "!APPX\_TMP!" >nul 2>\&1
call :FINISH\_CMD \_DB\_SUM !\_SUB\_RC!
goto :eof
)
for /f "tokens=2 delims=:" %%P in ('findstr /i /b "PackageName" "!APPX\_TMP!"') do (
set "\_PKG=%%P"
set "\_PKG=!*PKG: =!"
for /f "tokens=1 delims=*" %%N in ("!\_PKG!") do set "\_PNAME=%%N"
set "\_HIT=0"
for %%B in (!BLOAT\_LIST!) do (
if /i "!\_PNAME!"=="%%B" set "\_HIT=1"
)
if "!\_HIT!"=="1" (
echo   Removing !\_PKG! ...
>>"!LOG\_FILE!" echo \[%DATE% %TIME%] CMD: dism /English !\_D\_TGT! /Remove-ProvisionedAppxPackage /PackageName:!\_PKG!
dism /English !\_D\_TGT! /Remove-ProvisionedAppxPackage /PackageName:!\_PKG! >nul 2>\&1
if not errorlevel 1 (set /a \_RM\_CNT+=1) else (set /a \_RM\_FAIL+=1)
)
)
del /f /q "!APPX\_TMP!" >nul 2>\&1
echo \[OK] Removed !\_RM\_CNT! preset bloatware package\[s] on !\_DB\_DRV! \[Failed/Skipped: !\_RM\_FAIL!].
set "\_DB\_SUM=dism !\_D\_TGT! /Remove-Appx \[Preset OK:!\_RM\_CNT! Fail:!\_RM\_FAIL!]"
call :FINISH\_CMD \_DB\_SUM 0
goto :eof

:APPLY\_WTG\_POLICY
set "\_SUB\_RC=0"
set "\_WT\_DRV=%\~1"
set "\_WT\_SUM=reg add \[WTG PortableOS=1 / Hiberboot=0 / SAN:!WTG\_SAN\_SHIELD! on !\_WT\_DRV!]"
call :ANNOUNCE\_CMD \_WT\_SUM
if "!READ\_ONLY!"=="1" (
call :FINISH\_CMD \_WT\_SUM 0
goto :eof
)
set "\_SYS\_HIVE=!\_WT\_DRV!\\Windows\\System32\\config\\SYSTEM"
if not exist "!\_SYS\_HIVE!" (echo !L\_ERR\_NOWIN! \& set "\_SUB\_RC=1" \& call :FINISH\_CMD \_WT\_SUM 1 \& goto :eof)
reg unload HKLM\\OFFLINE\_SYS >nul 2>\&1
reg load HKLM\\OFFLINE\_SYS "!\_SYS\_HIVE!" >nul || (echo \[ERROR] reg load SYSTEM failed \& set "\_SUB\_RC=1" \& call :FINISH\_CMD \_WT\_SUM 1 \& goto :eof)
set "\_CS\_NAME=ControlSet001"
for /f "tokens=3" %%R in ('reg query "HKLM\\OFFLINE\_SYS\\Select" /v Current 2^>nul ^| findstr /i "Current"') do (
if /i "%%R"=="0x2" set "\_CS\_NAME=ControlSet002"
if /i "%%R"=="0x3" set "\_CS\_NAME=ControlSet003"
)
reg add "HKLM\\OFFLINE\_SYS!\_CS\_NAME!\\Control" /v PortableOperatingSystem /t REG\_DWORD /d 1 /f >nul 2>\&1
reg add "HKLM\\OFFLINE\_SYS!\_CS\_NAME!\\Control\\Session Manager\\Power" /v HiberbootEnabled /t REG\_DWORD /d 0 /f >nul 2>\&1
reg add "HKLM\\OFFLINE\_SYS!\_CS\_NAME!\\Control\\Power" /v HibernateEnabled /t REG\_DWORD /d 0 /f >nul 2>\&1
reg add "HKLM\\OFFLINE\_SYS!\_CS\_NAME!\\Policies\\Microsoft\\PortableOperatingSystem" /v Sleep /t REG\_DWORD /d 0 /f >nul 2>\&1
if "!WTG\_SAN\_SHIELD!"=="Y" (
reg add "HKLM\\OFFLINE\_SYS!\_CS\_NAME!\\Services\\partmgr\\Parameters" /v SanPolicy /t REG\_DWORD /d 4 /f >nul 2>\&1
)
call :UNLOAD\_HIVE\_SAFE HKLM\\OFFLINE\_SYS
echo \[OK] Applied WTG PortableOperatingSystem=1 and Power/SAN tweaks \[!\_WT\_DRV!].
call :FINISH\_CMD \_WT\_SUM !\_SUB\_RC!
goto :eof

:AUTO\_DETECT\_IMG
set "AUTO\_CNT=0"
set "AUTO\_DRVS="
set "IMG\_SRC\_NOTE="
for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z X) do (
if exist "%%D:" (
for %%P in (
"%%D:\\sources\\install.wim"
"%%D:\\sources\\install.esd"
"%%D:\\sources\\install.swm"
"%%D:\\ExtractedWIM\\install.wim"
"%%D:\\ExtractedWIM\\install.esd"
"%%D:\\ExtractedWIM\\install.swm"
) do (
if exist "%%\~P" (
set /a AUTO\_CNT+=1
if not defined AUTO\_DRVS (
set "AUTO\_DRVS=%%D:"
) else (
echo !AUTO\_DRVS! | findstr /i /c:"%%D:" >nul
if errorlevel 1 set "AUTO\_DRVS=!AUTO\_DRVS!, %%D:"
)
if not defined IMG\_PATH (
set "IMG\_PATH=%%\~P"
set "IMG\_SRC\_NOTE=Auto"
)
)
)
)
)
goto :eof

:FIND\_7Z
set "SEVENZ="
if exist "%\~dp07z.exe" set "SEVENZ=%\~dp07z.exe"
if not defined SEVENZ if exist "%\~dp0tools\\7z.exe" set "SEVENZ=%\~dp0tools\\7z.exe"
if not defined SEVENZ if exist "%ProgramFiles%\\7-Zip\\7z.exe" set "SEVENZ=%ProgramFiles%\\7-Zip\\7z.exe"
if not defined SEVENZ if exist "%ProgramFiles(x86)%\\7-Zip\\7z.exe" set "SEVENZ=%ProgramFiles(x86)%\\7-Zip\\7z.exe"
if not defined SEVENZ (
for /f "delims=" %%P in ('where 7z.exe 2^>nul') do if not defined SEVENZ set "SEVENZ=%%P"
)
goto :eof

:AUTO\_DETECT\_BCD\_STORE
if defined BCD\_STORE if not exist "!BCD\_STORE!" set "BCD\_STORE="
if not defined BCD\_STORE if "%IS\_WINPE%"=="1" if /i not "!BOOT\_DRV!"=="AUTO" (
if exist "!BOOT\_DRV!\\EFI\\Microsoft\\Boot\\BCD" (
set "BCD\_STORE=!BOOT\_DRV!\\EFI\\Microsoft\\Boot\\BCD"
) else if exist "!BOOT\_DRV!\\Boot\\BCD" (
set "BCD\_STORE=!BOOT\_DRV!\\Boot\\BCD"
)
)
goto :eof

:BUILD\_BCD\_OPT
set "BCD\_OPT="
if defined BCD\_STORE set "BCD\_OPT=/store "!BCD\_STORE!""
goto :eof

:RUN\_DP
:: When IS\_ADMIN=0, diskpart.exe cannot run; show non-elevated drive letters/labels instead
if "!IS\_ADMIN!"=="0" (
echo   \[NoAdmin] Active Drive Letters \[DiskPart requires Administrator]:
for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
if exist "%%D:" (
set "\_VL="
for /f "tokens=5\*" %%A in ('vol %%D: 2^>nul ^| findstr /i /c:"%%D"') do set "\_VL=%%B"
set "\_VTAG="
if /i "%%D:"=="%SystemDrive%" set "\_VTAG=\[Active OS]"
if "%IS\_WINPE%"=="1" if /i "%%D:"=="X:" set "\_VTAG=\[WinPE RAM]"
echo     - %%D:\\  !\_VL! !\_VTAG!
)
)
goto :eof
)
set "\_DP\_ACT=%\~1"
set "\_DP\_ARG=%\~2"
if /i "!\_DP\_ACT!"=="OVERVIEW" (
(
echo list disk
echo list volume
echo exit
) > "!DP\_SCRIPT!"
) else if /i "!\_DP\_ACT!"=="VOL" (
(
echo list volume
echo exit
) > "!DP\_SCRIPT!"
) else if /i "!\_DP\_ACT!"=="DISK" (
(
echo list disk
echo exit
) > "!DP\_SCRIPT!"
) else if /i "!\_DP\_ACT!"=="PARTS" (
(
echo select disk !\_DP\_ARG!
echo detail disk
echo list partition
echo exit
) > "!DP\_SCRIPT!"
) else if /i "!\_DP\_ACT!"=="PARTS\_ONLY" (
(
echo select disk !\_DP\_ARG!
echo list partition
echo exit
) > "!DP\_SCRIPT!"
) else if /i "!\_DP\_ACT!"=="VDETAIL" (
(
echo select volume !\_DP\_ARG!
echo detail volume
echo exit
) > "!DP\_SCRIPT!"
) else (
goto :eof
)
diskpart /s "!DP\_SCRIPT!" | findstr /V /C:"Microsoft DiskPart" /C:"(C)" /C:"DISKPART>"
del /f /q "!DP\_SCRIPT!" >nul 2>\&1
goto :eof

exit /b 0
@@TC\~APP\_TITLE=DISM Windows 安裝小幫手 v0.1@@
@@TC\~MODE\_PE=Windows PE 安裝程式@@
@@TC\~MODE\_WIN=已安裝的 Windows@@
@@TC\~CUR\_CFG=目前設定摘要：@@
@@TC\~S\_IMG=來源映像@@
@@TC\~S\_IDX=系統版本@@
@@TC\~S\_TGT=安裝目標@@
@@TC\~S\_BCD=開機載入器@@
@@TC\~S\_OPT=核心選項@@
@@TC\~S\_TWK=最佳化與 WTG@@
@@TC\~S\_DRV=插入驅動程式@@
@@TC\~NOT\_SET=尚未設定，請按 1 掃描或按 I 從 ISO 擷取@@
@@TC\~FOUND\_MULTI=共偵測到多個映像檔，按 1 切換：@@
@@TC\~M1=掃描 / 指定映像檔 (.wim / .esd / .swm)@@
@@TC\~M2=讀取映像版本清單並選擇索引 (DISM /Get-WimInfo)@@
@@TC\~M3=DiskPart 磁碟管理工具 (檢視 / 一鍵 UEFI 或 MBR / 格式化 / 掛接 EFI)@@
@@TC\~M4=設定安裝目標、開機引導與核心選項 (Compact / Verify / 唯讀模式)@@
@@TC\~M5=驅動程式工具 (從線上 / 離線系統 / ISO / WIM / ESD 匯出並插入)@@
@@TC\~M6=BCD 開機功能表管理工具 (加入新系統 / 設預設 / 改名 / 刪除)@@
@@TC\~M7=BitLocker 控制與管理 (預設停用自動加密 / 離線原則 / manage-bde)@@
@@TC\~M8=OOBE 自動安裝 XML (預設略過 Microsoft 帳戶與 Wi-Fi，手動輸入本機帳戶)@@
@@TC\~MO=系統最佳化與精簡 (關閉廣告與診斷資料 / 純 DISM 移除佈建應用程式)@@
@@TC\~MW=Windows To Go (WTG) 可攜式系統模式與 USB 磁碟機分割@@
@@TC\~MI=\[可選備援] 從 ISO 擷取映像檔 (Windows 原生掛接 / 7-Zip)@@
@@TC\~ML=切換介面語言 (英 / 繁 / 簡)@@
@@TC\~MC=複製完整步驟 9 指令@@
@@TC\~M9=開始執行 DISM 安裝 Windows@@
@@TC\~M0=結束@@
@@TC\~BACK=返回主功能表@@
@@TC\~DOCK\_HDR=底部指令區 - 最近 4 筆@@
@@TC\~DOCK\_EMPTY=(尚未執行任何指令)@@
@@TC\~DOCK\_NEXT=預覽 9@@
@@TC\~PREV\_HDR=指令預覽@@
@@TC\~COPY\_PREV=複製預覽指令@@
@@TC\~RO\_ALLOW\_PATH=本機找不到此路徑；唯讀模式下已放行供產生指令。@@
@@TC\~RO\_MANUAL\_IDX=無系統管理員權限已略過 DISM 查詢；請手動輸入版本索引 (例如 1 或 6)。@@
@@TC\~RO\_NOADMIN\_LOCK=需要系統管理員權限才能關閉唯讀模式。@@
@@TC\~RO\_BLOCKED=唯讀模式下已停用互動式寫入工具。@@
@@TC\~RO\_NO\_EXEC=唯讀模式下已停用直接執行功能。@@
@@TC\~P\_OPT=請輸入選項：@@
@@TC\~P\_PATH=請輸入或拖曳路徑：@@
@@TC\~P\_INDEX=請輸入版本索引編號 (例如 1 或 6)：@@
@@TC\~P\_DISKNUM=請輸入磁碟編號 (例如 0)：@@
@@TC\~P\_VOLNUM=請輸入磁碟區編號 (Volume)：@@
@@TC\~P\_PARTNUM=請輸入 EFI 磁碟分割編號 (通常為 1)：@@
@@TC\~P\_EFILTR=EFI 磁碟機代號 (A-Z)@@
@@TC\~P\_WINLTR=Windows 磁碟機代號 (A-Z)@@
@@TC\~P\_DRV=請輸入磁碟機代號 (例如 W)：@@
@@TC\~P\_WIN\_DRV=Windows 磁碟機代號@@
@@TC\~P\_OUT\_DIR=輸出資料夾@@
@@TC\~SCAN\_MSG=正在掃描各磁碟機的 \\sources\\install.\* 與 \\ExtractedWIM\\install.\* ...@@
@@TC\~NO\_IMG\_FOUND=未掃描到現成映像檔，若只有 .iso 請按 I。@@
@@TC\~P\_IMG\_HINT=請輸入上方編號，或拖曳完整檔案路徑 (留空取消)：@@
@@TC\~ERR\_ADMIN=\[錯誤] 請對本檔案按右鍵「以系統管理員身分執行」！@@
@@TC\~ERR\_NOTFOUND=\[錯誤] 找不到路徑：@@
@@TC\~ERR\_NOIMG=\[錯誤] 請先設定來源映像檔。@@
@@TC\~ERR\_NOIDX=\[錯誤] 請先選擇系統版本索引。@@
@@TC\~ERR\_NOTGT=\[錯誤] 請先設定安裝目標磁碟機。@@
@@TC\~ERR\_NUM=\[錯誤] 必須輸入純數字。@@
@@TC\~ERR\_LTR=\[錯誤] 無效的磁碟機代號 (必須為 A-Z)。@@
@@TC\~ERR\_GUID=\[錯誤] 無效的 GUID 格式 (必須以大括號包住，例如 {current} 或 {xxxxxxxx-...})。@@
@@TC\~ERR\_XDRV=\[錯誤] 不可使用 WinPE 記憶體磁碟機 X:。@@
@@TC\~ERR\_SYSDRV=\[安全攔截] 不可操作目前正在執行中的系統磁碟機。@@
@@TC\~ERR\_SAME\_LTR=\[錯誤] 開機磁碟機與系統磁碟機代號不可相同。@@
@@TC\~ERR\_SAME\_UEFI=\[安全攔截] UEFI / ALL / WTG 模式下開機與系統磁碟機代號不可相同 (請指定獨立 FAT32 EFI 或改為 BIOS 模式)。@@
@@TC\~ERR\_USED=\[錯誤] 該磁碟機代號已被佔用：@@
@@TC\~ERR\_NOWIN=\[錯誤] 該磁碟機找不到有效的 Windows 安裝目錄。@@
@@TC\~ERR\_DISM\_READ=\[錯誤] DISM 無法讀取此映像檔。@@
@@TC\~ERR\_WTG\_BOOT=\[安全攔截] WTG 模式必須明確指定 USB 開機磁碟機代號，不可使用 AUTO。@@
@@TC\~ERR\_RESERVE\_USR=\[錯誤] 不可使用 Windows 內建保留帳戶名稱。@@
@@TC\~WARN\_WIPE=\[警告] DiskPart clean 將徹底清除所選磁碟的所有資料！@@
@@TC\~WARN\_NOT\_OSDISK=\[確認] 請核對上方磁碟分割不是您目前執行中的系統磁碟。@@
@@TC\~DP1=檢視指定磁碟的磁碟分割 (list partition)@@
@@TC\~DP2=一鍵分割整顆磁碟：UEFI / GPT 標準配置 (清除整碟！EFI+MSR+Win)@@
@@TC\~DP3=一鍵分割整顆磁碟：Legacy BIOS / MBR 配置 (清除整碟！使用中主分割)@@
@@TC\~DP4=快速格式化單一磁碟區為 NTFS (保留同磁碟其他磁碟分割)@@
@@TC\~DP5=掛接既有隱藏 EFI 磁碟分割並指派磁碟機代號@@
@@TC\~DP6=移除指定磁碟區的磁碟機代號 (隱藏 EFI 用)@@
@@TC\~DP7=開啟原生 DiskPart 互動視窗@@
@@TC\~TB1=設定安裝目標磁碟機@@
@@TC\~TB2=設定 BCDBoot (開機磁碟機 / 韌體模式 / 保留原預設)@@
@@TC\~TB3=切換 Compact OS 壓縮安裝 (/Compact)@@
@@TC\~TB4=切換驗證映像完整性 (/Verify)@@
@@TC\~TB5=切換安裝時禁止 BitLocker 自動裝置加密@@
@@TC\~TB6=切換安裝時自動略過 OOBE 的 Microsoft 帳戶與 Wi-Fi@@
@@TC\~TB7=切換主功能表底部指令區顯示@@
@@TC\~TB8=切換唯讀 / 模擬模式 (僅產生與複製指令，不寫入磁碟)@@
@@TC\~NOTE\_26H2\_DRV=提示 (Win11 26H2+)：核心強化簽章檢查，建議優先使用 WHCP 簽署的驅動程式。@@
@@TC\~DR1=從目前執行中的 Windows 匯出驅動程式 (/Online)@@
@@TC\~DR2=從離線 Windows 磁碟機匯出驅動程式 (例如重灌前備份舊 C:)@@
@@TC\~DR3=從 ISO / WIM / ESD / SWM 映像擷取驅動程式 (含純驅動 ISO)@@
@@TC\~DR4=立即插入驅動程式到離線 Windows (/Add-Driver)@@
@@TC\~DR5=列出 Windows 磁碟機已安裝的協力廠商驅動程式 (/Get-Drivers)@@
@@TC\~DR6=設定 / 清除安裝時自動插入的驅動程式資料夾@@
@@TC\~DR7=切換允許未簽署驅動程式 (/ForceUnsigned)@@
@@TC\~BC1=直接將新安裝的 Windows 加入開機功能表 (BCDBoot)@@
@@TC\~BC2=檢視目前開機功能表項目@@
@@TC\~BC3=設定預設開機系統與功能表逾時秒數@@
@@TC\~BC4=修改開機功能表顯示名稱 (description)@@
@@TC\~BC5=刪除開機功能表項目 (/delete)@@
@@TC\~BC6=切換目標 BCD 磁碟區 (/store)@@
@@TC\~BL1=切換安裝時禁止 BitLocker 自動裝置加密@@
@@TC\~BL2=立即寫入或解除 PreventDeviceEncryption 原則 (離線/線上)@@
@@TC\~BL3=檢視所有磁碟區 BitLocker 狀態 (manage-bde -status)@@
@@TC\~BL4=解除鎖定 BitLocker 加密磁碟機 (48 位復原金鑰或密碼)@@
@@TC\~BL5=關閉並解密 BitLocker (manage-bde -off)@@
@@TC\~BL6=暫停 / 繼續 BitLocker 保護@@
@@TC\~BL7=手動開啟 BitLocker 加密 (manage-bde -on)@@
@@TC\~OB1=切換安裝時自動套用 OOBE 略過設定@@
@@TC\~OB2=切換本機帳戶模式 (PROMPT 手動輸入名稱 / USER 自動建立)@@
@@TC\~OB3=設定自動建立帳戶的使用者名稱與密碼 (USER 模式用)@@
@@TC\~OB4=設定 / 清除自訂電腦名稱 (選填)@@
@@TC\~OB5=設定 / 清除首次登入自動執行指令碼 (FirstLogonCommands)@@
@@TC\~OB6=選擇 XML 處理器架構 (AUTO / amd64 / arm64)@@
@@TC\~OB7=立即對離線 Windows 寫入 unattend.xml 與 BypassNRO@@
@@TC\~OB8=從離線 Windows 移除 unattend.xml@@
@@TC\~OPT\_DESC=仿 Dism++ 隱私最佳化與純 DISM 移除佈建應用程式 (免 PowerShell，保留 Microsoft Store 與基礎工具)。@@
@@TC\~OP1=切換安裝時自動關閉廣告推廣與診斷資料 (遙測)@@
@@TC\~OP2=切換安裝時自動移除預設清單的冗餘佈建應用程式@@
@@TC\~OP3=立即對指定 Windows 套用「關閉廣告與診斷資料」(離線/線上)@@
@@TC\~OP4=列出指定 Windows 的佈建應用程式清單 (Provisioned Appx)@@
@@TC\~OP5=立即執行安全預設清單移除冗餘應用程式 (保留 Store/小算盤/相片)@@
@@TC\~OP6=依關鍵字移除指定佈建應用程式 (例如 Xbox、Bing、Clipchamp、Teams)@@
@@TC\~WT1=切換安裝為 Windows To Go (WTG) 可攜式系統模式@@
@@TC\~WT2=切換屏蔽主機內建磁碟 (SanPolicy=4，防止誤動主機資料)@@
@@TC\~WT3=一鍵準備 WTG 外接磁碟：MBR 雙開機 (300MB FAT32 + NTFS，相容 UEFI+BIOS)@@
@@TC\~WT4=一鍵準備 WTG 外接磁碟：GPT 純 UEFI (260MB EFI + MSR + NTFS，支援 2TB+ SSD)@@
@@TC\~WT5=立即對既有離線 Windows 套用 WTG 登錄參數@@
@@TC\~DONE\_INSTALL=全部安裝作業已完成！請重新啟動電腦並移除安裝媒體。@@
@@SC\~APP\_TITLE=DISM Windows 安装助手 v0.1@@
@@SC\~MODE\_PE=Windows PE 安装程序@@
@@SC\~MODE\_WIN=已安装的 Windows@@
@@SC\~CUR\_CFG=当前设置摘要：@@
@@SC\~S\_IMG=源映像@@
@@SC\~S\_IDX=系统版本@@
@@SC\~S\_TGT=安装目标@@
@@SC\~S\_BCD=启动加载程序@@
@@SC\~S\_OPT=核心选项@@
@@SC\~S\_TWK=优化与 WTG@@
@@SC\~S\_DRV=注入驱动@@
@@SC\~NOT\_SET=尚未设置，请按 1 扫描或按 I 从 ISO 提取@@
@@SC\~FOUND\_MULTI=共检测到多个映像文件，按 1 切换：@@
@@SC\~M1=扫描 / 指定映像文件 (.wim / .esd / .swm)@@
@@SC\~M2=读取映像版本列表并选择索引 (DISM /Get-WimInfo)@@
@@SC\~M3=DiskPart 磁盘管理工具 (查看 / 一键 UEFI 或 MBR / 格式化 / 装载 EFI)@@
@@SC\~M4=设置安装目标、启动引导与核心选项 (Compact / Verify / 只读模式)@@
@@SC\~M5=驱动程序工具 (从联机 / 脱机系统 / ISO / WIM / ESD 导出并添加)@@
@@SC\~M6=BCD 启动菜单管理工具 (添加新系统 / 设默认 / 重命名 / 删除)@@
@@SC\~M7=BitLocker 控制与管理 (默认禁用自动加密 / 脱机策略 / manage-bde)@@
@@SC\~M8=OOBE 无人参与 XML (默认跳过 Microsoft 帐户与 Wi-Fi，手动输入本地帐户)@@
@@SC\~MO=系统优化与精简 (关闭广告与诊断数据 / 纯 DISM 删除预配应用)@@
@@SC\~MW=Windows To Go (WTG) 便携式系统模式与 USB 磁盘分区@@
@@SC\~MI=\[可选备选] 从 ISO 提取映像文件 (Windows 原生装载 / 7-Zip)@@
@@SC\~ML=切换界面语言 (英 / 繁 / 简)@@
@@SC\~MC=复制完整步骤 9 命令@@
@@SC\~M9=开始执行 DISM 安装 Windows@@
@@SC\~M0=退出@@
@@SC\~BACK=返回主菜单@@
@@SC\~DOCK\_HDR=底部命令区 - 最近 4 条@@
@@SC\~DOCK\_EMPTY=(尚未执行任何命令)@@
@@SC\~DOCK\_NEXT=预览 9@@
@@SC\~PREV\_HDR=命令预览@@
@@SC\~COPY\_PREV=复制预览命令@@
@@SC\~RO\_ALLOW\_PATH=本地找不到此路径；只读模式下已放行供生成命令。@@
@@SC\~RO\_MANUAL\_IDX=无管理员权限已跳过 DISM 查询；请手动输入版本索引 (例如 1 或 6)。@@
@@SC\~RO\_NOADMIN\_LOCK=需要管理员权限才能关闭只读模式。@@
@@SC\~RO\_BLOCKED=只读模式下已禁用交互式写入工具。@@
@@SC\~RO\_NO\_EXEC=只读模式下已禁用直接执行功能。@@
@@SC\~P\_OPT=请输入选项：@@
@@SC\~P\_PATH=请输入或拖放路径：@@
@@SC\~P\_INDEX=请输入版本索引号 (例如 1 或 6)：@@
@@SC\~P\_DISKNUM=请输入磁盘编号 (例如 0)：@@
@@SC\~P\_VOLNUM=请输入卷编号 (Volume)：@@
@@SC\~P\_PARTNUM=请输入 EFI 分区编号 (通常为 1)：@@
@@SC\~P\_EFILTR=EFI 驱动器号 (A-Z)@@
@@SC\~P\_WINLTR=Windows 驱动器号 (A-Z)@@
@@SC\~P\_DRV=请输入驱动器号 (例如 W)：@@
@@SC\~P\_WIN\_DRV=Windows 驱动器号@@
@@SC\~P\_OUT\_DIR=输出文件夹@@
@@SC\~SCAN\_MSG=正在扫描各驱动器的 \\sources\\install.\* 与 \\ExtractedWIM\\install.\* ...@@
@@SC\~NO\_IMG\_FOUND=未扫描到现成映像文件，若只有 .iso 请按 I。@@
@@SC\~P\_IMG\_HINT=请输入上方编号，或拖放完整文件路径 (留空取消)：@@
@@SC\~ERR\_ADMIN=\[错误] 请对此文件右键“以管理员身份运行”！@@
@@SC\~ERR\_NOTFOUND=\[错误] 找不到路径：@@
@@SC\~ERR\_NOIMG=\[错误] 请先设置源映像文件。@@
@@SC\~ERR\_NOIDX=\[错误] 请先选择系统版本索引。@@
@@SC\~ERR\_NOTGT=\[错误] 请先设置安装目标驱动器。@@
@@SC\~ERR\_NUM=\[错误] 必须输入纯数字。@@
@@SC\~ERR\_LTR=\[错误] 无效的驱动器号 (必须为 A-Z)。@@
@@SC\~ERR\_GUID=\[错误] 无效的 GUID 格式 (必须用花括号括起，例如 {current} 或 {xxxxxxxx-...})。@@
@@SC\~ERR\_XDRV=\[错误] 不可使用 WinPE 内存驱动器 X:。@@
@@SC\~ERR\_SYSDRV=\[安全拦截] 不可操作当前正在运行的系统驱动器。@@
@@SC\~ERR\_SAME\_LTR=\[错误] 启动驱动器号与系统驱动器号不可相同。@@
@@SC\~ERR\_SAME\_UEFI=\[安全拦截] UEFI / ALL / WTG 模式下启动与系统驱动器号不可相同 (请指定独立 FAT32 EFI 或改为 BIOS 模式)。@@
@@SC\~ERR\_USED=\[错误] 该驱动器号已被占用：@@
@@SC\~ERR\_NOWIN=\[错误] 该驱动器找不到有效的 Windows 安装目录。@@
@@SC\~ERR\_DISM\_READ=\[错误] DISM 无法读取此映像文件。@@
@@SC\~ERR\_WTG\_BOOT=\[安全拦截] WTG 模式必须明确指定 USB 启动驱动器号，不可使用 AUTO。@@
@@SC\~ERR\_RESERVE\_USR=\[错误] 不可使用 Windows 内置保留帐户名称。@@
@@SC\~WARN\_WIPE=\[警告] DiskPart clean 将彻底清除所选磁盘的所有数据！@@
@@SC\~WARN\_NOT\_OSDISK=\[确认] 请核对上方分区不是您当前运行的系统磁盘。@@
@@SC\~DP1=查看指定磁盘的分区 (list partition)@@
@@SC\~DP2=一键分区整块磁盘：UEFI / GPT 标准配置 (清除整盘！EFI+MSR+Win)@@
@@SC\~DP3=一键分区整块磁盘：Legacy BIOS / MBR 配置 (清除整盘！活动主分区)@@
@@SC\~DP4=快速格式化单个卷为 NTFS (保留同磁盘其他分区)@@
@@SC\~DP5=装载现有隐藏 EFI 分区并分配驱动器号@@
@@SC\~DP6=删除指定卷的驱动器号 (隐藏 EFI 用)@@
@@SC\~DP7=打开原生 DiskPart 交互窗口@@
@@SC\~TB1=设置安装目标驱动器@@
@@SC\~TB2=设置 BCDBoot (启动驱动器 / 固件模式 / 保留原默认)@@
@@SC\~TB3=切换 Compact OS 压缩安装 (/Compact)@@
@@SC\~TB4=切换验证映像完整性 (/Verify)@@
@@SC\~TB5=切换安装时禁用 BitLocker 自动设备加密@@
@@SC\~TB6=切换安装时自动跳过 OOBE 的 Microsoft 帐户与 Wi-Fi@@
@@SC\~TB7=切换主菜单底部命令区显示@@
@@SC\~TB8=切换只读 / 模拟模式 (仅生成与复制命令，不写入磁盘)@@
@@SC\~NOTE\_26H2\_DRV=提示 (Win11 26H2+)：内核强化签名校验，建议优先使用 WHCP 签名的驱动程序。@@
@@SC\~DR1=从当前运行的 Windows 导出驱动程序 (/Online)@@
@@SC\~DR2=从脱机 Windows 驱动器导出驱动程序 (例如重装前备份旧 C:)@@
@@SC\~DR3=从 ISO / WIM / ESD / SWM 映像提取驱动程序 (含纯驱动 ISO)@@
@@SC\~DR4=立即向脱机 Windows 添加驱动程序 (/Add-Driver)@@
@@SC\~DR5=列出 Windows 驱动器已安装的第三方驱动程序 (/Get-Drivers)@@
@@SC\~DR6=设置 / 清除安装时自动添加的驱动程序文件夹@@
@@SC\~DR7=切换允许未签名驱动程序 (/ForceUnsigned)@@
@@SC\~BC1=直接将新安装的 Windows 添加到启动菜单 (BCDBoot)@@
@@SC\~BC2=查看当前启动菜单项@@
@@SC\~BC3=设置默认启动系统与菜单超时秒数@@
@@SC\~BC4=修改启动菜单显示名称 (description)@@
@@SC\~BC5=删除启动菜单项 (/delete)@@
@@SC\~BC6=切换目标 BCD 驱动器 (/store)@@
@@SC\~BL1=切换安装时禁用 BitLocker 自动设备加密@@
@@SC\~BL2=立即写入或解除 PreventDeviceEncryption 策略 (脱机/联机)@@
@@SC\~BL3=查看所有卷的 BitLocker 状态 (manage-bde -status)@@
@@SC\~BL4=解锁 BitLocker 加密驱动器 (48 位恢复密钥或密码)@@
@@SC\~BL5=关闭并解密 BitLocker (manage-bde -off)@@
@@SC\~BL6=挂起 / 恢复 BitLocker 保护@@
@@SC\~BL7=手动开启 BitLocker 加密 (manage-bde -on)@@
@@SC\~OB1=切换安装时自动应用 OOBE 跳过设置@@
@@SC\~OB2=切换本地帐户模式 (PROMPT 手动输入名称 / USER 自动创建)@@
@@SC\~OB3=设置自动创建帐户的用户名与密码 (USER 模式用)@@
@@SC\~OB4=设置 / 清除自定义计算机名 (选填)@@
@@SC\~OB5=设置 / 清除首次登录自动执行脚本 (FirstLogonCommands)@@
@@SC\~OB6=选择 XML 处理器体系结构 (AUTO / amd64 / arm64)@@
@@SC\~OB7=立即向脱机 Windows 写入 unattend.xml 与 BypassNRO@@
@@SC\~OB8=从脱机 Windows 删除 unattend.xml@@
@@SC\~OPT\_DESC=仿 Dism++ 隐私优化与纯 DISM 删除预配应用 (免 PowerShell，保留 Microsoft Store 与基础工具)。@@
@@SC\~OP1=切换安装时自动关闭广告推广与诊断数据 (遥测)@@
@@SC\~OP2=切换安装时自动删除默认列表的冗余预配应用@@
@@SC\~OP3=立即对指定 Windows 应用“关闭广告与诊断数据”(脱机/联机)@@
@@SC\~OP4=列出指定 Windows 的预配应用列表 (Provisioned Appx)@@
@@SC\~OP5=立即执行安全默认列表删除冗余应用 (保留 Store/计算器/照片)@@
@@SC\~OP6=按关键词删除指定预配应用 (例如 Xbox、Bing、Clipchamp、Teams)@@
@@SC\~WT1=切换安装为 Windows To Go (WTG) 便携式系统模式@@
@@SC\~WT2=切换屏蔽主机内置磁盘 (SanPolicy=4，防止误动主机数据)@@
@@SC\~WT3=一键准备 WTG 外接磁盘：MBR 双启动 (300MB FAT32 + NTFS，兼容 UEFI+BIOS)@@
@@SC\~WT4=一键准备 WTG 外接磁盘：GPT 纯 UEFI (260MB EFI + MSR + NTFS，支持 2TB+ SSD)@@
@@SC\~WT5=立即对现有脱机 Windows 应用 WTG 注册表参数@@
@@SC\~DONE\_INSTALL=全部安装作业已完成！请重启计算机并移除安装介质。@@

