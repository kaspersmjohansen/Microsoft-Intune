# Set-WindowsLanguage

Intune Platform Script that sets the display language, system locale, region and keyboard layout on Windows 11 devices, for any language. Set `$Language` at the top of the script (BCP-47 tag with region, e.g. `da-DK`, `en-GB`, `de-DE`).

## Use case

Devices are deployed with a different language than the users need, for example an English Windows image in a Danish organization. A plain `Set-WinUserLanguageList` from a platform script only changes SYSTEM, so existing users are not affected. This script handles both the machine and the users.

## What it does

- Installs the language pack if missing (`Install-Language`, needs Windows Update access).
- Sets system preferred UI language, system locale, culture, home location and default input method.
- Derives the keyboard layout and region from the language. Override the keyboard with `$Keyboard`, e.g. `'0407:00000407'`.
- Copies the settings to the welcome screen and new user accounts.
- Registers a logon scheduled task (`Set-Language`) that applies the per-user settings once per user and language. The task uses SIDs, so it works on any Windows display language.
- Creates `Language change complete - restart now.txt` on the public desktop when everything has finished. A one-time startup task (`Set-Language-Cleanup`) removes it after the restart.
- Does not restart the device. Tell users to restart when the marker file appears.

## Implement in Intune

1. Edit `$Language` (and optionally `$Keyboard`) in the script.
2. Intune admin center > Devices > Scripts and remediations > Platforms > Windows 10 and later > Add.
3. Upload `Set-WindowsLanguage.ps1`.
4. Settings:
   - Run this script using the logged on credentials: **No** (runs as SYSTEM)
   - Enforce script signature check: No
   - Run script in 64-bit PowerShell host: **Yes**
5. Assign to a device group.

The language pack download can take 20 minutes or more, so the script takes a while to finish. Wait for the marker file before restarting.

## Logging and verification

Log: `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\SetLanguage.log` (included in Intune diagnostics collection). Per-user entries are tagged with the username.

A successful run ends with `Done. Restart marker created`. A failure logs `[ERROR]` with the message and the script exits with code 1.

## Notes

- Changing `$Language` and redeploying makes each user's settings update again at next logon.
- Platform scripts run once per device unless the script content changes.
- Tested on Windows 11 26H2.
