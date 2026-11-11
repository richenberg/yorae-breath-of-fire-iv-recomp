# Instalador do Breath of Fire IV Recomp (Windows).
#
# O código recompilado deriva do jogo e nunca é distribuído (docs/projeto/adr/
# 0004): este instalador usa a imagem de disco do próprio jogador, obtém as
# ferramentas (Visual Studio Build Tools e Odin), recompila e compila o port
# nesta pasta e cria os atalhos com ícone. Rodado por Instalar.bat.
# Sem janela (testes, scripts): -Disc <arquivo .cue> [-GogDir <pasta>] [-NoShortcuts].
param([string]$Disc = '', [string]$GogDir = '', [switch]$NoShortcuts)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Port = Join-Path $Root 'port'
$OdinTag = 'dev-2026-10'
$OdinUrl = "https://github.com/odin-lang/Odin/releases/download/$OdinTag/odin-windows-amd64-$OdinTag.zip"
$OdinDir = Join-Path $Root 'tools\odin'
$Tracks = @('Breath of Fire IV.cue', 'Breath of Fire IV (Track 1).bin', 'Breath of Fire IV (Track 2).bin')

# --- Janela ---------------------------------------------------------------
$form = New-Object Windows.Forms.Form
$form.Text = 'Breath of Fire IV Recomp - Instalador'
$form.Size = New-Object Drawing.Size(720, 600)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.Font = New-Object Drawing.Font('Segoe UI', 9.5)
$icon = Join-Path $Port 'assets\icon\bof4.ico'
if (Test-Path $icon) { $form.Icon = New-Object Drawing.Icon($icon) }

function Add-Label($text, $y, $bold = $false) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text
    $l.Location = New-Object Drawing.Point(16, $y)
    $l.AutoSize = $true
    if ($bold) { $l.Font = New-Object Drawing.Font('Segoe UI', 11, [Drawing.FontStyle]::Bold) }
    $form.Controls.Add($l)
}

function Add-Box($y) {
    $t = New-Object Windows.Forms.TextBox
    $t.Location = New-Object Drawing.Point(16, $y)
    $t.Width = 560
    $form.Controls.Add($t)
    return $t
}

function Add-Browse($y) {
    $b = New-Object Windows.Forms.Button
    $b.Text = 'Procurar...'
    $b.Location = New-Object Drawing.Point(584, ($y - 1))
    $b.Width = 100
    $form.Controls.Add($b)
    return $b
}

Add-Label 'Breath of Fire IV para PC' 12 $true
Add-Label 'Use a sua própria cópia do jogo. Nada do jogo é baixado nem distribuído: tudo é gerado nesta pasta.' 40
Add-Label '1. Imagem do disco (o .cue da versão americana, com as duas faixas .bin na mesma pasta):' 72
$cue = Add-Box 94
(Add-Browse 94).Add_Click({
    $d = New-Object Windows.Forms.OpenFileDialog
    $d.Filter = 'Imagem de disco (*.cue)|*.cue'
    if ($d.ShowDialog() -eq 'OK') { $cue.Text = $d.FileName }
})
Add-Label '2. Opcional: pasta do Breath of Fire IV da GOG (para a trilha sonora do PC):' 130
$gog = Add-Box 152
(Add-Browse 152).Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.Description = 'Pasta de instalação do Breath of Fire IV (GOG)'
    if ($d.ShowDialog() -eq 'OK') { $gog.Text = $d.SelectedPath }
})
$short = New-Object Windows.Forms.CheckBox
$short.Text = 'Criar atalhos na Área de Trabalho e no Menu Iniciar'
$short.Checked = $true
$short.Location = New-Object Drawing.Point(16, 188)
$short.AutoSize = $true
$form.Controls.Add($short)

$go = New-Object Windows.Forms.Button
$go.Text = 'Instalar'
$go.Location = New-Object Drawing.Point(16, 220)
$go.Size = New-Object Drawing.Size(140, 34)
$form.Controls.Add($go)
$status = New-Object Windows.Forms.Label
$status.Location = New-Object Drawing.Point(170, 228)
$status.AutoSize = $true
$form.Controls.Add($status)
$log = New-Object Windows.Forms.TextBox
$log.Multiline = $true
$log.ScrollBars = 'Vertical'
$log.ReadOnly = $true
$log.Location = New-Object Drawing.Point(16, 266)
$log.Size = New-Object Drawing.Size(668, 280)
$log.Font = New-Object Drawing.Font('Consolas', 9)
$form.Controls.Add($log)

function Say($text) {
    if ($Disc) { Write-Host $text }
    $log.AppendText($text + "`r`n")
    [Windows.Forms.Application]::DoEvents()
}

function Step($text) {
    $status.Text = $text
    Say ''
    Say "== $text"
}

# Roda um comando, mostrando a saída na janela enquanto ele trabalha.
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

# --- Passos ---------------------------------------------------------------
function Copy-Disc {
    Step 'Copiando a imagem do disco'
    $src = $cue.Text.Trim()
    if (-not $src -or -not (Test-Path -LiteralPath $src)) { throw 'Escolha o arquivo .cue do disco.' }
    $dir = Split-Path -Parent $src
    # As faixas que o .cue cita, na ordem.
    $bins = @(Select-String -LiteralPath $src -Pattern 'FILE\s+"([^"]+)"' | ForEach-Object { $_.Matches[0].Groups[1].Value })
    if ($bins.Count -lt 2) { throw 'O .cue precisa citar as duas faixas .bin (Track 1 e Track 2).' }
    $pairs = @(
        @($src, $Tracks[0]),
        @((Join-Path $dir $bins[0]), $Tracks[1]),
        @((Join-Path $dir $bins[1]), $Tracks[2])
    )
    foreach ($p in $pairs) {
        $from = $p[0]
        $to = Join-Path $Root $p[1]
        if (-not (Test-Path -LiteralPath $from)) { throw "Faixa não encontrada: $from" }
        if ((Test-Path -LiteralPath $to) -and (Get-Item -LiteralPath $to).Length -eq (Get-Item -LiteralPath $from).Length) {
            Say "já presente: $($p[1])"
            continue
        }
        Say "copiando $(Split-Path -Leaf $from)"
        Copy-Item -LiteralPath $from -Destination $to -Force
    }
    # O .cue copiado passa a citar as faixas pelos nomes que o setup espera.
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
    Step 'Procurando o compilador C++ (Visual Studio Build Tools)'
    $bat = Find-VcVars
    if ($bat) { Say "encontrado: $bat"; return $bat }
    $msg = "O compilador da Microsoft (Visual Studio Build Tools, com C++) não foi encontrado.`n`nInstalar agora? São alguns GB e leva alguns minutos; o Windows pode pedir permissão."
    $ok = [Windows.Forms.MessageBox]::Show($msg, 'Ferramentas', 'YesNo', 'Question')
    if ($ok -ne 'Yes') { throw 'O Visual Studio Build Tools (C++) é necessário para compilar.' }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw 'O winget não está disponível. Instale o "Visual Studio Build Tools" com "Desenvolvimento para desktop com C++" e rode o instalador de novo.'
    }
    $wargs = 'install --id Microsoft.VisualStudio.2022.BuildTools -e --accept-source-agreements --accept-package-agreements --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"'
    $code = Run 'winget' $wargs
    $bat = Find-VcVars
    if (-not $bat) { throw "A instalação do Build Tools não terminou (código $code)." }
    return $bat
}

function Get-Odin {
    Step "Preparando o compilador Odin ($OdinTag)"
    $exe = Join-Path $OdinDir 'dist\odin.exe'
    if (Test-Path $exe) { Say "encontrado: $exe"; return (Split-Path -Parent $exe) }
    New-Item -ItemType Directory -Force $OdinDir | Out-Null
    $zip = Join-Path $OdinDir 'odin.zip'
    Say "baixando $OdinUrl"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $wc = New-Object Net.WebClient
    $task = $wc.DownloadFileTaskAsync($OdinUrl, $zip)
    while (-not $task.IsCompleted) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 }
    if ($task.IsFaulted) { throw "Falha ao baixar o Odin: $($task.Exception.InnerException.Message)" }
    Say 'extraindo'
    Expand-Archive -LiteralPath $zip -DestinationPath $OdinDir -Force
    Remove-Item $zip
    if (-not (Test-Path $exe)) { throw 'O pacote do Odin não tem dist\odin.exe.' }
    return (Split-Path -Parent $exe)
}

function Build($vcvars, $odin) {
    Step 'Recompilando o jogo e compilando o port (alguns minutos)'
    $bat = Join-Path $env:TEMP 'bof4_instalar.bat'
    $lines = @(
        '@echo off',
        "call `"$vcvars`" >nul",
        "set PATH=$odin;%PATH%",
        "cd /d `"$Root`"",
        "call `"$Root\setup.bat`""
    )
    Set-Content -LiteralPath $bat -Value $lines -Encoding ASCII
    $code = Run 'cmd.exe' "/c `"$bat`""
    Remove-Item $bat -ErrorAction SilentlyContinue
    if ($code -ne 0 -or -not (Test-Path (Join-Path $Port 'bof4.exe'))) {
        throw "A compilação falhou (código $code). Veja o registro acima."
    }
}

# [audio] pc_music e pc_dir no bof4.ini, mantendo o resto do arquivo.
function Set-Gog {
    $dir = $gog.Text.Trim()
    if (-not $dir) { return }
    Step 'Ligando a trilha sonora da versão GOG'
    if (-not (Test-Path -LiteralPath $dir)) { throw "Pasta da GOG não encontrada: $dir" }
    $value = $dir.Replace('\', '/')
    $ini = Join-Path $Port 'bof4.ini'
    $lines = @()
    if (Test-Path $ini) { $lines = @(Get-Content -LiteralPath $ini) }
    $out = New-Object Collections.Generic.List[string]
    $section = ''
    $done = $false
    foreach ($l in $lines) {
        if ($l -match '^\s*\[(.+)\]') {
            if ($section -eq 'audio' -and -not $done) { $out.Add('pc_music = true'); $out.Add("pc_dir = $value"); $done = $true }
            $section = $Matches[1].Trim()
        }
        if ($section -eq 'audio' -and $l -match '^\s*(pc_music|pc_dir)\s*=') { continue }
        $out.Add($l)
    }
    if (-not $done) {
        if ($section -ne 'audio') { $out.Add('[audio]') }
        $out.Add('pc_music = true')
        $out.Add("pc_dir = $value")
    }
    Set-Content -LiteralPath $ini -Value $out -Encoding ASCII
    Say "bof4.ini: pc_dir = $value"
}

function New-Shortcuts {
    if (-not $short.Checked) { return }
    Step 'Criando atalhos'
    $exe = Join-Path $Port 'bof4.exe'
    $shell = New-Object -ComObject WScript.Shell
    $places = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))
    foreach ($dir in $places) {
        $lnk = $shell.CreateShortcut((Join-Path $dir 'Breath of Fire IV.lnk'))
        $lnk.TargetPath = $exe
        $lnk.WorkingDirectory = $Port
        $lnk.IconLocation = "$exe,0"
        $lnk.Description = 'Breath of Fire IV (recompilado para PC)'
        $lnk.Save()
        Say "atalho: $dir"
    }
}

$install = {
    $go.Enabled = $false
    try {
        Copy-Disc
        $vc = Get-Msvc
        $odin = Get-Odin
        Build $vc $odin
        Set-Gog
        New-Shortcuts
        $status.Text = 'Pronto!'
        Say ''
        Say 'Instalação concluída. Abra o jogo pelo atalho "Breath of Fire IV". F1 abre o Painel de opções.'
        if (-not $Disc) { [Windows.Forms.MessageBox]::Show('Instalação concluída! Abra o jogo pelo atalho "Breath of Fire IV".', 'Pronto') | Out-Null }
        $script:failed = $false
    } catch {
        $status.Text = 'Erro'
        Say ''
        Say "ERRO: $($_.Exception.Message)"
        if (-not $Disc) { [Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Erro', 'OK', 'Error') | Out-Null }
        $script:failed = $true
    } finally {
        $go.Enabled = $true
    }
}
$go.Add_Click($install)

if ($Disc) {
    $cue.Text = $Disc
    $gog.Text = $GogDir
    $short.Checked = -not $NoShortcuts
    & $install
    if ($script:failed) { exit 1 }
    exit 0
}
[Windows.Forms.Application]::EnableVisualStyles()
[void]$form.ShowDialog()
