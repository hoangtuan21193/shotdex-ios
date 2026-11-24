# FS-21.04 — Tiêu chí nghiệm thu

`FS-21.04` · kịch bản `ShotDexUITests/scripts/fs21-*.json` (chưa có, trừ `fs21-onboarding*`) · cập nhật 2026-10-04 · đối chiếu 2026-11-23

Đối chiếu 2026-11-23: AC cũ giữ số; AC đã đổi ghi *(đối chiếu 11-23)*; AC-61…74 mới cho những gì ship sau 10-04, khối M
và FS-03.17a. AC có `blocked-ask` chờ người dùng ([INTENTS_LOOP](../../_plans/INTENTS_LOOP.md) row 21).

Máy: iPad Pro 13" iOS 26.5 (mặc định) và iOS 18.6 khi AC ghi. Thư viện mẫu 55,231 mục (54,027 ảnh + 1,204 video),
album "Iceland 2026" 212 ảnh, smart album "Night ISO 3200+" 2,411 ảnh; ảnh test không có mặt người.
Ảnh chụp bằng `Tools/sim-shot` (bắt buộc sau bước xoay). iPhone: iPhone 17 iOS 26.5 khi AC ghi.

## 1. Khung, sidebar, toolbar

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | ngang 1376×1032, thư viện mẫu | mở app | không tab bar; sidebar x 8–328 (320), mỗi hàng cao 44; toolbar từ y 24 cao 44; 4 nhóm: 5 hàng Library, Sources, Collections, 7 hàng Utilities theo thứ tự On This iPad · Statistics · Duplicates · Event Albums · Collages · Video Projects · On Server *(đối chiếu 11-23: board `Main` vẽ 7, không 8)* | ⚠️ một phần 2026-11-24 (row 22a) — không tab bar, 4 nhóm, Library 5 hàng, Utilities 7 hàng đúng thứ tự (`SidebarItemTests.groupsAndRows` + dump `build/intents-loop/row22a/pinned-light/1-main.json`); sidebar rộng ~320 ✅; hàng đo 47–49 trước khi sửa inset → chụp lại sau sửa; chưa đo ở 1376 ngang (sim không xoay, ảnh pinned ép bằng `-ShotDexShellLayout pinnedSidebar` ở dọc) |
| AC-2 | như AC-1, đang ở All Photos | chạm hàng Statistics | nội dung là Statistics, không có Back; sidebar không đổi, hàng Statistics mang trạng thái chọn | ⚠️ một phần 2026-11-24 — chạm Statistics → nội dung Statistics, không Back (`pinned-light/3-statistics.png`); trạng thái chọn = nền xám + trait isSelected; chưa dump trait |
| AC-3 | như AC-1 | chạm Hide Sidebar | sidebar biến mất, mép trái nội dung ≤ 16pt, toolbar có Show Sidebar; chạm nó → sidebar về x 8–328 | ⚠️ một phần 2026-11-24 — Hide Sidebar (trái đầu sidebar) ẩn, Show Sidebar đầu toolbar màn gốc của nội dung trả lại (màn đẩy từ trang Utilities chưa có — Back về gốc; ghi ở row 22a); ⌃⌘S một phím cho cửa sổ; ảnh `pinned-*/6-hidden.png`; chưa đo mép trái ≤ 16 |
| AC-4 | Library, mật độ mặc định, inspector đóng, lưới 7 cột | chạm Show Inspector | inspector rộng 360 ±1 bám mép phải (x 1016); lưới nằm trọn trong x 344–1000, 6 cột; đóng lại → 7 cột | ⚠️ một phần 2026-11-24 — `.shellInspector`: cột 360 khi ghim (đo x 672 trong khung 1032 → 360 ✅, `pinned-light/2-selected.png`), sheet ở 700–1099 (`overlay-light/4-inspector-sheet.png` — form sheet giữa màn, không phải sheet đáy 576: iPad regular không có sheet đáy); số cột 7↔6 là task 30 (row 22d) |
| AC-5 | Library | dump toolbar | ≤ 3 cụm + ô search + đúng 1 nút nổi bật (Select); mọi nút ≥ 44×44; mọi nút chỉ có icon mang nhãn khác rỗng | ⚠️ chưa có |
| AC-6 | sidebar có Add Source, New Album, Show Albums, Eject | dump | khung chạm mỗi nút ≥ 44×44 dù glyph vẽ 32/28 | ⚠️ chưa có |
| AC-7 | Library cuộn tới ảnh thứ 600 | mở ảnh đó, chạm Back | về lưới, ô ảnh 600 thấy trọn, sidebar hiện lại như lúc mở | ⚠️ chưa có (`fs21-viewer.json`) |

## 2. Chọn nhiều, menu, bàn phím, con trỏ

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-8 | Library, 0 ảnh chọn | chạm Select rồi chạm 5 ô | dòng phụ "5 selected · …"; toolbar có Compare · Edit · Share · ⋯ · Delete · Done, không còn Select; inspector mở, tiêu đề "5 Photos"; ⋯ có Keep on This iPad… *(đối chiếu 11-23)* | ⚠️ chưa có — `design-parity` `IP_LibrarySelect` |
| AC-9 | đang chọn 5 ảnh | chạm Done | 0 ô chọn; toolbar về như AC-5; inspector về trạng thái trước Select | ⚠️ chưa có |
| AC-10 | Library, không ở chế độ chọn | nhấn giữ một ô 0,6 s | menu ngữ cảnh mở, không vào chế độ chọn, menu không có cột phím tắt | ✅ iPad 13" 26.5 `fs21-route-locks.json` (row 22b2): nhấn giữ 0,6 s → menu ngữ cảnh hệ thống (Favorite · Rating ▸ · Flag ▸ · Share · Add to Collection · Duplicate · Adjust Date & Time… · Adjust Location… · Hide · Delete), không cột phím tắt, `Select photos` vẫn trên toolbar (không vào chọn) — `build/intents-loop/row22b2/route-locks/b10-context-menu.png` + dump |
| AC-11 | chọn 5 ảnh | mở ⋯ | các dòng đúng thứ tự FS-01.06 §3 + Select All · Favorite · Adjust Date & Time… · Adjust Location… (Q2: giữ "&", thêm "…"); Hide ở nhóm cuối | ⚠️ một phần (row 22b, 2026-11-24): nhãn + thứ tự khối Photos khoá bằng `SelectionMenuOrderTests` (`PhotoCommand.selectionLibraryMenu`); dump ⋯ 2 ảnh có "Adjust Date & Time…", "Adjust Location…" sau Select All · Favorite · Rating · Flag — iPhone 17 26.5 `build/intents-loop/row22b/iphone/01b-selection-menu-end.json`, iPad 13 26.5 dọc `build/intents-loop/row22b/ipad/01-selection-menu.json`; 5 ảnh chưa chụp (thư viện sim chủ yếu video) |
| AC-12 | bàn phím ngoài, Library | bấm ⌘F | ô search trên toolbar có con trỏ, bàn phím ảo không hiện | ⚠️ một phần — iPad 13" 26.5 (`-ShotDexShellLayout pinnedSidebar`), `fs21-frame-search.json` bước `key f` cmd → dump `c12-cmd-f`: ô `Search your library…` trên toolbar (x 1082, rộng 280, cao 44), con trỏ trong ô; ảnh `build/intents-loop/row22c/c12-cmdf-empty-prefix-light.png`. Bàn phím ảo hiện trên sim vì sim không gắn bàn phím cứng — chưa đo được vế "bàn phím ảo không hiện" (row 22c) |
| AC-13 | bàn phím ngoài, sidebar hiện | bấm ⌃⌘S hai lần | lần 1 sidebar ẩn, lần 2 hiện lại | ✅ `fs21-route-locks.json` (row 22b2): ⌃⌘S lần 1 → dump `13a` có `Show Sidebar`, không hàng sidebar; lần 2 → `13b` có `Hide Sidebar` + mọi hàng. `build/intents-loop/row22b2/route-locks/13a-sidebar-hidden.png`, `13b-sidebar-shown.png` |
| AC-14 | bàn phím ngoài, chọn 1 ảnh 2★ | bấm 4 | ô và inspector ghi 4★ trong ≤ 1 s (FS-01.12) | ⚠️ một phần (row 22b2) — ô: chọn 1 ảnh 2★, phím `4` → ô ghi ★4 trong ≤ 1 s (`build/intents-loop/row22b2/key-rating/b14b-four-stars.png`); vế inspector chờ inspector chọn đầy đủ (task 32, row 22d) |
| AC-15 | bàn phím ngoài | giữ ⌘ 1 s | bảng phím tắt hệ thống có 8 menu ShotDex · File · Edit · View · Image · Go · Window · Help, phím khớp `IP_MenuBar` | ⚠️ một phần (row 22c2) — `ShellCommands` (`.commands`), `CommandCatalogTests.menuBarMatchesBoard` xanh; phím chạy trên iPad 26.5 (`fs21-menu-bar.json`: ⌥⌘2, ⌃⌘S, ⌥⌘C, ⌥⌘6, ⌘F); ảnh bảng ⌘ là UI hệ thống ngoài cây app — kiểm tay; nhiều hàng còn pending theo task |
| AC-16 | trackpad | chuột phải một ô | menu có đúng tập dòng như AC-10 | ⚠️ chưa có — kiểm tay (sim không có chuột phải); cùng builder `PhotoTileContextMenu` với AC-10 |

## 3. Kéo-thả lên sidebar

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-17 | ảnh A không thuộc "Iceland 2026" (212) | kéo A, thả lên hàng Iceland 2026 | hàng sáng nền khi A lướt qua; sau thả số đếm 213; mở album có A | ⚠️ chưa có — `Tools/ui-drive` chưa có bước kéo-thả |
| AC-18 | "Iceland 2026" 212 ảnh, đang chọn 3 ảnh ngoài album | kéo một trong ba, thả lên Iceland 2026 | số đếm 215; cả 3 ảnh trong album | ⚠️ chưa có — như AC-17 |
| AC-19 | ảnh A | kéo A lướt qua hàng "Night ISO 3200+" và Statistics rồi thả | hai hàng không sáng; số 2,411 giữ nguyên; A không đổi | ⚠️ chưa có — như AC-17 |

## 4. Bề rộng cửa sổ và xoay

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-20 | app ở Split View 1/3 (compact) | mở app | bố cục iPhone: tab bar Library · Collections · Utilities + Search, không sidebar, không inspector *(đối chiếu 11-23)* | ⚠️ một phần 2026-11-24 — hàm chọn: `ShellLayoutTests.splitViewThirdIsPhone` ✅; Split View thật chưa kiểm tay |
| AC-21 | bề rộng 699 · 700 · 1099 · 1100 | gọi hàm chọn bố cục | 699 → bố cục iPhone; 700 → sidebar phủ, inspector sheet; 1099 → sidebar phủ; 1100 → sidebar ghim, inspector cột | ✅ 2026-11-24 (row 22a) — `ShellLayoutTests.marksAt700And1100` (`Domain/Shell/ShellLayout.swift`) |
| AC-21b | cửa sổ 1376×1032 · 1210×834 · 1032×1376 · 834×1210 · 688×1032 | gọi hàm chọn bố cục | ghim · ghim · phủ · phủ · bố cục iPhone; chiều cao không đổi kết quả | ✅ 2026-11-24 (row 22a) — `ShellLayoutTests.realWindows` (5 cỡ, chỉ bề rộng) + `phonesNeverGetTheFrame` (Duo 951 idiom phone) |
| AC-22 | Stage Manager ~1200pt, đang ở Statistics | thu cửa sổ về 650pt | bố cục iPhone, tab Statistics đang mở, cùng chỗ cuộn | ⚠️ chưa có — driver không đổi cỡ cửa sổ |
| AC-23 | Library ngang, chọn 5 ảnh, inspector mở | xoay sang dọc | inspector thành sheet dưới có Done, vẫn "5 Photos", 5 ô vẫn chọn; sidebar ẩn | ⚠️ chưa có — `Tools/ui-drive` + burst `Tools/sim-shot` |
| AC-24 | như AC-23 sau khi xoay | xoay về ngang | sheet đóng, cột 360 mở lại, cùng lựa chọn | ⚠️ chưa có — như AC-23 |
| AC-25 | dọc 1032×1376 | chạm Show Sidebar, rồi chạm vào lưới | sidebar phủ 320 có nền mờ sau, lưới không dịch; chạm lưới → sidebar đóng, không mở ảnh nào | ⚠️ chưa có |
| AC-26 | Viewer ngang, inspector mở | xoay sang dọc | Info là sheet dưới cao 576 có Done, cùng ảnh (thay số của FS-02.03b AC-7) | ⚠️ chưa có — `IPP16_InfoKeywords` |

## 5. iOS trước 26 và truy cập

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-27 | iOS 18.6 ngang | mở app, dump sidebar + toolbar | không tab bar; tập nhãn nút và hàng **bằng** dump AC-1 trên 26.5 | ⚠️ blocked-device — không có sim iPad 18.6 (row 22c task 21) |
| AC-27b | iOS 18.6 ngang 1376×1032 | mở app, dump + `Tools/sim-shot` | sidebar là sidebar hệ thống: x 0, rộng 320 ±1, cao bằng cửa sổ (không lề 8, không bo 22); nav bar thường cao 44 không viên kính; mỗi hàng 44 | ⚠️ chưa có — `ios26-parity` + ảnh |
| AC-28 | iOS 18.6, chọn 3 ảnh | mở ⋯ | cùng dòng, cùng thứ tự như 26.5 | ⚠️ blocked-device — không có sim iPad 18.6, không được tạo (row 22b2) |
| AC-29 | VoiceOver bật, ngang | quét sidebar | mỗi hàng đọc "tên, số đếm"; hàng đang chọn đọc trạng thái chọn; Albums đọc thu gọn/mở rộng; Eject T7 RAW Archive là phần tử riêng | ⚠️ chưa có — dump nhãn + kiểm tay |
| AC-30 | ổ T7 RAW Archive rút ra, VoiceOver bật | focus hàng T7 | đọc thêm "offline" | ⚠️ chưa có |
| AC-31 | cỡ chữ Accessibility 3 | mở Library | không nhãn sidebar nào cắt "…"; hàng cao theo chữ, ≥ 44; sidebar vẫn 320 | ⚠️ chưa có |
| AC-32 | cỡ chữ Accessibility 3 | mở Viewer, inspector mở | nhãn và giá trị xuống dòng, không chồng, không tràn 360 | ⚠️ chưa có |

## 6. Từng màn

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-33 | Editor ngang, 1 ảnh RAF | mở editor | toolbar có Adjust · Crop · Mask · Heal · Markup và Save cuối phải; inspector 360; không băng đĩa nổi | ⚠️ chưa có — `design-parity` `IP1_Edit` |
| AC-34 | Editor ngang, Exposure +0,65 | chạm Save | sheet Save Edit rộng 600 giữa màn có Save Changes · Save Copy; chưa chọn thì ảnh gốc không đổi | ⚠️ chưa có — `IP12_Save` |
| AC-35 | Editor dọc | mở editor | inspector vẫn là cột bên phải, không sheet; PASS `IPP1_Edit` | ⚠️ một phần (row 22b): `EditorPanelLayoutTests.portraitIPadsKeepTheColumn` (1032×1376, 834×1210 → cột); `design-parity IPP1_Edit` chưa chạy |
| AC-36 | Settings, chế độ sáng và tối | chạm gear | Settings chiếm cửa sổ, sidebar 320 có Done; ảnh 0 pixel amber; công tắc bật màu xanh hệ thống | ✅ (row 22b2, sửa trong cùng lượt) iPad 26.5: Settings nút chữ xanh hệ thống, công tắc xanh lá hệ thống, **0 pixel amber** ở bản sáng (`build/intents-loop/row22b2/settings-light/36-settings.png`, đếm bằng script CoreGraphics; trước khi sửa 10.201 px) + bản tối `settings-dark/36-settings.png`. Nguyên nhân cũ: `.tint(AppAccent)` ở gốc + `UIWindow.appearance().tintColor`; `settingsSheet` giờ đặt `.tint(.systemBlue)` + `SystemSwitchToggleStyle`. `design-parity IP_Settings` từng phần tử chưa chạy (board còn thẻ Your library — task 54) |
| AC-37 | Settings mở từ hàng Duplicates | chạm Done | về Duplicates, cùng chỗ cuộn | ⚠️ chưa có (route cũ của plan đi qua Trips — Trips đã gỡ 10-24, route đi qua Duplicates) |
| AC-38 | danh sách lệnh ⋯ chọn nhiều, menu ngữ cảnh ô, ⋯ Viewer, menu bar | dựng cho bố cục iPad và iPhone | hai bên cùng một tập, **không ngoại lệ** (luật ít cửa sổ 2026-11-23: bỏ New Window và Activity) | ✅ row 22c2 — `CommandCatalog` (Domain) dựng ba danh sách, không tham số bố cục; `CommandCatalogTests.iPadAndPhoneShareEveryCommand` + `viewsDrawEveryCatalogRow` xanh (iPhone 17 26.5); dump iPhone tile menu + ⋯ chọn (`row22c2/iphone/p38a`, `p38b`) đúng thứ tự catalog |
| AC-39 | Resize 8 ảnh, Delete Originals tắt | gạt Delete Originals | nút toolbar đổi ngay "Resize 8 Photos" → "Resize 8 Photos and Delete Originals", thấy không cuộn | ⚠️ chưa có — `IP_Compress` |
| AC-40 | Xuất collage ngang | mở Export | Share… và Save to Photos trên toolbar; không nút nào ghim đáy; inspector 360 | ⚠️ chưa có — `IP_CollageExport` |
| AC-41 | Advanced Search có nháp 1 điều kiện | chạm ngoài form sheet | sheet vẫn mở, hiện Discard Changes? | ⚠️ một phần (row 22c) — `AdvancedSearchDraft` (`AdvancedSearchDraftTests` 5 xanh: dòng trống không là nháp, 1 điều kiện là nháp, sửa rồi trả lại không là nháp, đổi Match là nháp); iPad 26.5: chạm ra ngoài / vuốt xuống khi có nháp **không đóng** sheet (`build/intents-loop/row22c/advanced-light/c41c-tap-outside.png`, `discard-light/c41e-swipe.png`), Cancel có nháp → alert Discard Changes? · Keep Editing · Discard (`discard-light/c41d-cancel.png` + dump). Chưa đạt: alert **không** hiện ngay khi chạm ngoài/vuốt — `presentationControllerDidAttemptToDismiss` không tới proxy delegate (đo bằng log: proxy là delegate của `_UIFormSheetPresentationController`, không có lần gọi) — row 22c3 · row 22c3: vuốt xuống khi có nháp → alert Discard · Keep Editing, sheet vẫn mở (`row22c3/search-light/s41a-swipe-discard`); chạm ngoài riêng chưa chụp |
| AC-42 | cài mới, quyền Photos chưa hỏi | chạm Continue; rồi Add Photos Library; chọn Limited | sau Continue: thư viện trống 3 thẻ, chưa có hộp quyền; sau Add: hộp quyền; sau Limited: banner Limited Access + Manage | ✅ 2026-11-13 — `EmptyLibraryView.swift`, `OnboardingScreen.swift`; Duo inner + iPhone 26.5 + iPad: Continue không hỏi quyền, 3 thẻ, hộp quyền chỉ khi Add Photos Library (`ShotDexUITests/scripts/fs21-onboarding*.json`); nhánh Limited dùng banner sẵn có, chưa chụp lại |
| AC-43 | Statistics ngang, 7 biểu đồ | mở | 3 cột rộng 328 ±1; Insights rộng 1016 | ⚠️ một phần (row 22b): `StatisticsLayoutTests.threeColumnsAt1016` (nội dung 1048 → 3 cột 328, Insights 1016; sửa lề đôi: 1008–1023 từng chia 3 thẻ 315); dump `IP_Statistics` chưa — sim iPad không còn biểu đồ nào và không xoay ngang |

## 7. Từ các quyết định 2026-10-04

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-44 | trackpad, Library, chưa ở chế độ chọn | ⌘-chạm ô thứ 3; làm lại với ⇧-chạm | vào chế độ chọn, đúng 1 ô chọn, dòng phụ "1 selected · …", toolbar có Done; ảnh không mở | ❌ như dự kiến — driver `modifierTap` ⌘-chạm chạy được nhưng app mở Viewer (`build/intents-loop/row22b2/route-locks/b44-cmd-tap.png`); ⌘/⇧-chạm là task 35 (row 22d) |
| AC-45 | trackpad, đang chọn ô 3 | ⇧-chạm ô 10; rồi ⌘-chạm ô 5 | sau ⇧: 8 ô 3…10 chọn; sau ⌘: 7 ô, ô 5 bỏ | ❌ — như AC-44, task 35 (row 22d) |
| AC-46 | bàn phím ngoài, Viewer ngang, inspector mở | bấm I; I; ⌥⌘I; ⌘I | inspector đóng; mở; đóng; form sheet Get Info 700×640 mở, inspector không đổi | ⚠️ chưa có — driver có `key` cmd/option (plan §2) · **blocked-ask**: Get Info sheet hay panel (01 §7) |
| AC-47 | dọc 1032×1376, sidebar ẩn, index đang chạy | nhìn toolbar Library; mở sidebar | dòng phụ là tiến độ index (BD-03.04), không phải "54,027 photos · …"; sidebar mở → dòng phụ về số đếm, tiến độ ở chân sidebar | ⚠️ một phần 2026-11-24 — luật `ToolbarSubtitleTests.hiddenSidebarShowsProgress/shownSidebarKeepsTheCount` ✅ (`Domain/Shell/ToolbarSubtitle.swift`); chưa dump dòng phụ lúc index chạy |
| AC-48 | ngang, index đang chạy | chạm Hide Sidebar; chờ index xong | dòng phụ hiện tiến độ; xong → về "54,027 photos · 1,204 videos" trong ≤ 2 s | ⚠️ một phần 2026-11-24 — `ToolbarSubtitleTests.finishedRunShowsTheCount` ✅; chưa đo ≤ 2 s trên máy |
| AC-49 | Library ngang, mật độ mặc định, inspector đóng | pinch mở rộng một nấc; mở inspector; đóng mở lại app | số cột < 7; mở inspector → ít cột hơn nữa; sau khi mở lại cùng mật độ, cùng số cột | ⚠️ chưa có — `Tools/ui-drive` pinch + dump |
| AC-50 | Library ngang, sắp theo ngày | dump lưới | có đầu nhóm "Monday, September 28 · Kyoto · 48 photos"; cùng thư viện trên iPhone 17: 0 đầu nhóm | ⚠️ chưa có — `design-parity` `Main` |
| AC-51 | 8 câu Recents | chạm ô search trống | Recents (dạng theo trả lời blocked-ask: hàng trong danh sách thả rộng 400 ±1 + Clear Recent Searches, **hoặc** 6 thẻ 150–200pt như 03b AC-16) rồi In Your Library ≤ 7 dòng có số (03c AC-12) | ✅ (Recents = hàng 6 thẻ, người dùng 11-23) iPad 26.5: tìm D90 → mở kết quả → mở lại app → ⌘F: thẻ `“D90”` trong hàng Recents phủ trên lưới + danh sách thả In Your Library 7 dòng có ảnh (`Test Cam, D90, 16.0-35.0 mm F4.0, iPhone X…, Iceland, Ireland, 2026`) — `build/intents-loop/row22c/advanced-light/c51-recents.png` + dump; `FrameSearchRecentsTests` (6 thẻ ở 1016, 150–200pt, không tràn ở 656/700). Chưa chụp: đủ 6 thẻ (thư viện sim có 1 câu gần đây), nhãn tiêu đề "In Your Library" không hiện trong danh sách thả của hệ thống |
| AC-52 | chế độ sáng, iPad và iPhone 17 | mở Viewer, mở inspector / Info | nền vùng ảnh và inspector sáng (độ sáng điểm nền > 0,9); chế độ tối → nền tối | ⚠️ một phần — nền Viewer đã theo sáng/tối (FS-02 §8 AC-7 ✅ iPad sáng + tối, AC-2 iPhone); inspector khung FS-21 chưa có |
| AC-53 | iPhone 17 và iPad | mở Settings | mục đầu tên "Sources"; 0 hàng tên "Photo Library" trong cây Settings; pane không có thẻ Your library | ⚠️ một phần — tên "Sources" đã có (`SettingsSection.swift:34`), thẻ Your library còn (`SettingsScreen.swift:728`); chưa dump |
| AC-54 | iPhone 17, editor 1 ảnh | dump dải công cụ | có "Adjust", "Crop"; 0 nhãn "Edit", "Transform"; panel không đổi (Q5: 264 như code) | ⚠️ một phần (row 22b): `EditorToolTitleTests`, `EditorPanelLayoutTests.sixToolsCoverEveryGroup`; dump iPhone 17 26.5 `build/intents-loop/row22b/iphone2/05-editor-tools.json` (Presets · Adjust · Crop · Mask · Heal · Markup, 0 "Edit"/"Transform" trên thanh), `06-crop-session.png` (✕ Crop ✓); index VoiceOver "Adjust groups"/"Crop groups"; panel 264 không đổi (Q5); `design-parity` canvas iPhone chưa chạy |
| AC-55 | iPhone 17 | mở ⋯ Library; mở ⋯ Viewer | Library có Grid / List và Go to Date…; Viewer có Rotate Counterclockwise, Rotate Clockwise, Print… | ⚠️ chưa có — dump menu |
| AC-56 | iPhone 17, Duplicates nhóm 3 ảnh; Statistics thẻ donut | xem thanh nhóm; chạm Donut · Bars trên thẻ | nhóm có pill "Keep All" (Q6: chữ "Keep All 3 Photos"); thẻ vẽ cột, còn sau khi mở lại app *(đối chiếu 11-23: pill thay ⋯ nhóm theo Q6; công tắc trên thẻ thay ⋯ thẻ)* | ⚠️ một phần (row 22b): pill "Keep All N Photos" (iPhone 17 `build/intents-loop/row22b/iphone2/02-duplicates.png`, nhóm 2 ảnh; công tắc All Keep/All Trash chỉ còn icon khi chữ không vừa); Columns · Line trên thẻ biểu đồ theo thời gian (`ChartKindSwitchTests.chartsOverTimeSwitchBetweenColumnsAndLine`, lưu qua `ChartStore`: `aSwitchedLookSurvivesTheStore`; ảnh `build/intents-loop/row22b/iphone/04-stats-columns.png`); chưa: mở lại app trên sim, Duo |
| AC-57 | Collage ngang, 6 ảnh, 4 ô | mở; giữ Before and After 1 s; mở ⋯ | panel trái có 2 ảnh chưa đặt; khi giữ thấy bản gốc, thả về; ⋯ có Discard. 0 ảnh chưa đặt → không panel trái | ⚠️ chưa có — `design-parity` `IP_Collage` |
| AC-58 | Resize 8 ảnh, dọc 1032×1376 | mở | inspector là cột 360 ±1 bên phải, không sheet; "Resize 8 Photos" trên toolbar | ⚠️ chưa có — `IPP23_Compress` (chưa vẽ) |
| AC-59 | dọc 1032×1376, Editor và Viewer | dump toolbar | mọi nút toolbar ≥ 44×44 | ⚠️ chưa có — `design-parity` `IPP1_Edit` |
| AC-60 | cài mới, iPad và iPhone 17 | mở app | thẻ chào có "Your photos stay where they are"; iPad: Continue rộng 320 ±1, cao 50 | ✅ 2026-11-13 — iPad dump: Continue 320 rộng; cao 48→50 (padding 7) sau lần đo, chưa đo lại |

## 8. Đối chiếu 2026-11-23 — màn ship sau 10-04, khối M, FS-03.17a

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-61 | ngang, sidebar ghim | chạm tiêu đề nhóm Utilities; rồi chạm hàng Event Albums | trang Utilities trong vùng nội dung: card Statistics trải 1016 trên cùng, 3 cột Library · Create · Elsewhere cùng hàng như tab Utilities iPhone; chạm hàng sidebar → Event Albums, **không** Back; mở Event Albums từ trang Utilities → có Back | ⚠️ một phần 2026-11-24 — 7 hàng Utilities ✅; chạm tiêu đề nhóm → trang Utilities trong nội dung (`pinned-light/4-utilities.png`); mở Duplicates từ trang → có Back (`5-utilities-push.png`); hàng sidebar → không Back; `design-parity IP_Utilities` chưa chạy |
| AC-62 | Viewer trong khung, inspector mở | chạm 1 lần giữa ảnh; chạm lại | sau ≤ 0,4 s không còn toolbar, filmstrip, inspector; nền đen; chạm lại → cả ba về, inspector mở như trước (FS-02 §8 AC-1/2 trong khung) | ⚠️ chưa có — `fs21-viewer.json` + `sim-shot` |
| AC-63 | Viewer mở từ ô thứ 30, lật tới ảnh 40 | vuốt xuống quá 140pt; làm lại bằng Back | viewer đóng, lưới cuộn để ô 40 thấy trọn, ảnh thu về ô 40; sidebar hiện lại như lúc mở (FS-02 §8 AC-9, AC-18 trong khung) | ⚠️ chưa có |
| AC-64 | Library ngang, thư viện mẫu | ⌘F, gõ `canon` | danh sách thả dưới ô ≤ 8 dòng (≤ 5 khi đã có kết quả) có số ảnh; vùng nội dung thành lưới kết quả với `Photos · N` ≤ 0,15 s sau phím cuối; chọn dòng Canon → viên trong ô; 0 nút Open in Library (03c AC-23 trong khung) | ✅ (thư viện mẫu không có Canon — đo bằng `iso` và `D90`) iPad 26.5: gõ `iso` → danh sách thả 4 dòng có số (ISO 200/400/16/50), vùng nội dung `Photos · 36` + lưới kết quả; gõ `D90` → 1 dòng, `Photos · 9`; không có Open in Library; Filter và Select mờ khi kết quả hiện — `build/intents-loop/row22c/c64-typed-iso-light.png`, `search-light/c64-typed.png` + dump. Chưa đo: thời gian ≤ 0,15 s (debounce 150 ms của `SearchSession`, AC-11 03c) |
| AC-65 | chọn 3 ảnh | chạm Compare; đánh dấu Delete 1 ảnh; chạm Delete 1 | màn A/B (`IP_Compare`) có Keep / Delete từng ảnh và Delete 1 trên thanh trên; ảnh vào Recently Deleted; Viewer không có phần tử nào tên 2-Up, Survey, Single | ⚠️ chưa có — dump (màn A/B đã có trên iPad: `PhotoCompareScreen`) |
| AC-66 | Settings ngang | dump cột mục | đúng 10 mục theo thứ tự Sources · Display · Playback · AI · People and Pets · Camera Database · Sharing and Export · Widgets · Notifications · Support; AI mở pane `IP_SettingsAI` | ⚠️ chưa có — `design-parity` `IP_Settings`, `IP_SettingsAI` |
| AC-67 | Event Albums từ hàng sidebar, thư viện có sự kiện | mở | cột cài đặt 420 trái, xem trước phải có tiêu đề `N Albums`, trong vùng nội dung 1016; khớp `IP_EventAlbums` ≤ 2pt | ⚠️ chưa có — FS-25 AC-24 phần iPad đo lại trong khung |
| AC-68 | chọn 4 ảnh trên server | ⋯ › Keep on This iPad…; chọn Viewing Copies; mở hàng On This iPad | form sheet `IP_KeepOnIPad`; sau đó trang On This iPad trong vùng nội dung có 4 mục đang tải (`IP_OnThisIPad`) | ⚠️ chưa có |
| AC-69 | chọn 5 video | Compress Videos; chạm Compress; chờ xong | sidebar ẩn (tầng D), inspector cài đặt + Compress trên toolbar; lúc chạy một cột ≤ 760 giữa có Stop ở mép phải toolbar; xong: Done mép phải, hero "Saved X" (FS-24 wide) | ⚠️ chưa có — `design-parity` `IP_VideoCompress*` (màn đã có, FS-24 AC-24.11/12 ✅) |
| AC-70 | Utilities › Backup | mở; New Backup… | trang Backup trong vùng nội dung có Back về Utilities, sidebar giữ nguyên; New Backup là form sheet ≤ 700×640 (`IP_BackupNew`) | ⚠️ chưa có — `design-parity` `IP_Backup*` |
| AC-71 | Video Studio iPad ngang + dọc (khối M) | mở dự án mẫu; chọn clip 2; xoay | `design-parity` ≤ 2pt trên IL1–IL5, IP1–IP3, IP_Export; xoay giữ clip đang chọn (FS-12.03 AC-9, AC-10); sidebar app ẩn khi vào, Back về Video Projects | ⚠️ một phần — M1–M12 code + test hình học (`VideoStudioDeskGeometryTests`, `64b592f6`…`1a7d45fa`); parity (task 18 plan VS) chưa chạy |
| AC-72 | Editor ngang và dọc | dump toolbar | lệnh cuối trước Save là Compare (◧); phím `B` bật/tắt chia đôi; Revert/Recall mờ khi không có gì, không biến mất; có/không `⋯` theo trả lời blocked-ask | ⚠️ chưa có — **blocked-ask** (`⋯`) |
| AC-73 | iPad ngang | mở editor 1 ảnh | 0 phần tử của FS-03.17a: không cột 280, không băng đĩa nổi, không dải 6 công cụ ở chân cột (thay AC của 17a) | ⚠️ chưa có — `design-parity` `IP1_Edit` |
| AC-74 | Utilities › Duplicates trên iPad ngang | mở | một hàng Back · Duplicates · lọc Exact · Similar · Burst rộng 340 ±1 ở giữa · ⇅ ↻; 0 dải trạng thái, 0 chữ "Checked"; mở từ hàng sidebar thì không Back (FS-06.06 màn rộng trong khung) | ⚠️ chưa có — `design-parity` `IP_Duplicates` |

**Chưa chứng minh được:** AC-1…AC-74 (kể cả AC-21b, AC-27b) trừ AC-42, AC-60 (✅) và phần ghi "một phần" ở AC-52,
AC-53, AC-56, AC-71. AC-12…AC-16, AC-17…AC-19, AC-20, AC-22, AC-44…AC-46 cần năng lực driver chưa có (ctrl, phím bổ
trợ khi chạm, pinch, Split View, đổi cỡ cửa sổ) hoặc kiểm tay. Chờ người dùng: AC-38, AC-46, AC-51, AC-72.
