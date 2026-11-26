import SwiftUI

/// One source in Settings › Sources (board `PH_SettingsSources`): tile, name
/// with its kind badge, and a status line with a dot.
struct SourceRowView: View {
    let row: SourcesModel.Row
    /// After the free week without ShotDex Unlock (`AccessState.holdsPaidWork`).
    var holdsSync = false
    /// A tap on `Not Syncing`: the Unlock sheet for syncing (FS-27 §5).
    var onNotSyncing: (() -> Void)?
    var onGrantAccess: (() -> Void)?

    private var text: SourceRowText { row.text.holdingSync(holdsSync) }

    var body: some View {
        let text = self.text
        HStack(alignment: .top, spacing: AppTheme.Spacing.md) {
            SettingsTileIcon(systemImage: Self.systemImage(row.text.kind), tint: Self.tint(row.text.kind))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: AppTheme.Spacing.xs) {
                    Text(row.name)
                        .font(.body)
                        .lineLimit(1)
                    Text(row.text.badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color(.secondaryLabel))
                        .padding(.horizontal, AppTheme.Spacing.xs)
                        .padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                        .fixedSize()
                }
                HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.xs) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    if text.isNotSyncing, let onNotSyncing {
                        // Grey, not red (FS-27 §5): a lock beside the words
                        // says a tap here is about the purchase.
                        Button(action: onNotSyncing) {
                            HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.xs) {
                                Text(text.detail())
                                Image(systemName: "lock.fill")
                                    .font(.caption)
                                    .accessibilityLabel(Text(verbatim: UnlockCopy.requiresUnlock))
                            }
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                            .lineLimit(2)
                        }
                        .buttonStyle(.borderless)
                    } else {
                        Text(text.detail())
                            .font(.subheadline)
                            .foregroundStyle(text.needsAttention ? Color.orange : Color(.secondaryLabel))
                            .lineLimit(2)
                    }
                }
                // Stars and keywords that could not reach the files (AC-32).
                if let problem = row.sidecarProblem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if row.text.status == .needsAccess, let onGrantAccess {
                    Button(String(localized: "Grant Access…", comment: "Sources: choose a folder again after its permission was lost"),
                           action: onGrantAccess)
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                        .padding(.top, 2)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var dotColor: Color {
        switch text.dot {
        case .ok: .green
        case .away: Color(.systemGray)
        case .attention: .orange
        }
    }

    static func systemImage(_ kind: SourceRowText.Kind) -> String {
        switch kind {
        case .photos: "photo.on.rectangle"
        case .onDevice: "folder"
        case .iCloudDrive: "icloud"
        case .drive: "externaldrive"
        case .server: "server.rack"
        }
    }

    static func tint(_ kind: SourceRowText.Kind) -> SettingsTint {
        switch kind {
        case .photos, .onDevice: .blue
        case .iCloudDrive: .cyan
        case .drive: .gray
        case .server: .indigo
        }
    }
}
