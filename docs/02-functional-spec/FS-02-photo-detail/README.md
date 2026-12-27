# FS-02 — Photo Detail

`FS-02` · tier C · `Features/Library/PhotoDetailScreen.swift` · `MetadataPanel.swift`
· test `MetadataFormatterTests` · `VideoTransportMathTests` · `VideoTrimMathTests` · `ViewerLoadingTests` · `ViewerStatusTests` · cập nhật 2026-11-23

**Một câu:** màn xem một ảnh hoặc một clip — lật trang, phóng, đọc thông số, và mọi hành động trên tấm ảnh đó.

## Các phần

| # | Phần | Trả lời |
|---|---|---|
| 01 | [Pager và tải ảnh](01-pager-and-image-loading.md) | lật trang, phóng, thang chất lượng ảnh, iCloud, nhường băng thông |
| 01b | [Đóng viewer và bàn phím](01b-closing-and-keyboard.md) | đóng thì lưới tới ảnh vừa xem, Esc, ← / → |
| 02 | [Video](02-video-playback.md) | trạng thái phát, transport, cử chỉ, tua, lưu khung, toàn màn |
| 03 | [Photo Info](03-info-panel-and-metadata.md) | sheet đầy đủ (section *Status*: sao, cờ, *Original · In iCloud*), shutter count, dữ liệu thô; bảng hai dòng trên chrome đã bỏ (2026-11-20) |
| 03b | [Photo Info ở màn rộng](03b-info-inspector.md) | cột bên phải trên iPad ngang và Duo trong, khi nào là cột khi nào là sheet |
| 04 | [Hành động và phụ trợ](04-actions-and-extras.md) | menu ⋯, slideshow, Live Photo, Live Text, panorama, cắt video |
| 05 | [Chọn khung trong burst](05-burst-selection.md) | chọn khung giữ, xoá phần còn lại, gợi ý khung, PhotoKit cho phép gì |
| 06 | [Bản gốc trên iCloud](06-icloud-originals.md) | bản gốc có trên máy chưa, tải có %, chuẩn bị bản gốc trước khi sửa hàng loạt/xuất/Resize/Share, không xuất bản xem trước |
| 07 | [Caption và keyword](07-caption-and-keywords.md) | iOS 27: sửa caption/keyword ở đầu Info và hàng loạt từ chế độ chọn, lọc/tìm/smart album theo keyword Photos, không theo Share |

## Quy tắc

- **Mở viewer theo id của ảnh, không theo vị trí bắt được từ lưới.** Vị trí bắt đầu được hỏi lại từ chính
  nguồn mà viewer dùng. Giữ một số thứ tự sẽ **mở nhầm ảnh** sau khi một ảnh bị xoá khỏi danh sách, còn tra
  lại vị trí ở mỗi lần vẽ sẽ cho **màn hình đen** khi xoá đúng ảnh đang xem.
- **Không hiển thị giá trị không tồn tại.**
- Mọi thứ đắt (giải mã, tải) chỉ chạy cho **trang đang hiện**, không chạy cho trang nạp trước.
- **Viewer có bộ điều phối hành động riêng**: nó là một lớp phủ toàn màn, mà hai nơi cùng bám một trạng thái
  trình bày thì cả hai đều mở — và sheet của màn gốc thắng bằng cách gỡ luôn lớp phủ.
- **Đóng viewer không được làm Library nạp lại** — xem [01](01-pager-and-image-loading.md).
- **Đóng viewer thì lưới tới ảnh vừa xem**; Esc đóng, ← / → lật ảnh — xem [01b](01b-closing-and-keyboard.md).

## Chrome

| Vị trí | Nội dung |
|---|---|
| Trên-trái | nút **X** cao 52pt, **không có gì bên cạnh** — bảng thông tin hai dòng đã bỏ (người dùng 2026-11-20): ngày, máy, phơi sáng nằm trong Info, hàng trên nhường chỗ cho ảnh |
| Trên-phải | **cụm trạng thái**, chỉ khi có điều cần nói ngay: vòng tải / glyph iCloud đứng im, tam giác RAW không đọc được (chạm ra thẻ), ổ server offline (chạm ra ghi chú). Mỗi thứ một hình tròn kính 28pt, vùng chạm 44pt, căn giữa hàng X, lề phải 16pt |
| Đáy | ba vùng kiểu Photos: **Share** tròn trái · viên kính giữa · **Delete** tròn phải |
| Viên kính giữa | Favorite · Info · (ảnh: Markup) · ⋯ — video ẩn Markup và Resize; còn nút Edit mở Video Studio cho tới khi lối vào đó bị bỏ |

- Toàn bộ chrome ẩn khi: **chạm 1 lần** (§8), đang phóng, video đang xem toàn màn, hoặc video đang phát và đã 3 giây không chạm.
- **Một hàng ngang, không phải viên kính căn giữa bằng cách xếp chồng**: viên kính nở theo số hành động của
  tấm ảnh; xếp chồng thì nó đè lên Share và Delete — bảy control đòi 288pt trong khe 234pt của máy 402pt.
- Icon trong viên kính **40×40, padding 4**, kèm bề rộng tối thiểu để máy hẹp bóp lại thay vì tràn.
- Chiều cao thanh đáy được **đo thật**; với video cộng thêm vùng an toàn và **40pt** chừa để transport nằm
  hẳn trên nó.
- **Status bar đi theo chrome**: bình thường vẫn hiện với chữ trắng, chỉ ẩn cùng toàn bộ chrome.

## Cử chỉ

| Cử chỉ | Kết quả |
|---|---|
| Vuốt ngang | lật ảnh |
| Pinch / chạm đôi | phóng; vượt 1,01 lần mới bật kéo bên trong |
| Vuốt xuống | đóng viewer — chỉ nhận khi **hướng xuống rõ ràng** và **chưa phóng** |
| Vuốt lên | mở Photo Info, giống bấm nút Info — sheet, hoặc cột bên phải ở cửa sổ ngang ≥ 700pt ([03b](03b-info-inspector.md)) |
| Giữ tay (ảnh đã chỉnh) | hiện **bản gốc** + nhãn "Original" ([04](04-actions-and-extras.md)) |

## 8. Đợt giống Photos (2026-11-13)

Nguồn: [intent](../../_intents/2026-11-13-viewer-like-photos.md) · bằng chứng
[Photos RE](../../_research/2026-11-13-photos-viewer-loading-re.md) · quyết định `.planboard/viewer-photos`. Thay các dòng
mâu thuẫn ở *Chrome* và *Cử chỉ* phía trên.

**Chạm để ẩn chrome** (D1, D3, D4):
- **Một cờ `chromeHidden` cho cả viewer.** Chạm 1 lần (ảnh hoặc video) đảo cờ. Ẩn: nút X, cụm trạng thái góc trên-phải,
  thanh đáy, transport video, nhãn Live/Original, status bar, vạch home. **Giữ** vòng tải iCloud 22pt, đứng riêng ở
  góc trên-phải, khi đang tải (`ViewerDownloadIndicator` coi chrome ẩn như đang phóng).
- Không còn bảng thông tin cạnh X (bỏ 2026-11-20, `f80e1c09`): sao/cờ đổi từ phím hay menu ⋯ được báo bằng
  **toast** (*★★★★☆ · Picked*, *No Rating* — FS-01.12 §7); sao, cờ và *Original · In iCloud* nằm ở section
  **Status** của Photo Info ([03](03-info-panel-and-metadata.md)).
- Chạm 1 lần đợi nhấn đúp hỏng (≈0,25 s) — nhấn đúp vẫn phóng (ảnh) / tua ±10 s (video).
- Cờ **giữ khi vuốt sang ảnh khác**; mở viewer lần sau thì hiện chrome.
- Phóng to vẫn ẩn chrome như cũ; về 1× thì chrome theo lại cờ.
- Video: chạm **không còn dừng video**; dừng/phát bằng nút ở giữa; đang phát thì chrome tự ẩn sau 3 s như cũ (đặt cờ).
- Thao tác cần chrome (vuốt lên mở Info, phím `i`, menu) vẫn chạy khi đang ẩn; mở Info thì chrome hiện lại.

**Nền** (D2): chrome hiện → nền theo sáng/tối hệ thống (`systemBackground`); chrome ẩn → đen. Chuyển 0,25 s.
Video phát trên nền đen ở cả hai trạng thái (transport của nó vẽ cho nền tối).
Nút kính và cụm trạng thái đọc được trên cả hai nền.
**Vuốt xuống đóng** (như Photos, 2026-11-23, `ViewerDismissDrag`): ảnh theo ngón tay (cả ngang) và nhỏ dần tới 60%;
nền mờ theo khoảng kéo, hết hẳn ở 35% chiều cao (~306pt trên iPhone; ở ngưỡng 140pt còn ~54%), lưới hiện ra phía sau (nền của cover trong suốt); chrome (X, cụm
trạng thái, thanh đáy) mờ nhanh hơn, hết ở 25% quãng đó và không nhận chạm khi đang kéo. Thả quá 140pt hoặc hất
xuống > 900pt/s → đóng, ảnh thu về ô; thả ngắn, hoặc đang đẩy ngược lên > 300pt/s → bật về, nền và chrome trở lại.
Chỉ nhận kéo **xuống, dọc là chính** — vuốt ngang vẫn lật ảnh (AC-17). Reduce Motion: ảnh đứng yên và mờ cùng nền,
không trượt, không co.

**Mở / đóng** (D5): mở từ lưới là ảnh **phóng ra từ ô**; đóng (X hoặc vuốt xuống) thì ảnh **thu về ô của ảnh đang xem**;
ô đó ngoài màn thì lưới cuộn tới trước khi thu (FS-02.01b §1). Mọi màn dùng lưới chung (Library, album, smart album,
On This Day, Hidden, On This iPhone). iOS 17 dự phòng: chuyển cảnh mặc định, vẫn cuộn tới ảnh.
**Kéo-để-đóng của chuyển cảnh zoom hệ thống bị tắt** (`interactiveDismissDisabled`, 2026-11-23): nó nhận kéo theo
mọi hướng và giành cú vuốt phải đầu tiên sau khi mở — vuốt về ảnh trước lại **đóng viewer**. Đóng bằng X hoặc
vuốt xuống của chính viewer; ảnh vẫn thu về ô.

**Tốc độ** (D6, A1–A5):
- Chuẩn bị sẵn **±2** ảnh quanh ảnh đang xem, cỡ màn hình, **đã giải mã** (không giải mã lúc vẽ).
- Ảnh gốc khi phóng to **không vào** cache ảnh màn hình.
- Ảnh về sau khi request đã huỷ vẫn được giữ trong cache → vuốt lại hiện ngay.
- iOS báo thiếu bộ nhớ → xoá ba cache ảnh (viewer, lưới, bìa album).
- Lưới: preheat phía trước theo hướng cuộn — **đã có** qua `UICollectionViewDataSourcePrefetching` của lưới (UIKit báo đúng các ô sắp hiện theo hướng cuộn, warm đúng kích thước ô); không thêm lớp thứ hai (2026-11-14, khi code A5).

**Spec có mà code thiếu** (A6): Esc đóng viewer; *Caption & Keywords…* trong menu ⋯ (iOS 27).

## Tiêu chí nghiệm thu

Phần cũ chưa có AC — xem [README — Việc còn nợ](../../README.md#6-việc-còn-nợ). Đợt §8:

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | ảnh bất kỳ, chrome hiện | chạm 1 lần giữa ảnh | sau ≤ 0,4 s không còn X, cụm trạng thái, thanh đáy, status bar; nền đen | ✅ iPad 26.5 `viewer-chrome-toggle` v1→v2 (2026-11-14); iPhone 26.5 `viewer-chrome-iphone` p1→p2 |
| AC-2 | như AC-1, chrome ẩn | chạm 1 lần | mọi control hiện lại; nền theo sáng/tối | ✅ iPad 26.5 v3→v4; iPhone p3→p4 |
| AC-3 | chrome ẩn | vuốt sang ảnh kế | ảnh kế vẫn ẩn chrome | ✅ iPad 26.5 v2→v3; iPhone p2→p3 |
| AC-4 | ảnh | nhấn đúp | phóng ×2,5, chrome không bật lên giữa chừng | ✅ iPhone 26.5 (2026-11-23) `build/intents-loop/row8/iphone-c/c02-doubletap-zoomed` — 1 s sau nhấn đúp ảnh đã phóng, dump chỉ còn Previous/Next + scroll view (không Close, không thanh đáy); chạm 1 lần `require(toFail:)` nhấn đúp (`ZoomableImageView.swift:118`), ×2,5 = `toggleZoom`; c03 về 1× thì chrome theo cờ |
| AC-5 | video đang phát | chạm 1 lần | video vẫn phát; chrome đảo | ✅ iPad 26.5 (2026-11-23) `build/intents-loop/row8/ipad/p02→p03→p04` — clip đang phát (dump có *Pause*, transport hiện) → chạm → transport + chrome ẩn; p04 thanh tiến độ đã chạy tiếp (video vẫn phát) · iPhone 26.5 log `handleContentTap` (2026-11-14) |
| AC-6 | ảnh iCloud đang tải, chrome ẩn | nhìn góc | vòng tải vẫn hiện | ✅ iPhone 26.5 tối (2026-11-23, `-ShotDexFakeICloud cloud=all,seconds=90`) `build/intents-loop/row8/iphone-h-dark/h04→h06` — phóng (tải bản gốc) → về 1×: vòng trong cụm trạng thái (h05) → chạm ẩn chrome: dump h06 chỉ còn ảnh *Downloading from iCloud, 10 percent* ở (365, 77) |
| AC-7 | giao diện sáng | mở viewer | nền trắng, nút kính đọc được; tối → nền đen | ✅ iPad 26.5 sáng + tối |
| AC-8 | lưới, ô thứ 30 | chạm ô | ảnh phóng ra từ khung ô (iOS 18+) | ✅ iPhone 26.5 (2026-11-23) quay màn hình, khung 47,10→47,50 s `build/intents-loop/row8/video/c-open-sheet.png` — ảnh nở ra từ ô hàng 3 cột 2 giữa lưới tới toàn màn trong ~0,3 s · iPad/Duo: mở được từ lưới (`build/intents-loop/row8/ipad/p01`, `build/intents-loop/row8/duo/keep/033455.png`), khung chuyển cảnh không quay |
| AC-9 | mở ô 5, vuốt tới ảnh 40 (ngoài màn) | đóng | lưới cuộn để ô 40 thấy trọn, ảnh thu về ô 40 | ✅ iPhone 26.5 (2026-11-23) `build/intents-loop/row8/iphone-d/` — mở ảnh hoàng hôn, vuốt phải 35 lần tới ảnh lá 105mm (d02), Close → lưới từ *January 7* cuộn về *January 2, 2025*, dump d03 các ô lá 105mm thấy trọn (y 114…651); thu về ô quay được 1 khung (`build/intents-loop/row8/video/d-close-sheet.png`, ~0,15 s). Lượt này lộ lỗi: vuốt phải đầu tiên sau khi mở **đóng viewer** (kéo-để-đóng của zoom hệ thống) — sửa bằng `interactiveDismissDisabled` (§8 D5), đo lại `build/intents-loop/row8/iphone-g4/` |
| AC-10 | iOS 17/18.6 | mở/đóng | không crash, đóng vẫn cuộn tới ảnh | ⚠️ chưa có sim iOS 17/18.6 trên máy (2026-11-23); nhánh iOS 17 là `fullScreenCover` thường (`PhotoViewerZoom.swift`) |
| AC-11 | `requestDetailImage` với `PHImageManagerMaximumSize` | xong | không có mục nào vào `detailImageCache` | ✅ `ViewerLoadingTests.maximumSizeIsNotACacheableDisplaySize` |
| AC-12 | viewer ở ảnh n | — | ảnh n±1, n±2 đã được yêu cầu preheat cỡ màn hình | ✅ `ViewerLoadingTests.preheatsTwoEachSideNearestFirst` |
| AC-13 | ảnh đã về sau khi request huỷ | mở lại ảnh đó | hiện từ cache, không request mới | ✅ `ViewerDecodedCacheTests.cancelledPageReopensFromTheCacheWithoutARequest` (ảnh thật của sim: lần 2 trả `PHInvalidImageRequestID` và cùng đối tượng ảnh) |
| AC-14 | cache có ảnh | gửi memory warning | ba cache rỗng | ✅ `ViewerDecodedCacheTests.memoryWarningEmptiesTheThreeDecodedCaches` (đầy cả ba → `didReceiveMemoryWarning` → lưới rỗng, viewer và bìa album hỏi lại PhotoKit) |
| AC-15 | lưới cuộn xuống | — | ô sắp hiện được warm trước (prefetch UIKit có sẵn) | đã có — `prefetchItemsAt` |
| AC-16 | viewer, bàn phím | Esc | viewer đóng | ⚠️ code `PhotoDetailScreen.swift` `.onKeyPress(.escape)`; driver `key escape` không tới app trên sim 26.5 (đã biết, `pressesBegan` không thấy Esc) — `build/intents-loop/row8/iphone-c/c04-after-esc` viewer vẫn mở. Cần bàn phím thật |
| AC-17 | viewer vừa mở từ lưới (iOS 18+) | vuốt phải lần đầu | lật về ảnh trước, viewer **không đóng**; vuốt xuống vẫn đóng và thu về ô | ✅ iPhone 26.5 (2026-11-23): trước khi sửa vuốt phải đóng viewer (`build/intents-loop/row8/iphone-d` lượt đầu, `iphone-e`, `iphone-f`); sau `interactiveDismissDisabled` ba lần vuốt phải lật 3 ảnh, vuốt xuống đóng (`iphone-g4/g00…g03`); iPad 26.5 `ipad/p02` lật sang clip trước |
| AC-18 | viewer ảnh hoặc clip, chrome hiện/ẩn | kéo xuống, giữ giữa chừng | ảnh theo ngón tay và nhỏ lại, nền mờ dần cho thấy lưới phía sau, chrome mờ hết trước; thả ngắn → bật về; thả quá 140pt/hất → đóng, thu về ô; Reduce Motion chỉ mờ | ✅ `ViewerDismissDragTests` (8); iPhone 26.5 sáng `build/intents-loop/row8b/iphone-light/b1m-middrag-r1.jpg` (trước khi chỉnh số), tối `iphone-dark/c1m-video-middrag.jpg` + `c2m-photo-middrag.jpg`, đóng `c2-closed.png`, bật về `iphone-light/b3-sprang-back.png`; iPad 26.5 `ipad/p1m-middrag.jpg`. Reduce Motion chỉ ở tầng model |
| AC-19 | Photo Info, ảnh JPEG / HEIC / RAW | xem dòng Format | `JPEG`, `HEIC`, `DNG`, `RAW (ARW)`… — không còn `public.jpeg` | ✅ `FileFormatNameTests` (5); iPhone 26.5 dump `build/intents-loop/row8b/iphone-dark/c3-info.json` Format = JPEG; Mac `build/intents-loop/row8b/mac/m1-viewer-format.png` Format = HEIC |
