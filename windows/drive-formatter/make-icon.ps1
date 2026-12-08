# Draws the Drive Formatter icon and writes a multi-size .ico (PNG entries) plus a preview PNG.
param([string]$OutIco, [string]$OutPng)
Add-Type -AssemblyName System.Drawing

function New-RoundRect([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure(); $p
}

function Draw-Icon([int]$S) {
    $bmp = New-Object System.Drawing.Bitmap $S, $S, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
    $g.Clear([System.Drawing.Color]::Transparent)
    $k = $S / 256.0

    # Tile: blue to indigo gradient, rounded.
    $tile = New-RoundRect (8 * $k) (8 * $k) (240 * $k) (240 * $k) (54 * $k)
    $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (New-Object System.Drawing.PointF 0, 0), (New-Object System.Drawing.PointF $S, $S),
        [System.Drawing.Color]::FromArgb(255, 10, 132, 255), [System.Drawing.Color]::FromArgb(255, 88, 86, 214))
    $g.FillPath($grad, $tile)
    $shine = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(38, 255, 255, 255))
    $g.FillPath($shine, (New-RoundRect (8 * $k) (8 * $k) (240 * $k) (110 * $k) (54 * $k)))

    # Hard drive body.
    $white = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
    $g.FillPath($white, (New-RoundRect (44 * $k) (78 * $k) (168 * $k) (100 * $k) (20 * $k)))
    $line = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255, 60, 80, 200)), ([Math]::Max(1, 7 * $k))
    $line.StartCap = 'Round'; $line.EndCap = 'Round'
    $g.DrawLine($line, 64 * $k, 148 * $k, 132 * $k, 148 * $k)
    $led = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 48, 209, 88))
    $g.FillEllipse($led, 178 * $k, 96 * $k, 16 * $k, 16 * $k)
    if ($S -ge 48) {
        $g.DrawLine($line, 64 * $k, 112 * $k, 110 * $k, 112 * $k)
    }

    # Badge: orange circle with a white circular arrow (wipe + refresh).
    $bx = 150 * $k; $by = 150 * $k; $bd = 92 * $k
    $ring = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
    $g.FillEllipse($ring, $bx - 6 * $k, $by - 6 * $k, $bd + 12 * $k, $bd + 12 * $k)
    $orange = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 255, 69, 58))
    $g.FillEllipse($orange, $bx, $by, $bd, $bd)
    $arrowPen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), ([Math]::Max(1.5, 10 * $k))
    $arrowPen.StartCap = 'Round'
    $ax = $bx + 24 * $k; $ay = $by + 24 * $k; $ad = 44 * $k
    $g.DrawArc($arrowPen, $ax, $ay, $ad, $ad, -60, 290)
    # Arrow head at the end of the arc (angle -60 deg = start; head at start pointing clockwise).
    $cx = $ax + $ad / 2; $cy = $ay + $ad / 2; $r = $ad / 2
    $t = -60 * [Math]::PI / 180
    $tipX = $cx + $r * [Math]::Cos($t); $tipY = $cy + $r * [Math]::Sin($t)
    $hs = 16 * $k
    $pts = @(
        (New-Object System.Drawing.PointF ($tipX + $hs * 0.9), ($tipY + $hs * 0.15)),
        (New-Object System.Drawing.PointF ($tipX - $hs * 0.35), ($tipY - $hs * 0.75)),
        (New-Object System.Drawing.PointF ($tipX - $hs * 0.25), ($tipY + $hs * 0.85))
    )
    $g.FillPolygon($ring, [System.Drawing.PointF[]]$pts)

    $g.Dispose()
    $bmp
}

$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = foreach ($s in $sizes) {
    $b = Draw-Icon $s
    $ms = New-Object System.IO.MemoryStream
    $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    if ($s -eq 256 -and $OutPng) { $b.Save($OutPng, [System.Drawing.Imaging.ImageFormat]::Png) }
    $b.Dispose()
    , $ms.ToArray()
}

$fs = [IO.File]::Create($OutIco)
$w = New-Object IO.BinaryWriter $fs
$w.Write([UInt16]0); $w.Write([UInt16]1); $w.Write([UInt16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $len = $pngs[$i].Length
    $w.Write([byte]($(if ($s -ge 256) { 0 } else { $s }))); $w.Write([byte]($(if ($s -ge 256) { 0 } else { $s })))
    $w.Write([byte]0); $w.Write([byte]0); $w.Write([UInt16]1); $w.Write([UInt16]32)
    $w.Write([UInt32]$len); $w.Write([UInt32]$offset)
    $offset += $len
}
foreach ($p in $pngs) { $w.Write($p) }
$w.Close()
"icon written: $OutIco ($((Get-Item $OutIco).Length) bytes)"
