# FS-06.12 — Giữ smart album thành một album trong Photos

`FS-06.12` · tier B · `Features/Albums/SmartAlbumEditorSheet.swift` · `Features/Albums/SmartAlbumDetailScreen.swift` ·
`Data/Sources/PhotoLibraryService.swift` (`createAlbum`, `addAssets`, `removeAssets`) · bảng mới · cập nhật 2026-11-08 (mặc định bật, Mac §9)

**Một câu:** người dùng bật một công tắc trên smart album, ShotDex giữ một **album thật trong app Photos** luôn có
đúng những ảnh đó. Nhờ vậy người dùng mở được tập ảnh ấy trong Photos để làm những việc chỉ Photos làm được, trước
hết là **Move to Shared Library**.

Nguồn: [intent 2026-11-06-photos-album-from-smart-album](../../_intents/2026-11-06-photos-album-from-smart-album.md).
Liền kề: [08 Smart Album](08-smart-albums.md) · [11 Shared Library](11-shared-library.md) · điều kiện Also on Server
[FS-19.07 §7](../FS-19-photo-sources/07-on-server-check.md) · lượt kiểm nền [FS-19.07 §6](../FS-19-photo-sources/07-on-server-check.md).

## 1. Người dùng cần gì

Gia đình hai Apple Account, iCloud đầy. Ảnh đã có trên NAS (smart album *Also on NAS Home › Shared*) cần đưa vào iCloud
Shared Library. PhotoKit **không có API** đưa ảnh vào Shared Library (SDK iOS 27.1, kiểm 2026-11-06). Chỉ app Photos
làm được: chọn ảnh → Move to Shared Library. Smart album của ShotDex không hiện trong Photos, và tập ảnh lớn dần mỗi
đợt kiểm NAS, qua nhiều ngày. Chép tay một lần thì album đứng yên.

## 2. Phạm vi

**Có:**
- Công tắc **Show in Photos App** trên smart album (tên cũ *Keep in Photos*, đổi 2026-11-22 vì người dùng không hiểu
  nó làm gì — chữ phải nói rõ smart album **cũng hiện** thành một album trong app Photos), **mặc định bật** cho mọi
  smart album, cũ, mới lẫn bản Duplicate (người dùng chốt 2026-11-08 và 2026-11-22). Bật thì tạo một album thường trong Photos. Smart album không có điều kiện nào thì không tạo album.
- Đồng bộ liên tục: thêm ảnh mới khớp, bỏ ảnh không còn khớp. Album Photos **luôn bằng** smart album (người dùng chốt
  2026-11-06: ghi đè cả thay đổi tay trong Photos).
- Chạy khi app ở trước mặt **và ở nền**, cùng lượt kiểm On Server (người dùng chốt 2026-11-06).
- Dòng trạng thái trên màn smart album, kèm một câu hướng dẫn Move to Shared Library.
- Mọi smart album bật được, không riêng Also on Server.

**Cố ý không có:**
- Chuyển ảnh vào Shared Library. PhotoKit không cho. Người dùng tự làm trong Photos.
- Biết ảnh nào đã ở Shared Library. Đó là spike của [FS-06.11](11-shared-library.md). Chưa có API thì không đoán.
- Xoá ảnh. Đồng bộ chỉ thêm/bỏ ảnh **khỏi album**, không bao giờ xoá ảnh khỏi thư viện.
- Album thường của người dùng làm đích. ShotDex chỉ đụng album do chính nó tạo cho smart album đó.
- ~~Mac — ngoài phạm vi lần này (intent Q7).~~ Mac có từ 2026-11-08, xem §9.
- Folder Photos (`PHCollectionList`) để gom các album đồng bộ.

## 3. Trạng thái màn hình

Dòng trạng thái nằm dưới thanh điều kiện của smart album, sau dòng tiến độ On Server nếu có. Dùng cùng kiểu chữ phụ.

| Trạng thái | Hiển thị |
|---|---|
| tắt | không có dòng |
| đang tạo / đang đồng bộ | `Updating album in Photos…` |
| đã đồng bộ | `In Photos · 1,284 photos · Updated 2 min ago`, số ít `In Photos · 1 photo` (String Catalog one/other) (album trong Photos cùng tên smart album nên không nhắc lại tên — tên dài làm dòng bị cắt trên iPhone 402pt) và dưới đó `To share these, open the album in Photos and choose Move to Shared Library.` |
| đã đồng bộ, 0 ảnh | `In Photos · No photos yet`, không có câu hướng dẫn (ux-review 2026-11-07) |
| chờ (smart album còn đang kiểm On Server) | như *đã đồng bộ*. Album chỉ có ảnh đã kiểm xong, số đếm tăng dần |
| album bị xoá trong Photos | `The album was deleted in Photos. Show in Photos App is off.` Công tắc về tắt |
| quyền `.limited` / bị từ chối | công tắc tắt và không bật được. Chân công tắc ghi `Show in Photos App needs Full Photos Access.` (đang bật thì thêm `The album in Photos isn’t updating.`) + nút mở Settings — cùng câu với dòng trạng thái và chân checkbox trên Mac. — kể cả khi quyền rơi xuống Limited giữa lượt: lượt dừng sau lô đang ghi, không ghi thêm lô nào |
| lỗi ghi PhotoKit | `Couldn't update the album in Photos. Will try again.` Lần sau thử lại |

## 4. Hành vi

- **Bật:** công tắc **Show in Photos App** ở cuối Smart Album editor, dưới Conditions (§6). Chân công tắc:
  `This album also appears in the Photos app and stays up to date.` Lưu sheet là tạo album tên = tên smart album. Trùng
  tên với album có sẵn thì **vẫn tạo album mới** (Photos cho phép trùng tên), không bao giờ dùng album có sẵn.
- **Đồng bộ:** tập đích = các mục **Photos** smart album khớp lúc đó, kể cả lọc của chính nó, **không** kể menu Filter
  tạm của màn ([FS-06.09](09-album-filter-menu.md)). Ảnh riêng của nguồn thư mục/server (không có PHAsset) bị bỏ qua.
  So với nội dung hiện tại của album trong Photos: thêm phần thiếu, bỏ phần thừa.
- **Khi nào:** sau mỗi lần tập khớp có thể đổi — lưu sheet, xong một đợt kiểm On Server, PhotoKit báo đổi thư viện
  (thêm, xoá, sửa metadata), index ghi xong một lô. Gom lại: tối đa một lượt mỗi 10 giây cho mỗi album. Ở nền: chạy ở
  cuối lượt nền của `OnServerBackground` (`afterPass`). Album không có điều kiện On Server thì chưa có slot nền riêng —
  nó đồng bộ khi app về trước mặt (2026-11-07, theo code).
- **Lô:** thêm/bỏ tối đa 500 ảnh mỗi `performChanges`, ngoài main thread. Huỷ được giữa lượt (app ra nền hết giờ):
  lượt sau tính lại từ đầu, vì so với nội dung thật của album nên không mất gì.
- **Chung hàng với Event Albums (2026-11-22):** mọi `performChanges` của Show in Photos App và của Event Albums
  (FS-25.02) đi qua một hàng duy nhất `PhotoLibraryWriteQueue` (`Data/Sources`, tạo một lần ở `AppDependencies` /
  `MacDependencies`): mỗi lúc chỉ một thay đổi, hai bên lần lượt từng lô, lô của mỗi bên giữ đúng thứ tự gửi; lô đang
  chờ mà lượt bị huỷ thì bỏ, không chạy. Trước đó hai luồng ghi chạy song song sau mỗi lần index, mỗi lô của bên này
  làm PhotoKit báo đổi thư viện và kích lại lượt của bên kia. Kiểm bằng `PhotoLibraryWriteQueueTests`.
- **Đổi tên smart album:** đổi tên album trong Photos theo. Người dùng tự đổi tên trong Photos thì lần sau bị ghi đè
  (cùng luật ghi đè).
- **Tắt** công tắc hoặc **xoá smart album:** ShotDex thôi đụng tới album; album còn nguyên trong Photos với ảnh của nó.
  Hộp xoá smart album nói thêm: `This deletes the smart album. The album "Shared NAS" stays in the Photos app, but it no longer updates.`
- **Album vừa tạo mà mất chủ** (smart album bị tắt hoặc xoá giữa lúc tạo album và lúc ghi id): lượt xoá đúng album
  vừa tạo đó (qua hàng đợi ghi chung), không để album mồ côi trong Photos; không bao giờ xoá album nào khác.
  Ngay trước khi tạo, lượt đọc lại công tắc. Kiểm bằng `PhotosAlbumSyncTests.linkOffDuringCreateLeavesNoOrphan`.
- **Album bị xoá trong Photos** (change observer thấy collection không còn): tắt đồng bộ, ghi trạng thái §3. Không tạo
  lại tự động.
- **Bật lại sau khi tắt:** **dùng lại** album cũ nếu nó còn trong Photos (người dùng chốt 2026-11-06 — có thể đã chia
  sẻ hay đặt nó vào folder trong Photos), rồi đồng bộ đè như thường. Album cũ đã bị xoá → tạo album mới. Vì vậy tắt
  công tắc chỉ đặt `isEnabled = 0`, giữ `collectionLocalId`.
- **Hướng dẫn:** câu `To share these, open the album in Photos and choose Move to Shared Library.` chỉ là chữ, không
  có nút (người dùng chốt 2026-11-06). Không có URL công khai mở thẳng một album trong Photos.

## 5. Dữ liệu

- Bảng riêng `smart_album_photos_album` (migration mới): `smartAlbumId` (khoá chính), `collectionLocalId`,
  `isEnabled`, `lastSyncedAt`, `lastError`, `assetCount`. Đây là lựa chọn của người dùng, **không** nằm trong
  `photo_metadata` và không bị Clear Local Metadata Index xoá ([BD-02](../../01-basic-design/BD-02-database-design.md)).
  Không khoá ngoại tới `smart_albums`: xoá smart album thì xoá dòng này trong cùng transaction.
- App chưa release → không tương thích ngược.
- Tập đích tính bằng **một** truy vấn smart album hiện có. Nội dung album Photos đọc bằng một `PHAsset.fetchAssets(in:)`.
  Hiệu hai tập tính trên `Set<String>` của `localIdentifier`, không truy vấn từng ảnh ([NF-01](../../04-non-functional-design/NF-01-performance.md)).

## 6. Ràng buộc

- **Tier B**, hàng chuẩn của Form (toggle + chân chữ). Không token, màu hay bo góc mới ([DESIGN.md](../../../DESIGN.md)).
  Công tắc nằm trong **editor**, section cuối dưới Conditions (người dùng chốt 2026-11-06). Layout hai cột (Duo trong) đặt nó cuối cột trái, dưới Match. Duo trong 951×669: section
  này được phép nằm dưới mép (cuộn mới thấy); FS-06.08 AC-4 (3 điều kiện + Add Condition thấy trọn) vẫn phải đạt.
- Board phải vẽ trước khi code: `PH_/IP_/DI_/DC_SmartAlbumEditor` (công tắc) và `PH_/IP_/DI_/DC_SmartAlbum` (dòng
  trạng thái + câu hướng dẫn). Cả bản sáng và tối.
- Nhánh iOS 26 / trước 26: không khác về hành vi. Dòng trạng thái theo vị trí thanh điều kiện của từng nhánh.
- Không chặn main thread; 55.000 ảnh thêm lần đầu chạy theo lô 500 ảnh, có tiến độ (`Updating album in Photos… 12,000 of 55,000`).
- Chữ qua String Catalog, tiếng Anh kiểu Mỹ; số đếm qua FormatStyle; plural qua catalog.
- Không test bằng ảnh có mặt người.

## 7. Tiêu chí nghiệm thu

Thư viện thử trên simulator iPhone 17 iOS 26.5 (và 18.6 cho AC-UI). Không có ảnh mặt người.

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | spike, iPhone thật, Shared Library 2 người, album "Sync Test" 20 ảnh do ShotDex đồng bộ | trong Photos: Select All → Move to Shared Library; mở ShotDex, chờ một lượt đồng bộ | ghi: `localIdentifier` của 20 ảnh có đổi không; album còn 20 ảnh không; lượt đồng bộ có thêm/bỏ ảnh nào không. Đạt khi 0 ảnh bị thêm/bỏ | ⚠️ chưa có — spike, ghi số vào intent. **Không đạt thì dừng spec** và quay lại intent |
| AC-2 | smart album "Shared NAS" khớp 120 ảnh, quyền Full | bật Show in Photos App, Save | Photos có một album mới "Shared NAS" chứa đúng 120 ảnh đó; dòng trạng thái `In Photos · 120 photos · Updated …` | `PhotosAlbumSyncTests.createsAndFills` + đầu-cuối trên sim iPhone 26.5: album "On NAS · Shared" 6 ảnh được tạo trong Photos, dòng `In Photos · 6 photos · Updated …` — ảnh `build/screens/aos/` (iPhone 17 26.5, 2026-11-07) |
| AC-3 | đã có album "Shared NAS" do người dùng tạo, 5 ảnh | bật Show in Photos App cho smart album cùng tên | album mới được tạo; album của người dùng vẫn 5 ảnh, không bị đụng | `PhotosAlbumSyncTests.neverAdoptsUserAlbum` |
| AC-4 | album đồng bộ 120 ảnh; một đợt On Server kiểm xong thêm 30 ảnh khớp và 4 ảnh thôi khớp | xong đợt kiểm | trong ≤ 10 s album Photos có 146 ảnh: 30 ảnh mới có, 4 ảnh kia không còn; 4 ảnh vẫn còn trong thư viện | `PhotosAlbumSyncTests.followsMatchChanges` (≤ 10 s: `PhotosAlbumSync.minimumGap`, nối kích hoạt ở task 8) |
| AC-5 | album đồng bộ 120 ảnh; người dùng trong Photos thêm tay 3 ảnh khác và bỏ 2 ảnh của album | mở ShotDex | sau một lượt album lại đúng 120 ảnh của smart album | `PhotosAlbumSyncTests.overwritesManualEdits` |
| AC-6 | smart album khớp 100 ảnh, 10 trong đó chưa kiểm On Server xong | đồng bộ | album Photos có 90 ảnh; 10 ảnh chưa kiểm không có | theo SQL Also on Server: chưa kiểm không vào Yes (`AlsoOnServerRuleTests.yesNoUncheckedAndServerOnly`); sync lấy đúng tập đó (`SmartAlbumPhotosAlbumStore.photoKitIds`) |
| AC-7 | smart album gồm 50 mục Photos + 8 ảnh chỉ có trên nguồn thư mục | đồng bộ | album Photos có 50 ảnh; không lỗi vì 8 mục không có PHAsset | `PhotosAlbumSyncTests.ignoresNonPhotosItems` |
| AC-8 | album đồng bộ 120 ảnh | tắt Show in Photos App | album Photos còn 120 ảnh; lượt đồng bộ sau không đụng tới nó (thêm 5 ảnh khớp: album vẫn 120) | `PhotosAlbumSyncTests.offLeavesAlbum` |
| AC-9 | album đồng bộ 120 ảnh | xoá smart album | hộp xoá có câu `This deletes the smart album. The album "Shared NAS" stays in the Photos app, but it no longer updates.`; sau xoá album Photos còn 120 ảnh; bảng `smart_album_photos_album` không còn dòng | hộp xoá: ảnh `build/screens/aos/` (iPhone 17 26.5, 2026-11-07) (`PH_DeleteKeptSmartAlbum-26.5-dark.png`); store: `PhotosAlbumSyncTests.deleteKeepsPhotosAlbum` |
| AC-10 | album đồng bộ | xoá album trong Photos, mở ShotDex | công tắc tắt; dòng `The album was deleted in Photos. Show in Photos App is off.`; không album mới nào được tạo | `PhotosAlbumSyncTests.deletedInPhotosTurnsOff` (dòng chữ: ảnh ở AC-16) |
| AC-11 | quyền `.limited` | mở editor | công tắc Show in Photos App tắt, không bật được; chân ghi `Show in Photos App needs Full Photos Access.` + nút mở Settings | `SmartAlbumEditorSheet.keepInPhotosSection` (ảnh ở AC-16) |
| AC-12 | smart album khớp 55.000 ảnh | bật Show in Photos App | không `performChanges` nào quá 500 ảnh; main thread không chặn > 100 ms; dòng tiến độ đếm lên; giết app giữa lượt → mở lại, album về đủ 55.000, không ảnh trùng | `PhotosAlbumSyncTests.batchesAndResumes` (lô 500; main thread: chụp ở task 11) |
| AC-13 | PhotoKit ném lỗi ở lô thứ 2 | đồng bộ | dòng `Couldn't update the album in Photos. Will try again.`; lượt sau thử lại và album đủ | `PhotosAlbumSyncTests.retriesAfterError` |
| AC-14 | album đồng bộ, app ra nền, On Server kiểm xong ở nền thêm 12 ảnh khớp | mở Photos (không mở ShotDex) | album có thêm 12 ảnh | `OnServerBackgroundService.afterPass` → `PhotosAlbumSync.syncNow`; máy thật: S3 |
| AC-15 | đổi tên smart album "Shared NAS" → "Family NAS" | Save | album Photos đổi tên "Family NAS" | `PhotosAlbumSyncTests.followsRename` |
| AC-17 | album đồng bộ "Shared NAS" 120 ảnh, đã tắt; người dùng thêm tay 2 ảnh vào album trong Photos | bật lại Show in Photos App | không album mới nào được tạo; "Shared NAS" về đúng 120 ảnh của smart album. Album cũ đã bị xoá trong Photos → một album mới được tạo | `PhotosAlbumSyncTests.reenableReusesAlbum` |
| AC-16 | iPhone 402×874, Duo trong 951×669, Duo ngoài 466×678, iPad 1376×1032; iOS 26.5 và 18.6 | mở editor có 3 điều kiện + Show in Photos App; mở smart album đã đồng bộ | công tắc, chân chữ, dòng trạng thái thấy trọn, không cắt chữ; lệch ≤ 2pt so với board vẽ mới; Duo trong vẫn đạt FS-06.08 AC-4 (công tắc được phép nằm dưới mép) | iPhone 26.5, iPad 26.5 dọc, Duo trong 27.1, sáng/tối: công tắc, chân chữ, dòng `In Photos · N photos · Updated …` thấy trọn, không cắt chữ; Duo trong: công tắc thấy sau một lần cuộn — ảnh `build/screens/aos/` (2026-11-07). Album Photos thật được tạo trên cả ba máy. Chưa: Duo ngoài (không gập được), iOS 18.6 |

**Chưa chứng minh được:** AC-1 (cần iPhone thật có Shared Library), AC-11 (ảnh limited), AC-14 (lượt nền trên máy thật), AC-16 phần Duo ngoài và 18.6.

## 8. Rủi ro đã biết

| Rủi ro | Xử lý |
|---|---|
| Move to Shared Library đổi `localIdentifier` hoặc tách ảnh khỏi album → đồng bộ thêm/bỏ lung tung | spike AC-1 trước khi code; không đạt thì dừng |
| Ghi đè xoá mất thay đổi người dùng cố ý làm trong Photos | chân công tắc nói rõ "exactly these photos"; người dùng đã chọn ghi đè |
| App sửa thư viện Photos ở nền, người dùng bất ngờ | chỉ đụng album ShotDex tạo; không bao giờ xoá ảnh; dòng trạng thái ghi lần cập nhật cuối |
| 55.000 ảnh thêm một lượt làm Photos/iCloud đồng bộ nặng | lô 500, gom lượt 10 s; đo trên máy thật cùng S3 |
| Hai máy (vợ/chồng) cùng bật cho smart album cùng tên → hai album trùng tên trong Photos chung? | album thường thuộc thư viện riêng của từng Apple Account — không trùng. Ghi lại nếu spike AC-1 thấy khác |

## 9. Mặc định bật và Mac (2026-11-08)

Người dùng (2026-11-08): *"smartalbum phải hiện ở app Photos của iOS nữa chứ. có option bật tắt, mặc định bật"*.
Chốt bằng câu hỏi chọn: Mac giữ album (iCloud Photos đưa nó lên iPhone/iPad); mặc định bật cho cả album cũ lẫn mới;
công tắc chỉ ở từng album, không có công tắc chung.

- **Mặc định bật.** Smart album chưa có dòng `smart_album_photos_album` được coi là bật: mỗi lượt đồng bộ thêm dòng
  `isEnabled = 1` cho nó trước (`SmartAlbumPhotosAlbumStore.addDefaultLinks`, `INSERT OR IGNORE`, cùng transaction với
  việc đọc smart album). Dòng người dùng đã tắt, hay album đã bị xoá trong Photos (`isEnabled = 0`), giữ nguyên — không
  bật lại. Smart album không có điều kiện nào thì không có dòng, vì nó chỉ tạo một album rỗng. Editor mở album mới với
  công tắc bật.
- **Mac.** Cùng `PhotosAlbumSync` và bảng, chạy **trong app** (`MacDependencies.startKeepingInPhotos`, gọi khi cửa sổ
  Library hiện). Helper đăng nhập không ghi album: hai tiến trình cùng ghi thì mỗi bên tạo một album. Không chạy khi
  dùng demo library (`-ShotDexDemoLibrary`): smart album của demo không bao giờ được chạm tới thư viện Photos thật.
  - Kích hoạt: PhotoKit báo đổi thư viện; helper báo đổi (`agentChanged`, gồm mỗi lô của đợt kiểm On Server); lô kiểm
    của chính app; app về trước mặt; Save trong editor. Tối đa một lượt mỗi **30 giây** (helper báo nhiều lần mỗi phút).
  - App đóng thì album đứng yên tới lần mở sau. Lượt mở sau so với nội dung thật của album nên không mất gì.
  - Editor (`MAC_SmartAlbumEditor`): checkbox **Show in Photos App** dưới khung điều kiện, chân chữ
    `This album also appears in the Photos app and stays up to date. It shows on your other devices through iCloud Photos.`
    Câu thứ hai (iCloud) chỉ có trên Mac là **cố ý**: Mac là nơi duy nhất album đi sang máy khác qua iCloud Photos
    (§ Mac ở trên), iPhone/iPad không cần nói.
    Không có Full Access thì chân ghi `Show in Photos App needs Full Photos Access.` (cùng câu với chân công tắc và dòng trạng thái iOS), và
    checkbox chỉ tắt được, không bật được. Advanced Filter (cùng sheet) không có checkbox.
  - Header smart album (`MAC_SmartAlbum`): dòng §3 cuối cột phải, dưới dòng On Server và originals. Câu Move to Shared
    Library nằm ở tooltip của dòng, vì header chỉ có một hàng.
- **Trùng album.** Smart album không đồng bộ giữa các máy. iPhone và Mac cùng có smart album tên giống nhau, cùng bật,
  thì Photos có hai album trùng tên. Người dùng tắt ở một máy để bỏ một album.

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-18 | 3 smart album: "Favorites" (chưa đụng), "Turned Off" (đã tắt), "No Conditions" (không điều kiện) | một lượt đồng bộ | chỉ "Favorites" có album trong Photos; "Turned Off" vẫn tắt; "No Conditions" không có dòng. Xoá album trong Photos → tắt hẳn, không tạo lại | `PhotosAlbumSyncTests.onByDefault` |
| AC-19 | Mac, demo library | mở app, lưu smart album | không lượt đồng bộ nào chạy (`photosAlbumSync == nil`) | code: `startKeepingInPhotos` thoát sớm khi `MacDemoLibrary.isOn` |
| AC-20 | Mac, thư viện thật, smart album "Also on Server" | mở app | Photos trên Mac có album "Also on Server", lên iPhone qua iCloud | ⚠️ chưa: không thử trên thư viện thật khi test (luật người dùng); chứng minh khi người dùng cài bản Release |

