$ErrorActionPreference = 'Stop'
$distribution = $env:NOOKEN_WSL_DISTRIBUTION
if (-not $distribution) { $distribution = 'Nooken' }
$project = $env:NOOKEN_WSL_PROJECT
if (-not $project) { $project = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").Path }

# Pass arguments as values. WSL can treat explicit quotes around a
# space-free distribution name as part of the name.
$env:WSL_UTF8 = '1'
& "$env:SystemRoot/System32/wsl.exe" --distribution $distribution --cd $project --exec /bin/bash scripts/launch/linux.sh --white-sandbox @args
$status = $LASTEXITCODE
if ($status -ne 0) {
    Write-Host 'The sandbox could not start in WSL. See https://nooken.dev/guides/wsl/ for setup.'
}
exit $status
