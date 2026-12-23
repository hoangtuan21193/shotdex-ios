# Tạo video nhanh (Quick Video) — plan thực thi

> Chốt ngày 2026-12-11, sau 3 vòng · nguồn: .planboard/quick-video/plan.json · vì sao: DECISIONS.md

## Nguyên tắc
- Theo `docs/PROCESS.md`: intent (đã cập nhật) → `/spec` FS-12.19 → board trên 4 canvas → code, mỗi AC một commit → `/verify`.
- Một đường dựng, một đường xuất (A1): Quick Video sinh `VideoProject` thường, dùng player + export của Studio.
- Cần đi chệch một quyết định đã chốt: dừng, hỏi người dùng.

## Việc cần làm

### 0. Duyệt và spec
- [ ] **0.1 Duyệt intent** — `docs/_intents/2026-12-11-quick-video.md`
  - Xong khi: người dùng đổi `Trạng thái: accepted`, commit riêng.
- [ ] **0.2 Viết FS-12.19 Quick Video kèm AC** — `docs/02-functional-spec/FS-12-video-studio/19-quick-video.md`
  - Theo: D1–D11, A1–A7. Sửa luôn FS-12.08 §1 (nhạc CC0/CC-BY), FS-12.12 §2 (tự cắt theo nhịp chỉ cấm khi chèn trong Studio), FS-27 (Export qua `gateSave`), FS-26 (Quick Video chiếu TV).
  - Xong khi: mọi quyết định có ít nhất một AC "Cho / Khi / Thì" kèm cột chứng minh.
  - Kiểm tra: `/spec FS-12.19`
- [ ] **0.3 Board Quick Video trên 4 canvas** (iPhone, iPad, Duo trong + ngoài, Mac nếu áp dụng) — `docs/design/<device>/project/`
  - Theo: D1 (chrome ẩn / hiện, màn TV), D9 (hàng độ dài), D10.
  - Xong khi: mỗi thiết bị có board "chỉ video" và "đã chạm, hiện nút"; publish lên canvas.

### 1. Phần rẻ, giúp mọi người ngay (A5)
- [ ] **1.1 Studio mở ra đẹp sẵn** — `ShotDex/Features/VideoStudio/VideoStudioModel.swift`
  - Theo: D1. Project mới: crossfade 0,5 s mọi mốc, ảnh zoom/lướt xen kẽ.
  - Xong khi: test model: project 5 ảnh mới có 4 crossfade và effect khác `.none`.
  - Kiểm tra: `/test VideoStudioModelTests`
- [ ] **1.2 Make Video trong ⋯ album / smart album (cả album)** — `ShotDex/Features/Albums/AlbumDetailScreen.swift`, `SmartAlbumDetailScreen.swift`
  - Theo: D2. Lấy đủ id cả album, không chỉ trang đã tải.
  - Xong khi: album > 1 trang → số clip = số ảnh sau khi lọc (D9).
- [ ] **1.3 Thông báo lý do ở Beats** — `VideoBeatsPanel.swift`, `VideoStudioModel.swift` (applyCutToBeat)
  - Theo: A7.

### 2. Bộ sinh (Domain, có test)
- [ ] **2.1 `QuickVideoGenerator`** — `ShotDex/Domain/Video/QuickVideoGenerator.swift` + test
  - Theo: D6 (ảnh = 2/4/8 nhịp, ≥ 1,6 s; mốc trên lưới; chậm → crossfade, nhanh → cắt thẳng; không nhạc 3 s), D7 (zoom/lướt xen kẽ), D8 (video ≤ 5 s giữ cả, dài hơn ~1/3, 4–10 s, đoạn giữa, tròn theo nhịp, tắt tiếng gốc khi có nhạc), D9 (gom ảnh liên tiếp / gần giống giữ 1, không hai tấm giống liền nhau; Ngắn · 1 phút · 3 phút · Tất cả ảnh; lấy mẫu đều theo thời gian; nhạc nối bài + mờ giữa bài), D1 (thẻ tên album + ngày mở đầu, kết mờ dần), D10 (tỉ lệ theo đa số; TV luôn 16:9).
  - Xong khi: test với BPM cố định, danh sách ảnh giả (burst id, giờ chụp) cho từng luật.
  - Kiểm tra: `/test QuickVideoGeneratorTests`

### 3. Màn Quick Video
- [ ] **3.1 Màn video phủ kín, chrome ẩn / chạm để hiện** — `ShotDex/Features/VideoStudio/QuickVideo/`
  - Theo: D1, D3 (không nháp nếu không Export/Edit), A2 (đổi lựa chọn dựng lại ~0,3 s, huỷ lần cũ), A3 (Export qua `gateSave`).
  - Xong khi: ảnh chụp iPhone/iPad/Duo khớp board ≤ 2pt; Edit in Studio mở đúng project.
  - Kiểm tra: `/build`, `/screens quick-video`, agent `design-parity`
- [ ] **3.2 Chiếu TV** — `ShotDex/App/ExternalDisplay/`, màn Quick Video
  - Theo: D1, D10, A4. TV chỉ video 16:9 theo độ phân giải TV; nút ở điện thoại.
  - Kiểm tra: màn ngoài trên simulator (FS-26 recipe)

### 4. Nhạc
- [ ] **4.1 4–6 bài CC0 + CC-BY, file PROVENANCE, nhịp tính sẵn** — `ShotDex/Resources/Music/`
  - Theo: D5. Đọc lại giấy phép từng bài trước khi thêm; tránh YouTube Audio Library, Pixabay.
- [ ] **4.2 Trang ghi tên tác giả** — `ShotDex/Features/Settings/`
- [ ] **4.3 Nhạc từ app Nhạc** — `ShotDex/Data/Sources/ImportedMusicStore.swift`, `VideoMusicPanel.swift`, Info.plist, privacy manifest
  - Theo: D4. Bài khoá / streaming → thông báo rõ; bài dùng được chép vào My Music.
  - Kiểm tra: agent `privacy-manifest`; máy thật cho bài DRM (sim không có thư viện Nhạc)

### 5. Kiểm
- [ ] **5.1 `/verify FS-12.19`**, hai vòng review agent (code + UI) trước commit cuối.

## Ngoài phạm vi
- Nhắm chuyển động vào chủ thể bằng Vision (D7, để sau).
- Hàng chọn kiểu Smooth / Punchy / Cinematic (D11).
- Nút Make Video trên thanh chọn (D2 — thanh chọn giữ nguyên).
- Mua gói nhạc bản quyền (D5).
