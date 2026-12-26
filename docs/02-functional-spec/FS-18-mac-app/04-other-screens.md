# FS-18.04 — Các màn còn lại

`FS-18.04` · board `MAC_Collections` · `MAC_AlbumDetail` · `MAC_Statistics` · `MAC_Settings*` · `MAC_CameraDatabase` ·
`MAC_Collage` · `MAC_Compress` · `MAC_Merge` · `MAC_VideoStudio*` · `MAC_Support` · cập nhật 2026-10-04

**Một câu:** mỗi màn của iOS có một chỗ trên Mac — điểm đến ở sidebar, công cụ tầng D trong cửa sổ, Settings và
Support là sheet trên cửa sổ Library (2026-11-07: ít cửa sổ); Settings là cửa sổ riêng của hệ thống.

## 1. Albums và các điểm đến (D19)

- Sidebar › Collections › Albums mở màn **Albums**: toolbar "Albums" + "38 albums · 7 smart albums", **Sort By ▾**,
  một nút **+** (New Album ⌘N · New Smart Album… ⌥⌘N · Customize).
- Thứ tự theo [FS-06.01](../FS-06-collections/01-tabs-tokens-and-album-management.md) §2: hàng hero (On This Day +
  Recently Viewed / Recently Shared) → Pinned → People and Pets → Smart Albums → My Albums.
- Cover 135, **tên nằm trên đáy cover, không số dưới cover, không thư mục album** (D19). Số chỉ ở sidebar.
- Album: đầu trang cover 104 · tên · "August 9 – 22, 2026 · Reykjavík, Vík, Höfn, Akureyri" ·
  "412 photos · 18 videos · 61.4 GB"; lưới cùng engine với Library (8 cột ở 1440), Grid/List như Library.
- Smart album: sheet **640×560**, Match all/any, nhóm điều kiện lồng, thân cuộn
  ([FS-06.08](../FS-06-collections/08-smart-albums.md)); điều kiện Source thêm theo FS-19.
- On This Day: lưới theo năm (§1.1). (Places với inspector cụm và nút Show Trip đã bỏ cùng Places/Trips, 2026-10-24.)
- Duplicates: segmented mức khớp **Exact · Similar · Series · Bursts**, danh sách nhóm 340 bên trái, hai bản cạnh
  nhau, Rescan, **Merge N Groups…**; chỉ gom trong một nguồn (D7, FS-19,
  [FS-06.06](../FS-06-collections/06-duplicates.md)).
- Collages (`MAC_Creations`): thẻ theo tháng; chuột phải Open in Collage · Show in Library · Export… · Share… ·
  Remove from Collages…. Video Projects: thẻ project, New Video Project, xác nhận xoá bằng alert.

### 1.0 Màn Albums (board `MAC_Collections`) — trạng thái 2026-11-07

- Đã có: toolbar ◀ ▶ · "Albums" + "6 albums · 2 smart albums" · **Custom Order ▾** (Custom Order = thứ tự trong
  Photos · Name · Most Photos — PhotoKit không có ngày tạo album; nhớ qua lần mở, chỉ áp My Albums) · **Search Albums**
  (lọc theo tên ở mọi mục, cả People and Pets; số ở đầu mục theo kết quả; không khớp: "No Results") · nút **+** amber
  48×36 (New Album… → hộp đặt tên, tạo trong Photos — album rỗng vẫn hiện, bìa "No photos"; không đủ quyền: mờ kèm gợi ý
  System Settings; New Smart Album… → sheet).
- Thẻ hero **On This Day**: ảnh mới nhất của ngày, "On This Day" · ngày · "26 photos from 3 years"; bấm → On This Day.
  Không có ảnh: nền xám + "Nothing from earlier years today". Bên phải **Recently Viewed** / **Recently Shared** (4 ảnh
  nhỏ, từ `RecentActivityStore`; Mac ghi lại mỗi lần Share), chỉ hiện khi có.
- Mục: **Pinned** (`CollectionPinStore`, chung khoá với iOS; chuột phải › Pin / Unpin; thẻ đã ghim có dấu ghim) và
  **People and Pets** (ảnh có mặt người / chó mèo theo lượt quét, chỉ hiện khi có) chung một hàng · **Smart Albums N**
  (dấu bánh răng; smart album không ảnh: "No photos") · **My Albums N** (album thường của Photos, cả album rỗng). Thẻ 135
  vuông, góc 12, tên 13 medium dưới.
- Chuột phải thẻ: Open · Pin/Unpin · (album Photos) **Rename Album…** (hộp tên) · **Delete Album…** (hỏi lại: "The album
  goes from Photos on all your devices; its photos stay in the library.") · (smart album) **Edit Smart Album…**. Thư viện
  demo không bao giờ gọi Photos: đổi tên / xoá báo "The demo library's albums can't be changed.".
- Bấm thẻ: album của Photos mở như một chỗ của Library (lưới, chọn, menu như Library; tiêu đề là tên album; hàng Albums ở
  sidebar vẫn sáng; **Back ⌘[** về Albums), smart album → màn smart album, People/Pets → lưới ảnh có mặt người / chó mèo.
- **Màn smart album** (board `MAC_SmartAlbum`, 2026-11-07, `MacSmartAlbumHeader`): là Library trên luật của album
  (`LibraryPlace.rules`) nên có đủ toolbar của Library — ◀ ▶ · Grid | List · Filter and Sort · Share · Show Inspector ·
  **Search Album** — viewer (Return / double-click), menu chuột phải, chọn, xoá qua cổng hỏi server trước (FS-19.07 §9).
  Tiêu đề toolbar là tên album, dòng phụ "Smart Album" (đang chọn thì "N selected · size"). Dưới toolbar, header: mỗi
  điều kiện một chip (biểu tượng + chữ, cao 24, nền fill) — **bấm chip mở Edit Smart Album…** — rồi "40 photos"; bên phải
  dòng tiến độ On Server ("Checking · 40 of 226", câu mismatch xuống dòng) và dòng kiểm originals (vòng tiến độ). Ô ảnh
  có dấu "on server". Không có header ngày (một dải ảnh như album). Header ẩn khi viewer mở. Không ảnh nào khớp:
  "No Photos Match". Lượt kiểm On Server / originals xong một đợt thì lưới đọc lại (originals tối đa 3 s một lần).
  Recently Viewed (ảnh đã Quick Look) / Recently Shared (ảnh đã Share) chỉ là ảnh, chưa mở được (chờ Viewer).
- VoiceOver: mỗi thẻ là một nút "Kyoto Autumn, 8 photos, pinned" / "…, smart album"; Pin/Unpin là action.
- Hiệu năng: album đọc lại khi album/ảnh đổi (gom 1 s), phần còn lại (On This Day, People/Pets, bìa smart album) đọc riêng;
  đếm + bìa mỗi album là hai fetch nhẹ (bìa `fetchLimit` 1); bìa ảnh lấy bản trên máy, không chờ mạng; danh sách thẻ dựng
  một lần mỗi lần vẽ, sắp xếp lưu sẵn.
- Chưa có: danh sách album con dưới hàng Albums ở sidebar và kéo ảnh vào album (board vẽ), album dùng chung (Shared),
  thư mục album của Photos, Customize thứ tự mục.

### 1.0b Một album (board `MAC_AlbumDetail`)

- Mở từ Albums hoặc từ danh sách dưới hàng **Albums** ở sidebar (chevron Show/Hide Albums cạnh số, nhớ qua lần mở; mỗi album
  một hàng thụt vào, số ảnh bên phải, tên dài có tooltip; tối đa 12 hàng rồi "Show All Albums…" mở Albums; album đang mở sáng
  hàng của nó; danh sách chỉ đọc khi đang hiện, bằng số ước tính của Photos).
- Đầu trang thay tiêu đề toolbar: bìa 104 góc 12 (ảnh mới nhất) · tên 26 bold · "August 9 – 22, 2026 · Reykjavík, Vík, Höfn,
  Akureyri" (khoảng ngày + tối đa 4 nơi chụp nhiều nhất, khi index biết) · "412 photos · 18 videos · 61.4 GB · 2 selected".
  Đọc ngoài luồng chính khi album đổi.
- Lưới phẳng 8 cột ở 1440 (không chia ngày), Grid/List, Filter and Sort, Share, Inspector, chọn, chuột phải, phím như
  Library; ô tìm "Search Album" tìm trong album (không có thanh phạm vi nguồn); khi tìm, dòng số là "3 of 412 photos" và bìa
  giữ nguyên. Chuột phải có **Remove from Album** (bỏ khỏi album, ảnh còn trong thư viện) và Add to Album không liệt kê
  chính album đang mở. Album rỗng: "Empty Album — add photos with Add to Album". **Back ⌘[** về chỗ đã mở album (Albums
  hoặc chỗ trước ở sidebar). Album bị xoá trong Photos khi đang mở → về Albums.
- Chưa có: kéo ảnh vào một album ở sidebar (board vẽ), toolbar khi bỏ tiêu đề nằm giữa thay vì sát phải (macOS 26+
  `ToolbarSpacer`), sắp xếp riêng của album (Album Order), đổi bìa, Undo cho Remove from Album, mở album 20k ảnh còn chờ
  PhotoKit liệt kê id (~1 s, ngoài luồng chính); hàng sidebar cao 32 thay vì 28 của board (cả sidebar, chờ quyết).

### 1.1 On This Day (board `MAC_OnThisDay`, hành vi theo [FS-06.07](../FS-06-collections/07-on-this-day.md))

- Sidebar › Collections › On This Day, Go › On This Day. Là một **chỗ của Library** (`LibraryPlace.onThisDay`): ảnh
  chụp đúng tháng/ngày này ở các năm trước, đọc từ index bằng một khoảng thời gian mỗi năm (`OnThisDayWindows`,
  giờ máy, 29/2 chỉ năm nhuận) trên pool GRDB — không quét PhotoKit, không chặn click. Mọi nguồn (Photos, thư mục,
  server) đều vào.
- Toolbar: ◀ ▶ · "On This Day" + "October 4 · 26 photos from 3 years" · **Choose Date** (popover lịch tháng +
  Today, Today mờ khi đang là hôm nay; chỉ tháng/ngày được so) · **Play Slideshow** (mờ cho tới khi có
  Viewer) · **Share ▾** (dịch vụ chia sẻ cho ảnh đang chọn; mờ khi chưa chọn) · Show/Hide
  Inspector. Không có Grid/List và Filter and Sort (board không vẽ); ⇧⌘L ở đây kêu beep, không mở gì.
- Lưới: mỗi năm một đoạn, **năm cũ ở trên** (board; FS-06.07 §4 "cùng chiều Library"), đầu đoạn "2021" (15 semibold, như đầu ngày của Library)
  + "5 years ago · Hanoi, Vietnam" (nơi chụp nhiều nhất năm đó, khi index đã biết) + số ảnh bên phải. Chọn, chuột
  phải, phím đánh dấu, inspector như Library.
- Ngày không có ảnh: "Nothing from November 8" + "No photo was taken on this day in an earlier year." + nút
  **Choose Date…**.
- Vào On This Day luôn mở **hôm nay**, và bỏ filter của Library (chỗ này không có nút Filter nên filter không được
  lọc ngầm); một search đang chạy thì giữ. Tiêu đề phụ luôn mở đầu bằng ngày; khi search thu hẹp: "November 7 ·
  12 photos". Năm đếm ngoài luồng chính.
- Lịch của Choose Date là lịch **2024** (năm nhuận) để chọn được 29/2; năm không có nghĩa. Go › **Choose Date…**
  (không phím tắt — ⌥⌘D là của Dock) là đường bàn phím. Ngày chọn được tô màu hệ thống (NSDatePicker không theo
  `tint`) — ngoại lệ control hệ thống, không phải amber.
- "5 years ago" chỉ hiện khi ngày là hôm nay; ngày khác chỉ ghi nơi chụp.
- Mở ra (đổi ngày, vào chỗ) thì cuộn tới năm mới nhất ở đáy; xoá ảnh hay index thêm ảnh thì giữ nguyên chỗ cuộn.
- Thứ tự luôn theo ngày chụp, không theo Sort By của Library; năm tính theo lịch Gregorian (lịch Nhật/Phật lịch
  vẫn đúng ngày).
- Chưa có: lời nhắc hằng ngày trên Mac (Settings › On This Day Reminder), mở thẳng ngày từ thông báo, Slideshow.

### 1.2 Hidden (board `MAC_Hidden`, hành vi theo [FS-19.04 §3](../FS-19-photo-sources/04-deleting-and-duplicates.md))

- Sidebar › Collections › **Hidden** (sau smart album), số bên phải; hàng chỉ hiện khi có ≥ 1 ảnh ShotDex đã ẩn (hoặc
  khi đang mở nó). Không phải album Hidden của Photos.
- Toolbar: "6 Hidden Photos" + "6 photos · ‹nguồn›" (đang chọn: "2 selected · 48 MB") · Share ▾ (mờ khi chưa chọn,
  "Select photos to share") · Show Inspector · nút amber **Unhide** / "Unhide 2 Photos" (⌘L, mờ khi chưa chọn).
  Image › Unhide N Photos ⌘L thay Image › Hide… khi mục này ở trước.
- Ghi chú dưới toolbar: "Photos hidden in ShotDex" + họ rời All Photos, search, album, smart album, Statistics tới khi
  unhide; file không bị đổi; mọi ảnh ở một server thì thêm "These N are still on “NAS Home”, which ShotDex can only
  hide, never delete from."; dòng "The Hidden album in Photos is separate…".
- Lưới chung, theo ngày; chọn, chuột phải, phím đánh dấu, inspector như Library. Unhide bỏ ẩn **mọi** bản sao, ảnh về
  lưới; hết ảnh: "No Hidden Photos"; rời mục thì hàng sidebar biến mất.
- **Hide** trên Mac: Image › **Hide…** ⌘L và chuột phải › **Hide…** trên lựa chọn → hộp "Hide N Photos?" với các lệnh
  của `HideCommandPlan` (Hide, hoặc Hide in Photos · Hide in ShotDex Only khi có ảnh vừa ở Photos vừa ở nơi khác) +
  Cancel (Hide in ShotDex Only đứng đầu và là mặc định — không đụng Photos; khi đụng album Hidden của Photos thì hộp
  nói vậy và nói phải bỏ ẩn trong app Photos); chạy `HideService` ngoài luồng chính, theo thứ tự, rồi lưới, mục Hidden
  và số đếm đọc lại (cả khi chạy dở). Đọc kế hoạch lỗi thì báo lỗi, không đoán. **Undo/Redo** (⌘Z) cho phần ShotDex
  ẩn/bỏ ẩn; phần trong Photos thì không. Menu chuột phải trong mục Hidden không có Hide…. Đọc mục lỗi: "Couldn’t Load
  Hidden Photos" + Try Again, không bao giờ "No Hidden Photos". Thư viện demo không bao giờ gọi Photos.
- Chưa có: Grid/List và Filter and Sort trên mục này (board vẽ; lưới là đủ cho vài ảnh ẩn); tên nơi chụp ở đầu ngày.

### 1.3 Xoá ảnh nhiều bản sao (board `MAC_DeleteCopies`, hành vi theo [FS-19.04 §1–§2](../FS-19-photo-sources/04-deleting-and-duplicates.md))

- Move to Trash (⌘⌫, chuột phải, Image) ở All Photos / album khi **≥ 1 ảnh có ≥ 2 bản sao** → sheet 400 rộng thay hộp
  thường: icon app, tiêu đề **đếm bản sao** khi ảnh nào cũng còn bản ("Remove 1 copy?"), đếm ảnh khi có ảnh mất hết bản
  ("Move 1 photo?", "Delete 1 photo?", "Hide 1 photo?"); lời "DSC04512.ARW has 3 copies. Choose the ones to remove; the
  photo stays in ShotDex with the copies you keep." (nhiều ảnh: một câu chung).
- Danh sách: một ảnh → một hàng mỗi bản sao ("T7 RAW Archive › RAW/2026-09-27", "Photos Library", "NAS Home (hide)") với
  "Shown in ShotDex · goes to …" (bản ShotDex hiện và mở) / "Also stored here · would go to …" / "… · can only be hidden in
  ShotDex" (không gọi là "Backup": bản RAW gốc có thể nằm ở ổ); nhiều ảnh → một hàng mỗi nguồn ("2 photos · the copies
  shown in ShotDex · …"), ô ba trạng thái. Mặc định chỉ bật bản ShotDex hiện (đầu thứ tự FS-19.02 §3); bấm cả hàng
  cũng bật/tắt; VoiceOver đọc mỗi hàng là một nút: tên, on/off/mixed và nơi đến.
- Dưới: lời của `MixedDeletionPlan` theo phần đã chọn + "Files go with their paired JPEG and .xmp sidecar." khi có file vào
  Thùng rác + "N copies stay." + "No copy left: the photo leaves ShotDex." khi ảnh mất hết bản + "Photos asks to confirm its
  part." khi có bản Photos + "You'll be asked once more…" khi có nơi không Thùng rác; "ShotDex never edits file
  contents.". Nút Cancel (Esc) · Move/Delete/Hide chữ đỏ (`redText`), không bao giờ là nút mặc định; không chọn gì →
  "Choose Copies to Remove", nút "Remove" mờ với gợi ý "Tick at least one copy".
- Xong: một dòng ở chân cửa sổ (`MacToast`) "Moved 1 file to the Trash. Hid 1 photo on NAS Home." vài giây; chạy dở
  (server giữ lại ảnh, file không chuyển được) thì hộp lỗi kèm phần đã làm. Một lần xoá một lúc mỗi cửa sổ.
- Xác nhận ở sheet là bước hỏi của ShotDex: chạy luôn, chỉ còn hộp đỏ khi có nơi không Thùng rác và hộp của hệ thống cho
  phần Photos. Ảnh không ảnh nào ≥ 2 bản sao → hộp thường như cũ. Trên Mac mọi hộp gọi Thùng rác là "the Trash"
  (trước đây hộp Mac dùng chữ của iPad "Recently Deleted in Files" — sửa cùng lượt).
- Demo `-ShotDexSection deleteCopies`: ảnh RAW có thêm bản trên ổ "T7 RAW Archive" và "NAS Home"; dịch vụ xoá của demo
  không đụng file thật hay Photos.
- Chưa có: sheet này trong smart album và Duplicates (vẫn hộp thường, cùng một lệnh nên hai hành vi); glyph ổ đĩa cho bản
  sao trên ổ (đang là thư mục); chọn bản sao theo từng ảnh khi nhiều ảnh (hiện theo nguồn).

### 1.4 Soạn smart album (board `MAC_SmartAlbumEditor`, hành vi theo [FS-06.08](../FS-06-collections/08-smart-albums.md) §2–§4, §2b)

- Sheet 640×560 nền `sheet`: tiêu đề 15 semibold ("New Smart Album" / "Edit Smart Album" / "Advanced Filter"), dưới là
  dòng đếm sống "Matches 64 photos" (đếm sau 300 ms, ngoài luồng chính; "· Photos not checked yet aren't counted" khi
  có điều kiện Original; "· 1 incomplete condition ignored" khi có dòng dở; "Add conditions to choose the photos." khi
  chưa có gì).
- Hàng Name (300), Media Type All/Photo/Video (segmented amber; dưới Match any ghi "Counts as one condition under Match
  any."), "Match [all ▾] of the following conditions:".
- Khung điều kiện 590×314 r10 nền `card`, cuộn: mỗi điều kiện **một dòng** 32 — trường 136, phép so 128, giá trị
  (ô chữ có gợi ý cho hãng/thân máy/ống kính, popup cho lựa chọn, số + "s"/"mm" + Actual/FF Equiv., ngày dạng ô,
  tháng/năm, "N days" + stepper, 5 sao), **−** xoá dòng, **+** thêm dòng ngay sau. Also on Server: Yes/No ở chỗ phép
  so, server ở chỗ giá trị, dòng Folder ("All Folders"/thư mục, Choose… duyệt server — đọc server + mật khẩu ngoài luồng
  chính). Favorite: "is / is not".
- **⌥-click +** (dòng ngoài cùng) thêm **nhóm**: dòng "[Any ▾] of the following are true" − (xoá cả nhóm) + (thêm điều
  kiện vào nhóm), các dòng con thụt 20; glyph + đổi thành … khi giữ ⌥, tooltip và VoiceOver action "Add Group" nói
  vậy; nhóm mới được cuộn tới. Luôn còn ít nhất một dòng ngoài cùng (để còn + và ⌥+).
- **?** mở popover giải thích all/any và nhóm. **Cancel** (Esc) đóng không lưu. **Create** / **Save** / **Filter**
  (Return, `accentFill`) tắt khi chưa có tên, tên trùng (báo đỏ), chưa có điều kiện hợp lệ, hoặc tên các album chưa
  đọc xong; ghi album ngoài luồng chính, lỗi ghi hiện "Couldn't save: …" và sheet ở lại.
- Demo `-ShotDexSection smartAlbumEditor`: Albums + sheet với ISO range, Shutter, Date in the last, Rating và nhóm Any
  của hai ống kính.
- Chưa có (board vẽ): phép "is not" / "is in year" cho ngày, đơn vị weeks/months/years cho "is in the last" (model chỉ
  có ngày); sheet hiện giữa cửa sổ (hệ thống) chứ không sát dưới toolbar; nút thêm nhóm chỉ qua ⌥ (không có nút riêng —
  board không vẽ); dựng nhóm trên iOS.

### 1.5 Collages (board `MAC_Creations`) — đã dựng (row 45, 2026-11-17)

- **Chỗ:** Utilities › **Collages** (đếm ở sidebar = số collage đã Export). Mỗi lần Export một collage (§4c) ghi một dòng
  Creations với recipe; Export lại một collage mở từ đây cập nhật đúng dòng đó (không thêm dòng). Ảnh vào Photos: dòng giữ
  asset của ảnh; ra file: không giữ đường dẫn file (lần Export mới nhất quyết định). Ảnh không còn khi mở lại: ô trống,
  nhưng dòng vẫn giữ ảnh đó cho ô đó (ảnh quay lại là collage đủ lại); panel nói "N photo of this collage isn’t here".
- **Trang:** "Collages" + "12 collages"; nhóm theo tháng ("October 2026" … "3 collages" bên phải); thẻ 220 rộng: chính
  collage vẽ lại từ thumbnail các ảnh của nó (ngoài main actor, vẽ lại khi recipe đổi), ngày giờ ("Oct 3, 2026 at
  11:20 AM" theo định dạng máy), "4 photos · 1:1".
- **Toolbar:** **Last Edited ▾** (Last Edited · Date Created; nhớ qua lần mở; nhóm tháng theo ngày đang xếp) · **+** New
  Collage (hỏi "Select the photos first" — chọn 2–9 ảnh rồi Image › Create › Collage…; nút Go to All Photos) · **Search
  Collages** (khớp ngày, tỉ lệ, số ảnh, tên file ảnh; không khớp: màn tìm không thấy của hệ thống).
- **Chọn:** bấm thẻ = viền accent 3 pt (chuột phải cũng chọn); Return mở; Delete hỏi Remove. Về từ Collage: đúng thẻ vừa
  mở được chọn và cuộn tới. Đang mở/Share: vòng quay trên thẻ, mở thêm lần nữa thì chờ.
- **Thẻ:** double-click hay chuột phải **Open in Collage** — mở trang Collage (§4c) với recipe đã lưu, subtitle "Exported"
  tới khi sửa; ảnh không còn ở đây để ô trống; không ảnh nào còn: "This collage’s photos aren’t here". **Show in Library** —
  All Photos chọn ảnh collage trong Photos (nếu đã Export vào Photos và còn), không thì các ảnh của nó; không còn gì: hỏi
  "Nothing of this collage is in the library". **Export…** — mở Collage
  và sheet Export ngay. **Share…** — vẽ 2048 px vào thư mục tạm `ShotDexShare` (xoá trước mỗi lần) rồi menu Share của hệ thống tại con trỏ;
  không đọc được ảnh: "The collage couldn’t be shared". **Remove from
  Collages…** — hỏi "Remove “‹ngày›” from Collages?" (ảnh đã Export giữ nguyên; mất đường quay lại collage, không undo được); xoá hỏng: báo, thẻ ở lại.
  Không đọc được danh sách: "Collages Couldn’t Be Read" + Try Again (không bao giờ hiện "No Collages" khi lỗi). Đếm ở
  sidebar cập nhật sau Export và Remove.
- **Trống:** "No Collages" + cách làm một collage.
- **Demo:** `-ShotDexSection collages` — 12 collage của ảnh demo, tháng 8–10/2026, các tỉ lệ của board; mở/Export dùng
  ảnh demo dưới dạng file tạm.
- **Chưa dựng:** đặt tên collage, album "ShotDex Collages" trong Photos, ảnh thu nhỏ dùng đúng ảnh đã Export (đang vẽ lại
  từ ảnh nguồn), nhóm theo năm khi nhiều.

### 1.6 Duplicates (board `MAC_Duplicates`, hành vi theo [FS-06.06](../FS-06-collections/06-duplicates.md) §7.4a, §14.8) — kiểm row 46, 2026-11-17

- Đã có (commit trước: e4238b35, 481e2dba, d6d79077): toolbar "Duplicates" + "N groups" · **Sort ▾** (thứ tự nhóm + Quick
  Clean (N copies)… khi có) · **Check Again** · khi có đánh dấu: "N selected · 71.3 MB" và **Delete N** (⌘⌫); dải lọc Exact /
  Similar / Burst với số; một dòng trạng thái cao cố định ("Checked 2 min ago" / tiến độ + Cancel); mỗi nhóm một hàng: thanh
  **All Keep | All Trash** · **Keep All** / **Delete N**, ảnh 200pt cạnh nhau với Keep/Trash, Suggested, chú thích lý do
  ("Same file", "85mm"…), bảng File · Size · Date · Albums; bấm ảnh đổi Keep/Trash (Trash: viền đỏ, mờ, bảng hồng); chuột phải
  Keep Just This One · Move to Trash/Keep · Keep All · Not Duplicates; ⌥↑/⌥↓ chọn nhóm (viền accent), ⌥K Keep all, ⌥R Trash
  others; chân trang "N selected in N groups · marks are kept…" và nơi ảnh bị xoá đi.
- Sửa ở row 46:
  - **⌘⌫ an toàn:** Image › Move to Trash trên Duplicates là Delete N của các ảnh đã đánh dấu, không bao giờ là vùng chọn còn lại
    của lưới phía sau; mọi lệnh theo vùng chọn (Move to Trash, Hide, Share…) chỉ chạy khi lưới hay viewer đang hiện.
  - Phím ⌥↑/⌥↓/⌥K/⌥R bắt ở cấp cửa sổ khi Duplicates hiện (sidebar không còn nuốt mũi tên/chữ và nhảy sang RAW).
  - Xoá một phần (server không trả lời giữ vài ảnh): ảnh đã xoá rời nhóm, banner đếm đúng, thêm "Some Photos Weren't Deleted";
    đánh dấu không còn là ảnh Photos: "Nothing to Delete" thay vì im lặng (model chung với iOS).
  - **Not Duplicates** có Undo ở chân trang ngay sau đó (đánh dấu của nhóm không quay lại); danh sách Ignored vẫn chưa có.
  - Nhóm bị đánh dấu hết: nút "Delete All N"; nhóm đã Keep All mở lại: "Keeping All" (bấm để bỏ).
  - Chữ: "N to delete · 71.3 MB", chân trang "N to delete in N groups · marks are kept until you delete or change them" (ưu
    tiên hơn tóm tắt lần xoá trước), "Deleted photos stay in Recently Deleted for 30 days"; số ít đúng cho "1 photo not
    checked yet", "Quick Clean (1 copy)…".
  - Ảnh không có PHAsset (demo, ảnh PhotoKit không còn trả) lấy thumbnail theo id thay vì để ô trống; hàng Collages không hiện "0".
- **Lệch board còn lại (chưa dựng):** popup **All Sources** (Duplicates hiện chỉ xét ảnh Photos; FS-18 D7 "chỉ gom trong một
  nguồn" cần model mới), chip "N to delete ›" mở danh sách, danh sách Ignored (bỏ Not Duplicates về sau), nhãn VoiceOver có tên file,
  `groupsWithMarks` tính lại mỗi lần vẽ chân trang (chậm ở thư viện rất lớn), số "~4.2 GB" có thể lấy lại ở sidebar, hàng phím tắt dưới toolbar
  (chỉ có trong menu và tooltip).

## 2. Statistics (D18)

- Sidebar › Utilities › Statistics, Go ⌥⌘6. Tầng A. Toolbar: ◀ ▶ · "Statistics" + "54,027 photos · 1,204 videos" ·
  dòng "Each photo counted once across sources" · popup **Source** · nút **+** (Add Chart · Reorder Charts).
- **Không có popup ngày chung**: mỗi thẻ có khoảng riêng (All Time · This Year · Last 12 Months…), như
  [FS-07.01](../FS-07-statistics/01-dashboard.md) §1.
- Từ trên xuống: Insights ([FS-07.02](../FS-07-statistics/02-insights.md)) · hàng số (Total Photos & Videos · Slow Shutter
  · Median ISO · Average Equivalent Focal Length · Median Aperture) · thẻ biểu đồ **4 cột** ở 1440, thẻ rộng 282.
- Hai biểu đồ thêm: **Time of Day** (24 cột 0:00–23:59, theo giờ chụp như bộ lọc khung giờ
  [FS-01.03b](../FS-01-library/03b-time-of-day-and-acceptance.md)) và **Photos by Weekday** (Mon…Sun). Chúng dựng trên
  hai trục X mới **giờ trong ngày** và **thứ trong tuần** của FS-07.01 §2 — có ở **mọi thiết bị**, không riêng Mac.
- Nhấp một cột/thanh mở Library đã lọc đúng nhóm đó; tooltip "Click to show 412 photos".
- Kiểu biểu đồ **C**: một chuỗi = amber nhạt + mark đáng chú ý amber đậm có nhãn số; nhiều chuỗi = bảng 6 màu cố
  định, có legend ([DESIGN.md](../../../DESIGN.md) §3.4). Chữ trục ≥ 10.
- Một ảnh có bản sao ở hai nguồn được đếm **một lần** (D7, FS-19). Source = T7 RAW Archive đếm ảnh có bản trên T7.
- **Popup Source là bộ lọc tạm của màn**: áp lên mọi thẻ không có điều kiện Source riêng, không ghi vào định nghĩa
  thẻ nào. Thẻ có điều kiện Source riêng **giữ điều kiện của nó**, bỏ qua popup, và ghi tên nguồn đó trên thẻ.
- Sheet sửa biểu đồ 640×560 ([FS-07.01b](../FS-07-statistics/01b-cards-editor-and-states.md)).
- **Đã dựng (row 28, 2026-11-14)** — `ShotDexMac/Statistics/`:
  - Bộ thẻ mặc định của Mac (`ChartSpec.macDefaultSpecs()`, gieo một lần, cờ `stats.mac.didSeedCharts`; thẻ đã xoá
    không mọc lại): hàng số 5 ô (Total Photos & Videos · Slow Shutter · Median ISO *This Year* · Average Equivalent
    Focal Length · Median Aperture) rồi Top Camera · Top Lens · Photos per Month (*Last 12 Months*, 3 máy, legend) ·
    ISO (*This Year*) · Body + Lens · Equivalent Focal Length · Aperture · Shutter Speed · Photos by Weekday (*This
    Year*) · Time of Day · Photos per Year. iPhone giữ sáu thẻ của FS-07.01 §3. Khoảng mới **Last 12 Months** (tháng
    này và 11 tháng trước) có ở mọi thiết bị.
  - Thẻ xếp vào cột thấp nhất theo thứ tự; 4 cột khi vùng nội dung ≥ 1120pt, ít hơn khi hẹp. Thẻ top-N: tên · số ·
    % (trên số ảnh trong khoảng của thẻ) · thanh, hàng đầu amber đậm; dòng cuối "N photos from other values or without
    this info." Thẻ cột: amber nhạt, cột cao nhất amber đậm kèm số; rê chuột hiện "ISO 401–1600 · 86 photos / Click to
    show 86 photos". Cột 0 ảnh, giờ, thứ và đường không nhấp được (Library chưa có bộ lọc giờ/thứ — AC-57).
  - **⋯** mỗi thẻ (cả ô số), hiện khi rê chuột, luôn có cho bàn phím/VoiceOver: Duplicate (bản sao ngay sau, tên
    "… Copy") · Move Earlier · Move Later (trong hàng của nó: ô số với ô số, thẻ với thẻ) · Delete Chart… (hỏi lại).
  - **+**: New Chart… (row 30) rồi danh sách thẻ để thêm — các thẻ mặc định đang thiếu, rồi một biểu đồ cột cho mỗi trục chưa có.
  - Popup **Source**: All Sources + các nguồn của sidebar; đổi là tính lại mọi thẻ và Insights (lượt cũ đến sau bị
    bỏ). Tên nguồn trên thẻ có điều kiện Source riêng: chưa vẽ (cần sheet sửa, row 30).
  - Nhấp hàng/cột/insight: All Photos với đúng bộ lọc đó (bỏ Advanced Filter đang có).
  - Settings › General › **Show Insights in Statistics** chạy thật (ẩn/hiện thẻ Insights).
  - Mọi truy vấn và mọi lần ghi `stat_charts` chạy ngoài main thread.
- **Sheet sửa biểu đồ (row 30, 2026-11-15)** — board `MAC_ChartEditor`, `MacChartEditorSheet.swift`; kiểu màu **C** đã
  chốt (board `MAC_ChartStyle`, MacTheme `chart*`):
  - Mở: **+ › New Chart…** (không phím: ⌥⌘N là File › New Smart Album…, row 24i4) và **⋯ › Edit Chart…** trên mọi thẻ và ô số. Sheet 640×560: Name (trống → tên gợi ý
    hiện mờ, lưu bằng tên đó) · **Chart Type** Bars · Columns · Donut · Line · Number (Bars/Columns là `drawsColumns` của
    biểu đồ cột; chưa chọn thì theo trục: tên → hàng, số/giờ → cột; iPhone bỏ qua) · Group By (Number có "Nothing — one
    number") · Measure (Photo Count · Average · Median — chỉ Number · Sum · Minimum · Maximum · Slow Shutter Rate; + "Of"
    khi cần trường) · Show **Top N** (stepper 1–20; Line: "Lines" 1–6, tắt tới khi có Split Series) · Split Series (tắt
    ngoài Line, chú "Line charts only.") · Date Range (All Time · This Year · This Month · Last 12 Months).
  - Number nhóm theo một trục đếm **nhóm lớn nhất** (Measure tắt, chú "Counts photos in the biggest group."); ô số ghi tên
    nhóm đó. Đổi sang Number từ kiểu khác bắt đầu không nhóm.
  - **Preview** sống bên phải: thẻ y như dashboard (cùng Source popup), đọc lại 250 ms sau thay đổi cuối, ngoài main;
    dài quá thì cuộn; lỗi đọc → "Couldn't load this chart."
  - **Conditions**: All/Photo/Video + Match all/any + các dòng điều kiện của smart album (`MacRuleLine`, **không nhóm**
    — + chỉ thêm dòng; không chọn thư mục — điều kiện Source đếm cả nguồn). Dòng dở bị bỏ qua, có chú.
  - Thẻ có điều kiện Source riêng ghi tên nguồn cạnh khoảng ngày (cả ô số); popup Source không đổi nó.
  - Cancel / Esc: bản nháp không đổi → đóng; đã đổi → **Discard Changes?** (Discard · Keep Editing). Save: thẻ mới thêm
    cuối và màn cuộn tới nó; sửa thì giữ chỗ, số cũ đứng tới khi số mới về.
  - Donut: sáu màu chuỗi, phần thứ 7 trở đi gộp **Other** xám (không mở được); legend là hàng bấm được.
  - **Chưa làm** (board có): số đo Keeper Rate · Picks · Average Rating · Edited Photos (model chưa có phép đo theo dấu
    rating/flag/edit); Custom… date range; nhóm điều kiện.
- **Trang một máy (row 29, 2026-11-14)** — board `MAC_StatisticsCamera`, `MacStatisticsCameraPage.swift`:
  - **Mở**: bấm một hàng của Top Camera (hàng có chevron ›; các thẻ khác vẫn mở Library). Trang thay dashboard trong
    cùng chỗ; toolbar: **Back** (⌘[, về dashboard) · popup **Source** (chung với dashboard) · **Show in Library** (All
    Photos lọc máy này, cùng nguồn). Back từ Library sau khi nhấp trên trang quay lại **trang**; vào Statistics bằng
    sidebar từ nơi khác thì về dashboard. Chọn lại Statistics trên sidebar khi đang ở trang: không đổi (Back là lối ra).
  - **Mọi số tính trên mọi ngày** — không có popup khoảng ngày (board không vẽ; bỏ ý cũ "giữ popup khoảng ngày riêng").
  - Đầu trang: ô máy ảnh 56pt · tên · `Canon · Full Frame sensor (1.0× crop) · first photo … · latest …` (phần nào
    không biết thì bỏ) · nút **Camera Database…** mở Settings › Cameras (cả khi Settings chưa mở).
  - Sáu ô: Photos (`38% of library`, hay `of this source` khi popup có nguồn) · Lenses Used · Busiest Month (+ số ảnh) ·
    Median ISO · Slow Shutter · Favorites. Ô hẹp: tháng rút gọn rồi bỏ số phụ, không cắt chữ.
  - **Frames in Library**: cột ảnh mỗi tháng (amber nhạt, tháng nhiều nhất amber đậm kèm số) + đường cộng dồn (màu
    chuỗi 2) có trục riêng bên phải và số cuối; legend; câu "Counts photos in your library, not the camera's shutter
    count. Busiest month: …". Ít tháng: cột 14pt.
  - **Lenses on This Body**: 5 ống kính nhiều nhất (bấm = Library lọc máy + ống kính); dòng cuối "N more lenses · M
    photos ›" (hoặc "M photos without lens info") mở mọi ảnh của máy.
  - **Focal Length** (tương đương), **Aperture**, **ISO**: cột như dashboard (nhãn trục là cận dưới của nhóm; tooltip ghi
    cả khoảng; bấm = Library lọc máy + nhóm đó).
  - **Top Rated**: ảnh 5 sao của máy (cùng nguồn), tối đa 8, badge định dạng + ★★★★★, dải tối ở chân sau dòng phơi
    sáng; **Sort By** Newest · Oldest · Highest ISO · Longest Lens (board cũ ghi "Rating" — mọi ảnh ở đây đều 5 sao, đã
    sửa board); **Show All** và bấm một ô = Library lọc máy + 5 sao. Lỗi đọc: "Couldn't load…" + Try Again.
  - Trạng thái: đang đọc (mờ khi đổi nguồn), lỗi (Try Again), máy không có ảnh trong nguồn đang chọn ("No Photos from X
    Here" + Show All Sources).
  - Một lượt đọc ngoài main thread (`StatisticsQueries.cameraProfile` + các truy vấn biểu đồ có bộ lọc máy); lượt cũ bị huỷ.

## 3. Cửa sổ Settings (⌘,)

Cập nhật 2026-11-04 ([intent](../../_intents/2026-11-04-mac-settings-panes.md)): sáu pane theo board, có pane AI; bỏ
Group Photos By và Open Photos (nhóm ảnh và cách mở ảnh chỉnh ở menu View, không ở Settings).

- Một cửa sổ rộng cố định **720**, cao ≤ **640** (thân cuộn); toolbar 6 pane **General · AI · Sources · Editing ·
  Servers · Cameras**; tiêu đề cửa sổ theo pane; nút thu nhỏ/phóng to tắt. **Không có nút Save** — đổi là áp ngay.
- **Hàng chưa có tính năng phía sau** (Mac chưa có viewer, Export, AI Search…) vẫn hiện đúng chỗ trên board nhưng
  **mờ và không bấm được**, kèm chữ phụ "Available in a later version". Board vẽ các hàng đó mờ. Khi tính năng tới Mac,
  hàng sáng lên — không thêm, không dời hàng.
  Chốt 2026-11-04: mờ ở mọi bản; tới lúc nộp App Store mới quyết có ẩn không (App Review 2.1/2.3).

| Pane | Board | Hàng chạy thật | Hàng mờ (chưa có tính năng) | Từ mục iOS |
|---|---|---|---|---|
| General | `MAC_SettingsGeneral` | câu Thumbnail size (chỉ chữ) · File Type Badge · Info on Thumbnails (File Name, Capture Time, ISO, Aperture, Shutter Speed, Focal Length, Megapixels, File Size) · Focal Length (Actual · Full-Frame Equivalent) · **Indexing** (đã có) · **Background** (đã có, [FS-22.06](../FS-22-backup/06-mac.md) §5.4) | View Full HDR · Autoplay Videos · On This Day Reminder (Show Insights in Statistics chạy thật từ row 28) | Display, Playback, Notifications |
| AI | `MAC_SettingsAI`, `MAC_SettingsAIProvider` | cả pane — §3d: Use For › AI Search, On This Mac, bảng Providers (+, −, Test, Edit…) và sheet sửa provider | — | AI ([FS-08.07](../FS-08-settings/07-ai-providers.md)) |
| Sources | `MAC_SettingsSources`, `MAC_SettingsSourcesCache` | bảng Photo Sources (Manage Access…, Re-index, Remove…, Grant Access…, Add Folder…, Connect to Server…, thả folder vào bảng) · When a Drive Is Disconnected · Pause Indexing on Battery Power · Prevent Sleep While Indexing · Look Up Place Names · Scan for People and Pets (công tắc, mặc định tắt; kèm "N of M photos scanned" + thanh khi đang chạy; bật = quét phần còn lại, lại lúc mở app sau 60 s nếu không giữ pin, và khi hàng hiện; tắt = dừng, giữ kết quả; ảnh folder/ổ đọc từ file, ảnh server không quét — "· K can’t be opened here") · Preview Cache (dung lượng, Clear Cache, Cache Size Limit 2/5/10/25/50 GB) · **Index** (đếm, dung lượng, tiến độ, Re-index Library) · Camera Database (số máy chưa rõ, Review Unknown Cameras) · Clear Local Metadata Index | Index New and Changed Files · Preview Cache › Change Location… · Keep Full-Size Previews · Keep Previews of Disconnected Drives | Sources (FS-21), People and Pets, Library Size, Privacy |
| Editing | `MAC_SettingsEditing` | RAW + JPEG Pairs · Export Defaults (Size, Format and Quality, File Names, If a File Exists, Metadata When Sharing) · bảng Presets (+, −, Edit…) — §3c | Watermark When Sharing (Share trên Mac gửi file nguyên trạng, chưa đóng dấu) | Export, Sharing |
| Servers | `MAC_SettingsServers` | bảng Connections (Name · Host · Protocol · Folder · Status; Add Connection…, Edit, Test, Delete) · Local Network Access + Open Privacy Settings… · Server Thumbnails (phần của server trong Preview Cache, Clear Cache — không có limit riêng) | — | File Servers ([FS-15.01](../FS-15-server-upload/01-servers-and-settings.md)) |
| Cameras | `MAC_CameraDatabase` | bảng máy (tìm, Sensor Format sửa tại chỗ, Crop Factor, lọc Unknown); "Review Unknown Cameras" ở Sources nhảy tới đây | — | Camera Database (FS-08.03 §7) |

- **Sources › Index** là chỗ xem index tới đâu: đang chạy thì "Indexing 12,400 of 55,231" + thanh tiến độ, xong thì
  "up to date · indexed 2 min ago". Chân sidebar (board `MAC_SourceIndexing`) cũng ghi số và thanh, và **không bị khung
  Common Photos che**: có cả hai thì xếp chồng, index ở trên.
- **Chân sidebar xếp chồng mọi việc đang chạy** (user 2026-11-22, AC-71; `SidebarFootStack`): mỗi việc một khung gọn
  44pt (bo 10, nền fill, chữ 11pt trái + trạng thái phải, thanh 4pt), cách nhau 8pt, cách đáy 8pt. Thứ tự **trên → dưới**:
  Index ("Indexing 12,400 of 55,231" / "Preparing to index…") · đọc nguồn (folder/ổ/server) · On Server check ·
  Upload · nhập thẻ nhớ · Common Photos — việc tự chạy ở trên, việc người dùng bấm (và có thể phải trả lời: câu hỏi
  của upload, Resume của lượt dừng dở) ở dưới cùng, sát mép, không bao giờ xê dịch. **Tối đa 3 khung**; nhiều hơn thì
  giữ 3 khung dưới cùng và gộp phần trên vào một dòng "+N more" (11pt, phụ) mở Activity. Index nghỉ và không có gì bị
  gộp: dòng "Up to date · indexed 2 min ago" (28pt) nằm trên các khung. Mỗi khung giữ cú bấm của nó: Index → Settings ›
  Sources; đọc nguồn → hiện lại banner; On Server, Upload, nhập thẻ → Activity; Common Photos → cửa sổ lượt chạy, kèm
  Resume (hoặc Finish) và ✕ Stop khi lượt dừng. Lượt dừng ghi trạng thái ngắn màu cam bên phải ("Paused" / "Interrupted"
  / "Failed" khi có lỗi) trước Resume; tên rút thành "Common" ("Undo" với lượt hoàn tác) cho vừa 228pt, tên đầy đủ và
  lý do dài ở tooltip và VoiceOver; Resume không bao giờ bị cắt.
  On Server đang chờ (Wi-Fi, nguồn điện, server) ghi "Waiting" thay cho phần trăm. Khung chỉ một dòng chữ: dòng dài
  của On Server ("Checking · 1,240 of 23,904 · 38 GB to download") nằm ở tooltip và VoiceOver. VoiceOver đọc khung
  Common Photos: tên, "120 of 280", rồi phần trăm hoặc lý do dừng. Sau lưng chồng khung là vật liệu sidebar, để hàng
  cuộn xuống dưới không lộ qua khe.
- **Chiều cao chân**: tối đa 192pt ("+N more" 20 + 3 khung 44 + khe 8 + lề 8). Sidebar phải còn ≥ 5 hàng (28pt) trên chân:
  sidebar thấp hơn 332pt thì chỉ 3 → **2 khung**. Ở chiều cao cửa sổ tối thiểu (700, sidebar ~648) còn ~15 hàng, nên
  luật này chỉ là chốt an toàn (`SidebarFootStack.maximumFrames(sidebarHeight:)`).
- **Một cache, một limit** (chốt 2026-11-04, theo FS-19 01b §3): thumbnail server nằm trong Preview Cache; limit chỉ ở
  Sources. **Không có hàng `.xmp` sidecar** trên Mac: cull đã bỏ, Mac không ghi `.xmp` (chốt 2026-11-04). Board bỏ theo.
- Remove nguồn và Delete kết nối hỏi lại trước (hộp xác nhận nói rõ ảnh/file trên ổ và server **không** bị xoá). Clear
  Local Metadata Index hỏi lại và giữ bảng dữ liệu người dùng ([BD-02](../../01-basic-design/)).
- Prevent Sleep While Indexing tách khỏi Keep Mac Awake While Copying (Background): một cái cho index, một cái cho chép.
  Pause Indexing on Battery Power dừng index khi Mac chạy pin (máy không có pin: hàng mờ, chữ phụ "This Mac has no
  battery"); Low Power Mode luôn dừng như hôm nay.
  Index New and Changed Files: hàng mờ, luôn bật — index luôn đọc file mới/đổi (chốt 2026-11-04).
- Không có hàng Accent Color (D11). Support mở từ menu Help, không từ Settings.
- **Không có Widgets** (Mac bản đầu không có widget), **không có pane Privacy** — các dòng Privacy nằm trong Sources —
  và **không có ô tìm**: 6 pane đủ ngắn để nhìn hết ([FS-08.01](../FS-08-settings/01-layout-and-search.md) là của iOS).

### 3c. Editing (row 41, 2026-11-17, board `MAC_SettingsEditing`)

- Bỏ dòng "Editing and Export come to the Mac in a later version." — editor (row 31–40) và Save and Export (row 39) đã
  có. Board sửa theo.
- **RAW + JPEG Pairs** — Edit the RAW (mặc định) · Edit the JPEG: file editor mở cho ảnh **chưa sửa** có cặp
  (`photo_copies.pairedPath` khi file chính là RAW và bạn đi kèm không phải phim — Live Photo không bao giờ mở .MOV;
  trạng thái iCloud của file đi kèm đọc từ chính file đó). Ảnh đã sửa giữ file nó được sửa trên: sửa trên JPEG thì được
  ghi lại (`mac.editing.editedOnJPEG`) và lần sau vẫn mở JPEG, kể cả khi đổi lại Edit the RAW; Revert về gốc thì bỏ
  ghi. Ảnh Photos: lần sửa đầu mở bản không-RAW của phiên. Chỉ editor đổi; viewer, Quick Look, Share vẫn dùng RAW.
- **Export Defaults** — là thứ sheet Save and Export mở ra (`mac.export.defaults`); sheet rồi nhớ lựa chọn của chính
  nó (FS-03.07b §3) — **cho tới khi người dùng đổi một mục ở đây**: đổi là xoá trí nhớ của sheet, lần mở sau theo
  Settings. Mở sheet mà không đổi gì không tính là nhớ. Chọn preset tự tạo ở Size lấy luôn định dạng và chất lượng của
  nó; ô File Names ghi khi Return hay rời ô, ô trống là tên gốc (`{original}`). Size (preset Resize, kể cả preset tự tạo), Format and Quality (một popup:
  Same as Original / JPEG / HEIC và 60–100%), File Names (mẫu token, dòng "Example: 2026-09-28_DSC04218.jpg" từ ảnh mẫu),
  If a File Exists (Keep Both · Replace · Skip), **Metadata When Sharing** (`share.metadataLevel`, ba mức của FS-08.06 —
  sheet Export luôn bắt đầu từ mức này). **Watermark When Sharing** mờ: Share trên Mac chưa đóng dấu.
- **Presets** — bảng Name · Type · Details, dòng 28pt xen màu; preset dựng sẵn có ổ khoá, không xoá không sửa. **+** mở
  sheet "New Resize Preset" (Name, Size Long Edge / Exact Size / Original Pixels, cạnh dài hay Rộng × Cao + Fit Inside / Crop to Fill,
  Format, Quality; Save mờ kèm lý do khi tên rỗng, trùng tên preset khác, hay cỡ ngoài 64–20 000 px). **Edit…** (hay bấm đúp) mở cùng sheet cho
  preset tự tạo; preset watermark sửa Name và chữ. **−** hỏi "Delete “Client 2400”?" (nói rõ: lựa chọn export đang dùng nó về Original; watermark thì rời danh sách
  Text của sheet) rồi xoá. − mờ cho preset dựng sẵn và cho watermark có ảnh (ảnh đó các ảnh đã đóng dấu trong editor
  còn dùng — xoá ở Markup). Settings và sheet Export đọc lại preset mỗi khi bên kia ghi. Đếm "7 resize · 3 watermark"
  cạnh tiêu đề. Preset watermark được tạo trong editor (Markup, Edit… của sheet Export).
- Preset bị xoá mà Export Defaults hay sheet Export đang trỏ tới thì sheet về Original (FS-03.07b §3a).

### 3d. AI (rows 54–55, 2026-11-17, boards `MAC_SettingsAI`, `MAC_SettingsAIProvider`)

Hành vi theo [FS-08.07](../FS-08-settings/07-ai-providers.md); Mac dùng chung bảng `ai_providers`, `AIProviderStore`,
`AIProviderClient`, `AIChoice` và `SearchService`. Bỏ dòng "AI Search comes to the Mac in a later version." — board sửa theo.

- **Use For › AI Search** — popup Apple Intelligence (nếu Mac có và đang bật) · các máy chủ trong nhà · Off; đổi là áp
  ngay (`ai.search`). Không bao giờ có dịch vụ cloud (FS-08.07 §5).
- **AI Search chạy thật trên Mac**: gõ một câu vào ô tìm rồi Return — bộ phân tích đọc trước; còn chữ thừa thì hỏi
  model hàng AI Search (2 s trên máy, 8 s máy chủ trong nhà), quá hạn hay lỗi thì dùng kết quả bộ phân tích, không hộp
  lỗi. Gõ từng phím chỉ chạy bộ phân tích (không model).
- **"Read by …"** (FS-01.03c §4, row 56, board `MAC_Search`): model trả lời thì thanh scope dưới toolbar thêm
  `✦ Read by Mac Studio` (tên hàng AI Search; chữ phụ 12pt, tooltip "AI Search turned your words into the conditions
  below. Change them in the filter bar."), sau số ảnh. Chỉ hiện khi điều kiện của lưới vẫn là đúng cái model trả —
  gõ tiếp, sửa viên trong thanh lọc, xoá ô tìm thì mất. Bộ phân tích tự hiểu (`ISO 3200`) thì không có dòng.
- **On This Mac** — Apple Intelligence + chấm trạng thái: Ready (xanh) · Turn on Apple Intelligence in System Settings ·
  Downloading (cam); Mac không chạy được thì không có nhóm.
- **Providers** — bảng Name · Model · Address or Key (dòng cloud cũ: "Key ends in 7Qx2"), chú "Ollama · LM Studio" bên
  phải tiêu đề; trống thì "No Providers. Click + to add Ollama or LM Studio.". **+** mở sheet Add Provider; thêm máy chủ
  khi AI Search đang Off thì AI Search chọn luôn máy đó. **−** (hay ⌫, menu chuột phải Delete…) hỏi "Delete Mac
  Studio?" · "Its API key is removed from this Mac too." (+ "AI Search will go back to Apple Intelligence." / "AI
  Search will turn off." khi AI Search đang dùng nó); **Test** gửi một dòng tới provider đang chọn, kết
  quả cạnh nút ("✓ Working · 0.8 s" hay câu lỗi của máy chủ); **Edit…** (hay bấm đúp) mở sheet. Không chọn dòng: −, Test,
  Edit… mờ. Xoá provider đang được AI Search dùng thì hàng về mặc định.
- **Sheet** (520 × 456 cố định — sheet đổi cỡ khi danh sách model về thì AppKit dựng lại cửa sổ): ô vuông xanh server + tên + "Home server" (thêm "· used for AI Search" khi hàng AI Search chọn
  nó); Name, Address (gợi ý `http://192.168.1.10:11434`), API Key (ô bí mật, "Optional"; đã lưu thì chỉ hiện •••• + 4 ký
  tự cuối, chỉ với key ≥ 8 ký tự), dòng giúp cổng 11434 / 1234, Model — popup từ danh sách máy chủ trả về (hỏi khi
  địa chỉ đã ra một host, không gửi key đang gõ dở; không chọn sẵn model embedding; model đã lưu mà máy chủ không còn
  thì vẫn giữ, ghi "(not on the server)"); máy chủ không trả lời thì "Couldn't load the models from Mac Studio. Type the
  model name." và ô gõ tay;
  Test (⌘T) + kết quả + "Test sends one short line to Mac Studio."; Delete Provider… (đỏ, trái, chỉ khi sửa, ⌘⌫) · Cancel (Esc) ·
  Save (Return, nhấn accent; mờ khi thiếu tên, địa chỉ hay model, lý do ghi cạnh nút: "Add a name." …; mờ cả khi
  Test đang chạy). Test lỗi thì Save hỏi "The test didn't work. Save anyway?"; sửa một ô thì kết quả Test cũ bỏ đi
  (Test đang chạy bị huỷ). Không tới được máy chủ: "ShotDex couldn't reach Mac Studio. Check the address, and that the
  server is on and accepts connections from this network." Địa chỉ dán vào có user/key/query thì bỏ phần đó trước khi
  gửi và ghi log. Lưu, xoá, đọc key và danh sách đều chạy ngoài main actor.
- Key ở Keychain của Mac (`com.hoangtuan.shotdex.ai-provider`), không vào database, log, thông báo. Bản demo
  (`-ShotDexDemoLibrary`) giữ key trong bộ nhớ và lựa chọn ở defaults riêng; `-ShotDexSection aiSettings` thêm "Mac Studio"
  ở `127.0.0.1:11434` (loopback, Test không chạm máy thật nào).

## 4. Collage, Resize, Combine Photos (tầng D, D10)

- Mở **trong cửa sổ chính** như Editor: panel trái thế chỗ sidebar, ◀ hoặc Cancel về nơi đã mở; không có cửa sổ riêng
  (⌥⌘O đã bỏ, [01](01-window-and-navigation.md) §5). File sinh ra: [03](03-editor-and-export.md) §5.
- Luôn tối kể cả chrome; long-running chạy không modal, tiến độ trong màn và Activity.
- **Collage** ([FS-11](../FS-11-collage.md)): panel trái (Photos có stepper, Presets, Layouts for N Photos, khay Set Aside),
  canvas giữa, inspector 300 (Aspect Ratio, Size W×H, Border, Spacing, Corners, Background Fill + ô màu, Blur, Dim,
  Polaroid, Text, Export Size). Toolbar: "Collage" + "4 of 4 photos · 1:1 · Not saved yet" · Undo · Redo ·
  Show Original · inspector · **Export…**.
- **Resize** ([FS-03.07](../FS-03-photo-editor/07-resize-and-compression.md)): toolbar inspector · Cancel ·
  **Resize 8 Photos**; giữa là trước/sau 100% có vạch chia và bảng từng file (Source · Dimensions · Original ·
  Estimated · %); inspector: Size, Quality and Format, Metadata, Save To (mặc định Pictures › ShotDex Resized),
  Delete Originals (đích từng phần theo FS-19).
- **Combine Photos** ([FS-01.09](../FS-01-library/09-photo-stacking.md), [FS-14](../FS-14-panorama/README.md)): tiêu đề
  là tên chế độ ("Panorama"), dòng phụ "8 photos · Sony A7 IV · FE 24-70mm F2.8 GM II"; toolbar Cancel · **Save**;
  dải khung, preview đang căn "Aligning frames, 6 of 8" + Stop; inspector Projection, Edges, Output, Save To.

### 4a. Resize — đã dựng (row 42, 2026-11-17, board `MAC_Compress`)

- **Lối vào:** Image › **Resize…** (không phím: ⌥⌘R là Rotate Clockwise, board `MAC_MenuBar`, 2026-11-23) — ảnh đang chọn (chỉ ảnh, video bỏ qua), hay ảnh đang mở trong viewer. Trang thế
  chỗ khu chi tiết của cửa sổ như Editor; ◀ / Cancel / Esc về chỗ cũ — cả khi đang chạy: lượt vẫn chạy, chỉ **Stop**
  dừng nó. Đổi chỗ ở sidebar cũng vậy. Một lượt một lúc: Resize… khi một lượt còn chạy hỏi "A resize is still running".
- **Toolbar:** ◀ · tiêu đề "Resize" + "8 photos · 194.3 MB from 4 sources" · Inspector (⌥⌘I) · Cancel · **Resize 8 Photos**
  (viên accent chữ đen, ⌘↩). Bật Remove originals thì nút ghi "Resize 8 Photos and Remove Originals" (FS-03.07 §4, D4).
- **Preview** trước/sau cao 372: trái bản gốc, phải **chính file sẽ ghi** (render, thu nhỏ theo preset, nén theo Quality
  rồi đọc lại) — 100% là giữa ảnh ở pixel thật, bên phải là cùng vùng đó của file nhỏ phóng lên cho bằng; Fit là cả ảnh.
  Vạch chia kéo được (VoiceOver: điều chỉnh ±5%). Nhãn: "Original · 7728×5152 · 44.1 MB", "Resized · 2048×1365 · JPEG 80% ·
  ~1.3 MB" (tên preset), nút 100% / Whole Photo, "DSCF4127.RAF · 1 of 8". Làm ngoài main actor, thay đổi cuối thắng;
  đổi ảnh thì xoá ngay hình cũ (vòng quay) chứ không để ảnh cũ dưới tên mới. Không preview trong lúc chạy.
- **Bảng:** Name (ảnh nhỏ) · Source (biểu tượng theo loại) · Dimensions "7728×5152 → 2048×1365" · Original · Estimated ·
  Saved (xanh, "−97%"); hàng tổng "8 photos from 4 sources | 194.3 MB | ~9.4 MB | −95%"; bấm hàng = preview ảnh đó. Ảnh
  chỉ có trên server ghi "Not on this Mac" và bị bỏ qua: hàng tổng thành "7 of 8 photos", dưới bảng một câu "1 photo only
  on NAS Home won’t be resized — its original isn’t on this Mac.", preview nói lý do, không có nhãn "Resized".
- **Ước lượng:** số byte trên mỗi pixel đo bằng cách nén thật ảnh đang preview ở cỡ đích, nhân với số pixel đích của từng
  ảnh — nhanh, "A fast estimate — the final size may differ slightly."
- **Inspector 300:** Size (preset Resize, kể cả tự tạo — lấy luôn định dạng và chất lượng của nó; dòng "Long edge 2048 ·
  Fit"), Quality and Format (Quality 10–100%, Format Same as Original / JPEG / HEIC, Metadata All / All Except Location /
  None), Save To (popup: ShotDex Resized · Choose Folder…; câu "Library photos go back to Photos. Folder and NAS photos go
  to Pictures › ShotDex Resized, never into the folder they came from."), **Remove originals after resizing** (mặc định
  tắt; câu kể theo nguồn: Recently Deleted / Trash / bị ẩn trên NAS), thẻ "194.3 MB → ~9.4 MB" có thanh.
- **Chạy:** từng ảnh một ngoài main actor (bộ nhớ một ảnh): hình đang thấy → preset → định dạng
  (RAW và PNG/TIFF ra JPEG, HEIC giữ HEIC ở Same as Original) → ghi. Ảnh Photos thành ảnh mới trong Photos; ảnh thư mục,
  ổ, NAS vào Pictures › ShotDex Resized (entitlement `assets.pictures.read-write`) hoặc folder đã chọn (bookmark), tên
  gốc + đuôi mới, trùng thì " (2)". Không bao giờ ghi vào thư mục nguồn (folder đã chọn trùng thư mục ảnh thì ảnh đó báo
  lỗi), không đụng bản gốc. Toolbar: "Resizing 3 of 8" + Stop (Stop tới được cả lúc đang render); Activity › Background có
  dòng. Một ảnh lỗi thì sang ảnh sau và được kể tên kèm lý do.
- **Hình đang thấy** (2026-12-26, vì Remove originals có thể để lại mỗi bản nhỏ): file thư mục hay ổ + cả bản sửa ShotDex, trường
  chữ (`{camera}`) đã điền. Ảnh Photos: hình Photos dựng cho bản sửa, không chồng thêm recipe còn sót của một bản thư mục đã mất.
  Ảnh ở cả hai nơi mà Photos giữ bản sửa: hình của Photos + chiều quay của ShotDex, vẫn ghi vào Save To. Bảng ghi rộng × cao đã quay.
  Bản sửa không đọc được, hoặc Photos không đưa được hình đã sửa: ảnh đó không resize, kể tên kèm lý do ("it has an edit ShotDex
  can’t read. Revert to Original first."), bản gốc **không bị xoá**.
- **Remove originals** chỉ xoá **bản đã dùng để resize** của ảnh đã ghi được, qua đường Move to Trash (bản Photos: Photos
  hỏi rồi vào Recently Deleted; file: vào Trash); các bản sao khác của ảnh giữ nguyên (FS-19.04 §1). Ổ không có Trash:
  giữ bản gốc, không bao giờ xoá hẳn từ đây. Dừng giữa chừng: không xoá gì ("Originals kept because the run was
  stopped."). Toolbar "Removing originals…" (không Stop). Bấm Don't Allow ở hộp của Photos: "You kept the originals in
  Photos." (không phải lỗi).
- **Xong:** inspector (tự hiện) có thẻ "8 saved · 185 MB smaller" thế chỗ thẻ ước lượng (+ "went back to Photos",
  "originals removed", tên tối đa 3 ảnh lỗi với lý do, bỏ qua); toolbar **Show in Finder** (mở folder đích) + **Done**.
  Màn ở lại tới khi Done. Activity › Background giữ dòng kết thúc ("Resized 8 photos · 185 MB smaller", hay "Resize
  finished with problems") tới lượt sau — người đã rời trang vẫn biết.
- **Demo:** `-ShotDexSection resize` mở 8 ảnh mới nhất từ bốn nguồn (thư mục, Photos, ổ, NAS);
  `-ShotDexResizeTest` ghi vào thư mục tạm; ảnh "Photos" của demo không vào Photos, Remove originals của demo không
  xoá gì thật (đường xoá của demo chỉ ghi dòng).
- **Chưa dựng:** Fill kéo neo crop cho một ảnh, watermark, Share N Photos, Cancel gỡ bản đã ghi (Stop giữ những gì đã
  ghi), tải ảnh chỉ có trên server về để resize.

### 4b. Combine Photos › Panorama — đã dựng (row 43, 2026-11-17, board `MAC_Merge`)

- **Lối vào:** Image › Combine Photos › **Panorama…** với ≥ 2 ảnh đang chọn. Khung là ảnh tĩnh có bản gốc ở đây
  (file trên máy, hay ảnh Photos); video, file còn trên cloud, ảnh chỉ có trên server bị bỏ và đếm ("1 item in the
  selection left out — …"). Tối đa 30 khung (Save giữ mọi khung cỡ thật cùng lúc); thừa thì panel nói "Only the first 30
  photos are used; N more left out.". Chọn 1 ảnh: hỏi "Select two or more photos". Chọn nhiều mà ít hơn 2 khung dùng được:
  hỏi "Choose at least two photos to join" kèm lý do. Đổi nơi trong sidebar lúc đang đọc thì trang không mở.
  Trang thế chỗ cửa sổ như Resize (sidebar ẩn, đổi nơi trong sidebar là đóng).
- **Toolbar:** ◀ (⌘[, Esc) · tiêu đề "Panorama" + "8 photos · Sony A7 IV · FE 24-70mm F2.8 GM II" · Inspector (⌥⌘I) ·
  Cancel · **Save** (viên accent, ⌘S; mờ tới khi có ảnh ghép). Đang ghi: thanh tiến độ "Saving…" + **Stop**. Ghi xong:
  **Show in Finder** (file) + **Done** (⌘↩).
- **Frames (228, trái):** "Frames · 8 photos", từng khung (thumbnail, tên file, "1/250 s · f/8", trạng thái: ✓ đã ghép,
  vòng quay khung đang đọc, đồng hồ khung chờ, ⚠ chưa ghép). Nhóm **Not Placed (N)** cho khung stitch không nối được.
  Chuột phải khung đã ghép: **Remove from Panorama**.
- **Sân khấu:** ảnh ghép xem trước (bản nháp rồi bản nét, "Sharpening the preview…"), nhãn "Auto Crop" khi bật; chú thích
  "Spherical · 16,384 × 3,904 px"; hàng trạng thái "Loading frames — 6 of 8" + thanh + %, rồi chữ của stitch
  ("Finding overlaps…", "Blending…"), luôn kèm **Stop** — Stop dừng hẳn (lần chạy cũ không ghi gì nữa), sân khấu "Stopped.
  Nothing was saved." + **Try Again**. Không chồng đủ: câu "Those photos don’t overlap enough to join…". Không đọc được khung: "N photos
  couldn’t be read." + **Try Again**. Stitch dài: câu hỏi + **Continue** (FS-14.01).
- **Inspector 300:** Projection (Spherical / Cylindrical / Perspective, câu giải thích; phép chiếu không dùng được cho
  sweep này thì mờ và nêu số độ), Edges (Boundary Warp 0–100, Auto Crop), Output (Size 25–100%, "16,384 × 3,904 px ·
  64 MP · About 31 MB"), Save To (Same Folder as Frames — "Photos Library" khi khung từ Photos · Choose Folder…; câu nói chỗ ghi), Arrange (**Arrange Frames…**
  ↔ **Done Arranging**; trong Arrange sân khấu có viền nét đứt và khung viền từng ảnh, kéo một khung Not Placed từ danh
  sách thả lên chỗ nó chồng để ghép lại, nút − bỏ khung). Chân: "A new photo is saved. The originals are never changed."
- **Ghi:** stitch ghi JPEG vào thư mục tạm, rồi chuyển sang **cạnh khung đầu** với tên "‹tên khung đầu› (Panorama).jpg"
  (trùng thì " (2)", FS-18.03 §5) hay vào folder đã chọn (bookmark). Khung đầu là ảnh Photos thì ảnh ghép vào Photos.
  Bản gốc không bao giờ đổi. ◀/Cancel/Esc lúc đang ghi dừng ghi, không để lại file. Esc trong Arrange chỉ kết thúc
  Arrange. Chuyển file hỏng: câu đỏ + **Try Again** chuyển lại file đã ghép (không ghép lại từ đầu). Ghi vào Photos:
  "Saved ‹tên› to Photos".
- **Sửa ở kit (cả iOS):** Boundary Warp > 0 lật ngược ảnh ghép — map của lưới bị đảo hàng hai lần
  (`PanoramaBoundaryWarp.map`); test `PanoramaBoundaryWarpTests.warpKeepsTheSkyOnTop`.
- **Hiệu năng:** đọc khung, ngày chụp, căn, cân sáng, Remove/đặt khung, render và đo dung lượng JPEG đều ngoài main
  actor; UI không chờ (AC-208). Bản Debug căn chậm hơn Release nhiều lần (vòng pixel không tối ưu) — demo dùng lát nhỏ.
- **Demo:** `-ShotDexSection panorama` mở 8 lát chồng nhau của ảnh demo (DSC09412…DSC09419.JPG, lát của ảnh nền Sonoma Horizon, trong thư mục tạm `ShotDexDemoSweep2`) — ghi
  cạnh khung là ghi vào thư mục tạm đó, không đụng thư viện thật.
- **Save và Arrange:** Save ghép lại ở cỡ thật từ các khung đang được đặt — khung đã bỏ không vào; khung đặt tay chỉ
  ở lại khi lần ghép cỡ thật cũng tìm được nó (chỗ đặt tay chưa truyền xuống lần ghép đó).
- **Chưa dựng:** Arrange kéo khung đã ghép sang chỗ khác (chỉ ghép lại khung Not Placed và bỏ khung), giữ chỗ đặt tay
  khi Save, số độ sweep trên
  chú thích (model chưa trả), ước lượng thời gian ghi, Stop dừng hẳn việc căn/render đang chạy trong luồng nền và huỷ tải iCloud của khung (giờ chỉ bỏ kết quả), HDR Merge và Focus Stack (Combine Photos chỉ có Panorama).

### 4c. Collage — đã dựng (row 44, 2026-11-17, board `MAC_Collage`)

- **Lối vào:** Image › Create › **Collage…** với ≥ 2 ảnh chọn. Ảnh dùng được như Combine (§4b: ảnh tĩnh có bản gốc ở đây —
  file trên máy hay ảnh Photos); 9 ảnh đầu vào ô, phần còn lại (tới 30) nằm ở Set Aside (FS-11 §3). 1 ảnh: hỏi "Select two
  or more photos"; không đủ 2 ảnh dùng được: "Choose at least two photos for a collage" kèm lý do. Phần bị bỏ (video, ảnh còn trên cloud,
  quá 30) được nói một dòng dưới Set Aside, không bỏ lặng lẽ. Trang thế chỗ cửa sổ như Resize; đổi nơi trong sidebar là đóng.
- **Toolbar:** ◀ (⌘[, Esc) · "Collage" + "4 of 4 photos · 1:1 · Not saved yet" (sau Export: "Saved ‹tên›" / "Saved ‹tên› to
  Photos"; sửa tiếp thì về "Not saved yet") · Undo ⌘Z · Redo ⇧⌘Z · **Show Original** (bật: ảnh không viền, khoảng cách, bo
  góc, chữ) · Inspector ⌥⌘I · **Export…** ⇧⌘E (viên accent; mờ khi chưa ô nào có ảnh). Sau Export ra file: **Show in Finder**.
- **Panel trái 228:** **Photos** + stepper (2–9; thêm ô lấy ảnh đầu của Set Aside, không có thì ô trống; bớt ô đưa ảnh
  của ô cuối về Set Aside, không bao giờ bỏ ảnh). **Presets** (popup ★ tên preset khớp hiện tại hay "None"; chọn là áp
  khung + kiểu, layout chỉ khi cùng số ô; "Delete “‹tên›”"; **+** đặt tên rồi lưu — giữ layout, tỉ lệ, kiểu, không giữ
  ảnh hay chữ). **Layouts for N Photos**: ô 60 vẽ chính layout, ô chọn viền accent; "59 layouts for 2–9 photos." (đếm từ catalog; board cũ ghi 33).
  **Set Aside (N)**: ảnh chưa vào layout, kéo lên một ô để đặt vào (ảnh cũ của ô về Set Aside); chuột phải: Put in Empty
  Cell, Replace Selected Photo; thả grip của một ô vào đây là bỏ ảnh ra.
- **Giữa:** ảnh ghép do chính compositor vẽ (đúng như file Export), vẽ lại ngoài main actor ở 2× điểm. Bấm ô: chọn (viền
  accent). Kéo trong ô: dời ảnh trong ô (luôn phủ kín ô). Pinch: phóng 100–400%, nhãn "118%". Ô đang chọn hay đang di chuột có
  **grip** ✥ ở góc: kéo sang ô khác là đổi chỗ, kéo vào Set Aside là bỏ ra. Thả ảnh Set Aside lên ô. Chuột phải ô: Move to Set Aside ·
  Reset Crop · Use as Blurred Background. Đường chia có tay nắm accent: kéo đổi tỉ lệ (bắt nhẹ 1/3, 1/2, 2/3, tối thiểu
  15%), double-click về đều; VoiceOver chỉnh ±5%. Ô trống: "Drag a photo from Set Aside" (Set Aside rỗng: nói rõ không có
  ảnh, giảm Photos hay chọn thêm ảnh trước khi mở). Kéo/slider không đổi gì thì không thành bước Undo, "Saved" giữ nguyên. Bấm nền: bỏ chọn. Esc: bỏ chọn,
  rồi mới rời trang. ◀/Esc khi đã sửa mà chưa Export từ lần sửa cuối: hỏi "Discard this collage?" (Discard / Keep
  Editing) — collage chỉ được giữ khi đã Export; đổi nơi trong sidebar thì bỏ không hỏi.
- **Inspector 300:** Layout (Aspect Ratio popup 11 tỉ lệ; Size W × H gõ được — đổi cạnh dài, và tỉ lệ khi W:H khác);
  Style (Border 0–4%, Spacing 0–6%, Corners 0–8% của cạnh ảnh ghép); Background (Fill Color / Blurred Photo + ô màu; Blur,
  Dim 0–100 chỉ sáng với Blurred Photo; "Blur and Dim apply to Blurred Photo."; Polaroid); Text ("Add a Title" — Return
  đặt tiêu đề, xoá trống là bỏ; Polaroid + một ô chọn: ô Caption cho ảnh đó); Export Size "2048 × 2048 · ~3.3 MB". Mỗi lần
  kéo slider, một lần kéo/pinch trong ô, một lượt chọn màu là một bước Undo; Size cũng undo được. Rời ô chữ (không cần
  Return) là giữ chữ đã gõ; khi đang gõ, ⌘Z thuộc ô chữ.
- **Export… (sheet 440):** Format JPEG/HEIC, Quality 50–100, "Keep the first photo’s camera details", Save To (**Same Folder
  as First Photo** hay **Photos Library** khi ảnh đầu từ Photos · Choose Folder…), câu nói chỗ ghi và tên, "W × H px ·
  ~MB", Cancel / **Export** (↩). Mở sheet là tắt Show Original. Đang ghi: "Reading photos — 3 of 9";
  **Cancel** dừng (không ghi gì). Ghi: từng ô giải mã ở cỡ ô × zoom × 1.5, lần lượt; vẽ và mã hoá ngoài main actor.
  Tên `‹ảnh đầu› (Collage).jpg` (FS-18.03 §5), trùng thì " (2)"; ảnh đầu từ Photos thì vào Photos. Hỏng: câu đỏ trong
  sheet, sheet ở lại. Một ô không đọc được: không ghi gì, câu đỏ nêu tên ảnh (không ra collage có ô trống). Giữ thông
  tin máy ảnh: bỏ hướng xoay và kích thước của ảnh đầu (ảnh ghép đã đứng thẳng).
- **Demo:** `-ShotDexSection collage` mở 6 ảnh cắt từ ảnh nền Sonoma Horizon (DSC07201…07206.JPG, thư mục tạm
  `ShotDexDemoCollage`), 4 trong ô, 2 ở Set Aside; preset demo lưu riêng (suite `ShotDexDemoCollage`).
- **Chưa dựng:** Show in Photos sau khi Export vào Photos (chỉ có dòng "Saved … to Photos"), Undo/Redo trong menu Edit
  (chỉ ⌘Z/⇧⌘Z của toolbar), Create › Collage… mờ khi đang mở một trang (giờ kêu bíp), kéo ảnh từ lưới thư viện hay Finder vào Collage, chữ nhiều lớp (font, màu, kéo đặt chỗ), Custom… tỉ lệ
  bằng popover (Size W × H thay), album "ShotDex Collages" và mục Creations cho bản Export (row 45),
  mở lại một collage đã lưu.

## 5. Video Studio

- Cửa sổ riêng (Window › Video Studio ⌥⌘V), tối thiểu **1180×760** ([01](01-window-and-navigation.md) §4).
- 1440×900: media browser trái (chỗ sidebar, "Hide Sidebar"), viewer, inspector 300, timeline trải hết bề ngang.
  Ở 1180×760 (`MAC_VideoStudioCompact`): media browser và inspector thu thành nút toolbar, timeline giữ nguyên.
- Khi nó là cửa sổ chính: menu Clip thay Image, ⌘E = Export…. Chọn trên timeline dùng #57BFD1.
- Kéo ảnh từ cửa sổ thư viện vào timeline thành clip. Mọi thứ bên trong: [FS-12](../FS-12-video-studio/README.md).

### 5a. Cửa sổ và mở project (MAC_LOOP 49b, 2026-11-20)

- **Một** cửa sổ Video Studio (ít cửa sổ — user 2026-11-07); nó là cửa sổ riêng vì timeline cần cả bề ngang màn hình
  trong khi thư viện vẫn mở để kéo ảnh vào. Mở project khác khi cửa sổ đang mở: project cũ ghi nháp rồi cửa sổ đổi sang
  project mới (không hỏi — nháp tự lưu).
- **Lối vào:** Video Projects — Open in Video Studio, double-click thẻ, Return trên thẻ chọn; **+** và File › **New Video
  Project** làm project mới từ ảnh/video đang chọn trong Library (thứ tự lưới); không chọn gì → alert "Select photos or
  videos in the library first." + OK. Window › **Video Studio ⌥⌘V**: đưa cửa sổ lên nếu đang mở; nếu không, mở nháp sửa
  gần nhất; không có nháp → Library sang Video Projects.
- **Một model cho mọi thiết bị:** cửa sổ dùng `VideoStudioModel` của iOS (FS-12), nguồn clip là ảnh Photos
  (`PHAsset`) hoặc file thư mục (`fileCopy`). **Giới hạn:** video từ thư mục chưa vào được (chỉ video Photos) — mục bị
  bỏ được đếm trong dòng lỗi của model như clip không tải được.
- **Toolbar** (board `MAC_VideoStudio`, y 12–44): tên project (ngày tạo "Oct 3, 2026 at 2:10 PM", 15 semibold) + dòng
  phụ "5 clips · 16:9 · 0:24.0 · Draft saved" (Edited khi đang chờ ghi, "Couldn't save draft" đỏ khi ghi lỗi); Undo
  ⌘Z / Redo ⇧⌘Z (mờ khi không có bước); pill "16:9 · 1080p · 30 fps" (mở Video Settings — row 52); nút Inspector
  (row 49b4); **Export…** amber (row 52). Hai nút chưa dựng thì mờ, help "Comes in a later build" — không bao giờ bấm im.
- **Viewer:** khung theo tỉ lệ project, giữa vùng x 256…1092, y 64…504 (1440×900); nền vùng làm việc #000. Cột meter
  bên phải có thang 0 / −18 / −36 / −54.
- **Hàng dưới viewer (y 516):** trái "Clip 2" + "under playhead"; giữa Go to Start (Home) · Back a Frame (←) ·
  **Play/Pause (Space)** · Forward a Frame (→) · Go to End (End); timecode "0:08.4 / 0:24.0" monospaced; Loop
  Playback (bật/tắt, FS-12.17b §5). Before and After và Viewer Zoom: row sau, mờ.
- **Đóng cửa sổ** (⌘W, nút đỏ): nháp ghi ngay (ghi đồng bộ — không mất bước cuối) **nếu đã sửa**; project mở
  mà chưa sửa không ghi (clip mất ảnh bị bỏ lúc tải chỉ là trong bộ nhớ — ghi lại sẽ làm mất vĩnh viễn). Model đóng,
  player dừng. Quit ⌘Q: như vậy (row 49). Open đọc lại hàng từ DB trước (bản của trang có thể cũ hơn bản studio vừa ghi).
- **Đang tải:** desk mờ 35%, không bấm được, spinner + "Loading project…". **Không mở được** (không clip nào tải
  được): "Couldn't load the selected items." + lý do (ảnh bị xoá / original offline) + Try Again · Show Video Projects.
- **Báo, không im:** clip bỏ lúc tải (FS-12.04 §7) và mục không vào được của New Video Project ("2 items left out —
  videos in folders and items still in the cloud can't go in yet.") là **dải báo** dưới top bar, có ✕. New Video
  Project mà không mục nào dùng được: alert "None of these can go in a video" trên cửa sổ đã hỏi, studio không mở.
- **Xoá nháp đang mở** (Video Projects › Delete Draft): studio đóng **không ghi** (mọi lần ghi đang chờ/đang xếp bị
  huỷ — `VideoDraftAutosave.retire`) và cửa sổ đóng; nháp không quay lại.
- Nút chưa nối (Export…, pill Video Settings, Inspector, Before and After, Viewer Zoom) vẽ theo board nhưng mờ, có help
  "Comes in a later build"; Export… giữ nền amber nhạt, chữ đọc được.
### 5b. Timeline (MAC_LOOP 49b2, 2026-11-21)

- Board `MAC_VideoStudio` y 556…900: **hàng công cụ 44** — Select ▾ · Split at Playhead · Trim Start/End to Playhead ·
  Freeze Frame · Delete (đỏ `#FF6B5E`) · Add Marker · Snapping │ Text · Music… · Sticker… │ Zoom Out · thanh zoom (log) ·
  Zoom In · Fit Timeline. Công cụ sửa và nút thêm là row 49c/50/51: vẽ, mờ, help "Comes in a later build".
- **Thước 28**: nhãn m:ss cách ≥ 80pt (2 s ở zoom của board), marker là ghim trên thước. Bấm/kéo trên thước = playhead
  tới đó (scrub, khung đổi theo).
- **Cột lane 140** (x 8…148): badge `T1`/`V1`/`A1`, tên lane như iOS (`Text`, `Video`, `Music`, `Music 2` — một tên cho
  một thứ trên mọi thiết bị; board ghi "Titles", sửa board theo), **Lock** mọi lane, **Mute** Video và mỗi lane nhạc.
  Lane khoá mờ 50% và bấm vào item không chọn.
- **Lane** (từ x 157): chữ/sticker 28 (`#2A2B30`), video 76 (ảnh của clip lặp ngang, tên "Photo 1"/"Clip 2" góc trên,
  "4.8 s" góc dưới phải; crossfade = badge 20 ở mối nối, mỗi block chạy tới đầu block sau), nhạc 36 (`#1B2026`, sóng
  `t.wave`, đường fade-in). Chọn = viền 2pt `#57BFD1` (+ nền 16% với chữ/nhạc) — màu này chỉ có ở timeline. Bấm nền
  trống của lane = bỏ chọn. Hàng cuối nét đứt "Drop music or a title to add a lane".
- **Playhead** trắng xuyên mọi lane, đầu 9×12 trên thước. **Zoom** mở ra ở Fit (cả project vừa bề ngang); Zoom In/Out
  ×1.25, Fit Timeline; cuộn ngang khi dài hơn.
- **Zoom** cũng bằng ⌘= / ⌘- và pinch trên trackpad; mọi lần zoom giữ playhead ở chỗ cũ trên màn. **Phát** quá mép
  phải: lane cuộn theo để playhead còn thấy (đặt ở 20% bề rộng).
- **Lane khoá**: bấm item hay nền không làm gì, help "This lane is locked. Unlock it in its header…". Lane nhạc rỗng
  ghi mờ "No music yet", Mute của nó tắt (help "No music in this lane yet"). Thước có help "Click or drag to move the
  playhead".
- **Hiệu năng (55k/200 clip):** chỉ dựng block, badge, nhãn thước, cột sóng trong vùng thấy ± một màn; ảnh của clip là
  một Canvas vẽ ô trong vùng thấy, cache 300 ảnh nhỏ; bố cục lane tính một lần mỗi lần project đổi. Nhịp 30 Hz của
  playhead chỉ vẽ lại playhead và timecode.
- Demo project 0 mang thêm 2 chữ, 2 nhạc (tone .caf sinh lúc chạy), 3 crossfade, 2 marker — trạng thái board.

### 5c. Media browser (MAC_LOOP 49b3, 2026-11-21)

- Panel nổi x 8…236 (board), nút **Hide Sidebar** góc trên phải; ẩn thì sân khấu rộng ra và top bar có **Show Sidebar**.
- Tab **Media · Text · Stickers · Music** (segmented tier D, `segOn` xám — không accent hệ thống). Text/Stickers/Music
  là row 50/51: tab ghi "Comes in a later build".
- Media: pop-up nguồn **All Photos · Favorites · Videos** (board vẽ một album "Kyoto Autumn" — album là việc sau, cần
  danh sách album của Mac), kính lúp mở ô **Search** (lọc theo index như Library, chờ 300 ms sau phím cuối), chip
  **All · Picks · 3+ Stars · In Project**. Đọc từ index Mac (`LibraryQueries`, ngoài main actor; đọc mới nhất thắng) —
  ảnh Photos, ảnh thư mục, demo như nhau.
- Lưới 3 cột ô 68 cách 4 (x 17/89/161): video Photos có độ dài "0:06" (độ dài lấy một lần từ PhotoKit; video thư mục
  không có), ảnh/video project đang dùng có ✓, dùng nhiều lần "×2" (`MediaUsage`). Bấm = chọn (viền trắng); **double-click**,
  **E** trên ô đang chọn, chuột phải › **Append to Timeline** = thêm vào **cuối** timeline (một bước undo). Help trên ô:
  "Append to Timeline (E)". Ảnh thư mục thêm vào giữa chừng: model nhận file của nó (`addFileSources`); video thư mục bị
  bỏ và báo ở dải báo.
- **Chọn nhiều** như Finder: bấm = một, ⌘-bấm thêm/bớt, ⇧-bấm cả dải; ← → một ô, ↑ ↓ một hàng; **E** hay **Return**
  thêm các mục đã chọn theo thứ tự lưới (một lần mỗi lần nhấn, không lặp khi giữ phím). Thêm xong: clip mới đầu tiên được
  chọn, playhead tới đầu nó, timeline cuộn tới đó (cả khi không phát). VoiceOver: action "Append to Timeline".
- Ô **Search**: kính lúp mở và focus ô; Esc hay kính lúp đóng, xoá chữ, phím về lưới. Hide/Show Sidebar ⌃⌘S.
- Chân: "226 items" · "5 in project" (số mục của thư viện project đang dùng). Đang đọc lại: lưới cũ mờ 50%. Lỗi đọc
  index: "The library couldn't be read." + Try Again. Trống: câu theo ngữ cảnh ("No Picks here. Flag photos as Pick in
  the library.", "No videos here." …).
- Ảnh: cache riêng 400 ảnh 160px cho lưới (không đẩy ảnh của timeline ra), ô cuộn qua nhanh (< 60 ms) không đọc ảnh;
  lưới là view so sánh theo giá trị — sửa project mà lưới không đổi thì không duyệt lại danh sách.

### 5d. Inspector khi không chọn gì (MAC_LOOP 49b4, 2026-11-21)

- Cột 300 bên phải (x 1140), nút **Hide/Show Inspector** ⌥⌘I trên top bar (bật = có inspector); ẩn thì sân khấu rộng ra.
- **Look · Whole video** (FS-12.06c): **Presets · My Looks · LUTs** (theo spec FS-12.06c và model — board Mac còn vẽ
  "Filter · Adjust · Color" — board sửa 2026-11-21), lưới 3 cột **hai hàng thấy được**, còn lại cuộn trong lưới (không
  thanh cuộn ăn bề rộng ô); mỗi ô là khung dưới playhead qua look đó (render nền, `VideoLookThumbnails` dùng chung iOS),
  chọn = **viền trắng** (MAC_STYLE: tier D presets — board sửa theo). Bấm =
  áp cho cả video (một bước undo); **Amount** khi look có amount — slider tier D của Editor Mac (`MacEditorSlider`:
  double-click về 100) + ô số gõ được, một lần kéo một bước undo; **Reset Look** (↺) về Original — khi clip có look
  riêng, help nói Reset xoá cả chúng. My Looks rỗng: "Looks you save in the photo editor show here: edit a photo, then
  Presets › Save Look."; LUTs rỗng: "No LUTs on this Mac yet. Importing LUTs comes to the Mac in a later build." (Mac chưa
  nhập LUT). Demo dùng kho look tạm, không đụng look của người dùng.
- **Project**: đĩa Mute + **Video Sound** + giá trị, dòng "Original clip audio, whole project."; Ratio "16:9 · Fit",
  Size "1920×1080 · 30 fps", Codec "H.264 · ~28 MB" (ước lượng như Export); **Video Settings…** mờ tới row 52.
- Chọn nhạc/nhóm clip: inspector ghi tên item + "Comes in a later build" + "Click an empty part of the timeline to see the
  whole video's Look again." (row 50/51 dựng inspector của nó).
- Board `MAC_VideoStudio`, `MAC_VideoExport`, `MAC_VideoClipSelected`, `MAC_VideoText`, `MAC_VideoStudioCompact` sửa theo
  app ngày 2026-11-21: lane "Text" (không "Titles"), "Crossfade" (không "Cross Dissolve"), "16:9 · Fit", kệ Presets ·
  My Looks · LUTs, "Amount", viền ô look trắng — một tên cho một thứ trên mọi thiết bị.

### 5e. Sửa tại playhead (MAC_LOOP 49c, 2026-11-21)

- Hàng công cụ timeline (board x 115…310): **Split at Playhead** · **Trim Start to Playhead** · **Trim End to Playhead** ·
  **Freeze Frame** · **Delete Clip at Playhead** (đỏ `#FF6B5E`) — luôn trên **clip dưới playhead** (không phải item đang
  chọn, FS-12.03b §2), mỗi lệnh một bước undo, tắt khi không có clip dưới playhead hay lane V1 khoá; Freeze tắt trên
  ảnh (help "Freeze Frame holds a frame of a video clip"); Delete tắt khi chỉ còn một clip ("A video needs at least one
  clip"). Mọi nút tắt có help nói lý do (lane khoá, đang frame trim, playhead ngoài clip / trên mép, phần còn lại quá
  ngắn); nút bật được của Delete nêu clip sẽ xoá ("Delete Photo 3 (the clip at the playhead)"). Split chọn nửa phải;
  Freeze (thêm khung giữ **sau** clip, như FS-12.05) chọn khung mới và đưa playhead tới đó.
- **Add Marker** thêm marker ở playhead; đứng trên một marker (±0.5 s) thì nút thành **Change Marker Color** và đổi màu
  nó (như iOS); gỡ marker ở menu chuột phải của nó trên thước (Change Marker Color · Remove Marker).
  **Snapping** bật/tắt `snapsToEdits` (nhạc và caption dính vào cut/marker khi kéo — kéo là row 49c2), help nói rõ.
- Select ▾ (Select/Blade) vẫn mờ: phím A/B thuộc row 49d.

### 5f. Kéo để sửa và thả (MAC_LOOP 49c2, 2026-11-21)

- **Mép clip** (vùng 6pt hai đầu, con trỏ ⇔): kéo = cắt (video: cửa sổ nguồn; ảnh: độ dài 0.5…10 s), khung hiện ở mép
  đang kéo, dính vào playhead/marker/mép clip khác trong 8pt, nhả = một bước undo (`edgeTrim`, như iPad).
- **Thân clip**: kéo ≥ 4pt = đổi chỗ — khối đi theo con trỏ (mờ 75%), vạch trắng 2pt ở mối nối sẽ vào (qua giữa một clip
  là phía bên kia), nhả = `moveClips` một bước undo, clip vẫn được chọn; transition đi theo cặp của nó.
- **Khối chữ/sticker và nhạc**: kéo thân = dời (dính vào cut/marker/playhead khi Snapping bật; nhạc dính beat nếu bật),
  kéo mép = cắt đầu/cuối (chữ ≥ 0.5 s; nhạc: đầu trượt cửa sổ nguồn `trimMusicHead`, cuối `setMusicTrim`), mỗi lần nhả
  một bước undo. Lane không đổi khi kéo dọc (lane tự xếp theo thời gian).
- **Thả từ media browser**: kéo ô (hay các ô đang chọn) vào lane Video → vạch trắng ở mối nối gần nhất, thả = chèn vào
  đó, không cắt clip, một bước undo; clip mới được chọn, playhead tới nó. Lane khoá: không nhận.
- **⌫ / ⌦** khi timeline giữ phím (chọn một item là timeline nhận phím): xoá item đang chọn (`deleteSelection` — lane
  khoá hay đang frame trim thì không).
- **Trong lúc kéo** (board `MAC_VideoClipSelected`): mép đang cắt có thanh 2pt `#57BFD1`; trên khung "Photo 2 · End
  0:05.4" + "Trimming −0.8 s" (chip đen 62 %, cao 24); trên thước "−0:00.8 · 5.4 s" và "Snapped" (nền `#57BFD1`, chữ đen)
  khi mép dính; vạch chèn màu `#57BFD1` (trắng là playhead). **Esc** giữa lúc kéo: thả ra không đổi gì. Mép bắt đầu kéo
  sau 3pt (cú click hơi run vẫn là chọn); mép phải của nhạc chưa biết độ dài thì không kéo được. Chữ "chạy tới cuối" được
  kéo mép phải về đúng cuối project thì vẫn chạy tới cuối. ⌫ trên lane khoá: tiếng bíp, không xoá; giữ ⌫ không lặp.
- **Chưa làm:** kéo từ cửa sổ Library (lưới Library chưa có kéo ra — việc của Library, FS-18.01b §5); thả từ browser
  chưa chạy được bằng driver (XCUITest không mở phiên kéo-thả hệ thống) — phần model chứng minh bằng unit test.

### 5g. Menu Clip và phím (MAC_LOOP 49d, 2026-11-21)

- Cửa sổ Video Studio là cửa sổ chính → menu **Image** thành **Clip** (FocusedValue `macVideoStudio`). Menu dựng từ
  **một danh sách** `VideoShortcut` dùng chung iOS (FS-12.17b §3) qua `VideoKeyboardRouter` (cũng dùng chung): Playback
  (Play or Pause Space · Stop K · Play Backward J · Play Forward L · Back/Forward a Second ← → · Back/Forward a Frame ⇧← ⇧→
  · Go to Start/End Home End) │ Edit (Split ⌘B · Mark In I · Mark Out O · Clear In and Out ⌥X · Trim Start/End ⌥[ ⌥] ·
  Delete ⌫ · Add Marker M) │ View (Zoom In ⌘+ · Zoom Out ⌘− ×2 quanh playhead · Fit Timeline ⇧Z · Select All ⌘A ·
  Deselect Esc · Before and After \\ · Export… ⌘E) │ **Snapping N**. Mục không làm được thì mờ; Export… và Before and After
  mờ tới row 52/53. Undo/Redo ở Edit qua nút toolbar ⌘Z/⇧⌘Z (không gán hai lần).
- **Phím trần im lặng khi gõ chữ** (ô Search, ô số Amount): một quan sát `firstResponder` của cửa sổ đặt
  `isTypingText`, menu bỏ phím trần lúc đó. Esc giữa lúc kéo chỉ huỷ kéo (không kiêm Deselect); ⌦ cũng là Delete.
- Nút transport không còn gán phím riêng (menu là chỗ duy nhất); help của nút ghi phím ("Back a Frame (⇧←)").
  Nút công cụ timeline cũng vậy: help = tên + phím ("Split at Playhead (⌘B)", "Fit Timeline (⇧Z)", "Snapping is off (N)")
  khi không có lý do mờ thay chỗ.
- **Phím có hình:** I/O vẽ khoảng In–Out trên thước như iOS (FS-12.17b §5: dải sáng, cờ "I" mép trái = In, cờ "O" mép
  phải = Out); J/L lần hai hiện nhãn tốc độ 2×/4× ở góc nút Play (cũng là `accessibilityValue`).
- **Danh sách phím trên Mac là menu Clip** (không có thẻ danh sách phím như iOS) — bước "đóng danh sách phím" của Esc
  không áp dụng trên Mac. Help › Keyboard Shortcuts… ⌘/ của FS-18.01b §1: chưa có.
- **Một phím, một chủ:** ⌘A (Clip › Select All) và ⌘Z/⇧⌘Z (nút Undo/Redo) trùng phím với Edit của hệ thống — Edit chỉ
  bật khi một ô chữ đang có phím (chọn/undo chữ), ngoài ra mờ và phím tới Video Studio: đúng ý, ghi nhận như một ngoại lệ
  của AC-18 cùng ⌘E. Zoom In hiện "⌘=" (phím của danh sách chung, iOS cũng vậy) — ⌘+ (⇧⌘=) chưa gán.
- Đổi tên Image → Clip là chủ ý (FS-18.01b §1) dù HIG khuyên giữ menu bar ổn định: lệnh ảnh không có nghĩa trong cửa
  sổ dựng phim; ghi nhận là ngoại lệ.
- A Select Tool · B Blade Tool · T Add Text của FS-18.01b: chưa có — model chưa có công cụ Blade; T thuộc row 51.

- Demo: `-ShotDexDemoLibrary -ShotDexSection videoStudio` mở cửa sổ với project 5 clip của board (Oct 3, 2026 at
  2:10 PM), ảnh demo làm clip.

### 5h. Inspector khi chọn một clip (MAC_LOOP 50, 2026-11-21, board `MAC_VideoClipSelected`)

- **Đầu:** tên clip 15 semibold + dòng chi tiết 11 (`VideoItemTitle` dùng chung) + **↺ Discard Changes to <tên>** (28×28,
  glyph `label2`): đưa project về đúng lúc chọn clip (✕ của iPad, `cancelSession`) rồi **bỏ chọn** — help nói rõ; mờ khi
  chưa đổi gì hoặc đang frame trim.
- **Hàng nút** (48×28, cách 7, nền `fill`): Split at Playhead · Freeze Frame · Duplicate · Replace… · Delete Clip (đỏ).
  Split/Freeze làm trên **clip dưới playhead** (FS-12.03b §2) nên chỉ bật khi đó là clip đang chọn (trong crossfade clip
  sau mới là clip dưới playhead); help nói lý do khi tắt (playhead ở clip khác, lane khoá, đang frame trim, ảnh không
  Freeze, clip cuối không xoá). Hàng này là view riêng: chỉ nó đọc playhead lúc phát.
- **Clip · Look · Color:** chọn clip khác về lại Clip. **Clip** theo `VideoClipPanelSections` dùng chung: video
  Timing (Speed slider 0.25…4 + 0.5× · 1× · 2× · 4× cao 22) · Audio (đĩa Mute + Volume) · Fade (In/Out) · Motion; ảnh
  Duration · Fade · Motion. Hàng 26, cột nhãn 64, slider một lần kéo một bước undo, ô số gõ được theo đơn vị của hàng
  ("1.5", "0.5"), Return commit một lần. Motion là pop-up nền `fill` (không accent). **Look** = look riêng của clip
  (`lookTarget .thisClip`): "This clip’s own look" / "Follows the whole video’s look" + **Use Video Look** ↺; khoá khi
  lane khoá hay đang frame trim. **Color**: "later build" (chỉnh màu riêng clip chưa có trên Mac).
- Lane V1 khoá hoặc đang frame trim: cả tab Clip mờ.
- ⌘A trong ô số chọn chữ, không chọn mọi clip (Clip › Select All nhả ⌘A khi đang gõ).
- **Chưa làm:** Replace… (mờ, help chỉ cách thay tạm); Color; Duration dính beat khi bật Snap to Beats (iOS có
  `VideoBeatSlider`); Trim Start/End trong inspector (đã có ở hàng công cụ timeline). Demo Mac chỉ có ảnh nên Speed/Volume
  chưa chạy thử trên máy (cùng component với Duration/Fade). Board dùng segmented `fill/raised`, app giữ kiểu
  `segmentTrack` của các inspector Mac khác; giá trị slider là ô gõ được (board vẽ chữ trơn) — ghi nhận.

### 5i. Chữ trên video (MAC_LOOP 51, 2026-11-21, board `MAC_VideoText`)

- **Stage vẽ chữ và sticker** đang hiện ở playhead (preview không bake overlay, như iOS) bằng `TextOverlayLayout` của kit —
  chỗ chữ trên stage là chỗ export đốt vào; fade/slide/pop in-out chạy khi phát (fade nhân vào opacity của lớp — sửa cả
  proxy iOS, trước đó fade không hiện trong preview).
- **Chọn và sửa trên khung:** bấm chữ = chọn (lane khoá: không chọn; đang frame trim: bỏ qua), kéo ≥ 3pt = dời (dính giữa
  ngang/dọc trong 1%), kéo góc = co giãn (0.02…0.4 cho chữ), kéo núm trên = xoay (dính mỗi 45° trong 3°); mỗi lần kéo một
  bước undo; bấm khoảng trống = bỏ chọn; double-click chữ = ô chữ nhận phím, chữ chọn sẵn. Khung trắng 1.5 + viền tối, 8
  tay cầm 8×8, cuống 22 + núm 12, vạch vàng `#FFD60A` đứt khi chữ nằm giữa, chip "Centered · Size 12% · 0°" bên phải khung
  (trái nếu tràn, luôn trong khung). Chữ đang chọn vẫn có khung khi Opacity 0.
- **Inspector chữ:** tên + "Text · 0:01.0 – 0:05.0", ↺ Discard (bỏ chọn) · Duplicate · Delete Text; ô chữ 44 (gõ thẳng lên
  khung, một bước undo mỗi lần giữ phím; không Writing Tools/tự sửa); Font 168 + Weight (bộ font của editor ảnh Mac); Size
  %; Alignment trái/giữa/phải; B · I (B = độ đậm của mặt chữ); Color: giếng màu + 4 mẫu Black · Yellow · Coral · Sage (giếng
  một bước undo mỗi lần dừng 1 s); Opacity; Style: Outline 0…15 · Shadow 0…100 · Blur 0…20 (kéo Blur khi chưa có bóng tự
  bật Shadow); Animate In/Out (None · Fade · Slide up/down/left/right · Pop). Ngoài khoảng thời gian của chữ: "Not on screen
  at the playhead" + **Go to Title**. Sticker: Size · Opacity · Animate.
- **Add Text** (hàng timeline): chữ "Text" ở playhead, chọn, ô chữ nhận phím ngay; mờ khi đang frame trim hay lane chữ đầu
  khoá (help nói lý do).
- **Chưa làm:** Underline (model không có), mũi tên dời chữ, Esc rời ô chữ về stage, núm xoay sát mép trên bị cắt (xoay bằng
  ô thì chưa có), thêm sticker (Sticker… vẫn mờ), cache layout chữ theo khung hình (CoreText chạy lại mỗi nhịp playhead khi có
  chữ hiện). Board vẽ "Recent Color"; app chưa nhớ màu gần đây (4 mẫu cố định). Segmented kiểu `segmentTrack` như các
  inspector Mac khác.

### 5j. Export Video và Video Settings (MAC_LOOP 52, 2026-11-21, board `MAC_VideoExport`)

- **Mở:** Export… (nút accent trên toolbar), ⌘E (Clip › Export…), pill "16:9 · 1080p · 30 fps" và Video Settings… trong
  inspector (hai cái sau mở sheet chỉ có Video Settings, nút **Done**). Không mở khi đang xuất hay đang frame trim (mờ), không
  đè lên sheet đang mở.
- **Sheet 640:** header "Export Video" + "5 clips · 16:9 · 0:22.5" (hairline) · body cuộn · footer 68 (hairline): dòng đầu ra
  "1920×1080 · 0:22.5 · H.264 · ~28 MB" + **Cancel** / **Export** 88×28. Nhãn 100 canh phải, cách control 12, hàng cách 12,
  ghi chú 6 dưới control.
  - **Preset** (300): Reels / TikTok · YouTube 4K · YouTube · Instagram 4:5 · Square — mỗi dòng kèm spec — và **Custom —
    16:9 · 1080p · 30 fps**; ghi chú "…set the size for this export only." (khi 4K đóng: nói lý do). Preset khác tỉ lệ project:
    Framing (Fit/Fill) "for this export only". Preset nhớ trong recipe, không phải bước undo (FS-12.16).
  - **Custom → Video Settings:** Ratio (pop-up 140) · Framing (300) · Background Blur/Color + giếng màu (210, chỉ khi Fit) ·
    Resolution 720p/1080p/4K (4K mờ + lý do khi clip chưa đủ) · Frame Rate 24/30/60 · Codec H.264/HEVC (+ ghi chú HEVC). Áp vào
    project chỉ khi Export/Done, **một bước undo**, không bước nào khi không đổi; Cancel để project nguyên. Nền Image (iOS) giữ
    nguyên trừ khi chọn Blur/Color ở đây (Mac chưa chọn được ảnh nền).
  - **Save To** (300): **Photos Library** (cũng ghi vào Video Projects) hoặc **Movies Folder** (~/Movies/ShotDex, tên file theo
    project, không đè file có sẵn); nhớ lựa chọn lần trước. **Demo library không bao giờ ghi vào Photos** — model từ chối
    (`allowsPhotosExport`), file vào thư mục tạm "ShotDexDemo Exports".
- **Đang xuất:** "Exporting <project>…" + thanh tiến độ + % + **Stop Export** (không gắn Esc; bấm → "Stopping…"; sau đó form ghi
  "Export stopped. Nothing was saved."). Bước ghi vào Photos không dừng giữa chừng (đóng studio lúc đó vẫn để video vào). Quit
  khi đang xuất hỏi **Keep Exporting / Stop and Quit**. Xong khi ShotDex ở sau: Dock nảy.
- **Xong:** "Exported" + "Saved as <tên>.mp4 in ~/Movies/ShotDex" + **Show in Finder** / **Done**; Photos: "Saved to your
  Photos library…". Lỗi: dòng đỏ trong form (Export lại một cú bấm); Photos từ chối → **Open Privacy Settings**. 4K từ clip
  không đủ 4K bị model từ chối (không upscale, FS-12.10 §5).
- **Chưa làm:** board chưa vẽ trạng thái đang xuất/xong; Show in Photos sau khi lưu; nền Image; thông báo hệ thống khi xong
  (chỉ Dock); xuất vẫn chặn cửa sổ (sheet) — Mac không sửa tiếp được trong lúc xuất. Segmented giữ kiểu `segmentTrack`.

### 5k. Cửa sổ nhỏ (MAC_LOOP 53, 2026-11-21, board `MAC_VideoStudioCompact`)

- Hẹp hơn **1300pt** (tối thiểu 1180×760): media browser và inspector rời chỗ, toolbar có **Show Sidebar** (⌃⌘S) và
  **Show Inspector** (⌥⌘I) trong capsule `fill`; timeline trải hết bề ngang và bắt đầu ở y 452 (308 cao ở 760 — bốn lane thấy
  được), khung hình nhỏ lại theo.
- Mở một bảng: nó **nổi** (r18, inset 8, bóng menu) — browser bên trái trên khung hình mờ (scrim 0.35; bấm vào đó hay Esc để
  cất), inspector bên phải dưới toolbar, dừng trên hàng transport, **không scrim** (stage vẫn sửa được — chữ kéo trên khung).
  Một bảng một lúc. Chọn một item khi không bảng nào mở: inspector tự ra. Esc cất bảng trước khi Clip › Deselect thấy phím
  (trừ khi ô chữ giữ phím).
- Nới rộng lại: bảng đang mở ở lại, gắn vào chỗ của nó.
- **Chưa làm:** meter vẫn bám mép phải cửa sổ (board đặt sát khung hình); browser vẫn mở sau khi thả clip; chưa có gợi ý lần
  đầu khi bảng gập.

## 6. Support

- Help › **ShotDex Support…** đưa cửa sổ Library lên trước và mở **sheet 760×600** trên nó (không còn cửa sổ riêng, user
  2026-11-07); **Done** (Esc) ở góc trên trái sidebar đóng: trái Report a Bug… · Request a Feature… · Your Messages (trạng
  thái, số trả lời chưa đọc) · What People Asked For (bỏ phiếu); phải là hội thoại + ô trả lời + **Send Reply**.
- Câu riêng tư: "No account and no email. A message carries your words, the app and macOS version, the Mac model and
  roughly how many photos you have — never a photo or a name." Luật: [FS-13](../FS-13-support.md), NF-03 §2.
- Đã làm (2026-11-07, `MacSupportSheet` — trước là `MacSupportWindow`, model chung `SupportModel` — nay trong
  `Tools/mac-membership.shared`): sheet trên cửa sổ Library, **Done** góc trên trái, header thread nằm trên cùng; chữ đang gõ
  (trả lời, báo lỗi) giữ trong model cho lượt chạy này nên Esc không làm mất; trả lời mới chưa đọc hiện số trên Dock
  (đọc lại mỗi lần ShotDex lên trước). Sidebar 228: **Report a Bug…** / **Request a Feature…**
  (nền `fill` r8, mở sheet soạn) · **Your Messages** (tiêu đề, "In Progress · 2 days ago", huy hiệu số trả lời chưa đọc
  `accentFill`; chọn = nền xám `rowSel`; thread đang mở được đánh dấu đã đọc sau 1,5 s trên màn hình, kể cả khi trả lời
  mới tới lúc nó đang mở) · **What People Asked For** (viên "↑ 412": bấm bỏ phiếu, bấm lại rút; chưa bỏ = nền `fill`, đã
  bỏ = nổi `segOn`; mờ khi đang gửi, không bấm chồng) · câu riêng tư ở đáy. Không đọc được danh sách → "Couldn't load." +
  **Try Again**. Phải: tiêu đề 15 semibold + "Bug report · 2 replies"
  + viên trạng thái (amber Planned/In Progress, xanh Shipped, xám còn lại) · thẻ tin đầu (chip Bug/Feature, "You · ngày",
  nội dung) · **Conversation**: bong bóng ShotDex trái nền `card`, You phải nền `accentSoft`, giờ dưới mỗi tin · ô "Add to
  this message" + **Send Reply** (⌘Return, tắt khi trống nhưng vẫn đọc được — `MacFilledButtonStyle`; chữ giữ lại nếu gửi
  lỗi, chỉ xoá nếu không gõ thêm lúc đang gửi). Thread chưa có trả lời: "Sent. A reply from the ShotDex team will appear
  here — there is no notification, so check back." Làm mới khi app trở lại phía trước thì im lặng (không alert khi
  offline), các lần làm mới không chồng nhau, lần cũ về muộn bị bỏ.
- Sheet soạn 480: Title, What happened / What you would like (gợi ý dưới), **Include Diagnostic Log** (checkbox amber; bật
  cho bug, tắt cho feature) + **Read the Log…**, câu "Goes to the ShotDex team… no notification, so check back… Also
  sent…", Cancel (Esc, bấm được cả lúc đang gửi) / **Send** (Return, cần tiêu đề ≥ 4 và nội dung ≥ 10 ký tự). Log đọc
  **lúc bấm Send** (có cả lần tái hiện); số ảnh đếm ngoài luồng chính. Đang gửi: "Sending…"; lỗi: dòng đỏ + **Email This
  Instead** (mailto với tiêu đề và nội dung đã viết), sheet ở lại.
- Bản build không chứng thực được (App Attest) → phần phải thành **Support by Email**: lý do bằng lời thường, địa chỉ
  chọn được, Contact Support by Email (mailto kèm phiên bản app/macOS và model Mac — nói ngay dưới nút; không có app mail
  → báo địa chỉ + Copy Address); nút soạn và bỏ phiếu tắt, câu đáy sidebar đổi theo. Lỗi mạng khi người dùng bấm → alert.
- Demo `-ShotDexDemoLibrary -ShotDexSection support`: ba thread và năm yêu cầu dựng sẵn, không bao giờ gọi máy chủ.
- Chưa có: dòng "Sent with ShotDex 1.0 (24) · macOS · Mac · about 55,000 photos · log …" dưới tin đầu (API không trả lại
  những gì đã gửi); phím ↑↓ giữa các thread; báo có trả lời khi cửa sổ đóng (số trên Help/Dock); hỏi trước khi bỏ bản nháp.
  Việc của dịch vụ chung (`SupportService`/`SupportAttestation`), chưa đụng: lỗi attest tạm thời cũng hạ xuống mail cho cả
  phiên; POST tạo ticket thành công mà đọc body lỗi thì báo lỗi (gửi lại = ticket trùng); `isTestFlightBuild` luôn false
  trên macOS; bản Release Mac chưa có quyền App Attest (`ShotDexMac.entitlements`) nên hiện là màn mail.
