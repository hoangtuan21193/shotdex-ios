# FS-28.05 — Ảnh đã sửa từ trước

`FS-28.05` · `ShotDexKit/Render/` · `ShotDex/Data/Sources/PhotoEditingService.swift` · test `EarlierEditTests`, `PhotoLUTTests`,
`MarkupSaveTests` · cập nhật 2026-12-27

**Một câu:** không còn màn nào chỉnh tone, màu hay mask, nhưng ảnh từng sửa vẫn phải trông y như cũ và vẫn trả về gốc được.

## 1. Vì sao phần render ở lại

- **Ảnh trong thư mục và ổ đĩa không có ảnh thành phẩm**: chỉ có recipe trong bảng recipe và file `.xmp`. Save, Export,
  Resize và kéo ra Finder trên Mac, cùng Markup trên mọi máy, vẽ lại ảnh gốc từ recipe.
- Ảnh trong Photos có ảnh thành phẩm, nhưng Markup và Rotate vẽ lại từ recipe rồi mới lưu.
- Vì vậy **mọi tầng render, model bầu trời và độ sâu, bảng Lensfun và file `.cube` đều phải giữ**. Bỏ một thứ là
  đổi ảnh người dùng đã sửa.
- Số phiên bản của recipe vẫn là `1.0`: đổi nó thì Photos đưa lại ảnh đã sửa mà ShotDex không nhận ra.
- **Bảng Lensfun đứng yên** ở commit `bbd4332` (2026-09-24). Làm mới nó sẽ đổi ảnh đã sửa, nên không có script làm mới.
  Ghi công Lensfun trong Settings và giấy phép hai model ở lại chừng nào dữ liệu còn đi kèm app.
- Thư mục mask và độ sâu đã tính trên máy ở lại, để ảnh cũ mở ra không phải tính lại. My Looks và snapshot đã lưu
  nằm yên; không gì đọc chúng.

## 2. Recipe nằm ở đâu

- Ảnh Photos: trong **adjustment data của ảnh**, dưới định danh của ShotDex. Mỗi ảnh chỉ có một, của lần sửa gần nhất.
- Ảnh thư mục, ổ, server: trong database theo id ảnh, chép ra sidecar `.xmp` ([FS-19](../FS-19-photo-sources/README.md)).
- App khác sửa ảnh sau đó thì **không gọi lại recipe cũ**; nguồn là bản render mới nhất, không âm thầm quay về file gốc.
- Bản gốc không bao giờ bị ghi đè. Revert to Original: [FS-02.04](../FS-02-photo-detail/04-actions-and-extras.md).

## 3. Luật khi render

- Nguồn không giải mã, render hay mã hoá được thì **báo lỗi**, không tạo ảnh rỗng và không lấy bản xem trước thay.
- File ra giữ hồ sơ màu của ảnh: Display P3 hay Adobe RGB khi file nguồn ghi vậy, RAW ra Display P3, mọi hồ sơ khác ra sRGB.
  Chỗ duy nhất chọn được hồ sơ màu là hàng Color Space của sheet Export ([02 §3a](02-export-to-files.md)).
- Máy không ghi được HEIC thì lưu JPEG và báo cho người dùng.
- **Live Photo**: cùng một chuỗi xử lý lên ảnh tĩnh và đoạn chuyển động. Mask chủ thể và bầu trời giải một lần trên
  ảnh tĩnh rồi co giãn qua các khung.
- White Balance của RAW đọc bằng Kelvin quanh As Shot của file, qua bộ giải RAW; JPEG không có phần này.

## 4. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | recipe dùng từng tầng (tone, màu, curve, look, mask, ống kính, mờ hậu cảnh, xoá vết) | render | mỗi tầng vẫn đổi hình như trước | `EarlierEditTests` |
| AC-2 | ảnh Photos đã sửa màu từ trước | Markup rồi Save Changes, Rotate, Revert | look giữ nguyên qua hai bước đầu; Revert trả ảnh gốc | `MarkupSaveTests.anEarlierLookSurvivesSaveChangesRotateAndRevert` |
| AC-3 | ảnh từng sửa bằng một LUT đã nhập | render | màu của LUT đó còn nguyên | `PhotoLUTTests` |

**Chưa chứng minh được:** trên Mac, ảnh sửa bằng Lens Blur mà không có độ sâu đi kèm không được làm mờ khi xuất:
app Mac không nạp model độ sâu (2026-12-27).
