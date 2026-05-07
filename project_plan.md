---

# 🧭 Lidar Registration Tool — Technical Plan (v1.0)

## 1. Mục tiêu hệ thống

## Goal
Dựng một testbed registration 2 point cloud trong CloudCompare, ưu tiên tốc độ thử nghiệm thuật toán hơn tối ưu production.

## Tasks
- [ ] Nạp được 2 point cloud từ `.csv`  
  Verify: chọn được 2 cloud và đọc được số điểm.
- [ ] Chạy registration để align cloud B vào hệ cloud A  
  Verify: trả được `T_b_to_a` hợp lệ.
- [ ] Hiển thị kết quả trực quan trong CloudCompare  
  Verify: có cloud sau transform và (nếu bật) merged cloud.
- [ ] Export transform + thông số liên quan  
  Verify: tạo `output/result.json` đúng schema.

## Done when
- [ ] Đây là registration tool, không phải calibration system.
- [ ] Transform không bắt buộc mang ý nghĩa extrinsic vật lý cố định.
- [ ] Chạy lại trên dataset khác có thể cho kết quả khác nhưng vẫn đúng convention.

---

## 2. Nhu cầu người dùng

## Goal
Đảm bảo workflow của developer/engineer ngắn, lặp nhanh, dễ so sánh giữa các thuật toán.

## Tasks
- [ ] Chuẩn hóa luồng thao tác người dùng: mở app -> load A/B -> chạy plugin -> xem kết quả -> export  
  Verify: walkthrough hoàn chỉnh chạy được với dataset mẫu.
- [ ] Hiển thị đủ thông tin để debug: matrix 4x4, 6DoF, metrics  
  Verify: sau mỗi lần run có thể đọc đủ thông số cốt lõi.
- [ ] Tối ưu cho việc đổi thuật toán liên tục  
  Verify: đổi `algorithm_name` không cần sửa plugin UI.
- [ ] Giữ scope tối giản: không thêm UI extrinsic tay, không batch, không real-time  
  Verify: backlog không chứa các hạng mục ngoài scope.

## Done when
- [ ] Người dùng có thể hoàn thành 1 vòng test thuật toán trong vài phút.
- [ ] Kết quả của các lần chạy có thể đối chiếu được bằng log + JSON export.

---

## 3. Hướng triển khai tổng quan

## Goal
Tách kiến trúc theo lớp để thay thuật toán nhanh mà không phá plugin host.

## Architecture

```text
CloudCompare
  -> Plugin (.dll)
  -> Registration Engine
  -> Algorithm Implementation
```

## Tasks
- [ ] Khóa trách nhiệm từng lớp: UI/scene ở CloudCompare, bridge ở Plugin, logic ở Engine/Algorithm  
  Verify: không có code thuật toán nằm trong plugin.
- [ ] Giữ engine độc lập với CloudCompare/Qt  
  Verify: build/test engine được ngoài môi trường plugin.
- [ ] Định nghĩa API gọi giữa plugin và engine rõ ràng qua `RegistrationRequest/Result`  
  Verify: plugin không truy cập trực tiếp internals của thuật toán.

## Done when
- [ ] Có thể thay implementation thuật toán mà không đổi contract plugin.
- [ ] Có thể test engine độc lập bằng unit test.

---

## 4. Cấu trúc dự án tổng quan

```
project_root/
│
├── app/
│   └── cloudcompare_plugin/
│       ├── PluginMain.cpp
│       ├── PluginInterface.h
│       └── CMakeLists.txt
│
├── engine/
│   ├── core/
│   │   ├── RegistrationEngine.h
│   │   ├── RegistrationEngine.cpp
│   │   └── DataTypes.h
│   │
│   └── algorithms/
│       ├── AlgorithmBase.h
│       ├── AlgorithmICP.cpp
│       ├── AlgorithmCustom.cpp
│       └── ...
│
├── config/
│   └── algorithm_config.yaml
│
├── output/
│   └── (result files)
│
└── docs/
    └── this_plan.md
```

---

## 5. Hợp đồng dữ liệu (Data Contract)

### 5.1 Input: Point Cloud

```cpp
struct PointXYZRGB
{
    double x, y, z;
    uint8_t r, g, b;
};
```

```cpp
struct CloudData
{
    std::vector<PointXYZRGB> points;

    std::string source_file;
    size_t point_count;
};
```

---

### 5.2 Request gửi vào Engine

```cpp
struct RegistrationRequest
{
    CloudData cloud_a;
    CloudData cloud_b;

    std::string algorithm_name;
    std::string config_path;     // optional
};
```

---

### 5.3 Output từ Engine

```cpp
struct Pose6D
{
    double tx, ty, tz;
    double roll, pitch, yaw;   // degree
};
```

```cpp
struct RegistrationResult
{
    bool success;
    std::string message;

    double T[4][4];            // transform B → A
    Pose6D pose;

    CloudData transformed_b;   // optional
    CloudData merged_cloud;    // optional

    Metrics metrics;
};
```

```cpp
struct Metrics
{
    double rmse;
    double fitness;
    double runtime_ms;
};
```

---

## 6. Quy ước hệ tọa độ (bắt buộc)

* Transform: **B → A**
* Hệ tọa độ: right-handed
* Đơn vị:

  * tọa độ: **meter**
  * góc: **degree**
* Thứ tự Euler:

  * `roll (X), pitch (Y), yaw (Z)`

---

## 7. Dữ liệu CSV đầu vào

### Format khuyến nghị

```
x,y,z,r,g,b
```

### Nếu hiện tại khác format

Phải normalize về format trên trước khi đưa vào engine.

---

## 8. Luồng xử lý chi tiết

## Goal
Khóa một đường xử lý duy nhất từ input đến output để debug nhanh và không nhập nhằng convention.

## Tasks
- [ ] Load 2 file `.csv` và chọn đúng 2 entity trong CloudCompare  
  Verify: entity type hợp lệ và số điểm > 0.
- [ ] Convert dữ liệu sang `CloudData` trước khi gọi engine  
  Verify: `point_count` và `source_file` được điền đúng.
- [ ] Gọi engine bằng request chuẩn  
  Verify: `engine.run(req)` trả `RegistrationResult` hợp lệ.
- [ ] Khi `success=true`, apply transform lên cloud B, tạo merged cloud (nếu cần), inject vào scene  
  Verify: DB tree có entity output mới và viewer refresh.
- [ ] Hiển thị đầy đủ matrix, pose, metrics  
  Verify: log/UI có đủ 4x4 + `tx,ty,tz,roll,pitch,yaw`.
- [ ] Export kết quả ra `output/result.json`  
  Verify: file tồn tại và parse JSON thành công.

## Done when
- [ ] Một lần chạy đi hết pipeline mà không crash.
- [ ] Người dùng có thể đối chiếu kết quả bằng cả viewer và JSON.

---

## 9. Format file output

```json
{
  "success": true,
  "transform_b_to_a": [[...],[...],[...],[...]],
  "pose": {
    "tx": 0.0,
    "ty": 0.0,
    "tz": 0.0,
    "roll_deg": 0.0,
    "pitch_deg": 0.0,
    "yaw_deg": 0.0
  },
  "metrics": {
    "rmse": 0.0,
    "fitness": 0.0,
    "runtime_ms": 0.0
  },
  "input": {
    "cloud_a": "...",
    "cloud_b": "..."
  },
  "algorithm": {
    "name": "...",
    "config": "..."
  }
}
```

---

## 10. Lộ trình phát triển theo trình tự chuẩn

## Goal
Sắp thứ tự triển khai đúng phụ thuộc kỹ thuật: nền tảng build -> khóa convention -> pipeline -> thuật toán -> ổn định.

## Phase 10.1 — Khóa môi trường build (liên kết Phase 14.1, 14.2)

- [ ] Chốt toolchain trùng CloudCompare (MSVC, Qt, x64)  
  Verify: build fingerprint được ghi rõ.
- [ ] Build CloudCompare baseline chạy được  
  Verify: mở GUI và load sample cloud thành công.

## Phase 10.2 — Khởi tạo plugin host (liên kết Phase 14.3, 14.4)

- [ ] Tạo plugin từ `qDummyPlugin`, đổi tên target/menu  
  Verify: plugin xuất hiện trong menu/plugin list.
- [ ] Deploy `.dll` và trigger được action plugin  
  Verify: không crash tại entry point.

## Phase 10.3 — Khóa quy ước ma trận ở data contract (liên kết Phase 15.1)

- [ ] Chốt `T_b_to_a`, `p_a = T * p_b`, Euler order ngay tại contract  
  Verify: `Pose6D` và `RegistrationResult::T` có comment convention rõ.
- [ ] Chốt block "single source of truth" trong plan  
  Verify: team đọc một chỗ là hiểu toàn bộ quy ước.

## Phase 10.4 — Dựng pipeline plugin -> engine (liên kết Phase 14.5, 10.2 cũ)

- [ ] Convert `ccPointCloud` -> `CloudData` và gọi `engine.run(req)` bằng mock  
  Verify: nhận `success=true` + identity transform.
- [ ] Trả `RegistrationResult` đầy đủ về plugin  
  Verify: có `T`, `pose`, `message`, `metrics` (nếu có).

## Phase 10.5 — Apply/visualize/export theo convention (liên kết Phase 15.2, 15.3, 15.4)

- [ ] Apply transform lên cloud B theo đúng rule cột  
  Verify: code path dùng `p_a = T_b_to_a * p_b`.
- [ ] Inject cloud kết quả vào scene và refresh viewer  
  Verify: DB tree có entity output mới.
- [ ] Export `output/result.json` đúng hướng `transform_b_to_a`  
  Verify: parse JSON thành công và đọc lại đúng nghĩa.

## Phase 10.6 — Tích hợp thuật toán thật (10.4 cũ)

- [ ] Thay mock bằng thuật toán registration thật trong engine  
  Verify: `algorithm_name` map đúng implementation.
- [ ] Giữ plugin mỏng, thuật toán chỉ nằm trong `engine/algorithms`  
  Verify: plugin không chứa logic tối ưu/solver.

## Phase 10.7 — Hardening và test convention (liên kết 10.6 cũ + Phase 15.5)

- [ ] Chạy trên nhiều dataset, xử lý empty cloud/scale lệch/noise lớn  
  Verify: không crash, trả message rõ ràng.
- [ ] Pass bộ test convention: identity, known transform, inverse  
  Verify: test report pass toàn bộ.

## Phase 10.8 — Verification gate cuối (liên kết Phase 14.6, 15.6)

- [ ] Pipeline `CloudCompare -> Plugin -> Engine -> Export` chạy end-to-end  
  Verify: hoàn tất full flow với dataset đại diện.
- [ ] Viewer, log, JSON nhất quán cùng một transform direction  
  Verify: không còn ambiguity chiều `A/B`.
- [ ] Plugin load ổn định qua nhiều lần restart  
  Verify: không phát sinh crash ngẫu nhiên.

## Done when
- [ ] Toàn bộ checklist Phase 10.1 -> 10.8 được tick.
- [ ] Có thể chạy lại pipeline ổn định trên ít nhất 3 dataset đại diện.

---

## 11. Rủi ro & kiểm soát

## Goal
Phát hiện sớm các lỗi nguy hiểm nhất trước khi đổ thời gian vào tuning thuật toán.

## Tasks
- [ ] Chặn rủi ro sai hệ tọa độ bằng convention tests (Phase 15)  
  Verify: identity/known/inverse đều pass.
- [ ] Giảm copy dữ liệu lớn không cần thiết trong plugin/engine bridge  
  Verify: không có bản sao cloud dư thừa trên hot path.
- [ ] Chuẩn hóa parser/normalizer CSV trước engine  
  Verify: dataset khác format vẫn map về `x,y,z,r,g,b`.
- [ ] Bắt case thuật toán fail (local minimum, overlap thấp) bằng trạng thái + message rõ  
  Verify: khi fail không crash và có thông điệp chẩn đoán.

## Done when
- [ ] Không còn lỗi kiểu "nhìn đúng nhưng sai" lọt qua review.
- [ ] Failures đều có thể tái hiện và debug dựa trên log.

---

## 12. Scope kiểm soát (tránh creep)

## Goal
Giữ sản phẩm đúng mục tiêu testbed registration, không phình thành hệ calibration/sensor platform.

## Không làm trong phiên bản này
- [ ] UI chỉnh extrinsic thủ công  
  Verify: không có form/feature nhập extrinsic.
- [ ] Batch processing  
  Verify: chỉ hỗ trợ xử lý một cặp cloud mỗi lượt.
- [ ] Real-time processing  
  Verify: không có loop streaming/realtime pipeline.
- [ ] Sensor fusion phức tạp  
  Verify: không thêm module fusion ngoài registration.
- [ ] Data synchronization  
  Verify: không thêm logic sync timestamp đa sensor.

## Done when
- [ ] Backlog và code không chứa hạng mục ngoài scope trên.

---

## 13. Tiêu chí hoàn thành tổng thể

## Goal
Định nghĩa rõ khi nào project được coi là "done v1" để tránh kéo dài vô hạn.

## Done when
- [ ] Có pipeline hoàn chỉnh: load -> register -> apply -> visualize -> export.
- [ ] Engine độc lập, plugin mỏng, thay thuật toán không đổi contract.
- [ ] Convention matrix (Phase 15) được tuân thủ và test pass.
- [ ] Plugin chạy ổn định trong CloudCompare với dataset representative.

## Kết luận ngắn
Đây là testbed registration 2 LiDAR với CloudCompare làm host và engine độc lập để thay thuật toán nhanh, debug nhanh, và tránh lock-in.

---

# 🔧 14. Kế hoạch môi trường & tích hợp CloudCompare Plugin

## Goal
Chốt môi trường build đúng ABI với CloudCompare và dựng plugin nền ổn định để nối với engine.

## Phase 14.1 — Toolchain lock (mandatory)

- [ ] Chốt compiler, Qt, kiến trúc build trùng CloudCompare  
  Verify: cấu hình build ghi rõ MSVC version, Qt version, x64.
- [ ] Build mode nhất quán giữa app và plugin  
  Verify: không trộn Debug/Release khi link.
- [ ] Ghi lại "toolchain fingerprint" vào plan hoặc README kỹ thuật  
  Verify: team khác clone vẫn dựng được cùng cấu hình.

## Phase 14.2 — Build CloudCompare baseline

- [ ] Build CloudCompare từ source một lần để sinh libs/headers chuẩn  
  Verify: tạo được binary chạy được.
- [ ] Chạy GUI và load sample cloud  
  Verify: app mở ổn, không lỗi runtime cơ bản.
- [ ] Xác nhận dependency tối thiểu cho plugin: `qCC_db`, `CCCoreLib`, Qt  
  Verify: CMake resolve đủ target cần link.

## Phase 14.3 — Bootstrap plugin from template

- [ ] Tạo plugin mới từ `qDummyPlugin`  
  Verify: thư mục plugin mới build được.
- [ ] Đổi tên class/plugin/menu + CMake target  
  Verify: menu hiển thị đúng tên plugin mới.
- [ ] Build plugin trong cùng solution với CloudCompare  
  Verify: không có unresolved symbol khi link.

## Phase 14.4 — Deploy and smoke test

- [ ] Copy `.dll` vào thư mục plugin của CloudCompare  
  Verify: app nhận plugin lúc khởi động.
- [ ] Trigger plugin từ UI  
  Verify: plugin chạy qua entry point không crash.
- [ ] Skeleton behavior: chọn 2 cloud, log tên + số điểm  
  Verify: log hiển thị đúng object đang chọn.

## Phase 14.5 — Integrate plugin with engine bridge

- [ ] Convert `ccPointCloud*` sang `CloudData`  
  Verify: số điểm và metadata map đúng.
- [ ] Gọi `RegistrationRequest -> engine.run(req)`  
  Verify: nhận `RegistrationResult` hợp lệ từ mock.
- [ ] Apply identity/transform lên cloud B và inject lại scene  
  Verify: có cloud kết quả trong DB tree + viewer refresh.

## Phase 14.6 — Verification gate (last)

- [ ] Plugin load ổn định qua nhiều lần restart  
  Verify: không phát sinh crash ngẫu nhiên khi startup.
- [ ] Pipeline `CloudCompare -> Plugin -> Engine -> Scene` chạy end-to-end  
  Verify: thao tác đầy đủ hoàn tất với ít nhất 1 dataset.
- [ ] Không có lỗi phổ biến còn mở: ABI mismatch, sai type selection, copy thừa lớn  
  Verify: checklist bug cơ bản được đánh dấu pass.

## Done when
- [ ] Toàn bộ checklist Phase 14.1 -> 14.6 được tick.
- [ ] Plugin load ổn định và bridge engine hoạt động end-to-end.

## Ghi chú

- Không tối ưu sớm.
- Không nhúng thuật toán vào plugin.
- Không thay nhiều biến cùng lúc trong một lượt debug.

---

# 15. Kế hoạch triển khai Matrix Convention

## Goal
Khóa cứng quy ước transform để tất cả `Engine`, `Plugin`, `Export` dùng cùng một chuẩn toán học.

## Quy ước chuẩn (single source of truth)

```text
Column vector: p = [x y z 1]^T
Direction: T_b_to_a
Apply rule: p_a = T_b_to_a * p_b
Compose rule: T_total = T2 * T1 (T1 trước, T2 sau)
Euler: R = Rz(yaw) * Ry(pitch) * Rx(roll), degree
```

---

## Phase 15.1 — Lock spec in data contract

- [ ] Cập nhật `Pose6D` comment để chốt unit + Euler order + direction `B -> A`  
  Verify: comment nằm ngay trong struct.
- [ ] Cập nhật `RegistrationResult::T` comment: `T_b_to_a, p_a = T * p_b`  
  Verify: không còn mô tả mơ hồ cho `T`.
- [ ] Thêm 1 đoạn ngắn "Matrix convention source of truth" trong plan  
  Verify: có đúng 5 rule chuẩn như block phía trên.

## Phase 15.2 — Engine mapping rules

- [ ] Chốt duy nhất một hàm convert `Pose6D <-> Matrix4x4` theo chuẩn trên  
  Verify: mọi chỗ gọi đều đi qua cùng API convert.
- [ ] Chặn convention trôi dạt: thuật toán nội bộ khác chuẩn phải convert trước khi trả `RegistrationResult`  
  Verify: có ghi rõ rule trong interface của engine.
- [ ] Viết comment bắt buộc tại chỗ tạo `T_b_to_a`  
  Verify: comment có dòng `p_a = T_b_to_a * p_b`.

## Phase 15.3 — Plugin apply rules

- [ ] Apply transform chỉ lên cloud B bằng `T_b_to_a`  
  Verify: cloud đích là hệ A, không đảo chiều ngầm.
- [ ] Cấm thao tác ngầm `transpose/invert/swap A-B` nếu không có lý do tường minh  
  Verify: code path apply không có bước đổi ma trận âm thầm.
- [ ] Log chuẩn khi apply  
  Verify: log chứa `Applying T_b_to_a to cloud B`.

## Phase 15.4 — Export/import rules

- [ ] JSON chỉ export `T_b_to_a` làm field chính  
  Verify: file output có `transform_b_to_a`.
- [ ] Nếu cần `T_a_to_b`, tạo field riêng và ghi rõ là `inverse(T_b_to_a)`  
  Verify: không ghi đè hoặc đổi tên nhập nhằng.
- [ ] Import đọc lại theo đúng rule `p_a = T * p_b`  
  Verify: round-trip import/export giữ nguyên nghĩa transform.

## Phase 15.5 — Tests convention (mandatory)

- [ ] Test Identity: `T = I`, output cloud giữ nguyên  
  Verify: sai số dưới epsilon đã định nghĩa.
- [ ] Test Known transform: yaw 90 deg + t(1,2,3), so với giá trị tính tay  
  Verify: pass cả rotation sign và translation frame.
- [ ] Test Inverse consistency (khuyến nghị): `inverse(T) * T ~= I`  
  Verify: điểm recover về gần điểm gốc.

## Phase 15.6 — Verification gate (last)

- [ ] Viewer align hợp lý  
  Verify: nhìn đúng trong CloudCompare.
- [ ] Convention tests pass toàn bộ  
  Verify: CI/local test report pass.
- [ ] Export rồi import lại cho kết quả nhất quán  
  Verify: transform sau round-trip không đổi nghĩa.
- [ ] Chỉ qua Phase thuật toán thật khi 3 điều trên đều pass  
  Verify: checklist gate được tick đầy đủ.

## Done when
- [ ] Toàn bộ checklist Phase 15.1 -> 15.6 được tick.
- [ ] Không còn ambiguity về chiều transform, thứ tự nhân, hoặc Euler order.

