<#
    .SYNOPSIS
        YatoTweak tools: the PC check and its report, the startup apps list, the after-update
        check, the connection check, the safe cleanup and the update check.
        The facts come from Scripts/Helpers/Get-YatoPcFacts.ps1.
#>

# Status colours of the tool windows; Info uses the dark theme accent, which reads well on both themes.
$script:YatoStatusColors = @{ Good = '#22C55E'; Warn = '#F59E0B'; Bad = '#EF4444'; Info = '#3B9BFF'; Off = '#8A94A6' }

<#
    .SYNOPSIS
        Loads the shared tool window, themed and owned by $Owner, and returns it. -Glyph and
        -Subtitle fill the icon tile and the line under the title.
#>
function New-YatoToolWindow {
    param([System.Windows.Window]$Owner, [string]$Title, [string]$Glyph, [string]$Subtitle)

    $xaml = ConvertTo-LocalizedXaml -Xaml (Get-Content -Path $script:ToolListWindowSchema -Raw)
    $reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($xaml))
    try { $toolWindow = [System.Windows.Markup.XamlReader]::Load($reader) } finally { $reader.Close() }
    if ($Owner) { try { $toolWindow.Owner = $Owner } catch { } }
    Set-WindowThemeResources -window $toolWindow -usesDarkMode (Get-AppUsesDarkMode)
    $toolWindow.FindName('TitleText').Text = $Title
    if ($Glyph) { $toolWindow.FindName('TitleIcon').Text = $Glyph }
    if ($Subtitle) {
        $subtitleText = $toolWindow.FindName('SubtitleText')
        $subtitleText.Text = $Subtitle
        $subtitleText.Visibility = 'Visible'
    }
    $toolWindow.FindName('TitleBar').Add_MouseLeftButtonDown({ $this.Tag.DragMove() })
    $toolWindow.FindName('TitleBar').Tag = $toolWindow
    $closeButton = $toolWindow.FindName('CloseButton')
    Set-YatoButtonContent -Button $closeButton -Glyph ([char]0xE711) -Text (Get-Translation -Key 'TitleBarClose')
    $closeButton.Add_Click({ [System.Windows.Window]::GetWindow($this).Close() })
    $toolWindow.Add_KeyDown({ param($sender, $e) if ($e.Key -eq 'Escape') { $sender.Close() } })
    return $toolWindow
}

<#
    .SYNOPSIS
        Shows a tool window as a dialog, with the owner's dimming overlay when it has one.
#>
function Show-YatoToolWindow {
    param([System.Windows.Window]$ToolWindow, [System.Windows.Window]$Owner)

    $overlay = if ($Owner) { $Owner.FindName('ModalOverlay') } else { $null }
    if ($overlay) { $overlay.Visibility = 'Visible' }
    try { [void]$ToolWindow.ShowDialog() }
    finally { if ($overlay) { $overlay.Visibility = 'Collapsed' } }
}

<#
    .SYNOPSIS
        Returns a frozen brush of a #RRGGBB colour with the given alpha (0 to 255).
#>
function New-YatoBrush {
    param([string]$Hex, [int]$Alpha = 255)

    $color = [System.Windows.Media.ColorConverter]::ConvertFromString($Hex)
    $brush = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.Color]::FromArgb([byte]$Alpha, $color.R, $color.G, $color.B))
    $brush.Freeze()
    return $brush
}

<#
    .SYNOPSIS
        Returns a text block in the theme colour (or -Color); -Icon uses the icon font.
#>
function New-YatoText {
    param([string]$Text, [double]$Size = 13, [string]$Weight = 'Normal', [double]$Opacity = 1, [switch]$Icon, [string]$Color)

    $block = [System.Windows.Controls.TextBlock]::new()
    $block.Text = $Text
    $block.FontSize = $Size
    $block.FontWeight = [System.Windows.FontWeights]::$Weight
    $block.Opacity = $Opacity
    $block.TextWrapping = if ($Icon) { 'NoWrap' } else { 'Wrap' }
    if ($Icon) { $block.SetResourceReference([System.Windows.Controls.TextBlock]::FontFamilyProperty, 'AppIconFontFamily') }
    if ($Color) { $block.Foreground = New-YatoBrush $Color }
    else { $block.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'AppFgColor') }
    return $block
}

<#
    .SYNOPSIS
        Puts an icon and a label on a button, and names it for screen readers.
#>
function Set-YatoButtonContent {
    param([System.Windows.Controls.Button]$Button, [string]$Glyph, [string]$Text)

    $line = [System.Windows.Controls.StackPanel]::new()
    $line.Orientation = 'Horizontal'
    $line.HorizontalAlignment = 'Center'
    $icon = [System.Windows.Controls.TextBlock]::new()
    $icon.Text = $Glyph
    $icon.FontSize = 14
    $icon.VerticalAlignment = 'Center'
    $icon.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0)
    $icon.SetResourceReference([System.Windows.Controls.TextBlock]::FontFamilyProperty, 'AppIconFontFamily')
    $label = [System.Windows.Controls.TextBlock]::new()
    $label.Text = $Text
    $label.VerticalAlignment = 'Center'
    $line.Children.Add($icon) | Out-Null
    $line.Children.Add($label) | Out-Null
    $Button.Content = $line
    [System.Windows.Automation.AutomationProperties]::SetName($Button, $Text)
}

<#
    .SYNOPSIS
        Colours a ring arc: a light-to-full gradient of -Color with a soft glow of the same colour.
#>
function Set-YatoArcColor {
    param([System.Windows.Shapes.Shape]$Path, [string]$Color)

    $base = [System.Windows.Media.ColorConverter]::ConvertFromString($Color)
    $mix = { param($Channel) [byte]($Channel + (255 - $Channel) * 0.35) }
    $light = [System.Windows.Media.Color]::FromRgb((& $mix $base.R), (& $mix $base.G), (& $mix $base.B))
    $Path.Stroke = [System.Windows.Media.LinearGradientBrush]::new($light, $base, 45)
    $Path.Effect = [System.Windows.Media.Effects.DropShadowEffect]@{ Color = $base; BlurRadius = 16; ShadowDepth = 0; Opacity = 0.8 }
}

<#
    .SYNOPSIS
        Draws the samples as a small glowing line; spreads under 20 ms stay calm, bigger ones show as spikes.
#>
function New-YatoSparkline {
    param([double[]]$Samples, [string]$Color)

    $width = 110; $height = 34
    $stats = $Samples | Measure-Object -Minimum -Maximum
    $range = [math]::Max($stats.Maximum - $stats.Minimum, 20)
    $middle = ($stats.Maximum + $stats.Minimum) / 2
    $points = [System.Windows.Media.PointCollection]::new()
    for ($i = 0; $i -lt $Samples.Count; $i++) {
        $points.Add([System.Windows.Point]::new($i * $width / ($Samples.Count - 1), $height / 2 - ($Samples[$i] - $middle) / $range * ($height - 8)))
    }
    $line = [System.Windows.Shapes.Polyline]::new()
    $line.Points = $points
    $line.StrokeThickness = 2
    $line.StrokeLineJoin = 'Round'
    Set-YatoArcColor -Path $line -Color $Color
    $chart = [System.Windows.Controls.Grid]::new()
    $chart.Width = $width
    $chart.Height = $height
    $chart.FlowDirection = 'LeftToRight'  # time runs left to right in both languages
    $chart.Margin = [System.Windows.Thickness]::new(14, 0, 0, 0)
    $chart.VerticalAlignment = 'Center'
    $chart.Children.Add($line) | Out-Null
    return $chart
}

<#
    .SYNOPSIS
        Builds one result row: a subject icon with a status mark, the title, what was found, an
        optional meter, the advice in a tinted tip box, and a button or a small chart.
    .OUTPUTS
        The row Border; its Tag holds Texts (the text stack) so callers can add lines.
#>
function New-YatoResultRow {
    param([string]$Status, [string]$Title, [string]$Detail, [string]$Advice, [string]$ActionLabel, [object]$ActionTag,
        [string]$Glyph, [System.Windows.Media.ImageSource]$Image, [double]$Meter = -1, [string]$MeterColor, [double[]]$Samples)

    $statusGlyphs = @{ Good = [char]0xE73E; Warn = [char]0xE7BA; Bad = [char]0xEA39; Info = [char]0xE946; Off = [char]0xE711 }
    $markGlyphs = @{ Good = [char]0xE73E; Bad = [char]0xE711; Off = [char]0xE738; Warn = '!'; Info = 'i' }
    $color = if ($Status) { $script:YatoStatusColors[$Status] } else { '#3B9BFF' }

    $row = [System.Windows.Controls.Border]::new()
    $row.SetResourceReference([System.Windows.FrameworkElement]::StyleProperty, 'ToolRowStyle')
    [System.Windows.Automation.AutomationProperties]::SetName($row, "$Title. $Detail")

    $grid = [System.Windows.Controls.Grid]::new()
    foreach ($width in 'Auto', '*', 'Auto') {
        $column = [System.Windows.Controls.ColumnDefinition]::new()
        $column.Width = [System.Windows.GridLengthConverter]::new().ConvertFromString($width)
        $grid.ColumnDefinitions.Add($column)
    }

    # Badge: the subject (or app) icon in a circle tinted with the status colour, plus a small
    # status mark on its corner, so the status never relies on colour alone.
    $badge = [System.Windows.Controls.Grid]::new()
    $badge.Width = 42
    $badge.Height = 42
    $badge.VerticalAlignment = 'Top'
    $badge.Margin = [System.Windows.Thickness]::new(0, 0, 14, 0)
    $disc = [System.Windows.Controls.Border]::new()
    $disc.CornerRadius = [System.Windows.CornerRadius]::new(21)
    $disc.BorderThickness = [System.Windows.Thickness]::new(1)
    $disc.Background = New-YatoBrush $color $(if ($Image) { 0x14 } else { 0x24 })
    $disc.BorderBrush = New-YatoBrush $color 0x55
    $badge.Children.Add($disc) | Out-Null
    if ($Image) {
        $picture = [System.Windows.Controls.Image]::new()
        $picture.Source = $Image
        $picture.Width = 26
        $picture.Height = 26
        $badge.Children.Add($picture) | Out-Null
    }
    else {
        $symbol = New-YatoText -Text $(if ($Glyph) { $Glyph } else { $statusGlyphs[$Status] }) -Size 18 -Icon -Color $color
        $symbol.HorizontalAlignment = 'Center'
        $symbol.VerticalAlignment = 'Center'
        $badge.Children.Add($symbol) | Out-Null
    }
    if ($Status -and ($Glyph -or $Image)) {
        $mark = [System.Windows.Controls.Border]::new()
        $mark.Width = 18
        $mark.Height = 18
        $mark.CornerRadius = [System.Windows.CornerRadius]::new(9)
        $mark.BorderThickness = [System.Windows.Thickness]::new(2)
        $mark.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, 'AppBgColor')
        $mark.Background = New-YatoBrush $color
        $mark.HorizontalAlignment = 'Right'
        $mark.VerticalAlignment = 'Bottom'
        $mark.Margin = [System.Windows.Thickness]::new(0, 0, -3, -3)
        $markText = if ($Status -in 'Warn', 'Info') { New-YatoText -Text $markGlyphs[$Status] -Size 10 -Weight 'Bold' -Color '#FFFFFF' } else { New-YatoText -Text $markGlyphs[$Status] -Size 8 -Icon -Color '#FFFFFF' }
        $markText.HorizontalAlignment = 'Center'
        $markText.VerticalAlignment = 'Center'
        $mark.Child = $markText
        $badge.Children.Add($mark) | Out-Null
    }
    $grid.Children.Add($badge) | Out-Null

    $texts = [System.Windows.Controls.StackPanel]::new()
    $texts.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($texts, 1)
    $texts.Children.Add((New-YatoText -Text $Title -Size 15 -Weight 'SemiBold')) | Out-Null
    if ($Detail) {
        $detailText = New-YatoText -Text $Detail -Size 13 -Opacity 0.8
        $detailText.Margin = [System.Windows.Thickness]::new(0, 3, 0, 0)
        $detailText.LineHeight = 20
        $texts.Children.Add($detailText) | Out-Null
    }
    if ($Meter -ge 0) {
        # A thin bar: the filled part is $Meter of the width (at least a sliver, so it is visible).
        $filled = [math]::Max(0.02, [math]::Min(1.0, $Meter))  # 1.0, or PowerShell picks the integer overload
        $bar = [System.Windows.Controls.Grid]::new()
        $bar.Height = 6
        $bar.MaxWidth = 380
        $bar.HorizontalAlignment = 'Stretch'
        $bar.Margin = [System.Windows.Thickness]::new(0, 9, 0, 1)
        foreach ($share in $filled, (1 - $filled)) {
            $column = [System.Windows.Controls.ColumnDefinition]::new()
            $column.Width = [System.Windows.GridLength]::new($share, [System.Windows.GridUnitType]::Star)
            $bar.ColumnDefinitions.Add($column)
        }
        $track = [System.Windows.Controls.Border]::new()
        $track.CornerRadius = [System.Windows.CornerRadius]::new(3)
        $track.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'AppBorderColor')
        [System.Windows.Controls.Grid]::SetColumnSpan($track, 2)
        $fill = [System.Windows.Shapes.Rectangle]::new()
        $fill.RadiusX = 3
        $fill.RadiusY = 3
        $fill.StrokeThickness = 0
        Set-YatoArcColor -Path $fill -Color $(if ($MeterColor) { $MeterColor } else { $color })
        $fill.Fill = $fill.Stroke
        $fill.Effect.BlurRadius = 8
        $bar.Children.Add($track) | Out-Null
        $bar.Children.Add($fill) | Out-Null
        $texts.Children.Add($bar) | Out-Null
    }
    if ($Advice) {
        $tipColor = if ($Status -in 'Warn', 'Bad') { $color } else { '#3B9BFF' }
        $tip = [System.Windows.Controls.Border]::new()
        $tip.CornerRadius = [System.Windows.CornerRadius]::new(8)
        $tip.BorderThickness = [System.Windows.Thickness]::new(1)
        $tip.Background = New-YatoBrush $tipColor 0x1A
        $tip.BorderBrush = New-YatoBrush $tipColor 0x38
        $tip.Padding = [System.Windows.Thickness]::new(10, 8, 10, 8)
        $tip.Margin = [System.Windows.Thickness]::new(0, 10, 0, 0)
        $tipGrid = [System.Windows.Controls.Grid]::new()
        foreach ($width in 'Auto', '*') {
            $column = [System.Windows.Controls.ColumnDefinition]::new()
            $column.Width = [System.Windows.GridLengthConverter]::new().ConvertFromString($width)
            $tipGrid.ColumnDefinitions.Add($column)
        }
        $bulb = New-YatoText -Text ([char]0xEA80) -Size 14 -Icon -Color $tipColor
        $bulb.Margin = [System.Windows.Thickness]::new(0, 2, 8, 0)
        $bulb.VerticalAlignment = 'Top'
        $tipText = New-YatoText -Text $Advice -Size 13 -Opacity 0.92
        $tipText.LineHeight = 20
        [System.Windows.Controls.Grid]::SetColumn($tipText, 1)
        $tipGrid.Children.Add($bulb) | Out-Null
        $tipGrid.Children.Add($tipText) | Out-Null
        $tip.Child = $tipGrid
        $texts.Children.Add($tip) | Out-Null
    }
    $grid.Children.Add($texts) | Out-Null

    if ($ActionLabel) {
        $button = [System.Windows.Controls.Button]::new()
        $button.Content = $ActionLabel
        $button.Tag = $ActionTag
        $button.Height = 34
        $button.Padding = [System.Windows.Thickness]::new(14, 0, 14, 0)
        $button.Margin = [System.Windows.Thickness]::new(14, 0, 0, 0)
        $button.VerticalAlignment = 'Center'
        $button.SetResourceReference([System.Windows.FrameworkElement]::StyleProperty, 'SecondaryButtonStyle')
        [System.Windows.Controls.Grid]::SetColumn($button, 2)
        $button.Add_Click({ & $this.Tag.Action $this.Tag.Argument })
        $grid.Children.Add($button) | Out-Null
    }
    elseif (@($Samples).Count -gt 1) {
        $chart = New-YatoSparkline -Samples $Samples -Color $(if ($MeterColor) { $MeterColor } else { $color })
        [System.Windows.Controls.Grid]::SetColumn($chart, 2)
        $grid.Children.Add($chart) | Out-Null
    }

    $row.Child = $grid
    $row.Tag = [PSCustomObject]@{ Texts = $texts }
    return $row
}

<#
    .SYNOPSIS
        Puts an on/off switch in the button column of a result row and returns it.
#>
function Add-YatoRowToggle {
    param([System.Windows.Controls.Border]$Row, [bool]$Checked, [object]$Tag, [string]$Name, [string]$Label)

    $toggle = [System.Windows.Controls.CheckBox]::new()
    $toggle.SetResourceReference([System.Windows.FrameworkElement]::StyleProperty, 'ToolSwitchStyle')
    $toggle.IsChecked = $Checked
    $toggle.Tag = $Tag
    $toggle.VerticalAlignment = 'Center'
    $toggle.Margin = [System.Windows.Thickness]::new(14, 0, 0, 0)
    if ($Label) { $toggle.Content = $Label }
    [System.Windows.Automation.AutomationProperties]::SetName($toggle, $Name)
    [System.Windows.Controls.Grid]::SetColumn($toggle, 2)
    $Row.Child.Children.Add($toggle) | Out-Null
    return $toggle
}

<#
    .SYNOPSIS
        Fades and slides an element in, a little later for each -Index. Skipped when Windows
        animations are turned off.
#>
function Start-YatoAppear {
    param([System.Windows.UIElement]$Element, [int]$Index)

    if (-not [System.Windows.SystemParameters]::ClientAreaAnimation) { return }
    $begin = [TimeSpan]::FromMilliseconds(40 * [math]::Min($Index, 12))
    $ease = [System.Windows.Media.Animation.CubicEase]::new()
    $ease.EasingMode = 'EaseOut'
    $Element.Opacity = 0
    $fade = [System.Windows.Media.Animation.DoubleAnimation]::new(0, 1, [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(280)))
    $fade.BeginTime = $begin
    $fade.EasingFunction = $ease
    $shift = [System.Windows.Media.TranslateTransform]::new(0, 12)
    $Element.RenderTransform = $shift
    $slide = [System.Windows.Media.Animation.DoubleAnimation]::new(12, 0, [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(360)))
    $slide.BeginTime = $begin
    $slide.EasingFunction = $ease
    $Element.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fade)
    $shift.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $slide)
}

<#
    .SYNOPSIS
        Builds a group heading for the result list: a coloured bar, the name and a count pill.
#>
function New-YatoGroupHeader {
    param([string]$Text, [int]$Count, [string]$Color)

    $line = [System.Windows.Controls.StackPanel]::new()
    $line.Orientation = 'Horizontal'
    $line.Margin = [System.Windows.Thickness]::new(2, 8, 0, 10)
    $bar = [System.Windows.Controls.Border]::new()
    $bar.Width = 4
    $bar.Height = 16
    $bar.CornerRadius = [System.Windows.CornerRadius]::new(2)
    $bar.Background = New-YatoBrush $Color
    $bar.Effect = [System.Windows.Media.Effects.DropShadowEffect]@{ Color = $bar.Background.Color; BlurRadius = 10; ShadowDepth = 0; Opacity = 0.9 }
    $label = New-YatoText -Text $Text -Size 14 -Weight 'SemiBold' -Opacity 0.9
    $label.Margin = [System.Windows.Thickness]::new(10, 0, 8, 0)
    $label.VerticalAlignment = 'Center'
    $pill = [System.Windows.Controls.Border]::new()
    $pill.CornerRadius = [System.Windows.CornerRadius]::new(9)
    $pill.Background = New-YatoBrush $Color 0x26
    $pill.Padding = [System.Windows.Thickness]::new(8, 1, 8, 1)
    $pill.VerticalAlignment = 'Center'
    $pill.Child = New-YatoText -Text "$Count" -Size 12 -Weight 'Bold' -Color $Color
    foreach ($part in $bar, $label, $pill) { $line.Children.Add($part) | Out-Null }
    return $line
}

<#
    .SYNOPSIS
        Adds result rows (objects with New-YatoResultRow's parameter names) to a panel, each
        animated in (-Still: not animated, for images); -Grouped puts a heading before each group
        (needs attention, good to know, good).
#>
function Add-YatoRows {
    param([System.Windows.Controls.Panel]$Panel, [object[]]$Rows, [switch]$Grouped, [switch]$Still, [int]$At = -1)

    $groupOf = @{ Bad = 'ToolGroupAttention'; Warn = 'ToolGroupAttention'; Info = 'ToolGroupInfo'; Off = 'ToolGroupInfo'; Good = 'ToolGroupGood' }
    $groupColors = @{ ToolGroupAttention = '#F59E0B'; ToolGroupInfo = '#3B9BFF'; ToolGroupGood = '#22C55E' }
    $index = 0
    $current = $null
    foreach ($row in $Rows) {
        if ($Grouped -and $groupOf[$row.Status] -ne $current) {
            $current = $groupOf[$row.Status]
            $count = @($Rows | Where-Object { $groupOf[$_.Status] -eq $current }).Count
            $color = if ($current -eq 'ToolGroupAttention' -and @($Rows | Where-Object Status -eq 'Bad').Count) { '#EF4444' } else { $groupColors[$current] }
            $header = New-YatoGroupHeader -Text (Get-Translation -Key $current) -Count $count -Color $color
            if (-not $Still) { Start-YatoAppear -Element $header -Index ($index++) }
            $Panel.Children.Add($header) | Out-Null
        }
        $parameters = @{}
        foreach ($property in $row.PSObject.Properties) { $parameters[$property.Name] = $property.Value }
        $element = New-YatoResultRow @parameters
        if (-not $Still) { Start-YatoAppear -Element $element -Index ($index++) }
        if ($At -ge 0) { $Panel.Children.Insert($At++, $element) } else { $Panel.Children.Add($element) | Out-Null }
    }
}

<#
    .SYNOPSIS
        Lays out a value without Arabic letters (such as "628 Mbps" or a graphics card name) left
        to right, so Arabic pages do not reorder it; it still sits at the start of the line.
#>
function Set-YatoLatinDirection {
    param([System.Windows.Controls.TextBlock]$Text)

    if ($Text.Text -match '\p{IsArabic}') { return }
    $Text.FlowDirection = 'LeftToRight'
    $Text.HorizontalAlignment = 'Left'  # the parent mirrors this to the right on Arabic pages
}

<#
    .SYNOPSIS
        Builds a number tile for the hero: icon, big value and label. Its Tag is the value text,
        so callers can update it.
#>
function New-YatoStatTile {
    param([string]$Glyph, [string]$Value, [string]$Label, [string]$Color = '#3B9BFF')

    $tile = [System.Windows.Controls.Border]::new()
    $tile.CornerRadius = [System.Windows.CornerRadius]::new(12)
    $tile.BorderThickness = [System.Windows.Thickness]::new(1)
    $tile.BorderBrush = New-YatoBrush $Color 0x45
    $tile.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'AppBgColor')
    $tile.Padding = [System.Windows.Thickness]::new(10, 9, 10, 9)
    $tile.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0)
    $grid = [System.Windows.Controls.Grid]::new()
    foreach ($width in 'Auto', '*') {
        $column = [System.Windows.Controls.ColumnDefinition]::new()
        $column.Width = [System.Windows.GridLengthConverter]::new().ConvertFromString($width)
        $grid.ColumnDefinitions.Add($column)
    }
    $iconBox = [System.Windows.Controls.Border]::new()
    $iconBox.Width = 30
    $iconBox.Height = 30
    $iconBox.CornerRadius = [System.Windows.CornerRadius]::new(9)
    $iconBox.Background = New-YatoBrush $Color 0x26
    $iconBox.VerticalAlignment = 'Center'
    $icon = New-YatoText -Text $Glyph -Size 15 -Icon -Color $Color
    $icon.HorizontalAlignment = 'Center'
    $icon.VerticalAlignment = 'Center'
    $iconBox.Child = $icon
    $texts = [System.Windows.Controls.StackPanel]::new()
    $texts.Margin = [System.Windows.Thickness]::new(10, 0, 0, 0)
    $texts.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($texts, 1)
    $valueText = New-YatoText -Text $Value -Size 17 -Weight 'Bold'
    $labelText = New-YatoText -Text $Label -Size 11.5 -Opacity 0.65
    foreach ($text in $valueText, $labelText) {
        $text.TextWrapping = 'NoWrap'
        $text.TextTrimming = 'CharacterEllipsis'
        $texts.Children.Add($text) | Out-Null
    }
    Set-YatoLatinDirection -Text $valueText
    $grid.Children.Add($iconBox) | Out-Null
    $grid.Children.Add($texts) | Out-Null
    $tile.Child = $grid
    $tile.Tag = $valueText
    return $tile
}

<#
    .SYNOPSIS
        Shows the given tiles in the hero of a tool window (none hides the row).
#>
function Set-YatoStats {
    param([System.Windows.Window]$Window, [object[]]$Tiles)

    $panel = $Window.FindName('StatsPanel')
    $panel.Children.Clear()
    foreach ($tile in $Tiles) { $panel.Children.Add($tile) | Out-Null }
    $panel.Visibility = if (@($Tiles).Count) { 'Visible' } else { 'Collapsed' }
}

<#
    .SYNOPSIS
        Builds a small fact chip: icon, an optional label line and the value (trimmed, full text
        in the tooltip).
#>
function New-YatoInfoChip {
    param([string]$Glyph, [string]$Label, [string]$Value)

    $chip = [System.Windows.Controls.Border]::new()
    $chip.CornerRadius = [System.Windows.CornerRadius]::new(10)
    $chip.BorderThickness = [System.Windows.Thickness]::new(1)
    $chip.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, 'AppBorderColor')
    $chip.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'AppBgColor')
    $chip.Padding = [System.Windows.Thickness]::new(12, 8, 12, 8)
    $chip.Margin = [System.Windows.Thickness]::new(0, 0, 6, 6)
    $chip.ToolTip = $Value
    $grid = [System.Windows.Controls.Grid]::new()
    foreach ($width in 'Auto', '*') {
        $column = [System.Windows.Controls.ColumnDefinition]::new()
        $column.Width = [System.Windows.GridLengthConverter]::new().ConvertFromString($width)
        $grid.ColumnDefinitions.Add($column)
    }
    $icon = New-YatoText -Text $Glyph -Size 16 -Icon
    $icon.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'AppAccentColor')
    $icon.VerticalAlignment = 'Center'
    $icon.Margin = [System.Windows.Thickness]::new(0, 0, 10, 0)
    $texts = [System.Windows.Controls.StackPanel]::new()
    $texts.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($texts, 1)
    if ($Label) { $texts.Children.Add((New-YatoText -Text $Label -Size 11 -Opacity 0.6)) | Out-Null }
    $valueText = New-YatoText -Text $Value -Size 13 -Weight $(if ($Label) { 'SemiBold' } else { 'Normal' }) -Opacity $(if ($Label) { 1 } else { 0.85 })
    $valueText.TextWrapping = 'NoWrap'
    $valueText.TextTrimming = 'CharacterEllipsis'
    Set-YatoLatinDirection -Text $valueText
    $texts.Children.Add($valueText) | Out-Null
    $grid.Children.Add($icon) | Out-Null
    $grid.Children.Add($texts) | Out-Null
    $chip.Child = $grid
    return $chip
}

<#
    .SYNOPSIS
        Returns the icon of the program a startup command runs, or $null when it cannot be found.
#>
function Get-YatoAppIcon {
    param([string]$Command)

    $path = if ($Command -match '^\s*"([^"]+)"') { $Matches[1] } elseif ($Command -match '^\s*(.+?\.(exe|lnk|bat|cmd))\b') { $Matches[1] } else { $null }
    if (-not $path) { return $null }
    $path = [Environment]::ExpandEnvironmentVariables($path)
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    try {
        Add-Type -AssemblyName System.Drawing
        $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($path)
        try { $source = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($icon.Handle, [System.Windows.Int32Rect]::Empty, [System.Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions()) }
        finally { $icon.Dispose() }
        $source.Freeze()
        return $source
    }
    catch { return $null }
}

<#
    .SYNOPSIS
        Turns the collected facts into result rows, most urgent first.
#>
function Get-YatoPcCheckRows {
    param($Facts, [hashtable]$Actions)

    $t = { param($Key, [object[]]$FormatArgs) Get-Translation -Key $Key -FormatArgs $FormatArgs }
    $rows = [System.Collections.Generic.List[object]]::new()
    # $glyph is set before each check below; $add picks it up for the row icon.
    $add = { param($Status, $Title, $Detail, $Advice, $ActionLabel, $ActionTag) $rows.Add([PSCustomObject]@{ Status = $Status; Title = $Title; Detail = $Detail; Advice = $Advice; ActionLabel = $ActionLabel; ActionTag = $ActionTag; Glyph = $glyph }) }

    # Displays: games run on the main one, so only that one is a warning.
    $glyph = [char]0xE7F4
    foreach ($display in $Facts.Displays) {
        $title = & $t $(if ($display.IsPrimary) { 'PcCheckDisplayMain' } else { 'PcCheckDisplay' }) @($display.Number, "$($display.Width)x$($display.Height)")
        if ($display.MaxHz -gt $display.CurrentHz + 1) {
            $status = if ($display.IsPrimary) { 'Warn' } else { 'Info' }
            $advice = & $t $(if ($display.IsPrimary) { 'PcCheckDisplayLowAdvice' } else { 'PcCheckDisplaySecondaryAdvice' })
            & $add $status $title (& $t 'PcCheckDisplayLow' @($display.CurrentHz, $display.MaxHz)) $advice (& $t 'PcCheckDisplayFix' @($display.MaxHz)) @{ Action = $Actions.SetRefresh; Argument = $display }
        }
        else {
            & $add 'Good' $title (& $t 'PcCheckDisplayOk' @($display.CurrentHz)) $null
        }
    }

    # Memory
    $glyph = [char]0xE964
    $ram = @($Facts.Ram)
    if ($ram.Count) {
        $typeNames = @{ 24 = 'DDR3'; 26 = 'DDR4'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
        $type = [int]$ram[0].Type
        $speed = ($ram | ForEach-Object { if ($_.Configured -gt 0) { $_.Configured } else { $_.Speed } } | Measure-Object -Minimum).Minimum
        $rated = ($ram | Measure-Object -Property Speed -Minimum).Minimum
        $totalGB = ($ram | Measure-Object -Property CapacityGB -Sum).Sum
        $typeName = if ($typeNames[$type]) { $typeNames[$type] } else { 'RAM' }
        $advice = @()
        if ($totalGB -lt 16) { $advice += & $t 'PcCheckRamSmall' @($totalGB) }
        if ($ram.Count -eq 1 -and $type -in 26, 34) { $advice += & $t 'PcCheckRamSingle' }
        # JEDEC default speeds: a gaming kit running at these usually has XMP or EXPO turned off.
        if (($type -eq 26 -and $speed -le 2666) -or ($type -eq 34 -and $speed -le 4800) -or ($speed -gt 0 -and $rated -gt $speed + 100)) { $advice += & $t 'PcCheckRamSlow' @($speed) }
        $status = if ($advice.Count) { 'Warn' } else { 'Good' }
        & $add $status (& $t 'PcCheckRam') (& $t 'PcCheckRamDetail' @($totalGB, $ram.Count, $typeName, $speed)) ($advice -join "`n")
    }

    # System drive
    $glyph = [char]0xEDA2
    if ($Facts.Disk) {
        $disk = $Facts.Disk
        $percent = if ($disk.SizeGB) { [math]::Round(100 * $disk.FreeGB / $disk.SizeGB) } else { 100 }
        $advice = @(); $status = 'Good'
        if ($disk.MediaType -eq 'HDD') { $advice += & $t 'PcCheckDiskHdd'; $status = 'Bad' }
        if ($percent -lt 10 -or $disk.FreeGB -lt 20) {
            $advice += & $t 'PcCheckDiskLow'
            if ($status -ne 'Bad') { $status = if ($percent -lt 5) { 'Bad' } else { 'Warn' } }
        }
        $mediaName = if ($disk.MediaType -in 'SSD', 'HDD') { $disk.MediaType } else { '?' }
        $action = if ($status -ne 'Good') { & $t 'PcCheckOpenCleanup' } else { $null }
        & $add $status (& $t 'PcCheckDisk' @($disk.Letter)) (& $t 'PcCheckDiskDetail' @($disk.FreeGB, $disk.SizeGB, $percent, $mediaName)) ($advice -join "`n") $action @{ Action = $Actions.OpenCleanup; Argument = $null }
    }

    # Graphics: skip the processor's built-in graphics when a real card is present.
    $glyph = [char]0xF211
    $integrated = 'Radeon\(TM\) Graphics|Radeon Graphics|UHD Graphics|Iris|HD Graphics|Intel\(R\) Graphics'
    $gpus = @($Facts.Gpus)
    if (@($gpus | Where-Object { $_.Name -notmatch $integrated }).Count) { $gpus = @($gpus | Where-Object { $_.Name -notmatch $integrated }) }
    foreach ($gpu in $gpus) {
        $url = switch -Regex ($gpu.Name) {
            'NVIDIA'      { 'https://www.nvidia.com/en-us/drivers/' }
            'AMD|Radeon'  { 'https://www.amd.com/en/support/download/drivers.html' }
            default       { 'https://www.intel.com/content/www/us/en/support/detect.html' }
        }
        $tag = @{ Action = $Actions.OpenUri; Argument = $url }
        if ($gpu.NoDriver) { & $add 'Bad' (& $t 'PcCheckGpu') $gpu.Name (& $t 'PcCheckGpuNoDriver') (& $t 'PcCheckDriversPage') $tag; continue }
        $days = if ($gpu.DriverDate) { [int]((Get-Date) - [datetime]$gpu.DriverDate).TotalDays } else { 0 }
        $date = if ($gpu.DriverDate) { ([datetime]$gpu.DriverDate).ToString('yyyy-MM-dd') } else { '?' }
        $detail = & $t 'PcCheckGpuDetail' @($gpu.Name, $gpu.DriverVersion, $date)
        if ($days -gt 180) { & $add 'Warn' (& $t 'PcCheckGpu') $detail (& $t 'PcCheckGpuOld' @($days)) (& $t 'PcCheckDriversPage') $tag }
        else { & $add 'Good' (& $t 'PcCheckGpu') $detail (& $t 'PcCheckGpuOk') }
    }

    # Power
    $glyph = [char]0xE945
    if ($Facts.Power) {
        $power = $Facts.Power
        $advice = @()
        if ($power.PowerSaver) { $advice += & $t 'PcCheckPowerSaver' }
        if ($power.EfficiencyMode) { $advice += & $t 'PcCheckPowerEfficiency' }
        if ($power.CpuMaxPercentAc -lt 100) { $advice += & $t 'PcCheckPowerCpuLimit' @($power.CpuMaxPercentAc) }
        $status = if ($advice.Count) { 'Warn' } elseif ($power.OnBattery) { 'Info' } else { 'Good' }
        if ($power.OnBattery) { $advice += & $t 'PcCheckPowerBattery' }
        $detail = if ($status -eq 'Good') { & $t 'PcCheckPowerOk' } else { $null }
        $action = if ($status -ne 'Good') { & $t 'PcCheckOpenPower' } else { $null }
        & $add $status (& $t 'PcCheckPower') $detail ($advice -join "`n") $action @{ Action = $Actions.OpenUri; Argument = 'ms-settings:powersleep' }
    }

    # Windows gaming settings that Gaming Mode turns on
    $glyph = [char]0xE7FC
    $missing = @()
    if (-not $Facts.GameModeOn) { $missing += & $t 'PcCheckGameModeOff' }
    if ($Facts.HagsOff) { $missing += & $t 'PcCheckHagsOff' }
    if ($missing.Count) { & $add 'Warn' (& $t 'PcCheckGaming') ($missing -join "`n") (& $t 'PcCheckGamingAdvice') (& $t 'PcCheckGoGaming') @{ Action = $Actions.GoGaming; Argument = $null } }
    else { & $add 'Good' (& $t 'PcCheckGaming') (& $t 'PcCheckGamingOk') $null }

    $glyph = [char]0xE895
    if ($Facts.RestartPending) { & $add 'Warn' (& $t 'PcCheckRestart') (& $t 'PcCheckRestartDetail') $null }
    $glyph = [char]0xE72E
    if ($Facts.MemoryIntegrityOn) { & $add 'Info' (& $t 'PcCheckMemoryIntegrity') (& $t 'PcCheckMemoryIntegrityDetail') (& $t 'PcCheckMemoryIntegrityAdvice') }

    # Startup apps
    $glyph = [char]0xE7E8
    $startupStatus = if ($Facts.StartupEnabled -gt 8) { 'Warn' } else { 'Good' }
    $startupAdvice = if ($startupStatus -eq 'Warn') { & $t 'PcCheckStartupMany' } else { $null }
    & $add $startupStatus (& $t 'PcCheckStartup') (& $t 'PcCheckStartupDetail' @($Facts.StartupEnabled)) $startupAdvice (& $t 'PcCheckManage') @{ Action = $Actions.OpenStartup; Argument = $null }

    # Motherboard and graphics card software
    $glyph = [char]0xE74C
    if ($Facts.Oem) {
        $findings = @($Facts.Oem.Findings)
        if ($findings.Count -eq 0) { & $add 'Good' (& $t 'OemScanTitle') (& $t 'OemScanNothingFound') $null }
        foreach ($finding in $findings) {
            $key = if ($finding.Matches) { 'OemScanMatch' } else { 'OemScanMismatch' }
            $status = if ($finding.Matches) { 'Info' } else { 'Warn' }
            & $add $status (& $t 'OemScanTitle') (& $t $key @(($finding.Names -join ', '))) (& $t 'OemScanFooter')
        }
    }

    # Most urgent first; inside a group the checks keep their order (Sort-Object is not stable).
    return @(foreach ($status in 'Bad', 'Warn', 'Info', 'Good') { $rows | Where-Object Status -eq $status })
}

<#
    .SYNOPSIS
        Draws the score ring of the scan button: $Ratio of a full circle, clockwise from the top.
#>
function Set-YatoScoreArc {
    param([System.Windows.Shapes.Path]$Path, [double]$Ratio)

    if ($Ratio -le 0) { $Path.Data = $null; return }
    $Ratio = [math]::Min($Ratio, 0.9999)  # an arc cannot close on itself
    $angle = 2 * [math]::PI * $Ratio
    $data = [string]::Format([Globalization.CultureInfo]::InvariantCulture, 'M 80,9 A 71,71 0 {0} 1 {1:0.##},{2:0.##}',
        [int]($Ratio -gt 0.5), (80 + 71 * [math]::Sin($angle)), (80 - 71 * [math]::Cos($angle)))
    $Path.Data = [System.Windows.Media.Geometry]::Parse($data)
}

<#
    .SYNOPSIS
        Sets what a round scan button shows. -Busy spins the ring and disables the button; -Ratio
        (0 to 1) draws the result ring in -Color. -Prefix 'Home' picks the circle on the home page.
#>
function Set-YatoScanCircle {
    param([System.Windows.Window]$Window, [string]$Prefix = '', [switch]$Busy, [string]$Icon, [string]$Main, [string]$Sub, [double]$Ratio = -1, [string]$Color)

    $find = { param($Name) $Window.FindName("$Prefix$Name") }
    $iconText = & $find 'ScanIcon'
    $mainText = & $find 'ScanMainText'
    $subText = & $find 'ScanSubText'
    $scoreArc = & $find 'ScoreArc'
    $spinArc = & $find 'SpinArc'
    $button = & $find 'ScanButton'

    if ($Icon) { $iconText.Text = $Icon }
    $iconText.Visibility = if ($Icon -and -not $Busy) { 'Visible' } else { 'Collapsed' }
    $mainText.Text = $Main
    $mainText.FontSize = if ($Busy) { 18 } elseif ($Icon) { 24 } elseif ($Main.Length -le 5) { 40 } else { 28 }
    $subText.Text = $Sub
    $subText.Visibility = if ($Sub -and -not $Busy) { 'Visible' } else { 'Collapsed' }
    if ($Ratio -ge 0 -and -not $Busy) {
        Set-YatoArcColor -Path $scoreArc -Color $Color
        Set-YatoScoreArc -Path $scoreArc -Ratio $Ratio
    }
    else { $scoreArc.Data = $null }

    $spin = $null
    if ($Busy) {
        $spin = [System.Windows.Media.Animation.DoubleAnimation]::new(0, 360, [System.Windows.Duration]::new([TimeSpan]::FromSeconds(1.1)))
        $spin.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    }
    $spinArc.RenderTransform.BeginAnimation([System.Windows.Media.RotateTransform]::AngleProperty, $spin)
    $spinArc.Visibility = if ($Busy) { 'Visible' } else { 'Collapsed' }
    if ($button) { $button.IsEnabled = -not $Busy }
}

<#
    .SYNOPSIS
        Builds the PC check report as Discord-ready text: score, system, then one line per result.
#>
function Get-YatoPcCheckReportText {
    param($Last)

    $marks = @{ Good = [char]::ConvertFromUtf32(0x2705); Warn = "$([char]0x26A0)$([char]0xFE0F)"; Bad = [char]::ConvertFromUtf32(0x274C); Info = "$([char]0x2139)$([char]0xFE0F)" }
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("**YatoTweak | $(Get-Translation -Key 'PcCheckTitle')**")
    $lines.Add((Get-Translation -Key 'PcCheckReportScore' -FormatArgs @("$($Last.Good)/$($Last.Total)")))
    $lines.Add($Last.System)
    $lines.Add('')
    foreach ($row in $Last.Rows) {
        $detail = if ($row.Detail) { ": $($row.Detail -replace "`n", ' ')" } else { '' }
        $lines.Add("$($marks[$row.Status]) **$($row.Title)**$detail")
        # Advice only where something needs doing, so the report stays under Discord's message limit.
        if ($row.Status -in 'Warn', 'Bad' -and $row.Advice) { foreach ($line in $row.Advice -split "`n") { $lines.Add("> $line") } }
    }
    return ($lines -join "`r`n")
}

<#
    .SYNOPSIS
        Draws the PC check result (header, score ring, summary and every row) as one tall bitmap.
#>
function New-YatoPcCheckImage {
    param([System.Windows.Window]$ToolWindow, $Last)

    # The root stays left to right: a right-to-left root comes out mirrored in the bitmap.
    $root = [System.Windows.Controls.Border]::new()
    $root.Resources = $ToolWindow.Resources
    $root.Width = 760
    $root.Padding = [System.Windows.Thickness]::new(28, 24, 28, 20)
    $root.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'CardBgColor')
    $root.SetResourceReference([System.Windows.Documents.TextElement]::FontFamilyProperty, 'AppFontFamily')
    $panel = [System.Windows.Controls.StackPanel]::new()
    $panel.FlowDirection = $ToolWindow.FlowDirection
    $root.Child = $panel

    # Header: logo, name, title and date
    $header = [System.Windows.Controls.DockPanel]::new()
    $header.Margin = [System.Windows.Thickness]::new(0, 0, 0, 18)
    $logo = [System.Windows.Controls.Image]::new()
    $logo.Width = 44
    $logo.Height = 44
    $logo.Margin = [System.Windows.Thickness]::new(0, 0, 12, 0)
    $logo.SetResourceReference([System.Windows.Controls.Image]::SourceProperty, 'AppLogoImage')
    $date = New-YatoText ((Get-Date).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)) 13 'Normal' 0.6
    $date.VerticalAlignment = 'Center'
    [System.Windows.Controls.DockPanel]::SetDock($logo, 'Left')
    [System.Windows.Controls.DockPanel]::SetDock($date, 'Right')
    $names = [System.Windows.Controls.StackPanel]::new()
    $names.VerticalAlignment = 'Center'
    $names.Children.Add((New-YatoText 'YatoTweak' 20 'Bold')) | Out-Null
    $names.Children.Add((New-YatoText (Get-Translation -Key 'PcCheckTitle') 13 'Normal' 0.75)) | Out-Null
    foreach ($part in $logo, $date, $names) { $header.Children.Add($part) | Out-Null }
    $panel.Children.Add($header) | Out-Null

    # Score ring and summary
    $hero = [System.Windows.Controls.Grid]::new()
    $hero.Margin = [System.Windows.Thickness]::new(0, 0, 0, 16)
    foreach ($width in 'Auto', '*') {
        $column = [System.Windows.Controls.ColumnDefinition]::new()
        $column.Width = [System.Windows.GridLengthConverter]::new().ConvertFromString($width)
        $hero.ColumnDefinitions.Add($column)
    }
    $ring = [System.Windows.Controls.Grid]::new()
    $ring.Width = 160
    $ring.Height = 160
    $ring.FlowDirection = 'LeftToRight'
    $ring.Margin = [System.Windows.Thickness]::new(0, 0, 22, 0)
    $track = [System.Windows.Shapes.Ellipse]::new()
    $track.Margin = [System.Windows.Thickness]::new(4)
    $track.StrokeThickness = 10
    $track.SetResourceReference([System.Windows.Shapes.Shape]::StrokeProperty, 'AppBorderColor')
    $arc = [System.Windows.Shapes.Path]::new()
    $arc.StrokeThickness = 10
    $arc.StrokeStartLineCap = 'Round'
    $arc.StrokeEndLineCap = 'Round'
    Set-YatoArcColor -Path $arc -Color $Last.Color
    Set-YatoScoreArc -Path $arc -Ratio $Last.Ratio
    $score = [System.Windows.Controls.StackPanel]::new()
    $score.VerticalAlignment = 'Center'
    $score.HorizontalAlignment = 'Center'
    $scoreText = New-YatoText "$($Last.Good)/$($Last.Total)" 40 'Bold'
    $scoreText.HorizontalAlignment = 'Center'
    $scoreLabel = New-YatoText (Get-Translation -Key 'PcCheckScoreLabel') 13 'Normal' 0.75
    $scoreLabel.HorizontalAlignment = 'Center'
    $score.FlowDirection = $ToolWindow.FlowDirection
    foreach ($part in $scoreText, $scoreLabel) { $score.Children.Add($part) | Out-Null }
    foreach ($part in $track, $arc, $score) { $ring.Children.Add($part) | Out-Null }
    $texts = [System.Windows.Controls.StackPanel]::new()
    $texts.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($texts, 1)
    $texts.Children.Add((New-YatoText $Last.Summary 15)) | Out-Null
    $system = New-YatoText $Last.System 12 'Normal' 0.7
    $system.Margin = [System.Windows.Thickness]::new(0, 8, 0, 0)
    $system.LineHeight = 19
    $texts.Children.Add($system) | Out-Null
    foreach ($part in $ring, $texts) { $hero.Children.Add($part) | Out-Null }
    $panel.Children.Add($hero) | Out-Null

    Add-YatoRows -Panel $panel -Rows @($Last.Rows | Select-Object -Property * -ExcludeProperty ActionLabel, ActionTag) -Grouped -Still

    $root.Measure([System.Windows.Size]::new($root.Width, [double]::PositiveInfinity))
    $root.Arrange([System.Windows.Rect]::new($root.DesiredSize))
    $root.UpdateLayout()
    $scale = 1.5
    $bitmap = [System.Windows.Media.Imaging.RenderTargetBitmap]::new([int]($root.ActualWidth * $scale), [int]($root.ActualHeight * $scale), 96 * $scale, 96 * $scale, [System.Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($root)
    return $bitmap
}

<#
    .SYNOPSIS
        Asks where to save the PC check image (PNG or JPG), saves it there and copies it to the
        clipboard. Returns the file path, or $null when the user cancels.
#>
function Save-YatoPcCheckImage {
    param([System.Windows.Window]$ToolWindow, $Last)

    $dialog = [Microsoft.Win32.SaveFileDialog]::new()
    $dialog.Title = Get-Translation -Key 'PcCheckSaveImageTitle'
    $dialog.Filter = 'PNG (*.png)|*.png|JPEG (*.jpg)|*.jpg'
    $dialog.DefaultExt = '.png'
    $dialog.FileName = 'YatoTweak-PC-Check-{0}.png' -f (Get-Date -Format 'yyyyMMdd-HHmm')
    if ($dialog.ShowDialog($ToolWindow) -ne $true) { return $null }

    $bitmap = New-YatoPcCheckImage -ToolWindow $ToolWindow -Last $Last
    $encoder = if ([System.IO.Path]::GetExtension($dialog.FileName) -in '.jpg', '.jpeg') {
        [System.Windows.Media.Imaging.JpegBitmapEncoder]@{ QualityLevel = 95 }
    } else { [System.Windows.Media.Imaging.PngBitmapEncoder]::new() }
    $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $stream = [System.IO.File]::Create($dialog.FileName)
    try { $encoder.Save($stream) } finally { $stream.Close() }
    try { [System.Windows.Clipboard]::SetImage($bitmap) } catch { Write-Verbose "Clipboard busy: $($_.Exception.Message)" }
    return $dialog.FileName
}

<#
    .SYNOPSIS
        Shows the PC check. Returns $true when the user chose to open Gaming Mode from it.
#>
function Show-YatoPcCheck {
    param([System.Windows.Window]$Owner)

    $pcWindow = New-YatoToolWindow -Owner $Owner -Title (Get-Translation -Key 'PcCheckTitle') -Glyph ([char]0xE9D9) -Subtitle (Get-Translation -Key 'PcCheckSubtitle')
    $pcWindow.SizeToContent = 'Manual'
    $pcWindow.Width = 780
    $pcWindow.Height = [math]::Min(860, [System.Windows.SystemParameters]::WorkArea.Height - 40)
    $listPanel = $pcWindow.FindName('ListPanel')
    $listScroll = $pcWindow.FindName('ListScroll')
    $summaryText = $pcWindow.FindName('SummaryText')
    $scanButton = $pcWindow.FindName('ScanButton')
    $copyButton = $pcWindow.FindName('ActionButton')
    $imageButton = $pcWindow.FindName('ExtraButton')
    $scanButton.Visibility = 'Visible'
    $summaryText.Text = Get-Translation -Key 'PcCheckIdle'

    # Before the first scan, the list shows what the check covers.
    $listPanel.Children.Add((New-YatoGroupHeader -Text (Get-Translation -Key 'PcCheckWillCheck').TrimEnd(':') -Count 8 -Color '#3B9BFF')) | Out-Null
    $covers = [System.Windows.Controls.Primitives.UniformGrid]::new()
    $covers.Columns = 2
    $coverItems = @(
        @([char]0xE7F4, (Get-Translation -Key 'PcCheckDisplays')), @([char]0xE964, (Get-Translation -Key 'PcCheckRam')),
        @([char]0xEDA2, (Get-Translation -Key 'PcCheckDisk' -FormatArgs @($env:SystemDrive.TrimEnd(':')))), @([char]0xF211, (Get-Translation -Key 'PcCheckGpu')),
        @([char]0xE945, (Get-Translation -Key 'PcCheckPower')), @([char]0xE7FC, (Get-Translation -Key 'PcCheckGaming')),
        @([char]0xE7E8, (Get-Translation -Key 'PcCheckStartup')), @([char]0xE74C, (Get-Translation -Key 'OemScanTitle')))
    $index = 0
    foreach ($item in $coverItems) {
        $chip = New-YatoInfoChip -Glyph $item[0] -Value $item[1]
        $chip.Padding = [System.Windows.Thickness]::new(14, 12, 14, 12)
        Start-YatoAppear -Element $chip -Index ($index++)
        $covers.Children.Add($chip) | Out-Null
    }
    $listPanel.Children.Add($covers) | Out-Null

    $actions = @{
        OpenUri     = { param($Uri) Start-Process $Uri }
        GoGaming    = { $script:YatoPcCheckGoGaming = $true; $pcWindow.Close() }
        OpenStartup = { Show-YatoStartupApps -Owner $pcWindow; & $runScan }
        OpenCleanup = { Show-YatoCleanup -Owner $pcWindow; & $runScan }
        SetRefresh  = {
            param($Display)
            if (Set-YatoDisplayRefreshRate -DeviceName $Display.DeviceName -Hz $Display.MaxHz) { & $runScan }
            else { Show-MessageBox -Owner $pcWindow -Title (Get-Translation -Key 'PcCheckTitle') -Message (Get-Translation -Key 'PcCheckDisplayFixFailed') -Icon 'Error' | Out-Null }
        }
    }

    $runScan = {
        $listPanel.Children.Clear()
        Set-YatoStats -Window $pcWindow -Tiles @()
        $copyButton.Visibility = 'Collapsed'
        $imageButton.Visibility = 'Collapsed'
        $summaryText.Text = Get-Translation -Key 'PcCheckRunning'
        Set-YatoScanCircle -Window $pcWindow -Busy -Main (Get-Translation -Key 'PcCheckScanning')
        try {
            $facts = @(Invoke-NonBlocking -TimeoutSeconds 120 -ArgumentList @((Join-Path $PSScriptRoot '../Helpers/Get-YatoPcFacts.ps1'), (Join-Path $PSScriptRoot 'YatoTweak-Extras.ps1')) -ScriptBlock {
                param($FactsScript, $ExtrasScript)
                $ErrorActionPreference = 'SilentlyContinue'  # a missing fact is skipped, never an error dialog
                . $FactsScript
                . $ExtrasScript
                Get-YatoPcFacts
            })[-1]
            $rows = Get-YatoPcCheckRows -Facts $facts -Actions $actions
            $good = @($rows | Where-Object Status -eq 'Good').Count
            $warn = @($rows | Where-Object Status -eq 'Warn').Count
            $bad = @($rows | Where-Object Status -eq 'Bad').Count
            $attention = $warn + $bad
            $color = if ($bad) { '#EF4444' } elseif ($attention) { '#F59E0B' } else { '#22C55E' }
            $ratio = if ($good + $attention) { $good / ($good + $attention) } else { 1 }
            Set-YatoScanCircle -Window $pcWindow -Main "$good/$($good + $attention)" -Sub (Get-Translation -Key 'PcCheckScoreLabel') -Ratio $ratio -Color $color
            Set-YatoStats -Window $pcWindow -Tiles @(
                (New-YatoStatTile -Glyph ([char]0xE73E) -Value $good -Label (Get-Translation -Key 'ToolStatGood') -Color '#22C55E')
                (New-YatoStatTile -Glyph ([char]0xE7BA) -Value $warn -Label (Get-Translation -Key 'ToolStatWarn') -Color '#F59E0B')
                (New-YatoStatTile -Glyph ([char]0xEA39) -Value $bad -Label (Get-Translation -Key 'ToolStatBad') -Color '#EF4444'))
            $summary = Get-Translation -Key $(if ($attention) { 'PcCheckSummary' } else { 'PcCheckSummaryAllGood' }) -FormatArgs @($good, $attention)
            $summaryText.Text = "$summary $(Get-Translation -Key 'PcCheckRescanHint')"

            # System facts as chips at the top of the list; each line of PcCheckSystem is "label: value".
            $ramGB = (@($facts.Ram) | Measure-Object -Property CapacityGB -Sum).Sum
            $gpuNames = (@($facts.Gpus) | ForEach-Object Name) -join ' + '
            $system = Get-Translation -Key 'PcCheckSystem' -FormatArgs @($facts.Cpu, $gpuNames, $ramGB, $facts.Os)
            $systemChips = [System.Windows.Controls.Primitives.UniformGrid]::new()
            $systemChips.Columns = 2
            $systemChips.Margin = [System.Windows.Thickness]::new(0, 0, 0, 6)
            $systemGlyphs = @([char]0xE950, [char]0xF211, [char]0xE964, [char]0xE770)
            $lines = @($system -split "`n")
            for ($i = 0; $i -lt $lines.Count; $i++) {
                $label, $value = $lines[$i] -split ':\s*', 2
                $systemChips.Children.Add((New-YatoInfoChip -Glyph $systemGlyphs[[math]::Min($i, 3)] -Label $label -Value $value)) | Out-Null
            }
            Start-YatoAppear -Element $systemChips -Index 0
            $listPanel.Children.Add($systemChips) | Out-Null
            Add-YatoRows -Panel $listPanel -Rows $rows -Grouped

            # After the new rows are laid out, or the old scroll position can win
            $scroller = $listScroll  # GetNewClosure copies only this scope's variables
            [void]$listScroll.Dispatcher.BeginInvoke([action]{ $scroller.ScrollToTop() }.GetNewClosure(), [System.Windows.Threading.DispatcherPriority]::ContextIdle)
            # Kept for the report buttons and the home page circle
            $script:YatoPcCheckLast = [PSCustomObject]@{ Rows = $rows; Good = $good; Total = $good + $attention; Ratio = $ratio; Color = $color; Summary = $summary; System = $system }
            Set-YatoButtonContent -Button $copyButton -Glyph ([char]0xE8C8) -Text (Get-Translation -Key 'PcCheckCopyReport')
            Set-YatoButtonContent -Button $imageButton -Glyph ([char]0xEB9F) -Text (Get-Translation -Key 'PcCheckSaveImage')
            $copyButton.Visibility = 'Visible'
            $imageButton.Visibility = 'Visible'
        }
        catch {
            Write-Warning "PC check failed: $($_.Exception.Message)"
            $summaryText.Text = Get-Translation -Key 'PcCheckFailed' -FormatArgs @($_.Exception.Message)
            Set-YatoScanCircle -Window $pcWindow -Icon ([char]0xE9D9) -Main (Get-Translation -Key 'PcCheckScan')
        }
    }

    $copyButton.Add_Click({
        try {
            [System.Windows.Clipboard]::SetText((Get-YatoPcCheckReportText -Last $script:YatoPcCheckLast))
            Set-YatoButtonContent -Button $this -Glyph ([char]0xE73E) -Text (Get-Translation -Key 'PcCheckCopied')
        }
        catch { Show-MessageBox -Owner $pcWindow -Title (Get-Translation -Key 'PcCheckTitle') -Message $_.Exception.Message -Icon 'Error' | Out-Null }
    })
    $imageButton.Add_Click({
        try {
            if (Save-YatoPcCheckImage -ToolWindow $pcWindow -Last $script:YatoPcCheckLast) {
                Set-YatoButtonContent -Button $this -Glyph ([char]0xE73E) -Text (Get-Translation -Key 'PcCheckImageSaved')
            }
        }
        catch { Show-MessageBox -Owner $pcWindow -Title (Get-Translation -Key 'PcCheckTitle') -Message $_.Exception.Message -Icon 'Error' | Out-Null }
    })
    $scanButton.Add_Click({ & $runScan })
    $pcWindow.Add_ContentRendered({ [void]$scanButton.Focus() })
    $script:YatoPcCheckGoGaming = $false
    Show-YatoToolWindow -ToolWindow $pcWindow -Owner $Owner
    return [bool]$script:YatoPcCheckGoGaming
}

<#
    .SYNOPSIS
        Lists the programs that start with Windows; each switch turns one on or off right away.
#>
function Show-YatoStartupApps {
    param([System.Windows.Window]$Owner)

    $startupWindow = New-YatoToolWindow -Owner $Owner -Title (Get-Translation -Key 'StartupTitle') -Glyph ([char]0xE7E8) -Subtitle (Get-Translation -Key 'HomeStartupAppsBtnTooltip')
    $listPanel = $startupWindow.FindName('ListPanel')
    $startupWindow.FindName('SummaryText').Text = Get-Translation -Key 'StartupSummary'
    $kindKeys = @{ User = 'StartupKindUser'; Machine = 'StartupKindMachine'; Store = 'StartupKindStore' }

    $items = @(Get-YatoStartupItems)
    $updateStats = {
        $on = @($items | Where-Object Enabled).Count
        Set-YatoStats -Window $startupWindow -Tiles @(
            (New-YatoStatTile -Glyph ([char]0xE7E8) -Value $on -Label (Get-Translation -Key 'StartupStatOn') -Color '#3B9BFF')
            (New-YatoStatTile -Glyph ([char]0xE738) -Value ($items.Count - $on) -Label (Get-Translation -Key 'StartupStatOff') -Color '#8A94A6'))
    }
    # A program that is off fades, except its switch.
    $setLook = { param($Row, [bool]$On) $Row.Child.Children[0].Opacity = $Row.Tag.Texts.Opacity = $(if ($On) { 1 } else { 0.5 }) }
    if ($items.Count -eq 0) { $listPanel.Children.Add((New-YatoText -Text (Get-Translation -Key 'StartupEmpty'))) | Out-Null }
    else { & $updateStats }

    $index = 0
    foreach ($item in $items) {
        $row = New-YatoResultRow -Title $item.Name -Detail (Get-Translation -Key $kindKeys[$item.Kind]) -Image (Get-YatoAppIcon -Command $item.Command) -Glyph ([char]0xE74C)
        # The command line, left to right so paths and quotes read correctly in Arabic too
        $commandText = New-YatoText -Text $item.Command -Size 12 -Opacity 0.55
        $commandText.FlowDirection = 'LeftToRight'
        $commandText.TextAlignment = if ($startupWindow.FlowDirection -eq 'RightToLeft') { 'Right' } else { 'Left' }
        $commandText.TextWrapping = 'NoWrap'
        $commandText.TextTrimming = 'CharacterEllipsis'
        $commandText.ToolTip = $item.Command
        $commandText.Margin = [System.Windows.Thickness]::new(0, 4, 0, 0)
        $row.Tag.Texts.Children.Add($commandText) | Out-Null
        & $setLook $row $item.Enabled
        $toggle = Add-YatoRowToggle -Row $row -Checked $item.Enabled -Tag $item -Name $item.Name -Label (Get-Translation -Key $(if ($item.Enabled) { 'StartupOn' } else { 'StartupOff' }))
        $toggle.Add_Click({
            $wanted = [bool]$this.IsChecked
            try {
                Set-YatoStartupItemEnabled -Item $this.Tag -Enabled $wanted
                $this.Tag.Enabled = $wanted
                $this.Content = Get-Translation -Key $(if ($wanted) { 'StartupOn' } else { 'StartupOff' })
                & $setLook $this.Parent.Parent $wanted
                & $updateStats
            }
            catch {
                $this.IsChecked = -not $wanted
                Show-MessageBox -Owner $startupWindow -Title (Get-Translation -Key 'StartupTitle') -Message (Get-Translation -Key 'StartupChangeFailed' -FormatArgs @($_.Exception.Message)) -Icon 'Error' | Out-Null
            }
        })
        Start-YatoAppear -Element $row -Index ($index++)
        $listPanel.Children.Add($row) | Out-Null
    }

    Show-YatoToolWindow -ToolWindow $startupWindow -Owner $Owner
}

<#
    .SYNOPSIS
        Asks GitHub in the background whether a newer release exists and, if so, shows the home banner.
        Does nothing until $script:UpdateRepo is set.
#>
function Start-YatoUpdateCheck {
    param([System.Windows.Window]$Window)

    if ($script:UpdateRepo -notmatch '^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$') { return }
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
        param($Repo)
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -Headers @{ 'User-Agent' = 'YatoTweak' } -TimeoutSec 10 -UseBasicParsing
        [PSCustomObject]@{ Tag = [string]$release.tag_name; Url = [string]$release.html_url }
    }.ToString()).AddArgument($script:UpdateRepo)
    $script:YatoUpdateCheck = @{ PowerShell = $ps; Handle = $ps.BeginInvoke(); Window = $Window; Timer = [System.Windows.Threading.DispatcherTimer]::new() }
    $script:YatoUpdateCheck.Timer.Interval = [TimeSpan]::FromSeconds(1)
    $script:YatoUpdateCheck.Timer.Add_Tick({
        $check = $script:YatoUpdateCheck
        if (-not $check.Handle.IsCompleted) { return }
        $check.Timer.Stop()
        try {
            $release = @($check.PowerShell.EndInvoke($check.Handle))[0]
            $latest = [version]($release.Tag.TrimStart('vV'))
            $current = [version](($script:Version -split ' ')[0])
            if ($latest -gt $current -and $release.Url -match '^https://github\.com/') {
                $banner = $check.Window.FindName('HomeUpdateBanner')
                $check.Window.FindName('HomeUpdateBannerText').Text = Get-Translation -Key 'UpdateAvailable' -FormatArgs @($latest.ToString())
                $banner.Tag = $release.Url
                $banner.Visibility = 'Visible'
            }
        }
        catch { Write-Verbose "Update check failed: $($_.Exception.Message)" }
        finally { $check.PowerShell.Dispose() }
    })
    $script:YatoUpdateCheck.Timer.Start()
}

<#
    .SYNOPSIS
        Tests the applied tweaks (AppliedTweaks.json, else LastUsedSettings.json) against the system and lists
        the ones Windows has put back. Returns their feature ids when the user chose to apply them
        again, so the caller can load them on the tweaks page.
#>
function Show-YatoAfterUpdateCheck {
    param([System.Windows.Window]$Owner)

    $checkWindow = New-YatoToolWindow -Owner $Owner -Title (Get-Translation -Key 'AfterUpdateTitle') -Glyph ([char]0xE895) -Subtitle (Get-Translation -Key 'HomeAfterUpdateDesc')
    $listPanel = $checkWindow.FindName('ListPanel')
    $summaryText = $checkWindow.FindName('SummaryText')
    $detailText = $checkWindow.FindName('DetailText')
    $reapplyButton = $checkWindow.FindName('ActionButton')
    Set-YatoButtonContent -Button $reapplyButton -Glyph ([char]0xE72C) -Text (Get-Translation -Key 'AfterUpdateReapply')
    $checkWindow.FindName('ScanButton').Visibility = 'Visible'
    $script:YatoReapplyIds = @()

    $runCheck = {
        $listPanel.Children.Clear()
        Set-YatoStats -Window $checkWindow -Tiles @()
        $reapplyButton.Visibility = 'Collapsed'
        $detailText.Visibility = 'Collapsed'
        # All tweaks applied so far; older versions only kept the last run.
        $sourcePath = if (Test-Path $script:AppliedTweaksFilePath) { $script:AppliedTweaksFilePath } else { $script:SavedSettingsFilePath }
        $saved = if (Test-Path $sourcePath) { Import-JsonFile -filePath $sourcePath -expectedVersion '1.0' } else { $null }

        # Only tweaks shown on the tweaks page can be applied again from there.
        $shown = $null
        if ($Owner -and $script:UiControlMappings) {
            $shown = @{}
            foreach ($name in $script:UiControlMappings.Keys) {
                $control = $Owner.FindName($name)
                if (-not $control -or $control.Visibility -ne 'Visible') { continue }
                $mapping = $script:UiControlMappings[$name]
                $featureIds = if ($mapping.Type -eq 'group') { @($mapping.Values | ForEach-Object { $_.FeatureIds }) } else { @($mapping.FeatureId) }
                foreach ($featureId in $featureIds) { $shown[$featureId] = $true }
            }
        }
        # Actions such as removing apps leave no state to compare, so only state tweaks are tested.
        $checkable = 'DisableWidgets', 'DisableStoreSearchSuggestions', 'EnableWindowsSandbox', 'EnableWindowsSubsystemForLinux'
        $ids = @(@($saved.Settings) | Where-Object {
            $_ -and $_.Value -eq $true -and $script:Features[$_.Name] -and
            ($script:Features[$_.Name].RegistryKey -or $_.Name -in $checkable) -and (-not $shown -or $shown[$_.Name])
        } | ForEach-Object { [string]$_.Name })

        if ($ids.Count -eq 0) {
            $summaryText.Text = Get-Translation -Key 'AfterUpdateNone'
            Set-YatoScanCircle -Window $checkWindow -Icon ([char]0xE895) -Main (Get-Translation -Key 'PcCheckScan')
            return
        }

        $results = @(foreach ($id in $ids) {
            $applied = $false
            try { $applied = [bool](Test-FeatureApplied -FeatureId $id) } catch { }
            $label = Get-Translation -Key $id -Field 'Label' -Section 'Features'
            [PSCustomObject]@{ Id = $id; Applied = $applied; Label = $(if ($label) { $label } else { $id }) }
        })
        $reverted = @($results | Where-Object { -not $_.Applied })
        Add-YatoRows -Panel $listPanel -Grouped -Rows @(foreach ($result in @($reverted) + @($results | Where-Object Applied)) {
            [PSCustomObject]@{
                Status = if ($result.Applied) { 'Good' } else { 'Warn' }
                Title  = $result.Label
                Detail = Get-Translation -Key $(if ($result.Applied) { 'AfterUpdateStillRow' } else { 'AfterUpdateRevertedRow' })
                Glyph  = [char]0xE713
            }
        })

        $kept = $ids.Count - $reverted.Count
        Set-YatoScanCircle -Window $checkWindow -Main "$kept/$($ids.Count)" -Sub (Get-Translation -Key 'AfterUpdateSub') -Ratio ($kept / $ids.Count) -Color $(if ($reverted.Count) { '#F59E0B' } else { '#22C55E' })
        Set-YatoStats -Window $checkWindow -Tiles @(
            (New-YatoStatTile -Glyph ([char]0xE73E) -Value $kept -Label (Get-Translation -Key 'AfterUpdateSub') -Color '#22C55E')
            (New-YatoStatTile -Glyph ([char]0xE7BA) -Value $reverted.Count -Label (Get-Translation -Key 'AfterUpdateStatReverted') -Color '#F59E0B'))
        $summaryText.Text = if ($reverted.Count) { Get-Translation -Key 'AfterUpdateReverted' -FormatArgs @($reverted.Count) } else { Get-Translation -Key 'AfterUpdateAllGood' }
        $lastApplied = (Get-Item -LiteralPath $sourcePath).LastWriteTime.ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)
        $detailText.Text = Get-Translation -Key 'AfterUpdateLastApplied' -FormatArgs @($lastApplied, $ids.Count)
        $detailText.Visibility = 'Visible'
        $script:YatoAfterUpdateReverted = @($reverted | ForEach-Object Id)
        if ($reverted.Count) { $reapplyButton.Visibility = 'Visible' }
    }

    $checkWindow.FindName('ScanButton').Add_Click({ & $runCheck })
    $reapplyButton.Add_Click({
        $script:YatoReapplyIds = $script:YatoAfterUpdateReverted
        [System.Windows.Window]::GetWindow($this).Close()
    })
    $checkWindow.Add_ContentRendered({ & $runCheck })
    Show-YatoToolWindow -ToolWindow $checkWindow -Owner $Owner
    return @($script:YatoReapplyIds | Where-Object { $_ })
}

<#
    .SYNOPSIS
        Turns the measured connection into result rows: connection type, one row per region
        (nearest first, with a ping bar and the samples as a small chart) and the DNS comparison.
#>
function Get-YatoNetworkRows {
    param($Facts, [hashtable]$Actions, [bool]$DnsBackupExists)

    $t = { param($Key, [object[]]$FormatArgs) Get-Translation -Key $Key -FormatArgs $FormatArgs }
    $rows = [System.Collections.Generic.List[object]]::new()
    # $glyph is set before each part below; $add picks it up for the row icon.
    $add = { param($Status, $Title, $Detail, $Advice, $ActionLabel, $ActionTag) $rows.Add([PSCustomObject]@{ Status = $Status; Title = $Title; Detail = $Detail; Advice = $Advice; ActionLabel = $ActionLabel; ActionTag = $ActionTag; Glyph = $glyph }) }

    $adapter = $Facts.Adapter
    $glyph = if ($adapter.Kind -eq 'Wifi') { [char]0xE701 } else { [char]0xE839 }
    if (-not $adapter) {
        & $add 'Bad' (& $t 'NetConnection') (& $t 'NetNoAdapter') $null
        return $rows.ToArray()
    }
    switch ($adapter.Kind) {
        'Wired' { & $add 'Good' (& $t 'NetConnection') (& $t 'NetWired' @($adapter.LinkSpeed)) $null }
        'Wifi'  { & $add 'Warn' (& $t 'NetConnection') (& $t 'NetWifi' @($adapter.LinkSpeed)) (& $t 'NetWifiAdvice') }
        default { & $add 'Info' (& $t 'NetConnection') (& $t 'NetOther' @($adapter.Name, $adapter.LinkSpeed)) $null }
    }

    # The home router. Steady here but jumpy at the servers means the trouble is past the home.
    # A router that blocks ping gets no row.
    $router = $Facts.Router
    $homeSteady = $false
    if ($router -and $router.Ping -ge 0) {
        $glyph = [char]0xEC05
        $homeSteady = $router.Jitter -le 5 -and $router.Max -le 30 -and $router.Loss -eq 0
        & $add $(if ($homeSteady) { 'Good' } else { 'Warn' }) (& $t 'NetRouter') (& $t 'NetRouterDetail' @($router.Ping, $router.Max, $router.Jitter, $router.Loss)) $(if (-not $homeSteady) { & $t 'NetRouterBad' })
        # The bar shows the highest spike, full at 50 ms.
        $rows[$rows.Count - 1] | Add-Member -NotePropertyMembers @{
            Meter      = [math]::Min(1.0, $router.Max / 50)
            MeterColor = if ($homeSteady) { '#22C55E' } elseif ($router.Loss -gt 0 -or $router.Max -gt 100) { '#EF4444' } else { '#F59E0B' }
            Samples    = @($router.Samples)
        }
    }

    # Card settings that cost a steady ping, with a fix button (the same change as the Custom mode tweak).
    $nic = $Facts.Nic
    if ($nic -and @($nic.Pending).Count) {
        $glyph = [char]0xE9E9
        $names = @(foreach ($setting in $nic.Pending) {
            switch ($setting.Type) {
                'PowerPlan' { & $t 'NetNicPowerPlan' }
                default     { if ($nic.Kind -eq 'Wifi') { "$($setting.Name): $($setting.Current)" } else { $setting.Name } }
            }
        })
        & $add 'Warn' (& $t 'NetNic') (& $t 'NetNicDetail' @($names -join " $([char]0xB7) ")) (& $t "NetNic$($nic.Kind)Advice") (& $t 'NetNicFix') @{ Action = $Actions.FixNic; Argument = $nic.Kind }
    }
    elseif ($nic) {
        # Shown even when there is nothing to fix, so the user sees the card was checked.
        $glyph = [char]0xE9E9
        & $add 'Good' (& $t 'NetNic') (& $t "NetNicGood$($nic.Kind)") $null
    }

    # Regions, nearest first. A region that does not answer is grey, not red: it may simply be far or blocked.
    # Jitter up to 20 ms is fine for games. Each tip is shown once, on the first row it applies to.
    $glyph = [char]0xE774
    $answering = @($Facts.Servers | Where-Object { $_.Ping -ge 0 } | Sort-Object Ping)
    $jitterTip = & $t $(if ($homeSteady) { 'NetJitterFromProvider' } elseif ($adapter.Kind -eq 'Wifi') { 'NetJitterHigh' } else { 'NetJitterHighWired' })
    $tipsShown = @{}
    foreach ($server in $answering + @($Facts.Servers | Where-Object { $_.Ping -lt 0 })) {
        $title = & $t 'NetServer' @((& $t "NetRegion$($server.Key)"))
        if ($server.Ping -lt 0) { & $add 'Off' $title (& $t 'NetServerFailed') $null; continue }
        $advice = @()
        if ([object]::ReferenceEquals($server, $answering[0])) { $advice += & $t 'NetNearest' }
        if ($server.Jitter -gt 20 -and -not $tipsShown.Jitter) { $advice += $jitterTip; $tipsShown.Jitter = $true }
        if ($server.Loss -gt 0 -and -not $tipsShown.Loss) { $advice += & $t 'NetLoss'; $tipsShown.Loss = $true }
        $status = if ($server.Jitter -gt 20 -or $server.Loss -gt 0) { 'Warn' } else { 'Good' }
        & $add $status $title (& $t 'NetServerDetail' @($server.Ping, $server.Jitter, $server.Loss)) ($advice -join "`n")
        # The bar is full at 150 ms; its colour says how the ping feels in games.
        $rows[$rows.Count - 1] | Add-Member -NotePropertyMembers @{
            Meter      = [math]::Min(1.0, $server.Ping / 150)
            MeterColor = if ($server.Ping -le 70) { '#22C55E' } elseif ($server.Ping -le 120) { '#F59E0B' } else { '#EF4444' }
            Samples    = @($server.Samples)
        }
    }

    # DNS: honest about what it changes. It is information, never counted as a problem.
    $glyph = [char]0xE909
    $dns = $Facts.Dns
    if ($dns) {
        $ms = { param($Value) if ($Value -ge 0) { $Value } else { '?' } }
        $currentName = if (@($dns.Servers).Count) { @($dns.Servers) -join ', ' } else { '?' }
        if (-not $dns.Static) { $currentName = "$(& $t 'NetDnsAuto'): $currentName" }
        $detail = & $t 'NetDnsDetail' @($currentName, (& $ms $dns.CurrentMs), (& $ms $dns.CloudflareMs), (& $ms $dns.GoogleMs))
        $candidates = @(
            [PSCustomObject]@{ Name = 'Cloudflare'; Ms = $dns.CloudflareMs; Servers = @('1.1.1.1', '1.0.0.1') }
            [PSCustomObject]@{ Name = 'Google'; Ms = $dns.GoogleMs; Servers = @('8.8.8.8', '8.8.4.4') }
        ) | Where-Object { $_.Ms -ge 0 -and @($dns.Servers) -notcontains $_.Servers[0] } | Sort-Object Ms
        $better = @($candidates | Where-Object { $dns.CurrentMs -ge 0 -and $_.Ms + 15 -le $dns.CurrentMs })[0]
        $advice = @()
        if ($better) { $advice += & $t 'NetDnsSlower' @($better.Name, ($dns.CurrentMs - $better.Ms)) }
        $advice += & $t 'NetDnsAdvice'
        if ($better) {
            $choice = [PSCustomObject]@{ Index = $adapter.Index; Servers = $better.Servers; Static = $dns.Static; Previous = @($dns.Servers) }
            & $add 'Info' (& $t 'NetDns') $detail ($advice -join "`n") (& $t 'NetDnsUse' @($better.Name)) @{ Action = $Actions.SetDns; Argument = $choice }
        }
        elseif ($DnsBackupExists) { & $add 'Info' (& $t 'NetDns') $detail ($advice -join "`n") (& $t 'NetDnsRestore') @{ Action = $Actions.RestoreDns; Argument = $null } }
        else { & $add 'Info' (& $t 'NetDns') $detail ($advice -join "`n") }
    }
    return $rows.ToArray()
}

<#
    .SYNOPSIS
        The ping under load row: how much the ping rises while the line is full (bufferbloat), graded
        like common speed tests: under 5 ms excellent, 30 very good, 60 good, 200 poor, more bad.
        $null when there is no idle or loaded ping.
#>
function Get-YatoLoadedLatencyRow {
    param([double]$IdleMs, $Down, $Up)

    $loaded = @(@($Down.LoadedMs, $Up.LoadedMs) | Where-Object { $null -ne $_ -and $_ -ge 0 })
    if ($IdleMs -lt 0 -or -not $loaded.Count) { return $null }
    $bloat = [math]::Max(0, [math]::Round(($loaded | Measure-Object -Maximum).Maximum - $IdleMs))
    $grade, $status, $color = if ($bloat -lt 5) { 'APlus', 'Good', '#22C55E' } elseif ($bloat -lt 30) { 'A', 'Good', '#22C55E' } elseif ($bloat -lt 60) { 'B', 'Warn', '#F59E0B' } elseif ($bloat -lt 200) { 'C', 'Warn', '#F59E0B' } else { 'D', 'Bad', '#EF4444' }
    $ms = { param($Value) if ($null -ne $Value -and $Value -ge 0) { $Value } else { '?' } }
    return [PSCustomObject]@{
        Status     = $status
        Title      = Get-Translation -Key 'NetLoaded'
        Detail     = Get-Translation -Key 'NetLoadedDetail' -FormatArgs @($IdleMs, (& $ms $Down.LoadedMs), (& $ms $Up.LoadedMs), $bloat, (Get-Translation -Key "NetGrade$grade"))
        Advice     = if ($status -ne 'Good') { Get-Translation -Key 'NetLoadedAdvice' } else { $null }
        Glyph      = [char]0xE916
        Meter      = [math]::Min(1.0, $bloat / 200)
        MeterColor = $color
        Samples    = @(@($Down.LoadedSamples) + @($Up.LoadedSamples) | Where-Object { $null -ne $_ })
    }
}

<#
    .SYNOPSIS
        Shows the connection check: ping, jitter and loss to game regions and the home router,
        download and upload speed with the ping under load, network card settings with a fix, and
        the DNS comparison with a one-click switch that can be undone.
#>
function Show-YatoNetworkCheck {
    param([System.Windows.Window]$Owner)

    $netWindow = New-YatoToolWindow -Owner $Owner -Title (Get-Translation -Key 'NetTitle') -Glyph ([char]0xE701) -Subtitle (Get-Translation -Key 'HomeNetworkDesc')
    $netWindow.Width = 760
    # As tall as the screen allows, so the results show without much scrolling. The window grows around
    # its centre when the results come in, so it does not run off the bottom of the screen.
    $netWindow.MaxHeight = [math]::Min(1100, [System.Windows.SystemParameters]::WorkArea.Height - 40)
    $netWindow.Add_SizeChanged({
        param($window, $e)
        if ($e.HeightChanged -and $e.PreviousSize.Height -gt 0) { $window.Top -= ($e.NewSize.Height - $e.PreviousSize.Height) / 2 }
    })
    $listPanel = $netWindow.FindName('ListPanel')
    $summaryText = $netWindow.FindName('SummaryText')
    $detailText = $netWindow.FindName('DetailText')
    $netWindow.FindName('ScanButton').Visibility = 'Visible'
    Set-YatoScanCircle -Window $netWindow -Icon ([char]0xE701) -Main (Get-Translation -Key 'PcCheckScan')
    $summaryText.Text = Get-Translation -Key 'NetIdle'
    $factsPath = Join-Path $PSScriptRoot '../Helpers/Get-YatoPcFacts.ps1'
    $dnsBackupPath = Join-Path $script:UserDataPath 'DnsBefore.json'
    # Regional data centres that answer on port 443, close to where game servers for the region run
    $servers = @(
        [PSCustomObject]@{ Key = 'Uae'; HostName = 'dynamodb.me-central-1.amazonaws.com' }
        [PSCustomObject]@{ Key = 'Frankfurt'; HostName = 'dynamodb.eu-central-1.amazonaws.com' }
        [PSCustomObject]@{ Key = 'Paris'; HostName = 'dynamodb.eu-west-3.amazonaws.com' }
        [PSCustomObject]@{ Key = 'London'; HostName = 'dynamodb.eu-west-2.amazonaws.com' }
    )
    $whatIf = $script:Params -and $script:Params.ContainsKey('WhatIf')

    $actions = @{
        SetDns = {
            param($Choice)
            try {
                if (-not $whatIf) {
                    # Remember the servers from before the first switch, so "restore" puts them back exactly.
                    if (-not (Test-Path $dnsBackupPath)) {
                        $previous = if ($Choice.Static) { @($Choice.Previous) } else { @() }
                        ConvertTo-Json -InputObject @{ InterfaceIndex = $Choice.Index; Servers = $previous } | Set-Content -Path $dnsBackupPath -Encoding UTF8
                    }
                    Set-YatoDnsServers -InterfaceIndex $Choice.Index -Servers $Choice.Servers
                }
                & $runScan
            }
            catch { Show-MessageBox -Owner $netWindow -Title (Get-Translation -Key 'NetTitle') -Message (Get-Translation -Key 'NetDnsFailed' -FormatArgs @($_.Exception.Message)) -Icon 'Error' | Out-Null }
        }
        RestoreDns = {
            try {
                if (-not $whatIf) {
                    $before = Get-Content -Path $dnsBackupPath -Raw | ConvertFrom-Json
                    Set-YatoDnsServers -InterfaceIndex $before.InterfaceIndex -Servers @($before.Servers | Where-Object { $_ })
                    Remove-Item -LiteralPath $dnsBackupPath
                }
                & $runScan
            }
            catch { Show-MessageBox -Owner $netWindow -Title (Get-Translation -Key 'NetTitle') -Message (Get-Translation -Key 'NetDnsFailed' -FormatArgs @($_.Exception.Message)) -Icon 'Error' | Out-Null }
        }
        # The card restarts, so the connection drops for a few seconds; no rescan right away.
        FixNic = {
            param($Kind)
            $button = $this
            $button.IsEnabled = $false
            $ok = $false
            try {
                $ok = [bool]@(Invoke-NonBlocking -TimeoutSeconds 90 -ArgumentList @($factsPath, $Kind, [bool]$whatIf) -ScriptBlock {
                    param($FactsScript, $Kind, $Preview)
                    . $FactsScript
                    Set-YatoNicTuning -Kind $Kind -Preview:$Preview
                })[-1]
            }
            catch { Write-Warning "Network card change failed: $($_.Exception.Message)" }
            if ($ok) { Set-YatoButtonContent -Button $button -Glyph ([char]0xE73E) -Text (Get-Translation -Key 'NetNicFixed') }
            else {
                $button.IsEnabled = $true
                Show-MessageBox -Owner $netWindow -Title (Get-Translation -Key 'NetTitle') -Message (Get-Translation -Key 'NetNicFailed') -Icon 'Error' | Out-Null
            }
        }
    }

    $runScan = {
        $listPanel.Children.Clear()
        $detailText.Visibility = 'Collapsed'
        $tiles = @{
            Jitter = New-YatoStatTile -Glyph ([char]0xE9D9) -Value '...' -Label (Get-Translation -Key 'NetStatJitter')
            Down   = New-YatoStatTile -Glyph ([char]0xE896) -Value '...' -Label (Get-Translation -Key 'NetStatDown') -Color '#22C55E'
            Up     = New-YatoStatTile -Glyph ([char]0xE898) -Value '...' -Label (Get-Translation -Key 'NetStatUp') -Color '#A78BFA'
        }
        Set-YatoStats -Window $netWindow -Tiles @($tiles.Down, $tiles.Up, $tiles.Jitter)
        $summaryText.Text = Get-Translation -Key 'NetRunning'
        Set-YatoScanCircle -Window $netWindow -Busy -Main (Get-Translation -Key 'NetPhasePing')
        try {
            $facts = @(Invoke-NonBlocking -TimeoutSeconds 120 -ArgumentList @($factsPath, $servers) -ScriptBlock {
                param($FactsScript, $Servers)
                $ErrorActionPreference = 'SilentlyContinue'
                . $FactsScript
                Get-YatoNetworkFacts -Servers $Servers
            })[-1]
            $rows = @(Get-YatoNetworkRows -Facts $facts -Actions $actions -DnsBackupExists (Test-Path $dnsBackupPath))
            Add-YatoRows -Panel $listPanel -Rows $rows
            $nearest = @($facts.Servers | Where-Object { $_.Ping -ge 0 } | Sort-Object Ping)[0]
            $tiles.Jitter.Tag.Text = if ($nearest) { "$($nearest.Jitter) ms" } else { '?' }

            # Speed comes after the ping, so its test traffic does not disturb the ping.
            $speedNote = $null
            if ($nearest) {
                $summaryText.Text = Get-Translation -Key 'NetSpeedRunning'
                $speeds = @{}
                foreach ($direction in 'Down', 'Up') {
                    Set-YatoScanCircle -Window $netWindow -Busy -Main (Get-Translation -Key "NetStat$direction")
                    $speed = @(Invoke-NonBlocking -TimeoutSeconds 60 -ArgumentList @($factsPath, $direction) -ScriptBlock {
                        param($FactsScript, $Direction)
                        $ErrorActionPreference = 'SilentlyContinue'
                        . $FactsScript
                        # The idle ping to the speed test server is the baseline for the ping under load.
                        $idle = if ($Direction -eq 'Down') { Measure-YatoTcpLatency } else { -1 }
                        Measure-YatoSpeed -Direction $Direction | Add-Member -NotePropertyName IdleMs -NotePropertyValue $idle -PassThru
                    })[-1]
                    $speeds[$direction] = $speed
                    $tiles[$direction].Tag.Text = if ($speed.Mbps -ge 0) { "$($speed.Mbps) Mbps" } else { '?' }
                    if ($speed.Busy) { $speedNote = Get-Translation -Key 'NetSpeedBusy' }
                    elseif ($speed.Mbps -lt 0 -and -not $speedNote) { $speedNote = Get-Translation -Key 'NetSpeedFailed' }
                }
                # Below the regions, above the DNS row
                $loadedRow = Get-YatoLoadedLatencyRow -IdleMs $(if ($null -ne $speeds.Down.IdleMs) { $speeds.Down.IdleMs } else { -1 }) -Down $speeds.Down -Up $speeds.Up
                if ($loadedRow) {
                    $rows += $loadedRow
                    Add-YatoRows -Panel $listPanel -Rows @($loadedRow) -At $(if ($facts.Dns) { $listPanel.Children.Count - 1 } else { $listPanel.Children.Count })
                }
            }
            else { $tiles.Down.Tag.Text = $tiles.Up.Tag.Text = '?' }

            $good = @($rows | Where-Object Status -eq 'Good').Count
            $attention = @($rows | Where-Object { $_.Status -in 'Warn', 'Bad' }).Count
            if ($nearest) {
                $color = if (@($rows | Where-Object Status -eq 'Bad').Count) { '#EF4444' } elseif ($attention) { '#F59E0B' } else { '#22C55E' }
                Set-YatoScanCircle -Window $netWindow -Main "$($nearest.Ping) ms" -Sub (Get-Translation -Key 'NetNearestSub') -Ratio $(if ($good + $attention) { $good / ($good + $attention) } else { 1 }) -Color $color
                $nearestName = "$(Get-Translation -Key "NetRegion$($nearest.Key)") ($([char]0x200E)$($nearest.Ping) ms)"  # the mark keeps "51 ms" in order on Arabic pages
                $summaryText.Text = if ($attention) { Get-Translation -Key 'NetSummary' -FormatArgs @($nearestName, $attention) } else { Get-Translation -Key 'NetSummaryAllGood' -FormatArgs @($nearestName) }
            }
            else {
                Set-YatoScanCircle -Window $netWindow -Icon ([char]0xE701) -Main (Get-Translation -Key 'PcCheckScan')
                $summaryText.Text = Get-Translation -Key 'NetSummaryFailed'
            }
            $detailText.Text = (@($speedNote, (Get-Translation -Key 'NetHonest')) | Where-Object { $_ }) -join "`n"
            $detailText.Visibility = 'Visible'
        }
        catch {
            Write-Warning "Connection check failed: $($_.Exception.Message)"
            $summaryText.Text = Get-Translation -Key 'PcCheckFailed' -FormatArgs @($_.Exception.Message)
            Set-YatoScanCircle -Window $netWindow -Icon ([char]0xE701) -Main (Get-Translation -Key 'PcCheckScan')
        }
    }

    $netWindow.FindName('ScanButton').Add_Click({ & $runScan })
    $netWindow.Add_ContentRendered({ [void]$netWindow.FindName('ScanButton').Focus() })
    Show-YatoToolWindow -ToolWindow $netWindow -Owner $Owner
}

<#
    .SYNOPSIS
        Formats a byte count as KB, MB or GB.
#>
function Format-YatoSize {
    param([double]$Bytes)

    $culture = [Globalization.CultureInfo]::InvariantCulture
    if ($Bytes -ge 1GB) { return [string]::Format($culture, '{0:0.0} GB', $Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return [string]::Format($culture, '{0:0} MB', $Bytes / 1MB) }
    return [string]::Format($culture, '{0:0} KB', $Bytes / 1KB)
}

<#
    .SYNOPSIS
        Shows the safe cleanup: sizes each target first, then deletes the checked ones after the
        user confirms the total. Deleted files cannot be recovered.
#>
function Show-YatoCleanup {
    param([System.Windows.Window]$Owner)

    $cleanWindow = New-YatoToolWindow -Owner $Owner -Title (Get-Translation -Key 'CleanTitle') -Glyph ([char]0xE74D) -Subtitle (Get-Translation -Key 'HomeCleanupDesc')
    $listPanel = $cleanWindow.FindName('ListPanel')
    $summaryText = $cleanWindow.FindName('SummaryText')
    $deleteButton = $cleanWindow.FindName('ActionButton')
    $cleanWindow.FindName('ScanButton').Visibility = 'Visible'
    $summaryText.Text = Get-Translation -Key 'CleanSummary'
    $factsPath = Join-Path $PSScriptRoot '../Helpers/Get-YatoPcFacts.ps1'
    $toggles = [System.Collections.Generic.List[object]]::new()
    $glyphs = @{ UserTemp = [char]0xE8B7; WindowsTemp = [char]0xE770; Updates = [char]0xE895; Dumps = [char]0xE9F9; Delivery = [char]0xE896 }

    $updateTotal = {
        $bytes = [long]0
        foreach ($toggle in $toggles) { if ($toggle.IsChecked) { $bytes += $toggle.Tag.Bytes } }
        $deleteButton.Tag = $bytes
        Set-YatoButtonContent -Button $deleteButton -Glyph ([char]0xE74D) -Text (Get-Translation -Key 'CleanDeleteBtn' -FormatArgs @((Format-YatoSize $bytes)))
        $deleteButton.IsEnabled = $bytes -gt 0
        Set-YatoScanCircle -Window $cleanWindow -Main (Format-YatoSize $bytes) -Sub (Get-Translation -Key 'CleanSub') -Ratio $(if ($bytes) { 1 } else { -1 }) -Color '#3B9BFF'
    }

    $runMeasure = {
        $listPanel.Children.Clear()
        $toggles.Clear()
        $deleteButton.Visibility = 'Collapsed'
        Set-YatoScanCircle -Window $cleanWindow -Busy -Main (Get-Translation -Key 'CleanMeasuring')
        try {
            $sizes = @(Invoke-NonBlocking -TimeoutSeconds 300 -ArgumentList @($factsPath) -ScriptBlock {
                param($FactsScript)
                $ErrorActionPreference = 'SilentlyContinue'
                . $FactsScript
                foreach ($target in Get-YatoCleanupTargets) {
                    $size = Invoke-YatoCleanupTarget -Paths $target.Paths
                    [PSCustomObject]@{ Key = $target.Key; Paths = $target.Paths; Bytes = $size.Bytes; Files = $size.Files }
                }
            })
            $found = ($sizes | Measure-Object -Property Bytes -Sum).Sum
            $files = ($sizes | Measure-Object -Property Files -Sum).Sum
            Set-YatoStats -Window $cleanWindow -Tiles @(
                (New-YatoStatTile -Glyph ([char]0xE721) -Value (Format-YatoSize $found) -Label (Get-Translation -Key 'CleanStatFound'))
                (New-YatoStatTile -Glyph ([char]0xE7C3) -Value $files -Label (Get-Translation -Key 'CleanStatFiles') -Color '#22E1FF'))
            $index = 0
            foreach ($size in $sizes) {
                $detail = if ($size.Files) { Get-Translation -Key 'CleanSize' -FormatArgs @((Format-YatoSize $size.Bytes), $size.Files) } else { Get-Translation -Key 'CleanEmpty' }
                $title = Get-Translation -Key "Clean$($size.Key)"
                # The bar shows this target's share of everything found.
                $row = New-YatoResultRow -Status $(if ($size.Files) { 'Info' } else { 'Good' }) -Title $title -Detail $detail -Advice (Get-Translation -Key "Clean$($size.Key)Desc") -Glyph $glyphs[$size.Key] -Meter $(if ($found) { $size.Bytes / $found } else { -1 })
                $toggle = Add-YatoRowToggle -Row $row -Checked ($size.Files -gt 0) -Tag $size -Name $title
                $toggle.IsEnabled = $size.Files -gt 0
                $toggle.Add_Click({ & $updateTotal })
                $toggles.Add($toggle)
                Start-YatoAppear -Element $row -Index ($index++)
                $listPanel.Children.Add($row) | Out-Null
            }
            $deleteButton.Visibility = 'Visible'
            & $updateTotal
        }
        catch {
            Write-Warning "Cleanup measure failed: $($_.Exception.Message)"
            $summaryText.Text = Get-Translation -Key 'PcCheckFailed' -FormatArgs @($_.Exception.Message)
            Set-YatoScanCircle -Window $cleanWindow -Icon ([char]0xE74D) -Main (Get-Translation -Key 'PcCheckScan')
        }
    }

    $deleteButton.Add_Click({
        $total = Format-YatoSize ([long]$deleteButton.Tag)
        $answer = Show-MessageBox -Owner $cleanWindow -Title (Get-Translation -Key 'CleanTitle') -Message (Get-Translation -Key 'CleanConfirm' -FormatArgs @($total)) -Button 'YesNo' -Icon 'Warning'
        if ($answer -ne 'Yes') { return }
        if ($script:Params -and $script:Params.ContainsKey('WhatIf')) { $summaryText.Text = Get-Translation -Key 'CleanWhatIf'; return }

        $chosen = @($toggles | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
        $deleteButton.IsEnabled = $false
        $summaryText.Text = Get-Translation -Key 'CleanDeleting'
        Set-YatoScanCircle -Window $cleanWindow -Busy -Main (Get-Translation -Key 'CleanDeleting').TrimEnd('.')
        try {
            $done = @(Invoke-NonBlocking -TimeoutSeconds 900 -ArgumentList @($factsPath, $chosen) -ScriptBlock {
                param($FactsScript, $Chosen)
                $ErrorActionPreference = 'SilentlyContinue'
                . $FactsScript
                foreach ($target in $Chosen) { Invoke-YatoCleanupTarget -Paths $target.Paths -Delete }
            })
            $freed = Format-YatoSize (($done | Measure-Object -Property Bytes -Sum).Sum)
            $skipped = [int](($done | Measure-Object -Property Skipped -Sum).Sum)
            & $runMeasure
            Set-YatoScanCircle -Window $cleanWindow -Main $freed -Sub (Get-Translation -Key 'CleanFreedSub') -Ratio 1 -Color '#22C55E'
            $summaryText.Text = if ($skipped) { Get-Translation -Key 'CleanDoneSkipped' -FormatArgs @($freed, $skipped) } else { Get-Translation -Key 'CleanDone' -FormatArgs @($freed) }
        }
        catch {
            Write-Warning "Cleanup failed: $($_.Exception.Message)"
            $summaryText.Text = Get-Translation -Key 'PcCheckFailed' -FormatArgs @($_.Exception.Message)
            & $runMeasure
        }
    })

    $cleanWindow.FindName('ScanButton').Add_Click({ & $runMeasure })
    $cleanWindow.Add_ContentRendered({ & $runMeasure })
    Show-YatoToolWindow -ToolWindow $cleanWindow -Owner $Owner
}
