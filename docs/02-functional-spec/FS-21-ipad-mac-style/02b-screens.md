# FS-21.02b — Từng màn iPad (2): Settings, công cụ tầng D, lần mở đầu, server, Video Studio

`FS-21.02b` · nhánh màn rộng của `Features/Settings`, `Collage`, `Compression`, `Onboarding`, `ServerUpload`,
`ServerImport`, `VideoStudio`, `VideoCompression`, `EventAlbums`, `Utilities`, `Backup` · cập nhật 2026-10-04 · đối chiếu 2026-11-23

**Một câu:** phần còn lại của các màn iPad — cái gì dời lên toolbar, cái gì vào inspector 360, và lần mở đầu mới.

## 1. Settings — `IP_Settings`, `IP_SettingsAI`, `IP_SettingsAIProvider`, `IP_WidgetSettings`, `IP_CompressionPresets`, `IP_CameraDatabase`, `IP_Support*`, `IP_ServerList`, `IP_ServerForm`

- Gear ở đầu sidebar (hoặc ⌘,) → Settings chiếm cả cửa sổ: sidebar 320 riêng của Settings (Hide Sidebar · **Done**),
  tiêu đề Settings 28 + dòng phụ, ô Search Settings, rồi các mục — hàng 44, ô biểu tượng 28, giá trị ngắn bên phải.
- **10 mục**, đúng thứ tự board `IP_Settings` và nhóm của [FS-08.01b](../FS-08-settings/01b-rows-and-root.md):
  **Sources** · Display · Playback · **AI** "Apple Intelligence" ([FS-08.07](../FS-08-settings/07-ai-providers.md), pane
  `IP_SettingsAI`, nhà cung cấp `IP_SettingsAIProvider`) · **People and Pets** (Scan for People and Pets, số đã quét) ·
  Camera Database "6 unknown" · Sharing and Export · Notifications "9:00 AM" · Support. Một danh
  sách mục cho mọi bố cục (FS-08 README). Thứ tự đánh số ở FS-08.01 §3 lệch với 01b và board — chủ FS-08 sửa 01 §3
  theo 01b (03 §4).
- Pane **Sources**: danh sách nguồn (tên, nhãn loại, đường dẫn · số mục, chấm trạng thái) với Manage Access… /
  Re-index / Remove… / Grant Access…; Add Folder or Drive… · Connect to Server…; nhóm Metadata (công tắc `.xmp`) và
  Drives and Indexing. Nội dung và hành vi: FS-19.
- File Servers nằm trong Sharing and Export (Back "Sharing and Export"): bảng kết nối hàng 44 có trạng thái, Thumbnail
  Cache + Clear, Cache Size Limit, Add Connection trên toolbar → form sheet 700×640.
- **Màu**: nút viền xám chữ màu chính, nút chữ trần và công tắc màu accent (người dùng 2026-12-11; trước đó tint hệ thống/xanh lá), ô biểu tượng màu hệ
  thống theo mục; **không amber nào trừ nút Done** (hành động chính, accent như DESIGN §3.1 — người dùng 2026-11-27;
  FS-08.01b AC-9) và hành động chính của sheet con (Save của preset Resize và AI provider, nút cuối của Add a Source — row 29o). Bố cục split view giữ DESIGN §10.1f.

- Mục 1 tên **Sources ở mọi thiết bị** (iPhone, iPad, Duo; Mac là pane Sources) — một danh sách cho hai bố cục
  (DESIGN §10.1f), và iPhone cũng có nguồn thư mục, ổ, server (FS-19). Không còn mục nào tên Photo Library.
- Pane Sources theo board: không có thẻ Your library ở đầu; số ảnh và trạng thái quyền nằm trên hàng của từng nguồn.

## 2. Công cụ tầng D — `IP_Collage`, `IP_CollageExport`, `IP_Compress`, `IP_FocusStack`, `IP_StackExposures`, `IP_Panorama`, `IP_VideoTrim`, `IP15_Cull`

| Màn | Toolbar | Inspector 360 |
|---|---|---|
| Collage | Back · `[Undo · Redo]` `[Before and After · ⋯]` · Hide Inspector · **Export…** | Number of Photos − + · Save Preset · Aspect Ratio ▾ · Layout lưới 4 cột ô 76 · Border/Gap/Corner · Background 5 ô · Polaroid · Title |
| Xuất collage | Back · Share… · **Save to Photos** | Size Fit/2K/4K/Max · Quality · Format JPEG/HEIC · Keep EXIF of first photo · dung lượng ước tính |
| Resize | Cancel · Hide Inspector · **Resize 8 Photos** | Size 4 ô 159×60 · Quality · Format ▾ · Metadata ▾ · Delete Originals |
| Combine Photos | Hide Inspector · Cancel · **Save** | tuỳ chọn của từng kiểu (Depth Map / Weighted, Retouch …) |
| Cắt video | Cancel · Reset · **Save** | — (tay cắt 24×72 trên dải khung) |
| Cull | Back · Reject · 1–5 sao · Pick · Undo, mỗi nút 44 | — (FS-01.12b) |
| Compress Videos (FS-24) | Cancel · tiêu đề "Compress N Videos" · **Compress** (`IP_VideoCompress`) | Quality 4 hàng · Size · … như FS-24 §5; bấm Compress thì inspector đi, việc chiếm màn: một cột ≤ 760 giữa, thẻ hero (`IP_VideoCompressRun`/`Done`), **Stop** / **Done** ở mép phải toolbar (FS-24, người dùng 2026-11-20) |
| Compare Videos (FS-24 §10) | Close · tên file · "Video 1 of 4" (`IP_VideoCompare`) | — (A/B cạnh nhau ≥ 700pt, Delete Original) |

- Nút chính rời đáy cột lên **mép phải toolbar**, luôn thấy, không cần cuộn — kể cả ở cửa sổ thấp (NF-05 §4).
- Chữ nút chính vẫn nói hết việc nó làm: "Resize 8 Photos and Delete Originals" khi bật xoá (FS-03.07 D4).
- Xem trước lấy phần bên trái inspector; Collage khung dựng 800×800 ở 1016pt.
- *Code 2026-11-25 (row 22g, task 50 phần khung + 52, 53, 65):* `ToolInspectorLayout` (Features/Shared) — nội dung trái,
  inspector 360 phải (cả dọc 1032/834, mọi cửa sổ iPad ≥ 700; iPhone và Duo giữ bố cục riêng, `ShellLayout.toolInspectorIsColumn`),
  Hide Inspector (⌥⌘I) + nút chính amber chữ đen ở mép phải toolbar. Resize: chữ nút từ `ResizeActionTitle` (đổi ngay khi gạt
  Delete Originals, nút điện thoại cũng vậy); Return không chạy nút khi nút xoá bản gốc; Esc = Cancel. Compress Videos: Compress
  lên toolbar, Stop/Done như trước. Collage và Xuất collage (task 50 phần Collage, 51) → row 22g2.
- *Code 2026-11-25 (row 22g2, task 50 phần Collage + 51):* Collage trong khung = `ToolInspectorLayout` (padding 0, các
  panel tự lề 16) + toolbar hệ thống: Back · [Undo · Redo] · [Before and After · ⋯ Discard] · "Collage" + dòng phụ
  (`CollageFrame.subtitle`: "6 photos · 4 in cells · 1:1 · Not saved yet") · Hide Inspector · **Export…**. Inspector một
  cột Layout / Style / Text (ô layout 76). Set Aside: panel trái 188 khi vùng làm việc rộng hơn cao, dải dưới khi dọc
  (`CollageFrame.traySide`), ẩn khi rỗng; thả ô đang nhấc sang phía đó (hoặc trên khung) là cất (`isOverTray`); chưa có
  ảnh cất thì vùng thả sáng trong khe cạnh khung (`gutter`), không đè ô. Before and After giữ để xem ảnh trần, VoiceOver và
  phím `\` bật/tắt; rời khung thì tắt. Ảnh cất có menu/VO "Place in Next Empty Cell", ô có VO "Set Aside". Xuất collage:
  bố cục rộng cũng áp ở mọi cửa sổ iPad ≥ 700 (dọc 834), Esc = Back (tắt khi đang lưu), Return = Save to Photos.
  iPhone và Duo giữ bố cục cũ.
- *Code 2026-11-25 (row 22g3):* inspector của khung là `CollageFrameInspector` (không còn panel điện thoại): Layout —
  stepper Number of Photos 116×44 (− · N · +) + Save Preset; Aspect Ratio là pop-up 160×44 (các tỉ lệ + Custom… mở ô
  W:H); "Layouts for N Photos" + lưới 4 cột ô 76 (preset trước, nhãn VO "Layout i of n") + ghi chú "59 layouts for 2–9
  photos. Saved presets come first." Style — Border/Gap/Corner hàng 44 (nhãn 80 · slider · giá trị % 48), Background 5
  ô 52×36 (White, Black, Gray, Custom Color mở bảng màu hệ thống dạng popover, Blurred Photo vẽ chính ảnh làm mờ; chọn =
  `.selectionRing` amber 2pt cách 2, không chọn mờ 70%), Blurred Photo thêm Blur/Darken, Polaroid là công tắc. Text — ô Title 44 gõ
  tại chỗ (sửa chữ đang chọn; chưa chọn thì Return/rời ô thêm một tiêu đề), danh sách khi có chữ, Size/Opacity/Font/
  Color/Delete Title cho chữ đang chọn, ô Caption mỗi ảnh khi Polaroid bật. Mỗi lần kéo slider / đổi nền là một bước Undo
  (cả trên điện thoại). VoiceOver: khung "Collage canvas, 1:1", ô "Cell N, photo" / "Cell N, empty".

**Collage giữ đủ lệnh của FS-11 §3** (board `IP_Collage` vẽ thêm):
- **Before and After** trên toolbar: giữ để xem bản gốc, thả là về — cùng hành vi nút giữ-xem-gốc của điện thoại.
- **⋯** có **Discard**, cùng hành vi menu Discard của FS-11 §3.
- **Khay ảnh chưa đặt** là panel trái (chỗ sidebar, sidebar ẩn trong tầng D): thumbnail các ảnh chưa xếp ô, kéo ra
  khung dựng để đặt, kéo ô vào panel để cất. Ẩn khi rỗng; hiện thì khung dựng co vào phần còn lại.

Board `IP_VideoCompress*`, `IP_VideoCompare` vẽ khung tầng D riêng (vẽ 11-17/18, không sidebar) — đúng luật tầng D
ở trên (sidebar ẩn); chỉ đo lại vị trí nút chính theo toolbar 44 ở y 24 khi code.

**Công cụ tầng D khi dọc** (1032 và 834): giữ **cột inspector 360 bên phải** như Editor dọc, nút chính trên toolbar,
không thành sheet. Board dọc vẽ trước `/plan`: Collage, Xuất collage, Resize, Combine Photos (`IPP21…`, [03 §5](03-spec-deltas.md)).

## 3. Lần mở đầu — `IP_Onboarding`, `IP_EmptyLibrary`

- Chưa có nguồn: cửa sổ đủ khung (sidebar ghi "No sources yet", toolbar "No photos yet"), giữa là thẻ chào: ShotDex
  + 4 câu + **Continue** 320×50 + dòng "Next: add your Photos Library, a folder or drive, or a server".
- Câu 4 của thẻ chào là **"Your photos stay where they are"** ở mọi thiết bị (thay "Your photos stay on your device"
  của FS-09). Continue rộng **320** trên iPad; thiết bị khác giữ số của FS-09.
- Continue **không** mở hộp quyền Photos. Nó đưa tới **thư viện trống**: "Welcome to ShotDex", ba thẻ 249×240 —
  Photos Library (Add Photos Library) · Folder or Drive (Add Folder or Drive) · Server (Connect to Server).
- Dưới ba thẻ: vùng thả 780×84 "or drag a folder here" (từ Files ở Split View/Slide Over), dòng thẻ nhớ (FS-20,
  chạm mới mở), dòng "Photos stay where they are. ShotDex never edits file contents."
- Hộp quyền Photos chỉ mở khi chạm Add Photos Library; dòng báo trước của FS-09 F1 nằm trong thẻ đó ("iPadOS asks
  you to allow access."). Trạng thái quyền và thông báo của từng trạng thái giữ FS-09 §3, áp cho nguồn Photos.
- Quyền Photos vừa đổi từ chưa hỏi sang được cấp (Full hoặc Limited) = lần chạy đầu: thứ tự lưới về mặc định
  Date Taken (Newest). Thứ tự cũ còn trong defaults (bản cài trước, hay trước một lần reset quyền) không được giữ —
  nó từng mở thư viện với tiêu đề "File Size (Smallest)", và thứ tự theo số đo chỉ hiện được ảnh index đã đọc,
  thay vì cả thư viện lấy thẳng từ PhotoKit.
- Quyền **Limited** + lưới đọc từ index (bộ lọc, tìm, thứ tự theo số đo): chỉ hiện ảnh PhotoKit chia sẻ cho app và
  ảnh có bản ở thư mục, ổ, server. Hàng index cũ của ảnh không được chia sẻ bị bỏ — không vẽ thành ô trống.


## 4. Server trên iPad — `IP_ServerList`, `IP_ServerForm`, `IP_ServerBrowser`, `IP_ServerUpload`, `IP_UploadedToServer`

- Server là **nguồn được index** (người dùng chốt 2026-10-04): một hàng trong Sources của sidebar; chạm hàng = lưới
  như Library. Luật index, cache, xoá: FS-19. iPhone và Duo cũng có server là nguồn (FS-19, bố cục compact).
- Upload to Server… (⋯ của lựa chọn, ⇧⌘U): sheet cho N ảnh như FS-15.02, dạng form sheet ≤ 700×640.
- On Server (Utilities): hàng Free Up Space "214 photos · about 4.2 GB" + All Uploaded Photos (FS-15.02c).
- iPad **không có Import to Library** từ server; muốn có bản trong Photos thì dùng **Save to Photos** — một lệnh xuất
  (FS-19). Board `IP_ServerBrowser` bỏ glyph "In Library"; `IP_MenuBar` bỏ "Import from Server… ⇧⌘I".

## 5. Đã bỏ: Video Studio iPad (khối M) — `IL*`, `IP1_Main` …

*2026-12-27:* không còn lối nào mở màn này ([FS-06.01b §5](../FS-06-collections/01b-album-management-and-creations.md#5-creations)); mục này chỉ còn mô tả code chưa xoá.

**FS-21 thay bố cục iPad của Video Studio** (người dùng 2026-11-22: "khối M" của plan
[vs-wide-and-duo-layout](../../_plans/2026-10-03-vs-wide-and-duo-layout.md) §Khối M chuyển sang FS-21). Số đo vẫn
sống ở một chỗ — FS-12.03 §2–§3, §6 · 03b §1–§4 · 04b §2/§4–§6 · 09 §3 · 10 §3–§4 · 10b · 11–17 (hàng iPad) — FS-21
không chép lại, chỉ là chủ của việc làm cho iPad khớp.

- Khung: toolbar capsule kính 44 ở y 24 (Back · Undo/Redo/Show original · Video Settings · Quick Adjust/Inspector ·
  **Export** 124×44 mép phải), pool nổi 320×568, inspector 360 từ y 0, khung ngang 604×340, hàng phát dưới khung +
  hàng công cụ timeline, đầu track 200, thước 28, meter 44; dọc: khung 932×524, dock 3 cột 312, nút dock 104×44.
- Tầng D: sidebar app ẩn khi vào (như Editor); Back về chỗ mở. iPhone và Duo (trong, ngoài) **không đổi**.
- Menu bar có lệnh Video (`F6_IL_Shortcuts`), skim bằng con trỏ chỉ là phần thêm (`F6_IL_HoverScrub`, đã có
  `336b2df9`), Pencil cắt khi dọc (`F6_IP_PencilTrim`).
- **Tình trạng 2026-11-23:** M1–M12 đã code (`64b592f6` … `1a7d45fa`). Còn: vòng `design-parity` đủ board iPad (task 18
  của plan VS: IL1–IL5, IP1–IP3, IP_Export) + chạy lại xoay giữ chọn (FS-12.03 AC-9, AC-10); ba board sửa trước khi
  so (`F5_IL_Looks` Use Video Look chữ trắng, `F8_IL`/`F8_IP` pill Export `fill` khi sheet mở, `F6_IP_PencilTrim`
  "−4 frames"); phần iPad của F1–F7 (FS-12.11–17) đọc số mới từ spec. AC-71.

## 6. Màn ship sau 2026-10-04 — trong khung FS-21

Các màn dưới đây có trên iPad từ trước khi FS-21 được code, vẽ trên canvas iPad theo kiểu Mac. Trong khung FS-21
chúng là nội dung của hàng sidebar hoặc trang Utilities; hành vi giữ spec gốc, FS-21 chỉ nói chỗ đứng.

| Màn | Spec | Board | Trong khung |
|---|---|---|---|
| Utilities | intent keep-offline, memory 10-24 | `IP_Utilities` | trang của tiêu đề nhóm Utilities (01 §2) |
| On This iPad + Keep | [intent keep-offline](../../_intents/2026-10-19-keep-offline.md) | `IP_OnThisIPad`, `IP_KeepOnIPad` | hàng sidebar; Keep on This iPad… ở ⋯ lựa chọn và menu ≡ của album → form sheet |
| Event Albums | [FS-25](../FS-25-event-albums/README.md) | `IP_EventAlbums`, `…Writing`, `…Done`, `…Return` | hàng sidebar; vùng nội dung 1016: cột cài đặt 420 trái + xem trước phải (FS-25.03 §6) |
| Backup | [FS-22](../FS-22-backup/README.md) | `IP_Backup`, `IP_BackupNew`, `IP_BackupOrganize`, `IP_BackupCustomDate`, `IP_BackupRunning` | trang Utilities › Backup, Back về Utilities |
| Hidden | FS-01 (Hidden) | `IP_Hidden` | trang Utilities › Hidden (luôn có trong khung, kể cả 0 — row 22c8; iPhone/Duo chỉ khi có ảnh ẩn) |
| Burst frames | [FS-02.05](../FS-02-photo-detail/05-burst-selection.md) | `IP_BurstFrames` | từ Viewer; giữ Single/Survey riêng của nó (không thuộc việc bỏ chế độ so sánh) |
| Tải bản gốc iCloud | [FS-02.06](../FS-02-photo-detail/06-icloud-originals.md) | `IP_ViewerCloudDownload` | vòng tải trong toolbar Viewer, còn khi chrome ẩn |
| Xoá theo nguồn | [FS-19](../FS-19-photo-sources/README.md) | `IP_DeleteCopies`, `IP_DeletePermanent` | hộp xác nhận từ Delete của toolbar |
| Show in Photos App | FS-06.12 (row 2, 2026-11-22) | `IP_SmartAlbumEditor` | công tắc trong Edit Smart Album (form sheet 700×640) |
