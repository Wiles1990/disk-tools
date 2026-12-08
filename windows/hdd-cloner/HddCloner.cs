// HDD Cloner - copies a whole drive, sector by sector, onto another drive.
// Built with the .NET Framework 4 C# compiler (C# 5), so no newer syntax is used.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Management;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32.SafeHandles;

[assembly: AssemblyTitle("HDD Cloner")]
[assembly: AssemblyProduct("HDD Cloner")]
[assembly: AssemblyDescription("Copy a whole hard drive or SSD onto another drive")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

// ---------------------------------------------------------------- disks

class DiskInfo
{
    public int Number;
    public string Name = "";
    public string Bus = "";
    public long Size;
    public string Style = "";
    public bool IsSystem, IsBoot, IsOffline, IsReadOnly, HasPageFile;
    public int SectorSize = 512;
    public string Letters = "";

    public bool IsWindowsDisk { get { return IsSystem || IsBoot; } }

    // Why this drive must never be written to (empty when it is fine as a target).
    public string TargetLockReason
    {
        get
        {
            if (IsWindowsDisk) return "Windows drive";
            if (HasPageFile) return "Has page file";
            if (Size <= 0) return "No media";
            return "";
        }
    }

    public string Key { get { return Number + "|" + Size + "|" + Name; } }

    public string Label
    {
        get { return "Disk " + Number + "  " + Name + "  (" + Fmt.Size(Size) + ")"; }
    }
}

static class Fmt
{
    public static string Size(long b)
    {
        double v = b;
        if (v >= 1e12) return (v / 1e12).ToString("0.00") + " TB";
        if (v >= 1e9) return (v / 1e9).ToString("0.0") + " GB";
        if (v >= 1e6) return (v / 1e6).ToString("0") + " MB";
        return b + " bytes";
    }

    public static string Time(double seconds)
    {
        if (double.IsNaN(seconds) || double.IsInfinity(seconds) || seconds < 0) return "--";
        var t = TimeSpan.FromSeconds(seconds);
        if (t.TotalHours >= 1) return (int)t.TotalHours + " h " + t.Minutes + " min";
        if (t.TotalMinutes >= 1) return t.Minutes + " min " + t.Seconds + " s";
        return t.Seconds + " s";
    }
}

static class Disks
{
    const string Ns = @"root\Microsoft\Windows\Storage";

    static string BusName(int b)
    {
        switch (b)
        {
            case 1: return "SCSI";
            case 3: return "ATA";
            case 6: return "FireWire";
            case 7: return "USB";
            case 8: return "RAID";
            case 10: return "SAS";
            case 11: return "SATA";
            case 12: return "SD";
            case 13: return "MMC";
            case 15: return "File";
            case 17: return "NVMe";
            default: return "Other";
        }
    }

    static string StyleName(int s)
    {
        switch (s)
        {
            case 1: return "MBR";
            case 2: return "GPT";
            default: return "Empty";
        }
    }

    static T Prop<T>(ManagementBaseObject o, string name, T fallback)
    {
        try
        {
            object v = o[name];
            if (v == null) return fallback;
            return (T)Convert.ChangeType(v, typeof(T));
        }
        catch { return fallback; }
    }

    public static List<DiskInfo> List()
    {
        var disks = new List<DiskInfo>();
        var scope = new ManagementScope(Ns);

        // Drives that hold a page file must never be overwritten.
        var pageLetters = new HashSet<char>();
        try
        {
            using (var s = new ManagementObjectSearcher("SELECT Name FROM Win32_PageFileUsage"))
                foreach (ManagementObject o in s.Get())
                {
                    string n = Prop(o, "Name", "");
                    if (n.Length > 1 && n[1] == ':') pageLetters.Add(char.ToUpperInvariant(n[0]));
                }
        }
        catch { }

        var letters = new Dictionary<int, List<char>>();
        using (var s = new ManagementObjectSearcher(scope, new ObjectQuery("SELECT DiskNumber, DriveLetter FROM MSFT_Partition")))
            foreach (ManagementObject o in s.Get())
            {
                int d = Prop(o, "DiskNumber", -1);
                int c = Prop(o, "DriveLetter", 0);
                if (d < 0 || c == 0) continue;
                if (!letters.ContainsKey(d)) letters[d] = new List<char>();
                letters[d].Add(char.ToUpperInvariant((char)c));
            }

        using (var s = new ManagementObjectSearcher(scope, new ObjectQuery("SELECT * FROM MSFT_Disk")))
            foreach (ManagementObject o in s.Get())
            {
                var d = new DiskInfo();
                d.Number = Prop(o, "Number", -1);
                d.Name = Prop(o, "FriendlyName", "").Trim();
                if (d.Name.Length == 0) d.Name = Prop(o, "Model", "Disk").Trim();
                d.Bus = BusName(Prop(o, "BusType", 0));
                d.Size = Prop(o, "Size", 0L);
                d.Style = StyleName(Prop(o, "PartitionStyle", 0));
                d.IsSystem = Prop(o, "IsSystem", false);
                d.IsBoot = Prop(o, "IsBoot", false);
                d.IsOffline = Prop(o, "IsOffline", false);
                d.IsReadOnly = Prop(o, "IsReadOnly", false);
                d.SectorSize = Math.Max(512, Prop(o, "LogicalSectorSize", 512));
                List<char> ls;
                if (letters.TryGetValue(d.Number, out ls))
                {
                    ls.Sort();
                    d.Letters = string.Join(" ", ls.Select(c => c + ":").ToArray());
                    d.HasPageFile = ls.Any(c => pageLetters.Contains(c));
                }
                if (d.Number >= 0) disks.Add(d);
            }

        disks.Sort((a, b) => a.Number.CompareTo(b.Number));
        return disks;
    }

    static ManagementObject Get(int number)
    {
        var scope = new ManagementScope(Ns);
        using (var s = new ManagementObjectSearcher(scope, new ObjectQuery("SELECT * FROM MSFT_Disk WHERE Number = " + number)))
            foreach (ManagementObject o in s.Get()) return o;
        throw new InvalidOperationException("Disk " + number + " was not found.");
    }

    static void Call(int number, string method, string what, Action<ManagementBaseObject> setArgs)
    {
        using (var disk = Get(number))
        {
            ManagementBaseObject args = null;
            if (setArgs != null) { args = disk.GetMethodParameters(method); setArgs(args); }
            var r = disk.InvokeMethod(method, args, null);
            uint code = r == null ? 0 : Convert.ToUInt32(r["ReturnValue"]);
            if (code != 0) throw new InvalidOperationException("Could not " + what + " Disk " + number + " (Windows error " + code + ").");
        }
    }

    public static void SetOffline(int n) { Call(n, "Offline", "take offline", null); }
    public static void SetOnline(int n) { Call(n, "Online", "bring online", null); }
    public static void ClearReadOnly(int n) { Call(n, "SetAttributes", "make writable", a => a["IsReadOnly"] = false); }

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sec, uint disposition, uint flags, IntPtr template);

    public static FileStream Open(int number, bool write)
    {
        const uint GENERIC_READ = 0x80000000, GENERIC_WRITE = 0x40000000;
        const uint SHARE_RW = 3, OPEN_EXISTING = 3, WRITE_THROUGH = 0x80000000;
        var h = CreateFile(@"\\.\PhysicalDrive" + number, write ? GENERIC_READ | GENERIC_WRITE : GENERIC_READ,
            SHARE_RW, IntPtr.Zero, OPEN_EXISTING, write ? WRITE_THROUGH : 0, IntPtr.Zero);
        if (h.IsInvalid)
        {
            int err = Marshal.GetLastWin32Error();
            throw new IOException("Could not open Disk " + number + " (Windows error " + err +
                (err == 5 ? ": access denied - run as administrator" : "") + ").");
        }
        return new FileStream(h, write ? FileAccess.ReadWrite : FileAccess.Read, 1);
    }
}

// ---------------------------------------------------------------- copy engine

class CloneEngine
{
    public int BufferSize = 4 * 1024 * 1024;
    public int SectorSize = 512;
    public bool SkipBad;
    public long BadSectors;
    public CancellationToken Token;
    // phase, bytes done, bytes total
    public Action<string, long, long> Progress;

    [DllImport("msvcrt.dll", CallingConvention = CallingConvention.Cdecl)]
    static extern int memcmp(byte[] a, byte[] b, UIntPtr count);

    static void ReadFull(Stream s, byte[] b, int off, int n)
    {
        while (n > 0)
        {
            int r = s.Read(b, off, n);
            if (r <= 0) throw new InvalidDataException("The drive ended earlier than expected.");
            off += r; n -= r;
        }
    }

    // Reads n bytes at pos. With SkipBad, a failing block is re-read one sector at a
    // time and sectors that still fail are filled with zeros.
    void ReadAt(Stream s, long pos, byte[] buf, int n, bool countBad)
    {
        try
        {
            s.Position = pos;
            ReadFull(s, buf, 0, n);
        }
        catch (IOException)
        {
            if (!SkipBad) throw;
            for (int off = 0; off < n; off += SectorSize)
            {
                Token.ThrowIfCancellationRequested();
                int len = Math.Min(SectorSize, n - off);
                try
                {
                    s.Position = pos + off;
                    ReadFull(s, buf, off, len);
                }
                catch (IOException)
                {
                    Array.Clear(buf, off, len);
                    if (countBad) BadSectors++;
                }
            }
        }
    }

    void Report(string phase, long done, long total, Stopwatch tick, bool force)
    {
        if (Progress == null) return;
        if (force || tick.ElapsedMilliseconds >= 200)
        {
            tick.Restart();
            Progress(phase, done, total);
        }
    }

    public void Copy(Stream src, Stream dst, long total)
    {
        var buf = new byte[BufferSize];
        var tick = Stopwatch.StartNew();
        long pos = 0;
        while (pos < total)
        {
            Token.ThrowIfCancellationRequested();
            int n = (int)Math.Min(BufferSize, total - pos);
            ReadAt(src, pos, buf, n, true);
            dst.Position = pos;
            dst.Write(buf, 0, n);
            pos += n;
            Report("Copying", pos, total, tick, false);
        }
        var fs = dst as FileStream;
        if (fs != null) fs.Flush(true); else dst.Flush();
        Report("Copying", pos, total, tick, true);
    }

    // Returns -1 when both match, otherwise the offset of the first block that differs.
    public long Verify(Stream src, Stream dst, long total)
    {
        var a = new byte[BufferSize];
        var b = new byte[BufferSize];
        var tick = Stopwatch.StartNew();
        long pos = 0;
        while (pos < total)
        {
            Token.ThrowIfCancellationRequested();
            int n = (int)Math.Min(BufferSize, total - pos);
            ReadAt(src, pos, a, n, false);
            dst.Position = pos;
            ReadFull(dst, b, 0, n);
            if (memcmp(a, b, (UIntPtr)n) != 0) return pos;
            pos += n;
            Report("Verifying", pos, total, tick, false);
        }
        Report("Verifying", pos, total, tick, true);
        return -1;
    }
}

// ---------------------------------------------------------------- UI pieces

static class Theme
{
    public static readonly Color Back = Color.FromArgb(24, 26, 31);
    public static readonly Color Panel = Color.FromArgb(33, 36, 43);
    public static readonly Color Header = Color.FromArgb(42, 46, 55);
    public static readonly Color Text = Color.FromArgb(232, 234, 240);
    public static readonly Color Muted = Color.FromArgb(150, 156, 170);
    public static readonly Color Locked = Color.FromArgb(98, 103, 116);
    public static readonly Color Accent = Color.FromArgb(20, 160, 150);
    public static readonly Color AccentDim = Color.FromArgb(32, 82, 82);
    public static readonly Color Danger = Color.FromArgb(214, 64, 69);
    public static readonly Color Button = Color.FromArgb(52, 57, 68);
}

class ProgressPanel : Control
{
    double value;
    public double Value { get { return value; } set { this.value = Math.Max(0, Math.Min(1, value)); Invalidate(); } }

    public ProgressPanel()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
        Height = 14;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.Clear(Theme.Back);
        using (var track = new SolidBrush(Theme.Header)) e.Graphics.FillRectangle(track, 0, 0, Width, Height);
        int w = (int)(Width * value);
        if (w > 0)
            using (var fill = new SolidBrush(Theme.Accent)) e.Graphics.FillRectangle(fill, 0, 0, w, Height);
    }
}

class ConfirmForm : Form
{
    public ConfirmForm(string message)
    {
        Text = "Confirm clone";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = false;
        StartPosition = FormStartPosition.CenterParent;
        BackColor = Theme.Panel; ForeColor = Theme.Text;
        Font = new Font("Segoe UI", 10f);
        ClientSize = new Size(520, 250);
        ShowInTaskbar = false;

        var msg = new Label { Text = message, Location = new Point(20, 18), Size = new Size(480, 120) };
        var hint = new Label { Text = "Type ERASE to continue:", Location = new Point(20, 145), AutoSize = true, ForeColor = Theme.Muted };
        var box = new TextBox { Location = new Point(20, 170), Width = 200, CharacterCasing = CharacterCasing.Upper, BackColor = Theme.Back, ForeColor = Theme.Text, BorderStyle = BorderStyle.FixedSingle };
        var ok = MainForm.MakeButton("Erase and clone", Theme.Danger);
        ok.Location = new Point(250, 200); ok.Width = 150; ok.Enabled = false; ok.DialogResult = DialogResult.OK;
        var cancel = MainForm.MakeButton("Cancel", Theme.Button);
        cancel.Location = new Point(410, 200); cancel.Width = 90; cancel.DialogResult = DialogResult.Cancel;
        box.TextChanged += delegate { ok.Enabled = box.Text == "ERASE"; };
        Controls.AddRange(new Control[] { msg, hint, box, ok, cancel });
        AcceptButton = ok; CancelButton = cancel;
    }
}

// ---------------------------------------------------------------- main window

class MainForm : Form
{
    readonly ListView lvSrc, lvDst;
    readonly CheckBox chkVerify, chkSkip, chkSrcOffline;
    readonly Button btnRefresh, btnClone, btnCancel;
    readonly ProgressPanel progress;
    readonly Label status;
    readonly TextBox log;
    List<DiskInfo> disks = new List<DiskInfo>();
    CancellationTokenSource cts;
    Thread worker;
    bool closeWhenDone;

    [DllImport("dwmapi.dll")]
    static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);

    public static Button MakeButton(string text, Color back)
    {
        var b = new Button { Text = text, FlatStyle = FlatStyle.Flat, BackColor = back, ForeColor = Color.White, Height = 34, Width = 120, Cursor = Cursors.Hand };
        b.FlatAppearance.BorderSize = 0;
        b.Font = new Font("Segoe UI Semibold", 10f);
        return b;
    }

    static Label SectionLabel(string text, string note)
    {
        var l = new Label { Text = text + (note.Length > 0 ? "   " + note : ""), Dock = DockStyle.Top, Height = 34, ForeColor = Theme.Text, TextAlign = ContentAlignment.BottomLeft, Padding = new Padding(0, 0, 0, 4) };
        l.Font = new Font("Segoe UI Semibold", 11f);
        return l;
    }

    ListView MakeList()
    {
        var lv = new ListView
        {
            View = View.Details, FullRowSelect = true, MultiSelect = false, HideSelection = false,
            Dock = DockStyle.Top, Height = 150, BackColor = Theme.Panel, ForeColor = Theme.Text,
            BorderStyle = BorderStyle.None, HeaderStyle = ColumnHeaderStyle.Nonclickable, OwnerDraw = true
        };
        lv.Columns.Add("Disk", 60);
        lv.Columns.Add("Name", 270);
        lv.Columns.Add("Size", 95);
        lv.Columns.Add("Type", 70);
        lv.Columns.Add("Style", 65);
        lv.Columns.Add("Letters", 95);
        lv.Columns.Add("Status", 150);
        var headFont = new Font("Segoe UI Semibold", 9f);
        lv.DrawColumnHeader += (s, e) =>
        {
            using (var b = new SolidBrush(Theme.Header)) e.Graphics.FillRectangle(b, e.Bounds);
            TextRenderer.DrawText(e.Graphics, e.Header.Text, headFont, Rectangle.Inflate(e.Bounds, -6, 0), Theme.Muted,
                TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.EndEllipsis);
        };
        lv.DrawItem += (s, e) => { };
        lv.DrawSubItem += (s, e) =>
        {
            Color back = e.Item.Selected ? (lv.Focused ? Theme.Accent : Theme.AccentDim) : Theme.Panel;
            using (var b = new SolidBrush(back)) e.Graphics.FillRectangle(b, e.Bounds);
            Color fore = e.Item.Selected ? Color.White : e.Item.ForeColor;
            TextRenderer.DrawText(e.Graphics, e.SubItem.Text, lv.Font, Rectangle.Inflate(e.Bounds, -6, 0), fore,
                TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        };
        lv.SelectedIndexChanged += delegate { lv.Invalidate(); UpdateButtons(); };
        lv.GotFocus += delegate { lv.Invalidate(); };
        lv.LostFocus += delegate { lv.Invalidate(); };
        lv.Resize += delegate { FillLastColumn(lv); };
        return lv;
    }

    static void FillLastColumn(ListView lv)
    {
        if (lv.Columns.Count == 0) return;
        int used = 0;
        for (int i = 0; i < lv.Columns.Count - 1; i++) used += lv.Columns[i].Width;
        lv.Columns[lv.Columns.Count - 1].Width = Math.Max(120, lv.ClientSize.Width - used);
    }

    static Panel Spacer(int h) { return new Panel { Dock = DockStyle.Top, Height = h }; }

    public MainForm(string iconPath)
    {
        Text = "HDD Cloner";
        BackColor = Theme.Back; ForeColor = Theme.Text;
        Font = new Font("Segoe UI", 9.75f);
        ClientSize = new Size(900, 790);
        MinimumSize = new Size(760, 680);
        StartPosition = FormStartPosition.CenterScreen;
        Padding = new Padding(20, 12, 20, 16);
        try
        {
            if (iconPath != null && File.Exists(iconPath)) Icon = new Icon(iconPath);
            else Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        }
        catch { }

        var header = new Panel { Dock = DockStyle.Top, Height = 62 };
        var title = new Label { Text = "HDD Cloner", Font = new Font("Segoe UI Semibold", 20f), AutoSize = true, Location = new Point(0, 0), ForeColor = Theme.Text };
        var sub = new Label { Text = "Makes an exact copy of one drive onto another - every partition, boot area and file.", AutoSize = true, Location = new Point(2, 40), ForeColor = Theme.Muted };
        header.Controls.Add(title); header.Controls.Add(sub);

        lvSrc = MakeList();
        lvDst = MakeList();

        var opts = new FlowLayoutPanel { Dock = DockStyle.Top, Height = 38, Padding = new Padding(0, 8, 0, 0), WrapContents = false };
        chkVerify = new CheckBox { Text = "Verify after copying", Checked = true, AutoSize = true, Margin = new Padding(0, 0, 24, 0) };
        chkSkip = new CheckBox { Text = "Skip unreadable sectors (fill with zeros)", AutoSize = true, Margin = new Padding(0, 0, 24, 0) };
        chkSrcOffline = new CheckBox { Text = "Take source offline while copying", Checked = true, AutoSize = true, Margin = new Padding(0) };
        opts.Controls.AddRange(new Control[] { chkVerify, chkSkip, chkSrcOffline });

        var buttons = new FlowLayoutPanel { Dock = DockStyle.Top, Height = 48, Padding = new Padding(0, 6, 0, 0), WrapContents = false };
        btnRefresh = MakeButton("Refresh", Theme.Button);
        btnClone = MakeButton("Clone", Theme.Danger);
        btnClone.Width = 140;
        btnCancel = MakeButton("Cancel", Theme.Button);
        btnRefresh.Margin = btnClone.Margin = new Padding(0, 0, 10, 0);
        btnCancel.Margin = new Padding(0);
        buttons.Controls.AddRange(new Control[] { btnRefresh, btnClone, btnCancel });

        progress = new ProgressPanel { Dock = DockStyle.Top };
        status = new Label { Dock = DockStyle.Top, Height = 28, ForeColor = Theme.Muted, TextAlign = ContentAlignment.MiddleLeft, Text = "Ready." };

        log = new TextBox
        {
            Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical, Dock = DockStyle.Fill,
            BackColor = Theme.Panel, ForeColor = Theme.Text, BorderStyle = BorderStyle.None, Font = new Font("Consolas", 9.5f)
        };

        var top = new Control[]
        {
            header,
            SectionLabel("1   Copy FROM", "(source - only read)"),
            lvSrc,
            SectionLabel("2   Copy TO", "(target - everything on it will be overwritten)"),
            lvDst,
            opts, buttons, Spacer(6), progress, status,
            SectionLabel("Log", ""),
        };
        // Docking runs from the last-added control, so add the filler first and the top row last.
        Controls.Add(log);
        for (int i = top.Length - 1; i >= 0; i--) Controls.Add(top[i]);

        btnRefresh.Click += delegate { RefreshDisks(); };
        btnClone.Click += delegate { StartClone(); };
        btnCancel.Click += delegate { if (cts != null) { cts.Cancel(); Log("Cancelling..."); btnCancel.Enabled = false; } };
        FormClosing += OnClosingForm;
        HandleCreated += delegate
        {
            int on = 1;
            try { DwmSetWindowAttribute(Handle, 20, ref on, 4); } catch { }
        };

        RefreshDisks();
        if (!IsAdmin()) Log("Not running as administrator - drives can be listed, but cloning needs admin rights.");
        UpdateButtons();
    }

    static bool IsAdmin()
    {
        return new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator);
    }

    bool Busy { get { return worker != null; } }

    void Log(string text)
    {
        if (InvokeRequired) { BeginInvoke((Action)(() => Log(text))); return; }
        log.AppendText(DateTime.Now.ToString("HH:mm:ss") + "  " + text + Environment.NewLine);
    }

    static DiskInfo Selected(ListView lv)
    {
        return lv.SelectedItems.Count == 0 ? null : (DiskInfo)lv.SelectedItems[0].Tag;
    }

    public void RefreshDisks()
    {
        string srcKey = Selected(lvSrc) == null ? null : Selected(lvSrc).Key;
        string dstKey = Selected(lvDst) == null ? null : Selected(lvDst).Key;
        try { disks = Disks.List(); }
        catch (Exception ex) { disks = new List<DiskInfo>(); Log("Could not list drives: " + ex.Message); }

        Fill(lvSrc, srcKey, false);
        Fill(lvDst, dstKey, true);
        Log("Found " + disks.Count + " drive(s).");
        UpdateButtons();
    }

    void Fill(ListView lv, string keepKey, bool asTarget)
    {
        lv.BeginUpdate();
        lv.Items.Clear();
        foreach (var d in disks)
        {
            string state;
            if (asTarget && d.TargetLockReason.Length > 0) state = "Locked - " + d.TargetLockReason;
            else if (d.IsWindowsDisk) state = "Windows drive";
            else if (d.IsOffline) state = "Offline";
            else if (d.IsReadOnly) state = "Read-only";
            else state = "Ready";
            var it = new ListViewItem(new[] { d.Number.ToString(), d.Name, Fmt.Size(d.Size), d.Bus, d.Style, d.Letters, state });
            it.Tag = d;
            it.ForeColor = asTarget && d.TargetLockReason.Length > 0 ? Theme.Locked : Theme.Text;
            lv.Items.Add(it);
            if (d.Key == keepKey) it.Selected = true;
        }
        lv.EndUpdate();
        FillLastColumn(lv);
    }

    void UpdateButtons()
    {
        if (btnClone == null) return;
        bool busy = Busy;
        var s = Selected(lvSrc); var t = Selected(lvDst);
        btnClone.Enabled = !busy && s != null && t != null;
        btnRefresh.Enabled = !busy;
        btnCancel.Enabled = busy && cts != null && !cts.IsCancellationRequested;
        lvSrc.Enabled = lvDst.Enabled = !busy;
        chkVerify.Enabled = chkSkip.Enabled = chkSrcOffline.Enabled = !busy;
    }

    // Returns an error message, or null when the pair can be cloned.
    static string Check(DiskInfo s, DiskInfo t)
    {
        if (s == null || t == null) return "Pick a drive to copy from and a drive to copy to.";
        if (s.Number == t.Number) return "The source and target must be different drives.";
        if (t.TargetLockReason.Length > 0) return "Disk " + t.Number + " can't be a target (" + t.TargetLockReason + ").";
        if (s.Size <= 0) return "Disk " + s.Number + " has no readable media.";
        if (t.Size < s.Size)
            return "The target is smaller than the source.\n\nSource: " + Fmt.Size(s.Size) + " (" + s.Size.ToString("N0") + " bytes)\nTarget: " +
                Fmt.Size(t.Size) + " (" + t.Size.ToString("N0") + " bytes)\n\nPick a target that is the same size or bigger.";
        if (t.SectorSize != s.SectorSize)
            return "The drives use different sector sizes (" + s.SectorSize + " vs " + t.SectorSize + " bytes), so a raw copy would not be usable.";
        return null;
    }

    void StartClone()
    {
        var s = Selected(lvSrc); var t = Selected(lvDst);
        string err = Check(s, t);
        if (err != null) { MessageBox.Show(this, err, "HDD Cloner", MessageBoxButtons.OK, MessageBoxIcon.Warning); return; }
        if (!IsAdmin())
        {
            MessageBox.Show(this, "Cloning needs administrator rights. Close HDD Cloner and open it again, choosing Yes when Windows asks.", "HDD Cloner", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }
        if (s.IsWindowsDisk)
        {
            var r = MessageBox.Show(this,
                "You are copying the drive Windows is running from.\n\nIt can't be taken offline, so files that change during the copy may not match. " +
                "Close other programs before continuing.\n\nContinue?", "HDD Cloner", MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
            if (r != DialogResult.Yes) return;
        }

        string msg = "Everything on the TARGET will be destroyed:\n    " + t.Label +
            (t.Letters.Length > 0 ? "   [" + t.Letters + "]" : "") +
            "\n\nIt will become an exact copy of:\n    " + s.Label +
            (t.Size > s.Size ? "\n\nThe extra " + Fmt.Size(t.Size - s.Size) + " on the target will show as unallocated space." : "") +
            "\n\nThis cannot be undone.";
        using (var f = new ConfirmForm(msg))
            if (f.ShowDialog(this) != DialogResult.OK) return;

        var opt = new Options { Verify = chkVerify.Checked, SkipBad = chkSkip.Checked, SourceOffline = chkSrcOffline.Checked };
        cts = new CancellationTokenSource();
        worker = new Thread(() => Work(s, t, opt, cts.Token)) { IsBackground = true, Name = "clone" };
        UpdateButtons();
        progress.Value = 0;
        worker.Start();
    }

    class Options { public bool Verify, SkipBad, SourceOffline; }

    void SetStatus(string text, double frac)
    {
        if (InvokeRequired) { BeginInvoke((Action)(() => SetStatus(text, frac))); return; }
        status.Text = text;
        if (frac >= 0) progress.Value = frac;
    }

    void Work(DiskInfo s, DiskInfo t, Options opt, CancellationToken token)
    {
        bool srcOff = false, dstOff = false;
        var started = DateTime.Now;
        string result = "";
        try
        {
            Log("Checking the drives again...");
            var now = Disks.List();
            var s2 = now.FirstOrDefault(d => d.Key == s.Key);
            var t2 = now.FirstOrDefault(d => d.Key == t.Key);
            if (s2 == null || t2 == null) throw new InvalidOperationException("The drives changed since the list was loaded. Press Refresh and pick again.");
            string err = Check(s2, t2);
            if (err != null) throw new InvalidOperationException(err);
            s = s2; t = t2;

            Log("Taking Disk " + t.Number + " (target) offline...");
            if (!t.IsOffline) { Disks.SetOffline(t.Number); dstOff = true; }
            try { Disks.ClearReadOnly(t.Number); } catch (Exception ex) { Log("Note: " + ex.Message); }
            if (opt.SourceOffline && !s.IsWindowsDisk && !s.IsOffline)
            {
                Log("Taking Disk " + s.Number + " (source) offline...");
                Disks.SetOffline(s.Number); srcOff = true;
            }

            var engine = new CloneEngine { SkipBad = opt.SkipBad, SectorSize = s.SectorSize, Token = token };
            var sw = Stopwatch.StartNew();
            string phase = "";
            engine.Progress = (p, done, total) =>
            {
                if (p != phase) { phase = p; sw.Restart(); }
                double secs = sw.Elapsed.TotalSeconds;
                double rate = secs > 0.5 ? done / secs : 0;
                string text = p + "   " + (done / 1e9).ToString("0.0") + " of " + (total / 1e9).ToString("0.0") + " GB   \u00B7   " +
                    (rate > 0 ? (rate / 1e6).ToString("0") + " MB/s   \u00B7   " + Fmt.Time((total - done) / rate) + " left" : "starting...");
                if (engine.BadSectors > 0) text += "   \u00B7   " + engine.BadSectors + " unreadable sector(s)";
                SetStatus(text, (double)done / total);
            };

            using (var src = Disks.Open(s.Number, false))
            using (var dst = Disks.Open(t.Number, true))
            {
                Log("Copying " + Fmt.Size(s.Size) + " from Disk " + s.Number + " to Disk " + t.Number + "...");
                engine.Copy(src, dst, s.Size);
                Log("Copy finished in " + Fmt.Time(sw.Elapsed.TotalSeconds) + ".");
                if (engine.BadSectors > 0) Log(engine.BadSectors + " unreadable sector(s) were filled with zeros.");
                if (opt.Verify)
                {
                    Log("Verifying...");
                    long bad = engine.Verify(src, dst, s.Size);
                    if (bad >= 0) throw new InvalidOperationException("Verify failed: the copy differs near " + Fmt.Size(bad) + " (byte " + bad.ToString("N0") + ").");
                    Log("Verify passed - the copy matches the source.");
                }
            }
            result = "Done. Disk " + t.Number + " is now a copy of Disk " + s.Number + ".";
            SetStatus(result + "  (" + Fmt.Time((DateTime.Now - started).TotalSeconds) + ")", 1);
            Log(result);
        }
        catch (OperationCanceledException)
        {
            result = "Cancelled. The target is only partly copied - clone again or format it before using it.";
            SetStatus(result, -1);
            Log(result);
        }
        catch (Exception ex)
        {
            result = "Failed: " + ex.Message;
            SetStatus(result, -1);
            Log(result);
        }
        finally
        {
            if (srcOff) try { Disks.SetOnline(s.Number); Log("Disk " + s.Number + " (source) is back online."); } catch (Exception ex) { Log("Could not bring the source back online: " + ex.Message); }
            if (dstOff) try { Disks.SetOnline(t.Number); Log("Disk " + t.Number + " (target) is back online."); }
                catch (Exception ex) { Log("Disk " + t.Number + " stayed offline (" + ex.Message + ")."); }
            Log("Tip: if Windows keeps the copy offline, that's normal while the original is connected - both drives look identical. " +
                "Use the copy on its own, or bring it online in Disk Management.");
            BeginInvoke((Action)Finished);
        }
    }

    void Finished()
    {
        worker = null;
        if (cts != null) { cts.Dispose(); cts = null; }
        RefreshDisks();
        UpdateButtons();
        if (closeWhenDone) Close();
    }

    void OnClosingForm(object sender, FormClosingEventArgs e)
    {
        if (!Busy) return;
        e.Cancel = true;
        if (closeWhenDone) return;
        var r = MessageBox.Show(this, "A clone is running. Stop it and close?\n\nThe target drive will be left only partly copied.", "HDD Cloner",
            MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
        if (r == DialogResult.Yes && cts != null) { closeWhenDone = true; cts.Cancel(); }
    }

    // Used by --selftest: picks a sensible pair so the screenshot shows the normal layout.
    public void SelectForDemo()
    {
        foreach (ListViewItem it in lvSrc.Items) if (((DiskInfo)it.Tag).IsWindowsDisk) { it.Selected = true; break; }
        foreach (ListViewItem it in lvDst.Items) if (((DiskInfo)it.Tag).TargetLockReason.Length == 0) { it.Selected = true; break; }
        UpdateButtons();
    }
}

// ---------------------------------------------------------------- tests and entry point

// A stream that fails reads touching [badStart, badEnd), like a drive with bad sectors.
class FaultyStream : MemoryStream
{
    readonly long badStart, badEnd;
    public FaultyStream(byte[] data, long badStart, long badEnd) : base(data, false) { this.badStart = badStart; this.badEnd = badEnd; }
    public override int Read(byte[] buffer, int offset, int count)
    {
        long p = Position;
        if (p < badEnd && p + count > badStart) throw new IOException("CRC error (simulated)");
        return base.Read(buffer, offset, count);
    }
}

public static class Program
{
    public static int TestCopy(string srcPath, string dstPath, string outPath)
    {
        var lines = new List<string>();
        long len = new FileInfo(srcPath).Length;
        var engine = new CloneEngine { BufferSize = 1024 * 1024, Token = CancellationToken.None };
        int reports = 0;
        engine.Progress = (p, d, t) => reports++;
        var sw = Stopwatch.StartNew();
        using (var src = new FileStream(srcPath, FileMode.Open, FileAccess.Read))
        using (var dst = new FileStream(dstPath, FileMode.Create, FileAccess.ReadWrite))
        {
            engine.Copy(src, dst, len);
            long v = engine.Verify(src, dst, len);
            lines.Add("copy+verify mismatch=" + v + " reports=" + reports + " ms=" + sw.ElapsedMilliseconds);
            // Corrupt one byte and make sure verify notices.
            dst.Position = len / 2;
            int orig = dst.ReadByte();
            dst.Position = len / 2;
            dst.WriteByte((byte)(orig ^ 0xFF));
            dst.Flush();
            long v2 = engine.Verify(src, dst, len);
            lines.Add("after corruption mismatch=" + v2 + " (expected block containing " + (len / 2) + ")");
            bool ok = v == -1 && v2 >= 0 && v2 <= len / 2 && len / 2 < v2 + engine.BufferSize;
            lines.Add(ok ? "PASS" : "FAIL");
        }
        File.WriteAllLines(outPath, lines);
        return lines.Last() == "PASS" ? 0 : 1;
    }

    public static int TestBad(string outPath)
    {
        var lines = new List<string>();
        var data = new byte[8 * 1024 * 1024];
        new Random(42).NextBytes(data);
        long badStart = 3 * 1024 * 1024 + 512 * 5, badEnd = badStart + 512 * 3; // 3 bad sectors
        bool pass = true;

        // 1. Without skipping, the read error must stop the copy.
        try
        {
            var e1 = new CloneEngine { BufferSize = 1024 * 1024, Token = CancellationToken.None };
            e1.Copy(new FaultyStream(data, badStart, badEnd), new MemoryStream(new byte[data.Length]), data.Length);
            lines.Add("no-skip: copy did NOT fail  -> FAIL"); pass = false;
        }
        catch (IOException) { lines.Add("no-skip: copy stopped on read error -> ok"); }

        // 2. With skipping, bad sectors become zeros and everything else is copied.
        var e2 = new CloneEngine { BufferSize = 1024 * 1024, SkipBad = true, Token = CancellationToken.None };
        var dstBuf = new byte[data.Length];
        var dst = new MemoryStream(dstBuf);
        var src = new FaultyStream(data, badStart, badEnd);
        e2.Copy(src, dst, data.Length);
        bool zeros = true, rest = true;
        for (long i = 0; i < data.Length; i++)
        {
            if (i >= badStart && i < badEnd) { if (dstBuf[i] != 0) zeros = false; }
            else if (dstBuf[i] != data[i]) rest = false;
        }
        lines.Add("skip: badSectors=" + e2.BadSectors + " (expected 3) zerosFilled=" + zeros + " restIdentical=" + rest);
        if (e2.BadSectors != 3 || !zeros || !rest) pass = false;
        long v = e2.Verify(src, dst, data.Length);
        lines.Add("skip: verify mismatch=" + v + " (expected -1) badSectors still " + e2.BadSectors);
        if (v != -1 || e2.BadSectors != 3) pass = false;

        // 3. Cancelling stops the copy.
        var cs = new CancellationTokenSource();
        var e3 = new CloneEngine { BufferSize = 1024 * 1024, Token = cs.Token };
        try
        {
            cs.Cancel();
            e3.Copy(new MemoryStream(data), new MemoryStream(new byte[data.Length]), data.Length);
            lines.Add("cancel: copy did NOT stop -> FAIL"); pass = false;
        }
        catch (OperationCanceledException) { lines.Add("cancel: stopped -> ok"); }

        lines.Add(pass ? "PASS" : "FAIL");
        File.WriteAllLines(outPath, lines);
        return pass ? 0 : 1;
    }

    [STAThread]
    public static int Main(string[] args)
    {
        string iconPath = null;
        int ix = Array.IndexOf(args, "--icon");
        if (ix >= 0 && ix + 1 < args.Length)
        {
            iconPath = args[ix + 1];
            var rest = new List<string>(args);
            rest.RemoveRange(ix, 2);
            args = rest.ToArray();
        }
        try
        {
            if (args.Length == 4 && args[0] == "--testcopy") return TestCopy(args[1], args[2], args[3]);
            if (args.Length == 2 && args[0] == "--testbad") return TestBad(args[1]);

            Application.EnableVisualStyles();
            try { Application.SetCompatibleTextRenderingDefault(false); } catch (InvalidOperationException) { }
            var form = new MainForm(iconPath);
            if (args.Length == 2 && args[0] == "--selftest")
            {
                string png = args[1];
                form.SelectForDemo();
                form.StartPosition = FormStartPosition.Manual;
                form.Location = new Point(40, 40);
                form.Shown += delegate
                {
                    var t = new System.Windows.Forms.Timer { Interval = 800 };
                    t.Tick += delegate
                    {
                        t.Stop();
                        using (var bmp = new Bitmap(form.Width, form.Height))
                        {
                            form.DrawToBitmap(bmp, new Rectangle(0, 0, form.Width, form.Height));
                            bmp.Save(png, System.Drawing.Imaging.ImageFormat.Png);
                        }
                        form.Close();
                    };
                    t.Start();
                };
            }
            Application.Run(form);
            return 0;
        }
        catch (Exception e)
        {
            if (args.Length > 0 && args[0].StartsWith("--test")) { Console.Error.WriteLine(e); return 2; }
            MessageBox.Show("HDD Cloner could not start:\n\n" + e.Message, "HDD Cloner", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
