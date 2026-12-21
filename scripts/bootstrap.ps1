[CmdletBinding()]
param([switch]$WithTemplates)
$ErrorActionPreference = 'Stop'
$version = '4.8-stable'
$tools = Join-Path $env:LOCALAPPDATA 'GameOSTools'
$editor = Join-Path $tools "Godot_v$($version)_win64.exe"
New-Item -ItemType Directory -Path $tools -Force | Out-Null
function Get-GameOSReleaseAsset([string]$Suffix, [string]$SHA256) {
    $name = "Godot_v$($version)_$Suffix"
    $file = Join-Path $tools $name
    if ((Test-Path $file) -and (Get-FileHash $file -Algorithm SHA256).Hash -eq $SHA256) { return $file }
    $uri = "https://github.com/godotengine/godot/releases/download/$version/$name"
    & curl.exe --fail --silent --show-error --location --retry 3 --output "$file.part" $uri
    if ($LASTEXITCODE -ne 0) { throw "Download failed for $name" }
    if ((Get-FileHash "$file.part" -Algorithm SHA256).Hash -ne $SHA256) { throw "Failed to verify $name" }
    Move-Item -LiteralPath "$file.part" -Destination $file -Force
    return $file
}
if (!(Test-Path $editor)) {
    $zip = Get-GameOSReleaseAsset 'win64.exe.zip' 'a7e86c1dcbf8a1846f5f26c3d35a2bdd222459b5fc74c52f13f4422941e38001'
    Expand-Archive -Path $zip -DestinationPath $tools -Force
}
& "$tools\Godot_v4.8-stable_win64_console.exe" --version
if ($WithTemplates) {
    $tpz = Get-GameOSReleaseAsset 'export_templates.tpz' 'b8469c093e25fab3b78c8e3e12474cd962550116ba363eac7bb83adc9c730c78'
    $destination = Join-Path $env:APPDATA 'Godot\export_templates\4.8.stable'
    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($tpz)
    try {
        foreach ($entry in $zip.Entries) {
            if ($entry.Name -match '^(windows_.*x86_64.*|.*\.dll|version.txt)$') {
                $dst = Join-Path $destination $entry.Name
                if (!(Test-Path $dst)) {
                    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dst)
                }
            }
        }
    } finally { $zip.Dispose() }
    Get-ChildItem -Path $destination -Filter 'windows*' | Select-Object Name,Length
}

# Optional native media runtime. Kept outside the game along with the editor.
$name = 'mpv-dev-x86_64-20261210-git-afd386480c.7z'
$mpv = Join-Path $tools 'mpv-20261210'
$archive = Join-Path $tools $name
if (!(Test-Path (Join-Path $mpv 'libmpv-2.dll'))) {
    $url = "https://github.com/shinchiro/mpv-winbuild-cmake/releases/download/20261210/$name"
    & curl.exe --fail --silent --show-error --location --retry 3 --output "$archive.part" $url
    if ($LASTEXITCODE -ne 0) { throw "Download failed for $name" }
    if ((Get-FileHash -LiteralPath "$archive.part" -Algorithm SHA256).Hash -ne '9f7cb0c52e4e1297aa5ab2e33fe59273b81646a8d93b9361042d8d4c875d3af5') { throw "Failed to verify $name" }
    Move-Item -LiteralPath "$archive.part" -Destination $archive -Force
    New-Item -ItemType Directory -Path $mpv -Force | Out-Null
    & tar.exe -xf $archive -C $mpv
    if ($LASTEXITCODE -ne 0 -or !(Test-Path (Join-Path $mpv 'libmpv-2.dll'))) { throw 'Failed to unpack the media runtime.' }
}
Get-FileHash (Join-Path $mpv 'libmpv-2.dll') -Algorithm SHA256 | Format-List
