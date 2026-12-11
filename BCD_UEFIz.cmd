@echo off
setlocal
set "S=%~f0"
set "W=\WindowsPowerShell\v1.0\powershell.exe"
set "P=%WINDIR%\System32%W%"
if exist "%WINDIR%\Sysnative%W%" set "P=%WINDIR%\Sysnative%W%"
start "" "%P%" -NoP -EP Bypass -W Hidden -STA -C "$b=[IO.File]::ReadAllBytes($env:S);$t=try{[Text.UTF8Encoding]::new($false,$true).GetString($b)}catch{[Text.Encoding]::Default.GetString($b)};$p=($t -split '#===PS_CODE_BEGIN===\r?\n',2)[1] -split '#===I18N_BEGIN===\r?\n',2;$global:I18nRaw=$p[1];&([scriptblock]::Create($p[0]))"
exit /b
#===PS_CODE_BEGIN===
# [0.12rc #8] 僅在 SCRIPT_PATH 未設定時才採用繼承的 $env:S，避免提權後被繼承環境變數覆寫已驗證路徑；用後即清除
if ([string]::IsNullOrWhiteSpace($env:SCRIPT_PATH) -and (-not [string]::IsNullOrWhiteSpace($env:S))) { $env:SCRIPT_PATH = $env:S }
try { Remove-Item Env:S -ErrorAction SilentlyContinue } catch {}
$ErrorActionPreference = 'Stop'

$script:AppVersion = '0.12rc'
$script:RepoUrl    = 'www.github.com/ck-from-hk/sys'
$script:IsWinPE    = $false
try {
    if (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT') {
        $script:IsWinPE = $true
    }
} catch {}

# [H2] 受限語言模式必須在最前面檢查（FullLanguage 之外不可呼叫 .NET 方法與 New-Object）
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    $msg = "System policy restricts PowerShell language mode (current: $($ExecutionContext.SessionState.LanguageMode)), preventing the GUI from loading.`r`nPlease open Command Prompt (CMD) as Administrator and use bcdedit directly.`r`n`r`n系統原則限制了 PowerShell 執行模式（目前為：$($ExecutionContext.SessionState.LanguageMode)），無法載入圖形介面。請改以系統管理員身分開啟命令提示字元 (CMD) 直接使用 bcdedit 指令。"
    $logFile = Join-Path $env:TEMP 'BCD_GUI_error.log'
    try {
        Add-Content -Path $logFile -Value ("$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`r`n$msg`r`n================")
        Start-Process -FilePath 'notepad.exe' -ArgumentList $logFile
    } catch {}
    exit 1
}

# ===== 早期語系偵測與 I18N 載入（保留刻意前後空白 + 完整性與佔位符自檢） =====
$script:LangRegPath = 'HKCU:\Software\BCD_UEFI_Editor'
$script:Lang = 'en'
$script:I18n = @{ en = @{}; tc = @{}; sc = @{} }
$script:I18nWarnings = New-Object System.Collections.ArrayList

function Initialize-I18n {
    if (-not [string]::IsNullOrWhiteSpace($global:I18nRaw)) {
        $seenKeys = @{}
        $lineNo = 0
        foreach ($rawLine in ($global:I18nRaw -split "`r?`n")) {
            $lineNo++
            $ln = $rawLine.TrimEnd("`r")
            if ([string]::IsNullOrWhiteSpace($ln) -or $ln.TrimStart().StartsWith('#')) { continue }
            $parts = $ln -split '\|', 4
            if ($parts.Count -lt 2) {
                [void]$script:I18nWarnings.Add("Line ${lineNo}: malformed I18N entry (< 2 fields).")
                continue
            }
            $k = $parts[0].Trim()
            if ([string]::IsNullOrWhiteSpace($k)) { continue }
            if ($seenKeys.ContainsKey($k)) {
                [void]$script:I18nWarnings.Add("Line ${lineNo}: duplicate I18N key '$k'.")
            }
            $seenKeys[$k] = $true
            if ($parts.Count -lt 4) {
                [void]$script:I18nWarnings.Add("Key '$k': expected 4 pipe-delimited columns, got $($parts.Count).")
            }
            $vEn = $parts[1] -replace '\\n', "`r`n"
            $vTc = if ($parts.Count -ge 3 -and $parts[2] -ne '') { $parts[2] -replace '\\n', "`r`n" } else { $vEn }
            $vSc = if ($parts.Count -ge 4 -and $parts[3] -ne '') { $parts[3] -replace '\\n', "`r`n" } else { $vEn }

            $ph0 = ([regex]::Matches($vEn, '\{(\d+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique) -join ','
            $ph1 = ([regex]::Matches($vTc, '\{(\d+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique) -join ','
            $ph2 = ([regex]::Matches($vSc, '\{(\d+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique) -join ','
            if ($ph0 -ne $ph1 -or $ph0 -ne $ph2) {
                [void]$script:I18nWarnings.Add("Key '$k': placeholder mismatch (EN=[$ph0] TC=[$ph1] SC=[$ph2]).")
            }

            $script:I18n['en'][$k] = $vEn
            $script:I18n['tc'][$k] = $vTc
            $script:I18n['sc'][$k] = $vSc
        }
    }

    $saved = ''
    try {
        if (Test-Path -LiteralPath $script:LangRegPath) {
            $saved = [string](Get-ItemProperty -Path $script:LangRegPath -Name 'Lang' -ErrorAction SilentlyContinue).Lang
        }
    } catch {}
    if ($saved -in @('en', 'tc', 'sc')) {
        $script:Lang = $saved
        return
    }

    $uiName = ''
    try { $uiName = [System.Globalization.CultureInfo]::CurrentUICulture.Name } catch {}
    if ($uiName -match '(?i)^zh-(TW|HK|MO|Hant)') {
        $script:Lang = 'tc'
    } elseif ($uiName -match '(?i)^zh-(CN|SG|Hans)') {
        $script:Lang = 'sc'
    } else {
        $script:Lang = 'en'
    }
}

function T {
    param([string]$Key, [object[]]$FmtArgs = $null)
    $val = $null
    if ($script:I18n.ContainsKey($script:Lang) -and $script:I18n[$script:Lang].ContainsKey($Key)) {
        $val = $script:I18n[$script:Lang][$Key]
    } elseif ($script:I18n['en'].ContainsKey($Key)) {
        $val = $script:I18n['en'][$Key]
    } else {
        $val = "[$Key]"
    }
    if ($null -ne $FmtArgs -and $FmtArgs.Count -gt 0) {
        $ms = [regex]::Matches($val, '\{(\d+)\}')
        if ($ms.Count -gt 0) {
            $sb = New-Object System.Text.StringBuilder
            $pos = 0
            foreach ($m in $ms) {
                if ($m.Index -gt $pos) { [void]$sb.Append($val.Substring($pos, $m.Index - $pos)) }
                $idx = [int]$m.Groups[1].Value
                if ($idx -ge 0 -and $idx -lt $FmtArgs.Count) {
                    if ($null -ne $FmtArgs[$idx]) { [void]$sb.Append([string]$FmtArgs[$idx]) }
                } else {
                    [void]$sb.Append($m.Value)
                }
                $pos = $m.Index + $m.Length
            }
            if ($pos -lt $val.Length) { [void]$sb.Append($val.Substring($pos)) }
            return $sb.ToString()
        }
    }
    return $val
}

function Save-LangPref {
    param([string]$LangCode)
    try {
        if (-not (Test-Path -LiteralPath $script:LangRegPath)) {
            New-Item -Path $script:LangRegPath -Force | Out-Null
        }
        Set-ItemProperty -Path $script:LangRegPath -Name 'Lang' -Value $LangCode -Force
    } catch {}
}

function Get-UiFontName {
    switch ($script:Lang) {
        'tc' { return 'Microsoft JhengHei UI' }
        'sc' { return 'Microsoft YaHei UI' }
        default { return 'Segoe UI' }
    }
}

function Get-FileSha256Hex {
    param([string]$FilePath)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.IO.File]::ReadAllBytes($FilePath)
        $hash  = $sha.ComputeHash($bytes)
        return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

Initialize-I18n

try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
} catch {
    $peMsg = "Windows Forms (.NET Desktop) is unavailable in this environment (e.g. minimal WinPE).`r`nPlease use BCD_UEFIz_PE.cmd instead.`r`n`r`n此環境（如精簡版 WinPE）缺少 Windows Forms 元件，請改用純命令列版 BCD_UEFIz_PE.cmd。"
    try { [Console]::Error.WriteLine($peMsg) } catch {}
    exit 94
}
[System.Windows.Forms.Application]::EnableVisualStyles()

if ($script:I18n['en'].Count -eq 0) {
    $mk = '#===I18N' + '_BEGIN==='
    [void][System.Windows.Forms.MessageBox]::Show(
        "Missing language table ($mk).`r`nPlease append the $mk dictionary block to the end of this .cmd file and run again.`r`n`r`n找不到三語資料表 ($mk)，請將完整三語資料表接貼於本檔案最尾端後重新執行。",
        'I18N Data Missing',
        'OK',
        'Error'
    )
    exit 1
}

try {
    [System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)
    [System.Windows.Forms.Application]::add_ThreadException({
        param($s, $e)
        try {
            Add-Log ("[UI Error] " + $e.Exception.Message)
            [void][System.Windows.Forms.MessageBox]::Show((T 'Boot_UiErrMsg' @($e.Exception.ToString())), (T 'Boot_UiErrTitle'), 'OK', 'Error')
        } catch {}
    })
} catch {}

if ([Environment]::OSVersion.Version.Major -lt 10) {
    [void][System.Windows.Forms.MessageBox]::Show((T 'Boot_OsWarnMsg'), (T 'Boot_OsWarnTitle'), 'OK', 'Warning')
}

# [SEC-01 + M6 + M10 + #10] 自動請求系統管理員權限（Base64 傳遞路徑防 placeholder 衝突 + SHA-256 防竄改 + 網路暫存檔清理）
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $targetPath = ''
    $isTempCopy = $false
    try {
        if ([string]::IsNullOrWhiteSpace($env:SCRIPT_PATH) -or -not [System.IO.File]::Exists($env:SCRIPT_PATH)) {
            throw (T 'Boot_NoPath' @($env:SCRIPT_PATH))
        }
        $targetPath = [System.IO.Path]::GetFullPath($env:SCRIPT_PATH)
        $isNet = $targetPath.StartsWith('\\')
        if (-not $isNet -and $targetPath.Length -ge 2 -and $targetPath[1] -eq ':') {
            try {
                $di = New-Object System.IO.DriveInfo($targetPath.Substring(0, 1))
                if ($di.DriveType -eq [System.IO.DriveType]::Network) { $isNet = $true }
            } catch {}
        }
        if ($isNet) {
            $tmpBat = Join-Path $env:TEMP ("BCD_GUI_" + [Guid]::NewGuid().ToString('N') + ".cmd")
            Copy-Item -LiteralPath $targetPath -Destination $tmpBat -Force
            $targetPath = $tmpBat
            $isTempCopy = $true
        }

        $expectedHash = Get-FileSha256Hex -FilePath $targetPath
        $pathB64      = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($targetPath))
        $hashB64      = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($expectedHash))
        $cleanB64     = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($(if ($isTempCopy) { '1' } else { '0' })))

        $psExe = Join-Path $PSHOME 'powershell.exe'
        if (-not [System.IO.File]::Exists($psExe)) {
            $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        }
        $bootCode = @"
try { Remove-Item Env:S -ErrorAction SilentlyContinue } catch {}
`$env:SCRIPT_PATH = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$pathB64'))
`$expectedHash = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$hashB64'))
`$cleanupTemp = ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$cleanB64')) -eq '1')
try {
    `$m1 = '#===PS_CODE' + '_BEGIN==='
    `$m2 = '#===I18N' + '_BEGIN==='
    `$b = [IO.File]::ReadAllBytes(`$env:SCRIPT_PATH)
    `$sha = [Security.Cryptography.SHA256]::Create()
    try {
        `$actualHash = ([BitConverter]::ToString(`$sha.ComputeHash(`$b)) -replace '-', '').ToLowerInvariant()
    } finally {
        `$sha.Dispose()
    }
    if (`$actualHash -ne `$expectedHash) {
        throw "Script integrity verification failed (SHA-256 mismatch). Possible tampering detected during elevation.`r`n腳本完整性驗證失敗（SHA-256 不符），提權過程中檔案可能遭到修改。"
    }
    if (`$cleanupTemp) {
        try { Remove-Item -LiteralPath `$env:SCRIPT_PATH -Force -ErrorAction SilentlyContinue } catch {}
    }
    if (`$b.Length -ge 3 -and `$b[0] -eq 239 -and `$b[1] -eq 187 -and `$b[2] -eq 191) {
        `$t = [Text.Encoding]::UTF8.GetString(`$b, 3, `$b.Length - 3)
    } elseif (`$b.Length -ge 2 -and `$b[0] -eq 255 -and `$b[1] -eq 254) {
        `$t = [Text.Encoding]::Unicode.GetString(`$b, 2, `$b.Length - 2)
    } else {
        try { `$t = (New-Object Text.UTF8Encoding(`$false, `$true)).GetString(`$b) } catch { `$t = [Text.Encoding]::Default.GetString(`$b) }
    }
    `$c = `$t -split ('(?m)^' + [regex]::Escape(`$m1) + '\r?$'), 2
    if (`$c.Count -lt 2) { throw 'PowerShell code marker not found' }
    `$p = `$c[1] -split ('(?m)^' + [regex]::Escape(`$m2) + '\r?$'), 2
    `$global:I18nRaw = if (`$p.Count -ge 2) { `$p[1] } else { '' }
    & ([scriptblock]::Create(`$p[0]))
} catch {
    if (`$cleanupTemp -and `$env:SCRIPT_PATH) {
        try { Remove-Item -LiteralPath `$env:SCRIPT_PATH -Force -ErrorAction SilentlyContinue } catch {}
    }
    `$err = `$_.Exception.ToString()
    `$hint = 'If your PC enforces AppLocker/WDAC (ConstrainedLanguage), please run bcdedit directly in an elevated CMD.' + "`r`n" + '若系統受原則限制（ConstrainedLanguage），請改用系統管理員 CMD 執行 bcdedit。'
    `$fullMsg = `$hint + "`r`n`r`n" + `$err
    try { [IO.File]::AppendAllText((Join-Path `$env:TEMP 'BCD_GUI_error.log'), ([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss') + "`r`n" + `$fullMsg + "`r`n================`r`n")) } catch {}
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show(`$fullMsg, 'BCD_GUI Startup Failed', 'OK', 'Error')
}
"@
        $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($bootCode))
        Start-Process -FilePath $psExe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-STA', '-EncodedCommand', $enc) -Verb RunAs -WindowStyle Hidden
    } catch {
        if ($isTempCopy -and $targetPath -and [System.IO.File]::Exists($targetPath)) {
            try { Remove-Item -LiteralPath $targetPath -Force -ErrorAction SilentlyContinue } catch {}
        }
        [void][System.Windows.Forms.MessageBox]::Show((T 'Boot_AdminMsg' @($_.Exception.Message)), (T 'Boot_AdminTitle'), 'OK', 'Warning')
    }
    exit
}

# [SEC-02 + SEC-08 + L3 + #3 + #11] 管理員專用資料夾初始化（Owner 驗證 + ACL 鎖定 + ReparsePoint 防劫持 + WinPE 持久目錄）與獨占鎖
$script:BackupIsRamDisk = $false

function Resolve-AdminDataRoot {
    if ($script:IsWinPE) {
        $candidates = New-Object System.Collections.ArrayList
        if (-not [string]::IsNullOrWhiteSpace($env:SCRIPT_PATH)) {
            $scrRoot = [System.IO.Path]::GetPathRoot($env:SCRIPT_PATH)
            if (-not [string]::IsNullOrWhiteSpace($scrRoot) -and -not $scrRoot.StartsWith('X:', [StringComparison]::OrdinalIgnoreCase)) {
                [void]$candidates.Add($scrRoot)
            }
        }
        foreach ($drv in [System.IO.DriveInfo]::GetDrives()) {
            try {
                if ($drv.IsReady -and -not $drv.Name.StartsWith('X:', [StringComparison]::OrdinalIgnoreCase) -and
                    ($drv.DriveType -in @([System.IO.DriveType]::Fixed, [System.IO.DriveType]::Removable))) {
                    if (-not ($candidates -contains $drv.Name)) { [void]$candidates.Add($drv.Name) }
                }
            } catch {}
        }
        foreach ($root in $candidates) {
            $cand = Join-Path $root 'BCD_UEFI_Editor'
            try {
                if (-not [System.IO.Directory]::Exists($cand)) { [void][System.IO.Directory]::CreateDirectory($cand) }
                $probe = Join-Path $cand (".probe_" + [Guid]::NewGuid().ToString('N'))
                [System.IO.File]::WriteAllText($probe, 'ok')
                [System.IO.File]::Delete($probe)
                return $cand
            } catch {}
        }
        $script:BackupIsRamDisk = $true
    }
    return (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'BCD_UEFI_Editor')
}

$script:AdminDataRoot = Resolve-AdminDataRoot
$script:AutoBackupDir = Join-Path $script:AdminDataRoot 'AutoBackup'
$script:StagingDir    = Join-Path $script:AdminDataRoot 'Staging'
$script:LockFilePath  = Join-Path $script:AdminDataRoot '.instance.lock'
$script:LockStream    = $null
$script:AppMutex      = $null
$script:AppMutexOwned = $false

function Test-NoReparsePoint {
    param([string]$TargetPath)
    if ([string]::IsNullOrWhiteSpace($TargetPath)) { return $false }
    try {
        if (-not (Test-Path -LiteralPath $TargetPath)) { return $true }
        $item = Get-Item -LiteralPath $TargetPath -Force -ErrorAction Stop
        return (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0)
    } catch {
        return $false
    }
}

# [0.12rc N8] 覆寫既有檔案前清除 ReadOnly 屬性（呼叫端須先做 ReparsePoint 檢查）
function Remove-ReadOnlyAttribute {
    param([string]$TargetPath)
    try {
        if ([System.IO.File]::Exists($TargetPath)) {
            $attrs = [System.IO.File]::GetAttributes($TargetPath)
            if (($attrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                [System.IO.File]::SetAttributes($TargetPath, ($attrs -band (-bnot [System.IO.FileAttributes]::ReadOnly)))
            }
        }
    } catch {}
}

function Initialize-SecureAdminDir {
    param([string]$DirPath, [switch]$AllowUsersRead)
    if (-not (Test-NoReparsePoint $DirPath)) {
        throw "Security alert: ReparsePoint (symlink/junction) detected at '$DirPath'."
    }
    if (-not [System.IO.Directory]::Exists($DirPath)) {
        [void][System.IO.Directory]::CreateDirectory($DirPath)
    }
    if (-not (Test-NoReparsePoint $DirPath)) {
        throw "Security alert: ReparsePoint (symlink/junction) detected after creating '$DirPath'."
    }
    $rootPath = [System.IO.Path]::GetPathRoot($DirPath)
    $driveFmt = ''
    try { $driveFmt = (New-Object System.IO.DriveInfo($rootPath)).DriveFormat } catch {}
    if ($driveFmt -ieq 'NTFS') {
        $acl = Get-Acl -LiteralPath $DirPath -ErrorAction Stop
        $sidAdmins = New-Object System.Security.Principal.SecurityIdentifier([System.Security.Principal.WellKnownSidType]::BuiltinAdministratorsSid, $null)
        $sidSystem = New-Object System.Security.Principal.SecurityIdentifier([System.Security.Principal.WellKnownSidType]::LocalSystemSid, $null)
        $ownerSid  = $acl.GetOwner([System.Security.Principal.SecurityIdentifier])
        if ($ownerSid -ne $sidAdmins -and $ownerSid -ne $sidSystem) {
            throw "Security alert: Untrusted owner ($($ownerSid.Value)) on directory '$DirPath'."
        }
        $acl.SetAccessRuleProtection($true, $false)
        foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
        $inhFlags  = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
        $propFlags = [System.Security.AccessControl.PropagationFlags]::None
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($sidAdmins, 'FullControl', $inhFlags, $propFlags, 'Allow')))
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($sidSystem, 'FullControl', $inhFlags, $propFlags, 'Allow')))
        if ($AllowUsersRead) {
            # 維持 #11：AutoBackup 保留 BuiltinUsersSid ReadAndExecute
            $sidUsers = New-Object System.Security.Principal.SecurityIdentifier([System.Security.Principal.WellKnownSidType]::BuiltinUsersSid, $null)
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($sidUsers, 'ReadAndExecute', $inhFlags, $propFlags, 'Allow')))
        }
        Set-Acl -LiteralPath $DirPath -AclObject $acl -ErrorAction Stop
    }
}

try {
    Initialize-SecureAdminDir -DirPath $script:AdminDataRoot
    Initialize-SecureAdminDir -DirPath $script:AutoBackupDir -AllowUsersRead
    Initialize-SecureAdminDir -DirPath $script:StagingDir
    if (-not (Test-NoReparsePoint $script:LockFilePath)) {
        throw "Security alert: ReparsePoint detected at '$($script:LockFilePath)'."
    }
    $lockAcquired = $false
    try {
        $script:LockStream = [System.IO.File]::Open($script:LockFilePath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
        $lockAcquired = $true
    } catch [System.IO.IOException] {
        if ($null -ne $script:LockStream) { try { $script:LockStream.Dispose() } catch {}; $script:LockStream = $null }
        [void][System.Windows.Forms.MessageBox]::Show((T 'Boot_MutexMsg'), (T 'Boot_MutexTitle'), 'OK', 'Warning')
        exit
    }
    try {
        $mutexCreated = $false
        $mtxSec = New-Object System.Security.AccessControl.MutexSecurity
        $sidAdmins = New-Object System.Security.Principal.SecurityIdentifier([System.Security.Principal.WellKnownSidType]::BuiltinAdministratorsSid, $null)
        $sidSystem = New-Object System.Security.Principal.SecurityIdentifier([System.Security.Principal.WellKnownSidType]::LocalSystemSid, $null)
        $mtxSec.AddAccessRule((New-Object System.Security.AccessControl.MutexAccessRule($sidAdmins, 'FullControl', 'Allow')))
        $mtxSec.AddAccessRule((New-Object System.Security.AccessControl.MutexAccessRule($sidSystem, 'FullControl', 'Allow')))
        $script:AppMutex = New-Object System.Threading.Mutex($true, 'Global\BCD_GUI_SingleInstance_Admin', [ref]$mutexCreated, $mtxSec)
        if (-not $mutexCreated) {
            # [0.12rc N8] 未取得擁有權：釋放 Mutex 物件與檔案鎖後才離開，且絕不 ReleaseMutex
            try { $script:AppMutex.Dispose() } catch {}
            $script:AppMutex = $null
            if ($null -ne $script:LockStream) { try { $script:LockStream.Close(); $script:LockStream.Dispose() } catch {}; $script:LockStream = $null }
            [void][System.Windows.Forms.MessageBox]::Show((T 'Boot_MutexMsg'), (T 'Boot_MutexTitle'), 'OK', 'Warning')
            exit
        }
        $script:AppMutexOwned = $true
    } catch {
        if (-not $script:AppMutexOwned -and $null -ne $script:AppMutex) {
            try { $script:AppMutex.Dispose() } catch {}
            $script:AppMutex = $null
        }
        if (-not $lockAcquired) { throw }
    }
} catch {
    if ($script:AppMutexOwned -and $null -ne $script:AppMutex) { try { $script:AppMutex.ReleaseMutex() } catch {} }
    if ($null -ne $script:AppMutex) { try { $script:AppMutex.Dispose() } catch {}; $script:AppMutex = $null; $script:AppMutexOwned = $false }
    if ($null -ne $script:LockStream) { try { $script:LockStream.Close(); $script:LockStream.Dispose() } catch {}; $script:LockStream = $null }
    [void][System.Windows.Forms.MessageBox]::Show((T 'Boot_FatalMsg' @($_.Exception.Message)), (T 'Boot_FatalTitle'), 'OK', 'Error')
    exit 1
}

try {

# ===== 編碼與 UTF-8 控制台初始化 =====
$script:RealOemCp = 0
try {
    $regCp = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage' -Name 'OEMCP' -ErrorAction Stop).OEMCP
    [void][int]::TryParse([string]$regCp, [ref]$script:RealOemCp)
} catch {}
if ($script:RealOemCp -le 0) { try { $script:RealOemCp = [Console]::OutputEncoding.CodePage } catch {} }
if ($script:RealOemCp -le 0) { try { $script:RealOemCp = [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage } catch {} }
$script:OemEncoding = $null
try { if ($script:RealOemCp -gt 0) { $script:OemEncoding = [System.Text.Encoding]::GetEncoding($script:RealOemCp) } } catch {}
if ($null -eq $script:OemEncoding) { $script:OemEncoding = [System.Text.Encoding]::Default }
$script:Utf8Strict = New-Object System.Text.UTF8Encoding($false, $true)

$script:UseUtf8Console = $false
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    if ([Console]::OutputEncoding.CodePage -eq 65001) { $script:UseUtf8Console = $true }
} catch {}

# ===== Win32 裝置與檔案身分輔助（#2 活體 BCD 偵測 + #21 磁碟區正規化） =====
$script:NativeApiReady = $false
try {
    $nativeCode = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class BcdWin32Helper {
    [StructLayout(LayoutKind.Sequential)]
    public struct BY_HANDLE_FILE_INFORMATION {
        public uint FileAttributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME CreationTime;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastAccessTime;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastWriteTime;
        public uint VolumeSerialNumber;
        public uint FileSizeHigh;
        public uint FileSizeLow;
        public uint NumberOfLinks;
        public uint FileIndexHigh;
        public uint FileIndexLow;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern uint QueryDosDevice(string lpDeviceName, StringBuilder lpTargetPath, uint ucchMax);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern SafeFileHandle CreateFile(
        string lpFileName, uint dwDesiredAccess, uint dwShareMode,
        IntPtr lpSecurityAttributes, uint dwCreationDisposition,
        uint dwFlagsAndAttributes, IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GetFileInformationByHandle(SafeFileHandle hFile, out BY_HANDLE_FILE_INFORMATION lpFileInformation);

    public static string GetDosDeviceTarget(string deviceName) {
        StringBuilder sb = new StringBuilder(1024);
        uint res = QueryDosDevice(deviceName, sb, (uint)sb.Capacity);
        if (res == 0) return null;
        return sb.ToString();
    }

    public static string GetFileIdentityKey(string path) {
        using (SafeFileHandle h = CreateFile(path, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
            if (h == null || h.IsInvalid) return null;
            BY_HANDLE_FILE_INFORMATION info;
            if (!GetFileInformationByHandle(h, out info)) return null;
            return string.Format("{0:X8}:{1:X8}{2:X8}", info.VolumeSerialNumber, info.FileIndexHigh, info.FileIndexLow);
        }
    }
}
'@
    Add-Type -TypeDefinition $nativeCode -Language CSharp -ErrorAction Stop
    $script:NativeApiReady = $true
} catch {
    $script:NativeApiReady = $false
}

# ===== 全域狀態 =====
$script:Entries         = @{}
$script:EntryList       = New-Object System.Collections.ArrayList
$script:MenuOrder       = New-Object System.Collections.ArrayList
$script:FwOrder         = New-Object System.Collections.ArrayList
$script:SavedMenuOrder  = @()
$script:SavedFwOrder    = @()
$script:DriveDiskMap    = @{}
$script:DiagCache       = @{}
$script:WinReRefIds     = @{}
$script:HibernateRefIds = @{}
$script:BootMgrId       = '{9dea862c-5cdd-4e70-acc1-f32b344d4795}'
$script:FwBootMgrId     = '{a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba}'
$script:RamdiskOptId    = '{ae5534e0-a924-466c-b836-758539a3ee3a}'
$script:BootMgrDevice   = ''
$script:BootMgrLocale   = ''
$script:CurrentId       = ''
$script:DefaultId       = ''
$script:BootSeqId       = ''
$script:FwBootSeqId     = ''
$script:Timeout         = 30
$script:TimeoutInfinite = $false
$script:DispBootMenu    = $false
$script:HasUefi         = $false
$script:OrderDirty      = $false
$script:FwOrderDirty    = $false
$script:GlobalDirty     = $false
$script:OsAdvDirty      = $false
$script:LastOsTargetId  = ''
$script:IsOffline       = $false
$script:StorePath       = ''
$script:IsUiLoading     = $false
$script:IsBusy          = $false
$script:LoadStatus      = 'Init'   # Loaded | Partial | Failed
$script:HasLoadedOnce   = $false
$script:BitLockerOn     = $false
$script:BlState         = 'Unknown' # On | Suspended | EncryptedOff | Off | Unknown
$script:BlCount         = 0
$script:LogLines        = New-Object System.Collections.ArrayList
$script:UiFonts         = New-Object System.Collections.ArrayList

# [SEC-04] 核心系統結構物件（含 {ramdiskoptions}，避免誤刪破壞 WinRE / WIM 開機）
$script:ProtectedIds = @(
    '{9dea862c-5cdd-4e70-acc1-f32b344d4795}', # bootmgr
    '{a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba}', # fwbootmgr
    '{7ea2e1ac-2e61-4728-aaa3-896d9d0a9f0e}', # globalsettings
    '{6efb52bf-1766-41db-a6b3-0ee5eff72bd7}', # bootloadersettings
    '{1afa9c49-16ab-4a5c-901b-212802da9460}', # resumeloadersettings
    '{4636856e-540f-4170-a130-a84776f4c654}', # dbgsettings
    '{0ce4991b-e6b3-4b16-b23c-5e0d9250e5d9}', # emssettings
    '{5189b25c-5558-4bf2-bca4-289b11bd29e2}', # badmemory
    '{7ff607e0-4395-11db-b0de-0800200c9a66}', # hypervisorsettings
    '{b2721d73-1db4-4c62-bf78-c548a880142d}', # memdiag
    '{ae5534e0-a924-466c-b836-758539a3ee3a}'  # ramdiskoptions
)

# [#25] 禁止重新命名的核心系統管理程式與設定容器
$script:NonRenameableIds = @(
    '{9dea862c-5cdd-4e70-acc1-f32b344d4795}', # bootmgr
    '{a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba}', # fwbootmgr
    '{b2721d73-1db4-4c62-bf78-c548a880142d}', # memdiag
    '{7ea2e1ac-2e61-4728-aaa3-896d9d0a9f0e}',
    '{6efb52bf-1766-41db-a6b3-0ee5eff72bd7}',
    '{1afa9c49-16ab-4a5c-901b-212802da9460}',
    '{4636856e-540f-4170-a130-a84776f4c654}',
    '{0ce4991b-e6b3-4b16-b23c-5e0d9250e5d9}',
    '{5189b25c-5558-4bf2-bca4-289b11bd29e2}',
    '{7ff607e0-4395-11db-b0de-0800200c9a66}',
    '{ae5534e0-a924-466c-b836-758539a3ee3a}'
)

# [#13] 驗證 SystemRoot 並以 Fail-Closed 解析系統工具路徑（不退回裸檔名）
$script:SysRoot = $env:SystemRoot
if ([string]::IsNullOrWhiteSpace($script:SysRoot) -or (-not [System.IO.Path]::IsPathRooted($script:SysRoot)) -or $script:SysRoot.Contains('..') -or (-not [System.IO.Directory]::Exists($script:SysRoot))) {
    [void][System.Windows.Forms.MessageBox]::Show((T 'Msg_MissingExe' @('SystemRoot')), (T 'Boot_FatalTitle'), 'OK', 'Error')
    exit 1
}

function Get-SystemExePath {
    param([string]$ExeName, [switch]$Required)
    if ($ExeName -match '[\\/:*?"<>|]') { return $null }
    $sysDir = if ([Environment]::Is64BitOperatingSystem -and (-not [Environment]::Is64BitProcess)) {
        Join-Path $script:SysRoot 'Sysnative'
    } else {
        Join-Path $script:SysRoot 'System32'
    }
    $full = Join-Path $sysDir $ExeName
    if ([System.IO.File]::Exists($full)) { return $full }
    if ($Required) {
        [void][System.Windows.Forms.MessageBox]::Show((T 'Msg_MissingExe' @($ExeName)), (T 'Boot_FatalTitle'), 'OK', 'Error')
        exit 1
    }
    return $null
}

$script:BcdEditExe   = Get-SystemExePath 'bcdedit.exe' -Required
$script:ShutdownExe  = Get-SystemExePath 'shutdown.exe'
$script:ManageBdeExe = Get-SystemExePath 'manage-bde.exe'
$script:WpeUtilExe   = Get-SystemExePath 'wpeutil.exe'
$script:ExplorerExe  = if ([System.IO.File]::Exists((Join-Path $script:SysRoot 'explorer.exe'))) { Join-Path $script:SysRoot 'explorer.exe' } else { $null }

# ===== 工具函式 =====
function Add-Log {
    param([string]$Message)
    $ts = Get-Date -Format 'HH:mm:ss'
    $safeMsg = $Message
    if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
        $safeMsg = $safeMsg.Replace($env:USERPROFILE, '%USERPROFILE%')
    }
    $line = "[$ts] $safeMsg"
    [void]$script:LogLines.Add($line)
    if ($script:LogLines.Count -gt 2000) {
        while ($script:LogLines.Count -gt 2000) { $script:LogLines.RemoveAt(0) }
        if ($null -ne $script:txtLog -and -not $script:txtLog.IsDisposed) {
            $script:txtLog.Text = ($script:LogLines.ToArray() -join "`r`n") + "`r`n"
            $script:txtLog.SelectionStart = $script:txtLog.TextLength
            $script:txtLog.ScrollToCaret()
        }
    } elseif ($null -ne $script:txtLog -and -not $script:txtLog.IsDisposed) {
        $script:txtLog.AppendText("$line`r`n")
    }
}

function Set-BusyState {
    param([bool]$Busy)
    $script:IsBusy = $Busy
    if ($null -ne $form -and (-not $form.IsDisposed)) {
        $form.UseWaitCursor = $Busy
        if ($null -ne $pnlTop -and (-not $pnlTop.IsDisposed)) { $pnlTop.Enabled = (-not $Busy) }
        if ($null -ne $tabs -and (-not $tabs.IsDisposed))     { $tabs.Enabled = (-not $Busy) }
    }
    try { [System.Windows.Forms.Application]::DoEvents() } catch {}
}

function Show-MsgBox {
    param(
        [string]$Text,
        [string]$Title = '',
        [System.Windows.Forms.MessageBoxButtons]$Buttons = [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]$Icon = [System.Windows.Forms.MessageBoxIcon]::Information,
        [System.Windows.Forms.MessageBoxDefaultButton]$DefaultButton = [System.Windows.Forms.MessageBoxDefaultButton]::Button1
    )
    if ([string]::IsNullOrEmpty($Title)) { $Title = T 'Common_Info' }
    if ($null -ne $form -and (-not $form.IsDisposed) -and $form.Visible) {
        $prevWait = $form.UseWaitCursor
        $form.UseWaitCursor = $false
        try {
            return [System.Windows.Forms.MessageBox]::Show($form, $Text, $Title, $Buttons, $Icon, $DefaultButton)
        } finally {
            $form.UseWaitCursor = $prevWait
        }
    }
    return [System.Windows.Forms.MessageBox]::Show($Text, $Title, $Buttons, $Icon, $DefaultButton)
}

function Format-CliArg {
    param([string]$Arg)
    if ([string]::IsNullOrEmpty($Arg)) { return '""' }
    if ($Arg -match '[\s"]') {
        $escaped = ($Arg -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1'
        return "`"$escaped`""
    }
    return $Arg
}

# [SEC-06] 嚴格 BCD 識別碼白名單驗證（標準 36 碼 UUID 或已知官方別名）
function Test-ValidBcdId {
    param([string]$Id)
    if ([string]::IsNullOrWhiteSpace($Id)) { return $false }
    if ($Id -match '^\{[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\}$') { return $true }
    return ($Id.ToLowerInvariant() -in @(
        '{bootmgr}', '{fwbootmgr}', '{current}', '{default}', '{memdiag}',
        '{globalsettings}', '{bootloadersettings}', '{resumeloadersettings}',
        '{dbgsettings}', '{emssettings}', '{badmemory}', '{hypervisorsettings}', '{ramdiskoptions}'
    ))
}

# [SEC-03] 透過 explorer.exe 委派非提權桌面殼層開啟 URL，避免瀏覽器繼承管理員權杖
function Open-UrlNonElevated {
    param([string]$Url)
    if ($Url -notmatch '^https://') { return }
    if (-not [string]::IsNullOrWhiteSpace($script:ExplorerExe)) {
        try {
            Start-Process -FilePath $script:ExplorerExe -ArgumentList $Url
            return
        } catch {}
    }
    try {
        [System.Windows.Forms.Clipboard]::SetText($Url)
        Update-Status (T 'St_UrlCopied' @($Url))
    } catch {}
}

function Decode-NativeBytes {
    param([byte[]]$Bytes)
    if ($null -eq $Bytes -or $Bytes.Length -eq 0) { return '' }
    $offset = 0
    if ($Bytes.Length -ge 3 -and $Bytes[0] -eq 239 -and $Bytes[1] -eq 187 -and $Bytes[2] -eq 191) { $offset = 3 }
    if ($script:UseUtf8Console -or $script:RealOemCp -eq 65001 -or $offset -eq 3) {
        try { return $script:Utf8Strict.GetString($Bytes, $offset, $Bytes.Length - $offset) } catch {}
    }
    return $script:OemEncoding.GetString($Bytes)
}

function Invoke-NativeExe {
    param(
        [string]$FileName,
        [string[]]$Arguments,
        [switch]$QuietLog,
        [int]$TimeoutMs = 15000
    )
    if ([string]::IsNullOrWhiteSpace($FileName) -or (-not [System.IO.File]::Exists($FileName))) {
        return [PSCustomObject]@{ ExitCode = -1; TimedOut = $false; Output = "Executable not found: $FileName"; Command = "$FileName" }
    }
    $argStr = if ($null -ne $Arguments) { (($Arguments | ForEach-Object { Format-CliArg $_ }) -join ' ') } else { '' }
    $stdOut = ''; $stdErr = ''; $code = -1; $timedOut = $false
    $dispName = [System.IO.Path]::GetFileName($FileName)
    $p = $null
    $outTask = $null; $errTask = $null
    $msOut = New-Object System.IO.MemoryStream
    $msErr = New-Object System.IO.MemoryStream
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $FileName
        $psi.Arguments = $argStr
        $psi.UseShellExecute = $false
        # 註：UTF-8 主控台下必須設為 $false 讓子程序繼承 65001 字碼頁，否則 bcdedit 中文會退回 OEM 變問號
        $psi.CreateNoWindow = (-not $script:UseUtf8Console)
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardInput = $true

        $p = New-Object System.Diagnostics.Process
        $p.StartInfo = $psi
        [void]$p.Start()
        try { $p.StandardInput.Close() } catch {}
        $outTask = $p.StandardOutput.BaseStream.CopyToAsync($msOut)
        $errTask = $p.StandardError.BaseStream.CopyToAsync($msErr)
        if (-not $p.WaitForExit($TimeoutMs)) {
            $timedOut = $true
            try { $p.Kill() } catch {}
            try { [void]$p.WaitForExit(2000) } catch {}
            try { [void]$outTask.Wait(1000); [void]$errTask.Wait(1000) } catch {}
            $stdErr = "Timeout executing $dispName (> $([int]($TimeoutMs / 1000))s)."
            $code = -2
        } else {
            # [0.12rc N8] 複製工作設上限，避免孫程序繼承 stdout/stderr 令 GUI 無限等待
            $outDone = $false; $errDone = $false
            try { $outDone = $outTask.Wait(5000) } catch { $outDone = $outTask.IsCompleted }
            try { $errDone = $errTask.Wait(5000) } catch { $errDone = $errTask.IsCompleted }
            if ($outDone -and $errDone) {
                $stdOut = Decode-NativeBytes $msOut.ToArray()
                $stdErr = Decode-NativeBytes $msErr.ToArray()
            } else {
                $stdErr = "Output capture incomplete for $dispName (child process exited but output pipe remained open)."
            }
            $code = $p.ExitCode
        }
    } catch {
        $stdErr = "Failed to run $FileName : $($_.Exception.Message)"
        $code = -1
    } finally {
        if ($null -ne $p) { try { $p.Dispose() } catch {} }
        # [0.12rc N8] 複製工作未完成時不可釋放串流，交由 GC 回收，避免背景寫入已釋放物件
        if ($null -eq $outTask -or $outTask.IsCompleted) { try { $msOut.Dispose() } catch {} }
        if ($null -eq $errTask -or $errTask.IsCompleted) { try { $msErr.Dispose() } catch {} }
    }

    $combined = ($stdOut.Trim() + $(if ($stdErr.Trim()) { "`r`n" + $stdErr.Trim() } else { '' })).Trim()
    if ($QuietLog) {
        $stText = if ($code -eq 0) { 'OK' } else { "ExitCode=$code" }
        Add-Log "[Query] $dispName $argStr -> $stText"
    } else {
        Add-Log "[Exec] $dispName $argStr`r`n  => ExitCode=$code$(if ($combined) { "`r`n  " + ($combined -replace "`r?`n", "`r`n  ") } else { '' })"
    }
    return [PSCustomObject]@{ ExitCode = $code; TimedOut = $timedOut; Output = $combined; Command = "$dispName $argStr" }
}

function Invoke-BcdEdit {
    param([string[]]$Arguments, [switch]$QuietLog, [switch]$SkipStore, [switch]$IsWrite, [int]$TimeoutMs = 15000)
    $finalArgs = New-Object System.Collections.ArrayList
    if ($script:IsOffline -and (-not $SkipStore)) {
        # [#8] Fail-Closed：離線模式下路徑無效時嚴禁省略 /store 誤改本機 BCD
        if ([string]::IsNullOrWhiteSpace($script:StorePath) -or (-not [System.IO.File]::Exists($script:StorePath))) {
            $errMsg = T 'Msg_OfflineNoPath'
            Add-Log "[BLOCKED] Offline store invariant violated: $errMsg"
            return [PSCustomObject]@{ ExitCode = 87; TimedOut = $false; Output = $errMsg; Command = 'bcdedit (blocked)' }
        }
        [void]$finalArgs.Add('/store')
        [void]$finalArgs.Add($script:StorePath)
    }
    foreach ($a in $Arguments) { [void]$finalArgs.Add($a) }
    $effTimeout = if ($IsWrite -and $TimeoutMs -lt 60000) { 60000 } else { $TimeoutMs }
    return (Invoke-NativeExe -FileName $script:BcdEditExe -Arguments @($finalArgs.ToArray()) -QuietLog:$QuietLog -TimeoutMs $effTimeout)
}

function Invoke-BcdWriteChecked {
    param([string[]]$Arguments, [switch]$SkipStore)
    $res = Invoke-BcdEdit -Arguments $Arguments -SkipStore:$SkipStore -IsWrite -TimeoutMs 60000
    if ($res.TimedOut) {
        [void](Show-MsgBox -Text (T 'Msg_TimeoutReload') -Title (T 'Common_Warn') -Icon Warning)
        [void](Load-BcdData)
    }
    return $res
}

function Get-PropValues {
    param($Props, [string[]]$Names)
    foreach ($n in $Names) {
        foreach ($k in $Props.Keys) { if ($k -ieq $n) { return @($Props[$k]) } }
    }
    foreach ($n in $Names) {
        if ($n -match '^[A-Za-z0-9_]+$') { continue }
        foreach ($k in $Props.Keys) { if ($k -like "$n*") { return @($Props[$k]) } }
    }
    return @()
}

function Get-PropFirst {
    param($Props, [string[]]$Names)
    $vals = @(Get-PropValues -Props $Props -Names $Names)
    if ($vals.Count -gt 0) { return [string]$vals[0] }
    return ''
}

function Test-BcdBoolTrue {
    param([string]$Val)
    if ([string]::IsNullOrWhiteSpace($Val)) { return $false }
    return ($Val.Trim().ToLower() -in @('yes', 'on', 'true', '1', '是'))
}

function Test-SameFilePath {
    param([string]$PathA, [string]$PathB)
    if ([string]::IsNullOrWhiteSpace($PathA) -or [string]::IsNullOrWhiteSpace($PathB)) { return $false }
    try { return ([System.IO.Path]::GetFullPath($PathA) -ieq [System.IO.Path]::GetFullPath($PathB)) } catch { return ($PathA -ieq $PathB) }
}

# [#2] 活體系統 BCD 檔案身分偵測（防範將本機 ESP 的 BCD 當離線檔開啟繞過保護）
function Resolve-NtDevicePath {
    param([string]$DosPath)
    if ([string]::IsNullOrWhiteSpace($DosPath)) { return $null }
    try {
        $full = [System.IO.Path]::GetFullPath($DosPath)
        $root = [System.IO.Path]::GetPathRoot($full)
        if ([string]::IsNullOrWhiteSpace($root)) { return $null }
        $drv = $root.TrimEnd('\')
        if ($drv -match '^[A-Za-z]:$' -and $script:NativeApiReady) {
            $ntTarget = [BcdWin32Helper]::GetDosDeviceTarget($drv)
            if (-not [string]::IsNullOrWhiteSpace($ntTarget)) {
                return ($ntTarget + $full.Substring($drv.Length))
            }
        }
    } catch {}
    return $null
}

function Test-IsLiveBcdFile {
    param([string]$CandidatePath)
    if ([string]::IsNullOrWhiteSpace($CandidatePath)) { return $false }
    try {
        $hiveReg  = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\hivelist' -ErrorAction SilentlyContinue
        if ($null -ne $hiveReg) {
            $liveBcdNt = [string]$hiveReg.'\REGISTRY\MACHINE\BCD00000000'
            if (-not [string]::IsNullOrWhiteSpace($liveBcdNt)) {
                # [0.12rc N9] 直接比對 GLOBALROOT / NT 裝置路徑形式，不依賴磁碟機代號解析
                $candNtDirect = $CandidatePath.Trim()
                if ($candNtDirect -match '^(?i)\\\\[.?]\\GLOBALROOT(.+)$') { $candNtDirect = $Matches[1] }
                if ([string]::Equals($candNtDirect, $liveBcdNt, [StringComparison]::OrdinalIgnoreCase)) { return $true }
                if (-not [System.IO.File]::Exists($CandidatePath)) { return $false }
                $candFull = if ($CandidatePath.StartsWith('\\?\')) { $CandidatePath } else { [System.IO.Path]::GetFullPath($CandidatePath) }
                $candNt   = Resolve-NtDevicePath -DosPath $candFull
                if (-not [string]::IsNullOrWhiteSpace($candNt) -and [string]::Equals($candNt, $liveBcdNt, [StringComparison]::OrdinalIgnoreCase)) {
                    return $true
                }
                if ($script:NativeApiReady) {
                    $liveId = [BcdWin32Helper]::GetFileIdentityKey("\\?\GLOBALROOT$liveBcdNt")
                    $candId = [BcdWin32Helper]::GetFileIdentityKey($candFull)
                    if (-not [string]::IsNullOrWhiteSpace($liveId) -and $liveId -eq $candId) {
                        return $true
                    }
                    if ($liveBcdNt -match '^\\Device\\HarddiskVolume\d+(\\.+)$') {
                        $relSuffix = $Matches[1]
                        if ($candFull.EndsWith($relSuffix, [StringComparison]::OrdinalIgnoreCase)) {
                            $candRoot  = [System.IO.Path]::GetPathRoot($candFull).TrimEnd('\')
                            $devPrefix = $liveBcdNt.Substring(0, $liveBcdNt.Length - $relSuffix.Length)
                            $candDev   = [BcdWin32Helper]::GetDosDeviceTarget($candRoot)
                            if ($candDev -eq $devPrefix) { return $true }
                        }
                    }
                }
            }
        }
    } catch {}
    return $false
}

# [#21] 磁碟區裝置路徑正規化（統一 partition=C: / HarddiskVolumeN / volume{GUID}）
function Normalize-DeviceIdentity {
    param([string]$DeviceStr)
    if ([string]::IsNullOrWhiteSpace($DeviceStr)) { return '' }
    $d = $DeviceStr.Trim()
    if ($d -match '(?i)^partition=([A-Za-z]:)$') {
        $drv = $Matches[1].ToUpperInvariant()
        $nt = Resolve-NtDevicePath -DosPath "$drv\"
        if (-not [string]::IsNullOrWhiteSpace($nt)) { return $nt.TrimEnd('\').ToLowerInvariant() }
        return "drive:$drv"
    }
    if ($d -match '(?i)^partition=(\\Device\\HarddiskVolume\d+)$') {
        return $Matches[1].ToLowerInvariant()
    }
    if ($d -match '(?i)volume(\{[0-9a-fA-F\-]{36}\})') {
        $volName = "Volume$($Matches[1])"
        if ($script:NativeApiReady) {
            $nt = [BcdWin32Helper]::GetDosDeviceTarget($volName)
            if (-not [string]::IsNullOrWhiteSpace($nt)) { return $nt.TrimEnd('\').ToLowerInvariant() }
        }
        return "\\?\$volName".ToLowerInvariant()
    }
    return $d.ToLowerInvariant()
}

function Get-EntryDisplayName {
    param($Entry)
    if ($null -eq $Entry) { return (T 'Tag_NoName') }
    if ([string]::IsNullOrWhiteSpace($Entry.Description)) { return (T 'Tag_NoName') }
    return [string]$Entry.Description
}

# 直接繫結 WMI ManagementObject 讀取原生 UTF-16 description/locale 及語系無關的核心結構屬性（僅活體模式執行）
function Get-BcdWmiMetaMap {
    $map = @{}
    if ($script:IsOffline) { return $map }
    $store = $null
    try {
        $store = [wmi]"root\WMI:BcdStore.FilePath=''"
        $enumRes = $store.EnumerateObjects([uint32]0)
        if (-not $enumRes.ReturnValue -or $null -eq $enumRes.Objects) { return $map }
        foreach ($o in $enumRes.Objects) {
            $rawId = [string]$o.Id
            if (-not (Test-ValidBcdId $rawId)) { continue }
            $oid = $rawId.ToLowerInvariant()
            $bcdObj = $null
            try {
                $safeId = $rawId -replace "'", "''"
                $bcdObj = [wmi]"root\WMI:BcdObject.Id='$safeId',StoreFilePath=''"
                # [0.12rc #3] 以物件類型區分 OS 載入器 (0x10200003)，避免 bootmgr 的同號元素互相污染
                $objType = [uint32]0
                try { $objType = [uint32]$o.Type } catch {}
                $isOsLoaderObj = ($objType -eq [uint32]0x10200003) -or ($objType -eq [uint32]0)
                $descStr = $null; $locStr = $null; $pathStr = $null; $sysRtStr = $null
                $ordArr = $null; $seqArr = $null; $defStr = $null; $recStr = $null; $resStr = $null
                $toVal = $null; $dbmVal = $null; $polVal = $null; $sbVal = $null; $sbaVal = $null; $tsVal = $null

                try {
                    $elDesc = $bcdObj.GetElement([uint32]0x12000004) # BcdLibraryString_Description
                    if ($elDesc.ReturnValue -and $null -ne $elDesc.Element -and $null -ne $elDesc.Element.String) {
                        $descStr = [string]$elDesc.Element.String
                    }
                } catch {}
                try {
                    $elLoc = $bcdObj.GetElement([uint32]0x12000005) # BcdLibraryString_PreferredLocale
                    if ($elLoc.ReturnValue -and $null -ne $elLoc.Element -and $null -ne $elLoc.Element.String) {
                        $locStr = [string]$elLoc.Element.String
                    }
                } catch {}
                try {
                    $elPath = $bcdObj.GetElement([uint32]0x12000002) # BcdLibraryString_ApplicationPath
                    if ($elPath.ReturnValue -and $null -ne $elPath.Element -and $null -ne $elPath.Element.String) {
                        $pathStr = [string]$elPath.Element.String
                    }
                } catch {}
                if ($isOsLoaderObj) { try {
                    $elSys = $bcdObj.GetElement([uint32]0x22000002) # BcdOSLoaderString_SystemRoot
                    if ($elSys.ReturnValue -and $null -ne $elSys.Element -and $null -ne $elSys.Element.String) {
                        $sysRtStr = [string]$elSys.Element.String
                    }
                } catch {}
                }
                if ($isOsLoaderObj) { try {
                    $elPol = $bcdObj.GetElement([uint32]0x250000c2) # BcdOSLoaderInteger_BootMenuPolicy
                    if ($elPol.ReturnValue -and $null -ne $elPol.Element) {
                        $polVal = switch ([uint64]$elPol.Element.Integer) { 0 { 'Legacy' } 1 { 'Standard' } default { "Custom($($elPol.Element.Integer))" } }
                    }
                } catch {}
                }
                if ($isOsLoaderObj) { try {
                    $elSb = $bcdObj.GetElement([uint32]0x25000080) # BcdOSLoaderInteger_SafeBoot
                    if ($elSb.ReturnValue -and $null -ne $elSb.Element) {
                        $sbVal = switch ([uint64]$elSb.Element.Integer) { 0 { 'Minimal' } 1 { 'Network' } 2 { 'DsRepair' } default { "Custom($($elSb.Element.Integer))" } }
                    }
                } catch {}
                }
                if ($isOsLoaderObj) { try {
                    $elSba = $bcdObj.GetElement([uint32]0x26000081) # BcdOSLoaderBoolean_SafeBootAlternateShell
                    if ($elSba.ReturnValue -and $null -ne $elSba.Element) { $sbaVal = if ([bool]$elSba.Element.Boolean) { 'Yes' } else { 'No' } }
                } catch {}
                }
                if ($isOsLoaderObj) { try {
                    $elTs = $bcdObj.GetElement([uint32]0x16000049) # BcdLibraryBoolean_AllowPrereleaseSignatures (testsigning) [0.12rc #3 修正]
                    if ($elTs.ReturnValue -and $null -ne $elTs.Element) { $tsVal = if ([bool]$elTs.Element.Boolean) { 'Yes' } else { 'No' } }
                } catch {}
                }
                if ($isOsLoaderObj) { try {
                    $elRec = $bcdObj.GetElement([uint32]0x14000008) # BcdLibraryObjectList_RecoverySequence [0.12rc #3 修正]
                    if ($elRec.ReturnValue -and $null -ne $elRec.Element -and $null -ne $elRec.Element.Ids -and $elRec.Element.Ids.Count -gt 0) {
                        $candRec = ([string]$elRec.Element.Ids[0]).ToLowerInvariant()
                        if (Test-ValidBcdId $candRec) { $recStr = $candRec }
                    }
                } catch {}
                }
                if ($isOsLoaderObj) { try {
                    $elRes = $bcdObj.GetElement([uint32]0x23000003) # BcdOSLoaderObject_AssociatedResumeObject [0.12rc #3 修正]
                    if ($elRes.ReturnValue -and $null -ne $elRes.Element -and $null -ne $elRes.Element.Id) {
                        $candRes = ([string]$elRes.Element.Id).ToLowerInvariant()
                        if (Test-ValidBcdId $candRes) { $resStr = $candRes }
                    }
                } catch {}
                }

                if ($oid -eq $script:BootMgrId -or $oid -eq $script:FwBootMgrId) {
                    try {
                        $elOrd = $bcdObj.GetElement([uint32]0x24000001) # DisplayOrder
                        if ($elOrd.ReturnValue -and $null -ne $elOrd.Element -and $null -ne $elOrd.Element.Ids) {
                            $ordArr = @($elOrd.Element.Ids | ForEach-Object { ([string]$_).ToLowerInvariant() } | Where-Object { Test-ValidBcdId $_ })
                        }
                    } catch {}
                    try {
                        $elSeq = $bcdObj.GetElement([uint32]0x24000002) # BootSequence
                        if ($elSeq.ReturnValue -and $null -ne $elSeq.Element -and $null -ne $elSeq.Element.Ids) {
                            $seqArr = @($elSeq.Element.Ids | ForEach-Object { ([string]$_).ToLowerInvariant() } | Where-Object { Test-ValidBcdId $_ })
                        }
                    } catch {}
                    if ($oid -eq $script:BootMgrId) {
                        try {
                            $elDef = $bcdObj.GetElement([uint32]0x23000003) # DefaultObject
                            if ($elDef.ReturnValue -and $null -ne $elDef.Element -and $null -ne $elDef.Element.Id) {
                                $candDef = ([string]$elDef.Element.Id).ToLowerInvariant()
                                if (Test-ValidBcdId $candDef) { $defStr = $candDef }
                            }
                        } catch {}
                        try {
                            $elTo = $bcdObj.GetElement([uint32]0x25000004) # Timeout
                            if ($elTo.ReturnValue -and $null -ne $elTo.Element) { $toVal = [string]$elTo.Element.Integer }
                        } catch {}
                        try {
                            $elDbm = $bcdObj.GetElement([uint32]0x26000020) # DisplayBootMenu
                            if ($elDbm.ReturnValue -and $null -ne $elDbm.Element) { $dbmVal = [bool]$elDbm.Element.Boolean }
                        } catch {}
                    }
                }

                $map[$oid] = [PSCustomObject]@{
                    Description            = $descStr
                    Locale                 = $locStr
                    Path                   = $pathStr
                    SystemRoot             = $sysRtStr
                    BootMenuPolicy         = $polVal
                    SafeBoot               = $sbVal
                    SafeBootAlternateShell = $sbaVal
                    TestSigning            = $tsVal
                    RecoveryId             = $recStr
                    ResumeId               = $resStr
                    DisplayOrder           = $ordArr
                    BootSequence           = $seqArr
                    DefaultId              = $defStr
                    Timeout                = $toVal
                    DisplayBootMenu        = $dbmVal
                }
            } catch {} finally {
                if ($null -ne $bcdObj) { try { $bcdObj.Dispose() } catch {} }
            }
        }
        Add-Log "[Info] WMI metadata helper loaded $($map.Count) entry(ies)."
    } catch {
        Add-Log "[Info] WMI metadata helper skipped ($($_.Exception.Message))"
    } finally {
        if ($null -ne $store) { try { $store.Dispose() } catch {} }
    }
    return $map
}

function Build-DriveDiskMap {
    $map = @{}
    try {
        $disks = @{}
        foreach ($d in @(Get-Disk -ErrorAction Stop)) {
            $model = ([string]$d.FriendlyName).Trim()
            if ([string]::IsNullOrWhiteSpace($model)) { $model = ([string]$d.Model).Trim() }
            $disks[[int]$d.Number] = "Disk $($d.Number): $model"
        }
        foreach ($pt in @(Get-Partition -ErrorAction Stop)) {
            if ($pt.DriveLetter -and $pt.DriveLetter -ne [char]0) {
                $key = "$($pt.DriveLetter):".ToUpper()
                $dn = [int]$pt.DiskNumber
                if ($disks.ContainsKey($dn)) { $map[$key] = $disks[$dn] }
            }
        }
    } catch {}
    return $map
}

function Format-LocationLabel {
    param($Entry)
    if ($null -eq $Entry) { return '' }
    $dev = [string]$Entry.Device
    $pth = [string]$Entry.Path
    $hint = ''
    if (-not $script:IsOffline) {
        if ($dev -match '(?i)^partition=([A-Za-z]:)$') {
            $drvKey = $Matches[1].ToUpper()
            if ($script:DriveDiskMap.ContainsKey($drvKey)) { $hint = "[$drvKey $($script:DriveDiskMap[$drvKey])] " }
        } elseif ($dev -match '(?i)^partition=\\Device\\HarddiskVolume(\d+)$') {
            $volTag = "Vol$($Matches[1])"
            $normDev = Normalize-DeviceIdentity $dev
            $normBm  = Normalize-DeviceIdentity $script:BootMgrDevice
            if ($normBm -and ($normDev -eq $normBm)) {
                $hint = "[$(T 'Tag_CurEfi')/$volTag] "
            } else {
                $hint = "[$(T 'Tag_OtherEfi')/$volTag] "
            }
        }
    }
    if ($pth) { return "$hint$pth" }
    if ($dev) { return "$hint$dev" }
    return ''
}

function Parse-BcdText {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }
    $blocks = New-Object System.Collections.ArrayList
    $lines = $Text -split "`r?`n"
    $cur = $null; $lastKey = $null

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $next = if ($i + 1 -lt $lines.Count) { $lines[$i + 1] } else { '' }
        if ($next -match '^-{4,}\s*$' -and -not [string]::IsNullOrWhiteSpace($line)) {
            if ($null -ne $cur) { [void]$blocks.Add($cur) }
            $cur = [PSCustomObject]@{ Type = $line.Trim(); Props = [ordered]@{}; RawLines = (New-Object System.Collections.ArrayList) }
            [void]$cur.RawLines.Add($line); [void]$cur.RawLines.Add($next)
            $lastKey = $null; $i++; continue
        }
        if ($null -eq $cur) { continue }
        if ([string]::IsNullOrWhiteSpace($line)) { $lastKey = $null; continue }
        [void]$cur.RawLines.Add($line)
        if ($line -match '^\s+(\S.*)$' -and $null -ne $lastKey) {
            [void]$cur.Props[$lastKey].Add($Matches[1].Trim())
        } elseif ($line -match '^(.+?)\s{2,}(\S.*)$') {
            # [0.12rc #2] bcdedit 以多個空白對齊值欄；先以雙空白切分，保留多詞本地化鍵名 (如 OS 裝置)
            $lastKey = $Matches[1].Trim(); $val = $Matches[2].Trim()
            if (-not $cur.Props.Contains($lastKey)) { $cur.Props[$lastKey] = New-Object System.Collections.ArrayList }
            [void]$cur.Props[$lastKey].Add($val)
        } elseif ($line -match '^(\S+)\s+(.+)$') {
            $lastKey = $Matches[1].Trim(); $val = $Matches[2].Trim()
            if (-not $cur.Props.Contains($lastKey)) { $cur.Props[$lastKey] = New-Object System.Collections.ArrayList }
            [void]$cur.Props[$lastKey].Add($val)
        }
    }
    if ($null -ne $cur) { [void]$blocks.Add($cur) }

    $parsed = New-Object System.Collections.ArrayList
    $unidIdx = 0
    $knownKeyPattern = '^(?i)(identifier|識別碼|标识符|description|描述|說明|说明|device|裝置|设备|osdevice|OS裝置|OS 裝置|os装置|OS 设备|作業系統裝置|操作系统装置|systemroot|系統根目錄|系统根目录|path|路徑|路径|locale|地區設定|区域设置|default|預設|默认|recoverysequence|復原順序|恢复顺序|resumeobject|繼續物件|继续对象|timeout|逾時|超时|bootmenupolicy|safeboot|safebootalternateshell|testsigning|displaybootmenu|displayorder|顯示順序|显示顺序|bootsequence|開機順序|启动顺序|ramdisksdidevice|ramdisksdipath|inherit|繼承|继承)'

    foreach ($blk in $blocks) {
        $idRaw = Get-PropFirst -Props $blk.Props -Names @('identifier', '識別碼', '标识符')
        $idViaKnownKey = ($idRaw -match '^\s*(\{[^\}]+\})\s*$')
        $id = ''
        if ($idViaKnownKey) {
            $id = $Matches[1].ToLowerInvariant()
        } else {
            # [#5] 僅檢查分隔線後第一列屬性（無論語系皆為 identifier），絕不從內文推測其他 GUID
            $firstKey = $null
            foreach ($pk in $blk.Props.Keys) { $firstKey = $pk; break }
            if ($null -ne $firstKey -and $blk.Props[$firstKey].Count -gt 0) {
                $firstVal = [string]$blk.Props[$firstKey][0]
                if ($firstVal -match '^\s*(\{[^\}]+\})\s*$') {
                    $id = $Matches[1].ToLowerInvariant()
                }
            }
        }

        $unidentified = $false
        if (-not (Test-ValidBcdId $id)) {
            $unidIdx++
            $id = "unidentified-$unidIdx"
            $unidentified = $true
        }

        # [0.12rc #2] 僅當 identifier 不是經已知 en/tc/sc 鍵名辨識、且含未知非 ASCII 鍵時才標記 PartialParse；
        # 避免中文 BCD 因額外中文字段被誤鎖唯讀，未知語系仍維持唯讀保護
        $partialParse = $false
        if (-not $idViaKnownKey) {
            foreach ($pk in $blk.Props.Keys) {
                if ($pk -match '[^\x00-\x7F]' -and $pk -notmatch $knownKeyPattern) {
                    $partialParse = $true
                    break
                }
            }
        }

        $desc   = Get-PropFirst -Props $blk.Props -Names @('description', '描述', '說明', '说明')
        $dev    = Get-PropFirst -Props $blk.Props -Names @('device', '裝置', '设备')
        $osDev  = Get-PropFirst -Props $blk.Props -Names @('osdevice', 'OS裝置', 'OS 裝置', 'os装置', 'OS 设备', '作業系統裝置', '操作系统装置')
        $sysRt  = Get-PropFirst -Props $blk.Props -Names @('systemroot', '系統根目錄', '系统根目录')
        $path   = Get-PropFirst -Props $blk.Props -Names @('path', '路徑', '路径')
        $loc    = Get-PropFirst -Props $blk.Props -Names @('locale', '地區設定', '区域设置')
        $defRaw = Get-PropFirst -Props $blk.Props -Names @('default', '預設', '默认')
        $defId  = if ($defRaw -match '(\{[^\}]+\})' -and (Test-ValidBcdId $Matches[1])) { $Matches[1].ToLowerInvariant() } else { '' }
        $recRaw = Get-PropFirst -Props $blk.Props -Names @('recoverysequence', '復原順序', '恢复顺序')
        $recId  = if ($recRaw -match '(\{[^\}]+\})' -and (Test-ValidBcdId $Matches[1])) { $Matches[1].ToLowerInvariant() } else { '' }
        $resRaw = Get-PropFirst -Props $blk.Props -Names @('resumeobject', '繼續物件', '继续对象')
        $resId  = if ($resRaw -match '(\{[^\}]+\})' -and (Test-ValidBcdId $Matches[1])) { $Matches[1].ToLowerInvariant() } else { '' }
        $toRaw  = Get-PropFirst -Props $blk.Props -Names @('timeout', '逾時', '超时')
        $bmpRaw = Get-PropFirst -Props $blk.Props -Names @('bootmenupolicy')
        $sbRaw  = Get-PropFirst -Props $blk.Props -Names @('safeboot')
        $sbaRaw = Get-PropFirst -Props $blk.Props -Names @('safebootalternateshell')
        $tsRaw  = Get-PropFirst -Props $blk.Props -Names @('testsigning')
        $dbmRaw = Get-PropFirst -Props $blk.Props -Names @('displaybootmenu')
        $sdiDev = Get-PropFirst -Props $blk.Props -Names @('ramdisksdidevice')
        $sdiPth = Get-PropFirst -Props $blk.Props -Names @('ramdisksdipath')

        $ordIds = New-Object System.Collections.ArrayList
        foreach ($ov in @(Get-PropValues -Props $blk.Props -Names @('displayorder', '顯示順序', '显示顺序'))) {
            foreach ($m in [regex]::Matches([string]$ov, '\{[^\}]+\}')) {
                $cand = $m.Value.ToLowerInvariant()
                if (Test-ValidBcdId $cand) { [void]$ordIds.Add($cand) }
            }
        }
        $seqIds = New-Object System.Collections.ArrayList
        foreach ($sv in @(Get-PropValues -Props $blk.Props -Names @('bootsequence', '開機順序', '启动顺序'))) {
            foreach ($m in [regex]::Matches([string]$sv, '\{[^\}]+\}')) {
                $cand = $m.Value.ToLowerInvariant()
                if (Test-ValidBcdId $cand) { [void]$seqIds.Add($cand) }
            }
        }

        $isResume     = ($blk.Type -match '(?i)Resume|休眠|繼續|继续') -or ($path -match '(?i)\\winresume\.(efi|exe)$')
        $isDevOptions = ($blk.Type -match '(?i)Device\s*Options|裝置選項|设备选项')
        $isFwApp      = ($blk.Type -match '(?i)Firmware\s*Application|韌體應用程式|固件应用程序|101fffff')
        $isWinRe      = ($dev -match '(?i)^ramdisk=') -or ($osDev -match '(?i)^ramdisk=')
        $isOs         = (-not $unidentified) -and (-not $isResume) -and (-not $isDevOptions) -and (-not $isFwApp) -and (-not $isWinRe) -and ((-not [string]::IsNullOrWhiteSpace($osDev)) -or (-not [string]::IsNullOrWhiteSpace($sysRt)) -or ($blk.Type -match '(?i)Loader|載入器|加载器'))
        $isWinEfi     = ($path -match '(?i)\\efi\\microsoft\\boot\\bootmgfw\.efi$') -or ($path -match '(?i)\\efi\\boot\\boot(x64|aa64|ia32)\.efi$')

        [void]$parsed.Add([PSCustomObject]@{
            Id = [string]$id; Type = [string]$blk.Type; Description = [string]$desc; UnicodePatched = $false
            Unidentified = [bool]$unidentified; PartialParse = [bool]$partialParse
            Device = [string]$dev; OsDevice = [string]$osDev; SystemRoot = [string]$sysRt; Path = [string]$path
            Locale = [string]$loc; DefaultId = [string]$defId; RecoveryId = [string]$recId; ResumeId = [string]$resId
            Timeout = [string]$toRaw; BootMenuPolicy = [string]$bmpRaw
            SafeBoot = [string]$sbRaw; SafeBootAlternateShell = [string]$sbaRaw; TestSigning = [string]$tsRaw
            DisplayBootMenu = [string]$dbmRaw; DisplayOrder = $ordIds; BootSequence = $seqIds
            RamdiskSdiDevice = [string]$sdiDev; RamdiskSdiPath = [string]$sdiPth
            IsResume = [bool]$isResume; IsDeviceOptions = [bool]$isDevOptions; IsFirmwareApp = [bool]$isFwApp
            IsWinRe = [bool]$isWinRe; IsOsLoader = [bool]$isOs; IsWinEfiPath = [bool]$isWinEfi
            RawText = ($blk.RawLines -join "`r`n")
        })
    }
    return @($parsed.ToArray())
}

# [#20] 診斷引擎：區分 Ok / NotChecked / Warn / Error（包含 ramdisk .wim 與 BitLocker 鎖定磁碟區）
function Compute-EntryDiagnosisRaw {
    param([string]$Id)
    if (-not $script:Entries.ContainsKey($Id)) { return [PSCustomObject]@{ Level = 'Error'; Key = 'Diag_Orphan'; Arg = $null } }
    $e = $script:Entries[$Id]
    if ($e.Unidentified) { return [PSCustomObject]@{ Level = 'Error'; Key = 'Diag_Unidentified'; Arg = $null } }
    if ($script:ProtectedIds -contains $Id -or $e.IsDeviceOptions) { return [PSCustomObject]@{ Level = 'NotChecked'; Key = 'Diag_SysProtected'; Arg = $null } }
    if (($e.Device -match '(?i)\bunknown\b|未知|不明') -or ($e.OsDevice -match '(?i)\bunknown\b|未知|不明')) {
        return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_UnknownDev'; Arg = $null }
    }
    if ($script:IsOffline) { return [PSCustomObject]@{ Level = 'NotChecked'; Key = 'Diag_OfflineSkip'; Arg = $null } }

    # [0.12rc N3] 檢查 ramdisk 實體映像檔：有代號 [C:] 與無代號 [\Device\HarddiskVolumeN] 兩種形式；
    # 已驗證存在的 ramdisk 不再落入 NotChecked
    $rdVerified = @{}
    foreach ($rdVal in @($e.Device, $e.OsDevice)) {
        if ($rdVal -match '(?i)^ramdisk=\[([A-Za-z]:)\](\\[^,\}]+)') {
            $rDrv = $Matches[1]; $rPth = $Matches[2]
            if (-not [System.IO.Directory]::Exists("$rDrv\")) {
                return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_Unmounted'; Arg = $rDrv }
            }
            if ([System.IO.File]::Exists("$rDrv$rPth")) {
                $rdVerified[$rdVal] = $true
            } else {
                try {
                    [void][System.IO.Directory]::GetFiles("$rDrv\")
                    return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_BootFileMiss'; Arg = $null }
                } catch {
                    return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_LockedVol'; Arg = $rDrv }
                }
            }
        } elseif ($rdVal -match '(?i)^ramdisk=\[(\\Device\\HarddiskVolume\d+)\](\\[^,\}]+)') {
            $rVolRoot = "\\?\GLOBALROOT$($Matches[1])"; $rPth = $Matches[2]
            try {
                if ([System.IO.Directory]::Exists("$rVolRoot\")) {
                    if ([System.IO.File]::Exists("$rVolRoot$rPth")) {
                        $rdVerified[$rdVal] = $true
                    } else {
                        return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_BootFileMiss'; Arg = $null }
                    }
                }
            } catch {}
        }
    }
    # ramdisksdi 實體檔案檢查（有代號形式）
    if ($e.RamdiskSdiDevice -match '(?i)^partition=([A-Za-z]:)$' -and $e.RamdiskSdiPath) {
        $sdiDrv = $Matches[1]
        if ([System.IO.Directory]::Exists("$sdiDrv\") -and (-not [System.IO.File]::Exists("$sdiDrv$($e.RamdiskSdiPath)"))) {
            try {
                [void][System.IO.Directory]::GetFiles("$sdiDrv\")
                return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_BootFileMiss'; Arg = $null }
            } catch {
                return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_LockedVol'; Arg = $sdiDrv }
            }
        }
    }

    if (($e.Device -match '(?i)^ramdisk=') -and $rdVerified.ContainsKey([string]$e.Device)) {
        # 已驗證 ramdisk 映像存在，繼續檢查 OsDevice，不回報 NotChecked
    } elseif ($e.Device -match '(?i)^(locate|ramdisk|vhd)=') {
        return [PSCustomObject]@{ Level = 'NotChecked'; Key = 'Diag_DynamicPath'; Arg = $null }
    } elseif ($e.Device -match '(?i)^partition=([A-Za-z]:)$') {
        $devDrv = $Matches[1]
        if (-not [System.IO.Directory]::Exists("$devDrv\")) { return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_Unmounted'; Arg = $devDrv } }
        if ($e.Path -and $e.Path.StartsWith('\') -and (-not [System.IO.File]::Exists("$devDrv$($e.Path)"))) {
            try {
                [void][System.IO.Directory]::GetFiles("$devDrv\")
                return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_BootFileMiss'; Arg = $null }
            } catch {
                return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_LockedVol'; Arg = $devDrv }
            }
        }
    } elseif ($e.Device -match '(?i)^partition=(\\Device\\HarddiskVolume\d+)$') {
        $volRoot = "\\?\GLOBALROOT$($Matches[1])"
        try {
            if ([System.IO.Directory]::Exists("$volRoot\")) {
                if ($e.Path -and $e.Path.StartsWith('\') -and (-not [System.IO.File]::Exists("$volRoot$($e.Path)"))) {
                    return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_EfiFileMiss'; Arg = $null }
                }
            } else {
                return [PSCustomObject]@{ Level = 'NotChecked'; Key = 'Diag_DynamicPath'; Arg = $null }
            }
        } catch {
            return [PSCustomObject]@{ Level = 'NotChecked'; Key = 'Diag_DynamicPath'; Arg = $null }
        }
    } elseif ($e.Device -match '(?i)volume\{') {
        return [PSCustomObject]@{ Level = 'NotChecked'; Key = 'Diag_DynamicPath'; Arg = $null }
    }

    if (($e.OsDevice -match '(?i)^ramdisk=') -and $rdVerified.ContainsKey([string]$e.OsDevice)) {
        # 已驗證 ramdisk 映像存在
    } elseif ($e.OsDevice -match '(?i)^(locate|ramdisk|vhd)=') {
        return [PSCustomObject]@{ Level = 'NotChecked'; Key = 'Diag_DynamicPath'; Arg = $null }
    } elseif ($e.OsDevice -match '(?i)^partition=([A-Za-z]:)$') {
        $osDrv = $Matches[1]
        if (-not [System.IO.Directory]::Exists("$osDrv\")) { return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_SysUnmounted'; Arg = $osDrv } }
        if ($e.SystemRoot -and $e.SystemRoot.StartsWith('\') -and (-not [System.IO.Directory]::Exists("$osDrv$($e.SystemRoot)"))) {
            try {
                [void][System.IO.Directory]::GetFiles("$osDrv\")
                return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_SysDirMiss'; Arg = $null }
            } catch {
                return [PSCustomObject]@{ Level = 'Warn'; Key = 'Diag_LockedVol'; Arg = $osDrv }
            }
        }
    } elseif ($e.OsDevice -match '(?i)^partition=(\\Device\\HarddiskVolume\d+|volume\{)') {
        return [PSCustomObject]@{ Level = 'NotChecked'; Key = 'Diag_DynamicPath'; Arg = $null }
    }

    if ($e.PartialParse) { return [PSCustomObject]@{ Level = 'NotChecked'; Key = 'Diag_PartialParse'; Arg = $null } }
    return [PSCustomObject]@{ Level = 'Ok'; Key = 'Diag_Ok'; Arg = $null }
}

function Get-EntryDiagnosis {
    param([string]$Id)
    if (-not $script:DiagCache.ContainsKey($Id)) {
        $script:DiagCache[$Id] = Compute-EntryDiagnosisRaw $Id
    }
    $raw = $script:DiagCache[$Id]
    $txt = if ($null -ne $raw.Arg) { T $raw.Key @($raw.Arg) } else { T $raw.Key }
    return [PSCustomObject]@{ Level = $raw.Level; Text = $txt }
}

# ===== 當前系統進入途徑判斷（#21 磁碟區正規化 + unknown 警告強化） & 三次確認防呆 =====
function Get-CurrentBootPathReasons {
    param([string]$Id, [ValidateSet('Delete', 'HideMenu', 'HideFw')][string]$Action)
    if ([string]::IsNullOrWhiteSpace($Id)) { return @() }
    $reasons = New-Object System.Collections.ArrayList

    $e = if ($script:Entries.ContainsKey($Id)) { $script:Entries[$Id] } else { $null }
    $curEntry = if ((-not $script:IsOffline) -and $script:CurrentId -and $script:Entries.ContainsKey($script:CurrentId)) { $script:Entries[$script:CurrentId] } else { $null }
    $mgrEntry = if ($script:Entries.ContainsKey($script:BootMgrId)) { $script:Entries[$script:BootMgrId] } else { $null }

    if ((-not $script:IsOffline) -and $script:CurrentId -and ($Id -eq $script:CurrentId)) { [void]$reasons.Add((T 'Reason_Current')) }
    if ($null -ne $curEntry -and $null -ne $e -and ($Id -ne $script:CurrentId) -and $e.IsOsLoader) {
        $normTargetOs = Normalize-DeviceIdentity $e.OsDevice
        $normCurOs    = Normalize-DeviceIdentity $curEntry.OsDevice
        if (-not [string]::IsNullOrWhiteSpace($normTargetOs) -and ($normTargetOs -eq $normCurOs) -and
            $e.SystemRoot -and $curEntry.SystemRoot -and ($e.SystemRoot -ieq $curEntry.SystemRoot)) {
            [void]$reasons.Add((T 'Reason_SameSys' @($e.OsDevice, $e.SystemRoot)))
        }
    }
    if ($script:DefaultId -and ($Id -eq $script:DefaultId)) { [void]$reasons.Add((T 'Reason_Default')) }
    if ($Id -eq $script:BootMgrId) { [void]$reasons.Add((T 'Reason_BootMgr')) }

    $isUnknownDev = ($null -ne $e -and (($e.Device -match '(?i)\bunknown\b|未知|不明') -or ($e.OsDevice -match '(?i)\bunknown\b|未知|不明')))
    if ($isUnknownDev) {
        [void]$reasons.Add((T 'Reason_UnknownDev'))
    }

    # [L9] UEFI 韌體相關風險僅於 Delete / HideFw 時觸發（分頁 1 隱藏不影響 NVRAM）
    if ((-not $script:IsOffline) -and ($Action -in @('Delete', 'HideFw'))) {
        if ($script:FwOrder.Count -gt 0 -and $script:FwOrder[0] -eq $Id) { [void]$reasons.Add((T 'Reason_FwFirst')) }
        if ($null -ne $e -and $e.IsWinEfiPath) {
            $normEntDev = Normalize-DeviceIdentity $e.Device
            $normMgrDev = if ($null -ne $mgrEntry) { Normalize-DeviceIdentity $mgrEntry.Device } else { '' }
            $sameEfiDev = (-not $isUnknownDev) -and (-not [string]::IsNullOrWhiteSpace($normMgrDev)) -and ($normEntDev -eq $normMgrDev)
            if ($sameEfiDev) { [void]$reasons.Add((T 'Reason_SameEfi' @($e.Path))) }
            else { [void]$reasons.Add((T 'Reason_WinEfi' @($e.Path))) }
        }
    }

    if (($Action -in @('Delete', 'HideMenu')) -and $script:MenuOrder.Contains($Id)) {
        $remainOs = 0
        foreach ($mid in $script:MenuOrder) {
            if ($mid -eq $Id) { continue }
            if ($script:Entries.ContainsKey($mid) -and $script:Entries[$mid].IsOsLoader) { $remainOs++ }
        }
        if ($remainOs -eq 0) { [void]$reasons.Add((T 'Reason_NoOsLeft')) }
    }

    if (($Action -in @('Delete', 'HideFw')) -and (-not $script:IsOffline) -and $script:FwOrder.Contains($Id)) {
        $remainWinFw = 0
        foreach ($fid in $script:FwOrder) {
            if ($fid -eq $Id) { continue }
            if ($fid -eq $script:BootMgrId) { $remainWinFw++; continue }
            if ($script:Entries.ContainsKey($fid) -and $script:Entries[$fid].IsWinEfiPath -and ($script:Entries[$fid].Device -notmatch '(?i)\bunknown\b|未知|不明')) { $remainWinFw++ }
        }
        if ($remainWinFw -eq 0) { [void]$reasons.Add((T 'Reason_NoWinFwLeft')) }
    }
    return @($reasons.ToArray())
}

function Confirm-BitLockerRisk {
    param([string]$ActionDesc, [string]$TargetDrive = '')
    # [#4] 每次危險操作前重新偵測 BitLocker（離線模式亦檢查目標磁碟區）
    $bl = Test-BitLockerStatus -TargetDrive $TargetDrive
    $script:BitLockerOn = ($bl.State -ne 'Off')
    Update-ModeBanner
    if ($bl.State -eq 'Off') { return $true }
    $ans = Show-MsgBox -Text (T 'Bl_RiskMsgState' @($bl.Detail, $ActionDesc)) -Title (T 'Bl_RiskTitle') -Buttons YesNo -Icon Warning -DefaultButton Button2
    if ($ans -ne 'Yes') {
        Add-Log "[Blocked] BitLocker risk ($($bl.State)) cancelled: $ActionDesc"
        return $false
    }
    return $true
}

function Show-TripleFinalDialog {
    param([string]$ActionLabel, [string]$TargetLabel, [string]$TargetId, [string[]]$Reasons)
    $fn = Get-UiFontName
    $cleanHex = ($TargetId -replace '[^0-9a-fA-F]', '').ToUpperInvariant()
    $suffix   = if ($cleanHex.Length -ge 4) { $cleanHex.Substring($cleanHex.Length - 4) } else { 'BOOT' }
    $expectedCode = "CONFIRM-$suffix"

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = T 'Triple_Title'
    $dlg.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dlg.AutoScaleMode = 'Dpi'
    $dlg.Size = New-Object System.Drawing.Size(560, 420)
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.StartPosition = 'CenterParent'
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlgFonts = New-Object System.Collections.ArrayList
    $dlg.Font = New-Object System.Drawing.Font($fn, 9.5); [void]$dlgFonts.Add($dlg.Font)

    $pnlHead = New-Object System.Windows.Forms.Panel
    $pnlHead.Dock = 'Top'; $pnlHead.Height = 52
    $pnlHead.BackColor = [System.Drawing.Color]::FromArgb(183, 28, 28)
    [void]$dlg.Controls.Add($pnlHead)

    $lblHead = New-Object System.Windows.Forms.Label
    $lblHead.Text = T 'Triple_Banner'
    $lblHead.ForeColor = [System.Drawing.Color]::White
    $lblHead.Font = New-Object System.Drawing.Font($fn, 10, [System.Drawing.FontStyle]::Bold); [void]$dlgFonts.Add($lblHead.Font)
    $lblHead.SetBounds(14, 15, 520, 24)
    [void]$pnlHead.Controls.Add($lblHead)

    $reasonBullets = (($Reasons | ForEach-Object { "• $_" }) -join "`r`n")
    $txtInfo = New-Object System.Windows.Forms.TextBox
    $txtInfo.Multiline = $true; $txtInfo.ReadOnly = $true; $txtInfo.TabStop = $false
    $txtInfo.ScrollBars = 'Vertical'
    $txtInfo.BackColor = [System.Drawing.Color]::FromArgb(255, 248, 248)
    $txtInfo.SetBounds(16, 66, 512, 168)
    $txtInfo.Text = T 'Triple_InfoBody' @($ActionLabel, $TargetLabel, $TargetId, $reasonBullets)
    [void]$dlg.Controls.Add($txtInfo)

    $lblPrompt = New-Object System.Windows.Forms.Label
    $lblPrompt.Text = T 'Triple_PromptCode' @($expectedCode)
    $lblPrompt.Font = New-Object System.Drawing.Font($fn, 9.5, [System.Drawing.FontStyle]::Bold); [void]$dlgFonts.Add($lblPrompt.Font)
    $lblPrompt.ForeColor = [System.Drawing.Color]::DarkRed
    $lblPrompt.SetBounds(16, 242, 512, 28)
    [void]$dlg.Controls.Add($lblPrompt)

    $tbCode = New-Object System.Windows.Forms.TextBox
    $tbCode.SetBounds(16, 276, 512, 28)
    $tbCode.Font = New-Object System.Drawing.Font('Consolas', 11, [System.Drawing.FontStyle]::Bold); [void]$dlgFonts.Add($tbCode.Font)
    [void]$dlg.Controls.Add($tbCode)

    $btnExec = New-Object System.Windows.Forms.Button
    $btnExec.Text = T 'Triple_BtnExec'
    $btnExec.DialogResult = 'OK'; $btnExec.Enabled = $false
    $btnExec.ForeColor = [System.Drawing.Color]::DarkRed
    $btnExec.Font = New-Object System.Drawing.Font($fn, 9.5, [System.Drawing.FontStyle]::Bold); [void]$dlgFonts.Add($btnExec.Font)
    $btnExec.SetBounds(254, 322, 160, 34)
    [void]$dlg.Controls.Add($btnExec)

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = T 'Triple_BtnCancel'
    $btnCancel.DialogResult = 'Cancel'
    $btnCancel.SetBounds(422, 322, 106, 34)
    [void]$dlg.Controls.Add($btnCancel)

    $dlg.CancelButton = $btnCancel
    $tbCode.Add_TextChanged({
        $v = $tbCode.Text.Trim()
        $btnExec.Enabled = [string]::Equals($v, $expectedCode, [StringComparison]::OrdinalIgnoreCase)
    })
    $dlg.Add_Shown({ $tbCode.Focus() })

    $prevWait = if ($null -ne $form -and (-not $form.IsDisposed)) { $form.UseWaitCursor } else { $false }
    if ($null -ne $form -and (-not $form.IsDisposed)) { $form.UseWaitCursor = $false }
    $res = 'Cancel'
    try { $res = $dlg.ShowDialog($form) } finally {
        $dlg.Dispose()
        foreach ($df in @($dlgFonts.ToArray())) { try { $df.Dispose() } catch {} }
        if ($null -ne $form -and (-not $form.IsDisposed)) { $form.UseWaitCursor = $prevWait }
    }
    return ($res -eq 'OK')
}

function Confirm-TripleDanger {
    param([string]$ActionLabel, [string]$TargetLabel, [string]$TargetId, [string[]]$Reasons, [switch]$FirmwareLevel, [string]$TargetDrive = '')
    # 危險確認流程前先進行 BitLocker 檢查，讓復原金鑰風險最優先呈現
    $tgtDrv = $TargetDrive
    if ([string]::IsNullOrWhiteSpace($tgtDrv) -and $script:Entries.ContainsKey($TargetId) -and $script:Entries[$TargetId].OsDevice -match '(?i)^partition=([A-Za-z]:)$') {
        $tgtDrv = $Matches[1]
    }
    if (-not (Confirm-BitLockerRisk -ActionDesc $ActionLabel -TargetDrive $tgtDrv)) { return $false }

    $reasonText = (($Reasons | ForEach-Object { "• $_" }) -join "`r`n")

    $a1 = Show-MsgBox -Text (T 'Triple_Step1Msg' @($ActionLabel, $TargetLabel, $TargetId, $reasonText)) -Title (T 'Triple_Step1Title') -Buttons YesNo -Icon Warning -DefaultButton Button2
    if ($a1 -ne 'Yes') { Add-Log "[Blocked 1/3] $ActionLabel ($TargetId)"; return $false }

    $bakText = if ($FirmwareLevel) { T 'Triple_Step2BakFw' } else { T 'Triple_Step2BakBcd' }
    $a2 = Show-MsgBox -Text (T 'Triple_Step2Msg' @($bakText)) -Title (T 'Triple_Step2Title') -Buttons YesNo -Icon Error -DefaultButton Button2
    if ($a2 -ne 'Yes') { Add-Log "[Blocked 2/3] $ActionLabel ($TargetId)"; return $false }

    $ok3 = Show-TripleFinalDialog -ActionLabel $ActionLabel -TargetLabel $TargetLabel -TargetId $TargetId -Reasons $Reasons
    if (-not $ok3) { Add-Log "[Blocked 3/3] $ActionLabel ($TargetId)"; return $false }

    Add-Log "[Approved 3/3] $ActionLabel ($TargetId)"
    return $true
}

function Show-InputDialog {
    param([string]$Title, [string]$Prompt, [string]$DefaultValue = '', [string]$Hint = '', [int]$MaxLength = 120)
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = $Title
    $dlg.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dlg.AutoScaleMode = 'Dpi'
    $dlgH = if ($Hint) { 232 } else { 192 }
    $dlg.Size = New-Object System.Drawing.Size(480, $dlgH)
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.StartPosition = 'CenterParent'
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlgFont = New-Object System.Drawing.Font((Get-UiFontName), 9.5)
    $dlg.Font = $dlgFont

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $Prompt; $lbl.SetBounds(16, 12, 432, 42)
    [void]$dlg.Controls.Add($lbl)

    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Text = $DefaultValue; $tb.MaxLength = $MaxLength; $tb.SetBounds(16, 58, 432, 26)
    [void]$dlg.Controls.Add($tb)

    $btnY = 104
    if ($Hint) {
        $lblHint = New-Object System.Windows.Forms.Label
        $lblHint.Text = $Hint; $lblHint.ForeColor = [System.Drawing.Color]::DimGray
        $lblHint.SetBounds(16, 92, 432, 44)
        [void]$dlg.Controls.Add($lblHint)
        $btnY = 144
    }

    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = T 'Common_Ok'; $btnOk.DialogResult = 'OK'; $btnOk.SetBounds(274, $btnY, 84, 30)
    [void]$dlg.Controls.Add($btnOk)

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = T 'Common_Cancel'; $btnCancel.DialogResult = 'Cancel'; $btnCancel.SetBounds(364, $btnY, 84, 30)
    [void]$dlg.Controls.Add($btnCancel)

    $dlg.AcceptButton = $btnOk; $dlg.CancelButton = $btnCancel
    $dlg.Add_Shown({ $tb.Focus(); $tb.SelectAll() })

    $prevWait = if ($null -ne $form -and (-not $form.IsDisposed)) { $form.UseWaitCursor } else { $false }
    if ($null -ne $form -and (-not $form.IsDisposed)) { $form.UseWaitCursor = $false }
    $res = 'Cancel'; $val = ''
    try { $res = $dlg.ShowDialog($form); $val = $tb.Text } finally {
        $dlg.Dispose()
        try { $dlgFont.Dispose() } catch {}
        if ($null -ne $form -and (-not $form.IsDisposed)) { $form.UseWaitCursor = $prevWait }
    }
    if ($res -eq 'OK') { return $val }
    return $null
}

function Test-SafeDisplayName {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    if ($Name.Length -gt 120) { return $false }
    # [0.12rc N7] 禁止以 / \ - 開頭，避免 bcdedit 將名稱誤解析為命令列選項
    if ($Name.TrimStart() -match '^[/\\-]') { return $false }
    if ($Name -match '[\x00-\x1F\x7F\u202A-\u202E\u2066-\u2069]') { return $false }
    return $true
}

function New-TopButton {
    param([string]$Text)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.AutoSize = $true
    $b.AutoSizeMode = 'GrowAndShrink'
    $b.MinimumSize = New-Object System.Drawing.Size(74, 30)
    $b.Padding = New-Object System.Windows.Forms.Padding(6, 0, 6, 0)
    $b.Margin = New-Object System.Windows.Forms.Padding(0, 0, 6, 4)
    return $b
}

function New-SideButton {
    param([string]$Text, [int]$Height = 34, [switch]$Bold, [System.Drawing.Color]$ForeColor = [System.Drawing.Color]::Black)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.Size = New-Object System.Drawing.Size(206, $Height)
    $b.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 5)
    $b.ForeColor = $ForeColor
    if ($Bold) { $b.Font = New-Object System.Drawing.Font((Get-UiFontName), 9.5, [System.Drawing.FontStyle]::Bold) }
    return $b
}

# [#1, #15, #16, #19] 備份驗證與排除保護輪替
function Test-ValidBcdFile {
    param([string]$FilePath, [switch]$AllowIncomplete)
    if ([string]::IsNullOrWhiteSpace($FilePath) -or (-not [System.IO.File]::Exists($FilePath))) {
        return [PSCustomObject]@{ IsValid = $false; HasBootMgr = $false; HasOsLoader = $false; Entries = @(); RawOutput = 'File not found.' }
    }
    try {
        $fi = New-Object System.IO.FileInfo($FilePath)
        if ($fi.Length -lt 4096) {
            return [PSCustomObject]@{ IsValid = $false; HasBootMgr = $false; HasOsLoader = $false; Entries = @(); RawOutput = 'File size < 4 KB.' }
        }
    } catch {
        return [PSCustomObject]@{ IsValid = $false; HasBootMgr = $false; HasOsLoader = $false; Entries = @(); RawOutput = $_.Exception.Message }
    }
    $chk = Invoke-BcdEdit @('/store', $FilePath, '/enum', 'all', '/v') -QuietLog -SkipStore
    if ($chk.ExitCode -ne 0) {
        return [PSCustomObject]@{ IsValid = $false; HasBootMgr = $false; HasOsLoader = $false; Entries = @(); RawOutput = $chk.Output }
    }
    $ents = @(Parse-BcdText $chk.Output)
    $hasMgr = (@($ents | Where-Object { $_.Id -eq $script:BootMgrId }).Count -gt 0)
    $hasOs  = (@($ents | Where-Object { $_.IsOsLoader }).Count -gt 0)
    $ok = if ($AllowIncomplete) { ($ents.Count -gt 0) } else { ($hasMgr -and $hasOs) }
    return [PSCustomObject]@{ IsValid = $ok; HasBootMgr = $hasMgr; HasOsLoader = $hasOs; Entries = $ents; RawOutput = $chk.Output }
}

function Remove-OldBackupsSafe {
    param([string]$Pattern, [int]$KeepCount = 15, [string[]]$ExcludePaths = @())
    $exclNorms = New-Object System.Collections.ArrayList
    foreach ($ep in $ExcludePaths) {
        if (-not [string]::IsNullOrWhiteSpace($ep)) {
            try { [void]$exclNorms.Add([System.IO.Path]::GetFullPath($ep)) } catch { [void]$exclNorms.Add($ep) }
        }
    }
    try {
        $allFiles = @(Get-ChildItem -LiteralPath $script:AutoBackupDir -Filter $Pattern -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending)
        $kept = 0
        foreach ($f in $allFiles) {
            $full = $f.FullName
            try { $full = [System.IO.Path]::GetFullPath($full) } catch {}
            $isExcl = $false
            foreach ($ex in $exclNorms) { if ($full -ieq $ex) { $isExcl = $true; break } }
            if ($isExcl) { continue }
            $kept++
            if ($kept -gt $KeepCount -and (Test-NoReparsePoint $full)) {
                try { Remove-Item -LiteralPath $full -Force -ErrorAction Stop } catch {}
            }
        }
    } catch {}
}

function New-AutoBackup {
    param([string]$TxId = '', [string[]]$ExcludePaths = @(), [switch]$AllowIncomplete)
    try {
        Initialize-SecureAdminDir -DirPath $script:AutoBackupDir -AllowUsersRead
        $stamp = if (-not [string]::IsNullOrWhiteSpace($TxId)) { $TxId } else { "{0}_{1}" -f (Get-Date -Format 'yyyyMMdd_HHmmss'), ([Guid]::NewGuid().ToString('N').Substring(0, 8)) }
        if ($script:IsOffline) {
            if ([string]::IsNullOrWhiteSpace($script:StorePath) -or (-not [System.IO.File]::Exists($script:StorePath))) { return $null }
            $file = Join-Path $script:AutoBackupDir ("bcd_offline_" + $stamp + ".bcd")
            if (-not (Test-NoReparsePoint $file)) { return $null }
            Copy-Item -LiteralPath $script:StorePath -Destination $file -Force
            # [0.12rc #6] 自動備份一律 AllowIncomplete：已損壞/不完整的 BCD 仍值得備份（仍須 >=4KB 且可列舉）
            $val = Test-ValidBcdFile -FilePath $file -AllowIncomplete
            if (-not $val.IsValid) {
                if ([System.IO.File]::Exists($file) -and (Test-NoReparsePoint $file)) { try { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue } catch {} }
                Add-Log "[AutoBackup] Offline BCD verification failed: $($val.RawOutput)"
                return $null
            }
            Add-Log "[AutoBackup] Offline BCD verified & backed up: $file"
            Remove-OldBackupsSafe -Pattern 'bcd_offline_*.bcd' -KeepCount 15 -ExcludePaths (@($file) + $ExcludePaths)
            return $file
        }
        $file = Join-Path $script:AutoBackupDir ("bcd_auto_" + $stamp + ".bcd")
        if (-not (Test-NoReparsePoint $file)) { return $null }
        $r = Invoke-BcdEdit @('/export', $file) -QuietLog -IsWrite -TimeoutMs 60000
        if ($r.ExitCode -eq 0 -and [System.IO.File]::Exists($file)) {
            $val = Test-ValidBcdFile -FilePath $file -AllowIncomplete
            if ($val.IsValid) {
                Add-Log "[AutoBackup] Local BCD verified & backed up: $file"
                Remove-OldBackupsSafe -Pattern 'bcd_auto_*.bcd' -KeepCount 15 -ExcludePaths (@($file) + $ExcludePaths)
                return $file
            }
        }
        if ([System.IO.File]::Exists($file) -and (Test-NoReparsePoint $file)) {
            try { Remove-Item -LiteralPath $file -Force -ErrorAction Stop } catch {}
        }
        Add-Log "[AutoBackup] Export/verification failed (ExitCode=$($r.ExitCode), partial file removed): $($r.Output)"
    } catch { Add-Log "[AutoBackup] Error: $($_.Exception.Message)" }
    return $null
}

function New-FwStateSnapshot {
    param([string]$TxId = '')
    if ($script:IsOffline -or (-not $script:HasUefi)) { return $null }
    try {
        Initialize-SecureAdminDir -DirPath $script:AutoBackupDir -AllowUsersRead
        $stamp = if (-not [string]::IsNullOrWhiteSpace($TxId)) { $TxId } else { "{0}_{1}" -f (Get-Date -Format 'yyyyMMdd_HHmmss'), ([Guid]::NewGuid().ToString('N').Substring(0, 8)) }
        $file = Join-Path $script:AutoBackupDir ('fw_state_' + $stamp + '.txt')
        if (-not (Test-NoReparsePoint $file)) { return $null }
        $r = Invoke-BcdEdit @('/enum', 'firmware', '/v') -QuietLog
        if ($r.ExitCode -eq 0 -and (-not [string]::IsNullOrWhiteSpace($r.Output))) {
            [IO.File]::WriteAllText($file, $r.Output, (New-Object System.Text.UTF8Encoding($true)))
            Add-Log "[AutoBackup] UEFI NVRAM text snapshot saved: $file"
            Remove-OldBackupsSafe -Pattern 'fw_state_*.txt' -KeepCount 15 -ExcludePaths @($file)
            return $file
        }
    } catch { Add-Log "[AutoBackup] UEFI snapshot failed: $($_.Exception.Message)" }
    return $null
}

# [0.12rc #6/N2] 統一自動備份失敗處理：失敗時明確詢問是否在無備份下繼續，絕不靜默略過
function Confirm-AutoBackupOrAsk {
    param([string]$TxId = '', [switch]$IncludeFwSnap, [string]$FailKey = 'Msg_GenericBakFailAsk', [string[]]$ExcludePaths = @())
    $bakFile = New-AutoBackup -TxId $TxId -ExcludePaths $ExcludePaths
    $snapOk = $true
    if ($IncludeFwSnap) {
        $snapFile = New-FwStateSnapshot -TxId $TxId
        if ((-not $script:IsOffline) -and $script:HasUefi -and (-not $snapFile)) { $snapOk = $false }
    }
    if ($bakFile -and $snapOk) { return $true }
    Add-Log "[AutoBackup] Backup/snapshot failed (Tx=$TxId); asking user whether to continue without backup."
    $ans = Show-MsgBox -Text (T $FailKey) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2
    return ($ans -eq 'Yes')
}

# ===== 建立主視窗 =====
$form = New-Object System.Windows.Forms.Form
$form.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
$form.AutoScaleMode = 'Dpi'
$form.Size = New-Object System.Drawing.Size(1180, 780)
$form.MinimumSize = New-Object System.Drawing.Size(960, 640)
$form.StartPosition = 'CenterScreen'
$form.KeyPreview = $true
$form.Font = New-Object System.Drawing.Font((Get-UiFontName), 9.5)

$toolTip = New-Object System.Windows.Forms.ToolTip

# 頂部工具列
$pnlTop = New-Object System.Windows.Forms.Panel
$pnlTop.Dock = 'Top'
$pnlTop.Height = 84
$pnlTop.BackColor = [System.Drawing.Color]::FromArgb(245, 246, 248)
$pnlTop.Padding = New-Object System.Windows.Forms.Padding(8, 6, 8, 4)
[void]$form.Controls.Add($pnlTop)

$pnlTopRow2 = New-Object System.Windows.Forms.Panel
$pnlTopRow2.Dock = 'Bottom'
$pnlTopRow2.Height = 26
[void]$pnlTop.Controls.Add($pnlTopRow2)

$pnlTopRow1 = New-Object System.Windows.Forms.Panel
$pnlTopRow1.Dock = 'Fill'
[void]$pnlTop.Controls.Add($pnlTopRow1)
$pnlTopRow1.BringToFront()

$pnlLang = New-Object System.Windows.Forms.Panel
$pnlLang.Dock = 'Right'
$pnlLang.Width = 132
[void]$pnlTopRow1.Controls.Add($pnlLang)

$cboLang = New-Object System.Windows.Forms.ComboBox
$cboLang.DropDownStyle = 'DropDownList'
$cboLang.SetBounds(6, 3, 120, 26)
[void]$cboLang.Items.AddRange(@('English', '繁體中文', '简体中文'))
[void]$pnlLang.Controls.Add($cboLang)

$flpTopBtns = New-Object System.Windows.Forms.FlowLayoutPanel
$flpTopBtns.Dock = 'Fill'
$flpTopBtns.FlowDirection = 'LeftToRight'
$flpTopBtns.WrapContents = $true
$flpTopBtns.AutoScroll = $false
[void]$pnlTopRow1.Controls.Add($flpTopBtns)
$flpTopBtns.BringToFront()

$btnRefresh     = New-TopButton ''
$btnBackup      = New-TopButton ''
$btnRestore     = New-TopButton ''
$btnRestoreAuto = New-TopButton ''
$btnAutoBakDir  = New-TopButton ''
$btnOpenStore   = New-TopButton ''
$btnLiveStore   = New-TopButton ''; $btnLiveStore.Enabled = $false
$btnExportRpt   = New-TopButton ''
[void]$flpTopBtns.Controls.AddRange(@($btnRefresh, $btnBackup, $btnRestore, $btnRestoreAuto, $btnAutoBakDir, $btnOpenStore, $btnLiveStore, $btnExportRpt))

$lblMode = New-Object System.Windows.Forms.Label
$lblMode.Dock = 'Left'
$lblMode.Width = 370
$lblMode.AutoEllipsis = $true
$lblMode.TextAlign = 'MiddleLeft'
$lblMode.Font = New-Object System.Drawing.Font((Get-UiFontName), 9, [System.Drawing.FontStyle]::Bold)
$lblMode.ForeColor = [System.Drawing.Color]::FromArgb(27, 94, 32)
[void]$pnlTopRow2.Controls.Add($lblMode)

$lblLegend = New-Object System.Windows.Forms.Label
$lblLegend.Dock = 'Fill'
$lblLegend.AutoEllipsis = $true
$lblLegend.TextAlign = 'MiddleLeft'
$lblLegend.ForeColor = [System.Drawing.Color]::DimGray
[void]$pnlTopRow2.Controls.Add($lblLegend)
$lblLegend.BringToFront()

# 狀態列（左側訊息 + 右側版本與專案網址非提權連結）
$statusStrip = New-Object System.Windows.Forms.StatusStrip
$lblStatus = New-Object System.Windows.Forms.ToolStripStatusLabel
$lblStatus.Spring = $true
$lblStatus.TextAlign = 'MiddleLeft'
[void]$statusStrip.Items.Add($lblStatus)

$lblRepoLink = New-Object System.Windows.Forms.ToolStripStatusLabel
$lblRepoLink.Text = "v$($script:AppVersion) | $($script:RepoUrl)"
$lblRepoLink.IsLink = $true
$lblRepoLink.LinkBehavior = 'HoverUnderline'
$lblRepoLink.ToolTipText = "https://$($script:RepoUrl)"
$lblRepoLink.Add_Click({ Open-UrlNonElevated "https://$($script:RepoUrl)" })
[void]$statusStrip.Items.Add($lblRepoLink)
[void]$form.Controls.Add($statusStrip)

# 底部詳細資訊面板
$grpDetail = New-Object System.Windows.Forms.GroupBox
$grpDetail.Dock = 'Bottom'
$grpDetail.Height = 160
$grpDetail.Padding = New-Object System.Windows.Forms.Padding(8)
[void]$form.Controls.Add($grpDetail)

$txtDetail = New-Object System.Windows.Forms.TextBox
$txtDetail.Multiline = $true; $txtDetail.ReadOnly = $true
$txtDetail.ScrollBars = 'Both'; $txtDetail.WordWrap = $false
$txtDetail.Dock = 'Fill'
$txtDetail.Font = New-Object System.Drawing.Font('Consolas', 9.5)
$txtDetail.BackColor = [System.Drawing.Color]::White
[void]$grpDetail.Controls.Add($txtDetail)

# 中間分頁
$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Dock = 'Fill'
[void]$form.Controls.Add($tabs)
$tabs.BringToFront()

# ===== 分頁 1 ({bootmgr}) =====
$tabMenu = New-Object System.Windows.Forms.TabPage
$tabMenu.Padding = New-Object System.Windows.Forms.Padding(8)
[void]$tabs.TabPages.Add($tabMenu)

$flpMenu = New-Object System.Windows.Forms.FlowLayoutPanel
$flpMenu.Dock = 'Right'; $flpMenu.Width = 226
$flpMenu.FlowDirection = 'TopDown'; $flpMenu.WrapContents = $false; $flpMenu.AutoScroll = $true
$flpMenu.Padding = New-Object System.Windows.Forms.Padding(8, 2, 2, 2)
[void]$tabMenu.Controls.Add($flpMenu)

$btnTopAndDef    = New-SideButton '' -Height 36 -Bold -ForeColor ([System.Drawing.Color]::FromArgb(27, 94, 32))
$btnMoveTop      = New-SideButton ''
$btnMoveUp       = New-SideButton ''
$btnMoveDown     = New-SideButton ''
$btnMoveBottom   = New-SideButton ''
$btnSaveOrder    = New-SideButton '' -Height 36 -Bold
$btnRevertOrder  = New-SideButton '' -Height 30; $btnRevertOrder.Enabled = $false
$btnSetDefault   = New-SideButton ''
$btnBootSeq      = New-SideButton ''
$btnClearBootSeq = New-SideButton ''
$btnRenameMenu   = New-SideButton ''
$btnHideEntry    = New-SideButton ''
[void]$flpMenu.Controls.AddRange(@($btnTopAndDef, $btnMoveTop, $btnMoveUp, $btnMoveDown, $btnMoveBottom, $btnSaveOrder, $btnRevertOrder, $btnSetDefault, $btnBootSeq, $btnClearBootSeq, $btnRenameMenu, $btnHideEntry))

$lvMenu = New-Object System.Windows.Forms.ListView
$lvMenu.Dock = 'Fill'; $lvMenu.View = 'Details'; $lvMenu.FullRowSelect = $true; $lvMenu.MultiSelect = $false; $lvMenu.HideSelection = $false; $lvMenu.GridLines = $true
[void]$lvMenu.Columns.Add('#', 34)
[void]$lvMenu.Columns.Add('', 165)
[void]$lvMenu.Columns.Add('', 195)
[void]$lvMenu.Columns.Add('', 150)
[void]$lvMenu.Columns.Add('', 235)
[void]$lvMenu.Columns.Add('', 250)
[void]$tabMenu.Controls.Add($lvMenu)
$lvMenu.BringToFront()

# ===== 分頁 2 ({fwbootmgr}) =====
$tabFw = New-Object System.Windows.Forms.TabPage
$tabFw.Padding = New-Object System.Windows.Forms.Padding(8)
[void]$tabs.TabPages.Add($tabFw)

$flpFw = New-Object System.Windows.Forms.FlowLayoutPanel
$flpFw.Dock = 'Right'; $flpFw.Width = 226
$flpFw.FlowDirection = 'TopDown'; $flpFw.WrapContents = $false; $flpFw.AutoScroll = $true
$flpFw.Padding = New-Object System.Windows.Forms.Padding(8, 2, 2, 2)
[void]$tabFw.Controls.Add($flpFw)

$btnFwTop      = New-SideButton ''
$btnFwUp       = New-SideButton ''
$btnFwDown     = New-SideButton ''
$btnFwBottom   = New-SideButton ''
$btnFwSave     = New-SideButton '' -Height 36 -Bold
$btnFwRevert   = New-SideButton '' -Height 30; $btnFwRevert.Enabled = $false
$btnFwSeq      = New-SideButton ''
$btnFwClearSeq = New-SideButton ''
$btnRenameFw   = New-SideButton ''
$btnFwHide     = New-SideButton ''
$lblFwNote     = New-Object System.Windows.Forms.Label
$lblFwNote.AutoSize = $true; $lblFwNote.MaximumSize = New-Object System.Drawing.Size(206, 0)
$lblFwNote.Margin = New-Object System.Windows.Forms.Padding(0, 6, 0, 8); $lblFwNote.ForeColor = [System.Drawing.Color]::DimGray
[void]$flpFw.Controls.AddRange(@($btnFwTop, $btnFwUp, $btnFwDown, $btnFwBottom, $btnFwSave, $btnFwRevert, $btnFwSeq, $btnFwClearSeq, $btnRenameFw, $btnFwHide, $lblFwNote))

$lvFw = New-Object System.Windows.Forms.ListView
$lvFw.Dock = 'Fill'; $lvFw.View = 'Details'; $lvFw.FullRowSelect = $true; $lvFw.MultiSelect = $false; $lvFw.HideSelection = $false; $lvFw.GridLines = $true
[void]$lvFw.Columns.Add('#', 34)
[void]$lvFw.Columns.Add('', 165)
[void]$lvFw.Columns.Add('', 195)
[void]$lvFw.Columns.Add('', 150)
[void]$lvFw.Columns.Add('', 235)
[void]$lvFw.Columns.Add('', 250)
[void]$tabFw.Controls.Add($lvFw)
$lvFw.BringToFront()

# ===== 分頁 3 (All Entries) =====
$tabAll = New-Object System.Windows.Forms.TabPage
$tabAll.Padding = New-Object System.Windows.Forms.Padding(8)
[void]$tabs.TabPages.Add($tabAll)

$flpAllFilter = New-Object System.Windows.Forms.FlowLayoutPanel
$flpAllFilter.Dock = 'Top'; $flpAllFilter.Height = 36
$flpAllFilter.FlowDirection = 'LeftToRight'; $flpAllFilter.WrapContents = $false
[void]$tabAll.Controls.Add($flpAllFilter)

$lblFilterMode = New-Object System.Windows.Forms.Label; $lblFilterMode.AutoSize = $true; $lblFilterMode.Margin = New-Object System.Windows.Forms.Padding(2, 7, 4, 0)
$cboAllFilter = New-Object System.Windows.Forms.ComboBox; $cboAllFilter.DropDownStyle = 'DropDownList'; $cboAllFilter.Width = 215; $cboAllFilter.Margin = New-Object System.Windows.Forms.Padding(0, 3, 14, 0)
$lblSearchAll = New-Object System.Windows.Forms.Label; $lblSearchAll.AutoSize = $true; $lblSearchAll.Margin = New-Object System.Windows.Forms.Padding(0, 7, 4, 0)
$txtSearchAll = New-Object System.Windows.Forms.TextBox; $txtSearchAll.Width = 235; $txtSearchAll.Margin = New-Object System.Windows.Forms.Padding(0, 3, 6, 0)
$btnClearSearch = New-Object System.Windows.Forms.Button; $btnClearSearch.AutoSize = $true; $btnClearSearch.MinimumSize = New-Object System.Drawing.Size(60, 26); $btnClearSearch.Margin = New-Object System.Windows.Forms.Padding(0, 2, 0, 0)
[void]$flpAllFilter.Controls.AddRange(@($lblFilterMode, $cboAllFilter, $lblSearchAll, $txtSearchAll, $btnClearSearch))

$flpAll = New-Object System.Windows.Forms.FlowLayoutPanel
$flpAll.Dock = 'Right'; $flpAll.Width = 226
$flpAll.FlowDirection = 'TopDown'; $flpAll.WrapContents = $false; $flpAll.AutoScroll = $true
$flpAll.Padding = New-Object System.Windows.Forms.Padding(8, 2, 2, 2)
[void]$tabAll.Controls.Add($flpAll)

$btnAddToMenu   = New-SideButton ''
$btnAddToFw     = New-SideButton ''
$btnCopyEntry   = New-SideButton ''
$btnRenameAll   = New-SideButton ''
$btnDeleteEntry = New-SideButton '' -ForeColor ([System.Drawing.Color]::DarkRed)
$lblSafeNote    = New-Object System.Windows.Forms.Label
$lblSafeNote.AutoSize = $true; $lblSafeNote.MaximumSize = New-Object System.Drawing.Size(206, 0)
$lblSafeNote.Margin = New-Object System.Windows.Forms.Padding(0, 6, 0, 8); $lblSafeNote.ForeColor = [System.Drawing.Color]::DimGray
[void]$flpAll.Controls.AddRange(@($btnAddToMenu, $btnAddToFw, $btnCopyEntry, $btnRenameAll, $btnDeleteEntry, $lblSafeNote))

$lvAll = New-Object System.Windows.Forms.ListView
$lvAll.Dock = 'Fill'; $lvAll.View = 'Details'; $lvAll.FullRowSelect = $true; $lvAll.MultiSelect = $false; $lvAll.HideSelection = $false; $lvAll.GridLines = $true
[void]$lvAll.Columns.Add('', 125)
[void]$lvAll.Columns.Add('', 150)
[void]$lvAll.Columns.Add('', 185)
[void]$lvAll.Columns.Add('', 145)
[void]$lvAll.Columns.Add('', 215)
[void]$lvAll.Columns.Add('', 250)
[void]$tabAll.Controls.Add($lvAll)
$lvAll.BringToFront()

# ===== 分頁 4 (Advanced & Reboot) =====
$tabAdv = New-Object System.Windows.Forms.TabPage
$tabAdv.Padding = New-Object System.Windows.Forms.Padding(10)
[void]$tabs.TabPages.Add($tabAdv)

$pnlAdvScroll = New-Object System.Windows.Forms.Panel
$pnlAdvScroll.Dock = 'Fill'; $pnlAdvScroll.AutoScroll = $true
[void]$tabAdv.Controls.Add($pnlAdvScroll)

# GroupBox A: Global ({bootmgr})
$grpGlobal = New-Object System.Windows.Forms.GroupBox
$grpGlobal.Dock = 'Top'; $grpGlobal.AutoSize = $true; $grpGlobal.AutoSizeMode = 'GrowAndShrink'
$grpGlobal.Padding = New-Object System.Windows.Forms.Padding(10, 6, 10, 10)

$tblGlobal = New-Object System.Windows.Forms.TableLayoutPanel
$tblGlobal.Dock = 'Top'; $tblGlobal.AutoSize = $true; $tblGlobal.AutoSizeMode = 'GrowAndShrink'
$tblGlobal.ColumnCount = 3; $tblGlobal.RowCount = 3
[void]$tblGlobal.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('AutoSize')))
[void]$tblGlobal.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
[void]$tblGlobal.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute', 195)))
[void]$tblGlobal.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
[void]$tblGlobal.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
[void]$tblGlobal.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
[void]$grpGlobal.Controls.Add($tblGlobal)

$lblTimeout = New-Object System.Windows.Forms.Label; $lblTimeout.AutoSize = $true; $lblTimeout.Anchor = 'Left'; $lblTimeout.Margin = New-Object System.Windows.Forms.Padding(0, 8, 8, 6)
$flpTimeout = New-Object System.Windows.Forms.FlowLayoutPanel; $flpTimeout.Dock = 'Fill'; $flpTimeout.AutoSize = $true; $flpTimeout.AutoSizeMode = 'GrowAndShrink'; $flpTimeout.WrapContents = $true
$numTimeout = New-Object System.Windows.Forms.NumericUpDown; $numTimeout.Minimum = 0; $numTimeout.Maximum = 999999; $numTimeout.Width = 85; $numTimeout.Margin = New-Object System.Windows.Forms.Padding(0, 4, 10, 4)
$chkNoTimeout = New-Object System.Windows.Forms.CheckBox; $chkNoTimeout.AutoSize = $true; $chkNoTimeout.Margin = New-Object System.Windows.Forms.Padding(0, 6, 0, 4)
[void]$flpTimeout.Controls.AddRange(@($numTimeout, $chkNoTimeout))

$lblBootLocale = New-Object System.Windows.Forms.Label; $lblBootLocale.AutoSize = $true; $lblBootLocale.Anchor = 'Left'; $lblBootLocale.Margin = New-Object System.Windows.Forms.Padding(0, 8, 8, 6)
$flpLocale = New-Object System.Windows.Forms.FlowLayoutPanel; $flpLocale.Dock = 'Fill'; $flpLocale.AutoSize = $true; $flpLocale.AutoSizeMode = 'GrowAndShrink'; $flpLocale.WrapContents = $true
$cboBootLocale = New-Object System.Windows.Forms.ComboBox; $cboBootLocale.DropDownStyle = 'DropDownList'; $cboBootLocale.Width = 205; $cboBootLocale.Margin = New-Object System.Windows.Forms.Padding(0, 4, 8, 4)
$lblLocaleHint = New-Object System.Windows.Forms.Label; $lblLocaleHint.AutoSize = $true; $lblLocaleHint.ForeColor = [System.Drawing.Color]::DimGray; $lblLocaleHint.Margin = New-Object System.Windows.Forms.Padding(0, 8, 0, 4)
[void]$flpLocale.Controls.AddRange(@($cboBootLocale, $lblLocaleHint))

$chkDispMenu = New-Object System.Windows.Forms.CheckBox; $chkDispMenu.AutoSize = $true; $chkDispMenu.Anchor = 'Left'; $chkDispMenu.Margin = New-Object System.Windows.Forms.Padding(0, 6, 8, 4)
$btnApplyGlobal = New-Object System.Windows.Forms.Button; $btnApplyGlobal.Size = New-Object System.Drawing.Size(180, 38); $btnApplyGlobal.Anchor = 'Right'
$btnApplyGlobal.Font = New-Object System.Drawing.Font((Get-UiFontName), 9.5, [System.Drawing.FontStyle]::Bold)

$tblGlobal.Controls.Add($lblTimeout, 0, 0)
$tblGlobal.Controls.Add($flpTimeout, 1, 0)
$tblGlobal.Controls.Add($lblBootLocale, 0, 1)
$tblGlobal.Controls.Add($flpLocale, 1, 1)
$tblGlobal.Controls.Add($chkDispMenu, 0, 2); $tblGlobal.SetColumnSpan($chkDispMenu, 2)
$tblGlobal.Controls.Add($btnApplyGlobal, 2, 0); $tblGlobal.SetRowSpan($btnApplyGlobal, 3)

# GroupBox B: Windows OS Advanced
$grpOsAdv = New-Object System.Windows.Forms.GroupBox
$grpOsAdv.Dock = 'Top'; $grpOsAdv.AutoSize = $true; $grpOsAdv.AutoSizeMode = 'GrowAndShrink'
$grpOsAdv.Padding = New-Object System.Windows.Forms.Padding(10, 6, 10, 10)

$tblOs = New-Object System.Windows.Forms.TableLayoutPanel
$tblOs.Dock = 'Top'; $tblOs.AutoSize = $true; $tblOs.AutoSizeMode = 'GrowAndShrink'
$tblOs.ColumnCount = 3; $tblOs.RowCount = 4
[void]$tblOs.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('AutoSize')))
[void]$tblOs.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
[void]$tblOs.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute', 195)))
[void]$tblOs.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
[void]$tblOs.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
[void]$tblOs.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
[void]$tblOs.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
[void]$grpOsAdv.Controls.Add($tblOs)

$lblOsTarget = New-Object System.Windows.Forms.Label; $lblOsTarget.AutoSize = $true; $lblOsTarget.Anchor = 'Left'; $lblOsTarget.Margin = New-Object System.Windows.Forms.Padding(0, 8, 8, 6)
$cboOsTarget = New-Object System.Windows.Forms.ComboBox; $cboOsTarget.DropDownStyle = 'DropDownList'; $cboOsTarget.DisplayMember = 'Label'; $cboOsTarget.Dock = 'Fill'; $cboOsTarget.Margin = New-Object System.Windows.Forms.Padding(0, 4, 10, 4)
$lblPolicy = New-Object System.Windows.Forms.Label; $lblPolicy.AutoSize = $true; $lblPolicy.Anchor = 'Left'; $lblPolicy.Margin = New-Object System.Windows.Forms.Padding(0, 8, 8, 6)
$cboPolicy = New-Object System.Windows.Forms.ComboBox; $cboPolicy.DropDownStyle = 'DropDownList'; $cboPolicy.Width = 360; $cboPolicy.Anchor = 'Left'; $cboPolicy.Margin = New-Object System.Windows.Forms.Padding(0, 4, 10, 4)
$lblSafeBoot = New-Object System.Windows.Forms.Label; $lblSafeBoot.AutoSize = $true; $lblSafeBoot.Anchor = 'Left'; $lblSafeBoot.Margin = New-Object System.Windows.Forms.Padding(0, 8, 8, 6)
$cboSafeBoot = New-Object System.Windows.Forms.ComboBox; $cboSafeBoot.DropDownStyle = 'DropDownList'; $cboSafeBoot.Width = 360; $cboSafeBoot.Anchor = 'Left'; $cboSafeBoot.Margin = New-Object System.Windows.Forms.Padding(0, 4, 10, 4)
$chkTestSign = New-Object System.Windows.Forms.CheckBox; $chkTestSign.AutoSize = $true; $chkTestSign.Anchor = 'Left'; $chkTestSign.Margin = New-Object System.Windows.Forms.Padding(0, 6, 8, 4)
$btnApplyOsAdv = New-Object System.Windows.Forms.Button; $btnApplyOsAdv.Size = New-Object System.Drawing.Size(180, 40); $btnApplyOsAdv.Anchor = 'Right'
$btnApplyOsAdv.Font = New-Object System.Drawing.Font((Get-UiFontName), 9.5, [System.Drawing.FontStyle]::Bold)

$tblOs.Controls.Add($lblOsTarget, 0, 0); $tblOs.Controls.Add($cboOsTarget, 1, 0)
$tblOs.Controls.Add($lblPolicy, 0, 1);   $tblOs.Controls.Add($cboPolicy, 1, 1)
$tblOs.Controls.Add($lblSafeBoot, 0, 2); $tblOs.Controls.Add($cboSafeBoot, 1, 2)
$tblOs.Controls.Add($chkTestSign, 0, 3); $tblOs.SetColumnSpan($chkTestSign, 2)
$tblOs.Controls.Add($btnApplyOsAdv, 2, 0); $tblOs.SetRowSpan($btnApplyOsAdv, 4)

# GroupBox C: Quick Reboot
$grpReboot = New-Object System.Windows.Forms.GroupBox
$grpReboot.Dock = 'Top'; $grpReboot.AutoSize = $true; $grpReboot.AutoSizeMode = 'GrowAndShrink'
$grpReboot.Padding = New-Object System.Windows.Forms.Padding(10, 8, 10, 10)
$flpReboot = New-Object System.Windows.Forms.FlowLayoutPanel
$flpReboot.Dock = 'Top'; $flpReboot.AutoSize = $true; $flpReboot.AutoSizeMode = 'GrowAndShrink'; $flpReboot.WrapContents = $true
[void]$grpReboot.Controls.Add($flpReboot)

$btnRebootUefi = New-TopButton ''; $btnRebootUefi.MinimumSize = New-Object System.Drawing.Size(220, 40)
$btnRebootAdv  = New-TopButton ''; $btnRebootAdv.MinimumSize  = New-Object System.Drawing.Size(240, 40)
$btnRebootNow  = New-TopButton ''; $btnRebootNow.MinimumSize  = New-Object System.Drawing.Size(160, 40)
[void]$flpReboot.Controls.AddRange(@($btnRebootUefi, $btnRebootAdv, $btnRebootNow))

$sp1 = New-Object System.Windows.Forms.Panel; $sp1.Dock = 'Top'; $sp1.Height = 10
$sp2 = New-Object System.Windows.Forms.Panel; $sp2.Dock = 'Top'; $sp2.Height = 10
[void]$pnlAdvScroll.Controls.AddRange(@($grpReboot, $sp2, $grpOsAdv, $sp1, $grpGlobal))

# ===== 分頁 5 (Log) =====
$tabLog = New-Object System.Windows.Forms.TabPage
$tabLog.Padding = New-Object System.Windows.Forms.Padding(8)
[void]$tabs.TabPages.Add($tabLog)

$flpLogTop = New-Object System.Windows.Forms.FlowLayoutPanel
$flpLogTop.Dock = 'Top'; $flpLogTop.Height = 38; $flpLogTop.WrapContents = $false
[void]$tabLog.Controls.Add($flpLogTop)

$btnCopyLog   = New-TopButton ''
$btnClearLog  = New-TopButton ''
$btnExportLog = New-TopButton ''
[void]$flpLogTop.Controls.AddRange(@($btnCopyLog, $btnClearLog, $btnExportLog))

$script:txtLog = New-Object System.Windows.Forms.TextBox
$script:txtLog.Multiline = $true; $script:txtLog.ReadOnly = $true
$script:txtLog.ScrollBars = 'Both'; $script:txtLog.WordWrap = $false
$script:txtLog.Dock = 'Fill'
$script:txtLog.Font = New-Object System.Drawing.Font('Consolas', 9.5)
$script:txtLog.BackColor = [System.Drawing.Color]::FromArgb(250, 250, 250)
[void]$tabLog.Controls.Add($script:txtLog)
$script:txtLog.BringToFront()

# ===== 右鍵快捷選單（含 HitTest 防誤觸） =====
function Copy-IdToClipboard {
    param([string]$Id)
    if ([string]::IsNullOrWhiteSpace($Id)) { return }
    try {
        [System.Windows.Forms.Clipboard]::SetText($Id)
        Update-Status (T 'St_CopiedId' @($Id))
    } catch {
        [void](Show-MsgBox -Text (T 'Msg_ClipFail' @($_.Exception.Message)) -Title (T 'Common_Warn') -Icon Warning)
    }
}

function Jump-ToAllTabById {
    param([string]$Id)
    if ([string]::IsNullOrWhiteSpace($Id)) { return }
    $script:IsUiLoading = $true
    try {
        $cboAllFilter.SelectedIndex = 0
        $txtSearchAll.Text = ''
    } finally {
        $script:IsUiLoading = $false
    }
    Render-AllList -SelectId $Id
    $tabs.SelectedTab = $tabAll
    $lvAll.Focus()
    Show-DetailById $Id
}

foreach ($lv in @($lvMenu, $lvFw, $lvAll)) {
    $lv.Add_MouseDown({
        param($s, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
            $hit = $s.HitTest($e.X, $e.Y)
            if ($null -eq $hit.Item) {
                $s.SelectedItems.Clear()
            } else {
                $hit.Item.Selected = $true
            }
        }
    })
}

$ctxMenu = New-Object System.Windows.Forms.ContextMenuStrip
$miMTopDef = $ctxMenu.Items.Add(''); $miMDef = $ctxMenu.Items.Add(''); $miMSeq = $ctxMenu.Items.Add('')
[void]$ctxMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miMRen = $ctxMenu.Items.Add(''); $miMCopyId = $ctxMenu.Items.Add(''); $miMJump3 = $ctxMenu.Items.Add('')
[void]$ctxMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miMHide = $ctxMenu.Items.Add('')
$lvMenu.ContextMenuStrip = $ctxMenu
$ctxMenu.Add_Opening({ param($s, $e); if ($script:IsBusy -or $lvMenu.SelectedItems.Count -eq 0) { $e.Cancel = $true } })
$miMTopDef.Add_Click({ $btnTopAndDef.PerformClick() })
$miMDef.Add_Click({    $btnSetDefault.PerformClick() })
$miMSeq.Add_Click({    $btnBootSeq.PerformClick() })
$miMRen.Add_Click({    $btnRenameMenu.PerformClick() })
$miMCopyId.Add_Click({ if ($lvMenu.SelectedItems.Count -gt 0) { Copy-IdToClipboard $lvMenu.SelectedItems[0].Tag } })
$miMJump3.Add_Click({  if ($lvMenu.SelectedItems.Count -gt 0) { Jump-ToAllTabById $lvMenu.SelectedItems[0].Tag } })
$miMHide.Add_Click({   $btnHideEntry.PerformClick() })

$ctxFw = New-Object System.Windows.Forms.ContextMenuStrip
$miFTop = $ctxFw.Items.Add(''); $miFBot = $ctxFw.Items.Add(''); $miFSeq = $ctxFw.Items.Add('')
[void]$ctxFw.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miFRen = $ctxFw.Items.Add(''); $miFCopyId = $ctxFw.Items.Add(''); $miFJump3 = $ctxFw.Items.Add('')
[void]$ctxFw.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miFHide = $ctxFw.Items.Add('')
$lvFw.ContextMenuStrip = $ctxFw
$ctxFw.Add_Opening({ param($s, $e); if ($script:IsBusy -or $lvFw.SelectedItems.Count -eq 0) { $e.Cancel = $true } })
$miFTop.Add_Click({    $btnFwTop.PerformClick() })
$miFBot.Add_Click({    $btnFwBottom.PerformClick() })
$miFSeq.Add_Click({    $btnFwSeq.PerformClick() })
$miFRen.Add_Click({    $btnRenameFw.PerformClick() })
$miFCopyId.Add_Click({ if ($lvFw.SelectedItems.Count -gt 0) { Copy-IdToClipboard $lvFw.SelectedItems[0].Tag } })
$miFJump3.Add_Click({  if ($lvFw.SelectedItems.Count -gt 0) { Jump-ToAllTabById $lvFw.SelectedItems[0].Tag } })
$miFHide.Add_Click({   $btnFwHide.PerformClick() })

$ctxAll = New-Object System.Windows.Forms.ContextMenuStrip
$miAAddMenu = $ctxAll.Items.Add(''); $miAAddFw = $ctxAll.Items.Add(''); $miACopy = $ctxAll.Items.Add('')
[void]$ctxAll.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miARen = $ctxAll.Items.Add(''); $miACopyId = $ctxAll.Items.Add('')
[void]$ctxAll.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miADel = $ctxAll.Items.Add(''); $miADel.ForeColor = [System.Drawing.Color]::DarkRed
$lvAll.ContextMenuStrip = $ctxAll
$ctxAll.Add_Opening({
    param($s, $e)
    if ($script:IsBusy -or $lvAll.SelectedItems.Count -eq 0) { $e.Cancel = $true; return }
    $miAAddFw.Enabled = ((-not $script:IsOffline) -and $script:HasUefi)
})
$miAAddMenu.Add_Click({ $btnAddToMenu.PerformClick() })
$miAAddFw.Add_Click({   $btnAddToFw.PerformClick() })
$miACopy.Add_Click({    $btnCopyEntry.PerformClick() })
$miARen.Add_Click({     $btnRenameAll.PerformClick() })
$miACopyId.Add_Click({  if ($lvAll.SelectedItems.Count -gt 0) { Copy-IdToClipboard $lvAll.SelectedItems[0].Tag } })
$miADel.Add_Click({     $btnDeleteEntry.PerformClick() })

# ===== 核心介面更新與即時三語重繪函式 =====
function Update-Status { param([string]$Msg); $lblStatus.Text = $Msg }

function Update-TopBarLayout {
    if ($null -eq $pnlTop -or $pnlTop.IsDisposed) { return }
    $availW = $pnlTop.ClientSize.Width - $pnlTop.Padding.Horizontal - $pnlLang.Width - 6
    if ($availW -lt 200) { $availW = 200 }
    $pref = $flpTopBtns.GetPreferredSize((New-Object System.Drawing.Size($availW, 0)))
    $row1H = [Math]::Max(36, $pref.Height + 2)
    $newTopH = $row1H + $pnlTopRow2.Height + $pnlTop.Padding.Vertical + 4
    if ($pnlTop.Height -ne $newTopH) { $pnlTop.Height = $newTopH }
}

function Test-OrderListsEqual {
    param([System.Collections.ArrayList]$CurrentList, [string[]]$SavedArr)
    if ($CurrentList.Count -ne $SavedArr.Count) { return $false }
    for ($i = 0; $i -lt $CurrentList.Count; $i++) {
        if (-not [string]::Equals([string]$CurrentList[$i], [string]$SavedArr[$i], [StringComparison]::OrdinalIgnoreCase)) {
            return $false
        }
    }
    return $true
}

# [0.12rc N1] 寫入順序前重新列舉並與載入時的 Saved 順序比對，防止覆寫外部工具期間所作的變更
function Test-OrderStillFresh {
    param([ValidateSet('Menu', 'Firmware')][string]$Scope)
    if ($Scope -eq 'Firmware' -and $script:IsOffline) { return $true }
    $mgrId = if ($Scope -eq 'Firmware') { '{fwbootmgr}' } else { '{bootmgr}' }
    $saved = if ($Scope -eq 'Firmware') { @($script:SavedFwOrder) } else { @($script:SavedMenuOrder) }
    $r = Invoke-BcdEdit @('/enum', $mgrId, '/v') -QuietLog
    $fresh = $false
    if ($r.ExitCode -eq 0) {
        $mgrList = @(Parse-BcdText $r.Output)
        if ($mgrList.Count -gt 0 -and (-not $mgrList[0].Unidentified)) {
            $curList = New-Object System.Collections.ArrayList
            foreach ($oid in $mgrList[0].DisplayOrder) { [void]$curList.Add([string]$oid) }
            $fresh = Test-OrderListsEqual $curList $saved
        }
    }
    if (-not $fresh) {
        Add-Log "[StaleOrder] $Scope displayorder changed externally or could not be verified; aborting write and reloading."
        [void](Show-MsgBox -Text (T 'Msg_StaleOrderReload') -Title (T 'Common_Warn') -Icon Warning)
        [void](Load-BcdData)
    }
    return $fresh
}

function Set-DirtyButtonStyle {
    param([System.Windows.Forms.Button]$Btn, [bool]$Dirty, [string]$BaseText)
    if ($Dirty) {
        $Btn.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
        $Btn.ForeColor = [System.Drawing.Color]::White
        $Btn.Text = "$BaseText *"
    } else {
        $Btn.UseVisualStyleBackColor = $true
        $Btn.ForeColor = [System.Drawing.Color]::Black
        $Btn.Text = $BaseText
    }
}

function Update-DirtyButtons {
    # [#23] 內容實質比對：移回原本順序時自動取消 Dirty，未變更時停用套用按鈕
    $script:OrderDirty   = (-not (Test-OrderListsEqual $script:MenuOrder $script:SavedMenuOrder))
    $script:FwOrderDirty = (-not (Test-OrderListsEqual $script:FwOrder $script:SavedFwOrder))

    Set-DirtyButtonStyle $btnSaveOrder   $script:OrderDirty   (T 'Btn_SaveOrder')
    Set-DirtyButtonStyle $btnFwSave      $script:FwOrderDirty (T 'Btn_FwSave')
    Set-DirtyButtonStyle $btnApplyGlobal $script:GlobalDirty  (T 'Adv_ApplyGlobal')
    Set-DirtyButtonStyle $btnApplyOsAdv  $script:OsAdvDirty   (T 'Adv_ApplyOs')

    $btnSaveOrder.Enabled   = ($script:OrderDirty -and $script:LoadStatus -ne 'Failed')
    $btnRevertOrder.Enabled = $script:OrderDirty
    $btnFwSave.Enabled      = ($script:FwOrderDirty -and (-not $script:IsOffline) -and $script:HasUefi)
    $btnFwRevert.Enabled    = $script:FwOrderDirty
}

function Get-SelectedBootLocaleValue {
    $txt = [string]$cboBootLocale.SelectedItem
    if ([string]::IsNullOrWhiteSpace($txt) -or $cboBootLocale.SelectedIndex -le 0) { return '' }
    if ($txt -match '^([A-Za-z]{2,3}-[A-Za-z0-9\-]+)') { return $Matches[1] }
    return $txt.Trim()
}

# [0.12rc #7] 統一 OS 進階選項索引模型：Policy 自訂=2、SafeBoot 自訂/DsRepair=4，Dirty/同步/套用共用
function Get-OsEntryAdvIndices {
    param($Entry)
    $polRaw = ([string]$Entry.BootMenuPolicy).Trim()
    $polIdx = if ([string]::IsNullOrWhiteSpace($polRaw) -or $polRaw -ieq 'Standard') { 0 } elseif ($polRaw -ieq 'Legacy') { 1 } else { 2 }
    $sbRaw = ([string]$Entry.SafeBoot).Trim()
    $sbLow = $sbRaw.ToLower()
    $sba = Test-BcdBoolTrue $Entry.SafeBootAlternateShell
    $sbIdx = if ([string]::IsNullOrWhiteSpace($sbRaw) -and (-not $sba)) { 0 }
             elseif ($sbLow -eq 'minimal' -and $sba) { 3 }
             elseif ($sbLow -eq 'minimal') { 1 }
             elseif ($sbLow -eq 'network' -and (-not $sba)) { 2 }
             else { 4 }
    return [PSCustomObject]@{ PolicyIndex = $polIdx; SafeBootIndex = $sbIdx; PolicyRaw = $polRaw; SafeBootRaw = $sbRaw; SafeBootAltShell = $sba }
}

function Update-AdvDirtyFlags {
    if ($script:IsUiLoading) { return }
    $dispTo = [Math]::Min($script:Timeout, [int]$numTimeout.Maximum)
    $toChanged = ($chkNoTimeout.Checked -ne $script:TimeoutInfinite) -or ((-not $chkNoTimeout.Checked) -and ([int]$numTimeout.Value -ne $dispTo))
    $locChanged = ((Get-SelectedBootLocaleValue) -ine $script:BootMgrLocale)
    $script:GlobalDirty = ($toChanged -or $locChanged -or ($chkDispMenu.Checked -ne $script:DispBootMenu))

    $sel = $cboOsTarget.SelectedItem
    if ($null -ne $sel -and $script:Entries.ContainsKey($sel.Id)) {
        $e = $script:Entries[$sel.Id]
        $advIdx = Get-OsEntryAdvIndices $e
        $curPolicyIdx = $advIdx.PolicyIndex
        $curSbIdx = $advIdx.SafeBootIndex
        $curTs = Test-BcdBoolTrue $e.TestSigning
        $script:OsAdvDirty = (($cboPolicy.SelectedIndex -ne $curPolicyIdx) -or ($cboSafeBoot.SelectedIndex -ne $curSbIdx) -or ($chkTestSign.Checked -ne $curTs))
    } else {
        $script:OsAdvDirty = $false
    }
    Update-DirtyButtons
}

function Apply-RowStyle {
    param($Item, [string]$Id, $Diag, [bool]$IsBootSeq)
    if ($Diag.Level -eq 'Error') {
        $Item.BackColor = [System.Drawing.Color]::FromArgb(255, 235, 238); $Item.ForeColor = [System.Drawing.Color]::DarkRed
    } elseif ($Diag.Level -eq 'Warn') {
        $Item.BackColor = [System.Drawing.Color]::FromArgb(255, 243, 224); $Item.ForeColor = [System.Drawing.Color]::FromArgb(165, 80, 0)
    } elseif ($Diag.Level -eq 'NotChecked') {
        $Item.ForeColor = [System.Drawing.Color]::FromArgb(75, 85, 99)
    } elseif ($Id -eq $script:CurrentId -and (-not $script:IsOffline)) {
        $Item.BackColor = [System.Drawing.Color]::FromArgb(232, 245, 233)
    }
    if ($IsBootSeq -and ($Diag.Level -in @('Ok', 'NotChecked'))) { $Item.ForeColor = [System.Drawing.Color]::FromArgb(13, 71, 161) }
}

function Show-DetailById {
    param([string]$Id)
    if ([string]::IsNullOrWhiteSpace($Id)) { $txtDetail.Text = ''; return }
    if ($script:Entries.ContainsKey($Id)) {
        $e = $script:Entries[$Id]
        $prefix = ''
        if ($e.UnicodePatched) { $prefix += (T 'Detail_UnicodeName' @($e.Description)) + "`r`n" }
        if (-not $script:IsOffline -and $e.Device -match '(?i)^partition=([A-Za-z]:)$') {
            $dk = $Matches[1].ToUpper()
            if ($script:DriveDiskMap.ContainsKey($dk)) { $prefix += (T 'Detail_PhysDisk' @($dk, $script:DriveDiskMap[$dk])) + "`r`n" }
        }
        if ($prefix) { $prefix += "--------------------------------------------------`r`n" }
        $txtDetail.Text = $prefix + [string]$e.RawText
    } else {
        $txtDetail.Text = T 'Detail_Orphan' @($Id)
    }
}

function Sync-DetailForActiveTab {
    $tab = $tabs.SelectedTab
    if ($tab -eq $tabMenu)     { Show-DetailById $(if ($lvMenu.SelectedItems.Count -gt 0) { $lvMenu.SelectedItems[0].Tag } else { '' }) }
    elseif ($tab -eq $tabFw)   { Show-DetailById $(if ($lvFw.SelectedItems.Count -gt 0)   { $lvFw.SelectedItems[0].Tag }   else { '' }) }
    elseif ($tab -eq $tabAll)  { Show-DetailById $(if ($lvAll.SelectedItems.Count -gt 0)  { $lvAll.SelectedItems[0].Tag }  else { '' }) }
    elseif ($tab -eq $tabAdv)  { $sel = $cboOsTarget.SelectedItem; Show-DetailById $(if ($null -ne $sel) { $sel.Id } else { '' }) }
    else                       { Show-DetailById '' }
}

function Select-ListViewByTag {
    param([System.Windows.Forms.ListView]$Lv, [string]$TargetId)
    if ([string]::IsNullOrWhiteSpace($TargetId)) { return }
    foreach ($it in $Lv.Items) {
        if ([string]$it.Tag -eq $TargetId) { $it.Selected = $true; $it.Focused = $true; $it.EnsureVisible(); return }
    }
}

function Render-MenuList {
    param([int]$SelectIndex = -1, [string]$SelectId = '')
    $lvMenu.BeginUpdate()
    try {
        $lvMenu.Items.Clear()
        for ($i = 0; $i -lt $script:MenuOrder.Count; $i++) {
            $id = [string]$script:MenuOrder[$i]
            $entry = if ($script:Entries.ContainsKey($id)) { $script:Entries[$id] } else { $null }
            $diag = Get-EntryDiagnosis $id
            $desc = if ($entry) { Get-EntryDisplayName $entry } else { T 'Tag_OrphanItem' }
            $loc  = Format-LocationLabel $entry

            $tags = @()
            if ($id -eq $script:DefaultId) { $tags += T 'Tag_Default' }
            if ($id -eq $script:CurrentId -and (-not $script:IsOffline)) { $tags += T 'Tag_Current' }
            if ($id -eq $script:BootSeqId) { $tags += T 'Tag_NextBoot' }

            $item = New-Object System.Windows.Forms.ListViewItem([string]($i + 1))
            [void]$item.SubItems.Add([string]($tags -join ' / '))
            [void]$item.SubItems.Add([string]$desc)
            [void]$item.SubItems.Add([string]$diag.Text)
            [void]$item.SubItems.Add([string]$loc)
            [void]$item.SubItems.Add([string]$id)
            $item.Tag = $id
            Apply-RowStyle -Item $item -Id $id -Diag $diag -IsBootSeq ($id -eq $script:BootSeqId)
            [void]$lvMenu.Items.Add($item)
        }
    } finally {
        $lvMenu.EndUpdate()
    }
    Update-DirtyButtons
    if ($SelectIndex -ge 0 -and $SelectIndex -lt $lvMenu.Items.Count) {
        $lvMenu.Items[$SelectIndex].Selected = $true; $lvMenu.Items[$SelectIndex].Focused = $true; $lvMenu.Items[$SelectIndex].EnsureVisible()
    } elseif ($SelectId) { Select-ListViewByTag -Lv $lvMenu -TargetId $SelectId }
}

function Render-FwList {
    param([int]$SelectIndex = -1, [string]$SelectId = '')
    $lvFw.BeginUpdate()
    try {
        $lvFw.Items.Clear()
        $canUseFw = (-not $script:IsOffline) -and $script:HasUefi
        foreach ($ctrl in @($btnFwTop, $btnFwUp, $btnFwDown, $btnFwBottom, $btnFwSeq, $btnFwClearSeq, $btnRenameFw, $btnFwHide)) { $ctrl.Enabled = $canUseFw }
        $btnAddToFw.Enabled = $canUseFw

        if ($canUseFw) {
            for ($i = 0; $i -lt $script:FwOrder.Count; $i++) {
                $id = [string]$script:FwOrder[$i]
                $entry = if ($script:Entries.ContainsKey($id)) { $script:Entries[$id] } else { $null }
                $diag = Get-EntryDiagnosis $id
                $desc = if ($entry) { Get-EntryDisplayName $entry } else { T 'Tag_OrphanFw' }
                $loc  = Format-LocationLabel $entry

                $tags = @()
                if ($i -eq 0) { $tags += T 'Tag_First' }
                if ($id -eq $script:BootMgrId) { $tags += T 'Tag_WinMgr' }
                elseif ($null -ne $entry -and $script:BootMgrDevice -and ((Normalize-DeviceIdentity $entry.Device) -eq (Normalize-DeviceIdentity $script:BootMgrDevice))) { $tags += T 'Tag_CurEfi' }
                if ($id -eq $script:FwBootSeqId) { $tags += T 'Tag_NextBoot' }

                $item = New-Object System.Windows.Forms.ListViewItem([string]($i + 1))
                [void]$item.SubItems.Add([string]($tags -join ' / '))
                [void]$item.SubItems.Add([string]$desc)
                [void]$item.SubItems.Add([string]$diag.Text)
                [void]$item.SubItems.Add([string]$loc)
                [void]$item.SubItems.Add([string]$id)
                $item.Tag = $id
                Apply-RowStyle -Item $item -Id $id -Diag $diag -IsBootSeq ($id -eq $script:FwBootSeqId)
                [void]$lvFw.Items.Add($item)
            }
        }
    } finally {
        $lvFw.EndUpdate()
    }
    Update-DirtyButtons
    if ($SelectIndex -ge 0 -and $SelectIndex -lt $lvFw.Items.Count) {
        $lvFw.Items[$SelectIndex].Selected = $true; $lvFw.Items[$SelectIndex].Focused = $true; $lvFw.Items[$SelectIndex].EnsureVisible()
    } elseif ($SelectId) { Select-ListViewByTag -Lv $lvFw -TargetId $SelectId }
}

function Render-AllList {
    param([string]$SelectId = '')
    $lvAll.BeginUpdate()
    try {
        $lvAll.Items.Clear()
        $filterIdx = $cboAllFilter.SelectedIndex; if ($filterIdx -lt 0) { $filterIdx = 0 }
        $kw = $txtSearchAll.Text.Trim()
        $shownIds = @{}

        foreach ($e in $script:EntryList) {
            $eid = [string]$e.Id; $shownIds[$eid] = $true
            $idxMenu = $script:MenuOrder.IndexOf($eid)
            $idxFw   = $script:FwOrder.IndexOf($eid)
            $isProt  = ($script:ProtectedIds -contains $eid)
            $isWinRe = ($e.IsWinRe -or $script:WinReRefIds.ContainsKey($eid))
            $isHib   = ($e.IsResume -or $script:HibernateRefIds.ContainsKey($eid))
            $diag    = Get-EntryDiagnosis $eid

            $pass = $true
            switch ($filterIdx) {
                1 { $pass = ($diag.Level -in @('Warn', 'Error')) }
                2 { $pass = ($idxMenu -lt 0 -and $idxFw -lt 0 -and (-not $isProt) -and (-not $isWinRe) -and (-not $isHib)) }
                3 { $pass = $e.IsOsLoader }
                4 { $pass = ($e.IsFirmwareApp -or $idxFw -ge 0) }
            }
            if (-not $pass) { continue }

            $desc = Get-EntryDisplayName $e
            $loc  = Format-LocationLabel $e
            if ($kw) {
                $hay = "$desc $($e.Type) $loc $eid $($diag.Text)"
                if ($hay.IndexOf($kw, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
            }

            $states = @()
            if ($idxMenu -ge 0) { $states += (T 'Tag_MenuIdx' @($idxMenu + 1)) }
            if ($idxFw -ge 0)   { $states += (T 'Tag_FwIdx' @($idxFw + 1)) }
            if ($states.Count -eq 0) {
                if ($isProt)     { $states += T 'Tag_SysReserved' }
                elseif ($isWinRe){ $states += T 'Tag_WinRe' }
                elseif ($isHib)  { $states += T 'Tag_Hibernate' }
                else             { $states += T 'Tag_NotInMenu' }
            }

            $item = New-Object System.Windows.Forms.ListViewItem([string]($states -join ' / '))
            [void]$item.SubItems.Add([string]$diag.Text)
            [void]$item.SubItems.Add([string]$desc)
            [void]$item.SubItems.Add([string]$e.Type)
            [void]$item.SubItems.Add([string]$loc)
            [void]$item.SubItems.Add([string]$eid)
            $item.Tag = $eid

            if ($diag.Level -ne 'Ok' -or ($eid -eq $script:CurrentId -and (-not $script:IsOffline))) {
                Apply-RowStyle -Item $item -Id $eid -Diag $diag -IsBootSeq $false
            } elseif ($idxMenu -lt 0 -and $idxFw -lt 0 -and (-not $isProt) -and (-not $isWinRe) -and (-not $isHib)) {
                $item.ForeColor = [System.Drawing.Color]::DimGray
            }
            [void]$lvAll.Items.Add($item)
        }

        if ($filterIdx -in @(0, 1)) {
            $residualIds = New-Object System.Collections.ArrayList
            foreach ($mid in $script:MenuOrder) { if (-not $shownIds.ContainsKey($mid)) { $shownIds[$mid] = $true; [void]$residualIds.Add([string]$mid) } }
            foreach ($fid in $script:FwOrder)   { if (-not $shownIds.ContainsKey($fid)) { $shownIds[$fid] = $true; [void]$residualIds.Add([string]$fid) } }

            foreach ($rid in $residualIds) {
                $diag = Get-EntryDiagnosis $rid
                $orpName = T 'Tag_OrphanItem'; $orpType = T 'Tag_OrphanType'
                if ($kw -and ("$orpName $orpType $rid $($diag.Text)").IndexOf($kw, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
                $idxMenu = $script:MenuOrder.IndexOf($rid); $idxFw = $script:FwOrder.IndexOf($rid)
                $states = @()
                if ($idxMenu -ge 0) { $states += (T 'Tag_MenuIdx' @($idxMenu + 1)) }
                if ($idxFw -ge 0)   { $states += (T 'Tag_FwIdx' @($idxFw + 1)) }

                $item = New-Object System.Windows.Forms.ListViewItem([string]($states -join ' / '))
                [void]$item.SubItems.Add([string]$diag.Text)
                [void]$item.SubItems.Add([string]$orpName)
                [void]$item.SubItems.Add([string]$orpType)
                [void]$item.SubItems.Add('')
                [void]$item.SubItems.Add([string]$rid)
                $item.Tag = $rid
                Apply-RowStyle -Item $item -Id $rid -Diag $diag -IsBootSeq $false
                [void]$lvAll.Items.Add($item)
            }
        }
    } finally {
        $lvAll.EndUpdate()
    }
    if ($SelectId) { Select-ListViewByTag -Lv $lvAll -TargetId $SelectId }
}

function Populate-BootLocaleCombo {
    param([string]$CurrentLocale)
    $cboBootLocale.Items.Clear()
    $presets = @(
        (T 'Adv_LocaleUnset'),
        'zh-HK (繁體中文 - 香港)',
        'zh-TW (繁體中文 - 台灣)',
        'zh-CN (简体中文)',
        'en-US (English - US)'
    )
    foreach ($p in $presets) { [void]$cboBootLocale.Items.Add($p) }
    $selIdx = 0
    if (-not [string]::IsNullOrWhiteSpace($CurrentLocale)) {
        $found = -1
        for ($i = 1; $i -lt $cboBootLocale.Items.Count; $i++) {
            # [#24] 提取第一個空白前的完整語系代碼精確比對，避免 zh 誤配 zh-HK
            $itemCode = ([string]$cboBootLocale.Items[$i] -split '\s+', 2)[0]
            if ([string]::Equals($itemCode, $CurrentLocale.Trim(), [StringComparison]::OrdinalIgnoreCase)) { $found = $i; break }
        }
        $selIdx = if ($found -ge 0) { $found } else { $cboBootLocale.Items.Add($CurrentLocale.Trim()) }
    }
    $cboBootLocale.SelectedIndex = $selIdx
}

function Sync-OsAdvControls {
    $script:IsUiLoading = $true
    try {
        # 重建標準選項（保留可能加入的自訂值前先重置為 4 個標準項）
        while ($cboPolicy.Items.Count -gt 2)   { $cboPolicy.Items.RemoveAt($cboPolicy.Items.Count - 1) }
        while ($cboSafeBoot.Items.Count -gt 4) { $cboSafeBoot.Items.RemoveAt($cboSafeBoot.Items.Count - 1) }

        $sel = $cboOsTarget.SelectedItem
        if ($null -eq $sel -or (-not $script:Entries.ContainsKey($sel.Id))) {
            $cboPolicy.SelectedIndex = -1; $cboSafeBoot.SelectedIndex = -1; $chkTestSign.Checked = $false
            $cboPolicy.Enabled = $false; $cboSafeBoot.Enabled = $false; $chkTestSign.Enabled = $false; $btnApplyOsAdv.Enabled = $false
            $script:LastOsTargetId = ''; $script:OsAdvDirty = $false
            return
        }
        $e = $script:Entries[$sel.Id]
        $canEditOs = (-not $e.Unidentified) -and (-not $e.PartialParse)
        $cboPolicy.Enabled = $canEditOs; $cboSafeBoot.Enabled = $canEditOs; $chkTestSign.Enabled = $canEditOs; $btnApplyOsAdv.Enabled = $canEditOs
        $script:LastOsTargetId = $sel.Id

        # [#23 + 0.12rc #7] 自訂 BootMenuPolicy / SafeBoot 值保留顯示原值，索引與 Dirty/套用共用同一模型
        $advIdx = Get-OsEntryAdvIndices $e
        if ($advIdx.PolicyIndex -eq 2) {
            $cboPolicy.SelectedIndex = $cboPolicy.Items.Add($advIdx.PolicyRaw)
        } else {
            $cboPolicy.SelectedIndex = $advIdx.PolicyIndex
        }
        if ($advIdx.SafeBootIndex -eq 4) {
            $sbLabel = if ([string]::IsNullOrWhiteSpace($advIdx.SafeBootRaw)) { 'safebootalternateshell=Yes' } elseif ($advIdx.SafeBootAltShell -and $advIdx.SafeBootRaw.ToLower() -ne 'minimal') { "$($advIdx.SafeBootRaw) + AlternateShell" } else { $advIdx.SafeBootRaw }
            $cboSafeBoot.SelectedIndex = $cboSafeBoot.Items.Add($sbLabel)
        } else {
            $cboSafeBoot.SelectedIndex = $advIdx.SafeBootIndex
        }

        $chkTestSign.Checked = Test-BcdBoolTrue $e.TestSigning
        $script:OsAdvDirty = $false
    } finally {
        $script:IsUiLoading = $false
        Update-DirtyButtons
    }
    if ($tabs.SelectedTab -eq $tabAdv -and $null -ne $cboOsTarget.SelectedItem) { Show-DetailById $cboOsTarget.SelectedItem.Id }
}

function Populate-OsTargetCombo {
    param([string]$KeepId = '', [switch]$SkipSync)
    $script:IsUiLoading = $true
    try {
        $cboOsTarget.Items.Clear()
        $targetIdx = -1; $i = 0
        foreach ($e in $script:EntryList) {
            if ($e.IsOsLoader -and (-not $e.Unidentified)) {
                $tag = ''
                if ($e.Id -eq $script:DefaultId) { $tag += (T 'Tag_ComboDef') }
                if ($e.Id -eq $script:CurrentId -and (-not $script:IsOffline)) { $tag += (T 'Tag_ComboCur') }
                $lbl = "$(if ($tag) { "$tag " } else { '' })$(Get-EntryDisplayName $e) — $($e.Id)"
                [void]$cboOsTarget.Items.Add([PSCustomObject]@{ Id = $e.Id; Label = $lbl })
                if ($KeepId -and $e.Id -eq $KeepId) { $targetIdx = $i }
                elseif ($targetIdx -lt 0 -and $e.Id -eq $script:DefaultId) { $targetIdx = $i }
                elseif ($targetIdx -lt 0 -and $e.Id -eq $script:CurrentId) { $targetIdx = $i }
                $i++
            }
        }
        if ($cboOsTarget.Items.Count -gt 0) {
            if ($targetIdx -lt 0) { $targetIdx = 0 }
            $cboOsTarget.SelectedIndex = $targetIdx
        }
    } finally {
        $script:IsUiLoading = $false
    }
    if (-not $SkipSync) { Sync-OsAdvControls }
}

function Update-ModeBanner {
    $adminTag = T 'Boot_AdminTag'
    $peTag    = if ($script:IsWinPE) { T 'Top_ModeWinPeTag' } else { '' }
    $baseTitle = "$(T 'Boot_Title') v$($script:AppVersion)"
    if ($script:IsOffline) {
        $lblMode.Text = (T 'Top_ModeOffline' @($script:StorePath)) + $peTag
        $toolTip.SetToolTip($lblMode, $script:StorePath)
        $lblMode.ForeColor = [System.Drawing.Color]::FromArgb(191, 54, 12)
        $btnLiveStore.Enabled = $true
        $form.Text = "$baseTitle $(T 'Boot_OfflineTag')$peTag $adminTag"
    } else {
        $blTag = if ($script:BitLockerOn) { T 'Top_ModeBlTag' } else { '' }
        $lblMode.Text = (T 'Top_ModeLive' @($blTag)) + $peTag
        $toolTip.SetToolTip($lblMode, (T 'Top_ModeLiveTip'))
        $lblMode.ForeColor = if ($script:BitLockerOn) { [System.Drawing.Color]::FromArgb(165, 80, 0) } else { [System.Drawing.Color]::FromArgb(27, 94, 32) }
        $btnLiveStore.Enabled = $false
        $form.Text = "$baseTitle$peTag $adminTag"
    }
    $hasShutdown = (-not [string]::IsNullOrWhiteSpace($script:ShutdownExe))
    $hasWpeUtil  = (-not [string]::IsNullOrWhiteSpace($script:WpeUtilExe))
    $btnRebootUefi.Enabled = $hasShutdown
    # [0.12rc N4] WinPE 的 shutdown /o 不是已安裝系統的進階啟動，停用此按鈕
    $btnRebootAdv.Enabled  = ($hasShutdown -and (-not $script:IsWinPE))
    $btnRebootNow.Enabled  = ($hasShutdown -or ($script:IsWinPE -and $hasWpeUtil))
}

# [0.12rc #7] 載入失敗時停用分頁 4 全域與 OS 進階控制，避免以過期/空白狀態寫入
function Disable-AdvControlsOnLoadFail {
    if ($script:HasLoadedOnce) { return }
    try {
        $numTimeout.Enabled = $false; $chkNoTimeout.Enabled = $false; $cboBootLocale.Enabled = $false
        $chkDispMenu.Enabled = $false; $btnApplyGlobal.Enabled = $false
        $cboPolicy.Enabled = $false; $cboSafeBoot.Enabled = $false; $chkTestSign.Enabled = $false; $btnApplyOsAdv.Enabled = $false
    } catch {}
}

function Get-WarnCount {
    $cnt = 0; $seen = @{}
    foreach ($e in $script:EntryList) { $seen[$e.Id] = $true; if ((Get-EntryDiagnosis $e.Id).Level -in @('Warn', 'Error')) { $cnt++ } }
    foreach ($id in ($script:MenuOrder + $script:FwOrder)) { if (-not $seen.ContainsKey($id)) { $seen[$id] = $true; $cnt++ } }
    return $cnt
}

function Set-UiLanguage {
    param([string]$NewLang, [switch]$Persist, [switch]$RerenderLists)
    if ($NewLang -notin @('en', 'tc', 'sc')) { $NewLang = 'en' }
    $script:Lang = $NewLang
    if ($Persist) { Save-LangPref $NewLang }

    $script:IsUiLoading = $true
    try {
        $fn = Get-UiFontName
        $newFormFont = New-Object System.Drawing.Font($fn, 9.5)
        $newBoldFont = New-Object System.Drawing.Font($fn, 9.5, [System.Drawing.FontStyle]::Bold)
        $newModeFont = New-Object System.Drawing.Font($fn, 9, [System.Drawing.FontStyle]::Bold)

        $form.Font = $newFormFont
        $lblMode.Font = $newModeFont
        foreach ($b in @($btnTopAndDef, $btnSaveOrder, $btnFwSave, $btnApplyGlobal, $btnApplyOsAdv)) { $b.Font = $newBoldFont }

        foreach ($oldF in @($script:UiFonts.ToArray())) {
            try { $oldF.Dispose() } catch {}
        }
        $script:UiFonts.Clear()
        [void]$script:UiFonts.Add($newFormFont)
        [void]$script:UiFonts.Add($newBoldFont)
        [void]$script:UiFonts.Add($newModeFont)

        $cboLang.SelectedIndex = switch ($NewLang) { 'en' { 0 } 'tc' { 1 } 'sc' { 2 } default { 0 } }

        # 頂部工具列
        $btnRefresh.Text     = T 'Top_Refresh'
        $btnBackup.Text      = T 'Top_Backup'
        $btnRestore.Text     = T 'Top_Restore'
        $btnRestoreAuto.Text = T 'Top_RestoreAuto'
        $btnAutoBakDir.Text  = T 'Top_AutoBakDir'
        $btnOpenStore.Text   = T 'Top_OpenStore'
        $btnLiveStore.Text   = T 'Top_LiveStore'
        $btnExportRpt.Text   = T 'Top_ExportRpt'
        $toolTip.SetToolTip($btnRestoreAuto, (T 'Top_TipRestoreAuto' @($script:AutoBackupDir)))
        $toolTip.SetToolTip($btnAutoBakDir,  (T 'Top_TipAutoBakDir'  @($script:AutoBackupDir)))
        $lblLegend.Text = T 'Top_Legend'
        Update-ModeBanner

        # 分頁與群組標題
        $tabMenu.Text   = T 'Tab_Menu'
        $tabFw.Text     = T 'Tab_Fw'
        $tabAll.Text    = T 'Tab_All'
        $tabAdv.Text    = T 'Tab_Adv'
        $tabLog.Text    = T 'Tab_Log'
        $grpDetail.Text = T 'Grp_Detail'

        # 欄標頭
        $lvMenu.Columns[0].Text = T 'Col_Num';      $lvMenu.Columns[1].Text = T 'Col_Tag';  $lvMenu.Columns[2].Text = T 'Col_MenuName'
        $lvMenu.Columns[3].Text = T 'Col_Diag';     $lvMenu.Columns[4].Text = T 'Col_Loc';  $lvMenu.Columns[5].Text = T 'Col_Guid'
        $lvFw.Columns[0].Text   = T 'Col_Num';      $lvFw.Columns[1].Text   = T 'Col_Tag';  $lvFw.Columns[2].Text   = T 'Col_FwName'
        $lvFw.Columns[3].Text   = T 'Col_Diag';     $lvFw.Columns[4].Text   = T 'Col_Loc';  $lvFw.Columns[5].Text   = T 'Col_Guid'
        $lvAll.Columns[0].Text  = T 'Col_State';    $lvAll.Columns[1].Text  = T 'Col_Diag'; $lvAll.Columns[2].Text  = T 'Col_Desc'
        $lvAll.Columns[3].Text  = T 'Col_Type';     $lvAll.Columns[4].Text  = T 'Col_Loc';  $lvAll.Columns[5].Text  = T 'Col_Guid'

        # 側邊按鈕與說明
        $btnTopAndDef.Text    = T 'Btn_TopAndDef'
        $btnMoveTop.Text      = T 'Btn_MoveTop';    $btnFwTop.Text      = T 'Btn_MoveTop'
        $btnMoveUp.Text       = T 'Btn_MoveUp';     $btnFwUp.Text       = T 'Btn_MoveUp'
        $btnMoveDown.Text     = T 'Btn_MoveDown';   $btnFwDown.Text     = T 'Btn_MoveDown'
        $btnMoveBottom.Text   = T 'Btn_MoveBottom'; $btnFwBottom.Text   = T 'Btn_MoveBottom'
        $btnRevertOrder.Text  = T 'Btn_Revert';     $btnFwRevert.Text   = T 'Btn_Revert'
        $btnSetDefault.Text   = T 'Btn_SetDefault'
        $btnBootSeq.Text      = T 'Btn_BootSeq'
        $btnClearBootSeq.Text = T 'Btn_ClearBootSeq'
        $btnFwSeq.Text        = T 'Btn_FwSeq'
        $btnFwClearSeq.Text   = T 'Btn_FwClearSeq'
        $btnRenameMenu.Text   = T 'Btn_Rename';     $btnRenameFw.Text = T 'Btn_Rename'; $btnRenameAll.Text = T 'Btn_Rename'
        $btnHideEntry.Text    = T 'Btn_HideMenu'
        $btnFwHide.Text       = T 'Btn_FwHide'
        $btnAddToMenu.Text    = T 'Btn_AddToMenu'
        $btnAddToFw.Text      = T 'Btn_AddToFw'
        $btnCopyEntry.Text    = T 'Btn_CopyEntry'
        $btnDeleteEntry.Text  = T 'Btn_DeleteEntry'
        $lblFwNote.Text       = T 'Lbl_FwNote'
        $lblSafeNote.Text     = T 'Lbl_SafeNote'

        # 分頁 3 篩選（保留原 SelectedIndex）
        $lblFilterMode.Text  = T 'Lbl_FilterMode'
        $lblSearchAll.Text   = T 'Lbl_Search'
        $btnClearSearch.Text = T 'Btn_Clear'
        $oldFlt = $cboAllFilter.SelectedIndex; if ($oldFlt -lt 0) { $oldFlt = 0 }
        $cboAllFilter.Items.Clear()
        [void]$cboAllFilter.Items.AddRange(@((T 'Filter_All'), (T 'Filter_Issues'), (T 'Filter_Hidden'), (T 'Filter_Os'), (T 'Filter_Fw')))
        $cboAllFilter.SelectedIndex = [Math]::Min($oldFlt, $cboAllFilter.Items.Count - 1)

        # 分頁 4
        $grpGlobal.Text     = T 'Adv_GrpGlobal'
        $lblTimeout.Text    = T 'Adv_Timeout'
        $chkNoTimeout.Text  = T 'Adv_NoTimeout'
        $lblBootLocale.Text = T 'Adv_Locale'
        $lblLocaleHint.Text = T 'Adv_LocaleHint'
        $chkDispMenu.Text   = T 'Adv_DispMenu'
        $curLocSel = Get-SelectedBootLocaleValue
        Populate-BootLocaleCombo -CurrentLocale $(if ($cboBootLocale.Items.Count -gt 0) { $curLocSel } else { $script:BootMgrLocale })

        $grpOsAdv.Text     = T 'Adv_GrpOs'
        $lblOsTarget.Text  = T 'Adv_OsTarget'
        $lblPolicy.Text    = T 'Adv_Policy'
        $lblSafeBoot.Text  = T 'Adv_SafeBoot'
        $chkTestSign.Text  = T 'Adv_TestSign'
        # [0.12rc #7] 切換語言時保留自訂 Policy/SafeBoot 項目與 -1（無目標）狀態，不可鉗制成 Legacy/Minimal
        $oldPol = $cboPolicy.SelectedIndex
        $oldPolCustom = if ($oldPol -ge 2) { [string]$cboPolicy.Items[$oldPol] } else { '' }
        $cboPolicy.Items.Clear()
        [void]$cboPolicy.Items.AddRange(@((T 'Adv_PolicyStd'), (T 'Adv_PolicyLeg')))
        if ($oldPolCustom) { [void]$cboPolicy.Items.Add($oldPolCustom) }
        $cboPolicy.SelectedIndex = if ($oldPol -lt 0) { -1 } else { [Math]::Min($oldPol, $cboPolicy.Items.Count - 1) }

        $oldSb = $cboSafeBoot.SelectedIndex
        $oldSbCustom = if ($oldSb -ge 4) { [string]$cboSafeBoot.Items[$oldSb] } else { '' }
        $cboSafeBoot.Items.Clear()
        [void]$cboSafeBoot.Items.AddRange(@((T 'Adv_SbOff'), (T 'Adv_SbMin'), (T 'Adv_SbNet'), (T 'Adv_SbCmd')))
        if ($oldSbCustom) { [void]$cboSafeBoot.Items.Add($oldSbCustom) }
        $cboSafeBoot.SelectedIndex = if ($oldSb -lt 0) { -1 } else { [Math]::Min($oldSb, $cboSafeBoot.Items.Count - 1) }

        $grpReboot.Text     = T 'Adv_GrpReboot'
        $btnRebootUefi.Text = T 'Adv_RebootUefi'
        $btnRebootAdv.Text  = T 'Adv_RebootAdv'
        $btnRebootNow.Text  = T 'Adv_RebootNow'

        # 分頁 5
        $btnCopyLog.Text   = T 'Btn_CopyLog'
        $btnClearLog.Text  = T 'Btn_ClearLog'
        $btnExportLog.Text = T 'Btn_ExportLog'

        # 右鍵選單
        $miMTopDef.Text = T 'Btn_TopAndDef'; $miMDef.Text = T 'Btn_SetDefault'; $miMSeq.Text = T 'Btn_BootSeq'
        $miMRen.Text = T 'Btn_Rename'; $miMCopyId.Text = T 'Ctx_CopyGuid'; $miMJump3.Text = T 'Ctx_JumpTab3'; $miMHide.Text = T 'Btn_HideMenu'
        $miFTop.Text = T 'Btn_MoveTop'; $miFBot.Text = T 'Btn_MoveBottom'; $miFSeq.Text = T 'Btn_FwSeq'
        $miFRen.Text = T 'Btn_Rename'; $miFCopyId.Text = T 'Ctx_CopyGuid'; $miFJump3.Text = T 'Ctx_JumpTab3'; $miFHide.Text = T 'Btn_FwHide'
        $miAAddMenu.Text = T 'Btn_AddToMenu'; $miAAddFw.Text = T 'Btn_AddToFw'; $miACopy.Text = T 'Btn_CopyEntry'
        $miARen.Text = T 'Btn_Rename'; $miACopyId.Text = T 'Ctx_CopyGuid'; $miADel.Text = T 'Btn_DeleteEntry'

        Update-DirtyButtons
        Update-TopBarLayout
    } finally {
        $script:IsUiLoading = $false
    }

    if ($RerenderLists) {
        $selM = if ($lvMenu.SelectedItems.Count -gt 0) { [string]$lvMenu.SelectedItems[0].Tag } else { '' }
        $selF = if ($lvFw.SelectedItems.Count -gt 0)   { [string]$lvFw.SelectedItems[0].Tag }   else { '' }
        $selA = if ($lvAll.SelectedItems.Count -gt 0)  { [string]$lvAll.SelectedItems[0].Tag }  else { '' }
        $selOs = if ($null -ne $cboOsTarget.SelectedItem) { [string]$cboOsTarget.SelectedItem.Id } else { '' }
        Render-MenuList -SelectId $selM
        Render-FwList   -SelectId $selF
        Render-AllList  -SelectId $selA
        Populate-OsTargetCombo -KeepId $selOs -SkipSync
        Sync-DetailForActiveTab
        Update-Status (T 'Status_Loaded' @($script:MenuOrder.Count, $script:FwOrder.Count, $script:EntryList.Count, (Get-WarnCount)))
    }
}

# [#7, #8, #18] 交易式載入：先載入暫存容器，確認成功後才提交全域狀態
function Load-BcdData {
    param([string]$KeepOsId = '', [string]$SelectMenuId = '', [string]$SelectAllId = '', [switch]$RebuildDiskMap, [switch]$PreserveGlobalUi, [switch]$PreserveOsUi)
    try {
        if ($script:IsOffline -and ([string]::IsNullOrWhiteSpace($script:StorePath) -or (-not [System.IO.File]::Exists($script:StorePath)))) {
            $script:LoadStatus = 'Failed'
            Disable-AdvControlsOnLoadFail
            Update-Status (T 'Status_LoadFail')
            [void](Show-MsgBox -Text (T 'Msg_OfflineNoPath') -Title (T 'Common_Error') -Icon Error)
            return $false
        }

        $prevMenuId = if ($SelectMenuId) { $SelectMenuId } elseif ($lvMenu.SelectedItems.Count -gt 0) { [string]$lvMenu.SelectedItems[0].Tag } else { '' }
        $prevFwId   = if ($lvFw.SelectedItems.Count -gt 0)   { [string]$lvFw.SelectedItems[0].Tag }   else { '' }
        $prevAllId  = if ($SelectAllId)  { $SelectAllId }  elseif ($lvAll.SelectedItems.Count -gt 0)  { [string]$lvAll.SelectedItems[0].Tag }  else { '' }

        $tmpEntries      = @{}
        $tmpEntryList    = New-Object System.Collections.ArrayList
        $tmpMenuOrder    = New-Object System.Collections.ArrayList
        $tmpFwOrder      = New-Object System.Collections.ArrayList
        $tmpWinReRefs    = @{}
        $tmpHiberRefs    = @{}
        $tmpBootMgrId    = $script:BootMgrId
        $tmpFwBootMgrId  = $script:FwBootMgrId
        $tmpBootMgrDev   = ''
        $tmpBootMgrLoc   = ''
        $tmpCurrentId    = ''
        $tmpDefaultId    = ''
        $tmpBootSeqId    = ''
        $tmpFwBootSeqId  = ''
        $tmpTimeout      = 30
        $tmpTimeoutInf   = $false
        $tmpDispBootMenu = $false
        $tmpHasUefi      = $false
        $tmpDiskMap      = $script:DriveDiskMap

        if (-not $script:IsOffline) {
            if ($RebuildDiskMap -or $tmpDiskMap.Count -eq 0) { $tmpDiskMap = Build-DriveDiskMap }
            $rCur = Invoke-BcdEdit @('/enum', '{current}', '/v') -QuietLog
            if ($rCur.ExitCode -eq 0) {
                $curList = @(Parse-BcdText $rCur.Output)
                if ($curList.Count -gt 0 -and (-not $curList[0].Unidentified)) { $tmpCurrentId = [string]$curList[0].Id }
            }
        }

        $rAll = Invoke-BcdEdit @('/enum', 'all', '/v') -QuietLog
        if ($rAll.ExitCode -ne 0) {
            $script:LoadStatus = 'Failed'
            Disable-AdvControlsOnLoadFail
            Update-Status (T 'Status_LoadFail')
            [void](Show-MsgBox -Text (T 'Msg_ReadFail' @($rAll.Output)) -Title (T 'Common_Error') -Icon Error)
            return $false
        }
        foreach ($e in @(Parse-BcdText $rAll.Output)) {
            if (-not $tmpEntries.ContainsKey($e.Id)) {
                $tmpEntries[$e.Id] = $e; [void]$tmpEntryList.Add($e)
                if ($e.RecoveryId) { $tmpWinReRefs[$e.RecoveryId] = $e.Id }
                if ($e.ResumeId)   { $tmpHiberRefs[$e.ResumeId] = $e.Id }
            }
        }

        if (-not $script:IsOffline) {
            $rFwMgr = Invoke-BcdEdit @('/enum', '{fwbootmgr}', '/v') -QuietLog
            if ($rFwMgr.ExitCode -eq 0) {
                $fwMgrList = @(Parse-BcdText $rFwMgr.Output)
                if ($fwMgrList.Count -gt 0) {
                    $tmpHasUefi = $true
                    $fwMgr = $fwMgrList[0]
                    if (-not $fwMgr.Unidentified) { $tmpFwBootMgrId = [string]$fwMgr.Id }
                    foreach ($fid in $fwMgr.DisplayOrder) { [void]$tmpFwOrder.Add([string]$fid) }
                    if ($fwMgr.BootSequence.Count -gt 0) { $tmpFwBootSeqId = [string]$fwMgr.BootSequence[0] }
                    $rFw = Invoke-BcdEdit @('/enum', 'firmware', '/v') -QuietLog
                    if ($rFw.ExitCode -eq 0) {
                        foreach ($e in @(Parse-BcdText $rFw.Output)) {
                            if (-not $tmpEntries.ContainsKey($e.Id)) {
                                $tmpEntries[$e.Id] = $e; [void]$tmpEntryList.Add($e)
                            } else {
                                # [0.12rc] 重複 GUID：以 firmware 列舉的較新描述/裝置/路徑補齊，避免顯示過期資料
                                $exist = $tmpEntries[$e.Id]
                                if (-not [string]::IsNullOrWhiteSpace($e.Description)) { $exist.Description = $e.Description }
                                if (-not [string]::IsNullOrWhiteSpace($e.Device)) { $exist.Device = $e.Device }
                                if (-not [string]::IsNullOrWhiteSpace($e.Path)) { $exist.Path = $e.Path }
                                if ($e.IsWinEfiPath) { $exist.IsWinEfiPath = $true }
                                if ($e.IsFirmwareApp) { $exist.IsFirmwareApp = $true }
                            }
                        }
                    }
                }
            }
        }

        $mgrOk = $false
        $rMgr = Invoke-BcdEdit @('/enum', '{bootmgr}', '/v') -QuietLog
        if ($rMgr.ExitCode -eq 0) {
            $mgrList = @(Parse-BcdText $rMgr.Output)
            if ($mgrList.Count -gt 0) {
                $mgrOk = $true
                $mgr = $mgrList[0]
                if (-not $mgr.Unidentified) { $tmpBootMgrId = [string]$mgr.Id }
                $tmpBootMgrDev = [string]$mgr.Device
                $tmpBootMgrLoc = [string]$mgr.Locale
                $tmpDefaultId  = [string]$mgr.DefaultId
                foreach ($oid in $mgr.DisplayOrder) { [void]$tmpMenuOrder.Add([string]$oid) }
                if ($mgr.BootSequence.Count -gt 0) { $tmpBootSeqId = [string]$mgr.BootSequence[0] }
                $tmpDispBootMenu = Test-BcdBoolTrue $mgr.DisplayBootMenu

                if ([string]::IsNullOrWhiteSpace($mgr.Timeout)) {
                    $tmpTimeoutInf = $true; $tmpTimeout = 30
                } else {
                    $tmpTimeoutInf = $false
                    # [0.12rc N5] 以 long 解析避免超大 timeout 溢位，UI 值鉗制至 999999
                    $parsedTo = [long]30
                    if ([long]::TryParse([string]$mgr.Timeout, [ref]$parsedTo)) {
                        if ($parsedTo -lt 0) { $parsedTo = 0 }
                        if ($parsedTo -gt 999999) {
                            Add-Log "[Warning] {bootmgr} timeout value '$($mgr.Timeout)' exceeds UI maximum; clamped display to 999999."
                            $parsedTo = 999999
                        }
                        $tmpTimeout = [int]$parsedTo
                    } else {
                        $tmpTimeout = 30
                        Add-Log "[Warning] Invalid {bootmgr} timeout value '$($mgr.Timeout)'; defaulted UI to 30s."
                    }
                }
            }
        } else {
            Add-Log "[Warning] Failed to read {bootmgr}: $($rMgr.Output)"
        }

        if (-not $script:IsOffline) {
            $wmiMap = Get-BcdWmiMetaMap
            foreach ($kv in $wmiMap.GetEnumerator()) {
                if ($tmpEntries.ContainsKey($kv.Key)) {
                    $ent = $tmpEntries[$kv.Key]
                    if (-not [string]::IsNullOrWhiteSpace($kv.Value.Description) -and $ent.Description -ne $kv.Value.Description) {
                        $ent.Description = $kv.Value.Description; $ent.UnicodePatched = $true
                    }
                    if (-not [string]::IsNullOrWhiteSpace($kv.Value.Locale))         { $ent.Locale = $kv.Value.Locale }
                    if (-not [string]::IsNullOrWhiteSpace($kv.Value.Path))           { $ent.Path = $kv.Value.Path }
                    if (-not [string]::IsNullOrWhiteSpace($kv.Value.SystemRoot))     { $ent.SystemRoot = $kv.Value.SystemRoot }
                    if (-not [string]::IsNullOrWhiteSpace($kv.Value.BootMenuPolicy)) { $ent.BootMenuPolicy = $kv.Value.BootMenuPolicy }
                    if (-not [string]::IsNullOrWhiteSpace($kv.Value.SafeBoot))       { $ent.SafeBoot = $kv.Value.SafeBoot }
                    if (-not [string]::IsNullOrWhiteSpace($kv.Value.SafeBootAlternateShell)) { $ent.SafeBootAlternateShell = $kv.Value.SafeBootAlternateShell }
                    if (-not [string]::IsNullOrWhiteSpace($kv.Value.TestSigning))    { $ent.TestSigning = $kv.Value.TestSigning }
                    if (-not [string]::IsNullOrWhiteSpace($kv.Value.RecoveryId))     { $ent.RecoveryId = $kv.Value.RecoveryId; $tmpWinReRefs[$kv.Value.RecoveryId] = $ent.Id }
                    if (-not [string]::IsNullOrWhiteSpace($kv.Value.ResumeId))       { $ent.ResumeId = $kv.Value.ResumeId; $tmpHiberRefs[$kv.Value.ResumeId] = $ent.Id }
                    # [0.12rc] 不可僅因 WMI 列舉到物件就清除 PartialParse：須安全關鍵欄位 (device/osdevice + description) 已齊備
                    if ((-not $ent.Unidentified) -and (-not [string]::IsNullOrWhiteSpace($ent.Description)) -and
                        ((-not [string]::IsNullOrWhiteSpace($ent.Device)) -or (-not [string]::IsNullOrWhiteSpace($ent.OsDevice)))) {
                        $ent.PartialParse = $false
                    }
                }
            }
            if ($wmiMap.ContainsKey($tmpBootMgrId)) {
                $bm = $wmiMap[$tmpBootMgrId]
                if ($tmpMenuOrder.Count -eq 0 -and $null -ne $bm.DisplayOrder) {
                    foreach ($oid in $bm.DisplayOrder) { [void]$tmpMenuOrder.Add($oid) }
                }
                if ([string]::IsNullOrWhiteSpace($tmpBootSeqId) -and $null -ne $bm.BootSequence -and $bm.BootSequence.Count -gt 0) {
                    $tmpBootSeqId = $bm.BootSequence[0]
                }
                if ([string]::IsNullOrWhiteSpace($tmpDefaultId) -and (-not [string]::IsNullOrWhiteSpace($bm.DefaultId))) {
                    $tmpDefaultId = $bm.DefaultId
                }
                if (-not [string]::IsNullOrWhiteSpace($bm.Locale)) { $tmpBootMgrLoc = $bm.Locale }
                if ($null -ne $bm.Timeout -and $tmpTimeoutInf) {
                    $pTo = [long]30
                    if ([long]::TryParse([string]$bm.Timeout, [ref]$pTo) -and $pTo -ge 0) {
                        $tmpTimeoutInf = $false; $tmpTimeout = [int][Math]::Min($pTo, [long]999999)
                    }
                }
                if ($null -ne $bm.DisplayBootMenu -and (-not $tmpDispBootMenu) -and $bm.DisplayBootMenu) {
                    $tmpDispBootMenu = $true
                }
                $mgrOk = $true
            }
            if ($wmiMap.ContainsKey($tmpFwBootMgrId)) {
                $fm = $wmiMap[$tmpFwBootMgrId]
                if ($tmpFwOrder.Count -eq 0 -and $null -ne $fm.DisplayOrder -and $fm.DisplayOrder.Count -gt 0) {
                    $tmpHasUefi = $true
                    foreach ($fid in $fm.DisplayOrder) { [void]$tmpFwOrder.Add($fid) }
                }
                if ([string]::IsNullOrWhiteSpace($tmpFwBootSeqId) -and $null -ne $fm.BootSequence -and $fm.BootSequence.Count -gt 0) {
                    $tmpFwBootSeqId = $fm.BootSequence[0]
                }
            }
        }

        # 原子提交全域狀態
        $script:Entries         = $tmpEntries
        $script:EntryList       = $tmpEntryList
        $script:MenuOrder       = $tmpMenuOrder
        $script:FwOrder         = $tmpFwOrder
        $script:WinReRefIds     = $tmpWinReRefs
        $script:HibernateRefIds = $tmpHiberRefs
        $script:DriveDiskMap    = $tmpDiskMap
        $script:DiagCache.Clear()
        $script:BootMgrId       = $tmpBootMgrId
        $script:FwBootMgrId     = $tmpFwBootMgrId
        $script:BootMgrDevice   = $tmpBootMgrDev
        $script:BootMgrLocale   = $tmpBootMgrLoc
        $script:CurrentId       = $tmpCurrentId
        $script:DefaultId       = $tmpDefaultId
        $script:BootSeqId       = $tmpBootSeqId
        $script:FwBootSeqId     = $tmpFwBootSeqId
        $script:Timeout         = $tmpTimeout
        $script:TimeoutInfinite = $tmpTimeoutInf
        $script:DispBootMenu    = $tmpDispBootMenu
        $script:HasUefi         = $tmpHasUefi
        $script:HasLoadedOnce   = $true
        $script:SavedMenuOrder  = @($script:MenuOrder.ToArray())
        $script:SavedFwOrder    = @($script:FwOrder.ToArray())
        $script:OrderDirty      = $false
        $script:FwOrderDirty    = $false

        $anyPartial = (@($script:EntryList | Where-Object { $_.Unidentified -or $_.PartialParse }).Count -gt 0)
        $script:LoadStatus = if ($anyPartial -or (-not $mgrOk)) { 'Partial' } else { 'Loaded' }
        if ($anyPartial) {
            Add-Log '[Warning] One or more BCD entries could only be partially parsed or lacked a valid identifier (read-only safeguards enabled).'
        }

        Update-ModeBanner

        if (-not $PreserveGlobalUi) {
            $script:IsUiLoading = $true
            try {
                if ($mgrOk) {
                    $chkDispMenu.Checked = $script:DispBootMenu
                    if ($script:TimeoutInfinite) {
                        $chkNoTimeout.Checked = $true; $numTimeout.Value = 30; $numTimeout.Enabled = $false
                    } else {
                        $chkNoTimeout.Checked = $false; $numTimeout.Enabled = $true
                        $numTimeout.Value = [Math]::Min($script:Timeout, [int]$numTimeout.Maximum)
                    }
                    Populate-BootLocaleCombo -CurrentLocale $script:BootMgrLocale
                    $chkNoTimeout.Enabled = $true; $cboBootLocale.Enabled = $true; $chkDispMenu.Enabled = $true; $btnApplyGlobal.Enabled = $true
                } else {
                    $chkNoTimeout.Checked = $false; $numTimeout.Value = 30; $chkDispMenu.Checked = $false
                    Populate-BootLocaleCombo -CurrentLocale ''
                    $numTimeout.Enabled = $false; $chkNoTimeout.Enabled = $false; $cboBootLocale.Enabled = $false; $chkDispMenu.Enabled = $false; $btnApplyGlobal.Enabled = $false
                }
                $script:GlobalDirty = $false
            } finally { $script:IsUiLoading = $false }
        } else {
            Update-AdvDirtyFlags
        }

        Render-MenuList -SelectId $prevMenuId
        Render-FwList   -SelectId $prevFwId
        Render-AllList  -SelectId $prevAllId
        if (-not $PreserveOsUi) {
            Populate-OsTargetCombo -KeepId $KeepOsId
        } else {
            Update-AdvDirtyFlags
        }
        Update-DirtyButtons
        Sync-DetailForActiveTab

        Update-Status (T 'Status_Loaded' @($script:MenuOrder.Count, $script:FwOrder.Count, $script:EntryList.Count, (Get-WarnCount)))
        return $true
    } catch {
        $script:LoadStatus = 'Failed'
        Disable-AdvControlsOnLoadFail
        Add-Log "[Error] Load-BcdData failed: $($_.Exception.Message)"
        Update-Status (T 'Status_LoadFail')
        [void](Show-MsgBox -Text (T 'Boot_FatalMsg' @($_.Exception.ToString())) -Title (T 'Common_Error') -Icon Error)
        return $false
    }
}

function Confirm-DiscardDirty {
    param([switch]$IgnoreMenu, [switch]$IgnoreFw, [switch]$IgnoreGlobal, [switch]$IgnoreOsAdv)
    $parts = @()
    if ((-not $IgnoreMenu)   -and $script:OrderDirty)   { $parts += T 'Msg_DirtyMenu' }
    if ((-not $IgnoreFw)     -and $script:FwOrderDirty) { $parts += T 'Msg_DirtyFw' }
    if ((-not $IgnoreGlobal) -and $script:GlobalDirty)  { $parts += T 'Msg_DirtyGlobal' }
    if ((-not $IgnoreOsAdv)  -and $script:OsAdvDirty)   { $parts += T 'Msg_DirtyOsAdv' }
    if ($parts.Count -eq 0) { return $true }
    $ans = Show-MsgBox -Text (T 'Msg_DirtyAsk' @(($parts -join "`r`n• "))) -Title (T 'Msg_DirtyTitle') -Buttons YesNo -Icon Question -DefaultButton Button2
    return ($ans -eq 'Yes')
}

function Move-ListOrder {
    param([System.Windows.Forms.ListView]$ListView, [System.Collections.ArrayList]$OrderList, [string]$Dir, [bool]$IsFirmware)
    if ($script:IsBusy) { return }
    if ($ListView.SelectedIndices.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }
    $idx = $ListView.SelectedIndices[0]; $cnt = $OrderList.Count
    if ($cnt -le 1) { return }
    $newIdx = switch ($Dir) {
        'Top'    { 0 }
        'Up'     { if ($idx -gt 0) { $idx - 1 } else { $idx } }
        'Down'   { if ($idx -lt ($cnt - 1)) { $idx + 1 } else { $idx } }
        'Bottom' { $cnt - 1 }
    }
    if ($newIdx -eq $idx) { return }
    $id = $OrderList[$idx]; $OrderList.RemoveAt($idx); $OrderList.Insert($newIdx, $id)
    if ($IsFirmware) {
        Render-FwList -SelectIndex $newIdx
        if ($script:FwOrderDirty) { Update-Status (T 'St_FwOrderPending') } else { Update-Status (T 'St_RevertedFw') }
    } else {
        Render-MenuList -SelectIndex $newIdx
        if ($script:OrderDirty) { Update-Status (T 'St_OrderPending') } else { Update-Status (T 'St_RevertedMenu') }
    }
}

function Invoke-RenameById {
    param([string]$Id)
    if ($script:IsBusy -or [string]::IsNullOrWhiteSpace($Id)) { return }
    if (-not (Confirm-DiscardDirty)) { return }
    if ($script:NonRenameableIds -contains $Id) { [void](Show-MsgBox -Text (T 'Msg_RenameProtected') -Title (T 'Common_Warn') -Icon Warning); return }
    if (-not $script:Entries.ContainsKey($Id))  { [void](Show-MsgBox -Text (T 'Msg_RenameOrphan') -Title (T 'Common_Warn') -Icon Warning); return }

    $e = $script:Entries[$Id]
    if ($e.Unidentified -or $e.PartialParse) {
        [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning)
        return
    }
    $isFwItem = ($e.IsFirmwareApp -or ($script:FwOrder.Contains($Id) -and $Id -ne $script:BootMgrId))
    $hintText = if ($isFwItem) {
        T 'Dlg_RenameHintFw'
    } elseif ($script:BootMgrLocale -and ($script:BootMgrLocale -notmatch '(?i)^zh-')) {
        T 'Dlg_RenameHintLoc' @($script:BootMgrLocale)
    } else { '' }

    $locInfo = "$($e.Device) $($e.Path)".Trim()
    if ([string]::IsNullOrWhiteSpace($locInfo)) { $locInfo = '-' }
    $newName = Show-InputDialog -Title (T 'Dlg_RenameTitle') -Prompt (T 'Dlg_RenamePromptLoc' @($Id, $locInfo)) -DefaultValue $e.Description -Hint $hintText -MaxLength 120
    if ($null -eq $newName) { return }
    $newName = ($newName -replace '"', "'").Trim()
    if ([string]::IsNullOrWhiteSpace($newName)) { [void](Show-MsgBox -Text (T 'Msg_NameEmpty') -Title (T 'Common_Warn') -Icon Warning); return }
    if (-not (Test-SafeDisplayName $newName)) {
        [void](Show-MsgBox -Text (T 'Msg_InvalidNameChars') -Title (T 'Common_Warn') -Icon Warning)
        return
    }

    $hasNonAscii = ($newName -match '[^\x20-\x7E]')
    if ($hasNonAscii -and $isFwItem) {
        if ((Show-MsgBox -Text (T 'Msg_RenameFwCjkAsk' @($newName)) -Title (T 'Msg_RenameFwCjkTitle') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    }

    Set-BusyState $true
    try {
        if (-not (Confirm-AutoBackupOrAsk)) { return }
        $res = Invoke-BcdWriteChecked @('/set', $Id, 'description', $newName)
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) {
            [void](Load-BcdData)
            Update-Status (T 'St_Renamed' @($Id, $newName))
            if ($hasNonAscii -and (-not $isFwItem) -and $script:BootMgrLocale -and ($script:BootMgrLocale -notmatch '(?i)^zh-')) {
                $suggestLoc = if ($script:Lang -eq 'sc') { 'zh-CN' } else { 'zh-TW' }
                if ((Show-MsgBox -Text (T 'Msg_RenameLocaleAsk' @($newName, $script:BootMgrLocale, $suggestLoc)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button1) -eq 'Yes') {
                    $rLoc = Invoke-BcdWriteChecked @('/set', '{bootmgr}', 'locale', $suggestLoc)
                    if ($rLoc.TimedOut) { return }
                    if ($rLoc.ExitCode -eq 0) {
                        [void](Load-BcdData); Update-Status (T 'St_Renamed' @($Id, "$newName ($suggestLoc)"))
                    } else {
                        [void](Show-MsgBox -Text (T 'Msg_RenameLocaleFail' @($suggestLoc, $rLoc.Output)) -Title (T 'Common_Warn') -Icon Warning)
                    }
                }
            }
        } else {
            [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Dlg_RenameTitle'), $res.Output)) -Title (T 'Common_Error') -Icon Error)
        }
    } finally {
        Set-BusyState $false
    }
}

# [#4] BitLocker 五態偵測（On / Suspended / EncryptedOff / Off / Unknown）
function Format-BlDetail {
    param([string]$Kind, [int]$Count = 0)
    switch ($Kind) {
        'On'           { return (T 'Bl_DetOn' @($Count)) }
        'BdeOn'        { return (T 'Bl_DetBdeOn' @($Count)) }
        'Suspended'    { return (T 'Bl_DetSuspended') }
        'EncryptedOff' { return (T 'Bl_DetEncOff') }
        'Off'          { return (T 'Bl_DetOff') }
        default        { return (T 'Bl_DetUnknown') }
    }
}

function Test-BitLockerStatus {
    param([string]$TargetDrive = '')
    try {
        $blVols = @(Get-BitLockerVolume -ErrorAction Stop)
        if (-not [string]::IsNullOrWhiteSpace($TargetDrive) -and $TargetDrive -match '^[A-Za-z]:$') {
            # [0.12rc #4] 目標磁碟區不在結果中時不可退回檢查全部磁碟區，更不可回報 Off
            $blVols = @($blVols | Where-Object { $_.MountPoint.TrimEnd('\') -ieq $TargetDrive })
        }
        if ($blVols.Count -gt 0) {
            # [0.12rc #4] Protection On 或 LockStatus Locked 皆視為 On
            $prot = @($blVols | Where-Object { $_.ProtectionStatus -eq 'On' -or $_.LockStatus -eq 'Locked' })
            if ($prot.Count -gt 0) {
                $script:BlState = 'On'; $script:BlCount = $prot.Count
                return [PSCustomObject]@{ State = 'On'; Known = $true; On = $true; Detail = (Format-BlDetail 'On' $prot.Count) }
            }
            # cmdlet 無法區分 Suspended 與永久關閉保護，統一以 EncryptedOff 警告（兩者皆需謹慎）
            $encOff = @($blVols | Where-Object { $_.ProtectionStatus -eq 'Off' -and ($_.VolumeStatus -in @('FullyEncrypted', 'EncryptionInProgress', 'UsedSpaceOnlyEncrypted') -or $_.EncryptionPercentage -gt 0) })
            if ($encOff.Count -gt 0) {
                $script:BlState = 'EncryptedOff'; $script:BlCount = $encOff.Count
                return [PSCustomObject]@{ State = 'EncryptedOff'; Known = $true; On = $true; Detail = (Format-BlDetail 'EncryptedOff' $encOff.Count) }
            }
            $script:BlState = 'Off'; $script:BlCount = 0
            return [PSCustomObject]@{ State = 'Off'; Known = $true; On = $false; Detail = (Format-BlDetail 'Off') }
        }
        # 無任何相關磁碟區資料：落入 manage-bde / Unknown，絕不 fail-open 回報 Off
    } catch {}

    if (-not [string]::IsNullOrWhiteSpace($script:ManageBdeExe)) {
        $bdeArgs = if (-not [string]::IsNullOrWhiteSpace($TargetDrive) -and $TargetDrive -match '^[A-Za-z]:$') { @('-status', $TargetDrive) } else { @('-status') }
        $r = Invoke-NativeExe -FileName $script:ManageBdeExe -Arguments $bdeArgs -QuietLog -TimeoutMs 10000
        if ($r.ExitCode -eq 0 -and (-not [string]::IsNullOrWhiteSpace($r.Output))) {
            $out = $r.Output
            # [0.12rc #4] manage-bde 後備支援英文/繁體/簡體標籤與值
            if ($out -match '(?i)Protection Status:\s*Protection On|Lock Status:\s*Locked|保護已開啟|保护已开启|鎖定狀態[:：]\s*已鎖定|锁定状态[:：]\s*已锁定') {
                $script:BlState = 'On'; $script:BlCount = 1
                return [PSCustomObject]@{ State = 'On'; Known = $true; On = $true; Detail = (Format-BlDetail 'BdeOn' 1) }
            }
            if ($out -match '(?i)Protection Status:\s*Protection Suspended|保護已暫停|保护已暂停|保護暫停|保护暂停') {
                $script:BlState = 'Suspended'; $script:BlCount = 1
                return [PSCustomObject]@{ State = 'Suspended'; Known = $true; On = $true; Detail = (Format-BlDetail 'Suspended' 1) }
            }
            if ($out -match '(?i)Conversion Status:\s*(Fully Encrypted|Encryption in Progress|Used Space Only Encrypted)|Encryption Method:\s*(XTS-AES|AES)|已完全加密|加密進行中|加密正在进行|僅已使用空間已加密|仅已用空间已加密|加密方法[:：]\s*(XTS-AES|AES)') {
                $script:BlState = 'EncryptedOff'; $script:BlCount = 1
                return [PSCustomObject]@{ State = 'EncryptedOff'; Known = $true; On = $true; Detail = (Format-BlDetail 'EncryptedOff' 1) }
            }
            if (($out -match '(?i)Protection Status:\s*Protection Off|保護已關閉|保护已关闭') -and ($out -match '(?i)Conversion Status:\s*Fully Decrypted|已完全解密')) {
                $script:BlState = 'Off'; $script:BlCount = 0
                return [PSCustomObject]@{ State = 'Off'; Known = $true; On = $false; Detail = (Format-BlDetail 'Off') }
            }
        }
    }
    $script:BlState = 'Unknown'; $script:BlCount = 0
    return [PSCustomObject]@{ State = 'Unknown'; Known = $false; On = $true; Detail = (Format-BlDetail 'Unknown') }
}

# [#22] 清理殘留與重複 GUID：列出確切識別碼並保護核心結構與作用中項目
function Get-CleanedOrderForSave {
    param([string[]]$Items)
    $seen    = @{}
    $dups    = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList

    foreach ($it in $Items) {
        if ($seen.ContainsKey($it)) {
            [void]$dups.Add($it)
            continue
        }
        $seen[$it] = $true
        $isCore = ($script:ProtectedIds -contains $it) -or ($it -eq $script:DefaultId) -or ($it -eq $script:CurrentId)
        if ((-not $script:Entries.ContainsKey($it)) -and (-not $isCore)) {
            [void]$missing.Add($it)
        }
    }

    if ($missing.Count -eq 0 -and $dups.Count -eq 0) {
        return [PSCustomObject]@{ Action = 'Proceed'; Items = @($Items) }
    }

    $detailLines = New-Object System.Collections.ArrayList
    if ($missing.Count -gt 0) {
        [void]$detailLines.Add((T 'Msg_ResidualMissingList' @($missing.Count)))
        foreach ($m in $missing) { [void]$detailLines.Add("  • $m") }
    }
    if ($dups.Count -gt 0) {
        [void]$detailLines.Add((T 'Msg_ResidualDupList' @($dups.Count)))
        foreach ($d in $dups) { [void]$detailLines.Add("  • $d") }
    }

    $ans = Show-MsgBox -Text (T 'Msg_ResidualAskDetail' @(($detailLines -join "`r`n"))) -Title (T 'Msg_ResidualTitle') -Buttons YesNoCancel -Icon Warning -DefaultButton Button2
    if ($ans -eq 'Cancel') { return [PSCustomObject]@{ Action = 'Cancel'; Items = @() } }
    if ($ans -eq 'Yes') {
        $keep = New-Object System.Collections.ArrayList
        $keptSeen = @{}
        foreach ($it in $Items) {
            if ($missing.Contains($it)) { continue }
            if ($keptSeen.ContainsKey($it)) { continue }
            $keptSeen[$it] = $true
            [void]$keep.Add($it)
        }
        if ($keep.Count -eq 0) {
            [void](Show-MsgBox -Text (T 'Msg_ResidualAll') -Title (T 'Common_Warn') -Icon Warning)
            return [PSCustomObject]@{ Action = 'Cancel'; Items = @() }
        }
        return [PSCustomObject]@{ Action = 'Proceed'; Items = @($keep.ToArray()) }
    }
    return [PSCustomObject]@{ Action = 'Proceed'; Items = @($Items) }
}

# [#1, #15, #16, #17] Staging 防輪替誤刪 + 語意驗證 + BitLocker 檢查 + 原子替換 + 重載驗證
function Invoke-RestoreFlow {
    param([string]$InitialDirectory = '')
    if ($script:IsBusy) { return }
    if (-not (Confirm-DiscardDirty)) { return }
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = T 'Dlg_RestoreBcdTitle'
    $dlg.Filter = "$(T 'Flt_Bcd')|*.bcd|$(T 'Flt_All')|*.*"
    if ($InitialDirectory -and (Test-Path -LiteralPath $InitialDirectory)) { $dlg.InitialDirectory = $InitialDirectory }
    $dlgResult = $dlg.ShowDialog($form); $srcFile = $dlg.FileName; $dlg.Dispose()
    if ($dlgResult -ne 'OK') { return }

    if ((-not $script:IsOffline) -and (Test-IsLiveBcdFile -CandidatePath $srcFile)) {
        [void](Show-MsgBox -Text (T 'Msg_SamePathRes') -Title (T 'Common_Warn') -Icon Warning); return
    }
    if ($script:IsOffline -and (Test-SameFilePath $srcFile $script:StorePath)) {
        [void](Show-MsgBox -Text (T 'Msg_SamePathRes') -Title (T 'Common_Warn') -Icon Warning); return
    }

    Set-BusyState $true
    $stagedPath = ''
    try {
        # 1. 立即複製還原來源至受保護 Staging 並鎖定 SHA-256 雜湊，避免後續輪替刪除最舊來源檔
        Initialize-SecureAdminDir -DirPath $script:StagingDir
        $stagedPath = Join-Path $script:StagingDir ("restore_" + [Guid]::NewGuid().ToString('N') + ".bcd")
        if (-not (Test-NoReparsePoint $stagedPath)) { throw "ReparsePoint detected at staging path." }
        Copy-Item -LiteralPath $srcFile -Destination $stagedPath -Force
        $stageHash = Get-FileSha256Hex -FilePath $stagedPath

        # 2. [0.12rc #5] 一律 AllowIncomplete 驗證，讓缺 bootmgr/OS/current 的語意問題進入 $reasons 三次確認，而非提早拒絕
        $val = Test-ValidBcdFile -FilePath $stagedPath -AllowIncomplete
        if (-not $val.IsValid) {
            [void](Show-MsgBox -Text (T 'Msg_InvalidBcd' @($val.RawOutput)) -Title (T 'Common_Error') -Icon Error)
            return
        }

        $bakEntries = $val.Entries
        $bakMap = @{}; $hasCurrentInBak = $false; $hasOsInBak = $false; $bakMgr = $null
        foreach ($be in $bakEntries) {
            $bakMap[$be.Id] = $be
            if ($be.IsOsLoader) { $hasOsInBak = $true }
            if ((-not $script:IsOffline) -and $script:CurrentId -and ($be.Id -eq $script:CurrentId)) { $hasCurrentInBak = $true }
            if ($be.Id -eq $script:BootMgrId) { $bakMgr = $be }
        }

        $reasons = New-Object System.Collections.ArrayList
        if (-not $hasOsInBak) { [void]$reasons.Add((T 'Reason_BakNoOs')) }
        if ((-not $script:IsOffline) -and $script:CurrentId -and (-not $hasCurrentInBak)) { [void]$reasons.Add((T 'Reason_BakNoCur' @($script:CurrentId))) }
        if ($null -eq $bakMgr) {
            [void]$reasons.Add((T 'Reason_BakNoMgr'))
        } else {
            if ((-not $script:IsOffline) -and $script:CurrentId -and $hasCurrentInBak -and (-not $bakMgr.DisplayOrder.Contains($script:CurrentId))) { [void]$reasons.Add((T 'Reason_BakCurHidden')) }
            if ($bakMgr.DefaultId -and (-not $bakMap.ContainsKey($bakMgr.DefaultId))) { [void]$reasons.Add((T 'Reason_BakBadDef' @($bakMgr.DefaultId))) }
            if ($bakMgr.DisplayOrder.Count -eq 0) { [void]$reasons.Add((T 'Reason_BakEmptyOrder')) }
            if ($bakMgr.DefaultId -and $bakMap.ContainsKey($bakMgr.DefaultId) -and (-not $bakMap[$bakMgr.DefaultId].IsOsLoader)) { [void]$reasons.Add((T 'Reason_BakDefNonOs' @($bakMgr.DefaultId))) }
        }

        $targetDrv = ''
        if ($script:IsOffline -and $script:DefaultId -and $script:Entries.ContainsKey($script:DefaultId)) {
            if ($script:Entries[$script:DefaultId].OsDevice -match '(?i)^partition=([A-Za-z]:)$') { $targetDrv = $Matches[1] }
        }
        if ($reasons.Count -gt 0) {
            # [0.12rc #5] Confirm-TripleDanger 內已做 BitLocker 檢查，不再重複詢問
            $actLbl = if ($script:IsOffline) { T 'Top_Restore' } else { T 'Act_RestoreLive' }
            $tgtId  = if ($script:IsOffline) { $script:StorePath } else { $srcFile }
            if (-not (Confirm-TripleDanger -ActionLabel $actLbl -TargetLabel ([System.IO.Path]::GetFileName($srcFile)) -TargetId $tgtId -Reasons @($reasons.ToArray()) -TargetDrive $targetDrv)) { return }
        } else {
            if (-not (Confirm-BitLockerRisk -ActionDesc (T 'Top_Restore') -TargetDrive $targetDrv)) { return }
            $askMsg = if ($script:IsOffline) { T 'Msg_ResOffAsk' @($script:StorePath, $srcFile) } else { T 'Msg_ResLiveAsk' @($srcFile) }
            if ((Show-MsgBox -Text $askMsg -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
        }

        # 3. 建立同交易 ID 的強制自動備份與 UEFI 快照（排除原始來源與 Staging 路徑）
        $txId = "{0}_{1}" -f (Get-Date -Format 'yyyyMMdd_HHmmss'), ([Guid]::NewGuid().ToString('N').Substring(0, 8))
        if ((-not $script:IsOffline) -or [System.IO.File]::Exists($script:StorePath)) {
            $bakFile = New-AutoBackup -TxId $txId -ExcludePaths @($srcFile, $stagedPath) -AllowIncomplete
            if (-not $bakFile) {
                $failMsg = if ($script:IsOffline) { T 'Msg_ResOffBakFail' } else { T 'Msg_ResLiveBakFail' }
                [void](Show-MsgBox -Text $failMsg -Title (T 'Common_Error') -Icon Error)
                return
            }
        }
        if ((-not $script:IsOffline) -and $script:HasUefi) { [void](New-FwStateSnapshot -TxId $txId) }

        # 4. 再次確認 Staging 雜湊未被竄改
        if ((Get-FileSha256Hex -FilePath $stagedPath) -ne $stageHash) {
            throw "Staging file integrity hash mismatch before restore."
        }

        if ($script:IsOffline) {
            $dstBcd = [System.IO.Path]::GetFullPath($script:StorePath)
            $dstDir = [System.IO.Path]::GetDirectoryName($dstBcd)
            $tmpDst = Join-Path $dstDir (".bcd_restore_" + [Guid]::NewGuid().ToString('N') + ".tmp")
            if (-not (Test-NoReparsePoint $tmpDst)) { throw "ReparsePoint detected at restore temp path." }
            if (-not (Test-NoReparsePoint $dstBcd)) { throw "ReparsePoint detected at offline BCD destination." }
            Copy-Item -LiteralPath $stagedPath -Destination $tmpDst -Force
            if ([System.IO.File]::Exists($dstBcd)) {
                $attrs = [System.IO.File]::GetAttributes($dstBcd)
                if (($attrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                    [System.IO.File]::SetAttributes($dstBcd, ($attrs -band (-bnot [System.IO.FileAttributes]::ReadOnly)))
                }
                try {
                    [System.IO.File]::Replace($tmpDst, $dstBcd, $null, $true)
                } catch {
                    Copy-Item -LiteralPath $tmpDst -Destination $dstBcd -Force
                    try { Remove-Item -LiteralPath $tmpDst -Force -ErrorAction SilentlyContinue } catch {}
                }
            } else {
                Move-Item -LiteralPath $tmpDst -Destination $dstBcd -Force
            }
            if ((Get-FileSha256Hex -FilePath $dstBcd) -ne $stageHash) {
                throw "Offline BCD hash mismatch after replace; restore may be incomplete."
            }
            Add-Log "[OfflineRestore] Atomic replace $($srcFile) -> $($script:StorePath) (Tx=$txId, OK)"
        } else {
            $res = Invoke-BcdWriteChecked @('/import', $stagedPath)
            if ($res.TimedOut) { return }
            if ($res.ExitCode -ne 0) {
                [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Top_Restore'), $res.Output)) -Title (T 'Common_Error') -Icon Error)
                return
            }
            Add-Log "[LiveRestore] Imported $($srcFile) (Tx=$txId, OK)"
        }

        # 5. 還原後執行重載驗證
        $reloadOk = Load-BcdData
        if ($reloadOk) {
            $doneMsg = (T 'Msg_ResSuccess') + $(if ($script:HasUefi) { "`r`n`r`n" + (T 'Msg_ResFwRemind') } else { '' })
            [void](Show-MsgBox -Text $doneMsg -Title (T 'Common_Done') -Icon Information)
        }
    } catch {
        [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Top_Restore'), $_.Exception.Message)) -Title (T 'Common_Error') -Icon Error)
    } finally {
        if (-not [string]::IsNullOrWhiteSpace($stagedPath) -and [System.IO.File]::Exists($stagedPath)) {
            try { Remove-Item -LiteralPath $stagedPath -Force -ErrorAction SilentlyContinue } catch {}
        }
        Set-BusyState $false
    }
}

# ===== 事件繫結 =====
$form.Add_Resize({ Update-TopBarLayout })

$cboLang.Add_SelectedIndexChanged({
    if ($script:IsUiLoading -or $script:IsBusy) { return }
    $code = switch ($cboLang.SelectedIndex) { 0 { 'en' } 1 { 'tc' } 2 { 'sc' } default { 'en' } }
    if ($code -ne $script:Lang) { Set-UiLanguage -NewLang $code -Persist -RerenderLists }
})

$lvMenu.Add_SelectedIndexChanged({ if ($lvMenu.SelectedItems.Count -gt 0) { Show-DetailById $lvMenu.SelectedItems[0].Tag } else { Show-DetailById '' } })
$lvFw.Add_SelectedIndexChanged({   if ($lvFw.SelectedItems.Count -gt 0)   { Show-DetailById $lvFw.SelectedItems[0].Tag }   else { Show-DetailById '' } })
$lvAll.Add_SelectedIndexChanged({  if ($lvAll.SelectedItems.Count -gt 0)  { Show-DetailById $lvAll.SelectedItems[0].Tag }  else { Show-DetailById '' } })
$tabs.Add_SelectedIndexChanged({ Sync-DetailForActiveTab })

$lvMenu.Add_DoubleClick({ if (-not $script:IsBusy -and $lvMenu.SelectedItems.Count -gt 0) { Invoke-RenameById $lvMenu.SelectedItems[0].Tag } })
$lvFw.Add_DoubleClick({   if (-not $script:IsBusy -and $lvFw.SelectedItems.Count -gt 0)   { Invoke-RenameById $lvFw.SelectedItems[0].Tag } })
$lvAll.Add_DoubleClick({  if (-not $script:IsBusy -and $lvAll.SelectedItems.Count -gt 0)  { Invoke-RenameById $lvAll.SelectedItems[0].Tag } })

$form.Add_KeyDown({
    param($s, $e)
    if ($script:IsBusy) { $e.Handled = $true; return }
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::F5) { $e.Handled = $true; $btnRefresh.PerformClick() }
    elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F2) {
        if ($tabs.SelectedTab -eq $tabMenu -and $lvMenu.SelectedItems.Count -gt 0)    { $e.Handled = $true; Invoke-RenameById $lvMenu.SelectedItems[0].Tag }
        elseif ($tabs.SelectedTab -eq $tabFw -and $lvFw.SelectedItems.Count -gt 0)    { $e.Handled = $true; Invoke-RenameById $lvFw.SelectedItems[0].Tag }
        elseif ($tabs.SelectedTab -eq $tabAll -and $lvAll.SelectedItems.Count -gt 0)  { $e.Handled = $true; Invoke-RenameById $lvAll.SelectedItems[0].Tag }
    }
})

$lvMenu.Add_KeyDown({
    param($s, $e)
    if ($script:IsBusy) { $e.Handled = $true; return }
    if ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::Up)   { $e.Handled = $true; $e.SuppressKeyPress = $true; Move-ListOrder -ListView $lvMenu -OrderList $script:MenuOrder -Dir 'Up'   -IsFirmware $false }
    elseif ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::Down) { $e.Handled = $true; $e.SuppressKeyPress = $true; Move-ListOrder -ListView $lvMenu -OrderList $script:MenuOrder -Dir 'Down' -IsFirmware $false }
})
$lvFw.Add_KeyDown({
    param($s, $e)
    if ($script:IsBusy) { $e.Handled = $true; return }
    if ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::Up)   { $e.Handled = $true; $e.SuppressKeyPress = $true; Move-ListOrder -ListView $lvFw -OrderList $script:FwOrder -Dir 'Up'   -IsFirmware $true }
    elseif ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::Down) { $e.Handled = $true; $e.SuppressKeyPress = $true; Move-ListOrder -ListView $lvFw -OrderList $script:FwOrder -Dir 'Down' -IsFirmware $true }
})
$lvAll.Add_KeyDown({
    param($s, $e)
    if ($script:IsBusy) { $e.Handled = $true; return }
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Delete -and $lvAll.SelectedItems.Count -gt 0) { $e.Handled = $true; $btnDeleteEntry.PerformClick() }
})

$cboAllFilter.Add_SelectedIndexChanged({
    if ($script:IsUiLoading) { return }
    $prevId = if ($lvAll.SelectedItems.Count -gt 0) { [string]$lvAll.SelectedItems[0].Tag } else { '' }
    Render-AllList -SelectId $prevId; Sync-DetailForActiveTab
})
$txtSearchAll.Add_TextChanged({
    if ($script:IsUiLoading) { return }
    $prevId = if ($lvAll.SelectedItems.Count -gt 0) { [string]$lvAll.SelectedItems[0].Tag } else { '' }
    Render-AllList -SelectId $prevId; Sync-DetailForActiveTab
})
$btnClearSearch.Add_Click({
    $prevId = if ($lvAll.SelectedItems.Count -gt 0) { [string]$lvAll.SelectedItems[0].Tag } else { '' }
    $script:IsUiLoading = $true
    try {
        $txtSearchAll.Text = ''
        $cboAllFilter.SelectedIndex = 0
    } finally {
        $script:IsUiLoading = $false
    }
    Render-AllList -SelectId $prevId; Sync-DetailForActiveTab
    $txtSearchAll.Focus()
})

$numTimeout.Add_ValueChanged({ Update-AdvDirtyFlags })
$chkNoTimeout.Add_CheckedChanged({ if (-not $script:IsUiLoading) { $numTimeout.Enabled = (-not $chkNoTimeout.Checked); Update-AdvDirtyFlags } })
$cboBootLocale.Add_SelectedIndexChanged({ Update-AdvDirtyFlags })
$chkDispMenu.Add_CheckedChanged({ Update-AdvDirtyFlags })
$cboPolicy.Add_SelectedIndexChanged({ Update-AdvDirtyFlags })
$cboSafeBoot.Add_SelectedIndexChanged({ Update-AdvDirtyFlags })
$chkTestSign.Add_CheckedChanged({ Update-AdvDirtyFlags })

$cboOsTarget.Add_SelectedIndexChanged({
    if ($script:IsUiLoading) { return }
    $sel = $cboOsTarget.SelectedItem
    if ($script:OsAdvDirty -and $null -ne $sel -and $sel.Id -ne $script:LastOsTargetId) {
        if ((Show-MsgBox -Text (T 'Msg_DirtyOsSwitch') -Title (T 'Msg_DirtyTitle') -Buttons YesNo -Icon Question -DefaultButton Button2) -ne 'Yes') {
            $script:IsUiLoading = $true
            try {
                for ($i = 0; $i -lt $cboOsTarget.Items.Count; $i++) {
                    if ($cboOsTarget.Items[$i].Id -eq $script:LastOsTargetId) { $cboOsTarget.SelectedIndex = $i; break }
                }
            } finally { $script:IsUiLoading = $false }
            return
        }
    }
    Sync-OsAdvControls
})

# 頂部按鈕事件
$btnRefresh.Add_Click({
    if ($script:IsBusy) { return }
    if (-not (Confirm-DiscardDirty)) { return }
    Set-BusyState $true
    try { [void](Load-BcdData -RebuildDiskMap) } finally { Set-BusyState $false }
})
$btnRestore.Add_Click({ Invoke-RestoreFlow })
$btnRestoreAuto.Add_Click({
    if ($script:IsBusy) { return }
    if (-not (Test-Path -LiteralPath $script:AutoBackupDir)) {
        [void](Show-MsgBox -Text (T 'Msg_NoAutoBak' @($script:AutoBackupDir)) -Title (T 'Common_Info') -Icon Information); return
    }
    Invoke-RestoreFlow -InitialDirectory $script:AutoBackupDir
})
$btnAutoBakDir.Add_Click({
    if ($script:IsBusy) { return }
    try {
        Initialize-SecureAdminDir -DirPath $script:AutoBackupDir -AllowUsersRead
        if (-not [string]::IsNullOrWhiteSpace($script:ExplorerExe)) {
            Start-Process -FilePath $script:ExplorerExe -ArgumentList (Format-CliArg $script:AutoBackupDir)
        } else {
            [void](Show-MsgBox -Text $script:AutoBackupDir -Title (T 'Top_AutoBakDir') -Icon Information)
        }
    } catch { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Top_AutoBakDir'), $_.Exception.Message)) -Title (T 'Common_Error') -Icon Error) }
})
$btnOpenStore.Add_Click({
    if ($script:IsBusy) { return }
    if (-not (Confirm-DiscardDirty)) { return }
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = T 'Dlg_OpenBcdTitle'; $dlg.Filter = "$(T 'Flt_BcdOpen')|BCD;*.bcd|$(T 'Flt_All')|*.*"; $dlg.CheckFileExists = $true
    $dlgResult = $dlg.ShowDialog($form); $openFile = $dlg.FileName; $dlg.Dispose()
    if ($dlgResult -eq 'OK') {
        # [#2] 攔截將目前本機活體系統 BCD 當成離線檔案開啟
        if (Test-IsLiveBcdFile -CandidatePath $openFile) {
            Add-Log "[BLOCKED] Prevented opening live system BCD as offline store: $openFile"
            [void](Show-MsgBox -Text (T 'Msg_LiveAsOffline') -Title (T 'Common_Warn') -Icon Warning)
            return
        }
        Set-BusyState $true
        try {
            $prevOff = $script:IsOffline; $prevPath = $script:StorePath; $prevLoadStatus = $script:LoadStatus
            $script:StorePath = $openFile; $script:IsOffline = $true
            Add-Log "[Mode] Opening offline BCD: $($script:StorePath)"
            if (-not (Load-BcdData)) {
                # [0.12rc N9] Load-BcdData 為交易式載入，失敗時舊資料仍在；還原模式旗標即可，不需重複重載
                $script:IsOffline = $prevOff; $script:StorePath = $prevPath; $script:LoadStatus = $prevLoadStatus
                Add-Log '[Mode] Offline load failed, reverted to previous mode without reload.'
                Update-ModeBanner; Update-DirtyButtons
                Update-Status (T 'Status_Loaded' @($script:MenuOrder.Count, $script:FwOrder.Count, $script:EntryList.Count, (Get-WarnCount)))
            }
        } finally {
            Set-BusyState $false
        }
    }
})
$btnLiveStore.Add_Click({
    if ($script:IsBusy) { return }
    if (-not (Confirm-DiscardDirty)) { return }
    Set-BusyState $true
    try {
        $prevOff = $script:IsOffline; $prevPath = $script:StorePath; $prevLoadStatus = $script:LoadStatus
        $script:StorePath = ''; $script:IsOffline = $false
        Add-Log '[Mode] Switched to local BCD'
        if (-not (Load-BcdData)) {
            $script:IsOffline = $prevOff; $script:StorePath = $prevPath; $script:LoadStatus = $prevLoadStatus
            Add-Log '[Mode] Live load failed, reverted to previous mode without reload.'
            Update-ModeBanner; Update-DirtyButtons
        }
    } finally {
        Set-BusyState $false
    }
})
$btnBackup.Add_Click({
    if ($script:IsBusy) { return }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Title = T 'Dlg_SaveBcdTitle'; $dlg.FileName = "bcd_backup_$(Get-Date -Format 'yyyyMMdd_HHmm').bcd"
    $dlg.Filter = "$(T 'Flt_Bcd')|*.bcd|$(T 'Flt_All')|*.*"
    $dlgResult = $dlg.ShowDialog($form); $bakFile = $dlg.FileName; $dlg.Dispose()
    if ($dlgResult -eq 'OK') {
        if (-not (Test-NoReparsePoint $bakFile)) {
            [void](Show-MsgBox -Text (T 'Msg_BakFail' @('ReparsePoint (symlink/junction) detected at destination.')) -Title (T 'Common_Error') -Icon Error); return
        }
        Set-BusyState $true
        $tmpFile = ''
        try {
            # [0.12rc N8] 同目錄 GUID 暫存檔 + ReparsePoint 檢查 + 覆寫前清除 ReadOnly
            $tmpFile = Join-Path ([System.IO.Path]::GetDirectoryName($bakFile)) ('.bcd_tmp_' + [Guid]::NewGuid().ToString('N') + '.tmp')
            if (-not (Test-NoReparsePoint $tmpFile)) { throw 'ReparsePoint detected at backup temp path.' }
            if ($script:IsOffline) {
                if (Test-SameFilePath $bakFile $script:StorePath) { [void](Show-MsgBox -Text (T 'Msg_SamePathBak') -Title (T 'Common_Warn') -Icon Warning); return }
                Copy-Item -LiteralPath $script:StorePath -Destination $tmpFile -Force
                $val = Test-ValidBcdFile -FilePath $tmpFile -AllowIncomplete
                if ($val.IsValid) {
                    Remove-ReadOnlyAttribute $bakFile
                    Move-Item -LiteralPath $tmpFile -Destination $bakFile -Force
                    Add-Log "[OfflineBackup] Verified copy $($script:StorePath) -> $bakFile (OK)"
                    [void](Show-MsgBox -Text (T 'Msg_BakSuccess' @($bakFile)) -Title (T 'Common_Done') -Icon Information)
                } else {
                    [void](Show-MsgBox -Text (T 'Msg_BakFail' @($val.RawOutput)) -Title (T 'Common_Error') -Icon Error)
                }
            } else {
                $res = Invoke-BcdWriteChecked @('/export', $tmpFile)
                if ($res.TimedOut) { return }
                if ($res.ExitCode -eq 0 -and [System.IO.File]::Exists($tmpFile)) {
                    $val = Test-ValidBcdFile -FilePath $tmpFile -AllowIncomplete
                    if ($val.IsValid) {
                        Remove-ReadOnlyAttribute $bakFile
                        Move-Item -LiteralPath $tmpFile -Destination $bakFile -Force
                        [void](Show-MsgBox -Text (T 'Msg_BakSuccess' @($bakFile)) -Title (T 'Common_Done') -Icon Information)
                    } else {
                        [void](Show-MsgBox -Text (T 'Msg_BakFail' @($val.RawOutput)) -Title (T 'Common_Error') -Icon Error)
                    }
                } else {
                    [void](Show-MsgBox -Text (T 'Msg_BakFail' @($res.Output)) -Title (T 'Common_Error') -Icon Error)
                }
            }
        } catch { [void](Show-MsgBox -Text (T 'Msg_BakFail' @($_.Exception.Message)) -Title (T 'Common_Error') -Icon Error) }
        finally {
            if ($tmpFile -and [System.IO.File]::Exists($tmpFile) -and (Test-NoReparsePoint $tmpFile)) {
                try { Remove-Item -LiteralPath $tmpFile -Force -ErrorAction SilentlyContinue } catch {}
            }
            Set-BusyState $false
        }
    }
})
$btnExportRpt.Add_Click({
    if ($script:IsBusy) { return }
    # [#29] 匯出診斷報告前提醒內含敏感路徑與 GUID
    if ((Show-MsgBox -Text (T 'Msg_ExportPrivacy') -Title (T 'Common_Warn') -Buttons YesNo -Icon Question -DefaultButton Button2) -ne 'Yes') { return }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Title = T 'Dlg_ExportRptTitle'; $dlg.FileName = "bcd_report_$(Get-Date -Format 'yyyyMMdd_HHmm').txt"
    $dlg.Filter = "$(T 'Flt_Txt')|*.txt|$(T 'Flt_All')|*.*"
    $dlgResult = $dlg.ShowDialog($form); $rptFile = $dlg.FileName; $dlg.Dispose()
    if ($dlgResult -eq 'OK') {
        if (-not (Test-NoReparsePoint $rptFile)) {
            [void](Show-MsgBox -Text (T 'Msg_WriteFail' @('ReparsePoint (symlink/junction) detected at destination.')) -Title (T 'Common_Error') -Icon Error); return
        }
        Set-BusyState $true
        try {
            $sb = New-Object System.Text.StringBuilder
            [void]$sb.AppendLine('==================================================')
            [void]$sb.AppendLine("BCD / UEFI Diagnostic Report v$($script:AppVersion) - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
            [void]$sb.AppendLine("Project: https://$($script:RepoUrl)")
            [void]$sb.AppendLine("Mode: $(if ($script:IsOffline) { "Offline ($($script:StorePath))" } else { 'Local System BCD' })")
            [void]$sb.AppendLine("Env: WinPE=$($script:IsWinPE) / RealOEM=$($script:RealOemCp) / UTF8Console=$($script:UseUtf8Console) / UILang=$($script:Lang)")
            [void]$sb.AppendLine('==================================================')
            [void]$sb.AppendLine('')
            $r1 = Invoke-BcdEdit @('/enum', 'all', '/v') -QuietLog
            [void]$sb.AppendLine('--- [bcdedit /enum all /v] ---'); [void]$sb.AppendLine($r1.Output)
            if (-not $script:IsOffline) {
                $r2 = Invoke-BcdEdit @('/enum', 'firmware', '/v') -QuietLog
                [void]$sb.AppendLine(''); [void]$sb.AppendLine('--- [bcdedit /enum firmware /v] ---'); [void]$sb.AppendLine($r2.Output)
            }
            Remove-ReadOnlyAttribute $rptFile
            [System.IO.File]::WriteAllText($rptFile, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
            [void](Show-MsgBox -Text (T 'Msg_RptSuccess' @($rptFile)) -Title (T 'Common_Done') -Icon Information)
        } catch { [void](Show-MsgBox -Text (T 'Msg_WriteFail' @($_.Exception.Message)) -Title (T 'Common_Error') -Icon Error) }
        finally { Set-BusyState $false }
    }
})

# 分頁 1 ({bootmgr}) 事件
$btnTopAndDef.Add_Click({
    if ($script:IsBusy) { return }
    if ($lvMenu.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }
    if (-not (Confirm-DiscardDirty)) { return }
    $id = [string]$lvMenu.SelectedItems[0].Tag; $name = [string]$lvMenu.SelectedItems[0].SubItems[2].Text
    if ($script:ProtectedIds -contains $id) { [void](Show-MsgBox -Text (T 'Msg_ProtNoDef') -Title (T 'Common_Warn') -Icon Warning); return }
    if ($script:Entries.ContainsKey($id) -and ($script:Entries[$id].Unidentified -or $script:Entries[$id].PartialParse)) {
        [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning); return
    }
    $diag = Get-EntryDiagnosis $id
    if ($diag.Level -in @('Warn', 'Error')) {
        if ((Show-MsgBox -Text (T 'Msg_WarnDefAsk' @($name, $diag.Text)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    } elseif ($script:Entries.ContainsKey($id) -and (-not $script:Entries[$id].IsOsLoader)) {
        if ((Show-MsgBox -Text (T 'Msg_NonOsDefAsk' @($name, $script:Entries[$id].Type)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button2) -ne 'Yes') { return }
    }
    if ((-not $script:TimeoutInfinite) -and $script:Timeout -eq 0 -and (-not $script:IsOffline) -and $script:CurrentId -and ($id -ne $script:CurrentId)) {
        if ((Show-MsgBox -Text (T 'Msg_ZeroSecDefWarn' @($name)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    }
    Set-BusyState $true
    try {
        if (-not (Confirm-AutoBackupOrAsk)) { return }
        $r1 = Invoke-BcdWriteChecked @('/displayorder', $id, '/addfirst')
        if ($r1.TimedOut) { return }
        if ($r1.ExitCode -ne 0) { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_TopAndDef'), $r1.Output)) -Title (T 'Common_Error') -Icon Error); return }
        $r2 = Invoke-BcdWriteChecked @('/default', $id)
        if ($r2.TimedOut) { return }
        [void](Load-BcdData -SelectMenuId $id)
        if ($r2.ExitCode -eq 0) { Update-Status (T 'St_TopAndDefOk' @($name)) }
        else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_SetDefault'), $r2.Output)) -Title (T 'Common_Warn') -Icon Warning) }
    } finally { Set-BusyState $false }
})
$btnMoveTop.Add_Click({    Move-ListOrder -ListView $lvMenu -OrderList $script:MenuOrder -Dir 'Top'    -IsFirmware $false })
$btnMoveUp.Add_Click({     Move-ListOrder -ListView $lvMenu -OrderList $script:MenuOrder -Dir 'Up'     -IsFirmware $false })
$btnMoveDown.Add_Click({   Move-ListOrder -ListView $lvMenu -OrderList $script:MenuOrder -Dir 'Down'   -IsFirmware $false })
$btnMoveBottom.Add_Click({ Move-ListOrder -ListView $lvMenu -OrderList $script:MenuOrder -Dir 'Bottom' -IsFirmware $false })
$btnRevertOrder.Add_Click({
    if ($script:IsBusy -or (-not $script:OrderDirty)) { return }
    $curSel = if ($lvMenu.SelectedItems.Count -gt 0) { [string]$lvMenu.SelectedItems[0].Tag } else { '' }
    $script:MenuOrder.Clear(); foreach ($x in $script:SavedMenuOrder) { [void]$script:MenuOrder.Add($x) }
    Render-MenuList -SelectId $curSel; Update-Status (T 'St_RevertedMenu')
})
$btnSaveOrder.Add_Click({
    if ($script:IsBusy -or (-not $script:OrderDirty) -or $script:MenuOrder.Count -eq 0) { return }
    if (-not (Confirm-DiscardDirty -IgnoreMenu)) { return }
    $clean = Get-CleanedOrderForSave -Items @($script:MenuOrder.ToArray())
    if ($clean.Action -eq 'Cancel') { return }
    Set-BusyState $true
    try {
        if (-not (Test-OrderStillFresh -Scope Menu)) { return }
        if (-not (Confirm-AutoBackupOrAsk)) { return }
        $res = Invoke-BcdWriteChecked (@('/displayorder') + @($clean.Items))
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) {
            $firstId = $clean.Items[0]
            $askDefault = ($firstId -ne $script:DefaultId) -and $script:Entries.ContainsKey($firstId) -and $script:Entries[$firstId].IsOsLoader -and (-not $script:Entries[$firstId].Unidentified) -and (-not $script:Entries[$firstId].PartialParse) -and ($script:ProtectedIds -notcontains $firstId)
            $firstDesc = if ($script:Entries.ContainsKey($firstId)) { Get-EntryDisplayName $script:Entries[$firstId] } else { $firstId }
            [void](Load-BcdData); Update-Status (T 'St_OrderSaved')
            if ($askDefault -and ((Show-MsgBox -Text (T 'Msg_AskSyncDef' @($firstDesc)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button1) -eq 'Yes')) {
                $rDef = Invoke-BcdWriteChecked @('/default', $firstId)
                if (-not $rDef.TimedOut -and $rDef.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_TopAndDefOk' @($firstDesc)) }
            }
        } else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_SaveOrder'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})
$btnSetDefault.Add_Click({
    if ($script:IsBusy) { return }
    if ($lvMenu.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }
    if (-not (Confirm-DiscardDirty)) { return }
    $id = $lvMenu.SelectedItems[0].Tag; $name = $lvMenu.SelectedItems[0].SubItems[2].Text
    if ($script:ProtectedIds -contains $id) { [void](Show-MsgBox -Text (T 'Msg_ProtNoDef') -Title (T 'Common_Warn') -Icon Warning); return }
    if ($script:Entries.ContainsKey($id) -and ($script:Entries[$id].Unidentified -or $script:Entries[$id].PartialParse)) {
        [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning); return
    }
    $diag = Get-EntryDiagnosis $id
    if ($diag.Level -in @('Warn', 'Error')) {
        if ((Show-MsgBox -Text (T 'Msg_WarnDefAsk' @($name, $diag.Text)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    } elseif ($script:Entries.ContainsKey($id) -and (-not $script:Entries[$id].IsOsLoader)) {
        if ((Show-MsgBox -Text (T 'Msg_NonOsDefAsk' @($name, $script:Entries[$id].Type)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button2) -ne 'Yes') { return }
    }
    if ((-not $script:TimeoutInfinite) -and $script:Timeout -eq 0 -and (-not $script:IsOffline) -and $script:CurrentId -and ($id -ne $script:CurrentId)) {
        if ((Show-MsgBox -Text (T 'Msg_ZeroSecDefWarn' @($name)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    }
    Set-BusyState $true
    try {
        $res = Invoke-BcdWriteChecked @('/default', $id)
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_DefaultSet' @($name, $id)) }
        else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_SetDefault'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})
$btnBootSeq.Add_Click({
    if ($script:IsBusy) { return }
    if ($lvMenu.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }
    if (-not (Confirm-DiscardDirty)) { return }
    $id = $lvMenu.SelectedItems[0].Tag; $name = $lvMenu.SelectedItems[0].SubItems[2].Text
    if ($script:ProtectedIds -contains $id) { [void](Show-MsgBox -Text (T 'Msg_ProtNoDef') -Title (T 'Common_Warn') -Icon Warning); return }
    if ($script:Entries.ContainsKey($id) -and ($script:Entries[$id].Unidentified -or $script:Entries[$id].PartialParse)) {
        [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning); return
    }
    if ($script:Entries.ContainsKey($id) -and ($script:Entries[$id].IsResume -or $script:Entries[$id].IsWinRe -or $script:Entries[$id].IsDeviceOptions)) {
        [void](Show-MsgBox -Text (T 'Msg_AddBadType' @($name, $script:Entries[$id].Type)) -Title (T 'Common_Warn') -Icon Warning); return
    }
    if ($script:BootSeqId -and ($script:BootSeqId -ne $id)) {
        if ((Show-MsgBox -Text (T 'Msg_OverSeqAsk' @($script:BootSeqId, $name)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button2) -ne 'Yes') { return }
    }
    Set-BusyState $true
    try {
        $res = Invoke-BcdWriteChecked @('/bootsequence', $id)
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_SeqSet' @($name)) }
        else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_BootSeq'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})
$btnClearBootSeq.Add_Click({
    if ($script:IsBusy) { return }
    if (-not (Confirm-DiscardDirty)) { return }
    if ([string]::IsNullOrWhiteSpace($script:BootSeqId)) { Update-Status (T 'St_SeqNone'); return }
    Set-BusyState $true
    try {
        $res = Invoke-BcdWriteChecked @('/deletevalue', '{bootmgr}', 'bootsequence')
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_SeqCleared') }
        else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_ClearBootSeq'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})
$btnRenameMenu.Add_Click({ if ($lvMenu.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }; Invoke-RenameById $lvMenu.SelectedItems[0].Tag })
$btnHideEntry.Add_Click({
    if ($script:IsBusy) { return }
    if ($lvMenu.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }
    if (-not (Confirm-DiscardDirty)) { return }
    if ($script:MenuOrder.Count -le 1) { [void](Show-MsgBox -Text (T 'Msg_MinOneMenu') -Title (T 'Common_Warn') -Icon Warning); return }
    $id = $lvMenu.SelectedItems[0].Tag; $name = $lvMenu.SelectedItems[0].SubItems[2].Text; $wasDef = ($id -eq $script:DefaultId)
    if ($script:Entries.ContainsKey($id) -and ($script:Entries[$id].Unidentified -or $script:Entries[$id].PartialParse)) {
        [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning); return
    }
    $reasons = @(Get-CurrentBootPathReasons -Id $id -Action 'HideMenu')
    if ($reasons.Count -gt 0) {
        if (-not (Confirm-TripleDanger -ActionLabel (T 'Act_HideMenu') -TargetLabel $name -TargetId $id -Reasons $reasons)) { return }
    } else {
        if ((Show-MsgBox -Text (T 'Msg_HideMenuAsk' @($name)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button2) -ne 'Yes') { return }
    }
    Set-BusyState $true
    try {
        # [0.12rc N2] 備份移入 busy 鎖內；高風險隱藏備份失敗須明確確認
        if ($reasons.Count -gt 0) {
            if (-not (Confirm-AutoBackupOrAsk -FailKey 'Msg_HideBakFailAsk')) { return }
        }
        # [E1 + 0.12rc #8] 隱藏項目前先清除相符的單次開機 bootsequence，失敗即中止
        if ($id -eq $script:BootSeqId) {
            $rSeq = Invoke-BcdWriteChecked @('/deletevalue', '{bootmgr}', 'bootsequence')
            if ($rSeq.TimedOut) { return }
            if ($rSeq.ExitCode -ne 0) { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_ClearBootSeq'), $rSeq.Output)) -Title (T 'Common_Error') -Icon Error); return }
        }
        $res = Invoke-BcdWriteChecked @('/displayorder', $id, '/remove')
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) {
            [void](Load-BcdData); Update-Status (T 'St_HiddenMenu' @($name))
            if ($wasDef -and $script:MenuOrder.Count -gt 0) {
                $nf = [string]$script:MenuOrder[0]
                if ($script:Entries.ContainsKey($nf) -and $script:Entries[$nf].IsOsLoader -and (-not $script:Entries[$nf].Unidentified) -and (-not $script:Entries[$nf].PartialParse) -and ($script:ProtectedIds -notcontains $nf)) {
                    $nfName = Get-EntryDisplayName $script:Entries[$nf]
                    if ((Show-MsgBox -Text (T 'Msg_HideDefSync' @($nfName)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button1) -eq 'Yes') {
                        $rDef = Invoke-BcdWriteChecked @('/default', $nf)
                        if (-not $rDef.TimedOut -and $rDef.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_DefaultSet' @($nfName, $nf)) }
                    }
                }
            }
        } else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_HideMenu'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})

# 分頁 2 ({fwbootmgr}) 事件
$btnFwTop.Add_Click({    Move-ListOrder -ListView $lvFw -OrderList $script:FwOrder -Dir 'Top'    -IsFirmware $true })
$btnFwUp.Add_Click({     Move-ListOrder -ListView $lvFw -OrderList $script:FwOrder -Dir 'Up'     -IsFirmware $true })
$btnFwDown.Add_Click({   Move-ListOrder -ListView $lvFw -OrderList $script:FwOrder -Dir 'Down'   -IsFirmware $true })
$btnFwBottom.Add_Click({ Move-ListOrder -ListView $lvFw -OrderList $script:FwOrder -Dir 'Bottom' -IsFirmware $true })
$btnFwRevert.Add_Click({
    if ($script:IsBusy -or (-not $script:FwOrderDirty)) { return }
    $curSel = if ($lvFw.SelectedItems.Count -gt 0) { [string]$lvFw.SelectedItems[0].Tag } else { '' }
    $script:FwOrder.Clear(); foreach ($x in $script:SavedFwOrder) { [void]$script:FwOrder.Add($x) }
    Render-FwList -SelectId $curSel; Update-Status (T 'St_RevertedFw')
})
$btnFwSave.Add_Click({
    if ($script:IsBusy -or (-not $script:FwOrderDirty) -or $script:FwOrder.Count -eq 0) { return }
    if (-not (Confirm-DiscardDirty -IgnoreFw)) { return }
    $clean = Get-CleanedOrderForSave -Items @($script:FwOrder.ToArray())
    if ($clean.Action -eq 'Cancel') { return }
    $nf = $clean.Items[0]
    $isWin = ($nf -eq $script:BootMgrId) -or ($script:Entries.ContainsKey($nf) -and $script:Entries[$nf].IsWinEfiPath)
    if (-not $isWin) {
        $fName = if ($script:Entries.ContainsKey($nf)) { Get-EntryDisplayName $script:Entries[$nf] } else { $nf }
        if ((Show-MsgBox -Text (T 'Msg_FwNonWinFirst' @($fName)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    }
    if (-not (Confirm-BitLockerRisk (T 'Act_BlFwOrder'))) { return }
    Set-BusyState $true
    try {
        if (-not (Test-OrderStillFresh -Scope Firmware)) { return }
        $txId = "{0}_{1}" -f (Get-Date -Format 'yyyyMMdd_HHmmss'), ([Guid]::NewGuid().ToString('N').Substring(0, 8))
        if (-not (Confirm-AutoBackupOrAsk -TxId $txId -IncludeFwSnap)) { return }
        $res = Invoke-BcdWriteChecked (@('/set', '{fwbootmgr}', 'displayorder') + @($clean.Items))
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_FwOrderSaved') }
        else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_FwSave'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})
$btnFwSeq.Add_Click({
    if ($script:IsBusy) { return }
    if ($lvFw.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }
    if (-not (Confirm-DiscardDirty)) { return }
    $id = $lvFw.SelectedItems[0].Tag; $name = $lvFw.SelectedItems[0].SubItems[2].Text
    if ($script:Entries.ContainsKey($id) -and ($script:Entries[$id].Unidentified -or $script:Entries[$id].PartialParse)) {
        [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning); return
    }
    if ($script:Entries.ContainsKey($id) -and ($script:Entries[$id].IsResume -or $script:Entries[$id].IsWinRe -or $script:Entries[$id].IsDeviceOptions)) {
        [void](Show-MsgBox -Text (T 'Msg_AddBadType' @($name, $script:Entries[$id].Type)) -Title (T 'Common_Warn') -Icon Warning); return
    }
    if ($script:FwBootSeqId -and ($script:FwBootSeqId -ne $id)) {
        if ((Show-MsgBox -Text (T 'Msg_OverSeqAsk' @($script:FwBootSeqId, $name)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button2) -ne 'Yes') { return }
    }
    Set-BusyState $true
    try {
        $res = Invoke-BcdWriteChecked @('/set', '{fwbootmgr}', 'bootsequence', $id)
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_SeqSet' @($name)) }
        else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_FwSeq'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})
$btnFwClearSeq.Add_Click({
    if ($script:IsBusy) { return }
    if (-not (Confirm-DiscardDirty)) { return }
    if ([string]::IsNullOrWhiteSpace($script:FwBootSeqId)) { Update-Status (T 'St_SeqNone'); return }
    Set-BusyState $true
    try {
        $res = Invoke-BcdWriteChecked @('/deletevalue', '{fwbootmgr}', 'bootsequence')
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_SeqCleared') }
        else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_FwClearSeq'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})
$btnRenameFw.Add_Click({ if ($lvFw.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }; Invoke-RenameById $lvFw.SelectedItems[0].Tag })
$btnFwHide.Add_Click({
    if ($script:IsBusy) { return }
    if ($lvFw.SelectedIndices.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }
    if (-not (Confirm-DiscardDirty)) { return }
    if ($script:FwOrder.Count -le 1) { [void](Show-MsgBox -Text (T 'Msg_MinOneFw') -Title (T 'Common_Warn') -Icon Warning); return }
    $idx = $lvFw.SelectedIndices[0]; $id = $script:FwOrder[$idx]; $name = $lvFw.SelectedItems[0].SubItems[2].Text
    if ($script:Entries.ContainsKey($id) -and ($script:Entries[$id].Unidentified -or $script:Entries[$id].PartialParse)) {
        [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning); return
    }
    $reasons = @(Get-CurrentBootPathReasons -Id $id -Action 'HideFw')
    if ($reasons.Count -gt 0) {
        if (-not (Confirm-TripleDanger -ActionLabel (T 'Act_HideFw') -TargetLabel $name -TargetId $id -Reasons $reasons -FirmwareLevel)) { return }
    } else {
        if (-not (Confirm-BitLockerRisk (T 'Act_BlFwHide' @($name)))) { return }
        if ((Show-MsgBox -Text (T 'Msg_HideFwAsk' @($name)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button2) -ne 'Yes') { return }
    }
    $remain = @(); for ($i = 0; $i -lt $script:FwOrder.Count; $i++) { if ($i -ne $idx) { $remain += [string]$script:FwOrder[$i] } }
    $clean = Get-CleanedOrderForSave -Items $remain
    if ($clean.Action -eq 'Cancel') { return }
    Set-BusyState $true
    try {
        if (-not (Test-OrderStillFresh -Scope Firmware)) { return }
        $txId = "{0}_{1}" -f (Get-Date -Format 'yyyyMMdd_HHmmss'), ([Guid]::NewGuid().ToString('N').Substring(0, 8))
        if (-not (Confirm-AutoBackupOrAsk -TxId $txId -IncludeFwSnap)) { return }
        # [E1 + 0.12rc #8] 隱藏 UEFI 項目前清除相符的 fwbootmgr bootsequence，失敗即中止
        if ($id -eq $script:FwBootSeqId) {
            $rSeq = Invoke-BcdWriteChecked @('/deletevalue', '{fwbootmgr}', 'bootsequence')
            if ($rSeq.TimedOut) { return }
            if ($rSeq.ExitCode -ne 0) { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_FwClearSeq'), $rSeq.Output)) -Title (T 'Common_Error') -Icon Error); return }
        }
        $res = Invoke-BcdWriteChecked (@('/set', '{fwbootmgr}', 'displayorder') + @($clean.Items))
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_HiddenFw' @($name)) }
        else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_FwHide'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})

# 分頁 3 (All Entries) 事件
$btnAddToMenu.Add_Click({
    if ($script:IsBusy) { return }
    if ($lvAll.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }
    if (-not (Confirm-DiscardDirty)) { return }
    $id = $lvAll.SelectedItems[0].Tag
    if (-not $script:Entries.ContainsKey($id)) { [void](Show-MsgBox -Text (T 'Msg_AddOrphan') -Title (T 'Common_Warn') -Icon Warning); return }
    if ($script:ProtectedIds -contains $id)    { [void](Show-MsgBox -Text (T 'Msg_AddProtMenu') -Title (T 'Common_Info') -Icon Information); return }
    if ($script:MenuOrder.Contains($id))       { Update-Status (T 'St_AlreadyInMenu'); return }
    $entry = $script:Entries[$id]; $eName = Get-EntryDisplayName $entry
    if ($entry.Unidentified -or $entry.PartialParse) { [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning); return }
    if ($entry.IsResume -or $entry.IsDeviceOptions -or $entry.IsWinRe) { [void](Show-MsgBox -Text (T 'Msg_AddBadType' @($eName, $entry.Type)) -Title (T 'Common_Warn') -Icon Warning); return }
    if (-not $entry.IsOsLoader) {
        if ((Show-MsgBox -Text (T 'Msg_AddNonOsAsk' @($eName, $entry.Type)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    }
    Set-BusyState $true
    try {
        if (-not (Confirm-AutoBackupOrAsk)) { return }
        $res = Invoke-BcdWriteChecked @('/displayorder', $id, '/addlast')
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_AddedMenu') }
        else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_AddToMenu'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})
$btnAddToFw.Add_Click({
    if ($script:IsBusy) { return }
    if ($lvAll.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }
    if (-not (Confirm-DiscardDirty)) { return }
    if ($script:IsOffline -or (-not $script:HasUefi)) { Update-Status (T 'St_NoUefiMode'); return }
    $id = $lvAll.SelectedItems[0].Tag
    if (-not $script:Entries.ContainsKey($id)) { [void](Show-MsgBox -Text (T 'Msg_AddOrphan') -Title (T 'Common_Warn') -Icon Warning); return }
    if ($id -eq $script:FwBootMgrId)           { [void](Show-MsgBox -Text (T 'Msg_AddFwSelf') -Title (T 'Common_Info') -Icon Information); return }
    if ($script:FwOrder.Contains($id))         { Update-Status (T 'St_AlreadyInFw'); return }
    $entry = $script:Entries[$id]; $eName = Get-EntryDisplayName $entry
    if ($entry.Unidentified -or $entry.PartialParse) { [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning); return }
    if ($entry.IsResume -or $entry.IsDeviceOptions -or $entry.IsWinRe -or ($script:NonRenameableIds -contains $id)) {
        [void](Show-MsgBox -Text (T 'Msg_AddBadType' @($eName, $entry.Type)) -Title (T 'Common_Warn') -Icon Warning); return
    }
    if ($entry.IsOsLoader) {
        if ((Show-MsgBox -Text (T 'Msg_AddOsToFwAsk' @($eName)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    }
    if (-not (Confirm-BitLockerRisk (T 'Act_BlFwOrder'))) { return }
    $clean = Get-CleanedOrderForSave -Items (@($script:FwOrder.ToArray()) + @($id))
    if ($clean.Action -eq 'Cancel') { return }
    Set-BusyState $true
    try {
        if (-not (Test-OrderStillFresh -Scope Firmware)) { return }
        $txId = "{0}_{1}" -f (Get-Date -Format 'yyyyMMdd_HHmmss'), ([Guid]::NewGuid().ToString('N').Substring(0, 8))
        if (-not (Confirm-AutoBackupOrAsk -TxId $txId -IncludeFwSnap)) { return }
        $res = Invoke-BcdWriteChecked (@('/set', '{fwbootmgr}', 'displayorder') + @($clean.Items))
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_AddedFw') }
        else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_AddToFw'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})
$btnCopyEntry.Add_Click({
    if ($script:IsBusy) { return }
    if ($lvAll.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectOsFirst'); return }
    if (-not (Confirm-DiscardDirty)) { return }
    $id = [string]$lvAll.SelectedItems[0].Tag
    if (-not $script:Entries.ContainsKey($id) -or (-not $script:Entries[$id].IsOsLoader) -or $script:Entries[$id].Unidentified -or $script:Entries[$id].PartialParse) {
        [void](Show-MsgBox -Text (T 'Msg_CopyOnlyOs') -Title (T 'Common_Info') -Icon Information); return
    }
    $e = $script:Entries[$id]
    $newDesc = Show-InputDialog -Title (T 'Dlg_CopyTitle') -Prompt (T 'Dlg_CopyPrompt') -DefaultValue (T 'Dlg_CopyDefault' @((Get-EntryDisplayName $e))) -Hint (T 'Dlg_CopyHint') -MaxLength 120
    if ($null -eq $newDesc) { return }
    $newDesc = ($newDesc -replace '"', "'").Trim()
    if ([string]::IsNullOrWhiteSpace($newDesc)) { [void](Show-MsgBox -Text (T 'Msg_NameEmpty') -Title (T 'Common_Warn') -Icon Warning); return }
    if (-not (Test-SafeDisplayName $newDesc)) { [void](Show-MsgBox -Text (T 'Msg_InvalidNameChars') -Title (T 'Common_Warn') -Icon Warning); return }

    Set-BusyState $true
    try {
        if (-not (Confirm-AutoBackupOrAsk)) { return }
        $res = Invoke-BcdWriteChecked @('/copy', $id, '/d', $newDesc)
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) {
            # [E3] 過濾掉來源 $id，只取 bcdedit 輸出中新建的 GUID
            $newId = ''
            $allMatches = [regex]::Matches($res.Output, '\{[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\}')
            foreach ($m in $allMatches) {
                $cand = $m.Value.ToLowerInvariant()
                if ($cand -ne $id -and (Test-ValidBcdId $cand)) {
                    $newId = $cand
                    break
                }
            }
            if (-not [string]::IsNullOrWhiteSpace($newId)) {
                $rAdd = Invoke-BcdWriteChecked @('/displayorder', $newId, '/addlast')
                if ($rAdd.TimedOut) { return }
            }
            [void](Load-BcdData -SelectAllId $newId); Update-Status (T 'St_Cloned' @($newDesc))
        } else { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Dlg_CopyTitle'), $res.Output)) -Title (T 'Common_Error') -Icon Error) }
    } finally { Set-BusyState $false }
})
$btnRenameAll.Add_Click({ if ($lvAll.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }; Invoke-RenameById $lvAll.SelectedItems[0].Tag })
$btnDeleteEntry.Add_Click({
    if ($script:IsBusy) { return }
    if ($lvAll.SelectedItems.Count -eq 0) { Update-Status (T 'Status_SelectFirst'); return }
    if (-not (Confirm-DiscardDirty)) { return }
    $id = $lvAll.SelectedItems[0].Tag; $name = $lvAll.SelectedItems[0].SubItems[2].Text
    if ($script:ProtectedIds -contains $id) { [void](Show-MsgBox -Text (T 'Msg_DelProt' @($name, $id)) -Title (T 'Common_Warn') -Icon Warning); return }

    if (-not $script:Entries.ContainsKey($id)) {
        # [#28] 殘留項目清除確認預設按鈕改為保守的 Button2（否）
        if ((Show-MsgBox -Text (T 'Msg_DelOrphanAsk' @($name, $id)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button2) -ne 'Yes') { return }
        Set-BusyState $true
        try {
            if ((-not $script:IsOffline) -and $script:FwOrder.Contains($id)) {
                if (-not (Test-OrderStillFresh -Scope Firmware)) { return }
            }
            $txId = "{0}_{1}" -f (Get-Date -Format 'yyyyMMdd_HHmmss'), ([Guid]::NewGuid().ToString('N').Substring(0, 8))
            if (-not (Confirm-AutoBackupOrAsk -TxId $txId -FailKey 'Msg_DelBakFailAsk')) { return }
            $rmErrs = New-Object System.Collections.ArrayList
            if ($script:MenuOrder.Contains($id)) {
                $r1 = Invoke-BcdWriteChecked @('/displayorder', $id, '/remove')
                if ($r1.TimedOut) { return }
                if ($r1.ExitCode -ne 0) { [void]$rmErrs.Add("displayorder: $($r1.Output)") }
            }
            if ((-not $script:IsOffline) -and $script:FwOrder.Contains($id)) {
                [void](New-FwStateSnapshot -TxId $txId)
                $remFw = @($script:FwOrder | Where-Object { $_ -ne $id })
                $r2 = if ($remFw.Count -gt 0) { Invoke-BcdWriteChecked (@('/set', '{fwbootmgr}', 'displayorder') + $remFw) } else { Invoke-BcdWriteChecked @('/deletevalue', '{fwbootmgr}', 'displayorder') }
                if ($r2.TimedOut) { return }
                if ($r2.ExitCode -ne 0) { [void]$rmErrs.Add("fwbootmgr: $($r2.Output)") }
            }
            [void](Load-BcdData)
            if ($rmErrs.Count -gt 0) { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_DeleteEntry'), ($rmErrs -join "`r`n"))) -Title (T 'Common_Error') -Icon Error) }
            else { Update-Status (T 'St_OrphanCleared' @($id)) }
        } finally { Set-BusyState $false }
        return
    }

    $entry = $script:Entries[$id]
    if ($entry.Unidentified -or $entry.PartialParse) {
        [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning); return
    }
    # [SEC-04] 若項目為被現存 OS 參照的 WinRE 修復環境或休眠還原物件，額外警告
    if ($entry.IsWinRe -or $script:WinReRefIds.ContainsKey($id)) {
        if ((Show-MsgBox -Text (T 'Msg_DelWinReAsk' @($name, $id)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    } elseif ($entry.IsResume -or $script:HibernateRefIds.ContainsKey($id)) {
        if ((Show-MsgBox -Text (T 'Msg_DelHibernateAsk' @($name, $id)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    }

    $wasDef  = ($id -eq $script:DefaultId)
    $delIsFw = ($script:FwOrder.Contains($id)) -or $entry.IsFirmwareApp -or $entry.IsWinEfiPath
    $reasons = @(Get-CurrentBootPathReasons -Id $id -Action 'Delete')
    if ($reasons.Count -gt 0) {
        if (-not (Confirm-TripleDanger -ActionLabel (T 'Act_Delete') -TargetLabel $name -TargetId $id -Reasons $reasons -FirmwareLevel:$delIsFw)) { return }
    } else {
        if ($delIsFw) {
            $tgtDrv = if ($entry.OsDevice -match '(?i)^partition=([A-Za-z]:)$') { $Matches[1] } else { '' }
            if (-not (Confirm-BitLockerRisk -ActionDesc (T 'Act_BlFwDel' @($name)) -TargetDrive $tgtDrv)) { return }
        }
        $note = if ($delIsFw) { T 'Msg_DelNoteFw' } else { T 'Msg_DelNoteBcd' }
        if ((Show-MsgBox -Text (T 'Msg_DelAsk' @($note, $name, $id)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    }

    Set-BusyState $true
    try {
        # [SEC-05 + #15 + 0.12rc] 刪除前自動備份/快照失敗須明確二次確認，並共用交易 ID
        $txId = "{0}_{1}" -f (Get-Date -Format 'yyyyMMdd_HHmmss'), ([Guid]::NewGuid().ToString('N').Substring(0, 8))
        if ((-not $script:IsOffline) -and $delIsFw) {
            if (-not (Confirm-AutoBackupOrAsk -TxId $txId -IncludeFwSnap -FailKey 'Msg_DelBakFailAsk')) { return }
        } else {
            if (-not (Confirm-AutoBackupOrAsk -TxId $txId -FailKey 'Msg_DelBakFailAsk')) { return }
        }
        # [0.12rc #8] 清除 bootsequence 失敗即中止刪除，避免留下指向已刪項目的單次開機設定
        if ($id -eq $script:BootSeqId) {
            $rSeq = Invoke-BcdWriteChecked @('/deletevalue', '{bootmgr}', 'bootsequence')
            if ($rSeq.TimedOut) { return }
            if ($rSeq.ExitCode -ne 0) { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_ClearBootSeq'), $rSeq.Output)) -Title (T 'Common_Error') -Icon Error); return }
        }
        if ($id -eq $script:FwBootSeqId) {
            $rSeq = Invoke-BcdWriteChecked @('/deletevalue', '{fwbootmgr}', 'bootsequence')
            if ($rSeq.TimedOut) { return }
            if ($rSeq.ExitCode -ne 0) { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Btn_FwClearSeq'), $rSeq.Output)) -Title (T 'Common_Error') -Icon Error); return }
        }
        $res = Invoke-BcdWriteChecked @('/delete', $id, '/f')
        if ($res.TimedOut) { return }
        if ($res.ExitCode -eq 0) {
            [void](Load-BcdData)
            if ($delIsFw) { Update-Status (T 'St_DeletedFw' @($name)) } else { Update-Status (T 'St_Deleted' @($name, $id)) }
            # [E2] 若刪除的是 {default} 預設系統，詢問將新 #1 設為預設
            if ($wasDef -and $script:MenuOrder.Count -gt 0) {
                $nf = [string]$script:MenuOrder[0]
                if ($script:Entries.ContainsKey($nf) -and $script:Entries[$nf].IsOsLoader -and (-not $script:Entries[$nf].Unidentified) -and (-not $script:Entries[$nf].PartialParse) -and ($script:ProtectedIds -notcontains $nf)) {
                    $nfName = Get-EntryDisplayName $script:Entries[$nf]
                    if ((Show-MsgBox -Text (T 'Msg_DelDefSync' @($nfName)) -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button1) -eq 'Yes') {
                        $rDef = Invoke-BcdWriteChecked @('/default', $nf)
                        if (-not $rDef.TimedOut -and $rDef.ExitCode -eq 0) { [void](Load-BcdData); Update-Status (T 'St_DefaultSet' @($nfName, $nf)) }
                    }
                }
            }
        } else {
            $hint = if ($delIsFw) { T 'Msg_DelFwFailHint' } else { '' }
            [void](Show-MsgBox -Text ((T 'Msg_ActionFail' @((T 'Btn_DeleteEntry'), $res.Output)) + $hint) -Title (T 'Common_Error') -Icon Error)
        }
    } finally { Set-BusyState $false }
})

# 分頁 4 事件（#18 部分失敗逐項回報並保留使用者原意值供重試）
$btnApplyGlobal.Add_Click({
    if ($script:IsBusy) { return }
    if (-not (Confirm-DiscardDirty -IgnoreGlobal)) { return }
    $errors = New-Object System.Collections.ArrayList
    $newInf = $chkNoTimeout.Checked; $newSec = [int]$numTimeout.Value
    $dispTo = [Math]::Min($script:Timeout, [int]$numTimeout.Maximum)
    $newDisp = $chkDispMenu.Checked; $newLoc = Get-SelectedBootLocaleValue
    # [0.12rc #8] 先計算變更欄位，無變更時不建立空備份、不觸發輪替刪除舊備份
    $timeoutChanged = ($newInf -ne $script:TimeoutInfinite) -or ((-not $newInf) -and ($newSec -ne $dispTo))
    $localeChanged  = ($newLoc -ine $script:BootMgrLocale)
    $dispChanged    = ($newDisp -ne $script:DispBootMenu)
    if (-not ($timeoutChanged -or $localeChanged -or $dispChanged)) { Update-Status (T 'St_NoChanges'); return }

    if ((-not $newInf) -and $newSec -eq 0 -and ($script:TimeoutInfinite -or ($newSec -ne $dispTo))) {
        $extra = if ((-not $script:IsOffline) -and $script:CurrentId -and ($script:DefaultId -ne $script:CurrentId)) { T 'Msg_Timeout0Extra' } else { '' }
        if ((Show-MsgBox -Text (T 'Msg_Timeout0Warn' @($extra)) -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    }
    Set-BusyState $true
    try {
        if (-not (Confirm-AutoBackupOrAsk)) { return }
        if ($newInf -ne $script:TimeoutInfinite) {
            $r1 = if ($newInf) { Invoke-BcdWriteChecked @('/deletevalue', '{bootmgr}', 'timeout') } else { Invoke-BcdWriteChecked @('/timeout', $newSec.ToString()) }
            if ($r1.TimedOut) { return }
            if ($r1.ExitCode -ne 0) { [void]$errors.Add("timeout: $($r1.Output)") }
        } elseif ((-not $newInf) -and ($newSec -ne $dispTo)) {
            $r1 = Invoke-BcdWriteChecked @('/timeout', $newSec.ToString())
            if ($r1.TimedOut) { return }
            if ($r1.ExitCode -ne 0) { [void]$errors.Add("timeout: $($r1.Output)") }
        }
        if ($localeChanged) {
            $rLoc = if ([string]::IsNullOrWhiteSpace($newLoc)) { Invoke-BcdWriteChecked @('/deletevalue', '{bootmgr}', 'locale') } else { Invoke-BcdWriteChecked @('/set', '{bootmgr}', 'locale', $newLoc) }
            if ($rLoc.TimedOut) { return }
            if ($rLoc.ExitCode -ne 0) { [void]$errors.Add("locale: $($rLoc.Output)") }
        }
        if ($dispChanged) {
            $r2 = if ($newDisp) { Invoke-BcdWriteChecked @('/set', '{bootmgr}', 'displaybootmenu', 'yes') } else { Invoke-BcdWriteChecked @('/deletevalue', '{bootmgr}', 'displaybootmenu') }
            if ($r2.TimedOut) { return }
            if ($r2.ExitCode -ne 0) { [void]$errors.Add("displaybootmenu: $($r2.Output)") }
        }
        if ($errors.Count -gt 0) {
            [void](Load-BcdData -PreserveGlobalUi)
            [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Adv_ApplyGlobal'), ($errors -join "`r`n"))) -Title (T 'Common_Warn') -Icon Warning)
        } else {
            $script:GlobalDirty = $false
            [void](Load-BcdData)
            Update-Status (T 'St_GlobalSaved')
        }
    } finally { Set-BusyState $false }
})

$btnApplyOsAdv.Add_Click({
    if ($script:IsBusy) { return }
    if (-not (Confirm-DiscardDirty -IgnoreOsAdv)) { return }
    $sel = $cboOsTarget.SelectedItem
    if ($null -eq $sel -or (-not $script:Entries.ContainsKey($sel.Id))) { return }
    $id = $sel.Id; $e = $script:Entries[$id]
    if ($e.Unidentified -or $e.PartialParse) { [void](Show-MsgBox -Text (T 'Msg_ReadOnlyEntry') -Title (T 'Common_Warn') -Icon Warning); return }

    # [0.12rc #7] 與 Dirty/同步共用索引模型；自訂值 (Policy=2 / SafeBoot=4) 未更動時不視為變更、不寫入
    $advIdx = Get-OsEntryAdvIndices $e
    $newPolicy = if ($cboPolicy.SelectedIndex -eq 1) { 'Legacy' } elseif ($cboPolicy.SelectedIndex -eq 0) { 'Standard' } else { [string]$cboPolicy.SelectedItem }
    $policyChanged = ($cboPolicy.SelectedIndex -ne $advIdx.PolicyIndex)

    $curSbRaw = ([string]$e.SafeBoot).Trim().ToLower()
    $newSbMode = $cboSafeBoot.SelectedIndex
    $sbChanged = ($newSbMode -ne $advIdx.SafeBootIndex)

    $curTs = Test-BcdBoolTrue $e.TestSigning; $newTs = $chkTestSign.Checked
    $tsChanged = ($newTs -ne $curTs)
    if (-not ($policyChanged -or $sbChanged -or $tsChanged)) { Update-Status (T 'St_NoChanges'); return }

    $blRisks = @()
    if ($sbChanged -and $newSbMode -in @(1, 2, 3)) { $blRisks += T 'Act_BlSafeBoot' }
    if ($tsChanged -and $newTs)           { $blRisks += T 'Act_BlTestSign' }
    if ($blRisks.Count -gt 0) {
        $tgtDrv = if ($e.OsDevice -match '(?i)^partition=([A-Za-z]:)$') { $Matches[1] } else { '' }
        if (-not (Confirm-BitLockerRisk -ActionDesc ($blRisks -join ', ') -TargetDrive $tgtDrv)) { return }
    }

    Set-BusyState $true
    try {
        if (-not (Confirm-AutoBackupOrAsk)) { return }
        $errors = New-Object System.Collections.ArrayList
        if ($policyChanged -and ($newPolicy -in @('Standard', 'Legacy'))) {
            $r = Invoke-BcdWriteChecked @('/set', $id, 'bootmenupolicy', $newPolicy)
            if ($r.TimedOut) { return }
            if ($r.ExitCode -ne 0) { [void]$errors.Add("bootmenupolicy: $($r.Output)") }
        }
        if ($sbChanged -and ($newSbMode -in @(0, 1, 2, 3))) {
            switch ($newSbMode) {
                0 {
                    if ($curSbRaw) { $r = Invoke-BcdWriteChecked @('/deletevalue', $id, 'safeboot'); if ($r.TimedOut) { return }; if ($r.ExitCode -ne 0) { [void]$errors.Add("safeboot: $($r.Output)") } }
                    if ($e.SafeBootAlternateShell) { $r = Invoke-BcdWriteChecked @('/deletevalue', $id, 'safebootalternateshell'); if ($r.TimedOut) { return }; if ($r.ExitCode -ne 0) { [void]$errors.Add("safebootalternateshell: $($r.Output)") } }
                }
                1 {
                    $r = Invoke-BcdWriteChecked @('/set', $id, 'safeboot', 'Minimal'); if ($r.TimedOut) { return }; if ($r.ExitCode -ne 0) { [void]$errors.Add("safeboot: $($r.Output)") }
                    if ($e.SafeBootAlternateShell) { $r2 = Invoke-BcdWriteChecked @('/deletevalue', $id, 'safebootalternateshell'); if ($r2.TimedOut) { return }; if ($r2.ExitCode -ne 0) { [void]$errors.Add("safebootalternateshell: $($r2.Output)") } }
                }
                2 {
                    $r = Invoke-BcdWriteChecked @('/set', $id, 'safeboot', 'Network'); if ($r.TimedOut) { return }; if ($r.ExitCode -ne 0) { [void]$errors.Add("safeboot: $($r.Output)") }
                    if ($e.SafeBootAlternateShell) { $r2 = Invoke-BcdWriteChecked @('/deletevalue', $id, 'safebootalternateshell'); if ($r2.TimedOut) { return }; if ($r2.ExitCode -ne 0) { [void]$errors.Add("safebootalternateshell: $($r2.Output)") } }
                }
                3 {
                    $r = Invoke-BcdWriteChecked @('/set', $id, 'safeboot', 'Minimal'); if ($r.TimedOut) { return }; if ($r.ExitCode -ne 0) { [void]$errors.Add("safeboot: $($r.Output)") }
                    $r2 = Invoke-BcdWriteChecked @('/set', $id, 'safebootalternateshell', 'Yes'); if ($r2.TimedOut) { return }; if ($r2.ExitCode -ne 0) { [void]$errors.Add("safebootalternateshell: $($r2.Output)") }
                }
            }
        }
        if ($tsChanged) {
            $r = if ($newTs) { Invoke-BcdWriteChecked @('/set', $id, 'testsigning', 'on') } else { Invoke-BcdWriteChecked @('/deletevalue', $id, 'testsigning') }
            if ($r.TimedOut) { return }
            if ($r.ExitCode -ne 0) { [void]$errors.Add("testsigning: $($r.Output)") }
        }

        if ($errors.Count -gt 0) {
            [void](Load-BcdData -KeepOsId $id -PreserveOsUi)
            [void](Show-MsgBox -Text (T 'Msg_AdvPartialFail' @(($errors -join "`r`n"))) -Title (T 'Common_Warn') -Icon Warning)
        } else {
            $script:OsAdvDirty = $false
            [void](Load-BcdData -KeepOsId $id)
            Update-Status (T 'St_OsAdvSaved' @((Get-EntryDisplayName $e)))
            $tips = @()
            if ($sbChanged -and $newSbMode -in @(1, 2, 3)) { $tips += T 'Msg_AdvTipSb' }
            if ($policyChanged -and $script:DefaultId -and ($id -ne $script:DefaultId)) { $tips += T 'Msg_AdvTipPolicy' }
            if ($tips.Count -gt 0) { [void](Show-MsgBox -Text (T 'Msg_AdvTips' @(($tips -join "`r`n• "))) -Title (T 'Common_Info') -Icon Information) }
        }
    } finally { Set-BusyState $false }
})

$btnRebootUefi.Add_Click({
    if ($script:IsBusy) { return }
    if (-not (Confirm-DiscardDirty)) { return }
    if ((Show-MsgBox -Text (T 'Msg_RebootUefiAsk') -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    $r = Invoke-NativeExe -FileName $script:ShutdownExe -Arguments @('/r', '/fw', '/t', '0')
    if ($r.ExitCode -ne 0) { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Adv_RebootUefi'), $r.Output)) -Title (T 'Common_Error') -Icon Error) }
})
$btnRebootAdv.Add_Click({
    if ($script:IsBusy -or $script:IsWinPE) { return }
    if (-not (Confirm-DiscardDirty)) { return }
    if ((Show-MsgBox -Text (T 'Msg_RebootAdvAsk') -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    $r = Invoke-NativeExe -FileName $script:ShutdownExe -Arguments @('/r', '/o', '/t', '0')
    if ($r.ExitCode -ne 0) { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Adv_RebootAdv'), $r.Output)) -Title (T 'Common_Error') -Icon Error) }
})
$btnRebootNow.Add_Click({
    if ($script:IsBusy) { return }
    if (-not (Confirm-DiscardDirty)) { return }
    if ((Show-MsgBox -Text (T 'Msg_RebootNowAsk') -Title (T 'Common_Warn') -Buttons YesNo -Icon Warning -DefaultButton Button2) -ne 'Yes') { return }
    if ($script:IsWinPE -and (-not [string]::IsNullOrWhiteSpace($script:WpeUtilExe))) {
        $r = Invoke-NativeExe -FileName $script:WpeUtilExe -Arguments @('reboot')
        if ($r.ExitCode -eq 0) { return }
        if ([string]::IsNullOrWhiteSpace($script:ShutdownExe)) {
            [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Adv_RebootNow'), $r.Output)) -Title (T 'Common_Error') -Icon Error); return
        }
        Add-Log '[Warning] wpeutil reboot failed; falling back to shutdown.exe.'
    }
    $r = Invoke-NativeExe -FileName $script:ShutdownExe -Arguments @('/r', '/t', '0')
    if ($r.ExitCode -ne 0) { [void](Show-MsgBox -Text (T 'Msg_ActionFail' @((T 'Adv_RebootNow'), $r.Output)) -Title (T 'Common_Error') -Icon Error) }
})

# 分頁 5 (Log) 事件
$btnCopyLog.Add_Click({
    if ($script:txtLog.TextLength -gt 0) {
        try {
            [System.Windows.Forms.Clipboard]::SetText($script:txtLog.Text)
            Update-Status (T 'St_LogCopied')
        } catch {
            [void](Show-MsgBox -Text (T 'Msg_ClipFail' @($_.Exception.Message)) -Title (T 'Common_Warn') -Icon Warning)
        }
    }
})
$btnClearLog.Add_Click({
    $script:LogLines.Clear()
    $script:txtLog.Clear()
    Update-Status (T 'St_LogCleared')
})
$btnExportLog.Add_Click({
    if ($script:IsBusy) { return }
    if ((Show-MsgBox -Text (T 'Msg_ExportPrivacy') -Title (T 'Common_Warn') -Buttons YesNo -Icon Question -DefaultButton Button2) -ne 'Yes') { return }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Title = T 'Dlg_ExportLogTitle'; $dlg.FileName = "bcd_log_$(Get-Date -Format 'yyyyMMdd_HHmm').txt"
    $dlg.Filter = "$(T 'Flt_Txt')|*.txt|$(T 'Flt_All')|*.*"
    $dlgResult = $dlg.ShowDialog($form); $logFile = $dlg.FileName; $dlg.Dispose()
    if ($dlgResult -eq 'OK') {
        if (-not (Test-NoReparsePoint $logFile)) {
            [void](Show-MsgBox -Text (T 'Msg_WriteFail' @('ReparsePoint (symlink/junction) detected at destination.')) -Title (T 'Common_Error') -Icon Error); return
        }
        try {
            Remove-ReadOnlyAttribute $logFile
            [System.IO.File]::WriteAllText($logFile, $script:txtLog.Text, (New-Object System.Text.UTF8Encoding($true)))
            Update-Status (T 'St_LogSaved' @($logFile))
        } catch { [void](Show-MsgBox -Text (T 'Msg_WriteFail' @($_.Exception.Message)) -Title (T 'Common_Error') -Icon Error) }
    }
})

$form.Add_FormClosing({
    param($s, $e)
    if ($script:IsBusy) { $e.Cancel = $true; return }
    if (-not (Confirm-DiscardDirty)) { $e.Cancel = $true }
})

# ===== 啟動 =====
Set-UiLanguage -NewLang $script:Lang
Update-Status (T 'Status_Ready')
Add-Log "=== BCD / UEFI Boot Menu Editor v$($script:AppVersion) ($($script:RepoUrl)) ==="
Add-Log "[Env] Windows $([Environment]::OSVersion.Version.ToString()) / PS $($PSVersionTable.PSVersion) / 64bit=$([Environment]::Is64BitProcess) / WinPE=$($script:IsWinPE) / NativeApi=$($script:NativeApiReady) / RealOEM=$($script:RealOemCp) / UTF8Console=$($script:UseUtf8Console) / Lang=$($script:Lang)"
if ($script:BackupIsRamDisk) {
    Add-Log "[Warning] WinPE running without a persistent writable disk; AutoBackupDir fell back to $($script:AutoBackupDir)."
}
foreach ($iw in $script:I18nWarnings) {
    Add-Log "[I18N Warning] $iw"
}

# [M3] 初始載入期間暫時鎖定視窗，避免 DoEvents 期間誤觸按鈕產生競態
$form.Add_Shown({
    Set-BusyState $true
    $bl = $null
    try {
        Update-TopBarLayout
        Update-Status (T 'Status_Loading')
        [System.Windows.Forms.Application]::DoEvents()
        [void](Load-BcdData)

        Update-Status (T 'Status_CheckingBl')
        [System.Windows.Forms.Application]::DoEvents()
        $bl = Test-BitLockerStatus
        if ($bl.On) {
            $script:BitLockerOn = $true
            Update-ModeBanner
            Add-Log "[Warning] BitLocker state=$($bl.State) ($($bl.Detail))."
        } else {
            Add-Log "[Env] BitLocker: $($bl.Detail)"
        }
        Update-Status (T 'Status_Loaded' @($script:MenuOrder.Count, $script:FwOrder.Count, $script:EntryList.Count, (Get-WarnCount)))
    } finally {
        Set-BusyState $false
    }
    if ($null -ne $bl -and $bl.On) {
        [void](Show-MsgBox -Text (T 'Bl_StartupMsg' @($bl.Detail)) -Title (T 'Bl_StartupTitle') -Icon Warning)
    }
    # [0.12rc N4] WinPE 活體 BCD 通常是 PE 本身的儲存區；啟動時提示改開實體磁碟的離線 BCD
    if ($script:IsWinPE -and (-not $script:IsOffline) -and $script:LoadStatus -ne 'Failed') {
        if ((Show-MsgBox -Text (T 'Msg_WinPeStartupAsk') -Title (T 'Common_Info') -Buttons YesNo -Icon Question -DefaultButton Button2) -eq 'Yes') {
            $btnOpenStore.PerformClick()
        }
    }
})

[void]$form.ShowDialog()

} catch {
    $err = $_.Exception.ToString()
    try {
        $errDir = if (Test-NoReparsePoint $script:AdminDataRoot) { $script:AdminDataRoot } else { $env:TEMP }
        [IO.File]::AppendAllText((Join-Path $errDir 'BCD_GUI_error.log'), ([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss') + "`r`n" + $err + "`r`n================`r`n"))
    } catch {}
    [void][System.Windows.Forms.MessageBox]::Show((T 'Boot_FatalMsg' @($err)), (T 'Boot_FatalTitle'), 'OK', 'Error')
} finally {
    foreach ($f in @($script:UiFonts.ToArray())) {
        try { $f.Dispose() } catch {}
    }
    if ($null -ne $script:LockStream) {
        try { $script:LockStream.Close(); $script:LockStream.Dispose() } catch {}
        if ($script:LockFilePath -and (Test-NoReparsePoint $script:LockFilePath)) {
            try { Remove-Item -LiteralPath $script:LockFilePath -Force -ErrorAction SilentlyContinue } catch {}
        }
    }
    if ($null -ne $script:AppMutex) {
        if ($script:AppMutexOwned) { try { $script:AppMutex.ReleaseMutex() } catch {} }
        try { $script:AppMutex.Dispose() } catch {}
    }
}
#===I18N_BEGIN===
# 注意：每列格式為 KEY|EN|TC|SC，翻譯字串內請勿包含半形管線符號 |
# === 啟動、環境與核心標題 ===
Boot_Title|BCD / UEFI Boot Menu Editor|BCD / UEFI 開機選單完整編輯器|BCD / UEFI 启动菜单完整编辑器
Boot_AdminTag|(Administrator)|（系統管理員）|（管理员）
Boot_OfflineTag|[Offline File]|[離線檔案]|[离线文件]
Boot_ConstrainedLang|System policy restricts PowerShell language mode (current: {0}), preventing the GUI from loading. Please open Command Prompt (CMD) as Administrator and use bcdedit directly.|系統原則限制了 PowerShell 執行模式（目前為：{0}），無法載入圖形介面。請改以系統管理員身分開啟命令提示字元 (CMD) 直接使用 bcdedit 指令。|系统策略限制了 PowerShell 执行模式（当前为：{0}），无法加载图形界面。请改用管理员身份打开命令提示符 (CMD) 直接使用 bcdedit 命令。
Boot_UiErrTitle|Unhandled UI Error|未處理錯誤|未处理的错误
Boot_UiErrMsg|An unexpected UI error occurred (the app can usually continue running):\n{0}|介面發生未預期錯誤（程式通常仍可繼續使用）：\n{0}|界面发生意外错误（程序通常仍可继续使用）：\n{0}
Boot_OsWarnTitle|OS Version Notice|版本提示|版本提示
Boot_OsWarnMsg|This tool is designed for Windows 10 / 11. Your current Windows version is untested; proceed at your own risk.|此工具針對 Windows 10 / 11 設計，目前的 Windows 版本未經測試，請自行承擔風險。|此工具针对 Windows 10 / 11 设计，当前的 Windows 版本未经测试，请自行承担风险。
Boot_NoPath|Original script path ({0}) not found; cannot relaunch as Administrator.|找不到原始腳本路徑 ({0})，無法以管理員身分重新啟動。|找不到原始脚本路径 ({0})，无法以管理员重新启动。
Boot_AdminTitle|Administrator Required|權限不足|权限不足
Boot_AdminMsg|This tool must be run as Administrator.\n\n{0}|本工具必須以系統管理員權限執行。\n\n{0}|本工具必须以管理员权限运行。\n\n{0}
Boot_MutexTitle|Already Running|程式執行中|程序正在运行
Boot_MutexMsg|BCD / UEFI Boot Menu Editor is already running. Do not open multiple instances simultaneously.|BCD / UEFI 開機選單編輯器已在執行中，請勿同時開啟多個視窗。|BCD / UEFI 启动菜单编辑器已在运行中，请勿同时打开多个窗口。
Boot_FatalTitle|Execution Error|執行錯誤|运行错误
Boot_FatalMsg|An unexpected error occurred:\n{0}|程式發生未預期錯誤：\n{0}|程序发生意外错误：\n{0}

# === 頂部工具列與狀態橫幅 ===
Top_Refresh|Refresh (F5)|重新整理 (F5)|刷新 (F5)
Top_Backup|Backup BCD...|備份 BCD...|备份 BCD...
Top_Restore|Restore BCD...|還原 BCD...|还原 BCD...
Top_RestoreAuto|Restore Auto-Backup...|從自動備份還原...|从自动备份还原...
Top_AutoBakDir|Auto-Backup Folder|自動備份夾|自动备份文件夹
Top_OpenStore|Open Offline BCD...|開啟離線 BCD...|打开离线 BCD...
Top_LiveStore|Switch to Local BCD|切回本機 BCD|切回本机 BCD
Top_ExportRpt|Export Report (.txt)|匯出診斷報告 (.txt)|导出诊断报告 (.txt)
Top_TipRestoreAuto|Select a file directly from the auto-backup folder to restore: {0}|直接從自動備份夾選擇檔案還原：{0}|直接从自动备份文件夹选择文件还原：{0}
Top_TipAutoBakDir|Open the admin-only auto-backup folder used before dangerous actions: {0}|開啟危險操作前的管理員專用自動備份資料夾：{0}|打开危险操作前的管理员专用自动备份文件夹：{0}
Top_ModeLive|Mode: Local System BCD{0}|目前模式：本機系統 BCD{0}|当前模式：本机系统 BCD{0}
Top_ModeLiveTip|Editing local Windows system BCD|正在編輯本機 Windows 系統 BCD|正在编辑本机 Windows 系统 BCD
Top_ModeBlTag| [BitLocker Active]| [BitLocker 啟用中]| [BitLocker 已启用]
Top_ModeWinPeTag| [WinPE]| [WinPE 環境]| [WinPE 环境]
Top_ModeOffline|Mode: Offline BCD - {0}|目前模式：離線 BCD — {0}|当前模式：离线 BCD — {0}
Top_Legend|Legend: ■ Green=Current OS  ■ Orange=Suspected Invalid  ■ Red=Orphaned  Blue=Next Boot (Right-click for menu, double-click to rename)|提示：■ 綠底＝目前系統  ■ 橘底＝疑似失效  ■ 紅底＝殘留無定義  藍字＝下次單次開機（右鍵開快捷選單，雙擊改名）|提示：■ 绿底＝当前系统  ■ 橙底＝疑似失效  ■ 红底＝残留无定义  蓝字＝下次单次启动（右键打开快捷菜单，双击重命名）

# === 分頁、詳細區與狀態列 ===
Tab_Menu| 1. Boot Menu ({bootmgr}) | 1. 開機選單 ({bootmgr}) | 1. 启动菜单 ({bootmgr}) 
Tab_Fw| 2. UEFI Firmware ({fwbootmgr}) | 2. UEFI 韌體排序 ({fwbootmgr}) | 2. UEFI 固件排序 ({fwbootmgr}) 
Tab_All| 3. All Entries & Diagnosis | 3. 所有項目與診斷 | 3. 所有项目与诊断 
Tab_Adv| 4. Advanced & Reboot | 4. 進階開機參數與重開機 | 4. 高级启动参数与重启 
Tab_Log| 5. Command Log | 5. 指令紀錄 (Log) | 5. 命令日志 (Log) 
Grp_Detail|Raw BCD Information of Selected Entry (for verifying disk and boot path)|選取項目的完整 BCD 原始資訊（可用於核對磁碟與啟動路徑）|选中项目的完整 BCD 原始信息（可用于核对磁盘与启动路径）
Detail_UnicodeName|[Unicode Name] {0}|[Unicode 名稱] {0}|[Unicode 名称] {0}
Detail_PhysDisk|[Physical Disk] {0} => {1}|[實體硬碟] {0} => {1}|[物理硬盘] {0} => {1}
Detail_Orphan|Identifier: {0}\n(Definition not found in current BCD. This is an orphaned reference and can be safely hidden or removed.)|識別碼：{0}\n（在目前 BCD 中找不到此項目的定義，屬於殘留引用項目，可安全隱藏或移除）|标识符：{0}\n（在当前 BCD 中找不到此项目的定义，属于残留引用项目，可安全隐藏或移除）
Status_Ready|Ready|就緒|就绪
Status_Loading|Loading BCD, UEFI, and disk mapping data...|正在載入 BCD、UEFI 與磁碟對照資料…|正在加载 BCD、UEFI 与磁盘对照数据…
Status_CheckingBl|Checking BitLocker status...|正在檢查 BitLocker 狀態…|正在检查 BitLocker 状态…
Status_Loaded|Loaded: {0} Boot Menu, {1} UEFI Firmware, {2} Total ({3} warning/error).|已載入：開機選單 {0} 項、UEFI 韌體 {1} 項、總計 {2} 項（疑似異常 {3} 項）。|已加载：启动菜单 {0} 项、UEFI 固件 {1} 项、总计 {2} 项（疑似异常 {3} 项）。
Status_LoadFail|Load failed. Check Command Log for details.|載入失敗，請查看指令紀錄。|加载失败，请查看命令日志。
Status_SelectFirst|Please select an entry from the list first.|請先在清單中點選一個項目。|请先在列表中点击选择一个项目。
Status_SelectOsFirst|Please select a Windows OS entry from the list first.|請先在清單中點選一個作業系統項目。|请先在列表中点击选择一个操作系统项目。

# === 清單欄標頭 ===
Col_Num|#|#|#
Col_Tag|Tags|標記|标记
Col_MenuName|Boot Menu Display Name|開機選單顯示名稱|启动菜单显示名称
Col_FwName|UEFI Firmware Entry Name|UEFI 韌體項目名稱|UEFI 固件项目名称
Col_Desc|Description|描述 (Description)|描述 (Description)
Col_Diag|Diagnosis|診斷狀態|诊断状态
Col_Loc|Location / Boot Path|位置 / 啟動路徑|位置 / 启动路径
Col_Guid|Identifier (GUID)|識別碼 (GUID)|标识符 (GUID)
Col_State|Menu Status|選單狀態|菜单状态
Col_Type|Type|類型|类型

# === 按鈕、篩選與右鍵選單 ===
Btn_TopAndDef|Move Top & Set Default|一鍵置頂並設為預設|一键置顶并设为默认
Btn_MoveTop|Move to Top|移到最頂|移到最顶
Btn_MoveUp|Move Up (Ctrl+↑)|向上移動 (Ctrl+↑)|向上移动 (Ctrl+↑)
Btn_MoveDown|Move Down (Ctrl+↓)|向下移動 (Ctrl+↓)|向下移动 (Ctrl+↓)
Btn_MoveBottom|Move to Bottom|移到最底|移到最底
Btn_SaveOrder|Apply Order|套用新順序|应用新顺序
Btn_FwSave|Apply UEFI Order|套用 UEFI 順序|应用 UEFI 顺序
Btn_Revert|Discard Unsaved Order|放棄未套用調整|放弃未应用的调整
Btn_SetDefault|Set as Default|設為預設開機|设为默认启动
Btn_BootSeq|Set Next Boot Only|設為下次單次開機|设为下次单次启动
Btn_ClearBootSeq|Clear Next Boot|清除單次開機指定|清除单次启动指定
Btn_FwSeq|Next UEFI Boot Only|下次單次 UEFI 開機|下次单次 UEFI 启动
Btn_FwClearSeq|Clear UEFI Next Boot|清除 UEFI 單次開機|清除 UEFI 单次启动
Btn_Rename|Rename (F2)...|重新命名 (F2)...|重命名 (F2)...
Btn_HideMenu|Hide from Menu (Keep)|從選單隱藏 (不刪除)|从菜单隐藏 (不删除)
Btn_FwHide|Hide from UEFI Order|從 UEFI 選單隱藏|从 UEFI 菜单隐藏
Btn_AddToMenu|Add to Boot Menu (Bottom)|加回開機選單 (最底)|加回启动菜单 (最底)
Btn_AddToFw|Add to UEFI Order (Bottom)|加回 UEFI 排序 (最底)|加回 UEFI 排序 (最底)
Btn_CopyEntry|Clone for Testing (/copy)...|複製為測試副本 (/copy)...|复制为测试副本 (/copy)...
Btn_DeleteEntry|Delete Entry (Del)|徹底刪除項目 (Del)|彻底删除项目 (Del)
Btn_Clear|Clear|清除|清除
Btn_CopyLog|Copy All Log|複製全部紀錄|复制全部日志
Btn_ClearLog|Clear Log|清除紀錄|清除日志
Btn_ExportLog|Save Log (.txt)|另存紀錄 (.txt)|另存日志 (.txt)
Ctx_CopyGuid|Copy Identifier (GUID)|複製識別碼 (GUID)|复制标识符 (GUID)
Ctx_JumpTab3|Inspect / Delete in Tab 3|在分頁 3 檢視 / 刪除|在标签页 3 查看 / 删除
Lbl_FwNote|Modifies motherboard NVRAM boot order (cannot be restored via BCD backup). Most BIOS menus do not support CJK characters.|此頁修改主機板 NVRAM 開機順序（無法以 BCD 備份還原）。多數 BIOS 不支援中文名稱。|此页修改主板 NVRAM 启动顺序（无法通过 BCD 备份还原）。多数 BIOS 不支持中文名称。
Lbl_SafeNote|Safety Protection:\n• Core system containers cannot be deleted.\n• Deleting current OS, default, last OS, or active bootmgfw.efi requires 3x confirmation and auto-backup.|防呆保護：\n• 核心系統容器禁止刪除。\n• 刪除目前系統、預設項、最後一個系統或有效 bootmgfw.efi 啟動途徑，須通過 3 次確認並自動備份。|防呆保护：\n• 核心系统容器禁止删除。\n• 删除当前系统、默认项、最后一个系统或有效 bootmgfw.efi 启动途径，须通过 3 次确认并自动备份。
Lbl_FilterMode|Category:|分類篩選：|分类筛选：
Lbl_Search|Search:|關鍵字搜尋：|关键字搜索：
Filter_All|All Entries|全部項目|全部项目
Filter_Issues|Warnings / Orphaned Only|僅異常或殘留項目|仅异常或残留项目
Filter_Hidden|Not in Menu Only|僅未在選單項目|仅未在菜单项目
Filter_Os|Windows OS Loaders Only|僅作業系統 (OS Loader)|仅操作系统 (OS Loader)
Filter_Fw|UEFI Firmware Entries Only|僅 UEFI 韌體項目|仅 UEFI 固件项目

# === 分頁 4：進階開機參數與重開機 ===
Adv_GrpGlobal|Global Boot Manager Settings ({bootmgr})|全域開機管理員設定 ({bootmgr})|全局启动管理器设置 ({bootmgr})
Adv_Timeout|Boot Menu Timeout (sec):|開機選單等待秒數 (timeout)：|启动菜单超时秒数 (timeout)：
Adv_NoTimeout|Wait indefinitely (no countdown, remove timeout)|無限等待（不自動倒數，移除 timeout）|无限等待（不自动倒计时，移除 timeout）
Adv_Locale|Boot Menu Language (locale):|開機選單顯示語言 (locale)：|启动菜单显示语言 (locale)：
Adv_LocaleHint|(Set zh-TW or zh-HK if CJK characters show as boxes at boot)|（若實體開機畫面中文變方塊，請設為 zh-TW 或 zh-HK）|（若开机画面中文变方块，请设为 zh-CN / zh-TW）
Adv_LocaleUnset|(Not Set)|(未設定)|(未设置)
Adv_DispMenu|Always show boot menu (displaybootmenu = yes, even with a single OS)|強制顯示開機選單 (displaybootmenu = yes，即使只有單一系統也顯示)|强制显示启动菜单 (displaybootmenu = yes，即使只有一个系统也显示)
Adv_ApplyGlobal|Apply Global Settings|套用全域設定|应用全局设置
Adv_GrpOs|Windows OS Advanced Parameters (only modified items are written; UI style follows [Default] OS)|Windows 作業系統進階開機參數（僅對有變更的項目寫入；介面風格以 [預設] 系統為準）|Windows 操作系统高级启动参数（仅写入有更改的项目；界面风格以 [默认] 系统为准）
Adv_OsTarget|Target Windows Entry:|目標 Windows 項目：|目标 Windows 项目：
Adv_Policy|Boot Menu UI Style:|開機選單介面風格：|启动菜单界面风格：
Adv_PolicyStd|Standard (Windows Blue Graphical Menu)|Standard (Windows 藍底圖形選單)|Standard (Windows 蓝底图形菜单)
Adv_PolicyLeg|Legacy (Classic Black Text Menu, Fastest)|Legacy (傳統黑底純文字選單，反應最快)|Legacy (传统黑底纯文本菜单，响应最快)
Adv_SafeBoot|Safe Mode (safeboot):|安全模式 (safeboot)：|安全模式 (safeboot)：
Adv_SbOff|Off (Normal Boot)|關閉 (正常開機)|关闭 (正常启动)
Adv_SbMin|Minimal (Basic Safe Mode)|Minimal (基本安全模式)|Minimal (基本安全模式)
Adv_SbNet|Network (Safe Mode with Networking)|Network (含網路安全模式)|Network (带网络连接的安全模式)
Adv_SbCmd|AlternateShell (Safe Mode with Command Prompt)|AlternateShell (安全模式含命令提示字元)|AlternateShell (带命令提示符的安全模式)
Adv_TestSign|Enable Driver Test Signing (testsigning = on; disable Secure Boot in BIOS first)|啟用驅動程式測試簽章模式 (testsigning = on，需先在 BIOS 關閉 Secure Boot)|启用驱动程序测试签名模式 (testsigning = on，需先在 BIOS 关闭 Secure Boot)
Adv_ApplyOs|Apply OS Parameters|套用系統進階參數|应用系统高级参数
Adv_GrpReboot|Quick Reboot Tools (save all work before executing)|快捷重開機工具（執行前請先儲存其他工作）|快捷重启工具（执行前请先保存其他工作）
Adv_RebootUefi|Reboot Directly to UEFI BIOS|立即重開機並進入 UEFI BIOS 設定|立即重启并进入 UEFI BIOS 设置
Adv_RebootAdv|Reboot to Windows Advanced Startup|立即重開機並進入 Windows 進階啟動|立即重启并进入 Windows 高级启动
Adv_RebootNow|Reboot Now (Normal)|立即正常重新開機|立即正常重新启动

# === 動態標記與診斷狀態 ===
Tag_Default|Default|預設|默认
Tag_Current|Current OS|目前系統|当前系统
Tag_NextBoot|Next Boot|下次單次|下次单次
Tag_First|1st|首選|首选
Tag_WinMgr|WinMgr|Win管理員|Win管理器
Tag_CurEfi|CurrentEFI|目前EFI|当前EFI
Tag_OtherEfi|OtherEFI|其他EFI|其他EFI
Tag_MenuIdx|Menu#{0}|選單#{0}|菜单#{0}
Tag_FwIdx|UEFI#{0}|UEFI#{0}|UEFI#{0}
Tag_SysReserved|System Reserved|系統保留|系统保留
Tag_WinRe|WinRE Recovery|修復環境(WinRE)|恢复环境(WinRE)
Tag_Hibernate|Hibernate Resume|休眠還原|休眠恢复
Tag_NotInMenu|Not in Menu|未在選單|未在菜单
Tag_NoName|(Unnamed)|(無名稱)|(无名称)
Tag_OrphanItem|(Orphaned/Missing)|(殘留/遺失項目)|(残留/缺失项目)
Tag_OrphanFw|(Orphaned/Unknown FW)|(殘留/未知韌體項)|(残留/未知固件项)
Tag_OrphanType|(Unresolved Reference)|(無定義引用)|(无定义引用)
Tag_ComboDef|[Default]|[預設]|[默认]
Tag_ComboCur|[Current]|[目前]|[当前]
Diag_Ok|OK|正常|正常
Diag_OfflineSkip|Not Checked (Offline)|未檢查(離線模式)|未检查(离线模式)
Diag_SysProtected|System Container|系統保留結構|系统保留结构
Diag_DynamicPath|Not Checked (Dynamic/Unlettered)|未檢查(動態/無代號磁碟區)|未检查(动态/无盘符卷)
Diag_PartialParse|Not Checked (Localized Store)|未檢查(非中英文語系 BCD)|未检查(非中英文 BCD)
Diag_LockedVol|Drive Locked / BitLocker ({0})|磁碟區已鎖定 / BitLocker ({0})|卷已锁定 / BitLocker ({0})
Diag_Unidentified|Unidentified GUID (Read-Only)|無法辨識身分 (已鎖定唯讀)|无法识别身份 (已锁定只读)
Diag_Orphan|Orphaned (Missing Def)|殘留(遺失定義)|残留(缺失定义)
Diag_UnknownDev|Suspected Invalid (Unknown Device)|疑似失效(裝置未知)|疑似失效(设备未知)
Diag_Unmounted|Drive Unmounted ({0})|磁碟未掛載({0})|磁盘未挂载({0})
Diag_SysUnmounted|OS Drive Unmounted ({0})|系統碟未掛載({0})|系统盘未挂载({0})
Diag_BootFileMiss|Suspected Invalid (Boot File Missing)|疑似失效(啟動檔遺失)|疑似失效(启动文件丢失)
Diag_EfiFileMiss|Suspected Invalid (EFI File Missing)|疑似失效(EFI啟動檔遺失)|疑似失效(EFI启动文件丢失)
Diag_SysDirMiss|Suspected Invalid (SystemRoot Missing)|疑似失效(系統目錄遺失)|疑似失效(系统目录丢失)

# === 通用對話框、檔案篩選與風險原因 ===
Common_Info|Info|提示|提示
Common_Warn|Warning|警告|警告
Common_Error|Error|錯誤|错误
Common_Done|Done|完成|完成
Common_Ok|OK|確定|确定
Common_Cancel|Cancel|取消|取消
Flt_Bcd|BCD Backup Files (*.bcd)|BCD 備份檔 (*.bcd)|BCD 备份文件 (*.bcd)
Flt_BcdOpen|BCD Files (BCD;*.bcd)|BCD 檔案 (BCD;*.bcd)|BCD 文件 (BCD;*.bcd)
Flt_Txt|Text Files (*.txt)|文字檔 (*.txt)|文本文件 (*.txt)
Flt_All|All Files (*.*)|所有檔案 (*.*)|所有文件 (*.*)
Reason_Current|This entry is the currently running Windows OS ({current})|此項目是目前正在執行的 Windows 系統 ({current})|此项目是当前正在运行的 Windows 系统 ({current})
Reason_SameSys|This entry points to the same Windows directory as the current OS ({0}{1})|此項目指向與目前系統相同的 Windows 系統目錄 ({0}{1})|此项目指向与当前系统相同的 Windows 系统目录 ({0}{1})
Reason_Default|This entry is the current default boot OS ({default})|此項目是目前開機選單的預設系統 ({default})|此项目是当前启动菜单的默认系统 ({default})
Reason_BootMgr|This entry is Windows Boot Manager ({bootmgr}); removing it may prevent booting into Windows|此項目是 Windows 開機管理程式 ({bootmgr})，移除後主機板可能無法進入 Windows 開機選單|此项目是 Windows 启动管理器 ({bootmgr})，移除后主板可能无法进入 Windows 启动菜单
Reason_UnknownDev|This entry references an unknown device; verify it is not an unlettered system partition before removing|此項目參考到未知裝置 (unknown)，移除前請先確認它不是未掛載磁碟代號的系統分割區|此项目引用了未知设备 (unknown)，移除前请先确认它不是未分配盘符的系统分区
Reason_FwFirst|This entry is currently #1 in the motherboard UEFI boot order|此項目目前位於主機板 UEFI 韌體開機順序的第 1 順位|此项目当前位于主板 UEFI 固件启动顺序的第 1 顺位
Reason_SameEfi|This entry points to the Windows boot file ({0}) on the same EFI partition as {bootmgr}|此項目指向與目前 {bootmgr} 相同 EFI 分割區的 Windows 啟動檔 ({0})|此项目指向与当前 {bootmgr} 相同 EFI 分区的 Windows 启动文件 ({0})
Reason_WinEfi|This entry points to a UEFI boot file ({0}) and may be an active boot path for this system|此項目指向 UEFI 啟動檔 ({0})，可能是目前系統的開機進入途徑之一|此项目指向 UEFI 启动文件 ({0})，可能是当前系统的启动进入途径之一
Reason_NoOsLeft|After this action, no Windows OS loaders will remain in the Boot Menu|執行後，Windows 開機選單將不再剩下任何作業系統載入器|执行后，Windows 启动菜单将不再剩下任何操作系统加载器
Reason_NoWinFwLeft|After this action, no valid Windows Boot Manager entry will remain in UEFI boot order|執行後，主機板 UEFI 啟動順序中將不再剩下任何有效的 Windows 開機管理程式入口|执行后，主板 UEFI 启动顺序中将不再剩下任何有效的 Windows 启动管理器入口
Reason_BakNoOs|No Windows OS loader was found in this backup file|此備份檔中找不到任何 Windows 作業系統載入器|此备份文件中找不到任何 Windows 操作系统加载器
Reason_BakNoCur|This backup does not contain the currently running OS identifier ({0}); restoring may prevent booting|此備份檔不包含目前執行中的系統識別碼 ({0})，覆寫後可能無法進入目前 Windows|此备份文件不包含当前运行系统的标识符 ({0})，覆盖后可能无法进入当前 Windows
Reason_BakNoMgr|This backup is missing Windows Boot Manager ({bootmgr}) settings|此備份檔缺少 Windows 開機管理程式 ({bootmgr}) 設定|此备份文件缺少 Windows 启动管理器 ({bootmgr}) 设置
Reason_BakCurHidden|Current OS exists in this backup but is not listed in displayorder (it will be hidden)|此備份檔雖有目前系統項目，但未列於開機選單 (displayorder) 中，還原後可能會被隱藏|此备份文件虽有当前系统项目，但未列于启动菜单 (displayorder) 中，还原后可能会被隐藏
Reason_BakBadDef|The default boot entry ({0}) in this backup has no definition|此備份檔的預設開機項目 ({0}) 遺失定義|此备份文件的默认启动项目 ({0}) 缺失定义
Reason_BakEmptyOrder|The boot menu displayorder in this backup is empty|此備份檔的開機選單順序 (displayorder) 為空|此备份文件的启动菜单顺序 (displayorder) 为空
Reason_BakDefNonOs|The default boot entry ({0}) in this backup is not a Windows OS loader|此備份檔的預設開機項目 ({0}) 不是 Windows 作業系統載入器|此备份文件的默认启动项目 ({0}) 不是 Windows 操作系统加载器

# === 三重確認與 BitLocker 警示 ===
Triple_Title|[Final Confirmation 3 / 3] High-Risk Boot Path Change|【最終確認 3 / 3】高風險開機路徑變更|【最终确认 3 / 3】高风险启动路径变更
Triple_Banner|Final Confirmation (3 of 3): This affects your current OS boot path|最終確認（第 3 次 / 共 3 次）：此操作將影響當前系統開機途徑|最终确认（第 3 次 / 共 3 次）：此操作将影响当前系统启动途径
Triple_InfoBody|Action: {0}\nTarget: {1}\nIdentifier: {2}\n\nDetected risks:\n{3}\n\nIf you lose access to Windows, you will need a Windows installation USB or recovery environment to repair boot.|即將執行：{0}\n目標項目：{1}\n識別碼：{2}\n\n偵測到的風險原因：\n{3}\n\n若誤操作導致無法進入 Windows，您將需要使用 Windows 安裝 USB 或修復環境才能還原開機。|即将执行：{0}\n目标项目：{1}\n标识符：{2}\n\n检测到的风险原因：\n{3}\n\n若误操作导致无法进入 Windows，您需要使用 Windows 安装 U 盘或修复环境才能还原启动。
Triple_Prompt|Type YES (case-insensitive), 確認, or 确认 below to unlock execution:|請在下方輸入 YES（不分大小寫）、確認 或 确认，以解鎖「確認執行」按鈕：|请在下方输入 YES（不区分大小写）、确认 或 確認，以解锁“确认执行”按钮：
Triple_PromptCode|Type the target verification code "{0}" below to unlock execution:|請在下方輸入目標專屬驗證碼「{0}」，以解鎖「確認執行」按鈕：|请在下方输入目标专属验证码“{0}”，以解锁“确认执行”按钮：
Triple_BtnExec|Confirm Execute (3/3)|確認執行 (3/3)|确认执行 (3/3)
Triple_BtnCancel|Cancel (Safe)|取消 (安全)|取消 (安全)
Triple_Step1Title|Dangerous Action Confirmation (1/3)|危險操作確認 (1/3)|危险操作确认 (1/3)
Triple_Step1Msg|[Confirmation 1 / 3] High-Risk Warning\n\nAction: {0}\nTarget: {1}\nIdentifier: {2}\n\nDetected boot path risks:\n{3}\n\nDo you want to continue?|【第 1 / 3 次確認】高風險操作警示\n\n即將執行：{0}\n目標項目：{1}\n識別碼：{2}\n\n偵測到可能影響目前系統開機途徑：\n{3}\n\n確定要繼續嗎？|【第 1 / 3 次确认】高风险操作警示\n\n即将执行：{0}\n目标项目：{1}\n标识符：{2}\n\n检测到可能影响当前系统启动途径：\n{3}\n\n确定要继续吗？
Triple_Step2Title|Dangerous Action Confirmation (2/3)|危險操作確認 (2/3)|危险操作确认 (2/3)
Triple_Step2BakBcd|An automatic BCD backup will be created before execution.|執行前程式會先自動備份目前的 BCD 到管理員專用備份夾。|执行前程序会先自动备份当前的 BCD 到管理员专用备份文件夹。
Triple_Step2BakFw|BCD backup and a UEFI firmware snapshot will be saved, but motherboard NVRAM order/entries CANNOT be restored from BCD backups. Please note your BIOS order first.|執行前程式會自動備份 BCD 設定並另存 UEFI 韌體狀態快照；惟主機板 NVRAM 開機順序與韌體項目無法由 BCD 備份還原，請先確認並記錄目前的開機順序。|执行前程序会自动备份 BCD 设置并另存 UEFI 固件状态快照；但主板 NVRAM 启动顺序与固件项目无法通过 BCD 备份还原，请先确认并记录当前的启动顺序。
Triple_Step2Msg|[Confirmation 2 / 3] Confirm Consequences\n\nIf this is the only valid boot path, your PC will NOT boot into Windows on next restart!\n\n{0}\nAre you sure you have backups or another valid boot path, and wish to proceed to the final confirmation (3/3)?|【第 2 / 3 次確認】再次確認後果\n\n如果移除的正是目前電腦唯一有效的開機路徑，下次重開機將直接無法進入 Windows！\n\n{0}\n您確定已做好備份或確認仍有其他有效開機途徑，並要進入第 3 次最終確認嗎？|【第 2 / 3 次确认】再次确认后果\n\n如果移除的正是当前电脑唯一有效的启动路径，下次重启将直接无法进入 Windows！\n\n{0}\n您确定已做好备份或确认仍有其他有效启动途径，并要进入第 3 次最终确认吗？
Bl_StartupTitle|BitLocker Notice|BitLocker 提醒|BitLocker 提醒
Bl_StartupMsg|BitLocker protection is enabled ({0}).\n\nModifying BCD / UEFI settings may trigger a BitLocker recovery key prompt on next boot.\nPlease ensure your 48-digit recovery key is safely backed up.|偵測到 BitLocker 磁碟加密狀態為「{0}」。\n\n修改 BCD / UEFI 設定可能導致下次開機時要求輸入 BitLocker 修復金鑰。\n請先確認 48 位數修復金鑰已妥善保存。|检测到 BitLocker 磁盘加密状态为“{0}”。\n\n修改 BCD / UEFI 设置可能导致下次开机时要求输入 BitLocker 恢复密钥。\n请先确认 48 位恢复密钥已妥善保存。
Bl_RiskTitle|BitLocker Change Warning|BitLocker 變更警告|BitLocker 变更警告
Bl_RiskMsg|BitLocker Risk Alert:\n\nBitLocker encryption is active. Performing "{0}" may require your 48-digit BitLocker recovery key on next boot.\n\nHave you saved your recovery key and wish to continue?|BitLocker 風險提醒：\n\n偵測到本機已啟用 BitLocker 磁碟加密。執行「{0}」可能導致下次開機時要求輸入 48 位數 BitLocker 修復金鑰。\n\n您確認已妥善保存修復金鑰並繼續執行嗎？|BitLocker 风险提醒：\n\n检测到本机已启用 BitLocker 磁盘加密。执行“{0}”可能导致下次开机时要求输入 48 位 BitLocker 恢复密钥。\n\n您确认已妥善保存恢复密钥并继续执行吗？
Bl_RiskMsgState|BitLocker Risk Alert (Status: {0}):\n\nPerforming "{1}" may require your 48-digit BitLocker recovery key on next boot.\n\nHave you saved your recovery key and wish to continue?|BitLocker 風險提醒（狀態：{0}）：\n\n執行「{1}」可能導致下次開機時要求輸入 48 位數 BitLocker 修復金鑰。\n\n您確認已妥善保存修復金鑰並繼續執行嗎？|BitLocker 风险提醒（状态：{0}）：\n\n执行“{1}”可能导致下次开机时要求输入 48 位 BitLocker 恢复密钥。\n\n您确认已妥善保存恢复密钥并继续执行吗？
Bl_DetOn|{0} volume(s) protected|{0} 個磁碟區受保護|{0} 个卷受保护
Bl_DetBdeOn|manage-bde: {0} volume(s) On|manage-bde 偵測到 {0} 個磁碟區已開啟|manage-bde 检测到 {0} 个卷已开启
Bl_DetSuspended|Protection Suspended (Encrypted)|已暫停保護（磁碟仍已加密）|已暂停保护（磁盘仍已加密）
Bl_DetEncOff|Encrypted Volume (Protection Off)|磁碟已加密（保護已關閉）|磁盘已加密（保护已关闭）
Bl_DetOff|Off|未啟用|未启用
Bl_DetUnknown|Unknown (Treat as Caution)|狀態未知（請謹慎操作）|状态未知（请谨慎操作）

# === 操作確認、提示與錯誤訊息 ===
Msg_DirtyTitle|Unsaved Changes|未儲存的變更|未保存的更改
Msg_DirtyMenu|Tab 1 Boot Menu order|分頁 1 開機選單排序|标签页 1 启动菜单排序
Msg_DirtyFw|Tab 2 UEFI Firmware order|分頁 2 UEFI 韌體排序|标签页 2 UEFI 固件排序
Msg_DirtyGlobal|Tab 4 Global Boot Manager settings|分頁 4 全域開機設定|标签页 4 全局启动设置
Msg_DirtyOsAdv|Tab 4 OS Advanced parameters|分頁 4 系統進階參數|标签页 4 系统高级参数
Msg_DirtyAsk|The following changes have not been applied:\n• {0}\n\nContinuing will discard these unsaved changes. Proceed?|以下項目仍有未按下「套用」的變更：\n• {0}\n\n繼續此操作將會放棄這些未儲存變更。確定繼續嗎？|以下项目仍有未点击“应用”的更改：\n• {0}\n\n继续此操作将会放弃这些未保存的更改。确定继续吗？
Msg_DirtyOsSwitch|Advanced parameters for the selected OS have not been applied. Switching target OS will discard them. Continue?|目前所選系統的進階參數尚未套用，切換目標系統將會放棄未儲存的修改。確定切換嗎？|当前所选系统的高级参数尚未应用，切换目标系统将会放弃未保存的修改。确定切换吗？
Msg_ResidualTitle|Orphaned Entries Detected|殘留項目提醒|残留项目提醒
Msg_StaleOrderReload|The boot order in the BCD store has changed since it was loaded (possibly by another tool), or could not be verified.\nThe write was aborted and the BCD store has been reloaded. Please review the latest order and try again.|BCD 儲存區中的開機順序自載入後已被變更（可能由其他工具修改），或無法驗證其最新狀態。\n已中止寫入並重新載入 BCD，請檢視最新順序後再試。|BCD 存储中的启动顺序自加载后已被更改（可能由其他工具修改），或无法验证其最新状态。\n已中止写入并重新加载 BCD，请查看最新顺序后再试。
Msg_WinPeStartupAsk|You are running in WinPE. The live BCD usually belongs to the WinPE system itself, not the installed Windows on the physical disk.\nOpen the offline BCD file from the physical disk now (usually EFI\\Microsoft\\Boot\\BCD on the EFI system partition)?|您目前在 WinPE 環境執行，活體 BCD 通常屬於 WinPE 本身，而非實體磁碟上已安裝的 Windows。\n是否立即開啟實體磁碟上的離線 BCD 檔案（通常位於 EFI 系統分割區的 EFI\\Microsoft\\Boot\\BCD）？|您目前在 WinPE 环境运行，活体 BCD 通常属于 WinPE 本身，而非物理磁盘上已安装的 Windows。\n是否立即打开物理磁盘上的离线 BCD 文件（通常位于 EFI 系统分区的 EFI\\Microsoft\\Boot\\BCD）？
Msg_ResidualAsk|The order list contains {0} orphaned entry(ies) with no BCD definition, which may cause the write to fail.\n\nSkip orphaned entries and apply the remaining items?|排序清單含 {0} 個殘留項目（BCD 中無實體定義），可能導致整體寫入失敗。\n\n是否略過殘留項目、僅套用其餘項目？|排序列表含 {0} 个残留项目（BCD 中无实体定义），可能导致整体写入失败。\n\n是否跳过残留项目、仅应用其余项目？
Msg_ResidualMissingList|Orphaned GUIDs ({0}):|無實體定義的殘留識別碼（{0} 項）：|无实体定义的残留标识符（{0} 项）：
Msg_ResidualDupList|Duplicate GUIDs ({0}):|重複的識別碼（{0} 項）：|重复的标识符（{0} 项）：
Msg_ResidualAskDetail|The order list contains invalid/duplicate entries:\n{0}\n\nRemove these entries and apply the remaining valid items?|排序清單包含以下殘留或重複項目：\n{0}\n\n是否自動移除上述項目並套用其餘有效項目？|排序列表包含以下残留或重复项目：\n{0}\n\n是否自动移除上述项目并应用其余有效项目？
Msg_ResidualAll|All items in the order list are orphaned. Apply cancelled.|排序清單全部為殘留項目，已取消套用。|排序列表全部为残留项目，已取消应用。
Dlg_RenameTitle|Rename Boot Entry|重新命名開機項目|重命名启动项目
Dlg_RenamePrompt|Enter a new display name (ID: {0}):|請輸入新的顯示名稱（識別碼：{0}）：|请输入新的显示名称（标识符：{0}）：
Dlg_RenamePromptLoc|Enter a new display name (ID: {0} — Target: {1}):|請輸入新的顯示名稱（識別碼：{0} — 目標：{1}）：|请输入新的显示名称（标识符：{0} — 目标：{1}）：
Dlg_RenameHintFw|Note: This is a motherboard UEFI BIOS entry. Most BIOS menus only support ASCII characters; English/numbers are recommended.|提示：此項目屬於主機板 UEFI BIOS 韌體選單，多數主機板僅內建英數字型，建議以英文或數字命名。|提示：此项目属于主板 UEFI BIOS 固件菜单，多数主板仅内置英文字体，建议使用英文或数字命名。
Dlg_RenameHintLoc|Note: Current {bootmgr} locale is {0}. Non-ASCII text may show as boxes at boot (switch to zh-TW / zh-HK in Tab 4).|提示：目前開機管理員語系為 {0}，若輸入中文，實體開機畫面可能顯示方塊（可於分頁 4 改為 zh-TW / zh-HK）。|提示：当前启动管理器语言为 {0}，若输入中文，开机画面可能显示为方块（可在标签页 4 改为 zh-CN / zh-TW）。
Msg_RenameProtected|This is a system settings container and cannot be renamed.|此項目為系統設定容器或核心管理程式，不支援修改顯示名稱。|此项目为系统设置容器或核心管理器，不支持修改显示名称。
Msg_RenameOrphan|This entry has no definition in BCD and cannot be renamed.|此項目在 BCD 中已遺失定義，無法重新命名。|此项目在 BCD 中已缺失定义，无法重命名。
Msg_NameEmpty|Display name cannot be empty.|顯示名稱不能為空白。|显示名称不能为空。
Msg_InvalidNameChars|Display name is too long (> 120 chars), starts with / \ or -, or contains forbidden control / bidirectional override characters.|顯示名稱過長（超過 120 字元）、以 / \ 或 - 開頭，或包含禁止的控制字元／雙向覆寫字元。|显示名称过长（超过 120 字符）、以 / \ 或 - 开头，或包含禁止的控制字符／双向覆盖字符。
Msg_RenameFwCjkTitle|UEFI Non-ASCII Warning|UEFI 中文字型提醒|UEFI 中文字体提醒
Msg_RenameFwCjkAsk|"{0}" contains non-ASCII characters (e.g., Chinese).\nMost motherboard UEFI menus lack CJK fonts and may display boxes or garbled text. Continue anyway?|「{0}」包含非英數字元（如中文）。\n多數主機板 UEFI BIOS 畫面不支援中文字型，可能會顯示為方塊或亂碼。確定仍要套用嗎？|“{0}”包含非英数字符（如中文）。\n多数主板 UEFI BIOS 界面不支持中文字体，可能会显示为方块或乱码。确定仍要应用吗？
Msg_RenameLocaleAsk|Renamed to "{0}".\n\nCurrent {bootmgr} locale is "{1}", which may render Chinese as boxes at boot. Switch {bootmgr} locale to {2} now?|已改名為「{0}」。\n\n偵測到目前 {bootmgr} 開機選單語言為「{1}」，實際開機畫面可能會將中文顯示為方塊。是否立即將 {bootmgr} 語言切換為 {2}？|已重命名为“{0}”。\n\n检测到当前 {bootmgr} 启动菜单语言为“{1}”，实际开机画面可能会将中文显示为方块。是否立即将 {bootmgr} 语言切换为 {2}？
Msg_RenameLocaleFail|Entry renamed, but switching {bootmgr} locale to {0} failed:\n{1}|項目已改名，但將 {bootmgr} 語系切換為 {0} 失敗：\n{1}|项目已重命名，但将 {bootmgr} 语言切换为 {0} 失败：\n{1}
Dlg_CopyTitle|Clone Windows Boot Entry|複製系統開機項目|复制系统启动项目
Dlg_CopyPrompt|Enter a display name for the test clone:|請輸入測試副本的開機顯示名稱：|请输入测试副本的启动显示名称：
Dlg_CopyDefault|{0} (Test Clone)|{0} (測試副本)|{0} (测试副本)
Dlg_CopyHint|The clone will be added to the bottom of the Boot Menu. You can configure Safe Mode or Test Signing on it in Tab 4 without affecting your main OS.|副本會自動加入開機選單最底端，可於分頁 4 獨立套用安全模式或測試簽章而不影響原系統。|副本会自动添加到启动菜单最底端，可在标签页 4 独立应用安全模式或测试签名而不影响原系统。
Msg_CopyOnlyOs|This feature only supports cloning Windows OS Loader entries.|此功能僅支援複製 Windows 作業系統載入器（OS Loader）作為測試副本。|此功能仅支持复制 Windows 操作系统加载器（OS Loader）作为测试副本。
Dlg_OpenBcdTitle|Select Offline BCD File (usually \EFI\Microsoft\Boot\BCD or \Boot\BCD)|選擇離線 BCD 檔案（通常位於 \EFI\Microsoft\Boot\BCD 或 \Boot\BCD）|选择离线 BCD 文件（通常位于 \EFI\Microsoft\Boot\BCD 或 \Boot\BCD）
Dlg_SaveBcdTitle|Backup Current BCD Settings|備份目前 BCD 設定|备份当前 BCD 设置
Dlg_RestoreBcdTitle|Select BCD Backup File to Restore|選擇要還原的 BCD 備份檔|选择要还原的 BCD 备份文件
Dlg_ExportRptTitle|Export Full BCD Diagnostic Report|匯出完整 BCD 診斷報告|导出完整 BCD 诊断报告
Dlg_ExportLogTitle|Save Command Log|另存指令紀錄|另存命令日志
Msg_NoAutoBak|No automatic backups have been created yet.\n(Auto-backups are saved automatically before delete, restore, or UEFI changes in:\n{0})|目前尚未產生任何自動備份檔。\n（自動備份會在執行刪除、還原或 UEFI 異動前自動建立於：\n{0}）|目前尚未生成任何自动备份文件。\n（自动备份会在执行删除、还原或 UEFI 变更前自动创建于：\n{0}）
Msg_SamePathBak|Backup destination cannot be the same as the currently open offline BCD file.|備份目標路徑不可與目前開啟的離線 BCD 相同。|备份目标路径不能与当前打开的离线 BCD 相同。
Msg_SamePathRes|Selected backup file is the same as the currently open offline BCD file.|來源備份檔與目前開啟的離線 BCD 為同一個檔案，無需還原。|所选备份文件与当前打开的离线 BCD 为同一个文件，无需还原。
Msg_BakSuccess|Backup completed!\n{0}|備份完成！\n{0}|备份完成！\n{0}
Msg_BakFail|Backup failed (existing files were not affected):\n{0}|備份失敗（既有檔案未受影響）：\n{0}|备份失败（现有文件未受影响）：\n{0}
Msg_InvalidBcd|The selected file is not a valid BCD store. Restore aborted!\n\nSystem response:\n{0}|所選檔案不是有效的 BCD 備份檔，已中止還原！\n\n系統回應：\n{0}|所选文件不是有效的 BCD 备份文件，已中止还原！\n\n系统返回：\n{0}
Msg_ResOffAsk|Overwrite offline BCD file ({0}) with this backup?\n(Current offline BCD will be auto-backed up first)\n\nSource: {1}|確定要以備份檔覆寫離線檔案 ({0}) 嗎？\n（覆寫前將先自動備份現有的離線 BCD）\n\n來源：{1}|确定要用备份文件覆盖离线文件 ({0}) 吗？\n（覆盖前将先自动备份现有的离线 BCD）\n\n来源：{1}
Msg_ResOffBakFail|Auto-backup of offline BCD failed. Restore aborted (original file untouched).|覆寫前自動備份離線 BCD 失敗，已中止還原（現有離線檔案未受影響）。|覆盖前自动备份离线 BCD 失败，已中止还原（现有离线文件未受影响）。
Msg_ResLiveBakFail|Auto-backup of Local System BCD failed (disk full, permission, or file lock). Restore aborted to prevent unrecoverable boot loss!|還原前自動備份「本機系統 BCD」失敗（可能因磁碟空間不足、權限或檔案被鎖定）。為避免覆寫失敗無法復原，已中止還原！|还原前自动备份“本机系统 BCD”失败（可能因磁盘空间不足、权限或文件被锁定）。为避免覆盖失败无法恢复，已中止还原！
Msg_DelBakFailAsk|Warning: Automatic BCD backup failed before deletion!\nProceeding without a backup means this deletion cannot be undone via auto-restore. Continue anyway?|警告：刪除前自動備份 BCD 失敗！\n若在無備份狀態下繼續刪除，將無法透過自動備份還原。確定仍要繼續刪除嗎？|警告：删除前自动备份 BCD 失败！\n若在无备份状态下继续删除，将无法通过自动备份还原。确定仍要继续删除吗？
Msg_HideBakFailAsk|Warning: Automatic BCD backup failed before hiding this boot entry!\nProceeding without a backup means you must re-add it manually in Tab 3 if needed. Continue anyway?|警告：隱藏此高風險開機項目前自動備份 BCD 失敗！\n若在無備份狀態下繼續隱藏，日後需自行至分頁 3 手動加回。確定仍要繼續隱藏嗎？|警告：隐藏此高风险启动项目前自动备份 BCD 失败！\n若在无备份状态下继续隐藏，日后需自行至标签页 3 手动加回。确定仍要继续隐藏吗？
Msg_GenericBakFailAsk|Warning: Automatic BCD backup (or UEFI snapshot) failed!\nProceeding without a backup means this change cannot be undone via auto-restore. Continue anyway?|警告：自動備份 BCD（或 UEFI 快照）失敗！\n若在無備份狀態下繼續，將無法透過自動備份還原此變更。確定仍要繼續嗎？|警告：自动备份 BCD（或 UEFI 快照）失败！\n若在无备份状态下继续，将无法通过自动备份还原此更改。确定仍要继续吗？
Msg_ResLiveAsk|Overwrite Local System BCD with this backup?\n(Current BCD will be auto-backed up first)\n\nSource: {0}|確定要以備份檔覆寫還原「本機系統 BCD」嗎？\n（還原前將先自動備份目前的 BCD）\n\n來源：{0}|确定要用备份文件覆盖还原“本机系统 BCD”吗？\n（还原前将先自动备份当前的 BCD）\n\n来源：{0}
Msg_ResSuccess|BCD restore completed!|BCD 還原完成！|BCD 还原完成！
Msg_ResFwRemind|Note: Restoring a BCD file does NOT restore motherboard UEFI NVRAM BootOrder. Please check Tab 2 if firmware boot order also needs adjustment.|提醒：還原 BCD 檔案不會自動還原主機板 UEFI NVRAM 啟動順序，若韌體順序亦有變動，請切換至分頁 2 檢查。|提醒：还原 BCD 文件不会自动还原主板 UEFI NVRAM 启动顺序，若固件顺序亦有变动，请切换至标签页 2 检查。
Msg_RptSuccess|Diagnostic report exported!\n{0}|診斷報告匯出完成！\n{0}|诊断报告导出完成！\n{0}
Msg_ExportPrivacy|The diagnostic report contains full BCD entries, disk/volume paths, and GUIDs.\nAvoid sharing it publicly without redacting sensitive paths. Continue exporting?|診斷報告包含完整 BCD 項目、磁碟路徑與識別碼 (GUID)，公開分享前請留意遮罩個人路徑資訊。確定要匯出報告嗎？|诊断报告包含完整 BCD 项目、磁盘路径与标识符 (GUID)，公开分享前请注意遮罩个人路径信息。确定要导出报告吗？
Msg_WriteFail|Failed to write file:\n{0}|寫入檔案失敗：\n{0}|写入文件失败：\n{0}
Msg_ReadFail|Failed to read BCD data:\n{0}|無法讀取 BCD 資料：\n{0}|无法读取 BCD 数据：\n{0}
Msg_LiveAsOffline|Safety Protection Blocked:\nThe selected file is the active live system BCD store! Switch to "Local System BCD" mode instead of opening it as an offline file.|安全保護已攔截：\n所選檔案正是目前正在運行的本機系統 BCD！請改用「切回本機 BCD」模式進行編輯，不可當作離線檔案開啟。|安全保护已拦截：\n所选文件正是当前正在运行的本机系统 BCD！请改用“切回本机 BCD”模式进行编辑，不能当作离线文件打开。
Msg_OfflineNoPath|Blocked: Offline mode is active without a valid BCD file path.|已攔截：目前處於離線模式，但缺少有效的 BCD 檔案路徑。|已拦截：当前处于离线模式，但缺少有效的 BCD 文件路径。
Msg_ReadOnlyEntry|Safety Protection Blocked:\nThis entry could not be uniquely identified or parsed completely, so write actions are disabled to prevent modifying the wrong entry.|安全保護已攔截：\n此項目無法唯一辨識身分或欄位解析不完整，為避免誤改其他開機項目，已鎖定所有寫入與刪除操作。|安全保护已拦截：\n此项目无法唯一识别身份或字段解析不完整，为避免误改其他启动项目，已锁定所有写入与删除操作。
Msg_MissingExe|Fatal Error: Required system executable or directory "{0}" was not found in System32/Sysnative.|嚴重錯誤：在 System32/Sysnative 找不到必要的系統元件「{0}」，程式無法安全執行。|严重错误：在 System32/Sysnative 找不到必要的系统组件“{0}”，程序无法安全运行。
Msg_TimeoutReload|Warning: Command timed out and was terminated. Actual BCD state may have changed; reloading BCD store now to resynchronize.|警告：指令執行逾時並已強制終止。實際 BCD 狀態可能已發生變更，系統將立即重新載入 BCD 以同步最新狀態。|警告：命令执行超时并已强制终止。实际 BCD 状态可能已发生更改，系统将立即重新加载 BCD 以同步最新状态。
Msg_ClipFail|Failed to copy to clipboard (another application may be locking it):\n{0}|複製至剪貼簿失敗（可能正被其他程式鎖定）：\n{0}|复制到剪贴板失败（可能正被其他程序锁定）：\n{0}
Msg_ProtNoDef|System reserved entries cannot be set as the default boot entry.|不可將系統保留項目（管理程式／設定容器）設為預設開機項目。|不能将系统保留项目（管理器／设置容器）设为默认启动项目。
Msg_WarnDefAsk|Warning: "{0}" is diagnosed as "{1}".\nSetting a suspected invalid entry as default may prevent booting. Continue?|警告：「{0}」目前診斷為「{1}」。\n將疑似失效的項目設為預設開機可能導致開機失敗，確定仍要設定嗎？|警告：“{0}”当前诊断为“{1}”。\n将疑似失效的项目设为默认启动可能导致无法开机，确定仍要设置吗？
Msg_NonOsDefAsk|Note: "{0}" does not appear to be a standard Windows OS loader (Type: {1}).\nSet as default anyway?|提醒：「{0}」看起來不是一般的 Windows 作業系統載入器（類型：{1}）。\n確定要將它設為預設開機項目嗎？|提醒：“{0}”看起来不是普通的 Windows 操作系统加载器（类型：{1}）。\n确定要将其设为默认启动项目吗？
Msg_ZeroSecDefWarn|High-Risk Warning: Boot menu timeout is currently 0 seconds!\nSetting a non-current OS ("{0}") as default will bypass your current Windows on next boot (set timeout >= 3 sec in Tab 4 first).\n\nContinue anyway?|高風險提醒：目前開機選單等待秒數為 0 秒！\n若將預設開機改為非目前執行的系統（「{0}」），下次開機將會直接跳入該系統而無法手動切回目前的 Windows（建議先於分頁 4 將等待秒數調為 3 秒以上）。\n\n確定仍要更改預設開機嗎？|高风险提醒：当前启动菜单超时秒数为 0 秒！\n若将默认启动改为非当前运行的系统（“{0}”），下次开机将直接进入该系统而无法手动切回当前 Windows（建议先在标签页 4 将超时秒数调至 3 秒以上）。\n\n确定仍要更改默认启动吗？
Msg_AskSyncDef|Order saved!\n\n"{0}" is now #1 in the Boot Menu, but not yet the default OS. Set it as default as well?|順序已儲存！\n\n目前排在第 1 順位的「{0}」尚未設為預設開機系統。是否同時將它設為預設開機？|顺序已保存！\n\n当前排在第 1 顺位的“{0}”尚未设为默认启动系统。是否同时将其设为默认启动？
Msg_OverSeqAsk|A next-boot entry ({0}) is already scheduled. Overwrite it with "{1}"?|目前已有單次開機指定（{0}），確定要覆蓋為「{1}」嗎？|当前已有单次启动指定（{0}），确定要覆盖为“{1}”吗？
Msg_MinOneMenu|At least one entry must remain in the Boot Menu.|開機選單至少須保留一個項目。|启动菜单至少须保留一个项目。
Msg_MinOneFw|At least one entry must remain in the UEFI boot order.|UEFI 啟動排序至少須保留一個項目。|UEFI 启动排序至少须保留一个项目。
Msg_HideMenuAsk|Hide "{0}" from the Boot Menu?\n(Entry settings are kept and can be re-added anytime in Tab 3.)|確定要將「{0}」從開機選單隱藏嗎？\n（項目設定會完整保留，可隨時於分頁 3 加回）|确定要将“{0}”从启动菜单隐藏吗？\n（项目设置会完整保留，可随时在标签页 3 加回）
Msg_HideDefSync|The hidden entry was previously the default OS ({default}).\nSet the new #1 entry ("{0}") as the default boot entry?|剛才隱藏的項目原本是預設開機項目 ({default})。\n是否改將目前選單第一項「{0}」設為新的預設開機項目？|刚才隐藏的项目原本是默认启动项目 ({default})。\n是否改将当前菜单第一项“{0}”设为新的默认启动项目？
Msg_DelDefSync|The deleted entry was previously the default OS ({default}).\nSet the new #1 entry ("{0}") as the default boot entry?|剛才刪除的項目原本是預設開機項目 ({default})。\n是否改將目前選單第一項「{0}」設為新的預設開機項目？|刚才删除的项目原本是默认启动项目 ({default})。\n是否改将当前菜单第一项“{0}”设为新的默认启动项目？
Msg_FwNonWinFirst|Note: The new #1 UEFI boot entry is "{0}", not Windows Boot Manager.\nNext restart may boot another OS or device. Apply this UEFI order?|提醒：新的主機板 UEFI 第一順位為「{0}」，並非 Windows 開機管理程式。\n重開機可能會啟動其他系統或裝置。確定要套用此 UEFI 順序嗎？|提醒：新的主板 UEFI 第一顺位为“{0}”，并非 Windows 启动管理器。\n重启可能会启动其他系统或设备。确定要应用此 UEFI 顺序吗？
Msg_HideFwAsk|Remove "{0}" from UEFI boot order?\n(Motherboard NVRAM changes cannot be restored via BCD backup; the entry itself is kept and can be re-added in Tab 3.)|確定要將「{0}」從 UEFI 啟動順序移除嗎？\n（主機板 NVRAM 異動無法以 BCD 備份還原；不會刪除實體項目，可於分頁 3 加回）|确定要将“{0}”从 UEFI 启动顺序移除吗？\n（主板 NVRAM 变更无法通过 BCD 备份还原；不会删除实体项目，可在标签页 3 加回）
Msg_AddOrphan|Orphaned entries with no definition cannot be added.|此項目為無定義殘留引用，無法加入。|此项目为无定义残留引用，无法添加。
Msg_AddProtMenu|System reserved containers/managers cannot be added to the Boot Menu.|此項目為系統保留設定或管理程式，不可加入開機選單。|此项目为系统保留设置或管理器，不能添加到启动菜单。
Msg_AddBadType|"{0}" is "{1}" (WinRE recovery, hibernate resume, or system container) and cannot be added.|「{0}」屬於「{1}」（修復環境、休眠還原或系統設定容器），不可加入。|“{0}”属于“{1}”（恢复环境、休眠恢复或系统设置容器），不能添加。
Msg_AddNonOsAsk|"{0}" is not a Windows OS loader (Type: {1}) and may not boot from the Boot Menu. Add anyway?|「{0}」不是 Windows 作業系統載入器（類型：{1}），加入選單後可能無法啟動。確定要加入嗎？|“{0}”不是 Windows 操作系统加载器（类型：{1}），添加到菜单后可能无法启动。确定要添加吗？
Msg_AddFwSelf|Cannot add Firmware Boot Manager ({fwbootmgr}) to its own order.|不可將韌體開機管理員本身加入排序。|不能将固件启动管理器本身添加到排序中。
Msg_AddOsToFwAsk|"{0}" is an internal Windows BCD OS loader, not a UEFI firmware app; adding it to UEFI order may be ineffective. Add anyway?|「{0}」是 Windows 開機設定內部項目，並非韌體應用程式，加入 UEFI 排序可能無效。確定要加入嗎？|“{0}”是 Windows 启动配置内部项目，并非固件应用程序，添加到 UEFI 排序可能无效。确定要添加吗？
Msg_DelProt|Safety Protection Blocked:\n"{0}" ({1}) is a core BCD structure and cannot be deleted.|安全保護已攔截：\n「{0}」({1}) 為 BCD 核心系統容器或管理程式結構，禁止徹底刪除。|安全保护已拦截：\n“{0}”({1}) 为 BCD 核心系统容器或管理器结构，禁止彻底删除。
Msg_DelWinReAsk|Warning: "{0}" ({1}) is a Windows Recovery Environment (WinRE) boot entry referenced by an installed OS.\nDeleting it will break Windows Recovery / Reset this PC! Are you sure you want to continue?|警告：「{0}」({1}) 是現存 Windows 系統參照的修復環境（WinRE）項目。\n刪除後將導致無法進入「進階啟動／重設此電腦」修復功能！確定仍要繼續嗎？|警告：“{0}”({1}) 是现有 Windows 系统引用的恢复环境（WinRE）项目。\n删除后将导致无法进入“高级启动／重置此电脑”恢复功能！确定仍要继续吗？
Msg_DelHibernateAsk|Note: "{0}" ({1}) is a Hibernate Resume entry referenced by an installed OS.\nDeleting it may prevent resuming from hibernation. Continue anyway?|提醒：「{0}」({1}) 是現存 Windows 系統參照的休眠還原項目。\n刪除後可能導致休眠喚醒失敗。確定仍要繼續嗎？|提醒：“{0}”({1}) 是现有 Windows 系统引用的休眠恢复项目。\n删除后可能导致休眠唤醒失败。确定仍要继续吗？
Msg_DelOrphanAsk|"{0}" ({1}) is an orphaned reference with no BCD definition and cannot be deleted via /delete.\nRemove this orphaned reference from displayorder instead?|「{0}」({1}) 為殘留引用（BCD 中無實體定義），無法以「徹底刪除」移除。\n是否改為從顯示順序中清除其殘留引用？|“{0}”({1}) 为残留引用（BCD 中无实体定义），无法通过“彻底删除”移除。\n是否改为从显示顺序中清除其残留引用？
Msg_DelAsk|Permanently delete the following entry? This cannot be undone.{0}\n\nName: {1}\nIdentifier: {2}|確定要「徹底刪除」以下項目嗎？此動作無法復原。{0}\n\n名稱：{1}\n識別碼：{2}|确定要“彻底删除”以下项目吗？此操作无法撤销。{0}\n\n名称：{1}\n标识符：{2}
Msg_DelNoteBcd|\n(Current BCD will be auto-backed up first.)|\n（執行前將先自動備份 BCD。）|\n（执行前将先自动备份 BCD。）
Msg_DelNoteFw|\n(Note: This is a UEFI NVRAM entry and cannot be restored from BCD backups; a text snapshot will be saved first.)|\n（注意：此為 UEFI 韌體 NVRAM 項目，刪除後無法透過 BCD 備份檔還原，執行前將另存純文字快照。）|\n（注意：此为 UEFI 固件 NVRAM 项目，删除后无法通过 BCD 备份文件还原，执行前将另存纯文本快照。）
Msg_DelFwFailHint|\n\nTip: Some motherboards write-protect certain NVRAM entries. Use Tab 2 to "Move to Bottom" or "Hide from UEFI Order" instead.|\n\n提示：部分主機板韌體會保護特定 NVRAM 項目不允許刪除，建議改用分頁 2 將其「移到最底」或「從 UEFI 選單隱藏」。|\n\n提示：部分主板固件会保护特定 NVRAM 项目不允许删除，建议改用标签页 2 将其“移到最底”或“从 UEFI 菜单隐藏”。
Msg_Timeout0Warn|Setting timeout to 0 seconds skips the boot menu and prevents choosing another OS at startup (at least 3 seconds is recommended).{0}\n\nSet timeout to 0 seconds anyway?|將等待秒數設為 0 秒會直接略過開機選單，開機時將無法手動選擇其他系統（建議至少留 3 秒）。{0}\n\n確定要設為 0 秒嗎？|将超时秒数设为 0 秒会直接跳过启动菜单，开机时将无法手动选择其他系统（建议至少保留 3 秒）。{0}\n\n确定要设为 0 秒吗？
Msg_Timeout0Extra|\n\nWARNING: Current default OS is NOT your running Windows! Setting 0 seconds will boot straight into the other OS!|\n\n注意：目前的預設系統並不是現在執行的 Windows！設為 0 秒會直接跳進其他系統！|\n\n注意：当前的默认系统并不是正在运行的 Windows！设为 0 秒会直接进入其他系统！
Msg_AdvPartialFail|Some parameters failed to apply (for testsigning, ensure Secure Boot is disabled in BIOS):\n\n{0}|部分參數套用失敗（若涉及 testsigning，請確認已在 BIOS 關閉 Secure Boot）：\n\n{0}|部分参数应用失败（若涉及 testsigning，请确认已在 BIOS 关闭 Secure Boot）：\n\n{0}
Msg_AdvTips|Advanced parameters applied!\n\nReminders:\n• {0}|進階開機參數已成功套用！\n\n提醒：\n• {0}|高级启动参数已成功应用！\n\n提醒：\n• {0}
Msg_AdvTipSb|Safe Mode stays active on every boot until you switch back to "Off (Normal Boot)" or disable it in msconfig.|安全模式開啟後每次開機都會進入安全模式，排查完成後請再切回「關閉 (正常開機)」或使用 msconfig 取消。|安全模式开启后每次开机都会进入安全模式，排查完成后请再切回“关闭 (正常启动)”或使用 msconfig 取消。
Msg_AdvTipPolicy|Boot Menu UI style (Standard / Legacy) follows the [Default] OS entry. Update the [Default] entry if you want it to take effect.|開機選單介面風格 (Standard / Legacy) 以標記為 [預設] 的系統設定為準；若要立即生效，請同步修改預設系統的風格。|启动菜单界面风格 (Standard / Legacy) 以标记为 [默认] 的系统设置为准；若要立即生效，请同步修改默认系统的风格。
Msg_RebootUefiAsk|The PC will REBOOT IMMEDIATELY into motherboard UEFI BIOS Setup. Continue?|電腦將會「立即重新開機」並直接進入主機板 UEFI BIOS 設定畫面。確定執行嗎？|电脑将会“立即重新启动”并直接进入主板 UEFI BIOS 设置界面。确定执行吗？
Msg_RebootAdvAsk|The PC will REBOOT IMMEDIATELY into Windows Advanced Startup (blue troubleshoot menu). Continue?|電腦將會「立即重新開機」並進入 Windows 進階啟動（藍底疑難排解選單）。確定執行嗎？|电脑将会“立即重新启动”并进入 Windows 高级启动（蓝底疑难解答菜单）。确定执行吗？
Msg_RebootNowAsk|Reboot the PC immediately? Please make sure all files are saved.|確定要立即重新開機嗎？請先確認所有檔案已儲存。|确定要立即重新启动吗？请先确认所有文件已保存。
Msg_ActionFail|{0} failed:\n{1}|{0} 失敗：\n{1}|{0} 失败：\n{1}

# === 動作名稱與狀態回饋 ===
Act_Delete|Permanently delete entry (/delete /f)|徹底刪除開機項目 (/delete /f)|彻底删除启动项目 (/delete /f)
Act_HideMenu|Hide from Windows Boot Menu (keep entry)|從 Windows 開機選單隱藏（不刪除實體設定）|从 Windows 启动菜单隐藏（不删除实体设置）
Act_HideFw|Remove (hide) from UEFI boot order|從主機板 UEFI 啟動排序移除（隱藏）|从主板 UEFI 启动排序移除（隐藏）
Act_RestoreLive|Overwrite and restore Local System BCD|覆寫還原本機系統 BCD|覆盖还原本机系统 BCD
Act_BlFwOrder|Modify motherboard UEFI boot order|修改主機板 UEFI 開機順序|修改主板 UEFI 启动顺序
Act_BlFwHide|Hide "{0}" from UEFI boot order|從 UEFI 啟動排序隱藏「{0}」|从 UEFI 启动排序隐藏“{0}”
Act_BlFwDel|Delete UEFI entry "{0}"|徹底刪除 UEFI 項目「{0}」|彻底删除 UEFI 项目“{0}”
Act_BlSafeBoot|Enable Safe Mode (safeboot)|開啟安全模式 (safeboot)|开启安全模式 (safeboot)
Act_BlTestSign|Enable Test Signing (testsigning)|啟用測試簽章 (testsigning)|启用测试签名 (testsigning)
St_CopiedId|Copied identifier: {0}|已複製識別碼：{0}|已复制标识符：{0}
St_UrlCopied|Copied project URL to clipboard: {0}|已複製專案網址至剪貼簿：{0}|已复制项目网址到剪贴板：{0}
St_OrderPending|Boot Menu order adjusted (unsaved). Click "Apply Order" to save.|開機選單順序已調整（尚未寫入系統），請按「套用新順序」儲存。|启动菜单顺序已调整（尚未写入系统），请点击“应用新顺序”保存。
St_FwOrderPending|UEFI order adjusted (unsaved). Click "Apply UEFI Order" to save.|UEFI 順序已調整（尚未寫入主機板），請按「套用 UEFI 順序」儲存。|UEFI 顺序已调整（尚未写入主板），请点击“应用 UEFI 顺序”保存。
St_OrderSaved|New Boot Menu order applied!|已成功寫入新的開機選單順序！|已成功写入新的启动菜单顺序！
St_FwOrderSaved|New UEFI firmware boot order applied!|已成功寫入新的 UEFI 韌體開機順序！|已成功写入新的 UEFI 固件启动顺序！
St_RevertedMenu|Discarded unsaved Boot Menu order changes.|已放棄開機選單排序的未套用調整。|已放弃启动菜单排序的未应用调整。
St_RevertedFw|Discarded unsaved UEFI order changes.|已放棄 UEFI 排序的未套用調整。|已放弃 UEFI 排序的未应用调整。
St_TopAndDefOk|Done: Moved "{0}" to #1 and set as default!|已完成：將「{0}」移至第 1 順位並設為預設開機！|已完成：将“{0}”移至第 1 顺位并设为默认启动！
St_DefaultSet|Set "{0}" ({1}) as default boot entry.|已將「{0}」({1}) 設為預設開機項目。|已将“{0}”({1}) 设为默认启动项目。
St_SeqSet|Scheduled "{0}" for next boot only.|已指定下次重開機僅這一次進入「{0}」。|已指定下次重启仅这一次进入“{0}”。
St_SeqCleared|Cleared next-boot override.|已清除單次開機指定。|已清除单次启动指定。
St_SeqNone|No next-boot entry is currently scheduled.|目前未設定單次開機項目。|当前未设置单次启动项目。
St_Renamed|Renamed {0} to "{1}".|已將 {0} 重新命名為「{1}」。|已将 {0} 重命名为“{1}”。
St_HiddenMenu|Hidden "{0}" from Boot Menu (entry kept).|已從開機選單隱藏「{0}」（未刪除實體設定）。|已从启动菜单隐藏“{0}”（未删除实体设置）。
St_HiddenFw|Hidden "{0}" from UEFI boot order.|已從 UEFI 排序中隱藏「{0}」。|已从 UEFI 排序中隐藏“{0}”。
St_AddedMenu|Added entry to the bottom of the Boot Menu.|已將項目加回開機選單最底端。|已将项目加回启动菜单最底端。
St_AddedFw|Added entry to the bottom of the UEFI boot order.|已將項目加回 UEFI 韌體排序最底端。|已将项目加回 UEFI 固件排序最底端。
St_Cloned|Created test clone "{0}" and added to the bottom of the Boot Menu.|已建立測試副本「{0}」並加入開機選單最底端。|已创建测试副本“{0}”并添加到启动菜单最底端。
St_Deleted|Permanently deleted entry: {0} ({1})|已徹底刪除項目：{0} ({1})|已彻底删除项目：{0} ({1})
St_DeletedFw|Deleted UEFI entry: {0} (if it reappears on reboot, check other disks for leftover EFI partitions).|已刪除 UEFI 項目：{0}（若重開機後自動重現，請檢查其他硬碟是否殘留 EFI 分割區）。|已删除 UEFI 项目：{0}（若重启后自动重现，请检查其他硬盘是否残留 EFI 分区）。
St_OrphanCleared|Removed orphaned reference: {0}|已清除殘留引用：{0}|已清除残留引用：{0}
St_GlobalSaved|Global Boot Manager settings applied!|已成功套用全域開機管理員設定！|已成功应用全局启动管理器设置！
St_OsAdvSaved|Applied advanced parameters for "{0}"!|已套用「{0}」的進階開機參數！|已应用“{0}”的高级启动参数！
St_NoChanges|No changes to apply.|沒有變更需要套用。|没有需要应用的更改。
St_LogCopied|Copied all command log to clipboard.|已將全部指令紀錄複製到剪貼簿。|已将全部命令日志复制到剪贴板。
St_LogCleared|Command log cleared.|已清除指令紀錄。|已清除命令日志。
St_LogSaved|Saved command log to: {0}|已儲存指令紀錄至：{0}|已保存命令日志至：{0}
St_NoUefiMode|UEFI order is unavailable in current mode (requires local BCD on a UEFI system).|目前模式無法使用 UEFI 排序（需為本機 BCD 且偵測到 UEFI 韌體）。|当前模式无法使用 UEFI 排序（需为本机 BCD 且检测到 UEFI 固件）。
St_AlreadyInMenu|This entry is already in the Boot Menu.|此項目已經在開機選單中。|此项目已经在启动菜单中。
St_AlreadyInFw|This entry is already in the UEFI boot order.|此項目已經在 UEFI 排序中。|此项目已经在 UEFI 排序中。