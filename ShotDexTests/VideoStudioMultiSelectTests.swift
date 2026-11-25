import Foundation
import ShotDexKit
import Testing
@testable import ShotDex

/// Multi-select in the Video Studio (FS-12.11): entering, the group's
/// commands, undo and ✕ — on the model, over FS-12.11 §9's sample project:
/// 3.0s photo · 6.2s video · 5.0s video · 3.0s photo · 6.8s video.
@MainActor
struct VideoStudioMultiSelectTests {
    private func sampleModel() -> VideoStudioModel {
        VideoStudioModelFixture.model(clips: VideoStudioModelFixture.mediaSampleRecipe().clips)
    }

    /// AC-1: clip 2 held half a second and let go — a group of one: the
    /// footer says "1 Clip" over its length, the row is the group's seven
    /// commands, Speed to Delete, and nothing was changed.
    @Test func holdReleaseEntersWithOneClip() {
        let model = sampleModel()
        let clip2 = model.recipe.clips[1].id
        let before = model.recipe

        model.enterClipSelection(clip2)

        #expect(model.isSelectingClips)
        #expect(model.selectedClipIDs == [clip2])
        #expect(model.inspectorTarget == .clips)
        #expect(model.selectedClipID == nil)
        #expect(model.session?.target == .clipGroup)
        #expect(model.selectionTitle == VideoItemTitle.Lines(name: "1 Clip", detail: "6.2s"))
        #expect(VideoStudioCopy.selectedCount(1) == "1 selected")
        #expect(model.selectedItemCommands == [.speed, .volume, .look, .motion, .move, .duplicate, .delete])
        #expect(model.recipe == before)
        #expect(!model.canUndo)
    }

    /// Entering a group keeps whatever was open, as ✓ does: clip 1's change
    /// stays and stays undoable.
    @Test func enteringKeepsTheOpenSession() {
        let model = sampleModel()
        let clip1 = model.recipe.clips[0].id
        let clip2 = model.recipe.clips[1].id
        model.selectClip(clip1)
        model.pushUndo()
        model.setPhotoDuration(4, for: clip1)

        model.enterClipSelection(clip2)

        #expect(model.recipe.clips[0].photoDuration == 4)
        #expect(model.canUndo)
        #expect(model.selectedClipID == nil)
        #expect(model.selectedClipIDs == [clip2])
    }

    /// The phone's group panel lifts nothing (board F1_P_MultiSelect): the
    /// frame stays at its ratio's size and the 260 panel rides over the
    /// lower lanes; on the 16:9 board the video lane (timeline 326 + 147)
    /// stays clear of the panel's top at 790 − 260 = 530.
    @Test func phoneGroupPanelLeavesTheFrameAlone() {
        let phone = VideoPhoneLayout(width: 402, height: 874, aspect: .r16x9, bandHeight: 62, bottomInset: 34)
        #expect(phone.frame.height == 226)
        #expect(phone.timelineTop + 147 + 8 <= phone.bottomRowTop - VideoStudioMetrics.groupSheetHeight)
    }

    /// AC-2: clips 3 and 4 tapped into clip 2's group — "3 selected ·
    /// 14.2s"; clip 3 tapped again leaves two. Tapping the last ones out
    /// ends the group as ✓ does: nothing selected, the tools back.
    @Test func toggleDownToZeroExitsLikeDone() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[1])
        model.toggleClip(ids[2])
        model.toggleClip(ids[3])
        #expect(model.selectedClipIDs == [ids[1], ids[2], ids[3]])
        #expect(model.groupSummary.seconds == 14.2)
        #expect(model.selectionTitle?.detail == "14.2s · 2 videos + 1 photo")

        model.toggleClip(ids[2])
        #expect(model.selectedClipIDs == [ids[1], ids[3]])

        model.toggleClip(ids[1])
        model.toggleClip(ids[3])
        #expect(!model.isSelectingClips)
        #expect(model.session == nil)
        #expect(model.inspectorTarget == .none)
    }

    /// A caption or a music bed tapped while a group is open: the group
    /// ends as ✓ ends it, then that item is selected (FS-12.11 §4).
    @Test func tappingAnotherItemKeepsAndMovesOn() {
        let model = VideoStudioModelFixture.model(
            clips: VideoStudioModelFixture.mediaSampleRecipe().clips,
            configure: { $0.overlays = VideoStudioModelFixture.mediaSampleRecipe().overlays }
        )
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[1])
        model.toggleOverlay(model.recipe.overlays[0].id)
        #expect(!model.isSelectingClips)
        #expect(model.inspectorTarget == .text)
    }

    /// The iPad's pointer: Shift-click adds the run of clips up to the one
    /// clicked, ⌘-click toggles one, and ⌘-click with no group starts one.
    @Test func pointerClicksExtendAndToggle() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.commandClickClip(ids[1])
        #expect(model.selectedClipIDs == [ids[1]])
        model.shiftClickClip(ids[3])
        #expect(model.selectedClipIDs == [ids[1], ids[2], ids[3]])
        model.commandClickClip(ids[2])
        #expect(model.selectedClipIDs == [ids[1], ids[3]])
        model.commandClickClip(ids[0])
        #expect(model.selectedClipIDs == [ids[0], ids[1], ids[3]])
    }

    /// AC-4 on the model: clips 1 and 4 selected, the row is the five
    /// commands a photo can take.
    @Test func photoOnlyGroupRowHasNoSpeedOrVolume() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[0])
        model.toggleClip(ids[3])
        #expect(model.selectedItemCommands == [.look, .motion, .move, .duplicate, .delete])
    }

    /// AC-3: the 2× chip is one step — one Undo puts both videos back to
    /// 1×, and the photo never moved.
    @Test func oneUndoRestoresBothSpeeds() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[1])
        model.toggleClip(ids[2])
        model.toggleClip(ids[3])

        model.chooseGroupSpeed(2)
        #expect(model.recipe.clips.map(\.speed) == [1, 2, 2, 1, 1])
        #expect(model.groupSpeed == 2)

        model.undo()
        #expect(model.recipe.clips.map(\.speed) == [1, 1, 1, 1, 1])
        #expect(!model.canUndo)
        #expect(model.isSelectingClips)
    }

    /// A Speed slider drag across the group is one step too.
    @Test func groupSpeedDragIsOneStep() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[1])
        model.toggleClip(ids[4])
        model.beginUndoGroup()
        model.setGroupSpeed(1.5)
        model.setGroupSpeed(3)
        model.endUndoGroup()
        #expect(model.recipe.clips[1].speed == 3)
        #expect(model.recipe.clips[4].speed == 3)
        model.undo()
        #expect(model.recipe.clips[1].speed == 1)
        #expect(!model.canUndo)
    }

    /// AC-5: one tap on the speaker mutes clip 2 (already muted) and clip 3;
    /// one Undo puts back exactly the mix there was.
    @Test func oneUndoRestoresMixedMute() {
        let model = VideoStudioModelFixture.model(
            clips: VideoStudioModelFixture.mediaSampleRecipe().clips,
            configure: { $0.clips[1].isMuted = true }
        )
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[1])
        model.toggleClip(ids[2])
        #expect(!model.isGroupMuted)

        model.toggleGroupMuted()
        #expect(model.recipe.clips[1].isMuted && model.recipe.clips[2].isMuted)
        #expect(model.isGroupMuted)

        model.undo()
        #expect(model.recipe.clips[1].isMuted)
        #expect(!model.recipe.clips[2].isMuted)
        #expect(!model.canUndo)
    }

    /// AC-19: the Fade in drag across clips 2 and 4 is one step; one Undo
    /// puts both back to no fade.
    @Test func groupFadeIsOneUndo() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[1])
        model.toggleClip(ids[3])
        model.beginUndoGroup()
        model.setGroupFade(1.0, at: .start)
        model.setGroupFade(2.0, at: .start)
        model.endUndoGroup()
        #expect(model.recipe.clips[1].fadeIn == 2.0)
        #expect(model.recipe.clips[3].fadeIn == 1.5)
        model.undo()
        #expect(model.recipe.clips[1].fadeIn == 0)
        #expect(model.recipe.clips[3].fadeIn == 0)
        #expect(!model.canUndo)
    }

    /// AC-20: clips 1 and 4 (both photos), Motion None — Zoom In on both in
    /// one tap; one Undo puts both back to None.
    @Test func groupMotionAppliesToAll() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[0])
        model.toggleClip(ids[3])
        #expect(model.groupEffect == VideoClipEffect.none)

        model.setGroupEffect(.zoomIn)
        #expect(model.recipe.clips.map(\.effect) == [.zoomIn, .none, .none, .zoomIn, .none])
        #expect(model.groupEffect == .zoomIn)

        model.undo()
        #expect(model.recipe.clips.map(\.effect) == Array(repeating: VideoClipEffect.none, count: 5))
        #expect(!model.canUndo)
    }

    /// The group's Look (06c's Selected): the Look command opens the clip
    /// block aimed at every clip of the group; one tile, one step, every
    /// clip gets the look; the row then names it, and differing looks read
    /// "Mixed".
    @Test func groupLookWritesEverySelectedClip() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[1])
        model.toggleClip(ids[3])
        #expect(model.groupLookName == VideoStudioCopy.wholeVideo)

        model.toggleItemSection(.look)
        #expect(model.lookTarget == .selected)
        #expect(model.canTargetSelectedClips)
        #expect(model.lookSubtitle == "2 Clips")

        model.chooseLook(.preset(.vivid))
        #expect(model.recipe.clips[1].look?.source == .preset(.vivid))
        #expect(model.recipe.clips[3].look?.source == .preset(.vivid))
        #expect(model.recipe.clips[0].look == nil)
        #expect(model.groupLookName != VideoStudioCopy.mixed)

        model.toggleClip(ids[0])
        #expect(model.groupLookName == VideoStudioCopy.mixed)

        model.undo()
        #expect(model.recipe.clips[1].look == nil && model.recipe.clips[3].look == nil)
    }

    /// AC-6 on the model: Duplicate on clips 2, 3 is one step, the copies
    /// become the group, and one Undo is back to five clips.
    @Test func duplicateIsOneUndo() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[1])
        model.toggleClip(ids[2])

        model.duplicateGroup()
        #expect(model.recipe.clips.count == 7)
        #expect(model.selectedClipIDs == [model.recipe.clips[3].id, model.recipe.clips[4].id])
        #expect(abs(model.recipe.clips.map(\.effectiveDuration).reduce(0, +) - 35.2) < 1e-9)
        #expect(model.recipe.transitions.count == 6)

        model.undo()
        #expect(model.recipe.clips.map(\.id) == ids)
        #expect(!model.canUndo)
    }

    /// AC-7 on the model: Delete leaves the group and is one step; one Undo
    /// brings back the five clips **and** the crossfade on 1 → 2.
    @Test func oneUndoRestoresClipsAndCrossfade() {
        let model = VideoStudioModelFixture.model(
            clips: VideoStudioModelFixture.mediaSampleRecipe().clips,
            configure: { $0.transitions[0] = .defaultCrossfade }
        )
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[1])
        model.toggleClip(ids[2])
        model.toggleClip(ids[3])

        model.deleteGroup()
        #expect(model.recipe.clips.map(\.id) == [ids[0], ids[4]])
        #expect(model.recipe.transitions.map(\.kind) == [.none])
        #expect(!model.isSelectingClips)
        #expect(model.session == nil)

        model.undo()
        #expect(model.recipe.clips.map(\.id) == ids)
        #expect(model.recipe.transitions[0].kind == .crossfade)
    }

    /// Q-a for one clip: deleting clip 2 with a crossfade on 2 → 3 no
    /// longer slides that crossfade onto 1 → 3.
    @Test func deletingOneClipLeavesACut() {
        let model = VideoStudioModelFixture.model(
            clips: VideoStudioModelFixture.mediaSampleRecipe().clips,
            configure: { $0.transitions[1] = .defaultCrossfade }
        )
        let ids = model.recipe.clips.map(\.id)
        model.deleteClip(ids[1])
        #expect(model.recipe.clips.map(\.id) == [ids[0], ids[2], ids[3], ids[4]])
        #expect(model.recipe.transitions.map(\.kind) == [.none, .none, .none])
    }

    /// AC-8: every clip in the group — Delete is drawn dimmed (it applies,
    /// it is only blocked) and does nothing when tapped.
    @Test func deletingEveryClipIsRefused() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[0])
        for id in ids.dropFirst() { model.toggleClip(id) }
        #expect(model.selectedItemCommands.last == .delete)
        #expect(!model.isItemCommandEnabled(.delete))
        #expect(model.isItemCommandEnabled(.duplicate))

        model.deleteGroup()
        #expect(model.recipe.clips.map(\.id) == ids)
        #expect(model.isSelectingClips)
        #expect(!model.canUndo)

        model.toggleClip(ids[4])
        #expect(model.isItemCommandEnabled(.delete))
    }

    /// AC-9 on the model: the group move is one step and keeps the group;
    /// one Undo puts back the order **and** the crossfade on 1 → 2.
    @Test func oneUndoRestoresOrderAndCrossfade() {
        let model = VideoStudioModelFixture.model(
            clips: VideoStudioModelFixture.mediaSampleRecipe().clips,
            configure: { $0.transitions[0] = .defaultCrossfade; $0.transitions[2] = .defaultCrossfade }
        )
        let ids = model.recipe.clips.map(\.id)
        model.enterClipSelection(ids[2])
        model.toggleClip(ids[3])

        #expect(model.moveClips(model.selectedClipIDs, toBoundary: 1))
        #expect(model.recipe.clips.map(\.id) == [ids[0], ids[2], ids[3], ids[1], ids[4]])
        #expect(model.selectedClipIDs == [ids[2], ids[3]])
        #expect(model.recipe.transitions.map(\.kind) == [.none, .crossfade, .none, .none])

        model.undo()
        #expect(model.recipe.clips.map(\.id) == ids)
        #expect(model.recipe.transitions.map(\.kind) == [.crossfade, .none, .crossfade, .none])
        #expect(!model.canUndo)
    }

    /// AC-11 on the model: a drop at the group's own place adds no undo
    /// step and leaves order and transitions as they were.
    @Test func cancelledDragAddsNoUndo() {
        let model = VideoStudioModelFixture.model(
            clips: VideoStudioModelFixture.mediaSampleRecipe().clips,
            configure: { $0.transitions[2] = .defaultCrossfade }
        )
        let ids = model.recipe.clips.map(\.id)
        let before = model.recipe
        model.enterClipSelection(ids[2])
        model.toggleClip(ids[3])
        #expect(!model.moveClips(model.selectedClipIDs, toBoundary: 2))
        #expect(!model.moveClips(model.selectedClipIDs, toBoundary: 4))
        #expect(model.recipe == before)
        #expect(!model.canUndo)
    }

    /// AC-12: clip 4 in a group, playhead at 2.8s — Move shows the line at
    /// 0:03.0 and its pill drops the group there: 1·4·2·3·5, one step,
    /// the line gone, the group still selected.
    @Test func moveWithoutDragDropsAtTheLine() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.seek(to: 2.8)
        model.enterClipSelection(ids[3])
        model.toggleGroupPlacing()
        #expect(model.isPlacingGroup)
        #expect(model.isItemCommandOn(.move))
        #expect(model.placingBoundary == 1)

        model.placeGroupAtLine()
        #expect(model.recipe.clips.map(\.id) == [ids[0], ids[3], ids[1], ids[2], ids[4]])
        #expect(!model.isPlacingGroup)
        #expect(model.selectedClipIDs == [ids[3]])
        model.undo()
        #expect(model.recipe.clips.map(\.id) == ids)
    }

    /// AC-13: a step made before, then a group: 2× and Duplicate — ✕ puts
    /// the project back exactly as it was before the press, and neither
    /// Undo nor Redo knows the two steps any more; the earlier step is
    /// still the one Undo takes.
    @Test func discardRestoresEntrySnapshotAndUndoDepth() {
        let model = sampleModel()
        let ids = model.recipe.clips.map(\.id)
        model.pushUndo()
        model.setPhotoDuration(4, for: ids[0])
        let entry = model.recipe

        model.enterClipSelection(ids[1])
        model.toggleClip(ids[2])
        model.chooseGroupSpeed(2)
        model.duplicateGroup()
        #expect(model.recipe.clips.count == 7)

        model.cancelSession()
        #expect(model.recipe == entry)
        #expect(!model.isSelectingClips)
        #expect(!model.canRedo)
        #expect(model.canUndo)
        model.undo()
        #expect(model.recipe.clips[0].photoDuration == 3)
        #expect(!model.canUndo)
    }

    /// AC-14's geometry: on the Duo cover a group keeps the timeline, 240
    /// tall from under the transport (y 300), at 18pt a second — a 6.2s
    /// clip draws 111.6pt wide; the panel runs from 540 to the foot.
    @Test func duoCoverMultiSelectZoom() {
        let frames = VideoStudioDeskGeometry.duoCover(.init(
            window: CGSize(width: 466, height: 678),
            canvas: CGSize(width: 1920, height: 1080),
            isPoolOpen: false,
            isInspectorOpen: false
        ))
        let selection = VideoStudioDeskGeometry.coverGroupSelection(frames)
        #expect(selection.timeline == CGRect(x: 0, y: 300, width: 382, height: 240))
        #expect(selection.panel.minY == 540)
        #expect(selection.overview == nil)
        #expect(abs(VideoStudioDeskGeometry.coverGroupPointsPerSecond * 6.2 - 111.6) < 1e-9)
        #expect(VideoStudioMetrics.pointsPerSecondRange.contains(VideoStudioDeskGeometry.coverGroupPointsPerSecond))
    }
}
