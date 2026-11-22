# All-intents loop (2026-11-22)

User 2026-11-22: "check all intent xem còn gì chưa làm thì loop làm all đi. những intent nào xung đột nhau thì phải
hỏi lại tôi trước khi tạo loop". Audit of all 68 intents done 2026-11-22 (HEAD 90369d95); conflicts asked and
answered below. One row per pass.

## Decisions (user, 2026-11-22) — do not re-ask

- **FS-21 iPad Mac-style: BUILD IT.** It replaces FS-03.17a and the Video Studio iPad layout (block M). First reconcile
  FS-21 with what shipped since 10-04 (Utilities tab, viewer-like-photos FS-02 §8, search-like-photos FS-01.03c,
  Compare = Duplicates A/B), then code.
- **Editor top band follows the FS-03.17 board** (Compare at the end of the band, no `⋯`), not FS-03.18 §6 as coded.
  Change code; rewrite FS-03.18 §6 to match.
- **ui-review-1002: dismissed.** Mark the intent dismissed; do not apply `.planboard/ui-review-1002/spec-pending/`.
- **restore-from-nas-to-album: dismissed** ("có chức năng import được từ NAS là được rồi").
- **Mac sidebar footer: stacked like the board** (AC-71) — several running jobs show at once, not a priority chain.
- **Duplicates v3 task 7: dropped** (needed a face fixture).
- **"Keep in Photos" renamed** to plain words saying the ShotDex smart album also appears in the iOS Photos app —
  user's example "Also show album on Photos app"; pick a short US-English Title Case label (e.g. "Show in Photos
  App") with a footer that explains it. **Default ON for every smart album, duplicates included** (FS-06.12 wins;
  rewrite FS-06.08 AC-31).
- **Keep-in-Photos albums stay at the top level** in Photos (only Event Albums use the `ShotDex Events` folder).
- **Also in scope:** Keep offline for Mac · FS-03.18 AC-5 (keep the decoded original) · iPad external display ·
  one-time purchase (StoreKit). The last two have no intent: write `/intent` → `/spec`, then **stop and ask** the user
  to accept (StoreKit also needs price + what is locked) before coding.
- Claude decides alone: coordinating `EventAlbumWriter` with `PhotosAlbumSync` (serialize PhotoKit writes), Mac board
  still saying "Remoto" (fix to ShotDex, never rename the app), doc-only stale rows.

## How a pass runs (read first every pass — this header is the memory)

1. Take the first row whose status is `todo`; set it `doing`. A row too big for one pass: split it into new rows
   right below, do the first.
2. Read the intent, the spec AC rows and the boards the row names. Spec + board both exist → code straight away
   (no `/plan`). New feature without spec → `/intent` + `/spec`, then stop for acceptance.
3. Code. Logic in Domain/Data. Tests in `ShotDexTests/` (Swift Testing, in-memory GRDB).
4. `/build` (iPhone 17 by `id=`), plus the Mac scheme when shared files or `ShotDexMac/` changed. Zero errors/warnings.
5. `/test <Class>` for touched classes only. **Never** the full suite or `Tools/gate`.
6. UI: design and code move together — edit the board in `docs/design/<device>/project/` (light + dark), publish to
   the device canvas (read the url first), screenshot every state on each device it ships to, compare with
   `Tools/design-board`. Test library has no faces. No blind taps. `~/.claude/tools/sim-clean` after a test batch.
6b. **Two review rounds on every row that changes code, covering code AND UI** (user 2026-11-22: "mỗi lần code
   phải review 2 lần cả code và UI"). Round 1: the `.claude/agents/` reviewers that match the change — code side
   (e.g. `swift-concurrency`, `photokit-guard`, `data-migration`, `test-coverage`, `memory-leak`) plus UI side
   when a view changed (`design-parity`, `ux-reviewer`, `design-reviewer`, `device-layout`, `copy-consistency`),
   run in parallel; fix every real finding, rebuild, retest, re-screenshot. Round 2: run the same reviewers again
   on the fixed diff; fix what is left. Record both rounds' findings + fixes in the row's Notes. Doc-only rows skip.
7. Same commit: AC "Chứng minh bằng" cells, the intent's `Tiến độ` row, this table.
8. Commit only your paths: `/usr/bin/git add <paths> && /usr/bin/git commit -m … -- <paths>`. Never `add -A`,
   `stash`, `reset --hard`, `checkout -- <file>` (other sessions share this checkout). Do not push.
9. Real-device-only ACs: do not fake; list them in row 30.
10. Blocked on the user → mark row `blocked: <question>`, move on; ask all blocked questions together at the end.

## Rows

| # | Work | Status | Notes |
|---|------|--------|-------|
| 1 | Doc hygiene: dismiss ui-review-1002 + restore-from-nas intents; refresh every stale `Tiến độ` row found by the audit (also-on-nas, photos-album, smart-album-on-nas, macos-app, backup, keep-offline, user-wishes, video-studio, smart-album-like-photos, viewer, search, editor-feel, immich, FS-24 "spec produced"); FS-18 README L35/L59 (08c leftovers); `06-duplicates.md` L5 "§14 chưa code"; handbrake note marked research; dup v3 task 7 dropped; Mac board "Remoto" → ShotDex; BD-03.05 note that hashes joined the payload | done | Remoto already reverted (427c069b); FS-18 D15 struck too |
| 2 | Rename "Keep in Photos" (code, strings, FS-06.08/06.12, boards iPhone/iPad/Duo/Mac); default ON incl. duplicated albums (AC-31) | done | "Show in Photos App" + footer; duplicate now ON; 32 tests green; iPhone 26.5 shot; boards edited, canvases published separately. Reviews (after the fact, user rule 22/11): R1 copy-consistency + ux-reviewer → orphan "X copy" album on duplicate-then-delete, "keep" wording in access note + delete dialog, comments; R2 photokit-guard + copy-consistency → cleanup not cancellation-safe, iOS/Mac access note mismatch, Mac strings missing from catalog. All fixed in the row 3 commit |
| 3 | Serialize PhotoKit album writes: `EventAlbumWriter` + `PhotosAlbumSync` share one writer queue; test | done | actor PhotoLibraryWriteQueue (round-robin, per-writer FIFO, cancel drops waiter) wired in AppDependencies/MacDependencies. R1 swift-concurrency: clean (flaky sleep-based tests → waitingCount polling); R1 photokit-guard: orphan race, access drop mid-pass (re-check canWrite per batch), doc scope. R2 photokit-guard: cleanup must survive cancellation (Task.detached). Tests: queue 4, PhotosAlbumSync +4, 40+ green; iOS + Mac build clean in touched files. Not measured on device |
| 4 | Mac sidebar footer stacked (AC-71) for index, Common Photos, upload, ingest, On Server | done | SidebarFootStack (order index→source→On Server→upload→ingest→Common Photos, max 3 + "+N more", 2 when sidebar <332pt), MacSidebarFoot 44pt frames. R1 ux-reviewer + a11y-voiceover: stopped run looked paused → orange Paused/Interrupted/Failed; On Server "Waiting"; height cap; VO labels/values; plural key; Resume fixedSize. R2: VO double-read On Server, log button label, "Common pho…" → "Common", MAC_STYLE orangeText. 8 tests green; Mac + iOS build; DEBUG-preview shots light/dark; 5 Mac boards published. Not shot: real concurrent jobs, On Server Waiting |
| 5 | Mac settings: S7 People and Pets (`SubjectScanModel` into Mac target) + `mac-settings-panes.json` (AC-59) | done | Scan for People and Pets switch in Mac Settings › Drives and Indexing (board MAC_SettingsSources; off by default, rescans 60 s after launch unless on battery). Fixed iOS too: folder/drive photos were never scanned. AC-59 script mac-settings-panes.json passes (6 panes). Builder ran R1/R2 swift-concurrency + ux-reviewer; independent memory-leak review → RAW full demosaic (use embedded preview), cancel per item; "recognizing" spelling. SubjectScanTests 15/15; 2 boards published. blocked: Clear Scan Results on Mac? (not on board). Left: photos indexed while open wait for next launch; battery check only at launch; no real RAW fixture |
| 6 | Mac backup FS-22.06: `MacAgentTests`, U9 (AC-113 glyph/Get Info), AC-40…53 table | done | Helper logic moved to shared `MacAgentProtocol` (launch arg, per-key command mailbox, run/On Server codec, heartbeat, runner/registration/quit/awake decisions); `MacAgentTests` 17 + `MacAgentStatusTests` + `MacPowerTests` green. Mac sleep line "Mac went to sleep at N of M. Resumes when it wakes.". U9: Get Info › On Server now lists hash-matched server files (was own copies only); shots light/dark `build/intents-loop/row6/`. R1 test-coverage/swift-concurrency/design-reviewer → literal runner table, future heartbeat, bounded waits, stale matchedOnServer, cancel lookup, row a11y label + name tooltip, copy. R2 → cross-process command loss (one key per command), stale keyword/save writes after await, partial-state tests. Real-Mac only: AC-43 Quit, 44 kill -9, 45 ≤1 s notify, 47 ≤10 s, 48 SM-1, 49 NSWorkspace sleep, 50 pmset, 53 PhotoKit while quit; AC-40/41/42/51/52 scripts not run |
| 7 | `/verify FS-06.08` §3c AC-20…37 + the tests it names | done | 15/18 green, 3 partial (AC-26 transient dim not capturable, AC-27 alert unshot — no DEBUG read-only DB, AC-30 only DB-level). No product code changed → no review rounds. Tests: `SmartAlbumPhotosParityTests` +4 (`noValidConditionCountsTheWholeLibrary`, `favoriteWriteWakesTheAlbumAndMovesItsCount`, `fastPassWritesEditedAndBurstAndOldRowsAreFilled`, `saveOnAReadOnlyDatabaseThrows`), 21 tests in 3 suites green. ui-drive iPhone 26.5 light+dark, Duo inner (dumps + sim-shot), Mac `mac-row7-smartalbum.json` light+dark; all in `build/intents-loop/row7/`. Not run: iPad (sim off), 18.6. Findings for later: Duo editor Cancel/Save sit in a vertical rail (`prefersVerticalBar`) while board `DI_SmartAlbumEditor` draws them in the top bar; album-screen rename of a taken name says *Something Went Wrong* with the name lower-cased; header VO label "In Photos, 1 photos"; spec says column `burstIdentifier`, code `isBurst`. Sim Photos app keeps the Row7 test albums (delete keeps the Photos album by design) |
| 7b | Fix row-7 findings: rename to a taken name shows "Something Went Wrong" (lower-cased name) → proper message; conditions bar VoiceOver "1 photos" plural; Duo inner editor Cancel/Save in vertical rail vs board top bar (pick code or board, match); spec says `burstIdentifier`, code `isBurst`; AC-26/27/30 partial — add DEBUG read-only switch for AC-27 alert shot if cheap | done | Name Already Used / Name Required alerts with typed name, OK reopens Rename; "In Photos · N photos" plural; Duo inner: code right (vertical bar), board DI_SmartAlbumEditor fixed + DESIGN.md corrected; spec isBurst; DEBUG -SmartAlbumSaveFails → AC-27 ✅. R1/R2 ux, copy, a11y, design: typed text kept, Rename disabled empty, VO announcement. 16/16 tests |
| 7c | Duo inner: ~20 DI_* sheet boards (AdvancedSearch, ChartEditor, DateRange, AddSource, ServerForm…) still draw Cancel/Save in the top bar; code uses the vertical bar — fix boards to match code, publish. Plus: after deleting a smart album and going Back, Collections tile stays ≥6 s though DB row is gone — investigate + fix | done | 8 DI_* boards (AdvancedSearch, ChartEditor, BackupNew, ServerForm, ServerUpload, Metadata, Compress, VideoCompress) moved actions to the vertical bar, code-verified (.prefersVerticalBar), 3 spot-checked on Duo 27.1, published; Settings family already right. Tile bug: AlbumsScreen .task stops under pushed screen → syncSmartAlbumRows on reappear + numbered reads; 4 tests; R1/R2 ux + concurrency fixed race + dropped counts. Left: page-sheet bar position (DateRange, AddSource, KeepOnIPhone, AIProviderForm) unmeasured |
| 8 | Viewer like Photos FS-02 §8: AC-4, 6, 8, 9, 13, 14, 16, half AC-5; spec-sync with `f80e1c09` (capsule removed); FS-02.06 AC-1 re-measure | done | 15/17 green: +AC-4/5/6/8/9 (ui-drive iPhone 26.5 light+dark, iPad 26.5, screen-recording frames), +AC-13/14 `ViewerDecodedCacheTests` (sim library), new AC-17. Bug found while proving AC-9: first right swipe after opening closed the viewer (system zoom drag-to-dismiss) → `.interactiveDismissDisabled()` in `PhotoViewerZoom.swift`; iOS + Mac build. FS-02.06 AC-1 re-measured on Photo Info › Status. Spec-sync: FS-02 README/02/07 + 06 viewer row drop the capsule. R1 iphone-ux + ux + test-coverage → test sleeps → polling, `.enabled(if:)` gate, cancel; R2 → misplaced poll loop fixed; rest clean. Open: AC-10 (no 18.6 sim), AC-16 (driver Esc never reaches app), Duo taps after opening didn't land; swipe-down has no background fade (§8 D2, never built — now the only dismiss feedback); Photo Info shows Format `public.jpeg` (UTI) |
| 8b | Viewer follow-ups: swipe-down close has no background fade (FS-02 §8 D2 asks for it — build it); Photo Info Format shows `public.jpeg` → human name ("JPEG", "HEIC", "RAW (ARW)"…) iOS + Mac | done | `ViewerDismissDrag` (photo follows finger, shrinks to 0.6, background fades over 0.35×height, chrome gone at 25%, close >140pt/flick >900, cancel on upward >300 at release, Reduce Motion fade-only); cover `.presentationBackground(.clear)` so the grid shows; video scroll view clear. `FileFormatName` for Format row iOS + Mac (JPEG/HEIC/DNG/RAW (ARW)). AC-18/19 added; 16 tests green (`ViewerDismissDragTests`, `FileFormatNameTests`, `ViewerLoadingTests`). Boards PH/IP/DI/DC_Metadata + MAC_Viewer/ViewerCloudDownload Format value fixed, not published. R1 iphone-ux-review: commit line invisible (fade reach 0.5→0.35, chrome 0.35→0.25) fixed; scale floor 0.75→0.6 fixed; zoom-transition jump uncapturable, left; 40° diagonal + haptic declined (AC-17 paging). R1 a11y-voiceover: no VO escape → `accessibilityAction(.escape)`; interrupted close → reset on appear. R2 both: no blockers; spring reset on paging `.failed` skipped when inactive (fixed); drag starting on a clip scrubber needs a runtime check (pre-existing pan). swift-concurrency not run: gesture state is main-thread, no async. |
| 9 | Search like Photos FS-01.03c: AC-6, 11, 16, 18, 20, 21 | done | 24/26 green: +AC-6, 11, 16 (shot), 18, 21. New `SearchSessionTests` (interpretationRowFirst, typingFastUpdatesOnceOffMain, didYouMeanRowWhenNothingMatches, indexingLineCountsWhatIsLeft) + `SearchRecentsModelTests` — GRDB trace proves no SQL on the main thread; 60 search tests green. Shots `build/intents-loop/row9/`: iPhone 26.5 light+dark, Duo inner 27.1, Mac. No product code changed → no review rounds. Open: AC-20 half (sim re-index too fast to shoot, no DEBUG progress flag), AC-22 (no 18.6 sim), AC-18 PhotoKit half by code only. Left: Mac has no Did you mean (§6); boards PH/DI/DC/MAC_Search draw no interpretation/Did-you-mean/Reading states; a leftover word (`ISO 200 24mm sunsett`) gives 0 results in Search and hides Open in Library — 03b invite chip never built; `f > 1.2` also suggests lens `24.0-120.0 mm F4.0`; VO says `1 photos` on suggestion rows; empty-state copy is system `Check the spelling or try a new search.`, spec says `Try a different search.` |
| 9b | Search follow-ups: Mac lacks "Did you mean" (FS-01.03c §6); PH/DI/DC/MAC_Search boards miss reading-row, Did-you-mean, indexing-line states (draw them); leftover word (`ISO 200 24mm sunsett`) → 0 results hides Open in Library, 03b invite chip never built; `f > 1.2` also suggests lens "24.0-120.0 mm F4.0"; VoiceOver "1 photos" on suggestion rows; empty-state text should be "Try a different search."; DEBUG switch to fake indexing progress for AC-20 shot | todo | |
| 10 | Also on Server / FS-06.12: AC-250, 256, 257 (Duo cover, 18.6 if runtime), 258, 259 | todo | |
| 11 | FS-19.07 T21: re-verify AC-107…113, close AC-74/85/92/93 | todo | |
| 12 | FS-06.10: AC-12 (Mac Download Originals), AC-14 (Duo) | todo | |
| 13 | Duplicates Immich: I11 (seed Similar group), I13 (Duo inner), I15, I16 (cancel test), D12; refresh v3 screenshots after §14 layout | todo | |
| 14 | FS-24 compress: AC-24.16, 18, 20, 22; tick 24.01–14 rows | todo | |
| 15 | FS-25 Event Albums AC-24: Duo cover, Mac, board compare | todo | |
| 16 | FS-03.18: AC-2 pixel identity, AC-3 render count, AC-4 histogram count, AC-9, AC-10 iPad/Duo shots | todo | |
| 17 | FS-03.18 AC-5: keep the decoded original while editing (memory ceiling + pixel tests) | todo | |
| 18 | Editor band per FS-03.17 board: Compare to band end, no `⋯` on island iPhone; rewrite FS-03.18 §6; boards | todo | |
| 19 | FS-03.17 §5 shared (ruler, layer handles, B·I·U/px row, AC-9…17) + 17b/17c Duo inner/cover; mark 17a superseded by FS-21 | todo | split when started |
| 20 | FS-12 Video Studio phone/Duo: trim tasks 23–38, media panel (09), settings/export (10/10b), 03/03b, 17/17b, parity runs | todo | split when started; iPad block M goes to FS-21 |
| 21 | FS-21 reconcile: update FS-21 docs for Utilities tab, FS-02 §8, FS-01.03c, Compare removal, FS-08 sections; ask only if a real conflict appears | todo | |
| 22 | FS-21 code: shell (sidebar/toolbar/inspector), then the plan's 59 tasks in order | todo | split into plan phases when started |
| 23 | FS-21 editor (replaces 17a) + Video Studio iPad block M | todo | after 22 |
| 24 | Mac AC tables: FS-19 `06-acceptance-criteria.md`, FS-18.06 ⚠️ rows that are codeable | todo | |
| 25 | Keep offline for Mac: board + code (servers, external drives) | todo | |
| 26 | Shared index: run the compiled-only BD-03.05 tests on a sim | todo | |
| 27 | Common Photos: AC-130/143 board compare; spec vs `34e9f417` (Copy N / Move N) | todo | |
| 28 | iPad external display: `/intent` + `/spec` + board, then stop for acceptance | todo | |
| 29 | One-time purchase (StoreKit): `/intent` + `/spec`, then stop — ask price and what is locked | todo | |
| 30 | Final: one list of every real-device-only AC across intents; ask blocked questions | todo | |
