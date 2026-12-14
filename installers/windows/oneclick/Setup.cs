// desktop one-click Windows setup.
// One file: double-click it. It asks Windows for administrator approval, unpacks the desktop installer and
// the setup script into a temporary folder, runs the script (install or upgrade in place, then a NEW random
// unattended password for this PC, a local admin-only note, and an encrypted copy to the drop box), and cleans up.
// No password, key or secret is stored in this file or in the built setup file.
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
            Console.WriteLine("desktop setup - installing and securing unattended access. Please wait...");
            Directory.CreateDirectory(work);
            string msi = Path.Combine(work, "desktop-MSIVERSION-windows-x64.msi");
            string ps1 = Path.Combine(work, "Install-Desktop.ps1");
            Extract("desktop.msi", msi);
            Extract("Install-Desktop.ps1", ps1);
            string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "WindowsPowerShell\\v1.0\\powershell.exe");
            if (!File.Exists(ps)) ps = "powershell.exe";
            ProcessStartInfo psi = new ProcessStartInfo(ps,
                "-NoProfile -ExecutionPolicy Bypass -File \"" + ps1 + "\" -MsiPath \"" + msi + "\" -NoPause");
            psi.UseShellExecute = false;
            // Let Windows PowerShell use its own module path even when this file was started from PowerShell 7.
            psi.EnvironmentVariables.Remove("PSModulePath");
            psi.WorkingDirectory = work;
            using (Process p = Process.Start(psi))
            {
                p.WaitForExit();
                code = p.ExitCode;
            }
        }
        catch (Exception ex)
        {
            Console.WriteLine("desktop setup failed: " + ex.Message);
            code = 1;
        }
        finally
        {
            try { Directory.Delete(work, true); } catch { }
        }
        if (code == 0) Console.WriteLine("desktop is installed and ready.");
        else Console.WriteLine("desktop setup did not finish (code " + code + "). Details: C:\\ProgramData\\desktop-install\\install-log.txt");
        if (!quiet)
        {
            Console.WriteLine("Press Enter to close.");
            try { Console.ReadLine(); } catch { }
        }
        return code;
    }
}
