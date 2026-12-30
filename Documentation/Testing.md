# Release checks (record pass or fail and the PC used)
Run Tests/Check.bat first.
- Intel and AMD; integrated and dedicated graphics
- HDD, SATA SSD, NVMe; laptop and desktop without battery
- With and without administrator rights; networking off
- Edge, Chrome and Firefox: camera, microphone, full screen
- Write-protected drive; drive removed during a test
- Load test cancel; Close PCInsight; second instance

## Results, 2026-12-30
Passed on Linux (PowerShell 7.4, Chromium, simulated camera and microphone, folder path with a space):
screen test, keyboard, mouse events, webcam, recording, speaker buttons, save inspection, quick test,
load test cancel, full report, refresh, close, no sideways scroll at 390 and 1280 px,
write-protected report folder (both answers), script and JSON check.

Run on Windows 11 by the owner (earlier builds, one Intel laptop): inventory, health, assessment, keyboard test.

Not tested: this build on Windows; AMD; dedicated graphics; HDD; desktop without battery; non-administrator
full run on Windows; Edge and Firefox; drive removal; real speakers, camera and microphone.
