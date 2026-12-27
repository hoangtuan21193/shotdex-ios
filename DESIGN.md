## 1. Nguyên tắc gốc

1. **iOS-native trước, tùy biến sau.** Dùng control và font ngữ nghĩa của SwiftUI. Chỉ vẽ tay khi hệ thống không có sẵn (jog dial, histogram, mask overlay, grid ảnh).
2. **Ảnh là nội dung chính.** Chrome không bao giờ tranh chấp với ảnh: nền tối, kính mờ, không đổ màu lên ảnh.
3. **Một hành động — một chỗ.** Cùng một hành động (Delete, Share, Compare, Compress) phải nằm cùng vị trí, cùng icon, cùng nhãn ở mọi màn hình.
4. **Accent là biến, không phải hằng.** Không hardcode màu accent. Đọc từ `\.appAccent` (environment) hoặc `theme.accent`. Xem `AppAccentTheme.swift`.
5. **Không tạo hệ thống thứ hai.** Nếu cần một bề mặt/kính/nút mới, mở rộng component chung, không copy style vào file feature.

---

## 2. Bốn tầng bề mặt (Surface tiers)

Mỗi màn hình phải khai báo rõ mình thuộc tầng nào. Không trộn hai tầng trong cùng một vùng.

| Tầng | Dùng khi | Nền | Component gốc |
| --- | --- | --- | --- |
| **A. System** | Danh sách, form, cài đặt, thống kê, rule builder | `theme.page` + `List`/`Form` `.themedList()` | SwiftUI chuẩn |
| **B. Content** | Lưới ảnh, album, kết quả tìm kiếm | `theme.page`, ảnh tràn viền | `PhotoGridCollectionView` |
| **C. Glass chrome** | Thanh nổi trên ảnh: tab bar, selection bar, nút tròn, panel trạng thái | Kính mờ trong suốt | `GlassPanel`, `GlassIconButton`, `LiquidGlassTabBar`, `.glassBackground(_:)` |
| **D. Tool (dark)** | Toàn màn hình làm việc trên ảnh: Markup, Cull, Resize, Compress Videos, Collage, Combine Photos | `theme.tools.background` (đen) / `theme.tools.panelSolid` `#0F1012` | `theme.tools`, `EditorTheme` (font/motion), `.editorGlass()`, `EditorPillLabel` |

**Compare là màn A/B của Duplicates, tầng D** (người dùng chốt 2026-10-24, mọi thiết bị — thay quyết định 2026-10-04): Viewer **không** có Single · 2-Up · Survey. Chọn ≥ 2 ảnh → Compare mở `PhotoCompareScreen`, cùng màn với so sánh trong Duplicates: hai ô A/B, Keep | Delete từng ảnh, dải ảnh, và **Delete N** đỏ trên thanh trên cùng (chỉ khi mở từ chế độ chọn). Board: `PH_Compare`, `IP_Compare`, `DI_Compare`, `DC_Compare` (cùng bố cục `*_DuplicatesCompare`); FS-01.08.

> **Đã bỏ 2026-12-27** ([intent](docs/_intents/2026-12-26-library-focus.md)): Photo Editor, Video Studio và Quick Video không còn trong app. Luật nào dưới đây ghi tên chúng chỉ còn áp cho code chờ xoá, **không dùng làm mẫu cho màn mới**; `EditorTheme`, `.editorGlass`, `ToolSegmented`, `IconDisc`… vẫn dùng cho Markup, Collage, Resize và Combine.

**Collage và Markup thuộc tầng D**, không có ngoại lệ: cả hai thao tác trực tiếp lên pixel nên cần nền trung tính để đánh giá màu. Kéo theo đó, bước chọn layout collage phải nằm **trong màn hình** tầng D — không được tách ra thành sheet hệ thống, vì như vậy màn hình lại lai hai tầng.

*(đã bỏ 2026-12-27)* **Panel ngữ cảnh Video Studio là panel trượt IN-SCREEN, không phải sheet hệ thống** (2026-08-12). Inspector của Video Studio (thông số của clip/chữ/sticker/nhạc đang chọn, và các global tool) trượt lên từ đáy màn hình khi có selection và trượt xuống khi bỏ chọn — trông như bottom sheet (grabber 36×5, bo góc trên `Radius.lg`, nền `panelSolid`, kéo xuống để đóng) nhưng vẽ trong màn hình. Hai lý do, cả hai đều bắt buộc: (1) giữ đúng quy tắc tầng D ở trên; (2) các picker của studio (font, media, nhạc, sticker) **là** sheet hệ thống mở từ chính panel này — UIKit không present được sheet từ một view đang present sheet khác, nên inspector mà là sheet thì mọi nút Replace/Font sẽ im lặng không mở. Panel dùng `EditorTheme.animation` + `.transition(.move(edge: .bottom))` và **trượt đè lên** hàng công cụ + bottom bar — **không đẩy layout bên dưới**, để timeline đứng yên đúng vị trí user vừa cuộn tới. **iPhone (FS-12.07 §3, `VideoPhoneLayout`, 2026-11-25):** khung đứng yên dưới băng trên (y 60) theo tỉ lệ project, panel không bao giờ đẩy khung; panel cao theo tỉ lệ (16:9 340 · 1:1 320 · 4:5 300 · 9:16 278 · 4:3 360 · 21:9 340) từ dưới dải tổng quan 28 xuống hàng đáy, lát timeline giữ lại khi ≥ 96 (16:9, 21:9). Panel của mục, Media và Export (chưa chạy) phủ hàng đáy; Look, Text, Music, Video Settings, danh sách phím đứng trên hàng đáy, ô công cụ sáng bên dưới. Grabber vẽ đè lên lề trên của panel (không chiếm hàng 17); panel mục kéo xuống từ 44pt đầu panel, tỉ lệ không có lát thì thu còn 78 (grabber + hàng lệnh). Hàng đáy 790–852, dải home **22** (board), không phải inset 34 của hệ thống; điện thoại thấp giữ panel tối thiểu 240 bằng cách thu khung.

**Quy tắc chọn tầng cho màn hình mới**

- Người dùng đang thao tác trực tiếp lên pixel của ảnh → **D**.
- Người dùng đang chọn/duyệt ảnh → **B**, chrome nổi dùng **C**.
- Người dùng đang nhập điều kiện, tùy chọn, cài đặt → **A**.
- Không bao giờ dùng **A** bên trong **D** (không nhét `Form` vào editor tối) và ngược lại.

### 2a. Darkroom — app luôn tối (người dùng chốt 2026-12-05)

Sau ba vòng mockup (pastel, tile màu, Editorial), người dùng chọn kiểu **A · Darkroom**: giống màn hình sau máy ảnh, không
giống Cài đặt hệ thống. Bản thử chạy thật trên simulator trước khi chốt.

- **Luôn tối.** Gốc app gắn `.theme(_:)`, đặt `.preferredColorScheme(theme.colorScheme)` (Darkroom = `.dark`); không còn bản sáng trên iPhone/iPad/Duo. Mac giữ giao diện macOS (control hệ thống, sáng/tối theo máy, viền 0,5px) — người dùng chốt 2026-12-06 (Darkroom 18k), không chuyển Darkroom.
  Tầng A/B/C đọc màu từ `@Environment(\.theme)` (`Theme.darkroom`), không gọi system color trực tiếp.
- **Vai trò trong `Theme.darkroom`** (§2b.1):
  `page` #0B0B0C (nền trang tab duyệt), `surface` #1C1C1E (ô số liệu, hàng là hộp — trùng màu hàng `List` grouped ở chế độ tối, để màn Form và hộp tự vẽ nằm trên một mặt), `hairline` trắng 10 %,
  `label(_:)` mono `.medium` theo text style, `figure(_:)` mono `.semibold`, `labelTracking` 1.2.
- **Tiêu đề nhóm = `SectionHeader`**: tên chữ hoa mono nhỏ `.caption`, giãn 1.2, `.secondary`; số mục bên phải
  `.tertiary`; không kẻ dưới (bỏ viền, 2026-12-06). Thay mọi tiêu đề `.title2.bold()` của Collections/Utilities/Sources —
  tiêu đề nhóm không được to ngang tiêu đề trang. Nút `+` của nhóm (Sources) đi vào chỗ `trailing`.
- **Nhãn chữ hoa = `.themeCaps(style, tight:)`** (`Core/Components/ThemeCaps.swift`): mặt readout + giãn 1.2 (`tight` 0.6) + chữ hoa; màu do chỗ gọi. Tiêu đề nhóm, tên card, khoá trên số đo, ngày trên lưới đều dùng nó — không tự ghép `font`+`tracking`+`textCase`.
- **Không thẻ khi chỉ là danh sách**: nhóm Utilities là nhãn + hàng nằm thẳng trên nền, ngăn bằng hairline thụt tới đầu tên
  (28 + 12 = 40). Hàng không có đệm ngang — đã có lề trang.
- **Bỏ viền, tách bằng nền** (user 2026-12-06, phương án B — "border nhìn quê mùa"): không khối nào tầng A/B/D có viền
  tự vẽ — hộp, card sheet, cạnh trên panel công cụ, nút kính trước iOS 26. Khối tách khỏi nền bằng mặt `surface` trên `page`
  như Settings. Còn viền: vòng chọn (`selectionRing` là trạng thái), ô placeholder nét đứt, kính Liquid Glass của hệ thống
  trên iOS 26 (toolbar, tab bar — giữ như hệ thống vẽ), và viền **nút/pill/chip công cụ tầng D** (`editorGlass`, chip
  timeline, pill Done) — chưa đổi, việc sau.
- **Hộp `.panelBox()`** (nền `surface`, không viền, `r-lg` 16) chỉ cho thứ đúng là một ô: card Statistics, hàng một dòng
  Media Types, nhóm Sources, hàng On This Day rỗng.
- **Số là số đo**: số đếm, số liệu, nhãn trục biểu đồ dùng `theme.label(_:)`/`theme.figure(_:)` (mono). Ba số của Statistics
  cách nhau bằng hairline dọc, nhãn dưới là chữ hoa mono `.caption2`.
- **Bo góc nhỏ**: ô bìa album và hero On This Day `r-sm` (8), không còn `r-lg` — một tấm ảnh in, không phải một nút.
- **Hero On This Day**: kicker `ON THIS DAY` chữ hoa mono màu accent, ngày `.title` đậm trắng, dòng số ảnh chữ hoa mono
  trắng 75 % (chỉ khi số ảnh > 0); khi đã có ảnh bìa, scrim đen 70 % từ 30 % chiều cao xuống (chưa có ảnh: 25 %, trên nền `panel`). Đây là chỗ accent duy nhất của trang ngoài nút `+`.
- Accent vẫn theo §3.1 (một nút accent một màn). Tầng D đọc `theme.tools`.
- **Token phụ**: `labelTrackingTight` 0.6 (nhãn trên ảnh hoặc hàng chật: capsule ngày của lưới, footer đếm). Tiêu đề cột của list view giữ chữ thường proportional — cột cố định 72pt
  (Aperture) chỉ vừa chữ đó kèm mũi tên sắp xếp; UIKit dùng `uiBackground` (nền lưới, list view) và `uiLabel(_:)` (mono, scale Dynamic Type một lần từ cỡ mặc định).
- **Chữ trên ô ảnh** (dòng EXIF 10pt, badge loại file 9pt, thời lượng video 10pt — hai cái sau là `PhotoOverlayPill` `.tag`/`.small`) là mono cỡ cố định — ngoại lệ Dynamic Type
  có từ trước (ô ảnh không có chỗ lớn lên); hàm đo `fittedMetadataLine` đo bằng cùng font nên bỏ bớt mảnh chứ không cắt.
- **Viewer và Photo Info**: trang viewer khi hiện chrome = `background` (tắt chrome, video: đen). Photo Info: key chữ hoa mono
  `.caption2` giãn 0.6 trên giá trị mono — trừ nhóm Rights & Description (caption, keywords, copyright là chữ người viết, giữ
  proportional). Thời gian của thanh phát video là chrome, giữ `monospacedDigit`.
- **Banner trạng thái** (Limited Access…) cũng là một ô: `.panelBox()`.
- **Màn `List`/`Form`** (đa số màn đẩy vào và sheet): `.themedList()` (ẩn nền grouped, nền `background`), tiêu đề
  section = `ListSectionHeader` (cùng chữ hoa mono, số mục bên phải, không hairline — hàng grouped bên dưới là đường kẻ),
  giá trị số trong hàng (số ảnh, dung lượng, EXIF, ngày) = `.readoutValue()`. Không bọc thêm thẻ quanh `Section`.
  `Section("Tên") { … }` viết thành `TitledSection("Tên") { … }` (cùng header đó; `Section` trong `Menu` giữ
  nguyên). Dòng chữ lẫn số ("1,234 of 5,000 photos", "Full Access · 154 items") không phải readout: giữ chữ thường
  + `monospacedDigit`. Một giá trị một từ (tên file) trong lưới Photo Info: một dòng, co tới 0.75, cắt giữa — mono
  không được ngắt giữa chữ.
- **Phạm vi**: đợt 1 gốc tối + Collections + Utilities + Sources; các màn còn lại theo `DARKROOM_LOOP.md`, mỗi hàng một khu.

---

## 2b. Theme, token và thành phần (ui-refactor, 2026-12-06)

Đổi giao diện = sửa **một theme** và các file trong `Core/Components`, không sửa từng màn hình. Màn hình ghép từ thành phần
và đọc vai trò từ theme; `Tools/design-lint` chặn mọi cách vẽ tay còn lại (§2b.4).

### 2b.1 Theme — một giá trị đọc lúc chạy

- **`Theme`** (`Core/Theme/Theme.swift`) là một struct giá trị. `ThemeStore` (`Core/Theme/ThemeStore.swift`, trong `AppDependencies`) giữ theme hiện tại;
  gốc app gắn `.theme(store.current)`, nên đổi `current` là mọi màn vẽ lại. View đọc
  **`@Environment(\.theme) private var theme`**; `ButtonStyle`/`ToggleStyle` (không giữ được environment) dùng `ThemeReader`;
  UIKit nhận `theme.uiColor(_:)` / `theme.uiLabel(_:)` từ view SwiftUI bọc nó.
- **Hai theme**: `.darkroom` (bản ship, §2a) và `.debugLight` (chỉ DEBUG, chạy bằng `-ShotDexTheme debugLight`). Theme sáng
  tồn tại để **chứng minh** mọi màn vẽ qua theme: chỗ nào vẫn tối dưới nó là chỗ còn hằng số. Chưa có công tắc trong Settings.
- **Vai trò** (tên theo việc nó làm, không theo màu):

| Vai trò | Dùng cho | Darkroom |
| --- | --- | --- |
| `page` | nền trang, nền `List` (`.themedList()`) | #0B0B0C |
| `surface` / `raised` | ô, hộp `.panelBox()`, hàng grouped / lớp nổi trên đó | #1C1C1E / #2A2A2D |
| `hairline` · `hairlineWidth` | mọi đường kẻ (`Hairline`) | trắng 10 % · 1pt |
| `textPrimary` / `textSecondary` / `textTertiary` | chữ chính / phụ / số đếm, chevron | label / secondaryLabel / tertiaryLabel |
| `fill` | nền nút phụ, badge, nút tròn nhỏ | tertiarySystemFill |
| `fillStrong` | nền ô nhập, chip token, giếng picker — thứ người dùng gõ vào hoặc chạm (nhãn dùng `fill`/`StatusBadge`) | secondarySystemFill |
| `overlayPill` | nền nhãn và đĩa đặt **trên ảnh** (mọi theme) | đen 55 % |
| `scrim` | lớp tối **duy nhất** sau popup, thẻ tiến trình (`jobProgressScrim()`), sheet vẽ trong app, sidebar nổi của editor (Darkroom 18i, D3); gradient chữ-trên-ảnh tự đo, không phải nó. iOS/iPadOS, cả hai theme; Mac giữ 18/35 % (§10b, chưa sang Darkroom) | đen 50 % |
| `accent` · `accentFill` · `onAccentFill` | chữ/glyph accent · nền nút chính · chữ trên nền đó (§3.1) | #EB9526 · #EB9526 · đen |
| `success` · `warning` · `danger` | trạng thái xong · cần xem · lỗi/huỷ (§3.2), luôn kèm chữ hoặc glyph | #7FC78E · #E8C25A · #EF6F63 |
| `selection` · `selectionWidth` | vòng chọn (`.selectionRing`) | accent · 2pt |
| `readoutDesign` · `labelTracking(Tight)` · `label(_:)` / `figure(_:)` | mặt chữ số đo, giãn chữ hoa, font readout | mono · 1.2 (0.6) |
| `tools` (`ToolsPalette`) | toàn bộ màu tầng D (§3.3) | `ToolsPalette.dark` |

- **Ngoài theme, có chủ ý**: `DataColors` (histogram, clipping, timeline, beat) — màu mang nghĩa, không đổi theo theme;
  **`AppTheme`** (`Core/Theme/AppTheme.swift`) — radius, spacing, kích thước, animation (§5, §6, §11), không chứa màu;
  **`EditorTheme`** — font tầng D (`EditorTheme.font`, §7.2), motion, vài opacity cố định, không màu. Cầu tĩnh `DarkroomTheme`
  đã xoá (6/12); luật `static-theme` giữ để nó không quay lại.
- **Màu tầng D mới**: đổi theo theme thì là một trường của `ToolsPalette`, điền vào **mọi** bảng (`.dark` và bảng
  mới nếu có); mang nghĩa, không đổi theo theme (dữ liệu, cảnh báo) thì vào `DataColors`. Không viết màu số trong view công cụ.

### 2b.2 Thêm một theme

1. Thêm case vào `Theme.ID` và một `static let` trong `extension Theme` — init bắt buộc **mọi** vai trò, nên không quên được cái nào.
2. Nối case vào `Theme.named(_:)`; tầng D dùng lại `ToolsPalette.dark` hoặc một bảng mới cùng kiểu.
3. Ghim giá trị trong `ShotDexTests/ThemeTests.swift` (như `darkroom`).
4. Chạy DEBUG với `-ShotDexTheme <id>`, chụp mọi tab, sheet và một màn công cụ. Chỗ nào không đổi = còn hằng số: sửa ở
   màn đó bằng vai trò hoặc thành phần, **không** thêm nhánh `if theme.id == …` trong feature.
5. Thêm vai trò mới chỉ khi hai màn trở lên cần cùng một thứ mà chưa vai trò nào nói được; thêm vào **mọi** theme cùng lượt.

### 2b.3 Thành phần — danh mục (`Core/Components/`)

Màn mới ghép từ đây. Cần biến thể thì thêm tham số vào thành phần khi chỗ gọi vẫn gọn một dòng; khác hẳn thì là thành
phần mới trong `Core/Components`, không chép ra feature. Lint không quét thư mục này: sửa một thành phần thì chụp lại
mọi tầng có chỗ gọi, cả dưới `debugLight`.

| Cần gì | Dùng | Không tự viết (luật lint) | File |
| --- | --- | --- | --- |
| Đường kẻ | `Hairline(_ role:, axis:)` — `.rule` (A/B), `.panelDivider` / `.toolRule` (D); luôn 1pt | `Divider()` ngoài Menu / Picker (`divider`) | `Hairline.swift` |
| Nhãn chữ hoa | `.themeCaps(style, tight:)` (A–C) · `.toolCaps()` (tiêu đề nhóm panel D, 11 đậm — bậc `caption`, giãn 1.1) | `font`+`tracking`+`textCase` ghép tay | `ThemeCaps.swift` |
| Tiêu đề nhóm | `SectionHeader` (nhóm trên nền trang, không kẻ) · `ListSectionHeader` / `TitledSection` (trong `List`/`Form`) | `Section("Tên")` (`titled-section`) | `SectionHeaders.swift` |
| Vòng chọn | `.selectionRing(isOn, radius:, outset:)` / `in: shape` — `selection` 2pt vẽ phía trong, mọi tầng (D4) | viền accent tự vẽ (`accent-stroke`) | `SelectionRing.swift` |
| Màu tiến độ | `.progressTint()` trên mọi `ProgressView` (thanh/spinner) và vòng tự vẽ bằng `.tint` (`ICloudDownloadRing`); vòng tô thẳng thì `theme.textPrimary` — `.list` = `textPrimary`, `.tool` = trắng trong panel tầng D; không bao giờ accent (tint accent toàn app đi xuống thanh nếu quên) | `ProgressView` để trần, `.tint(accent)` | `ProgressTint.swift` |
| Ảnh sắp xoá | `.deleteMark(isMarked, radius:, showsBadge:, badgeSize:)` — `theme.scrim` phủ đúng hình ô + đĩa `theme.danger` có thùng rác góc trên phải (18 mặc định; filmstrip Cull/Bursts và ô Duplicates dưới 76pt: 16; glyph ≥ 9); `showsBadge: false` khi ô đã có chữ Trash (viên Keep/Trash Duplicates) · `TrashBadge(size:)` riêng cho pane lớn không được làm tối (Compare). Duplicates, Cull, Bursts, filmstrip Compare (D5) | viền đỏ, hạ opacity, đĩa `Color.red` | `DeleteMark.swift` |
| Dấu chọn tròn | `SelectionCheck(isOn)` — `.row` trong hàng: `accent` khi chọn, `textTertiary` khi chưa · `.overlay` trên ảnh: dấu trắng trên đĩa `accent`, vòng trắng khi chưa, có bóng; `font:` khi cỡ khác. Chỉ trang trí: hàng/ô mang nó phải tự nói `.isSelected` (hoặc value) cho VoiceOver. Lưới/list UIKit vẽ cùng quy tắc bằng `UIImage` | `checkmark.circle.fill : circle` vẽ tay | `SelectionCheck.swift` |
| Ô nhập chữ | `.themedTextField(compact:)` — giếng `fillStrong`, bo `r-sm`, cao 44 (`compact` 32 trong rule row — cả hàng là vùng chạm), lề chữ 12, chạm đâu trong giếng cũng focus; dùng cho ô nằm trên trang trần, không cho ô chiếm cả một hàng `Form`/`List` (hàng đã là giếng; ô đứng sau nhãn trong hàng thì vẫn dùng), alert hay tầng D; Mac giữ `.roundedBorder` | `.textFieldStyle(.roundedBorder)` (hộp trắng/đen của hệ thống) | `ThemeTextField.swift` |
| Hàng dẫn tới đâu đó | `ThemeRow(title, icon:, iconTint:, detail:, trailing:)` — tối thiểu 52, cột glyph 28, kẻ từ 40 (`ThemeRowMetrics.titleInset`); trong `List` thêm `.themeRowListInsets()` · `DisclosureChevron` (`.tool` ở D) | `HStack` glyph + tên + chevron | `ThemeRow.swift`, `DisclosureChevron.swift` |
| Giá trị mở menu/picker | `MenuChevron()` — chevron lên-xuống sau giá trị, `.caption` đậm vừa `textSecondary` · `MenuChevron(.tool)` ở D (12 đậm, `tools.secondaryText`); `compact:` khi giá trị là chữ caption (caption2 / 10) | `Image(systemName: "chevron.up.chevron.down")` | `MenuChevron.swift` |
| Nhãn trạng thái | `StatusBadge` — `.caption` đậm vừa, `textSecondary` trên `fill`, capsule; là chữ, không phải nút | capsule tự tô (`hand-shape`) | `StatusBadge.swift` |
| Nhãn trên ảnh | `PhotoOverlayPill` `.tag` / `.small` / `.regular` — chữ trắng trên `overlayPill`; số đo ở `PhotoOverlayPillMetrics` | `black.opacity` + Capsule | `PhotoOverlayPill.swift` |
| Nút tròn, đĩa glyph | `CompactIconButton` (A–C: vẽ 32, chạm 44) · `IconDisc` (đĩa có glyph, mọi tầng) · `.toolbarPressedDisc` | `Circle().fill` + glyph (`hand-shape`) | `IconButtons.swift` |
| Ô thanh công cụ tầng D (Sửa ảnh, Video, Ghép ảnh) | `ToolCellLabel(systemImage:, title:, state:)` — glyph 19 trên nhãn 10; `.open` = trắng đậm trên ô xám `theme.tools.openCell` bo `AppTheme.Size.toolCellRadius` (10), `.dimmed` = `glyphIdle` khi ô khác đang mở, `.idle` = trắng khi không ô nào mở, `.disabled` trong một công cụ (tierd-unify D1, 2026-12-08). Không vạch gạch chân, không accent | `VStack` glyph + nhãn + `Capsule` 16×2, hay tô accent | `ToolCell.swift` |
| Nút trên dải phải của Duo màn trong (công cụ Create, Resize, Compress Videos) | `DuoToolRail { DuoRailButton(…) } panels: { DuoRailGroup { DuoRailCell… } } tools: { DuoRailGroup { … } }` trong `HStack` bỏ safe area phải, rộng `DuoRail.width(trailingInset:)` — tối đa ba nhóm (HIG Toolbars › Item groupings): nút chính tròn 52 dưới đồng hồ; **mỗi thiết lập một `DuoRailCell`** (chỉ icon; `isSelected` = panel đang mở, nền `openCell`; `isOn` = công tắc, chỉ glyph accent) ngay dưới; công cụ và Frames ở tầm ngón cái · panel là `DuoRailPanel(title:width:)` sát rail, cao đúng nội dung: lựa chọn = `DuoRailListRow` trong `DuoRail.listWidth` 208 / `shortListWidth` 112, giá trị = `DuoRailSlider` trong `sliderWidth` 84 (dọc, chạm đúp về mặc định, `step` cho VoiceOver). Ảnh sát panel, không lề; `.duoRailDismissesOnTap(_:)` trên ảnh đóng panel (tắt khi công cụ đang vẽ/kéo) (user 2026-12-12/13). Đọc inset phải ở view còn tôn trọng safe area — view đã `ignoresSafeArea(.trailing)` đọc ra 0. Màn có thanh điều hướng hệ thống (Resize, Compress Videos — 2026-12-13): không nút tròn trên đầu rail; Cancel ✕ giữ ở đầu thanh trên bằng `.prefersVerticalBar(false)` (= `axisBehavior(.horizontalOnly)` — để mặc định iOS đẩy ✕ vào dải, đè ô đầu rail, đo được), nút chính **giữ chữ** ở cuối thanh trên (`ToolPrimaryToolbarButton`, như iPad). Công tắc nguy hiểm (xoá bản gốc) là một panel danh sách hai dòng có lời giải thích, không phải ô bật/tắt một chạm; glyph đỏ (`onTint: theme.danger`) khi đang bật. Ô mở một màn khác (Watermark) nằm nhóm dưới, không mở panel. Lời lưu ý cuối danh sách: `DuoRailFootnote` | Cột inspector cao hết màn cạnh dải đen; thẻ rộng gom nhiều thiết lập; in giá trị lên ô rail; nút Save chữ trên thanh đầu ở công cụ Create (thanh đầu tự vẽ, ✓ tròn trên rail) | `DuoToolRail.swift` |
| Đầu bảng công cụ tầng D (Sửa ảnh, Video) | `ToolPanelHeader(systemImage:, title:, scope:, onScope:) { trailing }` — ô 24 `theme.tools.openCell` bo `Radius.sm` + glyph, tên công cụ callout/semibold trắng, phạm vi footnote `secondaryText` + chevron (nút mở mục lục, chạm 44), rồi nút bên phải (↺ đặt lại nhóm khi có sửa; Video: công cụ, So sánh, ✕/✓). Cao 44, gạch `Hairline(.panelDivider)` dưới (editor-look D2, 2026-12-12) | Nhãn nhóm chữ in hoa xám đứng một mình | `ToolPanelHeader.swift` |
| Chọn một-trong-nhiều tầng D | `ToolSegmented(items:, selection:, label:, labelStep:)` — rãnh 36 trắng 8 % bo `Radius.md`, đoạn 32 cách 2, đoạn chọn trắng 20 % nổi bóng; nhãn 15 ở Video, 12 ở Upright của Sửa ảnh (editor-look D4) | Hai hàng chip bằng nhau cho một lựa chọn | `ToolSegmented.swift` |
| Hàng trong panel tầng D | `EditorValueSlider` / `EditorPlainSliderRow` (thanh trượt), `EditorToggleRow` (bật tắt), `EditorGroupHeader` (tiêu đề nhóm), `EditorTextButtonStyle` (nút chữ) | `Slider`, `Toggle` trần trong panel tối | `EditorValueSlider.swift`, `EditorPanelRows.swift` |
| Chip trong panel tầng D | `EditorChipButtonStyle(isSelected:)` · `EditorPanelChipStrip` (dải chip) | capsule tự tô | `EditorChips.swift` |
| Con trỏ thanh trượt tầng D | Vạch trắng 4×18 bo tròn, bóng đen 55 % r4 (`EditorLayoutMetrics.editorSliderCursorWidth/Height`), như playhead Video Studio (editor-look D1) | Núm tròn trắng kiểu `Slider` mặc định | `EditorValueSlider.swift` |
| Nút chính, thanh đáy | `.primaryAction(.prominent\|.secondary\|.destructive)` — capsule 50 · `.themeActionBar { }` | `frame(minHeight: 50)` + `.bordered` | `ActionBar.swift` |
| Trạng thái rỗng | `ThemeEmptyState` (init như `ContentUnavailableView`) | VStack glyph + chữ tự dựng | `ThemeEmptyState.swift` |
| Mặt, list, số trong hàng | `.panelBox()` · `.themedList()` · `.readoutValue()` | `.background(panel)` + `overlay(stroke)`, viền quanh khối | `Surfaces.swift` |
| Theme trong `ButtonStyle` / `ToggleStyle` | `ThemeReader { theme in … }` | màu tĩnh trong `makeBody` | `ThemeReader.swift` |

Thành phần lớn hơn, theo màn (lưới ảnh, thanh chọn, kính, card biểu đồ, thẻ tiến trình…) ở §9.

### 2b.4 Luật máy: `Tools/design-lint`

- Quét `ShotDex/` trừ `SKIP_DIRS` của tool — `Core/Theme`, `Core/Components`, `App/Theme`, `App/Glass` (nơi được phép vẽ tay) và bản
  thử `Features/DesignTrial` — theo 14 luật — `Tools/design-lint --rules` in danh sách kèm cách sửa (nguồn duy nhất, không chép ra đây).
- **Ratchet**: `docs/design/lint-baseline.txt` đếm vi phạm cũ theo (luật, file); số đó chỉ được giảm. Hook Stop
  (`build-check.py`) chặn **vi phạm mới** trong file phiên vừa sửa và tự ghi baseline nhỏ hơn khi số giảm (commit kèm).
  Không bao giờ nâng baseline; chỉ file bị dời chỗ được ghi lại (`--update-baseline`, tổng mỗi luật không tăng).
- **Ngoại lệ một chỗ**: `// design-lint: allow <luật>[,<luật>] — lý do` ngay dòng đó hoặc dòng chú thích phía trên; lý do
  bắt buộc. Ngoại lệ cả file (dữ liệu demo, màu hệ thống cố ý) ở `docs/design/lint-exceptions.txt`, mỗi dòng có lý do.
- Thấy mình sắp viết `allow`: trước hết hỏi thành phần nào ở §2b.3 làm được, hay theme thiếu vai trò (§2b.2 bước 5).

---

## 3. Màu

(Số mục 4 bỏ trống: code, FS và thông báo lint trỏ tới §3.1–3.4 theo nghĩa màu.)

### 3.1 Accent

```swift
@Environment(\.appAccent) private var accent   // view thường
theme.accent                                    // @Environment(\.theme), không còn static
```

Accent cũng là **tint của cả app** (người dùng 2026-10-12): `ShotDexApp` đặt `.tint(AppAccent.color)` ở gốc và `tintColor`
cho mọi `UIWindow`, nên nút, link, công tắc (track bật), picker, menu hệ thống đều màu accent, không còn xanh iOS hay
xanh lá. Hành động phá huỷ vẫn đỏ qua `role: .destructive`. Không đặt lại `.tint(.blue)`/màu xanh ở màn nào. Ngoại lệ: Video Studio đặt `.tint(.white)` ở gốc (accent chỉ cho Export, §3.3); công tắc của nó là công tắc trắng của editor trên phone/Duo, và ở cột kiểu Mac của iPad vẫn là công tắc hệ thống xanh lá như board F6_IP_PencilTrim (màu bật quen thuộc của iOS — trắng trên rãnh hệ thống 51×31 sẽ trùng màu núm). Settings **không** còn là ngoại lệ (người dùng 2026-12-11, theo mọi board Settings): công tắc và nút chữ trong Settings màu accent như phần còn lại của app; `settingsSheet` đặt `.tint(AppAccent.color)` (luật tint hệ thống của FS-08.01b AC-9 / row 29o đã bỏ). Trên iOS 26 Done/Save là nút tròn kính accent; trước iOS 26 `ToolbarConfirmButton` là nút chữ, nên chữ màu accent (giống Done). Trên Mac nút đó là nút mặc định `MacPushButtonStyle(isDefault: true)` (nền accent, MAC_STYLE).

**Một màn, một nút accent** (người dùng 2026-10-12: "một màn hình không nên có 2 button cùng màu accent"). Nền accent
(đặc hoặc nhạt kiểu `.bordered`) chỉ dành cho **một** hành động chính của màn: Done, Save, Start, Choose “…”. Trên iOS 26,
nút `.confirmationAction`/`.borderedProminent` ở toolbar đã là nút đó. Mọi thứ khác bấm được trên cùng màn không mang nền
accent: chip/segment/tab đang chọn dùng kiểu trung tính (nền card + bóng hoặc `.tint(.primary)`, chữ đậm), nút phụ dùng
`.bordered` `.tint(.secondary)` hoặc kính. Chữ/icon màu accent (link, `Choose…`, dấu ✓) vẫn được, vì không có nền. Không
tính là nút: công tắc bật, badge chọn ảnh trong lưới, chart. Thanh, vòng và spinner tiến độ **không** bao giờ accent
(Darkroom 18i, D2): `.progressTint()` — `theme.textPrimary` trên màn duyệt, `.progressTint(.tool)` trắng ở tầng D;
spinner trong nút accent dùng `theme.onAccentFill`. Người dùng chốt giữ amber (2026-10-13): ngày
đầu/cuối đang chọn trong lịch Date Range (như lịch iOS), dòng menu đang trỏ và dòng đang chọn trong bảng trên Mac
(MAC_STYLE), và nền amber nhạt chỉ để trang trí, không bấm được (ô icon Empty Library/Onboarding/Ingest, bong bóng chat của
người dùng và pill trạng thái ở Support, vùng thả Set Aside của Collage).

Không dùng `Color.accentColor`, không dùng `.orange` (cảnh báo là `theme.warning`), không hardcode `#EB9526`. Đọc `theme.accent` (chữ, glyph), `theme.accentFill` + `theme.onAccentFill` (nút có chữ), `theme.selection` + `selectionWidth` (viền chọn); `AppAccent` chỉ còn ở nơi không đọc được environment (UIKit, gốc app). Trong `ButtonStyle` cần accent thì truyền vào qua init, vì `@Environment` không resolve trong `makeBody`.

### 3.2 Bảng màu tầng A/B/C

**Màu chữ/nền ở tầng A–C đọc từ `@Environment(\.theme) private var theme`**; không gọi `Color(.label)`,
`Color(.secondaryLabel)`, `.systemGroupedBackground`, `.secondarySystemBackground`, `Color.accentColor` trực tiếp —
đổi theme là thay một giá trị ở gốc. `List`/`Form` thêm `.themedList()`. UIKit đọc `theme.uiColor(_:)` / `theme.uiLabel(_:)`:
`UIViewRepresentable` đọc `@Environment(\.theme)`, cell nhận `theme` từ coordinator. System color chỉ còn cho màu trạng thái và fill
chưa có vai trò (`.systemFill`, `.secondarySystemFill`).

| Vai trò | Token |
| --- | --- |
| Nền màn hình, nền sheet | `theme.page` |
| Nền card/section, hộp | `theme.surface` (`.panelBox()`) |
| Ô nổi trong sheet, popover | `theme.raised` |
| Nền badge, nút tròn nhỏ | `theme.fill` |
| Nền control phụ | `.secondarySystemFill` |
| Chữ chính / phụ / mờ | `theme.textPrimary` / `textSecondary` / `textTertiary` |
| Đường kẻ | `theme.hairline` (`Hairline()`) |
| Phá hủy, lỗi | `theme.danger` (chữ lỗi, tint nút huỷ; Darkroom #EF6F63) |
| Thành công | `theme.success` (Darkroom #7FC78E) |
| Cảnh báo | `theme.warning` (Darkroom #E8C25A, vàng — tách khỏi cam accent) |

Ba vai trò trạng thái, dịu hơn green/orange/red hệ thống (user 2026-12-06, `.planboard/darkroom-18i` D1); theme sáng
dùng màu hệ thống. Màu trạng thái luôn đi kèm chữ hoặc glyph (chấm, tam giác, dấu check) — không chỉ màu, vì vàng cảnh
báo và cam accent gần nhau với người khó phân biệt màu. Giữ màu hệ thống: swipe action, ô icon màu của Settings. Là dữ liệu, không phải trạng thái: ghim bản đồ, sao đánh giá.

### 3.3 Bảng màu tầng D

Chỉ dùng token `theme.tools.*` (chrome): `background`, `panel`, `panelSolid`, `panelDivider`, `stickyHeader`, `control`, `sliderTrack`, `hairline`, `secondaryText`, `dimText`, `glyphIdle` (ô công cụ chưa mở, trắng 38%), `glyphDisabled` (glyph không dùng được lúc này, trắng 28%), `chipSelected`/`chipIdle` (chip panel chọn/không, trắng 20/6 %), `sliderFill` (vệt slider, trắng 50 %), `trackChip` (chip trung tính, trắng 8 %), `maskRow`, `activeRow`, `glass`, `glassLight`, `glassStroke`, `floatingPlate` (tấm tối nổi trên video/timeline: đĩa play, nhãn trim, thẻ phím tắt — một giá trị, 24/24/26 92 %), `thumbnailWell` (ô thumbnail đang tải, trắng 6 %). Màu dữ liệu: `DataColors.*` (`histogram*`, `clipping`, `shadowClipping`, `timelineSelection`, `timelineSelectionInk`, `timelineSelectionText`, `timelineDestructive`, `timelineBeat`, `timelineBeatInk`, `timelineSpeech`, `timelineSpeechInk`; máng slider màu `saturationTrough`/`temperatureTrough`/`tintTrough`/`luminanceTrough`/`balanceTrough`; xám trung tính của color grading `neutralWheel`/`wheelCentre`, chấm kênh tổng `compositeChannel`, vòng loupe chưa đọc `unreadSample` — nói về tông của ảnh nên không đổi theo theme). `ButtonStyle`/`ToggleStyle` không giữ được `@Environment`: đọc theme qua `ThemeReader { theme in … }`. Màn công cụ gắn `.toolsColorScheme()`, không viết tay `.preferredColorScheme(.dark)`.

`timelineSelection` (`#57BFD1`) chỉ dùng cho **trạng thái chọn trong Video Studio timeline** (clip/băng/overlay đang chọn trên timeline) — cố ý khác accent và khác trắng của panel. `timelineDestructive` (`#FF6B5E`) là glyph phá hủy trong panel ngữ cảnh Video Studio.

**Màn công cụ một nút cam** (Darkroom 18i, D8, 2026-12-06): Resize, Compress Videos, Focus Stack/Stack Exposures, Panorama — accent chỉ ở nút của bước chính (Resize/Compress/Save/Continue), chữ đen `AppAccent.onFill` trên nền cam. Nút phụ (Done của Retouch, Retouch, Retry) chữ trắng, mờ `dimText` khi tắt; Retry dạng viên là `theme.tools.control`. Toggle và vòng chọn giữ accent vì là trạng thái, không phải nút. **Sheet mở từ editor tối như editor** (D9): Save Edit và báo cáo nhập Look mang `.toolsColorScheme()` (cả lối Video Studio).

*(đã bỏ 2026-12-27)* **Panel Video Studio giống panel sửa ảnh** (người dùng 2026-11-26, row 20d5; mọi thiết bị): accent chỉ ở **một nút chính — Export** (đĩa/pill Export, nút "Export for …" trong panel Export). Mọi thứ đang chọn / đang bật khác là **trắng**, đúng như panel sửa ảnh (FS-03.12):
- chip/ô lựa chọn (Motion, Animate In/Out, căn lề, B/I; hàng cửa sổ mask đang chọn cũng dùng `chipSelected`): chữ/glyph trắng trên `chipSelected` (trắng 20 %) khi chọn, `chipIdle` (6 %) khi không, `r-sm` (`videoChoiceTile`);
- chip đặc (Speed, Input, dải màu Color Mixer, nút trong `EditorChipButtonStyle`, ô chuyển cảnh): nền trắng, chữ đen;
- vòng chọn: **`.selectionRing`** (amber 2pt, như mọi màn — D4, user 2026-12-05) — swatch màu chữ cách đĩa `AppTheme.Size.selectionRingGap` (3,5); ô chuyển cảnh đã có transition vẫn là vòng trắng chỉ báo, cách chip cùng khoảng đó (`VideoStudioMetrics.transitionRingGap`); ô Look cách 2pt;
- slider: vệt từ điểm nghỉ tới con trỏ là `sliderFill` (trắng 50 %; cao 3 trong panel ảnh, 4 ở thanh tầng D khác), không glow, **ở mọi tool tầng D** — `EditorValueSlider` không còn vệt accent (D4 tierd-unify, 2026-12-08). Hàng có điểm nghỉ (`restValue`) mà đã rời điểm nghỉ: chấm trắng 5pt trước nhãn, nhãn và số trắng đậm (`EditorTheme.rowLabelEdited`/`rowValueEdited`); chấm treo trong lề trái nên chữ không xê dịch; VoiceOver đọc thêm "edited"; `editorUsesNeutralSelection` không còn đụng tới slider;
- công tắc: phone/Duo dùng `EditorSwitchToggleStyle` (bật = rãnh trắng, núm tối); cột kiểu Mac của iPad giữ công tắc hệ thống xanh lá (`VideoSwitchStyle`);
- nút chữ (Reset, Apply to All — `VideoTextButtonStyle`, trắng 28 % khi không dùng được — Track Forward, +, Done của trình nhập chữ toàn màn), con trỏ nhập chữ, thanh tiến độ (Export, Track), khung chọn overlay trên khung hình, vạch snap, khoá rãnh (đĩa trắng, glyph đen), nhạc đang phát/đã chọn, font gần đây đang chọn: trắng. Gốc `VideoStudioScreen` đặt `.tint(.white)` để control hệ thống (spinner, nút chữ, nút alert) không lấy amber của app.
- Panel Look có **một** hàng mục Presets · My Looks · LUTs · Adjust · Color (iPhone/Duo: chip ôm chữ, đệm ngang 8, cách 8, cao 30 — Duo 28, `r-sm`, cuộn ngang và tự cuộn tới mục đang chọn khi thiếu chỗ; iPad: segmented 5 ô chữ 13, khối look của clip chỉ ba kho Presets · My Looks · LUTs) — không xếp hai hàng tab chồng nhau.
- Hàng phân đoạn (Apply to và mục của Look, mức Beats và Ducking, Speed dạng segment ở cột iPad) cũng là trắng 20 % trên 6 % (hoặc trong khung `r-md`). Mute của rãnh bật là glyph đỏ `timelineDestructive` trên đĩa 10 % — trạng thái phá huỷ, không phải "chọn".
- Hai cỡ "đang chọn", như editor: ô có glyph (Motion, Animate, căn lề, B/I, tab) dùng trắng 20 %; chip chữ nhỏ trong một hàng (Speed, Input, dải Mixer, node, kiểu chuyển cảnh, font) dùng trắng đặc chữ đen — như thanh công cụ của editor.
Còn lại không phải nút: nhịp nhạc/tiếng người/chọn timeline giữ ba màu riêng ở dưới. Editor ảnh và Collage vẫn còn amber ở con trỏ nhập chữ, nút Done của trình nhập chữ toàn màn, chip font gần đây đang chọn và vạch snap của lớp chữ (chưa đổi — ngoài phạm vi row 20d5).

*(đã bỏ 2026-12-27)* **Ba màu riêng của Video Studio timeline, mỗi màu một nghĩa** (FS-12.11–12.14, chốt 2026-10-03): `timelineSelection` #57BFD1 = *đang chọn* (chữ trên nó `timelineSelectionInk` #0B2A30 — pill "3 selected", huy hiệu ✓ của nhóm); `timelineBeat` #FFD60A = *nhịp nhạc* — vạch nhịp, pill dính nhịp, núm slider đang dính, mũi tên Cut to Beat (chữ trên nó `timelineBeatInk` #1A1500); `timelineSpeech` #5E9CFF = *tiếng người* — đoạn có giọng của ducking, nhãn Voice, phụ đề (chữ trên nó `timelineSpeechInk` #06142E). Chỉ trong Video Studio; không dùng cho nghĩa khác, và accent #EB9526 vẫn chỉ ở Export.

Thiếu token thì **thêm vào `ToolsPalette` (chrome) hoặc `DataColors` (dữ liệu)**, không viết `Color(white: 0.13)` trong file feature.

### 3.4 Biểu đồ

Chỉ dùng token trong `ChartPalette`; không tự chọn màu series. Hai trường hợp (chốt 2026-10-04, kiểu "C"):

- **Một chuỗi** (cột, histogram, danh sách thanh, một đường): chỉ một sắc accent. Mark thường dùng `ChartPalette.quiet` (accent 38% sáng / 45% tối); mark đáng chú ý (lớn nhất, đang chọn) dùng `ChartPalette.emphasis` (accent đầy) và có nhãn giá trị. Tô phẳng, không gradient, không rãnh xám dưới thanh. *Vì* biểu đồ phải trả lời "cái nào?" trong một cái liếc, và không được tranh màu với ảnh.
- **Nhiều chuỗi / donut**: `ChartPalette.colors` theo thứ tự, accent đứng đầu, không quay vòng — chuỗi thứ 7 trở đi gộp vào "Other". Bảng màu đã qua bộ kiểm mù màu và độ tách trên nền sáng lẫn tối; ≥ 2 chuỗi luôn có legend, chữ không bao giờ mang màu series.


---

## 5. Bo góc (radius scale)

Chỉ dùng 5 giá trị. `style: .continuous` là bắt buộc cho mọi `RoundedRectangle`.

| Token | Giá trị | Dùng cho |
| --- | --- | --- |
| `r-sm` | **8** | Chip nhỏ, badge, thumbnail nhỏ, mọi ô nhập chữ (`.themedTextField`) — Darkroom bo panel 8, ô nhập theo |
| `r-md` | **12** | Card, preset chip, hàng danh sách tùy biến |
| `r-lg` | **16** | Section/panel, khung preview, chart card |
| `r-xl` | **22** | Thanh kính nổi (selection bar, action bar) |
| `r-2xl` | **28** | Panel kính lớn (metadata panel, sheet kính) |
| `Capsule` | — | Pill, token filter, tab bar, nút tròn |

Thumbnail trong lưới ảnh: vuông, không bo (do `PhotoGridCollectionView` quản lý).

Viết `RoundedRectangle.app(AppTheme.Radius.md)`, không gõ số. Hộp chứa ô chọn: ô bên trong bo = bo hộp − đệm (hộp `r-md` đệm 2 → ô `r-cell` 10). Nhãn nhỏ trên ảnh/timeline (giờ, tốc độ, loại file) bo `PhotoOverlayPillMetrics.tagRadius` 4. **Ngoại lệ có lý do (được gõ số):** bo ≤ 4pt là *dấu vẽ*, không phải bề mặt — vạch slider, tay cầm trim, thanh meter, playhead; và hình minh hoạ vẽ theo tỉ lệ trong một glyph (ô mask trong `EditorMaskPanels`). Mọi bề mặt (thẻ, ô, thumbnail, nút, panel, nền icon) dùng thang trên; thumbnail nhỏ 28–44pt là `r-sm`.

*(đã bỏ 2026-12-27)* **Ngoại lệ có tên — timeline Video Studio.** Băng timeline cao 28–32pt, thang chung quá lớn. Chỉ trong `Features/VideoStudio/`:

| Token | Giá trị | Dùng cho |
| --- | --- | --- |
| `r-track` | **6** | băng clip/chữ/lọc/nhạc, ô chuyển cảnh, nút thêm trên rãnh |
| `r-cell` | **10** | ô lệnh trong dải lệnh inspector, ô chọn trong hộp `r-md` đệm 2 (Motion, căn chữ, Desk) |
| `r-export` | **19** | pill Export |

Định nghĩa trong `VideoStudioMetrics` (`trackRadius`/`commandCellRadius`/`exportPillRadius`). **Không** dùng ba giá trị này ở màn khác. Ngoại lệ duy nhất: `r-track` cho ô filmstrip 44pt của editor trên iPhone (FS-03.13d §2, `EditorLayoutMetrics.filmstripCellRadius`) — cùng lý do, một dải ô nhỏ trên nền panel.

---

## 6. Khoảng cách và kích thước

- **Spacing scale:** 4 / 8 / 12 / 16 / 20 / 24. Không dùng 6, 10, 14, 18 cho khoảng cách.
- Viết `AppTheme.Spacing.*`, không gõ số; giá trị lệch thang làm tròn **xuống** (6→4, 10→8, 14→12, 18→16). Lề ngang của hàng trong panel tầng D (editor, Collage, Video Studio) là `AppTheme.Size.toolPanelMargin` — **14** (Darkroom 18i, D10, 2026-12-06: panel công cụ chật, giữ 14); đổi thì chỉ sửa một số đó.
- Vùng chạm và chiều cao điều khiển 44 viết `AppTheme.Size.minTouch`; hàng danh sách 52 viết `AppTheme.Size.rowMinHeight`; nút kính tròn 52 viết `AppTheme.Size.glassButton`; pill gợi ý/HUD kính nổi trên nội dung (HUD pinch Duplicates, gợi ý trên bản đồ) cao 36 viết `AppTheme.Size.hudHeight` (khác pill toolbar Mac 36). Số trùng nhưng nghĩa khác thì giữ số hoặc đặt hằng riêng: thumbnail 44, ô/tile 52, dải cuộn 52, cột chữ số, vạch chia, thanh tiêu đề 52, hàng 60 (`settingsRowMinHeight` chỉ cho Settings), cột 720 của trình sửa widget trên iPad (`settingsEditorColumnWidth`, hẹp hơn cột chi tiết Settings 840 — `List` ở đó chạy dưới sidebar nổi, nên lề cột tính thêm safe-area inset), hằng trong `*Metrics`/`Domain`.
- **Lề ngang màn hình:** 16 (tầng A/B), 14 (tầng D panel, `toolPanelMargin`), 20 (chrome nổi tầng C).
- **Chiều cao chạm tối thiểu:** 44×44; hàng danh sách (`ThemeRow`) **52** (`AppTheme.Size.rowMinHeight`). Nút tròn kính: **52×52** (`GlassIconButton`). Nút tròn nhỏ của màn duyệt (tầng A–C: `+` đầu section, ✕ của thẻ): **vẽ 32** (`AppTheme.Size.compactButton`), chạm 44 (`CompactIconButton`). Nút icon trong action bar tối: **40×40** trong capsule padding 4.
- **Nút hành động chính (full width):** `PrimaryActionButtonStyle`, cao **50** (`AppTheme.Size.primaryActionHeight`), **Capsule** (không `r-md`), chữ `.headline`. Sheet kiểu Mac trên iPad (Unlock hai cột) truyền `height: Size.minTouch` 44 — `.primaryAction(.prominent, height:)`.
- **Pill / token:** cao **28** (tầng D, `EditorPillLabel`) hoặc **32** (tầng A/B). Đó là chiều cao **vẽ**; vùng chạm vẫn 44 — chip, pill và nút 28–32pt của tầng D giữ hình và lấy target 44 bằng `minimumHitTarget(drawnHeight:)` (`Features/Shared/HitTarget.swift`), không phóng to (DUO_LOOP 22b, 2026-11-13).
  - *Ngoại lệ đã ghi (row 20d3):* chip Speed của panel clip (phone/Duo, vẽ 30) nằm ở dòng đầu scroll view — scroll view không nhận chạm trên mép nó — nên vùng chạm nở **lệch**: lên 4, xuống 10 (dòng vẽ đè dòng dưới bằng `zIndex`), ngang 3,5 (`VideoStudioMetrics.speedChipTouchGrowth`), thay vì `minimumHitTarget` đối xứng. Inset né góc bo của màn trong Duo (đầu panel có ✕/✓ ở góc trên phải — Music, phiên Look, Export — xuống 11, vào 20 từ mép phải màn (cột sát mép); `VideoStudioMetrics.CornerPanelHead`, rows 20d3/20d4) đo theo đường cong màn, không theo thang khoảng cách.
  - *Dải mờ báo cuộn ngang* (hàng lệnh, ô MOTION): 32pt về đúng màu nền panel (`panelSolid`), chỉ ở mép đang che nội dung (`VideoOverflowScrollRow`); hàng vừa chỗ thì không có.
- *(đã bỏ 2026-12-27)* **Công tắc Video Studio** (row 20d5): phone/Duo vẽ 44×26 (`EditorSwitchToggleStyle`, cả hàng là vùng chạm); cột iPad kiểu Mac giữ công tắc hệ thống 51×31. Không bao giờ accent.
- **Segmented control:** cao **32**, container `r-sm`+2.
- **Khoảng trống đáy cho chrome nổi:** `AppTheme.Size.bottomChromeClearance` — **8** trên iOS 26 (thanh tab native tự chừa safe area), **100** trước 26 (tab bar tuỳ biến nổi đè lên nội dung). Màn hình cuộn nào cũng dùng token này, không tự viết nhánh `#available`.
- **Sidebar màn cài đặt:** `AppTheme.Size.settingsSidebarWidth` = **320**, với `settingsSidebarWidthMin` = **280** và `settingsSidebarWidthMax` = **360** (dùng qua `.navigationSplitViewColumnWidth(min:ideal:max:)`). Cả ba đều có tên vì viết 280/360 thẳng trong file feature là đúng thứ mục này cấm. Con số đo từ Settings của iPadOS: 320pt ở cả iPad 11" dọc 834pt lẫn iPad 13" ngang 1376pt. Xem §10.1f.

---

## 7. Chữ

### 7.1 Tầng A/B/C — dùng font ngữ nghĩa

`.largeTitle` (title màn hình gốc) · `.headline` (tiêu đề section, nhãn Toggle) · `.body` (nội dung) · `.subheadline` (phụ) · `.footnote` (ghi chú, cảnh báo) · `.caption`/`.caption2` (nhãn dưới thumbnail).

Không viết `.font(.system(size:))` ở tầng A/B/C trừ khi khớp glyph với icon (ví dụ `GlassIconButton` dùng size 18 medium — đã là chuẩn).

### 7.2 Tầng D — dùng token `EditorTheme`

**Thang chữ `EditorTheme.Step`** (Darkroom 18i, D11, 2026-12-06) — mười một cỡ cố định: `micro` 9 · `tiny` 10 · `caption` 11 · `footnote` 12 · `body` 13 · `callout` 14 · `subhead` 15 · `button` 16 · `headline` 17 · `title` 19 · `display` 22. Viết `EditorTheme.font(.body, weight:)`. `EditorTheme.font(size:)` vẫn nhận số (biểu thức, biến) nhưng **nắn xuống** bậc gần nhất trong khoảng 9–22 (11,5 → 11, 18 → 17, 20 → 19); ngoài khoảng đó (glyph 24–32, chữ số badge 8–8,5) vẽ đúng số. **Glyph tính theo đĩa/hộp chứa nó** (`disc * 0.38`, glyph trong đĩa 28) và chữ xem trước nội dung (caption gõ thẳng lên ảnh) viết `EditorTheme.glyph(size:)`: vẽ đúng số, không nắn, để giữ tỉ lệ với đĩa. Đổi một bậc = đổi một số trong `Step`. Board tầng D (editor, Video Studio, Collage — board `PH01…`, `P*`, `IP*`/`IPP*`/`IL*`, `DI*`/`DIP*`/`DC1…`) vẽ theo cùng thang; board màn thường (tầng A–C) giữ cỡ chữ hệ thống.

Token: `panelTitle` title semibold · `groupLabel` caption bold · `rowLabel` footnote · `rowValue` caption mono · `tabLabel` tiny · `pillLabel` caption semibold · `maskTitle` callout semibold · `maskSubtitle` caption.

Cỡ chữ không có token thì viết **`EditorTheme.font(size:weight:design:)`**, không viết `.system(size:)` — editor, Collage, Video Studio, Watermark đều đi qua hàm này (3.3d, 2026-12-06): một điểm chặn để lint cấm `.system(size:)` ở tầng D, và chỗ đặt design/scale chung cho cả app. Nó là hàm tĩnh, không đọc được theme trong environment, và nắn mọi cỡ trong khoảng 9–22 về thang `Step` ở trên. Chữ vẽ **vào** ảnh/video (overlay, watermark, preview font người dùng chọn) là nội dung, không đi qua nó. Tầng A–C chỉ còn `.system(size:)` cho glyph khớp icon (§7.1) và chữ cỡ cố định trên ảnh (§1, `PhotoOverlayPill`).

Tiêu đề nhóm trong panel công cụ = **`.toolCaps()`** (11 bold — bậc `caption`, giãn 1.1, `secondaryText`, chữ hoa) — một kiểu cho editor, collage, Video Studio, merges, slideshow (D3, 2026-12-05; trước đó Video Studio có 11 semibold `dimText` và 11 bold trắng 70 %). Chip, badge, pill không phải tiêu đề, không dùng nó.

### 7.3 Số liệu

Mọi con số thay đổi theo thời gian thực (%, MB, đếm tiến trình, EXIF) dùng `.monospacedDigit()`.

---

## 8. Icon

**App icon** (người dùng chốt 2026-11-27, concept "Card"): thẻ ảnh nghiêng −6° (ảnh tối + mặt trời cam) với ba
thanh thông số (máy, ống, thanh cam = khớp bộ lọc) trên nền cam gradient. Nguồn duy nhất là
`ShotDex/AppIcon.icon` (Icon Composer, Liquid Glass) — dùng chung cho iOS và Mac; Xcode tự sinh PNG cho
iOS 17–25 / macOS cũ. Layer SVG sinh từ `Tools/appicon/make_layers.py`, `icon.json` (nhóm, kính, màu
dark/tinted) sửa tay; `Tools/appicon/make` dựng lại layer + LaunchLogo. Không thêm lại `AppIcon.appiconset`.
Bản tối: hệ thống tô thẻ thành cam, thanh khớp lọc thành kem; tinted: thẻ xám trung tính, mặt trời + thanh
khớp lọc trắng (sáng nhất).

- Chỉ dùng **SF Symbols**. Không dùng ảnh PNG cho icon.
- Kích thước: 18 medium (nút chrome), 17 medium (tab bar), 20 (hàng danh sách), 13/11 semibold (pill tầng D).
- **Từ điển icon dùng chung** — không được đổi ở từng màn hình:

| Hành động | Symbol |
| --- | --- |
| Share | `square.and.arrow.up` |
| Delete | `trash` |
| Compare | `rectangle.split.2x1` |
| Compress / Resize | `arrow.down.right.and.arrow.up.left` |
| Collage | `rectangle.split.2x2` |
| Thêm vào album | `rectangle.stack.badge.plus` |
| Nhân bản | `plus.square.on.square` |
| Export EXIF | `doc.badge.arrow.up` |
| Export… (ra folder trong Files, ổ ngoài, server đã lưu — FS-03.07b) | `square.and.arrow.up.on.square` |
| Thêm hành động | `ellipsis` (menu) |
| Lưu về Photos | `arrow.down.circle.fill` |
| Crop | `crop` |
| Duplicates (utility) | `square.on.square` |
| Upload to Server / Uploaded to Server | `server.rack` |
| Source ▸ (menu lọc Library, mọi loại nguồn) | `photo.stack` — glyph của Settings › Sources; `externaldrive`/`server.rack`/`folder` chỉ dành cho một loại nguồn |
| Đã lên server (glyph trên ô lưới) | `externaldrive.fill.badge.checkmark` |
| Folder trên server / New Folder (màn duyệt server) | `folder` (ô: `folder.fill` tint) / `folder.badge.plus` |
| Import to Library (ảnh trên server → Photos) | `arrow.down.circle` (cùng "Lưu về Photos") |
| Icons / List (màn duyệt server) | `square.grid.2x2` / `list.bullet` |
| Add to / Remove from Collections (folder server thành ô Network) | `plus.rectangle.on.folder` / `folder.badge.minus` |
| Ô Network trong Collections (dấu "đây là folder trên server") | `externaldrive.connected.to.line.below` trong đĩa tối góc trên-phải bìa |
| Máy tìm thấy trong mạng: laptop / Mac để bàn / NAS / PC (quét cổng 445) | `laptopcomputer` / `desktopcomputer` / `externaldrive.connected.to.line.below` / `pc` |
| Rescan / làm lại | `arrow.clockwise` |
| Bản gốc chỉ có trên iCloud (panel info của viewer, ô filmstrip editor) | `icloud` — viewer: 14 semibold `.secondary` ở mép phải hàng tiêu đề panel info; filmstrip: 9 semibold trắng trong đĩa 16pt đen 55% góc trên-phải ô |
| iCloud không phản hồi / tải thất bại | `exclamationmark.icloud` `theme.warning` (viewer 14 semibold; thẻ `OriginalDownloadModal` 28 medium) |
| Đang tải bản gốc từ iCloud | `ICloudDownloadRing` (vòng quanh `icloud` 9 semibold) — viewer **22pt** (đứng riêng góc trên-phải khi zoom), filmstrip **16pt** tint `theme.accent`; không ghi số, VoiceOver đọc % |
| RAW mà iOS không đọc được | `exclamationmark.triangle.fill` — ô lưới: trắng 10 semibold, **đứng đầu** hàng glyph trạng thái; viewer: 14 semibold `.secondary` trong hàng tiêu đề panel info, bên trái glyph iCloud, nút 44pt mở card |
| Mục lọc Unsupported RAW | `exclamationmark.triangle` |
| Sao rating | `star` / `star.fill` |
| Pick | `flag.fill` |
| Reject | `xmark` |
| Cull | `flag.2.crossed` |
| Caption & Keywords (selection ⋯, FS-02.07) | `tag` |

Adjustment icon lấy từ `PhotoAdjustmentKind.systemImage`; mask icon từ `PhotoMaskComponentKind.systemImage`. Không tự chọn lại.

---

## 9. Component dùng chung (bắt buộc tái sử dụng)

Thành phần nền theo theme (đường kẻ, nhãn, hàng, badge, nút, empty state…) ở **§2b.3**. Bảng dưới là thành phần lớn hơn.

| Cần gì | Dùng cái này | File |
| --- | --- | --- |
| Panel kính nổi | `GlassPanel(cornerRadius:)` | `App/Glass/GlassPanel.swift` |
| Nút tròn kính | `GlassIconButton` | `App/Glass/GlassIconButton.swift` |
| Tab bar | `LiquidGlassTabBar` | `App/Glass/LiquidGlassTabBar.swift` |
| Nền kính cho shape bất kỳ | `.glassBackground(_ shape:)` | `Library/SelectionBarViews.swift` |
| Kính trong editor tối | `.editorGlass(cornerRadius:…)` (rounded rect) hoặc `.editorGlass(_ shape:)` (circle/capsule) | `Core/Components/EditorTheme.swift` |
| Pill trạng thái trên ảnh | `EditorPillLabel` | `Core/Components/EditorTheme.swift` |
| Hàng slider có nhãn + giá trị | `EditorSliderRow` (thông số ảnh) · `EditorValueSlider` / `EditorPlainSliderRow` (dùng chung) | `Editing/EditorSliderRow.swift` · `Core/Components/EditorValueSlider.swift` / `EditorPanelRows.swift` |
| Lưới ảnh | `PhotoGridCollectionView` | `Shared/PhotoGridCollectionView.swift` |
| Thanh chọn nhiều ảnh | `SelectionBarViews` | `Library/SelectionBarViews.swift` |
| Card biểu đồ | `ChartCard` | `Statistics/ChartCard.swift` |
| Chip điều kiện lọc | `FilterTokenBar` | `Library/FilterTokenBar.swift` |
| Ô nhập khoảng số | `NumericRangeField` | `Shared/NumericRangeField.swift` |
| Ô nhập token gợi ý | `AutocompleteTokenField` | `Shared/AutocompleteTokenField.swift` |
| Section rule builder | `RuleBuilderSections`, `SmartAlbumRuleRow` | `Shared/`, `Albums/` |
| Thẻ tiến trình dạng modal (mọi tác vụ dài khoá màn: Resize, lưu hàng loạt, Panorama, Collage, Share tải gốc, stack) | `JobProgressCard` — rộng **380** màn rộng / 320 compact, đệm 20, `r-lg`; tiêu đề `.title3` semibold ("Resizing 2 of 5"), **chỉ một** thanh `ProgressView(value:)` rộng cả thẻ (chưa có tỉ lệ thì spinner lớn thay chỗ thanh — không bao giờ spinner cạnh thanh), một dòng `.footnote` phụ ("42% · About 2 min left"), Cancel hàng cao ≥ 44; kiểu `.editor` (`panelSolid`) hoặc `.system` (`theme.surface`); `.jobProgressScrim` nuốt chạm | `Shared/OriginalDownloadModal.swift` |
| Modal tải bản gốc iCloud trước khi Share | `OriginalDownloadModal` — dùng `JobProgressCard` kiểu `.system`, giữa safe area của scene (cover Duo không nằm dưới rail 84pt), trên `theme.scrim` (`jobProgressScrim()`); tiêu đề "Downloading 3 of 12 from iCloud", dòng phụ "42% · 24 MB"; kết cục (Share N · Retry · Cancel; hết chỗ + OK; danh sách bị bỏ) hiện **trong cùng thẻ**. Không kính, hai nhánh iOS như nhau | `Shared/OriginalDownloadModal.swift` |
| Dòng tải bản gốc trong màn xử lý của tác vụ (Resize, Collage) | `OriginalDownloadLine` — `ProgressView(value:)` + dòng `.subheadline` mono-digit "Downloading from iCloud · k of n · N%", đặt **trong** màn/modal xử lý sẵn có; không bao giờ mở modal mới | `Shared/OriginalDownloadModal.swift` |
| Card Insights đầu Statistics (tầng A) | `InsightsCard` — dáng `ChartCard`, không token riêng: `.secondarySystemGroupedBackground`, `r-lg`, đệm 16; header `Insights` `.headline` + menu `ellipsis.circle` (Hide Insights); tối đa 3 câu, mỗi câu = symbol `.secondary` + câu + chevron `.tertiary` khi mở Library đã lọc, **cả hàng** là vùng chạm; màn rộng chia 2–3 cột như dashboard, `Hairline` giữa câu (ngang) và giữa cột (dọc) | `Statistics/InsightsCard.swift` |
| Huy hiệu album ShotDex trên cover (FS-19.05 §6, AC-61; board `*_Collections`, `MAC_Collections`) | Glyph `square.on.square` trắng (semibold, ~12pt) trong **đĩa 24×24 màu `theme.overlayPill` (đen 55 %)** (`IconDisc`), góc **trên-trái**, cách mép 8 — cùng đĩa với badge ổ mạng của ô Sources; đĩa ghim/bánh răng smart album của Mac (22×22, góc trên-phải) vẫn đen 45 % (`MacShotDexAlbum.badgeOpacity`). Album ShotDex không ghim được, nên huy hiệu không bao giờ chung góc với ghim. Album ShotDex luôn đứng **trước** album Photos trong My Albums; hàng sidebar Mac dùng cùng glyph thay `rectangle.stack`, cũng đứng trước album Photos và chung trần 12 hàng của danh sách Albums. Không màu accent, không chữ trên cover | iOS `Albums/AlbumsScreen.swift` (`ShotDexAlbumToken.badgeSide`), Mac `Albums/MacShotDexAlbums.swift` (`MacShotDexAlbum.badgeSide/badgeOpacity`) |
| Hàng không nhận được trong danh sách chọn đích (Add to Collection / Add to Album) | Cả hàng (glyph, tên, số) ở **opacity 0.38** + `.disabled`; lý do một câu ở **footer** của nhóm (iOS) hoặc **dòng cuối** menu 11pt `secondaryLabel` (Mac: `MacPhotoMenu.noteItem`) — "Photos albums can only hold Photos Library items." Không ẩn hàng: người dùng phải thấy album vẫn ở đó và vì sao không thêm được. Menu Mac dùng trạng thái disabled của hệ (cùng độ mờ) | iOS `Shared/AddToCollectionSheet.swift`, Mac `Library/MacPhotoMenu.swift` |
| Đầu share sheet có cấp metadata (FS-08.06) | `ShareHeaderItem` — cấp nằm trong tiêu đề ("Name · Location removed"; nhiều ảnh thì chỉ cấp), ghi chú ở dòng hai ("Videos keep their metadata", "RAW files keep their location", "HEIC sent as JPEG", nối bằng ` · `); thêm hai hàng app `ShareLevelRow` cho hai cấp còn lại | `Shared/ShareLevelRow.swift`, `Shared/PhotoShareSheet.swift` |

**Kính: chỉ ba đường vào** — `GlassPanel`, `GlassIconButton`, `.glassBackground` / `.editorGlass`. Không viết `.background(.ultraThinMaterial, in:)` trực tiếp trong file feature mới.

Mọi helper glass phải giữ nhánh `if #available(iOS 26.0, *) { glassEffect(...) } else { ultraThinMaterial + shadow }` — không stroke (bỏ viền 2026-12-06); riêng `editorGlass` tầng D còn `glassStroke` (xem mục bỏ viền).

**Nút tròn/pill trong tầng D** (Video Studio, editor) dùng `.editorGlass(_ shape:)` — kính **tối**, không dùng `.glassBackground` (kính sáng tầng C, chữ trắng khó đọc trên nền tối). Màu glyph theo một quy tắc: **inactive** = trắng (`.white` / `.white.opacity(0.9)`), **active** = nền accent + glyph **đen**, **disabled** = `.white.opacity(0.28)`. **Trong photo editor và Video Studio, active = nền trắng + glyph đen** (FS-03.12; Video Studio từ row 20d5, 2026-11-26): accent chỉ còn trên Save / Export. Không trộn glyph accent với glyph trắng cho cùng một vai trò. Trạng thái **đánh dấu phá hủy** (nút Keep | Delete trên card Compare) = nền `theme.danger` + glyph trắng — bản phá hủy của "active", không dùng accent cho nó. Ảnh đã đánh dấu xoá: `.deleteMark` (§2b.3) — pane Compare lớn chỉ mang `TrashBadge` 28 không scrim, để ảnh vẫn so được.

---

## 10. Mẫu bố cục theo loại màn hình

### 10.1 Màn hình danh sách / cài đặt (tầng A)
`NavigationStack` → `List` (`.insetGrouped`) → `Section` có header chữ hoa nhỏ. Hành động phá hủy ở section cuối, màu `.red`. Nút cuối màn/sheet là `PrimaryActionButtonStyle` (`.primaryAction`), không dùng `.borderedProminent` trần; `.borderedProminent`/`.bordered` chỉ còn ở toolbar (`.confirmationAction`), nút nằm giữa nội dung và nút trong empty state.

### 10.1b Safe area ngang (2026-09-19)

**Không màn nào được `.ignoresSafeArea()` cả bốn cạnh.** Lưới ảnh muốn tràn lên dưới nav bar và tab bar thì dùng `.ignoresSafeArea(edges: .vertical)`; cạnh ngang phải giữ.

Lý do đo được trên **iPhone Duo** (iOS 27.1): màn ngoài rộng 466pt nhưng safe area chừa **84pt bên phải** cho dải hệ thống dọc (status bar + tab bar của OS nằm dọc ở đó). `LibraryScreen` bỏ qua cả bốn cạnh nên lưới trải 466pt trong khi app chỉ có 382pt — cột phải nằm **dưới** status bar và tab rail. Các màn lưới khác đã dùng `.ignoresSafeArea(edges: .bottom)` nên không dính.

Viewer là ngoại lệ có lý: **chỉ pager ảnh** tràn viền, còn chrome (nút đóng, action bar) nằm ngoài lớp đó và vẫn tôn trọng safe area.

*(đã bỏ 2026-12-27)* **Ngoại lệ có tên — dải 84 của Video Studio trên màn ngoài Duo** (2026-10-04, FS-12.07b): Video Studio ẩn status bar suốt màn, nên dải 84pt bên phải (x 382–466) không còn gì của hệ thống và **chỉ lớp dải công cụ** (`VideoStudioDuoCoverRail`) được đặt vào đó — 5 công cụ 64×56, Video Settings/Export hoặc ✕/✓. Nội dung (khung, transport, timeline, panel) vẫn nằm trong 382pt của safe area. Hai vùng trong dải vẫn cấm control: nắp y 0–72 (lỗ camera, góc bo trên — vẽ sọc chéo) và mọi thứ dưới y 600 (góc bo dưới, vạch home). Status bar hiện lại (alert hệ thống) là dải hết nhận chạm — rủi ro ghi ở FS-12.07b §8. Editor ảnh đặt cột công cụ **cạnh** dải chứ không trong dải (FS-03.17c §2, row 19b 2026-11-24: băng rộng hết 382 ở trên, cột 56 bên phải ảnh/panel 326, Save ở chân cột; trong công cụ 6 ô vẫn hiện — ô đang mở sáng, ô khác `theme.tools.glyphDisabled` và trơ cả với VoiceOver — ✕ kính 44 trên ✓ trắng 44 cách 12 thay chỗ Save); hai ngưỡng nhận diện màn ngoài (60 vs 84) đang chờ gộp (`REVIEW_QUEUE.md`).

**Thanh dọc của màn ngoài Duo — làm theo API của Apple** (2026-11-21, comment canvas Duo). Dải 84pt bên phải (x 382–466) là **vertical bar** của iOS 27.1 (`UITraitCollection.verticalBarEdge`): status bar dọc, nút Back, tab rail và nút toolbar. iOS không nhường dải này cho nội dung — `additionalSafeAreaInsets` âm bị bỏ qua, `List`/`Form` vẫn rộng 382 (đo trên sim) — nên **không** cố kéo nội dung vào đó và **không** tự vẽ cột nút. Mọi `ToolbarItem` Cancel/Done/Save… của sheet, full-screen cover và màn push bên trong chúng mang `.prefersVerticalBar()` (bọc `axisBehavior(.verticalPreferred)`, iOS 27.1): iOS tự xếp chúng dọc dưới status bar và Back (đo: ô đầu y 175, mỗi ô +60). Màn dưới tab view giữ mặc định — dải đã có tab rail. **Màn trong Duo cũng có thanh dọc** (đo 2026-11-23, FS-06.08 row 7b): status bar nằm dọc ở mép phải và ✕ / ✓ của sheet xếp dọc dưới nó (x 879, ô 48pt, y 120 / 180 — cùng chỗ Back và nút của màn push trên board `DI_*`), không ở thanh trên; board sheet của màn trong vẽ theo đó (mẫu: `DI_SmartAlbumEditor`). Ngoại lệ: màn có rail công cụ riêng trong dải (Resize, Compress Videos) giữ Cancel ở thanh trên — xem hàng "Nút trên dải phải của Duo màn trong". Không thanh dọc (iPhone, iPad, iOS < 27.1) thì modifier không làm gì.

**Cancel và nút xác nhận là nút role của iOS 26** (cùng ngày): `ToolbarCancelButton` (✕, `ButtonRole.cancel`, glyph đơn sắc) và `ToolbarConfirmButton` (✓, `ButtonRole.confirm`, nền accent do hệ thống vẽ), chữ cũ thành nhãn VoiceOver; iOS 17–18 vẫn hiện chữ. Không viết `Button("Cancel")` / `Button("Done")` trần trong toolbar của sheet — chữ bị cắt trong ô tròn của thanh dọc. Board: ✕ là vòng kính 44pt, ✓ là vòng accent 44pt (trong thanh dọc màn trong Duo: ô kính 48pt, vùng chạm hệ thống 38pt — đo row 7b) (tắt: vòng kính, ✓ xám); trên `DC_*` các nút đó nằm trong thanh dọc.

### 10.1c Màn rộng: nhiều cột, đừng phóng to (2026-09-19)

Nguyên tắc chung cho regular width (iPad, màn trong iPhone Duo 867pt): **màn rộng hơn = nhiều nội dung hơn, không phải nội dung to hơn.**

**Dashboard Statistics.** `StatisticsScreen` xếp `ChartCard` thành **các cột độc lập** (`HStack` các `LazyVStack`, spacing 16), **không** dùng `LazyVGrid`: lưới cho mọi ô trong một hàng chiều cao của ô cao nhất, nên một card KPI cạnh một bar chart để lại lỗ hổng đúng bằng chiều cao bar chart. Card chia vòng tròn theo index (`index % count`) nên giữ thứ tự đọc mà cột vẫn khít. Số cột = số card rộng ≥ **320pt** nhét vừa, chặn trong **2…3** — 2 cột ở iPad 11" dọc và màn trong Duo, 3 cột ở iPad 13" dọc và iPad ngang. Compact width (mọi iPhone) giữ nguyên `List` một cột. Edit mode cũng quay về `List` ở mọi size class, vì kéo-đổi-thứ-tự và nút xóa đỏ là affordance của `List`; thoát edit mode thì về lại cột.

**Chừa chỗ cho chrome nổi ở đáy.** Nội dung cuộn phải kết thúc **cách tab bar nổi một khoảng**, không dừng sát nó: bottom inset của scroll view dừng đúng ở tab bar nên section/card cuối trông như dính. Collections chừa `Spacing.xxl * 2` (48pt) dưới stack; Statistics chừa hằng `bottomClearance = 48` ở cả hai nhánh (`List` và cột). Khoảng chừa này **cộng thêm** spacer 60/90pt của chrome custom pre-iOS 26, không thay nó. Lưới ảnh là ngoại lệ có chủ đích — ảnh cố ý cuộn dưới bar.

**Lưới ảnh.** `GridDensity.columns(forDensity:width:isRegularWidth:)` quy đổi density đã lưu theo bề rộng thật rồi siết thêm `regularTileScale = 0.7`, trần cột `resolvedColumnRange = 1...20` (density mà pinch chạm tới vẫn là `columnRange = 1...8`). Density 3 ra 9 cột ở iPad 11" dọc, 13 cột khi xoay ngang, 9 cột ở màn trong Duo — ô ảnh giữ khoảng 85–105pt ở mọi bề rộng.

**Form, sheet và công cụ ≥ 860pt** (2026-10-24). Màn trong Duo là regular width nhưng thấp 669pt, nên UIKit bung mọi sheet ra toàn màn 951pt — một cột form kéo dài 951pt là toàn hàng trống. Từ `WideLayout.minimumWidth = 860` (đo trên chính view, không lấy size class — form sheet iPad 704pt vẫn một cột): form tách hai cột section bằng `AdaptiveFormColumns` (Upload to Server, Add Connection; Advanced Search và Edit Smart Album có cột trái 320 cho phạm vi, phải là Conditions); Photo Info ba cột (nơi/lúc · máy/phơi sáng/chụp · file và phần còn lại); Resize, Focus Stack, Stack Exposures để ảnh bên trái, panel 340 bên phải (Resize ghim nút xuất dưới panel); Uploaded to Server thành lưới thẻ thư mục ba ảnh (`GridItem(.adaptive(minimum: 240))`). Dưới 860 mọi màn giữ nguyên bản điện thoại. Board: `DI_*` trên canvas Duo. **Trên màn trong Duo các form này mở toàn màn** (`formSheet`, quyết định 2026-11-11, DUO_LOOP 3b): một `.sheet` ở đó chỉ là form sheet 653pt (đo cả `.presentationSizing(.page)`), nên hai cột không bao giờ hiện và cuối form nằm dưới mép màn 669pt; đóng bằng Cancel/Done của form. Sheet nhỏ (Add a Source, Caption & Keywords, Save Edit, chọn khoảng ngày) vẫn là sheet; iPhone, iPad, màn ngoài Duo không đổi.

**Picker ảnh hệ thống (`LibraryMediaPicker`) trên iPad lớn gần hết cửa sổ** (2026-12-13): Resize, Compress Videos, công cụ ghép và Creations đều mở qua `.mediaPickerPresentation()`. `PHPickerViewController` tự xin khoảng 713×632pt và sheet nghe nó hơn `presentationSizing(.page)` (đo trên iPad 13" ngang: 5 cột giữa màn). Trên iPad từ iOS 18, picker nằm trong `MediaPickerContainer` (bỏ qua cỡ ưu tiên của con) và sheet xin cỡ không giới hạn (`MediaPickerSizing`): 7 cột, gần hết màn. iOS 17 không có `presentationSizing` nên iPad giữ form sheet mặc định. iPhone và Duo giữ picker trần với `.page` như trước: iPhone vốn full chiều ngang; màn trong Duo vẫn là form sheet như đoạn trên; ở màn ngoài Duo chỉ picker trần mới đưa ✕/✓ vào thanh dọc hệ thống (bọc lại thì ✓ đè cột ảnh thứ ba, đo được).

### 10.1d Cover là nội dung, nên cover được phép to ra (2026-09-20)

Ngoại lệ có phạm vi của §10.1c. Một phần tử **chỉ** được to lên theo cửa sổ khi **đủ cả ba**:

1. nó là **thứ để nhận ra** một bộ sưu tập / một khoảnh khắc — tức một bức ảnh bìa, không phải chrome;
2. nó là **một trong một tập** người ta lướt qua, nên to lên nghĩa là *thấy rõ hơn từng cái*, không phải thổi phồng một phần tử đơn độc;
3. nó to lên theo **đúng một trục** — trục mà lưới vốn đã lộ thêm cột. Một banner đơn độc tỉ lệ cố định **không** đủ điều kiện để to cả hai chiều bằng mục này; muốn vậy thì phải tự lập luận riêng (xem §10.1e).

**Danh sách đóng — token nào được dùng ngoại lệ này thì phải có tên ở đây:** `AlbumTileMetrics` (tile 132 → **192**). Thêm một chỗ mới nghĩa là **thêm tên vào danh sách này**, không phải viết một comment trích dẫn mục này.

Lý do: §10.1c cấm phóng to **cùng một layout**, và đúng — một hàng token 60pt kéo dài ra 1032pt chỉ là màn điện thoại bị thổi phồng. Nhưng cover thì khác: nó *là* nội dung. Một cover 168pt cho thấy **nhiều bức ảnh hơn** một cover 44pt, không phải cùng bức ảnh bị kéo giãn. Photos trên iPad cũng chọn vậy và còn đi xa hơn — cho user chọn Large / Small / Mixed Grid (đã đối chiếu Apple iPad user guide, `browse-your-photo-collections-ipad7b09d1cd`). ShotDex chọn **một cỡ cố định mỗi size class**, không thêm một setting: luật của dự án là "bớt một quyết định hơn là thêm một setting".

Kéo theo:

- **Token hàng (cover trái, chữ phải) bị bỏ ở tab này.** 60pt cao với thumbnail 44pt là hình dạng của một *hàng cài đặt*; tab này để nhận ra bộ sưu tập bằng bức ảnh của nó. Một component duy nhất `AlbumCoverTile` (cover vuông `r-lg` + tên + dòng phụ bên dưới) thay cho bốn struct gần-giống-nhau trước đây — bốn bản sao phải đồng bộ bằng tay chính là "hệ thống thứ hai" §1.5 cấm.
- **Mỗi nhóm album một hàng, cuộn ngang.** Không xếp 3 hàng tile: 3 × 168 là 600pt chiều cao cho một heading. Photos cũng một hàng mỗi heading ("swipe left or right to see different collections").
- **Nhóm không-có-cover (Media Types, Utilities) thì ngược lại**: thẻ **cao đúng một dòng text**, rộng 190 (compact) / 240 (regular), **xếp tối đa 3 hàng rồi cuộn ngang**. Chúng không có ảnh nào đáng nhận ra — "Panoramas" là một chữ, không phải một bức hình — nên đổi cover well lấy mật độ. Ba thẻ ngắn xếp chồng đọc ra một dải; một thẻ full-width trên iPad 13" đặt con số cách tên nó 800pt.
- Glyph của tile không có cover phải **to theo tile** (30 → 44), nếu không một symbol cỡ body nằm giữa ô vuông 168pt đọc ra là ảnh tải hỏng chứ không phải icon cố ý.

### 10.1d-bis Tên nằm trong cover, và scrim thì phải đo (2026-09-20)

- **Tên album nằm *trong* tile**, đè lên đáy cover, không phải một dòng caption dưới tile. Caption dưới tile tốn chiều cao mỗi ô và để lại một cột chữ lơ lửng giữa hai hàng; nằm trong, cái tên thuộc về bức ảnh nó gọi tên, và chiều cao đó trả về cho chính cover (đó là chỗ 132/192 lấy thêm từ 112/168).
- **Tối đa 2 dòng**, wrap chứ không cắt một dòng: một dòng cắt "Recently Added" làm đôi trên điện thoại; ba dòng thì che mất bức ảnh mà tile sinh ra để khoe.
- **Không vẽ số đếm** ở tab này — không ở tile, không ở thẻ Media Types (tab Utilities riêng thì có, §10.1e-bis). Một con số cạnh mọi cái tên là nhiễu trên một màn có mỗi việc "cái nào là cái nào", và màn nó mở ra vốn đã nói. **VoiceOver vẫn đọc số** (`accessibilityLabel`, `spokenDetail`): ở đó con số không tốn gì và trả lời đúng câu "có đáng mở không".
- **Scrim sau chữ phải ĐO, không đặt sẵn.** Một lớp tối cố định trên mọi cover sai hai lần: nó làm bẩn tấm vốn đã tối ở đúng chỗ đó, và trên nền trời trắng thì không bao giờ đủ. `CoverTitleScrim` lấy **luma Rec.709 trung bình của dải đáy** (42% chiều cao, đúng dải chữ nằm) bằng một lần vẽ Core Graphics xuống **1 pixel**, một lần lúc cover về, và chỉ bật gradient khi trên ngưỡng **0.42**. Rec.709 chứ không phải trung bình RGB phẳng: kênh lục gánh phần lớn độ sáng cảm nhận, trung bình phẳng sẽ bảo nền trời xanh lam tối hơn thực tế. Đọc không được thì **bật scrim** — chữ không đọc được là cái hỏng nặng hơn. Chữ luôn có `shadow`, đậm hơn khi không có scrim.

### 10.1e Hàng hero trên cùng, và hai nhóm "cái app làm ra" (2026-09-20)

- **Hero On This Day chiếm hết bề ngang và cao theo size class**: **180 (compact) → 260 (regular)** (`CollectionsHeroMetrics.height`), `@ScaledMetric` đặt ở màn chứ không ở thẻ. Đây là **lập luận riêng**, không mượn §10.1d (hero là banner đơn độc, không thoả điều kiện 2 và 3): nó đã full-bleed nên bề rộng tự lớn theo màn, và nếu **chỉ** bề rộng lớn thì ở 1032pt nó thành một **dải letterbox 150pt** — tỉ lệ ~7:1, không còn đọc ra là một bức ảnh. Chiều cao tăng là để giữ tỉ lệ ở mức xem được, và dừng ở 260 chứ không theo tỉ lệ thật, vì hero không được ăn hết màn đầu tiên. **Và không quá 28% chiều cao nhìn thấy** (`CollectionsHeroMetrics.maximumShareOfHeight`, tính cả Dynamic Type, 2026-10-24): regular không có nghĩa là cao — màn trong của Duo regular mà chỉ 669pt, 260 ở đó là 42% màn đầu; cap ra 171 (đo). Từ 930pt trở lên (iPad, iPhone) cap không chạm. Section "Recents" riêng bị bỏ.
- **Thứ app tự làm ra thì để riêng theo công cụ, và luôn hiện**: `Collages` là một hàng cố định trong Utilities, kể cả khi chưa có cái nào — nó cũng là chỗ **bắt đầu** một cái mới (nút `+` trên toolbar + nút accent trong empty state), nên một hàng rỗng vẫn có việc để làm. Tên chung "Creations" đã thử rồi bỏ: nó không nói trong đó có gì.
- **Không đặt tên trùng với album hệ thống**: Media Types có album `Videos` do PhotoKit đặt tên, nghĩa là *cảnh người dùng quay*. Thứ app làm ra phải mang tên khác, vì hai hàng cùng chữ "Videos" trong một tab là hai thứ khác hẳn nhau đội cùng một cái tên.

### 10.1e-bis Tab Utilities: mỗi nhóm một thẻ inset-grouped (2026-10-23)

> **Đã thay bởi §2a Darkroom (2026-12-05)** về nền, thẻ và kiểu chữ: không còn thẻ inset-grouped, tiêu đề nhóm là
> `SectionHeader`, card Statistics là `.panelBox()` với số mono. Phần thứ tự, số đếm, cột trên màn rộng và
> Create bên dưới vẫn đúng.

Tab Utilities (tách khỏi Collections 2026-10-20) **không** dùng thẻ một dòng của Media Types. Lưới pill xám hai thẻ
một hàng bị người dùng chê "xấu quá": mười nút giống hệt nhau đọc ra một bức tường, tiêu đề nhóm `.title2` to hơn chính
công cụ, nhóm lẻ để hở một ô. Thay bằng mẫu §10.1 dựng tay (để chia cột được trên màn rộng):

- Nền `theme.page` (`.themedList()`); mỗi nhóm một thẻ `theme.surface`, `r-lg`; tiêu đề nhóm chữ hoa
  nhỏ `.footnote` đậm vừa `.secondary`, thụt 16, cách thẻ 8; 24 giữa hai nhóm.
- Hàng (`UtilityRowLabel` = `ThemeRow`): đệm 16 ngang (của thẻ) / 8 dọc, **tối thiểu 52** (`AppTheme.Size.rowMinHeight`,
  D3); glyph `.body` `.secondary` trong cột 28 (scale theo `.body`), tên `.body`, **số đếm `.secondary` mono-digit bên
  phải** khi công cụ có việc chờ, `DisclosureChevron` (`.footnote` đậm vừa `.tertiary`); `Hairline` thụt tới đầu tên
  (16 + `ThemeRowMetrics.titleInset` = 16 + 28 + 12 = 56), không có sau hàng cuối.
- **Mọi hàng dẫn tới đâu đó hoặc gọi tên một thứ** (công cụ, nguồn, kết nối server, thư mục đã lên server) là `ThemeRow`
  (`Core/Components/ThemeRow.swift`) — không tự dựng `HStack` glyph + tên + chevron. Mọi chevron mở-tiếp là
  `DisclosureChevron()` (tầng D: `DisclosureChevron(.tool)`, trắng mờ của panel) — không viết `Image(systemName:
  "chevron.forward")` trần. Chevron lên-xuống sau một giá trị mở menu là `MenuChevron()` (tầng D: `.tool`), không vẽ tay. Ngoại lệ: chevron xổ/thu (section, header ngày), stepper trước/sau, nút lịch sử. Thẻ chọn có
  đoạn mô tả dưới tên (Add Source) là thẻ, không phải hàng.
- **Nhãn trạng thái** (Offline, Not Syncing, Added, Draft, loại nguồn) là `StatusBadge`
  (`Core/Components/StatusBadge.swift`), tầng A–C: `.caption` đậm vừa, `theme.textSecondary` trên `theme.fill`, capsule,
  đệm 8 ngang / 2 dọc (nửa bước `xs`, để capsule nằm trên dòng chữ), glyph tuỳ chọn. Là chữ, không phải control: không accent, không trông như bấm được. Không dùng cho số chưa đọc
  (nền accent), nhãn đặt trên ảnh (`PhotoOverlayPill`) hay chip bấm để thêm/bớt. Ngoại lệ có tên: dấu trạng thái
  (chấm nguồn/backup, glyph kết quả, pill Shipped) mang `theme.success`/`warning`/`danger`; nền vẫn `fill`.
- **Đĩa tròn có glyph** (nút tròn nhỏ, badge tròn, nút tròn của editor) là `IconDisc` (`Core/Components/IconButtons.swift`):
  glyph trên đĩa đặc, người gọi đặt cỡ, font, màu glyph và màu nền — màn duyệt truyền vai trò `theme`, tầng D truyền
  `theme.tools`. Chỉ để vẽ; muốn bấm thì bọc `Button`, trên màn duyệt dùng `CompactIconButton` (vẽ `Size.compactButton`,
  chạm `minTouch` nhờ vùng chạm nở ra mà không chiếm chỗ bố cục — không dùng trong `Menu`, vì `Menu` nhận chạm theo khung).
  Toggle thanh công cụ đang bật (Hide Inspector, External Display) là `toolbarPressedDisc`: đĩa `theme.fill`, không accent.
- **Nút cuối màn** (Import, Keep on This iPhone, Done, Delete from Sources) là `PrimaryActionButtonStyle`
  (`Core/Components/ActionBar.swift`), tầng A–C: capsule cao `Size.primaryActionHeight` 50, `.headline` một dòng co tới
  0.8, đệm ngang `xl`. `.prominent` = `theme.accentFill` + `onAccentFill`, **tối đa một nút mỗi màn**; `.secondary` = chữ
  `textPrimary` trên `theme.fill`; `.destructive` = chữ đỏ trên `fill`, không bao giờ nền đỏ (§3.1). Disabled = nền `fill`
  + chữ `textTertiary` (nút nổi bật mất màu accent), không dùng opacity. Nút tự rộng hết hàng; muốn nằm cuối hàng thì
  `.fixedSize()`. **Thanh đáy** là `ThemeActionBar` / `.themeActionBar { }`: `Hairline`, rồi nội dung đệm `screenMargin`
  ngang / `md` dọc trên `theme.page`, đặt trong `safeAreaInset(edge: .bottom, spacing: 0)` để danh sách cuộn dưới đường kẻ.
  Sheet có detent cố định phải tính cả thanh (rule + 24 đệm). Không tự dựng `frame(minHeight: primaryActionHeight)` + `.bordered`.
- **Nhãn đặt trên ảnh** (loại file, thời lượng, số khung, % zoom, `Original`, `Suggested`, vị trí trong nhóm) là
  `PhotoOverlayPill` (`Core/Components/PhotoOverlayPill.swift`): chữ trắng trên `theme.overlayPill` (đen 55 %, mọi theme).
  Ba cỡ: `.tag` loại file ở góc ô (mono 9 đậm, hộp bo 4 — ô lưới UIKit vẽ y hệt từ cùng màu), `.small` số trên thumbnail
  (mono 10 đậm vừa, capsule), `.regular` chữ trên ảnh lớn (`.footnote` đậm vừa, capsule cao 24, co tới 0.8 trước khi cắt).
  9/10 cố định là ngoại lệ Dynamic Type của ô ảnh (dòng trên); đệm dọc 2 = nửa bước `xs` như `StatusBadge`; r4 là góc badge
  của ô lưới. Đọc `theme` cả ở tầng D vì màu này giống nhau ở mọi theme. Chỉ để đọc — control trên ảnh
  là nút. Pill hướng dẫn / Before–After của editor là `EditorPillLabel` (kính 28, có trạng thái), không phải nhãn.
- **Empty state** là `ThemeEmptyState` (`Core/Components/ThemeEmptyState.swift`), tầng A–C: `ContentUnavailableView` của
  hệ thống (bố cục, cỡ chữ, nhóm VoiceOver) sau một cái tên app sở hữu, nên đổi thiết kế chỉ sửa một chỗ. Không gọi
  `ContentUnavailableView` trực tiếp, trừ `.search` cho ô tìm kiếm không có kết quả. Tối đa **một** nút nổi bật
  (`.borderedProminent`, `.controlSize(.large)`); nút phụ là `.bordered` trung tính. Không tự đặt tint: nút lấy tint của
  màn nó nằm (accent từ root, tint hệ thống trong Settings). Tầng D (watermark, panel editor) giữ empty state riêng.
- **Ở đây có vẽ số đếm**, khác §10.1d-bis: số của một công cụ trả lời "có việc gì chờ không" (12 nhóm trùng, 6 ảnh ẩn,
  album Recently Deleted) — đó chính là lý do mở nó, giống mục Utilities của app Photos. Công cụ không có số thì không vẽ.
- Màn rộng: **cột độc lập** như dashboard Statistics (§10.1c), thẻ rộng ≥ 300, 1…4 cột; mỗi nhóm theo thứ tự vào
  **cột đang ít hàng nhất** (không chia vòng: Create có 6 hàng, chia vòng dồn Library + Create vào một cột và trên màn
  trong Duo 669pt hàng cuối rơi khỏi màn trong khi nửa kia trống). Điện thoại một cột, cuộn dưới tab bar nổi.
- **Card Statistics đứng đầu tab** (2026-10-24, thay nhóm Explore — Places và Trips đã gỡ khỏi app): cùng nền/bo với
  thẻ nhóm, đệm 16; dòng `Statistics` `.headline` + chevron; ba số `.title2` đậm mono-digit (Photos · Cameras · Lenses)
  với nhãn `.caption` `.secondary`; biểu đồ cột 12 tháng gần nhất cao 72 (scale theo `.caption`), một sắc theo §3.4:
  `ChartPalette.quiet` cho mọi tháng, `emphasis` cho tháng nhiều nhất, không trục Y; **chỉ ba nhãn tháng** (đầu, giữa, cuối,
  viết tắt 3 chữ, neo giữa cột) — nhãn dưới mọi cột làm card rối, nhãn một chữ đọc ra mã (người dùng 24/10). Màn rộng: số bên
  trái, biểu đồ bên phải trong cùng một hàng — card rộng cả trang, không kéo 12 cột thành dải. Cả card là một
  `NavigationLink` tới Statistics (danh sách biểu đồ + thêm biểu đồ như cũ).
- Create kết thúc bằng bốn công cụ Combine Photos (Focus Stack · Panorama · HDR · Stack Exposures, thứ tự của menu):
  hàng là `Button` mở bộ chọn ảnh hệ thống rồi màn của công cụ, không push màn danh sách — nên vẫn vẽ chevron như mọi
  hàng (đều dẫn tới "thêm một bước").

### 10.1f Màn cài đặt ở regular width: `NavigationSplitView` (2026-09-21)

§10.1 mô tả bố cục cho **compact width**. Ở **regular width** thì màn cài đặt đổi vật chứa, không đổi nội dung:

- **Điều kiện là size class, không phải một con số pt**: `horizontalSizeClass == .regular` → `NavigationSplitView` (sidebar + detail); `.compact` (và `nil`) → giữ nguyên `NavigationStack` → `List(.insetGrouped)` của §10.1. Chuẩn đối chiếu là **Settings của iPadOS**, đo trên máy ảo: nó đã hai cột ngay ở iPad 11" **dọc 834pt**, nên một ngưỡng 900pt sẽ để đúng máy đó ở lại layout điện thoại. Hệ quả đã biết và chấp nhận: Split View 1/2 trên iPad 13" (688pt) cũng vào split, detail còn ~368pt — đúng điều Settings hệ thống làm ở cùng bề rộng.
- **Trừ cửa sổ regular hẹp hơn 700pt** (`SettingsLayout.minimumSplitWidth`, 2026-12-05): màn trong Duo cầm dọc (669pt), nửa Split View trên iPad 13" (~678pt). Ở bề rộng đó hệ thống không đặt nổi sidebar 280pt cạnh pane, nên vẽ sidebar đè lên pane rồi giấu đi sau khi chọn — Done nằm trong sidebar, pane bị kẹt không có lối ra. Dưới 700pt dùng `NavigationStack` của §10.1, Done có trên mọi trang. 744pt (iPad mini dọc) vẫn hai cột.
- **Sidebar rộng 320** (`AppTheme.Size.settingsSidebarWidth`, §6), min 280 / max 360. Số đo từ Settings của iPadOS ở cả 834pt dọc lẫn 1376pt ngang.
- **Detail không tự giới hạn bề rộng**: `List(.insetGrouped)` trong một pane rộng tự chừa lề (đo được: pane 1044pt → nội dung 844pt). Không viết `frame(maxWidth:)` cho detail pane.
- **Một nguồn nội dung cho cả hai bố cục**: danh sách mục dựng từ một `CaseIterable`, không viết tay hai lần — cùng luật với `NF-05 §37` ("điện thoại có đủ mọi chức năng của iPad").
- **Mỗi mục sidebar có một ký hiệu SF Symbols**, và **ô Search đứng đầu sidebar** (cả ở bố cục compact) — đó là hình dạng người dùng đã quen từ Settings hệ thống.
- **Hàm quyết định bố cục là hàm thuần, có test** (`SettingsLayout.usesSplitView(horizontalSizeClass:width:)`), không phải một `if` nằm trong `body`: bốn cỡ màn không dựng được trong unit test, một hàm thì dựng được.
- Mục con mở **trong detail pane** và mỗi pane có `NavigationStack` riêng, nên Back trong detail quay về màn trước **của chính mục đó**, không nhảy về sidebar.
- **`List(selection:)` của sidebar phải là con trực tiếp của cột sidebar** (2026-09-22, đo trên iPad): bọc nó trong một `if`/`@ViewBuilder` — ví dụ để đổi sang danh sách kết quả tìm kiếm — thì **chạm vào một mục không làm gì cả**, vì SwiftUI chỉ trao hành vi chọn-bằng-một-chạm cho chính list của sidebar. Muốn đổi nội dung khi tìm kiếm thì đổi **hàng bên trong** list, đừng thay cả list.

### 10.1g iPad: sidebar · nội dung · inspector (2026-10-04)

Khung app iPad theo kiểu Mac (FS-21.01 §1, FS-21.01b §1, board `Main`/`IP_*` trên canvas iPad, luật vẽ `docs/design/ipad/IPAD_STYLE.md`). Một cửa sổ ba vùng: sidebar trái, nội dung giữa, inspector phải, toolbar trên cùng. **Không còn tab bar** ở khung này — sidebar thay ba tab, Search là ô trên toolbar.

**Khung (ngang 1376×1032):**

| Vùng | Số đo |
| --- | --- |
| Lề trên | 24pt trống cho status bar hệ thống; hàng toolbar bắt đầu ở y 24 |
| Sidebar | nổi, cách mép 8, rộng **320**, bo 22; nội dung bắt đầu ở x 344 |
| Nội dung | x 344 → 1360 (**1016pt**) khi inspector đóng; cuộn **dưới** toolbar |
| Inspector | rộng **360**, bám mép phải, cao hết cửa sổ; nội dung còn x 344 → 1000 (**656pt**) |
| Sheet · popover | form sheet ≤ **700×640** giữa cửa sổ, nền mờ sau · popover ≤ **400×560** có mũi tên về nút mở nó |

- **Sidebar**: hàng **44**, nhãn 17, icon 22 màu accent, số đếm 15 màu phụ bên phải; tiêu đề nhóm 15 đậm vừa; tối đa 2 cấp. Hàng đang chọn nền xám, không accent.
- **Toolbar**: viên kính cao **44**, nút 44 rộng, glyph 20, khoảng giữa cụm 12; tiêu đề 20 + dòng phụ 13. **≤ 3 cụm** + ô tìm kiếm + **một** hành động nổi bật ở mép phải, không bao giờ là xoá. Không nút nào trên toolbar thấp hơn 44 (kể cả board dọc).
- **Inspector**: hàng 44, nhãn 17, giá trị 15, slider núm 28; không tiêu đề, không Done — đóng bằng nút toolbar.
- **Chữ** theo cỡ mặc định của hệ thống: thân 17, phụ 15 / 13, tiêu đề mục 20 đậm vừa, tiêu đề lớn 28 đậm; **sàn 11**. Số thay đổi dùng chữ số đều bề rộng.
- **Nút và ô nhập** cao 44, bo 12; segmented cao 36.
- **Lưới** vẫn theo mật độ đã lưu và pinch (§10.1c); board vẽ mật độ mặc định: **7 cột ở 1016pt** (ô 143), **6 cột ở 656pt** (ô 107) khi mở inspector. Mở/đóng inspector chỉ chuyển giữa cặp cột của cùng mật độ, không đổi mật độ.
- **Vùng chạm ≥ 44×44** ở mọi nút, kể cả khi board vẽ nhỏ hơn.

**Ba mốc bề rộng cửa sổ** — theo bề rộng thật, không theo size class, không theo hướng xoay:

| Bề rộng | Bố cục | Sidebar | Inspector |
| --- | --- | --- | --- |
| **< 700** | bố cục iPhone (tab bar, nav bar, sheet) | không có | sheet như iPhone |
| **700 – 1099** | khung trên | **phủ**: ẩn sẵn, Show Sidebar mở 320 đè lên nội dung, nền mờ sau, chạm ngoài để đóng | sheet dưới có Done (Editor và công cụ tầng D giữ cột) |
| **≥ 1100** | khung trên | **ghim**: hiện sẵn, Hide Sidebar ẩn | cột 360 |

Ra máy: iPad 13" ngang 1376 · 11" ngang 1210 → ghim; 13" dọc 1032 · 11" dọc 834 → phủ; Split View 1/2 iPad 13" (688) · 1/3 · Slide Over → bố cục iPhone; Stage Manager đổi ngay khi kéo qua mốc. *Vì* sidebar ghim 320 + inspector 360 + nội dung đủ dùng cần ~1100pt, còn dưới 700 sidebar phủ che gần hết nội dung. Đổi bố cục giữ hàng sidebar ↔ tab tương ứng, chỗ cuộn, lựa chọn, ảnh đang xem.

**Trước iPadOS 26** (17/18): sidebar và toolbar là **bản hệ thống của iOS đó** — sidebar đục cao hết cửa sổ sát mép trái, nav bar thường, không viên kính. Cùng hình học (sidebar 320, hàng 44, nút 44), cùng tập lệnh, cùng chỗ. App **không** tự vẽ panel mờ giả kính (§1.5). Trên iPadOS 26 sidebar kính nổi và viên kính toolbar là của hệ thống, nên khung này không thêm lối vào kính nào ngoài ba lối của §9.

### 10.2 Màn hình lưới ảnh (tầng B + C)
Lưới tràn viền, không padding. **Không lưới ảnh nào chèn header ngày** (2026-09-19) — *ngoại lệ khung iPad FS-21 (≥ 700, row 22d2): Library có hàng ngày 48pt cuộn theo ảnh, không ghim — tiêu đề 20 semibold, nơi 15 secondary, số ảnh bên phải (`FrameDayHeaderRow`, board `Main`), như Mac; iPhone/Duo không đổi* — Library, Album, Smart Album và `PhotoListScreen` đều chạy `sectionMode: .flat`, ảnh trôi liền mạch. Ngày của ảnh đang ở mép trên viewport hiện ở **title giữa top bar** (Library) hoặc dòng phụ dưới tên album, do `PhotoGridCollectionView.onVisibleDateChange` đẩy lên. Cấp độ ngày/tháng/năm lấy theo density đã lưu, không theo số cột đã vẽ, để màn rộng không tự nhảy sang gom theo năm. `OnThisDayScreen` vẫn có header vì section của nó là "cùng ngày qua các năm", không phải chia ngày. Chrome nổi đè lên lưới bằng `safeAreaInset(edge:)` hoặc overlay, luôn dùng kính tầng C. Khi vào chế độ chọn: lưới mờ đi, selection bar trượt lên từ đáy.

### 10.3 Công cụ toàn màn hình (tầng D)

*(đã bỏ 2026-12-27)* **Panel điện thoại của photo editor** (FS-03.12, 2026-09-24) — một ngôn ngữ cho cả panel:

- **264pt = 185 vùng thông số + 54 dải nhóm + 25 vùng home**, bo `r-xl` 22 hai góc trên, không nét mảnh. Vùng thông số: đệm 8, dải chọn 40 (khi nhóm có), rồi hàng.
- **Lưới 40pt**: slider, công tắc, màu, font, hint, dải chọn đều cao 40 — hàng thứ n của mọi nhóm cùng một y. **Miễn trừ tầng D có tên** khỏi luật "hàng cao theo cỡ chữ" (NF-06) và chạm 44: chữ co tối đa 0,85, không cắt ở `.accessibility1`. Chỉ hai chỗ được lệch lưới: bảng màu custom (36 · 32 · 36×3) và hàng thumbnail Presets.
- **Một chip**: cao 30, `r-sm` 8, đệm ngang 8 (4 khi chia đều), icon 15pt cách chữ 4, chữ 13pt trắng; chọn = trắng 20% chữ đậm, không chọn = trắng 6%. Dải ≤5 chip chia đều, >5 cuộn; dải swatch luôn chia đều. Chip chia đều không đủ chỗ cho icon + chữ ở một nhãn thì cả dải bỏ icon (không thu chữ, không bỏ icon lẻ một chip). Chip cách nhau 8, dải cách mép 12.
- **Swatch** (băng màu, điểm màu, thumbnail mask / lớp bo `r-sm`) là ngoại lệ duy nhất của chip: chọn = `.selectionRing` amber 2pt mép ngoài vòng cách ô **3,5pt** (`AppTheme.Size.selectionRingGap`: khe 1,5 + vòng 2) ở ô màu, ô Preset/LUT và thumb filmstrip (D12, 2026-12-06; board vẽ `box-shadow: 0 0 0 1.5px nền, 0 0 0 3.5px accent`). Còn lệch, chưa gom: ô Look Video Studio và vòng bàn phím Duplicates (outset 2), các đĩa màu đã có padding riêng (Point Color, chữ overlay, nền video), không chọn = mờ 70%.
- **Một slider**: nhãn 78 chữ thường 12pt trắng 60%, số 44 mono trắng 60%, rãnh 3pt (4pt 80% khi có màu), khe mốc 1×7 trắng 22%, núm **tròn trắng 18pt** có bóng, vệt trắng 50% chỉ khi khác mặc định. Đang kéo không đổi màu gì. Sidebar dùng cùng kiểu vẽ, xếp dọc, cao ≥44.
- **Công tắc bật = rãnh trắng đặc**, núm tối.
- **Accent chỉ trên Save** trong toàn photo editor — bánh xe (chip giữa trắng + vạch 16×2), ô công cụ đang mở (trắng trên ô xám, `ToolCellLabel`), nút đang giữ trên băng (đĩa trắng), chip, slider, công tắc đều không dùng accent. Ngoại lệ có tên: **vòng chọn `.selectionRing`** (ô preset, swatch, filmstrip đang mở) là amber 2pt như mọi màn (D4, user 2026-12-05). Rail, header và Apply của sidebar là ngoại lệ còn lại (bố cục sidebar không đổi).
- Không dấu "đã chỉnh" nhìn thấy trên panel điện thoại; VoiceOver vẫn đọc "Edited".
- Cờ `\.editorUsesPanelStyle` bật kiểu này **chỉ** trong panel và sidebar của photo editor; Collage, Video Studio và các tool tầng D khác giữ kiểu chip/slider cũ.

*(đã bỏ 2026-12-27)* **Màn rộng (≥ 700pt) — editor ảnh xếp như Lightroom trên desktop** (2026-09-19). Ngưỡng đo theo **bề rộng cửa sổ thật** (`EditorLayoutMetrics.sidebarMinCanvasWidth`), không theo size class: iPad Split View hẹp giữ layout điện thoại, iPhone xoay ngang thì không.

- **Điều kiện vào layout này**: rộng ≥700, cao ≥600 **và rộng > cao** (`EditorLayoutMetrics.usesSidebar`). Điều kiện hướng có từ 2026-09-21: sidebar trả bằng **bề rộng**, thứ chỉ cửa sổ ngang mới dư — iPad dọc qua hai con số kia rồi để ảnh 3:2 còn **34% chiều cao canvas**, so với 70% khi ngang. Dọc giữ slab điện thoại; nó tiêu chiều cao, thứ ảnh letterbox không dùng.
- **Cột ngắn (<800pt) gập hai hàng**: khối histogram và hàng Look, trả lại 165pt, pill histogram trên band bật lại bù. Màn trong Duo (951×669) là ca này: không gập thì riêng nhóm Light (412pt) đã cao hơn cả viewport (300pt).
- Bố cục (2026-09-21): `[top bar toàn chiều ngang]` trên, dưới là `[rail 48pt][panel 280–420][canvas + filmstrip]`. Rail và panel **cùng một cạnh**, trái hay phải do người dùng chọn (menu ⋯ → Tools Panel, mặc định phải); panel **kéo đổi rộng 280–420pt** và **thu gọn được**, rail thì không. Cả ba lưu `@AppStorage`.
- **Top bar luôn hiện, và soi gương theo cạnh của panel**: cụm lệnh luôn nằm trên phía có panel, Back đứng **một mình** ở cạnh đối diện — để panel bên trái mà không soi gương thì undo cách slider đang cầm 800pt trên màn 13". Band chỉ được có **một** phần tử co giãn: hai cái thì `HStack` chia đôi slack và cụm lệnh trôi ra giữa. Nguyên bản: Back đứng **một mình** ở mép trái (nó là nút duy nhất *rời khỏi* phiên sửa — xếp chung cụm với các nút đổi ảnh là cách một phiên bị vứt đi vì chạm nhầm), rồi undo · redo · before-after · fit-fill · ⋯ · Save ở mép phải. Cao `52 + safeArea.top`, hàng nút bắt đầu ở `safeArea.top + 4` vì editor đã nhận hết safe area cho ảnh.
- **Rail dọc icon-only 48pt** ở cạnh ngoài, **không bao giờ thu gọn**: Edit · Presets · Crop · Mask · Markup, rồi History + nút ẩn/hiện panel ở đáy. Đây là **radio**, chạm lại cái đang bật để về Edit. Lý do nó là cột chứ không phải dải ngang trong panel: năm mode loại trừ nhau (chỉ một cái giữ được crop frame / mask overlay) nên tam giác xổ là nói dối về chúng; và một cột tiêu **bề rộng** — thứ canvas ngang đang dư — thay vì 44pt **chiều cao** panel, thứ danh sách tham số luôn thiếu. Panel thu gọn thì rail vẫn là đường quay lại công cụ.
- **Panel từ trên xuống**: **histogram luôn hiện** (đọc liên tục lúc kéo slider, không giấu sau một cú chạm; cố ý **không** thả nổi trên ảnh như Lightroom — biểu đồ mà di chuyển là biểu đồ phải đi tìm lại) → hàng tiêu đề mode (`EDIT`/`CROP`/… + nút **Auto**) → hàng **Look** (tên film look + `Browse`, chỉ ở mode Edit) → nội dung → chân panel `[Reset ↺][Save…]`.
- **Mode Edit là chồng section xổ được**, mở bao nhiêu cùng lúc cũng được, xếp **theo thứ tự pipeline**: Light → Curve → Color → Grade → Effects → Detail → Optics → Geometry. Chevron nằm **đầu** hàng (đọc tam giác trước tên là một lần liếc, không phải nhảy ra lề rồi quay lại) và **không có icon group** — rail đã mang icon. `Mix` và `Point` là **segment bên trong Color** (Lightroom lồng HSL y hệt). Bốn mode còn lại **thay** cả chồng section, không chèn lên trên nó: rail đã nói đang ở mode nào, tám header bên dưới chỉ là danh sách những thứ tool này *không phải*.
- **Slider trong panel xếp dọc** (`\.editorSliderStacked`, hàng 46pt): tên + số ở dòng trên, **track full-width** ở dòng dưới. Xếp ngang trong panel 320pt thì 88pt là nhãn, 44pt là số, track còn một phần ba — mà track là thứ duy nhất ngón tay nhắm vào. Slab 264pt của điện thoại giữ hàng ngang 40pt: ở đó chiều cao mới là thứ khan hiếm.
- **Color Mix chọn dải trước** ở tier này: hàng 8 swatch tròn 22pt + chốt "All", rồi Hue/Saturation/Luminance của dải đang chọn. Swatch là hình tròn màu chứ không phải chip chữ vì thứ đang chọn **là** một màu — chữ phải đọc, màu thì nhận ra. 24 hàng cao hơn panel; chọn dải trước còn 3 hàng nhìn thấy cùng lúc.
- **Không có chiều cao cố định cho section.** Panel trong sidebar không được tự cuộn dọc (`\.editorPanelScrolls == false`): mỗi section cao đúng bằng nội dung, scroll của sidebar lo phần tràn. Scroll lồng vừa bẫy ngón tay vào sai danh sách, vừa buộc phải đoán một hằng số chiều cao vì scroll view không có intrinsic height.
- **Top bar thay cho hàng tiêu đề + hàng lệnh trong panel** (đổi 2026-09-21). Trước đó band chỉ hiện lúc panel thu gọn, với lý do "hai dải chrome là ăn 56pt của ảnh"; thực tế panel đang trả cho đúng nhóm lệnh đó hai lần — một hàng tiêu đề 44pt và một hàng lệnh 44pt mà nó **không cuộn được**. Bar lấy 52pt chiều cao của ảnh và trả lại 88pt cho danh sách tham số. Pill histogram trong bar **tắt** khi panel mở: cùng một biểu đồ vẽ hai lần cách nhau 40pt.
- **Không đặt control nổi đè lên stage**: stage nuốt mọi chạm trong bounds của nó (zoom, pan, vẽ mask, crop handle) — đo trên iPad, nút overlay ở đó không nhận tap. Chrome phải là view anh em của stage (band hoặc sidebar).
- **Fit ⇄ Fill**: double-tap lên ảnh, và nút tương ứng trong hàng lệnh sidebar (`arrow.up.left.and.arrow.down.right` khi đang fit, `arrow.down.right.and.arrow.up.left` + nền accent khi đang fill). Fill phóng ảnh tới khi phủ kín canvas — phần thừa bị **stage** cắt, không đụng gì tới bản edit. Một cử chỉ không ai nhìn thấy thì chưa phải là tính năng, nên phải có cả nút. Điện thoại giữ double-tap = full-bleed: ở đó canvas gần vuông rồi, giấu chrome mới là thứ mua thêm chỗ, còn màn rộng đã có nút thu gọn sidebar làm việc đó.
- **Bàn phím cứng** (2026-11-24, thay bảng 2026-09-19): một danh sách `EditorShortcut` chung với Editor của Mac (FS-18.01b §3, AC-23) — ⌘Z / ⇧⌘Z undo-redo, ⌘↩ Done (mở save sheet), ⇧⌘C/⇧⌘V copy-paste edits, \\ Show Original, Z fit⇄fill, ⌃⌘S thu/mở sidebar, Esc lùi một bậc. Không ⌘C/⌘V/⌘0/⌘S/⌘\\ cho edit. Đặt trong lớp nút ẩn `editorKeyboardShortcuts` chứ không gắn vào nút thật: hai lệnh nằm trong `Menu`, mà phím tắt của mục menu chỉ bắn khi menu đang mở.
- **Apple Pencil** (2026-09-19): `PKCanvasView.drawingPolicy = .default` (không phải `.anyInput`) và brush mask ưu tiên `touch.type == .pencil` — Pencil vẽ, ngón tay pan, lòng bàn tay bị bỏ. Trước đó bàn tay chạm trước thành nét vẽ, Pencil tới sau bị tính là ngón thứ hai. **Ngoại lệ: panel điện thoại** (FS-03.12) ẩn `PKToolPicker`, mà `.default` không có công tắc "vẽ bằng ngón tay" của picker thì từ chối ngón tay — ở đó dùng `.anyInput`.
- **Chuột phải / giữ lâu** (2026-09-19): mỗi slider row có context menu `Reset` + `Enter Value…`, stage có menu giống hệt ⋯ (Copy/Paste Edits, Reset All, History). Trước đó reset là double-tap và nhập số là two-finger tap — hai cử chỉ không ai nhìn thấy, và trackpad bấm phải thì không có gì xảy ra ở bất kỳ đâu trong editor.
- **Chữ trong sidebar scale theo Dynamic Type** (`EditorTheme.sidebarTitle/sidebarGroupLabel/sidebarActionLabel`, header section dùng `@ScaledMetric`). Slab 264pt của điện thoại vẫn giữ size cố định theo §7.2 — nó không có chỗ để giãn; sidebar thì đã bỏ hết chiều cao cố định nên giãn được.
- **Panel trong sidebar không tự xưng tên** (`\.editorPanelShowsTitle == false`): hàng tiêu đề mode cách đó 40pt đã ghi "MASK" rồi, panel ghi "Masks" lần nữa bằng font to hơn là cùng một tên hai lần.
- **Filmstrip bản thấp** ở tier này (thumbnail 56 / dải 72, thay 96 / 124 của điện thoại): sidebar đã tiêu bề rộng, dải không nên tiêu thêm một phần mười chiều cao — và 56pt vẫn đủ để chọn giữa hai kiểu bấm, việc duy nhất dải đó làm.
- **Không đặt `.contextMenu` lên stage ở compact width.** `UIContextMenuInteraction` cướp đúng cú nhấn mà `holdBeforeGesture` đã nhận ở 0.3s, nên `onEnded` không chạy và `showsOriginal` **kẹt bật cả phiên** — đo được: một cú giữ 1.2s để lại nút before/after màu accent sau hai màn, và mọi slider sau đó không thấy đổi gì. Menu chỉ dựng khi `horizontalSizeClass == .regular`; ngoài ra mọi lần ghi recipe đều clear `showsOriginal` phòng thủ.
- **Mọi nút trong band phải có `.hoverEffect`.** `.buttonStyle(.plain)` không tự có hiệu ứng con trỏ; panel sáng lên còn band cách đó 40pt thì không, và chính sự lệch đó đọc ra như band hỏng.
- **Track có màu** cho Temp, Tint, **Saturation và Vibrance** (`EditorTheme.troughGradient`): xám ở trái chạy sang đủ màu ở phải. Track màu thì bỏ phần fill (trắng 50%, mọi tool tầng D) — màu **là** nghĩa của slider đó. **Ngoại lệ có lý do: gradient nào không trung tính tại anchor thì giữ một vệt trắng 2pt từ anchor tới con trỏ** (`troughIsNeutralAtAnchor` → `showsTrailOverGradient`). Temp/Tint xám ở giữa, đúng chỗ anchor, nên bỏ fill vẫn đọc được "đang ở 0"; ramp của Sat/Vibrance sáng nhất ở giữa, nên bỏ fill thì một hàng ở 0 và một hàng ở +40 trông y hệt và con trỏ 4pt là toàn bộ readout.
- **Toast và mọi thứ nổi ở đáy phải đậu *trên* panel, không đè nó.** Toast undo canh đáy 24pt thì nằm y 806–850 trên máy 402×874, còn bánh xe nhóm ở 795–849 — chồng hoàn toàn, và toast có nút riêng nên nuốt tap chứ không cho xuyên. Vùng letterbox trên panel là chỗ trống không hit-test.
- **`ActionToast` (banner app) bo `r-xl` 22, không phải viên thuốc** (2026-11-23): một dòng cao 44 vẫn ra hình viên thuốc; nhiều dòng thì thành chữ nhật bo 22 — viên thuốc cao 120 phình ra và hai đầu cắt chữ. Đệm 20 ngang / 8 dọc, tối đa 6 dòng (banner xoá Duplicates có tới 5 dòng cạnh *Open Photos*), không giới hạn ở cỡ chữ trợ năng. Ghi chú không nút cần đọc (hai câu) dùng `readingTime` 4 s thay 1,6 s. Toast hiện ngay khi một sheet đóng (Add to Collection: "Added 2 photos to “Kyoto”") dùng `readingTime` 2,5 s: sheet trượt đi đã ăn ~0,35 s đầu.
- **Fade hai đầu một dải cuộn ngang phải rộng ít nhất bằng một ô.** 26pt hẹp hơn phần chip bị cắt nên vết cắt rơi vào chữ và đọc ra như chữ hỏng ("ight", "Point Co") thay vì "còn nữa, kéo đi".
- **Thứ gì phải nhìn ảnh mới chọn được thì không đặt trong sheet.** History là ca mẫu: chọn một bước là nhìn tấm ảnh nó tạo ra. Ở layout rộng nó là một cột trong panel (chặng trên rail, header `HISTORY` + `Done`); điện thoại mới dùng sheet, vì ở đó không có panel. Thêm một lý do cứng: cửa sổ **regular-width nhưng compact-height** (màn trong Duo, 951×669) làm UIKit **bỏ qua `presentationDetents`** — mọi detent đều thành full-screen — nên trên đúng thiết bị cần thấy ảnh nhất thì sheet che sạch. Ngược lại, thứ *chọn xong rồi thôi* (định dạng lưu, kiểu mask) cứ để sheet.
- **Hỏi safe area, đừng hỏi idiom.** `hasTopCutout` phải là `safeArea.top > 24`: iPhone Duo báo `.phone` ở cả hai màn, nên band trên cover chừa 125pt (một phần ba của 382) cho một Dynamic Island không nằm ở đó.
- **Tone curve vẽ trong sidebar, không đè lên ảnh** (`chrome.showsCurveOnStage == false`): sidebar đủ rộng cho một plot dùng được, và màn to là để xem ảnh.

Điện thoại (< 700pt) giữ nguyên cấu trúc cố định từ trên xuống:
1. **Top bar** — trái `Cancel`, giữa tiêu đề inline, phải `Done`/`Save`. Không đặt hành động lạ ở đây.
2. **Stage** — ảnh/preview, nền đen, chiếm phần lớn không gian.
3. **Panel** — nền `panelSolid`, không viền chỗ giáp ảnh (bỏ `panelTopHairline` và `Hairline(.panelEdge)` 2026-12-06 — nền panel trên canvas đen là ranh giới), các tier ngăn bằng `Hairline(.panelDivider)`. Mọi đường kẻ — tầng A/B lẫn D — vẽ bằng `Hairline` (`Core/Components/Hairline.swift`, luôn 1pt): `.rule` cho tầng A/B; tầng D chọn `.panelDivider` (giữa nhóm trong panel, dưới header), `.toolRule` (gạch dọc ngắn giữa các nút một hàng). `Divider()` chỉ còn trong `Menu` / context menu / `Picker`.
4. **Tab row** (nếu có nhiều nhóm công cụ) — dưới cùng panel.

Tiến trình dài chạy: `safeAreaInset(edge: .bottom)` với `ProgressView` + đếm `Processing N of M` + nút `Cancel` màu đỏ. Với tác vụ hàng loạt cần **khóa toàn màn hình** (Compress batch): dùng **modal giữa màn hình** — `.jobProgressScrim()` (`theme.scrim`) phủ kín nuốt mọi chạm, thẻ `JobProgressCard` (380pt màn rộng) — tiêu đề `.title3` đếm, một thanh, dòng phụ, Cancel; nội dung dưới `.disabled(true)`.

**Màn rộng (iPad, Duo trong) — tác vụ chiếm màn** (2026-11-20): khi tác vụ hàng loạt *là* màn hình (Compress Videos), lúc chạy bỏ inspector thiết lập, nội dung thành **một cột ≤ 760pt ở giữa**: thẻ hero trên cùng (tiêu đề `.title3` "Compressing 2 of 5" + % , thanh rộng cả cột, dòng "Saved X so far · About N min left"), danh sách file bên dưới; xong thì hero đổi thành con số kết quả `.largeTitle` bold + nút tiếp theo cạnh nhau. Stop/Done lên mép phải toolbar. Không bao giờ để hàng giãn 1000pt mà nội dung dồn hai mép, hay thanh tiến độ nhỏ trong góc inspector.

### 10.3b Ghép ảnh (2026-09-19)

- **Sao, cờ và lượt lọc Cull** (đưa lại 2026-10-03, FS-01.12 / FS-01.12b — đảo quyết định gỡ 2026-09-20). Ba trục độc lập: favorite (Photos), cờ Pick / Reject (chỉ ShotDex, bảng `photo_flag`), sao 0–5 (iOS 27 trong Photos, dưới 27 bảng `pending_photo_rating`). Đặt ở Rating ▸ / Flag ▸ (`PhotoMarkMenus` — một định nghĩa cho ⋯ viewer, ⋯ chọn, menu giữ-lâu) và phím `0–5 P X U`; ô lưới: glyph RAW → cờ → tim → `★N` → kiểu chụp → server, ô Rejected mờ 45 % (lưới UIKit; filmstrip Cull dùng `.deleteMark`). Màn **Cull** tầng D: thanh trên 52 (✕ · `37 / 240` · Undo), hàng `[Reject] [★×5] [Pick]` 340pt ô 44, filmstrip 56 (iPad 72 + dòng EXIF); Pick bật = đĩa accent + glyph đen, Reject bật = đĩa `danger` + glyph trắng, ô filmstrip bị Reject = `.deleteMark` (scrim + huy hiệu thùng rác), sao chưa chấm trắng 28 %. Viên **Delete N** đỏ cao 32 (vùng chạm 44) cạnh Clear khi lọc Rejected. Compare vẫn là chỗ so cạnh nhau; Cull là chỗ đi tuần tự từng tấm.
- **Combine Photos** là một menu con trong ⋯ (FS-01.09): **Focus Stack · Panorama · HDR · Stack Exposures**. Tên dòng là việc người chụp làm, không tên phép toán nào nằm trong menu. Focus Stack, HDR và Stack Exposures dùng `PhotoStackScreen`, Panorama dùng màn riêng của FS-14; cả bốn theo đúng khung tầng D §10.3: Cancel/tiêu đề/Save · stage đen · một panel. Panel HDR (FS-01.11): câu giải thích · segmented `Off · Low · Medium · High` + một câu cho mức đang chọn · slider Strength 0–100 · dòng báo; Save hỏi JPEG/HEIC bằng `.alert` (§10.5), không confirmationDialog. Chỉ **Stack Exposures** có bộ chọn (`Average · Lighten · Darken`); mỗi mode kèm **một câu nói mode đó dùng để làm gì**, không mô tả phép toán — phép toán đã nằm ngay trong preview. Cancel giữ lựa chọn; Save mở ảnh vừa lưu.

### 10.4 Sheet
- Sheet nhập liệu ngắn → `.presentationDetents([.medium])`.
- Sheet có danh sách dài → `[.medium, .large]`.
- Sheet toàn nội dung → `[.large]`.
- Luôn có `NavigationStack` + `.navigationBarTitleDisplayMode(.inline)`, `Cancel` trái, hành động xác nhận phải.

### 10.5 Presentation
- **Sheet** cho tùy chọn/nhập liệu (Filter, Advanced Search, Smart Album Editor, Chart Editor, History).
- **Settings là màn hình đầy đủ** (`fullScreenCover`, 2026-09-21), không còn sheet: nó đã dài hơn một sheet chịu được, và trình sửa widget bên trong nó có một preview phải kéo/pinch — sheet sẽ nuốt mất cử chỉ đó. Một bề mặt vừa là nội dung vừa là control (preview widget) thì **ghim trên cùng, không cuộn**, phần chỉnh nằm dưới.
- **fullScreenCover** cho công cụ chiếm toàn bộ ảnh (Viewer, Compare, Markup, Compress, Collage). Công cụ cần xem ảnh trong lúc kéo (Curve) **không** mở màn riêng và **không** đè lên ảnh — vẽ trong panel (`EditorCurveGraph`, FS-03.13b §2).
- - **Xác nhận Discard/Huỷ dùng `.alert` 2 nút** (Discard đỏ + Keep Editing), **không** dùng `confirmationDialog`: iOS 26 vẽ dialog thành popover nổi và **ẩn nút role `.cancel`**, chỉ còn nút đỏ (Photo Editor, Video Studio, Collage đều đã đổi 2026-09-06).
- Payload của `fullScreenCover(item:)` phải là struct `Identifiable` chứa sẵn dữ liệu (xem `CompressionPresentation`) — không đọc lại state ngoài.

### 10.6 Chế độ chọn nhiều ảnh
Một mẫu duy nhất cho Library, Album Detail, Smart Album Detail, On This Day — **bắt chước app Photos** (2026-09-18):
- **Nav bar không ẩn khi chọn**: tiêu đề màn hình (và dòng ngày dưới nó ở Library) đứng nguyên vị trí như lúc duyệt; header ngày dính của lưới cũng không nhảy lên. Chỉ tab bar ẩn.
- Nav bar khi chọn: các nút duyệt (Settings/Sort/Select) ẩn; leading là button chữ **`Compare`**, trailing là **⋯** (Combine Photos ▸, Create Collage, Markup, Resize, Export…, Add to Collection, Export EXIF, Duplicate — dòng nào screen không cấp thì không hiện) và **×** (thoát chọn). Nút vào chế độ chọn ghi **chữ `Select`**, không dùng icon.
- Thanh nổi duy nhất ở đáy (`SelectionOverlay`): `[ Share (tròn kính) · pill đếm · Delete (tròn kính) ]`. Pill đếm ghi `N selected・{dung lượng}`, chưa chọn gì thì ghi `Select Items`; **pill là button cao 44pt (`AppTheme.Size.minTouch`, cùng Share/Delete 44×44 — Darkroom 18i D6), cùng kính/hiệu ứng với nút tròn**, nhãn `Show Selected (N・{size})` — chạm mở `SelectedItemsSheet` liệt kê ảnh đã chọn (chạm ô = bỏ chọn, có `Deselect All`).
- Nút **Filter** đứng đầu nhóm trailing (vẫn hiện khi đang chọn, kiểu Photos); `Select` (lúc duyệt) và `×` (lúc chọn) **tách sang capsule kính riêng** bằng `ToolbarSpacer(.fixed)`. Không có nút Sort riêng — sort nằm trong menu filter.
- Icon chrome ở mọi tab dùng `.tint(.primary)`, kể cả tab Collections (Settings, `+`, calendar) — accent chỉ cho trạng thái active/selected.
- Hành động không khả dụng thì **làm mờ** (dòng menu `.disabled`, nút tròn opacity 0.3), không ẩn. Compare yêu cầu ≥ 2 ảnh (không có trần trên).
- **Accent cố định là amber, KHÔNG còn setting và KHÔNG còn là tint toàn app (2026-09-19)**: `AppAccent.color` / `.uiColor` là hằng số (amber của icon, hai biến thể light/dark), phát qua `\.appAccent`; `ShotDexApp` **không** `.tint(...)`. Mọi control chuẩn của hệ (nav bar, menu, sheet, toggle, tab bar đang chọn) giữ **mặc định iOS**; accent chỉ dùng cho phần ShotDex tự vẽ: badge chọn ảnh trong lưới, trạng thái active của editor (`theme.accent`), chart. Chrome kính nổi (gear, filter, Select, ×, +, calendar, ⋯) luôn `.tint(.primary)` monochrome; `UIButton` tự dựng (icon Advanced Search trong search field) phải set `tintColor = .label`.
- **Glass của selection bar là Liquid Glass sáng gốc** (`glassBackground` / `glassEffect`), giống thanh nổi của app Photos — trong suốt, có vibrancy, **không** đè tint tối. Glyph **monochrome** `.primary` (đen/trắng theo hệ, vibrancy lo độ đọc), **không** accent. Accent chỉ dành cho trạng thái active/selected. Icon chrome ở toolbar (Select/Settings/Sort) cũng `.tint(.primary)` monochrome, không ăn theo accent vàng toàn app. **Badge chọn ảnh trong lưới dùng accent, kiểu app Photos** (2026-08-12): ô đã chọn = check trắng trên đĩa **accent** (`checkmark.circle.fill`, palette `[.white, accent]`) + viền accent 3pt + thumbnail mờ nhẹ (`alpha 0.82`); ô chưa chọn = `circle` viền trắng. Đây là ngoại lệ có tên của "accent chỉ cho active" — badge lưới là chỉ báo chọn/chưa chọn nên ăn theo accent như app Photos. Accent lấy qua `UIColor(AppAccentTheme.stored.color)` vì cell là UIKit.

---

## 10b. Mac (macOS) (2026-10-04)

Token của app macOS native (FS-18). Số lấy từ `docs/design/mac/MAC_STYLE.md` (v2/v3) và FS-18.01; MAC_STYLE là luật vẽ board, **mục này là nguồn token**. Tên Swift và file chứa các token Mac: **chưa chốt** (viết khi `/plan` FS-18). Mọi luật khác của file này vẫn áp cho Mac trừ chỗ ghi ở đây.

**Hình học cửa sổ chính** (board 1440×900, góc cửa sổ bo 16):

| Vùng | Số đo |
| --- | --- |
| Sidebar | panel kính nổi, cách mép cửa sổ 8, rộng **228**, bo **18**; đèn giao thông ở (14, 16) bên trong nó |
| Hàng sidebar | cao 28, bo 8, nhãn 13, icon 16 màu accent, số đếm 11 màu phụ bên phải; tiêu đề nhóm cao 24, chữ 11 đậm vừa |
| Toolbar | không thanh tiêu đề; một hàng 44 ở y 8, từ x 256 tới mép phải trừ 16; viên kính cao **36**, nút icon rộng 34–36, glyph 16, khoảng giữa cụm 12; tiêu đề 15 đậm vừa + dòng phụ 11 |
| Nội dung | bắt đầu ở x 244, cuộn **dưới** toolbar, vùng mờ mép trên 64 |
| Inspector | **300** (Library, Viewer), **320** (Markup); cao hết cửa sổ, nét 1 `sep` bên trái; tiêu đề mục 11 đậm vừa, hàng 13 cao 24–28 |
| Cỡ tối thiểu | khung cửa sổ, toolbar tính vào: cửa sổ chính **1024×700** (sidebar tự ẩn dưới 1100, dưới 1280 khi inspector mở; Editor/Culling dưới 1100 đổi chữ thành icon, inspector Editor đè ảnh) |

**Bo góc Mac** — thang chung 8/12/16/22/28 của §5 cộng ba giá trị có tên chỉ dùng trên Mac: **18** sidebar · **10** menu và menu ngữ cảnh · **14** popover. Góc cửa sổ 16 (board), sheet 22 (`r-xl`).

**Control:**

- **Push button** cao **28**, bo 8: bordered nền `fill`; mặc định nền `accentFill`, chữ `onAccentFill`. Popup button cùng dáng + glyph `chevron.up.down`. Nút phá hủy = bordered, chữ đỏ; không bao giờ là nút nổi bật.
- Nút chữ trên toolbar cao **36**. Ô nhập 28, bo 8, nét 1 `sep`, chữ 13. Checkbox 14×14 bo 4 (bật = hộp `accentFill` + dấu check trắng/đen, mọi tầng); mini switch 32×18; segmented 28, container bo 8, đoạn chọn nền `content` nổi lên.
- Menu: bo 10, đệm 5, hàng 22 chữ 13, phím tắt canh phải màu `label2`, nét ngăn 1. Menu ngữ cảnh không có cột phím tắt, ẩn lệnh không dùng được, ≤ 12 hàng + menu con.
- Popover: bo 14, mũi tên 12 về nút toolbar, ≤ **360×480**. Sheet: trượt xuống từ dưới toolbar, giữa cửa sổ, bo 22, ≤ **640×560** (thân cuộn). Nội dung lớn hơn → panel hoặc cửa sổ riêng; việc chạy lâu → Activity / chân sidebar, không bao giờ sheet modal.
- Bảng: hàng 28 (thumbnail 20), hàng xen kẽ `rowAlt`, header 28 có vạch ngăn.

**Nền và màu** (sáng / tối):

| Token | Sáng | Tối | Dùng cho |
| --- | --- | --- | --- |
| `accent` | `#C6730E` | `#EB9526` | glyph, vòng chọn, tiến độ |
| `accentFill` | `#A35E0A` | `#EB9526` | nút mặc định, highlight menu, hàng bảng đang focus, checkbox bật |
| `onAccentFill` | `#FFFFFF` | `#000000` | chữ trên `accentFill` |
| `menu` | `rgba(246,246,248,0.97)` | `rgba(40,40,44,0.97)` | menu, menu ngữ cảnh (đục) |
| `menuShadow` | `0 10px 30px rgba(0,0,0,0.22)` | như sáng | bóng menu |
| `sheet` | `#F6F6F8` | `#2A2A2D` | nền sheet (một token duy nhất) |
| `scrim` | `rgba(0,0,0,0.18)` | `rgba(0,0,0,0.35)` | nền mờ sau sheet, vẽ **trên** cả sidebar và toolbar |
| `rowAlt` | `rgba(0,0,0,0.03)` | `rgba(255,255,255,0.04)` | hàng xen kẽ của bảng |
| `field` | = `content` + nét 1 `sep` | như sáng | ô nhập |
| `content` | `#FFFFFF` | `#1C1C1E` | nền vùng nội dung |
| `label2` | `rgba(0,0,0,0.56)` | `rgba(255,255,255,0.58)` | chữ phụ, phím tắt trong menu |
| `sep` | `rgba(0,0,0,0.10)` | `rgba(255,255,255,0.10)` | nét ngăn |
| `fill` | `rgba(0,0,0,0.05)` | `rgba(255,255,255,0.07)` | nền control phẳng |
| `rowSel` | `rgba(0,0,0,0.08)` | `rgba(255,255,255,0.10)` | hàng chọn không focus (sidebar, bảng) |
| `accentSoft` | `rgba(198,115,14,0.14)` | `rgba(235,149,38,0.18)` | folder đang mở trong cột của màn duyệt server (`MAC_ServerBrowser`) |
| `fill2` | `#F2F2F4` | `#2C2C2E` | ô lưới trống, trước hoặc không có ảnh (`MAC_ServerBrowser`) |
| đèn tắt (cửa sổ phụ) | `#D0D0D3` | `#4A4A4E` | nút thu nhỏ/phóng to vẽ tắt |

- **Accent luôn là amber của ShotDex**, không theo accent hệ thống, không có hàng Accent Color trong Settings. Bản đậm (`accentFill`) cho mảng tô; accent thường cho nét và glyph. Tầng D: highlight menu `#EB9526` chữ đen.
- **Luật chọn**: vòng amber (ô lưới) · nền `accentFill` (menu, hàng bảng đang focus) · nền xám `rowSel` (sidebar, bảng không focus) · vòng `.selectionRing` amber 2pt (thẻ, ô, swatch, filmstrip — mọi tầng, kể cả tầng D; D4 2026-12-05) · `#57BFD1` chỉ trên timeline Video Studio · đỏ = đánh dấu xoá.

**Tầng D trên Mac**: cùng các công cụ của iOS — Compare (§2), Markup, Cull, Resize, Collage, Combine Photos. Luôn tối **kể cả chrome cửa sổ** (sidebar, toolbar kính chuyển tối), bảng màu `theme.tools` của §3.3; accent chỉ trên lệnh chốt (Done, Export). Viewer **không** phải tầng D: vùng ảnh dùng nền cửa sổ, theo sáng/tối.

**Chữ**: thân 13, phụ 11–12, tiêu đề mục 15 đậm vừa, tiêu đề lớn tối đa 22 đậm; **sàn 10** ở mọi chỗ (badge, trục biểu đồ, số khung hình). Monospace chỉ cho timecode; số thay đổi dùng chữ số đều bề rộng.

**Vùng bấm**: chuẩn con trỏ — mọi control bấm được **≥ 20×16** (ngoại lệ Mac của luật 44×44, NF-06 §1, chốt 2026-10-04: không có ngón tay, chỉ con trỏ). Toolbar: viên kính cao **36**, nút icon trong viên rộng 34–36, glyph 16 (theo board, chốt 2026-10-04); nút bấm 28 là push button ngoài toolbar. **60pt đáy cửa sổ không có gì bấm được**, trừ filmstrip và timeline.

**Bố cục**: không tab bar, không chế độ Select, không nút tròn kính nổi trên ảnh; hover có trạng thái riêng. Toolbar ≤ 3 cụm viên kính + search + **một** nút nổi bật ở mép phải. Khoảng cách 4/8/12/16/20/24 như §6. Cửa sổ phụ (Settings, Get Info…) vẽ đúng cỡ thật; Settings rộng cố định **720**, cao ≤ 640.

**Biểu đồ**: kiểu C của §3.4 áp nguyên cho Mac (một chuỗi = một sắc amber, mark thường accent 38% sáng / 45% tối, mark đáng chú ý accent đầy có nhãn; nhiều chuỗi theo `ChartPalette.colors`).

**macOS 15–25 — nhánh trước Liquid Glass**, như iOS trước 26: sidebar, toolbar, popover là **bản hệ thống của macOS đó**, không vẽ giả kính; cùng vùng, cùng số đo, cùng lệnh, cùng phím như macOS 26. Luật "build, chạy, chụp, xem" có bản Mac: chụp cả macOS 26 và một máy macOS 15.

---

## 11. Trạng thái, chuyển động, phản hồi

- **Empty state:** `ThemeEmptyState` (xem §10) — glyph, tiêu đề, một dòng mô tả, tối đa một nút `.borderedProminent` (`.large`), thêm được một nút `.bordered` trung tính. Cỡ glyph/chữ do hệ thống quyết định, không đặt tay.
- **Loading:** `ProgressView` có nhãn (`"Preparing original…"`). Tiến trình xác định thì dùng `ProgressView(value:)`.
- **Lỗi:** `.alert` với tiêu đề danh từ (`"Compression Error"`), nội dung là `error.localizedDescription`, một nút `OK`.
- **Xác nhận phá hủy:** `.confirmationDialog` với `titleVisibility: .visible`, nút phá hủy `role: .destructive` ghi rõ hậu quả, nút hủy `role: .cancel`.
- **Animation:** `EditorTheme.animation` (easeOut 0.22) cho đổi trạng thái; `EditorTheme.panelSpring` (spring 0.32/0.85) cho panel trượt. Không tự viết duration khác.
- **Nháy để chỉ chỗ:** `AppTheme.Motion.searchFlashDuration` = **1,2 s** — thời gian một hàng giữ nền sáng sau khi một kết quả tìm kiếm đưa người đọc tới nó. Đủ lâu để mắt tìm ra hàng trong một danh sách dài, đủ ngắn để không đọc thành trạng thái "đang chọn". Bản thân cú chuyển nền vẫn dùng `Motion.standard`.
- **Màn ngoài đổi ảnh:** `AppTheme.Motion.externalCrossfadeDuration` = **0,3 s** mờ chồng (ảnh mới hiện dần trên ảnh cũ
  còn nguyên, không tối giữa chừng); Reduce Motion → đổi thẳng; đi **về đen** (Blank, Hidden, ảnh bị rút) luôn cắt ngay,
  không mờ (FS-26 §4).
- **Phủ đỏ mask tự tắt:** `AppTheme.Motion.maskOverlayFadeDelay` = **1,5 s** sau khi nhấc tay khỏi hình mask (FS-03.13c §3); kéo slider thì tắt ngay; chip **Mask Overlay** ghim thì không tắt. Mọi layout một luật.
- **Haptic:** `.sensoryFeedback(.selection, trigger:)` khi đổi tab/preset; `.impact` khi kết thúc kéo slider; `.success` khi export xong.

---

## 12. Chữ trong UI (copywriting)

- Tiêu đề màn hình là danh từ hoặc động từ + tân ngữ, số nhiều theo số lượng thật: `Compress Photo` / `Compress 8 Photos`.
- Nút là động từ: `Save to Photos`, `Continue Export`, `Cancel Export and Remove Copies`.
- Giải thích đặt dưới control, `.footnote`/`.caption`, `.secondary`, một câu.
- Dung lượng ước lượng có tiền tố `~`; dùng `ByteCountFormatter` với `countStyle: .file`.
- Không dùng emoji trong UI.

---

## 13. Accessibility

- Mọi nút icon-only phải có `accessibilityLabel`.
- Trạng thái chọn dùng `accessibilityAddTraits(.isSelected)`.
- Không truyền đạt thông tin chỉ bằng màu — luôn kèm icon hoặc chữ (ví dụ hàng "2 failed" có cả icon tam giác).
- Hỗ trợ Dynamic Type ở tầng A/B; tầng D dùng size cố định nhưng phải chịu được `.accessibility1` mà không cắt chữ (dùng `.fixedSize()` như `EditorPillLabel`).
- **Chrome tự dựng cũng phải scale, hoặc bỏ chữ đi** (2026-09-19): `LiquidGlassTabBar` (tab bar pre-26) từng khoá icon 17 / nhãn 10 nên ở cỡ accessibility nó là thành phần duy nhất trên màn không đổi gì. Giờ cả hai `@ScaledMetric` **có trần** (24 / 15), và **ở cỡ accessibility thì bỏ hẳn nhãn, chỉ còn icon** — ba nhãn cỡ đó không nằm vừa chiều ngang một chiếc iPhone, mà bóp chúng còn tệ hơn là để icon đứng một mình (VoiceOver vẫn đọc tên tab từ `accessibilityLabel` của nút).
- **Màn trước-khi-xin-quyền phải cuộn được**: `OnboardingScreen` xếp bốn lời hứa trong một `VStack` cố định, nên ở cỡ accessibility SwiftUI cắt mỗi dòng thành một dòng kết thúc bằng "…" — một màn xin quyền không nói nổi nó xin để làm gì. Bọc `ScrollView` + `.scrollBounceBehavior(.basedOnSize)` (ở cỡ thường vẫn là màn tĩnh), nút Continue ghim ngoài scroll.
- **Danh sách điểm-đến là hàng một dòng, và màn rộng thì chia cột** (2026-09-20): với một nhóm **điểm đến chọn từ danh sách biết trước** (Media Types, Utilities, Creations) thì mỗi mục là **một thẻ full-width cao đúng một dòng text** — glyph nhỏ ở đầu, tên, số, chevron — chứ không phải token có cover cuộn ngang: token tiêu một thẻ 60×190 và một ô ảnh cho mỗi mục, giấu một nửa sang bên phải, mà tên dài vẫn cắt. Nhưng **một hàng trải hết 1032pt là layout điện thoại bị phóng to** (§10.1c): số đứng cách tên nó 800pt. Nên hàng nằm trong `LazyVGrid` `.adaptive(minimum:)` với ngưỡng bằng bề rộng nội dung của một chiếc điện thoại (**320**): điện thoại ra đúng 1 cột, iPad 13" ra 3 cột. Màn rộng = **nhiều mục thấy cùng lúc**, không phải mục to hơn.
- **Chrome tầng D phải nở ở regular width** (2026-09-19): luật "màn rộng = nhiều nội dung hơn" áp cho **nội dung**; nút và nhãn của công cụ thì không. Nút lệnh tròn 34 (compact) → **44** (regular); nhãn toolbar 9.5 → 11; tile template 52 → 68. Chip 28pt được giữ nguyên về hình nhưng **bắt buộc có target 44** (pad → `contentShape` → pad âm, `minimumHitTarget(drawnHeight:)`) chứ không phóng to chip.
- **Trắng mờ của tầng D có tên, không viết literal** (2026-09-20): ngoài `hairline` 0.09 / `panelDivider` 0.07 / `panelTopHairline` 0.10 (bỏ 2026-12-06) đã có, thêm ba tên cho timeline — **`trackBorder` 0.12** (viền clip chưa chọn, đường nền dưới ruler), **`trackChip` 0.08** (nền chip trung tính: pill timecode, pill inspector chưa chọn), **`emptyLane` 0.04** (rail của lane chưa có gì — khẽ hơn divider vì nó là *một chỗ*, không phải một cạnh). Ba giá trị này trước đó bị gõ lại rải rác 9 chỗ. **Bổ sung 2026-09-20** cùng bố cục bàn dựng: **`overviewClip` 0.22** (một clip trong dải project-overview — sáng hơn `trackChip` vì dải chỉ cao 22pt và đọc lướt, fill hợp cho ô clip 88pt thì biến mất ở đây), **`overviewWindow` 0.50** (khung đánh dấu cửa sổ mà timeline đang phóng to), **`meterPeak` 0.75** (tick peak-hold của level meter khi còn dưới ngưỡng đỏ). `DESIGN.md` không có thang opacity dạng nấc: thiếu thì **đặt tên trong `ToolsPalette`**, không chọn bừa một số trong file feature. Mọi tên trên giờ là `theme.tools.*`.
- **Một control, một chất liệu — kể cả khi layout đổi chỗ của nó** (2026-09-20): nút Back của Video Studio nằm ở bottom bar khi hẹp và ở top band khi ≥700pt. Hai chỗ vẽ hai kiểu (đĩa phẳng `0.08` vs `.editorGlass`) nên kéo rộng cửa sổ iPad là thấy nó **đổi chất liệu giữa chừng**. Nguyên tắc "một hành động — một chỗ" mở rộng: cùng một hành động ở hai layout mode thì cùng glyph, cùng nhãn **và cùng chất liệu**.
- **Panel phụ trợ tiêu chiều mà stage đang dư** (2026-09-20): cùng một inspector, hai hình dạng. Cửa sổ **ngang** (rộng > cao) thì khung bị giới hạn chiều cao, nên inspector là **cột dọc** và tiêu chiều rộng; cửa sổ **dọc** thì ngược lại, inspector **neo ngang** dưới nội dung và tiêu chiều cao. Chọn sai chiều là cắt đúng vào chiều đang thiếu — đo bằng diện tích khung còn lại, không bằng cảm giác. Kèm một sàn: stage còn lại không được hẹp hơn màn một chiếc điện thoại. **Luật này áp cho MỌI chrome thường trực, không riêng inspector** (2026-09-20): rail công cụ dọc của Video Studio cũng vậy — chỉ dựng khi cửa sổ **ngang** (`usesToolRail`), còn tablet **dọc** thì tool về hàng ngang dưới timeline. Ở màn dọc khung hình bị bề rộng giới hạn và đã thừa chiều cao, nên một rail 92pt là 92pt cắt thẳng khỏi khung để tiết kiệm 62pt của thứ đang dư. Câu hỏi luôn là *chiều nào đang thiếu*, không phải *màn này có to không*.
- **Chiều cao thừa của màn cao thì tiêu vào nội dung, không tiêu vào đen** (2026-09-20): một khung 16:9 không kéo cao được, nên màn dọc luôn dư. Luật: phần dư **trả về quanh khung đang xem** (đen cân trên–dưới, như mọi NLE) và **các track/lane thì nở theo bề rộng cửa sổ**; không bao giờ đổ hết phần dư cho một băng rồi để nội dung dính lên đỉnh một vùng trống — đó là thứ đọc ra là "màn hình hỏng", không phải "màn hình rộng rãi". Ảnh xem trước trong track phải xin đúng cỡ pixel của ô sau khi nở, nếu không lane cao hơn chỉ đổi mờ nhỏ lấy mờ to.
- **Ô có kích thước cứng mà bên trong là chữ thật thì kích thước đó phải `@ScaledMetric`** (2026-09-19). Thẻ một dòng của Media Types/Utilities (`CollectionListRowMetrics`: 52 cao × 190/240 rộng) và cover tile (`AlbumTileMetrics`) và thẻ On This Day (cao 150) đều scale theo `.subheadline`/`.headline`. Đo ở `accessibility-extra-large` trước khi sửa: "Recently Viewed" ra "Rece…", thumbnail đè lên tiêu đề, câu dưới On This Day cụt. Hàng `LazyHGrid` chứa token phải scale **cùng một con số**, nếu không hàng sẽ cắt token bên trong.
- **Hai hành động phá hủy ngược nghĩa nhau thì không đặt cạnh nhau** (2026-09-20): "xoá mấy cái này" và "xoá tất cả trừ mấy cái này" mà là hai nút kề nhau là thứ dễ bấm nhầm nhất một màn có thể có. Gom vào **một Menu**, mỗi hàng là một câu nói hết hậu quả kèm số ảnh bị mất, hai hàng đỏ **cách nhau bằng `Section`**, và `.menuOrder(.fixed)` để hàng phá hủy không đổi chỗ khi menu mở ngược lên. Chữ trong hàng phải **vừa một dòng** (menu iPhone ~250pt): hàng phá hủy xuống dòng là hàng bị đọc lướt.
- **Hành động hàng loạt thì để user chọn trước, đừng gắn nút lên từng item** (2026-09-20): nút trên mỗi card tốn một dòng chiều cao *mỗi card* và nhân bản hành động phá hủy ra khắp màn. Chọn (badge tròn góc trên-phải như Photos) rồi một control duy nhất ở top-right — xem §Compare.
- **Gesture của nội dung lồng trong list thì tách theo số ngón, đừng tách theo mode** (2026-09-20): một ngón luôn cuộn list, hai ngón mới pinch/pan nội dung (`UIScrollView.panGestureRecognizer.minimumNumberOfTouches = 2`). Bật/tắt pan theo mức zoom nghĩa là đúng lúc user zoom vào để soi thì list hết cuộn. Chỉ dùng khi gesture đó là view state **chung** của cả màn (compare mirror zoom/pan sang mọi card), vì ngón thứ hai lúc đó đã đặt sẵn từ cú pinch.
- **Động từ của công cụ phải có chữ, không chỉ glyph** (2026-09-19): `accessibilityLabel` trả lời cho VoiceOver, không trả lời cho người đang nhìn. Một hàng glyph trần trong chrome tầng D — vương miện giữa hai mũi tên, ba icon layout ở góc phải — là nơi user dừng lại hỏi "nút này để làm gì". Luật: **control nào mang một động từ riêng của công cụ** (promote, swap, đổi chế độ xem) thì kèm nhãn chữ (10pt semibold dưới glyph, hoặc segmented chữ) — nền kính phía sau vốn đã là cái nền mà chữ cần. Miễn trừ: glyph hệ thống mà nghĩa đã cố định ngoài app (✕ đóng, ↑ share, thùng rác, sao rating, cờ). Tên riêng của một trường phái (Lightroom `Survey`/`Compare`) thì chữ thôi chưa đủ: thêm **một dòng mô tả thoáng qua** khi đổi.
- **Và ô đó rộng thêm ở regular width nếu chữ vẫn cắt** (2026-09-19): `CollectionListRowMetrics.width(isRegularWidth:)` = 190 compact / **240 regular**. 190 chỉ chừa ~120pt cho tiêu đề, đủ cắt "Recently Viewed" ngay ở cỡ chữ mặc định — chấp nhận được trên điện thoại, vô lý trên iPad khi cạnh nó còn 800pt trống. Đây **không phải** ngoại lệ của luật "màn rộng = nhiều nội dung hơn, không phải to hơn": token vẫn chứa đúng chừng đó thứ ở đúng cỡ đó, chỉ là chữ thôi bị cắt.

---

## 14. Checklist trước khi merge một màn hình mới

- [ ] Đã khai báo tầng bề mặt (A/B/C/D) và không trộn tầng.
- [ ] Ghép từ thành phần §2b.3, màu đọc vai trò `@Environment(\.theme)` (accent = `theme.accent`); `Tools/design-lint` không báo vi phạm mới.
- [ ] Mọi radius nằm trong 8/12/16/22/28/Capsule, đều `.continuous`, đọc từ `AppTheme`.
- [ ] Mọi khoảng cách nằm trong scale 4/8/12/16/20/24, đọc từ `AppTheme`.
- [ ] Font là token ngữ nghĩa hoặc `EditorTheme.*` (tầng D: `EditorTheme.font(size:)` khi chưa có token), không có `.system(size:)` tùy hứng.
- [ ] Kính đi qua `GlassPanel` / `GlassIconButton` / `.glassBackground` / `.editorGlass`.
- [ ] Icon lấy từ từ điển mục 7.
- [ ] Có empty state (`ThemeEmptyState`), loading state, error alert.
- [ ] Nút icon-only có `accessibilityLabel`.
- [ ] Hành động trùng tên với màn hình khác thì nằm cùng vị trí, cùng icon.
