# FS-26 — Màn hình ngoài: ảnh trên màn lớn, iPad làm bàn điều khiển

`FS-26` · tier B (màn chiếu), D (bàn trình chiếu) · `ShotDex/App/ExternalDisplay/` (scene màn ngoài + `ExternalDisplayModel`), `ShotDex/Domain/ExternalDisplay/ExternalProjection.swift` (luật §4), `ShotDex/Features/ExternalDisplay/` (màn chiếu) · Viewer, Editor, Compare,
Slideshow, Video Studio phát "đang chiếu gì" · `ShotDexTests/ExternalDisplayProjectionTests.swift`, `ShotDexTests/ExternalViewerProjectionTests.swift`, `ShotDexTests/ExternalSlideshowTests.swift`, `ShotDexTests/ExternalStudioProjectionTests.swift` · cập nhật 2026-11-26 (row 28i)

**Một câu:** cắm cáp hoặc AirPlay Screen Mirroring, màn ngoài chỉ hiện ảnh tràn khung trên nền đen, đi theo việc đang
làm trên iPad (Viewer, Compare, Slideshow); iPad giữ nguyên giao diện và thành bàn điều khiển.

Nguồn: [intent 2026-11-23-ipad-external-display](../_intents/2026-11-23-ipad-external-display.md) (câu 1–5 chốt 2026-11-26; câu 1–2 chọn trên canvas, row 30c) ·
quyết định 2026-09-30 ([user-wishes](../_intents/2026-09-30-user-wishes-research.md) chốt 6: một scene màn ngoài cho iPad,
iPhone cắm cáp và Duo) · khung iPad [FS-21](FS-21-ipad-mac-style/README.md) · Viewer [FS-02 §8](FS-02-photo-detail/README.md) ·
Slideshow [FS-02.04 §7](FS-02-photo-detail/04-actions-and-extras.md) · Compare [FS-01.08](FS-01-library/08-compare.md) ·
board iPad `IP_ExternalDisplay` (iPad, state `showing`·`zoomed`·`menu`·`blank`·`slideshow`·`disconnected`), `IP_ExternalScreen` (màn ngoài 1920×1080, content `photo`·`zoomed`·`info`·`editor`·`compare`·`videoStudio`·`blank`),
iPhone `PH_ExternalDisplay`, Duo trong `DI_ExternalDisplay` · Video Studio [FS-12](FS-12-video-studio/README.md).

## 1. Người dùng cần gì

Người chụp ngồi với khách trước TV 55" hay màn 27", cầm iPad: tìm ảnh, zoom vào mắt, so hai tấm, chạy slideshow —
khách chỉ thấy ảnh, không thấy lưới, toolbar hay những ảnh người chụp lướt qua. Người chấm màu muốn xem bản đang sửa
trên màn lớn đã cân màu trong khi tay vẫn kéo slider trên iPad. Người dựng video xem bản dựng trên TV trong khi vẫn kéo
timeline trên iPad.

## 2. Phạm vi

**Có:** màn chiếu cho Viewer (ảnh và video), Compare (màn A/B), Slideshow; menu External Display; làm đen màn ngoài; rút/cắm lại cáp; iPad, iPhone USB-C, Duo cắm cáp; cáp
USB-C/HDMI và AirPlay Screen Mirroring.

**Cố ý không có:**
- Trình sửa ảnh, Video Studio, Quick Video: đã bỏ khỏi app 2026-12-27; các dòng "đã bỏ" bên dưới chỉ mô tả code chưa xoá.
- Lưới thư viện trên màn ngoài — màn ngoài là chỗ của ảnh, không phải chỗ làm việc.
- Mac — Mac có nhiều màn hình thật, cửa sổ kéo sang màn nào cũng được.
- Điều khiển trên màn ngoài (màn ngoài không nhận chạm, không con trỏ).

## 3. Ba cách hệ thống nối màn ngoài

| Cách nối | ShotDex làm gì |
|---|---|
| Cáp, Stage Manager tắt hoặc đang mirror | hệ thống trao cho ShotDex một scene **không tương tác** trên màn ngoài khi ShotDex ở trước; ShotDex vẽ màn chiếu vào đó |
| AirPlay Screen Mirroring (Apple TV, TV có AirPlay) | như cáp |
| Stage Manager **Extend** (iPad có Stage Manager màn ngoài) | không có màn chiếu; màn ngoài là bàn làm việc thứ hai; cửa sổ ShotDex kéo sang đó theo bố cục [FS-21 01b §1](FS-21-ipad-mac-style/01b-windows-and-access.md); không có nút External Display |

- ShotDex ra nền (Home, đổi app) → hệ thống mirror lại iPad như thường; quay lại → màn chiếu hiện lại đúng nội dung cũ.
- Nút AirPlay trong điều khiển video ([FS-02.02](FS-02-photo-detail/02-video-playback.md)) giữ nguyên: gửi riêng video,
  không cần mirror.
- **Không có mục "Mirror iPad"** (spike row 28d, Claude quyết 2026-11-26): iOS không có API công khai để app trả một
  scene màn ngoài đang nối lại cho hệ thống mirror — scene vai `windowExternalDisplayNonInteractive` do hệ thống tạo và
  huỷ, app không từ chối được nó lúc đang chạy; ẩn cửa sổ của scene là hành vi không có tài liệu (đen hay mirror tuỳ bản
  iOS). Muốn mirror: **về Home** (hệ thống mirror lại ngay, §3 trên). Che màn ngoài dùng Blank Display. Còn một kiểm
  trên máy thật để xem ẩn cửa sổ có mirror không (`-ShotDexExternalMirrorSpike`, REAL_DEVICE_CHECKS §C); nếu có thì
  mở lại câu này, không thì đóng hẳn.
- **Cách cài (row 28d):** `ShotDexAppDelegate` (`@UIApplicationDelegateAdaptor`) trả `ExternalDisplaySceneDelegate`
  chỉ cho vai `windowExternalDisplayNonInteractive` (`ExternalDisplaySceneRouting`), mọi vai khác để SwiftUI tự lo —
  Stage Manager Extend kéo cửa sổ sang màn ngoài là vai `windowApplication`, nên không bao giờ thành màn chiếu (AC-12).
  Không cần sửa Info.plist (scene manifest do build setting `INFOPLIST_KEY_UIApplicationSceneManifest_Generation`
  sinh). Scene nối → `ExternalDisplayModel.displayConnected` (điểm ảnh thật của màn), ngắt (rút cáp hoặc ShotDex ra
  nền) → `displayDisconnected`; nội dung và Blank sống trong model suốt phiên, nên quay lại hay cắm lại là hiện ngay
  nội dung cũ (AC-11, AC-13).

## 4. Màn ngoài hiện gì

Nền luôn đen, ảnh **fit** khung thật của màn ngoài (16:9, 21:9, dọc đều được), trong vùng an toàn của TV. Không chrome.

| Trên iPad đang ở | Màn ngoài |
|---|---|
| Viewer, ảnh | ảnh đó. **Match iPad Zoom** bật (mặc định, người dùng 2026-11-26) → màn ngoài hiện **đúng phần ảnh đang thấy trên iPad**, fit khung màn ngoài (thừa → đen), đi theo từng lần chụm/kéo/chạm đúp; ở Fit → cả ảnh. Tắt → luôn cả ảnh, iPad zoom bao nhiêu cũng vậy (board `IP_ExternalDisplay` state `zoomed` + `IP_ExternalScreen` content `zoomed`) |
| Viewer, video | video phát trên màn ngoài; iPad giữ khung đứng và điều khiển; tiếng theo đường tiếng hệ thống chọn. **Cài (row 28f):** trang Viewer trao chính `AVPlayer` của nó cho `ExternalDisplayModel.attachVideo` (chỉ khi có màn chiếu, không trong Hidden); màn chiếu gắn thêm một `AVPlayerLayer` (`ExternalVideoLayer`) trên ảnh tĩnh của clip, nên phát/dừng/kéo/±10 s trên máy đi theo, giải mã một lần. Máy hiện ảnh tĩnh của clip (mờ vào 0,18 s) dưới điều khiển, viên ghi `Playing on External Display` (VoiceOver đọc một lần). Blank → máy tự phát lại (không ai xem màn ngoài). Đóng Viewer → model giữ player đã dừng = màn ngoài đứng ở khung cuối (Q2) tới khi hiện thứ khác; mở Hidden, Hide/Delete clip, rút màn cuối → nhả player (ảnh tĩnh của clip thay vào) |
| ~~Editor~~ *(đã bỏ 2026-12-27)* | bản đang sửa, đúng crop đã chốt; **không** overlay công cụ, mask, lưới, khung crop; giữ Before/After → bản gốc; đang trong Crop → bản crop trước khi vào |
| ~~Video Studio~~ *(đã bỏ 2026-12-27)* | khung preview của project tại playhead, **fit** trên nền đen theo tỉ lệ project (16:9 → 1920×1080, 9:16 → 608×1080 giữa màn, 1:1 → 1080×1080); phát/dừng/kéo playhead đi theo iPad; chữ, sticker, Look, chuyển cảnh hiện như bản xuất; **không** timeline, tay nắm, khung chọn chữ, lưới an toàn, viên `Preview unavailable`; iPad giữ preview của mình. Panel Export đang chạy → màn ngoài giữ khung cuối |
| ~~Quick Video~~ ([FS-12.19](FS-12-video-studio/19-quick-video.md)) *(đã bỏ 2026-12-27)* | **ngoại lệ** (người dùng 2026-12-11): có màn ngoài thì video đổi sang **16:9 trên cả hai màn** (TV tràn khung, máy có viền), file xuất vẫn theo tỉ lệ đã chọn; chrome chỉ ở máy; rút cáp → về tỉ lệ đã chọn, phát tiếp trên máy |
| Compare (A/B) | hai ảnh cạnh nhau, mỗi bên fit nửa màn, chữ `A` / `B` 15pt trắng 60% dưới mỗi ảnh; dấu Keep/Delete **không** hiện |
| Slideshow | slideshow chạy trên màn ngoài; iPad thành bàn trình chiếu (§5) |
| Lưới, Collections, Utilities, Settings, công cụ khác (không mở ảnh nào) | **giữ nguyên thứ vừa chiếu cuối** (người dùng 2026-11-26): ảnh (đúng vùng zoom lúc rời Viewer) hay cặp A/B, đứng yên — video dừng ở khung cuối; mở ảnh khác → đổi sang ảnh đó. Chưa chiếu gì từ lúc mở app → đen. Không lưu qua lần mở app |
| Hidden, Recently Deleted | **đen, không bao giờ chiếu** (người dùng 2026-11-26); ảnh vừa chiếu trước đó cũng không hiện lại cho tới khi rời Hidden. Cài (row 28d): màn Hidden và Viewer mở từ nó (`\.isExternalProjectionPrivate`) mỗi bên giữ một `ExternalPrivacyLease`; còn lease nào là đen, ảnh báo lên lúc đó bị bỏ (không thành "vừa chiếu cuối"). ShotDex không có màn Recently Deleted (PhotoKit không mở album đó cho app), nên chưa có gì để che; màn nào sau này hiện nó thì giữ một lease. Ảnh vừa chiếu mà bị **Hide hoặc Delete** → `withdraw`: rời khỏi "vừa chiếu cuối", màn ngoài đen thay vì giữ ảnh đã ẩn/xoá. Hide qua `AssetActionsCoordinator.onPhotosWithdrawn` (rút trước khi ghi), xoá trong Viewer ngay khi xong; mọi đường còn lại (selection bar, Duplicates, Cull, app Photos, máy khác) qua màn chiếu: lúc nối và sau mỗi `libraryChangeToken` (≤ 1 lần/giây) ảnh đang chiếu mà không còn hoặc đã ẩn thì rút |
| Blank Display bật | đen, ở mọi màn, tới khi tắt |

- **Cài Editor + Compare (row 28g).** Editor mở mà có màn chiếu (không trong Hidden) → báo `.edit(assetId)` và trao
  khung cho `ExternalDisplayModel.showEditFrame` (`ExternalEditProjector`, modifier `projectsEditToExternalDisplay` trên
  editor; luật ở Domain `ExternalEditProjection`). Ảnh chiếu: bản sửa với **mọi lớp chữ/hình được bake**, không lớp
  mask đỏ, không khung crop/lưới/tay nắm; giữ Before/After → bản gốc (`identity` cùng file nguồn; bản gốc của editor
  lên ngay, bản cỡ màn theo sau); đang trong Crop → bản sửa với **crop lúc mở Crop** (`cropSession`), khung đang kéo
  không bao giờ lên màn. Cỡ: cạnh dài của ảnh fit màn (4K, 3:2 → 3240), đang kéo → một nửa (tối thiểu 640). Khung
  của editor (ảnh preview của nó) được dùng thẳng — không render lần hai — khi nó là bản sửa sạch: mọi bản nháp lúc
  kéo, và bản đủ khi nó có 90–150 % số điểm ảnh cần (màn 1080p); còn lại render riêng trên `PhotoRenderService`
  (nháp từ base tương tác editor đang giữ, Lens Blur thì render thường để không phá cache mức mờ của editor; bản đủ
  giải mã cỡ màn, **không** giữ original — ô giữ duy nhất của renderer vẫn là của editor, FS-03.18 AC-5), tối đa 15
  lần/giây, mới nhất thắng (một đang render, một chờ). Model giữ đúng một khung (khung của editor dùng thẳng có thể tới
  1,5× cạnh cần); ảnh thường của màn chiếu được thả trong lúc có khung (§7: tối đa hai; lúc đóng đã lưu có thể ba
  trong một lần giải mã). Blank thả khung (không giữ gì sau màu đen), editor render lại khi tắt Blank. Đóng editor **không lưu** → `discardEdit`: màn ngoài về ảnh như cũ
  ngay; **đã lưu** (hoặc bản sao file, tự lưu) → giữ bản sửa (Q2); Viewer báo lại chính ảnh đó → khung cuối của bản
  sửa được giữ (`heldEdit`) tới khi ảnh giải mã lại đủ nét. Phím trong Editor (row 28j): `B` **luôn** là Compare
  của FS-03.18/FS-21.02 AC-72; `⇧B` (`ExternalEditProjection.blankKey`) là **Blank Display** khi có màn chiếu (không
  Hidden, không gõ chữ; VoiceOver đọc trạng thái), không có màn thì `⇧B` không gắn gì — band không thêm nút nào (AC-20). Compare: `PhotoCompareScreen` báo `.compare(a:b:)` mỗi khi cặp trên hai khung đổi (không theo
  lúc giữ một khung để lật, không trong Hidden); màn chiếu vẽ `ExternalComparePair` theo `ExternalCompareLayout`
  (mỗi bên fit nửa màn, ảnh dọc thu lại để chữ `A`/`B` 15pt semibold trắng 60 % cách đáy ảnh 16 vẫn trong màn), mỗi
  bên giải mã nửa màn; không dấu Keep/Delete, không chip.
- *(đã bỏ 2026-12-27)* **Cài Video Studio (row 28i).** Studio mở mà có màn chiếu (không Hidden) → báo `.videoStudio(projectId:)` (id =
  `VideoStudioModel.creationID`) qua `ExternalDisplayModel.openStudio` (modifier `projectsStudioToExternalDisplay`
  trên `VideoStudioScreen`, báo lại khi cắm màn / rời Hidden; luật ở Domain `ExternalStudioProjection`). Màn chiếu vẽ
  `ExternalStudioFrame`: khung project = canvas của project fit trên đen (`ExternalStudioProjection.frame`, không
  bao giờ khung của preset Export), trong đó một `AVPlayerLayer` riêng trên **chính `AVPlayer` của studio** (không
  giải mã lần hai; phát/dừng/kéo/rebuild item đi theo vì cùng một đồng hồ), rồi chữ + sticker
  (`VideoOverlayProjectionLayer`: cùng rasterizer, không khung chọn, không vùng kéo/chụm, không đường hút) và phụ đề
  (`VideoCaptionProxyLayer`, không viền chọn), vẽ lại ở cỡ màn ngoài. Không timeline, tay nắm, viên `Preview
  unavailable`, nút Play, khung skim, ảnh frame-trim, nhãn `9:16 · Fill`. Before/After đang chia đôi/cạnh nhau →
  màn ngoài chỉ hiện nửa After (`VideoPairHalfView`); giữ bản gốc → chỉ player (overlay ẩn như trên máy). Export chạy
  → player dừng = khung cuối đứng yên. Đóng studio khi đang chiếu → `closeStudio` (trước `close()`): model giữ player
  đã dừng + model của studio cho khung cuối (Q2) tới khi hiện thứ khác; về nền rồi quay lại → vẫn khung đó (AC-13);
  **rút màn cuối thật** (cùng phép xác nhận 0,5 s của toast §6) hoặc mở Hidden → bỏ cả hai **và quên project** (về đen
  — studio đã xoá file phiên lúc đóng, player không vẽ lại được trên layer mới); đóng lúc không có màn chiếu hay trong
  Hidden → không giữ gì, cũng quên project. Studio đã đóng không bao giờ báo lại là đang mở (`isClosed`). Một clip
  của project bị Hide/Delete → `withdraw` rút cả project. Phím `B` trần trong studio = Blank Display / hiện lại
  (`VideoStudioExternalBlankKey`, tên phím và announcement dùng chung với Editor qua `ExternalDisplayBlankKey`), chỉ
  khi có màn chiếu, không gõ chữ, không sheet/alert (FS-12.17b §3); studio không có `B` trần nào khác (⌘B là Split).
  Hàng lệnh không thêm nút (AC-20). Toast rút màn (§6) có chỗ vẽ trong studio.
- **Show Info** (tắt sẵn): một dòng 17pt dưới-trái, lề 48, trên dải tối 30% cao 96: `Sony A7 IV · FE 35mm F1.4 GM ·
  1/250 s · f/2.8 · ISO 400`; ảnh không EXIF → chỉ tên file. Caption (nếu có) là dòng thứ hai, 15pt.
- Chuyển ảnh: mờ chồng 0,3 giây; Reduce Motion → đổi thẳng.
- Ảnh HDR hiện HDR khi màn ngoài báo hỗ trợ dải sáng mở rộng; không thì SDR như Viewer.
- **Cài (row 28e):** Viewer báo phần ảnh đang thấy (`ZoomableImageView.onVisibleRegionChange` → `ExternalZoomMapping.visibleRegion`,
  toạ độ đơn vị của ảnh, bỏ dải đen quanh ảnh; ở Fit → `nil`) qua `ExternalDisplayModel.showRegion`; màn chiếu vẽ bằng
  `ExternalZoomMapping.placement` (vùng fit giữa màn, ngoài vùng đen). Vùng luôn được giữ trong model; tắt Match iPad
  Zoom chỉ bỏ qua nó lúc vẽ (`drawnRegion`), nên bật lại là đúng vùng cũ (AC-3). Đang chụm/kéo: cắt từ bản giải mã cả
  ảnh cỡ màn; vùng đứng yên 300 ms → giải mã riêng vùng đó ở cỡ màn (`sharpenTarget`, PhotoKit `normalizedCropRect`).
  **Lướt nhanh** (review 28d): đổi trang sau một quãng nghỉ → ra ngay (AC-2); đổi trang cách trang trước < 0,6 s → chờ
  lướt dừng 0,4 s rồi chỉ ảnh cuối ra màn (`ExternalPagingPace`, `showPage`) — khách không thấy những ảnh lướt qua.
  Thang tải (`ExternalPhotoLoader`): giữ ảnh cũ tới khi ảnh mới sẵn; bản xem trước (iCloud, proxy Optimize Storage) chỉ
  hiện nếu bản cuối chậm hơn 250 ms; "bản cuối" thiếu điểm ảnh (< 90 % cỡ màn) hiện như bản xem trước và xin lại một
  lần ở 2× — không bao giờ coi là bản cuối; tải hỏng → giữ bản xem trước của ảnh này nếu có, không thì đen (không bao
  giờ ảnh trước), thử lại ở lần đổi thư viện kế. Ảnh **không có PHAsset** (thư mục, ổ ngoài, giữ trên máy) đọc từ file
  bằng ImageIO cùng cỡ; ảnh chỉ có trên server thì không chiếu (bản xem trước là của Viewer). HDR: `allowedDynamicRange(.high)`
  khi `UIScreen.potentialEDRHeadroom > 1` của màn ngoài (không theo tuỳ chọn View Full HDR của iPad — màn ngoài không
  có chrome để ảnh HDR làm xám đi). Show Info: `ExternalInfoLine` từ dòng index + caption (`PhotoInfoQueries`); khẩu
  độ viết dấu chấm mọi ngôn ngữ (f/2.8, f/0.95).

## 5. Trên iPad

- **Nút External Display** trong toolbar Viewer, giữa More và Hide Inspector, **chỉ khi có màn chiếu**; trạng thái nhấn
  (nền `pressed`) khi đang chiếu. Mở menu (board `IP_ExternalDisplay` state `menu`):
  tiêu đề `External Display · 3840 × 2160` · `Show Info` · `Match iPad Zoom` ✓ (bật sẵn) · `Start Slideshow` · `Blank Display`
  (phím `B`). Một danh sách mục cho mọi thiết bị; mục zoom **gọi theo máy đang cầm** (row 28c): `Match iPad Zoom` trên
  iPad, `Match iPhone Zoom` trên iPhone và Duo — cùng một mục, cùng một tuỳ chọn lưu, chỉ tên thiết bị trong nhãn đổi.
  **Cài (row 28e):** `ExternalDisplayMenuButton` (khung iPad: rộng → giữa ⋯ và Hide Inspector; hẹp < 1100 → sau ⋯),
  danh sách mục `ExternalDisplayMenuItem.sections` (Domain, row 28f dựng submenu iPhone từ đây); Show Info / Match iPad
  Zoom / Blank Display là toggle có dấu ✓; Start Slideshow mở slideshow của Viewer — có màn chiếu thì chạy trên màn
  ngoài với bàn trình chiếu (row 28h, dưới). Đĩa xám `pressed` suốt lúc có màn chiếu, cả khi blank (như board). Không hiện trong Viewer mở từ Hidden.
  Phím `B`: một nút ẩn trong `frameKeys` (menu hệ thống không vẽ gợi ý cho phím trần, nên hàng Blank Display không có
  chữ `B` như board; menu hệ thống rộng 224pt, board vẽ 300, nên tiêu đề xuống dòng có chủ ý: `External Display` /
  `3840 × 2160`, số không dấu phân nhóm). Đổi blank → VoiceOver đọc trạng thái. Lớp phím ẩn của Viewer (← → `B`) im khi
  có cover nào trên nó (editor, slideshow, Video Studio, Cull…): phím của view được present cũng tới view present nó (row 28j);
  announcement của Viewer khi đổi blank im dưới editor và Video Studio (chúng tự đọc), còn đọc dưới slideshow. Dưới sheet
  của Viewer (Info, Keep, Unlock) `B` và ← → của Viewer vẫn sống — Viewer vẫn là màn đang thấy. Viewer dạng cover
  (iPad không khung) → row 28f.
- **Viên trạng thái** 32pt trên khung ảnh, dưới toolbar: `On External Display`; khi blank: `External Display Blank`
  (`ExternalDisplayStatusPill`, chỗ nút Close của cover, đi cùng chrome).
- **Editor** (người dùng 2026-11-26): không thêm nút vào band (band chốt theo FS-03.17); màn ngoài tự đi theo. Không có
  viên trạng thái trong Editor (tầng D, không chen chrome).
  **Phím (người dùng 2026-11-27, row 28j):** trong Editor `B` **luôn** là Compare (FS-03.18 §6, FS-21.02 AC-72), có màn
  ngoài hay không — một phím, một nghĩa. Làm đen / hiện lại màn ngoài từ Editor là **`⇧B`**, chỉ gắn khi có màn chiếu
  (không Hidden, không gõ chữ — `⇧B` là chữ `B` hoa trong lớp chữ); tên trong danh sách ⌘ theo trạng thái: `Blank
  Display` / `Show External Display`, VoiceOver đọc trạng thái sau mỗi lần bấm. Không bàn phím: về Viewer, menu External
  Display › Blank Display (đường chạm). Không phím nào khác của Editor dùng `⇧B` (`EditorShortcut`).
- *(đã bỏ 2026-12-27)* **Video Studio** (người dùng 2026-11-26): cùng luật với Editor — không nút mới, tự chiếu — nhưng phím làm đen là `B`
  trần: studio không có `B` trần nào khác (⌘B là Split, FS-12.17b), nên không vướng như Editor (row 28j giữ `B`); iPad giữ preview
  của mình (người dựng cần thấy chỗ đang kéo). Máy không bàn phím muốn làm đen thì về Viewer (menu External Display).
  Cài đặt: cùng `AVPlayer` gắn thêm một `AVPlayerLayer` trên scene ngoài (không giải mã lần hai); chữ/sticker là lớp
  SwiftUI sống (preview không bake overlay — `bakesOverlays`), nên scene ngoài dựng lại cùng lớp đó ở cỡ màn ngoài.
- **Bàn trình chiếu** (slideshow, tầng D đen, board state `slideshow`): ảnh hiện tại 880×587 bên trái; cột phải 424:
  `Next` 424×283, `3 of 20`, segmented `2 · 3 · 5 · 8 · 12 s`, `Show Info`, `Blank Display`; giữa đáy Previous 52 ·
  Play/Pause 64 · Next 52; trên-trái `End Slideshow`. Phím: ← → đổi ảnh, Space dừng/chạy, `B`, Esc kết thúc.
  **Cài (row 28h):** `SlideshowScreen` có hai chặng (`SlideshowStage`, Domain `ExternalDisplay/ExternalSlideshow.swift`):
  `presenter` khi có màn chiếu và không mở từ Hidden, `fullScreen` còn lại (FS-02.04 §7). Luật chạy ở `SlideshowRun`
  (vòng lặp, Trước/Sau, dừng), phím ở `SlideshowCommand` (một nút ẩn mỗi `Key.allCases`, cả hai chặng; `B` chỉ ở
  presenter). Bố cục `SlideshowPresenterLayout`: cửa sổ ngang → **cạnh nhau** (cao ≥ 900 = hồ sơ iPad: bar 24, Now
  880×587, cột 424, nút giữa màn cách đáy 120, dòng phím cách đáy 72; thấp hơn = hồ sơ Duo trong: bar 32, Now 560×373,
  cột 319, nút dưới Now, dòng phím 607), cửa sổ dọc → **xếp dọc** (iPhone: bar ở safe area 62, Now 370×247, Next
  176×117 + số đếm bên cạnh, cài đặt 591, Blank 704, nút 760; Duo ngoài dùng hồ sơ này). Cửa sổ thấp hơn board → ảnh
  thu nhỏ, nút giữ cỡ. Số đếm `%lld of %lld`, giây/ảnh dùng chung `slideshow.seconds`, Show Info dùng chung khoá
  `externalDisplay.showsInfo`, Blank Display = `isBlank` của phiên. Mỗi ảnh mới → `ExternalDisplayModel.showSlideshow`
  (`.slideshow(assetId)` + ảnh kế để giải mã trước), **đi qua nhịp lướt** (`ExternalPagingPace`): một lần bấm ra ngay,
  bấm Next liên tục chỉ ảnh dừng lại ra màn (khách không thấy ảnh bị bỏ qua, không hai lần mờ chồng nhau). End
  Slideshow / Esc → `endSlideshow`, Viewer báo lại ảnh của nó. Máy chỉ giải mã cỡ ô của nó (Now, Next); ảnh cỡ màn là
  của màn ngoài (§7). Màn ngoài vẽ `.slideshow` như ảnh Viewer (cả ảnh, mờ chồng 0,3 s, Show Info).
- **iPhone, Duo** (board `PH_ExternalDisplay`, `DI_ExternalDisplay`, row 28b): cùng mục ở ⋯ của Viewer → hàng
  `External Display` có submenu; viên trạng thái dưới nút Close; mục zoom ghi `Match iPhone Zoom` (§5 trên).
  **Cài (row 28f):** `ExternalDisplayMenuPlacement` (Domain): khung iPad → nút toolbar, Viewer dạng cover (iPhone, Duo,
  iPad ngoài khung) → hàng ⋯ ngay dưới Slideshow (`ExternalDisplaySubmenu`); cả hai vẽ `ExternalDisplayMenuRows` từ
  `ExternalDisplayMenuItem.sections` — một nguồn; nhãn theo `title(on: ExternalDisplayHandset)`, mỗi toggle một khoá
  (`settingsKey`). ⋯ của cover luôn ở thanh dưới nên hệ thống luôn mở menu lên trên và vẽ **lộn ngược** (nhóm và hàng
  đảo, tiêu đề đi theo nhóm của nó; `menuOrder(.fixed)` không có tác dụng trên submenu, hàng submenu không hiện dòng
  phụ): tiêu đề kích thước `1920 × 1080` gắn vào nhóm **cuối** (`headerOnLastGroup`) để lên đầu. Trên máy: `1920 ×
  1080` · Blank Display · Start Slideshow · — · Match iPhone Zoom ✓ · Show Info (board vẽ thứ tự xuôi, menu tự vẽ
  290/44 có icon; menu hệ thống 250pt, hàng 42pt, không icon). Start Slideshow tắt khi < 2 ảnh (như ⋯ › Slideshow). Viên 32pt cách
  Close 12pt (y 134 iPhone, 96 Duo). Phím `B` một nút ẩn chung cho khung và cover. Bàn trình chiếu: iPhone **xếp dọc** (Now trên, Next + số đếm + giây/ảnh + điều khiển dưới); Duo trong
  (951×669, ngang) **cạnh nhau** như iPad thu nhỏ (Now 560×373 trái, cột phải 311). Duo ngoài dùng bố cục iPhone (không
  board riêng).

## 6. Rút và cắm lại

- Rút: màn chiếu mất; iPad **không đổi màn**, toast `External Display Disconnected` (ActionToast 4 s, VoiceOver đọc).
- Slideshow đang chạy → **dừng** ở ảnh hiện tại, iPad sang slideshow toàn màn như FS-02.04 §7, đang dừng.
- **Cài (row 28h):** màn cuối mất → chặng slideshow đổi `presenter → fullScreen` ngay và `SlideshowRun.stageChanged`
  dừng nó (về nền cũng ngắt scene nên cũng dừng — phòng mất hình như nhau). Toast chỉ khi thật sự rút: model chờ
  0,5 s (`disconnectConfirmation`), app vẫn active và chưa có màn nào nối lại → `disconnectNotice` +1, toast 4 s,
  VoiceOver đọc một lần (model đọc, không phải từng chỗ vẽ). Mọi màn toàn màn hình giữ chỗ vẽ
  (`externalDisplayDisconnectToast`: RootTabView, Viewer, Slideshow, Editor, Compare); chỉ chỗ trên cùng vẽ. Toast là
  `ActionToast` có glyph `display.trianglebadge.exclamationmark`, giữa trên, dưới nút Close (chỗ viên trạng thái).
  Cắm lại → toast tắt, chặng về presenter, slideshow **vẫn dừng**; ảnh kế giải mã trước được giữ cho lần cắm lại.
- Editor, Compare: không đổi gì, chỉnh sửa chưa lưu còn nguyên.
- Cắm lại: màn chiếu hiện nội dung hiện tại; **Blank giữ** như trước khi rút (không bất ngờ lộ ảnh); slideshow vẫn dừng.

## 7. Dữ liệu và ràng buộc

| Mặt | Ràng buộc |
|---|---|
| Lưu | Show Info (tắt sẵn), Match iPad Zoom (bật sẵn; một khoá cho mọi thiết bị dù nhãn đổi theo máy): tuỳ chọn trong Settings (như tuỳ chọn Viewer) — khoá `externalDisplay.showsInfo`, `externalDisplay.matchesZoom` (`SettingsKeys`, row 28e), đổi từ menu External Display; chưa có hàng trong màn Settings (không board). Blank và "thứ vừa chiếu cuối": trạng thái phiên, không lưu. Không đụng DB |
| Ảnh | giải mã ở cỡ pixel màn ngoài (4K = 3840×2160), không lớn hơn ảnh gốc; cùng thang tải với Viewer; bản xem trước iCloud hiện ngay, **không** bao giờ được giữ như bản cuối |
| Bộ nhớ | tối đa 2 ảnh cỡ màn ngoài cùng lúc (hiện tại + kế tiếp) ≈ 66 MB ở 4K; Video Studio không giải mã thêm (cùng `AVPlayer`, thêm một layer). **Slideshow (row 28h):** `ExternalPhotoLoader` có một ô giải mã trước (`prefetch`, chỉ bản cuối nét); `ExternalSlideshowPrefetch` quyết: giải mã ảnh kế chỉ khi ảnh đang hiện là bản cuối của slide này **và** lần mờ chồng trước đã xong (màn chờ 0,45 s); ảnh giữ trước không phải slide này/kế tiếp → bỏ; Next bấm khi ảnh kế đã sẵn → `load` nhận luôn ảnh đó (không giải mã lại), còn đang giải mã → nhận khi xong |
| Editor | kéo slider → màn ngoài ≥ 15 khung/giây ở 4K trên iPad M-series; thả tay → bản đủ nét ≤ 150 ms |
| iOS 26 vs trước | scene màn ngoài có từ iOS 16; cùng hành vi ở cả hai nhánh, deployment target 17 |
| Truy cập | màn ngoài không tương tác, VoiceOver chỉ ở iPad; nút và viên trạng thái có nhãn; rút cáp có announcement |
| Riêng tư | ảnh chỉ đi qua đường hình của hệ thống (cáp, AirPlay); không gửi đi đâu khác |

## 8. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | iPad 13", màn ngoài 3840×2160 qua cáp, Stage Manager tắt, Viewer ảnh 6000×4000 | cắm cáp | màn ngoài: ảnh 3240×2160 px giữa khung, nền đen, không chrome; iPad: toolbar, inspector, filmstrip không đổi, có nút External Display + viên `On External Display` | 🟡 màn ngoài (row 28d): `ExternalProjectionGeometryTests/fitsAC1Photo` (3240×2160 tại x 300), `decodeSizeIsCappedByThePhoto`; ảnh fit trên đen không chrome qua `-ShotDexExternalScreenPreview` (`build/screens/fs26-28e/ext-photo.png`). **iPad (row 28e):** nút External Display (đĩa pressed) giữa ⋯ và Hide Inspector + viên `On External Display` với `-ShotDexFakeExternalDisplay pip` — `build/screens/fs26-28e/{light,dark}/1-showing.png`, `final-{light,dark}/`; `Tools/design-board compare` IP_ExternalDisplay showing: nút x−3 (y+10/h−4 là lệch chung của toolbar khung iOS 26, Hide Inspector cũng vậy), viên đo trên ảnh 22.5,107 ×31.5 so với board 24,108 ×32 (≤ 2pt). Cắm màn thật → REAL_DEVICE_CHECKS §C |
| AC-2 | AC-1, ảnh kế tiếp đã có trên máy | vuốt sang ảnh kế trên iPad | màn ngoài đổi ảnh ≤ 300 ms, bản đủ nét | 🟡 nhịp (row 28e): `ExternalPagingPaceTests` (một lần vuốt ra ngay, lướt nhanh chờ dừng 0,4 s, quãng = quiet), `ExternalDisplayPagingTests/fastPagingShowsOnlyWherePagingStops`, `swipeAfterAPauseIsImmediate`; bản đủ nét: `ExternalPhotoLoaderSharpnessTests`. ≤ 300 ms trên màn thật → REAL_DEVICE_CHECKS §C |
| AC-3 | AC-1, cài đặt mặc định (Match iPad Zoom bật) | zoom 3× vào góc trên-trái trên iPad; kéo sang phải; rồi tắt Match iPad Zoom | màn ngoài hiện cùng vùng ảnh như iPad, fit, sau mỗi bước (lệch ≤ 1% bề rộng ảnh); tắt → cả ảnh dù iPad vẫn 3×; bật lại → cùng vùng 3× | 🟡 (row 28e): `ExternalZoomMappingTests/threeTimesTopLeftThenPanRight` (3× góc trên-trái = vùng 1/3, kéo phải = x 1/3), `externalShowsWhatTheIPadShows` (5 trường hợp iPad → màn ngoài → ngược lại, lệch ≤ 1 %), `matchZoomOffShowsWholeOnAgainSameRegion`, `letterboxIsCutAway`, `pillarboxIsCutAway`, `sharpenAThirdOnA4KScreen`; trên sim: chạm đúp vào Viewer → màn ngoài (PiP) hiện đúng phần đó, fit (`build/screens/fs26-28e/light/5-zoomed-pip.png`), vùng board 2.2× qua `-ShotDexExternalScreenPreview zoomed` (`ext-zoomed.png`, vùng cắt đúng chỗ — `normalizedCropRect` gốc trên-trái trên ảnh orientation 1). Ảnh xoay EXIF/RAW + màn thật → REAL_DEVICE_CHECKS §C |
| AC-4 | AC-1, ảnh có EXIF Sony A7 IV | bật Show Info | dòng `Sony A7 IV · FE 35mm F1.4 GM · 1/250 s · f/2.8 · ISO 400` dưới-trái; ảnh không EXIF → chỉ tên file | 🟡 (row 28e): `ExternalInfoLineTests` (dòng đủ = đúng chuỗi AC-4, chỉ phần có, không EXIF → tên file, khẩu độ dấu chấm mọi locale); `-ShotDexExternalScreenPreview info` → dải 96pt, dòng 17pt lề 48 (`ext-info.png`, ảnh mẫu không EXIF nên chỉ tên file). Ảnh Sony thật → REAL_DEVICE_CHECKS §C |
| AC-5 | AC-1 | chọn Blank Display (hoặc phím `B`) | màn ngoài đen ở khung hình kế tiếp; viên `External Display Blank`; lần nữa → ảnh hiện tại | 🟡 (row 28e): ui-drive `fs26-28e-external-display.json`: menu › Blank Display → viên `External Display Blank`, value nút "External display is blank", PiP đen (`light/3-blank.png`); phím `B` một lần → `On External Display` lại (dump `e04-after-key-b`, không bật hai lần); đi về đen luôn cắt ngay (lớp đen phủ, không mờ). "Khung hình kế tiếp" trên màn thật → REAL_DEVICE_CHECKS §C |
| AC-6 | Editor, ảnh đang chiếu | kéo Exposure +1,0; rồi giữ Before/After; rồi mở Crop | màn ngoài: bản +1,0 không overlay → bản gốc khi giữ → bản crop cũ, không khung crop | 🟡 (row 28g): Domain `ExternalEditProjectionTests/ac6ExposureThenBeforeAfterThenCrop` (+1,0 → bản sửa; giữ → `identity` cùng file nguồn; trong Crop → crop lúc mở Crop dù khung đang kéo), `ExternalEditorStateTests/cropShowsTheFramingItOpenedOn` + `liveLayersAndGestures` (controller: mask đỏ / lớp đang chọn / nét vẽ đang vẽ → không dùng ảnh stage), `editorFrameServes*`, `draftOnlyWhileAFingerMoves` (kéo → nửa cỡ, thả → 3240 trên 4K), `ExternalEditPaceTests` (≤ 15 khung/giây, chờ ≤ 67 ms). Sim iPad 13" + `-ShotDexFakeExternalDisplay pip`: Exposure +0,88 → PiP sáng theo (`build/screens/fs26-28g/shots/ipad-editor-open.png` → `ipad-editor-exposure.png`); mở Crop → PiP vẫn bản sửa, không khung/tay nắm/lưới (`shots/ipad-editor-crop.png`, `ipad-final/g03-crop.png`); design-parity editor PASS (±4pt, đo trên PiP ¼). Trên iPad (rộng) Before/After là nút/phím chia đôi (`\`, FS-03.18) và giữ ảnh mở menu ngữ cảnh của stage (có từ trước), nên trạng thái "giữ → bản gốc" (iPhone giữ ảnh, hành động VoiceOver Show Original) chỉ chứng minh bằng test; khung chia đôi **không** lên màn ngoài (overlay công cụ) → REAL_DEVICE_CHECKS §C; ≥ 15 khung/giây ở 4K và ≤ 150 ms → máy thật |
| AC-7 | Compare A/B, 2 ảnh, B đánh dấu Delete | mở Compare | màn ngoài: A trái, B phải, nhãn `A`/`B`, không viền đỏ | 🟡 (row 28g): `ExternalCompareLayoutTests/boardPair` = board (A 0,220 960×640, B 960,220 960×640, nhãn top 876), `portraitKeepsItsLabelOnScreen`, `labelRoomBoundary`, `anyPhotoStaysInItsHalf`, `scalesWithTheScreen`; `ExternalDisplayEditFrameTests` (`.compare` thả khung sửa). Sim iPad: chọn 2 ảnh › Compare → PiP A trái B phải, nhãn `A`/`B` dưới mỗi ảnh, không chip/dấu (`shots/ipad-compare.png`); B đánh dấu Delete → viền đỏ chỉ trên iPad, PiP không có (`shots/ipad-compare-b-marked.png`, `ipad-marked/c02-b-marked.json`); design-parity compare PASS (B vuông 960, nhãn đúng chỗ, sau khi sửa tỉ lệ theo chiều cao màn). Màn thật → REAL_DEVICE_CHECKS §C |
| AC-8 | slideshow 20 ảnh, 5 s | Start Slideshow | slideshow trên màn ngoài; iPad hiện bàn trình chiếu `1 of 20`, Next; bấm Next → cả hai sang ảnh 2 | 🟡 (row 28h): `SlideshowRunTests/ac8StartsAtOneOfTwentyAndNextGoesToTwo`, `ExternalDisplaySlideshowTests/ac8NextMovesBothScreens` (màn ngoài `.slideshow(P1)` → Next → `.slideshow(P2)`, ảnh kế giải mã trước P3), `fastNextSendsOnlyWhereItStops`, `SlideshowStageAndKeysTests` (← → Space B Esc từ `Key.allCases`, `B` chỉ khi có màn), `SlideshowPresenterLayoutTests` (iPad/iPhone/Duo trong đúng board, cửa sổ thấp hơn vẫn vừa). Sim + `-ShotDexFakeExternalDisplay pip`: iPad 13" `build/screens/fs26-28h/ipad-light/1-presenter.png` (bàn trình chiếu `1 of 75`, PiP = ảnh đang chiếu), `2-blank.png` (`B` → PiP đen, `External Display Blank`), dump `h03-next` (→ 5→6), `h05` (→ ×4: 6→10); iPhone 17 26.5 `phone-light/p01…p04`, `phone-dark/q01-presenter.png`; Duo trong 27.1 `duo-light/d1-presenter-paused.png` (+ dump `d01/d02`: Next 5→6). Phím Esc: XCUI `typeKey(.escape)` trong cover không tới app trên sim (nút End thì kết thúc được) → REAL_DEVICE_CHECKS §C. So board (dump, ±2pt): iPad Now 24,116 880×587 · Next 928,116 424×283 · số đếm 928,415 · Blank 599 · nút 848/854 · dòng phím 944; iPhone Now 16,146 370×247 · Next 16,458 · số đếm 208,470 · Blank 704 · nút 760; Duo Now 24,112 560×373 · Next 608,112 319×213 · số đếm 337 · Blank 501 (board 503) · nút 529 · dòng phím 607. **Row 28h2** chụp lại iPad 13" sau các sửa (`build/screens/fs26-28h2/ipad-light/1-presenter.png`, `2-blank.png`, dump `h01…h06`; so board IP_ExternalDisplay `slideshow`, render `build/screens/fs26-28h2/render/`): End Slideshow 16,24 170×45 (board 16,24 173×44; 28h là 24,24 166×45), nhãn `Seconds per photo` 928,464 có lại, ô giây 928,490 84×32 (board 930,492 82×28 — control hệ thống), Now 24,116 880×587 và Next 928,116 424×283 khớp, Show Info 928,546, Blank 928,597 425×45, Previous/Pause/Next 572,854 53 · 656,848 64 · 752,854 53 (board 52/64/52), dòng phím 484,944. Màn thật → REAL_DEVICE_CHECKS §C **Row 29g3** iPad 13" tối: `build/intents-loop/row29g3/ipad-dark/1-presenter-dark.png`, `2-blank-dark.png` + dump `dumps/h01…h05`: số đo y như 28h2 (End 16,24 170×45 · Now 24,116 880×587 · Next 928,116 424×283 · ô giây 928,490 · Blank 928,597 425×45 · nút 572/656/752). |
| AC-9 | AC-8 đang ở ảnh 7 | rút cáp | slideshow dừng ở 7, iPad slideshow toàn màn đang dừng, toast `External Display Disconnected`, không crash | 🟡 (row 28h): `SlideshowRunTests/ac9UnplugPausesAtTheSamePhotoAndReplugKeepsItPaused`, `ExternalDisplaySlideshowTests/ac9UnplugNoticesOnceAndKeepsTheSlide`, `ac9StageFollowsTheDisplayAndBackgroundPausesWithoutANotice`, `backgroundIsNotAnUnplug`, `replugInsideTheConfirmationIsNoUnplug`, `unplugReplugUnplugNoticesOnce`, `toastHidesAfterItsDurationAndAFreshUnplugRestartsIt`, `strayDisconnectIsNoUnplug`. Sim `-ShotDexFakeExternalUnplugAfter`: iPad đang ở 10/75 → toàn màn **dừng ở 10** + toast (`ipad-light/4-unplugged-toast.png`, dump `h06-unplug-2`: toast 546,64 284×44), `5-unplugged-paused.png`; row 28h2 sau sửa: toast 546,76 284×44 và nút Close toàn màn 39,31 (cả hai thấp hơn 12pt), `build/screens/fs26-28h2/ipad-light/4-unplugged-toast.png`, `5-unplugged-paused.png` (dừng ở 10/75); iPhone `phone-light/p05-unplugged.png` (dừng ở 8), Viewer + toast tối `phone-dark/q03-unplugged-toast.png` (y 134–177, board 135–177); Duo trong `duo-light/d3-unplugged-toast.png`, `d4-unplugged-paused.png` (dừng ở 11); **row 28h2** Viewer Duo chụp lại sau sửa căn giữa: `build/screens/fs26-28h2/duo-light/d3-viewer-unplugged-toast.png`, dump `duo-drive/q03-wait-07.json`: toast 334,96 283×44, tâm x 475,5 = giữa màn 951 (board DI_ExternalDisplay `disconnected` 332,96 287×44 → x+2, w−4, y khớp). Không crash trên cả ba. Cáp thật + VoiceOver → REAL_DEVICE_CHECKS §C **Row 29g3** iPad 13" tối, `-ShotDexFakeExternalUnplugAfter 110`: toast 546,76 284×44 giữa màn (`ipad-dark/4-unplugged-toast-dark.png`, dump `h06-unplug-3`), rồi dừng ở `10 of 75` (`5-unplugged-paused-no-pip-dark.png`); PiP giả DEBUG nay **biến mất khi rút giả** (`ExternalScreenPictureInPicture` chỉ vẽ khi phiên giả còn cắm). |
| AC-10 | Editor, 3 chỉnh sửa chưa lưu | rút cáp | editor không đổi, 3 chỉnh sửa còn, Undo vẫn đủ 3 bước | 🟡 (row 28g): `ExternalDisplayEditFrameTests/ac10UnplugKeepsTheEditAndUndo` (rút → model thả khung, `.edit` và Blank giữ, editor còn đủ 3 bước, Undo ×3 về 0; cắm lại → nhận khung mới), `blankSurvivesUnplugWithAnEdit`, `unplugDropsTheHeldEditToo`. Sim iPad: 3 chỉnh sửa rồi `-ShotDexFakeExternalUnplugAfter 70` rút màn giả → editor không đổi (`ipad-compare/u01-three-edits` ↔ `u02-unplugged`), Undo ×3 → về ảnh gốc (`u03-undone`). Cáp thật → REAL_DEVICE_CHECKS §C |
| AC-11 | AC-5 đang blank, rồi rút cáp | cắm lại | màn chiếu hiện ≤ 2 s, **vẫn đen**; viên `External Display Blank` | 🟡 model (row 28d): `ExternalDisplayModelTests/blankAndContentSurviveUnplug`; ảnh đen qua `-ShotDexExternalScreenPreview blank`. Viên `External Display Blank` (row 28e, `light/3-blank.png`); ≤ 2 s cắm thật → REAL_DEVICE_CHECKS §C |
| AC-12 | iPad có Stage Manager, chọn Extend, màn 2560×1440 | kéo cửa sổ ShotDex sang màn ngoài, rộng 2000 | không màn chiếu, không nút External Display; bố cục FS-21 ≥ 1100 | 🟡 định tuyến (row 28d): `ExternalDisplayModelTests/onlyTheNonInteractiveExternalRoleProjects`, `appDelegateConfiguresOnlyTheExternalRole`; máy thật → REAL_DEVICE_CHECKS §C |
| AC-13 | AC-1 | về Home, rồi mở lại ShotDex | màn ngoài mirror iPad lúc ở Home; mở lại → màn chiếu ảnh cũ ≤ 1 s | 🟡 model (row 28d): nội dung sống qua ngắt/nối scene (`contentSurvivesBackgroundRoundTrip`, `blankAndContentSurviveUnplug`); máy thật → REAL_DEVICE_CHECKS §C |
| AC-14 | ảnh chỉ có trên iCloud | mở trong Viewer khi đang chiếu | màn ngoài hiện bản xem trước ngay; vòng tải trên iPad; xong → bản đủ; cache không giữ bản xem trước như bản cuối | 🟡 (row 28e): thang tải `ExternalPhotoLoader` — bản xem trước sau 250 ms nếu bản cuối chậm, "bản cuối" thiếu điểm ảnh không bao giờ thành bản cuối (`ExternalPhotoLoaderSharpnessTests/proxyIsNotSharp`), tải hỏng giữ bản xem trước của ảnh này, thử lại khi thư viện đổi; không đi qua cache Viewer. Sim không có ảnh chỉ-iCloud → REAL_DEVICE_CHECKS §C |
| AC-15 | đang chiếu ảnh X | mở album Hidden, xem một ảnh; rồi Recently Deleted | màn ngoài đen suốt lúc ở hai album đó (kể cả lúc Hidden vừa mở, chưa chọn ảnh); đóng → X hiện lại | 🟡 model (row 28d): `ExternalProjectionTests/hiddenPhotosAreDroppedNotKept`, `overlappingPrivateContexts`, `hiddenFirstStaysBlackAfter`, `withdrawDropsOnlyTheShownPhoto`, `ExternalDisplayModelTests/leaseHoldsBlackUntilEnded`, `twoLeasesHoldBlackTogether`, `releasedLeaseEndsItself`; nối vào `HiddenPhotosScreen` + Viewer (dây nối view chưa có test, kiểm trên màn thật). Recently Deleted: app không có màn đó (§4) — nửa này không chứng minh được; ảnh bị xoá thì `withdraw` (Hide/Delete qua `AssetActionsCoordinator` + Viewer, và mọi đường khác qua kiểm `libraryChangeToken` của màn chiếu). Màn ngoài thật → REAL_DEVICE_CHECKS §C |
| AC-16 | iPhone 17 USB-C + màn 1920×1080 | mở ảnh, ⋯ › External Display | cùng nội dung như AC-1; submenu có đúng các mục của menu iPad, dựng từ một nguồn; mục zoom ghi `Match iPhone Zoom` (iPad: `Match iPad Zoom`), cùng một khoá cài đặt | 🟡 (row 28f): `ExternalDisplayMenuItemTests/everyDeviceGetsEveryRowFromTheOneList` (duyệt `allCases`, chỉ hàng zoom đổi tên máy), `oneSettingKeyPerToggle`, `placement` (8 trường hợp); iPhone 17 26.5 `-ShotDexFakeExternalDisplay pip`: `build/screens/fs26-28f/{light,dark}/p1-showing` (viên `On External Display` dưới Close, PiP hiện ảnh), `p2-menu` (hàng External Display dưới Slideshow), `p3-submenu` (`1920 × 1080` trên đầu · Blank Display · Start Slideshow · Match iPhone Zoom ✓ · Show Info), `p4-blank`; so `PH_ExternalDisplay`: Close 16,70 52×52 khớp, viên 16,134 ~187×32 (board 185×32), blank ~203 (board 203); submenu là menu hệ thống (lộn ngược khi mở từ dưới, 250pt; §5). Duo trong 27.1 (`Tools/ui-drive` + `Tools/sim-shot inner`): `build/screens/fs26-28f/duo/d1-showing-menu-open`, `d2-submenu` (`1920 × 1080` trên đầu, `Match iPhone Zoom` ✓), `d3-blank`; so `DI_ExternalDisplay` (dump): Close 16,32 52×52 khớp, viên 16,96 187×32 (board 185×32), blank 205×32 (board 203×32). Dòng video §4: `ExternalDisplayVideoTests` (trao player, giữ khung cuối, Blank trả máy, Hidden, withdraw, rút/cắm, hai màn), `p5-video`/`p6-video-chrome` (PiP phát clip, máy hiện ảnh tĩnh + điều khiển). Màn thật USB-C → REAL_DEVICE_CHECKS §C |
| AC-17 | slideshow 100 ảnh 24 MP, màn 4K | chạy hết | bộ nhớ app tăng ≤ 80 MB so với cùng slideshow không màn ngoài | 🟡 logic (row 28h): `ExternalSlideshowPrefetchTests/ac17HundredPhotoRunNeverHoldsMoreThanTwo` (ảnh hiện + ảnh đang mờ ra + đang giải mã + giữ trước, 100 ảnh + Trước/nhảy: đỉnh = 2), `heldPhotoBecomingTheSlideIsKept`, `waitsWhileTheCurrentDecodesOrFades`, `fastNextSendsOnlyWhereItStops` (bấm nhanh không chồng hai lần mờ). Test mô phỏng `ExternalPhotoLoader`, không chạy chính nó (PhotoKit) — số MB thật: Instruments trên máy → REAL_DEVICE_CHECKS §C |
| AC-18 | Apple TV 1920×1080, AirPlay Screen Mirroring | mở ảnh trong Viewer | như AC-1 ở 1920×1080 | ⚠️ máy thật (Apple TV 1920×1080 AirPlay) — REAL_DEVICE_CHECKS §C (row 28e); đường vẽ giống AC-1 (`fit`/`placement` theo điểm ảnh màn) |
| ~~AC-19~~ *(đã bỏ 2026-12-27)* | iPad, màn ngoài 1920×1080, project Video Studio 16:9 có một khối chữ, đang chọn khối chữ | mở project, phát; dừng; kéo playhead tới 0:12; đổi project sang 9:16 | màn ngoài: khung 1920×1080 có chữ, **không** khung chọn/tay nắm/timeline; phát/dừng/kéo theo iPad (lệch ≤ 1 khung); 9:16 → khung 608×1080 giữa nền đen; iPad vẫn có preview của nó | 🟡 (row 28i): `ExternalStudioProjectionTests/ac19ProjectFrames` (16:9 = 0,0 1920×1080; 9:16 = 608×1080 giữa; 1:1 = 420,0 1080×1080), `frameKeepsTheProjectsShapeOnAnyScreen` (6 tỉ lệ × 720p/1080p trên 4K), `ExternalDisplayStudioTests/openStudioProjectsItsOwnPlayer` (màn ngoài vẽ **chính** `AVPlayer` của studio — một đồng hồ, phát/dừng/kéo không thể lệch khung), `followsTheStudiosPlayer`, `closedStudioKeepsItsLastFrameUntilSomethingElse`, `noDisplayReportsNothingUntilOnePlugsIn`. Sim iPad 13" 26.5 + `-ShotDexFakeExternalDisplay pip` (`Tools/sim-shot`, `build/screens/fs26-28i/shots/`): `ipad-1-text-selected-16x9` (iPad: khối chữ chọn, khung nét đứt; PiP: khung 16:9 đầy màn có chữ `Text`, **không** khung chọn/tay nắm/timeline/viên), `ipad-2-playing-16x9` (phát: cùng khung trên hai màn), `ipad-6-9x16-text-selected` (9:16: cột giữa nền đen — clip 16:9 trong cột rộng 304 px = 608 pt màn ngoài, tâm đúng giữa), `ipad-7-closed-held-last-frame` (đóng studio → PiP của app giữ khung cuối + chữ); iPad vẫn có preview riêng (khung chọn chỉ trên iPad); iPhone 17 26.5: `shots/phone-1-studio-pip` (PiP 160×90 hiện project). So board `IP_ExternalScreen` videoStudio (đo trên PiP ¼, ×4): 16:9 khung 0,0 1920×1080 (nội dung lấp đầy viền), 9:16 cột 652–1260 (board 656–1264, ±4 = 1 pt PiP), chữ ở giữa ngang; vị trí/độ đậm chữ là của project (board vẽ chữ mẫu). Lệch ≤ 1 khung khi phát và màn thật → REAL_DEVICE_CHECKS §C (row 28i); Duo 27.1 sim không phát được `AVVideoComposition` (-12784) |
| ~~AC-20~~ *(đã bỏ 2026-12-27)* | Editor hoặc Video Studio đang chiếu, bàn phím phần cứng | Editor: bấm `⇧B`, rồi `⇧B` lần nữa, rồi `B`; Video Studio: bấm `B`, rồi `B` lần nữa | màn ngoài đen rồi hiện lại; `B` trong Editor vẫn bật/tắt Compare (màn ngoài không đen); band Editor và hàng lệnh Video Studio **không** thêm nút nào (tập nút như trước FS-26) | 🟡 Editor (row 28j, thay row 28g): `ExternalEditProjectionTests/blankKeyGate` (`⇧B` chỉ gắn khi có màn chiếu và không Hidden), `blankKeyIsShiftBAndLeavesCompareOnB` (`blankKey` = ⇧B, `compare` = B, không `EditorShortcut` nào dùng ⇧B); sim iPad 13" 26.5 + `-ShotDexFakeExternalDisplay pip` (ui-drive `fs26-28j-editor-shift-b.json`, `build/screens/fs26-28j/ipad-display/`): `B` → Compare bật, PiP vẫn hiện bản sửa (`j02-B-compare-on`), `B` → Compare tắt (`j03`), `⇧B` → PiP đen, Compare không đổi (`j04-shiftB-blank`), `⇧B` → PiP hiện lại (`j06-shiftB-unblank`); không màn chiếu (`fs26-28j-editor-no-display.json`, `ipad-no-display/`): `B` → Compare (`n02`), `⇧B` không làm gì (`n03`), `B` → tắt (`n04`); dump band có/không màn chiếu: cùng nút, cùng khung (khác nhau chỉ toolbar Viewer nằm dưới cover). Lần chạy đầu bắt được lỗi: `B` trần của Viewer (nằm dưới cover editor) cũng nhận phím → `B` vừa Compare vừa làm đen; sửa: lớp phím ẩn của Viewer tắt khi có bất kỳ cover nào (`PhotoDetailScreen.hasCover`). Tên `⇧B` trong danh sách ⌘ (`Blank Display`/`Show External Display`) không đọc được trên sim (nút ẩn khỏi AX, M3) → máy thật; row 28g (lúc đó `B` làm đen) đã chứng minh làm đen/hiện lại khung sửa trên PiP (`ipad-final/g04-blank`, `g05-unblank`); dump band Editor có màn chiếu (`ipad-compare/u01-three-edits.json`) và không có (`g00-band-no-display.json`): **cùng tập nút, cùng khung** (Adjust…Save, không nút mới); iPhone 17 26.5 (cover): `B` → đen / hiện lại (`phone/h01…h03`). **Video Studio (row 28i):** `ExternalStudioProjectionTests/bKeyGate` (chỉ khi có màn chiếu, không Hidden, không gõ chữ, không sheet), `noStudioShortcutIsABareB` (studio không có `B` trần nào khác — ⌘B là Split), `ExternalDisplayStudioTests/blankHidesTheFrameAndKeepsTheSession`, `reopeningWhileBlankKeepsBlank`, `blankSurvivesUnplugAndReplug`; sim iPad: phím `B` → PiP đen (`shots/ipad-3-blank-B`), `B` lần nữa → khung lại (`ipad-4-unblank-B-deselected`); iPhone 17 26.5: `B` → PiP đen / hiện lại (`shots/phone-2-blank-B`, `phone-3-unblank-B`); dump nút studio **có** màn chiếu (`phone/p01-studio.json`) và **không** (`phone-nodisplay/n01-studio-no-display.json`): **cùng 23 nút, cùng khung** (phím `B` là nút 0×0 ẩn, `accessibilityHidden`, không vào dump). iPad: dump trong studio treo snapshot XCUI (đã biết) → ảnh + code. Bàn phím thật + VoiceOver → REAL_DEVICE_CHECKS §C |
| AC-21 | mở app, cắm màn ngoài, chưa mở ảnh nào; rồi mở ảnh X, zoom 2×, đóng Viewer về lưới | lần lượt: ở lưới; mở X; về lưới; sang Collections, Settings; mở Hidden; rời Hidden | màn ngoài: đen → X → **vẫn X đúng vùng 2×** ở lưới, Collections, Settings → đen trong Hidden → X lại; mở lại app (đóng hẳn) → đen tới khi mở ảnh | 🟡 model (row 28d): `ExternalProjectionTests/lastShownStaysUntilSomethingElseIsShown`, `freshProjectionIsBlack`, `ExternalDisplayModelTests/newModelAfterAnotherShowedIsBlack`, `contentSurvivesBackgroundRoundTrip`. Vùng 2× do Viewer báo (row 28e: `showRegion`, giữ trong `lastShown`; `lateRegionForTheLeftPageIsIgnored`); màn thật → REAL_DEVICE_CHECKS §C |

**Chưa chứng minh được:** row 28d xong phần model của AC-1, 11, 12, 13, 15, 21; row 28e phần sim/test của AC-1 (iPad), 2, 3, 4, 5, 11, 14, 21 (bảng trên); row 28f AC-16 + dòng video §4 (sim/test); row 28g AC-6, 7, 10; row 28j AC-20 (Editor: `B` = Compare, `⇧B` = Blank, sim iPad); row 28h AC-8, 9, 17 (logic + sim); row 28i AC-19, AC-20 (Video Studio) (logic + sim iPad/iPhone). Máy thật: AC-2, 12, 13, 17, 18, AC-19 lệch ≤ 1 khung (REAL_DEVICE_CHECKS §C, row 28e–28i); AC-19 trên
Duo 27.1 sim không chứng minh được (sim từ chối `AVVideoComposition` trên đích phát — row 20d2).

## 9. Rủi ro đã biết

| Rủi ro | Xử lý |
|---|---|
| App không trả được màn ngoài cho hệ thống mirror khi người dùng muốn mirror | **Quyết (row 28d): không có mục Mirror iPad** — không API công khai; "về Home để mirror" (§3). Một kiểm máy thật (`-ShotDexExternalMirrorSpike`, REAL_DEVICE_CHECKS §C) có thể mở lại |
| Theo zoom: chụm/kéo trên iPad làm màn ngoài render lại liên tục | màn ngoài dùng cùng ảnh đã giải mã cỡ màn ngoài, chỉ đổi vùng cắt (không giải mã lại) khi đang chụm; thả tay → bản đủ nét vùng đó nếu zoom vượt độ phân giải đã giải mã |
| Editor render 4K hai lần (iPad + màn ngoài) mỗi lần kéo slider | màn ngoài render ở cỡ thấp khi đang kéo, đủ nét khi thả (§7); đo trên máy thật |
| Simulator chỉ giả màn ngoài qua menu Simulator.app, không có lệnh `simctl` (kiểm lại row 28d, Xcode 27.1: `simctl io` chỉ có enumerate/poll/recordVideo/screenshot) | AC trên sim cần một bước bật tay; ghi trong script ui-drive |
| Màn ngoài lộ ảnh riêng tư khi người chụp lướt tìm | Blank Display, phím `B` (trong Editor `⇧B`), Blank giữ qua lần rút/cắm |
