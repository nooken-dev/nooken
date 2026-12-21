# Readers for completed runs. Called only after the game process has exited.
function Read-BayUnrealResult(
    [string]$Log, [string]$Capture, [int]$Width, [int]$Height, [bool]$Measure, [bool]$Stress
) {
    $size = '{0}x{1}' -f $Width,$Height
    $adapter = Select-String -LiteralPath $Log -Pattern 'Chosen D3D11 Adapter:' -Context 0,1 | Select-Object -First 1
    if ($adapter -and $adapter.Context.PostContext[0] -match 'Description\s*:\s*(.+)$') {
        $gpu = $Matches[1].Trim()
    } else {
        $selection = Select-String -LiteralPath $Log -Pattern 'Chosen D3D12 Adapter Id = (\d+)' | Select-Object -First 1
        if (!$selection) { throw "Missing GPU selection in $Log" }
        $index = $selection.Matches[0].Groups[1].Value
        $device = Select-String -LiteralPath $Log -Pattern ("Found D3D12 adapter {0}: (.+?) \(VendorId:" -f $index) | Select-Object -First 1
        if (!$device) { throw "Cannot identify D3D12 device $index in $Log" }
        $gpu = $device.Matches[0].Groups[1].Value.Trim()
    }
    $result = [ordered]@{ GPU = $gpu; Size = $size; Stress = $Stress }
    if ($Measure) {
        $expectedView = if ($Stress) {
            'BAY VIEW quality=3 msaa=8 screen_pct=100 weather=Rain light=Sunset'
        } else {
            'BAY VIEW quality=2 msaa=4 screen_pct=100 weather=Clear light=Day'
        }
        if (!(Select-String -LiteralPath $Log -SimpleMatch $expectedView -Quiet)) {
            throw "Unreal graphics settings did not match the requested walk in $Log"
        }
        $report = Select-String -LiteralPath $Log -Pattern "BAY BENCH $size " | Select-Object -Last 1
        if (!$report) { throw "Missing benchmark for $size in $Log" }
        $values = @{}
        foreach ($token in $report.Line.Split(' ')) {
            if ($token -match '^(\w+)=([0-9]+(?:\.[0-9]+)?)$') {
                $values[$Matches[1]] = [double]::Parse($Matches[2], [cultureinfo]::InvariantCulture)
            }
        }
        if ($values.stress -ne [int]$Stress -or $values.walked_m -lt 8 -or $values.draws -le 0) {
            throw "Incomplete or mismatched walk in $Log"
        }
        $result.Frames = $values.draws
        foreach ($key in 'fps','median_ms','p95_ms','p99_ms','max_ms','walked_m') {
            if ($values[$key] -le 0) { throw "Missing or invalid $key in $Log" }
            $result[$key] = $values[$key]
        }
    } elseif (!(Select-String -LiteralPath $Log -Pattern 'BAY VERIFY passed' -Quiet)) {
        throw "Missing verification result in $Log"
    } else {
        $result.Verified = $true
    }

    Add-Type -AssemblyName System.Drawing
    $image = [Drawing.Image]::FromFile($Capture)
    try {
        if ($image.RawFormat.Guid -ne [Drawing.Imaging.ImageFormat]::Png.Guid -or $image.Width -ne $Width -or $image.Height -ne $Height) {
            throw "Expected a $size PNG at $Capture"
        }
    } finally {
        $image.Dispose()
    }
    $result.Capture = $Capture
    $result.Log = $Log
    [pscustomobject]$result
}

function Read-BayGodotResult([string]$Log, [bool]$Stress) {
    $report = Select-String -LiteralPath $Log -Pattern '^DIAGNOSTIC ' | Select-Object -Last 1
    if (!$report -or (Select-String -LiteralPath $Log -Pattern '^(?:(?:SCRIPT |USER |SHADER )?ERROR:|FAIL(?:ED)?\b)' -Quiet)) {
        throw "Godot diagnostic failed. See $Log"
    }
    $data = $report.Line.Substring('DIAGNOSTIC '.Length) | ConvertFrom-Json
    $b = $data.benchmark
    $quality = if ($Stress) { 3 } else { 2 }
    if ($data.checks -lt 44 -or $data.problems -isnot [array] -or $data.problems.Count -or !$b.gpu -or
        $b.quality -ne $quality -or $b.stress -ne $Stress -or $b.frames -le 0 -or $b.walked_m -lt 8 -or
        $b.size -notmatch '^\((\d+),\s*(\d+)\)$') {
        throw "Incomplete or mismatched Godot run in $Log"
    }
    $result = [ordered]@{
        GPU = $b.gpu; Size = '{0}x{1}' -f $Matches[1],$Matches[2]; Stress = $Stress
        Width = [int]$Matches[1]; Height = [int]$Matches[2]; Frames = $b.frames
    }
    foreach ($key in 'fps','median_ms','p95_ms','p99_ms','max_ms','walked_m') {
        if ($b.$key -le 0) { throw "Missing or invalid $key in $Log" }
        $result[$key] = $b.$key
    }
    $result.Log = $Log
    [pscustomobject]$result
}
