# FS-03.14c — Xuất, chia sẻ, nhận look và menu giữ lâu

`FS-03.14c` · `ShotDex/Domain/Editing/LookPresetStore.swift` · nhận từ ngoài đã bỏ 2026-12-27
(target mới) · `ShotDexTests/LookFileCodecTests.swift` · cập nhật 2026-09-28

**Một câu:** mỗi look rời máy thành một file, về máy khác bằng một chạm, và mọi ô Presets / My Looks / LUTs
đổi tên, chia sẻ, xuất, xoá được bằng một lần giữ lâu. Tổng quan: [FS-03.14](14-lightroom-preset-exchange.md).

## 1. Export As

Menu giữ lâu của một ô → **Export As ▸** ba định dạng; file đi ra qua share sheet của hệ thống (Save to
Files, AirDrop…). Tên file = tên look, bỏ ký tự cấm trong tên file.

| Định dạng | Nhãn trong menu | Mang gì | Độ trung thực |
|---|---|---|---|
| `.shotdexlook` | ShotDex Look | JSON UTF-8: định danh định dạng, **schema version 1**, tên, nguồn, ngày tạo, toàn bộ lát cắt look, tập thông số đã đặt (look nhập — 14b §1), bảng LUT nhúng | **100%** — nhập lại ra recipe bằng nhau từng trường |
| `.xmp` | **Export XMP Preset** | thẻ `crs:` theo chiều ngược của [14b §2](14b-lightroom-mapping.md#2-bảng-thẻ); Lens Correction bật → `LensProfileEnable`=1 + `LensProfileSetup`="Auto" | gần đúng |
| `.cube` | LUT | LUT 33³ trong sRGB nướng từ **phép theo từng pixel** (tone, curve, màu, film look, LUT) | chỉ phần màu |

- Look dùng một **LUT đã nhập** → `.shotdexlook` nhúng bảng `.cube` của LUT đó (33³ ~1 MB văn bản).
  Máy nhận thêm LUT vào My LUTs; look trỏ tới bản vừa thêm.
- Trước khi xuất `.xmp` / `.cube`, sheet xuất liệt kê **một dòng** thứ không đi theo: "Film look Velvia,
  Brilliance and Clarity don't carry into a .cube". Không có gì mất thì không có dòng.
- Sheet xuất `.xmp` luôn có hai dòng: "Export presets in XMP format for use with Adobe Lightroom." và
  "ShotDex is not affiliated with or endorsed by Adobe." ([tổng quan §7](14-lightroom-preset-exchange.md#7-tên-thương-hiệu)).
- `.cube` không mang phép nhìn điểm lân cận (Clarity, Texture, Dehaze, Sharpen, NR, Grain, Vignette,
  hình học): một LUT không biểu diễn được chúng.

## 2. Share

- **Share…** trên một ô → share sheet với **đúng một** file `Tên.shotdexlook`. Mỗi lần chia sẻ một look;
  không có chọn nhiều, không có file gói.
- File **không mang ảnh nào**: không ảnh xem trước, không thumbnail. Máy nhận tự render ô look từ ảnh của
  chính họ. *Vì* ảnh xem trước là một tấm ảnh riêng rời máy mà người dùng có thể không để ý.

## 3. Menu giữ lâu

- Giữ lâu **bất kỳ ô nào** ở Presets, My Looks hay LUTs → **Rename · Share · Export As · Delete**.
- **Delete không hiện** với preset có sẵn trong app. Delete giữ như hôm nay: một chạm trong menu, không hỏi lại.
- Rename theo luật tên của Save Current (trim, tên trắng bị từ chối), nhưng **không ghi đè**: tên đã có →
  từ chối, "A look named 'Look 2' already exists".
  - Ô tên điền sẵn gợi ý kèm hậu tố **"(2)"** ("Look 2 (2)"; đã có thì "(3)"…) — chốt E8, [DECISIONS](../../../.planboard/plans-deviations/DECISIONS.md).
- Share / Export As một ô LUT xuất look chỉ gồm LUT đó ở 100%; `.shotdexlook` nhúng bảng như §1.
- Không có màn quản lý look, không chọn nhiều, không kéo sắp xếp. Thứ tự: [§6](#6-kho-look).

## 4. Nhận — đã bỏ 2026-12-27

ShotDex không còn nhận look từ ngoài: không mở file look từ AirDrop, Files, Messages hay Mail, không còn extension
"Add to ShotDex", không còn hộp thư chờ và banner nhận look. File look chỉ còn vào qua Import trong editor.

**Banner cấp app** (`AppBannerModel`) vẫn còn cho các việc khác: hiện trên mọi màn, đậu trên panel/tab bar, có thể kèm một
nút (Undo, Try Again); chỉ bề mặt trên cùng — màn xuất hiện sau cùng — vẽ nó.

## 5. Khai báo loại file — đã bỏ 2026-12-27

`ShotDex/Info.plist` không khai loại tài liệu nào. Loại xuất duy nhất còn lại là `com.hoangtuan.shotdex.asset-identifier`
(kéo thả ảnh trong app).

## 6. Kho look

- **Một file JSON trong Application Support** cộng một thư mục ảnh, cùng khuôn kho LUT đã nhập.
- Mỗi look: tên, nguồn (ShotDex / Imported), ngày tạo, mã lượt nhận (cho Undo), file preset gốc nếu có (14b §5),
  và với look nhập: tập thông số preset có ghi (14b §1, chốt E6).
- Thư mục ảnh chứa thumbnail ô look do máy **tự render** — không bao giờ vào file chia sẻ.
- Thứ tự: **mới nhất trước**. Look mới (Save Current, nhập, nhận) vào đầu; Save Current đè cùng tên đưa look
  lên đầu như hôm nay ([FS-03.02 §9](02-film-simulation-and-presets.md#9-my-looks)).
- Không chạm `photo_metadata` ([BD-02](../../01-basic-design/BD-02-database-design.md)); kit và extension không
  đọc kho.

## 7. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-c1 | look Classic Chrome 70%, curve 3 điểm, Shadows wheel hue 200 | Export As `.shotdexlook`, xoá look, nhập lại file | recipe nhập lại bằng recipe gốc từng trường | ✅ `LookFileCodecTests.roundTripIsExact` (+ `anImportedLUTTravelsInsideTheFile`) |
| AC-c2 | `.shotdexlook` schema version 2 | nhập | ✕ "Made with a newer ShotDex — update the app to add it"; không thêm look | ✅ `LookFileCodecTests.newerSchemaIsRefusedWithReason` |
| AC-c3 | look Exposure +0.50, Lens Correction bật, film look Velvia | Export XMP Preset | file có `crs:Exposure2012`="+0.50", `LensProfileEnable`="1", `LensProfileSetup`="Auto", không thẻ film look; sheet có dòng "Film look Velvia doesn't carry", câu giải thích và dòng "not affiliated with or endorsed by Adobe" | ✅ `LookExportXMPTests.writesCrsAndDropsFilmLook` (+ `theTableRunsBackwards`) · `looks-context-menu.json` (sheet Export XMP Preset: dòng "Film look Velvia / Vivid doesn't carry into an .xmp", câu giải thích, dòng "not affiliated with or endorsed by Adobe") |
| AC-c4 | look Mono + Clarity +40 | Export As `.cube` rồi áp cube lên ảnh thử | 33³; sai lệch trung bình ≤ **1/255** so với render ShotDex của riêng Mono | ✅ `LookExportCubeTests.bakesColourOnly` (+ `identityLookIsTheIdentityTable`) · `looks-menu-formats.json` (sheet Export LUT) |
| AC-c5 | Presets có preset sẵn "Velvia"; My Looks có "Golden" | giữ lâu từng ô | "Golden": Rename · Share · Export As · Delete; "Velvia": Rename · Share · Export As, không Delete | ✅ `looks-context-menu.json` (giữ lâu Velvia: Rename · Share… · Export As, không Delete; "Golden": thêm Delete) · `LookPresetStoreTests.builtInRenamesOnThePanelOnly` |
| AC-c6 | có "Golden" và "Look 2" | Rename "Golden" thành "look 2" | từ chối kèm thông báo; ô tên gợi ý "look 2 (2)"; hai look giữ nguyên | ✅ `LookPresetStoreTests.renameRefusesATakenName` |
| ~~AC-c7…AC-c11~~ | nhận look từ ngoài | — | — | bỏ 2026-12-27 cùng extension và hộp thư (§4) |
| AC-c12 | ảnh đang mở là một JPEG 24 MP; look "Golden" | Share "Golden" | file chỉ có các trường của §1, không dữ liệu ảnh nào; cỡ file < 10 KB | ✅ `LookFileCodecTests.sharedFileCarriesNoImage` |
