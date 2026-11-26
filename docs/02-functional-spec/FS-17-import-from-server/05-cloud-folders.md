# FS-17.05 — On Local Network và On Cloud (folder qua app Files)

`FS-17.05` · `Features/ServerImport/OnCloudScreen.swift` · `Data/Sources/FileServer/FilesFolderClient.swift`
· `Features/Albums/AlbumsScreen.swift` · cập nhật 2026-09-27

**Một câu:** Utilities tách thành **On Local Network** (NAS/máy tính) và **On Cloud** (một folder bất kỳ của Dropbox,
Google Drive, OneDrive, iCloud Drive… chọn qua app Files); folder cloud duyệt, Import, upload như một connection.

Nguồn: [intent](../../_intents/2026-09-27-cloud-folders.md).

## 1. Utilities

| Hàng | Glyph | Mở |
|---|---|---|
| **Local Network** (thay "On Server") | `server.rack` | màn On Server hiện nay, tiêu đề **Local Network**: connection SMB/SFTP/WebDAV + Uploaded from This Device |
| **Cloud Folders** | `cloud` | màn Cloud (§2) |

Tên người dùng chọn là "On Local Network" / "On Cloud"; thẻ Utilities rộng 190pt cắt còn "On Local Networ" (đo 2026-09-27,
iPhone 17) nên bỏ chữ "On" ở cả hai. Hàng cloud ghi **Cloud Folders** (C6, 2026-10-02): "Cloud" trần cùng glyph iCloud
đọc ra là iCloud Photos, trong khi hàng này là folder của Dropbox/Drive/OneDrive.

Glyph `cloud` là mây trơn, không logo iCloud. *Vì* `folder` đã là glyph folder trên server (DESIGN §8).

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-C6 | tab Collections, Utilities hiện trên iPhone 17 (thẻ 190pt) | nhìn hàng cloud | nhãn đọc trọn "Cloud Folders", không cắt; glyph là mây trơn, không phải logo iCloud; VoiceOver đọc "Cloud Folders" + mô tả Dropbox, Google Drive (C6) | ⚠️ chưa có |

Cả hai luôn hiện, kể cả khi chưa có gì — màn trống nói nó dùng để làm gì.

## 2. Màn On Cloud

- Rỗng: "Browse and import photos from Dropbox, Google Drive, OneDrive or iCloud Drive, and upload to them. The
  service's app must be installed." + nút **Add Cloud Folder**.
- Có: section **Cloud Folders**, mỗi hàng: tên, dưới là đường dẫn trong dịch vụ (`FileServerRow`); chạm → màn duyệt
  (FS-17.01) ở folder đó; nhấn giữ/vuốt → **Rename** / **Remove** (bỏ khỏi ShotDex, không xoá gì trong cloud).
  Remove hỏi bằng **alert hai nút** **Remove** đỏ + **Cancel**, câu "ShotDex stops using this folder. Nothing in the
  cloud or in your library is deleted." — không dùng hộp kiểu action sheet (iOS 26 ẩn Cancel của nó). AC-89 ở FS-17.03.
  Toolbar **+** = Add Cloud Folder. Hàng **Uploaded from This Device** như On Local Network.
- **Add Cloud Folder** → trình chọn folder của hệ thống (Files). Chọn xong → hộp **Save Connection** (FS-15.04 §3 bước
  4) với Name = tên folder và công tắc Add to Collections; Save → lưu.
- Folder cloud được lưu như một connection giao thức **Files**: bookmark security-scoped của folder, không host/mật
  khẩu. Dịch vụ đọc từ đường dẫn: `CloudStorage/<Dịch vụ>` → Dropbox, Google Drive, OneDrive…; iCloud Drive; folder
  ngay trên máy (Files › On My …) → tên **theo máy đang chạy**: `On My iPhone` (cả Duo), `On My iPad`, `On My Mac`
  (app iPad chạy trên Mac), `This Mac` (app Mac) — cùng chữ với badge ở Settings › Sources (`SourceRowText.onDeviceName`,
  row 29g4); vị trí folder Export… (FS-03.07b §4) dùng cùng chữ. Bookmark hết hạn/folder không còn → màn duyệt báo "ShotDex can't open this folder anymore. Add it again." + nút
  **Add Again**.

## 3. Duyệt và thao tác

- Cùng màn FS-17.01: lịch sử ‹ ›, menu tiêu đề **chỉ lên tới folder đã chọn** (gốc = folder đó, không ra ngoài),
  Icons/List, Sort, Show All Files, New Folder, Rename, Delete (có hỏi), Import to Library, ô Collections.
- Thumbnail: hỏi hệ thống (QuickLook) — dịch vụ tự trả thumbnail, **không tải trọn file**. Ảnh chỉ có trên cloud vẫn
  hiện ô; không có thumbnail → icon định dạng.
- **Date Taken** với ảnh chưa tải về máy: dùng ngày sửa (đọc EXIF phải tải cả file).
- Import to Library: tải file qua app của dịch vụ (NSFileCoordinator), kiểm như FS-17.02.
- Dung lượng ở footer: không có (dịch vụ không trả qua Files).

## 4. Upload

- Folder cloud có trong **Upload to ▸** như connection khác; luồng FS-15.02 giữ nguyên (ghi `.shotdex-part`, đọc lại
  kiểm SHA-256, đổi tên). File được giao cho app của dịch vụ, nó tự đồng bộ lên cloud sau — ShotDex kiểm bản nằm trong
  folder của dịch vụ trên máy.

## 5. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-45 | chưa có connection nào | mở Utilities | có **Local Network** và **Cloud**, không bị cắt; mỗi màn trống có câu giải thích + nút thêm | ảnh `scripts/cloud-folders.json` (`10-utilities`, `20-on-cloud-empty`, iPhone 26.5) |
| AC-46 | folder cục bộ `Cloud/Trip` chọn qua bookmark | lưu | dòng connection giao thức `files`, `bookmark` khác nil, không mật khẩu trong Keychain; đọc lại bookmark ra đúng folder | `FilesFolderClientTests.bookmarkRoundTrip` ✅ |
| AC-47 | folder có `a.JPG`, `b.CR3`, `x/`, `.hidden` | liệt kê qua client Files | 2 ảnh + 1 folder, dot file ẩn; New Folder/Rename/Delete/upload `.part`→tên thật chạy trên đĩa | `FilesFolderClientTests.listsAndEdits` + `.uploadVerifiesAndRenames` ✅ |
| AC-48 | đường dẫn `..` hoặc tuyệt đối | client Files | bị từ chối (không ra ngoài folder đã chọn) | `FilesFolderClientTests.staysInsideTheFolder` ✅ |
| AC-49 | folder cloud | mở menu tiêu đề | gốc là folder đã chọn, không có cấp trên | `ServerBrowserModelTests.cloudRootIsThePickedFolder` ✅ |
| AC-50 | folder cloud trong Upload to ▸ | đẩy 2 ảnh | 2 file trong folder, SHA-256 khớp, không `.shotdex-part` | `FilesFolderClientTests.uploadVerifiesAndRenames` ✅ + upload qua sheet trên iPhone 16 Pro 18.6 (2026-09-30, chạm tay): Upload to ▸ CloudTest → "Uploaded 2 photos (840 KB) to CloudTest"; 2 file trong On My iPhone › CloudTest, SHA-256 = dòng lịch sử, không `.shotdex-part` |
| AC-51 | iOS 26.5 + 18.6 | Add Cloud Folder bằng On My iPhone (thay Dropbox trên simulator) | trình chọn hiện, chọn folder → Save Connection → hàng mới, duyệt thấy ảnh | ảnh `scripts/cloud-folders.json` (`40`→`70-browse-cloud`, iPhone 26.5: On My iPhone › CloudTest, thumbnail QuickLook); iPhone 16 Pro 18.6 (2026-09-30, chạm tay + `Tools/sim-shot`): trình chọn → On My iPhone › CloudTest → Open → Save Connection → hàng CloudTest → lưới 6 ảnh; Dropbox/Google Drive thật ⚠️ chỉ máy thật |
