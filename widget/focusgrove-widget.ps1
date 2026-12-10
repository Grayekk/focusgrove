# FocusGrove – widżet przy zegarze (zasobnik systemowy Windows).
# Ikona w zasobniku; kliknięcie otwiera okienko nad paskiem zadań z aplikacją FocusGrove (to samo co we wtyczce).
# Okienko to WebView2 (silnik Edge, wbudowany w Windows 11) ze stroną aplikacji – aplikacja aktualizuje się sama.
# Sam widżet: gdy na stronie jest nowa wersja, okienko pokazuje baner „Zainstaluj”, a ikona kropkę i dymek.
# Instalacja idzie w tle (ten sam instalator co przy pierwszej instalacji), a postęp z pliku update-progress.txt
# trafia do okienka jako animacja pobierania; potem okienko uruchamia się ponownie (-Updated).
# Logowanie Google: w przeglądarce (Google nie pozwala logować się w osadzonym oknie), wynik wraca przez
# link focusgrove://login z jednorazowym kodem.
param([switch]$SelfTest, [string]$Shot = '', [switch]$Updated)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# folder instalacji (Dokumenty\FocusGrove) = folder nad tym skryptem
$Root = Split-Path -Parent $PSScriptRoot
if ($env:FG_ROOT) { $Root = $env:FG_ROOT }   # tylko testy
$Lib = Join-Path $Root 'lib'
$Base = 'https://grayekk.github.io/focusgrove/'
if ($env:FG_WIDGET_BASE) { $Base = $env:FG_WIDGET_BASE }   # tylko testy
$Drop = Join-Path $Root 'login-drop.txt'
$Log = Join-Path $Root 'widget.log'
function Write-Log($m) { try { Add-Content -Path $Log -Value ((Get-Date -Format s) + ' ' + $m) -Encoding UTF8 } catch {} }

# jedna kopia naraz
$mutex = New-Object System.Threading.Mutex($false, 'Local\FocusGroveWidget')
if (-not $SelfTest -and -not $mutex.WaitOne(0)) { exit }

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Path (Join-Path $Lib 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $Lib 'Microsoft.Web.WebView2.WinForms.dll')
Add-Type -Namespace FG -Name Native -MemberDefinition @'
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int val, int size);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
'@
[System.Windows.Forms.Application]::EnableVisualStyles()

# ===== Ikona (z kropką, gdy jest aktualizacja) =====
function New-TrayIcon([bool]$dot) {
  $png = Join-Path $Root 'widget\icon.png'
  $bmp = New-Object System.Drawing.Bitmap 32, 32
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'
  if (Test-Path $png) { $src = [System.Drawing.Image]::FromFile($png); $g.DrawImage($src, 0, 0, 32, 32); $src.Dispose() }
  else { $g.FillEllipse([System.Drawing.Brushes]::ForestGreen, 4, 4, 24, 24) }
  if ($dot) {
    $g.FillEllipse([System.Drawing.Brushes]::White, 17, 0, 15, 15)
    $g.FillEllipse((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(234, 88, 12))), 19, 2, 11, 11)
  }
  $g.Dispose()
  return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}

# ===== Okienko =====
$W = 400; $H = 640
$form = New-Object System.Windows.Forms.Form
$form.Text = 'FocusGrove'
$form.FormBorderStyle = 'None'
$form.ShowInTaskbar = $false
$form.TopMost = $true
$form.StartPosition = 'Manual'
$form.Size = New-Object System.Drawing.Size($W, $H)
$form.BackColor = [System.Drawing.Color]::FromArgb(9, 16, 13)
$wv = New-Object Microsoft.Web.WebView2.WinForms.WebView2
$wv.Dock = 'Fill'
$props = New-Object Microsoft.Web.WebView2.WinForms.CoreWebView2CreationProperties
$props.UserDataFolder = Join-Path $env:LOCALAPPDATA 'FocusGrove\widget-data'   # pamięć podręczna okienka – poza Dokumentami
try { $props.Language = (Get-Culture).Name } catch {}   # język z ustawień regionalnych Windows (np. pl-PL)
$wv.CreationProperties = $props
$form.Controls.Add($wv)

function Set-Place {
  $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
  $form.Location = New-Object System.Drawing.Point(($wa.Right - $W - 12), ($wa.Bottom - $H - 12))
}
$script:hiddenAt = [DateTime]::MinValue
function Show-Widget {
  Set-Place
  $form.Show(); $form.Activate()
  [FG.Native]::SetForegroundWindow($form.Handle) | Out-Null
  if ($wv.CoreWebView2) { $wv.CoreWebView2.PostWebMessageAsJson('{"type":"shown"}') }
}
function Hide-Widget { $script:hiddenAt = Get-Date; $form.Hide() }
function Switch-Widget {
  if ($form.Visible) { Hide-Widget }
  elseif (((Get-Date) - $script:hiddenAt).TotalMilliseconds -gt 300) { Show-Widget }   # klik w ikonę zamknął je przed chwilą
}
$form.Add_Deactivate({ if (-not $SelfTest -and -not $script:updating) { Hide-Widget } })
$form.Add_HandleCreated({
  $v = 2; [FG.Native]::DwmSetWindowAttribute($form.Handle, 33, [ref]$v, 4) | Out-Null   # zaokrąglone rogi (Windows 11)
})

function Open-Url([string]$u) {
  if ($u -match '^https://') { Start-Process $u }
}

# ===== Logowanie przez przeglądarkę =====
$script:nonce = ''
function Start-Login {
  $script:nonce = [guid]::NewGuid().ToString('N')
  Open-Url ($Base + '?widgetlogin=1&n=' + $script:nonce)
}
function Read-Drop {
  if (-not (Test-Path $Drop)) { return }
  try { $u = (Get-Content $Drop -Raw).Trim() } finally { Remove-Item $Drop -Force -ErrorAction SilentlyContinue }
  if (-not $script:nonce -or $u -notmatch '^focusgrove://login') { return }
  $q = @{}
  foreach ($kv in ($u -replace '^[^?#]*[?#]', '') -split '&') { $p = $kv -split '=', 2; if ($p.Count -eq 2) { $q[$p[0]] = [Uri]::UnescapeDataString($p[1]) } }
  if ($q['n'] -ne $script:nonce -or -not $q['t']) { Write-Log 'login: zly kod'; return }
  $script:nonce = ''
  $msg = @{ type = 'login-token'; idToken = $q['t'] } | ConvertTo-Json -Compress
  Show-Widget
  $wv.CoreWebView2.PostWebMessageAsJson($msg)
}

# ===== Aktualizacje widżetu i wtyczki =====
$script:update = $null
function Get-Installed {
  $f = Join-Path $Root 'installed.json'
  if (Test-Path $f) { return Get-Content $f -Raw | ConvertFrom-Json }
  return $null
}
function Test-Update([bool]$manual) {
  try {
    $v = Invoke-RestMethod -UseBasicParsing ($Base + 'version.json?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $i = Get-Installed
    $new = $i -and $v.widget -and $v.widget -ne $i.widget
    if ($new) {
      if (-not $script:update) {
        $script:update = $v
        $ni.Icon = New-TrayIcon $true
        $miUpdate.Visible = $true
        $miUpdate.Text = 'Zainstaluj aktualizację (v' + $v.version + ')'
        $ni.ShowBalloonTip(10000, 'Dostępna aktualizacja FocusGrove', 'Kliknij, aby zainstalować wersję ' + $v.version + '.', 'Info')
      }
    } elseif ($manual) {
      $ni.ShowBalloonTip(4000, 'FocusGrove', 'Masz najnowszą wersję.', 'Info')
    }
  } catch {
    Write-Log ('aktualizacja: ' + $_)
    if ($manual) { $ni.ShowBalloonTip(4000, 'FocusGrove', 'Nie udało się sprawdzić aktualizacji.', 'Warning') }
  }
}
$script:updating = $false
$script:updStart = [DateTime]::MinValue
$Prog = Join-Path $Root 'update-progress.txt'
function Send-Page($obj) { if ($wv.CoreWebView2) { $wv.CoreWebView2.PostWebMessageAsJson(($obj | ConvertTo-Json -Compress)) } }
function Install-Update {
  if ($script:updating) { Show-Widget; return }
  $script:updating = $true
  $script:updStart = Get-Date
  Remove-Item $Prog -Force -ErrorAction SilentlyContinue
  Show-Widget
  Send-Page @{ type = 'update-progress'; p = 1; step = 'check' }
  $ni.Text = 'FocusGrove – aktualizacja…'
  $cmd = '$env:FG_UPDATE=''1''; irm ' + $Base + 'instaluj.ps1 | iex'
  Start-Process conhost.exe -ArgumentList @('--headless', 'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $cmd) -WindowStyle Hidden
  $tProg.Start()
}
# postęp instalatora: „procent|krok” (krok błędu: -1|opis)
function Read-Progress {
  $line = $null
  if (Test-Path $Prog) { try { $line = (Get-Content $Prog -Raw -ErrorAction Stop).Trim() } catch {} }
  if ($line -match '^(-?\d+)\|(.*)$') {
    $p = [int]$Matches[1]; $step = $Matches[2]
    if ($p -lt 0) {
      $tProg.Stop(); $script:updating = $false; $ni.Text = 'FocusGrove'
      Write-Log ('aktualizacja: ' + $step)
      Send-Page @{ type = 'update-progress'; p = -1; step = 'error'; msg = $step }
      return
    }
    Send-Page @{ type = 'update-progress'; p = $p; step = $step }
  } elseif (((Get-Date) - $script:updStart).TotalSeconds -gt 90) {
    $tProg.Stop(); $script:updating = $false; $ni.Text = 'FocusGrove'
    Send-Page @{ type = 'update-progress'; p = -1; step = 'error'; msg = 'timeout' }
  }
}

# ===== Ikona w zasobniku i menu =====
$ni = New-Object System.Windows.Forms.NotifyIcon
$ni.Icon = New-TrayIcon $false
$ni.Text = 'FocusGrove'
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miOpen = $menu.Items.Add('Otwórz FocusGrove'); $miOpen.Font = New-Object System.Drawing.Font($miOpen.Font, [System.Drawing.FontStyle]::Bold)
$miOpen.Add_Click({ Show-Widget })
$menu.Items.Add('Otwórz w przeglądarce').Add_Click({ Open-Url $Base }) | Out-Null
$menu.Items.Add('-') | Out-Null
$miUpdate = $menu.Items.Add('Zainstaluj aktualizację'); $miUpdate.Visible = $false
$miUpdate.Add_Click({ Install-Update })
$menu.Items.Add('Sprawdź aktualizacje').Add_Click({ Test-Update $true }) | Out-Null
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$miStart = New-Object System.Windows.Forms.ToolStripMenuItem 'Uruchamiaj razem z Windows'
$miStart.Checked = [bool](Get-ItemProperty -Path $runKey -Name 'FocusGrove' -ErrorAction SilentlyContinue)
$miStart.Add_Click({
  if ($miStart.Checked) { Remove-ItemProperty -Path $runKey -Name 'FocusGrove' -ErrorAction SilentlyContinue; $miStart.Checked = $false }
  else {
    $cmd = 'conhost.exe --headless powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + (Join-Path $Root 'widget\focusgrove-widget.ps1') + '"'
    Set-ItemProperty -Path $runKey -Name 'FocusGrove' -Value $cmd; $miStart.Checked = $true
  }
})
$menu.Items.Add($miStart) | Out-Null
$menu.Items.Add('-') | Out-Null
$menu.Items.Add('Zamknij').Add_Click({ $ni.Visible = $false; [System.Windows.Forms.Application]::Exit() }) | Out-Null
$ni.ContextMenuStrip = $menu
$ni.Add_MouseUp({ param($s, $e) if ($e.Button -eq 'Left') { Switch-Widget } })
$ni.Add_BalloonTipClicked({ if ($script:update) { Install-Update } else { Show-Widget } })

# ===== WebView2 =====
$wv.Add_CoreWebView2InitializationCompleted({
  param($s, $e)
  if (-not $e.IsSuccess) { Write-Log ('WebView2: ' + $e.InitializationException); return }
  $core = $wv.CoreWebView2
  $core.Settings.AreDefaultContextMenusEnabled = $false
  $core.Settings.IsStatusBarEnabled = $false
  $core.Settings.AreDevToolsEnabled = $false
  # v2: strona zna skrót zainstalowanej wersji i może poprosić o instalację aktualizacji
  $inst = Get-Installed; $wh = ''; if ($inst -and $inst.widget) { $wh = [string]$inst.widget -replace '[^0-9a-f]', '' }
  $upd = if ($Updated) { 'true' } else { 'false' }
  $core.AddScriptToExecuteOnDocumentCreatedAsync("window.__fgWidget = { v: 3, widget: '$wh', updated: $upd };") | Out-Null
  # linki i okienka – do zwykłej przeglądarki
  $core.Add_NewWindowRequested({ param($s2, $a) $a.Handled = $true; Open-Url $a.Uri })
  $core.Add_WebMessageReceived({
    param($s2, $a)
    try { $m = $a.WebMessageAsJson | ConvertFrom-Json } catch { return }
    switch ($m.type) {
      'status' { $t = 'FocusGrove'; if ($m.text) { $t += ' – ' + $m.text }; $ni.Text = $t.Substring(0, [Math]::Min(63, $t.Length)) }
      'open' { Open-Url ([string]$m.url) }
      'login' { Start-Login }
      'hide' { Hide-Widget }
      'update' { Test-Update $true }
      'install-update' { Install-Update }
    }
  })
  $core.Navigate($Base + '?widget=1')
})

# ===== Zegary: odbiór logowania (1 s), aktualizacje (co godzinę) =====
$tDrop = New-Object System.Windows.Forms.Timer; $tDrop.Interval = 1000; $tDrop.Add_Tick({ Read-Drop }); $tDrop.Start()
$tUpd = New-Object System.Windows.Forms.Timer; $tUpd.Interval = 60 * 60 * 1000; $tUpd.Add_Tick({ Test-Update $false }); $tUpd.Start()
$tProg = New-Object System.Windows.Forms.Timer; $tProg.Interval = 250; $tProg.Add_Tick({ Read-Progress })
$tFirst = New-Object System.Windows.Forms.Timer; $tFirst.Interval = 15000; $tFirst.Add_Tick({ $tFirst.Stop(); Test-Update $false }); $tFirst.Start()

# Samotest: otwiera okienko, czeka na wczytanie strony, robi zrzut i kończy (bez ikony i bez zegarów).
if ($SelfTest) {
  $tDrop.Stop(); $tUpd.Stop(); $tFirst.Stop(); $ni.Visible = $false
  $tEnd = New-Object System.Windows.Forms.Timer; $tEnd.Interval = 9000
  $tEnd.Add_Tick({
    $tEnd.Stop()
    if (-not $wv.CoreWebView2) { Write-Host 'SELFTEST: brak WebView2'; [System.Windows.Forms.Application]::Exit(); return }
    Write-Host ('SELFTEST url: ' + $wv.CoreWebView2.Source)
    $task = $wv.CoreWebView2.ExecuteScriptAsync('JSON.stringify({w: !!window.__fgWidget, compact: document.querySelector(".fg")?.classList.contains("compact"), title: document.title})')
    while (-not $task.IsCompleted) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
    Write-Host ('SELFTEST page: ' + $task.Result)
    if ($Shot) {
      $fs = [System.IO.File]::Create($Shot)
      $t2 = $wv.CoreWebView2.CapturePreviewAsync('Png', $fs)
      while (-not $t2.IsCompleted) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
      $fs.Close()
    }
    [System.Windows.Forms.Application]::Exit()
  })
  $tEnd.Start()
  Set-Place; $form.Show()
} else {
  $ni.Visible = $true
  if ($Updated) { Show-Widget }   # po aktualizacji okienko wraca na ekran
}

$wv.EnsureCoreWebView2Async($null) | Out-Null
[System.Windows.Forms.Application]::Run()
$ni.Visible = $false
$ni.Dispose()
