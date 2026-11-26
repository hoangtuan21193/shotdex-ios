import AppKit
import SwiftUI

/// Unlock ShotDex on the Mac (FS-27 §6, board `MAC_Unlock`): a 480×470 sheet
/// on the Library window in the MAC_STYLE look — 13pt text, fields with a
/// hairline, 28pt push buttons; Restore Purchases at the bottom left, Close
/// (Esc) and the one accent button (Return) at the bottom right. Same
/// content and states as the iOS sheet, from the same `UnlockSheetModel`.
struct MacUnlockSheet: View {
    @State private var model: UnlockSheetModel
    @Environment(\.dismiss) private var dismiss

    init(request: UnlockRequest, access: AccessStore) {
        _model = State(initialValue: UnlockSheetModel(request: request, access: access))
    }

    static let size = CGSize(width: 480, height: 470)

    var body: some View {
        let content = model.content
        VStack(alignment: .leading, spacing: 0) {
            header(content)
                .padding([.horizontal, .top], 20)
            // Scrolls only if a longer language outgrows the 470pt sheet; the
            // buttons stay pinned below.
            ScrollView {
                Group {
                    if content.isUnlocked {
                        thankYou
                            .padding(.top, 52)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            if let card = content.card { cardView(card) }
                            lists
                        }
                        .padding(.top, 16)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            if let footer = content.footer, footer != .worksEverywhere {
                Text(UnlockCopy.footer(footer))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                    .accessibilityIdentifier("unlock.footer")
            }
            Divider()
            buttons(content)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(MacTheme.sheet)
        .interactiveDismissDisabled(model.isBusy)
        .task {
            model.opened()
            await model.keepLoadingProduct()
        }
        .onChange(of: model.isUnlocked, initial: true) { _, unlocked in
            model.accessChanged()
            if unlocked { AccessibilityNotification.ScreenChanged(nil).post() }
        }
        .onChange(of: content.footer) { _, footer in
            if let footer, footer != .worksEverywhere {
                AccessibilityNotification.Announcement(UnlockCopy.footer(footer)).post()
            }
        }
        .onChange(of: model.isFinished) { _, finished in
            if finished { dismiss() }
        }
        .onDisappear { model.closed() }
    }

    private func header(_ content: UnlockSheetContent) -> some View {
        HStack(spacing: 14) {
            MacUnlockMark()
            VStack(alignment: .leading, spacing: 2) {
                Text(content.isUnlocked ? UnlockCopy.titleUnlocked : UnlockCopy.title)
                    .font(.system(size: 13, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text("\(UnlockCopy.subtitle) \(UnlockCopy.worksEverywhere)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func cardView(_ card: UnlockSheetContent.Card) -> some View {
        let parts = Self.parts(card)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: parts.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                Text(parts.title)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let value = parts.value {
                    Text(value)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            if let sub = parts.sub {
                Text(sub)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 26)
            }
            if let fraction = parts.bar {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .tint(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(field)
        .accessibilityElement(children: .combine)
    }

    private struct Parts {
        var systemImage: String
        var title: String
        var value: String?
        var sub: String?
        var bar: Double?
    }

    private static func parts(_ card: UnlockSheetContent.Card) -> Parts {
        switch card {
        case .trialEnded(let endedAt):
            Parts(systemImage: "clock", title: UnlockCopy.trialEnded, value: endedAt.map(UnlockCopy.shortDate))
        case .trial(let daysLeft, let endsAt, let fractionUsed):
            Parts(systemImage: "clock", title: UnlockCopy.trialLeft(daysLeft), value: UnlockCopy.endsOn(endsAt),
                  bar: fractionUsed)
        case .refunded:
            Parts(systemImage: "lock", title: UnlockCopy.refunded)
        case .gate(let reason, let followUp, let subject):
            Parts(systemImage: "lock", title: UnlockCopy.sentence(reason, device: .mac),
                  sub: UnlockCopy.followUp(followUp, subject: subject))
        }
    }

    private var field: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(MacTheme.content)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(MacTheme.separator, lineWidth: 1))
    }

    private var lists: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                listHeader(UnlockCopy.withUnlock)
                VStack(spacing: 0) {
                    ForEach(Array(UnlockCopy.paidRows.enumerated()), id: \.offset) { index, row in
                        HStack(spacing: 12) {
                            Image(systemName: row.systemImage)
                                .font(.system(size: 13))
                                .foregroundStyle(MacTheme.accent)
                                .frame(width: 16)
                                .accessibilityHidden(true)
                            Text(row.text)
                                .font(.system(size: 13))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 5)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 28)
                        .overlay(alignment: .top) {
                            if index > 0 {
                                Rectangle().fill(MacTheme.separator).frame(height: 0.5).padding(.leading, 40)
                            }
                        }
                    }
                }
                .background(field)
            }
            VStack(alignment: .leading, spacing: 0) {
                listHeader(UnlockCopy.alwaysFree)
                Text(UnlockCopy.alwaysFreeLine)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(field)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func listHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private var thankYou: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color(nsColor: .systemGreen)))
                .accessibilityHidden(true)
            Text(UnlockCopy.thankYou)
                .font(.system(size: 15, weight: .semibold))
            Text(UnlockCopy.thankYouLine)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func buttons(_ content: UnlockSheetContent) -> some View {
        HStack(spacing: 12) {
            if content.showsRestore {
                Button {
                    Task { await model.restoreTapped() }
                } label: {
                    HStack(spacing: 6) {
                        if content.isRestoring { ProgressView().controlSize(.small) }
                        Text(UnlockCopy.restore)
                    }
                }
                .buttonStyle(MacPushButtonStyle(isDefault: false))
                .disabled(content.isRestoring || model.isBusy)
            }
            Spacer()
            if !content.isUnlocked {
                Button(UnlockCopy.close) { dismiss() }
                    .buttonStyle(MacPushButtonStyle(isDefault: false))
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.isBusy)
            }
            Button {
                Task { await model.primaryTapped() }
            } label: {
                HStack(spacing: 6) {
                    if content.primary == .waitingForApproval || isPurchasing(content.primary) {
                        ProgressView().controlSize(.small)
                    }
                    Text(UnlockCopy.primary(content.primary))
                }
            }
            .buttonStyle(MacPushButtonStyle(isDefault: true, defaultWeight: .medium))
            .keyboardShortcut(.defaultAction)
            .disabled(!content.isPrimaryEnabled)
        }
    }

    private func isPurchasing(_ primary: UnlockSheetContent.Primary) -> Bool {
        if case .purchasing = primary { return true }
        return false
    }
}

/// The app's mark on the Mac sheet: 48, radius 11, the icon's amber.
private struct MacUnlockMark: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.949, green: 0.706, blue: 0.353),
                                          Color(red: 0.776, green: 0.451, blue: 0.055)],
                                 startPoint: UnitPoint(x: 0.4, y: 0), endPoint: UnitPoint(x: 0.6, y: 1)))
            .frame(width: 48, height: 48)
            .overlay {
                Image(systemName: "camera")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white)
            }
            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Presents the Mac Unlock sheet for `item`.
    func macUnlockSheet(item: Binding<UnlockRequest?>, access: AccessStore) -> some View {
        sheet(item: item) { request in
            MacUnlockSheet(request: request, access: access)
                // Any Unlock sheet after the week is the offer, as on iOS
                // (row 29k): a gate's sheet uses up the reminder, and the
                // week can end, or the purchase read land, while it is open.
                .onAppear { access.unlockSheetShown() }
                .onDisappear { access.unlockSheetShown() }
        }
    }
}
