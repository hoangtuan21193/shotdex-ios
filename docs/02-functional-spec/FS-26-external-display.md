# FS-26 — Màn hình ngoài: ảnh trên màn lớn, iPad làm bàn điều khiển

`FS-26` · tier B (màn chiếu), D (bàn trình chiếu) · `ShotDex/App/ExternalDisplay/` (scene màn ngoài + `ExternalDisplayModel`), `ShotDex/Domain/ExternalDisplay/ExternalProjection.swift` (luật §4), `ShotDex/Features/ExternalDisplay/` (màn chiếu) · Viewer, Editor, Compare,
Slideshow, Video Studio phát "đang chiếu gì" · `ShotDexTests/ExternalDisplayProjectionTests.swift` · cập nhật 2026-11-26 (row 28d)

**Một câu:** cắm cáp hoặc AirPlay Screen Mirroring, màn ngoài chỉ hiện ảnh tràn khung trên nền đen, đi theo việc đang
làm trên iPad (Viewer, Editor, Compare, Slideshow, Video Studio); iPad giữ nguyên giao diện và thành bàn điều khiển.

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

**Có:** màn chiếu cho Viewer (ảnh và video), Editor, Compare (màn A/B), Slideshow, **Video Studio** (khung preview —
người dùng 2026-11-26); menu External Display; làm đen màn ngoài; rút/cắm lại cáp; iPad, iPhone USB-C, Duo cắm cáp; cáp
USB-C/HDMI và AirPlay Screen Mirroring.

**Cố ý không có:**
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
| Viewer, video | video phát trên màn ngoài; iPad giữ khung đứng và điều khiển; tiếng theo đường tiếng hệ thống chọn |
| Editor | bản đang sửa, đúng crop đã chốt; **không** overlay công cụ, mask, lưới, khung crop; giữ Before/After → bản gốc; đang trong Crop → bản crop trước khi vào |
| Video Studio | khung preview của project tại playhead, **fit** trên nền đen theo tỉ lệ project (16:9 → 1920×1080, 9:16 → 608×1080 giữa màn, 1:1 → 1080×1080); phát/dừng/kéo playhead đi theo iPad; chữ, sticker, Look, chuyển cảnh hiện như bản xuất; **không** timeline, tay nắm, khung chọn chữ, lưới an toàn, viên `Preview unavailable`; iPad giữ preview của mình. Panel Export đang chạy → màn ngoài giữ khung cuối (board `IP_ExternalScreen` content `videoStudio`) |
| Compare (A/B) | hai ảnh cạnh nhau, mỗi bên fit nửa màn, chữ `A` / `B` 15pt trắng 60% dưới mỗi ảnh; dấu Keep/Delete **không** hiện |
| Slideshow | slideshow chạy trên màn ngoài; iPad thành bàn trình chiếu (§5) |
| Lưới, Collections, Utilities, Settings, công cụ khác (không mở ảnh nào) | **giữ nguyên thứ vừa chiếu cuối** (người dùng 2026-11-26): ảnh (đúng vùng zoom lúc rời Viewer), bản sửa, cặp A/B hay khung Video Studio, đứng yên — video dừng ở khung cuối; mở ảnh khác → đổi sang ảnh đó. Chưa chiếu gì từ lúc mở app → đen. Không lưu qua lần mở app |
| Hidden, Recently Deleted | **đen, không bao giờ chiếu** (người dùng 2026-11-26); ảnh vừa chiếu trước đó cũng không hiện lại cho tới khi rời Hidden. Cài (row 28d): màn Hidden và Viewer mở từ nó (`\.isExternalProjectionPrivate`) mỗi bên giữ một `ExternalPrivacyLease`; còn lease nào là đen, ảnh báo lên lúc đó bị bỏ (không thành "vừa chiếu cuối"). ShotDex không có màn Recently Deleted (PhotoKit không mở album đó cho app), nên chưa có gì để che; màn nào sau này hiện nó thì giữ một lease. Ảnh vừa chiếu mà bị **Hide hoặc Delete** → `withdraw`: rời khỏi "vừa chiếu cuối", màn ngoài đen thay vì giữ ảnh đã ẩn/xoá. Hide qua `AssetActionsCoordinator.onPhotosWithdrawn` (rút trước khi ghi), xoá trong Viewer ngay khi xong; mọi đường còn lại (selection bar, Duplicates, Cull, app Photos, máy khác) qua màn chiếu: lúc nối và sau mỗi `libraryChangeToken` (≤ 1 lần/giây) ảnh đang chiếu mà không còn hoặc đã ẩn thì rút |
| Blank Display bật | đen, ở mọi màn, tới khi tắt |

- **Show Info** (tắt sẵn): một dòng 17pt dưới-trái, lề 48, trên dải tối 30% cao 96: `Sony A7 IV · FE 35mm F1.4 GM ·
  1/250 s · f/2.8 · ISO 400`; ảnh không EXIF → chỉ tên file. Caption (nếu có) là dòng thứ hai, 15pt.
- Chuyển ảnh: mờ chồng 0,3 giây; Reduce Motion → đổi thẳng.
- Ảnh HDR hiện HDR khi màn ngoài báo hỗ trợ dải sáng mở rộng; không thì SDR như Viewer.

## 5. Trên iPad

- **Nút External Display** trong toolbar Viewer, giữa More và Hide Inspector, **chỉ khi có màn chiếu**; trạng thái nhấn
  (nền `pressed`) khi đang chiếu. Mở menu (board `IP_ExternalDisplay` state `menu`):
  tiêu đề `External Display · 3840 × 2160` · `Show Info` · `Match iPad Zoom` ✓ (bật sẵn) · `Start Slideshow` · `Blank Display`
  (phím `B`). Một danh sách mục cho mọi thiết bị; mục zoom **gọi theo máy đang cầm** (row 28c): `Match iPad Zoom` trên
  iPad, `Match iPhone Zoom` trên iPhone và Duo — cùng một mục, cùng một tuỳ chọn lưu, chỉ tên thiết bị trong nhãn đổi.
- **Viên trạng thái** 32pt trên khung ảnh, dưới toolbar: `On External Display`; khi blank: `External Display Blank`.
- **Editor** (người dùng 2026-11-26): không thêm nút vào band (band chốt theo FS-03.17); màn ngoài tự đi theo; phím `B`
  làm đen / hiện lại. Không có viên trạng thái trong Editor (tầng D, không chen chrome).
- **Video Studio** (người dùng 2026-11-26): cùng luật với Editor — không nút mới, tự chiếu, `B` làm đen; iPad giữ preview
  của mình (người dựng cần thấy chỗ đang kéo). Máy không bàn phím muốn làm đen thì về Viewer (menu External Display).
  Cài đặt: cùng `AVPlayer` gắn thêm một `AVPlayerLayer` trên scene ngoài (không giải mã lần hai); chữ/sticker là lớp
  SwiftUI sống (preview không bake overlay — `bakesOverlays`), nên scene ngoài dựng lại cùng lớp đó ở cỡ màn ngoài.
- **Bàn trình chiếu** (slideshow, tầng D đen, board state `slideshow`): ảnh hiện tại 880×587 bên trái; cột phải 424:
  `Next` 424×283, `3 of 20`, segmented `2 · 3 · 5 · 8 · 12 s`, `Show Info`, `Blank Display`; giữa đáy Previous 52 ·
  Play/Pause 64 · Next 52; trên-trái `End Slideshow`. Phím: ← → đổi ảnh, Space dừng/chạy, `B`, Esc kết thúc.
- **iPhone, Duo** (board `PH_ExternalDisplay`, `DI_ExternalDisplay`, row 28b): cùng mục ở ⋯ của Viewer → hàng
  `External Display` có submenu; viên trạng thái dưới nút Close; mục zoom ghi `Match iPhone Zoom` (§5 trên). Bàn trình chiếu: iPhone **xếp dọc** (Now trên, Next + số đếm + giây/ảnh + điều khiển dưới); Duo trong
  (951×669, ngang) **cạnh nhau** như iPad thu nhỏ (Now 560×373 trái, cột phải 311). Duo ngoài dùng bố cục iPhone (không
  board riêng).

## 6. Rút và cắm lại

- Rút: màn chiếu mất; iPad **không đổi màn**, toast `External Display Disconnected` (ActionToast 4 s, VoiceOver đọc).
- Slideshow đang chạy → **dừng** ở ảnh hiện tại, iPad sang slideshow toàn màn như FS-02.04 §7, đang dừng.
- Editor, Compare: không đổi gì, chỉnh sửa chưa lưu còn nguyên.
- Cắm lại: màn chiếu hiện nội dung hiện tại; **Blank giữ** như trước khi rút (không bất ngờ lộ ảnh); slideshow vẫn dừng.

## 7. Dữ liệu và ràng buộc

| Mặt | Ràng buộc |
|---|---|
| Lưu | Show Info (tắt sẵn), Match iPad Zoom (bật sẵn; một khoá cho mọi thiết bị dù nhãn đổi theo máy): tuỳ chọn trong Settings (như tuỳ chọn Viewer). Blank và "thứ vừa chiếu cuối": trạng thái phiên, không lưu. Không đụng DB |
| Ảnh | giải mã ở cỡ pixel màn ngoài (4K = 3840×2160), không lớn hơn ảnh gốc; cùng thang tải với Viewer; bản xem trước iCloud hiện ngay, **không** bao giờ được giữ như bản cuối |
| Bộ nhớ | tối đa 2 ảnh cỡ màn ngoài cùng lúc (hiện tại + kế tiếp) ≈ 66 MB ở 4K; Video Studio không giải mã thêm (cùng `AVPlayer`, thêm một layer) |
| Editor | kéo slider → màn ngoài ≥ 15 khung/giây ở 4K trên iPad M-series; thả tay → bản đủ nét ≤ 150 ms |
| iOS 26 vs trước | scene màn ngoài có từ iOS 16; cùng hành vi ở cả hai nhánh, deployment target 17 |
| Truy cập | màn ngoài không tương tác, VoiceOver chỉ ở iPad; nút và viên trạng thái có nhãn; rút cáp có announcement |
| Riêng tư | ảnh chỉ đi qua đường hình của hệ thống (cáp, AirPlay); không gửi đi đâu khác |

## 8. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | iPad 13", màn ngoài 3840×2160 qua cáp, Stage Manager tắt, Viewer ảnh 6000×4000 | cắm cáp | màn ngoài: ảnh 3240×2160 px giữa khung, nền đen, không chrome; iPad: toolbar, inspector, filmstrip không đổi, có nút External Display + viên `On External Display` | 🟡 nửa màn ngoài (row 28d): `ExternalProjectionGeometryTests/fitsAC1Photo` (3240×2160 tại x 300), `decodeSizeIsCappedByThePhoto`; ảnh fit trên đen không chrome qua `-ShotDexExternalScreenPreview` (`build/screens/fs26-28d/`). Nút + viên iPad → row 28e. Cắm màn thật: `simctl` không gắn được màn ngoài (Xcode 27.1) → REAL_DEVICE_CHECKS §C |
| AC-2 | AC-1, ảnh kế tiếp đã có trên máy | vuốt sang ảnh kế trên iPad | màn ngoài đổi ảnh ≤ 300 ms, bản đủ nét | ⚠️ chưa có — máy thật |
| AC-3 | AC-1, cài đặt mặc định (Match iPad Zoom bật) | zoom 3× vào góc trên-trái trên iPad; kéo sang phải; rồi tắt Match iPad Zoom | màn ngoài hiện cùng vùng ảnh như iPad, fit, sau mỗi bước (lệch ≤ 1% bề rộng ảnh); tắt → cả ảnh dù iPad vẫn 3×; bật lại → cùng vùng 3× | ⚠️ chưa có — test hàm đổi vùng zoom sang khung màn ngoài |
| AC-4 | AC-1, ảnh có EXIF Sony A7 IV | bật Show Info | dòng `Sony A7 IV · FE 35mm F1.4 GM · 1/250 s · f/2.8 · ISO 400` dưới-trái; ảnh không EXIF → chỉ tên file | ⚠️ chưa có — test dòng info + ảnh |
| AC-5 | AC-1 | chọn Blank Display (hoặc phím `B`) | màn ngoài đen ở khung hình kế tiếp; viên `External Display Blank`; lần nữa → ảnh hiện tại | ⚠️ chưa có |
| AC-6 | Editor, ảnh đang chiếu | kéo Exposure +1,0; rồi giữ Before/After; rồi mở Crop | màn ngoài: bản +1,0 không overlay → bản gốc khi giữ → bản crop cũ, không khung crop | ⚠️ chưa có — test "nội dung chiếu" theo trạng thái editor |
| AC-7 | Compare A/B, 2 ảnh, B đánh dấu Delete | mở Compare | màn ngoài: A trái, B phải, nhãn `A`/`B`, không viền đỏ | ⚠️ chưa có |
| AC-8 | slideshow 20 ảnh, 5 s | Start Slideshow | slideshow trên màn ngoài; iPad hiện bàn trình chiếu `1 of 20`, Next; bấm Next → cả hai sang ảnh 2 | ⚠️ chưa có |
| AC-9 | AC-8 đang ở ảnh 7 | rút cáp | slideshow dừng ở 7, iPad slideshow toàn màn đang dừng, toast `External Display Disconnected`, không crash | ⚠️ chưa có |
| AC-10 | Editor, 3 chỉnh sửa chưa lưu | rút cáp | editor không đổi, 3 chỉnh sửa còn, Undo vẫn đủ 3 bước | ⚠️ chưa có |
| AC-11 | AC-5 đang blank, rồi rút cáp | cắm lại | màn chiếu hiện ≤ 2 s, **vẫn đen**; viên `External Display Blank` | 🟡 model (row 28d): `ExternalDisplayModelTests/blankAndContentSurviveUnplug`; ảnh đen qua `-ShotDexExternalScreenPreview blank`. Viên → row 28e; ≤ 2 s cắm thật → REAL_DEVICE_CHECKS §C |
| AC-12 | iPad có Stage Manager, chọn Extend, màn 2560×1440 | kéo cửa sổ ShotDex sang màn ngoài, rộng 2000 | không màn chiếu, không nút External Display; bố cục FS-21 ≥ 1100 | 🟡 định tuyến (row 28d): `ExternalDisplayModelTests/onlyTheNonInteractiveExternalRoleProjects`, `appDelegateConfiguresOnlyTheExternalRole`; máy thật → REAL_DEVICE_CHECKS §C |
| AC-13 | AC-1 | về Home, rồi mở lại ShotDex | màn ngoài mirror iPad lúc ở Home; mở lại → màn chiếu ảnh cũ ≤ 1 s | 🟡 model (row 28d): nội dung sống qua ngắt/nối scene (`contentSurvivesBackgroundRoundTrip`, `blankAndContentSurviveUnplug`); máy thật → REAL_DEVICE_CHECKS §C |
| AC-14 | ảnh chỉ có trên iCloud | mở trong Viewer khi đang chiếu | màn ngoài hiện bản xem trước ngay; vòng tải trên iPad; xong → bản đủ; cache không giữ bản xem trước như bản cuối | ⚠️ chưa có |
| AC-15 | đang chiếu ảnh X | mở album Hidden, xem một ảnh; rồi Recently Deleted | màn ngoài đen suốt lúc ở hai album đó (kể cả lúc Hidden vừa mở, chưa chọn ảnh); đóng → X hiện lại | 🟡 model (row 28d): `ExternalProjectionTests/hiddenPhotosAreDroppedNotKept`, `overlappingPrivateContexts`, `hiddenFirstStaysBlackAfter`, `withdrawDropsOnlyTheShownPhoto`, `ExternalDisplayModelTests/leaseHoldsBlackUntilEnded`, `twoLeasesHoldBlackTogether`, `releasedLeaseEndsItself`; nối vào `HiddenPhotosScreen` + Viewer (dây nối view chưa có test, kiểm trên màn thật). Recently Deleted: app không có màn đó (§4) — nửa này không chứng minh được; ảnh bị xoá thì `withdraw` (Hide/Delete qua `AssetActionsCoordinator` + Viewer, và mọi đường khác qua kiểm `libraryChangeToken` của màn chiếu). Màn ngoài thật → REAL_DEVICE_CHECKS §C |
| AC-16 | iPhone 17 USB-C + màn 1920×1080 | mở ảnh, ⋯ › External Display | cùng nội dung như AC-1; submenu có đúng các mục của menu iPad, dựng từ một nguồn; mục zoom ghi `Match iPhone Zoom` (iPad: `Match iPad Zoom`), cùng một khoá cài đặt | ⚠️ chưa có — test duyệt danh sách mục |
| AC-17 | slideshow 100 ảnh 24 MP, màn 4K | chạy hết | bộ nhớ app tăng ≤ 80 MB so với cùng slideshow không màn ngoài | ⚠️ chưa có — Instruments, máy thật |
| AC-18 | Apple TV 1920×1080, AirPlay Screen Mirroring | mở ảnh trong Viewer | như AC-1 ở 1920×1080 | ⚠️ chưa có — máy thật |
| AC-19 | iPad, màn ngoài 1920×1080, project Video Studio 16:9 có một khối chữ, đang chọn khối chữ | mở project, phát; dừng; kéo playhead tới 0:12; đổi project sang 9:16 | màn ngoài: khung 1920×1080 có chữ, **không** khung chọn/tay nắm/timeline; phát/dừng/kéo theo iPad (lệch ≤ 1 khung); 9:16 → khung 608×1080 giữa nền đen; iPad vẫn có preview của nó | ⚠️ chưa có — test "nội dung chiếu" của Video Studio + `Tools/sim-shot` hai màn (board `IP_ExternalScreen` content `videoStudio`) |
| AC-20 | Editor hoặc Video Studio đang chiếu, bàn phím phần cứng | bấm `B`, rồi `B` lần nữa | màn ngoài đen rồi hiện lại; band Editor và hàng lệnh Video Studio **không** thêm nút nào (tập nút như trước FS-26) | ⚠️ chưa có — test bàn phím + so dump band trước/sau |
| AC-21 | mở app, cắm màn ngoài, chưa mở ảnh nào; rồi mở ảnh X, zoom 2×, đóng Viewer về lưới | lần lượt: ở lưới; mở X; về lưới; sang Collections, Settings; mở Hidden; rời Hidden | màn ngoài: đen → X → **vẫn X đúng vùng 2×** ở lưới, Collections, Settings → đen trong Hidden → X lại; mở lại app (đóng hẳn) → đen tới khi mở ảnh | 🟡 model (row 28d): `ExternalProjectionTests/lastShownStaysUntilSomethingElseIsShown`, `freshProjectionIsBlack`, `ExternalDisplayModelTests/newModelAfterAnotherShowedIsBlack`, `contentSurvivesBackgroundRoundTrip`. Vùng 2× do Viewer báo → row 28e (Match iPad Zoom); màn thật → REAL_DEVICE_CHECKS §C |

**Chưa chứng minh được:** row 28d xong phần model của AC-1, 11, 12, 13, 15, 21 (bảng trên); còn lại chờ row 28e–28i. Máy thật: AC-2, 12, 13, 17, 18 (đưa vào row 30 khi code xong); AC-19 trên
Duo 27.1 sim không chứng minh được (sim từ chối `AVVideoComposition` trên đích phát — row 20d2).

## 9. Rủi ro đã biết

| Rủi ro | Xử lý |
|---|---|
| App không trả được màn ngoài cho hệ thống mirror khi người dùng muốn mirror | **Quyết (row 28d): không có mục Mirror iPad** — không API công khai; "về Home để mirror" (§3). Một kiểm máy thật (`-ShotDexExternalMirrorSpike`, REAL_DEVICE_CHECKS §C) có thể mở lại |
| Theo zoom: chụm/kéo trên iPad làm màn ngoài render lại liên tục | màn ngoài dùng cùng ảnh đã giải mã cỡ màn ngoài, chỉ đổi vùng cắt (không giải mã lại) khi đang chụm; thả tay → bản đủ nét vùng đó nếu zoom vượt độ phân giải đã giải mã |
| Editor render 4K hai lần (iPad + màn ngoài) mỗi lần kéo slider | màn ngoài render ở cỡ thấp khi đang kéo, đủ nét khi thả (§7); đo trên máy thật |
| Simulator chỉ giả màn ngoài qua menu Simulator.app, không có lệnh `simctl` (kiểm lại row 28d, Xcode 27.1: `simctl io` chỉ có enumerate/poll/recordVideo/screenshot) | AC trên sim cần một bước bật tay; ghi trong script ui-drive |
| Màn ngoài lộ ảnh riêng tư khi người chụp lướt tìm | Blank Display, phím `B`, Blank giữ qua lần rút/cắm |
