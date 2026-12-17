#Requires -Version 7.0
param([switch]$PromptOff)
# Test the installed interactive prompt in a child process with isolated history.
$ErrorActionPreference = 'Stop'
$env:TERM_PROGRAM = 'WezTerm'
$env:TERM = 'xterm-256color'
$path = Join-Path ([IO.Path]::GetTempPath()) ('piw-prompt-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $path | Out-Null
Push-Location -LiteralPath $path
try {
    $env:_ZO_DATA_DIR = $path
    $env:STARSHIP_CACHE = $path
    $env:STARSHIP_CONFIG = Join-Path $env:LOCALAPPDATA 'PiWezTerm\app\starship-host.toml'
    $env:PIW_PROMPT = if ($PromptOff) { 'off' } else { 'on' }
    $env:STARSHIP_SHELL = $null
    . "$env:LOCALAPPDATA\PiWezTerm\app\host-shell.ps1"
    if ($PromptOff) {
        if ($env:STARSHIP_SHELL) { throw 'PIW_PROMPT=off did not skip Starship.' }
        Write-Output 'OK PowerShell respects PIW_PROMPT=off'
        return
    }
    if ($env:STARSHIP_SHELL -ne 'pwsh') { throw 'Starship did not initialize for PowerShell 7.' }
    foreach ($command in 'z','zi','git','starship','zoxide','fzf') {
        if (!(Get-Command $command -ErrorAction SilentlyContinue)) { throw "Missing $command." }
    }
    & git init --quiet --initial-branch=piw-test
    if ($LASTEXITCODE) { throw 'Could not create test repository.' }
    Set-Content package.json '{}'
    $promptText = & starship prompt | Out-String
    if ($LASTEXITCODE -or !$promptText.Contains('piw-test') -or !$promptText.Contains([char]0xe718)) {
        throw "Git or Node indicator missing from prompt. $promptText"
    }
    $env:STARSHIP_CONFIG = Join-Path $env:LOCALAPPDATA 'PiWezTerm\guest\starship.toml'
    $guestText = & starship prompt | Out-String
    if ($LASTEXITCODE -or !$guestText.Contains('piw-test') -or $guestText -notmatch 'v\d+\.\d+') {
        throw "Guest prompt template failed. $guestText"
    }
    $match = 'one','two' | & fzf --filter=two
    if ($match -ne 'two') { throw 'fzf filter failed.' }
    $dest = Join-Path $path 'jump-here'
    New-Item -ItemType Directory -Path $dest | Out-Null
    & zoxide add $dest
    z jump-here
    if ($PWD.ProviderPath -ne $dest) { throw 'zoxide navigation failed.' }
    Write-Output 'OK PowerShell 7, both Starship templates, Git branch, runtime detection, z, zi and fzf'
} finally {
    Pop-Location
    if ([IO.Path]::GetFullPath($path).StartsWith([IO.Path]::GetTempPath() + 'piw-prompt-')) {
        Remove-Item -LiteralPath $path -Recurse -Force
    }
}
