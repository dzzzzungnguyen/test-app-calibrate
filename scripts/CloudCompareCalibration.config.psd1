@{
    # Chinh duong dan tai day (1 cho). Chu y: file .psd1 dung UTF-8 BOM neu co ky tu dac biet.
    ReferenceCloudPath       = 'D:\PROJECT-SMILE\test-app-calibrate\phai-10s.csv'
    ComparedCsvPath          = 'D:\PROJECT-SMILE\test-app-calibrate\trai-10s.csv'
    CloudCompareExe          = 'C:\Users\acquy\Downloads\CloudCompare_v2.14.beta_bin_x64\CloudCompare_v2.14.beta_bin_x64\CloudCompare.exe'
    WorkDir                  = 'D:\PROJECT-SMILE\test-app-calibrate\test-output'

    CsvSkipLines             = 1
    FilterDistanceMaxMm      = 100
    IcpFinalOverlapPercent   = 50
    PostIcpPassThresholdMm   = 50
    Verbosity                = 1

    LaunchGuiPreview         = $true
    # De trong neu dung ten mac dinh B_after_ICP_transform.bin trong WorkDir
    GuiPreviewComparedOutput = ''
}
