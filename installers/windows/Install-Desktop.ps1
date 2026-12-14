<#
.SYNOPSIS
  Installs the desktop client with unattended remote access and a unique random permanent password.

.DESCRIPTION
  Run next to desktop-1.5.3-x86_64.msi (right-click, Run with PowerShell, or run from an admin prompt).
  Steps: require/obtain admin, verify the MSI hash if SHA256SUMS.txt is present, silent MSI install,
  make sure the "desktop" service is installed, automatic and running, wait for the desktop ID,
  generate a 24-character random password (CSPRNG), set it as the permanent password, set
  verification-method = use-permanent-password and approve-mode = password, verify everything, then
  write the access note to C:\ProgramData\desktop-install\desktop-<ID>-YYYY-MM-DD-HHMM.txt
  (Administrators + SYSTEM only).

  The password is never printed to the console or written to any log. This script never touches
  the keys folder. After the note is written, an encrypted copy (readable only with the private key
  kept on Georgetown-mini) is sent to the desktop drop box, which Georgetown-mini collects into the
  keys folder. The local note is always kept. If the upload fails, the encrypted copy waits in
  C:\ProgramData\desktop-install\outbox and the scheduled task "desktop drop retry" tries again
  every hour. Upload problems never fail the install.

  Running it again on the same computer sets a NEW password and writes a NEW note (the old note is never overwritten).
#>
[CmdletBinding()]
param(
  [string]$MsiPath,
  [string]$StagingDir = (Join-Path $env:ProgramData 'desktop-install'),
  [int]$IdWaitSeconds = 120,
  [switch]$Elevated,
  [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$script:ScriptPath = $MyInvocation.MyCommand.Path
$script:ServiceName = 'desktop'

function Test-IsAdmin {
  $id = [Security.Principal.WindowsIdentity]::GetCurrent()
  return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ---- self-elevate ----------------------------------------------------------------------------
if (-not (Test-IsAdmin)) {
  Write-Host 'desktop installer needs administrator rights. Approve the Windows prompt...'
  $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $script:ScriptPath), '-Elevated')
  if ($MsiPath)    { $argList += @('-MsiPath', ('"{0}"' -f $MsiPath)) }
  if ($StagingDir) { $argList += @('-StagingDir', ('"{0}"' -f $StagingDir)) }
  if ($IdWaitSeconds) { $argList += @('-IdWaitSeconds', $IdWaitSeconds) }
  if ($NoPause)    { $argList += '-NoPause' }
  try {
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs -Wait -PassThru
  } catch {
    Write-Host 'Administrator approval was declined or failed. Nothing was installed.'
    exit 5
  }
  exit $p.ExitCode
}

# ---- helpers (no secrets are ever passed to these loggers) -----------------------------------
function Initialize-Staging {
  $sidAdmins = New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')
  $sidSystem = New-Object Security.Principal.SecurityIdentifier('S-1-5-18')
  if (-not (Test-Path -LiteralPath $StagingDir)) { New-Item -ItemType Directory -Path $StagingDir -Force | Out-Null }
  $acl = New-Object Security.AccessControl.DirectorySecurity
  $acl.SetAccessRuleProtection($true, $false)
  $inherit = [Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
  foreach ($sid in @($sidAdmins, $sidSystem)) {
    $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($sid, 'FullControl', $inherit, 'None', 'Allow')))
  }
  Set-Acl -LiteralPath $StagingDir -AclObject $acl
}

function Write-Log([string]$Message) {
  $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
  Write-Host $Message
  try { Add-Content -LiteralPath (Join-Path $StagingDir 'install-log.txt') -Value ('{0}  {1}' -f $stamp, $Message) -Encoding UTF8 } catch { }
}

function Get-EtNow {
  try { $tz = [TimeZoneInfo]::FindSystemTimeZoneById('Eastern Standard Time') }
  catch { $tz = [TimeZoneInfo]::FindSystemTimeZoneById('America/New_York') }
  return [TimeZoneInfo]::ConvertTime([DateTimeOffset]::UtcNow, $tz)
}

function Quote-Arg([string]$a) { return '"' + ($a -replace '"', '\"') + '"' }

# Runs desktop.exe with arguments and returns its trimmed stdout. Arguments may contain a secret, so they are never logged.
function Invoke-Desktop([string[]]$Arguments, [int]$TimeoutSec = 30) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $script:Exe
  $psi.Arguments = (($Arguments | ForEach-Object { Quote-Arg $_ }) -join ' ')
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $proc = [System.Diagnostics.Process]::Start($psi)
  $outTask = $proc.StandardOutput.ReadToEndAsync()
  $errTask = $proc.StandardError.ReadToEndAsync()
  if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
    try { $proc.Kill() } catch { }
    return ''
  }
  $out = ([string]$outTask.Result).Trim()
  if (-not $out) {
    # Some GUI-subsystem builds only write to a console/pipe the "| more" way. Retry through cmd.
    try {
      $line = (Quote-Arg $script:Exe) + ' ' + $psi.Arguments + ' | more'
      $p2 = New-Object System.Diagnostics.ProcessStartInfo
      $p2.FileName = 'cmd.exe'
      $p2.Arguments = '/d /s /c "' + $line + '"'
      $p2.UseShellExecute = $false; $p2.CreateNoWindow = $true; $p2.RedirectStandardOutput = $true
      $pr = [System.Diagnostics.Process]::Start($p2)
      $o2 = $pr.StandardOutput.ReadToEndAsync()
      if ($pr.WaitForExit($TimeoutSec * 1000)) { $out = ([string]$o2.Result).Trim() } else { try { $pr.Kill() } catch { } }
    } catch { $out = '' }
  }
  return $out
}

function New-RandomPassword([int]$Length = 24) {
  # 56-character alphabet without look-alikes (no 0 O o 1 l I), uniform via rejection sampling. ~139 bits at 24 chars.
  $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789'
  $limit = 256 - (256 % $alphabet.Length)
  $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
  try {
    $sb = New-Object System.Text.StringBuilder
    $buf = New-Object byte[] 1
    while ($sb.Length -lt $Length) {
      $rng.GetBytes($buf)
      if ($buf[0] -lt $limit) { [void]$sb.Append($alphabet[$buf[0] % $alphabet.Length]) }
    }
    return $sb.ToString()
  } finally { $rng.Dispose() }
}

function Get-OptionValue([string]$Name) { return (Invoke-Desktop @('--option', $Name)) }

function Set-DesktopOption([string]$Name, [string]$Value) {
  for ($i = 1; $i -le 6; $i++) {
    [void](Invoke-Desktop @('--option', $Name, $Value))
    Start-Sleep -Milliseconds 800
    if ((Get-OptionValue $Name) -eq $Value) { return }
  }
  throw "Could not set option $Name (read-back did not match)."
}

#region desktop-drop
# ---- drop box: an encrypted copy of each note for the Georgetown-mini keys folder ----------
# The local admin-only note is always kept. The copy is encrypted to a public key whose private
# half exists only on Georgetown-mini, so this script, the network and the drop box can never
# read it. Upload problems never fail the install: the sealed copy waits in the outbox and a
# scheduled task retries every hour. The password is never printed.
#
# Drop box (live 2026-12-12): URL and PUBLIC key from Initialize-DesktopDrop.ps1. Only the public half is here.
$script:DropUrlDefault = 'https://desktopdrop.alexfromfl.com/v1/drop'   # drop box URL
$script:DropPublicKeyDefault = @'
-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAwppDxsFpWVcxxv+Glf47
XMqXbf6UyMbwh2Z2kGkiYMUTxQXPWHspNH0yRcaooJmI+no/uRjXcN9JXGNKawAE
UHeQggFMKdINvz/peOrcLerqnVeIzMEYC5SxkIXioeAx8pbHVsMQN7N+67cTAI/y
Kj5ex2GNw/oQ5dNCoBORv/cOlsaS3gc0AOwOu7swOJ8o7ywjw9nPh9pG60KHjM/1
yuGosAC5WuDBQOKojM0jiuHiOHXsiatUcfAl9WP/LJFbr1AWxOGu9jNJDAdiBWsS
tGArd7he6J9CFO2nqXhdCN+TKpFgWXPFD8RLFcGBHKqrYBTeoNlhW3dWASUL9OQ8
/iWpbkGm1jGOid2gPeSML86Ds72zuqHjI+tPUnSP0Ll4C0IXCl2RJ2bNWJ3zz+rU
khblXTH1qDFon+3LdeN2VI+cdA+8T0MOl6x71spz3pBIb85ZX5x5T8cZPbZt5Jcs
t6nVVPXLjN5gsft1LDSzkbhwKWFtYYqgsTQvVNTnLOkxAgMBAAE=
-----END PUBLIC KEY-----
'@
# Test hooks only: $env:DESKTOP_DROP_URL, $env:DESKTOP_DROP_PUBKEY_FILE.
if ($env:DESKTOP_DROP_URL) { $script:DropUrl = $env:DESKTOP_DROP_URL } elseif (-not (Test-Path variable:script:DropUrl)) { $script:DropUrl = $script:DropUrlDefault }
$script:DropTaskName = 'desktop drop retry'

function Get-DesktopDropPublicKey {
  if ($env:DESKTOP_DROP_PUBKEY_FILE) { return [IO.File]::ReadAllText($env:DESKTOP_DROP_PUBKEY_FILE) }
  return $script:DropPublicKeyDefault
}

function Test-DesktopDropConfigured {
  $k = Get-DesktopDropPublicKey
  return ($k -match 'BEGIN PUBLIC KEY' -and $k -notmatch 'REPLACE_WITH')
}

function ConvertTo-DropHex([byte[]]$Bytes) { return (-join ($Bytes | ForEach-Object { $_.ToString('x2') })) }

function Read-DropDerHeader([byte[]]$B, [int]$I, [int]$ExpectTag) {
  if ($B[$I] -ne $ExpectTag) { throw 'Public key is not in the expected format.' }
  $I++
  $len = [int]$B[$I]; $I++
  if ($len -band 0x80) {
    $n = $len -band 0x7f; $len = 0
    for ($k = 0; $k -lt $n; $k++) { $len = ($len * 256) + [int]$B[$I]; $I++ }
  }
  return @($I, $len)
}

# PEM "PUBLIC KEY" (SubjectPublicKeyInfo, RSA) -> RSAParameters. Works on Windows PowerShell 5.1.
function ConvertFrom-DropPublicKeyPem([string]$Pem) {
  $b64 = ($Pem -replace '-----[A-Z ]+-----', '') -replace '\s', ''
  $der = [Convert]::FromBase64String($b64)
  $spki = Read-DropDerHeader $der 0 0x30
  $alg = Read-DropDerHeader $der $spki[0] 0x30
  $bits = Read-DropDerHeader $der ($alg[0] + $alg[1]) 0x03
  $rsaSeq = Read-DropDerHeader $der ($bits[0] + 1) 0x30
  $mod = Read-DropDerHeader $der $rsaSeq[0] 0x02
  $exp = Read-DropDerHeader $der ($mod[0] + $mod[1]) 0x02
  $m = [byte[]]$der[$mod[0]..($mod[0] + $mod[1] - 1)]
  while ($m.Length -gt 1 -and $m[0] -eq 0) { $m = [byte[]]$m[1..($m.Length - 1)] }
  $e = [byte[]]$der[$exp[0]..($exp[0] + $exp[1] - 1)]
  $p = New-Object Security.Cryptography.RSAParameters
  $p.Modulus = $m
  $p.Exponent = $e
  return $p
}

# DDROP1 envelope: RSA-OAEP(SHA-1) wrapped keys, AES-256-CBC/PKCS7 body, HMAC-SHA256 over the header.
function Protect-DesktopDropNote([byte[]]$NoteBytes, [string]$PublicKeyPem) {
  $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
  $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
  $aes = [Security.Cryptography.Aes]::Create()
  try {
    $rsa.PersistKeyInCsp = $false
    $rsa.ImportParameters((ConvertFrom-DropPublicKeyPem $PublicKeyPem))
    $k = New-Object byte[] 32; $mk = New-Object byte[] 32; $iv = New-Object byte[] 16
    $rng.GetBytes($k); $rng.GetBytes($mk); $rng.GetBytes($iv)
    $kHex = ConvertTo-DropHex $k; $mHex = ConvertTo-DropHex $mk
    $wrapped = $rsa.Encrypt([Text.Encoding]::ASCII.GetBytes($kHex + $mHex), $true)
    $aes.Mode = [Security.Cryptography.CipherMode]::CBC
    $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
    $aes.Key = $k; $aes.IV = $iv
    $enc = $aes.CreateEncryptor()
    $ct = $enc.TransformFinalBlock($NoteBytes, 0, $NoteBytes.Length)
    $enc.Dispose()
    $header = "DDROP1`n" + [Convert]::ToBase64String($wrapped) + "`n" + (ConvertTo-DropHex $iv) + "`n" + [Convert]::ToBase64String($ct) + "`n"
    $h = New-Object Security.Cryptography.HMACSHA256 -ArgumentList (, [Text.Encoding]::ASCII.GetBytes($mHex))
    $mac = ConvertTo-DropHex ($h.ComputeHash([Text.Encoding]::ASCII.GetBytes($header)))
    $h.Dispose()
    $kHex = $null; $mHex = $null; [Array]::Clear($k, 0, $k.Length); [Array]::Clear($mk, 0, $mk.Length)
    return ($header + $mac + "`n")
  } finally { $rsa.Dispose(); $rng.Dispose(); $aes.Dispose() }
}

# 0 delivered, 1 retry later, 2 refused for good
function Send-DesktopDropBlob([string]$Path, [string]$Url) {
  try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
  $body = [IO.File]::ReadAllBytes($Path)
  $code = 0
  try {
    $req = [Net.HttpWebRequest]::Create($Url)
    $req.Method = 'POST'; $req.ContentType = 'text/plain'; $req.Timeout = 30000; $req.ContentLength = $body.Length
    $s = $req.GetRequestStream(); $s.Write($body, 0, $body.Length); $s.Close()
    $resp = $req.GetResponse(); $code = [int]$resp.StatusCode; $resp.Close()
  } catch [Net.WebException] {
    if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode; $_.Exception.Response.Close() }
  } catch { $code = 0 }
  if ($code -eq 200 -or $code -eq 201) { return 0 }
  if (@(400, 404, 411, 413) -contains $code) { return 2 }
  return 1
}

# Returns how many sealed copies are still waiting.
function Send-DesktopDropPending([string]$Outbox, [scriptblock]$Log) {
  if (-not (Test-Path -LiteralPath $Outbox)) { return 0 }
  $left = 0
  foreach ($f in @(Get-ChildItem -LiteralPath $Outbox -Filter 'desktop-*.ddrop' -File)) {
    if ($f.BaseName -notmatch '^desktop-(\d{6,12})-(\d{4}-\d{2}-\d{2}-\d{4}(-\d{2})?)$') { continue }
    $rc = Send-DesktopDropBlob $f.FullName ($script:DropUrl + '/' + $Matches[1] + '/' + $Matches[2])
    if ($rc -eq 0) { Remove-Item -LiteralPath $f.FullName -Force; & $Log ("Encrypted copy of note " + $f.BaseName + " delivered to the drop box.") }
    elseif ($rc -eq 2) {
      $ref = Join-Path $Outbox 'refused'
      if (-not (Test-Path -LiteralPath $ref)) { New-Item -ItemType Directory -Path $ref | Out-Null }
      Move-Item -LiteralPath $f.FullName -Destination $ref
      & $Log ("The drop box refused " + $f.BaseName + ". It is kept in $ref.")
    } else { $left++ }
  }
  return $left
}

# Retry job: deliver waiting copies, then remove the task when nothing is left.
function Invoke-DesktopDropRetry([string]$Outbox, [scriptblock]$Log) {
  $left = Send-DesktopDropPending $Outbox $Log
  if ($left -gt 0) {
    & $Log "$left encrypted note copy(ies) not delivered yet. The task will retry in an hour."
  } else {
    try { Unregister-ScheduledTask -TaskName $script:DropTaskName -Confirm:$false -ErrorAction SilentlyContinue } catch { }
  }
}
#endregion desktop-drop

# Writes C:\ProgramData\desktop-install\Send-DesktopDrop.ps1 and an hourly SYSTEM task that runs it.
function Register-DesktopDropRetryTask([string]$Outbox) {
  if (Get-ScheduledTask -TaskName $script:DropTaskName -ErrorAction SilentlyContinue) { return }
  $self = [IO.File]::ReadAllText($script:ScriptPath)
  $start = $self.IndexOf('#region desktop-drop'); $end = $self.IndexOf('#endregion desktop-drop')
  if ($start -lt 0 -or $end -lt 0) { throw 'drop functions not found in the installer' }
  $functions = $self.Substring($start, $end - $start + '#endregion desktop-drop'.Length)
  $sender = Join-Path (Split-Path -Parent $Outbox) 'Send-DesktopDrop.ps1'
  $nl = "`r`n"
  $src = "param([string]`$Outbox = '" + $Outbox + "')" + $nl +
         "`$script:DropUrl = '" + $script:DropUrl + "'" + $nl +
         $functions + $nl +
         "Invoke-DesktopDropRetry `$Outbox { param(`$m) Add-Content -LiteralPath (Join-Path (Split-Path -Parent `$Outbox) 'install-log.txt') -Value ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '  ' + `$m) -Encoding UTF8 }" + $nl
  [IO.File]::WriteAllText($sender, $src, (New-Object Text.UTF8Encoding($false)))
  $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -File "' + $sender + '"')
  $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(60) -RepetitionInterval (New-TimeSpan -Hours 1)
  $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
  $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
  Register-ScheduledTask -TaskName $script:DropTaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings | Out-Null
}

# Seal the note into the outbox and try to deliver it now. Never throws.
function Submit-DesktopDropNote([string]$NotePath, [string]$Outbox, [scriptblock]$Log) {
  try {
    if (-not (Test-DesktopDropConfigured)) { & $Log 'Drop box is not configured in this build. The note stays on this computer only.'; return }
    if (-not (Test-Path -LiteralPath $Outbox)) { New-Item -ItemType Directory -Path $Outbox | Out-Null }
    $out = Join-Path $Outbox ([IO.Path]::GetFileNameWithoutExtension($NotePath) + '.ddrop')
    if (-not (Test-Path -LiteralPath $out)) {
      $sealed = Protect-DesktopDropNote ([IO.File]::ReadAllBytes($NotePath)) (Get-DesktopDropPublicKey)
      $fs = [IO.File]::Open($out, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
      try { $b = [Text.Encoding]::ASCII.GetBytes($sealed); $fs.Write($b, 0, $b.Length) } finally { $fs.Dispose() }
      $sealed = $null
    }
    for ($try = 1; $try -le 3; $try++) {
      [void](Send-DesktopDropPending $Outbox $Log)
      if (-not (Test-Path -LiteralPath $out)) { return }
      if ($try -lt 3) { Start-Sleep -Seconds ($try * 5) }
    }
    & $Log 'The encrypted note copy could not be delivered yet. A scheduled task will retry every hour.'
    try { Register-DesktopDropRetryTask $Outbox } catch { & $Log 'Could not register the retry task. Re-run the installer later to retry.' }
  } catch {
    & $Log 'Could not prepare the drop box copy. The local note is unaffected.'
  }
}

$exitCode = 0
$pendingPath = $null
$password = $null
try {
  Initialize-Staging
  Write-Log 'desktop unattended install started.'

  # ---- locate and verify MSI ----------------------------------------------------------------
  $here = Split-Path -Parent $script:ScriptPath
  if (-not $MsiPath) {
    $found = Get-ChildItem -LiteralPath $here -Filter 'desktop-*.msi' -File | Sort-Object Name -Descending | Select-Object -First 1
    if (-not $found) { throw "No desktop-*.msi found next to this script ($here)." }
    $MsiPath = $found.FullName
  }
  if (-not (Test-Path -LiteralPath $MsiPath)) { throw "MSI not found: $MsiPath" }
  $sums = Join-Path (Split-Path -Parent $MsiPath) 'SHA256SUMS.txt'
  if (Test-Path -LiteralPath $sums) {
    $leaf = Split-Path -Leaf $MsiPath
    $line = Get-Content -LiteralPath $sums | Where-Object { $_ -match [regex]::Escape($leaf) } | Select-Object -First 1
    if ($line) {
      $want = ($line -split '\s+')[0].ToLowerInvariant()
      $have = (Get-FileHash -LiteralPath $MsiPath -Algorithm SHA256).Hash.ToLowerInvariant()
      if ($want -ne $have) { throw "MSI hash does not match SHA256SUMS.txt. Not installing." }
      Write-Log 'MSI sha256 matches SHA256SUMS.txt.'
    }
  }

  # ---- silent install -----------------------------------------------------------------------
  $msiLog = Join-Path $StagingDir 'msi-install.log'
  Write-Log 'Installing desktop (silent)...'
  $okCodes = @(0, 1638, 3010)
  $already = [bool](Get-Service -Name $script:ServiceName -ErrorAction SilentlyContinue)
  function Invoke-Msi([string[]]$MsiArgs) { return (Start-Process -FilePath 'msiexec.exe' -ArgumentList ($MsiArgs + @('/qn', '/norestart', '/l*v+', (Quote-Arg $msiLog))) -Wait -PassThru).ExitCode }
  if ($already) {
    # desktop is already installed (for example the bare .msi was run before): upgrade or repair in place, then still set a password.
    Write-Log 'desktop is already installed on this computer. Upgrading or repairing it in place...'
    try { Stop-Service -Name $script:ServiceName -Force -ErrorAction SilentlyContinue } catch { }
    Get-Process -Name 'desktop' -ErrorAction SilentlyContinue | ForEach-Object { try { $_.Kill() } catch { } }
    Start-Sleep -Seconds 2
    $rc = Invoke-Msi @('/i', (Quote-Arg $MsiPath), 'REINSTALL=ALL', 'REINSTALLMODE=vomus')
    if ($okCodes -notcontains $rc) {
      Write-Log "In-place repair returned exit $rc; trying a normal install over it."
      $rc = Invoke-Msi @('/i', (Quote-Arg $MsiPath))
    }
    if ($okCodes -notcontains $rc) {
      Write-Log "Install over the existing copy returned exit $rc; removing the old copy and installing fresh."
      $rcx = Invoke-Msi @('/x', (Quote-Arg $MsiPath))
      Write-Log "Removal returned exit $rcx."
      $rc = Invoke-Msi @('/i', (Quote-Arg $MsiPath))
    }
  } else {
    $rc = Invoke-Msi @('/i', (Quote-Arg $MsiPath))
  }
  $mp = New-Object psobject -Property @{ ExitCode = $rc }
  if ($okCodes -notcontains $mp.ExitCode) { throw "msiexec failed with exit code $($mp.ExitCode). See $msiLog" }
  Write-Log "msiexec finished (exit $($mp.ExitCode))."

  $installDir = $null
  try { $installDir = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\desktop\InstallState\desktop' -ErrorAction Stop).InstallLocation } catch { }
  if (-not $installDir) { $installDir = Join-Path $env:ProgramFiles 'desktop' }
  $script:Exe = Join-Path ($installDir.TrimEnd('\')) 'desktop.exe'
  if (-not (Test-Path -LiteralPath $script:Exe)) { throw "desktop.exe not found at $script:Exe after install." }
  $clientVersion = (Get-Item -LiteralPath $script:Exe).VersionInfo.ProductVersion
  if (-not $clientVersion) { $clientVersion = (Get-Item -LiteralPath $script:Exe).VersionInfo.FileVersion }

  # ---- service: installed, automatic, running -----------------------------------------------
  $svc = Get-Service -Name $script:ServiceName -ErrorAction SilentlyContinue
  if (-not $svc) {
    Write-Log 'Service not present after MSI; installing it with desktop.exe --install-service.'
    [void](Invoke-Desktop @('--install-service') 60)
    Start-Sleep -Seconds 3
    $svc = Get-Service -Name $script:ServiceName -ErrorAction SilentlyContinue
  }
  if (-not $svc) { throw 'The desktop service is not installed.' }
  Set-Service -Name $script:ServiceName -StartupType Automatic
  if ($svc.Status -ne 'Running') { Start-Service -Name $script:ServiceName }
  $svc.WaitForStatus('Running', [TimeSpan]::FromSeconds(60))
  $mode = (Get-CimInstance Win32_Service -Filter "Name='$($script:ServiceName)'").StartMode
  if ($mode -ne 'Auto') { throw "Service start mode is $mode, expected Auto." }
  Write-Log 'Service desktop is installed, Automatic, and running.'

  # ---- desktop ID ---------------------------------------------------------------------------
  $id = ''
  $deadline = (Get-Date).AddSeconds($IdWaitSeconds)
  while ((Get-Date) -lt $deadline) {
    $candidate = Invoke-Desktop @('--get-id') 15
    if ($candidate -match '^\d{6,12}$') { $id = $candidate; break }
    Start-Sleep -Seconds 3
  }
  if (-not $id) { throw "Timed out waiting for the desktop ID ($IdWaitSeconds s)." }
  Write-Log "desktop ID obtained: $id"

  # ---- password + staging note (pending first, renamed only after everything verifies) -------
  $now = Get-EtNow
  $stampName = $now.ToString('yyyy-MM-dd-HHmm')
  $baseName = "desktop-$id-$stampName"
  $finalPath = Join-Path $StagingDir ($baseName + '.txt')
  if (Test-Path -LiteralPath $finalPath) { $finalPath = Join-Path $StagingDir ($baseName + '-' + $now.ToString('ss') + '.txt') }
  $pendingPath = $finalPath + '.pending'

  $password = New-RandomPassword 24
  $sidAdmins = New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')
  $sidSystem = New-Object Security.Principal.SecurityIdentifier('S-1-5-18')
  $fs = [System.IO.File]::Open($pendingPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
  $fs.Dispose()
  $facl = New-Object Security.AccessControl.FileSecurity
  $facl.SetAccessRuleProtection($true, $false)
  foreach ($sid in @($sidAdmins, $sidSystem)) { $facl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($sid, 'FullControl', 'Allow'))) }
  Set-Acl -LiteralPath $pendingPath -AclObject $facl

  $crlf = [string][char]13 + [string][char]10
  $body = @(
    'desktop remote access note'
    'service: desktop'
    "desktop-id: $id"
    "hostname: $($env:COMPUTERNAME)"
    ('install-time-et: ' + $now.ToString('yyyy-MM-dd HH:mm') + ' ET')
    "client-version: $clientVersion"
    'server: desktop.alexfromfl.com:52155'
    "permanent-password: $password"
    'verification-method: use-permanent-password'
    'approve-mode: password'
    'unattended-access: enabled (service desktop runs at boot, no user login needed)'
    ''
  ) -join $crlf
  [System.IO.File]::WriteAllText($pendingPath, $body, (New-Object System.Text.UTF8Encoding($false)))
  $body = $null

  # Set the permanent password (daemon acknowledges with "Done!")
  $ok = $false
  for ($i = 1; $i -le 6 -and -not $ok; $i++) {
    $res = Invoke-Desktop @('--password', $password) 30
    if ($res -match 'Done!') { $ok = $true } else { Start-Sleep -Seconds 2 }
  }
  $password = $null
  if (-not $ok) { throw 'Setting the permanent password failed (service did not acknowledge).' }
  Write-Log 'Permanent password set (value not logged).'

  # Unattended options
  Set-DesktopOption 'verification-method' 'use-permanent-password'
  Set-DesktopOption 'approve-mode' 'password'
  Write-Log 'Options set: verification-method=use-permanent-password, approve-mode=password.'

  # ---- final verification -------------------------------------------------------------------
  $id2 = Invoke-Desktop @('--get-id') 15
  if ($id2 -ne $id) { throw 'Verification failed: --get-id changed or is empty.' }
  if ((Get-Service -Name $script:ServiceName).Status -ne 'Running') { throw 'Verification failed: service is not running.' }

  [System.IO.File]::Move($pendingPath, $finalPath)
  $pendingPath = $null
  Write-Log "Installed and verified. desktop ID $id. Access note (admin-only): $finalPath"
  Submit-DesktopDropNote -NotePath $finalPath -Outbox (Join-Path $StagingDir 'outbox') -Log { param($m) Write-Log $m }
  Write-Host 'Done. The password is only in the note file above. It was not printed.'
}
catch {
  $exitCode = 1
  Write-Log ('FAILED: ' + $_.Exception.Message)
  if ($pendingPath -and (Test-Path -LiteralPath $pendingPath)) {
    Write-Log "A pending note exists at $pendingPath (it holds the password that was being applied). Re-run the script to set a fresh password."
  }
}
finally {
  $password = $null
}

if ($Elevated -and -not $NoPause) { [void](Read-Host 'Press Enter to close') }
exit $exitCode
