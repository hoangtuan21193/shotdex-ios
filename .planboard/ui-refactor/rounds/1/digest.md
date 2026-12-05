# Vòng 1 — Refactor code giao diện: thành phần dùng chung + luật trong code

Không còn gì cần sửa: có thể chốt plan.

## Đồng ý, chọn khác mặc định (2)

- **D1** Refactor cả màn duyệt ảnh lẫn công cụ sửa ảnh/video, hay chỉ màn duyệt? — trang scope
  - Lựa chọn: Cả công cụ sửa ảnh/video (all) — KHÁC với đề xuất
- **D6** Chuẩn bị tới đâu cho lần đổi theme sau? — trang rules
  - Lựa chọn: Thêm cả cơ chế đổi theme lúc chạy (switch) — KHÁC với đề xuất

## Đồng ý mặc định (không bấm gì) (13)

- **D2** Refactor trước rồi mới chạy tiếp loop hàng 11–18, hay làm gộp một lượt? — trang scope
  - Lựa chọn: Refactor trước, loop sau (first)
- **D3** Những chỗ cùng một thứ mà đang vẽ nhiều kiểu (viền chọn, chiều cao hàng, nhãn Offline…) có gộp về một kiểu không? — trang look
  - Lựa chọn: Gộp về một kiểu (unify)
- **D4** Thẻ đang được chọn viền màu cam (màu nhấn) hay viền trắng? — trang look
  - Lựa chọn: Viền cam (màu nhấn) (accent)
- **D5** Khi có ai (Claude hay bạn) gõ màu hay số tay thay vì dùng thành phần, chặn tới đâu? — trang rules
  - Lựa chọn: Warning + Claude không dừng được khi còn vi phạm (warn)
- **D7** Có thêm một board "Components" trên mỗi canvas, vẽ đúng bộ thành phần trong code không? — trang design
  - Lựa chọn: Có board Components (yes)
- **D8** Sau mỗi bước refactor, chụp kiểm tới đâu? — trang design
  - Lựa chọn: iPhone mọi màn, Duo/iPad màn chính (phone)
- **A1** Thư mục thành phần chung — Claude tự quyết
  - Claude đã chọn: Gom vào ShotDex/Core/Components/ (Darkroom/, Glass/ chuyển từ App/Glass, Shared/ từ Features/Shared).
- **A2** Bộ thành phần đầu tiên — Claude tự quyết
  - Claude đã chọn: Chín thành phần: đường kẻ, nhãn chữ hoa nhỏ, viền chọn, hàng có icon + mũi tên, nhãn trạng thái, nhãn trên ảnh, nút tròn nhỏ, thanh nút dưới, màn trống.
- **A3** Số đo gõ tay — Claude tự quyết
  - Claude đã chọn: Bo góc, khoảng cách lẻ, chiều cao hàng, cỡ chữ cố định ở màn duyệt chuyển sang bộ số đo chung; công cụ sửa ảnh dùng bộ số đo riêng của nó.
- **A4** Thứ tự làm và commit — Claude tự quyết
  - Claude đã chọn: Mỗi thành phần một commit: tạo thành phần, chuyển mọi chỗ gọi, build, chụp, 2 vòng review, commit. Lint bật ở commit cuối với baseline.
- **A5** Ghi luật vào tài liệu dự án — Claude tự quyết
  - Claude đã chọn: Tài liệu thiết kế thêm danh mục thành phần (khi nào dùng cái nào, cấm gì); hướng dẫn cho Claude thêm một dòng: màn mới phải ghép từ thành phần chung.
- **A6** Review sau refactor — Claude tự quyết
  - Claude đã chọn: Chạy agent component-consistency + design-reviewer trên cả màn duyệt cuối cùng, sửa hết, rồi mới tiếp loop.
- **A7** Màn thử nghiệm thiết kế chưa commit — Claude tự quyết
  - Claude đã chọn: Không đụng (vẫn chờ hàng 18 xoá).
