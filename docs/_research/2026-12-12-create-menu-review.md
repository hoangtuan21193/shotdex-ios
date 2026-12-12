# Review menu Create — 12/12/2026

Vai: chuyên gia UI/UX + nhiếp ảnh. Phạm vi: 6 mục nhóm **Create** của Utilities — Collages, Video Projects,
Focus Stack, Panorama, HDR, Stack Exposures.

Cách làm: chạy build hiện tại (`design/darkroom`) trên 4 màn hình, bấm qua từng luồng, chụp; song song 2 agent
`ux-reviewer` đọc code. Ảnh ở `docs/_research/create-review-1212/`.

| Thiết bị | Đã chạy |
|---|---|
| iPhone 17 · iOS 26.5 | Utilities, Focus Stack (lỗi + màn chết), Stack Exposures, Collage editor + Export |
| iPad Pro 13 · 26.5 | Sidebar, Utilities, picker, Focus Stack, Panorama, HDR, Video Projects |
| Duo màn trong · 27.1 | Utilities, picker, Stack Exposures, Collage (sau khi mở gập) |
| Duo màn ngoài · 27.1 | Stack Exposures (sau khi gập), Utilities, picker, Collage |

Giới hạn: thư viện sim là ảnh vẽ (không có bracket thật, không có chuỗi focus thật) nên Focus Stack / HDR /
Panorama chỉ thấy được đường lỗi; đường thành công của ba tool này chưa chụp. Video Studio chỉ xem tới danh sách.
Chưa lưu ảnh nào vào thư viện.

---

## A. Lỗi thấy trên máy (đã chụp)

| # | Mức | Thiết bị | Thấy gì | Ở đâu |
|---|---|---|---|---|
| A1 | **Bug** | iPad, mọi máy | HDR lỗi align hiện câu của Focus Stack: *"A focus stack needs frames of one scene…"* (`ip-hdr-wrong-copy.png`) | `ShotDexKit/Render/PhotoStackRenderer.swift:108`, ném từ `PhotoStackRenderer+HDR.swift:72` |
| A2 | **Bug** | iPhone, iPad | Focus Stack/HDR align hỏng → alert tiêu đề sai *"Couldn't Load Photos"* (ảnh đã load), bấm OK thì stage đen, Method/Radius/Smoothing/Retouch vẫn sáng mà vô dụng, không có nút chọn ảnh khác (`ph-focusstack-dead-end.png`) | `PhotoStackModel.swift` `loadFrames`, `PhotoStackScreen.swift` stage |
| A3 | **Bug** | iPhone | Chọn 1 ảnh → nút ✓ vẫn sáng → bấm thì picker **đóng, mất lựa chọn**, rồi mới hiện "Choose at least 2 photos"; "Choose Photos" mở picker trống (`ph-combine-min2-alert.png`) | `UtilitiesScreen.swift` `startCombine`, `VideoMediaPicker` |
| A4 | **Bug** | mọi máy | Stack Exposures: mép phải ảnh kết quả có dải sáng xiên — khung khác kích thước bị kéo giãn méo về khung đầu, không cảnh báo (`ph-stack-average.png`, `duo-in-stack.png`) | `PhotoStackRenderer.swift:409` `fitted()` |
| A5 | Should-fix | iPhone, iPad | Slider RADIUS và SMOOTHING bắt đầu ở 2 điểm x khác nhau (187 vs 226pt trên iPhone) vì nhãn đẩy track | panel Focus Stack |
| A6 | Should-fix | Duo trong | Stack Exposures: inspector rộng ~420pt mà chỉ chứa 1 segment + 2 dòng; ảnh bị ép còn ~530pt; vòng wifi hệ thống đè lên góc trên-phải panel, sát nút Save (`duo-in-stack.png`) | `PhotoStackScreen` wide layout |
| A7 | Should-fix | Duo ngoài | Picker hệ thống tràn dưới rail 84pt: nút ✕/✓ + đồng hồ/wifi đè lên cột ảnh thứ 3 (`duo-cover-picker.png`) | `VideoMediaPicker` / `PHPicker` presentation |
| A8 | Should-fix | iPad | Picker Combine là sheet ~534pt, 3 cột, thấy 9 ảnh trên màn 13" — chọn 1 bộ bracket trong hàng trăm ảnh rất cực (`ip-picker-small.png`). Duo dùng 5 cột, ổn hơn | presentation detent |
| A9 | Should-fix | iPad | Sidebar UTILITIES chỉ có Collages, Video Projects; 4 tool Combine chỉ tới được bằng cách bấm **chữ header "UTILITIES"** (không chevron, không gợi ý) | `ShellSplitView.swift:992` `utilityRows` |
| A10 | Should-fix | iPad | Sidebar ghi Video Projects **9**; hàng cùng tên trên trang Utilities không có số. Hàng "Hidden **0**" vẫn hiện dù comment nói chỉ hiện khi có ảnh (`ip-utilities.png`) | `UtilitiesScreen.swift` |
| A11 | Should-fix | iPad | HDR: segment Off/Low/Medium/High **không có nhãn** (đó là Deghost); cảnh báo "same exposure" là chữ xám 11pt, Save vẫn bật | `PhotoStackScreen.swift` `hdrControls` |
| A12 | Should-fix | iPad | Panorama "These photos don't overlap": đúng thông điệp nhưng không có nút "Chọn ảnh khác", chữ phụ ~11pt trên 13"; 3 ảnh nhỏ load mất ~50s chỉ để báo lỗi | `PanoramaMergeModel` |
| A13 | Should-fix | iPad | Video Projects: tiêu đề = ngày giờ, bị cắt "Nov 27, 2026 at…" giống hệt nhau; 5/9 hàng chỉ có icon phim; không có thời lượng (`ip-video-projects.png`) | `CreationsScreen.swift:330` |
| A14 | Nit | iPhone 26.5 | Nút ✓ picker màu **xanh hệ thống**, ô chọn màu cam; trên 27.1 đã cam. Thiếu tint | `VideoMediaPicker` |
| A15 | Nit | Duo trong | Collage inspector: "Save preset" và hàng tỉ lệ sát mép phải ~12pt, "2:3" bị cắt (`duo-in-collage.png`) | `CollageFrameInspector` |
| A16 | Nit | Duo | Utilities: Elsewhere bị đẩy xuống dưới mép màn trong dù cột phải còn chỗ; màn ngoài chart Statistics mất nhãn "Dec" | `UtilitiesScreen` |
| A17 | Nit | iPhone | Picker Collage có dòng "Select up to 9 photos", picker Combine không có dòng nào nói cần gì | |

Chạy tốt: giữ trạng thái khi gập/mở Duo (Stack Exposures, Collage); màn ngoài chừa rail đúng; Collage editor gọn
trên cả 3 cỡ; Panorama có tiến độ "Loading n of N" và màn lỗi đúng chỗ.

## B. Từ đọc code (agent, chưa chạy lại được)

Collage / Video Projects:
- B1 **Bug (khả năng cao)**: lỗi export Collage không hiện — alert `errorMessage` nằm ở `CollageScreen`, export là `fullScreenCover` phía trên (`CollageScreen.swift:148`).
- B2 **Bug**: "Keep EXIF of first photo" chép cả `Orientation` + GPS/máy/ống của ảnh đầu → collage có thể bị xoay 90° (`CollageEditorModel.swift:781`, `CollageExport.swift:56`).
- B3 Xoá 1 ảnh nguồn → cả project không mở được nữa (`CreationsScreen.swift:280`). Nên mở với ảnh còn lại.
- B4 Export hứa "Opens the new photo when done" nhưng từ danh sách Creations chỉ đóng (`CollageExportScreen.swift:324`).
- B5 Export lại collage đã mở → thêm 1 ảnh mới, ảnh cũ vẫn còn, không nói.
- B6 Ảnh trong tray không được lưu vào project.
- B7 Prompt "Discard this collage?" khi chỉ bỏ thay đổi của collage đã export → nên "Discard changes?".

Combine:
- B8 Cancel khi đã vẽ Retouch → mất hết, không hỏi (chỉ đường server hỏi).
- B9 Stack/Focus luôn lưu JPEG 8-bit; HDR cho chọn JPEG/HEIC — cùng nút Save, hành vi khác.
- B10 Thứ tự khung theo thứ tự picker → ngày giờ ảnh kết quả có thể là của khung cuối (star trail sắp sai chỗ trong lưới).
- B11 HDR load không có tiến độ, card loading không có Cancel.
- B12 Sau Save nhảy sang Library viewer → làm 5 bộ bracket liên tiếp phải quay lại Utilities mỗi lần.

## C. Góc nhiếp ảnh — nên thêm

1. **Gợi ý bộ ảnh từ EXIF** (lớn nhất). ShotDex đã có shutter, ISO, EV bias, giờ chụp trong DB. Trước picker, hiện
   "Gợi ý": HDR = chuỗi ≤3s với EV khác nhau ("3 ảnh · −2/0/+2 EV"); Focus Stack = chuỗi cùng phơi sáng, ống macro;
   Stack/Lighten = ≥10 khung cùng shutter, cách <2s (star trail, giả lập ND); Panorama = chuỗi cùng phơi sáng, GPS gần.
2. **HDR**: hiện EV đã đọc được ("−2 / 0 / +2 EV"), thêm Detail (tương phản cục bộ) và chọn khung gốc; cảnh báo
   "cùng exposure" thành trạng thái chặn có nút chọn lại, không phải dòng chữ xám.
3. **Stack Exposures**: công tắc Align Frames (bật cho burst cầm tay giảm noise, tắt cho star trail); Average nên
   trộn trong không gian tuyến tính.
4. **Collage xuất**: mặc định 2K (2048px) ≈ 175 dpi ở A4 — thấp cho in. Hiện pixel trên từng nút size, đổi "Fit"
   thành "Small (1600)", thêm "Instagram 1080" và "In 300 dpi" theo khổ giấy; mặc định tỉ lệ 4:5 thay 1:1 cho
   feed Instagram; báo rõ sRGB 8-bit hoặc giữ Display P3.
5. **Video Projects**: đặt tên được, hoặc lấy khoảng ngày của clip nguồn; hiện tỉ lệ + thời lượng thay ngày giờ lặp.

## D. Đề xuất thứ tự sửa

1. Đợt bug nhỏ, rủi ro thấp: A1, A2, A3, A5, A10, A11 (nhãn), A14, A17, B1, B2, B7, B8.
2. Đợt bố cục theo thiết bị: A6, A7, A8, A9, A12, A13, A15, A16 — mỗi mục phải sửa cả board trên canvas thiết bị.
3. Đợt tính năng (cần `/intent`): C1 gợi ý bộ ảnh, C2 HDR controls, C3 align, C4 preset xuất, B3/B5/B12.

## E. Kết quả sửa (2026-12-12, cùng phiên)

Đã sửa, build và chụp lại (ảnh mới ở `create-review-1212/after/`):

- **A1, A2** — HDR/Focus Stack không căn được: không còn alert, stage nói lý do + nút `Choose Other Photos`;
  câu lỗi không còn nêu tên tool (`ph-focus-lineup.png`, `ip-hdr-lineup.png`).
- **A3, A8, A14, A17** — picker: giữ lựa chọn khi mở lại, thứ tự chọn, tint cam, sheet lớn trên iPad
  (`ph-picker-tint.png`, `ip-picker-ordered.png`).
- **A4** — khung khác tỉ lệ bị bỏ thay vì kéo giãn; tỉ lệ chuẩn là tỉ lệ đa số khung (không phải khung đầu).
- **A5** — hai slider Focus Stack thẳng hàng (`ph-focus-sliders.png`).
- **A6** — Duo trong, Stack Exposures: cột công cụ dọc dưới thanh trạng thái (user chọn B), ảnh to gần hết màn
  (`duo-in-stack.png`).
- **A9, A10** — iPad sidebar: header Utilities có chevron; số đếm Collages/Video Projects trên trang Utilities.
- **A11** — nhãn `DEGHOST` cho hàng Off/Low/Medium/High.
- **A12** — Panorama không chồng: có nút chọn ảnh khác (`ip-pano-nooverlap.png`).
- **B1, B2, B4, B7, B8, B9, B10, B11** — lỗi export hiện ra; metadata khung đầu bỏ Orientation/GPS; Discard đúng
  chữ; Cancel hỏi khi có nét retouch; Save hỏi JPEG/HEIC cho mọi dòng; khung xếp theo giờ chụp; HDR có tiến độ
  và Cancel.
- **Danh sách khung (Frames)** — yêu cầu thêm của user: mọi máy có danh sách khung đủ chức năng (dùng / bỏ ra /
  không tải được + Retry / khác tỉ lệ / không căn được; HDR có EV). iPhone + Duo ngoài: hàng thu gọn trong panel
  (`ph-frames-collapsed.png`, `ph-frames-leftout.png`, `duo-cover-frames-*.png`); iPad ngang: cột 320 + Hide
  Sidebar (`ip-frames-sidebar.png`, `ip-frames-hidden.png`); Duo trong: ô Frames thứ tư mở cột 280
  (`duo-in-stack-frames.png`), Focus/HDR hàng đầu inspector (`duo-in-focus-frames.png`). Spec FS-01.09 §3b,
  AC-16…23.

Chưa làm, có lý do:

- **A7** — picker trên Duo ngoài đè rail 84pt: là `PHPicker` của hệ thống, app không đặt được vị trí nút.
- **A13** — tên/thời lượng Video Projects: tính năng mới, cần `/intent` (gộp với C5).
- **A15** — Collage inspector trên Duo cắt "2:3": chưa sửa lượt này (ngoài menu Create đang sửa), còn tồn.
- **A16** — Duo Utilities: cả hai cột 6 hàng, dời Elsewhere sang cột phải thì lệch nhóm; để nguyên.
- **B3** — mở project khi ảnh nguồn đã xoá: cần quyết thay thế ô trống thế nào, cần `/intent`.
- **B5, B6** — export lại tạo ảnh mới; tray không lưu: đúng spec FS-11b hiện tại.
- **B12** — Save nhảy sang viewer: đúng FS-01.09 §3 (quyết định 2026-09-23).
- **C1–C5** — tính năng mới, cần `/intent`.
- **Chưa chứng minh được:** ghép thật cho Focus Stack/HDR/Panorama (thư viện sim là ảnh vẽ, không có bracket);
  iPad dọc (Frames thành hàng đầu inspector) chưa chụp; VoiceOver chưa nghe thật.
