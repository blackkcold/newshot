import CoreGraphics
import Foundation

// MARK: - Errors

/// A failure in the harness itself, not in the code under test.
///
/// A thrown harness error becomes a failed group with one diagnostic check, so a
/// broken fixture can never be reported as a passing group.
enum FlowCLIError: Error, CustomStringConvertible {
    case setup(String)
    case usage(String)

    var description: String {
        switch self {
        case .setup(let message): "setup failed: \(message)"
        case .usage(let message): message
        }
    }
}

// MARK: - Results

/// One asserted fact about the code under test.
struct FlowCheck: Codable, Equatable {
    let name: String
    let passed: Bool
    let detail: String
}

/// One group's receipt.
struct FlowGroupReport: Codable {
    let group: String
    let title: String
    let passed: Bool
    let checks: [FlowCheck]

    var failedCount: Int { checks.filter { !$0.passed }.count }
}

// MARK: - Recorder

/// Collects checks for one group.
///
/// There is no "skip" and no "expected failure": a check is either observed to
/// hold or it fails, so the receipt never claims more than was exercised.
final class FlowRecorder {
    let group: String
    let title: String
    private(set) var checks: [FlowCheck] = []

    init(group: String, title: String) {
        self.group = group
        self.title = title
    }

    /// Records one observed condition.
    func check(_ name: String, _ passed: Bool, _ detail: @autoclosure () -> String = "") {
        checks.append(FlowCheck(name: name, passed: passed, detail: detail()))
    }

    /// Records an equality comparison and prints both sides.
    func equal<V: Equatable>(_ name: String, _ actual: V, _ expected: V) {
        check(name, actual == expected, "actual=\(actual) expected=\(expected)")
    }

    /// Records a floating-point comparison within `tolerance`.
    func close(_ name: String, _ actual: Double, _ expected: Double, tolerance: Double = 1e-9) {
        let difference = abs(actual - expected)
        check(name, difference <= tolerance, "actual=\(actual) expected=\(expected) diff=\(difference)")
    }

    /// Records that `body` threw `expected`.
    func failure<E: Error & Equatable>(_ name: String, _ expected: E, _ body: () throws -> Void) {
        do {
            try body()
            check(name, false, "no error thrown, expected \(expected)")
        } catch let error as E {
            check(name, error == expected, "actual=\(error) expected=\(expected)")
        } catch {
            check(name, false, "unexpected error \(error)")
        }
    }

    /// Records that `body` returned `expected`.
    func equals<Value: Equatable>(_ name: String, _ expected: Value, _ body: () throws -> Value) {
        do {
            let actual = try body()
            check(name, actual == expected, "actual=\(actual) expected=\(expected)")
        } catch {
            check(name, false, "threw \(error)")
        }
    }

    func report() -> FlowGroupReport {
        FlowGroupReport(
            group: group,
            title: title,
            passed: checks.allSatisfy(\.passed) && !checks.isEmpty,
            checks: checks
        )
    }
}

// MARK: - Test images

/// Real `CGImage` fixtures built in memory; no screen capture and no file is read.
enum FlowTestImages {
    static func make(width: Int, height: Int, tint: UInt8 = 0x40) -> CGImage? {
        guard width > 0, height > 0,
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.setFillColor(
            CGColor(
                red: CGFloat(tint) / 255,
                green: CGFloat(255 - tint) / 255,
                blue: 0.5,
                alpha: 1
            )
        )
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: max(1, width / 4), height: max(1, height / 4)))
        return context.makeImage()
    }

    static func require(width: Int, height: Int, tint: UInt8 = 0x40) throws -> CGImage {
        guard let image = make(width: width, height: height, tint: tint) else {
            throw FlowCLIError.setup("cannot build a \(width)x\(height) bitmap")
        }
        return image
    }
}

// MARK: - Temporary root

/// Creates the one scratch directory a run may write to.
///
/// The parent belongs to the caller. Only a newly created child may be cleaned up.
enum FlowTemporaryRoot {
    static func make(under parent: URL?) throws -> URL {
        let manager = FileManager.default
        let child = (parent ?? manager.temporaryDirectory)
            .appendingPathComponent("snapglass-flowcli-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(
            at: child, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return child
    }
}

// MARK: - Filesystem probes

enum FlowFiles {
    /// Raw bytes of every regular file under `root`.
    static func contents(of root: URL) -> [(url: URL, bytes: Data)] {
        let manager = FileManager.default
        guard
            let enumerator = manager.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
        else { return [] }
        var result: [(URL, Data)] = []
        for case let url as URL in enumerator {
            let regular = (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile ?? false
            guard regular, let data = try? Data(contentsOf: url) else { continue }
            result.append((url, data))
        }
        return result
    }

    /// Permission bits of a path, or `nil` when it cannot be read.
    static func permissions(of url: URL) -> Int? {
        guard
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            let number = attributes[.posixPermissions] as? NSNumber
        else { return nil }
        return number.intValue
    }
}

// MARK: - Preference domains

/// In-memory `UserDefaults` stand-in for the consent switch tests.
///
/// A scratch `UserDefaults(suiteName:)` cannot be cleaned up by an unbundled
/// tool on this platform: `removePersistentDomain` leaves the plist behind and
/// `defaults delete` refuses the suite, so every run would litter
/// `~/Library/Preferences`. This store keeps the same read/write contract with no
/// file at all, and one instance can back two `FlowPreferences` objects to model
/// a relaunch.
final class FlowEphemeralDefaults: UserDefaults {
    private final class Storage: @unchecked Sendable {
        let lock = NSLock()
        var values: [String: Any] = [:]
    }

    private let storage = Storage()

    override func bool(forKey defaultName: String) -> Bool {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.values[defaultName] as? Bool ?? false
    }

    override func object(forKey defaultName: String) -> Any? {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.values[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        if let value {
            storage.values[defaultName] = value
        } else {
            storage.values.removeValue(forKey: defaultName)
        }
    }

    override func removeObject(forKey defaultName: String) {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        storage.values.removeValue(forKey: defaultName)
    }

    /// Keys currently stored, for assertions that a rejected write left no trace.
    var storedKeys: [String] {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.values.keys.sorted()
    }
}
