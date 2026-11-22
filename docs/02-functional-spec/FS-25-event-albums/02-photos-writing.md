# FS-25.02 — Ghi vào Photos

`FS-25.02` · `ShotDex/Data/Sources/EventAlbumWriter.swift` (chưa có), dùng lại cách ghi của
`ShotDex/Data/Sources/PhotosAlbumSync.swift` · cập nhật 2026-11-21

Luật chung với [FS-06.12](../FS-06-collections/12-photos-album-sync.md): **không bao giờ** xoá, sửa hay di chuyển ảnh;
chỉ đụng album và thư mục do chính ShotDex tạo; ≤ 500 ảnh mỗi lần ghi, ngoài main thread.

## 1. Thư mục

- Tất cả album nằm trong một thư mục **`ShotDex Events`** ở cấp ngoài cùng của Photos.
- Thư mục tạo ở lần Create đầu. Người dùng đổi tên thư mục → ShotDex vẫn dùng nó (nhận theo id, không theo tên).
- Người dùng xoá thư mục trong Photos → Photos xoá luôn album bên trong. ShotDex coi mọi album sự kiện là **xoá trong
  Photos** (§5). Lần Create sau tạo thư mục mới.

## 2. Create

- Chỉ chạy khi người dùng bấm **Create N Albums** ở màn xem trước. Không bao giờ tự tạo album sự kiện.
- Thứ tự: thư mục → từng album (cũ trước, mới sau) → thêm ảnh theo lô 500 → album Unprocessed.
- Sự kiện người dùng bỏ ra ở xem trước thành **bị bỏ**: không đề xuất lại, ảnh của nó vào Unprocessed.
- Giữa chừng app bị giết hoặc ra nền hết giờ: lần mở sau **tiếp tục** từ chỗ dừng. Không tạo album trùng: mỗi album được
  ghi id vào `event_albums` ngay khi tạo, trước khi thêm ảnh.

## 3. Unprocessed

- Một album tên **`Unprocessed`** trong thư mục, khi công tắc bật.
- Chứa mọi ảnh trong thư viện **trừ**:
  - ảnh trong album sự kiện của ShotDex;
  - ảnh đang nằm trong một **album thường của người dùng** (album người dùng tự tạo hoặc album Show in Photos App của FS-06.12).
- Gồm cả ảnh ở Home/Work, ảnh chụp màn hình, ảnh không có vị trí (người dùng chốt 2026-11-21).
- Áp **cùng một luật** ở lần đầu (người dùng chốt 2026-11-21) và về sau. Vì nếu lần đầu cho cả ảnh đã có album vào Unprocessed rồi lần sau rút ra, album
  chạy qua lại vô ích. Hệ quả: ảnh người dùng tự kéo vào album của họ sẽ rời Unprocessed ở lần cập nhật sau.
- Tắt công tắc → ShotDex thôi cập nhật; album còn nguyên trong Photos. Bật lại → dùng lại album cũ nếu còn.

## 4. Tự thêm ảnh mới (sau mỗi lần index)

- Kích hoạt như FS-06.12: index ghi xong một lô, PhotoKit báo thư viện đổi, app về trước mặt. Gom tối đa một lượt mỗi
  **10 s** trên iOS, **30 s** trên Mac. Chỉ chạy khi đã có ít nhất một lần Create.
- Ảnh mới thuộc **khoá của một sự kiện đã tạo** → thêm vào album đó, đổi số ảnh trong tên theo §6 của 01.
- Ảnh mới tạo ra một sự kiện **mới** → sự kiện đó thành **chờ duyệt**. Không tạo album. Hàng Event Albums trong
  Utilities hiện số sự kiện chờ (`3 New`).
- Ảnh người dùng **tự bỏ** khỏi album sự kiện trong Photos thì không bao giờ được thêm lại. Vì `event_album_assets` nhớ
  mọi ảnh ShotDex đã thêm một lần.
- Không có Full Access lúc chạy (người dùng đổi quyền) → bỏ lượt, không báo lỗi; màn công cụ hiện trạng thái quyền.
- **Ghi chung hàng với Show in Photos App (2026-11-22):** Create, tự thêm, Unprocessed và Remove đều ghi qua cùng một
  hàng `PhotoLibraryWriteQueue` với FS-06.12 — mỗi lúc một `performChanges`, hai bên lần lượt từng lô 500, thứ tự lô
  của mỗi bên giữ nguyên, lô đang chờ của lượt bị huỷ thì bỏ. Hai luồng ghi chạy chồng nhau làm PhotoKit báo đổi thư
  viện liên tục và mỗi bên kích lại lượt của bên kia. Kiểm bằng `PhotoLibraryWriteQueueTests`.

## 5. Album bị xoá hoặc đổi tên trong Photos

- Album sự kiện bị xoá → trạng thái **xoá trong Photos**. Không tạo lại, kể cả khi có ảnh mới cùng khoá. Ảnh của nó vào
  Unprocessed ở lượt sau.
- Album bị đổi tên → giữ nguyên, không đặt tên lại (01 §6).
- Album bị dời ra khỏi thư mục → vẫn là album của ShotDex (nhận theo id), vẫn được thêm ảnh.

## 6. Nhiều máy

Album trong Photos đi qua iCloud Photos sang mọi máy cùng Apple Account. Bảng `event_albums` thì chỉ ở máy đã tạo.

Người dùng chốt 2026-11-21: **nhận album theo tên.**
- Trước khi xem trước, đọc thư mục `ShotDex Events` (nhận theo tên khi máy này chưa có id của nó).
- Album trong đó có tên **đúng** tên ShotDex sẽ đặt cho một sự kiện → máy này nhận làm của mình (ghi id vào
  `event_albums`, trạng thái `đã tạo`); sự kiện đó không đề xuất lại. Album `Unprocessed` trong thư mục cũng được nhận.
- Album đã bị người dùng đổi tên thì không nhận ra được → máy thứ hai có thể đề xuất lại sự kiện đó một lần. Người dùng
  bỏ nó ở xem trước.
- Hai máy cùng tự thêm ảnh vào cùng album: an toàn, vì thêm một ảnh đã có trong album không đổi gì.

## 7. Gỡ toàn bộ (Remove These Albums…)

- Hộp xác nhận: `Remove 311 albums ShotDex made? Your photos stay in your library.` · `Remove Albums` (đỏ) · `Cancel`.
- Một lần ghi: xoá mọi album có trong `event_albums` còn tồn tại, album Unprocessed, và thư mục nếu nó không còn chứa gì
  khác. iOS/macOS hiện thêm hộp xác nhận của hệ thống; người dùng từ chối ở đó → không gì bị xoá, không báo lỗi.
- Sau khi gỡ: xoá mọi dòng `event_albums` và `event_album_assets`. Nơi quen thuộc và cài đặt **giữ nguyên**.
