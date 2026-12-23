param([Parameter(Mandatory)][string]$Output)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$canvas=[Drawing.Bitmap]::new(1200,186,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
$g=[Drawing.Graphics]::FromImage($canvas)
$logo=[Drawing.Image]::FromFile((Join-Path $PSScriptRoot '../Logo.png'))
$gradient=[Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.Rectangle]::new(0,0,1200,186),
    [Drawing.Color]::FromArgb(16,35,70),[Drawing.Color]::FromArgb(35,72,153),12)
$font=[Drawing.Font]::new('Segoe UI',47,[Drawing.FontStyle]::Bold,[Drawing.GraphicsUnit]::Pixel)
$bar=[Drawing.Pen]::new([Drawing.Color]::FromArgb(102,161,255),19)
$bar.StartCap=$bar.EndCap=[Drawing.Drawing2D.LineCap]::Round
try {
    $g.SmoothingMode=[Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.FillRectangle($gradient,0,0,1200,186)
    $g.DrawImage($logo,52,41,104,104)
    $g.DrawString('APlus Project',$font,[Drawing.Brushes]::White,180,60)
    $g.DrawLine($bar,771,51,894,51)
    $bar.Color=[Drawing.Color]::FromArgb(106,214,219)
    $g.DrawLine($bar,896,94,980,94)
    $bar.Color=[Drawing.Color]::FromArgb(205,226,255)
    $g.DrawLine($bar,980,137,1121,137)
    $canvas.Save($Output,[Drawing.Imaging.ImageFormat]::Bmp)
} finally {
    $bar.Dispose();$font.Dispose();$gradient.Dispose();$logo.Dispose();$g.Dispose();$canvas.Dispose()
}
