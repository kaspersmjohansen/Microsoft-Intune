<#
.SYNOPSIS
    Sets language, locale, region and keyboard layout for any language. Intune Platform Script (SYSTEM, 64-bit).
.DESCRIPTION
    Set $Language below (BCP-47 tag, e.g. da-DK, en-GB, de-DE, sv-SE).
    Machine: language pack, system UI language, system locale, default input method, welcome screen and new users.
    Existing users: a logon scheduled task applies per-user settings once per user and language.
    Keyboard: default layout of the language, or set $Keyboard to override (e.g. '0407:00000407').
    Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\SetLanguage.log
    A restart is not forced. When the script finishes, a marker file appears on the public desktop (all users) to signal that a restart is safe.
    A one-time startup task removes the marker after the restart. Settings are fully applied after the restart and next logon.
.NOTES
    Kasper Johansen - kasperjohansen.net
#>
#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param()
$ErrorActionPreference = 'Stop'

$Language = 'da-DK'
$Keyboard = $null

$LogFile = Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs\SetLanguage.log'
$UserDir = Join-Path $env:ProgramData 'SetLanguage'
$UserScr = Join-Path $UserDir 'Set-UserLanguage.ps1'
$Marker  = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Language change complete - restart now.txt'

function Write-Log ([string]$Message, [string]$Level = 'INFO') {
    Add-Content -Path $LogFile -Value ('{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message)
}

# Per-user script, runs in the user context at logon
$UserCode = @'
param([string]$Language, [string]$Tip, [int]$GeoId)
$ErrorActionPreference = 'Stop'
$LogFile = Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs\SetLanguage.log'
function Write-Log ([string]$Message, [string]$Level = 'INFO') {
    Add-Content -Path $LogFile -Value ('{0} [{1}] [{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $env:USERNAME, $Message)
}
try {
    $Key = 'HKCU:\Software\SetLanguage'
    if ((Get-ItemProperty -Path $Key -ErrorAction SilentlyContinue).Done -eq $Language) { exit 0 }
    $List = New-WinUserLanguageList -Language $Language
    $List[0].InputMethodTips.Clear()
    $List[0].InputMethodTips.Add($Tip)
    Set-WinUserLanguageList -LanguageList $List -Force
    Set-Culture -CultureInfo $Language
    Set-WinHomeLocation -GeoId $GeoId
    Set-WinUILanguageOverride -Language $Language
    New-Item -Path $Key -Force | Out-Null
    Set-ItemProperty -Path $Key -Name Done -Value $Language
    Write-Log "User settings applied: $Language"
}
catch { Write-Log "User settings failed: $($_.Exception.Message)" 'ERROR'; exit 1 }
'@

try {
    New-Item -Path (Split-Path $LogFile) -ItemType Directory -Force | Out-Null
    Remove-Item -LiteralPath $Marker -Force -ErrorAction SilentlyContinue
    Write-Log "Start, language $Language, user $([Security.Principal.WindowsIdentity]::GetCurrent().Name), 64-bit: $([Environment]::Is64BitProcess)"

    # Derive keyboard and region from the language
    $List = New-WinUserLanguageList -Language $Language
    $Tip  = if ($Keyboard) { $Keyboard } else { $List[0].InputMethodTips[0] }
    $GeoId = [System.Globalization.RegionInfo]::new($Language).GeoId
    Write-Log "Keyboard $Tip, GeoId $GeoId"

    # 1. Language pack
    if (Get-InstalledLanguage -Language $Language -ErrorAction SilentlyContinue) { Write-Log "$Language already installed" }
    else { Install-Language -Language $Language | Out-Null; Write-Log "$Language installed" }

    # 2. Machine settings
    Set-SystemPreferredUILanguage -Language $Language
    Set-WinUILanguageOverride -Language $Language
    Set-WinSystemLocale -SystemLocale $Language
    Set-Culture -CultureInfo $Language
    Set-WinHomeLocation -GeoId $GeoId
    $List[0].InputMethodTips.Clear()
    $List[0].InputMethodTips.Add($Tip)
    Set-WinUserLanguageList -LanguageList $List -Force
    Set-WinDefaultInputMethodOverride -InputTip $Tip
    Write-Log 'Machine settings applied'

    # 3. Welcome screen and new accounts
    Copy-UserInternationalSettingsToSystem -WelcomeScreen $true -NewUser $true
    Write-Log 'Settings copied to welcome screen and new users'

    # 4. Existing users: per-user logon task
    New-Item -Path $UserDir -ItemType Directory -Force | Out-Null
    Set-Content -Path $UserScr -Value $UserCode -Encoding UTF8
    $TaskArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$UserScr`" -Language `"$Language`" -Tip `"$Tip`" -GeoId $GeoId"
    $TaskParams = @{
        TaskName  = 'Set-Language'
        Action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $TaskArgs
        Trigger   = New-ScheduledTaskTrigger -AtLogOn
        Principal = New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited   # BUILTIN\Users, SID is language independent
        Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Force     = $true
    }
    Register-ScheduledTask @TaskParams | Out-Null
    Write-Log 'Per-user logon task registered'

    # 5. Restart marker on the public desktop, removed by a one-time startup task after the restart
    Set-Content -Path $Marker -Value 'The language change is complete. Please restart the computer now. This file is removed automatically after the restart.'
    $Cleanup = "Remove-Item -LiteralPath '$Marker' -Force -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName 'Set-Language-Cleanup' -Confirm:`$false"
    $CleanParams = @{
        TaskName  = 'Set-Language-Cleanup'
        Action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command `"$Cleanup`""
        Trigger   = New-ScheduledTaskTrigger -AtStartup
        Principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -RunLevel Highest
        Force     = $true
    }
    Register-ScheduledTask @CleanParams | Out-Null
    Write-Log "Done. Restart marker created: $Marker"
    exit 0
}
catch {
    Write-Log "Failed: $($_.Exception.Message)" 'ERROR'
    exit 1
}
