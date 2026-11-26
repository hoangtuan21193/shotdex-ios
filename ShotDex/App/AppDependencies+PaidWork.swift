import Foundation

// iOS only: the Mac's composition root wires the same pieces in
// `ShotDexMac/MacPaidWork.swift` (App/ is not compiled for the Mac except
// through its exception list).
#if os(iOS)
extension AppDependencies {
    /// FS-27 §5, row 29g: once ShotDex Unlock is bought (or a refund is
    /// undone) Backup carries on from where its passes were held, the
    /// sources that waited are read — added ones too, without adding them
    /// again — the On-Server Check starts, and the Photos upload extension
    /// gets its jobs back. Every piece asks the gate itself at the start of
    /// its next pass, so this only wakes them.
    func startPaidWorkLock() {
        let backup = backupCoordinator, background = backupBackground, sources = sources, check = onServerCheck
        let keep = keepRunner
        paidWorkLock.onChange { allowed in
            keep.accessChanged(allowed: allowed)
            background.accessChanged()
            backup.accessChanged(allowed: allowed)
            sources.accessChanged(allowed: allowed)
            check.accessChanged(allowed: allowed)
        }
        paidWorkLock.start()
    }
}
#endif
