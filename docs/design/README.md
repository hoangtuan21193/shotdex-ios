# Design — một canvas cho mỗi thiết bị

Bản thiết kế (artboard `.dc.html`) **nằm trong repo này** và là nguồn gốc. Artifact trên claude.ai là bản
để xem, comment và chỉnh tay; mọi phiên đọc và sửa ở đây.

| Thiết bị | Thư mục | Canvas | Hàng trên canvas |
|---|---|---|---|
| iPhone 17 · 402×874 | [iphone/](iphone/project/) | <https://claude.ai/artifact/QUTRUQGqpZLLWe4VNg2REY> | Màn hình app `PH_*` (vào: `Main` = Library; Markup riêng: `PH_Markup*`) · Cull, rating, từ khoá, watermark, xuất, HDR `PH19…PH39` |
| iPad 13" · 1376×1032 và dọc | [ipad/](ipad/project/) | <https://claude.ai/artifact/WSuCW14jrZWQFiJKJtwx6j> | Màn hình app `IP_*` (vào: `Main` = Library; Markup riêng: `IP_Markup*`, `IPP_Markup`) · Cull, rating, từ khoá, watermark, xuất ngang `IP13…IP24`, dọc (thêm HDR, collage) `IPP13…IPP24` |
| iPhone Duo · trong 951×669, ngoài 466×678 | [duo/](duo/project/) | <https://claude.ai/artifact/N91F3p5AZWgSQiMWVtZYrL> | Màn hình app `DI_*` (vào: `Main` = Library màn trong), `DC_*` (Markup riêng: `DI_Markup*`, `DIP_Markup`, `DC_Markup*`) · Cull, từ khoá, watermark, xuất `DI13…DI19`, `DIP13…DIP19`, `DC13…DC20` |
| Mac · 1440×900 | [mac/](mac/project/) | <https://claude.ai/artifact/HEj8sG21jAEWd7Mgvuyxgj> | `Main` = Library, mọi board khác `MAC_*` (Markup riêng: `MAC_Markup*`); brief và hình học Mac ở [mac/MAC_STYLE.md](mac/MAC_STYLE.md) |

Ba canvas cũ (App Screens `53VivNtn…`, Photo Editor `T4tEUQrJ…`, Video Studio `B8NqQqRH…`) đã gộp vào bốn canvas
trên ngày 2026-10-04. Tên board giữ nguyên, trừ hai board trùng tên `Main`: Main của Editor → `PH01_Edit`, Main
của Video Studio → `P1_Main`; Library iPad `IP_Library` → `Main` (iPad), Library Duo `DI_Library` → `Main` (Duo).
Plan cũ trỏ tới link canvas cũ: tra board theo tên trong bảng trên.

**Board đã bỏ (2026-12-27).** Trình sửa ảnh, Video Studio, Quick Video và Video Projects không mở được nữa, nên board
của chúng (`PH01…PH18`, `P*`, `IP1…IP12`, `IPP1…IPP12`, `IL*`, `DI1…DI12`, `DIP1…DIP12`, `DC1…DC12`, `F1…F8_*`, `MP_*`,
`TX_*`, `ES_*`, `*_QV_*`, `*_VideoProjects*`, `MAC_Edit*`, `MAC_VideoStudio*`…) đã rời repo và các canvas. Tài liệu cũ còn
nhắc tên thì lấy lại từ git: `git log --all -- 'docs/design/**/<Tên>.dc.html'`.

## Luật làm việc

1. **Sửa trong repo, rồi publish.** Sửa `docs/design/<thiết bị>/project/*.dc.html` (và `canvas.json` khi thêm,
   bớt, dời board), publish lên đúng canvas, commit. Không sửa thẳng trên canvas rồi để repo cũ.
2. **Trước khi sửa: kéo chỉnh tay về.** Người dùng có thể đã sửa hoặc comment trên canvas. Đọc lại những file
   sắp sửa từ canvas (Artifact `read` theo `path`); khác repo thì lấy bản canvas vào repo trước. Publish bị từ
   chối vì "đã có bản mới" nghĩa là đúng chuyện này.
3. **Một thiết bị, một canvas.** Màn mới nối vào hàng của khu tương ứng trên canvas của thiết bị đó, không mở
   canvas hay hàng "đề xuất" riêng.
4. **Render để soi:** `Tools/design-board render` cần runtime giả `support.js` đặt cạnh board — chép board vào
   `build/design/<thiết bị>/render-src/` (gitignored) cùng `support.js` từ `build/design/app/render-src/`, xem
   [CLAUDE.md](../../CLAUDE.md).
