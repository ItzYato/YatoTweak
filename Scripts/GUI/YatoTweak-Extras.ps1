<#
    .SYNOPSIS
        YatoTweak additions: full settings backup on demand, the home backup hint,
        and the facts for the heavy motherboard or graphics card software row of the PC check.
#>

# Apps that Gaming Mode never removes, even though Default Mode does.
$script:GamingModeKeptApps = 'Xbox|Gaming|StickyNotes|Todos|WindowsAlarms|SoundRecorder|QuickAssist'

<#
    .SYNOPSIS
        Lists saved registry backups, newest first.
#>
function Get-YatoBackupFiles {
    if (-not (Test-Path -LiteralPath $script:RegistryBackupsPath)) { return @() }
    return @(Get-ChildItem -LiteralPath $script:RegistryBackupsPath -Filter '*.json' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending)
}

<#
    .SYNOPSIS
        Shows how many backups exist on the home page.
#>
function Update-HomeBackupHint {
    param([System.Windows.Window]$Window)

    $hint = $Window.FindName('HomeBackupHint')
    if (-not $hint) { return }
    $backups = Get-YatoBackupFiles
    if ($backups.Count -eq 0) {
        $hint.Text = Get-Translation -Key 'HomeBackupHintNone'
    }
    else {
        $hint.Text = Get-Translation -Key 'HomeBackupHintCount' -FormatArgs @($backups.Count, $backups[0].LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
    }
}

<#
    .SYNOPSIS
        Saves the current state of every registry setting YatoTweak can change, without changing anything,
        to a file the user picks (the Backups folder is offered first).
#>
function Invoke-SaveSettingsBackup {
    param([System.Windows.Window]$Owner)

    # A backup only reads the registry, so it is written even in -WhatIf mode; otherwise the message would lie.
    $WhatIfPreference = $false
    try {
        $dialog = [Microsoft.Win32.SaveFileDialog]::new()
        $dialog.Title = Get-Translation -Key 'BackupSaveDialogTitle'
        $dialog.Filter = 'YatoTweak backup (*.json)|*.json'
        $dialog.DefaultExt = '.json'
        $dialog.FileName = 'YatoTweak-RegistryBackup-{0}.json' -f (Get-Date -Format 'yyyyMMdd_HHmmss')
        if (Test-Path -LiteralPath $script:RegistryBackupsPath) { $dialog.InitialDirectory = $script:RegistryBackupsPath }
        if ($dialog.ShowDialog($Owner) -ne $true) { return }

        $build = Get-CurrentWindowsBuild
        $featureIds = @($script:Features.Values |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.RegistryKey) -and (Test-FeatureSupportedOnBuild -Feature $_ -Build $build) } |
            ForEach-Object { [string]$_.FeatureId })

        $path = New-RegistrySettingsBackup -ActionableKeys $featureIds -FilePath $dialog.FileName
        if (-not $path) { throw 'No registry settings were found to back up.' }

        Show-MessageBox -Owner $Owner -Title (Get-Translation -Key 'BackupSavedTitle') -Message (Get-Translation -Key 'BackupSavedMessage' -FormatArgs @($path)) -Icon 'Success' | Out-Null
    }
    catch {
        Write-Warning "Saving the settings backup failed: $($_.Exception.Message)"
        Show-MessageBox -Owner $Owner -Title (Get-Translation -Key 'BackupSaveFailedTitle') -Message (Get-Translation -Key 'BackupSaveFailedMessage' -FormatArgs @($_.Exception.Message)) -Icon 'Error' | Out-Null
    }
}

<#
    .SYNOPSIS
        Finds motherboard and graphics card vendor suites, and whether they match the hardware in this PC.
    .OUTPUTS
        PSCustomObject with Board, GpuVendors and Findings (Vendor, Names, Matches).
#>
function Get-YatoOemSoftwareFindings {
    $normalize = {
        param([string]$Name)
        switch -Regex ($Name) {
            'Micro-Star|^MSI' { return 'MSI' }
            'ASUS'            { return 'ASUS' }
            'Gigabyte'        { return 'Gigabyte' }
            'ASRock'          { return 'ASRock' }
        }
        return $null
    }
    # PCI subsystem vendor IDs of board partners that make graphics cards
    $subsystemVendors = @{ '1462' = 'MSI'; '1043' = 'ASUS'; '1458' = 'Gigabyte'; '1849' = 'ASRock' }

    $board = [string](Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue | Select-Object -First 1).Manufacturer
    $gpuVendors = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object {
        if ([string]$_.PNPDeviceID -match 'SUBSYS_[0-9A-F]{4}([0-9A-F]{4})') { $subsystemVendors[$Matches[1]] }
    } | Where-Object { $_ } | Sort-Object -Unique)

    $ownVendors = @(@(& $normalize $board) + $gpuVendors | Where-Object { $_ } | Sort-Object -Unique)

    $installed = @(
        Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                               'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
                               'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
            ForEach-Object { [string]$_.DisplayName }
        Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.Name }
    ) | Where-Object { $_ } | Sort-Object -Unique

    $suites = @(
        @{ Vendor = 'MSI';      Pattern = 'MSI Center|Dragon Center|Mystic Light|MSI SDK|MICRO-STAR' }
        @{ Vendor = 'ASUS';     Pattern = 'Armoury Crate|ArmouryCrate|AURA Service|AI Suite|ASUS Framework' }
        @{ Vendor = 'Gigabyte'; Pattern = 'GIGABYTE Control Center|RGB Fusion|GIGABYTE App Center' }
        @{ Vendor = 'ASRock';   Pattern = 'Polychrome|ASRock Motherboard Utility|A-Tuning' }
    )

    $findings = foreach ($suite in $suites) {
        $names = @($installed | Where-Object { $_ -match $suite.Pattern })
        if ($names.Count -gt 0) {
            [PSCustomObject]@{ Vendor = $suite.Vendor; Names = $names; Matches = ($ownVendors -contains $suite.Vendor) }
        }
    }

    return [PSCustomObject]@{
        Board      = if ($board) { $board } else { '?' }
        GpuVendors = if ($gpuVendors.Count) { $gpuVendors -join ', ' } else { '?' }
        Findings   = @($findings)
    }
}
