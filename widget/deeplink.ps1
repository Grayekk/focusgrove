# Odbiera link focusgrove://login?... z przegladarki i zostawia go widzetowi (on sprawdza jednorazowy kod).
param([string]$Url = '')
if ($Url -like 'focusgrove://login*' -and $Url.Length -lt 8192) {
  Set-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'login-drop.txt') -Value $Url -Encoding ASCII
}
