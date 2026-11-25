# FS-27.01 — Tiêu chí nghiệm thu: mua một lần

`FS-27.01` · phần tiếp của [README](README.md) · cập nhật 2026-11-26

**Một câu:** 29 AC cho mô hình người dùng chốt 2026-11-26 (tuần đầu đủ hết; sau đó xem + sửa miễn phí, lưu/Backup/tải/
đồng bộ cần mua $9.99; không Family Sharing; cờ build cho bản tự cài). AC-1…20 là 20 AC cũ còn đúng (viết lại chỗ giá,
Family Sharing, đồng hồ, bảng chặn); AC-21…29 mới. "Hết tuần" = đã quá 7 ngày tính từ `AppTransaction.originalPurchaseDate`
và chưa mua. "Lối cần mua" = một hàng của bảng README §3.2.

Môi trường thử: `ShotDex.storekit` (sản phẩm `ShotDex Unlock` $9.99, không family-shareable), phiên StoreKitTest và nguồn
`AppTransaction` + đồng hồ giả trong unit test; không chạm App Store thật. Gom AC theo lượt code ở cột cuối của
INTENTS_LOOP row 29c….

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | storefront Mỹ, chưa mua | mở `Unlock ShotDex` | nút `Unlock for $9.99` lấy giá từ sản phẩm (đổi giá trong cấu hình thành $12.99 → nút và dòng Onboarding đổi theo, không sửa code) | ⚠️ chưa có — `PurchaseStoreTests.priceComesFromTheProduct` |
| AC-2 | hết tuần, Editor có 1 chỉnh sửa | chạm Save → màn mua (`gateSave`) → mua thành công | màn mua đóng, ảnh được lưu **không cần chạm Save lần nữa**, quyền mua = đã mua | ⚠️ chưa có — `PurchaseGateTests.purchaseResumesTheAction` + ảnh `PH_Unlock` state `gateSave` |
| AC-3 | chưa mua | bắt đầu mua rồi huỷ ở bảng App Store | màn mua giữ nguyên, không alert lỗi, chưa mua | ⚠️ chưa có — `PurchaseStoreTests.cancelIsSilent` |
| AC-4 | tài khoản con, Ask to Buy bật | mua | màn hiện `Waiting for Approval`; phụ huynh duyệt khi app đang mở → mở khoá trong ≤ 2 s không cần thao tác; duyệt khi app đóng → mở khoá ở lần mở sau | ⚠️ chưa có — `PurchaseStoreTests.askToBuyApprovedLater` |
| AC-5 | mua lỗi mạng (phiên test đặt lỗi) | mua | `Couldn't complete the purchase. Check your connection and try again.` + `Try Again`; chưa mua | ⚠️ chưa có — `PurchaseStoreTests.failureShowsRetry` |
| AC-6 | Apple Account đã mua, cài mới app | chạm Restore Purchases | đã mua; Apple Account chưa mua → `No purchases to restore for this Apple Account.` | ⚠️ chưa có — `PurchaseStoreTests.restore` (hai ca) |
| AC-7 | đã mua, bật chế độ máy bay | khởi động lại app, chạm một lối cần mua | chạy luôn, không màn mua, không chờ mạng | ⚠️ chưa có — `PurchaseStoreTests.offlineEntitlementFromSignedTransaction` + máy thật |
| AC-8 | đã mua, Editor đang mở 2 chỉnh sửa chưa lưu | giao dịch bị hoàn tiền (phiên test refund) rồi chạm Save | lần lưu này **vẫn lưu** (phiên mở trước khi thu hồi); lần chạm Save ở phiên Editor kế tiếp → màn mua; banner một lần `ShotDex Unlock was refunded.`; không ảnh/bản sửa/project/nguồn/bản backup nào bị xoá hay ẩn | ⚠️ chưa có — `PurchaseGateTests.revocationLocksNextStartOnly` |
| AC-9 | giao dịch có chữ ký không xác minh được | mở app | coi như chưa mua; không crash | ⚠️ chưa có — `PurchaseStoreTests.unverifiedIsNotEntitled` |
| AC-10 | Family Sharing **tắt**: sản phẩm trong `ShotDex.storekit` không family-shareable; một người trong nhóm gia đình đã mua | thành viên khác mở app | thành viên **chưa** có quyền mua (theo tuần miễn phí của chính họ); màn mua không có dòng Family Sharing | ⚠️ chưa có — `PurchaseStoreTests.familySharedIsNotEntitled` + kiểm file cấu hình |
| AC-11 | mua trên iPhone với Apple Account X | mở ShotDex Mac (bản Mac App Store/sandbox) cùng X | Mac mở khoá không cần mua lại, chạm Restore không cần | ⚠️ chưa có — StoreKit config trên scheme `ShotDexMac` + máy thật/TestFlight |
| AC-12 | `originalPurchaseDate` 2026-12-01 09:00 | giờ máy 2026-12-08 08:59 / 09:01; rồi vặn giờ máy lùi về 12-05 | 08:59 → mọi thứ mở; 09:01 → hết tuần, lối cần mua mở màn mua; vặn lùi → **vẫn hết** (giờ lớn nhất từng thấy) | ⚠️ chưa có — `TrialClockTests` (đồng hồ giả) |
| AC-13 | tuần bắt đầu 12-01, hôm nay 12-03 | xoá app, cài lại; cũng cùng Apple Account trên iPad | cả hai hiện `Free Trial · 5 Days Left` (không reset); lần đầu mở mất mạng (chưa đọc được `AppTransaction`) → dùng ngày thấy app trong Keychain, đọc được sau → lấy ngày sớm hơn | ⚠️ chưa có — `TrialClockTests.trialFollowsTheAccount`, `.keychainFallbackTakesTheEarlierDate`; cài lại thật ở TestFlight (row 30) |
| AC-14 | bảng lối cần mua (README §3.2), hết tuần | gọi chỗ chặn cho từng hàng, trên iPhone, iPad, Duo, Mac | mỗi hàng mở màn mua với đúng `state` (`gateSave`/`gateBackup`/`gateDownload`/`gateSync`); đang trong tuần hoặc đã mua → không hàng nào chặn; bốn thiết bị cùng một tập hàng (duyệt bảng, không liệt kê tay) | ⚠️ chưa có — `PurchaseGateTests.everyPaidActionIsGated` |
| AC-15 | hết tuần | duyệt, Search, lọc, Statistics, Info, mở Editor và dùng mọi công cụ, phát video, slideshow, chia sẻ ảnh gốc, xoá, sắp xếp (README §3.1), Revert to Original, thêm nguồn, Restore | không cái nào mở màn mua | ⚠️ chưa có — `PurchaseGateTests.neverGated` |
| AC-16 | Screen Time chặn mua trong app | mở màn mua | nút mua mờ, `Purchases are turned off on this device.`; Restore Purchases vẫn bấm được | ⚠️ chưa có — `PurchaseStoreTests.paymentsDisabled` + ảnh |
| AC-17 | máy chưa từng tải được sản phẩm, mất mạng | mở màn mua | nút mua mờ, `Can't reach the App Store. Check your connection.` (`state` `offline`); có mạng lại → giá hiện trong ≤ 3 s không cần mở lại | ⚠️ chưa có — `PurchaseStoreTests.noProductsOffline` |
| AC-18 | tuần ngày 3 / đã mua / hết tuần chưa mua | mở Settings | hàng `ShotDex Unlock` lần lượt `Free Trial · 5 Days Left` · `Unlocked` · `Not Unlocked`; VoiceOver đọc cả nhãn lẫn giá trị | ⚠️ chưa có — ảnh iPhone 26.5 sáng/tối |
| AC-19 | màn mua, Dynamic Type AX5 | mở | không chữ nào bị cắt, nút chính vẫn thấy được khi cuộn; nhãn khoá đọc `Requires ShotDex Unlock` | ⚠️ chưa có — ảnh + dump ui-drive |
| AC-20 | `ShotDex.storekit` trong repo | chạy unit test FS-27 với mạng tắt | mọi test pass, không yêu cầu đăng nhập App Store; privacy manifest không có mục thu dữ liệu mới (Keychain/UserDefaults đã khai báo đúng lý do) | ⚠️ chưa có — `/test Purchase` + `privacy-manifest` agent |
| AC-21 | ba cấu hình build | build Debug, `Release-Local`, `Release` | Debug và `Release-Local`: Settings `Unlocked · Developer Build`, không lối nào chặn; `Release`: không có `SHOTDEX_OWNER_UNLOCK` ở target nào (`xcodebuild -showBuildSettings`); thêm cờ vào Release → build fail với câu nói rõ; Debug + `-ShotDexEntitlement expired` → khoá như người dùng thật | ⚠️ chưa có — script kiểm build settings + `/release-check` + ảnh Settings |
| AC-22 | hết tuần, ảnh RAW | mở Editor, dùng Adjust, Mask, Heal, Color, Crop, Markup | mọi công cụ chạy và preview đổi; pill `Editing is free. Saving needs ShotDex Unlock.` một lần; chạm Save → `gateSave`; Close → về Editor, đủ chỉnh sửa và Undo; rời Editor → hỏi Discard như thường | ⚠️ chưa có — `PurchaseGateTests.editorKeepsEditsWhenGated` + ảnh iPhone, iPad |
| AC-23 | hết tuần | mở project Video Studio, sửa, đóng; mở Collage, Combine, Resize, Compress Videos | project tự lưu nháp (mở lại còn sửa đổi); Export/Save của từng công cụ → màn mua `gateSave` đúng câu của bảng; không file đầu ra nào được ghi | ⚠️ chưa có — `PurchaseGateTests.outputsAreGatedDraftsAreKept` |
| AC-24 | job Backup liên tục tạo trong tuần, NAS test cục bộ | tuần hết giữa một lượt backup 200 ảnh | lượt đó chạy hết 200; lượt kế không bắt đầu; màn Backup `Paused — Backing up needs ShotDex Unlock.`; Back Up Now → `gateBackup`; không file nào trên NAS bị xoá; mua → lượt kế chạy, cấu hình job nguyên vẹn | ⚠️ chưa có — `BackupGateTests` (SMB/WebDAV test cục bộ) |
| AC-25 | hết tuần, nguồn server NAS Home đã index | duyệt NAS Home, mở một ảnh; rồi Import from Server, Keep on This iPhone, Save to Photos | duyệt và mở ảnh chạy (README §3.1, câu 4); ba lối kia → `gateDownload`; không file nào chép vào máy | ⚠️ chưa có — `PurchaseGateTests.serverDownloadIsGated` + ảnh |
| AC-26 | hết tuần | thêm nguồn thư mục `Client Shoots` (120 ảnh); nguồn `2026 Japan` cũ có 3 file mới | `Client Shoots` có trong danh sách, hàng ghi `Not Syncing`, 0 ảnh được index; `2026 Japan` giữ hàng cũ, 3 file mới không vào; chạm `Not Syncing` → `gateSync`; Photos Library vẫn index ảnh mới chụp; mua → `Client Shoots` index trong ≤ 5 s không phải thêm lại | ⚠️ chưa có — `SourceSyncGateTests` + ảnh `PH_Unlock` `gateSync` |
| AC-27 | export Video Studio 2 phút đang chạy; một phiên Editor mở từ ngày 7 | tuần hết lúc export ở 40 % và trong phiên Editor | export chạy xong và file được lưu; phiên Editor đó Save được; phiên Editor mở sau giờ hết → `gateSave` | ⚠️ chưa có — `PurchaseGateTests.startGateNotEndGate` |
| AC-28 | cài mới, giá đã tải | đi qua Onboarding | dòng `Free for 7 days. Then $9.99 once to keep saving, backing up and syncing — browsing and editing stay free.` với giá từ sản phẩm; mất mạng → `… Then a one-time purchase …`; không màn mua nào tự bật lên | ⚠️ chưa có — ảnh Onboarding iPhone + test chuỗi |
| AC-29 | tuần còn 1 ngày; rồi đã hết | mở app hai lần mỗi giai đoạn | còn 1 ngày → banner `Your free week ends tomorrow.` đúng một lần; lần mở đầu sau khi hết → màn mua `offer` đúng một lần; sau đó không nhắc nữa (chỉ chỗ chặn) | ⚠️ chưa có — `TrialReminderTests` |

**Chưa chứng minh được:** cả 29 — spec chưa code. Máy thật / TestFlight: AC-7 (nửa máy thật), AC-11, AC-13 (cài lại
thật). Phụ thuộc câu còn treo (intent câu 1–8): AC-14, AC-15, AC-25 đổi theo nếu người dùng chọn khác mặc định.
