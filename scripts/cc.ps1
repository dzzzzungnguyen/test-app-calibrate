#Requires -Version 5.1
<#
  Chay:  .\cc.ps1
         .\cc.ps1 -LaunchGuiPreview
         .\cc.ps1 -ConfigPath 'D:\khac.config.psd1'
  Cau hinh mac dinh: CloudCompareCalibration.config.psd1 (cung thu muc).
#>
$ErrorActionPreference = 'Stop'
$main = Join-Path $PSScriptRoot 'Run-CloudCompareCalibration.ps1'
if (-not (Test-Path -LiteralPath $main -PathType Leaf)) {
    throw "Khong tim thay: $main"
}
& $main @args
