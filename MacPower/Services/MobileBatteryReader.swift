import Foundation

enum MobileBatteryReader {
    static func load() async -> MobileBatterySnapshot {
        await Task.detached(priority: .utility) {
            read()
        }.value
    }

    private static func read() -> MobileBatterySnapshot {
        guard let url = helperURL() else { return .empty }
        let process = Process()
        process.executableURL = url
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
