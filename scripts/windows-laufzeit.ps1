# Legt die Visual-C++-Laufzeit neben die Windows-App. Auf einem Rechner mit
# aelterer Laufzeit kann eine mit neuerem Visual Studio gebaute App sonst
# abstuerzen. Aufruf: scripts/windows-laufzeit.ps1 <Release-Ordner>
param([Parameter(Mandatory)][string]$Release)
$ErrorActionPreference = 'Stop'

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products * -property installationPath
if (-not $vs) { throw 'Kein Visual Studio gefunden.' }

# Daneben liegen Ordner wie "v143"; gebraucht wird die hoechste Version 14.x.
$redist = Get-ChildItem (Join-Path $vs 'VC\Redist\MSVC') -Directory |
  Where-Object { $_.Name -match '^14\.\d+\.\d+$' } |
  Sort-Object { [version]$_.Name } -Descending |
  Select-Object -First 1
if (-not $redist) { throw "Keine Visual-C++-Laufzeit unter $vs gefunden." }

$crt = Join-Path $redist.FullName 'x64\Microsoft.VC*.CRT'
Copy-Item (Join-Path $crt 'msvcp140*.dll'), (Join-Path $crt 'vcruntime140*.dll') $Release

foreach ($name in 'messenger.exe', 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  if (-not (Test-Path (Join-Path $Release $name))) { throw "$name fehlt in $Release." }
}
Write-Host "Laufzeit $($redist.Name) aus $vs"
Get-ChildItem $Release -File |
  Select-Object Name, Length, @{ n = 'Version'; e = { $_.VersionInfo.FileVersion } } |
  Format-Table -AutoSize | Out-String -Width 200 | Write-Host
