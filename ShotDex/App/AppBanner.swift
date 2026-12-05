import Observation
import SwiftUI

extension View {
    /// Shows the app banner above `bottomInset`. Every full-screen surface
    /// hosts it; a cover keeps the hosts below it alive, so only the host
    /// that appeared last — the one on top — draws it. `dark` is tier D, the
    /// editor.
    func appBannerHost(_ model: AppBannerModel, bottomInset: CGFloat, dark: Bool = false) -> some View {
        modifier(AppBannerHost(model: model, bottomInset: bottomInset, dark: dark))
    }
}

private struct AppBannerHost: ViewModifier {
    @Bindable var model: AppBannerModel
    let bottomInset: CGFloat
    let dark: Bool
    @State private var id = UUID()

    func body(content: Content) -> some View {
        let isTop = model.isTop(id)
        content
            .overlay(alignment: .bottom) {
                if isTop, let banner = model.current {
                    ActionToast(text: banner.text, actionTitle: banner.actionTitle, dark: dark) {
                        model.performAction()
                    }
                    .padding(.bottom, bottomInset)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: banner.id) {
                        // A host that stops drawing (another surface came
                        // up over it) cancels this; the banner moves to the
                        // new top host and starts its time again there.
                        do { try await Task.sleep(for: banner.duration) } catch { return }
                        withAnimation(AppTheme.Motion.standard) { model.expire(banner.id) }
                    }
                }
            }
            .animation(AppTheme.Motion.standard, value: model.current)
            .sheet(isPresented: Binding(
                get: { isTop && model.presentedReport != nil },
                set: { if !$0 { model.presentedReport = nil } }
            )) {
                if let report = model.presentedReport {
                    ReceivedReportSheet(report: report) { model.presentedReport = nil }
                }
            }
            .onAppear { model.appear(id) }
            .onDisappear { model.disappear(id) }
    }
}

/// A brief capsule confirming something that leaves no visible trace, with
/// an optional button — Undo, Details.
struct ActionToast: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let text: String
    var actionTitle: String?
    var dark = false
    /// A leading glyph for a toast that reports a state change rather than
    /// confirming an action (`External Display Disconnected`).
    var systemImage: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.medium))
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.subheadline.weight(.medium))
                // Six: a delete's banner says what went, what it freed and
                // where it is (FS-06.06b §3), plus a line each for albums and
                // for rating/caption/keywords that could not be inherited
                // (AC-D12) — next to Open Photos that is five lines, and the
                // last one was cut at four (row 13b). No cap at accessibility
                // sizes, where those five lines need a dozen.
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 6)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle {
                Hairline(dark ? .toolRule : .rule, axis: .vertical)
                    .frame(height: 18)
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
            }
        }
        .foregroundStyle(dark ? Color.white : Color.primary)
        .padding(.horizontal, AppTheme.Spacing.xl)
        .padding(.vertical, AppTheme.Spacing.sm)
        .frame(minHeight: AppTheme.Size.minTouch)
        .modifier(ActionToastBackground(dark: dark))
        .padding(.horizontal, AppTheme.Size.screenMargin)
        .allowsHitTesting(actionTitle != nil)
        .accessibilityElement(children: .combine)
        // No blank-named action in the rotor for a banner without a button.
        .accessibilityActions {
            if let actionTitle { Button(actionTitle, action: action) }
        }
    }
}

private struct ActionToastBackground: ViewModifier {
    let dark: Bool
    /// The floating-bar radius: a capsule at one line (44pt), a rounded
    /// rectangle once a delete's banner runs to five lines — a capsule that
    /// tall bulges and its ends clip the text (row 13b review).
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: AppTheme.Radius.xl, style: .continuous)
    }

    func body(content: Content) -> some View {
        if dark {
            content.editorGlass(shape)
        } else {
            content.glassBackground(shape)
        }
    }
}
