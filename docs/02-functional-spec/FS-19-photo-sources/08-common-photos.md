# FS-19.08 — Gom ảnh chung của nhiều folder server (Mac)

`FS-19.08` · tier A (sheet) + B (trang tiến độ trong cửa sổ Library) · chỉ **Mac** · board `MAC_CommonPhotos` · `MAC_CommonPhotosRun`
· đề xuất `ShotDexMac/Servers/CommonPhotos/`, `ShotDex/Domain/CommonPhotos/` · AC ở [08b](08b-common-photos-ac.md)
· cập nhật 2026-11-03 (thêm hoàn tác, §6b; chạy lại chỉ ảnh mới + tự gom, §6c) · 2026-11-04 (xem kết quả Scan rồi mới quyết, chạy nhanh hơn, §6d) · 2026-11-05 (kiểm nhanh, chạy lại không liệt kê lại, Organize, giữ thông tin file, §6e)

> **2026-11-07 (user: ít cửa sổ):** "cửa sổ log" của một lượt nay là **một trang của cửa sổ Library** (sidebar còn, toolbar có
> **Back**; **Done** / **Not Now** cũng quay về chỗ đã mở). Mọi lối mở — bắt đầu Copy/Move, Show Log ở Activity, banner,
> chân sidebar, thông báo, Undo — đi qua một đường: đưa cửa sổ Library lên trước (mở một cái nếu đã đóng) rồi mở trang.
> Chọn chỗ khác ở sidebar thì trang nhường chỗ; lượt vẫn chạy. Chữ "cửa sổ log" bên dưới đọc là "trang log".

**Một câu:** trong màn duyệt server trên Mac, chọn từ 2 folder trở lên → ShotDex tìm ảnh có **cùng nội dung** ở mọi
folder đó và chép (mặc định) hay dời chúng vào một folder chung, có tiến độ, log từng file, và kiểm SHA-256 trước khi
xoá bất cứ thứ gì.

Nguồn: [intent 2026-11-02](../../_intents/2026-11-02-common-photos-across-folders.md) (bước 3 của
[smart-album-on-nas](../../_intents/2026-10-24-smart-album-on-nas.md)).

## 1. Người dùng cần gì

- Hai người backup vào `Tuấn/` và `Vợ/` trên NAS; ảnh gửi qua lại nên nằm ở cả hai. Họ muốn gom phần chung vào `Shared/`
  để mỗi folder chỉ còn ảnh riêng — hàng chục nghìn file, tên có thể khác nhau, không so bằng mắt được.
- Phải chắc chắn: không ảnh nào bị xoá khỏi một folder mà chưa nằm an toàn ở folder chung.

## 2. Phạm vi

**Có:** chọn ≥ 2 folder cùng connection · folder chung chọn có sẵn hoặc tạo mới · Copy (mặc định) / Move · quét cả folder
con · kết quả xem trước có hai mức Likely the same → Same · tiến độ, dừng, làm tiếp · log trong app + CSV trong folder chung · **hoàn tác** cả lượt hoặc các hàng đã chọn
(§6b, người dùng 2026-11-03) · **chạy lại chỉ ảnh mới** và **tự gom** mỗi 15 phút (§6c, người dùng 2026-11-03).

**Cố ý không có:**
- iPhone, iPad, Duo — người dùng chọn chỉ Mac (2026-11-02).
  Ngoại lệ có chủ ý của luật "tính năng Mac có thì iPhone/iPad cũng có" (NF-05 §1): việc chạy hàng giờ trên NAS
  hợp Mac, iOS dừng app nền — người dùng chốt 2026-11-02, ghi ở [FS-18.07](../FS-18-mac-app/07-spec-deltas.md).
- Ảnh cùng ngày chụp nhưng khác byte (nén lại, ghi thêm metadata, đã sửa) — không gợi ý, không gom (người dùng 2026-11-02).
- Folder ở hai connection khác nhau — một lượt chạy trên một connection.
- Hoàn tác từ file CSV (DB của app mất, hoặc từ Mac khác) — chỉ hoàn tác từ log trong app (người dùng 2026-11-03).

## 3. Lối vào

- Màn duyệt server (board `MAC_ServerBrowser`, [03 §4](03-servers-as-sources.md)): ⌘-click / ⇧-click chọn nhiều folder
  trong một cột hoặc ở ô folder của lưới. Chuột phải → **Find Common Photos…** (phím `⇧⌘F` ghi ở menu File, không ở menu chuột phải). Dưới 2 folder → mục
  **ẩn** khỏi menu chuột phải (HIG: menu ngữ cảnh ẩn mục không dùng được); menu File luôn có mục này, mờ khi không ở màn duyệt.
- Menu bar **File › Find Common Photos…** cùng phím tắt, mở sheet với các folder đang chọn (có thể rỗng).
- Sheet có **Add Folder…** (mở bộ chọn folder của chính connection đó) để thêm folder ở cột khác.
- Chỉ connection là **nguồn** (có màn duyệt). Connection chỉ để upload không có lối vào ở bản này (người dùng chốt
  2026-11-02).

## 4. Sheet Find Common Photos (`MAC_CommonPhotos`)

| Phần | Nội dung |
|---|---|
| Folders | danh sách folder đã chọn (đường dẫn rút gọn, số file), nút − từng dòng, **Add Folder…** |
| Save to | popup chọn folder (bộ chọn folder của connection) + **New Folder…**; mặc định trống, nút chạy mờ tới khi chọn |
| Organize (§6e) | tóm tắt + ví dụ đường dẫn; mở trang Organize của Backup; bộ mới mặc định **Same as Source** |
| Quick check | ô **Quick check** (tắt sẵn, §6e) dưới Organize. Không có nút gạt Copy/Move (bỏ 2026-11-06, §6g): sheet của một bộ Move (Run Again, danh sách chờ dời §6c) và lúc hộp hỏi Move đang mở thay ô này bằng câu "Moved photos are removed from every folder above. The server has no Trash." |
| Kết quả | sau **Scan**: "312 photos in all 3 folders · 4.2 GB", hai đếm **Same 280** · **Checking 32**, danh sách (thumbnail cache nếu có, tên, đường dẫn từng folder, cỡ). **§6d:** danh sách chỉ gồm hàng Same, mỗi hàng ghi kế hoạch của nó, có ô chọn và mở so sánh được |
| Nút | **Cancel** · **Scan** → sau khi quét xong thành hai nút chạy **Move 280…** · **Copy 278** (chỉ đếm Same đang chọn; Copy là nút chính, Return; Move tính cả ảnh đã có ở đích, §6g); chân trái như §6d |

- Báo lỗi trong sheet, không chạy: folder chung nằm trong một folder nguồn · hai folder nguồn lồng nhau · < 2 folder.
- **Move** bấm chạy → hộp xác nhận: "Move 280 photos to “Shared”?" · "Each photo is copied to “Shared” and verified, then
  removed from Tuấn and Vợ. The server has no Trash; you can undo the run from Activity." · **Move** · **Cancel** (Cancel là nút mặc
  định: Return không xoá gì).

## 5. Quét — nhanh rồi chắc

1. Liệt kê cây mọi folder (tên, cỡ, ngày sửa); bỏ mục ẩn, `.shotdex/`, file part; chỉ ảnh, video và `.xmp`.
2. Giữ những cỡ có mặt ở **mọi** folder; còn lại loại, không đọc byte nào.
3. **Likely the same** (§6d: chỉ dùng bên trong để xếp thứ tự băm, không hiện trên màn) — trong nhóm cùng cỡ, có thêm cùng tên, cùng đường dẫn folder con, hoặc cùng ngày chụp (giây lẻ +
   máy). Ngày chụp lấy từ index nếu folder là nguồn; chưa có thì đọc 64 KB đầu, chỉ file đã qua bước 2. Hiện ngay.
4. Đọc 3 đoạn 64 KB (đầu, giữa, cuối) loại tiếp; rồi **SHA-256 cả file**, ứng viên Likely băm trước. Khớp → **Same**;
   lệch → rơi khỏi danh sách. SHA đã có (cùng cỡ + cùng ngày sửa) không băm lại.
5. Chỉ **Same** được chép/dời. Tên file khác nhau không ngăn khớp; ngày sửa không bao giờ dùng để so.

## 6. Chạy

- **Copy**: tải bản ở folder nguồn đầu (băm khi tải) → đẩy lên folder chung dạng file part → đọc lại SHA-256 → đổi tên.
- **Move**: hỏi lại bản ở folder nguồn đầu (cỡ + ngày sửa) → dời nó sang folder chung bằng lệnh đổi chỗ của server (không
  chép byte) → kiểm ở đích cỡ + ngày sửa (đổi chỗ giữ ngày sửa; lệch hay không có ngày sửa thì SHA-256) → hỏi lại mọi bản
  còn lại đúng cỡ + ngày sửa → xoá chúng. Server từ chối đổi chỗ (khác share SMB) → chép như Copy, kiểm SHA ở đích, rồi
  xoá mọi bản nguồn. **Không bản nguồn nào bị xoá trước khi bản ở đích được kiểm.**
  - Xoá một bản = đổi tên nó thành `<tên>.shotdex-removing`, kiểm bản ở đích còn đúng cỡ, rồi mới xoá. Đích biến mất theo
    → hai đường dẫn là một file (hai share trên một ổ): đổi tên lại, dừng lượt chạy.
  - Không bao giờ xoá bản trùng đường dẫn đích hay nằm trong folder đích; lượt chạy có folder chung trong folder nguồn bị
    từ chối trước khi chạm server.
  - Resume ở `placed`: đích được kiểm lại cả SHA-256 trước khi xoá gì. Một bản đã mất (bị xoá trước khi kịp ghi) không
    tính là "changed".
  - Sidecar nguồn chỉ xoá khi bản ở đích cùng byte, và khi không ảnh nào còn chạy cần nó (`IMG_1.JPG` + `IMG_1.MOV`).
- Một nội dung có nhiều bản trong cùng folder → folder chung nhận một bản; Move xoá mọi bản.
- `.xmp` đi theo ảnh của nó, theo luật nguồn folder ([FS-19.01 §3](01-folders-and-drives.md)): `DSC0001.xmp` là của RAW; JPEG/HEIC
  cạnh RAW chỉ nhận `DSC0001.JPG.xmp`. Lấy sidecar của bản được chép, bản đó không có thì của bản nguồn kế tiếp có. Ở
  folder chung nó mang tên cuối của ảnh (`IMG_2 (2).xmp`, hay `IMG_2 (2).JPG.xmp` nếu nguồn đặt kiểu tên đủ). Tên sidecar
  đã có byte khác → để nguyên, ảnh vẫn Copied, log ghi "sidecar not copied". Ảnh Skipped mà thiếu sidecar ở đích thì được
  thêm. Move: sidecar của các bản bị xoá cũng bị xoá.
- Trùng tên ở folder chung: cùng SHA → **Skipped (already there)**; khác → `IMG_0001 (2).JPG`. Không ghi đè.
- Một lệnh tới server một lúc mỗi connection ([03 §2](03-servers-as-sources.md)). Mac không ngủ khi đang chạy.
- Xong lượt: ghi `ShotDex Common Photos 2026-11-02 1430.csv` vào folder chung (chữ tiếng Anh cố định, UTF-8 có BOM, tên
  bắt đầu bằng `=`/`+`/`-`/`@` thêm `'` để bảng tính không chạy công thức); nguồn được **Rescan**; lịch sử upload,
  download và sổ Backup của mọi bản bị dời hay xoá **chuyển sang đường dẫn ở đích** (byte giống hệt đang nằm đó) như
  Rename của FS-17.01 §4b. CSV, Rescan hay sửa lịch sử dở chừng → lượt ở `finishing`, Resume làm lại.

- **Không quét lại cả share sau lượt (người dùng 2026-11-08: "sao phải quét lại WIN"):** chỉ mục của các nguồn server
  trên connection của lượt đi theo chính các hàng của lượt (`CommonPhotosIndexFollow`): ảnh **Moved** — bản ở
  `movedFrom` đổi sang đường dẫn đích (cùng hàng, cùng ảnh, giữ SHA), các bản Move đã xoá thành missing; ảnh **Copied** —
  thêm một bản của cùng ảnh ở đích với SHA đã kiểm. Đường dẫn ngoài mọi nguồn để lượt đọc định kỳ sau. Chỉ nguồn của
  connection **khác** cùng trỏ vào các file đó mới được Rescan như cũ. Lượt nào chỉ còn nợ log và bước này (mọi ảnh đã
  xong) tự chạy nốt khi app mở. Test `CommonPhotosIndexFollowTests`. Undo vẫn Rescan.

## 6b. Hoàn tác (người dùng 2026-11-03)

Hoàn tác đọc **log trong app** (bảng Lượt gom / Mục gom), không đọc CSV. Mỗi bản bị xoá ở lượt Move đã được kiểm cùng
SHA-256 với bản ở folder chung, nên trả về = chép lại đúng những byte đó.

- **Lối vào:** cửa sổ log (`MAC_CommonPhotosRun`) của lượt đã xong hoặc đã Stop có nút **Undo Copy…** / **Undo Move…**;
  chọn hàng trong bảng log → chuột phải **Undo Selected…** (chỉ hàng Copied/Moved). Lượt đang chạy, tạm dừng hay
  `finishing` thì không có nút này.
- **Hộp xác nhận** (Cancel là nút mặc định):
  - Copy: "Undo copying 280 photos?" · "The copies in “Shared” are removed. The photos in Tuấn and Vợ stay where they
    are." · **Undo Copy** · **Cancel**.
  - Move: "Undo moving 280 photos?" · "Each photo is put back in Tuấn and Vợ and checked, then removed from “Shared”." ·
    **Undo Move** · **Cancel**.
- **Undo Copy, mỗi ảnh Copied:**
  1. Hỏi lại một bản nguồn còn đúng cỡ + ngày sửa (lệch thì SHA-256). Không bản nào còn → **giữ** bản ở folder chung,
     hàng "Not undone — no other copy" (không bao giờ xoá bản cuối cùng).
  2. Bản ở folder chung phải còn đúng SHA-256 đã ghi; lệch (đã bị sửa) → giữ, "Not undone — changed in Shared".
  3. Xoá theo cách của §6 (đổi tên `.shotdex-removing`, kiểm, xoá). Sidecar mà **chính lượt này** đặt vào cũng bị xoá
     khi còn đúng SHA; sidecar có sẵn từ trước thì không đụng.
- **Undo Move, mỗi ảnh Moved:**
  1. Tải bản ở folder chung, băm khi tải; lệch SHA-256 đã ghi → không làm gì, "Not undone — changed in Shared".
  2. Mỗi bản nguồn bị xoá (trừ bản đã đổi chỗ sang đích): đường dẫn cũ trống → đẩy lên dạng file part → đọc lại SHA →
     đổi tên; đã có file **cùng byte** → coi như đã trả; có file **khác byte** → bỏ qua bản đó, log "Not put back —
     name taken", không ghi đè, không đổi tên. Sidecar của nó trả theo cùng cách, từ sidecar ở folder chung.
  3. Bản đã đổi chỗ (`movedFrom`): đường dẫn cũ trống → đổi chỗ bản ở folder chung về đó (không chép byte), sidecar đi
     theo. Đường dẫn cũ bị chiếm, hoặc lượt Move đã chép thay vì đổi chỗ (khác share) → bản ở folder chung chỉ bị xoá
     khi **mọi** bản nguồn đã được trả và kiểm; nếu không thì giữ lại ở folder chung.
  4. **Bất biến:** ở mọi bước, ảnh còn ít nhất một bản đã kiểm SHA trên server.
- Hàng Skipped, Failed, hay đã hoàn tác thì không đụng. Hoàn tác không hoàn tác được (không có "Redo").
- Trạng thái mỗi hàng sau hoàn tác: **Undone** · **Not undone** (kèm lý do) — hàng Not undone có thể thử lại bằng
  Undo Selected.
- Tiến độ, Pause/Stop, mất kết nối, quit giữa chừng, Resume: như lượt chạy (§7), câu "Undoing 120 of 280"; banner lần
  mở sau "Undo of common photos in “Shared” stopped at 120 of 280" + **Resume** · **Discard** (Discard để nguyên những
  gì đã trả).
- Xong: lịch sử upload/download và sổ Backup của các bản được trả **chuyển ngược** về đường dẫn cũ; nguồn và folder
  chung được Rescan; CSV của lượt bị xoá khi mọi hàng Copied/Moved đều Undone, còn không thì ghi thêm
  `ShotDex Common Photos <ngày giờ> Undo.csv` (cùng cột, Status = Undone / Not undone).
- **Giữ bao lâu:** Activity giữ **20 lượt đã xong** gần nhất (cả lượt đã hoàn tác); lượt thứ 21 đẩy lượt cũ nhất cùng
  các hàng của nó ra khỏi DB. Lượt dở dang không bao giờ bị đẩy ra. Hàng trong Activity có **Remove from List…**, chân
  Activity có **Remove Finished from List…** (thay "Clear" / "Clear Finished"); cả hai hỏi lại "Their logs are removed,
  so you can't undo these runs afterwards. Nothing on the server changes.", Cancel mặc định (người dùng 2026-11-03).
- Lịch sử trả **đúng từng chỗ cũ**: lượt Move ghi lại hàng lịch sử nào đến từ bản nào; bản không trả được (chỗ bị chiếm)
  thì lịch sử của nó ở lại đường dẫn đích (người dùng 2026-11-03).

## 6c. Chạy lại chỉ ảnh mới · tự gom (người dùng 2026-11-03)

Nguồn: [intent 2026-11-03-common-photos-new-only-and-sync](../../_intents/2026-11-03-common-photos-new-only-and-sync.md).

**Bộ gom** = connection + các folder nguồn (không kể thứ tự) + folder chung. Hai lượt cùng bộ là cùng một việc, khác
Copy/Move vẫn là cùng bộ.

### Nhớ những gì đã đọc

- Mỗi lần quét, ShotDex nhớ SHA-256 của **mọi file nó đã băm**: connection, đường dẫn trên server, cỡ, ngày sửa, SHA,
  và khoá ngày chụp nếu đã đọc. Nhớ cả folder **không phải nguồn** (người dùng 2026-11-03). Bảng riêng, không đụng
  `copy_files` hay `photo_metadata`.
- Lần quét sau, file có **đường dẫn + cỡ + ngày sửa** trùng thì lấy SHA đã nhớ, không đọc byte nào. Ngày sửa chỉ dùng để
  biết file có đổi hay không, không bao giờ dùng để nói hai file giống nhau (giữ luật §5).
- **Scan không phụ thuộc Copy hay Move** (người dùng 2026-11-06): scan chỉ băm và liệt kê ảnh chung, luôn tin SHA đã
  nhớ ở mọi folder. Một lần quét phục vụ cả hai nút **Copy N** và **Move N…** (§6g), nên chọn Move sau khi quét **giữ nguyên kết quả**. Move vẫn an toàn vì lúc chạy hỏi lại
  cỡ + ngày sửa từng bản trước khi đổi chỗ hay xoá (§6, AC-125), và đọc đủ byte mọi bản của hàng Quick (§6e).
  **Rủi ro người dùng chấp nhận (2026-11-06):** SHA đã nhớ được tin theo đường dẫn + cỡ + ngày sửa; một file bị sửa mà
  giữ nguyên cả cỡ lẫn ngày sửa (vd `exiftool -P` sửa tag cùng độ dài, khôi phục bản cũ cùng cỡ) vẫn được coi là Same
  và Move có thể xoá nó. Người dùng chọn tốc độ hơn băm lại lúc chạy. Cặp Live có video Quick: video được đọc đủ byte
  **trước** khi ảnh dời, lệch thì cả cặp ở yên.
  (Trước 2026-11-06: lượt Copy tin SHA nhớ, đổi sang Move thì bỏ kết quả — bỏ vì quét lại 15.000 file mất hàng giờ.)
- Sau lượt chạy, SHA của mỗi ảnh **đi theo nó sang đích**: bảng SHA đã đọc có thêm hàng cho đường dẫn ở đích (cỡ, ngày
  sửa ở đích, SHA, khoá ngày chụp của bản đầu). Ngày sửa lấy từ bản đầu khi lượt chạy giữ được ngày, không thì hỏi
  server. Scan sau của folder đích không đọc lại byte nào của ảnh đó.
- File không còn trên server ở lần liệt kê sau: bỏ khỏi bảng nhớ.

### Chạy lại chỉ ảnh mới

- Chọn lại đúng một bộ đã từng chạy xong hay đã Stop (từ sheet, hay **Run Again…** ở hàng Activity / cửa sổ log — nút
  này mở cửa sổ Library nếu đã đóng, mở sheet đúng bộ và quét ngay), thì sheet ghi
  "Last gathered Nov 3, 2:30 PM · 280 already gathered", tiêu đề kết quả đếm "3 new photos in both folders". Không có
  ảnh mới: danh sách thay bằng "Nothing new since Nov 3, 2:30 PM" + nút **Scan Everything** (board `MAC_CommonPhotos`,
  tweak `state`). Scan chỉ đưa vào danh sách:
  - ảnh có mặt ở **mọi** folder nguồn, **và**
  - có ít nhất một bản là file **mới hoặc đổi** (đường dẫn, cỡ hay ngày sửa khác) so với lượt xong gần nhất của bộ.
- Ảnh đã có ở lượt trước với trạng thái Copied, Moved hay Skipped thì không hiện lại, không hỏi server.
- Ảnh mới chỉ ở A, chưa có ở B: không phải ảnh chung, nên chưa hiện. Lần sau B có thì nó vào (người dùng 2026-11-03).
- File đã gom, sau đó **đổi nội dung** ở A và B (cùng đường dẫn, cỡ hay ngày sửa khác): là ảnh mới, theo §5–§6. Bản cũ
  ở folder chung vẫn giữ; trùng tên thì theo luật ` (2)`.
- Ảnh đã gom mà bản ở **folder chung không còn** (người dùng xoá hay dời đi): lượt sau **chép lại**, miễn ảnh vẫn ở mọi
  folder nguồn (người dùng 2026-11-03). Mỗi lượt vì thế liệt kê cả folder chung (chỉ lệnh liệt kê, không đọc byte) để
  biết bản nào còn. Bản ở folder chung còn đúng tên (không phân biệt hoa thường) + cỡ thì coi là còn, không đọc lại.
  Đổi tên bản trong folder chung là "mất": ảnh được chép lại dưới tên cũ. Folder chung chưa có thì mọi ảnh là mới;
  không liệt kê được (mất kết nối sau một lần nối lại, không có quyền) thì kiểm lại mọi ảnh — Copy vẫn bỏ qua bản đã
  có cùng byte.
- **Scan Everything** (nút phụ trong sheet khi bộ đã từng chạy): quét như lần đầu, vẫn dùng SHA đã nhớ.
- "Lượt trước" = mọi lượt gom (không phải lượt hoàn tác) của bộ mà Activity còn giữ, đã xong, đã Stop hay đang
  `finishing`; tính ảnh Copied, Moved, Skipped (ảnh đã hoàn tác thì không). Server không cho ngày sửa thì so đường dẫn +
  cỡ.
- Chọn folder chung **sau** khi quét (hay trong lúc quét): kết quả bị bỏ những ảnh bộ đó đã gom, không quét lại; đổi
  sang folder chung khác thì kết quả cắt lại theo bộ mới. Chỉ khi lượt quét đã chỉ đọc phần mới của một bộ thì đổi
  folder chung mới phải quét lại.
- Giới hạn đã biết: sidecar `.xmp` đổi hay mới thêm mà ảnh không đổi thì không làm ảnh thành "mới"; chọn folder
  khác hoa thường (`Photos/Tuan` và `photos/tuan`) là bộ khác.

### Tự gom (Keep Gathering)

- Sheet có ô **Keep gathering new photos** (tắt sẵn). Bật rồi chạy: sau lượt đầu, helper Mac (`--agent`, đã chạy kiểm
  On Server, FS-19.07 §11) cứ **15 phút** chạy lại bộ đó theo kiểu "chỉ ảnh mới" (người dùng 2026-11-03), kể cả khi app
  đóng.
- Chỉ chạy khi Mac **cắm điện** và mạng **không tính tiền** (người dùng 2026-11-03); không đủ thì bỏ qua lượt đó, ghi lý
  do ("Waiting to Charge", "Waiting for Wi‑Fi" — chữ có sẵn của FS-19.07). Backup trên cùng connection đi trước (khoá
  kết nối, FS-19.07 §5).
- **Copy**: lượt tự gom tìm thấy ảnh thì chạy luôn như §6, có log, CSV, hoàn tác §6b.
- **Move**: lượt tự gom chỉ quét. Có ảnh thì gửi thông báo macOS "4 photos are ready to move to “Shared”" và hàng
  Activity "Ready to move 4"; bấm vào mở cửa sổ log với nút **Move 4…**, hỏi lại như §4 rồi chạy như §6. Không có gì bị
  dời hay xoá khi người dùng chưa bấm (người dùng 2026-11-03).
  - Ảnh chờ nằm trong một lượt trạng thái `ready`, mỗi bộ chỉ một lượt như vậy. Lượt tự gom sau thay danh sách của nó
    bằng kết quả mới, và chỉ gửi thông báo khi có ảnh chưa từng nằm trong danh sách. Lượt không tìm thấy gì thì xoá
    danh sách (ảnh đã bị dời bằng tay).
  - Lượt `ready` không có Resume, Stop, Discard hay hoàn tác, và không tính vào 20 lượt giữ lại. Ảnh đã dời trước đó
    trong ngày vẫn là một lượt đã xong riêng, hoàn tác được. Vì vậy một bộ Move có thể có hai hàng trong cùng một ngày.
  - Move N… chỉ dời đúng danh sách người dùng đang xem. Lượt tự gom đổi danh sách trong lúc hộp hỏi đang mở thì hỏi lại
    với danh sách mới. Không có connection hoặc đang có lượt khác chạy trên cùng folder thì lượt vẫn ở `ready`, header
    nói lý do.
  - Remove from List…, Stop Gathering, hay xoá connection: bỏ danh sách, không dời gì. Bộ vẫn đang tự gom thì lần
    kiểm sau liệt kê lại.
  - Bộ đổi từ Copy sang Move hay ngược lại: không gom thêm vào lượt của hành động kia.
  - Xin quyền thông báo khi bật Keep gathering cho bộ Move, không xin lúc mở app. Bấm thông báo mở cửa sổ log của lượt.
- Lượt tự gom không tìm thấy gì: không thêm hàng Activity, chỉ cập nhật "Checked 3 min ago" của bộ.
- Server không trả lời: bỏ lượt, ghi "NAS Home isn't reachable", lượt sau thử lại. Không bao giờ dừng giữa chừng một
  lượt Move mà không đi tiếp được theo §6 (Resume như cũ).
  - Server ngắt giữa lượt chạy: lượt sau (đủ điện, mạng, folder còn) chạy tiếp lượt đó, không quét lại. Ảnh đã xong
    không làm lại. Chạy xong thì hết dòng "isn't reachable".
  - Lượt người dùng tự Pause hay Stop, hay app thoát giữa chừng, là của người dùng: không lượt tự gom nào chạy tiếp nó.
    Lỗi không phải do server (Mac hết chỗ, sai mật khẩu, không có quyền, server đầy) cũng không tự chạy tiếp.
  - Một lượt của bộ còn dở, kể cả của ngày trước, giữ các ảnh của nó. Lượt tự gom sau không gom lại các ảnh đó vào
    lượt khác.
  - Bộ đổi Copy↔Move, bị dừng hay được bật lại: quên lượt đang chờ chạy tiếp.
- Folder chỉ tính là mất khi server nói hai lần: folder không có, **và** folder cha liệt kê được mà không có nó. Mọi
  trường hợp khác (không liệt kê được, lỗi giữa chừng) là server vắng, thử lại lượt sau. Bộ không còn đủ 2 folder hay
  connection bị xoá: cũng dừng.
- Folder nguồn hay folder chung không còn trên server: bộ **tạm dừng**, hàng Activity "“Vợ” isn't on NAS Home anymore ·
  Stopped gathering", không thử lại cho tới khi người dùng bật lại.
- Helper và app dùng chung một database. Mỗi bộ chỉ một lượt gom một lúc, mỗi lượt chạy chỉ một process: khoá trong DB,
  hết hạn sau 2 phút không gia hạn. Helper gom. App chỉ gom khi helper không chạy job (Keep Working After Quit tắt, hay
  macOS chưa cho). Khi đó ô Keep gathering ghi "… and ShotDex is open".
- Giới hạn đã biết: lượt đã bắt đầu chạy tiếp dù Mac rút điện hay chuyển sang mạng tính tiền giữa chừng. Luật điện và
  mạng chỉ áp lúc bắt đầu lượt.
- **Danh sách bộ đang tự gom**: mục **Gathering** đầu cửa sổ Activity, mỗi bộ một hàng ("Tuấn + Vợ → Shared · Copy ·
  checked 3 min ago · 128 gathered"), menu hàng **Run Now** · **Stop Gathering**. Stop Gathering không đụng log hay
  file.
  Chỗ này là Activity, không phải Settings (người dùng 2026-11-03).
- **Gộp theo ngày** (người dùng 2026-11-03): mọi lượt tự gom có ảnh trong một ngày (giờ máy) của một bộ là **một lượt**
  trong Activity — "Tuấn + Vợ → Shared · Nov 3 · 12 copied". Mỗi lượt tự gom thêm hàng vào lượt đó và ghi lại CSV của
  ngày (`ShotDex Common Photos 2026-11-03 auto.csv`). Hoàn tác cả ngày hay từng hàng như §6b. Ngày đã qua thì lượt của
  nó đóng lại, tính vào giới hạn 20 lượt như lượt tay.
- Bản cho iPhone/iPad: không (FS-19.08 chỉ Mac).
- **Board** (vẽ trước khi code, canvas Mac): `MAC_CommonPhotos` thêm tweak `state` (again · nothingNew: câu "Last gathered…", ô Keep
  gathering, nút Scan Everything) · `MAC_CommonPhotosRun` thêm trạng thái `readyToMove` · `MAC_Activity` thêm mục
  Gathering.

## 6d. Xem kết quả Scan rồi mới quyết · chạy nhanh hơn (người dùng 2026-11-04)

Nguồn: [intent 2026-11-04-common-photos-compare-before-run](../../_intents/2026-11-04-common-photos-compare-before-run.md).
Board: `MAC_CommonPhotos` (sửa: hàng kế hoạch, ô chọn, mục Left Out) · `MAC_CommonPhotosCompare` (mới) ·
`MAC_CommonPhotosRun` (danh sách ready có ô chọn). Vẽ board trước khi code (luật canvas). Tiền lệ phải đọc trước khi
vẽ: board `MAC_Duplicates` (so A/B) và `PhotoCompareScreen` của iOS, để không thành hai kiểu so sánh.

### Chỉ Same

- Danh sách sau Scan chỉ có hàng **Same** (SHA-256 cả file trùng). Hàng chưa xong băm không hiện: đầu danh sách vẫn đếm
  **Checking 32** như tiến độ, cho tới khi về 0.
- Likely bỏ khỏi màn (nhãn, đếm, VoiceOver). Bên trong vẫn dùng để băm trước ứng viên Likely (§5 bước 4).
- Luật §5 giữ nguyên: chỉ Same được chạy, tên hay ngày sửa không bao giờ làm hai file thành Same.

### Kết quả Scan là kế hoạch

Scan liệt kê luôn folder chung, nên mỗi hàng Same biết sẵn việc nó sẽ làm. Hàng ghi:

| Trường hợp | Dòng phụ của hàng |
|---|---|
| Copy, tên còn trống ở folder chung | `→ Shared/IMG_4021.HEIC` |
| Copy, folder chung có tên đó mà khác byte | `→ Shared/IMG_0001 (2).JPG` |
| Folder chung đã có bản cùng SHA | `Already in Shared` (hàng mờ, không đếm vào nút; vẫn được thêm sidecar thiếu như §6) |
| Move | `→ Shared/IMG_4021.HEIC`, cột phải `Removes 2 copies` — rê chuột (`.help`) ra đủ đường dẫn từng bản sẽ bị xoá |

- Đầu danh sách: "280 photos · 31 videos · 4.2 GB · 2 already in Shared".
- **Bấm Copy N / Move N là chạy đúng kế hoạch đó.** Không băm lại SHA của bản nguồn:
  - Copy: SHA tính ngay trong lúc tải bản nguồn đầu, không tốn thêm lượt đọc. Lệch so với Scan → ảnh Failed "changed on
    the server", không ghi gì.
  - Move: kiểm cỡ + ngày sửa từng bản (§6). Chỉ băm khi một trong hai lệch.
- Folder chung đổi giữa Scan và chạy (có file mới trùng tên): lượt chạy chọn tên trống kế tiếp, không ghi đè (§6). Log
  và CSV ghi tên cuối thật.
- Kế hoạch là của lần Scan này. Đổi folder hay đích (khi danh sách bị cắt cho bộ khác) thì bỏ kết quả, phải Scan lại
  (như §6c). Bấm Copy N hay Move N… đều dùng **cùng** kết quả (§6c, 2026-11-06).

### So sánh hai bản

- Hàng Same → **Space** hay nhấp đúp → **Compare**, một **sheet 1180×760** trên sheet Find Common Photos (2026-11-07: không còn
  cửa sổ riêng; thanh trên cùng giữ ↑ ↓, tên + "3 of 8", Fit | 100%, Include in…, **Done** / Esc về sheet). ←/→ hoặc ↑/↓ sang
  hàng kế; Esc đóng.
- Hai khung cạnh nhau, mỗi khung một bản (folder đầu bên trái). Mỗi khung ghi: folder, tên, cỡ, ngày chụp, SHA-256 8 ký
  tự đầu. Dưới hai khung: "Same bytes — SHA-256 matches", kèm SHA đủ (chọn được để chép).
- Ba folder trở lên: khung phải có popup chọn bản để so với bản bên trái.
- Thanh trên (toolbar): ↑ ↓ (phím ↑↓, ←→ khi ảnh vừa khung), Fit/100%, ô **Include in Copy** (hay **Include in Move**).
  Bỏ ô = Leave Out, như ô chọn của hàng; hàng Copy bỏ qua (đã có ở đích) thì ô mờ. Thanh dưới chỉ là chữ (MAC_STYLE: không
  control nào ở 60pt đáy): dòng SHA và gợi ý "↑↓ next row · Esc close". Tiêu đề "Compare — <tên>", phụ đề "3 of 282".
- Ảnh đã index: preview của index (400 px) hiện **trước**, rồi luôn tải cả file vào cache tạm (§6d, tối đa 2 GB) và thay
  bằng bản đầy đủ (người dùng 2026-11-06: 400 px quá mờ để so). Lúc đang tải, trên ảnh có nhãn nhỏ "Loading full size…"
  kèm thanh tiến độ. Vẽ tối đa 4.096 px cạnh dài; thumbnail nhúng nhỏ hơn mức đó (HEIC/JPEG thường 320 px) thì vẽ từ
  chính ảnh. Tải hỏng thì giữ preview của index.
- **Ảnh:** hiện vừa khung. Cùng zoom và cùng vị trí cho cả hai khung (cuộn hay zoom một bên, bên kia theo).
- **Video:** một nút Play (Space) và một thanh tua cho cả hai; tua và Play đưa cả hai về cùng thời điểm, cùng một giờ
  máy; lúc chạy, bên phải lệch quá 2 khung hình (ít nhất 50 ms) thì được kéo lại; tiếng chỉ bên trái. Hết video thì
  dừng, Play lại từ đầu. File máy Mac không phát được (AVI, hỏng) thì nói "No preview for this video", không có thanh
  phát. **Đổi 2026-11-06 (người dùng):** video **không tải về** — phát thẳng từ server (`RemoteVideoStream`: AVFoundation
  hỏi đoạn byte nào thì đọc đoạn đó, mỗi lần đọc 1 MB, mỗi yêu cầu tối đa 8 MB, xếp sau lệnh của Scan như mọi lệnh Compare), nên video cỡ nào
  cũng xem được và không tốn ổ; trần 2 GB chỉ còn cho ảnh. Dòng dưới mỗi bên ghi "played from <server>". Hàng Quick
  Check không có SHA-256: dòng chứng minh ghi "Quick check — same path and size, three samples match · Not read in full".
- **Byte lấy ở đâu:** bản đã index thì dùng ảnh preview đã có. Chưa index thì **tải cả file** về thư mục tạm:
  - thanh tiến độ từng khung;
  - chỉ tải hai bản của hàng đang xem; sang hàng khác thì huỷ lượt tải dở;
  - file tạm xoá khi đóng Compare.
  - giữ tạm tối đa **2 GB** (người dùng 2026-11-04), bỏ cái cũ nhất trước, để quay lại hàng vừa xem không tải lại.
- Tải để xem không chặn Scan đang chạy: lệnh của Compare xếp sau lệnh của Scan trên cùng connection (03 §2). Lúc Scan còn
  chạy, khung ghi "Waiting for the scan…".
- Mất kết nối khi đang tải: khung ghi câu lỗi FS-15.01 §3 + **Try Again**; sheet và Scan không bị ảnh hưởng.
- RAW không giải mã được trên máy này: khung hiện preview nhúng nếu có, không có thì biểu tượng file + "No preview for
  this RAW". Đây không phải lỗi.

### Bỏ chọn từng hàng

- Mỗi hàng Same có ô chọn, mặc định chọn hết. Chọn nhiều hàng rồi Space bật/tắt cả nhóm. Menu chuột phải: **Leave
  Out** / **Include**, **Compare**.
- Hai nút đếm đúng số đang chọn: **Move 280…** · **Copy 278** (Move có hộp xác nhận, §4; Move tính cả 2 ảnh đã ở đích). Bỏ hết → nút mờ.
- Đầu danh sách đếm theo số đang chọn: "278 of 282 selected · 4.1 GB · 2 already in Shared". Hàng bỏ chọn ghi "Left out
  from now on". Chân sheet: Copy "Space to compare · unchecked photos stay out of this set.", Move "Verified in Shared,
  then removed from Tuấn and Vợ."
- Hàng bỏ ra được **nhớ cho bộ gom đó** (§6c), theo SHA-256 (đổi tên hay dời trong A/B vẫn nhận ra):
  - lượt quét lại, Run Again và tự gom không chạy ảnh đó;
  - danh sách có mục thu gọn **Left Out (2)** ở cuối, mở ra thấy hàng mờ với nút **Include**;
  - Include → lần chạy sau tính lại ảnh đó.
- Bảng riêng **Ảnh bỏ ra** (bộ gom, SHA-256, lúc bỏ). Đây là dữ liệu người dùng tự tạo (BD-02): không nằm trong
  `photo_metadata` hay `common_photo_scan_records`. Clear Local Metadata Index không xoá. Xoá bộ gom (Remove from List,
  xoá connection) thì xoá theo.

### Danh sách Move chờ của tự gom

- Cửa sổ log của lượt ready (§6c, AC-169) dùng cùng hàng: kế hoạch, ô chọn, Compare, Leave Out.
- **Move N…** đếm theo số đang chọn. Hộp xác nhận nói đúng số đó.
- Hàng bỏ ra ở đây cũng vào bảng Ảnh bỏ ra của bộ, nên lượt tự gom sau không đưa lại.

### Chạy nhanh hơn

Hôm nay Copy cho mỗi ảnh đi qua mạng **3 lần**: tải bản nguồn về Mac, đẩy lên folder chung, đọc lại bản ở đích để kiểm
SHA. Move không chép byte. Scan phải băm mọi bản cùng cỡ: đọc **2 lần** phần chung (mỗi folder một lần), lần sau dùng
SHA đã nhớ (§6c).

1. **Copy ngay trên server.** NAS tự chép file, byte không qua Mac. Có hay không tuỳ loại connection:

   | Connection | Lệnh | Hôm nay trong app |
   |---|---|---|
   | SMB | `FSCTL_SRV_COPYCHUNK` (Samba, Windows, Synology, QNAP có) | thư viện `SMBClient` có mã lệnh nhưng hàm gửi là private — **không làm** (người dùng 2026-11-04: không vá thư viện) |
   | WebDAV | `COPY` (RFC 4918) | client mới có `MOVE` |
   | SFTP | không có trong giao thức (chỉ vài server có `copy-data`) | — |

   Server không làm được (lệnh bị từ chối, khác share) → lùi về tải + đẩy như hôm nay, không báo lỗi. Log hệ thống
   (`commonPhotos`) ghi cách đã chép từng ảnh; CSV của lượt chưa có cột này.

   WebDAV: 201/204 là đã chép; 401 (sai mật khẩu) và 507 (đầy) dừng lượt như mọi lần ghi; mọi trả lời khác (403, 405,
   423, 501, 502, 400 của proxy…) là "không", ảnh đi đường dài. Lượt nhớ câu trả lời đầu: server đã từ chối thì không
   hỏi lại từng ảnh. Lệnh `COPY` chờ tới 1 giờ (NAS trả lời khi chép xong cả file). Bản ở đích đọc lại sai mà nguồn đã
   khác bản Scan → ảnh báo "nguồn đã đổi", như đường dài.

   Đã chốt (người dùng 2026-11-04): **không vá `SMBClient`**. SMB vẫn tải + đẩy như hôm nay; xét lại khi thư viện tự có
   copychunk. Chỉ WebDAV `COPY` được thêm, vì nó không cần đụng thư viện.
2. **Kiểm bản ở đích sau Copy.**

   Đã chốt (người dùng 2026-11-04): vẫn **đọc lại SHA** bản ở đích. Với WebDAV `COPY`, đây là lần duy nhất byte qua
   mạng: 1× thay cho 3×. SMB vẫn 3×. Move giữ nguyên kiểm như §6.
3. **Băm song song khi Scan.** Hôm nay một lệnh tới server một lúc mỗi connection (03 §2).

   Đã chốt (người dùng 2026-11-04): **giữ một lệnh**. NAS một ổ cứng có thể chậm đi khi đọc hai file một lúc, và đo trên
   SMB ảo không nói được gì về NAS thật. Song song hoá chỉ xét lại khi có số đo trên NAS của người dùng; không thuộc §6d.
4. Không thêm cách nào bỏ băm khi Scan: SHA cả file là điều kiện của Same. **Đổi 2026-11-05:** §6e thêm Quick Check, chỉ cho Copy, tắt sẵn (người dùng chốt sau khi đo NAS). Video lớn tốn thời gian theo đúng cỡ của nó.

**Đích đo được** (server cục bộ, 1 GB phần chung, 2 folder):

| Đo | Hôm nay | Sau §6d (phương án đề xuất) |
|---|---|---|
| Byte qua mạng khi Copy, WebDAV | ≈ 3 GB | ≤ 1.1 GB (`COPY` + đọc lại SHA) |
| Byte qua mạng khi Copy, SMB | ≈ 3 GB | ≈ 3 GB (không đổi) |
| Lệnh `sha256` lên bản nguồn khi chạy (Copy và Move) | Copy 0, Move 0 khi không đổi | 0 |
| Quét lại cùng bộ, không đổi | 0 byte (§6c) | 0 byte |

## 6e. Folder theo ngày: quét nhanh hơn · xếp folder chung · giữ thông tin file (người dùng 2026-11-05)

Nguồn: intent [dated-folders-scan](../../_intents/2026-11-05-common-photos-dated-folders-scan.md) ·
[destination-layout](../../_intents/2026-11-05-common-photos-destination-layout.md) ·
[keep-file-dates](../../_intents/2026-11-05-common-photos-keep-file-dates.md). Board: `MAC_CommonPhotos` (sửa: dòng
**Organize**, ô **Quick Check**, hàng kế hoạch ghi đường dẫn đủ) · `MAC_BackupOrganize` (dùng lại cho Common Photos, thêm
Levels **Same as Source**) · `MAC_CommonPhotosRun` (cột Check, câu "file dates not kept"). Vẽ board trước khi code.

**Số đo trên NAS người dùng** (2026-11-05, `iCloud Photo/Tuan` ↔ `Hue`, `Năm/Tháng/Ngày`, Wi‑Fi, SMB, chỉ đọc):
mỗi bên ~2.540 folder, ~61.000 file, ~1 TB; liệt kê cả hai cây ~9 phút; ứng viên cùng cỡ 459 GB → băm cả file ~5,5 giờ ở
23 MB/s; 85 % ứng viên (13.340 file) nằm cùng đường dẫn + cùng cỡ ở hai bên; đọc 3 mẫu 64 KB 113 ms/file; 205 file
trùng nằm lệch **một ngày** (`2026/07/25` ↔ `2026/07/26`). Folder ngày đổi giờ sửa khi thêm/xoá file bên trong, folder
tháng/năm thì không (share Windows NTFS).

### Kiểm nhanh (Quick Check) — chỉ Copy

- Sheet có ô **Quick check** (tắt sẵn; tên cho VoiceOver "Quick check for photos in the same place"), ẩn ở sheet
  của một bộ Move (§4), một dòng dưới Organize với câu phụ cùng dòng: "Faster: same path and size are sampled. Move reads
  every byte." Tooltip nói đủ cái giá: "Photos at the same path with the same size are compared by sampling, not read in
  full, so a file changed in the middle could be missed. Move always reads every byte."
- Bật: trong mỗi nhóm cùng cỡ (§5 bước 2), một bản ở folder đầu và một bản ở folder khác có **cùng đường dẫn tương đối**
  (không phân biệt hoa thường, một dạng Unicode như §5) và **3 mẫu 64 KB trùng** (đầu, giữa, cuối) → **Same (quick)**,
  không băm cả file khi Scan. Mọi cặp khác (khác đường dẫn, mẫu lệch) theo §5 như cũ — ảnh lệch ngày vẫn được tìm.
- Khi chạy Copy: SHA tính trong lúc tải bản nguồn đầu (§6d) và là SHA của ảnh; bản ở đích đọc lại phải trùng SHA đó
  (§6d mục 2). Bản ở folder khác **không** được băm — đó là phần người dùng chấp nhận bỏ.
- Hàng kế hoạch của ảnh quick có nhãn nhỏ **Quick**; ô Same ghi thêm số ảnh quick ("Same 282 · 214 quick"). Cửa sổ
  log có cột **Check** = `Quick` / `Full` (trống ở hàng Skipped và ở log Undo); CSV cột `Check` = `quick` / `full`.
- Đổi sang **Move** sau khi quét quick → kết quả **giữ nguyên** (2026-11-06). Khi chạy, trước khi đổi chỗ hay xoá, Move
  đọc đủ byte **mọi bản** của hàng quick; cùng một SHA thì đó là SHA của ảnh (log cột Check = `Full`), lệch thì hàng
  Failed "changed on server", không bản nào bị đụng. Move không bao giờ xoá dựa trên mẫu.
- Ảnh quick không ghi vào bảng **SHA đã đọc** (§6c) cho bản ở folder khác.
- Chi tiết (T7, 2026-11-05): chỉ ghép quick khi mẫu đó có **đúng một file** ở mỗi folder — cùng ảnh hai lần trong một
  folder đi đường băm, ra một ảnh nhiều bản như hôm nay; cỡ nào bộ đã có ảnh trong **Left Out** thì không ghép quick
  (Left Out nhớ theo SHA-256); bỏ chọn một hàng quick thì đọc bản đầu lấy SHA-256 rồi mới lưu vào Left Out; Compare của
  hàng quick tải bản sao mà không đòi SHA-256 (ghi "compared by three samples"); trước khi tải bản quick về Mac, kiểm chỗ
  trống như mọi bản; CSV để trống SHA-256 của ảnh quick chưa đọc và cột Check ở hàng Skipped; tắt Quick check sau một
  lượt quét quick cũng bỏ kết quả ("Quick check is off. Scan again to check every byte."). Tự gom (§6c) chưa dùng Quick
  check — lưu theo bộ cùng Organize ở T10.
- Đích: Tuan/Hue lần quét đầu ~5,5 giờ → ~1 giờ (13.340 × 2 × 113 ms ≈ 50 phút mẫu + băm phần còn lại).

### Chạy lại không liệt kê lại folder ngày không đổi

- Lượt quét lưu **danh sách từng folder** đã liệt kê (connection, đường dẫn, giờ sửa của folder, các mục bên trong).
- Lần quét sau của cùng bộ (Scan, Run Again, tự gom): vẫn liệt kê từ gốc xuống; gặp một folder mà
  - giờ sửa (lấy từ danh sách folder cha) **bằng** giờ đã lưu, **và**
  - lần trước nó **không có folder con**
  
  thì dùng danh sách đã lưu, không gửi lệnh liệt kê. Folder ngày trong `Năm/Tháng/Ngày` là đúng loại này: Tuan/Hue từ
  ~2.540 lệnh còn ~200 + số ngày đổi mỗi bên, ~9 phút → dưới 1 phút.
- Không dùng danh sách đã lưu khi: server không trả giờ sửa của folder (một số WebDAV), **Scan Everything**, hay lần
  liệt kê đầy đủ gần nhất của bộ đã quá **24 giờ** (mặc định, đổi được ở `/plan` nếu đo ra lý do). Lý do: NTFS không đổi giờ sửa folder
  khi một file bên trong bị ghi đè tại chỗ cùng tên.
- Danh sách đã lưu là dữ liệu dẫn xuất; xoá khi xoá connection, hàng không được liệt kê lại trong 7 ngày cũng xoá.
- Chi tiết (T8, 2026-11-05): mốc 24 giờ tính **cho từng folder** (lần nó được liệt kê), không theo cả bộ; folder vừa
  được ghi chưa tới 5 giây trước khi liệt kê thì không lưu (đồng hồ folder bước 1–2 s, file thêm cùng giây không đổi giờ);
  folder con của folder ngày (`edited/`) là lá, giờ của nó đọc từ danh sách mới của folder ngày, nên được dùng lại khi
  giờ đó không đổi; mọi lượt quét (Copy hay Move) và tự gom dùng danh sách đã lưu, **Scan Everything** liệt kê đủ
  (trước 2026-11-06 Move liệt kê đủ; giờ scan không phụ thuộc Copy hay Move); danh sách mới ghi
  một lần (một giao dịch) cuối lượt liệt kê. Đánh đổi đã biết: file bị ghi đè tại chỗ cùng tên trong folder không đổi giờ
  thì tới 24 giờ sau mới được thấy (Copy có thể coi là Already there theo SHA cũ; Move hỏi lại cỡ + ngày sửa từng bản
  trước khi đụng, nên ảnh đó Failed "changed on server", không bản nào bị xoá); dòng "Listing…
  N files" chỉ đếm file của folder thật sự được liệt kê.

**Không làm** (đã cân): bỏ nhánh chỉ một bên có (`A/2019` mà B không có) — đo được chỉ ~75 s trên 9 phút, và làm sót
ảnh lệch ngày qua ranh năm/tháng (`2019/12/31` ↔ `2020/01/01`). Chỉ so file trong cùng folder ngày — sót 205 file ở bộ
Tuan/Hue. Băm song song — vẫn giữ một lệnh (§6d mục 3); đo lại khi có Wi‑Fi/LAN khác.

### Xếp folder chung (Organize)

- Sheet có dòng **Organize** dưới **Save to**: tóm tắt (`Same as Source · videos together`) + ví dụ đường dẫn; bấm mở
  trang Organize **của Backup** (FS-22.01 §3–§5, board `MAC_BackupOrganize`) — cùng chữ, cùng menu, cùng Preview, cùng
  `BackupPathPlanner`. Không làm cách xếp thứ hai.
- Levels: mọi mức của Backup trừ **Album** (server không có album), thêm **Same as Source** (đầu danh sách): ảnh nằm ở
  `<folder chung>/<folder con của bản ở folder đầu>/` — `Tuấn/2025/03/15/X.ARW` → `Shared/2025/03/15/X.ARW`. Folder đầu
  có nhiều bản → bản đầu theo thứ tự đường dẫn. Mỗi ảnh theo bản của chính nó: cặp RAW+JPEG nằm hai ngày khác nhau ở
  folder đầu thì vào hai folder khác nhau; `.xmp` đi theo ảnh của nó. Tên folder con không hợp lệ trên server (dấu chấm
  hay khoảng trắng cuối, ký tự cấm) được sửa như tên folder ngày của Backup (`BackupDateName.safeFolderName`); trùng
  folder khác hoa thường đã có thì dùng folder đã có.
- Videos, RAW Files (Together · Apart …), File Names (Original · Date and Time · Date and Original), Custom ngày: như
  Backup. Same as Source chỉ có Videos/RAW **Together · Apart at the Top** (như No Folders).
- **Ngày dùng để xếp** (Levels theo ngày, tên Date and Time):
  - ảnh: ngày chụp từ index (folder là nguồn) → EXIF đọc từ 64 KB đầu (§5 bước 3, đã có thì không đọc lại) → ngày theo
    tên folder nguồn → ngày sửa file trên server. **Chốt (người dùng 2026-11-05): EXIF trước** — chỉ đọc khi Organize
    dùng ngày, cho ảnh Same chưa có ngày. Ảnh đã qua bước đọc 3 mẫu (§5 bước 4) lấy EXIF ngay từ mẫu đầu đã đọc, không
    đọc thêm; chỉ ảnh không qua bước đó (SHA đã biết) mới đọc riêng ~113 ms/ảnh (trần ước Tuan/Hue ~25 phút); tiến độ
    Scan đếm bước này ("Reading dates 120 of 13,000"). *Hiện (T9–T10): kế hoạch sau Scan đọc 256 KB đầu
    (`EmbeddedPreview.firstRead`) của ảnh — không bao giờ của video — một lần mỗi hàng, giữ khi người dùng thử Levels
    khác ("Reading dates N of M" ở dòng đếm, board `readingDates`); chỗ đặt vào `placement` của mục khi bắt đầu lượt.
    Lượt tự gom (không kế hoạch) và ảnh chưa có chỗ: runner tự đọc và ghi `placement` trước khi ghi gì lên server, nên
    Resume xếp đúng chỗ cũ. Chưa làm: lấy EXIF từ mẫu đầu của bước 3 mẫu và ngày chụp từ index (đọc thêm 256 KB/ảnh).* Ngày
    trong tên folder đọc theo lịch Gregory; tên folder viết theo lịch của máy, như Backup. Tên folder Windows giữ cho
    thiết bị (`CON`, `AUX`, `COM1`…) thêm `-`; `.`/`..` thành `-`. Folder con Organize không tạo được (một file chắn
    đường, tên server từ chối) làm **ảnh đó** Failed, lượt đi tiếp.
  - video: tên folder nguồn nếu là ngày (`2025/03/15`, `2025-03-15`, `20250315`, `2025/03` → ngày 1), không thì ngày sửa
    file trên server (người dùng 2026-11-05). Không tải video để lấy ngày.
- **Mặc định**: bộ mới **Same as Source** (người dùng 2026-11-05); bộ đã từng chạy giữ **No Folders** (đúng như nó đã
  chạy) cho tới khi người dùng đổi. *Lưu ở đâu*: Organize của bộ = Organize của lượt mới nhất của bộ (lượt trước §6e =
  No Folders); lượt ngày của Keep gathering mang Organize của bộ lúc gom, nên không cần cột ở bảng bộ gom. Người dùng
  đã chọn trong sheet thì đổi Save to / folder không ghi đè lựa chọn đó. Lượt ghi `createdFolders` (các cấp chưa có
  trên server) trước khi tạo; Undo xoá những folder đó khi rỗng, sâu trước; WebDAV/Files chỉ xoá folder khi liệt kê
  ngay trước đó thấy rỗng (DELETE của chúng xoá cả nội dung).
- Kế hoạch (§6d) ghi đường dẫn đủ: `→ Shared/2025/03/15/X.ARW`. Already there và tên trống (` (2)`) xét **trong folder
  đích của ảnh**, không ở gốc folder chung.
- Scan liệt kê trong folder chung **chỉ các folder đích của ảnh trong kế hoạch** (và gốc), dùng danh sách đã lưu như trên; không liệt kê cả cây.
- Ảnh đã gom ở lượt trước (§6c) xét theo **đường dẫn đích đã ghi trong log**, không theo cách xếp hiện tại: đổi
  Organize sau khi đã gom thì ảnh cũ **ở nguyên chỗ**, không bị chép lại; chỉ ảnh mới theo cách mới (người dùng
  2026-11-05). Khi bộ đã có lượt và Organize khác cách của lượt trước, sheet ghi dưới Organize: "Changing this affects new
  photos only. The 280 already gathered stay where they are." (số = ảnh đã gom).
- Lượt chạy tạo folder con khi cần (`createDirectory` từng mức). Hoàn tác (§6b) xoá folder con lượt đó đã tạo **nếu nó
  rỗng** sau khi trả ảnh; folder có file khác giữ nguyên.
- Tự gom (§6c) dùng Organize của bộ; Organize lưu theo bộ.
- CSV giữ cột `To` là đường dẫn đủ dưới folder chung.

### Giữ thông tin file

Ảnh ở folder chung phải là **bản y hệt**: nội dung (SHA, như hôm nay) **và** thông tin file. Đo 2026-11-05: Copy qua
SMB hôm nay ghi giờ chạy làm ngày sửa và ngày tạo, đổi quyền, mất tag Finder; NAS của người dùng nhận đặt lại cả ngày
sửa, ngày tạo, cờ chỉ‑đọc và tag.

- Giữ, khi giao thức cho (người dùng 2026-11-05: "tất cả có thể"):

  | Thông tin | SMB | SFTP | WebDAV |
  |---|---|---|---|
  | Ngày sửa | ✅ `SET_INFO` FileBasicInformation (LastWriteTime **và** ChangeTime = ngày sửa nguồn) | ❌ `dates not kept` (Citadel không có `setstat` public; người dùng 2026-11-05) | `X-OC-Mtime` khi `PUT`, rồi `PROPPATCH` |
  | Ngày tạo | ✅ cùng lệnh | — (giao thức không có) | `PROPPATCH` `Win32CreationTime` (server nào nhận) |
  | Cờ chỉ‑đọc, ẩn, archive | ✅ cùng lệnh | quyền POSIX, đặt lúc `openFile` | — |
  | Tag Finder, luồng phụ (ADS) | ✅ chép từng luồng (T1) | — | — |

  **Chốt (người dùng 2026-11-05) và kết quả thử (T1, 2026-11-05):**
  - **Thứ tự trên SMB** (review giao thức T1): đóng handle đẩy part → ghi và đóng từng luồng phụ → `SET_INFO`
    FileBasicInformation trên handle riêng (`Session.setInfo(path:)` tự mở/đóng, mở được cả file chỉ‑đọc) với ngày
    + cờ **trừ READONLY** → đổi tên part thành tên thật → nếu nguồn chỉ‑đọc: `SET_INFO` lần hai chỉ cờ (ngày = 0) →
    liệt kê lại. Lý do: handle đã ghi khi đóng sẽ ghi đè ngày; ghi luồng phụ làm đổi ngày sửa (NTFS); file chỉ‑đọc
    không xoá được (Windows `STATUS_CANNOT_DELETE`, Samba `delete readonly = no`) nên part hỏng hay Undo phải gỡ
    READONLY (`SET_INFO` cờ = NORMAL) **trước** khi xoá.
  - **Giá trị gửi** (MS‑FSCC 2.4.7): LastAccessTime = 0 (= không đổi); LastWriteTime = ngày sửa nguồn; CreationTime =
    ngày tạo nguồn (0 nếu không có); ChangeTime = ngày sửa nguồn (chỉ để impacket chịu đặt mtime; Windows/Samba bỏ qua
    hoặc tự đổi lại — không bao giờ kiểm ChangeTime); cờ = nguồn ∩ {readonly, hidden, archive}, rỗng thì gửi NORMAL
    (0x80), không gửi 0 (0 = không đổi, không xoá được cờ cũ). Nguồn là file trên Mac: readonly = cờ `uchg`, hidden =
    `UF_HIDDEN`. `FileBasicInformation` và `FileTime(Date)` của `SMBClient` có init internal → app tự dựng buffer 40
    byte (FILETIME = (giây Unix + 11 644 473 600) × 10⁷, giữ phần 100 ns) qua `FileBasicInformation(data:)` công khai.
  - **Luồng phụ (tag Finder, Finder info)**, **không vá thư viện** (luật 2026-11-04):
    - Liệt kê: `queryInfo(fileInfoClass: .fileStreamInformation)` trả buffer thô, app tự đọc
      (`FILE_STREAM_INFORMATION`: NextEntryOffset, NameLength, StreamSize, Name UTF‑16; bỏ `::$DATA`). Bộ đệm của
      thư viện cố định 1124 byte (≈ 9 luồng); tràn (`STATUS_BUFFER_OVERFLOW` thành lỗi) → `tags not kept`.
    - Tên luồng dùng **đúng tên server trả** (`:com.apple.metadata\u{F022}_kMDItemUserTags:$DATA` — dấu `:` trong tên
      được macOS/Samba đổi thành U+F022); nguồn là file trên Mac (xattr) thì app tự đổi `:` → U+F022 và thêm `:$DATA`.
      Không bao giờ gửi `:` trần trong tên luồng.
    - Mỗi luồng ≤ **64 KB** (xattr của Samba `streams_xattr`; ext4 còn nhỏ hơn); `AFP_AfpInfo` chỉ chép nguyên khi đúng
      60 byte. Ghi một luồng lỗi → xoá luồng dở, `tags not kept`. Server trả `OBJECT_NAME_INVALID` /
      `INVALID_PARAMETER` cho tên luồng → nhớ "server không có luồng" cho connection đó như với ngày.
    - Chỉ hỏi luồng khi connection chưa bị nhớ là không có luồng; file nguồn đầu tiên không có luồng nào thì không
      hỏi các file sau trong lượt.
    - Lỗi ở bất kỳ bước luồng nào → `tags not kept`, ảnh vẫn Copied.
    - *Đã làm (T10b)*: luồng chỉ đọc ở file sắp được chép (`RemoteFileClient.sourceInfo(at:)`; `fileInfo` đọc lại /
      ghi trước khi Move vẫn chỉ stat). Chỉ chép `:AFP_AfpInfo:$DATA` và `:com.apple.metadata\u{F022}…:$DATA`; luồng khác
      (`Zone.Identifier`, resource fork) bỏ qua, không làm đổi kết luận; tên luồng kiểm lại trước khi ghi, không bao giờ
      là dữ liệu chính (`::$DATA`, `:$DATA`, hay mục không tên impacket trả — bản nháp đầu đã ghi đè part vì nó). Ghi
      bằng handle riêng `overwriteIf` (luồng cùng tên trên bản đích bị thay, không xoá), **không bao giờ xoá luồng**.
      Server trả `NOT_SUPPORTED`/`INVALID_INFO_CLASS` khi liệt kê = file không có luồng (không phải `tags not kept`).
      **Lệch có chủ đích**: không nhớ "không có luồng" theo lượt/connection — một liệt kê mỗi file sắp chép (rẻ, một
      lệnh ghép); nhớ sai từng làm kết luận `kept` khi tag bị mất. Chưa làm: Undo đẩy lại bản Move bằng đường chép
      không mang luồng (thông tin đã ghi không có luồng) nhưng vẫn có thể ghi `kept`; Restore trên bản đích đã chỉ‑đọc
      ghi luồng bị từ chối → `tags not kept`.
    - Server cục bộ (impacket trên APFS) không có luồng thật (ghi `x:s` thành file riêng, liệt kê ra rỗng) → test cục
      bộ chỉ chứng minh nhánh "không có luồng / tags not kept"; luồng thật chứng minh trên NAS ở `/verify` (ghi một file
      tạm, cần người dùng cho phép). Làm ở task riêng sau ngày và cờ.
  - **SMB đo trên impacket** (T1): impacket lấy `ChangeTime` làm mtime và bỏ qua lệnh khi một trong hai bằng 0. Gửi
    như trên: ngày sửa ra đúng 2020‑01‑02 03:04:05; ngày tạo và cờ impacket không giữ → chứng minh trên NAS ở `/verify`.
  - **WebDAV** (wsgidav 4.4 cục bộ, T1; review giao thức):
    - `X-OC-Mtime` khi `PUT`: wsgidav bỏ qua im lặng. **Không dùng** (T2): `upload` không mang thông tin file;
      Nextcloud/ownCloud nhận cùng ngày qua `PROPPATCH` `lastmodified` (giây Unix) ở dưới.
    - Ba cách, mỗi cách **một `PROPPATCH` riêng** (thuộc tính bảo vệ 403 làm cái khác 424): `Win32LastModifiedTime` +
      `Win32CreationTime` (RFC 1123, GMT; IIS, wsgidav giả Windows) → `getlastmodified` → `lastmodified` giây Unix
      (Nextcloud). File đầu thử lần lượt, đọc lại sau mỗi cách; cách nào giữ được thì cả connection dùng cách đó;
      **hai file liền** không cách nào giữ → connection coi là từ chối (một lần đọc lại chậm không đủ kết luận).
      wsgidav mặc định: 207 với từng thuộc tính 403; bật `mutable_live_props` + `emulate_win32_lastmod`: 200 và ngày
      sửa đổi thật.
    - **Phán quyết chỉ theo liệt kê lại** (`getlastmodified` sau `MOVE` part → tên thật, ±2 s), không theo mã 207:
      Apache `mod_dav` (Synology, QNAP) lưu Win32* như thuộc tính chết, trả 200 mà ngày không đổi.
    - Test: wsgidav `127.0.0.1:8096` (từ chối) và `127.0.0.1:8097` (`build/wsgidav-dates.yaml`, nhận); cách bật ở
      `docs/_plans/FS1908_6E_LOOP.md`.
  - **So ngày ±2 s**: làm tròn cả hai bên về giây chẵn trước khi so (FAT/exFAT lưu ngày theo bước 2 s).
- **Lấy của bản nào**: bản ở folder đầu (người dùng 2026-11-05) — cùng bản đặt tên và cấu trúc.
- **Khi nào đặt**: sau khi đẩy xong file part và đọc lại SHA, **trước** khi đổi tên thành tên thật (đổi tên giữ ngày);
  WebDAV `COPY` trên server (§6d): đặt sau `COPY` như vậy. Sau đổi tên, liệt kê lại ngày sửa: lệch quá 2 giây → ghi
  "file dates not kept". Ảnh **vẫn Copied/Moved** — thông tin file không bao giờ làm hỏng một ảnh đã kiểm SHA.
- Move bằng đổi chỗ trên server: đã giữ, chỉ kiểm. Move lùi về chép (khác share): đặt như Copy; server không giữ được
  ngày thì **vẫn Move** (người dùng 2026-11-05) — bản ở Shared mang ngày hôm nay, log `dates not kept`; thông tin của
  mọi bản bị xoá (ngày sửa, ngày tạo, cờ) được lưu **trước** khi xoá để Hoàn tác trả lại đúng. Sidecar `.xmp`: đặt
  theo sidecar nguồn của nó.
- **Hoàn tác Move** (§6b) đẩy lại bản đã xoá: đặt thông tin của **chính bản đó** (lưu khi xoá: ngày sửa, ngày tạo, cờ;
  `.xmp` cũng vậy) — cả khi đổi chỗ về (lượt Move có thể đã không giữ ngày) và khi bản đã về từ lượt Undo trước bị dừng.
  Hàng Undo có File info riêng (không chép của lượt gốc): `Dates not kept` nếu một bản trả về không giữ được ngày,
  `Kept` nếu mọi bản giữ, `—` cho Undo Copy (không đặt gì); ảnh vẫn **Undone**, dòng tóm tắt thêm "· N without
  original dates". Bỏ dòng "Trả ngày sửa cũ cho bản được trả về" khỏi §2 Cố ý không có.
- Server biết trước là không giữ được (lượt trước trên connection đó đã bị từ chối) → sheet ghi ngay dưới hàng Save to ·
  New Folder (màu cam, có dấu ⚠): "This server does not keep file dates: copies show the day they were copied." CSV cột
  `File info` = `kept` / `dates not kept` / `tags not kept`; cửa sổ log cột **File info** = `Kept` / `Dates not kept`
  (cam) / `Tags not kept` / `—` (lượt không ghi bản nào); hàng Restore File Info… đặt xong cũng ghi `Kept` — dòng phụ trên
  đầu nói Restore đã làm gì.
- **Sửa ngày cho ảnh đã gom** (người dùng 2026-11-05): cửa sổ log của lượt Copy đã xong có **Restore File Info…**
  (và chuột phải trên hàng chọn), bật khi còn một hàng Copied chưa `Kept` (lượt trước §6e: mọi hàng), mờ kèm tooltip
  khi không còn hàng nào. Dòng phụ trên đầu nói: "1 copy did not keep its dates. Restore File Info… sets them without
  copying again."; xong thì: "File info restored on 1 copy · 0 skipped. Nothing was copied again." Với từng hàng Copied: bản ở đích còn đúng đường dẫn + cỡ, bản ở folder đầu còn đó →
  đặt thông tin như trên; không đẩy byte, không băm. Thiếu một trong hai → hàng ghi lý do, bỏ qua.
  Chi tiết (T5, 2026-11-05): giữ khoá của lượt chạy như runner (không chạy cạnh helper, cạnh Undo của lượt đó; Undo,
  Remove, Discard tắt khi nó chạy); chỉ ghi File info + Reason của hàng **còn Copied**, không xoá cảnh báo sẵn có của
  hàng (`sidecar not copied`); hàng để nguyên (changed in Shared / không còn bản folder đầu) ghi `Not restored` (cam)
  và không được mời Restore lại; Stop dừng sau ảnh đang làm ("Stopping after this photo…"), chạy lại làm phần còn lại;
  server vẫn từ chối thì dòng kết quả nói "The server did not accept the dates of N." Lượt trước §6e (File info `—`) nói
  "These copies were made before ShotDex kept file dates." **CSV trong Shared là ảnh lúc lượt xong** — Restore không
  ghi lại nó; cửa sổ log là chỗ xem kết quả mới.
- File **Already there** không bị đụng, kể cả thông tin của nó.

### Chung cho Server Upload và Backup

Người dùng 2026-11-05: sửa một lần ở client server (`RemoteFileClient`), mọi tính năng chép lên server cùng giữ.

- [FS-15.02](../FS-15-server-upload/02-upload-flow.md) (Upload) và [FS-22](../FS-22-backup/01-jobs-and-organize.md)
  (Backup) đặt thông tin cho file đẩy lên theo cùng bảng trên, cùng thời điểm (trước đổi tên part), cùng cách báo.
- File từ **folder/ổ/server** (nguồn FS-19): thông tin của chính file nguồn.
- File từ **Photos** (không có file nguồn): ngày tạo = ngày sửa = **ngày chụp** (người dùng 2026-11-05) — Finder sắp
  theo ngày sửa ra đúng thứ tự chụp; cả bản sửa (FullSizeRender), RAW+JPEG, video của Live Photo mang cùng ngày đó.
  Không có ngày chụp → ngày Photos sửa asset lần cuối (cùng ngày folder được đặt tên theo; PhotoKit không có ngày "tạo
  asset" nào khác) — không bao giờ "bây giờ".
- File từ folder/ổ (FS-19): ngày sửa mà lần liệt kê nguồn thấy; **không có cờ** (index không lưu cờ của file nguồn). Ảnh
  JPEG đi kèm RAW (`pairedPath`) không có ngày riêng trong index → không đặt (giờ server).
- Ngày đặt **trước** khi đổi tên part, nên lần liệt kê đầu tiên đã thấy ngày chụp: On Server (`copy_files.modifiedAt`, do
  liệt kê ghi) không bao giờ thấy bản đã upload bị đổi ngày sau lưng nó (AC-220).
- Kết quả: Upload và Backup ghi `server_file_info_support` của connection như Common Photos (sheet Common Photos cảnh
  báo theo nó); Upload trả số bản `dates not kept` trong kết quả. **Chưa** hiện con số đó trên màn Upload/Backup — việc
  sau (cần board iPhone/Mac). Ghi đè ảnh khi sửa trên server (`ServerEditWriter`) không đi qua đây — ngoài §6e.
- File đã đẩy trước đây không được tự sửa; lệnh sửa kiểu Restore File Info… cho Upload/Backup không thuộc §6e.

## 6f. Live Photo đi theo cặp (người dùng 2026-11-06)

Live Photo trên server là hai file cạnh nhau: ảnh tĩnh (`.HEIC`/`.HEIF`/`.JPG`/`.JPEG`) và video `.MOV`, **cùng tên, cùng
folder** (`CommonPhotosLive`). Trước đây mỗi file là một hàng riêng nên cặp có thể bị tách: Move dời ảnh mà để video lại,
tên ở đích chọn riêng (`IMG_1 (2).HEIC` cạnh `IMG_1.MOV` của ảnh khác), Organize lấy ngày khác nhau cho hai nửa.

- **Same theo cặp.** Hai nửa chỉ vào kết quả khi mọi bản của ảnh có video bên cạnh, các video đó là một ảnh Same, và
  ngược lại. Thiếu một nửa ở một folder, hay video khác byte → **cả hai** bị bỏ ra, đếm ở dòng **Live halves left out N**
  (tooltip nói vì sao). Một tên có hai ảnh tĩnh (`IMG_1.JPG` + `IMG_1.HEIC`) không coi là Live Photo.
- **Thứ tự.** Video đứng ngay sau ảnh của nó trong danh sách và trong lượt chạy; hàng có nhãn **Live**.
- **Một tên.** Ảnh lấy tên trống đầu tiên mà tên video cùng gốc cũng trống (`IMG_1 (2).HEIC` + `IMG_1 (2).MOV`); video
  lấy đúng gốc tên ảnh đã nhận, kể cả khi ảnh Already there. Kế hoạch (§6d) và lượt chạy theo cùng luật.
- **Một folder.** Organize đặt video cạnh ảnh, theo ngày của ảnh; không đọc ngày của video.
- **Leave Out / Include** một nửa là cả cặp — trong sheet, danh sách Left Out và cửa sổ lượt chạy; một nửa đã bỏ ra từ trước
  thì cả cặp ở ngoài. **Undo** một nửa là undo cả cặp.
- **Chạy lại chỉ ảnh mới (§6c):** một nửa mới thì nửa kia (đã gom) cũng được so và đi cùng — nửa đã có ở đích thành Already
  there, nửa mới mang cùng tên.
- **Move không tách cặp.** Trước khi dời ảnh, mọi bản video được hỏi lại cỡ + giờ sửa; video đổi → ảnh không dời
  (`Live Photo video changed on server`), video tự hỏng `changed on server`. Ảnh hỏng → video không dời
  (`Live Photo still not moved`). Lượt dừng giữa hai nửa: Resume làm tiếp nửa sau.
- Một tên có hai ảnh tĩnh và một video: không phải Live Photo; video không bao giờ đứng ngay sau ảnh trùng tên.
- Compare vẫn mở từng nửa như ảnh và video thường.
- **Giới hạn đã biết:** ảnh Already there ở đích mà tên video cùng gốc đã có byte khác → video lấy tên trống kế
  (`IMG_1 (2).MOV`), cặp ở đích lệch tên; Copy với ảnh hỏng vẫn chép video (nguồn không mất gì).

## 6g. Lọc kết quả scan (người dùng 2026-11-06)

- Cạnh **Sort** có menu **Show**: **All** · **Photos** · **Videos** · **Live Photos** · **Names Differ** · **Problems**. Một
  lựa chọn một lúc, không nhớ qua lần mở sheet. Nhãn menu ghi lựa chọn và số hàng ("Problems · 4").
- Filter chỉ đổi **danh sách đang hiện**: Copy N / Move N vẫn lấy mọi ảnh đã chọn; dòng dưới ghi "Only some photos shown
  · Copy takes every checked photo."
- Photos / Videos theo loại file (UTType movie); nửa của Live Photo chỉ nằm ở **Live Photos**.
- **Names Differ:** các bản cùng byte nhưng không cùng tên (khác hoa thường và dạng Unicode không tính là khác).
- **Problems** gồm:
  - hàng Same mà lượt chạy gần nhất của bộ (không tính Undo) ghi **Failed**: nhãn cam "Failed last time", tooltip là lý do
    như trong log;
  - hàng Same sẽ **đổi tên** ở đích vì đích có file khác cùng tên (→ `IMG_1 (2).JPG`);
  - **file scan không đọc được** (server từ chối, đọc ngắn hơn cỡ đã liệt kê): một hàng không ô chọn, "Couldn't read:
    <lời server>";
  - khi scan dừng giữa chừng: các file folder đầu **chưa kiểm**, "Not checked: the scan stopped first".
  Hàng file lỗi không chọn được, không chạy, không Compare.
- Bỏ cột ghi chú cuối hàng (thường trống): "already in Shared" lên dòng đường dẫn (cả Copy lẫn Move); "Left out from now
  on" và "Removes N copies" vào tooltip.

- **Không còn nút gạt Action** (người dùng 2026-11-06): scan dùng chung cho Copy và Move, nên cuối sheet có hai nút chạy:
  **Move N…** (hỏi lại trước khi chạy; N gồm cả ảnh đã có ở đích, vì bản trong folder vẫn bị xoá) và **Copy N** (nút
  chính, Return). Huỷ hộp hỏi Move thì sheet trở về như Copy.

## 7. Cửa sổ tiến độ (`MAC_CommonPhotosRun`)

| Trạng thái | Hiển thị |
|---|---|
| đang quét | "Listing… 12,408 files" → "Checking 32 of 312 · 1.1 GB left" |
| đang chạy | thanh tiến độ, "Copying 120 of 280 · 1.8 of 4.2 GB", dòng file đang làm ("IMG_4188.HEIC · reading back SHA-256 in Shared"), **Pause** · **Stop**; chân sidebar "Common photos · 120 of 280" |
| xong | "280 copied · 12 skipped · 0 failed", **Undo Copy…** / **Undo Move…** · **Show CSV in Browser** · **Done** |
| đang hoàn tác / đã hoàn tác | "Undoing 120 of 280" · Pause · Stop → "280 undone · 2 not undone" (§6b) |
| lỗi nối | dừng ở file đang làm, câu lỗi FS-15.01 §3 + **Try Again**; phần đã xong giữ nguyên |
| Mac thoát / app tắt giữa chừng | lần mở sau: banner "Common photos to “Shared” stopped at 120 of 280" + **Resume** · **Discard** |

- Bảng log: một hàng mỗi ảnh — Status (Copying… · Copied · Moved · Skipped · Failed), Name, From (mọi đường dẫn nguồn), To, SHA-256
  rút gọn, lý do khi lỗi. Lọc theo Status, sắp được theo cột, ⌘C chép hàng.
- Lượt chạy cũng là một hàng trong **Activity** (⌥⌘0, [FS-18.01](../FS-18-mac-app/01-window-and-navigation.md)) — không
  modal; hàng có **Show Log** mở cửa sổ này. Đóng cửa sổ không dừng lượt chạy. Lượt đã xong vẫn ở Activity qua các lần
  mở app (20 lượt gần nhất, §6b) để còn mở log và hoàn tác.

## 8. Dữ liệu

| | |
|---|---|
| Đọc từ | danh sách server (lệnh liệt kê) · SHA và ngày chụp đã có của bản sao server ([05](05-data.md), bảng file từng bản sao) |
| Ghi vào (§6c) | bảng **SHA đã đọc** (connection, đường dẫn, cỡ, ngày sửa, SHA, khoá ngày chụp, lúc đọc) · bảng **Bộ tự gom** (connection, folder nguồn, folder chung, Copy/Move, bật/tắt, lúc kiểm cuối, lý do chờ/dừng, số đã gom); lượt gom thêm cột bộ gom để biết "lượt xong gần nhất của bộ" |
| Ghi vào | bảng mới **Lượt gom** (connection, folder nguồn, folder chung, Copy/Move, trạng thái, lúc) + **Mục gom** (SHA, đường dẫn từng nguồn, đích, trạng thái, lỗi; thêm cho §6b: sidecar lượt đã đặt ở đích + SHA của nó, trạng thái hoàn tác) + bảng phụ **hàng lịch sử đã dời** (lượt, ảnh, hàng lịch sử, đường dẫn trước khi dời) |
| Ghi vào (§6d) | bảng **Ảnh bỏ ra** `common_photo_left_out` (bộ gom, connection, SHA-256, tên + cỡ để hiện, lúc bỏ) — người dùng tự tạo, bảng riêng; mất khi Remove from List bộ đó hoặc xoá connection; bộ chưa từng bật Keep gathering không có hàng Remove from List, nên Ảnh bỏ ra của nó sống tới khi xoá connection (chấp nhận, 2026-11-04); kế hoạch của từng ảnh (tên dự kiến ở đích, Already in Shared) đi cùng kết quả Scan, ghi vào `common_photo_items` khi bấm chạy |
| Ghi vào (§6e) | bảng **Danh sách folder đã liệt kê** (bộ gom, connection, đường dẫn folder, giờ sửa, có folder con, các mục: tên, cỡ, ngày sửa, lúc liệt kê) · Organize của bộ (cột trong Bộ gom) · Mục gom thêm: cách kiểm (`quick`/`full`), kết quả thông tin file, thông tin gốc (ngày sửa, ngày tạo, cờ) của từng bản bị xoá để Hoàn tác đặt lại · Lượt gom thêm folder con đã tạo (cho Hoàn tác) |
| Người dùng tự nhập? | §6d: **có**, bảng Ảnh bỏ ra (Clear Local Metadata Index không xoá; xoá theo bộ gom). Còn lại không — dữ liệu dẫn xuất, không vào `photo_metadata`; Clear Local Metadata Index không xoá lượt đang dở |

## 9. Ràng buộc

| Mặt | Ràng buộc |
|---|---|
| D6 | FS-19.04 "server-nguồn chỉ Hide" **có ngoại lệ** ở đây: thao tác file do người dùng chủ động, có kiểm SHA (người dùng 2026-11-02) |
| Hiệu năng | 2 × 20.000 file: bước 2–3 chạy trong bộ nhớ ≤ 1 s sau khi liệt kê xong (NF-01); byte đọc ≈ cỡ phần chung |
| Bộ nhớ | một file tạm một lúc khi chép; kiểm chỗ trống trước mỗi file (NF-02) |
| Riêng tư | byte chỉ đi giữa Mac và server của người dùng (NF-03 §2b); CSV chỉ ghi đường dẫn + SHA |
| Truy cập | mọi control có nhãn VoiceOver; bảng log đọc được theo hàng |

## 10. Rủi ro đã biết

| Rủi ro | Xử lý |
|---|---|
| File bị đổi trên server giữa Scan và xoá | hỏi lại cỡ + ngày sửa ngay trước xoá; lệch → Failed, không xoá |
| Mất mạng giữa đổi chỗ và xoá | đích đã kiểm, bản nguồn còn lại → lần sau Resume xoá tiếp, không mất ảnh |
| C phẳng → nhiều tên trùng | luật ` (2)`, CSV ghi tên gốc; §6e: Organize (mặc định Same as Source) bớt trùng |
| §6e: Quick check nhận nhầm hai file cùng đường dẫn, cùng cỡ, cùng 3 mẫu mà khác byte ở giữa (bit rot) | chỉ Copy, tắt sẵn, ghi `quick` trong log/CSV; Copy không xoá gì; bản chép là bản folder đầu, SHA đọc lại ở đích |
| §6e: file bị ghi đè tại chỗ, folder ngày không đổi giờ sửa (NTFS) | danh sách lưu chỉ dùng trong 24 giờ; Scan Everything liệt kê đủ |
| §6e: server nhận lệnh đặt ngày mà không giữ | liệt kê lại sau đổi tên, lệch → "dates not kept" |
| Hoàn tác Copy xoá bản cuối cùng (người dùng đã xoá A, B sau khi chép) | hỏi lại một bản nguồn trước khi xoá; không còn → giữ |
| File ở folder chung bị sửa sau lượt chạy | SHA lệch → không trả bản đó, không xoá gì |
| Hoàn tác Move chậm như lượt chạy | phải đẩy lại byte cho mọi bản không phải bản đã đổi chỗ; tiến độ đếm byte |
| §6c: file đổi nội dung mà giữ nguyên cỡ và ngày sửa (công cụ ghi đè giữ mtime) | SHA cũ bị dùng lại, ảnh có thể bị coi là chung sai. Copy vẫn an toàn (chép byte thật, kiểm SHA khi đọc lại); Move hỏi lại cỡ + ngày sửa và kiểm SHA ở đích như §6, nên không xoá nhầm. Scan Everything không giúp; giới hạn đã biết |
| §6d: WebDAV `COPY` trên NAS ghi sai mà vẫn báo xong | đọc lại SHA ở đích (đã chốt) bắt được |
| §6d: tải cả file để Compare với RAW lớn (video phát thẳng từ server, 2026-11-06) | chỉ hai bản của hàng đang xem, huỷ khi sang hàng khác, trần cache tạm, xoá khi đóng |
| §6c: tự gom 15 phút trên NAS 50k file | mỗi lượt liệt kê lại hai cây (lệnh liệt kê, không đọc byte); đo ở `/verify`, nếu một lượt quá 2 phút thì giãn chu kỳ |
