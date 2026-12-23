# Widget v3 — plan thực thi

> Chốt ngày 2026-12-09, sau 1 vòng · nguồn: .planboard/widget-v3/plan.json · quyết định: DECISIONS.md

## Nguyên tắc
- Theo `docs/PROCESS.md`: intent (accepted) → `/spec` sửa FS-08.04 kèm tiêu chí nghiệm thu → board trên canvas → code, một AC mỗi commit → `/verify`.
- Cần đi chệch một quyết định đã chốt: dừng lại, hỏi người dùng.

## Việc cần làm

### 0. Hai spike (quyết định kỹ thuật phụ thuộc)
- [ ] **0.1 Extension đọc lịch** — `ShotDexWidget/`, `ShotDexWidget/Info.plist`
  - Theo: A1
  - Xong khi: trên sim 26.5, widget hiện sự kiện vừa thêm trong app Lịch mà không mở ShotDex; hoặc ghi rõ iOS từ chối và chuyển sang đường app (EKEventStoreChanged + BGAppRefresh).
  - Kiểm tra: `/build`, đặt widget, thêm sự kiện, `Tools/sim-shot`.
- [ ] **0.2 Đo cỡ cao** — `ShotDexWidget/PhotoWidgets.swift`
  - Theo: D9
  - Xong khi: biết Duo màn trong (iOS 27.1) và iPad có cho đặt `systemExtraLargePortrait` không và kích thước point thật.
  - Kiểm tra: build tạm thêm family, gallery widget trên sim, `Tools/sim-shot … inner`.

### 1. Spec + design
- [ ] **1.1 `/spec FS-08.04`** — `docs/02-functional-spec/FS-08-settings/04-photo-widget-designs.md`: tiêu chí nghiệm thu cho D1–D11, A1–A3.
- [ ] **1.2 Board** — `docs/design/{iphone,ipad,duo}/project/*_WidgetSettings.dc.html` (sáng + tối): preview + dải mini, 4 tab; board mới mặt widget: agenda các cỡ, cỡ cao 2 bố cục, Extra Large, On This Day cỡ cao. Publish lên 3 canvas.

### 2. Lịch
- [ ] **2.1 Snapshot / đọc nhiều ngày + lọc lịch ẩn** — `WidgetShared/CalendarSnapshot.swift`, `ShotDex/App/Widgets/CalendarSnapshotWriter.swift` (D3, D5, A1)
- [ ] **2.2 Agenda nhóm theo ngày, ẩn sự kiện đã xong, +N** — `WidgetShared/PhotoWidgetFace.swift` (D3, D4)
- [ ] **2.3 Timeline theo mốc sự kiện + nửa đêm** — `ShotDexWidget/PhotoWidgets.swift` (A1)
- [ ] **2.4 Màn chọn lịch hiển thị** — `ShotDex/Features/Settings/PhotoWidgetPickers.swift` (D5)
  - Kiểm tra cả nhóm: `/test CalendarSnapshotTests` (thêm case nhiều ngày, nửa đêm, lọc), `/build`, sim-shot widget.

### 3. Ảnh
- [ ] **3.1 Rotation 7 mức + thứ tự** — `WidgetShared/PhotoWidgetSettings.swift`, `ShotDexWidget/PhotoWidgetConfiguration.swift` (D6, A3)
- [ ] **3.2 48 khung, thay dần, tự lấy ảnh mới** — `ShotDex/App/Widgets/PhotoWidgetSnapshotWriter.swift` (D8)
  - Kiểm tra: `/test` frameIndex mỗi mức + hoán vị ngẫu nhiên ổn định; demo library, không ảnh có mặt người.

### 4. Màn chỉnh
- [ ] **4.1 Preview vào list + dải mini** — `ShotDex/Features/Settings/PhotoWidgetSettingsScreen.swift`, `PhotoWidgetPreview.swift` (D1)
- [ ] **4.2 4 tab, chú thích một dòng** — `PhotoWidgetSettingsScreen.swift` (D2)
  - Kiểm tra: `/screens widget-settings` iPhone 26.5 + 18.6, iPad, Duo trong/ngoài; `design-parity`.

### 5. Cỡ to
- [ ] **5.1 Family mới + preview** — `ShotDexWidget/PhotoWidgets.swift`, `PhotoWidgetPreview.swift` (D9)
- [ ] **5.2 Bố cục cỡ cao 2 kiểu + lựa chọn trong design** — `WidgetShared/PhotoWidgetFace.swift`, `PhotoWidgetSettings.swift` (D10)
- [ ] **5.3 On This Day cỡ cao / Extra Large** — `ShotDexWidget/OnThisDayWidget.swift` (D11)
  - Kiểm tra: sim-shot Duo trong + iPad.

### 6. Kết
- [ ] `/verify FS-08.04`, review 2 vòng (code + UI), `~/.claude/tools/sim-clean`.

## Ngoài phạm vi
- Gallery mẫu khi tạo design (D2 bỏ).
- Nút ↻ đổi ảnh ngay trên widget (D7 bỏ).
- "Đổi ảnh mỗi ngày lúc … giờ".
