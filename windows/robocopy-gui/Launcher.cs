// RoboCopy GUI.exe - unpacks the built-in RoboCopy GUI (network version) and starts it.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("RoboCopy GUI")]
[assembly: AssemblyProduct("RoboCopy GUI")]
[assembly: AssemblyDescription("A simple front-end for Windows robocopy, with network mode")]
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
            string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "RoboCopyGUI", "app");
            Directory.CreateDirectory(dir);
            string script = Path.Combine(dir, "RoboCopy-GUI.ps1");
            Unpack("RoboCopy-GUI.ps1", script);
            Unpack("RoboCopy-GUI.ico", Path.Combine(dir, "RoboCopy-GUI.ico"));

            var psi = new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                Arguments = string.Format("-NoProfile -STA -ExecutionPolicy Bypass -File \"{0}\" {1}", script, string.Join(" ", args)),
                UseShellExecute = false,
                CreateNoWindow = true
            };
            Process.Start(psi).Dispose();
            return 0;
        }
        catch (Exception e)
        {
            MessageBox.Show("RoboCopy GUI could not start:\n\n" + e.Message, "RoboCopy GUI",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
