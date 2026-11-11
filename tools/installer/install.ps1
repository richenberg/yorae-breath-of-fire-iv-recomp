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
# Behind the window: a background.jpg (or .png) next to this script, else
# the game's key art from its Steam store page (Get-StoreArt), else an
# original background painted here. The window follows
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
$W = 1100
$H = 640
$C_Text = [Drawing.Color]::FromArgb(240, 236, 226)
$C_Dim = [Drawing.Color]::FromArgb(176, 176, 186)
$C_Gold = [Drawing.Color]::FromArgb(222, 180, 92)
$C_Fire = [Drawing.Color]::FromArgb(232, 112, 40)
$C_Card = [Drawing.Color]::FromArgb(150, 14, 16, 24)
$C_Field = [Drawing.Color]::FromArgb(26, 28, 38)

# The project's fonts (port/assets/fonts), else Segoe UI.
$fonts = New-Object Drawing.Text.PrivateFontCollection
foreach ($f in @('CrimsonPro-MediumItalic.ttf', 'Mulish-SemiBold.ttf', 'Mulish-ExtraBold.ttf')) {
    $p = Join-Path $Assets "fonts\$f"
    if (Test-Path $p) { $fonts.AddFontFile($p) }
}
function Get-Family($name, $fallback) {
    foreach ($fam in $fonts.Families) { if ($fam.Name -eq $name) { return $fam } }
    return New-Object Drawing.FontFamily($fallback)
}
$FamTitle = Get-Family 'Crimson Pro Medium' 'Georgia'
$FamBody = Get-Family 'Mulish SemiBold' 'Segoe UI'
$FamBold = Get-Family 'Mulish ExtraBold' 'Segoe UI'
$F_Title = New-Object Drawing.Font($FamTitle, 40, [Drawing.FontStyle]::Italic, [Drawing.GraphicsUnit]::Pixel)
$F_Sub = New-Object Drawing.Font($FamBody, 15, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
$F_Head = New-Object Drawing.Font($FamBold, 14, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
$F_Body = New-Object Drawing.Font($FamBody, 13, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
$F_Button = New-Object Drawing.Font($FamTitle, 30, [Drawing.FontStyle]::Italic, [Drawing.GraphicsUnit]::Pixel)

# The game's key art, as its Steam store page shows it: fetched once (never
# shipped with the project), kept in %LOCALAPPDATA%\BoF4Recomp; $null
# without a connection.
$StorePage = 'https://store.steampowered.com/app/4249150/'
function Get-StoreArt {
    $dir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'BoF4Recomp'
    $file = Join-Path $dir 'store_art.jpg'
    if (Test-Path $file) { return $file }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wc = New-Object Net.WebClient
        $wc.Headers.Add('Cookie', 'birthtime=0; mature_content=1')
        $html = $wc.DownloadString($StorePage + '?l=english')
        $m = [regex]::Match($html, 'https://[^"\s]+/apps/4249150/[0-9a-f]+/capsule_616x353\.jpg')
        if (-not $m.Success) { return $null }
        New-Item -ItemType Directory -Force $dir | Out-Null
        $wc.DownloadFile($m.Value, $file)
        return $file
    } catch {
        return $null
    }
}

# The background: the player's own picture, or an original one painted here
# (night blue to ember, a glow behind the flame), darkened toward the left
# where the settings sit.
function New-Background {
    $bmp = New-Object Drawing.Bitmap($W, $H)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.InterpolationMode = 'HighQualityBicubic'
    $own = @('background.jpg', 'background.png') | ForEach-Object { Join-Path $Here $_ } | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $own) { $own = Get-StoreArt }
    if ($own) {
        $img = [Drawing.Image]::FromFile($own)
        $s = [Math]::Max($W / $img.Width, $H / $img.Height)
        $iw = [int]($img.Width * $s); $ih = [int]($img.Height * $s)
        $g.DrawImage($img, [int](($W - $iw) / 2), [int](($H - $ih) / 2), $iw, $ih)
        $img.Dispose()
    } else {
        $sky = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.Point(0, 0)), (New-Object Drawing.Point(0, $H)), [Drawing.Color]::FromArgb(14, 20, 44), [Drawing.Color]::FromArgb(58, 24, 18))
        $g.FillRectangle($sky, 0, 0, $W, $H)
        $path = New-Object Drawing.Drawing2D.GraphicsPath
        $path.AddEllipse(560, 40, 640, 640)
        $glow = New-Object Drawing.Drawing2D.PathGradientBrush($path)
        $glow.CenterColor = [Drawing.Color]::FromArgb(150, 236, 120, 40)
        $glow.SurroundColors = @([Drawing.Color]::FromArgb(0, 236, 120, 40))
        $g.FillPath($glow, $path)
        # Embers.
        $rnd = New-Object Random(4)
        for ($i = 0; $i -lt 70; $i++) {
            $x = 520 + $rnd.Next(560); $y = $rnd.Next($H); $r = 1 + $rnd.Next(3)
            $a = 60 + $rnd.Next(150)
            $ember = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb($a, 255, 190 - $rnd.Next(80), 90))
            $g.FillEllipse($ember, $x, $y, $r, $r)
        }
        $flame = Join-Path $Assets 'icon\bof4.png'
        if (Test-Path $flame) {
            $img = [Drawing.Image]::FromFile($flame)
            $g.DrawImage($img, (New-Object Drawing.Rectangle(690, 150, 380, 380)))
            $img.Dispose()
        }
    }
    $shade = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.Point(0, 0)), (New-Object Drawing.Point(800, 0)), [Drawing.Color]::FromArgb(230, 8, 9, 14), [Drawing.Color]::FromArgb(0, 8, 9, 14))
    $g.FillRectangle($shade, 0, 0, 798, $H)
    $bottom = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.Point(0, ($H - 162))), (New-Object Drawing.Point(0, ($H + 2))), [Drawing.Color]::FromArgb(0, 8, 9, 14), [Drawing.Color]::FromArgb(200, 8, 9, 14))
    $g.FillRectangle($bottom, 0, $H - 160, $W, 160)
    # A gold hairline round the edge.
    $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(140, 222, 180, 92), 2)
    $g.DrawRectangle($pen, 1, 1, $W - 3, $H - 3)
    $g.Dispose()
    return $bmp
}

$form = New-Object Windows.Forms.Form
$form.Text = 'Breath of Fire IV'
$form.FormBorderStyle = 'None'
$form.ClientSize = New-Object Drawing.Size($W, $H)
$form.StartPosition = 'CenterScreen'
$form.BackColor = [Drawing.Color]::Black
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
    $b.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(0, 0, 0, 0)
    return $b
}

# The big button: a gold-edged ember plate with the word in the title font.
function New-BigButton($text, $x, $y) {
    $b = New-Flat $text $x $y 300 70 ([Drawing.Color]::Transparent) $C_Text
    $b.Font = $F_Button
    $b.FlatAppearance.MouseOverBackColor = [Drawing.Color]::Transparent
    $b.FlatAppearance.MouseDownBackColor = [Drawing.Color]::Transparent
    $b.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $g.SmoothingMode = 'AntiAlias'
        $g.TextRenderingHint = 'AntiAliasGridFit'
        $r = New-Object Drawing.Rectangle(1, 1, ($s.Width - 3), ($s.Height - 3))
        $hot = $s.ClientRectangle.Contains($s.PointToClient([Windows.Forms.Cursor]::Position)) -and $s.Enabled
        $top = if ($hot) { [Drawing.Color]::FromArgb(250, 150, 60) } else { [Drawing.Color]::FromArgb(226, 104, 36) }
        $bot = if ($hot) { [Drawing.Color]::FromArgb(176, 52, 20) } else { [Drawing.Color]::FromArgb(140, 36, 16) }
        if (-not $s.Enabled) { $top = [Drawing.Color]::FromArgb(90, 90, 96); $bot = [Drawing.Color]::FromArgb(50, 50, 56) }
        $fill = New-Object Drawing.Drawing2D.LinearGradientBrush($r, $top, $bot, 90)
        $g.FillRectangle($fill, $r)
        $g.DrawRectangle((New-Object Drawing.Pen($C_Gold, 2)), $r)
        $fmt = New-Object Drawing.StringFormat
        $fmt.Alignment = 'Center'
        $fmt.LineAlignment = 'Center'
        $g.DrawString($s.Text, $s.Font, (New-Object Drawing.SolidBrush([Drawing.Color]::White)), [Drawing.RectangleF]$r, $fmt)
    })
    $b.Add_MouseEnter({ $this.Invalidate() })
    $b.Add_MouseLeave({ $this.Invalidate() })
    return $b
}

# Title, line under it, window buttons.
New-Label 'Breath of Fire IV' 40 28 $F_Title $C_Text | Out-Null
$subText = if ($GameMode) { T 'Recompilado para PC' 'Recompiled for PC' } else { T 'Recompilado para PC  ·  Instalação' 'Recompiled for PC  ·  Setup' }
New-Label $subText 44 86 $F_Sub $C_Gold | Out-Null
$hair = New-Control 'Panel' 44 112 300 1
$hair.BackColor = $C_Gold
$min = New-Flat '–' ($W - 92) 8 40 32 ([Drawing.Color]::Transparent) $C_Text
$min.Font = New-Object Drawing.Font('Segoe UI', 14)
$min.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(60, 255, 255, 255)
$min.Add_Click({ $form.WindowState = 'Minimized' })
$close = New-Flat '×' ($W - 50) 8 40 32 ([Drawing.Color]::Transparent) $C_Text
$close.Font = New-Object Drawing.Font('Segoe UI', 15)
$close.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(200, 200, 50, 40)
$close.Add_Click({ $form.Close() })

function New-Card($y, $h) {
    $card = New-Control 'Panel' 40 $y 640 $h
    $card.BackColor = $C_Card
    $card.Add_MouseDown($drag)
    return $card
}

function Style-Box($box) {
    $box.BackColor = $C_Field
    $box.ForeColor = $C_Text
    $box.BorderStyle = 'FixedSingle'
    $box.Font = $F_Body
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
    $card = New-Card 150 330
    $rows = @(
        @{ label = (T 'Tela cheia' 'Fullscreen'); section = 'window'; key = 'fullscreen'; items = @(@('true', (T 'Sim' 'Yes')), @('false', (T 'Não' 'No'))); def = 'false' },
        @{ label = (T 'Proporção' 'Aspect ratio'); section = 'window'; key = 'aspect'; items = @(@('monitor', (T 'A do monitor' 'Monitor''s')), @('4:3', '4:3'), @('16:10', '16:10'), @('16:9', '16:9'), @('21:9', '21:9'), @('32:9', '32:9')); def = '4:3' },
        @{ label = (T 'Widescreen no 3D' 'Widescreen 3D'); section = 'window'; key = 'widescreen'; items = @(@('true', (T 'Ligado' 'On')), @('false', (T 'Desligado' 'Off'))); def = 'false' },
        @{ label = (T 'Detalhe' 'Detail'); section = 'window'; key = 'detail'; items = @(@('1', '1x'), @('2', '2x'), @('4', '4x')); def = '4' },
        @{ label = (T 'Idioma do jogo' 'Game language'); section = 'text'; key = 'game_language'; items = @(@('en', 'English'), @('pt', 'Português')); def = 'en' },
        @{ label = (T 'Idioma do Painel' 'Panel language'); section = 'ui'; key = 'language'; items = @(@('en', 'English'), @('pt', 'Português')); def = 'en' }
    )
    $y = 18
    foreach ($r in $rows) {
        New-Label $r.label 20 ($y + 4) $F_Head $C_Text $card | Out-Null
        # A selector: the value between two arrows that step through the
        # choices, each step written to bof4.ini at once.
        $now = Get-Ini $r.section $r.key $r.def
        $pick = 0
        for ($i = 0; $i -lt $r.items.Count; $i++) { if ($r.items[$i][0] -eq $now) { $pick = $i } }
        $value = New-Control 'Label' 410 $y 180 28 $card
        $value.TextAlign = 'MiddleCenter'
        $value.Font = $F_Head
        $value.ForeColor = $C_Gold
        $value.BackColor = [Drawing.Color]::FromArgb(120, 26, 28, 38)
        $value.Text = $r.items[$pick][1]
        $state = @{ row = $r; at = $pick; label = $value }
        foreach ($dir in @(-1, 1)) {
            $arrow = New-Flat ($(if ($dir -lt 0) { '‹' } else { '›' })) ($(if ($dir -lt 0) { 376 } else { 592 })) $y 30 28 ([Drawing.Color]::FromArgb(60, 222, 180, 92)) $C_Text $card
            $arrow.Font = New-Object Drawing.Font('Segoe UI', 13, [Drawing.FontStyle]::Bold)
            $arrow.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(130, 222, 180, 92)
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
        $line = New-Control 'Panel' 20 ($y + 40) 600 1 $card
        $line.BackColor = [Drawing.Color]::FromArgb(50, 222, 180, 92)
        $y += 52
    }
    New-Label (T 'Todas as outras opções ficam no Painel do jogo: aperte F1.' 'Every other option is in the game''s panel: press F1.') 42 494 $F_Body $C_Dim | Out-Null
    $import = New-Flat (T 'Importar saves (GOG ou emulador)' 'Import saves (GOG or emulator)') 40 524 300 32 ([Drawing.Color]::FromArgb(60, 222, 180, 92)) $C_Text
    $import.Add_Click({ Import-Saves })
    $play = New-BigButton (T 'Jogar' 'Play') ($W - 340) ($H - 110)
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

function Step($n, $text) {
    $script:bar.Value = [Math]::Min($n, $script:bar.Maximum)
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
    foreach ($bg in @('background.jpg', 'background.png')) {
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
    if (-not $make) { return }
    $shell = New-Object -ComObject WScript.Shell
    foreach ($dir in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))) {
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
    New-Label (T 'Use a sua própria cópia do jogo. Nada do jogo é baixado ou distribuído:' 'Use your own copy of the game. Nothing of the game is downloaded or distributed:') 44 128 $F_Body $C_Dim | Out-Null
    New-Label (T 'tudo é gerado no seu computador.' 'everything is made on your computer.') 44 146 $F_Body $C_Dim | Out-Null
    $script:card = New-Card 170 330
    $field = {
        param($y, $title, $hint, $browse)
        New-Label $title 20 $y $F_Head $C_Text $script:card | Out-Null
        New-Label $hint 20 ($y + 22) $F_Body $C_Dim $script:card | Out-Null
        $box = New-Control 'TextBox' 20 ($y + 42) 480 26 $script:card
        Style-Box $box
        $b = New-Flat (T 'Procurar' 'Browse') 510 ($y + 41) 110 28 ([Drawing.Color]::FromArgb(60, 222, 180, 92)) $C_Text $script:card
        $b.Add_Click($browse)
        return $box
    }
    $script:cue = & $field 16 (T 'Imagem do disco' 'Disc image') (T 'O .cue da versão americana (SLUS-01324), com as duas faixas .bin.' 'The US release''s .cue (SLUS-01324), with both .bin tracks.') {
        $d = New-Object Windows.Forms.OpenFileDialog
        $d.Filter = (T 'Imagem de disco (*.cue)|*.cue' 'Disc image (*.cue)|*.cue')
        if ($d.ShowDialog() -eq 'OK') { $script:cue.Text = $d.FileName }
    }
    $script:gog = & $field 86 (T 'Versão GOG (opcional)' 'GOG release (optional)') (T 'Para tocar a trilha sonora da versão de PC.' 'To play the PC release''s soundtrack.') {
        $d = New-Object Windows.Forms.FolderBrowserDialog
        if ($d.ShowDialog() -eq 'OK') { $script:gog.Text = $d.SelectedPath }
    }
    $script:dest = & $field 156 (T 'Onde instalar' 'Install to') (T 'A pasta do jogo, das configurações e dos saves.' 'The game''s folder, with its settings and saves.') {
        $d = New-Object Windows.Forms.FolderBrowserDialog
        if ($d.ShowDialog() -eq 'OK') { $script:dest.Text = Join-Path $d.SelectedPath 'Breath of Fire IV' }
    }
    $script:dest.Text = $DefaultInstall
    # The censored scenes: the player's patcher folder, and the Japanese
    # disc for the third scene.
    New-Label (T 'Cenas sem censura (opcional)' 'Uncensored scenes (optional)') 20 226 $F_Head $C_Text $script:card | Out-Null
    New-Label (T 'A pasta do patcher "Breath of Fire IV Uncensored" v1.12; a ISO japonesa (Track 1) libera a 3ª cena.' 'The "Breath of Fire IV Uncensored" v1.12 patcher''s folder; the Japanese disc (Track 1) adds the third scene.') 20 248 $F_Body $C_Dim $script:card | Out-Null
    $script:patchBox = New-Control 'TextBox' 20 270 210 26 $script:card
    Style-Box $script:patchBox
    $pb = New-Flat (T 'Patcher' 'Patcher') 236 269 80 28 ([Drawing.Color]::FromArgb(60, 222, 180, 92)) $C_Text $script:card
    $pb.Add_Click({
        $d = New-Object Windows.Forms.FolderBrowserDialog
        if ($d.ShowDialog() -eq 'OK') { $script:patchBox.Text = $d.SelectedPath }
    })
    $script:jpBox = New-Control 'TextBox' 326 270 210 26 $script:card
    Style-Box $script:jpBox
    $jb = New-Flat (T 'ISO JP' 'JP disc') 542 269 78 28 ([Drawing.Color]::FromArgb(60, 222, 180, 92)) $C_Text $script:card
    $jb.Add_Click({
        $d = New-Object Windows.Forms.OpenFileDialog
        $d.Filter = (T 'Faixa 1 do disco japonês (*.bin)|*.bin' 'Japanese disc Track 1 (*.bin)|*.bin')
        if ($d.ShowDialog() -eq 'OK') { $script:jpBox.Text = $d.FileName }
    })
    $script:short = New-Control 'CheckBox' 42 510 0 0
    $script:short.AutoSize = $true
    $script:short.BackColor = [Drawing.Color]::Transparent
    $script:short.Text = (T 'Criar atalhos na Área de Trabalho e no Menu Iniciar' 'Create Desktop and Start menu shortcuts')
    $script:short.Checked = $true
    $script:status = New-Label '' 42 548 $F_Head $C_Text
    $script:bar = New-Control 'ProgressBar' 42 576 640 8
    $script:bar.Maximum = 6
    $details = New-Flat (T 'Detalhes' 'Details') 42 596 100 24 ([Drawing.Color]::Transparent) $C_Dim
    $script:log = New-Control 'TextBox' 720 130 340 360
    $script:log.Multiline = $true
    $script:log.ScrollBars = 'Vertical'
    $script:log.ReadOnly = $true
    $script:log.BackColor = [Drawing.Color]::FromArgb(12, 13, 17)
    $script:log.ForeColor = $C_Dim
    $script:log.BorderStyle = 'None'
    $script:log.Font = New-Object Drawing.Font('Consolas', 8.5)
    $script:log.Visible = $false
    $details.Add_Click({ $script:log.Visible = -not $script:log.Visible })
    $go = New-BigButton (T 'Instalar' 'Install') ($W - 340) ($H - 110)
    $go.Add_Click({
        $this.Enabled = $false
        try {
            $game = Install-All $script:cue.Text.Trim() $script:gog.Text.Trim() $script:dest.Text.Trim() $script:short.Checked $script:patchBox.Text.Trim() $script:jpBox.Text.Trim()
            $script:bar.Value = $script:bar.Maximum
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
