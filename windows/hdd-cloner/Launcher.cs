// HDD Cloner.exe - unpacks the built-in cloner and starts it.
// The app manifest makes Windows ask for administrator rights when it opens.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("HDD Cloner")]
[assembly: AssemblyProduct("HDD Cloner")]
[assembly: AssemblyDescription("Copy a whole hard drive or SSD onto another drive")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

static class Launcher
{
    static void Unpack(string resource, string path)
    {
        using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(resource))
        using (FileStream f = File.Create(path))
        {
            s.CopyTo(f);
        }
    }

    [STAThread]
    static int Main(string[] args)
    {
        try
        {
            string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HddCloner", "app");
            Directory.CreateDirectory(dir);
            string script = Path.Combine(dir, "HddCloner.ps1");
            Unpack("HddCloner.ps1", script);
            Unpack("HddCloner.cs", Path.Combine(dir, "HddCloner.cs"));
            Unpack("HddCloner.ico", Path.Combine(dir, "HddCloner.ico"));

            string extra = "";
            foreach (string a in args) extra += " \"" + a + "\"";
            var psi = new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                Arguments = string.Format("-NoProfile -STA -ExecutionPolicy Bypass -File \"{0}\"{1}", script, extra),
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using (Process p = Process.Start(psi))
            {
                if (args.Length > 0 && args[0].StartsWith("--")) { p.WaitForExit(); return p.ExitCode; }
            }
            return 0;
        }
        catch (Exception e)
        {
            MessageBox.Show("HDD Cloner could not start:\n\n" + e.Message, "HDD Cloner",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
