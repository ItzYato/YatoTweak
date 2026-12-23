// YatoTweak launcher: does what Run.bat does, in a file that carries the app icon.
// Its manifest asks for admin rights, so the UAC prompt shows YatoTweak's name and icon; it then starts
// YatoTweak.ps1 (elevated too) with its console hidden. The app lists its steps in its own window instead.
// Build from the YatoTweak folder:
//   C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe /nologo /target:winexe /win32icon:Assets\Images\YatoTweak.ico /win32manifest:Launcher\YatoTweak.manifest /r:System.Windows.Forms.dll /out:YatoTweak.exe Launcher\YatoTweak.cs
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("YatoTweak")]
[assembly: AssemblyProduct("YatoTweak")]
[assembly: AssemblyCompany("Yato")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Yato")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

static class Program
{
    [STAThread]
    static int Main()
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, "YatoTweak.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("YatoTweak.ps1 was not found next to YatoTweak.exe.", "YatoTweak");
            return 1;
        }

        // Full path, so a powershell.exe placed next to the launcher is never picked up.
        string powershell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        var start = new ProcessStartInfo(powershell, "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\"");
        start.UseShellExecute = true;  // keeps a real, hidden console the app shows only if its window fails to load
        start.WindowStyle = ProcessWindowStyle.Hidden;
        start.WorkingDirectory = dir;

        try
        {
            Process.Start(start);
            return 0;
        }
        catch (Exception e)
        {
            MessageBox.Show("YatoTweak could not start: " + e.Message, "YatoTweak");
            return 1;
        }
    }
}
