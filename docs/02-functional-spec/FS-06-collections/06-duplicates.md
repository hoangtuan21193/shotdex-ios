# FS-06.06 — Duplicates

`FS-06.06` · `Features/Duplicates/` · `Features/Bursts/` · `Domain/Duplicates/` · bảng `perceptual_hash` · `duplicate_groups`
· `duplicate_quality` · `duplicate_review` · test `DuplicateGrouperTests`, `DuplicateSeriesTests`, `DuplicateReviewTests`,
`DuplicateQualityTests`, `DuplicateReviewStoreTests` · cập nhật 2026-10-17 (v3) · **bổ sung 2026-11-15 từ Immich: §14** (đã code 2026-11-16 — [loop](../../_plans/2026-11-15-duplicates-immich-LOOP.md) row 1–13, bố cục `5c406c66`/`213f09fd`/`d6d79077`)

**Một câu:** tìm ảnh trùng và gần giống, **nói cho người chụp biết tấm nào tốt hơn và vì sao**, và để họ tự chọn tấm nào
phải đi — nhanh với phần chắc chắn, kỹ với phần cần mắt người.

Nguồn v3: intent [2026-10-17-duplicates-v3](../../_intents/2026-10-17-duplicates-v3.md), quyết định
`.planboard/duplicates-v3/DECISIONS.md` (D1–D12, A1–A8). Dấu xoá, xoá, thừa hưởng, màn rộng: [06b](06b-duplicates-marks-merge-delete.md).
Màn chọn khung dùng chung: §8 (thay phần màn hình của [FS-02.05](../FS-02-photo-detail/05-burst-selection.md)).

## 1. Quy tắc

- **Không tự chọn hộ.** App gợi ý bản giữ và đánh dấu được cả loạt giúp, nhưng chỉ sau khi người dùng xem; không gì
  được đánh dấu sẵn lúc mở màn.
- **Gợi ý luôn kèm lý do người dùng kiểm được** ("Sharpest · eyes open", "Biggest file"). Không có lý do đo được thì
  nói thật lý do đang dùng, không gắn nhãn "best".
- **Ảnh favorite, đã chỉnh, hoặc nằm trong album người dùng tạo không bao giờ được tự đánh dấu** — kể cả qua *Remove
  the other N* hay Dọn nhanh. Người dùng vẫn tự chạm đánh dấu được (A2).
- **Mỗi nhóm luôn còn ít nhất một ảnh không bị đánh dấu** ([06b §1](06b-duplicates-marks-merge-delete.md)).
- **Không ghi gì vào Photos trước hộp xác nhận xoá của hệ thống** ([06b §3](06b-duplicates-marks-merge-delete.md)).
- **Ảnh nguyên liệu không phải rác.** Bracket và focus stack được gọi đúng tên, có nút ghép, không có nút đỏ (§5).
- **Mở màn chỉ đọc cache** — không băm lại, không gom lại. **Lượt đầu** chỉ chạy khi người dùng chạm *Check Library*; sau lượt đầu, ảnh mới/đổi được tự kiểm sau mỗi lô index (§14.3, người dùng 2026-11-15).
- Chỉ ảnh, **không video**.
- Mọi phân tích chạy trên máy; không ảnh nào rời máy.

## 2. Dấu vân tay hình ảnh

Không đổi so với v2. Mỗi ảnh xin một bản **96px** (chế độ chất lượng cao, dùng mạng theo đúng chính sách của index), vẽ
ép vào lưới xám **9×8** rồi lấy **64 bit**: mỗi bit trả lời "ô này tối hơn ô bên phải không". Không lấy được ảnh thì ghi
một dòng **rỗng**, chỉ thử lại ở lượt quét được phép dùng mạng.

## 3. Lượt quét

**Lượt đầu không bao giờ tự chạy** (người dùng 2026-11-10: lượt quét tự động lần đầu cho quá nhiều nhóm sai); sau lượt đầu, ảnh mới tự kiểm theo §14.3 (2026-11-15). Mở màn chỉ đọc kết
quả đã lưu; lần đầu là *"Not Checked Yet"* + **Check Library**. Lượt kiểm tra là **ba bước**, mỗi bước một vạch tiến độ
trong ô trạng thái dưới hàng lọc: **Step 1 of 3 · Reading** (N of M) → **Step 2 of 3 · Grouping** (vạch chạy) →
**Step 3 of 3 · Comparing matches** (N of M · list updates when done). Mọi việc nặng chạy ngoài main thread; tiến độ đẩy
lên màn tối đa 4 lần/giây. Màn này chỉ dùng một chữ **Reading** cho bước đọc (không *Scanning*), *Grouping…* cho bước gom
(không *Grouping duplicates…*) — Duo D22, 2026-12-03.
- **Lượt kiểm lỗi** (D22): alert **Couldn't Check for Duplicates** + một dòng thường *"The check stopped before it finished.
  Photos already checked are kept."* (các lô đã đọc trước lỗi vẫn được lưu) (lỗi gốc chỉ vào log) + **Try Again** (chạy lại lượt kiểm) / Cancel. Trạng thái trống *No Photos* (index
  chưa đọc ảnh nào) có nút **Check Library**.

1. Dọn dòng của những ảnh đã biến mất.
2. Danh sách việc = ảnh **chưa có dấu vân tay**, hoặc **ngày sửa đã lệch**.
3. Lô **200**, xin **8** ảnh song song, **ghi sau mỗi lô** — huỷ giữa chừng thì lần sau chạy tiếp.
4. Gom nhóm (§4) **một lần, khi đọc xong** — không còn "40 found so far": nhóm tạm gom giữa chừng sai nhiều và làm
   thẻ nhảy chỗ (2026-11-10). Danh sách cũ ở yên tới khi lượt mới xong. **Cancel** (chữ accent, không đỏ) giữ mọi lô đã
   ghi và không chạy sang bước 3.
5. **So khớp và chấm** (§4a, §6) cho ảnh **đã nằm trong một nhóm** — không chấm cả thư viện. Kết quả vào danh sách
   **một lần khi bước 3 xong**; trong lúc chờ, thẻ ghi *"Checking…"* thay cho chip lý do. Bước 3 cũng tự chạy khi mở màn
   nếu có ảnh trong nhóm chưa được so (ví dụ sau khi thêm cột feature print); ô trạng thái hiện tiến độ của nó.

- Ảnh chỉ có trên iCloud mà lượt này không được dùng mạng: dòng trạng thái ghi *"148 photos only in iCloud — will check
  on Wi-Fi"* thay cho *"not scanned yet"* (A4).
- **Lúc app còn đọc thư viện** (index chưa xong): dòng *"Still reading photo info · N%"*, N cùng số với Library (F2).
  Màn không bao giờ bảo người dùng tự index.
- Pass quét và pass chấm tuân [NF-01](../../04-non-functional-design/NF-01-performance.md) luật 5: resume được, huỷ tức thì,
  nhường khi người dùng đang tương tác và khi máy nóng.

## 4. Gom nhóm và loại nhóm

v3 bỏ ba "mức" độ chặt (Exact · Similar · Series) và tab Bursts. **Gom một lần**, mỗi cụm thuộc **đúng một loại** (D4):

Ba loại, mỗi loại một viên lọc (người dùng chốt 2026-10-21: hàng lọc cũ 6 viên + All quá nhiều; Copies chỉ được là
ảnh giống **y hệt**; Screenshots bỏ — nhóm ảnh chụp màn hình vào loại tự nhiên của nó):

| Loại (chữ trên màn) | Luật | Bản giữ đề xuất |
|---|---|---|
| **Exact** | ảnh giống y hệt: dấu vân tay bằng nhau, cùng kích thước pixel, cùng giây chụp (hoặc cùng ngày sửa khi thiếu ngày chụp), **và dung lượng file lệch ≤ 1%** (bản nén lại ở chất lượng khác thì không phải Exact). **Cùng tên file** sau khi bỏ đuôi bản sao (`IMG_1 2`, `IMG_1 (1)`, `IMG_1-2`, `IMG_1 copy`; không bỏ `_2` vì điện thoại đánh số khung burst như vậy); thiếu tên thì dung lượng phải bằng đúng (2026-10-22: máy ảnh chụp 10–30 khung/giây cho hai khung HAT_1079/HAT_1080 cùng hash, cùng giây, lệch 0,14% dung lượng — 110/119 nhóm Exact trên máy thật là khung liên tiếp như vậy). Mọi ảnh của nhóm cùng kích thước | luật file D3: đã chỉnh → favorite → file lớn hơn → nhiều pixel hơn |
| **Similar** | (a) **bản nhỏ**: thành phần liên thông của quan hệ "y hệt" ở trên **cộng** quan hệ "bản nhỏ" (lệch ≤ 6/64 bit, cùng tỷ lệ khung ±2%, nhỏ hơn ≥ 25% cạnh dài, cùng giây chụp **hoặc** bản nhỏ thiếu ngày chụp EXIF — gửi lại qua WhatsApp/Zalo/AirDrop, bản xuất cỡ nhỏ), khi nhóm có **ít nhất hai kích thước**; (b) **ảnh gần giống**: lệch ≤ 10/64 bit **với mọi ảnh khác trong nhóm** (liên kết đầy đủ, 2026-11-10; trước đó chỉ so với ảnh đầu nhóm nên hai thành viên có thể lệch 20 bit), cùng tỷ lệ khung ±2% — **thiếu kích thước thì không gom**, ảnh chụp màn hình chỉ gom với ảnh chụp màn hình — không thuộc loại khác. Hash chỉ **đề cử**; nhóm chỉ hiện khi Vision xác nhận (§4a) | (a) bản lớn hơn, **trừ khi** có bản xuất đã chỉnh (§7.4); (b) theo điểm chất lượng (§6), rồi D3 |
| **Burst** | chuỗi theo thời gian: tấm kế cách tấm **ngay trước** ≤ 10 s và lệch ≤ 16 bit, mọi tấm lệch ≤ 20 bit **so với tấm đầu chuỗi** (không trôi sang cảnh khác), cùng tỷ lệ khung, tối thiểu **3** ảnh, rồi Vision xác nhận từng bước (§4a); burst PhotoKit (≥ 2 khung app thấy được) luôn vào đây | theo điểm chất lượng (§6) |

### 4a. Xác nhận bằng Vision (2026-11-10)

Dấu vân tay 64 bit chỉ nhìn độ sáng trái→phải: ảnh sáng giữa, đường chân trời, bố cục tài liệu cho hai ảnh khác hẳn nhau
lệch vài bit — đo trên bộ ảnh thử, hai hoa văn khác nhau có hash **trùng hệt**. Vì vậy nhóm Similar và Burst chỉ hiện khi
**feature print** của Vision (revision 2, trên bản 512px mà bước chấm §6 đã đọc) đồng ý:

- Similar: **mọi cặp** trong nhóm cách nhau ≤ **0.4**; nhóm tách thành các cụm thoả điều đó, cụm < 2 ảnh bị bỏ.
- Burst: mỗi khung cách khung **ngay trước** ≤ **0.55**; chuỗi bị cắt ở khung đổi cảnh, đoạn < 3 khung bị bỏ.
- Exact và bracket/focus stack không qua bước này (Exact đã chứng minh bằng kích thước, giây và tên file; bracket vốn khác
  sáng).
- **Thiếu print** (chưa so, chỉ có trên iCloud khi không dùng mạng) thì cặp đó **không** được tính là giống — nhóm chờ, không
  hiện sai.
- Số đo (Mac, model thật): bản lưu lại/1280px 0.08–0.15, cắt 6% + 0.25 EV 0.16–0.23, ảnh khác nhau ≥ 0.64, hai hoa văn
  hash trùng 0.74.
- Máy nào trả cùng một vector cho mọi ảnh (simulator: CPU không có model, đo 2026-11-10) thì app coi như không đọc được print:
  mỗi tiến trình thử một lần trên hai ảnh tổng hợp khác hẳn nhau. Trên simulator vì vậy chỉ thấy Exact và burst PhotoKit.
- Print lưu ở cột `duplicate_quality.featurePrint` (v63), là kết quả quét như các cột chấm.

- Thứ tự gom: Exact và bản nhỏ (một lượt) → Burst → ảnh gần giống. Ảnh đã vào loại trước
  không vào loại sau; nhóm còn < 2 ảnh sau khi rút bị bỏ. Chỉ **Exact** vào Quick clean (§7.2).
- Nhóm toàn ảnh chụp màn hình không được chấm chất lượng (§6) — chấm nét/mắt nhắm trên ảnh màn hình vô nghĩa.
- Hai ảnh **khác tiêu cự > 10%** (EXIF `focalLength`) không bao giờ cùng nhóm — cùng cảnh 24mm và 35mm là hai khung hình,
  không phải bản sao (persona An).
- **Ảnh ít chi tiết** (dấu vân tay có < 10 bit 1 hoặc < 10 bit 0: khung trắng/đen, gradient mịn, ảnh nhiễu, bản dựng
  hỏng) chỉ khớp **bản y hệt** (Exact — dung lượng phải bằng đúng, và bản nhỏ khi cùng giây chụp) — không bao giờ "lệch ≤ 10 bit". Hai
  dấu vân tay như vậy luôn gần nhau dù ảnh khác hẳn; trước đây chuỗi "bản nhỏ thiếu EXIF" nối 52 ảnh không liên quan
  thành một nhóm (test `DuplicateGrouperTests.lowDetailHashesNeverNearMatch`).
- Exact đòi cùng giây chụp vì một chuỗi tripod (góc phố, 20 khung) có dấu vân tay bằng nhau nhưng là 20 khoảnh khắc khác
  nhau; v2 gộp chúng vào Exact và đề nghị Merge.
- Burst của máy ảnh (Sony 10 fps) và burst iPhone giờ cùng một loại, cùng một màn chọn khung (§8).
- Ảnh **không có ngày chụp** không vào Burst (không đoán), vẫn vào các loại khác.
- Thuật toán dò lân cận (8 byte × 9 biến thể, gộp trùng dấu vân tay bằng bảng tra trước) giữ nguyên v2.
- Đọc cache: ảnh mất dòng dữ liệu hoặc mất khỏi thư viện thì bị bỏ; nhóm còn một ảnh thì biến mất.

## 5. Bộ nguyên liệu: bracket và focus stack

Sau khi gom, app đọc thêm EXIF **chỉ cho ảnh trong nhóm** (bù sáng, chế độ chụp) — không index lại cả thư viện; kết quả
ở bảng `duplicate_quality` (§10). Một nhóm (bất kỳ loại) là **bộ nguyên liệu** khi (D5):

Bộ nguyên liệu **thuộc loại Burst** (người dùng 2026-10-21: bỏ viên lọc Source frames) — hiện dưới viên Burst, thẻ chỉ có
ảnh như mọi thẻ khác; nút ghép nằm trong menu giữ lâu.

| Bộ | Luật | Thẻ hiện |
|---|---|---|
| **Bracket** | ≥ 2 khung, chụp trong ≤ 2 s/khung, cùng tiêu cự, **bù sáng khác nhau** ≥ 0.7 EV theo bước đều (vd −2/0/+2) menu giữ lâu: **Merge to HDR** ([FS-01.11](../FS-01-library/11-hdr-merge.md)) · **Not duplicates**; VoiceOver đọc *"Bracket · 5 frames · ±2 EV"* |
| **Focus stack** | ≥ 10 khung, chụp ≤ 1 s/khung, cùng bù sáng, cùng tiêu cự, dấu vân tay lệch ≤ 6 bit giữa hai khung liền kề menu giữ lâu: **Focus Stack** ([FS-01.10](../FS-01-library/10-focus-stack.md)) · **Not duplicates**; chạm ảnh mở Choose frames (§8) |

- Bộ nguyên liệu **không** có *Remove the other N*, không có nút đỏ, **không** tính vào "~GB to free" ở dải trên hay màn tóm
  tắt. Người dùng vẫn đánh dấu từng khung được (vòng ở góc, §7.4).
- Thiếu EXIF bù sáng (ảnh xuất lại, ảnh từ app khác): không đoán là bracket; nhóm ở lại loại gốc của nó.
- Focus stack có dấu "?" vì luật chỉ dựa vào thời gian + độ giống; một chuỗi tripod 12 khung chụp liên tục cũng khớp —
  nên chạm ảnh mở **Choose frames** để chọn khung như mọi thẻ Burst.
- Merge to HDR / Focus Stack mở màn ghép có sẵn với đúng id của bộ; ghép xong ảnh mới vào thư viện, bộ gốc **không** bị
  đánh dấu.

**Bộ panorama: không làm ở v3** (người dùng 2026-10-17). Không có tín hiệu đáng tin — EXIF không ghi, dấu vân tay của
hai khung lệch nửa khung hình thường > 20 bit nên hầu như không vào nhóm nào. Khung panorama lỡ vào Similar thì người
dùng bấm *Not duplicates* (§9).

## 6. Chấm chất lượng (D1)

Chạy cho ảnh trong nhóm Similar và Burst (và khung của bộ nguyên liệu, để chọn khung). Đầu vào là ảnh **512px**
cạnh dài, cùng chính sách mạng như dấu vân tay. Mỗi ảnh ra:

| Điểm | Đo gì | Nhãn trên ảnh |
|---|---|---|
| **Sharpness** | độ nét theo biến thiên cạnh (variance of Laplacian), chuẩn hoá trong nhóm | bản tốt nhất: *Sharpest*; bản kém ≥ 35% so với bản tốt nhất: *Soft* |
| **Eyes** | mỗi khuôn mặt: mắt mở/nhắm và chất lượng khuôn mặt (Vision) | *Eyes open* trên bản giữ khi một bản khác có mắt nhắm; *Eyes closed* trên bản có ≥ 1 khuôn mặt mắt nhắm |
| **Exposure** | % điểm ảnh cháy sáng (≥ 250/255) và bệt tối (≤ 5/255) | *Blown highlights* khi > 2% cháy và bản giữ ≤ 0.5%; *Too dark* tương tự với bệt tối |

- **Thứ hạng** trong Similar / Burst: không ai có mắt nhắm trước → nét hơn → ít cháy sáng hơn → rồi D3. (2026-11-16: mỗi bước so với **cả nhóm** — dải nét neo vào bản nét nhất, cháy sáng neo vào bản ít cháy nhất — không so từng cặp; nhóm đã chấm không bao giờ có chip *Biggest file*.) Bản đứng
  đầu là **bản giữ đề xuất**; Burst v3 **có** bản giữ đề xuất (v2 không có) vì giờ có lý do đo được.
- Nhãn mắt chỉ hiện khi độ tin cậy của Vision ≥ ngưỡng đặt sau spike (§12); dưới ngưỡng thì không nói gì về mắt.
- Nhóm **chưa chấm xong** hoặc ảnh **không chấm được** (iCloud, không mạng): bản giữ theo D3, chip ghi đúng lý do D3
  (*Biggest file*, *Edited*, *Favorite*), không bao giờ *Sharpest*.
- Chấm một lần, lưu ở `duplicate_quality` khoá theo id ảnh + ngày sửa; ảnh đổi thì chấm lại. Không lưu ảnh, không lưu
  khuôn mặt — chỉ số và khung chữ nhật khuôn mặt chuẩn hoá (dùng cho *Zoom to face*, §8).
- Ngân sách: **≤ 20 ms một ảnh** trên iPhone 15 (512px) — số thật đo ở spike §12.

## 7. Màn hình (v3)

Board: `PH_Duplicates` · `PH_DuplicatesLargeGroup` · `PH_DuplicatesPinched` · `PH_BurstFrames`
và bản `IP_` · `DI_` · `DC_` tương ứng (vẽ lại 2026-10-17; `PH_DuplicatesBursts` bị bỏ cùng tab Bursts). Tier A cho danh
sách, tier D cho màn chọn khung. Màn rộng, Duo: [06b §4](06b-duplicates-marks-merge-delete.md).

### 7.1 Lối vào

- Dòng **Duplicates** ở Collections ▸ Utilities ghi phụ đề *"~4.2 GB to free"* (từ cache; chưa từng quét: *"Not checked
  yet"*). Con số không tính bộ nguyên liệu.
- Lối từ viewer (⋯ ▸ **Choose Frames…** trên ảnh burst) mở thẳng màn chọn khung (§8), không qua danh sách.

### 7.2 Quick clean (D2, sửa 2026-10-18; dải bỏ 2026-11-16)

Mở Duplicates là **danh sách thẻ ngay** (§7.3) — không còn màn tóm tắt riêng (người dùng 2026-10-18 trên canvas: màn tóm
tắt chỉ thêm một bước). Màn không ghi tổng "~GB to free" (người dùng 2026-10-22).

- **Không còn dải** trên đầu danh sách (người dùng 2026-11-16 trên canvas iPad: *"cái này thừa quá, bỏ đi"* — mọi thiết
  bị). Lối tắt nằm trong **menu sắp xếp ⇅**, mục cuối sau vạch ngăn: *Quick Clean…* dòng phụ *212 copies* (biểu tượng `sparkles`;
  số **bản sao** sẽ chọn của các nhóm Exact chưa quyết) và *Suggested Picks…* / *84 photos* (§14.5, `checkmark.seal`). Mỗi
  mục chỉ hiện khi còn việc cho nó, **mọi bộ lọc**; mờ khi đang quét/xoá. Mac: mục *Quick Clean (N copies)…* sau vạch
  ngăn trong menu *Sort Groups* của thanh công cụ.
- Mục menu mở sheet **xem trước**: danh sách nhóm Quick clean (mỗi dòng: bản giữ + số bản sẽ xoá + MB), bỏ tick từng
  nhóm được, nút chân sheet **Select 205 photos** (số theo tick). Chạm nút → các bản sao mang dấu, sheet đóng, thanh xoá
  hiện (06b §3). **Chưa xoá gì.**
- Ảnh favorite / đã chỉnh / trong album người dùng tạo: nhóm có bản sao như vậy vẫn ở Quick clean nhưng bản đó **không**
  được chọn và dòng ghi *"1 kept: in album Mai & Huy"*.
- Chưa từng quét: ô trạng thái hiện tiến độ quét (§3).
- Không có nhóm nào: màn rỗng *"No Duplicates"* + *"Checked 2 min ago"* + nút **Check Again**.

### 7.3 Danh sách

- Dải trên đóng băng (nền `.bar`): **hàng lọc** là segmented control hệ thống (người dùng 2026-10-22, thay hàng viên; iPhone/Duo ngoài trải hết bề ngang, màn rộng tối đa 420pt)
  (A6): **Exact · Similar · Burst** (bracket/focus stack nằm trong Burst), mỗi đoạn kèm số nhóm; luôn đủ ba đoạn (2026-11-16). **Không có All**
  (2026-10-21): luôn đúng một đoạn được chọn — mặc định Exact; đoạn đã nhớ mà hết nhóm thì chuyển sang đoạn đầu còn nhóm.
- Dưới hàng lọc là **ô trạng thái cao cố định 54pt** (2026-11-10): tiến độ của bước đang chạy (§3, vạch + *Cancel*) hoặc
  hai dòng *"Checked 2 min ago"* / *"N photos not checked yet"* (*"Every photo checked"* khi không còn gì; sau khi người dùng
  *Cancel* thì dòng dưới là *"Stopped · 72 of 21,096"* như màn rộng tới Check Again — Duo D29; dừng trước khi có lượt nào
  xong thì dòng trên là *Check stopped*). Cao cố định để
  danh sách không xê dịch khi một lượt bắt đầu hay kết thúc — trước đó chạm vào vòng tròn lại mở Compare vì thẻ vừa trôi lên.
  Không *"~GB to free"*, không *"Reviewed x of y"* (người dùng 2026-10-22).
- **Màn rộng (iPad, Duo trong)** — người dùng 2026-11-16 trên canvas iPad: **không có dải** dưới thanh điều hướng và
  **không có tab bar** trên màn này (iPadOS 26 đặt tab bar vào hàng trên cùng, đẩy hàng lọc xuống dòng dưới). Một hàng:
  Back · chữ *Duplicates* · hàng lọc (rộng 340) · ⇅ ↻. **Chỗ hàng lọc theo bề ngang** (Duo D1, 2026-12-01 — trên Duo
  thật hàng lọc ở giữa thanh trượt đè chữ *Duplicates* và nút ⇅ cắt chữ *Burst*): ≥ 1000pt (iPad toàn màn) hàng lọc
  **giữa** thanh; 840–1000pt (Duo trong) hàng lọc **ngay sau chữ Duplicates** trong cụm trái, không bao giờ nằm dưới chữ
  hay nút; hẹp hơn (cửa sổ iPad hẹp) thì về **dải** dưới thanh như iPhone. **Không chữ "Checked …"**. **Lúc đang
  kiểm** (Duo D2, 2026-12-01 — thẻ tiến độ to trên danh sách bị chê "vô duyên" và đẩy danh sách xuống mỗi lần một lượt
  chạy): một **vòng tiến độ 16pt** (accent) + một dòng footnote phụ *"Comparing · 72 of 21,096"* (*Reading · …*,
  *Grouping…*) ngay bên phải hàng lọc, và nút ↻ thành ⏹ `stop.circle` (*Stop Checking*, Esc; user 2026-12-01 — ✕ cạnh Back bị đọc là đóng màn). Có popup Source thì chỉ vòng (chữ cho
  VoiceOver); chữ hiện khi nội dung ≥ **860pt** (Duo D23, 2026-12-03 — Duo trong 867pt với thanh dọc 27.1; trước là 900),
  hẹp hơn chỉ vòng. Không thẻ nào chen trên danh sách; thẻ tiến độ to chỉ còn ở lượt kiểm đầu khi danh sách còn trống.
  **Sau Stop** (Duo D7): chỗ tiến độ giữ vòng đứng yên màu xám có hai vạch pause + *"Stopped · 72 of 21,096"* (VoiceOver
  đọc *Check stopped* khi nó hiện, giá trị nói bước: *"Stopped reading · …"* / *"Stopped comparing · …"* — ghi bước trên
  màn thì chữ chạm nút Sort trên iPad 13) tới **Check Again** hoặc rời màn (mở lại là màn mới). **Stop là dứt khoát**
  (Duo D30, người dùng 2026-12-03): sau Stop (đang đọc hay đang so sánh) không lần nạp lại tự động nào — lượt tự kiểm §14.3
  ghi lại cache, một lần xoá, lưu một bộ ghép, quay về từ màn đã mở chồng (Compare…) — chạy lại bước so sánh; trước đó một
  lần xoá cho lượt so sánh chạy lại và chạy hết thì chữ biến mất. Stop đúng lúc lô đọc cuối vừa xong cũng không gom, không
  so sánh (`DuplicatesModel.holdsScoring`). Stop lúc đang **gom** (không dừng được) không giữ gì: so sánh chạy tiếp như
  trước. Bước so sánh báo *"0 of N"* ngay khi đếm xong ảnh còn chờ (N = cùng mẫu số với các lô sau), nên Stop trước lô đầu vẫn để lại
  *"Stopped · 0 of N"*; không còn ảnh nào chờ thì Stop không giữ gì, không ghi gì. Mac giữ một
  model suốt đời app nên rời màn là hết lượt (`endVisit()`: bỏ chữ, bỏ giữ). Lượt đầu bị dừng
  (danh sách trống, thanh chưa có hàng lọc) thì dòng đó nằm trên trạng thái trống. ↻ quay lại chỗ ⏹ thì **chờ 1 s** mới
  bấm được (cả *Check Again* / *Check Library* ở trạng thái trống), để cú chạm thứ hai nhắm vào ⏹ không mở lượt kiểm mới.
  Grouping không dừng được nên không để lại gì.
  iPhone và Duo ngoài giữ dải như trên. Board `IP_Duplicates`, `DI_Duplicates` (tweak `checking`).
- **Hàng lọc luôn đủ ba đoạn** Exact · Similar · Burst kể cả đoạn 0 nhóm (người dùng 2026-11-16: *"có khi hiện mỗi tab
  Burst, phải luôn hiện chứ"*) — thay luật "loại không có nhóm thì ẩn". Mở màn mà đoạn đã nhớ trống thì chuyển sang đoạn
  đầu có nhóm; chạm vào đoạn trống thì ở lại và thấy *No Duplicates*.
- **Thứ tự đứng yên**: mỗi nhóm giữ chỗ nó có lúc mới hiện; điểm chấm về không sắp lại danh sách; nhóm mới nối cuối; chỉ
  đổi kiểu sắp xếp mới sắp lại cả danh sách. Mã nhóm = mã ảnh nhỏ nhất trong nhóm, nên đổi bản giữ không đổi thẻ.
- Màn rộng: thẻ xếp theo **hàng** cột đều (không masonry — masonry chia lại cột mỗi khi một thẻ thu gọn, thẻ dưới tay
  người dùng nhảy sang cột khác).
- Thanh điều hướng, bên phải, đúng hai nút icon, mỗi nút một viên glass riêng, không chung capsule (người dùng 2026-10-22 thay menu ⋯; 2026-10-23 tách đôi): **sắp xếp** ⇅ (menu chọn
  **Easiest first** — A7: nhóm có khoảng cách điểm lớn nhất giữa bản giữ và bản kế lên đầu — · **Most space first** ·
  **Newest first** · **Oldest first**; nhớ lại lần sau; mờ khi đang quét) rồi **quét lại** ↻ (VoiceOver *"Check Again"*, A3).
  Không còn ⋯, **Ignored** và **Clear Selection**.
- Quyền `.limited` hoặc bị từ chối: banner trên cùng *"ShotDex can see 1,240 of your photos"* / *"ShotDex can't see your
  photos"* + **Settings**; Check Again mờ với dòng lý do khi bị từ chối (A5).

### 7.4 Thẻ nhóm

Thẻ bo `r-lg`, đệm 12:

- **Thẻ chỉ có ảnh và chữ nhỏ trên ảnh** (người dùng 2026-10-21): không tên loại, không *"~MB to free"*, không dòng ngày,
  không dòng ghi chú dưới lưới (*"N kept: …"*, *"New photo since…"*). Loại nhóm đã có ở hàng lọc. VoiceOver vẫn đọc tên nhóm (*"Similar, 9 photos"*). Ngoài ảnh chỉ có tên file và cỡ dưới ô to (2026-11-16);
  cổng "giữ ít nhất một" đã bỏ (2026-10-24, [06b §1](06b-duplicates-marks-merge-delete.md)).
- **Mọi ảnh cùng một cỡ** (người dùng 2026-11-10: "không để ảnh keep to hơn nữa"): lưới ô vuông `N + 1` cột, khe 4,
  ảnh theo thứ tự cố định của nhóm, trái→phải (`DuplicateCardMetrics`; iPhone 3 ảnh/hàng, màn rộng 4). Ô bản giữ to 2×2
  trước đây đổi chỗ mỗi khi bản đề xuất đổi, chạm trúng ảnh khác ảnh định chạm. Trên bản giữ: nhãn **✓ Keep** và tối đa
  **1 chip lý do** (§6 hoặc D3).
- **Nhóm ít ảnh thì ảnh to** (người dùng 2026-11-16: *"thường duplicate chỉ có 2 ảnh, làm ảnh to ra"*, tham khảo Immich):
  số cột của một thẻ = **min(mật độ đang chọn, số ảnh)** — nhóm 2 ảnh là 2 ô nửa bề ngang (iPhone ~171pt thay vì 112),
  nhóm nhiều ảnh giữ mật độ như trên. `DuplicateCardMetrics.fitting(photoCount:)`.
- **Tên file và cỡ dưới ô** (theo Immich): ô ≥ 110pt thì dưới ô, cách 6, hai dòng: tên file (footnote đậm, cắt giữa)
  và *"4032×3024 · 2.3 MB"* (caption, phụ). Hàng ô kế cách 8. Ô nhỏ hơn (đã pinch dày) không có dòng nào.
- **Chú thích dưới mỗi bản sao** (D10): tối đa **2 dòng chữ trắng trên nền đen 55%** trong ảnh, góc dưới trái:
  - dòng 1 — điều bản này **thua** bản giữ, bằng lời, theo ưu tiên: *Eyes closed* · *Soft* · *Blown highlights* · *Smaller
    copy* · *Not edited* · *JPEG only* · *Still photo*;
  - dòng 2 — nguồn hoặc nơi ở, nếu có: *WhatsApp* · *Export of DSC01234* · *In album: Mai & Huy* · *Favorite*
    (hàng ngang trên màn rộng **bỏ** *In album* — dòng *Albums* dưới ảnh đã nói, và ở ô 150–160pt chữ này luôn bị cắt, Duo D11);
  - thông số chụp chỉ khi **khác nhau trong nhóm**: *−2 EV*, *35mm*, *1/60 s*.
  - Không có gì để nói → không có chú thích (ô sạch). Pixel và MB chỉ ở màn xem to.
  - Chữ **không đỏ** (đỏ chỉ nghĩa là "ảnh sẽ mất").
- **Chạm ảnh = mở to** (D7): mở Compare của nhóm tại ảnh đó (§7.6). *(2026-11-15: vòng dưới đây được thay bằng viên Keep/Trash — §14.6.)* **Vòng 26pt ở góc trên phải (vùng chạm 44)** = đánh dấu / bỏ dấu:
  có dấu thì đĩa thùng rác trắng trên đỏ, viền đỏ 3pt, ảnh mờ còn 45% (như v2).
- Menu giữ lâu: **Keep just this one** · **Remove** / **Don't remove** · **Compare** · — · **Keep all** (giữ cả nhóm phiên
  này; đang giữ thì ghi *Keeping all*, chạm để bỏ) · **Not duplicates** (không bao giờ hiện lại).
- **Không có hàng nút ở chân thẻ** (người dùng 2026-10-21; trước đây *Remove the other N · Keep all · Compare*). Đánh dấu
  bằng vòng tròn trên từng ô; dọn nhanh bản sao y hệt bằng Quick clean trong menu ⇅ (§7.2).
  - Chạm một ảnh: mở Compare (§7.6); ở thẻ **Burst** chạm mở thẳng **Choose frames** (§8) tại khung đó.
  - Đánh dấu bản giữ đề xuất: ảnh ở nguyên ô của nó với viền đỏ; nhãn Keep chuyển sang ảnh được đề xuất kế tiếp — không ô
    nào đổi chỗ.
  - Burst: các khung theo **thứ tự chụp** (người dùng 2026-10-17) — một loạt
    sắp theo điểm không còn đọc được như một loạt. Thứ tự "tốt nhất" ở mọi loại khác dùng **một** hàm: D3 + điểm (§6).
- **Luôn hiện đủ ảnh** (người dùng 2026-10-21, thay D9): nhóm 51 ảnh vẽ đủ 51 ô, không còn viên *Show all N*.
- **Thu gọn** (v2 §7.4) sau Quick clean / Keep all: viền đỏ của các ô vừa đánh dấu **giữ 0.6 s**, rung nhẹ, rồi mới thu
  thành dòng 56pt; danh sách giữ vị trí cuộn của thẻ kế (D9). Đánh dấu từng ô không thu gọn.
- Haptic: `.selection` khi đánh dấu một ô; `.impact(.light)` cho Keep all; `.warning` khi chạm cổng
  "giữ ít nhất một"; `.success` khi xoá xong.
- Pinch đổi mật độ 1…5 (2…6 ảnh mỗi hàng; HUD *"3 per row"*).

### 7.4a Màn rộng: mỗi nhóm một hàng (người dùng 2026-11-16, theo Immich)

iPad và Duo trong (regular width): **danh sách dọc, mỗi nhóm một hàng** — thử "từng nhóm một trang" trước đó bị bỏ cùng
ngày (*"phí diện tích quá"*). Không còn lưới nhiều cột thẻ.

- Thẻ rộng hết vùng nội dung, cách nhau 12, `r-lg`, đệm 12, nền `.secondarySystemGroupedBackground`.
- **Thanh trên thẻ** (32pt, chữ footnote; switch và nút phải cùng cao — góp ý board 2026-11-16): trái cặp nút dính *✓ All Keep* | *🗑 All Trash* (chỉ đặt dấu cho cả nhóm, nút khớp trạng
  thái được tô). Phải nút chính: có ảnh mang dấu Trash → *Delete N* đỏ (hộp xác nhận hệ thống, 06b §3); không có → *Keep
  All* accent (giữ cả nhóm, thẻ thu thành dòng *Keeping all N*).
- **Một hàng ảnh**: ô vuông **240pt** trên iPad (Duo trong theo chiều cao, ~160–184), khe 10. Nhóm không vừa bề ngang
  thì **ô thu nhỏ cho vừa cả nhóm**, tới tối thiểu **150pt** (140 thì dòng Date bị cắt); nhiều hơn nữa thì giữ 150 và **cuộn ngang** trong thẻ, mép
  đang che ảnh **mờ dần 32pt** về màu thẻ (dấu hiệu còn ảnh — Duo D4, 2026-12-01: ảnh thứ ba bị cắt ở mép mà không gì
  báo). Mọi ô đủ bảng thông tin. Nhãn Keep/Trash, chip *Suggested*, viền đỏ như §7.4/§14.6; chạm ảnh mở Compare
  (burst: Choose frames).
- **Bảng thông tin dưới mỗi ảnh** (cùng bề ngang, cách 6, `r-sm`, nền `.tertiarySystemGroupedBackground`, đỏ 10% khi
  Trash): 4 dòng 26pt — *File* (tên file gốc; ảnh lượt kiểm đã băm trước khi index đọc tới thì lấy tên và cỡ từ
  resource của asset — Duo 2026-12-01: *File* toàn "—") · *Size* `12.2 MP · 2.3 MB` · *Date*: ảnh **năm nay** bỏ năm, tháng bằng chữ, AM/PM đủ —
  `Nov 30, 9:52 PM` (de `30. Nov., 21:52`; Duo D24, người dùng 2026-12-03 — `9:52 p` bị đọc là chữ bị cắt); **năm khác** giữ
  ngày số, năm 2 số và AM/PM đủ — `11/30/25, 8:47 PM`, de `30.11.25, 20:47` (người dùng 2026-12-03: giữ PM, không còn chữ
  `p` đứng một mình; vừa ô 150pt ở cỡ chữ nhỏ nhất 0.75 cạnh nhãn *Date*/*Ngày*); `DuplicateRowLayout.factDate` · *Albums* (tên / *In N albums* / *None*).
- **Dynamic Type** (D26): vùng thẻ hàng (thanh nhóm, nhãn, bảng thông tin) dừng ở **xxLarge** — dòng 26pt trên ô 150–160pt
  không xuống dòng được; VoiceOver vẫn đọc đủ. Ô ảnh Trash không mang trait *Selected* (nhãn đã nói *Trash*/*Keep* — D28,
  cả thẻ iPhone).
- Không thanh xoá ở đáy, không ẩn tab bar khi có dấu (xoá từ nút của thẻ), nên đánh dấu hay xoá **không đổi chiều cao
  danh sách**; nhóm đầu màn hình được giữ chỗ khi nhóm khác đến hay đi, và nhóm đầu màn bị xoá thì nhóm kế **vào đúng
  chỗ** nó (Duo D3, 2026-12-01: xoá trong nhóm 2 ảnh làm danh sách nhảy xuống). Phím ↑/↓ chọn nhóm (vòng accent) và cuộn
  tới; K, R, Space như §14.8.
- iPhone, Duo ngoài giữ lưới thẻ §7.4, nhưng **mỗi thẻ cũng mở đầu bằng thanh nhóm này** (All Keep | All Trash · Keep All / Delete N, 32pt, cách ảnh 10 — người dùng 2026-11-16, "đưa lên iPhone"); thanh xoá ở đáy vẫn giữ trên iPhone. **Mac** dùng đúng hàng nhóm này (người dùng 2026-11-16): ô 200pt, thanh 28pt (cỡ control Mac), Delete N trên toolbar vẫn giữ. Board `IP_Duplicates`, `DI_Duplicates`, `PH_Duplicates`, `DC_Duplicates`, `MAC_Duplicates`.

### 7.5 Thẻ bộ nguyên liệu

Như §7.4 (chỉ ảnh, không tên, không hàng nút) nhưng: trên mỗi khung là thông số khác nhau (*−2 EV*); không có bản giữ
2×2 (mọi khung một lưới theo thứ tự chụp); chạm ảnh mở Choose frames; menu giữ lâu **Merge to HDR** / **Focus Stack** ·
**Not duplicates**.

### 7.6 Xem to trong nhóm

Chạm một ảnh trong thẻ → **màn so sánh của nhóm** (tầng D, board `PH_DuplicatesCompare` / `IP_` / `DI_`; vẽ lại 2026-10-22
theo người dùng: màn cũ không rõ ô nào là ảnh giữ, không thấy cả nhóm, không đổi được ảnh để so).

- **Hai ô ngang hàng, A và B**: cạnh nhau (A trái) hay chồng (A trên) — **chọn cách nào vẽ ảnh của cả nhóm to hơn** trong chỗ của hai ô
  (người dùng 2026-12-04: Duo mở cầm dọc, ảnh dọc chồng nhau phí chỗ). Thực tế: iPhone chồng; iPad và màn trong Duo nằm ngang cạnh nhau;
  màn trong Duo cầm dọc (669pt) ảnh dọc cạnh nhau, ảnh ngang chồng. Cả nhóm quyết, nên đổi ảnh trong ô không làm bố cục nhảy. Mở ra: A = bản giữ, B = ảnh vừa
  chạm (chạm đúng bản giữ thì B = ảnh kế). Mỗi ô có nhãn *A · 1 of 5* và mũi tên ‹ › khi nhóm có hơn 2 ảnh.
- **Đổi ảnh trong ô**: vuốt ngang một ô để sang ảnh kế/trước (bỏ qua ảnh ô kia đang hiện); chạm ảnh ở filmstrip → vào B; kéo ảnh
  filmstrip thả lên A → vào A. Đặt vào ô ảnh đang ở ô kia thì hai ô đổi chỗ. Mức zoom giữ nguyên.
- **Mỗi ảnh có Keep | Delete riêng** ở góc dưới phải ô, nên giữ bao nhiêu ảnh cũng được; cổng "giữ ít nhất một" như trên thẻ (Delete
  trên ảnh giữ cuối cùng bị từ chối, rung cảnh báo). Ảnh Delete có viền đỏ. Dưới tiêu đề: *Keeping 2 · deleting 3*.
- Ô B ghi bằng chip vàng điểm **khác A** (*Softer*, *Eyes closed*, *Smaller*…), không ghi kích thước · MB.
- **Filmstrip** ở đáy (56pt, iPad 64pt): cả nhóm, ✓ trắng = giữ, chấm đỏ = xoá (mờ đi), ảnh đang ở ô nào có khung trắng + chữ A/B.
- **Giữ ngón tay** trên một ô: ô đó tạm hiện ảnh của ô kia, cùng mức zoom; thả ra thì về. **Pinch một ô thì cả hai zoom và pan theo.**
- X hoặc vuốt xuống để đóng. Từ 2026-10-24 đây cũng là màn Compare của thư viện khi chọn ảnh ([FS-01.08](../FS-01-library/08-compare.md)) — cùng `PhotoCompareScreen`, cả hai nguồn có nút **Delete N** trên thanh trên. Ở Duplicates (người dùng 2026-12-04: muốn xoá
  ngay trong Compare) nút xoá các ảnh mang dấu Delete **của nhóm này**, cùng đường xoá với danh sách (hộp xác nhận hệ thống, ảnh giữ nhận
  sao/caption của bản xoá — 06b §2); Compare ở lại với các ảnh còn lại, còn dưới 2 ảnh thì đóng. Huỷ hộp xác nhận: dấu giữ nguyên. Áp dụng cho
  **mọi** loại nhóm; màn chọn khung (§8) mở bằng cách chạm ảnh ở thẻ Burst.

## 8. Màn chọn khung dùng chung (D8)

Một màn cho **mọi** chuỗi cùng khoảnh khắc: burst PhotoKit, Burst, focus stack, và lối ⋯ ▸ Choose Frames… từ viewer.
Thay phần màn hình của FS-02.05 §4; luật xoá burst của FS-02.05 §2 (đường chính, đường chép chờ §9 máy thật) giữ nguyên.

- **Khung lớn** chiếm mọi chiều cao còn lại (bỏ khoảng đen thừa; trên iPhone 17 khung lớn cao ≥ 520pt).
- **Dải phim** ở đáy, thumbnail **56pt**, khung đang xem viền accent; khung có *Eyes closed* hoặc *Soft* có **chấm đỏ 6pt**
  góc trên — chấm là "khung yếu", không phải "sẽ xoá". Khung đã chọn giữ có tick.
- **Zoom đồng bộ**: pinch/pan trên khung lớn rồi vuốt dải phim → khung mới mở **cùng vùng, cùng tỉ lệ**. Nút **Zoom to face**
  (chỉ khi khung có khuôn mặt đã lưu) nhảy tới khuôn mặt lớn nhất ở tỉ lệ 100%; chạm lại → khuôn mặt kế.
- Khung lớn có chip điểm (§6): *Sharpest · eyes open*, *Eyes closed*, *Soft*.
- **Chọn giữ**: nút vòng **44pt** ở góc dưới phải khung lớn (A6), hoặc chạm đôi khung lớn.
- Đáy (vùng ngón cái): **Keep picks, remove the rest** (đỏ, số trong chữ: *"Keep 3, remove 21"*) · **Done** (đóng, giữ
  lựa chọn làm dấu của nhóm). Không chọn gì: nút đỏ mờ với dòng *"Choose at least one frame to keep"*. Nút đóng nằm ở
  đáy, vuốt xuống để đóng (A6); không có nút X ở góc trên trái.
- Lựa chọn trong màn này **là** dấu của nhóm (06b §1): đóng màn thì thẻ hiện đúng các khung đã đánh dấu.
- **iPad**: thêm chế độ **Survey** riêng của màn này (Survey của Viewer đã bỏ 2026-10-24): 2–6 khung
  cùng lúc, zoom đồng bộ giữa các ô. iPhone không có Survey.
- **Duo**: màn trong và màn ngoài đều có đủ màn chọn khung (người dùng 2026-10-17). Màn ngoài: khung lớn trong 382×678
  (sau rail 84), dải phim 48pt.
  **Duo màn trong 951×669 nằm ngang**: dải phim **dọc bên phải 72pt** (thumbnail 56pt), khung lớn dùng trọn chiều cao
  (người dùng 2026-10-17); board `DI_BurstFrames`.

## 9. Not duplicates (A1)

- **Not duplicates** trên một nhóm: nhóm biến khỏi danh sách và mọi số đếm; lưu ở `duplicate_review` (§10), sống qua tắt
  app và Check Again.
- Nhóm đó sau này có **thêm** ảnh mới → hiện lại với dòng *"New photo since you marked these as not duplicates"*; ảnh cũ
  không bị đánh dấu.
- Không có danh sách Ignored để lấy lại (người dùng 2026-10-22 bỏ cùng menu ⋯): bỏ qua là bỏ hẳn, cho tới khi nhóm có ảnh mới.

## 10. Dữ liệu

Theo [BD-02 §1](../../01-basic-design/BD-02-database-design.md): kết quả quét đắt tiền và dữ liệu người dùng chọn **không**
nằm trong `photo_metadata`.

| Bảng | Giữ gì | Loại |
|---|---|---|
| `perceptual_hash` | dấu vân tay (v2) | kết quả quét |
| `duplicate_groups` | cache nhóm + **loại nhóm** + cờ bộ nguyên liệu | cache, gom lại được |
| `duplicate_quality` *(mới)* | id ảnh, ngày sửa, điểm nét, điểm mắt + độ tin cậy, % cháy/bệt, khung khuôn mặt chuẩn hoá, bù sáng EXIF, cờ "bản xuất" | kết quả quét đắt tiền |
| `duplicate_review` *(mới)* | dấu xoá theo id ảnh; nhóm Keep all; bản giữ người dùng chọn; Not duplicates (tập id thành viên) | dữ liệu người dùng |

- Dọn: dòng của một ảnh bị xoá khi PhotoKit báo ảnh đó đã xoá. `duplicate_review` **không** bị quét đối chiếu với
  `photo_metadata` (rỗng sau Clear Index, thiếu khi đang index hay `.limited`); Clear Index giữ nó, xoá `duplicate_quality`.
- Decode khoan dung: một dòng hỏng không làm mất cả danh sách dấu.

## 11. Chữ trên màn (A3, tiếng Anh Mỹ)

| v2 | v3 |
|---|---|
| Exact / Similar / Series / Bursts | Copies / Smaller copies / Look-alikes / Same moment / Screenshots / Source frames → (2026-10-21) **Exact / Similar / Burst** (Source frames gộp vào Burst) |
| Mark the other N | Remove the other N |
| Mark for Deletion / Unmark | Remove / Don't remove → (2026-11-15, §14.6) **Move to Trash / Keep**; viên trên ô: **Keep / Trash** |
| Keep Only This | Keep just this one |
| Rescan | Check Again |
| Largest | Biggest file |
| Merge N Groups… | *(bỏ — Quick clean thay thế)* |
| 4 s apart / +4 s | within 4 seconds / 4 s later |
| N photos not scanned yet | N photos not checked yet / only in iCloud — will check on Wi-Fi |
| Select Frames… (viewer) | Choose Frames… |

## 12. Spike trên máy thật (trước khi code §6)

Theo intent: chạy trên iPhone thật với ảnh của người dùng, **không commit ảnh**, ghi số vào `docs/_intents/` như spike
panorama/HDR. Đo: (1) thời gian chấm 1.000 ảnh nhóm ở 512px; (2) tỉ lệ đúng của *Eyes closed* trên ≥ 200 khung burst
người dùng tự gán nhãn; (3) độ tin cậy Vision để đặt ngưỡng hiện nhãn mắt. Ngưỡng và số đo ghi lại vào §6.

**Fixture khuôn mặt** (người dùng 2026-10-17 cho phép tải ảnh mạng về test — ngoại lệ có chủ đích của luật "không ảnh
mặt người trong test"): chỉ ảnh có giấy phép mở (CC0 / public domain, ghi nguồn + giấy phép từng file), lưu **ngoài repo**
ở `~/Library/Caches/ShotDexFixtures/faces/` như fixture RAW, không commit, không đưa lên simulator dùng chung, không xuất
hiện trong ảnh chụp màn hình hay board. Test dùng chúng tự bỏ qua khi thư mục vắng. Mỗi lần tải: hỏi người dùng trước,
nêu tên file, nguồn, dung lượng.

## 13. Tiêu chí nghiệm thu

Dấu xoá, xoá, thừa hưởng, màn rộng: [06b §5](06b-duplicates-marks-merge-delete.md#5-tiêu-chí-nghiệm-thu). Nhóm theo nguồn
(bản sao giống hệt trong một nguồn, popup Source, Merge khi bản giữ là file): [FS-19 AC-44, AC-60, AC-72](../FS-19-photo-sources/06-acceptance-criteria.md)
— ✅ nối 2026-11-23 (row 24d). Ảnh dùng làm
fixture: tự sinh (mảng màu, chữ, nhiễu, mờ Gaussian); riêng AC-Q4 dùng fixture khuôn mặt giấy phép mở ngoài repo (§12).

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-G1 | (D4) A,B (cùng hash, 4032×3024, cùng giây); C (lệch 3 bit với A, 1600×1200, thiếu ngày EXIF); G,H (cùng hash, 3000×2000, cùng giây, khác cảnh); D,E,F (cách nhau 2 s, lệch 12–15 bit) | gom nhóm | {A,B,C} một nhóm Similar (có bản nhỏ); {G,H} Exact; {D,E,F} Burst; không ảnh nào ở hai nhóm | `DuplicateGrouperTests.everyPhotoLandsInExactlyOneKind` ✅ |
| AC-G2 | (D4) 20 ảnh cùng hash, cùng kích thước, chụp cách nhau 3 s (tripod) | gom nhóm | **không** có nhóm Exact; 20 ảnh là một nhóm Burst | `DuplicateGrouperTests.tripodSequenceIsNotCopies` ✅ |
| AC-G6 | (2026-10-21) hai ảnh cùng hash, kích thước, giây chụp; dung lượng 5.00 MB / 5.02 MB, rồi 5.0 MB / 4.0 MB | gom nhóm | cặp đầu là Exact; cặp sau **không** là Exact | `DuplicateGrouperTests.exactNeedsTheSameFileSize` ✅ |
| AC-G7 | (2026-10-22) hai ảnh cùng hash, kích thước, giây chụp, lệch 0,14% dung lượng: `HAT_1079.JPG` / `HAT_1080.JPG`; cùng cặp không tên; rồi `0O2A1489-Enhanced-NR.jpg` / `…-NR-2.jpg` | gom nhóm | hai cặp đầu **không** là Exact; cặp cuối là Exact | `DuplicateGrouperTests.framesOfOneSecondAreNotExact`, `copyStemDropsCopySuffixesOnly` ✅ |
| AC-G7 | (2026-10-20) a~b lệch 10 bit, b~c lệch 10 bit, a và c lệch 20 bit | gom nhóm | {a,b} một nhóm Similar; c không vào nhóm đó | `DuplicateGrouperTests.nearMatchesDoNotChainIntoOneGroup` ✅ |
| AC-G8 | (2026-10-20) ảnh ngang 6000×4000 và ảnh dọc 4000×6000 lệch 3 bit; bản nhỏ dọc 1080×1920 thiếu EXIF cạnh ảnh 4032×3024 | gom nhóm | không cặp nào chung nhóm | `DuplicateGrouperTests.lookAlikesNeedTheSameShape`, `.smallerCopyNeedsShapeAndCloseHash` ✅ |
| AC-G3 | (D4) hai ảnh lệch 4 bit, tiêu cự 24mm và 35mm | gom nhóm | không nhóm nào chứa cả hai | `DuplicateGrouperTests.differentFocalLengthNeverGroups` ✅ |
| AC-G4 | (D5) 5 khung cách nhau 0.3 s, cùng 50mm, bù sáng −2/−1/0/+1/+2 | gom nhóm, mở danh sách | nhóm là Bracket thuộc Burst (2026-10-21): thẻ chỉ ảnh, menu giữ lâu có *Merge to HDR* và *Not duplicates*, không có nút đỏ; "~GB to free" ở dải trên không tính 5 khung | `DuplicateSourceSetTests.bracketIsSourceFrames` ✅ + ảnh sim `duplicates-v3-source.json` ⚠️ chưa có |
| AC-G5 | (D5) như AC-G4 | giữ một ảnh › *Merge to HDR* | màn HDR (FS-01.11) mở với đúng 5 id; huỷ ở đó → thẻ Bracket không đổi, 0 dấu | ⚠️ chưa có — route `duplicates-v3-source.json` |
| AC-Q1 | (D1) nhóm Similar 3 ảnh tự sinh cùng nội dung: P nét, Q mờ Gaussian σ=3, R mờ σ=1.5; Q là file lớn nhất | chấm xong, mở thẻ | bản giữ là P với chip *Sharpest*; Q có chú thích *Soft*; không chip nào ghi *Biggest file* | `DuplicateQualityTests.sharpestBeatsBiggestFile` ✅ |
| AC-Q2 | (D1) như AC-Q1 nhưng chưa chấm (đang *Checking sharpness…*) | mở thẻ | bản giữ theo D3 (Q), chip *Biggest file*; không chỗ nào có *Sharpest* | `DuplicateReviewTests.unscoredGroupSaysBiggestFile` ✅ |
| AC-Q3 | (D1) ảnh có 4% điểm ảnh 255 và bản giữ 0.2% | mở thẻ | ảnh đó có chú thích *Blown highlights* | `DuplicateQualityTests.clippingCaption` ✅ |
| AC-Q4 | (D1) bộ fixture 20 khung có người (ảnh tải từ nguồn giấy phép mở, xem §12), 3 khung mắt nhắm | chấm xong, mở màn chọn khung | 3 khung có chấm đỏ trên dải phim và chip *Eyes closed*; bản giữ đề xuất có *Eyes open* | `DuplicateQualityTests.eyesClosedOnLicensedFaceFixtures` (bỏ qua khi thiếu fixture) + `DuplicateReviewTests.eyesClosedRanksBelowEyesOpen` (điểm giả lập) ✅; fixture ⚠️ chưa có |
| AC-Q5 | (D1, NF-01) 1.000 ảnh trong nhóm, đang chấm | người dùng cuộn danh sách / chạm Cancel | pass chấm nhường khi cuộn (không khung nào > 16 ms do pass này); Cancel dừng trong ≤ 0.5 s, điểm đã chấm được giữ | `DuplicateQualityPassTests.cancelKeepsWhatWasScored` ✅ (huỷ ≤ 0.5 s, điểm giữ); nhường khi cuộn ⚠️ chưa có — Instruments trên máy thật |
| AC-S1 | (D2, sửa 2026-10-18) cache: nhóm Similar 51 ảnh (342.2 MB), 1 nhóm Similar, 0 dấu | mở Duplicates | danh sách thẻ hiện ngay, không màn trung gian; không có dải trên đầu; menu ⇅ có *Quick Clean…* / *50 copies*; chọn hết qua mục đó → mục biến mất khỏi menu | route `duplicates-cleanup-menu.json` ✅ 2026-11-16 (iPhone 17 26.5: không dải, menu ⇅ có *Quick Clean…*, sheet *Select 9 photos*); iPad `duplicates-header-ipad.json` ✅ (một hàng: *Duplicates* · lọc giữa · trạng thái) |
| AC-S2 | (D2, A2) như AC-S1; 212 nhóm Quick clean có 230 bản có thể xoá, 3 bản trong đó là favorite / đã chỉnh / trong album "Client" | menu ⇅ › *Quick Clean…* → bỏ tick 5 nhóm (chứa 6 bản khác) → *Select …* | nút chân sheet ghi *Select 221 photos* (230 − 6 − 3 ảnh A2); sau khi chạm: đúng 221 ảnh mang dấu, 3 ảnh A2 không mang dấu, dòng của chúng ghi *1 kept: favorite* / *edited* / *in album Client*; chưa ảnh nào vào Recently Deleted | `DuplicateReviewTests.quickCleanNeverPicksProtectedPhotos` ✅ + route ⚠️ chưa có |
| AC-S3 | (D2) như AC-S1 | menu ⇅ › *Quick Clean…* → Cancel | 0 dấu, không thanh xoá | route `duplicates-cleanup-menu.json` ✅ 2026-11-16 (Cancel → danh sách, không thanh xoá) |
| AC-L1 | (D4, A6) danh sách có Exact 3, Similar 5, Burst 2 | mở Duplicates | hàng lọc *Exact · Similar · Burst* (không All); chạm từng viên thì các viên còn lại không đổi vị trí x (±1pt) | ⚠️ chưa có — dump `duplicates-v3-filter.json` |
| AC-L2 | (A7) 3 nhóm với khoảng cách điểm 0.6 / 0.1 / 0.3 | sort *Easiest first* | thứ tự 0.6, 0.3, 0.1; Back rồi vào lại vẫn *Easiest first* | `DuplicateReviewTests.easiestFirstOrdersByScoreGap` ✅ (mặc định khi chưa chọn, nhớ qua `duplicates.sort`) |
| AC-C1 | (D7) thẻ 5 ảnh chưa dấu | chạm giữa một bản sao | màn so sánh nhóm mở, ảnh đó ở pane đầu; pinch pane 1 thì pane 2 zoom theo; mỗi pane chỉ một nút *Remove*; 0 dấu | route sim 2026-10-17 ✅ iPhone (*Similar · 51 photos*, pinch → cả hai pane phóng to, *Remove* → viền đỏ) + iPad (lưới 2×3, ảnh chạm *5/12* ở ô đầu); chụp lại 2026-11-23 sau §14 (`row13-v3-retake.json` → `03-compare.png`): chạm ảnh bản giữ mở *Similar · 3 photos*, ảnh đó ở A, mỗi pane một cặp *Keep · Delete* (§14.6 thay *Remove*), *Keeping 3 · deleting 0* |
| AC-C2 | (D7) như AC-C1 | chạm vòng góc trên phải của một bản sao | ảnh đó mang dấu, thanh xoá *1 marked*; vùng chạm vòng ≥ 44×44pt trong dump | ⚠️ chưa có |
| AC-C3 | — | — | **bỏ** 2026-10-17: viewer từng ảnh (*Keep this*) thay bằng Compare (AC-C1); đổi bản giữ = menu *Keep just this one* | — |
| AC-C4 | **Bỏ 2026-10-21** (thẻ luôn hiện đủ ảnh, không còn *Show all*). (D9) nhóm 52 ảnh, iPhone 17 | mở danh sách | thẻ cao ≤ 1 màn hình: bản giữ + 1 hàng + *Show all 51*; (2026-10-21: không còn hàng nút chân thẻ) *Show all 51* nằm trong viewport khi bản giữ ở giữa màn | route `duplicates-v3-large.json` ✅ (51 ảnh: bản giữ + 4 bản sao + *Show all 50*, nút chân ngay dưới; iPhone 17 26.5) |
| AC-C5 | **Bỏ 2026-10-21** (thẻ không còn nút *Remove the other N*; dấu bảo vệ A2 vẫn áp cho Quick clean — xem AC-S*). (D9) thẻ 9 ảnh | chạm *Remove the other 8* | 8 ô viền đỏ hiện ≥ 0.5 s trước khi thẻ thu thành *Keeping 1 · deleting 8*; thẻ kế không nhảy quá 1pt so với trước khi thu (đo vị trí) | ⚠️ chưa có |
| AC-C6 | (D10) nhóm: K gốc 6240px; C1 bản WhatsApp 1600px thiếu EXIF; C2 bản xuất Lightroom 2048px (Software=Lightroom); C3 trong album "Client" | mở thẻ | C2 là **bản giữ** (bản xuất đã chỉnh); K có *Not edited*; C1 *Smaller copy* / *WhatsApp*; C3 dòng 2 *In album: Client*; không ô nào có chữ dạng `6240×4160` | `DuplicateReviewTests.exportOfAnEditIsTheKeeper`, `.captionSaysWhatTheCopyLacksInWords` ✅ |
| AC-C7 | (D10) nhóm 3 ảnh khác bù sáng (−1, 0, +1) nhưng không đủ luật bracket (cách nhau 40 s) | mở thẻ | mỗi bản sao có thông số khác nhau *−1 EV* / *+1 EV*; không thông số nào giống nhau trong nhóm được ghi | `DuplicateReviewTests.settingsThatDifferAreNamed` ✅ |
| AC-F1 | (D8) Burst 24 khung | chạm một ảnh của thẻ Burst (mở *Choose frames*), zoom 3× vào góc trên trái, vuốt sang khung 5 | khung 5 hiện ở 3×, cùng vùng (lệch ≤ 2% bề rộng); khung lớn cao ≥ 520pt trên iPhone 17; thumbnail 56pt | route `duplicates-v3-frames.json`: thumbnail 56pt, khung lớn chiếm hết chiều cao còn lại ✅; chụp lại 2026-11-23 sau bố cục §7.4a/§14 (`row13-v3-retake.json` → `06-choose-frames.png`, *Burst · 1/2*); zoom đồng bộ ⚠️ chưa chứng minh (pinch của driver không vào khung lớn) |
| AC-F2 | (D8) như AC-F1, giữ 3 khung | chạm *Keep 3, remove 21*, xác nhận hệ thống | đúng 21 ảnh vào Recently Deleted; thẻ nhóm biến mất (còn 3 ảnh vẫn là Burst thì thẻ còn 3) | ⚠️ chưa có |
| AC-F3 | (D8) chưa chọn khung nào | nhìn đáy màn | nút đỏ mờ + *Choose at least one frame to keep*; không có nút X ở 1/3 trên màn | `BurstSelectionTests.nothingIsKeptOnOpen` ✅ + route `duplicates-v3-frames.json` ✅ (không có X; Done + nút đỏ ở đáy); chụp lại 2026-11-23 `row13-v3-retake.json` ✅ (*Keep picks, remove the rest* mờ + *Choose at least one frame to keep*, không X) |
| AC-F4 | (D8) iPad 1376×1032 | mở màn chọn khung, bật Survey 4 khung, zoom | 4 khung cùng zoom/vùng | route `duplicates-v3-frames-ipad.json` ✅ (iPad 13 dọc, Survey 6 khung, chip *Sharpest*); zoom chung giữa ô ⚠️ chưa chụp |
| AC-F5 | (D8) burst PhotoKit 6 khung (`-ShotDexFakeBursts`) | mở từ viewer ⋯ ▸ *Choose Frames…* | cùng màn chọn khung như từ Duplicates | ⚠️ chưa có |
| AC-N1 | (A1) nhóm Similar 2 ảnh | *Not duplicates* → tắt app → mở → *Check Again* | nhóm không hiện | `DuplicateReviewStoreTests.dismissalSurvivesRegroup` ✅ + route `duplicates-v3-persist.json` (tắt app → Check Again → nhóm vẫn ẩn; chưa chạy lại sau 2026-10-22) |
| AC-N2 | (A1) như AC-N1, sau đó thêm ảnh thứ 3 giống hai ảnh kia | *Check Again* | nhóm hiện lại 3 ảnh với dòng *New photo since you marked these as not duplicates*; 0 dấu | `DuplicateReviewStoreTests.dismissalSurvivesRegroup` ✅ (luật `newPhotoSince`); ảnh sim ⚠️ chưa có |
| AC-P1 | (A5) quyền `.limited`, thấy 1.240 ảnh | mở Duplicates | banner *ShotDex can see 1,240 of your photos* + *Settings* | ⚠️ chưa có |
| AC-P2 | (A5) quyền bị từ chối | mở Duplicates | banner *ShotDex can't see your photos* + *Settings*; *Check Again* mờ kèm lý do; không lượt quét nào chạy | ⚠️ chưa có |
| AC-P3 | (A4) quét 38.000 ảnh, sau lô đầu đã có 40 nhóm | nhìn màn trong lúc quét | *Checking 1,200 of 38,000 · 40 found so far*; 40 nhóm đã mở được; *Cancel* màu accent | ⚠️ chưa có |
| AC-P4 | (A4) máy tắt mạng, 148 ảnh chỉ có trên iCloud | quét xong | dòng *148 photos only in iCloud — will check on Wi-Fi*; không yêu cầu mạng nào | `PerceptualHashStoreTests.unreadableThumbnailsAreCounted` ✅ (số đếm); ảnh sim ⚠️ chưa có |

## 14. Bổ sung 2026-11-15 — học từ Immich

Nguồn: intent [duplicates-immich-detection](../../_intents/2026-11-15-duplicates-immich-detection.md) và
[duplicates-immich-review](../../_intents/2026-11-15-duplicates-immich-review.md) (người dùng duyệt 2026-11-15, nhận mọi
phương án mặc định). Mã Immich đọc ở commit `e5d6eb7`. Phần thừa hưởng nằm ở [06b §2](06b-duplicates-marks-merge-delete.md).
Board phải vẽ trước khi code (luật canvas): `*_Duplicates` (nhãn Keep/Trash, dải Similar), `*_DuplicatesCompare`
(bảng *What differs*), trên cả 4 canvas, sáng + tối.

### 14.1 Feature print đề cử, không chỉ xác nhận

Immich: mỗi ảnh một vector CLIP; với từng ảnh lấy **64 vector gần nhất** cùng loại, giữ những cái cách ≤ **0.01** (cosine).
ShotDex không có CLIP; dùng feature print Vision rev 2 đã có (§4a).

- Thêm một nguồn đề cử **thứ hai** cho Similar: hai ảnh có feature print cách nhau ≤ **T_fp** là ứng viên, dù dấu vân tay
  lệch bao nhiêu bit. Mọi luật chặn khác của Similar giữ nguyên (tiêu cự ±10%, ảnh chụp màn hình chỉ với ảnh chụp màn hình,
  liên kết đầy đủ ≤ 0.4 của §4a) — riêng luật **tỷ lệ khung ±2%** được nới cho ứng viên từ feature print, để bản **cắt**
  vào được nhóm.
- **Không so mọi cặp** trên 55k ảnh. Sửa 2026-11-16 sau review hiệu năng: thùng = **cùng giây chụp × cùng máy** (× ảnh
  chụp màn hình hay không), tối đa 60 ảnh; bản cắt / bản xuất lại giữ giờ chụp của bản gốc. Thùng ngày × máy (đã chốt)
  đưa gần cả thư viện vào bước chấm — ước 1–2,5 giờ chấm và ~250 MB print mỗi lần mở màn. Bản lưu lại đổi giờ chụp
  (WhatsApp…) không bắt được bằng đường này — đường bản nhỏ (§4) vẫn bắt khi lệch ≤ 6 bit. Ảnh không ngày chụp: không đề cử.
  Thùng là bracket/focus stack (§5) không đề cử (nếu không sẽ lọt qua bước Vision). Đề cử được lưu như nhóm Similar chưa
  xác nhận; bước chấm §3 đọc print của mọi thành viên; §4a (mọi cặp ≤ 0.4) mới cho hiện.
- ✅ Đã quyết (người dùng 2026-11-15, nhận đề xuất) — **T_fp = 0.3** để bắt đầu, spike chốt số cuối. (Build 2026-11-16 dùng luôn ngưỡng xác nhận §4a 0.4 cho đề cử — chưa có spike; thùng một giây đã giữ phạm vi hẹp.) Số đo §4a: bản lưu lại 0.08–0.15, cắt 6% + 0.25 EV 0.16–0.23, ảnh khác nhau
  ≥ 0.64. Đề xuất bắt đầu **0.3**, chốt bằng spike trên bộ fixture tự sinh (cắt 10/20/30%, B&W, film look, xuất lại 1280px)
  + máy thật; ghi số vào đây. Simulator không đo được (print hằng, §4a).
- ✅ Đã quyết (người dùng 2026-11-15, nhận đề xuất): **feature print cho cả thư viện**. Hôm nay print chỉ đọc cho ảnh đã nằm trong nhóm (§3 bước 3). Đề cử
  bằng print cần print của **mọi** ảnh — đọc 512px cho 55k ảnh, cỡ 20 ms/ảnh chấm + thời gian lấy ảnh (≈ 30–60 phút trên
  iPhone, chưa đo). Phương án: (a) đọc print ở **bước 1** cùng dấu vân tay, chỉ cho ảnh chưa có, nhường theo NF-01 luật 5
  — lượt đầu chậm hơn nhiều; (b) chỉ đọc cho ảnh có cùng thùng ngày × máy với ≥ 1 ảnh khác (bỏ ảnh đơn lẻ trong ngày);
  (c) chỉ cho ảnh **mới** từ nay. Đề xuất **(b)**.
- Bộ nhớ: print giữ dạng nén trong `duplicate_quality.featurePrint`; mỗi lần chỉ giải nén **một thùng**
  ([NF-02](../../04-non-functional-design/NF-02-memory-and-resources.md)).

### 14.2 Exact chứng minh bằng checksum

Immich: SHA-1 của file, khoá duy nhất (chủ, checksum). ShotDex hôm nay đoán Exact bằng hash + kích thước + giây + dung lượng
+ tên file (§4).

- Thêm **checksum SHA-256 của dữ liệu ảnh gốc** (CryptoKit, đọc luồng qua `PHAssetResourceManager`, không giữ cả file trong
  RAM). Hai ảnh có **checksum bằng nhau** là Exact — **bất kể tên file và giờ chụp** (AirDrop đổi tên `IMG_1234.HEIC` →
  `photo.heic` vẫn là Exact).
- Chỉ băm **ứng viên**: ảnh cùng dấu vân tay, cùng kích thước pixel và **cùng dung lượng đúng từng byte** — không băm cả
  thư viện. Kết quả lưu theo id ảnh + ngày sửa (bảng kết quả quét, không phải dữ liệu người dùng — §10).
- Ảnh gốc chỉ có trên iCloud: chỉ băm khi lượt quét được dùng mạng (cùng chính sách index); không thì Exact vẫn theo luật
  §4 như hôm nay.
- ✅ Đã quyết (người dùng 2026-11-15, nhận đề xuất): nhóm Exact **chưa băm được** (gốc trên iCloud, không mạng) có vào **Quick clean** không. (a) vào như hôm nay
  (luật §4 đã chặt); (b) không vào, chờ băm. Đề xuất **(a)** — Quick clean vẫn qua sheet xem trước và hộp xác nhận hệ thống.
- (Review 2026-11-16) Ảnh **đã chỉnh** hoặc **Live** không bao giờ băm, không bao giờ nối bằng checksum: byte gốc giống nhau
  mà thứ người dùng thấy (bản render, đoạn phim) khác. Băm đúng resource mà index đã đo dung lượng. Mỗi lần đọc dừng sau
  60 s; Cancel dừng cả lần tải đang chạy; đọc hỏng được ghi (NULL) để chỉ thử lại khi lượt quét được dùng mạng; ảnh đổi
  sau khi index bị bỏ qua. Kết quả ghi mỗi 20 ảnh. Chưa có vạch tiến độ riêng cho bước này (nằm trong "Grouping").
- Hai ảnh luật §4 gọi là Exact nhưng **checksum khác nhau** → vẫn Exact (cùng pixel, khác metadata — vd một bản đã sửa
  ngày trong Photos) — checksum chỉ **thêm** Exact, không bớt.

### 14.3 Tự kiểm ảnh mới

Immich: mỗi ảnh mới được kiểm ngay sau khi có vector; mỗi ảnh có mốc `duplicatesDetectedAt`.

- ✅ Đã quyết (người dùng 2026-11-15, nhận đề xuất): **trái §1 và §3** — *"Không bao giờ tự chạy"* (người dùng 2026-11-10: lượt quét tự động **lần đầu** cho quá
  nhiều nhóm sai). Đề xuất: lượt **đầu tiên** vẫn chỉ chạy khi chạm **Check Library**; **sau** lượt đầu, mỗi lô index xong
  (ảnh mới hoặc ngày sửa đổi) thì app tự băm **chỉ các ảnh đó** (ảnh chưa có dấu vân tay hoặc lệch ngày sửa), đọc checksum
  chỉ ứng viên chưa đọc, rồi gom lại từ bảng dấu vân tay và ghi cache. §1 và §3 đã sửa theo.
- Cách chạy (review 2026-11-16): gom lại **cả bảng** chứ không chỉ nhóm bị chạm — kết quả như nhau (gom nhóm là hàm của cả
  bảng), đơn giản hơn và không lệch. Phần đắt (đọc ảnh, checksum) vẫn chỉ cho ảnh mới. Chi phí gom ở 55k ảnh **chưa đo
  trên máy thật** — quá ~10 s thì chuyển sang gom phần bị chạm.
- Không chặn index: lô index chỉ ghi "có thay đổi" rồi đi tiếp. Lượt tự kiểm bắt đầu sau **30 s yên** kể từ lô cuối — nhiều
  lô liền nhau tính một lượt; thay đổi đến khi đang chạy thì chạy thêm một lượt, không mất. Một lần gom lại một lúc cho cả
  app (nút Check, sửa cache khi mở, tự kiểm). Chạm **Check Library** thì lượt tự kiểm dừng và nhường.
- Low Power / máy nóng / editor-Video Studio mở được kiểm lại trước mỗi lô 200 ảnh và trước khi gom; gặp thì dừng, lô index
  kế (hoặc nút Check) làm tiếp.
- Không tự chạy khi: Low Power Mode, máy nóng (`.serious` trở lên), đang trong editor/video studio, chưa từng Check.
- Mở Duplicates vẫn **chỉ đọc cache**; ảnh mới đã nằm sẵn trong nhóm. Màn đang mở thì đọc lại cache khi lượt tự kiểm xong
  (trừ lúc đang Check hoặc đang xoá); dấu Keep/Trash theo ảnh nên giữ nguyên. Dòng trạng thái §7.3: *"Checked 2 min ago"*
  tính cả lượt tự động. Số ở Utilities (§7.1) cập nhật lần mở Duplicates kế (cache chưa xác nhận bằng Vision thì không đếm).
- Mac: chưa tự kiểm (không có observer lô index) — chỉ nút Check.
- Thứ tự đứng yên (§7.3) giữ: nhóm mới nối cuối; nhóm cũ có thêm ảnh giữ chỗ.

### 14.4 Bản giữ: hoà thì chọn bản đủ thông tin hơn

Immich: file lớn nhất → **nhiều trường EXIF khác rỗng nhất**. ShotDex D3: đã chỉnh → favorite → file lớn hơn → nhiều pixel hơn.

- D3 mới: đã chỉnh → favorite → file lớn hơn (**lệch ≤ 1% coi là bằng**) → **nhiều trường thông tin hơn** → nhiều pixel hơn.
- "Trường thông tin" = cột khác NULL và khác chuỗi rỗng: hãng, model, ống kính, tiêu cự, khẩu, tốc độ, ISO, toạ độ
  (`photo_metadata`) — tối đa 8. Không đếm bù sáng/phần mềm của `duplicate_quality`: chỉ ảnh đã chấm mới có, nhóm chấm dở sẽ lệch. Đếm, không cân trọng số.
- "Lệch ≤ 1%" là **dải** neo vào file lớn nhất của dải (không so từng cặp — 5.00 / 4.97 / 4.94 MB so từng cặp thì vòng
  quanh, bản giữ đổi theo thứ tự ảnh). Trong dải: nhiều trường hơn → nhiều pixel hơn → thứ tự cũ.
- Chip lý do khi tiêu chí này quyết: *More photo info* (§6 bảng nhãn; không thêm chip nếu tiêu chí trước đã quyết).

### 14.5 Dọn nhanh cho Similar

Immich: *Deduplicate all* áp bản giữ đề xuất cho mọi nhóm sau một lần xác nhận. ShotDex: Quick clean chỉ Exact (§7.2).

- Mục *Suggested Picks…* (*84 photos*) trong menu sắp xếp (§7.2; dải bỏ 2026-11-16) mở sheet xem trước như Quick clean.
- Nhóm vào dải chỉ khi bản giữ **được quyết rõ** (sửa 2026-11-16 sau review: dùng đúng luật chọn bản giữ, không
  dùng khoảng cách điểm 0.2 — hai thước khác nhau cho kết quả ngược): đã chấm (§6) và bản giữ **thắng hẳn** mọi bản
  khác theo luật chấm (mắt → nét quá ngưỡng hoà → cháy/bệt; không hoà), **hoặc** chưa chấm và bản giữ hơn mọi bản khác
  ở *đã chỉnh* / *favorite* / *file lớn hơn > 1%*. Nhóm hoà: không vào.
- Nhóm người dùng **đã đụng** (có dấu, Keep all, hoặc tự chọn bản giữ) không vào — *Select N* không bao giờ ghi đè
  quyết định của người dùng (cũng áp cho Quick clean, sửa cùng lúc).
- Mỗi dòng trong sheet ghi lý do bản giữ (*Keeps the one marked Sharpest*). Không còn nhóm nào: màn rỗng *No Clear
  Picks* · *Groups with a close call are left for you to decide.*
- A2 giữ nguyên; sheet xem trước, *Select N photos*, thanh xoá, hộp xác nhận hệ thống như §7.2 — **chưa xoá gì** khi chạm Review.
- Burst không có lối tắt (chọn khung là việc của mắt người, §8).

### 14.6 Nhãn Keep / Trash trên từng ô

Immich: mỗi bản có nút bật **Keep / To trash** bằng chữ.

- ✅ Đã quyết (người dùng 2026-11-15, nhận đề xuất); board vẽ trước khi code: thay **vòng 26pt góc trên phải** (§7.4, D7) bằng **viên chữ** ở **góc trên phải** ô (chỗ vòng cũ; vẽ 2026-11-15: ở góc dưới phải viên chiếm chỗ chú thích D10 — ô 112pt chỉ còn 32pt cho chữ): *Keep*
  (nền kính, chữ trắng) / *Trash* (nền đỏ, chữ trắng, ảnh mờ 45% như hôm nay); chạm viên = đổi; vùng chạm ≥ 44×44.
  Chú thích D10 giữ nguyên góc **dưới trái**, đủ bề ngang ô.
  Ô nhỏ (< 76pt — chữ "Trash" cần ≈ 62pt): viên thu còn icon, vùng chạm 44×44; chữ dưới ô (chú thích, *Suggested*) ẩn ở cỡ này, VoiceOver đọc từ ô (✓ / 🗑) để chữ không bị cắt. Board quyết trước khi code.
- Mở màn **không** có ô nào *Trash* (§1 "không tự chọn hộ" giữ nguyên) — mọi ô *Keep* cho tới khi người dùng chạm.
- Nhãn **✓ Keep** trên bản giữ đề xuất (§7.4) đổi thành chip *Suggested* để khỏi trùng chữ với viên *Keep*.
- Áp cho thẻ Similar, Exact, Burst (thẻ Burst chạm ảnh vẫn mở Choose frames) và bộ nguyên liệu.

### 14.7 Bảng *What differs* trong Compare

Immich: liệt kê thông tin từng bản, **chỉ các dòng khác nhau**, 5 dòng đầu rồi *Show N more*.

- Compare (§7.6) thêm bảng dưới hai ô (iPhone và Duo: nút *What differs · N* dưới filmstrip mở sheet; iPad: bảng luôn mở dưới filmstrip,
  hai cột dòng — vẽ 2026-11-15: màn này thừa chiều cao, cột phải 320pt làm hai ô ảnh co còn 500pt; Mac: chưa có board Compare
  cho Duplicates, làm khi có): mỗi cột một ảnh đang ở A/B, mỗi dòng một trường **khác nhau
  giữa A và B**.
- Trường theo thứ tự: ngày chụp · dung lượng · kích thước · định dạng (RAW/HEIC/JPEG/…) · máy · ống kính · thông số chụp ·
  toạ độ (có/không + tên nơi) · album · sao · keyword · đã chỉnh · nguồn (WhatsApp, bản xuất của…). Hai giá trị khác nhau khi **đọc** khác nhau
  trên màn (ngày so đến giây; khẩu f/1.8; dung lượng theo MB; toạ độ = có/không + tên nơi; keyword gấp hoa-thường) — cùng
  ý Immich làm tròn trước khi so, nhưng một gốc duy nhất: không có dòng nào hai bên chữ giống hệt.
- 5 dòng đầu, còn lại sau nút *Show 3 more* / *Show less*. Không dòng nào khác: *"Same photo info"*.
- ✅ Đã quyết (người dùng 2026-11-15, nhận đề xuất): Compare của thư viện ([FS-01.08](../FS-01-library/08-compare.md)) dùng cùng `PhotoCompareScreen` — có hiện
  bảng ở đó không. Đề xuất **có** (một màn, một hành vi).

### 14.8 Phím tắt (iPad có bàn phím, Mac, Duo có bàn phím)

**Mac (2026-11-16):** cùng phím nhưng giữ **⌥** (⌥↑/⌥↓, ⌥K, ⌥R): sidebar giữ focus, phím trần đổi mục sidebar và chữ
trần nhảy tới mục bắt đầu bằng chữ đó (R → RAW). Mac không có Compare nên không có Space. ⌥K/⌥R lần đầu chỉ chọn nhóm
(vòng hiện trước), lần sau mới làm.

Immich: A giữ hết · D bỏ hết · ⇧C xong nhóm · ←/→ nhóm trước/sau.

- Danh sách có **nhóm đang chọn** (viền accent 2pt quanh thẻ, chỉ hiện khi đã bấm phím lần đầu):
  ↑/↓ nhóm trước/sau · **K** đặt mọi ô của nhóm là Keep (= *Keep all*) · **R** đặt mọi bản **trừ bản giữ đề xuất** là
  Trash (A2 vẫn chặn) · **Space** mở Compare của nhóm · **⌘⌫** Delete N (như thanh xoá, vẫn hộp xác nhận hệ thống).
- **R mà A2 giữ lại ảnh thì nói ra trên màn** (2026-11-23, row 13b): banner app (iOS/iPad/Duo, `ActionToast` không nút,
  4 s, đọc cho VoiceOver) hoặc toast cửa sổ (Mac, `MacToast`, 5 s). Không đánh dấu gì → *"Nothing marked for Trash. The
  other photos are favorites, edited or in albums."* (một bản còn lại: *"The other photo is a favorite, edited or in an
  album."*) — câu này chỉ khi **mọi** bản còn lại được A2 giữ; giữ một phần mà không đánh dấu gì → *"Nothing marked for
  Trash. Kept M that are favorites, edited or in albums."*; đánh dấu một phần → *"N marked for Trash. Kept M that are
  favorites, edited or in albums."* (M = 1: *"Kept 1 that is a favorite, edited or in an album."*). Ảnh chưa đọc được
  traits không tính vào M (không biết chắc là được bảo vệ); chỉ bỏ qua vì chúng → câu thứ hai *"ShotDex couldn't check
  whether the other photos are favorites or in albums."* (sau *"Nothing marked for Trash."* hoặc *"N marked for Trash."*);
  có cả hai thì câu A2 thắng (banner giữ hai dòng). Không bỏ qua gì → không ghi chú (viền đỏ đã nói đủ). Câu ở `DuplicateMarkOthersNote` (Domain). Board: tweak `note` trên
  `PH_/IP_/DI_/DC_/MAC_Duplicates`.
- Trong Compare: ←/→ đổi ảnh ở B · **K** / **⌫** Keep / Delete ảnh B · Esc đóng.
- ✅ Đã quyết (người dùng 2026-11-15, nhận đề xuất): phím **một chữ không modifier** (như Immich/Photos Mac) hay bắt buộc ⌘. Đề xuất một chữ (màn không có ô
  gõ chữ); mọi phím có trong bảng ⌘-giữ (nút SwiftUI ẩn + `.keyboardShortcut`, tên gọi theo việc làm: *Keep All in Group*, *Move Others to Trash*, *Mark Photo B for Deletion*…). Phím của danh sách tắt khi Compare, Choose frames hay một sheet đang mở. ↑/↓ đi theo thứ tự đọc (lưới nhiều cột không đi theo cột) — ghi nhận 2026-11-16. Chữ khác Immich (K/R thay A/D) vì
  *Keep*/*Remove* là chữ trên màn (§11).

### 14.9 Tiêu chí nghiệm thu (§14)

Fixture tự sinh như §13. Feature print không đo được trên simulator (§4a): AC-I1/I2 chứng minh bằng test với print giả lập
+ một lần chạy máy thật.

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-I1 | (§14.1) ảnh gốc 4032×3024 và bản **cắt 20%** của nó (3226×2419, tỷ lệ 4:3 → 4:3 cắt lệch tâm, dấu vân tay lệch 18 bit), print cách 0.22, cùng ngày, cùng máy | gom nhóm | hai ảnh một nhóm Similar | `FeaturePrintCandidatesTests.featurePrintNominatesACrop` (print giả lập) ✅; máy thật ⚠️ chưa có (simulator: print hằng) |
| AC-I2 | (§14.1) hai ảnh khác cảnh cùng ngày cùng máy, print cách 0.64, dấu vân tay lệch 30 bit | gom nhóm | không chung nhóm | `FeaturePrintCandidatesTests.featurePrintKeepsDifferentScenesApart` ✅ |
| AC-I3 | (§14.1) 3.000 ảnh trong 1 ngày, 1 máy; 52.000 ảnh rải 4 năm | đề cử bằng print | số cặp được so ≤ 3.000×2.999/2 + tổng các thùng khác (không có cặp nào khác ngày > 1); mỗi ảnh ≤ 64 ứng viên; RAM đỉnh của bước ≤ 60 MB | `FeaturePrintCandidatesTests.bucketsBoundThePairs` ✅ (thùng một giây, ≤ 60); Instruments trên máy thật ⚠️ chưa có |
| AC-I4 | (§14.2) hai ảnh byte giống hệt: `IMG_1234.HEIC` 14:02:11 và `photo.heic` không có ngày EXIF, cùng 4032×3024, cùng 2.481.337 byte | quét (gốc trên máy) | một nhóm **Exact**; vào Quick clean | `ContentChecksumTests.equalChecksumIsExactWhateverTheName`, `.streamsWithoutLoadingTheFile`, `.editedOrLivePhotosNeverJoinOnTheChecksum`, `PerceptualHashStoreTests.checksumFollowsTheModificationDate` ✅ |
| AC-I5 | (§14.2) như AC-I4 nhưng `photo.heic` chỉ có trên iCloud, máy tắt mạng | quét | không băm, không xin mạng; hai ảnh **không** Exact (tên và giờ khác); dòng *"1 photo only in iCloud — will check on Wi-Fi"* | ⚠️ chưa chứng minh được: `isNetworkAccessAllowed` theo chính sách quét (đọc code); cần máy thật bật Optimize Storage |
| AC-I6 | (§14.2) 55.000 ảnh, 40 cặp cùng hash + kích thước + dung lượng đúng byte | quét | đúng 80 ảnh được băm (không băm ảnh nào khác) | `ContentChecksumTests.onlyCandidatesAreHashed` ✅ |
| AC-I7 | (§14.3) đã Check một lần; thêm 2 bản sao của ảnh A vào thư viện | index chạy xong lô đó, rồi mở Duplicates | nhóm của A có 3 ảnh mà người dùng không chạm Check; vị trí thẻ không đổi; *"Checked just now"* | ✅ `DuplicateAutoCheckTests.newCopiesJoinWithoutATap`, `aBurstOfIndexRunsIsOneCheck` + e2e sim iPhone 17 26.5 2026-11-16 `duplicates-autocheck.json`: `simctl addmedia` 2 bản sao khi app tắt → mở Duplicates, không chạm: *Exact 5* → *Exact 6* trên màn đang mở, nhóm 5 ảnh, giờ Check đổi. Vị trí thẻ không đo |
| AC-I8 | (§14.3) chưa từng Check; thêm ảnh | index xong | không lượt kiểm nào chạy; màn vẫn *Not Checked Yet* | ✅ `DuplicateAutoCheckTests.neverRunsBeforeTheFirstCheck`, `idleBeforeTheFirstCheck`; sim iPhone 17 26.5 `duplicates-autocheck.json` → *Not Checked Yet* |
| AC-I9 | (§14.3) Low Power Mode bật | index xong một lô | không lượt tự kiểm nào chạy; tắt Low Power → lô kế chạy | ✅ `DuplicateAutoCheckTests.yieldsToLowPowerAndHeat`, `waitsWhileAToolIsOpen`, `anOpenEditorSkipsTheCheck` (policy; Low Power thật chưa bật trên máy) |
| AC-I10 | (§14.4) nhóm Exact: K 5.000.000 byte, 14 trường; C 4.990.000 byte (lệch 0.2%), 9 trường (WhatsApp) | mở thẻ | bản giữ là K, chip *More photo info*; đảo dung lượng (C lớn hơn 0.2%) → vẫn K | `DuplicateReviewTests.fullerInfoBreaksASizeTie`, `.sizeBandKeeperIgnoresMemberOrder`, `.moreInfoIsNotClaimedWhenAnEarlierTierDecided`, `PerceptualHashStoreTests.infoFieldCountCountsEachPhotoInfoColumnOnce` ✅ |
| AC-I11 | (§14.5) Similar: 10 nhóm, 6 nhóm đã chấm với khoảng cách ≥ 0.2, 2 nhóm hoà mọi tiêu chí, 2 nhóm có 1 bản favorite ngoài bản giữ | menu ⇅ › *Suggested Picks…* → *Select …* | mục menu ghi đúng số bản của 8 nhóm (6 + 2 nhóm A2 trừ bản favorite); 2 nhóm hoà không có trong sheet; sau khi chạm: các bản đó *Trash*, favorite vẫn *Keep*; chưa ảnh nào vào Recently Deleted | `SuggestedPicksTests.measuredWinDecides`, `.unmeasuredNeedsAClearFileRule`, `.itemsSkipTiesProtectedAndBursts` ✅; sim iPhone 17 26.5 2026-11-23 (`row13-v3-retake.json`, ảnh `build/intents-loop/row12/row13/iphone-v3/`): 4 nhóm Similar gieo thẳng vào DB sim (ảnh gradient `ea_*`, print thật tính trên Mac chép vào `duplicate_quality`, DB đã trả lại) → *Similar 4*, chip *Sharpest*/*Suggested*, bản sao *Soft*; menu ⇅ **không** có *Suggested Picks…* — đúng A2: mọi ảnh của thư viện sim (iPhone lẫn iPad) nằm trong một album người dùng nên không bản nào được chọn. Nửa *Select … → Trash* ⚠️ cần thư viện có bản sao ngoài album (không sửa album thư viện sim) |
| AC-I12 | (§14.6) thẻ 4 ảnh mới mở | nhìn thẻ, rồi chạm viên của ảnh 3 | 4 viên *Keep*; sau chạm ảnh 3 *Trash*, mờ 45%, thanh xoá *1 selected*; vùng chạm viên ≥ 44pt cao trong dump; chú thích D10 không chồng viên | route `duplicates-keep-trash.json` ✅ 2026-11-16 (iPhone 17 26.5, `-ShotDexFakeBursts`: Keep → Trash → Keep, *1 selected* + *Delete 1*, sheet Selected; ô < 76pt chỉ còn biểu tượng) |
| AC-I13 | (§14.7) A: 2026-03-01 14:02:11, 5.1 MB, 4032×3024, HEIC, có toạ độ, album "Client"; B: cùng ngày giờ, 1.2 MB, 1600×1200, JPEG, không toạ độ, không album | mở Compare | bảng có đúng 5 dòng: dung lượng · kích thước · định dạng · toạ độ · album; không có dòng ngày; không *Show more* | `PhotoDifferenceTests.onlyDifferingFieldsAreListed` ✅ + route `compare-what-differs.json` (iPhone 17 26.5) và `compare-what-differs-ipad.json` (iPad 13) ✅ 2026-11-16; nhóm Similar gieo 2026-11-23: *What differs · 1*, chỉ dòng Date (`row13-v3-retake.json`, `04-what-differs.png`); Duo trong ⚠️ chưa chụp — 2026-11-23 sim Duo 27.1 đang được phiên khác (Movik) dùng |
| AC-I14 | (§14.7) A và B khác nhau 8 trường | mở Compare → *Show 3 more* | lúc đầu 5 dòng + *Show 3 more*; sau chạm 8 dòng + *Show less* | `PhotoDifferenceTests.firstFiveThenShowMore` ✅ |
| AC-I15 | (§14.8) iPad 13 + bàn phím, danh sách 3 nhóm Similar | ↓ ↓ → **R** → **⌘⌫** | nhóm 2 có viền chọn; mọi bản trừ bản giữ đề xuất *Trash*; hộp xác nhận hệ thống hiện với đúng số đó; giữ ⌘ hiện bảng phím | route `duplicates-keyboard-ipad.json` ✅ 2026-11-16 (iPad 13 26.5: ↓ vòng chọn, R đánh dấu, K, Space mở Choose frames; ⌘⌫ là phím có sẵn của thanh xoá); 2026-11-23 `row13-keyboard-cmd-ipad.json` (iPad 13 26.5, 3 nhóm Similar gieo + burst, ảnh `build/intents-loop/row12/row13/ipad-kb-fixed/`): giữ ⌘ 3 s (`holdKeys`) — dump lúc giữ có đủ phím có tên *Next Group · Previous Group · Keep All in Group · Move Others to Trash · Open Group*; bảng ⌘ của hệ thống không vào ảnh chụp từ driver ⚠️ (cần mắt người trên iPad thật). **Lỗi tìm ra và đã sửa:** R trên nhóm mở ra ở dạng gập (*Keeping all 2*) đánh dấu một bản trong album — A2 không chặn vì thẻ chưa từng vẽ nên chưa đọc traits; `markOthers` giờ đọc traits trước (iPad: R → nhóm vẫn *Keeping all 2*, `03-r.png`) |
| AC-I16 | (§14.1, đường hỏng) đang đề cử bằng print trên 30.000 ảnh | chạm *Cancel* | dừng ≤ 0.5 s; print đã đọc được giữ; danh sách cũ không đổi | `DuplicateQualityPassTests.cancelWhileNominatingKeepsPrintsAndTheOldList` ✅ 2026-11-23 (120 ảnh → 2 thùng print 60; huỷ giữa lượt dừng < 0.5 s; print đã đọc còn, lượt sau chỉ đọc phần còn lại; nhóm cũ + giờ quét không đổi); 30.000 ảnh trên máy thật ⚠️ chưa đo |
| AC-I17 | (§14.8, row 13b) nhóm 3 ảnh: bản giữ, 1 bản favorite, 1 bản thường; và nhóm 2 ảnh mà bản còn lại nằm trong album | **R** trên từng nhóm | nhóm 1: bản thường *Trash* + banner *1 marked for Trash. Kept 1 that is a favorite, edited or in an album.*; nhóm 2: không gì đổi + banner *Nothing marked for Trash. The other photo is a favorite, edited or in an album.*; VoiceOver đọc đúng câu đó; Mac: cùng câu ở toast cửa sổ | `DuplicateReviewTests.markOthersNoteCountsWhatWasKept` ✅ (câu + số nhiều); ảnh banner/toast qua cờ DEBUG `-ShotDexDuplicatesBanner markedNone|markedSome|markedUnread` (+ `-ShotDexStickyBanner`); **R thật** trên sim iPhone 17 26.5 (nhóm Exact 2 ảnh, bản kia trong album) → *Nothing marked for Trash. The other photo is…* (`iphone-light/02-r-real.png`); ảnh `build/intents-loop/row13b/` iPhone sáng/tối, iPad 13 26.5, Mac sáng (Mac không có công tắc tối riêng) |
