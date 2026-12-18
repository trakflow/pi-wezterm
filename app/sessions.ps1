# Host metadata and the live tmux server have different lifetimes.
function Invoke-PiwSessionCommand([string]$Box) {
    $folder = "$Record.sessions"
    $numbers = @(1)
    if ([IO.Directory]::Exists($folder)) {
        $numbers += @(Get-ChildItem -LiteralPath $folder -File -Filter '*.dir' | ForEach-Object {
            if ($_.BaseName -cmatch '\A[1-9][0-9]{0,7}\z') { [int]$_.BaseName }
        } | Sort-Object)
    }
    if ($Command -ne 'sessions' -and $numbers -notcontains [int]$PiSession) { throw "Unknown Pi session $PiSession." }
    if ($Command -eq 'stop') {
        Write-Host "Stopping Pi $PiSession in $Name ends any work in progress and discards unsent input. Saved history stays in the sandbox."
        if ((Read-Host "Type STOP $PiSession to continue") -cne "STOP $PiSession") { return }
    }
    $lock = [Threading.Mutex]::new($false,"Local\PiWezTerm-$Box")
    $held = $false
    try {
        try { $held = $lock.WaitOne(30000) } catch [Threading.AbandonedMutexException] { $held = $true }
        if (!$held -or (Get-PiwBox $Name) -cne $Box) { throw 'Project busy or changed. Retry with piw sessions.' }
        $app = Initialize-PiwGuestFiles $Box 'sessions' | Select-Object -Last 1
        if ($Command -eq 'activity') {
            Invoke-LocalSandbox exec --no-progress --user root $Box python3 -B "$app/activity.py" $PiSession
            return
        }
        $live = @{}
        foreach ($line in @(Invoke-LocalSandbox exec --no-progress --user root $Box bash "$app/session.sh" sessions)) {
            if ($line -cmatch '\Api(?:-([1-9][0-9]{0,7}))? ([0-9]+)\z') {
                $n = if ($Matches[1]) { $Matches[1] } else { '1' }
                $live[$n] = [int]$Matches[2]
            }
        }
        if ($Command -eq 'sessions') {
            $tasks = Invoke-LocalSandbox exec --no-progress --user root $Box python3 "$app/worktrees.py" summary 1 | ConvertFrom-Json
            foreach ($n in $numbers) {
                $state = if ([IO.File]::Exists("$folder\$n.archived")) { 'archived' }
                    elseif ($live.ContainsKey([string]$n)) { 'running' } else { 'stopped' }
                $label = if ([IO.File]::Exists("$Record.$n.name")) { [IO.File]::ReadAllText("$Record.$n.name") }
                $dir = if ($n -eq 1) { '/work' } else { [IO.File]::ReadAllText("$folder\$n.dir") }
                $task = $tasks.([string]$n)
                $unfinished = if ($state -ne 'running') { [int]$task.unfinished }
                [pscustomobject]@{ Pi=$n; State=$state; Clients=[int]$live[[string]$n]; Folder=$dir; Title=$label; Mode=$task.mode
                    Branch=$task.branch; Changes=$task.changes; Claims=($task.claims -join ', '); Unfinished=$unfinished }
            }
            return
        }
        if ($Command -eq 'stop') {
            Invoke-LocalSandbox exec --no-progress --user root $Box bash "$app/session.sh" stop $PiSession
            Write-Host "Pi $PiSession stopped. Reopen it with Ctrl+Alt+P."
            return
        }
        if ($live.ContainsKey($PiSession)) { throw "Quit Pi $PiSession before changing this session." }
        switch ($Command) {
            'archive' {
                Invoke-LocalSandbox exec --no-progress --user root $Box python3 "$app/worktrees.py" archive $PiSession | Out-Null
                Write-PiwFile "$folder\$PiSession.archived" 'archived' }
            'unarchive' { [IO.File]::Delete("$folder\$PiSession.archived") }
            'relocate' {
                $info = Get-PiwWorkspace $Box $app $PiSession 'relocate' $Directory
                Write-PiwFile "$folder\$PiSession.dir" $info.dir
            }
        }
    } finally {
        if ($held) { $lock.ReleaseMutex() }
        $lock.Dispose()
    }
}
