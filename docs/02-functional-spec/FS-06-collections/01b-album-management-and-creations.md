# FS-06.01b — Album Detail, quản lý album và Creations

`FS-06.01b` · `Features/Albums/AlbumDetailScreen.swift` · `CreationsScreen` · `Features/Shared/PhotoDragItem.swift`
· bảng `creations` · cập nhật 2026-10-03

**Một câu:** mở một album ra thì làm được gì, và ShotDex **mở lại được thứ chính nó đã làm ra**.

Bố cục tab: [FS-06.01](01-tabs-tokens-and-album-management.md).

## 1. Quy tắc

- Album Detail dùng **chung lưới** với Library (nhưng neo đỉnh).
- **Con trỏ phân trang tách khỏi số ảnh đang hiện** — danh sách của hệ thống là một bản chụp bất biến.
- Thả ảnh lên album chỉ **thêm vào**, không bao giờ di chuyển hay xoá.
- Công thức của Creations lưu thành **một chuỗi JSON phẳng**, không lồng kiểu dữ liệu.

## 2. Album Detail

- Lưới phân trang **120 ảnh mỗi trang**; trang kế nạp khi ô gần cuối hiện ra.
- Pinch đổi mật độ 1…8 (nhớ chung với Library); lưới phẳng, ngày hiện dưới tên album ở thanh trên.
- Chế độ chọn đầy đủ như Library; menu giữ-lâu có thêm **Remove from Album**.
- **Con trỏ phân trang** giữ riêng, nên sau khi xoá ảnh thì trang kế **bỏ qua** những ảnh đã mất thay vì
  nối lại trùng.
- Có biểu ngữ quyền giới hạn + nút Manage khi quyền ảnh bị giới hạn (dùng chung với Library).

## 3. Sắp xếp trong Album Detail

`Sort By ▸` trong menu Filter dùng chung với Library ([FS-06.09](09-album-filter-menu.md)):
**Album Order · Newest First · Oldest First**.

- **Album Order = không sắp gì cả** — đó là cách thư viện trả về thứ tự riêng của album (thứ tự thêm vào,
  hoặc thứ tự người dùng tự kéo trong Photos).
- **Smart album không có Album Order**: nó là một truy vấn, không có thứ tự riêng nào để quay về. Mặc định
  của smart album là Newest First, của album người dùng là Album Order.
- **Nhớ theo từng album**, không phải một thiết lập chung: album chuyến đi đọc theo thứ tự nó xảy ra, album
  hình nền đọc theo thứ tự thêm vào — một công tắc chung thì cứ đổi album là phải chọn lại.
- Đổi thứ tự phải **báo cho lưới bằng một số hiệu mới**: sắp lại giữ nguyên số ảnh lẫn tập ảnh nên không
  còn tín hiệu nào khác nói cho lưới biết danh sách đã khác.
- Ở **Album Order thì lưới bỏ tiêu đề ngày** — chia theo ngày sẽ cắt vụn đúng cái trình tự người dùng tự xếp.

## 4. Quản lý album

- Giữ một tile album của người dùng → menu **Rename · Delete Album**. Album hệ thống không có menu vì hệ
  thống từ chối cả hai.
- Đổi tên và tạo mới dùng chung **một** hộp thoại có ô nhập.
- Xoá có hộp xác nhận nói rõ hậu quả: *"The photos stay in your library."*
- **Chưa có**: kéo sắp xếp thứ tự album, và chọn ảnh bìa (hệ thống không cho đọc ảnh bìa của album).

## 5. Creations

Một hàng trong Utilities: **Collages**, kèm số lượng. **Luôn hiện kể cả khi rỗng** — nó cũng là chỗ *bắt đầu*
một cái mới.

- Tên là "Collages", không phải "Creations": cái tên chung không nói trong đó có gì.
- Hàng mở một màn danh sách: nút `+` trên thanh trên và nút **New Collage** ở màn rỗng → ô chọn ảnh → mở thẳng
  công cụ với ảnh vừa chọn.
- Mỗi dòng: ảnh bìa của bản đã xuất · **ngày sửa gần nhất làm tiêu đề** (không lặp chữ "Collage" ở mọi dòng
  của một danh sách vốn đã chỉ một loại) · số ảnh nguồn ở dòng phụ. Chạm mở lại công cụ Collage; giữ để gỡ khỏi
  danh sách. Xoá dòng không bao giờ đụng ảnh trong thư viện.
- **Không có Video Projects** (2026-12-27, [intent](../../_intents/2026-12-26-library-focus.md)): app không dựng video,
  nên iPhone, iPad và Duo không còn lối nào vào Video Studio hay Quick Video — không ở Utilities, sidebar, menu bar,
  menu chọn ảnh, album, ảnh server hay trình xem. Không có hàng thay thế. Project video đã lưu, cả nháp, bị xoá khi app mở
  lần đầu sau khi cập nhật (migration `v71-dropVideoCreations`); video đã xuất ở Photos còn nguyên.
  Bản chép nhạc nền người dùng từng thêm vào hai công cụ đó còn nguyên trên máy (`Application Support/ImportedMusic`), không màn nào mở; chỉ cache phân tích âm thanh bị xoá. Cửa sổ iPad lưu ở hàng Video Projects
  mở lại ở màn đầu của tab: All Photos, hoặc trang Utilities.

## 6. Bảng riêng cho Creations

Mỗi dòng giữ: id · loại · id ảnh đã xuất (rỗng khi người dùng xoá ảnh đó) · ngày tạo · ngày sửa · **ngày xuất**
· **công thức dạng
JSON**; có chỉ mục theo ngày sửa.

Bảng riêng vì hai lý do:

1. Lượt index ghi đè cả dòng metadata của ảnh nên cột lạ bị xoá trắng mỗi lần index
   ([BD-02](../../01-basic-design/BD-02-database-design.md)).
2. Dữ liệu này khoá theo **sản phẩm**, không theo ảnh — một collage lấy 4 ảnh và đẻ ra ảnh thứ 5, không
   dòng nào trong 5 dòng đó là nhà của nó.

- Công thức lưu thành **chuỗi JSON phẳng**: nếu để thư viện database tự lồng, nó sẽ đưa cả **dòng database**
  cho kiểu lồng bên trong, khiến bộ giải mã đi tìm tên cột và cho ra một công thức rỗng — smart album đã
  dính đúng bẫy này.
- **Mở lại**: màn collage nhận một sản phẩm đã lưu và dùng **công thức đó** thay cho công
  thức dựng từ danh sách ảnh.
- Ảnh nguồn **lấy lại theo id** chứ không lưu (ảnh của hệ thống không lưu được). Thiếu một ảnh thì báo thẳng
  *"Some of the photos this was made from are no longer in your library."* chứ không mở ra một collage
  thiếu ô.
- Xuất lại **cập nhật đúng dòng cũ**, không đẻ dòng thứ hai.

## 7. Kéo thả ảnh

Mỗi ảnh được gói **hai cách** khi kéo:

1. **File gốc** đúng định dạng của nó (cho phép tải bản trên iCloud) để thả sang app khác — ảnh kéo ra phải
   là *ảnh*, EXIF và tất cả, không phải một bản thu nhỏ.
2. **Id nội bộ** dưới một định dạng riêng của app, **chỉ dùng trong tiến trình này**, để thả trong app —
   thả 40 ảnh vào một album không được xuất 40 file trước.

- **Định dạng riêng chứ không phải định dạng công khai**: id nội bộ vô nghĩa ngoài máy này, nên không chào
  nó cho app khác.
- **Kéo chỉ chạy trong chế độ chọn, và chỉ từ ô đã chọn.** Ngoài chế độ chọn, chạm-giữ là cử chỉ *vào* chế
  độ chọn — một cú chạm không mang được hai nghĩa. Trong chế độ chọn hai cử chỉ chia nhau sạch: quét chọn
  cần **di chuyển**, nên ngón nằm yên đủ lâu cho hệ thống nhấc lên là rõ ràng muốn kéo.
- Kéo là **cả lựa chọn**, không phải ô dưới ngón — chọn ảnh rồi kéo đi đâu đó là **một** ý nghĩ.
- **Thả lên tile album** chỉ **thêm vào**. Album không cho thêm (smart album, album chia sẻ) thì **không
  sáng viền** — sáng lên rồi từ chối là nói dối.

## 8. Tiêu chí nghiệm thu

Chỉ phủ §5 (Creations); các phần khác **chưa viết**, xem [README — Việc còn nợ](../../README.md#6-việc-còn-nợ).

| # | Khi có | Khi làm | Thì | Chứng minh |
|---|---|---|---|---|
| AC-1 | iPhone, iPad, Duo | mở Utilities, sidebar, menu bar, menu chọn ảnh, ⋯ của album, ảnh server, trình xem một video | không có Video Projects, Create Video, Make Video, New Video Project, Video Studio hay nút Edit của video; Trim và Compress Videos còn đó | `CommandCatalogTests`, `ServerEditMenuTests`, `ShellLayoutTests` + ảnh: iPhone 17 (Utilities, menu chọn ảnh, ⋯ smart album, ảnh server, trình xem video), iPad 13 ngang (Utilities, sidebar, menu chọn ảnh, menu bar File/Go/Window), Duo ngoài (Utilities, menu chọn ảnh), 2026-12-27; Duo trong và iOS trước 26: chưa |
| AC-2 | database cũ có cả collage và project video | mở app | mọi project video, cả nháp, bị xoá; collage và mọi bảng khác giữ nguyên từng byte; video đã xuất ở Photos còn nguyên | `RetiredVideosMigrationTests` + database thật: iPhone 17 (29 project video, 1 collage → 1 collage), iPad 13 (9 → 0), so từng dòng mọi bảng trước và sau (2026-12-27) |
| AC-3 | cửa sổ iPad lưu ở hàng Video Projects | mở lại app | về All Photos, hoặc trang Utilities nếu tab là Utilities | `ShellLayoutTests.aWindowSavedOnVideoProjectsFallsBack`; mở lại thật từ một bản cũ: chưa |
