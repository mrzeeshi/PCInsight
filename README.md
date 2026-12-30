# PCInsight

A portable, offline tool for inspecting a Windows 11 computer before you buy it. It reports the hardware, its condition and what it is likely to handle.

> **Status: pre-release.** Parts of it have been run on one Intel laptop with integrated graphics and an NVMe SSD. It has not yet been tested on AMD, dedicated graphics, HDDs or desktops.

## Features

- **Hardware inventory:** processor, memory, graphics, drives, motherboard, firmware, display, Windows and network adapters
- **Health:** battery wear and cycle count, drive health, recent Windows error events, past Memory Diagnostic results
- **Guided physical checks:** screen, keyboard, touchpad, webcam, microphone, speakers, ports and chassis
- **Performance:** memory copy speed, disk write speed, busy processes and an optional load test
- **Suitability:** general workloads, video editing and local AI models
- **Reports:** likely bottlenecks, upgrade advice, basic security status, printable HTML and JSON

## Quick start

1. Download the ZIP from **Releases** and extract it to a USB drive or local folder.
2. Right-click `PCInsight.bat` and choose **Run as administrator**.
3. Use the page that opens in your browser. Run your tests, then click **Create full report**.
4. Click **Close PCInsight** before removing the drive.

No installation or internet connection is needed. It also runs without administrator rights, but TPM, BitLocker and some drive details will be unavailable.

The launcher starts Windows PowerShell with `-ExecutionPolicy Bypass` for that one process. Read the scripts before running them. Organization policies or antivirus software may still block them.

## Privacy

- The server listens only on `127.0.0.1` and requires a random token for each run.
- Nothing is uploaded.
- Serial numbers, MAC and IP addresses, and paired Bluetooth device names are not collected.
- Reports and logs stay in local folders. They describe your computer, including running process names if you use the quick test, so check them before sharing.

## Limitations

- Suitability verdicts are estimates from specifications, not benchmarks. Battery and drive health do not change them.
- No GPU benchmark, disk read test, fan speed or GPU temperature.
- HDR, DirectX level, shared graphics memory and memory channel mode are not detected.
- The application database covers only four video editors.
- The load test can stop on overheating only if Windows exposes a thermal sensor. Watch the computer and cancel if it gets very hot.
- A missing error does not prove the hardware is healthy, and missing details do not show that a part is fake.

## Project layout

| Path | Contents |
|---|---|
| `PCInsight.bat`, `PCInsight.ps1` | Launcher and local server |
| `Modules/` | Diagnostic and assessment scripts |
| `Interface/` | Browser dashboard |
| `KnowledgeBase/` | Editable requirements and rules |
| `Tests/` | Script and data file check (`Check.bat`) |
| `Documentation/` | Architecture and testing notes |

## Contributing

Test reports from other hardware are the most useful help. Open an issue with your processor, graphics type, drive type and what went wrong. Remove personal details first.
