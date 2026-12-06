import SwiftUI

/// After an import (FS-03.14a §3): "Reading 120 of 500" with Cancel while
/// files are read, then "12 looks added · 2 skipped" and a row per preset
/// that opens its lines. The report is not kept after it closes.
struct LookImportReportSheet: View {
    @Bindable var model: LookExchangeModel

    var body: some View {
        NavigationStack {
            Group {
                if let report = model.report {
                    PresetImportReportList(report: report)
                } else {
                    reading
                }
            }
            .navigationTitle("Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.report == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        ToolbarCancelButton("Cancel") { model.cancelImport() }
                    }
                    .prefersVerticalBar()
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        ToolbarConfirmButton("Done") { model.dismissReport() }
                    }
                    .prefersVerticalBar()
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(model.report == nil)
    }

    private var reading: some View {
        VStack(spacing: AppTheme.Spacing.md) {
            ProgressView(value: Double(model.progress?.read ?? 0), total: Double(max(1, model.progress?.total ?? 1))).progressTint(.tool)
            Text("Reading \(model.progress?.read ?? 0) of \(model.progress?.total ?? 0)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(AppTheme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Details on a receive's banner (FS-03.14c §4): the same report, opened
/// from wherever the file arrived.
struct ReceivedReportSheet: View {
    let report: PresetImportReport
    let done: () -> Void

    var body: some View {
        NavigationStack {
            PresetImportReportList(report: report)
                .navigationTitle("Import")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        ToolbarConfirmButton("Done", action: done)
                    }
                    .prefersVerticalBar()
                }
        }
        .presentationDetents([.medium, .large])
    }
}

/// "12 looks added · 2 skipped", then a row per preset that opens its lines.
struct PresetImportReportList: View {
    let report: PresetImportReport

    var body: some View {
        List {
            Section {
                ForEach(report.entries) { entry in
                    if entry.lines.isEmpty {
                        row(entry)
                    } else {
                        DisclosureGroup {
                            ForEach(Array(entry.lines.enumerated()), id: \.offset) { _, line in
                                HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.sm) {
                                    Text(line.symbol).accessibilityHidden(true)
                                    Text(line.text)
                                }
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityElement(children: .combine)
                            }
                        } label: {
                            row(entry)
                        }
                    }
                }
            } header: {
                Text(report.header)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .textCase(nil)
            }
        }
    }

    private func row(_ entry: PresetImportReport.Entry) -> some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            Text(entry.status.symbol)
                .foregroundStyle(entry.status == .skipped ? .secondary : .primary)
                .accessibilityHidden(true)
            Text(entry.name)
                .lineLimit(1)
            Spacer(minLength: AppTheme.Spacing.sm)
            Text(entry.status.title)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.name), \(entry.status.title)")
    }
}
