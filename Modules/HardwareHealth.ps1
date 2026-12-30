# Phase 2 hardware health. Read-only. Uses Get-Cim and New-Section ideas from the inventory module. Keep ASCII.
function New-Check([string]$Name, [string]$Note, [scriptblock]$Collect) {
    try { $r = & $Collect; [ordered]@{ name = $Name; status = $r.status; note = $Note; items = @($r.items) } }
    catch { [ordered]@{ name = $Name; status = 'Unavailable'; note = "Could not read: $($_.Exception.Message)"; items = @() } }
}
function Get-Worst($States) {
    foreach ($s in 'Failed', 'Attention required', 'Inconclusive', 'Unavailable', 'Passed') { if (@($States) -contains $s) { return $s } }
    'Unavailable'
}
function Get-Events($Filter) {
    try { @(Get-WinEvent -FilterHashtable $Filter -MaxEvents 1000 -ErrorAction Stop) }
    catch { if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') { throw } }
}

function Get-HardwareHealth([bool]$IsAdmin) {
    $since = (Get-Date).AddDays(-90)
    $sections = @(
        New-Check 'Battery' 'Wear compares full-charge with design capacity. Above 20% is flagged by PCInsight rules. Swelling needs a physical check.' {
            $file = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N') + '.xml')
            try {
                $null = powercfg /batteryreport /xml /output $file
                $xml = [xml](Get-Content -Raw -LiteralPath $file -ErrorAction Stop)
                $items = @(); $states = @()
                foreach ($b in @($xml.BatteryReport.Batteries.Battery | Where-Object { $_ })) {
                    $design = [double]$b.DesignCapacity; $full = [double]$b.FullChargeCapacity
                    $wear = 'Unavailable'; $state = 'Inconclusive'
                    if ($design -gt 0 -and $full -gt 0) {
                        $wear = [Math]::Max(0, [Math]::Round(100 * (1 - $full / $design), 1))
                        $state = if ($wear -gt 20) { 'Attention required' } else { 'Passed' }
                    }
                    $cycles = if ([int]$b.CycleCount -gt 0) { [int]$b.CycleCount } else { 'Unavailable' }
                    $states += $state
                    $items += [ordered]@{ Result = $state; 'Design capacity (mWh)' = $design; 'Full charge (mWh)' = $full; 'Wear (%)' = $wear; 'Cycle count' = $cycles }
                }
                if (-not $items.Count) { return @{ status = 'Unavailable'; items = @([ordered]@{ Result = 'Windows reports no battery' }) } }
                @{ status = Get-Worst $states; items = $items }
            } finally { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file } }
        }
        New-Check 'Drive health' 'A Healthy flag alone proves little. Wear and error counters need administrator rights, and many drives report them poorly.' {
            $items = @(); $states = @()
            foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) {
                $c = $null
                if ($IsAdmin) { try { $c = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { $c = $null } }
                $errors = $c.ReadErrorsUncorrected -gt 0 -or $c.WriteErrorsUncorrected -gt 0
                $state = if ("$($d.HealthStatus)" -eq 'Unhealthy') { 'Failed' }
                    elseif ("$($d.HealthStatus)" -eq 'Warning' -or $errors -or $c.Wear -ge 80) { 'Attention required' }
                    elseif ("$($d.HealthStatus)" -eq 'Healthy' -and $null -ne $c.Wear -and $null -ne $c.ReadErrorsUncorrected -and $null -ne $c.WriteErrorsUncorrected) { 'Passed' } else { 'Inconclusive' }
                $states += $state
                $item = [ordered]@{ Result = $state; Model = $d.FriendlyName; 'Windows health flag' = "$($d.HealthStatus)" }
                $values = [ordered]@{ 'Wear used (%)' = $c.Wear; 'Temperature (C)' = $c.Temperature; 'Power-on hours' = $c.PowerOnHours
                    'Uncorrected read errors' = $c.ReadErrorsUncorrected; 'Uncorrected write errors' = $c.WriteErrorsUncorrected }
                foreach ($k in $values.Keys) { $item[$k] = if ($null -ne $values[$k]) { $values[$k] } else { 'Unavailable' } }
                $items += $item
            }
            @{ status = Get-Worst $states; items = $items }
        }
        New-Check 'Windows events, last 90 days' 'No events does not prove health. A recently reinstalled or cleared log hides history; check the oldest entry date.' {
            $queries = [ordered]@{
                'Disk errors' = @{ ProviderName = 'disk'; Id = 7, 11, 51 }
                'File system corruption' = @{ ProviderName = 'Microsoft-Windows-Ntfs'; Id = 55 }
                'Hardware errors (WHEA)' = @{ ProviderName = 'Microsoft-Windows-WHEA-Logger' }
                'Blue screens' = @{ ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 }
                'Unexpected shutdowns' = @{ ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 }
            }
            $item = [ordered]@{}; $states = @('Inconclusive')
            $oldest = Get-WinEvent -LogName System -MaxEvents 1 -Oldest -ErrorAction Stop
            $item['Oldest log entry'] = $oldest.TimeCreated.ToString('yyyy-MM-dd')
            foreach ($name in $queries.Keys) {
                try {
                    $f = $queries[$name].Clone(); $f.LogName = 'System'; $f.StartTime = $since
                    $count = @(Get-Events $f).Count
                    $item[$name] = $count
                    if ($count) { $states += 'Attention required' }
                } catch { $item[$name] = 'Unavailable' }
            }
            @{ status = Get-Worst $states; items = @($item) }
        }
        New-Check 'Windows Memory Diagnostic history' 'PCInsight reads past results only and does not run the test. Run mdsched.exe to test memory.' {
            $last = @(Get-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-MemoryDiagnostics-Results' }) | Select-Object -First 1
            if (-not $last) { return @{ status = 'Not tested'; items = @([ordered]@{ Result = 'No past result found' }) } }
            $state = if (1101, 1201 -contains $last.Id) { 'Passed' } elseif (1102, 1202 -contains $last.Id) { 'Failed' } else { 'Inconclusive' }
            @{ status = $state; items = @([ordered]@{ Result = $state; Date = $last.TimeCreated.ToString('yyyy-MM-dd'); 'Event ID' = $last.Id }) }
        }
    )
    [ordered]@{ schemaVersion = '1.0'; reportType = 'hardware-health'; createdUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'); administrator = $IsAdmin; sections = $sections }
}
