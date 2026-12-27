# FS-18.01 — Cửa sổ và điều hướng

`FS-18.01` · board `Main` · `MAC_EmptyLibrary` · luật vẽ ở
[MAC_STYLE.md](../../design/mac/MAC_STYLE.md) · cập nhật 2026-10-04

**Một câu:** một cửa sổ chính gồm sidebar nguồn ảnh, toolbar và inspector; Viewer và Markup mở ngay trong nó, cửa
sổ riêng là tuỳ chọn.

## 1. Cấu trúc cửa sổ chính

| Vùng | Số đo |
|---|---|
| Sidebar | panel kính nổi, cách mép cửa sổ 8, rộng **228**, bo 18; đèn giao thông ở (14, 16) bên trong nó |
| Toolbar | không có thanh tiêu đề; một hàng 44 ở y 8, từ x 256 tới mép phải trừ 16; capsule kính cao **36** |
| Nội dung | bắt đầu ở x 244, cuộn **dưới** toolbar, vùng mờ mép trên 64 |
| Inspector | **300** (Library, Viewer); cao hết cửa sổ, nét 1 bên trái |
| Chữ | thân 13, phụ 11–12, tiêu đề mục 15 đậm vừa, tiêu đề lớn tối đa 22; **sàn 10** ở mọi chỗ |

- Không có tab bar, không có chế độ Select, không có nút tròn nổi trên ảnh. Hover có trạng thái riêng.
- Khoảng cách 4/8/12/16/20/24; số thay đổi (EXIF, đếm, %) dùng chữ số đều bề rộng.

- Token Mac (bo 18/10/14, nút 28, nền menu/sheet/scrim/hàng xen, accent đậm) nằm ở **mục Mac của
  [DESIGN.md](../../../DESIGN.md)**, viết trước `/plan`. MAC_STYLE là luật vẽ board, không phải nguồn token.
- **Chrome là bản hệ thống** (đo 2026-11-07 trên macOS 27.2, SDK 27): sidebar liền mép (không phải panel kính nổi inset 8
  như board), cỡ hàng và chữ sidebar theo Settings › Appearance › Sidebar icon size, header nhóm, ô search và các capsule
  toolbar do hệ thống vẽ. Board vẽ sidebar nổi — không dựng giả. Lệch x −8 / −16 của nội dung so với board đến từ đây.
- **macOS 15–25**: sidebar và toolbar là bản hệ thống của macOS đó, không vẽ giả kính; cùng vùng, cùng lệnh,
  cùng phím như macOS 26 ([05](05-platform-and-distribution.md) §1).

## 2. Sidebar chuẩn

- Bốn nhóm, tối đa 2 cấp: (không tiêu đề) All Photos · Favorites · Videos · RAW · Recently Added ·
  **Sources** `[+]` · **Collections** `[+]` (On This Day, Albums ›, smart album, Hidden — FS-19) · **Utilities**.
- Utilities: Backup ([FS-22.06](../FS-22-backup/06-mac.md) §5.1, thêm 2026-11-02) · Statistics · Duplicates · Collages · On Server (Places và Trips gỡ khỏi app 2026-10-24; Video Projects gỡ 2026-12-27, §5a).
- Albums luôn có chevron, đóng mặc định; mở ra là danh sách phẳng, không thư mục (D19).
- Đếm có ở Library, Sources, Collections, Duplicates (số nhóm), Collages, On Server;
  Statistics, On This Day, Recently Added không có số.
- Hàng chọn = nền xám, icon accent. Icon hàng luôn amber (D11).
- Chân sidebar: nghỉ thì "Up to date · indexed 2 min ago" (tuổi theo định dạng tương đối của hệ thống — en_US ghi "2 min. ago", dưới 1 phút "just now"; tự cập nhật mỗi phút; chưa index lần nào thì chỉ "Up to date"); đang index thì "Indexing ‹nguồn› 41%" + thanh tiến độ.
- Bốn trạng thái hàng nguồn (gắn ngoài, offline, đang thêm, cần cấp quyền) do FS-19 định nghĩa.
- **Mỗi hàng là một chỗ, không phải một bộ lọc** (2026-11-06): Favorites = ảnh yêu thích, Videos = video, RAW =
  file RAW, một nguồn = ảnh có bản ở nguồn đó, Recently Added = album Recently Added của Photos cộng ảnh thư mục /
  ổ / server được index (đọc lần gần nhất) trong 30 ngày — file sửa rồi đọc lại cũng tính là mới thêm. Filter và search thu hẹp **bên trong** chỗ đó; thanh chip, "N of M"
  (M = cả chỗ) và Reset Filters không đụng tới chỗ. Đếm ở sidebar đọc trên pool GRDB, không bao giờ trên main.
  Filter **giữ nguyên khi đổi chỗ** (như thanh lọc Lightroom; thanh chip luôn nói đang lọc gì). Search chung một
  ô với Advanced Filter: Return thay điều kiện bằng điều search hiểu được, xoá chữ thì bỏ; chữ gõ mà chưa Return
  không theo sang chỗ khác. Chỗ rỗng nói thẳng ("No Videos", "No RAW Photos", "Nothing Added Recently"),
  spinner chỉ khi đang tải. Edit › Search ⌘F từ Backup/server mở All Photos rồi đặt con trỏ vào ô search.
- Hàng chưa có màn riêng (On This Day, Albums, Statistics, Duplicates, Collages, On Server) không
  được hiện cả thư viện dưới tên của nó; tới lượt màn đó trong `docs/design/mac/MAC_LOOP.md` thì thay.

## 3. Toolbar

- Tối đa **3 nhóm capsule** + ô search. Đầu: nút sidebar, ◀ ▶, tiêu đề 15 + dòng phụ 11.
- Cuối: nút inspector (ô cuối của capsule icon ngoài cùng), search, rồi **một** nút nổi bật ở mép phải.
- Nút nổi bật chỉ dành cho lệnh chốt của cửa sổ (Done, Export…, Resize N Photos); không bao giờ là lệnh xoá.
- Nút chữ trên toolbar cao 36. Segmented chỉ chữ hoặc chỉ symbol.
- Nhãn đổi theo hành động: "Show Inspector" / "Hide Inspector", "Show Sidebar" / "Hide Sidebar".
- Dòng phụ: không chọn "54,027 photos · 1,204 videos"; có chọn "6 selected · 214.8 MB";
  đang lọc "212 of 55,231 photos" — lưới và bảng ghi giống nhau.
- **60pt đáy cửa sổ không có gì bấm được**, trừ filmstrip và timeline; thanh đáy chỉ mang chữ trạng thái.

## 4. Cỡ tối thiểu và thu gọn

| Cửa sổ | Tối thiểu | Thu gọn |
|---|---|---|
| Library / cửa sổ chính | **1024×700** | sidebar tự ẩn dưới **1100** rộng (**1280** khi inspector mở); nút sidebar vẫn ở toolbar |
| Culling | như cửa sổ chính, **1024×700** | dưới **1100**: Loupe · Grid và Show ▾ thành icon (lựa chọn đang giữ ở tooltip; icon đặc khi Show ≠ All), Move N Rejected… giữ nguyên chữ |

- Cỡ tối thiểu là **khung cửa sổ** — thanh tiêu đề và toolbar tính vào, như board vẽ cả cửa sổ. Chốt 2026-11-24 (row 24i5): SwiftUI đặt tối thiểu cho *nội dung*, nên code lấy phần
  chrome đo được trên cửa sổ (toolbar 52) trừ ra (`macWindowFrameMinimum`,
  `ShotDexMac/MacCompactLayout.swift`).
- Culling không có nút sidebar của hệ thống ở toolbar (board `MAC_Cull`): trang tự ẩn sidebar,
  nút trái là của trang (Back). Toolbar ở 1024 vì thế vừa hết, không control nào vào ».

- Toolbar Library tràn thì bỏ theo thứ tự: thanh zoom → Share → ô search thu thành nút.
- Sidebar tự ẩn rồi cửa sổ rộng lại qua ngưỡng thì sidebar tự hiện lại — trừ khi người dùng đã tự ẩn nó.
  Chỉ xét khi bề rộng **vượt qua** ngưỡng: người dùng tự hiện lại sidebar trong cửa sổ hẹp thì nó ở đó tới lần vượt
  ngưỡng sau. Trang chiếm cửa sổ (Viewer, Markup, Collage, Resize, Combine, Cull) tự ẩn sidebar riêng; trả cửa sổ về
  thì xét lại bề rộng — sidebar đã hẹp thì trả về ở trạng thái ẩn luôn, không trượt ra rồi vào. Ngưỡng theo inspector
  **của màn đang xem**: sang chỗ không có inspector thì ngưỡng về 1100 và sidebar có thể hiện lại. Hiện/ẩn dùng hoạt
  ảnh cột mặc định của hệ thống. Đo bề rộng **cửa sổ** (không phải view — view rộng thêm một cột trong lúc cột trượt vào).
  Code `MacSidebarAutoHide` (Domain) + `MacRootWindow.applySidebarAutoHide`.
- Mở Markup, Collage, Resize hay Combine Photos **không bao giờ tự nới cửa sổ**; dưới 1100 là bố cục thu gọn ở trên.

## 5. Viewer, Markup và một cửa sổ (D9, D14)

- Return (hoặc nhấp đúp) mở Viewer **trong cửa sổ chính**: sidebar ẩn, ◀ quay về. Esc hoặc ◀ về lưới đúng chỗ
  cuộn và đúng lựa chọn cũ ([FS-02.01b](../FS-02-photo-detail/01b-closing-and-keyboard.md) §1).
- **Một cửa sổ Library, không bao giờ hai** (user 2026-11-23, luật ít cửa sổ): không có Open in New Window ⌥⌘O, không
  File › New Window, không Settings › Open Photos In a New Window — *đã bỏ*. Scene là `Window` (không `WindowGroup`),
  nên thanh tab cũng không có +. Đóng rồi thì **Window › ShotDex** hay bấm icon Dock mở lại đúng cửa sổ đó.
- **Collage, Resize, Combine Photos** mở trong cửa sổ chính: panel trái của công cụ thế chỗ sidebar,
  ◀ hoặc Cancel về nơi đã mở nó.
- **Ít cửa sổ** (user 2026-11-07): chi tiết vào panel phải, danh sách việc vào popover, form vào sheet, một luồng vào một
  trang của cửa sổ chính; cửa sổ riêng chỉ khi bắt buộc (Settings ⌘,). Get Info ⌘I là panel phải của
  Library (FS-18.02 §8). Cửa sổ phụ vẽ nút thu nhỏ/phóng to tắt.
- **Activity** (board `MAC_Activity`, 2026-11-07) gom mọi việc chạy lâu (index, upload, nhập thẻ, xuất, ghép ảnh): một
  **popover 680×520** từ nút **Activity** (đồng hồ vòng) ở đầu toolbar, trước ◀ ▶, có trên mọi màn của cửa sổ; Window ›
  Activity ⌥⌘0 mở nó ở cửa sổ đang trước; Esc hay bấm ra ngoài đóng — đóng không dừng việc nào. Biểu tượng đặc khi có việc
  đang chạy. Không bao giờ là sheet modal, không còn cửa sổ riêng.
  - **Background** (người dùng 2026-11-08: "không có chỗ xem background đang làm gì"): mục đầu popover, một dòng cho
    mỗi việc app tự chạy đang chạy hay đang chờ — Indexing the library (`12,408 of 55,231 photos · about 6 min left`),
    Index waiting for iCloud, Finding places, Reading <nguồn>, **Matching photos with the server (SHA-256)** (dòng §7
    của FS-19.07, cùng dòng ở chân sidebar), Backing up to <thư mục>, Checking which originals are on this Mac,
    Importing from <thẻ>. Tên, dòng tiến độ, thanh 4pt (không thanh khi đang chờ). Không có gì: một dòng "Nothing
    running — the library, checks and backups are up to date." Đọc thẳng trạng thái observable của từng việc, không truy
    vấn trong popover. Code `MacBackgroundJobs`; test `mac-activity-background.json`, `mac-activity.json`.
  - **Chân sidebar Common Photos** (người dùng 2026-11-08: "cứ hiện interrupted, không có cách sửa"): lượt bị ngắt có
    **Resume** (thanh đầy: **Finish** — chỉ còn ghi log và quét lại), nút ✕ **Stop this run** hỏi lại ("Stop this
    run?" · Stop Run · Keep It) và dòng "Interrupted — photos already done stay done." (hoặc lý do Resume không chạy
    được); lượt helper đang chạy ghi **In background**. Test `mac-commonphotos-foot.json` (`-ShotDexInterruptedRun`).
  - Một lượt Common Photos do helper chạy hoặc đã xong trong helper không còn hiện **Interrupted**: khi app không chạy lượt
    đó, trạng thái lấy từ DB, và lượt đang được helper giữ (claim) hiện là đang chạy.
- Không có màn hình thứ hai / Secondary Viewer (D14).

### 5a. Không còn trình sửa ảnh và Video Studio (2026-12-27, AC-299)

- Mac không còn lối nào vào trình sửa ảnh, Video Studio, New Video Project hay Video Projects: không dòng menu, phím, hàng
  sidebar, nút hay cửa sổ nào ([intent](../../_intents/2026-12-26-library-focus.md)). Return trong Viewer không làm gì.
- Ảnh đã sửa vẫn hiện, xuất và Revert như cũ; project video đã lưu bị xoá
  khi app mở lần đầu sau khi cập nhật ([FS-06.01b §5](../FS-06-collections/01b-album-management-and-creations.md#5-creations)).
- Mã và tài liệu của hai phần trên Mac đã xoá 2026-12-27 (`ShotDexMac/Editor`, `ShotDexMac/VideoStudio`, trang Video
  Projects); bản cũ ở tag `before-library-focus-delete`.

### 5b. Thoát app khi còn việc (AC-301)

- ⌘Q khi Save and Export hoặc Resize **đang ghi** hỏi "Photos are still being saved": **Keep Exporting** (mặc định) ở
  lại · **Stop and Quit** dừng, chờ file đang ghi dọn xong rồi thoát. File đã ghi xong thì giữ, file dở bị xoá.
  Collage và Panorama đang ghi cũng hỏi câu này.
- Compress Videos **đang nén** hỏi "Videos are still being compressed": **Keep Going** (mặc định) · **Stop and Quit**. Video
  đã nén xong thì giữ (AC-303).
- Markup còn lớp chưa lưu, upload và Find Common Photos đang chạy vẫn hỏi như trước.

## 6. Toàn màn hình

- ⌃⌘F cho mọi cửa sổ chính. Viewer toàn màn (`MAC_ViewerFullScreen`): góc bo 0, toolbar và sidebar ẩn,
  navigator 216×177 góc trên phải, HUD kính ở đáy hiện khi rê chuột.
- HUD: Previous/Next, tên file, Zoom −/mức/+, sao 1–5, Show Inspector. Không có nút thoát tự vẽ.
- Z bật/tắt Fit ↔ 100%. Esc thoát toàn màn trước; Esc lần hai về lưới.

## 7. Lần mở đầu (D13)

- Không có cửa sổ Onboarding. Thư viện chưa có nguồn → cửa sổ chính hiện trạng thái trống `MAC_EmptyLibrary`.
- Tiêu đề "Welcome to ShotDex", một câu giới thiệu, ba thẻ: **Photos Library** · **Folder or Drive** · **Server**,
  nút **Add Photos Library…** · **Add Folder or Drive…** · **Connect to Server…**.
- Vùng thả 672×84 "or drop a folder here": thư mục, ổ đĩa hay thẻ nhớ từ Finder, hoặc thả lên Sources.
- Sidebar vẫn đủ nhóm, Sources ghi "No sources yet"; dòng phụ toolbar "No photos yet".
- Hộp quyền Photos của macOS chỉ hiện **sau** khi bấm Add Photos Library… — không hỏi lúc khởi động.

## 8. Accent (D11)

- Accent luôn là amber của ShotDex, không theo accent hệ thống. Không có hàng Accent Color trong Settings.
- Trang luôn tối (Markup, Collage, Resize, Combine, Cull) đóng lại thì cửa sổ về đúng giao diện sáng/tối của máy ngay.
- Nút mặc định và highlight menu dùng bản đậm (#A35E0A sáng / #EB9526 tối, chữ trắng / đen); glyph, vòng chọn,
  tiến độ dùng accent thường. Tầng D: highlight menu #EB9526 chữ đen.
- Luật chọn: vòng amber (ô lưới) · nền amber (menu, hàng bảng đang focus) · nền xám (sidebar, bảng không focus) ·
  vòng trắng (filmstrip tầng D) · đỏ = đánh dấu xoá.

## 9. Vùng bấm

- Mac theo chuẩn con trỏ: mọi control bấm được **≥ 20×16**; push button 28; toolbar là viên kính cao 36, nút icon trong viên rộng 34–36, nút chữ cao 36.
- *Chốt 2026-10-04:* đây là ngoại lệ Mac của luật 44×44 ở
  [NF-06](../../04-non-functional-design/NF-06-accessibility-and-localization.md) §1 — *vì không có ngón tay, chỉ con trỏ.*
