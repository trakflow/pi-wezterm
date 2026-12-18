# Dot-sourced by the launcher only after an explicit project name was supplied.
function Get-PiwRemovalTarget {
    if ([IO.File]::Exists($Record)) { return Get-PiwBox $Name }
    if ([IO.File]::Exists("$Record.pending")) { return [IO.File]::ReadAllText("$Record.pending") }
    throw "No project or pending setup named $Name."
}

function Remove-PiwProject {
    if (!$Sbx) { throw 'Docker Sandboxes is required to check the removal target.' }
    if ($Name -cnotmatch '\A[a-z][a-z0-9-]{0,35}\z') { throw 'Invalid project name.' }
    $box = Get-PiwRemovalTarget
    if ($box -cnotmatch "\Apiw-$Name-[0-9a-f]{12}\z") { throw 'Invalid project identity.' }
    $exists = @(Invoke-LocalSandbox ls -q) -ccontains $box
    Write-Host "Project $Name    Local sandbox $box"
    if ($exists) {
        Write-Host 'Permanent removal includes all guest files, processes, Pi histories, inbox and sandbox-scoped secrets.'
    } else { Write-Host 'Sandbox already absent. Only local project records will be removed.' }
    Write-Host "Removes the project profile, local editor keys, session names, saved tabs and sign-in shortcut for $Name."
    Write-Host 'Shared Windows keys, Windows files outside the project records and other sandboxes stay in place.'
    if ($Preview) { return }
    $answer = Read-Host "Type PURGE $Name to confirm"
    if ($answer -cne "PURGE $Name") { Write-Host 'Cancelled. Nothing removed.'; return }
    $setupLock = [Threading.Mutex]::new($false,"Local\PiWezTerm-Setup-$Name")
    $setupHeld = $false
    $lock = [Threading.Mutex]::new($false, "Local\PiWezTerm-$box")
    $held = $false
    $purging = "$Profiles\$box.purging"
    $marked = $false
    try {
        try { $setupHeld = $setupLock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $setupHeld = $true }
        if (!$setupHeld) { throw 'Setup is in progress. Wait until it finishes.' }
        try { $held = $lock.WaitOne(30000) } catch [Threading.AbandonedMutexException] { $held = $true }
        if (!$held) { throw 'Project is busy. Try again when setup has finished.' }
        if ((Get-PiwRemovalTarget) -cne $box -or (@(Invoke-LocalSandbox ls -q) -ccontains $box) -ne $exists) {
            throw 'The project changed after the preview. Check it and retry.'
        }
        $sessions = "$Record.sessions"
        $paths = @($Profiles,"$Root\layouts",$sessions)
        foreach ($path in $paths) {
            if ((Test-Path -LiteralPath $path) -and ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw "Refusing to follow a link in project records: $path"
            }
        }
        if ($exists) {
            Write-PiwFile $purging 'purging'
            $marked = $true
            Invoke-LocalSandbox rm --force $box
            if (@(Invoke-LocalSandbox ls -q) -ccontains $box) { throw 'Removal did not complete. Local records retained.' }
        }
        $files = @($StartupLink,"$Record.ready","$Record.key-set","$Record.private-requested","$Record.learn","$Record.network","$Record.dotnet","$Record.brave",
            "$Record.ssh-config","$Record.known_hosts","$Record.ed25519","$Record.ed25519.pub")
        foreach ($file in Get-ChildItem -LiteralPath $Profiles -File -Filter "piw-$Name.box.*.name") {
            if ($file.Name -cmatch "\Apiw-$Name\.box\.[1-9][0-9]{0,7}\.name\z") { $files += $file.FullName }
        }
        if ([IO.Directory]::Exists($sessions)) {
            foreach ($file in Get-ChildItem -LiteralPath $sessions -File) {
                if ($file.Name -cmatch '\A[1-9][0-9]{0,7}\.(dir|archived)\z') { $files += $file.FullName }
            }
        }
        foreach ($ext in @('', '.previous', '.tmp')) { $files += "$Root\layouts\sandbox-$Name.json$ext" }
        foreach ($path in $files) {
            if ([IO.File]::Exists($path)) { Remove-Item -LiteralPath $path -Force }
        }
        if ([IO.Directory]::Exists($sessions) -and !(Get-ChildItem -LiteralPath $sessions -Force)) {
            [IO.Directory]::Delete($sessions, $false)
        }
        # Each managed tab belongs to one project or Windows. Keep the surviving selection.
        foreach ($file in Get-ChildItem -LiteralPath "$Root\layouts" -File -ErrorAction SilentlyContinue) {
            if ($file.Name -cnotmatch '\A(workspace|named-[a-z][a-z0-9-]{0,35})\.json(\.previous)?\z' -or
                ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
            $path = $file.FullName
            try { $state = [IO.File]::ReadAllText($path) | ConvertFrom-Json }
            catch { Write-Warning "Skipped unreadable layout $path."; continue }
            if ($state.id -ne 'workspace' -or $state.version -ne 2) { continue }
            $keep = @()
            $active = 1
            for ($i=0; $i -lt $state.tabs.Count; $i++) {
                $leaf = $state.tabs[$i]
                while ($leaf.direction) { $leaf = $leaf.first }
                if ($leaf.profile -ceq $Name) { continue }
                $keep += $state.tabs[$i]
                if ($state.active -eq ($i+1)) { $active = $keep.Count }
            }
            if ($keep.Count -eq $state.tabs.Count) { continue }
            if (!$keep.Count) { Remove-Item -LiteralPath $path -Force; continue }
            $state.tabs = $keep
            $state.active = $active
            Write-PiwFile $path ($state | ConvertTo-Json -Depth 85 -Compress)
        }
        foreach ($identity in @($Record,"$Record.pending")) {
            if ([IO.File]::Exists($identity)) { Remove-Item -LiteralPath $identity }
        }
        Write-Host "Purged $Name."
    } finally {
        if ($marked) { Remove-Item -LiteralPath $purging -ErrorAction SilentlyContinue }
        if ($held) { $lock.ReleaseMutex() }
        $lock.Dispose()
        if ($setupHeld) { $setupLock.ReleaseMutex() }
        $setupLock.Dispose()
    }
}
