# FS-12.06c — Look ảnh cho video

`FS-12.06c` · tier D · `Domain/Video/VideoProjectModels.swift` · `Data/Sources/VideoFrameCompositor.swift`
· `Domain/Editing/LookPresetStore.swift` · `Domain/Editing/LookExchange/LookCubeBaker.swift`
· `Features/VideoStudio/VideoColorPanel.swift` · nguồn intent [user-wishes-research](../../_intents/2026-09-30-user-wishes-research.md)
mục 8 · cập nhật 2026-10-04 (iPad kiểu Mac; duyệt plan 2026-10-03 [video-photo-looks](../../_plans/2026-10-02-video-photo-looks.md))

**Một câu:** film look, My Looks (kể cả look nhập từ XMP Lightroom) và LUT của editor ảnh chọn được thẳng trong
Video Studio, cho cả video hoặc từng clip, không phải xuất `.cube` rồi nhập lại.

Tầng màu và node chain: [FS-12.06](06-color-layer.md). Đọc `.cube`: [FS-12.06b §3](06b-scopes-luts-and-tracking.md).
My Looks và nhập preset: [FS-03.02](../FS-03-photo-editor/02-film-simulation-and-presets.md), [FS-03.14](../FS-03-photo-editor/14-lightroom-preset-exchange.md).

## 1. Người dùng cần gì

Người chụp đã có tông riêng cho ảnh trong My Looks. Làm reel từ chính buổi chụp đó, video phải cùng tông. Hôm nay
phải xuất look ra `.cube`, nhập lại trong Color, và mất Clarity, Grain, Vignette dọc đường; clip nào cũng chung một LUT.

## 2. Phạm vi

**Có:** một ô look cho cả video và một ô look riêng cho từng clip; ba nguồn Presets · My Looks · LUTs; Amount;
Import Look… dùng chung kho với editor ảnh; **Save as Look…** lưu look và grade của cả video thành một My Look
(§6b, người dùng chốt 2026-10-05: mọi máy).

**Cố ý không có:**
- Node chain, de-log, Adjust riêng cho từng clip — Adjust và Color vẫn cho cả video; per-clip chỉ là look.
- Chồng hai look lên nhau — một ô look, chọn cái này là bỏ cái kia, cùng luật với editor ảnh (film look ↔ LUT).
- Sửa look ngay trong Video Studio — sửa ở editor ảnh rồi lấy lại (§6).

## 3. Màn hình (theo canvas Video Studio, hàng F5)

| Máy | Lối vào | Bố cục look |
|---|---|---|
| iPhone 402×874 | công cụ **Look** ở hàng đáy 5 ô (cả video); ô **Look** trong hàng lệnh clip (từng clip) | panel 340 tại y 450: tiêu đề "Look · Whole video" ✕ ✓; **một hàng mục** **Presets · My Looks · LUTs · Adjust · Color** 30 (chip ôm chữ, đệm 8, cách 8, trắng 20 % trên 6 %; ba mục đầu là kho look của Filter, hai mục sau là tab Adjust và Color — tierd-unify D3, 2026-12-08); một hàng ô 70×70 cuộn ngang; Amount 40; **APPLY TO** All Clips · This Clip; dòng chú thích; **Import Look…** 42 |
| Duo ngoài 466×678 | ô Look trong rail 84 | panel 382×344 tại y 334: cùng thứ tự, ô 60, Amount 36 |
| Duo trong 951×669 | ô Look ở hàng đáy | cột phải 264: hàng mục cuộn ngang (như iPhone, chip 28), lưới 3×2 ô 66, Amount 34; cột cuộn xuống Apply To, chú thích, Import Look… |
| iPad ngang 1376×1032 · `F5_IL_Looks` (kiểu Mac 2026-10-04) | inspector khi không chọn (cả video); ô **Look for this clip** trong hàng lệnh clip (từng clip) | inspector 360: hàng lệnh y 80; "Look for This Clip" + **Use Video Look** 150×44 bên phải; segmented Presets · My Looks · LUTs 328×36 (khối clip chỉ có ba kho; Adjust và Color là của cả video); lưới 3×2 ô **103×72**; Amount 44; **This Clip · Selected · All Clips** segmented 328×36; chú thích; chân 64 tên clip ("Clip 2") / "Look · Moody Coast". Cả video: một segmented **Presets · My Looks · LUTs · Adjust · Color** 328×36 chữ 13, lưới 3 cột ô 103×86, Intensity 44 |
| iPad dọc 1032×1376 · `F5_IP_Looks` | như iPad ngang, trong dock 324 | dock: hàng lệnh y 1061; 3 cột 312: Look for This Clip (Use Video Look 140×44 · Presets/My Looks/LUTs 312×36 · ô 97×72 hàng 1) │ ô hàng 2 + Amount + chú thích │ Apply To 312×36 + Import Look… 312×44 + chú thích; chân 64 ở y 1312 |

- **Tiêu đề panel Look không có nút so sánh** (người dùng chốt 2026-10-05, theo board F5_P_Looks): chỉ glyph ·
  "Look" · dòng phụ · ✕ · ✓. Nút giữ-để-xem-bản-gốc từng nằm ở đây đã bỏ khỏi code. Trước/sau của iPhone và Duo
  ngoài là nút **Before and After** của [FS-12.15 §4](15-before-after.md) (board F7_P/F7_DC, cùng tiêu đề này) —
  **chưa có cho tới khi FS-12.15 xong**; tới lúc đó hai máy này không có lối xem bản gốc. iPad giữ Show original ở
  capsule Undo · Redo và Before and After cuối hàng phát; Duo trong: đĩa **Before and After** 36 ở (156, 32) trên khung thay Show original ([15 §4](15-before-after.md)).
- Ô My Looks nhập từ preset mang nhãn **XMP** góc trên phải, như canvas. (Editor ảnh hôm nay ghi "Imported" dưới
  tên; đổi editor theo canvas là việc riêng ở `REVIEW_QUEUE.md`, không thuộc spec này.)
- Ô vẽ khung của clip dưới playhead qua từng look; chưa có ảnh thì vẽ gradient hai tông của look (luật của editor).
- Amount chỉ hiện khi có look (luật FS-03.02). Look mới bắt đầu ở 100; chạm lại ô đang chọn giữ nguyên Amount.
- Clip có look riêng mang **pill tên look** trên lane V1 (cao 19, như canvas); clip theo look cả video không có pill.
- Chọn LUT và nhập LUT chuyển hẳn vào Filter → LUTs và Import Look…; chip Color không còn mục LUT.
- **Look riêng trên iPhone và Duo:** hàng lệnh clip có ô **Look** ngay trước Delete (64×56, icon + chữ). Chạm thì
  phần dưới panel chuyển sang khối **LOOK FOR THIS CLIP**, như Trim chuyển sang hai chip; đích là các clip đang chọn.
  - Khối: tiêu đề 28 · Presets/My Looks/LUTs 30 · hàng ô 70 (Duo ngoài 60) · Amount 40 · This Clip · Selected ·
    All Clips 30 · chú thích. *Vì một chạm từ hàng lệnh, panel 340 không phải cuộn qua Duration/Speed/Fade/Motion.*
  - Nhờ vậy điện thoại có đủ "Selected" cho nhiều clip như iPad.
- **Trả một clip về look cả video:** nút chữ **Use Video Look** (12.5, **chữ trắng** như canvas — accent chỉ cho
  hành động chính) ở bên phải dòng tiêu đề
  LOOK FOR THIS CLIP, trên mọi máy; chỉ hiện khi clip có look riêng. Một chạm = một bước undo, pill trên lane mất.

## 4. Hành vi

- **Đích của lựa chọn.** Look (cả video) + All Clips → look cả video; This Clip → clip dưới playhead, và dòng phụ
  của tiêu đề đổi từ "Whole video" thành tên clip — đúng tên mà header của viewer dùng ("Clip 2" / "Photo 2").
  Inspector clip: This Clip, Selected, All Clips; **Selected luôn hiện**, tắt khi đang chọn < 2 clip.
- **Clip thắng cả video.** Clip có look riêng (kể cả Original) dùng look đó **thay** look cả video, không chồng lên.
  *Vì hai film look chồng nhau nhân đôi contrast, chưa ai muốn thế.*
- **All Clips** đặt look cả video **và xoá mọi look riêng** của clip — đúng chữ "All Clips"; cả việc là một bước
  undo, Undo trả lại mọi look riêng.
- **Amount** 0…100 trộn **cả look** (tone, màu, film, LUT, hạt, vignette) với khung trước look. Khác editor, nơi Amount
  chỉ chỉnh phần film/LUT. *Vì trên video look là một khối kín, không có slider con để chỉnh phần còn lại.*
- **Thứ tự mỗi khung:** de-log → node chain → look của clip → hiệu ứng clip → chuyển cảnh → nền viền → overlay.
  - Cả chuỗi grade chạy **trên từng clip trước khi trộn**: dissolve giữa hai look là trộn hai khung đã grade riêng.
  - Viền letterbox không còn bị grade: màu nền ra đúng màu đã chọn. Scope đo khung của clip dưới playhead với look của nó.

## 5. Phần nào của look chạy được trên video

Ngân sách preview: **30 khung/giây = 33,3 ms/khung** ở cạnh dài 1280. Export đi cùng chuỗi, không cần thời gian thực.

| Phần của look | Trên video | Vì |
|---|---|---|
| Light, WB, presence, Brilliance, B&W, mixer, point color, grading, calibration, curve, film look, LUT | **nướng** vào một bảng 33³ lúc chọn, mỗi khung một lượt tra | từng pixel độc lập; sai số trung bình ≤ 1/255 (đã đo cho Mono, FS-03.14) |
| Clarity, Texture, Sharpening, Dehaze | chạy **từng khung**; bán kính co giãn theo cạnh dài khung, chuẩn 1920 | cần điểm lân cận; giữ bán kính theo pixel thì preview 1280 và export 4K ra hai ảnh khác |
| Vignette | từng khung, theo khung hình của clip, không theo canvas có viền | — |
| Grain | từng khung, **mẫu hạt đổi mỗi khung** | hạt đứng yên trên video trông như bụi trên ống kính |
| Noise Reduction | **bỏ** | NR không gian từng khung làm nhấp nháy; video cần NR theo thời gian |
| Upright, Lens Correction, quang học | **bỏ** | hình học của một tấm ảnh khác |

- Không ghép look thành bảng lúc mở panel: nướng **khi chọn**, ngoài main thread; bảng giữ trong cache **24 bảng**
  (~14 MB), khoá theo nội dung look. Project mở lại thì nướng lại; bảng không ghi vào project.
- Dòng chú thích dưới Apply To nêu đúng phần bị bỏ của look đang chọn: "Skipped on video: Noise Reduction, Upright."
  Không bỏ gì thì "Everything in this look applies to video." Dòng luôn có, nên panel không nhảy.
- Clarity…Dehaze không giữ được 30 khung/giây ở phép đo §9 thì cả bốn chuyển sang **bỏ** ở cả preview lẫn export,
  và dòng chú thích nêu tên — không bao giờ preview một đằng, export một nẻo.

## 6. Dữ liệu và look sửa sau

| | |
|---|---|
| Project giữ | một ô look cả video + một ô look tuỳ chọn mỗi clip; mỗi ô: loại (preset · My Look · LUT), tên, Amount |
| My Look | **bản chép** phần look của công thức (~2–5 KB) + id look gốc + cờ "nhập từ preset" |
| Preset | chỉ tên preset; tên người dùng đặt lại lấy từ kho tên của editor |
| LUT | id + tên, bảng ở đĩa (luật FS-12.06b §3) |
| Lưu ở | công thức project trong bảng Video Projects ([FS-06.01b](../FS-06-collections/01b-album-management-and-creations.md)); không đụng `photo_metadata` (BD-02) |

- Ô filter + cường độ và ô LUT + strength cũ gộp thành một ô look. App chưa release: không migration.
- **Look sửa sau ở editor ảnh:** project giữ **bản chép** lúc chọn. Ô của look gốc có viền chọn; chạm lại = lấy
  bản mới (một bước undo). Look gốc bị xoá thì video vẫn render như cũ. *Vì áp look lên ảnh cũng là chép, và
  project không được đổi tông sau lưng người dùng.*
- **LUT mất file** (LUT chọn thẳng, hoặc LUT bên trong một My Look): phần đó render như không có, phần còn lại giữ.
  - Pill thành "Kodak 2383 · Missing"; chú thích: "Kodak 2383 is missing. Import it again, then pick it in LUTs."
  - Export không bị chặn; sheet Export thêm một dòng phụ trên nút Export: "1 look is missing its LUT and exports without it."
  - Cùng dòng ở đầu **Video Settings** là **nút** (row 20d3): có `›` ở phải (11 semibold, `glyphIdle`), vẽ 30 chạm 44; chạm → Video Settings đóng (giữ thay đổi),
    mở Look có LUT mất ở kệ **LUTs** — look cả video nếu nó mất, không thì khối Look của clip đầu tiên (theo thứ tự
    timeline) có LUT mất (`VideoLookEditing.firstMissingLUTPlace`). Gợi ý VoiceOver "Opens the look on its LUTs to pick
    the LUT again." Dòng trong sheet Export chỉ báo, không là nút.
  - Nhập lại cùng file cấp id mới nên **không tự nối lại**; người dùng chọn lại một chạm.

## 6b. Save as Look… — look của video thành một My Look

Người dùng chốt 2026-10-05 (board `IP1_Main` vẽ nút này; không spec nào có): thêm vào spec và app, **trên mọi
máy** ("phone has every iPad feature"). Lưu look + grade **của cả video** vào đúng kho My Looks mà editor ảnh dùng
(`LookPresetStore`), để tông của reel dùng lại được cho ảnh và cho video khác.

**Ở đâu.** Một dòng **Save as Look…** (icon ＋, chevron) ngay dưới Import Look…, chỉ trong Look **cả video**, tab
Filter — không có trong khối LOOK FOR THIS CLIP, không có trong hàng Look của nhóm clip (FS-12.11). Cao 42, chữ 12.5
trên iPhone và Duo (theo dòng Import Look…); 44, chữ 17 trên iPad.

| Máy | Vị trí |
|---|---|
| iPhone 402×874 · Duo ngoài | panel Look, cuối nội dung cuộn, dưới Import Look… (board `F5_P_Looks`, `F5_P_SaveLook`, `F5_DC_Looks`) |
| Duo trong 951×669 | cột 264, dưới Import Look… (`F5_DI_Looks`) |
| iPad ngang · inspector 360 | dưới dòng chú thích, sau Apply To và dòng Import Look… 328×44 (`IL1_Main`: Import y 438, Save y 482) |
| iPad dọc · dock | cột 3, dưới Import Look… (`IP1_Main`, 312×44) |

**Hộp đặt tên** = hộp Save Look của editor ảnh (FS-03.02 §9): tiêu đề "Save Look", ô **Name** gợi sẵn "Look N"
(`suggestedName()`), Cancel · Save. Dòng phụ: "Saves the whole video's look, Adjust and Color into My Looks, for
photos and videos." — và khi có phần không giữ được, thêm "Not saved: …" kể đúng tên từng phần (bảng dưới).

**Phần nào thành look ảnh.** Look ảnh là **một** bộ thông số + **một** film look hoặc LUT (cắt `EditorSyncScope.look`).
Grade của video là de-log → chuỗi node → look; nên:

| Phần của video | Thành | Vì |
|---|---|---|
| Look cả video là **film look** hoặc **LUT** | film look / LUT đó, **Amount** = độ mạnh film/LUT của ảnh | trên cả hai, Amount của film look hay LUT là cùng một phép trộn |
| Look cả video là **My Look** | các thông số của My Look đó; **Amount < 100 bị bỏ** — "Amount" | Amount của ảnh chỉ làm nhạt film/LUT, không làm nhạt cả look |
| **Node đầu tiên** có đổi pixel (bật, không identity) **và không có cửa sổ** | Light/Adjust, Color, Curve của nó, cộng vào look | node dùng đúng kiểu thông số của ảnh |
| Thông số mà My Look **đã đặt** và node cũng đặt (giá trị khác) | giữ giá trị của look; của node bị bỏ — "Exposure in Node 1", "Color in Node 1", "Curve in Node 1" | một look ảnh chỉ có một giá trị cho mỗi thông số; không đoán phép cộng |
| Mọi node đổi pixel **khác** (sau node đầu, hoặc có cửa sổ/qualifier) | bỏ — tên node ("Node 2") | look ảnh không chạy hai lượt chỉnh nối nhau, và không mang mask (FS-03.02 §9) |
| **Input Transform** (de-log) | bỏ — "Input Transform" | nó gỡ mã hoá của máy quay: thuộc footage, không thuộc look |
| Look riêng của clip | bỏ — "clips' own looks" | không phải look của cả video |
| Node tắt (bypass), node identity, Original | không có gì để lưu, không kể tên | — |

Thứ tự "Not saved:": Input Transform, Amount, thông số trùng, các node bỏ, clips' own looks.

**Luật lưu** = luật của editor ảnh, cùng hàm `LookPresetStore.save`:
- Tên được trim; tên trắng → nút **Save tắt**, không lưu được.
- Tên đã có trong My Looks (không phân biệt hoa thường) → **ghi đè** look đó, giữ id (FS-03.02 §9). Video nào đã
  chọn bản cũ vẫn giữ **bản chép** của nó tới khi chạm lại ô (§6).
- **Không có gì để lưu** (không look hoặc Original, và không node nào thành look — chỉ de-log, node tắt, node chỉ có
  cửa sổ): dòng Save as Look… **mờ, không bấm được**, không mở hộp.
- **Cancel**: không lưu gì; project, undo, shelf giữ nguyên.
- Lưu xong: look mới đứng **đầu My Looks** ở cả Video Studio lẫn editor ảnh; panel chuyển sang shelf My Looks.
  **Project không đổi** và **không thêm bước undo** — lưu một look không sửa video. ✕ của panel sau đó trả video về
  lúc mở panel nhưng look đã lưu vẫn ở My Looks (kho, không phải project).

## 7. Undo, huỷ, đường hỏng

- Chạm một ô = một bước undo; một lần kéo Amount = một bước; đổi đích kéo theo đổi look = một bước. Trần 40 bước.
- ✕ của panel trả look về đúng lúc mở panel và không để lại bước undo nào; ✓ giữ từng bước đã làm.
- Import Look… mở bộ chọn Files của editor (xmp, lrtemplate, dng, shotdexlook, cube) và hiện báo cáo nhập của
  FS-03.14a. Preset vào My Looks, `.cube` vào LUTs, look vừa nhập được chọn cho đích hiện tại. Huỷ picker: không đổi gì.
- Clip dưới playhead chỉ có trên iCloud, máy mất mạng: ô dùng gradient thay thế, **không** gọi tải ảnh chỉ để vẽ ô.
- Bộ nhớ: cache 24 bảng là trần; quá thì bảng ít dùng nhất bị thay. Tier D, không rẽ nhánh iOS 26/trước 26.
- VoiceOver: ô đọc "Look Moody Coast, imported from Lightroom, selected"; nhãn clip đọc thêm "Look Night Teal".

## 8. Tiêu chí nghiệm thu

Look mẫu **Moody Coast**: Exposure +0,3 · Contrast +20 · Velvia 100% · Grain 25 · Vignette −20.

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | look tone + HSL + curve + Velvia, khung thử 64×64 | nướng bảng 33³ cho video | khung qua bảng lệch trung bình ≤ 1/255 so với chuỗi của editor ảnh | ✅ `VideoLookBakerTests.tableMatchesEditorChain` (Exposure, Contrast, Highlights, WB, HSL, curve, Velvia), `brillianceIsBaked`, `neighbourStagesSplitTheTableInTwo`; `LookExportCubeTests` vẫn xanh. Nướng trên sim (Mac): 17–83 ms/look, 10 look mẫu (`bakeTimeIsLogged`); iPhone 17 chưa đo |
| AC-2 | project 3 clip, không look | Look → My Looks → chạm Moody Coast, All Clips | cả 3 clip có look; khung ở 1,0 s mỗi clip khớp ảnh editor áp Moody Coast lên khung đó, lệch trung bình ≤ 2/255; undo +1 | ✅ `VideoLookRenderTests.myLookMatchesEditorAtOneSecond` (3 clip, My Looks → Moody Coast, All Clips: +1 undo, cả 3 clip có look, khung 1,0 s ≤ 2/255 so với editor cùng offset hạt). Ảnh: `build/proofs/fs1206c/t6-*` — iPhone 17 (27.0) panel Look 340, iPad 13" (26.5) inspector, Duo trong/ngoài qua stand-in trên iPad. Preview iPhone 27.0 đen cả trước khi chọn look (export vẽ đúng — lỗi sim 27, cùng triệu chứng REVIEW_QUEUE Duo 27.1) |
| AC-3 | cả video Velvia; clip 2 có look riêng Night Teal | render khung giữa clip 1, 2, 3 | clip 1 và 3 là Velvia; clip 2 khớp Night Teal **một mình**, không Velvia; chỉ clip 2 có pill "Night Teal" | ✅ (logic + render) `VideoLookRenderTests.middleFramesUseOwnLook`, `dissolveBetweenTwoLooks`, `aContextThatSawOneLookStillRendersTwo`; `VideoLookEditingTests.clipLookReplacesVideoLook`, `originalOnClipBeatsVideoLook`, `pillOnlyOnClipsWithOwnLook`, `cacheEvictsBeyond24Tables`; `VideoSplitMathTests.splitKeepsLook`. Ảnh pill trên lane: `build/proofs/fs1206c/t14-phone-s3-clip-look-chosen.png` (iPhone 17) |
| AC-4 | clip 1 Velvia, clip 2 Night Teal, dissolve 1,0 s, tỉ lệ 9:16 trên canvas 16:9 | render khung ở giữa dissolve | khung = trộn 50/50 hai khung đã grade riêng (≤ 1/255); viền letterbox đúng màu nền đã chọn | ✅ thứ tự grade (look cả video): `VideoLookRenderTests.dissolveMixesTwoGradedFrames`, `letterboxKeepsTheChosenBackground`, `windowStaysWhereDrawnOnLetterboxedClip`; look riêng clip 1/clip 2 thêm ở AC-3 |
| AC-5 | Moody Coast, Amount 100 | kéo Amount về 40 trong một lần kéo | khung = 40% look + 60% khung trước look (≤ 1/255); undo +1; ở 0 khung bằng không look | ✅ `VideoLookRenderTests.amountMixesWholeLook` (40 → 40/60 ≤ 1/255; 0 = không look); `VideoLookEditingTests.amountDragIsOneUndoStep` (một lần kéo = +1 undo; look mới 100, chạm lại giữ Amount; Amount ẩn khi Original) |
| AC-6 | My Look có Grain 25, Noise Reduction 50, Upright Auto, trên clip ảnh tĩnh | chọn look | chú thích "Skipped on video: Noise Reduction, Upright."; hai khung liền nhau có mẫu hạt khác nhau, cùng độ lệch chuẩn ±10% | ✅ `VideoLookRenderTests.skippedLineNamesNoiseReductionAndUpright`, `grainChangesEveryFrame` (σ ±10 %, mẫu đổi mỗi khung, cùng khung = cùng hạt), `neighbourRadiusScalesWithFrame` (1280 vs 3840); goldens kit (`KernelGoldenTests`, `RenderOrderTests`, `MaskLocalDetailTests`) vẫn xanh với `offset`/`radiusScale` mặc định; công tắc `VideoLookNeighbourPolicy` (đang `.run`) |
| AC-7 | project dùng Moody Coast; ở editor đổi Contrast 20 → 60 và lưu đè | mở lại project, rồi chạm ô Moody Coast | trước khi chạm: render Contrast 20, ô có viền chọn; sau khi chạm: Contrast 60, undo +1 | ✅ `VideoLookEditingTests.copyIgnoresLaterEditUntilRetaken` (lưu đè Contrast 20 → 60 qua `LookPresetStore.save`, recipe qua JSON như mở lại: vẫn 20; ô gốc có viền; chạm → 60, +1 undo; chạm lần nữa không thêm bước), `retakeKeepsAmount`, `deletedSourceStillRenders` |
| AC-8 | clip 2 dùng LUT "Kodak 2383", file đã xoá khỏi LUTs | mở project, rồi mở Export | clip 2 render như không look; pill "Kodak 2383 · Missing"; Export chạy được, sheet có dòng "1 look is missing its LUT…" | ✅ `VideoLookRenderTests.missingLUTRendersAsNoLook` (clip 2 = khung không look ≤ 0,5/255; pill "Kodak 2383 · Missing"; đếm 1), `missingLUTInsideMyLookKeepsTheRest`, `exportLineCountsLooks` (1 / 2, plural trong `VideoStudio.xcstrings`); `VideoLUTRendererTests.aMissingFileLeavesTheFrameAlone`. Dòng hiện trên nút Export (sheet Export, spec) **và** đầu Video Settings (board ES_*, nơi canvas vẽ nó). Chưa chụp ảnh (cần một LUT đã xoá trên sim) |
| AC-9 | project không look | mở Look, chạm Velvia, chạm Moody Coast, kéo Amount 70, bấm ✕ | project về không look; số bước undo bằng lúc trước khi mở panel | ✅ `VideoLookSessionTests.cancelRestoresAndLeavesNoUndo` (Velvia → Moody Coast → Amount 70 → ✕: không look, recipe y lúc mở, số bước undo như trước, không redo) — phiên là `VideoEditSession` của studio (FS-12.04 §5), không cần `VideoLookSession` riêng |
| AC-10 | như AC-9 nhưng bấm ✓ | Undo 3 lần, từng lần một | lần 1: Moody Coast 100; lần 2: Velvia; lần 3: không look | ✅ `VideoLookSessionTests.commitKeepsEachStep` (✓ rồi Undo ×3: Moody Coast 100 → Velvia → không look) |
| AC-11 | playhead 7,0 s nằm trong clip 2; Look (cả video), This Clip | chạm Warm Fjord | chỉ clip 2 có look; dòng phụ tiêu đề là "Clip 2" (tên clip dưới playhead); look cả video không đổi | ✅ `VideoLookEditingTests.thisClipTargetsClipUnderPlayhead` (7,0 s → clip 2, chỉ clip 2 có look, look cả video không đổi, dòng phụ "Clip 2", Amount sửa look của clip), `subtitleNamesTheClip` ("Photo 2") |
| AC-12 | clip 2 Night Teal; Look (cả video), All Clips | chạm Velvia | cả 3 clip Velvia, pill clip 2 biến mất; một Undo trả Night Teal cho clip 2 | ✅ `VideoLookEditingTests.allClipsClearsClipLooksInOneStep` (cả 3 clip Velvia, pill clip 2 mất, +1 undo), `undoBringsBackNightTeal` |
| AC-13 | Look → Filter → My Looks | Import Look… chọn một `.xmp` hợp lệ; lần sau chọn một `.cube`; lần ba huỷ picker | xmp: đứng đầu My Looks, nhãn XMP, đã được chọn, editor ảnh cũng thấy; cube: vào LUTs và được chọn; huỷ: không đổi gì | ✅ `VideoLookImportTests.applyReturnsAddedIDsInFileOrder`, `importSelectsFirstAddedForTarget` (xmp → đầu My Looks, nhãn XMP, được chọn; cube → LUTs, được chọn; báo cáo rỗng/huỷ → không đổi); ảnh `build/proofs/fs1206c/t13-*` (iPhone 17: báo cáo nhập của editor, rồi "Golden" XMP được chọn). Bộ chọn là `LookExchangeModel` của editor (`startImport(_:completion:)`), kho chung nên editor thấy look vừa nhập |
| AC-14 | iPhone 402×874 · Duo ngoài 466×678 · Duo trong 951×669 · iPad 1376×1032 | mở Look (iPad: chọn clip) | khớp **cả board** F5_P/F5_DC/F5_DI/F5_IL (iPad kiểu Mac) lệch ≤ 2pt, chrome lẫn panel (ô 70/60/66/103×72); Apply To tới được; không control nào dưới góc bo hay rail 84 | ⚠️ một phần — số đo: `VideoLookLayoutTests.lookPanelFitsEveryDevice` (ô 70/60/66/103×50, Amount 40/36/34/44, 3 cột vừa cột 264 và inspector 360), `phoneStackLiftsForTheLookPanel` (panel 340 đứng trên hàng đáy 62); ảnh `build/proofs/fs1206c/t6-*`, `t13-*`, `t14-*` (iPhone 17, iPad 13" ngang/dọc, Duo trong/ngoài qua stand-in). **Chưa khớp cả board ≤ 2pt**: (1) ~~tay nắm 17pt~~ — board Duo ngoài vẽ tay nắm từ 2026-10-08 (FS-12.07b §4); còn lại: app mở Look cả video ở y 300 phủ timeline (07b §4) còn bảng §2 và board `F5_DC_Looks` đặt ở 334 — chờ người dùng chọn, REVIEW_QUEUE; (2) Amount dùng slider chung của studio (nhãn hoa, vạch accent) thay vạch trắng của board; (3) ~~giữ nút so sánh trước/sau trong tiêu đề phone~~ — **bỏ 2026-10-05** (người dùng chốt theo board; §3): tiêu đề chỉ còn ✕ · ✓, ảnh `build/proofs/fs1206c/j1-phone-look-title.png`; (4) Duo ngoài còn dòng tiêu đề; (5) ~~inspector iPad 316, dock dọc một cột~~ — **xong sau khối M (2026-10-05)**: inspector 360 (x 1016, nội dung từ y 80), dock dọc 3 cột 312 cách 32 (`VideoLookPanelStyle.iPadDock`, `VideoLookLayoutTests.lookPanelFitsEveryDevice`); route `ipad-vs-looks.json` + `Tools/design-board compare`: `F5_IL_Looks` — hàng lệnh 1029/80, Presets · My Looks · LUTs 89×32 ở y 201 (board 200), Import Look… 44 ở 1316; `F5_IP_Looks` — Look for This Clip 16/1138, Presets 18/1177, ô 97×72 ở 16/1221 và 360/1129, Apply To · This Clip 1157 · Import Look… 1195 ở x 704 khớp 0pt từ 2026-10-08 (cột thông số dời về y 1129 như board — FS-12.03 §3), Presets 1179 (board 1177); `IL1_Main` idle: Look · Whole video ở y 80, Filter · Adjust · Color ở 122 khớp; còn lệch là nội dung mẫu (ô Moody Coast…). **2026-10-05:** board `IL1_Main`/`IP1_Main` vẽ lại khối Look cả video theo F5 (người dùng chốt): Filter · Adjust · Color → hàng **Presets · My Looks · LUTs** (+ Import Look… icon 44 trên IL1) → lưới ô 103×72 (IP1 97×72, ba cột dock) → Amount → **All Clips · This Clip** → chú thích; Intensity đổi tên Amount; (6) hàng đáy phone ở y 780 thay 790 (khung). Không chạy `design-board compare`: XCUITest không liệt kê được Video Studio trên phone, và chrome iPad chưa theo board kiểu Mac |
| AC-15 | clip HEVC 4K 30 fps, Moody Coast + Clarity 30 + Texture 20 + Dehaze 15, preview 1280; máy thật iPhone 17 và iPad | play 10 s, có một dissolve giữa hai look | ≤ 3 khung rơi trong 10 s, kể cả trong dissolve | ⚠️ chưa có — máy thật |
| AC-16 | cả video Velvia; clip 2 có look riêng Night Teal | chọn clip 2 → LOOK FOR THIS CLIP → **Use Video Look** | clip 2 render Velvia như clip 1 và 3; pill trên lane của clip 2 mất; undo +1 | ✅ `VideoLookEditingTests.useVideoLookRemovesClipLookInOneStep` (clip 2 Night Teal → Use Video Look → theo Velvia, không pill, +1 undo; ô Look ngay trước Delete), `selectedDisabledBelowTwoClips`; ảnh `build/proofs/fs1206c/t14-*` (iPhone 17: hàng lệnh có Look trước Delete, khối LOOK FOR THIS CLIP, chọn Vivid → pill "Vivid" trên lane + Use Video Look chữ trắng; iPad dọc: khối Look for This Clip trong dock) |
| AC-17 | cả video Velvia Amount 60; một node Exposure +0,3 · Contrast +20; My Looks có "Moody Coast" | Save as Look… → tên "  Reel Velvia " → Save | My Looks = "Reel Velvia", "Moody Coast" (mới đứng đầu, tên đã trim); look = Velvia, độ mạnh 0,6, Exposure +0,3, Contrast +20; dòng phụ không có "Not saved"; project và số bước undo không đổi; shelf My Looks | ✅ `VideoLookSavingTests.filmLookAndOneNodeBecomeOneLook`, `lutKeepsItsAmount`; ảnh `build/proofs/fs1206c/s1-phone-*` (iPhone 17 26.5: dòng dưới Import Look…, hộp Save Look, "Reel Vivid" đầu My Looks), `s1-ipad-portrait-*` (iPad Air 13 26.5 dock dọc: dòng cột 3, hộp, "Look 1" vào My Looks), `s1-duo-inner-standin-alert.png` (Duo trong qua stand-in) |
| AC-18 | S-Log3; cả video My Look Moody Coast Amount 40; node 1 Exposure +0,2 · Warmth +10; node 2 Saturation +15; node 3 Contrast +10 có cửa sổ; clip 2 có look riêng | mở Save as Look… | "Not saved: Input Transform, Amount, Exposure in Node 1, Node 2, Node 3, and clips' own looks."; look = Moody Coast (Exposure +0,3 của look) + Warmth +10 | ✅ `VideoLookSavingTests.whatStaysInTheVideoIsNamed`, `aWindowedNodeIsLeftOut` (node 1 có cửa sổ → bỏ, node 2 thành grade) |
| AC-19 | không look / chỉ S-Log3 / Original / node chỉ có cửa sổ / node Exposure +0,4 nhưng tắt | nhìn dòng Save as Look… rồi lưu | dòng mờ (`isEmpty`); lưu trả nil; My Looks rỗng; shelf không đổi | ✅ `VideoLookSavingTests.nothingToSave` (5 trường hợp) |
| AC-20 | cả video Velvia | Save as Look…, xoá hết tên (hoặc chỉ dấu cách); rồi Cancel | Save tắt; không lưu; Cancel không đổi project, undo, My Looks | ✅ `VideoLookSavingTests.blankNameSavesNothing`; ảnh `s1-phone-empty-name.png` (ô trống → Save mờ). Cancel là nút `.cancel` của alert, không gọi lưu |
| AC-21 | My Looks có "Golden" (Moody Coast); video A đã chọn Golden; video B: Acros + node Contrast +40 | ở video B: Save as Look… tên "golden" | My Looks vẫn 1 look, cùng id, tên "golden", film look Acros; video A vẫn render bản chép cũ | ✅ `VideoLookSavingTests.takenNameIsSavedOver`; `LookPresetStoreTests.savingOverAnExistingNameReplacesIt` |
| AC-22 | iPhone · Duo ngoài · Duo trong · iPad ngang · iPad dọc | mở Look cả video, tab Filter; rồi chọn một clip (LOOK FOR THIS CLIP) | Save as Look… ở đúng chỗ của bảng §6b, 42/44 cao; không có trong khối look của clip và hàng Look của nhóm | ⚠️ một phần — ảnh iPhone 17, iPad dọc, Duo trong (stand-in) như AC-17; **iPad ngang** (2026-10-05, iPad Pro 13" `1AEFA523`, route `video-ipad-landscape-proofs.json`): dòng Save as Look… 360×44 ở cuối nội dung inspector, dưới Apply To (dump `IL1-look-vivid`: 1016,1635, chữ 17), chạm → hộp "Save Look", ô Name "Look 2", Cancel · Save (`build/proofs/fs1206c/ac22-ipad-landscape-save-look-prompt.png`); Cancel không đổi gì được trên sim clone (bước `orientation` của driver không xoay app); Duo ngoài chưa chụp. Code: `VideoLookPanel.saveRow` chỉ ở `mode == .wholeVideo` / dock `!isClip` |

**Chưa chứng minh được** (2026-10-05, sau plan [video-photo-looks](../../_plans/2026-10-02-video-photo-looks.md) task 1–15; AC-17…22 thêm cùng ngày): AC-22 một phần (Duo ngoài chưa chụp); AC-14 một phần (số đo xanh; chưa khớp cả board ≤ 2pt — xem hàng AC-14); AC-15 cần máy thật (task 16 chưa đo; công tắc `VideoLookNeighbourPolicy` đang `.run`). Duo trong/ngoài chỉ chụp qua stand-in trên iPad, chưa trên máy Duo mở.

## 9. Rủi ro và phần phải đo trước `/plan`

| Rủi ro | Xử lý |
|---|---|
| Chuỗi grade chạy hai lần mỗi khung trong chuyển cảnh, cộng bốn lượt lân cận, vượt 33,3 ms | đo AC-15 trên máy thật trước `/plan`; không đạt thì bỏ Clarity…Dehaze trên video (§5) |
| Thời gian nướng một bảng 33³ qua chuỗi ảnh chưa đo; My Looks 50 look = 50 lần nướng cho ô | mục tiêu ≤ 50 ms/look trên iPhone 17; ô điền dần, gradient thay thế trong lúc chờ |
| Bảng 33³ cắt giá trị ngoài 0…1 (HLG chưa de-log) | đã đúng với film look hiện có; de-log đứng đầu chuỗi. Look có Clarity…Dehaze nướng **hai** bảng, nên khung bị cắt về 0…1 **giữa** Light và Color: highlight mà Exposure đẩy quá trắng không còn để Curve/Highlights kéo về (test `neighbourStagesSplitTheTableInTwo` đo đúng điều đó) |
| Export `.cube` liệt Brilliance là "mất" dù pass của nó là từng pixel (bán kính 0) | xem lại ở `/plan`; video nướng Brilliance vào bảng |
| Board iPad kiểu Mac `F5_IL_Looks` vẽ **Use Video Look** màu accent (`t.accent`), trái Q6 (chữ trắng) | spec giữ chữ trắng — accent chỉ cho Export; **board đã sửa 2026-10-04** (`t.label`) |
