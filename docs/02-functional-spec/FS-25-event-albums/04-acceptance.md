# FS-25.04 — Tiêu chí nghiệm thu

`FS-25.04` · cập nhật 2026-11-21

Luật gom nhóm thử bằng thư viện giả trong bộ nhớ (in-memory GRDB, dòng `photo_metadata` dựng tay). Phần ghi Photos thử
qua giao diện ghi giả như FS-06.12. UI trên simulator iPhone 17 iOS 26.5 với thư viện demo; không ảnh mặt người; không
ghi vào thư viện thật. Chưa có test nào: mọi dòng đều `⚠️ chưa có`, tên test là tên sẽ viết.

## Gom nhóm (01)

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | 2024 có 200 ngày chụp; cụm A có ảnh trong 120 ngày, cụm B trong 60 ngày (55 ngày là thứ Hai–Sáu), cụm C trong 15 ngày | dò nơi quen thuộc | A = Home, B = Work; C không được đề xuất (dưới 20 ngày) | ⚠️ chưa có — `FrequentPlaceTests.homeAndWork` |
| AC-2 | Home ở cụm A 2005–2014 và cụm D 2015–2024 | dò | hai nơi, `Home` 2005–2014 và `Home` 2015–2024; ảnh ở A năm 2020 **không** bị bỏ qua | ⚠️ chưa có — `FrequentPlaceTests.movedHouse` |
| AC-3 | ngày 2009-03-03 có 24 ảnh ở Dublin, 1 ảnh ở Home; ngưỡng 8 | gom | một sự kiện `2009-03-03 Dublin 024`; ảnh ở Home không vào | ⚠️ chưa có — `EventGroupingTests.dayAwayIsEvent` |
| AC-4 | một ngày có 7 ảnh ở Galway; ngưỡng 8 | gom | không có sự kiện; 7 ảnh vào Unprocessed | ⚠️ chưa có — `EventGroupingTests.belowThreshold` |
| AC-5 | một ngày: 20 ảnh ở Dublin, 3 ảnh ở Howth (15 km) | gom | một sự kiện `Dublin 023` | ⚠️ chưa có — `EventGroupingTests.smallTownJoinsDay` |
| AC-6 | 4 ảnh lúc 23:10 và 6 ảnh lúc 01:40 sáng hôm sau, giờ Lisbon, cùng nơi | gom, ngưỡng 8 | một sự kiện mang ngày của buổi tối (ngày bắt đầu 04:00) | ⚠️ chưa có — `EventGroupingTests.dayStartsAtFour` |
| AC-7 | 12 ảnh máy ảnh rời không GPS lúc 14:00; ảnh iPhone ở Kyoto lúc 12:30 | gom | 12 ảnh vào sự kiện Kyoto; ảnh không GPS lúc 22:00 cùng ngày (cách > 3 giờ) vào Unprocessed; `photo_metadata` không đổi | ⚠️ chưa có — `EventGroupingTests.borrowsNearbyLocation` |
| AC-8 | 30 ảnh burst + 3 ảnh thường ở Sapa; ngưỡng 8 | gom | không có sự kiện (4 ảnh tính ngưỡng) | ⚠️ chưa có — `EventGroupingTests.burstCountsOnce` |
| AC-9 | 15 ảnh chụp màn hình trong một ngày ở Hội An | gom | không có sự kiện; 15 ảnh vào Unprocessed | ⚠️ chưa có — `EventGroupingTests.screenshotsNeverEvents` |
| AC-10 | Lisbon: 40 ảnh ngày 24, 2 ảnh ngày 25, 0 ảnh ngày 26, 30 ảnh ngày 27 | gom, Join Days bật | một sự kiện `2009-07-24 Lisbon 072`, `4 days`; tắt Join Days → hai sự kiện ngày 24 và 27 | ⚠️ chưa có — `EventGroupingTests.joinDays` |
| AC-11 | ô chưa tra được tên | đặt tên | `2009-03-03 024`; tra xong → đổi thành `2009-03-03 Dublin 024` | ⚠️ chưa có — `EventNamingTests.placeholderThenName` |

## Ghi Photos (02)

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-12 | 3 sự kiện, bỏ 1 ở xem trước; Unprocessed bật | Create | thư mục `ShotDex Events` có 2 album sự kiện + `Unprocessed`; sự kiện bị bỏ thành `bị bỏ`, không đề xuất lại | ⚠️ chưa có — `EventAlbumWriterTests.createsInFolder` |
| AC-13 | 1 sự kiện 1.200 ảnh | Create | không lần ghi nào quá 500 ảnh; tên `… 1200` | ⚠️ chưa có — `EventAlbumWriterTests.batches500` |
| AC-14 | Create đang ở album 120/311 | giết app, mở lại, vào Event Albums | tiếp tục; cuối cùng đúng 311 album, không album trùng | ⚠️ chưa có — `EventAlbumWriterTests.resumesWithoutDuplicates` |
| AC-15 | album `2009-03-03 Dublin 024` đã tạo; người dùng đổi tên thành `Granny's 90th` | index thêm 2 ảnh cùng khoá | album có 26 ảnh, tên vẫn `Granny's 90th` | ⚠️ chưa có — `EventAlbumWriterTests.keepsUserTitle` |
| AC-16 | album chưa bị đổi tên, 24 ảnh | index thêm 2 ảnh cùng khoá | trong ≤ 10 s album có 26 ảnh, tên `… Dublin 026` | ⚠️ chưa có — `EventAlbumWriterTests.autoAddsAndRenames` |
| AC-17 | đã Create; index thêm 10 ảnh ở Hue một ngày mới | lượt tự thêm | không album mới; sự kiện Hue `chờ duyệt`; hàng Utilities `1 New` | ⚠️ chưa có — `EventAlbumWriterTests.newEventWaits` + ảnh Utilities |
| AC-18 | người dùng bỏ 3 ảnh khỏi album sự kiện; xoá hẳn một album khác | lượt tự thêm | 3 ảnh không được thêm lại; album đã xoá không tạo lại, trạng thái `xoá trong Photos`, ảnh của nó vào Unprocessed | ⚠️ chưa có — `EventAlbumWriterTests.respectsUserRemovals` |
| AC-19 | ảnh X trong Unprocessed | người dùng thêm X vào album tự tạo `Family` | lượt sau X rời Unprocessed; X vẫn trong thư viện | ⚠️ chưa có — `EventAlbumWriterTests.unprocessedExcludesAlbumed` |
| AC-20 | 311 album + Unprocessed + thư mục | Remove These Albums… → Remove Albums | một lần ghi xoá cả 312 album và thư mục; số ảnh thư viện không đổi; nơi quen thuộc và cài đặt còn | ⚠️ chưa có — `EventAlbumWriterTests.removeAll` |
| AC-25 | máy B chưa có `event_albums`; thư mục `ShotDex Events` (từ máy A qua iCloud) có `2009-03-03 Dublin 024` và `Granny's 90th` (vốn là `2010-02-14 Sapa 063`) | mở xem trước trên máy B | Dublin không được đề xuất (nhận theo tên); Sapa được đề xuất lại; không album nào bị tạo trước Create | ⚠️ chưa có — `EventAlbumWriterTests.adoptsByTitle` |

## Máy thật, hiệu năng, giao diện

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-21 | spike S1, iPhone và Mac thật, thư viện thử riêng | tạo 300 album trong một thư mục, thêm 18.000 ảnh, Unprocessed 58.000 ảnh | ghi: thời gian từng bước, lỗi nếu có, iCloud đồng bộ xong sau bao lâu; không đạt → dừng, sửa spec | ⚠️ chưa có — cần máy thật |
| AC-22 | 77.000 dòng `photo_metadata` | đổi ngưỡng 8 → 5 | dòng đếm cập nhật ≤ 300 ms; main thread không chặn > 100 ms | ⚠️ chưa có — `EventAlbumQueriesPerformanceTests.recount` |
| AC-23 | quyền `.limited` | mở Event Albums | `Event Albums needs Full Photos Access.` + `Open Settings`; không có Preview | ⚠️ chưa có — ảnh `build/screens/event-albums/limited.png` |
| AC-24 | iPhone, iPad, Duo trong/ngoài, Mac; iOS 26.5 và 18.6; sáng và tối | mở 1/3, 2/3, 3/3 | khớp board (`Tools/design-board compare`, lệch ≤ 2pt); không chữ cắt, không control bị che | ⚠️ chưa có — `ShotDexUITests/scripts/event-albums.json` + design-parity |

**Chưa chứng minh được:** tất cả (chưa có code). AC-21 cần máy thật; AC-24 cần board iPad/Duo/Mac.
