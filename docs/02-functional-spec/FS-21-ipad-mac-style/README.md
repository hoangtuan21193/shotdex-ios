# FS-21 — iPad theo kiểu app Mac

`FS-21` · tier A/B/C/D · gốc app (`ShotDex/App/`) + nhánh màn rộng của mọi `ShotDex/Features/*` · cập nhật 2026-10-04 · đối chiếu lại 2026-11-23 (loop row 21)

> **2026-12-27:** Editor, Video Studio và Video Projects trên iPad **đã bỏ** ([intent](../../_intents/2026-12-26-library-focus.md)); chỗ nào dưới đây còn nhắc
> chúng là mô tả code chưa xoá. Board của chúng đã rời repo và canvas.

**Một câu:** trên iPad, ShotDex là sidebar · nội dung · inspector với toolbar ở trên như bản Mac — không còn thanh
tab nổi, nút tròn kính trên ảnh hay màn đẩy toàn màn — mà vẫn là app cảm ứng: chạm 44pt, chữ 17, nhấn giữ thay chuột phải.

Nguồn: [intent](../../_intents/2026-10-04-ipad-mac-style.md) (accepted 2026-10-04) · brief vẽ
[IPAD_STYLE](../../design/ipad/IPAD_STYLE.md) (số đo ràng buộc) · luật mượn [MAC_STYLE](../../design/mac/MAC_STYLE.md)
v2 + v3 · canvas iPad `docs/design/ipad/project/` (vẽ lại cả bộ 2026-10-04 — design đi trước code; 145 board ngày
2026-11-23, thêm các màn ship sau 10-04).

**Đối chiếu 2026-11-23** (người dùng 2026-11-22: build FS-21; nó **thay FS-03.17a** và **bố cục iPad của Video Studio
— khối M**). FS-21 viết ngày 10-04; những gì ship sau đó thắng chỗ FS-21 cũ nói khác: tab Utilities + On This iPad
(intent keep-offline, 2026-10-20/24), Places/Trips gỡ (10-24), Compare = màn A/B của Duplicates (10-24), Duplicates
màn rộng một hàng (FS-06.06, 11-16), Viewer giống Photos ([FS-02 §8](../FS-02-photo-detail/README.md), 11-13…23),
Search giống Photos ([FS-01.03c](../FS-01-library/03c-search-like-photos.md), 11-14), Settings có AI và People and
Pets ([FS-08.01b](../FS-08-settings/01b-rows-and-root.md)), Event Albums ([FS-25](../FS-25-event-albums/README.md)),
Compress Videos ([FS-24](../FS-24-video-compress.md)), băng editor ([FS-03.18 §6](../FS-03-photo-editor/18-editing-feel-like-lightroom.md)).
Chỗ hai quyết định người dùng còn vênh nhau ghi `blocked-ask` ở [INTENTS_LOOP](../../_plans/INTENTS_LOOP.md) row 21 —
không tự chốt.

## Các phần

| # | Phần | Trả lời |
|---|---|---|
| 01 | [Khung app](01-shell.md) | sidebar thay tab bar, toolbar, inspector, chọn nhiều, menu nhấn giữ, bàn phím, con trỏ |
| 01b | [Cửa sổ, dọc, trước 26, truy cập](01b-windows-and-access.md) | mốc 700 / 1100, số cột, màn dọc, nhánh iOS trước 26, VoiceOver, Dynamic Type, lệnh iPhone thêm qua ⋯ |
| 02 | [Từng màn (1)](02-screens.md) | Library, Search, lọc, Viewer, Editor ngang + dọc, Collections, Duplicates, Statistics |
| 02b | [Từng màn (2)](02b-screens.md) | Settings, Collage/Resize/Combine/Compress Videos, lần mở đầu, server, màn ship sau 10-04; Video Studio (đã bỏ 2026-12-27) |
| 03 | [Sửa vào các FS khác](03-spec-deltas.md) | section nào của FS-01…17, DESIGN.md, NF-05 bị thay — trên iPad và trên mọi thiết bị; board phải vẽ trước `/plan` |
| 04 | [Tiêu chí nghiệm thu](04-acceptance-criteria.md) | 76 AC: AC-1…AC-74 cùng AC-21b, AC-27b (AC-61…74 thêm 2026-11-23) |

## 1. Người dùng cần gì

Người chụp mở ShotDex trên iPad 13" và muốn dùng màn 1376pt như trên Mac: thấy nguồn và album bên trái, lọc và
đổi chế độ xem ở trên, đọc EXIF bên phải cạnh lưới — không phải mở một sheet rồi đóng cho mỗi lần nhìn.
Họ vẫn cầm máy bằng tay: mọi thứ chạm được, không gì đòi chuột hay bàn phím.

## 2. Phạm vi

**Có:**
- Mọi màn iPad đang có, ngang 1376×1032 và dọc 1032×1376, iOS 26 và trước 26.
- Split View, Slide Over, Stage Manager: bố cục theo bề rộng cửa sổ ([01b §1](01b-windows-and-access.md)).
- Bàn phím (thanh menu iPadOS 26, phím tắt), trackpad (chuột phải, kéo chọn), kéo-thả lên sidebar.

**Cố ý không có — FS khác viết:**
- Bản Mac — FS-18 (đang viết, chưa có file).
- Nguồn thư mục/ổ ngoài/server, danh tính ảnh theo hash, sidecar `.xmp`, xoá theo nơi chứa —
  [FS-19](../FS-19-photo-sources/README.md). FS-21 chỉ nói chúng **nằm ở đâu** trên màn iPad.
- Nhập từ thẻ nhớ — [FS-20](../FS-20-card-ingest/README.md). Compare = màn A/B của Duplicates —
  [FS-01.08](../FS-01-library/08-compare.md) (08c bỏ 2026-10-24).
- *(đã bỏ 2026-12-27)* Số đo Video Studio iPad (pool 320, inspector 360, đầu track 200, sheet xuất 700) nằm ở FS-12.03/03b/04b/09/10/10b/16;
  **từ 2026-11-22 việc đó thuộc FS-21** (khối M, [02b §5](02b-screens.md)) — số không chép sang đây.
- Màn hình ngoài (màn chiếu khi cắm cáp/AirPlay, bàn trình chiếu slideshow) — [FS-26](../FS-26-external-display.md);
  FS-21 chỉ thêm nút External Display vào toolbar Viewer (board `IP_ExternalDisplay`).
- Bố cục iPhone và Duo không đổi. Đổi ở mọi thiết bị (chốt 2026-10-04): tên công cụ Adjust/Crop, Viewer theo sáng/tối,
  Settings › Sources, câu chào mới, lệnh iPad thêm vào ⋯ của iPhone — danh sách ở [03 §4](03-spec-deltas.md).

## 3. Đổi gì so với iPad hôm nay

| Hôm nay | FS-21 |
|---|---|
| Thanh tab nổi Library · Collections · Utilities + tab Search | **sidebar 320** (Library · Sources · Collections · Utilities); Search là ô trên toolbar |
| Nav bar trong suốt, không tiêu đề; gear trái, Filter + Select phải | toolbar: tiêu đề 20 + dòng phụ 13, cụm viên kính 44, Select là nút chữ cuối phải |
| Chọn nhiều: thanh đáy Share · đếm · Delete | lệnh lên toolbar; inspector tóm tắt lựa chọn |
| Photo Info: cột 360 trong Viewer, nền tối | inspector 360 ở Library, Viewer, Collage, Resize, Export… |
| Viewer: pager toàn màn, nút X 52 | Viewer trong cửa sổ, Back, filmstrip 100; chạm ẩn chrome, vuốt xuống đóng như FS-02 §8 |
| Editor: cột 280, băng đĩa nổi, dải 6 công cụ ở chân cột (FS-03.17a) | toolbar Adjust · Crop · Mask · Heal · Markup, inspector 360, Presets ở sidebar, filmstrip; Compare cuối, ngay trước Save |
| *(đã bỏ 2026-12-27)* Video Studio iPad: băng 64, pool 236, inspector 280 | khối M: toolbar capsule 44, pool nổi 320, inspector 360, hai hàng dưới khung (code M1–M12 đã có) |
| Collage/Resize/Collage Export: cột 320/400, nút chính ghim đáy | inspector 360, nút chính trên toolbar |
| Settings: split view, mục Photo Library | split view sidebar 320, mục **Sources** (mọi thiết bị), tint hệ thống, Done accent |
| Lần mở đầu: onboarding → hộp quyền Photos | onboarding → thư viện trống có 3 cách thêm nguồn |

## 4. Board

| Nhóm | Board |
|---|---|
| Khung | `Main`, `IP_LibrarySelect`, `IP_LibraryList`, `IP_MenuBar`, `IP_Share` |
| Nguồn | `IP_AddSource`, `IP_SourceIndexing`, `IP_Ingest`, `IP_EmptyLibrary`, `IP_Onboarding` |
| Tìm, xem | `IP_Search`, `IP_AdvancedSearch`, `IP_Viewer`, `IP_Metadata`, `IP_ViewerCloudDownload`, `IP_Compare`, `IP_VideoTrim`, `IP_BurstFrames` (`IP_CompareSurvey` đã xoá 10-24) |
| Collections | `IP_Collections`, `IP_AlbumDetail`, `IP_SmartAlbum`, `IP_SmartAlbumEditor`, `IP_OnThisDay`, `IP_Creations`, `IP_VideoProjects`, `IP_VideoProjectsDelete`, `IP_Hidden` |
| Utilities | `IP_Utilities`, `IP_OnThisIPad`, `IP_KeepOnIPad`, `IP_Duplicates`, `IP_DuplicatesCompare`, `IP_EventAlbums`, `IP_EventAlbumsWriting`, `IP_EventAlbumsDone`, `IP_EventAlbumsReturn`, `IP_Backup`, `IP_BackupNew`, `IP_BackupOrganize`, `IP_BackupCustomDate`, `IP_BackupRunning` |
| Thống kê | `IP_Statistics`, `IP_ChartEditor`, `IP_DateRange` |
| Settings | `IP_Settings`, `IP_SettingsAI`, `IP_SettingsAIProvider`, `IP_WidgetSettings`, `IP_CompressionPresets`, `IP_CameraDatabase`, `IP_Support`, `IP_SupportThread`, `IP_ServerList`, `IP_ServerForm` |
| Server, nguồn | `IP_ServerBrowser`, `IP_ServerUpload`, `IP_UploadedToServer`, `IP_DeleteCopies`, `IP_DeletePermanent` |
| Tầng D | `IP_Collage`, `IP_CollageExport`, `IP_Compress`, `IP_FocusStack`, `IP_StackExposures`, `IP_Panorama`, `IP_VideoCompress`, `IP_VideoCompressRun`, `IP_VideoCompressDone`, `IP_VideoCompare` |
| Editor ngang | `IP1_Edit` … `IP24_FileName` (24 board) |
| Editor dọc | `IPP1_Edit` … `IPP20_FileName` (20 board) |
| ~~Video Studio (khối M)~~ | đã bỏ 2026-12-27, board rời canvas: `IL*`, `F*_IL_*`, `F*_IP_*`, `MP_*`, `ES_IL_*`, `IP1_Main`, `IP2_ClipSelected`, `IP3_TextOverlay`, `IP_Export` — số ở FS-12 |

Render: `Tools/design-board render docs/design/ipad/project/<Board>.dc.html -o build/design/render-fs21` (`--dark`
cho bản tối). Board đã thay tại chỗ, cùng tên file — spec cũ trích board vẫn tìm thấy.

## 5. Ràng buộc

| Mặt | Ràng buộc |
|---|---|
| Thiết bị | iPad 13" 1376×1032 / 1032×1376 · iPad 11" 1210×834 / 834×1210 · Split View · Stage Manager; mốc < 700 · 700–1099 · ≥ 1100 ([01b §1](01b-windows-and-access.md), [NF-05](../../04-non-functional-design/NF-05-device-and-os-compatibility.md)) |
| iOS 26 vs trước | cùng một tập lệnh ở hai nhánh; trước 26 dùng sidebar/toolbar hệ thống iPadOS 17/18 ([01b §3](01b-windows-and-access.md)) |
| Phone có mọi chức năng iPad | không lệnh nào chỉ có ở iPad — không ngoại lệ ([01b §5](01b-windows-and-access.md)): luật ít cửa sổ 2026-11-23 bỏ New Window và cửa sổ Activity |
| Tầng | Markup, Resize, Collage, Combine Photos luôn tối (tầng D); Viewer và Compare theo sáng/tối ở mọi thiết bị |
| Accent | amber ở mọi màn; Settings dùng tint hệ thống, chỉ nút Done (và hành động chính của sheet con) amber ([FS-08.01b](../FS-08-settings/01b-rows-and-root.md) AC-9, DESIGN §3.1) |
| Truy cập | vùng chạm ≥ 44×44 kể cả khi glyph vẽ nhỏ hơn; chữ theo Dynamic Type ([NF-06](../../04-non-functional-design/NF-06-accessibility-and-localization.md)) |
| Dữ liệu | không đổi gì đã lưu; vị trí sidebar/inspector là trạng thái cửa sổ ([FS-01.07](../FS-01-library/07-state-restoration.md)) |

## 6. Rủi ro đã biết

| Rủi ro | Xử lý |
|---|---|
| iPad trước 26 không có kính: sidebar nổi trông khác hẳn | dùng sidebar/toolbar hệ thống của bản đó, không giả kính ([01b §3](01b-windows-and-access.md)); AC-27b |
| `Tools/ui-drive` không có bước phím, kéo-thả, Split View | AC liên quan ghi `⚠️ chưa có`, kiểm tay + test thuần cho hàm chọn bố cục |
| Board đi trước code ở 145 board — lệch tích tụ | `design-parity` từng board trước khi đóng AC; board còn thiếu liệt kê ở [03 §5](03-spec-deltas.md) |
| Hai bố cục (sidebar và tab) phải giữ đủ lệnh | mọi danh sách lệnh dựng từ một nguồn, AC-38 so dump hai bên |
