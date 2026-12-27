# FS-06.03 — `PhotoListScreen` và dựng phim

`FS-06.03` · `Features/Shared/PhotoListScreen.swift`
· cập nhật 2026-09-27

**Một câu:** một lưới dùng chung cho mọi danh sách assetId tự tính.

## 1. Quy tắc

- màn danh sách ảnh **chỉ để duyệt** — không có chế độ chọn nhiều ảnh, vì đây là danh sách dẫn xuất và một
  selection ở đây không có chỗ về rõ ràng.

## 2. màn danh sách ảnh + model của nó

Hình dạng lưới **thứ ba**, bên cạnh album PhotoKit và truy vấn đã lưu
: một **danh sách assetId tự tính**.

- Giữ **đúng thứ tự caller truyền vào** — một chuyến đi chạy xuôi thời gian.
- model của nó conform giao thức nguồn ảnh của viewer nên mở thẳng được viewer.
- Dùng cho People and Pets (Places và Trips từng dùng, đã gỡ 2026-10-24).

## 3. Memories — đã bỏ (2026-09-27)

Tab Collections từng có hàng thẻ **Memories** (3 chuyến đi mới nhất, 3 năm đã trọn, 2 nơi hay quay lại,
dựng bằng `MemoryBuilder`). Bỏ vì:

- **Trùng lặp**: chuyến đi và nơi khi đó đã có token Trips / Places trong Utilities (cả hai đã gỡ 2026-10-24); thẻ
  năm chỉ là một bộ lọc ngày.
- **Sai với app cho photographer**: nguồn là ảnh có GPS, nên thẻ năm gần như chỉ gồm ảnh iPhone — ảnh máy
  ảnh rời không GPS bị bỏ, số "N photos" thấp hơn thật.
- **Tên hứa điều app không làm được**: người dùng iOS thấy "Memories" chờ một cuốn phim tự chạy. Memories của
  Apple dựng từ nhận diện mặt, phân loại cảnh, model curation và nhạc có bản quyền; PhotoKit không có API public
  đọc chúng hay phim của chúng. Một bản nhái yếu sẽ ra những bộ sưu tập người dùng không đoán được.

Đừng thêm lại dưới tên khác nếu nó vẫn chỉ là chuyến đi + nơi chụp + một năm.

## 4. Nút dựng phim — đã bỏ

Nút **film** ở toolbar của màn danh sách ảnh và hàng Make Video trong album đã bỏ 2026-12-27 cùng mọi lối vào
Video Studio và Quick Video ([01b §5](01b-album-management-and-creations.md#5-creations)).

## 5. Tiêu chí nghiệm thu

**Chưa viết.** Xem [README — Việc còn nợ](../../README.md#6-việc-còn-nợ).
