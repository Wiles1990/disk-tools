// Drive Formatter.exe - unpacks the built-in formatter and starts it.
// The app manifest makes Windows ask for administrator rights when it opens.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("Drive Formatter")]
[assembly: AssemblyProduct("Drive Formatter")]
[assembly: AssemblyDescription("Wipe a whole drive or format single partitions")]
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
            string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "DriveFormatter", "app");
            Directory.CreateDirectory(dir);
            string script = Path.Combine(dir, "DriveFormatter.ps1");
            string icon = Path.Combine(dir, "DriveFormatter.ico");
            Unpack("DriveFormatter.ps1", script);
            Unpack("DriveFormatter.ico", icon);

            string extra = string.Join(" ", args);
            var psi = new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                Arguments = string.Format("-NoProfile -STA -ExecutionPolicy Bypass -File \"{0}\" -IconPath \"{1}\" {2}", script, icon, extra),
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using (Process p = Process.Start(psi))
            {
                if (extra.Contains("-SelfTest")) { p.WaitForExit(); return p.ExitCode; }
            }
            return 0;
        }
        catch (Exception e)
        {
            MessageBox.Show("Drive Formatter could not start:\n\n" + e.Message, "Drive Formatter",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
