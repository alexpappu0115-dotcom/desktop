# DesktopDrop.Common.ps1 - shared helpers for the Georgetown-mini side of the desktop drop box.
# Windows PowerShell 5.1 compatible. Dot-source it; it never prints secrets.

$script:DropKeysRoot = Join-Path $env:USERPROFILE 'Documents\keys'
$script:DropSubfolder = 'Desktop-alexfromfl'

function ConvertTo-DropHex([byte[]]$Bytes) { return (-join ($Bytes | ForEach-Object { $_.ToString('x2') })) }

function ConvertFrom-DropHex([string]$Hex) {
  $b = New-Object byte[] ($Hex.Length / 2)
  for ($i = 0; $i -lt $b.Length; $i++) { $b[$i] = [Convert]::ToByte($Hex.Substring($i * 2, 2), 16) }
  return $b
}

function New-DropDerLength([int]$Len) {
  if ($Len -lt 0x80) { return [byte[]]@($Len) }
  $bytes = @(); $n = $Len
  while ($n -gt 0) { $bytes = @([byte]($n -band 0xff)) + $bytes; $n = [Math]::Floor($n / 256) }
  return [byte[]](@([byte](0x80 -bor $bytes.Count)) + $bytes)
}

function New-DropDer([int]$Tag, [byte[]]$Content) {
  return [byte[]](@([byte]$Tag) + (New-DropDerLength $Content.Length) + $Content)
}

function New-DropDerInteger([byte[]]$Unsigned) {
  $v = $Unsigned
  while ($v.Length -gt 1 -and $v[0] -eq 0) { $v = [byte[]]$v[1..($v.Length - 1)] }
  if ($v[0] -band 0x80) { $v = [byte[]](@([byte]0) + $v) }
  return New-DropDer 0x02 $v
}

# RSAParameters (public part) -> PEM "PUBLIC KEY" (SubjectPublicKeyInfo), readable by openssl.
function ConvertTo-DropPublicKeyPem($Params) {
  $rsaKey = New-DropDer 0x30 ([byte[]]((New-DropDerInteger $Params.Modulus) + (New-DropDerInteger $Params.Exponent)))
  $algId = [byte[]](0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00)
  $spki = New-DropDer 0x30 ([byte[]]($algId + (New-DropDer 0x03 ([byte[]](@([byte]0) + $rsaKey)))))
  $b64 = [Convert]::ToBase64String($spki)
  $lines = for ($i = 0; $i -lt $b64.Length; $i += 64) { $b64.Substring($i, [Math]::Min(64, $b64.Length - $i)) }
  return ("-----BEGIN PUBLIC KEY-----`n" + ($lines -join "`n") + "`n-----END PUBLIC KEY-----`n")
}

# DDROP1 envelope -> note bytes. Throws when the envelope is malformed or was altered.
function Unprotect-DesktopDropEnvelope([string]$Envelope, [string]$PrivateKeyXml) {
  $lines = $Envelope -split "`n"
  if ($lines.Count -ne 6 -or $lines[0] -ne 'DDROP1' -or $lines[5] -ne '') { throw 'not a DDROP1 envelope' }
  if ($lines[2] -notmatch '^[0-9a-f]{32}$' -or $lines[4] -notmatch '^[0-9a-f]{64}$') { throw 'not a DDROP1 envelope' }
  $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
  $aes = [Security.Cryptography.Aes]::Create()
  try {
    $rsa.PersistKeyInCsp = $false
    $rsa.FromXmlString($PrivateKeyXml)
    $secret = [Text.Encoding]::ASCII.GetString($rsa.Decrypt([Convert]::FromBase64String($lines[1]), $true))
    if ($secret -notmatch '^[0-9a-f]{128}$') { throw 'bad wrapped key' }
    $header = $lines[0] + "`n" + $lines[1] + "`n" + $lines[2] + "`n" + $lines[3] + "`n"
    $h = New-Object Security.Cryptography.HMACSHA256 -ArgumentList (, [Text.Encoding]::ASCII.GetBytes($secret.Substring(64, 64)))
    $want = $h.ComputeHash([Text.Encoding]::ASCII.GetBytes($header)); $h.Dispose()
    $got = ConvertFrom-DropHex $lines[4]
    $diff = 0
    for ($i = 0; $i -lt 32; $i++) { $diff = $diff -bor ($want[$i] -bxor $got[$i]) }
    if ($diff -ne 0) { throw 'envelope was altered (HMAC mismatch)' }
    $aes.Mode = [Security.Cryptography.CipherMode]::CBC
    $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
    $aes.Key = ConvertFrom-DropHex $secret.Substring(0, 64)
    $aes.IV = ConvertFrom-DropHex $lines[2]
    $ct = [Convert]::FromBase64String($lines[3])
    $dec = $aes.CreateDecryptor()
    try { return , $dec.TransformFinalBlock($ct, 0, $ct.Length) } finally { $dec.Dispose() }
  } finally { $rsa.Dispose(); $aes.Dispose(); $secret = $null }
}

function Get-DropNewestKeyNote([string]$Pattern) {
  $dir = Join-Path $script:DropKeysRoot $script:DropSubfolder
  if (-not (Test-Path -LiteralPath $dir)) { return $null }
  return Get-ChildItem -LiteralPath $dir -Filter $Pattern -File | Sort-Object Name -Descending | Select-Object -First 1
}

# Adds a new note ONLY through keys\_tools\Add-KeyNote.ps1 (-Folder -Service -Account, secret piped,
# -Note, -Supersedes). Add-KeyNote names the file <service>-<account>-<now yyyy-MM-dd-HHmm>.txt,
# adds its own header, creates it with CreateNew and refuses if it exists. Returns the new path.
function Add-DropKeyNote([string]$AddKeyNotePath, [string]$Service, [string]$Account, [string]$Body, [string]$Note = '', [string]$Supersedes = '') {
  if (-not (Test-Path -LiteralPath $AddKeyNotePath)) { throw "Add-KeyNote.ps1 not found at $AddKeyNotePath" }
  $names = @((Get-Command -Name $AddKeyNotePath -CommandType ExternalScript).Parameters.Keys)
  foreach ($p in 'Folder', 'Service', 'Account', 'Secret', 'Note', 'Supersedes') {
    if ($names -notcontains $p) { throw ('Add-KeyNote.ps1 has no -' + $p + ' parameter (has: ' + ($names -join ', ') + ').') }
  }
  $splat = @{ Folder = $script:DropSubfolder; Service = $Service; Account = $Account }
  if ($Note) { $splat.Note = $Note }
  if ($Supersedes) { $splat.Supersedes = $Supersedes }
  $out = @($Body | & $AddKeyNotePath @splat)
  $line = $out | Where-Object { "$_" -like 'Created new keys note: *' } | Select-Object -Last 1
  if (-not $line) { throw 'Add-KeyNote.ps1 did not report a new note.' }
  $target = ("$line").Substring('Created new keys note: '.Length).Trim()
  if (-not (Test-Path -LiteralPath $target)) { throw "Add-KeyNote.ps1 did not create $target" }
  $leaf = Split-Path -Leaf $target
  $dirFull = [IO.Path]::GetFullPath((Join-Path $script:DropKeysRoot $script:DropSubfolder)).TrimEnd('\', '/')
  if ([IO.Path]::GetFullPath((Split-Path -Parent $target)).TrimEnd('\', '/') -ne $dirFull) { throw "Add-KeyNote.ps1 wrote outside $($script:DropSubfolder): $leaf" }
  return $target
}

# True when a keys note's body (after Add-KeyNote's '# ' header lines) equals $Body.
function Test-DropNoteBody([string]$Path, [string]$Body) {
  $lines = [IO.File]::ReadAllText($Path) -split "\r?\n"
  $i = 0
  while ($i -lt $lines.Count -and $lines[$i].StartsWith('# ')) { $i++ }
  $have = (($lines[$i..($lines.Count - 1)]) -join "`n").Trim()
  $want = (($Body -split "\r?\n") -join "`n").Trim()
  return $have -ceq $want
}
