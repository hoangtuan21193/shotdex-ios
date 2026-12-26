import SwiftUI

/// A segmented row drawn like the board's (pressed fill on the one chosen).
struct MacEditorSegments<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let id: String
    var marked: (Option) -> Bool = { _ in false }
    /// A segment that cannot be chosen here: dimmed and off.
    var isUnavailable: (Option) -> Bool = { _ in false }
    let title: (Option) -> String

    init(options: [Option], selection: Binding<Option>, id: String, marked: @escaping (Option) -> Bool = { _ in false },
         isUnavailable: @escaping (Option) -> Bool = { _ in false },
         title: @escaping (Option) -> String) {
        self.options = options
        _selection = selection
        self.id = id
        self.marked = marked
        self.isUnavailable = isUnavailable
        self.title = title
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let isOn = option == selection
                Button { selection = option } label: {
                    Text(title(option) + (marked(option) ? " •" : ""))
                        .font(.system(size: 12, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? MacTheme.Editor.label : MacTheme.Editor.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 18)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: MacTheme.Editor.segmentRadius).fill(MacTheme.Editor.segmentOn)
                                    .shadow(color: .black.opacity(0.5), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isUnavailable(option))
                .opacity(isUnavailable(option) ? 0.4 : 1)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("\(id).\(title(option))")
            }
        }
        .padding(2)
        .background(MacTheme.Editor.segmentTrack, in: RoundedRectangle(cornerRadius: MacTheme.Editor.controlRadius))
        .overlay(RoundedRectangle(cornerRadius: MacTheme.Editor.controlRadius).strokeBorder(MacTheme.Editor.hairline))
    }
}
