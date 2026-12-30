# Phase 4. Short, bounded tests. Uses Get-Cim from the inventory module. Keep ASCII and 5.1 compatible.
function Get-TopProcesses {
    $cores = [Environment]::ProcessorCount
    $before = @{}; foreach ($p in Get-Process) { if ($null -ne $p.CPU) { $before[$p.Id] = $p.CPU } }
    Start-Sleep -Seconds 2
    $all = @(Get-Process | Where-Object { $_.Id -ne 0 -and $_.Id -ne $PID } | ForEach-Object {
        $cpu = 0; if ($before.ContainsKey($_.Id)) { $cpu = [Math]::Round(($_.CPU - $before[$_.Id]) / (2 * $cores) * 100, 1) }
        New-Object psobject -Property @{ Name = $_.ProcessName; Cpu = $cpu; Mb = [Math]::Round($_.WorkingSet64 / 1MB) } })
    $top = @($all | Sort-Object Cpu -Descending | Select-Object -First 5) + @($all | Sort-Object Mb -Descending | Select-Object -First 5)
    $top | Sort-Object Name, Cpu, Mb -Unique | ForEach-Object { [ordered]@{ Process = $_.Name; 'CPU (%)' = $_.Cpu; 'RAM (MB)' = $_.Mb } }
}

function Measure-MemoryCopy {
    $a = New-Object byte[] (64MB); $b = New-Object byte[] (64MB)
    $clock = [Diagnostics.Stopwatch]::StartNew(); $n = 0
    while ($clock.ElapsedMilliseconds -lt 1000) { [Buffer]::BlockCopy($a, 0, $b, 0, $a.Length); $n++ }
    [Math]::Round($n * 64 / 1024 / $clock.Elapsed.TotalSeconds, 1)
}

function Measure-DiskWrite {
    $file = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N') + '.bin')
    $drive = New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($file))
    if ($drive.AvailableFreeSpace -lt 2GB) { return 'Not tested: under 2 GB free' }
    $block = New-Object byte[] (4MB); (New-Object Random).NextBytes($block)
    try {
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $s = New-Object IO.FileStream($file, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None, 4096, [IO.FileOptions]::WriteThrough)
        try { foreach ($i in 1..64) { $s.Write($block, 0, $block.Length) }; $s.Flush($true) } finally { $s.Dispose() }
        [Math]::Round(256 / $clock.Elapsed.TotalSeconds)
    } finally { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file } }
}

# Loads every logical processor for about 4 seconds and samples clock and temperature near the end.
function Invoke-CpuStep {
    $work = {
        $sha = [Security.Cryptography.SHA256]::Create(); $buf = New-Object byte[] (1MB); $n = 0
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while ($clock.ElapsedMilliseconds -lt 4000) { $null = $sha.ComputeHash($buf); $n++ }
        $n / $clock.Elapsed.TotalSeconds
    }
    $jobs = @(); $speed = 'Unavailable'; $temp = 'Unavailable'
    try {
        foreach ($i in 1..[Environment]::ProcessorCount) { $ps = [PowerShell]::Create(); $null = $ps.AddScript($work); $jobs += @{ ps = $ps; run = $ps.BeginInvoke() } }
        Start-Sleep -Milliseconds 2500
        try { $speed = (Get-Cim Win32_PerfFormattedData_Counters_ProcessorInformation "Name='_Total'").PercentProcessorPerformance } catch { $speed = 'Unavailable' }
        try { $z = @(Get-Cim MSAcpi_ThermalZoneTemperature -Namespace 'root/wmi') | Measure-Object CurrentTemperature -Maximum
            if ($z.Maximum) { $temp = [Math]::Round($z.Maximum / 10 - 273.15, 1) } } catch { $temp = 'Unavailable' }
        $total = 0; foreach ($j in $jobs) { foreach ($r in $j.ps.EndInvoke($j.run)) { $total += $r } }
    } finally { foreach ($j in $jobs) { $j.ps.Dispose() } }
    [ordered]@{ 'Throughput (MB/s)' = [Math]::Round($total); 'CPU performance (% of base)' = $speed; 'Thermal zone (C)' = $temp }
}
