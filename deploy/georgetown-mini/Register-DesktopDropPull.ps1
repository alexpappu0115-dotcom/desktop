<#
.SYNOPSIS
  Registers the "desktop drop pull" scheduled task: Invoke-DesktopDropPull.ps1 every 5 minutes as
  the current user (georgetown), whether or not anyone is signed in (S4U, no stored password).
#>
[CmdletBinding()]
param([string]$TaskName = 'desktop drop pull')
$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'Invoke-DesktopDropPull.ps1'
if (-not (Test-Path -LiteralPath $script)) { throw "missing $script" }
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $script + '"') -WorkingDirectory $PSScriptRoot
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5)
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType S4U -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 4)
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings | Out-Null
Write-Host "Registered '$TaskName' for $user (every 5 minutes)."
