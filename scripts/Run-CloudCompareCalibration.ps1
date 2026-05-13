#Requires -Version 5.1
<#
.SYNOPSIS
  CloudCompare CLI pipeline (see wiki Command_line_mode).
  A = reference, B = compared CSV, C = B after FILTER_SF on C2C distance.

.NOTES
  Units in CSV are user-defined (e.g. mm); FILTER_SF uses same unit as C2C scalar.
  Config file: CloudCompareCalibration.config.psd1. Precedence: CLI > config > defaults.
  ICP matrix file pattern: basename_REGISTRATION_MATRIX.txt (see CloudCompare wiki).
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string] $ConfigPath = (Join-Path $PSScriptRoot 'CloudCompareCalibration.config.psd1'),

    [Parameter(Mandatory = $false)]
    [string] $ReferenceCloudPath,

    [Parameter(Mandatory = $false)]
    [string] $ComparedCsvPath,

    [Parameter(Mandatory = $false)]
    [string] $CloudCompareExe,

    [Parameter(Mandatory = $false)]
    [string] $WorkDir,

    [Parameter(Mandatory = $false)]
    [int] $CsvSkipLines = 1,

    [Parameter(Mandatory = $false)]
    [double] $FilterDistanceMaxMm = 100,

    [Parameter(Mandatory = $false)]
    [int] $IcpFinalOverlapPercent = 50,

    [Parameter(Mandatory = $false)]
    [int] $IcpMaxThreadCount = 0,

    [Parameter(Mandatory = $false)]
    [int] $Verbosity = 1,

    [Parameter(Mandatory = $false)]
    [switch] $LaunchGuiPreview,

    [Parameter(Mandatory = $false)]
    [string] $GuiPreviewComparedOutput,

    [Parameter(Mandatory = $false)]
    [bool] $ReferenceIsCsv = $true,

    [Parameter(Mandatory = $false)]
    [bool] $UseSilentCli = $true,

    [Parameter(Mandatory = $false)]
    [double] $PostIcpPassThresholdMm = 50
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$cfg = @{}
if ($ConfigPath -and (Test-Path -LiteralPath $ConfigPath)) {
    $cfg = Import-PowerShellDataFile -LiteralPath $ConfigPath
} elseif ($PSBoundParameters.ContainsKey('ConfigPath') -and $ConfigPath -and -not (Test-Path -LiteralPath $ConfigPath)) {
    throw "Không tìm thấy file cấu hình: $ConfigPath"
}

function Get-EffectiveParam {
    param(
        [string] $Name,
        $Default,
        [hashtable] $ConfigTable,
        [System.Collections.Generic.Dictionary[string, object]] $Bound
    )
    if ($Bound.ContainsKey($Name)) {
        return (Get-Variable -Name $Name -ValueOnly)
    }
    if ($null -ne $ConfigTable -and $ConfigTable.ContainsKey($Name)) {
        return $ConfigTable[$Name]
    }
    return $Default
}

$boundDict = [System.Collections.Generic.Dictionary[string, object]]::new()
foreach ($k in $PSBoundParameters.Keys) {
    $boundDict[$k] = $PSBoundParameters[$k]
}

$ReferenceCloudPath = [string](Get-EffectiveParam -Name 'ReferenceCloudPath' -Default $null -ConfigTable $cfg -Bound $boundDict)
$ComparedCsvPath    = [string](Get-EffectiveParam -Name 'ComparedCsvPath'    -Default $null -ConfigTable $cfg -Bound $boundDict)
$CloudCompareExe    = [string](Get-EffectiveParam -Name 'CloudCompareExe'    -Default $null -ConfigTable $cfg -Bound $boundDict)
$WorkDir            = [string](Get-EffectiveParam -Name 'WorkDir'            -Default $null -ConfigTable $cfg -Bound $boundDict)

if ([string]::IsNullOrWhiteSpace($CloudCompareExe)) {
    $CloudCompareExe = "${env:ProgramFiles}\CloudCompare\CloudCompare.exe"
}
if ([string]::IsNullOrWhiteSpace($WorkDir)) {
    $WorkDir = Join-Path $PSScriptRoot 'cc_work'
}

$CsvSkipLines             = [int](Get-EffectiveParam -Name 'CsvSkipLines'             -Default 1   -ConfigTable $cfg -Bound $boundDict)
$FilterDistanceMaxMm      = [double](Get-EffectiveParam -Name 'FilterDistanceMaxMm'      -Default 100 -ConfigTable $cfg -Bound $boundDict)
$IcpFinalOverlapPercent   = [int](Get-EffectiveParam -Name 'IcpFinalOverlapPercent'   -Default 50  -ConfigTable $cfg -Bound $boundDict)
$IcpMaxThreadCount        = [int](Get-EffectiveParam -Name 'IcpMaxThreadCount'        -Default 0   -ConfigTable $cfg -Bound $boundDict)
$Verbosity                = [int](Get-EffectiveParam -Name 'Verbosity'                -Default 1   -ConfigTable $cfg -Bound $boundDict)
$ReferenceIsCsv           = [bool](Get-EffectiveParam -Name 'ReferenceIsCsv'           -Default $true -ConfigTable $cfg -Bound $boundDict)
$UseSilentCli             = [bool](Get-EffectiveParam -Name 'UseSilentCli'             -Default $true -ConfigTable $cfg -Bound $boundDict)
$PostIcpPassThresholdMm   = [double](Get-EffectiveParam -Name 'PostIcpPassThresholdMm' -Default 50   -ConfigTable $cfg -Bound $boundDict)

$GuiPreviewComparedOutput = [string](Get-EffectiveParam -Name 'GuiPreviewComparedOutput' -Default '' -ConfigTable $cfg -Bound $boundDict)

$doLaunchGui = $false
if ($boundDict.ContainsKey('LaunchGuiPreview')) {
    $doLaunchGui = [bool]$LaunchGuiPreview
} elseif ($cfg.ContainsKey('LaunchGuiPreview')) {
    $doLaunchGui = [bool]$cfg['LaunchGuiPreview']
}

if ([string]::IsNullOrWhiteSpace($ReferenceCloudPath) -or [string]::IsNullOrWhiteSpace($ComparedCsvPath)) {
    throw @"
Thiếu ReferenceCloudPath hoặc ComparedCsvPath.
- Sửa file: $ConfigPath
- Hoặc truyền: -ReferenceCloudPath '...' -ComparedCsvPath '...'
"@
}

function Test-FileExists([string] $Path, [string] $Label) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "$Label không tồn tại: $Path"
    }
}

function Get-SearchRootsForIcpMatrix([string] $WorkDir, [string] $CsvPath, [string] $RefPath) {
    $roots = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    [void]$roots.Add((Resolve-Path -LiteralPath $WorkDir).Path)
    [void]$roots.Add([System.IO.Path]::GetDirectoryName($CsvPath))
    [void]$roots.Add([System.IO.Path]::GetDirectoryName($RefPath))
    @($roots)
}

function Find-IcpRegistrationMatrixFile {
    param(
        [string[]] $SearchRoots,
        [DateTime] $NewerThan
    )
    $hits = foreach ($root in $SearchRoots) {
        if (-not $root -or -not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        Get-ChildItem -LiteralPath $root -Filter '*REGISTRATION_MATRIX*.txt' -File -ErrorAction SilentlyContinue
    }
    $picked = $hits |
        Where-Object { $_.LastWriteTime -ge $NewerThan } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if ($picked) { return $picked }

    # Fallback: quét .txt mới, 4+ dòng số (ma trận 4x4 dạng text)
    $fallbackHits = foreach ($root in $SearchRoots) {
        if (-not $root -or -not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        Get-ChildItem -LiteralPath $root -Filter '*.txt' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -ge $NewerThan }
    }
    foreach ($c in ($fallbackHits | Sort-Object LastWriteTime -Descending)) {
        try {
            $lines = Get-Content -LiteralPath $c.FullName -ErrorAction Stop
            $numRows = ($lines | Where-Object { $_ -match '^\s*[-\d.eE+]+\s+[-\d.eE+]+\s+[-\d.eE+]+\s+[-\d.eE+]+\s*$' }).Count
            if ($numRows -ge 4) { return $c }
        } catch { }
    }
    return $null
}

function Invoke-CloudCompareCommandFile([string] $ExePath, [string] $CommandFilePath, [string] $PhaseLabel, [bool] $SilentMode) {
    $args = if ($SilentMode) {
        @('-SILENT', '-COMMAND_FILE', $CommandFilePath)
    } else {
        @('-COMMAND_FILE', $CommandFilePath)
    }
    $proc = Start-Process -FilePath $ExePath `
                          -ArgumentList $args `
                          -Wait `
                          -PassThru `
                          -NoNewWindow
    if ($null -eq $proc) {
        throw "Không thể khởi chạy CloudCompare ở $PhaseLabel."
    }
    if ($proc.ExitCode -ne 0) {
        throw "CloudCompare $PhaseLabel thoát với mã $($proc.ExitCode)."
    }
}

$script:CloudCompareLogLineCount = 0
$script:CloudCompareCurrentLogPath = ''
function Write-CloudCompareLogDelta([string] $LogFilePath) {
    if (-not (Test-Path -LiteralPath $LogFilePath -PathType Leaf)) {
        return
    }
    if ($script:CloudCompareCurrentLogPath -ne $LogFilePath) {
        $script:CloudCompareCurrentLogPath = $LogFilePath
        $script:CloudCompareLogLineCount = 0
    }
    $allLines = Get-Content -LiteralPath $LogFilePath -ErrorAction SilentlyContinue
    if ($null -eq $allLines) {
        return
    }
    $total = $allLines.Count
    if ($total -le $script:CloudCompareLogLineCount) {
        return
    }
    for ($i = $script:CloudCompareLogLineCount; $i -lt $total; $i++) {
        Write-Host "[CloudCompare] $($allLines[$i])"
    }
    $script:CloudCompareLogLineCount = $total
}

function Get-GlobalShiftLogLines([string] $LogFilePath) {
    if (-not (Test-Path -LiteralPath $LogFilePath -PathType Leaf)) {
        return @()
    }
    $allLines = Get-Content -LiteralPath $LogFilePath -ErrorAction SilentlyContinue
    if ($null -eq $allLines) {
        return @()
    }

    # Quét toàn bộ log để tránh mất thông tin nếu log dài.
    $shiftLines = $allLines | Where-Object { $_ -match '(?i)global\s*shift|shifted|apply.*shift|shift\s*=' }
    if ($null -eq $shiftLines) {
        return @()
    }
    return @($shiftLines | Select-Object -Unique)
}

function Get-CloudCompareProcessedSeconds([string] $LogFilePath) {
    if (-not (Test-Path -LiteralPath $LogFilePath -PathType Leaf)) {
        return [double]::NaN
    }
    $allLines = Get-Content -LiteralPath $LogFilePath -ErrorAction SilentlyContinue
    if ($null -eq $allLines) {
        return [double]::NaN
    }
    foreach ($line in $allLines) {
        if ($line -match 'Processed finished in\s+([-\d.eE+]+)\s*s') {
            $v = 0.0
            if ([double]::TryParse($matches[1], [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) {
                return $v
            }
        }
    }
    return [double]::NaN
}

function Format-Duration([double] $Seconds) {
    if ([double]::IsNaN($Seconds)) { return 'n/a' }
    $ts = [TimeSpan]::FromSeconds($Seconds)
    if ($ts.TotalHours -ge 1) {
        return ('{0:D2}:{1:D2}:{2:D2} ({3:N2}s)' -f [int]$ts.TotalHours, $ts.Minutes, $ts.Seconds, $Seconds)
    }
    if ($ts.TotalMinutes -ge 1) {
        return ('{0:D2}:{1:D2} ({2:N2}s)' -f [int]$ts.TotalMinutes, $ts.Seconds, $Seconds)
    }
    return ('{0:N2}s' -f $Seconds)
}

function Get-C2CMeanStdStats([string] $LogFilePath) {
    if (-not (Test-Path -LiteralPath $LogFilePath -PathType Leaf)) {
        return @()
    }
    $allLines = Get-Content -LiteralPath $LogFilePath -ErrorAction SilentlyContinue
    if ($null -eq $allLines) {
        return @()
    }

    $stats = @()
    foreach ($line in $allLines) {
        if ($line -match 'Mean distance\s*=\s*([-\d.eE+]+)\s*/\s*std deviation\s*=\s*([-\d.eE+]+)') {
            $stats += [pscustomobject]@{
                Mean = $matches[1]
                Std  = $matches[2]
                Raw  = $line
            }
        }
    }
    return @($stats)
}

function Remove-IfExists([string] $Path) {
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    }
}

function Get-PercentileValue {
    param(
        [double[]] $SortedValues,
        [double] $Percent
    )
    if ($null -eq $SortedValues -or $SortedValues.Count -eq 0) {
        return [double]::NaN
    }
    if ($Percent -le 0) { return $SortedValues[0] }
    if ($Percent -ge 100) { return $SortedValues[$SortedValues.Count - 1] }
    if ($SortedValues.Count -eq 1) { return $SortedValues[0] }

    # Linear interpolation percentile:
    # h = (n - 1) * p, nội suy giữa floor(h) và ceil(h).
    $h = ($Percent / 100.0) * ($SortedValues.Count - 1)
    $lower = [int][Math]::Floor($h)
    $upper = [int][Math]::Ceiling($h)
    if ($lower -eq $upper) {
        return $SortedValues[$lower]
    }
    $weight = $h - $lower
    return $SortedValues[$lower] + ($weight * ($SortedValues[$upper] - $SortedValues[$lower]))
}

function Get-PostIcpDistanceMetrics {
    param(
        [string] $AscPath,
        [double] $ThresholdMm
    )
    if (-not (Test-Path -LiteralPath $AscPath -PathType Leaf)) {
        throw "Không tìm thấy file ASCII sau bước 6 để tính metrics: $AscPath"
    }

    $reader = [System.IO.StreamReader]::new($AscPath)
    try {
        $values = New-Object System.Collections.Generic.List[double]
        $lineNo = 0
        $distanceIndex = -1
        $hasHeader = $false
        $headerTokens = @()
        $firstDataTokenCount = 0

        while (-not $reader.EndOfStream) {
            $line = $reader.ReadLine()
            $lineNo++
            if ([string]::IsNullOrWhiteSpace($line)) { continue }

            $tokens = @($line.Trim() -split '\s+')
            if ($tokens.Count -eq 0) { continue }

            $probe = 0.0
            $isDataRow = [double]::TryParse($tokens[0], [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$probe)

            if (-not $isDataRow) {
                if (-not $hasHeader) {
                    $hasHeader = $true
                    $headerTokens = $tokens
                }
                continue
            }

            if ($distanceIndex -lt 0) {
                $firstDataTokenCount = $tokens.Count
                if ($hasHeader -and $headerTokens.Count -ge $tokens.Count) {
                    for ($i = 0; $i -lt $headerTokens.Count; $i++) {
                        if ($headerTokens[$i] -match '(?i)c2c|dist') {
                            $distanceIndex = $i
                            break
                        }
                    }
                }
                if ($distanceIndex -lt 0 -or $distanceIndex -ge $tokens.Count) {
                    # fallback an toàn: scalar cuối thường là C2C distance
                    $distanceIndex = $tokens.Count - 1
                }
            }

            if ($tokens.Count -le $distanceIndex) { continue }
            $v = 0.0
            if ([double]::TryParse($tokens[$distanceIndex], [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) {
                if (-not [double]::IsNaN($v) -and -not [double]::IsInfinity($v)) {
                    [void]$values.Add([Math]::Abs($v))
                }
            }
        }
    } finally {
        $reader.Close()
    }

    if ($values.Count -eq 0) {
        throw "Không đọc được scalar distance hợp lệ từ file: $AscPath"
    }

    $sorted = $values.ToArray()
    [Array]::Sort($sorted)
    $passCount = ($sorted | Where-Object { $_ -le $ThresholdMm }).Count
    $ratioPass = if ($sorted.Count -gt 0) { ($passCount * 100.0) / $sorted.Count } else { 0.0 }

    return [pscustomobject]@{
        SampleCount           = $sorted.Count
        ThresholdMm           = $ThresholdMm
        PassCount             = $passCount
        PassRatioPercent      = [Math]::Round($ratioPass, 4)
        MedianMm              = [Math]::Round((Get-PercentileValue -SortedValues $sorted -Percent 50), 6)
        P90Mm                 = [Math]::Round((Get-PercentileValue -SortedValues $sorted -Percent 90), 6)
        P95Mm                 = [Math]::Round((Get-PercentileValue -SortedValues $sorted -Percent 95), 6)
        DistanceColumnIndex   = $distanceIndex
        SourceAsc             = $AscPath
    }
}

Test-FileExists $ReferenceCloudPath "Reference (A)"
Test-FileExists $ComparedCsvPath "Compared CSV (B)"
if (-not (Test-Path -LiteralPath $CloudCompareExe -PathType Leaf)) {
    throw "Không tìm thấy CloudCompare.exe: $CloudCompareExe (chỉnh -CloudCompareExe)."
}

New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null

$ReferenceCloudPath = (Resolve-Path -LiteralPath $ReferenceCloudPath).Path
$ComparedCsvPath = (Resolve-Path -LiteralPath $ComparedCsvPath).Path

$phase1LogFile = Join-Path $WorkDir "CloudCompare_phase1.log"
$phase2LogFile = Join-Path $WorkDir "CloudCompare_phase2.log"
$logFile = $phase1LogFile
$bOrigBin = Join-Path $WorkDir "B_orig.bin"
$cFilteredBin = Join-Path $WorkDir "C_filtered_0_${FilterDistanceMaxMm}.bin"
$distPreIcp = Join-Path $WorkDir "C2C_C_vs_A_before_ICP.bin"
$distPreIcpRefA = Join-Path $WorkDir "C2C_C_vs_A_before_ICP_ref_A.bin"
$distPostIcp = Join-Path $WorkDir "C2C_C_vs_A_after_ICP.bin"
$distPostIcpRefA = Join-Path $WorkDir "C2C_C_vs_A_after_ICP_ref_A.bin"
$distPostIcpAsc = Join-Path $WorkDir "C2C_C_vs_A_after_ICP.asc"
$postIcpMetricsPath = Join-Path $WorkDir "PostICP_DistanceMetrics.txt"
$acceptanceReport = Join-Path $WorkDir "AcceptanceReport.txt"
$bAlignedOut = if (-not [string]::IsNullOrWhiteSpace($GuiPreviewComparedOutput)) { $GuiPreviewComparedOutput } else { Join-Path $WorkDir "B_after_ICP_transform.bin" }

$openRefCmd = if ($ReferenceIsCsv) {
    "-O -SKIP $CsvSkipLines -GLOBAL_SHIFT FIRST `"$ReferenceCloudPath`""
} else {
    "-O -GLOBAL_SHIFT FIRST `"$ReferenceCloudPath`""
}

# Lần load A đầu tiên (chỉ để cố định Global Shift origin theo A — khớp với GUI khi user mở A trước).
# Sau đó POP_CLOUDS để xóa A, mọi load tiếp theo dùng GLOBAL_SHIFT FIRST sẽ tái sử dụng shift của A.
$openRefAutoCmd = if ($ReferenceIsCsv) {
    "-O -SKIP $CsvSkipLines -GLOBAL_SHIFT AUTO `"$ReferenceCloudPath`""
} else {
    "-O -GLOBAL_SHIFT AUTO `"$ReferenceCloudPath`""
}

# Ghi lại thời điểm trước chạy để lọc file matrix mới (nếu cần)
$beforeRun = Get-Date

# Đo wall-clock tổng pipeline + từng phase. Bổ sung số liệu "CC processed" từ log để
# tách biệt thời gian thực thi CloudCompare và overhead PowerShell.
$swTotal = [System.Diagnostics.Stopwatch]::StartNew()

# Giai đoạn 1: chạy tới ICP; ma trận chỉ biết đường dẫn sau khi CC ghi file.
# -NO_TIMESTAMP: wiki — tránh hậu tố thời gian trên tên file output (gồm ma trận ICP).
# COMMAND_FILE: https://www.cloudcompare.org/doc/wiki/index.php/Command_line_mode
$phase1CmdFile = Join-Path $WorkDir "cc_commands_phase1.txt"
$phase2CmdFile = Join-Path $WorkDir "cc_commands_phase2.txt"
$phaseMetricsCmdFile = Join-Path $WorkDir "cc_commands_metrics.txt"
$phase1Lines = @(
    "-VERBOSITY $Verbosity",
    "-AUTO_SAVE OFF",
    "-NO_TIMESTAMP",
    "-LOG_FILE `"$phase1LogFile`"",
    # Bước 0 (prep): nạp A trước với AUTO để khoá Global Shift origin theo A,
    # khớp đúng với hành vi GUI khi user mở A trước rồi mới đến B.
    $openRefAutoCmd,
    "-POP_CLOUDS",
    # Từ đây mọi load đều dùng GLOBAL_SHIFT FIRST -> tái sử dụng shift của A.
    "-O -SKIP $CsvSkipLines -GLOBAL_SHIFT FIRST `"$ComparedCsvPath`"",
    "-SAVE_CLOUDS FILE `"$bOrigBin`"",
    $openRefCmd,
    "-C2C_DIST",
    "-POP_CLOUDS",
    "-SET_ACTIVE_SF LAST",
    "-FILTER_SF 0 $FilterDistanceMaxMm",
    "-SAVE_CLOUDS FILE `"$cFilteredBin`"",
    $openRefCmd,
    "-C2C_DIST",
    "-SAVE_CLOUDS FILE `"$distPreIcp $distPreIcpRefA`"",
    # ICP options khớp GUI defaults: random sampling 50000, RMS diff 1e-5, rotation tự do XYZ.
    # Mặc định CLI là 20000 sampling + 1e-6 -> cho kết quả khác GUI.
    # -MAX_TCOUNT: chỉ được hỗ trợ trên build CC mới (đã có trong master; v2.14.beta một số build có/không).
    # Nếu CC không nhận, sẽ log "unknown command line option" -> set IcpMaxThreadCount=0 để tắt.
    $(if ($IcpMaxThreadCount -gt 0) {
        "-ICP -OVERLAP $IcpFinalOverlapPercent -RANDOM_SAMPLING_LIMIT 50000 -MIN_ERROR_DIFF 1e-5 -ROT XYZ -MAX_TCOUNT $IcpMaxThreadCount"
    } else {
        "-ICP -OVERLAP $IcpFinalOverlapPercent -RANDOM_SAMPLING_LIMIT 50000 -MIN_ERROR_DIFF 1e-5 -ROT XYZ"
    }),
    "-C2C_DIST",
    "-SAVE_CLOUDS FILE `"$distPostIcp $distPostIcpRefA`""
)
Set-Content -LiteralPath $phase1CmdFile -Value $phase1Lines -Encoding UTF8

Write-Host "Chạy CloudCompare (phase 1: tới sau C2C sau ICP)..."
@(
    $phase1LogFile,
    $phase2LogFile,
    $bOrigBin,
    $cFilteredBin,
    $distPreIcp,
    $distPreIcpRefA,
    $distPostIcp,
    $distPostIcpRefA,
    $distPostIcpAsc,
    $postIcpMetricsPath,
    $bAlignedOut,
    $acceptanceReport
) | ForEach-Object { Remove-IfExists -Path $_ }
$swPhase1 = [System.Diagnostics.Stopwatch]::StartNew()
try {
    Invoke-CloudCompareCommandFile -ExePath $CloudCompareExe -CommandFilePath $phase1CmdFile -PhaseLabel "phase 1" -SilentMode $UseSilentCli
} finally {
    $swPhase1.Stop()
    Write-CloudCompareLogDelta -LogFilePath $phase1LogFile
}
Write-Host ("Phase 1 wall-clock: {0}" -f (Format-Duration -Seconds $swPhase1.Elapsed.TotalSeconds))

$searchRoots = Get-SearchRootsForIcpMatrix -WorkDir $WorkDir -CsvPath $ComparedCsvPath -RefPath $ReferenceCloudPath
$matrixFile = Find-IcpRegistrationMatrixFile -SearchRoots $searchRoots -NewerThan $beforeRun.AddSeconds(-2)
if (-not $matrixFile) {
    throw "Không tìm thấy file ma trận ICP (*REGISTRATION_MATRIX*.txt) trong: $($searchRoots -join '; '). Xem log: $logFile"
}

$matrixPath = $matrixFile.FullName
Write-Host "Đã tìm thấy ma trận ICP: $matrixPath"

# Metrics ngay sau bước 6: ratio <= 50mm, median, P90, P95 trên C (đã transform) vs A
$phaseMetricsLogFile = Join-Path $WorkDir "CloudCompare_metrics.log"
Remove-IfExists -Path $phaseMetricsLogFile
$metricsLines = @(
    "-VERBOSITY $Verbosity",
    "-AUTO_SAVE OFF",
    "-NO_TIMESTAMP",
    "-LOG_FILE `"$phaseMetricsLogFile`"",
    "-C_EXPORT_FMT ASC -PREC 12 -SEP SPACE -ADD_HEADER",
    "-O `"$distPostIcp`"",
    "-SAVE_CLOUDS FILE `"$distPostIcpAsc`""
)
Set-Content -LiteralPath $phaseMetricsCmdFile -Value $metricsLines -Encoding UTF8
Write-Host "Trích xuất dữ liệu bước 6 để tính metrics hậu ICP..."
$swMetrics = [System.Diagnostics.Stopwatch]::StartNew()
try {
    Invoke-CloudCompareCommandFile -ExePath $CloudCompareExe -CommandFilePath $phaseMetricsCmdFile -PhaseLabel "metrics sau bước 6" -SilentMode $UseSilentCli
} finally {
    $swMetrics.Stop()
    Write-CloudCompareLogDelta -LogFilePath $phaseMetricsLogFile
}
Write-Host ("Metrics export wall-clock: {0}" -f (Format-Duration -Seconds $swMetrics.Elapsed.TotalSeconds))

$postIcpMetrics = Get-PostIcpDistanceMetrics -AscPath $distPostIcpAsc -ThresholdMm $PostIcpPassThresholdMm
$metricsText = @()
$metricsText += "=== Metrics sau bước 6: C(da transform) vs A ==="
$metricsText += "SampleCount=$($postIcpMetrics.SampleCount)"
$metricsText += "ThresholdMm=$($postIcpMetrics.ThresholdMm)"
$metricsText += "PassCount(<=Threshold)=$($postIcpMetrics.PassCount)"
$metricsText += "PassRatioPercent(<=Threshold)=$($postIcpMetrics.PassRatioPercent)"
$metricsText += "MedianMm=$($postIcpMetrics.MedianMm)"
$metricsText += "P90Mm=$($postIcpMetrics.P90Mm)"
$metricsText += "P95Mm=$($postIcpMetrics.P95Mm)"
$metricsText += "DistanceColumnIndex=$($postIcpMetrics.DistanceColumnIndex)"
$metricsText += "SourceAsc=$($postIcpMetrics.SourceAsc)"
Set-Content -LiteralPath $postIcpMetricsPath -Value ($metricsText -join "`r`n") -Encoding UTF8

# Phase 2: APPLY_TRANS + export B đã căn
$phase2Lines = @(
    "-VERBOSITY $Verbosity",
    "-AUTO_SAVE OFF",
    "-NO_TIMESTAMP",
    "-LOG_FILE `"$phase2LogFile`"",
    "-O `"$bOrigBin`"",
    "-APPLY_TRANS `"$matrixPath`"",
    "-SAVE_CLOUDS FILE `"$bAlignedOut`""
)
Set-Content -LiteralPath $phase2CmdFile -Value $phase2Lines -Encoding UTF8

Write-Host "Chạy CloudCompare (phase 2: APPLY_TRANS lên toàn bộ B)..."
$swPhase2 = [System.Diagnostics.Stopwatch]::StartNew()
try {
    Invoke-CloudCompareCommandFile -ExePath $CloudCompareExe -CommandFilePath $phase2CmdFile -PhaseLabel "phase 2" -SilentMode $UseSilentCli
} finally {
    $swPhase2.Stop()
    Write-CloudCompareLogDelta -LogFilePath $phase2LogFile
}
Write-Host ("Phase 2 wall-clock: {0}" -f (Format-Duration -Seconds $swPhase2.Elapsed.TotalSeconds))

# Dừng wall-clock tổng trước khi build report (KHÔNG bao gồm bước launch GUI tuỳ chọn).
$swTotal.Stop()
$ccProcPhase1   = Get-CloudCompareProcessedSeconds -LogFilePath $phase1LogFile
$ccProcMetrics  = Get-CloudCompareProcessedSeconds -LogFilePath $phaseMetricsLogFile
$ccProcPhase2   = Get-CloudCompareProcessedSeconds -LogFilePath $phase2LogFile
$ccProcTotal    = 0.0
$ccProcAnyValid = $false
foreach ($v in @($ccProcPhase1, $ccProcMetrics, $ccProcPhase2)) {
    if (-not [double]::IsNaN($v)) { $ccProcTotal += $v; $ccProcAnyValid = $true }
}

Write-Host ("Tong wall-clock pipeline: {0}" -f (Format-Duration -Seconds $swTotal.Elapsed.TotalSeconds))

# Báo cáo nghiệm thu (bước 9)
$matrixText = Get-Content -LiteralPath $matrixPath -Raw -ErrorAction SilentlyContinue
$globalShiftLines = @(Get-GlobalShiftLogLines -LogFilePath $phase1LogFile)
$c2cStats = @(Get-C2CMeanStdStats -LogFilePath $phase1LogFile)

$report = @()
$report += "=== Báo cáo nghiệm thu (CloudCompare CLI) ==="
$report += "Thời gian: $(Get-Date -Format 'o')"
$report += "Reference (A): $ReferenceCloudPath"
$report += "Compared CSV (B): $ComparedCsvPath"
$report += "Cloud C (sau FILTER_SF): $cFilteredBin"
$report += ""
$report += "--- Global shift (bước 1) ---"
if ($globalShiftLines.Length -gt 0) {
    $report += ($globalShiftLines -join "`r`n")
} else {
    $report += "(Không trích xuất được dòng Global Shift từ log. Xem trực tiếp: $phase1LogFile)"
}
$report += ""
$report += "--- Thống kê C2C (mean/std) ---"
if ($c2cStats.Length -ge 1) {
    $report += "Bước 2 (B vs A): mean=$($c2cStats[0].Mean), std=$($c2cStats[0].Std)"
}
if ($c2cStats.Length -ge 2) {
    $report += "Bước 4 (C vs A trước ICP): mean=$($c2cStats[1].Mean), std=$($c2cStats[1].Std)"
}
if ($c2cStats.Length -ge 3) {
    $report += "Bước 6 (C vs A sau ICP): mean=$($c2cStats[2].Mean), std=$($c2cStats[2].Std)"
}
if ($c2cStats.Length -eq 0) {
    $report += "(Không trích xuất được thống kê Mean/Std từ phase 1 log: $phase1LogFile)"
}
$report += ""
$report += "--- Ma trận chuyển đổi ICP (bước 5) ---"
$report += "File: $matrixPath"
$report += $matrixText
$report += ""
$report += "--- File khoảng cách C vs A trước ICP (bước 4): ---"
$report += $distPreIcp
$report += "(tham chiếu cloud A đi kèm: $distPreIcpRefA)"
$report += ""
$report += "--- File khoảng cách C vs A sau ICP (bước 6): ---"
$report += $distPostIcp
$report += "(tham chiếu cloud A đi kèm: $distPostIcpRefA)"
$report += "ASCII dùng để tính metrics: $distPostIcpAsc"
$report += ""
$report += "--- Metrics sau bước 6 (C đã transform vs A) ---"
$report += "Ty le diem co sai lech <= $PostIcpPassThresholdMm mm: $($postIcpMetrics.PassRatioPercent)% ($($postIcpMetrics.PassCount)/$($postIcpMetrics.SampleCount))"
$report += "Median: $($postIcpMetrics.MedianMm) mm"
$report += "P90: $($postIcpMetrics.P90Mm) mm"
$report += "P95: $($postIcpMetrics.P95Mm) mm"
$report += "File metrics chi tiet: $postIcpMetricsPath"
$report += ""
$report += "--- Thời gian chạy pipeline ---"
$report += "Phase 1 (load + C2C + filter + ICP + C2C):       wall-clock $(Format-Duration -Seconds $swPhase1.Elapsed.TotalSeconds) | CC processed $(Format-Duration -Seconds $ccProcPhase1)"
$report += "Metrics export (BIN -> ASC bước 6):              wall-clock $(Format-Duration -Seconds $swMetrics.Elapsed.TotalSeconds) | CC processed $(Format-Duration -Seconds $ccProcMetrics)"
$report += "Phase 2 (APPLY_TRANS lên B):                     wall-clock $(Format-Duration -Seconds $swPhase2.Elapsed.TotalSeconds) | CC processed $(Format-Duration -Seconds $ccProcPhase2)"
if ($ccProcAnyValid) {
    $report += "Tổng CC processed (phase1 + metrics + phase2):   $(Format-Duration -Seconds $ccProcTotal)"
}
$report += "Tổng wall-clock pipeline (không tính launch GUI): $(Format-Duration -Seconds $swTotal.Elapsed.TotalSeconds)"
$report += "Ghi chú: wall-clock = thời gian từ PowerShell (bao gồm cả khởi động CC + plugin load); CC processed = dòng 'Processed finished in ...' do CloudCompare in ra (chỉ phần xử lý lệnh)."
$report += ""
$report += "--- B đã áp dụng cùng ma trận (bước 7): ---"
$report += $bAlignedOut
$report += ""
$report += "Ghi chú: Thống kê SF (min/max/mean) mở nhanh bằng GUI hoặc lệnh CLI bổ sung nếu cần."

Set-Content -LiteralPath $acceptanceReport -Value ($report -join "`r`n") -Encoding UTF8
Write-Host "Xong. Báo cáo: $acceptanceReport"

if ($doLaunchGui) {
    Write-Host "Mở GUI xem A và B đã căn (tùy chọn)..."
    & $CloudCompareExe $ReferenceCloudPath $bAlignedOut
}
