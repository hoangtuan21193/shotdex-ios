import SwiftUI

// iOS only, like `ToolCellLabel`: `EditorTheme` is not in the Mac target.
#if os(iOS)

/// The tier-D segmented control, first drawn for the iPad's Mac-style
/// Video Studio chrome (FS-12.03b §1) and shared with the photo editor's
/// Upright row (editor-look D4): a
/// 36pt track on white 8 %, radius 12, buttons 32 tall in it, 2 apart and
/// 2 in, the chosen one raised on white 20 % with a soft shadow; labels 15,
/// semibold when chosen. The pool's tabs, its Media sources.
struct ToolSegmented<Value: Hashable>: View {
    let items: [(Value, String, String)]
    @Binding var selection: Value
    let label: Text
    /// Choices drawn dim and refused — 4K without 4K clips — with what
    /// VoiceOver says for them instead of the title.
    var disabled: [Value: String] = [:]
    /// The label size: 15 in Video Studio's desk; the photo editor's six
    /// Upright modes in a 370pt phone row take 12, its chips' size.
    var labelStep: EditorTheme.Step = .subhead

    static var height: CGFloat { 36 }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.2) { value, title, identifier in
                let isOn = value == selection
                let refusal = disabled[value]
                Button {
                    selection = value
                } label: {
                    Text(title)
                        .font(EditorTheme.font(labelStep, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background {
                            if isOn {
                                RoundedRectangle.app(AppTheme.Size.toolCellRadius)
                                    .fill(Color.white.opacity(0.20))
                                    .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                        .opacity(refusal == nil ? 1 : 0.35)
                }
                .buttonStyle(.plain)
                .disabled(refusal != nil)
                .accessibilityLabel(Text(verbatim: refusal ?? title))
                // A stable handle for the UI driver: "Text" and "Music" also
                // name a timeline lane and an add-button.
                .accessibilityIdentifier(identifier)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous).fill(Color.white.opacity(0.08)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

#endif
