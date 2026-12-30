# Run on the target PC: checks that every script parses and every JSON file loads under its PowerShell version.
$root = Split-Path $PSScriptRoot -Parent; $bad = 0
foreach ($f in Get-ChildItem $root -Recurse -Filter *.ps1) {
    $err = $null; $null = [Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$err)
    if ($err) { Write-Host "FAIL $($f.Name): $($err[0].Message)"; $bad++ } else { Write-Host "ok   $($f.Name)" }
}
foreach ($d in 'Data', 'KnowledgeBase') { foreach ($f in Get-ChildItem (Join-Path $root $d) -Recurse -Filter *.json) {
    try { $null = Get-Content -Raw -LiteralPath $f.FullName | ConvertFrom-Json; Write-Host "ok   $($f.Name)" } catch { Write-Host "FAIL $($f.Name)"; $bad++ } } }
Write-Host "PowerShell $($PSVersionTable.PSVersion): $bad problem(s)"
