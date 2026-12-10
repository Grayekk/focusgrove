# FocusGrove - instalacja od zera jedna komenda (Windows, bez uprawnien administratora):
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://grayekk.github.io/focusgrove/instaluj.ps1 | iex"
# Instaluje: widzet przy zegarze (uruchamia sie z Windows), wtyczke do przegladarki (folder do wczytania)
# i obsluge logowania. Ten sam skrypt instaluje aktualizacje (widzet uruchamia go po kliknieciu "Zainstaluj").
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$base = 'https://grayekk.github.io/focusgrove/'
if ($env:FG_WIDGET_BASE) { $base = $env:FG_WIDGET_BASE }
$quiet = $env:FG_UPDATE -eq '1'
$dir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'FocusGrove'   # Dokumenty\FocusGrove
$old = Join-Path $env:LOCALAPPDATA 'FocusGrove'                                   # poprzednie miejsce instalacji
if ($env:FG_ROOT) { $dir = $env:FG_ROOT }        # tylko testy
$noreg = $env:FG_NOREG -eq '1'                   # tylko testy: bez rejestru i bez uruchamiania
$ext = Join-Path $dir 'extension'
$lib = Join-Path $dir 'lib'
$wdir = Join-Path $dir 'widget'
$tmp = Join-Path $dir 'pobieranie'
$WV2_VER = '1.0.4370.26'
$WV2_SHA = '1C0DACAC84B70109B3FD42F90C53A0BA942ABC3A87590D7A4E0CCD86E4A06CF4'
function Say($m, $c = 'Gray') { if (-not $quiet) { Write-Host $m -ForegroundColor $c } }
function Get-Url($u, $out) { Invoke-WebRequest -UseBasicParsing ($u) -OutFile $out }
$t = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

try {
  New-Item -ItemType Directory -Force -Path $dir, $lib, $wdir, $tmp | Out-Null
  $prev = $null
  if (Test-Path (Join-Path $dir 'installed.json')) { $prev = Get-Content (Join-Path $dir 'installed.json') -Raw | ConvertFrom-Json }
  elseif (-not $env:FG_ROOT -and (Test-Path (Join-Path $old 'installed.json'))) { $prev = Get-Content (Join-Path $old 'installed.json') -Raw | ConvertFrom-Json; $prev.lib = '' }
  $v = Invoke-RestMethod -UseBasicParsing ($base + 'version.json?t=' + $t)
  Say ('FocusGrove v' + $v.version) 'Cyan'

  # 1. zamknij dzialajacy widzet (zostanie uruchomiony ponownie na koncu)
  if (-not $noreg) { Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*focusgrove-widget.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } }

  # 2. wtyczka do przegladarki
  Say 'Pobieranie wtyczki...'
  $zip = Join-Path $tmp 'ext.zip'; $new = Join-Path $tmp 'ext'
  Get-Url ($base + 'focusgrove-extension.zip?t=' + $t) $zip
  if (Test-Path $new) { Remove-Item -Recurse -Force $new }
  Expand-Archive -Path $zip -DestinationPath $new -Force
  if (-not (Test-Path (Join-Path $new 'manifest.json'))) { throw 'zla paczka wtyczki' }
  New-Item -ItemType Directory -Force -Path $ext | Out-Null
  robocopy $new $ext /MIR /R:2 /W:2 /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "robocopy $LASTEXITCODE" }

  # 3. biblioteka WebView2 (okienko widzetu) - z NuGet, ze sprawdzeniem sumy kontrolnej
  if (-not ($prev -and $prev.lib -eq $WV2_VER -and (Test-Path (Join-Path $lib 'WebView2Loader.dll')))) {
    Say 'Pobieranie silnika okienka (WebView2)...'
    $pkg = Join-Path $tmp 'wv2.zip'
    Get-Url ('https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/' + $WV2_VER + '/microsoft.web.webview2.' + $WV2_VER + '.nupkg') $pkg
    if ((Get-FileHash $pkg -Algorithm SHA256).Hash -ne $WV2_SHA) { throw 'WebView2: niezgodna suma kontrolna' }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'win-arm64' } else { 'win-x64' }
    $want = @{ 'lib/net462/Microsoft.Web.WebView2.Core.dll' = 'Microsoft.Web.WebView2.Core.dll'; 'lib/net462/Microsoft.Web.WebView2.WinForms.dll' = 'Microsoft.Web.WebView2.WinForms.dll'; ('runtimes/' + $arch + '/native/WebView2Loader.dll') = 'WebView2Loader.dll' }
    $z = [IO.Compression.ZipFile]::OpenRead($pkg)
    try { foreach ($e in $z.Entries) { if ($want.ContainsKey($e.FullName)) { [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $lib $want[$e.FullName]), $true) } } } finally { $z.Dispose() }
  }

  # 4. silnik WebView2 w systemie (w Windows 11 jest zawsze; w Windows 10 doinstalowujemy)
  $rt = @('HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}', 'HKCU:\Software\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}') |
    Where-Object { (Get-ItemProperty $_ -ErrorAction SilentlyContinue).pv }
  if (-not $rt) {
    Say 'Instalowanie silnika WebView2 (Microsoft)...'
    $bs = Join-Path $tmp 'wv2setup.exe'
    Get-Url 'https://go.microsoft.com/fwlink/p/?LinkId=2124703' $bs
    Start-Process $bs -ArgumentList '/silent /install' -Wait
  }

  # 5. widzet
  Say 'Pobieranie widzetu...'
  foreach ($f in 'focusgrove-widget.ps1', 'deeplink.ps1', 'icon.png') { Get-Url ($base + 'widget/' + $f + '?t=' + $t) (Join-Path $wdir $f) }
  $ps = 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File '
  $run = 'conhost.exe --headless ' + $ps + '"' + (Join-Path $wdir 'focusgrove-widget.ps1') + '"'

  if (-not $noreg) {
  # 6. link focusgrove:// (powrot logowania z przegladarki)
  $cls = 'HKCU:\Software\Classes\focusgrove'
  New-Item -Path "$cls\shell\open\command" -Force | Out-Null
  Set-ItemProperty -Path $cls -Name '(default)' -Value 'URL:FocusGrove'
  Set-ItemProperty -Path $cls -Name 'URL Protocol' -Value ''
  Set-ItemProperty -Path "$cls\shell\open\command" -Name '(default)' -Value ('conhost.exe --headless ' + $ps + '"' + (Join-Path $wdir 'deeplink.ps1') + '" "%1"')

  # 7. uruchamianie z Windows (przy pierwszej instalacji; potem decyduje uzytkownik w menu widzetu)
  $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  if (-not $prev -or (Get-ItemProperty -Path $runKey -Name 'FocusGrove' -ErrorAction SilentlyContinue)) { Set-ItemProperty -Path $runKey -Name 'FocusGrove' -Value $run }

  # 8. stare automatyczne aktualizacje z Harmonogramu zadan - teraz aktualizacje sa w widzecie
  Unregister-ScheduledTask -TaskName 'FocusGrove - aktualizacja wtyczki' -Confirm:$false -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $dir 'aktualizacja.ps1') -Force -ErrorAction SilentlyContinue
  # przeprowadzka z AppData do Dokumentow: stare pliki won (pamiec okienka widget-data zostaje w AppData)
  if (Test-Path $old) { Get-ChildItem $old -Force | Where-Object { $_.Name -ne 'widget-data' } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }

  }

  @{ version = $v.version; ext = $v.ext; widget = $v.widget; lib = $WV2_VER; at = (Get-Date -Format s) } | ConvertTo-Json | Set-Content (Join-Path $dir 'installed.json') -Encoding UTF8
  Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue

  # 9. uruchom widzet
  if (-not $noreg) { Start-Process conhost.exe -ArgumentList ('--headless ' + $ps + '"' + (Join-Path $wdir 'focusgrove-widget.ps1') + '"') -WindowStyle Hidden }
  if ($quiet) { return }

  Set-Clipboard -Value $ext
  Write-Host ''
  Write-Host 'Gotowe!' -ForegroundColor Green
  Write-Host ' - Widzet FocusGrove jest przy zegarze na pasku zadan (ikona drzewka; jesli jej nie widac, kliknij strzalke ^).'
  Write-Host '   Uruchamia sie razem z Windows. Gdy wyjdzie aktualizacja, ikona dostanie kropke - kliknij, aby zainstalowac.'
  Write-Host ' - Wtyczka do przegladarki jest w folderze:'
  Write-Host "     $ext"
  Write-Host '   (sciezka jest juz skopiowana - wystarczy Ctrl+V)'
  Write-Host ''
  Write-Host 'Wtyczka - ostatni krok w przegladarce (tylko raz):'
  Write-Host '  1. Otworz chrome://extensions  (Brave: brave://extensions, Edge: edge://extensions)'
  Write-Host '  2. Wlacz "Tryb dewelopera" (prawy gorny rog)'
  Write-Host '  3. Kliknij "Zaladuj rozpakowane", wklej sciezke (Ctrl+V) w pasku adresu okna i wybierz folder'
} catch {
  Set-Content -Path (Join-Path $dir 'blad-instalacji.txt') -Value ((Get-Date -Format s) + ' ' + $_) -ErrorAction SilentlyContinue
  if (-not $quiet) { Write-Host ('Nie udalo sie: ' + $_) -ForegroundColor Red }
}
