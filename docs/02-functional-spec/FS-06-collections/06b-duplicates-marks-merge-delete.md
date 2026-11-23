# FS-06.06b — Duplicates: dấu xoá, xoá, thừa hưởng, màn rộng

`FS-06.06b` · `Features/Duplicates/DuplicatesModel.swift` · `DuplicateReviewSession` · `DuplicateReviewStore` · `DuplicatesScreen`
· cập nhật 2026-10-17 (v3)

**Một câu:** công sức chọn không mất kể cả khi app bị tắt, không nhóm nào bị xoá hết bản, người dùng thấy đúng những gì
sắp xoá, và ảnh được giữ nhận lại những gì bản bị xoá đang có. Phần đầu (quét, loại nhóm, chấm điểm, màn hình):
[FS-06.06](06-duplicates.md).

Board: `PH_Duplicates` · `PH_DuplicatesPinched` · `IP_*` · `DI_*` · `DC_*` (v3, 2026-10-17).

## 1. Dấu xoá

- **Dấu được lưu trên máy** (D12, thay D2 của v2 ngày 2026-10-04): sống qua Back, đổi tab, app ra nền **và app bị tắt**,
  tới khi người dùng xoá hoặc bỏ dấu. Cùng sống như vậy: nhóm Keep all, bản giữ người dùng chọn (Keep this / Keep just
  this one), nhóm đã thu gọn, Not duplicates. Bảng `duplicate_review` ([FS-06.06 §10](06-duplicates.md)); không ghi vào
  `photo_metadata`.
- Ảnh bị xoá ở nơi khác (app Photos) thì dấu của nó **tự rơi** khi PhotoKit báo, và không bao giờ được đếm hay xoá.
- Check Again (gom lại) **không cắt** dấu: dấu theo id ảnh, không theo nhóm.
- v3 không còn ba mức nên **một ảnh chỉ ở một nhóm**; thanh xoá đếm **mọi** dấu, ở mọi loại. Hàng lọc đang chọn chỉ đổi
  thẻ nào hiện, không đổi số trên nút. Viên kính ghi *"37 selected · 210 MB"* và chạm được (§3).
- **Đánh dấu được cả nhóm** (người dùng 2026-10-24, bỏ cổng "Keep at least one photo" của v2): ảnh Keep nhận dấu như
  mọi ảnh khác, kể cả khi nó là ảnh cuối chưa đánh dấu; Delete xoá cả nhóm, không chặn, không cảnh báo riêng (hộp thoại
  xoá của hệ thống là bước xác nhận). Nhóm đã đánh dấu hết vẫn đặt một ảnh vào ô lớn (đỏ, không nhãn Keep). Compare mở từ
  Duplicates cũng cho Delete/Reject ảnh cuối.
- **Ảnh được bảo vệ** (favorite, đã chỉnh, trong album người dùng tạo — [FS-06.06 §1](06-duplicates.md)): Remove the other N
  và Quick clean bỏ qua chúng; người dùng tự chạm vòng thì được đánh dấu như ảnh khác.

## 2. Thừa hưởng (thay Merge của v2)

v2 có ⋯ ▸ *Merge N Groups…* ghi favorite/toạ độ/ngày vào Photos **ngay** khi bấm, trước khi xoá. v3 bỏ mục đó: Quick clean
([FS-06.06 §7.2](06-duplicates.md)) thay phần "đánh dấu cả loạt", và việc thừa hưởng chuyển vào **chính lần xoá** (D11):

- Khi xoá, với mỗi nhóm có bản bị xoá, **bản giữ** của nhóm (bản không mang dấu đứng đầu theo thứ hạng) nhận:
  - **album**: được thêm vào mọi album người dùng tạo mà một bản bị xoá đang ở (album thông minh, album hệ thống, album
    chia sẻ: bỏ qua);
  - **favorite**: bật nếu một bản bị xoá là favorite;
  - **toạ độ**: nếu bản giữ không có và một bản bị xoá có;
  - **ngày chụp sớm nhất**: **chỉ ở Exact** (cùng khoảnh khắc thật; từ 2026-10-21 nhóm có bản nhỏ là Similar nên không còn kế thừa ngày); Similar / Burst không
    chép ngày.
  - **sao** (2026-11-15, theo Immich): sao **cao nhất** trong nhóm, nếu cao hơn sao của bản giữ. iOS 27+: ghi sao Photos
    ([FS-01.12](../FS-01-library/12-rating-and-flags.md)); iOS 17–26: ghi vào hàng chờ sao (`pending_photo_rating`) như khi
    người dùng tự chấm;
  - **caption** (2026-11-15, iOS 27+): các dòng caption của mọi bản, **giữ thứ tự, bỏ dòng trùng** (so sau khi cắt khoảng
    trắng), bản giữ đứng đầu ([FS-02.07](../FS-02-photo-detail/07-caption-and-keywords.md));
  - **keyword** (2026-11-15, iOS 27+): hợp mọi keyword, gộp trùng theo khoá gấp hoa-thường, giữ cách viết của bản giữ.
  - Dưới iOS 27 app không ghi được caption/keyword Photos: bỏ qua, **không** báo lỗi (người dùng không thấy chúng trong
    app ở bản iOS đó). ✅ Đã quyết (người dùng 2026-11-15): **không** ghi — câu hỏi cũ: có nên ghi một dòng *"Captions and keywords stay on the deleted copy"* ở viên kính thanh
    xoá khi bản bị xoá có caption/keyword và máy dưới iOS 27 không — app không đọc được chúng dưới 27 nên không biết
    chắc; đề xuất **không**.
  - **Không đổi**: ẩn (ảnh ẩn không bao giờ vào nhóm — fetch không lấy ảnh ẩn, nên câu hỏi "ẩn" của intent không phát sinh);
    luật toạ độ giữ nguyên ("bản giữ không có thì lấy") — **không** theo Immich ("chỉ khi mọi bản cùng toạ độ"), người dùng
    2026-11-15.
- Nhóm còn ≥ 2 bản không mang dấu: không có "bản giữ" duy nhất → không thừa hưởng gì (người dùng đang giữ nhiều khung).
- Thừa hưởng và xoá đi **trong cùng một khối thay đổi** của thư viện, sau **một** hộp xác nhận của hệ thống: người dùng huỷ
  → không có gì được ghi, không album nào đổi. Hỏng → không gì đổi, alert *"Couldn't delete N photos"* + lý do của lỗi
  đầu tiên, dấu được giữ.
  **Chưa đo** PhotoKit có huỷ cả khối khi người dùng bấm Don't Allow không. Nếu không nguyên tử: **xoá trước, thừa hưởng
  sau** khi xoá thành công (người dùng 2026-10-17) — huỷ xoá thì không gì đổi; thừa hưởng lỗi thì alert, ảnh đã xoá vẫn
  nằm trong Recently Deleted. **Build 2026-10-17:** không đo được trên simulator (hộp hệ thống chỉ cho trả lời, không cho nhìn khối thay đổi bên trong), nên code dùng thứ tự an toàn: **xoá trước, thừa hưởng sau** (`DuplicatesModel.delete(ids:)`). Đo trên máy thật vẫn còn mở.
- Quyền `.limited` mà bản giữ hoặc album nằm ngoài tập đã chọn: nhóm đó **không** thừa hưởng phần không ghi được, phần
  còn lại vẫn chạy; sau khi xoá, thông báo thêm dòng *"Albums couldn't be updated for 2 photos"*.

## 3. Xoá (D11)

- **Thanh dưới nổi** (giữ hình học v2: viên kính + viên đỏ cao 48, tab bar ẩn khi có dấu):
  - viên kính dòng 1 *"37 selected · 210 MB ›"*, dòng 2 khi có: *"2 are in albums · kept photo joins them"*, ngược lại
    *"Recently Deleted keeps them 30 days"*;
  - viên đỏ *"Delete 37"* (VoiceOver: "Delete 37 photos").
- **Chạm viên kính** → sheet *"37 Selected"*: lưới ảnh sắp xoá nhóm theo nhóm, mỗi ảnh có vòng để bỏ dấu; đầu mỗi nhóm
  là bản giữ nhỏ + *"keeps 1"*. Chân sheet **Delete 37** (cùng hành động với viên đỏ). Số trên viên đỏ, trong sheet và
  trong hộp xác nhận của hệ thống **luôn bằng nhau** (người dùng app khác than đúng chỗ này).
- Chạm Delete → hộp xác nhận của hệ thống; huỷ → **giữ dấu**, không gì đổi.
- Xong:
  - thông báo nổi ở đáy 5 s (thay thanh xoá): *"37 photos moved to Recently Deleted"* / *"210 MB freed · kept for 30
    days"* + nút **Open Photos** (mở app Photos); rung `.success`;
  - nhóm cập nhật tại chỗ, nhóm còn một ảnh biến mất, dòng của ảnh đã xoá khỏi cache và `duplicate_review`;
  - **không có Undo**: app bên thứ ba không khôi phục được từ Recently Deleted; thông báo nói ảnh nằm đâu thay vì hứa.
- **Hết nhóm** ở một loại: hàng lọc cập nhật; hết mọi nhóm → *"All reviewed · 1.4 GB freed today"* + gợi ý loại
  còn nhóm (nếu có).

## 4. Màn rộng và Duo

- Danh sách: regular width giữ v2 — cột co giãn tối thiểu 400pt, khe 16, xếp gạch (Z2): iPad ngang 3 cột 437pt, dọc 2 cột
  492pt, Duo trong (835 sau rail) 2 cột ~410pt. Compact (iPhone, Duo ngoài): một cột.
- **Quick clean** (FS-06.06 §7.2): không còn dải (bỏ 2026-11-16); mục trong menu ⇅ trên mọi thiết bị.
- Hàng lọc: regular width hiện đủ các viên không cuộn; compact cuộn ngang.
- Thanh dưới: regular là cụm giữa màn; compact trải hết bề ngang nội dung.
- Sheet *Selected*: regular là form sheet 720pt; compact là sheet `large`.
- **Duo màn ngoài** (466×678, rail 84 bên phải): **đủ chức năng như iPhone** (người dùng 2026-10-17) — danh sách,
  thẻ, viewer nhóm, màn chọn khung (FS-06.06 §8). Bề ngang nội dung 350pt (16 mỗi bên trong 382).

## 5. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-M1 | (D12) 6 ảnh mang dấu trong 4 nhóm | tắt hẳn app (kill), mở lại Duplicates | vẫn 6 ô mang dấu; thanh dưới *6 selected* + *Delete 6* | `DuplicateReviewStoreTests.marksSurviveRelaunch` ✅ + route `duplicates-v3-persist.json` ✅ (50 dấu còn sau khi app bị tắt và mở lại, iPhone 17 26.5) |
| AC-M2 | (D12) như AC-M1, 1 trong 6 ảnh bị xoá bằng app Photos | quay lại Duplicates | *5 selected* + *Delete 5*; MB không tính ảnh đã mất; dòng của ảnh đó không còn trong `duplicate_review` | `DuplicateReviewStoreTests.deletedPhotoDropsItsMark` ✅ |
| AC-M3 | (D12) Keep all trên nhóm A, bản giữ người dùng chọn ở nhóm B | kill app, mở lại | A vẫn thu gọn *Keeping all 2*; B vẫn có bản giữ người dùng chọn | `DuplicateReviewStoreTests.keepAllAndKeeperOverrideSurviveRelaunch` ✅ |
| AC-M4 | nhóm 2 ảnh, ảnh copy đã đánh dấu | chạm vòng của ảnh Keep | ảnh Keep mang dấu; nút thành *Delete 2*; bấm Delete thì hộp thoại hệ thống hiện, không có cảnh báo "Would Lose Every Photo" | `DuplicateReviewStoreTests.everyPhotoOfAGroupCanBeMarked`; `ShotDexUITests/scripts/duplicates-mark-keeper.json` |
| AC-M5 | (D4) dấu: 3 ở Exact, 2 ở Similar | hàng lọc chọn Similar | thanh dưới vẫn *5 selected* + *Delete 5* (đếm mọi dấu) | ⚠️ chưa có |
| AC-M6 | **Bỏ 2026-10-21** (thẻ không còn nút *Remove the other N*; dấu bảo vệ A2 vẫn áp cho Quick clean — xem AC-S*). (A2) nhóm 4 ảnh: K bản giữ, C1 favorite, C2 trong album "Client", C3 thường | chạm *Remove the other …* | nút ghi *Remove the other 1*; chỉ C3 mang dấu; dưới thẻ *2 kept: favorite, in album* | `DuplicateReviewTests.removeOtherSkipsProtected` ✅ |
| AC-D1 | (D11) 37 ảnh mang dấu, 2 trong album "Client" | nhìn thanh dưới | *37 selected · 210 MB ›* / *2 are in albums · kept photo joins them* / *Delete 37* | route `duplicates-v3-selected.json` ✅ (*50 selected · 342.2 MB ›* / *Delete 50*; dòng album chưa có dữ liệu sim) |
| AC-D2 | (D11) như AC-D1 | chạm viên kính, bỏ dấu 2 ảnh trong sheet | sheet và viên đỏ cùng ghi *Delete 35*; đóng sheet → thẻ của 2 ảnh đó không còn dấu | route `duplicates-v3-selected.json` ✅ mở sheet *50 Selected* + *Delete 50*; bỏ dấu trong sheet ⚠️ chưa chụp |
| AC-D3 | (D11) như AC-D2 | *Delete 35* → xác nhận hệ thống | hộp hệ thống nói 35 ảnh; đúng 35 ảnh vào Recently Deleted; thông báo *35 photos moved to Recently Deleted* + MB + *Open Photos* trong ≥ 4 s; rung success | route `duplicates-v3-delete.json` ✅ (*Delete 1* → Delete → *1 photo moved to Recently Deleted* / *116.3 MB freed · kept for 30 days* + *Open Photos*, nhóm 9→8); rung success theo code |
| AC-D4 | (D11) như AC-D1 | *Delete 37* → Don't Allow | 37 ảnh vẫn mang dấu; không album nào đổi; không thông báo | route `duplicates-v3-delete.json` ✅ (Don’t Allow → *1 selected*, ảnh vẫn mang dấu) |
| AC-D5 | (D11) nhóm Exact {K không favorite, không album; C favorite, trong album "Client", có toạ độ, ngày sớm hơn} | đánh dấu C, Delete, xác nhận | K favorite, trong "Client", có toạ độ của C, ngày của C; C trong Recently Deleted | `DuplicateInheritanceTests.copiesKeeperTakesAlbumFavoriteAndDate` ✅ (kế hoạch); ghi Photos trên sim với album tự tạo ⚠️ chưa có |
| AC-D6 | (D11) nhóm Similar cùng dữ liệu như AC-D5 | như AC-D5 | K favorite, trong "Client", có toạ độ; **ngày của K không đổi** | `DuplicateInheritanceTests.lookAlikeKeeperKeepsItsDate` ✅ (kế hoạch); sim ⚠️ chưa có |
| AC-D7 | (D11) quyền `.limited`, album "Client" ngoài tập đã chọn | như AC-D5 | C vào Recently Deleted; K không vào "Client"; thông báo thêm *Albums couldn't be updated for 1 photo* | code: album không lấy được → *Albums couldn't be updated for N photos*; sim `.limited` ⚠️ chưa có |
| AC-D8 | (D11) xoá hết nhóm của mọi loại | xoá xong | *All reviewed · X freed today* | code (*All reviewed · X freed today* + viên loại còn nhóm); sim ⚠️ chưa có (phải xoá hết nhóm) |
| AC-W1 | (Z2, giữ v2) 6 nhóm, 2 dấu; iOS 26.5 và 18.6 | mở danh sách trên iPad 1376×1032, 1032×1376, Duo trong 951×669 | 3 cột 437pt / 2 cột 492pt / 2 cột ~410pt (±1pt); thanh dưới cụm giữa; tab bar ẩn (cả pre-26) | iPad 13 dọc: cột 492pt ✅ (route `duplicates-v3-frames-ipad.json`); ngang 437pt, Duo trong, iOS 18.6 ⚠️ chưa đo |
| AC-W2 | **Bỏ 2026-11-16** (dải Quick clean bỏ; thay bằng mục menu ⇅, FS-06.06 AC-S1) | — | — | — |
| AC-W3 | (người dùng 2026-10-17) Duo màn ngoài 466×678 | đi hết danh sách → thẻ → màn chọn khung → xoá | mọi nút nằm trong 382pt bên trái rail; vùng chạm ≥ 44pt; không nút nào trong 40pt quanh góc bo trên | ⚠️ chưa có — `DC_Duplicates*`, `Tools/sim-shot … cover` |
| AC-D9 | (2026-11-15) nhóm Exact {K sao 2; C1 sao 5; C2 sao 0}; iOS 27 | đánh dấu C1, C2, Delete, xác nhận | K sao 5 trong Photos | `DuplicateRatingInheritanceTests.keeperTakesTheHighestRating`, `.ratingGoesToPhotosOnIOS27` (writer giả) ✅; ghi Photos thật trên sim iOS 27 ⚠️ chưa có |
| AC-D10 | như AC-D9, iOS 18.6 | như AC-D9 | `pending_photo_rating` của K = 5; không lỗi | `DuplicateRatingInheritanceTests.belowIOS27RatingGoesToThePendingQueue` ✅ |
| AC-D11 | (iOS 27) K caption *"Hội An\nfilm"*; C caption *"film\nKodak Gold"*; K keyword *Travel*; C keyword *travel*, *Kodak* | đánh dấu C, Delete, xác nhận | K caption *"Hội An\nfilm\nKodak Gold"*; keyword *Travel*, *Kodak* (không *travel* thứ hai) | `DuplicateCaptionKeywordInheritanceTests.captionLinesAndKeywordsAreMerged` ✅; ghi Photos thật trên sim iOS 27 ⚠️ chưa có |
| AC-D12 | (iOS 27) như AC-D11, ghi caption bị Photos từ chối | xoá xong | C trong Recently Deleted; thông báo sau xoá thêm dòng *"1 kept photo couldn't take its copies' rating, caption or keywords"* (2026-11-15: dòng trong banner xoá, không alert riêng — banner xoá vốn đã nói điều tương tự cho album); album/favorite/sao đã ghi vẫn giữ | `DuplicateCaptionKeywordInheritanceTests.failedOrRefusedWritesAreCounted`, `DuplicateRatingInheritanceTests.failedWriteIsCountedForTheBanner` ✅; ảnh banner ✅ 2026-11-23 (row 13b) qua cờ DEBUG `-ShotDexDuplicatesBanner keptDetails` (+ `-ShotDexStickyBanner`; dựng đúng banner bằng `showDeletedBanner`, không xoá ảnh): iPhone 17 26.5 sáng/tối, iPad 13 26.5, Mac (dòng chân) — `build/intents-loop/row13b/`. Ảnh đầu tiên lộ lỗi: banner 5 dòng cạnh *Open Photos* bị cắt ở dòng 4 (*"1 kept photo couldn't take its…"*) → `ActionToast` giới hạn 6 dòng (không giới hạn ở cỡ chữ trợ năng), nền bo 22 thay viên thuốc. Lần từ chối ghi thật của Photos iOS 27 vẫn ⚠️ máy thật |
