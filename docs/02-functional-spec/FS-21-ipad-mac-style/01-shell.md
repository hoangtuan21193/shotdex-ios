# FS-21.01 — Khung app iPad: sidebar, toolbar, inspector

`FS-21.01` · gốc app + nhánh màn rộng của mọi màn · board `Main`, `IP_LibrarySelect`, `IP_MenuBar`, `IP_Utilities` · cập nhật 2026-10-04 · đối chiếu 2026-11-23

**Một câu:** một cửa sổ ba vùng — sidebar 320 trái, nội dung giữa, inspector 360 phải — với toolbar 44 ở trên,
dựng từ sidebar và toolbar của hệ thống.

## 1. Khung (ngang 1376×1032)

| Vùng | Số đo |
|---|---|
| Lề trên | 24pt trống cho status bar hệ thống; hàng toolbar bắt đầu ở y 24 |
| Sidebar | nổi, cách mép 8, rộng **320**, bo 22; nội dung bắt đầu ở x 344 |
| Nội dung | x 344 → 1360 (1016pt) khi inspector đóng; cuộn **dưới** toolbar |
| Inspector | rộng **360**, bám mép phải, cao hết cửa sổ; nội dung còn x 344 → 1000 (656pt) |
| Sheet · popover | form sheet ≤ **700×640** giữa cửa sổ, nền mờ sau · popover ≤ **400×560** có mũi tên về nút mở nó |

- Chữ theo kiểu chữ hệ thống ở cỡ mặc định: thân 17, phụ 15 / 13, tiêu đề mục 20 đậm vừa, tiêu đề lớn 28 đậm;
  sàn 11 (nhãn định dạng trên ô, trục biểu đồ). Số thay đổi dùng chữ số đều bề rộng.
- Nút và ô nhập cao 44, bo 12; segmented cao 36. Không nút nào trên toolbar thấp hơn 44.

## 2. Sidebar

| Nhóm | Hàng |
|---|---|
| (không tiêu đề) | All Photos · Favorites · Videos · RAW · Recently Added |
| **Sources** `+` | từng nguồn: Photos Library, thư mục, ổ ngoài (nút Eject), server — trạng thái theo [FS-19](../FS-19-photo-sources/README.md) |
| **Collections** `+` | On This Day · Albums › (mở ra danh sách phẳng) · các smart album |
| **Utilities** | **7 hàng** theo board `Main`: On This iPad · Statistics · Duplicates · Event Albums · Collages · Video Projects · On Server. Chạm **tiêu đề nhóm** mở trang Utilities trong vùng nội dung (`IP_Utilities`): card Statistics trải ngang trên cùng, rồi ba cột độc lập — **Library** (Backup · On This iPad · Duplicates · Event Albums · Resize · Compress Videos · Hidden khi có · album tiện ích) · **Create** (Collages · Video Projects · Focus Stack · Panorama · HDR · Stack Exposures · Widgets) · **Elsewhere** (Local Network · Cloud). Cùng danh sách với tab Utilities của iPhone (`UtilitiesScreen.items(in:)`), không danh sách thứ hai. Places, Trips, nhóm Explore đã gỡ khỏi app (2026-10-24) |

- Hàng cao **44**, nhãn 17, icon 22 màu accent, số đếm 15 màu phụ bên phải; tiêu đề nhóm 15 đậm vừa. Tối đa 2 cấp.
- Đầu sidebar: **Hide Sidebar** trái, **Settings** (gear) phải. Chân: trạng thái index — "Up to date · indexed
  2 min ago", đang chạy thì tiến độ ([BD-03.04](../../01-basic-design/BD-03-metadata-indexing-flow/04-progress-and-background.md)).
  Sidebar ẩn thì tiến độ lên dòng phụ toolbar ([01b §2](01b-windows-and-access.md)).
- Thẻ nhớ đang cắm là một hàng trong nhóm Sources; chạm mới mở màn nhập — không tự mở, không banner ([FS-20](../FS-20-card-ingest/README.md)).
- Chạm một hàng = đổi nội dung, không đẩy màn, không Back. Một mục trên **trang Utilities** hoặc **trang Collections
  (Albums)** mà **cũng là một hàng sidebar** (Statistics, On This iPad, Duplicates, Event Albums, Collages, Video
  Projects, Local Network; On This Day, smart album, album của người dùng / album ShotDex) mở **y như chạm hàng đó**:
  hàng được chọn trong sidebar (album lồng thì Albums › tự mở), màn là gốc của vùng nội dung, **không Back**, Show
  Sidebar ở chỗ quen thuộc khi sidebar ẩn (người dùng chọn trên canvas 2026-11-26, row 30c/22c4). Mục **không** có hàng
  sidebar (Backup, Cloud, Hidden, Media Types, album hệ thống, album chia sẻ, Network) vẫn đẩy trong vùng nội dung và có
  Back về trang (board `IP_Backup` vẽ Back). iPhone, Duo (bố cục phone) và cửa sổ iPad < 700pt không đổi: vẫn đẩy.
  Hàng đang chọn nền xám, không accent.
- Nhận kéo-thả: ảnh thả lên một album thường → thêm vào album; thư mục từ Files thả lên Sources → thêm nguồn
  (FS-19). Smart album, Utilities, hàng Library không nhận: không sáng lên khi kéo qua.
- `+` của Collections mở menu New Album · New Smart Album; `+` của Sources mở sheet Add a Source (FS-19).
- *Code 2026-11-24 (row 22d):* Albums có nút mũi tên riêng (44, "Show/Hide Albums", Expanded/Collapsed) mở album
  người dùng (album Photos) ngay dưới, thụt một cấp, nhớ theo cửa sổ; chạm tên Albums vẫn mở màn Albums. Hàng album nhận
  ảnh thả (sáng nền accent 14 %, album chia sẻ không nhận), thả = thêm theo `AlbumDropPlan`, banner báo kết quả. Album
  ShotDex (thư viện có nguồn ngoài Photos) chưa hiện dưới Albums › — chưa làm. `+` có New Album… (luật như màn Albums).

## 3. Toolbar

- Trái: Show/Hide Sidebar (chỉ khi sidebar ẩn), Back/Forward khi có lịch sử, tiêu đề 20 + dòng phụ 13
  ("54,027 photos · 1,204 videos", "5 selected · 68.4 MB").
- Phải: **≤ 3 cụm viên kính** + ô tìm kiếm + **một** hành động nổi bật ở mép phải. Hành động nổi bật không bao giờ
  là xoá; Delete là nút icon đỏ trong cụm.
- Viên kính cao 44, nút 44 rộng, glyph 20, khoảng giữa cụm 12. Nút icon có nhãn VoiceOver đúng tên lệnh.
- Library: `[Grid · List · Filter and Sort]` `[Share · Show Inspector]` `[Search]` **Select**.
- *Code 2026-11-24 (row 22a):* tiêu đề + dòng phụ nằm trong kính của toolbar (không trần như board) — lưới cuộn dưới
  toolbar, dòng 13 trần trên ảnh sáng không đọc được. Ô search nằm trên toolbar (row 22c, `DefaultToolbarItem(kind: .search)` trên iOS 26:
  sau Show Inspector, trước Select), ⌘F đặt con trỏ vào ô; Advanced Search là nút trong ô. Hide Sidebar trái đầu sidebar
  (của app); sidebar ẩn thì **Show Sidebar của hệ thống** đứng đầu toolbar — ở màn gốc lẫn màn đẩy, **ngay** khi sidebar
  vừa ẩn (row 22c5: thanh của cột nội dung được dàn lại sau khi cột sidebar đóng — trước đó màn đang mở như trang
  Utilities/Collections hay một album chờ 10–25 s hoặc không bao giờ có), ⌃⌘S một phím.
  Màn đẩy từ trang Utilities/Collections nhận cờ khung (`isInShellFrame`) qua `CollectionsDestinations` — môi trường
  đặt ngoài `NavigationStack` không tới chúng, nên Backup từng vẽ tiêu đề giữa + `+` của iPhone thay vì board
  `IP_Backup` (row 22c5). Trang Utilities/Collections (row 22c8): thanh inline nhưng **không tiêu đề giữa** —
  tên hàng (+ dòng đếm ở Collections) là mục leading **trần** như board (không viên kính như tiêu đề Library — chữ bắt
  đầu ở x 344 cùng mép nội dung), sau Show Sidebar khi sidebar ẩn; tên vẫn
  là navigation title nên Back của màn đẩy ghi "Utilities"/"Albums". iOS 17 không gỡ được tiêu đề giữa mà vẫn giữ navigation
  title, nên trên 17 hai trang giữ tiêu đề giữa của hệ thống (không có tiêu đề trái, không dòng đếm) thay vì hiện tên hai lần. Màn đẩy tự đặt kiểu tiêu đề của mình.
  *Lệch board có chủ ý:* hàng toolbar của hệ thống bắt đầu ở y 32 (board 24) trên cả khung — sidebar, Library, hai
  trang này — nên mọi mục toolbar thấp hơn board 8pt; vẽ toolbar riêng chỉ cho hai trang sẽ làm tiêu đề nhảy khi đổi hàng.
  Inspector ở 700–1099 là form sheet giữa màn (iPad regular không có sheet đáy) — board `IPP16` chờ chốt.

## 4. Inspector

- Chỗ cho "thông tin của thứ đang chọn": ảnh (Viewer), lựa chọn nhiều ảnh (Library), tuỳ chọn của
  công cụ (Collage, Resize, Export, Combine). Không có tiêu đề "Photo Info" và Done — đóng bằng nút toolbar.
- Hàng 44, nhãn 17, giá trị 15, slider núm 28. Mở inspector ở Library: lưới bớt một cột theo mật độ đã lưu — ở mật
  độ mặc định 7 → 6 ([01b §1](01b-windows-and-access.md) về số cột).
- Nhớ mở/đóng **theo từng màn**, như luật nhớ lần cuối của Photo Info ([FS-02.03b](../FS-02-photo-detail/03b-info-inspector.md) §2).

## 5. Chọn nhiều

- **Select** (nút chữ) vào chế độ chọn; nút thành **Done**. Chạm ô = chọn/bỏ; kéo hai ngón hoặc kéo con trỏ = chọn
  cả dải. Nhấn giữ một ô vẫn mở menu ngữ cảnh, không vào chế độ chọn ([FS-01.06](../FS-01-library/06-multi-select.md) §1).
- Toolbar khi chọn: `[Grid · List · Filter]` **Compare** · **Edit** `[Share · ⋯ · Delete]` Hide Inspector · Done.
  **Compare** (2–6 ảnh) mở màn A/B dùng chung `PhotoCompareScreen` với nguồn `SelectionCompareModel` — Keep | Delete từng
  ảnh, **Delete N** trên thanh trên ([FS-01.08](../FS-01-library/08-compare.md), board `IP_Compare`); không có chế độ so
  sánh nào trong Viewer.
  Menu ⋯ giữ đúng danh sách của FS-01.06 §3 (thêm Select All · Favorite · Adjust Date & Time… · Adjust Location… — Q2
  của plan) và các lệnh ship sau 10-04 có trên iPhone: Keep on This iPad… (intent keep-offline), Upload to Server…
- Inspector tự mở khi có ≥ 1 ảnh: số ảnh, khoảng ngày, dung lượng, nguồn, máy/ống, keyword chung, sao, cờ, Favorite.
- Con trỏ: **⌘-chạm hoặc ⇧-chạm một ô khi chưa chọn gì** vào chế độ chọn với đúng ô đó (như Files trên iPad). Đang chọn:
  ⌘-chạm bật/tắt một ô, ⇧-chạm chọn cả dải từ ô chọn cuối. Chạm thường bằng con trỏ vẫn mở ảnh như ngón tay.
- *Code 2026-11-24 (row 22d):* lựa chọn nằm trên `LibraryModel` (không phải `@State` của màn) nên xoay qua 1100 và qua
  mốc 700 giữ nguyên; đổi hàng sidebar thì kết thúc lựa chọn (lưới mới không nhận lựa chọn của lưới cũ). Trong khung,
  lưới Library không có thanh chọn nổi: Compare · Edit · `[Share · ⋯ · Delete]` · inspector · Done nằm bên phải toolbar
  (tiêu đề trái không bị chen), dòng phụ "5 selected · 68.4 MB". Inspector tự mở thành cột ở ô chọn đầu tiên (ghim),
  không tự mở sheet ở 700–1099; Done trả về như trước Select (`ShellInspectorState`, Domain). Inspector: tiêu đề +
  ngày · dung lượng, Selection (Taken, Formats, nguồn), Gear, Keywords (chip chung / "n of m"; *row 22d2:* ô "Add keyword
  to all N" + × trên chip ghi cho cả lựa chọn qua `PhotoKeywordEditor` — chung với Mac; trước iOS 27 chỉ hiện khi lựa
  chọn toàn ảnh file, Caption & Keywords… vẫn ở ⋯), Rating and Flags (5 sao, Pick/Reject/Clear Flag, Favorite) — chữ
  dùng chung với Mac (`SelectionSummaryText`). *Row 22d2:* đầu inspector có tối đa 3 ảnh xếp chồng và **Show Selected**
  (mở `SelectedItemsSheet`, cùng sheet nút đếm của iPhone). ⇧ trên chính ô neo không đổi gì. Kéo: nhấn giữ (menu) rồi kéo một ô,
  không cần Select, mọi thiết bị (Q3); đang chọn thì kéo ô đã chọn mang cả lựa chọn, ô chưa chọn không nhấc (giữ kéo
  chọn dải).

## 6. Menu nhấn giữ và chuột phải

- Nhấn giữ (ngón) và chuột phải (trackpad) mở **cùng một** menu ngữ cảnh của hệ thống: hàng ~44, chữ 17, không cột
  phím tắt, ẩn lệnh không dùng được, ≤ 12 hàng + menu con. Board vẽ menu mờ đục kiểu Mac; `design-parity` so theo nhãn.

## 7. Bàn phím

- Có bàn phím: thanh menu iPadOS 26 (vuốt xuống từ đỉnh, hoặc giữ ⌘ để xem bảng phím tắt) có các menu **ShotDex ·
  File · Edit · View · Image · Go · Window · Help**, nội dung đúng board `IP_MenuBar`.
- Phím tắt lấy bảng chuẩn của MAC_STYLE v2 §Shortcuts: ⌘F Search · ⌘1/⌘2 Grid/List · ⇧⌘L Filter and Sort… ·
  ⌃⌘S sidebar · ⌥⌘I inspector · ⌘E Edit · ⌥⌘C Compare (mở màn A/B) · ⌘I Get Info · ⌘R/⌥⌘R xoay · ⌘⌫ Delete.
  Trong Editor: `B` bật/tắt so sánh chia đôi (FS-03.18 §6).
- Phím trần giữ như hôm nay: 0–5 sao, P/X/U cờ, "." Favorite, Esc đóng, ←/→ lật ảnh, Z phóng (Cull). Mới: Space =
  Quick Look ảnh đang chọn trong lưới — đường tắt của chạm mở Viewer, không phải chức năng mới.
- **I trần** bật/tắt inspector ở mọi màn có inspector (giữ luật phím I của FS-02.03b §2); **⌥⌘I** làm cùng việc
  (bí danh theo Mac); **⌘I** mở inspector và cuộn tới đoạn **Get Info** (ở lưới Library: mở inspector của lựa chọn).
  Ba phím, hai việc, không phím nào đổi nghĩa. **Get Info nằm trong inspector**, không có sheet hay cửa sổ riêng —
  luật ít cửa sổ của người dùng 2026-11-23, như panel phải của Mac (row 22f2, `ViewerInspectorState`).
- Bảng phím Editor dùng chung với Mac (FS-18) khi có bàn phím.
- Không legend phím trên màn nào ngoài bảng phím tắt của hệ thống.

## 8. Con trỏ và Pencil

- Hover chỉ thêm vùng sáng; không lệnh nào cần hover. Nút icon có tooltip tên lệnh khi rê con trỏ.
- Kéo bằng con trỏ trên lưới = chọn dải (như kéo hai ngón). Pencil = ngón tay, trừ trong Editor và Video Studio.

