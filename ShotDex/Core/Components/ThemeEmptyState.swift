import SwiftUI

/// The one empty state: a glyph, a title, a line of why, and at most one
/// way out (DESIGN.md empty state, D3). It is `ContentUnavailableView` —
/// the system's layout, sizes and VoiceOver grouping — behind a name the
/// app owns, so a theme or a design change lands here and not at fifty call
/// sites. The initialisers mirror `ContentUnavailableView`'s; use it
/// wherever a list, grid or search has nothing to show. A searching
/// field's "no results" stays `ContentUnavailableView.search`.
///
/// The way out is a button styled by the caller: at most one
/// `.borderedProminent` (`.controlSize(.large)`), plus at most one neutral
/// `.bordered` beside it. It takes the tint of the screen it sits in — the
/// app's accent from the root, the system tint inside Settings — so the
/// state sets none of its own.
struct ThemeEmptyState<LabelContent: View, Description: View, Actions: View>: View {
    private let label: LabelContent
    private let description: Description
    private let actions: Actions

    init(@ViewBuilder label: () -> LabelContent,
         @ViewBuilder description: () -> Description,
         @ViewBuilder actions: () -> Actions) {
        self.label = label()
        self.description = description()
        self.actions = actions()
    }

    var body: some View {
        ContentUnavailableView {
            label
        } description: {
            description
        } actions: {
            actions
        }
    }
}

extension ThemeEmptyState where Actions == EmptyView {
    init(@ViewBuilder label: () -> LabelContent, @ViewBuilder description: () -> Description) {
        self.init(label: label, description: description, actions: { EmptyView() })
    }
}

extension ThemeEmptyState where Description == EmptyView {
    init(@ViewBuilder label: () -> LabelContent, @ViewBuilder actions: () -> Actions) {
        self.init(label: label, description: { EmptyView() }, actions: actions)
    }
}

extension ThemeEmptyState where Description == EmptyView, Actions == EmptyView {
    init(@ViewBuilder label: () -> LabelContent) {
        self.init(label: label, description: { EmptyView() }, actions: { EmptyView() })
    }
}

extension ThemeEmptyState where LabelContent == Label<Text, Image>, Description == Text?, Actions == EmptyView {
    init(_ title: LocalizedStringKey, systemImage: String, description: Text? = nil) {
        self.init(label: { Label(title, systemImage: systemImage) }, description: { description },
                  actions: { EmptyView() })
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, systemImage: String, description: Text? = nil) {
        self.init(label: { Label(title, systemImage: systemImage) }, description: { description },
                  actions: { EmptyView() })
    }
}
