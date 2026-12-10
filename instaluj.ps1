# FocusGrove - instalacja wtyczki z automatyczna aktualizacja (Windows, bez uprawnien administratora).
# Uruchomienie (PowerShell):  irm https://grayekk.github.io/focusgrove/instaluj.ps1 | iex
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$dir = Join-Path $env:LOCALAPPDATA 'FocusGrove'
$ext = Join-Path $dir 'extension'
$upd = Join-Path $dir 'aktualizacja.ps1'
New-Item -ItemType Directory -Force -Path $dir | Out-Null

# Skrypt aktualizacji: co godzine sprawdza strone i podmienia pliki wtyczki, gdy jest nowa wersja.
# Wtyczka sama wykrywa podmiane i przeladowuje sie (dane zostaja w przegladarce).
$code = @'
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$base = 'https://grayekk.github.io/focusgrove/'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ext = Join-Path $dir 'extension'
$t = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
try {
  $v = Invoke-RestMethod -UseBasicParsing ($base + 'version.json?t=' + $t)
  $cur = ''
  $mf = Join-Path $ext 'manifest.json'
  if (Test-Path $mf) {
    $m = Get-Content $mf -Raw | ConvertFrom-Json
    if ($m.version_name -match '\(([0-9a-f]+)\)') { $cur = $Matches[1] }
  }
  if ($v.ext -and $v.ext -eq $cur) { exit 0 }
  $zip = Join-Path $dir 'nowa.zip'
  $new = Join-Path $dir 'nowa'
  Invoke-WebRequest -UseBasicParsing ($base + 'focusgrove-extension.zip?t=' + $t) -OutFile $zip
  if (Test-Path $new) { Remove-Item -Recurse -Force $new }
  Expand-Archive -Path $zip -DestinationPath $new -Force
  if (-not (Test-Path (Join-Path $new 'manifest.json'))) { throw 'zla paczka' }
  New-Item -ItemType Directory -Force -Path $ext | Out-Null
  robocopy $new $ext /MIR /R:2 /W:2 /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "robocopy $LASTEXITCODE" }
  Remove-Item -Recurse -Force $new, $zip
  Set-Content -Path (Join-Path $dir 'ostatnia-aktualizacja.txt') -Value ((Get-Date -Format s) + ' ' + $v.version + ' ' + $v.ext)
} catch {
  Set-Content -Path (Join-Path $dir 'blad-aktualizacji.txt') -Value ((Get-Date -Format s) + ' ' + $_)
}
'@
Set-Content -Path $upd -Value $code -Encoding UTF8

Write-Host 'Pobieranie wtyczki...' -ForegroundColor Cyan
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $upd
if (-not (Test-Path (Join-Path $ext 'manifest.json'))) {
  Write-Host 'Nie udalo sie pobrac wtyczki. Sprawdz internet i sprobuj ponownie.' -ForegroundColor Red
  if (Test-Path (Join-Path $dir 'blad-aktualizacji.txt')) { Get-Content (Join-Path $dir 'blad-aktualizacji.txt') }
  return
}

# Zadanie w Harmonogramie zadan: przy logowaniu i co godzine, bez okna.
$name = 'FocusGrove - aktualizacja wtyczki'
$arg = '--headless powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $upd + '"'
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $arg
$t1 = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(5) -RepetitionInterval (New-TimeSpan -Hours 1)
$set = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10) -Hidden
$pr = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $name -Action $action -Trigger $t1, $t2 -Settings $set -Principal $pr -Force | Out-Null

Set-Clipboard -Value $ext
Write-Host ''
Write-Host 'Gotowe! Wtyczka jest w folderze:' -ForegroundColor Green
Write-Host "  $ext"
Write-Host '(sciezka jest juz skopiowana - wystarczy Ctrl+V)'
Write-Host ''
Write-Host 'Ostatni krok w przegladarce (tylko raz):'
Write-Host '  1. Otworz chrome://extensions  (Brave: brave://extensions, Edge: edge://extensions)'
Write-Host '  2. Wlacz "Tryb dewelopera" (prawy gorny rog)'
Write-Host '  3. Kliknij "Zaladuj rozpakowane", wklej sciezke (Ctrl+V) w pasku adresu okna i wybierz folder'
Write-Host ''
Write-Host 'Aktualizacje beda sie instalowac same (co godzine i przy logowaniu).'
