# FS-25.04 — Tiêu chí nghiệm thu

`FS-25.04` · cập nhật 2026-11-21

Luật gom nhóm thử bằng thư viện giả trong bộ nhớ (in-memory GRDB, dòng `photo_metadata` dựng tay). Phần ghi Photos thử
qua giao diện ghi giả như FS-06.12. UI trên simulator iPhone 17 iOS 26.5 với thư viện demo; không ảnh mặt người; không
ghi vào thư viện thật. Test 2026-11-21: `EventGroupingTests`, `EventAlbumWriterTests`, `EventCityNameTests`, `EventAlbumRenamedPlaceTests` — 23 test xanh.

## Gom nhóm (01)

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | 2024 có 200 ngày chụp; cụm A có ảnh trong 120 ngày, cụm B trong 60 ngày (55 ngày là thứ Hai–Sáu), cụm C trong 15 ngày | dò nơi quen thuộc | A = Home, B = Work; C không được đề xuất (dưới 20 ngày) | `EventGroupingTests.homeAndWork` |
| AC-2 | Home ở cụm A 2005–2014 và cụm D 2015–2024 | dò | hai nơi, `Home` 2005–2014 và `Home` 2015–2024; ảnh ở A năm 2020 **không** bị bỏ qua | `EventGroupingTests.movedHouse` |
| AC-3 | ngày 2009-03-03 có 24 ảnh ở Dublin, 1 ảnh ở Home; ngưỡng 8 | gom | một sự kiện `2009-03-03 Dublin 024`; ảnh ở Home không vào | `EventGroupingTests.dayAwayIsEvent` |
| AC-4 | một ngày có 7 ảnh ở Galway; ngưỡng 8 | gom | không có sự kiện; 7 ảnh vào Unprocessed | `EventGroupingTests.belowThreshold` |
| AC-5 | một ngày: 20 ảnh ở Dublin, 3 ảnh ở Howth (15 km) | gom | một sự kiện `Dublin 023` | `EventGroupingTests.smallTownJoinsDay` |
| AC-6 | 4 ảnh lúc 23:10 và 6 ảnh lúc 01:40 sáng hôm sau, giờ Lisbon, cùng nơi | gom, ngưỡng 8 | một sự kiện mang ngày của buổi tối (ngày bắt đầu 04:00) | `EventGroupingTests.dayStartsAtFour` |
| AC-7 | 12 ảnh máy ảnh rời không GPS lúc 14:00; ảnh iPhone ở Kyoto lúc 12:30 | gom | 12 ảnh vào sự kiện Kyoto; ảnh không GPS lúc 22:00 cùng ngày (cách > 3 giờ) vào Unprocessed; `photo_metadata` không đổi | `EventGroupingTests.borrowsNearbyLocation` |
| AC-8 | 30 ảnh burst + 3 ảnh thường ở Sapa; ngưỡng 8 | gom | không có sự kiện (4 ảnh tính ngưỡng) | `EventGroupingTests.burstCountsOnce` |
| AC-9 | 15 ảnh chụp màn hình trong một ngày ở Hội An | gom | không có sự kiện; 15 ảnh vào Unprocessed | `EventGroupingTests.screenshotsNeverEvents` |
| AC-10 | Lisbon: 40 ảnh ngày 24, 2 ảnh ngày 25, 0 ảnh ngày 26, 30 ảnh ngày 27 | gom, Join Days bật | một sự kiện `2009-07-24 Lisbon 072`, `4 days`; tắt Join Days → hai sự kiện ngày 24 và 27 | `EventGroupingTests.joinDays` |
| AC-11 | ô chưa tra được tên | đặt tên | `2009-03-03 024`; tra xong → đổi thành `2009-03-03 Dublin 024` | `EventGroupingTests.placeholderThenName` |

## Ghi Photos (02)

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-12 | 3 sự kiện, bỏ 1 ở xem trước; Unprocessed bật | Create | thư mục `ShotDex Events` có 2 album sự kiện + `Unprocessed`; sự kiện bị bỏ thành `bị bỏ`, không đề xuất lại | `EventAlbumWriterTests.createsInFolder` |
| AC-13 | 1 sự kiện 1.200 ảnh | Create | không lần ghi nào quá 500 ảnh; tên `… 1200` | `EventAlbumWriterTests.batches500` |
| AC-14 | Create đang ở album 120/311 | giết app, mở lại, vào Event Albums | tiếp tục; cuối cùng đúng 311 album, không album trùng | `EventAlbumWriterTests.resumesWithoutDuplicates` |
| AC-15 | album `2009-03-03 Dublin 024` đã tạo; người dùng đổi tên thành `Granny's 90th` | index thêm 2 ảnh cùng khoá | album có 26 ảnh, tên vẫn `Granny's 90th` | `EventAlbumWriterTests.keepsUserTitle` |
| AC-16 | album chưa bị đổi tên, 24 ảnh | index thêm 2 ảnh cùng khoá | trong ≤ 10 s album có 26 ảnh, tên `… Dublin 026` | `EventAlbumWriterTests.autoAddsAndRenames` |
| AC-17 | đã Create; index thêm 10 ảnh ở Hue một ngày mới | lượt tự thêm | không album mới; sự kiện Hue `chờ duyệt`; hàng Utilities `1 New` | `EventAlbumWriterTests.newEventWaits` + ảnh Utilities |
| AC-18 | người dùng bỏ 3 ảnh khỏi album sự kiện; xoá hẳn một album khác | lượt tự thêm | 3 ảnh không được thêm lại; album đã xoá không tạo lại, trạng thái `xoá trong Photos`, ảnh của nó vào Unprocessed | `EventAlbumWriterTests.respectsUserRemovals` |
| AC-19 | ảnh X trong Unprocessed | người dùng thêm X vào album tự tạo `Family` | lượt sau X rời Unprocessed; X vẫn trong thư viện | `EventAlbumWriterTests.unprocessedExcludesAlbumed` |
| AC-20 | 311 album + Unprocessed + thư mục | Remove These Albums… → Remove Albums | một lần ghi xoá cả 312 album và thư mục; số ảnh thư viện không đổi; nơi quen thuộc và cài đặt còn | `EventAlbumWriterTests.removeAll` |
| AC-25 | máy B chưa có `event_albums`; thư mục `ShotDex Events` (từ máy A qua iCloud) có `2009-03-03 Dublin 024` và `Granny's 90th` (vốn là `2010-02-14 Sapa 063`) | mở xem trước trên máy B | Dublin không được đề xuất (nhận theo tên); Sapa được đề xuất lại; không album nào bị tạo trước Create | `EventAlbumWriterTests.adoptsByTitle` |

## Máy thật, hiệu năng, giao diện

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-21 | spike S1, iPhone và Mac thật, thư viện thử riêng | tạo 300 album trong một thư mục, thêm 18.000 ảnh, Unprocessed 58.000 ảnh | ghi: thời gian từng bước, lỗi nếu có, iCloud đồng bộ xong sau bao lâu; không đạt → dừng, sửa spec | ⚠️ chưa có — cần máy thật |
| AC-22 | 77.000 dòng `photo_metadata` | đổi ngưỡng 8 → 5 | dòng đếm cập nhật ≤ 300 ms; main thread không chặn > 100 ms | `EventAlbumsPerformanceTests.regroup77k` (0,21 s gom lại, 0,32 s dò nơi; Debug, simulator) |
| AC-23 | quyền `.limited` | mở Event Albums | `Event Albums needs Full Photos Access.` + `Open Settings`; không có Preview | ⚠️ chưa có — ảnh `build/screens/event-albums/limited.png` |
| AC-24 | iPhone, iPad, Duo trong/ngoài, Mac; iOS 26.5 và 18.6; sáng và tối | mở 1/3, 2/3, 3/3 | khớp board (`Tools/design-board compare`, lệch ≤ 2pt); không chữ cắt, không control bị che | ảnh `build/screens/event-albums/` (iPhone sáng/tối) + iPad sim + `ShotDexUITests/scripts/event-albums-duo.json` (dump Duo trong) — một phần. 2026-11-23: Mac ✅ chụp (`-ShotDexDemoLibrary -ShotDexSection eventAlbums`, mỗi ngày demo một thành phố → 5 sự kiện; `build/intents-loop/row14/mac-eventalbums-1.png`, sáng). `design-board compare` DI_EventAlbums (dump 21/11) ❌: cột trái app 420 vs board/spec 360 → sửa code (`isDuoInner ? 360 : 420`), chưa đo lại (sim Duo bị phiên Movik chiếm); còn lệch cấu trúc: board có tiêu đề `312 Albums` trên cột phải, dòng đáy `N photos · photos are not moved or copied` (app: `N photos in events · M unprocessed`). Mac so mắt với MAC_EventAlbums: thiếu phụ đề toolbar `312 events · 18,420 photos`, số `N albums` theo năm, ảnh đại diện hàng, ô số + stepper (app chỉ stepper), Create không accent khi cửa sổ không key. Duo ngoài: blocked-ask (`duo_pose` cần người dùng đồng ý). iOS 18.6: không có runtime. 2026-11-23 (row 15b): code khớp board — cột phải rộng có tiêu đề `N Albums` (ẩn khi 0), dòng trên Create `N photos · photos are not moved or copied` (iPhone cài đặt giữ `… in events · … unprocessed` như PH_EventAlbums); Mac có phụ đề toolbar `N events · N photos` / `N albums in Photos · N new events`, số `N albums` theo năm, ảnh hàng 32pt, ô số + stepper. Ảnh `build/intents-loop/row15b/` iPad sáng/tối + Mac sáng/tối + iPhone xem trước. Duo trong đo lại trên sim `Compare Duo` (Duo chung bị Movik chiếm): cột trái 360 ✅, Create x 376 khớp board (rộng 475 vs 471, lệch 4pt do rail); thư viện sim đó không có sự kiện nên chỉ đo trạng thái rỗng. `design-board compare` IP_EventAlbums vô nghĩa: board iPad đã vẽ lại kiểu Mac (FS-21, ngang 1376), app vẫn bố cục cũ |

| AC-26 | album đã tạo tên `2009-03-03 Dublin 1 012`; geocoder sau đó trả tên "Dublin" | lượt cập nhật | không đề xuất lại; album đổi tên `2009-03-03 Dublin 012` (tìm ra trên iPad sim 21/11) | `EventAlbumRenamedPlaceTests.renamedPlaceKeepsAlbum` + iPad sim |

**Chưa chứng minh được:** AC-21 (máy thật). AC-23 (ảnh quyền limited: rút quyền trên sim iOS 26.5 dùng chung có thể phải xoá
máy). AC-24 một phần — đã chụp iPhone 26.5 sáng + tối (cài đặt, xem trước, bỏ một hàng, đang ghi, xong, quay lại, hộp gỡ +
hộp hệ thống), iPad 26.5 sáng (cài đặt + xem trước, xong, quay lại), Duo trong chỉ có dump phần tử (phiên khác chiếm máy lúc
chụp); còn thiếu Duo ngoài, Mac (trang đọc thư viện thật, không có đường demo), iOS 18.6, và `design-board compare`.
Gỡ toàn bộ (AC-20) đã thử trên iPhone sim: một hộp hệ thống "3 albums and one folder", 113 ảnh còn nguyên.
