# NF-03 — Quyền riêng tư và bảo mật

`NF-03` · `ShotDex/Features/Support/` · `PrivacyInfo.xcprivacy` · cập nhật 2026-11-27 (§2d, §4, §4b, row 29p)

**Một câu:** cam kết xử lý cục bộ, bốn ngoại lệ, và luật metadata khi chia sẻ hay xuất.

## 1. Quy tắc

- Không tải ảnh hay EXIF lên máy chủ. Không tài khoản, không đăng nhập. Dữ liệu index nằm trên máy.
- Onboarding ghi: *"Your photos and metadata stay on this device. They leave it only when you upload them
  to a server you set up."* Câu đó **nói kèm ngoại lệ**, không được viết tuyệt đối.
- **Quyền khai mà không dùng là bề mặt thừa** — extension chia sẻ **không** khai vùng chia sẻ với app, vì
  nó chỉ ghi ảnh vào thư viện.

## 2. Ngoại lệ thứ nhất — tin nhắn hỗ trợ

Do người dùng chủ động gõ và bấm gửi ([FS-13](../02-functional-spec/FS-13-support.md)).

| Gửi đi | Không gửi |
|---|---|
| nội dung họ viết | ảnh |
| phiên bản app và iOS, model máy, ngôn ngữ | tên, email |
| số ảnh **đã làm tròn** | vị trí |
| log chẩn đoán **nếu** họ tự bật và đọc trước | — |

Danh tính là **khoá chứng thực của bản cài** — gỡ app là mất. Mã của khoá (App Attest key id, header
`X-Attest-Key-Id`, `SupportAttestation`) đi kèm mọi yêu cầu hỗ trợ, nên bản khai ghi **Device ID** (§4). Nó chỉ
nhận ra bản cài (mọi phiếu của một bản cài nối được với nhau), không gắn với tên, email, Apple ID hay tài khoản nào —
người dùng chốt khai **không gắn danh tính** (2026-11-27, row 29p; lý do ở §4b).

## 2b. Ngoại lệ thứ hai — upload lên file server của người dùng

[FS-15](../02-functional-spec/FS-15-server-upload/README.md). Chỉ khi người dùng tự chọn ảnh và bấm Upload.

| Gửi đi | Không gửi |
|---|---|
| file gốc của ảnh được chọn, tới **đúng** server người dùng khai (SMB/SFTP/WebDAV) | bất cứ thứ gì tới máy chủ của ShotDex — không có máy chủ nào |
| tên file, thư mục theo ngày chụp | database index, lịch sử upload |

- Mật khẩu server ở **Keychain**, chỉ trên máy này, không vào bản sao lưu; không bao giờ vào database hay log.
- WebDAV qua HTTP gửi mật khẩu và ảnh **không mã hoá** — chỉ khi người dùng tự chọn, form cảnh báo
  ([FS-15.05 §3](../02-functional-spec/FS-15-server-upload/05-more-protocols.md)).
- Tải ảnh **về** từ server ([FS-17](../02-functional-spec/FS-17-import-from-server/README.md)) chỉ nhận dữ liệu; không
  gửi gì ngoài lệnh đăng nhập và đọc file.
- SFTP xác minh host key lần đầu và **chặn** khi nó đổi; WebDAV HTTPS làm y hệt với chứng chỉ tự ký. SMB không có cơ chế tương đương — ghi rõ ở FS-15.
- **Sidecar `.xmp`** ([FS-19.02 §5](../02-functional-spec/FS-19-photo-sources/02-identity-and-sidecars.md)): ShotDex ghi
  sao, cờ, keyword, title, caption, recipe vào file `.xmp` cạnh bản sao ở thư mục, ổ hay server **của người dùng** — không
  đi đâu khác, không bao giờ ghi vào file ảnh, mọi thẻ của app khác giữ nguyên. Tắt bằng Read and Write .xmp Sidecars.
- Upload **không** gỡ vị trí (lựa chọn metadata của FS-08.06 là luật của chia sẻ và xuất): đây là bản lưu trữ của chính người
  dùng, gỡ toạ độ là làm hỏng bản gốc.

## 2c. Ngoại lệ thứ ba — AI do người dùng chọn

Người dùng tự thêm một máy chủ AI trong nhà ([FS-08.07](../02-functional-spec/FS-08-settings/07-ai-providers.md))
và tự chọn nó cho AI Search.

| Gửi đi | Không gửi |
|---|---|
| AI Search: câu tìm + vốn từ thư viện — **chỉ** tới máy chủ trong nhà | bất cứ gì tới cloud |

- Yêu cầu đi thẳng từ máy tới máy chủ của người dùng; ShotDex không có máy chủ ở giữa.
- Key ở Keychain, chỉ trên máy này; không vào database, log, thông báo lỗi.

## 2d. Ngoại lệ thứ tư — thời tiết cho widget

Chỉ khi người dùng đặt một widget ảnh có bật Weather ([FS-08.04](../02-functional-spec/FS-08-settings/04-photo-widget-designs.md))
và tự cho phép vị trí (nút trong Settings của widget, app không tự xin). **App iOS** gọi (`WeatherSnapshotWriter`), không phải
extension widget — widget chỉ đọc bản ghi app để lại trong thư mục nhóm app. Mac không có widget thời tiết.

| Gửi đi | Không gửi |
|---|---|
| toạ độ **làm tròn 2 chữ số thập phân** (~1 km) tới **WeatherKit** của Apple (v3, chốt 2026-12-09 — thay Open-Meteo) | toạ độ chính xác, tên chỗ, ảnh, mã nhận dạng do app tạo |

- Gọi qua WeatherKit (capability gắn App ID, không key trong app); tự làm mới khi bản ghi cuối đã quá **3 giờ**, chỉ khi có widget thời tiết — lần lấy hỏng không ghi gì, nên khi mất mạng hay
  không có vị trí, mỗi lần mở app lại thử. Không có nút làm mới tay (v3 bỏ) — mọi lượt gọi đi qua cùng một giới hạn 3 giờ để giữ trong gói miễn phí.
- Apple Weather thấy địa chỉ IP của yêu cầu, như mọi máy chủ web; WeatherKit là dịch vụ của nền tảng nhưng ShotDex chủ động gửi toạ độ, nên vẫn khai.
- Tên chỗ (thành phố) do `CLGeocoder` của Apple trả: API hệ thống gửi toạ độ **chưa làm tròn** tới Apple — dịch vụ của
  nền tảng, không phải ShotDex hay đối tác thu, nên không vào bản khai. Bảng "Không gửi" ở trên nói về WeatherKit.
- Bản khai ghi **Coarse Location**, không gắn danh tính, không theo dõi, App Functionality (§4).

## 3. Metadata khi chia sẻ và xuất

Đặc tả đầy đủ, kèm tiêu chí nghiệm thu: [FS-08.06](../02-functional-spec/FS-08-settings/06-share-metadata-privacy.md).

- **Ba mức cho mỗi lần chia sẻ hay xuất**: All Metadata · No Location · No Metadata. Mặc định nằm ở
  Settings → Sharing và là **All Metadata** (như Photos: toạ độ là một phần hồ sơ của tấm ảnh, và thợ ảnh gửi cho
  khách thường muốn có nó).
- **Một mặc định cho mọi lối ra**: Share, Save Copy, Paste Edits, Resize và kéo sang app khác.
- **No Metadata giữ Copyright và Artist** — quyền tác giả của người chụp, không phải dấu vết về họ.
- **Save Changes không bao giờ đổi ngày hay vị trí của asset** — ảnh không rời máy, nên nó bỏ qua lựa chọn
  metadata (lựa chọn chỉ nằm ở phần Save Copy của sheet Save).
- **Vị trí người dùng đã xoá không rời máy**: asset không còn vị trí mà file vẫn mang GPS thì mọi mức, kể cả All
  Metadata, đều bỏ GPS của file.
- Ghi lại file bằng cách **chép ảnh sang file mới kèm bộ thuộc tính đã sửa**, **không** giải mã rồi mã hoá
  lại: bỏ toạ độ mà **không đụng một pixel hay một trường EXIF nào khác**. Hai ngoại lệ, người dùng chốt
  2026-10-01 ([FS-08.06 §3](../02-functional-spec/FS-08-settings/06-share-metadata-privacy.md)): PNG và TIFF
  được ghi lại không mất dữ liệu (pixel vẫn trùng từng byte), và HEIC ở No Metadata đi dưới dạng JPEG chất
  lượng tối đa — share sheet nói rõ *"HEIC sent as JPEG"*.
- **Muốn xoá một trường thì phải ghi một giá trị rỗng tường minh** — bỏ trống trường đó nghĩa là "giữ nguyên
  của ảnh gốc". Xoá cả nhóm GPS, trường vị trí chủ thể, và mấy trường địa danh của chuẩn báo chí.
- **Không ghi lại được thì không âm thầm giao đi nguyên bản.** ImageIO không ghi được RAW, nên mẻ có RAW hỏi
  một lần: Share as JPEG · Share RAW with Location · Skip (RAW iOS không đọc được: Share as JPEG mờ). Ảnh khác ghi
  lại lỗi thì bị bỏ khỏi mẻ và nêu tên. Kéo thả không hỏi được, nên RAW kéo ra đi dưới dạng JPEG render ở mức mặc
  định; ảnh đã chỉnh kéo ra bản đã chỉnh, như Share.
- **Gom sau khi chọn đích**: share sheet mở ngay, tải iCloud và ghi lại metadata chạy sau khi người dùng chọn
  đích, trong một modal có Cancel ([FS-02.06 §9](../02-functional-spec/FS-02-photo-detail/06-icloud-originals.md)).
- Đổi mức cho một lần share bằng hai dòng hành động của app trong share sheet; chạm Share thường dùng mặc định.
- **Video đi nguyên bản ở mọi mức**: vị trí nằm trong phần mô tả của container, gỡ nó là chép cả clip ra đĩa.
  Mẻ có video mà mức không phải All Metadata thì app nói *"Videos keep their metadata"* trước khi share.
- Share extension "Save to ShotDex" lưu nguyên byte: nó nhận ảnh **vào** thư viện, không gì rời máy.

## 4. Bản khai quyền riêng tư — mọi target

| Target | Khai gì |
|---|---|
| App (iOS) và ShotDexMac | dùng **kho cài đặt** — kho mặc định (`CA92.1`) và **kho theo nhóm app** (`1C8F.1`: địa chỉ server `.local` đã phân giải, `ServerAddressBook`; trên Mac thêm liên lạc với tiến trình nền `MacAgentLink`); dữ liệu widget vẫn đi qua **file trong thư mục chung**; **dung lượng đĩa** (`E174.1`, `85F4.1`) và **ngày của file** (`C617.1`, `3B52.1`). Khai **thu thập** `Customer Support` + `Other Diagnostic Data` — không gắn với danh tính, không theo dõi, mục đích App Functionality — cho phiếu hỗ trợ người dùng tự gửi (nội dung, chẩn đoán thô, log nếu chọn) tới `api.shotdex.app` (row 29j Mac, row 29l iOS, 2026-11-27). Thêm **Device ID** — mã khoá App Attest của bản cài gửi kèm phiếu hỗ trợ (§2), cả iOS lẫn Mac vì `SupportAttestation` ở `Data/Sources` dùng chung — và, **chỉ iOS**, **Coarse Location** — toạ độ làm tròn tới Open-Meteo cho widget thời tiết (§2d); cả hai không gắn danh tính, không theo dõi, App Functionality (row 29p) |
| Năm extension (Widget, Share, AddLook, EditAction, BackupUpload) và ShotDexKit | không dùng API nào thuộc diện phải khai lý do — bản khai rỗng |

- Mọi target đều khai **không theo dõi người dùng**; ngoài phiếu hỗ trợ và thời tiết ở trên **không thu thập dữ liệu**: lời gọi mạng chỉ tới các dịch vụ nêu ở
  ngoại lệ §2–§2d và tới server/dịch vụ người dùng tự cài, không có thư viện phân tích hay báo lỗi nào, và việc nhận diện người/thú chạy **hoàn toàn trên máy**.
- **Nhận dạng giọng nói chỉ chạy trên máy** (phụ đề Video Studio, [FS-12.14](../02-functional-spec/FS-12-video-studio/14-captions.md)):
  không có model trên máy thì không chạy, không bao giờ rơi sang máy chủ.
- Trình build tự đưa bản khai vào phần tài nguyên — đã kiểm bản build ra: **mọi bản khai (app, 5 extension, ShotDexKit) nằm đúng chỗ**; bản khai row 29p trùng từng byte với bản trong gói build Debug 2026-11-27 — `ShotDex.app/PrivacyInfo.xcprivacy` (iOS, build/sim) và
  `ShotDex.app/Contents/Resources/PrivacyInfo.xcprivacy` (Mac, build/mac); iOS và Mac giờ khác nhau đúng một mục (Coarse Location chỉ ở iOS).

## 4b. Nhãn riêng tư App Store (App Privacy trên App Store Connect)

Trả lời khớp bản khai §4 — nhãn và manifest phải nói cùng một điều. Câu đầu "Do you or your third-party partners collect data
from this app?" → **Yes**. Mọi mục: **Linked to the user? No** · **Used for tracking? No** · **Purpose: App Functionality** (chỉ mục đó).

| Nhóm trên App Store Connect | Kiểu dữ liệu | Ai gửi, đi đâu | iOS | Mac |
|---|---|---|---|---|
| Location | **Coarse Location** | widget thời tiết → WeatherKit (§2d) | ✔ | — |
| Identifiers | **Device ID** | mã khoá App Attest kèm phiếu hỗ trợ → `api.shotdex.app` (§2) | ✔ | ✔ |
| User Content | **Customer Support** | nội dung phiếu hỗ trợ (§2) | ✔ | ✔ |
| Diagnostics | **Other Diagnostic Data** | phiên bản app/OS, model máy, số ảnh làm tròn, log nếu người dùng bật (§2) | ✔ | ✔ |

- **Không khai**: Purchases (StoreKit do Apple xử lý, FS-27 không gửi gì cho ShotDex), Photos or Videos (upload chỉ tới server
  của chính người dùng, §2b — không phải ShotDex hay đối tác thu), Search History (AI Search chỉ tới máy trong nhà, §2c),
  Crash Data / Performance Data (không có SDK báo lỗi), Contact Info (support không hỏi tên hay email).
- **Linked = No cho Device ID** là quyết định của người dùng (2026-11-27): mã khoá App Attest sinh ngẫu nhiên mỗi bản cài,
  gỡ app là mất, không nối với tài khoản, tên, email hay Apple ID nào; nó nối các phiếu của cùng một bản cài với nhau nhưng
  không chỉ ra người dùng là ai. Nếu Apple coi mã cố định gắn với luồng hỗ trợ là "linked", đổi cả bốn chỗ: manifest iOS +
  Mac, bảng này và FS-27 §7.
- **Coarse Location** theo quy ước: toạ độ làm tròn 2 chữ số (~1 km) mịn hơn mức ~3 km Apple nêu cho Coarse; nếu App
  Review coi đó là Precise, đổi mục manifest iOS sang `NSPrivacyCollectedDataTypePreciseLocation` và bảng này — hoặc làm tròn
  1 chữ số (~10 km) trong `WeatherSnapshotWriter.requestURL`.
- Trường "Tracking" của app: **No** — không SDK quảng cáo, không chia sẻ với data broker, `NSPrivacyTracking` = false.

## 5. Câu xin quyền phải nói đúng việc app làm

Mức quyền đang xin đã đủ và **không thiếu khoá khai nào** — nhưng câu chữ thì từng thiếu sự thật: bản cũ chỉ
nói app "phân tích metadata", trong khi app **ghi rất nhiều** (sửa ảnh, đánh dấu yêu thích, tạo album, nhân
bản, xoá, xuất video). Câu đó phải nói cả phần ghi.

- **Nhận dạng giọng nói** (`NSSpeechRecognitionUsageDescription`, có từ 2026-10-06 cùng commit đầu của Auto Captions):
  "ShotDex turns speech in your clips into captions. It runs on this device; audio never leaves it." — bản vi trong
  `ShotDex/Resources/InfoPlist.xcstrings`. Chỉ hỏi lần đầu chạm Auto Captions ([FS-12.14 §4](../02-functional-spec/FS-12-video-studio/14-captions.md)).
