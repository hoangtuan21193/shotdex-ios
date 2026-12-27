# FS-27 — Mua một lần (StoreKit 2)

`FS-27` · tier A (màn mua, hàng Settings) · Data: `PurchaseStore`, `AccessStore` (đồng hồ dùng thử) · Domain:
`PurchaseEntitlement`, `TrialClock`, `AccessState`; bảng hành động cần mua `PaidAction`/`PurchaseGate` + trạng thái màn mua `UnlockSheetRules`, chữ `UnlockCopy` (row 29e) · Data `UnlockSheetModel` · màn `Features/Unlock/UnlockSheet.swift` (iOS), `ShotDexMac/Settings/MacUnlockSheet.swift` · `ShotDex.storekit` ·
`Tools/ReleaseLocal.xcconfig`, `Tools/owner-flag-check` · `ShotDexTests/Purchase*Tests.swift`, `TrialClockTests.swift`,
`AccessStateTests.swift` · cập nhật 2026-12-27

**Một câu:** tuần đầu ShotDex mở hết; sau đó ai chưa mua vẫn duyệt, xem thông tin và sắp xếp ảnh, nhưng lưu (Markup,
xoay, cắt, collage, ghép ảnh, resize, nén video), Backup, tải từ server và đồng bộ nguồn cần một lần mua `ShotDex Unlock` **$9.99** — mở khoá iPhone, iPad, Duo và
Mac cùng Apple Account, chạy được khi mất mạng; hoàn tiền thì khoá lại nhưng không bao giờ đụng tới việc đã làm.

Nguồn: [intent 2026-11-23-one-time-purchase](../../_intents/2026-11-23-one-time-purchase.md) (chốt 2026-11-26) · trả lời
người dùng 2026-11-26 ([INTENTS_LOOP](../../_plans/INTENTS_LOOP.md) "User 2026-11-26 (row 30 batch)") · board
`PH_Unlock` (iPhone), `IP_Unlock` (iPad), `DI_Unlock` (Duo trong), `MAC_Unlock` (Mac) — tweak `state` cho từng trạng
thái · tiêu chí ở [01](01-acceptance-criteria.md).

> **Đổi 2026-12-27 (library-focus):** trình sửa ảnh, Video Studio, Quick Video, Video Projects, Paste Edits và hai
> extension Edit in ShotDex / Add to ShotDex **đã bỏ** trên mọi thiết bị. Lời mời mua không hứa sửa ảnh hay làm video
> nữa: chữ mới ở §3.2, §6 và §9 (App Store Connect). Các câu `Saving edits…`, `Exporting video…` và pill `Editing is
> free…` chỉ còn trong code chờ xoá (wave D), không còn đường nào hiện ra.

## 1. Người dùng cần gì

Người chụp dùng đủ mọi thứ một tuần trên ảnh của chính mình, thấy đáng thì trả một lần, xong — không gia hạn, không bị
nhắc mỗi ngày. Không mua thì ShotDex vẫn là một app xem, tìm và sắp xếp ảnh tốt, và họ vẫn mở được Markup, Collage và
ghép ảnh để xem trước — chỉ không mang kết quả ra được. Mua trên iPhone thì iPad và Mac cũng mở. Mất mạng giữa buổi chụp không làm app khoá lại.
Không bao giờ mất việc đang làm vì bấm Save đúng lúc hết hạn.

## 2. Phạm vi

**Có:** sản phẩm mua một lần `ShotDex Unlock`; đồng hồ dùng thử 7 ngày tự chạy; màn `Unlock ShotDex`; hàng Settings; một
dòng ở Onboarding; chỗ chặn ở mỗi lối lưu/Backup/tải/đồng bộ (§3); Restore Purchases; Ask to Buy; hoàn tiền/thu hồi;
universal purchase Mac; cờ build mở khoá bản tự cài của chủ dự án; file cấu hình StoreKit và test không cần App Store thật.

**Cố ý không có:** subscription, watermark, quảng cáo, tài khoản ShotDex, server kiểm biên lai, DeviceCheck (cần server)
— người dùng 2026-09-30 và luật "không rời máy". **Family Sharing** (người dùng 2026-11-26: tắt). Mua trong extension —
extension của ShotDex không làm việc cần mua nào (Share chỉ ghi ảnh vào thư viện —
[EX-03](../../03-extensions-and-integrations/EX-03-share-extension.md)); chỗ chặn nằm trong app.

## 3. Khoá cái gì (người dùng 2026-11-26)

Ba giai đoạn: **Free Trial (7 ngày)** (mọi thứ mở) → **chưa mua** (bảng dưới) → **đã mua** (mọi thứ mở). Bảng hành động cần
mua là **một nguồn** trong Domain cho iPhone, iPad, Duo và Mac (luật phone có mọi chức năng iPad); menu, phím tắt, kéo-thả,
Shortcuts đều đọc cùng bảng.

### 3.1 Luôn miễn phí

| Nhóm | Hành động |
|---|---|
| Duyệt | thư viện, Search, lọc, Statistics, Viewer (ảnh, video, Live Photo), Info và mọi metadata, slideshow, màn hình ngoài (FS-26), widget |
| Thử trước khi lưu | mở **Markup** (FS-05) và đặt lớp, Undo; mở và sửa collage, ghép và xem trước Combine — bản nháp collage tự lưu vẫn lưu (là chỗ làm việc, không phải đầu ra) |
| Dữ liệu của mình | xoá, Recently Deleted, Hide; **Revert to Original** / bỏ bản sửa đã lưu; mở lại collage đã lưu |
| Chia sẻ ảnh gốc | Share/Export **ảnh gốc chưa sửa** — ⚠️ CẦN QUYẾT (intent câu 3), mặc định miễn phí |
| Sắp xếp | sao, cờ, yêu thích, album, smart album, Add to Collection, từ khoá, caption, sửa ngày/vị trí, Duplicates (xem, giữ, xoá), Event Albums, Show in Photos App — ⚠️ CẦN QUYẾT (intent câu 1), mặc định miễn phí |
| Nguồn | **thêm** nguồn thư mục/ổ/server (lưu cấu hình, không index); index **Photos Library** luôn chạy (không có nó thì không có metadata để xem); duyệt hàng đã index trước khi hết hạn; mở ảnh cỡ lớn từ server — ⚠️ CẦN QUYẾT (intent câu 4), mặc định là "duyệt" |
| Mua | màn mua, Restore Purchases, Settings |

### 3.2 Cần mua sau Free Trial (7 ngày) (bảng chỗ chặn)

| Lối vào | Câu trên màn mua (`state`) | Ghi chú |
|---|---|---|
| Markup (FS-05): Save, Save as Copy, cả ảnh thư mục và server | `Saving Markup needs ShotDex Unlock.` (`gateSave`) | lớp nằm nguyên trên ảnh khi đóng màn mua; dòng phụ `Nothing you made is lost.` |
| Xoay ảnh (Viewer, thanh menu iPad và Mac) | `Saving rotated photos needs ShotDex Unlock.` (`gateSave`) | ⚠️ CẦN QUYẾT (intent câu 2), mặc định cần mua; dòng phụ `Your photos weren't changed.` |
| Cắt video trong Viewer (Trim) | `Saving trimmed videos needs ShotDex Unlock.` (`gateSave`) | như trên; dòng phụ `Your videos weren't changed.` |
| Mac Save and Export của ảnh đã sửa | `Exporting edited photos needs ShotDex Unlock.` (`gateSave`) | ảnh gốc và ảnh chưa sửa miễn phí |
| ~~Editor, Paste Edits, áp Look, sửa hàng loạt, sửa ảnh server bằng Editor~~ | — | **đã bỏ 2026-12-27** |
| ~~Video Studio, Quick Video: Export, Share~~ | — | **đã bỏ 2026-12-27**, không còn lệnh tạo video nào |
| Collage: Save / Export | `Saving collages needs ShotDex Unlock.` (`gateSave`) | |
| Combine (Panorama, HDR, Focus Stack): Save | `Saving combined photos needs ShotDex Unlock.` (`gateSave`) | ghép và xem trước miễn phí |
| Resize: Save | `Saving resized copies needs ShotDex Unlock.` (`gateSave`) | |
| Compress Videos (FS-24): Compress | `Compressing videos needs ShotDex Unlock.` (`gateSave`) | đầu ra là file mới |
| Backup (FS-22): tạo job, Back Up Now, backup liên tục | `Backing up needs ShotDex Unlock.` (`gateBackup`) | §5 "Backup khi hết hạn" |
| Upload to Server (FS-15), Common Photos chép/chuyển (Mac, FS-19.08) | `Backing up needs ShotDex Unlock.` (`gateBackup`) | ⚠️ CẦN QUYẾT (intent câu 6), mặc định cần mua |
| Tải từ NAS/server: Import from Server (FS-17), Keep on This iPhone/iPad/Mac cho ảnh server, Save to Photos từ ảnh server | `Downloading from servers needs ShotDex Unlock.` (`gateDownload`) | duyệt server vẫn được |
| Chép vào máy từ ổ cứng, thẻ nhớ/máy ảnh (FS-20), Files (FS-10) | như trên, chữ `Copying photos to this iPhone needs ShotDex Unlock.` | ⚠️ CẦN QUYẾT (intent câu 5), mặc định cần mua |
| Đồng bộ nguồn: index lần đầu, quét lại, nhận file mới của nguồn thư mục/ổ/server; On-Server Check (FS-19.07) | `Syncing sources needs ShotDex Unlock.` (`gateSync`) | hàng nguồn ghi `Not Syncing`, chạm → màn mua |
| Chia sẻ index qua iCloud (Mac index giùm thiết bị khác) | `gateSync` | ⚠️ CẦN QUYẾT (intent câu 7), mặc định cần mua |

**Code (row 29e):** bảng trên là `PaidAction` (Domain/Purchase/PurchaseGate.swift) — mỗi hàng → `GateReason` (câu) →
`GateKind` (`gateSave`/`gateBackup`/`gateDownload`/`gateSync`) + `GateFollowUp` (dòng phụ: còn nguyên gì; tên job/server/
nguồn truyền vào khi có). Chỗ chặn gọi `await access.decide(action)` → `.proceed` · `.needsUnlock(action)` (mở màn với
`UnlockRequest(prompt: .gate(action, subject:), resume:)`) — chưa đọc được quyền mua lần mở này (`.checking` hoặc chỉ có
câu trả lời nhớ từ lần trước) thì đọc StoreKit trước rồi mới quyết. `GateSession(startedWith:)` là luật "chặn lúc bắt
đầu" (AC-8, AC-27) cho 29f/29g. Dòng phụ ngoài board: xoay `Your photos weren't changed.`, Markup/Collage/Combine/Resize `Nothing you made is lost.`,
cắt video và Compress `Your videos weren't changed.`, chép từ ổ/thẻ/Files `Nothing was copied.`, On-Server Check/index chung `It starts again as soon as you unlock.`

**Code (row 29g):** chạm (Back Up Now, New Backup, Resume, Retry, Unlock trên thẻ, Save to Photos từ server, Keep ảnh
server/ổ, Upload to Server — ở hàng menu và ở nút Upload, nhập thẻ, Common Photos, Mac thả file → Copy to Photos Library,
`Not Syncing`) đi qua `AccessStore.runPaid` → `PaidActionGate.run` (chạy, hoặc màn mua với resume là chính việc đó;
chạm thứ hai trong lúc đang hỏi bị bỏ qua). Việc tự chạy (lượt Backup, đọc nguồn, quét lại server, On-Server Check, index
chung, gom Common Photos, Keep xếp hàng) hỏi `PaidWorkGating.allowsWork` **ở đầu mỗi lượt**, không mở màn mua; bị giữ thì
nằm chờ (`BackupCoordinator.isHeldForUnlock`, `SourcesModel.syncHold`, `OnServerCheck.isHeldForUnlock`,
`KeepRunner.heldForUnlock`) và `PaidWorkLock` đánh thức khi mua. Màn hình đọc `AccessState.holdsPaidWork` (chỉ `.locked`,
không bao giờ lúc `.checking`): thẻ Backup `Paused` / `Backing up needs ShotDex Unlock.` / `Unlock` cho job đáng lẽ chạy
(theo dõi, chờ Wi-Fi/sạc/chỗ, iOS dừng, không tới được server) — lỗi mua không sửa được (mật khẩu, quyền Photos, nguồn vắng,
server đầy) giữ chữ và cách sửa của nó; hàng nguồn `Not Syncing · N items` (thêm sau tuần: `Not Syncing`) với khoá 12pt.
Extension upload của Photos bị tắt khi khoá. Mac: helper dựng cổng trong `MacDependencies.init`, đọc mua khi app gửi
`.accessChanged`; DEBUG `-ShotDexEntitlement` của app được chép sang helper. Upload to Server: dòng phụ `Nothing was uploaded.`;
New Backup, Common Photos: `Nothing was copied.`

**Code (row 29f):** lối ra của bảng đi qua `AccessStore.runPaid` ở **nút bắt đầu** (chạm lại trong lúc đang hỏi bị bỏ qua;
màn biến mất trong lúc đọc quyền mua → không bắt đầu gì; việc đã chạy thì chạy hết). iOS: Markup Save (`.markupSave`);
xoay (Viewer, thanh menu iPad, `.viewerRotate`); cắt video (`Save` của Trim, đọc lại video, `.viewerTrim`); Collage
Save/Share/Retry; Combine (Panorama, HDR, Focus Stack); Resize; Compress Videos. Mac: Markup; sheet Save and Export
(`.photoExport`; bản gốc, ảnh chưa sửa miễn phí), xoay ⌘R/⌥⌘R (Undo của lần xoay vừa làm không hỏi), Collage, Combine,
Resize, Compress. Không có lối nào cho `importFromServer` (không có màn Import from Server — ảnh server vào máy bằng
Save to Photos) — `GateCallSites.noEntryPoint`. Markup trên iOS giữ một `GateSession`: phiên mở
khi được phép thì phiên đó lưu không hỏi; Markup trên Mac và các công cụ khác chặn lúc bấm. Phần của trình sửa ảnh
(chấm khoá trên Save, pill, `Edited · Not Saved`, các hàng `editor*` của `PaidAction`) còn trong code nhưng không
có đường tới; xoá cùng trình sửa ảnh. Các hàng `videoStudio*` đã xoá 2026-12-27.

### 3.3 Câu còn treo — lý do của mặc định

1. **Sắp xếp miễn phí**: không tạo ra file, không ra khỏi máy; khoá nó thì app chỉ còn là trình xem.
2. **Xoay/cắt trong Viewer cần mua**: kết quả được ghi như một bản sửa (Photos edit hoặc recipe + `.xmp`), cùng nhóm
   với lưu Markup.
3. **Ảnh gốc miễn phí**: luật cũ "không giữ dữ liệu làm con tin"; chia sẻ đúng file người dùng đã có.
4. **Mở ảnh server là duyệt**: chặn nó thì nguồn server đã thêm không xem được gì ngoài thumbnail — trái với "duyệt
   miễn phí". "Tải" = chép file vào máy/thư viện để giữ.
5. **Chép từ ổ/thẻ/Files cần mua**: cùng bản chất với tải từ NAS (đưa file mới vào thư viện); miễn phí thì người dùng
   hỏi vì sao NAS khác ổ.
6. **Upload/Common Photos cần mua**: là ghi file ra chỗ khác, cùng nhóm với Backup.
7. **Chia sẻ index qua iCloud cần mua**: là đồng bộ; thiết bị chưa mua vẫn thấy index của chính nó.
8. **Dùng thử tự chạy**: người dùng chốt "1 tuần đầu"; Guideline 3.1.1 mô tả dùng thử cho app không subscription bằng sản
   phẩm `XX-day Trial` giá 0 mà người dùng phải bấm mua — tức không tự chạy. ShotDex nói rõ thời hạn, cái gì khoá sau đó
   và giá ngay ở Onboarding (điều 3.1.1 đòi), và tính tuần từ `AppTransaction` do App Store ký. Nếu Review từ chối →
   thêm sản phẩm `7-Day Trial` giá 0 và nút `Start Free Trial` ở Onboarding; đồng hồ khi đó tính từ ngày mua đã ký của nó.

## 4. Giá, sản phẩm, cờ build

- **Giá $9.99** (người dùng 2026-11-26); App Store tự quy đổi theo nước. App hiện giá lấy từ sản phẩm, không bao giờ viết
  cứng (kể cả dòng Onboarding).
- Sản phẩm: một non-consumable `ShotDex Unlock`, product id `com.hoangtuan.shotdex.unlock`, **không** bật Family Sharing
  (người dùng 2026-11-26). Một app record cho iOS và Mac (cùng bundle id) → universal purchase.
- Code (row 29c): `PurchaseStore` (Data/Purchase, `@MainActor @Observable`, trong `AppDependencies.purchases` và
  `MacDependencies.purchases`, `start()` lúc mở app) trên `StoreKitPurchaseClient` (StoreKit 2); luật quyền mua thuần ở
  `Domain/Purchase/PurchaseEntitlement.swift` (`.unknown` · `.notPurchased` · `.purchased` · `.revoked`). Chữ trên màn hình
  không nằm ở đây — store chỉ trả trường hợp (`PurchaseFailure`, `PurchaseRestoreOutcome`), màn mua (row 29e) viết câu.
- **Cờ build chủ dự án** (row 29d): điều kiện biên dịch `SHOTDEX_OWNER_UNLOCK` → `AccessState.unlocked(.ownerBuild)`,
  hàng Settings `Unlocked · Developer Build`. Có ở:
  - **Debug** — mọi build Debug là bản chủ dự án (`#if DEBUG || SHOTDEX_OWNER_UNLOCK` trong
    `Data/Purchase/OwnerBuild.swift`), không cần build setting nào;
  - **bản Release tự cài** (`/Applications/ShotDex.app`, build Release thử trên máy): **không phải một configuration
    trong project** mà file `Tools/ReleaseLocal.xcconfig` truyền trên dòng lệnh —
    `xcodebuild -scheme ShotDexMac -configuration Release -xcconfig Tools/ReleaseLocal.xcconfig …` — đặt
    `SHOTDEX_OWNER_UNLOCK SHOTDEX_RELEASE_LOCAL` (giữ `$(inherited)`). Project không nhắc tới file này, nên
    Product › Archive (cấu hình **`Release`**, lên TestFlight/App Store) **không bao giờ** có cờ.
  - Ba lớp chặn: (1) `#error` trong `OwnerBuild.swift` — cờ có mà không có `DEBUG` hay `SHOTDEX_RELEASE_LOCAL` thì
    không biên dịch được, câu lỗi nói rõ; (2) `Tools/owner-flag-check` — Release của cả 13 target không có cờ
    (`-showBuildSettings -alltargets`), `project.pbxproj` không nhắc file/cờ, xcconfig bật cờ cho `ShotDex`/`ShotDexMac`,
    guard (1) bắn đúng câu (`swiftc -typecheck`, không build); (3) lúc chạy, `AccessRules.ownerFlagHolds` chỉ giữ cờ khi không có
    `AppTransaction` đã xác minh (bản tự cài không có receipt) hoặc bản đó do Xcode ký (`xcode`); bản App Store ký —
    `production` (bản bán) hay `sandbox` (TestFlight) — bỏ qua cờ, nên bản cờ lọt vào archive vẫn bán. Lớp (1)(2) không
    chặn được ai cố tình archive với `-xcconfig Tools/ReleaseLocal.xcconfig` hay `OTHER_SWIFT_FLAGS` trên dòng lệnh —
    lớp (3) chặn; `/release-check` nên kiểm lệnh archive không có hai thứ đó.
  - Debug muốn thử khoá: launch argument `-ShotDexEntitlement trial|endsTomorrow|expired|unlocked|refunded` (chỉ DEBUG,
    `EntitlementOverride`) thắng cả cờ lẫn quyền mua thật; `trial` khi tuần thật đã hết → một tuần mới từ bây giờ.

### 4b. Mac và universal purchase (row 29i, 2026-11-26)

- **Một app record:** iOS (`ShotDex`) và Mac (`ShotDexMac`, app macOS gốc, không Catalyst) cùng bundle id
  `com.hoangtuan.shotdex` → thêm nền tảng macOS vào **cùng** app record trên App Store Connect là universal purchase:
  non-consumable `com.hoangtuan.shotdex.unlock` mua ở đâu cũng mở ở kia, không cần Restore. Mỗi nền tảng tải build
  riêng (số build riêng). Khi đã có bản macOS trong record, Mac App Store bán bản Mac gốc thay cho bản iPad chạy trên
  Mac ("Designed for iPad") — kiểm lựa chọn "iPhone and iPad Apps on Apple Silicon Macs" khi thêm nền tảng.
- **Cấu hình StoreKit:** `ShotDex.storekit` gắn vào Run của cả scheme `ShotDex` và `ShotDexMac`
  (`StoreKitConfigurationFileReference ../../ShotDex.storekit`, đã kiểm row 29i) — chỉ có hiệu lực khi chạy từ Xcode;
  build mở bằng `open`/`simctl launch` không có sản phẩm (dùng `-ShotDexConfiguredProduct` cho ảnh chụp). Archive không
  mang file này.
- **`AppTransaction` trên Mac:** chỉ bản Mac App Store / TestFlight có (macOS 15 ≥ 13, đủ). Bản Debug và bản tự cài
  `ReleaseLocal` → `.unavailable` hoặc không xác minh → Keychain chạy tuần, cờ chủ dự án mở khoá (§5). Có dùng chung
  `originalPurchaseDate` giữa iOS và Mac hay không: chưa biết → REAL_DEVICE_CHECKS §G.
- **Keychain data-protection trên Mac — không cần `keychain-access-groups`.** Item không đặt `kSecAttrAccessGroup` nên
  vào nhóm mặc định = `com.apple.application-identifier` (`MF2ESUE9HV.com.hoangtuan.shotdex`), mà mọi bản ký bằng team
  đều có (Xcode Automatic signing chèn nó, profile của App Store/TestFlight cũng vậy; TN3137: "macOS builds the list of
  data protection keychain access groups available to your program from its code signing entitlements"). Chứng minh:
  `ShotDexMacTests/MacKeychainTrialClockTests` (ghi, đọc, cập nhật trên host Mac đã ký, không có access group) pass
  2026-11-26; `codesign -d --entitlements` của bản Debug và `/Applications/ShotDex.app` đều có application-identifier.
  Helper `--agent` là cùng binary, cùng chữ ký → cùng nhóm; nó cũng đọc và ghi đồng hồ (`MacAgent.start` → `access.start()`, `.accessChanged` → `refreshClock()`), nên dùng chung một bản ghi Keychain với app. Chỉ cần `keychain-access-groups`
  nếu sau này chia item với app/extension khác. Bản **không ký** (ad-hoc, `CODE_SIGNING_ALLOWED=NO`) không có nhóm →
  `errSecMissingEntitlement` → `.unreadable`, đồng hồ chạy trong bộ nhớ (mỗi lần mở một tuần mới) — chỉ là bản thử,
  không bao giờ phát hành. **Không đổi entitlement nào.**
- **Màn Mac (row 29i):** Settings › General nhóm đầu (không tiêu đề) `ShotDex Unlock` + giá trị trạng thái + nút
  `Unlock…` (khi chưa mở khoá: trong Free Trial, `Not Unlocked`, `Checking…`) mở sheet `MAC_Unlock` trên cửa sổ Settings
  (Restore Purchases trong sheet); chân nhóm `Works on iPhone, iPad and Mac with the same Apple Account.` — board
  `MAC_SettingsGeneral` tweak `unlock`. Hoàn tiền: toast của cửa sổ `ShotDex Unlock was refunded.` một lần, chỉ khi cửa
  sổ đang ở trước, không có sheet, sau lần đọc StoreKit của lần mở này (lấy sau 0,5 s để toast chắc chắn đang nghe) —
  board `Main` tweak `refunded`. Mac không có cửa sổ Onboarding: dòng Onboarding nằm dưới dòng riêng tư của màn đầu
  tiên (`MacEmptyLibrary`, board `MAC_EmptyLibrary` tweak `purchase`), cùng luật `OnboardingPurchaseLine`. **Nhắc trên
  Mac (row 29k):** banner `Your free trial ends tomorrow.` là toast của cửa sổ Library (như toast hoàn tiền, 5 s, bấm để
  đóng — bấm đi cũng tính đã thấy) và màn `offer` là sheet `MAC_Unlock` trên cửa sổ đó — cùng luật, cùng dấu "đã hiện"
  với iOS (§5 "Code nhắc"), cùng nhịp `TrialReminderPacing`. "Không bận" trên Mac: cửa sổ là key, app ở trước, không
  sheet/alert/popover, không trang nào chiếm cửa sổ (viewer, Markup, Resize, Compress, Burst, Collage, Combine, Cull),
  không đang gõ chữ hay giữ chuột, không toast khác, không sheet mua nào đã được hỏi (`MacUnlockHost`,
  `MacRootWindow.swift`). Mọi sheet mua trên Mac cũng gọi `unlockSheetShown()` như iOS. Helper `--agent` không có cửa
  sổ nên không bao giờ hiện nhắc. Board `Main` tweak `trialReminder`; `offer` = `MAC_Unlock` `state` `offer`.

## 5. Hành vi

### Free Trial (7 ngày) — đồng hồ

- **Bắt đầu**: `AppTransaction.originalPurchaseDate` — ngày Apple Account này lần đầu có ShotDex từ App Store, do App
  Store ký, đọc được không cần server. **Hết**: bắt đầu + 7 ngày (168 giờ).
- **Được gì**: xoá app cài lại, máy mới cùng Apple Account, iPad/Mac cùng Apple Account → cùng một tuần, không reset
  (giao dịch đã ký đi theo tài khoản). Vặn giờ máy lùi không kéo dài: "bây giờ" là giờ lớn nhất từng thấy (Keychain) và
  `signedDate` của `AppTransaction` khi vừa làm mới online.
- **Dự phòng**: lần đầu mở mà chưa đọc được `AppTransaction` (mất mạng, bản build Xcode) → dùng ngày thấy app lần đầu
  lưu trong Keychain; đọc được `AppTransaction` sau đó → lấy ngày **sớm hơn** trong hai ngày.
- **Không làm được** (ghi rõ, không hứa): Apple Account khác trên cùng máy có tuần mới (không có định danh máy nào dùng
  được mà không cần server — DeviceCheck cần server, bị loại); Keychain sống qua xoá app là hành vi hiện tại của iOS,
  Apple không cam kết; TestFlight/sandbox có `originalPurchaseDate` riêng mỗi lần cài thử nên không chứng minh được hành
  vi thật; universal purchase có dùng chung `originalPurchaseDate` giữa iOS và Mac hay không — kiểm ở TestFlight (row 30).
- **Code (row 29d):** luật thuần ở `Domain/Purchase/TrialClock.swift` (`TrialClock.advance` / `.status` /
  `.needsSave`, `TrialClockRecord` = `start` + `latestSeen`) và `Domain/Purchase/AccessState.swift`
  (`AccessRules.state` → `AccessState`: `.trial(daysLeft:endsAt:)` · `.unlocked(.purchased | .ownerBuild |
  .debugOverride)` · `.locked(.trialEnded | .refunded)` · `.checking`). `AccessStore` (Data/Purchase,
  `@MainActor @Observable`, `AppDependencies.access` / `MacDependencies.access`, `start()` cạnh `purchases.start()`)
  giữ bản ghi Keychain (`KeychainTrialClockStorage`, service `com.hoangtuan.shotdex.trial`, `AfterFirstUnlock` — theo
  bản sao lưu mã hoá sang máy mới, không đồng bộ iCloud; Mac dùng data-protection Keychain) và đọc
  `AppTransaction.shared` (`StoreKitAppTransactionSource`; **không bao giờ** `refresh()` — nó bắt đăng nhập). Chỗ chặn
  gọi `await access.refresh()` rồi đọc `access.state`.
  - Thứ tự: cờ DEBUG → cờ chủ dự án → đã mua → còn tuần → (`.unknown` → `.checking`: chỗ chặn chờ
    `refreshEntitlement()` chứ không mở màn mua cho người có thể đã mua) → `.revoked` → `locked(.refunded)` → còn lại
    `locked(.trialEnded)`. **Hoàn tiền trong Free Trial (7 ngày) vẫn còn Free Trial**; hết 7 ngày mới khoá (`refunded`).
  - `AppTransaction` **không xác minh được** = như không có: không đọc ngày nào của nó. Chưa có bản đã xác minh thì mỗi
    `refresh()` hỏi lại (một lần đọc một lúc); có rồi thì thôi.
  - Số ngày còn lại = số **ngày lịch** từ hôm nay tới ngày hết, theo múi giờ của người dùng (bắt đầu 12-01 09:00 → cả
    ngày 12-03 là 5, 12-07 là 1 = "hết ngày mai", 12-08 trước 09:00 là 0 = "hết hôm nay"; chữ do màn hình viết). Giờ
    hết là một thời điểm (bắt đầu + 168 giờ), giống nhau ở mọi múi giờ, không dài thêm khi đổi giờ mùa hè.
  - Ghi Keychain khi: lần đầu, `start` đổi, vừa qua giờ hết (vặn lùi ngay sau đó không mở lại), hoặc `latestSeen` đi
    ≥ 5 phút so với **bản đã ghi** — không ghi mỗi lần chạm chỗ chặn; ghi hỏng thì lần đọc sau ghi lại. App vào nền
    (iOS `scenePhase` background, Mac `willResignActive`) → `flush()` ghi luôn giờ vừa thấy, nên nhiều lần mở ngắn rồi
    vặn lùi cũng không kéo dài tuần. App ra trước (`active` / `didBecomeActive`) → `refreshClock()`, tuần hết lúc app ở
    nền hiện là đã hết.
  - Keychain **không đọc được** (máy chưa mở khoá từ lúc bật, thiếu entitlement) ≠ lần đầu: không ghi đè, đồng hồ chạy
    trong bộ nhớ và đọc lại ở lần sau; đọc được thì dùng ngày bắt đầu đã lưu. Mục không giải mã được thì coi như không
    có (ghi lại). Keychain không ghi được (bản Mac không ký) → đồng hồ chạy trong bộ nhớ cho lần mở đó.
  - Giá phải trả của chặn vặn lùi (chấp nhận, chưa hỏi lại người dùng): giờ máy đặt **tiến** một lần — kể cả nhầm — hay
    lần mở đầu với giờ máy **lùi** quá ngày tải app thì tuần hết luôn, không có gì kéo lại.
  - **iOS và Mac:** iOS bản App Store/TestFlight có `AppTransaction` đã xác minh (`production`); bản Xcode có bản ký
    bởi Xcode, thường không xác minh → Keychain chạy tuần. Mac tự cài (`ReleaseLocal.xcconfig`) hay chạy từ Xcode không
    có receipt App Store → `.unavailable`, cờ chủ dự án mở khoá; chỉ bản Mac App Store có `AppTransaction`. Hệ quả
    Keychain "sớm hơn": một Apple Account khác trên cùng máy mà Keychain còn giữ thì nhận luôn ngày bắt đầu cũ.
- **Nhắc**: hàng Settings hiện số ngày còn lại; **một** banner lúc còn 1 ngày (`Your free trial ends tomorrow.`); lần mở
  đầu tiên sau khi hết → màn mua `state` `offer` một lần. Không nhắc gì thêm.
- **Code nhắc (row 29h):** luật thuần `TrialReminderRules.due` (Domain/Purchase/TrialReminder.swift): banner khi
  `.trial(daysLeft: 1)` — "ngày mai" theo **múi giờ của người dùng** (số ngày lịch của `TrialClock.status`); màn `offer`
  khi `.locked(.trialEnded)` (hoàn tiền thì không — đã có banner riêng); cả hai chỉ sau khi lần mở này đã đọc quyền mua
  từ StoreKit. Đã hiện thì nhớ trong `UserDefaults` (`purchase.reminder.endsTomorrowShown` / `…weekEndedShown`,
  `AccessStore.dueReminder` / `markReminderShown`) — đánh dấu đúng lúc hiện, không lúc hỏi. Màn hình: modifier
  `trialReminders` (Features/Unlock/UnlockSheet.swift) ở hai gốc của `RootTabView` (không ở Onboarding) — chờ lúc
  **không bận**: cửa sổ của chính nó không có sheet/cover/alert nào (viewer và Markup là cover), không đang chọn, không
  banner khác, không màn mua nào đang mở, không ở tab Search (iOS 26 bỏ sheet trên tab đó); yên 1,5 s rồi mới hiện; hỏi
  lại mỗi 2 s (nhịp chung iOS/Mac: `TrialReminderPacing`, row 29k). Banner 4 s, không nút (giống banner hoàn tiền);
  màn `offer` là `UnlockPrompt.reminder`. Mac: §4b. Một màn mua bất kỳ
  (của chỗ chặn) hiện sau khi hết tuần cũng tính là đã đưa `offer`.
  - Chấp nhận, không hỏi lại: bay về phía đông qua nửa đêm có thể nhảy từ 2 ngày xuống 0 → không banner, chỉ màn `offer`
    sau đó; cả ngày cuối không lúc nào rảnh (hay không mở app) → không banner; dấu "đã hiện" nằm trong `UserDefaults` nên
    xoá app cài lại thì mỗi cái hiện lại tối đa một lần cho bản cài đó.
  - Banner chỉ tính "đã hiện" khi còn trên màn sau 1,5 s, hoặc khi việc chờ bị huỷ lúc nó đang trên màn (app vào nền,
    cửa sổ ra sau) (banner khác thay nó → vẫn còn nợ, thử lại); màn `offer` tính
    lúc đặt `unlockRequest`. Một màn mua bất kỳ đóng lại sau khi hết tuần cũng đánh dấu `offer` (tuần hết lúc màn đang mở).
  - Giới hạn đã biết: StoreKit đọc quyền mua không báo lỗi — mất mạng mà đọc ra rỗng thì coi như "đã đọc, chưa mua", nên
    người đã mua ở máy khác, mở app lần đầu sau tuần khi mất mạng, vẫn có thể gặp màn `offer` (một lần; mua/khôi phục
    ngay trong đó). Board: banner ở `Main` (iPhone, Duo trong: `state` `trialReminder`; iPad: tweak `trialReminder`),
    `offer` là `PH_Unlock`/`IP_Unlock`/`DI_Unlock` `state` `offer`.
  - DEBUG: `-ShotDexEntitlement endsTomorrow` (tuần hết trưa mai); nhắc **không** chạy khi có `-ShotDexEntitlement` trừ
    khi thêm `-ShotDexTrialReminders` (xoá dấu "đã hiện" lúc mở) — để script UI khoá app không gặp màn `offer`;
    `-ShotDexStickyReminder` giữ banner cho ảnh chụp; `-ShotDexConfiguredProduct` cho Onboarding và màn mua giá của
    `ShotDex.storekit` khi sim không có cấu hình StoreKit; `-ShotDexOnboarding` hiện lại Onboarding trên sim đã cấp
    quyền Photos.

### Chỗ chặn

- Chạm một lối của §3.2 khi chưa mua và hết tuần → mở `Unlock ShotDex` với thẻ ngữ cảnh (câu của bảng + dòng phụ nói việc
  đang làm còn nguyên); mua xong → hành động **tự chạy tiếp**, không phải chạm lại. Đóng màn mua → quay về đúng chỗ,
  không mất gì (Markup giữ các lớp và Undo).
- **Nói trước khi bấm**: nút/lối cần mua không mờ đi (mờ = hỏng); trong menu có ký hiệu khoá 12pt cạnh chữ (VoiceOver
  `Requires ShotDex Unlock`).
- **Chặn ở lúc bắt đầu, không ở lúc kết thúc**: export/lưu/backup đã chạy trước khi hết tuần (hay trước khi bị hoàn tiền)
  chạy xong; phiên Markup trên iOS mở trong Free Trial (7 ngày) lưu được phiên đó.
- **Backup khi hết hạn**: lượt backup đang chạy chạy xong, lượt kế không bắt đầu; job giữ nguyên cấu hình; màn Backup ghi
  `Paused — Backing up needs ShotDex Unlock.`; **không bao giờ xoá gì trên NAS**. Mua → job chạy tiếp từ chỗ dừng.
- **Nguồn khi hết hạn**: thêm nguồn vẫn được, hàng nguồn ghi `Not Syncing` (chữ phụ, không đỏ); hàng đã index trước đó
  vẫn duyệt được nhưng file mới không vào; chạm `Not Syncing` → màn mua `gateSync`. Mua → index bắt đầu, không phải thêm lại.

### Mua, khôi phục, lỗi

- **Mua:** thành công → mở khoá ngay, màn `state` `unlocked`; người dùng huỷ → im lặng, không báo lỗi; Ask to Buy →
  `Waiting for Approval`, được duyệt lúc nào app mở khoá lúc đó (kể cả lần mở sau); lỗi → câu nói rõ + `Try Again`.
- **Restore Purchases** trên màn mua và trong Settings; không có gì để khôi phục → `No purchases to restore for this
  Apple Account.`
- **Mất mạng:** giao dịch đã ký StoreKit giữ trên máy là đủ; app mở khoá không cần mạng. Chưa từng tải được giá → nút
  mua mờ, `Can't reach the App Store. Check your connection.`
- **Hoàn tiền, thu hồi:** giao dịch bị thu hồi → khoá lại từ lần chạm kế tiếp; ảnh, bản sửa, collage, nguồn, bản backup
  không bị xoá hay giấu; một banner một lần `ShotDex Unlock was refunded.`
- **Giao dịch không xác minh được** (chữ ký sai) → coi như chưa mua.
- **Thanh toán bị tắt** (Screen Time) → nút mua mờ, `Purchases are turned off on this device.`; Restore vẫn chạy.

## 6. Màn hình

**Chữ trên màn (người dùng 2026-11-27, row 29m):** luôn gọi là **Free Trial** (`free trial` giữa câu) — không bao giờ
"free week" trên iOS hay Mac: banner `Your free trial ends tomorrow.`, dòng Onboarding `7-day free trial. Then …`,
thẻ sheet / Settings `Free Trial · N Days Left`, `Free Trial Ended`.

| Màn | Nội dung |
|---|---|
| `Unlock ShotDex` iPhone (board `PH_Unlock`) | page sheet; biểu tượng app 56, tiêu đề, `One purchase. No subscription.`; thẻ ngữ cảnh (Free Trial còn N ngày / hết Free Trial / câu của lối bị chặn); nhóm `With Unlock` (5 hàng: `Save Markup, rotations and trims` · `Save collages and combined photos` · `Resize photos and compress videos` · `Back up to your NAS or server` · `Server downloads and source syncing`) và `Always Free` (`Browse your library, see every detail and organize your photos.`); khối dưới ghim: `Unlock for $9.99` (nút accent duy nhất, `.primaryAction` capsule 50, nền `accentFill` — cùng ở Duo trong `DI_Unlock`; iPad 44) · `Restore Purchases` 44 · chân `Works on iPhone, iPad and Mac with the same Apple Account.` Không có nút dùng thử, không dòng Family Sharing |
| iPad (board `IP_Unlock`), Duo trong (`DI_Unlock`) | form sheet **700×560** hai cột (vừa trần 700×640 của IPAD_STYLE và màn Duo cao 669): trái = đầu trang, thẻ ngữ cảnh, nút; phải = hai nhóm danh sách. Duo ngoài: page sheet toàn màn như iPhone, chừa rail 84 (không board riêng, dùng bố cục `PH_Unlock`) |
| Mac (board `MAC_Unlock`) | sheet 480 trên cửa sổ Library (từ Settings: trên cửa sổ Settings), kiểu MAC_STYLE: hàng nút dưới phải `Close` · `Unlock for $9.99` (accentFill), `Restore Purchases` dưới trái; Settings › General có hàng trạng thái + `Unlock…` (§4b, board `MAC_SettingsGeneral`) |
| Settings › hàng `ShotDex Unlock` | giá trị: `Free Trial · 5 Days Left` · `Unlocked` · `Unlocked · Developer Build` · `Not Unlocked` (`Checking…` thoáng qua khi chưa đọc quyền mua); hàng đầu tiên, không tiêu đề nhóm, không chevron (mở sheet, không đẩy trang); sidebar iPad/Duo trong: hàng đầu, giá trị ngắn `5 Days Left` · `Unlocked` · `Not Unlocked` (row 29e, board `PH_Settings`/`IP_Settings`/`DI_Settings`/`DC_Settings`); mở màn mua |
| Onboarding (FS-09) | một dòng dưới nút cuối: `7-day free trial. Then $9.99 once to keep saving, backing up and syncing — browsing and organizing stay free.` (giá từ sản phẩm; chưa tải được giá → `a one-time purchase`; thử lại mỗi 2 s khi Onboarding đang mở). Footnote, chữ phụ, giữa, rộng tối đa 560: iPhone ngay dưới Continue (cách 12, đáy cách vùng home 24; `Next:` ở trên Continue), iPad/Duo dưới dòng `Next:` (cách 8, đáy 20). Chỉ hiện khi đúng: tuần mới nguyên vẹn (`daysLeft` 7, quyết từ khung hình đầu — Continue không nhảy khi StoreKit trả lời), hoặc bản chủ dự án/DEBUG; đã mua, giữa tuần (cài lại, máy thứ hai), hết tuần → không dòng nào (`OnboardingPurchaseLine`). Không màn mua nào mở từ Onboarding. Board `PH_Onboarding`, `IP_Onboarding`, `DI_Onboarding`, `DC_Onboarding` (row 29h); Mac: dưới dòng riêng tư của màn đầu tiên, 12pt, rộng tối đa 520, cách 8 (`MAC_EmptyLibrary`, row 29i) |

## 7. Dữ liệu và ràng buộc

| Mặt | Ràng buộc |
|---|---|
| Lưu | không đụng DB; StoreKit giữ giao dịch và `AppTransaction` đã ký; Keychain giữ ngày thấy app lần đầu và giờ lớn nhất từng thấy; app nhớ "trạng thái xác minh gần nhất" chỉ để vẽ ngay lúc mở app, luôn kiểm lại |
| Riêng tư | phần mua chỉ nói chuyện với App Store; không analytics; FS-27 không thêm mục thu dữ liệu nào. Manifest iOS và Mac khai `Customer Support` + `Other Diagnostic Data` + `Device ID` (mã khoá App Attest) cho phiếu hỗ trợ FS-13, iOS thêm `Coarse Location` cho widget thời tiết — tất cả không gắn danh tính, không theo dõi, App Functionality, và không mục nào do phần mua ([NF-03 §4](../../04-non-functional-design/NF-03-privacy-and-security.md), row 29l, row 29p); nhãn riêng tư App Store phải khớp — câu trả lời ở [NF-03 §4b](../../04-non-functional-design/NF-03-privacy-and-security.md) |
| Test | `ShotDex.storekit` trong repo (`ShotDex Unlock` $9.99, không family-shareable), gắn vào Run của scheme `ShotDex` và `ShotDexMac`; unit test dùng phiên StoreKitTest (mua, huỷ, Ask to Buy, lỗi, hoàn tiền) và đồng hồ + nguồn `AppTransaction` giả; không test nào chạm App Store thật |
| Mac | universal purchase chỉ chạy với bản bán qua Mac App Store; bản tự cài build với `-xcconfig Tools/ReleaseLocal.xcconfig` (cờ build, §4) |
| Truy cập | màn mua theo Dynamic Type tới AX5; ký hiệu khoá có nhãn VoiceOver `Requires ShotDex Unlock` |

## 8. Rủi ro đã biết

| Rủi ro | Xử lý |
|---|---|
| App Review không nhận dùng thử tự chạy (Guideline 3.1.1) | Onboarding nói rõ thời hạn, cái gì khoá, giá; phương án lùi sẵn ở §3.3 câu 8 |
| Cờ build lọt vào bản App Store | cờ chỉ ở Debug + `-xcconfig Tools/ReleaseLocal.xcconfig` (project không nhắc tới); `#error` khi cờ có mà thiếu `DEBUG`/`SHOTDEX_RELEASE_LOCAL`; `Tools/owner-flag-check` (nên thêm vào `/release-check`); lúc chạy bản `production` bỏ qua cờ (AC-21) |
| Chặn rải rác, quên một lối vào (menu, phím tắt, Shortcuts, kéo-thả, batch) | mọi lối vào đọc cùng một bảng; test duyệt cả bảng (AC-14) |
| Giờ máy bị vặn lùi | giờ lớn nhất từng thấy + `signedDate` (AC-12) |
| Hết hạn giữa một việc dài (export, backup) | chặn lúc bắt đầu, không lúc kết thúc (AC-27) |
| Người dùng đặt xong Markup hay collage rồi mới biết không lưu được | thẻ nói `Nothing you made is lost.`, đóng màn mua về đúng chỗ, mua xong tự lưu (§5) |
| Chữ trên App Store Connect còn hứa sửa ảnh hay làm video | dán chữ ở §9; Guideline 2.3.1 và 3.1.1 đòi mô tả đúng thứ app có |

## 9. Chữ dán vào App Store Connect

App không tự đổi được phần này: người dùng dán tay ở **App Store Connect › ShotDex › Monetization › In-App Purchases ›
ShotDex Unlock**. Chữ trong `ShotDex.storekit` giống hệt (tệp đó chỉ dùng khi chạy từ Xcode). Giới hạn theo trang trợ
giúp In-App Purchase của Apple, đọc 2026-12-27.

| Ô | Giới hạn | Dán nguyên văn |
|---|---|---|
| Reference Name (chỉ mình thấy) | 64 | `ShotDex Unlock` |
| Product ID (không đổi được sau khi tạo) | — | `com.hoangtuan.shotdex.unlock` |
| Display Name, English (U.S.) | 2–30 | `ShotDex Unlock` |
| Description, English (U.S.) | 45 | `Save your work, back up and sync. Buy once.` |

Review Notes (tối đa 4000 ký tự):

```text
ShotDex is a photo library manager. Everything is open for 7 days from the first download. After that, browsing, searching, viewing details and organizing photos stay free.

ShotDex Unlock is a one-time, non-consumable purchase. It unlocks saving Markup, rotated photos, trimmed videos, collages and combined photos; resizing photos and compressing videos; backing up to a NAS or server; and server downloads and source syncing. There is no subscription and no account.

To see the purchase screen: Settings > ShotDex Unlock (on Mac: ShotDex > Settings > General > Unlock). Restore Purchases is on the same screen.

Markup adds text, shapes, pictures and drawing on top of a photo. There is no color or exposure editing, and ShotDex does not create videos.
```

Trang app (Promotional Text, Description, Keywords, ảnh chụp, What's New) cũng không được nhắc trình sửa ảnh, preset màu,
Video Studio hay tạo video. Câu dùng được cho phần mua trong Description:

```text
Free for 7 days. After that, browsing and organizing stay free. One purchase unlocks saving Markup, rotations, trims, collages and combined photos, resizing photos, compressing videos, backing up to your NAS or server, server downloads and source syncing. No subscription. Works on iPhone, iPad and Mac with the same Apple Account.
```
