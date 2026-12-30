# Phase 0 architecture

PCInsight.bat -> Windows PowerShell 5.1 -> PCInsight.ps1 (TcpListener on 127.0.0.1) <- browser (HTML/CSS/JS)

- TcpListener is used so no administrator URL reservation is needed.
- API calls need a per-run token (passed after # in the address), a matching Host header and, if sent, a matching Origin.
- Only three interface files can be served.
- The server handles one request at a time. Long tests in later phases must run as background jobs.
- It stops from the page button, by closing the console, or after 30 idle minutes.
- Modules/ and KnowledgeBase/ will be added when they have real content.

## Limitations
- Not yet verified on Windows 11 or Windows PowerShell 5.1.
- -ExecutionPolicy Bypass applies to this process only. Group Policy, AppLocker or antivirus can still block the script.
- Another user on the same PC cannot use the API without the token, but can load the static page.
- A browser may keep the local address in its history.

## Windows 11 test cases
1. Double-click the .bat with networking off: page opens, Local server shows Passed.
2. Write test report twice: two separate JSON files appear in Reports.
3. Run as a standard user: no administrator prompt.
4. Start twice: second copy uses the next port.
5. Write-protected drive: console offers the Documents folder.
6. Close PCInsight: console exits and the drive ejects.
7. Folder path containing spaces: still starts. Also try a name containing & or !.
8. From another device on the network: port 8765 is unreachable.
9. Run as administrator: Administrator shows Yes, and check whether the browser also opened elevated.
10. Run from a local folder such as Desktop.

## Phase 1: Modules/HardwareInventory.ps1
Each section fails on its own. Compare results with Task Manager, msinfo32 and dxdiag on Intel and AMD,
integrated and dedicated GPU, and HDD/SSD/NVMe machines, both with and without administrator rights.

## Phase 2: Modules/HardwareHealth.ps1
Verify battery figures against powercfg /batteryreport, and event counts and memory results against Event Viewer.

## Phases 3 and 4
Physical results are user confirmations. The load test is 15 steps of about 4 s on all logical processors,
cancellable between steps, stopping at 90 C if a thermal zone is readable. Without a reading there is no
temperature stop. Not done: GPU benchmark, fan speed, GPU temperature, disk read speed.

## Phases 5-7: Modules/Assessment.ps1
Rules and data are in KnowledgeBase/*.json and can be edited offline; update 'verified' when you do.
Results use installed specifications only, not benchmarks or health findings.
