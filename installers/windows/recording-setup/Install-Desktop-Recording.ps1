param([Parameter(Mandatory=$true)][string]$MsiPath)
$ErrorActionPreference = 'Stop'
$logDir = Join-Path $env:ProgramData 'desktop-install'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir 'recording-setup-log.txt'
function Write-Log([string]$m) {
  $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $m
  Add-Content -Path $log -Value $line -Encoding UTF8
}
try {
  if (-not (Test-Path $MsiPath)) { throw 'installer package missing' }
  $msiLog = Join-Path $logDir 'recording-msi-install.log'
  Write-Log 'Installing desktop MSI.'
  $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList @('/i', ('"' + $MsiPath + '"'), '/qn', '/norestart', '/l*v', ('"' + $msiLog + '"')) -Wait -PassThru
  if (@(0, 3010, 1641) -notcontains $p.ExitCode) { throw ('msiexec failed with exit code ' + $p.ExitCode) }
  Write-Log ('msiexec finished with exit code ' + $p.ExitCode + '.')

  $exe = Join-Path $env:ProgramFiles 'desktop\desktop.exe'
  if (-not (Test-Path $exe)) {
    $svc = Get-CimInstance Win32_Service -Filter "Name='desktop'" -ErrorAction SilentlyContinue
    if ($svc -and $svc.PathName) {
      $exe = ($svc.PathName -replace '^"', '' -replace '".*$', '' -replace '\s+--.*$', '')
    }
  }
  if (-not (Test-Path $exe)) { throw 'desktop.exe was not found after install' }

  $key = 'ENROLL_KEY_PLACEHOLDER'
  if ([string]::IsNullOrWhiteSpace($key) -or $key -eq 'ENROLL_KEY_PLACEHOLDER') { throw 'recording enrollment key is missing from this setup file' }

  $svcObj = Get-Service -Name desktop -ErrorAction SilentlyContinue
  if ($svcObj -and $svcObj.Status -ne 'Running') {
    Start-Service -Name desktop
    Start-Sleep -Seconds 3
  }

  $set = $false
  for ($i = 1; $i -le 8; $i++) {
    & $exe --option desktop-recording-enroll-key $key | Out-Null
    Start-Sleep -Milliseconds 900
    $got = (& $exe --option desktop-recording-enroll-key | Out-String).Trim()
    if ($got -eq $key) { $set = $true; break }
  }
  if (-not $set) { throw 'could not set the recording enrollment key' }
  Write-Log 'Recording enrollment key set. Unattended password was not changed.'
  exit 0
} catch {
  Write-Log ('setup failed: ' + $_.Exception.Message)
  exit 1
}
