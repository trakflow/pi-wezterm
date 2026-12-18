#Requires -Version 5.1
# Exercise the public installer and launcher with an isolated user data directory.
param([switch]$Online)
$ErrorActionPreference = 'Stop'
$source = Split-Path -Parent $PSScriptRoot
$old = $env:LOCALAPPDATA
$work = Join-Path ([IO.Path]::GetTempPath()) ('piw-desktop-' + [guid]::NewGuid().ToString('N'))
$registry = 'HKCU:\Software\PiWezTerm-Test-' + [guid]::NewGuid().ToString('N')
$originalPath = $env:Path
$originalMode = $env:PIW_MODE
function ConvertTo-TestHex($value) {
    [BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($value)).Replace('-','')
}
try {
    $env:LOCALAPPDATA = $work
    $env:PIW_MODE = 'tabs'
    . "$source\app\windows.ps1"
    [void][IO.Directory]::CreateDirectory($Root)
    Copy-Item -LiteralPath "$old\PiWezTerm\terminal.json" -Destination $Root
    $full = [IO.File]::ReadAllText("$old\PiWezTerm\shell.json")
    if (!$Online) {
        $cached = $full | ConvertFrom-Json
        foreach ($tool in 'starship','zoxide','fzf') {
            $cached.$tool = [pscustomobject]@{ exe = $cached.$tool.exe }
        }
        Write-PiwFile "$Root\shell.json" ($cached | ConvertTo-Json -Depth 4)
    }
    $plan = & "$source\install.ps1" -TerminalOnly -Plan
    if ($plan -match 'Docker|Hypervisor|guest releases') { throw 'Terminal plan includes guest requirements.' }
    & "$source\install.ps1" -TerminalOnly -Offline:(!$Online) -NoRegistration
    $entry = "$Root\app\launcher.ps1"
    if ((Get-ChildItem -Path "$Root\tools" -File -Recurse -Filter '*linux*')) { throw 'Downloaded guest tools during terminal-only install.' }
    if ((& $entry preferences).Start -ne 'windows') { throw 'Wrong default in a terminal-only installation.' }
    if (!((& $entry doctor) -match 'Windows terminal ready')) { throw 'Host diagnostics failed.' }
    try { & $entry setup demo -NoOpen; throw 'Unexpected guest setup' }
    catch { if ($_.Exception.Message -notmatch 'enable-pi') { throw } }
    Write-Output 'OK Windows-only install, startup and doctor without a guest'
    # Use the real cmd -> Windows PowerShell entry point. Capture its request
    # in this disposable installation without raising a user's terminal.
    $folder = Join-Path $work ('Space & [Local] #42 !piw! ' + [char]960)
    [void][IO.Directory]::CreateDirectory($folder)
    Add-Content -LiteralPath "$Root\app\quick.ps1" -Value "`r`nfunction Show-PiwWindow { return `$true }"
    Push-Location -LiteralPath $folder
    try {
        & "$Root\app\piw.cmd" host
        if ($LASTEXITCODE) { throw 'piw.cmd host failed.' }
        $requests = @(Get-ChildItem -LiteralPath "$Root\requests" -Filter '*.json')
        if ($requests.Count -ne 1) { throw 'Expected one host request.' }
        $request = [IO.File]::ReadAllText($requests[0].FullName) | ConvertFrom-Json
        if ($request.action -ne 'host' -or $request.dir -cne $folder) {
            throw "piw host lost the literal caller directory. Opened $($request.dir) instead."
        }
    } finally { Pop-Location }
    Write-Output 'OK piw.cmd host preserves a literal Windows working directory'
    & $entry preferences -Start host -Recent off -TabsKey j -FontSize 16 -Padding 3 -Opacity 80 -Prompt off | Out-Null
    try { & $entry preferences -TabsKey f; throw 'Accepted a duplicate shortcut.' }
    catch { if ($_.Exception.Message -notmatch 'different Ctrl') { throw } }
    if ((& $entry preferences).TabsKey -ne 'j') { throw 'Preferences lost.' }
    $terminal = Get-PiwTerminal
    $keys = @(& $terminal --config-file "$Root\app\wezterm.lua" show-keys --lua)
    if (!($keys -cmatch "key = 'j'" -match "mods = '(CTRL\|ALT|ALT\|CTRL)'" -match 'EmitEvent')) { throw 'Shortcut override failed.' }
    $probe = @'
local c=dofile(require('wezterm').config_dir..'/wezterm.lua')
assert(c.font_size==16 and c.window_padding.left==3 and c.window_background_opacity==0.8)
return {keys={{key='F10',mods='CTRL',action=require('wezterm').action.EmitEvent('settings-ok')}}}
'@
    Write-PiwFile "$Root\app\probe.lua" $probe
    if (!(@(& $terminal --config-file "$Root\app\probe.lua" show-keys --lua) -match 'settings-ok')) { throw 'Appearance settings missing.' }
    $before = Get-PiwFileSha256 "$Root\preferences.json"
    & "$Root\install.ps1" -TerminalOnly -Offline -NoRegistration
    if ($before -ne (Get-PiwFileSha256 "$Root\preferences.json")) { throw 'Upgrade overwrote preferences.' }
    Write-PiwFile "$Root\shell.json" $full
    & "$source\install.ps1" -Offline -NoRegistration
    if ($before -ne (Get-PiwFileSha256 "$Root\preferences.json") -or
        [IO.File]::ReadAllText("$Root\installation.txt") -ne 'full') { throw 'Failed to enable Pi after Windows setup.' }
    if (!((& $entry doctor -HostOnly) -match 'Windows terminal ready')) { throw 'Independent doctor failed.' }
    Write-Output 'OK custom key, appearance, persistent preferences and full upgrade'
    . "$Root\app\preferences.ps1"
    Set-PiwExplorer enable $registry
    foreach ($kind in 'Directory','Directory\Background') {
        $line = (Get-Item -LiteralPath "$registry\$kind\shell\PiWezTerm\command").GetValue('')
        if (!$line.Contains('" host -HostPath "%') -or !$line.Contains($entry)) { throw 'Bad Explorer command.' }
    }
    Set-PiwExplorer disable $registry
    if (Test-Path -LiteralPath "$registry\Directory\shell\PiWezTerm") { throw 'Explorer command survived disable.' }
    . "$Root\app\editor.ps1"
    $folder = Join-Path $work ('A & [100%] #' + [char]960)
    [void][IO.Directory]::CreateDirectory($folder)
    $file = Join-Path $folder 'file$(literal).ts'
    Write-PiwFile $file 'fixture'
    $target = Resolve-PiwLocalTarget (ConvertTo-TestHex $file) -FileTarget
    $arguments = @(Get-PiwLocalArguments $target -FileTarget -Position '42:7')
    if ($arguments.Count -ne 2 -or $arguments[0] -ne '--goto' -or $arguments[1] -cne ('"'+$file+':42:7"')) { throw 'Local link changed.' }
    $uri = (Get-PiwLocalArguments (Resolve-PiwLocalTarget (ConvertTo-TestHex $folder))).Substring('--folder-uri='.Length)
    if (([Uri]$uri).LocalPath -cne $folder) { throw 'Bad local folder URI.' }
    foreach ($bad in @('\\server\files\a','/work','..\a',($file+':stream'),'C:\missing-piw-test\file.txt')) {
        $rejected=$false
        try { Resolve-PiwLocalTarget (ConvertTo-TestHex $bad) -FileTarget } catch { $rejected=$true }
        if (!$rejected) { throw 'Accepted invalid Windows target.' }
    }
    Write-Output 'OK disposable Explorer entries, local editor paths and line/column'
} finally {
    $env:LOCALAPPDATA=$old
    $env:Path=$originalPath
    $env:PIW_MODE=$originalMode
    if ($registry -cmatch '^HKCU:\\Software\\PiWezTerm-Test-[0-9a-f]{32}$' -and (Test-Path -LiteralPath $registry)) {
        Remove-Item -LiteralPath $registry -Recurse -Force
    }
    if ([IO.Directory]::Exists($work) -and (Resolve-Path -LiteralPath $work).Path -ceq $work -and
        [IO.Path]::GetDirectoryName($work) -eq [IO.Path]::GetTempPath().TrimEnd('\') -and
        [IO.Path]::GetFileName($work) -cmatch '^piw-desktop-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $work -Recurse -Force
    }
}
