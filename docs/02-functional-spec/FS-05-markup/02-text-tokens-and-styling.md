# FS-05.02 — Chữ, token và kiểu

`FS-05.02` · `Features/Markup/` · `ShotDexKit` (thay token, đặt chữ) · cập nhật 2026-12-27

**Một câu:** token EXIF thay giá trị theo từng ảnh, gõ chữ ngay trên ảnh, và toán đặt chữ nằm ở **một** hàm.

## 1. Quy tắc

- Giá trị token lấy từ **metadata đã index** (đã qua chuẩn hoá tên máy) — **không** đọc lại EXIF.
- Cụm nào mà **mọi** token trong đó đều rỗng thì **bỏ cả cụm**, kể cả chữ dẫn nhập.
- Khi giải font phải **kiểm tra lại tên**: hệ thống không báo lỗi, nó **âm thầm trả về một font khác**.
- **Trên iPhone, iPad và Duo không dùng ô chọn màu của hệ thống** — sheet của nó che đúng tấm ảnh đang cần soi để chọn màu.

## 2. Token EXIF

Chữ chứa được `{camera}` `{lens}` `{focal}` `{aperture}` `{shutter}` `{iso}` `{date}` `{filename}`, và giá
trị được thay **theo từng ảnh lúc render** — nên một preset đã lưu đọc ra "Shot on Canon EOS R6 · 85mm ·
f/1.2" trên mọi ảnh nó được dán vào.

Phần khó không phải thay chữ, mà là **ảnh thiếu giá trị**:

| Luật | Chi tiết |
|---|---|
| Cắt cụm theo dấu phân cách **trước** | thay ngây thơ sẽ ra "Canon EOS R6 ·  · 85mm" trên ảnh không có tag ống kính |
| Cụm rỗng → bỏ cả cụm | "Shot on {camera}" mất luôn chữ "Shot on" |
| Dấu phân cách luôn đúng | `·` `•` `\|` `,` |
| Dấu có điều kiện | `-` `–` `—` `/` **chỉ khi có khoảng trắng hai bên**, để "1/500" hay "sun-drenched" không bị cắt |
| Token lạ | giữ nguyên như chữ thường |
| Dòng không có token | đi thẳng qua — dòng trắng người dùng cố ý gõ vẫn còn |
| Dòng thay xong ra rỗng | mất hẳn |

## 3. Gõ chữ ngay trên ảnh

Không phải một sheet trượt từ dưới che mất ảnh. Trên iPad và Mac, ô nội dung trong inspector gõ được trực tiếp.

- Ô Text tạo một lớp rỗng rồi mở luôn ô gõ; hàng Content và chạm hai lần vào chữ cũng mở ô này.
- Một lớp phủ toàn khung: ảnh **mờ đi** phía sau, ô nhập lớn căn giữa (căn lề theo đúng lớp đang sửa), bàn
  phím bật sẵn.
- **Cancel · Done** ở hàng trên cùng.
- Dải **chip token** ghim ngay trên bàn phím; khi chuỗi có token thì có dòng xem trước "ON THIS PHOTO" hiện
  giá trị thật.
- Xác nhận thì ghi vào lớp và đóng ô (một bước hoàn tác). **Huỷ một lớp vừa tạo mà chưa gõ gì thì bỏ luôn
  lớp**, để danh sách không còn một dòng "Empty text".

## 4. Toán đặt chữ — một hàm, ba chỗ dùng

Viết bằng thư viện chữ và đồ hoạ nền, **không dùng UIKit** — nếu không, nó sẽ nằm sau UIKit và renderer
trong framework dùng chung không gọi được.

- Một hàm quy đổi giữa cỡ trong công thức và cỡ pixel thật.
- Phép đặt chữ đưa tâm khối chữ lên điểm neo rồi **xoay quanh chính điểm neo đó** — xoay quanh góc hộp thì
  kéo một lớp đã nghiêng sẽ trượt khỏi chỗ người dùng đặt.
- Góc phải **lấy dấu âm** vì hệ toạ độ vẽ ngược chiều: số độ dương phải đọc là **chiều kim đồng hồ trên màn
  hình**, đúng chiều tay nắm xoay.
- Viền chữ dùng độ dày **âm** (dương sẽ ra chữ rỗng ruột); bóng không phải thuộc tính của chữ nên đi qua lớp
  đồ hoạ với độ lệch dọc âm.

## 5. Font

- Công thức lưu **tên PostScript + họ font**; ô chọn trả về một họ thì phải giải ra một kiểu chữ cụ thể
  trước khi lưu.
- Khi giải font, so **ngược lại tên thật** của font vừa nhận; thiếu kiểu chữ thì lùi về **cùng họ** trước
  khi lùi về font hệ thống, và báo ra để panel gắn nhãn **"Unavailable"**. Công thức sống lâu hơn máy đã tạo
  ra nó; font đổi thầm mà không nói là thứ tệ nhất.
- Dùng **ô chọn font của hệ thống**, không phải một danh sách tự dựng: nó tìm kiếm được, xem trước mỗi kiểu
  chữ bằng chính typeface đó, nhận cả font do app khác cài và font tải về, và không phải bảo trì khi hệ
  thống ship họ font mới.
- Có hàng **RECENT** (6 kiểu chữ): với cả danh sách font của máy, **tìm lại đúng kiểu chữ cho ảnh sau** mới
  là phần chậm, không phải chọn lần đầu.

## 6. Màu

Hàng màu: 6 ô màu · vạch ngăn · ô **custom** (vòng hue, lõi là màu custom hiện tại).

- Chạm ô custom: vùng thông số đổi thành bảng màu **ngay trong panel, panel không đổi chiều cao** — hàng đầu
  `‹ · Color · mã hex · ống hút`, hàng **Recent** (6 màu, chỉ sống trong lần mở Markup đó), rồi ba slider **Hue ·
  Saturation · Brightness** có rãnh màu. `‹` quay lại.
- Ống hút lấy màu từ **chính tấm ảnh đang sửa**.
- 6 ô màu: **4 mức xám + 2 màu** — màu hay dùng cho watermark. Mac có trắng, đen, cam, đỏ và ô màu hệ thống.

## 7. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-50 | ảnh X-T5, 56mm, f/1.4; chữ `{camera} · {focal} · {aperture}` | nhìn ảnh và Save as Copy | cả hai đọc *X-T5 · 56mm · f/1.4* | `MarkupModelTests.tokensStayInTheEdit` + ảnh iPhone 17, iPad Pro 13, Duo, 2026-12-27 (trên màn) |
| AC-51 | như AC-50 | Save Changes | pixel có giá trị, công thức gắn vào ảnh vẫn là token | `MarkupSaveTests.saveChangesKeepsThePhotoAndItsLayers` (công thức gắn vào ảnh), `MarkupModelTests.tokensStayInTheEdit` (công thức để vẽ) |
| AC-52 | ảnh không có ống kính; `{camera} · {lens} · {iso}` | render | không có dấu `·` thừa, không có cụm ống kính | `OverlayTokenResolverTests.aMissingTokenTakesItsSeparatorWithIt` + ảnh iPad Pro 13, 2026-12-27 |
| AC-53 | ô gõ đang mở | chạm chip token | token vào đúng chỗ con trỏ, dòng ON THIS PHOTO hiện giá trị | `MarkupScreenTests.aTokenGoesInAtTheCaret` + ảnh iPad Pro 13 ngang, 2026-12-27 |
| AC-54 | lớp chữ vừa tạo, chưa gõ | Cancel | không còn lớp, không có bước Undo thừa | `MarkupModelTests.cancellingNewTextLeavesNothing` |
| AC-55 | lớp dùng font không có trên máy | mở Markup | nhãn **Unavailable**, chữ hiện bằng font thay thế | `MarkupModelTests.aFontThatIsNotHereIsSubstituted` (vẽ bằng font thay thế); nhãn trên màn: chưa |
| AC-56 | Mac, chữ có token | gõ `{camera}` rồi lưu | ảnh trên màn và bản lưu hiện tên máy | `MacMarkupTests.theSavedFileHasTheValues`, `theListReadsTheValues`, `mac-markup.json` |

**Chưa chứng minh được:** nhãn Unavailable của AC-55 trên màn Markup (2026-12-27).
