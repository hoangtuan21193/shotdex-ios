# FS-28 — Resize, Export, RAW và ảnh đã sửa từ trước

`FS-28` · `ShotDex/Features/Editing/CompressionScreen.swift` · `ShotDex/Features/FileExport/` · render core ở `ShotDexKit`
· cập nhật 2026-12-27

**Một câu:** những việc app vẫn làm với hình của một tấm ảnh sau khi bỏ trình sửa ảnh: thu nhỏ, xuất ra folder,
nói rõ RAW nào iOS chưa đọc được, và vẽ đúng ảnh đã sửa từ trước.

## Các phần

| # | Phần | Trả lời |
|---|---|---|
| 01 | [Resize](01-resize.md) | preset, preview, chạy cả mẻ, xoá bản gốc |
| 02 | [Xuất ra folder](02-export-to-files.md) | Export… ra Files, ổ ngoài, server đã lưu; mẫu tên file, trùng tên |
| 03 | [Xuất ra folder: chạy mẻ và AC](03-export-acceptance-criteria.md) | tiến độ, iCloud cuốn chiếu, đường hỏng, 19 AC |
| 04 | [RAW iOS chưa đọc được](04-unsupported-raw.md) | phán quyết theo máy × bản iOS, dấu trên lưới, câu báo, cặp RAW+JPEG |
| 05 | [Ảnh đã sửa từ trước](05-earlier-edits.md) | vì sao mọi tầng render ở lại, recipe nằm đâu, Live Photo, hồ sơ màu |

Đặt chữ, hình, nét vẽ lên ảnh: [Markup (FS-05)](../FS-05-markup/README.md). Nén video:
[FS-24](../FS-24-video-compress.md).

## Mã cũ

Bốn phần đầu dời từ FS-03 ngày 2026-12-27, số AC giữ nguyên: FS-03.07 → FS-28.01 · FS-03.07b → FS-28.02 · FS-03.07c → FS-28.03
· FS-03.04b → FS-28.04. Phần còn lại của FS-03 (trình sửa ảnh), FS-04 (màu), FS-12 (Video Studio, Quick Video) và EX-05 đã xoá
cùng tính năng. Comment trong code của phần render còn ghi mã đó; đọc lại bằng
`git show before-library-focus-delete:docs/02-functional-spec/FS-03-photo-editor/<file>`.
