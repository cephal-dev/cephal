# Packs the Windows release build as an installer and a portable zip (FR-11.13).
#
#   cd client
#   flutter build windows --release --build-name=1.2.0
#   windows\packaging\build_installer.ps1 1.2.0
#     → build\windows\installer\cephal-1.2.0-windows-x64-setup.exe
#     → build\windows\installer\cephal-1.2.0-windows-x64-portable.zip
#
# Needs Inno Setup 6 (iscc), preinstalled on the GitHub windows runners; elsewhere: winget install JRSoftware.InnoSetup.
# The portable zip is the same bundle: unzip and run cephal.exe. Its notes go to the same data folder as the
# installed app's (%APPDATA%\Cephal\Cephal\data).
param([Parameter(Mandatory = $true)][string]$Version)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..\..')

$bundle = 'build\windows\x64\runner\Release'
$out = 'build\windows\installer'
if (-not (Test-Path "$bundle\cephal.exe")) {
  throw "no release build in ${bundle}: run flutter build windows --release"
}
New-Item -ItemType Directory -Force -Path $out | Out-Null

# The Visual C++ runtime the app and its plugins link to, which a fresh Windows may not have: shipped next to
# cephal.exe, as Flutter's Windows deployment guide advises. The CI job "Bundle and its imports" lists what
# the bundle imports: add a DLL here when a new plugin needs one.
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  if (Test-Path "$bundle\$dll") { continue }
  $system = Join-Path $env:SystemRoot "System32\$dll"
  if (-not (Test-Path $system)) { throw "$dll not found in System32: install the Visual C++ redistributable" }
  Copy-Item $system $bundle
}

& {
  $zip = "$out\cephal-$Version-windows-x64-portable.zip"
  Remove-Item -Force -ErrorAction SilentlyContinue $zip
  # The zip holds a Cephal folder, so that unzipping does not scatter the DLLs.
  $staging = "$out\portable\Cephal"
  Remove-Item -Recurse -Force -ErrorAction SilentlyContinue "$out\portable"
  New-Item -ItemType Directory -Force -Path $staging | Out-Null
  Copy-Item -Recurse "$bundle\*" $staging
  Compress-Archive -Path $staging -DestinationPath $zip
  Remove-Item -Recurse -Force "$out\portable"
  Write-Host "built $zip"
}

& {
  $iscc = (Get-Command iscc -ErrorAction SilentlyContinue).Source
  if (-not $iscc) {
    foreach ($dir in @(${env:ProgramFiles(x86)}, $env:ProgramFiles, "$env:LOCALAPPDATA\Programs")) {
      if ($dir -and (Test-Path "$dir\Inno Setup 6\ISCC.exe")) { $iscc = "$dir\Inno Setup 6\ISCC.exe"; break }
    }
  }
  if (-not $iscc) { throw 'Inno Setup 6 (ISCC.exe) not found: winget install JRSoftware.InnoSetup' }
  # The file version of Windows is numbers only: 1.2.0-beta.1 → 1.2.0.
  $numeric = ($Version -split '[-+]')[0]
  & $iscc /Qp "/DAppVersion=$Version" "/DNumericVersion=$numeric" 'windows\packaging\cephal.iss'
  if ($LASTEXITCODE -ne 0) { throw "iscc failed ($LASTEXITCODE)" }
  Write-Host "built $out\cephal-$Version-windows-x64-setup.exe"
}
