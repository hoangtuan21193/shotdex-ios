import CoreGraphics
import Foundation

#if canImport(UIKit)
import UIKit

/// A decoded frame the studio's views draw (loupe, viewer, drag preview).
typealias VideoStudioImage = PlatformImage

extension UIImage {
    static func videoStudio(_ image: CGImage) -> UIImage { UIImage(cgImage: image) }
}
#else
import AppKit

/// A decoded frame the studio's views draw (loupe, viewer, drag preview).
typealias VideoStudioImage = PlatformImage

extension NSImage {
    static func videoStudio(_ image: CGImage) -> NSImage {
        NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
    }
}
#endif

/// The few app-lifecycle hooks `VideoStudioModel` needs, per platform, so
/// one model serves iPhone, iPad, Duo and the Mac (FS-18.04 §5).
enum VideoStudioPlatform {
    /// The app leaving the screen: the draft is written at once
    /// (FS-12.18 §2). iOS: entering the background. Mac: the app is about
    /// to quit — a Mac app that loses focus keeps running, so switching to
    /// another app is not a reason to write.
    static var draftFlushNotification: Notification.Name {
        #if canImport(UIKit)
        UIApplication.didEnterBackgroundNotification
        #else
        NSApplication.willTerminateNotification
        #endif
    }

    /// The moment an export must stop (FS-12.10b §5: the GPU may not draw in
    /// the background on iOS). nil on the Mac, where an export keeps going
    /// while another app is in front.
    static var exportInterruptionNotification: Notification.Name? {
        #if canImport(UIKit)
        UIApplication.didEnterBackgroundNotification
        #else
        nil
        #endif
    }

    /// The system asking for memory back. nil on the Mac (no such signal;
    /// the frame caches are bounded on their own).
    static var memoryWarningNotification: Notification.Name? {
        #if canImport(UIKit)
        UIApplication.didReceiveMemoryWarningNotification
        #else
        nil
        #endif
    }
}

/// A background-task assertion ended exactly once, by whichever comes
/// first: the write finishing or the time running out. On the Mac the app
/// is never suspended, so there is nothing to hold.
@MainActor
final class VideoDraftBackgroundAssertion {
    #if canImport(UIKit)
    private var identifier: UIBackgroundTaskIdentifier = .invalid
    #endif

    /// Takes the assertion; `expired` runs if the system takes the time back.
    func begin(name: String, expired: @escaping @MainActor () -> Void) {
        #if canImport(UIKit)
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) {
            MainActor.assumeIsolated { expired() }
        }
        #endif
    }

    func end() {
        #if canImport(UIKit)
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
        #endif
    }
}
