tôi muốn chuyển workflow này thành CloudCompare command line, sử dụng trong cloudcompare cli. bạn hãy giúp tôi viết powershell script. tôi sử dụng windows.
fetch guide này: https://www.cloudcompare.org/doc/wiki/index.php/Command_line_mode . cần tuân thủ nghiêm ngặt guide.
workflow:

Bước 1: import 2 file csv. skip line 1. Transform coordinates. sử dụng mode auto của cloudcompare. đơn vị của csv đang là mm.
lưu trữ global shift.

Bước 2:
lưu ý: cần nhất quán ‘Point cloud sử dụng làm reference’ trong toàn bộ các bước.
Tổng quát, gọi point cloud được sử dụng làm reference là A, point cloud được biến đổi là B.
tính Cloud/Cloud Dist giữa cloud B và cloud A. sử dụng params mặc định.

Bước 3: Chọn point cloud B, Edit > Scalar fields > Filter By Value.
Range: 0 - 100 mm.
Export. Gọi point cloud đã extract là C.

Bước 4: Chọn Point Cloud C và Point Cloud A, tính Cloud/Cloud Dist giữa Cloud C và Cloud A (cloud A là reference).
Sử dụng params mặc định.
Lưu lại kết quả tính toán để so sánh và đối chiếu.

Bước 5: Chọn C và Point Cloud A, Fine registration (ICP).
Chọn point cloud A làm reference.
Final overlap: 50%.
Còn lại sử dụng params mặc định
Lưu lại transformation matrix.

Bước 6: chọn point cloud C và point cloud A. tính Cloud/Cloud Dist giữa cloud C (đã transform) và cloud A. (cloud A là reference)
Sử dụng params mặc định.
Lưu lại kết quả.

Bước 7: Chọn Point Cloud B > apply transformation > sử dụng matrix ở bước 5.

Bước 8 (optional): hiển thị kết quả registration cho người dùng (point cloud A và point Cloud B).

Bước 9: xuất kết quả nghiệm thu
Hiển thị transformation matrix ở bước 5.
Hiển thị kết quả tính toán distance ở bước 4 (trước registration).
Hiển thị kết quả tính toán distance ở bước 6 (sau registration).
Hiển thị global shift ở bước 1.