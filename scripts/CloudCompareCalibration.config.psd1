@{
    # Chinh duong dan tai day (1 cho). Chu y: file .psd1 dung UTF-8 BOM neu co ky tu dac biet.
    ReferenceCloudPath       = 'D:\PROJECT-SMILE\test-app-calibrate\phai-3s.csv'
    ComparedCsvPath          = 'D:\PROJECT-SMILE\test-app-calibrate\trai-3s.csv'
    CloudCompareExe          = 'C:\Users\acquy\Downloads\CloudCompare_v2.14.beta_bin_x64\CloudCompare_v2.14.beta_bin_x64\CloudCompare.exe'
    WorkDir                  = 'D:\PROJECT-SMILE\test-app-calibrate\test-output'

    CsvSkipLines             = 1
    FilterDistanceMaxMm      = 100
    IcpFinalOverlapPercent   = 50
    # 0 = khong truyen -MAX_TCOUNT (CC tu chon -> thuong chay single thread, nhanh nhat voi
    #     dataset ~50k sampling vi tranh OpenMP overhead).
    # > 0 = ep CC dung so thread nay cho ICP (chi v2.14.beta+ build moi nhan).
    # Da test tren may: single ~11s/RMS 23.32; MT 10 ~14.6s/RMS 23.16. Single nhanh hon
    # nhung RMS hoi cao hon ~0.16 mm (van trong noise ICP).
    IcpMaxThreadCount        = 0
    PostIcpPassThresholdMm   = 50
    Verbosity                = 1

    LaunchGuiPreview         = $true
    # De trong neu dung ten mac dinh B_after_ICP_transform.bin trong WorkDirs
    GuiPreviewComparedOutput = ''
}
