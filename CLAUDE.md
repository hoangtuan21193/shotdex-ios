# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

ShotDex — native iOS app (SwiftUI, Swift Concurrency) for photographers: browse photo library, filter by camera/lens/exposure metadata, view gear-usage statistics. Full product spec lives in `docs/` (split from the old `spec.md` on 2026-09-21): `docs/README.md` is the index, `docs/PROCESS.md` is the development process. Only third-party dependency: GRDB.swift (SPM). Min deployment target iOS 17; iOS 26 gets native Liquid Glass UI via `#available` branches.

## Commands

```bash
# Build (simulator)
xcodebuild -project ShotDex.xcodeproj -scheme ShotDex \
  -destination 'platform=iOS Simulator,name=iPhone 17' build

# All tests
xcodebuild -project ShotDex.xcodeproj -scheme ShotDex \
  -destination 'platform=iOS Simulator,name=iPhone 17' test

# Single test class / method
xcodebuild ... test -only-testing:ShotDexTests/DatabaseTests
xcodebuild ... test -only-testing:ShotDexTests/DatabaseTests/testSomething

# Mac unit tests (ShotDexMacTests, hosted by a bare ShotDexMac app — never the real library)
xcodebuild -project ShotDex.xcodeproj -scheme ShotDexMacTests -destination 'platform=macOS,arch=arm64' test
```

Run in simulator: build, then `xcrun simctl install <udid> <path/to/ShotDex.app>` + `xcrun simctl launch <udid> com.hoangtuan.shotdex`. Grant photo permission for testing: `xcrun simctl privacy <udid> grant photos com.hoangtuan.shotdex` (app may still prompt; permission dialog needs a UI tap).

```bash
# Drive the UI on a simulator and collect screenshots + a measured element dump
Tools/ui-drive <udid> ShotDexUITests/scripts/<script>.json [out-dir]
```

```bash
# Screenshot a booted simulator, naming the display (required on the Duo)
Tools/sim-shot <udid> out.png [inner|cover]
```

It captures with the display's **mask applied** (rounded corners drawn
black), because that is the shape the user looks at: `simctl` otherwise
hands over the raw rectangular framebuffer, and a control tucked into a top
corner looks correctly placed in the screenshot while the device cuts it
off. The Duo's corner curve measures about 37pt, so anything within ~40pt
of a top corner needs checking on a masked frame. `SIM_SHOT_MASK=ignored`
gets the rectangle back.

`Tools/sim-shot` exists because nothing else gets a frame off a dual-screen
device. Inside a UI test, `XCUIScreen.main.screenshot()` and
`app.screenshot()` both capture the display the system calls main — on an
iPhone Duo that is the one switched off — so every frame is black; and a
plain `xcrun simctl io <udid> screenshot` picks a default display that is
not always the one the app is on. Naming the display works, but the display
UUIDs are regenerated on every boot, so `sim-shot` resolves them per call.
It is also the way to photograph a `Tools/ui-drive` run: end the script with
a long `wait` and burst `sim-shot` against the device while it holds.
**Needed on the iPad too, after an `orientation` step**: the driver's own
`screenshot` then comes back as the portrait scene letterboxed into a
landscape frame — the app is laid out correctly, the capture is not. Replace
each `screenshot` with a 12s `wait` and burst `sim-shot` from the host.

**Do not drive the Duo with the iOS-simulator MCP tool** — its `attach`
reports 466×678 (the *cover*), so its taps land on a screen that is off.
Use `Tools/ui-drive`, whose taps go to the right scene.

`Tools/ui-drive` runs the `ShotDexUIDriver` scheme, whose only target is
`ShotDexUITests/UIDriverTests` — a driver that replays a JSON list of steps
(`tap` by accessibility label or normalized point, `swipe` by label **or by
point** — `x`/`y` with `direction` and `distance` — `typeText`, `longPress`,
`scrollTo`, `wait`, `screenshot`, `dump`). Use the point form to scroll a
panel whose middle is a control: `XCUIElement.swipeUp()` drags from the
element's centre, so swiping the Color panel by label grades the project on
its colour wheel instead of scrolling it. It is **not** in the
`ShotDex` scheme, so `xcodebuild … -scheme ShotDex test` still runs the unit
tests and nothing else. Each `dump` writes every on-screen element with its
label, identifier and frame in points, which is how a layout finding gets a
number instead of an adjective. A run takes three to six minutes, so script
the whole route to a screen in one go. Artifacts come back through the result
bundle because the test itself runs inside the simulator.

```bash
# Render Design-canvas artboards to 1x PNG + element frames, and diff a board against a ui-drive dump
Tools/design-board render docs/design/ipad/project/IP1_Edit.dc.html -o build/design/render   # --dark for the dark tweak
Tools/design-board compare build/design/render/IP1_Edit.json <ui-drive-out>/IP1_Edit.json
```

**Design canvases — one per device, kept in git** (the design artifact code must match — CLAUDE global rule).
`docs/design/<iphone|ipad|duo|mac>/project/` holds every board (`.dc.html`) and the canvas index; it is the
source of truth, the artifact is the view people comment on. Index, links and working rules:
[`docs/design/README.md`](docs/design/README.md). iPhone <https://claude.ai/artifact/QUTRUQGqpZLLWe4VNg2REY>
(app `PH_*`, entry `Main` = Library · editor `PH01…PH37` · Video Studio `P*`/`*_P_*`) · iPad
<https://claude.ai/artifact/WSuCW14jrZWQFiJKJtwx6j> (app `IP_*`, `Main` = Library · editor `IP*`/`IPP*` · Video
Studio `IL*`/`IP1…`/`*_IL_*`/`*_IP_*`) · Duo <https://claude.ai/artifact/N91F3p5AZWgSQiMWVtZYrL> (inner `DI*`/`DIP*`,
cover `DC*`, `Main` = Library inner) · Mac <https://claude.ai/artifact/HEj8sG21jAEWd7Mgvuyxgj> (`Main` = Library
window, `MAC_*`; brief `docs/design/mac/MAC_STYLE.md`; intent `docs/_intents/2026-10-04-macos-app.md`). Light/dark
via each board's `dark` tweak. Edit boards in the repo, publish to the matching canvas, commit; before editing,
read the files back from the canvas — the user may have edited or commented there. The three older canvases
(App Screens, Photo Editor, Video Studio) were merged into these on 2026-10-04.

## Architecture

Layered, composition root at `ShotDex/App/AppDependencies.swift` — built once in `ShotDexApp`, injected via SwiftUI environment (`@Observable` + `.environment`). No singletons except `AppDatabase.makeShared()`.

**Targets.** `ShotDexKit` (framework) holds the render core — the edit recipe models, `PhotoRenderService` and its extensions, and the pure editing math (film looks, tone curve, colour, text/shape overlay layout, brush rasterizer). The app, the tests, the widget and the share extension all link it; nothing in it imports SwiftUI or GRDB. Everything else stays in the app target. Adding a type to the kit means marking it and its members `public` — that is the cost of the boundary, and the reason the kit is the renderer and not the whole editor.

**Data flow:** PhotoKit assets → `IndexPipeline` (actor, batches of 200) reads EXIF via `ExifReader` (ImageIO, no image decode) → `MetadataComposer` normalizes (camera/lens names, sensor lookup) → GRDB SQLite rows → the store/query types serve UI queries.

- `ShotDex/Data/Database/` — `AppDatabase` (GRDB setup/migrations) plus: `MetadataStore` (index writes, cursor persistence), `LibraryQueries` (filtered/sorted grid queries — whole library as slim `LibraryGridItem` rows, full rows by id on demand), `StatisticsQueries` (SQL aggregates for statistics; GROUP BY/histograms done in SQL, not Swift — this is why GRDB over SwiftData), `SmartAlbumStore`, `ChartStore`, `FilterSuggestionCache`.
- `ShotDex/Data/Sources/` — `PhotoLibraryService` (`@Observable`, PhotoKit auth + change observation + image caching), `ExifReader`, `SensorDatabaseLoader` (loads bundled `Resources/sensor_database.json` of camera→sensor-format records).
- `ShotDex/Domain/` — pure logic, all unit-tested: normalizers (`CameraNormalizer`, `LensNormalizer`), `SearchParser` (query DSL: "Canon R6 85mm ISO 3200"), `EquivalentFocalLength`/`SensorLookup` (full-frame equivalence), `IndexPipeline` (supports cancel, resume via persisted cursor, incremental diff by modificationDate).
- `ShotDex/Features/` — one folder per screen; each has a `*Model` (`@Observable`, owns query state) + views. `LibraryModel` is owned by `RootTabView` (not `LibraryScreen`) so the search tab/sheet shares its state.
- `ShotDex/App/` — `RootTabView` (root; native `TabView` with `Tab(role: .search)` on iOS 26, custom `LiquidGlassTabBar` ZStack pre-26), `AppNavigation` (cross-tab state, e.g. Statistics drill-down → Library filter via `pendingLibraryFilter`).

**Naming.** The codebase was migrated from Flutter, so no Flutter/Material vocabulary: no `Scaffold`, `Widget`, `Drawer`, `Chip`, `Surface`, `Route`, and no `*Controller` for an `@Observable` state holder (that means `UIViewController` on iOS — use `*Model`). Data-layer types are `*Store` when they read *and* write and `*Queries` when read-only — not `DAO` or `Repository`. Otherwise follow the Swift API Design Guidelines: Bools read as assertions (`showsISO`, not `showISO`), `has*` not `did*` for latch flags, no `set*` methods shadowing a property, no abbreviations.

**iOS 26 vs earlier:** every screen that padded content for the old floating chrome wraps those spacers in `if #unavailable(iOS 26.0)`. When touching tab/search/toolbar UI, keep both paths working.

**Tests** (`ShotDexTests/`) cover Domain + Database layers only (in-memory GRDB via `AppDatabase.makeEmpty()` / `AppDependencies.preview()`). No UI tests. The schemes' Test action caps Swift Testing at 4 tests at once (`SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH`, checked by `TestParallelismTests`): `PKDrawing.image` and ImageIO HEIC encode/decode block their thread until a concurrency-pool thread is free to run their own work, so a suite that fills the pool with them hangs forever. Keep the cap below the CPU count, and run blocking framework work that a test fans out itself on its own thread (`OwnThread.swift`).

## Working rules

- **UI work: read `DESIGN.md` first.** It is the single source of truth for ShotDex's design language (tokens, colors, corner radii, components). Before adding or editing any screen, read it and reuse what's there — do not invent new tokens, colors, radii, or components that already exist. When a rule in `DESIGN.md` conflicts with current code, the current code is tech debt (follow `DESIGN.md`).
- **UI is composed, not drawn**: build screens from `ShotDex/Core/Components` and colour them from `@Environment(\.theme)` roles (tier D: `theme.tools`, fonts/motion `EditorTheme`) — catalog and rules in `DESIGN.md` §2b. A missing piece goes into `Core/Components` (or a role into every theme), not copied into the feature; `Tools/design-lint` blocks new literal colours, radii, `Divider`s and accent strokes in files you edit (ratchet, `allow` for one site — hooks bullet below); rows, badges and rings it cannot see, so reach for `ThemeRow` / `StatusBadge` / `.selectionRing` yourself.
- Unclear or ambiguous request: ask back to confirm scope before acting. Never decide alone on unstated requirement.
- **ShotDex is unreleased — no backward compatibility for saved edits** (decided 2026-09-23). Changing the meaning of a `PhotoEditRecipe` / `PhotoAdjustments` key, reordering the render pipeline, or renaming an enum's raw value needs **no** migration of old values, **no** version flag, and **no** "old photos will render differently" release note — and do not ask the user about it. Two things still hold because they are robustness, not compatibility: decode stays lossy (`LossyArray` in `ShotDexKit/Models/LossyDecoding.swift` — one unreadable element must not take the whole recipe or all of My Looks with it), and user-typed data stays out of `photo_metadata` (the indexer rewrites those rows in the running app, released or not). Revisit this rule the day the app ships.
- **Always build after code changes** (`xcodebuild ... build`, quiet output: pipe through `grep -E "error:|warning: unused|BUILD"` or `xcbeautify -q` if available) and fix every error before reporting done. Never hand an unbuilt change to the user.
- **UI change: build, run in the simulator, screenshot, and inspect before reporting done.** Any change that touches a view, layout, tab/toolbar chrome, sheet, or overlay must be verified visually, not just compiled: install and launch the build on a booted simulator (iOS Simulator tools or `xcrun simctl`), navigate to every screen and state the change affects (both iOS 26 and pre-26 paths when the code branches on `#available`), and take a screenshot of each. Look at every screenshot for anything wrong — overlapping or clipped buttons, controls hidden behind tab/nav bars, misaligned or truncated text, wrong colors or spacing versus `DESIGN.md`, blank or half-rendered content, layout that differs from what the code intended. If a screenshot shows a problem, fix it in the same turn and re-screenshot until it is clean; never report a UI change done with a known visual defect, and never describe a screenshot you did not take. Mention in the final message which screens were checked.
- **Development process: `docs/PROCESS.md`** — the AI-native SDLC playbook (<https://claude.com/blog/the-ai-native-sdlc-playbook>) applied to this repo, in its six stages: **Plan → Design → Build → Test → Deploy → Maintain**. New feature or behaviour change: `/intent` (why, into `docs/_intents/`) → `/spec` (`FS-*` doc with acceptance criteria) → `/plan` (plan mode, AC↔code reconciliation) → implement one AC per commit → `/verify` → review against `REVIEW.md`. A feature is not done until `/verify` can point at proof for every acceptance criterion. **"Start now" / "bắt đầu luôn" does not skip the loop**: for a new feature, the first reply offers `/intent` (or names the shortcut in `docs/PROCESS.md` §4 that applies) — clarifying questions alone, followed by "then I will code", is the failure this rule exists for. **But once the spec and the design both exist** (an `FS-*` with acceptance criteria *and* the boards on the device canvases), skip `/plan` and do not ask whether to start it: code straight away, one AC per commit, then `/verify` (user 2026-11-13). A loop that reaches such a row keeps going on its own.
- **Agent configuration is software too**: `CLAUDE.md`, `.claude/skills/**`, `.claude/agents/**` and the hooks are regression-tested by `Tools/evals` (local, uses `claude -p`). Touch any of them → run it. A mistake repeated a second time becomes a `CLAUDE.md` entry; an incident becomes a permanent eval in `evals/`.
- **Hooks are the approval gates** (`.claude/settings.json` + `.claude/hooks/`): pushing past the gate is blocked, archive/upload needs `RELEASE_APPROVAL`, and `SHOTDEX_FREEZE_TESTS=1` freezes test files while fixing a bug (write the failing test first). A Stop hook (`build-check.py`, fed by `mark-dirty.py`) rebuilds after any session that touched source and blocks stopping while the Xcode Issue navigator shows **any error or warning, project-wide** — it reads the per-file `.dia` diagnostics so warnings from files the incremental build skipped still count. It also runs `Tools/design-lint` over `ShotDex/` (DESIGN.md rules: system/literal colours, numeric radii, `Divider`, fixed fonts, hand-built fills…) and blocks on a **new** violation — a per-file count over `docs/design/lint-baseline.txt` — in a file this session edited (any file, if it edited through Bash); other agents' violations are a note. Fix it with the theme or a `Core/Components` piece, or mark the one site `// design-lint: allow <rule> — reason`; never raise the baseline (only a moved file may be re-baselined, `Tools/design-lint --update-baseline`). When counts drop the hook writes the smaller baseline itself: commit it with the change. `SHOTDEX_DESIGN_LINT=0` turns off just the lint. Fix them, or tell the user why one should stay; it lets go after 3 rounds. `SHOTDEX_BUILD_HOOK=0` turns it off.
- Code change alters behaviour/architecture described in the design docs: update the matching `docs/**/FS-*` or `docs/**/BD-*` in the same turn. `spec.md` is now only a redirect stub — never write content back into it.
- **Gate is manual only** (user 2026-11-04): `Tools/gate` (build + full unit test, logs one sample to `build/metrics/gate.jsonl`) runs only when the user says so — no pre-push hook, not at `/verify`, not at the end of a loop. A full run takes hours on this machine. `Tools/bands-check` reads those samples against `bands.yaml` and turns a 3σ breach into a fresh `intent.md` — that is the Maintain loop closing.
- **`/review-sweep` runs the agents for you** (`.claude/skills/review-sweep/`): scopes an area, fans the right agents out in parallel, merges their findings into `REVIEW_QUEUE.md` (deduped, ranked, with anything the `docs/` design docs already answer closed off), then works down the queue — build, test and screenshot behind each fix, one commit per item. Say "review the whole app", "review the editor", or "continue" to resume a half-finished queue.
- **Workflow skills** (`.claude/skills/`) — use these instead of retyping the commands:
  - `/intent <slug>` — stage 1 (Plan): capture the problem and the why into `docs/_intents/`; no spec, no code.
  - `/spec <FS-xx>` — stage 2 (Design): write or update the `FS-*` doc **with acceptance criteria**, flagging every policy conflict; no code.
  - `/plan <FS-xx>` — stage 3 (Build): plan mode — reconcile each acceptance criterion against the code (already met / diverges / missing, with file:line), write `docs/_plans/`, stop for approval.
  - `/verify <FS-xx>` — stage 4 (Test): run the tests behind each acceptance criterion, screenshot every state, report which criteria are still unproven.
  - `/build [scheme] [device]` — quiet simulator build into `build/sim`; the step every code change ends with.
  - `/test [Class[/method]]` — unit tests with only failures and the verdict printed; a filter that matches zero tests is not a pass.
  - `/sim [device]` — install, grant photos, launch, first screenshot; plus the blind-tap and transient-UI rules.
  - `/screens <feature>` — the "UI change: build, run, screenshot, inspect" rule as a checklist: every state, both `#available` paths, every device class, named files, inspected.
  - `/ui-drive <script>` — write and run a `Tools/ui-drive` JSON route; screenshots plus measured element dumps.
  - `/release-check` — versions, privacy manifest, usage strings, entitlements, localization completeness, archive.
  - `/spec-sync [range|path|all]` — code vs `docs/`/`DESIGN.md` drift, with replacement text, applied.
  - `/new-screen <Name> [tier]` — scaffold `Features/<Name>/` the way the codebase expects.
- **Review agents live in `.claude/agents/`** — run the one that matches the work and act on its findings rather than re-deriving them:
  - `hig-components` — standard-iOS surfaces against Apple's HIG *Components* pages (fetches the page, never quotes from memory). Toolbars, menus, sheets, alerts, pickers, lists. Tier D is exempt except for target sizes, clipped text, accessibility labels, unconfirmed destructive actions and controls that misstate their state.
  - `design-parity` — **the app against its Design canvas, board by board**: drives the sim to the state a board draws, `Tools/design-board compare` on the dump (missing / extra / off > 2pt), then eyes on both PNGs. Reports only; the caller fixes and re-runs it until every board passes. Run after any UI change that has an artboard.
  - `device-layout` — **looks at the screen on each device it ships to** (iPhone, iPad, Duo inner and cover): builds, installs, screenshots, measures the controls it thinks are wrong. The one that catches chrome left at phone size on a 13" display. (Absorbed the old `ipad-expert`, which reviewed the same ground from source only.)
  - `component-consistency` — one concept, two implementations: an Add button that is a `+` here and a word there, two spinners, four corner radii. Sweeps every call site rather than sampling.
  - `copy-consistency` — user-visible strings: one action under two names, errors with no next step, jargon (`asset`, `recipe`) leaking on screen, title vs sentence case.
  - `a11y-voiceover` — VoiceOver and Dynamic Type: labels on icon-only controls, actions swallowed by `.combine`, custom-drawn tools with no elements, text that clips at accessibility sizes.
  - `perf-profiler` — cost per frame and per photo at 55k: per-cell queries, quadratic sweeps, unbounded caches, reload storms, oversized image requests.
  - `photokit-guard` — PhotoKit's traps and this app's history with them: Optimize Storage proxies, change-token storms, hidden/recently-deleted being unreadable, resource writes, `.limited` access.
  - `data-migration` — GRDB schema and stores, and the rule that keeps user data alive: the indexer rewrites whole `photo_metadata` rows, so anything the *user* typed needs its own table.
  - `ux-reviewer` — the flow: silent no-ops, recoverability, where the user is left after a bulk action, long-running work, empty states, naming drift.
  - `design-reviewer` — `DESIGN.md` compliance: invented constants, tier confusion, glass entry points, accent use, geometry tokens.
  - **Platform feel, one agent per screen size** — how it feels in the hand, not what it looks like: gestures and what they fight with, push-vs-sheet and where Back lands, motion, haptics, perceived latency, hierarchy, first run. All three read `.claude/reference/ios-ux-doctrine.md` for the shared half and cite the HIG **Foundations/Patterns** pages, where `hig-components` cites Components. `device-layout` measures sizes; these judge the feel at that size.
    - `iphone-ux-review` — compact, 402×874, one hand: thumb reach, the 246pt panel's height budget, the island and the corners, which screen edge owns which axis.
    - `ipad-ux-review` — regular, 1376×1032 and 1032×1376: nobody reaches the middle, width is spare and height is not, pointer/keyboard/right-click as first-class, sheets at 1000pt.
    - `duo-ux-review` — inner 951×669 (regular width, **shortest screen we ship** — it passes every wide-layout gate and then has 669pt) and cover 466×678 behind an 84pt rail, plus the fold itself: what state survives opening and closing.
  - `challenger` — argues against a change: why this way, what it costs in screen space, what it breaks, what a photographer actually gets, and whether it is overthinking. Run it on anything that sounds obviously right.
  - `prior-art` — the fix side: given a finding, says how Photos, Lightroom, Halide, Darkroom, CapCut or Procreate solved the same thing and proposes the change with numbers, the tier it lands in and what it costs.
  - `video-nle-survey` — how the video editors people use (CapCut, LumaFusion, Final Cut for iPad, iMovie, Resolve) lay out a **tablet and a dual-screen device**, turned into a layout and interaction spec in points for one ShotDex screen. Use it when a timeline-shaped surface needs designing for iPad, Split View or the Duo; use `prior-art` when a single control needs a number.
  - `lightroom-parity` — what Lightroom does today that ShotDex should do next, with feasibility on iOS and where the work would live.
  - `swift-concurrency` — the Swift 6 checker the project does not have on: actor isolation, `@MainActor` leaks, Sendable holes, missing cancellation, tasks that outlive their owner. Any `actor`, `Task {}` or PhotoKit callback.
  - `memory-leak` — what stays alive and how big: strong `self` in stored closures, observers never removed, unbounded caches, full-res decodes, the ~120MB extension ceiling.
  - `ipad-multitasking` — everything `device-layout` does not: Split View widths, Stage Manager resize, multiple scenes, keyboard shortcuts and focus, pointer hover, Pencil, drag and drop.
  - `ios26-parity` — both sides of every `#available(iOS 26)` do the same thing; diffs the action set by element dump on 26.5 vs 18.6.
  - `test-coverage` — Domain/Database/kit code with no test, tests that assert nothing; writes the missing cases in house style.
  - `extension-boundary` — kit purity (no SwiftUI/GRDB), `public` surface the extensions need, app-only types reached from an extension, render paths that fit the extension memory ceiling.
  - `localization` — literals bypassing the String Catalog, plurals by concatenation, hand-formatted units and dates, fixed widths that break in German, RTL hardcodes.
  - `privacy-manifest` — `PrivacyInfo.xcprivacy` per shipping target, required-reason API codes matched to actual use, usage strings, GRDB's manifest in the product.
  - `crash-triage` — `.ips`/xcresult/log to `File.swift:NN`, classified (trap, isolation, jetsam, watchdog, PhotoKit, GRDB), handed to the owning agent.
