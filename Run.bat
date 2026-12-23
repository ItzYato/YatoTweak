@echo off
setlocal

set "logDir=%LOCALAPPDATA%\YatoTweak\Logs"
set "logFile=%logDir%\YatoTweak-Run.log"

:: Ensure Logs folder exists
if not exist "%logDir%" mkdir "%logDir%"

:: Interpolated into a PS single-quoted string below;
:: Apostrophes escaped via %:'=''% and -File arg uses [char]34 to avoid quote-parity bugs.
set "SCRIPT_PATH=%~dp0YatoTweak.ps1"

:: Start YatoTweak as Administrator with its console hidden. It stays hidden: the app lists every
:: step in its own window and writes the details to its log. Cancelling the UAC prompt just exits;
:: any other failure is shown in a message box, since this window may already be hidden.
echo(%DATE% %TIME% Launching YatoTweak.ps1>> "%logFile%"
PowerShell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$p='%SCRIPT_PATH:'=''%'; $q=[char]34; try { Start-Process PowerShell -WindowStyle Hidden -Verb RunAs -ErrorAction Stop -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File ' + $q + $p + $q) } catch { $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; if ($e.NativeErrorCode -eq 1223) { 'UAC prompt cancelled'; exit 0 }; $_.Exception.Message; Add-Type -AssemblyName PresentationFramework; [void][System.Windows.MessageBox]::Show('YatoTweak could not start: ' + $_.Exception.Message, 'YatoTweak'); exit 1 }" >> "%logFile%" 2>&1
