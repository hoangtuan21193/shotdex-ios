# Intent: Màn hình ngoài — ảnh lớn trên màn ngoài, iPad làm bàn điều khiển

| Trường | Giá trị |
|---|---|
| Tác giả | Hoang Tuan (người dùng) · Claude soạn (loop row 28, cập nhật row 28b) |
| Ngày | 2026-11-23 · trả lời của người dùng 2026-11-26 |
| Trạng thái | **chốt một phần 2026-11-26** — câu 3, 4, 5 đã trả lời; câu 1 (theo zoom) và câu 2 (không mở ảnh) chờ mockup trên canvas (INTENTS_LOOP row 30c) |
| Tiến độ | **spec + design, chưa code** (2026-11-26, row 28b) — spec [FS-26](../02-functional-spec/FS-26-external-display.md), 20 AC; board iPad `IP_ExternalDisplay`, `IP_ExternalScreen` (thêm content `videoStudio`), iPhone `PH_ExternalDisplay`, Duo `DI_ExternalDisplay` (chưa publish); code chờ câu 1–2 (row 30c) |
| Nguồn | phản hồi người dùng — mục 11 của [user-wishes-research](2026-09-30-user-wishes-research.md) (2026-09-30); người dùng đưa vào phạm vi 2026-11-22 ([INTENTS_LOOP](../_plans/INTENTS_LOOP.md)) |
| Spec sinh ra từ đây | [FS-26 Màn hình ngoài](../02-functional-spec/FS-26-external-display.md) |

## Problem — vấn đề

Người chụp cắm iPad (hoặc iPhone USB-C) vào màn hình 27" hay TV để duyệt ảnh với khách, chọn ảnh cùng người mẫu, chấm
màu trên màn lớn. Hôm nay ShotDex **không dùng được màn ngoài cho việc đó**:

- App chỉ có một cửa sổ (`App/ShotDexApp.swift:49`, một `WindowGroup`), không có scene riêng cho màn ngoài. Không bật
  Stage Manager thì màn ngoài chỉ **mirror** iPad: khung 4:3 có viền đen hai bên trên màn 16:9, kèm toolbar, inspector,
  thanh trạng thái, và mọi thứ người dùng chạm vào — khách thấy cả lưới ảnh riêng tư khi người chụp tìm ảnh tiếp.
- Bật Stage Manager màn rộng thì màn ngoài là một bàn làm việc thứ hai: kéo được cửa sổ ShotDex sang đó, nhưng khi ấy
  điều khiển cũng nằm trên màn ngoài — iPad không còn là bàn điều khiển.
- Slideshow có sẵn (`Features/Library/SlideshowScreen.swift`, [FS-02.04 §7](../02-functional-spec/FS-02-photo-detail/04-actions-and-extras.md))
  nhưng chỉ chiếu lên chính iPad. Nút AirPlay chỉ có trong điều khiển video ([FS-02.02](../02-functional-spec/FS-02-photo-detail/02-video-playback.md)).
- Lightroom cho iPad cũng chưa có; yêu cầu trên diễn đàn Adobe từ 11/2022 vẫn mở
  ([Adobe idea](https://community.adobe.com/t5/lightroom-ecosystem-cloud-based-ideas/p-external-display-support-on-ipad/idc-p/14731862)).

Ai bị ảnh hưởng: người chụp làm việc với khách, người chấm màu muốn màn lớn hơn 13". Mức độ: không có đường vòng nào
sạch — mirror thì lộ giao diện và lưới, Stage Manager thì mất bàn điều khiển.

## Proposed outcome — kết quả mong muốn

- Cắm cáp (hoặc AirPlay Screen Mirroring tới Apple TV): **màn ngoài chỉ có ảnh**, tràn khung trên nền đen; iPad giữ
  nguyên giao diện làm việc. Không chrome, không lưới, không thanh trạng thái trên màn ngoài.
- Ảnh trên màn ngoài **đi theo việc đang làm trên iPad**: ảnh đang xem trong Viewer, bản đang sửa trong Editor, hai ảnh
  A/B trong Compare, slideshow đang chạy, khung preview của Video Studio.
- Slideshow: chạy trên màn ngoài, iPad thành bàn người trình chiếu — ảnh hiện tại, ảnh kế tiếp, nút điều khiển.
- Có một nút **làm đen màn ngoài** ngay lập tức (đi tìm ảnh tiếp mà khách không thấy gì).
- Rút cáp: không mất gì, không có gì nhảy lung tung trên iPad; slideshow tạm dừng.
- Bật Stage Manager màn rộng: ShotDex cư xử như mọi cửa sổ khác — kéo sang màn ngoài thì bố cục theo bề rộng cửa sổ
  ([FS-21 01b §1](../02-functional-spec/FS-21-ipad-mac-style/01b-windows-and-access.md)).

## Affected users and systems — phạm vi ảnh hưởng

- **Màn hình**: Viewer, Editor, Compare (màn A/B), Slideshow, **Video Studio** (khung preview, người dùng 2026-11-26); menu ⋯ / toolbar của Viewer thêm nút màn ngoài.
- **Thiết bị**: iPad (chính), iPhone USB-C và Duo cắm cáp — người dùng 2026-09-30 chốt *"cùng một scene external
  display cho mọi máy"*; luật "phone có mọi chức năng iPad". Không áp cho Mac (Mac có nhiều màn hình thật).
- **Tầng code**: `App/` (scene thứ hai, cấu hình scene trong Info.plist), `Features/` (Viewer, Editor, Compare,
  Slideshow phát trạng thái "đang chiếu gì"), ShotDexKit (render bản sửa ở cỡ màn ngoài). Không đụng Domain/Data.
- **Dữ liệu đã lưu**: không. Hai lựa chọn hiển thị (Show Info, Match iPad Zoom) lưu trong Settings như các tuỳ chọn khác.

## Constraints — ràng buộc

- **Không rời máy**: không gửi ảnh qua mạng ngoài đường hình của hệ thống (cáp, AirPlay của Apple). Không server.
- **Không thêm dependency.** UIKit/SwiftUI scene, AVFoundation, Core Image là đủ.
- **Deployment target iOS 17**; nhánh iOS 26 và trước 26 cùng làm được (scene màn ngoài có từ iOS 16).
- **Bộ nhớ**: màn 4K = 3840×2160; một ảnh giải mã ở cỡ đó ~33 MB. Không giải mã ảnh gốc 60 MP chỉ để chiếu.
- **Không bao giờ chiếu bản xem trước như bản cuối** khi bản gốc iCloud còn đang tải (bài học Optimize Storage).
- **Không thêm cửa sổ** (luật ít cửa sổ Mac và iPad, người dùng 2026-11-23): màn ngoài là scene trình chiếu, không
  phải "New Window" — người dùng không mở, không đóng nó.
- Band editor đã chốt theo board FS-03.17 (người dùng 2026-11-22/23, không `⋯`): không nhét thêm nút vào band.

## Quyết định của người dùng (2026-11-26) — không hỏi lại

| Câu | Trả lời |
|---|---|
| 3. Ảnh trong Hidden có chiếu không? | **Không bao giờ** — đang xem Hidden (và Recently Deleted) thì màn ngoài đen |
| 4. Video Studio chiếu preview ra màn ngoài? | **Có, ngay đợt này** — khung preview tại playhead, fit trên nền đen, không timeline/tay nắm/khung chọn |
| 5. Editor có nút màn ngoài riêng? | **Không** — Editor (và Video Studio) tự chiếu theo; phím `B` làm đen; không thêm nút vào band |

## Open questions — câu hỏi còn treo

Spec viết theo mặc định và đánh dấu `⚠️ CẦN QUYẾT`. Người dùng 2026-11-26: hai câu này chưa hình dung được → vẽ mockup
các phương án trên canvas rồi hỏi lại (INTENTS_LOOP row 30c).

1. **Màn ngoài có theo zoom/kéo của iPad không?** Mặc định: **có** (Match iPad Zoom bật sẵn) — chỉ cho khách xem
   chi tiết mắt, nét. Tắt thì màn ngoài luôn hiện cả ảnh. (Tên mục trên iPhone/Duo cũng theo câu này: board phone ghi
   `Match Zoom`.)
2. **Đang ở lưới (không mở ảnh nào) thì màn ngoài hiện gì?** Mặc định: **giữ ảnh vừa xem cuối**; chưa xem ảnh nào thì
   đen. Phương án khác: luôn đen khi rời Viewer.
6. **"Mirror iPad" khi màn ngoài đang dành cho ảnh**: cần spike xem app trả màn ngoài lại cho hệ thống mirror được
   không. Claude tự làm spike lúc code, không cần người dùng trả lời.

---

_Code khi câu 1–2 có trả lời (row 30c), theo [FS-26](../02-functional-spec/FS-26-external-display.md)._
