# Huong dan chay nhanh `Run-CloudCompareCalibration.ps1`

## 1) Chuan bi

- Cai `CloudCompare` (ban CLI hoat dong duoc).
- Co 2 file CSV point cloud:
  - `A` = reference
  - `B` = compared
- Kiem tra config tai: `scripts/CloudCompareCalibration.config.psd1`

## 2) Cau hinh toi thieu

Sua cac key quan trong trong `CloudCompareCalibration.config.psd1`:

- `ReferenceCloudPath`: duong dan cloud A
- `ComparedCsvPath`: duong dan cloud B
- `CloudCompareExe`: duong dan `CloudCompare.exe`
- `WorkDir`: thu muc output
- `CsvSkipLines`: so dong header can bo qua (thuong = 1)
- `FilterDistanceMaxMm`: nguong filter SF (thuong = 100)
- `IcpFinalOverlapPercent`: overlap cho ICP (thuong = 50)
- `PostIcpPassThresholdMm`: nguong danh gia pass sau ICP (thuong = 50)

## 3) Cach chay

Tai root project:

```powershell
.\calibrate.ps1
```

Hoac goi truc tiep script:

```powershell
.\scripts\Run-CloudCompareCalibration.ps1
```

## 4) Ket qua dau ra

Trong `WorkDir` se co cac file chinh:

- `C2C_C_vs_A_before_ICP.bin`: ket qua khoang cach truoc ICP
- `C2C_C_vs_A_after_ICP.bin`: ket qua khoang cach sau ICP
- `*_REGISTRATION_MATRIX.txt`: ma tran ICP
- `B_after_ICP_transform.bin`: cloud B sau apply matrix
- `PostICP_DistanceMetrics.txt`: metrics sau buoc 6 (`<= threshold`, median, P90, P95)
- `AcceptanceReport.txt`: bao cao tong hop nghiem thu

## 5) Luu y nhanh

- Neu file A khong phai CSV, dat `ReferenceIsCsv = $false`.
- Neu console dung lau sau buoc 6: script dang tinh metrics tren file lon (khong phai crash).
- Neu CloudCompare doi popup: giu `UseSilentCli = $true` va dam bao output cu duoc don dep.

