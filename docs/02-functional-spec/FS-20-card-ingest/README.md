# FS-20 — Nhập từ thẻ nhớ (mọi thiết bị)

`FS-20` · tier B (lưới thẻ) + inspector · `Features/Ingest/`, `Domain/Ingest/`, `Data/Sources/Ingest/` · test `ShotDexTests/Ingest*Tests.swift`, `CardCatalogTests`, `CardHashPassTests`
· cập nhật 2026-10-04 · nguồn: intent [Mac](../../_intents/2026-10-04-macos-app.md) (D8) và
[iPad](../../_intents/2026-10-04-ipad-mac-style.md) · board `MAC_Ingest`, `MAC_IngestProgress`, `IP_Ingest`, `IPP_Ingest`,
`PH_Ingest`, `PH_IngestProgress`, `DI_Ingest`, `DI_IngestProgress`, `DC_Ingest`

**Một câu:** cắm thẻ (hoặc máy ảnh) → ShotDex liệt kê ảnh mới trên thẻ, bỏ qua ảnh đã nhập → chép vào một
thư mục nguồn (và một ổ backup), đặt tên theo mẫu, ghi metadata vào sidecar `.xmp`, kiểm từng bản chép, rồi
nhả thẻ. Ảnh chép xong là ảnh của một nguồn thư mục (FS-19), không vào Photos.

## 1. Người dùng cần gì

Sau buổi chụp: thẻ 64 GB, ~800 khung mới, vài trăm khung đã chép hôm trước. Họ muốn đổ phần mới vào ổ lưu trữ
theo năm/ngày, tên có ngày, có một bản backup trên ổ thứ hai, gắn tên tác giả, và **biết chắc** mọi bản chép
khớp từng byte trước khi format thẻ. Hôm nay phải làm bằng Finder hoặc Lightroom rồi mới mở ShotDex.

## 2. Khác FS-10 (Import đã bỏ) ở đâu

| | FS-10 (đã gỡ 2026-09-24) | FS-20 |
|---|---|---|
| Đích | thư viện Photos | **thư mục trên đĩa**, thành nguồn thư mục (FS-19); Photos không đổi |
| Nguồn | folder bất kỳ, lọc RAW | thẻ nhớ hoặc máy ảnh đang cắm |
| Lối vào | hàng trong Settings | hàng thẻ trong nhóm Sources, chạm mới mở (§4) |
| Thiết bị | iPhone, iPad | Mac, iPad, iPhone, Duo (§9) |

Lý do FS-10 bị bỏ ("ShotDex không quản lý file") không còn đúng khi app có nguồn thư mục (D3–D6): ở đó ShotDex
**là** nơi quản lý file, và nhập thẻ là cách file vào nguồn đó. FS-10 cần một dòng ngoại lệ trỏ về đây.

## 3. Cố ý không có
- Xoá hay format thẻ sau khi nhập — vì format phải làm trên máy ảnh; app xoá nhầm là mất bản duy nhất.
- Nhập vào Photos — Photos có màn nhập riêng của hệ thống.
- Sửa nội dung file ảnh — file chép nguyên byte; mọi thứ app ghi nằm trong `.xmp` (D3).
- Áp preset chỉnh màu lúc nhập — chưa ai đòi; làm sau bằng Paste Edits.

## 4. Lối vào và nhận thẻ

- Cắm thẻ (SD/CFexpress qua đầu đọc, hoặc máy ảnh USB) → một **hàng thẻ** hiện trong nhóm **Sources** của sidebar
  (tên ổ + glyph thẻ); rút thẻ → hàng biến mất. Bố cục iPhone: hàng nằm cùng chỗ với nguồn thư mục FS-19.
- **Chạm hàng mới mở** màn **Import from Card**, thay chỗ lưới; sidebar giữ nguyên. Cắm thẻ không tự mở màn,
  không có banner — *vì người cắm thẻ để đọc ảnh trong Finder/Files không muốn bị kéo đi.*
- Đầu màn: thẻ cắm vào (`EOS_DIGITAL · SD card · 41.2 of 64 GB used · Canon EOS R6 Mark II`), bên phải
  `812 new photos` / `234 already imported · skipped` và nút **Eject**.
- **Đọc thẻ qua hai đường**, cùng một màn:
  - khung truy cập máy ảnh của hệ thống — thấy thẻ có DCIM và máy ảnh USB, không phải chọn ổ; máy ảnh USB chỉ đi đường này;
  - chọn ổ thẻ **một lần** trong trình chọn của hệ thống, nhớ bằng bookmark; lần sau cắm cùng thẻ thì không hỏi lại.
- Thẻ không hiện qua khung máy ảnh → hàng thẻ có **Choose Card…** mở trình chọn ổ. Bookmark hỏng → chọn lại, câu của 07b §4.

## 5. Màn chọn ảnh

- Lưới xếp theo ngày chụp, **cũ trước**, nhóm theo ngày + nơi chụp. Ngày mà mọi ảnh đã nhập thì thu gọn thành
  một dòng (`Sunday, September 27 · Nara · 228 already imported`).
- Segmented **All 1,046 · New 812** (mặc định New), **Check All**, **Uncheck All**, bên phải `811 checked · 24.6 GB`.
- Ô ảnh mới có ô tick góc trên-trái, mặc định **tick**; chạm ô = tick/bỏ tick. Ô đã nhập có nhãn **Imported**,
  không có ô tick, không chọn được.
- Cặp cùng tên gốc khác đuôi (`.CR3` + `.JPG`) là **một ô**, chép cả hai, cùng tên mới khác đuôi (07b §5).
- **"Đã nhập"** = có trong lịch sử nhập theo **tên gốc + byte + giờ chụp**; chỉ đọc danh mục thẻ, nhãn hiện ngay khi mở.
- Hash nội dung chạy nền (~7 phút cho 41 GB ở 100 MB/s) rồi tinh chỉnh: khớp lịch sử mà hash khác → New; không
  trong lịch sử mà hash trùng ảnh của một nguồn thư mục → Imported. Import không chờ hash nền.
- Ảnh đã nhập mà file ở đích **không còn** (bị xoá, nguồn bị gỡ) → lại là **New**, tick như ảnh mới.
- Chép kèm: video **MP4/MOV** là một ô riêng (badge thời lượng); ghi âm **WAV** cùng tên gốc với ảnh đi cùng ô ảnh đó,
  cùng tên mới. Bỏ qua **THM** và file hệ thống của máy (thư mục MISC, file danh mục, file ẩn).

## 6. Inspector — đích, tên, metadata

Mac: inspector 300pt bên phải. iPad ngang: inspector 360pt; iPad dọc: sheet (như mọi inspector iPad).

| Section | Hàng | Luật |
|---|---|---|
| Destination | thư mục đích | popup: các nguồn thư mục đã có + **New Folder…**; dòng phụ `Joins the T7 RAW Archive source · 1.31 TB free`. Thư mục mới thành nguồn mới (FS-19) |
| | Folders | mẫu thư mục bằng token **Year** / **Date** theo ngày chụp; ví dụ `RAW/2026/2026-10-03` — cùng luật Date Folders của 07b §3 |
| Backup | công tắc + đích | **Also Copy to a Backup Drive**, mặc định tắt; đích là thư mục bất kỳ. Bản backup **không** vào thư viện |
| File Names | preset + ô mẫu | preset **Date and Number**; ô mẫu chip + chữ tự gõ; ví dụ dùng ảnh đầu mẻ `2026-10-03_Kyoto_6123.CR3` |
| Metadata | preset + 3 ô | preset có tên; **Creator**, **Copyright**, **Keywords** (chip, xoá được); luôn ghi `.xmp`, kể cả khi công tắc XMP trong Settings tắt |
| After Import | công tắc | **Eject EOS_DIGITAL After Import**, mặc định bật |
| Tóm tắt | footer | `811 photos · 24.6 GB · about 4 min to T7 RAW Archive` |

- **Một bộ token chung** cho Import và Export (07b §5): Original Name · Original Number · Date · Time · Camera · Lens ·
  Sequence · Text. Cùng chữ trên chip, cùng luật: ký tự exFAT cấm → `-`, token thiếu bị bỏ cùng dấu nối thừa, ≤ 200 ký tự.
- Công tắc XMP trong Settings (D3) tắt **không** chặn lượt nhập: preset metadata là yêu cầu rõ ràng, nên chỉ file của
  lượt nhập này có `.xmp`; ảnh khác trong nguồn vẫn theo công tắc.
- Nhớ sang lần sau: đích, backup, mẫu thư mục, mẫu tên, preset metadata, Eject. Nút **Import 811 Photos** (toolbar,
  nổi bật) mờ khi 0 ảnh tick, đích không mở được, ổ backup đang bật mà không cắm, hoặc thiếu chỗ (§7).

## 7. Chép, kiểm, backup

1. **Trước byte đầu:** tính toàn bộ tên của mẻ; kiểm chỗ trống ở đích và backup (tổng byte của mẻ).
2. Mỗi file: chép theo khối ≤ 1 MB vào tên tạm `.shotdex-part`, đọc lại, so SHA-256 với bản trên thẻ, rồi mới
   đổi sang tên thật (khuôn FS-15.02 §4). *Khác 07b §6 (không đọc lại) vì thẻ là bản duy nhất.*
3. Ghi `.xmp` cạnh file: preset metadata + ngày chụp. SHA-256 **cả file** của bước 2 dùng để kiểm và ghi lịch sử nhập;
   hash nội dung của nguồn (FS-19.02 §1, phần ảnh) băm từ **cùng các khối** đọc lúc chép, không đọc thẻ lần hai (D4, plan Q4).
4. Backup: chép cùng tên, cùng kiểm, sau bản chính của **cùng file**.
5. Bước 2–3 xong là ảnh vào nguồn, lưới cập nhật giữa mẻ. Mọi bản chính **và** backup đã kiểm → nhả thẻ (nếu bật),
   banner `Imported 811 photos. EOS_DIGITAL ejected.`

- **Không bao giờ ghi đè.** Tên trùng với file có sẵn ở đích, hoặc với file khác trong mẻ → ` (2)`, ` (3)`…
  (07b §6 Keep Both); so không phân biệt hoa thường.
- **Tiến độ không chặn màn.** Chân sidebar `Importing from EOS_DIGITAL 51%`, nguồn đích có vòng quay. Mac: panel **Window ›
  Activity** (⌥⌘0) — thanh Copy · Verify · Backup, file và trạng thái, **Pause**, **Stop Import…**; iPad: chạm chân sidebar.
- **Pause** (mọi thiết bị): file đang chép đi hết chép → kiểm → đổi tên, rồi mẻ chờ; **Resume** chép tiếp từ file kế
  (AC-28). Pause không nhả thẻ, không xoá gì.
- **Stop Import…** hỏi *"Stop importing? Photos already imported stay in “T7 RAW Archive”."* → dừng ≤ 1 s, xoá
  tên tạm; không nhả thẻ.
- **App ra nền giữa mẻ** (iPad, iPhone, Duo): iOS/iPadOS 26 xin hệ thống chạy tiếp như việc người dùng khởi động —
  tiến độ hiện ở giao diện hệ thống. Trước 26: dừng như Stop; quay lại có **Import Remaining** (07c §2).

## 8. Đường hỏng

| Hỏng | Phạm vi | Câu báo + lối ra |
|---|---|---|
| thẻ bị rút giữa mẻ | **dừng mẻ** ≤ 2 s | *"EOS_DIGITAL was disconnected. 412 of 811 imported."*; cắm lại → ảnh đã xong hiện Imported, **Import Remaining** |
| đích đầy | **dừng mẻ** | *"“T7 RAW Archive” is full — 412 of 811 imported."*; tên tạm bị xoá |
| thiếu chỗ trước khi chạy | không ghi gì | footer *"Needs 24.6 GB, 12.0 GB free on T7."*, Import mờ |
| ổ backup không cắm | không chạy | hàng Backup *Not connected*; footer *"Connect “LaCie Backup” or turn off backup."* |
| ổ backup bị rút giữa mẻ | bản chính chạy tiếp | thẻ **không** nhả; tổng kết *"Backup incomplete — 357 of 811."* + **Back Up Remaining** |
| SHA-256 lệch | một file | chép lại 1 lần từ thẻ; còn lệch → file lỗi, tên tạm xoá, không vào nguồn, thẻ không nhả, **Retry Failed** |
| file thẻ không đọc được | một file | tên file + *"Couldn't read this file from the card."*, mẻ chạy tiếp |

- Lỗi của **đích hoặc thẻ** dừng cả mẻ; lỗi của **một file** thì chạy tiếp — cùng luật FS-15.02 §4, 07c §3.
- Có lỗi thì thẻ **không bao giờ** tự nhả, kể cả khi bật Eject: người dùng không được format thẻ còn bản duy nhất.

## 9. Dữ liệu và ràng buộc

| Mặt | Ràng buộc |
|---|---|
| Lưu ở đâu | lịch sử nhập (thẻ, tên gốc, byte, giờ chụp, SHA-256, đường dẫn đích): **bảng riêng** ([BD-02](../../01-basic-design/BD-02-database-design.md)), `data-migration` duyệt. Preset metadata, mẫu, lựa chọn: cài đặt của app |
| Bộ nhớ | một file mỗi lúc, khối ≤ 1 MB; đỉnh RAM không tăng theo số ảnh ([NF-02](../../04-non-functional-design/NF-02-memory-and-resources.md)) |
| Hiệu năng | thumbnail lưới lấy từ preview nhúng (như FS-17), không giải mã RAW ([NF-01](../../04-non-functional-design/NF-01-performance.md)) |
| Riêng tư | không mạng; preset chỉ nằm trên máy ([NF-03](../../04-non-functional-design/NF-03-privacy-and-security.md)) |
| Thiết bị | Mac 1440×900 · iPad 1376×1032 ngang · iPad dọc 1032×1376, Duo trong 951×669, iPhone 402×874, Duo ngoài 466×678 (rail 84pt): inspector thành sheet dưới 1100pt (FS-21) |
| iOS 26 vs trước | iPad/iPhone/Duo: cùng hàng, cùng chữ ở hai nhánh; khác duy nhất là ra nền (§7) |
| Truy cập | ô đọc *"IMG_5884.CR3, checked"* / *"Imported"*; VoiceOver đọc phần trăm Copy/Verify/Backup |

iPhone và Duo có đủ nhập thẻ (luật "phone có mọi tính năng iPad"): iPhone USB-C đọc được đầu đọc thẻ, và đích là
nguồn thư mục FS-19 có trên mọi máy.

## 10. Tiêu chí nghiệm thu

27 AC ở [01-acceptance-criteria.md](01-acceptance-criteria.md).

## 11. Mac (row 26a, 2026-11-08)

Màn `MAC_Ingest` là một trang trong cửa sổ chính (không mở cửa sổ mới), mở từ hàng thẻ trong Sources.

- **Nhận thẻ.** File › Import from Card… (⇧⌘I) mở bảng chọn (không modal) ở `/Volumes`; chọn ổ thẻ hoặc thư mục
  DCIM. ShotDex nhớ thẻ bằng bookmark security-scoped (bookmark cũ tự làm mới) và liệt kê nó trong Sources mỗi khi
  ổ được gắn — đọc lại khi có sự kiện mount/unmount/app active, không dò mỗi giây như iPhone. Chọn thư mục khác trên
  cùng ổ thay thẻ cũ. Rút thẻ khi không chạy: trang về All Photos; rút giữa mẻ: lời kết của §8 hiện bằng toast rồi về
  All Photos.
- **Mặc định All** (board vẽ All, ngày đã nhập gập lại) — khác §5 (New) trên iPhone.
- **Header**: tên thẻ, `Memory card · 41.2 GB of 64 GB used` (dung lượng chỉ khi là ổ riêng; thư mục trên máy không
  hiện), `N new photos` / `N already imported · skipped`, Eject (tắt khi là thư mục, khi đang chạy, khi đang eject).
  Đang chạy: dòng tiến độ + **Stop Import…** hỏi lại (“Stop importing?” · Stop Import · Keep Importing; tự đóng nếu mẻ
  xong trước).
- **Mẻ không trọn** (§8): dải dưới header với lời kết + **Import Remaining** / **Retry Failed**.
- **Inspector 300pt**: Destination (popup các nguồn folder/drive, “Joins the X source · N free”, đỏ khi rút),
  Folders (Year / Date · Date · None + ví dụ), After Import › Eject X after import, thẻ tóm tắt (`N photos · size` +
  câu kiểm checksum, hoặc lý do không Import được, hoặc “Check the photos you want to import.”).
- **Eject sau import** chạy ở `MacIngestCards` (cả khi người dùng đã rời trang), chỉ khi mọi bản đã kiểm; dừng hash nền
  trước; không eject khi bất kỳ mẻ nào đang đọc. Toast “Imported N photos. X ejected.” hoặc lỗi eject.
- Hàng thẻ trong sidebar: % khi chạy, nút ⏏ khi eject được.
- **Inspector, phần còn lại (row 26b, 2026-11-13)** — theo board, từ trên xuống:
  - **Destination** popup có mục cuối **New Folder…**: bảng chọn thư mục (tạo được thư mục mới, nút *Import Here*);
    thư mục chọn thành nguồn mới (FS-19, đọc như Add Folder) và thành đích. Thư mục trùng/chồng nguồn có sẵn: toast lý
    do, đích không đổi.
  - **Backup**: ô **Also copy to a backup drive**; bật khi chưa có thư mục → mở bảng chọn ngay (huỷ → ô tắt lại). Popup
    đích backup (`LaCie Backup › Card Backups`, mục **Choose Folder…**). Dòng phụ *Copied and verified the same way. Not
    added to the library.*; ổ backup rút → dòng đỏ *X isn't connected. Connect it or turn off the backup.* và Import mờ (§6).
  - **File Names**: popup preset (Date and Number · Original Name · Date + Original; **Custom** khi mẫu tự gõ) + ô mẫu
    kiểu token field: token là chip, chữ tự gõ là chữ thường giữa chip; xoá chip bằng Delete. Dưới ô: 8 chip của AC-25,
    bấm = thêm token vào cuối (Text thêm `_Text`). `Example: 2026-10-03_Kyoto_6123.CR3` theo ảnh tick đầu tiên.
  - **Metadata**: popup preset (**None** xoá ba ô · các preset đã lưu · **Save as Preset…** hỏi tên · **Delete “X”** khi
    ba ô đang đúng một preset · **Custom** khi ba ô có chữ mà không khớp preset nào). Creator, Copyright (ô chữ), Keywords
    (chip có ×, gõ rồi Return hoặc dấu phẩy để thêm, không thêm trùng). Dòng phụ về `.xmp` (ShotDex không sửa nội dung file).
  - **Grid / List** trên toolbar: List là một dòng 40pt mỗi ảnh — ô tick (Imported: dấu ✓ xám, không tick được), ảnh nhỏ,
    tên (`IMG_5884.CR3 + JPG` khi có cặp), giờ chụp, loại, dung lượng hoặc *Imported*; ngày và ngày gập như Grid. Nhớ
    lựa chọn sang lần sau.
  - Mọi lựa chọn trên (trừ Grid/List, lưu riêng) nằm trong `IngestSettings`, nhớ sang lần sau như §6; preset metadata đã
    lưu đọc lỏng (một preset hỏng không làm mất các preset khác).
- **Tiến độ (row 27, 2026-11-14)** — board `MAC_IngestProgress`. Activity là popover (⌥⌘0, nút toolbar), không phải
  cửa sổ (luật ít cửa sổ); mẻ import đứng đầu popover, trên Background:
  - Đầu thẻ: `Importing from EOS_DIGITAL`, `412 of 811`, thanh tổng theo byte (cả phần đã chép của ảnh đang chép), dòng
    `To T7 RAW Archive › RAW/2026 · 12.6 GB of 24.6 GB · 2 min left` (thời gian còn lại theo nhịp của chính mẻ, không tính
    lúc Pause, chỉ hiện sau 3 s; Pause → `Paused`). Hai nút vuông: **Pause / Resume** (AC-28) và **Stop Import…** (hỏi
    như trang Import; Keep Importing mở lại popover).
  - Ba thanh: **Copy** `412 of 811 copied` · **Verify** `398 verified` (ảnh mà mọi file đã đọc lại khớp) · **Backup**
    `357 on LaCie Backup` (chỉ khi có backup).
  - Danh sách file: 3 ảnh xong gần nhất, ảnh đang làm (nền accent nhạt), 2 ảnh chờ — không bao giờ cả mẻ. Trạng thái:
    `Waiting · 31.4 MB` · `Copying · 18%` (thanh nhỏ) · `Verifying…` · `Verified` · `Verified · backing up` ·
    `Verified · backed up` (xanh) · `Couldn't copy` (đỏ). Runner chép tuần tự từng ảnh, nên không có hai ảnh cùng chạy
    như board vẽ; `Verifying` không có % (đích đọc lại file một lượt).
  - Dòng cuối: `N more photos waiting.` + câu kiểm SHA-256 (thêm `.xmp … with the <Creator> metadata` khi có metadata) +
    `EOS_DIGITAL ejects when every copy is verified.` khi bật Eject.
  - Pause → `Pausing after this photo…` tới khi runner dừng giữa hai ảnh, rồi `Paused` (thanh xám, đồng hồ thời gian
    còn lại dừng). Stop → `Stopping…`, hai nút mờ. Hộp hỏi đóng kiểu nào (Keep, Return, Stop) popover cũng mở lại.
  - Tiêu đề theo loại mẻ: `Importing from X` · `Importing the rest from X` (Import Remaining / Retry Failed) · `Backing
    up from X` (Back Up Remaining, ẩn Copy/Verify). Ảnh hỏng: dòng cuối có `N photos couldn't be copied — Retry Failed
    when the import ends.`; `copied` không tính ảnh hỏng; backup hỏng riêng: `Verified · backup failed`.
  - **Mẻ kết thúc không trọn** (Stop, đích đầy/rút, ảnh hỏng, backup thiếu) ở bất kỳ đâu: toast lời kết của §8 — thẻ và
    chân sidebar đã biến mất cùng mẻ.
  - Một con số cho mọi nơi: đầu trang Import, Activity, hàng thẻ % và chân sidebar, tiến độ hệ thống (iOS) đều đọc
    `liveProgress` (byte đã chép, tính cả ảnh đang chép).
  - **Chân sidebar** khi mẻ chạy: thẻ `Importing from EOS_DIGITAL 51%` + thanh (`Paused` khi dừng); bấm mở Activity; đứng sau
    chân upload (upload đang chạy thì chân upload hiện trước).
  - Runner báo bước của từng ảnh (`stage`: copying/verifying/backingUp) và số byte đã chép tối đa 10 lần/giây; mọi
    con số đọc từ model, không truy vấn DB khi vẽ.

Kiểm: `ShotDexMacUITests/scripts/mac-ingest.json`, `mac-ingest-activity.json` (demo `-ShotDexSection ingest -ShotDexSlowIngest`: thẻ giả 23 ảnh
HIF trong thư mục tạm, nguồn đích “T7 RAW Archive”).

## 12. Máy ảnh USB qua khung máy ảnh của hệ thống (row 24j, 2026-11-24)

§4 "đường thứ nhất", mọi thiết bị (Mac, iPad, iPhone, Duo — cùng mã):

- **Nhận.** `CameraBrowser` (ImageCaptureCore, `Data/Sources/Ingest/CameraBrowser.swift`) dò máy ảnh cắm vào cổng của
  máy (không dò mạng) khi Sources hiện (iOS: cùng lúc với `CardStore.startWatching`; Mac: khi cửa sổ mở). Mỗi máy là
  một hàng trong Sources, glyph máy ảnh, dòng phụ / VoiceOver *Camera*; hàng biến mất khi rút cáp. Không nhớ máy ảnh
  (không bookmark) — hàng sống theo cáp.
- **Hàng nào hiện** (`CameraRoster.visible`, Domain, có test): máy ảnh USB luôn có hàng; thẻ mà hệ thống cũng thấy
  như máy ảnh (có `DCIM`, mass storage) chỉ có hàng khi **chưa** có mặt dưới dạng thẻ thư mục — Mac so đường gắn ổ
  (thẻ thư mục nằm trong ổ đó là cùng thẻ), iOS so tên ổ; một thẻ, một hàng, và đường thư mục thắng (nhả được bằng
  Finder, giữ bookmark của AC-20). Giới hạn đã biết trên iOS: hai thẻ cùng tên ổ (`EOS_DIGITAL`) cắm cùng lúc, một đã
  chọn trong Files → thẻ kia không có hàng qua đường máy ảnh. iPhone/iPad đang khoá hoặc chưa tin máy (*access
  restricted*) không có hàng; mở khoá thì hiện.
- **Đọc** (`CameraCardReader`, Domain, có test): cùng `CardReader` với thẻ — cùng danh sách file (đường `DCIM/100CANON/…`
  dựng từ thư mục của máy), cùng khối 1 MB, đọc theo offset tới đúng cỡ file máy báo; trả thiếu trước cuối file =
  *không đọc được* (bản chép thiếu không bao giờ tự khớp SHA với chính nó); máy rút giữa chừng = *thẻ bị rút* (dừng mẻ,
  §8). Ngày của file là ngày file trên thẻ (như đầu đọc thẻ) để cùng một ảnh đọc hai đường vẫn là "đã nhập". Mọi
  yêu cầu tới máy (mở phiên, đọc, thumbnail, nhả) kết thúc khi máy trả lời, khi mẻ bị huỷ, hoặc khi máy rút / đóng phiên
  — không bao giờ treo mẻ. Danh mục đứng yên 30 s → *The camera isn't answering. Turn it on, unlock it and set its USB
  mode to share photos, then try again.* + **Try Again**. Rút rồi cắm lại máy: màn mở lại với đầu đọc mới.
- **Quyền (iOS).** Lần đầu mở màn Import của một máy ảnh, iOS hỏi quyền đọc nội dung máy ảnh (của hệ thống, không có
  câu riêng của app); từ chối → màn *Couldn't read X.* · *Allow ShotDex to read the camera's photos in Settings, then
  try again.* + **Open Settings** + **Try Again**. Mac không hỏi.
- **Rút giữa chừng (iPhone).** Không chạy gì → màn đóng, về Sources; đang chạy → màn ở lại tới khi mẻ dừng, rồi
  *X isn't connected.* + lời kết §8 + Done.
- **Khác thẻ:** header không có dung lượng (máy không báo); **không chạy hash nền** (sẽ kéo mọi byte qua cáp hai lần):
  "đã nhập" chỉ theo tên + byte + giờ chụp của lịch sử — AC-22 không áp cho máy ảnh.
- **Nhả (AC-18).** Chỉ khi `IngestSummary.canEject` (mọi bản đã kiểm, không lỗi) và máy báo nhả được
  (`ICDeviceCanEjectOrDisconnect` — thẻ mass storage; máy PTP thường không báo, khi đó không có nút ⏏ và banner chỉ
  *Imported N photos. You can remove X now.*). Mac: nút ⏏ ở hàng/header và After Import › Eject qua `MacIngestCards`
  như thẻ; thẻ mass storage có đường gắn ổ thì nhả như ổ (`NSWorkspace`, rời cả Finder), máy PTP qua `requestEject`.
  iOS: khác Q3
  (thẻ trong Files không nhả được) — máy ảnh nhả được từ app, banner *Imported N photos. X ejected.*; máy từ chối →
  *You can remove X now.*
- **Cần máy thật** (row 30): mọi bước với máy ảnh/đầu đọc thật — hàng hiện ≤ 2 s, catalog, đọc, thumbnail, quyền iOS,
  nhả; sandbox Mac với ImageCaptureCore (nếu không thấy máy: thử entitlement `com.apple.security.device.usb`).
