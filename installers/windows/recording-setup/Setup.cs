// desktop one-click Windows setup for session recording.
// Double-click asks Windows for administrator approval (UAC). It does not bypass UAC.
// Installs or upgrades the desktop MSI, then sets the recording enrollment key.
// It does not change the unattended password.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;

[assembly: AssemblyTitle("desktop setup")]
[assembly: AssemblyProduct("desktop")]
[assembly: AssemblyCompany("desktop")]
[assembly: AssemblyDescription("desktop setup")]
[assembly: AssemblyCopyright("desktop")]
[assembly: AssemblyVersion("1.5.3.0")]
[assembly: AssemblyFileVersion("1.5.3.0")]

static class Program
{
    static void Extract(string resourceName, string path)
    {
        using (Stream src = Assembly.GetExecutingAssembly().GetManifestResourceStream(resourceName))
        {
            if (src == null) throw new InvalidOperationException("setup file is damaged (missing " + resourceName + ")");
            using (FileStream dst = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                byte[] buf = new byte[1 << 20];
                int n;
                while ((n = src.Read(buf, 0, buf.Length)) > 0) dst.Write(buf, 0, n);
            }
        }
    }

    static int Main(string[] args)
    {
        bool quiet = false;
        foreach (string a in args)
        {
            string l = a.ToLowerInvariant();
            if (l == "/quiet" || l == "/s" || l == "-quiet" || l == "/silent" || l == "--quiet") quiet = true;
        }
        string work = Path.Combine(Path.GetTempPath(), "desktop-setup-" + Guid.NewGuid().ToString("N"));
        int code = 1;
        try
        {
            Directory.CreateDirectory(work);
            string msi = Path.Combine(work, "desktop-1.5.3-windows-x64.msi");
            string ps1 = Path.Combine(work, "Install-Desktop-Recording.ps1");
            Extract("desktop.msi", msi);
            Extract("Install-Desktop-Recording.ps1", ps1);
            string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
            if (!File.Exists(ps)) ps = "powershell.exe";
            ProcessStartInfo psi = new ProcessStartInfo(ps,
                "-NoProfile -ExecutionPolicy Bypass -File \"" + ps1 + "\" -MsiPath \"" + msi + "\"");
            psi.UseShellExecute = false;
            psi.EnvironmentVariables.Remove("PSModulePath");
            psi.WorkingDirectory = work;
            using (Process p = Process.Start(psi))
            {
                p.WaitForExit();
                code = p.ExitCode;
            }
        }
        catch (Exception)
        {
            code = 1;
        }
        finally
        {
            try { Directory.Delete(work, true); } catch { }
        }
        if (!quiet)
        {
            Console.WriteLine(code == 0 ? "desktop is installed." : "desktop setup did not finish.");
            Console.WriteLine("Press Enter to close.");
            try { Console.ReadLine(); } catch { }
        }
        return code;
    }
}
