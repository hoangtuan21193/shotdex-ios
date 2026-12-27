# FS-28.04 — RAW iOS chưa đọc được

`FS-28.04` · `ShotDexKit/Render/PhotoRenderService.swift` · `Domain/Editing/EditorLoadFailure.swift`
· `Features/Shared/PhotoGridCollectionView.swift` · cập nhật 2026-10-01 (quyết định của `/plan` đã duyệt; JPEG → Edit RAW bắt đầu từ bản gốc)

**Một câu:** ảnh RAW mà iOS trên máy chưa giải được thì có dấu ngay trong thư viện, và mọi lối mở nó nói máy nào,
bản iOS nào, làm gì tiếp — chuyển DNG, chờ iOS, hay dùng JPEG đi kèm.

Nguồn intent: [2026-09-30-user-wishes-research](../../_intents/2026-09-30-user-wishes-research.md) mục 2.
Render và hồ sơ màu: [FS-28.05](05-earlier-edits.md).

## 1. Người dùng cần gì

Apple thêm máy mới vào bộ giải RAW chậm từ 6 tháng. Người chụp cần biết *trước khi mở Markup, Resize hay
Export* ảnh nào không đọc được, vì máy nào, và làm gì: chuyển DNG, chờ bản iOS mới, hoặc dùng JPEG đi kèm.

## 2. Biết trước bằng cách nào

- Đơn vị phán quyết là **máy ảnh × bản build iOS**, không phải từng ảnh: mỗi máy chỉ cần xét một file.
- Danh sách máy mà bộ giải của hệ thống công bố **lệch tên với EXIF** (đo 2026-10-01, macOS 27.0, 928 mục):
  - "Nikon Z 6 2" với EXIF `NIKON Z 6_2`; "Sony Alpha ILCE-7M4" với Make `SONY`, Model `ILCE-7M4`;
  - cùng một máy có hai tên ("Sony Alpha ILCE-7M IV" và "ILCE-7M4"); danh sách không nói tới chế độ nén của file.
  - **Đo trên sim 2026-10-02 (M1)**: 930 mục trên iOS 26.5, 932 trên 27.0 (thêm Leica M10-R, Leica S3, Leica V-Lux 3,
    Sony RX10V; bỏ Mamiya Leaf Credo 40MP, Phase One P40+; "Fujifilm FinePix HS20" đổi thành "… HS20 EXR"), 825–934
    trên các sim 18.6 (bộ giải là MobileAsset `RawCamera.bundle`, mỗi sim một bản). Có "Nikon Z 6 2", "Sony Alpha
    ILCE-7M4", "Fujifilm X-T4"; iPhone ghi bằng mã máy ("iPhone16,1 …"); **không có máy DNG nào** (DJI, ProRAW) —
    DNG luôn đi bậc 2.
  - **`CIRAWFilter(imageURL:)` không bao giờ trả nil** (26.5, 27.0, 18.6): file rác đuôi `.ARW` cho object có
    `outputImage` rỗng 0 × 0; RAF của máy lạ (X-T4 đổi tên thành `X-Q9`) và ARW/DNG cắt cụt cho `outputImage` nil.
    "Giải được" là `outputImage` khác nil và khác rỗng. Make/Model vẫn đọc được qua ImageIO ở file máy lạ và file cắt
    cụt; file rác và 2 KB đầu của ARW thì ImageIO không đọc nổi thuộc tính (AC-9). Đổi tên máy trong ARW (Sony) hay
    DNG (DJI) thì bộ giải vẫn đọc — chỉ RAF bị bộ giải chặn theo tên máy.
- Vì thế **không khớp tên không được coi là "chưa hỗ trợ"** — đánh dấu nhầm máy đọc được tệ hơn không đánh dấu.
- **Nguồn phán quyết** đi theo ba bậc, dừng ở bậc đầu tiên cho ra kết quả:
  1. tên máy **khớp** danh sách của bộ giải hệ thống ⇒ "đọc được";
  2. không khớp ⇒ thử giải **một file có sẵn trên máy** của máy đó (chép ra thư mục tạm, không decode ảnh);
     giải được ⇒ "đọc được". Hỏng ⇒ thử thêm **một file có sẵn khác** của cùng máy; cũng hỏng mới ghi "chưa đọc
     được" (người dùng chốt 2026-10-01 — một file hỏng riêng không được kéo cả máy). Máy chỉ có đúng một file trên
     máy thì một lần hỏng là đủ;
  3. mọi file của máy đó chỉ có trên iCloud ⇒ "chưa biết" tới khi Markup mở một file (iPhone, iPad, Duo). Không tải gì chỉ để xét.
- Kết quả thật của mỗi lần Markup mở file **đè** phán quyết "chưa biết". Máy đã "đọc được" mà một file vẫn hỏng
  (chế độ nén lạ) thì chỉ file đó báo lỗi; máy không bị đổi phán quyết.
- Phán quyết gắn với **bản build iOS**: lên bản build mới thì xét lại ở lần mở app kế tiếp.
- "Ảnh này là RAW-only" lấy từ đuôi tên file đã index, qua **cùng bảng đuôi** của nhãn định dạng trên tile.
  App có **một** bảng đuôi RAW duy nhất — bảng của nhãn định dạng tile, thêm `FFF` — dùng chung cho nhãn định dạng
  trong viewer, smart album kiểu RAW và luật RAW-only này (người dùng chốt 2026-10-01).
  Cặp RAW+JPEG không được đánh dấu ở lưới: lưới, viewer và mọi màn khác vẫn hiện JPEG bình thường.

## 3. Hiển thị

- **Tile lưới** ([FS-01.01b §6](../FS-01-library/01b-grid-engine-and-gestures.md)): ảnh RAW-only của máy "chưa
  đọc được" mang glyph **tam giác cảnh báo** trắng 10pt ở hàng glyph trạng thái; VoiceOver đọc "RAW not supported
  by iOS". Glyph chỉ là dấu: chạm tile vẫn mở viewer như mọi tile. Vì 10pt không đủ vùng chạm 44pt.
- **Viewer** có cùng glyph trong cụm trạng thái góc trên-phải (hình tròn kính 28pt), vùng chạm ≥ 44pt. Chạm glyph mở một thẻ:
  *"Nikon Z5II — iOS 27.0 can't read RAW files from this camera yet. You can still view the preview, but you
  can't edit the RAW."*
- **Markup** mở phải một RAW như vậy thì báo và không vào màn Markup ([FS-05.05 §6](../FS-05-markup/05-open-and-save.md)).
- Glyph phải vào từ điển icon của `DESIGN.md` §8 — người dùng tự sửa file đó.
- **Mục lọc "Unsupported RAW"** nằm trong menu con kiểu chụp ([FS-01.05 §3](../FS-01-library/05-filtering-and-sorting.md)),
  gom mọi ảnh RAW-only của máy "chưa đọc được" để chuyển DNG một lượt. Máy "chưa biết" không vào mục này.
  - Là mục thứ hai sau Panoramas không do hệ thống định nghĩa: nó hỏi bảng phán quyết (§5), không hỏi bitmask.
  - Có cả trong menu lọc của màn album ([FS-06.09](../FS-06-collections/09-album-filter-menu.md)): ở đó lọc bằng
    danh sách id ảnh lấy từ index, giới hạn trong tập id của album, như Panoramas do ShotDex ghép.
- **Thông báo**, một câu nói máy, một câu nói việc cần làm (tiếng Anh, qua String Catalog):
  - biết máy: *"iOS 27.0 doesn't support RAW files from the Nikon Z5II yet. Convert the file to DNG with Adobe DNG
    Converter, or wait for an iOS update that adds this camera."*;
  - không có tên máy trong EXIF: như trên, thay tên máy bằng đuôi file (*"RAW files like this .ARW"*);
  - file DNG vẫn hỏng và không có JPEG đi kèm: *"iOS 27.0 can't read this DNG file. Convert the original again
    with the latest Adobe DNG Converter, or share it to edit on a computer."*, hai nút **Share Original** · **OK**.
    Share Original gửi nguyên byte file gốc qua share sheet. Vì NF-04 bắt mọi lỗi có lối ra.
    Settings → Metadata When Sharing không phải All Metadata thì Share Original đi qua alert RAW của
    [FS-08.06 §5](../FS-08-settings/06-share-metadata-privacy.md): **Share as JPEG** mờ kèm lý do *"iOS can't read
    this RAW yet"* (không render được RAW này); còn **Share RAW with Location** · **Skip**.
- Tên máy lấy từ index đã chuẩn hoá ([BD-05](../../01-basic-design/BD-05-imaging-business-rules.md)); chưa index thì
  đọc Make/Model trong đầu file lúc mở. Phiên bản iOS lấy từ hệ thống, không viết cứng.
- Phán quyết đã có thì **không tải gì để biết**: câu trả lời lấy từ index, không có spinner iCloud.
- **Cặp RAW+JPEG mở bằng Markup thì hỏi trước**, máy đọc được hay không: action sheet *"Edit which version?"* →
  **Edit RAW** · **Edit JPEG** · **Cancel**. Khi nào không hỏi: [FS-05.05 §2](../FS-05-markup/05-open-and-save.md).
  - Máy "chưa đọc được": Edit RAW mờ, kèm dòng lý do *"iOS can't read this RAW yet"*.
  - Không nhớ lựa chọn: lần sau lại hỏi.
  - Cặp có bản sửa ShotDex trên RAW mà chọn **Edit JPEG**: bản sửa mang sang JPEG, bỏ năm thông số chỉ có ở RAW.
  - Chiều ngược lại, bản sửa trên JPEG mà chọn **Edit RAW**: bản sửa đi theo sang RAW ([FS-05.05 §6](../FS-05-markup/05-open-and-save.md)).
- Lỗi của bộ giải luôn ra **đúng thông báo RAW** kể cả khi ImageIO không đọc nổi thuộc tính file — nguồn là RAW
  theo UTI của file thì không bao giờ rơi về câu chung "The photo couldn't be decoded.".

## 4. Các lối khác dùng cùng ảnh

| Lối | Hành vi |
|---|---|
| Resize | RAW-only: ảnh đó vào danh sách lỗi của lượt chạy, kèm đúng câu thông báo; ảnh khác vẫn chạy ([FS-28.01](01-resize.md)). **Cặp** RAW+JPEG mà RAW không đọc được: Resize dùng JPEG của cặp |
| Collage | hỏi trước khi thêm ảnh (dưới bảng) |
| Combine (HDR, Focus Stack, Panorama) | **đợt sau** — dòng ở `REVIEW_QUEUE.md` (người dùng chốt 2026-10-01) |
| Duplicates | không đổi — so bằng thumbnail của PhotoKit |
| Share | gửi nguyên file gốc, không cần giải |
| Ảnh trên file server | **đợt sau** — dòng ở `REVIEW_QUEUE.md`. Hướng khi làm: cùng thông báo, cùng luật cặp RAW+JPEG ([FS-17](../FS-17-import-from-server/README.md)) |

- **Thêm RAW "chưa đọc được" vào Collage thì hỏi trước**, một lần cho cả lượt thêm.
  Vì luật intent: không bao giờ âm thầm xuất ra bản xem trước.
  - *"2 RAW photos can't be read on this iOS"* — *"Convert them to JPEG first? ShotDex uses the JPEG preview
    inside the RAW (1616 × 1080)."* Các ảnh khác cỡ thì nêu cỡ nhỏ nhất.
  - **Convert to JPEG** — dùng bản xem trước nhúng ở đúng cỡ của nó; không ghi gì vào thư viện.
  - **Skip These 2** — thêm các ảnh còn lại; **Cancel** — không thêm ảnh nào.

## 5. Dữ liệu

- Phán quyết là **kết quả quét**, không phải dữ liệu người dùng: bảng vệ tinh mới, một dòng mỗi máy × bản build
  iOS (máy · bản build · kết quả · nguồn: danh sách / thử file / Markup · lúc nào).
- Không thêm cột vào bảng metadata chính ([BD-02 §1](../../01-basic-design/BD-02-database-design.md)).
- Lưới không hỏi database ở từng ô ([NF-01](../../04-non-functional-design/NF-01-performance.md)): dấu đi cùng lượt nạp lưới.
- Có bảng mới thì sửa BD-02 §3 trong cùng lượt làm; app chưa release nên không cần tương thích ngược.

## 6. Tiêu chí nghiệm thu

iOS 27.0 trong bảng là ví dụ; câu thật lấy phiên bản từ hệ thống.

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | 12 NEF RAW-only, EXIF `NIKON Z 6_2`, danh sách hệ thống có "Nikon Z 6 2" | lượt xét phán quyết chạy | máy ghi "đọc được"; 0 trong 12 tile có dấu | ✅ `RAWVerdictPassTests.listedCameraIsReadableWithoutAProbe`, `RAWDecoderVerdictTests` (tên đo trên 26.5 + danh sách thật của sim), `RAWVerdictStoreTests`, `FileTypeBadgeTests.oneListEverywhere`; "0 dấu" theo lưới: task 4 |
| AC-2 | 8 ARW RAW-only (có sẵn trên máy) của máy không khớp danh sách, bộ giải trả rỗng, và 5 HEIC | lượt xét chạy xong | đúng 8 tile có glyph tam giác ở hàng glyph trạng thái, VoiceOver đọc "RAW not supported by iOS"; 5 HEIC không có; chạm tile mở viewer | ✅ `UnsupportedRAWIndexTests.refusedCameraMarksItsRAWsOnly` (8 / 0 HEIC, thử đúng 2 file), `.secondFileDecodingKeepsTheCameraReadable` (Q5), `.onlyLocalFileRefusedMarks`, `.pairKeptAsRAWIsNotMarked`, `.otherBuildsVerdictIsIgnored`; `SystemRAWDecoderProbeTests` (bộ giải thật của sim: RAF máy X-Q9 → từ chối, ARW → đọc, cặp hai thứ tự) · iPhone 17 26.5 (2026-10-02, `unsupported-raw-grid.json`): sau Re-index lượt xét ghi Fujifilm X-Q9 = unreadable (file), tile `M3D.RAF` có tam giác trắng ở hàng glyph (ô trống vì Photos không trả thumbnail cho RAF này — M3), dump: *Photo, file type RAW, ISO 160 · 16mm · f/3.6, RAW not supported by iOS*; các RAW khác (Sony, DJI, Leica, OM) và HEIC không có. Chạm tile mở viewer: AC-17. iPad Pro 13 26.5 dọc (MCP + `Tools/sim-shot`): sau Re-index, tile `M3D.RAF` có tam giác ở hàng glyph. Duo, 18.6: chưa chụp |
| AC-3 | 1 ảnh của AC-2, máy tên "Sony ILCE-7M5" trong index | Markup | thông báo đủ hai câu, có "Sony ILCE-7M5" và "iOS 27.0"; màn Markup không mở | ✅ `UnsupportedRAWMessageTests` (câu đúng chữ; từ index trước khi tải gì; từ đầu file RAF máy X-Q9), `MarkupEntryTests.anUnreadableRAWIsNamed` |
| AC-4 | ảnh của AC-2 chỉ có trên iCloud, phán quyết đã có | hỏi ảnh này đọc được không | câu trả lời ≤ 1 s từ index, 0 lần hỏi bộ giải hay Photos | ✅ `UnsupportedRAWGateTimingTests.answerComesFromTheIndexAlone` (index 6 008 dòng) |
| AC-5 | cặp RAW+JPEG của máy "chưa đọc được" | Markup, chọn Edit JPEG | action sheet *Edit which version?* có Edit RAW mờ kèm *iOS can't read this RAW yet*; Markup mở JPEG | ✅ `EditSourceChoiceTests` (cặp ở cả hai thứ tự file; RAW mờ kèm lý do; mở đúng bản đã chọn) |
| AC-6 | ARW RAW-only, Make/Model trong EXIF rỗng, bộ giải trả rỗng | Markup | thông báo nói ".ARW", không có tên máy; trước đó tile **không** có dấu (không biết ≠ chưa hỗ trợ) | ✅ `UnsupportedRAWNoCameraTests.messageNamesTheExtension`, `.noCameraIsNeverMarked` (bộ giải từ chối mọi thứ, ARW không Make/Model: không xét, 0 id); Markup đọc đầu file không có máy → câu ".ARW": `PhotoRenderServiceInspectTests.firstTwoKilobytesOfAnARWAreUnsupported` |
| AC-7 | file DNG RAW-only mà bộ giải trả rỗng | Markup | thông báo "can't read this DNG file" kèm câu nhắc "latest Adobe DNG Converter"; hai nút Share Original · OK | ✅ `UnsupportedRAWDNGTests` (câu DNG đúng chữ, Share Original chỉ cho DNG; DNG DJI cắt còn 200 KB; Markup có nút) |
| AC-8 | như AC-7; Settings → Metadata When Sharing = All Metadata | bấm Share Original | share sheet mở với đúng file DNG gốc, cùng số byte với tài nguyên gốc trong Photos; đổi Settings sang No Location rồi bấm lại → alert RAW của FS-08.06 có Share as JPEG mờ kèm *iOS can't read this RAW yet*, chọn Share RAW with Location → cùng file DNG nguyên byte | ✅ `UnsupportedRAWShareTests.unreadableRAWDimsShareAsJPEG`, `.originalLeavesByteForByte` (DNG hỏng: All Metadata và Share RAW with Location đều ra đúng tên, đúng từng byte), `.sharesCarryTheUnreadableSet` (mọi lối Share truyền tập ảnh không đọc được; Share Original truyền chính ảnh đó) · iPhone 17 26.5, Settings = No Location: Share Original từ alert `M3F.DNG` → alert RAW của FS-08.06 *This RAW file can't have its location removed* với **Share as JPEG mờ** + "iOS can't read this RAW yet, so it can't be shared as a JPEG." → Share RAW with Location → share sheet *M3F · Location removed / RAW files keep their location*. Đếm byte file đã share trên sim: chỉ qua test (sim không có đích lưu file để so) |
| AC-9 | file RAW mà ImageIO không đọc nổi cả thuộc tính | Markup | vẫn là thông báo RAW (dạng có tên máy hoặc đuôi file), không phải "The photo couldn't be decoded." | ✅ `PhotoRenderServiceInspectTests.unreadableHeaderOfARAWIsUnsupported` (file rác đuôi `.ARW`, và cùng file không đuôi với UTI ARW), `.firstTwoKilobytesOfAnARWAreUnsupported` (2 KB đầu ARW thật: `.unsupportedRAW`, câu "RAW files like this .ARW", không có "couldn't be decoded"), `.junkJPEGIsStillCannotDecode` |
| AC-10 | máy "chưa biết" (mọi file chỉ trên iCloud), 6 ảnh; Markup mở 1 ảnh và bộ giải hỏng | đóng thông báo, về lưới | 6 tile của máy đó có dấu, không cần mở lại app | ✅ `UnsupportedRAWEditorVerdictTests.refusalMarksAnUnknownCamera` (6 ARW chỉ trên iCloud: 0 dấu → Markup bị từ chối ở 1 ảnh → đủ 6 dấu, không chạy lại lượt xét), `.readableCameraStaysReadable`, `.openingSettlesUnknownAsReadable`, `.markupSaysWhetherTheRAWOpened`, `.markupReportsItsOpening`. Trên sim không dựng được máy "chưa biết" (không có ảnh chỉ trên iCloud; lượt xét lúc mở app xét lại ngay) → ảnh lưới chờ máy thật |
| AC-11 | phán quyết "chưa đọc được" ghi ở iOS 27.0; máy lên 27.1 và bộ giải đọc được | mở app | máy được xét lại, 0 tile còn dấu, Markup mở bình thường | ✅ `UnsupportedRAWNewBuildTests.updateThatReadsTheCameraClearsTheMarks` (ghi "chưa đọc được" ở build 27.0; build 27.1 đọc được qua file hoặc qua danh sách → 0 dấu, Markup không bị chặn; dòng của build cũ ở yên). Build lấy từ `operatingSystemVersionString` của sim/máy (`RAWDecoderVerdictTests.buildFromVersionString`), không từ `kern.osversion` (trên sim là build của Mac) |
| AC-12 | 3 ARW RAW-only của máy không khớp danh sách, cả 3 chỉ trên iCloud | lượt xét chạy xong | máy ghi "chưa biết"; 0 byte tải về; 0 tile có dấu | ✅ `RAWVerdictPassTests.iCloudOnlyCameraIsUnknown`, `.unknownIsRejudgedWhenAFileArrives`, `.systemProbeNeverUsesTheNetwork`; 0 tile có dấu khi máy "chưa biết": `UnsupportedRAWIndexTests` (task 4). Máy thật cho phần 0 byte iCloud |
| AC-13 | 8 ảnh của AC-2, 3 ảnh của AC-12, 5 HEIC; một album chứa 4 ảnh của AC-2 + 2 HEIC | chọn **Unsupported RAW** trong menu con kiểu chụp, ở Library rồi ở album đó | Library còn đúng 8 ảnh của AC-2; album còn đúng 4 | ✅ `UnsupportedRAWFilterTests.libraryKeepsTheEight` (8 ARW máy chưa đọc được + 3 ARW máy chưa biết + 5 HEIC → SQL giữ đúng 8), `.albumByIdentifiers` (album 4 ARW + 2 HEIC → 4; không id nào → không ảnh nào), `.inTheMenuAndTheChip` · iPhone 17 26.5 (2026-10-02): Filter → Capture Kind có **Unsupported RAW** (cuối, `exclamationmark.triangle`); chọn → chip "Unsupported RAW", lưới còn 1 ảnh `M3D.RAF` (*1 Photo*). Màn album: chỉ qua test (cùng menu `allCases`) |
| AC-14 | Resize 4 ảnh: 2 JPEG + 1 ảnh của AC-2 + 1 cặp RAW+JPEG của máy "chưa đọc được" | chạy Resize | 3 bản mới trong Photos (bản của cặp làm từ JPEG của cặp); danh sách lỗi có 1 dòng mang câu của AC-3; không tạo file từ bản xem trước | ✅ `CompressionRAWPairTests` (vòng chạy: 3 bản, 1 dòng lỗi, chỉ xoá 3 gốc; `unreadablePairUsesJPEG`; preview lấy ảnh đọc được đầu tiên), `PhotoRenderServiceInspectTests` (bộ giải từ chối → `.unsupportedRAW`); câu của AC-3 trong dòng lỗi: `UnsupportedRAWMessageTests.resizeFallsBackOnTheNamedError` (lỗi mang câu AC-3, cặp vẫn về JPEG) — dòng lỗi là `localizedDescription` của lỗi đó |
| AC-15 | Collage, chọn 4 ảnh trong đó 1 ảnh của AC-2 | thêm vào collage | hỏi *1 RAW photo can't be read on this iOS* với Convert to JPEG · Skip These 1 · Cancel; Convert → ô đó dùng bản xem trước đúng cỡ nhúng, 0 asset mới trước khi Save; Skip → collage 3 ảnh; Cancel → không thêm ảnh nào | ✅ `UnsupportedRAWGateTests` (chỉ hỏi khi có RAW không đọc được; Convert giữ 4, Skip giữ 3, Cancel không thêm gì; chữ đúng cả số ít/nhiều + cỡ; bản xem trước nhúng của RAF máy lạ 4416 × 2944, cắt theo cỡ ô; mọi lối vào Collage — Library, album, smart album, picker trong Collage — đều hỏi; ô đã Convert vẽ từ bản xem trước cả trên canvas lẫn khi xuất, không ghi gì vào thư viện trước Save) · iPhone 17 26.5 (2026-10-02): chọn 3 JPG + `M3D.RAF` → Create Collage → *1 RAW photo can't be read on this iOS* / "Convert it to JPEG first? ShotDex uses the JPEG preview inside the RAW (4416 × 2944)." với **Convert to JPEG · Skip These 1 · Cancel** → Convert → collage 4 ô, ô RAF hiện bản xem trước nhúng. Skip/Cancel và Export: chỉ qua test |
| AC-16 | cặp RAW+JPEG đã có bản sửa ShotDex trên RAW: Exposure +1 và Temperature của nhóm RAW | Markup, chọn Edit JPEG | hỏi mỗi lần mở; JPEG có Exposure +1, không có năm thông số nhóm RAW | ✅ `EditSourceChoiceTests.switchingToJPEGDropsRAWOnlyKinds`, `.sameFileKeepsTheEdit`, `.everyEditAsksAgain` |
| AC-17 | ảnh của AC-2 mở trong viewer | chạm glyph tam giác ở cụm trạng thái trên-phải | thẻ có tên máy, "iOS 27.0" và câu "You can still view the preview, but you can't edit the RAW."; vùng chạm ≥ 44pt | ✅ `UnsupportedRAWViewerCardTests` (câu thẻ đúng chữ; glyph là nút riêng 44 pt, popover) · iPhone 17 26.5 (2026-10-02, `unsupported-raw-viewer.json`): viewer `M3D.RAF` có tam giác ở góc phải dòng tiêu đề bảng thông tin (chỗ glyph iCloud, dời sang trái khi có iCloud); dump: nút *RAW not supported by iOS* **44 × 44 pt** tại (344, 65), bảng thông tin 310 × 52 tại (76, 70); chạm → thẻ "Fujifilm X-Q9 — iOS 26.5 can't read RAW files from this camera yet. You can still view the preview, but you can't edit the RAW." Viewer với RAF này chỉ có spinner — Photos không trả ảnh xem trước (M3), xem báo cáo. iPad Pro 13 26.5 dọc: glyph ở góc phải bảng thông tin, chạm → cùng thẻ dạng popover. Duo, 18.6: chưa chụp |

**Chưa chứng minh được** (2026-10-02): phần cần **máy thật có iCloud** — AC-4 (0 byte khi ảnh chỉ trên iCloud), AC-10
(ảnh lưới của máy "chưa biết"), AC-12 (0 byte); và ảnh trên **Duo, iOS 18.6** cho tile, viewer, action sheet — đã chụp iPhone 17 26.5 và iPad Pro 13 26.5 dọc. Fixture "máy chưa đọc được" là RAF X-T4 đổi tên máy thành `X-Q9` (bộ giải thật từ chối),
tổng hợp lúc chạy test; không có máy thật nào chưa được iOS 26.5 hỗ trợ.

## 7. Rủi ro đã biết

| Rủi ro | Xử lý |
|---|---|
| Danh sách máy trên iOS có thể khác bản macOS đã đo | đã đo (M1, §2): 930 / 932 mục, khác nhau 9 dòng; bậc 1 chỉ ghi "đọc được", nên lệch tên chỉ đẩy máy xuống bậc 2 |
| Thứ tự file của cặp RAW+JPEG: index có thể ghi tên file RAW, làm cặp trông như RAW-only | **đo M3 (sim 26.5, 2026-10-02)**: cặp theo thứ tự Photos và ShotDex tự tạo (JPEG `.photo` + RAW `.alternatePhoto`) → index ghi tên JPEG, không trông như RAW-only. Thứ tự ngược (RAW `.photo` + JPEG `.alternatePhoto`, khi người dùng chọn RAW làm bản gốc) → index ghi tên RAW. Vì vậy lượt xét hỏi `assetResources` của từng ảnh mang đuôi RAW thuộc máy không khớp (không tải gì) và ghi riêng những ảnh có kèm bản JPEG/HEIC; ảnh đó không bao giờ có dấu |
| Bản xem trước nhúng có độ phân giải khác nhau theo máy; PhotoKit có thể không trả gì | **đo M3**: Photos nhận RAW-only hỏng (ARW/DNG cắt cụt, RAF máy lạ), chỉ từ chối file rác (`PHPhotosError` 3302). `requestImage` cỡ tối đa: RAF máy lạ → **nil** (lỗi -1, tile trống) dù ImageIO đọc được bản nhúng 4416 × 2944; ARW/DNG cắt cụt → 160 × 120; ARW đọc được → 1616 × 1080. Convert to JPEG (Collage) vì thế lấy bản nhúng bằng ImageIO từ file gốc có sẵn, không qua `requestImage`. Tile trống vẫn có dấu |
| Share tắt vị trí: ImageIO không ghi được kiểu RAW nào (đo macOS 27.0: 22 kiểu, không có RAW/DNG), nên file RAW đi **còn nguyên GPS** | alert RAW của FS-08.06 §5; Share Original của RAW không đọc được đi qua alert đó với Share as JPEG mờ (§3) |
