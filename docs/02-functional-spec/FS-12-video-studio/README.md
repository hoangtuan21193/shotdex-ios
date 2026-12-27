# FS-12 — Video Studio

`FS-12` · đã bỏ · code ở tag `before-library-focus-delete` · test dọn dữ liệu cũ `RetiredVideosMigrationTests`,
`RetiredVideoFilesTests` · cập nhật 2026-12-27

**Không còn mở được trên thiết bị nào** từ 2026-12-27 (Mac: [FS-18.01 §5a](../FS-18-mac-app/01-window-and-navigation.md); iPhone, iPad, Duo: [FS-06.01b §5](../FS-06-collections/01b-album-management-and-creations.md#5-creations),
[intent](../../_intents/2026-12-26-library-focus.md)): cả Video Studio lẫn Quick Video. Màn hình, phép tính riêng của chúng, phím và test
cũng đã xoá cùng ngày, kèm phần dựng hình, phụ đề, nhịp nhạc, nhạc đi kèm và màn Music Credits. Khi app mở lần đầu
sau khi cập nhật: project video đã lưu bị xoá ([FS-06.01b §5](../FS-06-collections/01b-album-management-and-creations.md#5-creations)), bản chép nhạc người dùng thêm
(`Application Support/ImportedMusic`) và kết quả phân tích âm thanh (`Caches/AudioAnalysis`) cũng vậy. Bài nhạc gốc và
video đã xuất ở Photos còn nguyên.

**Một câu:** dựng một cuốn phim ngắn từ ảnh và video của chính mình — timeline nhiều lane, chuyển cảnh,
nhạc, chữ, và một tầng màu đủ để grade.

## Các phần

| # | Phần | Trả lời |
|---|---|---|
| 01 | [Render và export](01-render-and-export-pipeline.md) | một đường dựng cho cả preview lẫn export, compositor tự viết, xương sống cho ảnh |
| 02 | [Năng lực biên tập](02-editing-capabilities.md) | speed, freeze, split, tỉ lệ khung, nền, nhạc nhiều bản, sticker |
| 03 | [Bố cục cửa sổ rộng](03-timeline-and-desk-layout.md) | iPad kiểu Mac (2026-10-04): ngang pool kính 320 · khung · inspector 360 + toolbar capsule, dọc dock 324; Duo trong cột 264 |
| 03b | [Băng bàn dựng và lane màn rộng](03b-desk-bands-and-lanes.md) | pool, hàng phát dưới khung, hàng công cụ timeline, Quick Adjust, dải tổng quan, meter, track header 200 |
| 04 | [Thanh công cụ và mô hình chọn](04-tools-and-inspector.md) | 5 công cụ để thêm, Look và Video Settings cho cả video, ✕ · tên · ✓, Video sound là mức âm duy nhất |
| 04b | [Hàng lệnh của item](04b-command-rows.md) | ô 64×56 cuộn ngang theo tần suất, Delete cuối, panel không đổi cao, video không có Duration |
| 05 | [Cắt, marker, fade](05-cutting-markers-and-fades.md) | tay nắm mép và Trim to Playhead, độ dài transition, snapping, fade |
| 06 | [Tầng màu](06-color-layer.md) | de-log, primaries, power window, node chain |
| 06b | [Scope, LUT, tracker](06b-scopes-luts-and-tracking.md) | bốn máy đo, LUT nhập từ Files, bám window theo khung |
| 06c | [Look ảnh cho video](06c-photo-looks.md) | F5 — film look, My Looks, LUT trong một ô look cả video + ô tuỳ chọn mỗi clip, Amount, Save as Look… (look + grade của video thành My Look) |
| 07 | [Bố cục iPhone](07-phone-layout.md) | chỉ dọc, khung cố định theo sáu tỉ lệ, panel cao theo tỉ lệ, thu panel còn 78 |
| 07b | [Bố cục Duo màn ngoài](07b-duo-cover-layout.md) | công cụ trong dải 84 bên phải, khung 382×215, ✕ / ✓ dưới ngón cái |
| 08 | [Model và giới hạn v1](08-model-and-v1-limits.md) | project giữ gì, nhạc từ đâu, cố ý chưa làm gì |
| 09 | [Media trong panel](09-media-panel.md) | thư viện ngay trong panel: chạm chèn, giữ kéo, In Video, dấu ✓ / ×2, Select · 🔍, Manage Access… |
| 10 | [Video Settings](10-video-settings-and-export.md) | tỉ lệ, Fit/Fill và nền, độ phân giải, fps, codec, dung lượng ước tính ở ~10 Mbps |
| 10b | [Export](10b-export.md) | Export Video không hỏi chất lượng: tóm tắt, xuất, huỷ, đường hỏng |
| 11 | [Chọn nhiều và đổi thứ tự](11-multi-select-and-reorder.md) | F1 — giữ yên rồi thả để chọn, giữ rồi kéo để dời, bảy lệnh nhóm |
| 12 | [Nhịp nhạc](12-beats.md) | F2 — tìm nhịp trên máy, Snap to beats, Cut to Beat; token `timelineBeat` |
| 13 | [Tự hạ nhạc](13-audio-ducking.md) | F3 — ducking dưới tiếng người; token `timelineSpeech` |
| 14 | [Phụ đề tự động](14-captions.md) | F4 — nhận dạng trên máy, lane C1, Burn into video hoặc track phụ đề mềm |
| 15 | [Trước / sau](15-before-after.md) | F7 — Side by Side, Split, Hold to Compare |
| 16 | [Preset xuất](16-export-presets.md) | F8 — năm preset + Custom, chỉ là đích của lần xuất |
| 17 | [Cắt từng khung](17-precise-trim-and-input.md) | F6 — kính lúp, ±1 khung, Frame zoom, Apple Pencil |
| 17b | [Bàn phím và con trỏ](17b-keyboard-and-pointer.md) | F6 — 28 phím, danh sách khi giữ ⌘, In–Out chỉ để xem, skim bằng con trỏ |
| 18 | [Lưu nháp video](18-drafts.md) | tự lưu ~1 s sau mỗi thay đổi và ngay khi Back/xuống nền; Back không hỏi Discard; nháp và bản đã xuất chung một danh sách |
| 19 | [Quick Video](19-quick-video.md) | album thành video có nhạc trong vài chạm: màn phủ kín chrome ẩn, ảnh đổi đúng nhịp, gom ảnh trùng, Short · 1 min · 3 min · All Photos, TV 16:9, Edit in Studio |

## Quy tắc chung

- **Preview và export đi chung một đường dựng** — khác nhau đúng ở kích thước khung và ở đầu ra.
- **Điện thoại có đủ mọi chức năng của iPad**; danh sách công cụ dựng từ một nguồn duy nhất.
- **Phần dư của màn thuộc về quanh khung hình**, không thuộc về dưới các track.
- Mọi toán quyết định (timeline, split, hiệu ứng, hình học, scope, tracker) nằm ở Domain và **có test**.
- Nhạc **chỉ** đến từ file người dùng có quyền ([08](08-model-and-v1-limits.md)).

## Tiêu chí nghiệm thu

> **Đây là ví dụ mẫu cho toàn bộ tài liệu** — các `FS-*` khác chưa viết mục này.
> Dạng: **Cho** trạng thái có số → **Khi** một thao tác → **Thì** kết quả quan sát được.
> Cột cuối phải là một test thật hoặc một script `Tools/ui-drive` thật; chưa có thì ghi **chưa có**.

### Biên tập clip

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | timeline 1 clip dài 10,0 s; playhead tại 4,0 s | bấm **Split** | có 2 clip `[0,0–4,0]` và `[4,0–10,0]`; tổng thời lượng không đổi; clip phải được chọn | ⚠️ **chưa có** — cần test cho Split tại playhead |
| AC-2 | vừa thực hiện AC-1 | bấm **Undo** một lần | về đúng 1 clip dài 10,0 s, playhead vẫn ở 4,0 s | ⚠️ **chưa có** |
| AC-3 | playhead trùng **mép** một clip | bấm **Split** | không tạo clip rỗng, không đổi số clip | ⚠️ **chưa có** |
| AC-4 | clip dài 10,0 s, Speed = 2× | đọc thời lượng trên timeline | clip chiếm 5,0 s; tổng project giảm đúng 5,0 s | ⚠️ một phần — math có test, tầng model chưa |
| AC-5 | 3 clip liên tiếp; xoá clip giữa | xoá | hai clip còn lại **liền nhau**, không để khoảng trống; transition dính clip đã xoá bị gỡ | ⚠️ **chưa có** |

### Xuất video

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-6 | project 2 clip + 1 transition + 1 track nhạc, tỉ lệ 9:16 | Export | ra file đọc được bằng `AVAsset`; `naturalSize` đúng tỉ lệ 9:16; thời lượng lệch < 1 frame so với timeline | `VideoExportSmokeTests.nineBySixteenWithTransitionAndMusic` (2 video + crossfade 0,5 s + nhạc, 9:16 → 1080×1920, 3,5 s lệch < 1/30 s, 1 track âm) |
| AC-7 | project có clip ảnh tĩnh (blank backbone) | Export | track video hợp lệ, không có segment rỗng; không lọt audio track rỗng | `VideoExportSmokeTests.photoOnlyProjectHasRealVideoAndNoEmptyAudio` (2 ảnh × 1 s → 60 mẫu khung, 2,0 s, 0 track âm) |
| AC-8 | đang export, người dùng bấm Cancel | Cancel | dừng trong ≤ 1 s, không để lại file dở trong thư viện | `VideoExportSmokeTests.cancelStopsWithinASecondAndLeavesNoFile` (huỷ ở 50 %: dừng < 1 s, không còn file tạm; không gì vào Photos) |

### Giao diện, từng kích thước

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-9 | iPhone 402×874, project 5 clip | mở Video Studio | mọi công cụ toàn cục đều có mặt trong hàng công cụ; không mục nào bị cắt | `ui-drive` + dump phần tử |
| AC-10 | iPhone Duo màn trong 951×669 | mở Video Studio | timeline và inspector cùng hiện; không control nào nằm dưới mép dưới; góc bo không nuốt control | `Tools/sim-shot` (khung có mask) |
| AC-11 | iPad 1376×1032 | mở Video Studio | dùng bố cục bàn dựng (media pool trái, inspector phải), không phóng to bố cục điện thoại | ảnh chụp + dump |
| AC-12 | iOS 26 và iOS 18 | so sánh bộ action trên cùng màn | hai bên có **cùng** tập action | agent `ios26-parity` |

### Đường hỏng

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-13 | clip là video chỉ có trên iCloud, máy không mạng | mở project | hiện trạng thái `failed` có chữ, không phải khung đen kèm spinner quay mãi | ⚠️ **chưa có** |
| AC-14 | project 20 clip 4K trong extension sửa ảnh | export | không vượt trần bộ nhớ extension | ⚠️ **chưa có** |

**Tổng: 14 AC, 9 chưa chứng minh được.** Đây chính là lỗ hổng đã báo — xem
[README — Việc còn nợ](../../README.md#6-việc-còn-nợ).
