# FS-12.10b — Export

`FS-12.10b` · tier D · `Features/VideoStudio/VideoExportSheet.swift` · `Data/Sources/VideoExportWriter.swift`
· cập nhật 2026-10-04 (iPad kiểu Mac)

**Một câu:** Export không còn hỏi chất lượng — panel **Export Video** mở mà chưa xuất, trạng thái Sẵn sàng là danh
sách preset của [16](16-export-presets.md), còn tài liệu này giữ khung panel, lúc đang xuất, huỷ và đường hỏng.

Nguồn intent: [2026-10-03-video-studio-canvas-chrome](../../_intents/2026-10-03-video-studio-canvas-chrome.md).
Board: `P7_Export` ([`docs/design/iphone/project/`](../../design/iphone/project/), đang xuất) · `IL5_Export`, `IP_Export`
([`docs/design/ipad/project/`](../../design/ipad/project/), kiểu Mac 2026-10-04) · `DI6_Export`, `DC_Export`
([`docs/design/duo/project/`](../../design/duo/project/)); trạng thái
Sẵn sàng là `F8_*` của [16](16-export-presets.md). Nút Export ở chrome và mọi thông số xuất:
[10](10-video-settings-and-export.md). Đường ghi file: [01 §9](01-render-and-export-pipeline.md).

> **Chốt 2026-10-03:** FS-12.16 đúng cho trạng thái Sẵn sàng. Bản trước của tài liệu này tả một Sẵn sàng khác
> (hàng tóm tắt + "Saved to Photos…" + nút 362×50; iPad form sheet 540) — đã bỏ, để không xây Sẵn sàng hai lần.

## 1. Người dùng cần gì

Bấm xuất xong mới biết file 4K nặng 120 MB, hay xuất nhầm 16:9 cho Reels, là mất vài phút chờ. Trước khi xuất cần
thấy đúng thứ sẽ ra; trong lúc xuất cần huỷ được; hỏng thì cần biết làm gì tiếp.

## 2. Khung panel

Bấm nút Export ở chrome → **Export Video** mở, **chưa xuất**. *Vì nút Export iPhone chỉ 36pt cạnh nút Video Settings;
chạm nhầm không được tốn vài phút encode.*

- Vùng, tiêu đề, cỡ nút xuất và vị trí từng máy: [16 §5](16-export-presets.md) (iPhone panel 340 + nút "Export for …"
  382×50 ở đáy; iPad sheet **700** (kiểu Mac 2026-10-04); Duo trong cột 264; Duo ngoài panel 382 từ y 334). Đóng: [16 §5](16-export-presets.md).
- Duo (cả hai màn): **không có nút xuất thứ hai** — chạm lần hai vào nút Export sẵn có (Duo trong: đĩa cam 40 ở mép phải x 907, y 621,
  Duo ngoài tròn 44 ở y 556) là xuất. *Vì nút đã nằm dưới ngón cái.*
- iPhone: hàng công cụ nhường chỗ cho nút xuất suốt lúc Export Video mở; Duo ngoài: năm ô công cụ mờ.

## 3. Nội dung tài liệu này thêm vào trạng thái Sẵn sàng

| Hàng | Chữ |
|---|---|
| LUT mất (chỉ khi có) | ⓘ "1 look is missing its LUT and exports without it." — chữ của [06c §6](06c-photo-looks.md), **ngay trên nút xuất** |

- Danh sách preset, Fit/Fill, dung lượng từng dòng, Custom (mở Video Settings), dòng đích ("saved to Photos" / "then
  choose where it goes"): [16 §3–§5](16-export-presets.md). Số MB là ước tính của [10 §5](10-video-settings-and-export.md).

## 4. Trạng thái

| Trạng thái | Hiển thị |
|---|---|
| Sẵn sàng | danh sách preset của [16 §5](16-export-presets.md) + dòng LUT mất (§3) + nút xuất |
| Đang xuất | "Exporting… 62%" + thanh tiến độ theo bề rộng nút xuất + **Cancel Export** chữ đỏ trên nền đỏ tối, cao 48, ở chỗ nút xuất; ✕ ẩn; Back · Undo · Redo, timeline, khung không nhận chạm. **iPad** (`IL5_Export`, `IP_Export`): sheet 700×300 (chỉ khối tiến độ, không còn khoảng trống bên dưới), lưới preset và chân sheet nhường chỗ cho tiến độ ở giữa phía trên: "Exporting 62%" `.title3` semibold, thanh rộng cả cột (652), một dòng `.footnote` "0:24 · H.264 · About 2 min left" (thời gian còn lại khi đã ước được — ≥5% và ≥3 s), **Cancel Export** 240×44 ở giữa, hỏi lại trước khi huỷ ("Cancel Export?" · Keep Exporting); pill Export ở toolbar về nền `fill`. Panel iPhone/Duo: Cancel Export cũng hỏi lại |
| Đang lưu | "Saving to Photos…", không Cancel |
| Xong | Video Studio đóng, viewer hiện video mới ([01 §2](01-render-and-export-pipeline.md)) |
| Lỗi | chữ đỏ nói lỗi + nút xuất trở lại |

## 5. Đường hỏng

- **Cancel** dừng ≤ 1s, xoá file tạm, Photos không thêm gì, về Sẵn sàng.
- **Thiếu chỗ:** trống < 2 × ước tính (file tạm + bản trong Photos) → không bắt đầu:
  "Not enough space to export — about 60 MB needed. Free up space, then try again."
- **Rời app khi đang xuất** → huỷ như Cancel, quay lại thấy "Export stopped when you left ShotDex. Export again to finish."
  *Vì GPU không được vẽ ở nền; huỷ thật thà hơn một file hỏng.*
- **Không được ghi Photos** → "ShotDex can't save to Photos. Allow access in Settings." + Open Settings.
- **Bộ mã từ chối kích thước** (H.264 ở khung dọc 4K) → "This size can't be encoded as H.264 on this device. Switch Codec to HEVC."
- **Project ảnh server:** nút xuất thành "Export…", hàng Đích thành "Choose where it goes next"; file đi tiếp theo
  [FS-17.06](../FS-17-import-from-server/06-edit-and-export.md), không vào Photos.

## 6. Dữ liệu và ràng buộc

| | |
|---|---|
| Đọc | công thức project + cài đặt của [10](10-video-settings-and-export.md); không ghi gì vào project |
| Ghi | file tạm → Photos (asset video mới, index ngay); `photo_metadata` chỉ qua index như mọi asset (BD-02) |
| Bộ nhớ | xuất 4K không vượt trần app (NF-02) |
| iOS 26 vs trước | form sheet và panel giống nhau ở hai nhánh |
| Truy cập | thanh tiến độ đọc "Exporting, 62 percent"; Cancel Export là nút phá huỷ |

## 7. Tiêu chí nghiệm thu

Project mẫu: 5 clip 24,0s (2 ảnh, 3 video 1920×1080) · 16:9 · Fit · 1080p · 30 · H.264. AC đo nội dung Sẵn sàng
(preset, dung lượng từng dòng) nằm ở [16 §8](16-export-presets.md).

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | iPhone, project mẫu | bấm Export ở băng trên | panel "Export Video" mở ở vùng panel, có ✕; **không** có hàng Quality; chưa có tiến độ, chưa export nào chạy; nội dung Sẵn sàng như [16](16-export-presets.md) AC-1 | ⚠️ một phần (khung) — `VideoExportFlowTests.firstTapOpensNeverExports` (Export mở Export Video, `exportState` vẫn idle, recipe không đổi); sim 26.5 (`vs3/out/e1`): panel "Export Video" có ✕, không hàng Quality, chưa có tiến độ; đang xuất "Exporting… 0%" + thanh + "Cancel Export" đỏ trên nền đỏ tối 48 cao, ✕ ẩn, băng trên mờ; **nội dung Sẵn sàng (danh sách preset của FS-12.16 AC-1) và nút "Export for …" 382×50: task 34 của plan captions-compare-presets** — hiện là dòng Custom + nút Export tạm · **Row 20c** dump iPhone `build/intents-loop/row20cd/phone-b/03-export.json`: Export Video · 0:08, ✕ "Close" 360,457 32, năm preset + Custom, nút "Export for YouTube, ~10 MB" 20,796 362×50, không hàng Quality, không tiến độ (không chạm nút xuất). |
| AC-2 | iPhone, Export Video đang mở | chạm dòng Custom | Export Video đóng, Video Settings mở (đường duy nhất từ Export sang Video Settings — không còn hàng tóm tắt) | `VideoExportFlowTests.customOpensVideoSettings` (Export Video mở → dòng Custom → Export Video đóng, Video Settings mở); dòng Custom là đường duy nhất từ Export sang Video Settings — task 46 của plan captions giữ hành vi này |
| AC-3 | project mẫu đổi sang 9:16 · 24 fps | xuất xong | file 1080×1920, 24 khung/giây, track H.264, thời lượng lệch < 1 khung so với 24,0s | `VideoExportSmokeTests.nineBySixteenAt24fps` (9:16 · 24 fps → file 1080×1920, `nominalFrameRate` 24, H.264, 3,0 s lệch < 1/24 s, 72 mẫu khung), `.previewStaysAt30` (project 60 fps: preview vẫn 1/30, bản dựng xuất 1/60) |
| AC-4 | project mẫu đổi sang 60 fps · HEVC | xuất xong | file 1920×1080, 60 khung/giây, track HEVC, thời lượng lệch < 1 khung | `VideoExportSmokeTests.hevcAt60fps` (60 fps · HEVC → file 1920×1080, `nominalFrameRate` 60, track `hvc1`, 3,0 s lệch < 1/60 s); **đỉnh bộ nhớ 4K 60 HEVC 20 clip trên máy thật: chưa đo** · Phần máy thật: danh sách row 30 của `docs/_plans/INTENTS_LOOP.md` (row 20f, 2026-11-25). |
| AC-5 | clip 2 dùng LUT "Kodak 2383" đã xoá | mở Export Video, bấm Export | dòng "1 look is missing its LUT and exports without it." ngay trên nút; xuất chạy tới 100% | một phần: `VideoLUTRendererTests.aMissingFileLeavesTheFrameAlone` |
| AC-6 | đang xuất 62% | bấm Cancel Export | dừng ≤ 1s; thư mục tạm không còn file; Photos không thêm asset; nút Export trở lại | `VideoExportSmokeTests.cancelStopsWithinASecondAndLeavesNoFile` (nguồn hạt nhiễu 20 s, huỷ ở ≥ 50 %: ném `CancellationError` trong < 1 s, thư mục phiên không còn `ShotDex-Video-*.mp4`); writer xoá file ở mọi nhánh huỷ/lỗi; huỷ thì không gọi Photos; sim 26.5: Cancel Export → panel về Sẵn sàng (`vs3/out/e1/42-cancelled.png`) |
| AC-7 | máy còn 40 MB trống, ước tính ~30 MB | bấm Export trong panel | không bắt đầu; hiện "Not enough space to export — about 60 MB needed…" | `VideoOutputSpecTests.spaceCheckNeedsTwiceTheEstimate` (40 MB trống, ~30 MB → cần 60 MB), `VideoExportFlowTests.notEnoughSpaceDoesNotStart` (model không bắt đầu, câu "Not enough space to export — about 60 MB needed. Free up space, then try again."); chỗ trống đọc qua `DiskSpace` (key `…ForImportantUsage`, đã khai trong privacy manifest) |
| AC-8 | đang xuất 30% | về màn Home rồi mở lại app | không có file dở; thấy "Export stopped when you left ShotDex. Export again to finish." | `VideoExportFlowTests.backgroundingCancelsAndExplains` (xuất video 12 s, `didEnterBackground` giữa chừng → huỷ như Cancel, không asset, Export Video hiện "Export stopped when you left ShotDex. Export again to finish."); bỏ background task; file dở bị xoá (E3); **về Home thật trên sim giữa lúc xuất: chưa chụp** |
| AC-9 | quyền ghi Photos bị từ chối | xuất xong phần encode | "ShotDex can't save to Photos. Allow access in Settings." + Open Settings; file tạm bị xoá | `VideoExportFlowTests.photosDeniedSaysWhatToDo` (`importFile` tiêm ném `PHPhotosError.accessUserDenied` → `VideoSaveError.photosAccessDenied`, file tạm bị xoá; câu "ShotDex can't save to Photos. Allow access in Settings." + nút Open Settings) |
| AC-10 | Duo trong 951×669 | chạm Export (829, 622), rồi chạm lại đúng chỗ đó | lần một mở cột Export Video, chưa xuất; lần hai bắt đầu xuất; nút không dời chỗ | ⚠️ một phần — `VideoExportFlowTests.secondTapWithinHalfASecondIsIgnored` (lần 1 mở Export Video, lần 2 sau 0,3 s bị bỏ qua, sau 0,6 s xuất); stand-in Duo trong (`vs3/out/e9`): chạm Export (823,5, 621, 83,5×40) → cột Export Video, nút không dời chỗ (dump trước/sau giống nhau), cột không có nút xuất thứ hai; **lần chạm thứ hai trên máy và Duo ngoài y 556: chưa chụp** (xuất thật ghi vào thư viện sim dùng chung; màn ngoài không có stand-in) |
| AC-11 | project từ ảnh server | bấm "Export…" | xuất xong mở sheet xuất của FS-17.06; Photos không thêm asset | `ServerComposeToolTests.videoOfServerPhotosExportsToAFile` (xuất xong ra file trong thư mục phiên, không asset Photos), `VideoExportFlowTests.serverRunDestinationRow` (nút "Export…", dòng đích "Choose where it goes next"); panel Export Video mở sheet FS-17.06 khi file xong |
| AC-12 | trạng thái **Đang xuất**: board `P7_Export` và `IL5_Export` · `DI6_Export` · `IP_Export` · `DC_Export` sau khi vẽ lại thành Đang xuất (§8) | `design-parity` | mọi phần tử đặt tên lệch ≤ 2pt | ⚠️ một phần — khung iPad (khối M, M12, 2026-10-05): `VideoStudioSettingsTests.theIPadExportSheetIs700By620` (700×620 sẵn sàng, ×572 đang xuất, Cancel Export 180×44, thanh 360×6); dump `ipad-vs-export.json` iPad Pro 13" ngang: sheet (338, 206) 700×620, Close (978, 222) 44, nút Export (744, 768) 270×44 — khớp `IL5_Export`/`F8_IL_ExportPresets` 0pt; pill Export toolbar về `fill` khi sheet mở (ảnh). **Trạng thái Đang xuất chưa chụp** (export thật trên sim quá nhanh để giữ khung); Duo, iPhone chưa |
| AC-13 | iPad 1376×1032 và Duo trong 951×669, project mẫu | mở Export Video, dump | không phần tử nào tên "Quality"; không có bộ chọn độ phân giải riêng — độ phân giải chỉ hiện trong dòng thông số preset ([16 §3](16-export-presets.md)); iPad: dòng Custom mở Video Settings | ⚠️ một phần — iPad Pro 13 26.5 (`vs3/out/e10`): sheet Export Video chỉ có dòng Custom (độ phân giải nằm trong dòng thông số "1440×1080 · 30 fps · H.264"), không "Quality", không bộ chọn độ phân giải; Custom mở Video Settings; Duo trong (dump `vs3/out/e9/51-duo-export-buttons.json`): không phần tử "Quality"/"720p"/"1080p"/"4K"; **dump iPad đầy đủ và sheet rộng 700 kiểu Mac: chờ bố cục iPad kiểu Mac** |
| AC-14 | bộ mã H.264 từ chối kích thước (writer tiêm trong test; máy thật: 9:16 · 4K · H.264 nếu bị từ chối) | Export | không file dở; "This size can't be encoded as H.264 on this device. Switch Codec to HEVC."; codec **không** tự đổi; nút xuất trở lại | ⚠️ một phần — `VideoExportSmokeTests.refusedH264SizeSaysSwitchToHEVC` (writer H.264 ở khung 16384² — bộ mã từ chối — ra câu "This size can't be encoded as H.264 on this device. Switch Codec to HEVC.", không file dở, codec vẫn H.264); lỗi bộ mã H.264 ở khung lớn hơn diện tích 1080p ánh xạ sang câu này; **máy thật iPhone 17 + iPad 9:16 · 4K · H.264: chưa đo** · Phần máy thật: danh sách row 30 của `docs/_plans/INTENTS_LOOP.md` (row 20f, 2026-11-25). |

**Chưa chứng minh được:** AC-1 → AC-4, AC-6 → AC-14; AC-5 một phần.

## 8. Đã chốt (2026-10-03) và rủi ro

**Export không có hàng Quality 1080p / 4K.** Độ phân giải chỉ chỉnh ở RESOLUTION của Video Settings (Custom) hoặc
đi theo preset. *Vì một giá trị chỉ có một chỗ chỉnh (DESIGN §1 mục 3).*

**Sẵn sàng là của FS-12.16** (chốt 2026-10-03). Board: `P7_Export` giữ (đang xuất); `IL5_Export`, `DI6_Export`,
`IP_Export`, `DC_Export` vẽ lại thành trạng thái **Đang xuất** của máy đó (Sẵn sàng của chúng là `F8_IL` / `F8_DI` /
`F8_IP` / `F8_DC`); `P7_ExportReady` bỏ — Sẵn sàng iPhone là `F8_P_ExportPresets`.

| Rủi ro | Xử lý |
|---|---|
| Chạm hai lần trên Duo dễ thành xuất nhầm khi người dùng chỉ muốn xem | lần một chỉ mở cột; lần hai phải cách lần một ≥ 0,5s mới tính |
