import Foundation
import OSLog
import ServiceManagement

@MainActor
enum LegacySleepService {
    private static let ownsOverrideKey = "notchNotes.ownsSleepDisabled"
    private static let retiredKeys = [
        ownsOverrideKey, "notchNotes.completedPrivilegedSleepGuardMigrationV1",
        "notchNotes.registeredSleepHelperSignature", "notchNotes.lastSetupIdentity",
        "notchNotes.setupHelperSelected", "notchNotes.interruptedByBackgroundPermission"
    ]
    private static let logger = Logger(subsystem: "io.github.oiloil.NotchNotes", category: "Upgrade")

    static func retireIfNeeded(defaults: UserDefaults = .standard) async {
        guard Bundle.main.bundleIdentifier == "io.github.oiloil.NotchNotes",
              Bundle.main.bundleURL.pathExtension == "app",
              retiredKeys.contains(where: { defaults.object(forKey: $0) != nil }) else { return }

        if defaults.bool(forKey: ownsOverrideKey) {
            // Let the previous version's watchdog finish before unregistering its daemon.
            guard await Task.detached(operation: sleepIsRestored).value else {
                logger.notice("The previous sleep override is still active; leaving its recovery service registered.")
                return
            }
        }

        let service = SMAppService.daemon(plistName: "io.github.oiloil.NotchNotes.SleepGuard.plist")
        do {
            try await service.unregister()
        } catch {
            let failure = error as NSError
            guard service.status == .notRegistered ||
                    (failure.domain == "SMAppServiceErrorDomain" && failure.code == kSMErrorJobNotFound) else {
                logger.error("Could not retire the old background service: \(error.localizedDescription, privacy: .public)")
                return
            }
        }
        for key in retiredKeys {
            defaults.removeObject(forKey: key)
        }
    }

    nonisolated private static func sleepIsRestored() async -> Bool {
        for attempt in 0..<5 {
            if attempt > 0 {
                do { try await Task.sleep(for: .seconds(2)) }
                catch { return false }
            }
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            process.arguments = ["-g"]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            do { try process.run() }
            catch { return false }
            let report = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return false }
            if confirmsNormalSleep(String(decoding: report, as: UTF8.self)) { return true }
        }
        return false
    }

    nonisolated static func confirmsNormalSleep(_ report: String) -> Bool {
        var hasSleepSetting = false
        var overrideIsOff = false
        for line in report.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            switch fields.first {
            case "SleepDisabled":
                guard fields.count == 2, fields[1] == "0" else { return false }
                overrideIsOff = true
            case "sleep":
                hasSleepSetting = fields.count >= 2 && UInt(fields[1]) != nil
            default:
                break
            }
        }
        return overrideIsOff || hasSleepSetting
    }
}
