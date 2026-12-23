<#
    .SYNOPSIS
    Applies light or dark theme colors to a WPF window's resource dictionary.

    .DESCRIPTION
    Iterates over a predefined set of theme color categories and
    populates the window's Resources with SolidColorBrush entries keyed by
    category and resource name (e.g. "AppAccentColor"). Additionally loads and
    merges shared XAML styles from the script's SharedStylesSchema path if
    available. Also resolves the icon font: Segoe Fluent Icons on Windows 11
    and Segoe MDL2 Assets on Windows 10.

    .PARAMETER window
    The WPF Window whose resource dictionary will be populated.

    .PARAMETER usesDarkMode
    When $true, dark theme colors are applied; when $false, light theme colors.

    .EXAMPLE
    Set-WindowThemeResources -window $MainWindow -usesDarkMode $true

    .EXAMPLE
    Set-WindowThemeResources -window $Dialog -usesDarkMode $false
#>
# Sets resource colors for a WPF window based on dark mode preference
function Set-WindowThemeResources {
    param (
        $window,
        [bool]$usesDarkMode
    )

    # YatoTweak blue neon theme (chosen 2026-12-22); light mode keeps the upstream greys with blue accents.
    $ThemeColor = @{
        App = @{
            AccentColor = @{ Light = '#1d6fe0'; Dark = '#3b9bff' }
            BorderColor = @{ Light = '#ededed'; Dark = '#1e2e4d' }
            BgColor     = @{ Light = '#f3f3f3'; Dark = '#050912' }
            FgColor     = @{ Light = '#000000'; Dark = '#eaf1ff' }
            IdColor     = @{ Light = '#666666'; Dark = '#8ea3c4' }
        }

        Card = @{
            BgColor = @{ Light = '#fbfbfb'; Dark = '#0d172b' }
        }

        Button = @{
            BorderColor       = @{ Light = '#d3d3d3'; Dark = '#2a3f66' }
            BgColor           = @{ Light = '#1d4ed8'; Dark = '#1d4ed8' }
            DisabledColor     = @{ Light = '#bfbfbf'; Dark = '#1a2540' }
            HoverColor        = @{ Light = '#2563eb'; Dark = '#2563eb' }
            PressedColor      = @{ Light = '#1e40af'; Dark = '#1e40af' }
            TextDisabledColor = @{ Light = '#ffffff'; Dark = '#6b7a99' }
        }

        SecondaryButton = @{
            BgColor           = @{ Light = '#fbfbfb'; Dark = '#111c33' }
            DisabledColor     = @{ Light = '#f7f7f7'; Dark = '#0f1828' }
            HoverColor        = @{ Light = '#f6f6f6'; Dark = '#17264a' }
            PressedColor      = @{ Light = '#f0f0f0'; Dark = '#0b1324' }
            TextDisabledColor = @{ Light = '#b7b7b7'; Dark = '#5e6e8c' }
        }

        CheckBox = @{
            BgColor     = @{ Light = '#f5f5f5'; Dark = '#0a1222' }
            BorderColor = @{ Light = '#898989'; Dark = '#4a6491' }
            HoverColor  = @{ Light = '#ececec'; Dark = '#12203a' }
        }

        ComboBox = @{
            BgColor           = @{ Light = '#ffffff'; Dark = '#0f1a30' }
            HoverColor        = @{ Light = '#f8f8f8'; Dark = '#16233f' }
            ItemBgColor       = @{ Light = '#f9f9f9'; Dark = '#0d172b' }
            ItemHoverColor    = @{ Light = '#f0f0f0'; Dark = '#17264a' }
            ItemSelectedColor = @{ Light = '#f3f3f3'; Dark = '#132040' }
        }

        TextBox = @{
            BorderColor     = @{ Light = '#bdbdbd'; Dark = '#3a5480' }
            BgColor         = @{ Light = '#fbfbfb'; Dark = '#0f1a30' }
            FocusColor      = @{ Light = '#ffffff'; Dark = '#070d1a' }
            HoverColor      = @{ Light = '#f6f6f6'; Dark = '#13203a' }
            SideBorderColor = @{ Light = '#ececec'; Dark = '#16233f' }
        }

        ScrollBar = @{
            ThumbColor      = @{ Light = '#b9b9b9'; Dark = '#1e2e4d' }
            ThumbHoverColor = @{ Light = '#8b8b8b'; Dark = '#2b4170' }
        }

        TitleBar = @{
            ButtonHoverColor   = @{ Light = '#dcdcdc'; Dark = '#12203a' }
            ButtonPressedColor = @{ Light = '#cccccc'; Dark = '#0f1a30' }
            CloseHoverColor    = @{ Light = '#e81123'; Dark = '#e81123' }
            ClosePressedColor  = @{ Light = '#f1707a'; Dark = '#f1707a' }
            UnfocusedFgColor   = @{ Light = '#868686'; Dark = '#6b7a99' }
        }

        Search = @{
            HighlightActiveColor = @{ Light = '#9cc3ff'; Dark = '#1e4fa8' }
            HighlightColor       = @{ Light = '#dce9ff'; Dark = '#132a4d' }
        }

        Table = @{
            HeaderColor = @{ Light = '#ffffff'; Dark = '#0f1a30' }
        }

        Icon = @{
            ErrorColor       = @{ Light = '#e81123'; Dark = '#e81123' }
            InformationColor = @{ Light = '#0078d4'; Dark = '#3b9bff' }
            QuestionColor    = @{ Light = '#0078d4'; Dark = '#3b9bff' }
            SuccessColor     = @{ Light = '#107c10'; Dark = '#107c10' }
            WarningColor     = @{ Light = '#ffb900'; Dark = '#ffb900' }
        }
    }

    $Theme = if ($usesDarkMode) { 'Dark' } else { 'Light' }
    $window.Resources['AppUsesDarkMode'] = $usesDarkMode

    foreach ($Group in $ThemeColor.GetEnumerator()) {
        foreach ($Resource in $Group.Value.GetEnumerator()) {
            $ResourceName = $Group.Key + $Resource.Key
            $window.Resources[$ResourceName] = [System.Windows.Media.SolidColorBrush]::new(
                [System.Windows.Media.ColorConverter]::ConvertFromString($Resource.Value[$Theme])
            )
        }
    }

    # Gradient for the app name in the home title (Update-HomeTitle); darker in light mode for contrast.
    $nameStops = if ($usesDarkMode) { @('#3b9bff', '#22e1ff') } else { @('#1d4ed8', '#0e7490') }
    $window.Resources['HomeTitleNameBrush'] = [System.Windows.Media.LinearGradientBrush]::new(
        [System.Windows.Media.ColorConverter]::ConvertFromString($nameStops[0]),
        [System.Windows.Media.ColorConverter]::ConvertFromString($nameStops[1]), 0.0)

    # Bundled OFL fonts (Assets/Fonts): Changa for Arabic text, Chakra Petch for the app name.
    # Other languages keep Segoe UI, since Changa has no CJK, Cyrillic or Vietnamese letters.
    $fontsPath = if ($script:AssetsPath) { Join-Path $script:AssetsPath 'Fonts' }
    if ($fontsPath -and (Test-Path -LiteralPath $fontsPath)) {
        $fontsUri = [Uri]::new($fontsPath.TrimEnd('\') + '\')
        $bodyFamily = if ($script:Lang -and $script:Lang.LanguageCode -like 'ar*') { './#Changa, Segoe UI' } else { 'Segoe UI' }
        $window.Resources['AppFontFamily'] = [System.Windows.Media.FontFamily]::new($fontsUri, $bodyFamily)
        $window.Resources['AppNameFontFamily'] = [System.Windows.Media.FontFamily]::new($fontsUri, './#Chakra Petch, Segoe UI')
        $window.SetResourceReference([System.Windows.Controls.Control]::FontFamilyProperty, 'AppFontFamily')
    }
    else {
        $window.Resources['AppNameFontFamily'] = [System.Windows.Media.FontFamily]::new('Segoe UI')
    }

    # Segoe Fluent Icons ships only on Windows 11 (build >= 22000). 
    # On Windows 10, fall back to Segoe MDL2 Assets.
    $winBuild = Get-ItemPropertyValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' CurrentBuild
    $iconFontName = if ($winBuild -ge 22000) { 'Segoe Fluent Icons' } else { 'Segoe MDL2 Assets' }
    $window.Resources['AppIconFontFamily'] = [System.Windows.Media.FontFamily]::new($iconFontName)

    # Load and merge shared styles
    if (-not $window.Resources.Contains('AppSharedStylesLoaded') -and $script:SharedStylesSchema -and (Test-Path $script:SharedStylesSchema)) {
        $sharedXaml = Get-Content -Path $script:SharedStylesSchema -Raw
        $sharedReader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($sharedXaml))
        try {
            $sharedDict = [System.Windows.Markup.XamlReader]::Load($sharedReader)
            $window.Resources.MergedDictionaries.Add($sharedDict)
            $window.Resources['AppSharedStylesLoaded'] = $true
        }
        finally {
            $sharedReader.Close()
        }
    }
}
