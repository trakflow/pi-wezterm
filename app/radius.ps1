#Requires -Version 5.1
# The user-scoped Windows copy seeds individual Docker proxy bindings.
# No global Docker credential, plaintext file, host environment variable or guest key.
$PiwSharedKeyPath = Join-Path $Root 'radius.dpapi'
$PiwBraveKeyPath = Join-Path $Root 'brave.dpapi'

function Save-PiwBraveKey {
    Write-Host 'Pi WezTerm | Brave Search'
    Write-Host 'One search for WezTerm will check the key before Windows saves it for new projects.'
    $secure = Read-Host 'Brave Search API key (hidden, Enter cancels)' -AsSecureString
    try {
        if (!$secure -or !$secure.Length) { return }
        Add-Type -AssemblyName System.Net.Http
        $handler = [Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect = $false
        $client = [Net.Http.HttpClient]::new($handler)
        $client.Timeout = [TimeSpan]::FromSeconds(20)
        try {
            $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
            try {
                $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
                if ($token -cnotmatch '\A[\x21-\x7e]{8,512}\z') { throw 'Invalid key.' }
                $client.DefaultRequestHeaders.Add('X-Subscription-Token', $token)
            } finally { $token = $null; [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
            $response = $client.GetAsync('https://api.search.brave.com/res/v1/web/search?q=WezTerm&count=1').GetAwaiter().GetResult()
            try {
                $status = [int]$response.StatusCode
                if (!$response.IsSuccessStatusCode) { throw 'Search failed.' }
                $data = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
                if (!$data.web.results[0].url) { throw 'No result.' }
            } finally { $response.Dispose() }
        } catch {
            throw "Brave search check failed (HTTP $status). Check the key, network and available quota. The saved key is unchanged."
        } finally { $client.Dispose() }
        Write-PiwFile $PiwBraveKeyPath (Protect-PiwRadiusKey $secure)
        Write-Host 'Brave search succeeded. Windows saved the key for this user. New projects will reuse it.'
        Write-Host 'Run piw mcp NAME -Brave to link or refresh an existing project.'
    } finally { if ($secure) { $secure.Dispose() } }
}

# Call Windows DPAPI directly. Keep the hex-encoded UTF-16LE payload compatible
# with existing Windows PowerShell caches even when its Security module cannot load.
function Protect-PiwRadiusKey([Security.SecureString]$Secure) {
    Add-Type -AssemblyName System.Security
    $bytes = [byte[]]::new($Secure.Length * 2)
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try {
        [Runtime.InteropServices.Marshal]::Copy($ptr, $bytes, 0, $bytes.Length)
        $cipher = [Security.Cryptography.ProtectedData]::Protect(
            $bytes, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [BitConverter]::ToString($cipher).Replace('-', '').ToLowerInvariant()
    } finally {
        [Array]::Clear($bytes, 0, $bytes.Length)
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
    }
}

function Unprotect-PiwRadiusKey([string]$CipherText) {
    Add-Type -AssemblyName System.Security
    if ($CipherText.Length -gt 524288 -or $CipherText.Length % 2 -or $CipherText -notmatch '\A[0-9a-f]+\z') {
        throw 'Invalid protected key format.'
    }
    $cipher = [byte[]]::new($CipherText.Length / 2)
    for ($i = 0; $i -lt $cipher.Length; $i++) {
        $cipher[$i] = [Convert]::ToByte($CipherText.Substring(2 * $i, 2), 16)
    }
    $bytes = [Security.Cryptography.ProtectedData]::Unprotect(
        $cipher, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
    try {
        if ($bytes.Length -lt 16 -or $bytes.Length % 2) { throw 'Invalid protected key length.' }
        $secure = [Security.SecureString]::new()
        for ($i = 0; $i -lt $bytes.Length; $i += 2) {
            $secure.AppendChar([BitConverter]::ToChar($bytes, $i))
        }
        $secure.MakeReadOnly()
        return $secure
    } catch {
        if ($secure) { $secure.Dispose() }
        throw
    } finally {
        [Array]::Clear($bytes, 0, $bytes.Length)
    }
}

function Confirm-PiwRadiusKey([Security.SecureString]$Secure) {
    # Check newly entered keys before changing the cache or an existing binding.
    # Never follow a redirect, send a prompt or print the response body.
    Add-Type -AssemblyName System.Net.Http
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $client = [Net.Http.HttpClient]::new($handler)
    $client.Timeout = [TimeSpan]::FromSeconds(15)
    try {
        $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
        try {
            $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
            if ($token.Length -lt 8 -or $token -cmatch '[^\x21-\x7e]') { throw 'Invalid key format.' }
            $client.DefaultRequestHeaders.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $token)
        } finally { $token = $null; [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
        $response = $client.GetAsync('https://radius.pi.dev/v1/config').GetAwaiter().GetResult()
        try {
            if (!$response.IsSuccessStatusCode) { throw 'Access denied.' }
            $catalog = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
            if (!($catalog.decision | Where-Object { $_.id -ceq 'jev' -and $_.enabled -ne $false }) -or
                @($catalog.models | Where-Object {
                    $_.enabled -ne $false -and $_.type -eq 'chat' -and $_.api -ne 'pi-virtual' -and
                    $_.id -cmatch '\A[a-zA-Z0-9_./+:-]{1,160}\z' -and $_.input -ccontains 'text'
                } | Select-Object -ExpandProperty id -Unique).Count -lt 2) {
                throw 'Insufficient model access.'
            }
        } finally { $response.Dispose() }
    } catch {
        throw 'Radius verification failed. Check the key, network, Jev and chat model access. No keys were changed.'
    } finally { $client.Dispose() }
}

function Set-PiwProxyKey([string]$Box, [Security.SecureString]$Secure,
    [ValidateSet('radius','github','brave')][string]$Service = 'radius') {
    if ($Box -cnotmatch '\Apiw-[a-z][a-z0-9-]{0,35}-[0-9a-f]{12}\z') { throw 'Invalid Pi sandbox.' }
    $proc = New-Object Diagnostics.Process
    $proc.StartInfo.FileName = $Sbx
    $proc.StartInfo.UseShellExecute = $false
    $proc.StartInfo.RedirectStandardInput = $true
    $binding = switch ($Service) {
        'radius' { "--host radius.pi.dev --header Authorization --env RADIUS_API_KEY --placeholder piw-proxy-$Box" }
        'github' { "--host api.githubcopilot.com --header Authorization --env PIW_GITHUB_MCP_TOKEN --placeholder piw-github-$Box" }
        'brave'  { "--host api.search.brave.com --header X-Subscription-Token --env PIW_BRAVE_API_KEY --placeholder piw-brave-$Box" }
    }
    $proc.StartInfo.Arguments = "--cloud=false --no-input secret set-custom --sandbox $Box $binding --value-stdin"
    try {
        if (!$proc.Start()) { throw 'Could not start sbx secret.' }
        $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
        try { $proc.StandardInput.Write([Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr); $proc.StandardInput.Close() }
        $proc.WaitForExit()
        if ($proc.ExitCode -ne 0) { throw 'Docker Sandboxes could not save the key.' }
    } finally { $proc.Dispose() }
}

function Set-PiwRadiusKey {
    param(
        [Parameter(Mandatory)][ValidateSet('Setup','Rotate','Sync','Link','Private')][string]$Mode,
        [ValidatePattern('\A[a-z][a-z0-9-]{0,35}\z')][string]$Project
    )
    $lock = [Threading.Mutex]::new($false,'Local\PiWezTerm-RadiusKey')
    $held = $false
    $secure = $null
    try {
        try { $held = $lock.WaitOne(180000) } catch [Threading.AbandonedMutexException] { $held = $true }
        if (!$held) { throw 'Another project is configuring Radius. Retry when it finishes.' }

        $targets = @()
        if ($Mode -in 'Rotate','Sync') {
            foreach ($file in (Get-ChildItem -LiteralPath $Profiles -Filter 'piw-*.box' -File)) {
                $id = $file.BaseName.Substring(4)
                $marker = $file.FullName + '.key-set'
                if (!(Test-Path -LiteralPath $marker)) { continue }
                $binding = [IO.File]::ReadAllText($marker).Trim()
                if ($binding -ceq 'shared') {
                    $targets += $id
                }
            }
        } else {
            if (!$Project) { throw 'A project name is required.' }
            if ($Mode -eq 'Setup' -and (Test-Path -LiteralPath "$Profiles\piw-$Project.box.key-set")) { return }
            [void](Get-PiwBox $Project)
            $targets = @($Project)
        }

        $private = $Mode -eq 'Private'
        $prompt = $private -or $Mode -eq 'Rotate' -or ($Mode -eq 'Setup' -and ![IO.File]::Exists($PiwSharedKeyPath))
        if ($prompt) {
            Write-Host 'Use an inference-only key from https://radius.earendil.com/o/-/api-keys'
            if ($private) { Write-Host "This key will be used only by $Project." }
            else { Write-Host 'Windows will protect this key for your account and reuse it across linked Pi projects.' }
            $secure = Read-Host 'Radius key (hidden)' -AsSecureString
            if (!$secure -or $secure.Length -lt 8) { throw 'No valid key entered. No keys were changed.' }
            Confirm-PiwRadiusKey $secure
            if (!$private) {
                Write-PiwFile $PiwSharedKeyPath (Protect-PiwRadiusKey $secure)
            }
        } else {
            try {
                $secure = Unprotect-PiwRadiusKey ([IO.File]::ReadAllText($PiwSharedKeyPath))
            } catch {
                throw 'Cannot unlock the shared Radius key for this Windows user. Run piw key to save it again.'
            }
        }

        $failed = @()
        foreach ($id in $targets) {
            try {
                $box = Get-PiwBox $id
                Set-PiwProxyKey $box $secure
                $kind = if ($private) { 'private' } else { 'shared' }
                Write-PiwFile "$Profiles\piw-$id.box.key-set" $kind
                Write-Host "Radius configured for $id ($kind)."
            } catch {
                if ($Mode -notin 'Rotate','Sync') { throw }
                $failed += $id
            }
        }
        if ($failed.Count) {
            throw "Shared key saved. Could not update $($failed -join ', '). Run piw key -UseShared before revoking the old key."
        }
        if (!$targets.Count) { Write-Host 'Shared Radius key ready for new projects.' }
    } finally {
        if ($secure) { $secure.Dispose() }
        if ($held) { $lock.ReleaseMutex() }
        $lock.Dispose()
    }
}
