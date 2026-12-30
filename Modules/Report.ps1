# Phases 8-9: security, bottlenecks, upgrades, consistency and the HTML report. Keep ASCII and 5.1 compatible.
function New-Part($Name, $Note, $Items, $Status = 'Passed') { [ordered]@{ name = $Name; status = $Status; note = $Note; items = @($Items) } }
function Get-Part($Data, $Name) { if ($Data) { @($Data.sections | Where-Object { $_.name -eq $Name } | ForEach-Object { $_.items }) } }

function Get-SecurityPart([bool]$IsAdmin) {
    $item = [ordered]@{ 'Defender real-time protection' = 'Unavailable'; 'Firewall profiles on' = 'Unavailable'; 'BitLocker on system drive' = 'Unavailable (needs administrator)' }
    try { $item['Defender real-time protection'] = "$((Get-MpComputerStatus -ErrorAction Stop).RealTimeProtectionEnabled)" } catch { $item['Defender real-time protection'] = 'Unavailable' }
    try { $fw = @(Get-NetFirewallProfile -ErrorAction Stop); $item['Firewall profiles on'] = "$(@($fw | Where-Object { "$($_.Enabled)" -eq 'True' }).Count) of $($fw.Count)" } catch { $item['Firewall profiles on'] = 'Unavailable' }
    if ($IsAdmin) { try { $item['BitLocker on system drive'] = "$((Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop).ProtectionStatus)" } catch { $item['BitLocker on system drive'] = 'Unavailable' } }
    New-Part 'Security' 'Third-party antivirus and Windows Update status are not checked.' $item
}

function Get-Insights($Inv, $Health, $Load) {
    $f = Get-Facts $Inv
    $limits = @(); $upgrades = @()
    function Add-Row($What, $Why, $Basis) { [ordered]@{ Finding = $What; Evidence = $Why; Basis = $Basis } }
    if ($null -ne $f.ram -and $f.ram -lt 16) { $limits += Add-Row 'Memory limits multitasking, editing and local AI' "$($f.ram) GB installed" 'Estimated from specifications' }
    if ($f.gpuKnown -and -not $f.dedicated) { $limits += Add-Row 'Graphics limits gaming, CAD and heavy editing' 'No dedicated graphics detected' 'Inferred from the adapter name' }
    $c = @(Get-Part $Inv 'Volumes' | Where-Object { $_.Drive -eq 'C:' })[0]
    if ($c) { $size = ConvertTo-Number $c.'Size (GB)'; $free = ConvertTo-Number $c.'Free (GB)'
        if ($size -and $free / $size -lt 0.15) { $limits += Add-Row 'System drive is nearly full' "$free GB free of $size GB" 'Measured' } }
    $bat = @(Get-Part $Health 'Battery')[0]; $wear = ConvertTo-Number $bat.'Wear (%)'
    if ($wear -gt 20) { $limits += Add-Row 'Worn battery shortens unplugged use' "$wear% wear" 'Reported by the battery'
        $upgrades += Add-Row 'Consider a battery replacement' "$wear% wear" 'Confirmed wear; part availability unknown' }
    $ratio = if ($Load) { ConvertTo-Number $Load.'Sustained vs initial (%)' }
    if ($null -ne $ratio -and $ratio -lt 85) { $limits += Add-Row 'Processor speed drops under sustained load' "$ratio% of initial speed" 'Measured; cause (heat or power limit) not confirmed' }
    $mem = @(Get-Part $Inv 'Memory')[0]; $slots = ConvertTo-Number $mem.'Slots reported'; $used = ConvertTo-Number $mem.Modules
    if ($slots -gt $used) { $upgrades += Add-Row 'Add a second memory module' "$used of $slots slots used; maximum capacity unknown" 'Inferred from firmware; check the slot and manual' }
    elseif ($f.ram -lt 16) { $upgrades += Add-Row 'Memory upgrade path unknown' 'No free slot reported' 'Unknown; check the manual for soldered memory' }
    $upgrades += Add-Row 'Extra storage slot' 'Windows cannot report empty M.2 or SATA bays reliably' 'Unknown'

    $odd = @()
    foreach ($s in $Inv.sections) { foreach ($i in $s.items) { foreach ($k in @($i.Keys)) {
        if ("$($i[$k])" -match '^(Unavailable|Unknown|To be filled|Default string)') { $odd += [ordered]@{ Area = $s.name; Field = $k; Value = "$($i[$k])" } } } } }
    if (-not $limits.Count) { $limits = @([ordered]@{ Finding = 'No bottleneck found by these rules' }) }
    @( New-Part 'Likely bottlenecks' 'Rules of thumb. Only rows marked Measured or Reported come from readings.' $limits
       New-Part 'Upgrade advice' 'Confirm compatibility with the manufacturer before buying parts.' $upgrades
       New-Part 'Missing or generic hardware details' 'Missing information is common and does not show that a part is fake or replaced.' $odd 'Inconclusive' )
}

function ConvertTo-ReportHtml($Parts, [string]$When) {
    $e = { param($t) [Net.WebUtility]::HtmlEncode("$t") }
    $h = New-Object Text.StringBuilder
    $null = $h.Append('<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>PCInsight report</title><style>body{font:15px/1.5 Segoe UI,sans-serif;max-width:52rem;margin:auto;padding:1rem;color:#14252f;background:#fff}h2{border-bottom:2px solid #0b6172}table{width:100%;border-collapse:collapse;margin:.5rem 0 1rem;break-inside:avoid}th,td{border:1px solid #b9c8d1;padding:.3rem .5rem;text-align:left}th{width:38%}</style></head><body>')
    $null = $h.Append("<h1>PCInsight report</h1><p>Created $(& $e $When). Unavailable does not mean failed, and Not tested does not mean passed. No error found does not prove the hardware is healthy.</p>")
    foreach ($p in $Parts) {
        $null = $h.Append("<h2>$(& $e $p.name): $(& $e $p.status)</h2><p>$(& $e $p.note)</p>")
        foreach ($i in $p.items) {
            $null = $h.Append('<table>')
            foreach ($k in @($i.Keys)) { $null = $h.Append("<tr><th>$(& $e $k)</th><td>$(& $e $i[$k])</td></tr>") }
            $null = $h.Append('</table>')
        }
    }
    $null = $h.Append('</body></html>'); $h.ToString()
}

function New-FullReport($Session, [bool]$IsAdmin, [string]$Root, [string]$Folder) {
    if (-not $Session.inventory) { $Session.inventory = Get-HardwareInventory $IsAdmin }
    if (-not $Session.health) { $Session.health = Get-HardwareHealth $IsAdmin }
    $assess = Get-Assessment $Session.inventory $Root
    $insights = @(Get-Insights $Session.inventory $Session.health $Session.load)
    $parts = @($Session.inventory.sections) + @($Session.health.sections) + @(Get-SecurityPart $IsAdmin)
    if ($Session.physical) { $parts += New-Part 'Physical inspection' 'Confirmed by the user, not measured.' $Session.physical } else { $parts += New-Part 'Physical inspection' 'Not run in this session.' @() 'Not tested' }
    if ($Session.quick) { $parts += New-Part 'Quick performance test' $Session.quick.limitations (@($Session.quick.summary) + @($Session.quick.processes)) } else { $parts += New-Part 'Quick performance test' 'Not run in this session.' @() 'Not tested' }
    if ($Session.load) { $parts += New-Part 'Load test' 'Throughput comparison only. CPU core temperature is not measured.' $Session.load } else { $parts += New-Part 'Load test' 'Not run in this session.' @() 'Not tested' }
    $parts += @($assess.sections) + $insights
    $when = Get-Date -Format 'yyyy-MM-dd HH:mm'
    $saved = $null
    if ($Folder) {
        $base = Join-Path $Folder ('report-{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), [Guid]::NewGuid().ToString('N').Substring(0, 6))
        [IO.File]::WriteAllText("$base.html", (ConvertTo-ReportHtml $parts $when))
        [IO.File]::WriteAllText("$base.json", (ConvertTo-Json ([ordered]@{ schemaVersion = '1.0'; reportType = 'full'; created = $when; sections = $parts }) -Depth 7))
        $saved = "$base.html"
    }
    @{ savedTo = $saved; insights = $insights }
}
