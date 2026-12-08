# RoboCopy GUI - a simple front-end for Windows robocopy
# Run with: RoboCopy-GUI.bat  (or: powershell -ExecutionPolicy Bypass -File RoboCopy-GUI.ps1)

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
try { [System.Text.Encoding]::RegisterProvider([System.Text.CodePagesEncodingProvider]::Instance) } catch {}
$oemEnc = [System.Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)

$script:proc = $null
$script:reader = $null
$script:tmpOut = $null

# ---------- helpers ----------
function Quote-Path([string]$p) {
    $p = $p.Trim().Trim('"')
    if ($p.EndsWith('\')) { $p += '.' }          # "E:\" would escape the quote
    return '"' + $p + '"'
}

function Build-Args {
    $a = @()
    $a += Quote-Path $txtSrc.Text
    $a += Quote-Path $txtDst.Text
    if ($chkMir.Checked)      { $a += '/MIR' }
    elseif ($chkSub.Checked)  { $a += '/E' }
    if ($chkMove.Checked)     { $a += '/MOVE' }
    if ($chkXO.Checked)       { $a += '/XO' }
    if ($chkAttr.Checked)     { $a += '/COPY:DAT'; $a += '/DCOPY:T' }
    if ($chkXJ.Checked)       { $a += '/XJ' }
    if ($chkList.Checked)     { $a += '/L' }
    if ($chkNet.Checked)      { $a += '/Z' }
    if (-not $chkNames.Checked) { $a += '/NFL'; $a += '/NDL' }
    $a += "/MT:$([int]$numThreads.Value)"
    $a += "/R:$([int]$numRetry.Value)"
    $a += "/W:$([int]$numWait.Value)"
    $a += '/NP'
    $xd = $txtXD.Lines | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    if ($xd) { $a += '/XD'; $a += ($xd | ForEach-Object { Quote-Path $_ }) }
    $xf = $txtXF.Text -split '[;,\r\n]' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    if ($xf) { $a += '/XF'; $a += ($xf | ForEach-Object { Quote-Path $_ }) }
    if ($chkLog.Checked -and $txtLog.Text.Trim()) { $a += '/TEE'; $a += ('/LOG:' + (Quote-Path $txtLog.Text)) }
    return ($a -join ' ')
}

function Update-Preview { $txtCmd.Text = 'robocopy ' + (Build-Args) }

function Pick-Folder($textBox) {
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.ShowNewFolderButton = $true
    if ($textBox.Text -and (Test-Path -LiteralPath $textBox.Text)) { $d.SelectedPath = $textBox.Text }
    if ($d.ShowDialog() -eq 'OK') { $textBox.Text = $d.SelectedPath }
}

function Append-Out([string]$s) {
    if (-not $s) { return }
    if ($txtOut.TextLength -gt 2000000) { $txtOut.Text = "...(older output trimmed)...`r`n" + $txtOut.Text.Substring(1000000) }
    $txtOut.AppendText($s)
}

function Describe-Exit([int]$c) {
    if ($c -ge 16) { return "FATAL ERROR (code $c) - nothing copied. Check paths and permissions." }
    if ($c -ge 8)  { return "Finished with FAILURES (code $c) - some files could not be copied. See the output/log." }
    $m = @()
    if ($c -band 1) { $m += 'files copied' }
    if ($c -band 2) { $m += 'extra files found in destination' }
    if ($c -band 4) { $m += 'mismatched files found' }
    if ($c -eq 0)   { $m += 'nothing to copy - destination already up to date' }
    return "SUCCESS (code $c): " + ($m -join ', ')
}

function Set-Running([bool]$r) {
    $btnStart.Enabled = -not $r
    $btnStop.Enabled = $r
    foreach ($c in $grpPaths, $grpOpts, $grpEx) { $c.Enabled = -not $r }
}

# ---------- icon (drawn in code, saved next to the script as RoboCopy-GUI.ico) ----------
function New-AppIconBitmap([int]$s) {
    $bmp = New-Object System.Drawing.Bitmap($s, $s, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.Clear([System.Drawing.Color]::Transparent)
    $f = $s / 256.0
    function RR($x, $y, $w, $h, $r) {
        $p = New-Object System.Drawing.Drawing2D.GraphicsPath
        $p.AddArc($x, $y, $r, $r, 180, 90); $p.AddArc($x + $w - $r, $y, $r, $r, 270, 90)
        $p.AddArc($x + $w - $r, $y + $h - $r, $r, $r, 0, 90); $p.AddArc($x, $y + $h - $r, $r, $r, 90, 90)
        $p.CloseFigure(); return $p
    }
    # background tile
    $bg = RR (8*$f) (8*$f) (240*$f) (240*$f) (56*$f)
    $br = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.PointF(0,0)), (New-Object System.Drawing.PointF($s,$s)), [System.Drawing.Color]::FromArgb(37,99,235), [System.Drawing.Color]::FromArgb(14,165,233))
    $g.FillPath($br, $bg)
    # two folders
    $folder = [System.Drawing.Color]::FromArgb(253,224,71); $tab = [System.Drawing.Color]::FromArgb(250,204,21)
    foreach ($fx in 30, 140) {
        $g.FillPath((New-Object System.Drawing.SolidBrush($tab)), (RR ($fx*$f) (70*$f) (40*$f) (24*$f) (10*$f)))
        $g.FillPath((New-Object System.Drawing.SolidBrush($folder)), (RR ($fx*$f) (82*$f) (86*$f) (64*$f) (12*$f)))
    }
    # arrow
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, [single](18*$f))
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $g.DrawLine($pen, [single](58*$f), [single](190*$f), [single](170*$f), [single](190*$f))
    $head = [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF((150*$f),(160*$f))), (New-Object System.Drawing.PointF((205*$f),(190*$f))), (New-Object System.Drawing.PointF((150*$f),(220*$f))))
    $g.FillPolygon([System.Drawing.Brushes]::White, $head)
    $g.Dispose(); return $bmp
}

function Save-AppIcon([string]$path) {
    $sizes = 16, 24, 32, 48, 64, 256
    $pngs = foreach ($sz in $sizes) { $b = New-AppIconBitmap $sz; $ms = New-Object IO.MemoryStream; $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose(); ,$ms.ToArray() }
    $out = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter($out)
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $d = if ($sizes[$i] -ge 256) { 0 } else { $sizes[$i] }
        $w.Write([byte]$d); $w.Write([byte]$d); $w.Write([byte]0); $w.Write([byte]0)
        $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$offset)
        $offset += $pngs[$i].Length
    }
    foreach ($p in $pngs) { $w.Write($p) }
    [IO.File]::WriteAllBytes($path, $out.ToArray())
}

$iconPath = Join-Path $PSScriptRoot 'RoboCopy-GUI.ico'
if (-not (Test-Path -LiteralPath $iconPath)) { try { Save-AppIcon $iconPath } catch {} }
if ($args -contains '-MakeIconOnly') { return }
if ($args -contains '-MakeShortcut') {
    $desk = [Environment]::GetFolderPath('Desktop')
    $sh = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $desk 'RoboCopy GUI.lnk'))
    $sh.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $sh.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
    $sh.WorkingDirectory = $PSScriptRoot
    $sh.IconLocation = "$iconPath,0"
    $sh.WindowStyle = 7
    $sh.Description = 'RoboCopy GUI'
    $sh.Save()
    "Shortcut 'RoboCopy GUI' created on your Desktop."
    return
}

# ---------- form ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'RoboCopy GUI'
$form.Size = New-Object System.Drawing.Size(900, 844)
$form.MinimumSize = New-Object System.Drawing.Size(760, 700)
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)
$form.AutoScaleMode = 'Dpi'
try { $form.Icon = New-Object System.Drawing.Icon($iconPath) } catch {}

function New-Ctl($type, $x, $y, $w, $h, $parent, $text = $null) {
    $c = New-Object "System.Windows.Forms.$type"
    $c.Location = New-Object System.Drawing.Point($x, $y)
    $c.Size = New-Object System.Drawing.Size($w, $h)
    if ($null -ne $text) { $c.Text = $text }
    $parent.Controls.Add($c)
    return $c
}
$AT = [System.Windows.Forms.AnchorStyles]

# --- Paths ---
$grpPaths = New-Ctl GroupBox 10 8 864 120 $form 'Folders'
$grpPaths.Anchor = $AT::Top -bor $AT::Left -bor $AT::Right
New-Ctl Label 12 27 80 20 $grpPaths 'Copy from:' | Out-Null
$txtSrc = New-Ctl TextBox 95 24 650 24 $grpPaths
$txtSrc.Anchor = $AT::Top -bor $AT::Left -bor $AT::Right
$btnSrc = New-Ctl Button 755 22 95 27 $grpPaths 'Browse...'
$btnSrc.Anchor = $AT::Top -bor $AT::Right
New-Ctl Label 12 59 80 20 $grpPaths 'Copy to:' | Out-Null
$txtDst = New-Ctl TextBox 95 56 650 24 $grpPaths
$txtDst.Anchor = $AT::Top -bor $AT::Left -bor $AT::Right
$btnDst = New-Ctl Button 755 54 95 27 $grpPaths 'Browse...'
$btnDst.Anchor = $AT::Top -bor $AT::Right
$chkLog = New-Ctl CheckBox 12 89 82 22 $grpPaths 'Log file:'
$txtLog = New-Ctl TextBox 95 88 650 24 $grpPaths
$txtLog.Anchor = $AT::Top -bor $AT::Left -bor $AT::Right
$txtLog.Text = Join-Path ([Environment]::GetFolderPath('Desktop')) 'robocopy log.txt'
$btnLog = New-Ctl Button 755 86 95 27 $grpPaths 'Choose...'
$btnLog.Anchor = $AT::Top -bor $AT::Right

# --- Options ---
$grpOpts = New-Ctl GroupBox 10 134 430 254 $form 'Options'
$chkSub   = New-Ctl CheckBox 12 22 410 22 $grpOpts 'Include subfolders, including empty ones (/E)'
$chkXO    = New-Ctl CheckBox 12 46 410 22 $grpOpts "Don't overwrite newer files in destination (/XO)"
$chkAttr  = New-Ctl CheckBox 12 70 410 22 $grpOpts 'Keep dates and attributes (/COPY:DAT /DCOPY:T)'
$chkXJ    = New-Ctl CheckBox 12 94 410 22 $grpOpts 'Skip junction links - avoids loops in user folders (/XJ)'
$chkNames = New-Ctl CheckBox 12 118 410 22 $grpOpts 'Show every file name in output'
$chkList  = New-Ctl CheckBox 12 142 410 22 $grpOpts 'Test run only - list what would happen, copy nothing (/L)'
$chkMir   = New-Ctl CheckBox 12 166 410 22 $grpOpts 'MIRROR - DELETES files in destination not in source (/MIR)'
$chkMove  = New-Ctl CheckBox 12 190 410 22 $grpOpts 'MOVE - deletes files from source after copying (/MOVE)'
$chkNet   = New-Ctl CheckBox 12 214 410 22 $grpOpts 'Network mode - resume big files if connection drops (/Z)'
$chkNet.ForeColor = [System.Drawing.Color]::DarkBlue
$chkMir.ForeColor = [System.Drawing.Color]::DarkRed
$chkMove.ForeColor = [System.Drawing.Color]::DarkRed
$chkSub.Checked = $true; $chkXO.Checked = $true; $chkAttr.Checked = $true; $chkXJ.Checked = $true; $chkNames.Checked = $true; $chkLog.Checked = $true

# --- Exclusions & speed ---
$grpEx = New-Ctl GroupBox 450 134 424 254 $form 'Exclude and speed'
$grpEx.Anchor = $AT::Top -bor $AT::Left -bor $AT::Right
New-Ctl Label 12 22 400 18 $grpEx 'Skip these folders (one per line, full path or just a name):' | Out-Null
$txtXD = New-Ctl TextBox 12 42 398 70 $grpEx
$txtXD.Multiline = $true; $txtXD.ScrollBars = 'Vertical'
$txtXD.Anchor = $AT::Top -bor $AT::Left -bor $AT::Right
New-Ctl Label 12 118 400 18 $grpEx 'Skip these files (separate with ;  wildcards ok, e.g. *.tmp):' | Out-Null
$txtXF = New-Ctl TextBox 12 138 398 24 $grpEx 'desktop.ini; thumbs.db; *.tmp; ~$*'
$txtXF.Anchor = $AT::Top -bor $AT::Left -bor $AT::Right
New-Ctl Label 12 176 60 20 $grpEx 'Threads:' | Out-Null
$numThreads = New-Ctl NumericUpDown 72 173 60 24 $grpEx
$numThreads.Minimum = 1; $numThreads.Maximum = 128; $numThreads.Value = 16
New-Ctl Label 145 176 55 20 $grpEx 'Retries:' | Out-Null
$numRetry = New-Ctl NumericUpDown 200 173 55 24 $grpEx
$numRetry.Minimum = 0; $numRetry.Maximum = 100; $numRetry.Value = 1
New-Ctl Label 268 176 85 20 $grpEx 'Wait (secs):' | Out-Null
$numWait = New-Ctl NumericUpDown 350 173 55 24 $grpEx
$numWait.Minimum = 0; $numWait.Maximum = 600; $numWait.Value = 1

# --- Command preview ---
New-Ctl Label 12 396 200 18 $form 'Command that will run:' | Out-Null
$txtCmd = New-Ctl TextBox 12 416 760 24 $form
$txtCmd.ReadOnly = $true
$txtCmd.Anchor = $AT::Top -bor $AT::Left -bor $AT::Right
$btnCopyCmd = New-Ctl Button 780 414 94 27 $form 'Copy'
$btnCopyCmd.Anchor = $AT::Top -bor $AT::Right

# --- Buttons ---
$btnStart = New-Ctl Button 12 450 140 36 $form 'Start copy'
$btnStart.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
$btnStop = New-Ctl Button 162 450 100 36 $form 'Stop'
$btnStop.Enabled = $false
$btnOpenDst = New-Ctl Button 272 450 140 36 $form 'Open destination'
$lblStatus = New-Ctl Label 425 460 450 22 $form 'Ready.'
$lblStatus.Anchor = $AT::Top -bor $AT::Left -bor $AT::Right
$lblStatus.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)

# --- Output ---
$txtOut = New-Ctl TextBox 12 496 862 300 $form
$txtOut.Multiline = $true; $txtOut.ScrollBars = 'Both'; $txtOut.WordWrap = $false; $txtOut.ReadOnly = $true
$txtOut.Font = New-Object System.Drawing.Font('Consolas', 9)
$txtOut.BackColor = [System.Drawing.Color]::Black; $txtOut.ForeColor = [System.Drawing.Color]::LightGray
$txtOut.Anchor = $AT::Top -bor $AT::Bottom -bor $AT::Left -bor $AT::Right

# ---------- events ----------
$btnSrc.Add_Click({ Pick-Folder $txtSrc })
$btnDst.Add_Click({ Pick-Folder $txtDst })
$btnLog.Add_Click({
    $d = New-Object System.Windows.Forms.SaveFileDialog
    $d.Filter = 'Text files (*.txt)|*.txt|All files (*.*)|*.*'
    $d.FileName = [IO.Path]::GetFileName($txtLog.Text)
    if ($d.ShowDialog() -eq 'OK') { $txtLog.Text = $d.FileName }
})
$btnCopyCmd.Add_Click({ [System.Windows.Forms.Clipboard]::SetText($txtCmd.Text); $lblStatus.Text = 'Command copied to clipboard.' })
$btnOpenDst.Add_Click({ if (Test-Path -LiteralPath $txtDst.Text) { Start-Process explorer.exe -ArgumentList (Quote-Path $txtDst.Text) } })

foreach ($c in $txtSrc, $txtDst, $txtLog, $txtXD, $txtXF) { $c.Add_TextChanged({ Update-Preview }) }
foreach ($c in $chkSub, $chkXO, $chkAttr, $chkXJ, $chkNames, $chkList, $chkMir, $chkMove, $chkLog, $chkNet) { $c.Add_CheckedChanged({ Update-Preview }) }
foreach ($c in $numThreads, $numRetry, $numWait) { $c.Add_ValueChanged({ Update-Preview }) }

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 300
$timer.Add_Tick({
    if (-not $script:reader -and (Test-Path -LiteralPath $script:tmpOut)) {
        try { $fs = [IO.FileStream]::new($script:tmpOut, 'Open', 'Read', 'ReadWrite'); $script:reader = [IO.StreamReader]::new($fs, $oemEnc) } catch {}
    }
    if ($script:reader) { Append-Out ($script:reader.ReadToEnd()) }
    if ($script:proc -and $script:proc.HasExited) {
        $timer.Stop()
        Start-Sleep -Milliseconds 200
        if ($script:reader) { Append-Out ($script:reader.ReadToEnd()); $script:reader.Dispose(); $script:reader = $null }
        Remove-Item -LiteralPath $script:tmpOut -ErrorAction SilentlyContinue
        $code = $script:proc.ExitCode
        $msg = if ($script:stopped) { "Stopped by you. Run again to resume - files already copied are skipped." } else { Describe-Exit $code }
        $lblStatus.Text = $msg
        $lblStatus.ForeColor = if ($script:stopped -or $code -ge 8) { [System.Drawing.Color]::DarkRed } else { [System.Drawing.Color]::DarkGreen }
        Append-Out "`r`n==== $msg ====`r`n"
        $script:proc = $null
        Set-Running $false
    }
})

$btnStart.Add_Click({
    $src = $txtSrc.Text.Trim().Trim('"'); $dst = $txtDst.Text.Trim().Trim('"')
    if (-not $src -or -not (Test-Path -LiteralPath $src -PathType Container)) { [System.Windows.Forms.MessageBox]::Show('Choose a "Copy from" folder that exists.', 'RoboCopy GUI', 'OK', 'Warning') | Out-Null; return }
    if (-not $dst) { [System.Windows.Forms.MessageBox]::Show('Choose a "Copy to" folder.', 'RoboCopy GUI', 'OK', 'Warning') | Out-Null; return }
    if ([IO.Path]::GetFullPath($src).TrimEnd('\') -ieq [IO.Path]::GetFullPath($dst).TrimEnd('\')) { [System.Windows.Forms.MessageBox]::Show('Source and destination are the same folder.', 'RoboCopy GUI', 'OK', 'Warning') | Out-Null; return }
    if (-not $chkList.Checked) {
        if ($chkMir.Checked) {
            $r = [System.Windows.Forms.MessageBox]::Show("MIRROR is on.`n`nAny file in`n$dst`nthat is NOT in`n$src`nwill be PERMANENTLY DELETED.`n`nContinue?", 'Confirm mirror', 'YesNo', 'Warning')
            if ($r -ne 'Yes') { return }
        }
        if ($chkMove.Checked) {
            $r = [System.Windows.Forms.MessageBox]::Show("MOVE is on.`n`nFiles will be DELETED from`n$src`nafter they are copied.`n`nContinue?", 'Confirm move', 'YesNo', 'Warning')
            if ($r -ne 'Yes') { return }
        }
    }
    $script:stopped = $false
    $script:tmpOut = Join-Path $env:TEMP ("robocopy-gui-" + [guid]::NewGuid().ToString('N') + '.txt')
    $txtOut.Clear()
    Append-Out ("> robocopy " + (Build-Args) + "`r`n`r`n")
    $lblStatus.ForeColor = [System.Drawing.Color]::Black
    $lblStatus.Text = if ($chkList.Checked) { 'Test run in progress...' } else { 'Copying... (you can Stop and resume later)' }
    try {
        $script:proc = Start-Process robocopy.exe -ArgumentList (Build-Args) -NoNewWindow -PassThru -RedirectStandardOutput $script:tmpOut
    } catch {
        $lblStatus.Text = "Could not start robocopy: $_"; return
    }
    Set-Running $true
    $timer.Start()
})

$btnStop.Add_Click({
    if ($script:proc -and -not $script:proc.HasExited) {
        $script:stopped = $true
        try { $script:proc.Kill() } catch {}
        $lblStatus.Text = 'Stopping...'
    }
})

# Network mode: switch to network-friendly speed/retry settings (and back)
$chkNet.Add_CheckedChanged({
    if ($chkNet.Checked) { $numThreads.Value = 8;  $numRetry.Value = 5; $numWait.Value = 5 }
    else                 { $numThreads.Value = 16; $numRetry.Value = 1; $numWait.Value = 1 }
})
# Auto-tick network mode when a \\network path is entered
foreach ($c in $txtSrc, $txtDst) { $c.Add_Leave({ if (($txtSrc.Text.Trim().StartsWith('\\') -or $txtDst.Text.Trim().StartsWith('\\')) -and -not $chkNet.Checked) { $chkNet.Checked = $true } }) }

$chkMir.Add_CheckedChanged({ if ($chkMir.Checked) { $chkSub.Checked = $true } ; $chkSub.Enabled = -not $chkMir.Checked })

$form.Add_FormClosing({
    if ($script:proc -and -not $script:proc.HasExited) {
        $r = [System.Windows.Forms.MessageBox]::Show('A copy is still running. Stop it and close?', 'RoboCopy GUI', 'YesNo', 'Question')
        if ($r -ne 'Yes') { $_.Cancel = $true; return }
        try { $script:proc.Kill() } catch {}
    }
})

Update-Preview
[void]$form.ShowDialog()
