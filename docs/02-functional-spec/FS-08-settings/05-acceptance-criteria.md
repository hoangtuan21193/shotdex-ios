# FS-08.05 — Tiêu chí nghiệm thu

`FS-08.05` · cập nhật 2026-12-09

**Một câu:** 19 tiêu chí cho **bố cục theo bề rộng và tìm kiếm**, cộng 5 cho trình sửa widget trên cửa sổ thấp
(AC-20–AC-24, Z4 — **bị thay bởi widget v3**), cộng 22 cho **widget v3** (AC-25–AC-46, §1b); Share có bảng riêng ở [06 §7](06-share-metadata-privacy.md).

## 1. Bảng

| # | Cho | Khi | Thì | Chứng minh |
|---|---|---|---|---|
| AC-1 | bề rộng hệ thống báo là **rộng** | gọi hàm quyết định bố cục | chọn hai cột | ✅ test bố cục: bề rộng rộng → hai cột |
| AC-2 | **hẹp** và **chưa xác định** | gọi hàm quyết định bố cục | chọn một cột cho cả hai — chưa xác định thì không đoán | ✅ test bố cục: hẹp và chưa xác định → một cột |
| AC-3 | iPad 13" ngang 1376×1032, Settings đóng | chạm gear | sidebar trái + detail "Photo Library" phải; hàng detail rộng **≤ 860pt** | ✅ kịch bản `ipad-settings-split` — sidebar `x=26 w=288`, detail từ `x=350`, hàng `x=453 w=800`; [ảnh](../assets/2026-09-22-settings-split-ipad13-landscape.png) |
| AC-3b | iPad 11" **dọc** 834×1210, iOS 18.6 | mở Settings | vẫn split view, không rơi về một cột | ✅ [ảnh](../assets/2026-09-22-settings-split-ipad11-portrait.png) — sidebar 320pt, đủ 9 mục |
| AC-4 | iPhone 402×874 | mở Settings | đúng **12 section** theo thứ tự Photo Library → Privacy, không sidebar | ⚠️ một nửa — thứ tự khoá bằng test; ảnh iPhone 17 Pro 402×874 cho thấy **một cột, không sidebar**, mở đúng ở Photo Library. **Chưa chụp** đủ 12 section (phải cuộn nhiều màn) |
| AC-4b | iPad 13", Settings ở Slide Over (compact) | chụp màn | một cột, không sidebar | ⚠️ chưa có — `Tools/ui-drive` không dựng được Slide Over |
| AC-5 | danh sách mục đầy đủ | dựng danh sách cho cả hai bố cục | hai danh sách **cùng một tập**, không mục nào chỉ có một bên | ✅ test: hai bố cục phủ cùng một tập mục |
| AC-6 | Duo màn trong 951×669, mục Photo Library | chụp màn | sidebar hiện **cả 9 mục không phải cuộn** (mép dưới của Support ≤ 669 − safe area) | ⚠️ chưa có — `Tools/sim-shot` + một kịch bản cho Duo |
| AC-7 | iPad 13" ngang | chọn Support rồi mở một thread | thread hiện **trong detail pane** (mép trái ≥ bề rộng sidebar), Back về danh sách Support chứ không về Photo Library | ⚠️ chưa có |
| AC-8 | iPad 13" ngang, Utilities › Widgets → một widget | kéo dòng giờ trên preview 40pt | anchor **đúng dòng đó** đổi, ảnh nền dịch **0pt**, preview vẫn trong pane | ⚠️ chưa có |
| AC-9 | iPad 13" dọc, đang ở Camera Database | xoay sang ngang | vẫn split và **vẫn ở Camera Database** | ⚠️ chưa có |
| AC-10 | Stage Manager ~1200pt, đang ở Display | thu cửa sổ về cỡ compact | rơi về một cột và **Display là màn đang hiện**; Back về danh sách 12 section | ⚠️ chưa có — driver không đổi được cỡ cửa sổ |
| AC-11 | quyền `.limited`, iPad 13" ngang | mở Settings | detail hiện Access = "Limited Access" + nút Manage, không hàng nào tràn bề rộng detail | ⚠️ chưa có |
| AC-12 | iPad 13" ngang, Settings mở ở mục bất kỳ | bấm **Done** ở toolbar sidebar | toàn bộ Settings đóng, về tab trước đó | ✅ kịch bản `ipad-settings-split` — dump sau Done còn 8 cell, không còn phần tử nào của cột mục |
| AC-13 | iPad 13" ngang, cỡ chữ `.accessibility1` | mở Settings | không nhãn sidebar nào bị cắt, mọi hàng cao ≥ 44pt | ⚠️ chưa có |
| AC-14 | VoiceOver bật, iPad 13" ngang | quét qua sidebar | mỗi mục đọc ra tên + trạng thái "đang chọn" cho mục đang chọn; detail có heading đúng tên mục | ⚠️ chưa có — không có đường tự động |
| AC-15 | Settings mở | gõ `hdr` | kết quả có hàng **"View Full HDR"** kèm dòng phụ "Playback"; `HDR` và `hdr` cho cùng kết quả | ✅ test tìm kiếm không phân biệt hoa thường + test kết quả mang tên mục ở dòng phụ + [ảnh](../assets/2026-09-22-settings-search-iphone16.png) |
| AC-16 | iPhone 402×874, Settings mở | gõ một từ rồi chạm kết quả | cuộn tới đúng hàng, ô tìm kiếm đóng, hàng nháy nền 1,2s | ⚠️ hai phần ba — ảnh iPhone 17 Pro: gõ `hdr` ra hàng "View Full HDR / Playback", chạm vào thì **cuộn tới đúng hàng** trong section Playback và **ô tìm kiếm đóng**. Cái nháy nền 1,2 s vẫn chưa bắt được trên ảnh |
| AC-17 | chỉ mục tìm kiếm của Settings và các section thật | đếm nhãn hàng ở hai nơi | mỗi section có số mục index **bằng** số hàng nó dựng | ✅ test mọi mục đều có chỉ mục + test mỗi mục khai đủ hàng nó vẽ (38 hàng) + test mỗi nhãn hàng cho đúng một mục chỉ mục |
| AC-18 | Settings mở, bố cục bất kỳ | gõ `zzzz` | màn rỗng chuẩn của hệ thống, không phải danh sách rỗng | ✅ ảnh iPhone 17 Pro: gõ `zzzz` cho màn rỗng chuẩn của hệ thống — kính lúp, "No Results for “zzzz”", "Check the spelling or try a new search." |
| AC-19 | iPad 13" ngang | chụp sidebar | 9 mục có đúng ký hiệu, mỗi hàng ≥ 44pt | ✅ kịch bản `ipad-settings-split` (hàng cao **53pt**) + test mỗi mục có biểu tượng riêng |
| AC-20 | (Z4) Duo trong 951×669, Utilities › Widgets → một widget, cỡ Small | mở màn cài đặt design | bản xem trước ghim cao 158pt; ghi lại mép trên danh sách tuỳ chọn (y₀) | ⚠️ chưa có — `Tools/ui-drive` dump + `Tools/sim-shot inner` |
| AC-21 | (Z4) như AC-20 | chạm Large ở dải chọn cỡ | popover mở neo vào ô Large, có bản xem trước Large và hàng chip; bản xem trước ghim vẫn 158pt, mép trên danh sách vẫn y₀ (dịch 0pt); không có sheet toàn màn | ⚠️ chưa có |
| AC-22 | (Z4) popover Large đang mở | kéo dòng giờ 40pt trong popover | anchor của dòng giờ đổi; đóng popover thì bản xem trước Small cho thấy dòng giờ ở vị trí mới, dải chọn cỡ về Small | ⚠️ chưa có — script `widget-arrange.json` thêm biến thể Duo |
| AC-23 | (Z4) Duo ngoài 466×678 | chạm Large | popover như AC-21, nằm trái rail 84pt, không bị cắt | ⚠️ chưa có |
| AC-24 | (Z4) iPhone 402×874 và iPad 13" ngang | chạm Large | không có popover: bản xem trước ghim đổi sang Large như hiện tại | ⚠️ chưa có |

## 1b. Widget v3 (FS-08.04 §3, §5b, §5c · EX-02 §5, §5b)

Nguồn: [intent](../../_intents/2026-12-09-widget-v3-ux.md) · quyết định `.planboard/widget-v3/DECISIONS.md`.
Ảnh test chỉ dùng demo library, không ảnh có mặt người. "Sự kiện mẫu" = lịch sim được seed 3 lịch
(Work, Home, Holidays) với sự kiện cố định ghi trong script.

| # | Cho | Khi | Thì | Chứng minh |
|---|---|---|---|---|
| AC-25 | iPhone 402×874, design có lịch, cỡ Large | mở màn cài đặt design | hàng đầu danh sách là bản xem trước Large 329×345; dải tab 4 mục nằm ngay dưới dòng nhắc chọn dòng; không có dải mini | ✅ `ShotDexUITests/scripts/widget-v3-verify.json` → `build/verify/ui-v3/` `01-top-large` (iPhone 17 26.5, Large qua `-ShotDexWidgetPreviewFamily large`): xem trước cao 345 (y128), không có dải mini, dải tab y606. ⚠️ Chữ AC cũ: giữa dòng nhắc và dải tab giờ là hàng **Size** (AC-51 chốt sau), không phải tab ngay dưới dòng nhắc · **chạy lại 13/12, iPhone 17 26.5:** `ui-v3/01-top-large` ✅ |
| AC-26 | như AC-25 | cuộn danh sách 400pt | bản xem trước khuất; dải mini hiện dính dưới thanh điều hướng, cao ≥ 44pt, chứa ảnh thu nhỏ khớp mặt widget; mép trên nội dung tab ≤ y của dải mini + chiều cao dải | ✅ `ShotDexUITests/scripts/widget-v3-verify.json` → `build/verify/ui-v3/` `02-scrolled`: cuộn 400pt → xem trước khuất; dải mini y116 cao **60** (≥44), ảnh thu nhỏ 59×44 khớp mặt widget; mép trên nội dung (hàng Days) y175 ≤ 116+60 · **chạy lại 13/12, iPhone 17 26.5:** `ui-v3/02-scrolled` (mini y116 cao 60) ✅ |
| AC-27 | dải mini đang hiện | chạm dải mini | danh sách cuộn về đầu, bản xem trước to hiện đủ 345pt, dải mini ẩn | ✅ `ShotDexUITests/scripts/widget-v3-verify.json` → `build/verify/ui-v3/` `03-back-top`: chạm dải mini → mini ẩn, xem trước hiện đủ 345 (y116–461). Ghi chú: dừng cách đỉnh 12pt so với lúc mở (y128) · **chạy lại 13/12, iPhone 17 26.5:** `ui-v3/03-back-top` ✅ |
| AC-28 | design bất kỳ, tab Content | chạm dòng giờ trên bản xem trước | dòng giờ được chọn và tab đổi sang **Layout**; chạm nền (bỏ chọn) thì tab vẫn là Layout | ✅ `ShotDexUITests/scripts/widget-v3-verify-2.json` → `build/verify/ui-v3b/` `06-time-selected`: chạm dòng giờ → `Time selected` + Done, tab **Layout** chọn; `07-background-tap`: chạm nền bỏ chọn → tab vẫn Layout · **chạy lại 13/12, iPhone 17 26.5:** `ui-v3b/06,07,08`: Time selected → Layout; chạm nền → bỏ chọn, vẫn Layout; Date selected ✅ |
| AC-29 | tab Content, Calendar tắt | bật công tắc Calendar | hiện ngay dưới công tắc: kiểu Events/Month, Days 1·2·3·7, Calendars, quyền lịch; Weather/Time/Date không đổi vị trí | ✅ `build/verify/AC-29-calendar-off.png`, `AC-29-calendar-on.png` (MCP, iPhone 26.5): bật Calendar → Style, Days hiện ngay dưới công tắc; Time/Date không đổi chỗ. (ui-drive chạm theo nhãn không bật/tắt được Toggle — chạm phần chữ) |
| AC-30 | iOS 26.5 **và** 18.6 | mở màn cài đặt và cuộn như AC-26 | cùng tập điều khiển ở cả hai bản (tab, mini, dòng nhắc chọn dòng, nút cỡ); không control nào nằm dưới thanh điều hướng | ⚠️ chưa chứng minh được — máy không còn runtime iOS 18.6 (`simctl list` chỉ có 26.5 / 27.x); tải runtime 7–10 GB cần user đồng ý |
| AC-31 | Duo trong 951×669 iOS 27.1 | mở màn cài đặt, chọn cỡ **Tall** | bản xem trước Tall 334×550 vẽ trong danh sách, cuộn được; dải cỡ có Small·Medium·Large·Tall, **không** có Extra Large; không có popover | ✅ `build/verify/AC-31-duo-inner-tall.png` (+ `.json` dump) — Duo 27.1, launch arg `-ShotDexWidgetPreviewFamily tall` (DEBUG; ui-drive không chọn được mục menu SwiftUI trên Duo); menu Size liệt kê Small·Medium·Large·Tall, không Extra Large |
| AC-32 | widget Events, Days = 2, sự kiện mẫu: hôm nay 09:30–10:00 và 14:00–15:00, mai cả ngày + 08:00 | dựng mặt widget ở mốc 11:00 hôm nay, cỡ Large | thứ tự dòng: `TODAY`, 14:00; `TOMORROW`, cả-ngày, 08:00; sự kiện 09:30 **không** có | ✅ `CalendarAgendaTests/finishedEventsLeaveAndTomorrowFollows` (11:00: TODAY · review; TOMORROW · birthday, drive; standup 09:30 không có) |
| AC-33 | Days = 7, có ngày thứ 3 không có sự kiện | dựng danh sách | ngày đó không có tiêu đề; ngày thứ 4 theo ngay sau ngày thứ 2 | ✅ `CalendarAgendaTests/anEmptyDayIsLeftOut` |
| AC-34 | 9 sự kiện trong khoảng, cỡ Small chỉ đủ 3 dòng | dựng mặt widget | 2 dòng sự kiện + dòng `+7 more` (đếm cả sự kiện ngày sau); không dòng nào tràn khung | ✅ `CalendarAgendaTests/whatDoesNotFitIsCountedInTheLastRow` (9 sự kiện, **3** dòng → 2 sự kiện + `+7 more`, không tiêu đề TODAY), `onlyTodaysHeadingGivesWayWhenTheListIsCut` (vừa chỗ thì giữ TODAY; ngày mai giữ tiêu đề); `widget-ac34-small.json` → `build/verify/ac34-small/AC-34-small.png` (13/12, sim có 10 sự kiện; Small có giờ + ngày + Music ở vị trí khác: lịch nằm trong khoảng trống trên giờ, `Founding Day` + `+5 more`, không TODAY, không chồng), cùng `ac34-large` (4 sự kiện + `+2 more` giữa giờ và ngày) và `ac34-medium` (chỉ `+7 more`: dòng dài nhất chạm cột của giờ); `PhotoWidgetReviewFixTests/theListGetsTheGapAroundItsAnchor`; `PhotoWidgetReviewFixTests/theCalendarListLeavesRoomForTheBlocksAnchoredElsewhere`. Lần chụp đầu (`ac34b`) lộ lỗi: danh sách xin dòng theo cả chiều cao widget, 7 sự kiện đè lên giờ/ngày/Music — đã sửa, khối lịch trừ chiều cao các khối đặt chỗ khác. Sửa code 13/12: TODAY nhường chỗ khi danh sách bị cắt |
| AC-35 | người dùng ẩn lịch Holidays | dựng danh sách | không sự kiện nào của Holidays; thêm lịch mới "Trips" sau đó thì sự kiện của Trips có mặt | ✅ `CalendarAgendaTests/hiddenCalendarsAreLeftOutAndNewOnesShow` (ẩn holidays; trips mới vẫn hiện — lưu tập **ẩn**, không phải tập chọn) |
| AC-36 | widget đã đặt trên sim, quyền lịch Allowed, ShotDex **không chạy** (đã kill) | thêm sự kiện 30 phút tới bằng app Lịch | widget hiện sự kiện đó trong ≤ 30 phút mà ShotDex không được mở | ⚠️ chưa có — sim-shot trước/sau; **máy thật chưa thử** |
| AC-37 | widget Events ở 23:59 hôm nay, ShotDex không chạy | dòng thời gian sang 00:00 | tiêu đề đầu là `TODAY` của ngày mới, không còn sự kiện hôm qua; không cần nạp lại (mốc nửa đêm có trong dòng thời gian) | ✅ `CalendarAgendaTests/midnightIsAnEntryAndStartsANewToday` (23:59 → mốc 00:00 trong dòng thời gian; TODAY mới chỉ còn morning) |
| AC-38 | quyền lịch **Denied** hoặc Not Requested | dựng widget Events | widget nói lịch đang tắt (như hiện tại); widget **không** gọi xin quyền; Settings hiện Open Settings / Allow | 🟡 widget không gọi xin quyền: `grep requestFullAccessToEvents ShotDexWidget WidgetShared` = 0 (chỉ `CalendarSnapshotWriter` trong app, sau nút Allow); `PhotoWidgetFace` vẽ `Calendar access is off` khi `hasAccess == false`. ⚠️ chưa chụp widget lúc Denied |
| AC-39 | album 60 ảnh, Change Photo = 15 Minutes, Order = In Order | tính khung ở 10:00, 10:14, 10:15 | 10:00 và 10:14 cùng khung *k*, 10:15 là *k+1* | `WidgetSharedTests/everyPeriodTurnsOnItsMarkFromMidnight` |
| AC-40 | Order = Random, 48 khung | tính khung cho 48 chu kỳ liên tiếp | đủ 48 khung khác nhau, không lặp; cùng design id cho cùng dãy ở hai lần gọi | `WidgetSharedTests/randomOrderShowsEveryFrameOnceAndIsFixedBySeed` |
| AC-41 | album 200 ảnh đã giữ 48 | app làm mới một lần | còn đúng 48 khung, ≤ 12 khung thay bằng ảnh chưa giữ; sau đủ lần làm mới mọi ảnh đều từng được giữ; tổng dung lượng thư mục ≤ 24 MB (48 × ~450 KB — khung 1600px giữ cho rõ, xem `WidgetImageRenderer.maxPixels`; con số 8 MB cũ tính theo khung 1000px) | `WidgetSharedTests/aBigAlbumIsWalkedTwelveAtATime`, `albumSelectionDropsDeletedAndTakesNewPhotosFirst`; dung lượng ⚠️ chưa đo |
| AC-42 | On This Day, cỡ Tall trên Duo trong, 6 năm có ảnh ngày này | dựng widget | lưới 6 ô, mỗi ô một năm có nhãn năm; 3 năm thì 3 ô lấp đủ khung không chừa ô trống | 🟡 `WidgetSharedTests/sixYearsGiveSixTilesOneEach`, `yearGridRowsAreAlwaysFull` (luật lưới); ⚠️ chưa sim-shot widget thật trên Home Duo |
| AC-43 | design có kiểu chung SF Pro, chưa ghi đè dòng nào | chạm dòng ngày trên bản xem trước, tab Text & Color, chọn Typeface **New York** | dòng ngày vẽ New York, giờ/lịch vẫn SF Pro; hàng đầu tab ghi "Date"; mở lại app vẫn giữ | ✅ `WidgetSharedTests/aLineKeepsItsOwnTypefaceUntilItFollowsTheWidgetAgain`; sim iPhone 26.5: chọn dòng Date giữ tab Text & Color, tiêu đề "DATE", đổi màu cam chỉ dòng ngày đổi |
| AC-44 | Date đã ghi đè New York | bấm Done (bỏ chọn), đổi kiểu chung sang **Avenir** | giờ và lịch thành Avenir, ngày **vẫn** New York; chạm lại dòng ngày, bấm **Use Widget Style** → ngày thành Avenir | ✅ `aLineKeepsItsOwnTypefaceUntilItFollowsTheWidgetAgain`, `anEmptyLineStyleIsNotStored`; sim: Use Widget Style trả dòng ngày về kiểu chung |
| AC-45 | Weather bật, lần lấy gần nhất cách 2 giờ 59 phút / 3 giờ 1 phút | app vào foreground | 2:59 → **không** gọi WeatherKit; 3:01 → gọi đúng **1** lần dù có 3 widget đặt | ✅ `PhotoWidgetDataTests/weatherIsFetchedEveryThreeHoursNotSooner` (2:59 không, 3:01 có); một file `weather.json` chung cho mọi widget; gọi lỗi thì chờ 30 phút mới thử lại; ở nền hẹn lại đúng 3 giờ sau lần đọc (`backgroundRefreshIsAskedForThreeHoursAfterTheLastReading`), tác vụ nền thật chưa chạy được trên sim |
| AC-46 | WeatherKit trả lỗi (quota/capability), lần lấy tốt cuối cách 7 giờ | dựng widget có giờ + ngày + thời tiết | giờ và ngày vẽ bình thường; dòng thời tiết ghi "Weather out of date"; mặt widget có dòng **Apple Weather** khi đang hiện số | 🟡 `PhotoWidgetDataTests/aReadingGoesStaleRatherThanLying` (5 giờ còn số, 7 giờ hết hạn); dòng Apple Weather trong `PhotoWidgetFace.weatherRow`; ⚠️ chưa sim-shot có số — sim không có capability WeatherKit; Lock Screen accessory chưa có dòng ghi công |
| AC-47 | design mới, ảnh bầu trời sáng | mở tab Photo | nhóm Effects có Apply To = Whole Photo, Brightness = −10, Blur = Off; **không** còn hàng Dim Photo | ✅ `PhotoWidgetDataTests/effectsStartAtMinusTenOverTheWholePhoto`; `build/verify/AC-47-effects-default.png` (iPhone 26.5) |
| AC-48 | Apply To = Whole Photo | kéo Brightness tới **−40**, Blur tới **60** | bản xem trước tối và mờ cả khung ngay khi kéo; widget sau lần làm mới vẽ y hệt (so ảnh xem trước với ảnh widget, sai khác ≤ 2%) | 🟡 `build/verify/AC-48-whole-photo.png` — xem trước tối + mờ cả khung ngay khi kéo; widget dùng cùng `PhotoWidgetEffectLayer`; ⚠️ chưa so ảnh widget thật trên Home |
| AC-49 | giờ ở trên, ngày ở dưới, cách nhau 200pt; Apply To = **Behind Text**, Blur 80, Brightness −30 | dựng widget | chỉ hai mảng sau giờ và sau ngày bị mờ/tối, viền mềm; điểm ảnh ở giữa hai dòng giữ nguyên pixel gốc; kéo ngày lên sát giờ thì hai mảng hoà làm một, không có vệt tối gấp đôi | 🟡 `build/verify/AC-49-behind-text.png` — mảng mềm sau từng dòng, dòng sát nhau hoà một mảng, trời/mặt trời giữ nét; ⚠️ chưa đo pixel giữa hai dòng cách 200pt, chưa xem trên widget thật |
| AC-50 | màu chữ Smart, ảnh có độ sáng dưới chữ 0,50 | Brightness **+40** | độ sáng đo được = 0,70 > 0,62, chữ chuyển **đen**; Brightness −10 thì 0,45, chữ **trắng** | ✅ `PhotoWidgetDataTests/smartColourMeasuresThePhotoAfterBrightness` (0,5 +40 → 0,70; −10 → 0,45) |
| AC-51 | iPhone 402×874, design có giờ + ngày + lịch, tab Photo | mở màn cài đặt, dump phần tử | đúng **một** điều khiển phân đoạn (dải tab); cỡ là hàng menu "Size · Medium" ngay dưới bản xem trước, trên dải tab; không có hàng chip; Source, Apply To là hàng menu; chạm dòng ngày → dòng chữ dưới xem trước ghi "Date selected" + Done | ✅ `ShotDexUITests/scripts/widget-v3-verify-2.json` → `build/verify/ui-v3b/` `04-medium-top`: đúng **1** `segmentedControl`; hàng menu `Size · Medium` y346, dưới xem trước và trên dải tab (y419); `05-photo-tab`: Apply To, Source là nút menu, không hàng chip; `08-date-selected`: `Date selected` + Done · **chạy lại 13/12, iPhone 17 26.5:** `ui-v3b/04-medium-top` (1 segmentedControl y396, Size y326) ✅ |

## 1c. Dòng Music (FS-08.04 §5e)

Nguồn: [intent](../../_intents/2026-12-12-widget-music-line.md). Sim không có Apple Music, nên phần điều
khiển thật chỉ chứng minh được trên máy thật.

| # | Cho | Khi | Thì | Chứng minh |
|---|---|---|---|---|
| AC-52 | design mới | đọc giá trị mặc định | `showsMusic == false`; widget không có dòng Music | ✅ `PhotoWidgetMusicTests.aNewDesignHasNoMusicLine` |
| AC-53 | settings có `showsMusic = true`, lưu rồi đọc lại; một bản JSON không có khoá `showsMusic` | decode | bản 1 giữ `true`; bản 2 decode được, `showsMusic == false`, các trường khác giữ nguyên | ✅ `PhotoWidgetMusicTests.theMusicSwitchSurvivesARoundTrip`, `aDesignSavedBeforeMusicStillDecodes` |
| AC-54 | design bật Music | lấy danh sách thành phần | `.music` có trong `PhotoWidgetComponent.components`, kéo/đổi cỡ như mọi thành phần (anchor và scale lưu theo `"music"`) | ✅ `PhotoWidgetMusicTests.theMusicLineIsAPieceLikeAnyOther` |
| AC-55 | bài "Golden Hour" dài 200 s, đang ở 150 s, đang phát | tính lần vẽ lại kế tiếp lúc t | bài hết lúc t + 52 s (50 s + 2 s chờ Music sang bài) nhưng hẹn vẽ lại ở t + 15 phút (hạn mức WidgetKit); bài 30 phút từ đầu → t + 30 phút 2 s; đang dừng hoặc không có bài → không hẹn theo bài (dùng nhịp thường) | ✅ `PhotoWidgetMusicTests.thePlayingSongEndsAtItsRemainingTime`, `songRedrawsWaitAtLeastFifteenMinutes`, `aPausedOrUnknownSongSetsNoReload` |
| AC-56 | trạng thái: quyền từ chối · quyền chưa hỏi · không có bài · bài không tên · bài có tên | dựng nội dung dòng Music | lần lượt "Music Access Needed" · "Tap to Allow", không nút · như trên · "Not Playing" · "Apple Music" + nút Phát · "Apple Music" · tên + nghệ sĩ + 3 nút | ✅ `PhotoWidgetMusicTests.withoutAccessTheLineAsksAndHasNoButtons`, `nothingQueuedOffersPlay`, `aSongWithNoNameIsAppleMusic`, `aSongShowsTitleArtistAndThreeButtons`, `aLineAskingForAccessOpensWidgetSettings` |
| AC-57 | cỡ Small, Music bật | dựng dòng Music | chỉ nút Phát/Dừng; Medium trở lên có đủ 3 nút | ✅ `PhotoWidgetMusicTests.aSmallWidgetKeepsOnlyPlayPause` |
| AC-58 | iPhone 402×874, tab Content | bật công tắc Music | thẻ Music hiện dưới Weather, có hàng Music Access; hàng Music Access ghi Allowed sau khi cho phép; bản xem trước có một hàng "Golden Hour" · "Sample Song" với 3 nút bên phải chữ | ✅ `widget-music.json` · `build/verify/AC-58-music-card.png`, `AC-58-music-preview.png` (iPhone 17 26.5, 12/12) · **chạy lại 13/12, iPhone 17 26.5:** `music-r2/m1,m2` ✅ |
| AC-59 | quyền Media Library chưa hỏi | mở app, rồi vào cài đặt widget, chưa bật Music | **không** có hộp hỏi quyền; chỉ khi bật Music mới hỏi | 🟡 code: hỏi chỉ trong setter của công tắc (`contentToggle onTurnOn`); chưa chụp được lần hỏi đầu (sim đã cho phép từ lượt trước) |
| AC-60 | máy thật, Apple Music đang phát | bấm Sau trên widget ở Home Screen | Music sang bài kế, app ShotDex không mở, widget hiện tên bài mới trong ≤ 2 s | ⚠️ chưa có (cần máy thật) |
| AC-61 | iPad 1376×1032 | bật Music | thẻ Music trong cột 720, icon ô màu hồng như các thẻ khác | ✅ `widget-music-ipad.json` · `build/verify/music-ipad/AC-61-ipad-music-card.png` (iPad Pro 13 26.5; thẻ trong cột 720, ô hồng; chụp lúc công tắc còn tắt — driver không chạm được công tắc) |


## 1d. Sửa sau review widget v3 (FS-08.04 §5b, §5d · 2026-12-13)

Lỗi review đã sửa, viết thành AC để không quay lại.

| # | Cho | Khi | Thì | Chứng minh |
|---|---|---|---|---|
| AC-62 | hai khối cùng cột, khối dưới chạm khối trên | xếp mặt widget | khối dưới nằm ngay dưới khối trên, không đè; khối khác cột giữ nguyên chỗ | ✅ `PhotoWidgetReviewFixTests.aBlockThatMeetsOneAboveItIsPushedJustBelowIt`, `blocksInDifferentColumnsAreLeftWhereTheyAre`, `blocksThatDoNotTouchAreNotMoved`, `aChainOfThreeIsUntangledInOrder` |
| AC-63 | khối bị đẩy quá mép dưới | xếp mặt widget | khối trượt lên nằm trong widget, đẩy khối trên lên theo | ✅ `PhotoWidgetReviewFixTests.aBlockPushedPastTheBottomSlidesBackUpAndPushesTheOneAbove`, `anAnchorPlacesABlockInTheRoomLeftOver` |
| AC-64 | dòng lịch "Hi" và một tên sự kiện dài, giới hạn 100pt | vẽ dòng | dòng ngắn rộng < 40pt; dòng dài cắt "…", không vẽ quá 101pt | ✅ `PhotoWidgetReviewFixTests.aRowIsAsWideAsItsTextAndALongOneIsCutAtTheLimit` (đếm pixel) |
| AC-65 | album có ảnh chụp 2019 mới bỏ vào | làm mới widget | ảnh đó tính là "mới thêm"; lần đầu (chưa có danh sách) không ảnh nào mới; ảnh bị gỡ không mới | ✅ `PhotoWidgetReviewFixTests.aPhotoNotInTheLastListIsNewHoweverOldItsCaptureDate`, `withNoEarlierListNothingCountsAsNew`, `aPhotoRemovedFromTheAlbumIsNotNew` |
| AC-66 | màu Smart, khối neo góc trên trái | đo độ sáng | đo vùng nửa rộng × 0,4 cao ở góc đó, không phụ thuộc kích thước đo được | ✅ `PhotoWidgetReviewFixTests.theSmartColourIsJudgedWhereTheAnchorPutsTheBlock` |
| AC-67 | thanh trượt widget | đọc số | Brightness "−10%", Blur "Off"/"50%", Zoom "100%"; cỡ chữ "34 pt" | ✅ `PhotoWidgetReviewFixTests.relativeValuesReadAsPercentages`, `textSizesReadInPoints`; `widget-review-fixes.json` → `build/verify/review-fixes/r3-effects`, `r4-text-sizes` |
| AC-68 | chọn một dòng, tab Layout | đo cụm nút di chuyển | mỗi nút 44×44pt | ✅ `widget-review-fixes.json` → `review-fixes/r1-selected.json`: Move up 44×44 @179,578; Move left 44×44; Center 44×44 |

## 1e. Thư viện widget (FS-08.04 §2, §2b · EX-02 §3 · 2026-12-25)

| # | Cho | Khi | Thì | Chứng minh |
|---|---|---|---|---|
| AC-69 | có 3 widget đã lưu | mở Utilities | nhóm Create có hàng **Widgets**, số 3; chạm mở thư viện. Settings không còn hàng Widgets và tìm "widget" trong Settings không ra gì | ✅ `SettingsSearchTests.settingsHasNothingAboutWidgets`, `SettingsLayoutTests`; `widget-library.json` trên iPhone |
| AC-70 | thư viện có widget Calendar và Music | mở thư viện | mỗi hàng vẽ mặt thật của nó, tên, và các phần nó mang; dòng phụ trùng tên thì không vẽ | ✅ `WidgetLibraryTests.theSecondLineListsThePartsUnlessItRepeatsTheName`; `widget-library.json` trên iPhone, ảnh iPad và Duo màn ngoài |
| AC-71 | màn New Widget vừa mở | chưa chọn gì | ✓ tắt; chọn một phần thì ✓ bật và mặt widget hiện phần đó; ✕ không tạo gì | ✅ `widget-library.json` trên iPhone, ảnh iPad và Duo màn ngoài |
| AC-72 | chọn Calendar và Music | bấm ✓ | widget mới có đúng hai phần đó, không giờ, không ngày, không ảnh, tên "Calendar and Music"; màn sửa mở ra | ✅ `WidgetLibraryTests.aNewWidgetCarriesExactlyTheChosenParts`; `widget-library.json` |
| AC-73 | chọn Photo | bấm ✓ | màn sửa mở sẵn bộ chọn ảnh; đóng bộ chọn mà không lấy ảnh thì widget vẫn còn, nền đen | ✅ `widget-library.json` (bước 6 và 7) |
| AC-74 | hai widget đã lưu | sửa cái này (phần, màu, nguồn ảnh) | cái kia không đổi một giá trị nào | ✅ `WidgetLibraryTests.editingOneWidgetLeavesTheOthersAlone` |
| AC-75 | giữ widget ngoài Home Screen | bấm Edit Widget | chỉ có một mục Widget, liệt kê mọi widget đã lưu theo thứ tự trong app, kèm ảnh thu nhỏ | ✅ `widget-home-choose.json` trên Home Screen của iPhone 17 (iOS 27.0) |
| AC-76 | đặt hai widget, chọn Calendar và Music | nhìn Home Screen | mỗi cái đúng nội dung của mình, cùng lúc | ✅ `widget-home-place-two.json` rồi `widget-home-choose.json`: Calendar ở trên, Calendar and Music ở dưới |
| AC-77 | widget nhạc thiếu quyền | chạm "Tap to Allow" | app mở Utilities › Widgets, trên iPhone, iPad và Duo | ✅ `IntentRoutingTests.aWidgetAskingForMusicOpensTheWidgetList`; iPhone: chạm widget thật (`widget-home-tap-delete.json`); iPad và Duo màn ngoài: mở link `shotdex://widget-settings` |
| AC-78 | xoá widget đang đặt ngoài Home Screen | xác nhận xoá | ngoài đó vẽ widget đầu tiên còn lại; ảnh và ảnh thu nhỏ của cái đã xoá bị dọn | ✅ `WidgetLibraryTests.deletingAWidgetTakesItsPicturesWithIt`, `aPlacedWidgetFallsBackToTheFirstOneLeft`; `widget-home-tap-delete.json` |
| AC-79 | từ chối quyền nhạc lúc bấm ✓ | widget Music được tạo | widget vẫn được lưu, mặt nói "Music Access Needed", màn sửa có nút Open Settings | ✅ thu hồi quyền nhạc rồi tạo Calendar and Music trên iPad: widget được lưu, màn sửa có Open Settings |

**Đường hỏng có trong bảng:** quyền lịch bị từ chối (AC-38), qua nửa đêm khi app không chạy (AC-37), app bị
kill (AC-36), quá nhiều sự kiện (AC-34), WeatherKit từ chối (AC-46). **Chưa có AC**: album bị xoá giữa chừng, quyền ảnh `.limited` khi
chọn album, đầy bộ nhớ khi chép 48 ảnh — viết khi tới bước code của phần ảnh (FS-08.04 §5b đã mô tả hành vi).

## 2. Chưa chứng minh được

- **Đầy đủ:** AC-1, AC-2, AC-3, AC-3b, AC-5, AC-12, AC-15, AC-17, AC-19.
- **Một phần:** AC-4, AC-16.
- **Chưa chạm:** AC-6, AC-7, AC-8, AC-9, AC-11, AC-13, AC-18; —. Thư viện widget (AC-69–AC-79): đủ, trừ màn trong Duo chưa nhìn trên máy (simulator đang gập, không mở được bằng lệnh). Widget v3 (AC-25–AC-68): 🟡 AC-38, 42, 46, 48, 49, 59; ⚠️ AC-30 (thiếu runtime 18.6), AC-36, AC-60 (máy thật).
- **Bị thay:** AC-20–AC-24 (Z4) — thay bởi AC-31 khi bản xem trước cuộn được (FS-08.04 §3, chốt bỏ popover 2026-12-09).
- **Không có đường tự động:** AC-4b (Slide Over), AC-10 (Stage Manager), AC-14 (VoiceOver) — chứng minh
  bằng hàm thuần cộng một ảnh chụp tay.
- Các mục khác của FS-08 (index, notifications, phần còn lại của widget, playback…) **chưa có AC nào** — xem
  [README — Việc còn nợ](../../README.md#6-việc-còn-nợ).

## 3. Hai chỗ chứng minh còn hở

1. **Dump baseline của AC-4 không có.** Ba lượt `Tools/ui-drive` đầu chết: một lượt mất kết nối khi `dump`
   đi qua cả cây, hai lượt sau bị giết vì hai lượt driver chạy chồng nhau xoá
   file kịch bản dùng chung của nhau. Luật rút ra: **một lượt driver chỉ chạy một lần một**, và script iPad
   **không được mở đầu bằng bước xoay máy** (bước đó treo hơn 9 phút — đặt máy sẵn hướng cần chụp).
2. **Cú nháy 1,2s chưa bắt được trên ảnh.** Mọi đường chụp ở đây mất hơn một giây để trả về nên khung hình
   luôn rơi sau khi nháy đã tắt. Muốn ảnh thì phải quay lệnh quay màn hình của trình giả lập rồi cắt khung — máy này
   chưa có công cụ cắt video.
