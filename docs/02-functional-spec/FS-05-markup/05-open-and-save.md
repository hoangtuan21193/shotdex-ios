# FS-05.05 — Mở và lưu Markup

`FS-05.05` · `Features/Markup/` · `ShotDexMac/Markup/` · cập nhật 2026-12-27

**Một câu:** mở Markup từ đâu, và lưu ra gì với từng loại ảnh.

## 1. Quy tắc

- **Save as Copy là lựa chọn chính**, Save Changes là lựa chọn hai.
- **Ảnh trong thư mục và trên server không bao giờ bị ghi đè**; ở đó không có Save Changes.
- Lưu hỏng thì **ở lại màn Markup**, các lớp còn nguyên, và nói vì sao.

## 2. Lối vào

| Từ đâu | Điều kiện |
|---|---|
| Trình xem ảnh: nút **Markup** | ảnh tĩnh và Live Photo; video không có nút |
| Menu của lựa chọn: **Markup** | bật khi chọn **đúng một** ảnh, không phải video |
| Utilities › Create: hàng **Markup** | mở ô chọn ảnh trước, chọn xong vào Markup |
| Menu bar iPad và Mac: **Image › Create › Markup** | như menu của lựa chọn |
| Ảnh server: menu của ảnh, menu của lựa chọn | tải bản gốc về rồi mở |

- Trên iPhone, iPad và Duo không còn lối nào vào trình sửa ảnh (2026-12-27, [intent](../../_intents/2026-12-26-library-focus.md)):
  Edit, Copy/Paste/Sync Edits đã bỏ khỏi trình xem, lựa chọn, menu ảnh server và menu bar. Revert to Original ở lại.
- Nút Markup ở trình xem đứng sau Info trên iPhone và Duo (Favorite · Info · Markup · ⋯), cạnh Rotate trên
  thanh công cụ iPad, giữa Favorite và Share trên thanh công cụ Mac (video thì mờ). Nó mờ khi ảnh chưa sửa được hoặc đang có lượt Rotate/Revert ghi dở.
- Ảnh trong thư mục hay ổ đang không nối thì báo *Markup opens photos in Photos and in folders you can reach now.
  Connect the drive or folder and try again.* và ở nguyên chỗ cũ.
- Cặp RAW+JPEG hỏi *Edit which version?* khi ảnh ở trong Photos và ở trên server. Ảnh trong thư mục mở thẳng file đang xem.
  Cặp đã sửa ở Photos hoặc app khác thì không hỏi: chỉ ảnh đang thấy có bản sửa đó.
- Save as Copy trong Photos: màn trước mở ra ảnh mới. Bản lưu cạnh file gốc trong thư mục: hiện *Saved ‹tên› next to
  the original.* và thư mục được đọc lại để ảnh mới vào Library.

Mở lại một ảnh đã Save Changes thì các lớp cũ còn sửa được. Bản lưu bằng Save as Copy là ảnh phẳng, mở ra không
có lớp nào.

## 3. Màn hình

- Trên cùng: Undo, Redo. **Close** và **Save** ở hàng đáy trên iPhone và Duo ngoài, ở thanh trên trên iPad và
  Duo dọc; Duo ngang có Save đầu rail phải.
- Không có thanh công cụ của editor, histogram hay dải ảnh. Tiêu đề là **Markup**, iPad và Mac thêm tên file.
- **Save mờ khi chưa có gì đổi** so với lúc mở.
- Ảnh còn đang mở (tải từ iCloud có thể lâu) thì ô thêm lớp và Presets mờ: bản sửa trước đó chưa đọc xong.
- Đang gõ chữ thì Close, Undo, Redo và Save tắt; Cancel và Done của ô gõ thay chỗ.
- Mac: ◀, ⌘[ và Esc là Close (Esc bỏ chọn lớp trước); ⌘S mở màn Save, ⌘Z / ⇧⌘Z, ⌥⌘I ẩn hiện inspector, ⌫ xoá lớp
  đang chọn. Đang gõ trong ô chữ hay ô cỡ chữ thì ⌘Z, Esc và ⌫ là của ô đó. Mở từ lưới thì sidebar ẩn, đóng thì hiện lại.
- Close khi đã đổi: hộp hỏi **Discard Changes** (đỏ) và **Keep Editing**. Chưa đổi thì đóng luôn.
- Mac: còn lớp chưa lưu mà sang chỗ khác (menu Go, sidebar) hay thoát app (⌘Q) thì cũng hỏi câu đó; cửa sổ không đóng được
  (⌘W, nút đỏ mờ). Đang lưu dở thì ở nguyên màn Markup.

## 4. Màn Save Markup

| Mục | Nội dung |
|---|---|
| Format | **JPEG** (mặc định) · HEIC; nhớ lựa chọn lần trước |
| Metadata | **All Metadata** · No Location · No Metadata |
| **Save as Copy** | *A new photo in Photos, dated and placed like this one. A Live Photo is saved as a still.* |
| **Save Changes** | *Changes this photo. Photos keeps the original, so you can revert it any time.* |

- Format và Metadata chỉ áp cho Save as Copy. Save Changes giữ nguyên ngày, vị trí và metadata của ảnh.
- iPhone và Duo ngoài là sheet từ đáy; iPad và Duo trong là thẻ giữa màn; Mac là sheet dưới thanh công cụ.
- Lưu đi qua cổng lượt miễn phí / mở khoá như mọi lệnh lưu khác, có câu riêng cho Markup.
- Đang lưu thì nút hiện vòng quay và khoá cả hai nút.

## 5. Ảnh trong Photos

| | Save as Copy | Save Changes |
|---|---|---|
| Kết quả | ảnh tĩnh mới, đủ độ phân giải | chính ảnh đó đổi |
| Ảnh gốc | không đụng | Photos giữ; **Revert** trả về |
| Live Photo | ra ảnh tĩnh | vẫn động, lớp hiện ở mọi khung |
| Lớp | đã nướng vào ảnh | còn sửa được khi mở lại |
| Sau khi lưu | đóng, mở tới ảnh mới | đóng, ảnh cập nhật tại chỗ |

HEIC không mã hoá được thì lưu JPEG và báo cho người dùng. Ảnh mới vào thư viện như mọi ảnh app tạo ra; mở từ một
album thì nó vào cả album đó.

- **Ảnh có cả trong Photos lẫn trong thư mục**: Save Changes ghi vào **bản Photos**, file trong thư mục không đổi, kể cả khi
  ảnh vào Library từ thư mục trước rồi mới khớp với bản Photos (ảnh giữ mã của thư mục). Bản Photos có bản sửa, hoặc file không đọc được
  lúc này, thì trình xem trên iPhone và iPad vẽ bản Photos; ngoài ra vẽ file. **Share** trong trình xem gửi đúng bản đang vẽ. **Revert** trả bản Photos về gốc. Hướng
  xoay ShotDex giữ riêng cho ảnh đó (FS-02.04 §9d) hiện trong Markup nhưng không ghi vào Photos, vì trình xem vẫn cộng
  nó vào; Save as Copy thì có.
- **Ảnh đã sửa ở Photos hoặc app khác**: Markup mở từ ảnh đang thấy, bản sửa đó nằm dưới các lớp.
- **Ảnh bị sửa ở nơi khác trong lúc Markup đang mở** (Photos ở Split View, cửa sổ khác): Save Changes không ghi, báo lý do,
  lớp còn nguyên; Save as Copy vẫn lưu được. Thả tim không tính là sửa.
- **Bản sửa ShotDex không đọc được hết** thì không mở Markup, báo phải Revert to Original trước: lưu đè sẽ mất phần không
  đọc được.
- Lưu xong, trình xem và lưới phải bỏ ảnh đã giải mã của ảnh đó: chúng nhớ theo mã ảnh, không theo ngày sửa.

## 6. RAW

- RAW mở được như ảnh thường; bản lưu ra là JPEG hoặc HEIC, không bao giờ là RAW.
- Cặp RAW+JPEG hỏi mở bản nào trước khi vào, cùng câu hỏi với các công cụ khác (trừ khi ảnh đã sửa ở app khác, §2). Bản sửa trước
  đó giữ nguyên trên bản nào cũng vậy.
- RAW iOS không đọc được thì báo tên file và lý do, không mở màn Markup.
- Save Changes trên RAW: Photos giữ file RAW gốc, ảnh hiển thị thành bản đã markup.

## 7. Ảnh trong thư mục

- Màn Save chỉ còn **Save as Copy**, giải thích *A new file next to the original. The original is not changed.*
- Tên `DSCF4127 (edited).jpg`, trùng thì thêm số. Ảnh HEIC có thể giữ HEIC.
- Ghi vào file tạm ẩn rồi mới đổi tên, nên không bao giờ thấy file dở.
- Thư mục chỉ đọc hoặc ổ đã rút thì báo rõ, lớp còn nguyên.

## 8. Ảnh trên server

- Nút lưu là **Export…**, mở sheet xuất như Collage: Original Folder · Photos Library · Other Folder · Share.
- Sheet không có Replace Original: Markup trên server luôn ra file mới.
- Ảnh server chưa có thông số trong Library nên token chữ (máy, ống kính, phơi sáng) để trống.
- Tên `‹tên›_edited.‹đuôi›`, trùng thì thêm `(2)`. File gốc trên server không đổi.
- Mất kết nối lúc gửi thì ở lại Markup và cho thử lại.

## 9. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-70 | ảnh JPEG đang xem | chạm Markup | màn Markup mở, "Add a layer", Save mờ | `MarkupModelTests` + ảnh iPhone 17 26.5, iPad Pro 13 26.5 (ngang, dọc), Duo 27.1 màn ngoài, 2026-12-27 |
| AC-71 | video đang xem | mở menu | không có Markup | `CommandCatalogTests.viewerOffersMarkupForItsPhotoOnly` + ảnh iPhone: viên kính của video không có nút |
| AC-72 | chọn 0, 1, 2 ảnh, rồi 1 video | mở menu của lựa chọn | Markup chỉ bật với đúng 1 ảnh | `CommandCatalogTests.markupTakesExactlyOnePhoto` (0, 1, 2 ảnh, 1 video) + ảnh iPhone 0/1/2 ảnh |
| AC-73 | Utilities › Create | chạm Markup, chọn 1 ảnh | ô chọn ảnh rồi màn Markup | ui-drive `markup-entry-utilities-iphone`, `…-ipad` + ảnh; hàng có trên Duo |
| AC-74 | ảnh đã cắt 1:1 từ trước | thêm chữ, Save Changes | ảnh vẫn 1:1 và có chữ | `MarkupSaveTests.anEarlierCropSurvivesSaveChanges` (ảnh Photos), `MarkupModelTests.anEarlierEditSurvivesASave` (ảnh thư mục) |
| AC-75 | 1 lớp vừa thêm | Close | hỏi Discard Changes / Keep Editing; Keep Editing giữ lớp | ảnh iPhone 17 26.5, 2026-12-27: hộp hỏi, Keep Editing giữ lớp, Discard Changes đóng |
| AC-76 | chưa đổi gì | Close | đóng ngay, không hỏi | `MarkupModelTests.opensWithNothingChanged` + ui-drive `markup-entry-iphone`: Close đóng ngay |
| AC-77 | ảnh Photos 24MP | Save as Copy, JPEG | thư viện thêm 1 ảnh cùng kích thước, ngày, vị trí; ảnh cũ y nguyên | `MarkupSaveTests.a24MPCopyKeepsItsSize` (6000×4000 trên máy ảo), `saveAsCopyMakesAFlatPhoto` |
| AC-78 | như AC-77, No Location | Save as Copy | ảnh mới không có GPS, còn ngày và máy | `MarkupSaveTests.saveAsCopyMakesAFlatPhoto(.noLocation)`, `MarkupModelTests.aFolderPhotoGetsNewFiles` |
| AC-79 | như AC-77, No Metadata | Save as Copy | ảnh mới không có EXIF máy, lens, GPS | `MarkupSaveTests.saveAsCopyMakesAFlatPhoto(.noMetadata)`, `MarkupModelTests.aFolderPhotoGetsNewFiles` |
| AC-80 | ảnh Photos | Save Changes | cùng một ảnh, ngày và vị trí không đổi, Revert bật | `MarkupSaveTests.saveChangesKeepsThePhotoAndItsLayers`, `theViewerShowsTheNewLayersAtOnce` |
| AC-81 | ảnh vừa Save Changes | mở lại Markup | các lớp còn đó và sửa được, chữ là token | `MarkupSaveTests.saveChangesKeepsThePhotoAndItsLayers` |
| AC-82 | ảnh vừa Save Changes | Revert | ảnh gốc trở lại, không còn lớp | `MarkupSaveTests.saveChangesKeepsThePhotoAndItsLayers`, `PhotoReverterTests` |
| AC-83 | Live Photo | Save as Copy | ảnh tĩnh mới có lớp | `MarkupSaveTests.aLivePhotoIsCopiedStillAndChangedMoving` (Live Photo tự tạo trên máy ảo) |
| AC-84 | Live Photo | Save Changes | vẫn là Live Photo, lớp có ở mọi khung | `MarkupSaveTests.aLivePhotoIsCopiedStillAndChangedMoving` (lưu vào Photos, đọc lại video ở 0,1 và 0,8 giây), `everyLiveFrameHasTheLayers` |
| AC-85 | ảnh RAW đọc được | thêm chữ, Save as Copy | ra JPEG đủ độ phân giải, RAW không đổi | `MarkupEntryTests.aRAWSavesAsAJPEG` với RAW mẫu X-T4 (bỏ qua khi máy không có file mẫu) |
| AC-86 | cặp RAW+JPEG | chạm Markup | hỏi mở bản nào, mở đúng bản đã chọn | `MarkupEntryTests.thePairOpensTheFileChosen` + ảnh hộp hỏi iPhone, iPad |
| AC-87 | RAW iOS không đọc được | chạm Markup | báo tên file, không vào màn Markup | `MarkupEntryTests.anUnreadableRAWIsNamed` + ảnh iPhone |
| AC-88 | ảnh trong thư mục | Save as Copy hai lần | `‹tên› (edited)` và bản đánh số; gốc cùng mã băm; không có Save Changes | `MarkupModelTests.aFolderPhotoGetsNewFiles`; Mac: `MacMarkupTests.aFolderCopyIsAPhotoOfItsOwn`, `mac-markup-folder.json` |
| AC-89 | ảnh trên server | Export… → Original Folder | file `_edited` cạnh file gốc, gốc không đổi | `ServerEditMenuTests`, `MarkupEntryTests.aServerPhotoGetsAnEditedCopyBesideIt` + server WebDAV thử trên iPhone và iPad 2026-12-27: `DSC04101_edited.jpg` cạnh gốc, gốc cùng mã băm |
| AC-90 | hết lượt miễn phí, chưa mở khoá | chạm Save as Copy | màn mở khoá với câu của Markup; đóng lại thì lớp còn nguyên | `PurchaseGateTests`, `OutputGateTests.outputsAreGatedDraftsAreKept` + ảnh iPhone: "Saving Markup needs ShotDex Unlock.", đóng lại lớp còn nguyên |
| AC-91 | thư mục chỉ đọc | Save as Copy | báo lỗi, vẫn ở Markup, lớp còn nguyên | `MarkupModelTests.aReadOnlyFolderKeepsTheLayers` |
| AC-92 | Mac, chọn 1 ảnh | Image › Create › Markup | màn Markup có 8 loại lớp; không có nút Pen, Marker, Sign, Presets | `MacMarkupTests.theAddTilesAreTheMacsLayers`, `mac-markup.json`, `mac-markup-folder.json` (thư viện demo, sáng và tối, 2026-12-27) |
| AC-93 | ảnh đã sửa, còn đang mở | chạm Text, Pen, Oval, Presets | không thêm lớp nào; mở xong bản sửa cũ còn nguyên, Save mờ | `MarkupModelTests.aPhotoStillOpeningTakesNoLayers` |
| AC-94 | cặp RAW+JPEG đã sửa ở app khác | mở Markup, thêm lớp, Save Changes | không hỏi bản nào; ảnh lưu có cả bản sửa kia và lớp | `MarkupSaveTests.anotherAppsEditOfAPairStaysUnderTheLayers` với RAW mẫu X-T4; trên Mac: chưa chạy |
| AC-95 | ảnh 48MP có nét vẽ, chữ, kính lúp | Save as Copy | ra 8064×6048; bộ nhớ đỉnh tăng < 900MB | `MarkupModelTests.a48MPSaveStaysInMemory` — máy ảo iPhone 17 26.5, 2026-12-27: tăng 524MB (196 → 720MB); máy thật: chưa |
| AC-96 | Markup đang mở, ảnh bị sửa ở nơi khác | Save Changes | không ghi đè bản sửa kia, báo lý do, lớp còn nguyên; Save as Copy vẫn được | `MarkupSaveTests.anEditMadeMeanwhileIsNotWrittenOver` |
| AC-97 | Mac, 1 lớp chưa lưu | Go › Albums, ⌘W, ⌘Q | hỏi Discard changes?; Keep Editing giữ lớp và ở lại; ⌘W không đóng; Discard Changes tới Albums | `mac-markup-leave.json` (thư viện demo) + ảnh, 2026-12-27; lúc đang lưu dở: chưa |
| AC-98 | ảnh vào Library từ thư mục trước, sau đó khớp với bản trong Photos | Markup, Save Changes, rồi Revert | mở bản Photos và có Save Changes; bản Photos đổi, file y nguyên; trình xem và ô lưới vẽ lại bản Photos, Share gửi bản có lớp; Revert trả bản Photos về gốc | `MarkupSaveTests.aFolderPhotoAlsoInPhotosSavesToItsPhotosCopy`, `theTileOfAPhotoInBothPlacesShowsTheSavedMarkup` (ô lưới) |
| AC-99 | iPhone, iPad, Duo | mở trình xem một ảnh, lựa chọn và ⋯, menu nhấn giữ, ảnh server, menu bar iPad | không có Edit, Copy/Paste/Sync Edits hay Show Original, không phím ⌘E, ⇧⌘C, ⇧⌘V; Markup và Revert to Original còn đó | `CommandCatalogTests.noListOffersAnEditor`, `ServerEditMenuTests` + ảnh iPhone 17, iPad 13 ngang và dọc, Duo ngoài, 2026-12-27; Duo trong: chưa |

**Chưa chứng minh được:** trên Mac: lưu thật vào Photos (Save as Copy, Save Changes) và ảnh vừa ở Photos vừa ở
thư mục — bản demo thay Photos bằng file tạm, app Mac không chạy trên thư viện thật; bộ nhớ AC-95 trên máy thật. Trình xem
trên Duo mới chụp ở màn ngoài và cửa sổ 501×669, chưa chụp ở 951×669; chưa chạy trên iOS trước 26 vì máy không có runtime (2026-12-27).
