# Renders the Asim Call logo PNGs (same design as app/assets/logo/logo.svg)
# with WPF — no external tools needed. Run on Windows:
#   pwsh -File tools/render_logo.ps1
Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase

$out = Join-Path $PSScriptRoot '..\app\assets\logo'
New-Item -ItemType Directory -Force $out | Out-Null

function Brush([string]$hex) { [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.ColorConverter]::ConvertFromString($hex)) }
function Grad([string]$a, [string]$b) {
  [System.Windows.Media.LinearGradientBrush]::new(
    [System.Windows.Media.ColorConverter]::ConvertFromString($a),
    [System.Windows.Media.ColorConverter]::ConvertFromString($b),
    [System.Windows.Point]::new(0, 0), [System.Windows.Point]::new(1, 1))
}

$handset = 'M20.01 15.38c-1.23 0-2.42-.2-3.53-.56-.35-.12-.74-.03-1.01.24l-1.57 1.97c-2.83-1.35-5.48-3.9-6.89-6.83l1.95-1.66c.27-.28.35-.67.24-1.02-.37-1.11-.56-2.3-.56-3.53 0-.54-.45-.99-.99-.99H4.19C3.65 3 3 3.24 3 3.99 3 13.28 10.73 21 20.01 21c.71 0 .99-.63.99-1.18v-3.45c0-.54-.45-.99-.99-.99z'

# Draws the mark in a 1024 coordinate space.
#   $background: 'rounded' | 'square' | 'none'
#   $markScale : scale of bubble+handset around the centre (adaptive icon safe zone)
function Draw-Mark($dc, [string]$background, [double]$markScale) {
  $bg = Grad '#1E5BFF' '#00C2A8'
  switch ($background) {
    'rounded' { $dc.DrawRoundedRectangle($bg, $null, [System.Windows.Rect]::new(0, 0, 1024, 1024), 230, 230) }
    'square'  { $dc.DrawRectangle($bg, $null, [System.Windows.Rect]::new(0, 0, 1024, 1024)) }
  }
  $dc.PushTransform([System.Windows.Media.ScaleTransform]::new($markScale, $markScale, 512, 512))
  $white = Brush '#FFFFFF'
  $dc.DrawEllipse($white, $null, [System.Windows.Point]::new(512, 490), 300, 300)
  $dc.DrawGeometry($white, $null, [System.Windows.Media.Geometry]::Parse('M300 690 L238 860 L430 770 Z'))

  $g = [System.Windows.Media.Geometry]::Parse($handset).Clone()
  $tg = [System.Windows.Media.TransformGroup]::new()
  $tg.Children.Add([System.Windows.Media.ScaleTransform]::new(15, 15))
  $tg.Children.Add([System.Windows.Media.TranslateTransform]::new(332, 310))
  $g.Transform = $tg
  $dc.DrawGeometry((Grad '#1E5BFF' '#3D7BFF'), $null, $g)

  $pen = [System.Windows.Media.Pen]::new((Brush '#00C2A8'), 34)
  $pen.StartLineCap = 'Round'; $pen.EndLineCap = 'Round'
  $dc.DrawGeometry($null, $pen, [System.Windows.Media.Geometry]::Parse('M565 340 A95 95 0 0 1 660 435'))
  $dc.DrawGeometry($null, $pen, [System.Windows.Media.Geometry]::Parse('M565 270 A165 165 0 0 1 730 435'))
  $dc.Pop()
}

function Save-Png($visual, [int]$w, [int]$h, [string]$name) {
  $bmp = [System.Windows.Media.Imaging.RenderTargetBitmap]::new($w, $h, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
  $bmp.Render($visual)
  $enc = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
  $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
  $fs = [System.IO.File]::Create((Join-Path $out $name))
  $enc.Save($fs); $fs.Close()
  Write-Host "wrote $name ($w x $h)"
}

function Render([int]$size, [string]$bg, [double]$scale, [string]$name) {
  $v = [System.Windows.Media.DrawingVisual]::new()
  $dc = $v.RenderOpen()
  $dc.PushTransform([System.Windows.Media.ScaleTransform]::new($size / 1024, $size / 1024))
  Draw-Mark $dc $bg $scale
  $dc.Pop(); $dc.Close()
  Save-Png $v $size $size $name
}

# iOS / legacy Android icon: full-bleed square (the OS applies its own mask)
Render 1024 'square' 1.0 'app_icon.png'
# Android adaptive foreground: transparent, mark inside the 66% safe zone
Render 1024 'none' 0.62 'app_icon_foreground.png'
# In-app / splash logo with rounded corners
Render 768 'rounded' 1.0 'splash_logo.png'
Render 512 'rounded' 1.0 'logo_512.png'

# Wordmark: logo + "Asim Call" + "عاصم كول"
$v = [System.Windows.Media.DrawingVisual]::new()
$dc = $v.RenderOpen()
$dc.PushTransform([System.Windows.Media.ScaleTransform]::new(0.4, 0.4))
Draw-Mark $dc 'rounded' 1.0
$dc.Pop()
$ci = [System.Globalization.CultureInfo]::InvariantCulture
$en = [System.Windows.Media.FormattedText]::new('Asim Call', $ci, 'LeftToRight',
  [System.Windows.Media.Typeface]::new([System.Windows.Media.FontFamily]::new('Segoe UI'), 'Normal', 'Bold', 'Normal'),
  190, (Brush '#0F2A6B'), 1.0)
$dc.DrawText($en, [System.Windows.Point]::new(460, 20))
# "عاصم كول" written as code points so the script is encoding-independent
$arText = -join ([char[]](0x0639, 0x0627, 0x0635, 0x0645, 0x20, 0x0643, 0x0648, 0x0644))
$ar = [System.Windows.Media.FormattedText]::new($arText,[System.Globalization.CultureInfo]::GetCultureInfo('ar'), 'RightToLeft',
  [System.Windows.Media.Typeface]::new([System.Windows.Media.FontFamily]::new('Segoe UI'), 'Normal', 'SemiBold', 'Normal'),
  120, (Brush '#00A891'), 1.0)
$dc.DrawText($ar, [System.Windows.Point]::new(460 + $ar.Width, 250))
$dc.Close()
Save-Png $v 1460 420 'logo_wordmark.png'
