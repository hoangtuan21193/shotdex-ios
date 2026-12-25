# Intent: Thư viện widget trong Utilities — tạo, lưu và đặt nhiều widget khác loại

| Trường | Giá trị |
|---|---|
| Tác giả | Hoang Tuan (lời người dùng), Claude soạn |
| Ngày | 2026-12-25 |
| Trạng thái | accepted (người dùng 2026-12-25: "ok đồng ý, commit rồi làm luôn đi") |
| Tiến độ | **gần xong** (2026-12-25) — 11/11 AC xanh trên simulator; còn màn trong Duo chưa nhìn và chưa thử máy thật |
| Nguồn | người dùng 2026-12-25: "tạo và lưu nhiều widget như kiểu Widgy… một widget calendar và một widget player nhạc… set được 2 widget đó lên màn hình một lúc… bỏ lối vào trong setting luôn. Mỗi widget có một setting riêng" |
| Spec sinh ra từ đây | [FS-08.04 §2, §2b](../02-functional-spec/FS-08-settings/04-photo-widget-designs.md), [EX-02 §3](../03-extensions-and-integrations/EX-02-widget.md), [FS-08.05 AC-69–AC-79](../02-functional-spec/FS-08-settings/05-acceptance-criteria.md) |

## Problem — vấn đề

Người dùng muốn có một bộ widget của riêng mình, mỗi cái một việc (lịch, nhạc, ảnh…), và đặt nhiều cái
cùng lúc. Phần lõi đã có: mỗi *design* giữ setting riêng, bật được Time, Date, Calendar, Weather, Music,
và mỗi widget trên Home Screen mặc một design. Nhưng app không cho thấy điều đó:

1. **Không tìm thấy chỗ làm.** Lối vào duy nhất là Settings → Photo Widget. Utilities không có hàng nào.
2. **Nhìn không ra là tạo được nhiều loại.** Tên gọi là "Photo Widget" và "Design"; Add Design luôn ra
   ảnh + giờ + ngày. Muốn widget nhạc phải tự tắt giờ, ngày rồi bật Music.
3. **Danh sách chỉ có chữ**, trong app cũng như trong menu Edit Widget, nên khó nhận ra cái nào là cái nào.
4. **Setting chưa thật sự riêng.** Photo, Album, Change Photo và Dim Photo trong Edit Widget ghi ngược vào
   design, nên hai widget mặc cùng design đè nhau.
5. **Widget mới đặt luôn hiện design đầu tiên**, nên đặt hai cái thì ra hai cái giống nhau, và app không
   chỉ cách đổi.

## Proposed outcome — kết quả mong muốn

- Utilities có hàng **Widgets**, mở ra thư viện widget đã lưu, mỗi cái hiện hình thật của nó.
- Tạo mới thì mở một màn chọn **thành phần** (Photo, Time, Date, Calendar, Weather, Music), chọn một hay
  nhiều, ra widget có đúng những phần đó, rồi chỉnh tiếp.
- Mỗi widget đã lưu có setting riêng; sửa cái này không đổi cái kia.
- Đặt widget lịch và widget nhạc cạnh nhau trên cùng một màn hình, mỗi cái đúng nội dung của mình.
- App chỉ rõ các bước đặt lên Home Screen.

## Đã chốt (người dùng, 2026-12-25)

- Lưu nhiều widget khác loại kiểu Widgy. **Không phải** "chọn N ảnh thì ra N widget".
- Lối vào **chỉ ở Utilities**; bỏ hàng trong Settings. Link `shotdex://widget-settings` (widget nhạc khi
  thiếu quyền) phải dẫn sang chỗ mới.
- Mỗi widget có setting riêng.
- Bấm tạo mới thì có **một màn hình chọn các thành phần** của widget (ảnh, nhạc…), không phải menu chọn
  một loại. Thay quyết định D2 ngày 2026-12-09 ("không có gallery mẫu") ở bước tạo.

## Affected users and systems — phạm vi ảnh hưởng

- **Màn hình:** Utilities, thư viện widget, màn chỉnh widget, Settings (bớt một hàng), menu Edit Widget.
- **Thiết bị:** iPhone, iPad, Duo trong và ngoài; board `*_Utilities`, `*_WidgetSettings`, `*_Settings`.
- **Tầng code:** `Features/Utilities`, `Features/Settings/PhotoWidget*`, `App/AppNavigation`, `App/Widgets`,
  `WidgetShared`, `ShotDexWidget`.
- **Dữ liệu đã lưu:** app chưa phát hành nên không cần migration; decode vẫn phải khoan dung.

## Constraints — ràng buộc

- **iOS không cho app tự đặt widget hay chọn hộ widget nào sẽ hiện.** Người dùng thêm widget ShotDex, rồi
  giữ → Edit Widget → chọn trong thư viện. Widgy cũng theo cách này.
- **Nhạc chỉ là Apple Music.** iOS không cho đọc hay điều khiển Spotify, YouTube Music.
- Widget không đọc thư viện ảnh; trần bộ nhớ extension khoảng 30 MB.
- Không thêm dependency, không tự xin quyền. Giữ cả nhánh iOS 26 và trước đó.

## Open questions — câu hỏi còn treo

Không còn. Câu cuối đã chốt 2026-12-25: **Edit Widget chỉ còn một mục, chọn widget trong thư viện**; bỏ Photo, Album,
Change Photo và Dim Photo ở đó. Muốn cùng kiểu mà khác ảnh thì nhân bản widget trong app.

---

_Khi được duyệt: commit riêng một commit, rồi chạy `/spec` để sang giai đoạn Design._
