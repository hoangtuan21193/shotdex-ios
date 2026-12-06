import SwiftUI
import Testing
import UIKit
@testable import ShotDex

/// `Theme.darkroom` is the shipping look: these pin every role to the value
/// it drew before the theme became one switchable value, so moving a screen
/// onto the theme can never change a pixel.
struct ThemeTests {
    private struct RGBA: Equatable, CustomStringConvertible {
        var r, g, b, a: Int
        var description: String { "(\(r), \(g), \(b), \(a))" }
    }

    /// The colour as 8-bit RGBA, resolved in dark mode.
    private func rgba(_ color: Color) -> RGBA {
        let ui = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return RGBA(r: Int((r * 255).rounded()), g: Int((g * 255).rounded()),
                    b: Int((b * 255).rounded()), a: Int((a * 255).rounded()))
    }

    private func white(_ level: Double, _ alpha: Double = 1) -> RGBA {
        let v = Int((level * 255).rounded())
        return RGBA(r: v, g: v, b: v, a: Int((alpha * 255).rounded()))
    }

    @Test func darkroomBrowsingRoles() {
        let theme = Theme.darkroom
        #expect(rgba(theme.page) == RGBA(r: 11, g: 11, b: 12, a: 255))
        #expect(rgba(theme.surface) == RGBA(r: 28, g: 28, b: 30, a: 255))
        #expect(rgba(theme.raised) == RGBA(r: 42, g: 42, b: 45, a: 255))
        #expect(rgba(theme.hairline) == white(1, 0.1))
        #expect(theme.hairlineWidth == 1)
        // The dark system label colours, as literals so a change shows.
        #expect(rgba(theme.textPrimary) == RGBA(r: 255, g: 255, b: 255, a: 255))
        #expect(rgba(theme.textSecondary) == RGBA(r: 235, g: 235, b: 245, a: 153))
        #expect(rgba(theme.textTertiary) == RGBA(r: 235, g: 235, b: 245, a: 76))
        #expect(rgba(theme.fill) == RGBA(r: 118, g: 118, b: 128, a: 61))
        #expect(rgba(theme.fillStrong) == RGBA(r: 120, g: 120, b: 128, a: 82))
        #expect(rgba(theme.overlayPill) == white(0, 0.55))
        #expect(rgba(theme.accent) == RGBA(r: 235, g: 149, b: 38, a: 255))
        // Status roles: muted on purpose (darkroom-18i D1), not the system hues.
        #expect(rgba(theme.success) == RGBA(r: 0x7F, g: 0xC7, b: 0x8E, a: 255))
        #expect(rgba(theme.warning) == RGBA(r: 0xE8, g: 0xC2, b: 0x5A, a: 255))
        #expect(rgba(theme.danger) == RGBA(r: 0xEF, g: 0x6F, b: 0x63, a: 255))
        #expect(rgba(theme.accentFill) == RGBA(r: 235, g: 149, b: 38, a: 255))
        #expect(rgba(theme.onAccentFill) == white(0))
        #expect(rgba(theme.selection) == rgba(theme.accent))
        #expect(theme.selectionWidth == 2)
        #expect(theme.colorScheme == .dark)
        #expect(theme.readoutDesign == .monospaced)
        #expect(theme.labelTracking == 1.2)
        #expect(theme.labelTrackingTight == 0.6)
    }

    @Test func darkroomToolsPalette() {
        let tools = Theme.darkroom.tools
        let expected: [(String, Color, RGBA)] = [
            ("background", tools.background, white(0)),
            ("panel", tools.panel, white(0.055)),
            ("panelSolid", tools.panelSolid, RGBA(r: 15, g: 16, b: 18, a: 255)),
            ("panelTopHairline", tools.panelTopHairline, white(1, 0.10)),
            ("panelDivider", tools.panelDivider, white(1, 0.07)),
            ("stickyHeader", tools.stickyHeader, white(0.078)),
            ("control", tools.control, white(0.11)),
            ("sliderTrack", tools.sliderTrack, white(0.165)),
            ("hairline", tools.hairline, white(1, 0.09)),
            ("trackBorder", tools.trackBorder, white(1, 0.12)),
            ("trackChip", tools.trackChip, white(1, 0.08)),
            ("emptyLane", tools.emptyLane, white(1, 0.04)),
            ("overviewClip", tools.overviewClip, white(1, 0.22)),
            ("overviewWindow", tools.overviewWindow, white(1, 0.5)),
            ("meterPeak", tools.meterPeak, white(1, 0.75)),
            ("rulerPlate", tools.rulerPlate, white(0, 0.55)),
            ("rulerMajorTick", tools.rulerMajorTick, white(1, 0.75)),
            ("rulerMinorTick", tools.rulerMinorTick, white(1, 0.4)),
            ("cropGridLine", tools.cropGridLine, white(1, 0.28)),
            ("cropDim", tools.cropDim, white(0, 0.58)),
            ("rulerValueShadow", tools.rulerValueShadow, white(0, 0.8)),
            ("secondaryText", tools.secondaryText, white(1, 0.55)),
            ("dimText", tools.dimText, white(1, 0.35)),
            ("glyphDisabled", tools.glyphDisabled, white(1, 0.28)),
            ("glyphIdle", tools.glyphIdle, white(1, 0.38)),
            ("panelText", tools.panelText, white(1, 0.6)),
            ("panelHint", tools.panelHint, white(1, 0.32)),
            ("sliderFill", tools.sliderFill, white(1, 0.5)),
            ("sliderNotch", tools.sliderNotch, white(1, 0.22)),
            ("sliderNeutralTrack", tools.sliderNeutralTrack, white(1, 0.14)),
            ("chipSelected", tools.chipSelected, white(1, 0.2)),
            ("chipIdle", tools.chipIdle, white(1, 0.06)),
            ("sidebarScrim", tools.sidebarScrim, white(0, 0.35)),
            ("maskRow", tools.maskRow, white(0.102)),
            ("activeRow", tools.activeRow, RGBA(r: 235, g: 149, b: 38, a: 26)),
            ("glass", tools.glass, white(0.07, 0.6)),
            ("sidebarGlass", tools.sidebarGlass, RGBA(r: 22, g: 22, b: 24, a: 235)),
            ("sheet", tools.sheet, RGBA(r: 42, g: 42, b: 45, a: 255)),
            ("glassLight", tools.glassLight, white(0.05, 0.12)),
            ("glassStroke", tools.glassStroke, white(1, 0.16)),
        ]
        for (name, color, value) in expected {
            #expect(rgba(color) == value, "\(name)")
        }
    }

    /// The DEBUG theme exists to make anything hard-coded stand out, so it
    /// must actually differ where a screen would show it.
    @Test func debugLightDiffersOnEverySurface() {
        let dark = Theme.darkroom, light = Theme.debugLight
        #expect(light.colorScheme == .light)
        #expect(rgba(light.page) != rgba(dark.page))
        #expect(rgba(light.surface) != rgba(dark.surface))
        #expect(rgba(light.hairline) != rgba(dark.hairline))
        #expect(rgba(light.tools.panelSolid) != rgba(dark.tools.panelSolid))
    }

    @Test func everyThemeIsNamed() {
        for id in Theme.ID.allCases {
            #expect(Theme.named(id).id == id)
        }
    }
}
