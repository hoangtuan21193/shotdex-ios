import SwiftUI

/// Top-leading toolbar button shared by the tab root screens; opens Settings.
struct SettingsButton: View {
    @Environment(AppNavigation.self) private var navigation
    /// Inside the iPad frame the gear lives at the top of the sidebar
    /// (FS-21.01 §2), so a screen's own copy steps aside.
    @Environment(\.shellContext) private var shellContext
    var body: some View {
        // The sidebar is outside the content's environment, so its gear
        // always draws.
        if shellContext == nil {
            button
        }
    }

    private var button: some View {
        Button {
            navigation.isSettingsSheetPresented = true
        } label: {
            Image(systemName: "gearshape")
        }
        // Monochrome like every other chrome glyph — the accent is reserved for
        // active/selected state (DESIGN §10.6).
        .tint(.primary)
        .accessibilityLabel("Settings")
    }
}

extension View {
    /// Presents Settings as a full screen.
    ///
    /// It used to be a bottom sheet at medium/large detents, matching the
    /// photo-detail metadata panel. It outgrew that: the screen now carries
    /// ten sections and four widget editors, and a widget editor is a preview
    /// that has to be dragged and pinched — a sheet that can be dragged away
    /// by the same finger is the wrong container for it.
    ///
    /// The navigation container is **inside** `SettingsScreen`, because which
    /// one it is depends on the size class: a stack on a phone, a
    /// `NavigationSplitView` at regular width (`DESIGN.md` §10.1f). Wrapping a
    /// stack around it here would nest the two.
    func settingsSheet(isPresented: Binding<Bool>, libraryModel: LibraryModel?) -> some View {
        fullScreenCover(isPresented: isPresented) {
            SettingsScreen(libraryModel: libraryModel)
                // The system's own colours in Settings, not the app's amber:
                // text buttons in the system tint, switches in system green
                // (FS-21 AC-36, FS-08.01b AC-9). Named outright: `nil` falls
                // back to the window's tint, which the app sets to amber.
                // Done is the one exception — the screen's primary action in
                // the accent (DESIGN §3.1), tinted on the button itself.
                .tint(Color(.systemBlue))
                .toggleStyle(SystemSwitchToggleStyle())
        }
    }
}

/// A switch in the system's green, whatever tint the screen around it has —
/// Settings draws its text buttons in the system tint and its switches green
/// (FS-08.01b AC-9).
struct SystemSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(Color(.systemGreen))
    }
}
