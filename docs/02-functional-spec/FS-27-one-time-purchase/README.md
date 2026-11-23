# FS-27 — Mua một lần (StoreKit 2)

`FS-27` · tier A (màn mua, hàng Settings) · Data: dịch vụ quyền mua (chưa có) · Domain: bảng hành động trả phí (chưa có) ·
`ShotDex.storekit` (chưa có) · `ShotDexTests/Purchase*Tests.swift` (chưa có) · cập nhật 2026-11-23

**Một câu:** một lần mua `ShotDex Unlock` mở khoá phần trả phí trên iPhone, iPad, Duo và Mac cùng Apple Account; có dùng
thử, có Restore Purchases, chạy được khi mất mạng; hoàn tiền thì khoá lại nhưng không bao giờ đụng tới việc đã làm.

Nguồn: [intent 2026-11-23-one-time-purchase](../../_intents/2026-11-23-one-time-purchase.md) (draft) · quyết định 2026-09-30
([user-wishes](../../_intents/2026-09-30-user-wishes-research.md) mục 13, chốt 3) · board iPhone `PH_Unlock` (tweak `lock`
A/B/C cho ba phương án, `state` cho từng trạng thái) · tiêu chí ở [01](01-acceptance-criteria.md).

> **Chưa chốt — người dùng trả lời trước khi code:** giá (§4), khoá cái gì (§3), Family Sharing (§4). Mọi thứ khác và
> toàn bộ AC ở [01](01-acceptance-criteria.md) đúng với cả ba phương án.

## 1. Người dùng cần gì

Người chụp thử app vài ngày trên ảnh của chính mình, thấy đáng thì trả một lần, xong — không gia hạn, không bị nhắc
mỗi tuần. Mua trên iPhone thì iPad và Mac cũng mở. Mất mạng giữa buổi chụp không làm app khoá lại. Trước khi bấm vào
một việc cần mua, họ biết nó cần mua; không bao giờ mất một bản sửa vì hết hạn dùng thử giữa chừng.

## 2. Phạm vi

**Có:** sản phẩm mua một lần + sản phẩm dùng thử giá 0 (phương án A, B); màn `Unlock ShotDex`; hàng Settings; chỗ chặn ở
hành động trả phí; Restore Purchases; Ask to Buy; hoàn tiền/thu hồi; Family Sharing (nếu bật); universal purchase Mac;
file cấu hình StoreKit và test không cần App Store thật.

**Cố ý không có:** subscription, watermark, quảng cáo, tài khoản ShotDex, server kiểm biên lai — người dùng 2026-09-30 và
luật "không rời máy". Mua trong extension — extension của ShotDex không làm việc trả phí nào (Share chỉ ghi ảnh vào
thư viện, Edit in ShotDex chỉ mở app — [EX-03](../../03-extensions-and-integrations/EX-03-share-extension.md),
[EX-05](../../03-extensions-and-integrations/EX-05-edit-action-extension.md)); chỗ chặn nằm trong app.

## 3. Khoá cái gì — ⚠️ CẦN QUYẾT (ba phương án)

**Luôn miễn phí ở mọi phương án** (luật, không phải lựa chọn): xem ảnh, tìm, lọc, chia sẻ/xuất **ảnh gốc**, xoá, mở lại
và xem những gì đã làm (bản sửa đã lưu, collage, project Video Studio), Backup những gì Backup đang chạy, Restore.

| | **A — Sắp xếp miễn phí, tạo ra cần mua** | **B — Công cụ chuyên cần mua** | **C — 25 lần lưu miễn phí** |
|---|---|---|---|
| Miễn phí | thư viện, Search, lọc, Statistics, album, smart album, Duplicates, Event Albums, nguồn thư mục/ổ/server, Backup lên NAS, widget | như A **+ editor cơ bản** (Adjust, Crop, Filters, Markup) và Resize | mọi thứ, tới lần lưu thứ 25 |
| Cần mua | lưu bản sửa từ Editor, xuất từ Video Studio, Collage, Combine (Panorama, HDR, Focus Stack), Resize, Compress Videos | RAW nâng cao, Mask, Heal, Color Mixer/Point Color, Video Studio, Combine, nguồn server + Backup NAS, **bản Mac** | lần lưu thứ 26 trở đi (bản sửa, video, collage, combine) |
| Dùng thử | 14 ngày đủ mọi thứ | 14 ngày phần Pro | không có đồng hồ — 25 lần là phần thử |
| Hợp với 09-30 | gần nhất (phác thảo của người dùng) | lệch: Mac và NAS bị khoá | lệch: "khoá xuất" là điều bị ghét nhất |
| Được | ranh giới một câu ("sắp xếp miễn phí, tạo ra cần mua"); ít chỗ chặn (6 lối vào); người chưa mua vẫn có app quản lý thư viện đầy đủ | nhiều người dùng miễn phí hơn → nhiều đánh giá; giá trị trả phí rõ cho dân chuyên | thử theo nhịp của mình, không bị đồng hồ ép; không cần sản phẩm trial |
| Mất | Backup/NAS, Event Albums — tính năng lớn — cho không; người chỉ sửa ảnh thấy chặn ngay ngày 15 | ~12 chỗ chặn, ranh giới mờ (Crop free mà Mask không?); test gấp đôi; khoá cả bản Mac là lạ với universal purchase | đếm ngược trên màn = nhắc mua liên tục; bộ đếm phải sống qua cài lại (Keychain); gần như "khoá xuất" |

Đề xuất: **A**. Bảng hành động trả phí là **một nguồn** cho iPhone, iPad, Duo, Mac (luật phone có mọi chức năng iPad).

## 4. Giá, Family Sharing, sản phẩm

- **Giá — ⚠️ CẦN QUYẾT:** $29.99 · **$39.99 (đề xuất)** · $49.99; App Store tự quy đổi theo nước. App hiện giá lấy từ
  App Store, không bao giờ viết cứng.
- **Family Sharing — ⚠️ CẦN QUYẾT:** bật (đề xuất) → tới 5 người trong nhóm gia đình được mở khoá; **bật rồi không tắt
  lại được**. Tắt → mỗi Apple Account mua riêng.
- Sản phẩm: một non-consumable `ShotDex Unlock`; với A, B thêm non-consumable giá 0 `14-Day Trial` (cách App Store cho
  app không subscription có dùng thử, Guideline 3.1.1). Một app record cho iOS và Mac (cùng bundle id) → universal purchase.

## 5. Hành vi

- **Chỗ chặn:** chạm hành động trả phí khi chưa mua → mở `Unlock ShotDex` với dòng ngữ cảnh (`Saving edits needs
  ShotDex Unlock.`); mua xong → hành động **tự chạy tiếp**, không phải chạm lại. Nút của hành động trả phí không mờ đi
  (mờ = hỏng); có ký hiệu khoá nhỏ 12pt cạnh chữ trong menu.
- **Chặn ở lúc bắt đầu, không ở lúc kết thúc:** việc đã mở (bản sửa đang dở, export đang chạy) luôn lưu được, kể cả
  khi dùng thử vừa hết hay vừa bị hoàn tiền.
- **Dùng thử:** `Start Free Trial` = mua sản phẩm giá 0; hết hạn = ngày mua gốc đã ký + 14 ngày, nên cài lại hay máy khác
  không reset. Giờ "bây giờ" là giờ lớn nhất từng thấy — vặn đồng hồ lùi không kéo dài dùng thử.
- **Mua:** thành công → mở khoá ngay; người dùng huỷ → im lặng, không báo lỗi; Ask to Buy → `Waiting for Approval`,
  được duyệt lúc nào app mở khoá lúc đó (kể cả lần mở sau); lỗi → câu nói rõ + `Try Again`.
- **Restore Purchases** trên màn mua và trong Settings; không có gì để khôi phục → `No purchases to restore for this
  Apple Account.`
- **Mất mạng:** giao dịch đã ký StoreKit giữ trên máy là đủ; app mở khoá không cần mạng. Chưa từng tải được giá → nút
  mua mờ, `Can't reach the App Store. Check your connection.`
- **Hoàn tiền, thu hồi, rời nhóm gia đình:** giao dịch bị thu hồi → khoá lại từ lần chạm kế tiếp; ảnh, bản sửa, project
  không bị xoá hay giấu; một banner một lần `ShotDex Unlock was refunded.`
- **Giao dịch không xác minh được** (chữ ký sai) → coi như chưa mua.
- **Thanh toán bị tắt** (Screen Time) → nút mua mờ, `Purchases are turned off on this device.`; Restore vẫn chạy.

## 6. Màn hình

| Màn | Nội dung |
|---|---|
| `Unlock ShotDex` (board `PH_Unlock`) | sheet; biểu tượng app 64, tiêu đề, `One purchase. No subscription.`; hai nhóm `Always Free` / `With Unlock` theo phương án; nút chính `Unlock for $39.99` (nút accent duy nhất); `Start Free Trial` (viền) nếu A/B và chưa dùng thử; `Restore Purchases`; chân `Works on iPhone, iPad and Mac with the same Apple Account.` (+ dòng Family Sharing nếu bật) |
| Settings › hàng `ShotDex Unlock` | giá trị bên phải: `Free Trial · 9 Days Left` · `Unlocked` · `Not Unlocked`; mở màn mua |
| iPad, Duo trong | cùng nội dung, form sheet 540×720 (như Add to Collection); Duo ngoài: sheet toàn màn trừ rail 84 |
| Mac | sheet 480 trên cửa sổ; Settings › General có hàng trạng thái |

⚠️ chưa có board iPad/Duo/Mac — vẽ sau khi người dùng chốt phương án (nội dung danh sách phụ thuộc §3).

## 7. Dữ liệu và ràng buộc

| Mặt | Ràng buộc |
|---|---|
| Lưu | không đụng DB; StoreKit giữ giao dịch đã ký; app nhớ "trạng thái xác minh gần nhất" chỉ để vẽ ngay lúc mở app, luôn kiểm lại. Phương án C: bộ đếm lần lưu trong Keychain (sống qua cài lại) |
| Riêng tư | chỉ nói chuyện với App Store; không analytics; nhãn riêng tư App Store và privacy manifest không đổi (không thu dữ liệu) |
| Test | `ShotDex.storekit` trong repo, gắn vào Run của scheme `ShotDex` và `ShotDexMac`; unit test dùng phiên StoreKitTest (mua, huỷ, Ask to Buy, lỗi, hoàn tiền, đổi giờ); không test nào chạm App Store thật |
| Mac | universal purchase chỉ chạy với bản bán qua Mac App Store; bản Release tự cài của chủ dự án — ⚠️ CẦN QUYẾT (intent câu 5), mặc định mở khoá bằng cờ build không ship |
| Truy cập | màn mua theo Dynamic Type tới AX5; ký hiệu khoá có nhãn VoiceOver `Requires ShotDex Unlock` |

## 8. Rủi ro đã biết

| Rủi ro | Xử lý |
|---|---|
| Bật Family Sharing là không quay lại được | hỏi người dùng trước (§4); không bật trong App Store Connect khi chưa có câu trả lời |
| App Review từ chối dùng thử giá 0 đặt sai tên | tên đúng mẫu `14-Day Trial`, mô tả nói rõ thời hạn và cái gì khoá sau đó |
| Chặn rải rác, quên một lối vào (menu, phím tắt, Shortcuts, kéo-thả) | mọi lối vào đọc cùng một bảng; test duyệt cả bảng (AC-14) |
| Giờ máy bị vặn lùi | dùng giờ lớn nhất từng thấy (AC-12) |
