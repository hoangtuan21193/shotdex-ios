# FS-18.01b — Menu bar, phím tắt, chuột phải, kéo thả

`FS-18.01b` · board `MAC_MenuBar` · `MAC_ContextMenu` · `MAC_Collections` · cập nhật 2026-10-04

**Một câu:** mọi lệnh có một dòng trên menu bar với một phím cố định; toolbar giữ phần hay dùng, chuột phải giữ
phần theo ngữ cảnh.

## 1. Luật

- **Mọi lệnh ở toolbar hay inspector đều có dòng trên menu bar.** Dòng không áp dụng được thì mờ, không ẩn.
- Thứ tự menu: **ShotDex · File · Edit · View · Image · Go · Window · Help**.
- **Một danh sách phím duy nhất** dựng cả menu, tooltip và bảng Keyboard Shortcuts (Help › ⌘/). Tooltip ghi phím.
- Phím do ShotDex đặt không dùng ⌃ (⌃⌘F, ⌃⌘S của hệ thống giữ nguyên). Thứ tự modifier ⌃⌥⇧⌘.
- Undo ghi tên việc vừa làm ("Undo Rotate").
- Lệnh có tên giống nút của nó: ⌘⌫ ghi đúng chữ của nút xoá trên màn đang mở; tên đích xoá theo FS-19.
- Lệnh xoá tấm Reject đặt tên theo đích, menu và nút Cull cùng chữ: có file đi Thùng rác → **Move N Rejected…**;
  chỉ ảnh Photos → **Delete N Rejected…** ([FS-01.12b](../FS-01-library/12b-culling-pass.md)); chỉ ảnh NAS → **Hide N Rejected…**.
- Khi **Video Studio** là cửa sổ chính: menu **Image** đổi thành **Clip**, ⌘E là **File › Export…**, Image › Edit tắt.

## 2. Bản đồ phím chuẩn

| Menu | Lệnh · phím |
|---|---|
| ShotDex | Settings… ⌘, · Hide ⌘H · Hide Others ⌥⌘H · Quit ⌘Q |
| File | New Album ⌘N · New Album with Selection ⇧⌘N · New Smart Album… ⌥⌘N · New Video Project · New Chart… |
| File | Add Folder… ⇧⌘O · Add Photos Library · Connect to Server… ⌘K · Import from Card… (FS-20) · New Backup… (FS-22.06) · Find Common Photos… ⇧⌘F (FS-19.08) |
| File | Open ⌘O · Show in Finder ⇧⌘R · Reveal in Photos · Upload to Server… ⇧⌘U |
| File | Export ▸ Export N Photos… ⇧⌘E · Export Unmodified Originals… ⌥⇧⌘E · Export EXIF as CSV… · Share ▸ · Eject "‹ổ›" · Remove Source… · Close ⌘W · Print… ⌘P |
| Edit | Undo ⌘Z · Redo ⇧⌘Z · Cut/Copy/Paste ⌘X ⌘C ⌘V · Select All ⌘A · Deselect All ⇧⌘A |
| Edit | Copy Edits ⇧⌘C · Paste Edits ⇧⌘V · Sync Edits ▸ (Sync Look… · Sync Everything… · Apply Previous · Auto Sync) · Revert to Original… · Search ⌘F · Advanced Search… |
| View | as Grid ⌘1 · as List ⌘2 · Sort By ▸ · Filter ▸ · Filter and Sort… ⇧⌘L · Show Filter Bar · Zoom In ⌘+ · Zoom Out ⌘− |
| View | Show Info on Thumbnails ⇧⌘M · Show File Type Badges · Group by Day · Show Original \\ · Show Clipping |
| View | Hide Sidebar ⌃⌘S · Show Inspector ⌥⌘I · Hide Toolbar ⌥⌘T · Customize Toolbar… · Play Slideshow ⌥⌘S · Enter Full Screen ⌃⌘F |
| Image | Edit ⌘E · Compare ⌥⌘C · Quick Look Space · Get Info ⌘I · Rotate Counterclockwise ⌘R · Rotate Clockwise ⌥⌘R |
| Image | Favorite . · Rating ▸ 0–5 · Pick P · Reject X · Clear Flag U · Start Culling Pass ⌥⌘P · Keywords… ⇧⌘K |
| Image | Adjust Date and Time… · Adjust Location… · Editor ▸ · Create ▸ (Collage… · Markup · Video Project…) · Combine Photos ▸ (Focus Stack… · Panorama… · HDR… · Stack Exposures…) · Resize… |
| Image | Keep Only This · Merge N Groups… · Rescan Duplicates · Move N Rejected… (§1) · Duplicate ⌘D · Hide ⌘L · Move to Trash ⌘⌫ |
| Go | Back ⌘[ · Forward ⌘] · Enclosing Album ⌘↑ · All Photos ⌥⌘1 · Favorites ⌥⌘2 · Videos ⌥⌘3 · RAW ⌥⌘4 · Recently Added ⌥⌘5 · Statistics ⌥⌘6 |
| Go | Backup ⌥⌘B (FS-22.06) · On This Day · Albums · Duplicates · Collages · Video Projects · On Server · Go to Date… (không phím) |
| Window | Minimize ⌘M · Zoom · Fill · Video Studio ⌥⌘V · ShotDex (cửa sổ Library) · Activity ⌥⌘0 · Bring All to Front · danh sách cửa sổ |
| Help | ShotDex Help · Search Syntax · Keyboard Shortcuts ⌘/ · ShotDex Support… |

- **Image › Editor ▸** (khi Editor đang mở): Adjust A · Crop C · Mask M · Heal H · Markup K · Invert Mask ⇧I ·
  Show Mask Overlay O · Visualize Spots Y · Flip Horizontal · Flip Vertical · New Snapshot · **Done ⌘↩** (ảnh Photos).
- **Clip** (Video Studio) và phím riêng của nó thuộc [FS-12.17b](../FS-12-video-studio/17b-keyboard-and-pointer.md).

- Menu Clip có **A** Select Tool · **B** Blade Tool · **T** Add Text · **N** Snapping; bốn phím này thuộc danh sách
  phím chung của FS-12.17b §3, chạy trên mọi thiết bị có bàn phím.

- **Danh sách dữ liệu (2026-11-24, row 24i, AC-17/18/23):** bản đồ này là `MacCommand` (`ShotDexMac/MacCommandMap.swift`) —
  menu và toolbar Library/Viewer/Editor/Cull lấy chữ + phím từ đó; phím Editor là `EditorShortcut` (chung với iPad), phím Video
  Studio là `VideoShortcut`. Mọi nút toolbar có dòng menu: Go › Back ⌘[ / Forward ⌘], View › Show Sidebar ⌃⌘S (trong Editor là
  Presets and History — trước là ⌥⌘P, trùng Start Culling Pass), Show Original, as Loupe + Show ▸ (Cull), File › Share ▸, Save and
  Export… ⇧⌘E, Edit › Copy Edits ⇧⌘C / Paste Edits ⇧⌘V / Revert to Original…, Image › Edit ⌘E, Image › Editor ▸ (5 công cụ, chưa
  phím chữ) + Done ⌘↩, View › Play Slideshow (tắt). Z ở Editor Mac chưa gắn (chưa có 1:1).
- **Save and Export… ⇧⌘E (2026-12-27, AC-296):** của **một** ảnh — ảnh trong Viewer, không thì ảnh duy nhất đang chọn; trong
  Editor là ảnh đang sửa. Không chọn ảnh nào hoặc chọn nhiều: dòng mờ ([03 §4a](03-editor-and-export.md)).
- Không phím: Rescan, Merge N Groups…, Show in Library, Advanced Search…, Go to Date…, Window › ShotDex.
- **Không có** New Window và Open in New Window ⌥⌘O (user 2026-11-23, luật ít cửa sổ — 01 §5).
- **Rotate (2026-11-23, row 24h2, AC-20):** Rotate Counterclockwise ⌘R · Rotate Clockwise ⌥⌘R tác động lên ảnh đang mở
  trong Viewer, không thì vùng chọn của lưới/danh sách. Ảnh có file (hoặc không có bản Photos) đổi **recipe** (`quarterTurns`,
  khung crop và mọi lớp chữ, hình, nét vẽ xoay theo — đúng phép xoay của Editor, luật ở
  [FS-02.04 §9c](../FS-02-photo-detail/04-actions-and-extras.md#9c-rotate)); recipe không đọc được để nguyên và báo; ảnh chỉ có trong Photos là **một lần sửa PhotoKit** (qua Done của Editor,
  cần quyền ghi Photos; ảnh đã sửa bằng app khác không xoay để khỏi ghi đè). Video bỏ qua và nói số. Edit › Undo Rotate /
  Redo Rotate chỉ xoay lại những ảnh đã xoay được. Lưới, danh sách, Viewer, filmstrip vẽ ảnh xoay theo recipe trước khi có bản
  render. Resize… không còn phím (board).

- **Trạng thái (2026-11-07, AC-118):** đã có — File: Add Source/Folder/Photos Library/Connect to Server, New Smart
  Album, New Backup, Find Common Photos, Show in Finder ⇧⌘R · Edit: Deselect All ⇧⌘A, Search ⌘F, Advanced Search… ·
  View: as Grid/List, Sort By ▸, Filter and Sort… ⇧⌘L, Show Filter Bar, Show Inspector ⌥⌘I · Image: Quick Look ⌘Y
  (Space là phím của lưới), Get Info ⌘I, Favorite ., Rating ▸ 0–5, Pick P, Reject X, Clear Flag U, Hide… ⌘L (Unhide ở
  Hidden, 04 §1.2), Move to Trash ⌘⌫ ·
  Go: All Photos…Statistics ⌥⌘1–6, Backup ⌥⌘B, On This Day, Albums, Duplicates, Collages, Video Projects, On Server ·
  Window: ShotDex, Activity ⌥⌘0. Lệnh menu tác động lên cửa sổ đang trước (focused scene value), không có lựa chọn thì
  mờ — không bấm mà im lặng; Go mờ khi không có cửa sổ nào. Phím đơn (. 0–5 P X U) là của lưới/danh sách khi chúng
  giữ bàn phím (menu không ghi phím: SwiftUI không bắn phím không ⌘ từ menu bar), nên chữ gõ trong ô tìm kiếm vẫn là
  chữ; ⌘⌫ trong ô chữ là xoá tới đầu dòng, không phải Move to Trash. View › as Grid/List ⌘1/⌘2 và Edit › Search ⌘F
  còn đi qua notification (mọi cửa sổ thư viện cùng nghe) — chuyển sang focused value khi làm nhiều cửa sổ.
  **Chưa có:** New Album, Open, Reveal in Photos, Export ▸, Eject, Remove Source, Print, Copy/Paste
  Edits, Sync, Revert, Filter ▸, Zoom, Show Info on Thumbnails…, Slideshow, Edit ⌘E, Compare,
  Keywords…, Adjust Date/Location (có trong Get Info), Create/Combine, Duplicate, Back/Forward, Go to Date…,
  Video Studio, Help — mỗi mục đến cùng màn của nó trong `docs/design/mac/MAC_LOOP.md`.

## 3. Phím theo màn

| Màn | Phím |
|---|---|
| Lưới, bảng | mũi tên dời lựa chọn (⇧ nới) · Return mở Viewer · Space Quick Look (Space lần nữa đóng) |
| Viewer | ← → ảnh trước/sau · **Z** Fit ↔ 100% · Return mở Editor · Esc về lưới · **.** và F favorite · I info ([FS-02.01b](../FS-02-photo-detail/01b-closing-and-keyboard.md) §2) |
| Cull | ← → · 0–5 · P · X · U · Z · ⌘Z · G lưới · Esc xong ([FS-01.12b](../FS-01-library/12b-culling-pass.md)) |
| Editor | ⇧⌘C / ⇧⌘V chép/dán edit · \\ Show Original · ⌃⌘S sidebar · [ ] cỡ cọ · ⇧[ ⇧] độ mềm · ⌥ tẩy · Return áp crop · Esc huỷ công cụ · ⌫ xoá lớp |

- **Z là phím phóng ở mọi bề mặt xem** (Viewer, toàn màn, Compare, Cull). Space không bao giờ là phóng.

- **"." luôn là Favorite** trên Mac, như Photos cho Mac. Video đang dừng: **← →** lùi/tiến một khung; video đang phát:
  ← → lật trang. "," không gán. Cùng một luật trên iPhone, iPad, Duo ([FS-02.01b](../FS-02-photo-detail/01b-closing-and-keyboard.md) §2, `ViewerKeyMap`).
- **Một bảng phím Editor** cho Mac và iPad có bàn phím (FS-21): dòng Editor ở trên. iPad bỏ ⌘C/⌘V, ⌘\\, ⌘0 của
  DESIGN.md §10.3; fit ⇄ 100% là Z như mọi bề mặt xem.

## 4. Menu chuột phải

- Không cột phím tắt, ẩn dòng không áp dụng được, **≤ 12 dòng** + menu con.
- Trên ảnh (`MAC_ContextMenu`): Open N Photos · Quick Look · Edit · Get Info · Rating ▸ · Flag ▸ · Favorite ·
  Add to Album ▸ · Share ▸ · Export N Photos… · Show in Finder · Move to Trash.
- Add to Album ▸: New Album with Selection · New Album… · rồi danh sách album phẳng.
- Ảnh trong Photos: Show in Finder đổi thành Reveal in Photos; dòng xoá theo FS-19.
- Ảnh trên ổ offline: ẩn Edit, Export, Show in Finder; giữ Rating, Flag, Favorite, Add to Album (FS-19).
- Trên hàng sidebar, card Collages/Video Projects, header bảng: menu riêng theo board của màn đó.
- Chuột phải trên ảnh chưa chọn: chọn riêng ảnh đó rồi mở menu (như Finder, Photos); trên vùng đã chọn: menu cho cả vùng.
- Tình trạng 2026-11-07 (Mac loop hàng 7): Open N Photos, Edit, Get Info, Export N Photos… chưa có trên menu — đến cùng
  Viewer, Editor, inspector, sheet Export. Reveal in Photos chưa có (macOS không cho mở Photos tới một ảnh): ảnh chỉ có
  trong Photos không có dòng Show in Finder. Favorite (thành **Unfavorite** khi mọi ảnh đã là favorite) và Add to Album chỉ cho ảnh trong Photos — album là
  album của Photos, favorite của ảnh file chưa có chỗ lưu; điều này thay cho câu "ảnh trên ổ offline giữ … Add to Album" ở trên
  tới khi có album riêng của ShotDex. Ảnh offline hết: ẩn cả Quick Look. Album xếp theo tên; hộp New Album là alert hệ thống.

## 5. Kéo thả

| Kéo | Thả lên | Kết quả |
|---|---|---|
| ảnh (1…n) | hàng album trên sidebar | hàng tô amber + huy hiệu số; thêm vào album; ⌘Z gỡ |
| ảnh | timeline Video Studio | thành clip tại điểm thả (FS-12) |
| ảnh | Finder / app khác | bản đã chỉnh (render) nếu có chỉnh, không thì file gốc; giữ **⌥** lúc thả → luôn file gốc |
| thư mục, ổ, thẻ nhớ từ Finder | Sources, vùng thả trạng thái trống | thêm nguồn (FS-19) / mở Import from Card (FS-20) |
| file ảnh lẻ (1…n, không phải thư mục) | bất kỳ đâu trên cửa sổ thư viện | hỏi (dưới) |

- Bản render khi kéo ra theo mức metadata của [FS-08.06](../FS-08-settings/06-share-metadata-privacy.md); không kèm `.xmp`.
- Thả file ảnh lẻ: hộp "Add “‹thư mục›” as a Source?" với **Add Folder** · **Copy to Photos Library** · Cancel.
  Add Folder thêm thư mục chứa file làm nguồn (FS-19); Copy to Photos Library chép file vào Photos, không thêm nguồn.
- File lẻ đến từ nhiều thư mục: Add Folder thêm từng thư mục; thư mục đã là nguồn hay nằm trong nguồn thì bỏ qua.
- **Trạng thái 2026-11-23 (row 24h):** kéo ảnh lên album sidebar đã có (hàng nền `accentFill`, chữ `onAccentFill`, huy hiệu số
  ảnh sẽ thêm; chỉ ảnh có trong Photos vào được album Photos; ảnh đã có trong album bỏ qua; Edit › Undo Add to Album gỡ đúng
  những ảnh vừa thêm). Kéo ra Finder (row 24h3): lưới và danh sách giao một file promise cho mỗi ảnh (vẫn kèm id ảnh, nên thả lên album vẫn được); tên là tên gốc, đuôi theo định dạng ghi; trùng tên thì đánh số như Finder (`IMG 2.jpg`); ghi từng ảnh một; lỗi thì cửa sổ nói tên ảnh và lý do. Ảnh Photos đã sửa trong Photos đi bản sửa của Photos ở mức metadata; ảnh Photos không có bản sửa đầy đủ thì báo lỗi, không giao bản gốc. Ảnh có bản sửa ShotDex không đọc được cũng vậy: không giao file nào, cửa sổ nói lý do và cách lấy bản gốc (giữ ⌥ lúc thả, hoặc Revert to Original) — cùng luật với Rotate, Resize, Save and Export (AC-298). Thả file lẻ: hộp là alert hệ thống — giữ dáng hệ thống (nút mặc
  định màu hệ thống, không icon), một ngoại lệ có chủ ý so với luật amber. Vì app sandbox, **Add Folder** mở bảng chọn đứng
  sẵn ở thư mục đó (một cú bấm xác nhận) rồi mới thêm nguồn; nhiều thư mục thì lần lượt. Thư mục thả kèm được thêm ngay, file
  không phải ảnh/video bị bỏ qua và hộp nói số. Copy to Photos Library báo "Copied N Photos…" khi xong.
- **Row 24h4 (2026-11-24):** album Photos **từ chối** (`.forbidden`, không amber) khi không ảnh nào trong drag có trong Photos
  Library, và toast một lần mỗi lần kéo nói lý do + việc nên làm (thêm vào album ShotDex, hoặc chép vào Photos Library);
  amber chỉ hiện khi đã đọc xong số ảnh có trong Photos (huy hiệu = số đó); album ShotDex nhận mọi ảnh. Thả xong: toast nói
  số đã thêm / đã có sẵn / bị bỏ qua vì không có trong Photos Library (im lặng khi tất cả vào); toast chỉ hiện sau khi
  Photos ghi xong. Edit › Undo Add to Album có ngay khi thả (trước khi Photos ghi) — ⌘Z nhanh chờ lần thêm trên cùng một
  chuỗi ghi; thêm lỗi → gỡ Undo/Redo của lần đó và alert lý do; Undo/Redo lỗi → toast. Kéo **> 500 ảnh** là một mục
  pasteboard duy nhất (mọi id) — chỉ thả lên album, không có file cho Finder; toast lúc bắt đầu kéo nói vậy. Huy hiệu dùng
  `.caption2` semibold. Copy to Photos Library chạy như một job ở chân sidebar ("Copying to Photos · 12 of 40", nút ⓧ dừng
  sau file đang ghi, "Stopping…"); thả thêm khi đang chạy thì nối vào; xong → toast (không hộp thoại), dừng → toast "Stopped.
  Copied N of M…", có file lỗi → alert (tối đa 5 tên + "and N more"). Board `MAC_DropFiles` tweak `copying`.
