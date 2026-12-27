# FS-05.01 — Loại lớp, vẽ tay và panel

`FS-05.01` · `Features/Markup/` · `ShotDexKit` (hình học của hình, raster nét vẽ) · cập nhật 2026-12-27

**Một câu:** hình và kính lúp hoạt động thế nào, vẽ tay ra sao, và panel sắp xếp mọi thứ trên từng máy.

## 1. Quy tắc

- Hình học của hình vẽ là **một bộ toán thuần**, dùng chung cho renderer và cho bản vẽ sống trên ảnh.
- **Kính lúp ghép trước, vành vẽ sau** — nó là lớp duy nhất mà hình dạng phụ thuộc ảnh bên dưới.
- Vẽ tay dùng **khung vẽ của PencilKit**, nhưng công cụ, cỡ, độ mờ và màu nằm **trong panel ShotDex** — bảng
  công cụ của hệ thống không bao giờ hiện.

## 2. Hình

Năm kiểu: **chữ nhật · elip · bong bóng thoại · mũi tên · đường thẳng**.

- **Mũi tên và đường thẳng không tô được**: tô một mũi tên là tô cái tam giác tạo ra nó, không phải làm mũi
  tên dày hơn.
- **Đổi kiểu được sau khi tạo** — lỡ đặt hình vuông mà muốn hình tròn thì không phải xoá lớp rồi đặt lại.

## 3. Kính lúp

- Phần phóng được **ghép vào ảnh trước** bộ lớp còn lại: phóng ảnh quanh tâm vòng tròn rồi trộn theo một
  mặt nạ đĩa. Nếu cắt thẳng, mép vòng sẽ răng cưa ở độ phân giải xuất.
- **Vành** thì vẽ cùng chỗ với mọi lớp khác.
- **Luôn tròn, không bóp méo được** — kính lúp méo thì làm mờ đúng thứ nó phải làm rõ.
- Phóng 1× thì coi như không có tác dụng.
- **Kính lúp không được chọn vẫn phải nướng vào ảnh** khi đang sửa lớp khác: bản vẽ sống nằm trên một lớp
  trong suốt, không có pixel nào để phóng — bỏ chúng ra là mất trắng kính lúp suốt thời gian có lớp đang chọn.
- Riêng kính lúp **đang chọn** thì nhường chỗ như mọi lớp khác, nếu không vành sẽ hiện **hai vòng** lúc kéo:
  một chỗ đã nướng, một dưới ngón tay. Đối xứng lại, bản vẽ sống chỉ vẽ vành của kính lúp đang chọn.

## 4. Vẽ tay và chữ ký

Ô **Pen** hoặc **Marker** tạo **một lớp nét vẽ mới** và bắt đầu vẽ ngay. Chọn lại một lớp nét vẽ rồi vẽ thì nét
vào **chính lớp đó**. **Sign** mở thư viện chữ ký; chọn một cái thì nó thành lớp trên ảnh.

| Hàng (thứ tự) | Nội dung |
|---|---|
| 1 | **Draw · Erase** · cỡ và độ mờ · loại mực: Pen · Marker · Pencil · Fountain · Monoline · Watercolor · Crayon |
| 2 | Color: 6 ô màu + custom |
| 3 | **Select** · **Ruler** |
| cuối | Rotate như mọi lớp |

- Erase có hai kiểu: xoá **cả nét** hoặc xoá **theo điểm**. Select là lasso: chọn · dời · xoá nét **trong lớp
  đang chọn**.
- Double-tap / bóp Apple Pencil đổi sang Erase như ở app hệ thống. Nhận cả ngón tay lẫn Pencil.
- Đang ở một lớp nét vẽ với Draw / Erase / Select: **một ngón trên ảnh là vẽ**; chọn lớp khác qua danh sách lớp.
  Khung vẽ vừa khít ảnh, không phóng (v1); chọn lớp nét vẽ là đặt lại mức phóng.
- `⋯` của lớp nét vẽ có **Clear Strokes**.
- **Mỗi nét là một bước hoàn tác**: Undo lùi từng nét, như Photos.
- Lớp nét vẽ **không được chọn** hiển thị bằng bản raster đã cache; chỉ lớp đang chọn có khung vẽ sống.
- Công thức lưu mỗi lớp nét vẽ một khối vector riêng.

## 5. Render nét vẽ

Mỗi lớp nét vẽ ghép **theo thứ tự của nó trong danh sách lớp**, như mọi lớp khác.

- Có trong đường render chính và trong bản xem trước; bản sạch dùng cho ống hút màu thì **bỏ qua nét**, như với
  mọi lớp khác.
- Live Photo raster **một lần** rồi ghép cho mọi khung.
- Raster theo đúng tỉ lệ giữa khung xuất và khung lúc vẽ, vẽ theo chiều bottom-up đúng quy ước của lớp ảnh,
  và **cache** theo từng lớp, theo nội dung + kích thước — lớp không đổi thì không raster lại.
- Chỉ raster **khung bao của nét**, không cả khung ảnh. Khung bao lớn hơn 24MB ở kích thước xuất (nét phủ gần
  cả ảnh 48MP) thì raster **theo dải ngang** ≤ 24MB, vẽ xong dải nào bỏ dải đó — không bao giờ có bitmap thứ hai
  cỡ cả khung bên cạnh bitmap lớp phủ; dải không vào cache (cache 192MB tính theo byte).

## 6. Panel

**"Add a layer"** hiện khi chưa có lớp hoặc vừa chạm `+`: lưới 11 ô, **một chạm tạo lớp** — Text · Image · Sign ·
Pen · Marker · Rectangle · Oval · Bubble · Arrow · Line · Magnifier, cộng nút **Presets**.

| Máy | Lớp và thuộc tính nằm ở đâu |
|---|---|
| iPhone, Duo ngoài | panel đáy một lớp mỗi lúc: thumbnail · tên ▾ · `+` · `⋯`, dưới là thuộc tính. Tên ▾ mở danh sách lớp |
| Duo ngoài | nội dung trong 382pt, dải 84pt bên phải là của hệ thống |
| Duo trong, ngang | rail phải: Save · Add Layer · Layers · Layer Settings · Presets; mỗi nút mở **một** panel 284pt cao đúng nội dung |
| Duo trong, dọc | panel đáy có danh sách lớp trên, thuộc tính dưới |
| iPad | inspector 360pt: Layers · thuộc tính lớp · Add Layer. Hide Inspector trả hết chỗ cho ảnh |
| Mac | inspector 320pt cùng ba mục, 8 loại lớp; danh sách lớp có menu chuột phải |

- Danh sách lớp xếp **trước ra sau**: kéo để đổi thứ tự, mắt để ẩn. Mỗi lần đổi là một bước Undo.
- Tên lớp chữ là **chữ đã thay giá trị**; lớp ảnh mất file thì kèm **"Missing file"**.
- Tên mặc định đánh số theo loại: *Arrow 1*, *Arrow 2*, *Drawing 1*. Đổi thứ tự lớp không đổi tên.
- `⋯`: Rename · Duplicate · Hide / Show · Bring Forward · Send Backward · Save as Preset · Delete · Remove All Layers
  (+ Clear Strokes với nét vẽ, Replace Image với ảnh). Remove All Layers hỏi *Remove all N layers?*
- Menu chuột phải trên Mac: Bring to Front · Send to Back · Delete Layer; **Reset Style** ở đầu mục thuộc tính.

| Loại | Thuộc tính |
|---|---|
| chữ | Font · Color · Content · B I U · căn lề · Size · Opacity · Outline · Shadow · Width · Leading · Tracking |
| hình | kiểu hình · Color · Filled · Thickness · Height · Opacity |
| ảnh | Choose Image · Opacity |
| kính lúp | Zoom · Rim Color · Rim Width · Opacity |
| mọi lớp | cuối cùng: Rotate · Across · Down |

- Bảng là danh sách đủ cho iPhone, iPad và Duo. Board chỉ vẽ các hàng nằm trong khung nhìn; hàng còn lại ở dưới, cuộn tới,
  xếp theo thứ tự của bảng.
- Duo trong dọc: Opacity và Rotate đứng ngay dưới hàng kiểu chữ, Content sau chúng, vì panel chỉ cao 319pt.
- Mac gọn hơn, đúng như board. Chữ: Font · Weight · B · I · căn lề · Size · Color · Rotate · Opacity · Shadow. Không có U,
  Outline, Width, Leading, Tracking, Across, Down; ảnh mở từ máy khác có sẵn các giá trị đó thì giữ nguyên.

## 7. Tiêu chí nghiệm thu

AC-26…AC-38 đo trên panel lớp cũ; hành vi giữ nguyên nên test còn giá trị, ảnh phải chụp lại trên màn Markup.

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-26 | ảnh chưa có lớp | mở Markup | "Add a layer" + lưới 11 ô; Save mờ | `MarkupScreenTests.withoutLayersThereIsOnlyTheGrid` + ảnh iPhone 17, iPad Pro 13, Duo trong và ngoài, 2026-12-27 |
| AC-27 | như AC-26 | chạm Text | có 1 lớp chữ, bàn phím mở, panel là hàng của lớp chữ | `MarkupModelTests.eachKindAddsOneSelectedLayer` + ảnh iPhone 17, iPad Pro 13, Duo ngoài, 2026-12-27 |
| AC-28 | ảnh chưa có lớp | chạm Pen, vẽ 1 nét, chạm `+`, chạm Pen, vẽ 1 nét | 2 lớp nét vẽ, mỗi lớp 1 nét; bảng công cụ hệ thống không hiện lần nào | `EditorDrawLayerTests.twoPenSessionsMakeTwoLayers` + ảnh iPhone 17 26.5, 2026-09-24 (không có bảng công cụ hệ thống) |
| AC-29 | lớp nét vẽ, Marker, Size 20, Opacity 50% | vẽ 1 nét | nét ghi loại mực marker, bề rộng 20, alpha 0,5 | `EditorDrawLayerTests.thePanelBuildsTheInkingTool` |
| AC-30 | lớp nét vẽ có 3 nét | Undo một lần | còn 2 nét, lớp vẫn còn và vẫn chọn | `EditorDrawLayerTests.eachStrokeIsOneUndoStep` + ảnh iPhone 17 26.5, 2026-09-24 |
| AC-31 | 2 lớp: chữ trên, nét vẽ dưới | `⋯` của nét vẽ → Bring Forward | nét vẽ ghép trên chữ ở bản xuất | `PhotoDrawingModelsTests.aDrawingLayerComposesInStackOrder` |
| AC-32 | lớp chữ đang chọn | chạm vùng trống trên ảnh | khung chọn trên ảnh mất; panel vẫn là hàng của lớp chữ đó | `MarkupPhonePanelTests.tapOnEmptyPhotoKeepsThePanelLayer` |
| AC-33 | lớp chữ, hàng Color | dump hàng | 6 ô màu = 4 mức xám + 2 màu, cộng ô custom | dump `iphone-panel-inventory.json` (text-1) iPhone 17 Pro 26.5, 2026-09-25: White · Grey 72 percent · Grey 40 percent · Black · Cream · Red + Custom color |
| AC-34 | lớp chữ, hàng Color | chạm ô custom, rồi `‹` | bảng màu hiện rồi đóng; panel không đổi chiều cao | ảnh iPhone 17 26.5, 2026-09-24 (bảng màu + ống hút); `MarkupPhonePanelTests.recentColorsAreNewestFirstAndCapped` |
| AC-35 | 8 lớp, danh sách cuộn ở đầu | chạm lớp thứ 8 trên ảnh | lớp 8 được chọn, hàng của nó nằm trọn trong danh sách | ảnh iPhone 17 26.5, 2026-09-25: 8 lớp, lớp 1 kéo ra góc trên-trái, chạm nó trên ảnh → dải cuộn tới cuối, thumbnail có vòng chọn nằm trọn |
| AC-36 | 1 lớp | chạm `+` rồi `‹` | vẫn 1 lớp, lớp cũ vẫn chọn | `MarkupPhonePanelTests.plusThenBackMakesNothing` |
| AC-37 | 1 lớp | `⋯` → Delete | 0 lớp, panel về "Add a layer", không có `‹` | `MarkupPhonePanelTests.deletingTheLastLayerShowsTheChooser` |
| AC-38 | ảnh 48MP, 10 lớp nét vẽ, mỗi lớp 50 nét | lưu bản full-res | lưu xong; bộ nhớ đỉnh của lượt render nét vẽ < 400MB | `PhotoDrawingModelsTests.tenFullFrameLayersAt48MPStayUnder400MB` — iPhone 17 26.5, 2026-09-25: đỉnh footprint tăng 213MB (84 → 298MB; bitmap lớp phủ ~195MB + một dải); `aFullFrameDrawingIsPlannedInBoundedBands`, `bandedDrawingHasNoSeams`, `aDrawingRastersOnlyItsBoundingBox` |
| AC-40 | ảnh chưa có lớp | thêm lần lượt 11 loại | mỗi lần thêm đúng 1 lớp, lớp mới được chọn, Undo bỏ đúng lớp đó | `MarkupModelTests.eachKindAddsOneSelectedLayer` (với Pen/Marker: Undo đầu bỏ nét, Undo sau bỏ lớp) |
| AC-41 | lớp mũi tên | mở thuộc tính | không có Filled; đổi sang Rectangle thì có | `MarkupScreenTests.onlyClosedShapesOfferFilled` |
| AC-42 | kính lúp 2×, lớp khác đang chọn | nhìn ảnh | phần phóng vẫn hiện, chỉ một vành | ảnh iPhone 17 26.5, 2026-12-27: kính lúp dưới, lớp chữ đang chọn — phần phóng còn, một vành |
| AC-43 | 3 lớp | kéo lớp dưới lên đầu | bản lưu ghép đúng thứ tự mới; một Undo trả lại | `MarkupModelTests.reorderAndRemoveAllUndo` (thứ tự và Undo); ghép ở bản xuất: `PhotoDrawingModelsTests.aDrawingLayerComposesInStackOrder` |
| AC-44 | 1 lớp ẩn, 1 lớp hiện | Save as Copy | bản lưu chỉ có lớp hiện | `MarkupModelTests.aFolderPhotoGetsNewFiles` (lớp ẩn không vào bản lưu) |
| AC-45 | 3 lớp | Remove All Layers → xác nhận → Undo | 0 lớp, rồi đủ 3 lớp | `MarkupModelTests.reorderAndRemoveAllUndo` + ảnh iPhone 17 26.5, 2026-12-27 (hộp *Remove all 2 layers?*, xoá, Undo) |
| AC-46 | có 1 chữ ký đã lưu | Sign → chọn | thêm lớp chữ ký, tô và đổi cỡ được | `MarkupModelTests.aPresetIsAddedOnTop` + ảnh iPhone 17 26.5, 2026-12-27: Sign mở danh sách đã lưu, Apply thêm lớp đang chọn, đủ hàng Color và cỡ |
| AC-47 | logo PNG nền trong | Image → chọn | nền vẫn trong ở bản lưu | `MarkupModelTests.aClearLogoStaysClearInTheCopy` |
| AC-48 | Duo mở, đang ở lớp chữ | gập rồi mở máy | lớp, lựa chọn và Undo còn nguyên | máy ảo iPhone Duo 27.1, 2026-12-27: đang sửa ở màn ngoài rồi đổi cửa sổ sang 951×669 và 669×951 (`devicectl appResize`): lớp, lựa chọn, Undo còn nguyên. Bản lề thật: chưa |
| AC-49 | iPhone, iPad, Duo trong, Duo ngoài, Mac | so màn Markup với board | mọi thứ board vẽ đều có, lệch ≤ 2pt; thứ thừa chỉ được là hàng thuộc tính ở §6 mà board không vẽ | `Tools/design-board compare`, 2026-12-27: iPhone, iPad ngang và dọc, Duo ngoài, Duo trong ngang và dọc; phần còn lệch ở dưới. Mac: `mac-markup-dark.json`, cùng ngày |

**Còn lệch board quá 2pt**, giữ có chủ ý (2026-12-27; vùng chạm 44pt lớn hơn hình vẽ thì không tính):

| Màn | Lệch | Vì sao |
|---|---|---|
| iPad | nút trên toolbar thấp hơn 8pt, lệch ngang ≤ 8pt | toolbar của iPadOS |
| iPad, lớp chữ | mục Add Layer thấp hơn 253pt | sáu hàng thuộc tính board không vẽ nằm trên nó |
| iPad | thẻ Save thấp hơn 14pt; ảnh cao hơn 11pt | thẻ canh giữa theo hệ thống; ảnh canh giữa dưới toolbar |
| Duo ngoài | sheet Save lệch 5–14pt, trải hết bề ngang | sheet của hệ thống |
| iPhone | menu `⋯`: lệch 8pt ngang, 50–70pt dọc, hàng 42pt; ảnh thấp hơn 5pt | menu của hệ thống |
| Duo trong, ngang | nút Presets thấp hơn 33pt | đo trong cửa sổ không có vùng an toàn dưới |
| Mac | inspector cao hơn 4pt; nút trên toolbar lệch tới 91pt ngang, có thêm nút Activity | toolbar của macOS cao 52pt, board vẽ 60pt; Activity có ở mọi trang |
| Mac | sheet Save ở giữa cửa sổ; hai ô JPEG, HEIC thấp hơn 6pt | sheet của macOS 26; `MacEditorSegments` dùng chung |

**Chưa chứng minh được:** bản lề thật của AC-48. Ảnh của AC-28…AC-37 trên màn Markup mới có
AC-28, AC-30, AC-32…AC-34, AC-36 (iPhone 17 26.5, 2026-12-27).
