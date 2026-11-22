# FS-25 — Event Albums

`FS-25` · tier B · `ShotDex/Features/EventAlbums/` (chưa có) · Mac `ShotDexMac/EventAlbums/` (chưa có) ·
`ShotDexTests/EventAlbums*Tests.swift` (chưa có) · cập nhật 2026-11-21

**Một câu:** một công cụ trong Utilities quét cả thư viện, tìm những ngày chụp nhiều ảnh ở nơi không quen, và tạo cho
mỗi ngày đó một **album thật trong app Photos**. Ảnh còn lại vào một album **Unprocessed**.

Nguồn: [intent 2026-11-21-event-albums](../../_intents/2026-11-21-event-albums.md) (accepted). Liền kề:
[FS-06.12 Show in Photos App](../FS-06-collections/12-photos-album-sync.md) (cùng cách ghi album) · tên nơi chụp
[BD-03](../../01-basic-design/BD-03-metadata-indexing-flow/) (pass tra tên nơi) · board iPhone `PH_EventAlbums`,
`PH_EventAlbumsPreview`, `PH_EventAlbumsDone`.

| Phần | Nội dung |
|---|---|
| [01 Luật gom nhóm](01-grouping.md) | nơi quen thuộc, thế nào là một sự kiện, đặt tên, ảnh không có GPS |
| [02 Ghi vào Photos](02-photos-writing.md) | thư mục, album, Unprocessed, tự thêm ảnh mới, gỡ album, nhiều máy |
| [03 Màn hình](03-screens.md) | ba màn, trạng thái, từng thiết bị |
| [04 Tiêu chí nghiệm thu](04-acceptance.md) | AC-1…AC-25 |

## 1. Người dùng cần gì

Thư viện 77.000 ảnh tích từ nhiều năm, chưa từng sắp xếp. Người dùng không muốn xem từng ảnh. Họ muốn ảnh của mỗi
chuyến đi, mỗi sự kiện nằm trong một album trong Photos, tên kiểu `2009-03-03 Dublin 024`, để sau đổi thành
"Granny's 90th B'Day". Ảnh ở nhà, ở chỗ làm và những ngày chỉ một hai tấm thì bỏ qua.

## 2. Phạm vi

**Có:**
- Tự dò Home/Work; người dùng tắt từng nơi hoặc thêm nơi khác.
- Một ngưỡng ảnh mỗi ngày (mặc định 8), một công tắc gộp ngày liền nhau, một công tắc Unprocessed.
- Xem trước toàn bộ album trước khi ghi; bỏ từng album ra.
- Album trong một thư mục `ShotDex Events` trong Photos.
- Sau mỗi lần index: ảnh mới tự vào album sự kiện đã có và vào Unprocessed; sự kiện mới chờ duyệt.
- Gỡ toàn bộ album ShotDex đã tạo.
- iPhone, iPad, Duo (trong và ngoài), Mac.

**Cố ý không có:**
- Màn xem ảnh theo nơi trong app. Places/Trips đã gỡ 2026-10-24; kết quả chỉ nằm trong Photos.
- Hệ "rule", nhiều bộ cài đặt, mẫu tên tuỳ chỉnh. Vì người dùng chốt "đơn giản, dễ hiểu" (2026-11-21).
- Xoá, chép, sửa, di chuyển ảnh. Chỉ tạo/đổi tên/xoá album và thư mục do ShotDex tạo.
- Ảnh của nguồn thư mục/ổ/server không có trong Photos. Không có PHAsset thì không vào album nào.
- Nhận diện người, cảnh, nội dung ảnh. Chỉ dùng ngày, giờ, vị trí.

## 5. Dữ liệu

Migration mới, bốn bảng riêng. Đây là lựa chọn của người dùng nên **không** nằm trong `photo_metadata` và không bị
Clear Local Metadata Index xoá ([BD-02](../../01-basic-design/BD-02-database-design.md)).

| Bảng | Giữ gì |
|---|---|
| `event_album_settings` | một dòng: ngưỡng ảnh/ngày, gộp ngày, Unprocessed bật/tắt, id thư mục và album Unprocessed |
| `event_album_places` | nơi quen thuộc: tên, tâm, bán kính, bật/tắt, tự dò hay tự thêm, năm hiệu lực |
| `event_albums` | mỗi sự kiện: khoá sự kiện, id album Photos, tên ShotDex đặt lần cuối, trạng thái |
| `event_album_assets` | ảnh nào ShotDex đã thêm vào album nào; không thêm một ảnh hai lần |

- Trạng thái sự kiện: `chờ duyệt` · `đã tạo` · `bị bỏ` (người dùng bỏ ở xem trước) · `xoá trong Photos`.
- `place_cells` (bộ đệm tra tên nơi) thêm hai cột: múi giờ và tên thị trấn trần của ô. Đây là dữ liệu tra được lại, không
  phải dữ liệu người dùng.
- Gom nhóm: đọc một lần các dòng gọn bằng SQL, rồi gom trong bộ nhớ (luật dễ test hơn trong Swift). AC-22 đo thời gian.
- App chưa release: không cần migration tương thích ngược.

## 6. Ràng buộc

| Mặt | Ràng buộc |
|---|---|
| Giao diện | tier B, hàng Form chuẩn ([DESIGN.md](../../../DESIGN.md)); không token, màu, bo góc mới. Utilities §10.1e-bis cho phép số đếm trên hàng |
| Hiệu năng | gom nhóm và đếm bằng SQL; đổi ngưỡng → số xem trước cập nhật ≤ 300 ms ở 77k ảnh; main thread không chặn > 100 ms ([NF-01](../../04-non-functional-design/NF-01-performance.md)) |
| Ghi PhotoKit | ≤ 500 ảnh mỗi lần ghi, ngoài main thread, như FS-06.12; giết app giữa chừng thì lần sau tiếp tục |
| Quyền | cần Full Photos Access. `.limited` → không chạy được, có nút mở Settings |
| Mạng | tra tên nơi cần mạng (geocoder của Apple). Không có mạng → tên tạm, không chặn |
| Thiết bị | iPhone 402×874 · iPad 1376×1032 · Duo trong 951×669 · Duo ngoài 466×678 · Mac 1440×900 |
| iOS 26 vs trước | không khác hành vi; chrome theo nhánh của từng màn |
| Chữ | String Catalog, tiếng Anh kiểu Mỹ, số qua FormatStyle, plural qua catalog |
| Test | chỉ thư viện demo trên simulator; không ảnh mặt người; không ghi vào thư viện thật khi test |

## 8. Rủi ro đã biết

| Rủi ro | Xử lý |
|---|---|
| PhotoKit chậm hoặc nghẹt iCloud khi tạo ~300 album + thêm ~77k ảnh | spike S1 trên iPhone và Mac thật trước khi code phần ghi (AC-21) |
| Dò Home/Work sai: người hay đi công tác, người làm ở nhà | người dùng thấy và tắt từng nơi trước khi xem trước; số ngày hiện trên từng nơi |
| iPhone và Mac cùng chạy → album trùng trong Photos | máy thứ hai nhận album theo tên ([02 §6](02-photos-writing.md)); album đã đổi tên có thể trùng một lần |
| Xoá album trong Photos hiện hộp xác nhận của hệ thống cho từng lần xoá | gỡ toàn bộ là **một** lần ghi, một hộp hệ thống |
| Tra tên nơi bị Apple giới hạn tốc độ | dùng bộ đệm theo ô ~110 m có sẵn; tên tạm cho ô lỗi |
