# EX-01 — ShotDexKit

`EX-01` · `ShotDexKit/` · cập nhật 2026-12-27

**Một câu:** cái gì thuộc framework render dùng chung, cái gì ở lại app.

App, bản Mac và hai target test link framework này. **Không extension nào link nó**: Widget, Share và BackupUpload
không render ảnh qua kit.

## 1. Quy tắc

- **Framework không dùng SwiftUI, không dùng database.** Nó là **lõi render**, không phải cả editor.
- Đưa một kiểu dữ liệu vào framework = phải **mở công khai nó và toàn bộ thành phần bên trong** — đó là giá
  của ranh giới module.
- Kiểu dữ liệu trong framework phải **khai hàm khởi tạo công khai tường minh** (hàm khởi tạo mặc định của
  Swift chỉ dùng được trong cùng module).
- Extension nào sau này render qua kit phải đo lại bộ nhớ trước: trần của extension khoảng 120MB, còn một lớp phủ toàn
  khung của ảnh 48MP đã là ~195MB.

## 2. Framework có gì

| Nhóm | Nội dung |
|---|---|
| Model công thức | công thức sửa ảnh, bộ thông số chỉnh, lớp markup, màu, curve, nét vẽ |
| Render | renderer ảnh và các phần mở rộng của nó, kho ảnh overlay, bộ đọc bản đồ độ sâu, bộ nạp kernel và các file kernel Metal ([FS-16](../02-functional-spec/FS-16-metal-kernels.md)) |
| Toán thuần | mô phỏng film, tone curve, toán màu, đặt chữ, hình học hình vẽ, quy đổi token, raster nét cọ |

**Ở lại app**: màn hình, số đo bố cục, lịch sử Undo.

Hai chỗ đã phải **gỡ phụ thuộc ngược** để framework đứng một mình:

- Hằng số quy đổi độ mềm của nét cọ chuyển **từ lớp bố cục vào framework** — renderer mới là bên phải khớp
  với con số đó; lớp bố cục giờ hỏi ngược lại.
- Phép dựng giá trị token từ metadata tách sang một file **ở app**, vì metadata thuộc tầng database.

Test dùng cách nhập module cho phép chạm vào phần nội bộ — chúng vốn đã chạm vào phần nội bộ của app.
