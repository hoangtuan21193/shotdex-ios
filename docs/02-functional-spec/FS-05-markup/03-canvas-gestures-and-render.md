# FS-05.03 — Cử chỉ, render và preset

`FS-05.03` · `Features/Markup/` · `ShotDexKit` (ghép lớp) · cập nhật 2026-12-27

**Một câu:** khi có lớp đang chọn, chính khung dựng vẽ nó live — và đó là điều kiện để kéo một dòng chữ
không phải chạy lại cả chuỗi xử lý ảnh.

## 1. Quy tắc

- Có lớp đang chọn → render **bỏ hẳn phần markup**, khung dựng tự vẽ.
- Bản vẽ sống gọi **đúng bộ raster của renderer**, không dựng lại bằng thành phần chữ của SwiftUI.
- Một ngón kéo = di chuyển, hai ngón = đổi cỡ và xoay; khung chọn có tay nắm cho người dùng một ngón.
- **Cử chỉ markup không được chạy vòng render.**
- Lớp markup ghép **cuối cùng**, sau khi ảnh đã thu về kích thước xuất.

## 2. Khung chọn và tay nắm

| Phần | Số đo |
|---|---|
| Khung | nét trắng 1,5pt, cách chữ 6pt, xoay theo lớp |
| Bốn góc | chấm trắng 10pt; kéo thì đổi cỡ **quanh tâm** lớp |
| Nút xoay | 24pt trên cuống 16pt; đang xoay thì hiện số độ |
| Hút góc | 0 · 90 · 180 · 270 khi dùng nút xoay, kèm haptic |

- Tay nắm nằm **ngoài** chữ để không che chính thứ đang chỉnh; vùng chạm 44pt.
- Độ dịch của ngón tính theo toạ độ màn hình, không theo hệ đã xoay, nên lớp nghiêng vẫn kéo đúng hướng.
- Lớp nét vẽ đang ở Draw hoặc Erase thì không có tay nắm: một ngón là vẽ.
- Trên Mac cùng khung và tay nắm, kéo bằng chuột.

## 3. Cử chỉ trên ảnh

| Cử chỉ | Kết quả |
|---|---|
| Chạm một lớp | **chọn** (hiện khung ngay từ lúc ngón chạm xuống) |
| Kéo quá 4pt trúng lớp | **nắm lớp đó và dời ngay từ mm đầu**, kể cả lớp **chưa** được chọn |
| Hai ngón bất kỳ đâu trên ảnh | đổi cỡ + xoay |
| Chạm chỗ trống | bỏ chọn |

- Vùng chạm để kéo được dựng cho **mọi** lớp — chọn hay chưa. Dựng cho cả lớp đang chọn cốt để **danh tính
  không đổi**: nếu chỉ dựng cho lớp chưa chọn thì lúc kéo nó tự được chọn, vùng chạm bị gỡ khỏi màn và **cử
  chỉ đang chạy bị huỷ**.
- Vùng chạm là hộp bao **theo trục màn hình** của lớp đã xoay (không xoay theo lớp), sàn
  44pt để chữ nhỏ vẫn nắm được.
- Dời lớp đặt **tâm tuyệt đối** tính từ điểm bắt đầu cố định, không cộng dồn từng khung.
- **Hút vào mốc**: tâm ±0,012 mỗi trục và mỗi 45° khi xoay, kèm haptic; đường gióng chạy ngang cả ảnh chỉ
  hiện **khi đang hút**.
- **Hai ngón nhận trên cả khung ảnh**, không chỉ trong hộp của lớp: lớp nhận hai ngón phủ hết vùng ảnh và
  nằm **dưới** vùng chạm lẫn khung chọn, nên một ngón vẫn chọn và kéo được. Gắn vào chính hộp là sai — một
  dòng chữ thường **hẹp hơn khoảng cách hai đầu ngón tay**, nên bắt buộc pinch phải rơi vào trong nó thì
  gần như không đổi cỡ được.
- Phóng và xoay chạy **song song**, và mỗi cái kết thúc độc lập, nên nhóm hoàn tác chỉ đóng khi **cả hai**
  đã rảnh — nhả phóng trước xoay một khung mà đóng luôn thì một cử chỉ thành hai bước lịch sử.
- Chọn một lớp thì **tắt cử chỉ mức ảnh**; bỏ chọn cách một cú chạm khi cần phóng ảnh.
- **Khung chọn do chính bản vẽ sống vẽ**, dưới đúng phép đặt chữ — vẽ bằng một lớp riêng thì nó lệch khỏi
  chữ, vì chỉ số đo của thư viện chữ mới đặt đúng.

## 4. Chọn là mở thuộc tính

Lớp đang chọn trên ảnh hoặc trong danh sách **luôn** là lớp mà panel đang chỉnh.

- Chọn trên ảnh thì danh sách tự cuộn tới lớp đó.
- Chạm vùng trống trên ảnh: **khung chọn trên ảnh mất, panel vẫn giữ lớp vừa chọn** — panel không nhảy.
- Thêm ảnh hoặc dán preset thì đặt trên ảnh luôn; thêm chữ thì mở thẳng ô gõ trên ảnh.

## 5. Không chạy vòng render

Khi có lớp đang chọn, ảnh nền đã render **không có** markup nên vẫn đúng suốt cú kéo. Một cử chỉ ghi lịch sử
**một lần** và không xin render; render chỉ chạy lại lúc chọn hoặc bỏ chọn. Xin render mỗi khung thì ảnh nhảy
giữa bản 768px và 2400px, đọc ra là giật.

## 6. Thứ tự render và cache

Markup ghép **cuối cùng, sau khi ảnh đã thu về kích thước xuất và dời về gốc toạ độ**:

- bản chỉnh hay cắt có sẵn của ảnh không nhuộm hay làm méo chữ;
- và một lượt thu nhỏ *sau* đó sẽ làm mềm đúng những cạnh khiến chữ nhỏ đọc được.

Mọi lớp được vẽ vào **một** ảnh trung gian rồi ghép một lần. Live Photo có đường riêng: mọi khung cùng kích
thước nên raster **một lần** rồi ghép lại, cache có khoá vì bộ dựng khung chạy song song.

- Cache font giữ một kiểu chữ ở cỡ tham chiếu; giải font theo tên tốn hàng chục mili-giây.
- Cache đo chữ khoá theo thứ đổi **kích thước**, không gồm vị trí, góc hay độ mờ: kéo là trúng cache mọi khung.
- Kho ảnh của lớp cache cả việc file còn tồn tại hay không.

## 7. Preset (watermark)

Nút **Presets** mở danh sách; `⋯` → **Save as Preset** lưu cụm lớp hiện tại. iPhone, iPad và Duo có; Mac không.
Danh sách trống ghi *No presets yet*; mỗi preset có Apply · Rename · Delete.

- Lưu **cả cụm lớp** — watermark thật thường là logo + một dòng credit, hai thứ chỉ có nghĩa khi đi cùng.
- Lưu kèm **tỉ lệ khung** của ảnh lúc lưu (sau crop). Đóng dấu lúc
  xuất ([FS-05.04 §3](04-watermark-on-export.md#3-dấu-được-dựng-thế-nào)) dựng các lớp trong một khung ảo tỉ lệ đó.
- Đọc danh sách preset **từng cái một**: một preset bản build này không đọc được thì chỉ mất preset đó, không
  mất cả danh sách.
- Dán thì **thêm vào** và cấp id mới: dán preset không được âm thầm xoá chữ đang có, và dán hai lần thì
  hoàn tác phải phân biệt được.
- Mỗi lớp dán **mang id của preset** nguồn, để lúc xuất ảnh đã có lớp từ đúng preset đó thì không bị đóng thêm
  dấu ([FS-05.04 §5](04-watermark-on-export.md#5-hành-vi)). Lớp tự tạo không mang id nào.
- Ảnh của lớp nằm trong thư mục riêng của app, **không nhúng byte vào công thức** — công thức phải vừa trong
  phần dữ liệu chỉnh sửa gắn theo ảnh.
- Chọn ảnh qua ô chọn của hệ thống với ba yêu cầu: **một ảnh**, **bản hiện tại**, và **xin dữ liệu PNG theo
  đúng định dạng** rồi mới mã hoá lại. Xin "bản tương thích" sẽ chuyển sang JPEG, còn xin theo kích thước
  mục tiêu sẽ trả về một ảnh đã làm bẹt nền — **cả hai biến logo thành một ô trắng**.
- Chọn xong thì ô chọn **đóng ngay** và Markup bật vòng quay **"Adding image…"** suốt lúc giải mã, mã hoá
  lại và lưu — một ảnh PNG full-res mất một nhịp, không có vòng quay sẽ đọc như **đơ**.
- **Không tự dọn ảnh thừa**: một công thức đã gắn vào ảnh sống lâu hơn preset tạo ra nó, nên "không preset
  nào nhắc tới ảnh này" **không** chứng minh nó vô dụng. Chỉ khi xoá một preset mới xoá những ảnh không
  preset nào khác dùng. Giữ thừa tốn vài kilobyte; xoá oan tốn watermark của một ảnh đã lưu.

## 8. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-60 | lớp chữ chưa chọn | kéo nó 100pt sang phải | được chọn và dời đúng 100pt trong một cú kéo; một bước Undo | `MarkupModelTests.aGestureIsOneStepAndRendersNothing` và `touchingALayerBringsItsFrameBack` + ảnh iPhone 17 26.5, 2026-12-27: chạm vùng trống cho mất khung, kéo lớp chữ 100pt — dời 100pt, khung hiện lại, một Undo trả lại |
| AC-61 | lớp chữ đang chọn | kéo một góc ra | to lên quanh tâm, tâm không đổi | `MarkupModelTests.aGestureIsOneStepAndRendersNothing` + ảnh iPhone 17 26.5, 2026-12-27 |
| AC-62 | lớp chữ đang chọn | kéo nút xoay tới 88° | hút về 90°, hiện số độ, có haptic | `MarkupModelTests.aGestureIsOneStepAndRendersNothing` (hút 88° → 90°) + ảnh iPhone 17 26.5, 2026-12-27 (nút xoay quay lớp, đang kéo hiện `90°`); haptic: chưa |
| AC-63 | lớp nghiêng 30° | kéo sang phải | đi sang phải trên màn hình | ảnh iPhone 17 26.5, 2026-12-27: lớp nghiêng 86° kéo 40pt sang phải thì đi sang phải |
| AC-64 | lớp chữ hẹp | hai ngón ngoài khung, phóng và xoay | đổi cỡ và xoay; một bước Undo cho cả cử chỉ | `MarkupModelTests.aGestureIsOneStepAndRendersNothing` + ảnh iPhone 17 26.5, 2026-12-27 (chụm hai ngón ngoài khung); xoay hai ngón trên màn: chưa |
| AC-65 | lớp đang chọn | kéo liên tục 2 giây | không có lượt render ảnh nào | `MarkupModelTests.aGestureIsOneStepAndRendersNothing` (`renderCount` không đổi) |
| AC-66 | chữ + logo trên ảnh | `⋯` → Save as Preset, mở ảnh khác, Presets → Apply | thêm đủ hai lớp, token theo ảnh mới, lớp có sẵn còn nguyên | `MarkupModelTests.aPresetIsAddedOnTop` + ảnh iPhone 17 26.5, 2026-12-27: Save as Preset, rồi áp vào ảnh khác đã có một lớp |
| AC-67 | preset vừa lưu | Resize → Watermark | preset có trong danh sách và đóng được | ảnh iPhone 17 26.5, 2026-12-27: preset vừa lưu có trong Resize → Watermark, chọn thì hiện dấu trên xem trước |
| AC-68 | lớp đang chọn rồi bỏ chọn | so hai bản | chữ không nhảy quá 1px | `MarkupModelTests.letGoOfTheCaptionStaysWhereItIs` (0° và 30°: khung mực lệch ≤ 1px) |

**Chưa chứng minh được:** phần ghi "chưa" ở AC-62, AC-64 (2026-12-27).
