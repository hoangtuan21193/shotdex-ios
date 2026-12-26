import AppKit
import SwiftUI

/// The last export, in the toolbar: Saving… with Stop, then "Saved
/// DSCF4127 (edited).jpg · Show in Finder" (gone after a while), or why not
/// (stays until closed). It belongs to the export, not to the photo open.
struct MacExportNoteView: View {
    let exports: MacExportActivity

    var body: some View {
        if let note = exports.photoNote {
            MacExportNoteLine(note: note, stop: exports.stopPhotoExport, dismiss: exports.dismissPhotoNote)
        }
    }
}

struct MacExportNoteLine: View {
    let note: MacExportNote
    let stop: () -> Void
    let dismiss: () -> Void

    /// The whole line: the reason's popover, and the full-screen viewer's toast.
    static func words(_ note: MacExportNote) -> String {
        switch note {
        case .running(let name): String(localized: "Saving \(name)…", comment: "Mac editor toolbar: an export is writing")
        case .written(let url): String(localized: "Saved \(url.lastPathComponent)", comment: "Mac editor toolbar: an export was written")
        case .addedToPhotos(let name): String(localized: "Saved \(name) to Photos", comment: "Mac export: Save as Copy added a new picture to Photos")
        case .skipped(let words), .failed(let words): words
        }
    }

    @State private var showsWords = false

    var body: some View {
        // Compact, so Saved status and Revert keep their places in the toolbar:
        // a word and an icon; the file name and the reason are one click away.
        HStack(spacing: 6) {
            switch note {
            case .running:
                ProgressView().controlSize(.mini)
                Text("Saving…", comment: "Mac editor toolbar: an export is writing").foregroundStyle(.secondary)
                Button(String(localized: "Stop", comment: "Mac editor toolbar: stop the export"), action: stop)
                    .buttonStyle(.link)
                    .accessibilityIdentifier("export.note.stop")
            case .written(let url):
                Label(String(localized: "Saved", comment: "Mac editor toolbar: an export was written"), systemImage: "checkmark.circle")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(String(localized: "Saved \(url.lastPathComponent)", comment: "Mac editor toolbar: an export was written"))
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                    dismiss()
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(String(localized: "Show \(url.lastPathComponent) in Finder", comment: "Mac editor toolbar: reveal the exported file"))
                .accessibilityLabel(String(localized: "Show in Finder", comment: "Mac editor toolbar: reveal the exported file"))
                .accessibilityIdentifier("export.note.reveal")
            case .addedToPhotos:
                Label(String(localized: "Saved to Photos", comment: "Mac editor toolbar: Done wrote the edit a moment ago"), systemImage: "checkmark.circle")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.secondary)
                    .help(Self.words(note))
                    .accessibilityLabel(Self.words(note))
            case .skipped, .failed:
                Button { showsWords = true } label: {
                    if case .failed = note {
                        Label(String(localized: "Not Exported", comment: "Mac editor toolbar: the export failed; a click says why"),
                              systemImage: "exclamationmark.triangle")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(MacTheme.redText)
                    } else {
                        Label(String(localized: "Not Written", comment: "Mac editor toolbar: the export wrote nothing (Skip, Stop); a click says why"),
                              systemImage: "info.circle")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("export.note.why")
                .popover(isPresented: $showsWords, arrowEdge: .bottom) {
                    Text(Self.words(note))
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 260, alignment: .leading)
                        .padding(12)
                }
            }
            if !note.isRunning {
                Button(action: dismiss) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Dismiss", comment: "Mac editor toolbar: hide the export note"))
                .accessibilityIdentifier("export.note.dismiss")
            }
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .contain)
        .padding(.horizontal, 6)
        .accessibilityIdentifier("export.note")
        // A saved file is said for a while; a skip or a failure waits to be read.
        .task(id: note) {
            switch note {
            case .written, .addedToPhotos: break
            default: return
            }
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled { dismiss() }
        }
    }
}
