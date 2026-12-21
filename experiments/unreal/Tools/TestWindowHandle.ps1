# Keep the real packaged viewport. BayVerify and RenderOffscreen skip the
# interactive window setup that this test exercises.
[CmdletBinding()]
param([string]$PackagedGame)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (!$PackagedGame) {
    $stamp = Get-Content -LiteralPath "$root\Saved\VerifiedWindows.txt" -TotalCount 1
    if ($stamp -notmatch '^\d{8}-\d{6}-\d{3}-\d+$') { throw 'Invalid verified package marker.' }
    $PackagedGame = "$root\Saved\Runs\$stamp\Package\Windows\PuffinBay.exe"
}
$exe = (Resolve-Path -LiteralPath $PackagedGame).ProviderPath
if ($exe -notlike '*\PuffinBay\Binaries\Win64\PuffinBay.exe') {
    $exe = Join-Path (Split-Path -Parent $exe) 'PuffinBay\Binaries\Win64\PuffinBay.exe'
}
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Expected a Development package.' }
$work = Join-Path $root "Saved\QA\Window-$([guid]::NewGuid().ToString('N'))"
[void][IO.Directory]::CreateDirectory("$work\AppData")
[IO.File]::WriteAllText("$work\windows.json", '[]')
$log = "$work\stdout.log"
$original = $env:APPDATA
$previousFixture = $env:PUFFIN_DESKTOP_QA
try {
    $env:APPDATA = "$work\AppData"
    # An empty fixture list prevents even unexpected launcher code from
    # enumerating personal windows. The Rust bind guard still runs.
    $env:PUFFIN_DESKTOP_QA = "$work\windows.json"
    $options = '-game -dx12 -sm5 -nosplash -nop4 -windowed -ResX=1050 -ResY=700 -unattended -NoCrashDialog -nosound -stdout -FullStdOutLogOutput -trace=none -seconds=8 -WindowsApps -BayTestWindowHandle -abslog="{0}\game.log"' -f $work
    $game = Start-Process -FilePath $exe -ArgumentList $options -WorkingDirectory (Split-Path -Parent $exe) -WindowStyle Hidden -PassThru -Wait -RedirectStandardOutput $log -RedirectStandardError "$work\stderr.log"
} finally {
    $env:APPDATA = $original
    $env:PUFFIN_DESKTOP_QA = $previousFixture
}
if ($game.ExitCode -ne 0 -or !(Select-String -LiteralPath $log -SimpleMatch 'Bay ready:' -Quiet) -or
    !(Select-String -LiteralPath $log -Pattern "Bay attached to game window in process $($game.Id)\b" -Quiet) -or
    !(Select-String -LiteralPath $log -SimpleMatch 'Bay HWND guard passed' -Quiet) -or
    (Select-String -LiteralPath $log -Pattern 'Error:|Fatal error:|Ensure condition failed:' -Quiet)) {
    throw "Packaged Windows game window check failed. Inspect $log"
}
Write-Host "The packaged game passed the native bind ownership check. See $log"
