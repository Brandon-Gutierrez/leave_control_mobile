# Genera el ícono de "Salidas Temporales": la C de Comteco en blanco sobre rojo,
# con una insignia pequeña de entrada y salida. Sin letras.
#
# Uso (desde control_leaves_mobile):
#   powershell -ExecutionPolicy Bypass -File tool/generate_icons.ps1
#
# Para generar también los íconos del panel web, indicar su carpeta:
#   powershell -ExecutionPolicy Bypass -File tool/generate_icons.ps1 -Web ../control_leaves_web
#
# El símbolo se dibuja aquí en vector, con medidas tomadas de rsc/comteco.png,
# así que no depende de ninguna imagen. Solo usa System.Drawing (Windows): no
# agrega dependencias a la app. Los textos que se imprimen van sin acentos porque
# Windows PowerShell 5.1 lee este archivo como ANSI.
param([string]$Web)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root = Split-Path -Parent $PSScriptRoot
$red = [System.Drawing.ColorTranslator]::FromHtml('#B82E1F') # rojo del logo
$white = [System.Drawing.Color]::White
$redBrush = New-Object System.Drawing.SolidBrush $red
$whiteBrush = New-Object System.Drawing.SolidBrush $white

# Medidas en un lienzo de 1000 con el centro de la C en (500, 500).
$badgeAt = 500 + 560 * [Math]::Cos([Math]::PI / 4) # centro de la insignia (x = y)
$badgeR = 155
$badgeGap = 34 # aire rojo entre la insignia y la C

function New-RoundPen([System.Drawing.Color]$color, [double]$width) {
    $pen = New-Object System.Drawing.Pen $color, ([single]$width)
    $pen.StartCap = 'Round'
    $pen.EndCap = 'Round'
    $pen.LineJoin = 'Round'
    return $pen
}

function Add-Disc($g, $brush, [double]$cx, [double]$cy, [double]$r) {
    $g.FillEllipse($brush, [single]($cx - $r), [single]($cy - $r), [single](2 * $r), [single](2 * $r))
}

# La C con su punto central y las tres ondas. Con insignia, la onda exterior
# termina antes para no chocar con ella.
function Add-Symbol($g, [bool]$withBadge) {
    # C: radios 437 y 235, abierta a la derecha con cortes a 49.5 grados.
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc(63, 63, 874, 874, -49.5, -261)
    $path.AddArc(265, 265, 470, 470, 49.5, 261)
    $path.CloseFigure()
    $g.FillPath($whiteBrush, $path)
    $path.Dispose()

    $outerEnd = if ($withBadge) { 26.5 } else { 40.3 }
    $pen = New-RoundPen $white 42
    # Cada onda: radio, angulo donde empieza (arriba) y donde termina (abajo).
    foreach ($wave in @(@(250, 34.5, 34.5), @(334, 38, 38), @(417, 40.3, $outerEnd))) {
        $a, $from, $to = $wave
        $g.DrawArc($pen, [single](500 - $a), [single](500 - $a), [single](2 * $a), [single](2 * $a), [single](-$from), [single]($from + $to))
    }
    $pen.Dispose()

    Add-Disc $g $whiteBrush 500 500 128
}

# Insignia blanca con dos flechas rojas: arriba hacia afuera (salida), abajo de
# vuelta (retorno).
function Add-Badge($g) {
    Add-Disc $g $redBrush $badgeAt $badgeAt ($badgeR + $badgeGap)
    Add-Disc $g $whiteBrush $badgeAt $badgeAt $badgeR

    $d = 2 * $badgeR
    $reach = $d * 0.29
    $head = $d * 0.155
    $line = New-RoundPen $red ($d * 0.095)
    $edge = New-RoundPen $red ($d * 0.018)
    foreach ($row in @(@{ dy = - $d * 0.145; dir = 1 }, @{ dy = $d * 0.145; dir = -1 })) {
        $y = $badgeAt + $row.dy
        $dir = $row.dir
        $g.DrawLine($line, [single]($badgeAt - $dir * $reach), [single]$y, [single]($badgeAt + $dir * ($reach - $head * 0.8)), [single]$y)
        $points = [System.Drawing.PointF[]]@(
            (New-Object System.Drawing.PointF ([single]($badgeAt + $dir * ($reach + $d * 0.025))), ([single]$y)),
            (New-Object System.Drawing.PointF ([single]($badgeAt + $dir * ($reach - $head))), ([single]($y - $head))),
            (New-Object System.Drawing.PointF ([single]($badgeAt + $dir * ($reach - $head))), ([single]($y + $head)))
        )
        $g.FillPolygon($redBrush, $points)
        $g.DrawPolygon($edge, $points)
    }
    $line.Dispose()
    $edge.Dispose()
}

# Dibuja el ícono en un cuadrado de $size px.
#   $scale      fracción del lado que ocupa el símbolo con su insignia.
#   $background 'full' (rojo hasta los bordes, sin canal alfa, como exige iOS),
#               'tile' (cuadro rojo redondeado con esquinas transparentes) o
#               'none' (transparente, para el primer plano adaptativo).
function New-Icon([int]$size, [double]$scale, [string]$background, [bool]$withBadge) {
    $format = if ($background -eq 'full') { 'Format24bppRgb' } else { 'Format32bppArgb' }
    $bmp = New-Object System.Drawing.Bitmap $size, $size, ([System.Drawing.Imaging.PixelFormat]$format)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.PixelOffsetMode = 'HighQuality'

    if ($background -eq 'full') {
        $g.Clear($red)
    } else {
        $g.Clear([System.Drawing.Color]::Transparent)
    }
    if ($background -eq 'tile') {
        $c = [single]($size * 460 / 1024) # diámetro de las esquinas
        $far = [single]($size - $c)
        $tile = New-Object System.Drawing.Drawing2D.GraphicsPath
        $tile.AddArc(0, 0, $c, $c, 180, 90)
        $tile.AddArc($far, 0, $c, $c, 270, 90)
        $tile.AddArc($far, $far, $c, $c, 0, 90)
        $tile.AddArc(0, $far, $c, $c, 90, 90)
        $tile.CloseFigure()
        $g.FillPath($redBrush, $tile)
        $tile.Dispose()
    }

    # Centra el conjunto (la insignia sobresale abajo a la derecha).
    $min = 63
    $max = if ($withBadge) { $badgeAt + $badgeR } else { 937 }
    $k = $size * $scale / ($max - $min)
    $offset = $size / 2 - ($min + $max) / 2 * $k
    $g.TranslateTransform([single]$offset, [single]$offset)
    $g.ScaleTransform([single]$k, [single]$k)

    Add-Symbol $g $withBadge
    if ($withBadge) { Add-Badge $g }

    $g.Dispose()
    return $bmp
}

function Save-Icon([string]$path, [int]$size, [double]$scale, [string]$background, [bool]$withBadge = $true) {
    $dir = Split-Path -Parent $path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    $bmp = New-Icon $size $scale $background $withBadge
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

$fullScale = 0.78 # fondo completo (iOS, imagen maestra y web)
$tileScale = 0.80 # cuadro redondeado (dentro de la app y Android antiguo)
$adaptiveScale = 0.4667 # primer plano adaptativo: dentro de la zona segura circular
$maskableScale = 0.62 # ícono web recortable: zona segura circular del 80 %

# Imagen maestra (referencia, p. ej. para tiendas).
Save-Icon (Join-Path $root 'tool/icon/app_icon.png') 1024 $fullScale 'full'
# Con las esquinas transparentes, para maquetas y documentos.
Save-Icon (Join-Path $root 'tool/icon/app_icon_transparent.png') 1024 $tileScale 'tile'
# Logo que se muestra dentro de la app (AppLogo).
Save-Icon (Join-Path $root 'rsc/logo.png') 512 $tileScale 'tile'

# Android: ícono clásico y primer plano del ícono adaptativo (108 dp). El fondo
# adaptativo es el mismo rojo (values/ic_launcher_background.xml).
$res = Join-Path $root 'android/app/src/main/res'
$densities = @{ mdpi = 1.0; hdpi = 1.5; xhdpi = 2.0; xxhdpi = 3.0; xxxhdpi = 4.0 }
foreach ($name in $densities.Keys) {
    $k = $densities[$name]
    Save-Icon (Join-Path $res "mipmap-$name/ic_launcher.png") ([int](48 * $k)) $tileScale 'tile'
    Save-Icon (Join-Path $res "mipmap-$name/ic_launcher_foreground.png") ([int](108 * $k)) $adaptiveScale 'none'
}
# Pantalla de arranque en Android 11 o anterior: 160 dp, el mismo tamaño que el
# logo de la primera pantalla de Flutter.
Save-Icon (Join-Path $res 'drawable-xxhdpi/launch_logo.png') 480 $tileScale 'tile'

# iOS: todos los tamaños de AppIcon (sin transparencia).
$ios = Join-Path $root 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
$sizes = @{
    'Icon-App-20x20@1x.png' = 20; 'Icon-App-20x20@2x.png' = 40; 'Icon-App-20x20@3x.png' = 60
    'Icon-App-29x29@1x.png' = 29; 'Icon-App-29x29@2x.png' = 58; 'Icon-App-29x29@3x.png' = 87
    'Icon-App-40x40@1x.png' = 40; 'Icon-App-40x40@2x.png' = 80; 'Icon-App-40x40@3x.png' = 120
    'Icon-App-60x60@2x.png' = 120; 'Icon-App-60x60@3x.png' = 180
    'Icon-App-76x76@1x.png' = 76; 'Icon-App-76x76@2x.png' = 152
    'Icon-App-83.5x83.5@2x.png' = 167; 'Icon-App-1024x1024@1x.png' = 1024
}
foreach ($file in $sizes.Keys) {
    Save-Icon (Join-Path $ios $file) $sizes[$file] $fullScale 'full'
}

# Panel web (opcional).
if ($Web) {
    $webRoot = (Resolve-Path $Web).Path
    if (-not (Test-Path (Join-Path $webRoot 'web/index.html'))) {
        throw "No es la carpeta del panel web (falta web/index.html): $webRoot"
    }
    Save-Icon (Join-Path $webRoot 'rsc/logo.png') 512 $tileScale 'tile'
    # Pestaña del navegador: solo la C, porque a ese tamaño la insignia no se ve.
    Save-Icon (Join-Path $webRoot 'web/favicon.png') 32 $tileScale 'tile' $false
    foreach ($s in 192, 512) {
        # Sin transparencia: Icon-192 también es el apple-touch-icon.
        Save-Icon (Join-Path $webRoot "web/icons/Icon-$s.png") $s $fullScale 'full'
        Save-Icon (Join-Path $webRoot "web/icons/Icon-maskable-$s.png") $s $maskableScale 'full'
    }
}

$redBrush.Dispose()
$whiteBrush.Dispose()
Write-Host 'Iconos generados.'
