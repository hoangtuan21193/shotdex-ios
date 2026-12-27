# EX-05 — Action Extension "Edit in ShotDex" (đã bỏ)

`EX-05` · deep link `shotdex://` · bỏ 2026-12-27

> **2026-12-27 — bỏ `ShotDexEditAction`.** ShotDex tập trung quản lý ảnh, không còn editor để mở vào. Dòng **Edit in
> ShotDex** trong share sheet biến mất cùng target. App còn ba extension: Share ([EX-03](EX-03-share-extension.md)),
> Widget ([EX-02](EX-02-widget.md)) và BackupUpload.

**Còn lại một luật:** link cũ `shotdex://photo?id=<assetId>&edit=1` vẫn mở **trình xem** của ảnh đó; `edit` bị bỏ qua.

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | link `shotdex://photo?id=<assetId>&edit=1` | mở link | trình xem mở đúng ảnh, không có editor | ✅ `WidgetSharedTests.oldEditLinkOpensThePhoto` · tay: iPhone 17 26.5, app tắt, `xcrun simctl openurl` |
| AC-2 | bản build iOS | xem các extension trong gói | chỉ có Share, Widget (`PlugIns/`) và BackupUpload (`Extensions/`) | ✅ build Debug 2026-12-27 |
