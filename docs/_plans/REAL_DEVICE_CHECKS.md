# Real-device and by-hand checks (INTENTS_LOOP row 30, 2026-11-26)

Everything the all-intents loop could not prove on a simulator. Grouped by what is needed, so one sitting
with one device clears one block. Row numbers point at `INTENTS_LOOP.md`, AC numbers at the FS named.

## A. An iOS 18.6 runtime (pre-26 path of every `#available(iOS 26)` branch)

No 18.6 runtime is installed and the loop may not download one (7–10 GB, user rule). Blocked:
FS-12 07 AC-10 (rows 20c/20c2) · FS-02 §8 AC-10 (row 8) · FS-01 AC-22 (rows 9/9b) · FS-06.12 / 19.07 18.6 shots
(rows 10, 11) · FS-25 Event Albums (row 15) · FS-21 AC-27/27b/28 iPad 18.6 (rows 22b2, 22c, 22c3) · row 7.
**To unblock:** say "add the 18.6 runtime" (one `xcrun simctl runtime add`), then one loop pass re-runs them.

## B. iPhone Duo simulator by hand (fold, cover, orientation)

simctl cannot fold the Duo and the loop may not use `duo_pose` / export the app-resizability skill without your OK.
- **Reset first:** the Duo inner has rendered portrait (iPad dock layout) since 2026-11-25; ui-drive orientation steps
  do not restore it. Reboot or re-open it by hand.
- Then re-shoot on a masked frame: DI4_Music ✕ at 899–931 × 18–50 (row 20d3) and the Look/Export ✕ (row 20d4).
- Fold to the cover: FS-12 Video Studio cover DC1–DC4, DC2_Collapsed, MP_DC_Media, ES_DC, F6_DC_*, DC_Export (row 20e);
  editor cover DC1–DC12 AC-43…49 (rows 18, 19b, 19b2); Smart Album editor AC-257 (row 11b); Event Albums (row 15);
  row 14 AC-16; fold/unfold mid-tool state survives (rows 19b, 20b).

## C. A real iPhone / iPad (iOS 26.x or 27.x)

- **Video Studio (FS-12):** preview of any composition on a real iOS 27 device — **ship blocker
  until checked**: the iOS 27.0 (iPhone 17) and 27.1 (Duo) simulators, measured 2026-12-08, refuse any
  AVVideoComposition on a playback target (-11800 / -12784), iOS 26.5 plays; run
  `-only-testing:ShotDexTests/VideoOutputProbeTests` on the device (known issue on 27 sims only, must pass on device) · 04 AC-11 offline iCloud clip · 05 AC-3/8/10
  trim haptics and system drag cancel · 05 AC-11 / 17 AC-13 iCloud clip of unknown length · 09 AC-10 Media in airplane
  mode · 09 AC-11 Recents on 55k library < 60 MB · 10 AC-12 bitrate 10 Mbps ±15 % at 1080p30 · 10 AC-13 Blur background
  30 fps · 10b AC-4 4K60 HEVC memory · 10b AC-14 H.264 2160×3840 refused by the device encoder · 17 AC-8 36pt drag =
  3 frames + haptic count · 17 AC-14 VoiceOver swipe on an edge handle · VoiceOver burst = one undo, "Normal speed" and
  Mute readouts (row 20d3) · P5 music on the timeline (needs Files/licensed audio).
- **Hardware keyboard:** FS-12 17b AC-9/10/11/18 (Esc, ⌘⌫, held keys), 17b AC-15 F6_DI_Keyboard on the Duo;
  FS-02 AC-16 Esc; FS-21 22f4 list keys; FS-21 AC-15 ⌘-hold shortcut list picture.
- **iPad trackpad / Stage Manager (FS-21, row 22d2):** AC-16 right-click a tile; AC-17/18/19 drag a tile and a
  3-photo selection onto a Photos album and a ShotDex album row (row lights, count grows, smart album/Statistics never
  light); AC-22 Stage Manager ~1200 → 650 on Statistics keeps tab and scroll; AC-23/24 rotate a 5-photo selection with
  the inspector open; AC-25 portrait laid-over sidebar scrim.
- **Photos writes and printing (row 22e):** Rotate on a Photos photo (modify prompt once per photo); Print… to a printer.
- **Permissions:** FS-06.12 AC-1 and limited-library shots where the permission sheet needs a hand tap (rows 10, 11).
- **External display (FS-26, row 28d)** — `simctl` cannot attach a display (Xcode 27.1); Simulator.app › I/O ›
  External Displays by hand, or an iPad + USB-C/HDMI monitor and an Apple TV: AC-1 photo 3240×2160 centred on a 4K
  panel, black, no chrome (iPad button/pill come with row 28e) · AC-11 Blank, unplug, re-plug ≤ 2 s → still black ·
  AC-12 Stage Manager **Extend**, drag the window to a 2560×1440 display → no projection, FS-21 layout · AC-13 Home →
  display mirrors the Home Screen; back → same photo ≤ 1 s · AC-15/21 on the real screen: grid keeps X, Hidden black,
  leave Hidden → X, force-quit + relaunch → black · Mirror spike: launch with `-ShotDexExternalMirrorSpike` (external
  window created but never shown) and note whether the display **mirrors the iPad** or stays black — mirrors → FS-26
  §3 may offer "Mirror iPad"; black → the "no Mirror item" decision stands. Also: overscan on a TV (photo edge inside the picture? fit uses the scene's safe area, decode uses `nativeBounds`), and the main window still launches with the app delegate under Stage Manager.
- **External display, Viewer (FS-26, row 28e)** — same set-up (a 4K monitor by cable, an Apple TV 1080p by AirPlay):
  AC-2 swipe to the next local photo → the screen changes ≤ 300 ms, sharp; flick 5 photos fast → only the one paging
  stops on reaches the screen (≈ 0.4 s after it stops) · AC-3 Match iPad Zoom: pinch 3× into the top-left, pan right,
  turn the item off (whole photo while the iPad stays 3×) and on (same region); after ~0.3 s still the region turns
  sharp (cropped decode) — check the crop is the **right band** on a photo with EXIF orientation 6/8 (portrait shot on a
  phone) and on a RAW, where PhotoKit's `normalizedCropRect` origin/orientation is unproven (the sim's photos are all
  orientation 1, where it matched) · AC-4 Show Info on a Sony/Fuji file: `camera · lens · 1/250 s · f/2.8 · ISO 400`
  bottom-left, caption under it; a photo without EXIF → file name · AC-5 key `B` on a hardware keyboard → black at the
  next frame, pill `External Display Blank`, `B` again → photo; press it **once** and check it does not toggle twice
  (it is bound on the hidden key button and on the menu item) · AC-14 an iCloud-only photo: the preview shows within
  ~250 ms, then the sharp final; airplane mode → the preview stays (not the previous photo, not black when a preview
  came), and comes back sharp after the network returns and the library changes · AC-18 the same on an Apple TV
  1920×1080 · HDR: an HDR (gain-map) HEIC on an HDR TV/monitor (`potentialEDRHeadroom > 1`) is brighter than SDR, and
  SDR on an SDR panel · 0.3 s crossfade between photos, cut with Reduce Motion on · a folder/drive photo (T7 Archive)
  and a photo kept on This iPad project like a library photo; a server-only photo does not.
- **External display, iPhone / Duo + Viewer video (FS-26, row 28f)** — an iPhone 17 (USB-C → HDMI 1920×1080) and,
  when one exists, a real Duo; plus the iPad set-up above for video: AC-16 open a photo, ⋯ › External Display → the
  submenu has Show Info, Match iPhone Zoom ✓, Start Slideshow, Blank Display, `1920 × 1080` under the row's name; the
  screen shows the photo fitted (as AC-1 at 1080p); turn Match iPhone Zoom off on the phone → off on the iPad build too
  (one setting) · pill `On External Display` under Close, `External Display Blank` after Blank Display · **video**:
  open a clip → it plays on the TV, the phone shows its still with the controls; play/pause/scrub/±10 s on the phone
  move the TV within a frame; sound follows the system route (TV over HDMI, AirPods if connected); pill reads
  `Playing on External Display` and VoiceOver says it once · check the phone's own layer is not starved when a second
  `AVPlayerLayer` is attached (spinner never stuck, no "taking too long" after 15 s) — the sim's PiP shows both
  layers draw, a device may differ · Blank while a clip plays → TV black, the phone plays the clip itself; Blank off →
  TV again · close the Viewer while the clip plays → TV holds the clip's last frame, paused; open a photo → it replaces
  it · open Hidden while a clip was last shown → black; leave → the clip's still (not the moving clip) · unplug during
  playback → the phone plays on, re-plug → the TV picks the clip up again on the same player · a keyboard on the phone
  (or iPad cover viewer): `B` blanks/unblanks once per press.
- **External display, Editor + Compare (FS-26, row 28g)** — iPad M-series + 4K monitor by cable, Magic Keyboard:
  **AC-6** open a 24 MP photo in the Viewer (on the TV), Edit → the TV keeps the photo, then shows the edit; drag
  Exposure to +1.0 → the TV follows **≥ 15 frames/s** while the finger moves (Instruments › Animation Hitches or a
  slow-motion phone video of the TV) and the iPad's own preview does not drop frames compared with no display; lift →
  the TV is **sharp within 150 ms** (3240 px wide on 4K; signpost around `renderExternalFrame` in Instruments) · hold
  the photo (Before/After) → the TV shows the original, release → the edit · open Crop and drag a corner → the TV keeps
  the crop it had before Crop opened, never the handles/grid; Done → the new crop · a red mask overlay, a text layer
  being dragged, a drawing being made never reach the TV (layers appear baked) · Lens Blur on + a slider drag → neither
  screen stutters · memory: Xcode memory gauge while editing on 4K stays within ~66 MB more than without the display
  (one 4K frame + editor) and drops back when the display is unplugged · **AC-20** `B` → TV black at the next frame,
  VoiceOver says “External display is blank”; `B` again → the edit; the band has the same buttons as with no display;
  without a display `B` still toggles Compare (split) · **AC-10** three unsaved edits, pull the cable → the editor does
  not change, Undo steps back all three; re-plug → the TV shows the current edit · close without saving → the TV goes
  back to the unedited photo at once; Save → the TV keeps the edit, and after the Viewer comes back it shows the saved
  photo with no flash of the unedited one · **AC-7** Duplicates (or a 2-photo selection) › Compare, mark B Delete →
  TV: A left, B right, each fitted to half, `A`/`B` under each, no red frame, no chips; swap a pane on the iPad → the TV
  follows; hold a pane (flip) → the TV does not flip · Hidden › select 2 › Compare → the TV stays black.
- **External display, Slideshow + presenter view (FS-26, row 28h)** — iPad M-series + 4K TV/monitor by cable (or Apple
  TV AirPlay), Magic Keyboard; then an iPhone 17 (USB-C → HDMI) and, when available, the iPhone Duo inner display:
  **AC-8** an album of 20 photos, Viewer › External Display › Start Slideshow (5 s) → the TV shows photo 1 full screen on
  black, the iPad the presenter: `1 of 20`, Now = the TV's photo, Next = photo 2; Next → both on photo 2 **at once**
  (the decode-ahead: no soft frame, no black, no flash of the old photo) · ← → Space B Esc on the keyboard (B blanks the
  TV at the next frame; Esc ends, the TV goes back to the Viewer's photo) · hold Next down / press it fast → the TV shows
  only the photo the presses stop on · iCloud-only photos in the run: the TV never shows a preview it then keeps ·
  **AC-9** at photo 7, pull the cable → the iPad turns into the full-screen slideshow **paused on 7**, toast `External
  Display Disconnected` for ~4 s, VoiceOver reads it once, no crash; plug back in → the presenter is back, still paused,
  Blank as it was · go Home with the slideshow running → **no toast**, the slideshow is paused on return (FS-26 §6
  note; confirm the system disconnects the scene only after the app leaves the foreground — the toast waits 0.5 s) ·
  **AC-17** Instruments › Allocations / the Xcode memory gauge: a 100-photo 24 MP slideshow at 2 s on 4K, run to the end
  with and without the TV → the app grows **≤ 80 MB more** with the TV (budget: two 3840×2160 decodes ≈ 66 MB); press
  Next as fast as possible for 10 s → still ≤ 80 MB (presses are paced, no overlapping crossfades) · the presenter on
  iPhone (stacked) and Duo inner (side by side) reads at arm's length; Duo cover uses the iPhone layout left of the rail.


- **External display, Video Studio (FS-26, row 28i)** — iPad M-series + 1920×1080 monitor/TV by cable (and a 4K one),
  Magic Keyboard; then an iPhone 17 (USB-C → HDMI) and the iPhone Duo inner display (the Duo 27.1 **simulator** refuses
  every `AVVideoComposition` on a playback target, -12784, so the Duo has no sim proof at all): **AC-19** a 16:9 project
  with one text block, the block selected → the TV shows the frame 1920×1080 with the text, **no** dashed selection
  box, timeline, handles, snap lines, Play disc or `Preview unavailable`; play / pause / drag the playhead to 0:12 → the
  TV follows the iPad within a frame (watch both side by side, or film both at 240 fps); switch the project to 9:16 in
  Video Settings → a 608×1080 column centred on black; the iPad keeps its own preview throughout · audio plays once
  (from the route the system picked), not doubled · Before/After Side by Side and Split → the TV shows After only;
  hold to see the original → the clip without the look, no text · open Export and export → the TV holds the last frame
  · close the studio while projected → the TV keeps the last frame; open a photo → it replaces it; close the studio
  again, then unplug and re-plug → black (by design: the studio deleted its session files) — and check whether a
  project of **server or iCloud-downloaded** clips still shows its held frame after close (the held player's files are
  gone; reasoned, not measured) · rotate the external display mode (System Settings › Displays) with a held frame →
  black or kept, note which · **AC-20** in the studio press `B` → the TV goes black at the next frame, VoiceOver says
  `External display is blank`; `B` again → the frame is back; while typing in a text block `B` types a `b`; the command
  row and the ⌘ list show no new button (the ⌘ list gains `Blank Display` / `Show External Display`) · memory: one
  extra `AVPlayerLayer` only — Xcode memory gauge with and without the TV during 60 s of playback ≤ 20 MB apart
  (captions at 4K draw their own plate cache) · Duo inner: the same AC-19 route on the device.

- **Esc in Search Albums (FS-21 iPad Collections, row 22c9)** — iPad + Magic Keyboard (or any hardware keyboard), 13"
  landscape and 11" portrait: Collections › type `kyo` in **Search Albums** → press **Esc** → the field empties, the
  keyboard focus leaves it, every section is back; type `kyo`, Return (text kept, field put away), then Esc → the text
  clears (Clear's `.cancelAction`); with a Vietnamese Telex / Japanese keyboard, Esc while a word is still underlined
  (marked) only cancels that composition, a second Esc clears the field; Esc with a sheet open over Collections (e.g.
  `+ ▾` › New Album) answers the sheet, not the field. **Why device-only:** in the 26.5 simulator XCUI's
  `typeKey(.escape)` never reaches the app — measured with a press log on the field: ← (keyCode 80) and `x` (27)
  arrive in `pressesBegan`, Esc produces no press and no key command (`build/intents-loop/row22c9/probe-log.txt`).

## D. USB camera and SD reader (FS-20, row 24j) — Mac + iPhone/iPad

AC-19 camera row ≤ 2 s and gone on unplug · catalogue a 64 GB card · import 3 photos byte-identical · thumbnails ·
iOS contents-permission prompt + denial screen · AC-18 eject (mass storage via NSWorkspace with an ICC session open;
PTP refuses → toast) · a mass-storage card seen both ways shows one row · Mac sandbox with ImageCaptureCore (if no
camera shows: try `com.apple.security.device.usb`) · 30 s stall message with a sleeping camera.

## E. NAS with real files / real Mac

- FS-21 AC-68: keep 4 server photos as Viewing Copies on the iPad, see 4 downloading, then the kept grid (row 22i3).
- FS-19.07 (row 11): AC-109/110 need `MacAgent` split behind a protocol or a real Mac; AC-111/112 the delete gate
  (demo stays silent on Move to Trash); AC-113 window 1422 vs board 1440.

## F. Decisions only you can make (asked at the end of the loop)

- Row 22c4: touch path to Show Sidebar on screens pushed while the sidebar is hidden.
- Row 20d3: amber accent and off-scale radii on Video Studio controls vs DESIGN.md (spots listed in row 30).
- Row 28: external display — Q3/Q4/Q5 answered 2026-11-26 (row 28b); Q1 follow zoom, Q2 no photo open still open → mockups in row 30c (FS-26).
- Row 29: one-time purchase — answered 2026-11-26 (row 29b, FS-27 rewritten); 8 small follow-ups with defaults in the FS-27 intent (organizing free? Viewer rotate/trim, originals, opening server photos, drive/card/Files copies, Upload/Common Photos, iCloud shared index, App Review fallback for the automatic free week). Device/TestFlight-only: AC-11 universal purchase on Mac, AC-13 reinstall keeps the week, whether iOS and Mac share `originalPurchaseDate`.

## G. App Store, TestFlight and purchases (FS-27, rows 29c–29i)

Needs: the App Store Connect record with the macOS platform added (universal purchase, same bundle id
`com.hoangtuan.shotdex`), the `ShotDex Unlock` non-consumable ($9.99, Family Sharing off) created there, a TestFlight
build of each platform, one or two sandbox Apple Accounts (one with Ask to Buy as a child), a real iPhone, an iPad and
the Mac. AC numbers are FS-27 `01-acceptance-criteria.md`.
- **StoreKitTest sessions in Xcode** (not xcodebuild — FB22237318 on the 26.5 sim): run
  `PurchaseStoreKitSessionTests` from Xcode's test navigator once; proves the real-StoreKit half of AC-1, 3, 4, 5, 6, 7,
  9, 17, 20.
- **AC-11 universal purchase:** buy on the iPhone (TestFlight, sandbox account X) → open the Mac TestFlight build with X
  → Settings › General reads `Unlocked` without Restore; then the reverse on a second account.
- **AC-13 / §5 shared week:** fresh install day 1 on the iPhone, open the iPad and the Mac with the same account on day
  3 → all three read `Free Trial · 5 Days Left`; delete and reinstall the iPhone app → still 5 (Keychain kept) and in
  airplane mode on first open (Keychain fallback). Note whether the Mac's `AppTransaction.originalPurchaseDate` equals
  the iPhone's (universal purchase sharing the date is unproven) and whether TestFlight gives a new date per install.
- **Mac Keychain on a distribution-signed build:** first launch of the Mac TestFlight build → Settings shows a week that
  survives quit/relaunch (proves the data-protection Keychain with the App Store profile; the Debug host already passes
  `MacKeychainTrialClockTests`). No `keychain-access-groups` entitlement is expected to be needed. Also: day 1, quit
  the app with Keep Working After Quit on so the helper (`--agent`, same Keychain item) runs first after a reboot → the
  week is not reset when the app opens.
- **AC-7 offline:** bought, airplane mode, cold launch on iPhone and Mac → a paid action runs, no sheet.
- **AC-4 Ask to Buy:** child account → `Waiting for Approval`; approve while open → unlocks ≤ 2 s; approve while closed
  → unlocked at next launch.
- **AC-8 refund:** refund the sandbox purchase (App Store Connect › sandbox › or Xcode transaction manager) → next tap
  shows the sheet; iOS banner / Mac toast `ShotDex Unlock was refunded.` once; nothing deleted or hidden.
- **AC-16 Screen Time:** In-App Purchases off → buy button dimmed, `Purchases are turned off on this device.`, Restore
  works.
- **AC-21 / §4 runtime fence:** a TestFlight build (sandbox) never reads `Unlocked · Developer Build`; run
  `Tools/owner-flag-check` before every archive and archive without `-xcconfig Tools/ReleaseLocal.xcconfig`.
- **AC-24/25/26 on a real NAS:** 200-photo backup pass crossing the week end (row 29g2), Save to Photos from a server,
  a source added after the week reads `Not Syncing` then indexes after purchase.
- **App Review (§3.3 câu 8):** whether the self-starting week passes Guideline 3.1.1; fallback is a `7-Day Trial`
  $0 product.
