$ErrorActionPreference='Stop'
. "$PSScriptRoot\..\app\windows.ps1"
. "$PSScriptRoot\..\app\purge.ps1"
$root = Join-Path ([IO.Path]::GetTempPath()) ("piw-purge-" + [guid]::NewGuid().ToString('N'))
$profiles = Join-Path $root 'profiles'
$Name = 'demo'
$Record = Join-Path $profiles 'piw-demo.box'
$StartupLink = Join-Path $root 'fake.lnk'
$Sbx = 'mock'
$target = 'piw-demo-aabbccddeeff'
$script:removed = $false
function Invoke-LocalSandbox {
    if (($args -join ' ') -ceq 'ls -q') {
        if (!$script:removed) { $target }
        'piw-other-0123456789ab'
    } elseif (($args -join ' ') -ceq "rm --force $target") { $script:removed = $true }
    else { throw "Unexpected sbx command $args" }
}
function Read-Host { return $reply }
try {
    [void][IO.Directory]::CreateDirectory("$Record.sessions")
    [void][IO.Directory]::CreateDirectory("$Root\layouts")
    Write-PiwFile $Record $target
    Write-PiwFile "$Record.dotnet" 'configured'
    foreach ($file in @("$Record.ready","$Record.2.name","$Record.sessions\2.dir",$StartupLink,"$Root\layouts\sandbox-demo.json","$Profiles\piw-other.box","$Root\brave.dpapi","$Root\radius.dpapi")) {
        Write-PiwFile $file 'fixture'
    }
    $editor = @("$Record.ed25519","$Record.ed25519.pub","$Record.known_hosts","$Record.ssh-config")
    foreach ($file in $editor) { Write-PiwFile $file 'fixture' }
    Write-PiwFile "$Profiles\piw-other.box.ed25519" 'other'
    $workspace = "$Root\layouts\workspace.json"
    Write-PiwFile $workspace '{"version":2,"id":"workspace","active":2,"tabs":[{"profile":"demo"},{"kind":"host"},{"profile":"other"}]}'
    $named = "$Root\layouts\named-desk.json"
    Copy-Item -LiteralPath $workspace -Destination $named
    $Preview = $true
    $reply = 'PURGE demo'
    Remove-PiwProject
    $Preview = $false
    $reply = 'PURGE other'
    Remove-PiwProject
    if ($script:removed -or ![IO.File]::Exists($Record)) { throw 'Preview or mismatched reply deleted a project.' }
    $reply = 'PURGE demo'
    Remove-PiwProject
    $state = [IO.File]::ReadAllText($workspace) | ConvertFrom-Json
    if (([IO.File]::ReadAllText($named) | ConvertFrom-Json).tabs.Count -ne 2) { throw 'Named layout kept a purged project.' }
    if (!$script:removed -or [IO.File]::Exists($Record) -or [IO.File]::Exists("$Record.dotnet") -or [IO.File]::Exists($StartupLink) -or
        [IO.Directory]::Exists("$Record.sessions") -or [IO.File]::Exists("$Record.2.name") -or
        $state.active -ne 1 -or $state.tabs.Count -ne 2 -or $state.tabs[1].profile -ne 'other' -or
        ![IO.File]::Exists("$Root\brave.dpapi") -or ![IO.File]::Exists("$Root\radius.dpapi") -or
        ![IO.File]::Exists("$Profiles\piw-other.box")) { throw 'Unexpected purge result.' }
    if (@($editor | Where-Object { [IO.File]::Exists($_) }).Count -or
        ![IO.File]::Exists("$Profiles\piw-other.box.ed25519")) { throw 'Editor credential purge scope failed.' }
    Write-Output 'OK purge preview, cancellation, scoped delete, mixed layout and shared key retention'
    $script:removed=$false
    Write-PiwFile "$Record.pending" $target
    [void][IO.Directory]::CreateDirectory("$Record.sessions")
    Write-PiwFile "$Record.sessions\2.archived" 'archived'
    Write-PiwFile "$Record.private-requested" 'private'
    Remove-PiwProject
    if (!$script:removed -or [IO.Directory]::Exists("$Record.sessions") -or [IO.File]::Exists("$Record.pending") -or [IO.File]::Exists("$Record.private-requested")) {
        throw 'Pending setup was not purged.'
    }
    Write-Output 'OK interrupted project cleanup'
} finally {
    $full = [IO.Path]::GetFullPath($Root)
    if ([IO.Path]::GetDirectoryName($full) -eq [IO.Path]::GetTempPath().TrimEnd('\') -and
        [IO.Path]::GetFileName($full) -cmatch '^piw-purge-[0-9a-f]{32}$') { Remove-Item -LiteralPath $full -Recurse -Force }
}
