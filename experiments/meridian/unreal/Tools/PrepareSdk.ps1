# Optional build-only helper for machines without a .NET Framework SDK.
# Only the include files and x64 import libraries are needed by SwarmInterface.
$ErrorActionPreference = 'Stop'
$saved = Join-Path (Split-Path -Parent $PSScriptRoot) 'Saved'
$work = Join-Path $saved 'NetFX'
$sdk = Join-Path $saved 'SDK\HostWin64\Win64\Windows Kits\NETFXSDK\4.6.2'
[void][IO.Directory]::CreateDirectory($work)
[void][IO.Directory]::CreateDirectory("$sdk\Include\um")
[void][IO.Directory]::CreateDirectory("$sdk\lib\um\x64")

# Microsoft.Net.4.6.2.SDK 4.6.1590.5 from the Visual Studio 2022 Build Tools catalog.
$hash = 'efa71d8fa8e5711d8fc6a7a1bfa761bb9cd97760dea0eb4b779bbadef8b49a6c'
$url = "https://download.visualstudio.microsoft.com/download/pr/3e04be02-cc29-4ce0-aea5-2ad7c040b6f9/$($hash.ToLowerInvariant())/sdk_tools462.cab"
$cab = Join-Path $work 'sdk_tools462.cab'
if (!(Test-Path -LiteralPath $cab)) {
    Write-Host 'Downloading Microsoft .NET Framework 4.6.2 SDK build files into Saved.'
    Invoke-WebRequest -Uri $url -UseBasicParsing -OutFile $cab
}
if ((Get-FileHash -LiteralPath $cab -Algorithm SHA256).Hash -ne $hash) {
    throw "Unexpected .NET SDK file checksum at $cab"
}
$signature = Get-AuthenticodeSignature -LiteralPath $cab
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN=Microsoft Corporation,') {
    throw "Could not verify Microsoft's .NET SDK signature at $cab"
}
foreach ($filter in 'SDK_netfx_headers_*', 'SDK_netfx_libs_amd64_*') {
    & "$env:SystemRoot\System32\expand.exe" $cab "-F:$filter" $work | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Unable to extract $filter from $cab" }
}
foreach ($item in Get-ChildItem -LiteralPath $work -File) {
    if ($item.Name -match '^SDK_netfx_headers_(.+)_F$') {
        Copy-Item -Force -LiteralPath $item.FullName -Destination "$sdk\Include\um\$($Matches[1])"
    } elseif ($item.Name -match '^SDK_netfx_libs_amd64_(.+)_F$') {
        Copy-Item -Force -LiteralPath $item.FullName -Destination "$sdk\lib\um\x64\$($Matches[1])"
    }
}
if (!(Test-Path -LiteralPath "$sdk\Include\um\mscoree.h") -or !(Test-Path -LiteralPath "$sdk\lib\um\x64\mscoree.lib")) {
    throw "Incomplete .NET Framework headers or import libraries in $sdk"
}
Write-Host "Private build SDK ready in $sdk"
