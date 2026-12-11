# Intent: Tạo video nhanh từ ảnh hay album — tự chuyển cảnh, tự chuyển động, bắt nhịp nhạc

| Trường | Giá trị |
|---|---|
| Tác giả | user + Claude (review 2026-12-11) |
| Ngày | 2026-12-11 |
| Trạng thái | accepted (2026-12-11) |
| Tiến độ | **gần xong** (2026-12-12) — spec FS-12.19, 9/20 AC xanh (AC-3·4·5·6·7·12·16·19·20); một phần: AC-1·2·8·9·10·11·13·17·18 (đo thời gian, nhãn/dựng lại trên màn, nháp trong Video Projects, Duo/iPad đo ≤ 2pt); chưa có: AC-14·15 (cần máy thật) |
| Nguồn | phản hồi người dùng: "phần lớn người dùng phổ thông, ban đầu phải tạo được video nhanh nhất" |
| Spec sinh ra từ đây | [FS-12.19 Quick Video](../02-functional-spec/FS-12-video-studio/19-quick-video.md) |

## Problem — vấn đề

Video Studio hiện là một bàn dựng chuyên nghiệp (timeline nhiều lane, look, scope, ducking, phụ đề…). Người dùng
phổ thông chỉ muốn: chọn mấy tấm ảnh hoặc một album → ra một video đẹp có nhạc. Hôm nay họ **không làm được việc
đó nhanh**, và phần lớn không biết là làm được.

Bằng chứng (đọc code 2026-12-11, ba agent review: `ux-reviewer`, `prior-art`, `challenger`):

- **~20 lần chạm** từ một album 5 ảnh tới video đã lưu có chuyển cảnh + nhạc + cắt theo nhịp: Select → ⋯ → Select All
  → ⋯ → Create → Create Video → Music → Add Music from Files… → chọn file → ✓ → chạm băng nhạc → Beats → chờ
  "Finding beats…" → Cut Clips to Beat → chọn Every Bar → Apply → ✓ → chạm từng mốc cắt → chọn chuyển cảnh →
  Apply to All → Export → chọn preset. Thêm ~4 chạm nếu muốn ảnh chuyển động (Motion).
- **Project mới mở ra trơ trụi**: mọi ảnh 3 s (`VideoProjectModels.swift:278`), không chuyển cảnh
  (`VideoBoundaryTransition` mặc định `.none`; `defaultCrossfade` có sẵn ở `:315` nhưng không dùng), không chuyển động
  (`effect = .none`), không nhạc. Khung đầu tiên người dùng thấy là slideshow cắt cứng, im lặng, giữa một bàn dựng.
- **Không có lối "cả album thành video"**: album chỉ dựng từ `selectedIds` (`AlbumDetailScreen.swift:460`,
  `SmartAlbumDetailScreen.swift:716`); Create Video nằm hai tầng trong ⋯ (`CommandCatalog.swift:576`).
- **Nhạc chỉ từ Files** (`VideoStudioScreen.swift:289`). Người dùng phổ thông có bài hát trong app Nhạc, không có
  file trong Files → ngõ cụt. Không có nhạc đi kèm (FS-12.08 §1).
- **Bắt nhịp chỉ là "dời cut sẵn có"**: Cut to Beat đẩy từng mốc cắt hiện có về ô nhịp gần nhất
  (`CutToBeatMath.swift:68–93`); không đặt nhịp độ đổi ảnh theo nhạc. FS-12.12 §2 cố ý loại "tự cắt theo nhịp".
  Nút bị mờ không lý do khi đang tìm nhịp; Apply không đủ điều kiện thì im lặng (`VideoStudioModel.swift:4229`).
- **Từ chuyên môn ngay màn đầu**: Look, Beats, Ducking, Offset, Every Bar, 4/4, BPM, Fit/Fill, tên preset xuất.
- Không giới hạn số ảnh: chọn 200 ảnh → phim 10 phút ảnh tĩnh, không cảnh báo (`SelectionCreateGate.swift:27`).

Ai bị ảnh hưởng: mọi người dùng không phải dân dựng phim — đa số. Mức độ: tính năng lớn nhất của app gần như vô
hình với họ.

## Proposed outcome — kết quả mong muốn

- Từ **một album** (hoặc một nhóm ảnh/video đã chọn) tới **video đang phát có nhạc** trong **≤ 3 chạm**, tới video
  đã lưu vào Ảnh trong **≤ 5 chạm**.
- Video đầu tiên đã "đẹp sẵn": ảnh có chuyển động nhẹ, có chuyển cảnh giữa các cảnh, độ dài hợp lý, đúng tỉ lệ khung
  với đa số ảnh.
- **Nhạc là tuỳ chọn.** Người dùng chọn được nhạc **có trong máy**; có nhạc thì ảnh đổi **đúng nhịp** nhạc, và độ dài
  mỗi ảnh theo nhịp độ bài.
- Vài lựa chọn nhỏ đặt **dưới** bản xem trước (nhạc, độ dài, tỉ lệ), đổi là xem lại ngay — không phải wizard nhiều bước.
- Người cần thì **"Edit in Studio"** mở đúng project đó trong bàn dựng đầy đủ — mọi thứ máy tự làm là dữ liệu thường,
  sửa được hết. Người dùng chuyên nghiệp không mất gì.

## Affected users and systems — phạm vi ảnh hưởng

- **Màn hình:** thanh chọn (Library, album, smart album, PhotoList), menu ⋯ của album/smart album, màn mới "Quick
  Video", Video Studio (nhận project dựng sẵn; nhạc thêm nguồn), Creations.
- **Thiết bị:** iPhone · iPad · Duo trong · Duo ngoài (luật "phone có mọi tính năng của iPad"); Mac theo FS-18 nếu
  Video Studio có ở Mac. Màn ngoài (FS-26): quyết định có chiếu bản xem trước hay không.
- **Code:** Domain (bộ sinh project thuần: thời lượng theo nhịp, chuyển cảnh, chuyển động — có test), Data (nguồn nhạc
  mới nếu thêm thư viện Nhạc), Features (màn mới, lối vào), tái dùng `BeatDetector`, `CutToBeatMath`, pipeline render
  và export sẵn có. Không đụng ShotDexKit ngoài việc đã có.
- **Dữ liệu đã lưu:** không đụng `photo_metadata`. Project sinh ra là `VideoProject` thường, lưu như nháp (FS-12.18)
  chỉ khi người dùng bấm Edit in Studio hoặc Export. App chưa phát hành — không migration.
- **Spec cần sửa:** FS-12.08 §1 (nhạc đi kèm CC0 nếu chọn), FS-12.12 §2 (câu "không tự cắt theo nhịp" chỉ áp cho chèn
  trong studio), FS-27 (Export của Quick Video đi qua `gateSave`).

## Constraints — ràng buộc

- **Một đường dựng, một đường xuất**: Quick Video là lớp vỏ mỏng sinh ra `VideoProject` thường; không có engine xem
  trước hay export thứ hai (FS-12 "Quy tắc chung").
- **Nhạc hợp pháp**: chỉ file người dùng có quyền, hoặc kho CC0/có giấy phép kèm nguồn gốc ghi trong repo. Không tải từ
  YouTube/stream. Bài Apple Music streaming/DRM không đọc được (`assetURL == nil`) → phải nói rõ, không im lặng.
- **Trên máy, không mạng**: tìm nhịp, chọn chuyển động chạy cục bộ.
- Bản xem trước tự phát phải huỷ lần dựng trước khi đổi lựa chọn; không phình đĩa/bộ nhớ ở album lớn (55k ảnh, ảnh
  iCloud proxy — Optimize Storage).
- Tier D, DESIGN.md: `theme.tools`, một nút cam duy nhất (Export). Board trên cả 4 canvas **trước** code.
- Mua một lần (FS-27): hết thử thì xem trước được, Export mở màn mua.
- Không test bằng ảnh có mặt người.

## Open questions — câu hỏi còn treo

Không còn. 11 câu đã chốt qua planboard 3 vòng (2026-12-11) — chi tiết và lịch sử:
`.planboard/quick-video/DECISIONS.md`, việc cần làm: `.planboard/quick-video/PLAN.md`. Tóm tắt:

1. **Màn nhanh riêng kiểu Memories** + Studio mở ra đẹp sẵn. Video phủ kín như xem ảnh ở màn chi tiết, không nút;
   chạm một lần hiện Back · Edit in Studio · AirPlay · Nhạc · Độ dài · Tỉ lệ · Export. Xem tại chỗ, Export mới ra file.
   Mở đầu tên album + ngày, kết mờ dần. Chiếu Apple TV: TV chỉ video, 16:9 theo độ phân giải TV.
2. **Lối vào:** chỉ thêm Make Video vào menu ⋯ của album / smart album (cả album); thanh chọn giữ như cũ,
   Create Video từ ảnh đã chọn cũng mở màn nhanh.
3. **Nháp:** đóng không Export / Edit thì không lưu.
4. **Nhạc trong máy:** Files + app Nhạc (bài đã tải, không khoá; bài khoá báo rõ).
5. **Nhạc kèm:** 4–6 bài CC0 + CC-BY (ghi tên tác giả trong app), mặc định Không nhạc.
6. **Nhịp:** tự theo nhịp độ bài — mỗi ảnh 2/4/8 nhịp, ≥ 1,6 s, đổi đúng nhịp; chậm chuyển mờ, nhanh cắt thẳng.
7. **Chuyển động:** zoom / lướt nhẹ xen kẽ; nhắm chủ thể để sau.
8. **Video trong album:** ≤ 5 s giữ cả, dài hơn lấy ~1/3 (4–10 s) đoạn giữa; có nhạc thì tắt tiếng gốc.
9. **Độ dài:** Ngắn ~30 s · ~1 phút · ~3 phút · Tất cả ảnh (xem album con trên TV); gom ảnh chụp liên tiếp / gần
   giống giữ một, không để hai tấm giống liền nhau; nhạc nối bài; luôn hiện "Dùng N / M ảnh · thời lượng".
10. **Tỉ lệ:** theo đa số ảnh, nút nhỏ để đổi; chiếu TV luôn 16:9.
11. **Không** có hàng chọn kiểu (Style).

Đổi so với bản nháp đầu: màn nhanh **có** chiếu TV (trước đề xuất không).

---

_Khi được duyệt: commit riêng một commit, rồi chạy `/spec` để sang giai đoạn Design._
