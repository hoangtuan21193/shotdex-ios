# FS-18.03 — Bản sửa đã lưu và xuất

`FS-18.03` · tier D · board `MAC_Export` · cập nhật 2026-12-27

**Một câu:** Mac xuất ảnh kèm bản sửa đã lưu bằng sheet Save and Export; bản sửa ảnh thư mục nằm trong thư viện và
sidecar, không bao giờ trong file.

> Trình sửa ảnh trên Mac (§1, §3 cũ) đã xoá 2026-12-27 ([01](01-window-and-navigation.md) §5a, AC-299). Số mục giữ
> nguyên vì mã và tài liệu khác trỏ tới §2, §4, §5.

## 2. Bản sửa nằm ở đâu (D16)

| Ảnh | Nơi giữ bản sửa | Ai ghi trên Mac |
|---|---|---|
| Thư mục, ổ ngoài, NAS | recipe trong thư viện, chép ra sidecar `.xmp` (FS-19) | Rotate, Revert to Original… |
| Thư viện Photos | bản sửa của Photos kèm recipe ShotDex (`MacPhotosEditing`) | Rotate, Revert to Original… |

- File ảnh gốc ở thư mục **không bao giờ bị ghi**; hash nội dung không đổi khi sửa (FS-19).
- Ảnh đã sửa từ trước giữ nguyên look, xoay thêm vẫn giữ, và Revert được. Rotate: [01b](01b-menus-shortcuts-and-drag.md) §2.
- **Demo:** `-ShotDexSection editPhotos` biến mọi ảnh demo thành ảnh chỉ có trong Photos và mở viewer; bản sửa ghi vào bộ
  nhớ của lần chạy (`MacDemoPhotosEditor`), **không bao giờ gọi PhotoKit**. `-ShotDexDemoDoneFails` làm lần ghi hỏng.

## 4. Sheet Save and Export (D16, D17)

Mở bằng **File › Save and Export… ⇧⌘E** cho ảnh đang mở trong viewer hoặc **một** ảnh đang chọn (không ảnh nào hay nhiều
ảnh: dòng menu mờ). Sheet ≤ **640×560**, thân cuộn.

| Khối | Ô |
|---|---|
| Đầu | "Save and Export", dòng "DSCF4127.RAF · Fujifilm X-T5 · in “2026 Japan”", popup Preset |
| Output | segmented **Save as Copy · Export Files** — **không có "Save Edit"** (D16) |
| Destination | Save To (folder gần đây, connection server đã lưu, Choose…) · Date Folders · If a File Exists (Keep Both · Replace · Skip) |
| File Name | mẫu tên với token (Original Name, Date, Time, Camera, Lens, Number), dòng ví dụ "2026-09-28_Kyoto_001.jpg" |
| Photo | Export As · Version · Size (danh sách Resize preset) · Format · **Color Space** · Quality |
| Watermark | Add Watermark · preset · Text · Placement · Size · Opacity · ảnh xem trước |
| Metadata | ba mức của [FS-08.06](../FS-08-settings/06-share-metadata-privacy.md) |
| Chân | **Save Preset…** sát trái · Cancel · **Export**; dòng "1 photo · about 1.1 MB · 412 GB free on “T7”" |

- **Save as Copy**: ảnh thư mục, ổ, NAS → file **`‹tên› (edited).jpg`** cạnh ảnh gốc (đuôi theo Format); ảnh Photos →
  asset mới trong Photos (như Save Copy của iOS).
- **Export Files**: ghi vào folder đã chọn. Câu dưới segmented: "Export Files writes to the folder you
  choose; the original stays as it is."
- **Color Space** (D17): popup **Original · sRGB · Display P3 · Adobe RGB**, mặc định **Original** ("keeps the photo’s
  profile"). Theo NF-05 việc này cũng làm được trên iPhone/iPad: luật "không có picker color space" của
  [FS-03.04](../FS-03-photo-editor/04-raw-and-render-graph.md) bỏ ở mọi thiết bị.
- Settings › Export ghi: "Exports keep the original’s color profile unless you pick sRGB, Display P3 or Adobe RGB
  in the Export sheet."
- Chạy, Cancel, trùng tên, đích đầy, đích mất kết nối: luật của [FS-03.07b](../FS-03-photo-editor/07b-export-to-files.md)
  và [FS-03.07c](../FS-03-photo-editor/07c-export-acceptance-criteria.md). Tiến độ nằm trong Activity, không modal.

### 4a. Đã dựng (row 39, 2026-11-17, board `MAC_Export`)

- **Không cần editor (2026-12-27):** mã nằm ở `ShotDexMac/Export/`. `MacExportModel` nhận id ảnh, tìm ảnh người dùng đang
  thấy (`MacPictureSource`, dùng chung với Resize) và bản sửa đã lưu, render bằng `PhotoRenderService` riêng. Version Original và Unmodified Original đọc file gốc chưa sửa. Không xuất được thì chân
  sheet nói lý do: bản sửa không đọc được (bản gốc vẫn xuất được), ảnh chỉ ở server, ảnh còn trên cloud, ổ rút, Photos
  không trả ảnh. Video: báo "Save and Export works on photos. Videos can’t be exported here."
- **Lối vào:** File › **Save and Export… ⇧⌘E** (viewer, hoặc một ảnh chọn trong lưới). Sheet
  640×560, luôn tối; thân cuộn, hai cột 286pt (trái Destination + Photo, phải File Name + Watermark).
- **Đầu:** "Save and Export", dòng `tên · máy · in “nguồn”`, popup **Preset** (Custom khi lựa chọn không khớp preset nào).
  Segmented **Save as Copy · Export Files** (`MacEditorSegments`), câu giải thích đổi theo lựa chọn — Save as Copy ghi
  luôn tên sẽ ra (`DSCF4127 (edited).jpg`).
- **Save as Copy:** Destination chỉ một dòng — "Beside the original", hay "Photos Library" khi ảnh chỉ có trong Photos;
  không có File Name, Export As, Version (bản copy luôn là bản đã sửa, đúng tên `(edited)`). Photo (Size · Format · Color
  Space · Quality · Metadata) và Watermark vẫn áp dụng. Ghi bằng `OutputNaming.editedCopy` cạnh file trong thư mục (` (2)`
  khi trùng), kể cả khi ảnh đó cũng có trong Photos; ảnh chỉ có trong Photos → ảnh mới trong Photos
  (`PhotoLibraryService.saveImageFile`), không file nào ghi cạnh bản tạm.
- **Export Files:** Save To (≤ 5 folder gần đây, `ExportFolderStore`), dòng Folder (`Ổ › Folder`, ổ trong máy cũng gọi
  bằng tên ổ, ví dụ `Macintosh HD › Exports`) + **Choose…** (trình chọn folder của hệ thống), Date Folders (ví dụ
  `2026/2026-09-28` bên cạnh), If a File Exists. Photo thêm **Export As** (Unmodified Original ẩn các hàng render, ghi
  câu "Original files are copied as they are…"). File Name: popup ba mẫu dựng sẵn + Custom, ô mẫu (token dạng
  `{date}`), 8 chip `FileNameChip.all` xếp theo dòng, dòng "Example:". Tên, trùng tên, Date Folders đi qua
  `FileExportPlan.make` như iPhone; Replace hỏi một lần ("Replace 1 file in “Exports”?") trước byte đầu, và thay file
  cũ bằng `replaceItemAt` (file cũ chỉ mất khi file mới đã đủ). **Ảnh gốc không bao giờ bị ghi đè:** xuất vào chính
  folder của ảnh mà tên trùng tên gốc, hay trùng JPEG máy ghi cạnh RAW, thì luôn đánh số (Keep Both), so theo định danh file (symlink, hai đường mount
  cùng một folder vẫn nhận ra), và lần ghi nào trỏ đúng vào file gốc đều bị chặn. Chân sheet nói trước: Skip sẽ bỏ ảnh
  này, hay tên sẽ được đánh số để giữ tên gốc.
- **Bookmark trên Mac:** `ExportFolderStore` tạo và mở bookmark `.withSecurityScope` (sandbox); iOS giữ như cũ.
- **Watermark:** Add Watermark, **Edit…** (popover: một ô chữ, Save tạo hoặc sửa preset chữ trong
  `SignaturePresetStore`; token `{camera}`… được điền theo ảnh), Text (preset), Placement (9 vị trí), Size, Opacity
  (`WatermarkPlacement`), thẻ xem trước: ảnh nhỏ có dấu + dòng `2048 × 1365 px · JPEG 80% · about 1.1 MB`. Bật Add
  Watermark mà chưa có chữ thì Export mờ.
- **Chân:** Save Preset… (đặt tên; trùng tên thì ghi đè), dòng `1 photo · about 1.1 MB · 412 GB free on “T7”`
  (ổ rút: "Connect “T7” or choose another folder."), Cancel, **Export** / **Save Copy** (accent). Export mờ thì chân
  sheet nói vì sao bằng chữ đỏ: chưa có folder, ổ rút, folder mất, mẫu tên rỗng, watermark chưa có chữ hay không còn chữ
  nào cho ảnh này, một lần export trước còn đang ghi.
- **Chạy:** sheet đóng ngay; render (`render` → `resize` → dấu → Color Space → `write`) chạy ngoài main actor trên một
  renderer riêng, ghi tên tạm `.‹tên›.‹số›.shotdex-part` rồi đổi tên;
  Date Folders chỉ được tạo lúc ghi. Toolbar của viewer và lưới (toàn màn hình: toast): "Saving…" + **Stop** (huỷ,
  xoá file tạm, ghi "Stopped — nothing was written."); xong thì "✓ Saved" + nút folder (Show in Finder; tên file ở
  tooltip, tự ẩn sau 20 s), hoặc **Not Written** / **Not Exported** (đỏ) — bấm vào mở popover lý do bằng lời có việc
  cần làm (Skip, ổ đầy, folder chỉ đọc, ổ rút, không render được, tên là ảnh gốc) — ở lại tới khi bấm ✕. Ghi chú thuộc về lần
  export, đổi ảnh không làm mất. Activity › Background: "Exporting DSCF4127.RAF" khi đang ghi; lỗi thì thành "Couldn't
  export DSCF4127.RAF" kèm lý do, ở lại tới lần export sau. ⌘Q khi đang ghi thì hỏi trước (01 §5b).
- Ảnh chỉ trong Photos: xong thì "✓ Saved to Photos". Một lần export một lúc.
- **Mở khoá (FS-27):** có bản sửa của ShotDex thì cả hai lối ra qua `PaidAction.photoExport`; ảnh chưa sửa và bản gốc miễn phí.
- **Nhớ:** lựa chọn của sheet (`mac.export.choices`) và preset (`mac.export.presets`) trong UserDefaults; Metadata luôn
  bắt đầu từ mức của Settings, Version luôn Edited (như iPhone).
- **Chưa dựng:** watchdog cho ổ rút giữa lúc ghi (iPhone bỏ sau 2 s; Mac chờ hệ thống báo lỗi — Stop vẫn bấm được),
  xuất nhiều ảnh (sheet là của một ảnh), connection server
  trong Save To, editor watermark đầy đủ (logo, nhiều lớp — Edit… chỉ sửa chữ), chip token
  nằm trong ô như board (ô là chữ `{date}`), lựa chọn Live Photo Video.

## 5. File sinh ra: chỗ và tên

| Lệnh | Ghi vào | Tên |
|---|---|---|
| Save as Copy | cạnh ảnh gốc (ảnh Photos: asset mới trong Photos) | `‹tên› (edited).‹đuôi›` |
| Combine Photos | cạnh **khung đầu** của bộ (Save To: Same Folder as Frames) | `‹tên khung đầu› (‹chế độ›).jpg`, ví dụ `DSC09812 (Panorama).jpg` |
| Collage | Save To trong sheet Export: cạnh **ảnh đầu** (ảnh Photos: asset mới trong Photos) hay folder đã chọn | `‹tên ảnh đầu› (Collage).jpg` |
| Resize | Save To trong inspector, mặc định Pictures › ShotDex Resized; không bao giờ thư mục nguồn | tên gốc |
| Export Files | folder đã chọn trong sheet | mẫu tên của sheet |

- Trùng tên ở đích: thêm **" (2)"**, " (3)"… trước đuôi (`DSCF4127 (edited) (2).jpg`), trừ khi sheet đặt Replace / Skip.
