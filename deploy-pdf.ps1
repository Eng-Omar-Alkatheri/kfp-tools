# deploy-pdf.ps1 -- Install SumatraPDF portable + set as default .pdf handler (all logged-in users)
# Runs as SYSTEM via MeshCentral RunCommand. Idempotent.
$ErrorActionPreference = 'Continue'
$base   = 'https://raw.githubusercontent.com/Eng-Omar-Alkatheri/kfp-tools/main'
$sumDir = 'C:\Program Files\SumatraPDF'
$sumExe = "$sumDir\SumatraPDF.exe"
$out    = 'C:\Windows\Temp\pdfassoc-results.txt'
"DSTART $(Get-Date -Format s) $env:COMPUTERNAME" | Out-File $out -Encoding utf8

# --- 1. Install SumatraPDF (portable) ---
if (-not (Test-Path $sumExe)) {
  try {
    $zip = 'C:\Windows\Temp\SumatraPDF.zip'
    curl.exe -sL -m 300 -o $zip "$base/SumatraPDF-3.6.1-64.zip"
    New-Item -ItemType Directory -Force -Path $sumDir | Out-Null
    Expand-Archive -Path $zip -DestinationPath $sumDir -Force
    if (-not (Test-Path $sumExe)) { Rename-Item -Path "$sumDir\SumatraPDF-3.6.1-64.exe" -NewName 'SumatraPDF.exe' -ErrorAction SilentlyContinue }
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
  } catch { "INSTALL_FAIL $($_.Exception.Message)" | Out-File $out -Append -Encoding utf8 }
}
if (Test-Path $sumExe) { "INSTALL_OK" | Out-File $out -Append -Encoding utf8 }
else { "INSTALL_MISSING - abort"; exit 1 }

# --- 2. Register machine-wide ProgId (HKLM Classes) ---
try {
  New-Item -Path 'HKLM:\SOFTWARE\Classes\SumatraPDF\shell\open\command' -Force | Out-Null
  Set-ItemProperty -Path 'HKLM:\SOFTWARE\Classes\SumatraPDF\shell\open\command' -Name '(default)' -Value "`"$sumExe`" `"%1`"" -Type String
  New-Item -Path 'HKLM:\SOFTWARE\Classes\SumatraPDF\DefaultIcon' -Force | Out-Null
  Set-ItemProperty -Path 'HKLM:\SOFTWARE\Classes\SumatraPDF\DefaultIcon' -Name '(default)' -Value "$sumExe,0" -Type String
  New-Item -Path 'HKLM:\SOFTWARE\Classes\SumatraPDF\Application' -Force | Out-Null
  Set-ItemProperty -Path 'HKLM:\SOFTWARE\Classes\SumatraPDF\Application' -Name 'ApplicationName' -Value 'SumatraPDF' -Type String
  New-Item -Path 'HKLM:\SOFTWARE\Classes\.pdf\OpenWithProgids' -Force | Out-Null
  Set-ItemProperty -Path 'HKLM:\SOFTWARE\Classes\.pdf\OpenWithProgids' -Name 'SumatraPDF' -Value ([byte[]]@()) -Type None
  Set-ItemProperty -Path 'HKLM:\SOFTWARE\Classes\.pdf' -Name '(default)' -Value 'SumatraPDF' -Type String
  "PROGID_OK" | Out-File $out -Append -Encoding utf8
} catch { "PROGID_FAIL $($_.Exception.Message)" | Out-File $out -Append -Encoding utf8 }

# --- 3. Download SFTA.ps1 (user-context association setter) ---
try {
  Invoke-WebRequest -Uri "$base/SFTA.ps1" -OutFile 'C:\Windows\Temp\SFTA.ps1' -UseBasicParsing -TimeoutSec 120
  "SFTA_DL_OK" | Out-File $out -Append -Encoding utf8
} catch {
  curl.exe -sL -m 120 -o 'C:\Windows\Temp\SFTA.ps1' "$base/SFTA.ps1"
  "SFTA_DL_CURL $(if (Test-Path 'C:\Windows\Temp\SFTA.ps1') {'OK'} else {'FAIL'})" | Out-File $out -Append -Encoding utf8
}

# --- 4. Per-user association is applied separately via meshctrl --runasuser (assoc-user.ps1) ---
"DEND" | Out-File $out -Append -Encoding utf8
