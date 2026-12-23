<#
    .SYNOPSIS
        Shows or hides this process's console window.

    .DESCRIPTION
        The GUI keeps its console hidden: the console cannot show Arabic, so the apply window lists
        every step instead and the full log stays in the transcript. Only a console that belongs to
        this process alone is hidden; a terminal
        the user started YatoTweak from is left as it is. Failures are ignored: the console is a
        convenience and must never stop the app.

    .PARAMETER Visible
        $true shows the console and brings it to the front; $false hides it.
#>
function Set-ConsoleWindowVisible {
    param([Parameter(Mandatory)][bool]$Visible)

    try {
        Import-ConsoleWindowType
        $handle = [YatoTweak.ConsoleWindow]::GetConsoleWindow()
        if ($handle -eq [IntPtr]::Zero) { return }

        if (-not $script:ConsoleShowWindowPrimed) {
            # Windows replaces the first ShowWindow call of a process started with a window state
            # (Run.bat starts it hidden) by that state, so spend it on a call that changes nothing.
            [void][YatoTweak.ConsoleWindow]::ShowWindow($handle, $(if ([YatoTweak.ConsoleWindow]::IsWindowVisible($handle)) { 8 } else { 0 }))  # SW_SHOWNA or SW_HIDE
            $script:ConsoleShowWindowPrimed = $true
        }

        if ($Visible) {
            [void][YatoTweak.ConsoleWindow]::ShowWindow($handle, 5)  # SW_SHOW
            [void][YatoTweak.ConsoleWindow]::SetForegroundWindow($handle)
            return
        }

        $attached = New-Object 'uint32[]' 4
        if ([YatoTweak.ConsoleWindow]::GetConsoleProcessList($attached, 4) -gt 1) { return }
        [void][YatoTweak.ConsoleWindow]::ShowWindow($handle, 0)  # SW_HIDE
    }
    catch {
        Write-Verbose "Console window could not be changed: $($_.Exception.Message)"
    }
}

function Import-ConsoleWindowType {
    if ('YatoTweak.ConsoleWindow' -as [type]) { return }
    Add-Type -Namespace YatoTweak -Name ConsoleWindow -MemberDefinition @'
    [System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow();
    [System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] processList, uint processCount);
    [System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr hWnd, int nCmdShow);
    [System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr hWnd);
    [System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool IsWindowVisible(System.IntPtr hWnd);
    [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern System.IntPtr LoadImage(System.IntPtr hInst, string name, uint type, int cx, int cy, uint load);
    [System.Runtime.InteropServices.DllImport("user32.dll")] public static extern System.IntPtr SendMessage(System.IntPtr hWnd, uint msg, System.IntPtr wParam, System.IntPtr lParam);
    [System.Runtime.InteropServices.DllImport("shell32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);
'@
}

<#
    .SYNOPSIS
        Gives YatoTweak its own taskbar identity, icon and console title.

    .DESCRIPTION
        Without its own AppUserModelID Windows groups the windows under PowerShell and shows the
        PowerShell icon in the taskbar. Must run before the first window is shown.
#>
function Set-AppWindowIdentity {
    try {
        Import-ConsoleWindowType
        [void][YatoTweak.ConsoleWindow]::SetCurrentProcessExplicitAppUserModelID('Yato.YatoTweak')
        $Host.UI.RawUI.WindowTitle = 'YatoTweak'

        $handle = [YatoTweak.ConsoleWindow]::GetConsoleWindow()
        $iconPath = Join-Path $script:AssetsPath 'Images\YatoTweak.ico'
        if ($handle -eq [IntPtr]::Zero -or -not (Test-Path -LiteralPath $iconPath)) { return }
        foreach ($icon in @(@(0, 16), @(1, 32))) {  # ICON_SMALL 16px, ICON_BIG 32px
            $hIcon = [YatoTweak.ConsoleWindow]::LoadImage([IntPtr]::Zero, $iconPath, 1, $icon[1], $icon[1], 0x10)  # IMAGE_ICON, LR_LOADFROMFILE
            if ($hIcon -ne [IntPtr]::Zero) { [void][YatoTweak.ConsoleWindow]::SendMessage($handle, 0x80, [IntPtr]$icon[0], $hIcon) }  # WM_SETICON
        }
    }
    catch {
        Write-Verbose "App window identity could not be set: $($_.Exception.Message)"
    }
}
