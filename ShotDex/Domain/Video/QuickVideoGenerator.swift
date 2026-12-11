import CoreGraphics
import Foundation
import ShotDexKit

/// One photo or video of the album Quick Video is built from (FS-12.19 §4).
struct QuickVideoItem: Equatable, Sendable {
    let assetID: String
    let kind: VideoClipKind
    /// Capture time, seconds since 1970; items without one keep album order.
    var creationDate: Double?
    var pixelWidth: Int
    var pixelHeight: Int
    var isFavorite = false
    /// PhotoKit burst identifier — every frame of one burst shares it.
    var burstID: String?
    /// Higher is sharper; nil when not measured.
    var sharpness: Double?
    /// Length of a video's source; nil for photos.
    var sourceDuration: Double?

    var isLandscape: Bool { pixelWidth > pixelHeight }
}

/// A song Quick Video can lay under the pictures, with its beat.
struct QuickVideoSong: Equatable, Sendable {
    let source: MusicSource
    /// Source length in seconds.
    let duration: Double
    let analysis: BeatAnalysis
}

/// How long the video should be (FS-12.19 §3, D9).
enum QuickVideoLength: String, CaseIterable, Identifiable, Sendable {
    case short, oneMinute, threeMinutes, allPhotos

    var id: String { rawValue }

    /// Target running time; nil = every item (up to `allPhotosCap`).
    var target: Double? {
        switch self {
        case .short: 30
        case .oneMinute: 60
        case .threeMinutes: 180
        case .allPhotos: nil
        }
    }
}

/// What the generator was asked for.
struct QuickVideoRequest: Sendable {
    var items: [QuickVideoItem]
    /// Played in order and cycled: the chosen bundled song followed by the
    /// other bundled songs, or the one song the user picked (which then
    /// repeats). Empty = no music.
    var songs: [QuickVideoSong] = []
    var length: QuickVideoLength = .short
    /// nil = from the majority of the pictures (D10).
    var aspect: VideoAspect?
    /// Reduce Motion: no zoom or pan, only crossfades.
    var reducesMotion = false
}

/// The project Quick Video plays, and what the "Using N of M" line says.
struct QuickVideoPlan: Equatable, Sendable {
    var recipe: VideoProjectRecipe
    var usedCount: Int
    var totalCount: Int
    var duration: Double
}

/// Builds an ordinary Video Studio project from an album (FS-12.19 §4): no
/// type of its own, so "Edit in Studio" is just opening it.
///
/// Every rule is pure arithmetic on the request; similarity between two
/// pictures is answered by the caller (Duplicates' perceptual hash), which
/// keeps this testable on a simulator whose Vision prints are constant.
enum QuickVideoGenerator {
    static let photoSecondsWithoutMusic: Double = 3
    static let minimumPhotoSeconds: Double = 1.2
    static let minimumBeatPhotoSeconds: Double = 1.6
    static let crossfade: Double = 0.5
    static let slowMusicBPM: Double = 105
    static let lookAlikeGap: Double = 3
    static let allPhotosCap = 1000
    static let songCrossfade: Double = 2
    static let endFade: Double = 1
    static let landscapeShareFor16x9 = 0.6
    /// A song shorter than this is not used: repeating it every few
    /// seconds is not music, and it would mint thousands of tracks.
    static let minimumSongSeconds: Double = 8
    /// A video shorter than this has no room for a crossfade on each side.
    static let minimumVideoSeconds: Double = 1

    // MARK: - Entry

    static func plan(
        _ request: QuickVideoRequest,
        lookAlike: (QuickVideoItem, QuickVideoItem) -> Bool = { _, _ in false }
    ) -> QuickVideoPlan {
        let ordered = chronological(request.items)
        let songs = request.songs.filter { $0.duration >= minimumSongSeconds }
        // A song with no steady beat still plays; the pictures then change
        // on their own lengths, as with no music.
        let onBeat = !songs.isEmpty && songs.allSatisfy { $0.analysis.isSteady }
        let bpm = onBeat ? songs[0].analysis.bpm : 0
        let kept = groupLookAlikes(ordered, lookAlike: lookAlike).filter { fitsTimeline($0, bpm: bpm) }
        let horizon = Double(min(kept.count, allPhotosCap)) * 12 + 60
        let beats = onBeat ? timelineBeats(songs, until: horizon) : nil

        let capped = sampleEvenly(kept, count: min(kept.count, allPhotosCap))
        var chosen = capped
        var timing = layout(chosen, beats: beats, bpm: bpm, photoSeconds: photoSecondsWithoutMusic)

        if let target = request.length.target {
            // Shrink photos to the floor first (no music only — with music
            // the beat sets the length), then drop items evenly.
            if beats == nil, timing.total > target {
                let fitted = fittedPhotoSeconds(chosen, target: target)
                timing = layout(chosen, beats: nil, bpm: 0, photoSeconds: fitted)
            }
            if timing.total > target + 0.5 {
                var low = 1, high = chosen.count
                var best = sampleEvenly(capped, count: 1)
                while low <= high {
                    let mid = (low + high) / 2
                    let trial = removeAdjacentLookAlikes(sampleEvenly(capped, count: mid), lookAlike: lookAlike)
                    let seconds = beats == nil
                        ? fittedPhotoSeconds(trial, target: target)
                        : 0
                    let trialTiming = layout(trial, beats: beats, bpm: bpm, photoSeconds: max(seconds, minimumPhotoSeconds))
                    if trialTiming.total <= target + 0.5 {
                        best = trial; low = mid + 1
                    } else {
                        high = mid - 1
                    }
                }
                chosen = best
                let seconds = beats == nil ? fittedPhotoSeconds(chosen, target: target) : 0
                timing = layout(chosen, beats: beats, bpm: bpm, photoSeconds: max(seconds, minimumPhotoSeconds))
            }
        }
        chosen = removeAdjacentLookAlikes(chosen, lookAlike: lookAlike)
        if chosen.count != timing.durations.count {
            let seconds = beats == nil && request.length.target != nil
                ? fittedPhotoSeconds(chosen, target: request.length.target!)
                : photoSecondsWithoutMusic
            timing = layout(chosen, beats: beats, bpm: bpm, photoSeconds: seconds)
        }
        // Detected beats are not evenly spaced: a video can still run out
        // of source before its first beat. Leave it out rather than let every
        // later cut slide off the grid.
        while !timing.shortVideos.isEmpty {
            let drop = Set(timing.shortVideos)
            chosen = chosen.enumerated().filter { !drop.contains($0.offset) }.map(\.element)
            timing = layout(chosen, beats: beats, bpm: bpm, photoSeconds: photoSecondsWithoutMusic)
        }

        var recipe = VideoProjectRecipe(clips: [])
        recipe.clips = clips(for: chosen, timing: timing, hasMusic: !songs.isEmpty, reducesMotion: request.reducesMotion)
        recipe.transitions = timing.overlaps.map {
            VideoBoundaryTransition(kind: $0 > 0 ? .crossfade : .none, duration: $0 > 0 ? $0 : 0.5)
        }
        if let last = recipe.clips.indices.last { recipe.clips[last].fadeOut = endFade }
        recipe.aspect = request.aspect ?? majorityAspect(chosen)
        recipe.framing = .fit
        recipe.background = VideoBackground(kind: .blur)
        recipe.musicTracks = musicTracks(songs, length: timing.total)
        return QuickVideoPlan(
            recipe: recipe,
            usedCount: chosen.count,
            totalCount: request.items.count,
            duration: timing.total
        )
    }

    /// Defaults a new multi-clip Studio project gets wherever it was opened
    /// from (FS-12.19 §5): crossfades on every cut and gentle motion on the
    /// photos — no music, no beat.
    static func applyStudioDefaults(
        to recipe: inout VideoProjectRecipe,
        reducesMotion: Bool = false,
        landscape: (VideoClip) -> Bool = { _ in false }
    ) {
        guard recipe.clips.count > 1 else { return }
        recipe.syncTransitionsWithClips()
        for index in recipe.transitions.indices {
            recipe.transitions[index] = VideoBoundaryTransition(kind: .crossfade, duration: crossfade)
        }
        guard !reducesMotion else { return }
        var motion = MotionPicker()
        for index in recipe.clips.indices where recipe.clips[index].kind == .photo {
            recipe.clips[index].effect = motion.next(isLandscape: landscape(recipe.clips[index]))
        }
    }

    /// The opening card (§3): the album's name and its dates over the
    /// first 2.5 s, fading in and out. Part of the project, so it is in
    /// the exported file too.
    static func titleOverlays(title: String, dates: String) -> [TimedOverlay] {
        func line(_ text: String, size: Double, y: Double, bold: Bool) -> TimedOverlay {
            var overlay = PhotoOverlay.text()
            overlay.text = text
            overlay.size = size
            overlay.isBold = bold
            overlay.center = NormalizedPoint(x: 0.5, y: y)
            overlay.shadowOpacity = 0.55
            overlay.shadowRadius = 0.25
            overlay.shadowOffsetY = 0.05
            var timed = TimedOverlay(overlay: overlay)
            timed.start = 0
            timed.duration = titleSeconds
            timed.animateIn = .fade
            timed.animateOut = .fade
            timed.inDuration = 0.5
            timed.outDuration = 0.5
            return timed
        }
        var result: [TimedOverlay] = []
        if !title.isEmpty { result.append(line(title, size: 0.075, y: 0.66, bold: true)) }
        if !dates.isEmpty { result.append(line(dates, size: 0.04, y: title.isEmpty ? 0.66 : 0.72, bold: false)) }
        return result
    }

    static let titleSeconds: Double = 2.5

    /// The closing credit (§6): each bundled song's credit line word for
    /// word, as its author asks under CC BY 4.0, centred over the last 3 s
    /// while the picture fades out — centred so wrapped lines cannot run off
    /// the frame. Part of the project, so it is in the exported file; empty
    /// when no bundled song plays.
    static func creditOverlays(_ lines: [String], videoEnd: Double) -> [TimedOverlay] {
        guard !lines.isEmpty, videoEnd > 0 else { return [] }
        var overlay = PhotoOverlay.text()
        overlay.text = (["Music"] + lines).joined(separator: "\n\n")
        overlay.size = 0.026
        overlay.maximumWidth = 0.8
        overlay.center = NormalizedPoint(x: 0.5, y: 0.5)
        overlay.shadowOpacity = 0.55
        overlay.shadowRadius = 0.25
        overlay.shadowOffsetY = 0.05
        var timed = TimedOverlay(overlay: overlay)
        let seconds = min(creditSeconds, videoEnd)
        timed.duration = seconds
        timed.start = videoEnd - seconds
        timed.animateIn = .fade
        timed.animateOut = .none
        timed.inDuration = 0.5
        return [timed]
    }

    static let creditSeconds: Double = 3

    // MARK: - Choosing pictures

    static func chronological(_ items: [QuickVideoItem]) -> [QuickVideoItem] {
        guard items.allSatisfy({ $0.creationDate != nil }) else { return items }
        return items.enumerated()
            .sorted { ($0.element.creationDate!, $0.offset) < ($1.element.creationDate!, $1.offset) }
            .map(\.element)
    }

    /// Bursts and look-alikes shot seconds apart become one picture: the
    /// favourite, else the sharpest, else the first.
    static func groupLookAlikes(
        _ items: [QuickVideoItem],
        lookAlike: (QuickVideoItem, QuickVideoItem) -> Bool
    ) -> [QuickVideoItem] {
        var groups: [[QuickVideoItem]] = []
        for item in items {
            if var group = groups.last, let previous = group.last, belongTogether(previous, item, lookAlike: lookAlike) {
                group.append(item)
                groups[groups.count - 1] = group
            } else {
                groups.append([item])
            }
        }
        return groups.map(best(of:))
    }

    /// The first version's stand-in for "looks alike" (§10): shot under
    /// `lookAlikeGap` apart in the same orientation. Orientation alone would
    /// call every landscape in a trip alike, and the adjacency rule would
    /// then thin the video to every other picture.
    static func sameMoment(_ a: QuickVideoItem, _ b: QuickVideoItem) -> Bool {
        guard let first = a.creationDate, let second = b.creationDate,
              abs(second - first) < lookAlikeGap else { return false }
        return a.isLandscape == b.isLandscape
    }

    private static func belongTogether(
        _ a: QuickVideoItem, _ b: QuickVideoItem,
        lookAlike: (QuickVideoItem, QuickVideoItem) -> Bool
    ) -> Bool {
        guard a.kind == .photo, b.kind == .photo else { return false }
        if let burst = a.burstID, burst == b.burstID { return true }
        guard let first = a.creationDate, let second = b.creationDate,
              abs(second - first) < lookAlikeGap else { return false }
        return lookAlike(a, b)
    }

    private static func best(of group: [QuickVideoItem]) -> QuickVideoItem {
        if let favourite = group.first(where: \.isFavorite) { return favourite }
        if let sharpest = group.filter({ $0.sharpness != nil }).max(by: { $0.sharpness! < $1.sharpness! }) {
            return sharpest
        }
        return group[0]
    }

    /// `count` items spread evenly over the list, first and last always in.
    static func sampleEvenly(_ items: [QuickVideoItem], count: Int) -> [QuickVideoItem] {
        guard count < items.count else { return items }
        guard count > 1 else { return Array(items.prefix(max(count, 0))) }
        let step = Double(items.count - 1) / Double(count - 1)
        return (0..<count).map { items[Int((Double($0) * step).rounded())] }
    }

    /// Two look-alikes never stand next to each other once sampling has
    /// brought them together; the first and the last picture stay (when
    /// they are a pair on their own, the first wins).
    static func removeAdjacentLookAlikes(
        _ items: [QuickVideoItem],
        lookAlike: (QuickVideoItem, QuickVideoItem) -> Bool
    ) -> [QuickVideoItem] {
        var result: [QuickVideoItem] = []
        for (index, item) in items.enumerated() {
            if let previous = result.last, previous.kind == .photo, item.kind == .photo,
               alike(previous, item, lookAlike) {
                // The last picture stays; the one before it gives way,
                // unless that one is the first.
                if index == items.count - 1, result.count > 1 {
                    result[result.count - 1] = item
                    // The new neighbour may look like it too.
                    while result.count > 2, alike(result[result.count - 2], result[result.count - 1], lookAlike) {
                        result.remove(at: result.count - 2)
                    }
                    if result.count == 2, alike(result[0], result[1], lookAlike) { result.removeLast() }
                }
                continue
            }
            result.append(item)
        }
        return result
    }

    private static func alike(
        _ first: QuickVideoItem, _ second: QuickVideoItem,
        _ lookAlike: (QuickVideoItem, QuickVideoItem) -> Bool
    ) -> Bool {
        first.kind == .photo && second.kind == .photo
            && (lookAlike(first, second) || (first.burstID != nil && first.burstID == second.burstID))
    }

    /// A video too short to hold one beat plus its crossfades (or under a
    /// second) cannot land a cut on the grid; it is left out.
    static func fitsTimeline(_ item: QuickVideoItem, bpm: Double) -> Bool {
        // Freeze frames are a Studio edit, never an album item.
        guard item.kind != .freeze else { return false }
        guard item.kind == .video else { return true }
        let source = item.sourceDuration ?? 0
        guard bpm > 0 else { return source >= minimumVideoSeconds }
        let overlap = bpm >= slowMusicBPM ? 0 : crossfade
        return source >= max(minimumVideoSeconds, 60 / bpm + overlap)
    }

    static func majorityAspect(_ items: [QuickVideoItem]) -> VideoAspect {
        guard !items.isEmpty else { return .r9x16 }
        let landscape = items.filter(\.isLandscape).count
        return Double(landscape) / Double(items.count) >= landscapeShareFor16x9 ? .r16x9 : .r9x16
    }

    // MARK: - Timing

    struct Timing: Equatable {
        /// Clip lengths, overlap included.
        var durations: [Double]
        /// Overlap at each cut (0 = straight cut).
        var overlaps: [Double]
        /// Where each video starts reading its source.
        var trimStarts: [Double]
        var total: Double
        /// Videos whose source ran out before their cut (the clip was cut
        /// short, so later cuts slid off the grid): `plan` drops them.
        var shortVideos: [Int] = []
    }

    /// Beats per photo: the smallest of 2, 4, 8 that gives a photo at least
    /// 1.6 s (96 BPM → 4 beats, 2.5 s).
    static func beatsPerPhoto(bpm: Double) -> Int {
        guard bpm > 0 else { return 4 }
        let beat = 60 / bpm
        return [2, 4, 8].first { Double($0) * beat >= minimumBeatPhotoSeconds } ?? 8
    }

    /// The part of a video Quick Video plays: all of a short one, a third of
    /// a long one held to 4–10 s (D8).
    static func videoSegment(sourceDuration: Double) -> Double {
        guard sourceDuration > 5 else { return max(sourceDuration, VideoClip.minimumClipDuration) }
        return min(10, max(4, sourceDuration / 3))
    }

    /// Lays the items out. With beats, each cut — the middle of its
    /// crossfade — lands on a beat; photos take `beatsPerPhoto` beats,
    /// videos the whole beats that fit in their segment.
    static func layout(_ items: [QuickVideoItem], beats: [Double]?, bpm: Double, photoSeconds: Double) -> Timing {
        guard !items.isEmpty else { return Timing(durations: [], overlaps: [], trimStarts: [], total: 0) }
        let overlap = (beats != nil && bpm >= slowMusicBPM) ? 0 : crossfade
        var cuts: [Double] = []
        if let beats, !beats.isEmpty {
            let perPhoto = beatsPerPhoto(bpm: bpm)
            var beatIndex = 0
            for item in items {
                switch item.kind {
                case .video:
                    let previousCut = beatIndex == 0 ? 0 : beatTime(beats, index: beatIndex)
                    // The crossfades take their halves out of the source too.
                    let halves = (beatIndex == 0 ? 0.5 : 1) * overlap
                    let segment = min(
                        videoSegment(sourceDuration: item.sourceDuration ?? 0),
                        (item.sourceDuration ?? .infinity) - halves
                    )
                    // At least one beat, never more than the source holds.
                    var next = beatIndex + 1
                    while beatTime(beats, index: next + 1) <= previousCut + segment + 0.0001 { next += 1 }
                    beatIndex = next
                case .photo, .freeze:
                    beatIndex += perPhoto
                }
                cuts.append(beatTime(beats, index: beatIndex))
            }
        } else {
            var cursor = 0.0
            for item in items {
                let length = item.kind == .video ? videoSegment(sourceDuration: item.sourceDuration ?? 0) : photoSeconds
                cursor += length
                cuts.append(cursor)
            }
        }
        var durations: [Double] = []
        var trimStarts: [Double] = []
        var overlaps: [Double] = []
        var start = 0.0
        for (index, item) in items.enumerated() {
            let isLast = index == items.count - 1
            let cutOverlap = isLast ? 0 : overlap
            if beats == nil {
                // Without music the cut is the end of the clip's own length;
                // the next clip starts `overlap` before it.
                let length = cuts[index] - (index == 0 ? 0 : cuts[index - 1])
                durations.append(length)
                if !isLast { overlaps.append(cutOverlap) }
            } else {
                let duration = max(VideoClip.minimumClipDuration, cuts[index] - start + cutOverlap / 2)
                durations.append(duration)
                if !isLast { overlaps.append(cutOverlap) }
                start = cuts[index] - cutOverlap / 2
            }
            let source = item.sourceDuration ?? 0
            trimStarts.append(item.kind == .video ? max(0, (source - durations[index]) / 2) : 0)
        }
        // A video shorter than its slot is held to its source.
        var shortVideos: [Int] = []
        for index in items.indices where items[index].kind == .video {
            if let source = items[index].sourceDuration, durations[index] > source + 0.0001 {
                durations[index] = source
                trimStarts[index] = 0
                shortVideos.append(index)
            }
        }
        // Playback clamps each crossfade to half its shorter neighbour; use
        // the same numbers so the length shown is the length played.
        overlaps = VideoTimelineMath.effectiveOverlaps(requested: overlaps, durations: durations)
        let total = VideoTimelineMath.totalDuration(durations: durations, overlaps: overlaps)
        return Timing(durations: durations, overlaps: overlaps, trimStarts: trimStarts, total: total, shortVideos: shortVideos)
    }

    private static func beatTime(_ beats: [Double], index: Int) -> Double {
        if index < beats.count { return beats[index] }
        guard let last = beats.last else { return 0 }
        let period = beats.count > 1 ? (last - beats[0]) / Double(beats.count - 1) : 0.5
        return last + Double(index - beats.count + 1) * period
    }

    /// Photo length that makes the list fit `target`, never under 1.2 s nor
    /// over 3 s.
    static func fittedPhotoSeconds(_ items: [QuickVideoItem], target: Double) -> Double {
        let photos = items.filter { $0.kind != .video }.count
        let videos = items.filter { $0.kind == .video }.reduce(0.0) {
            $0 + videoSegment(sourceDuration: $1.sourceDuration ?? 0)
        }
        guard photos > 0 else { return photoSecondsWithoutMusic }
        let cuts = Double(max(items.count - 1, 0)) * crossfade
        let seconds = (target - videos + cuts) / Double(photos)
        return min(photoSecondsWithoutMusic, max(minimumPhotoSeconds, seconds))
    }

    // MARK: - Music

    /// Every beat on the timeline, song after song: each song starts
    /// `songCrossfade` before the previous one ends, and its own beats take
    /// over from there.
    static func timelineBeats(_ songs: [QuickVideoSong], until end: Double) -> [Double] {
        guard !songs.isEmpty else { return [] }
        var result: [Double] = []
        var start = 0.0
        var index = 0
        let horizon = min(end, 6 * 3600)
        while start < horizon {
            let song = songs[index % songs.count]
            let handover = start + song.duration - songCrossfade
            for beat in song.analysis.beats {
                let time = start + beat
                if let last = result.last, time <= last + 0.05 { continue }
                if time >= handover { break }
                result.append(time)
            }
            start = handover
            index += 1
        }
        return result
    }

    /// The songs, placed as `musicTracks` places them, run at least
    /// `length` seconds — no song has to repeat or be added (§4).
    static func songsCover(_ songs: [QuickVideoSong], length: Double) -> Bool {
        let songs = songs.filter { $0.duration >= minimumSongSeconds }
        guard !songs.isEmpty else { return false }
        // Each song hands over `songCrossfade` before it ends — the last
        // one too, so the next would start there.
        let nextStart = songs.reduce(0) { $0 + $1.duration } - Double(songs.count) * songCrossfade
        return nextStart >= length - 0.05
    }

    static func musicTracks(_ songs: [QuickVideoSong], length: Double) -> [MusicTrack] {
        guard !songs.isEmpty, length > 0 else { return [] }
        var tracks: [MusicTrack] = []
        var start = 0.0
        var index = 0
        while start < length - 0.05 {
            let song = songs[index % songs.count]
            var track = MusicTrack(source: song.source)
            track.start = start
            track.sourceDuration = song.duration
            let remaining = length - start
            track.trimEnd = min(song.duration, remaining)
            track.fadeIn = index == 0 ? 0 : songCrossfade
            track.fadeOut = remaining <= song.duration ? endFade : songCrossfade
            tracks.append(track)
            start += song.duration - songCrossfade
            index += 1
        }
        return tracks
    }

    // MARK: - Clips

    private static func clips(
        for items: [QuickVideoItem], timing: Timing, hasMusic: Bool, reducesMotion: Bool
    ) -> [VideoClip] {
        var motion = MotionPicker()
        return items.enumerated().map { index, item in
            var clip = VideoClip(assetID: item.assetID, kind: item.kind == .video ? .video : .photo)
            switch clip.kind {
            case .video:
                clip.sourceDuration = item.sourceDuration
                clip.trimStart = timing.trimStarts[index]
                clip.trimEnd = timing.trimStarts[index] + timing.durations[index]
                clip.isMuted = hasMusic
            default:
                clip.photoDuration = timing.durations[index]
                clip.effect = reducesMotion ? .none : motion.next(isLandscape: item.isLandscape)
            }
            return clip
        }
    }

    /// Zoom In, Zoom Out, in turn; every third landscape photo pans, left
    /// and right in turn (D7).
    struct MotionPicker {
        private var photos = 0
        private var landscapes = 0
        private var pans = 0

        mutating func next(isLandscape: Bool) -> VideoClipEffect {
            defer { photos += 1 }
            if isLandscape {
                landscapes += 1
                if landscapes % 3 == 0 {
                    defer { pans += 1 }
                    return pans % 2 == 0 ? .panLeft : .panRight
                }
            }
            return photos % 2 == 0 ? .zoomIn : .zoomOut
        }
    }
}
