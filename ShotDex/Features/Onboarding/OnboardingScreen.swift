import SwiftUI

/// The welcome card shown once (FS-21 §3, boards `*_Onboarding`): what
/// ShotDex does, then Continue — which does **not** ask for Photos access.
/// It goes to the empty library, where Add Photos Library asks (AC-42).
/// Under Continue, the free week and its price (FS-27 §6, AC-28) — words
/// only; no purchase screen ever opens from here.
struct OnboardingScreen: View {
    @Environment(\.theme) private var theme
    /// Set by Continue; `RootTabView` shows the app from then on.
    static let hasContinuedKey = "onboarding.hasContinued"

    /// Also runs on Continue — the DEBUG `-ShotDexOnboarding` demo, whose
    /// sims have long been past the welcome screen, closes through it.
    var onContinue: () -> Void = {}

    @AppStorage(OnboardingScreen.hasContinuedKey) private var hasContinued = false
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.appAccent) private var accent
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let line = OnboardingPurchaseLine.line(for: dependencies.access.state, product: product)
        let compact = sizeClass == .compact
        VStack(spacing: 0) {
            // Scrolls rather than squeezes: at accessibility sizes the four
            // promises did not fit the screen and SwiftUI answered by
            // truncating each one to a single line ending in "…", which is a
            // pre-permission screen that cannot say what it is asking for.
            // `.basedOnSize` keeps it a static screen at normal sizes.
            ScrollView {
                pitch
            }
            .scrollBounceBehavior(.basedOnSize)

            if compact { nextLine.padding(.bottom, AppTheme.Spacing.lg) }
            Button {
                hasContinued = true
                onContinue()
            } label: {
                Text("Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7) // 50pt tall (FS-21 AC-60)
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: continueWidth)
            .padding(.horizontal, 28)
            .padding(.bottom, compact ? (line == nil ? 40 : AppTheme.Spacing.md) : AppTheme.Spacing.sm)
            if !compact {
                nextLine.padding(.bottom, line == nil ? AppTheme.Spacing.xl : AppTheme.Spacing.sm)
            }
            if let line {
                purchaseLine(line)
                    .padding(.bottom, compact ? AppTheme.Spacing.xxl : AppTheme.Spacing.xl)
                    .transition(.opacity)
            }
        }
        // A price that arrives late, or a purchase restored on a reinstall,
        // changes the line: it cross-fades rather than snapping.
        .animation(AppTheme.Motion.standard, value: line)
        .background(theme.page)
        // The price comes back by itself when the connection does (AC-17's
        // rule): tried every 2 s while this screen is up and the line can
        // show, then stops.
        .task(id: line == .noPrice) {
            guard line == .noPrice else { return }
            await dependencies.purchases.keepLoadingProduct()
        }
    }

    /// `7-day free trial. Then $9.99 once…` (AC-28) — shown only when true
    /// (`OnboardingPurchaseLine.line`).
    private func purchaseLine(_ line: OnboardingPurchaseLine) -> some View {
        Text(UnlockCopy.onboarding(line))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            // The pitch column's width: two lines on every device, not one
            // 900pt line across the Duo or an iPad.
            .frame(maxWidth: 560)
            .padding(.horizontal, 28)
    }

    private var product: PurchaseProductState {
        #if DEBUG
        return UnlockDemo.product(dependencies.purchases.product)
        #else
        return dependencies.purchases.product
        #endif
    }

    /// 320 on iPad (FS-21 §3), at most 480 elsewhere (FS-09).
    private var continueWidth: CGFloat {
        UIDevice.current.userInterfaceIdiom == .pad ? 320 : 480
    }

    private var nextLine: some View {
        Text("Next: add your Photos Library, a folder or drive, or a server",
             comment: "Onboarding: under or above Continue")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28)
    }

    private var pitch: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            Image(systemName: "camera.metering.matrix")
                .font(.system(size: 56))
                .foregroundStyle(accent)
                .padding(.bottom, 16)

            Text("ShotDex")
                .font(.largeTitle.bold())
                .padding(.bottom, 32)

            VStack(alignment: .leading, spacing: 22) {
                onboardingRow(
                    icon: "magnifyingglass",
                    title: "Find photos by camera and lens",
                    detail: "Search and filter your library by gear and exposure settings."
                )
                onboardingRow(
                    icon: "chart.bar.xaxis",
                    title: "Explore your most-used gear",
                    detail: "See which bodies, lenses and focal lengths you really use."
                )
                onboardingRow(
                    icon: "arrow.left.arrow.right",
                    title: "Compare focal lengths across sensor sizes",
                    detail: "Full-frame equivalent views across all your cameras."
                )
                onboardingRow(
                    icon: "lock.shield",
                    title: "Your photos stay where they are",
                    detail: "Nothing is copied or moved, and ShotDex never edits file contents. Photos leave this \(UIDevice.current.model) only when you upload them to a server you set up."
                )
            }
            // One readable column on a wide screen (DI board: ~560pt), not
            // rows across the Duo's 951pt or an iPad's 1376pt.
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, 28)

            Spacer(minLength: 24)
        }
        .frame(maxWidth: .infinity)
    }

    private func onboardingRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(accent)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    OnboardingScreen()
        .environment(AppDependencies.preview())
}
