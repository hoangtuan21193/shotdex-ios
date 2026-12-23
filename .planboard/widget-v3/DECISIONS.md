# Widget v3 — các quyết định

Chốt 2026-12-09 sau 1 vòng. Nguồn: `.planboard/widget-v3/plan.json`, intent `docs/_intents/2026-12-09-widget-v3-ux.md`.

| ID | Quyết định | Kết quả | Lựa chọn |
|---|---|---|---|
| D1 | Preview khi cuộn | OK | Thu thành dải nhỏ dính trên, chạm để mở to |
| D2 | Bố cục cài đặt | OK (khác đề xuất) | Chỉ có tab dưới preview: Nội dung · Ảnh · Chữ & màu · Vị trí; không có gallery mẫu |
| D3 | Số ngày sự kiện | OK | Một kiểu danh sách + Số ngày 1 · 2 · 3 · 7; lưới tháng là kiểu riêng |
| D4 | Sự kiện đã xong | OK | Ẩn |
| D5 | Lịch nào | OK | Lấy hết, có danh sách bỏ bớt |
| D6 | Chu kỳ đổi ảnh | OK | 15p · 30p · 1h · 3h · 6h · Mỗi ngày · Không đổi + Ngẫu nhiên / Lần lượt |
| D7 | Nút ↻ trên widget | OK (khác đề xuất) | Không có nút |
| D8 | Số ảnh album | OK | 48 ảnh, thay dần, tự lấy ảnh mới |
| D9 | Cỡ to | OK | Cỡ cao full chiều dọc (Duo trong + iPad, iOS 27) + Extra Large ngang (iPad) |
| D10 | Bố cục cỡ cao | Không OK → viết lại | Cho người dùng chọn cả hai kiểu: ảnh trên + lịch dưới, hoặc ảnh full + lịch phủ kính |
| D11 | On This Day cỡ cao | OK (khác đề xuất) | Có, lưới 4–6 ảnh theo năm |
| A1–A5 | Claude tự quyết | OK | Như plan.json |

## D1 — Preview khi cuộn
- **Chốt:** Mở màn thì preview to như hôm nay; cuộn xuống thu thành dải mini dính trên (ảnh nhỏ + tên design); chạm dải để cuộn về preview to, nơi kéo chữ / pinch ảnh.
- **Vì sao:** preview ghim tốn hơn nửa màn ở cỡ Large; bỏ hẳn thì mất phản hồi khi chỉnh.
- **Đã cân nhắc:** cuộn đi cùng list (mất phản hồi); ghim nhỏ hơn (vẫn tốn 1/3 màn).

## D2 — Bố cục cài đặt
- **Chốt:** 4 tab dưới preview — Nội dung (bật/tắt Đồng hồ, Ngày, Lịch, Thời tiết, có biểu tượng) · Ảnh · Chữ & màu · Vị trí. Chú thích dài rút còn một dòng. Không có bước chọn mẫu.
- **Đã cân nhắc:** gallery mẫu + tab (Claude đề xuất, người dùng bỏ); list + trang con.
- **Lịch sử:** vòng 1 — chọn "tabs" thay cho đề xuất.

## D3 — Số ngày sự kiện
- **Chốt:** kiểu "Danh sách sự kiện" với Số ngày 1 · 2 · 3 · 7, nhóm theo ngày (HÔM NAY / NGÀY MAI / thứ + ngày), ngày trống bỏ qua, "+N sự kiện nữa" khi hết chỗ.
- **Đã cân nhắc:** bốn kiểu riêng (khác nhau chủ yếu ở số ngày).

## D4 — Sự kiện đã xong
- **Chốt:** ẩn; sự kiện cả ngày luôn đầu ngày.
- **Đã cân nhắc:** hiện mờ (đẩy ngày mai ra khỏi widget).

## D5 — Lịch nào
- **Chốt:** mặc định lấy hết; hàng "Lịch hiển thị" mở danh sách lịch để bỏ tick. Lịch mới thêm sau tự hiện.
- **Đã cân nhắc:** luôn lấy hết.

## D6 — Chu kỳ đổi ảnh
- **Chốt:** tab Ảnh có hai hàng nút: Đổi ảnh (mặc định 1 giờ), Thứ tự (mặc định ngẫu nhiên). Menu Edit Widget trên Home Screen có cùng các mức.
- **Đã cân nhắc:** thêm "mỗi ngày lúc … giờ".

## D7 — Nút đổi ảnh ngay
- **Chốt:** không có nút; chạm widget mở ShotDex như hôm nay.
- **Lịch sử:** vòng 1 — chọn "none" thay cho đề xuất.

## D8 — Số ảnh album
- **Chốt:** tới 48 ảnh mỗi album (~5 MB); album lớn hơn thì mỗi lần ShotDex chạy thay dần tối đa 12 khung; ảnh mới thêm vào album tự được lấy, bỏ nút Refresh Now khỏi luồng chính.
- **Đã cân nhắc:** 12 (lặp nhanh), 100 (~10 MB).

## D9 — Cỡ to
- **Chốt:** `.systemExtraLargePortrait` (iOS 27, Duo trong + iPad nếu hệ thống cho) + `.systemExtraLarge` (iPad). Màn chỉnh có hai cỡ xem trước mới.
- **Đã cân nhắc:** chỉ cỡ cao.

## D10 — Bố cục cỡ cao
- **Chốt (theo ghi chú người dùng "cho chọn 2 kiểu, cả phủ và ảnh ở trên"):** một lựa chọn "Bố cục" trong design, hai kiểu: **Ảnh trên, lịch dưới** (ảnh ~45%, agenda trên nền tối lấy màu từ ảnh) và **Ảnh full, lịch phủ kính mờ**. Mặc định: Ảnh trên.
- **Lịch sử:** vòng 1 — Không đồng ý với "chỉ ảnh trên": muốn cả hai.

## D11 — On This Day cỡ cao
- **Chốt:** On This Day có cỡ cao (và Extra Large trên iPad): lưới 4–6 ảnh theo năm.
- **Lịch sử:** vòng 1 — chọn "yes" thay cho đề xuất.

## A1–A5
- A1 widget tự đọc lịch (spike trước), app làm dự phòng khi mở / chạy nền / EKEventStoreChanged.
- A2 không bao giờ tự xin quyền lịch.
- A3 decode khoan dung, không migration.
- A4 board trước code, sửa FS-08.04.
- A5 spike + đo cỡ trước, rồi lịch → ảnh → màn chỉnh → cỡ to.
