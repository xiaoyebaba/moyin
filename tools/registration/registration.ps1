param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet('configure', 'configure-download', 'serve', 'invite')]
    [string]$Action,

    [Parameter(Position = 1)]
    [ValidateRange(1, 30)]
    [int]$Days = 7
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$data = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'MoyinRegistration'
$runtimeFile = Join-Path $data 'node-path.txt'
$nodeCommand = Get-Command node.exe -ErrorAction SilentlyContinue
if ($nodeCommand) {
    $runtime = $nodeCommand.Source
} elseif (Test-Path -LiteralPath $runtimeFile -PathType Leaf) {
    $runtime = (Get-Content -LiteralPath $runtimeFile -Raw).Trim()
} else {
    throw 'Install Node.js 24 or set the local node-path.txt to the path of its executable.'
}
if (!(Test-Path -LiteralPath $runtime -PathType Leaf)) { throw 'The configured Node.js executable was not found.' }
$server = Join-Path $PSScriptRoot 'server.mjs'
New-Item -Path $data -ItemType Directory -Force | Out-Null
$env:REGISTRATION_DATABASE = Join-Path $data 'invites.sqlite'
$env:REGISTRATION_MUSIC_DL_DATABASE = Join-Path (Split-Path $PSScriptRoot) 'music-dl-data\settings.db'
$credentialFile = Join-Path $data 'admin.clixml'
$navidromeCredentialFile = Join-Path $data 'navidrome-admin.clixml'
$musicDlCredentialFile = Join-Path $data 'music-dl-admin.clixml'
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

if ($Action -eq 'invite') {
    & $runtime $server invite $Days
    exit $LASTEXITCODE
}

$docker = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'
if ($Action -eq 'configure-download') {
    Add-Type -AssemblyName System.Net.Http
    $musicDlCredential = if (Test-Path -LiteralPath $musicDlCredentialFile -PathType Leaf) {
        Import-Clixml -LiteralPath $musicDlCredentialFile
    } else {
        $random = New-Object byte[] 48
        $generator = [Security.Cryptography.RandomNumberGenerator]::Create()
        $generator.GetBytes($random)
        $generator.Dispose()
        $password = [Convert]::ToBase64String($random).TrimEnd('=').Replace('+', '-').Replace('/', '_')
        [PSCredential]::new('moyin-download-admin', (ConvertTo-SecureString $password -AsPlainText -Force))
    }
    $service = Invoke-WebRequest -Uri 'http://127.0.0.1:8090/music/setup' -UseBasicParsing -TimeoutSec 10
    if ($service.StatusCode -ne 200) { throw 'go-music-dl is not running on localhost:8090.' }
    $handler = New-Object System.Net.Http.HttpClientHandler
    $handler.AllowAutoRedirect = $false
    $client = New-Object System.Net.Http.HttpClient($handler)
    try {
        $loginForm = New-Object 'System.Collections.Generic.Dictionary[string,string]'
        $loginForm.Add('username', $musicDlCredential.UserName)
        $loginForm.Add('password', $musicDlCredential.GetNetworkCredential().Password)
        $loginResponse = $client.PostAsync('http://127.0.0.1:8090/music/login', (New-Object System.Net.Http.FormUrlEncodedContent($loginForm))).GetAwaiter().GetResult()
        $loginStatus = [int]$loginResponse.StatusCode
        $loginLocation = if ($loginResponse.Headers.Location) { $loginResponse.Headers.Location.ToString() } else { '' }
        $loginResponse.Dispose()
        $needsSetup = $loginStatus -eq 302 -and $loginLocation -match '/music/setup/?$'
        if ($loginStatus -eq 302 -and !$needsSetup) {
            if (Test-Path -LiteralPath $musicDlCredentialFile -PathType Leaf) { Write-Host 'Existing go-music-dl administrator verified.' }
        } else {
            if ($loginStatus -ne 302 -or !$needsSetup -and (Test-Path -LiteralPath $musicDlCredentialFile -PathType Leaf)) { throw 'The saved go-music-dl admin credentials could not be verified.' }
            $tokenLine = & $docker logs --tail 300 music-dl 2>&1 | Where-Object { $_ -match 'Web setup token:' } | Select-Object -Last 1
            if (!$tokenLine -or $tokenLine -notmatch 'Web setup token:\s*(\S+)') { throw 'Could not read the private go-music-dl setup token from its local startup log.' }
            $setupToken = $Matches[1]
            $setupForm = New-Object 'System.Collections.Generic.Dictionary[string,string]'
            $setupForm.Add('setup_token', $setupToken)
            $setupForm.Add('username', $musicDlCredential.UserName)
            $setupForm.Add('password', $musicDlCredential.GetNetworkCredential().Password)
            $setupForm.Add('password_confirm', $musicDlCredential.GetNetworkCredential().Password)
            $setupForm.Add('next', '/music')
            $setupResponse = $client.PostAsync('http://127.0.0.1:8090/music/setup', (New-Object System.Net.Http.FormUrlEncodedContent($setupForm))).GetAwaiter().GetResult()
            $setupStatus = [int]$setupResponse.StatusCode
            $setupResponse.Dispose()
            if ($setupStatus -ne 302) { throw "go-music-dl admin initialization returned HTTP $setupStatus." }
        }
    } finally {
        $client.Dispose()
        $handler.Dispose()
    }
    $musicDlCredential | Export-Clixml -LiteralPath $musicDlCredentialFile
    Write-Host 'go-music-dl has a private administrator account for queued downloads.'
    exit 0
}

if ($Action -eq 'configure') {
    $username = Read-Host 'Navidrome administrator username'
    $secret = Read-Host 'Navidrome administrator password' -AsSecureString
    $credential = [PSCredential]::new($username, $secret)
    $credential | Export-Clixml -LiteralPath $navidromeCredentialFile
    $command = 'verify'
} else {
    if (!(Test-Path -LiteralPath $navidromeCredentialFile -PathType Leaf)) {
        if (!(Test-Path -LiteralPath $credentialFile -PathType Leaf)) { throw 'Run registration.ps1 configure from your Windows account first.' }
        Copy-Item -LiteralPath $credentialFile -Destination $navidromeCredentialFile
    }
    if (!(Test-Path -LiteralPath $musicDlCredentialFile -PathType Leaf)) { throw 'Run registration.ps1 configure-download first.' }
    $credential = Import-Clixml -LiteralPath $navidromeCredentialFile
    $musicDlCredential = Import-Clixml -LiteralPath $musicDlCredentialFile
    $command = 'serve'
}

$payload = @{
    username = $credential.UserName
    password = $credential.GetNetworkCredential().Password
}
if ($Action -eq 'serve') {
    $payload.musicDlUsername = $musicDlCredential.UserName
    $payload.musicDlPassword = $musicDlCredential.GetNetworkCredential().Password
}
$payload | ConvertTo-Json -Compress | & $runtime $server $command
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

if ($Action -eq 'configure') {
    $credential | Export-Clixml -LiteralPath $credentialFile
    Write-Host 'Administrator credentials saved with Windows DPAPI for the current Windows account.'
}
