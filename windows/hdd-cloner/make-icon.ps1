# Draws the HDD Cloner icon (two drives + copy arrow) and writes a multi-size .ico plus a preview PNG.
param([string]$OutIco, [string]$OutPng)
Add-Type -AssemblyName System.Drawing

function New-RoundRect([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure(); $p
}

function Draw-Drive($g, [float]$x, [float]$y, [float]$k, $body, $accent, [bool]$detail) {
    $g.FillPath($body, (New-RoundRect ($x * $k) ($y * $k) (124 * $k) (74 * $k) (16 * $k)))
    $pen = New-Object System.Drawing.Pen $accent, ([Math]::Max(1, 6 * $k))
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $g.DrawLine($pen, ($x + 16) * $k, ($y + 52) * $k, ($x + 66) * $k, ($y + 52) * $k)
    if ($detail) { $g.DrawLine($pen, ($x + 16) * $k, ($y + 26) * $k, ($x + 48) * $k, ($y + 26) * $k) }
    $led = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 48, 209, 88))
    $g.FillEllipse($led, ($x + 96) * $k, ($y + 44) * $k, 14 * $k, 14 * $k)
}

function Draw-Icon([int]$S) {
    $bmp = New-Object System.Drawing.Bitmap $S, $S, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
    $g.Clear([System.Drawing.Color]::Transparent)
    $k = $S / 256.0

    $tile = New-RoundRect (8 * $k) (8 * $k) (240 * $k) (240 * $k) (54 * $k)
    $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (New-Object System.Drawing.PointF 0, 0), (New-Object System.Drawing.PointF $S, $S),
        [System.Drawing.Color]::FromArgb(255, 20, 184, 166), [System.Drawing.Color]::FromArgb(255, 37, 99, 235))
    $g.FillPath($grad, $tile)
    $g.FillPath((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(36, 255, 255, 255))),
        (New-RoundRect (8 * $k) (8 * $k) (240 * $k) (110 * $k) (54 * $k)))

    $white = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
    $soft = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(215, 255, 255, 255))
    $ink = [System.Drawing.Color]::FromArgb(255, 30, 80, 170)
    $detail = $S -ge 48
    # Source drive (top-left, slightly faded) and copy drive (bottom-right, solid).
    Draw-Drive $g 30 40 $k $soft $ink $detail
    Draw-Drive $g 102 142 $k $white $ink $detail

    # Curved copy arrow from the source drive down to the copy.
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), ([Math]::Max(1.5, 13 * $k))
    $pen.StartCap = 'Round'
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddBezier(62 * $k, 124 * $k, 62 * $k, 170 * $k, 70 * $k, 180 * $k, 84 * $k, 180 * $k)
    $g.DrawPath($pen, $path)
    $hs = 22 * $k
    $tip = New-Object System.Drawing.PointF (100 * $k), (180 * $k)
    $pts = [System.Drawing.PointF[]]@(
        $tip,
        (New-Object System.Drawing.PointF ($tip.X - $hs), ($tip.Y - $hs * 0.8)),
        (New-Object System.Drawing.PointF ($tip.X - $hs), ($tip.Y + $hs * 0.8)))
    $g.FillPolygon($white, $pts)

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
    $dim = $(if ($s -ge 256) { 0 } else { $s })
    $w.Write([byte]$dim); $w.Write([byte]$dim); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([UInt16]1); $w.Write([UInt16]32); $w.Write([UInt32]$len); $w.Write([UInt32]$offset)
    $offset += $len
}
foreach ($p in $pngs) { $w.Write($p) }
$w.Close()
"icon written: $OutIco"
