# Vòng 1 — Widget v3 — dễ chỉnh, lịch kiểu agenda, album đổi ảnh, cỡ cao trên Duo

Không còn gì cần sửa: có thể chốt plan.

## Không đồng ý (bỏ, không cần sửa) (1)

- **D10** Widget cao full chiều dọc nên xếp ảnh và lịch thế nào? — trang sizes
  - Lựa chọn: Ảnh trên, lịch dưới (top)
  - Ghi chú: cho chọn 2 kiểu, cả phủ và ảnh ở trên

## Đồng ý, chọn khác mặc định (3)

- **D2** Cài đặt nên xếp thế nào để nhìn là hiểu? — trang editor
  - Lựa chọn: Chỉ có tab, không có bước chọn mẫu (tabs) — KHÁC với đề xuất
- **D7** Có thêm nút nhỏ trên widget để đổi sang ảnh khác ngay không? — trang photos
  - Lựa chọn: Không có nút (none) — KHÁC với đề xuất
- **D11** On This Day có cần cỡ cao không? — trang sizes
  - Lựa chọn: Có, lưới 4–6 ảnh theo năm (yes) — KHÁC với đề xuất

## Đồng ý mặc định (không bấm gì) (12)

- **D1** Khi cuộn xuống phần cài đặt, preview widget nên ra sao? — trang editor
  - Lựa chọn: Thu thành dải nhỏ dính trên (mini)
- **D3** Chọn hiển thị mấy ngày sự kiện bằng cách nào? — trang calendar
  - Lựa chọn: Một kiểu danh sách + chọn số ngày (days)
- **D4** Sự kiện hôm nay đã kết thúc có còn hiện trên widget không? — trang calendar
  - Lựa chọn: Ẩn đi (hide)
- **D5** Widget lấy sự kiện từ lịch nào? — trang calendar
  - Lựa chọn: Lấy hết, có danh sách để bỏ bớt (all-filter)
- **D6** Chu kỳ đổi ảnh gồm những mức nào? — trang photos
  - Lựa chọn: 7 mức + thứ tự ngẫu nhiên / lần lượt (levels)
- **D8** Widget giữ sẵn bao nhiêu ảnh của album? — trang photos
  - Lựa chọn: 48 ảnh, thay dần (48)
- **D9** Thêm cỡ widget to ở đâu? — trang sizes
  - Lựa chọn: Cỡ cao + Extra Large ngang (both)
- **A1** Lịch tự cập nhật mà không cần mở ShotDex — Claude tự quyết
  - Claude đã chọn: Widget tự đọc lịch mỗi lần dựng lại (sự kiện thêm/sửa lên trong vài phút, qua nửa đêm tự sang ngày mới); ShotDex vẫn làm mới khi mở và khi chạy nền làm dự phòng.
- **A2** Không bao giờ tự xin quyền lịch — Claude tự quyết
  - Claude đã chọn: Giữ như hôm nay: chỉ xin khi bạn bấm Allow Calendar Access trong cài đặt widget.
- **A3** Cài đặt cũ của widget — Claude tự quyết
  - Claude đã chọn: Đọc khoan dung: trường mới thiếu thì lấy mặc định; kiểu đổi ảnh cũ chuyển sang mức tương ứng, không cần migration.
- **A4** Thiết kế đi trước code — Claude tự quyết
  - Claude đã chọn: Vẽ lại board màn chỉnh widget trên canvas iPhone / iPad / Duo (sáng + tối) và thêm board mặt widget các cỡ, rồi mới code; sửa spec FS-08.04.
- **A5** Thứ tự làm — Claude tự quyết
  - Claude đã chọn: Spike lịch trong extension + đo cỡ cao trên Duo trước (quyết định kỹ thuật phụ thuộc kết quả), rồi lịch → ảnh → màn chỉnh → cỡ to.
