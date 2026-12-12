# FS-01.09 — Ghép nhiều ảnh: menu Combine Photos

`FS-01.09` · `ShotDexKit/Render/PhotoStackRenderer.swift` · `PhotoStackScreen` · `SelectionBarViews`
· cập nhật 2026-09-23 · nguồn [intent](../../_intents/2026-09-23-combine-photos-purpose-menu.md)

**Một câu:** chọn ≥ 2 ảnh → ⋯ → **Combine Photos ▸** → **Focus Stack**, **Panorama**, **HDR** hoặc **Stack Exposures**
→ một màn cho việc đó.

> Trạng thái: **đã build** (2026-09-23, plan [fs-01-09-combine-menu](../../_plans/2026-09-23-fs-01-09-combine-menu.md));
> bằng chứng từng AC ở §5.

## 1. Quy tắc

- Menu con **một cấp, bốn dòng**, thứ tự cố định: **Focus Stack · Panorama · HDR · Stack Exposures**
  (HDR thêm 2026-10-01, [FS-01.11](11-hdr-merge.md); chưa build). Tên dòng là việc
  người chụp làm; không tên phép toán nào (`Average`, `Lighten`, `Darken`) nằm trong menu.
- **Stack Exposures** gom ba cách ghép cùng một kiểu chụp — nhiều lần bấm một khung cảnh, máy đứng yên — vào
  **một màn có bộ chọn** `Average · Lighten · Darken`, để thử cả ba trên cùng chuỗi mà không phải chọn lại ảnh.
- **Focus Stack** và **Panorama** là màn một việc, không có bộ chọn.
- Đổi chỗ không đổi ảnh: cùng khung vào thì ra **đúng từng pixel** như mode tương ứng trước đây.
- Renderer là **actor trong ShotDexKit** vì nó là render thuần. **Ghép lũy tiến** ở mọi việc → bộ nhớ phẳng
  theo số frame. Preview dựng ở 1600pt và dùng lại cho mọi lần đổi mode; chỉ khi Save mới nạp full-res.

## 2. Menu con và bộ chọn

| # | Dòng | Làm gì | Bên dưới | Câu giải thích trong màn |
|---|---|---|---|---|
| 1 | **Focus Stack** | lấy nét toàn cảnh — macro, phong cảnh gần-xa | điểm nét nhất (§4) | Keeps the sharpest part of every frame, for depth of field no single shot can reach. |
| 2 | **Panorama** | nối khung cạnh nhau | [FS-14](../FS-14-panorama/README.md) | (màn riêng của FS-14) |
| 3 | **HDR** | ghép loạt bù trừ sáng thành một ảnh | [FS-01.11](11-hdr-merge.md) | Merges a bracketed series into one photo that keeps the highlights and the shadows. |
| 4 | **Stack Exposures** | ghép nhiều lần bấm một khung cảnh | bộ chọn bên dưới | theo mode đang chọn |

Ngoài menu con của thanh chọn, bốn dòng này cũng nằm cuối nhóm **Create** của tab Utilities (2026-10-24,
[FS-06 §5b](../FS-06-collections/01-tabs-tokens-and-album-management.md)), để bắt đầu ghép mà không phải chọn ảnh
trong lưới trước: chạm → bộ chọn ảnh hệ thống → ≥ 2 ảnh mở cùng màn ở trên.

Bộ chọn trong màn Stack Exposures, **mặc định `Average`**:

| Mode | Bên dưới | Câu giải thích (một dòng dưới bộ chọn) |
|---|---|---|
| **Average** | trung bình đều | Reduces noise, or smooths water and clouds like a long exposure. |
| **Lighten** | điểm sáng nhất | Keeps the brightest light from every frame — star trails, traffic, fireworks. |
| **Darken** | điểm tối nhất | Clears people and cars that moved between frames. Shoot from a tripod. |

- Tên mode giữ tên phép toán quen trong Photoshop và app chụp đêm; **câu giải thích nói dùng để làm gì** — tên
  và câu cùng hiện, không cái nào thiếu.
- Dòng mở menu con giữ tên **Combine Photos**, icon như hiện nay.
- **Panorama** mở màn của [FS-14](../FS-14-panorama/README.md); một dòng chỉ nằm trong menu khi màn phía sau nó đã có.
- Cả ba dòng **mờ** khi lựa chọn có < 2 ảnh; dòng Combine Photos vẫn mở được để thấy có những việc gì.
- Video trong lựa chọn bị bỏ qua, không làm mờ dòng nào.
- Mỗi dòng một icon SF Symbols có từ iOS 17 — chọn ở `/plan`, theo DESIGN §8.
- Menu có ở **cả bốn lưới** dùng lớp chọn chung: Library, Album Detail, Smart Album Detail, On This Day.
  Hiện chỉ Library cấp hành động này. *Vì* một chuỗi macro hay panorama thường nằm sẵn trong một album.

## 3. Màn

Tầng D (DESIGN §10.3, §10.3b): `Cancel` · tiêu đề · `Save`; stage đen; một panel.

- **Focus Stack**: panel là câu giải thích + dòng nhắc căn khung ("Frames are lined up before stacking…").
- **Stack Exposures**: panel là bộ chọn ba mode + câu giải thích của mode đang chọn. Đổi mode dựng lại preview
  từ khung đã nạp, không nạp lại. **Duo màn trong:** không có inspector — ba mode là ba ô trong capsule của rail
  phải, tên mode đang chọn hiện dưới tiêu đề; ảnh lấy hết bề ngang còn lại (board `DI_StackExposures`). Câu giải
  thích của mode thành gợi ý VoiceOver.
- **Duo màn trong — rail phải:** dải 84pt bên phải mà iOS 27.1 giữ cho đồng hồ là chỗ của các nút, như thanh tab của app ở đó. **Mỗi thiết lập một ô** (chỉ icon, không in giá trị) mở **một panel hẹp** sát rail, có tiêu đề nhỏ: lựa chọn là **danh sách dọc** (208, hoặc 112 cho danh sách ngắn), giá trị là **thanh trượt dọc** (84, số ở trên, chạm đúp về mặc định, VoiceOver chỉnh từng bước). Ảnh **sát panel, không lề**. Một panel một lúc, mặc định đóng; chạm lại ô hoặc **chạm vào ảnh** thì đóng (trừ lúc đang tô Retouch hay đặt khung Arrange — chạm lúc đó là của công cụ). Rail tối đa ba nhóm (HIG Toolbars › Item groupings): nút lưu một mình trên cùng; nhóm ô thiết lập ngay dưới; công cụ và Frames ở tầm ngón cái (user 2026-12-12/13, `DuoToolRail`, `DuoRailPanel`, `DuoRailListRow`, `DuoRailSlider`). Stack Exposures: [Frames] · [Average · Lighten · Darken]. Focus Stack: [Method · Radius · Smoothing] · [Frames · Retouch]; khi Retouch: [Brush · Source · Undo] (Source là Auto + từng khung có số). HDR: [Deghost · Strength] · [Frames]. Ảnh không căn được thì các ô thiết lập khoá nhưng **Frames vẫn mở**, để bỏ khung lạc rồi thử lại (iPhone/iPad cũng giữ danh sách Frames lúc đó).
- **Tiêu đề** là tên dòng, không kèm số ảnh: `Focus Stack`, `Stack Exposures`. Danh từ, đúng DESIGN §12; số
  ảnh đã hiện ở pill đếm của lưới vừa rời.
- **Cảnh báo lỗi** dùng một tiêu đề chung: `Couldn't Save` khi lưu hỏng, `Couldn't Load Photos` khi hỏng lúc
  dựng preview. Thân cảnh báo nói lý do cụ thể.
- **Khung không căn được (Focus Stack, HDR) không phải cảnh báo** mà là trạng thái stage (review 12/12): ảnh đã
  nạp được, nên "Couldn't Load Photos" sai, và alert để lại stage đen với các control còn sáng. Stage hiện
  `These photos don't line up` + câu nói tool cần gì (HDR: loạt bracket; Focus Stack: cùng cảnh, chỉ đổi nét) +
  nút trung tính `Choose Other Photos`; panel ẩn. Mở từ Utilities thì nút đó mở lại picker; mở từ lựa chọn thì chỉ
  đóng (lựa chọn còn nguyên). Panorama `These photos don't overlap` có cùng nút.
- **Khung khác tỉ lệ khung đầu (>1%)** — ảnh dọc giữa ảnh ngang, ảnh đã crop — bị bỏ khỏi Stack Exposures và
  Focus Stack, panel ghi `1 photo with a different shape left out.` Trước đây nó bị kéo giãn về khung đầu, để
  lại một dải sáng xiên ở mép ảnh.
- **Khung xếp theo giờ chụp** cho mọi dòng trừ HDR (tự xếp theo phơi sáng), để ảnh lưu mang ngày của khung
  đầu tiên và nằm đúng chỗ trong lưới.
- **Cancel khi đã có nét Retouch** luôn hỏi Discard (trước đây chỉ đường ảnh server hỏi). Card đang nạp có
  `Cancel`, đóng màn và dừng việc nạp.
- **Cancel giữ lựa chọn**: về lưới vẫn còn nguyên các ảnh đã chọn, để thử việc khác ngay trên cùng chuỗi.
  **Save** thì thoát chế độ chọn.
- **Save xong mở ảnh vừa lưu trong viewer**, như FS-14 — một hành vi cho cả menu con. Ảnh mới nằm ở thư
  viện chung, không tự nằm trong album đang mở, nên theo màn đang đứng:
  - **Library**: mở viewer tại chỗ.
  - **Album do người dùng tạo** (thêm ảnh được): **thêm ảnh mới vào album đó**, rồi mở viewer tại chỗ — ảnh
    ghép nằm cạnh các khung gốc của nó.
  - **Smart Album, On This Day** (và album không cho thêm ảnh): chuyển sang tab Library và mở ảnh ở đó.
- Ảnh lưu mang EXIF của khung đầu (máy, ống kính, ngày, vị trí) — chung cho mọi dòng, luật ở FS-01.10 §6.
  **Save hỏi `JPEG` hay `HEIC`** cho mọi dòng như HDR (FS-01.11 §6) — một nút Save, một hành vi; chất lượng
  0,95; máy không ghi được HEIC thì chỉ JPEG kèm câu báo.

Ảnh server ([FS-17.06 §5b](../FS-17-import-from-server/06-edit-and-export.md)): ba dòng Combine Photos cũng có
trong ⋯ của folder server. `Save` thành `Export…`, JPEG ghi vào thư mục tạm của lượt rồi mở sheet xuất; khung
đọc thẳng từ bản tạm, Focus Stack xếp theo ngày EXIF trong file. Cancel hỏi Discard khi đã có nét retouch.

### 3b. Danh sách khung (Frames) — mọi thiết bị (user 2026-12-12)

Focus Stack, Stack Exposures và HDR có **cùng một danh sách khung** trên mọi máy, đủ chức năng như cột Frames của
Mac (FS-18 §4) và board iPad `IP_StackExposures` / `IP_FocusStack`:

- **Đầu danh sách:** `Frames` + `6 of 8 used` (số khung đang vào ảnh / số ảnh đã chọn). Có khung chưa tải được thì
  kèm `Retry`.
- **Mỗi hàng:** ảnh nhỏ 48×34 · tên file gốc (cắt giữa) · phơi sáng `1/4 s · f/11` (HDR thêm độ lệch EV so với
  khung giữa, `−2 EV`) · trạng thái bên phải:
  - đang nạp: vòng quay; chưa tới lượt: đồng hồ;
  - **dùng**: dấu ✓ xanh;
  - **bạn bỏ ra**: vòng tròn rỗng, hàng mờ;
  - **không tải được** (`Couldn't download`): mây gạch vàng;
  - **khác tỉ lệ** (`Different shape`): biểu tượng tỉ lệ, không bật lại được;
  - **không căn được** (`Couldn't line up`): tam giác vàng, không bật lại được.
- **Chạm một hàng dùng/bị bỏ = bỏ ra hoặc đưa lại**; preview dựng lại từ khung đã nạp, không nạp lại (HDR nạp lại
  loạt còn lại). Luôn giữ ít nhất 2 khung: khung thứ hai cuối cùng không bỏ được. Khi đã có nét Retouch, đổi khung
  hỏi `Clear Retouch?` như đổi Method/Radius (FS-01.10 §5). Save ghép đúng các khung đang dùng.
- **iPhone, Duo màn ngoài:** một hàng `Frames · 6 of 8 used ›` trong panel, **thu gọn mặc định**; chạm mở danh
  sách ngay trong panel (cao tối đa 5 hàng, cuộn), chạm lần nữa thu lại.
- **iPad ngang (bề ngang ≥ 1200):** cột Frames 320 bên trái luôn mở như board, nút `Hide Sidebar` ẩn/hiện;
  inspector giữ bên phải. **iPad dọc, Split View hẹp hơn:** cột 320 + inspector 340 chỉ để lại ~370pt cho ảnh,
  nên Frames thành hàng thu gọn đầu inspector như Duo màn trong.
- **Duo màn trong:** ô `Frames` trên rail mở danh sách thành thẻ 280 cao đúng số hàng, đóng mặc định; chấm vàng
  trên ô khi có khung không tải được.

## 4. Focus stack (thuật toán hiện tại — sẽ thay theo [FS-01.10](10-focus-stack.md))

1. Align mỗi frame bằng bộ căn ảnh theo tịnh tiến của hệ thống — **chỉ tịnh tiến**. Sẽ đổi theo
   [intent Helicon](../../_intents/2026-09-23-focus-stack-helicon-parity.md) (co giãn + xoay).
2. Dựng **bản đồ độ nét**: mono → Laplacian 3×3 → độ lớn phản hồi → box blur.
3. Ghép lũy tiến qua phép trộn theo mặt nạ — giữ pixel nét nhất.

Frame sau align phải kéo giãn mép ra vô hạn **trước khi** crop, nếu không mép hở thành viền trắng quanh ảnh.

## 5. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | Library, chọn 4 ảnh | mở ⋯ | có **một** dòng Combine Photos; không dòng Focus Stack/Panorama nào đứng riêng ở cấp ngoài | ✅ `combine-menu.json`, dump `01-menu-one-photo` (iPhone 17 Pro 26.5) |
| AC-2 | chọn 4 ảnh | ⋯ → Combine Photos | menu con ghi đúng bốn dòng Focus Stack · Panorama · HDR · Stack Exposures (HDR từ 2026-10-01, [FS-01.11](11-hdr-merge.md) AC-18), không dòng Average/Lighten/Darken nào (Panorama chỉ khi FS-14 đã build) | ✅ `combine-menu.json`, dump `03-submenu-three-photos` (26.5 và 18.6) |
| AC-3 | chọn 1 ảnh + 3 video | ⋯ → Combine Photos | mở được; mọi dòng mờ | ✅ dump `02-submenu-one-photo`: ba dòng `enabled: false` (26.5) |
| AC-4 | 4 khung cố định, cùng một bộ | chạy Focus Stack, rồi Stack Exposures ở cả ba mode | ảnh ra trùng từng pixel với mode Average, Lighten, Darken cũ | ✅ `PhotoStackRendererTests` + `CombinePurposeTests.everyStackModeIsReachableFromExactlyOneRow`. Focus Stack nay căn theo FS-01.10 — cố ý khác cũ |
| AC-5 | chọn 6 ảnh + 2 video | ⋯ → Combine Photos ▸ Stack Exposures | màn mở với 6 khung, tiêu đề `Stack Exposures`, bộ chọn `Average · Lighten · Darken` đang ở `Average`; không có Focus Stack trong bộ chọn | ✅ dump `04-stack-exposures-average` (Average `selected`) + ảnh (26.5, 18.6) |
| AC-6 | màn Stack Exposures, rồi màn Focus Stack | chạm lần lượt ba mode; mở màn Focus Stack | mỗi mode hiện đúng câu giải thích ở bảng §2; đổi mode không nạp lại khung; màn Focus Stack không có bộ chọn | ✅ dump `04`/`05`/`06` (câu đổi theo mode) và `08-focus-stack` (không nút mode) |
| AC-7 | iOS 26.5 và iOS 18.6 | mở menu con trên cả hai | cùng các dòng, cùng thứ tự, cùng trạng thái mờ | ✅ `combine-menu.json` trên iPhone 17 Pro 26.5 và iPad Pro 13 18.6 — cùng ba dòng, cùng thứ tự |
| AC-8 | iPhone 402×874, iPad 1376×1032, Duo trong 951×669 | mở menu con | cùng số dòng trên cả ba | ⚠️ hai phần ba: iPhone và iPad ✅; Duo chưa — màn trong không chụp được trên máy này (không có lệnh gập mở) |
| AC-9 | VoiceOver bật | vuốt tới dòng Combine Photos | đọc tên kèm "menu"; mỗi dòng con đọc đúng tên | ⚠️ một nửa: `scripts/combine-a11y.json` (iPhone 17 26.5, 2026-09-30) — dump: một phần tử "Combine Photos", mở ra ba phần tử "Focus Stack", "Panorama", "Stack Exposures", đúng tên; chữ "menu" VoiceOver đọc kèm không lộ qua XCUITest — cần nghe thật bằng VoiceOver |
| AC-10 | chọn 5 ảnh, màn Stack Exposures đang mở | Cancel | về lưới, vẫn đúng 5 ảnh được chọn; mở tiếp Combine Photos ▸ Focus Stack được ngay | ✅ `combine-menu.json` với 3 ảnh: dump `07-after-cancel` còn `Show Selected (3…)`, rồi mở Focus Stack (`08`) |
| AC-11 | Save thành công | xong lưu | màn đóng, chế độ chọn tắt, viewer mở đúng ảnh vừa lưu | ✅ `focus-stack-save.json` ảnh `02` (iPhone 17 Pro 26.5, lưới Library): màn đóng, dump có `Select photos` chứ không còn `Done selecting`, viewer mở ảnh mới (EXIF khung đầu, 1,9 MB) |
| AC-12 | Save hỏng giữa chừng | cảnh báo hiện | tiêu đề `Couldn't Save`; không còn `Couldn't Combine` ở đâu | ⚠️ một nửa: `PhotoStackModelTests` (4 test, hai tiêu đề theo pha); `Couldn't Combine` đã rời code và String Catalog; ảnh `00-frames-do-not-line-up` của `focus-stack-retouch.json` (iPhone 17 Pro 26.5) chụp cảnh báo pha nạp `Couldn't Load Photos`; cảnh báo `Couldn't Save` chưa chụp |
| AC-13 | Album Detail, Smart Album Detail, On This Day, mỗi màn chọn 3 ảnh | mở ⋯ | có dòng Combine Photos với cùng menu con như Library | ⚠️ một nửa: Album Detail ✅ `combine-album.json` ảnh `01`/`02` (Recently Added, iPhone 17 Pro 26.5: Focus Stack · Panorama · Stack Exposures), Stack Exposures → Lighten → Save mở viewer ảnh mới (ảnh `04`); Smart Album Detail ✅ (iPhone 16 Pro 18.6, 2026-09-30, chạm tay: smart album "File Type is JPEG" → chọn 3 → ⋯ → cùng ba dòng con); album người dùng "Stack" ✅ cùng lượt; On This Day chưa chụp — thư viện sim không có ảnh cùng ngày năm trước |
| AC-14 | album người dùng tạo có 8 ảnh, chọn cả 8 | Focus Stack → Save | album có 9 ảnh; viewer mở ảnh mới ngay trong album | ✅ iPhone 16 Pro 18.6, 2026-09-30, chạm tay + `Tools/sim-shot`: 8 khung dựng từ một ảnh thác (mỗi khung nét một dải) → album "Stack" → Select All → Focus Stack → preview nét cả khung → Save → viewer mở ảnh mới (JPG 516 KB) → đóng: album 9 ảnh |
| AC-15 | Smart Album, chọn 3 ảnh | Stack Exposures, `Lighten` → Save | tab Library được chọn, viewer mở ảnh mới; smart album không đổi | ✅ iPhone 16 Pro 18.6, 2026-09-30, chạm tay: smart album "File Type is JPEG", 3 ảnh → Stack Exposures → Lighten → Save → viewer mở ảnh mới → đóng: tab Library, 21 ảnh; luật smart album giữ nguyên |
| AC-16 | iPhone, Stack Exposures 8 ảnh, 2 ảnh iCloud chưa tải được | mở màn | panel có hàng `Frames · 6 of 8 used ›` thu gọn; chạm mở 8 hàng: 6 ✓, 2 `Couldn't download` kèm `Retry` ở đầu | ☐ |
| AC-17 | danh sách mở, 6 khung dùng | chạm hàng khung thứ 3 | hàng mờ, vòng rỗng, đầu thành `5 of 8 used`, preview dựng lại không có khung đó; chạm lần nữa đưa lại | ☐ |
| AC-18 | còn đúng 2 khung dùng | chạm một trong hai | không bỏ được; hàng không đổi | ☐ `PhotoStackModelTests` |
| AC-19 | Focus Stack có nét Retouch | chạm bỏ một khung | hỏi `Clear Retouch?`; Cancel giữ khung và nét, Clear bỏ khung và xoá nét | ☐ |
| AC-20 | bỏ 2 trong 6 khung | Save | ảnh lưu ghép đúng 4 khung đang dùng | ☐ `PhotoStackModelTests` |
| AC-21 | 1 ảnh dọc giữa ảnh ngang | mở màn | hàng ảnh dọc ghi `Different shape`, chạm không bật lại | ☐ |
| AC-22 | iPad ngang 1376 / iPad dọc 1032 / Duo trong / Duo ngoài | mở Stack Exposures và Focus Stack | iPad ngang: cột Frames 320 trái + `Hide Sidebar`; iPad dọc và Duo trong: ô `Frames` trên rail mở thẻ 280 cao vừa nội dung; Duo ngoài: như iPhone | ☐ |
| AC-23 | HDR 3 khung bracket | mở danh sách | mỗi hàng có tốc độ, khẩu và `−2 EV` / `0 EV` / `+2 EV` | ☐ |

**Chưa chứng minh được:** AC-16…AC-23 (danh sách khung, chưa code), AC-8 (Duo), AC-9 (VoiceOver: dump có nhãn `Combine Photos`, chưa nghe đọc "menu"), AC-11, AC-13 (ba lưới album), AC-14, AC-15 — các đường lưu chưa chạy trên simulator. AC-12 một nửa.

Quyết định 2026-09-23: ba dòng Focus Stack · Panorama · Stack Exposures; Stack Exposures là một màn có bộ chọn `Average · Lighten · Darken` (mặc định Average), kèm câu giải thích từng mode · cả bốn lưới · tiêu đề chỉ tên việc · lỗi chung · Cancel giữ lựa chọn · Save mở viewer; từ album người dùng thì thêm ảnh vào album, từ Smart Album / On This Day thì sang Library.
Không còn `⚠️ CẦN QUYẾT`.

## 6. Tài liệu phải sửa khi Build

- [FS-01.06](06-multi-select.md) — danh sách menu ⋯ (hiện còn thiếu cả Paste Edits lẫn Combine Photos).
- `DESIGN.md` §10.3b (Combine Photos thành ba màn; bộ chọn chỉ còn ở Stack Exposures) và §10.6 (danh sách menu ⋯).
- [FS-14.01](../FS-14-panorama/01-screen-and-flow.md) §1 và §6 — đã trỏ về menu con này và giữ lựa chọn khi Cancel.
