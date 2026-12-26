# FS-02.04 — Hành động và phụ trợ

`FS-02.04` · `Features/Library/SlideshowScreen.swift` · `LivePhotoPlayerView` · `PanoramaScreen`
· `VideoTrimScreen` · cập nhật 2026-12-26

**Một câu:** mọi thứ làm được với tấm ảnh đang xem — menu ⋯, và bốn màn phụ.

## 1. Quy tắc

- **App không tự dựng hộp thoại xác nhận xoá** — hệ thống hiện hộp thoại đó, và app bên thứ ba không ẩn hay
  dời được nó.
- Cùng một hành động phải **đọc giống nhau ở mọi nơi** (Resize ở viewer = Resize ở chế độ chọn).
- Gesture nào tranh nhau thì **tách màn**, đừng chồng chế độ.
- **Mọi sheet mở từ viewer có nút đóng nhìn thấy** (Q1): Photo Info, danh sách khung Burst, các sheet sửa ngày /
  vị trí / thêm vào album. Sheet chỉ-đọc dùng **Done** bên phải thanh tiêu đề; sheet nhập liệu giữ Cancel trái.
- **Không lỗi nào im lặng** (Q2): thao tác ghi lên thư viện mà hỏng thì có cảnh báo; người dùng tự huỷ thì
  không có gì.

## 2. Menu ⋯

| Nhóm | Mục |
|---|---|
| 1 | Add to Album · Duplicate · Copy · **Select Text or Subject** |
| 2 | Adjust Date & Time · Adjust Location · **Show on Map** (chỉ khi có toạ độ) |
| 3 | Hide |

- Video ẩn Copy và Select Text; ảnh Live có thêm **Save as Video**; ảnh panorama có **View Panorama**; video
  có **Trim**; ảnh burst mà app thấy ≥ 2 khung có **Select Frames…** ([05](05-burst-selection.md)) — mục duy
  nhất cho burst, không có mục chỉ-xem-khung riêng.
- **Show in All Photos** hiện khi ảnh **không** mở từ Library (album, chuyến đi, memory, kết quả tìm): đóng
  viewer, về tab Library, mở lại đúng ảnh đó giữa toàn thư viện — đi chung đường với Handoff.
- **Revert to Original…** (đỏ, ngay dưới Rotate) chỉ hiện khi ảnh hoặc video **đã có chỉnh sửa** — §9b.
- **Resize** (trước gọi là Compress) đã rời thanh đáy vào menu này; màn đích không đổi.
- **Hide hỏi trước** — từ iOS 16 hệ thống lấy album ảnh ẩn khỏi mọi app trừ Photos, nên app ghi được cờ mà
  không bao giờ thấy lại ảnh để bỏ ẩn ([BD-04](../../01-basic-design/BD-04-design-language.md)). Ẩn xong thì
  toast 4 giây chỉ chỗ tìm lại, cùng chữ với lưới ([FS-01.06](../FS-01-library/06-multi-select.md) §6, D5).

## 3. Xoá, chia sẻ, favorite

- **Delete** gọi đường xoá của hệ thống → hộp thoại xác nhận. Huỷ thì không đổi gì: **không cảnh báo, không
  toast**, viewer đứng ở cùng ảnh. Xoá xong danh sách bị
  cắt nên pager **dựng lại trang hiện tại** ở cùng vị trí đã kẹp — hiện ảnh kế tiếp kiểu Photos; hết ảnh thì
  đóng viewer.
- **Share**: như Photos ([06](06-icloud-originals.md) §9) — share sheet mở ngay, mỗi mục là nguồn dữ liệu lười;
  chọn đích rồi mới tải bản gốc (nếu chỉ có trên iCloud) và ghi lại metadata trong modal giữa màn có tiến độ +
  Cancel. Video chia sẻ file. Không còn cảnh báo "Unable to Share" (2026-10-02).
  Luật gỡ vị trí: [NF-03](../../04-non-functional-design/NF-03-privacy-and-security.md).
- **Favorite** ghi thẳng lên thư viện ảnh — hệ thống là nguồn thật. Tim chỉ đổi khi hệ thống báo ghi xong.
- **Hỏng** (Q2) — favorite hay xoá bị hệ thống từ chối (quyền, iCloud, lỗi ghi): cảnh báo **"Couldn't Update
  Photos"** kèm lý do của hệ thống, hai nút **OK** và **Try Again**, cùng cảnh báo với lưới ([FS-01.06](../FS-01-library/06-multi-select.md)
  §6). Tim giữ trạng thái cũ, ảnh vẫn ở trang đó. Cảnh báo do bộ điều phối của viewer trình bày, nên hiện
  được trên lớp phủ toàn màn.
- **Try Again** (K12) chạy lại **đúng thao tác vừa hỏng**, trên đúng ảnh đó và cùng giá trị (tim bật thì vẫn
  bật). Hỏng nữa thì cảnh báo hiện lại; OK đóng cảnh báo, không đổi gì. Xoá chạy lại thì hệ thống hỏi xác nhận lại.

## 4. Giữ tay để xem bản gốc

Ảnh **đã chỉnh**: giữ tay lên ảnh hiện lại **bản gốc** + nhãn "Original" ở **đáy giữa**; nhả tay là về bản
đã chỉnh.

- Cử chỉ giữ phải là **của UIKit, không phải của SwiftUI** — nội dung nằm trong một scroll view nên cử chỉ
  SwiftUI phủ lên **không bao giờ bắn**. Nó chạy **song song** với pinch và kéo, nếu không thì ảnh đã chỉnh
  mất khả năng phóng.
- Nhãn đặt ở đáy giữa chứ không trên đỉnh: trang ảnh vẽ tràn viền còn đỉnh màn là của nút đóng và bảng thông
  tin — đặt trên đó là nằm **sau lưng** chúng.
- Ảnh gốc phải lấy bằng đường **đọc dữ liệu file gốc**; đường "xin ảnh bản gốc" của hệ thống trả về **đúng
  bản đã chỉnh**. Giải mã thẳng xuống cỡ màn hình — giải mã cả một file 48MP cho một phép so sánh giữ một
  giây là phí bộ nhớ.
- Phát hiện ảnh đã chỉnh bằng cách xem nó có phần dữ liệu chỉnh sửa hay không (hệ thống không có cờ nào).
  Chỉ chạy cho **một** ảnh đang xem, ngoài luồng chính — cũng là lý do lưới **không** có nhãn "đã chỉnh".
- **Live Text bật thì tắt cử chỉ này** — giữ tay lúc đó là thao tác nhấc chủ thể ra khỏi nền.

## 5. Live Text và tách chủ thể

Một lần phân tích cho **cả hai**: chọn/copy/dịch chữ, và giữ tay lên chủ thể để nhấc ra khỏi nền.

- **Mặc định tắt**, bật từ menu ⋯, tự tắt khi lật trang. Hai lý do không bật sẵn: phân tích phải giải mã và
  quét ảnh; và khi bật thì nó tranh cử chỉ với việc lật trang lẫn việc phóng.
- Cờ đi theo **trang đang hiển thị**, nên trang nạp trước không chạy phân tích. Máy không hỗ trợ thì không
  cài gì.

## 6. Live Photo

- Nhãn **LIVE** ở **góc dưới-trái** vùng ảnh (không phải trên-trái như Photos — viewer đã chiếm góc đó);
  chạm để phát một lượt.
- Lớp phát Live Photo **phủ lên** ảnh tĩnh chứ không thay thế: nó không có cơ chế phóng riêng, và cử chỉ
  giữ-để-phát của nó tranh với việc lật trang. Lớp phủ sống đúng một lượt phát rồi tự gỡ.
- Phần chuyển động **chỉ tải khi bấm**, vì pager nạp trước cả trang bên cạnh.
- **Save as Video** ghi đoạn chuyển động ra file tạm rồi nhập vào thư viện thành video mới; ảnh tĩnh giữ nguyên.

## 7. Slideshow

Mở từ menu ⋯ (mờ khi nguồn < 2 ảnh), toàn màn nền đen.

- Chuyển ảnh bằng mờ chồng 0,6 giây (tắt khi bật giảm chuyển động); điều khiển tự ẩn sau 3 giây.
- Đóng · chọn **2/3/5/8/12 giây mỗi ảnh** (nhớ lại lần sau) · Trước/Tạm dừng/Sau · dòng "N of M".
- **Bỏ qua video** — slideshow dừng lại phát clip là tính năng khác, và Video Studio đã lo phần đó. Cố ý
  không có chủ đề hay nhạc: phần dựng phim thật là Video Studio, đây chỉ là bản "xem lướt".
- **Phím** (row 28h, FS-26 §5): ← → đổi ảnh, Space dừng/chạy, Esc kết thúc — cả toàn màn lẫn bàn trình chiếu
  (`SlideshowCommand`, Domain `ExternalDisplay/ExternalSlideshow.swift`); `B` chỉ khi có màn ngoài.
- **Có màn ngoài** (FS-26 §5–§6, row 28h): slideshow chạy trên màn ngoài, máy thành **bàn trình chiếu** (ảnh đang chiếu,
  ảnh kế, `3 of 20`, giây/ảnh, Show Info, Blank Display, Trước/Dừng/Sau); rút cáp → dừng ở ảnh đang chiếu, về toàn màn
  như trên, toast `External Display Disconnected`. Slideshow mở từ Hidden không bao giờ lên màn ngoài.
- Ảnh chỉ nhận **bản cuối cùng**, không nhận bản xem trước — cờ của hệ thống trả lời "bản này còn thô", chứ
  không phải "đây là bản cuối"; đọc nhầm một lần là vòng quay treo vĩnh viễn với ảnh đã cache.

## 8. Panorama

⋯ → **View Panorama** mở một màn riêng, nền đen. "Ảnh panorama" ở đây là **một định nghĩa dùng chung
cho cả app**: ảnh mang cờ panorama của hệ thống (Pano của Camera) **hoặc** ảnh ShotDex ghép ra, nhận
qua thẻ XMP của nó ([FS-14 §7](../FS-14-panorama/01-screen-and-flow.md)). Không theo tỉ lệ khung: ảnh
crop 21:9 không phải panorama.

- Ảnh **cao bằng màn hình**, bề ngang chạy ra ngoài hai mép, cuộn ngang. Viewer thường fit cả khung nên ảnh
  9000×1200 thành một dải cao vài trăm pixel — vứt đi đúng lý do người ta chụp panorama.
- **Màn riêng chứ không phải một chế độ trong viewer**: đã cao bằng màn thì kéo ngang phải là cuộn ảnh, mà
  trong viewer kéo ngang là lật ảnh. Hai cái phải nhường nhau một, tách màn là cách nói thẳng cái nào nhường.
- Mở ra **đứng giữa** ảnh. Nút **play** quét từ trái sang phải, ~4 giây một màn hình — đủ chậm để đọc là
  *nhìn* chứ không phải cuộn. Chạm tay là dừng ngay, và dừng ở **chỗ hoạt ảnh đang thật sự hiện**, không
  phải ở đích nó đang nhắm tới.
- Ảnh tải ở **độ phân giải tối đa** — xem một dải ở chiều cao thật thì bản vừa màn hình đã vứt chi tiết mất rồi.

## 9. Cắt video

⋯ → **Trim** mở một màn riêng, tier D: nền đen, hàng trên `Cancel` / `Trim` / `Save`.

- **Esc = Cancel** (Z5): đóng màn, video giữ nguyên, dải đã kéo bị bỏ không hỏi. Đang lưu (màn khoá, vòng
  *Saving…*) thì Esc và Cancel không làm gì cho tới khi hệ thống trả lời.

- Panel đáy: dải 10 khung xem trước (dung sai ±0,5 giây vì dải này chỉ là **bản đồ thô**), hai tay nắm
  amber, vùng bỏ đi tối 60%, playhead trắng, nhãn `bắt đầu – kết thúc · độ dài`, nút Play (phát **đúng dải
  đang chọn**) và Reset.
- **Một cử chỉ kéo cho cả dải**, không phải mỗi tay nắm một cái — một thanh 16pt đặt bằng độ lệch **không
  nhận được chạm nào**. Chạm xuống chọn tay nắm **gần hơn** và giữ lựa chọn đó tới hết cú kéo, nếu không kéo
  điểm đầu vượt điểm cuối là cử chỉ nhảy sang tay kia giữa chừng. Cắt chạy theo **độ dịch của ngón**, không
  theo vị trí tuyệt đối, nếu không dải sẽ nhảy ngay lúc chạm.
- Ghi **đè lên chính video đó**, kèm dữ liệu chỉnh sửa mang định danh của app — nên Photos vẫn **Revert** về
  bản gốc được, và đó là thứ cho phép ghi đè thay vì đẻ ra bản sao. App **nhận lại chính adjustment của
  mình** nên cắt lần hai là cắt tiếp.
- Xuất ở chế độ **giữ nguyên luồng** + khoảng thời gian: giữ nguyên codec, bitrate, HDR. Nén lại một bản
  ProRes hay Dolby Vision xuống H.264 chỉ để bỏ hai giây là phá hoại ngầm.
- Phần toán (kẹp hai tay nắm, tối thiểu **0,3 giây**, mốc khung xem trước) là hàm thuần, có test.

## 9b. Revert to Original

⋯ → **Revert to Original…** bỏ mọi chỉnh sửa của đúng ảnh hay video đang xem. iPad còn có ở thanh menu:
Edit › Revert to Original… (viewer trả lời khi mở trong khung). Miễn phí (FS-27 §3.1). Code: `PhotoReverter`.

| Nằm ở đâu | Coi là "đã chỉnh" khi | Revert làm gì |
|---|---|---|
| Photos (ảnh, video đã Trim) | hệ thống có dữ liệu chỉnh sửa, kể cả sửa trong app Photos | hệ thống đưa về bản gốc |
| Thư mục, ổ, server | có recipe khác identity; recipe không đọc được cũng tính là có | xoá recipe rồi ghi lại sidecar `.xmp`, để lần đọc thư mục sau không mang bản sửa về. App khác vừa ghi sidecar đó: nhận sao, từ khoá, không nhận lại bản sửa |
| Cả hai | một trong hai | bỏ cả hai, Photos trước |

- **Hỏi trước** bằng cảnh báo "Revert to Original?" (Cancel · Revert đỏ): không hoàn tác được. Lời khác nhau cho ảnh
  Photos, video (nhắc tới đoạn đã cắt) và ảnh file (file chưa từng bị đổi).
- Xong: viewer dựng lại trang bằng bản gốc, ô trong lưới phía sau xin lại hình, toast "Reverted to original", hàng menu biến mất.
- **Hỏng không im lặng**: cảnh báo "Couldn't Revert to Original" + lý do + OK + Try Again; ảnh giữ nguyên. Người dùng
  từ chối hộp thoại của hệ thống thì không báo gì.
- Lượt xoay còn đang ghi thì Revert đợi xong rồi mới chạy, và hai hàng Rotate mờ trong lúc đang xoay hoặc đang Revert.
- Bản dựng Debug: `-ShotDexFailRevert` giả lỗi của Photos để chụp cảnh báo.

## 9c. Rotate

⋯ → **Rotate Clockwise / Counterclockwise** quay một phần tư vòng **bản sửa** của ảnh, không đụng file gốc. Ghi ở đâu:
[FS-21.01b §5](../FS-21-ipad-mac-style/01b-windows-and-access.md). Mac dùng chung phép quay và chung câu báo
([FS-18.01b §2](../FS-18-mac-app/01b-menus-shortcuts-and-drag.md)). Code: `PhotoRotation`, `PhotoRotator`.

- **Mọi lớp quay cùng ảnh**: chữ, hình, mũi tên, ảnh dán, kính lúp, nét vẽ giữ nguyên chỗ trên ảnh, đủ bốn lần quay là như
  cũ. Chữ giữ nguyên chỗ xuống dòng: bề rộng khung chữ tính theo cạnh ảnh mà dòng chữ chạy dọc theo (lớp nghiêng 45–135°
  tính theo chiều cao). Bóng đổ của chữ vẫn đổ xuống dưới.
- Ảnh đã lật ngang vẫn quay đúng chiều người dùng bấm.
- Chữ có trường (`{camera}`…): hình lưu ra có giá trị thật, bản sửa lưu lại vẫn giữ trường.
- **Không ghi đè bản sửa không đọc được**: recipe hỏng, của phiên bản sau, hoặc chỉ một lớp không đọc được, thì để nguyên từng byte, và ảnh sửa bằng app khác
  cũng vậy. Một câu báo cho cả lượt, ưu tiên: không đọc được ("…Revert to Original first.") → sửa ở app khác → ghi hỏng
  ("Try again.") → video bị bỏ qua.
- Ảnh trong Photos: xong là trang đang xem, dải ảnh nhỏ và ô lưới vẽ lại ngay, kể cả khi mở từ Search hay album.
- Resize lấy đúng hình đang thấy, đã quay và mang mọi bản sửa ([FS-03.07 §1](../FS-03-photo-editor/07-resize-and-compression.md)).
- Ảnh có bản trong thư mục hay server: vẽ quay theo §9d.
- Chưa quay theo: vùng mask, điểm Heal và Red Eye của bản sửa làm trong editor cũ.

## 9d. Ảnh có bản sửa nằm trong ShotDex

Ảnh trong thư mục hay trên server, kể cả ảnh **cũng** có trong Photos, giữ chiều quay trong recipe; Photos không biết. Nên
app tự quay hình mỗi khi đưa ra (`PhotoTurns` đọc một lần lúc mở app và sau mỗi lần đọc nguồn; Mac dùng chung). Chỉ phần
**quay 90°** được áp: màu, crop và các lớp của recipe chưa vẽ ở đây.

- **Trên màn hình:** ô lưới (cả lưới giữ tỉ lệ), List, viewer, dải ảnh nhỏ, bìa album, Duplicates, Burst, Slideshow, màn ngoài.
  Rotate, Undo và Revert vẽ lại ngay.
- **Share, kéo thả:** JPEG, HEIC, PNG, TIFF chỉ đổi thẻ hướng, không nén lại, metadata theo mức đang chọn; ảnh chỉ có trong thư mục
  thì giữ hết metadata, như khi chưa xoay. RAW không mang được chiều quay nên đi thành **JPEG** cỡ đầy đủ. Ảnh không quay
  được, hoặc file không tới được (ổ đã rút, server), bị báo tên và không gửi. File gốc không đổi.
- **Export to Files:** [FS-03.07b](../FS-03-photo-editor/07b-export-to-files.md) §3. Ảnh **chỉ** có trong thư mục không có
  Export…; đường ra là Share → Save to Files.
- **Resize:** bản copy và preview đã quay, chồng lên bản sửa Photos đang giữ nếu có. Ảnh **chỉ** có trong thư mục không có Resize trên iOS.
- Chưa quay theo (ảnh có ở cả hai nơi): Copy, Print, Duplicate, Collage, Panorama, ghép phơi sáng.

## 10. Tiêu chí nghiệm thu

Board: `PH_Viewer`, `IP_Viewer`, `DI_Viewer`, `DC_Viewer` (cảnh báo, toast Hide); `*_VideoTrim` không đổi.
Các luật khác của file chưa có AC — xem [README — Việc còn nợ](../../README.md#6-việc-còn-nợ).

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | (Q2) iPhone 402×874, ảnh chưa favorite, lệnh ghi favorite trả lỗi (giả lập) | bấm tim | trong ≤ 1 s có cảnh báo "Couldn't Update Photos" + lý do + OK + Try Again; tim vẫn rỗng; OK đóng cảnh báo, viewer ở cùng ảnh | ⚠️ chưa có |
| AC-2 | (Q2) ảnh 12 của 50 | bấm Delete, rồi Cancel trong hộp thoại hệ thống | 0 cảnh báo, 0 toast; viewer vẫn ở ảnh 12; nguồn vẫn 50 ảnh | ⚠️ chưa có |
| AC-3 | (Q2) ảnh 12 của 50, lệnh xoá trả lỗi (giả lập) | bấm Delete | cảnh báo "Couldn't Update Photos" có OK + Try Again; ảnh 12 vẫn hiện; nguồn vẫn 50 ảnh | ⚠️ chưa có |
| AC-4 | (Q2) quyền `.limited`, ảnh đã chia sẻ, lệnh ghi favorite bị từ chối | bấm tim | cảnh báo như AC-1, không đổi gì trên lưới phía sau | ⚠️ chưa có |
| AC-5 | (Q2) như AC-1 trên iPhone 16 iOS 18.6 và Duo ngoài 466×678 | bấm tim | cảnh báo hiện trên viewer, nút OK và Try Again nằm trọn bên trái rail 84pt | ⚠️ chưa có |
| AC-6 | (D5) viewer ở một ảnh | ⋯ → Hide → xác nhận | toast "1 photo hidden · Find it in Photos > Hidden" hiện 4 s ± 0,2 s, không có nút Undo | ⚠️ chưa có |
| AC-7 | (Q1) ảnh burst, danh sách khung Burst đang mở trên iPhone và Duo ngoài | bấm Done | Done thấy ở phải thanh tiêu đề trước khi bấm, nằm ngoài rail; sheet đóng, viewer ở cùng ảnh | ⚠️ chưa có |
| AC-8 | (Z5) iPad có bàn phím, Trim video 20 s, dải đã kéo về 2,0–8,0 s | bấm Esc | màn đóng; video vẫn dài 20 s | ⚠️ chưa có |
| AC-9 | (Z5) Trim đang lưu (vòng *Saving…*) | bấm Esc | màn không đóng; lưu chạy tới xong rồi màn tự đóng | ⚠️ chưa có |
| AC-10 | (K12) như AC-1, lỗi giả lập chỉ ở lần ghi đầu | bấm Try Again | lệnh favorite chạy lại đúng 1 lần cho đúng ảnh đó; tim đầy; không còn cảnh báo | ⚠️ chưa có |
| AC-11 | (K12) như AC-3, lỗi giả lập ở mọi lần ghi | bấm Try Again | hộp xác nhận xoá của hệ thống hiện lại; xác nhận thì cảnh báo hiện lại; ảnh 12 vẫn hiện | ⚠️ chưa có |
| AC-12 | ảnh chưa sửa, rồi chính ảnh đó sau Rotate; ảnh file có recipe identity | mở ⋯ (iPad: thêm menu Edit) | chưa sửa hoặc identity: không có Revert to Original…; đã sửa: có, màu đỏ | ✅ `PhotoReverterTests.onlyAnEditCountsAsEdited`, `CommandCatalogTests.viewerOffersRevertToOriginal`; iPhone 26.5 (2026-12-26) `build/a2/photo1.png`.iPad 26.5 `build/a2/s8.png` (⋯), `build/a2/s10.png` (menu Edit: bật khi đã sửa, mờ sau khi Revert) |
| AC-13 | ảnh Photos đã xoay; video 4 s đã Trim còn 2 s | ⋯ → Revert to Original… → Revert | ảnh về khung gốc trong viewer và trong lưới; video dài lại 4 s; hàng Revert biến mất | ✅ `PhotoReverterTests.photosEditAndRecipeBothGo`; iPhone 26.5 (2026-12-26) `build/a2/s7.png` (ảnh, lưới), `build/a2/s4.png` (video); iPad 26.5 `build/a2/s11.png` (ảnh, dải ảnh nhỏ) |
| AC-14 | ảnh chỉ có trong thư mục, đã xoay, sidecar mang recipe | Revert | dòng recipe mất, sidecar không còn recipe, file ảnh không đổi; app khác vừa đổi sao trong sidecar: sao mới được nhận, bản sửa không quay lại | ✅ `PhotoReverterTests.folderPhotoLosesItsRecipeAndItsSidecar`, `anEditInASidecarAnotherAppWroteDoesNotComeBack`; iPhone 26.5 `build/a2/s5.png` |
| AC-15 | Photos từ chối; hoặc ghi thư viện hỏng; hoặc người dùng từ chối hộp thoại hệ thống | Revert | hai trường hợp đầu: cảnh báo có lý do, OK, Try Again, chỉnh sửa còn nguyên; trường hợp ba: không báo gì | ✅ `PhotoReverterTests.refusalIsToldAndCancelIsQuiet`, `failedLibraryWriteIsTold`; iPhone 26.5 `build/a2/s1.png` (lỗi giả lập, Try Again hiện lại cảnh báo) |
| AC-16 | ảnh có chữ hai dòng, mũi tên nghiêng, khung, nét vẽ; thường và đã lật ngang | Rotate mỗi chiều; rồi 4 lần | hình ra đúng bằng hình cũ quay 90°, từng lớp và cả chồng; 4 lần thì recipe như cũ | ✅ `PhotoRotationLayersTests.theWholePictureTurns`, `fourTurnsKeepEveryLayer`, `aCaptionKeepsItsBoxWidth`; 2026-12-26 iPhone 26.5 `build/a4/iphone-before-cw-back-ccw-grid.png`, iPad 26.5 `build/a4/ipad-save-cw-ccw.png` |
| AC-17 | dòng `photo_recipes` không giải mã được, hoặc có một lớp không đọc được | Rotate | dòng không đổi một byte; báo "1 photo has an edit ShotDex can’t read and wasn’t rotated. Revert to Original first." | ✅ `PhotoRotationLayersTests.anUnreadableEditIsLeftAsItIs`, `anEditWithOneUnreadableLayerIsLeftAsItIs`, `theReasonThatNeedsTheUserComesFirst`; iPhone 26.5 `build/a4/iphone-unreadable-toast.png` |
| AC-18 | ảnh Photos có chữ "Shot on {camera}" | Rotate | hình hiện tên máy thật; bản sửa vẫn giữ `{camera}` | ✅ `PhotoRotationLayersTests.textFieldsAreFilledInOnlyForThePicture`; iPhone 26.5 `build/a4/iphone-before-cw-back-ccw-grid.png` ("Shot on D800E", còn đúng sau 3 lần quay) |
| AC-19 | ảnh chỉ có trong thư mục; ảnh vừa trong Photos vừa trong thư mục | Rotate Clockwise; về lưới; mở lại app; Revert | viewer vẽ lại ngay, ô lưới và hàng List cũng quay; mở lại app vẫn quay; Revert thì về như cũ | ✅ `PhotoTurnsTests.thePictureTurnsClockwise`, `turnsAreReadAndFollowed`; 2026-12-26 iPhone 26.5 `build/a5/r2a.png`, `r2b.png`, iPad 26.5 `build/a5/ip1a.png`, `ip1b.png`, `ip2.png` (mở lại app: iPad) |
| AC-20 | ảnh đã xoay | Share | file nhận được đã quay, EXIF còn, file gốc không đổi một byte; RAW ra JPEG; ảnh không quay được hoặc file không tới được thì báo tên, không gửi bản chưa quay | ✅ `PhotoTurnsTests.aFileLeavesTurnedAndWhole`, `aGreyPictureTurns`, `folderPhotosAreGathered`, `aLibraryShareIsTurnedAtEveryLevel`, `aTurnedRAWIsAJPEG`; iPhone 26.5: Save to Files ra file 3000×2000 có hướng 6, mở ra 2000×3000 |
| AC-21 | ảnh vừa trong Photos vừa trong thư mục, đã xoay | Export… Current Version, Edited rồi Original; Unmodified Original | Edited: file đã quay; hai lựa chọn kia: như lúc chụp | ✅ `PhotoTurnsTests.anExportIsTurned`; iPhone và iPad 26.5: ảnh 4288×2848 xuất ra 2848×4288 (Edited) |
