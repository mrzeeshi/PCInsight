# PCInsight - Phases 0-10. Windows PowerShell 5.1 baseline. Keep this file ASCII.
param([switch]$NoBrowser)
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$script:LogFile = $null

function Write-Log([string]$Level, [string]$Message) {
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 's'), $Level, $Message
    Write-Host $line
    if ($script:LogFile) { try { Add-Content -LiteralPath $script:LogFile -Value $line } catch { $script:LogFile = $null; Write-Host 'Log file is no longer writable.' } }
}

function Test-WritableFolder([string]$Path) {
    try {
        [void][IO.Directory]::CreateDirectory($Path)
        $probe = Join-Path $Path ([Guid]::NewGuid().ToString('N') + '.tmp')
        [IO.File]::WriteAllText($probe, 'ok'); [IO.File]::Delete($probe)
        return $true
    } catch { return $false }
}

function Get-ReportFolder {
    $usb = Join-Path $Root 'Reports'
    if (Test-WritableFolder $usb) { return $usb }
    $docs = [Environment]::GetFolderPath('MyDocuments')
    if (-not $docs) { $docs = [IO.Path]::GetTempPath() }
    $alt = Join-Path $docs 'PCInsight-Reports'
    Write-Log 'WARN' "Cannot write to $usb (drive removed or write-protected)."
    if ((Read-Host "Save reports to $alt instead? (Y/N)") -eq 'Y' -and (Test-WritableFolder $alt)) { return $alt }
    return $null
}

function Send-Response($Stream, [int]$Code, [string]$Type, [byte[]]$Body) {
    $reason = @{200='OK';400='Bad Request';403='Forbidden';404='Not Found';500='Server Error'}[$Code]
    $head = "HTTP/1.1 $Code $reason`r`nContent-Type: $Type`r`nContent-Length: $($Body.Length)`r`n" +
        "Cache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nReferrer-Policy: no-referrer`r`n" +
        "Content-Security-Policy: default-src 'self'; media-src 'self' blob:; frame-ancestors 'none'`r`nConnection: close`r`n`r`n"
    $bytes = [Text.Encoding]::ASCII.GetBytes($head)
    $Stream.Write($bytes, 0, $bytes.Length); $Stream.Write($Body, 0, $Body.Length); $Stream.Flush()
}

function Send-Json($Stream, [int]$Code, $Object) {
    Send-Response $Stream $Code 'application/json; charset=utf-8' ([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $Object -Depth 6)))
}

# Reads request line and headers only; Phase 0 endpoints take no body.
function Read-Request($Stream) {
    $buffer = New-Object byte[] 8192
    $used = 0
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($used -lt $buffer.Length -and $clock.ElapsedMilliseconds -lt 3000) {
        $n = $Stream.Read($buffer, $used, $buffer.Length - $used)
        if ($n -le 0) { break }
        $used += $n
        $text = [Text.Encoding]::ASCII.GetString($buffer, 0, $used)
        if ($text.Contains("`r`n`r`n")) {
            $lines = $text -split "`r`n"
            $first = $lines[0] -split ' '
            if ($first.Count -ne 3) { return $null }
            $headers = @{}
            foreach ($l in $lines[1..($lines.Count - 1)]) {
                $i = $l.IndexOf(':')
                if ($i -gt 0) { $headers[$l.Substring(0, $i).ToLower()] = $l.Substring($i + 1).Trim() }
            }
            return @{ Method = $first[0]; Path = ($first[1] -split '\?')[0]; Headers = $headers }
        }
    }
    return $null
}

function New-SelfTestReport([string]$Folder) {
    $report = [ordered]@{
        schemaVersion = '1.0'
        reportType    = 'phase0-selftest'
        createdUtc    = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        powershell    = $PSVersionTable.PSVersion.ToString()
        status        = 'Passed'
        evidence      = 'The local server received the request and wrote this file.'
        limitations   = 'No hardware was inspected. Phase 0 tests the foundation only.'
    }
    $schema = Get-Content -Raw -LiteralPath (Join-Path $Root 'Data/schemas/report.schema.json') | ConvertFrom-Json
    foreach ($key in $schema.required) { if (-not $report[$key]) { throw "Report is missing '$key'." } }
    $name = 'selftest-{0}-{1}.json' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), [Guid]::NewGuid().ToString('N').Substring(0, 6)
    [IO.File]::WriteAllText((Join-Path $Folder $name), (ConvertTo-Json $report))
    return $name
}

function Save-Report([string]$Folder, [string]$Kind, $Data) {
    if (-not $Folder) { return $null }
    try {
        $path = Join-Path $Folder ('{0}-{1}-{2}.json' -f $Kind, (Get-Date -Format 'yyyyMMdd-HHmmss'), [Guid]::NewGuid().ToString('N').Substring(0, 6))
        [IO.File]::WriteAllText($path, (ConvertTo-Json $Data -Depth 6)); return $path
    } catch { Write-Log 'ERROR' "Report not saved: $($_.Exception.Message)"; return $null }
}
# Order must match the list in Interface/tests.js.
$physicalItems = 'Display,Keyboard,Touchpad,Webcam,Microphone,Speakers,USB ports,HDMI,Ethernet port,Audio jack,Charging connector,Hinges,Screws,Screen frame,Keyboard wear,Cracks,Battery swelling' -split ','
$physicalStates = 'Not tested', 'Passed', 'Failed', 'Attention required', 'Unavailable'
$samples = @()
$session = @{}

$listener = $null
try {
    . (Join-Path $Root 'Modules/HardwareInventory.ps1')
    . (Join-Path $Root 'Modules/HardwareHealth.ps1')
    . (Join-Path $Root 'Modules/Performance.ps1')
    . (Join-Path $Root 'Modules/Assessment.ps1')
    . (Join-Path $Root 'Modules/Report.ps1')
    $logDir = Join-Path $Root 'Logs'
    if (Test-WritableFolder $logDir) { $script:LogFile = Join-Path $logDir ('pcinsight-{0}.log' -f (Get-Date -Format 'yyyyMMdd')) }
    $config = Get-Content -Raw -LiteralPath (Join-Path $Root 'Data/configuration.json') | ConvertFrom-Json
    $reports = Get-ReportFolder
    $supported = ([Environment]::OSVersion.Platform -eq 'Win32NT') -and ([Environment]::OSVersion.Version.Build -ge 22000)
    if (-not $supported) { Write-Log 'WARN' 'This is not Windows 11. Results may be incomplete.' }

    $isAdmin = $false
    if ([Environment]::OSVersion.Platform -eq 'Win32NT') {
        $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        $isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    Write-Log 'INFO' "Running as administrator: $isAdmin"

    # Fixed list of servable files, so a request can never reach other paths.
    $files = @{
        '/'           = @('index.html', 'text/html; charset=utf-8')
        '/styles.css' = @('styles.css', 'text/css; charset=utf-8')
        '/app.js'     = @('app.js', 'application/javascript; charset=utf-8')
        '/tests.js'   = @('tests.js', 'application/javascript; charset=utf-8')
    }

    foreach ($port in $config.portFirst..$config.portLast) {
        try {
            $candidate = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $port)
            $candidate.ExclusiveAddressUse = $true
            $candidate.Start(); $listener = $candidate; break
        } catch { Write-Log 'INFO' "Port $port is busy." }
    }
    if (-not $listener) { throw "No free port from $($config.portFirst) to $($config.portLast)." }

    $token = [Guid]::NewGuid().ToString('N')
    $hostName = "127.0.0.1:$port"
    $url = "http://$hostName/#$token"
    Write-Log 'INFO' "Server listening on $hostName (this computer only)."
    Write-Host "`nIf no browser opens, copy this address into one:`n$url`n"
    if (-not $NoBrowser) { try { Start-Process $url } catch { Write-Log 'WARN' 'Could not open a browser. Use the address above.' } }

    $idle = [Diagnostics.Stopwatch]::StartNew()
    $running = $true
    while ($running) {
        if (-not $listener.Pending()) {
            if ($idle.Elapsed.TotalMinutes -ge $config.idleShutdownMinutes) { Write-Log 'INFO' 'Idle time limit reached.'; break }
            Start-Sleep -Milliseconds 100; continue
        }
        $client = $listener.AcceptTcpClient()
        try {
            $client.ReceiveTimeout = 1000; $client.SendTimeout = 3000
            $stream = $client.GetStream()
            $req = Read-Request $stream
            if (-not $req) { continue }
            # Host check blocks DNS rebinding; token and Origin checks block other pages and programs without the link.
            if ($req.Headers['host'] -ne $hostName) { Send-Json $stream 403 @{ error = 'Forbidden host' }; continue }
            if ($req.Path.StartsWith('/api/')) {
                $origin = $req.Headers['origin']
                if ($req.Headers['x-pcinsight-token'] -cne $token -or ($origin -and $origin -ne "http://$hostName")) {
                    Send-Json $stream 403 @{ error = 'Forbidden' }; continue
                }
                $idle.Restart()
                switch ("$($req.Method) $($req.Path)") {
                    'GET /api/status' { Send-Json $stream 200 @{ app = 'PCInsight'; phase = 10; windows11 = $supported; administrator = $isAdmin; powershell = $PSVersionTable.PSVersion.ToString(); reportFolder = $reports } }
                    'POST /api/selftest' {
                        if (-not $reports) { Send-Json $stream 500 @{ error = 'No writable report folder. Reconnect the drive or remove write protection, then restart.' }; break }
                        $name = New-SelfTestReport $reports
                        Write-Log 'INFO' "Wrote report $name"
                        Send-Json $stream 200 @{ file = $name; folder = $reports }
                    }
                    { $_ -in 'POST /api/inventory', 'POST /api/health', 'POST /api/assess' } {
                        $kind = $req.Path.Substring(5)
                        Write-Log 'INFO' 'Hardware scan started.'
                        $inventory = if ($kind -eq 'health') { Get-HardwareHealth $isAdmin } elseif ($kind -eq 'assess') { Get-Assessment (Get-HardwareInventory $isAdmin) $Root } else { Get-HardwareInventory $isAdmin }
                        $session[$kind] = $inventory
                        $saved = $null
                        if ($reports) {
                            try {
                                $name = '{2}-{0}-{1}.json' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), [Guid]::NewGuid().ToString('N').Substring(0, 6), $kind
                                [IO.File]::WriteAllText((Join-Path $reports $name), (ConvertTo-Json $inventory -Depth 6))
                                $saved = Join-Path $reports $name
                            } catch { Write-Log 'ERROR' "Report not saved: $($_.Exception.Message)" }
                        }
                        Send-Json $stream 200 @{ inventory = $inventory; savedTo = $saved }
                        $idle.Restart()
                    }
                    'POST /api/physical' {
                        $codes = "$($req.Headers['x-pcinsight-results'])"
                        if ($codes -notmatch "^[0-4]{$($physicalItems.Count)}$") { Send-Json $stream 400 @{ error = 'Invalid results' }; break }
                        $list = @(for ($i = 0; $i -lt $physicalItems.Count; $i++) { [ordered]@{ item = $physicalItems[$i]; status = $physicalStates[[int]"$($codes[$i])"] } })
                        $session.physical = $list
                        Send-Json $stream 200 @{ savedTo = (Save-Report $reports 'physical' ([ordered]@{ schemaVersion = '1.0'; reportType = 'physical-inspection'; evidence = 'Confirmed by the user, not measured.'; items = $list })) }
                    }
                    'POST /api/perf-quick' {
                        $summary = [ordered]@{}
                        foreach ($t in @(@('Memory copy (GB/s)', 'Measure-MemoryCopy'), @('Disk write, temp folder drive (MB/s)', 'Measure-DiskWrite'))) {
                            try { $summary[$t[0]] = & $t[1] } catch { $summary[$t[0]] = 'Unavailable' }
                        }
                        try { $procs = @(Get-TopProcesses) } catch { $procs = @() }
                        $result = [ordered]@{ schemaVersion = '1.0'; reportType = 'performance-quick'; summary = @($summary); processes = $procs
                            limitations = 'Disk read, GPU benchmark and per-process GPU and disk use are not tested.' }
                        $session.quick = $result
                        $null = Save-Report $reports 'performance' $result
                        Send-Json $stream 200 $result
                        $idle.Restart()
                    }
                    'POST /api/perf-start' { $samples = @(); Send-Json $stream 200 @{ started = $true } }
                    'POST /api/perf-step' {
                        if ($samples.Count -ge 15) { Send-Json $stream 400 @{ error = 'Test length limit reached' }; break }
                        $sample = Invoke-CpuStep
                        $samples += $sample
                        $hot = $sample['Thermal zone (C)'] -ne 'Unavailable' -and $sample['Thermal zone (C)'] -ge 90
                        $reason = if ($hot) { 'Stopped: thermal zone reached 90 C.' } else { 'Load test finished.' }
                        Send-Json $stream 200 @{ sample = $sample; done = ($hot -or $samples.Count -ge 15); reason = $reason }
                        $idle.Restart()
                    }
                    'POST /api/perf-finish' {
                        $summary = [ordered]@{ 'Steps completed' = $samples.Count; 'Sustained vs initial (%)' = 'Inconclusive' }
                        if ($samples.Count -ge 6) {
                            $first = ($samples[0..2] | ForEach-Object { $_['Throughput (MB/s)'] } | Measure-Object -Average).Average
                            $last = ($samples[-3..-1] | ForEach-Object { $_['Throughput (MB/s)'] } | Measure-Object -Average).Average
                            if ($first -gt 0) { $summary['Sustained vs initial (%)'] = [Math]::Round(100 * $last / $first) }
                        }
                        $null = Save-Report $reports 'loadtest' ([ordered]@{ schemaVersion = '1.0'; reportType = 'load-test'; summary = $summary; samples = @($samples)
                            limitations = 'Thermal zone is a firmware sensor, not CPU core temperature. A speed drop alone does not prove thermal throttling.' })
                        $session.load = $summary
                        Send-Json $stream 200 @{ result = $summary }
                    }
                    'POST /api/report' {
                        $r = New-FullReport $session $isAdmin $Root $reports
                        Send-Json $stream 200 $r
                        $idle.Restart()
                    }
                    'POST /api/shutdown' { Send-Json $stream 200 @{ stopped = $true }; $running = $false }
                    default { Send-Json $stream 404 @{ error = 'Unknown request' } }
                }
            } elseif ($req.Method -eq 'GET' -and $files.ContainsKey($req.Path)) {
                $f = $files[$req.Path]
                Send-Response $stream 200 $f[1] ([IO.File]::ReadAllBytes((Join-Path $Root "Interface/$($f[0])")))
            } else {
                Send-Json $stream 404 @{ error = 'Not found' }
            }
        } catch {
            Write-Log 'ERROR' $_.Exception.Message
            try { Send-Json $stream 500 @{ error = $_.Exception.Message } } catch { Write-Log 'WARN' 'Browser disconnected before the error could be sent.' }
        } finally { $client.Close() }
    }
} catch {
    Write-Log 'ERROR' $_.Exception.Message
    exit 1
} finally {
    if ($listener) { $listener.Stop(); Write-Log 'INFO' 'Server stopped.' }
}
