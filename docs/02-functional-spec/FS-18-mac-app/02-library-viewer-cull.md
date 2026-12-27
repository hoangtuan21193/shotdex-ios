# FS-18.02 — Thư viện, Viewer, Cull, Get Info

`FS-18.02` · board `Main` · `MAC_LibrarySelected` · `MAC_LibraryList` · `MAC_Search` · `MAC_FilterPopover` ·
`MAC_Viewer` · `MAC_Cull` · `MAC_GetInfo` · cập nhật 2026-10-04

**Một câu:** duyệt cả thư viện bằng chuột và bàn phím — lưới hoặc bảng, chọn bằng nhấp, lọc bằng popover, xem
ảnh trong cửa sổ, lọc buổi chụp bằng phím.

Luật lọc, tìm, sao/cờ, Compare giữ nguyên của iOS: [FS-01.03](../FS-01-library/03-search.md),
[FS-01.05](../FS-01-library/05-filtering-and-sorting.md), [FS-01.12](../FS-01-library/12-rating-and-flags.md),
[FS-01.08](../FS-01-library/08-compare.md) (Compare = màn A/B của Duplicates; chế độ 2-Up/Survey của Viewer đã bỏ
2026-10-24). Phần này chỉ ghi chỗ Mac khác.

## 1. Lưới

- Cửa sổ 1440, sidebar hiện, inspector đóng: **7 cột**, ô vuông 165. ⌘+ / ⌘− và pinch trên trackpad đổi số cột.
- Dòng dưới ô (View › Show Info on Thumbnails ⇧⌘M): "ISO 400 · 85mm · f/1.8"; huy hiệu loại file (RAW, HEIC, MOV)
  và thời lượng video bật/tắt ở View và Settings › General. Chữ huy hiệu ≥ 10.
- Glyph trên ô: Picked, Rejected, Favorite, số sao — cùng bộ glyph FS-01.12; ảnh offline thêm glyph Offline (FS-19).
- Đầu nhóm ngày (View › Group by Day, **bật mặc định**): "Monday, September 28 · Kyoto · 48 photos"; cả nhóm từ
  một nguồn thì ghi thêm tên nguồn ("Nara · T7 RAW Archive"). Tắt thì lưới phẳng như iOS.
- *Chốt 2026-10-04:* đầu nhóm ngày là ngoại lệ màn rộng của DESIGN.md §10.2 và
  [FS-01.01b](../FS-01-library/01b-grid-engine-and-gestures.md) (lưới phẳng) — áp cho Mac, iPad, Duo trong (FS-21).

## 2. Chọn

- Nhấp chọn một · ⌘-nhấp thêm/bớt · ⇧-nhấp chọn dải · kéo từ khe hoặc lề thành khung chọn · kéo từ ô là kéo ảnh đi.
- Không có chế độ Select và không có huy hiệu tick: ô chọn có **vòng amber 3**. ⌘A chọn hết, ⇧⌘A bỏ chọn.
- Có chọn thì inspector (`MAC_LibrarySelected`) tóm tắt: "6 Photos", khoảng ngày · dung lượng; nút
  **Edit · Compare · Sync Edits…** rồi **Add to Album · Export… · Share**.
- Inspector còn: Selection (Taken, Formats, số ảnh mỗi nguồn) · Gear (máy, ống, số ảnh) · Exposure Range (ISO, tiêu cự).
- Compare cần ≥ 2 mục; dưới 2 thì nút mờ, không ẩn.
- Inspector còn Keywords (chip đặc = cả lựa chọn có, chip viền đứt "temple 4 of 6" = một phần) và Rating and Flags:
  5 sao (bấm = gán cho cả lựa chọn; bấm lại đúng số sao đang có = bỏ sao), dòng "Mixed · 2 to 4 stars"; Pick · Reject ·
  Clear Flag (segmented; không đoạn nào sáng khi lẫn hay chưa cờ); ô Favorite (chỉ ảnh trong Photos) + "2 of 6 · 4 picked".
- Lựa chọn có cả video: tiêu đề "N Items"; chỉ video: "N Videos". Thanh tiêu đề: "6 selected · 214.8 MB".
- Ô lưới vẽ dấu ở góc dưới trái: cờ (⚑ Pick, ✕ Reject) · ♥ · ★n — cùng nguồn với cột Rating của bảng.
- Lựa chọn giữ qua sắp xếp, đổi Grid/List, nạp lại; ảnh đã xoá rời lựa chọn.
- Tình trạng 2026-11-07 (Mac loop hàng 8): Edit, Compare, Sync Edits…, Export… chưa có (đến cùng màn của chúng);
  thêm/gỡ keyword cho cả lựa chọn có từ hàng 8b (ô "Add keyword to all N", × trên chip đặc, bấm chip viền đứt = thêm cho cả N;
  ảnh trong Photos qua Photos trên macOS 27, ảnh file vào sidecar). Mac đọc keyword của Photos vào index (mirror) như iOS 27. Inspector mở bằng nút trên toolbar; ⌘I là Get Info (§8, hàng 9–10).

## 3. Bảng (⌘2)

- Cột: ảnh nhỏ · Name · Date · Camera · Lens · Focal · Aperture · Shutter · ISO · Rating · Source · Size.
- Hàng **28**, ảnh nhỏ 20, nền xen kẽ; header 28 có vạch chia. Nhấp header sắp xếp, nhấp lại đảo chiều.
- Cột kéo đổi rộng, kéo đổi chỗ, ẩn/hiện qua menu chuột phải trên header; bảng rộng hơn cửa sổ thì cuộn ngang.
- Hàng chọn: nền amber khi bảng đang focus, xám khi không. Lưới và bảng giữ chung một lựa chọn.
- Mac (2026-11-07): Date, Focal, Aperture, Shutter, ISO sắp bằng thứ tự của thư viện (lưới theo cùng); Name, Camera,
  Lens, Rating, Source, Size sắp riêng trong bảng (ở nền). Bấm cột lần đầu: Date/ISO/Focal/Rating/Size lớn trước, còn lại
  A→Z. View › as Grid ⌘1 · as List ⌘2; chế độ nhớ qua lần mở. Lựa chọn chung giữa lưới và bảng: hàng sau (LibrarySelected).

## 4. Search

- ⌘F vào ô search trên toolbar. Câu gõ thành token (Camera, Focal, ISO…) theo parser FS-01.03; token là capsule
  có nút ×.
- Bảng gợi ý 560 rộng ngay dưới ô: dòng "Search “‹câu›” · 284 ↩" · Lenses in These Results · Cameras (thay máy
  đang lọc) · Saved Searches (smart album) · Recent · Advanced Search… + một dòng "Try …".
- Thanh phạm vi dưới toolbar: **All Sources · Photos Library · Folders · Servers** + số kết quả · Save as Smart Album….
- Phạm vi là điều kiện nguồn (FS-19) — cùng điều kiện mà smart album và biểu đồ dùng.
- Tình trạng 2026-11-07 (Mac loop hàng 11): gợi ý dùng danh sách gợi ý của ô search hệ thống (không capsule token trong ô;
  cách parser đọc hiện dưới dòng "Search “…”"); không có số kết quả trên từng gợi ý; "Lenses in These Results" là ống khớp
  từ đang gõ trong cả thư viện. Save as Smart Album… giữ phạm vi khi phạm vi là một nguồn (Photos Library); Folders/Servers
  nhiều nguồn không lồng được vào album "all of" (Save tắt kèm lời). Chọn một gợi ý là tìm luôn; xoá ô tìm bỏ luôn phạm vi.
  Lưới có phạm vi bỏ ảnh chỉ có trên iCloud (như mọi bộ lọc).

## 5. Filter and Sort

- Nút toolbar mở **popover 360×480**, mũi tên 12 trỏ vào nút. Bên trong: Sort By + chiều · Show (All · Photos · Videos)
  · Marks (Favorites · Picks · Rejected) · **Original on This Mac** ([FS-06.10](../FS-06-collections/10-original-on-device.md)) · Rating · Camera · Lens · Focal (Actual · Full-Frame Equivalent) · ISO · Aperture.
- Đáy popover: **Advanced Filter…** (mở sheet ≤ 640×560, cùng sheet với Advanced Search…) · **Save as Smart Album…**;
  góc trên: Reset.
- Điều kiện đang bật nằm trên **thanh lọc** dưới toolbar (View › Show Filter Bar): chip "Canon EOS R6 Mark II ×".
- Dòng phụ toolbar: "212 of 55,231 photos". Một điều kiện chỉ nằm ở một chỗ (FS-01.05 §1).

## 6. Viewer trong cửa sổ (D9, D10)

- Toolbar: sidebar · ◀ ▶ · tên file + huy hiệu định dạng, dòng phụ "Sunday, September 27, 2026 at 5:42 PM · 12 of 112"
  · nhóm Fit ▾ · Favorite · Rotate Counterclockwise · Share ·
  inspector · **Edit** (nút viền, không nổi bật — Edit là điều hướng, không phải lệnh chốt).
- Vùng ảnh nằm trên **nền cửa sổ**, không giếng tối. Filmstrip đáy, ảnh hiện tại vòng amber 2.
- Inspector 300: Rating and Flag · Histogram · Caption and Keywords · Camera and Lens (4 ô ISO/Focal/Aperture/Shutter
  + "−0.3 EV · Aperture Priority · Multi-segment") · Edits · Location (bản đồ, Show on Map) · File (nguồn, đường dẫn,
  Size, Dimensions, Format).
- Edits chỉ hiện khi ảnh **đã có chỉnh sửa** (recipe identity không tính), không đếm số thông số:
  - Ảnh có bản file: "Edited in ShotDex", "Saved automatically · image file never edited", nút **Revert to Original** ·
    **Copy Edits**.
  - Ảnh thư viện Photos: "Edited" (Photos không cho biết app nào đã sửa), "Saved in Photos · original kept", nút **Revert
    to Original**. Recipe của ảnh chỉ có trong Photos là bản nháp chưa Done, không tính là chỉnh sửa.
  - Ảnh có ở cả hai nơi và được sửa ở cả hai: "Edited in ShotDex", "Saved in Photos · original kept", cả hai nút.
- **Revert to Original** hỏi trước, không hoàn tác được, miễn phí (FS-27 §3.1). Bỏ bản sửa ở mọi nơi nó nằm, chung
  `PhotoReverter` với iPhone ([FS-02.04](../FS-02-photo-detail/04-actions-and-extras.md) §9b): trong Photos thì về bản gốc,
  kể cả sửa trong app Photos; recipe thì xoá và ghi lại sidecar. Xong: ảnh, filmstrip, lưới và histogram vẽ lại,
  "Reverted to original" thay chỗ mục Edits. Hỏng: "Couldn’t revert." + lý do bằng chữ đỏ, chỉnh sửa còn nguyên. Edit ›
  Undo của một Rotate trước đó không xoay lại ảnh đã revert.
- Caption và keyword lưu khi gõ: ảnh Photos theo [FS-02.07](../FS-02-photo-detail/07-caption-and-keywords.md), ảnh
  thư mục/server vào sidecar (FS-19).
- Ảnh trên ổ offline: hiện preview đã lưu; Edit, Export, Show in Finder mờ, inspector ghi nguồn đang offline (FS-19).
- Phím: "." Favorite; video đang dừng thì ← → bước một khung ([01b](01b-menus-shortcuts-and-drag.md) §3).
- Đã làm (2026-11-07, `MacViewer.swift`): mở bằng nhấp đúp ảnh trong lưới/bảng, Return hoặc ⌘↓ (ảnh chọn đầu tiên);
  sidebar ẩn khi xem, hiện lại khi đóng; lưới vẫn nằm dưới viewer (không reload khi bị che) nên đóng (‹ Back, ⌘[, Esc)
  về đúng chỗ, lưới/bảng chọn và cuộn tới ảnh vừa xem rồi lấy lại bàn phím; mở trên nhiều ảnh chọn mà không chuyển ảnh
  thì đóng giữ nguyên lựa chọn. Gõ vào ô tìm thì rời viewer sang kết quả. Tiêu đề = tên
  file, dòng phụ = ngày giờ đầy đủ + "12 of 226" theo thứ tự lưới (mới nhất trước; On This Day cũ nhất trước — thứ tự dựng
  ngoài luồng chính khi hàng đổi, chỉ khi có ảnh chọn/đang xem). Toolbar: Zoom "Fit ▾" (Fit / Actual Size) · Favorite/
  Unfavorite · Markup (FS-05.05; video thì mờ) · Share (ảnh đang xem) · Show/Hide Inspector; **Edit** riêng ở mép phải (tắt, chờ editor Mac). Rotate ẩn tới khi
  có editor. Ảnh: Fit vừa khung (lề 42/28), Actual Size cuộn
  hai chiều; PhotoKit theo cỡ vẽ (iCloud được tải), ảnh thư mục đọc file ngoài luồng chính, demo dùng ảnh demo.
  Filmstrip 88 cao, ô 64 r4, ảnh đang xem viền amber 2, chỉ dựng ±40 ảnh quanh ảnh mở; nhấp mở ảnh đó. Phím khi viewer
  giữ bàn phím: ← → ảnh trước/sau (đầu/cuối bíp một lần, không bíp khi giữ phím), Esc đóng, "." Favorite, 0–5 sao, P/X/U
  cờ; sao/cờ/tim hiện ở góc trái dưới vùng ảnh (viên tối) dù inspector đóng. Inspector (cột 300 của
  cửa sổ): Rating and Flag (5 sao, nhấp lại sao đang có = bỏ; None / Pick / Reject) · Camera and Lens (Camera, Lens, 4 ô
  ISO / Focal / Aperture / Shutter) · Location (tên nơi + toạ độ) · File (nguồn, đường dẫn, Size, Dimensions "6000 × 4000
  · 24.0 MP", Format); không có EXIF → "No camera data". Ảnh đang xem là lựa chọn (Share, ⌘I, menu chuột phải dùng nó).
  Ảnh rời khỏi nơi đang xem (X dưới bộ lọc, xoá) → sang ảnh đứng vào chỗ nó; hết ảnh → về lưới. Ảnh giữ trên màn tới khi
  ảnh mới tải xong; request cũ bị huỷ, kết quả về muộn bị bỏ; Actual Size không giữ hai bitmap đầy đủ cùng lúc; ảnh lớn
  của viewer không vào cache thumbnail của lưới (≤ 2 MB mới được cache). Demo `-ShotDexDemoLibrary -ShotDexSection viewer`.
- Đã làm (hàng 21b, `MacViewerSections.swift`): **Histogram** (đỏ/xanh lá/xanh dương hệ thống 0,40 + đường độ sáng, từ bản
  256 px đọc ngoài luồng chính; đổi ảnh thì xoá ngay, request bị huỷ, chỉ dùng bản không mờ) · **Caption and Keywords**
  (caption lưu 600 ms sau phím cuối, khi đổi ảnh, khi thoát/đóng cửa sổ; các lần ghi nối tiếp; "Saved" thoáng hiện; Esc
  trong ô trả ← → về viewer; chip keyword ×, "+ Add Keyword" 22 cao thành ô gõ, Return thêm, Esc huỷ, chữ đang gõ được thêm
  khi đổi ảnh; ảnh chỉ trong Photos dưới macOS 27: ô tắt + câu giải thích) · **Edits** (như trên; **Copy Edits** → "Copied" 2 s; ảnh chưa sửa khi đã copy: **Paste
  Edits** đặt look lên recipe của ảnh) · **Location** (bản đồ 56, ghim amber, ↗ và nhấp bản đồ mở Apple Maps). Menu View ›
  **Zoom to Fit ⌘0** / **Actual Size ⌘9** (như Photos), chỉ bật khi đang xem. Nhấp vào ảnh lấy lại phím từ ô trong
  inspector.
- **Toàn màn hình** (2026-11-07, board `MAC_ViewerFullScreen`, `MacViewerFullScreen.swift`): cửa sổ vào toàn màn (⌃⌘F,
  Window menu) khi đang xem ảnh → ảnh tràn màn trên nền đen, không toolbar, sidebar và inspector cất (inspector trả lại khi
  ra). **HUD** đáy (viên kính tối `MacTheme.hud*`, cao 44, tooltip có phím tắt): ‹ · tên file + "12 of 226" · › | − · mức phóng ▾ (Fit, 25 %, 50 %, 100 %,
  200 %, 400 %) · + | 5 sao (nhấp lại sao đang có = bỏ) | Show/Hide Inspector. HUD hiện khi di chuột hoặc bấm phím, ẩn sau 2 s đứng yên — không ẩn khi con trỏ
  nằm trên HUD. − / + đi theo bậc phóng, Fit nằm đúng chỗ theo độ phóng thật của nó (ảnh nhỏ: + từ Fit là phóng to thêm).
  Mỗi ảnh mới bắt đầu ở Fit. **Navigator** góc phải trên (216 rộng: ảnh nhỏ trong hộp 200×133, ngoài phần đang thấy tối đi,
  khung trắng + "Zoom 200%") chỉ hiện khi ảnh lớn hơn màn hình.
  Phím: ← → ảnh trước/sau, **Z** Fit ↔ 100 %, "." Favorite, 0–5 P X U, **Esc** ra khỏi toàn màn (viewer vẫn mở trong cửa
  sổ). Z cũng là Fit ↔ Actual Size trong viewer cửa sổ (01b §3). Demo `-ShotDexSection viewerFullScreen`.
- **Ảnh chỉ có trên iCloud Drive** (2026-11-07, board `MAC_ViewerCloudDownload`, `MacCloudFile.swift`): ảnh của nguồn
  thư mục mà file còn là placeholder (iCloud Drive hay nhà cung cấp khác sau Finder) **không bao giờ được đọc mù** (đọc là
  tải không có thanh). Mở ảnh đó trong viewer → tải **chỉ file đó** (FS-19.01b §4): mây, tên file, "Downloading from
  iCloud Drive…", thanh (phần trăm theo dung lượng đã cấp trên đĩa; không biết thì thanh chạy vô định), "1.2 MB of 3.0 MB",
  **Cancel**. Cancel = thôi chờ, không evict gì (file macOS vẫn tải xong thì cứ đến); ảnh ghi "In iCloud Drive · 3 MB" +
  **Download** (lỗi: "Couldn't download…" + **Try Again**). Tải bắt đầu sau 0,4 s đứng ở ảnh (bấm → lướt qua nhiều ảnh không xin
  macOS tải từng ảnh). Đi sang ảnh khác thì tải của ảnh cũ dừng, quay lại thì tải tiếp (lỗi / thiếu chỗ thì thử lại); ảnh đã
  Cancel thì không tự tải lại. Thiếu chỗ (file + 1 GB): "Not enough space… Free up N". Tải xong, nguồn được đọc lại (EXIF,
  kích thước) qua `FolderSourceRunner.download`; file bị macOS evict sau đó lại thành placeholder. Ảnh là placeholder theo
  index (`isCloudPlaceholder`) hoặc theo file lúc này (iCloud `notDownloaded`, nhà cung cấp khác `SF_DATALESS`); bản có trên
  máy luôn được chọn trước. Get Info, Raw Metadata, Quick Look, Share không đọc placeholder (báo "only in the cloud…"). Inspector khi chưa tải: Camera/Lens và 4 ô phơi sáng "—" + "Read once the file is
  downloaded", Location "—", Size "3 MB · not downloaded", Dimensions "—", Histogram trống. Tải xong: ảnh, histogram,
  thông số đọc lại. File: Source = tên thư mục nguồn (biểu tượng thư mục), dòng dưới là chỗ file theo cách Finder gọi
  ("iCloud Drive/2026 Japan/IMG_4120.JPG"). Filmstrip: ô ảnh chưa tải là mây; ảnh thư mục đã có file thì thumbnail từ file.
  File luôn được tìm từ thư mục gốc của nguồn (bookmark), không phải đường dẫn tương đối. Demo `-ShotDexSection viewerCloud`.
- Còn: dòng "−0.3 EV · Aperture Priority · Multi-segment" (đọc từ file), huy hiệu định dạng cạnh tên, bỏ ô tìm khi xem ảnh
  (`toolbar(removing: .search)` không có tác dụng trên cửa sổ này), offline (preview đã lưu + nút mờ), viewer chưa vẽ ảnh
  theo recipe (ảnh gốc), Rotate/Edit khi có editor Mac, nút ảnh trước/sau cho chuột, thứ tự theo cột đang sắp của bảng.
  Rủi ro đã biết: caption gõ < 600 ms trước ⌘Q có thể mất; một lần ghi treo chặn các lần sau trong inspector đó.

## 7. Cull (D12)

Luật đi từng tấm, phím, undo và tóm tắt theo [FS-01.12b](../FS-01-library/12b-culling-pass.md). Mac, tầng D:

- **Một trang của cửa sổ Library**, không phải cửa sổ riêng (user 2026-11-07: ít cửa sổ). Trang luôn tối, sidebar ẩn
  như viewer; Back (hoặc Esc) về đúng chỗ đã mở, sidebar trở lại như cũ. Đổi chỗ ở sidebar hay mở một run log thì lượt đóng.
- **Lối vào:** Image › Start Culling Pass ⌥⌘P. Tập ảnh: các ảnh đang chọn khi chọn từ 2 ảnh; còn lại là cả lưới của chỗ
  đang xem. Mở từ viewer, hoặc khi chọn đúng 1 ảnh: cả lưới, đứng ở ảnh đó (Cull From Here). Lượt đang mở: ⌥⌘P kêu beep.
  Back/Esc trả lưới về với ảnh lượt đang đứng được chọn. Không mở viewer thì đứng ở ảnh đầu chưa có cờ
  theo ngày chụp, cũ trước (FS-01.12b AC-3). Thứ tự và tập ảnh dựng ngoài main thread (lượt có thể 45k ảnh).
- **Toolbar:** Back · tiêu đề "Culling · ‹chỗ›" + dòng phụ "Photo 37 of 240 · 52 picks · 120 rejected · 68 unflagged" ·
  View **Loupe · Grid** · nhóm Reject · 1–5 sao · Pick (bấm lại sao/cờ đang có thì bỏ) · **Show ▾** (All · Unflagged · Picks ·
  Rejected — lưới và ← → chỉ đi qua các ảnh đó) · Undo · nút chữ **Move N Rejected…** (tên theo đích,
  [01b](01b-menus-shortcuts-and-drag.md) §1). Nút này chữ đỏ trên nền kính, không nổi bật: nút nổi bật không bao giờ là lệnh
  xoá ([01](01-window-and-navigation.md) §3); 0 Reject thì mờ ("Move 0 Rejected…"). Bấm nó (hoặc ⌘⌫, Image › Move to Trash)
  chạy đúng luồng xoá của lưới (FS-19.04) với chữ của lượt: "Move 120 rejected photos?".
- Loupe trái, lưới 360 bên phải: 3 cột ô 108, cách 4, số thứ tự trong lượt góc trên phải, cờ/sao góc dưới trái, ảnh Reject
  tối đi; ảnh đang xét: vòng trắng 2pt. Đầu lưới "240 photos" (số ảnh Show cho qua) · "Capture Time" (thứ tự cố định, không
  phải nút); chân lưới "120 rejected in this pass". Bấm một ô: loupe sang ảnh đó; bấm đôi ở chế độ Grid: về Loupe ở ảnh đó.
  **Grid** (G) cho lưới cả trang, nhiều cột; G hoặc Esc về Loupe.
- Dưới loupe một dòng: máy · ống · tiêu cự · khẩu · tốc · ISO · ngày · sao · cờ ("Unflagged").
- **Phím:** ← → ảnh trước/sau (đầu/cuối kêu beep) · 0–5 sao · P Pick · X Reject · U Clear Flag · Z Fit ↔ 100% · G Grid ·
  Esc Back · ⌘Z Undo. Đặt cờ thì sang ảnh sau khi **Advance After** bật; đặt sao thì đứng lại. Cờ ở ảnh cuối: đứng lại
  (Mac không có thẻ tóm tắt — số đếm đã ở dòng phụ) và kêu beep. Show lọc mà ảnh vừa đánh dấu không còn qua lọc (Unflagged rồi
  P): sang ảnh kế tiếp lọt lọc. Không ảnh nào lọt lọc: loupe ghi "No Photos" (Unflagged: "Every Photo Is Flagged" + số đếm) với nút
  **Show All**. Ảnh chuyển vào Thùng rác rời lượt (đếm, lưới, ← →) và undo của lượt hết. Mỗi lần ghi đi tuần tự sau lần trước, màn không chờ lần ghi.
- **Undo** (nút, ⌘Z, Edit › Undo) lùi từng dấu trong lượt, về đúng ảnh đã đổi. Đóng trang là hết lượt và hết undo.
- Image › Rating/Pick/Reject/Clear Flag trong lượt đánh dấu ảnh trên loupe.
- **Dải phím** ở đáy loupe: các phím trên, công tắc **Advance After** (nhớ giữa các lần mở), nút **Hide**. Ẩn rồi thì lần mở
  Cull sau vẫn ẩn; View › Show Shortcut Strip bật lại. Cửa sổ hẹp: dải bớt chú thích, giữ công tắc và Hide.
- Dải phím chỉ có chữ, công tắc và Hide — không lệnh xoá trong 60pt đáy (MAC_STYLE).
- Xoá tấm Reject: hộp xác nhận nói đích từng phần —
  "84 go to the Trash, 30 to Recently Deleted. 6 on NAS Home can’t be deleted from ShotDex and will be hidden." (FS-19).

## 8. Get Info (⌘I)

- **Panel phải của cửa sổ Library** (inspector), không phải cửa sổ riêng (user 2026-11-07: ít cửa sổ; board
  `MAC_GetInfoSingle`, `MAC_GetInfo` vẽ lại cùng ngày). Panel rộng **340** cố định (không nhảy khi chọn thêm ảnh; rộng hơn thì mép panel nằm dưới nút Show/Hide Inspector). Một ảnh
  chọn: panel là Info. Nhiều ảnh: trên đầu panel có **Selection | Info** — Selection là bản tóm tắt (board `MAC_LibrarySelected`),
  Info là các ô sửa chung; ⌘I mở thẳng Info; màn không có panel (Albums, Backup) ⌘I kêu beep. Panel đi theo ảnh đang chọn; trong viewer, panel là inspector của viewer (§6).
- Đầu: ảnh nhỏ · tên · "Sony A7 IV · FE 24-70mm F2.8 GM II" · "35 mm · f/2.8 · 1/250 s · ISO 400 · 48.2 MB".
- Ô sửa: Title · Caption · Keywords (chip) · Rating · Flag (None · Pick · Reject) · Date + Adjust… · Location + Adjust…
  · Creator · Copyright. Lưu khi gõ; ảnh thư mục ghi "Saved as you type to ‹tên›.xmp next to the file."
- Dưới: EXIF (Make, Model, Exposure, Aperture, ISO, Focal Length, Metering, White Balance) + **Show All Raw Metadata**.
- **Nhiều ảnh chọn**: đầu panel ghi "6 Photos" + khoảng ngày; mọi ô sửa áp cho **cả lựa chọn**. Ô mà các ảnh
  khác giá trị ghi **"Mixed"** (chữ phụ); gõ hay chọn giá trị mới thì ghi cho cả N ảnh, ô không chạm giữ nguyên từng ảnh.
- Keywords nhiều ảnh: hiện mọi chip có trong lựa chọn; thêm chip → thêm cho cả N, × trên chip → gỡ khỏi cả N.
- EXIF nhiều ảnh: dòng cùng giá trị ghi giá trị, khác nhau ghi "Mixed"; Show All Raw Metadata mờ.
- Ô chữ nhiều ảnh ghi khi gõ xong (Return hoặc rời ô), không giữa chừng; ô "Mixed" xoá trắng bằng nút × "Clear on all N"
  (ô trống của nó nghĩa là giữ nguyên từng ảnh). Title chỉ vào ảnh thư mục. Adjust… tắt (kèm lời) khi lựa chọn có ảnh thư mục.
  Quá 500 ảnh: "Get Info edits up to 500 photos at a time."
- ⌘I (Image › Get Info) mở panel ở Info, bấm lại thì đóng; Get Info trên menu chuột phải chỉ mở. Nút Show Inspector trên
  toolbar mở/đóng cùng panel đó. Chỉ cửa sổ đang trước trả lời ⌘I. Bàn phím ở lại với lưới tới khi bấm vào một ô. Ảnh chỉ có trong Photos: Title tắt (Photos giữ tiêu đề), ghi "Saved as you type to Photos."
- Creator, Copyright: trường của ShotDex cho mọi ảnh (`photo_user_marks`, v62); ảnh file ghi tiếp ra sidecar (`dc:creator`,
  `dc:rights`) và đọc về theo thời điểm như Title/Caption — chỉ từ sidecar: creator/copyright máy ảnh ghi trong file ảnh không vào. Ảnh Photos giữ trong ShotDex (Photos không có trường này).
- Show All Raw Metadata: bảng Field/Value mọi trường ImageIO đọc được (chỉ đọc đầu file, không giải mã ảnh); ảnh Photos chỉ khi
  bản gốc có trên máy. Metering, White Balance đọc từ file khi mở panel, không vào index.
- Date/Location **Adjust…** (hàng 9c): chỉ với ảnh có trong Photos — ghi qua Photos như Adjust Date and Time của Photos (EXIF
  trong file gốc không đổi), index theo. Ảnh chỉ trong thư mục/ổ không có Adjust…: ngày và nơi là của file.
