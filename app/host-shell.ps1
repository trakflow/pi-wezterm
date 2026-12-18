#Requires -Version 7.0
# Run only in the dedicated Windows shell. Never write to the user's PowerShell profiles.
if ($global:PiWezTermShellLoaded) { return }
if ($env:PIW_HOST_DIR) {
    $target = $env:PIW_HOST_DIR
    Remove-Item Env:PIW_HOST_DIR
    try {
        if ($target -notmatch '^[a-z]:[\\/]') { throw 'Invalid drive path.' }
        Set-Location -LiteralPath $target -ErrorAction Stop
    } catch {
        Set-Location -LiteralPath $HOME
        Write-Warning 'The saved folder is unavailable. Opened your home directory.'
    }
}
$settings = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $env:LOCALAPPDATA 'PiWezTerm\shell.json') | ConvertFrom-Json
$dirs = @($settings.starship.exe,$settings.zoxide.exe,$settings.fzf.exe,$settings.git) |
    ForEach-Object { Split-Path -Parent $_ } | Select-Object -Unique
$env:Path = ($dirs -join ';') + ';' + $env:Path
$OutputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
if ($env:PIW_PROMPT -ne 'off') {
    $personal = Test-Path -LiteralPath (Join-Path $HOME '.config\starship.toml')
    if ($env:XDG_CONFIG_HOME -and [IO.Path]::IsPathRooted($env:XDG_CONFIG_HOME)) {
        $personal = $personal -or (Test-Path -LiteralPath (Join-Path $env:XDG_CONFIG_HOME 'starship.toml'))
    }
    if (!(Test-Path Env:STARSHIP_CONFIG) -and !$personal) {
        $env:STARSHIP_CONFIG = Join-Path $PSScriptRoot 'starship-host.toml'
    }
    Invoke-Expression (& $settings.starship.exe init powershell | Out-String)
}
if (!(Get-Command z,zi -ErrorAction SilentlyContinue)) {
    Invoke-Expression (& $settings.zoxide.exe init powershell | Out-String)
}
$global:PiWezTermShellLoaded = $true
Write-Host 'Windows host | PowerShell 7 | Ctrl+Shift+O opens the picker' -ForegroundColor Cyan

if ($env:WEZTERM_PANE -and $env:PIW_MODE -eq 'host') {
    Import-Module PSReadLine
    if ($PSStyle.Progress.PSObject.Properties['UseOSCIndicator']) {
        $PSStyle.Progress.UseOSCIndicator = $true
    }
    function global:Write-PiwVar([string]$Key, [string]$Value) {
        $data = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Value))
        [Console]::Write("`e]1337;SetUserVar=$Key=$data`a")
    }
    Write-PiwVar PIW_PID $PID
    Write-PiwVar PIW_KIND host
    $global:PiwPrompt = (Get-Command prompt).ScriptBlock
    $global:PiwReading = (Get-Command PSConsoleHostReadLine).ScriptBlock
    $global:PiwRanCommand = $false
    function global:prompt {
        $succeeded = $?
        $rendered = & $global:PiwPrompt
        if ($global:PiwRanCommand) {
            $code = [int](!$succeeded)
            [Console]::Write("`e]133;D;$code`a")
            Write-PiwVar PIW_STATE $(if ($succeeded) { 'ok' } else { 'failed' })
            $global:PiwRanCommand = $false
        } else {
            Write-PiwVar PIW_STATE idle
        }
        if ($PWD.Provider.Name -eq 'FileSystem' -and $PWD.ProviderPath -match '^[a-z]:[\\/]') {
            Write-PiwVar PIW_DIR $PWD.ProviderPath
            [Console]::Write("`e]7;$([uri]::new($PWD.ProviderPath).AbsoluteUri)`a")
        } else {
            Write-PiwVar PIW_DIR ''
        }
        [Console]::Write("`e]133;A`a")
        return $rendered
    }
    function global:PSConsoleHostReadLine {
        [System.Diagnostics.DebuggerHidden()]param()
        [Console]::Write("`e]133;B`a")
        $line = & $global:PiwReading
        if (![string]::IsNullOrWhiteSpace($line)) {
            $global:PiwRanCommand = $true
            # Parse without evaluating. Never send arguments or dynamic expressions.
            $tree = [Management.Automation.Language.Parser]::ParseInput($line,[ref]$null,[ref]$null)
            $cmd = $tree.Find({ param($node) $node -is [Management.Automation.Language.CommandAst] }, $false)
            $app = if ($cmd) { [IO.Path]::GetFileName($cmd.GetCommandName()) -replace '\.exe$','' }
            if ($app -notmatch '^[a-z0-9_.+-]{1,36}$') { $app = '' }
            Write-PiwVar PIW_APP $app
            [Console]::Write("`e]133;C`a")
            Write-PiwVar PIW_STATE busy
        }
        return $line
    }
}
