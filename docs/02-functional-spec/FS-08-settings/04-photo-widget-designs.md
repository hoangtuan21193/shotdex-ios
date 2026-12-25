# FS-08.04 — Widgets (thư viện và màn sửa)

`FS-08.04` · `Features/Settings/PhotoWidgetDesignsScreen.swift` · `PhotoWidgetSettingsScreen`
· `WidgetShared/` · cập nhật 2026-12-09 (widget v3 — [intent](../../_intents/2026-12-09-widget-v3-ux.md), quyết định `.planboard/widget-v3/DECISIONS.md`)

**Một câu:** Utilities › Widgets — thư viện widget đã lưu, màn chọn thành phần khi tạo mới, và màn sửa từng
widget với bản xem trước kéo được, **mỗi dòng chữ đặt riêng**.

Từ 2026-12-25 ([intent](../../_intents/2026-12-25-widget-library.md)): trên màn hình gọi là **widget**; "design"
chỉ còn là tên trong code (`PhotoWidgetDesign`) và trong các đoạn cũ của tài liệu này.

Phía widget (payload, dòng thời gian, quyền): [EX-02](../../03-extensions-and-integrations/EX-02-widget.md).

## 1. Quy tắc

- **Một ngón, một việc — quyết ngay lúc chạm xuống.** Trúng một dòng thì chọn và kéo dòng đó. Trúng nền thì
  bỏ chọn, rồi **ở tab Photo** kéo để dời khung ảnh, chụm để phóng ảnh (dòng gợi ý đổi thành "Drag to reframe,
  pinch to zoom"); **ở ba tab còn lại** kéo nền là cuộn danh sách — bản xem trước nằm trong danh sách cuộn được
  (D1), nên nếu nền nuốt mọi cái kéo thì ngón cái đặt lên widget sẽ không cuộn nổi màn. Dòng chữ có vùng bắt
  vô hình rộng hơn khung chữ 16pt để vẫn kéo được ở mọi tab.
- **Chọn một dòng thì nhảy sang tab Layout** (trừ khi đang ở Text & Color, nơi chọn dòng là để tô màu nó).
  Dưới bản xem trước, dòng trạng thái ghi "**X** selected · Done".
- **Cử chỉ giữ trạng thái tạm, chỉ ghi lại khi nhả tay.** Ghi vào kho ở mỗi khung sẽ đẩy một thay đổi ngược
  về chính cái view đang tự đo mình, và giao diện **sập**.
- **Bản xem trước cuộn đi cùng danh sách, nhưng không biến mất** (v3, D1): khi nó khuất, một **dải mini**
  dính trên cùng cho thấy widget đang trông thế nào. Kéo chữ và phóng ảnh chỉ làm trên bản xem trước to —
  dải mini chỉ để nhìn và chạm để quay về. *Thay luật cũ "không được cuộn ra khỏi ngón tay": luật đó giữ
  cử chỉ nhưng để lại cho danh sách chưa tới nửa màn ở cỡ Large.*
- Về đúng 100% thì **xoá khỏi file** thay vì lưu số 1.

## 2. Thư viện widget (Utilities › Widgets)

Board: `PH_/IP_/DI_/DC_WidgetLibrary`. **Lối vào duy nhất** là hàng **Widgets** ở nhóm Create của Utilities, số
bên phải là số widget đã lưu. Settings không còn hàng Widgets.

Mỗi hàng: **mặt widget thật thu nhỏ** (tỉ lệ cỡ Medium, vẽ bằng đúng code của widget), tên, và một dòng phụ kể
các phần nó mang ("Photo · Time · Date"). Dòng phụ trùng với tên thì bỏ ("Calendar" không ghi "Calendar" hai lần).

- Nút **+** mở màn New Widget (§2b). Chạm một hàng mở màn sửa (§3).
- Đổi tên và nhân bản qua menu giữ-lâu, xoá bằng vuốt hoặc menu đó. **Xoá luôn hỏi lại** và nói rõ widget ngoài
  Home Screen đang dùng nó sẽ chuyển sang cái nào: không có Undo, và ngoài đó đổi theo ngay.
- Tên **không trùng nhau** — đặt trùng thì tự thêm số, vì Edit Widget liệt kê theo tên. Tên trống thì nút
  Rename tắt.
- **Xoá cái cuối cùng bị từ chối** — widget đã đặt trên màn hình phải có gì đó để đọc.
- Dưới danh sách là ba bước **Put on the Home Screen**: thêm widget ShotDex; thêm một lần cho mỗi widget muốn hiện;
  giữ từng cái → Edit Widget → chọn. iOS không cho app tự đặt hay tự chọn hộ, nên app phải nói ra.
- iPad: cột 720pt ở giữa. Màn này không có hàng riêng trong sidebar iPad (giống các công cụ khác của Utilities).

## 2b. New Widget — chọn thành phần

Board: `PH_/IP_/DI_/DC_WidgetNew`. Một sheet: trên là mặt widget cỡ Medium vẽ trực tiếp theo lựa chọn, dưới là sáu
thành phần **Photo · Time · Date · Calendar · Weather · Music**, chọn một hay nhiều. Thay quyết định D2 ngày
2026-12-09 ("không có gallery mẫu") ở bước tạo.

- Lúc mở chưa chọn gì, nút ✓ **tắt** tới khi chọn ít nhất một phần. ✕ đóng, không tạo gì.
- ✓ lưu widget có **đúng** các phần đã chọn rồi mở màn sửa của nó. Chọn Photo thì màn sửa mở sẵn bộ chọn ảnh;
  đóng bộ chọn mà không lấy ảnh thì widget vẫn được giữ, nền đen, Source ở tab Photo để chọn sau.
- Không có Photo → nền đen, trong app cũng như ngoài Home Screen.
- Lịch đặt ở góc trên trái, các dòng khác ở góc dưới trái. Có từ hai dòng khác trở lên thì chúng cao gần hết cỡ
  Medium, nên lịch sang góc trên phải.
- Widget chỉ có ảnh thì không viết gì lên ảnh; dòng "ShotDex" chỉ hiện khi widget không có gì cả.
- iPad: form sheet 580×720 (cỡ hệ thống 640 cắt mất dòng cuối).
- Tên tự đặt: một phần → tên phần đó ("Calendar"); hai phần → "Calendar and Music"; từ ba trở lên → "My Widget";
  trùng thì thêm số.
- **Quyền không hỏi khi đang chọn.** Chọn Music mà quyền chưa hỏi thì hỏi lúc bấm ✓ (cùng luật "chính tay bật",
  §5e). Lịch và vị trí vẫn nằm sau nút Allow trong màn sửa. Từ chối thì widget vẫn được tạo và nói quyền đang tắt.

## 3. Màn sửa một widget

Cấu trúc (v3): **một danh sách cuộn** — hàng đầu là bản xem trước (kèm một dòng nhắc chọn dòng), ngay dưới là
hàng menu **Size**, rồi **dải 4 tab**, rồi các mục của tab đang chọn.

**Chỉ một điều khiển phân đoạn trên cả màn — dải tab** (user 2026-12-09: "quá nhiều segment, loạn"). Bản
trước xếp chồng tới năm hàng phân đoạn/chip (cỡ, chip, tab, Apply To, Photo/Album); mọi lựa chọn khác giờ
là **hàng menu** kiểu Settings (tên trái, giá trị + ⌄ phải, chạm mở menu hệ thống). Luật: danh sách ngắn cố định
(Format, Style, Days, Source, Apply To, Change Photo, Order, Legibility) là menu ⌄; chỉ hàng **mở màn mới**
(Album, Calendars, Typeface) giữ dấu ›. Khi bản xem trước khuất, **dải mini** hiện
dính trên cùng.

| Thành phần | Chi tiết |
|---|---|
| Chuyển cỡ | **hàng menu "Size"** trong một thẻ riêng ngay dưới bản xem trước, trên dải tab — luôn thấy dù đang ở tab nào (user 2026-12-09: nút nhỏ trên thẻ xem trước khó nhìn); giá trị "Medium ⌄"; menu liệt kê: Small 158×158 · Medium 329×158 · Large 329×345 — đúng số đo iOS dùng trên máy 6,1". **Thêm** (v3, D9): **Tall** 334×550 trên Duo màn trong và iPad iOS 27+, **Extra Large** trên iPad. Menu chỉ liệt kê cỡ mà thiết bị đang chạy đặt được |
| Chọn dòng | **bỏ hàng chip**. Chạm thẳng dòng trên bản xem trước (§4). Dưới bản xem trước một dòng chữ phụ: chưa chọn → "Tap a line to edit it"; đã chọn → "**Date** selected" + nút **Done** (bỏ chọn) bên phải, vùng chạm ≥ 44pt. VoiceOver: mỗi dòng trên bản xem trước là một nút có nhãn ("Date, button") |
| Dải tab (v3, D2) | **Content** · **Photo** · **Text & Color** · **Layout** — một điều khiển phân đoạn của hệ thống, cao ≥ 44pt; nhớ tab cuối theo design trong phiên |
| Dải mini (v3, D1) | ảnh thu nhỏ của chính mặt widget + tên design; vùng chạm ≥ 44pt; chạm → cuộn về bản xem trước to. Chiều cao chốt ở board, không phải hằng số mới |
| Hình học (khớp board, user 2026-12-11) | iPhone: hàng 52pt, thẻ cách nhau 16, dải tab sát mép thẻ (370 trên máy 402), Time và Date chung một thẻ, hàng con dưới một công tắc (Format, Style, Days…) thụt vào thẳng chữ của công tắc. iPad: cả danh sách là **một cột 720pt** ở giữa ô chi tiết, hàng 44pt, bản xem trước trong một thẻ, Time và Date **mỗi cái một thẻ**, icon công tắc nằm trong ô màu như sidebar Settings (Time chàm, Date đỏ, Calendar xanh dương, Weather xanh ngọc), hàng con không thụt và ghi đủ tên (**Time Format**, **Date Format**). Màn này không có tab bar. Công tắc màu accent như mọi màn Settings |
| Bàn phím mũi tên | bốn mũi tên bước 5% khoảng trống + nút đưa về giữa (tab Layout) |
| Thanh cỡ | **mọi dòng đều đổi cỡ được** (tab Layout) |

**Bốn tab chứa gì** (gom từ bảy mục cũ, không thêm mục nào ngoài phần v3):

| Tab | Mục | Ghi chú |
|---|---|---|
| **Content** | bốn hàng công tắc có biểu tượng: **Time** · **Date** · **Calendar** · **Weather**; dưới mỗi công tắc đang bật là các tuỳ chọn của nó (định dạng giờ/ngày; kiểu lịch **Style** và số ngày **Days** — hàng menu, lịch hiển thị, quyền lịch; đơn vị, cao/thấp, địa điểm, quyền vị trí) | công tắc **luôn ở đầu**, tắt thì phần dưới ẩn |
| **Photo** | **Source** (hàng menu: Photo / Album), **Change Photo** (7 mức), **Order** (Random / In Order), nhóm **Effects** (**Apply To** hàng menu, **Brightness**, **Blur** — thay hàng Dim Photo), Photo Zoom, Reset Photo Framing, Remove Photo | §5, §5d |
| **Text & Color** | dòng đầu cho biết đang sửa cho ai: **All Lines** (không chọn dòng nào) hoặc **Time / Date / Calendar / Weather** (dòng đang chọn trên bản xem trước). Rồi Typeface, Bold, ô màu (Smart + 8) — **riêng từng dòng** (§6b); Monospaced Digits, Legibility, Text Size — chung cả widget | §6, §6b |
| **Layout** | dòng đang chọn: Position, nudge pad, thanh cỡ, Center, Deselect; Stack Everything Together; **Tall Layout** (chỉ khi cỡ Tall/Extra Large được chọn ở dải cỡ — §5c) | §4 không đổi |

- **Chú thích dưới mục chỉ còn một dòng**. Đoạn văn cũ (vd "Sizes are for the medium widget; the small
  and large ones scale from them", "ShotDex copies the photos into the widget's own storage…") bỏ khỏi
  màn; điều cần biết chuyển vào tên hàng hoặc trạng thái hàng.
- **Không chọn dòng nào = sửa cả widget** (thay chip "Photo" cũ); chạm vùng ảnh trống trên bản xem trước cũng bỏ chọn.
- **Chọn một dòng trên bản xem trước thì chuyển sang tab Layout** (trừ khi đang ở Text & Color — §6b) — thay luật cũ "cuộn tới Arrangement".
  Chỉ chuyển khi đi **từ không-chọn-gì sang có chọn**; bỏ chọn thì tab giữ nguyên.
- **Cửa sổ thấp (Z4) — bỏ.** Popover Large ra đời vì bản xem trước ghim ăn 58–76% chiều cao 669pt; khi bản
  xem trước cuộn đi cùng danh sách (D1) thì Large và Tall vẽ thẳng trong danh sách như mọi máy. AC-20…24
  (chưa làm) bị thay bằng AC-31.
  Chốt 2026-12-09: bỏ hẳn popover — một đường cho mọi máy; trên Duo phải cuộn mới tới dải tab.
- Calendar và Weather **không bị khoá theo loại widget** — widget mới bật đúng các phần đã chọn ở New Widget (§2b); widget có sẵn lúc đầu bật giờ và ngày.
- "Stack Everything Together" và "Reset Photo Framing" **không hỏi lại** (giữ nguyên).
- **Không có gallery mẫu** khi tạo widget (D2): New Widget chỉ hỏi các thành phần (§2b), rồi mở màn cài đặt của widget đó.

## 4. Đặt từng thành phần

Chạm một dòng trên bản xem trước để **chọn** (viền nét đứt + bốn chấm góc), kéo dòng đó đi **một mình**,
phóng để đổi cỡ **chính dòng đó**.

- Thành phần **cùng vị trí vẫn xếp chồng thành một khối**, nên một widget chưa ai sắp xếp trông y như cũ;
  kéo một cái ra thì những cái còn lại **ghim tại chỗ**, không trôi theo.
- **Khối không đè lên nhau** (thuần, có test — `PhotoWidgetLayout.separated`): mỗi khối đặt theo vị trí
  của nó, rồi từ trên xuống khối nào chạm khối phía trên **cùng cột** thì bị đẩy xuống ngay dưới; từ dưới
  lên khối nào lố mép dưới thì trượt lên, đẩy các khối trên theo. Khối đặt cạnh nhau không bị đụng. Cả cột
  cao hơn widget thì không có chỗ, các khối trên cùng mới chồng. Sắp xếp bằng `Layout` (đo ngay khi vẽ),
  vì widget chỉ vẽ một lần. Dòng sự kiện lịch rộng bằng chữ của nó, tối đa bằng widget — không chiếm
  hết bề ngang.
- **Chạm trúng từng dòng, không phải cả khối**: mỗi dòng tự báo khung của nó, và phép chọn (thuần, có test)
  lấy dòng **nhỏ hơn** khi hai dòng chồng nhau, lấy dòng gần nhất trong **10pt** khi chạm hụt, xa hơn thì
  bỏ chọn. Bản cũ chọn theo *khối* và trả về dòng đầu, nên chạm vào ngày lại chọn đồng hồ và không cách nào
  với tới dòng dưới.
- **Đường gióng khi kéo** (thuần, có test): hút vào **giữa**, vào **mép**, và vào **thẳng hàng với thành
  phần khác**; ngưỡng 6% khoảng trống. Giữa và thẳng hàng thì vẽ đường vàng, mép thì không — biên widget đã
  tự thấy.
- Vị trí lưu bằng **một phân số của khoảng trống**, thay hẳn năm vị trí góc cũ. File cũ chỉ được **đọc,
  không bao giờ ghi lại**, nên ai từng đặt chữ ở góc nào thì lần kéo đầu bắt đầu từ đó.
- **Widget và bản xem trước dùng chung một phép đặt** — một dòng không thể nằm hai chỗ khác nhau giữa hai bên.

## 5. Ảnh nền (tab Photo)

- **Bám tay kể cả ở mức 1×**, phóng tối đa **3×**, chọn nguồn Photo / Album qua ô chọn hệ thống và lưới
  cover dùng chung với Collections — giữ nguyên như bản trước.

### 5b. Album tự đổi ảnh (v3, D6, D8)

- **Change Photo**: 15 Minutes · 30 Minutes · 1 Hour · 3 Hours · 6 Hours · Every Day · Never — mặc định
  **1 Hour** cho album mới chọn. Hàng chỉ hiện khi nguồn là album.
- **Order**: **Random** (mặc định) · **In Order**. Random là hoán vị **cố định theo design** đổi mỗi vòng —
  không lặp lại một ảnh trước khi đi hết các ảnh đang giữ, và hai widget cùng design hiện cùng một ảnh.
- Menu **Edit Widget** trên Home Screen có **cùng 7 mức** cộng "As Set in ShotDex" (EX-02 §3).
- Ảnh đổi đúng mốc chu kỳ tính từ nửa đêm địa phương (15 phút: :00 :15 :30 :45; 3 giờ: 0h 3h 6h…), nên
  đổi mức không làm ảnh nhảy lung tung giữa chu kỳ.
- **Giữ tới 48 ảnh mỗi album** (thay 12). Album nhiều hơn thì mỗi lần app làm mới thay **tối đa 12** ảnh
  bằng ảnh chưa giữ, nên lâu dần đi hết album. Ảnh mới thêm vào album được lấy ở lần làm mới kế tiếp.
  "Mới thêm" = **có trong album bây giờ mà không có trong danh sách lần trước** (`seen-assets.txt` cạnh
  các khung, `PhotoWidgetSnapshot.recentlyAdded`), không theo ngày chụp: ảnh 2019 mới bỏ vào album hôm
  nay vẫn là ảnh mới. Quét album, so danh sách và ghi file chạy ngoài main thread;
  **"Refresh Now" thôi là bước bắt buộc** — giữ hàng đó nhưng chỉ như nút làm mới ngay.
- **Cách đi hết album** (pure, `PhotoWidgetSnapshot.albumSelection`): ảnh còn trong album thì giữ; ảnh thêm
  từ lần trước vào trước; rồi một con trỏ (`cursorAssetId` trong snapshot) đi vòng album từ chỗ lần trước
  dừng. Còn chỗ thì lấp đủ; đầy 48 thì đổi tối đa 12, bỏ những ảnh con trỏ đi qua lâu nhất. File khung đặt
  tên theo ảnh nên ảnh giữ lại không phải dựng lại. App làm mới album khi vào foreground, **cách nhau ít nhất
  12 giờ** cho mỗi design. Hạt giống của Random là tên thư mục khung, nên hai widget cùng design (và cùng album)
  hiện cùng một ảnh. Mỗi khung 1600px ≈ 450 KB, nên 48 khung ≈ 22 MB; thư mục
  theo album hay ảnh lẻ được giữ chừng nào còn widget đọc, và dọn sau **14 ngày** không ai đọc (EX-02 §4).
- Album rỗng / bị xoá / chỉ có video: hàng nguồn nói rõ ("No photos in this album") và widget giữ ảnh cũ
  đã chép cho tới khi người dùng đổi nguồn. Không có quyền, ảnh không còn, hoặc iCloud không tải được cũng có
  một dòng riêng dưới Source, kèm việc cần làm (2026-12-25).
- **Render hỏng không làm mất ảnh đang có**: giữ file cũ, lần làm mới sau thử lại. Chỉ tải được bản nhỏ thì tạm
  dùng bản đó và cũng thử lại. **Remove Photo** là cách duy nhất xoá ảnh, và xoá ngay trên widget.

### 5c. Bố cục cỡ cao (v3, D10)

Hàng **Tall Layout** (tab Layout) với hai lựa chọn, **mặc định Photo on Top**:

- **Photo on Top** — ảnh chiếm ~45% trên, giờ/ngày đặt trên ảnh; dưới là danh sách sự kiện trên nền tối lấy
  màu từ ảnh (cùng lưới độ sáng §6).
- **Full Photo** — ảnh phủ kín, danh sách sự kiện trên một tấm kính mờ ở nửa dưới.

Design không bật lịch thì cả hai kiểu vẽ ảnh phủ kín. Cỡ Small/Medium/Large không có lựa chọn này.

### 5d. Hiệu ứng ảnh: sáng/tối, mờ, vùng áp (v3, 2026-12-09)

Nhóm **Effects** ở tab Photo, ba hàng, thay hàng **Dim Photo** cũ:

| Hàng | Giá trị | Mặc định |
|---|---|---|
| **Apply To** | **Whole Photo** · **Behind Text** — hàng menu | Whole Photo |
| **Brightness** | thanh trượt **−60 … +40**, bước 5, số hiện bên phải ("−10%") | **−10** (bằng Dim 10% cũ) |
| **Blur** | thanh trượt **Off … 100**, bước 5, số hiện "Off" hoặc "50%" | Off |

Mọi số bên phải thanh trượt trên màn này theo một luật (`PhotoWidgetReadout`): giá trị tương đối là
**%** (Brightness, Blur, Photo Zoom "150%", cỡ một dòng "120%"), cỡ chữ là **pt** ("34 pt"). Nút
nudge ở tab Layout **44 × 44pt**.

- **Brightness âm** = phủ đen, **dương** = phủ trắng (độ đục = giá trị/100). Trắng chặn ở +40 vì quá đó ảnh
  thành mảng sữa và chữ trắng hết đọc được; đen cho tới −60 như Dim cũ.
- **Blur 100** = bán kính **20pt** trên widget cỡ Small (tỉ lệ theo cạnh ngắn của widget, để cùng một design
  nhìn mờ như nhau ở mọi cỡ). Làm mờ bằng `blur` của SwiftUI **ở đúng cỡ pixel của widget** (một bộ đệm cỡ
  widget, không phải một lượt trên cả ảnh 1600px), nên extension vẫn trong trần bộ nhớ (NF-01) mà app không
  phải chép thêm một bản ảnh đã mờ cho mỗi khung. Bản xem trước và widget dùng chung một view
  (`PhotoWidgetEffectLayer`). *(Đổi 2026-12-10 khi code: bản spec đầu định để app vẽ sẵn ảnh mờ.)*
- **Behind Text**: hiệu ứng chỉ áp trong một **mảng mềm sau từng dòng** (khung chữ của dòng nới 8pt mỗi phía,
  góc theo token bo của widget, viền mờ dần 12pt) — ảnh phần còn lại giữ nguyên. Dòng kéo đi đâu mảng theo
  đó; hai dòng sát nhau thì hai mảng hoà làm một, không vẽ chồng tối gấp đôi.
- **Legibility** (tab Text & Color) vẫn riêng: Shadow/Scrim là của chữ, Effects là của ảnh. **Mặc định None** (user 2026-12-11: quầng mờ sau chữ xấu và người xem không biết tắt ở đâu) — design mới không có bóng chữ; muốn thì bật Shadow/Scrim. Behind Text +
  Blur là kiểu "kính mờ" sau chữ mà không thêm lựa chọn thứ tư vào Legibility.
- **Smart color** đo độ sáng **sau** Brightness: phủ đen nhân, phủ trắng kéo về 1 (`l + (1 − l)·b`). Blur
  không đổi độ sáng trung bình nên không vào phép đo.
- Bản xem trước áp đúng hiệu ứng như widget, đổi ngay khi kéo thanh trượt.
- Menu **Edit Widget** trên Home Screen giữ mục Dim Photo cũ (bây giờ đặt Brightness âm) — Blur và Apply To
  chỉ chỉnh trong app.
- Đổi ảnh (album tự đổi) giữ nguyên hiệu ứng: hiệu ứng thuộc design, không thuộc ảnh.

### 5e. Dòng Music — Apple Music (2026-12-12)

Nguồn: [intent](../../_intents/2026-12-12-widget-music-line.md), user nhận mọi phương án mặc định.

- **Tab Content**, thẻ riêng dưới Weather: công tắc **Music** (icon `music.note`, ô màu hồng trên iPad).
  Mặc định **tắt**. Bật lần đầu khi quyền Media Library chưa hỏi thì app hỏi quyền **ngay lúc đó** (không bao
  giờ hỏi khi mở app, và không hỏi khi design được đọc lại từ đĩa — chỉ khi chính tay bật). Dưới công tắc
  một hàng **Music Access**: Allowed / Denied (nút Open Settings mở Settings của iOS) / Not Requested (nút
  Allow Music Access) — cùng chữ với hàng Location Access. Quay lại app từ Settings của iOS thì hàng này và
  bản xem trước tự đọc lại quyền.
- **Trên widget** (một thành phần đặt riêng như Time/Weather, kéo được, đổi cỡ được, font/màu theo design):
  - **một hàng**: chữ bên trái — **tên bài** (đậm) trên, **nghệ sĩ** (nhỏ, mờ hơn) dưới, mỗi dòng 1 dòng,
    cắt "…" — và nút **bên phải** chữ: **Trước · Phát/Dừng · Sau** (SF Symbols `backward.fill` /
    `play.fill`·`pause.fill` / `forward.fill`). Nút đặt cạnh chữ chứ không xuống dòng, để Music chỉ tốn
    chiều cao của hai dòng chữ và lịch không bị đẩy mất;
  - vùng bấm **34pt**, cách nhau 4pt — nút widget, không phải nút app, nên không theo luật 44pt, nhưng đủ
    để bấm Dừng không trúng Sau (bỏ qua bài thì không undo được). Cỡ **Small**: chỉ còn nút Phát/Dừng.
  - Bấm nút chạy ngay trên Home Screen (App Intent của widget), **không mở app**; sau lần bấm intent đợi
    0,4 s rồi xin WidgetKit vẽ lại, để dòng hiện bài mới.
- **Chỉ Apple Music** (`MPMusicPlayerController.systemMusicPlayer`). Nhạc của app khác (Spotify, YouTube
  Music…) iOS không cho đọc hay điều khiển — widget không giả vờ.
- **Khi nào đúng bài:** widget đọc bài đang phát lúc dựng timeline; đang phát thì hẹn vẽ lại đúng lúc bài
  hết (thời lượng − vị trí hiện tại, **cộng 2 s** để Music đã sang bài kế khi widget đọc lại), cộng mỗi
  lần bấm nút. WidgetKit có hạn mức vẽ lại mỗi ngày, nên lần hẹn theo bài **không sớm hơn 15 phút** sau lần
  dựng trước: một bài 3 phút mà vẽ lại mỗi bài thì hết hạn mức trước trưa, và ảnh cũng thôi đổi. Bài ngắn
  hơn thì tên bài trễ tới mốc 15 phút hoặc tới lần bấm nút kế tiếp. Đổi bài bằng app khác thì widget có thể **trễ**
  tới lần vẽ lại kế tiếp.
- **Trạng thái rỗng:**
  - không có gì trong hàng đợi → "Not Playing" · dòng dưới "Apple Music" (nói rõ trình phát nào đang
    rảnh — Spotify có thể đang phát) + nút Phát (bấm thì phát tiếp hàng đợi của Music);
  - quyền bị từ chối hoặc chưa hỏi → "Music Access Needed" · "Tap to Allow" và **không** có nút; chạm
    dòng đó (Medium trở lên, `Link`) mở app tới **Utilities › Widgets** (deep link
    `shotdex://widget-settings`); Small chạm cả widget, trừ khi widget đang hiện một ảnh đã chọn — chạm
    ảnh vẫn mở ảnh. Đang có màn toàn màn hình khác che (editor, một sheet) thì màn đó giữ nguyên và Widgets đã
    sẵn ở tab Utilities khi đóng nó;
  - bài phát trực tuyến không có tên trả về → "Apple Music" thay cho tên bài.
- Không bìa đĩa, không Lock Screen ở v1.
- Bản xem trước trong app: quyền chưa có → vẽ đúng dòng "Music Access Needed" như widget sẽ vẽ; quyền có
  và đang có bài → bài thật; quyền có nhưng không có bài (sim không có Apple Music) → **bài mẫu** cố định
  ("Golden Hour" · "Sample Song" — chữ "Sample" nói rõ đây là mẫu) để bố cục vẫn chỉnh được.
- Chân thẻ: "Apple Music only. The song refreshes with the widget and right after you tap one of its
  buttons." — không hứa "cập nhật khi đổi bài", vì đổi bài trong app Music thì widget chỉ biết ở lần vẽ
  lại kế tiếp.

## 6. Màu chữ "Smart"

Lưu bằng một giá trị riêng thay cho mã màu, vì **màu chưa quyết được cho tới khi đo xong ảnh dưới chữ**.

- Một lưới độ sáng **16×16** dựng bằng cách vẽ ảnh **một lần** rồi đọc độ sáng từng ô (thuần, có test) —
  đúng kỹ thuật đã dùng cho lớp tối sau tên album, nhưng là **lưới** thay vì một điểm, vì widget đặt chữ ở
  đâu là do người dùng kéo nên một dải đáy cố định không còn trả lời được.
- Phép quy đổi từ vị trí chữ về vùng ảnh là **phép nghịch** của chính lớp vẽ ảnh ra, nên biết ô chữ đang nằm
  lên phần nào của ảnh thật.
- **Mỗi khối hỏi riêng** — đồng hồ kéo lên trời sáng và ngày để trên vách đá tối cần hai câu trả lời ngược
  nhau; một màu cho cả hai chính là chỗ ô màu cố định thua.
- Ngưỡng chuyển trắng/đen là **0,62**, **không** phải điểm hoà 0,18 của tương phản thuần: chữ luôn có bóng
  hoặc lớp tối nên màu trắng đi xa hơn nhiều. Brightness của ảnh vào phép đo (ảnh −60 là nền tối dù
  pixel gốc sáng — §5d). Không có ảnh thì Smart = trắng.
- **Lưới độ sáng chỉ dựng khi người dùng chọn Smart** — widget trả giá cho mọi lượt nó không cần, mà ô màu
  cố định thì không bao giờ hỏi câu này.
- **Hàng ô màu: 9 ô, lưới 3 cột**, ô Smart là một đĩa chẻ chéo trắng/đen bằng hai chặng cứng — **không
  blend**, vì ô đó đại diện một *lựa chọn giữa hai màu*, còn dải xám ở giữa đọc thành màu thứ ba. 4 cột thì
  màu tím đứng lẻ một hàng, nên 3 cột × 3 hàng.
- Nút ô màu từng đo được **38pt** dù đã đặt chiều cao tối thiểu 44: chiều cao đặt **ngoài** nút, mà kiểu nút
  phẳng chỉ nhận chạm ở chỗ nhãn vẽ — nên khung và vùng chạm phải nằm **bên trong** nhãn.

## 6b. Font riêng từng dòng (v3, chốt 2026-12-09)

- **Typeface, Bold và màu chữ** chọn được cho **từng dòng** (Time, Date, Calendar, Weather). Mỗi dòng lưu
  một **ghi đè tuỳ chọn**; trống nghĩa là theo kiểu chung của widget.
- Chọn ở tab **Text & Color**, theo dòng đang chọn trên bản xem trước: không chọn → sửa kiểu chung,
  hàng đầu ghi **All Lines**; chọn một dòng → chỉ sửa dòng đó, hàng đầu ghi tên dòng.
- Dòng đã có ghi đè thì hàng tương ứng có nút **Use Widget Style** để xoá ghi đè. Đổi kiểu chung **không**
  đè lên dòng đã có ghi đè.
- **Chung cả widget, không tách**: Monospaced Digits, Legibility, Text Size (hệ số cỡ) — tách ra không đổi
  được gì nhìn thấy mà nhân số hàng lên bốn lần. Cỡ từng dòng vẫn chỉnh bằng thanh cỡ ở tab Layout (§4).
- Chọn một dòng trên bản xem trước khi đang ở tab Text & Color thì **ở lại tab đó** (luật "chuyển sang
  Layout" ở §3 chỉ áp khi đang ở Content hoặc Photo).
- Dữ liệu cũ không có ghi đè → mọi dòng theo kiểu chung (decode khoan dung, không migration).

## 7. Lưu

Kho cấu hình widget ghi **JSON trong vùng chia sẻ giữa app và widget**, chờ 400ms rồi mới ghi, và **ghi
ngay** khi rời màn. Đổi nguồn ảnh thì vẽ lại và bảo widget nạp lại.

## 8. Tiêu chí nghiệm thu

Xem [05](05-acceptance-criteria.md).
