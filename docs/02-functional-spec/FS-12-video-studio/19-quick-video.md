# FS-12.19 — Quick Video: album thành video có nhạc trong vài chạm

`FS-12.19` · tier D · `ShotDex/Features/VideoStudio/QuickVideo/` (mới) · `Domain/Video/` (bộ sinh — mới)
· `Data/Sources/ImportedMusicStore.swift` · test `QuickVideoGeneratorTests` (mới) · cập nhật 2026-12-11

> **Đã bỏ trên mọi thiết bị từ 2026-12-27** (người dùng: "bỏ luôn quick video", [intent](../../_intents/2026-12-26-library-focus.md)). Không có lối vào và không có gì
> thay thế: ShotDex không tạo video. Tài liệu ở lại tới khi code bị xoá.

**Một câu:** từ một album, một chạm ra video phủ kín màn đang phát — ảnh chuyển động, có chuyển cảnh, đổi đúng nhịp
nhạc nếu có nhạc — rồi Export ra Ảnh, chiếu lên TV, hoặc mở trong Studio để sửa tiếp.

Nguồn: [intent 2026-12-11-quick-video](../../_intents/2026-12-11-quick-video.md) · quyết định D1–D11, A1–A7 trong
`.planboard/quick-video/DECISIONS.md` (chốt 2026-12-11, 3 vòng). Nhịp: [12](12-beats.md). Nháp: [18](18-drafts.md).
Xuất: [10b](10b-export.md), [16](16-export-presets.md). Màn ngoài: [FS-26](../FS-26-external-display.md). Mua: [FS-27](../FS-27-one-time-purchase/).

## 1. Người dùng cần gì

Người chụp có album "Con — tháng 11" 240 ảnh. Muốn bấm một cái là xem được một cuốn phim có nhạc, đưa vợ xem trên TV,
hoặc lưu 30 s để gửi. Hôm nay mất ~20 chạm và phải hiểu timeline, Beats, Cut to Beat, transition từng mốc.

## 2. Phạm vi

**Có:** lệnh **Make Video** trong menu ⋯ của album và smart album (cả album); Create Video từ ảnh đã chọn cũng mở màn
này; màn video phủ kín, chrome ẩn; Nhạc · Độ dài · Tỉ lệ; Export; Edit in Studio; AirPlay / màn ngoài 16:9; nhạc
từ Files, app Nhạc và 4–6 bài đi kèm; Studio mở từ lối cũ cũng đã có chuyển cảnh và chuyển động.

**Cố ý không có:**
- Hàng chọn kiểu (Smooth / Punchy / Cinematic) — nhạc quyết định cảm giác (D11).
- Chuyển động nhắm vào chủ thể — bản sau, cùng chỗ trong bộ sinh (D7).
- Nút trên thanh chọn — thanh chọn giữ nguyên (D2).
- Sửa từng clip ở màn này — đó là việc của Studio.

## 3. Màn hình

Nền đen tràn viền (tầng D, `theme.tools.background`), không thanh trạng thái khi chrome ẩn. Board: hàng Quick Video
trên mỗi canvas — iPhone `PH_QV_Playing` · `PH_QV_Chrome`, iPad `IP_QV_*`, Duo trong `DI_QV_*`, Duo ngoài `DC_QV_*`,
màn ngoài `IP_ExternalScreen` content `quickVideo`. **Board chưa vẽ** — vẽ trước khi code (luật design đi trước).

| Trạng thái | Điều kiện | Hiển thị |
|---|---|---|
| đang dựng | vừa mở, chưa có khung đầu | ảnh đầu của album tràn khung + vòng quay nhỏ giữa đáy; không nút |
| đang phát | bình thường | chỉ video. Mở đầu: tên album + khoảng ngày trên ảnh đầu ~2 s; cuối: mờ về đen 1 s |
| chrome | chạm một lần | trên: ‹ Back · Edit in Studio · AirPlay. Dưới: dòng "Dùng 12 / 240 ảnh · 0:31", hàng Nhạc · Độ dài · Tỉ lệ, nút cam **Export**. Tự ẩn sau 3 s không chạm, hoặc chạm lần nữa |
| hết | phát xong | dừng ở khung đen cuối + nút ↻ Phát lại; chrome hiện |
| lỗi | không dựng được clip nào | "Couldn't load these photos. They may still be in iCloud." + Back |
| quyền `.limited` | album lọc theo ảnh được phép | dựng từ phần được phép; dòng "Dùng N / M" đếm theo phần đó |

- **Một nút cam duy nhất** là Export (DESIGN.md §3.1). Mọi chữ khác trắng / trắng mờ theo `theme.tools`.
- Hàng Nhạc mở danh sách: Không nhạc · các bài đi kèm · My Music · "From Files…" · "From Music…".
- Hàng Độ dài: **Short ~30 s · 1 min · 3 min · All Photos**. Hàng Tỉ lệ: 9:16 · 1:1 · 16:9.
- Đổi một lựa chọn → dựng lại sau 0,3 s, lần dựng cũ huỷ, phát từ đầu (A2).

## 4. Bộ sinh — từ album ra project

Đầu vào: danh sách ảnh/video theo giờ chụp, bài nhạc (tuỳ chọn) kèm lưới nhịp, độ dài, tỉ lệ. Đầu ra: một project Studio
thường — không có kiểu dữ liệu riêng (A1).

- **Gom trùng (D9):** ảnh cùng burst, hoặc chụp cách nhau < 3 s và trông gần giống → một nhóm, giữ một tấm: đã thả tim,
  rồi nét nhất. Hai tấm gần giống không bao giờ đứng liền nhau. Bản đầu (2026-12-11): "trông gần giống" = cùng chiều
  dọc/ngang — phép đo giống nhau của Duplicates (Vision) để sau, vì simulator không đo được và đo cả album tốn thời gian
  trước khung đầu; độ nét chưa đo (giữ tấm đầu nhóm).
- **Bài không có nhịp đều:** vẫn phát làm nhạc, tiếng gốc video vẫn tắt; ảnh đổi theo thời lượng như Không nhạc.
- **Lấy mẫu:** đủ độ dài thì giữ hết; thiếu chỗ thì lấy đều theo giờ chụp — luôn có ảnh đầu và ảnh cuối album.
- **Thời lượng ảnh (D6):** có nhạc → n nhịp, n ∈ {2, 4, 8} nhỏ nhất cho ≥ 1,6 s, mốc cắt nằm trên lưới nhịp (cả Offset).
  Không nhạc → 3,0 s. Short/1 min/3 min co thời lượng tới sàn 1,2 s rồi mới bớt ảnh; All Photos không bớt ảnh.
- **Video (D8):** nguồn ≤ 5 s giữ cả; dài hơn lấy 1/3 nguồn kẹp 4–10 s, ở giữa nguồn; có nhạc thì làm tròn xuống số nguyên
  nhịp (cả video ngắn — mốc cắt luôn trên nhịp) và tắt tiếng gốc; không nhạc giữ tiếng.
- **Chuyển cảnh:** nhạc < 105 BPM → mờ chồng 0,5 s; ≥ 105 → cắt thẳng. Không nhạc → mờ chồng 0,5 s.
- **Chuyển động (D7):** ảnh luân phiên Zoom In · Zoom Out; ảnh ngang thì mỗi tấm thứ ba là Pan Left / Pan Right xen
  kẽ. Không Shake, không Blur. Video không chuyển động.
- **Tỉ lệ (D10):** ≥ 60 % ảnh ngang → 16:9, còn lại 9:16; ảnh khác tỉ lệ khung thì Fit trên nền mờ của chính nó.
- **Nhạc dài hơn video:** mờ ra 1 s ở cuối video. **Video dài hơn nhạc:** nối sang bài kế trong danh sách đi kèm,
  mờ chồng 2 s, lưới nhịp theo bài mới. Bài từ Files / app Nhạc (không có "bài kế") → phát lại
  chính bài đó từ đầu, mờ chồng 2 s (chốt 2026-12-11). Bài ngắn hơn 8 s không dùng làm nhạc (lặp vài giây
  một lần không ra nhạc) — như Không nhạc. Số nhịp mỗi ảnh và kiểu chuyển cảnh theo tempo bài đầu; mốc cắt theo lưới
  của bài đang phát.
- **Video quá ngắn:** video ngắn hơn 1 s, hoặc (có nhạc) ngắn hơn một nhịp cộng chuyển cảnh, bị bỏ — không giữ được mốc
  cắt trên lưới. Mờ chồng luôn tính như lúc phát (không quá nửa clip ngắn hơn), nên độ dài hiển thị = độ dài phát.

## 5. Hành vi

- **Make Video** (menu ⋯ album / smart album) mở màn này với **cả album**, kể cả phần chưa tải trang. Album < 2 mục →
  dòng menu mờ. Create Video từ ảnh đã chọn (Library, PhotoList, album) cũng mở màn này, không mở thẳng Studio.
- **Edit in Studio:** lưu project thành nháp ([18](18-drafts.md)) rồi mở Studio với đúng project đó. Một chiều.
- **Export:** xuất bằng đường của Studio, preset theo tỉ lệ đang chọn, Fill; xong lưu vào Ảnh + ghi Video Projects.
  Hết dùng thử (FS-27) → Export mở màn mua; xem trước vẫn chạy (A3).
- **Back** không Export / Edit → **không** để lại nháp (D3), không hỏi.
- **Studio mở từ lối khác** (Creations, editor của một video) với project mới nhiều clip: mờ chồng 0,5 s ở mọi mốc và
  chuyển động luân phiên như §4 — không nhạc, không bắt nhịp.
- **Màn ngoài / AirPlay (D1, D10, A4):** có màn ngoài là video đổi sang **16:9 trên cả hai màn** — TV tràn khung,
  máy hiện bản ngang có viền trên dưới. Không dựng lại: tỉ lệ là phép sửa composition (`VideoStudioModel.setAspect`).
  Hàng Tỉ lệ, file Export, nháp Edit in Studio và dòng Video Projects vẫn theo **tỉ lệ người dùng chọn** (hoặc tỉ lệ
  suy từ ảnh). Rút cáp → về tỉ lệ đó, phát tiếp trên máy. Chrome chỉ ở máy. Đây là **ngoại lệ chỉ cho Quick Video**
  — Studio vẫn chiếu theo tỉ lệ project trên nền đen (FS-26 §4). Chốt 2026-12-11, đổi cùng ngày: dựng song song
  bản 9:16 cho máy và 16:9 cho TV cần hai phiên Studio, mà dịch vụ dựng chỉ có một phiên — người dùng chọn "cả hai
  cùng 16:9".
- **Slideshow (FS-02.04 §7)** vẫn giữ. Album giữ **cả hai** ở v1 (chốt 2026-12-11): Slideshow để
  xem lướt, dừng/tới lui từng ảnh; Make Video có nhạc, chuyển động, xuất được. Xem lại sau khi dùng.

## 6. Nhạc

- **Bài đi kèm (D5, làm 2026-12-12):** 6 bài CC BY 4.0 trong `Resources/Music` (AAC 160 kbps, ~25 MB), nguồn + câu ghi
  công nguyên văn ở `Resources/Music/CREDITS.md`, danh sách ở `MusicTrackCatalog` (Dreamer, Dream Culture — Calm; Montauk
  Point, Brightly Fancy — Upbeat; Born Of The Sky, Americana — Cinematic). Menu Nhạc: mục **Included Songs**, mỗi bài
  một dòng tên + tâm trạng. Lưới nhịp **không** tính sẵn lúc build: đọc lần đầu bài được chọn rồi nằm trong cache phân
  tích như bài Files; bài kế chỉ đọc khi video dài hơn bài trước.
- **Ghi công:** Settings › nút **Music Credits** dưới dòng phiên bản (sheet: câu ghi công từng bài, link trang bài, link
  giấy phép) — Settings không có mục About. Và video dùng bài đi kèm có chữ "Music" + câu ghi công **nguyên văn** của từng
  bài phát trong video, giữa khung trong 3 s cuối (lúc hình mờ ra đen); là overlay của project nên nằm trong file xuất và
  sửa/xoá được trong Studio. Danh sách bài kế dừng ở bài không đọc được, hoặc bài không có nhịp đều sau bài có nhịp.
- **From Music… (D4, code 2026-12-12, AC-14 chờ máy thật):** `MPMediaPickerController` (`MusicLibraryPicker`), ẩn bài chỉ
  trên mạng (`showsCloudItems = false`); bài có `hasProtectedAsset`/`isCloudItem`/không `assetURL` → câu bên dưới ("this iPhone"
  theo `UIDevice.model`); bài dùng được xuất ra .m4a (`AVAssetExportPresetAppleM4A`) rồi vào My Music. Chọn trong thư viện Nhạc; bài dùng được thì chép vào My Music như Files-import. Bài khoá hoặc chỉ
  có trên mạng → "This song is protected or streamed from Apple Music, so it can't be used in a video. Choose a song
  downloaded to this iPhone, or add one from Files." Lần đầu xin quyền Media & Apple Music; từ chối → hàng mờ + đường
  tới Settings.
- **Mac:** không có thư viện Nhạc theo kiểu này — chỉ Files + bài đi kèm. Make Video **không** lên Mac ở v1 — Mac theo sau (Claude chọn theo đề xuất, 2026-12-11).
- Sửa kèm: [08 §1](08-model-and-v1-limits.md) cho phép bài CC0/CC-BY có giấy phép trong repo; [12 §2](12-beats.md) "không
  tự cắt theo nhịp" chỉ áp cho chèn media trong Studio.

## 7. Dữ liệu

| | |
|---|---|
| Đọc | album (cả album, theo giờ chụp), cờ thả tim, burst, phép đo giống nhau của Duplicates; My Music; lưới nhịp (cache [12 §4](12-beats.md)) |
| Ghi | chỉ khi Edit in Studio / Export: project vào bảng nháp / Video Projects ([18](18-drafts.md)); file nhạc từ app Nhạc vào My Music |
| Lựa chọn nhớ lại | Độ dài, Nhạc gần nhất — theo máy, không theo album |
| Người dùng tự nhập? | không ghi gì vào `photo_metadata` |

## 8. Ràng buộc

| Mặt | Ràng buộc |
|---|---|
| Khung đầu | ≤ 1,5 s từ chạm Make Video tới khung đầu đang phát (album 240 ảnh, ảnh có sẵn trên máy) |
| Album lớn | chỉ nạp nguồn của ảnh được dùng; All Photos nạp dần, không giữ quá ~30 ảnh đã giải mã một lúc. All Photos **tối đa 1 000 mục**, lấy đều theo giờ chụp, dòng "Dùng 1 000 / 5 000" (chốt 2026-12-11) |
| iCloud | ảnh chưa về: chờ tối đa 3 s rồi bỏ qua và đếm vào "Dùng N / M"; không chặn phát |
| Thiết bị | iPhone 402×874 · iPad 1376×1032 · Duo trong 951×669 · Duo ngoài 466×678 (chrome tránh dải 84 bên phải) |
| iOS 26 vs trước | cùng tập lệnh; AirPlay bằng nút hệ thống cả hai nhánh |
| Truy cập | chạm để hiện chrome cũng là một nút VoiceOver "Show Controls"; giảm chuyển động → không zoom/pan, chỉ mờ chồng |

**Route UI (DEBUG):** `-ShotDexCreateVideoOpensStudio` cho Create Video / Make Video mở thẳng Studio như trước FS-12.19.
`Tools/ui-drive` tự thêm cờ này cho mọi script (95 route cũ đi vào Studio qua Create Video); route Quick Video thêm
`-ShotDexCreateVideoOpensQuickVideo` để tắt nó. `-ShotDexQuickVideoKeepsChrome` giữ chrome không tự ẩn.

## 9. Tiêu chí nghiệm thu

Album mẫu: 12 ảnh (3 ngang, 9 dọc) chụp cách nhau ≥ 1 phút + 1 video 20 s; burst 4 tấm; nhạc thử là click tổng hợp
96 BPM và 140 BPM viết trong test (không nhạc có bản quyền). Không ảnh có mặt người.

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | album mẫu, menu ⋯ của album | chạm **Make Video** | ≤ 1,5 s sau có video đang phát; không nút nào trên màn; dòng menu có ở album và smart album | một phần (2026-12-11): route `ShotDexUITests/scripts/quick-video-open.json` trên iPhone 17 26.5 — album thường mở và phát; smart album "Nikon Shots": ảnh `02_menu` có dòng Make Video, `03_quick_video` đang phát (`quick-video-smart-album.json`, 2026-12-12, nhìn bằng mắt — script không assert); 1,5 s chưa đo. Create Video từ 3 ảnh chọn trong Library: `quick-video-selection.json` trên 27.0 mở Quick Video (dòng ngày hiện; video đen vì lỗi sim 27.0) |
| AC-2 | đang phát, chrome ẩn | chạm một lần, rồi chờ 3 s | chrome hiện đủ Back · Edit in Studio · AirPlay · "Dùng N / M · thời lượng" · Nhạc · Độ dài · Tỉ lệ · Export (cam duy nhất); sau 3 s ẩn | một phần: cùng route, ảnh `05_length`/`07_end` (cờ DEBUG `-ShotDexQuickVideoKeepsChrome` giữ chrome vì XCUITest chờ app rảnh, mà video đang phát không bao giờ rảnh); 3 s ẩn chưa đo |
| AC-3 | nhạc 96 BPM, 12 ảnh, Short | sinh project | mốc cắt cách nhau 2,5 s (4 nhịp); mọi mốc cắt cách nhịp ≤ 1 khung; chuyển cảnh mờ chồng 0,5 s | `QuickVideoGeneratorTests.photosLandOnBars96` |
| AC-4 | nhạc 140 BPM | sinh project | mỗi ảnh 4 nhịp = 1,71 s; cắt thẳng, không chuyển cảnh | `QuickVideoGeneratorTests.fastMusicCutsStraight` |
| AC-5 | không nhạc, 12 ảnh | sinh project | mỗi ảnh 3,0 s, mờ chồng 0,5 s; chuyển động luân phiên Zoom In / Zoom Out, ảnh ngang thứ ba là Pan; không Shake/Blur | `QuickVideoGeneratorTests.noMusicDefaults`, `…reduceMotionKeepsPhotosStill` |
| AC-6 | burst 4 tấm (1 đã thả tim) + 2 ảnh chụp cách 1 s gần giống | sinh project | burst còn đúng tấm thả tim; cặp gần giống còn 1; không hai tấm cùng nhóm đứng liền nhau | `QuickVideoGeneratorTests.burstsKeepOneFavourite`, `…sampledLookAlikesNeverStandTogether` (phép đo giống nhau giả lập — sim trả hằng số) |
| AC-7 | video nguồn 4 s · 20 s · 60 s, nhạc 96 BPM | sinh project | 4 s → 3,75 s (6 nhịp); 20 s → 6,25 s ở giữa (1/3 = 6,67 tròn xuống 10 nhịp); 60 s → 10,0 s; tiếng gốc tắt; không nhạc: 4 s giữ cả 4,0 s | `QuickVideoGeneratorTests.videoSegmentsByLength`, `…shortVideosKeepTheGrid` |
| AC-8 | album 240 ảnh, không nhạc | chọn Short, rồi All Photos | Short: "Dùng N / 240 · 0:3x" ≤ 0:32, ảnh đầu và ảnh cuối album có mặt; All Photos: mọi ảnh sau gom trùng, không bớt; album 1 500 mục → "Dùng 1 000 / 1 500" | `QuickVideoGeneratorTests.lengthPresetsSampleEvenly` (nhãn trên màn: chưa có) |
| AC-9 | 70 % ảnh dọc | sinh project | 9:16; ảnh ngang Fit trên nền mờ; chọn 16:9 ở hàng Tỉ lệ → dựng lại, phát từ đầu ≤ 1,5 s | `QuickVideoGeneratorTests.majorityPortraitIs916`; dựng lại trên màn: ⚠️ chưa có |
| AC-10 | đang phát 9:16, cắm màn ngoài 1920×1080 | chiếu | màn ngoài: video 16:9 tràn khung, không chrome; máy cũng 16:9 (viền trên dưới), giữ chrome; hàng Tỉ lệ vẫn 9:16; Export ra 9:16 | một phần (2026-12-11): `quick-video-tv.json` với `-ShotDexFakeExternalDisplay pip` trên iPhone 17 26.5 — máy và khung TV đều 16:9, chọn 9:16 thì TV vẫn 16:9; Export 9:16 khi đang chiếu và rút cáp: chưa có |
| AC-11 | đang xem, chưa Export | chạm Edit in Studio | Studio mở đúng project (cùng số clip, nhạc, chuyển cảnh); Video Projects có 1 nháp | một phần (2026-12-11): `quick-video-edit-in-studio.json` trên iPhone 17 26.5 — Studio mở với 2 dòng chữ tiêu đề, 22 clip, 21 chuyển cảnh, 0:29.9; nháp trong Video Projects chưa kiểm |
| AC-12 | đang xem, chưa Export / Edit | chạm Back | Video Projects không thêm mục nào | route `quick-video-back.json` trên iPhone 17 26.5 (2026-12-12): mở, phát, Back — ảnh `01_after_back` là album; đếm tay bảng `creations` trong DB của sim trước/sau bằng sqlite3: 29 → 29 (bước này ngoài script); `QuickVideoModelTests.backDropsAWaitingChoice` (Back bỏ lựa chọn đang chờ dựng) |
| AC-13 | hết dùng thử | chạm Export | màn mua mở; không file nào vào Ảnh; xem trước vẫn phát | `OutputGateTests.outputsAreGatedDraftsAreKept` (`.videoStudioExport` — đúng action Export của Quick Video truyền vào `runPaid`, đường duy nhất tới `studio.export()`); "xem trước vẫn phát": ⚠️ chưa có |
| AC-14 | From Music…, chọn một bài chỉ có trên Apple Music | chọn | thông báo §6 nguyên văn; nhạc đang dùng không đổi | ⚠️ chưa có — cần máy thật (sim không có thư viện Nhạc) |
| AC-15 | 3 trong 12 ảnh chỉ trên iCloud, không mạng | Make Video | phát sau ≤ 4,5 s với 9 ảnh; "Dùng 9 / 12"; không vòng quay mãi | ⚠️ chưa có — cần máy có ảnh chỉ trên iCloud và tắt mạng (sim không có ảnh iCloud-only) |
| AC-16 | đang dựng lại sau khi đổi Nhạc | đổi Độ dài trong 0,3 s | chỉ một lần dựng chạy tới cuối; lần trước huỷ | `QuickVideoModelTests.choicesInARowBuildOnce` (gộp trong 0,3 s; `.keptChoiceBuildsNothing`: chọn lại cái đang có thì không dựng; huỷ lần dựng đang chạy dựa vào `generation`, chưa có test dựng dở) |
| AC-17 | project mới 5 ảnh mở trong Studio từ Creations | mở | 4 mốc mờ chồng 0,5 s; mọi ảnh có chuyển động khác None | `QuickVideoGeneratorTests.studioDefaultsCrossfadeAndMove` (đường model: chưa có test) |
| AC-18 | iPhone · iPad · Duo trong · Duo ngoài | dựng trạng thái đang phát và chrome | khớp board `*_QV_*` lệch ≤ 2pt | một phần: iPhone 17 26.5 — agent `design-parity` 2026-12-12 đo từ ảnh 1206×2622 (dump của XCUITest không thấy control của màn phủ, nên `design-board compare` không dùng được); board `PH_QV_Chrome`/`PH_QV_Playing`/`PH_MusicCredits` vẽ trước code đã sửa theo số đo app (chip rộng theo chữ, pill 154, thanh tiến độ 4pt y 711, tiêu đề y 585, Music Credits là sheet) và đã publish. iPad Pro 13 26.5: bằng mắt (2026-12-11). Duo trong 27.1: route chạy, tiêu đề giữa màn đúng board, nhưng sim 27 không phát video nên chrome lúc phát chưa chụp. Duo ngoài: chưa |
| AC-19 | nhạc từ Files 20 s, album cần 45 s | sinh project | bài phát lại từ đầu, mờ chồng 18–20 s; mốc cắt sau đó theo lưới của lần phát mới | `QuickVideoGeneratorTests.shortSongRepeats` |
| AC-20 | chọn Dreamer (3:24) ở Included Songs, album cần 30 s | sinh project | nhạc Dreamer, mốc trên nhịp; 3 s cuối có câu ghi công nguyên văn của Dreamer giữa khung; Settings › Music Credits liệt kê đủ 6 bài | `QuickVideoGeneratorTests.creditSitsOnTheLastThreeSeconds`, `.everyBundledSongShipsWithItsCredit`, `.bundledChainStartsWithTheChoiceAndWraps`; trên màn (iPhone 17 26.5, 2026-12-12): `quick-video-bundled-music.json` — menu Included Songs có mood, chọn Dreamer ra "Using 11 of 148 items · 0:28", ghi công giữa khung ở cuối video (ảnh chụp liên tục); `music-credits.json` — sheet liệt kê 6 bài |

**Chưa chứng minh được:** tất cả (spec mới).

## 10. Rủi ro đã biết

| Rủi ro | Xử lý |
|---|---|
| Bài "CC0" trên mạng ghi sai giấy phép | đọc giấy phép gốc từng bài, lưu bản sao + link trong repo; nghi ngờ thì bỏ |
| Người nghe Apple Music gặp thông báo khoá nhiều | Files + bài đi kèm vẫn có; From Music… không làm hàng đầu |
| Zoom vào tâm cắt mất chủ thể lệch tâm | chấp nhận ở v1; bản sau nhắm chủ thể (D7) |
| Gom trùng sai trên simulator (phép đo giống nhau trả hằng số) | test bằng dữ liệu giả; kiểm lại trên máy thật |
| Simulator iOS 27.0: xem trước báo -11800/-12784 với mọi video composition trên layer | lỗi runtime simulator (như Studio); kiểm trên 26.5 |
| Album / smart album rất lớn: đọc danh sách ảnh lúc chạm Make Video | đã chuyển ra luồng nền (2026-12-11): `QuickVideoLaunch` mang hàm đọc, `QuickVideoModel.start()` gọi trong task tách rời, Back huỷ giữa chừng; chưa đo ở 55k |

**Chưa làm (2026-12-12):** AC-14 trên máy thật (From Music… và câu báo bài khoá đã code; sim không có thư viện Nhạc). Nhạc đi kèm đã có (2026-12-12).
