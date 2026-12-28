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

# --- 4. Launch Set-FTA in each logged-in user's session (Explorer token impersonation) ---
$src = @'
using System;
using System.Runtime.InteropServices;
public class UserLaunch {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct STARTUPINFO { public int cb; public string lpReserved; public string lpDesktop; public string lpTitle;
    public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
    public short wShowWindow, cbReserved2; public IntPtr lpReserved2; public IntPtr hStdInput, hStdOutput, hStdError; }
  [StructLayout(LayoutKind.Sequential)]
  public struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public int dwProcessId, dwThreadId; }
  [DllImport("kernel32.dll")] public static extern int WTSGetActiveConsoleSessionId();
  [DllImport("wtsapi32.dll", SetLastError=true)] public static extern bool WTSQueryUserToken(uint sessionId, out IntPtr token);
  [DllImport("advapi32.dll", SetLastError=true)] public static extern bool DuplicateTokenEx(IntPtr tok, uint access, IntPtr sa, int type, int impersonation, out IntPtr newTok);
  [DllImport("advapi32.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool CreateProcessAsUser(IntPtr tok, string app, string cmd, IntPtr pa, IntPtr ta, bool inh, uint flags, IntPtr env, string dir, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
}
'@
Add-Type -TypeDefinition $src -ErrorAction SilentlyContinue
$tok = [IntPtr]::Zero
$haveUser = [UserLaunch]::WTSQueryUserToken([UserLaunch]::WTSGetActiveConsoleSessionId(), [ref]$tok)
if (-not $haveUser) { "NO_USER_SESSION" | Out-File $out -Append -Encoding utf8; exit 0 }
$newTok = [IntPtr]::Zero
# TOKEN_ASSIGN_PRIMARY(1)|TOKEN_DUPLICATE(2)|TOKEN_IMPERSONATE(4)|TOKEN_QUERY(8)|TOKEN_ADJUST_DEFAULT(0x80)|TOKEN_ADJUST_SESSIONID(0x100)
[UserLaunch]::DuplicateTokenEx($tok, 0x1F07FF, [IntPtr]::Zero, 2, 1, [ref]$newTok) | Out-Null
$si = New-Object UserLaunch+STARTUPINFO; $si.cb = [System.Runtime.InteropServices.Marshal]::SizeOf($si)
$si.lpDesktop = 'WinSta0\Default'
$pi = New-Object UserLaunch+PROCESS_INFORMATION
$psx = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
$cmd = "`"$psx`" -NoProfile -ExecutionPolicy Bypass -Command `"& { . C:\Windows\Temp\SFTA.ps1; Set-FTA SumatraPDF .pdf; `$p=(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.pdf\UserChoice' -ErrorAction SilentlyContinue).ProgId; Set-Content -Path C:\Users\Public\pdfassoc-user.txt -Value `$p }`""
$ok = [UserLaunch]::CreateProcessAsUser($newTok, $psx, $cmd, [IntPtr]::Zero, [IntPtr]::Zero, $false, 0x00000010, [IntPtr]::Zero, $null, [ref]$si, [ref]$pi)
if ($ok) { "USERLAUNCH_OK pid=$($pi.dwProcessId)" | Out-File $out -Append -Encoding utf8 }
else     { "USERLAUNCH_FAIL err=$([Runtime.InteropServices.Marshal]::GetLastWin32Error())" | Out-File $out -Append -Encoding utf8 }
Start-Sleep -Seconds 15
$prog = Get-Content 'C:\Users\Public\pdfassoc-user.txt' -ErrorAction SilentlyContinue
if ($prog -eq 'SumatraPDF') { "ASSOC_OK $prog" | Out-File $out -Append -Encoding utf8 }
else { "ASSOC_FAIL got=$prog" | Out-File $out -Append -Encoding utf8 }
"DEND" | Out-File $out -Append -Encoding utf8
