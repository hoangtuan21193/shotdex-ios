# Intent: Dòng Music trên Photo Widget — bài đang phát và nút điều khiển

| Trường | Giá trị |
|---|---|
| Tác giả | Hoang Tuan (lời người dùng), Claude soạn |
| Ngày | 2026-12-12 |
| Trạng thái | accepted (2026-12-12, user nhận mọi phương án mặc định ở Open questions) |
| Tiến độ | **gần xong** (2026-12-12) — code 7623cd05, 8/10 AC xanh; còn AC-59 (lần hỏi quyền đầu chưa chụp) và AC-60 (cần máy thật) |
| Nguồn | phản hồi người dùng ("phải cho thêm control điều khiển music vào widget nữa", 2026-12-12) |
| Spec sinh ra từ đây | [FS-08.04 §5e](../02-functional-spec/FS-08-settings/04-photo-widget-designs.md) · AC-52…61 |

## Problem — vấn đề

Photo Widget đã gom giờ, ngày, lịch và thời tiết lên ảnh nền ở Home Screen
(FS-08.04). Người đang nghe nhạc vẫn phải đặt thêm một widget nhạc riêng, hoặc
mở Control Center, chỉ để xem bài đang phát hay bấm qua bài. Hai widget cạnh
nhau tốn chỗ, và widget nhạc không theo ảnh, font hay màu người dùng đã chọn
cho Photo Widget.

Ai bị ảnh hưởng: người dùng đặt Photo Widget làm widget chính trên Home Screen.
Mức độ: tiện ích, không chặn việc gì.

Lưu ý lịch sử: ngày 16/10 (`2026-10-15-media-hub.md`) đã chốt "ShotDex chỉ làm
ảnh, bỏ nhạc". Ngày 12/12 người dùng chọn thêm dòng này. Lý do: đây là điều
khiển nhạc của Apple Music trên widget, ShotDex không tự phát hay quản lý nhạc.
Quick Video cũng đã đọc thư viện nhạc (`NSAppleMusicUsageDescription` có sẵn).

## Proposed outcome — kết quả mong muốn

Photo Widget có thêm một dòng **Music**, bật/tắt như Weather:

- Hiện tên bài và nghệ sĩ đang phát trong Apple Music.
- Có ba nút Trước / Phát-Dừng / Sau. Bấm ngay trên widget, không mở app.
- Dòng này theo font, màu và vị trí của widget như các dòng khác. Kéo đi được
  và đổi cỡ được trong preview.
- Không có gì đang phát, hoặc chưa cấp quyền: dòng nói rõ tình trạng. Không
  để trống, không hiện bài cũ như thể đang phát.

## Affected users and systems — phạm vi ảnh hưởng

- **Màn hình:** cài đặt Photo Widget, tab Content (thêm hàng Music như
  Weather), tab Layout/Text & Color (dòng mới có cỡ và vị trí riêng). Widget
  trên Home Screen. Có thể cả dòng Lock Screen (accessory).
- **Thiết bị:** iPhone, iPad, Duo trong và ngoài — mọi nơi có Photo Widget.
  Board trên cả 3 canvas phải vẽ thêm.
- **Tầng code:** extension widget (AppIntent cho nút, đọc bài đang phát),
  `WidgetShared` (component mới trong face/layout), app (hàng cài đặt, xin
  quyền), App Group (nếu app phải đẩy dữ liệu bài hát sang widget).
- **Dữ liệu đã lưu:** thêm trường vào `PhotoWidgetSettings` (bật/tắt, cỡ,
  vị trí). App chưa phát hành, không cần migration; decode vẫn khoan dung.

## Constraints — ràng buộc

- **Chỉ Apple Music.** iOS không cho app thứ ba đọc hay điều khiển phát nhạc
  của Spotify, YouTube Music hay app khác. Không giả vờ làm được.
- Không thêm dependency. Không rời máy: không gọi server nào để lấy bìa đĩa
  hay lời bài hát.
- App không tự hỏi quyền khi mở (giống quyền lịch/vị trí trong FS-08.04).
  Quyền Media Library chỉ hỏi khi người dùng bật dòng Music.
- Trần bộ nhớ extension widget (~30 MB). Không giải mã bìa đĩa cỡ lớn trong
  widget.
- Widget không cập nhật theo thời gian thực. Tên bài có thể trễ cho tới lần
  làm mới tiếp theo. Phải ghi rõ trong spec, không hứa "luôn đúng bài".
- Giữ nguyên tinh thần 16/10: ShotDex không phát nhạc, không có thư viện nhạc.

## Open questions — câu hỏi còn treo

1. **Điều khiển từ widget có chạy không?** `MPMusicPlayerController.systemMusicPlayer`
   trong một `AppIntent` của widget extension: có được phép, có cần mở app
   không? Ai trả lời: một spike trên máy thật (sim không có Apple Music).
   Nếu không chạy được, mặc định đề xuất: chỉ hiện bài đang phát, chạm vào
   mở app Music.
2. **Tên bài cập nhật thế nào?** Widget không biết khi nào bài đổi. Phương án:
   (a) đọc lúc timeline làm mới, chấp nhận trễ; (b) sau mỗi lần bấm nút thì
   reload timeline. Mặc định đề xuất: cả hai.
3. **Có hiện bìa đĩa không?** Mặc định đề xuất: không, chỉ chữ + nút, cho
   hợp với các dòng chữ khác trên ảnh.
4. **Lock Screen:** dòng Music có lên widget Lock Screen (accessory) không?
   Mặc định đề xuất: không, ở v1 chỉ Home Screen.
5. **Widget Small:** ba nút có đủ chỗ trên 158×158 cùng giờ/ngày không?
   Mặc định đề xuất: ở Small chỉ còn nút Phát-Dừng.

---

_Khi được duyệt: commit riêng một commit, rồi chạy `/spec` để sang giai đoạn Design._
