# Refactor code giao diện — các quyết định

| ID | Quyết định | Kết quả | Lựa chọn |
|---|---|---|---|
| D1 | Phạm vi | OK (khác đề xuất) | Cả màn duyệt lẫn công cụ sửa ảnh/video |
| D2 | Thứ tự với loop | OK | Refactor trước, loop hàng 11–18 sau |
| D3 | Gộp các kiểu lệch | OK | Gộp về một kiểu |
| D4 | Viền thẻ đang chọn | OK | Cam 2pt (màu nhấn) |
| D5 | Chặn vi phạm tới đâu | OK | Warning + Claude không dừng được khi còn vi phạm |
| D6 | Chuẩn bị đổi theme | OK (khác đề xuất) | Cơ chế đổi theme lúc chạy |
| D7 | Board Components | OK | Có, mỗi canvas một board |
| D8 | Chụp kiểm | OK | iPhone mọi màn, Duo/iPad màn chính |

## D1 — Phạm vi
- **Chốt:** cả màn duyệt lẫn công cụ (sửa ảnh, collage, Video Studio): một bộ thành phần, một nguồn theme.
- **Vì sao:** người dùng muốn lần sau đổi giao diện app không phải sửa nhiều, kể cả công cụ.
- **Đã cân nhắc:** chỉ màn duyệt — nhanh hơn, nhưng công cụ giữ bộ riêng (EditorTheme, 210 chỗ gọi).

## D2 — Thứ tự
- **Chốt:** refactor hàng 1–10 trước, bật luật, rồi loop tiếp hàng 11–18 bằng thành phần mới.
- **Đã cân nhắc:** gộp một lượt — xong sớm hơn nhưng lỗi khó lần, commit to.

## D3 — Gộp kiểu lệch
- **Chốt:** viền chọn một kiểu, hàng icon cao 52, nhãn trạng thái một kiểu; board sửa cùng lượt.
- **Đã cân nhắc:** giữ từng pixel — thành phần đầy tham số ngoại lệ.

## D4 — Viền chọn
- **Chốt:** cam 2pt. **Đã cân nhắc:** trắng — khó phân biệt với viền mảnh thẻ thường.
- **Bổ sung (2026-12-05, bước 2.3):** áp cả công cụ (editor, Collage, Video Studio) — vòng chọn là ngoại lệ có tên của "accent chỉ trên Save". Đã cân nhắc: trắng ở tầng D để giữ luật FS-03.12.

## D5 — Luật
- **Chốt:** `Tools/design-lint` + build-check hook, baseline chỉ giảm. **Đã cân nhắc:** lỗi build (cản thử nghiệm), chỉ tài liệu (sẽ trôi).

## D6 — Theme
- **Chốt:** theme là giá trị đổi được lúc chạy, mọi màn và thành phần đọc theme hiện tại qua Environment.
- **Đã cân nhắc:** một file theme tĩnh theo vai trò — nhỏ hơn, nhưng muốn hai theme song song phải làm thêm.
- **Ghi chú:** chỉ có theme Darkroom + một theme sáng DEBUG để kiểm; công tắc cho người dùng ngoài phạm vi.

## D7 — Board Components
- **Chốt:** PH/IP/DI_Components đầu hàng mỗi thiết bị, tên + số đo khớp code.

## D8 — Kiểm
- **Chốt:** mỗi bước iPhone mọi màn bị đụng; cuối mỗi nhóm Duo trong + iPad màn chính.

## Tự quyết (A1–A7)
- A1 `ShotDex/Core/Components/` (Glass, Shared, Darkroom chuyển vào).
- A2 Chín thành phần: rule, caps, selection ring, row + chevron, status badge, photo pill, nút tròn, action bar, empty state.
- A3 Số gõ tay → AppTheme (màn duyệt) / theme.tools (công cụ).
- A4 Một thành phần một commit; lint bật cuối với baseline.
- A5 DESIGN.md danh mục thành phần; CLAUDE.md một dòng; chạy Tools/evals.
- A6 component-consistency + design-reviewer cuối cùng.
- A7 Không đụng DesignTrial.
