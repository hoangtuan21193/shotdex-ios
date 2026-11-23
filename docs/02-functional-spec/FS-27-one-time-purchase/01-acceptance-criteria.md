# FS-27.01 — Tiêu chí nghiệm thu: mua một lần

`FS-27.01` · phần tiếp của [README](README.md) · cập nhật 2026-11-23

**Một câu:** 20 AC đúng với **cả ba phương án khoá** (§3 README). "Hành động trả phí" trong bảng = một hàng bất kỳ của
bảng hành động trả phí theo phương án được chọn; ví dụ dùng Save trong Editor (có ở A và C; ở B thay bằng Mask).

Môi trường thử: `ShotDex.storekit` (sản phẩm `ShotDex Unlock` $39.99, `14-Day Trial` $0) và phiên StoreKitTest trong
unit test; không chạm App Store thật. Giá $39.99 là giá thử, không phải giá đã chốt.

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | storefront Mỹ, chưa mua | mở `Unlock ShotDex` | nút `Unlock for $39.99` lấy giá từ sản phẩm (đổi giá trong cấu hình thành $29.99 → nút đổi theo, không sửa code) | ⚠️ chưa có — `PurchaseStoreTests.priceComesFromTheProduct` |
| AC-2 | chưa mua, trong Editor có 1 chỉnh sửa | chạm Save → màn mua → mua thành công | màn mua đóng, ảnh được lưu **không cần chạm Save lần nữa**, quyền mua = đã mua | ⚠️ chưa có — `PurchaseGateTests.purchaseResumesTheAction` + ảnh `PH_Unlock` state `gate` |
| AC-3 | chưa mua | bắt đầu mua rồi huỷ ở bảng App Store | màn mua giữ nguyên, không alert lỗi, chưa mua | ⚠️ chưa có — `PurchaseStoreTests.cancelIsSilent` |
| AC-4 | tài khoản con, Ask to Buy bật | mua | màn hiện `Waiting for Approval`; phụ huynh duyệt khi app đang mở → mở khoá trong ≤ 2 s không cần thao tác; duyệt khi app đóng → mở khoá ở lần mở sau | ⚠️ chưa có — `PurchaseStoreTests.askToBuyApprovedLater` |
| AC-5 | mua lỗi mạng (phiên test đặt lỗi) | mua | `Couldn't complete the purchase. Check your connection and try again.` + `Try Again`; chưa mua | ⚠️ chưa có — `PurchaseStoreTests.failureShowsRetry` |
| AC-6 | Apple Account đã mua, cài mới app | chạm Restore Purchases | đã mua; Apple Account chưa mua → `No purchases to restore for this Apple Account.` | ⚠️ chưa có — `PurchaseStoreTests.restore` (hai ca) |
| AC-7 | đã mua, bật chế độ máy bay | khởi động lại app, chạm hành động trả phí | chạy luôn, không màn mua, không chờ mạng | ⚠️ chưa có — `PurchaseStoreTests.offlineEntitlementFromSignedTransaction` + máy thật |
| AC-8 | đã mua, Editor đang mở 2 chỉnh sửa chưa lưu | giao dịch bị hoàn tiền (phiên test refund) rồi chạm Save | lần lưu này **vẫn lưu**; lần mở Editor kế tiếp → màn mua; banner một lần `ShotDex Unlock was refunded.`; không ảnh/bản sửa/project nào bị xoá hay ẩn | ⚠️ chưa có — `PurchaseGateTests.revocationLocksNextStartOnly` |
| AC-9 | giao dịch có chữ ký không xác minh được | mở app | coi như chưa mua; không crash | ⚠️ chưa có — `PurchaseStoreTests.unverifiedIsNotEntitled` |
| AC-10 | Family Sharing bật trong cấu hình; người trong nhóm đã mua | thành viên mở app | đã mua (loại "chia sẻ gia đình"); người mua rời nhóm → thu hồi như AC-8. Family Sharing tắt → thành viên chưa mua | ⚠️ chưa có — `PurchaseStoreTests.familyShared` (bật/tắt) |
| AC-11 | mua trên iPhone với Apple Account X | mở ShotDex Mac (bản Mac App Store/sandbox) cùng X | Mac mở khoá không cần mua lại, chạm Restore không cần | ⚠️ chưa có — StoreKit config trên scheme `ShotDexMac` + máy thật/TestFlight |
| AC-12 | A hoặc B, Start Free Trial lúc 2026-12-01 09:00 | giờ máy 2026-12-15 08:59 / 09:01; rồi vặn giờ máy lùi về 12-10 | còn 1 phút → đủ quyền; 09:01 → hết dùng thử, màn mua; vặn lùi → vẫn hết | ⚠️ chưa có — `TrialClockTests` (giờ giả) |
| AC-13 | đã dùng thử ở máy khác cùng Apple Account | cài app, mở màn mua | không có `Start Free Trial`; hàng Settings `Not Unlocked` nếu đã hết hạn | ⚠️ chưa có — `TrialClockTests.trialFollowsTheAccount` |
| AC-14 | bảng hành động trả phí của phương án đã chọn, chưa mua | gọi chỗ chặn cho từng hàng, trên iPhone, iPad, Duo, Mac | mỗi hàng đều mở màn mua; đã mua → không hàng nào chặn; bốn thiết bị cùng một tập hàng (duyệt bảng, không liệt kê tay) | ⚠️ chưa có — `PurchaseGateTests.everyPaidActionIsGated` |
| AC-15 | chưa mua, dùng thử đã hết | xem ảnh, Search, lọc, chia sẻ ảnh gốc, xoá, mở bản sửa/project đã lưu, Restore | không cái nào mở màn mua | ⚠️ chưa có — `PurchaseGateTests.neverGated` |
| AC-16 | Screen Time chặn mua trong app | mở màn mua | nút mua mờ, `Purchases are turned off on this device.`; Restore Purchases vẫn bấm được | ⚠️ chưa có — `PurchaseStoreTests.paymentsDisabled` + ảnh |
| AC-17 | máy chưa từng tải được sản phẩm, mất mạng | mở màn mua | nút mua mờ, `Can't reach the App Store. Check your connection.`; có mạng lại → giá hiện trong ≤ 3 s không cần mở lại | ⚠️ chưa có — `PurchaseStoreTests.noProductsOffline` |
| AC-18 | dùng thử ngày 5 / đã mua / chưa mua | mở Settings | hàng `ShotDex Unlock` lần lượt `Free Trial · 9 Days Left` · `Unlocked` · `Not Unlocked`; VoiceOver đọc cả nhãn lẫn giá trị | ⚠️ chưa có — ảnh iPhone 26.5 sáng/tối |
| AC-19 | màn mua, Dynamic Type AX5 | mở | không chữ nào bị cắt, nút chính vẫn thấy được khi cuộn; nhãn khoá đọc `Requires ShotDex Unlock` | ⚠️ chưa có — ảnh + dump ui-drive |
| AC-20 | `ShotDex.storekit` trong repo | chạy unit test FS-27 với mạng tắt | mọi test pass, không yêu cầu đăng nhập App Store; privacy manifest không có mục mới | ⚠️ chưa có — `/test Purchase` + `privacy-manifest` agent |

**Chưa chứng minh được:** cả 20 — spec chưa code. Máy thật / TestFlight: AC-7 (nửa máy thật), AC-11.
