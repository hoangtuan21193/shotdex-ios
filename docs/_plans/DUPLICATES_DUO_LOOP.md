# Duplicates on the Duo inner — review/test loop (2026-12-01)

User 2026-12-01 (real iPhone Duo, build 2156, inner screen): "giao diện duo màn hình trong đang lỗi. text thì bị che.
banner hiện progress vô duyên. lúc bấm delete ở hàng duplicate có 2 ảnh thì nó lại nhảy xuống dưới. lỗi quá trời. loop
review test màn duplicate".

Boards: `docs/design/duo/project/DI_Duplicates.dc.html`, `DI_DuplicatesCompare.dc.html` (cover `DC_Duplicates`).
Code: `ShotDex/Features/Duplicates/`. Duo is driven only with `Tools/ui-drive` + `Tools/sim-shot inner`; never real
photos with faces in screenshots (the user's own screenshot is the only face shot allowed here).

## How a pass runs
1. Take the first `todo` row, set it `doing`.
2. Reproduce on the Duo 27.1 sim (6E3CE306-B474-4EBD-953B-E7D807BB25BC) with generated face-free test photos (near
   copies of gradients/objects) or the DEBUG demo data, masked `sim-shot inner` before.
3. Fix in code (logic in Domain/model), keep iPhone/iPad/Mac unchanged unless the bug is shared — then fix there too.
4. Build into `build/sim`, run only the touched test classes, screenshot after (light + dark), compare with the board
   (`Tools/design-board compare`, ≤ 2pt). Board edited in place if the fix changes the design.
5. Two review rounds (code + UI agents in parallel: duo-ux-review, design-parity, ux-reviewer, device-layout,
   cavecrew-reviewer), fix, commit own paths, row → `done (<commit>)`.
6. New findings become new rows. The loop ends when every row is done or blocked; then reinstall on the real Duo
   (Release + `-xcconfig Tools/ReleaseLocal.xcconfig`, `build/device-release`) and report.

## Rows

| # | Task | Status | Note |
|---|---|---|---|
| D1 | Header: the "Duplicates" title is covered by the Exact / Similar / Burst switcher; "Burst" is cut by the sort button; the switcher overlaps the back button area. Lay out title, switcher, sort, refresh so nothing overlaps at 951pt (and the narrow cover) | done (uncommitted) | Cause: the filter sat in the toolbar's *principal* slot, which iOS centres over the whole bar wherever the title and buttons are; on the device the bar is horizontal (on the 27.1 sim Back/Sort/↻ go to the vertical bar, so the sim never overlapped). Now `DuplicatesFilterPlacement` (Domain): ≥1000pt principal (iPad full screen, board IP_Duplicates unchanged), 840–1000 the filter follows the title in the leading group (Duo inner: title x20, filter x116.7 — cannot slide under either), <840 the phone band. System title removed whenever the filter is not principal. Board DI_Duplicates: filter moved to x116.5. Verified on the sim only (vertical bar); the horizontal-bar case needs the real Duo (D9). iPad windows under 840pt (mini portrait, Split View) now get the band like the phone. |
| D2 | Progress card "Step 3 of 3 · Comparing matches … Stop Checking" is a big card above the list — user finds it out of place. Replace with a compact progress that fits the header/list (decide against the board; draw it on DI_Duplicates) | done (uncommitted) | `DuplicatesToolbarProgress`: 16pt accent ring + footnote "Comparing · 72 of 21,096" right of the filter (ring alone with the Source popup or under 900pt); ↻ becomes ✕ Stop Checking (Esc, help, hints) as FS-06.06 §7.3 already said; card kept only for the first check over an empty list. iPad gets the same (same code path; its board draws no check state). iPhone band unchanged. Board: tweak `checking` (+ `sources`), light/dark. Shots `build/duo-loop/shots/after-{light,dark}-checking.png`. |
| D3 | Tapping delete (All Trash / Trash on a photo) in a 2-photo group makes the list jump down. Keep the scroll position anchored on the acted group | done (uncommitted) | Causes: (1) the progress card came and went above the list on every scoring pass (a delete reloads → pass restarts → card gone then back = jump down) — gone with D2; (2) wide screens padded the list bottom +72pt for a Delete bar they don't have, so marking then deleting near the end shrank the content. Now bottom padding only on compact, `.scrollPosition(id:anchor:.top)` + `scrollTargetLayout`, and `DuplicateScrollAnchor` (Domain, tested): a top group that only lost a photo keeps its place under its new id, one that left hands the top to the next group (the one above at the end). Proof: Stop (card removal case) leaves the list still in after-light frames; delete run `build/duo-loop/after/delete`. |
| D4 | Third card in a 3-photo group is cut at the right edge and its info rows show no values (File/Size/Date/Albums empty); groups wider than the screen need a defined layout (scroll with a visible cue, or fit) | done (uncommitted) | `DuplicateRowLayout`: tiles shrink so the whole group fits the row (5 → 154pt on the Duo), down to 150pt (140 cut the Date value); past that the row scrolls behind a 32pt fade into the card (`VideoOverflowScrollRow` + `fadeColor`), every tile with its facts (HStack, not lazy). File "—": rows the check hashed before the index read them have no `originalFilename`/`fileSize`; traits now read both off the asset's resource and the card falls back to them. Not reproduced: empty values on a cut card (sim tiles 160 always fit 3) — watch on device (D9). |
| D5 | Full review sweep of Duplicates on the Duo inner (and cover) after D1–D4: run the review agents, add every real finding as a row | todo | |
| D6 | Stop glyph: two reviewers read the bare ✕ in ↻'s slot (beside Back in the vertical bar) as "close screen". FS-06.06 §7.3 specifies ↻ → ✕ Stop Checking, so it was kept (help + VoiceOver hints added). User call: keep ✕, or `stop.circle` / a labelled "Stop" beside the progress words | todo — needs user | review round 1 (ux-reviewer, duo-ux-review) |
| D7 | After Stop nothing says the comparison is incomplete: the words vanish and ↻ comes back in the same slot (a late tap starts a full check again). Show "Stopped · 72 of 21,096" in the progress slot until the next check or leaving the screen; consider holding ↻ disabled ~1 s after the swap | todo | review rounds 1–2 (ux-reviewer) |
| D8 | Board vs system chrome on DI_Duplicates: the board's kind filter draws a grey track with a white selected pill and a white band under the title row; the iOS 26 bar draws the system segmented control (inverted fills) and no band. Pre-existing; redraw the board to the system look or accept | todo | design-parity round 1 |
| D9 | Real Duo check of D1/D4 in a horizontal top bar (the 27.1 sim puts Back/Sort/↻ in the vertical bar, so the sim never showed the overlap): Back + title + 340 filter + progress words + Sort + ✕ at 951 and 867; a 3-photo group's facts on device; also the one-frame principal→leading flip on open (width unmeasured on the first frame) | todo | needs the real device (Release reinstall, end of loop) |
| D10 | Facts at the 150pt minimum tile in en-US / de: "11/30/26, 8:47 PM" is longer than the demo locale's "26/11/30, 20:47" (which cut at 140). Capture the 7-photo row in en-US and de, or let the Date value scale/wrap | todo | duo-ux-review round 2 |
| D11 | Tile caption "In album: On NAS · Sh…" truncates on every copy at 154–160pt; the facts row already says "In 2 albums". Shorten the caption on wide rows | todo | duo-ux-review round 2 |
| D12 | Wide screen, check running, every group hidden by the Source filter: the list area is blank (`emptyState` returns nothing while scanning) and only the 16pt ring shows life. Show the "Nothing in …" state while checking | todo | ux-reviewer round 2 |
| D13 | `-ShotDexDemoDuplicates` (DEBUG, sim): seeding re-creates the whole set when one photo was deleted (old ones stay in the library) and renders the JPEGs on the main actor (screen frozen ~1 s on first open); groups are not added when the hash cache was never written | todo (low) | cavecrew-reviewer rounds 1–2 |
