#Requires -Version 5.1
# Tu thu muc goc repo:  .\calibrate.ps1   |   .\calibrate.ps1 -LaunchGuiPreview
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'scripts\cc.ps1') @args
