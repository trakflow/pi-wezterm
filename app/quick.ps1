# A Windows shortcut provides the global hotkey without a resident helper.
function Install-PiwShortcut([string]$AppPath) {
    $hostLink = Join-Path ([Environment]::GetFolderPath('Programs')) 'Pi WezTerm PowerShell.lnk'
    if (!(Test-Path -LiteralPath $hostLink)) {
        $local = (New-Object -ComObject WScript.Shell).CreateShortcut($hostLink)
        $local.TargetPath = $WindowsPowerShell
        $local.Arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $AppPath + '\launcher.ps1" host'
        $local.WorkingDirectory = $env:USERPROFILE
        $local.Description = 'Open a Windows PowerShell 7 tab in Pi WezTerm'
        $local.Save()
    }
    $path = Join-Path ([Environment]::GetFolderPath('Programs')) 'Pi WezTerm Quick.lnk'
    if (Test-Path -LiteralPath $path) { return } # Preserve a customized shortcut.
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut($path)
    $link.TargetPath = $WindowsPowerShell
    $link.Arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $AppPath + '\launcher.ps1" quick'
    $link.WorkingDirectory = $env:USERPROFILE
    $link.Description = 'Show or minimize Pi WezTerm'
    $link.Hotkey = 'CTRL+ALT+T'
    $link.Save()
    Write-Output 'Use Ctrl+Alt+T to show or hide Pi WezTerm.'
}

function Show-PiwWindow([string]$Class, [switch]$Toggle, [switch]$CheckOnly) {
    $config = Join-Path $PSScriptRoot 'wezterm.lua'
    $session = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $windows = @(Get-CimInstance Win32_Process -Filter "Name='wezterm-gui.exe' AND SessionId=$session" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -and $_.CommandLine.IndexOf($config,[StringComparison]::OrdinalIgnoreCase) -ge 0 -and
            (!$Class -or $_.CommandLine -match ('--class\s+"?' + [regex]::Escape($Class) + '(?:"|\s|$)')) } |
        Sort-Object CreationDate -Descending | ForEach-Object {
            $process = Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue
            if ($process -and $process.MainWindowHandle -ne [IntPtr]::Zero) { $process.MainWindowHandle }
        })
    if (!$windows.Count) { return $false }
    if ($CheckOnly) { return $true }
    if (!('PiwWindow' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class PiwWindow {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr window, int action);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
}
'@
    }
    $focused = [PiwWindow]::GetForegroundWindow()
    if ($Toggle -and $windows -contains $focused) {
        [void][PiwWindow]::ShowWindowAsync($focused,6)
    } else {
        $handle = $windows[0]
        if ([PiwWindow]::IsIconic($handle)) { [void][PiwWindow]::ShowWindowAsync($handle,9) }
        [void][PiwWindow]::SetForegroundWindow($handle)
    }
    return $true
}
