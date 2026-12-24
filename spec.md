# ShotDex — spec (đã tách)

File này từng là toàn bộ tài liệu thiết kế (575 KB). Ngày **2026-09-21** nó được tách thành
nhiều tài liệu trong thư mục [`docs/`](docs/README.md). **Không viết nội dung mới vào đây.**

| Cần gì | Đọc |
|---|---|
| Mục lục toàn bộ tài liệu | [`docs/README.md`](docs/README.md) |
| Quy trình phát triển (AI-native SDLC) | [`docs/PROCESS.md`](docs/PROCESS.md) |
| Mục tiêu sản phẩm, MVP | [`docs/00-overview/`](docs/00-overview/OV-01-product-goals-and-scope.md) |
| Kiến trúc, database, luồng index | [`docs/01-basic-design/`](docs/01-basic-design/BD-01-system-architecture.md) |
| Index EXIF trên máy và iCloud | [BD-03.02](docs/01-basic-design/BD-03-metadata-indexing-flow/02-exif-read.md) |
| Đặc tả từng màn hình | [`docs/02-functional-spec/`](docs/README.md#3-cây-tài-liệu) |
| Duplicates, xác minh Exact và so sánh A/B | [FS-06.06](docs/02-functional-spec/FS-06-collections/06-duplicates.md) |
| Extension, widget, Shortcuts | [`docs/03-extensions-and-integrations/`](docs/03-extensions-and-integrations/EX-01-shotdexkit-and-edit-extension.md) |
| Hiệu năng, bộ nhớ, riêng tư, thiết bị | [`docs/04-non-functional-design/`](docs/04-non-functional-design/NF-01-performance.md) |
| Kiểm thử, quy ước code | [`docs/05-testing-and-conventions/`](docs/05-testing-and-conventions/QA-01-test-strategy.md) |

Bảng ánh xạ từ mục cũ (`§1` … `§16`) sang tài liệu mới: [`docs/README.md` §4](docs/README.md#4-ánh-xạ-từ-specmd-cũ).

Nội dung gốc vẫn còn trong lịch sử git.

Token thiết kế (màu, bo góc, khoảng cách, tier) vẫn ở `DESIGN.md`.
