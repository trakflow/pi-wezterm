#Requires -Version 5.1
# Called from install.ps1. Keep a verified, matching Windows and Linux toolset.
function Find-PiwRuntime([string]$Exe) {
    $paths = if ($Exe -eq 'pwsh.exe') {
        @("$env:ProgramFiles\PowerShell\7\pwsh.exe", "$env:LOCALAPPDATA\Microsoft\WindowsApps\pwsh.exe")
    } else {
        @("$env:ProgramFiles\Git\cmd\git.exe", "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe")
    }
    $paths += @(Get-Command $Exe -CommandType Application -All -ErrorAction SilentlyContinue | ForEach-Object Source)
    foreach ($path in ($paths | Select-Object -Unique)) {
        if ($path -like '*\OpenAI.CodexPrimaryRuntime*\*' -or !(Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        if ($Exe -eq 'pwsh.exe') {
            $v = & $path -NoLogo -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()'
            if ($LASTEXITCODE -or $v -notmatch '^7\.\d+\.\d+$') { continue }
        }
        return $path
    }
}

function Install-PiwRuntime([string]$Exe, [string]$Package) {
    $result = Find-PiwRuntime $Exe
    if (!$result -and !$Offline) {
        & winget.exe install --id $Package --exact --source winget --silent --disable-interactivity --accept-source-agreements | Out-Host
        $result = Find-PiwRuntime $Exe
    }
    if (!$result) { throw "Install $Package with WinGet, then rerun setup." }
    return $result
}

function Get-PiwShellBundle([string]$Tool, [string]$Repo, [string]$Windows, [string]$Linux) {
    $uri = "https://api.github.com/repos/$Repo/releases/latest"
    $release = Invoke-RestMethod -Uri $uri -TimeoutSec 30
    if ($release.tag_name -notmatch '^v(\d+\.\d+\.\d+)$') { throw "Unexpected release tag for $Tool." }
    $version = $Matches[1]
    $folder = Join-Path $Tools "shell\$Tool-$version"
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    $hashes = @{}
    foreach ($template in $Windows,$Linux) {
        if ($TerminalOnly -and $template -eq $Linux) { continue }
        $name = $template.Replace('{version}', $version)
        $asset = @($release.assets | Where-Object name -CEQ $name)
        $url = "https://github.com/$Repo/releases/download/v$version/$name"
        if ($asset.Count -ne 1 -or $asset[0].browser_download_url -cne $url -or $asset[0].digest -notmatch '^sha256:([0-9a-f]{64})$') {
            throw "Missing verified release artifact for $name."
        }
        $hash = $Matches[1]
        $path = Join-Path $folder $name
        if (!(Test-Path -LiteralPath $path) -or (Get-PiwFileSha256 $path) -ne $hash) {
            $temp = "$path.$([guid]::NewGuid().ToString('N')).part"
            Write-Host "Verifying $name..."
            Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $temp -TimeoutSec 180
            if ((Get-PiwFileSha256 $temp) -ne $hash) { throw "SHA-256 mismatch for $name." }
            Move-Item -LiteralPath $temp -Destination $path -Force
        }
        $hashes[$template] = $hash
    }
    $zip = Join-Path $folder $Windows.Replace('{version}', $version)
    $bin = Join-Path $folder 'bin'
    $exe = Join-Path $bin "$Tool.exe"
    if (!(Test-Path -LiteralPath $exe)) { Expand-Archive -LiteralPath $zip -DestinationPath $bin -Force }
    $info = Get-PiwToolVersion $exe
    if ($info -notmatch [regex]::Escape($version)) { throw "Could not verify $Tool $version." }
    if ($TerminalOnly) { return [pscustomobject]@{ exe = $exe } }
    return [pscustomobject]@{
        exe = $exe
        archive = Join-Path $folder $Linux.Replace('{version}', $version)
        digest = $hashes[$Linux]
    }
}

function Install-PiwShell {
    $pwsh = Install-PiwRuntime 'pwsh.exe' 'Microsoft.PowerShell'
    $git = Install-PiwRuntime 'git.exe' 'Git.Git'
    $state = Join-Path $Root 'shell.json'
    $saved = $null
    if (Test-Path -LiteralPath $state) {
        $saved = Get-Content -Raw -Encoding UTF8 -LiteralPath $state | ConvertFrom-Json
        foreach ($name in 'starship','zoxide','fzf') {
            $asset = $saved.$name
            if (!$asset -or !(Test-Path -LiteralPath $asset.exe -PathType Leaf) -or
                (!$TerminalOnly -and (!$asset.archive -or !(Test-Path -LiteralPath $asset.archive -PathType Leaf) -or (Get-PiwFileSha256 $asset.archive) -ne $asset.digest))) {
                $saved = $null
                break
            }
        }
    }
    if ($Offline -and !$saved) { throw 'Shell tools are not cached. Rerun install.ps1 online once.' }
    if (!$Offline -and ($Upgrade -or !$saved)) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $starship = Get-PiwShellBundle starship starship/starship 'starship-x86_64-pc-windows-msvc.zip' 'starship-x86_64-unknown-linux-musl.tar.gz'
            $zoxide = Get-PiwShellBundle zoxide ajeetdsouza/zoxide 'zoxide-{version}-x86_64-pc-windows-msvc.zip' 'zoxide-{version}-x86_64-unknown-linux-musl.tar.gz'
            $fzf = Get-PiwShellBundle fzf junegunn/fzf 'fzf-{version}-windows_amd64.zip' 'fzf-{version}-linux_amd64.tar.gz'
            $saved = [pscustomobject]@{ starship=$starship; zoxide=$zoxide; fzf=$fzf }
        } catch {
            if (!$saved) { throw }
            Write-Warning "Retaining the previous shell tools. $($_.Exception.Message)"
        }
    }
    $saved | Add-Member -MemberType NoteProperty -Name pwsh -Value $pwsh -Force
    $saved | Add-Member -MemberType NoteProperty -Name git -Value $git -Force
    Write-PiwFile $state ($saved | ConvertTo-Json -Depth 4)
    Write-Output 'PowerShell 7, Git, Starship, zoxide and fzf ready.'
}
