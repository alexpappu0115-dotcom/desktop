<#
.SYNOPSIS
  Collects encrypted desktop note copies from the drop box and files them in the keys folder.
.DESCRIPTION
  Runs as georgetown every 5 minutes (Register-DesktopDropPull.ps1). For each waiting blob it
  downloads the ciphertext, decrypts it with the newest desktopdrop-privatekey note, checks the
  desktop ID inside matches, files it ONLY through keys\_tools\Add-KeyNote.ps1 as
  desktop-<ID>-YYYY-MM-DD-HHMM.txt in keys\Desktop-alexfromfl (Add-KeyNote stamps the filing
  time; the install time is in the note), and only then deletes the blob. Never overwrites: an
  identical existing note just clears the blob; Add-KeyNote refuses a name that exists (two
  notes for one ID in the same minute), and that blob simply waits for the next run. Blobs that fail to decrypt or whose inner
  desktop ID does not match are moved (still encrypted) to %LOCALAPPDATA%\desktop-drop\rejected. Passwords are never logged.

  Transport Ssh (default): pull API calls run as curl on the files VM, which reaches the droplet
  over WireGuard. The token goes over SSH stdin, never on a command line.
  Transport Direct: call -PullBaseUrl directly (for a host that can reach it).
#>
[CmdletBinding()]
param(
  [string]$KeysRoot = (Join-Path $env:USERPROFILE 'Documents\keys'),
  [string]$Subfolder = 'Desktop-alexfromfl',
  [string]$AddKeyNote,
  [ValidateSet('Ssh', 'Direct')][string]$Transport = 'Ssh',
  [string]$PullBaseUrl = 'http://10.77.77.1:52161',
  [string]$SshTarget = 'alex@192.168.1.123',
  [string]$SshKey = (Join-Path $env:USERPROFILE '.ssh\alexfromfl_vm'),
  [string]$SshExe = 'ssh',
  [string]$StateDir = (Join-Path $env:LOCALAPPDATA 'desktop-drop'),
  # IDs filed as desktop-test-<ID>-... so test uploads are clearly marked in the ledger.
  [string[]]$TestIds = @('999999999')
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'DesktopDrop.Common.ps1')
$script:DropKeysRoot = $KeysRoot
$script:DropSubfolder = $Subfolder
if (-not $AddKeyNote) { $AddKeyNote = Join-Path $KeysRoot '_tools\Add-KeyNote.ps1' }
if (-not (Test-Path -LiteralPath $StateDir)) { New-Item -ItemType Directory -Path $StateDir | Out-Null }
$logPath = Join-Path $StateDir 'pull-log.txt'
function Write-PullLog([string]$m) {
  $line = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '  ' + $m
  Write-Host $line
  Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
}

$lockPath = Join-Path $StateDir 'pull.lock'
try { $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None') } catch { exit 0 }

function Invoke-DropApi([string]$Method, [string]$Path, [string]$Token) {
  if ($Transport -eq 'Direct') {
    $req = [Net.HttpWebRequest]::Create($PullBaseUrl.TrimEnd('/') + $Path)
    $req.Method = $Method; $req.Timeout = 30000
    $req.Headers.Add('Authorization', 'Bearer ' + $Token)
    try {
      $resp = $req.GetResponse()
      $sr = New-Object IO.StreamReader($resp.GetResponseStream()); $body = $sr.ReadToEnd(); $sr.Close()
      return @{ Code = [int]$resp.StatusCode; Body = $body }
    } catch [Net.WebException] {
      if ($_.Exception.Response) { return @{ Code = [int]$_.Exception.Response.StatusCode; Body = '' } }
      throw
    }
  }
  # Ssh: curl on the files VM; the Authorization header arrives on stdin (-H @-).
  $remote = "curl -sS --max-time 30 -o - -w '\n%{http_code}' -X $Method -H @- '" + $PullBaseUrl.TrimEnd('/') + $Path + "'"
  $psi = New-Object Diagnostics.ProcessStartInfo
  $psi.FileName = $SshExe
  $psi.Arguments = '-i "' + $SshKey + '" -o BatchMode=yes -o ConnectTimeout=15 ' + $SshTarget + ' "' + $remote + '"'
  $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
  $p = [Diagnostics.Process]::Start($psi)
  $p.StandardInput.Write('Authorization: Bearer ' + $Token + "`n"); $p.StandardInput.Close()
  $out = $p.StandardOutput.ReadToEnd(); [void]$p.StandardError.ReadToEnd(); $p.WaitForExit()
  if ($p.ExitCode -ne 0) { throw "ssh/curl failed (exit $($p.ExitCode))" }
  $i = $out.LastIndexOf("`n")
  return @{ Code = [int]$out.Substring($i + 1).Trim(); Body = $out.Substring(0, [Math]::Max(0, $i)) }
}

try {
  $keyNote = Get-DropNewestKeyNote 'desktopdrop-privatekey-*.txt'
  $tokNote = Get-DropNewestKeyNote 'desktopdrop-pulltoken-*.txt'
  if (-not $keyNote -or -not $tokNote) { throw 'drop box key or token note is missing (run Initialize-DesktopDrop.ps1)' }
  $keyText = [IO.File]::ReadAllText($keyNote.FullName)
  if ($keyText -notmatch '(?s)(<RSAKeyValue>.*</RSAKeyValue>)') { throw 'private key note has no RSAKeyValue' }
  $privXml = $Matches[1]; $keyText = $null
  $tokLine = Get-Content -LiteralPath $tokNote.FullName | Where-Object { $_ -match '^token: ' } | Select-Object -First 1
  if (-not $tokLine) { throw 'pull token note has no token line' }
  $token = $tokLine.Substring(7).Trim()

  $list = Invoke-DropApi 'GET' '/v1/pull' $token
  if ($list.Code -ne 200) { throw "pull list failed (HTTP $($list.Code))" }
  $blobs = @((ConvertFrom-Json $list.Body).blobs)
  $filed = 0
  foreach ($b in $blobs) {
    $name = [string]$b.name
    if ($name -notmatch '^(\d{6,12})_(\d{4}-\d{2}-\d{2}-\d{4}(-\d{2})?)_\d{8}T\d{6}Z_[0-9a-f]{16}\.ddrop$') { continue }
    $id = $Matches[1]; $stamp = $Matches[2]
    try {
      $g = Invoke-DropApi 'GET' ('/v1/pull/' + $name) $token
      if ($g.Code -ne 200) { throw "HTTP $($g.Code)" }
      $envText = $g.Body.Replace("`r`n", "`n")
      if (-not $envText.EndsWith("`n")) { $envText += "`n" }
      try {
        $noteBytes = Unprotect-DesktopDropEnvelope $envText $privXml
        $note = (New-Object Text.UTF8Encoding($false)).GetString($noteBytes)
        [Array]::Clear($noteBytes, 0, $noteBytes.Length)
        if ($note -notmatch "(?m)^desktop-id: $id\r?$") { $note = $null; throw 'desktop ID inside the note does not match the upload' }
      } catch {
        $rej = Join-Path $StateDir 'rejected'
        if (-not (Test-Path -LiteralPath $rej)) { New-Item -ItemType Directory -Path $rej | Out-Null }
        [IO.File]::WriteAllText((Join-Path $rej $name), $envText)
        [void](Invoke-DropApi 'DELETE' ('/v1/pull/' + $name) $token)
        Write-PullLog "Rejected $name ($($_.Exception.Message)); kept encrypted in $rej."
        continue
      }
      $dir = Join-Path $KeysRoot $Subfolder
      $acct = $(if ($TestIds -contains $id) { "test-$id" } else { $id })
      $existing = @()
      if (Test-Path -LiteralPath $dir) { $existing = @(Get-ChildItem -LiteralPath $dir -Filter "desktop-$acct-*.txt" -File | Where-Object { $_.Name -match "^desktop-$acct-\d{4}-\d{2}-\d{2}-\d{4}\.txt$" } | Sort-Object Name) }
      $dupOf = $existing | Where-Object { Test-DropNoteBody $_.FullName $note } | Select-Object -First 1
      if ($dupOf) {
        Write-PullLog "Upload $name matches $($dupOf.Name) already in keys\$Subfolder; clearing the duplicate upload."
      } else {
        $prev = $existing | Select-Object -Last 1
        $target = Add-DropKeyNote $AddKeyNote 'desktop' $acct $note "desktop access note from the drop box; installed $stamp; upload $name" $(if ($prev) { $prev.Name } else { '' })
        if (-not (Test-DropNoteBody $target $note)) { $note = $null; throw "filed note $(Split-Path -Leaf $target) does not match the decrypted copy; blob kept" }
        Write-PullLog "Filed $(Split-Path -Leaf $target) in keys\$Subfolder."
        $filed++
      }
      $note = $null
      $d = Invoke-DropApi 'DELETE' ('/v1/pull/' + $name) $token
      if ($d.Code -ne 204 -and $d.Code -ne 404) { Write-PullLog "Could not delete $name from the drop box (HTTP $($d.Code)); it will be seen again and skipped as a duplicate." }
    } catch {
      Write-PullLog "Blob $name not filed yet: $($_.Exception.Message)"
    }
  }
  if ($blobs.Count -gt 0) { Write-PullLog "Run done: $($blobs.Count) waiting, $filed filed." }
} catch {
  Write-PullLog ('FAILED: ' + $_.Exception.Message)
  exit 1
} finally {
  $privXml = $null; $token = $null
  $lock.Dispose()
}
