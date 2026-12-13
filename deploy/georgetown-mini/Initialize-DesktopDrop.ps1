<#
.SYNOPSIS
  One-time go-live for the desktop drop box, run on Georgetown-mini as georgetown.
.DESCRIPTION
  Generates the drop box RSA-3072 key pair and a pull token ON THIS PC. The private key and the
  token are filed only through keys\_tools\Add-KeyNote.ps1 into keys\Desktop-alexfromfl as new
  notes (desktopdrop-privatekey-<stamp>.txt, desktopdrop-pulltoken-<stamp>.txt; Add-KeyNote picks the stamp). Nothing is
  overwritten. Output is only what is safe to share: the PUBLIC key (paste into the installers)
  and the SHA-256 of the pull token (goes in the droplet's /opt/desktop-drop/.env).
  Refuses to run when a private key note already exists, unless -Rotate is given (a rotation
  adds new notes; older notes stay, newest is current).
#>
[CmdletBinding()]
param(
  [string]$KeysRoot = (Join-Path $env:USERPROFILE 'Documents\keys'),
  [string]$Subfolder = 'Desktop-alexfromfl',
  [string]$AddKeyNote,
  [string]$PublicKeyOut = (Join-Path $env:USERPROFILE 'Desktop\desktop-drop-public-key.pem'),
  [switch]$Rotate
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'DesktopDrop.Common.ps1')
$script:DropKeysRoot = $KeysRoot
$script:DropSubfolder = $Subfolder
if (-not $AddKeyNote) { $AddKeyNote = Join-Path $KeysRoot '_tools\Add-KeyNote.ps1' }

if ((Get-DropNewestKeyNote 'desktopdrop-privatekey-*.txt') -and -not $Rotate) {
  throw 'A drop box private key note already exists. Use -Rotate to add a new key pair (installers must then be rebuilt).'
}

$tz = [TimeZoneInfo]::FindSystemTimeZoneById($(if ($IsLinux -or $IsMacOS) { 'America/New_York' } else { 'Eastern Standard Time' }))
$now = [TimeZoneInfo]::ConvertTime([DateTimeOffset]::UtcNow, $tz)
$when = $now.ToString('yyyy-MM-dd HH:mm') + ' ET'

$rsa = New-Object Security.Cryptography.RSACryptoServiceProvider -ArgumentList 3072
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
try {
  $rsa.PersistKeyInCsp = $false
  $privXml = $rsa.ToXmlString($true)
  $pem = ConvertTo-DropPublicKeyPem ($rsa.ExportParameters($false))
  $tok = New-Object byte[] 32; $rng.GetBytes($tok)
  $token = [Convert]::ToBase64String($tok).TrimEnd('=').Replace('+', '-').Replace('/', '_')
  $sha = [Security.Cryptography.SHA256]::Create()
  $tokenHash = ConvertTo-DropHex ($sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($token))); $sha.Dispose()
  $pubSha = ConvertTo-DropHex ([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes($pem)))

  $nl = "`r`n"
  $privNote = (@(
    'desktop drop box private key (decrypts installer note copies; never leaves Georgetown-mini)',
    'service: desktopdrop', 'account: privatekey', "created-et: $when", 'algorithm: RSA-3072, OAEP-SHA1 key wrap (DDROP1)',
    "public-key-sha256: $pubSha", 'format: .NET RSAKeyValue XML', $privXml, '') -join $nl)
  $tokNote = (@(
    'desktop drop box pull token (Georgetown-mini puller -> drop box pull API)',
    'service: desktopdrop', 'account: pulltoken', "created-et: $when", "token-sha256: $tokenHash", "token: $token", '') -join $nl)
  $prevKey = Get-DropNewestKeyNote 'desktopdrop-privatekey-*.txt'
  $prevTok = Get-DropNewestKeyNote 'desktopdrop-pulltoken-*.txt'
  $p1 = Add-DropKeyNote $AddKeyNote 'desktopdrop' 'privatekey' $privNote 'desktop drop box private key (RSA-3072, DDROP1). Never leaves Georgetown-mini.' $(if ($prevKey) { $prevKey.Name } else { '' })
  $p2 = Add-DropKeyNote $AddKeyNote 'desktopdrop' 'pulltoken' $tokNote 'desktop drop box pull token; droplet keeps only its sha256.' $(if ($prevTok) { $prevTok.Name } else { '' })
  $privXml = $null; $privNote = $null; $token = $null; $tokNote = $null
  [IO.File]::WriteAllText($PublicKeyOut, $pem, (New-Object Text.UTF8Encoding($false)))
} finally { $rsa.Dispose(); $rng.Dispose() }

Write-Host "Private key note added: $p1"
Write-Host "Pull token note added:  $p2"
Write-Host ''
Write-Host "PUBLIC key (paste into the installers; also saved to $PublicKeyOut):"
Write-Host $pem
Write-Host "Public key sha256: $pubSha"
Write-Host "Droplet /opt/desktop-drop/.env line:  DROP_PULL_TOKEN_SHA256=$tokenHash"
