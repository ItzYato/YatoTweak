<#
    .SYNOPSIS
        Applies a single feature/debloat operation.

    .DESCRIPTION
        Handles two categories of features:
        - Registry-backed: imports the .reg file via Import-RegistryFile, then runs
        any post-import side effects (e.g., removing companion app packages).
        - Custom logic: app removal, Windows optional features, start menu
        replacement, and other special-case features. Returns $true when the
        feature completes successfully; otherwise writes a warning and returns
        $false.
#>
function Invoke-FeatureApply {
    param(
        [Parameter(Mandatory)]
        [string]$FeatureId
    )

    try {
        # Resolve feature metadata from Features.json
        $feature = $script:Features[$FeatureId]
        $applyText = Get-Translation -Key $FeatureId -Field 'ApplyText' -Section 'Features'

    # The signed-in user's DirectX string holds other graphics options too; edit it in place instead of overwriting it.
    if ($FeatureId -eq 'EnableWindowedGameOptimizations' -and -not ($script:Params.ContainsKey('User') -or $script:Params.ContainsKey('Sysprep'))) {
        Write-Host "> $applyText..."
        return (Set-DirectXGlobalSetting -Name 'SwapEffectUpgradeEnable' -Value '1')
    }

    # ---- Registry-backed features: import .reg file, then handle additional tasks ----
    if ($feature.RegistryKey) {
        if (-not (Import-RegistryFile "> $applyText..." $feature.RegistryKey)) {
            return $false
        }

        switch ($FeatureId) {
            'DisableBing' {
                # Also remove the app package for Bing search
                return (Remove-SelectedApps @('Microsoft.BingSearch'))
            }
            'DisableCopilot' {
                # Also remove the app packages for Copilot
                return (Remove-SelectedApps @('Microsoft.Copilot', 'XP9CXNGPPJ97XX'))
            }
            'DisableTelemetry' {
                # Also disable telemetry scheduled tasks
                return (Disable-TelemetryScheduledTasks)
            }
            'DisableHibernation' {
                # The registry change only takes effect after a restart; powercfg also deletes hiberfil.sys now.
                return (Set-HibernationState -Enabled $false)
            }
        }
        return $true
    }

    # ---- Custom features (no registry backing, or special handling required) ----
    switch ($FeatureId) {
        'RemoveApps' {
            Write-Host "> $applyText for $(Get-FriendlyTargetUserName)..."
            $appsList = Generate-AppsList

            if ($appsList.Count -eq 0) {
                Write-Host "No valid apps were selected for removal" -ForegroundColor Yellow
                return $true
            }

            Write-Host "$($appsList.Count) apps selected for removal"
            return (Remove-SelectedApps $appsList)
        }
        'RemoveGamingApps' {
            $appsList = @('Microsoft.GamingApp', 'Microsoft.XboxGameOverlay', 'Microsoft.XboxGamingOverlay')
            Write-Host "> $applyText..."
            return (Remove-SelectedApps $appsList)
        }
        'RemoveHPApps' {
            $appsList = @('AD2F1837.HPAIExperienceCenter', 'AD2F1837.HPJumpStarts', 'AD2F1837.HPPCHardwareDiagnosticsWindows', 'AD2F1837.HPPowerManager', 'AD2F1837.HPPrivacySettings', 'AD2F1837.HPSupportAssistant', 'AD2F1837.HPSureShieldAI', 'AD2F1837.HPSystemInformation', 'AD2F1837.HPQuickDrop', 'AD2F1837.HPWorkWell', 'AD2F1837.myHP', 'AD2F1837.HPDesktopSupportUtilities', 'AD2F1837.HPQuickTouch', 'AD2F1837.HPEasyClean', 'AD2F1837.HPConnectedMusic', 'AD2F1837.HPFileViewer', 'AD2F1837.HPRegistration', 'AD2F1837.HPWelcome', 'AD2F1837.HPConnectedPhotopoweredbySnapfish', 'AD2F1837.HPPrinterControl')
            Write-Host "> $applyText..."
            return (Remove-SelectedApps $appsList)
        }
        'ForceRemoveEdge' {
            Write-Host "> $applyText..."
            return (Invoke-ForceRemoveEdge)
        }
        'DisableWidgets' {
            Write-Host "> $applyText..."
            # Stop widgets related processes before removing the app packages to prevent potential issues
            if (-not $script:Params.ContainsKey("WhatIf")) {
                Get-Process *Widget* -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            }

            return (Remove-SelectedApps @('Microsoft.StartExperiencesApp','MicrosoftWindows.Client.WebExperience','Microsoft.WidgetsPlatformRuntime'))
        }
        'EnableWindowsSandbox' {
            Write-Host "> $applyText..."
            return (Enable-WindowsFeature "Containers-DisposableClientVM")
        }
        'HighPerformancePowerPlan' {
            Write-Host "> $applyText..."
            return (Set-YatoPowerPlan -HighPerformance $true)
        }
        'UltimatePerformancePowerPlan' {
            Write-Host "> $applyText..."
            return (Set-YatoPowerPlan -HighPerformance $true -Ultimate)
        }
        'DisableNicPowerSaving' {
            Write-Host "> $applyText..."
            return (Set-YatoNicTuning -Kind Wired -Preview:($script:Params.ContainsKey('WhatIf')))
        }
        'WifiLowLatency' {
            Write-Host "> $applyText..."
            return (Set-YatoNicTuning -Kind Wifi -Preview:($script:Params.ContainsKey('WhatIf')))
        }
        'EnableWindowsSubsystemForLinux' {
            Write-Host "> $applyText..."
            if (-not (Enable-WindowsFeature "VirtualMachinePlatform")) { return $false }
            return (Enable-WindowsFeature "Microsoft-Windows-Subsystem-Linux")
        }
        'ClearStart' {
            Write-Host "> $applyText for user $(Get-UserName)..."
            $startMenuBinFile = Get-StartMenuBinPathForUser -UserName (Get-UserName)
            if (-not [string]::IsNullOrWhiteSpace($startMenuBinFile)) {
                return (Replace-StartMenu -startMenuBinFile $startMenuBinFile)
            }
            Write-Warning "Unable to apply '$applyText': the Start menu path for user $(Get-UserName) could not be resolved."
            return $false
        }
        'ReplaceStart' {
            Write-Host "> $applyText for user $(Get-UserName)..."
            $startMenuBinFile = Get-StartMenuBinPathForUser -UserName (Get-UserName)
            if (-not [string]::IsNullOrWhiteSpace($startMenuBinFile)) {
                return (Replace-StartMenu -startMenuBinFile $startMenuBinFile -startMenuTemplate $script:Params.Item("ReplaceStart"))
            }
            Write-Warning "Unable to apply '$applyText': the Start menu path for user $(Get-UserName) could not be resolved."
            return $false
        }
        'ClearStartAllUsers' {
            return (Replace-StartMenuForAllUsers)
        }
        'ReplaceStartAllUsers' {
            return (Replace-StartMenuForAllUsers -startMenuTemplate $script:Params.Item("ReplaceStartAllUsers"))
        }
        'DisableStoreSearchSuggestions' {
            if ($script:Params.ContainsKey("Sysprep")) {
                Write-Host "> Disabling Microsoft Store search suggestions in the start menu for all users..."
                return (Set-StoreSearchSuggestionsDisabledForAllUsers)
            }

            Write-Host "> Disabling Microsoft Store search suggestions for user $(Get-UserName)..."
            $storeDb = Get-StoreAppsDatabasePathForUser -UserName (Get-UserName)
            if ($storeDb) {
                return (Set-StoreSearchSuggestionsDisabled -StoreAppsDatabase $storeDb)
            }
            Write-Warning "Unable to disable Microsoft Store search suggestions because the Store database for user $(Get-UserName) could not be resolved."
            return $false
        }
    }
    }
    catch {
        Write-Warning "Failed to apply '$applyText': $($_.Exception.Message)"
        return $false
    }

    Write-Warning "Unknown feature '$FeatureId' could not be applied."
    return $false
}


<#
    .SYNOPSIS
        Undoes a single feature.

    .DESCRIPTION
        Handles registry-backed undo imports and custom undo logic. Returns
        $true when the requested undo succeeds; otherwise writes a warning and
        returns $false.
#>
function Invoke-FeatureUndo {
    param(
        [Parameter(Mandatory)]
        [string]$FeatureId
    )

    $feature = if ($script:Features.ContainsKey($FeatureId)) { $script:Features[$FeatureId] } else { $null }
    if (-not $feature) {
        Write-Warning "Unknown feature '$FeatureId' could not be undone."
        return $false
    }

    $undoText = Get-Translation -Key $FeatureId -Field 'ApplyUndoText' -Section 'Features'

    try {
        if ($FeatureId -eq 'EnableWindowedGameOptimizations' -and -not ($script:Params.ContainsKey('User') -or $script:Params.ContainsKey('Sysprep'))) {
            Write-Host "> $undoText..."
            return (Set-DirectXGlobalSetting -Name 'SwapEffectUpgradeEnable' -Value '0')
        }

        # ---- Registry-backed features: import undo data, then handle additional tasks ----
        if ($feature.RegistryUndoKey) {
            if (-not (Import-RegistryFile "> $undoText" (Resolve-UndoRegFilePath $feature.RegistryUndoKey))) {
                return $false
            }

            switch ($FeatureId) {
                'DisableTelemetry' {
                    # Also re-enable telemetry scheduled tasks.
                    return (Enable-TelemetryScheduledTasks)
                }
                'DisableHibernation' {
                    return (Set-HibernationState -Enabled $true)
                }
            }

            return $true
        }

        # ---- Custom undo features (no registry backing) ----
        switch ($FeatureId) {
            'DisableStoreSearchSuggestions' {
                if ($script:Params.ContainsKey('Sysprep')) {
                    Write-Host "> Re-enabling Microsoft Store search suggestions in the start menu for all users..."
                    return (Set-StoreSearchSuggestionsEnabledForAllUsers)
                }

                Write-Host "> Re-enabling Microsoft Store search suggestions for user $(Get-UserName)..."
                $storeDb = Get-StoreAppsDatabasePathForUser -UserName (Get-UserName)
                if ($storeDb) {
                    return (Set-StoreSearchSuggestionsEnabled -StoreAppsDatabase $storeDb)
                }
                Write-Warning "Unable to re-enable Microsoft Store search suggestions because the Store database for user $(Get-UserName) could not be resolved."
                return $false
            }
            'EnableWindowsSandbox' {
                Write-Host "> $undoText..."
                return (Disable-WindowsFeature 'Containers-DisposableClientVM')
            }
            'HighPerformancePowerPlan' {
                Write-Host "> $undoText..."
                return (Set-YatoPowerPlan -HighPerformance $false)
            }
            'UltimatePerformancePowerPlan' {
                Write-Host "> $undoText..."
                return (Set-YatoPowerPlan -HighPerformance $false -Ultimate)
            }
            'DisableNicPowerSaving' {
                Write-Host "> $undoText..."
                return (Set-YatoNicTuning -Kind Wired -Undo -Preview:($script:Params.ContainsKey('WhatIf')))
            }
            'WifiLowLatency' {
                Write-Host "> $undoText..."
                return (Set-YatoNicTuning -Kind Wifi -Undo -Preview:($script:Params.ContainsKey('WhatIf')))
            }
            'EnableWindowsSubsystemForLinux' {
                Write-Host "> $undoText..."
                if (-not (Disable-WindowsFeature 'Microsoft-Windows-Subsystem-Linux')) { return $false }
                return (Disable-WindowsFeature 'VirtualMachinePlatform')
            }
        }
    }

    catch {
        Write-Warning "Failed to undo '$undoText': $($_.Exception.Message)"
        return $false
    }

    Write-Warning "Feature '$FeatureId' does not support undo."
    return $false
}


<#
    .SYNOPSIS
        Resolves the path of an undo .reg file relative to $script:RegfilesPath.

    .DESCRIPTION
        Checks the Undo/ subfolder first, then falls back to the root Regfiles/
        folder. This allows undo files to be organized separately from apply files.
#>
function Resolve-UndoRegFilePath {
    param([string]$FileName)

    $undoSubPath = Join-Path 'Undo' $FileName
    if (Test-Path (Join-Path $script:RegfilesPath $undoSubPath)) {
        return $undoSubPath
    }
    return $FileName
}


<#
.SYNOPSIS
    Applies a list of features, reporting progress for each.

.DESCRIPTION
    Iterates through the provided feature IDs and calls Invoke-FeatureApply
    for each. Handles progress callbacks (GUI mode) and cancellation checks.
    This is called by Invoke-AllChanges during the apply phase.
#>
function Invoke-ApplyFeatures {
    param(
        [Parameter(Mandatory)]
        [string[]]$FeatureIds,
        [Parameter(Mandatory)]
        [int]$StartStep,
        [Parameter(Mandatory)]
        [int]$TotalSteps
    )

    if ($FeatureIds.Count -eq 0) { return }

    $step = $StartStep
    foreach ($featureId in $FeatureIds) {
        if ($script:CancelRequested) { return }

        # Resolve display name for the progress indicator
        $displayName = Get-Translation -Key $featureId -Field 'ApplyText' -Section 'Features'

        if ($script:ApplyProgressCallback) {
            & $script:ApplyProgressCallback $step $TotalSteps $displayName
        }

        # Compare app-removal failure counts so a feature that only fails due to
        # app removal isn't also double-reported as a feature failure.
        $appRemovalFailuresBefore = $script:AppRemovalFailures
        if ((-not (Invoke-FeatureApply -FeatureId $featureId)) -and ($script:AppRemovalFailures -eq $appRemovalFailuresBefore)) {
            $script:FeatureFailures++
        }
        Write-Host ""
        $step++
    }
}


<#
    .SYNOPSIS
        Undoes a list of features, reporting progress for each.

    .DESCRIPTION
    Iterates through the provided feature IDs and delegates each to
    Invoke-FeatureUndo, which handles registry-backed and custom undo logic.
        This is called by Invoke-AllChanges during the undo phase.
#>
function Invoke-UndoFeatures {
    param(
        [Parameter(Mandatory)]
        [string[]]$FeatureIds,
        [Parameter(Mandatory)]
        [int]$StartStep,
        [Parameter(Mandatory)]
        [int]$TotalSteps
    )

    if ($FeatureIds.Count -eq 0) { return }

    $step = $StartStep
    foreach ($featureId in $FeatureIds) {
        if ($script:CancelRequested) { return }

        $undoText = Get-Translation -Key $featureId -Field 'ApplyUndoText' -Section 'Features'

        if ($script:ApplyProgressCallback) {
            & $script:ApplyProgressCallback $step $TotalSteps $undoText
        }

        if (-not (Invoke-FeatureUndo -FeatureId $featureId)) {
            $script:FeatureFailures++
        }
        Write-Host ""
        $step++
    }
}


<#
    .SYNOPSIS
        Main orchestrator: applies and undoes all selected features.

    .DESCRIPTION
        Sequenced in four phases:
        1. Registry backup (skipped when SkipRegistryBackup is present)
        2. System restore point (skipped when CreateRestorePoint is absent)
        3. Apply phase - applies all selected features via Invoke-ApplyFeatures
        4. Undo phase - undoes selected features via Invoke-UndoFeatures

        Progress is reported through $script:ApplyProgressCallback when set
        (used by the GUI modal). Cancellation is checked between each step.
#>
function Invoke-AllChanges {
    if ($script:CancelRequested) { return }

    # Guard: prevent running as SYSTEM account without explicit target user
    $isSystem = Test-RunningAsSystem
    if ($isSystem -and -not $script:Params.ContainsKey("User") -and -not $script:Params.ContainsKey("Sysprep")) {
        throw "YatoTweak is running as the SYSTEM account. Use the '-User' or '-Sysprep' parameter to target a specific user."
    }

    $script:AppRemovalFailures = 0
    $script:FeatureFailures = 0
    $script:AppRemovalVerificationUnavailable = $false
    $script:WingetDeferredRemovals = @{}

    # ---- Gather work items ----
    $applyIds = @()
    foreach ($key in $script:Params.Keys) {
        if ($script:ControlParams -contains $key) { continue }
        if ($key -eq 'Apps') { continue }
        if ($key -eq 'CreateRestorePoint') { continue }
        $applyIds += $key
    }
    $undoIds = @($script:UndoParams.Keys)

    # Features passed as switches are not filtered by the GUI or the config import, so skip the ones this Windows build does not support
    $currentBuild = Get-CurrentWindowsBuild
    $unsupportedIds = @($applyIds | Where-Object { -not (Test-FeatureSupportedOnBuild -Feature $script:Features[$_] -Build $currentBuild) })
    foreach ($id in $unsupportedIds) {
        $feature = $script:Features[$id]
        $range = @()
        if ($feature.MinVersion) { $range += "build $($feature.MinVersion) or newer" }
        if ($feature.MaxVersion) { $range += "build $($feature.MaxVersion) or older" }
        Write-Warning "Skipping ${id}: it is only supported on Windows $($range -join ' and '), this system runs build $currentBuild."

        # Also drop it from the parameters, so that later steps (such as the reboot advice) only see what was applied
        [void]$script:Params.Remove($id)
    }
    $applyIds = @($applyIds | Where-Object { $unsupportedIds -notcontains $_ })

    # ---- Determine if registry backup is needed ----
    $needsBackup = $false
    foreach ($id in $applyIds) {
        $f = $script:Features[$id]
        if ($f -and -not [string]::IsNullOrWhiteSpace([string]$f.RegistryKey)) {
            $needsBackup = $true
            break
        }
    }
    if (-not $needsBackup) {
        foreach ($id in $undoIds) {
            $f = if ($script:Features.ContainsKey($id)) { $script:Features[$id] } else { $null }
            if ($f -and $f.RegistryUndoKey) { $needsBackup = $true; break }
        }
    }

    # ---- Calculate total progress steps ----
    $totalSteps = $applyIds.Count + $undoIds.Count
    if ($needsBackup -and -not $script:Params.ContainsKey('SkipRegistryBackup')) { $totalSteps++ }
    if ($script:Params.ContainsKey("CreateRestorePoint")) { $totalSteps++ }
    $step = 0

    # ================================================================
    # Phase 1: Registry backup
    # ================================================================
    if ($needsBackup -and -not $script:Params.ContainsKey('SkipRegistryBackup')) {
        if ($script:CancelRequested) { return }
        $step++
        if ($script:ApplyProgressCallback) {
            & $script:ApplyProgressCallback $step $totalSteps (Get-Translation -Key 'ApplyCreatingRegistryBackup')
        }

        if ($script:Params.ContainsKey("WhatIf")) {
            Write-Host "[WhatIf] Create registry backup" -ForegroundColor Cyan
        }
        else {
            Write-Host "> Creating registry backup..."
            try {
                $undoSyntheticFeatures = @($undoIds | ForEach-Object {
                    $f = if ($script:Features.ContainsKey($_)) { $script:Features[$_] } else { $null }
                    if ($f -and $f.RegistryUndoKey) {
                        [PSCustomObject]@{ FeatureId = $_; RegistryKey = (Resolve-UndoRegFilePath $f.RegistryUndoKey) }
                    }
                } | Where-Object { $_ })
                New-RegistrySettingsBackup -ActionableKeys $applyIds -ExtraFeatures $undoSyntheticFeatures | Out-Null
            }
            catch {
                throw "Registry backup failed before applying changes. $($_.Exception.Message)"
            }
        }
    }

    # ================================================================
    # Phase 2: System restore point
    # ================================================================
    if ($script:Params.ContainsKey("CreateRestorePoint")) {
        if ($script:CancelRequested) { return }
        $step++
        if ($script:ApplyProgressCallback) {
            & $script:ApplyProgressCallback $step $totalSteps (Get-Translation -Key 'ApplyCreatingRestorePoint')
        }
        if ($script:Params.ContainsKey("WhatIf")) {
            Write-Host "[WhatIf] Create system restore point" -ForegroundColor Cyan
            Write-Host ""
        }
        else {
            Write-Host "> Creating a system restore point..."
            $restorePointSucceeded = Invoke-SystemRestorePoint
            if (-not $restorePointSucceeded) {
                if ($script:CancelRequested) { return }
                $script:FeatureFailures++
            }
            Write-Host ""
        }
    }

    # ================================================================
    # Phase 3: Apply features
    # ================================================================
    if ($applyIds.Count -gt 0) {
        Invoke-ApplyFeatures -FeatureIds $applyIds -StartStep ($step + 1) -TotalSteps $totalSteps
        $step += $applyIds.Count
    }

    if ($script:CancelRequested) { return }

    # ================================================================
    # Phase 4: Undo features
    # ================================================================
    if ($undoIds.Count -gt 0) {
        Invoke-UndoFeatures -FeatureIds $undoIds -StartStep ($step + 1) -TotalSteps $totalSteps
        $step += $undoIds.Count
    }

    # ================================================================
    # Final: Report failures
    # ================================================================
    if ($script:AppRemovalFailures -gt 0) {
        Write-Host ""
        Write-Warning "$($script:AppRemovalFailures) app removal(s) failed. See output above for details."
    }

    if ($script:FeatureFailures -gt 0) {
        Write-Host ""
        Write-Warning "$($script:FeatureFailures) feature change(s) failed. See output above for details."
    }

    if ($script:AppRemovalVerificationUnavailable) {
        Write-Host ""
        Write-Warning "Unable to verify if all apps were uninstalled successfully."
    }

}

<#
    .SYNOPSIS
        Tests whether YatoTweak is running under the SYSTEM account.

    .DESCRIPTION
        Compares the current Windows identity's security identifier (SID) with
        the well-known Local System SID (S-1-5-18).

    .OUTPUTS
        System.Boolean
        Returns $true when the current process runs as SYSTEM; otherwise, $false.
#>
function Test-RunningAsSystem {
    return ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -eq 'S-1-5-18')
}


<#
    .SYNOPSIS
        Turns hibernation on or off with powercfg, so hiberfil.sys is created or deleted right away.
#>
function Set-HibernationState {
    param([Parameter(Mandatory)][bool]$Enabled)

    $state = if ($Enabled) { 'on' } else { 'off' }
    if ($script:Params.ContainsKey('WhatIf')) {
        Write-Host "[WhatIf] powercfg /hibernate $state" -ForegroundColor Cyan
        return $true
    }

    & powercfg.exe /hibernate $state 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "powercfg could not turn hibernation $state (exit code $LASTEXITCODE)."
        return $false
    }
    return $true
}


# Sets one Name=Value pair inside a "A=1;B=2;" DirectX settings string and keeps the other pairs in order.
function Merge-DirectXSettingString {
    param(
        [string]$Current,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Value
    )
    $pairs = [ordered]@{}
    foreach ($part in ([string]$Current -split ';')) {
        if ($part -match '^\s*([^=]+?)\s*=(.*)$') { $pairs[$Matches[1]] = $Matches[2] }
    }
    $pairs[$Name] = $Value
    return (($pairs.Keys | ForEach-Object { "$_=$($pairs[$_])" }) -join ';') + ';'
}

function Set-DirectXGlobalSetting {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Value
    )
    $path = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    $current = (Get-ItemProperty -LiteralPath $path -Name 'DirectXUserGlobalSettings' -ErrorAction SilentlyContinue).DirectXUserGlobalSettings
    $text = Merge-DirectXSettingString -Current $current -Name $Name -Value $Value
    if ($script:Params.ContainsKey('WhatIf')) { Write-Host "[WhatIf] DirectXUserGlobalSettings = $text" -ForegroundColor Cyan; return $true }
    if (-not (Test-Path -LiteralPath $path)) { New-Item -Path $path -Force | Out-Null }
    New-ItemProperty -LiteralPath $path -Name 'DirectXUserGlobalSettings' -Value $text -PropertyType String -Force -ErrorAction Stop | Out-Null
    return $true
}

function Set-YatoPowerPlan {
    param([Parameter(Mandatory)][bool]$HighPerformance, [switch]$Ultimate)
    $scheme = if ($HighPerformance) { 'SCHEME_MIN' } else { 'SCHEME_BALANCED' }
    $template = 'e9a42b02-d5df-448d-aa00-03f14749eb61'  # Ultimate Performance, hidden by Windows on most PCs
    $ourCopy = '5a7f0c1e-9b3d-4e62-8f1a-7a70d0e1a7e5'   # fixed id of the copy YatoTweak makes, so undo removes only that one
    if ($HighPerformance) {
        # Dual-chiplet X3D Ryzen parks its non-cache cores only on the Balanced plan, so High performance costs FPS there.
        $cpu = [string](Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1).Name
        if ($cpu -match '(79|99)[05]0X3D') {
            Write-Host "Skipped: games run best on the Balanced power plan with $($cpu.Trim())." -ForegroundColor Yellow
            return $true
        }
    }
    if ($Ultimate -and $HighPerformance) {
        # Use a copy that is already listed under the plan's name (in the Windows language), else make one.
        $name = [regex]::Match([string](& powercfg.exe /query $template 2>$null | Select-Object -First 1), '\((.+)\)').Groups[1].Value
        $listed = if ($name) { [regex]::Match(((& powercfg.exe /list) -join "`n"), "([0-9a-fA-F-]{36})\s+\($([regex]::Escape($name))\)").Groups[1].Value }
        if ($listed) { $scheme = $listed }
        else {
            $scheme = $ourCopy
            if ($script:Params.ContainsKey('WhatIf')) { Write-Host "[WhatIf] powercfg /duplicatescheme $template $ourCopy" -ForegroundColor Cyan }
            else {
                & powercfg.exe /duplicatescheme $template $ourCopy 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { Write-Warning "This PC does not offer the Ultimate performance plan (powercfg exit code $LASTEXITCODE)."; return $false }
            }
        }
    }
    if ($script:Params.ContainsKey('WhatIf')) { Write-Host "[WhatIf] powercfg /setactive $scheme" -ForegroundColor Cyan; return $true }
    & powercfg.exe /setactive $scheme 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Warning "This PC does not offer that power plan (powercfg exit code $LASTEXITCODE)."; return $false }
    # Undo removes YatoTweak's copy only; a plan the user made stays. No copy is fine.
    if ($Ultimate -and -not $HighPerformance) { & powercfg.exe /delete $ourCopy 2>&1 | Out-Null }
    return $true
}
