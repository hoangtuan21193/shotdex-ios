# FS-25.03 — Màn hình

`FS-25.03` · tier B · iOS `ShotDex/Features/EventAlbums/` · Mac `ShotDexMac/EventAlbums/` (chưa có) · cập nhật 2026-11-21

Board: iPhone `PH_EventAlbums` (1/3 cài đặt), `PH_EventAlbumsPreview` (2/3 xem trước), `PH_EventAlbumsDone` (3/3 xong),
canvas iPhone, bản sáng và tối.

**Chưa có board** (người dùng chốt 2026-11-21: vẽ ngay sau khi duyệt spec, trước khi code): iPad, Duo trong, Duo ngoài,
Mac, và các trạng thái **đang tra tên nơi**, **đang ghi**, **quay lại khi đã có album**.

## 1. Lối vào

- Utilities › nhóm **Library**, hàng **Event Albums**, sau Duplicates. Glyph: ghim bản đồ trên khung ảnh.
- Hàng có số khi có sự kiện chờ duyệt: `3 New`. Không có thì không số.
- Mac: mục **Event Albums** trong nhóm Utilities của sidebar, mở trong cửa sổ chính (không cửa sổ mới).

## 2. Màn cài đặt (1/3)

Thanh trên: ‹ Utilities, tiêu đề `Event Albums`. Dòng giới thiệu: `Finds the days you took lots of photos away from home
and makes an album for each one in Photos.`

| Section | Hàng |
|---|---|
| Skip These Places | mỗi nơi: icon, tên, `On 61% of days · Hai Ba Trung`, công tắc. Cuối: `Add Place…` (accent). Chân: `Found from where you take photos most often. Photos taken here never go into an event album.` |
| An Event Is | `8 or more photos in a day` + stepper −/+ (2–50). `Join Days in a Row` + `Same city, one album per trip` + công tắc (tắt). Chân: `A photo or two on a day is left alone.` |
| In Photos | `Unprocessed Album` + `Everything not put in an event` + công tắc (bật). Chân: `In a folder named ShotDex Events, called like "2009-03-03 Dublin 024". Rename them in Photos anytime.` |

Đáy, cố định: dòng đếm `18,420 photos in events · 58,580 unprocessed` và nút accent `Preview 312 Albums`.
Đổi bất kỳ nút nào → dòng đếm và nút cập nhật (≤ 300 ms).

**Quay lại khi đã có album:** thêm một section đầu `In Photos Now`: `311 albums · 18,411 photos`, `3 new events` +
nút `Review 3 New Events`; nút đáy đổi thành `Preview 3 New Albums`. Thêm hàng đỏ `Remove These Albums…` ở cuối.

## 3. Xem trước (2/3)

- Tiêu đề `312 Albums`, ‹ Event Albums. Dòng: `Tap a row to leave it out. Nothing is written to Photos until you tap Create.`
- Section theo năm, **cũ trước**. Hàng: ảnh đại diện 44, tên album, `24 photos · Tuesday` (hoặc `187 photos · 4 days`),
  vòng tick. Chạm hàng → bỏ/chọn lại; hàng bỏ mờ đi.
- Nhấn giữ hàng → xem lưới ảnh của sự kiện (chỉ xem).
- Đáy: `18,411 photos · photos are not moved or copied` và `Create 311 Albums`. Bỏ hết → nút tắt, ghi `Create Albums`.

## 4. Đang ghi và xong (3/3)

- Đang ghi: thay danh sách bằng thanh tiến độ `Creating albums… 120 of 311`, rồi `Adding photos… 12,000 of 18,411`.
  Nút `Stop`. Dừng → album đã tạo giữ nguyên; lần sau tiếp tục.
- Xong: dấu ✓, `311 Albums in Photos`, `In the folder ShotDex Events`; hai hàng số: Event albums, Unprocessed; chân chữ về
  ảnh mới; hàng `Remove These Albums…`; nút `Open Photos` (mở app Photos; Mac mở Photos.app).

## 5. Trạng thái

| Trạng thái | Hiển thị |
|---|---|
| quyền `.limited` / từ chối | thay nội dung: `Event Albums needs Full Photos Access.` + `Open Settings`. Không có nút Preview |
| index chưa xong | dòng trên nút đáy: `Still indexing — 41,200 of 77,000 photos. Albums may change.` Vẫn cho Preview |
| đang tra tên nơi | dòng: `Looking up place names… 1,240 of 3,100 places`. Nút đáy `Preview` vẫn bấm được; tên chưa tra hiện tạm |
| không mạng | dòng: `Some places have no name yet. Albums get a date for now and are renamed later.` |
| không có ảnh có vị trí | `None of your photos have a location, so there are no events to find.` Không có nút |
| không có sự kiện nào | `No days with 8 or more photos away from your places.` Gợi ý hạ ngưỡng; nút tắt |
| lỗi ghi PhotoKit | `Couldn't finish writing to Photos. Tap Create to try again.` Album đã tạo giữ nguyên |

## 6. Thiết bị

| Thiết bị | Bố cục |
|---|---|
| iPhone 402×874 | như board; danh sách cuộn, nút đáy cố định |
| iPad 1376×1032 | một màn hai cột: cài đặt trái 420, xem trước phải; không có màn 2/3 riêng |
| Duo trong 951×669 | như iPad, cột trái 360; nút đáy thuộc cột phải |
| Duo ngoài 466×678 | như iPhone; nội dung trong 382 (chừa rail 84 phải) |
| Mac 1440×900 | như iPad trong cửa sổ chính; nút đáy là nút mặc định (Return) |
