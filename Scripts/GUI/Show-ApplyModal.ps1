<#
    .SYNOPSIS
        Displays the modal progress window while selected changes are applied.

    .PARAMETER Owner
        The optional window that owns the modal and its overlay.

    .PARAMETER InvokeRestartExplorer
        Indicates whether the modal should run the Explorer-restart flow after applying changes.
#>
function Show-ApplyModal {
    param (
        [Parameter(Mandatory=$false)]
        [System.Windows.Window]$Owner = $null,
        [Parameter(Mandatory=$false)]
        [bool]$InvokeRestartExplorer = $false
    )
    
    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase | Out-Null
    
    $usesDarkMode = Get-AppUsesDarkMode
    
    # Determine owner window
    $ownerWindow = if ($Owner) { $Owner } else { $script:GuiWindow }
    
    # Show overlay if owner window exists
    $overlay = $null
    if ($ownerWindow) {
        try {
            $overlay = $ownerWindow.FindName('ModalOverlay')
            if ($overlay) {
                $ownerWindow.Dispatcher.Invoke([action]{ $overlay.Visibility = 'Visible' })
            }
        }
        catch { }
    }
    
    # Load XAML from file
    $xaml = Get-Content -Path $script:ApplyChangesWindowSchema -Raw
    $xaml = ConvertTo-LocalizedXaml -Xaml $xaml
    $reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($xaml))
    try {
        $applyWindow = [System.Windows.Markup.XamlReader]::Load($reader)
    }
    finally {
        $reader.Close()
    }
    
    # Set owner to owner window if it exists
    if ($ownerWindow) {
        try {
            $applyWindow.Owner = $ownerWindow
        }
        catch { }
    }
    
    # Apply theme resources
    Set-WindowThemeResources -window $applyWindow -usesDarkMode $usesDarkMode
    
    # Get UI elements
    $script:ApplyInProgressPanel = $applyWindow.FindName('ApplyInProgressPanel')
    $script:ApplyCompletionPanel = $applyWindow.FindName('ApplyCompletionPanel')
    $script:ApplyStepCounterEl = $applyWindow.FindName('ApplyStepCounter')
    $script:ApplyPercentEl = $applyWindow.FindName('ApplyPercent')
    $script:ApplyCompletionTitleEl = $applyWindow.FindName('ApplyCompletionTitle')
    $script:ApplyCompletionMessageEl = $applyWindow.FindName('ApplyCompletionMessage')
    $script:ApplyCompletionIconEl = $applyWindow.FindName('ApplyCompletionIcon')
    $applyRebootPanel = $applyWindow.FindName('ApplyRebootPanel')
    $applyRebootList = $applyWindow.FindName('ApplyRebootList')
    $applyCloseBtn = $applyWindow.FindName('ApplyCloseBtn')
    $applyCancelBtn = $applyWindow.FindName('ApplyCancelBtn')
    $script:ApplyStepScrollEl = $applyWindow.FindName('ApplyStepScroll')
    $script:ApplyStepListEl = $applyWindow.FindName('ApplyStepList')
    $script:ApplyStepsLeftEl = $applyWindow.FindName('ApplyStepsLeft')
    $script:ApplyProgressBarEl = $applyWindow.FindName('ApplyProgressBar')
    $script:ApplyRunningStep = $null
    $script:ApplyCurrentStep = 0
    $script:ApplyTotalSteps = 0
    $script:ApplyFailuresSeen = 0
    $script:ApplyGoodSteps = 0
    $script:ApplyBadSteps = 0
    $script:ApplyStopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    # Initialize in-progress state
    $script:ApplyInProgressPanel.Visibility = 'Visible'
    $script:ApplyCompletionPanel.Visibility = 'Collapsed'
    $script:ApplyStepCounterEl.Text = Get-Translation -Key 'ApplyPreparing'
    $script:ApplyModalInErrorState = $false

    # Set up progress callback for Invoke-AllChanges
    $script:ApplyProgressCallback = {
        param($currentStep, $totalSteps, $stepName)
        $script:ApplyCurrentStep = [int]$currentStep
        $script:ApplyTotalSteps = [int]$totalSteps
        Add-ApplyStepRow -Text $stepName -Index $currentStep -Total $totalSteps
        $script:ApplyStepCounterEl.Text = Get-Translation -Key 'ApplyStepCounter' -FormatArgs @($currentStep, $totalSteps)
        # Show progress at the start of each step (0% at step 1)
        Set-ApplyProgress $(if ($totalSteps -gt 0) { (($currentStep - 1) / $totalSteps) * 100 } else { 0 })
        # Process pending window messages to keep UI responsive
        Invoke-DoEvents
    }

    # Sub-step callback shows the sub-step on the running step's card and moves the progress within the step
    $script:ApplySubStepCallback = {
        param($subStepName, $subIndex, $subCount)
        if ($script:ApplyRunningStep) {
            $script:ApplyRunningStep.Sub.Text = $subStepName
            $script:ApplyRunningStep.Sub.Visibility = 'Visible'
        }
        $totalSteps = $script:ApplyTotalSteps
        if ($totalSteps -gt 0 -and $subCount -gt 0) {
            Set-ApplyProgress (((($script:ApplyCurrentStep - 1) + $subIndex / $subCount) / $totalSteps) * 100)
        }
        Invoke-DoEvents
    }
    
    # Run changes in background to keep UI responsive
    $applyWindow.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{
        try {
            Invoke-AllChanges
            Complete-ApplyStepRow

            $failureCount = [int]$script:FeatureFailures + [int]$script:AppRemovalFailures
            $appRemovalVerificationUnavailable = [bool]$script:AppRemovalVerificationUnavailable
            
            # Restart explorer if requested
            if ($InvokeRestartExplorer -and -not $script:CancelRequested) {
                Invoke-RestartExplorer
                
                # Wait for Explorer to finish relaunching, then reclaim focus.
                Start-Sleep -Milliseconds 800
                $applyWindow.Dispatcher.Invoke([action]{
                    $applyWindow.Activate()
                })
            }
            
            Write-Host ""
            
            # Show completion state
            $script:ApplyInProgressPanel.Visibility = 'Collapsed'
            $script:ApplyCompletionPanel.Visibility = 'Visible'
            
            if ($script:CancelRequested) {
                Write-Warning "Script execution was cancelled by the user. Any remaining changes were not applied."

                $script:ApplyCompletionIconEl.Text = [char]0xE7BA
                $script:ApplyCompletionIconEl.Foreground = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.ColorConverter]::ConvertFromString("#e8912d"))
                $script:ApplyCompletionTitleEl.Text = Get-Translation -Key 'ApplyCompletionTitleCancelled'
                $script:ApplyCompletionMessageEl.Text = Get-Translation -Key 'ApplyCompletionMessageCancelled'
            } elseif ($failureCount -gt 0 -or $appRemovalVerificationUnavailable) {
                if ($failureCount -gt 0) {
                    Write-Host "Script completed with $failureCount error(s)."
                }

                $script:ApplyCompletionIconEl.Text = [char]0xE7BA
                $script:ApplyCompletionIconEl.Foreground = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.ColorConverter]::ConvertFromString("#e8912d"))
                if ($failureCount -eq 0 -and $appRemovalVerificationUnavailable) {
                    $script:ApplyCompletionTitleEl.Text = Get-Translation -Key 'ApplyCompletionTitleSuccess'
                    $script:ApplyCompletionMessageEl.Text = Get-Translation -Key 'ApplyCompletionMessageVerificationUnavailable'
                }
                else {
                    $script:ApplyCompletionTitleEl.Text = Get-Translation -Key 'ApplyCompletionTitleErrors'
                    # Count failed steps (as marked red in the list), not every failed sub-action.
                    $shownFailures = $(if ($script:ApplyBadSteps) { $script:ApplyBadSteps } else { $failureCount })
                    $script:ApplyCompletionMessageEl.Text = Get-Translation -Key 'ApplyCompletionMessageFailures' -Count $shownFailures -FormatArgs @($shownFailures)
                }
            } else {
                Write-Host "All changes have been applied successfully!"

                $script:ApplyCompletionTitleEl.Text = Get-Translation -Key 'ApplyCompletionTitleSuccess'

                # Show completion message with reboot instructions if any applied features require reboot
                if ($InvokeRestartExplorer) {
                    $rebootFeatures = Get-RebootFeatureLabels

                    if ($rebootFeatures.Count -gt 0) {
                        foreach ($featureName in $rebootFeatures) {
                            $tb = [System.Windows.Controls.TextBlock]::new()
                            $tb.Text = "$([char]0x2022) $featureName"
                            $tb.FontSize = 12
                            $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "AppFgColor")
                            $tb.Opacity = 0.85
                            $tb.Margin = [System.Windows.Thickness]::new(0, 2, 0, 0)
                            $applyRebootList.Children.Add($tb) | Out-Null
                        }
                        $applyRebootPanel.Visibility = 'Visible'
                    }
                    else {
                        $script:ApplyCompletionMessageEl.Text = Get-Translation -Key 'ApplyCompletionMessageReady'
                    }
                }
            }
            if ($script:WingetDeferredRemovals -and $script:WingetDeferredRemovals.Count -gt 0) {
                foreach ($appName in @(Get-DeferredAppRemovalLabels)) {
                    $tb = [System.Windows.Controls.TextBlock]::new()
                    $label = Get-Translation -Key 'ApplyRebootRequiredWingetDeferred' -FormatArgs @($appName)
                    $tb.Text = "$([char]0x2022) $label"
                    $tb.FontSize = 12
                    $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "AppFgColor")
                    $tb.Opacity = 0.85
                    $tb.Margin = [System.Windows.Thickness]::new(0, 2, 0, 0)
                    $applyRebootList.Children.Add($tb) | Out-Null
                }
                $applyRebootPanel.Visibility = 'Visible'
            }

            $applyWindow.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Render, [action]{})
        }
        catch {
            Write-Host "Error: $($_.Exception.Message)"
            Complete-ApplyStepRow -Failed
            $script:ApplyInProgressPanel.Visibility = 'Collapsed'
            $script:ApplyCompletionPanel.Visibility = 'Visible'
            $script:ApplyCompletionIconEl.Text = [char]0xEA39
            $script:ApplyCompletionIconEl.Foreground = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.ColorConverter]::ConvertFromString("#c42b1c"))
            $script:ApplyCompletionTitleEl.Text = Get-Translation -Key 'ApplyCompletionTitleError'
            # The reason is English with paths, so the card says what happened in the user's language; Show details opens the log with the reason.
            $reason = $_.Exception.Message
            $messageKey = if ($reason -like 'Registry backup failed*') { 'ApplyCompletionMessageBackupFailed' } else { 'ApplyCompletionMessageError' }
            $script:ApplyCompletionMessageEl.Text = Get-Translation -Key $messageKey -FormatArgs @($reason)
            $script:ApplyModalInErrorState = $true
            $applyWindow.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Render, [action]{})
        }
        finally {
            $script:ApplyProgressCallback = $null
            $script:ApplySubStepCallback = $null
            if ($script:ApplyFailuresSeen -gt 0 -or $script:ApplyModalInErrorState) { $applyWindow.FindName('ApplyLogBtn').Visibility = 'Visible' }
            $iconHex = $script:ApplyCompletionIconEl.Foreground.Color.ToString()
            $tile = $applyWindow.FindName('ApplyCompletionTile')
            $tile.Background = New-YatoBrush $iconHex -Alpha 38
            $tile.BorderBrush = New-YatoBrush $iconHex -Alpha 89
            if ($script:ApplyStepListEl.Children.Count -gt 0) {
                $elapsed = $script:ApplyStopwatch.Elapsed
                $applyWindow.FindName('ApplySummaryGood').Text = "$script:ApplyGoodSteps"
                $applyWindow.FindName('ApplySummaryBad').Text = "$script:ApplyBadSteps"
                $applyWindow.FindName('ApplySummaryTime').Text = '{0}:{1:00}' -f [int][math]::Floor($elapsed.TotalMinutes), $elapsed.Seconds
                $applyWindow.FindName('ApplySummary').Visibility = 'Visible'
            }
            # Keep the step cards under the result, so they show which steps failed.
            $stepScroll = $script:ApplyStepScrollEl
            $resultContent = $applyWindow.FindName('ApplyCompletionContent')
            if ($stepScroll -and $resultContent -and $stepScroll.Parent -ne $resultContent) {
                $stepScroll.Parent.Children.Remove($stepScroll)
                [void]$resultContent.Children.Add($stepScroll)
            }
            [void]$applyWindow.Activate()
        }
    }) | Out-Null
    
    # Button handlers
    $applyCloseBtn.Add_Click({
        $applyWindow.Close()
    })

    $applyWindow.FindName('ApplyLogBtn').Add_Click({
        if ($script:TranscriptPath -and (Test-Path -LiteralPath $script:TranscriptPath)) { Start-Process notepad.exe -ArgumentList "`"$script:TranscriptPath`"" }
    })

    $applyCancelBtn.Add_Click({
        if ($script:ApplyCompletionPanel.Visibility -eq 'Visible') {
            # Completion state - just close
            $applyWindow.Close()
        } else {
            # In-progress state - request cancellation
            $script:CancelRequested = $true
        }
    })
    
    # Show dialog
    try {
        $applyWindow.ShowDialog() | Out-Null
    }
    finally {
        # Hide overlay after dialog closes
        if ($overlay) {
            try {
                $ownerWindow.Dispatcher.Invoke([action]{ $overlay.Visibility = 'Collapsed' })
            }
            catch { }
        }
    }
}

<#
    .SYNOPSIS
        Sets the apply window's percent and progress bar.
#>
function Set-ApplyProgress {
    param([double]$Percent)

    $script:ApplyPercentEl.Text = '{0:0}%' -f $Percent
    $script:ApplyProgressBarEl.Value = $Percent
}

<#
    .SYNOPSIS
        Adds a step to the apply window as a running card, after closing the previous one, and updates
        the "steps left" line under the cards.
#>
function Add-ApplyStepRow {
    param([string]$Text, [int]$Index, [int]$Total)

    Complete-ApplyStepRow
    $list = $script:ApplyStepListEl
    if (-not $list) { return }

    $card = [System.Windows.Controls.Border]::new()
    $card.CornerRadius = [System.Windows.CornerRadius]::new(8)
    $card.BorderThickness = [System.Windows.Thickness]::new(1)
    $card.Padding = [System.Windows.Thickness]::new(10, 8, 10, 8)
    $card.Margin = [System.Windows.Thickness]::new(0, 0, 0, 6)
    $card.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'ComboBoxBgColor')
    $row = [System.Windows.Controls.DockPanel]::new()

    $badge = [System.Windows.Controls.Grid]::new()
    $badge.Width = 26
    $badge.Height = 26
    $badge.Margin = [System.Windows.Thickness]::new(0, 0, 10, 0)
    $badge.VerticalAlignment = 'Center'
    [System.Windows.Controls.DockPanel]::SetDock($badge, 'Left')
    $circle = [System.Windows.Shapes.Ellipse]::new()
    $icon = [System.Windows.Controls.TextBlock]::new()
    $icon.FontSize = 11
    $icon.HorizontalAlignment = 'Center'
    $icon.VerticalAlignment = 'Center'
    $icon.SetResourceReference([System.Windows.Controls.TextBlock]::FontFamilyProperty, 'AppIconFontFamily')
    [void]$badge.Children.Add($circle)
    [void]$badge.Children.Add($icon)

    $pill = [System.Windows.Controls.Border]::new()
    $pill.CornerRadius = [System.Windows.CornerRadius]::new(10)
    $pill.Padding = [System.Windows.Thickness]::new(9, 0, 9, 2)
    $pill.Margin = [System.Windows.Thickness]::new(8, 0, 0, 0)
    $pill.VerticalAlignment = 'Center'
    [System.Windows.Controls.DockPanel]::SetDock($pill, 'Right')
    $word = [System.Windows.Controls.TextBlock]::new()
    $word.FontSize = 11.5
    $pill.Child = $word

    $texts = [System.Windows.Controls.StackPanel]::new()
    $texts.VerticalAlignment = 'Center'
    $title = [System.Windows.Controls.TextBlock]::new()
    # Arabic step texts start with "jarin" (in progress); in a list of steps it only repeats.
    $title.Text = $Text -replace '^\u062C\u0627\u0631\u064D?\s+', ''
    $title.FontSize = 13
    $title.TextWrapping = 'Wrap'
    $title.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'AppFgColor')
    $sub = [System.Windows.Controls.TextBlock]::new()
    $sub.FontSize = 11.5
    $sub.TextWrapping = 'Wrap'
    $sub.Visibility = 'Collapsed'
    $sub.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'AppIdColor')
    [void]$texts.Children.Add($title)
    [void]$texts.Children.Add($sub)

    [void]$row.Children.Add($badge)
    [void]$row.Children.Add($pill)
    [void]$row.Children.Add($texts)
    $card.Child = $row
    [void]$list.Children.Add($card)

    $script:ApplyRunningStep = @{ Card = $card; Circle = $circle; Icon = $icon; Pill = $pill; Word = $word; Sub = $sub }
    Set-ApplyStepState -Step $script:ApplyRunningStep -State 'Running'

    $left = $Total - $Index
    $script:ApplyStepsLeftEl.Visibility = if ($left -gt 0) { 'Visible' } else { 'Collapsed' }
    if ($left -gt 0) { $script:ApplyStepsLeftEl.Text = Get-Translation -Key 'ApplyStepsLeft' -Count $left -FormatArgs @($left) }
    $script:ApplyStepScrollEl.Visibility = 'Visible'
    $script:ApplyStepScrollEl.ScrollToEnd()
}

<#
    .SYNOPSIS
        Shows a step card as Running (blue, glowing border), Good (green tick, "done") or Bad (red cross, "failed").
#>
function Set-ApplyStepState {
    param([hashtable]$Step, [ValidateSet('Running', 'Good', 'Bad')][string]$State)

    $hex = $script:YatoStatusColors[$(if ($State -eq 'Running') { 'Info' } else { $State })]
    $Step.Circle.Fill = New-YatoBrush $hex -Alpha 38
    $Step.Icon.Foreground = New-YatoBrush $hex
    $Step.Icon.Text = switch ($State) { 'Running' { [char]0xE895 } 'Good' { [char]0xE73E } default { [char]0xE711 } }
    $Step.Pill.Background = New-YatoBrush $hex -Alpha 38
    $Step.Word.Foreground = New-YatoBrush $hex
    $Step.Word.Text = Get-Translation -Key $(switch ($State) { 'Running' { 'ApplyStepRunning' } 'Good' { 'ApplyStepDone' } default { 'ApplyStepFailed' } })

    $card = $Step.Card
    $card.Effect = $null
    switch ($State) {
        'Running' {
            $card.BorderBrush = New-YatoBrush $hex -Alpha 153
            $glow = [System.Windows.Media.Effects.DropShadowEffect]::new()
            $glow.Color = [System.Windows.Media.ColorConverter]::ConvertFromString($hex)
            $glow.BlurRadius = 14
            $glow.ShadowDepth = 0
            $glow.Opacity = 0.45
            $card.Effect = $glow
        }
        'Good' {
            $card.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, 'AppBorderColor')
            $Step.Sub.Visibility = 'Collapsed'
        }
        'Bad' { $card.BorderBrush = New-YatoBrush $hex -Alpha 115 }
    }
}

<#
    .SYNOPSIS
        Marks the running step as done or failed. Every failed step raises one of the failure counters,
        so a counter that grew since the step started means it failed.
#>
function Complete-ApplyStepRow {
    param([switch]$Failed)

    $step = $script:ApplyRunningStep
    if (-not $step) { return }
    $failures = [int]$script:FeatureFailures + [int]$script:AppRemovalFailures
    $ok = -not $Failed -and $failures -le $script:ApplyFailuresSeen
    $script:ApplyFailuresSeen = $failures
    if ($ok) { $script:ApplyGoodSteps++ } else { $script:ApplyBadSteps++ }
    Set-ApplyStepState -Step $step -State $(if ($ok) { 'Good' } else { 'Bad' })
    $script:ApplyRunningStep = $null
}
