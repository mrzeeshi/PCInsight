# Phases 5-7. Rule-based estimates from the inventory. Keep ASCII and 5.1 compatible.
function ConvertTo-Number($v) { if ($null -ne $v) { return $v -as [double] }; return $null }
function Get-Facts($Inv) {
    $get = { param($n) @(($Inv.sections | Where-Object { $_.name -eq $n }).items) }
    $cpu = @(& $get 'Processor')[0]; $gpus = & $get 'Graphics'
    $ded = @($gpus | Where-Object { $_.Type -like 'Dedicated*' })
    $vram = $null
    if ($ded.Count) { $vram = ($ded | ForEach-Object { ConvertTo-Number $_.'Driver-reported memory (GB)' } | Measure-Object -Maximum).Maximum }
    $gen = $null; if ("$($cpu.Generation)" -match '^(\d+)') { $gen = [int]$Matches[1] }
    @{ ram = ConvertTo-Number @(& $get 'Memory')[0].'Installed (GB)'; cores = ConvertTo-Number $cpu.'Physical cores'; gen = $gen
       dedicated = [bool]$ded.Count; vram = $vram; gpuKnown = [bool](@($gpus).Count -and -not @($gpus | Where-Object { $_.Type -eq 'Unknown' }).Count)
       ssd = [bool]@((& $get 'Drives') | Where-Object { $_.Type -eq 'SSD' }).Count
       free = (& $get 'Volumes' | ForEach-Object { ConvertTo-Number $_.'Free (GB)' } | Measure-Object -Maximum).Maximum
       build = ConvertTo-Number @(& $get 'Windows')[0].Build }
}
function New-Result($Name, $Bad, $Warn, $Unknown) {
    $verdict = if ($Bad.Count) { 'Not recommended' } elseif ($Unknown) { 'Insufficient information' } elseif ($Warn.Count) { 'Suitable with limitations' } else { 'Suitable' }
    $why = (@($Bad) + @($Warn)) -join '; '
    if (-not $why) { $why = 'No limit found by these rules' }
    [ordered]@{ Item = $Name; Verdict = $verdict; Limits = $why; Confidence = 'Low: specifications only, not measured' }
}
function Test-Workload($W, $F) {
    $bad = @(); $warn = @()
    foreach ($k in 'ram', 'cores') {
        $label = if ($k -eq 'ram') { 'GB RAM' } else { 'physical cores' }
        if ($null -ne $F[$k]) {
            if ($F[$k] -lt $W.$k[0]) { $bad += "$($F[$k]) $label, below $($W.$k[0])" }
            elseif ($F[$k] -lt $W.$k[1]) { $warn += "$($F[$k]) $label, $($W.$k[1]) is more comfortable" }
        }
    }
    if ($W.gpu -eq 2 -and $F.gpuKnown -and -not $F.dedicated) { $bad += 'no dedicated graphics' }
    if ($W.gpu -eq 1 -and -not $F.dedicated) { $warn += 'no dedicated graphics detected' }
    if (-not $F.ssd) { $warn += 'no SSD detected' }
    New-Result $W.name $bad $warn ($null -eq $F.ram -or $null -eq $F.cores -or ($W.gpu -gt 0 -and -not $F.gpuKnown))
}
function Test-App($A, $F) {
    $bad = @(); $warn = @()
    if ($null -ne $F.ram) {
        if ($F.ram -lt $A.minRam) { $bad += "needs $($A.minRam) GB RAM, has $($F.ram)" }
        elseif ($A.recRam -and $F.ram -lt $A.recRam) { $warn += "$($A.recRam) GB RAM advised for HD work" }
        if ($A.ram4k -and $F.ram -lt $A.ram4k) { $warn += "4K advises $($A.ram4k) GB RAM" }
    }
    if ($A.intelGen) {
        if ($null -eq $F.gen) { $warn += 'processor requirement not checked' }
        elseif ($F.gen -lt $A.intelGen) { $bad += "needs Intel generation $($A.intelGen) or newer, has $($F.gen)" }
    }
    if ($A.vram) {
        if (-not $F.dedicated) { $warn += "$($A.vram) GB graphics memory cannot be verified on this graphics type" }
        elseif ($null -eq $F.vram) { $warn += 'graphics memory unknown' }
        elseif ($F.vram -lt $A.vram) { $bad += "needs $($A.vram) GB graphics memory" }
    }
    if ($A.build -and $F.build -and $F.build -lt $A.build) { $bad += 'Windows build is too old' }
    if (-not $A.recRam) { $warn += 'only a minimum RAM figure is on file' }
    New-Result $A.name $bad $warn ($null -eq $F.ram)
}
function Test-Model($M, $F, $Quant, $PerB) {
    $file = [Math]::Round($M.billions * $PerB, 1); $need = [Math]::Round($file + 1.5, 1)
    $verdict = 'Not recommended'; $mode = 'Too little memory headroom'
    if ($null -eq $F.ram) { $verdict = 'Insufficient information'; $mode = 'Unknown' }
    elseif ($null -ne $F.free -and $file -gt $F.free) { $mode = 'Not enough free disk space' }
    elseif ($null -ne $F.vram -and $need -le $F.vram) { $verdict = 'Suitable'; $mode = 'GPU, if the software supports this card' }
    elseif ($need -le $F.ram - 4) { $verdict = if ($M.billions -le 4) { 'Suitable' } else { 'Suitable with limitations' }; $mode = 'CPU, slower on larger models' }
    elseif ($need -le $F.ram - 2) { $verdict = 'Suitable with limitations'; $mode = 'CPU, only with other apps closed' }
    [ordered]@{ Model = "$($M.name) $Quant"; Verdict = $verdict; 'How it would run' = $mode; 'Estimated download (GB)' = $file; 'Estimated memory (GB)' = $need }
}
function Get-Assessment($Inv, [string]$Root) {
    $read = { param($n) Get-Content -Raw -LiteralPath (Join-Path $Root "KnowledgeBase/$n.json") | ConvertFrom-Json }
    $f = Get-Facts $Inv; $rules = & $read 'hardware_requirements'; $apps = & $read 'applications'; $ai = & $read 'ai_models'
    $section = { param($n, $note, $items) [ordered]@{ name = $n; status = 'Passed'; note = $note; items = @($items) } }
    [ordered]@{ schemaVersion = '1.0'; reportType = 'assessment'; createdUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'); evidence = $f
        sections = @(
            & $section 'General workloads' $rules.basis @($rules.workloads | ForEach-Object { Test-Workload $_ $f })
            & $section 'Video editing levels' 'Codec support, rendering time and hardware acceleration are not tested.' @($rules.video | ForEach-Object { Test-Workload $_ $f })
            & $section 'Video editors' "Vendor figures checked $($apps.verified); they may change. Sources are in KnowledgeBase/applications.json." @($apps.apps | ForEach-Object { Test-App $_ $f })
            & $section 'Local AI models' $ai.basis @($ai.models | ForEach-Object { Test-Model $_ $f 'Q4' 0.6; Test-Model $_ $f 'Q8' 1.07 })
        ) }
}
