# FS-06.08 — Smart Album

`FS-06.08` · `Core/Models/SmartAlbumQuery.swift` · `Data/Database/SmartAlbumStore.swift`
· `Features/Albums/SmartAlbumEditorSheet.swift` · bảng `smart_albums` · cập nhật 2026-11-06 (Also on Server tách khỏi Source)

**Một câu:** một bộ lọc có tên, lưu lại được — **không phải** smart album của hệ thống, vì hệ thống không
cho app tạo smart album có điều kiện riêng.

## 1. Quy tắc

- Điều kiện lưu thành **một chuỗi JSON trong một cột chữ** (cột giữ nguyên tên cũ nên **không cần đổi lược
  đồ**).
- Phải **tự mã hoá và tự giải mã chuỗi đó**, không dựa vào cơ chế lồng kiểu dữ liệu của thư viện database:
  lúc giải mã, thư viện đưa cả **dòng database** cho kiểu lồng bên trong, khiến nó không thấy danh sách điều
  kiện và **im lặng cho ra một truy vấn rỗng → album khớp cả thư viện**.
- Điều kiện chưa đủ dữ liệu bị **bỏ qua** khi biên dịch — một dòng đang gõ dở không được làm kết quả về 0
  (khi khớp tất cả) hay nở rộng ra (khi khớp bất kỳ).
- Giải mã **khoan dung**: một điều kiện lạ thì **rơi ra**, không giết cả album
  ([BD-02](../../01-basic-design/BD-02-database-design.md)).

## 2. Model

Một truy vấn gồm **chế độ khớp** (tất cả = VÀ, bất kỳ = HOẶC) và **danh sách điều kiện**; mỗi điều kiện gồm
trường, phép so sánh và giá trị. Loại trường quyết định phép so sánh hợp lệ và ô nhập:

| Loại | Trường | Phép so sánh | Ghi chú |
|---|---|---|---|
| **chữ** | hãng máy, thân máy, ống kính, tên file, địa điểm | chứa · không chứa · đúng bằng · khác · **is missing** (trừ tên file) | so trên **cả bản đã chuẩn hoá lẫn bản gốc**; phép phủ định vẫn khớp cả dòng rỗng → gõ "R6" bắt được "Canon EOS R6" |
| **chọn** | khổ cảm biến · loại media · định dạng file · **cờ** · **Source** | là · không là (khổ cảm biến có giá trị *Unknown*) | Source: Photos Library và nguồn thư mục/ổ đĩa (FS-19) — **không còn server** từ 2026-11-06, xem *Also on Server* —, khớp ảnh có **bản sao còn đó, không ẩn** ở nguồn ấy; thẻ Statistics có điều kiện Source giữ nó, bỏ qua popup Source của màn (FS-18 04 §2); cờ gồm Pick · Reject · Unflagged, đọc từ bảng cờ riêng; định dạng gồm JPEG/HEIC/PNG/TIFF/GIF/DNG/RAW, mỗi cái ứng với một tập đuôi file; RAW gộp nhiều đuôi — **cùng bảng đuôi** của nhãn định dạng trên tile ([FS-28.04 §2](../FS-28-resize-export-raw/04-unsupported-raw.md)) |
| **số** | ISO · khẩu · tốc độ · tiêu cự | bằng · lớn hơn · nhỏ hơn · trong khoảng · **is missing** | tốc độ nhận cả `1/500` lẫn số thập phân; tiêu cự có công tắc **thật / tương đương Full Frame** |
| **ngày** | ngày chụp | **đúng ngày** (mặc định) · **trong tháng** · trong N ngày qua · trước · sau · trong khoảng · **is missing** | "đúng ngày" khớp **trọn ngày theo lịch địa phương** nên đúng cả ngày đổi giờ; "trong tháng" khớp trọn một tháng + năm theo lịch địa phương, ô nhập chọn tháng và năm; "N ngày qua" so với thời điểm hiện tại nên luôn sống |
| **Also on Server** (2026-11-06) | Also on Server | dải Yes / No + menu Server + dòng **Folder** | mục Photos có bản giống hệt từng byte trên folder đó của nguồn server; mục chưa kiểm xong không vào Yes lẫn No; chip `Also on NAS Home › Shared` / `Not on NAS Home › Shared` — [FS-19.07 §7](../FS-19-photo-sources/07-on-server-check.md); có thể giữ một album Photos đồng bộ — [FS-06.12](12-photos-album-sync.md) |
| **favorite** | favorite | — | một dải chọn Favorite / Not favorite |
| **vị trí** | vị trí | — | dải chọn **Has Location / No Location**, theo toạ độ, không theo tên địa điểm (S5) |
| **sao** | sao | là · ít nhất · nhiều nhất | ô chọn 0–5, 0 = *Unrated*; "ít nhất" chỉ nhận 1–5 (ít nhất 0 là cả thư viện). Sao hiện hành theo [FS-01.12 §4](../FS-01-library/12-rating-and-flags.md) |
| **keyword** (iOS 27) | keyword | có · không có · có keyword bất kỳ · không có keyword nào | hai phép sau không cần giá trị; ô nhập gợi ý keyword của thư viện, nhiều ảnh nhất trước; khớp không phân biệt hoa thường và dấu, trên gương keyword ([FS-02.07 §7](../FS-02-photo-detail/07-caption-and-keywords.md)) |
| **caption** (iOS 27) | caption | chứa · không chứa | trên gương caption, gấp hoa thường + dấu như cột địa điểm |
| **keyword** (iOS 27) | keyword | có · không có · có keyword bất kỳ · không có keyword nào | hai phép sau không cần giá trị; ô nhập gợi ý keyword của thư viện, nhiều ảnh nhất trước; khớp không phân biệt hoa thường và dấu, trên gương keyword ([FS-02.07 §7](../FS-02-photo-detail/07-caption-and-keywords.md)) |
| **caption** (iOS 27) | caption | chứa · không chứa | trên gương caption, gấp hoa thường + dấu như cột địa điểm |

**is missing** (S5) khớp ảnh mà trường đó **rỗng**, là phép cuối trong menu phép, không có ô nhập, và **luôn đủ
dữ liệu** nên không bị bỏ qua khi biên dịch. Bộ dựng dùng chung với Advanced Search, nên hai sheet có **cùng một
tập phép** ([FS-01.05b §2](../FS-01-library/05b-gear-menu-missing-data-and-sheet.md)).

- Có *is missing*: hãng máy, thân máy, ống kính, ISO, khẩu, tốc độ, tiêu cự, ngày chụp, khung giờ chụp, **địa điểm**.
- **Địa điểm *is missing*** khớp ảnh chưa có địa chỉ, **gồm cả ảnh có toạ độ mà lượt tra địa chỉ chưa tới**. Dòng
  điều kiện ghi chú thích thấy được *"Includes photos not yet looked up."* (K3).
- Không có *is missing*: tên file, định dạng, loại media, favorite, vị trí (đã có No Location), khổ cảm biến (đã
  có *Unknown*), sao và cờ (*Unrated* / *Unflagged* là giá trị).
- Danh sách phép dựng từ **loại trường** cộng một danh sách loại trừ; kiểm bằng cách lặp qua mọi trường.
- Tiêu cự: *is missing* theo công tắc đang chọn — *tương đương* rỗng khi máy chưa biết cảm biến dù có tiêu cự thật.
- Ảnh vừa được Adjust Date / Adjust Location rời album *is missing* / *No Location* ngay lần mở kế, vì album tính sống.

Hai trường **sao** và **cờ** mang lại tên trường của bản đã gỡ ở `v15`/`v16`. Không vướng: hai migration đó
đã chạy xong trước khi có album nào dùng tên mới ([BD-02 §4](../../01-basic-design/BD-02-database-design.md)).

Dưới iOS 27 menu chọn trường **không** có keyword và caption (ẩn, không mờ). Hai trường cũng có trong điều kiện của
biểu đồ Statistics — cùng bộ dựng, cùng SQL.

Dưới iOS 27 menu chọn trường **không** có keyword và caption (ẩn, không mờ). Hai trường cũng có trong điều kiện của
biểu đồ Statistics — cùng bộ dựng, cùng SQL.

**Loại media** chỉ đặt được qua dải All / Photo / Video, **không** có trong menu chọn trường
([FS-01.05](../FS-01-library/05-filtering-and-sorting.md)).

### 2b. Nhóm điều kiện lồng (2026-11-07)

- Một album có thể có **nhóm**: một danh sách điều kiện với Any/All riêng ("Any of the following are true"), tính như
  **một điều kiện** của album. Ví dụ: khớp tất cả — ISO 100–6400, *và* (ống kính FE 85mm *hoặc* XF56mm).
- **Một tầng** (như board `MAC_SmartAlbumEditor`); nhóm vẽ sau các điều kiện thường. Lưu trong JSON dưới khoá `groups`
  (không có nhóm thì không ghi khoá — đúng dạng cũ); đọc khoan dung: một nhóm hỏng chỉ mất nhóm đó.
- Dòng trống / dở và nhóm không còn điều kiện nào hợp lệ bị bỏ khi lưu (`cleaned`), nhóm vẫn được giữ — mọi sheet
  (iOS editor, Advanced Search, biểu đồ) lưu qua `cleaned` nên **không làm rơi nhóm** dù không sửa được nó.
- Dựng nhóm: chỉ trên Mac (⌥-click **+**). iOS hiện mỗi nhóm thành một hàng chỉ đọc có nút xoá; thanh điều kiện / chip
  (iOS và Mac) hiện nhóm là **một chip** "(A or B)", × xoá cả nhóm.

## 3. Sheet soạn

Board: `PH_SmartAlbumEditor` · `IP_SmartAlbumEditor` · `DI_SmartAlbumEditor` · `DC_SmartAlbumEditor`.

Bố cục kiểu smart album trên máy tính, dùng chung với Advanced Search ([FS-01.05 §2](../FS-01-library/05-filtering-and-sorting.md)):
tiêu đề kèm **số ảnh khớp** · ô **tên** · **một hàng** loại media + chế độ khớp · mục **Conditions**.

- **Loại media và chế độ khớp chung một hàng cao 44pt** (S4), đúng hàng của bộ dựng dùng chung
  ([FS-01.05b §3](../FS-01-library/05b-gear-menu-missing-data-and-sheet.md)): dải All / Photo / Video bên trái,
  *Match* + dải All / Any bên phải. VoiceOver đọc hai control riêng: *"Media Type"*, *"Match"*.
  - Câu giải thích khớp tất cả / bất kỳ là **một dòng chú thích dưới hàng**; câu "Counts as one of the
    conditions…" thay nó khi khớp bất kỳ và có chọn loại media.
  - Không vừa một dòng (bề ngang 375pt, cỡ chữ trợ năng) → hai dải xuống hai dòng trong cùng hàng, không cắt chữ.
- **Số ảnh khớp** (S4) nằm **ngay dưới tiêu đề sheet, cạnh nút Save**: iOS 26 là phụ đề của thanh điều hướng,
  trước 26 là tiêu đề hai dòng. *"Matches 1,284 photos"* — có dấu phân cách, số ít *"Matches 1 photo"*.
  - Chân mục Conditions **không còn** số đếm. Không có điều kiện hợp lệ → không hiện dòng đếm.
- Mỗi điều kiện là một dòng hai tầng: menu chọn trường + menu phép so sánh + nút **"−"** ở tầng trên, ô nhập
  giá trị ở tầng dưới (vẫn vuốt để xoá được). Cộng nút **"Add Condition"** — **không** hiện sẵn cả loạt
  trường như bản cũ.
- Số ảnh khớp **cập nhật sống**: chạy ngoài luồng chính, chờ 300ms và **huỷ lượt cũ khi có lượt mới**, nên
  không bắn một câu đếm toàn thư viện theo từng phím.
- **Gợi ý ngay dưới ô nhập** cho máy và ống kính: nguồn là một bộ nhớ đệm dùng chung (ba câu quét danh sách
  riêng biệt chạy ngoài luồng chính rồi cache; index xong thì làm mới). Lọc theo chuỗi con không phân biệt
  hoa thường, **tối đa 12 và dừng quét ngay khi đủ**; vẫn gõ tự do được.
- Tiêu cự có nhãn **"mm"** cố định bên phải và ô chỉ nhận chữ số — để không gõ đơn vị vào giá trị.
- Nút Save tắt khi tên rỗng hoặc không có điều kiện hợp lệ; lúc lưu chỉ giữ điều kiện hợp lệ.
- **Thay đổi chưa lưu không mất vì vuốt nhầm** (C1). Sheet **có thay đổi** khi tên, chế độ khớp, loại media
  hay điều kiện hợp lệ khác lúc mở; một dòng điều kiện trống vừa thêm không tính.
  - Có thay đổi: vuốt xuống (và chạm ra ngoài sheet trên iPad) thì sheet **bật về và hiện ngay** alert
    *"Discard Changes?"* · **Discard** (đỏ) · **Keep Editing** — như Mail (K4). Cancel mở cùng alert.
  - Không có thay đổi: vuốt và Cancel đóng ngay, không hỏi. Save không bao giờ hỏi.
  - Ra nền rồi vào lại: thay đổi còn nguyên. Duo inner (compact height): sheet toàn màn, không vuốt được, chỉ có Cancel.

### 3c. Đợt giống Photos (2026-11-13)

Nguồn: [intent](../../_intents/2026-11-13-smart-album-like-photos.md) · bằng chứng
[Photos 12 RE](../../_research/2026-11-13-photos-smart-album-re.md) · quyết định `.planboard/smart-album-photos`.
Thay các dòng §3 / §6 mâu thuẫn bên dưới; phần còn lại của §3 giữ nguyên.

**Sheet soạn** (iPhone · iPad · Duo; Mac theo §3c-Mac):

- **Một điều kiện → không có All / Any** (D1): hàng Match chỉ ghi *"Match the following condition"*; từ hai điều
  kiện (dòng hoặc nhóm) mới có dải All / Any và câu chú thích. Dải loại media vẫn đứng nguyên chỗ.
- **Mỗi dòng có − và +** (D2), như dòng của Photos: − xoá dòng (vuốt xoá vẫn được), + **chèn một dòng mới ngay dưới
  dòng đó**, cùng trường với dòng đang bấm, giá trị trống. Hai nút 28pt trong vùng chạm 44pt, cách nhau ≥ 8pt.
  Nút *Add Condition* cuối danh sách giữ nguyên (thêm vào cuối).
- **Đổi trường của một dòng giữ giá trị khi còn hợp** (A4): cùng loại số → giữ số và khoảng; cùng loại chữ → giữ chữ;
  khác loại → về trống. Phép so sánh giữ nếu loại mới có nó.
- **Thanh đếm ở đáy sheet, luôn thấy** (D3, thay *"số ảnh khớp ngay dưới tiêu đề"* của §3): *"1,284 photos match"*
  (số ít *"1 photo matches"*), cùng dòng phụ *"N incomplete condition won't be saved."* và *"Photos not checked yet
  aren't counted."* khi có. Chưa có điều kiện hợp lệ → đếm **cả thư viện** (album rỗng khớp tất cả). Đang đếm lại →
  **giữ số cũ, mờ 50%** tới khi có số mới (A2), không bao giờ trống. Chân mục Conditions không còn dòng đếm.
- **Lưu lỗi thì báo** (A3): alert *"Couldn't Save Smart Album"* · *Try Again* · *OK*; sheet không đóng.

**Album đang mở** (D4):

- Thanh trên có nút **⋯** cạnh Select: *Edit Smart Album…* · *Rename…* · *Duplicate* · *Delete Smart Album* (đỏ).
  Filter / Sort giữ ở nút Filter, không gộp.
- **Thanh điều kiện**: chạm vẫn mở popover điều kiện + trạng thái (giữ — nó là chỗ duy nhất đọc trọn trạng thái On Server / Original / Show in Photos App), popover có nút **Edit…** mở *Edit Smart Album* (thay cho ý "bỏ popover" lúc lập plan — bỏ thì mất chức năng).
- **Lưu xong, lưới và số đếm đổi tại chỗ**, tiêu đề đổi theo tên mới; không phải ra vào lại (A1).
- **Tự cập nhật** (A1): lưới, số đếm trên thanh và trên ô ở Collections đổi khi index ghi ảnh, khi kiểm NAS xong một
  đợt, khi ảnh bị xoá / thêm — gộp thay đổi trong 0,5 s, chạy ngoài luồng chính; đang cuộn thì không nhảy vị trí.

**Rename / Duplicate / Delete** (D5): cả ở ⋯ trong album lẫn menu nhấn giữ ô (Pin · Edit · Rename · Duplicate · Delete).

- *Rename…* là alert một ô chữ, chặn tên trùng như sheet soạn.
- *Duplicate* tạo *"<tên> copy"* (*"<tên> copy 2"*… nếu trùng), cùng điều kiện và nhóm, **Show in Photos App bật** ở
  bản sao như mọi smart album (người dùng chốt 2026-11-22, FS-06.12 §2 thắng; bản sao không điều kiện thì không có
  album); ô mới hiện ngay trong mục Smart Albums.
- *Delete* giữ luật hỏi lại hiện có khi album đang giữ trong Photos (FS-06.12).

**Điều kiện ngày** (D6): *is in the last* nhận **N + đơn vị** (days · weeks · months · years); thêm *is not in the
last* (ảnh cũ hơn mốc đó, cộng ảnh không có ngày thì **không** khớp). Tháng / năm tính theo lịch địa phương
(*3 months* = cùng ngày ba tháng trước). Album cũ *in the last N* (không có đơn vị) đọc là ngày.

**Điều kiện "Photo"** (D7): trường mới *Photo* · *is* / *is not* · một giá trị:
favorite · edited · tagged with GPS · RAW · video · Live Photo · burst · panorama · HDR · portrait · screenshot ·
screen recording · slo-mo · time-lapse · Cinematic · Spatial · animated.

- *edited* = Photos báo ảnh có chỉnh sửa (iOS 15+); *burst* = ảnh thuộc một burst; *tagged with GPS* = có toạ độ;
  *RAW* dùng cùng bảng đuôi với định dạng RAW; *animated* = GIF; *panorama* gồm pano ShotDex ghép (FS-14 §7).
- Không có: hidden (ShotDex không thấy ảnh ẩn), selfie, long exposure, ProRes, referenced, unable to upload.
- Hai dữ liệu mới (*edited*, *burst*) đọc ở lượt nhanh, không đọc file, vào hai cột `photo_metadata.hasAdjustments`
  và `photo_metadata.isBurst` (Bool; `isBurst` = `PHAsset.burstIdentifier != nil`, không lưu chính id burst). Ảnh
  index trước bản này được `backfillPhotoKindFacts` điền lúc mở app — trong lúc chưa điền (NULL) chúng không khớp
  *is* lẫn *is not* của hai giá trị ấy.

**§3c-Mac** (D8): giữ bố cục Mac (−/+ đã có, ⌥ dựng nhóm). Thêm: một điều kiện → không có All / Any; + chèn ngay dưới;
đơn vị ngày + *is not in the last*; trường *Photo*; *Delete Smart Album* và *Duplicate* trong menu ô và thanh header;
album đang mở tự cập nhật như iOS.

## 4. Biên dịch sang truy vấn

Mỗi điều kiện thành một mệnh đề, nối bằng VÀ (khớp tất cả) hoặc HOẶC (khớp bất kỳ). Cùng một bộ dịch được
dùng cho lưới và cho câu đếm. Một nhóm (§2b) là một mệnh đề trong ngoặc; nhóm có điều kiện hợp lệ mà không dịch ra
được gì thành `0` (không khớp ảnh nào) — không bao giờ nới album thành cả thư viện.

Bộ lọc đơn giản (chỉ VÀ) vẫn là đường của drill-down từ Statistics, của ô tìm kiếm và của chip trên thanh
điều kiện.

## 5. Tương thích ngược

Bộ giải mã **khoan dung**: đọc được dạng mới; không thấy danh sách điều kiện thì thử đọc dạng bộ lọc cũ và
chuyển sang điều kiện (chế độ khớp tất cả), để album lưu từ trước khi có bộ dựng điều kiện vẫn ra ảnh.

## 6. Hiển thị và mở

- Tile nằm trong mục "Smart Albums"; số ảnh và ảnh bìa tính **sống** (một câu đếm và một câu lấy đúng một
  ảnh), chạy ngoài luồng chính. Album 0 ảnh **vẫn hiện**.
- Chạm thì **mở chồng trong tab Collections**, **không** nhảy sang tab Library.
- Màn chi tiết có một thanh điều kiện **chỉ đọc** ở trên (số ảnh khớp, nhãn khớp tất cả/bất kỳ khi có nhiều
  hơn một điều kiện, và một chip mô tả từng điều kiện), rồi tới lưới. Model của nó soi gương model Library
  nên dùng chung viewer, chế độ chọn, Compare và xoá.
- **Đóng viewer thì lưới đưa tới ảnh vừa xem** (Q7), cùng luật với Library và On This Day
  ([FS-06.07 §4](07-on-this-day.md)): ô của ảnh cuối cùng trong viewer không thấy trọn thì lưới cuộn, không hoạt
  ảnh, tới khi ô thấy trọn; ô đã thấy trọn thì lưới đứng yên.
- Giữ lâu trên tile → menu Pin / Edit / Rename / Duplicate / Delete (§3c).
- Menu Filter / Sort trên thanh trên, lọc chồng lên điều kiện đã lưu: [FS-06.09](09-album-filter-menu.md). Menu
  này dùng chung với Library nên có cả mục kiểu chụp **Unsupported RAW** ([FS-01.05 §3](../FS-01-library/05-filtering-and-sorting.md)).

## 7. Tiêu chí nghiệm thu

Phần cũ (§1, §2 trừ *is missing* / vị trí, §4–§5) **chưa có AC** — xem [README — Việc còn nợ](../../README.md#6-việc-còn-nợ).
Điều kiện *trong tháng*: [FS-07.03](../FS-07-statistics/03-acceptance-criteria.md) AC-18. Điều kiện *sao* và *cờ*:
[FS-01.12](../FS-01-library/12-rating-and-flags.md) AC-8.

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | (S4) iPhone 402×874, iOS 26.5 và 18.6 | mở *New Smart Album* | dải All / Photo / Video và dải Match All / Any nằm cùng một hàng (minY lệch ≤ 2pt), hàng cao 44pt; dòng chú thích khớp tất cả nằm dưới hàng; VoiceOver đọc *Media Type* và *Match* thành hai control | ⚠️ chưa có — đề xuất `Tools/design-board compare` trên `PH_SmartAlbumEditor` |
| AC-2 | (S4) điều kiện *Camera Model contains R6* khớp 1.284 ảnh, thêm 5 điều kiện nữa; iOS 26.5 và 18.6 | cuộn danh sách tới nút Add Condition | *Matches 1,284 photos* vẫn ngay dưới tiêu đề, cạnh Save (26.5: phụ đề thanh điều hướng; 18.6: dòng hai của tiêu đề); chân Conditions không có số đếm | ⚠️ chưa có |
| AC-3 | (S4) như AC-2 | gõ 3 ký tự vào ô giá trị trong 200ms | đúng 1 câu đếm chạy, bắt đầu ≥ 300ms sau phím cuối; dòng đếm đổi một lần | ⚠️ chưa có |
| AC-4 | (S4) Duo inner 951×669, sheet có tên + 3 điều kiện | mở sheet | tiêu đề + dòng đếm, tên, hàng media/khớp, 3 điều kiện và Add Condition thấy trọn không cần cuộn | ⚠️ chưa có — `DI_SmartAlbumEditor` |
| AC-5 | (S5) 100 ảnh, 30 không có ống kính | thêm *Lens is missing*, Save tên "No Lens" | dòng đếm *Matches 30 photos*; album mở ra 30 ảnh | ⚠️ chưa có — đề xuất `SmartAlbumMissingRuleTests` |
| AC-6 | (S5) mọi trường của bộ dựng | mở menu phép của từng trường | hãng máy, thân máy, ống kính, ISO, khẩu, tốc độ, tiêu cự, ngày chụp, khung giờ, địa điểm có *is missing* là mục cuối; tên file, định dạng, loại media, favorite, vị trí, khổ cảm biến, sao, cờ không có | ⚠️ chưa có — test lặp qua mọi trường |
| AC-7 | (S5) 100 ảnh, 40 không toạ độ | chọn vị trí *No Location*, rồi *Has Location* | lần lượt *Matches 40 photos*, *Matches 60 photos* | ⚠️ chưa có |
| AC-8 | (S5) album *No Location* 40 ảnh | Adjust Location 5 ảnh của nó trong viewer, đóng viewer | album còn 35 ảnh, tile ở Collections ghi 35 | ⚠️ chưa có |
| AC-9 | (S5) khớp bất kỳ: *Lens is missing* (30 ảnh) hoặc *ISO is missing* (20 ảnh, 10 trùng) | xem dòng đếm | *Matches 40 photos* | ⚠️ chưa có |
| AC-10 | (S5) album lưu với *Date Taken is missing* và một điều kiện có phép lạ trong JSON | mở lại app, mở album | điều kiện *is missing* còn nguyên; điều kiện lạ rơi ra, album vẫn mở | ⚠️ chưa có — mở rộng `SmartAlbumRuleDecodingTests` |
| AC-11 | (C1, K4) *New Smart Album*, gõ tên "Night" | vuốt sheet xuống | sheet bật về và alert *Discard Changes?* hiện ngay (Discard đỏ, Keep Editing); Keep Editing → tên "Night" còn nguyên | ⚠️ chưa có |
| AC-12 | (C1) như AC-11 | chạm Cancel, rồi Discard | cùng alert hiện; Discard đóng sheet, Collections không có album mới | ⚠️ chưa có |
| AC-13 | (C1) mở *Edit Smart Album* của album có sẵn, không sửa gì | vuốt sheet xuống | sheet đóng ngay, không có alert | ⚠️ chưa có |
| AC-14 | (C1) như AC-11 | cho app ra nền 60 s rồi mở lại | sheet còn mở, tên "Night" và các điều kiện còn nguyên | ⚠️ chưa có |
| AC-15 | (Q7) smart album 300 ảnh, lưới density 3 | mở ảnh thứ 5, vuốt tới ảnh thứ 120, đóng viewer | ô ảnh 120 thấy trọn trên lưới | ⚠️ chưa có |
| AC-16 | (S5, K3) 100 ảnh: 20 không toạ độ, 30 có toạ độ nhưng lượt tra địa chỉ chưa tới, 50 có địa chỉ | thêm *Place is missing* | dòng điều kiện ghi *Includes photos not yet looked up.*; *Matches 50 photos* | ⚠️ chưa có |
| AC-17 | (C1) như AC-11, trên iPad 1376×1032 | chạm ra ngoài sheet | sheet không đóng; alert *Discard Changes?* hiện | ⚠️ chưa có |
| AC-18 | (§2b) 5 ảnh sao 1–5, r1 r2 r5 được Pick | album *flag is Pick* + nhóm Any *(rating = 5, rating = 1)* | lưới và câu đếm ra đúng r1, r5; cùng các điều kiện để phẳng dưới All ra 0 | `SmartAlbumGroupTests.groupIsOneConditionOfTheAlbum` |
| AC-19 | (§2b, §5) JSON có `groups` | giải mã / mã hoá lại; JSON cũ không có `groups`; một nhóm hỏng | khứ hồi bằng nhau; cũ ra 0 nhóm và mã hoá lại không có khoá `groups`; nhóm hỏng rơi một mình | `SmartAlbumGroupTests` (`groupsRoundTripAndOldJSONHasNone`, `unreadableGroupDropsAlone`, `cleanedDropsBlankLinesAndEmptyGroupsButKeepsGroups`, `albumOfOnlyAGroupIsNotEmpty`) |
| AC-20 | (§3c D1) iPhone 402×874, sheet có 1 điều kiện | thêm điều kiện thứ 2 bằng +, rồi xoá nó bằng − | 1 điều kiện: không có dải All / Any, có chữ *Match the following condition*; 2 điều kiện: dải All / Any hiện; xoá về 1: dải ẩn lại | ✅ ui-drive `build/intents-loop/row7/iphone/03…05` (dump: 1 điều kiện *Match the following condition*, 2 → All/Any, xoá → ẩn lại); iPhone 26.5 sáng + tối (`iphone-dark/k02`); Mac `mac-row7-smartalbum.json` |
| AC-21 | (§3c D2) 3 dòng A, B, C | bấm + trên dòng A | dòng mới nằm giữa A và B, cùng trường với A, giá trị trống; Add Condition vẫn thêm vào cuối | ✅ `SmartAlbumPhotosParityTests/plusInsertsBelowOnTheSameField` + ui-drive `build/intents-loop/row7/iphone/04` (dòng mới Camera Model, giá trị trống) |
| AC-22 | (§3c D2) mọi thiết bị | dump dòng điều kiện | − và + mỗi cái có khung chạm ≥ 44pt, khoảng giữa ≥ 8pt | ✅ dump iPhone `build/intents-loop/row7/iphone/02` và Duo inner `build/intents-loop/row7/duo3/d01-six-top.json`: − và + mỗi nút 44×44 (x 292 / 336 iPhone, 769 / 813 Duo), glyph 28pt cách nhau 16pt; Mac theo bố cục Mac. iPad chưa chạy (sim tắt) |
| AC-23 | (§3c A4) dòng *ISO in range 100–6400* | đổi trường sang *Focal Length* | phép *is in range* và 100 / 6400 còn nguyên; đổi sang *Lens* thì giá trị trống | ✅ `SmartAlbumPhotosParityTests/changingFieldKeepsWhatStillFits` |
| AC-24 | (§3c D3) album 6 điều kiện, iPhone 402×874 và Duo inner 951×669 | mở sheet, cuộn tới cuối | thanh đếm nằm sát đáy, thấy được ở cả đầu và cuối danh sách; chân Conditions không có số | ✅ iPhone 402×874 `build/intents-loop/row7/iphone/06–07` (6 điều kiện, thanh y 479 trên bàn phím cả đầu lẫn cuối) + Duo inner 951×669 `build/intents-loop/row7/duo3/` (thanh y 575–669 khi cuộn đầu và cuối; cuối: Add Condition 501–555 thấy trọn trên thanh; ảnh `d-top.png`); chân Conditions không có số |
| AC-25 | (§3c D3) sheet mới, chưa điền điều kiện; thư viện 100 ảnh | mở sheet | thanh ghi *100 photos match* | ✅ `SmartAlbumPhotosParityTests/noValidConditionCountsTheWholeLibrary` + ui-drive `build/intents-loop/row7/iphone/02` (sheet mới ghi *113 photos match* = Library 87 ảnh + 26 video) |
| AC-26 | (§3c A2) như AC-24 | gõ thêm ký tự vào giá trị | số cũ vẫn hiện (mờ) trong lúc đếm, không lúc nào trống | 🟡 một phần — code giữ số cũ mờ 50% (`SmartAlbumEditorSheet.countBar`, `recomputeCount`); chưa chụp được: lúc đếm lại < 1,5 s, ngắn hơn mọi đường chụp (ghi chú ui-drive). Cần quay video hoặc thư viện 55k |
| AC-27 | (§3c A3) database chỉ đọc (DEBUG) | bấm Save | alert *Couldn't Save Smart Album*; sheet còn mở, điều kiện còn nguyên | ✅ `SmartAlbumPhotosParityTests/saveOnAReadOnlyDatabaseThrows` + cờ DEBUG `-SmartAlbumSaveFails` (`SmartAlbumStore.failIfAskedTo`, mọi lần lưu ném lỗi chỉ đọc): ui-drive iPhone 26.5 `build/intents-loop/row7b/iphone/03-save-failed` (alert *Couldn’t Save Smart Album* · *Your changes are still here. Try again in a moment.* · OK / Try Again) → `04-sheet-still-open` (sheet còn, điều kiện D800E còn); tối `iphone-dark/d03` |
| AC-28 | (§3c D4) album *Sony* đang mở, 40 ảnh | ⋯ → Edit Smart Album…, đổi *Sony* thành *Fujifilm* (12 ảnh), Save | sheet đóng, lưới 12 ảnh, thanh điều kiện mới, không rời màn | ✅ ui-drive `build/intents-loop/row7/iphone-b/09→13` (⋯ › Edit Smart Album…, thêm D800E + Any, Save: lưới 1 → 8 ảnh tại chỗ, không rời màn) |
| AC-29 | (§3c D4) như AC-28 | chạm thanh điều kiện, rồi *Edit…* trong popover | sheet Edit Smart Album mở với điều kiện của album | ✅ ui-drive `build/intents-loop/row7/iphone-b/14→15` (popover có *Edit…* → sheet Edit Smart Album với điều kiện của album) |
| AC-30 | (§3c A1) album *Favorite* đang mở | đánh dấu favorite một ảnh khác trong Photos / viewer | ≤ 2 s sau lưới có thêm ảnh đó, số đếm +1 cả trên thanh lẫn trên ô ở Collections | 🟡 một phần — `SmartAlbumPhotosParityTests/favoriteWriteWakesTheAlbumAndMovesItsCount` (ghi favorite vào `photo_metadata` đánh thức tín hiệu của album, đếm 1 → 2); đầu-cuối từ Photos (≤ 2 s, ô ở Collections) chưa đo: cần đổi favorite thật qua PhotoKit trên máy |
| AC-31 | (§3c D5) album *Night* | Duplicate (menu ô) hai lần | có *Night copy* và *Night copy 2*, cùng điều kiện; cả hai Show in Photos App **bật** (mỗi bản sao có album riêng trong Photos), lượt mặc định không đổi gì | ✅ `SmartAlbumPhotosParityTests/duplicateNamesCopiesAndShowsInPhotosOn` + ui-drive `build/intents-loop/row7/iphone-b/19–20` (ô *… copy* hiện ngay; hỏi xoá nói album ở lại trong Photos = bản sao bật Show in Photos App) |
| AC-32 | (§3c D5) album *Night* và *Day* | Rename *Night* thành *day* | bị chặn, báo trùng tên; Rename thành *Late* thì tiêu đề màn và ô đổi ngay | ✅ `SmartAlbumPhotosParityTests/renameRefusesTakenAndEmptyNames` + ui-drive `build/intents-loop/row7/iphone-b/17–18` (đổi tên: tiêu đề đổi ngay; tên trùng bị chặn). Row 7b: alert trùng tên là *Name Already Used* · *Another smart album is already called “<tên như đã gõ>”. Choose a different name.*; OK mở lại Rename với chữ đã gõ (`SmartAlbumPhotosParityTests/takenNameAlertUsesTheTypedName`; iPhone `build/intents-loop/row7b/iphone/05→05b`, tối `iphone-dark/d05`; Mac `row7b/mac/m01→m02`, `mac-dark/`) |
| AC-33 | (§3c D6) ảnh chụp 10 ngày, 40 ngày, 400 ngày trước | *in the last 1 months*; *in the last 1 years*; *not in the last 1 years* | lần lượt 1 / 2 / 1 ảnh | ✅ `SmartAlbumPhotosParityTests/lastAndNotLastWithCalendarUnits` (+ `monthsBackIsTheSameDayNotThirtyDays`; nằm ở file parity, không ở `SmartAlbumOperatorTests`) |
| AC-34 | (§3c D6) JSON cũ `inLastDays` 30, không có đơn vị | giải mã | đọc là 30 ngày; mã hoá lại khứ hồi | ✅ `SmartAlbumPhotosParityTests/oldInLastDaysJSONReadsAsDaysAndRoundTrips` |
| AC-35 | (§3c D7) mỗi giá trị của trường Photo | hàng mẫu có / không có thuộc tính đó | *is* khớp đúng hàng có, *is not* khớp đúng hàng không có; *edited* / *burst* của hàng chưa đọc (NULL) không khớp cả hai | ✅ `SmartAlbumPhotosParityTests/everyPhotoKindSplitsHasFromHasNot` (lặp `PhotoKind.allCases`) |
| AC-36 | (§3c D7) index một thư viện demo | xem cột mới | `hasAdjustments`, `isBurst` được ghi ở lượt nhanh; hàng cũ được `backfillPhotoKindFacts` điền lúc mở app | ✅ tầng store — `SmartAlbumPhotosParityTests/fastPassWritesEditedAndBurstAndOldRowsAreFilled`. Đọc `PHAsset.hasAdjustments`/`burstIdentifier` chưa test (cần asset thật) |
| AC-37 | (§3c-Mac) Mac | menu ô smart album | có Edit, Rename, Duplicate, Delete Smart Album; Delete hỏi lại khi giữ trong Photos | ✅ `mac-row7-smartalbum.json` (`build/intents-loop/row7/mac/`: menu ⋯ ở header và menu chuột phải hàng sidebar có đủ 4 mục; Delete hỏi lại; Duplicate → *Night ISO 3200+ copy*) + tối `build/intents-loop/row7/mac-dark/`. Chưa: ô ở màn Albums, câu hỏi xoá dạng *giữ trong Photos* (album demo không có link) |
