# User-owned settings live beside, never inside, the replaceable app directory.
$PreferencesPath = Join-Path $Root 'preferences.json'
$ModePath = Join-Path $Root 'installation.txt'
$TerminalInstall = [IO.File]::Exists($ModePath) -and [IO.File]::ReadAllText($ModePath).Trim() -eq 'terminal'

function Get-PiwPreferences {
    $defaults = [ordered]@{
        Start = $(if ($TerminalInstall) { 'windows' } else { 'picker' })
        Recent = 'on'
        Prompt = 'default'
        FontSize = 19
        Opacity = 95
        Padding = 6
        TabsKey = 'b'
        FoldersKey = 'f'
        LayoutsKey = 'l'
    }
    if ([IO.File]::Exists($PreferencesPath)) {
        try {
            $saved = [IO.File]::ReadAllText($PreferencesPath) | ConvertFrom-Json -ErrorAction Stop
            foreach ($key in @($defaults.Keys)) {
                if ($null -ne $saved.$key) { $defaults[$key] = $saved.$key }
            }
        } catch { Write-Warning "Cannot read $PreferencesPath. Using defaults." }
    }
    return $defaults
}

function Set-PiwPreferences($Options) {
    $settings = Get-PiwPreferences
    $changed = $false
    foreach ($key in @($settings.Keys)) {
        if ($Options.ContainsKey($key)) {
            $value = $Options[$key]
            if ($value -is [string]) { $value = $value.ToLowerInvariant() }
            $settings[$key] = $value
            $changed = $true
        }
    }
    if ($changed) {
        if (@($settings.TabsKey,$settings.FoldersKey,$settings.LayoutsKey | Sort-Object -Unique).Count -ne 3) {
            throw 'Choose three different Ctrl+Alt letters for tabs, folders and layouts.'
        }
        Write-PiwFile $PreferencesPath ($settings | ConvertTo-Json)
        Write-Output 'Saved. Restart the managed window to apply all settings.'
    }
    [pscustomobject]$settings
}

function Set-PiwExplorer([string]$Action, [string]$Classes = 'HKCU:\Software\Classes') {
    if ($Action -notin 'enable','disable') { throw 'Use piw explorer enable or piw explorer disable.' }
    $script = Join-Path $PSScriptRoot 'launcher.ps1'
    foreach ($kind in 'Directory','Directory\Background') {
        $key = "$Classes\$kind\shell\PiWezTerm"
        $target = if ($kind -eq 'Directory') { '%1' } else { '%V' }
        # Explorer supplies one quoted argument to -File. A trailing dot also
        # protects the closing quote when the selected directory is a drive root.
        $line = '"' + $WindowsPowerShell + '" -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $script + '" host -HostPath "' + $target + '\."'
        if (Test-Path -LiteralPath $key) {
            if ((Get-Item -LiteralPath $key).GetValue('PiwOwner') -ne $script) {
                throw 'This menu name belongs to a different installation.'
            }
        }
        if ($Action -eq 'enable') {
            [void](New-Item -Path "$key\command" -Force)
            Set-ItemProperty -LiteralPath $key -Name PiwOwner -Value $script
            Set-Item -LiteralPath $key -Value 'Open in Pi WezTerm'
            Set-Item -LiteralPath "$key\command" -Value $line
        } elseif (Test-Path -LiteralPath $key) {
            foreach ($item in "$key\command",$key) {
                if (Test-Path -LiteralPath $item) {
                    if ((Get-Item -LiteralPath $item).SubKeyCount) { throw 'Unexpected nested Explorer menu. Leaving it alone.' }
                    Remove-Item -LiteralPath $item
                }
            }
        }
    }
    Write-Output "Explorer menu updated ($Action). Check Show more options in a folder."
}
