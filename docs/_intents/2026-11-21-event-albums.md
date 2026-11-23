# Intent: Event Albums — tự xếp ảnh đi chơi, đi sự kiện thành album trong Photos

| Trường | Giá trị |
|---|---|
| Tác giả | Hoang Tuan (người dùng) · Claude soạn |
| Ngày | 2026-11-21 |
| Trạng thái | accepted (2026-11-21) |
| Tiến độ | **đang làm** (2026-11-23, row 15b) — code khớp board: tiêu đề `N Albums` cột phải (iPad/Duo trong), dòng trên Create `N photos · photos are not moved or copied`, Mac phụ đề/số theo năm/ảnh hàng/ô số; Duo trong đo lại cột 360 ✅ (sim Compare Duo); còn: board iPad kiểu Mac (FS-21) chưa có code, Duo ngoài blocked-ask · *trước:* **đang làm** (2026-11-23) — AC-24: Mac ✅ chụp (DEBUG `-ShotDexSection eventAlbums`); `design-board compare` Duo trong lệch → sửa cột trái 360 trên Duo trong, còn lệch tiêu đề cột phải + dòng đáy + Mac (phụ đề, ảnh hàng, số theo năm); Duo ngoài blocked-ask · *trước:* **đang làm** (2026-11-21) — code iOS + Mac xong, 23/26 AC xanh; còn AC-21 máy thật, AC-23 ảnh limited, AC-24 một phần (thiếu Duo ngoài, Mac, 18.6, design-board compare) |
| Nguồn | phản hồi người dùng (một người dùng Photos trên diễn đàn, người dùng ShotDex chuyển tới 2026-11-21) |
| Spec sinh ra từ đây | [FS-25 Event Albums](../02-functional-spec/FS-25-event-albums/README.md) |

## Problem — vấn đề

Một người có **gần 77.000 ảnh và ảnh chụp màn hình**, không muốn lướt qua từng tấm để phân loại. Họ muốn có một
công cụ quét cả thư viện và **tự xếp những ngày "có chuyện" thành album trong chính app Photos**. Lời của họ, tóm lại:

- Ảnh chụp ở nhà và ở chỗ làm thì bỏ qua, hoặc để riêng.
- Ngày chỉ có một, hai tấm thì bỏ qua.
- Nhưng ngày 3/3/2009 chụp 24 tấm ở một nơi không phải chỗ quen thì gần như chắc chắn có sự kiện. Họ muốn những ảnh
  đó vào một album tên kiểu `2009-03-03 Dublin 024`, rồi sau này tự đổi thành "Granny's 90th B'Day".
- Ảnh đã quét mà không vào album nào thì cho vào một album "Unprocessed" để xử lý sau.
- Smart album của Photos "không đủ": không có điều kiện "không ở nhà", không có "ngày nhiều ảnh", và không tạo ra
  album riêng cho từng sự kiện.

Hôm nay ShotDex cũng không làm được việc này:

- Có toạ độ cho từng ảnh (`photo_metadata.latitude/longitude`, từ v1) và có tên nơi chụp. Tên nơi chụp lấy bằng
  reverse-geocoding theo ô lưới ~110 m (`PlaceCellKey`, `place_cells`, `PlaceGeocodingService`, `PlaceIndexPass`,
  migration `v7-places`). Nhưng **không có khái niệm "nơi quen thuộc"** và không có việc gom ảnh theo ngày + nơi.
- Places và Trips, màn duy nhất từng gom ảnh theo nơi, **đã bị gỡ hẳn ngày 2026-10-24**. Ngay cả khi còn, nó cũng chỉ
  xem được trong ShotDex, không tạo gì trong Photos.
- Tạo album trong Photos thì có: `PhotoLibraryService.createAlbum`/`addAssets`, và `PhotosAlbumSync` (FS-06.12) giữ
  smart album bằng một album thật. Nhưng việc này **mỗi lần làm một album, bằng tay**. Với hàng trăm sự kiện trong
  77k ảnh, làm tay là không thể. Đó chính là việc người dùng nói họ không muốn làm.
- Chưa có code tạo thư mục trong Photos (`PHCollectionList`). Hàng trăm album sẽ rải hết ra cấp ngoài cùng.

Ai bị ảnh hưởng: người có thư viện lớn, nhiều năm, chưa từng sắp xếp. Đây đúng là nhóm ShotDex nhắm tới (đo ở 55k
ảnh). Mức độ: không có cách nào ngoài làm tay hàng giờ, nên người ta bỏ cuộc và thư viện cứ thế một khối.

## Proposed outcome — kết quả mong muốn

Một công cụ trong Utilities, chạy **một lần cho cả thư viện**, với ít lựa chọn nhất có thể (board 1/3):

- App tự đoán **Home** và **Work** từ chỗ người dùng chụp nhiều nhất, và cho tắt từng nơi hoặc thêm nơi khác.
  Ảnh ở những nơi này không bao giờ vào album sự kiện.
- Một ngưỡng duy nhất, "**8 or more photos in a day**", để quyết định ngày nào là sự kiện. Thêm một công tắc tắt sẵn:
  gộp các ngày liền nhau ở cùng thành phố thành một album chuyến đi.
- Một công tắc **Unprocessed album**, bật sẵn, cho mọi ảnh không vào sự kiện nào.
- **Xem trước trước khi ghi** (board 2/3): danh sách album theo năm, chạm một dòng để bỏ nó ra. Không có gì được ghi
  vào Photos trước khi bấm Create.
- **Kết quả nằm trong Photos** (board 3/3):
  - Album tên kiểu `2009-03-03 Dublin 024`, tất cả nằm trong một thư mục `ShotDex Events`.
  - Ảnh không bị di chuyển hay chép.
  - Album người dùng đã đổi tên thì giữ tên đó.
  - Có cách gỡ toàn bộ album ShotDex đã tạo mà không đụng tới ảnh.
- **Sau mỗi lần index**:
  - Ảnh mới thuộc một sự kiện đã có album thì **tự được thêm** vào album đó, như Keep in Photos (FS-06.12).
  - Sự kiện **mới** thì không tự tạo album: nó chờ người dùng duyệt ở màn xem trước.
  - Album người dùng đã xoá thì không bị tạo lại.

Thước đo: người có 77k ảnh đi từ lúc mở công cụ tới lúc có album trong Photos chỉ với vài lần chạm, không phải xem
từng ảnh.

## Affected users and systems — phạm vi ảnh hưởng

- **Màn hình**: thêm dòng Event Albums vào Utilities › Library. Ba màn mới: cài đặt, xem trước, kết quả.
- **Thiết bị**: iPhone (đã vẽ), iPad, Duo trong/ngoài, Mac. Board iPad/Duo/Mac chưa vẽ.
- **Tầng code**:
  - Domain: dò nơi quen thuộc, gom ngày + nơi thành sự kiện, đặt tên. Code thuần, test được.
  - Data: câu SQL gom nhóm trên `photo_metadata` + `place_cells`. Dùng lại tên nơi từ geocoding.
  - Sources: ghi vào PhotoKit (album, thư mục, thêm ảnh hàng loạt). Có thể dùng lại một phần `PhotosAlbumWriting`.
  - Features: màn mới.
  - Không đụng ShotDexKit và không đụng extension.
- **Dữ liệu người dùng đã lưu**:
  - Cần bảng riêng ghi nhớ: nơi quen thuộc người dùng đã sửa, sự kiện nào ứng với album nào trong Photos, album
    nào người dùng đã bỏ hoặc xoá.
  - Bảng này **không được nằm trong `photo_metadata`**, vì indexer ghi đè cả dòng.
- **Ghi vào thư viện Photos của người dùng**: tạo album, tạo thư mục, thêm ảnh vào album. Không xoá ảnh, không sửa ảnh.

## Constraints — ràng buộc

- **Không bao giờ xoá, di chuyển hay sửa ảnh.** Chỉ tạo album và thư mục, và chỉ gỡ những album chính ShotDex tạo
  (cùng luật với FS-06.12).
- **Album mới chỉ được tạo sau khi người dùng xem trước và bấm Create.** Ghi tự động chỉ có hai việc: thêm ảnh mới vào
  album sự kiện đã duyệt, và cập nhật Unprocessed.
- **Đơn giản** (người dùng 2026-11-21): không có hệ "rule", không có nhóm tùy chỉnh dài. Cài đặt chỉ gồm: nơi bỏ
  qua, ngưỡng ảnh/ngày, gộp ngày liền nhau, công tắc Unprocessed. Mọi chuyện khác Claude tự quyết khi viết spec.
- **Places và Trips không quay lại.** Đây không phải màn xem theo nơi trong app. Kết quả chỉ nằm trong Photos, cộng
  với ba màn của công cụ này.
- **Thư viện lớn**:
  - 77k ảnh, đo ở 55k.
  - Gom nhóm và đếm cho dòng xem trước phải làm bằng SQL, không chặn main thread.
  - Ghi hàng trăm album chạy nền, chia đợt, tiếp tục được nếu bị ngắt.
  - Không bắn change-token storm vào PhotoKit.
- **Geocoding bị Apple giới hạn tốc độ.** Tên thành phố chỉ có cho những ô đã tra. Lần chạy đầu trên thư viện chưa tra
  tên nơi phải xử lý được việc thiếu tên.
- **Dữ liệu ở lại trên máy.** Không thêm dependency, không có server. Geocoding của Apple là cái đang dùng sẵn.
- **Không test bằng ảnh thật** trên iCloud hoặc server. Chỉ dùng thư viện demo trên simulator, và không dùng ảnh có
  mặt người.
- **App chưa release**: không cần migration tương thích ngược. Decode vẫn phải khoan dung.

## Đã chốt (người dùng 2026-11-21)

- **Thiết bị**: cả iOS (iPhone, iPad, Duo) và Mac, chung logic Domain/Data. Phải vẽ thêm board iPad, Duo và Mac.
- **Unprocessed**:
  - Chứa mọi ảnh không vào album sự kiện, kể cả ảnh ở Home/Work và ảnh chụp màn hình.
  - Ảnh người dùng tự đưa vào album khác của họ sẽ được rút khỏi Unprocessed ở lần cập nhật sau.
- **Ảnh mới**:
  - Sau mỗi lần index, ảnh mới tự vào album sự kiện đã có và vào Unprocessed.
  - Sự kiện mới chờ duyệt, không tự tạo album.
- **Tên nơi**:
  - Tra tên nơi trước, có thanh tiến độ.
  - Ô nào tra lỗi thì album mang tên tạm `2009-03-03 024`.
  - Khi tra được tên, album được đổi tên, trừ khi người dùng đã tự đổi tên nó.

## Open questions — câu hỏi còn treo

Claude chốt hoặc đo khi viết spec. Không cần người dùng trả lời trước.

1. **Ảnh không có GPS** (máy ảnh rời, ảnh scan).
   - Đề xuất: mượn vị trí của ảnh có GPS gần nhất trong ±3 giờ cùng ngày; không mượn được thì vào Unprocessed.
   - Cần đo: tỉ lệ ảnh không có GPS, để biết luật này đáng làm tới đâu.
2. **Ngưỡng dò Home/Work.**
   - Đề xuất: ô (gộp vài ô lân cận) có mặt trong ≥10% số ngày có chụp.
   - Tính theo từng năm, để bắt được người chuyển nhà.
3. **PhotoKit chịu được tới đâu.**
   - Phải đo trên máy thật: tạo ~300 album + một thư mục, thêm ~18k ảnh, và một album Unprocessed ~58k ảnh.
   - Cần biết: mất bao lâu, có giới hạn số ảnh mỗi request không, và iCloud sync có nghẹt không.
   - Làm bằng spike trên iPhone và Mac thật trước khi chốt spec.
