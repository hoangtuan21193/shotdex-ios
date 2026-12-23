# Tạo video nhanh (Quick Video) — các quyết định

Chốt 2026-12-11 sau 3 vòng. Nguồn: `.planboard/quick-video/plan.json`, intent `docs/_intents/2026-12-11-quick-video.md`.

| ID | Quyết định | Kết quả | Lựa chọn |
|---|---|---|---|
| D1 | Bấm tạo video xong, người dùng thấy gì đầu tiên? | OK | Màn nhanh riêng + Studio đẹp sẵn |
| D2 | Lệnh tạo video đặt ở đâu? | OK | Chỉ menu album, thanh chọn giữ như cũ |
| D3 | Đóng màn nhanh mà không Export hay Edit, có lưu lại thành nháp không? | OK | đề xuất |
| D4 | "Nhạc trong máy" gồm những gì? | OK | Files + app Nhạc |
| D5 | Có kèm sẵn vài bài nhạc miễn phí bản quyền trong app không? | OK | CC0 + CC-BY có ghi tên, 4–6 bài |
| D6 | Có nhạc thì ảnh đổi nhanh hay chậm? | OK | Tự theo nhịp độ bài |
| D7 | Ảnh tĩnh chuyển động kiểu gì? | OK | Zoom / lướt nhẹ, xen kẽ |
| D8 | Video trong album lấy đoạn nào, giữ tiếng không? | OK | đề xuất |
| D9 | Album rất nhiều ảnh thì video dài bao nhiêu? | OK | Ngắn · 1 phút · 3 phút · Tất cả ảnh |
| D10 | Khung video ngang, dọc hay vuông? | OK | đề xuất |
| D11 | Có hàng chọn 'kiểu' video (Smooth / Punchy / Cinematic) không? | OK | đề xuất |

## D1 — Bấm tạo video xong, người dùng thấy gì đầu tiên?
- **Chốt:** Màn nhanh là video phủ kín màn hình như lúc xem ảnh ở màn chi tiết: mở ra chỉ có video đang phát, không nút. Chạm một lần thì hiện nút (Back, Edit in Studio, AirPlay, dải Nhạc · Độ dài · Tỉ lệ, Export), chạm lần nữa hoặc vài giây không đụng thì ẩn hết. Chiếu lên Apple TV (AirPlay hoặc phản chiếu màn hình) thì TV chỉ hiện video, khung 16:9 theo độ phân giải của TV, nút vẫn nằm trên điện thoại. Export mới ra file, như Memories.
- **Vì sao:** Bạn đoán đúng: Memories của Apple không phải file video, nó được dựng tại chỗ khi xem nên mở ra là phát ngay; khi bạn bấm Chia sẻ, Apple mới dựng thành file. Nhạc của Memories là kho nhạc Apple tự có bản quyền và Apple Music (Apple được phép, app khác thì không). Màn nhanh của ShotDex làm y như vậy: xem tại chỗ, Export mới ra file.
- **Đã cân nhắc:** Chỉ cho Studio mở ra đẹp sẵn (Người dùng phổ thông vẫn rơi vào bàn dựng, Muốn thêm nhạc vẫn phải tìm trong công cụ)
- **Lịch sử:** vòng 1 — Hỏi thêm: "kiểu Memories của Apple được không… hình như nó không xuất ra video"; vòng 2 — Sửa: "full màn hình như xem ảnh… share lên Apple TV dùng độ phân giải và tỉ lệ TV… ẩn hết nút, chạm để hiện"; vòng 3 — OK.

## D2 — Lệnh tạo video đặt ở đâu?
- **Chốt:** Một dòng Make Video trong menu ⋯ của album / smart album, làm cả album không cần chọn. Thanh chọn giữ như cũ; Create → Create Video từ ảnh đã chọn cũng mở màn nhanh.
- **Vì sao:** Hôm nay lệnh nằm trong ⋯ → Create → Create Video và phải chọn ảnh trước, nên hầu như không ai thấy.
- **Đã cân nhắc:** Thanh chọn + menu album (Thanh chọn thêm một nút)
- **Lịch sử:** vòng 1 — chọn khác đề xuất: chỉ menu album; vòng 2 — OK.

## D3 — Đóng màn nhanh mà không Export hay Edit, có lưu lại thành nháp không?
- **Chốt:** Không lưu. Chỉ Edit in Studio hoặc Export mới ghi vào Video Projects.
- **Vì sao:** Lưu mọi lần thì danh sách Video Projects đầy bản nháp thử; không lưu thì lỡ tay đóng phải tạo lại (vài giây).
- **Lịch sử:** vòng 1 — OK (mặc định).

## D4 — "Nhạc trong máy" gồm những gì?
- **Chốt:** Files (như hôm nay) và app Nhạc: bài đã tải về máy và không khoá thì dùng được, được chép vào My Music. Bài khoá thì báo rõ lý do, không lặng im. Phải xin thêm quyền truy cập Nhạc lần đầu.
- **Vì sao:** Người dùng phổ thông giữ nhạc trong app Nhạc, không phải trong Files. Nhưng bài Apple Music nghe trực tuyến bị Apple khoá, app không đọc được; người đăng ký Apple Music sẽ hay gặp thông báo này.
- **Đã cân nhắc:** Chỉ Files (để app Nhạc sau) (Người không có file nhạc trong Files thì không có nhạc)
- **Lịch sử:** vòng 1 — OK (mặc định).

## D5 — Có kèm sẵn vài bài nhạc miễn phí bản quyền trong app không?
- **Chốt:** Bắt đầu bằng 4–6 bài miễn phí hợp lệ cho app trả phí: CC0 (vd. kho FreePD) và CC-BY (vd. Kevin MacLeod / Incompetech) có ghi tên tác giả trong app. Mỗi bài lưu giấy phép + nguồn trong repo. Mặc định vẫn Không nhạc. Sau này muốn kho lớn hơn thì mua gói bản quyền.
- **Vì sao:** Các app khác có nhạc free theo ba cách: (1) tự mua bản quyền cả kho nhạc (CapCut, InShot, Splice — tốn tiền, có hợp đồng); (2) dùng nhạc phạm vi công cộng CC0 — dùng mọi nơi, kể cả app trả phí, không cần ghi tên; (3) dùng nhạc CC-BY — dùng được trong app trả phí, chỉ cần ghi tên tác giả ở trang Giới thiệu. Không dùng được: thư viện âm thanh YouTube (chỉ cho video YouTube), Pixabay (cấm đóng gói thành kho nhạc trong app khác), nhạc tải từ mạng không rõ giấy phép.
- **Đã cân nhắc:** Chỉ CC0, 3 bài (Ít bài, chất lượng không đều); Mua gói bản quyền (Tốn tiền, có hợp đồng, phải đọc kỹ điều khoản cho app)
- **Lịch sử:** vòng 1 — Hỏi thêm: "app khác có nhạc free lấy ở đâu… nhạc free dùng trong app trả phí được"; vòng 2 — OK.

## D6 — Có nhạc thì ảnh đổi nhanh hay chậm?
- **Chốt:** Tự theo nhịp độ bài: mỗi ảnh dài 2, 4 hoặc 8 nhịp, chọn số nhỏ nhất cho ảnh ≥ 1,6 s (bài 96 nhịp/phút → 2,5 s mỗi ảnh). Ảnh luôn đổi đúng nhịp. Nhạc chậm thì chuyển mờ, nhạc nhanh thì cắt thẳng. Không nhạc: 3 s mỗi ảnh, chuyển mờ.
- **Vì sao:** Đây là cảm giác chính của video. Đổi quá nhanh thì không kịp xem ảnh; quá chậm thì không thấy khớp nhạc.
- **Đã cân nhắc:** Thêm nút Nhanh · Vừa · Chậm (Thêm một hàng chọn dưới video)
- **Lịch sử:** vòng 1 — OK (mặc định).

## D7 — Ảnh tĩnh chuyển động kiểu gì?
- **Chốt:** Zoom vào / ra xen kẽ, ảnh ngang thì có lúc lướt ngang nhẹ. Nhắm vào chủ thể (máy tự tìm) để bản sau.
- **Vì sao:** Đứng yên thì như slideshow; zoom ngẫu nhiên có thể lướt khỏi chủ thể.
- **Đã cân nhắc:** Nhắm vào chủ thể ngay từ đầu (Phải phân tích từng ảnh trước khi phát, Album lớn chờ lâu)
- **Lịch sử:** vòng 1 — OK (mặc định).

## D8 — Video trong album lấy đoạn nào, giữ tiếng không?
- **Chốt:** Đoạn lấy từ video theo độ dài của nó: video ngắn (≤ 5 s) giữ cả; dài hơn lấy khoảng một phần ba, tối thiểu 4 s, tối đa 10 s, ở đoạn giữa. Có nhạc thì làm tròn theo nhịp và tắt tiếng gốc; không nhạc thì giữ tiếng.
- **Vì sao:** Lấy 1–2 s thì video lướt qua quá nhanh, không kịp hiểu cảnh; lấy cả thì phim dài và một clip dài chiếm hết.
- **Lịch sử:** vòng 1 — Sửa: "video dài hơn tuỳ độ dài mỗi video, 1–2 s nhanh quá"; vòng 2 — OK.

## D9 — Album rất nhiều ảnh thì video dài bao nhiêu?
- **Chốt:** Có lựa chọn độ dài: Ngắn ~30 s · ~1 phút · ~3 phút · Tất cả ảnh (để ngồi xem cả album con trên TV). Mặc định Ngắn. Mọi mức đều bỏ ảnh chụp liên tiếp / gần giống, chỉ giữ tấm đẹp nhất, không để hai tấm giống nhau liền nhau. Nhạc hết trước video thì nối sang bài kế, mờ dần giữa hai bài. Luôn hiện 'Dùng 180 / 240 ảnh · 9 phút 30'.
- **Vì sao:** 200 ảnh × 3 s = 10 phút, không ai xem hết. Nhưng tự bỏ ảnh thì người dùng có thể thấy thiếu tấm mình thích.
- **Đã cân nhắc:** Ngắn ~30 s · Tất cả (Không có mức giữa)
- **Lịch sử:** vòng 1 — Sửa: "không hiện 2 ảnh cùng khung hay ảnh chụp liên tiếp liền nhau"; vòng 2 — Sửa: "phải có lựa chọn độ dài hoặc dùng full ảnh album… share lên TV xem cùng vợ ảnh con"; vòng 3 — OK.

## D10 — Khung video ngang, dọc hay vuông?
- **Chốt:** Trên điện thoại: tự chọn theo đa số ảnh (ngang rõ rệt → 16:9, còn lại 9:16 nền mờ), một nút nhỏ để đổi. Đang chiếu lên TV: luôn 16:9 theo TV, ảnh dọc có nền mờ hai bên.
- **Vì sao:** Sai khung thì ảnh có viền đen lớn.
- **Lịch sử:** vòng 3 — OK (thêm 16:9 khi chiếu TV, theo D1).

## D11 — Có hàng chọn 'kiểu' video (Smooth / Punchy / Cinematic) không?
- **Chốt:** Không có ở bản đầu. Nhạc quyết định cảm giác (chậm → chuyển mờ, nhanh → cắt thẳng).
- **Vì sao:** Người dùng không biết 'Punchy' là gì tới khi thử; kiểu và nhạc lại giẫm lên nhau.
- **Lịch sử:** vòng 1 — OK (mặc định).

## Claude tự quyết

- **A1 Một đường dựng, một đường xuất:** Màn nhanh tạo ra project thường, phát và xuất bằng đúng máy của Studio.
- **A2 Đổi lựa chọn thì phát lại:** Đổi Nhạc / Độ dài / Tỉ lệ thì dựng lại sau ~0,3 s và phát từ đầu; lần dựng cũ bị huỷ.
- **A3 Mua một lần (FS-27):** Hết thời gian dùng thử vẫn xem trước được; Export mở màn mua như Studio.
- **A4 Màn hình ngoài:** Màn nhanh CÓ chiếu ra TV / màn ngoài: chỉ video, 16:9 theo TV (xem D1). Studio vẫn như cũ.
- **A5 Thứ tự làm:** Trước: Studio mở ra đẹp sẵn + lệnh Make Video. Sau: màn nhanh, nhạc kèm, app Nhạc.
- **A6 Quy trình:** Chốt board này → sửa intent → /spec FS-12.19 → vẽ board trên 4 canvas → code từng tiêu chí.
- **A7 Sửa lỗi nhỏ ở Studio thấy khi review:** Nút Cut to Beat mờ thì nói lý do (đang tìm nhịp…); Apply không đủ điều kiện thì báo, không lặng im.
