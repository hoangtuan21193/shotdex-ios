# FS-25.01 — Luật gom nhóm

`FS-25.01` · Domain `ShotDex/Domain/EventAlbums/` (chưa có) · SQL `ShotDex/Data/Database/EventAlbumQueries.swift`
(chưa có) · cập nhật 2026-11-21

Mọi luật ở đây là **Claude tự quyết** khi viết spec (intent Q5, Q6). Người dùng chỉ thấy bốn nút: nơi bỏ qua, ngưỡng
ảnh/ngày, gộp ngày, Unprocessed.

## 1. Ảnh nào được xét

- Ảnh và video trong thư viện Photos mà ShotDex đã index. Ảnh ẩn và ảnh trong Recently Deleted không đọc được, nên không xét.
- **Ảnh chụp màn hình và quay màn hình không bao giờ vào album sự kiện.** Chúng vào Unprocessed (nếu bật).
- Burst: cả chùm đếm là **một** ảnh khi tính ngưỡng, nhưng cả chùm vào album. Vì 30 tấm burst không làm nên một sự kiện.
  Index chỉ lưu cờ burst, không lưu mã chùm, nên chùm = các ảnh burst liền nhau cách nhau ≤ 2 giây.

## 2. Ngày địa phương

- Một ngày tính theo **giờ địa phương nơi chụp**, bắt đầu lúc **04:00**. Vì ảnh lúc 01:30 sáng sau một buổi tiệc thuộc
  buổi tiệc đó.
- Múi giờ lấy từ ô vị trí đã tra tên (cột mới của `place_cells`). Ảnh chưa có múi giờ → múi giờ hiện tại của máy.

## 3. Vị trí và ảnh không có GPS

- Vị trí của ảnh = toạ độ trong metadata.
- Ảnh không có toạ độ (máy ảnh rời, ảnh scan) **mượn** vị trí của ảnh có toạ độ gần nhất về thời gian, cách ≤ **3 giờ**,
  cùng ngày địa phương. Không mượn được → ảnh đó không vào sự kiện nào, đi vào Unprocessed.
- Vị trí mượn chỉ dùng để gom nhóm, **không ghi** vào ảnh hay vào `photo_metadata`.

## 4. Nơi quen thuộc (Home, Work)

**Tự dò:**
- Gom các ô ~110 m có sẵn thành cụm: các ô cách tâm cụm ≤ 300 m là một cụm.
- Với mỗi năm dương lịch, một cụm là **quen thuộc** khi nó có ảnh trong **≥ 10% số ngày có chụp** của năm đó **và ≥ 20
  ngày**. Tính theo năm để bắt được người chuyển nhà.
- Các năm liền nhau của cùng cụm gộp thành một nơi có khoảng năm hiệu lực (ví dụ 2005–2014).
- Tên: cụm có nhiều ngày nhất là **Home**; cụm thứ hai là **Work** nếu ≥ 70% số ngày của nó là thứ Hai–thứ Sáu;
  còn lại là **Frequent Place**. Dòng phụ: `On 61% of days · Hai Ba Trung` (tên phường/quận đã tra).
- Hiện tối đa **5** nơi tự dò, xếp theo số ngày.

**Tự thêm (Add Place…):** chọn một điểm trên bản đồ, hoặc chọn một ảnh và lấy vị trí của nó. Đặt tên. Bán kính cố định
**500 m**. Không có khoảng năm: hiệu lực mọi năm.

**Hiệu lực:** ảnh nằm trong bán kính của một nơi **đang bật**, trong năm nơi đó hiệu lực, thì **không vào sự kiện**.
Bán kính của nơi tự dò = bán kính cụm + 200 m.

## 5. Thế nào là một sự kiện

1. Lấy mọi ảnh của một ngày địa phương **không** nằm ở nơi quen thuộc nào.
2. Chia theo **thành phố** (tên địa phương đã tra; chưa tra được thì theo cụm vị trí 5 km).
3. Mỗi thành phố có **≥ N ảnh** (N = ngưỡng, mặc định **8**, chỉnh 2–50) là **một sự kiện**.
4. Thành phố dưới N ảnh trong ngày đó gộp vào sự kiện **lớn nhất cùng ngày** nếu cách nó ≤ 50 km; không thì ảnh của
   nó vào Unprocessed. Vì một chuyến đi trong ngày ghé qua thị trấn bên cạnh vẫn là một chuyến.

**Gộp ngày liền nhau (tắt sẵn):** các sự kiện ở **cùng thành phố** vào những ngày liền nhau, hoặc chỉ cách nhau một ngày
không có ảnh, thành một sự kiện. Ngày ở giữa chỉ cần có ≥ 1 ảnh ở thành phố đó, không cần đủ N.

**Khoá sự kiện** = ngày bắt đầu + mã thành phố. Khoá không phụ thuộc ngưỡng. Vì vậy đổi ngưỡng hay bật gộp ngày sau khi
đã tạo album **không** đụng album cũ: chỉ đổi những sự kiện chưa tạo.

Tên thành phố có thể đổi sau khi album đã tạo (tra tên xong, geocoder ghi khác đi). Vì vậy sự kiện đã biết được nhận theo
**ảnh**: sự kiện mới chứa ≥ một nửa số ảnh ShotDex đã ghi cho một sự kiện cũ thì là sự kiện đó, giữ khoá cũ.

**Tên thành phố**: lấy tên thị trấn trần của geocoder (cột mới của `place_cells`). Bỏ phần ngữ cảnh sau dấu phẩy và số quận
bưu chính ở cuối ("Dublin 1" → "Dublin").

## 6. Đặt tên

- Mẫu: `<ngày bắt đầu yyyy-MM-dd> <thành phố> <số ảnh>`, ví dụ `2009-03-03 Dublin 024`.
- Số ảnh đủ 3 chữ số (`024`), 4 chữ số khi ≥ 1000.
- Thành phố: tên địa phương → nếu không có thì tên vùng → nếu không có thì quốc gia, bằng ngôn ngữ của máy.
- Chưa tra được tên nào: `2009-03-03 024`.
- ShotDex **đặt lại tên** (số ảnh mới, hay tên nơi vừa tra được) chỉ khi tên album trong Photos **còn đúng** tên ShotDex đặt
  lần cuối. Người dùng đã đổi tên thì không bao giờ đụng tới tên nữa.
