<#
    .SYNOPSIS
        Reads the facts behind the PC check, the startup apps list, the connection check and the
        safe cleanup. Changes nothing, except Set-YatoDisplayRefreshRate, Set-YatoStartupItemEnabled,
        Set-YatoDnsServers, Set-YatoNicTuning and Invoke-YatoCleanupTarget -Delete, which the user starts.
        Measure-YatoSpeed sends test traffic to Cloudflare's speed test.

    .DESCRIPTION
        Everything here is self-contained (no GUI, no translations), so the PC check can run it in
        a background runspace while the window stays responsive.
#>

function Import-YatoDisplayType {
    if ('YatoTweak.Display' -as [type]) { return }
    Add-Type -Namespace YatoTweak -Name Display -MemberDefinition @'
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential, CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
    public struct DEVMODE {
        [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra; public int dmFields;
        public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
        public short dmColor; public short dmDuplex; public short dmYResolution; public short dmTTOption; public short dmCollate;
        [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels; public int dmBitsPerPel; public int dmPelsWidth; public int dmPelsHeight; public int dmDisplayFlags; public int dmDisplayFrequency;
        public int dmICMMethod; public int dmICMIntent; public int dmMediaType; public int dmDitherType; public int dmReserved1; public int dmReserved2; public int dmPanningWidth; public int dmPanningHeight;
    }
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential, CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }
    [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern bool EnumDisplayDevices(string device, int index, ref DISPLAY_DEVICE info, int flags);
    [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern bool EnumDisplaySettings(string device, int mode, ref DEVMODE info);
    [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern int ChangeDisplaySettingsEx(string device, ref DEVMODE info, System.IntPtr hwnd, int flags, System.IntPtr param);
    public static DEVMODE NewMode() { DEVMODE m = new DEVMODE(); m.dmSize = (short)System.Runtime.InteropServices.Marshal.SizeOf(typeof(DEVMODE)); return m; }
    public static DISPLAY_DEVICE NewDevice() { DISPLAY_DEVICE d = new DISPLAY_DEVICE(); d.cb = System.Runtime.InteropServices.Marshal.SizeOf(typeof(DISPLAY_DEVICE)); return d; }
'@
}

<#
    .SYNOPSIS
        Lists the displays on the desktop with their current and highest refresh rate at the current resolution.
#>
function Get-YatoDisplays {
    Import-YatoDisplayType
    $displays = @()
    $number = 0
    for ($i = 0; $i -lt 32; $i++) {
        $device = [YatoTweak.Display]::NewDevice()
        if (-not [YatoTweak.Display]::EnumDisplayDevices([NullString]::Value, $i, [ref]$device, 0)) { break }  # PowerShell turns $null into "" for strings
        if (($device.StateFlags -band 1) -eq 0) { continue }  # DISPLAY_DEVICE_ATTACHED_TO_DESKTOP
        $current = [YatoTweak.Display]::NewMode()
        if (-not [YatoTweak.Display]::EnumDisplaySettings($device.DeviceName, -1, [ref]$current)) { continue }  # ENUM_CURRENT_SETTINGS
        $max = $current.dmDisplayFrequency
        $mode = [YatoTweak.Display]::NewMode()
        for ($m = 0; [YatoTweak.Display]::EnumDisplaySettings($device.DeviceName, $m, [ref]$mode); $m++) {
            if ($mode.dmPelsWidth -eq $current.dmPelsWidth -and $mode.dmPelsHeight -eq $current.dmPelsHeight -and $mode.dmDisplayFrequency -gt $max) { $max = $mode.dmDisplayFrequency }
        }
        $number++
        $displays += [PSCustomObject]@{
            Number     = $number
            DeviceName = $device.DeviceName
            IsPrimary  = (($device.StateFlags -band 4) -ne 0)  # DISPLAY_DEVICE_PRIMARY_DEVICE
            Width      = $current.dmPelsWidth
            Height     = $current.dmPelsHeight
            CurrentHz  = $current.dmDisplayFrequency
            MaxHz      = $max
        }
    }
    return $displays
}

<#
    .SYNOPSIS
        Sets a display to the given refresh rate at its current resolution. Returns $true on success.
#>
function Set-YatoDisplayRefreshRate {
    param([Parameter(Mandatory)][string]$DeviceName, [Parameter(Mandatory)][int]$Hz)

    Import-YatoDisplayType
    $mode = [YatoTweak.Display]::NewMode()
    if (-not [YatoTweak.Display]::EnumDisplaySettings($DeviceName, -1, [ref]$mode)) { return $false }
    $mode.dmDisplayFrequency = $Hz
    $mode.dmFields = 0x400000  # DM_DISPLAYFREQUENCY
    return ([YatoTweak.Display]::ChangeDisplaySettingsEx($DeviceName, [ref]$mode, [IntPtr]::Zero, 1, [IntPtr]::Zero) -eq 0)  # CDS_UPDATEREGISTRY, DISP_CHANGE_SUCCESSFUL
}

<#
    .SYNOPSIS
        Lists the programs that start with Windows, the same ones Task Manager shows.
    .DESCRIPTION
        Enabled state lives in the StartupApproved keys Task Manager uses (first byte 2 = on, 3 = off),
        so turning an entry off never deletes it. Store apps keep theirs in a State value (2 = on, 1 = off by user).
#>
function Get-YatoStartupItems {
    $approvedRoot = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $sources = @(
        @{ Kind = 'User';    Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run';             Approved = "HKCU:\$approvedRoot\Run" }
        @{ Kind = 'Machine'; Path = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run';             Approved = "HKLM:\$approvedRoot\Run" }
        @{ Kind = 'Machine'; Path = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKLM:\$approvedRoot\Run32" }
    )
    $items = @()
    foreach ($source in $sources) {
        $key = Get-Item -LiteralPath $source.Path -ErrorAction SilentlyContinue
        if (-not $key) { continue }
        foreach ($name in $key.GetValueNames()) {
            if (-not $name) { continue }
            $items += [PSCustomObject]@{ Name = $name; Command = [string]$key.GetValue($name); Kind = $source.Kind; ApprovedPath = $source.Approved; ValueName = $name; StatePath = $null }
        }
    }

    $folders = @(
        @{ Kind = 'User';    Path = [Environment]::GetFolderPath('Startup');       Approved = "HKCU:\$approvedRoot\StartupFolder" }
        @{ Kind = 'Machine'; Path = [Environment]::GetFolderPath('CommonStartup'); Approved = "HKLM:\$approvedRoot\StartupFolder" }
    )
    foreach ($folder in $folders) {
        if (-not $folder.Path -or -not (Test-Path -LiteralPath $folder.Path)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $folder.Path -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' }) {
            $items += [PSCustomObject]@{ Name = $file.BaseName; Command = $file.FullName; Kind = $folder.Kind; ApprovedPath = $folder.Approved; ValueName = $file.Name; StatePath = $null }
        }
    }

    foreach ($item in $items) {
        $data = (Get-ItemProperty -LiteralPath $item.ApprovedPath -Name $item.ValueName -ErrorAction SilentlyContinue).($item.ValueName)
        $item | Add-Member -NotePropertyName Enabled -NotePropertyValue (-not ($data -is [byte[]] -and $data.Length -gt 0 -and ($data[0] -band 1)))
    }

    $storeRoot = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
    $packages = $null
    foreach ($task in Get-ChildItem -LiteralPath $storeRoot -ErrorAction SilentlyContinue | Get-ChildItem -ErrorAction SilentlyContinue) {
        $state = (Get-ItemProperty -LiteralPath $task.PSPath -Name State -ErrorAction SilentlyContinue).State
        if ($state -notin 1, 2) { continue }  # 0, 3, 4 are set by Windows or policy, not by the user
        if ($null -eq $packages) { $packages = @{}; Get-AppxPackage -ErrorAction SilentlyContinue | ForEach-Object { $packages[$_.PackageFamilyName] = $_ } }
        $family = Split-Path $task.PSParentPath -Leaf
        $package = $packages[$family]
        $name = if ($package) { ($package.Name -split '\.')[-1] } else { $family }
        $items += [PSCustomObject]@{ Name = $name; Command = $family; Kind = 'Store'; ApprovedPath = $null; ValueName = 'State'; StatePath = $task.PSPath; Enabled = ($state -eq 2) }
    }

    return @($items | Sort-Object Name)
}

<#
    .SYNOPSIS
        Turns a startup entry on or off the same way Task Manager does.
#>
function Set-YatoStartupItemEnabled {
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)][bool]$Enabled)

    if ($Item.StatePath) {
        Set-ItemProperty -LiteralPath $Item.StatePath -Name State -Value $(if ($Enabled) { 2 } else { 1 }) -Type DWord -ErrorAction Stop
        return
    }
    if (-not (Test-Path -LiteralPath $Item.ApprovedPath)) { New-Item -Path $Item.ApprovedPath -Force -ErrorAction Stop | Out-Null }
    $data = New-Object byte[] 12
    if ($Enabled) { $data[0] = 2 } else { $data[0] = 3; [BitConverter]::GetBytes([DateTime]::Now.ToFileTime()).CopyTo($data, 4) }
    Set-ItemProperty -LiteralPath $Item.ApprovedPath -Name $Item.ValueName -Value $data -Type Binary -ErrorAction Stop
}

<#
    .SYNOPSIS
        Collects every fact the PC check reports on.
#>
function Get-YatoPcFacts {
    $facts = [ordered]@{}
    $try = { param($Block) try { & $Block } catch { $null } }

    $facts.Cpu = & $try { [string](Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim() }
    $os = & $try { Get-CimInstance Win32_OperatingSystem }
    $facts.Os = if ($os) { "$($os.Caption -replace '^Microsoft ', '') $($os.BuildNumber)" } else { $null }
    $facts.Displays = @(& $try { Get-YatoDisplays })

    $facts.Ram = @(& $try { Get-CimInstance Win32_PhysicalMemory | ForEach-Object {
        [PSCustomObject]@{ CapacityGB = [math]::Round($_.Capacity / 1GB); Speed = [int]$_.Speed; Configured = [int]$_.ConfiguredClockSpeed; Type = [int]$_.SMBIOSMemoryType }
    } })

    $facts.Disk = & $try {
        $letter = $env:SystemDrive.TrimEnd(':')
        $volume = Get-Volume -DriveLetter $letter
        $disk = Get-Partition -DriveLetter $letter | Get-Disk
        $physical = Get-PhysicalDisk | Where-Object { $_.DeviceId -eq [string]$disk.Number } | Select-Object -First 1
        [PSCustomObject]@{ Letter = $letter; FreeGB = [math]::Round($volume.SizeRemaining / 1GB); SizeGB = [math]::Round($volume.Size / 1GB); MediaType = [string]$physical.MediaType }
    }

    $facts.Gpus = @(& $try { Get-CimInstance Win32_VideoController | Where-Object { [string]$_.PNPDeviceID -like 'PCI\*' } | ForEach-Object {
        [PSCustomObject]@{ Name = [string]$_.Name; DriverVersion = [string]$_.DriverVersion; DriverDate = $_.DriverDate; NoDriver = ([string]$_.Name -match 'Basic Display|Basic Render') }
    } })

    $facts.Power = & $try {
        $schemes = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -ErrorAction SilentlyContinue
        $query = (powercfg /query SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMAX) -join "`n"
        $values = @([regex]::Matches($query, '0x[0-9a-fA-F]+') | ForEach-Object { [Convert]::ToInt32($_.Value, 16) })
        $battery = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
        [PSCustomObject]@{
            PowerSaver      = ([string]$schemes.ActivePowerScheme -eq 'a1841308-3541-4fab-bc81-f71556f20b4a')
            EfficiencyMode  = ([string]$schemes.ActiveOverlayAcPowerScheme -eq '961cc777-2547-4f9d-8174-7d86181b8a7a')
            CpuMaxPercentAc = if ($values.Count -ge 2) { $values[-2] } else { 100 }  # the last two values are AC then DC
            OnBattery       = ($battery -and $battery.BatteryStatus -eq 1)
        }
    }

    $gameMode = (Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AutoGameModeEnabled -ErrorAction SilentlyContinue).AutoGameModeEnabled
    $hags = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name HwSchMode -ErrorAction SilentlyContinue).HwSchMode
    $facts.GameModeOn = ($gameMode -ne 0)
    $facts.HagsOff = ($hags -eq 1)
    $facts.MemoryIntegrityOn = & $try { @((Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard).SecurityServicesRunning) -contains 2 }
    $facts.RestartPending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
                            (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
    $facts.StartupEnabled = @(& $try { Get-YatoStartupItems | Where-Object Enabled }).Count
    $facts.Oem = & $try { Get-YatoOemSoftwareFindings }

    return [PSCustomObject]$facts
}

<#
    .SYNOPSIS
        Measures the connection: the adapter that carries internet traffic, TCP connect times to
        game regions, and DNS lookup times of the current resolver against Cloudflare and Google.

    .PARAMETER Servers
        Objects with Key and HostName; each is measured on port 443.
#>
function Get-YatoNetworkFacts {
    param([object[]]$Servers)

    $facts = [ordered]@{ Adapter = $null; Servers = @(); Dns = $null; Router = $null; Nic = $null }

    # The interface Windows itself picks for internet traffic
    $index = @(Find-NetRoute -RemoteIPAddress '1.1.1.1' -ErrorAction SilentlyContinue)[0].InterfaceIndex
    $adapter = if ($index) { Get-NetAdapter -InterfaceIndex $index -ErrorAction SilentlyContinue } else { $null }
    if ($adapter) {
        $kind = if ($adapter.PhysicalMediaType -match '802\.11') { 'Wifi' } elseif ($adapter.PhysicalMediaType -match '802\.3') { 'Wired' } else { 'Other' }
        $facts.Adapter = [PSCustomObject]@{ Index = $index; Name = $adapter.Name; Kind = $kind; LinkSpeed = [string]$adapter.LinkSpeed; Guid = [string]$adapter.InterfaceGuid }
    }

    # TCP connect time is one round trip, the same path a game connection takes.
    $facts.Servers = @(foreach ($server in $Servers) {
        $address = $null
        try { $address = @([System.Net.Dns]::GetHostAddresses($server.HostName) | Where-Object AddressFamily -eq 'InterNetwork')[0] } catch { }
        $times = [System.Collections.Generic.List[double]]::new()
        $tries = 10
        if ($address) {
            for ($i = 0; $i -le $tries; $i++) {
                $client = [System.Net.Sockets.TcpClient]::new()
                $watch = [System.Diagnostics.Stopwatch]::StartNew()
                $ms = -1
                try { if ($client.ConnectAsync($address, 443).Wait(1000) -and $client.Connected) { $ms = $watch.Elapsed.TotalMilliseconds } } catch { }
                finally { $client.Close() }
                if ($i -gt 0 -and $ms -ge 0) { $times.Add($ms) }  # the first try also warms up the route, so it is not counted
                if ($i -eq 3 -and $times.Count -eq 0) { break }  # a region that does not answer is not waited on
                Start-Sleep -Milliseconds 120
            }
        }
        $jitter = 0
        for ($i = 1; $i -lt $times.Count; $i++) { $jitter += [math]::Abs($times[$i] - $times[$i - 1]) }
        [PSCustomObject]@{
            Key    = $server.Key
            Ping   = if ($times.Count) { [int][math]::Round(($times | Measure-Object -Average).Average) } else { -1 }
            Jitter = if ($times.Count -gt 1) { [int][math]::Round($jitter / ($times.Count - 1)) } else { 0 }
            Loss   = if ($address) { [int][math]::Round(100 * ($tries - $times.Count) / $tries) } else { 100 }
            Samples = @($times | ForEach-Object { [math]::Round($_, 1) })
        }
    })

    if ($facts.Adapter) {
        $current = @((Get-DnsClientServerAddress -InterfaceIndex $index -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses)
        $static = [string](Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($facts.Adapter.Guid)" -Name NameServer -ErrorAction SilentlyContinue).NameServer
        $names = 'google.com', 'youtube.com', 'discord.com', 'steampowered.com', 'riotgames.com'
        $measure = {
            param($Server)
            $total = 0; $ok = 0
            foreach ($name in $names) {
                $watch = [System.Diagnostics.Stopwatch]::StartNew()
                if (Resolve-DnsName -Name $name -Type A -Server $Server -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction SilentlyContinue) { $total += $watch.Elapsed.TotalMilliseconds; $ok++ }
            }
            if ($ok) { [int][math]::Round($total / $ok) } else { -1 }
        }
        $facts.Dns = [PSCustomObject]@{
            Servers    = $current
            Static     = -not [string]::IsNullOrWhiteSpace($static)
            CurrentMs  = if ($current.Count) { & $measure $current[0] } else { -1 }
            CloudflareMs = & $measure '1.1.1.1'
            GoogleMs   = & $measure '8.8.8.8'
        }
    }

    # The home router and the settings of the card that reaches it (behind a VPN this is still the real card).
    $facts.Router = Measure-YatoRouter
    $card = if ($facts.Router) { Get-NetAdapter -InterfaceIndex $facts.Router.InterfaceIndex -ErrorAction SilentlyContinue } else { $null }
    $cardKind = if ($card.PhysicalMediaType -match '802\.11') { 'Wifi' } elseif ($card.PhysicalMediaType -match '802\.3') { 'Wired' } else { $null }
    if ($cardKind) {
        $facts.Nic = [PSCustomObject]@{ Kind = $cardKind; Pending = @(Get-YatoNicTuning -Kind $cardKind | Where-Object { $_.Pending -and $_.Adapter -in $card.Name, '' }) }
    }

    return [PSCustomObject]$facts
}

<#
    .SYNOPSIS
        Pings the home router (the default gateway). If the router's own ping jumps, the lag starts
        inside the home (Wi-Fi or cable) before it reaches the internet provider.
    .OUTPUTS
        PSCustomObject with Address, InterfaceIndex, Ping, Max, Jitter, Loss and Samples; Ping is -1
        when the router does not answer ping. $null without a default gateway.
#>
function Measure-YatoRouter {
    param([int]$Count = 25)

    $route = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object NextHop -ne '0.0.0.0' |
        Sort-Object { $_.RouteMetric + [int](Get-NetIPInterface -InterfaceIndex $_.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric })[0]
    if (-not $route) { return $null }

    $times = [System.Collections.Generic.List[double]]::new()
    $sent = 0
    $ping = [System.Net.NetworkInformation.Ping]::new()
    try {
        for ($i = 0; $i -lt $Count; $i++) {
            $sent++
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            try { if ($ping.Send($route.NextHop, 1000).Status -eq 'Success') { $times.Add($watch.Elapsed.TotalMilliseconds) } } catch { }
            if ($i -eq 4 -and $times.Count -eq 0) { break }  # a router that blocks ping is not waited on
            Start-Sleep -Milliseconds 100
        }
    }
    finally { $ping.Dispose() }

    $jitter = 0
    for ($i = 1; $i -lt $times.Count; $i++) { $jitter += [math]::Abs($times[$i] - $times[$i - 1]) }
    $round = { param($Value) [math]::Round($Value, $(if ($Value -lt 10) { 1 } else { 0 })) }
    return [PSCustomObject]@{
        Address        = [string]$route.NextHop
        InterfaceIndex = [int]$route.InterfaceIndex
        Ping    = if ($times.Count) { & $round ($times | Measure-Object -Average).Average } else { -1 }
        Max     = if ($times.Count) { & $round ($times | Measure-Object -Maximum).Maximum } else { -1 }
        Jitter  = if ($times.Count -gt 1) { & $round ($jitter / ($times.Count - 1)) } else { 0 }
        Loss    = if ($times.Count) { [int][math]::Round(100 * ($sent - $times.Count) / $sent) } else { 100 }
        Samples = @($times | ForEach-Object { [math]::Round($_, 1) })
    }
}

<#
    .SYNOPSIS
        Median TCP connect time to a host on port 443, the idle baseline for the ping under load.
        Returns -1 when the host does not answer.
#>
function Measure-YatoTcpLatency {
    param([string]$HostName = 'speed.cloudflare.com', [int]$Count = 10)

    $address = try { @([System.Net.Dns]::GetHostAddresses($HostName) | Where-Object AddressFamily -eq 'InterNetwork')[0] } catch { $null }
    if (-not $address) { return -1 }
    $times = [System.Collections.Generic.List[double]]::new()
    for ($i = 0; $i -le $Count; $i++) {
        $client = [System.Net.Sockets.TcpClient]::new()
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        try { if ($client.ConnectAsync($address, 443).Wait(2000) -and $client.Connected -and $i -gt 0) { $times.Add($watch.Elapsed.TotalMilliseconds) } } catch { }
        finally { $client.Close() }
        Start-Sleep -Milliseconds 150
    }
    if (-not $times.Count) { return -1 }
    $sorted = @($times | Sort-Object)
    return [math]::Round($sorted[[int][math]::Floor(($sorted.Count - 1) / 2)], 1)
}

<#
    .SYNOPSIS
        Lists the network card settings that save power or scan in the background at the cost of a
        steady ping: power saving on cable cards; roaming scans, preferred band and the power plan's
        Wi-Fi power saving on Wi-Fi cards. Only settings the driver offers are listed.
    .OUTPUTS
        PSCustomObject per setting: Adapter ('' for the power plan), Type (Advanced
        or PowerPlan), Keyword, Name, Current, Target, TargetValue, Pending (worth changing) and AtTarget.
#>
function Get-YatoNicTuning {
    param([ValidateSet('Wired', 'Wifi')][string]$Kind)

    $medium = if ($Kind -eq 'Wired') { 14 } else { 9 }  # NdisPhysicalMedium: 802.3 or native 802.11
    # Cards Windows remembers but that are no longer in the PC show as "Not Present" and are skipped.
    $adapters = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.NdisPhysicalMedium -eq $medium -and $_.Status -ne 'Not Present' })
    $find = { param([string[]]$Displays, [string]$Pattern) @(for ($i = 0; $i -lt $Displays.Count; $i++) { if ($Displays[$i] -match $Pattern) { $i } })[0] }
    foreach ($adapter in $adapters) {
        foreach ($property in @(Get-NetAdapterAdvancedProperty -Name $adapter.Name -ErrorAction SilentlyContinue)) {
            $displays = @($property.ValidDisplayValues | ForEach-Object { [string]$_ })
            $values = @($property.ValidRegistryValues | ForEach-Object { [string]$_ })
            if (-not $displays.Count -or $displays.Count -ne $values.Count) { continue }
            $target = $null
            if ($Kind -eq 'Wired') {
                # Energy-Efficient Ethernet, Green Ethernet, Realtek power saving and Gigabit Lite, Intel ultra low power: 0 is off.
                if ($property.RegistryKeyword -in '*EEE', 'AdvancedEEE', 'EnableGreenEthernet', 'PowerSavingMode', 'GigaLite', 'EEELinkAdvertisement', 'ULPMode') {
                    $i = [array]::IndexOf($values, '0')
                    if ($i -ge 0 -and $displays[$i] -match '^(\W*\d*\W*)?(off|disabled?)$') { $target = $i }
                }
            }
            elseif ($property.DisplayName -match 'Roam' -and $property.DisplayName -match 'Aggress|Sensitiv|Tendency') {
                # Fewer background scans for a better access point; those scans cause ping spikes about once a minute.
                $target = & $find $displays 'Lowest'
                if ($null -eq $target) { $target = & $find $displays '(^|\W)Low$' }
            }
            elseif ($property.DisplayName -match 'Preferred Band|Band Preference') {
                $target = & $find $displays '5\s?G'
            }
            if ($null -eq $target) { continue }
            $current = [string]@($property.RegistryValue)[0]
            # A card that already prefers 5 or 6 GHz is left alone.
            $pending = if ($property.DisplayName -match 'Band') { [string]$property.DisplayValue -notmatch '[56]\s?G' } else { $current -ne $values[$target] }
            [PSCustomObject]@{
                Adapter = $adapter.Name; Type = 'Advanced'; Keyword = [string]$property.RegistryKeyword; Name = [string]$property.DisplayName
                Current = [string]$property.DisplayValue; Target = $displays[$target]; TargetValue = $values[$target]; Pending = [bool]$pending; AtTarget = ($current -eq $values[$target])
            }
        }
        # "Allow the computer to turn off this device" is left out: Set-NetAdapterPowerManagement has no switch
        # for it, and PnPCapabilities did not change it on a real PC until a reboot at least.
    }
    if ($Kind -eq 'Wifi' -and $adapters.Count) {
        # Power plan > Wireless Adapter Settings > Power Saving Mode, plugged in then on battery; 0 is Maximum Performance.
        $query = (& powercfg.exe /query SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a 2>$null) -join "`n"
        $levels = @([regex]::Matches($query, '0x[0-9a-fA-F]{8}') | ForEach-Object { [Convert]::ToInt32($_.Value, 16) })
        if ($levels.Count -ge 2) {
            [PSCustomObject]@{
                Adapter = ''; Type = 'PowerPlan'; Keyword = 'WirelessPowerSaving'; Name = 'Wireless adapter power saving'
                Current = "$($levels[-2])/$($levels[-1])"; Target = 'Maximum Performance'; TargetValue = 0; Pending = ($levels[-2] -ne 0 -or $levels[-1] -ne 0); AtTarget = ($levels[-2] -eq 0 -and $levels[-1] -eq 0)
            }
        }
    }
}

<#
    .SYNOPSIS
        Applies the settings from Get-YatoNicTuning, or with -Undo puts the ones that have YatoTweak's
        value back to the driver's and Windows' defaults. Each changed card restarts once, so its connection drops for a few seconds.
        -Preview only prints what would change. Returns $false when a setting could not be changed.
#>
function Set-YatoNicTuning {
    param([ValidateSet('Wired', 'Wifi')][string]$Kind, [switch]$Undo, [switch]$Preview)

    $settings = @(Get-YatoNicTuning -Kind $Kind | Where-Object { if ($Undo) { $_.AtTarget } else { $_.Pending } })
    if (-not $settings.Count) { Write-Host 'Nothing to change on this PC.' -ForegroundColor Yellow; return $true }
    $ok = $true
    $restart = @{}
    foreach ($setting in $settings) {
        $text = "$(if ($setting.Adapter) { "$($setting.Adapter): " })$($setting.Name) -> $(if ($Undo) { 'default' } else { $setting.Target })"
        if ($Preview) { Write-Host "[WhatIf] $text" -ForegroundColor Cyan; continue }
        try {
            switch ($setting.Type) {
                'Advanced' {
                    # Reset takes no -RegistryKeyword, so the property is piped in.
                    if ($Undo) { Get-NetAdapterAdvancedProperty -Name $setting.Adapter -RegistryKeyword $setting.Keyword -ErrorAction Stop | Reset-NetAdapterAdvancedProperty -NoRestart -ErrorAction Stop }
                    else { Set-NetAdapterAdvancedProperty -Name $setting.Adapter -RegistryKeyword $setting.Keyword -RegistryValue $setting.TargetValue -NoRestart -ErrorAction Stop }
                    $restart[$setting.Adapter] = $true
                }
                'PowerPlan' {
                    # The Windows default is maximum performance plugged in and medium power saving on battery.
                    $ac, $dc = if ($Undo) { 0, 2 } else { 0, 0 }
                    & powercfg.exe /setacvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a $ac | Out-Null
                    if ($LASTEXITCODE -eq 0) { & powercfg.exe /setdcvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a $dc | Out-Null }
                    if ($LASTEXITCODE -eq 0) { & powercfg.exe /setactive SCHEME_CURRENT | Out-Null }
                    if ($LASTEXITCODE -ne 0) { throw "powercfg exit code $LASTEXITCODE" }
                }
            }
            Write-Host $text
        }
        catch { Write-Warning "Could not change $text ($($_.Exception.Message))"; $ok = $false }
    }
    foreach ($name in $restart.Keys) {
        try { Restart-NetAdapter -Name $name -ErrorAction Stop }
        catch { Write-Warning "Restart the PC to finish the change on $name ($($_.Exception.Message))" }
    }
    return $ok
}

<#
    .SYNOPSIS
        Measures download or upload speed against Cloudflare's speed test (the nearest Cloudflare
        server) with parallel connections for a few seconds; the first second is not counted.
        Meanwhile it times a TCP connect to the same server every 250 ms: the ping under load.
    .OUTPUTS
        PSCustomObject with Mbps (-1 when nothing got through), Busy (the server refused because of
        too many tests), LoadedMs (median ping under load, -1 without probes) and LoadedSamples.
#>
function Measure-YatoSpeed {
    param([ValidateSet('Down', 'Up')][string]$Direction, [int]$Streams = 4, [double]$Seconds = 5)

    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $servicePoint = [Net.ServicePointManager]::FindServicePoint([uri]'https://speed.cloudflare.com/')
    $servicePoint.ConnectionLimit = [math]::Max($servicePoint.ConnectionLimit, $Streams + 2)

    $worker = {
        param([string]$Direction, [long]$StartTicks, [double]$Seconds)
        $warmupEnd = $StartTicks + 10000000
        $deadline = $StartTicks + [long]($Seconds * 1e7)
        # Bytes per request; the server refuses requests over about 8 MB after a few tests.
        $chunk = if ($Direction -eq 'Down') { 5000000 } else { 4000000 }
        $counted = [long]0; $errors = 0; $busy = $false
        $buffer = New-Object byte[] 262144
        if ($Direction -eq 'Up') { (New-Object Random).NextBytes($buffer) }
        while ([DateTime]::UtcNow.Ticks -lt $deadline -and $errors -lt 3) {
            $request = $null; $response = $null
            try {
                $uri = if ($Direction -eq 'Down') { "https://speed.cloudflare.com/__down?bytes=$chunk" } else { 'https://speed.cloudflare.com/__up' }
                $request = [System.Net.HttpWebRequest]::Create($uri)
                # Never wait much past the end of the test
                $request.Timeout = $request.ReadWriteTimeout = [int][math]::Max(1000, ($deadline - [DateTime]::UtcNow.Ticks) / 10000 + 1000)
                if ($Direction -eq 'Down') {
                    $response = $request.GetResponse()
                    $stream = $response.GetResponseStream()
                    while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                        $now = [DateTime]::UtcNow.Ticks
                        if ($now -ge $deadline) { break }
                        if ($now -ge $warmupEnd) { $counted += $read }
                    }
                }
                else {
                    $request.Method = 'POST'
                    $request.ContentType = 'application/octet-stream'
                    $request.ContentLength = $chunk
                    $request.AllowWriteStreamBuffering = $false
                    $stream = $request.GetRequestStream()
                    $sent = 0
                    while ($sent -lt $chunk) {
                        $size = [math]::Min($buffer.Length, $chunk - $sent)
                        $stream.Write($buffer, 0, $size)
                        $sent += $size
                        $now = [DateTime]::UtcNow.Ticks
                        if ($now -ge $deadline) { break }
                        if ($now -ge $warmupEnd) { $counted += $size }
                    }
                    if ($sent -ge $chunk) { $stream.Close(); $response = $request.GetResponse() }
                }
            }
            catch {
                if ([DateTime]::UtcNow.Ticks -lt $deadline) {
                    $errors++
                    $webError = $_.Exception
                    while ($webError -and $webError -isnot [System.Net.WebException]) { $webError = $webError.InnerException }
                    if ($webError.Response -and [int]$webError.Response.StatusCode -eq 429) { $busy = $true; break }
                }
            }
            finally {
                if ($request -and [DateTime]::UtcNow.Ticks -ge $deadline) { $request.Abort() }  # drop the rest of a cut-off transfer
                if ($response) { try { $response.Close() } catch { } }
            }
        }
        [PSCustomObject]@{ Bytes = $counted; Busy = $busy }
    }

    # Ping under load: a full line that queues packets in the router shows up here as a higher ping.
    $prober = {
        param([string]$Address, [long]$StartTicks, [double]$Seconds)
        $warmupEnd = $StartTicks + 10000000
        $deadline = $StartTicks + [long]($Seconds * 1e7)
        $times = [System.Collections.Generic.List[double]]::new()
        while ([DateTime]::UtcNow.Ticks -lt $deadline) {
            $next = [DateTime]::UtcNow.AddMilliseconds(250)
            if ([DateTime]::UtcNow.Ticks -ge $warmupEnd) {
                $client = [System.Net.Sockets.TcpClient]::new()
                $watch = [System.Diagnostics.Stopwatch]::StartNew()
                $ms = 2000  # no answer while the line is full counts as two seconds
                try { if ($client.ConnectAsync($Address, 443).Wait(2000) -and $client.Connected) { $ms = $watch.Elapsed.TotalMilliseconds } } catch { }
                finally { $client.Close() }
                $times.Add($ms)
            }
            $wait = ($next - [DateTime]::UtcNow).TotalMilliseconds
            if ($wait -gt 0) { Start-Sleep -Milliseconds $wait }
        }
        $times.ToArray()
    }
    $address = try { @([System.Net.Dns]::GetHostAddresses('speed.cloudflare.com') | Where-Object AddressFamily -eq 'InterNetwork')[0] } catch { $null }

    $pool = [runspacefactory]::CreateRunspacePool(1, $Streams + 1)
    $pool.Open()
    try {
        $start = [DateTime]::UtcNow.Ticks + 3000000  # every connection counts from the same moment
        $jobs = foreach ($i in 1..$Streams) {
            $shell = [powershell]::Create()
            $shell.RunspacePool = $pool
            [void]$shell.AddScript($worker.ToString()).AddArgument($Direction).AddArgument($start).AddArgument($Seconds)
            [PSCustomObject]@{ Shell = $shell; Handle = $shell.BeginInvoke() }
        }
        $probe = $null
        if ($address) {
            $shell = [powershell]::Create()
            $shell.RunspacePool = $pool
            [void]$shell.AddScript($prober.ToString()).AddArgument([string]$address).AddArgument($start).AddArgument($Seconds)
            $probe = [PSCustomObject]@{ Shell = $shell; Handle = $shell.BeginInvoke() }
        }
        $results = @(foreach ($job in $jobs) { $job.Shell.EndInvoke($job.Handle); $job.Shell.Dispose() })
        $loaded = @(if ($probe) { $probe.Shell.EndInvoke($probe.Handle) | ForEach-Object { [double]$_ }; $probe.Shell.Dispose() })
    }
    finally { $pool.Close(); $pool.Dispose() }

    $bytes = ($results | Measure-Object -Property Bytes -Sum).Sum
    $busy = [bool]@($results | Where-Object Busy).Count
    $mbps = $bytes * 8 / ($Seconds - 1) / 1e6
    $sorted = @($loaded | Sort-Object)
    return [PSCustomObject]@{
        # A refused connection would make the number too low, so it counts as no result.
        Mbps = if ($bytes -gt 0 -and -not $busy) { [math]::Round($mbps, $(if ($mbps -lt 10) { 1 } else { 0 })) } else { -1 }
        Busy = $busy
        LoadedMs = if ($sorted.Count -and -not $busy) { [math]::Round($sorted[[int][math]::Floor(($sorted.Count - 1) / 2)], 1) } else { -1 }
        LoadedSamples = @($loaded | ForEach-Object { [math]::Round($_, 1) })
    }
}

<#
    .SYNOPSIS
        Sets the IPv4 DNS servers of one interface; no servers means automatic (from the router).
#>
function Set-YatoDnsServers {
    param([int]$InterfaceIndex, [string[]]$Servers)

    if ($Servers) { Set-DnsClientServerAddress -InterfaceIndex $InterfaceIndex -ServerAddresses $Servers -ErrorAction Stop }
    else { Set-DnsClientServerAddress -InterfaceIndex $InterfaceIndex -ResetServerAddresses -ErrorAction Stop }
    Clear-DnsClientCache -ErrorAction SilentlyContinue
}

<#
    .SYNOPSIS
        Returns the folders and files the safe cleanup may empty, by key. Only these are ever touched.
#>
function Get-YatoCleanupTargets {
    $windows = $env:SystemRoot
    $reports = Join-Path $env:ProgramData 'Microsoft\Windows\WER'
    $userTemp = [System.IO.Path]::GetTempPath()
    # TEMP can point anywhere (even C:\); only a folder actually named Temp/Tmp is emptied.
    return @(
        if ((Split-Path $userTemp.TrimEnd('\') -Leaf) -match '^(Temp|Tmp)$') { [PSCustomObject]@{ Key = 'UserTemp'; Paths = @($userTemp) } }
        [PSCustomObject]@{ Key = 'WindowsTemp'; Paths = @("$windows\Temp") }
        [PSCustomObject]@{ Key = 'Updates'; Paths = @("$windows\SoftwareDistribution\Download") }
        [PSCustomObject]@{ Key = 'Dumps'; Paths = @((Join-Path $env:LOCALAPPDATA 'CrashDumps'), "$windows\Minidump", "$windows\MEMORY.DMP", "$reports\ReportArchive", "$reports\ReportQueue") }
        [PSCustomObject]@{ Key = 'Delivery'; Paths = @("$windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache") }
    )
}

<#
    .SYNOPSIS
        Sizes (or, with -Delete, deletes) the files of one cleanup target that were neither created
        nor changed in the last day. Links inside the folders are never followed, so nothing outside
        them can be reached. Files in use cannot be deleted and are counted as skipped.
#>
function Invoke-YatoCleanupTarget {
    param([string[]]$Paths, [switch]$Delete)

    $cutoff = (Get-Date).AddDays(-1)
    $result = [PSCustomObject]@{ Bytes = [long]0; Files = 0; Skipped = 0 }
    $folders = [System.Collections.Generic.List[System.IO.DirectoryInfo]]::new()
    $handleFile = {
        param([System.IO.FileInfo]$File)
        if ($File.CreationTime -gt $cutoff -or $File.LastWriteTime -gt $cutoff) { return }
        if ($Delete) {
            try { if ($File.IsReadOnly) { $File.IsReadOnly = $false }; $File.Delete() }
            catch { $result.Skipped++; return }
        }
        $result.Bytes += $File.Length
        $result.Files++
    }

    foreach ($path in $Paths) {
        if ([System.IO.File]::Exists($path)) { & $handleFile ([System.IO.FileInfo]::new($path)); continue }
        if (-not [System.IO.Directory]::Exists($path)) { continue }
        $stack = [System.Collections.Generic.Stack[System.IO.DirectoryInfo]]::new()
        $stack.Push([System.IO.DirectoryInfo]::new($path))
        while ($stack.Count) {
            $folder = $stack.Pop()
            try { $entries = $folder.GetFileSystemInfos() } catch { continue }
            foreach ($entry in $entries) {
                if ($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
                if ($entry -is [System.IO.DirectoryInfo]) { $stack.Push($entry); $folders.Add($entry) }
                else { & $handleFile $entry }
            }
        }
    }

    # Then the folders this emptied, deepest first; never the target folders themselves.
    if ($Delete) {
        for ($i = $folders.Count - 1; $i -ge 0; $i--) {
            $folder = $folders[$i]
            try { if ($folder.CreationTime -lt $cutoff -and -not $folder.EnumerateFileSystemInfos().GetEnumerator().MoveNext()) { $folder.Delete() } } catch { }
        }
    }
    return $result
}
