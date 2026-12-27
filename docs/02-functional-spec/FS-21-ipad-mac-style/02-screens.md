# FS-21.02 — Từng màn iPad (1): Library, Search, Viewer, Editor, Collections, Statistics

`FS-21.02` · nhánh màn rộng của `Features/Library`, `Search`, `PhotoDetail`, `Editing`, `Collections`, `Statistics`
· cập nhật 2026-10-04 · đối chiếu 2026-11-23

**Một câu:** mỗi màn nói thứ gì dời đi đâu so với iPad hôm nay; luật khung (sidebar, toolbar, inspector) ở [01](01-shell.md).

## 1. Library — `Main`, `IP_LibrarySelect`, `IP_LibraryList`, `IP_SourceIndexing`

- Tiêu đề toolbar là tên hàng sidebar đang chọn ("All Photos", "2026 Japan"); dòng phụ đếm ảnh · video.
- Ô lưới: nhãn định dạng trên-trái (HEIC · RAW · JPG · MOV), thời lượng trên-phải, dòng EXIF 12 ở đáy kèm glyph sao,
  cờ, favorite, Live — cùng nội dung lớp phủ Display của iPhone ([FS-08](../FS-08-settings/README.md) › Display).
- Chế độ **List** (`IP_LibraryList`): bảng hàng 44, cột Name · Date · Camera · Lens · Focal · Aperture · Shutter · ISO ·
  Rating, chạm tiêu đề cột để sắp; khi chọn có cột tick. iPhone có cùng chế độ qua ⋯ ([01b §5](01b-windows-and-access.md)).
  *Code 2026-11-24 (row 22e2):* `LibraryListView` (collection view, hàng 44, tiêu đề 36) + `LibraryListLayout`/`LibraryListSort`
  (Domain, dùng chung với bảng Mac): cột Date/Focal/Aperture/Shutter/ISO đặt thứ tự của thư viện (lưới theo), Name/Camera/
  Lens/Rating sắp tại chỗ và hết hiệu lực khi Sort By đổi; hẹp dần thì bỏ Lens, Camera, Shutter, Aperture, Focal; < 560pt
  hoặc cỡ chữ accessibility → hàng hai dòng + menu `Sorted by …`. Toolbar khung: segmented Grid · List trước Filter; ⌘1/⌘2
  (View › as Grid / as List); iPhone/Duo: hai hàng đầu menu Filter. Viewer lật theo thứ tự thư viện, không theo thứ tự cột.
  *Code 2026-11-25 (row 22f4):* trong khung, bảng giữ phím khi không ô nhập nào giữ (first responder, không UIKit focus):
  ↑/↓ dời hàng con trỏ (viền accent 2pt), Return mở ảnh, Space chọn/bỏ (bắt đầu chọn nếu chưa), ⌘A / ⇧⌘A chọn hết / bỏ hết,
  Esc thoát chọn rồi bỏ con trỏ; sheet đang mở thì Return/Esc là của sheet. ⌘/⇧-click theo `ModifierTapSelection`, dải ⇧ theo
  thứ tự hàng đang thấy. Khi chọn, tiêu đề có tick chọn-hết (trống · gạch · đầy). Hover tô phẳng `fill`; chuột phải trên hàng
  đã chọn = menu cho cả lựa chọn. Grid ↔ List giữ chỗ: ảnh giữa màn của bên cũ nằm giữa bên mới (ở đầu mới nhất thì cả hai mở
  ở đầu đó). iPhone có board `PH_LibraryList` (hàng hai dòng 60).
- Dải trạng thái nguồn (đang thêm 33% · Pause · Stop; ổ offline · Locate · Remove Source) nằm đầu nội dung — luật ở FS-19.
- Thanh điều kiện (chip, Match all, Edit/Clear) nằm ngay dưới toolbar như FS-01.02 §3.

- **Đầu nhóm ngày** trong lưới khi ở khung FS-21 (bề rộng ≥ 700): dòng "Monday, September 28 · Kyoto · 48 photos"
  giữa các nhóm, cấp ngày/tháng/năm theo mật độ đã lưu. Ngoại lệ màn rộng của DESIGN §10.2, cùng Mac; iPhone, Duo
  và bố cục iPhone < 700 giữ lưới phẳng, ngày trên tiêu đề. *Code 2026-11-24 (row 22d2):* hàng thường 48pt cuộn theo
  ảnh (không ghim, như Mac), tiêu đề 20 semibold · nơi 15 secondary · số "48 photos" / "3 photos · 2 videos" bên phải;
  năm khác năm nay ghi thêm năm ("Sunday, September 28, 2025"); nơi = thị trấn nhiều ảnh nhất của ngày, đọc một lần
  cho cả thư viện mỗi lượt index/đổi Photos (`FrameDayHeaders`, `LibraryQueries.placesByDay`); tôn trọng Group by Day
  và chỉ khi sắp theo ngày.

## 2. Search và lọc — `IP_Search`, `IP_AdvancedSearch`

- Search là **ô trên toolbar** (rộng ~264), không còn tab. Điều kiện thành **viên** trong ô (Brand Sony · Focal 85mm,
  `.searchable(text:tokens:)`), mỗi viên có nút xoá; ⌘F đặt con trỏ vào ô.
- **Nội dung theo [FS-01.03c](../FS-01-library/03c-search-like-photos.md)** (Search giống Photos, 2026-11-14 — thay
  bản popover "In this search / smart album khớp" của FS-21 10-04), cách vẽ theo bản Mac (03c §8): danh sách gợi ý thả
  dưới ô (`.searchSuggestions`) — dòng đọc hiểu đầu tiên khi có, ≤ 8 dòng gợi ý (ảnh 40, phần gõ đậm, loại, số ảnh),
  Did you mean (03c §6), dòng "Reading N photos…" khi đang index; chọn dòng = viên.
- **Kết quả ngay trong vùng nội dung** (03c §4): lưới của cửa sổ đổi thành ảnh khớp 0,15 s sau phím cuối, đầu lưới
  `Photos · N`; gợi ý thu còn ≤ 5 dòng khi có kết quả. Không cần Open in Library — ô tìm đã nằm trên Library. Chip mời
  (03b §3) và `Remove Filename Search` nằm ở thanh phạm vi như Mac. 0 ảnh: `No Results` + `Try a different search.`
- **Ô trống**: **Recents = một hàng 6 thẻ** (người dùng 2026-11-23, như 03c/03b §5) nằm trên lưới, dưới toolbar — thẻ
  150–200pt, 3:2, `Clear`; vùng nội dung hẹp (inspector mở 656pt, dọc) chỉ vẽ số thẻ vừa (≥ 150pt mỗi thẻ, không tràn).
  Danh sách thả dưới ô: dòng "Reading N photos…" khi đang index, rồi **In Your Library** (2 Camera, 2 Lens, 2 Place, năm
  mới nhất — 03c §5); thư viện rỗng: dòng "Try: …". *Code 2026-11-24 (row 22c):* `FrameSearch.swift`; đang có kết quả
  thì Filter và Select rời toolbar (chọn trên kết quả: row 22d), bắt đầu tìm khi đang chọn thì thoát chọn.
- Dưới toolbar: dải phạm vi All Sources · Photos Library · Folders and Drives · Servers (FS-19) và Save as Smart Album….
- Advanced Search: form sheet 700×640 trên Library mờ; luật nháp và Discard Changes? giữ như FS-01.05b §5.
- Filter and Sort (toolbar): cùng các dòng của menu Filter hôm nay (FS-01.05b), mở dạng menu từ nút.

- Duo inner giữ 5 thẻ Recents; bố cục iPhone < 700 (Split View hẹp) giữ màn Search của iPhone (03c, 3 thẻ).

## 3. Viewer — `IP_Viewer`, `IP_Metadata`, `IP18_ViewerRating`, `IP19_ViewerMenu`, `IP_Share`, `IPP16_InfoKeywords`

- Mở **trong cửa sổ**: sidebar ẩn, Back về lưới đúng chỗ cuộn và lựa chọn. Vuốt ngang vẫn lật ảnh, pinch phóng.
- **Hành vi giống Photos của [FS-02 §8](../FS-02-photo-detail/README.md) áp nguyên trong khung** (2026-11-13…23):
  mở là ảnh phóng ra từ ô, Back hoặc **vuốt xuống** (ảnh theo ngón, nhỏ dần tới 60%, nền mờ cho thấy lưới) đóng và
  ảnh thu về ô của ảnh đang xem; ±2 ảnh giải mã sẵn; Esc đóng. **Chạm 1 lần** đảo một cờ `chromeHidden`: ẩn toolbar,
  filmstrip, inspector, transport video, nền đen; chạm lại hiện tất cả, inspector về đúng trạng thái trước (nhớ theo
  màn, 01 §4). Vì §8 nói "mở Info thì chrome hiện lại", inspector không bao giờ mở khi chrome ẩn; phím I/⌥⌘I khi
  đang ẩn thì hiện chrome cùng inspector. Vòng tải iCloud 22pt vẫn hiện khi ẩn (`IP_ViewerCloudDownload`).
- Sao/cờ đổi bằng phím hay menu báo bằng **toast** (FS-01.12 §7); không có bảng tóm tắt cạnh nút.
- Toolbar: Back · tên file + nhãn định dạng, dòng phụ ngày · "12 of 112"
  · `[Zoom · Favorite · Rotate Counterclockwise · Markup · Share · Delete · ⋯]` · Hide Inspector. **Không** có Show
  Sidebar cạnh Back (row 22f1): Viewer có cả cửa sổ, Back là đường ra; ⌃⌘S vẫn mở sidebar nếu muốn. Capsule giữa lấy
  từ `CommandCatalog.viewerToolbar`; Zoom là popup `Fit ⌃⌄` (đang phóng thì chrome đã ẩn nên luôn đọc Fit; Zoom In =
  chạm đúp). Toolbar thay thanh kính dưới đáy của cover — trong khung không còn thanh đó, không còn nút ✕.
- **Đẩy (push) trong ngăn nội dung** bằng `navigationDestination`, phóng ra từ ô (`.zoom`, iOS 18+; iOS 17 đẩy
  thường). Cử chỉ kéo-đóng riêng của zoom và vuốt-lùi mép/nội dung của stack đều tắt (ở ảnh 1, vuốt phải từng pop
  Viewer — 22f R1); đóng bằng Back, Esc, ⌘[, hoặc vuốt xuống: trang giữ nền đặc trong lúc kéo (dưới một push không
  có lưới để nhìn xuyên), thả quá ngưỡng thì zoom thu ảnh về ô.
- **Sidebar do khung giữ** (`ShellViewerPresence`): ẩn khi Viewer mở, trả về như cũ khi đóng — kể cả khi màn bên dưới
  mất đi (đổi hàng, ⌘F, Go to Date…, chọn lại hàng đang đứng) hay xoay qua mốc 1100 (khi đó trả về theo bề rộng mới).
- **Thanh menu sống trong Viewer** (không còn `shellIsCovered`): Go › Back ⌘[ đóng Viewer; các hàng Image
  (`CommandCatalog.viewerMenuBar`: Create › Markup, Rotate ×2, Favorite, Rating, Pick/Reject/Clear, Adjust Date/Location,
  Duplicate, Print…, Delete) và View › Show Inspector tác động lên **ảnh đang xem**, không lên lựa chọn của lưới phía
  sau; hàng Image khác tắt. Go tới hàng khác đóng Viewer.
- Single · 2-Up · Survey đã bỏ 2026-10-24; Compare từ chế độ chọn là màn A/B của Duplicates ([FS-01.08](../FS-01-library/08-compare.md)).
- Filmstrip cao 100 ở đáy vùng ảnh, ô 64 cách 6, ô hiện tại viền amber 3 trong viền nền 2; chạm ô để nhảy (row 22f3,
  `ViewerFilmstrip`: ô lười, ảnh nhỏ cục bộ — không tải iCloud; ẩn cùng chrome; chiều cao vào khoảng chừa cho transport video).
- Inspector 360 (thay cột Photo Info; `ViewerInspector`, row 22f2): Rating and Flag (5 sao 44 · None/Pick/Reject) ·
  Histogram · Caption and Keywords (iOS 27 — dưới 27 Photos không có caption/keyword để đọc, đoạn không vẽ) · Camera and
  Lens (+ 4 ô ISO/Focal/Aperture/Shutter, dòng EV · chương trình · đo sáng khi đã đọc file) · Location (bản đồ 64) · File
  (Source, Original, Dimensions; nút **Get Info** cạnh tiêu đề cuộn xuống) · **Get Info** là đoạn cuối **trong
  inspector** (luật ít cửa sổ, người dùng 2026-11-23 — không còn form sheet 700×640): các nhóm của FS-02.03 §3 theo đúng
  thứ tự V4, hai dữ kiện mỗi hàng (một ở cỡ chữ accessibility), rồi **Show All Raw Metadata** mở ngay tại chỗ. File chỉ
  được đọc (ImageIO, có thể tải bản gốc) khi đoạn Get Info lộ ra hay khi bấm ⌘I; trước đó là dữ kiện của index. Cùng thứ
  tự với inspector Viewer của Mac (FS-18.02 §6). Rating and Flag là control sửa được nên đứng đầu; section **Status** của
  FS-02.03 §3 trong khung này chỉ còn `Original · In iCloud`, đứng ở hàng Original của File ("In iCloud · 48.2 MB", ảnh có
  sẵn thì chỉ cỡ file). Toolbar ngang: nút **Show/Hide Inspector** (`sidebar.trailing`, nhấn = đang mở) ở cuối capsule.
  Chạm ẩn chrome thì inspector ẩn theo và về đúng trạng thái; **phóng to không ẩn inspector** (trang đổi bề rộng dưới
  ngón đang phóng). Mở/đóng cột nhớ theo cửa sổ (`viewer.isInspectorPresented`, mặc định mở như board). Nền inspector Viewer **đặc** (không kính iOS 26 — nằm cạnh ảnh, màu ảnh từng loang qua); ảnh và filmstrip dừng ở mép cột. Xoay/kéo cửa sổ hẹp lại qua 1100: đợi 300 ms cửa sổ đứng yên rồi mới đổi cột → sheet; rộng ra thì đổi ngay.
- Share: popover từ nút Share — Copy · Save to Files · Share With Location · Share Without Location (FS-08.06).
- Dọc: toolbar Back · Favorite · Info · Markup · Share · ⋯ · Delete; Info (hay I, ⌘I) là sheet dưới cao 576 tiêu đề "Info" có
  Done, cùng nội dung inspector (board `IPP_Viewer` + `IPP16_InfoKeywords`). Sheet là modal: khi nó mở, thanh menu nhường (⌘[ / ⌘⌫ không tác động phía sau) nên I và ⌘I không đóng được — Done hoặc vuốt xuống đóng. Trên iPadOS 26 sheet nổi giữa màn. Xoay qua mốc 1100 khi đang mở: cột ↔ sheet,
  cùng ảnh (AC-26). Mọi nút toolbar dọc chạm ≥ 44×44 (AC-59).

- **Nền Viewer theo sáng/tối của hệ thống** ở mọi thiết bị (iPhone, iPad, Duo, Mac) — Viewer không phải tầng D
  (MAC_STYLE v3). Inspector và sheet Info đi theo; luật "luôn tối" của FS-02.03b §2 bỏ. **Đã ship** qua FS-02 §8 D2
  (chrome hiện → `systemBackground`, chrome ẩn → đen; AC-7 iPad sáng + tối ✅).

## 4. Đã bỏ: Editor ngang — `IP1_Edit` … `IP24_FileName`

*2026-12-27:* không còn lối vào Editor trên iPad ([FS-05.05 §2](../FS-05-markup/05-open-and-save.md)); §4–§5b còn đây tới khi code bị xoá.

- Tầng D. Toolbar: `[Show Sidebar | Back]` · tên file (▾ Edit Version khi ảnh là cặp RAW + JPEG) + dòng phụ
  "Photos Library · Fujifilm X-T5 · 3 of 48" · segmented **Adjust · Crop · Mask · Heal · Markup** · một capsule
  `[Undo · Redo | History · Reset All · Revert · Recall | Fit · Hide Inspector | Compare]` · **Save** (code row 23a,
  2026-11-25; board `IP*`/`IPP*` sửa theo). Hàng toolbar ở y 32 dù thanh trạng thái ẩn (giữ dải 24, nút góc tránh góc bo màn hình), cột tên file 279 để công cụ đứng ở x 408 như board (row 23b). Công cụ vào hàng thứ hai khi cửa sổ < ~1210 (dọc, Split View); cửa sổ hẹp tới mức tên file còn < 136 (Split View ~700–
  800) thì tên file xuống đầu hàng thứ hai, công cụ ở cuối hàng (row 23b).
  Trong công cụ Save vẫn ở cuối; Reset/Cancel/Apply ở chân inspector (36 vẽ / 44 chạm, chữ 15 — board `IP3`–`IP6`,
  `IP10`/`IP11`, `IPP2`/`IPP5`–`IPP7`, `IPP10`/`IPP11` vẽ chân này từ row 23b).
- **Compare** (◧, "Before and After" trên board) là lệnh cuối, **ngay trước Save** — luật "luôn" của
  [FS-03.18 §6](../FS-03-photo-editor/18-editing-feel-like-lightroom.md) (người dùng 2026-11-22: băng theo board FS-03.17,
  Compare cuối băng). Chạm = bật/tắt so sánh chia đôi, vạch kéo được, phím `B`; giữ ngón trên ảnh vẫn xem gốc. Board
  `IP1_Edit`…`IP24`, `IPP*` vẽ Before and After giữa cụm — sửa board khi code.
- **Không `⋯`** (người dùng 2026-11-23: "iPad editor band has no ⋯, same as iPhone"). History · Reset All · Revert ·
  Recall nằm trong capsule toolbar (băng FS-03.17); Revert và Recall mờ khi không có gì để làm, không biến mất.
  Copy/Paste Edits: phím ⇧⌘C/⇧⌘V và menu chuột phải trên ảnh. Source (RAW/JPEG) là menu trên tên file.
  Bỏ khỏi màn hình (vẫn ở chỗ khác): Use as Reference (giữ lâu ô filmstrip), Show Mask Overlay/Invert/Reset Curve
  (trong panel của công cụ). Ẩn inspector thì histogram ẩn theo (không có pill trên toolbar) — giữ nguyên ở row 23b:
  histogram là một phần của inspector, Hide Inspector là để nhìn ảnh trọn khung.
- Inspector 360: histogram có hai nút cảnh báo cháy sáng/tối và dòng EXIF dưới đồ thị (ISO · tiêu cự · khẩu · tốc độ,
  chỉ phần dữ liệu có) · Look [tên look ▾ — mở Presets ở sidebar] + Amount (ô số 0–100, mờ khi ảnh không có look) · các nhóm Light · Tone Curve · Color ·
  Color Mixer · Point Color · Grading · Effects · Lens Blur · Detail · Optics · Calibration, **mở/gập** từng nhóm, Auto, Reset.
- Sidebar trái 320 (tối): Presets — My Looks · Presets · LUTs, và History (segmented Presets | History). Cửa sổ
  hẹp (ảnh còn < 400 giữa hai cột, vd. dọc có inspector) thì sidebar **phủ** lên ảnh, ảnh tối 35% sau nó; chạm
  ra ngoài (lên ảnh) hoặc Esc thì sidebar đóng. Esc đóng sidebar trước. Nhiều ảnh: filmstrip 100 dưới ảnh, ô 88×60.
- **Lưu giữ kiểu iOS**: Save mở sheet Save Edit 600 (Save Changes · Save Copy, JPEG | HEIC, Metadata — FS-03.17 D6);
  dòng phụ "DSCF4127.RAF · Photos Library · 9 adjustments" (đếm slider đã đổi, look, khung, từng mask, từng lớp markup…).
- *(bỏ 2026-12-27 cùng `editorMenuBar`)* Thanh menu khi Editor mở: Edit › Copy Edits ⇧⌘C · Paste Edits ⇧⌘V · Sync Edits (nhiều ảnh) · Revert to Original…,
  View › Show Original (`\`, cùng việc với B) — trả lời cho ảnh trên khung; mờ khi đang mở/lưu, đang gõ chữ, hay sheet/alert
  của Editor đang mở (`CommandCatalog.editorMenuBar`, row 23b).
  Không tự lưu như Mac; lưu ảnh nguồn thư mục/server theo FS-19.

## 5. Editor dọc — `IPP1_Edit` … `IPP20_FileName`

- Giữ **cột inspector** ~360 bên phải (ảnh 668 rộng), không thành sheet — chỉnh ảnh cần thấy cả ảnh lẫn slider.
  Cột chạy lên tới ngay dưới hàng toolbar thứ nhất, cạnh hàng công cụ (hàng công cụ chỉ nằm trên ảnh, row 23b).
- Toolbar một hàng (Back · Undo · Redo · Before and After · Zoom · ⋯ · Hide Inspector · Save), nút 44; segmented công
  cụ là hàng thứ hai ở y 92. Presets mở sidebar **phủ** (`IPP4_Presets`).

## 5b. Editor: iPad theo board, iPhone đổi tên

- Editor iPad theo board, **thay FS-03.17a cả file** (người dùng 2026-11-22) và phần iPad của FS-03.17 §3 (cột 280,
  băng đĩa nổi, dải 6 công cụ, danh sách phẳng). Phần chung của 17 §5 (thước Transform, tay nắm lớp, hàng chữ
  B·I·U/px — row 19, 19c) giữ ở iPad; phần Duo (17b, 17c) không thuộc FS-21.
- Một công cụ một tên ở mọi thiết bị: **Edit → Adjust**, **Transform → Crop** cả trên iPhone và Duo (người dùng
  2026-10-04; code iPhone vẫn `Edit`/`Transform` ở `EditorToolBar.swift:14-15` — task 8). Row 19e (2026-11-23) sửa
  board `PH07`/`PH08` thành "Transform" theo FS-03.13b bản cũ; task 8 đổi cả hai board về "Crop" cùng code.
- iPhone và Duo **giữ bố cục** FS-03.13 (dải 6 công cụ, panel 246, danh sách phẳng); nhóm gập được chỉ ở iPad.

## 6. Collections — `IP_Collections`, `IP_AlbumDetail`, `IP_SmartAlbum*`, `IP_OnThisDay`, `IP_Duplicates`, `IP_Creations`, `IP_VideoProjects*`

- Không còn tab: hàng sidebar **Albums** mở trang album theo board (hero On This Day + Recently Viewed/Shared, Smart/My Albums,
  Media Types); công cụ đã sang trang Utilities (`IP_Utilities`: card Statistics trải ngang trên cùng, dưới là Library · Create ·
  Elsewhere thành cột độc lập, 2026-10-24) và nhóm Utilities của sidebar, mỗi hàng mở thẳng màn của nó; On This iPad (`IP_OnThisIPad`) và sheet Keep
  (`IP_KeepOnIPad`) theo intent `2026-10-19-keep-offline`. Toolbar trang album (row 22c8, phương án 2 của Q22c7 —
  app theo board): **tiêu đề trái** (tên hàng, 20) trên **dòng đếm** `N albums · M smart albums` (số ô của My Albums và
  Smart Albums, số ít/nhiều đúng) · **Sort By** (Custom Order · Name · Most Photos — chỉ xếp My Albums, nhớ qua lần mở,
  như Mac FS-18.04 §1; tiêu đề menu "Sort My Albums") · ô **Search Albums** 240 của chính trang (không phải
  `.searchable`: ô hệ thống luôn đứng cuối và nở ra khi gõ, đẩy hai nút kia) — lọc mọi album trên trang theo **mọi
  từ** gõ vào (không phân biệt hoa thường, dấu); đang tìm thì ẩn hero, People and Pets, Network, Sources; không còn gì →
  "No Results"; nút Clear xoá ô; **Esc** xoá ô và cất bàn phím (lúc đang gõ: key command của chính ô — `UITextField`; ô đã cất mà còn chữ: Clear `.cancelAction`; đang ghép chữ Telex/kana thì Esc là của bộ gõ); Return cất ô, giữ chữ (row 22c9; Esc chỉ kiểm được trên bàn phím thật — REAL_DEVICE_CHECKS §C) · **`+ ▾`** viên accent 64×44 (New Album, New Smart Album, Customize). Dòng đếm và số ở hàng
  sidebar **Albums ›** đếm cùng một thứ: các hàng dưới Albums › (album ShotDex + album người dùng tạo trong Photos). Trang Utilities: tiêu đề trái, không dòng phụ; hàng **Hidden luôn có** (kể cả 0). Sidebar ẩn thì Show
  Sidebar của hệ thống đứng trước tiêu đề. iPhone/Duo không đổi (tiêu đề lớn, `+`, Hidden chỉ khi > 0).
- Album, smart album: header + lưới như Library; Edit Smart Album là form sheet 700×640.
- Places và Trips: đã gỡ khỏi app 2026-10-24 (board `IP_Places`, `IP_Trips` xoá theo).
- Collages: lưới theo tháng, thẻ 242×224, `+` New Collage.
- Duplicates: theo **[FS-06.06](../FS-06-collections/06-duplicates.md) màn rộng** (v3 + người dùng 2026-11-16 trên canvas
  iPad — thay bản "segmented 4 đoạn + danh sách nhóm 360 + chi tiết" của FS-21 10-04): **một hàng** Back · *Duplicates* ·
  hàng lọc **Exact · Similar · Burst** (rộng 340) ở giữa · ⇅ ↻; không dải trạng thái, không chữ "Checked …" (đang kiểm:
  vòng xoay nhỏ, ↻ thành ✕ Stop Checking). Thẻ nhóm có thanh All Keep / All Trash · Keep All / Delete N. So sánh A/B
  `IP_DuplicatesCompare` là cùng màn với Compare của lựa chọn. Không Back trong khung: mở từ hàng sidebar hay từ trang Utilities đều là màn gốc (01 §2, 22c4).

- Số đo trang album ở 1016pt theo board: hero **764×150**, tile album **159**. DESIGN §10.1e (hero 260 ở regular) và
  §10.1d (tile 192) đổi theo cho khung FS-21; iPhone và Duo giữ số của hai mục đó.

## 7. Statistics — `IP_Statistics`, `IP_ChartEditor`, `IP_DateRange`

- 3 cột thẻ 328 ở 1016pt — đúng luật ≥ 320, 2…3 cột (FS-07.01 §6); Insights trải hết bề rộng. Biểu đồ kiểu C (DESIGN §3.4).
- Đầu mỗi thẻ: đổi kiểu vẽ (donut/cột, cột/đường) và ⋯ 44; iPhone đổi kiểu qua ⋯ của thẻ ([01b §5](01b-windows-and-access.md)).
- Donut đếm ảnh: giữa vòng là **Total** (nhãn mono chữ hoa) trên tổng số các phần (số mono, DESIGN.md §2a); donut trung bình không có ô giữa.
- `+` trên toolbar: Add Chart · Reorder Charts (FS-07.03 AC-29). Chart editor form sheet 700×640 xem trước sống;
  Date Range là sheet chồng, hai tháng một hàng.
