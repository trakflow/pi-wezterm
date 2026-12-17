# Archives are opaque guest data. Do not extract them on Windows.
function Invoke-PiwBackup([string]$Box, [string]$App) {
    $token = [guid]::NewGuid().ToString('N')
    $remote = '/opt/piw/transfer-' + $token + '.tgz'
    $folder = "$Record.sessions"
    $store = Join-Path $Root 'backups'
    [void][IO.Directory]::CreateDirectory($store)
    if ((Get-Item -LiteralPath $store -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Expected a local backup directory.' }
    try {
        if ($Command -eq 'backup') {
            $file = Join-Path $store ("$Name-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $token.Substring(0,8) + '.tgz')
            $sessions = @(1)
            if ([IO.Directory]::Exists($folder)) {
                $sessions += @(Get-ChildItem -LiteralPath $folder -File -Filter '*.dir' | ForEach-Object {
                    if ($_.BaseName -cmatch '\A[1-9][0-9]{0,7}\z') { [int]$_.BaseName }
                })
            }
            $metadata = foreach ($id in $sessions) {
                $dir = if ($id -eq 1) { '/work' } else { [IO.File]::ReadAllText("$folder\$id.dir") }
                $title = if ([IO.File]::Exists("$Record.$id.name")) { [IO.File]::ReadAllText("$Record.$id.name") } else { '' }
                if ($dir -cnotmatch '\A/(?:work|piw-trees)(?:/|\z)') { Write-Warning "Pi $id uses a folder outside /work and /piw-trees. Its files are excluded." }
                @{id=[string]$id; dir=$dir; title=$title; archived=[IO.File]::Exists("$folder\$id.archived")}
            }
            [Console]::Error.WriteLine('This creates an unencrypted local copy of /work, managed worktrees and Pi histories. Keep both output files private.')
            Invoke-LocalSandbox exec --no-progress --user root $Box bash "$App/session.sh" backup 1 $token
            Invoke-LocalSandbox cp ($Box + ':' + $remote) $file | Out-Null
            $manifest = @{version=1; sha256=(Get-PiwFileSha256 $file); sessions=@($metadata)}
            Write-PiwFile "$file.json" ($manifest | ConvertTo-Json -Depth 5)
            Write-Output $file
            return
        }
        if (![IO.Path]::IsPathRooted($BackupFile) -or ![IO.File]::Exists($BackupFile) -or ![IO.File]::Exists("$BackupFile.json")) {
            throw 'Provide the absolute path to a trusted .tgz and keep the .tgz.json file next to it.'
        }
        $manifest = [IO.File]::ReadAllText("$BackupFile.json") | ConvertFrom-Json
        if ($manifest.version -ne 1 -or $manifest.sha256 -cne (Get-PiwFileSha256 $BackupFile)) { throw 'Backup checksum or version mismatch.' }
        if ([IO.Directory]::Exists($folder) -or [IO.File]::Exists("$Record.1.name")) { throw 'Restore into a fresh project.' }
        $seen = @{}
        foreach ($entry in $manifest.sessions) {
            if ($entry.id -isnot [string] -or $entry.id -cnotmatch '\A[1-9][0-9]{0,7}\z' -or $seen[$entry.id] -or
                $entry.dir -isnot [string] -or $entry.dir -cnotmatch '\A/[^\x00-\x1f\x7f]{0,4095}\z' -or
                $entry.title -isnot [string] -or $entry.title.Length -gt 256 -or $entry.title -match '[\x00-\x1f\x7f]' -or
                $entry.archived -isnot [bool]) { throw 'Invalid session metadata.' }
            $seen[$entry.id] = $true
        }
        if (!$seen['1']) { throw 'Missing default session.' }
        Invoke-LocalSandbox cp $BackupFile ($Box + ':' + $remote) | Out-Null
        Invoke-LocalSandbox exec --no-progress --user root $Box bash "$App/session.sh" restore 1 $token
        [void][IO.Directory]::CreateDirectory($folder)
        foreach ($entry in $manifest.sessions) {
            $id = $entry.id
            if ($entry.title) { Write-PiwFile "$Record.$id.name" $entry.title }
            if ($id -eq '1') { continue }
            Write-PiwFile "$folder\$id.dir" $entry.dir
            if ($entry.archived) { Write-PiwFile "$folder\$id.archived" 'archived' }
        }
        Write-Host "Restored /work, managed worktrees and saved Pi conversations. Open with piw open $Name."
    } finally {
        try { Invoke-LocalSandbox exec --no-progress --user root $Box rm -f -- $remote }
        catch { Write-Warning "Could not remove the temporary guest transfer $remote." }
    }
}
