import SwiftUI

/// The phone editor's six tools (FS-03.13a §4), fixed, never scrolling.
/// Presets and Edit switch in place; the other four are tools you enter and
/// leave with ✕ or ✓.
enum EditorTool: String, CaseIterable, Identifiable, Sendable {
    case presets, edit, transform, mask, heal, markup

    var id: String { rawValue }

    /// The names on the bar (FS-21 Q5, AC-54): Adjust and Crop, the words
    /// Photos uses, on every device — the cases keep their old names.
    var title: String {
        switch self {
        case .presets: String(localized: "Presets", comment: "Editor tool")
        case .edit: String(localized: "Adjust", comment: "Editor tool: the adjustment list (Light, Color…)")
        case .transform: String(localized: "Crop", comment: "Editor tool: crop, straighten and perspective")
        case .mask: String(localized: "Mask", comment: "Editor tool")
        case .heal: String(localized: "Heal", comment: "Editor tool")
        case .markup: String(localized: "Markup", comment: "Editor tool")
        }
    }

    var systemImage: String {
        switch self {
        case .presets: "camera.filters"
        case .edit: "slider.horizontal.3"
        case .transform: "crop.rotate"
        case .mask: "circle.dashed"
        case .heal: "bandage"
        case .markup: "pencil.tip.crop.circle"
        }
    }

    /// Entered with ✕ · name · ✓ rather than switched to.
    var isSession: Bool {
        switch self {
        case .presets, .edit: false
        case .transform, .mask, .heal, .markup: true
        }
    }

    /// The tool a group belongs to — which cell is lit.
    static func tool(for group: EditorGroup) -> EditorTool {
        switch group {
        case .presets: .presets
        case .cropGeometry, .geo: .transform
        case .mask: .mask
        case .heal: .heal
        case .markup: .markup
        default: .edit
        }
    }

    /// The group a tool opens; Edit goes back to where its list was.
    func group(editListGroup: EditorGroup?) -> EditorGroup {
        switch self {
        case .presets: .presets
        case .edit: editListGroup ?? .light
        case .transform: .cropGeometry
        case .mask: .mask
        case .heal: .heal
        case .markup: .markup
        }
    }
}

/// The 54pt bar under the panel: six equal cells, or — inside a tool —
/// ✕ · the tool's name · ✓ (FS-03.13a §5).
struct EditorToolBar: View {
    let current: EditorTool
    /// A tool inside a tool — Curve, opened from Edit or a mask — shows its
    /// own ✕ · name · ✓.
    var sessionTitle: String?
    let select: (EditorTool) -> Void
    let cancel: () -> Void
    let apply: () -> Void

    var body: some View {
        if current.isSession || sessionTitle != nil {
            sessionBar
        } else {
            tools
        }
    }

    private var tools: some View {
        HStack(spacing: 0) {
            ForEach(EditorTool.allCases) { tool in
                let isSelected = tool == current
                Button {
                    select(tool)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tool.systemImage)
                            .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                            .frame(height: 22)
                        Text(tool.title)
                            .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Capsule()
                            .fill(isSelected ? Color.white : .clear)
                            .frame(width: 16, height: 2)
                    }
                    .foregroundStyle(isSelected ? Color.white : EditorTheme.glyphIdle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tool.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var sessionBar: some View {
        HStack(spacing: 0) {
            Button(action: cancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.white.opacity(0.1), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel")
            Spacer(minLength: 8)
            Text(sessionTitle ?? current.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button(action: apply) {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 42, height: 38)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Apply")
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
    }
}

/// The six tools as a 56pt column beside the Duo cover's vertical bar
/// (FS-03.17c §2, DESIGN.md §10.1b: the editor's column sits *beside* the
/// 84pt strip, never in it). Cells from the top, 52×54 with a 16×2 mark under
/// the open one; Save at the foot. Inside a tool the cells stay — the open one
/// lit, the rest dimmed and inert (D10) — and ✕ over ✓, two 44pt discs, take
/// Save's place at the foot.
struct EditorToolColumn<Save: View>: View {
    let current: EditorTool
    /// Curve, from Edit or a mask: a tool inside a tool.
    var isInSubTool = false
    let select: (EditorTool) -> Void
    let cancel: () -> Void
    let apply: () -> Void
    @ViewBuilder let save: () -> Save

    static var width: CGFloat { 56 }
    static var cellSize: CGSize { CGSize(width: 52, height: 54) }
    /// Save's drawn disc (DC boards); its target is 44×44 around it.
    static var saveDiscSide: CGFloat { 36 }
    /// ✕ and ✓ inside a tool: drawn at the 44pt touch size (FS-03.17c §2).
    static var sessionDiscSide: CGFloat { AppTheme.Size.minTouch }
    /// Air under the foot control, above the home indicator's inset.
    static var footInset: CGFloat { AppTheme.Spacing.lg }

    /// ✕ above ✓ at the foot: 12, so a reach for one does not land on the other.
    static var sessionSpacing: CGFloat { AppTheme.Spacing.md }

    /// A session (Transform, Mask, Heal, Markup) or Curve inside Edit or a
    /// mask: the cells go inert and ✕ / ✓ take Save's place.
    static func isInTool(current: EditorTool, isInSubTool: Bool) -> Bool {
        current.isSession || isInSubTool
    }

    private var isInTool: Bool { Self.isInTool(current: current, isInSubTool: isInSubTool) }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(EditorTool.allCases) { tool in
                cell(tool)
            }
            Spacer(minLength: AppTheme.Spacing.md)
            if isInTool {
                sessionControls
            } else {
                // Save arrives with a 44×44 frame around its 36 disc
                // (`minimumHitTarget(drawnSide:)`).
                save()
            }
        }
        .padding(.top, AppTheme.Spacing.sm)
        .padding(.bottom, Self.footInset)
        .frame(width: Self.width)
        // One stop for the rotor; the band and photo come first in reading
        // order, the tools and their ✕ / ✓ after the list, as before.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Tools"))
    }

    private func cell(_ tool: EditorTool) -> some View {
        let isSelected = tool == current
        // Inside a tool only the open one is lit; the others are dimmed and
        // do not take a tap — leave with ✕ or ✓ first (FS-03.17c §2, D10).
        let idle = isInTool ? EditorTheme.glyphDisabled : EditorTheme.glyphIdle
        return Button {
            // Guarded here too: VoiceOver activates a button whatever its hit
            // testing says.
            if !isInTool { select(tool) }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tool.systemImage)
                    .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
                    .frame(height: 22)
                Text(tool.title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Capsule()
                    .fill(isSelected ? Color.white : .clear)
                    .frame(width: 16, height: 2)
            }
            .foregroundStyle(isSelected ? Color.white : idle)
            .frame(width: Self.cellSize.width, height: Self.cellSize.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isInTool)
        // The others say "dimmed"; the open one stays readable and says which
        // tool is open — Curve by name, since its lit cell is Edit's.
        .disabled(isInTool && !isSelected)
        .accessibilityLabel(tool.title)
        .accessibilityValue(isSelected && isInSubTool ? Text("Curve") : Text(verbatim: ""))
        .accessibilityAddTraits(isSelected ? (isInTool ? [.isSelected, .isHeader] : .isSelected) : [])
        .accessibilityRemoveTraits(isInTool && isSelected ? .isButton : [])
    }

    private var sessionControls: some View {
        let side = Self.sessionDiscSide
        return VStack(spacing: Self.sessionSpacing) {
            Button(action: cancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: side, height: side)
                    .background { Color.clear.editorGlass(Circle()) }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel")
            // Active in the photo editor is white with a black glyph
            // (DESIGN.md §9): accent stays on Save alone.
            Button(action: apply) {
                Image(systemName: "checkmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: side, height: side)
                    .background(Color.white, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Apply")
        }
    }
}

/// Reports the window's safe-area insets — the Duo cover's 84pt rail is one a
/// view laid out inside the safe area cannot see from its own geometry.
struct EditorWindowInsetsReader: UIViewRepresentable {
    let onChange: (UIEdgeInsets) -> Void

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = onChange
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: ReaderView, context: Context) {
        uiView.onChange = onChange
    }

    final class ReaderView: UIView {
        var onChange: ((UIEdgeInsets) -> Void)?
        private var last: UIEdgeInsets?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        private func report() {
            guard let insets = window?.safeAreaInsets, insets != last else { return }
            last = insets
            let onChange = onChange
            DispatchQueue.main.async { onChange?(insets) }
        }
    }
}
