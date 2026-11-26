import AVFoundation
import SwiftUI

/// The Video Studio on the external screen (FS-26 §4 Video Studio row, §5,
/// AC-19, AC-20; row 28i). The studio gains no button: while a display shows
/// ShotDex it reports `.videoStudio(projectId:)` and the external scene draws
/// the project's frame from the studio's own `AVPlayer` — a second layer,
/// never a second decode — with the project's text, stickers and captions
/// re-drawn at the display's size. The device keeps its own preview.
extension VideoStudioModel: ExternalStudioSource {
    var projectedAssetIds: Set<String> { Set(recipe.clips.map(\.assetID)) }
}

extension View {
    /// Reports the open studio's project to the external screen and keeps its
    /// sticker images there. The screen closes the session itself
    /// (`ExternalDisplayModel.closeStudio(_:projectId:)`) before the model
    /// lets go of its player.
    func projectsStudioToExternalDisplay(_ model: VideoStudioModel?, images: [UUID: CGImage]) -> some View {
        modifier(VideoStudioExternalReporter(model: model, images: images))
    }
}

private struct VideoStudioExternalReporter: ViewModifier {
    let model: VideoStudioModel?
    let images: [UUID: CGImage]

    @Environment(AppDependencies.self) private var dependencies

    private struct Key: Equatable {
        var model: ObjectIdentifier?
        var isProjecting: Bool
        var isPrivate: Bool
    }

    private var key: Key {
        let external = dependencies.externalDisplay
        return Key(model: model.map(ObjectIdentifier.init), isProjecting: external.isProjecting,
                   isPrivate: external.projection.isInPrivateContext)
    }

    func body(content: Content) -> some View {
        content
            // A display plugged in (or back) while the studio is open puts
            // the project up again; so does the studio's first appearance.
            .onChange(of: key, initial: true) { _, _ in
                guard let model else { return }
                let external = dependencies.externalDisplay
                external.openStudio(model, projectId: model.creationID)
                external.updateStudioImages(images, projectId: model.creationID)
            }
            // A sticker decoded again under the same id counts too.
            .onChange(of: images.mapValues(ObjectIdentifier.init)) { _, _ in
                guard let model else { return }
                dependencies.externalDisplay.updateStudioImages(images, projectId: model.creationID)
            }
    }
}

/// The project's frame on the external screen (board `IP_ExternalScreen`
/// content `videoStudio`): the project's canvas fitted on black, the player
/// in it, then text and stickers, then captions — as the export draws them.
/// No timeline, handles, selection box, snap guides, `Preview unavailable`,
/// play disc, skim frame or frame-trim still; never the export preset's
/// framing. Before and After: the After half of the pair; held original:
/// the player alone (the device hides the overlays too).
struct ExternalStudioFrame: View {
    let studio: ExternalDisplayModel.Studio
    let player: AVPlayer?

    var body: some View {
        GeometryReader { proxy in
            let bounds = CGRect(origin: .zero, size: proxy.size)
            if let model = studio.source as? VideoStudioModel {
                let canvas = model.recipe.canvasSize()
                let frame = ExternalStudioProjection.frame(canvas: canvas, in: bounds)
                ZStack(alignment: .topLeading) {
                    if let player {
                        Group {
                            if ExternalStudioProjection.showsAfterHalf(drawsPair: model.compare?.drawsPair == true) {
                                VideoPairHalfView(player: player, showsAfter: true)
                            } else {
                                ExternalStudioPlayerLayer(player: player)
                            }
                        }
                        // A new player (the studio reopened) gets a new layer.
                        .id(ObjectIdentifier(player))
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                    }
                    if ExternalStudioProjection.drawsOverlays(showsOriginal: model.showsOriginal) {
                        VideoOverlayProjectionLayer(model: model, contentRect: frame, images: studio.images)
                        VideoCaptionProxyLayer(model: model, contentRect: frame, frame: canvas,
                                               showsSelectionOutline: false)
                    }
                }
                .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
                .clipped()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The external scene's own `AVPlayerLayer` on the studio's player: the
/// frame it is given is already the project's, so the picture fills it.
private struct ExternalStudioPlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
        // The player is the studio's (or held by the model for the last frame).
        view.playerLayer.player = nil
    }

    final class PlayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// Bare `B` in the studio: Blank Display / show again while an external
/// display shows ShotDex (FS-26 §5 Video Studio, AC-20) — a zero-size key, no
/// button on the command row; silent while typing or under a sheet.
struct VideoStudioExternalBlankKey: View {
    let model: VideoStudioModel
    let modalIsUp: Bool

    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        let external = dependencies.externalDisplay
        if ExternalStudioProjection.bKeyBlanksExternalDisplay(
            isProjecting: external.isProjecting,
            isInPrivateContext: external.projection.isInPrivateContext,
            isTypingText: model.isTypingText,
            modalIsUp: modalIsUp || model.nestedModalCount > 0
        ) {
            Button(ExternalDisplayBlankKey.title(isBlank: external.isBlank)) {
                ExternalDisplayBlankKey.toggle(external, playsVideo: true)
            }
            .keyboardShortcut(ExternalStudioProjection.blankKey)
            // Its host's background is not inside the layer's opacity.
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }
}
