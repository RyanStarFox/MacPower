import Foundation

enum MobileBatteryReader {
    private static let cache = MobileBatteryIdentityCache()

    static func load() async -> MobileBatterySnapshot {
        await Task.detached(priority: .utility) {
            read()
        }.value
    }

    private static func read() -> MobileBatterySnapshot {
        let now = Date()
        let readNames = MobileBatteryIdentity.readNames(lastRead: cache.lastNameRead, now: now)
        let readModels = MobileBatteryIdentity.readModels(alreadyRead: cache.modelsRead)
        var snapshot = runHelper(readNames: readNames, readModels: readModels)
        snapshot = cache.remember(snapshot, readNames: readNames, readModels: readModels, now: now)
        if !readNames, snapshot.devices.contains(where: { $0.name.isEmpty }) {
            var named = runHelper(readNames: true, readModels: readModels)
            named = cache.remember(named, readNames: true, readModels: readModels, now: now)
            if !named.devices.isEmpty { snapshot = named }
        }
        return snapshot
    }

    private static func runHelper(readNames: Bool, readModels: Bool) -> MobileBatterySnapshot {
        guard let url = helperURL() else { return .empty }
        let process = Process()
        process.executableURL = url
        var arguments: [String] = []
        if readNames { arguments.append("--names") }
        if readModels { arguments.append("--models") }
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let box = MobileBatteryOutput()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            box.append(chunk)
        }
        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return .empty
        }
        let group = DispatchGroup()
        group.enter()
        process.terminationHandler = { _ in group.leave() }
        if group.wait(timeout: .now() + 12) == .timedOut {
            process.terminate()
            group.wait()
        }
        pipe.fileHandleForReading.readabilityHandler = nil
        guard process.terminationStatus == 0 else { return .empty }
        return MobileBatteryParser.parse(box.data)
    }

    private static func helperURL() -> URL? {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/MacPowerMobileBattery")
        if FileManager.default.isExecutableFile(atPath: bundled.path) { return bundled }
        return nil
    }
}

/// Keeps names and the fact that models were read, so later battery polls do not ask the watch again.
private final class MobileBatteryIdentityCache: @unchecked Sendable {
    private let lock = NSLock()
    private var names: [String: String] = [:]
    private(set) var lastNameRead: Date?
    private(set) var modelsRead = false

    func remember(
        _ snapshot: MobileBatterySnapshot,
        readNames: Bool,
        readModels: Bool,
        now: Date
    ) -> MobileBatterySnapshot {
        lock.lock()
        defer { lock.unlock() }
        var devices = snapshot.devices
        for index in devices.indices {
            let id = devices[index].id
            if devices[index].name.isEmpty, let cached = names[id] {
                devices[index].name = cached
            } else if !devices[index].name.isEmpty {
                names[id] = devices[index].name
            }
        }
        if readNames, devices.contains(where: { !$0.name.isEmpty }) {
            lastNameRead = now
        }
        if readModels, !devices.isEmpty {
            modelsRead = true
        }
        return MobileBatterySnapshot(devices: devices, needsTrust: snapshot.needsTrust)
    }
}

private final class MobileBatteryOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    func append(_ chunk: Data) {
        lock.lock()
        if storage.count < 262_144 { storage.append(chunk) }
        lock.unlock()
    }

    var data: Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
