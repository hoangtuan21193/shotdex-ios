# FS-24 Video compression (batch HEVC)

| Field | Value |
|---|---|
| Intent | [`docs/_intents/2026-11-17-batch-video-compress.md`](../_intents/2026-11-17-batch-video-compress.md) (accepted 2026-11-17) |
| Evidence | [`docs/_intents/2026-11-17-handbrake-convert-evidence.md`](../_intents/2026-11-17-handbrake-convert-evidence.md) |
| Devices | iPhone · iPad · Duo inner + cover · Mac |
| Progress | **in progress**: §1–9 built 2026-11-17 (boards `*_VideoCompress[Run]`); §10 Compare Videos + summary spec and boards (`*_VideoCompressDone`, `*_VideoCompare`) 2026-11-18, coded the same day (`VideoCompareModel` shared, `VideoCompareScreen` iOS, `MacVideoComparePage`; tests `VideoCompareTests`). `/verify` 2026-11-18: 26/26 unit tests green; Compare AC-24.15/19/21 proven, AC-24.16/18/20 partial (Duo cover, Duo zoom, real delete tap), AC-24.22 unproven; AC-24.01–14 not re-run this pass. 2026-11-19: AC-24.17 proven on real players; AC-24.22 proven on Mac and for Space/arrows/⌘arrows on iPad, Esc/⌘⌫ on iPad unproven (simulator does not deliver those keys) · 2026-11-23 (loop row 14): AC-24.03/04/06/07/08/09/14 ✅ by test (27/27), AC-24.11/12/20 ✅ (iPad 26.5 demo, confirmed PhotoKit delete; fix: summary row keeps its name and says *Original in Recently Deleted*); AC-24.01/02/05/10/13 screenshots not retaken (iPhone sim taken by another session), AC-24.16/18 Duo blocked, AC-24.22 iPad Esc/⌘⌫ needs a real keyboard |

## 1. Behaviour

1. The selection's ⋯ menu has its own **Compress Videos** row (after Resize), on Library,
   Album, Smart Album and On This Day; Mac: **Image › Compress Videos…**. It is enabled when the
   selection holds at least one video. Resize (photos, [FS-28.01](FS-28-resize-export-raw/01-resize.md)) is unchanged. Mixed photos and
   videos → Compress Videos works on the videos alone, and the screen says how many photos were
   left out.
   Also from the **Utilities** tab, Library group, under Duplicates and Resize (2026-11-20, FS-06.01 §5b): the row
   opens the system picker limited to videos, then this screen on the picked videos; a cancelled picker opens nothing.
2. Compress Videos screen:
   - **Quality**: `Maximum` · `High Quality` (default) · `Balanced` · `Smallest`, each with a one-line
     description. No raw RF/bitrate number.
   - **Size** (resolution cap): `Original` (default) · `4K` · `1080p`. The long edge is capped,
     never enlarged; aspect ratio is kept.
   - **Estimate**: total before → estimated total after, and the space saved.
   - Note: "HDR stays HDR. Originals are kept until you delete them."
   - Header: `Cancel` · title · `Compress` (accent).
3. Encoding (idea from HandBrake `encvt.c`, own code on AVFoundation):
   - HEVC, **constant quality** `AVVideoQualityKey`: Maximum 0.70 · High 0.60 · Balanced 0.50 · Smallest 0.40
     (HandBrake VT 1080p = 0.60; spike 2026-11-17: synthetic 1080p H.264 40 Mbps → 88% / 58% / 38%).
   - `RealTime = false`, `PrioritizeEncodingSpeedOverQuality = true` (HandBrake preset `speed`).
   - The source is read as 10-bit 4:2:0. **HDR (HLG / PQ) stays HDR**: Main10 + the source's
     primaries, transfer function and matrix. SDR sources stay SDR (Main10 is still used, which
     costs nothing in size and avoids banding).
   - Audio: **AAC sound is copied untouched** (camera and iPhone files: R6 II carries AAC 256 kbps, ~0.5% of
     a compressed file — encoding it again loses quality for nothing). Other sound (PCM…) is encoded once to
     AAC 256 kbps, keeping the channel count (max 2). Frame rate and duration
     unchanged.
4. Batch: a queue, **one file at a time** (two on Mac). The screen does not lock while it runs;
   iOS gets the system's background grace period when the user leaves the app (no
   `BGContinuedProcessingTask` yet: a long batch left in the background can be stopped by iOS —
   the files already saved stay). Per-file and overall progress. `Stop`
   cancels the current file and the rest; files already done are kept. One file failing does not
   stop the others.
5. **Skip rule:** if the output is ≥ 95% of the source size, it is thrown away and the file is
   reported as "Already compact". The original is untouched.
6. **Free space:** before each file, the space available for important work (`DiskSpace`,
   `volumeAvailableCapacityForImportantUsage`, the same figure Resize and the downloads use) must
   be at least 2 × the source size + 500 MB (original copy + output + Photos' copy of it), re-checked after the download; otherwise the batch stops with "Not enough free
   space". (Purgeable space counts: the system reclaims it for a write the user asked for.)
7. Save: a new video in Photos with the original's **capture date, location and favourite** and
   in the **same albums** (user albums). The original is kept. The copy's file name is the
   original's with `_compressed` appended (`IMG_0042.MOV` → `IMG_0042_compressed.mp4`), so the two
   are told apart in Photos' Info, in Files and on a server; a name that already ends in
   `_compressed` keeps a single suffix.
8. Summary (boards `*_VideoCompressDone`): "Compressed N videos · saved X"; each row says
   `<before> → <after> · −NN%`, or why it was skipped/failed. Buttons `Compare Before and After`
   (opens §10 on the first compressed file), `Delete Originals` (moves the originals of
   successful files to Recently Deleted through PhotoKit's own confirmation) and `Done`. A
   compressed row is itself a button (chevron) that opens §10 on that file; Mac: double-click.
   **Wide screens (iPad, Duo inner; changed 2026-11-20 at the user's request):** once Compress is
   pressed the setup inspector goes away and the job owns the screen — one column ≤ 760pt, centred,
   with a hero card at its top and the file rows under it. Running hero: "Compressing 2 of 5",
   overall %, the batch bar, "Saved X so far · About N min left" (time left from the pace so far,
   shown once ≥ 5 s and ≥ 3% have passed), the HDR/originals note. Finished hero: "Saved X" as the
   headline, "Compressed N videos · M already compact", `Compare Before and After` and
   `Delete Originals` side by side. `Stop` and `Done` move to the toolbar's trailing edge
   (FS-21.02b §2). The phone and the Duo cover keep the stacked layout with the button at the foot.
   **Duo inner, setup (2026-12-13 at the user's request, board `DI_VideoCompress`):** the choices leave
   the inspector for the rail in the right-hand strip, as on the Create tools (DESIGN.md, "Duo inner
   rail"): two icon cells, **Quality** (a list, name and one line each) and **Size** (a short list), each
   opening one narrow panel beside the rail; tapping its cell again or the video list closes it. The
   estimate and the HDR/originals note head the video list, which runs to the panel. Cancel stays at the
   leading end of the top bar and `Compress` keeps its word at the trailing end, as on iPad. Running and
   finished are as above.
9. iCloud originals are downloaded first (network allowed), with that phase shown in the
   per-file progress.

10. **Compare Videos** (boards `*_VideoCompare`; added 2026-11-18 at the user's request): the
    original (A) and its compressed copy (B), modelled on the photo Compare (`PhotoCompareScreen`).
    - **Panes**: stacked on a compact screen, side by side on a wide one (≥ 700pt; photo Compare
      now picks by photo shape, FS-06 §7.6); Mac: in the same window, the list page gives way to it and `‹` comes back
      (`mac-few-windows`). Each pane is labelled `A Original · <size> · <codec>` and
      `B Compressed · <size> · −NN%`.
    - **One clock**: a single transport drives both — play/pause, a scrubber with time and
      duration, previous/next frame. B follows A's time: seeking moves both to the same frame;
      while playing, B is slaved to A's clock (drift corrected, never more than one frame apart
      when paused). Sound comes from A (identical after §1.3's copy); a speaker button mutes it.
      Opens paused on the first frame.
    - **Zoom**: a pinch zooms both panes to the same spot (1×–8×), a drag pans both, a double-tap
      toggles 1× ↔ 3× at the tapped point; a `N×` badge shows on each pane while zoomed. Works
      while playing and paused. Mac: trackpad pinch or ⌘-scroll.
    - **Hold** a pane (Mac: hold Option) = the other video's frame at the same zoom, as in photo
      Compare, so the two can be flicked at one spot.
    - **Header**: close · file name + "Saved X" · `Delete Original` (red; icon-only on a compact
      screen). It deletes this file's original through PhotoKit's confirmation; the pair then leaves
      the comparison and the next one shows; with none left the screen closes, and the summary
      counts the deletion.
    - **Stepping**: `‹ Video N of M ›` walks the files that were compressed (skipped and failed are
      not in it).
    - **Keys** (iPad with a keyboard, Mac): Space play/pause · ←/→ frame · ⌘←/⌘→ video ·
      ⌘⌫ Delete Original · Esc close.
    - iCloud originals: A streams with network allowed (as the Viewer); the compressed copy is
      local, just written.

## 2. Acceptance criteria

| AC | Criterion | Proof |
|---|---|---|
| AC-24.01 | ⋯ menu has Compress Videos, enabled with ≥1 video selected; Resize unchanged | ui-drive iPhone + screenshot |
| AC-24.02 | Mixed selection: the screen says "M photo(s) in the selection … left out" | screenshot |
| AC-24.03 | The 4 quality levels map to quality 0.70 / 0.60 / 0.50 / 0.40 (Maximum added 2026-11-18 after the R6 II measurement, intent §5) | ✅ `VideoCompressionRulesTests.qualityLevelsMapToEncoderQuality` (2026-11-23, 27/27 in 4 suites) |
| AC-24.04 | Resolution cap: 3840×2160 source with 1080p → 1920×1080; 1280×720 with 4K → unchanged (never enlarged); portrait keeps orientation | ✅ `VideoCompressionRulesTests.resolutionCap` (4 cases) + `VideoCompressionEncoderTests.capsLongEdge` |
| AC-24.05 | Estimate shown before running, total before → after | ✅ `VideoCompressionRulesTests.estimateOrdersByLevelAndIsBoundedBySource`, `VideoCompressionBatchTests.estimateFollowsChoices` — ⚠️ screenshot not retaken 2026-11-23 (iPhone 17 26.5 taken by another session) |
| AC-24.06 | Encode outputs HEVC, the same duration (±1 frame) and frame rate, with audio when the source has audio; AAC sound is copied, not re-encoded | ✅ `VideoCompressionEncoderTests.encodesHEVCAtCappedSize`, `copiesAACSound` |
| AC-24.07 | HDR source (HLG) → output still HLG BT.2020 10-bit | ✅ `VideoCompressionEncoderTests.keepsHLG` (sim encoder; a real iPhone HLG clip not run) |
| AC-24.08 | Output ≥ 95% of source → "Already compact", nothing saved | ✅ `VideoCompressionRulesTests.skipRule` + `VideoCompressionBatchTests.failureAndSkipDoNotStopTheBatch` |
| AC-24.09 | Not enough free space → the batch stops with the message, already-finished files are kept | ✅ `VideoCompressionRulesTests.freeSpaceRule` + `VideoCompressionBatchTests.lowSpaceStopsTheBatch` |
| AC-24.10 | Saves to Photos with the same date, location, favourite and albums | sim, demo library |
| AC-24.14 | The copy is named `<original>_compressed.mp4`, never with the suffix twice | ✅ `VideoCompressionRulesTests.outputFilenameAddsSuffixOnce`, `outputFilenameNeedsAName` + sim library (iPhone 17 26.5 holds `*_compressed.mp4` copies from every demo run) |
| AC-24.11 | Progress per file + overall; Stop works; a failing file does not stop the batch | ✅ `VideoCompressionBatchTests.failureAndSkipDoNotStopTheBatch`, `stopEndsTheRun` + iPad 26.5 frame `row14/ipad-frames/i0-running.png` (*Compressing 2 of 3* · 56% · per-file 65%) |
| AC-24.12 | Summary with space saved; Delete Originals goes to Recently Deleted | ✅ `VideoCompressionBatchTests.deleteOriginalsOnlyForSavedCopies` + iPad 26.5 frames `i3`/`i5` (*Saved 32.1 MB*, *Delete Originals*, then *Originals moved to Recently Deleted*); the Delete Originals button's own PhotoKit tap not run (Compare's single delete was) |
| AC-24.13 | Screen present on iPhone, iPad, Duo inner, Duo cover, Mac, matching each device's board | screenshots of every device, 2 review rounds |
| AC-24.15 | Summary has `Compare Before and After`; a compressed row opens Compare on that file; skipped/failed rows do not | ui-drive `video-compare-iphone.json` / `video-compare-wide.json` (iPhone, iPad, Duo inner) + Mac demo `videoCompressDone`; `VideoCompareTests.pairsAreTheSavedFilesOnly` |
| AC-24.16 | Compare shows A = original and B = copy with size, codec and −NN% labels; stacked < 700pt, side by side ≥ 700pt | screenshots iPhone, iPad, Duo inner, Mac vs `*_VideoCompare`; `VideoCompareTests.labels` — ⚠️ Duo cover blocked-ask (`duo_pose` needs the user's OK); Duo inner re-shoot 2026-11-23 not run (Duo 27.1 taken by the Movik session) |
| AC-24.17 | One transport: seek puts both on the same frame (paused: same presentation time ±1 frame); play keeps them within one frame | ✅ `VideoCompareTests.resyncRule` + `VideoComparePlaybackTests` on real players (H.264 original vs its HEVC copy): `playingStaysWithinOneFrame` (worst drift 0.14 ms over 106 samples, limit 33 ms), `driftIsPulledBackWhilePlaying` (B knocked 0.5 s off is back within a frame), `pausedSeekAndStepLandBothOnOneFrame` |
| AC-24.18 | Pinch/double-tap zoom and pan apply to both panes at the same spot, playing or paused; badge shows N× | `VideoCompareTests.zoomKeepsThePointAndTheEdges` + screenshots 3× iPhone/iPad, 2.5× Mac — ⚠️ Duo zoom not shot (doubleTap by point misses there; 2026-11-23 run by label not done: Duo 27.1 taken by the Movik session) |
| AC-24.19 | Holding a pane shows the other video's frame at the same zoom | screenshot |
| AC-24.20 | `Delete Original` removes only this pair's original via PhotoKit confirmation, steps to the next pair, closes when none left; summary reflects it | ✅ `VideoCompareTests.deleteOriginalStepsThenEmpties`, `deleteOriginalsSkipsAlreadyDeleted`, `summaryRowCountsTheDeletion` + `row14-compare-delete-ipad.json` on iPad 13 26.5 with the demo flag (sim test clips only, restored after): PhotoKit *Allow “ShotDex” to delete this video?* → Delete, `Video 1 of 2` → `Video 1 of 1`; second run, last pair → Compare closes, summary *Originals moved to Recently Deleted* and the row `35.3 MB → 11.2 MB · −68% · Original in Recently Deleted` (`build/intents-loop/row14/ipad-frames/`). Fixed 2026-11-23: the row lost its name (`Video`) and said nothing once its original was deleted. Row 15b: every `*_VideoCompressDone` board draws that row (IMG_4040, not a Compare target, no chevron; Mac line with tooltip) |
| AC-24.21 | `‹ Video N of M ›` steps only through compressed files | `VideoCompareTests.steppingDoesNotWrap`, `unknownStartOpensTheFirstPair` + screenshot `4-next` |
| AC-24.22 | Keys Space / ←→ / ⌘←⌘→ / ⌘⌫ / Esc work on iPad and Mac | iPad: `video-compare-keys.json` (iPad 13 26.5, element dump per key): Space → Pause / frame 52, Space → paused, → → frame 62→64, ← → 63, ⌘→ Video 2 of 2, ⌘← Video 1 of 2 ✅. Mac: `-ShotDexSection videoCompare -ShotDexCompareKeys` (events through `NSApp.sendEvent`, log `compareKeys`): Space, ←→, ⌘←⌘→, ⌘⌫ (4 → 3 pairs), Esc (page closes) ✅. ⚠️ Esc and ⌘⌫ on iPad unproven (2026-11-23: no Simulator.app or idb on this Mac to send a real HID key — needs a real iPad with a keyboard): on the 26.5 simulators the driver's Escape and Delete never reach the app (no `pressesBegan`; ⌘ arrives, the key does not), so only the code path is shared with the proven keys; the Delete Original button's PhotoKit confirmation is shown (`k7-delete-confirm`) |
