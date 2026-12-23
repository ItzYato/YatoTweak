<#
    .SYNOPSIS
        Saves active feature settings, excluding control parameters, unless running in WhatIf mode.
#>
function Save-Settings {
    if ($script:Params.ContainsKey("WhatIf")) {
        Write-Host "[WhatIf] Save settings to LastUsedSettings.json" -ForegroundColor Cyan
        return
    }

    $settings = @{
        "Version" = "1.0"
        "Settings" = @()
    }
    
    foreach ($param in $script:Params.Keys) {
        if ($script:ControlParams -notcontains $param -and $script:Features.ContainsKey($param)) {
            $value = $script:Params[$param]

            $settings.Settings += @{
                "Name" = $param
                "Value" = $value
            }
        }
    }

    # Before LastUsedSettings.json is replaced: the first run after an update seeds the list from it.
    Update-AppliedTweaks

    if (-not (Save-ToFile -Config $settings -FilePath $script:SavedSettingsFilePath)) {
        Write-Output ""
        Write-Host "Error: Failed to save settings to LastUsedSettings.json file" -ForegroundColor Red
    }
}

<#
    .SYNOPSIS
        Keeps AppliedTweaks.json: every tweak applied so far (LastUsedSettings.json holds only the
        last run), minus the ones undone or replaced by another choice of the same group.
#>
function Update-AppliedTweaks {
    $applied = [ordered]@{}
    $sourcePath = if (Test-Path $script:AppliedTweaksFilePath) { $script:AppliedTweaksFilePath } else { $script:SavedSettingsFilePath }
    $saved = Import-JsonFile -filePath $sourcePath -expectedVersion '1.0' -optionalFile
    foreach ($setting in @($saved.Settings)) { if ($setting.Name -and $setting.Value -eq $true) { $applied[[string]$setting.Name] = $true } }

    $groups = @((Import-JsonFile -filePath $script:FeaturesFilePath -expectedVersion '1.0').UiGroups)
    foreach ($param in $script:Params.Keys) {
        if ($script:ControlParams -contains $param -or -not $script:Features.ContainsKey($param) -or $script:Params[$param] -ne $true) { continue }
        foreach ($group in $groups) {
            $groupIds = @($group.Values | ForEach-Object { $_.FeatureIds })
            if ($groupIds -contains $param) { foreach ($id in $groupIds) { $applied.Remove($id) } }
        }
        $applied[$param] = $true
    }
    foreach ($id in @($script:UndoParams.Keys)) { $applied.Remove([string]$id) }

    $config = @{ Version = '1.0'; Settings = @($applied.Keys | ForEach-Object { @{ Name = $_; Value = $true } }) }
    if (-not (Save-ToFile -Config $config -FilePath $script:AppliedTweaksFilePath)) {
        Write-Host "Error: Failed to save AppliedTweaks.json file" -ForegroundColor Red
    }
}
