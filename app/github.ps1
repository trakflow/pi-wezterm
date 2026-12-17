function Get-PiwGitHubCli {
    $exe = Get-Command gh.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($exe) { return $exe.Source }
    $path = Join-Path $env:ProgramFiles 'GitHub CLI\gh.exe'
    if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
}

function Connect-PiwGitHubAccount {
    $gh = Get-PiwGitHubCli
    if (!$gh) {
        & winget.exe install --id GitHub.cli --exact --source winget --accept-source-agreements
        $gh = Get-PiwGitHubCli
        if (!$gh) { throw 'Install GitHub CLI for Windows and retry piw github login.' }
    }
    & $gh auth login --hostname github.com --git-protocol https --web
    if ($LASTEXITCODE) { throw 'GitHub sign-in did not finish.' }
    Write-Host 'Run piw github connect NAME to enable GitHub in one sandbox.'
}

function Invoke-PiwGitHub([string]$Box,[string]$Action) {
    $linked = @(Invoke-LocalSandbox secret ls --sandbox $Box --service github -q).Count -gt 0
    if ($Action -eq 'status') {
        Write-Output "GitHub service binding for $Name = $linked"
        if (!$linked) { Write-Output 'Run piw github connect NAME. Global Docker credentials and read-only MCP are separate.' }
        return
    }
    if ($Action -eq 'disconnect') {
        if ($linked) { Invoke-LocalSandbox secret rm github --sandbox $Box }
        return
    }
    $gh = Get-PiwGitHubCli
    if (!$gh) { throw 'Run piw github login first.' }
    $login = & $gh api user --hostname github.com --jq .login
    if ($LASTEXITCODE -or $login -isnot [string] -or $login -cnotmatch '\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,99}\z') {
        throw 'Could not verify your Windows account. Run piw github login.'
    }
    if ($linked) { throw "This sandbox already has a GitHub binding. Run piw github disconnect $Name before changing it." }
    Write-Host "Every process in $Name will be able to use the GitHub permissions of $login."
    if ((Read-Host "Type $Name to connect this sandbox") -cne $Name) { return }
    if ((Get-PiwBox $Name) -cne $Box) { throw 'Project changed. Retry the connection.' }
    # Only Docker resolves the credential. Pin the account across host account switches.
    Invoke-LocalSandbox run --detach --name $Box | Out-Null
    Invoke-LocalSandbox secret set github --sandbox $Box --command "gh auth token --hostname github.com --user $login"
    try {
        $account = Invoke-LocalSandbox exec --no-progress --user root --env HOME=/root $Box gh api user --hostname github.com --jq .login
        if ($account -isnot [string] -or $account -ine $login) { throw 'Guest account mismatch.' }
        Invoke-LocalSandbox exec --no-progress --user root --env HOME=/root $Box gh auth setup-git --hostname github.com
    } catch {
        Invoke-LocalSandbox secret rm github --sandbox $Box --force
        throw 'Could not verify GitHub and configure Git in the sandbox. The new binding was removed. Check Docker networking and GitHub CLI.'
    }
    Write-Host "Connected $Name to $login. GitHub MCP is configured separately."
}
