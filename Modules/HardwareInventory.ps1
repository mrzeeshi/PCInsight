# Phase 1 hardware inventory. Read-only. No serial numbers, MAC or IP addresses are collected. Keep ASCII.
function Get-Cim([string]$Class, [string]$Filter, [string]$Namespace = 'root/cimv2') {
    $p = @{ ClassName = $Class; Namespace = $Namespace; OperationTimeoutSec = 20; ErrorAction = 'Stop' }
    if ($Filter) { $p.Filter = $Filter }
    Get-CimInstance @p
}
function ConvertTo-GB($Bytes) { if ($Bytes) { [Math]::Round([double]$Bytes / 1GB, 1) } }

# One failing query must not stop the others.
function New-Section([string]$Name, [string]$Note, [scriptblock]$Collect) {
    try {
        $items = @(& $Collect)
        foreach ($item in $items) {
            foreach ($key in @($item.Keys)) { if ($null -eq $item[$key] -or "$($item[$key])" -eq '') { $item[$key] = 'Unavailable' } }
        }
        $status = if ($items.Count) { 'Passed' } else { 'Unavailable' }
        [ordered]@{ name = $Name; status = $status; note = $Note; items = $items }
    } catch {
        [ordered]@{ name = $Name; status = 'Unavailable'; note = "Could not read: $($_.Exception.Message)"; items = @() }
    }
}

function Get-IntelGeneration([string]$Cpu) {
    if ($Cpu -match 'i[3579]-(\d{4,5})') {
        $d = $Matches[1]
        $n = if ($d.Length -eq 5 -or $d.StartsWith('1')) { $d.Substring(0, 2) } else { $d.Substring(0, 1) }
        "$n (inferred from model name)"
    }
}

function Get-HardwareInventory([bool]$IsAdmin) {
    $sections = @(
        New-Section 'Processor' 'Boost clock is not reported by this source.' {
            $hv = (Get-Cim Win32_ComputerSystem).HypervisorPresent
            Get-Cim Win32_Processor | ForEach-Object {
                [ordered]@{ Model = "$($_.Name)".Trim(); Manufacturer = $_.Manufacturer
                    Architecture = @{0='x86';9='x64';12='ARM64'}[[int]$_.Architecture]
                    'Physical cores' = $_.NumberOfCores; 'Logical processors' = $_.NumberOfLogicalProcessors
                    'Max clock reported by Windows (MHz)' = $_.MaxClockSpeed; 'L2 cache (KB)' = $_.L2CacheSize; 'L3 cache (KB)' = $_.L3CacheSize
                    Generation = Get-IntelGeneration $_.Name
                    Virtualization = if ($hv) { 'Enabled (hypervisor running)' } elseif ($_.VirtualizationFirmwareEnabled) { 'Enabled in firmware' } else { 'Reported as disabled' } }
            }
        }
        New-Section 'Memory' 'Slot count comes from firmware and can be wrong. Channel mode and soldered RAM are not detected.' {
            $modules = @(Get-Cim Win32_PhysicalMemory)
            $slots = (Get-Cim Win32_PhysicalMemoryArray | Measure-Object MemoryDevices -Sum).Sum
            $os = Get-Cim Win32_OperatingSystem
            [ordered]@{ 'Installed (GB)' = ConvertTo-GB ($modules | Measure-Object Capacity -Sum).Sum
                'Available now (GB)' = ConvertTo-GB ($os.FreePhysicalMemory * 1KB)
                Modules = $modules.Count; 'Slots reported' = $slots }
            foreach ($m in $modules) {
                [ordered]@{ Slot = $m.DeviceLocator; 'Capacity (GB)' = ConvertTo-GB $m.Capacity
                    Type = @{20='DDR';21='DDR2';24='DDR3';26='DDR4';30='LPDDR4';34='DDR5';35='LPDDR5'}[[int]$m.SMBIOSMemoryType]
                    'Speed (MT/s)' = $m.ConfiguredClockSpeed; Manufacturer = $m.Manufacturer }
            }
        }
        New-Section 'Graphics' 'Integrated or dedicated is inferred from the name. Shared memory and DirectX level are not collected yet.' {
            $keys = @(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0*' -ErrorAction SilentlyContinue)
            Get-Cim Win32_VideoController | ForEach-Object {
                $gpu = $_
                # AdapterRAM stops at 4 GB, so read the 64-bit driver value instead.
                $mem = ($keys | Where-Object { $_.DriverDesc -eq $gpu.Name } | Select-Object -First 1).'HardwareInformation.qwMemorySize'
                $kind = if ($gpu.Name -match 'NVIDIA|GeForce|Quadro|Radeon (RX|Pro)|Arc.*A\d{3}') { 'Dedicated (inferred)' }
                    elseif ($gpu.Name -match 'Intel.*(UHD|Iris|HD Graphics)|Radeon.*Graphics') { 'Integrated (inferred)' } else { 'Unknown' }
                [ordered]@{ Model = $gpu.Name; Type = $kind; 'Driver-reported memory (GB)' = ConvertTo-GB $mem; 'Driver version' = $gpu.DriverVersion
                    Resolution = $(if ($gpu.CurrentHorizontalResolution) { "$($gpu.CurrentHorizontalResolution) x $($gpu.CurrentVerticalResolution)" })
                    'Refresh rate (Hz)' = $gpu.CurrentRefreshRate }
            }
        }
        New-Section 'Drives' 'Health, wear and temperature belong to Phase 2.' {
            Get-PhysicalDisk -ErrorAction Stop | ForEach-Object {
                [ordered]@{ Model = $_.FriendlyName; Type = "$($_.MediaType)"; Interface = "$($_.BusType)"; 'Capacity (GB)' = ConvertTo-GB $_.Size }
            }
        }
        New-Section 'Volumes' '' {
            Get-Cim Win32_LogicalDisk 'DriveType=3' | ForEach-Object {
                [ordered]@{ Drive = $_.DeviceID; 'File system' = $_.FileSystem; 'Size (GB)' = ConvertTo-GB $_.Size; 'Free (GB)' = ConvertTo-GB $_.FreeSpace }
            }
        }
        New-Section 'Motherboard and firmware' 'TPM details need administrator rights.' {
            $board = Get-Cim Win32_BaseBoard; $bios = Get-Cim Win32_BIOS
            $sb = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction SilentlyContinue).UEFISecureBootEnabled
            $tpm = 'Unavailable (run as administrator)'
            if ($IsAdmin) {
                try { $t = Get-Cim Win32_Tpm -Namespace 'root/cimv2/Security/MicrosoftTpm'
                    $tpm = if ($t) { "Present, spec $(("$($t.SpecVersion)" -split ',')[0]), enabled: $($t.IsEnabled_InitialValue)" } else { 'Not detected' }
                } catch { $tpm = 'Unavailable' }
            }
            [ordered]@{ Manufacturer = $board.Manufacturer; Model = $board.Product; 'BIOS version' = $bios.SMBIOSBIOSVersion
                'BIOS date' = $(if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('yyyy-MM-dd') })
                'Firmware mode' = $env:firmware_type
                'Secure Boot' = $(if ($null -ne $sb) { if ($sb -eq 1) { 'On' } else { 'Off' } })
                TPM = $tpm }
        }
        New-Section 'Monitors' 'HDR support is not detected. Laptop panels often have no model name.' {
            Get-Cim WmiMonitorID -Namespace 'root/wmi' | ForEach-Object {
                [ordered]@{ Model = -join [char[]]@($_.UserFriendlyName | Where-Object { $_ }) }
            }
        }
        New-Section 'Windows' '' {
            $os = Get-Cim Win32_OperatingSystem
            $act = 'Unavailable'
            try { $lic = @(Get-Cim SoftwareLicensingProduct "PartialProductKey IS NOT NULL AND ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f'")
                if ($lic.Count) { $act = if ($lic | Where-Object { $_.LicenseStatus -eq 1 }) { 'Activated' } else { 'Not activated' } }
            } catch { $act = 'Unavailable' }
            [ordered]@{ Edition = $os.Caption; Version = $os.Version; Build = $os.BuildNumber; Architecture = $os.OSArchitecture
                Installed = $(if ($os.InstallDate) { $os.InstallDate.ToString('yyyy-MM-dd') }); Activation = $act }
        }
        New-Section 'Network adapters' 'Addresses are deliberately left out.' {
            Get-NetAdapter -Physical -ErrorAction Stop | ForEach-Object {
                $ip = Get-NetIPInterface -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
                [ordered]@{ Name = $_.Name; Adapter = $_.InterfaceDescription; Status = "$($_.Status)"; 'Link speed' = $_.LinkSpeed; DHCP = "$($ip.Dhcp)" }
            }
        }
        New-Section 'Bluetooth' 'Adapter only. Paired device names are not collected. No entry means no adapter was listed.' {
            Get-PnpDevice -Class Bluetooth -PresentOnly -ErrorAction Stop | Where-Object { $_.InstanceId -notmatch '^BTH' } | ForEach-Object { [ordered]@{ Adapter = $_.FriendlyName; Status = "$($_.Status)" } }
        }
    )
    [ordered]@{ schemaVersion = '1.0'; reportType = 'hardware-inventory'; createdUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'); administrator = $IsAdmin; sections = $sections }
}
