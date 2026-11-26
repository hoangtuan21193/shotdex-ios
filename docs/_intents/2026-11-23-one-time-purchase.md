# Intent: Mua một lần (StoreKit 2) — người dùng trả tiền được, không subscription

| Trường | Giá trị |
|---|---|
| Tác giả | Hoang Tuan (người dùng) · Claude soạn (loop row 29, viết lại row 29b) |
| Ngày | 2026-11-23 · trả lời của người dùng 2026-11-26 |
| Trạng thái | **chốt 2026-11-26** — giá, Family Sharing, bản Mac tự cài, mô hình khoá ([INTENTS_LOOP](../_plans/INTENTS_LOOP.md) "User 2026-11-26 (row 30 batch)"); còn 8 câu nhỏ ở cuối, mỗi câu có mặc định |
| Tiến độ | **spec + design xong, chưa code** (2026-11-26, row 29b) — spec [FS-27](../02-functional-spec/FS-27-one-time-purchase/README.md), 29 AC; board `PH_Unlock` (iPhone), `IP_Unlock` (iPad), `DI_Unlock` (Duo trong), `MAC_Unlock` (Mac), chưa publish; code theo các row 29c… của INTENTS_LOOP. **29c xong** (2026-11-26): `ShotDex.storekit`, `PurchaseStore` + `StoreKitPurchaseClient` (StoreKit 2), luật quyền mua ở Domain, test; còn 29d–29i (đồng hồ dùng thử, bảng chặn, màn mua, chỗ chặn, Onboarding, Mac). **29h xong** (2026-11-26): dòng Onboarding có giá từ sản phẩm, banner một lần trước ngày cuối, màn `offer` một lần sau tuần (`TrialReminderTests`). **29i xong** (2026-11-26): Mac — hàng Settings › General, toast hoàn tiền, dòng Onboarding ở màn đầu tiên, Keychain Mac không cần entitlement mới, ghi chú universal purchase, `/verify` (bảng AC + REAL_DEVICE_CHECKS §G); còn nhắc dùng thử trên Mac (row 29k), 29e2, 29g2 và các kiểm máy thật/TestFlight. **29m** (2026-11-27): chữ trên màn đổi sang "Free Trial" ở mọi nơi (banner, dòng Onboarding, board). **29l** (2026-11-27): manifest quyền riêng tư iOS khai dữ liệu thu như bản Mac + UserDefaults 1C8F.1 |
| Nguồn | phản hồi người dùng — mục 13 của [user-wishes-research](2026-09-30-user-wishes-research.md) (2026-09-30: chọn mua đứt); người dùng đưa vào phạm vi 2026-11-22, chốt 2026-11-26 ([INTENTS_LOOP](../_plans/INTENTS_LOOP.md)) |
| Spec sinh ra từ đây | [FS-27 Mua một lần](../02-functional-spec/FS-27-one-time-purchase/README.md) |

## Problem — vấn đề

- **ShotDex chưa có cách nào để người dùng trả tiền.** Không có StoreKit trong code (tìm `import StoreKit` trong
  `ShotDex/`, `ShotDexMac/`: không ra gì), không có sản phẩm trong App Store Connect, không có file cấu hình StoreKit
  để thử. App sắp lên TestFlight/App Store mà không có doanh thu nào.
- Người dùng mảng ảnh mệt vì subscription (nghiên cứu 2026-09-30): Adobe tăng $9.99 → $14.99/tháng, CapCut ~$78 →
  $180/năm; hai điều bị ghét nhất là **khoá xuất** và **watermark**.
- Phác thảo 2026-09-30 (14 ngày, rồi khoá Editor/xuất/Video Studio) vênh với chính câu "không khoá xuất" của nó; từ đó
  app thêm nguồn thư mục/ổ/server, Backup lên NAS, Event Albums, bản Mac. Ngày 2026-11-26 người dùng chốt lại từ đầu.

Ai bị ảnh hưởng: mọi người dùng (lần đầu gặp phần trả phí), và chính dự án (không có thu nhập để duy trì).

## Proposed outcome — kết quả mong muốn

- Một lần mua **$9.99** mở khoá ShotDex **trên iPhone, iPad và Mac** cùng Apple Account. Không subscription, không
  watermark, không quảng cáo, không tài khoản ShotDex.
- **Tuần đầu miễn phí, mở hết mọi thứ**, tính từ lần đầu tài khoản đó có ShotDex — xoá app cài lại không được thêm tuần.
- Hết tuần mà chưa mua: vẫn **duyệt ảnh và xem mọi thông tin**, vẫn **sửa ảnh bằng mọi công cụ**, nhưng **không lưu**
  được (lưu bản sửa, xuất từ Video Studio, Collage, Combine, Resize, Compress), **không Backup**, **không tải** từ
  NAS/server, **thêm** được nguồn nhưng nguồn **không đồng bộ** (không index).
- Phần nào cần mua thì nói trước khi người dùng bấm vào, không bao giờ làm mất việc đang làm: bản sửa bị chặn lưu vẫn
  nằm nguyên trong Editor.
- Mua xong dùng được ngay, kể cả khi mất mạng sau đó; cài lại app hay đổi máy thì **Restore Purchases** lấy lại.
- Hoàn tiền thì khoá lại, nhưng **không bao giờ xoá hay giấu** ảnh, bản sửa, project, nguồn hay bản backup đã có.

## Quyết định của người dùng (2026-11-26) — không hỏi lại

| Câu | Trả lời |
|---|---|
| Giá | **$9.99** (một lần, App Store tự quy đổi theo nước) |
| Family Sharing | **tắt** — mỗi Apple Account mua riêng; không bật trong App Store Connect (bật rồi không tắt lại được) |
| Bản Mac tự cài (`/Applications/ShotDex.app`) | **mở khoá bằng cờ build không bao giờ ship**: chỉ có ở Debug và cấu hình `Release-Local`, không có ở cấu hình archive lên App Store |
| Chữ trên màn (2026-11-27) | **"Free Trial" ở mọi nơi**, không "free week": `Your free trial ends tomorrow.`, `7-day free trial. Then …` (row 29m) |
| Khoá cái gì | **mô hình riêng của người dùng** (không A/B/C): tuần đầu đủ hết; sau đó xem + sửa miễn phí, lưu/Backup/tải từ server/đồng bộ nguồn cần mua — bảng đầy đủ ở [FS-27 §3](../02-functional-spec/FS-27-one-time-purchase/README.md) |

## Affected users and systems — phạm vi ảnh hưởng

- **Màn hình**: màn mua mới (`Unlock ShotDex`), một hàng trong Settings, chỗ chặn ở mỗi lối lưu/Backup/tải/đồng bộ
  (bảng FS-27 §3), một dòng ở Onboarding báo Free Trial (7 ngày), Settings Mac.
- **Thiết bị**: iPhone, iPad, Duo trong/ngoài, Mac (universal purchase — bản Mac dùng chung bundle id
  `com.hoangtuan.shotdex` với bản iOS, đã kiểm trong `project.pbxproj`).
- **Tầng code**: Data (dịch vụ quyền mua bọc StoreKit 2 + đồng hồ dùng thử), Domain (bảng hành động cần mua — một nguồn
  cho mọi thiết bị), Features (màn mua, chỗ chặn), cấu hình build (cờ `SHOTDEX_OWNER_UNLOCK`, cấu hình `Release-Local`),
  extension (đọc quyền mua qua App Group nếu cần).
- **Dữ liệu đã lưu**: không đụng DB (đã chốt 2026-09-30: "việc mua lưu qua StoreKit"). Ngày thấy app lần đầu và giờ lớn
  nhất từng thấy nằm trong Keychain.

## Constraints — ràng buộc

- **Không subscription, không watermark, không quảng cáo** (người dùng 2026-09-30).
- **Không rời máy**: không server của ShotDex — StoreKit 2 tự xác minh giao dịch và `AppTransaction` đã ký trên máy.
  Không analytics. Vì vậy **không dùng DeviceCheck** (muốn đọc 2 bit của nó phải có server).
- **Không thêm dependency** — StoreKit 2 là framework hệ thống.
- **Không giữ dữ liệu người dùng làm con tin**: xem, xoá, hoàn tác bản sửa đã lưu, ảnh gốc luôn miễn phí; bản trên NAS
  không bao giờ bị xoá vì hết hạn.
- **Mac phải bán qua Mac App Store** thì universal purchase mới chạy; bản Release tự cài không mua được → cờ build.
- iOS 17 trở lên: StoreKit 2 và `AppTransaction` có đủ (từ iOS 16 / macOS 13).

## Câu hỏi còn treo (nhỏ, mỗi câu có mặc định — spec viết theo mặc định, đánh dấu `⚠️ CẦN QUYẾT`)

Chi tiết và lý do ở [FS-27 §3.3](../02-functional-spec/FS-27-one-time-purchase/README.md).

1. **Sắp xếp** (sao, cờ, yêu thích, album, smart album, từ khoá, caption, sửa ngày/vị trí, Event Albums, Show in Photos
   App) sau Free Trial (7 ngày): **miễn phí** (mặc định) hay tính là "lưu"?
2. **Xoay ảnh và cắt video ngay trong Viewer** (không mở Editor): tính là lưu bản sửa → **cần mua** (mặc định)?
3. **Chia sẻ/xuất ảnh gốc chưa sửa**: **miễn phí** (mặc định — không giữ dữ liệu làm con tin)?
4. **Mở ảnh cỡ lớn từ nguồn server** (Viewer kéo bản xem trước về cache): là "duyệt" → **miễn phí** (mặc định), hay là "tải"?
5. **Chép vào máy từ ổ cứng, thẻ nhớ/máy ảnh, Files** (Keep on This iPhone từ ổ, nhập thẻ FS-20, Import FS-10): giống
   "tải từ NAS" → **cần mua** (mặc định)?
6. **Upload to Server** (FS-15) và **Common Photos** chép/chuyển (Mac, FS-19.08): tính như Backup → **cần mua** (mặc định)?
7. **Chia sẻ index qua iCloud** (Mac index giùm iPhone/iPad): là "đồng bộ" → **cần mua** (mặc định)?
8. **Dùng thử tự chạy từ lần đầu, không bấm gì** (mặc định) — nếu App Review đòi đúng mẫu Guideline 3.1.1 (sản phẩm
   `7-Day Trial` giá 0), phương án lùi là một nút `Start Free Trial` ở Onboarding. Đồng ý phương án lùi đó?

---

_Code theo [FS-27](../02-functional-spec/FS-27-one-time-purchase/README.md), các row 29c… của INTENTS_LOOP, một nhóm AC một lượt._
