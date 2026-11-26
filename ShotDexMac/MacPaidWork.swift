import Foundation

/// FS-27 §5 on the Mac (row 29g): Backup, source reads, the On Server check,
/// Keep gathering and the shared index ask ShotDex Unlock at the start of
/// each pass — in the app and in the login-item helper, which runs them when
/// Keep Working After Quit is on. A pass already going finishes; nothing is
/// deleted on a server; buying starts what was held.
enum MacPaidWork {
    #if DEBUG
    private static let overrideKey = "debug.entitlementOverride"
    #endif

    /// DEBUG `-ShotDexEntitlement`: the app's own argument, mirrored for the
    /// helper, which launchd starts with none — or `expired` in the app
    /// would leave the helper backing up under the owner flag. Always nil
    /// outside DEBUG.
    static func entitlementOverride(arguments: [String] = ProcessInfo.processInfo.arguments) -> EntitlementOverride? {
        #if DEBUG
        if MacAgentProtocol.isAgentLaunch(arguments) {
            return MacAgentLink.defaults.string(forKey: overrideKey).flatMap(EntitlementOverride.init(rawValue:))
        }
        let own = OwnerBuild.entitlementOverride(arguments: arguments)
        MacAgentLink.defaults.set(own?.rawValue, forKey: overrideKey)
        return own
        #else
        return nil
        #endif
    }
}

extension MacDependencies {
    /// Every piece that works without a tap asks the gate (called at the end
    /// of `init`, before anything is queued).
    func gatePaidWork() {
        let access = self.access
        backupCoordinator.paidWork = access
        sourcesModel.paidWork = access
        onServerCheck.paidWork = access
        gatherer.paidWork = access
        backupControl.access = access
        keepRunner.paidWork = access
        if let indexShare {
            Task { await indexShare.setPaidWorkGate { await access.allowsWork(.sharedIndex) } }
        }
    }

    /// Wakes what was held once ShotDex Unlock is bought. In the app it also
    /// tells the helper, which reads the purchase again (a purchase made in
    /// the app reaches the helper's StoreKit through `Transaction.updates`
    /// as well, but not always at once).
    func startPaidWorkLock(inHelper: Bool) {
        let backup = backupCoordinator, sources = sourcesModel, check = onServerCheck, gatherer = gatherer
        let keep = keepRunner
        paidWorkLock.onChange { allowed in
            keep.accessChanged(allowed: allowed)
            backup.accessChanged(allowed: allowed)
            sources.accessChanged(allowed: allowed)
            check.accessChanged(allowed: allowed)
            if allowed { gatherer.gatherAll() }
            // Editor edits held for ShotDex Unlock whose window closed (row 29f).
            if allowed, !inHelper { Task { await MacEditorModel.writeParked() } }
            if !inHelper { MacAgentLink.post(.init(action: .accessChanged)) }
        }
        paidWorkLock.start()
    }
}
