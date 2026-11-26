#if os(iOS)
import SwiftUI

extension View {
    /// Presents the Unlock sheet (FS-27 §6): a page sheet on the iPhone and
    /// the Duo's cover (board `PH_Unlock`), a 700×560 form sheet on the iPad
    /// (`IP_Unlock`) and the Duo's inner display (`DI_Unlock`).
    func unlockSheet(item: Binding<UnlockRequest?>) -> some View {
        sheet(item: item) { request in
            UnlockSheetHost(request: request)
        }
    }
}

extension View {
    /// The small lock in the top-trailing corner of a paid button (FS-27 §5
    /// "Nói trước khi bấm": the button is never dimmed; boards `PH01_Edit`,
    /// `P1_Main` … `locked`): 14pt, 3pt outside the corner.
    func unlockDot(_ isShown: Bool) -> some View {
        overlay(alignment: .topTrailing) {
            if isShown {
                UnlockDot().offset(x: 3, y: -3).allowsHitTesting(false)
            }
        }
        .modifier(UnlockDotValue(isShown: isShown))
    }
}

/// VoiceOver hears `Requires ShotDex Unlock` on the button while the dot is
/// there; otherwise the button keeps its own value.
private struct UnlockDotValue: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        if isShown {
            content.accessibilityValue(Text(verbatim: UnlockCopy.requiresUnlock))
        } else {
            content
        }
    }
}

/// The 14pt lock mark of `unlockDot` — VoiceOver reads it on the button it
/// sits on, as part of that button's value.
struct UnlockDot: View {
    var body: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 14, height: 14)
            .background(Color(white: 0.11), in: Circle())
            .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

extension View {
    /// The banner `ShotDex Unlock was refunded.`, once per refund (FS-27 §5,
    /// AC-8) — whenever the access state turns `refunded`, at launch included.
    func refundNotice(access: AccessStore, banner: AppBannerModel) -> some View {
        // On the state and on the first StoreKit read: a remembered `revoked`
        // confirmed by the read leaves the state as it was.
        onChange(of: RefundNoticeTrigger(state: access.state, isChecked: access.purchases.hasCheckedEntitlement),
                 initial: true) { _, _ in
            if access.takeRefundNotice() {
                banner.show(UnlockCopy.refunded, readingTime: .seconds(4))
            }
        }
    }
}

private struct RefundNoticeTrigger: Equatable {
    let state: AccessState
    let isChecked: Bool
}

extension View {
    /// The free week's two reminders (FS-27 §5, AC-29): `Your free trial ends
    /// tomorrow.` once, and the Unlock sheet in its `offer` state once on
    /// the first open after the week. Never while the person is in the
    /// middle of something — a viewer, the editor, any sheet or alert,
    /// selecting, another banner: it waits for them to come back to the
    /// app's own screens, and is marked shown only as it shows.
    func trialReminders(access: AccessStore, banner: AppBannerModel, navigation: AppNavigation) -> some View {
        modifier(TrialReminderHost(access: access, banner: banner, navigation: navigation))
    }
}

private struct TrialReminderHost: ViewModifier {
    let access: AccessStore
    let banner: AppBannerModel
    let navigation: AppNavigation
    @Environment(\.scenePhase) private var scenePhase
    /// This window's scene: another window's sheet (Stage Manager, the
    /// external display) neither blocks this one nor is where it shows.
    @State private var scene = WindowSceneBox()

    /// Four seconds, like the refund banner; DEBUG `-ShotDexStickyReminder`
    /// holds it for a UI script's dump and screenshot.
    private static var bannerTime: Duration {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ShotDexStickyReminder") { return .seconds(3600) }
        #endif
        return .seconds(4)
    }

    func body(content: Content) -> some View {
        let trigger = TrialReminderTrigger(state: access.state, isChecked: access.purchases.hasCheckedEntitlement,
                                           isActive: scenePhase == .active)
        content
            .background(WindowSceneReader(box: scene))
            .task(id: trigger) {
                guard trigger.isActive else { return }
                // Never the instant the app comes forward, a viewer closes or
                // a selection ends: one pacing with the Mac (row 29k).
                await TrialReminderPacing.run(due: { access.dueReminder() }, isIdle: { isIdle },
                                              show: { try await show($0) })
            }
    }

    /// Shows it and marks it shown. The banner counts once it has been up a
    /// moment, or when the wait is cancelled while it is up: another banner
    /// can replace it (there is no queue), and then it is still due and the
    /// loop tries again.
    private func show(_ reminder: TrialReminder) async throws -> Bool {
        switch reminder {
        case .endsTomorrow:
            banner.show(UnlockCopy.endsTomorrow, readingTime: Self.bannerTime)
            do {
                try await Task.sleep(for: TrialReminderPacing.settle)
            } catch {
                // Cancelled while it is up (the app went to the background):
                // it was on screen, so it does not come back.
                if banner.current?.text == UnlockCopy.endsTomorrow { access.markReminderShown(.endsTomorrow) }
                throw error
            }
            guard banner.current?.text == UnlockCopy.endsTomorrow else { return false }
            access.markReminderShown(.endsTomorrow)
            return true
        case .weekEnded:
            access.markReminderShown(.weekEnded)
            navigation.unlockRequest = UnlockRequest(prompt: .reminder)
            return true
        }
    }

    /// Nothing is in the way: no sheet, cover or alert over this window's own
    /// screens (a viewer and the editor are covers), not selecting, no other
    /// banner up, no Unlock sheet already asked for, and not on the search
    /// tab — iOS 26 drops a sheet presented over it.
    private var isIdle: Bool {
        guard navigation.unlockRequest == nil, navigation.selectionBar == nil, banner.current == nil,
              navigation.selectedTab != .search,
              let scene = scene.value, scene.activationState == .foregroundActive else { return false }
        return !scene.windows.contains { $0.rootViewController?.presentedViewController != nil }
    }
}

/// The window scene a view is in, read once it is in a window.
@MainActor
private final class WindowSceneBox {
    weak var value: UIWindowScene?
}

private struct WindowSceneReader: UIViewRepresentable {
    let box: WindowSceneBox

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.box = box
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.box = box
        box.value = view.window?.windowScene
    }

    final class ReaderView: UIView {
        var box: WindowSceneBox?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            box?.value = window?.windowScene
        }
    }
}

private struct TrialReminderTrigger: Equatable {
    let state: AccessState
    let isChecked: Bool
    let isActive: Bool
}

/// Builds the sheet's model from the composition root and sizes the sheet.
private struct UnlockSheetHost: View {
    let request: UnlockRequest
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        UnlockSheet(request: request, access: dependencies.access)
            // Any Unlock sheet after the week is the offer: a gate's sheet
            // uses up the reminder, so it does not open again once closed.
            .onAppear { dependencies.access.unlockSheetShown() }
            // The week can end, or the purchase read land, while it is open.
            .onDisappear { dependencies.access.unlockSheetShown() }
            // Only an iPad gets the 700×560 form sheet. A phone — the Duo's
            // inner display included, which reports a regular width — always
            // shows the system page sheet whatever size is asked for, so the
            // content fills it rather than a fixed frame cut at the sides.
            .modifier(UnlockSheetSizing(isRegular: horizontalSizeClass == .regular
                                        && UIDevice.current.userInterfaceIdiom == .pad))
    }
}

/// 700×560 at regular width; the system page sheet otherwise. One view
/// structure for both, so a size-class change (Split View, Stage Manager,
/// the Duo folding) resizes the sheet instead of rebuilding it. Before
/// iOS 18 there is no fitted sizing: the system form sheet keeps its own
/// size and the sheet picks its layout from the width it gets.
private struct UnlockSheetSizing: ViewModifier {
    let isRegular: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .frame(width: isRegular ? UnlockSheetMetrics.formSize.width : nil,
                       height: isRegular ? UnlockSheetMetrics.formSize.height : nil)
                .presentationSizing(.fitted)
        } else {
            content
        }
    }
}

/// The boards' geometry, named — none of it is a spacing token on its own.
enum UnlockSheetMetrics {
    /// `IP_Unlock` / `DI_Unlock`: fits IPAD_STYLE's 700×640 ceiling and the
    /// Duo's 669pt-tall inner display.
    static let formSize = CGSize(width: 700, height: 560)
    static let appMark: CGFloat = 56
    static let appMarkRadius: CGFloat = 13
    /// Close button: a 44 glass circle 16 from the left, 12 from the top.
    static let closeInset = EdgeInsets(top: 12, leading: 16, bottom: 0, trailing: 0)
    // Phone (`PH_Unlock`), from the sheet's top edge.
    static let phoneMarkTop: CGFloat = 20
    /// Mark bottom (76) to the title (86).
    static let markToTitle: CGFloat = 10
    /// Title box bottom (120) to the subtitle (122).
    static let titleToSubtitle: CGFloat = 2
    // Two columns (`IP_Unlock` / `DI_Unlock`).
    static let columnTop: CGFloat = 64
    static let leftColumnWidth: CGFloat = 280
    static let rightColumnWidth: CGFloat = 348
    /// The right column may give up to 48pt: the Duo's inner display is a
    /// phone, so its sheet is the system page sheet (measured 652 wide), not the
    /// 700 form sheet the board draws.
    static let rightColumnMinWidth: CGFloat = 290
    /// The narrowest sheet that still takes two columns.
    static var twoColumnMinWidth: CGFloat {
        leftColumnWidth + rightColumnMinWidth + columnGap + 2 * AppTheme.Spacing.xxl
    }
    static let columnGap: CGFloat = 24
    /// The thank-you block's top in the right column (150).
    static let thankYouTop: CGFloat = 150
    /// The thank-you block's top under the phone's subtitle (200).
    static let phoneThankYouTop: CGFloat = 200
    static let checkCircle: CGFloat = 72
    /// Card body inset: 10 above and below, 16 at the sides.
    static let cardPadding = EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
    /// Card icon (20) plus its gap (10): where the second line starts.
    static let cardTextIndent: CGFloat = 30
    static let cardIconGap: CGFloat = 10
    static let cardLineGap: CGFloat = 6
    static let barHeight: CGFloat = 4
    /// List row separators start under the text, past the 22 glyph.
    static let rowSeparatorInset: CGFloat = 50
    static let listHeaderBottom: CGFloat = 6
    /// The fade above the phone's pinned buttons.
    static let scrollFade: CGFloat = 16
}

/// Which of the three layouts draws.
private enum UnlockLayout {
    /// iPhone and the Duo's cover: one column, `PH_Unlock`.
    case phone
    /// iPad: two columns in the Mac-style tokens, 44pt buttons, `IP_Unlock`.
    case pad
    /// The Duo's inner display: two columns in the phone's tokens, 50pt
    /// buttons, `DI_Unlock`.
    case duoInner

    var isTwoColumn: Bool { self != .phone }
    var primaryHeight: CGFloat { self == .pad ? AppTheme.Size.minTouch : AppTheme.Size.primaryActionHeight }
    /// The iPad's cards are white fields with a hairline; the phone's are
    /// borderless grouped cells.
    var cardsHaveBorder: Bool { self == .pad }
}

struct UnlockSheet: View {
    @State private var model: UnlockSheetModel
    /// The sheet's own width: two columns need the whole 700.
    @State private var width: CGFloat = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(request: UnlockRequest, access: AccessStore) {
        _model = State(initialValue: UnlockSheetModel(request: request, access: access))
    }

    /// Two columns only with room for both (`twoColumnMinWidth`) and a text size that fits a
    /// fixed 560pt height; anything else — a narrow Stage Manager window, the
    /// iOS 17 form sheet, the accessibility sizes — scrolls as one column.
    private var layout: UnlockLayout {
        // Width 0 is the first pass, before it is measured: take the columns
        // the size class says, rather than flash one column first.
        let roomy = width == 0 ? horizontalSizeClass == .regular : width >= UnlockSheetMetrics.twoColumnMinWidth
        guard roomy, !dynamicTypeSize.isAccessibilitySize else { return .phone }
        // The iPad's Mac-style tokens; a phone wide enough for two columns
        // (the Duo's inner display) keeps the phone's (`DI_Unlock`).
        return UIDevice.current.userInterfaceIdiom == .pad ? .pad : .duoInner
    }

    private var device: UnlockCopy.Device {
        UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
    }

    var body: some View {
        let content = model.content
        Group {
            if layout.isTwoColumn {
                twoColumns(content)
            } else {
                phone(content)
            }
        }
        .background(Color(.systemGroupedBackground))
        .overlay(alignment: .topLeading) { closeButton }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Settings tints its own controls the system blue; the sheet is the
        // app's, amber.
        .tint(AppAccent.color)
        // Not swiped away while a purchase or a restore is out: the action
        // it unlocks would be lost.
        .interactiveDismissDisabled(model.isBusy)
        .task {
            model.opened()
            await model.keepLoadingProduct()
        }
        .onChange(of: model.isUnlocked, initial: true) { _, unlocked in
            model.accessChanged()
            if unlocked { AccessibilityNotification.ScreenChanged(nil).post() }
        }
        .onChange(of: model.isFinished) { _, finished in
            if finished { dismiss() }
        }
        .onChange(of: content.footer) { _, footer in
            // Waiting for approval, a failure, nothing to restore: said aloud,
            // since focus stays on the button that was tapped.
            if let footer, footer != .worksEverywhere {
                AccessibilityNotification.Announcement(UnlockCopy.footer(footer)).post()
            }
        }
        .sensoryFeedback(.success, trigger: model.isUnlocked) { _, unlocked in unlocked }
        .onDisappear { model.closed() }
        .accessibilityIdentifier("unlock.sheet")
    }

    // MARK: Phone — one column

    private func phone(_ content: UnlockSheetContent) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                UnlockAppMark()
                    .padding(.top, UnlockSheetMetrics.phoneMarkTop)
                    .padding(.bottom, UnlockSheetMetrics.markToTitle)
                header(content, alignment: .center)
                if content.isUnlocked {
                    thankYou
                        .padding(.top, UnlockSheetMetrics.phoneThankYouTop - UnlockSheetMetrics.phoneMarkTop
                                 - UnlockSheetMetrics.appMark - UnlockSheetMetrics.markToTitle - headerHeight)
                } else {
                    VStack(spacing: AppTheme.Spacing.lg) {
                        if let card = content.card { cardView(card) }
                        lists
                    }
                    .padding(.top, AppTheme.Spacing.lg)
                }
                if dynamicTypeSize.isAccessibilitySize {
                    // At the largest sizes the buttons scroll with the rest
                    // rather than pin over half the sheet (AC-19).
                    buttons(content)
                        .padding(.top, AppTheme.Spacing.xxl)
                }
            }
            .padding(.horizontal, AppTheme.Size.screenMargin)
            .padding(.bottom, AppTheme.Spacing.lg)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !dynamicTypeSize.isAccessibilitySize {
                buttons(content)
                    .padding(.horizontal, AppTheme.Size.screenMargin)
                    // A strip of the sheet's own grey above the button, so a
                    // list scrolled under it ends cleanly (4, near the board's
                    // 2pt gap above the button).
                    .padding(.top, AppTheme.Spacing.xs)
                    .background(Color(.systemGroupedBackground))
                    // …and a fade above that: the gate states run a few points
                    // past the strip at rest, and a hard edge cut the last
                    // line of text in half (row 29e2, gateSync).
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [Color(.systemGroupedBackground).opacity(0),
                                                Color(.systemGroupedBackground)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: UnlockSheetMetrics.scrollFade)
                            .offset(y: -UnlockSheetMetrics.scrollFade)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
            }
        }
    }

    /// Title (34) + gap (2) + subtitle (22) at the default size — only to
    /// place the thank-you block where the board does.
    private var headerHeight: CGFloat { 58 }

    // MARK: Two columns — iPad and the Duo's inner display

    private func twoColumns(_ content: UnlockSheetContent) -> some View {
        HStack(alignment: .top, spacing: UnlockSheetMetrics.columnGap) {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        UnlockAppMark()
                            .padding(.bottom, UnlockSheetMetrics.markToTitle + 2)
                        header(content, alignment: .leading)
                        if let card = content.card {
                            cardView(card)
                                .padding(.top, AppTheme.Spacing.lg)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                Spacer(minLength: AppTheme.Spacing.md)
                buttons(content)
            }
            .frame(width: UnlockSheetMetrics.leftColumnWidth)
            ScrollView {
                if content.isUnlocked {
                    thankYou
                        .frame(maxWidth: .infinity)
                        .padding(.top, UnlockSheetMetrics.thankYouTop - UnlockSheetMetrics.columnTop)
                } else {
                    lists
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(minWidth: UnlockSheetMetrics.rightColumnMinWidth, maxWidth: UnlockSheetMetrics.rightColumnWidth)
        }
        .padding(.top, UnlockSheetMetrics.columnTop)
        .padding([.horizontal, .bottom], AppTheme.Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Pieces

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color(.label))
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Circle())
                .glassBackground(Circle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .keyboardShortcut(.cancelAction)
        .disabled(model.isBusy)
        .padding(UnlockSheetMetrics.closeInset)
        .accessibilityLabel(UnlockCopy.close)
        .accessibilitySortPriority(1)
        .accessibilityIdentifier("unlock.close")
    }

    private func header(_ content: UnlockSheetContent, alignment: HorizontalAlignment) -> some View {
        let textAlignment: TextAlignment = alignment == .center ? .center : .leading
        return VStack(alignment: alignment, spacing: UnlockSheetMetrics.titleToSubtitle) {
            Text(content.isUnlocked ? UnlockCopy.titleUnlocked : UnlockCopy.title)
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text(UnlockCopy.subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(textAlignment)
        .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func cardView(_ card: UnlockSheetContent.Card) -> some View {
        let parts = cardParts(card)
        return VStack(alignment: .leading, spacing: UnlockSheetMetrics.cardLineGap) {
            HStack(alignment: .firstTextBaseline, spacing: UnlockSheetMetrics.cardIconGap) {
                Image(systemName: parts.systemImage)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: UnlockSheetMetrics.cardTextIndent - UnlockSheetMetrics.cardIconGap)
                    .accessibilityHidden(true)
                Text(parts.title)
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let value = parts.value, !dynamicTypeSize.isAccessibilitySize {
                    Text(value)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            // At the largest sizes the date goes under the title rather than
            // squeezing it to a word a line.
            if let value = parts.value, dynamicTypeSize.isAccessibilitySize {
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.leading, UnlockSheetMetrics.cardTextIndent)
            }
            if let sub = parts.sub {
                Text(sub)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.leading, UnlockSheetMetrics.cardTextIndent)
            }
            if let fraction = parts.bar {
                // The title and the date already say it.
                UnlockWeekBar(fraction: fraction)
                    .accessibilityHidden(true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(UnlockSheetMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("unlock.card")
    }

    private struct CardParts {
        var systemImage: String
        var title: String
        var value: String?
        var sub: String?
        var bar: Double?
    }

    private func cardParts(_ card: UnlockSheetContent.Card) -> CardParts {
        switch card {
        case .trialEnded(let endedAt):
            CardParts(systemImage: "clock", title: UnlockCopy.trialEnded, value: endedAt.map(UnlockCopy.shortDate))
        case .trial(let daysLeft, let endsAt, let fractionUsed):
            CardParts(systemImage: "clock", title: UnlockCopy.trialLeft(daysLeft), value: UnlockCopy.endsOn(endsAt),
                      bar: fractionUsed)
        case .refunded:
            CardParts(systemImage: "lock", title: UnlockCopy.refunded)
        case .gate(let reason, let followUp, let subject):
            CardParts(systemImage: "lock", title: UnlockCopy.sentence(reason, device: device),
                      sub: UnlockCopy.followUp(followUp, subject: subject))
        }
    }

    private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous)
        return shape
            .fill(Color(.secondarySystemGroupedBackground))
            .overlay {
                if layout.cardsHaveBorder {
                    shape.strokeBorder(Color(.separator), lineWidth: 1)
                }
            }
    }

    private var lists: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.lg) {
            VStack(alignment: .leading, spacing: 0) {
                listHeader(UnlockCopy.withUnlock)
                VStack(spacing: 0) {
                    ForEach(Array(UnlockCopy.paidRows.enumerated()), id: \.offset) { index, row in
                        HStack(spacing: AppTheme.Spacing.md) {
                            Image(systemName: row.systemImage)
                                .font(.system(size: 18))
                                .foregroundStyle(AppAccent.color)
                                .frame(width: 22, height: 22)
                                .accessibilityHidden(true)
                            Text(row.text)
                                .font(.body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 11)
                        }
                        .padding(.horizontal, AppTheme.Spacing.lg)
                        .frame(minHeight: AppTheme.Size.minTouch)
                        .overlay(alignment: .top) {
                            if index > 0 {
                                Rectangle()
                                    .fill(Color(.separator))
                                    .frame(height: 0.5)
                                    .padding(.leading, UnlockSheetMetrics.rowSeparatorInset)
                            }
                        }
                    }
                }
                .background(cardBackground)
            }
            .accessibilityElement(children: .contain)
            VStack(alignment: .leading, spacing: 0) {
                listHeader(UnlockCopy.alwaysFree)
                Text(UnlockCopy.alwaysFreeLine)
                    .font(.body)
                    .padding(.horizontal, AppTheme.Spacing.lg)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(cardBackground)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func listHeader(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
            .padding(.horizontal, AppTheme.Spacing.lg)
            .padding(.bottom, UnlockSheetMetrics.listHeaderBottom)
            .accessibilityAddTraits(.isHeader)
    }

    private var thankYou: some View {
        VStack(spacing: AppTheme.Spacing.md) {
            Image(systemName: "checkmark")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: UnlockSheetMetrics.checkCircle, height: UnlockSheetMetrics.checkCircle)
                .background(Circle().fill(Color(.systemGreen)))
                .accessibilityHidden(true)
            Text(UnlockCopy.thankYou)
                .font(.title2.weight(.semibold))
            Text(UnlockCopy.thankYouLine)
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 320)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func buttons(_ content: UnlockSheetContent) -> some View {
        VStack(spacing: AppTheme.Spacing.sm) {
            Button {
                Task { await model.primaryTapped() }
            } label: {
                HStack(spacing: AppTheme.Spacing.sm) {
                    if content.primary == .waitingForApproval || isPurchasing(content.primary) {
                        ProgressView()
                            .tint(content.isPrimaryEnabled ? AppAccent.onFill : Color(.tertiaryLabel))
                    }
                    Text(UnlockCopy.primary(content.primary))
                        .font(.headline)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(content.isPrimaryEnabled ? AppAccent.onFill : Color(.tertiaryLabel))
                .frame(maxWidth: .infinity, minHeight: layout.primaryHeight)
                .background(
                    RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous)
                        .fill(content.isPrimaryEnabled ? primaryFill : Color(.secondarySystemFill))
                )
                .contentShape(RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous))
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .keyboardShortcut(.defaultAction)
            .disabled(!content.isPrimaryEnabled)
            .accessibilityIdentifier("unlock.primary")
            if content.showsRestore {
                Button {
                    Task { await model.restoreTapped() }
                } label: {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        if content.isRestoring { ProgressView() }
                        Text(UnlockCopy.restore)
                            .font(.body)
                    }
                    .frame(maxWidth: .infinity, minHeight: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .hoverEffect(.highlight)
                .disabled(content.isRestoring || model.isBusy)
                .accessibilityIdentifier("unlock.restore")
            }
            if let footer = content.footer {
                Text(UnlockCopy.footer(footer))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("unlock.footer")
            }
        }
    }

    /// The phone's button is the accent itself; the iPad's the deeper
    /// `accentFill` of the Mac-style boards (`IP_Unlock`).
    private var primaryFill: Color {
        layout == .pad ? AppAccent.fill : AppAccent.color
    }

    private func isPurchasing(_ primary: UnlockSheetContent.Primary) -> Bool {
        if case .purchasing = primary { return true }
        return false
    }
}

/// The app's mark at the top of the sheet: the amber of the icon behind a
/// camera glyph (boards: 56, radius 13).
struct UnlockAppMark: View {
    var size: CGFloat = UnlockSheetMetrics.appMark

    var body: some View {
        RoundedRectangle(cornerRadius: size * UnlockSheetMetrics.appMarkRadius / UnlockSheetMetrics.appMark,
                         style: .continuous)
            .fill(AppAccent.iconGradient)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "camera")
                    .font(.system(size: size * 0.48, weight: .medium))
                    .foregroundStyle(.white)
            }
            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
            .accessibilityHidden(true)
    }
}

/// The week's bar: the days used, 4pt, grey on grey (board `trial`).
private struct UnlockWeekBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.systemFill))
                Capsule().fill(Color(.secondaryLabel))
                    .frame(width: proxy.size.width * fraction)
            }
        }
        .frame(height: UnlockSheetMetrics.barHeight)
    }
}
#endif
