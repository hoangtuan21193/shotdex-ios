# Intent: Mua một lần (StoreKit 2) — người dùng trả tiền được, không subscription

| Trường | Giá trị |
|---|---|
| Tác giả | Hoang Tuan (người dùng) · Claude soạn (loop row 29) |
| Ngày | 2026-11-23 |
| Trạng thái | draft — chờ người dùng duyệt **và chốt giá, phần khoá, Family Sharing** (INTENTS_LOOP row 29) |
| Tiến độ | **chưa làm** (2026-11-23) — spec [FS-27](../02-functional-spec/FS-27-one-time-purchase/README.md), 20 AC; board iPhone `PH_Unlock` (chưa publish) |
| Nguồn | phản hồi người dùng — mục 13 của [user-wishes-research](2026-09-30-user-wishes-research.md) (2026-09-30: chọn mua đứt); người dùng đưa vào phạm vi 2026-11-22 ([INTENTS_LOOP](../_plans/INTENTS_LOOP.md)) |
| Spec sinh ra từ đây | [FS-27 Mua một lần](../02-functional-spec/FS-27-one-time-purchase/README.md) |

## Problem — vấn đề

- **ShotDex chưa có cách nào để người dùng trả tiền.** Không có StoreKit trong code (tìm `import StoreKit` trong
  `ShotDex/`, `ShotDexMac/`: không ra gì), không có sản phẩm trong App Store Connect, không có file cấu hình StoreKit
  để thử. App sắp lên TestFlight/App Store mà không có doanh thu nào.
- Người dùng mảng ảnh mệt vì subscription (nghiên cứu 2026-09-30): Adobe tăng $9.99 → $14.99/tháng, CapCut ~$78 →
  $180/năm; người ta sẵn lòng **mua đứt khoảng $30–60**; hai điều bị ghét nhất là **khoá xuất** và **watermark**.
- Người dùng đã chọn mua đứt một lần (2026-09-30), kèm một phác thảo: dùng đủ 14 ngày, sau đó duyệt/lọc/thống kê
  vẫn miễn phí, Editor, xuất và Video Studio cần mua. Nhưng chính intent đó cũng ghi "không khoá chức năng xuất" —
  hai câu vênh nhau, và từ đó tới nay app thêm nhiều thứ (nguồn thư mục/ổ/server, Backup lên NAS, Event Albums, bản
  Mac). Ngày 2026-11-22 người dùng nói **chưa chốt giá và chưa chốt khoá cái gì**.

Ai bị ảnh hưởng: mọi người dùng (lần đầu gặp phần trả phí), và chính dự án (không có thu nhập để duy trì).

## Proposed outcome — kết quả mong muốn

- Một lần mua mở khoá ShotDex **trên iPhone, iPad và Mac** cùng Apple Account. Không subscription, không watermark,
  không quảng cáo, không tài khoản ShotDex.
- Trước khi mua có cách dùng thử; phần nào cần mua thì **nói rõ trước khi người dùng bấm vào**, không chặn giữa chừng
  làm mất việc đang làm.
- Mua xong dùng được ngay, kể cả khi mất mạng sau đó; cài lại app hay đổi máy thì **Restore Purchases** lấy lại.
- Hoàn tiền thì khoá lại phần trả phí, nhưng **không bao giờ xoá hay giấu** ảnh, bản sửa, project người dùng đã làm.

## Affected users and systems — phạm vi ảnh hưởng

- **Màn hình**: màn mua mới (`Unlock ShotDex`), một hàng trong Settings, chỗ chặn ở mỗi hành động trả phí (tuỳ
  phương án khoá), Settings Mac.
- **Thiết bị**: iPhone, iPad, Duo trong/ngoài, Mac (universal purchase — bản Mac dùng chung bundle id
  `com.hoangtuan.shotdex` với bản iOS, đã kiểm trong `project.pbxproj`).
- **Tầng code**: Data (một dịch vụ quyền mua bọc StoreKit 2), Domain (bảng "hành động nào cần mua" — một nguồn cho mọi
  thiết bị), Features (màn mua, chỗ chặn), extension (Share, Edit action, Add Look đọc quyền mua qua App Group).
- **Dữ liệu đã lưu**: không đụng DB (đã chốt 2026-09-30: "việc mua lưu qua StoreKit, không lưu trong DB"). Một bản ghi
  quyền mua đã xác minh trong App Group cho extension.

## Constraints — ràng buộc

- **Không subscription, không watermark, không quảng cáo** (người dùng 2026-09-30).
- **Không rời máy**: không server của ShotDex, không kiểm biên lai qua server riêng — StoreKit 2 tự xác minh giao dịch
  đã ký trên máy. Không analytics.
- **Không thêm dependency** — StoreKit 2 là framework hệ thống.
- **Không giữ hay giấu dữ liệu người dùng làm con tin**: xem, chia sẻ ảnh gốc, xoá, sao lưu những gì đã có không bao
  giờ cần mua (xem câu hỏi 2 — mức chặn cụ thể là quyết định của người dùng).
- **Mac phải bán qua Mac App Store** thì universal purchase mới chạy; bản Release tự cài `/Applications/ShotDex.app`
  (memory mac-release-install) không mua được.
- iOS 17 trở lên: StoreKit 2 có đủ (từ iOS 15).

## Open questions — câu hỏi còn treo

Các câu 1–3 **chỉ người dùng trả lời được**; spec viết đủ mọi thứ không phụ thuộc chúng và đánh dấu `⚠️ CẦN QUYẾT`.

1. **Giá?** Ba mức: **$29.99** · **$39.99** · **$49.99** (App Store tự quy đổi theo từng nước). Đề xuất $39.99 — giữa
   khoảng $30–60 người dùng nói sẵn lòng trả, thấp hơn một năm Lightroom ($14.99/tháng theo nghiên cứu 2026-09-30).
2. **Khoá cái gì?** Ba phương án, chi tiết và đánh đổi ở [FS-27 §3](../02-functional-spec/FS-27-one-time-purchase/README.md):
   - **A — Miễn phí để sắp xếp, trả tiền để tạo ra** (gần phác thảo 2026-09-30): thư viện, tìm, lọc, thống kê, album,
     Duplicates, Event Albums, nguồn, Backup miễn phí; lưu bản sửa, Video Studio, Collage, Combine, Resize cần mua.
     Dùng thử đủ 14 ngày.
   - **B — Miễn phí gần hết, trả tiền cho công cụ chuyên**: thêm cả editor cơ bản vào phần miễn phí; khoá RAW nâng
     cao/mask/heal/màu, Video Studio, Combine, nguồn server + Backup NAS, bản Mac. Dùng thử 14 ngày.
   - **C — Mọi thứ miễn phí tới 25 lần lưu**, không đồng hồ dùng thử; lần thứ 26 cần mua.
3. **Family Sharing bật hay tắt?** Bật rồi thì **không tắt lại được** (luật App Store). Đề xuất: bật.
4. Dùng thử 14 ngày (A, B) bằng sản phẩm `14-Day Trial` giá 0 theo luật App Store 3.1.1 — Claude tự quyết, không
   cần người dùng trả lời trừ khi muốn bỏ dùng thử.
5. Bản Mac tự cài của chủ dự án: mở khoá bằng cờ build không ship (Claude đề xuất) hay cũng phải mua — hỏi cùng lượt
   duyệt, mặc định cờ build.

---

_Khi được duyệt: commit riêng một commit, rồi code theo [FS-27](../02-functional-spec/FS-27-one-time-purchase/README.md)._
