#if os(iOS)
import SwiftUI
import UIKit
import ShotDexKit

extension EnvironmentValues {
    /// The side of a template tile in a side inspector: 66 in the Duo's
    /// 320pt inspector, 76 in the iPad frame's 360pt one.
    @Entry var collageInspectorTileSize: CGFloat = CollageMetrics.inspectorTemplateCellSize
}

/// The Collage work area inside the iPad frame (FS-21.02b §2, plan task 50,
/// boards `IP_Collage`, `IPP21_Collage`): the canvas, and the photos set
/// aside beside it — a panel in the sidebar's place when the window is wider
/// than tall, a strip under the canvas when not. With nothing set aside there
/// is no panel and the canvas takes the room (AC-57).
struct CollageFrameWorkArea: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    let photoLibrary: PhotoLibraryService
    let onFillRequest: (Int) -> Void
    let onEditText: (PhotoOverlay) -> Void

    var body: some View {
        GeometryReader { proxy in
            let side = CollageFrame.traySide(forWorkArea: proxy.size)
            let showsTray = !model.unplaced.isEmpty
            Group {
                if side == .leading {
                    HStack(spacing: 0) {
                        if showsTray {
                            CollageSetAsidePanel(model: model, photoLibrary: photoLibrary)
                                .frame(width: CollageMetrics.frameTrayPanelWidth)
                                .padding(AppTheme.Spacing.sm)
                                .transition(.move(edge: .leading).combined(with: .opacity))
                        }
                        // Above the panel: the lifted photo floats over it.
                        canvas(side: side).zIndex(1)
                    }
                } else {
                    VStack(spacing: 0) {
                        canvas(side: side).zIndex(1)
                        if showsTray {
                            CollageSetAsideStrip(model: model, photoLibrary: photoLibrary)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                }
            }
            // Nothing set aside yet, a cell lifted: the drop target lights the
            // band beside the canvas on the tray's side — exactly where a
            // drop sets aside (`CollageFrame.isOverTray`), never over a cell.
            // Behind the canvas, so the lifted photo floats over it, and
            // not in the flow, so the canvas under the live gesture is never
            // rebuilt (`CollageScreen.phoneEditor`).
            .background(alignment: side == .leading ? .leading : .bottom) {
                let gutter = CollageFrame.gutter(
                    forWorkArea: proxy.size,
                    aspectRatio: model.recipe.aspectRatio,
                    inset: Self.canvasInset,
                    side: side
                ) - 2 * AppTheme.Spacing.sm
                if !showsTray, model.isLiftingCell, gutter >= CollageMetrics.frameDropBandMinimum {
                    CollageSetAsideDropZone(isActive: true)
                        .frame(width: side == .leading ? gutter : nil, height: side == .leading ? nil : gutter)
                        .padding(AppTheme.Spacing.sm)
                }
            }
            // The swap hint at the top, clear of the strip and the drop band.
            .overlay(alignment: .top) {
                if model.isLiftingCell, !model.isImportingDrop {
                    CollageSwapHUD().padding(.top, AppTheme.Spacing.sm)
                }
            }
            .overlay(alignment: .top) { notices }
            .animation(EditorTheme.panelSpring, value: showsTray)
            .animation(EditorTheme.animation, value: model.isLiftingCell)
            .animation(EditorTheme.animation, value: model.undoToastMessage)
        }
    }

    private func canvas(side: CollageFrame.TraySide) -> some View {
        CollageCanvasView(
            model: model,
            onFillRequest: onFillRequest,
            onEditText: onEditText,
            traySide: side
        )
        .padding(AppTheme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The padding around the canvas: this view's own plus the canvas
    /// view's half crop inset.
    private static let canvasInset = AppTheme.Spacing.xl + EditorLayoutMetrics.cropStageInset / 2

    /// The drop import and the set-aside toast — the phone's notices, at the
    /// top of the work area, where neither the strip nor the drop band is.
    @ViewBuilder
    private var notices: some View {
        Group {
            if model.isImportingDrop {
                HStack(spacing: AppTheme.Spacing.sm) {
                    ProgressView().controlSize(.small).tint(.white)
                    Text("Adding to your library…")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, AppTheme.Spacing.md)
                .padding(.vertical, AppTheme.Spacing.sm)
                .background(Capsule().fill(theme.tools.panelSolid))
            } else if let message = model.undoToastMessage {
                CollageUndoToast(message: message) {
                    withAnimation(EditorTheme.animation) { model.undo(); model.undoToastMessage = nil }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: message) {
                    // VoiceOver hears it; the toast itself is gone in 4 s.
                    AccessibilityNotification.Announcement(message).post()
                    try? await Task.sleep(for: .seconds(4))
                    model.undoToastMessage = nil
                }
            }
        }
        .padding(.top, AppTheme.Spacing.sm)
    }
}

/// "Set Aside" in the sidebar's place (landscape): its count, what it is,
/// the photos one under the other, and the drop zone at the foot.
private struct CollageSetAsidePanel: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    let photoLibrary: PhotoLibraryService

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                CollageSetAsideTitle(count: model.unplaced.count)
                Text(CollageSetAsideCopy.hint)
                    .font(.footnote)
                    .foregroundStyle(theme.tools.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(spacing: AppTheme.Spacing.sm) {
                    ForEach(Array(model.unplaced.enumerated()), id: \.element) { index, id in
                        CollageSetAsideThumbnail(
                            model: model,
                            photoLibrary: photoLibrary,
                            assetID: id,
                            position: index + 1,
                            size: CollageMetrics.frameTrayPanelThumbnail
                        )
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            CollageSetAsideDropZone(isActive: model.isLiftingCell)
                .frame(minHeight: CollageMetrics.frameTrayDropZoneHeight)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(AppTheme.Spacing.lg)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle.app(AppTheme.Radius.lg).fill(theme.tools.panelSolid))
        .overlay(RoundedRectangle.app(AppTheme.Radius.lg).strokeBorder(theme.tools.hairline, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(CollageSetAsideCopy.groupLabel(count: model.unplaced.count))
    }
}

/// The same in portrait: a strip under the canvas, photos side by side.
private struct CollageSetAsideStrip: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    let photoLibrary: PhotoLibraryService
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                CollageSetAsideTitle(count: model.unplaced.count, countAtTrailingEdge: false)
                Spacer(minLength: AppTheme.Spacing.sm)
                if !dynamicTypeSize.isAccessibilitySize {
                    Text(CollageSetAsideCopy.hint)
                        .font(.footnote)
                        .foregroundStyle(theme.tools.secondaryText)
                        .lineLimit(1)
                }
            }
            HStack(spacing: AppTheme.Spacing.md) {
                ScrollView(.horizontal) {
                    HStack(spacing: AppTheme.Spacing.md) {
                        ForEach(Array(model.unplaced.enumerated()), id: \.element) { index, id in
                            CollageSetAsideThumbnail(
                                model: model,
                                photoLibrary: photoLibrary,
                                assetID: id,
                                position: index + 1,
                                size: CollageMetrics.frameTrayStripThumbnail
                            )
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .fixedSize(horizontal: true, vertical: false)
                CollageSetAsideDropZone(isActive: model.isLiftingCell)
            }
            .frame(minHeight: CollageMetrics.frameTrayStripThumbnail.height)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .padding(.top, AppTheme.Spacing.md)
        // Clear of the home indicator's edge: a held cell let go here must
        // not start a system swipe.
        .padding(.bottom, AppTheme.Spacing.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.tools.panelSolid)
        .overlay(alignment: .top) {
            Hairline(.panelEdge)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(CollageSetAsideCopy.groupLabel(count: model.unplaced.count))
    }
}

private struct CollageSetAsideTitle: View {
    @Environment(\.theme) private var theme
    let count: Int
    /// The panel puts the count at its trailing edge; the strip keeps it
    /// beside the title, its hint taking the rest of the row.
    var countAtTrailingEdge = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.sm) {
            Text("Set Aside", comment: "Collage, iPad: the panel of photos not in a cell")
                .font(.headline)
                .foregroundStyle(.white)
            if countAtTrailingEdge {
                Spacer(minLength: 0)
            }
            Text(count, format: .number)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(theme.tools.secondaryText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A set-aside photo: drag it onto a cell — or, from VoiceOver, the menu
/// or a pointer, put it in the first empty cell.
private struct CollageSetAsideThumbnail: View {
    @Bindable var model: CollageEditorModel
    let photoLibrary: PhotoLibraryService
    let assetID: String
    let position: Int
    let size: CGSize

    private var firstEmptyCell: Int? { model.recipe.cells.firstIndex { $0.isEmpty } }

    var body: some View {
        CollageTrayThumbnail(
            assetID: assetID,
            model: model,
            photoLibrary: photoLibrary,
            size: size,
            label: CollageSetAsideCopy.photoLabel(position: position, count: model.unplaced.count)
        )
        .hoverEffect(.lift)
        .contextMenu {
            Button {
                place()
            } label: {
                Label(CollageSetAsideCopy.placeAction, systemImage: "square.grid.2x2")
            }
            .disabled(firstEmptyCell == nil)
        }
        .accessibilityAction(named: Text(CollageSetAsideCopy.placeAction)) { place() }
    }

    private func place() {
        guard let cell = firstEmptyCell else { return }
        withAnimation(EditorTheme.animation) { model.fillSlot(cell, with: assetID) }
    }
}

/// The dashed target a lifted cell is let go on; lit while one is carried.
private struct CollageSetAsideDropZone: View {
    @Environment(\.theme) private var theme
    let isActive: Bool

    var body: some View {
        let shape = RoundedRectangle.app(AppTheme.Radius.md)
        Text(CollageSetAsideCopy.dropHint)
            .font(.footnote)
            .multilineTextAlignment(.center)
            .foregroundStyle(isActive ? theme.accent : theme.tools.secondaryText)
            .padding(AppTheme.Spacing.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(isActive ? theme.accent.opacity(0.1) : Color.clear))
            .overlay(
                shape.strokeBorder(
                    isActive ? theme.accent : theme.tools.secondaryText.opacity(0.6),
                    style: StrokeStyle(lineWidth: isActive ? 1.5 : 1, dash: [5])
                )
            )
            .allowsHitTesting(false)
            // A drag target only; VoiceOver places photos by the thumbnail's
            // action instead.
            .accessibilityHidden(true)
    }
}

/// A transparent UIKit surface reporting touch-down and touch-up — the
/// press-and-hold a SwiftUI gesture cannot give inside a toolbar item.
private struct CollagePressSurface: UIViewRepresentable {
    let onPressingChanged: (Bool) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pressed(_:)))
        press.minimumPressDuration = 0
        press.allowableMovement = 60
        view.addGestureRecognizer(press)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onPressingChanged = onPressingChanged
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPressingChanged: onPressingChanged) }

    final class Coordinator: NSObject {
        var onPressingChanged: (Bool) -> Void
        init(onPressingChanged: @escaping (Bool) -> Void) { self.onPressingChanged = onPressingChanged }

        @objc func pressed(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began: onPressingChanged(true)
            case .ended, .cancelled, .failed: onPressingChanged(false)
            default: break
            }
        }
    }
}

enum CollageSetAsideCopy {
    static let hint = String(localized: "Not in a cell. Drag one onto a cell to place it.", comment: "Collage, iPad: what the Set Aside panel holds")
    static let dropHint = String(localized: "Drag a cell here to set its photo aside", comment: "Collage, iPad: the drop zone at the foot of the Set Aside panel")
    static let placeAction = String(localized: "Place in Next Empty Cell", comment: "Collage, iPad: put a set-aside photo in the first empty cell (menu and VoiceOver action)")

    static func photoLabel(position: Int, count: Int) -> String {
        String(localized: "Set-aside photo \(position) of \(count)", comment: "Collage, iPad: VoiceOver name of a photo in the Set Aside panel")
    }

    static func groupLabel(count: Int) -> String {
        String(localized: "Set Aside, \(count) photos", comment: "Collage, iPad: VoiceOver name of the Set Aside panel with its count")
    }
}

/// Before and After on the frame's toolbar: held, the canvas shows the bare
/// photos — no seams, no text — and comes back on release (FS-11 §3's
/// hold-to-see-the-original). VoiceOver and the \ key toggle it instead.
/// Never left on: leaving the frame turns it off.
struct CollageBeforeAfterButton: View {
    @Bindable var model: CollageEditorModel

    var body: some View {
        Image(systemName: "square.split.2x1")
            .font(EditorTheme.font(.headline, weight: .medium))
            // Tier D's active state is a white fill under a black glyph,
            // never the accent (DESIGN.md §9): Export… is this screen's one.
            .foregroundStyle(model.isShowingOriginal ? .black : .white)
            .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
            .background(Circle().fill(model.isShowingOriginal ? Color.white : Color.clear).padding(4))
            // A UIKit press, not `onLongPressGesture`: inside a toolbar item
            // (a hosted bar button) the SwiftUI gesture never fired —
            // measured, the canvas stayed as it was for the whole hold.
            .overlay { CollagePressSurface { isPressing in model.isShowingOriginal = isPressing } }
            .hoverEffect(.highlight)
            .onDisappear { model.isShowingOriginal = false }
            .accessibilityElement()
            .accessibilityLabel(Text("Before and After", comment: "Collage, iPad toolbar: hold to see the photos without text and seams"))
            .accessibilityValue(model.isShowingOriginal
                ? Text("Showing the photos only", comment: "Collage Before and After: VoiceOver value while on")
                : Text("Off", comment: "Collage Before and After: VoiceOver value while off"))
            .accessibilityHint(Text("Double-tap to show or hide the text and seams.", comment: "Collage Before and After: VoiceOver hint"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.isShowingOriginal.toggle() }
    }
}
#endif
