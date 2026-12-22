# Breath of Fire IV launcher and installer (Windows).
#
# Run from a checkout (Install.bat, or BoF4-Installer.exe after it downloads
# one) it installs: it takes the player's own disc image, gets the tools
# (Visual Studio Build Tools and Odin), recompiles and builds the port in the
# checkout, copies the finished game and this launcher to the folder chosen
# and makes shortcuts. The recompiled code derives from the game and is never
# distributed (docs/projeto/adr/0004).
#
# Run from the game's folder (its shortcut) it is the game's launcher: quick
# settings written to bof4.ini, and Play.
#
# Look: warm black with an emblem on the right (emblem.png next to this
# script, else one painted here); a background.jpg (or .png) next to it
# replaces the backdrop. The window follows
# Windows' language (Portuguese or English).
#
# Without a window (tests, scripts):
#   install.ps1 -Disc <file.cue> [-GogDir <folder>] [-InstallDir <folder>] [-NoShortcuts]
#               [-Patcher <"BoF IV Uncensored" patcher folder> [-JpDisc <Japanese Track 1 .bin>]]
#   install.ps1 -Preview <file.png>   draws the window into a picture
param([string]$Disc = '', [string]$GogDir = '', [string]$InstallDir = '', [string]$Patcher = '', [string]$JpDisc = '', [switch]$NoShortcuts, [string]$Preview = '')

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'

Add-Type -Namespace Bof4 -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool ReleaseCapture();
[DllImport("user32.dll")] public static extern int SendMessage(System.IntPtr hWnd, int msg, int wParam, int lParam);
'@

# --- Where things are -----------------------------------------------------
$Here = $PSScriptRoot
$GameMode = Test-Path (Join-Path $Here 'bof4.exe')
if ($GameMode) {
    $Root = $Here
    $Port = $Here
} else {
    $Root = Split-Path -Parent (Split-Path -Parent $Here)
    $Port = Join-Path $Root 'port'
}
$Assets = Join-Path $Port 'assets'
$OdinTag = 'dev-2026-10'
$OdinUrl = "https://github.com/odin-lang/Odin/releases/download/$OdinTag/odin-windows-amd64-$OdinTag.zip"
$OdinDir = Join-Path $Root 'tools\odin'
$Tracks = @('Breath of Fire IV.cue', 'Breath of Fire IV (Track 1).bin', 'Breath of Fire IV (Track 2).bin')
$DefaultInstall = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Programs\Breath of Fire IV'
# What the game needs next to bof4.exe.
$Runtime = @('bof4.exe', 'SDL2.dll', 'assets', 'translations')

# --- Text -----------------------------------------------------------------
$PT = (Get-Culture).TwoLetterISOLanguageName -eq 'pt'
function T($pt, $en) { if ($PT) { return $pt } return $en }

# --- Look -----------------------------------------------------------------
# Warm black, gold-edged fields, one glowing gold button, an emblem on the
# right (emblem.png next to this script, else a painted one).
$W = 1100
$H = 640
$X0 = 70
$C_Text = [Drawing.Color]::FromArgb(236, 226, 206)
$C_Dim = [Drawing.Color]::FromArgb(150, 140, 122)
$C_Gold = [Drawing.Color]::FromArgb(214, 172, 88)
$C_GoldHi = [Drawing.Color]::FromArgb(246, 214, 132)
$C_Fire = [Drawing.Color]::FromArgb(232, 112, 40)
$C_Fill = [Drawing.Color]::FromArgb(52, 43, 22)
$C_Btn = [Drawing.Color]::FromArgb(24, 19, 13)
$C_BtnHot = [Drawing.Color]::FromArgb(58, 46, 24)

# The project's fonts (port/assets/fonts), else Windows' own.
$fonts = New-Object Drawing.Text.PrivateFontCollection
foreach ($f in @('Mulish-SemiBold.ttf', 'Mulish-ExtraBold.ttf')) {
    $p = Join-Path $Assets "fonts\$f"
    if (Test-Path $p) { $fonts.AddFontFile($p) }
}
function Get-Family($name, $fallback) {
    foreach ($fam in $fonts.Families) { if ($fam.Name -eq $name) { return $fam } }
    return New-Object Drawing.FontFamily($fallback)
}
$FamSerif = New-Object Drawing.FontFamily('Georgia')
$FamBody = Get-Family 'Mulish SemiBold' 'Segoe UI'
$FamBold = Get-Family 'Mulish ExtraBold' 'Segoe UI'
function New-Font($fam, $px, $style = 'Regular') { New-Object Drawing.Font($fam, $px, [Drawing.FontStyle]$style, [Drawing.GraphicsUnit]::Pixel) }
$F_Hero = New-Font $FamSerif 40
$F_Sub = New-Font $FamBody 15
$F_Label = New-Font $FamBody 15
$F_Tag = New-Font $FamBold 13
$F_Body = New-Font $FamBody 13
$F_Field = New-Font $FamBody 15
$F_Button = New-Font $FamSerif 20 'Bold'
$F_Chrome = New-Font $FamBody 12

# The gold button's place (its glow is painted into the background).
$BtnW = 240
$BtnH = 58
$BtnRect = New-Object Drawing.Rectangle(([int]($X0 + 307 - $BtnW / 2)), 550, $BtnW, $BtnH)

function New-Background {
    $bmp = New-Object Drawing.Bitmap($W, $H)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.InterpolationMode = 'HighQualityBicubic'
    $g.TextRenderingHint = 'AntiAliasGridFit'
    $g.Clear([Drawing.Color]::FromArgb(11, 9, 7))
    $own = @('background.jpg', 'background.png') | ForEach-Object { Join-Path $Here $_ } | Where-Object { Test-Path $_ } | Select-Object -First 1
    # The project's backgrounds (backgroundsgN.jpg): the installer always
    # the first, the launcher one at random each time.
    $set = $false
    if (-not $own) {
        $bgs = @(Get-ChildItem -Path (Join-Path $Here 'backgrounds') -Filter 'bg*.jpg' -ErrorAction SilentlyContinue | Sort-Object Name)
        if ($bgs.Count -gt 0) {
            $own = if ($GameMode) { ($bgs | Get-Random).FullName } else { $bgs[0].FullName }
            $set = $true
        }
    }
    if ($own) {
        $img = [Drawing.Image]::FromFile($own)
        $s = [Math]::Max($W / $img.Width, $H / $img.Height)
        $iw = [int]($img.Width * $s); $ih = [int]($img.Height * $s)
        $g.DrawImage($img, [int](($W - $iw) / 2), [int](($H - $ih) / 2), $iw, $ih)
        $img.Dispose()
        # The project's own are dark on the left already.
        $a = if ($set) { 90 } else { 235 }
        $shade = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.Point(0, 0)), (New-Object Drawing.Point(720, 0)), [Drawing.Color]::FromArgb($a, 11, 9, 7), [Drawing.Color]::FromArgb(0, 11, 9, 7))
        $g.FillRectangle($shade, 0, 0, 718, $H)
    } else {
        # An ember glow on the right, where the emblem sits.
        $path = New-Object Drawing.Drawing2D.GraphicsPath
        $path.AddEllipse(560, -120, 760, 880)
        $glow = New-Object Drawing.Drawing2D.PathGradientBrush($path)
        $glow.CenterPoint = New-Object Drawing.PointF(950, 320)
        $glow.CenterColor = [Drawing.Color]::FromArgb(60, 40, 12, 8)
        $glow.SurroundColors = @([Drawing.Color]::FromArgb(0, 40, 12, 8))
        $g.FillPath($glow, $path)
    }
    $emblem = Join-Path $Here 'emblem.png'
    if ($own) {
        # The picture has its own emblem.
    } elseif (Test-Path $emblem) {
        $img = [Drawing.Image]::FromFile($emblem)
        $s = [Math]::Min(400 / $img.Width, 400 / $img.Height)
        $iw = [int]($img.Width * $s); $ih = [int]($img.Height * $s)
        $g.DrawImage($img, [int](950 - $iw / 2), [int](320 - $ih / 2), $iw, $ih)
        $img.Dispose()
    } elseif (-not $own) {
        # Painted emblem: a fire core, embers rising, a gold ring and "IV".
        $core = New-Object Drawing.Drawing2D.GraphicsPath
        $core.AddEllipse(820, 190, 260, 260)
        $cb = New-Object Drawing.Drawing2D.PathGradientBrush($core)
        $cb.CenterColor = [Drawing.Color]::FromArgb(200, 255, 170, 60)
        $cb.SurroundColors = @([Drawing.Color]::FromArgb(0, 200, 70, 20))
        $g.FillPath($cb, $core)
        $rnd = New-Object Random(4)
        for ($i = 0; $i -lt 90; $i++) {
            $x = 800 + $rnd.Next(300); $y = 60 + $rnd.Next(420); $r = 1 + $rnd.Next(3)
            $d = [Math]::Abs($x - 950) / 150.0
            $a = [int]([Math]::Max(0, 220 - 160 * $d) * ($rnd.NextDouble() * 0.8 + 0.2))
            $ember = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb($a, 255, 200 - $rnd.Next(90), 80))
            $g.FillEllipse($ember, $x, $y, $r, $r)
        }
        $g.DrawEllipse((New-Object Drawing.Pen([Drawing.Color]::FromArgb(180, 214, 172, 88), 3)), 830, 200, 240, 240)
        $g.DrawEllipse((New-Object Drawing.Pen([Drawing.Color]::FromArgb(90, 214, 172, 88), 1)), 818, 188, 264, 264)
        $fmt = New-Object Drawing.StringFormat
        $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
        $iv = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.Point(0, 250)), (New-Object Drawing.Point(0, 390)), [Drawing.Color]::FromArgb(255, 246, 222), $C_Gold)
        $g.DrawString('IV', (New-Font $FamSerif 120 'Bold'), $iv, (New-Object Drawing.RectangleF(830, 206, 240, 240)), $fmt)
    }
    # The gold button's glow.
    for ($i = 14; $i -ge 1; $i--) {
        $r = New-Object Drawing.Rectangle(($BtnRect.X - $i * 2), ($BtnRect.Y - $i * 2), ($BtnRect.Width + $i * 4), ($BtnRect.Height + $i * 4))
        $b = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb([int](4 + (14 - $i) * 1.6), 255, 196, 80))
        $g.FillRectangle($b, $r)
    }
    $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(70, 214, 172, 88), 1)
    $g.DrawRectangle($pen, 0, 0, $W - 1, $H - 1)
    $g.Dispose()
    return $bmp
}

$form = New-Object Windows.Forms.Form
$form.Text = 'Breath of Fire IV'
$form.FormBorderStyle = 'None'
$form.ClientSize = New-Object Drawing.Size($W, $H)
$form.StartPosition = 'CenterScreen'
$form.BackColor = [Drawing.Color]::FromArgb(13, 11, 9)
$form.BackgroundImage = New-Background
$form.ForeColor = $C_Text
$form.Font = $F_Body
$iconFile = Join-Path $Assets 'icon\bof4.ico'
if (Test-Path $iconFile) { $form.Icon = New-Object Drawing.Icon($iconFile) }
# Double buffered, so the picture does not flicker as controls repaint.
$form.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance,NonPublic').SetValue($form, $true, $null)

# Dragging the window by any bare part of it.
$drag = {
    param($s, $e)
    if ($e.Button -eq 'Left') {
        [Bof4.Native]::ReleaseCapture() | Out-Null
        [Bof4.Native]::SendMessage($form.Handle, 0xA1, 2, 0) | Out-Null
    }
}
$form.Add_MouseDown($drag)

function New-Control($type, $x, $y, $w, $h, $parent = $form) {
    $c = New-Object "Windows.Forms.$type"
    $c.Location = New-Object Drawing.Point($x, $y)
    if ($w -gt 0) { $c.Size = New-Object Drawing.Size($w, $h) }
    $parent.Controls.Add($c)
    return $c
}

function New-Label($text, $x, $y, $font = $F_Body, $color = $C_Text, $parent = $form) {
    $l = New-Control 'Label' $x $y 0 0 $parent
    $l.Text = $text
    $l.AutoSize = $true
    $l.Font = $font
    $l.ForeColor = $color
    $l.BackColor = [Drawing.Color]::Transparent
    $l.Add_MouseDown($drag)
    return $l
}

function New-Flat($text, $x, $y, $w, $h, $back, $fore, $parent = $form) {
    $b = New-Control 'Button' $x $y $w $h $parent
    $b.Text = $text
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.BackColor = $back
    $b.ForeColor = $fore
    $b.Cursor = [Windows.Forms.Cursors]::Hand
    # No focus rectangle on the flat buttons.
    $b.TabStop = $false
    return $b
}

# A dark button with a thin gold edge.
function New-Outline($text, $x, $y, $w, $h = 36) {
    $b = New-Flat $text $x $y $w $h $C_Btn $C_Text
    $b.Font = $F_Field
    $b.FlatAppearance.BorderSize = 1
    $b.FlatAppearance.BorderColor = $C_Gold
    $b.FlatAppearance.MouseOverBackColor = $C_BtnHot
    $b.FlatAppearance.MouseDownBackColor = $C_Fill
    return $b
}

# A text field: olive fill inside a gold edge.
function New-Field($x, $y, $w) {
    $frame = New-Control 'Panel' $x $y $w 36
    $frame.BackColor = $C_Fill
    $frame.Add_Paint({
        param($s, $e)
        $pen = New-Object Drawing.Pen($C_Gold, 2)
        $e.Graphics.DrawRectangle($pen, 1, 1, $s.Width - 2, $s.Height - 2)
    })
    $box = New-Control 'TextBox' 12 9 ($w - 24) 20 $frame
    $box.BorderStyle = 'None'
    $box.BackColor = $C_Fill
    $box.ForeColor = $C_Text
    $box.Font = $F_Field
    $frame.Add_Click({ $this.Controls[0].Focus() })
    return $box
}

# A gold-edged square that toggles; its state is in .Tag.on.
function New-Check($text, $x, $y, $on) {
    $l = New-Control 'Label' $x $y 0 0
    $l.AutoSize = $true
    $l.Text = $text
    $l.Font = $F_Label
    $l.ForeColor = $C_Text
    $l.BackColor = [Drawing.Color]::Transparent
    $l.Padding = New-Object Windows.Forms.Padding(32, 3, 0, 3)
    $l.Cursor = [Windows.Forms.Cursors]::Hand
    $l.Tag = @{ on = $on }
    $l.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $g.SmoothingMode = 'AntiAlias'
        $top = [int](($s.Height - 22) / 2)
        $box = New-Object Drawing.Rectangle(1, $top, 21, 21)
        $g.FillRectangle((New-Object Drawing.SolidBrush($C_Fill)), $box)
        $g.DrawRectangle((New-Object Drawing.Pen($C_Gold, 2)), $box)
        if ($s.Tag.on) {
            $pen = New-Object Drawing.Pen($C_GoldHi, 3)
            $pen.StartCap = 'Round'; $pen.EndCap = 'Round'; $pen.LineJoin = 'Round'
            $g.DrawLines($pen, [Drawing.Point[]]@((New-Object Drawing.Point(6, ($top + 11))), (New-Object Drawing.Point(10, ($top + 15))), (New-Object Drawing.Point(17, ($top + 6)))))
        }
    })
    $l.Add_Click({ $this.Tag.on = -not $this.Tag.on; $this.Invalidate() })
    return $l
}

# The big button: a gold plate with the word in spaced serif capitals.
function New-GoldButton($text) {
    $b = New-Flat $text $BtnRect.X $BtnRect.Y $BtnRect.Width $BtnRect.Height $C_Gold ([Drawing.Color]::FromArgb(40, 28, 10))
    $b.Font = $F_Button
    $b.FlatAppearance.MouseOverBackColor = $C_Gold
    $b.FlatAppearance.MouseDownBackColor = $C_Gold
    $b.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $g.SmoothingMode = 'AntiAlias'
        $g.TextRenderingHint = 'AntiAliasGridFit'
        $r = New-Object Drawing.Rectangle(0, 0, $s.Width, $s.Height)
        $hot = $s.ClientRectangle.Contains($s.PointToClient([Windows.Forms.Cursor]::Position)) -and $s.Enabled
        $top = if ($hot) { [Drawing.Color]::FromArgb(255, 236, 160) } else { [Drawing.Color]::FromArgb(246, 218, 128) }
        $bot = if ($hot) { [Drawing.Color]::FromArgb(222, 166, 58) } else { [Drawing.Color]::FromArgb(196, 142, 44) }
        if (-not $s.Enabled) { $top = [Drawing.Color]::FromArgb(110, 100, 84); $bot = [Drawing.Color]::FromArgb(70, 62, 50) }
        $g.FillRectangle((New-Object Drawing.Drawing2D.LinearGradientBrush($r, $top, $bot, 90)), $r)
        $g.DrawRectangle((New-Object Drawing.Pen([Drawing.Color]::FromArgb(255, 244, 200), 1)), 0, 0, $s.Width - 1, $s.Height - 1)
        $g.DrawRectangle((New-Object Drawing.Pen([Drawing.Color]::FromArgb(120, 120, 80, 20), 1)), 3, 3, $s.Width - 7, $s.Height - 7)
        $word = ($s.Text.ToUpper().ToCharArray() -join [char]0x200A)
        $fmt = New-Object Drawing.StringFormat
        $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
        $g.DrawString($word, $s.Font, (New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(44, 30, 10))), [Drawing.RectangleF]$r, $fmt)
    })
    $b.Add_MouseEnter({ $this.Invalidate() })
    $b.Add_MouseLeave({ $this.Invalidate() })
    return $b
}

# Window chrome: the name top left, minimize and close.
$chrome = if ($GameMode) { T 'BREATH OF FIRE IV  ·  RECOMPILADO PARA PC' 'BREATH OF FIRE IV  ·  RECOMPILED FOR PC' } else { T 'BREATH OF FIRE IV  ·  INSTALAÇÃO' 'BREATH OF FIRE IV  ·  SETUP' }
New-Label $chrome 22 14 $F_Chrome $C_Dim | Out-Null
$min = New-Flat '–' ($W - 92) 6 40 30 ([Drawing.Color]::Transparent) $C_Dim
$min.Font = New-Object Drawing.Font('Segoe UI', 12)
$min.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(40, 255, 255, 255)
$min.Add_Click({ $form.WindowState = 'Minimized' })
$close = New-Flat '×' ($W - 50) 6 40 30 ([Drawing.Color]::Transparent) $C_Dim
$close.Font = New-Object Drawing.Font('Segoe UI', 14)
$close.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(200, 200, 50, 40)
$close.Add_Click({ $form.Close() })

# The page head: a small gold tag with a line, the greeting, one line under it.
function New-Head($tag, $hero, $sub) {
    $line = New-Control 'Panel' $X0 66 26 1
    $line.BackColor = $C_Gold
    New-Label $tag ($X0 + 36) 58 $F_Tag $C_Gold | Out-Null
    New-Label $hero ($X0 - 3) 84 $F_Hero $C_Text | Out-Null
    New-Label $sub $X0 140 $F_Sub $C_Text | Out-Null
}

# --- bof4.ini -------------------------------------------------------------
$IniPath = Join-Path $Port 'bof4.ini'

function Get-Ini($section, $key, $default) {
    if (-not (Test-Path $IniPath)) { return $default }
    $cur = ''
    foreach ($l in Get-Content -LiteralPath $IniPath) {
        if ($l -match '^\s*\[(.+)\]') { $cur = $Matches[1].Trim(); continue }
        if ($cur -eq $section -and $l -match "^\s*$key\s*=\s*([^;]*?)\s*(;.*)?$") { return $Matches[1] }
    }
    return $default
}

# Set keys of one section, keeping the rest of the file.
function Set-Ini($path, $section, $pairs) {
    $lines = @()
    if (Test-Path $path) { $lines = @(Get-Content -LiteralPath $path) }
    $out = New-Object Collections.Generic.List[string]
    $cur = ''
    $done = $false
    foreach ($l in $lines) {
        if ($l -match '^\s*\[(.+)\]') {
            if ($cur -eq $section -and -not $done) {
                foreach ($k in $pairs.Keys) { $out.Add("$k = $($pairs[$k])") }
                $done = $true
            }
            $cur = $Matches[1].Trim()
        }
        if ($cur -eq $section -and $l -match '^\s*([A-Za-z_]+)\s*=' -and $pairs.Contains($Matches[1])) { continue }
        $out.Add($l)
    }
    if (-not $done) {
        if ($cur -ne $section) { $out.Add("[$section]") }
        foreach ($k in $pairs.Keys) { $out.Add("$k = $($pairs[$k])") }
    }
    Set-Content -LiteralPath $path -Value $out -Encoding ASCII
}

# --- The game's launcher --------------------------------------------------
function Show-Launcher {
    New-Head (T 'JOGAR' 'PLAY') (T 'Bem-vindo de volta, herói.' 'Welcome back, hero.') (T 'Ajustes rápidos. Todas as outras opções ficam no Painel do jogo: aperte F1.' 'Quick settings. Every other option is in the game''s panel: press F1.')
    $rows = @(
        @{ label = (T 'Tela cheia' 'Fullscreen'); section = 'window'; key = 'fullscreen'; items = @(@('true', (T 'Sim' 'Yes')), @('false', (T 'Não' 'No'))); def = 'false' },
        @{ label = (T 'Proporção' 'Aspect ratio'); section = 'window'; key = 'aspect'; items = @(@('monitor', (T 'A do monitor' 'Monitor''s')), @('4:3', '4:3'), @('16:10', '16:10'), @('16:9', '16:9'), @('21:9', '21:9'), @('32:9', '32:9')); def = '4:3' },
        @{ label = (T 'Widescreen no 3D' 'Widescreen 3D'); section = 'window'; key = 'widescreen'; items = @(@('true', (T 'Ligado' 'On')), @('false', (T 'Desligado' 'Off'))); def = 'false' },
        @{ label = (T 'Escala de resolução' 'Resolution scale'); section = 'window'; key = 'detail'; items = @(@('1', '1x'), @('2', '2x'), @('4', '4x')); def = '4' },
        @{ label = (T 'Idioma do jogo' 'Game language'); section = 'text'; key = 'game_language'; items = @(@('en', 'English'), @('pt', 'Português')); def = 'en' },
        @{ label = (T 'Idioma do Painel' 'Panel language'); section = 'ui'; key = 'language'; items = @(@('en', 'English'), @('pt', 'Português')); def = 'en' }
    )
    $y = 186
    foreach ($r in $rows) {
        New-Label $r.label $X0 ($y + 7) $F_Label $C_Text | Out-Null
        # A selector: the value between two arrows that step through the
        # choices, each step written to bof4.ini at once.
        $now = Get-Ini $r.section $r.key $r.def
        $pick = 0
        for ($i = 0; $i -lt $r.items.Count; $i++) { if ($r.items[$i][0] -eq $now) { $pick = $i } }
        $value = New-Control 'Label' ($X0 + 380) $y 180 34
        $value.TextAlign = 'MiddleCenter'
        $value.Font = $F_Field
        $value.ForeColor = $C_GoldHi
        $value.BackColor = $C_Fill
        $value.Text = $r.items[$pick][1]
        $value.Add_Paint({
            param($s, $e)
            $e.Graphics.DrawRectangle((New-Object Drawing.Pen($C_Gold, 2)), 1, 1, $s.Width - 2, $s.Height - 2)
        })
        $state = @{ row = $r; at = $pick; label = $value }
        foreach ($dir in @(-1, 1)) {
            $ax = if ($dir -lt 0) { $X0 + 340 } else { $X0 + 566 }
            $arrow = New-Outline ($(if ($dir -lt 0) { '‹' } else { '›' })) $ax $y 34 34
            $arrow.Font = New-Object Drawing.Font('Segoe UI', 13, [Drawing.FontStyle]::Bold)
            $arrow.Tag = @{ state = $state; dir = $dir }
            $arrow.Add_Click({
                $st = $this.Tag.state
                $n = $st.row.items.Count
                $st.at = ($st.at + $this.Tag.dir + $n) % $n
                $st.label.Text = $st.row.items[$st.at][1]
                $pairs = [ordered]@{}
                $pairs[$st.row.key] = $st.row.items[$st.at][0]
                Set-Ini $IniPath $st.row.section $pairs
            })
        }
        $y += 48
    }
    $import = New-Outline (T 'Importar saves (GOG ou emulador)' 'Import saves (GOG or emulator)') $X0 ($y + 10) 300
    $import.Add_Click({ Import-Saves })
    $play = New-GoldButton (T 'Jogar' 'Play')
    $play.Add_Click({
        Start-Process -FilePath (Join-Path $Port 'bof4.exe') -WorkingDirectory $Port
        $form.Close()
    })
}

# Saves from the Windows (GOG) release or a PS1 emulator into the game's
# memory card 1, the card as it was kept as bof4_slot1.mcd.bak-<time>: a
# Windows save (BOF4-NN.DAT) is the PS1 game's raw save and goes in as save
# NN + 1 (bof4tools save-to-mcd); an emulator's card image (128 KB .mcd,
# .mcr, .mc, .srm) is the card itself.
function Import-Saves {
    $d = New-Object Windows.Forms.OpenFileDialog
    $d.Multiselect = $true
    $d.Title = (T 'Saves do Breath of Fire IV' 'Breath of Fire IV saves')
    $d.Filter = (T 'Saves (GOG .dat, cartões .mcd .mcr .mc .srm)|*.dat;*.mcd;*.mcr;*.mc;*.srm' 'Saves (GOG .dat, cards .mcd .mcr .mc .srm)|*.dat;*.mcd;*.mcr;*.mc;*.srm')
    $gogDir = Get-Ini 'audio' 'pc_dir' ''
    if ($gogDir -and (Test-Path (Join-Path $gogDir 'SAV'))) { $d.InitialDirectory = (Join-Path $gogDir 'SAV').Replace('/', '\') }
    if ($d.ShowDialog() -ne 'OK') { return }
    $card = Join-Path $Port 'bof4_slot1.mcd'
    if (Test-Path $card) {
        Copy-Item -LiteralPath $card -Destination ($card + '.bak-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) -Force
    }
    $tools = Join-Path $Port 'bof4tools.exe'
    $done = 0
    $failed = @()
    $next = 1
    foreach ($f in $d.FileNames) {
        $ext = [IO.Path]::GetExtension($f).ToLower()
        if ($ext -ne '.dat') {
            if ((Get-Item -LiteralPath $f).Length -ne 131072) { $failed += (Split-Path -Leaf $f); continue }
            Copy-Item -LiteralPath $f -Destination $card -Force
            $done += 1
            continue
        }
        $n = $next
        $m = [regex]::Match((Split-Path -Leaf $f), '(\d+)')
        if ($m.Success) { $n = [int]$m.Groups[1].Value + 1 }
        $next = $n + 1
        if (-not (Test-Path $tools)) { $failed += (Split-Path -Leaf $f); continue }
        $p = Start-Process -FilePath $tools -ArgumentList @('save-to-mcd', "`"$f`"", "`"$card`"", $n) -WorkingDirectory $Port -NoNewWindow -Wait -PassThru
        if ($p.ExitCode -eq 0) { $done += 1 } else { $failed += (Split-Path -Leaf $f) }
    }
    $msg = (T "$done save(s) importado(s) para o cartão de memória 1." "$done save(s) imported to memory card 1.")
    if ($failed.Count -gt 0) { $msg += "`n" + (T 'Não importados: ' 'Not imported: ') + ($failed -join ', ') }
    [Windows.Forms.MessageBox]::Show($msg, 'Breath of Fire IV') | Out-Null
}

# --- The installer --------------------------------------------------------
$script:log = $null
function Say($text) {
    if ($Disc) { Write-Host $text }
    if ($script:log) {
        $script:log.AppendText($text + "`r`n")
        [Windows.Forms.Application]::DoEvents()
    }
}

function Set-Bar($n) {
    $script:bar.Value = [Math]::Min($n, $script:bar.Maximum)
    if ($script:barFill) { $script:barFill.Width = [int](($W - 2) * $script:bar.Value / $script:bar.Maximum) }
}

function Step($n, $text) {
    Set-Bar $n
    $script:status.Text = ((T 'Etapa ' 'Step ') + "$n / 6  ·  $text")
    Say ''
    Say "== $text"
}

# Run a command, showing its output while it works.
function Run($file, $arguments) {
    $p = New-Object Diagnostics.Process
    $p.StartInfo.FileName = $file
    $p.StartInfo.Arguments = $arguments
    $p.StartInfo.WorkingDirectory = $Root
    $p.StartInfo.UseShellExecute = $false
    $p.StartInfo.RedirectStandardOutput = $true
    $p.StartInfo.RedirectStandardError = $true
    $p.StartInfo.CreateNoWindow = $true
    $p.Start() | Out-Null
    $out = $p.StandardOutput
    $err = $p.StandardError
    $to = $out.ReadLineAsync()
    $te = $err.ReadLineAsync()
    while ($null -ne $to -or $null -ne $te) {
        if ($null -ne $to -and $to.IsCompleted) {
            if ($null -eq $to.Result) { $to = $null } else { Say $to.Result; $to = $out.ReadLineAsync() }
        }
        if ($null -ne $te -and $te.IsCompleted) {
            if ($null -eq $te.Result) { $te = $null } else { Say $te.Result; $te = $err.ReadLineAsync() }
        }
        [Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 30
    }
    $p.WaitForExit()
    return $p.ExitCode
}

function Copy-Disc($src) {
    Step 1 (T 'Copiando a imagem do disco' 'Copying the disc image')
    if (-not $src -or -not (Test-Path -LiteralPath $src)) { throw (T 'Escolha o arquivo .cue do disco.' 'Choose the disc''s .cue file.') }
    $dir = Split-Path -Parent $src
    # The tracks the .cue names, in order.
    $bins = @(Select-String -LiteralPath $src -Pattern 'FILE\s+"([^"]+)"' | ForEach-Object { $_.Matches[0].Groups[1].Value })
    if ($bins.Count -lt 2) { throw (T 'O .cue precisa citar as duas faixas .bin.' 'The .cue must name both .bin tracks.') }
    $pairs = @(
        @($src, $Tracks[0]),
        @((Join-Path $dir $bins[0]), $Tracks[1]),
        @((Join-Path $dir $bins[1]), $Tracks[2])
    )
    foreach ($p in $pairs) {
        $from = $p[0]
        $to = Join-Path $Root $p[1]
        if (-not (Test-Path -LiteralPath $from)) { throw ((T 'Faixa não encontrada: ' 'Track not found: ') + $from) }
        if ((Test-Path -LiteralPath $to) -and (Get-Item -LiteralPath $to).Length -eq (Get-Item -LiteralPath $from).Length) {
            Say "ok: $($p[1])"
            continue
        }
        Say "copy: $(Split-Path -Leaf $from)"
        Copy-Item -LiteralPath $from -Destination $to -Force
    }
    # The copied .cue names the tracks as setup expects them.
    $cueOut = Join-Path $Root $Tracks[0]
    $text = Get-Content -LiteralPath $cueOut -Raw
    $text = $text.Replace($bins[0], $Tracks[1]).Replace($bins[1], $Tracks[2])
    Set-Content -LiteralPath $cueOut -Value $text -Encoding ASCII
}

function Find-VcVars {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere)) { return $null }
    $path = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $path) { return $null }
    $bat = Join-Path $path 'VC\Auxiliary\Build\vcvars64.bat'
    if (Test-Path $bat) { return $bat }
    return $null
}

function Get-Msvc {
    Step 2 (T 'Procurando o compilador C++' 'Looking for the C++ compiler')
    $bat = Find-VcVars
    if ($bat) { Say "ok: $bat"; return $bat }
    $msg = (T "O compilador da Microsoft (Visual Studio Build Tools, com C++) não foi encontrado.`n`nInstalar agora? São alguns GB e leva alguns minutos; o Windows pode pedir permissão." "Microsoft's compiler (Visual Studio Build Tools, with C++) was not found.`n`nInstall it now? It takes a few GB and a few minutes; Windows may ask for permission.")
    $ok = [Windows.Forms.MessageBox]::Show($msg, 'Breath of Fire IV', 'YesNo', 'Question')
    if ($ok -ne 'Yes') { throw (T 'O Visual Studio Build Tools (C++) é necessário para compilar.' 'Visual Studio Build Tools (C++) is needed to build the game.') }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw (T 'O winget não está disponível. Instale o "Visual Studio Build Tools" com "Desenvolvimento para desktop com C++" e rode o instalador de novo.' 'winget is not available. Install "Visual Studio Build Tools" with "Desktop development with C++", then run the installer again.')
    }
    $wargs = 'install --id Microsoft.VisualStudio.2022.BuildTools -e --accept-source-agreements --accept-package-agreements --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"'
    $code = Run 'winget' $wargs
    $bat = Find-VcVars
    if (-not $bat) { throw ((T 'A instalação do Build Tools não terminou, código ' 'The Build Tools install did not finish, code ') + $code) }
    return $bat
}

function Get-Odin {
    Step 3 ((T 'Preparando o compilador Odin ' 'Getting the Odin compiler ') + $OdinTag)
    $exe = Join-Path $OdinDir 'dist\odin.exe'
    if (Test-Path $exe) { Say "ok: $exe"; return (Split-Path -Parent $exe) }
    New-Item -ItemType Directory -Force $OdinDir | Out-Null
    $zip = Join-Path $OdinDir 'odin.zip'
    Say "download: $OdinUrl"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $wc = New-Object Net.WebClient
    $task = $wc.DownloadFileTaskAsync($OdinUrl, $zip)
    while (-not $task.IsCompleted) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 }
    if ($task.IsFaulted) { throw ((T 'Falha ao baixar o Odin: ' 'Could not download Odin: ') + $task.Exception.InnerException.Message) }
    Say 'unzip'
    Expand-Archive -LiteralPath $zip -DestinationPath $OdinDir -Force
    Remove-Item $zip
    if (-not (Test-Path $exe)) { throw 'dist\odin.exe missing from the Odin package.' }
    return (Split-Path -Parent $exe)
}

# The censored scenes (optional): the player's own copy of the
# "Breath of Fire IV Uncensored" patcher, applied to the disc image between
# extracting it and recompiling (bof4tools uncensor); with the Japanese
# disc, the third scene too.
function Test-Uncensor($patcher, $jp) {
    if (-not $patcher) { return }
    if (-not (Test-Path -LiteralPath (Join-Path $patcher 'resources\xdelta3.exe'))) {
        throw ((T 'Pasta do patcher inválida (falta resources\xdelta3.exe): ' 'Not the patcher''s folder (resources\xdelta3.exe missing): ') + $patcher)
    }
    if ($jp -and -not (Test-Path -LiteralPath $jp)) { throw ((T 'ISO japonesa não encontrada: ' 'Japanese disc not found: ') + $jp) }
}

function Build($vcvars, $odin, $patcher, $jp) {
    Step 4 (T 'Recompilando o jogo (alguns minutos)' 'Recompiling the game (a few minutes)')
    $bat = Join-Path $env:TEMP 'bof4_install.bat'
    $lines = @(
        '@echo off',
        "call `"$vcvars`" >nul",
        "set PATH=$odin;%PATH%",
        "cd /d `"$Root`""
    )
    # The image was just copied from the player's disc (Copy-Disc): files
    # left in disc/ from an earlier uncensored install go, and are taken
    # again from it.
    $lines += @(
        'if exist "Breath of Fire IV (Track 1).bin.orig" del "Breath of Fire IV (Track 1).bin.orig"',
        'if exist disc\.uncensored (rmdir /s /q disc & rmdir /s /q overlays)'
    )
    if ($patcher) {
        # Extract, patch (bof4tools uncensor), then setup recompiles.
        $un = "tools\bof4tools.exe uncensor `"$patcher`""
        if ($jp) { $un += " --jp `"$jp`"" }
        $lines += @(
            'call tools\build.bat || exit /b 1',
            'if not exist disc\SLUS_013.24 (tools\bof4tools.exe disc-extract "Breath of Fire IV (Track 1).bin" disc || exit /b 1)',
            "$un || exit /b 1"
        )
    }
    $lines += "call `"$Root\setup.bat`""
    Set-Content -LiteralPath $bat -Value $lines -Encoding ASCII
    $code = Run 'cmd.exe' "/c `"$bat`""
    Remove-Item $bat -ErrorAction SilentlyContinue
    if ($code -ne 0 -or -not (Test-Path (Join-Path $Port 'bof4.exe'))) {
        throw ((T 'A compilação falhou (código ' 'The build failed (code ') + $code + (T '). Veja os detalhes.' '). See the details.'))
    }
}

# The game's launcher exe: a stub that opens this script hidden, with the
# game's icon, compiled by the .NET Framework compiler every Windows has.
function New-LauncherExe($game) {
    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (-not (Test-Path $csc)) { return $null }
    $cs = Join-Path $env:TEMP 'bof4_launcher.cs'
    $code = @'
using System.Diagnostics;
using System.IO;
static class Launcher {
    static void Main() {
        string dir = Path.GetDirectoryName(System.Reflection.Assembly.GetExecutingAssembly().Location);
        Process.Start(new ProcessStartInfo {
            FileName = "powershell.exe",
            Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + Path.Combine(dir, "launcher.ps1") + "\"",
            WorkingDirectory = dir, UseShellExecute = false, CreateNoWindow = true });
    }
}
'@
    Set-Content -LiteralPath $cs -Value $code -Encoding ASCII
    $exe = Join-Path $game 'Breath of Fire IV.exe'
    $ico = Join-Path $game 'assets\icon\bof4.ico'
    & $csc /nologo /target:winexe "/win32icon:$ico" "/out:$exe" $cs | Out-Null
    Remove-Item $cs -ErrorAction SilentlyContinue
    if (Test-Path $exe) { return $exe }
    return $null
}

# The finished game and this launcher into the install folder; settings and
# saves already there stay.
function Copy-Game($to) {
    Step 5 (T 'Copiando o jogo para a pasta de instalação' 'Copying the game to the install folder')
    if (-not $to) { throw (T 'Escolha onde instalar.' 'Choose where to install.') }
    New-Item -ItemType Directory -Force $to | Out-Null
    $to = (Resolve-Path $to).Path
    foreach ($item in $Runtime) {
        Say "copy: $item"
        Copy-Item -LiteralPath (Join-Path $Port $item) -Destination $to -Recurse -Force
    }
    # The save converter (the launcher's Import saves).
    $tools = Join-Path $Root 'tools\bof4tools.exe'
    if (Test-Path $tools) { Copy-Item -LiteralPath $tools -Destination $to -Force }
    Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $to 'launcher.ps1') -Force
    $bgDir = Join-Path $Here 'backgrounds'
    if (Test-Path $bgDir) { Copy-Item -LiteralPath $bgDir -Destination $to -Recurse -Force }
    foreach ($bg in @('background.jpg', 'background.png', 'emblem.png')) {
        $p = Join-Path $Here $bg
        if (Test-Path $p) { Copy-Item -LiteralPath $p -Destination $to -Force }
    }
    return $to
}

function Set-Gog($game, $dir) {
    if (-not $dir) { return }
    if (-not (Test-Path -LiteralPath $dir)) { throw ((T 'Pasta da GOG não encontrada: ' 'GOG folder not found: ') + $dir) }
    $pairs = [ordered]@{ pc_music = 'true'; pc_dir = $dir.Replace('\', '/') }
    Set-Ini (Join-Path $game 'bof4.ini') 'audio' $pairs
    Say "bof4.ini: pc_dir = $($pairs.pc_dir)"
}

function New-Shortcuts($game, $make) {
    Step 6 (T 'Criando atalhos' 'Creating shortcuts')
    $exe = New-LauncherExe $game
    if (-not $exe) { $exe = Join-Path $game 'bof4.exe' }
    Say "launcher: $exe"
    # $make: $true/$false for both, or @{ desktop; start }.
    if ($make -is [hashtable]) { $desk = $make.desktop; $start = $make.start } else { $desk = $make; $start = $make }
    $dirs = @()
    if ($desk) { $dirs += [Environment]::GetFolderPath('Desktop') }
    if ($start) { $dirs += [Environment]::GetFolderPath('Programs') }
    $shell = New-Object -ComObject WScript.Shell
    foreach ($dir in $dirs) {
        $lnk = $shell.CreateShortcut((Join-Path $dir 'Breath of Fire IV.lnk'))
        $lnk.TargetPath = $exe
        $lnk.WorkingDirectory = $game
        $lnk.IconLocation = "$(Join-Path $game 'bof4.exe'),0"
        $lnk.Description = 'Breath of Fire IV'
        $lnk.Save()
        Say "shortcut: $dir"
    }
}

function Install-All($cueFile, $gogDir, $dest, $shortcuts, $patcher = '', $jp = '') {
    Test-Uncensor $patcher $jp
    Copy-Disc $cueFile
    $vc = Get-Msvc
    $odin = Get-Odin
    Build $vc $odin $patcher $jp
    $game = Copy-Game $dest
    Set-Gog $game $gogDir
    New-Shortcuts $game $shortcuts
    return $game
}

function Show-Installer {
    New-Head (T 'I - INSTALAÇÃO' 'I - INSTALL') (T 'Bem-vindo, herói.' 'Welcome, hero.') (T 'Este instalador recompila o Breath of Fire IV no seu PC. Use a sua própria cópia do jogo.' 'This installer rebuilds Breath of Fire IV on your PC. Use your own copy of the game.')
    $row = {
        param($y, $title, $browse)
        New-Label $title $X0 $y $F_Label $C_Text | Out-Null
        $box = New-Field $X0 ($y + 24) 500
        $b = New-Outline (T 'Procurar' 'Browse') ($X0 + 510) ($y + 24) 104
        $b.Add_Click($browse)
        return $box
    }
    $script:cue = & $row 172 (T 'Imagem do disco (.cue da versão americana, SLUS-01324):' 'Disc image (the US release''s .cue, SLUS-01324):') {
        $d = New-Object Windows.Forms.OpenFileDialog
        $d.Filter = (T 'Imagem de disco (*.cue)|*.cue' 'Disc image (*.cue)|*.cue')
        if ($d.ShowDialog() -eq 'OK') { $script:cue.Text = $d.FileName }
    }
    $script:gog = & $row 242 (T 'Pasta do GOG (opcional, trilha da versão de PC):' 'GOG folder (optional, the PC release''s soundtrack):') {
        $d = New-Object Windows.Forms.FolderBrowserDialog
        if ($d.ShowDialog() -eq 'OK') { $script:gog.Text = $d.SelectedPath }
    }
    $script:dest = & $row 312 (T 'Diretório de instalação:' 'Install folder:') {
        $d = New-Object Windows.Forms.FolderBrowserDialog
        if ($d.ShowDialog() -eq 'OK') { $script:dest.Text = Join-Path $d.SelectedPath 'Breath of Fire IV' }
    }
    # Free space on the chosen drive.
    $script:space = New-Label '' $X0 376 $F_Body $C_Dim
    $script:dest.Add_TextChanged({
        $t = (T 'O jogo ocupa cerca de 50 MB.' 'The game takes about 50 MB.')
        try {
            $q = [IO.Path]::GetPathRoot($script:dest.Text)
            if ($q) {
                $free = [Math]::Round((New-Object IO.DriveInfo($q)).AvailableFreeSpace / 1GB)
                $t += ' ' + (T "$q tem $free GB livres." "$q has $free GB free.")
            }
        } catch {}
        $script:space.Text = $t
    })
    $script:dest.Text = $DefaultInstall
    # The censored scenes: the player's patcher folder, and the Japanese
    # disc for the third scene.
    New-Label (T 'Cenas sem censura (opcional): pasta do patcher v1.12 e, para a 3ª cena, a ISO japonesa (Track 1).' 'Uncensored scenes (optional): the v1.12 patcher''s folder and, for the third scene, the Japanese disc (Track 1).') $X0 404 $F_Body $C_Text | Out-Null
    $script:patchBox = New-Field $X0 426 220
    $pb = New-Outline 'Patcher' ($X0 + 226) 426 84
    $pb.Add_Click({
        $d = New-Object Windows.Forms.FolderBrowserDialog
        if ($d.ShowDialog() -eq 'OK') { $script:patchBox.Text = $d.SelectedPath }
    })
    $script:jpBox = New-Field ($X0 + 320) 426 200
    $jb = New-Outline (T 'ISO JP' 'JP disc') ($X0 + 526) 426 88
    $jb.Add_Click({
        $d = New-Object Windows.Forms.OpenFileDialog
        $d.Filter = (T 'Faixa 1 do disco japonês (*.bin)|*.bin' 'Japanese disc Track 1 (*.bin)|*.bin')
        if ($d.ShowDialog() -eq 'OK') { $script:jpBox.Text = $d.FileName }
    })
    $script:desk = New-Check (T 'Criar ícone na área de trabalho' 'Create a desktop icon') ($X0 - 2) 476 $true
    $script:startm = New-Check (T 'Adicionar ao menu Iniciar' 'Add to the Start menu') ($X0 - 2) 508 $true
    $script:status = New-Label '' $X0 616 $F_Body $C_Text
    $script:bar = New-Object Windows.Forms.ProgressBar
    $script:bar.Maximum = 6
    $script:barFill = New-Control 'Panel' 1 ($H - 4) 1 3
    $script:barFill.Width = 0
    $script:barFill.BackColor = $C_Gold
    $details = New-Flat (T 'Detalhes' 'Details') ($X0 + 524) 610 90 24 ([Drawing.Color]::Transparent) $C_Dim
    $details.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(30, 255, 255, 255)
    $script:log = New-Control 'TextBox' 720 130 350 400
    $script:log.Multiline = $true
    $script:log.ScrollBars = 'Vertical'
    $script:log.ReadOnly = $true
    $script:log.BackColor = [Drawing.Color]::FromArgb(16, 13, 10)
    $script:log.ForeColor = $C_Dim
    $script:log.BorderStyle = 'None'
    $script:log.Font = New-Object Drawing.Font('Consolas', 8.5)
    $script:log.Visible = $false
    $details.Add_Click({ $script:log.Visible = -not $script:log.Visible })
    $go = New-GoldButton (T 'Instalar' 'Install')
    $go.Add_Click({
        $this.Enabled = $false
        try {
            $game = Install-All $script:cue.Text.Trim() $script:gog.Text.Trim() $script:dest.Text.Trim() @{ desktop = $script:desk.Tag.on; start = $script:startm.Tag.on } $script:patchBox.Text.Trim() $script:jpBox.Text.Trim()
            Set-Bar $script:bar.Maximum
            $script:status.Text = (T 'Pronto! O jogo está instalado.' 'Done! The game is installed.')
            $script:status.ForeColor = $C_Gold
            Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$(Join-Path $game 'launcher.ps1')`"" -WindowStyle Hidden
            $form.Close()
        } catch {
            $script:status.Text = ((T 'Erro: ' 'Error: ') + $_.Exception.Message)
            $script:status.ForeColor = $C_Fire
            Say "ERROR: $($_.Exception.Message)"
            $script:log.Visible = $true
            $this.Enabled = $true
        }
    })
}

# --- Start ----------------------------------------------------------------
if ($Disc) {
    # No window: progress to the console.
    $script:bar = New-Object Windows.Forms.ProgressBar
    $script:bar.Maximum = 6
    $script:status = New-Object Windows.Forms.Label
    $dest = if ($InstallDir) { $InstallDir } else { $DefaultInstall }
    try {
        $game = Install-All $Disc $GogDir $dest (-not $NoShortcuts) $Patcher $JpDisc
        Write-Host "ok: $game"
        exit 0
    } catch {
        Write-Host "ERROR: $($_.Exception.Message)"
        exit 1
    }
}

if ($GameMode) { Show-Launcher } else { Show-Installer }
[Windows.Forms.Application]::EnableVisualStyles()
if ($Preview) {
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
    $bmp = New-Object Drawing.Bitmap($form.Width, $form.Height)
    $form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
    $bmp.Save($Preview)
    $form.Close()
    exit 0
}
[void]$form.ShowDialog()
