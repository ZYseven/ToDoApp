param([ValidateSet('Windows','Android')][string]$Device)
$ErrorActionPreference='Stop'
if (!$Device) { $Device=Read-Host 'Windows / Android' }
$tokens=Import-Clixml -LiteralPath (Join-Path $PSScriptRoot 'local/Devices.xml')
if (!$tokens.ContainsKey($Device)) {throw 'Unknown device'}
Write-Host "Astra · $Device"
Write-Host ([Net.NetworkCredential]::new('',$tokens[$Device]).Password)
Read-Host 'Press Enter to clear'
Clear-Host
