# FS-05 — Markup

`FS-05` · tier D · `Features/Markup/` · `ShotDexKit` (render lớp) · `ShotDexMac/Markup/` · cập nhật 2026-12-26

**Một câu:** đặt chữ, hình, ảnh, kính lúp, nét vẽ và chữ ký lên một tấm ảnh rồi lưu ra ảnh mới — và **token
EXIF** là lý do công cụ này thuộc về **app này** chứ không phải một app markup bất kỳ.

## Các phần

| # | Phần | Trả lời |
|---|---|---|
| 01 | [Loại lớp, vẽ tay và panel](01-layers-and-draw.md) | lớp nào có, vẽ tay ra sao, panel trên từng máy |
| 02 | [Chữ, token và kiểu](02-text-tokens-and-styling.md) | token EXIF, gõ trên ảnh, font, màu |
| 03 | [Cử chỉ, render và preset](03-canvas-gestures-and-render.md) | khung chọn, kéo, xoay, thứ tự render, Save as Preset |
| 04 | [Watermark lúc xuất](04-watermark-on-export.md) | đóng preset lên Resize, Share, Export |
| 05 | [Mở và lưu](05-open-and-save.md) | lối vào, Save as Copy, Save Changes, RAW, Live Photo, thư mục, server |

## Người dùng cần gì

- Ghi chú lên ảnh (mũi tên, khoanh tròn, chữ) để gửi cho người khác.
- Đóng tên hoặc logo lên ảnh, dùng lại được cho ảnh sau.
- Không phải mở một trình sửa ảnh, và không lo mất ảnh gốc.

## Phạm vi

| Có | iPhone · iPad · Duo | Mac |
|---|---|---|
| Chữ có token | ✓ | ✓ |
| Hình: chữ nhật, elip, bong bóng, mũi tên, đường thẳng | ✓ | ✓ |
| Ảnh · kính lúp | ✓ | ✓ |
| Vẽ tay (Pen, Marker…) · chữ ký (Sign) | ✓ | — |
| Presets · Save as Preset | ✓ | — |
| Save as Copy · Save Changes | ✓ | ✓ |

**Cố ý không có:** chỉnh màu, cắt, xoay ảnh, mask, xoá vết; markup nhiều ảnh một lúc (dùng watermark lúc
xuất); markup video. Trên Mac thứ chưa có thì **không có nút**, không phải nút mờ.

## Trạng thái màn hình

| Trạng thái | iPhone | iPad | Duo trong | Duo ngoài | Mac |
|---|---|---|---|---|---|
| Chưa có lớp | `PH_Markup` | `IP_Markup` | `DI_Markup` | `DC_Markup` | `MAC_Markup` |
| Chọn lớp chữ | `PH_MarkupText` | `IP_MarkupText`, `IPP_Markup` | `DI_MarkupText`, `DIP_Markup` | `DC_MarkupText` | `MAC_MarkupText` |
| Menu của lớp | `PH_MarkupLayerMenu` | — | — | — | — |
| Vẽ tay | `PH_MarkupDraw` | `IP_MarkupDraw` | `DI_MarkupDraw` | `DC_MarkupDraw` | — |
| Lưu | `PH_MarkupSave` | `IP_MarkupSave` | `DI_MarkupSave` | `DC_MarkupSave` | `MAC_MarkupSave` |

Markup luôn tối (tier D), không có bản sáng.

## Quy tắc

- **Công thức giữ mẫu chữ, pixel nhận giá trị thật.** Có **một** chỗ thay token, mọi đường render đi qua nó;
  công thức gắn vào ảnh vẫn là `{camera}`.
- **Markup chỉ sửa lớp.** Ảnh đã có bản cắt, xoay hay chỉnh trước đó thì phần đó giữ nguyên khi lưu.
- **Một bộ toán hình học, ba nơi dùng**: renderer, bản vẽ sống trên ảnh, và test. Lệch một chút thì chữ
  **nhảy** đúng lúc bỏ chọn.
- **Vị trí theo tỉ lệ ảnh sau khi cắt, kích thước theo phần trăm cạnh ngắn**, nên lớp hiện y hệt ở bản xem
  trước và ở bản xuất đầy đủ.
- **Một nút cam mỗi màn**: Save. Khung chọn trên ảnh màu trắng.
- Font và màu vừa dùng là **trạng thái của công cụ**: lớp mới thừa hưởng, không ghi vào ảnh.

## Dữ liệu

- Một kiểu dữ liệu lớp kèm nhãn loại. Hình dùng bề ngang cộng tỉ lệ cao trên rộng; bề rộng tối đa của khối chữ
  tính theo cạnh ảnh mà dòng chữ chạy dọc theo: chiều ngang, hoặc chiều cao khi lớp nghiêng 45–135°.
- Nét vẽ lưu dạng **vector** kèm kích thước khung lúc vẽ: mở lại vẽ tiếp được, xuất vẫn sắc.
- Khối markup bỏ hẳn khi rỗng, chỉ ghi phần khác mặc định. Đọc từng lớp một: lớp hỏng không kéo theo lớp khác.

## Tiêu chí nghiệm thu

| Phần | Mã | Ở đâu |
|---|---|---|
| Loại lớp, vẽ tay, panel | AC-26–AC-49 | [01 §7](01-layers-and-draw.md#7-tiêu-chí-nghiệm-thu) |
| Chữ và token | AC-50–AC-56 | [02 §7](02-text-tokens-and-styling.md#7-tiêu-chí-nghiệm-thu) |
| Cử chỉ và preset | AC-60–AC-68 | [03 §8](03-canvas-gestures-and-render.md#8-tiêu-chí-nghiệm-thu) |
| Watermark lúc xuất | AC-1–AC-21 | [04](04-watermark-on-export.md) |
| Mở và lưu | AC-70–AC-96 | [05 §9](05-open-and-save.md#9-tiêu-chí-nghiệm-thu) |

## Rủi ro

| Rủi ro | Cách giữ |
|---|---|
| Người dùng tưởng Save ghi đè ảnh gốc | Save as Copy là nút chính; dòng giải thích dưới mỗi nút |
| Bản sửa cũ mất khi thêm chữ | test mở ảnh đã cắt, thêm chữ, kiểm khung cắt còn nguyên |
| Nét vẽ phủ cả ảnh 48MP tốn bộ nhớ | raster theo dải, trần 400MB (AC-38) |
